# frozen_string_literal: true

require_relative "gps"
require_relative "location"

module JekyllImgFlow
  module Gallery
    # Builds the front-matter data of generated gallery pages and photo
    # documents. This hash structure is the documented contract for anyone
    # overriding the gallery layouts.
    class PageData
      FOLDER_LAYOUT = "imgflow_gallery_folder"
      PHOTO_LAYOUT = "imgflow_gallery_photo"
      MAP_LAYOUT = "imgflow_gallery_map"

      # @param texts [Texts] in the site's language, like all gallery pages
      def initialize(site, settings, engine, texts)
        @site = site
        @settings = settings
        @engine = engine
        @texts = texts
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
          "nav_exclude" => !folder.root?,
          "breadcrumbs" => breadcrumbs(folder),
          "intro_html" => folder.sidecar["intro_html"],
          "folders" => folder.folders.map { |child| folder_summary(child) },
          "photos" => folder.photos.map { |photo| photo_summary(photo) }
        ).merge(folder_search_data(folder))
      end

      # The root folder content, exposed as site.data["imgflow_gallery"].
      def site_data(root)
        {
          "title" => root.title,
          "url" => folder_url(root),
          "folders" => root.folders.map { |child| folder_summary(child) },
          "photos" => root.photos.map { |photo| photo_summary(photo) }
        }
      end

      def root_link(root)
        folder_link(root)
      end

      # Page data for the generated group pages (dates, places): the same shape
      # as a folder page, so the folder layout renders them.
      def group_page(kind, title, breadcrumbs, folders: [], photos: [])
        base(kind, title).merge(
          "layout" => FOLDER_LAYOUT,
          "breadcrumbs" => breadcrumbs,
          "intro_html" => "",
          "folders" => folders,
          "photos" => photos.map { |photo| photo_summary(photo) }
        )
      end

      def group_tile(title, url, photos, cover)
        { "title" => title, "url" => url, "count" => photos.size,
          "cover" => cover && photo_summary(cover) }
      end

      def map_page(breadcrumbs, geojson_url)
        base("map", @texts["map"]).merge(
          "layout" => MAP_LAYOUT,
          "breadcrumbs" => breadcrumbs,
          "geojson_url" => geojson_url
        )
      end

      # @return [Hash] front matter for the photo's collection document
      def photo(folder, photo, neighbours, index)
        names = category_names(folder)
        data = base("photo", photo.title).merge(
          "layout" => PHOTO_LAYOUT,
          "permalink" => photo_url(folder, photo),
          "date" => File.mtime(File.join(@settings.root(@site), photo.path)),
          "render_with_liquid" => false,
          "categories" => names,
          "excerpt" => keep_leading_number(excerpt_for(photo, names)),
          "icon_url" => icon_url(photo),
          "search_type" => "picture",
          "breadcrumbs" => breadcrumbs(folder) + [folder_link(folder)],
          "photo" => photo_summary(photo),
          "roll" => roll(folder, index),
          "roll_side" => @settings.roll,
          "previous_photo" => neighbour(neighbours[:prev]),
          "next_photo" => neighbour(neighbours[:next])
        )
        tags = tags_for(photo)
        data["tags"] = tags unless tags.empty?
        place = place_links(photo)
        data["places"] = place unless place.empty?
        data
      end

      # Plain text for the search index: file name and folder path, plus the
      # whitelisted metadata the photo page shows — never GPS. Characters that
      # could be mistaken for Liquid/Markdown/HTML are removed.
      def searchable_text(folder, photo)
        parts = category_names(folder) + [photo.title, photo.name]
        if @settings.exif?
          parts.concat(photo.keywords) if photo.keywords
          camera = exif_value(photo, "Camera")
          parts << camera if camera
          lens = exif_value(photo, "Lens")
          parts << lens if lens
        end
        parts.join(" ").gsub(/[{}%<>`\[\]\\|#*_]/, " ").squeeze(" ").strip
      end

      def icon_url(photo)
        width = photo.variants.dig("thumb", "width")
        "#{@site.config['baseurl']}#{@engine.predicted_url(photo.path, 'thumb', width)}"
      end

      private

      # Folders are found by name even when pages are not indexed as a whole;
      # every folder but the root is listed as an album with its cover.
      def folder_search_data(folder)
        return {} unless @settings.search?

        data = { "search" => true }
        return data if folder.root?

        data["search_type"] = "album"
        data["icon_url"] = icon_url(folder.cover) if folder.cover
        data
      end

      def folder_link(folder)
        { "title" => folder.title, "url" => folder_url(folder) }
      end

      # `has_toc: false` turns off a theme's automatic child-page list (the
      # just-the-docs convention): gallery pages show their own tiles, and on
      # thousands of photo pages that list scans every page of the site each.
      def base(kind, title)
        data = { "title" => title, "gallery" => true, "gallery_kind" => kind,
                 "hide_hero" => true, "nav_exclude" => true, "has_toc" => false,
                 "search_related" => false }
        data["search"] = false unless @settings.search?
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
          summary["exif"] = @texts.exif(photo.exif) if @settings.exif? && photo.exif
          date = date_data(photo)
          summary["date"] = date if date
          gps = gps_data(photo)
          summary["gps"] = gps if gps
          place = place_data(photo)
          summary["place"] = place if place
          summary
        end
      end

      def neighbour(photo)
        return unless photo

        { "title" => photo.title, "url" => photo_url(photo.folder, photo) }
      end

      # --- metadata-derived data ---------------------------------------------

      def exif_value(photo, label)
        photo.exif&.find { |field| field["label"] == label }&.fetch("value", nil)
      end

      def date_taken(photo)
        match = photo.date.to_s.match(/\A(\d{4})-(\d{2})-(\d{2})/)
        match && [match[1].to_i, match[2].to_i, match[3].to_i]
      end

      def date_data(photo)
        return unless @settings.exif? || @settings.dates?

        parts = date_taken(photo)
        return unless parts

        year, month, day = parts
        return unless month.between?(1, 12)

        title = @texts.month(month)
        data = { "text" => @texts["date", day: day, month: title, year: year], "day" => day, "month" => month,
                 "month_title" => title, "year" => year }
        if @settings.dates?
          data["year_url"] = "#{@settings.url}/#{@settings.dates_path}/#{year}/"
          data["month_url"] = "#{data['year_url']}#{format('%02d', month)}/"
        end
        data
      end

      def gps_data(photo)
        return unless @settings.gps? && photo.gps && !photo.gps_hidden?

        coords = Gps.round(photo.gps, @settings.gps_precision)
        { "lat" => coords["lat"], "lon" => coords["lon"],
          "links" => Gps.links(coords, @settings.gps_links, @settings.gps_precision) }
      end

      def place_data(photo)
        return unless @settings.location? && photo.place && !photo.gps_hidden?

        limited = Location.limited(photo.place, @settings.location_level)
        return if limited.empty?

        limited.merge("text" => Location.text(photo.place, @settings.location_level))
      end

      def place_links(photo)
        return [] unless @settings.places? && photo.place && !photo.gps_hidden?

        base = "#{@settings.url}/#{@settings.places_path}/"
        path = +""
        Location.path_parts(photo.place, @settings.location_level).map do |part|
          path << "#{part['slug']}/"
          { "title" => part["name"], "url" => "#{base}#{path}" }
        end
      end

      def tags_for(photo)
        return [] unless @settings.exif?

        tags = []
        tags.concat(photo.keywords) if photo.keywords
        camera = exif_value(photo, "Camera")
        tags << camera if camera
        lens = exif_value(photo, "Lens")
        tags << lens if lens
        taken = date_taken(photo)
        tags << taken[0].to_s if taken
        tags.concat(Location.names(photo.place, @settings.location_level)) if @settings.location? && photo.place && !photo.gps_hidden?
        tags.reject(&:empty?).uniq
      end

      # jekyll-seo-tag reads the excerpt as Markdown, where "14. juni 2024" starts a
      # numbered list and loses its number. A non-breaking space prevents that.
      def keep_leading_number(text)
        text.sub(/\A(\d+\.) /, "\\1\u00a0")
      end

      def excerpt_for(photo, names)
        return (names + [photo.title]).join(" / ") unless @settings.exif?

        parts = []
        parts << Location.names(photo.place, @settings.location_level).join(" / ") if @settings.location? && photo.place && !photo.gps_hidden?
        taken = date_data(photo)
        parts << taken["text"] if taken
        camera = exif_value(photo, "Camera")
        parts << camera if camera
        parts.reject(&:empty?).empty? ? (names + [photo.title]).join(" / ") : parts.join(" · ")
      end
    end
  end
end
