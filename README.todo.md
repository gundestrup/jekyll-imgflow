# README TODO

## Shared contract fixtures — OPEN

This gem is the build-time source of truth for image behavior: image source
discovery, ImgFlow Liquid tag syntax, image paths, transformations, and
image-specific configuration. The VS Code companion extension
(`jekyll-imgflow-vscode`) mirrors that observable behavior in TypeScript for
authoring-time autocomplete.

To keep the two implementations from drifting without coupling them at
runtime, this gem should own a small, versioned contract fixture set for the
image behavior it defines, and the VS Code extension should pin/copy the
relevant fixtures for its own tests rather than live-linking a branch.

### Ownership model

```text
jekyll-imgflow (this repo)
  spec/fixtures/contracts/image-tags/v1/
    basic-images.yml
    nested-image-paths.yml
    preset-examples.yml
    tag-syntax.yml

jekyll-imgflow-vscode (separate repo)
  test/fixtures/jekyll-imgflow-contract/v1/   # pinned copy
  test/fixtures/jekyll-site/                  # combined ImgFlow + Documents integration site
```

This gem owns the canonical image-tag fixtures because it defines the
build-time behavior. The VS Code extension copies/pins them and tests that
its TypeScript interpretation produces the same observable results.

The combined `jekyll-site/` integration fixture is owned by the VS Code
extension, because it is the only project that exercises ImgFlow and
Documents together in one workspace.

### Fixture scope

Image-tag fixtures should cover only authoring-visible behavior:

- Image source discovery
- ImgFlow tag syntax
- Image path handling
- Preset names and parameter completions
- Image configuration

They should NOT duplicate image transformation internals, manifest cache
behavior, provider implementations, or Jekyll rendering. Those belong in
this gem's own internal test suite, not in the cross-repository contract.

### Versioning and consumption

- Each fixture set carries a version directory (`v1/`).
- The VS Code extension records the source commit/gem version it pins to.
- Fixtures are copied into the consumer's test tree so tests run offline and
  reproducibly — no network fetch during every CI run.
- A future sync script in the VS Code repo may automate copying, but is not
  required initially.
- Fixture/schema changes are treated as compatibility changes and updated
  through explicit pull requests in each consumer.

### Why not a single shared fixture repository now

A neutral `jekyll-contract-fixtures` repository would add another release
process, another versioning system, cross-repository coordination, and more
CI complexity. It becomes worthwhile only when multiple external consumers
actually need the same fixtures. Until then, this gem owns its contract and
consumers pin copies.

### Why not live-link fixtures

A live branch dependency or per-run network download would make tests
non-reproducible, dependent on GitHub/network availability, vulnerable to
unexpected fixture changes, and hard to correlate with a released gem version.

## Development and deploy image processing — ✅ IMPLEMENTED in v1.0.0 (2026-12-13)

Status: shipped as usage-driven generation and publication (option 5 below); see the
`[1.0.0] - 2026-12-13` entry in `CHANGELOG.md`. The rest of this section is the design
record and its acceptance criteria.

### Goal

By default, development and production builds should create optimized variants
on demand from rendered ImgFlow tags, not bulk-generate the configured
size/format matrix. The optimized output directory should be excluded from
normal Jekyll collection by default. The configured originals directory should
also be unpublished by default, but it must not become a `jekyll-watch` ignore:
filter collected originals out of `site.static_files` after the read phase,
then re-register only original fallbacks actually emitted by tags.

Copy only generated variants, original fallbacks, and modal variants actually
referenced by rendered ImgFlow output; allow users to opt into publishing all
configured originals. Unused generated files may remain in the source cache
after a build, but must not be copied into `_site`. Keeping those files allows
builds in a persistent workspace to reuse prior work.

Rendered tags are the authoritative usage signal. Do not revive `TagScanner` as
the deploy source of truth: it cannot reliably evaluate Liquid variables,
presets in every context, layouts, includes, or generator-produced content.
Scanning final HTML for image URLs is useful as a test oracle, but it is not a
sufficient primary mechanism either: `direct_url` values can be consumed in
data attributes or scripts, absolute URLs and `baseurl` need careful reversal,
srcset parsing is easy to get wrong, and non-HTML output can still reference
images. Register files at the point ImgFlow chooses them; use rendered-output
scanning only to catch omissions in integration tests.

### Approaches considered

#### 1. Generate in a cache directory, then copy used files after Jekyll writes

This separates work files from deploy output and can preserve public URLs, but
requires a second copy phase, stale-destination cleanup, and path coordination.
It duplicates work Jekyll already performs when writing static files. Use this
only if ImgFlow must avoid registering files with Jekyll.

#### 2. Use `_originals` and `_optimized`, with used files in the asset root

Jekyll does not normally read underscore-prefixed paths, so these directories
can hold source and cached images without being copied automatically. However,
images created during rendering are discovered too late for Jekyll's initial
source read. ImgFlow must still register them as static files or copy them
itself. Putting generated files at the asset root also changes or complicates
public paths and mixes generated files with user-managed assets.

#### 3. Exclude the optimized directory and register only used files

This reuses Jekyll's `exclude` configuration and static-file writer. It avoids
a separate public staging directory and keeps the existing output URL. ImgFlow
already registers newly generated outputs as `Jekyll::StaticFile` objects.
With the output directory excluded before Jekyll reads the site, only files
explicitly registered by ImgFlow are copied.

This remains the right mechanism for optimized output. It is not the right
mechanism for originals, because `jekyll-watch` also treats Jekyll exclusions
as paths to ignore.

#### 4. Earlier refinement: production allowlist (superseded by option 5)

This was a production-focused refinement of approach 3, not a new storage
layout. Option 5 supersedes its production-only distinction: it applies the
same used-file allowlist in development and production, and makes on-demand
generation and original non-publication the defaults.

- Keep the configured originals and optimized paths; do not add a `used/`
  directory or copy generated files to another source folder.
- Exclude the configured optimized output before source reading; filter
  originals after source reading when they should not be published wholesale.
- Skip the build-time default matrix by default in both environments.
- While rendering tags, register every local file that ImgFlow returns in its
  HTML: newly generated files, cached files, original-file fallbacks, and final
  modal variants.
- Let Jekyll copy the registered files during its normal write phase. A normal
  full build should let Jekyll remove stale destination files.

The bundled Jekyll 4.4.1 was checked: an excluded output directory is not
auto-collected, while an explicitly registered `Jekyll::StaticFile` from that
directory is still written to `_site`. Retest this behavior against every
Jekyll version supported by the gem.

#### 5. Usage-driven generation and deploy filtering (recommended)

This option makes usage-driven processing the default in every environment.
ImgFlow creates the variants required by rendered tags and does not publish
unused originals or optimized files by default. The two behaviors remain
independently configurable:

- **Bulk generation** — default off in both development and production. Keep
  `pregenerate: true` as an explicit development-only opt-in to the old matrix;
  production always skips it.
- **Original publication** — default off in both development and production.
  An explicit `publish_originals: true` publishes every file in the configured
  originals directory. Otherwise, tag-requested variants and original fallbacks
  are registered individually.

Use two independent boolean settings:

- `imgflow.pregenerate`, default `false`, controls the legacy configured
  size/format matrix. `true` enables it only in development; production always
  processes on demand.
- `imgflow.publish_originals`, default `false`, controls whether Jekyll copies
  every file under the configured `originals` directory in any environment.
  When false, that directory stays on disk as processing input but is removed
  from Jekyll's publishable static-file set after reading. ImgFlow registers an
  original only when rendered ImgFlow output falls back to it.

By default, exclude the configured optimized `output` directory before Jekyll
reads the site, and filter the configured `originals` directory out of
`site.static_files` after Jekyll reads the site. Do not use Jekyll's `exclude`
for the originals directory: `jekyll-watch` turns exclusions into filesystem
ignores, so excluding originals would prevent image edits from triggering a
rebuild.

| Build environment | `pregenerate: false` (default) | `pregenerate: true` |
| --- | --- | --- |
| Development | Skip the matrix; generate tag-requested variants on demand. | Explicit legacy opt-in: generate the matrix, plus render-time requests. |
| Production | Skip the matrix; generate/reuse tag-requested variants only. | Skip the matrix even if this is set to true. |

