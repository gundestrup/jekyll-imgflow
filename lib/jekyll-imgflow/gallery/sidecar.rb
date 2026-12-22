# frozen_string_literal: true

module JekyllImgFlow
  module Gallery
    # Optional `_index.md` in a gallery folder: front matter (`title`, `cover`)
    # plus a Markdown body shown as the folder's introduction. The underscore
    # prefix keeps Jekyll from treating the file as a page of its own.
    module Sidecar
      FILE = "_index.md"
      MAX_BYTES = 256 * 1024
      MAX_TITLE = 200
      EMPTY = { "title" => nil, "cover" => nil, "gps" => nil, "intro_html" => "" }.freeze

      module_function

      # @param directory [String] absolute folder path
      # @param site [Jekyll::Site] used for the Markdown converter
      # @return [Hash] "title", "cover" (relative path or nil), "intro_html"
      def read(directory, site)
        path = File.join(directory, FILE)
        return EMPTY unless File.file?(path) && !File.symlink?(path)
        return skip(path, "larger than #{MAX_BYTES / 1024} KB") if File.size(path) > MAX_BYTES

        data, body = split(File.read(path, encoding: "utf-8"), path)
        {
          "title" => title(data["title"]),
          "cover" => cover(data["cover"]),
          "gps" => gps(data["gps"]),
          "intro_html" => body.strip.empty? ? "" : convert(site, body)
        }
      rescue Psych::SyntaxError, SystemCallError, EncodingError => e
        skip(path, e.message)
      end

      def split(text, path)
        match = text.match(Jekyll::Document::YAML_FRONT_MATTER_REGEXP)
        return [{}, text] unless match

        data = SafeYAML.load(match[1])
        unless data.is_a?(Hash)
          Jekyll.logger.warn "ImgFlow:", "#{path}: front matter is not a mapping, ignored"
          data = {}
        end
        [data, match.post_match]
      end

      def title(value)
        return unless value.is_a?(String) && !value.strip.empty?

        value.strip[0, MAX_TITLE]
      end

      # Only `false` suppresses location features; anything else means default.
      def gps(value)
        false if value == false
      end

      # Only a plain relative path inside the folder is accepted.
      def cover(value)
        return unless value.is_a?(String)

        clean = value.strip.delete_prefix("./")
        return if clean.empty? || clean.start_with?("/") || clean.split("/").include?("..")

        clean
      end

      def convert(site, body)
        site.find_converter_instance(Jekyll::Converters::Markdown).convert(body)
      end

      def skip(path, reason)
        Jekyll.logger.warn "ImgFlow:", "#{path}: sidecar ignored (#{reason})"
        EMPTY
      end
    end
  end
end
