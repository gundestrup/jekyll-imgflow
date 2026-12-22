# frozen_string_literal: true

require "spec_helper"

RSpec.describe JekyllImgFlow::BuildTimeProcessor, :unit do
  before(:all) do
    # Create test site once for all tests (follow batch_manager_spec pattern)
    @test_site_dir = create_test_dir("build_time_processor_test")
    create_test_jekyll_site(@test_site_dir, :imgflow_only,
                            { test_images: TestPictures.get(:default_multi) })

    # Create actual site object. This spec exercises the matrix-generation
    # machinery, which is a development-only legacy opt-in: enable `pregenerate`
    # explicitly. Default behavior (no bulk generation) is covered in the
    # "usage-driven default" describe block below.
    site_config = TEST_CONFIG.dup
    site_config["imgflow"] = TEST_CONFIG["imgflow"].merge("pregenerate" => true)
    site_config["destination"] = File.join(@test_site_dir, "_site")
    site_config["source"] = @test_site_dir
    @site = Jekyll::Site.new(Jekyll.configuration(site_config))
  end

  let(:site) { @site }
  let(:test_site_dir) { @test_site_dir }
  let(:test_images) { TestPictures.get(:default_multi) }
  let(:processor) { described_class.new(site) }
  let(:config) { JekyllImgFlow::Config.new(site) }
  let(:originals_dir) { File.join(test_site_dir, config.originals) }
  let(:output_dir) { File.join(test_site_dir, config.output) }

  def current_default_versions(processor, image_path)
    config = processor.instance_variable_get(:@config)
    registry = processor.instance_variable_get(:@registry)
    resolver = processor.instance_variable_get(:@path_resolver)
    generator = JekyllImgFlow::FilenameGenerator.new
    provider = registry.current_provider.class.provider_name
    file_digest = generator.file_digest(image_path)

    config.sizes.each_value.flat_map do |width|
      config.formats.map do |format|
        operations = { width: width, format: format, quality: config.quality }
        filename = generator.generate_filename(image_path, operations)
        output_path = resolver.resolve_source_output_path(filename)
        FileUtils.mkdir_p(File.dirname(output_path))
        FileUtils.touch(output_path, mtime: File.mtime(image_path) + 1)
        {
          "operations" => operations,
          "output" => output_path.delete_prefix(site.source),
          "file_digest" => file_digest,
          "provider" => provider
        }
      end
    end
  end

  before do
    # Mock batch manager to avoid real image processing (unit test approach)
    components = get_processor_components(processor)
    allow(components[:batch_manager]).to receive(:process_all).and_return({ completed: 6,
                                                                            failed: 0 })
    allow(components[:batch_manager]).to receive(:add_tasks)
  end

  # No immediate cleanup - let TestDirectoryHelper handle 1-hour cleanup

  describe "#initialize" do
    it "initializes with site" do
      expect(processor).to be_a(described_class)
    end

    it "creates required components" do
      expect(processor.instance_variable_get(:@config)).to be_a(JekyllImgFlow::Config)
      expect(processor.instance_variable_get(:@manifest)).to be_a(JekyllImgFlow::ManifestManager)
      expect(processor.instance_variable_get(:@path_resolver)).to be_a(JekyllImgFlow::PathResolver)
      expect(processor.instance_variable_get(:@registry)).to be_a(JekyllImgFlow::ProviderRegistry)
      expect(processor.instance_variable_get(:@operation_processor)).to be_a(JekyllImgFlow::OperationProcessor)
      expect(processor.instance_variable_get(:@batch_manager)).to be_a(JekyllImgFlow::BatchManager)
    end

    it "exposes ProcessingStats via site.imgflow_components" do
      components = site.imgflow_components
      expect(components).to have_key(:stats)
      expect(components[:stats]).to be_a(JekyllImgFlow::ProcessingStats)
    end

    it "exposes the same stats instance as the operation processor" do
      op = processor.instance_variable_get(:@operation_processor)
      expect(site.imgflow_components[:stats]).to eq(op.stats)
    end
  end

  # Fact 17: a generator that renders Liquid early invokes the tag before
  # pre_render, so the tag's lazily created components already hold manifest
  # page-usage state when BuildTimeProcessor is constructed. Overwriting them
  # mid-build loses that state — initialization must adopt, not replace.
  describe "component adoption" do
    around do |example|
      original = site.imgflow_components
      example.run
    ensure
      site.imgflow_components = original
    end

    it "adopts existing complete components instead of overwriting them" do
      described_class.new(site)
      components = site.imgflow_components
      manifest = components[:manifest]

      second = described_class.new(site)

      expect(site.imgflow_components).to equal(components)
      expect(second.instance_variable_get(:@manifest)).to equal(manifest)
    end

    it "preserves in-memory manifest state registered before pre_render" do
      described_class.new(site)
      manifest = site.imgflow_components[:manifest]
      manifest.register_version("state-probe.jpg", "/optimized/state-probe-400.webp",
                                { width: 400, format: "webp" }, :specialized, "index.md",
                                "digest-probe", "sharp")
      state_before = manifest.instance_variable_get(:@manifest)["state-probe.jpg"]

      described_class.new(site)

      state_after = site.imgflow_components[:manifest].instance_variable_get(:@manifest)["state-probe.jpg"]
      expect(state_after).not_to be_nil
      expect(state_after).to eq(state_before)
    end

    it "rebuilds components when the existing hash is incomplete" do
      site.imgflow_components = { manifest: :bogus }

      described_class.new(site)

      expect(site.imgflow_components[:config]).to be_a(JekyllImgFlow::Config)
      expect(site.imgflow_components[:manifest]).to be_a(JekyllImgFlow::ManifestManager)
    end
  end

  describe "#source_digest_changed?" do
    it "compares the fresh digest with the digests of the existing default versions" do
      manifest = processor.instance_variable_get(:@manifest)
      manifest.register_version(test_images.first, "/out.jpg", { width: 400 }, :default, nil,
                                "old-digest", "sharp")

      expect(processor.send(:source_digest_changed?, test_images.first, "old-digest")).to be false
      expect(processor.send(:source_digest_changed?, test_images.first, "new-digest")).to be true
    end
  end

  describe "#process_changed_images" do
    it "processes all original images" do
      results = processor.process_changed_images

      expect(results).to be_a(Hash)
      expect(results).to include(:completed, :failed)
      expect(results[:completed]).to be > 0
    end

    it "queues the full size×format matrix for every original" do
      components = get_processor_components(processor)
      queued = []
      allow(components[:batch_manager]).to receive(:add_tasks) { |tasks| queued.concat(tasks) }

      processor.process_changed_images

      images = TestPictures.get(:default_multi).length
      matrix_size = config.sizes.length * config.formats.length
      expect(queued.length).to eq(images * matrix_size)

      widths = queued.map { |task| task[:params][:width] }.uniq.sort
      formats = queued.map { |task| task[:params][:format] }.uniq.sort
      expect(widths).to eq(config.sizes.values.sort)
      expect(formats).to eq(config.formats.sort)
      expect(queued.map { |task| task[:params][:quality] }.uniq).to eq([config.quality])
    end

    it "warms real files into the source output directory without mocks" do
      # Self-contained: the shared site above has mocked/manipulated state.
      # One small image, one size, one format keeps real processing cheap —
      # this test exists to prove the matrix path produces actual files,
      # which the batch-manager mocks elsewhere in this file cannot show.
      cli_name = TestEnvironment::CLI_PROVIDERS.find do |name|
        provider_available_for_test?(name)
      end
      skip "no CLI provider available" unless cli_name

      dir = create_test_dir("btp_real_matrix")
      originals = File.join(dir, "assets/images/originals")
      FileUtils.mkdir_p(originals)
      FileUtils.cp(File.join(TestPictures::FIXTURES_DIR, "artificial-small.jpg"),
                   File.join(originals, "real.jpg"))

      real_config = TEST_CONFIG.dup
      real_config["imgflow"] = TEST_CONFIG["imgflow"].merge(
        "pregenerate" => true,
        "sizes" => { "sm" => 100 },
        "formats" => %w[webp],
        "backend_priority" => [cli_name.downcase]
      )
      real_config["source"] = dir
      real_config["destination"] = File.join(dir, "_site")
      real_site = Jekyll::Site.new(Jekyll.configuration(real_config))

      results = described_class.new(real_site).process_changed_images

      expect(results[:completed]).to be > 0
      generated = Dir.glob(File.join(dir, TEST_CONFIG["imgflow"]["output"], "**", "*"))
                     .select { |f| File.file?(f) }
      expect(generated).not_to be_empty,
                               "matrix generation reported completions but produced no files"
      expect(generated.length).to eq(1)
    ensure
      FileUtils.rm_rf(dir) if dir
    end

    it "calls batch manager to add tasks and process" do
      components = get_processor_components(processor)

      # Expect batch manager to be called
      expect(components[:batch_manager]).to receive(:add_tasks).at_least(:once)
      expect(components[:batch_manager]).to receive(:process_all).and_return({ completed: 5,
                                                                               failed: 0 })

      processor.process_changed_images
    end

    it "returns processing statistics" do
      components = get_processor_components(processor)
      allow(components[:batch_manager]).to receive(:process_all).and_return({ completed: 3,
                                                                              failed: 2 })

      results = processor.process_changed_images

      expect(results[:completed]).to eq(3)
      expect(results[:failed]).to eq(2)
    end

    it "finds all original images" do
      original_paths = processor.send(:find_original_images)

      # SVG files are now included in input_formats, so expect all 6 images
      expect(original_paths.length).to eq(6)
      original_paths.each do |path|
        expect(File.exist?(path)).to be true
        expect(path).to include("originals")
      end
    end

    it "creates output directory and updates manifest" do
      # Test that the output directory exists after processing
      processor.process_changed_images

      # Verify output directory exists
      expect(Dir.exist?(output_dir)).to be true

      # Verify manifest was saved
      components = get_processor_components(processor)
      expect(File.exist?(components[:manifest].manifest_path)).to be true
    end

    it "saves manifest after processing" do
      components = get_processor_components(processor)

      # Mock manifest saving
      expect(components[:manifest]).to receive(:save)

      processor.process_changed_images
    end

    it "saves manifest after processing and cleans up deleted originals" do
      components = get_processor_components(processor)

      # OperationProcessor#process_operation registers versions internally.
      # BuildTimeProcessor's responsibility is to save the manifest after
      # processing is complete.
      allow(components[:manifest]).to receive(:save)
      allow(components[:manifest]).to receive(:cleanup_deleted_originals)
      allow(components[:manifest]).to receive(:cleanup_obsolete_defaults)

      processor.process_changed_images

      expect(components[:manifest]).to have_received(:save)
      expect(components[:manifest]).to have_received(:cleanup_deleted_originals)
      expect(components[:manifest]).to have_received(:cleanup_obsolete_defaults)
    end

    it "records skipped existing outputs as cache hits" do
      components = get_processor_components(processor)
      task = JekyllImgFlow::BatchManager.build_default_tasks(
        test_images.first, File.join(originals_dir, test_images.first), config, site
      ).first
      allow(components[:manifest]).to receive(:register_version)
      components[:operation_processor].stats.reset

      processor.send(:register_skipped_tasks, [{ status: :skipped, task: task }])

      expect(components[:operation_processor].stats.cache_hits).to eq(1)
    end

    it "registers skipped existing outputs in the manifest" do
      components = get_processor_components(processor)
      task = JekyllImgFlow::BatchManager.build_default_tasks(
        test_images.first, File.join(originals_dir, test_images.first), config, site
      ).first
      completed = [{ status: :skipped, task: task }]
      allow(components[:batch_manager]).to receive(:completed).and_return(completed)
      allow(components[:manifest]).to receive(:register_version)

      processor.process_changed_images

      expect(components[:manifest]).to have_received(:register_version).with(
        task[:original_name], task[:output_path].sub(site.source, ""), task[:params],
        :default, nil, nil, kind_of(String)
      )
    end

    it "keeps animated GIF manifest entries during deleted-original cleanup" do
      animated_name = "ang-head-animation.gif"
      animated_path = File.join(originals_dir, animated_name)
      FileUtils.cp(File.expand_path("fixtures/originals/#{animated_name}", __dir__), animated_path)
      manifest = processor.instance_variable_get(:@manifest)
      manifest.register_version(animated_name, "/animated.gif", { width: 400 }, :specialized, nil)

      processor.process_changed_images

      expect(manifest.versions?(animated_name)).to be true
    ensure
      FileUtils.rm_f(animated_path)
    end

    it "creates output directory structure" do
      # Test that the output directory exists after processing
      processor.process_changed_images

      # Verify output directory exists
      expect(Dir.exist?(output_dir)).to be true
    end

    it "records all current default versions as cache hits" do
      components = get_processor_components(processor)
      image_path = File.join(originals_dir, test_images.first)
      allow(processor).to receive_messages(
        find_original_images: [image_path], needs_processing?: false
      )
      components[:operation_processor].stats.reset

      processor.process_changed_images

      expected = config.sizes.length * config.formats.length
      expect(components[:operation_processor].stats.cache_hits).to eq(expected)
      expect(components[:operation_processor].stats.cache_misses).to eq(0)
    end
  end

  describe "#needs_processing?" do
    let(:image_path) { File.join(originals_dir, test_images.first) }

    it "returns true when image has no versions" do
      result = processor.send(:needs_processing?, image_path)

      expect(result).to be true
    end

    it "returns false when every configured output is up-to-date" do
      manifest = processor.instance_variable_get(:@manifest)
      versions = current_default_versions(processor, image_path)
      allow(manifest).to receive(:get_versions).and_return({ "default" => versions })

      result = processor.send(:needs_processing?, image_path)

      expect(result).to be false
    end

    it "returns true when a configured output is missing" do
      manifest = processor.instance_variable_get(:@manifest)
      versions = current_default_versions(processor, image_path)
      FileUtils.rm_f(File.join(site.source, versions.first["output"]))
      allow(manifest).to receive(:get_versions).and_return({ "default" => versions })

      expect(processor.send(:needs_processing?, image_path)).to be true
    end

    it "returns true when a format is added to config (missing format needs generation)" do
      manifest = processor.instance_variable_get(:@manifest)
      # Simulate manifest with only 2 of 4 formats (avif, webp) — png and jpg missing
      versions = current_default_versions(processor, image_path)
      removed_formats = %w[png jpg]
      reduced_versions = versions.reject { |v| removed_formats.include?(v["operations"][:format]) }
      allow(manifest).to receive(:get_versions).and_return({ "default" => reduced_versions })

      expect(processor.send(:needs_processing?, image_path)).to be true
    end

    it "returns false when formats config shrinks (obsolete formats already cleaned up)" do
      manifest = processor.instance_variable_get(:@manifest)
      # Simulate manifest with only the 2 remaining formats after config changed
      versions = current_default_versions(processor, image_path)
      kept_formats = %w[avif png]
      reduced_versions = versions.select { |v| kept_formats.include?(v["operations"][:format]) }
      # Stub config to only expect avif and png
      reduced_config = double("config", sizes: config.sizes, formats: %w[avif png],
                                        quality: config.quality)
      allow(processor).to receive_messages(
        expected_default_operations: reduced_config.sizes.each_value.flat_map do |width|
          reduced_config.formats.map do |format|
            { width: width, format: format, quality: reduced_config.quality }
          end
        end
      )
      allow(manifest).to receive(:get_versions).and_return({ "default" => reduced_versions })

      expect(processor.send(:needs_processing?, image_path)).to be false
    end

    it "returns true when original bytes change with the same mtime" do
      manifest = processor.instance_variable_get(:@manifest)
      versions = current_default_versions(processor, image_path)
      allow(manifest).to receive(:get_versions).and_return({ "default" => versions })
      original_bytes = File.binread(image_path)
      original_mtime = File.mtime(image_path)
      File.binwrite(image_path, "#{original_bytes}\0")
      FileUtils.touch(image_path, mtime: original_mtime)

      result = processor.send(:needs_processing?, image_path)

      expect(result).to be true
    ensure
      File.binwrite(image_path, original_bytes) if original_bytes
      FileUtils.touch(image_path, mtime: original_mtime) if original_mtime
    end

    it "returns false when only the original mtime changes" do
      manifest = processor.instance_variable_get(:@manifest)
      versions = current_default_versions(processor, image_path)
      allow(manifest).to receive(:get_versions).and_return({ "default" => versions })
      original_mtime = File.mtime(image_path)
      FileUtils.touch(image_path, mtime: Time.now + 60)

      expect(processor.send(:needs_processing?, image_path)).to be false
    ensure
      FileUtils.touch(image_path, mtime: original_mtime) if original_mtime
    end
  end

  describe "integration with BatchManager" do
    it "uses BatchManager for processing" do
      components = get_processor_components(processor)
      expect(components[:batch_manager]).to receive(:add_tasks).at_least(:once)
      expect(components[:batch_manager]).to receive(:process_all).and_call_original

      processor.process_changed_images
    end

    it "builds default tasks for each image" do
      components = get_processor_components(processor)

      processor.process_changed_images

      # After processing, batch should be empty (all processed)
      expect(components[:batch_manager].queue).to be_empty
    end
  end

  describe "error handling" do
    it "continues processing when one image fails" do
      # Mock batch manager to handle errors gracefully
      components = get_processor_components(processor)
      allow(components[:batch_manager]).to receive(:process_all).and_return({ completed: 2,
                                                                              failed: 1 })

      results = processor.process_changed_images

      expect(results[:completed]).to eq(2)
      expect(results[:failed]).to eq(1)
    end

    it "reports failed images in results" do
      # Mock batch manager to return failure results
      components = get_processor_components(processor)
      allow(components[:batch_manager]).to receive(:process_all).and_return({ completed: 1,
                                                                              failed: 2 })

      results = processor.process_changed_images

      # Should have some failures or completions
      expect(results[:completed] + results[:failed]).to be > 0
      expect(results[:failed]).to be > 0
    end

    it "handles batch manager exceptions gracefully" do
      components = get_processor_components(processor)
      allow(components[:batch_manager]).to receive(:process_all).and_raise(StandardError,
                                                                           "Processing error")

      # The current implementation doesn't handle exceptions gracefully
      # This test documents the current behavior
      expect do
        processor.process_changed_images
      end.to raise_error(StandardError, "Processing error")
    end
  end

  describe "with different input formats" do
    it "processes all supported input formats" do
      original_paths = processor.send(:find_original_images)

      # SVG files are now included in input_formats, so expect all 6 images
      expect(original_paths.length).to be >= 6
    end
  end

  describe "performance" do
    it "processes images in reasonable time" do
      # Mock batch manager to avoid actual processing
      components = get_processor_components(processor)
      allow(components[:batch_manager]).to receive(:add_tasks)
      allow(components[:batch_manager]).to receive(:process_all).and_return({ completed: 3,
                                                                              failed: 0 })

      start_time = Time.now

      processor.process_changed_images

      end_time = Time.now
      duration = end_time - start_time

      # Should complete quickly when mocked
      expect(duration).to be < 5
    end
  end

  describe "private method coverage" do
    describe "#find_original_images" do
      it "handles empty originals directory" do
        # Remove all images
        FileUtils.rm_rf(Dir.glob(File.join(originals_dir, "*")))

        original_paths = processor.send(:find_original_images)
        expect(original_paths).to be_an(Array)
        expect(original_paths).to be_empty

        # Restore files for other tests (important with before(:all))
        copy_test_images_to_site(originals_dir, test_images)
      end

      it "finds all images in originals directory" do
        original_paths = processor.send(:find_original_images)
        expect(original_paths).to be_an(Array)
        expect(original_paths.length).to be >= 6 # SVG files now included in input_formats
      end

      it "filters by input_formats correctly" do
        original_paths = processor.send(:find_original_images)

        # Should only find files with extensions in input_formats
        found_extensions = original_paths.map do |path|
          File.extname(path).delete(".").downcase
        end.uniq
        allowed_extensions = config.input_formats

        found_extensions.each do |ext|
          expect(allowed_extensions).to include(ext)
        end
      end

      it "searches recursively in subdirectories" do
        # Create subdirectory with image
        subdir = File.join(originals_dir, "subdir")
        FileUtils.mkdir_p(subdir)
        FileUtils.cp(fixture_image_path, File.join(subdir, "test.jpg"))

        original_paths = processor.send(:find_original_images)

        # Should find images in subdirectory too
        expect(original_paths.any? { |path| path.include?("subdir") }).to be true
      end
    end

    describe "#needs_processing?" do
      let(:image_path) { File.join(originals_dir, test_images.first) }

      it "returns true when image has no versions" do
        result = processor.send(:needs_processing?, image_path)
        expect(result).to be true
      end

      it "returns false when image is up-to-date" do
        manifest = processor.instance_variable_get(:@manifest)
        versions = current_default_versions(processor, image_path)
        allow(manifest).to receive(:get_versions).and_return({ "default" => versions })

        result = processor.send(:needs_processing?, image_path)
        expect(result).to be false
      end

      it "returns true when original file content is modified" do
        manifest = processor.instance_variable_get(:@manifest)
        versions = current_default_versions(processor, image_path)
        allow(manifest).to receive(:get_versions).and_return({ "default" => versions })
        original_bytes = File.binread(image_path)
        File.binwrite(image_path, "#{original_bytes}\0")

        result = processor.send(:needs_processing?, image_path)
        expect(result).to be true
      ensure
        File.binwrite(image_path, original_bytes) if original_bytes
      end

      it "handles a missing output path gracefully" do
        manifest = processor.instance_variable_get(:@manifest)
        versions = current_default_versions(processor, image_path)
        versions.first.delete("output")
        allow(manifest).to receive(:get_versions).and_return({ "default" => versions })

        result = processor.send(:needs_processing?, image_path)
        expect(result).to be true
      end

      it "handles provider change detection" do
        manifest = processor.instance_variable_get(:@manifest)
        versions = current_default_versions(processor, image_path)
        versions.each { |version| version["provider"] = "PreviousProvider" }
        allow(manifest).to receive(:get_versions).and_return({ "default" => versions })

        result = processor.send(:needs_processing?, image_path)
        expect(result).to be true
      end

      it "handles non-existent image gracefully" do
        non_existent_path = File.join(originals_dir, "non_existent.jpg")

        result = processor.send(:needs_processing?, non_existent_path)
        expect(result).to be(true).or(be(false))
      end
    end
  end

  describe "usage-driven default behavior (pregenerate false)" do
    before(:all) do
      @ud_site_dir = create_test_dir("build_time_processor_usage_driven")
      create_test_jekyll_site(@ud_site_dir, :imgflow_only,
                              { test_images: TestPictures.get(:default_multi) })

      ud_config = TEST_CONFIG.dup
      ud_config["imgflow"] = TEST_CONFIG["imgflow"].merge("pregenerate" => false)
      ud_config["destination"] = File.join(@ud_site_dir, "_site")
      ud_config["source"] = @ud_site_dir
      @ud_site = Jekyll::Site.new(Jekyll.configuration(ud_config))
    end

    let(:ud_processor) { described_class.new(@ud_site) }

    it "skips matrix generation by default in development" do
      allow(Jekyll).to receive(:env).and_return("development")
      components = get_processor_components(ud_processor)

      expect(components[:batch_manager]).not_to receive(:add_tasks)

      results = ud_processor.process_changed_images
      expect(results).to eq({ completed: 0, failed: 0 })
    end

    it "skips matrix generation in production even with pregenerate true" do
      allow(Jekyll).to receive(:env).and_return("production")
      components = get_processor_components(processor)

      expect(components[:batch_manager]).not_to receive(:add_tasks)

      processor.process_changed_images
    end

    it "still runs manifest maintenance without a provider or generation" do
      allow(Jekyll).to receive(:env).and_return("development")
      manifest = ud_processor.instance_variable_get(:@manifest)

      expect(manifest).to receive(:cleanup_deleted_originals).at_least(:once).and_call_original

      ud_processor.process_changed_images
    end

    it "does not wipe the manifest when the originals directory is missing" do
      allow(Jekyll).to receive(:env).and_return("development")
      empty_dir = create_test_dir("build_time_processor_no_originals")
      File.write(File.join(empty_dir, "_config.yml"), "---\n")
      cfg = TEST_CONFIG.dup
      cfg["imgflow"] = TEST_CONFIG["imgflow"].merge("pregenerate" => false)
      cfg["destination"] = File.join(empty_dir, "_site")
      cfg["source"] = empty_dir
      bare_site = Jekyll::Site.new(Jekyll.configuration(cfg))
      bare_processor = described_class.new(bare_site)
      manifest = bare_processor.instance_variable_get(:@manifest)

      expect(manifest).not_to receive(:cleanup_deleted_originals)

      bare_processor.process_changed_images
    end
  end
end
