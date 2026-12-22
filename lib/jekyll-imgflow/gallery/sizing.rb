# frozen_string_literal: true

require "fastimage"

module JekyllImgFlow
  module Gallery
    # Pixel dimensions of the three gallery variants. Computed once, in Ruby,
    # so the generator and the image filter always agree and templates can emit
    # width/height attributes.
    #
    # Every variant keeps the photo's ratio and fits within a size x size box
    # (never enlarged): the longer side becomes `size`.
    module Sizing
      module_function

      # @param path [String] absolute path of the original
      # @param sizes [Hash{String=>Integer}] role => box size in pixels
      # @return [Hash{String=>Hash}, nil] role => {"width","height"}, nil when unreadable
      def variants(path, sizes)
        width, height = dimensions(path)
        return unless width && height

        sizes.transform_values { |size| fit(size, width, height) }
      end

      # FastImage already applies EXIF orientation for JPEG and TIFF, so the size
      # is the one of the upright photo. Do not swap it again.
      def dimensions(path)
        FastImage.new(path).size
      rescue FastImage::FastImageException, SystemCallError
        nil
      end

      def fit(size, width, height)
        scale = [1.0, size.to_f / [width, height].max].min
        target = [(width * scale).round, 1].max
        { "width" => target, "height" => [(target * height.to_f / width).round, 1].max }
      end
    end
  end
end
