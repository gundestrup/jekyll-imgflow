# frozen_string_literal: true

module JekyllImgFlow
  # URL emission helpers for generated markup. Emitted paths are
  # percent-encoded segment-by-segment so filenames containing spaces,
  # commas, or non-ASCII characters produce URLs that stay valid in src,
  # href, and srcset attributes — srcset terminates a URL at whitespace
  # and splits candidates on commas.
  module UrlHelpers
    # Everything outside the RFC 3986 unreserved set is percent-encoded.
    URL_PATH_UNSAFE = /[^a-zA-Z0-9\-._~]/

    # Percent-encode each path segment of +path+; "/" delimiters stay raw.
    # Use for URL *paths* only — never encode_www_form_component, whose "+"
    # for space is a literal "+" inside a path segment.
    def self.encode(path)
      path.split("/", -1).map do |segment|
        URI::DEFAULT_PARSER.escape(segment, URL_PATH_UNSAFE)
      end.join("/")
    end

    private

    # Get correct path for HTML generation.
    def html_path(relative_path)
      path = "/#{relative_path.delete_prefix('/')}"
      baseurl = html_baseurl
      return UrlHelpers.encode(path) if baseurl.empty? || path == baseurl ||
                                        path.start_with?("#{baseurl}/")

      UrlHelpers.encode("#{baseurl}#{path}")
    end

    def html_baseurl
      site = @context&.registers&.dig(:site) || @config&.site
      baseurl = site&.config&.fetch("baseurl", "").to_s
      normalized = baseurl.gsub(%r{\A/+|/+$}, "")
      normalized.empty? ? "" : "/#{normalized}"
    end

    # Get absolute URL when needed (for direct_url format)
    def absolute_url(relative_path)
      return relative_path unless @context && @context.registers[:site]

      site = @context.registers[:site]
      base_url = site.config["url"] || "http://localhost:4000"
      "#{base_url.chomp('/')}#{html_path(relative_path)}"
    end
  end
end
