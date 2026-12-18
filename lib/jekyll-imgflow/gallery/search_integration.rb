# frozen_string_literal: true

module JekyllImgFlow
  module Gallery
    # Wires the gallery into the optional jekyll-client-search plugin the same
    # way jekyll-documents does: when the site's `client_search.collections`
    # lists the gallery collection, the thumbnail URL is added to the passthrough
    # fields so search results can show it. Does nothing when client-search is
    # not configured.
    module SearchIntegration
      FIELD = "icon_url"

      module_function

      def configure(site, label)
        search = site.config["client_search"]
        return unless search.is_a?(Hash)
        return unless Array(search["collections"]).map(&:to_s).include?(label)

        fields = Array(search["passthrough_fields"])
        names = fields.flat_map { |field| field.is_a?(Hash) ? field.keys : [field.to_s] }
        search["passthrough_fields"] = names.include?(FIELD) ? fields : fields + [FIELD]
        search["icon_field"] = FIELD unless search.key?("icon_field")
      end
    end
  end
end
