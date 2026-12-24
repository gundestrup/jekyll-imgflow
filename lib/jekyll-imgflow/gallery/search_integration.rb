# frozen_string_literal: true

module JekyllImgFlow
  module Gallery
    # Makes the gallery searchable with jekyll-client-search without any
    # configuration: adds the gallery collection to the searched collections
    # (posts stay searched) and the thumbnail URL to the result fields. The
    # pages themselves say how they are listed (`search_type`, `search`,
    # `search_related`, see PageData). `imgflow.gallery.search: false` opts out.
    #
    # This runs while the configuration is read, before the site exists:
    # changing `site.config` later would make Jekyll empty its disk cache.
    module SearchIntegration
      FIELD = "icon_url"

      module_function

      # @param config [Hash] the Jekyll configuration, changed in place
      def configure(config)
        label = searchable_collection(config)
        return config unless label && search_plugin?(config)

        search = config["client_search"] || {}
        collections = Array(search["collections"] || "posts").map(&:to_s)
        return config if !collections.include?(label) && too_old?(search)

        config["client_search"] = with_type_labels(search, config).merge(
          "collections" => collections | [label],
          "passthrough_fields" => with_icon(Array(search["passthrough_fields"])),
          "icon_field" => search.fetch("icon_field", FIELD)
        )
        config
      end

      # Pictures and albums are named in the site's language; names the site
      # chose itself win. Only added when they differ from the English ones,
      # which jekyll-client-search shows anyway.
      def with_type_labels(search, config)
        own = search["type_labels"]
        return search unless own.nil? || own.is_a?(Hash)

        texts = Texts.for(Config.new(Struct.new(:config).new(config)))
        names = %w[picture album].to_h { |type| [type, texts[type]] }
        return search if names == { "picture" => "Picture", "album" => "Album" }

        search.merge("type_labels" => names.merge((own || {}).transform_keys(&:to_s)))
      end

      # The gallery collection's name when the gallery wants to be searched.
      def searchable_collection(config)
        main = Config.new(Struct.new(:config).new(config))
        return unless Settings.enabled?(main)

        settings = Settings.new(main)
        settings.collection if settings.search?
      rescue ArgumentError, Jekyll::Errors::FatalException
        nil # invalid settings are reported by the build itself
      end

      # jekyll-client-search is in use: configured, listed or already loaded.
      def search_plugin?(config)
        search = config["client_search"]
        return search["enabled"] != false if search.is_a?(Hash)
        return false unless search.nil?

        !defined?(Jekyll::ClientSearch).nil? ||
          Array(config["plugins"]).include?("jekyll-client-search")
      end

      # A jekyll-client-search without per-page switches would compare every
      # photo with every document for related articles.
      def too_old?(search)
        return false unless search.dig("related", "enabled") == true
        return false unless defined?(Jekyll::ClientSearch::RelatedConfiguration)
        return false if Jekyll::ClientSearch::RelatedConfiguration.method_defined?(:select)

        Jekyll.logger.warn "ImgFlow gallery:", "not added to the search: update " \
                                               "jekyll-client-search, or list the gallery " \
                                               "in client_search.collections yourself"
        true
      end

      def with_icon(fields)
        names = fields.flat_map { |field| field.is_a?(Hash) ? field.keys : [field.to_s] }
        names.include?(FIELD) ? fields : fields + [FIELD]
      end

      # Hooks into Jekyll's configuration reading.
      module ConfigurationHook
        def add_default_excludes
          SearchIntegration.configure(super)
        end
      end
    end
  end
end

Jekyll::Configuration.prepend(JekyllImgFlow::Gallery::SearchIntegration::ConfigurationHook)
