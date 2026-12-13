# frozen_string_literal: true

module JekyllImgFlow
  # Shared registration of generated/fallback files as Jekyll::StaticFile
  # objects so Jekyll copies them to _site during the write phase.
  #
  # The optimized output directory is excluded from normal collection in every
  # environment, and originals are filtered out of the publishable set when
  # `publish_originals` is false — so every file ImgFlow output depends on must
  # be registered explicitly through here. Registration is independent of
  # provider availability.
  #
  # Deduplication uses a per-build Set stored in site.imgflow_components, which
  # is rebuilt every build in the pre_render hook — matching the per-build
  # lifecycle of site.static_files itself.
  module StaticFileRegistrar
    module_function

    # Register a file as a static file.
    # @param site [Jekyll::Site] the site being built
    # @param path [String] absolute path, or source-relative path with or
    #   without a leading slash
    # @return [String, nil] the source-relative path when the file is
    #   registered (or already registered), nil when the path is not a
    #   registrable file inside site.source
    def register(site, path)
      return unless site.is_a?(Jekyll::Site)

      relative = normalize_relative_path(site, path)
      return unless relative
      return relative if dedup_set(site).include?(relative)

      # Reader-created static files use a leading slash; manually created ones
      # do not. Normalize both sides before comparing.
      existing = site.static_files.any? do |sf|
        sf.relative_path.delete_prefix("/") == relative
      end
      site.static_files << build_static_file(site, relative) unless existing
      dedup_set(site) << relative
      relative
    end

    # Normalize an absolute or source-relative path to a slashless
    # source-relative path, or return nil when the path is not a file inside
    # site.source.
    def normalize_relative_path(site, path)
      return if path.nil? || path.to_s.empty?

      source = File.expand_path(site.source)
      expanded = expand_within_source(source, path)
      return unless expanded
      return unless File.file?(expanded)

      expanded.delete_prefix("#{source}/")
    end

    def expand_within_source(source, path)
      expanded = if path.start_with?(source)
                   File.expand_path(path)
                 else
                   File.expand_path(path.delete_prefix("/"), source)
                 end
      return unless expanded.start_with?("#{source}/")

      expanded
    end

    # Build a StaticFile the way Jekyll's Reader does: the directory is
    # source-relative with a leading slash (root-level files get ""), matching
    # reader-created entries so downstream consumers see consistent paths.
    def build_static_file(site, relative)
      dir = File.dirname(relative)
      dir = "" if dir == "."
      dir = "/#{dir}" unless dir.empty?
      Jekyll::StaticFile.new(site, site.source, dir, File.basename(relative))
    end

    def dedup_set(site)
      components = site.respond_to?(:imgflow_components) ? site.imgflow_components : nil
      if components
        components[:registered_static_files] ||= Set.new
      else
        site.instance_variable_get(:@imgflow_registered_files) ||
          site.instance_variable_set(:@imgflow_registered_files, Set.new)
      end
    end
  end
end
