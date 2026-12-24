# frozen_string_literal: true

module JekyllImgFlow
  class Config
    # Sensible defaults — users only need to configure `originals` and `output`
    # (or even nothing at all). All other values fall back to these.
    DEFAULT_ORIGINALS = "assets/images/originals"
    DEFAULT_OUTPUT = "assets/images/optimized"
    DEFAULT_INPUT_FORMATS = %w[jpg jpeg png webp avif gif tiff tif svg].freeze
    # Output format priority: avif > webp > png > jpg (fallback).
    # The browser picks the first <source> format it supports, so avif is
    # served to modern browsers, webp as a fallback for avif, png for
    # transparency, and jpg as the universal <img> fallback.
    DEFAULT_FORMATS = %w[avif webp png jpg].freeze
    DEFAULT_SIZES = { "sm" => 400, "md" => 800, "lg" => 1200, "xl" => 2000 }.freeze
    DEFAULT_QUALITY = 85
    # Ordered by speed (see docs/providers.md benchmark):
    # sharp (14s) → libvips (22s) → imagemagick (31s) → imgproxy (31s) → weserv (30s) → flyimg
    DEFAULT_BACKEND_PRIORITY = %w[sharp libvips imagemagick imgproxy weserv flyimg].freeze
    # Format used for the <img> fallback in <picture> elements.
    # All other formats in `formats` get <source> tags for browsers that support them.
    DEFAULT_FALLBACK_FORMAT = "jpg"
    DEFAULT_IMAGE_MODAL = true
    # Usage-driven generation is the default: the full size/format matrix is
    # not bulk-generated. `pregenerate: true` opts into matrix cache warming
    # in development only.
    DEFAULT_PREGENERATE = false
    # Originals are inputs, not output: they are filtered out of the publishable
    # static-file set by default. `publish_originals: true` opts back into
    # publishing the whole configured originals directory.
    DEFAULT_PUBLISH_ORIGINALS = false
    DEFAULT_CACHE_DIR = ".cache/imgflow"

    # Core config keys mapped to their defaults (assigned as @ivar per key).
    CORE_CONFIG_DEFAULTS = {
      "originals" => DEFAULT_ORIGINALS,
      "output" => DEFAULT_OUTPUT,
      "input_formats" => DEFAULT_INPUT_FORMATS,
      "sizes" => DEFAULT_SIZES,
      "formats" => DEFAULT_FORMATS,
      "quality" => DEFAULT_QUALITY,
      "backend_priority" => DEFAULT_BACKEND_PRIORITY,
      "fallback_format" => DEFAULT_FALLBACK_FORMAT
    }.freeze

    # Boolean config keys with their defaults. These must be read with
    # `cfg.fetch` rather than `cfg[key] || default`, which would turn an
    # explicit `false` back into `true`.
    BOOLEAN_CONFIG_DEFAULTS = {
      "image_modal" => DEFAULT_IMAGE_MODAL,
      "pregenerate" => DEFAULT_PREGENERATE,
      "publish_originals" => DEFAULT_PUBLISH_ORIGINALS
    }.freeze

    # ImgFlow-specific behavior keys are not inherited from the shared
    # jekyll_picture_tag compatibility layer — picture_tag has no such keys,
    # so values there would activate ImgFlow behavior unintentionally.
    IMGFLOW_ONLY_KEYS = %w[pregenerate publish_originals gallery labels].freeze

    # Settings a derived (scoped) config may override. Everything else —
    # providers, backend priority, cache directory — is shared with the parent.
    SCOPABLE_KEYS = %w[originals output sizes formats quality].freeze

    attr_reader :site, :originals, :output, :input_formats, :sizes, :formats,
                :quality, :backend_priority, :imgproxy_url,
                :weserv_url, :flyimg_url,
                :optimize_qualities, :fallback_format, :image_modal,
                :pregenerate, :publish_originals, :gallery, :labels

    def initialize(site)
      @site = site
      cfg = merged_config
      assign_core_config(cfg)
      assign_provider_config(cfg)
      @optimize_qualities = cfg["optimize_qualities"] || default_optimize_qualities
      validate_backend_priority!
    end

    def assign_core_config(cfg)
      CORE_CONFIG_DEFAULTS.each do |key, default|
        instance_variable_set("@#{key}", cfg[key] || default)
      end
      BOOLEAN_CONFIG_DEFAULTS.each do |key, default|
        instance_variable_set("@#{key}", strict_boolean(cfg, key, default))
      end
    end

    def assign_provider_config(cfg)
      @imgproxy_url = cfg["imgproxy_url"]
      @weserv_url = cfg["weserv_url"]
      @flyimg_url = cfg["flyimg_url"]
      @gallery = cfg["gallery"]
      @labels = cfg["labels"]
    end

    def default_optimize_qualities
      {
        "low" => 30,
        "medium" => 50, # Uses default quality
        "high" => 85, # Uses default quality
        "maximum" => 95,
        "default" => 75
      }
    end

    # A copy of this config with a few settings replaced. Used by the gallery,
    # which has its own originals/output directories and sizes but shares the
    # providers, quality defaults and cache directory with the main config.
    # @param overrides [Hash{String,Symbol=>Object}] keys from SCOPABLE_KEYS
    # @return [Config]
    def scoped(overrides)
      unknown = overrides.keys.map(&:to_s) - SCOPABLE_KEYS
      raise ArgumentError, "Cannot scope config keys: #{unknown.join(', ')}" unless unknown.empty?

      dup.tap do |copy|
        overrides.each { |key, value| copy.instance_variable_set("@#{key}", value) }
      end
    end

    def cache_dir
      merged_config["cache_dir"] || DEFAULT_CACHE_DIR
    end

    def docker_config
      {
        enabled: merged_config.key?("imgproxy_url") ||
          merged_config.key?("weserv_url") ||
          merged_config.key?("flyimg_url"),
        imgproxy_url: @imgproxy_url,
        weserv_url: @weserv_url,
        flyimg_url: @flyimg_url
      }
    end

    def docker_enabled
      docker_config[:enabled]
    end

    def sharp_url
      merged_config["sharp_url"]
    end

    # Determine if params represent a default or specialized version
    # @param params [Hash] Operation parameters
    # @return [Symbol] :default or :specialized
    def determine_version_type(params)
      if params[:width] && @sizes.value?(params[:width]) &&
         (!params[:format] || @formats.include?(params[:format])) &&
         (!params[:quality] || params[:quality] == @quality)
        :default
      else
        :specialized
      end
    end

    private

    # Read a boolean config key, rejecting non-boolean values rather than
    # silently coercing them.
    def strict_boolean(cfg, key, default)
      value = cfg.fetch(key, default)
      return value if [true, false].include?(value)

      raise ArgumentError,
            "imgflow.#{key} must be true or false, got: #{value.inspect}"
    end

    def merged_config
      shared = (@site.config["shared_images_configs"] || {}).except(*IMGFLOW_ONLY_KEYS)
      overrides = @site.config["imgflow"] || {}
      shared.merge(overrides)
    end

    def validate_backend_priority!
      # No manual-only providers to validate
    end
  end
end
