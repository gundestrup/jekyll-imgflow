# frozen_string_literal: true

require "json"
require "fileutils"
require "digest"

module JekyllImgFlow
  # Manages the manifest of generated images
  # Tracks default vs specialized versions and page usage for cleanup
  class ManifestManager
    CHECKPOINT_SECONDS = 5

    VERSION_TYPES = %w[default specialized].freeze
    attr_reader :manifest_path

    def initialize(site)
      @site = site
      @config = JekyllImgFlow::Config.new(site)
      @file_cleaner = GeneratedFileCleaner.new(site, @config)
      @manifest_path = File.join(@site.source, @config.cache_dir, "imgflow-manifest.json")
      @legacy_manifest_paths = legacy_manifest_paths
      @manifest = load_manifest(manifest_load_path)
      @current_provider = current_provider

      # Check if provider changed and invalidate cache if needed
      handle_provider_change if provider_changed?
    end

    # Load existing manifest or create new one
    def load_manifest(path = @manifest_path)
      return empty_manifest unless path && File.exist?(path)

      load_manifest_file(path)
    rescue JSON::ParserError => e
      Jekyll.logger.warn "ImgFlow: Corrupt manifest file, starting fresh: #{e.message}"
      empty_manifest
    end

    def load_manifest_file(path)
      data = JSON.parse(File.read(path))
      images = manifest_images(data)
      migrate_legacy_manifest(images)
    end

    def manifest_images(data)
      if data.is_a?(Hash) && data.key?("images")
        @cached_provider = data["provider"]
        @render_fingerprints = data["render"] || {}
        data["images"] || {}
      else
        @cached_provider = nil
        @render_fingerprints = {}
        data
      end
    end

    def empty_manifest
      @cached_provider = nil
      {}
    end

    # Detect and migrate legacy manifest entries (pre-0.1.11 format).
    # Old entries have operations like {"width": 400} without format/quality
    # and no file_digest. Clearing them lets the build re-register existing
    # output files without reprocessing (output_up_to_date? check handles this).
    def migrate_legacy_manifest(images)
      legacy = images.any? do |_name, data|
        versions = data.dig("versions", "default") || []
        versions.any? { |v| v["file_digest"].nil? || !v["operations"].key?("format") }
      end
      if legacy
        Jekyll.logger.info "ImgFlow: Detected legacy manifest format, " \
                           "clearing entries for re-registration."
        images.clear
      end
      images
    end

    # Save manifest to disk
    def save
      @usage_reset = false # a full save leaves a consistent record
      # Store current provider at top level of manifest
      manifest_data = {
        "provider" => @current_provider,
        "render" => @render_fingerprints || {},
        "images" => @manifest
      }
      content = JSON.pretty_generate(manifest_data)
      if File.exist?(@manifest_path) && File.binread(@manifest_path) == content
        cleanup_legacy_manifests
        return
      end

      directory = File.dirname(@manifest_path)
      temporary_path = "#{@manifest_path}.tmp-#{Process.pid}-#{Thread.current.object_id}"
      FileUtils.mkdir_p(directory)
      File.open(temporary_path, "wb") do |file|
        file.write(content)
        file.flush
        file.fsync
      end
      File.rename(temporary_path, @manifest_path)
      cleanup_legacy_manifests
    ensure
      FileUtils.rm_f(temporary_path) if temporary_path
    end

    # Save during a long build, at most every few seconds, so that a build that is
    # broken off in any way (interrupt, kill, crash) keeps what it has generated.
    #
    # Not once pages are rendering: their page usage is then half rebuilt, and a
    # kill would leave a record from which unchanged pages lose their images.
    # Such a build is saved in full when it ends.
    def checkpoint(interval = CHECKPOINT_SECONDS)
      return if @usage_reset

      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      return if @checkpoint_at && now - @checkpoint_at < interval

      save
      @checkpoint_at = now
    end

    # Content digest of an original, reused across builds while the file's
    # mtime and size stay unchanged. The manifest is the persistent store, so
    # unchanged originals are not re-read and re-hashed on every build (or
    # once per variant of the same original). When the stat changes the file
    # is hashed again and the stored stat and digest are updated; a file whose
    # content changed without its stat changing is the accepted, conventional
    # staleness tradeoff (same as the EXIF cache and Jekyll's own caches).
    def file_digest_for(original_name, path)
      stat = File.stat(path)
      image = @manifest[original_name]
      return image["file_digest"] if image && image["file_digest"] && same_stat?(image, stat)

      digest = Digest::SHA256.file(path).hexdigest
      image = manifest_image(original_name, digest)
      image["file_digest"] = digest
      image["mtime"] = stat.mtime.to_f
      image["size"] = stat.size
      digest
    end

    # Extracted file metadata (EXIF display fields, date taken, keywords, GPS
    # and place names) kept in the manifest entry, next to the digest and the
    # stat it was read from. Returns the stored hash when it was read from the
    # same file (mtime + size match) with the same field list; nil otherwise.
    def metadata_for(original_name, path, fields)
      return unless File.file?(path)

      stat = File.stat(path)
      entry = @manifest[original_name]
      data = entry && entry["metadata"]
      return unless data.is_a?(Hash) && data["fields"] == fields && same_stat?(entry, stat)

      data["data"]
    end

    # The stored stat matches the file (mtime within a millisecond, same size).
    def same_stat?(entry, stat)
      entry["size"] == stat.size && (entry["mtime"].to_f - stat.mtime.to_f).abs < 0.001
    end

    def store_metadata(original_name, path, fields, data)
      stat = File.stat(path)
      entry = manifest_image(original_name, nil)
      entry["mtime"] = stat.mtime.to_f
      entry["size"] = stat.size
      entry["metadata"] = { "fields" => fields, "data" => data }
    end

    # The render cache fingerprints of the previous build ("render" section).
    def render_fingerprints
      @render_fingerprints ||= {}
    end

    def store_render_fingerprints(fingerprints)
      @render_fingerprints = fingerprints
    end

    # Reset the page usage of the given pages (they are about to re-render and
    # re-register exactly what they use).
    def reset_page_usage(page_paths)
      @usage_reset = true # until the next save, the usage record is incomplete
      wanted = page_paths.to_set
      @manifest.each_value do |data|
        VERSION_TYPES.each do |type|
          (data.dig("versions", type) || []).each do |version|
            version["used_on"]&.reject! { |page| wanted.include?(page) }
          end
        end
      end
    end

    # Forget the usage of pages that no longer exist.
    def prune_page_usage(known_page_paths)
      known = known_page_paths.to_set
      @manifest.each_value do |data|
        VERSION_TYPES.each do |type|
          (data.dig("versions", type) || []).each do |version|
            version["used_on"]&.select! { |page| known.include?(page) }
          end
        end
      end
    end

    # The generated files a set of pages depends on: used by the render cache
    # to publish the images of pages that are skipped this build.
    # @return [Hash{String=>Array<String>}] output path => the pages using it
    def outputs_used_by(page_paths)
      wanted = page_paths.to_set
      outputs = {}
      @manifest.each_value do |data|
        VERSION_TYPES.each do |type|
          (data.dig("versions", type) || []).each do |version|
            used = Array(version["used_on"]).select { |page| wanted.include?(page) }
            next if used.empty?

            (outputs[version["output"]] ||= []).concat(used)
          end
        end
      end
      outputs
    end

    # Remove the entries (and generated files) of deleted or moved gallery
    # photos: external entries live outside the main originals root, so the
    # main deleted-originals cleanup never sees them.
    def cleanup_gallery(originals_prefix, current_keys)
      keep = current_keys.to_set
      prefix = "#{originals_prefix.chomp('/')}/"
      @manifest.delete_if do |key, data|
        next false unless key.start_with?(prefix) && data["external"]
        next false if keep.include?(key)

        VERSION_TYPES.each do |type|
          (data.dig("versions", type) || []).each { |version| @file_cleaner.delete(version["output"]) }
        end
        true
      end
    end

    # Get current provider from site config
    def current_provider = @config.backend_priority&.first || "unknown"

    # Clean up manifest entries for deleted original images
    # @param current_originals [Array<String>] Paths relative to the originals directory
    def cleanup_deleted_originals(current_originals)
      current_set = current_originals.to_set

      @manifest.each_key do |original_name|
        next if current_set.include?(original_name)
        # Inputs outside the configured originals directory are read-only
        # external inputs: never scanned and never subject to this cleanup.
        next if @manifest[original_name]["external"]

        data = @manifest.delete(original_name)
        VERSION_TYPES.each do |type|
          (data.dig("versions", type) || []).each do |version|
            @file_cleaner.delete(version["output"])
          end
        end
        Jekyll.logger.debug "🗑️  Removed manifest entry for deleted original: #{original_name}"
      end
    end

    # Matrix cleanup only applies to the main originals' default matrix.
    # External inputs (the folder gallery) are typed :default against their own
    # scoped sizes/formats, which never match the main matrix: without this
    # guard a development `pregenerate` build would delete the gallery's
    # thumb/view variants right after prewarm, and rendering would regenerate
    # them one by one on every build.
    def cleanup_obsolete_defaults(expected_operations)
      @manifest.each_value do |data|
        next if data["external"]

        versions = data.dig("versions", "default") || []
        versions.reject! do |version|
          obsolete = expected_operations.none? do |operations|
            same_operations?(version["operations"], operations)
          end
          @file_cleaner.delete(version["output"]) if obsolete
          obsolete
        end
      end
    end

    # Normalize operations for consistent comparison after JSON persistence.
    def normalize_operations(operations)
      case operations
      when Hash
        operations.to_h do |key, value|
          [key.to_s, normalize_operations(value)]
        end
      when Array
        operations.map { |value| normalize_operations(value) }
      when Symbol
        operations.to_s
      else
        operations
      end
    end

    def same_operations?(left, right) = normalize_operations(left) == normalize_operations(right)

    # Check if a specific image version exists and is up-to-date
    def version_exists?(original_name, operations, type = :specialized, file_digest = nil)
      return false unless @manifest[original_name]

      # Provider change is already handled in initialize, so just check operations
      versions = @manifest.dig(original_name, "versions", type.to_s) || []
      Jekyll.logger.debug "🔍 ManifestManager: Looking for operations: #{operations.inspect} in #{versions.length} #{type} versions"

      result = versions.any? do |version|
        same_operations?(version["operations"], operations) &&
          (!file_digest || version["file_digest"] == file_digest)
      end
      Jekyll.logger.debug "🔍 ManifestManager: Final result: #{result}"
      result
    end

    # Check if the provider has changed since the manifest was created
    def provider_changed?
      # If no cached provider, this is a new manifest
      return false if @cached_provider.nil?

      # Provider changed if current doesn't match cached
      @cached_provider != @current_provider
    end

    # Handle provider change by invalidating cache and cleaning optimized directory
    def handle_provider_change
      Jekyll.logger.warn "ImgFlow:",
                         "Provider changed from '#{@cached_provider}' to '#{@current_provider}'"
      Jekyll.logger.warn "ImgFlow:", "Invalidating cache and cleaning optimized directory..."

      deleted_count = @file_cleaner.clear
      Jekyll.logger.warn "ImgFlow:",
                         "Deleted #{deleted_count} cached images from optimized directory"

      # Clear manifest cache
      @manifest.clear
      Jekyll.logger.warn "ImgFlow:",
                         "Manifest cache cleared - all images will be regenerated with '#{@current_provider}'"

      # Update cached provider to current
      @cached_provider = @current_provider
    end

    # Get output path for a specific version
    def get_version_output(original_name, operations, type = :specialized)
      return unless @manifest[original_name]

      versions = @manifest.dig(original_name, "versions", type.to_s) || []
      version = versions.find { |v| same_operations?(v["operations"], operations) }
      version&.dig("output")
    end

    # Update page usage for an existing version
    # This is a convenience method that calls register_version
    def update_page_usage(original_name, operations, type, page_path)
      Jekyll.logger.debug "🔍 update_page_usage: original_name=#{original_name}, operations=#{operations.inspect}, type=#{type}, page_path=#{page_path}"

      # Get the existing version's output path (already relative)
      output_path = get_version_output(original_name, operations, type)
      Jekyll.logger.debug "🔍 update_page_usage: output_path=#{output_path}"
      return unless output_path

      # Get the existing version to preserve provider
      versions = @manifest.dig(original_name, "versions", type.to_s) || []
      version = versions.find { |v| same_operations?(v["operations"], operations) }
      provider = version&.dig("provider")
      Jekyll.logger.debug "🔍 update_page_usage: provider=#{provider}, current used_on=#{version&.dig('used_on')&.inspect}"

      # Call register_version to update page usage (output_path is already relative)
      register_version(original_name, output_path, operations, type, page_path, nil, provider)
      Jekyll.logger.debug "🔍 update_page_usage: completed register_version call"
    end

    # Register a new image version
    def register_version(original_name, output_path, operations, type, page_path,
                         file_digest = nil, provider = nil)
      image = manifest_image(original_name, file_digest)
      image["file_digest"] = file_digest if file_digest
      versions = image["versions"][type.to_s] ||= []
      normalized = normalize_operations(operations)
      page_paths = normalize_page_paths(page_path)
      version = versions.find { |entry| same_operations?(entry["operations"], normalized) }

      if version
        update_version(version, output_path, page_paths, file_digest, provider)
      else
        versions << new_version(output_path, normalized, type, page_paths, file_digest, provider)
      end
    end

    def manifest_image(original_name, file_digest)
      @manifest[original_name] ||= {
        "versions" => { "default" => [], "specialized" => [] },
        "file_digest" => file_digest,
        "external" => external_input?(original_name)
      }
    end

    # An input is external when it does not resolve inside the configured
    # originals directory but does resolve site-relative. Determined once at
    # first registration (when the input is known to exist) and persisted, so
    # deleted-original cleanup can never purge external inputs later.
    def external_input?(original_name)
      !File.file?(File.join(@site.source, @config.originals, original_name)) &&
        File.file?(File.join(@site.source, original_name))
    end

    def normalize_page_paths(page_path)
      if page_path.is_a?(Array)
        page_path
      else
        (page_path ? [page_path] : [])
      end
    end

    def update_version(version, output_path, page_paths, file_digest, provider)
      version["used_on"] ||= []
      page_paths.each { |path| version["used_on"] << path if path && !version["used_on"].include?(path) }
      version["output"] = output_path
      version["file_digest"] = file_digest if file_digest
      version["provider"] = provider if provider
    end

    def new_version(output_path, operations, type, page_paths, file_digest, provider)
      {
        "output" => output_path,
        "operations" => operations,
        "type" => type.to_s,
        "used_on" => page_paths,
        "created_at" => Time.now.to_i,
        "file_digest" => file_digest,
        "provider" => provider
      }
    end

    # Check if image version is default type
    def default_version?(original_name, operations)
      return false unless @manifest[original_name]

      versions = @manifest.dig(original_name, "versions", "default") || []
      versions.any? { |v| same_operations?(v["operations"], operations) }
    end

    # Find orphaned specialized images (not used on any page)
    def find_orphans
      orphans = []

      @manifest.each do |original_name, data|
        specialized = data.dig("versions", "specialized") || []
        specialized.each do |version|
          next unless version["used_on"].nil? || version["used_on"].empty?

          orphans << {
            "original" => original_name,
            "output" => version["output"],
            "operations" => version["operations"]
          }
        end
      end

      orphans
    end

    # Remove page from all image version usage tracking
    def remove_page_usage(page_path)
      @manifest.each_value do |data|
        VERSION_TYPES.each do |type|
          versions = data.dig("versions", type) || []
          versions.each do |version|
            version["used_on"]&.delete(page_path)
          end
        end
      end
    end

    # Cleanup orphaned specialized images
    def cleanup_orphans
      orphans = find_orphans
      cleaned = []

      orphans.each do |orphan|
        if @file_cleaner.delete(orphan["output"])
          cleaned << orphan["output"]
          Jekyll.logger.info "🗑️  Cleaned orphaned image: #{orphan['output']}"
        end

        # Remove from manifest
        versions = @manifest.dig(orphan["original"], "versions", "specialized") || []
        versions.reject! { |v| same_operations?(v["operations"], orphan["operations"]) }
      end

      cleaned
    end

    # Get all versions for an original image
    def get_versions(original_name)
      @manifest.dig(original_name, "versions") || { "default" => [], "specialized" => [] }
    end

    # Check if original image has any versions
    def versions?(original_name)
      return false unless @manifest[original_name]

      versions = @manifest[original_name]["versions"]
      (versions["default"]&.any? || false) || (versions["specialized"]&.any? || false)
    end

    private

    def legacy_manifest_paths
      [
        File.join(@site.source, "assets", "images", "imgflow-manifest.json"),
        File.join(@site.dest, "assets", "images", "imgflow-manifest.json")
      ].reject { |path| path == @manifest_path }
    end

    def manifest_load_path
      return @manifest_path if File.exist?(@manifest_path)

      @legacy_manifest_paths.find { |path| File.exist?(path) }
    end

    def cleanup_legacy_manifests
      @legacy_manifest_paths.each { |path| FileUtils.rm_f(path) }
    end
  end
end
