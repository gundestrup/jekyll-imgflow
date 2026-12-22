# frozen_string_literal: true

module JekyllImgFlow
  module Gallery
    # OperationProcessor for the gallery: generated files go to the gallery output
    # directory in a sub-folder that mirrors the gallery folder (not the
    # site-relative original path).
    class OperationProcessor < JekyllImgFlow::OperationProcessor
      def initialize(provider, path_resolver, manifest, config, originals_prefix)
        super(provider, path_resolver, manifest, config)
        @originals_prefix = "#{originals_prefix.chomp('/')}/"
      end

      def output_subdir(original_name)
        relative = original_name.delete_prefix(@originals_prefix)
        File.dirname(relative).then { |dir| dir == "." ? nil : dir }
      end
    end

    # Produces gallery image variants through the shared ImgFlow components
    # (provider, manifest, filename scheme, static-file registration) using the
    # gallery's own originals/output directories and sizes.
    class Engine
      # Memoized per site in the shared component hash, so it follows the same
      # lifecycle as the rest of the engine.
      def self.for(site)
        components = components_for(site)
        components[:gallery] ||= new(site, components)
      end

      def self.components_for(site)
        BuildTimeProcessor.new(site) unless site.imgflow_components.is_a?(Hash) && site.imgflow_components[:config]
        site.imgflow_components
      end

      attr_reader :settings

      def initialize(site, components)
        @site = site
        @components = components
        @settings = Settings.new(components[:config])
        @config = scoped_config(components[:config])
        @path_resolver = PathResolver.new(@config)
        @failed = Set.new
        @processor = build_processor
      end

      # Generate the images that are missing on `gallery.jobs` threads, so that
      # rendering finds them ready. Only for local tools: the HTTP providers are
      # services that should not be flooded with parallel requests.
      # @param photos [Array] photos with `path` and `variants`
      def prewarm(photos)
        provider = @components[:provider]
        return unless @processor && @settings.jobs > 1 && provider.is_a?(Providers::CliBase)

        jobs = missing_jobs(photos)
        return if jobs.empty?

        workers = Array.new([@settings.jobs, jobs.size].min) { worker_for(provider) }
        Prewarm.new(workers, @processor, @components[:manifest]).run(jobs)
      end

      # @param photo_path [String] path relative to the gallery root
      # @param role [String] thumb, view or big
      # @return [String] site-relative, percent-encoded URL path (no baseurl)
      def predicted_url(photo_path, role, width)
        _filename, _subdir, relative = locate(photo_path, role, width)
        url_for(relative)
      end

      # Generate (or reuse) the variant, register it for publication, return its URL.
      def variant_url(photo_path, role, width, page_path = "unknown")
        input = input_path(photo_path)
        raise ArgumentError, "Gallery image not found: #{photo_path}" unless File.file?(input)

        filename, subdir, relative = locate(photo_path, role, width)
        output = @path_resolver.resolve_source_output_path(filename, subdir)
        ensure_variant(photo_path, input, output, params_for(role, width), page_path)
        return unless StaticFileRegistrar.register(@site, output)

        url_for(relative)
      end

      private

      def scoped_config(config)
        config.scoped(originals: @settings.originals, output: @settings.output,
                      sizes: @settings.sizes, formats: [@settings.format],
                      quality: @settings.quality_for("view"))
      end

      def build_processor
        provider = @components[:provider]
        processor_for(provider, @components[:manifest]) if provider
      end

      def processor_for(provider, manifest)
        processor = OperationProcessor.new(provider, @path_resolver, manifest, @config, @settings.originals)
        processor.stats = @components[:stats] if @components[:stats]
        processor
      end

      # A provider of its own for one thread; the manifest stays with the caller.
      def worker_for(provider)
        Tags::TagRegistry.get_tag(:resize) # discover the tags before the threads start
        processor_for(provider.class.new(provider.config), nil)
      end

      # Small photos have roles of the same width, which may share one output file.
      def missing_jobs(photos)
        jobs = photos.flat_map do |photo|
          photo.variants.filter_map { |role, size| missing_job(photo.path, role, size["width"]) }
        end
        jobs.uniq(&:output)
      end

      def missing_job(photo_path, role, width)
        filename, subdir, = locate(photo_path, role, width)
        output = @path_resolver.resolve_source_output_path(filename, subdir)
        params = params_for(role, width)
        input = input_path(photo_path)
        key = manifest_key(photo_path)
        digest = digest_for(input)
        return if ready?(key, params, digest, output)

        Prewarm::Job.new(key: key, params: params, digest: digest, input: input, output: output)
      end

      def ready?(key, params, digest, output)
        type = @config.determine_version_type(params)
        @components[:manifest].version_exists?(key, params, type, digest) && File.file?(output)
      end

      def params_for(role, width)
        { width: width, format: @settings.format, quality: @settings.quality_for(role) }
      end

      def input_path(photo_path)
        File.join(@settings.root(@site), photo_path)
      end

      # The manifest key is the site-relative path of the original — the same
      # key the engine uses for any input outside the main originals directory,
      # so gallery originals never collide with website originals.
      def manifest_key(photo_path)
        "#{@settings.originals}/#{photo_path}"
      end

      def locate(photo_path, role, width)
        filename = @components[:filename_generator].generate_filename(photo_path, params_for(role, width))
        subdir = File.dirname(photo_path).then { |dir| dir == "." ? nil : dir }
        [filename, subdir, @path_resolver.resolve_relative_output_path(filename, subdir)]
      end

      def url_for(relative)
        "/#{UrlHelpers.encode(relative)}"
      end

      def ensure_variant(photo_path, input, output, params, page_path)
        key = manifest_key(photo_path)
        digest = digest_for(input)
        type = @config.determine_version_type(params)
        manifest = @components[:manifest]
        if ready?(key, params, digest, output)
          @components[:stats]&.record_cache_hit
          manifest.update_page_usage(key, params, type, page_path)
        else
          attempt_once([output, digest]) { process(key, params, digest, input, page_path) }
        end
      end

      # Many pages show the same photo: a failing one is tried and reported once,
      # not on every page. It stays in the set unless the block succeeds.
      def attempt_once(attempt)
        return unless @failed.add?(attempt)

        yield
        @failed.delete(attempt)
      end

      def process(key, params, digest, input, page_path)
        unless @processor
          Jekyll.logger.warn "ImgFlow:", "No image provider available — gallery image skipped."
          return
        end

        operation = { type: :resize, params: params, file_digest: digest, force_processing: true }
        @processor.process_operation(key, operation, input, page_path)
      end

      # Digests live in the shared manifest (keyed by path, mtime and size),
      # so unchanged photos are not re-hashed on every build.
      def digest_for(path)
        relative = path.delete_prefix("#{@settings.root(@site)}/")
        @components[:manifest].file_digest_for(manifest_key(relative), path)
      end
    end
  end
end
