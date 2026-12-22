# frozen_string_literal: true

require_relative "render_cache"
require_relative "gallery/settings_options"
require_relative "gallery/settings"
require_relative "gallery/slug"
require_relative "gallery/sidecar"
require_relative "gallery/sizing"
require_relative "gallery/gps"
require_relative "gallery/exif"
require_relative "gallery/location"
require_relative "gallery/tree"
require_relative "gallery/engine"
require_relative "gallery/prewarm"
require_relative "gallery/filter"
require_relative "gallery/search_integration"
require_relative "gallery/layouts"
require_relative "gallery/page_data"
require_relative "gallery/generator"

module JekyllImgFlow
  # Folder gallery: turns a directory tree of photos into browsable pages,
  # reusing the ImgFlow engine for resizing, caching and publication.
  module Gallery
    # @return [Boolean] whether `imgflow.gallery.enabled` is true for the site
    def self.enabled?(site)
      Settings.enabled?(Config.new(site))
    end
  end

  Liquid::Template.register_filter(Gallery::Filters)

  # Gem layouts are registered after Jekyll has read the site's own layouts, so
  # a user layout of the same name wins; includes are searched after the user's.
  Jekyll::Hooks.register :site, :after_init do |site|
    Gallery::Layouts.register_includes(site) if site.is_a?(Jekyll::Site) && Gallery.enabled?(site)
  end

  Jekyll::Hooks.register :site, :post_read do |site|
    next unless site.is_a?(Jekyll::Site) && Gallery.enabled?(site)

    Gallery::Layouts.register_layouts(site, Gallery::Settings.new(Config.new(site)).layout)
  end
end
