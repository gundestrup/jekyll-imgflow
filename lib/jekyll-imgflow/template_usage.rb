# frozen_string_literal: true

module JekyllImgFlow
  # What the templates around the gallery pages read: the gallery layouts, the
  # layouts they are nested in, and every include reachable from those. The
  # render cache asks it which costly inputs (the text of every post, the
  # clock) can show up on a gallery page at all.
  #
  # Only Liquid markup counts, not HTML or comments. An include whose name is
  # computed counts as every include it can name.
  class TemplateUsage
    LAYOUTS = %w[imgflow_gallery_folder imgflow_gallery_photo imgflow_gallery_map].freeze
    COMMENT = /\A\{%-?\s*comment\b/
    END_COMMENT = /\A\{%-?\s*endcomment\b/
    INCLUDE = /\A\{%-?\s*include\w*\s+(\{\{.*?\}\}|[^\s%]+)/m
    CLOCK = /\bsite\.time\b|["']now["']/
    CLOCK_COMPARISON = /[<>]=?\s*site\.time\b|\bsite\.time\s*[<>]=?/
    YEAR_ONLY = /\|\s*date:\s*["']%Y["']/

    def initialize(site)
      @site = site
      @markup = []
      @seen = {}
      LAYOUTS.each { |name| visit_layout(name) }
    end

    # @return [Boolean] true when a template mentions the pattern in Liquid
    def mentions?(pattern)
      @markup.any? { |tag| tag.match?(pattern) }
    end

    # Whether a template reads the field of some other item: `post.content`,
    # `map: "content"`. The page's own fields are part of its own fingerprint.
    def reads_field?(name)
      mentions?(/\b(?!(?:page|layout)\.)\w+\.#{name}\b|["']#{name}["']/)
    end

    # How exactly the templates print the build time: nil (not at all), :year
    # (a copyright line) or :exact. Comparing dates with it does not count.
    def clock
      printing = @markup.select { |tag| tag.gsub(CLOCK_COMPARISON, "").match?(CLOCK) }
      return if printing.empty?

      printing.all? { |tag| tag.match?(YEAR_ONLY) } ? :year : :exact
    end

    private

    def visit_layout(name)
      layout = @site.layouts[name]
      return if layout.nil? || @seen[layout.path]

      @seen[layout.path] = true
      scan(layout.content.to_s)
      visit_layout(layout.data["layout"])
    end

    def visit_include(name)
      path = @site.includes_load_paths.map { |dir| File.join(dir, name) }.find { |file| File.file?(file) }
      return if path.nil? || @seen[path]

      @seen[path] = true
      scan(File.read(path, encoding: "UTF-8").scrub)
    end

    def scan(text)
      tags = liquid_tags(text)
      @markup.concat(tags)
      tags.filter_map { |tag| tag[INCLUDE, 1] }.uniq.each do |name|
        names = name.start_with?("{{") ? computed_names(name, tags) : [name.delete(%q("'))]
        names.each { |include_name| visit_include(include_name) }
      end
    end

    # The Liquid tags and outputs of a template, split the way Liquid does it,
    # without those inside comments.
    def liquid_tags(text)
      comment = false
      text.split(Liquid::TemplateParser).select do |token|
        next false unless token.start_with?("{%", "{{")

        comment = true if token.match?(COMMENT)
        kept = !comment
        comment = false if token.match?(END_COMMENT)
        kept
      end
    end

    # The includes a `{% include {{ variable }} %}` can name: those starting
    # with the text the variable is assigned in the same template, or all.
    def computed_names(expression, tags)
      variable = expression[/\A\{\{-?\s*([\w-]+)\s*-?\}\}\z/, 1]
      prefixes = variable ? assigned_prefixes(variable, tags) : []
      return include_names if prefixes.empty? || prefixes.any?(&:nil?)

      include_names.select { |name| name.start_with?(*prefixes) }
    end

    # The leading text of each assignment, nil when it is not a plain string
    # with nothing but appended parts.
    def assigned_prefixes(variable, tags)
      tags.grep(/\A\{%-?\s*(?:assign|capture)\s+#{Regexp.escape(variable)}\b/).map do |tag|
        tag[/\A\{%-?\s*assign\s+[\w-]+\s*=\s*["']([^"']+)["']\s*(?:\|\s*append:[^|]*)*-?%\}\z/, 1]
      end
    end

    def include_names
      @include_names ||= @site.includes_load_paths.flat_map do |dir|
        Dir.glob("**/*", base: dir).select { |name| File.file?(File.join(dir, name)) }
      end.uniq
    end
  end
end