The strict used-only behavior applies in every mode (decision D8, DECIDED):
`pregenerate: true` in development only warms the cache — matrix outputs that
no rendered tag references are generated into the source cache but are never
published. Publication is uniform: only what rendered tags emit reaches
`_site`, regardless of how the files came to exist.

| Original policy (both environments) | Result |
| --- | --- |
| `publish_originals: false` (default) | Remove collected originals from the publishable static-file set; register original files only when rendered ImgFlow output uses them as fallbacks. |
| `publish_originals: true` | Keep the configured originals directory in Jekyll's normal file collection, so all originals are published. |

With both filters enabled by default, the guarantee is “publish
ImgFlow-managed generated variants and original fallbacks used by rendered
ImgFlow tags.” It is not a site-wide scan of every image reference. Original
files outside the configured `originals` directory, and direct Markdown, raw
HTML, CSS, JavaScript, or user-provided `link:` references, are not necessarily
tracked. If users rely on those references, they can enable
`publish_originals: true` for the configured originals directory; other paths
need normal Jekyll inclusion or a separate allowlist mechanism.

Defaulting `publish_originals` to false changes current behavior because Jekyll
currently copies all originals. Defaulting `pregenerate` to false also stops
today's bulk matrix in development. Call both changes out prominently in
release notes. If backward compatibility is more important than the new
default, keep the respective option true temporarily—but the default will then
not be strictly used-only.

“Used” means used by the final markup, not merely processed somewhere in the
tag pipeline. In `<picture>`, `<img srcset>`, and `naked_srcset` output, every
returned variant is normally referenced. In `direct_url`, only one URL is
returned, so generating every configured format would violate the “create what
is used” goal even though those extra files would not necessarily be published.
Format selection must therefore be markup-aware. Modal variants count as used
when modal output references them, but the default `image_modal: true` means a
single tag can generate normal-format variants plus same-width modal variants;
users who want the smallest possible generation set can disable modal output
globally or per image.

##### Verified implementation facts and corrections

1. **Jekyll lifecycle and cleanup** — Jekyll 4.4.1 processes sites as
   `reset -> read -> generate -> render -> cleanup -> write`. `reset` empties
   `site.static_files` on every build. `cleanup` runs before `write` and removes
   obsolete destination files unless `keep_files` preserves them. Explicitly
   registered static files from an excluded source directory are still written.
   This mechanism is sound for full builds. In watch mode the `Site` object is
   created once: `Jekyll::Watcher` reuses the same instance and calls
   `site.process` directly on every change, so `:after_init` fires only once
   per process and never re-runs on rebuilds. One-time setup (exclusion
   mutation, directory creation) belongs there; anything that must be
   re-evaluated per build must use `:after_reset` (which `reset` triggers on
   every build), `:post_read`, or `:pre_render` instead. `reset` also clears
   the regenerator cache, the liquid renderer, and `@site_cleaner` on every
   build, including watch rebuilds.
2. **Do not replace the exclusion array** — `EntryFilter` reads `site.exclude`,
   not just `site.config["exclude"]`. Jekyll initially shares the same mutable
   array between `site.exclude`, `site.config["exclude"]`, and the options
   object later passed to `jekyll-watch`. Mutating that array in place updates
   all three. Reassigning `site.config["exclude"]` to a new array can silently
   disconnect the reader and watcher. The implementation should append to
   `site.exclude` in place and keep `site.config["exclude"]` pointing at that
   array; do not rely on object-identity accidents such as `Array(array)`
   returning the same object. The watch consequence of getting this wrong is
   severe: if reassignment disconnects the watcher options, the optimized
   output directory stays watched, and every image written during rendering
   fires the Listen handler again — repeated rebuild loops that are potentially
   endless while any per-build rewrite still occurs (for example animated-GIF
   copies, which are re-copied on every render).
3. **Directory exclusions need a trailing slash** — Jekyll's string exclusion
   matching uses `start_with?` as one of its tests. Excluding
   `assets/images/originals` also excludes a sibling such as
   `assets/images/originals2`. A disposable probe confirmed this. Normalize
   directory exclusions with a trailing slash (`assets/images/originals/`) so
   the exact directory and descendants are matched without swallowing sibling
   prefixes. Apply the same correction to `cache_dir` and the optimized output
   directory.
4. **`include` can defeat exclusions** — an explicit Jekyll `include` matching
   an original or optimized file gives that file a pass even when it also
   matches `exclude`. This was confirmed with a probe. Detect or document such
   collisions; do not promise strict filtering when users explicitly include
   overlapping paths. Jekyll's special underscore/dot-path rules also mean
   `publish_originals: true` does not automatically publish a custom
   `_originals` or `.originals` directory unless the user includes it.
5. **Originals must remain watch-visible** — `jekyll-watch` builds its ignore
   list from the original options exclusion array. A probe confirmed that
   adding `assets/images/originals/` as a real exclusion makes the watcher
   ignore image edits. Therefore use `exclude` for generated output, but use a
   `:post_read` static-file filter for unpublished originals. A second probe
   confirmed that post-read filtering omits originals from `_site` while the
   watcher does **not** ignore the originals directory. `jekyll-watch` also
   creates ignore regexes only for excluded paths that exist when the listener
   starts. If the optimized output or cache directory does not exist yet, later
   generated files are still watched. Create those directories during
   `:after_init`, before the watcher is constructed, or accept an extra rebuild
   on first generation.
6. **Incremental builds can actively delete needed images** — this is stronger
   than “incremental output is not strictly filtered.” In incremental mode,
   unchanged pages are not rendered, so their tags cannot register anything.
   Since `reset` cleared `static_files` and the optimized directory is
   excluded, Jekyll's cleaner treats their existing destination images as
   obsolete and deletes them. A disposable probe confirmed: first build wrote a
   render-registered image; a second unchanged incremental build did not render
   the page and deleted that image from `_site`.
7. **A brute-force incremental correctness shim works** — before rendering in
   incremental mode, force every page and document to regenerate:

   ```ruby
   site.pages.each { |page| site.regenerator.force(site.in_source_dir(page.relative_path)) }
   site.documents.each { |doc| site.regenerator.force(doc.path) }
   ```

   A probe confirmed that this makes unchanged pages render again and preserves
   render-registered images. This largely removes the performance benefit of
   incremental rendering for sites using ImgFlow, but it is small, correct, and
   much easier than reconstructing per-page registrations. Treat it as the
   first implementation's compatibility shim. A later optimization can use
   Jekyll dependencies or manifest page usage to force only pages that use
   images. Dependency tracking alone is not sufficient for registration,
   because unchanged pages still need to execute tags or have their files
   carried forward before cleanup. Manifest `used_on` is also unreliable as a
   forcing signal in incremental mode: `reset_page_usage` is skipped for
   incremental builds, so when a tag is removed from an edited page that page
   stays in `used_on` indefinitely — there is no pruning path. Any future
   optimization that forces only image-using pages must first make usage
   tracking trustworthy in incremental mode.
8. **Render-time output is already source-based** — `ImgflowTag#variant_context`
   and `OperationProcessor#process_operation` both use
   `resolve_source_output_path`. The earlier concern that render-time variants
   might be written only under `_site` is not true in current production code.
   `PathResolver#resolve_output_path` is destination-oriented but currently has
   no production callers; several tests still use it. Do not design around it as
   the render-time path, and consider removing or renaming it separately.
9. **Registration must cover every emitted file** — newly generated outputs are
   registered, but `ImgflowTag#cached_variant` is not; empty-operation and
   no-provider paths return originals without registration; modal candidates
   can add further files. Registration must not depend on provider availability.
   Register original fallbacks when originals are filtered, and register the
   final modal candidates rather than only newly processed modal results.
10. **Use Jekyll's static-file path convention** — manually constructed
    `Jekyll::StaticFile` objects currently get slashless `relative_path` values,
    while Reader-created entries normally use a leading slash. Dedupe by
    normalized slashless path, but construct new entries with Jekyll's
    Reader-compatible leading-slash directory (and the correct root-file form).
    Otherwise `StaticFile#url` lacks the leading slash expected by downstream
    plugins such as sitemap/feed generators. Linearly scanning
    `site.static_files` for every tag is also potentially quadratic on large
    sites; use a per-build `Set` of normalized paths for deduplication and keep
    it synchronized with `site.static_files`.
