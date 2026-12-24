# frozen_string_literal: true

require "erb"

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

      # One of ImgFlow's own texts (see `locales/`) in the site's language,
      # unescaped.
      #
      #   {{ "taken" | gallery_text | escape }}
      def gallery_text(key)
        gallery_texts[key.to_s]
      end

      # The date a photo was taken as HTML, in the word order of the site's
      # language; month and year link to their pages when those exist.
      #
      #   {{ page.photo.date | gallery_date }}
      def gallery_date(date)
        return "" unless date.is_a?(Hash)
        return ERB::Util.html_escape(date["text"]) unless date["month_url"]

        # Escape the text around the links, then put the links in.
        text = gallery_texts["date", day: date["day"], month: "\u0001", year: "\u0002"]
        ERB::Util.html_escape(text)
                 .gsub("\u0001") { date_link(date["month_url"], date["month_title"]) }
                 .gsub("\u0002") { date_link(date["year_url"], date["year"]) }
      end

      private

      def gallery_texts
        @context.registers[:imgflow_texts] ||= Texts.for(Config.new(@context.registers[:site]))
      end

      def date_link(url, text)
        %(<a href="#{ERB::Util.html_escape(relative_url(url))}">#{ERB::Util.html_escape(text)}</a>)
      end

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
