# frozen_string_literal: true

require "digest"

module JekyllImgFlow
  # Persistent render cache. Jekyll renders every page on every build and has
  # no cache for generated pages; this module fingerprints each rendered item
  # and feeds the decision to Jekyll's regenerator (`site.regenerator.cache`),
  # the framework's seam for "render or skip". An item whose whole render input
  # is unchanged is skipped and the file already in the destination is kept.
  #
  # A fingerprint covers the item's baked data and content plus a site-wide
  # context digest: the configuration, the template and plugin sources, the
  # navigation index and the list of future-dated posts. Nothing depends on the
  # clock alone: templates filter future posts with `d.date <= site.time`, which
  # changes exactly when a future post crosses its date (the future-post list
  # is part of the digest), and only an item whose own content renders
  # `site.time` (jekyll-feed's `<updated>`) gets the clock in its fingerprint.
  # Nothing environment-specific reaches rendering either, so development and
  # production share the cache: a production build after a development build
  # rebuilds only what actually changed.
  module RenderCache
    # Configuration keys that change every build or only affect the host.
    VOLATILE_CONFIG = %w[time source destination incremental profile
                         disable_disk_cache unpublished safe lsi].freeze

    module_function

    # The fingerprints decided during this build, keyed by regenerator key.
    def pending(site)
      components = site.imgflow_components ||= {}
      components[:render_pending] ||= {}
    end

    # The site-wide part of every fingerprint (stable during one build).
    def context_digest(site)
      components = site.imgflow_components ||= {}
      components[:render_context] ||= begin
        parts = ["imgflow:#{JekyllImgFlow::VERSION}", "jekyll:#{Jekyll::VERSION}",
                 config_digest(site), source_digest(site), index_digest(site),
                 future_posts_digest(site)]
        Digest::SHA256.hexdigest(parts.join("\n"))
      end
    end

    # Decide whether an item renders and seed the regenerator with the answer.
    # @param key [String] the regenerator key (document.path for documents,
    #   site.in_source_dir(page.relative_path) for pages)
    # @param destination [String] absolute path of the item's output file
    # @return [Boolean] true when the item must render
    def decide(site, key, destination, data, content)
      digest = item_digest(site, data, content)
      render = digest != stored_fingerprints(site)[key] || !File.file?(destination)
      # The regenerator is the framework's render/skip seam; enable it (it is
      # private API — same Jekyll-internals risk class as GemLayout) so the
      # cache decides in every build, not only in --incremental ones.
      site.regenerator.send(:disabled=, false)
      site.regenerator.cache[key] = render
      pending(site)[key] = digest
      render
    end

    # The item's fingerprint. An item whose own content renders `site.time`
    # (jekyll-feed's `<updated>`) also carries the clock, so it re-renders every
    # build; nothing else depends on the time of day.
    def item_digest(site, data, content)
      clock = content.to_s.include?("site.time") ? "\n#{site.time.to_i}" : ""
      Digest::SHA256.hexdigest("#{context_digest(site)}\n#{serialize(data)}\n#{content}#{clock}")
    end

    # Force one item to render (e.g. one of its images is missing).
    def force(site, key)
      site.regenerator.cache[key] = true
    end

    # Persist this build's fingerprints with the manifest's post-write save.
    def persist(site)
      components = site.imgflow_components || {}
      components[:manifest]&.store_render_fingerprints(pending(site))
    end

    def stored_fingerprints(site)
      components = site.imgflow_components ||= {}
      manifest = components[:manifest]
      manifest ? manifest.render_fingerprints : {}
    end

    def serialize(data)
      data.sort_by { |key, _value| key.to_s }
          .map { |key, value| "#{key}=#{serialize_value(value)}" }
          .join("\n")
    end

    # Stable across processes: plain values are inspected, wrapper objects
    # (excerpts, dates) answer a deterministic to_s.
    def serialize_value(value)
      case value
      when Hash then "{#{value.map { |key, item| "#{key}=#{serialize_value(item)}" }.sort.join(',')}}"
      when Array then "[#{value.map { |item| serialize_value(item) }.join(',')}]"
      when String, Numeric, TrueClass, FalseClass, NilClass then value.inspect
      when Jekyll::Excerpt then value.content
      else value.to_s
      end
    end

    def config_digest(site)
      pairs = site.config.reject { |key, _value| VOLATILE_CONFIG.include?(key.to_s) }
                  .sort_by { |key, _value| key.to_s }
                  .map { |key, value| "#{key}=#{value.inspect}" }
      Digest::SHA256.hexdigest(pairs.join("\n"))
    end

    # The template and plugin sources that reach rendering: the site's own
    # layouts/includes/plugins, the theme's, and this gem's.
    def source_digest(site)
      gem_root = File.expand_path("..", __dir__)
      theme_root = site.theme&.root
      roots = [File.join(site.source, "_layouts"), File.join(site.source, "_includes"),
               File.join(site.source, "_plugins"),
               File.join(gem_root, "jekyll-imgflow")]
      if theme_root
        roots += [File.join(theme_root, "_layouts"), File.join(theme_root, "_includes"),
                  File.join(theme_root, "lib")]
      end
      entries = roots.flat_map { |root| Dir.glob(File.join(root, "**", "*.{rb,html,liquid}")) }
                     .sort.map do |file|
        marker = file.sub(%r{\A#{Regexp.escape(gem_root)}/}, "gem/")
                     .sub(%r{\A#{Regexp.escape(site.source)}/}, "site/")
        marker = "theme/#{file.delete_prefix("#{theme_root}/")}" if theme_root && marker == file
        "#{marker}\n#{File.binread(file)}"
      end
      Digest::SHA256.hexdigest(entries.join("\n"))
    end

    # What menus and listings render from every other item: a post title or
    # date edit changes the navigation of every page, so it must rebuild them
    # all. The gallery collection is excluded: its items never appear in menus.
    def index_digest(site)
      entries = site.pages.map { |page| index_entry(page) }
      site.collections.each_value do |collection|
        next if collection.label == gallery_label(site)

        entries.concat(collection.docs.map { |doc| index_entry(doc) })
      end
      Digest::SHA256.hexdigest(entries.sort.join("\n"))
    end

    def index_entry(item)
      data = item.data
      date = data["date"] || (item.date if item.is_a?(Jekyll::Document))
      [item.respond_to?(:relative_path) ? item.relative_path : item.url, data["title"],
       data["nav_order"], data["parent"], data["nav_exclude"], data["icon"],
       date_display(date), excerpt_text(data["excerpt"])].join("|")
    end

    # Day precision: a document without an explicit date falls back to the
    # build time (Jekyll's Document#date), and menus only ever show the day.
    def date_display(date)
      date&.to_date&.to_s
    end

    # Excerpts answer an object-id to_s; their content is what templates read.
    def excerpt_text(value)
      value.is_a?(Jekyll::Excerpt) ? value.content : value.to_s
    end

    # The templates compare `d.date <= site.time` for future-dated posts: the
    # rendered set changes when such a post crosses its date between builds.
    def future_posts_digest(site)
      future = site.posts.docs.select { |doc| doc.date && doc.date > site.time }
                   .map { |doc| [doc.relative_path, doc.date.to_i] }
      Digest::SHA256.hexdigest(future.sort.inspect)
    end

    def gallery_label(site)
      site.config.dig("imgflow", "gallery", "collection") || "gallery"
    end
  end
end
