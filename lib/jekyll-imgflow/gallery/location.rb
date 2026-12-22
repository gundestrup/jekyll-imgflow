# frozen_string_literal: true

require_relative "slug"

module JekyllImgFlow
  module Gallery
    # Turns the whitelisted place tags into a place hash (names only, never
    # coordinates): the photographer's own IPTC/XMP tags first, then exiftool's
    # offline geolocation when a GPS position is present. The geolocation result
    # is dropped when the matched place is further away than `max_distance_km`.
    module Location
      LEVELS = %w[country region city].freeze
      MAX_LENGTH = 120

      module_function

      # @param entry [Hash] the raw exiftool entry
      # @param gps [Hash, nil] {"lat", "lon"} of the photo, when present
      # @param max_distance_km [Numeric] drop a geolocation match further away
      # @return [Hash, nil] {"country", "country_code", "region", "city"} (present keys only)
      def build(entry, gps, max_distance_km)
        tagged = {
          "country" => clean(entry["Country"]),
          "region" => clean(entry["State"]),
          "city" => clean(entry["City"])
        }.compact
        return tagged unless tagged.empty?

        geolocation(entry, gps, max_distance_km)
      end

      def geolocation(entry, gps, max_distance_km)
        found = {
          "country" => clean(entry["GeolocationCountry"]),
          "country_code" => clean(entry["GeolocationCountryCode"]),
          "region" => clean(entry["GeolocationRegion"]),
          "city" => clean(entry["GeolocationCity"])
        }.compact
        return if found.empty?

        position = position(entry["GeolocationPosition"])
        return if position && gps && distance_km(gps["lat"], gps["lon"], position["lat"], position["lon"]) > max_distance_km

        found
      end

      # A place limited to the configured level (and country code with country).
      def limited(place, level)
        keys = case level
               when "country" then %w[country country_code]
               when "region" then %w[country country_code region]
               else %w[country country_code region city]
               end
        place.slice(*keys).compact
      end

      # Coarse to fine: ["Japan", "Kyoto"] — for tags and the excerpt.
      def names(place, level)
        limited(place, level).values_at("country", "region", "city").compact.uniq
      end

      # Fine to coarse: "Kyoto, Japan" — plain text on the photo page.
      def text(place, level)
        names(place, level).reverse.uniq.join(", ")
      end

      # URL parts for the places pages: [{"name", "slug"}, ...] coarse to fine.
      def path_parts(place, level)
        names(place, level).map { |name| { "name" => name, "slug" => Slug.slugify(name) } }
      end

      # exiftool returns the matched place's position as "lat lon".
      def position(value)
        return unless value.is_a?(String)

        lat, lon = value.split(/[,\s]+/).reject(&:empty?).first(2).map { |part| parse_float(part) }
        return unless lat && lon && lat.between?(-90, 90) && lon.between?(-180, 180)

        { "lat" => lat, "lon" => lon }
      end

      def parse_float(text)
        Float(text)
      rescue ArgumentError, TypeError
        nil
      end

      # Great-circle distance in kilometres.
      def distance_km(lat1, lon1, lat2, lon2)
        radius = 6371.0
        phi1 = lat1 * Math::PI / 180
        phi2 = lat2 * Math::PI / 180
        dphi = (lat2 - lat1) * Math::PI / 180
        dlambda = (lon2 - lon1) * Math::PI / 180
        a = (Math.sin(dphi / 2)**2) + (Math.cos(phi1) * Math.cos(phi2) * (Math.sin(dlambda / 2)**2))
        (2 * radius * Math.asin(Math.sqrt(a))).round(3)
      end

      def clean(value)
        return unless value.is_a?(String)

        cleaned = value.gsub(/[[:cntrl:]]/, " ").squeeze(" ").strip[0, MAX_LENGTH]
        cleaned.empty? ? nil : cleaned
      end
    end
  end
end
