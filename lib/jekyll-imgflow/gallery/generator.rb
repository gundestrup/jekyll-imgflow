# frozen_string_literal: true

module JekyllImgFlow
  module Gallery
    # Turns the gallery originals directory into pages: a collection document
    # per photo (so the photos are searchable like posts) and a virtual page per
    # folder. Runs at normal priority, i.e. before jekyll-client-search (low).
    class Generator < Jekyll::Generator
      safe true
      priority :normal

      def generate(site)
        config = JekyllImgFlow::Config.new(site)
        return unless Settings.enabled?(config)

        @site = site
        @settings = Settings.new(config)
        root = scan(config)
        return unless root

        @page_data = PageData.new(site, @settings, Engine.for(site))
        collection = ensure_collection
        SearchIntegration.configure(site, @settings.collection)
        root.each_folder { |folder| add_folder(folder, collection) }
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
        read_exif(root)
        root
      end

      # Optional camera information, read for all photos with one exiftool run.
      def read_exif(root)
        return unless @settings.exif?

        base = @settings.root(@site)
        photos = []
        root.each_folder { |folder| photos.concat(folder.photos) }
        data = Exif.read(photos.map { |photo| File.join(base, photo.path) })
        photos.each { |photo| photo.exif = data[File.join(base, photo.path).unicode_normalize(:nfc)] }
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

      def add_folder(folder, collection)
        page = Jekyll::PageWithoutAFile.new(@site, @site.source, page_dir(folder), "index.html")
        page.data.merge!(@page_data.folder(folder))
        page.content = ""
        @site.pages << page
        folder.photos.each_with_index { |photo, index| add_photo(folder, photo, index, collection) }
      end

      def page_dir(folder)
        @page_data.folder_url(folder).delete_prefix("/").chomp("/")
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
    end
  end
end
