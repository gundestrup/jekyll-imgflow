# frozen_string_literal: true

module JekyllImgFlow
  module Gallery
    # A layout read from a gem file instead of the site's `_layouts` directory.
    # Jekyll only discovers layouts in the site source and in a theme; this lets
    # the gallery ship its own without copying files into the user's source.
    class GemLayout < Jekyll::Layout
      def initialize(site, path) # rubocop:disable Lint/MissingSuper -- reads a gem file, not site source
        @site = site
        @base = File.dirname(path)
        @name = File.basename(path)
        @base_dir = @base
        @path = path
        @relative_path = path
        self.data = {}
        process(@name)
        read_yaml(@base, @name)
      end
    end

    # Registers the gem's gallery layouts and includes with the site. A layout
    # or include of the same name in the user's source always wins.
    module Layouts
      ROOT = File.expand_path(__dir__)
      LAYOUTS = File.join(ROOT, "_layouts")
      INCLUDES = File.join(ROOT, "_includes")

      module_function

      # Appended after the user's include directory, so user files take precedence.
      def register_includes(site)
        return if site.includes_load_paths.include?(INCLUDES)

        site.includes_load_paths << INCLUDES
      end

      def register_layouts(site, base_layout)
        Dir.glob(File.join(LAYOUTS, "*.html")).each do |path|
          name = File.basename(path, ".html")
          next if site.layouts.key?(name)

          layout = GemLayout.new(site, path)
          base_layout ? layout.data["layout"] = base_layout : layout.data.delete("layout")
          site.layouts[name] = layout
        end
      end
    end
  end
end
