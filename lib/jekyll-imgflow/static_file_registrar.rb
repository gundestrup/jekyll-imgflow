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

      site.static_files << build_static_file(site, relative) unless listed?(site, relative)
      dedup_set(site) << relative
      relative
    end

    # Whether site.static_files already holds the file (added by the reader or
    # another plugin). Looks it up in an index of the list's paths instead of
    # scanning the list, which made registering N files cost N² comparisons.
    # The index follows the list while it only grows, and is rebuilt when the
    # list is replaced (Site#reset) or anything already indexed moved or went
    # away (reject! filters).
    def listed?(site, relative)
      files = site.static_files
      index = static_index(site)
      index.replace(empty_index(files)) unless appended_only?(index, files)
      # Reader-created static files use a leading slash; manually created ones
      # do not. Index both without it.
      files[index[:size]..].each { |sf| index[:paths] << sf.relative_path.delete_prefix("/") }
      index.update(size: files.length, last: files.last)
      index[:paths].include?(relative)
    end

    # True when files is the indexed list with entries only added at its end:
    # removing an entry shifts the last indexed one or shortens the list.
    def appended_only?(index, files)
      size = index[:size]
      return false unless index[:list].equal?(files) && files.length >= size

      size.zero? || files[size - 1].equal?(index[:last])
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
      per_build(site, :registered_static_files) { Set.new }
    end

    def static_index(site)
      per_build(site, :static_file_index) { empty_index(nil) }
    end

    def empty_index(list)
      { list: list, size: 0, last: nil, paths: Set.new }
    end

    # Per-build state kept in site.imgflow_components (cleared on reset), or
    # on the site itself when the components are not set up.
    def per_build(site, key)
      components = site.respond_to?(:imgflow_components) ? site.imgflow_components : nil
      return components[key] ||= yield if components

      ivar = :"@imgflow_#{key}"
      site.instance_variable_get(ivar) || site.instance_variable_set(ivar, yield)
    end
  end
end
