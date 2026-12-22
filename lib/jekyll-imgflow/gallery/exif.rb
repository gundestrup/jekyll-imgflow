# frozen_string_literal: true

require "json"
require "open3"
require_relative "location"

module JekyllImgFlow
  module Gallery
    # Reads a small, fixed whitelist of camera tags with the `exiftool` command
    # line tool. Optional: only used when the gallery wants metadata (exif, gps,
    # location or date pages). GPS and the other location tags are requested
    # only when their feature is enabled, so nothing location related is read
    # unasked. One exiftool process handles all photos whose metadata is
    # missing; the extracted data is persisted in the manifest entry (mtime +
    # size + field list), so later builds reuse it instead of re-reading.
    module Exif
      BASE_TAGS = %w[Make Model LensModel FocalLength FNumber ExposureTime ISO
                     DateTimeOriginal Keywords].freeze
      # The `#` asks exiftool for the numeric value; the JSON key stays GPSLatitude.
      GPS_TAGS = %w[GPSLatitude# GPSLongitude#].freeze
      LOCATION_TAGS = %w[Country State City GeolocationCity GeolocationRegion
                         GeolocationCountry GeolocationCountryCode
                         GeolocationPosition].freeze
      MAX_VALUE_LENGTH = 120
      MAX_KEYWORDS = 20

      module_function

      # The tags requested for the enabled features. The joined list doubles as
      # the cache's field key: toggling a feature re-reads each photo once.
      def tags_for(gps: false, location: false)
        list = BASE_TAGS.dup
        list += GPS_TAGS if gps || location
        list += LOCATION_TAGS if location
        list
      end

      def fields_key(tags) = tags.join(",")

      # @param items [Array<Array(String, String)>] [manifest key, absolute path]
      # @param manifest [ManifestManager] persistent metadata store
      # @param gps [Boolean] read GPS coordinates
      # @param location [Boolean] read and build place names
      # @param location_max_km [Numeric] drop a geolocation match further away
      # @return [Hash{String=>Hash}] manifest key => extracted data
      def read(items, manifest:, gps: false, location: false, location_max_km: 50)
        tags = tags_for(gps: gps, location: location)
        fields = fields_key(tags)
        result = {}
        missing = []
        items.each do |key, path|
          data = manifest.metadata_for(key, path, fields)
          if data
            result[key] = data unless data.empty?
          else
            missing << [key, path]
          end
        end
        return result if missing.empty?

        fresh = fetch(missing.map(&:last), tags, location: location, location_max_km: location_max_km)
        return result unless fresh

        missing.each do |key, path|
          next unless File.file?(path)

          data = fresh[path.unicode_normalize(:nfc)] || {}
          manifest.store_metadata(key, path, fields, data)
          result[key] = data unless data.empty?
        end
        result
      end

      # @return [Hash, nil] nil when exiftool could not be run
      def fetch(paths, tags = BASE_TAGS, location: false, location_max_km: 50)
        usable = paths.grep_v(/[\r\n]/)
        return {} if usable.empty?

        output = run(usable, tags, location: location)
        output && parse(output, location_max_km: (location ? location_max_km : nil))
      end

      def command(tags, location)
        parts = ["exiftool", "-json", "-charset", "filename=UTF8", "-d", "%Y-%m-%d %H:%M"]
        parts += tags.map { |tag| "-#{tag}" }
        parts += ["-api", "geolocation"] if location
        parts + ["-@", "-"]
      end

      def run(paths, tags = BASE_TAGS, location: false)
        stdout, _stderr, status = Open3.capture3(*command(tags, location),
                                                 stdin_data: "#{paths.join("\n")}\n")
        # exiftool exits 1 when some file had a problem but still prints the others.
        return stdout if status.exitstatus.to_i <= 1 && !stdout.strip.empty?

        Jekyll.logger.warn "ImgFlow gallery:", "exiftool failed (exit #{status.exitstatus}); no metadata shown"
        nil
      rescue SystemCallError
        Jekyll.logger.warn "ImgFlow gallery:", "metadata is enabled but `exiftool` is not installed; no metadata shown"
        nil
      end

      def parse(output, location_max_km: nil)
        JSON.parse(output).each_with_object({}) do |entry, result|
          next unless entry.is_a?(Hash) && entry["SourceFile"].is_a?(String)

          data = extract(entry, location_max_km)
          result[entry["SourceFile"].unicode_normalize(:nfc)] = data unless data.empty?
        end
      rescue JSON::ParserError
        Jekyll.logger.warn "ImgFlow gallery:", "could not parse exiftool output; no metadata shown"
        {}
      end

      # The whitelisted data of one photo; only the parts that are present.
      def extract(entry, location_max_km)
        data = {}
        fields = fields_for(entry)
        data["exif"] = fields unless fields.empty?
        date = date_taken(entry)
        data["date"] = date if date
        keywords = keywords(entry["Keywords"])
        data["keywords"] = keywords unless keywords.empty?
        gps = gps_coords(entry)
        data["gps"] = gps if gps
        place = location_max_km && Location.build(entry, gps, location_max_km)
        data["place"] = place if place
        data
      end

      def date_taken(entry)
        value = clean(entry["DateTimeOriginal"])
        value if value.match?(/\A\d{4}-\d{2}-\d{2}/)
      end

      def gps_coords(entry)
        lat = number(entry["GPSLatitude"])
        lon = number(entry["GPSLongitude"])
        return unless lat && lon && lat.between?(-90, 90) && lon.between?(-180, 180)

        { "lat" => lat, "lon" => lon }
      end

      def number(value)
        return value.to_f if value.is_a?(Numeric)
        return unless value.is_a?(String)

        Float(value)
      rescue ArgumentError
        nil
      end

      def keywords(value)
        list = Array(value).flat_map { |word| word.to_s.split(/[;,]/) }
        list.map { |word| clean(word) }.reject(&:empty?).uniq.first(MAX_KEYWORDS)
      end

      def fields_for(entry)
        [
          ["Camera", camera(entry)],
          ["Lens", entry["LensModel"]],
          ["Focal length", entry["FocalLength"]],
          ["Aperture", entry["FNumber"] && "f/#{entry['FNumber']}"],
          ["Shutter", shutter(entry["ExposureTime"])],
          ["ISO", entry["ISO"]],
          ["Taken", entry["DateTimeOriginal"]]
        ].filter_map do |label, value|
          text = clean(value)
          { "label" => label, "value" => text } unless text.empty?
        end
      end

      def camera(entry)
        make = clean(entry["Make"])
        model = clean(entry["Model"])
        return model if make.empty? || model.downcase.start_with?(make.downcase)

        [make, model].reject(&:empty?).join(" ")
      end

      def shutter(value)
        text = clean(value)
        text.empty? || text.include?("/") ? text : "#{text} s"
      end

      def clean(value)
        value.to_s.gsub(/[[:cntrl:]]/, " ").squeeze(" ").strip[0, MAX_VALUE_LENGTH]
      end
    end
  end
end
