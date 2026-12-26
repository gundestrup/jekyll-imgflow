# frozen_string_literal: true

require "erb"
require "json"

module JekyllImgFlow
  module Gallery
    # Turns the gallery originals directory into pages: a collection document
    # per photo (so the photos are searchable like posts), a virtual page per
    # folder, and optional date, place and map pages. Runs at high priority,
    # i.e. before the theme nav generator (normal) and jekyll-client-search (low).
    class Generator < Jekyll::Generator
      safe true
      priority :high

      def generate(site)
        config = JekyllImgFlow::Config.new(site)
        return unless Settings.enabled?(config)

        @site = site
        @settings = Settings.new(config)
        @texts = Texts.for(config)
        root = scan(config)
        return unless root

        engine = Engine.for(site)
        engine.prewarm(photos_in(root))
        @page_data = PageData.new(site, @settings, engine, @texts)
        collection = ensure_collection
        check_reserved_names(root)
        root.each_folder { |folder| add_folder(folder, collection) }
        add_date_pages(root) if @settings.dates?
        add_places_pages(root) if @settings.places?
        add_map_pages(root) if @settings.map?
        expose_site_data(root)
        Jekyll.logger.info "ImgFlow gallery:", "#{root.photo_count} photo(s) at #{@settings.url}/"
      end

      private

      def scan(config)
        extensions = config.input_formats - %w[svg]
        root = Tree.build(@settings.root(@site), extensions, @site, @settings.title)
        unless root
          Jekyll.logger.warn "ImgFlow gallery:", "#{@settings.originals} not found — nothing to publish"
          return
        end
        measure(root)
        root.prune!
        cleanup_deleted(root)
        read_metadata(root)
        root
      end

      # A deleted or moved photo drops out of the tree: remove its manifest
      # entry and its generated files now (they can no longer be referenced).
      def cleanup_deleted(root)
        manifest = Engine.components_for(@site)[:manifest]
        keys = photos_in(root).map { |photo| manifest_key(photo) }
        manifest.cleanup_gallery(@settings.originals, keys)
      end

      def photos_in(root)
        photos = []
        root.each_folder { |folder| photos.concat(folder.photos) }
        photos
      end

      def metadata_enabled?
        @settings.exif? || @settings.gps? || @settings.location? || @settings.dates?
      end

      # Optional file metadata (EXIF display fields, date taken, keywords, GPS,
      # place names), read with one exiftool run for the photos that are new or
      # changed since the last build. The extracted data lives in the manifest
      # entry (mtime + size + field list): nothing is re-read while the file is
      # unchanged, and nothing is lost between builds.
      def read_metadata(root)
        return unless metadata_enabled?

        base = @settings.root(@site)
        photos = photos_in(root)
        manifest = Engine.components_for(@site)[:manifest]
        items = photos.map { |photo| [manifest_key(photo), File.join(base, photo.path)] }
        data = Exif.read(items, manifest: manifest,
                                gps: @settings.gps? || @settings.location?,
                                location: @settings.location?,
                                location_max_km: @settings.location_max_distance_km)
        photos.each do |photo|
          meta = data[manifest_key(photo)] || {}
          photo.exif = meta["exif"] if @settings.exif?
          photo.date = meta["date"]
          photo.keywords = meta["keywords"]
          photo.gps = meta["gps"]
          photo.place = meta["place"]
        end
      end

      def manifest_key(photo)
        "#{@settings.originals}/#{photo.path}"
      end

      # Read the pixel size of every photo once; unreadable files are skipped.
      def measure(root)
        root.each_folder do |folder|
          folder.photos.reject! do |photo|
            photo.variants = Sizing.variants(File.join(@settings.root(@site), photo.path),
                                             @settings.sizes)
            Jekyll.logger.warn "ImgFlow gallery:", "unreadable image skipped: #{photo.path}" unless photo.variants
            photo.variants.nil?
          end
        end
      end

      # The collection's `output: true` must be in the site config BEFORE
      # Collection.new — the collection captures its metadata on creation, and
      # otherwise its documents exist but no page is written.
      def ensure_collection
        label = @settings.collection
        collections = (@site.config["collections"] ||= {})
        entry = collections[label]
        if entry && !entry["imgflow_gallery"]
          raise Jekyll::Errors::FatalException,
                "ImgFlow gallery: the site already defines a collection named \"#{label}\". " \
                "Set imgflow.gallery.collection to another name."
        end
        collections[label] = { "output" => true, "imgflow_gallery" => true }
        @site.collections[label] ||= Jekyll::Collection.new(@site, label)
      end

      # Reserved URL segments used by the generated date, place and map pages.
      def check_reserved_names(root)
        reserved = {}
        reserved[@settings.dates_path] = "#{@settings.url}/#{@settings.dates_path}/" if @settings.dates?
        reserved[@settings.places_path] = "#{@settings.url}/#{@settings.places_path}/" if @settings.places?
        reserved[@settings.map_path] = "#{@settings.url}/#{@settings.map_path}/" if @settings.map?
        return if reserved.empty?

        (root.folders + root.photos).each do |item|
          url = reserved[item.slug]
          next unless url

          raise Jekyll::Errors::FatalException,
                "ImgFlow gallery: #{item.path} collides with the generated page #{url} — " \
                "rename it or change the path setting."
        end
      end

      def add_folder(folder, collection)
        page = Jekyll::PageWithoutAFile.new(@site, @site.source, page_dir(folder), "index.html")
        page.data.merge!(@page_data.folder(folder))
        page.content = ""
        @site.pages << page
        folder.photos.each_with_index { |photo, index| add_photo(folder, photo, index, collection) }
      end

      def page_dir(folder)
        dir_for(@page_data.folder_url(folder))
      end

      def dir_for(url)
        url.delete_prefix("/").chomp("/")
      end

      def add_group_page(url, data)
        page = Jekyll::PageWithoutAFile.new(@site, @site.source, dir_for(url), "index.html")
        page.data.merge!(data)
        page.content = ""
        @site.pages << page
      end

      def add_photo(folder, photo, index, collection)
        path = File.join(@site.source, "_#{collection.label}", "#{photo.path}.html")
        document = Jekyll::Document.new(path, site: @site, collection: collection)
        neighbours = { prev: index.positive? ? folder.photos[index - 1] : nil,
                       next: folder.photos[index + 1] }
        document.data.merge!(@page_data.photo(folder, photo, neighbours, index))
        document.content = @page_data.searchable_text(folder, photo)
        collection.docs << document
      end

      # --- date pages (year / month) -----------------------------------------

      def add_date_pages(root)
        dated = photos_in(root).select(&:date)
        dated = dated.sort_by { |photo| [photo.date, photo.name.downcase] }
        return if dated.empty?

        base = "#{@settings.url}/#{@settings.dates_path}/"
        root_link = @page_data.root_link(root)
        dates_crumb = { "title" => @texts["dates"], "url" => base }
        years = dated.group_by { |photo| photo.date[0, 4] }
        year_tiles = years.keys.sort.map do |year|
          @page_data.group_tile(year, "#{base}#{year}/", years[year], years[year].first)
        end
        add_group_page(base, @page_data.group_page("date", @texts["dates"], [root_link], folders: year_tiles))
        years.each { |year, list| add_year_pages(year, list, base, [root_link, dates_crumb]) }
      end

      def add_year_pages(year, photos, base, breadcrumbs)
        year_url = "#{base}#{year}/"
        months = photos.group_by { |photo| photo.date[5, 2] }
        month_tiles = months.keys.sort.map do |month|
          title = @texts.month_title(month.to_i)
          @page_data.group_tile(title, "#{year_url}#{month}/", months[month], months[month].first)
        end
        add_group_page(year_url, @page_data.group_page("date", year, breadcrumbs,
                                                       folders: month_tiles, photos: photos))
        months.each do |month, list|
          title = @texts["month_year", month: @texts.month_title(month.to_i), year: year]
          month_crumbs = breadcrumbs + [{ "title" => year, "url" => year_url }]
          add_group_page("#{year_url}#{month}/",
                         @page_data.group_page("date", title, month_crumbs, photos: list))
        end
      end

      # --- places pages (country / region / city) ----------------------------

      def add_places_pages(root)
        return unless @settings.location?

        photos = photos_in(root).select { |photo| photo.place && !photo.gps_hidden? }
        return if photos.empty?

        base = "#{@settings.url}/#{@settings.places_path}/"
        tree = place_tree(photos, @settings.location_level)
        root_link = @page_data.root_link(root)
        places_crumb = { "title" => @texts["places"], "url" => base }
        add_group_page(base, @page_data.group_page("place", @texts["places"], [root_link],
                                                   folders: place_tiles(tree, base)))
        add_place_nodes(tree, base, [root_link, places_crumb])
      end

      def place_tree(photos, level)
        photos.each_with_object({}) do |photo, tree|
          nodes = tree
          Location.path_parts(photo.place, level).each do |part|
            node = (nodes[part["slug"]] ||= { "name" => part["name"], "children" => {}, "photos" => [] })
            node["photos"] << photo
            nodes = node["children"]
          end
        end
      end

      def place_tiles(nodes, base)
        nodes.sort_by { |_slug, node| node["name"].downcase }.map do |slug, node|
          @page_data.group_tile(node["name"], "#{base}#{slug}/", node["photos"], node["photos"].first)
        end
      end

      def add_place_nodes(nodes, base, breadcrumbs)
        nodes.sort_by { |_slug, node| node["name"].downcase }.each do |slug, node|
          url = "#{base}#{slug}/"
          add_group_page(url, @page_data.group_page("place", node["name"], breadcrumbs,
                                                    folders: place_tiles(node["children"], url),
                                                    photos: node["photos"]))
          add_place_nodes(node["children"], url, breadcrumbs + [{ "title" => node["name"], "url" => url }])
        end
      end

      # --- map page and GeoJSON ----------------------------------------------

      def add_map_pages(root)
        return unless @settings.gps?

        photos = photos_in(root).select { |photo| photo.gps && !photo.gps_hidden? }
        geojson_url = "#{@settings.url}/#{@settings.map_path}.geojson"
        add_geojson(geojson_url, photos)
        unless leaflet_available?
          Jekyll.logger.warn "ImgFlow gallery:",
                             "map is enabled but jekyll-leaflet is not loaded — map page skipped"
          return
        end
        add_group_page("#{@settings.url}/#{@settings.map_path}/",
                       @page_data.map_page([@page_data.root_link(root)], geojson_url))
      end

      # jekyll-leaflet registers its Liquid tags when it loads. Liquid's tag
      # registry answers [] (nil when a tag is not registered).
      def leaflet_available?
        !Liquid::Template.tags["leaflet_geojson"].nil?
      end

      def add_geojson(url, photos)
        payload = {
          "type" => "FeatureCollection",
          "features" => photos.map { |photo| geojson_feature(photo) }
        }
        dir = File.dirname(url.delete_prefix("/"))
        dir = "" if dir == "."
        page = Jekyll::PageWithoutAFile.new(@site, @site.source, dir, File.basename(url))
        page.data.merge!("layout" => nil, "render_with_liquid" => false,
                         "sitemap" => false, "gallery" => true)
        page.content = JSON.generate(payload)
        @site.pages << page
      end

      def geojson_feature(photo)
        coords = Gps.round(photo.gps, @settings.gps_precision)
        href = "#{@site.config['baseurl']}#{@page_data.photo_url(photo.folder, photo)}"
        thumbnail = @page_data.icon_url(photo)
        popup = %(<a href="#{escape(href)}"><img src="#{escape(thumbnail)}" width="120" height="120" ) +
                %(alt="#{escape(photo.name)}"> #{escape(photo.name)}</a>)
        {
          "type" => "Feature",
          "geometry" => { "type" => "Point", "coordinates" => [coords["lon"], coords["lat"]] },
          "properties" => { "popupContent" => popup, "href" => href }
        }
      end

      def escape(value)
        ERB::Util.html_escape(value.to_s)
      end

      # --- site data ---------------------------------------------------------

      def expose_site_data(root)
        @site.data["imgflow_gallery"] = @page_data.site_data(root)
      end
    end
  end
end
