# frozen_string_literal: true

module JekyllImgFlow
  module Gallery
    # URL slugs for folders and photos. Same rules as jekyll-documents so URLs
    # are consistent across plugins: Danish letters are transliterated,
    # punctuation dropped, spaces become dashes, everything is downcased.
    module Slug
      DANISH = { "æ" => "ae", "ø" => "oe", "å" => "aa", "Æ" => "Ae", "Ø" => "Oe", "Å" => "Aa" }.freeze

      module_function

      # @param text [String] folder or file name (without extension)
      # @return [String] a URL-safe segment, never empty
      def slugify(text)
        result = text.to_s.gsub(/[æøåÆØÅ]/) { |char| DANISH[char] }
        result = result.gsub(/[^\p{Alnum}\-_\s]/u, "").strip.tr(" ", "-").squeeze("-").downcase
        result.empty? ? "untitled" : result
      end
    end
  end
end
