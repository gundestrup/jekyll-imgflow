# frozen_string_literal: true

module JekyllImgFlow
  module Gallery
    # Validates, rounds and formats coordinates and builds the outbound map
    # links shown on the photo page. Plain links only: no embed, no API key.
    module Gps
      PROVIDERS = {
        "openstreetmap" => {
          "name" => "OpenStreetMap",
          "url" => "https://www.openstreetmap.org/?mlat=%<lat>s&mlon=%<lon>s#map=15/%<lat>s/%<lon>s"
        },
        "google" => {
          "name" => "Google Maps",
          "url" => "https://www.google.com/maps?q=%<lat>s,%<lon>s"
        }
      }.freeze

      module_function

      # Rounds to `precision` decimals (nil = full precision). Values stay numbers.
      def round(coords, precision)
        return coords if precision.nil?

        lat = Float(coords["lat"])
        lon = Float(coords["lon"])
        { "lat" => lat.round(precision), "lon" => lon.round(precision) }
      end

      # The number as it appears in a URL (fixed decimals so the link is stable).
      def format(value, precision)
        precision.nil? ? value.to_s : Kernel.format("%.#{precision}f", value)
      end

      # @param providers [Array<String>] provider keys from the settings
      # @return [Array<Hash>] [{"name", "url"}, ...]
      def links(coords, providers, precision)
        lat = format(coords["lat"], precision)
        lon = format(coords["lon"], precision)
        Array(providers).filter_map do |key|
          provider = PROVIDERS[key.to_s]
          provider && { "name" => provider["name"],
                        "url" => Kernel.format(provider["url"], lat: lat, lon: lon) }
        end
      end
    end
  end
end
