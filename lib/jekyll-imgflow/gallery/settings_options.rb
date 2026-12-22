# frozen_string_literal: true

module JekyllImgFlow
  module Gallery
    # The optional nested settings blocks of `imgflow.gallery`: gps, location
    # and the dates/places/map page switches. Included into Settings.
    module SettingsOptions
      GPS_LINKS = %w[openstreetmap google].freeze
      LEVELS = %w[country region city].freeze
      DEFAULT_GPS = { "enabled" => false, "links" => GPS_LINKS, "precision" => 3 }.freeze
      DEFAULT_LOCATION = { "enabled" => false, "level" => "country", "max_distance_km" => 50 }.freeze
      DEFAULT_DATES = { "enabled" => false, "path" => "dates" }.freeze
      DEFAULT_PLACES = { "enabled" => false, "path" => "places" }.freeze
      DEFAULT_MAP = { "enabled" => false, "path" => "map" }.freeze
      PATH_PATTERN = /\A[\w.~-]+\z/

      private

      def invalid!(problem)
        raise ArgumentError, "imgflow.gallery.#{problem}"
      end

      # A nested setting block: defaults overlaid with the user's mapping.
      def mapping(key, defaults)
        value = @raw[key]
        return defaults.transform_values { |item| item.is_a?(Array) ? item.dup : item } if value.nil?

        invalid!("#{key} must be a mapping, got: #{value.inspect}") unless value.is_a?(Hash)
        unknown = value.keys.map(&:to_s) - defaults.keys
        invalid!("#{key} has unknown key(s): #{unknown.join(', ')}") unless unknown.empty?

        defaults.merge(value.transform_keys(&:to_s))
      end

      def strict_boolean!(value, name)
        return value if [true, false].include?(value)

        raise ArgumentError, "#{name} must be true or false, got: #{value.inspect}"
      end

      def parse_gps
        given = mapping("gps", DEFAULT_GPS)
        given["enabled"] = strict_boolean!(given["enabled"], "imgflow.gallery.gps.enabled")
        links = given["links"]
        valid_links = links.is_a?(Array) && !links.empty? && (links.map(&:to_s) - GPS_LINKS).empty?
        invalid!("gps.links must be a non-empty list of #{GPS_LINKS.join(', ')}") unless valid_links

        given["links"] = links.map(&:to_s)
        precision = given["precision"]
        invalid!("gps.precision must be null or a non-negative integer, got: #{precision.inspect}") unless precision.nil? || (precision.is_a?(Integer) && precision >= 0)

        given
      end

      def parse_location
        given = mapping("location", DEFAULT_LOCATION)
        given["enabled"] = strict_boolean!(given["enabled"], "imgflow.gallery.location.enabled")
        level = given["level"].to_s
        invalid!("location.level must be one of #{LEVELS.join(', ')}, got: #{given['level'].inspect}") unless LEVELS.include?(level)

        given["level"] = level
        max = given["max_distance_km"]
        invalid!("location.max_distance_km must be a positive number, got: #{max.inspect}") unless max.is_a?(Numeric) && max.positive?

        given
      end

      # `dates`, `places` and `map`: a switch and the URL segment they live under.
      def parse_page_block(key, defaults)
        given = mapping(key, defaults)
        given["enabled"] = strict_boolean!(given["enabled"], "imgflow.gallery.#{key}.enabled")
        path = given["path"]
        invalid!("#{key}.path must be a single URL segment, got: #{path.inspect}") unless path.is_a?(String) && path.match?(PATH_PATTERN)

        given
      end

      def validate_dependencies!
        enforce "location.enabled requires imgflow.gallery.exif: true", location? && !exif?
        enforce "map.enabled requires imgflow.gallery.gps.enabled: true", map? && !gps?
        enforce "places.enabled requires imgflow.gallery.location.enabled: true", places? && !location?
      end

      def enforce(message, condition)
        raise ArgumentError, "imgflow.gallery.#{message}" if condition
      end
    end
  end
end
