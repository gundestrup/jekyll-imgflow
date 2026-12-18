# frozen_string_literal: true

module JekyllImgFlow
  module Gallery
    # Liquid filters for the gallery templates.
    module Filters
      # Generates (or reuses) a gallery image variant and returns its URL path.
      #
      #   {{ photo | gallery_image: "thumb" | relative_url }}
      #
      # `photo` is the hash baked into the page data by the generator
      # ("path" and "variants"); `role` is thumb, view or big. Returns an empty
      # string when the image cannot be produced — the failure is logged and
      # recorded so production builds can refuse to deploy broken output.
      def gallery_image(photo, role = "view")
        site = @context.registers[:site]
        page = @context.registers[:page]
        width = photo.dig("variants", role.to_s, "width")
        raise ArgumentError, "gallery_image: unknown photo or size #{role.inspect}" unless width

        Engine.for(site).variant_url(photo["path"], role.to_s, width, page_identifier(page)).to_s
      rescue StandardError => e
        record_failure(site, page, photo, e)
        ""
      end

      private

      def page_identifier(page)
        (page && (page["path"] || page["url"])) || "unknown"
      end

      def record_failure(site, page, photo, error)
        Jekyll.logger.error "ImgFlow gallery:", error.message
        components = site.respond_to?(:imgflow_components) ? site.imgflow_components : nil
        return unless components

        failures = (components[:processing_failures] ||= [])
        failures << { page: page_identifier(page), image: photo.to_s, error: error.message }
      end
    end
  end
end
