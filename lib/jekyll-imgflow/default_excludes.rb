# frozen_string_literal: true

module JekyllImgFlow
  # Adds ImgFlow's generated directories (output, cache, gallery output) to
  # Jekyll's default excludes while the configuration is read, through
  # Jekyll's own `Configuration#add_default_excludes` — before the site exists.
  #
  # Jekyll empties `.jekyll-cache` whenever `site.config` differs from the
  # previous build, and it checks twice: when the site is created and when a
  # build starts. Adding the excludes later (in an `after_init` hook) made the
  # two checks disagree, so every build emptied the whole disk cache. The
  # reader and `jekyll serve`'s watcher read the same `exclude` list, so both
  # still skip these directories.
  module DefaultExcludes
    def add_default_excludes
      config = super
      return config unless config["exclude"].is_a?(Array)

      config["exclude"].concat(DefaultExcludes.patterns(config)).uniq!
      config
    end

    # @return [Array<String>] directory patterns ("dir/") for the generated
    #   directories; none when the settings are invalid (the after_init
    #   validation reports those)
    def self.patterns(config)
      settings = Config.new(Struct.new(:config).new(config))
      HooksSetup.generated_directories(settings)
                .map { |dir| HooksSetup.exclusion_pattern(dir) }
                .reject(&:empty?)
    rescue ArgumentError, Jekyll::Errors::FatalException
      []
    end
  end
end

Jekyll::Configuration.prepend(JekyllImgFlow::DefaultExcludes)
