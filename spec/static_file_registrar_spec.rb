# frozen_string_literal: true

require "spec_helper"

RSpec.describe JekyllImgFlow::StaticFileRegistrar, :unit do
  before(:all) do
    @test_site_dir = create_test_dir("static_file_registrar_test")
    FileUtils.mkdir_p(File.join(@test_site_dir, "assets/images/optimized"))
    FileUtils.mkdir_p(File.join(@test_site_dir, "assets/images/originals"))
  end

  after(:all) do
    FileUtils.rm_rf(@test_site_dir)
  end

  let(:site) do
    Jekyll::Site.new(Jekyll.configuration(
                       "source" => @test_site_dir,
                       "destination" => File.join(@test_site_dir, "_site"),
                       "imgflow" => TEST_CONFIG["imgflow"]
                     ))
  end
  let(:optimized_dir) { File.join(@test_site_dir, "assets/images/optimized") }

  def create_file(relative)
    path = File.join(@test_site_dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "fake image data")
    path
  end

  def registered_paths(site)
    site.static_files.map(&:relative_path)
  end

  describe ".register path normalization" do
    it "registers an absolute path inside the source tree" do
      absolute = create_file("assets/images/optimized/abs-800-deadbeef.webp")

      result = described_class.register(site, absolute)

      expect(result).to eq("assets/images/optimized/abs-800-deadbeef.webp")
      expect(registered_paths(site)).to include("/assets/images/optimized/abs-800-deadbeef.webp")
    end

    it "registers a slash-prefixed source-relative path" do
      create_file("assets/images/optimized/slash-800-deadbeef.webp")

      result = described_class.register(site, "/assets/images/optimized/slash-800-deadbeef.webp")

      expect(result).to eq("assets/images/optimized/slash-800-deadbeef.webp")
      expect(registered_paths(site)).to include("/assets/images/optimized/slash-800-deadbeef.webp")
    end

    it "registers a slashless source-relative path" do
      create_file("assets/images/optimized/plain-800-deadbeef.webp")

      result = described_class.register(site, "assets/images/optimized/plain-800-deadbeef.webp")

      expect(result).to eq("assets/images/optimized/plain-800-deadbeef.webp")
    end

    it "returns the slashless relative path" do
      absolute = create_file("assets/images/optimized/ret-800-deadbeef.webp")

      expect(described_class.register(site, absolute))
        .to eq("assets/images/optimized/ret-800-deadbeef.webp")
    end
  end

  describe ".register rejection" do
    it "ignores paths outside the source root" do
      outside = File.join(Dir.mktmpdir, "outside.webp")
      File.write(outside, "data")

      expect(described_class.register(site, outside)).to be_nil
      expect(site.static_files).to be_empty
    end

    it "ignores paths that do not exist" do
      expect(described_class.register(site, "assets/images/optimized/ghost.webp")).to be_nil
      expect(site.static_files).to be_empty
    end

    it "ignores nil and empty paths" do
      expect(described_class.register(site, nil)).to be_nil
      expect(described_class.register(site, "")).to be_nil
    end

    it "ignores directories" do
      expect(described_class.register(site, "assets/images/optimized")).to be_nil
    end

    it "does not escape the source root through .. segments" do
      secret = File.join(File.dirname(@test_site_dir), "secret.webp")
      File.write(secret, "data")

      expect(described_class.register(site, "assets/../../secret.webp")).to be_nil
    ensure
      FileUtils.rm_f(secret)
    end
  end

  describe ".register deduplication" do
    it "registers the same file only once per build" do
      absolute = create_file("assets/images/optimized/dup-800-deadbeef.webp")

      3.times { described_class.register(site, absolute) }

      matches = site.static_files.select do |sf|
        sf.relative_path.delete_prefix("/") == "assets/images/optimized/dup-800-deadbeef.webp"
      end
      expect(matches.length).to eq(1)
    end

    it "deduplicates across path spellings (absolute vs relative)" do
      absolute = create_file("assets/images/optimized/mixed-800-deadbeef.webp")

      described_class.register(site, absolute)
      described_class.register(site, "/assets/images/optimized/mixed-800-deadbeef.webp")
      described_class.register(site, "assets/images/optimized/mixed-800-deadbeef.webp")

      matches = site.static_files.select do |sf|
        sf.relative_path.delete_prefix("/") == "assets/images/optimized/mixed-800-deadbeef.webp"
      end
      expect(matches.length).to eq(1)
    end

    it "does not duplicate reader-created static files with leading-slash paths" do
      # Simulate a reader-created entry: StaticFile with leading-slash dir,
      # producing a leading-slash relative_path — the slash/slashless mismatch
      # that caused duplicate registrations before normalization.
      create_file("assets/images/originals/reader.jpg")
      reader_file = Jekyll::StaticFile.new(site, site.source, "/assets/images/originals", "reader.jpg")
      site.static_files << reader_file

      described_class.register(site, "/assets/images/originals/reader.jpg")

      matches = site.static_files.select do |sf|
        sf.relative_path.delete_prefix("/") == "assets/images/originals/reader.jpg"
      end
      expect(matches.length).to eq(1)
    end
  end

  describe ".register file placement" do
    it "handles root-level files with an empty directory" do
      absolute = create_file("toplevel.webp")

      result = described_class.register(site, absolute)

      expect(result).to eq("toplevel.webp")
      # Reader convention: root-level files keep a leading slash, matching
      # what Jekyll's own reader produces for e.g. /index.md
      expect(registered_paths(site)).to include("/toplevel.webp")
    end

    it "keeps a leading slash in StaticFile#url for downstream plugins" do
      absolute = create_file("assets/images/optimized/url-800-deadbeef.webp")
      described_class.register(site, absolute)

      registered = site.static_files.find do |sf|
        sf.relative_path.delete_prefix("/") == "assets/images/optimized/url-800-deadbeef.webp"
      end
      expect(registered.url).to start_with("/")
    end

    it "registers files regardless of provider availability" do
      # Registration is independent of processing: a cached variant must reach
      # _site even when no provider is installed at all.
      absolute = create_file("assets/images/optimized/noprovider-800-deadbeef.webp")

      expect(described_class.register(site, absolute)).not_to be_nil
    end

    it "copies registered files into the destination on write" do
      absolute = create_file("assets/images/optimized/write-800-deadbeef.webp")
      described_class.register(site, absolute)

      registered = site.static_files.find do |sf|
        sf.relative_path.delete_prefix("/") == "assets/images/optimized/write-800-deadbeef.webp"
      end
      dest = File.join(@test_site_dir, "_site")
      FileUtils.mkdir_p(dest)
      registered.write(dest)

      expect(File.exist?(File.join(dest, "assets/images/optimized/write-800-deadbeef.webp"))).to be true
    end
  end

  describe ".register per-build lifecycle" do
    it "rebuilds the dedup set when imgflow_components is replaced" do
      absolute = create_file("assets/images/optimized/lifecycle-800-deadbeef.webp")

      described_class.register(site, absolute)
      first_set = site.imgflow_components&.dig(:registered_static_files)

      # New build: BuildTimeProcessor assigns a fresh components hash
      site.imgflow_components = {}
      described_class.register(site, absolute)
      second_set = site.imgflow_components[:registered_static_files]

      expect(second_set).not_to equal(first_set)
    end
  end

  describe ".register lookup of files already listed" do
    def listed_count(site, relative)
      site.static_files.count { |sf| sf.relative_path.delete_prefix("/") == relative }
    end

    def reader_file(site, relative)
      create_file(relative)
      Jekyll::StaticFile.new(site, site.source, "/#{File.dirname(relative)}",
                             File.basename(relative))
    end

    it "sees files another plugin adds between registrations" do
      described_class.register(site, create_file("assets/images/optimized/first-1-a.webp"))
      later = "assets/images/optimized/later-1-a.webp"
      site.static_files << reader_file(site, later)

      described_class.register(site, later)

      expect(listed_count(site, later)).to eq(1)
    end

    it "adds a file again after a filter removed it from the list" do
      relative = "assets/images/optimized/filtered-1-a.webp"
      site.static_files << reader_file(site, relative)
      described_class.register(site, create_file("assets/images/optimized/other-1-a.webp"))
      site.static_files.reject! { |sf| sf.name == "filtered-1-a.webp" }

      described_class.register(site, relative)

      expect(listed_count(site, relative)).to eq(1)
    end

    it "adds a file again after the list is replaced" do
      relative = "assets/images/optimized/replaced-1-a.webp"
      described_class.register(site, create_file(relative))
      site.static_files = []
      site.imgflow_components = {}

      described_class.register(site, relative)

      expect(listed_count(site, relative)).to eq(1)
    end

    it "reads each listed file's path once however many files it registers" do
      listed = Array.new(50) { |i| reader_file(site, "assets/images/originals/l#{i}.jpg") }
      site.static_files.concat(listed)
      calls = 0
      listed.each do |sf|
        sf.define_singleton_method(:relative_path) { (calls += 1) && super() }
      end

      20.times do |i|
        described_class.register(site, create_file("assets/images/optimized/n#{i}-1-a.webp"))
      end

      expect(calls).to eq(listed.size)
    end
  end
end
