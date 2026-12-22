# frozen_string_literal: true

module JekyllImgFlow
  # Skips copying a static image to the destination when the copy there is
  # already identical.
  #
  # Jekyll remembers which static files it copied only in memory, so every new
  # `jekyll build` or `jekyll serve` process copies every static file into
  # _site again: on an image-heavy site that is gigabytes per start. Jekyll
  # gives each copy the source file's modification time (`StaticFile#copy_file`
  # in every mode), so a copy with the same size and modification time as its
  # source is the file Jekyll would write. That is the test rsync uses.
  #
  # Only plain Jekyll::StaticFile objects for image files are affected:
  # subclasses from other plugins may transform what they write, and they keep
  # Jekyll's own behaviour.
  module IdenticalCopies
    EXTENSIONS = %w[.jpg .jpeg .png .webp .avif .gif .tif .tiff .svg .heic .heif].freeze

    def write(dest)
      return super unless IdenticalCopies.applies_to?(self)

      dest_path = destination(dest)
      return super unless IdenticalCopies.current_copy?(path, dest_path)

      # What Jekyll records after a copy, so watch rebuilds in this process
      # take its own "not modified" path.
      self.class.mtimes[path] = mtime
      false
    end

    def self.applies_to?(static_file)
      static_file.instance_of?(Jekyll::StaticFile) &&
        EXTENSIONS.include?(File.extname(static_file.name).downcase)
    end

    # @return [Boolean] true when dest_path is a file with the size and
    #   whole-second modification time of source_path
    def self.current_copy?(source_path, dest_path)
      dest = File.stat(dest_path)
      source = File.stat(source_path)
      dest.file? && dest.size == source.size && dest.mtime.to_i == source.mtime.to_i
    rescue SystemCallError
      false
    end
  end
end

Jekyll::StaticFile.prepend(JekyllImgFlow::IdenticalCopies)
