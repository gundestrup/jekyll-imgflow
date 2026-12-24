# frozen_string_literal: true

require "etc"
require_relative "settings_options"

module JekyllImgFlow
  module Gallery
    # Validated view of the `imgflow.gallery` config block.
    #
    # Only gallery-specific settings live here (folders, sizes, URL, layout).
    # Compression, providers, backend priority and the cache directory are
    # inherited from the main ImgFlow config — the gallery reuses the engine.
    class Settings
      include SettingsOptions

      ROLES = %w[thumb view big].freeze
      FORMATS = %w[avif webp jpg png].freeze
      DEFAULT_SIZES = { "thumb" => 120, "view" => 512, "big" => 2000 }.freeze
      DEFAULT_ROLL = 5
      DEFAULTS = {
        "url" => "/gallery",
        "collection" => "gallery",
        "layout" => "default",
        "originals" => "assets/images/originals_gallery",
        "output" => "assets/images/optimized_gallery",
        "format" => "avif"
      }.freeze
      KNOWN_KEYS = (DEFAULTS.keys + %w[title enabled sizes quality sitemap exif roll jobs search
                                       gps location dates places map]).freeze
      URL_PATTERN = %r{\A(/[\w.~-]+)*\z}
      LABEL_PATTERN = /\A[A-Za-z0-9_-]+\z/

      attr_reader :url, :title, :collection, :layout, :originals, :output, :sizes, :format, :roll, :jobs

      # @param config [JekyllImgFlow::Config] the main (parent) config
      def self.enabled?(config)
        raw = config.gallery
        raw.is_a?(Hash) && raw["enabled"] == true
      end

      def initialize(config)
        @config = config
        @raw = raw_settings(config.gallery)
        @enabled = boolean("enabled", false)
        @sitemap = boolean("sitemap", false)
        @exif = boolean("exif", false)
        @search = boolean("search", true)
        assign_values
      end

      def enabled?
        @enabled
      end

      def sitemap?
        @sitemap
      end

      # List pictures and albums in jekyll-client-search's results.
      def search?
        @search
      end

      # Show camera information on photo pages (needs the exiftool command).
      def exif?
        @exif
      end

      def gps?
        @gps["enabled"]
      end

      def gps_links
        @gps["links"]
      end

      def gps_precision
        @gps["precision"]
      end

      def location?
        @location["enabled"]
      end

      def location_level
        @location["level"]
      end

      def location_max_distance_km
        @location["max_distance_km"]
      end

      def dates?
        @dates["enabled"]
      end

      def dates_path
        @dates["path"]
      end

      def places?
        @places["enabled"]
      end

      def places_path
        @places["path"]
      end

      def map?
        @map["enabled"]
      end

      def map_path
        @map["path"]
      end

      # Quality for a size role: gallery.quality (a number or a per-role map),
      # falling back to the main imgflow quality.
      def quality_for(role)
        quality = @raw["quality"]
        value = quality.is_a?(Hash) ? quality[role] : quality
        value.nil? ? @config.quality : value
      end

      # Absolute path of the gallery originals directory.
      def root(site)
        File.join(site.source, originals)
      end

      private

      def raw_settings(value)
        return {} if value.nil?
        raise ArgumentError, "imgflow.gallery must be a mapping, got: #{value.inspect}" unless value.is_a?(Hash)

        unknown = value.keys.map(&:to_s) - KNOWN_KEYS
        raise ArgumentError, "imgflow.gallery has unknown key(s): #{unknown.join(', ')}" unless unknown.empty?

        value.transform_keys(&:to_s)
      end

      def assign_values
        @url = normalize_url(string("url"))
        @title = @raw.key?("title") ? string("title") : Texts.for(@config)["gallery"]
        @collection = label(string("collection"))
        @layout = base_layout
        @originals = directory("originals")
        @output = directory("output")
        @format = choice("format", FORMATS)
        @sizes = parse_sizes
        @roll = parse_roll
        @jobs = parse_jobs
        @gps = parse_gps
        @location = parse_location
        @dates = parse_page_block("dates", SettingsOptions::DEFAULT_DATES)
        @places = parse_page_block("places", SettingsOptions::DEFAULT_PLACES)
        @map = parse_page_block("map", SettingsOptions::DEFAULT_MAP)
        validate_quality!
        validate_dependencies!
      end

      def string(key)
        value = @raw.fetch(key, DEFAULTS[key])
        return value if value.is_a?(String) && !value.strip.empty?

        raise ArgumentError, "imgflow.gallery.#{key} must be a non-empty string, got: #{value.inspect}"
      end

      def boolean(key, default)
        value = @raw.fetch(key, default)
        return value if [true, false].include?(value)

        raise ArgumentError, "imgflow.gallery.#{key} must be true or false, got: #{value.inspect}"
      end

      def choice(key, allowed)
        value = string(key).downcase
        return value if allowed.include?(value)

        raise ArgumentError, "imgflow.gallery.#{key} must be one of #{allowed.join(', ')}, got: #{value}"
      end

      def normalize_url(value)
        url = "/#{value.strip.split('/').drop_while(&:empty?).join('/')}"
        url = "" if url == "/"
        return url if url.match?(URL_PATTERN)

        raise ArgumentError, "imgflow.gallery.url has unsupported characters: #{value.inspect}"
      end

      def label(value)
        return value if value.match?(LABEL_PATTERN)

        raise ArgumentError, "imgflow.gallery.collection must match #{LABEL_PATTERN.inspect}"
      end

      def base_layout
        return DEFAULTS["layout"] unless @raw.key?("layout")

        value = @raw["layout"]
        return nil if value.nil? || value == false || value.to_s.strip.empty?

        value.to_s
      end

      def directory(key)
        string(key).gsub(%r{\A/+}, "").chomp("/")
      end

      def parse_sizes
        given = @raw.fetch("sizes", {})
        raise ArgumentError, "imgflow.gallery.sizes must be a mapping" unless given.is_a?(Hash)

        unknown = given.keys.map(&:to_s) - ROLES
        raise ArgumentError, "imgflow.gallery.sizes has unknown role(s): #{unknown.join(', ')}" unless unknown.empty?

        sizes = DEFAULT_SIZES.merge(given.transform_keys(&:to_s))
        sizes.each { |role, value| validate_size!(role, value) }
        validate_size_order!(sizes)
        sizes
      end

      def validate_size!(role, value)
        return if value.is_a?(Integer) && value.positive?

        raise ArgumentError, "imgflow.gallery.sizes.#{role} must be a positive integer, got: #{value.inspect}"
      end

      def validate_size_order!(sizes)
        return if sizes["view"].between?(sizes["thumb"], sizes["big"])

        raise ArgumentError, "imgflow.gallery.sizes must satisfy thumb <= view <= big"
      end

      # Frames visible on each side of the current photo in the film roll; 0 = no roll.
      def parse_roll
        value = @raw.fetch("roll", DEFAULT_ROLL)
        return value if value.is_a?(Integer) && value >= 0

        raise ArgumentError, "imgflow.gallery.roll must be an integer >= 0, got: #{value.inspect}"
      end

      # Threads that generate missing images ahead of rendering; 1 = one at a time.
      # The tools use several threads themselves, so the default is half the cores.
      def parse_jobs
        value = @raw.fetch("jobs") { [Etc.nprocessors / 2, 1].max }
        return value if value.is_a?(Integer) && value.positive?

        raise ArgumentError, "imgflow.gallery.jobs must be a positive integer, got: #{value.inspect}"
      end

      def validate_quality!
        quality = @raw["quality"]
        return if quality.nil?

        values = quality.is_a?(Hash) ? quality_map(quality) : [quality]
        return if values.all? { |value| value.is_a?(Integer) && value.between?(1, 100) }

        raise ArgumentError, "imgflow.gallery.quality must be 1..100 (or a map of thumb/view/big to 1..100)"
      end

      def quality_map(quality)
        unknown = quality.keys.map(&:to_s) - ROLES
        raise ArgumentError, "imgflow.gallery.quality has unknown role(s): #{unknown.join(', ')}" unless unknown.empty?

        @raw["quality"] = quality.transform_keys(&:to_s)
        @raw["quality"].values
      end
    end
  end
end
