# frozen_string_literal: true

require "spec_helper"
require "open3"
require "yaml"

# End-to-end verification of the usage-driven generation options matrix
# (`pregenerate` × `publish_originals` × environment) with real Jekyll builds.
#
# These tests exist because the unit-level matrix coverage mocks the batch
# manager — they are the only tests that prove real files land (or don't land)
# in the right places for each option combination. Tagged :slow.
#   bundle exec rspec spec/usage_driven_build_spec.rb --tag slow
UD_PROJECT_GEMFILE = File.expand_path("../Gemfile", __dir__)
UD_FIXTURES = File.expand_path("fixtures/originals", __dir__)

# Two small sizes × two formats keeps matrix warming cheap but detectable:
# the matrix produces 4 files per original, the tag emits exactly one.
UD_MATRIX_CONFIG = {
  "quality" => 85,
  "originals" => "assets/images/originals",
  "output" => "assets/images/optimized",
  "cache_dir" => ".cache/imgflow",
  "input_formats" => %w[jpg png],
  "sizes" => { "sm" => 400, "md" => 800 },
  "formats" => %w[webp jpg],
  "fallback_format" => "jpg",
  "image_modal" => false
}.freeze

RSpec.describe "Usage-driven build options matrix", :integration, :slow, :system do
  before(:all) do
    @provider_available = TestEnvironment::CLI_PROVIDERS.any? do |provider|
      provider_available_for_test?(provider)
    end
  end

  before do
    skip "No CLI provider available" unless @provider_available
  end

  # ------------------------------------------------------------------
  # Scaffold helpers
  # ------------------------------------------------------------------

  def cli_backends
    TestEnvironment::CLI_PROVIDERS.select { |p| provider_available_for_test?(p) }.map(&:downcase)
  end

  def scaffold_site(site_dir, imgflow_overrides: {}, tags: nil)
    FileUtils.mkdir_p(File.join(site_dir, "_layouts"))
    originals = File.join(site_dir, "assets/images/originals")
    FileUtils.mkdir_p(originals)
    FileUtils.cp(File.join(UD_FIXTURES, "file_example-small.jpg"), File.join(originals, "tagged.jpg"))
    FileUtils.cp(File.join(UD_FIXTURES, "artificial-small.jpg"), File.join(originals, "untagged.jpg"))

    config = {
      "title" => "Usage Driven Test",
      "url" => "http://localhost:4000",
      "baseurl" => "",
      "plugins" => ["jekyll-imgflow"],
      "imgflow" => UD_MATRIX_CONFIG.merge(
        "backend_priority" => cli_backends
      ).merge(imgflow_overrides)
    }
    File.write(File.join(site_dir, "_config.yml"), config.to_yaml)

    File.write(File.join(site_dir, "_layouts", "default.html"), <<~HTML)
      <!DOCTYPE html>
      <html><head><title>{{ site.title }}</title></head>
      <body>{{ content }}</body></html>
    HTML

    File.write(File.join(site_dir, "index.md"), <<~MARKDOWN)
      ---
      layout: default
      ---

      # Test

      #{
        tags || '{% imgflow tagged.jpg width:400 format:webp %}'
      }
    MARKDOWN
  end

  def build(site_dir, env: "development", incremental: false)
    command = "bundle exec jekyll build"
    command += " --incremental" if incremental
    stdout, stderr, status = Dir.chdir(site_dir) do
      Open3.capture3(
        { "BUNDLE_GEMFILE" => UD_PROJECT_GEMFILE, "JEKYLL_ENV" => env },
        "#{command} 2>&1"
      )
    end
    [stdout + stderr, status]
  end

  def files_under(dir)
    return [] unless Dir.exist?(dir)

    Dir.glob(File.join(dir, "**", "*")).select { |f| File.file?(f) }
  end

  def cache_files(site_dir)
    files_under(File.join(site_dir, "assets/images/optimized")).map do |f|
      File.basename(f)
    end
  end

  def site_files(site_dir)
    files_under(File.join(site_dir, "_site/assets/images/optimized")).map do |f|
      File.basename(f)
    end
  end

  def site_originals(site_dir)
    files_under(File.join(site_dir, "_site/assets/images/originals")).map do |f|
      File.basename(f)
    end
  end

  # ==================================================================
  # pregenerate: true in development — cache warming only (D8)
  # ==================================================================
  describe "pregenerate: true in development" do
    before(:all) do
      @dir = create_test_dir("usage-driven-pregenerate")
      scaffold_site(@dir, imgflow_overrides: { "pregenerate" => true })
      @output, @status = build(@dir)
      @build_ok = @status.success?
    end

    after(:all) { FileUtils.rm_rf(@dir) }

    it "build succeeds" do
      expect(@build_ok).to be(true), -> { "build failed: #{@output.lines.last(10).join}" }
    end

    it "warms the full matrix into the SOURCE cache" do
      # 2 originals × 2 sizes × 2 formats = 8 matrix files
      files = cache_files(@dir)
      %w[tagged untagged].each do |image|
        sizes = files.select { |f| f.start_with?("#{image}-") }.map { |f| f[/\d+/].to_i }
        formats = files.select { |f| f.start_with?("#{image}-") }.map { |f| File.extname(f) }.uniq
        expect(sizes.uniq).to contain_exactly(400, 800)
        expect(formats.sort).to eq(%w[.jpg .webp])
      end
    end

    it "publishes only the tag-referenced file to _site" do
      files = site_files(@dir)
      tagged = files.select { |f| f.start_with?("tagged-400-") && f.end_with?(".webp") }
      expect(tagged.length).to eq(1)
    end

    it "keeps unreferenced warmed files OUT of _site (D8 uniform filtering)" do
      files = site_files(@dir)
      # The matrix warmed 8 files; only the single tag emission may ship.
      expect(files.length).to eq(1)
      untagged_in_site = files.select { |f| f.start_with?("untagged-") }
      expect(untagged_in_site).to be_empty,
                                  "unreferenced matrix files reached _site: #{untagged_in_site.join(', ')}"
    end

    it "does not publish originals" do
      expect(site_originals(@dir)).to be_empty
    end
  end

  # ==================================================================
  # publish_originals: true — originals reach _site
  # ==================================================================
  describe "publish_originals: true" do
    before(:all) do
      @dir = create_test_dir("usage-driven-publish-originals")
      scaffold_site(@dir, imgflow_overrides: { "publish_originals" => true })
      @output, @status = build(@dir)
      @build_ok = @status.success?
    end

    after(:all) { FileUtils.rm_rf(@dir) }

    it "build succeeds" do
      expect(@build_ok).to be(true), -> { "build failed: #{@output.lines.last(10).join}" }
    end

    it "publishes the originals directory" do
      expect(site_originals(@dir)).to include("tagged.jpg", "untagged.jpg")
    end

    it "still publishes the tag-referenced variant" do
      files = site_files(@dir)
      expect(files.any? { |f| f.start_with?("tagged-400-") && f.end_with?(".webp") }).to be true
    end

    it "does not warm the matrix (pregenerate still false)" do
      files = cache_files(@dir)
      # Usage-driven: only the one emitted variant exists in cache
      expect(files.length).to eq(1)
    end
  end

  # ==================================================================
  # Both true — originals ship, matrix cache warms, output stays filtered
  # ==================================================================
  describe "pregenerate: true + publish_originals: true" do
    before(:all) do
      @dir = create_test_dir("usage-driven-both-true")
      scaffold_site(@dir, imgflow_overrides: { "pregenerate" => true, "publish_originals" => true })
      @output, @status = build(@dir)
      @build_ok = @status.success?
    end

    after(:all) { FileUtils.rm_rf(@dir) }

    it "build succeeds" do
      expect(@build_ok).to be(true), -> { "build failed: #{@output.lines.last(10).join}" }
    end

    it "publishes originals" do
      expect(site_originals(@dir)).to include("tagged.jpg", "untagged.jpg")
    end

    it "still keeps unreferenced matrix files out of _site" do
      files = site_files(@dir)
      expect(files.length).to eq(1)
    end
  end

  # ==================================================================
  # Incremental correctness — the wipe regression scenario
  # ==================================================================
  describe "incremental builds" do
    before(:all) do
      @dir = create_test_dir("usage-driven-incremental")
      scaffold_site(@dir)
      build(@dir, incremental: true)
      @files_after_first = site_files(@dir)
      build(@dir, incremental: true)
      @files_after_second = site_files(@dir)
    end

    after(:all) { FileUtils.rm_rf(@dir) }

    it "produces output on the first incremental build" do
      expect(@files_after_first).not_to be_empty
    end

    it "does not wipe emitted files on an unchanged incremental rebuild" do
      expect(@files_after_second).not_to be_empty,
                                         "incremental rebuild wiped emitted files — force-render shim broken"
      expect(@files_after_second).to include(*@files_after_first)
    end

    it "re-registers dependencies so an edited original regenerates" do
      # Replace the original with different content (different digest)
      FileUtils.cp(File.join(UD_FIXTURES, "spider_web-small.jpg"),
                   File.join(@dir, "assets/images/originals/tagged.jpg"))
      output, status = build(@dir, incremental: true)
      expect(status.success?).to be(true), -> { "build failed: #{output.lines.last(10).join}" }

      html = File.read(File.join(@dir, "_site/index.html"))
      src = html[/src="([^"]*optimized[^"]*)"/, 1]
      expect(src).not_to be_nil
      expect(File.exist?(File.join(@dir, "_site", src.delete_prefix("/")))).to be(true),
                                                                               "HTML references #{src} but file missing after original edit"
    end
  end

  # ==================================================================
  # Production fail-fast vs development degradation
  # ==================================================================
  describe "production fail-fast" do
    before(:all) do
      @dir = create_test_dir("usage-driven-failfast")
      scaffold_site(@dir, tags: "{% imgflow ghost.jpg width:400 format:webp %}")
    end

    after(:all) { FileUtils.rm_rf(@dir) }

    it "development build degrades gracefully and succeeds" do
      _output, status = build(@dir, env: "development")
      expect(status.success?).to be(true)
    end

    it "production build fails loudly instead of shipping broken output" do
      output, status = build(@dir, env: "production")
      expect(status.success?).to be(false)
      expect(output).to include("refusing to deploy broken output")
    end
  end

  # ==================================================================
  # Tag removal — destination shrinks, cache survives
  # ==================================================================
  describe "tag removal across rebuilds" do
    before(:all) do
      @dir = create_test_dir("usage-driven-tag-removal")
      scaffold_site(@dir)
      build(@dir)
      @files_with_tag = site_files(@dir)
      @cache_with_tag = cache_files(@dir)

      # Remove the tag and rebuild
      index = File.join(@dir, "index.md")
      File.write(index, File.read(index).sub(/\{% imgflow.*%\}/, ""))
      build(@dir)
    end

    after(:all) { FileUtils.rm_rf(@dir) }

    it "published the emitted file while the tag existed" do
      expect(@files_with_tag.length).to eq(1)
    end

    it "removes the stale destination file after the tag is removed" do
      expect(site_files(@dir)).to be_empty,
                                  "stale destination file survived tag removal: #{site_files(@dir).join(', ')}"
    end

    it "keeps the source cache file (disposable but never auto-deleted)" do
      expect(cache_files(@dir)).to include(*@cache_with_tag)
    end
  end

  # ==================================================================
  # Warm-cache HTTP-provider deploys (D1 key insight)
  # ==================================================================
  # HTTP providers fetch originals over HTTP, but cache validation is
  # digest/disk-based: a warm-cache deploy must succeed without any HTTP
  # fetch at all. Proven structurally here: phase 2 configures ONLY an
  # unreachable imgproxy, so any provider invocation degrades output (and
  # production fail-fast would fail the build). Optimized files reaching
  # _site is only possible if cache hits bypass the provider entirely.
  #
  # Both phases keep imgproxy first in backend_priority so the manifest's
  # top-level provider key matches and no invalidation wipes the warm cache;
  # phase 1 falls through to the CLI fallback for the actual warming.
  describe "warm-cache deploy with unreachable HTTP provider" do
    before(:all) do
      @dir = create_test_dir("usage-driven-warm-cache-http")
      scaffold_site(@dir, imgflow_overrides: {
                      "backend_priority" => ["imgproxy"] + cli_backends,
                      "imgproxy_url" => "http://127.0.0.1:59999"
                    })

      # Phase 1 — warm the cache in development (CLI fallback does the work)
      warm_output, warm_status = build(@dir)
      raise "warm-up build failed: #{warm_output.lines.last(15).join}" unless warm_status.success?

      @warmed_cache = cache_files(@dir)
      html = File.read(File.join(@dir, "_site/index.html"))
      @warmed_src = html[/src="([^"]*optimized[^"]*)"/, 1]

      # Phase 2 — production deploy with ONLY the unreachable HTTP provider
      config = YAML.load_file(File.join(@dir, "_config.yml"))
      config["imgflow"]["backend_priority"] = ["imgproxy"]
      File.write(File.join(@dir, "_config.yml"), config.to_yaml)
      @deploy_output, @deploy_status = build(@dir, env: "production")
    end

    after(:all) { FileUtils.rm_rf(@dir) }

    it "warms the cache through the CLI fallback in development" do
      expect(@warmed_cache).not_to be_empty
      expect(@warmed_src).not_to be_nil
    end

    it "production deploy succeeds without any provider being reachable" do
      expect(@deploy_status.success?).to be(true),
                                         lambda {
                                           "warm-cache deploy failed — cache hits do not bypass the provider: " \
                                             "#{@deploy_output.lines.last(15).join}"
                                         }
    end

    it "ships the cached optimized file in the deploy build" do
      expect(site_files(@dir)).not_to be_empty
      html = File.read(File.join(@dir, "_site/index.html"))
      src = html[/src="([^"]*optimized[^"]*)"/, 1]
      expect(src).to eq(@warmed_src)
      expect(File.exist?(File.join(@dir, "_site", src.delete_prefix("/")))).to be(true)
    end
  end

  # ==================================================================
  # Template/plugin visibility of filtered originals (test plan item 15)
  # ==================================================================
  # Filtering originals out of site.static_files is visible through Jekyll's
  # public template and plugin API — a template iterating site.static_files
  # and generators running after :post_read both see the filtered list.
  # The publish_originals: true rebuild is the control: it proves the
  # iteration itself works and only the filtering hides the originals.
  describe "static_files visibility of filtered originals" do
    before(:all) do
      @dir = create_test_dir("usage-driven-template-visibility")
      probe = <<~RUBY
        class ImgflowProbeGenerator < Jekyll::Generator
          def generate(site)
            site.data["probe_originals_seen"] = site.static_files.count do |f|
              f.relative_path.delete_prefix("/").start_with?("assets/images/originals/")
            end
          end
        end
      RUBY
      FileUtils.mkdir_p(File.join(@dir, "_plugins"))
      File.write(File.join(@dir, "_plugins", "probe.rb"), probe)

      tags = <<~MARKDOWN_BODY
        {% imgflow tagged.jpg width:400 format:webp %}

        generator-probe-count:{{ site.data.probe_originals_seen }}

        {% for file in site.static_files %}file:{{ file.path }}
        {% endfor %}
      MARKDOWN_BODY
      scaffold_site(@dir, tags: tags)
      build(@dir)
    end

    after(:all) { FileUtils.rm_rf(@dir) }

    def index_html
      File.read(File.join(@dir, "_site/index.html"))
    end

    it "template iteration does not see filtered originals" do
      expect(index_html).not_to include("originals/tagged.jpg")
      expect(index_html).not_to include("originals/untagged.jpg")
    end

    it "a generator running after post_read sees zero originals" do
      expect(index_html).to include("generator-probe-count:0")
    end

    it "template iteration does see the registered optimized variant (control)" do
      expect(index_html).to match(/file:.*optimized.*tagged.*webp/)
    end

    it "publish_originals: true restores visibility (control)" do
      config = YAML.load_file(File.join(@dir, "_config.yml"))
      config["imgflow"]["publish_originals"] = true
      File.write(File.join(@dir, "_config.yml"), config.to_yaml)
      build(@dir)

      expect(index_html).to include("originals/tagged.jpg")
      expect(index_html).to include("generator-probe-count:2")
    end
  end
end
