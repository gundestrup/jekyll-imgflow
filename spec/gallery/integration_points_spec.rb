# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "rake"
require "jekyll-imgflow/tasks"

# How the gallery plugs into the existing engine: scoped config, directory
# validation and exclusion, original filtering, the clean task and the modal JS.
RSpec.describe "Gallery integration points", :unit do
  def config_for(imgflow)
    site = Jekyll::Site.new(Jekyll.configuration("source" => Dir.pwd, "quiet" => true,
                                                 "imgflow" => imgflow))
    JekyllImgFlow::Config.new(site)
  end

  let(:gallery_on) { { "gallery" => { "enabled" => true } } }

  describe JekyllImgFlow::Config do
    it "returns a copy with scoped settings and shares everything else" do
      parent = config_for("quality" => 77, "backend_priority" => %w[libvips])
      scoped = parent.scoped(originals: "g/in", output: "g/out", sizes: { "thumb" => 1 },
                             formats: ["avif"], quality: 50)

      expect(scoped).to have_attributes(originals: "g/in", output: "g/out", formats: ["avif"],
                                        quality: 50, backend_priority: %w[libvips])
      expect(parent).to have_attributes(originals: "assets/images/originals", quality: 77)
    end

    it "refuses to scope other keys" do
      expect { config_for({}).scoped(cache_dir: "x") }.to raise_error(ArgumentError, /cache_dir/)
    end

    it "does not take the gallery block from shared_images_configs" do
      site = Jekyll::Site.new(Jekyll.configuration(
                                "source" => Dir.pwd, "quiet" => true,
                                "shared_images_configs" => { "gallery" => { "enabled" => true } }
                              ))
      expect(JekyllImgFlow::Gallery::Settings.enabled?(described_class.new(site))).to be(false)
    end
  end

  describe JekyllImgFlow::HooksSetup do
    it "validates the gallery directories together with the others" do
      config = config_for(gallery_on)
      expect(described_class.image_directory_settings(config).keys)
        .to eq(%w[originals output cache_dir gallery.originals gallery.output])
    end

    it "leaves the directory set unchanged when the gallery is off" do
      expect(described_class.image_directory_settings(config_for({})).keys)
        .to eq(%w[originals output cache_dir])
    end

    it "rejects a gallery directory nested in the main output when the site is created" do
      expect { config_for("gallery" => { "enabled" => true, "output" => "assets/images/optimized/g" }) }
        .to raise_error(ArgumentError, /imgflow\.output \(.*\) and imgflow\.gallery\.output \(.*\) must not nest/)
    end

    it "excludes the gallery output from collection" do
      expect(described_class.generated_directories(config_for(gallery_on)))
        .to eq(["assets/images/optimized", ".cache/imgflow", "assets/images/optimized_gallery"])
    end

    it "always unpublishes gallery originals, and main originals unless publish_originals" do
      expect(described_class.unpublished_originals_prefixes(config_for(gallery_on)))
        .to eq(["assets/images/originals/", "assets/images/originals_gallery/"])
      published = config_for("publish_originals" => true, "gallery" => { "enabled" => true })
      expect(described_class.unpublished_originals_prefixes(published))
        .to eq(["assets/images/originals_gallery/"])
      expect(described_class.unpublished_originals_prefixes(config_for({})))
        .to eq(["assets/images/originals/"])
    end
  end

  describe JekyllImgFlow::Tasks do
    it "copies the gallery templates and never overwrites a modified copy without overwrite" do
      Dir.mktmpdir do |dir|
        Dir.chdir(dir) do
          summary = described_class.install_gallery_templates
          expect(summary[:installed]).to include("_layouts/imgflow_gallery_folder.html",
                                                 "_layouts/imgflow_gallery_map.html",
                                                 "_includes/imgflow_gallery_gps.html")
          File.write("_layouts/imgflow_gallery_folder.html", "custom")
          again = described_class.install_gallery_templates
          expect(again[:skipped]).to include("_layouts/imgflow_gallery_folder.html")
          expect(File.read("_layouts/imgflow_gallery_folder.html")).to eq("custom")
          forced = described_class.install_gallery_templates(overwrite: true)
          expect(forced[:installed]).to include("_layouts/imgflow_gallery_folder.html")
          expect(File.read("_layouts/imgflow_gallery_folder.html")).not_to eq("custom")
        end
      end
    end

    it "also cleans the gallery output directory when the gallery is configured" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "_config.yml"), "imgflow:\n  gallery:\n    enabled: true\n")
        Dir.chdir(dir) do
          expect(described_class.cleanable_directories)
            .to eq(["assets/images/optimized", ".cache/imgflow", "assets/images/optimized_gallery"])
        end
      end
    end
  end

  describe JekyllImgFlow::ModalAssets do
    it "supports previous/next navigation and auto-open from the page hash" do
      html = described_class.inject('<body><a href="x.avif" data-imgflow-modal></a></body>')
      expect(html).to include("data-imgflow-prev", "data-imgflow-next", "ArrowLeft", "ArrowRight",
                              "#big", "data-imgflow-autoopen", "imgflow-modal-nav")
    end
  end

  describe JekyllImgFlow::Gallery::Engine do
    it "warns and skips when no image provider is available" do
      Dir.mktmpdir do |dir|
        originals = File.join(dir, "assets/images/originals_gallery")
        FileUtils.mkdir_p(originals)
        FileUtils.cp(File.expand_path("../fixtures/originals/artificial-small.jpg", __dir__),
                     File.join(originals, "photo.jpg"))
        site = Jekyll::Site.new(Jekyll.configuration(
                                  "source" => dir, "destination" => File.join(dir, "_site"),
                                  "quiet" => true,
                                  "imgflow" => { "gallery" => { "enabled" => true } }
                                ))
        components = described_class.components_for(site)
        components[:provider] = nil
        engine = described_class.new(site, components)

        expect(Jekyll.logger).to receive(:warn).with("ImgFlow:", /No image provider available/)
        expect(engine.variant_url("photo.jpg", "thumb", 120, "page")).to be_nil
      end
    end
  end
end
