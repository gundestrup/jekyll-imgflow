# frozen_string_literal: true

require_relative "slug"
require_relative "sidecar"

module JekyllImgFlow
  module Gallery
    # A photo file below the gallery originals directory.
    class Photo
      attr_reader :name, :path, :folder
      attr_accessor :slug, :variants, :exif, :date, :keywords, :gps, :place

      # @param name [String] file name, e.g. "IMG_0690.JPG"
      # @param path [String] path relative to the gallery root, e.g. "japan/IMG_0690.JPG"
      # @param folder [Folder] the folder that holds the photo
      def initialize(name, path, folder)
        @name = name
        @path = path
        @folder = folder
      end

      def title
        File.basename(name, ".*")
      end

      def extension
        File.extname(name).delete(".").downcase
      end

      # A folder sidecar `gps: false` suppresses every location feature for
      # the photos in that folder tree ("no location of any kind").
      def gps_hidden?
        folder.gps_hidden?
      end
    end

    # A directory in the gallery tree (the root has an empty path).
    class Folder
      attr_reader :name, :path, :parent, :folders, :photos
      attr_accessor :slug, :sidecar

      def initialize(name, path, parent)
        @name = name
        @path = path
        @parent = parent
        @folders = []
        @photos = []
        @sidecar = Sidecar::EMPTY
      end

      def root?
        parent.nil?
      end

      # True when this folder or any ancestor has a sidecar `gps: false`.
      def gps_hidden?
        sidecar["gps"] == false || (!root? && parent.gps_hidden?)
      end

      def title
        sidecar["title"] || name
      end

      # URL segments from the root, e.g. ["japan", "kyoto"].
      def segments
        root? ? [] : parent.segments + [slug]
      end

      # Number of photos in this folder and all sub-folders.
      def photo_count
        photos.size + folders.sum(&:photo_count)
      end

      def each_photo(&block)
        return enum_for(:each_photo) unless block

        photos.each(&block)
        folders.each { |folder| folder.each_photo(&block) }
      end

      # Remove sub-folders that (after unreadable photos were dropped) hold no photos.
      def prune!
        folders.each(&:prune!)
        folders.reject! { |folder| folder.photo_count.zero? }
      end

      def each_folder(&block)
        return enum_for(:each_folder) unless block

        yield self
        folders.each { |folder| folder.each_folder(&block) }
      end

      # The photo that represents this folder: the sidecar `cover`, else the first
      # photo of the folder, else the first photo found in a sub-folder.
      def cover
        chosen = sidecar["cover"] && each_photo.find { |photo| cover_match?(photo) }
        chosen || photos.first || nested_cover
      end

      private

      def nested_cover
        folders.each do |folder|
          found = folder.cover
          return found if found
        end
        nil
      end

      def cover_match?(photo)
        relative = root? ? photo.path : photo.path.delete_prefix("#{path}/")
        relative == sidecar["cover"]
      end
    end

    # Scans the gallery originals directory into Folder/Photo objects. Hidden
    # entries, `_`-prefixed entries (sidecars), symlinks, unsupported files and
    # folders without photos are ignored.
    class Tree
      # @param root [String] absolute gallery originals directory
      # @param extensions [Array<String>] accepted extensions (lower case, no dot)
      # @param site [Jekyll::Site] for the sidecar Markdown converter
      # @param title [String] title of the root folder
      # @return [Folder] the root folder, or nil when the directory does not exist
      def self.build(root, extensions, site, title)
        return unless File.directory?(root)

        new(root, extensions, site).folder_tree(title)
      end

      def initialize(root, extensions, site)
        @root = File.expand_path(root)
        @extensions = extensions.map { |ext| ext.to_s.downcase }
        @site = site
      end

      def folder_tree(title)
        folder = Folder.new(title, "", nil)
        fill(folder, @root)
        assign_slugs(folder)
        folder
      end

      private

      def fill(folder, directory)
        folder.sidecar = Sidecar.read(directory, @site)
        entries(directory).each do |entry|
          full = File.join(directory, entry)
          if File.directory?(full)
            add_folder(folder, entry, full)
          elsif photo?(entry)
            folder.photos << Photo.new(entry, relative(full), folder)
          end
        end
      end

      def add_folder(parent, name, directory)
        child = Folder.new(name, relative(directory), parent)
        fill(child, directory)
        parent.folders << child if child.photo_count.positive?
      end

      def entries(directory)
        visible = Dir.children(directory).reject do |entry|
          entry.start_with?(".", "_") || File.symlink?(File.join(directory, entry))
        end
        visible.sort_by { |entry| natural_key(entry) }
      end

      def photo?(entry)
        @extensions.include?(File.extname(entry).delete(".").downcase)
      end

      def relative(full)
        full.delete_prefix("#{@root}/")
      end

      # Case-insensitive natural order: IMG_2 sorts before IMG_10.
      def natural_key(name)
        name.downcase.split(/(\d+)/).reject(&:empty?).map { |part| part.match?(/\A\d/) ? [0, part.to_i, ""] : [1, 0, part] }
      end

      def assign_slugs(folder)
        photo_slugs(folder)
        folder.folders.each { |child| child.slug = Slug.slugify(child.name) }
        check_collisions(folder)
        folder.folders.each { |child| assign_slugs(child) }
      end

      # Two photos that differ only in extension (a.jpg / a.png) keep the
      # extension in their slug so both stay reachable.
      def photo_slugs(folder)
        folder.photos.each { |photo| photo.slug = Slug.slugify(photo.title) }
        folder.photos.group_by(&:slug).each_value do |same|
          next if same.size == 1

          same.each { |photo| photo.slug = Slug.slugify("#{photo.title}-#{photo.extension}") }
        end
      end

      def check_collisions(folder)
        entries = folder.folders.map { |item| [item.slug, item.path] } +
                  folder.photos.map { |item| [item.slug, item.path] }
        entries.group_by(&:first).each do |slug, same|
          next if same.size == 1

          raise Jekyll::Errors::FatalException,
                "ImgFlow gallery: #{same.map(&:last).join(' and ')} produce the same URL " \
                "segment \"#{slug}\" — rename one of them."
        end
      end
    end
  end
end
