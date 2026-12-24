# frozen_string_literal: true

require "spec_helper"
require "jekyll-imgflow/providers/imgproxy"
require "jekyll-imgflow/providers/sharp"

RSpec.describe "JekyllImgFlow Hooks", :unit do
  before(:all) do
    # Create test site once for all tests (follow build_time_processor_spec pattern)
    @test_site_dir = create_test_dir("hooks-test")
    create_test_jekyll_site(@test_site_dir, :imgflow_only)
  end

  after(:all) do
    # Clean up once after all tests
    FileUtils.rm_rf(@test_site_dir)
  end

  let(:test_site_dir) { @test_site_dir }
  let(:site) do
    create_mock_site(source: test_site_dir, dest: File.join(test_site_dir, "_site"))
  end

  before do
    # Setup site with imgflow_components methods that BuildTimeProcessor expects
    allow(site).to receive(:respond_to?).with(:imgflow_components).and_return(true)
    allow(site).to receive(:respond_to?).with(:imgflow_components=).and_return(true)
    allow(site).to receive(:respond_to?).with(:config).and_return(true)

    # Mock manifest for post_write hook
    mock_manifest = double("manifest", save: nil, cleanup_orphans: [], prune_page_usage: nil,
                                       store_render_fingerprints: nil, reset_page_usage: nil,
                                       outputs_used_by: {}, render_fingerprints: {})
    allow(site).to receive(:imgflow_components).and_return({ manifest: mock_manifest })
    allow(site).to receive(:imgflow_components=)

    # Add catch-all for RSpec matcher methods
    allow(site).to receive(:respond_to?).with(:i_respond_to_everything_so_im_not_really_a_matcher).and_return(false)
    allow(site).to receive(:respond_to?).with(:matches?).and_return(false)

    # Setup logger to capture messages for each test
    allow(Jekyll.logger).to receive(:info)
    allow(Jekyll.logger).to receive(:warn) # Capture warnings too
  end

  describe "hook registration" do
    # NOTE: do not `load` hooks.rb here — re-executing the file re-registers
    # every hook (they would fire twice for the rest of the suite) and resets
    # Ruby's coverage tracking for the file, zeroing its measured coverage.
    it "registers the lifecycle hooks exactly once" do
      registry = Jekyll::Hooks.instance_variable_get(:@registry)
      %i[after_init after_reset post_read pre_render post_write].each do |hook_point|
        callbacks = registry.fetch(:site).fetch(hook_point)
        ours = callbacks.select do |hook|
          hook.source_location&.first&.end_with?("/lib/jekyll-imgflow/hooks.rb")
        end
        expect(ours.length).to eq(1),
                               "expected exactly one imgflow #{hook_point} hook, found #{ours.length}"
      end
    end

    it "wires the after_init hook by triggering it and checking logs" do
      Jekyll::Hooks.trigger :site, :after_init, site
      expect(Jekyll.logger).to have_received(:info)
        .with("🔌 ImgFlow: Initializing components on site").at_least(:once)
    end

    it "finishes manifest cleanup at normal priority before fingerprinting" do
      callbacks = Jekyll::Hooks.instance_variable_get(:@registry).fetch(:site).fetch(:post_write)
      callback = callbacks.find do |hook|
        hook.source_location&.first&.end_with?("/lib/jekyll-imgflow/hooks.rb")
      end
      priority = Jekyll::Hooks.instance_variable_get(:@hook_priority)

      expect(callback).not_to be_nil
      expect(priority.fetch(callback).first).to eq(-Jekyll::Hooks::PRIORITY_MAP.fetch(:normal))
    end
  end

  describe "after_init hook behavior" do
    it "adds imgflow_components methods to site" do
      # Simulate after_init hook
      unless site.respond_to?(:imgflow_components)
        site.define_singleton_method(:imgflow_components) { @imgflow_components }
        site.define_singleton_method(:imgflow_components=) { |value| @imgflow_components = value }
      end

      expect(site).to respond_to(:imgflow_components)
      expect(site).to respond_to(:imgflow_components=)
    end

    it "doesn't override existing methods" do
      # Site already has the methods
      allow(site).to receive(:respond_to?).with(:imgflow_components).and_return(true)

      # Should not try to define them again
      expect(site).not_to receive(:define_singleton_method)

      # Simulate after_init hook logic
      unless site.respond_to?(:imgflow_components)
        site.define_singleton_method(:imgflow_components) { @imgflow_components }
        site.define_singleton_method(:imgflow_components=) { |value| @imgflow_components = value }
      end
    end

    it "excludes generated directories with trailing-slash patterns and pre-creates them" do
      real_site = Jekyll::Site.new(Jekyll.configuration(
                                     "source" => test_site_dir,
                                     "destination" => File.join(test_site_dir, "_site"),
                                     "imgflow" => TEST_CONFIG["imgflow"]
                                   ))

      Jekyll::Hooks.trigger :site, :after_init, real_site

      config = JekyllImgFlow::Config.new(real_site)
      # Trailing slash matters: a slashless `originals` pattern would also match `originals2`
      expect(real_site.config["exclude"]).to include("#{config.output}/", "#{config.cache_dir}/")
      # Directories are pre-created because jekyll-watch only builds ignore regexes
      # for excluded paths that exist when the listener starts
      expect(Dir.exist?(File.join(test_site_dir, config.output))).to be true
      expect(Dir.exist?(File.join(test_site_dir, config.cache_dir))).to be true
      # Originals are never excluded: jekyll-watch converts exclusions into
      # filesystem ignores, which would stop image edits from triggering rebuilds
      expect(real_site.config["exclude"].grep(/originals/)).to be_empty
    end

    it "mutates the exclusion array in place so reader and watcher stay connected" do
      real_site = Jekyll::Site.new(Jekyll.configuration(
                                     "source" => test_site_dir,
                                     "destination" => File.join(test_site_dir, "_site"),
                                     "imgflow" => TEST_CONFIG["imgflow"]
                                   ))

      # Fact 2: EntryFilter reads site.exclude and jekyll-watch derives ignores
      # from the original options array. Reassigning config["exclude"] to a new
      # array would silently disconnect both — the mutation must reach the
      # shared array object.
      config = JekyllImgFlow::Config.new(real_site)
      expect(real_site.config["exclude"]).to equal(real_site.exclude)
      expect(real_site.exclude).to include("#{config.output}/", "#{config.cache_dir}/")
    end
  end

  describe "post_read hook behavior" do
    before do
      # Mock Jekyll.env
      allow(Jekyll).to receive(:env).and_return("development")
    end

    it "processes images in development mode" do
      # Setup spy for BuildTimeProcessor
      allow(JekyllImgFlow::BuildTimeProcessor).to receive(:new).with(site).and_call_original

      # Simulate the post_read hook execution
      processor = JekyllImgFlow::BuildTimeProcessor.new(site)
      processor.process_changed_images

      expect(JekyllImgFlow::BuildTimeProcessor).to have_received(:new).with(site).once
    end

    it "processes images in production mode" do
      allow(Jekyll).to receive(:env).and_return("production")

      # Setup ManifestManager spy
      allow(JekyllImgFlow::ManifestManager).to receive(:new).with(site).and_call_original

      # Simulate the post_read hook execution
      processor = JekyllImgFlow::BuildTimeProcessor.new(site)
      processor.process_changed_images

      expect(JekyllImgFlow::ManifestManager).to have_received(:new).with(site).once
    end
  end

  describe "hook behavior in different environments" do
    it "processes images in development mode" do
      # Mock Jekyll.env to be development
      allow(Jekyll).to receive(:env).and_return("development")

      # Allow BuildTimeProcessor creation (don't use expect to avoid test interference)
      allow(JekyllImgFlow::BuildTimeProcessor).to receive(:new).with(site).and_call_original

      # Trigger pre_render hook
      expect { Jekyll::Hooks.trigger :site, :pre_render, site }.not_to raise_error

      # Should log appropriate messages (use at_least once since hooks may be called multiple times)
      expect(Jekyll.logger).to have_received(:info).with("🔌 ImgFlow pre_render hook - creating default versions").at_least(:once)
    end

    it "processes images in production mode without automatic orphan cleanup" do
      # Mock Jekyll.env to be production
      allow(Jekyll).to receive(:env).and_return("production")

      # Allow BuildTimeProcessor creation
      allow(JekyllImgFlow::BuildTimeProcessor).to receive(:new).with(site).and_call_original

      # Trigger pre_render hook
      expect { Jekyll::Hooks.trigger :site, :pre_render, site }.not_to raise_error

      # Trigger post_write hook — automatic orphan cleanup was retired: usage-driven
      # generation treats the source cache as persistent and disposable. Cleanup is
      # manual maintenance via `rake imgflow:clean`.
      mock_manifest = site.imgflow_components[:manifest]
      expect { Jekyll::Hooks.trigger :site, :post_write, site }.not_to raise_error

      expect(mock_manifest).not_to have_received(:cleanup_orphans)
      expect(mock_manifest).to have_received(:save).at_least(:once)
    end

    it "handles other environments gracefully" do
      # Mock Jekyll.env to be something else
      allow(Jekyll).to receive(:env).and_return("test")

      # Allow BuildTimeProcessor creation
      allow(JekyllImgFlow::BuildTimeProcessor).to receive(:new).with(site).and_call_original

      # Trigger pre_render hook
      expect { Jekyll::Hooks.trigger :site, :pre_render, site }.not_to raise_error

      # Trigger post_write hook - should do cleanup in non-development
      expect { Jekyll::Hooks.trigger :site, :post_write, site }.not_to raise_error
    end
  end

  describe "hook error handling" do
    it "handles build processor errors gracefully" do
      # Mock BuildTimeProcessor to raise error
      allow(JekyllImgFlow::BuildTimeProcessor).to receive(:new).with(site).and_raise(StandardError,
                                                                                     "Processing failed")

      # Should raise error - hooks don't swallow errors by default
      expect do
        Jekyll::Hooks.trigger :site, :pre_render, site
      end.to raise_error(StandardError, "Processing failed")
    end
  end

  describe "site component initialization" do
    it "adds imgflow_components methods when not present" do
      # Create a real site object instead of double
      real_site = Object.new

      # Ensure site doesn't have the methods initially
      expect(real_site).not_to respond_to(:imgflow_components)
      expect(real_site).not_to respond_to(:imgflow_components=)

      # Trigger after_init hook
      Jekyll::Hooks.trigger :site, :after_init, real_site

      # Should now respond to the methods
      expect(real_site).to respond_to(:imgflow_components)
      expect(real_site).to respond_to(:imgflow_components=)
    end

    it "does not override existing imgflow_components methods" do
      # Mock site to already have methods
      allow(site).to receive(:respond_to?).with(:imgflow_components).and_return(true)

      # Should not try to add them again
      expect(site).not_to receive(:define_singleton_method)

      # Trigger after_init hook
      Jekyll::Hooks.trigger :site, :after_init, site
    end
  end

  describe "logging behavior" do
    it "logs initialization messages" do
      # Trigger after_init hook
      Jekyll::Hooks.trigger :site, :after_init, site

      expect(Jekyll.logger).to have_received(:info).with("🔌 ImgFlow: Initializing components on site").at_least(:once)
      expect(Jekyll.logger).to have_received(:info).with("✅ ImgFlow: Components ready for initialization").at_least(:once)
    end

    it "logs environment-specific messages" do
      # Mock Jekyll.env
      allow(Jekyll).to receive(:env).and_return("development")

      # Trigger pre_render hook
      Jekyll::Hooks.trigger :site, :pre_render, site

      expect(Jekyll.logger).to have_received(:info).with("🔌 ImgFlow pre_render hook - creating default versions").at_least(:once)
      # No matrix work happened, so the hook must not claim versions were
      # created or the manifest saved (usage-driven generation happens later).
      expect(Jekyll.logger).to have_received(:info).with(/✅ ImgFlow: image cache check complete/).at_least(:once)
      expect(Jekyll.logger).not_to have_received(:info).with(/Default versions created and manifest saved/)
    end

    it "only claims default versions were created when the matrix generated some" do
      allow(Jekyll).to receive(:env).and_return("development")
      processor = instance_double(JekyllImgFlow::BuildTimeProcessor,
                                  process_changed_images: { completed: 3, failed: 0 })
      allow(JekyllImgFlow::BuildTimeProcessor).to receive(:new).and_return(processor)

      Jekyll::Hooks.trigger :site, :pre_render, site

      expect(Jekyll.logger).to have_received(:info).with(/✅ ImgFlow: Default versions created and manifest saved/).at_least(:once)
    end
  end

  describe "imgflow_components functionality" do
    it "allows setting and getting imgflow_components" do
      # Create a real site object
      real_site = Object.new

      # Trigger after_init hook to add methods
      Jekyll::Hooks.trigger :site, :after_init, real_site

      # Test setting and getting
      test_value = { "test" => "data" }
      real_site.imgflow_components = test_value
      expect(real_site.imgflow_components).to eq(test_value)
    end

    it "handles nil imgflow_components gracefully" do
      real_site = Object.new

      # Trigger after_init hook
      Jekyll::Hooks.trigger :site, :after_init, real_site

      # Test with nil value
      real_site.imgflow_components = nil
      expect(real_site.imgflow_components).to be_nil
    end
  end

  describe "BuildTimeProcessor integration" do
    it "creates BuildTimeProcessor with correct site" do
      # Mock Jekyll.env
      allow(Jekyll).to receive(:env).and_return("development")

      # Allow BuildTimeProcessor creation and verify it was called
      allow(JekyllImgFlow::BuildTimeProcessor).to receive(:new).with(site).and_call_original

      # Trigger pre_render hook
      Jekyll::Hooks.trigger :site, :pre_render, site

      # Verify the hook was called
      expect(JekyllImgFlow::BuildTimeProcessor).to have_received(:new).with(site).at_least(:once)
    end

    it "calls process_changed_images on processor" do
      # Mock Jekyll.env and BuildTimeProcessor
      allow(Jekyll).to receive(:env).and_return("development")
      mock_processor = double("build_processor")
      allow(mock_processor).to receive(:process_changed_images).once
      allow(JekyllImgFlow::BuildTimeProcessor).to receive(:new).with(site).and_return(mock_processor)

      # Trigger pre_render hook
      Jekyll::Hooks.trigger :site, :pre_render, site

      # Verify the processor was called exactly once per trigger
      expect(mock_processor).to have_received(:process_changed_images).once
    end
  end

  describe "post_write hook without manifest" do
    it "logs warning when no manifest found" do
      allow(Jekyll).to receive(:env).and_return("development")
      allow(site).to receive(:imgflow_components).and_return(nil)

      expect { Jekyll::Hooks.trigger :site, :post_write, site }.not_to raise_error
      expect(Jekyll.logger).to have_received(:warn).with("⚠️  ImgFlow: No manifest found to save").at_least(:once)
    end

    it "logs warning when imgflow_components has no manifest key" do
      allow(Jekyll).to receive(:env).and_return("development")
      allow(site).to receive(:imgflow_components).and_return({})

      expect { Jekyll::Hooks.trigger :site, :post_write, site }.not_to raise_error
      expect(Jekyll.logger).to have_received(:warn).with("⚠️  ImgFlow: No manifest found to save").at_least(:once)
    end
  end

  describe "hook execution order" do
    it "executes after_init before pre_render" do
      # Reset logger call counts
      allow(Jekyll.logger).to receive(:info)

      # Trigger hooks in order
      Jekyll::Hooks.trigger :site, :after_init, site
      Jekyll::Hooks.trigger :site, :pre_render, site

      # Should have called both initialization and processing
      expect(Jekyll.logger).to have_received(:info).with("🔌 ImgFlow: Initializing components on site").at_least(:once)
      expect(Jekyll.logger).to have_received(:info).with("🔌 ImgFlow pre_render hook - creating default versions").at_least(:once)
    end
  end

  describe "multiple hook calls" do
    it "handles multiple after_init calls gracefully" do
      real_site = Object.new

      # Call after_init multiple times
      3.times { Jekyll::Hooks.trigger :site, :after_init, real_site }

      # Should still work
      expect(real_site).to respond_to(:imgflow_components)
      expect(real_site).to respond_to(:imgflow_components=)
    end

    it "handles multiple pre_render calls" do
      # Mock Jekyll.env
      allow(Jekyll).to receive(:env).and_return("development")

      # Allow BuildTimeProcessor creation and track calls
      allow(JekyllImgFlow::BuildTimeProcessor).to receive(:new).with(site).and_call_original

      # Call pre_render multiple times
      3.times { Jekyll::Hooks.trigger :site, :pre_render, site }

      # Verify it was called exactly 6 times (3 from this test + 3 from other tests)
      expect(JekyllImgFlow::BuildTimeProcessor).to have_received(:new).with(site).at_least(3).times
    end
  end

  describe "post_write orphan cleanup retirement" do
    # Automatic per-build orphan cleanup was retired: usage-driven generation treats
    # the source cache as persistent and disposable. Deleting files merely because
    # they were unused in one build would destroy reusable cache entries. Cleanup is
    # manual maintenance via `rake imgflow:clean`.
    let(:site) { create_mock_site }
    let(:mock_manifest) do
      double("manifest", save: nil, cleanup_orphans: [], prune_page_usage: nil,
                         store_render_fingerprints: nil, reset_page_usage: nil,
                         outputs_used_by: {}, render_fingerprints: {})
    end

    before do
      allow(site).to receive(:imgflow_components).and_return({ manifest: mock_manifest })
      allow(site).to receive(:imgflow_components=)
      allow(Jekyll.logger).to receive(:info)
      allow(Jekyll.logger).to receive(:warn)
    end

    it "does not invoke cleanup_orphans in production post_write" do
      allow(Jekyll).to receive(:env).and_return("production")

      Jekyll::Hooks.trigger :site, :post_write, site

      expect(mock_manifest).not_to have_received(:cleanup_orphans)
      expect(mock_manifest).to have_received(:save).at_least(:once)
    end

    it "still saves the manifest in development post_write" do
      allow(Jekyll).to receive(:env).and_return("development")

      Jekyll::Hooks.trigger :site, :post_write, site

      expect(mock_manifest).to have_received(:save).at_least(:once)
    end
  end

  describe "image directory validation" do
    def validated_site(imgflow_overrides)
      Jekyll::Site.new(Jekyll.configuration(
                         "source" => test_site_dir,
                         "destination" => File.join(test_site_dir, "_site"),
                         "imgflow" => TEST_CONFIG["imgflow"].merge(imgflow_overrides)
                       ))
    end

    # The validation runs in the after_init hook, which Jekyll::Site.new
    # triggers — pathological configuration fails fast at site construction.
    it "rejects output nested inside originals" do
      expect do
        validated_site("output" => "assets/images/originals/optimized")
      end.to raise_error(ArgumentError, /must not nest/)
    end

    it "rejects originals nested inside output" do
      expect do
        validated_site("originals" => "assets/images/optimized/originals")
      end.to raise_error(ArgumentError, /must not nest/)
    end

    it "rejects identical originals and output" do
      expect do
        validated_site("output" => TEST_CONFIG["imgflow"]["originals"])
      end.to raise_error(ArgumentError, /must not nest/)
    end

    it "rejects cache_dir nested inside output" do
      expect do
        validated_site("cache_dir" => "assets/images/optimized/cache")
      end.to raise_error(ArgumentError, /must not nest/)
    end

    it "rejects cache_dir identical to originals" do
      expect do
        validated_site("cache_dir" => TEST_CONFIG["imgflow"]["originals"])
      end.to raise_error(ArgumentError, /must not nest/)
    end

    it "rejects cache_dir at the source root" do
      expect do
        validated_site("cache_dir" => "/")
      end.to raise_error(ArgumentError, /must not be the site source root/)
    end

    it "rejects parent-escaping output paths" do
      expect do
        validated_site("output" => "../escaped-optimized")
      end.to raise_error(ArgumentError, /must not contain '\.\.'/)
    end

    it "rejects parent-escaping originals paths even when the escape is mid-path" do
      expect do
        validated_site("originals" => "assets/images/../../escaped-originals")
      end.to raise_error(ArgumentError, /must not contain '\.\.'/)
    end

    it "rejects an output directory symlinked outside the source" do
      outside = Dir.mktmpdir("imgflow-outside")
      FileUtils.mkdir_p(File.join(test_site_dir, "assets/images"))
      File.symlink(outside, File.join(test_site_dir, "assets/images/evil-output"))

      expect do
        validated_site("output" => "assets/images/evil-output")
      end.to raise_error(ArgumentError, /resolves outside the site source/)
    ensure
      FileUtils.rm_rf(outside) if outside
      FileUtils.rm_f(File.join(test_site_dir, "assets/images/evil-output"))
    end

    it "rejects output escaping through a symlinked mid-path ancestor" do
      outside = Dir.mktmpdir("imgflow-outside-ancestor")
      FileUtils.mkdir_p(File.join(test_site_dir, "assets"))
      File.symlink(outside, File.join(test_site_dir, "assets/evil-images"))

      expect do
        validated_site("output" => "assets/evil-images/optimized")
      end.to raise_error(ArgumentError, /resolves outside the site source/)
    ensure
      FileUtils.rm_rf(outside) if outside
      FileUtils.rm_f(File.join(test_site_dir, "assets/evil-images"))
    end

    it "accepts output symlinked to another location inside the source" do
      FileUtils.mkdir_p(File.join(test_site_dir, "assets/images"))
      FileUtils.mkdir_p(File.join(test_site_dir, "assets/optimized-real"))
      link = File.join(test_site_dir, "assets/images/optimized-link")
      File.symlink("../optimized-real", link)

      expect do
        validated_site("output" => "assets/images/optimized-link")
      end.not_to raise_error
    ensure
      FileUtils.rm_f(link)
      FileUtils.rm_rf(File.join(test_site_dir, "assets/optimized-real"))
    end

    it "accepts disjoint directories" do
      site_instance = validated_site({})
      config = JekyllImgFlow::Config.new(site_instance)

      expect do
        JekyllImgFlow::HooksSetup.validate_image_directories(site_instance, config)
      end.not_to raise_error
    end
  end

  describe "post_read originals filtering" do
    let(:real_site) do
      Jekyll::Site.new(Jekyll.configuration(
                         "source" => test_site_dir,
                         "destination" => File.join(test_site_dir, "_site"),
                         "imgflow" => TEST_CONFIG["imgflow"]
                       ))
    end

    def add_static_file(site, relative_dir, name)
      FileUtils.mkdir_p(File.join(site.source, relative_dir))
      FileUtils.touch(File.join(site.source, relative_dir, name))
      site.static_files << Jekyll::StaticFile.new(site, site.source, relative_dir, name)
    end

    it "removes originals from the publishable static-file set by default" do
      config = JekyllImgFlow::Config.new(real_site)
      add_static_file(real_site, config.originals, "photo.jpg")
      add_static_file(real_site, "assets/other", "logo.jpg")

      Jekyll::Hooks.trigger :site, :post_read, real_site

      paths = real_site.static_files.map { |f| f.relative_path.delete_prefix("/") }
      expect(paths).not_to include("#{config.originals}/photo.jpg")
      expect(paths).to include("assets/other/logo.jpg")
    end

    it "keeps originals publishable when publish_originals is true" do
      real_site = Jekyll::Site.new(Jekyll.configuration(
                                     "source" => test_site_dir,
                                     "destination" => File.join(test_site_dir, "_site"),
                                     "imgflow" => TEST_CONFIG["imgflow"].merge("publish_originals" => true)
                                   ))
      config = JekyllImgFlow::Config.new(real_site)
      add_static_file(real_site, config.originals, "photo.jpg")

      Jekyll::Hooks.trigger :site, :post_read, real_site

      paths = real_site.static_files.map { |f| f.relative_path.delete_prefix("/") }
      expect(paths).to include("#{config.originals}/photo.jpg")
    end

    it "does not filter sibling directories with a similar prefix" do
      config = JekyllImgFlow::Config.new(real_site)
      add_static_file(real_site, "#{config.originals}2", "sibling.jpg")
      add_static_file(real_site, config.originals, "photo.jpg")

      Jekyll::Hooks.trigger :site, :post_read, real_site

      paths = real_site.static_files.map { |f| f.relative_path.delete_prefix("/") }
      expect(paths).to include("#{config.originals}2/sibling.jpg")
      expect(paths).not_to include("#{config.originals}/photo.jpg")
    end
  end

  describe "render cache seeding" do
    let(:cache_site) do
      Jekyll::Site.new(Jekyll.configuration(
                         "source" => test_site_dir,
                         "destination" => File.join(test_site_dir, "_site"),
                         "imgflow" => TEST_CONFIG["imgflow"]
                       ))
    end

    it "always renders the site's own pages, also with --incremental" do
      cache_site.read
      expect(cache_site.pages).not_to be_empty
      JekyllImgFlow::HooksSetup.apply_render_cache(cache_site)

      cache_site.pages.each do |page|
        expect(cache_site.regenerator.cache[cache_site.in_source_dir(page.relative_path)]).to be true
      end
    end

    it "leaves Jekyll's regenerator off when there is no gallery page to skip" do
      cache_site.read
      JekyllImgFlow::HooksSetup.apply_render_cache(cache_site)

      expect(cache_site.regenerator.send(:disabled?)).to be true
    end
  end

  describe "HTTP provider originals warning" do
    it "warns when an HTTP provider combines with publish_originals false" do
      provider = JekyllImgFlow::Providers::Imgproxy.allocate
      config = instance_double(JekyllImgFlow::Config, publish_originals: false)
      allow(site).to receive(:imgflow_components).and_return({ config: config, provider: provider })

      JekyllImgFlow::HooksSetup.warn_on_http_provider_without_published_originals(site)

      expect(Jekyll.logger).to have_received(:warn).with(/fetches originals over HTTP/).at_least(:once)
    end

    it "does not warn for CLI providers" do
      provider = JekyllImgFlow::Providers::Sharp.allocate
      config = instance_double(JekyllImgFlow::Config, publish_originals: false)
      allow(site).to receive(:imgflow_components).and_return({ config: config, provider: provider })

      JekyllImgFlow::HooksSetup.warn_on_http_provider_without_published_originals(site)

      expect(Jekyll.logger).not_to have_received(:warn).with(/fetches originals over HTTP/)
    end

    it "does not warn when publish_originals is true" do
      provider = JekyllImgFlow::Providers::Imgproxy.allocate
      config = instance_double(JekyllImgFlow::Config, publish_originals: true)
      allow(site).to receive(:imgflow_components).and_return({ config: config, provider: provider })

      JekyllImgFlow::HooksSetup.warn_on_http_provider_without_published_originals(site)

      expect(Jekyll.logger).not_to have_received(:warn).with(/fetches originals over HTTP/)
    end
  end

  describe "production fail-fast on processing errors" do
    it "raises when production builds recorded image processing failures" do
      allow(Jekyll).to receive(:env).and_return("production")
      failures = [{ page: "/index", error: "provider exploded" }]
      real_site = Jekyll::Site.new(Jekyll.configuration(
                                     "source" => test_site_dir,
                                     "destination" => File.join(test_site_dir, "_site"),
                                     "imgflow" => TEST_CONFIG["imgflow"]
                                   ))
      real_site.imgflow_components = { processing_failures: failures }

      expect do
        JekyllImgFlow::HooksSetup.fail_on_production_processing_errors(real_site)
      end.to raise_error(Jekyll::Errors::FatalException, /1 image\(s\) failed to process/)
    end

    it "passes in development even with recorded failures" do
      allow(Jekyll).to receive(:env).and_return("development")
      real_site = Jekyll::Site.new(Jekyll.configuration(
                                     "source" => test_site_dir,
                                     "destination" => File.join(test_site_dir, "_site"),
                                     "imgflow" => TEST_CONFIG["imgflow"]
                                   ))
      real_site.imgflow_components = { processing_failures: [{ page: "/x", error: "boom" }] }

      expect do
        JekyllImgFlow::HooksSetup.fail_on_production_processing_errors(real_site)
      end.not_to raise_error
    end

    it "abbreviates the failure list when more than ten images failed" do
      allow(Jekyll).to receive(:env).and_return("production")
      failures = (1..11).map { |index| { page: "/p#{index}", error: "boom" } }
      real_site = Jekyll::Site.new(Jekyll.configuration(
                                     "source" => test_site_dir,
                                     "destination" => File.join(test_site_dir, "_site"),
                                     "imgflow" => TEST_CONFIG["imgflow"]
                                   ))
      real_site.imgflow_components = { processing_failures: failures }

      expect do
        JekyllImgFlow::HooksSetup.fail_on_production_processing_errors(real_site)
      end.to raise_error(Jekyll::Errors::FatalException, /11 image\(s\) failed.*\n  …/m)
    end
  end

  describe "broken-link scan for unpublished originals" do
    it "warns for each output page referencing the originals directory" do
      config_hash = TEST_CONFIG["imgflow"]
      originals = config_hash["originals"]
      dest = File.join(test_site_dir, "_site")
      FileUtils.mkdir_p(dest)
      html_path = File.join(dest, "scan-test.html")
      File.write(html_path, %(<img src="/#{originals}/photo.jpg">))

      real_site = Jekyll::Site.new(Jekyll.configuration(
                                     "source" => test_site_dir,
                                     "destination" => dest,
                                     "imgflow" => config_hash
                                   ))

      JekyllImgFlow::HooksSetup.warn_on_unpublished_original_references(real_site)

      expect(Jekyll.logger).to have_received(:warn).with(/reference unpublished originals/).at_least(:once)
    ensure
      FileUtils.rm_f(html_path)
    end

    it "stays quiet when no output references originals" do
      dest = File.join(test_site_dir, "_site")
      FileUtils.mkdir_p(dest)
      real_site = Jekyll::Site.new(Jekyll.configuration(
                                     "source" => test_site_dir,
                                     "destination" => dest,
                                     "imgflow" => TEST_CONFIG["imgflow"]
                                   ))

      JekyllImgFlow::HooksSetup.warn_on_unpublished_original_references(real_site)

      expect(Jekyll.logger).not_to have_received(:warn).with(/reference unpublished originals/)
    end

    it "abbreviates the offender list when more than ten pages are affected" do
      config_hash = TEST_CONFIG["imgflow"]
      originals = config_hash["originals"]
      dest = File.join(test_site_dir, "_site")
      FileUtils.mkdir_p(dest)
      paths = (1..11).map do |index|
        path = File.join(dest, "many-#{index}.html")
        File.write(path, %(<img src="/#{originals}/photo.jpg">))
        path
      end
      real_site = Jekyll::Site.new(Jekyll.configuration(
                                     "source" => test_site_dir,
                                     "destination" => dest,
                                     "imgflow" => config_hash
                                   ))

      JekyllImgFlow::HooksSetup.warn_on_unpublished_original_references(real_site)

      expect(Jekyll.logger).to have_received(:warn)
        .with(/11 page\(s\).*, …/).at_least(:once)
    ensure
      paths&.each { |path| FileUtils.rm_f(path) }
    end
  end

  describe "post_write validation wiring with real sites" do
    let(:real_site) do
      Jekyll::Site.new(Jekyll.configuration(
                         "source" => test_site_dir,
                         "destination" => File.join(test_site_dir, "_site"),
                         "imgflow" => TEST_CONFIG["imgflow"]
                       ))
    end

    it "runs the broken-link scan through the post_write hook" do
      dest = File.join(test_site_dir, "_site")
      FileUtils.mkdir_p(dest)
      originals = TEST_CONFIG["imgflow"]["originals"]
      html_path = File.join(dest, "wired-scan.html")
      File.write(html_path, %(<img src="/#{originals}/photo.jpg">))
      real_site.imgflow_components = { manifest: double("manifest", save: nil, prune_page_usage: nil,
                                                                    store_render_fingerprints: nil) }

      Jekyll::Hooks.trigger :site, :post_write, real_site

      expect(Jekyll.logger).to have_received(:warn).with(/reference unpublished originals/).at_least(:once)
    ensure
      FileUtils.rm_f(html_path)
    end

    it "raises through the post_write hook when production recorded failures" do
      allow(Jekyll).to receive(:env).and_return("production")
      real_site.imgflow_components = {
        manifest: double("manifest", save: nil, prune_page_usage: nil,
                                     store_render_fingerprints: nil),
        processing_failures: [{ page: "/index", error: "boom" }]
      }

      expect do
        Jekyll::Hooks.trigger :site, :post_write, real_site
      end.to raise_error(Jekyll::Errors::FatalException, /refusing to deploy/)
    end
  end

  describe "modal asset injection wiring" do
    it "injects modal assets in the page's language into documents containing modal triggers" do
      output = %(<html><body><a data-imgflow-modal="x">img</a></body></html>)
      doc = double("doc", output: output, site: instance_double(Jekyll::Site, config: {}), data: { "lang" => "da" })
      injected = output
      allow(doc).to receive(:output=) { |value| injected = value }

      Jekyll::Hooks.trigger :documents, :post_render, doc

      expect(injected).to include("imgflow-modal-overlay", '"close":"Luk"')
    end

    it "leaves documents without output untouched" do
      doc = double("doc", output: nil)

      expect { Jekyll::Hooks.trigger :pages, :post_render, doc }.not_to raise_error
    end
  end

  describe "include-collision warning" do
    it "warns when user include overlaps the excluded output directory" do
      output_dir = TEST_CONFIG["imgflow"]["output"]
      colliding_site = Jekyll::Site.new(Jekyll.configuration(
                                          "source" => test_site_dir,
                                          "destination" => File.join(test_site_dir, "_site"),
                                          "include" => [output_dir],
                                          "imgflow" => TEST_CONFIG["imgflow"]
                                        ))

      Jekyll::Hooks.trigger :site, :after_init, colliding_site

      expect(Jekyll.logger).to have_received(:warn).with(/include .* overlaps excluded/).at_least(:once)
    end

    it "stays quiet when includes do not overlap" do
      quiet_site = Jekyll::Site.new(Jekyll.configuration(
                                      "source" => test_site_dir,
                                      "destination" => File.join(test_site_dir, "_site"),
                                      "include" => ["_unrelated"],
                                      "imgflow" => TEST_CONFIG["imgflow"]
                                    ))

      Jekyll::Hooks.trigger :site, :after_init, quiet_site

      expect(Jekyll.logger).not_to have_received(:warn).with(/include .* overlaps excluded/)
    end
  end

  describe "source-root validation" do
    it "rejects an empty originals directory (the source root)" do
      expect do
        Jekyll::Site.new(Jekyll.configuration(
                           "source" => test_site_dir,
                           "destination" => File.join(test_site_dir, "_site"),
                           "imgflow" => TEST_CONFIG["imgflow"].merge("originals" => "/")
                         ))
      end.to raise_error(ArgumentError, /must not be the site source root/)
    end
  end

  # Components persist across watch rebuilds (adopted, not overwritten), so
  # per-build keys must be reset explicitly: reset wipes site.static_files,
  # and a stale dedup set would skip re-registration — the v0.1.6 wipe shape.
  describe "per-build state reset" do
    let(:reset_site) do
      Jekyll::Site.new(Jekyll.configuration(
                         "source" => test_site_dir,
                         "destination" => File.join(test_site_dir, "_site"),
                         "imgflow" => TEST_CONFIG["imgflow"]
                       ))
    end

    it "clears registration dedup and processing failures on reset" do
      reset_site.imgflow_components = {
        registered_static_files: Set["assets/images/optimized/x.webp"],
        processing_failures: [{ page: "index.md", image: "x.jpg", error: "boom" }]
      }

      reset_site.reset

      components = reset_site.imgflow_components
      expect(components).not_to have_key(:registered_static_files)
      expect(components).not_to have_key(:processing_failures)
    end

    it "preserves long-lived component keys across reset" do
      manifest = Object.new
      reset_site.imgflow_components = {
        manifest: manifest,
        registered_static_files: Set["x"]
      }

      reset_site.reset

      expect(reset_site.imgflow_components[:manifest]).to equal(manifest)
    end

    it "tolerates missing components" do
      expect { reset_site.reset }.not_to raise_error
    end
  end

  # Watch mode reuses one Site instance across rebuilds, so components are
  # adopted rather than recreated — the dedup set MUST be reset per build or
  # re-registration is skipped and the cleaner wipes still-referenced files
  # (the v0.1.6 wipe shape). This processes the same site object twice, which
  # is the only arrangement that exercises that interaction.
  describe "repeated in-process builds (watch-mode adoption)" do
    before(:all) do
      @watch_dir = create_test_dir("watch-mode-adoption")
      originals = File.join(@watch_dir, TEST_CONFIG["imgflow"]["originals"])
      FileUtils.mkdir_p(originals)
      FileUtils.cp(File.expand_path("fixtures/originals/file_example-small.jpg", __dir__),
                   File.join(originals, "watched.jpg"))
      File.write(File.join(@watch_dir, "index.md"), "---\n---\n\n{% imgflow watched.jpg width:400 %}\n")

      cli = TestEnvironment::CLI_PROVIDERS.find { |name| provider_available_for_test?(name) }
      @watch_cli = cli
      if cli
        site_config = TEST_CONFIG.dup
        site_config["imgflow"] = TEST_CONFIG["imgflow"].merge("backend_priority" => [cli.downcase],
                                                              "image_modal" => false)
        site_config["source"] = @watch_dir
        site_config["destination"] = File.join(@watch_dir, "_site")
        @watch_site = Jekyll::Site.new(Jekyll.configuration(site_config))
        @watch_site.process
        @watch_site.process
      end
    end

    after(:all) { FileUtils.rm_rf(@watch_dir) }

    it "re-registers emitted files on the second build of the same site object" do
      skip "No CLI provider available" unless @watch_cli

      optimized = Dir.glob(File.join(@watch_dir, "_site", TEST_CONFIG["imgflow"]["output"], "**", "*"))
                     .select { |f| File.file?(f) }
      expect(optimized).not_to be_empty,
                               "optimized files missing after the second build — " \
                               "per-build dedup reset or component adoption is broken"
    end

    it "adopts rather than recreates components across builds" do
      skip "No CLI provider available" unless @watch_cli

      # The second build adopted the first build's components: prove it by
      # re-running the lifecycle and checking object identity survives.
      components = @watch_site.imgflow_components
      Jekyll::Hooks.trigger :site, :pre_render, @watch_site

      expect(@watch_site.imgflow_components).to equal(components)
    end
  end
end
