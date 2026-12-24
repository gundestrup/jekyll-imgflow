# frozen_string_literal: true

require "jekyll-i18n-flow"

module JekyllImgFlow
  # The texts ImgFlow shows visitors, in one language. They come from
  # `locales/`; a site changes them with `imgflow.labels`. Values are plain
  # text: escape them where they enter HTML.
  class Texts
    Language = Jekyll::I18nFlow::Language
    CATALOG = Jekyll::I18nFlow::Catalog.new(File.expand_path("locales", __dir__))
    # Camera labels are stored in English in the manifest.
    EXIF_KEYS = {
      "Camera" => "camera", "Lens" => "lens", "Focal length" => "focal_length",
      "Aperture" => "aperture", "Shutter" => "shutter", "ISO" => "iso", "Taken" => "taken"
    }.freeze
    MODAL_KEYS = %w[modal_close modal_previous modal_next].freeze

    # Texts in the site's language, or in the language of a page.
    # @param config [Config]
    def self.for(config, page: nil)
      new(catalog(config.labels), Language.resolve(site: config.site, page: page))
    end

    # One catalog per set of labels, so that a mistake in them warns once.
    def self.catalog(labels)
      @catalogs ||= {}
      @catalogs[labels] ||= CATALOG.with_overrides(labels, source: "imgflow.labels")
    end

    def initialize(catalog, language)
      @catalog = catalog
      @language = language
    end

    def [](key, **values)
      @catalog.text(key, @language, **values)
    end

    # The month as it is written inside a date.
    def month(number) = self["month_#{number}"]

    # The month at the start of a title: some languages write it in lower case.
    def month_title(number)
      name = month(number)
      name[0].upcase + name[1..]
    end

    def exif(fields)
      fields.map do |field|
        key = EXIF_KEYS[field["label"]]
        key ? field.merge("key" => key, "label" => self[key]) : field
      end
    end

    # The image viewer's texts that differ from the English ones in its script.
    def modal
      english = CATALOG.locale(Language::DEFAULT)
      MODAL_KEYS.to_h { |key| [key.delete_prefix("modal_"), self[key]] }
                .reject { |key, text| english["modal_#{key}"] == text }
    end
  end
end
