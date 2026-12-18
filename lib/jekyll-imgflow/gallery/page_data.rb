# frozen_string_literal: true

module JekyllImgFlow
  module Gallery
    # Builds the front-matter data of generated gallery pages and photo
    # documents. This hash structure is the documented contract for anyone
    # overriding the gallery layouts.
    class PageData
      FOLDER_LAYOUT = "imgflow_gallery_folder"
      PHOTO_LAYOUT = "imgflow_gallery_photo"

      def initialize(site, settings, engine)
        @site = site
        @settings = settings
        @engine = engine
        @summaries = {}.compare_by_identity
      end

      def folder_url(folder)
        "#{@settings.url}/#{folder.segments.map { |segment| "#{segment}/" }.join}"
      end

      def photo_url(folder, photo)
        "#{folder_url(folder)}#{photo.slug}/"
      end

      # Links from the gallery root down to (but not including) the folder itself.
      def breadcrumbs(folder)
        trail = []
        current = folder.parent
        while current
          trail.unshift(folder_link(current))
          current = current.parent
        end
        trail
      end

      def folder(folder)
        base("folder", folder.title).merge(
          "layout" => FOLDER_LAYOUT,
          "breadcrumbs" => breadcrumbs(folder),
          "intro_html" => folder.sidecar["intro_html"],
          "folders" => folder.folders.map { |child| folder_summary(child) },
          "photos" => folder.photos.map { |photo| photo_summary(photo) }
        )
      end

      # `page.next`/`page.previous` are Jekyll's own collection methods and would shadow
      # front matter keys, hence previous_photo/next_photo.
      # @return [Hash] front matter for the photo's collection document
      def photo(folder, photo, neighbours, index)
        names = category_names(folder)
        base("photo", photo.title).merge(
          "layout" => PHOTO_LAYOUT,
          "permalink" => photo_url(folder, photo),
          "date" => File.mtime(File.join(@settings.root(@site), photo.path)),
          "render_with_liquid" => false,
          "categories" => names,
          "excerpt" => (names + [photo.title]).join(" / "),
          "icon_url" => icon_url(photo),
          "breadcrumbs" => breadcrumbs(folder) + [folder_link(folder)],
          "photo" => photo_summary(photo),
          "roll" => roll(folder, index),
          "roll_side" => @settings.roll,
          "previous_photo" => neighbour(neighbours[:prev]),
          "next_photo" => neighbour(neighbours[:next])
        )
      end

      # Plain text for the search index: file name and folder path, with
      # characters that could be mistaken for Liquid/Markdown/HTML removed.
      def searchable_text(folder, photo)
        text = (category_names(folder) + [photo.title, photo.name]).join(" ")
        text.gsub(/[{}%<>`\[\]\\|#*_]/, " ").squeeze(" ").strip
      end

      private

      def folder_link(folder)
        { "title" => folder.title, "url" => folder_url(folder) }
      end

      def base(kind, title)
        data = { "title" => title, "gallery" => true, "gallery_kind" => kind }
        data["sitemap"] = false unless @settings.sitemap?
        data
      end

      def category_names(folder)
        names = []
        current = folder
        while current && !current.root?
          names.unshift(current.title)
          current = current.parent
        end
        names
      end

      def folder_summary(folder)
        cover = folder.cover
        {
          "title" => folder.title,
          "url" => folder_url(folder),
          "count" => folder.photo_count,
          "cover" => cover && photo_summary(cover)
        }
      end

      # The photos around `index` for the film roll. `roll` frames are visible on each
      # side; as many again are kept off-screen to scroll to and to glide over, so the
      # size of a photo page does not grow with the folder.
      def roll(folder, index)
        radius = @settings.roll * 2
        return [] if radius.zero?

        first = [index - radius, 0].max
        folder.photos[first..(index + radius)].map { |photo| photo_summary(photo) }
      end

      def photo_summary(photo)
        @summaries[photo] ||= begin
          summary = {
            "name" => photo.name,
            "title" => photo.title,
            "path" => photo.path,
            "url" => photo_url(photo.folder, photo),
            "variants" => photo.variants
          }
          summary["exif"] = photo.exif if photo.exif
          summary
        end
      end

      def neighbour(photo)
        return unless photo

        { "title" => photo.title, "url" => photo_url(photo.folder, photo) }
      end

      def icon_url(photo)
        width = photo.variants.dig("thumb", "width")
        "#{@site.config['baseurl']}#{@engine.predicted_url(photo.path, 'thumb', width)}"
      end
    end
  end
end
