# frozen_string_literal: true

require "json"
require "open3"

module JekyllImgFlow
  module Gallery
    # Reads a small, fixed set of camera tags with the `exiftool` command line tool.
    #
    # Optional: only used when `imgflow.gallery.exif` is true. GPS and every other
    # tag are never read, so nothing location related can reach a page. One
    # exiftool process handles all photos (file names go through stdin, never
    # through a shell), so the cost is one start-up, not one per photo.
    module Exif
      TAGS = %w[Make Model LensModel FocalLength FNumber ExposureTime ISO DateTimeOriginal].freeze
      MAX_VALUE_LENGTH = 120
      COMMAND = [
        "exiftool", "-json", "-charset", "filename=UTF8", "-d", "%Y-%m-%d %H:%M",
        *TAGS.map { |tag| "-#{tag}" }, "-@", "-"
      ].freeze

      module_function

      # @param paths [Array<String>] absolute photo paths
      # @return [Hash{String=>Array<Hash>}] NFC-normalized path => [{"label", "value"}, ...]
      def read(paths)
        usable = paths.grep_v(/[\r\n]/)
        return {} if usable.empty?

        output = run(usable)
        output ? parse(output) : {}
      end

      def run(paths)
        stdout, _stderr, status = Open3.capture3(*COMMAND, stdin_data: "#{paths.join("\n")}\n")
        # exiftool exits 1 when some file had a problem but still prints the others.
        return stdout if status.exitstatus.to_i <= 1 && !stdout.strip.empty?

        Jekyll.logger.warn "ImgFlow gallery:", "exiftool failed (exit #{status.exitstatus}); no EXIF shown"
        nil
      rescue SystemCallError
        Jekyll.logger.warn "ImgFlow gallery:", "exif is enabled but `exiftool` is not installed; no EXIF shown"
        nil
      end

      def parse(output)
        JSON.parse(output).each_with_object({}) do |entry, result|
          next unless entry.is_a?(Hash) && entry["SourceFile"].is_a?(String)

          fields = fields_for(entry)
          result[entry["SourceFile"].unicode_normalize(:nfc)] = fields unless fields.empty?
        end
      rescue JSON::ParserError
        Jekyll.logger.warn "ImgFlow gallery:", "could not parse exiftool output; no EXIF shown"
        {}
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