11. **Filesystem-scanned modal candidates are cache-dependent** —
    `ModalWrapper#generated_modal_results` scans the output directory for files
    with the same base name/hash. In a usage-driven design this makes rendered
    output depend on what happens to be in the local cache: fresh CI and a warm
    development checkout can emit different modal formats. It also complicates
    registration. Worse, the modal JavaScript derives other-format URLs by
    replacing only the extension of the fallback `href`; if the scanner picks
    different widths per format, the requested URL need not exist. Decision
    D3 (DECIDED): the scanner is removed — modal candidates are exactly
    `modal_results` plus the current tag's own results, and every final
    candidate is registered. Note the lifecycle constraint as well: modal CSS/JS
    injection runs per-page in a `:post_render` hook and transforms HTML only —
    it cannot rescue missing registrations. Modal image files must be
    registered during tag rendering; nothing later in the build adds them
    before cleanup and write.
12. **`direct_url` currently over-generates** — `process_variants` expands an
    unspecified format to every configured format before it knows the markup
    format. `direct_url` emits only `results.first`, so the remaining formats
    are created but unused. Pass markup context into variant selection or
    decide requested formats before processing: explicit format requests win;
    unspecified `direct_url` uses only the configured `fallback_format`
    (decision D4, DECIDED); HTML/srcset formats retain current multi-format
    behavior.
13. **Missing originals must not look like intentional deletion** —
    `find_original_images` returns an empty list both for an empty directory
    and a missing directory. Passing that list to
    `cleanup_deleted_originals` can erase every manifest entry and generated
    file. Verify `Dir.exist?` before cleanup and log/skip cleanup for a missing
    path. An existing empty directory can still mean intentional deletion.
14. **Inputs outside `originals` are currently unsafe** —
    `resolve_image_path` accepts site-root input paths, but
    `original_image_name` uses a plain `sub` against the originals prefix. For
    files outside that directory it leaves an absolute-ish path as the manifest
    key and output subdirectory input, producing odd nested output paths.
    Worse, `find_original_images` scans only the configured originals tree, so
    `cleanup_deleted_originals` can treat such a manifest entry as deleted on a
    later build and remove its generated files. Input resolution also lacks a
    hard `..`/symlink escape check. Policy decided (D5): accept them as
    read-only external inputs with correct site-relative manifest keys, never
    scanned, never subject to deleted-original cleanup — Jekyll's ordinary
    static-file collection already publishes them. Do not keep the current
    silently-accept-then-purge behavior.
15. **`cleanup_obsolete_defaults` no longer means “unused”** — in on-demand
    mode, the configured matrix is no longer generated wholesale. A configured
    size/format change does not prove that an existing variant is unused,
    especially when a tag explicitly requests the same width. Automatic
    obsolete-default deletion is disk maintenance, not deploy correctness, and
    it can make incremental/stale-cache behavior worse. Gate it to legacy
    pre-generation or move it to an explicit maintenance command. Keep
    deleted-original cleanup only with the missing-directory and input-scope
    guards above.
16. **Path overlap and symlink validation are prerequisites** — validate
    `originals`, `output`, and `cache_dir` as canonical paths inside
    `site.source`; reject the source root, parent escapes, and overlap in
    either direction. Output inside originals can make generated files be
    re-scanned as originals; originals inside output can make output cleanup
    delete inputs; cache inside output can make provider invalidation delete
    the manifest. Resolve symlinks before enforcing containment, because the
    current lexical `expand_path` checks do not prevent a symlinked output
    tree from escaping the site.
17. **Generator timing is an edge case** — `:pre_render` runs after Jekyll
    generators. Most generators only create pages, but a third-party generator
    that renders Liquid early can invoke ImgflowTag before
    `BuildTimeProcessor` initializes `site.imgflow_components`; the later
    pre-render initialization currently replaces those component instances.
    Splitting lightweight component setup from matrix generation, or making
    initialization idempotent, is safer than overwriting state mid-build.
18. **Provider cache identity is inconsistent** — manifest top-level provider
    tracking uses the first configured backend, while generated versions record
    the actual provider class, and `version_exists?` does not compare the
    per-version provider. This pre-existing inconsistency matters more when the
    source cache is retained and reused across environments. Either make cache
    reuse deliberately provider-agnostic or track the actual provider
    consistently; do not treat the current behavior as a reliable invalidation
    boundary.
19. **Boolean configuration must remain strict** — read `pregenerate` and
    `publish_originals` with `cfg.fetch(key, default)` and validate that the
    values are actual booleans. Do not use the current `cfg[key] || default`
    pattern, which discards explicit `false`. Blank YAML values and string
    values should produce a clear configuration error rather than being
    interpreted as either boolean.

##### Recommended implementation

Keep one build lifecycle. Do not build a second copy/staging subsystem and do
not use manifest `used_on` as the deploy allowlist. Strict publication comes
from the current build's static-file set. The recommended implementation order
is:

1. **Configuration and path validation** — add `pregenerate`, default `false`,
   and `publish_originals`, default `false`; require actual booleans. Add both
   keys to `JekyllImgFlow::Interface::EXTRA_CONFIG_KEYS` and regenerate
   `interface.yml` with `rake interface`. Validate `originals`, `output`, and
   `cache_dir` before use: inside source, not source root, non-overlapping,
   and symlink-safe. Centralize input-path resolution and reject traversal or
   implement an explicit outside-originals namespace.
2. **Optimized-output exclusion** — in `:after_init`, normalize the output
   directory to a source-relative directory pattern with a trailing slash and
   append it to `site.exclude` in place. Keep `site.config["exclude"]` pointing
   at the same array. Create the output and cache directories if they do not
   exist, because `jekyll-watch` ignores only excluded paths that exist when
   its listener starts. Apply the exclusion in both environments, including
   the optional pre-generation mode; do not rely on normal collection for
   matrix outputs. This keeps generated output out of the watcher and prevents
   arbitrary stale cache files from being published.
3. **Original publication filter** — when `publish_originals` is false, use a
   `:post_read` hook to remove files under the configured originals directory
   from `site.static_files`, using a canonical directory-boundary comparison.
   Do not add originals to Jekyll's exclusion list. When
   `publish_originals` is true, leave normal collection intact. Never remove a
   user's own explicit exclusions.
4. **Manifest maintenance every build** — run setup/maintenance independently
   of provider availability. Verify the originals directory exists before
   deleted-original cleanup. Do not automatically run obsolete-default cleanup
   in default on-demand mode. Preserve the current result shape and log when
   matrix generation is skipped.
5. **Legacy matrix opt-in as pure cache warming** — when
   `JEKYLL_ENV=development` and `pregenerate: true`, queue the current matrix
   into the source cache only. Per decision D8 (DECIDED), matrix outputs are
   never published unless a rendered tag references them, so no matrix
   registration is needed at all — the cache-skipped registration complexity
   (`queue_tasks_for` early return, explicit registration of expected outputs)
   disappears entirely. Tag-emitted files are registered through the single
   render-time path in every mode. Production always skips matrix generation.
6. **One static-file registrar** — implement a shared registrar independent of
   provider availability. It should accept only existing files inside
   `site.source` after realpath/expand-path validation, normalize slash forms,
   construct Reader-compatible static files, deduplicate with a per-build set,
   and handle root-level files correctly. Use it for new outputs, cache hits,
   original fallbacks, and final modal candidates.
7. **Markup-aware generation** — pass markup context into variant selection.
   Unspecified `direct_url` generates only the configured `fallback_format`
   file it emits (D4 ruling). Keep multi-format generation for picture/srcset
   markup because those formats are actually referenced. Treat modal variants
   as used only when modal output is enabled; modal candidates are exactly
   `modal_results` plus the current tag's results, with no filesystem scanning
   (D3 ruling).
8. **Incremental correctness shim** — in incremental mode, force all pages and
   documents to render before the render phase so tags execute and static-file
   registration is rebuilt on every build. This preserves correctness and strict
   filtering at the cost of much of incremental rendering's performance benefit.
   A later optimization can force only pages known to use ImgFlow or carry
   forward registrations, but simply adding image dependencies does not solve
   the registration wipe by itself.
9. **Cleanup policy** — keep the post-write manifest save. Do not automatically
   delete orphan source-cache files in either environment. Jekyll's cleaner owns
   destination cleanup. Retain source-cache files unless the original was truly
   deleted, an explicit invalidation/maintenance operation runs, or the user
   invokes a future cleanup command.

