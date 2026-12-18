# frozen_string_literal: true

require "benchmark"

module JekyllImgFlow
  module Gallery
    # OperationProcessor for the gallery: same engine, two differences —
    # generated files go to the gallery output directory in a sub-folder that
    # mirrors the gallery folder (not the site-relative original path), and a
    # `crop: "1:1"` param produces a centred square thumbnail by chaining the
    # existing crop and resize operations (provider independent).
    class OperationProcessor < JekyllImgFlow::OperationProcessor
      def initialize(provider, path_resolver, manifest, config, originals_prefix)
        super(provider, path_resolver, manifest, config)
        @originals_prefix = "#{originals_prefix.chomp('/')}/"
      end

      def output_subdir(original_name)
        relative = original_name.delete_prefix(@originals_prefix)
        File.dirname(relative).then { |dir| dir == "." ? nil : dir }
      end

      def process_image(type, input_path, output_path, params)
        return super unless params[:crop]

        elapsed = Benchmark.measure { square_thumbnail(input_path, output_path, params) }
        @stats.record_operation_time(type, elapsed.real)
        @stats.record_cache_miss
        record_compression_ratio(input_path, output_path, params)
      end

      private

      def square_thumbnail(input_path, output_path, params)
        operations = [
          { type: :crop, params: { ratio: params[:crop] } },
          { type: :resize, params: params.except(:crop) }
        ]
        process_batch_operations(operations, input_path, output_path)
      end
    end

    # Produces gallery image variants through the shared ImgFlow components
    # (provider, manifest, filename scheme, static-file registration) using the
    # gallery's own originals/output directories and sizes.
    class Engine
      SQUARE = "1:1"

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
        @digests = {}
        @processor = build_processor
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
        return unless provider

        processor = OperationProcessor.new(provider, @path_resolver, @components[:manifest],
                                           @config, @settings.originals)
        processor.stats = @components[:stats] if @components[:stats]
        processor
      end

      def params_for(role, width)
        params = { width: width, format: @settings.format, quality: @settings.quality_for(role) }
        params[:crop] = SQUARE if role == Sizing::THUMB
        params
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
        if manifest.version_exists?(key, params, type, digest) && File.file?(output)
          @components[:stats]&.record_cache_hit
          manifest.update_page_usage(key, params, type, page_path)
        else
          process(key, params, digest, input, page_path)
        end
      end

      def process(key, params, digest, input, page_path)
        unless @processor
          Jekyll.logger.warn "ImgFlow:", "No image provider available — gallery image skipped."
          return
        end

        operation = { type: :resize, params: params, file_digest: digest, force_processing: true }
        @processor.process_operation(key, operation, input, page_path)
      end

      # One SHA-256 per file per (path, mtime, size): three variants share it.
      def digest_for(path)
        stat = File.stat(path)
        @digests[[path, stat.mtime.to_f, stat.size]] ||= @components[:filename_generator].file_digest(path)
      end
    end
  end
end
