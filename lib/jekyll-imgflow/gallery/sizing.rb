# frozen_string_literal: true

require "fastimage"

module JekyllImgFlow
  module Gallery
    # Pixel dimensions of the three gallery variants. Computed once, in Ruby,
    # so the generator and the image filter always agree and templates can emit
    # width/height attributes.
    #
    # `view` and `big` fit within a size x size box (never enlarged): the longer
    # side becomes `size`. `thumb` is a square cropped from the centre, capped at
    # the shorter side of the original.
    module Sizing
      THUMB = "thumb"
      # EXIF orientations 5-8 store the image rotated by 90 degrees.
      ROTATED = (5..8)

      module_function

      # @param path [String] absolute path of the original
      # @param sizes [Hash{String=>Integer}] role => box size in pixels
      # @return [Hash{String=>Hash}, nil] role => {"width","height"}, nil when unreadable
      def variants(path, sizes)
        width, height = dimensions(path)
        return unless width && height

        sizes.each_with_object({}) do |(role, size), result|
          result[role] = role == THUMB ? square(size, width, height) : fit(size, width, height)
        end
      end

      def dimensions(path)
        image = FastImage.new(path)
        width, height = image.size
        return unless width && height

        ROTATED.cover?(image.orientation.to_i) ? [height, width] : [width, height]
      rescue FastImage::FastImageException, SystemCallError
        nil
      end

      def square(size, width, height)
        side = [size, width, height].min
        { "width" => side, "height" => side }
      end

      def fit(size, width, height)
        scale = [1.0, size.to_f / [width, height].max].min
        target = [(width * scale).round, 1].max
        { "width" => target, "height" => [(target * height.to_f / width).round, 1].max }
      end
    end
  end
end