Illustrative configuration shape:

```ruby
DEFAULT_PREGENERATE = false
DEFAULT_PUBLISH_ORIGINALS = false

@pregenerate = cfg.fetch("pregenerate", DEFAULT_PREGENERATE)
@publish_originals = cfg.fetch("publish_originals", DEFAULT_PUBLISH_ORIGINALS)
unless [@pregenerate, @publish_originals].all? { |value| [true, false].include?(value) }
  raise ArgumentError, "imgflow.pregenerate and imgflow.publish_originals must be booleans"
end
```

Illustrative exclusion shape (`normalized_source_relative_path` is a proposed
helper, not an existing method):

```ruby
def add_directory_exclusion(site, path)
  relative = normalized_source_relative_path(path)
  pattern = "#{relative.chomp('/')}/"
  site.exclude << pattern unless site.exclude.include?(pattern)
  site.config["exclude"] = site.exclude
end

add_directory_exclusion(site, config.output)
add_directory_exclusion(site, config.cache_dir)
```

The helper must reject the source root, paths escaping `site.source`, unsafe
symlinks, and overlap with the other ImgFlow directories. It must mutate the
existing array rather than replace it with `uniq` or a copied array; otherwise
`site.exclude`, `site.config["exclude"]`, and the watcher options can diverge.

Illustrative originals filter:

```ruby
# :site, :post_read, when publish_originals is false
prefix = normalized_source_relative_path(config.originals).chomp("/") + "/"
site.static_files.reject! do |file|
  file.relative_path.delete_prefix("/").start_with?(prefix)
end
```

Use the same canonical normalization as the exclusion helper. This intentionally
runs after reading rather than preventing reading: static-file objects are
cheap, the files remain available as processing inputs, and `jekyll-watch`
continues to observe original-image edits.

Illustrative registration core:

```ruby
normalized = relative_path.delete_prefix("/")
dirname = File.dirname(normalized)
dir = dirname == "." ? "" : "/#{dirname}"
static_file = Jekyll::StaticFile.new(site, site.source, dir, File.basename(normalized))
site.static_files << static_file unless registered_paths.include?(normalized)
registered_paths << normalized
```

`registered_paths` must be per-build state. If it lives in
`site.imgflow_components`, ensure those components are reset or recreated for
every build; otherwise a warm watch build can believe files are registered even
though `site.static_files` was emptied by `reset`.

Illustrative incremental shim:

```ruby
if site.incremental?
  site.pages.each do |page|
    site.regenerator.force(site.in_source_dir(page.relative_path))
  end
  site.documents.each do |document|
    site.regenerator.force(document.path)
  end
end
```

Run this before rendering, after `site.pages` and `site.documents` have been
read. It is intentionally conservative. If the project chooses not to implement
this or another correct carry-forward mechanism, incremental mode must disable
strict filtering rather than silently deleting still-referenced images.

##### Cleanup and persistence policy

- **Retain unused source-cache files across builds.** In the default
  on-demand mode they are not copied to `_site` because the output directory is
  excluded; keeping them avoids destroying cache reuse. This only preserves
  files in a persistent build workspace—an ephemeral CI runner will need its
  own cache mechanism to reuse them across jobs.
- **Deleted-original cleanup is targeted maintenance.** It may remove variants
  when their source image is truly gone, but only after confirming the originals
  directory exists and only for inputs whose lifecycle is actually tracked.
- **Obsolete-default cleanup is not deploy correctness.** In usage-driven mode
  it should be legacy-pre-generation behavior or explicit maintenance, not an
  automatic per-build invalidation rule.
- **Do not prune on `used_on` automatically.** The current production orphan
  cleanup deletes specialized files from both source and destination and would
  defeat cache retention. If users need periodic disk cleanup, add a real,
  explicit maintenance task later; do not imply one already exists.
- **Destination cleanup is separate.** On a full build, Jekyll's cleaner removes
  obsolete files in `_site` before writing the current static-file set. It
  honors `keep_files`; preserved output paths can retain files, so they cannot
  promise strict used-only output.
- **Manifest usage is metadata, not the allowlist.** The deploy allowlist comes
  from current static-file registration. `used_on` can inform reporting,
  orphan maintenance, or a future incremental optimization, but it is not
  authoritative for current markup. It is not even reliable metadata in
  incremental mode: `reset_page_usage` is skipped there, so entries for removed
  tags accumulate without any pruning path.

##### Scope decisions and compatibility

- Recommended policy: exclude optimized output in every environment and filter
  the configured originals directory out of publishable static files by
  default. `publish_originals: true` is the explicit opt-in to copy all
  configured originals.
- These defaults change current behavior in development and production: Jekyll
  previously copied every original and the pre-render hook generated the full
  default matrix. Existing sites that use direct references to files in the
  configured originals directory must set `publish_originals: true` or migrate
  those references to ImgFlow tags. Call out both changes in the changelog and
  installation docs.
- `publish_originals` applies only to the configured `originals` directory.
  `ImgflowTag#resolve_image_path` currently accepts site-root paths, but that
  support is unsafe until input identity, cleanup scope, output subdirectories,
  and traversal validation are defined. Prefer a loud unsupported-path error in
  strict mode over silent mispublishing or later cache deletion.
- With `publish_originals: false`, physical originals remain available as
  processing inputs. Tag fallbacks are explicitly registered. Raw
  Markdown/HTML/CSS/JS references are not; document this limitation or add a
  separate scanner if they must remain supported.
- References to optimized files outside ImgFlow tags are also not registered.
  Consider a `deploy_filtering` opt-out only if backward compatibility for such
  direct references is required; avoid adding it without a concrete need.
- Both config keys must be surfaced consistently: add them to the interface
  generator source, regenerate `interface.yml`, document them in the
  installation config reference and README example, and add an Unreleased
  changelog entry.
- `sizes` and `formats` continue to define default-version classification,
  modal sizing, and output formats. With the default `pregenerate: false`, they
  no longer cause a build-wide matrix; a tag can still request those widths
  on demand. Unconfigured one-off widths remain on demand as they are today.

##### Downstream consumers and missed consequences (DeepWiki/codemap pass)

This pass used DeepWiki on both `gundestrup/jekyll-imgflow` and
`gundestrup/jekyll-imgflow-vscode` plus a consumer-by-consumer trace of the
local codebase. It found consequences outside the Jekyll lifecycle that the
earlier passes missed:

1. **P1 — HTTP providers need originals reachable over HTTP, and
   `publish_originals: false` removes that channel.** `HttpBase#encode_file_url`
   (`providers/base_provider.rb`) builds the input URL as
   `site.config["url"] + baseurl + /<relative original path>`; imgproxy, weserv,
   and flyimg then fetch the original over HTTP. In development this works today
   only because originals are copied into `_site` and `jekyll serve` serves
   `_site`. Once originals are filtered out, the fetch 404s, `process_operation`
   raises, and the tag-level rescue degrades the **entire tag** to an HTML error
   comment — there is no original fallback for provider errors. Consequences:

   - Development with Docker providers breaks unless originals are served some
     other way. The documented `docs/docker.md` workflow — `rake start_services`
     plus `jekyll serve` — depends on the current everything-is-published
     behavior.
   - Production builds with HTTP providers are already constrained today: the
     services fetch from the configured site URL, so a cold deploy build cannot
     process a brand-new original that does not exist on the live site yet.
     Option 5 does not create that constraint, but removing the `_site` copy
     channel makes the dev path as fragile as the production path.
   - The test lanes mask this: `rake test_http_providers` serves fixture
     originals from a dedicated WEBrick server, so the suite stays green even
     when real filtered sites would fail. The docker-compose imgproxy volume
     (`./assets/images` mounted as its local filesystem root) hints at a
     local-file input channel, but the plugin never emits `local://` URLs.

   Required decisions: validate or warn when `backend_priority` contains an
   HTTP provider while `publish_originals` is false; document that HTTP
   providers need either `publish_originals: true` during development or an
   independent origin for originals; consider emitting `local://` source URLs
   for imgproxy when local storage is configured. State the constraint in
   `docs/docker.md` and the changelog. The full solution analysis — including
   the warm-cache insight (HTTP is only needed on cache misses, since digest
   validation is disk-based), the three deploy scenarios, and the fail-fast
   requirement — is in decision D1 below.
