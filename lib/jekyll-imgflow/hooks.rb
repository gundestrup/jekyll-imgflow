# frozen_string_literal: true

require "fileutils"

module JekyllImgFlow
  # Initialize ImgFlow components on site
  Jekyll::Hooks.register :site, :after_init do |site|
    Jekyll.logger.info "🔌 ImgFlow: Initializing components on site"

    # Add imgflow_components attribute to site if not already present
    unless site.respond_to?(:imgflow_components)
      site.define_singleton_method(:imgflow_components) { @imgflow_components }
      site.define_singleton_method(:imgflow_components=) { |value| @imgflow_components = value }
    end

    if site.respond_to?(:config) && site.is_a?(Jekyll::Site)
      config = Config.new(site)
      HooksSetup.validate_image_directories(site, config)
      HooksSetup.exclude_generated_directories(site, config)
      HooksSetup.warn_on_include_collision(site, config)
      RenderCache.remember_config(site)
    end

    # Components will be initialized on first use (lazy loading)
    Jekyll.logger.info "✅ ImgFlow: Components ready for initialization"
  end

  # Per-build state reset. Components can persist across watch rebuilds (and
  # are adopted rather than overwritten in pre_render), but registration dedup
  # and processing-failure tracking must not outlive the build that produced
  # them: reset wipes site.static_files, so the dedup set must empty with it,
  # and a fixed image must not keep failing later production builds.
  Jekyll::Hooks.register :site, :after_reset do |site|
    HooksSetup.reset_per_build_state(site) if site.is_a?(Jekyll::Site)
  end

  # Filter originals out of the publishable static-file set after reading.
  # Originals are NOT added to `exclude`: jekyll-watch converts exclusions
  # into filesystem ignores, which would stop image edits from triggering
  # rebuilds. Post-read filtering keeps them watch-visible while unpublished.
  Jekyll::Hooks.register :site, :post_read do |site|
    HooksSetup.filter_originals_from_static_files(site) if site.is_a?(Jekyll::Site)
  end

  # BuildTimeProcessor runs BEFORE template rendering - ideal architecture
  Jekyll::Hooks.register :site, :pre_render do |site|
    Jekyll.logger.info "🔌 ImgFlow pre_render hook - creating default versions"

    HooksSetup.apply_render_cache(site) if site.is_a?(Jekyll::Site)

    # Initialize and run BuildTimeProcessor
    build_time_processor = BuildTimeProcessor.new(site)
    results = build_time_processor.process_changed_images

    HooksSetup.warn_on_http_provider_without_published_originals(site)

    # Only claim generation/saving when the matrix actually did work: in
    # usage-driven mode nothing is generated up front, and a fully cached
    # matrix run also produces no new versions.
    if results && (results[:completed].to_i + results[:failed].to_i).positive?
      Jekyll.logger.info "✅ ImgFlow: Default versions created and manifest saved"
    else
      Jekyll.logger.info "✅ ImgFlow: image cache check complete (no default versions generated)"
    end
  end

  # Save final manifest after template rendering (single writer)
  Jekyll::Hooks.register :site, :post_write, priority: :normal do |site|
    Jekyll.logger.info "🔌 ImgFlow post_write hook - saving final manifest with page usage"

    if site.imgflow_components && site.imgflow_components[:manifest]
      manifest = site.imgflow_components[:manifest]
      RenderCache.persist(site)
      manifest.prune_page_usage(site.imgflow_components[:render_candidates] || [])
      manifest.save
      Jekyll.logger.info "✅ ImgFlow: Final manifest saved with all page usage data"
    else
      Jekyll.logger.warn "⚠️  ImgFlow: No manifest found to save"
    end

    if site.is_a?(Jekyll::Site)
      HooksSetup.warn_on_unpublished_original_references(site)
      HooksSetup.fail_on_production_processing_errors(site)
    end
  end

  # Inject modal CSS/JS into pages that contain data-imgflow-modal triggers
  %i[pages documents].each do |type|
    Jekyll::Hooks.register type, :post_render do |doc|
      next unless doc.output&.include?("data-imgflow-modal")

      doc.output = ModalAssets.inject(doc.output, Texts.for(Config.new(doc.site), page: doc.data).modal)
    end
  end

  # One-time and per-build setup helpers extracted from the hook blocks to
  # keep them readable and testable.
  module HooksSetup
    module_function

    # Clear per-build keys from persistent components. The sets themselves are
    # lazily recreated by the registrar/failure tracker on next use.
    def reset_per_build_state(site)
      components = site.respond_to?(:imgflow_components) ? site.imgflow_components : nil
      return unless components.is_a?(Hash)

      components.delete(:registered_static_files)
      components.delete(:static_file_index)
      components.delete(:processing_failures)
      components.delete(:render_context)
      components.delete(:render_pending)
      components.delete(:render_candidates)
    end

    # Validate the configured image directories and normalize them for
    # exclusion. Reject configurations that cannot work with usage-driven
    # filtering: source-root directories, parent-escaping `..` components,
    # symlinked trees escaping the source, and nesting between any of
    # originals, output, and cache_dir — output inside originals would be
    # rescanned as input, originals inside output would be excluded from
    # collection, and cache inside output would let output invalidation
    # delete the manifest.
    def validate_image_directories(site, config)
      normalized = {}
      image_directory_settings(config).each do |key, value|
        normalized[key] = validate_subdirectory_shape(key, value.to_s)
        validate_containment(site, key, normalized[key]) if site.is_a?(Jekyll::Site)
      end
      validate_disjoint_directories(normalized)
    end

    # The directories that must stay disjoint: the main originals/output/cache,
    # plus the gallery's own originals/output when the gallery is enabled.
    def image_directory_settings(config)
      settings = { "originals" => config.originals, "output" => config.output,
                   "cache_dir" => config.cache_dir }
      return settings unless Gallery::Settings.enabled?(config)

      gallery = Gallery::Settings.new(config)
      settings.merge("gallery.originals" => gallery.originals, "gallery.output" => gallery.output)
    end

    # Directories whose generated content is registered explicitly at render
    # time and therefore excluded from normal Jekyll collection.
    def generated_directories(config)
      directories = [config.output, config.cache_dir]
      directories << Gallery::Settings.new(config).output if Gallery::Settings.enabled?(config)
      directories
    end

    # Lexical shape: a dedicated subdirectory without parent escapes. Leading
    # slashes are stripped because every consumer joins the value onto
    # site.source, so they are already relative in effect.
    def validate_subdirectory_shape(key, value)
      normalized = value.gsub(%r{\A/+}, "").chomp("/")
      if normalized.empty?
        raise ArgumentError,
              "imgflow.#{key} must not be the site source root; " \
              "usage-driven filtering requires a dedicated subdirectory."
      end
      return normalized unless normalized.split("/").include?("..")

      raise ArgumentError,
            "imgflow.#{key} must not contain '..' (#{value.inspect}); " \
            "usage-driven filtering requires a directory inside the site source."
    end

    # Physical containment: a clean lexical path can still escape the source
    # through a symlinked directory. Resolve the deepest existing ancestor
    # (the directory itself may not exist yet at after_init) and re-append
    # the missing tail before comparing against the real source path.
    def validate_containment(site, key, normalized)
      source_real = File.realpath(site.source)
      resolved = resolve_through_existing_ancestor(File.join(source_real, normalized))
      return if resolved.start_with?("#{source_real}/")

      raise ArgumentError,
            "imgflow.#{key} (#{normalized}) resolves outside the site source " \
            "(#{resolved}) — symlinked image directories must stay inside the source."
    end

    def resolve_through_existing_ancestor(candidate)
      missing = []
      probe = candidate
      until File.exist?(probe) || File.symlink?(probe)
        missing.unshift(File.basename(probe))
        parent = File.dirname(probe)
        break if parent == probe

        probe = parent
      end
      resolved = File.realpath(probe)
      missing.empty? ? resolved : File.join(resolved, *missing)
    end

    def validate_disjoint_directories(normalized)
      normalized.keys.combination(2).each do |first, second|
        a = normalized[first]
        b = normalized[second]
        nested = a == b || a.start_with?("#{b}/") || b.start_with?("#{a}/")
        next unless nested

        raise ArgumentError,
              "imgflow.#{first} (#{a}) and imgflow.#{second} (#{b}) must not nest; " \
              "usage-driven filtering requires disjoint directories."
      end
    end

    # Exclude the output and cache directories from normal Jekyll collection
    # in every environment. Intended files are registered explicitly during
    # rendering instead — exclusion is what keeps unreferenced files out of
    # _site. The directories are created when missing because jekyll-watch
    # only builds ignore regexes for excluded paths that exist when the
    # listener starts.
    #
    # The exclusion array must be mutated in place: jekyll-watch derives its
    # ignore list from the original options array, so replacing the array
    # would disconnect the watcher and leave generated output watched,
    # causing rebuild loops.
    def exclude_generated_directories(site, config)
      exclude = site.config["exclude"] ||= []
      generated_directories(config).each do |dir|
        pattern = exclusion_pattern(dir)
        next if pattern.empty?

        # Normally already added by DefaultExcludes before the site existed;
        # appending here would make Jekyll empty .jekyll-cache every build.
        exclude << pattern unless exclude.include?(pattern) || exclude.include?(dir)
        # jekyll-watch only ignores excluded directories that exist when it starts.
        FileUtils.mkdir_p(File.join(site.source, dir.gsub(%r{\A/+}, "")))
      end
    end

    # Directory exclusion patterns need a trailing slash: a slashless
    # `assets/images/originals` also matches the sibling `originals2`.
    def exclusion_pattern(dir)
      normalized = dir.to_s.gsub(%r{\A/+}, "").chomp("/")
      normalized.empty? ? "" : "#{normalized}/"
    end

    # An explicit user `include` can override the exclusion and republish the
    # whole output directory. Respect the user's intent but make it visible.
    def warn_on_include_collision(site, config)
      includes = Array(site.config["include"])
      generated_directories(config).each do |dir|
        normalized = dir.to_s.gsub(%r{\A/+}, "").chomp("/")
        collision = includes.find do |inc|
          inc_normalized = inc.to_s.gsub(%r{\A/+}, "").chomp("/")
          inc_normalized == normalized || normalized.start_with?("#{inc_normalized}/") ||
            inc_normalized.start_with?("#{normalized}/")
        end
        next unless collision

        Jekyll.logger.warn "⚠️  ImgFlow: include `#{collision}` overlaps excluded `#{normalized}/` — " \
                           "Jekyll's include takes precedence and can republish unreferenced files."
      end
    end

    # Remove originals from the publishable static-file set when
    # publish_originals is false. Files remain on disk as processing inputs
    # and stay watch-visible; tag-emitted original fallbacks are re-registered
    # individually during rendering.
    def filter_originals_from_static_files(site)
      config = Config.new(site)
      prefixes = unpublished_originals_prefixes(config)
      return if prefixes.empty?

      before = site.static_files.length
      site.static_files.reject! do |sf|
        relative = sf.relative_path.delete_prefix("/")
        prefixes.any? { |prefix| relative.start_with?(prefix) }
      end
      removed = before - site.static_files.length
      Jekyll.logger.info "🔌 ImgFlow: filtered #{removed} unpublished original(s) from output" if removed.positive?
    end

    # Gallery originals are never published (the gallery always generates its
    # own variants); the main originals follow `publish_originals`.
    def unpublished_originals_prefixes(config)
      directories = []
      directories << config.originals unless config.publish_originals
      directories << Gallery::Settings.new(config).originals if Gallery::Settings.enabled?(config)
      directories.map { |dir| "#{dir.to_s.gsub(%r{\A/+}, '').chomp('/')}/" }
    end

    # The persistent render cache: decide per gallery page whether its whole
    # render input is unchanged and seed Jekyll's regenerator with the answer.
    # The site's own pages always render, also with --incremental, so that
    # their tags register the images they use.
    # Skipped pages keep the file already in the destination and their images
    # are published from the manifest's page usage instead of re-running their
    # tags; re-rendered pages re-register exactly what they use.
    def apply_render_cache(site)
      manifest = (site.imgflow_components || {})[:manifest]
      candidates_map = {}
      rendered_keys = []
      skipped_keys = []

      each_renderable(site) do |item, key, candidates|
        candidates.each { |candidate| candidates_map[candidate] = key }
        (render_item?(site, item, key) ? rendered_keys : skipped_keys).concat(candidates)
      end

      return unless manifest

      publish_for_skipped(site, manifest, skipped_keys, candidates_map)
      manifest.reset_page_usage(rendered_keys)
      site.imgflow_components[:render_candidates] = candidates_map.keys
    end

    def render_item?(site, item, key)
      return false if item.respond_to?(:write?) && !item.write?
      return RenderCache.force(site, key) unless RenderCache.gallery_item?(item)

      RenderCache.decide(site, key, item.destination(site.dest), item.data, item.content.to_s)
    end

    def each_renderable(site)
      site.pages.each do |page|
        yield page, site.in_source_dir(page.relative_path), candidates_for(page)
      end
      site.collections.each_value do |collection|
        collection.docs.each { |doc| yield doc, doc.path, candidates_for(doc) }
      end
    end

    # The strings page-usage entries are written with (a document's path data
    # or its URL). Match on all of them so old manifests keep working.
    def candidates_for(item)
      [item.url, (item.relative_path if item.respond_to?(:relative_path)), item.path]
        .compact.map(&:to_s).uniq
    end

    # Publish the images of skipped pages from the persisted page usage. A
    # missing generated file forces its pages to re-render, where the tags
    # regenerate it.
    def publish_for_skipped(site, manifest, skipped_keys, candidates_map)
      manifest.outputs_used_by(skipped_keys).each do |output, used|
        if File.file?(site.in_source_dir(output.delete_prefix("/")))
          StaticFileRegistrar.register(site, output)
        else
          used.each do |candidate|
            key = candidates_map[candidate]
            RenderCache.force(site, key) if key
          end
        end
      end
    end

    # HTTP providers (imgproxy/weserv/flyimg) fetch originals over HTTP. With
    # publish_originals false the _site copy that used to serve them is gone,
    # so they depend on a warm cache or an independent origin for originals.
    def warn_on_http_provider_without_published_originals(site)
      components = site.imgflow_components
      return unless components

      config = components[:config]
      provider = components[:provider]
      return unless config && provider
      return if config.publish_originals
      return unless provider.is_a?(JekyllImgFlow::Providers::HttpBase)

      Jekyll.logger.warn "⚠️  ImgFlow: #{provider.class.provider_name} fetches originals over HTTP, " \
                         "but publish_originals is false. HTTP providers are a warm-cache mechanism: " \
                         "generate in development before deploying, or processing of new/changed " \
                         "images will fail."
    end

    # Scan rendered HTML for references to the originals directory. Any such
    # reference is a broken link when originals are unpublished — permanent
    # validation, not just migration aid.
    def warn_on_unpublished_original_references(site)
      config = Config.new(site)
      return if config.publish_originals

      prefix = config.originals.to_s.gsub(%r{\A/+}, "").chomp("/")
      needle = "/#{prefix}/"
      offenders = {}
      Dir.glob(File.join(site.dest, "**", "*.html")).each do |html_file|
        next unless File.read(html_file).include?(needle)

        offenders[html_file.sub("#{site.dest}/", "")] = true
      end
      return if offenders.empty?

      names = offenders.keys.first(10)
      Jekyll.logger.warn "⚠️  ImgFlow: #{offenders.size} page(s) reference unpublished originals " \
                         "(#{needle}…) — these links will break: #{names.join(', ')}" \
                         "#{', …' if offenders.size > 10}. " \
                         "Migrate to {% imgflow %} tags or set publish_originals: true."
    end

    # In production, image processing failures mean broken output. Fail the
    # build loudly instead of silently deploying pages with missing images.
    def fail_on_production_processing_errors(site)
      return unless Jekyll.env == "production"

      failures = site.imgflow_components&.dig(:processing_failures)
      return if failures.nil? || failures.empty?

      details = failures.first(10).map { |f| "  #{f[:page]}: #{f[:error]}" }.join("\n")
      raise Jekyll::Errors::FatalException,
            "ImgFlow: #{failures.size} image(s) failed to process — refusing to deploy " \
            "broken output:\n#{details}#{"\n  …" if failures.size > 10}"
    end
  end
end
