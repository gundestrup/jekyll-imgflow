# frozen_string_literal: true

require "fileutils"
require "rake"
require "rubygems"
require_relative "config"

module JekyllImgFlow
  # Rake tasks for listing and installing built-in presets.
  #
  # Tasks (defined in the host project's Rakefile):
  #   imgflow:presets       — list built-in presets and their install status
  #   imgflow:install_presets — copy built-in presets into the site's
  #     _data/imgflow/presets/ directory (use overwrite=true to replace)
  module Tasks
    extend Rake::DSL

    class << self
      # Path to built-in presets shipped with the gem
      # @return [String]
      def builtin_presets_dir
        File.expand_path("presets", __dir__)
      end

      # Names of built-in presets (without .yml extension)
      # @return [Array<String>]
      def builtin_preset_names
        return [] unless Dir.exist?(builtin_presets_dir)

        Dir.glob(File.join(builtin_presets_dir, "*.yml")).map do |f|
          File.basename(f, ".yml")
        end.sort
      end

      # Path where presets are installed in the consuming site
      # @return [String]
      def site_presets_dir
        File.join(Dir.pwd, "_data", "imgflow", "presets")
      end

      # List built-in presets and show their install status in the current site
      def list_presets
        puts "ImgFlow built-in presets:"
        puts
        builtin_preset_names.each do |name|
          gem_path = File.join(builtin_presets_dir, "#{name}.yml")
          site_path = File.join(site_presets_dir, "#{name}.yml")
          site_exists = File.exist?(site_path)

          status = if !site_exists
                     "not installed"
                   elsif same_content?(gem_path, site_path)
                     "up to date"
                   else
                     "modified or outdated"
                   end

          puts "  #{name}"
          puts "    gem:    #{gem_path}"
          puts "    site:   #{site_path}"
          puts "    status: #{status}"
          puts
        end
        puts "To install: bundle exec rake imgflow:install_presets"
        puts "To overwrite modified copies: bundle exec rake 'imgflow:install_presets[true]'"
      end

      # Copy built-in presets into the site's _data/imgflow/presets/ directory
      # @param overwrite [Boolean] If true, replace modified copies
      # @return [Hash] Summary with :installed and :skipped arrays
      def install_presets(overwrite: false)
        installed = []
        skipped = []

        FileUtils.mkdir_p(site_presets_dir)

        builtin_preset_names.each do |name|
          gem_path = File.join(builtin_presets_dir, "#{name}.yml")
          site_path = File.join(site_presets_dir, "#{name}.yml")

          if File.exist?(site_path) && !overwrite
            if same_content?(gem_path, site_path)
              puts "  #{name}.yml: already up to date (skip)"
            else
              puts "  #{name}.yml: exists and differs (skip — use overwrite: true to replace)"
              skipped << name
            end
          else
            existed = File.exist?(site_path)
            FileUtils.cp(gem_path, site_path)
            action = existed ? "updated" : "installed"
            puts "  #{name}.yml: #{action}"
            installed << name
          end
        end

        { installed: installed, skipped: skipped }
      end

      # Copy the gallery layouts and includes into the site's _layouts/ and
      # _includes/ so they can be edited; a copy of the same name always wins
      # over the gem's, so an ejected copy replaces the gem version.
      # @param overwrite [Boolean] If true, replace modified copies
      # @return [Hash] Summary with :installed and :skipped arrays
      def install_gallery_templates(overwrite: false)
        installed = []
        skipped = []
        gallery_root = File.join(__dir__, "gallery")
        { "_layouts" => Dir[File.join(gallery_root, "_layouts", "*.html")],
          "_includes" => Dir[File.join(gallery_root, "_includes", "*.html")] }.each do |dir, files|
          target_dir = File.join(Dir.pwd, dir)
          FileUtils.mkdir_p(target_dir)
          files.each do |gem_path|
            name = File.basename(gem_path)
            site_path = File.join(target_dir, name)
            if File.exist?(site_path) && !overwrite
              if same_content?(gem_path, site_path)
                puts "  #{dir}/#{name}: already up to date (skip)"
              else
                puts "  #{dir}/#{name}: exists and differs (skip — use overwrite: true to replace)"
                skipped << "#{dir}/#{name}"
              end
            else
              existed = File.exist?(site_path)
              FileUtils.cp(gem_path, site_path)
              puts "  #{dir}/#{name}: #{existed ? 'updated' : 'installed'}"
              installed << "#{dir}/#{name}"
            end
          end
        end
        { installed: installed, skipped: skipped }
      end

      # Remove the generated-output and cache directories. In usage-driven
      # generation the cache is purely disposable: everything regenerates on
      # demand from the originals, so deletion is always safe and only costs
      # regeneration time. This is the manual cleanup mechanism — nothing is
      # deleted automatically per build.
      def clean_cache
        removed = []
        cleanable_directories.each do |dir|
          path = File.join(Dir.pwd, dir)
          next unless File.directory?(path)

          FileUtils.rm_rf(path)
          removed << dir
        end

        if removed.any?
          puts "ImgFlow: removed #{removed.join(' and ')} — variants regenerate " \
               "on demand at the next build."
        else
          puts "ImgFlow: nothing to clean (no generated output or cache found)."
        end
      end

      # Resolve output/cache directories from the site's Jekyll config,
      # falling back to the gem defaults. The source must be passed
      # explicitly: Jekyll::Configuration is autoloaded, so its DEFAULTS
      # freeze whatever the working directory was at first reference —
      # which is not necessarily the project root in embedded contexts.
      def cleanable_directories
        site_config = Jekyll.configuration({ "source" => Dir.pwd })
        imgflow = site_config["imgflow"] || {}
        shared = site_config["shared_images_configs"] || {}
        merged = shared.merge(imgflow)
        directories = [
          merged["output"] || Config::DEFAULT_OUTPUT,
          merged["cache_dir"] || Config::DEFAULT_CACHE_DIR
        ]
        gallery = merged["gallery"]
        directories << (gallery["output"] || Gallery::Settings::DEFAULTS["output"]) if gallery.is_a?(Hash)
        directories
      rescue StandardError
        [Config::DEFAULT_OUTPUT, Config::DEFAULT_CACHE_DIR]
      end

      # Check if two files have identical content
      # @param path_a [String]
      # @param path_b [String]
      # @return [Boolean]
      def same_content?(path_a, path_b)
        File.read(path_a) == File.read(path_b)
      rescue Errno::ENOENT
        false
      end

      def install_rake_tasks
        return if Rake::Task.task_defined?("imgflow:presets")

        namespace :imgflow do
          desc "List built-in ImgFlow presets and their install status"
          task :presets do
            JekyllImgFlow::Tasks.list_presets
          end

          desc "Copy built-in ImgFlow presets into _data/imgflow/presets/"
          task :install_presets, [:overwrite] do |_task, args|
            overwrite = args[:overwrite] == "true"
            JekyllImgFlow::Tasks.install_presets(overwrite: overwrite)
          end

          desc "Copy the gallery layouts and includes into _layouts/ and _includes/"
          task :install_gallery_templates, [:overwrite] do |_task, args|
            overwrite = args[:overwrite] == "true"
            JekyllImgFlow::Tasks.install_gallery_templates(overwrite: overwrite)
          end

          desc "Remove generated image output and cache (regenerates on demand)"
          task :clean do
            JekyllImgFlow::Tasks.clean_cache
          end
        end
      end
    end

    install_rake_tasks
  end
end