2. **P1 — Filtering originals is visible through Jekyll's public template and
   plugin API, not just through URLs.** `site.static_files` is exposed to
   Liquid (`{% for file in site.static_files %}` gallery/index patterns), to
   generators, and to other plugins' hooks. Generators always run after
   `:post_read`, so any generator that indexes images (galleries, photo
   collections, asset manifests) sees the filtered list and silently loses
   originals. Other plugins with `:post_read` hooks see whichever ordering
   Jekyll's hook registration produces. This is a breaking change beyond the
   documented raw-URL limitation and must be called out as such; users who
   iterate `site.static_files` in templates need `publish_originals: true` or a
   migration. Note that filtering only affects the Liquid/plugin view — the
   files remain on disk for ImgFlow's own input resolution.
3. **P2 — `interface.yml` is a cross-repository parity input, not just gem
   metadata.** DeepWiki on `jekyll-imgflow-vscode` confirms its
   `test/parity.test.ts` reads each sibling gem's `interface.yml` and compares
   tag params and markup enums against the extension's completion provider.
   Regenerating `interface.yml` with the two new keys is therefore a published
   contract change: the extension's parity suite runs against it, and its
   config-key completion may need a sync PR. `spec/interface_spec.rb` also
   auto-detects keys read in `config.rb` and requires every key to appear in
   the docs, so CI fails immediately if the keys are added without
   documentation — that ordering constraint is intentional but must be planned
   into the implementation PR rather than discovered as a surprise failure.
4. **P2 — The documentation ripple is wider than the config reference.**
   `AGENTS.md` itself declares "Two processing flows: Build-Time (pre-generate
   defaults) and Runtime" as the architecture summary for every coding agent —
   leaving it unchanged means future agent work keeps implementing against the
   superseded model. Also affected: `docs/ARCHITECTURE.md` (Build-Time
   Processing Flow, the Build/Deploy diagram ending in "Deploy _site/ (all
   images pre-generated)", the TagScanner-driven deploy narrative),
   `docs/docker.md` (workflow above), `docs/installation.md` (config example
   and behavior description), `README.md`, `docs/providers.md` (benchmark
   narrative assumes bulk processing), and `docs/picture_tag_migration.md`.
   The release-process rule in `AGENTS.md` — documentation must describe the
   behavior actually being released — applies to all of these in the same PR.
5. **P2 — Benchmark and test-suite assumptions shift with the generation
   model.** `spec/performance_benchmark_spec.rb` derives cache-hit-rate
   expectations (100% on warm builds) that should still hold because tags
   re-render every full build, but the cold/warm hit metrics now measure the
   tag path only — there is no bulk-phase warming to attribute. More
   importantly, no existing test exercises an HTTP provider against a filtered
   originals tree, so the P1 provider failure mode needs its own integration
   coverage or a config-validation unit test.
6. **P3 — `shared_images_configs` inherits the new keys silently.** Config
   merges `shared_images_configs` as a base layer, so a site sharing config
   with jekyll_picture_tag that happens to define `pregenerate` or
   `publish_originals` there would activate ImgFlow behavior unintentionally.
   Document the keys as ImgFlow-specific and consider ignoring them in the
   shared layer.
7. **P3 — Transient provider failures interact with strict output.** A
   provider error degrades the tag to an HTML comment, so no URL is emitted and
   strict filtering consistently omits the file — but a previously deployed
   image is also cleaned from `_site`. The output is internally consistent,
   yet a flaky provider can shrink a deploy. Consider a future
   `fail_on_error`-style production option; out of scope for the first
   iteration but worth recording.

##### Test plan

1. **Configuration** — `pregenerate` defaults to false; explicit YAML true
   remains true and false remains false (regression for `cfg[key] || default`);
   reject non-boolean values. `publish_originals` defaults to false, accepts
   true as the opt-in to publish all configured originals, and also preserves
   explicit false.
2. **Path validation** — reject source-root, escaping, overlapping, and unsafe
   symlinked `originals`/`output`/`cache_dir` combinations. Verify output inside
   originals is not scanned as input and cache inside output cannot be deleted
   by output invalidation.
3. **Exclusion mechanics** — verify in-place exclusion updates `site.exclude`,
   `site.config["exclude"]`, and watcher ignores; trailing-slash directory
   patterns do not exclude sibling prefixes such as `originals2`; explicit user
   `include` collisions are detected or documented.
4. **Watch behavior** — with `publish_originals: false`, an edit to an original
   still triggers `jekyll serve --watch`; unused originals do not reach `_site`;
   generated output writes do not trigger repeated rebuilds.
5. **Build-time processor** — on every full build, run manifest maintenance
   even with no provider. Queue no matrix by default in either environment.
   Verify a missing originals directory does not purge the manifest/cache,
   while an existing empty directory performs intentional deleted-original
   cleanup. With development `pregenerate: true`, verify matrix outputs reach
   the source cache but unreferenced ones never reach `_site` (D8 ruling:
   cache warming only, uniform publication).
6. **Registration** — test reader-created slash-prefixed and manually-created
   slashless `relative_path` values, root-level files, duplicate references, a
   cached output with no provider, original fallback registration when
   `publish_originals: false`, paths outside the source root being ignored, and
   `StaticFile#url` keeping a leading slash for downstream plugins.
7. **Markup-aware generation** — `direct_url` without an explicit format
   generates only the configured `fallback_format` file it emits (D4 ruling).
   Picture/img/srcset output still generates and registers every emitted
   format. Explicit format requests take precedence.
8. **Modal output** — modal output is deterministic between a fresh cache and
   a warm cache. Every final modal URL is copied. Per the D3 ruling, the
   filesystem scanner is removed: prove scanner removal does not lose explicit
   modal variants, and that candidates are exactly `modal_results` plus the
   current tag's results.
9. **Real Jekyll builds** (`spec/realworld_build_spec.rb`, full/non-incremental,
   `pregenerate: false`, no `keep_files` covering either image path): in both
   development and production, pre-seed used and unused cached files; verify
   only referenced optimized files and original fallbacks reach `_site`,
   unreferenced originals are omitted when false, and unused source-cache files
   remain.
10. **Repeated builds** — build twice in both environments to verify cache hits
    are still registered; remove a tag and rebuild to verify the old destination
    file is removed while its source-cache file remains.
11. **Incremental correctness** — with `--incremental`, build twice without
    changing the image-using page. The second build must not delete the image.
    Edit only the original image and verify watch plus the forced-render shim
    regenerates the variant. Verify `regenerator.add_dependency` wiring:
    editing an original invalidates exactly the pages whose tags reference it
    (and no others), and dependency registration is a no-op in non-incremental
    builds. Document/measure the performance tradeoff.
12. **Original policy** — with `publish_originals: false`, verify unused
    originals are absent from `_site`, while tag-emitted original fallbacks are
    present. Verify files outside the originals tree are still published by
    Jekyll's ordinary static-file collection with no ImgFlow involvement.
    Verify the post-write broken-link scan warns when rendered HTML references
    an unpublished originals path, naming the reference. With `true`, verify
    the configured originals directory is collected normally. Document that
    direct references and images outside the configured originals path are
    not covered by ImgFlow's allowlist.
13. **Outside-originals policy** — per the D5 ruling, verify correct
    site-relative manifest keys/output paths for external inputs, no erroneous
    deleted-original cleanup for them, and that Jekyll's ordinary collection
    still publishes the input files themselves with no ImgFlow involvement.
14. **HTTP-provider originals channel** — with `publish_originals: false` and
    an HTTP provider configured, verify the chosen behavior per decision D1:
    the validation warning, and the production fail-fast when a cache miss
    requires an HTTP provider (a stale-cache deploy must fail loudly rather
    than silently ship broken images). Verify warm-cache deploys succeed
    without any HTTP fetch. Include tests that do not rely on the test lanes'
    dedicated fixture WEBrick server, since that harness masks the real
    filtered-site failure mode.
15. **Template/plugin visibility** — a template iterating `site.static_files`
    no longer sees filtered originals; document the breakage and test a
    generator running after `:post_read` to pin the visible behavior.
16. **Interface parity** — after adding the keys and regenerating
    `interface.yml`, `spec/interface_spec.rb` passes with documentation
    coverage; note the cross-repo sync need for `jekyll-imgflow-vscode`'s
    parity suite in the release checklist.

