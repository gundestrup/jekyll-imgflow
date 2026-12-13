# frozen_string_literal: true

module JekyllImgFlow
  # Render-time helpers for the ImgflowTag Liquid tag — input resolution,
  # dependency wiring, and failure tracking. Extracted to keep the tag class
  # under the RuboCop class length limit.
  module TagRenderHelpers
    private

    def page_identifier(page)
      (page && (page["path"] || page["url"] || page["name"])) || "unknown"
    end

    # Track processing failures so production builds can fail loudly instead
    # of silently deploying pages with missing images.
    def record_processing_failure(context, error)
      site = context.registers[:site]
      components = site.respond_to?(:imgflow_components) ? site.imgflow_components : nil
      return unless components

      failures = (components[:processing_failures] ||= [])
      page = page_identifier(context.registers[:page])
      failures << { page: page, image: @markup, error: error.message }
    end

    # Register the input image as a dependency of the page being rendered, so
    # Jekyll's incremental regenerator invalidates exactly the pages whose
    # tags reference it when the original is edited. No-op outside
    # incremental mode.
    def register_image_dependency(site, context, input_path)
      page = context.registers[:page]
      return unless site.respond_to?(:regenerator) && page.respond_to?(:key?) && page.key?("path")

      absolute_page_path = if page["collection"]
                             site.in_source_dir(site.config["collections_dir"], page["path"])
                           else
                             site.in_source_dir(page["path"])
                           end
      # add_dependency is a no-op unless the page already has a metadata
      # entry. Force-rendered pages never pass through `modified?`, so the
      # entry would never be created — register it first, or the dependency
      # wiring stays dead.
      site.regenerator.add(absolute_page_path) unless site.regenerator.metadata.key?(absolute_page_path)
      site.regenerator.add_dependency(absolute_page_path, input_path)
    rescue StandardError => e
      Jekyll.logger.debug "ImgFlow: dependency registration skipped: #{e.message}"
    end

    def resolve_input_path(image_path, site, config)
      input_path = resolve_image_path(image_path, site, config)
      raise ArgumentError, "Input image file not found: #{input_path}" unless File.file?(input_path)

      input_path
    end

    # Inputs inside the configured originals directory key originals-relative;
    # inputs elsewhere in the source tree are read-only external inputs keyed
    # site-relative — they are never scanned and never cleanup-eligible, and
    # Jekyll's ordinary static-file collection publishes them unchanged.
    def original_image_name(input_path, site, config)
      originals_dir = File.join(site.source, config.originals)
      return input_path.sub("#{originals_dir}/", "") if input_path.start_with?("#{originals_dir}/")

      input_path.sub("#{site.source}/", "")
    end
  end
end