##### Open design decisions — three solution options each

These decisions shaped the implementation. Each lists three best-practice
solutions with tradeoffs and the analysis that led to the ruling. All are
now **[DECIDED]** — the owner's ruling is recorded at the top of each item
and is authoritative over the analysis text.

**Ratified design principle (owner, 2026-12-11):** shipping content that is
not used or referenced is wrong, full stop. Uploading unreferenced pictures
makes no sense from a user's perspective. This is accepted as a breaking
change and released as a **major version bump** — the break is intentional
and correct, not a regression to be softened. This principle decides D8 and
D9 below and guides the resolution of every remaining decision: when in
doubt, do not ship unreferenced content.

**D1. HTTP-provider input channel when originals are unpublished [DECIDED]** —
imgproxy/weserv/flyimg fetch originals over HTTP; `publish_originals: false`
removes the `_site` copy that currently serves them (see downstream-consequences
item 1). **Ruling: follow the recommendation** — implement A as the immediate
correctness guard (config validation warning, production fail-fast on cache
misses requiring an HTTP provider, cache-transport documentation), treat B
(build-time origin server) as the target implementation if cold-CI support
for HTTP providers becomes a real requirement, and C (`local://` imgproxy) as
a later optimization. HTTP providers are documented as a warm-cache
mechanism; CLI providers are the recommendation for cold-deploy pipelines.

Key insight from the design discussion: **HTTP is only needed when a provider
actually reprocesses an image — cache hits never invoke the provider at all.**
Cache validation is disk-based, not HTTP-based: `variant_cached?` compares the
manifest's stored SHA-256 against a fresh digest of the original *read from
disk*, and originals always remain on disk in the source tree even when
unpublished. This means the build/ship separation already provides a viable
HTTP-provider workflow: originals are available **to the build** (as disk
inputs for digest validation), variants are generated during development, and
only used outputs are **shipped** in `_site`. A deploy build with a fully warm
cache never fetches anything over HTTP.

How that plays out per deploy scenario:

1. **Local build + upload `_site`** (rsync-style): the warm cache is right
   there. Viable today — as long as the developer ran a dev build after the
   last image addition or edit.
2. **CI build with cache transport**: viable only if the cache reaches CI,
   and nothing currently documents or supports that. The gem's own
   `.gitignore` excludes both `assets/images/optimized/` and
   `.cache/imgflow/`; users will copy that pattern, so most CI builds are
   effectively cold. Documenting cache-transport options (commit the cache,
   CI cache restore keys, or local-build-and-upload) is a required part of
   whichever solution is chosen.
3. **Cold CI / cold deploy**: HTTP providers were never viable here — even
   before this design. `jekyll build` does not serve, and brand-new originals
   do not exist on any live site yet. Pre-existing constraint that this
   design forces into the open; CLI providers (sharp/libvips/imagemagick)
   read originals from disk and are immune to it.

The dangerous residual is the **stale-cache failure mode**: an original is
edited or added, no dev build runs afterward, the deploy build hits a digest
mismatch, reprocessing is attempted, the HTTP fetch fails, and the tag
degrades to an HTML comment — so the deploy *silently ships broken images*.
This makes a **fail-fast requirement** part of any accepted solution: when a
production build hits a cache miss that requires an HTTP provider, the build
should fail loudly (or at minimum end with an error listing every affected
image), because the pipeline has proven it cannot produce correct output.
Silent degradation in production is worse than a failed build.

- **A. Validate and document — the warm-cache discipline.** Detect HTTP
  providers in `backend_priority`; document that they are a warm-cache
  mechanism: dev builds generate, deploy builds reuse, and production cache
  misses fail fast. Document cache-transport options for CI. Pros: small,
  explicit, zero new moving parts; the failure mode becomes a loud build
  error instead of silently broken deploys. Cons: the cold-CI scenario stays
  impossible with HTTP providers; discipline depends on developers running
  dev builds before deploying.
- **B. Dedicated build-time origin server.** ImgFlow runs a small loopback
  file server (the test lanes already use this WEBrick pattern) serving only
  the originals directory, and `encode_file_url` uses that base URL for
  HTTP-provider inputs. This extends the build/ship separation to the input
  side: originals are reachable *to the build*, never shipped. Pros: removes
  the warm-cache requirement entirely; identical behavior in dev and CI;
  originals never published; independent of `jekyll serve` timing. Cons:
  port and lifecycle management, `host.docker.internal` reachability
  complexity for containerized providers, cleanup on crashes.
- **C. Provider-native local input channels.** Emit `local://` URLs for
  imgproxy when its local filesystem root is mounted (the compose volume
  already exists), research equivalents for weserv/flyimg, fall back to A/B
  where unsupported. Pros: no HTTP round trip for originals at all, most
  robust inside Docker. Cons: per-provider divergence, mount-path
  synchronization burden, not all providers support it.
- **Recommendation:** A as the immediate correctness guard — validation,
  fail-fast on production cache misses, and cache-transport documentation —
  because it makes the already-working warm-cache workflow safe without new
  infrastructure. B as the target implementation when cold-CI support for
  HTTP providers is needed. C as a later imgproxy optimization. In all cases:
  HTTP providers are documented as a warm-cache mechanism, and CLI providers
  remain the recommendation for cold-deploy pipelines.

**D2. Incremental-mode correctness strategy** — registrations are wiped on
every reset, but unchanged pages are not re-rendered in `--incremental`.

Re-evaluation with the Jekyll built-ins lens — two facts reshape this
decision:

1. **Reading is never incremental.** Jekyll re-collects `site.static_files`
   from the source tree on every build, incremental or not — which is exactly
   why ordinary static files survive `--incremental` with no special handling.
   The wipe problem exists *only* because ImgFlow's output directory is
   excluded from reading. Render-time registration is the price of exclusion;
   no new machinery can change that, only correct re-registration can.
2. **`regenerator.add_dependency` is the built-in invalidation mechanism**,
   and ImgFlow does not use it today. It is a no-op when incremental is
   disabled, so wiring it in costs nothing in full builds. Tags should
   register each input original as a dependency of the page being rendered;
   editing an original then invalidates exactly the dependent pages — the
   correct Jekyll-native trigger, replacing any custom dependency tracking.

- **A. Conservative force-render shim.** Force all pages/documents through
  `site.regenerator.force` each incremental build so tags re-render and
  re-register (already probe-verified). Pros: simple, provably correct, uses
  the regenerator exactly as designed. Cons: costs Liquid re-rendering — but
  note that is *all* it costs, since image processing stays cached. Because
  Liquid rendering is precisely what `--incremental` exists to save, sites
  where that cost matters can equivalently just not use `--incremental`; no
  scenario is made worse by the shim than by disabling incremental outright.
- **B. Carry-forward registration replay.** Persist per-page emitted files
  and re-register them for pages that will not re-render. Re-evaluated: this
  is custom machinery duplicating what the regenerator already is, blocked on
  usage tracking that is currently unreliable in incremental mode. Drop it —
  do not build it unless real-world shim performance complaints demand it.
- **C. Disable strict filtering in incremental mode.** Fall back to legacy
  collection with a warning. Re-evaluated: reintroduces the dev/prod
  divergence this design exists to eliminate, for a mode that is a dev
  convenience only. Not worth it given the shim's bounded cost.
- **Recommendation:** A plus `add_dependency` wiring — both are Jekyll's own
  mechanisms, no new machinery. Document that `--incremental` with ImgFlow
  re-renders content but never reprocesses unchanged images, so the practical
  cost is small for most sites. Do not build B or C.

**D3. Modal candidate determinism [DECIDED]** — filesystem scanning makes
modal output depend on cache warmth, and extension-substituted `<source>` URLs
can point at nonexistent files when widths differ across formats.
**Ruling: A — explicit candidates only.** The filesystem scanner is removed;
modal candidates are exactly `modal_results` plus the current tag's own
results. If richer modal content is ever requested later, it will be an
explicit user-declared `modal:` tag parameter — not smarter scanning.

- **A. Explicit candidates only.** Candidates = `modal_results` plus the
  current tag's own results; delete the scanner. Pros: fully deterministic,
  trivially correct registration, identical output fresh or warm. Cons:
  variants generated by other tags for the same image no longer join the
  modal; users lose some format/width switching options unless explicitly
  configured.
- **B. Manifest-driven candidate generation.** Derive same-image candidates
  from the manifest and generate any missing ones on demand during rendering.
  Pros: deterministic in both fresh and warm environments, richer candidates
  than A. Cons: extra generation work per modal tag (partially defeats
  on-demand savings), width-matching complexity, manifest correctness
  dependency.
- **C. Constrained deterministic scanning.** Keep scanning but restrict to
  same-width + same-hash variants, canonically sorted, validating that every
  emitted URL maps to a registered file. Pros: smallest behavioral change.
  Cons: fresh-CI vs warm-dev divergence remains fundamental — cold builds
  still emit fewer candidates; only partially deterministic.
- **Re-evaluated recommendation:** A, strengthened. No Jekyll built-in applies
  here — the modal is ImgFlow's own feature — so the simplest correct design
  wins: delete the scanner outright rather than constrain it. C preserves a
  fundamentally cache-dependent mechanism in exchange for backward-compatible
  richness; B adds generation machinery for marginal benefit. If users later
  ask for richer modals, the honest answer is an explicit `modal:` tag
  parameter listing desired widths/formats — user-declared, deterministic,
  and simple — not B or C.

**D4. `direct_url` format selection when no format is specified [DECIDED]** —
today it expands to all configured formats, generates them all, and emits one.
**Ruling: A — use the configured `fallback_format`.** Unspecified `direct_url`
generates and emits exactly the file a `<picture>` element would use as its
`<img>` src — one existing documented concept, no new rules. Users who want
modern-format direct URLs write `format:webp` (etc.) explicitly.

Re-evaluation found that **the gem already has exactly the config concept this
decision needs**: `fallback_format` is a core config default (used for the
`<img>` fallback in picture markup — the one format guaranteed to work in
every context). `direct_url` is the same kind of thing: a single URL consumed
by contexts without format negotiation (RSS, meta tags, CSS, `link:`).

- **A. Use the configured `fallback_format`.** `direct_url` without an
  explicit format generates and emits exactly the file a `<picture>` element
  would put in its `<img>` src. Pros: reuses an existing, documented,
  user-configurable concept — zero new concepts; guaranteed consistent with
  what non-negotiating browsers already receive; maximum compatibility for
  RSS/meta/CSS consumers. Cons: never uses modern formats, larger files —
  but that is precisely what `fallback_format` exists to trade off, and
  users who want avif/webp direct URLs can write `format:webp` explicitly.
- **B. First configured format.** Use `formats.first`. Re-evaluated: weaker
  than A — it couples behavior to config ordering users may not realize is
  meaningful, and can pick avif/webp, which is exactly wrong for the
  no-negotiation contexts `direct_url` serves.
- **C. Require explicit format.** Warn or error when `markup:direct_url`
  lacks `format:`. Pros: no hidden decisions. Cons: breaks existing content,
  noisy, and unnecessary when a sensible documented default already exists.
- **Re-evaluated recommendation:** A — it is the only option that reuses an
  existing built-in concept instead of inventing a new rule. Document
  `fallback_format` as controlling both the `<img>` fallback and unspecified
  `direct_url` output.

**D5. Inputs outside the configured originals directory [DECIDED]** —
build-time scanning covers only `originals`, so outside inputs get bad manifest
keys and can be treated as deleted. **Ruling: C — read-only external
lifecycle.** Outside inputs get correct site-relative manifest keys, are
never scanned, and are never subject to deleted-original cleanup; Jekyll's
ordinary static-file collection already publishes them, so no registration
machinery is needed. Their cached variants are reclaimed through the
disposable-cache answer in D6.

Re-evaluation with the Jekyll built-ins lens — one fact simplifies this
decision significantly: **files outside the originals directory are ordinary
Jekyll static files, so Jekyll already publishes them for free.** They are
not in the filtered/excluded originals tree, so they are collected and copied
to `_site` like any other asset — no registration, no fallback machinery, no
ImgFlow involvement in their publication at all. The only thing broken is
ImgFlow's internal bookkeeping (manifest keys, cleanup classification), not
their visibility.

- **A. Reject loudly.** Error or warn-and-skip when a tag references a path
  outside `originals`. Pros: single lifecycle, no hidden tracking gaps.
  Cons: breaking for sites that reference images elsewhere in the source
  tree today — and unnecessary, since the publication side already works.
- **B. Fully track them.** Normalize manifest keys site-relative and extend
  scanning, lifecycle, and cleanup to any source path. Re-evaluated: this is
  the most machinery of any option here — whole-tree scanning plus cleanup
  over arbitrary site files — to solve a problem the read-only lifecycle
  solves with almost nothing. Drop it.
- **C. Read-only external lifecycle.** Accept them as external inputs: keyed
  site-relative, never scanned, never subject to deleted-original cleanup;
  usage-tracked only. Re-evaluated: even cheaper than it first appeared,
  because publication is free from Jekyll — ImgFlow only needs correct
  manifest keys and a promise never to delete what it does not manage.
- **Re-evaluated recommendation:** C, strengthened — Jekyll already does the
  publication half. ImgFlow's only obligations: correct site-relative keys,
  no scanning, no deletion. The leftover imperfection (orphaned optimized
  variants of external inputs accumulate in cache) is handled by D6's
  disposable-cache answer. Offer A as a strictness opt-in later only if
  users ask for the guardrail.

**D6. Orphan cleanup and cache-retention automation** — the new model treats
the source cache as persistent, so automatic per-build deletion must be
re-scoped.

Re-evaluation with the simplicity lens — the key fact: **in a usage-driven
model the cache is purely disposable.** Deleting any or all of it is always
safe, because everything regenerates on demand from the originals. That makes
most cleanup machinery unnecessary: the nuclear option (`rm -rf` the cache
and output directories) is a complete, correct cleanup that no longer
destroys anything irreplaceable.

- **A. Manual rake task plus documented cache disposability.** A thin
  `rake imgflow:clean` wrapper that removes the cache/output directories,
  plus documentation that this is always safe and simply costs regeneration
  time. Nothing runs automatically. Pros: zero surprise deletion, almost no
  code, trivially correct. Cons: no fine-grained orphan removal — but
  fine-grained removal exists only to preserve cache warmth, which is a
  performance nicety, not a correctness need.
- **B. Automatic in development only.** Re-evaluated: automatic deletion
  driven by usage data that is provably unreliable in incremental mode —
  machinery built on a broken input. Drop it.
- **C. Time/size-bounded eviction.** Re-evaluated: eviction machinery (age
  tracking, size accounting, LRU ordering) to solve a disk-use problem users
  can solve with one documented command. Drop it unless real users report
  unbounded cache growth as an actual problem.
- **Re-evaluated recommendation:** A only, reframed — the feature is not
  "cleanup", it is "the cache is disposable by design". Keep the existing
  targeted `cleanup_deleted_originals` as manual maintenance behind the rake
  task for users who want it; retire all automatic per-build deletion.

**D7. User `include` colliding with output/cache exclusion** — an explicit
Jekyll `include` can override ImgFlow's exclusion and republish everything.

- **A. Warn and respect the include.** Detect overlap at `:after_init`, log a
  clear warning, proceed with the user's intent. Pros: user authority
  respected and visible. Cons: warning fatigue; misconfiguration persists
  silently for anyone who misses the log.
- **B. Fail fast.** Treat the collision as a configuration error with
  instructions. Pros: unambiguous, no partially-filtered deploys. Cons: harsh
  on upgrade; blocks users with legitimate overlapping includes.
- **C. Post-build verification scan.** After write, compare files under the
  output path in `_site` against the per-build registration set and warn or
  fail on leaks. Re-evaluated: real machinery (snapshotting registration
  state, walking `_site`, diffing) to catch a misconfiguration that a
  five-line array comparison catches at startup. Drop it as a distinct
  mechanism — but note the cheap output-validation scan in D9 overlaps this
  purpose if both are ever built.
- **Re-evaluated recommendation:** A only — detecting the collision is a
  trivial string comparison of `include`/`exclude` arrays at `:after_init`;
  warn once, respect user intent, document it. Do not build B or C.

**D8. Publication semantics of legacy `pregenerate: true` [DECIDED]** —
in dev pre-generation mode, should unused matrix outputs reach `_site`?
**Ruling: B — uniform filtering.** The ratified principle settles this
directly: publishing unused matrix outputs is shipping unreferenced content,
which is wrong regardless of mode. `pregenerate: true` therefore means
exactly one thing — warm the cache during development — and never affects
what reaches `_site`. As a consequence, the matrix-output and cache-skipped
registration requirements in the implementation notes above no longer apply:
nothing is registered except what rendered tags emit, in every mode.

- **A. Publish the whole matrix (faithful legacy).** Register every matrix
  output, replicating today's everything-in-`_site` development behavior.
  Pros: zero behavior change for opt-in users; generated variants inspectable
  in `_site` as before. Cons: publishes unused files — the exact thing option
  5 opposes — and reintroduces watcher/write-volume edge cases in dev.
- **B. Filter uniformly.** Even with `pregenerate: true`, only tag-referenced
  files are registered; the matrix is purely a warm cache. Pros: one code
  path, dev output identical to prod, maximum test leverage. Cons:
  pre-generation becomes invisible in `_site`; users browsing the built site
  for unused variants will not find them (they remain in the source cache).
- **C. Environment-split.** Publish the matrix in development only. Pros:
  matches the original dev-convenience motivation. Cons: dev/prod divergence
  and two behaviors to test — the thing this design otherwise eliminates.
- **Re-evaluated recommendation:** B, strengthened — the simplicity analysis
  flips the earlier tentative lean toward A. Publishing the matrix is the
  *expensive* option: it requires the extra registration machinery for unused
  and cache-skipped matrix outputs that several sections above warn about.
  Uniform filtering is zero additional code — the same single path for every
  environment and every mode. Under B, `pregenerate` means exactly one thing
  — "warm the cache during development" — and all variants remain inspectable
  on disk in the source cache for debugging. **Decided: B** — see the ruling
  above; the ratified no-unreferenced-content principle forecloses A.

**D9. Breaking-change rollout for the new defaults [DECIDED]** —
`publish_originals: false` + on-demand generation change published output for
existing sites. **Ruling: A — single-release breaking change with the
permanent broken-link scan, shipped as a major version bump.** The owner's
rationale: not shipping unused content is simply correct behavior, and a
major version is the honest semantic-versioning vehicle for an intentional
break — no deprecation phase needed, because the major bump itself is the
warning. Migration documentation still required: CHANGELOG entry, migration
guide, and the permanent scan that names every broken originals reference in
build output so users discover exactly what to fix.

Re-evaluation with the simplicity lens — the deprecation phase in B is
transitional machinery that is built, used for one release, and thrown away.
But one small piece of it is not transitional at all: **any reference to an
originals path in rendered output is a broken link in the new model, always,
for everyone** — not just during migration. That makes the scan a permanent
validation feature rather than migration cruft.

- **A. Single-release breaking change plus a permanent broken-link warning.**
  Flip defaults in one release with a prominent CHANGELOG entry and migration
  guide, and add a lightweight post-write scan of `_site` HTML for references
  to the originals path that warns: "this URL is not published — migrate to a
  tag or set publish_originals: true". Pros: clean cut; the scan is ~15 lines
  in the existing `:post_write` hook, permanently useful for catching broken
  links regardless of cause (typos, direct references, user error); no
  throwaway deprecation machinery. Cons: upgrade surprise for users who
  neither read the changelog nor watch build output.
- **B. Deprecation phase with migration warnings.** One release keeps legacy
  defaults with warnings, flips the next. Re-evaluated: the scan half is
  worth keeping (folded into A, permanently); the deprecation-phase half is
  complexity that delays the improvement and double-tests two behaviors.
  Drop the phase, keep the scan.
- **C. Opt-in forever.** Keep legacy defaults permanently. Unchanged verdict:
  the worst maintenance outcome — two behaviors supported indefinitely, the
  improvement never reaching existing users.
- **Re-evaluated recommendation:** A with the permanent scan. The scan serves
  the migration need (existing users see exactly which references break,
  named in the warning) without a deprecation phase, and then keeps serving
  as general broken-link validation forever. Avoid C. **Decided: A** — see the
  ruling above; shipped as a major version bump.

### Best-practice constraints

- Use `Jekyll.env` only for the optional development pre-generation override.
  Filtering applies regardless of environment; set `JEKYLL_ENV=production` for
  other production-specific Jekyll behavior, not to activate ImgFlow filtering.
- In every environment, keep originals unpublished by default through the
  post-read filter; `publish_originals: true` opts back into publishing all
  files from the configured directory. Do not watch-ignore originals merely to
  keep them out of `_site`.
- Every URL ImgFlow emits must resolve: include all `<picture>` sources, the
  fallback format, direct URLs, naked srcsets, and final modal URLs. Treat
  user-provided `link:` targets separately.
- Strict destination filtering requires correct render-time registration. If
  incremental mode is enabled, use the forced-render shim or another explicit
  carry-forward mechanism; do not configure `keep_files` to preserve either
  image directory as a substitute.
- Do not delete cached variants merely because they were unused in one deploy.
  Keep deleted-original cleanup targeted and make obsolete-configuration
  cleanup explicit or legacy-only.

### Implementation acceptance criteria

- Both development and production default to on-demand generation: no bulk
  matrix runs, and only rendered ImgFlow references trigger image generation.
- Development with `pregenerate: true` may explicitly opt into matrix cache
  warming; production always stays on-demand. Unreferenced matrix outputs
  never reach `_site` in any mode — publication is uniform (D8 ruling).
- Both environments exclude the optimized output by default and write all
  current ImgFlow-managed optimized references (cached and new, including
  picture sources, fallback format, direct URLs, and final modal candidates)
  to `_site`.
- With `publish_originals: false`, unreferenced files under the configured
  originals directory are not copied in either environment, but ImgFlow-emitted
  original fallbacks remain available and original edits still trigger watch
  rebuilds. With `true`, all files under that directory are published in either
  environment.
- With the default `pregenerate: false`, neither environment copies unused files
  from the optimized source cache or deletes those files merely because they
  were unused in that build.
- The static-file registrar deduplicates both slash-prefixed Reader entries and
  slashless manually added entries, constructs Reader-compatible URLs, does not
  depend on provider availability, and avoids quadratic duplicate checks.
- With the default on-demand mode, removing an ImgFlow reference and running a
  clean build removes its old destination output unless `keep_files` preserves
  it; the cached source file remains.
- Incremental builds do not delete still-referenced images. Either the
  forced-render shim is implemented or strict filtering is explicitly disabled
  in incremental mode with a warning.
- Modal output and `direct_url` generation are deterministic and limited to
  files actually referenced by their markup.
- The default in both environments is used-only for ImgFlow-managed originals.
  The `publish_originals: true` opt-in publishes the whole configured originals
  directory; paths outside it and direct references remain outside the
  allowlist unless separately supported.

### Verification evidence from the latest review pass

Disposable Jekyll 4.4.1 / jekyll-watch 2.2.1 probes confirmed:

- An explicitly registered `Jekyll::StaticFile` from an excluded directory is
  written normally.
- Mutating the original exclusion array propagates to `site.exclude` and watch
  ignores; replacing it can disconnect those consumers.
- A trailing-slash directory exclusion avoids swallowing sibling prefixes such
  as `originals2`; the slashless form does swallow them.
- An explicit Jekyll `include` can collect a file despite a matching exclusion.
- Post-read filtering removes originals from `_site` without making
  `jekyll-watch` ignore the originals directory.
- `jekyll-watch` does not ignore an excluded output directory when that
  directory is absent at listener startup; creating it first makes the ignore
  appear.
- In incremental mode, an unchanged page is not re-rendered after an image-only
  change, and a render-registered excluded image is deleted by the second
  unchanged build unless regeneration is forced.
- Forcing all pages/documents through `site.regenerator.force` before rendering
  makes the unchanged incremental build render again and preserves the image.

The source inspection also confirmed that render-time variants use
`resolve_source_output_path`, not the destination-oriented unused production
method `resolve_output_path`; that `jekyll-watch` calls `site.process` on the
same `Site` instance for every rebuild, so `:after_init` never re-runs during
a watch session while `:after_reset` fires on every build; and that
`ModalAssets.inject` runs in a per-page/per-document `:post_render` hook as an
HTML-only transformation. No production code was changed for this review.
