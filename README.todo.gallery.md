# README TODO — Gallery Feature

## Folder gallery (`JekyllImgFlow::Gallery`) — OPEN

A small, built-in-first photo gallery for ImgFlow. The user drops photos into a
folder tree; the plugin turns the tree into browsable pages — folder pages with
thumbnails, photo pages with a larger view, image information, downloads and a
full-size modal — plus optional search, GPS links, location tags, date pages, places pages and a map.

Design rules (owner, 2026-12-17): **KISS, use what Jekyll already provides,
reuse the ImgFlow engine and its cleanup, follow best practice — and follow the
patterns already proven in the sibling plugins `jekyll-documents` and
`jekyll-client-search` instead of inventing new mechanisms.** Optional
features stay optional: nothing beyond the core gallery may add a hard
dependency or a third-party request.

Status: **nothing is implemented yet.** First drafted before v1.0.0
(Piwigo-style scope, shared `originals` folder); rewritten on 2026-12-17 against
the v1.0.0 code base and the owner's specification. Labels: **DECIDED** = owner
ruling; **PROPOSED** = analysis awaiting a ruling; **VERIFY** = must be
confirmed with a disposable probe or a test before relying on it (the repo's
convention — see `README.todo.md`). The implementation plan with tests is the
last major section.

## Contents

- Implementation status
- Specification (DECIDED)
- Why this fits Jekyll's built-ins — and the sibling-plugin precedent
- Folder naming and publication
- Reusing the engine and its cleanup
- Image variants, sizes and quality
- Generator and data contract
- Templates and layouts
- Image URLs: the `gallery_image` filter
- Modal and navigation
- Folder sidecar `_index.md`
- Metadata, `exiftool` (optional) and the metadata cache
- Search: integration with `jekyll-client-search`
- GPS: map links
- Location tags (country / region / city)
- Date pages (year / month)
- Map page (optional, jekyll-leaflet)
- Configuration
- Plugin file layout
- Known gaps, cost, security
- Implementation plan (work packages, test strategy, definition of done)
- Plan review (2026-12-17)
- Documentation and release checklist
- Open questions

## Implementation status

**Core gallery implemented on branch `gallery` (2026-12-17); user docs in
`docs/usage/gallery.md`.** Done: settings, tree/slugs/sidecar/sizing, generator
(collection documents + virtual folder pages), gem layouts registered in memory,
`gallery_image` filter, modal prev/next, search auto-wiring (`icon_url`),
directory validation/exclusion/original filtering, `rake imgflow:clean`, specs
(unit + real builds), interface and changelog.

**Where the implementation differs from the design below (the code wins):**

- **Config reuse instead of a second engine.** There is no scoped second
  component set and no second manifest. `imgflow.gallery` holds only the
  gallery-specific settings; `Config#scoped` returns a copy with the gallery's
  originals/output/sizes/format/quality, and providers, cache directory and the
  single manifest are shared. Gallery originals use their **site-relative path**
  as manifest key (`assets/images/originals_gallery/…`), which the existing
  "external input" logic already treats as cleanup-safe and which cannot collide
  with website originals. `Gallery::OperationProcessor` (a small subclass) only
  changes the output sub-folder and builds the square thumbnail from the
  existing crop and resize operations. This makes the "Reusing the engine and
  its cleanup" section and its seam table largely obsolete.
- **Layouts** are registered in memory (`GemLayout`) as decided in the plan
  review; the install task was not needed and was not built.
- **`previous_photo` / `next_photo`** replace `prev` / `next`: on collection
  documents `page.next` and `page.previous` are Jekyll methods and shadow front
  matter keys (found by a real build).
- **Thumbnails** are produced by chaining the `crop` (ratio 1:1) and `resize`
  operations, which is provider independent (probe 1 resolved).
- Config keys are `format` (a single output format) instead of `formats`, and
  there is no `search` block: the `icon_url` wiring is automatic when
  `client_search.collections` lists the gallery collection.
- `site.data["imgflow_gallery"]` is not exposed yet.

**Added since:** a basic version of WP5 — opt-in `exif` (camera, lens, focal length,
aperture, shutter, ISO, date) read with the `exiftool` CLI in one process, no GPS, shown
on photo pages — plus the download column and the film roll on photo pages (`roll: 5`
frames visible on each side, the current one in an orange frame) and a default style
modelled on Piwigo's Modus theme. Still
missing from WP5: the persistent metadata cache (every build re-reads the tags) and the
`tags`/search enrichment.

**Not implemented yet (unchanged plan below):** the metadata cache, GPS links (WP7), location tags (WP10), date pages (WP8),
places pages (WP11), the map (WP9), the search `tags`/`content` enrichment from
metadata, the `rake imgflow:install_gallery_templates` eject task, and the
remaining probes (Jekyll 4.0 for `GemLayout`, provider orientation and metadata
stripping, `--incremental` behavior of the generated documents under
`jekyll serve`).

## Specification (owner, DECIDED)

### Source and output folders

Gallery photos live in their own folder, separate from website photos
(`imgflow.originals`), and their generated files go to their own output folder:

- originals: `assets/images/originals_gallery/` (default; configurable)
- output: `assets/images/optimized_gallery/` (default; configurable)

One folder level = one gallery folder; nesting is unlimited. Website photos and
gallery photos never mix and never share defaults.

### Generated sizes

Three variants per photo, **AVIF only by default**. The three *roles* are fixed
(`thumb`, `view`, `big` — the templates refer to them by name); the **pixel
values and the quality are configurable by the user**:

| Variant | Default size | Used for |
| --- | --- | --- |
| `thumb` | 120 × 120 | folder pages (tiles), photo-page download |
| `view` | 512 × 512 | the photo page ("photograph view") |
| `big` | 2000 × 2000 | the modal opened from the photo page, photo-page download |

### Two templates

1. **Folder** — the gallery root and every sub-folder use the same template:
   - sub-folders first: each shows the folder name, the first image as its
     thumbnail, and the number of images in the folder **including all
     sub-folders**;
   - then the photos directly in this folder, as thumbnails with the file name
     beneath;
   - an optional intro (see "Folder sidecar");
   - a breadcrumb generated from the folder names.
2. **Photo** ("photograph view") — one page per photo:
   - the `view` image; clicking it opens the `big` image in the modal;
   - image information (EXIF) when available and enabled;
   - download links for thumbnail, image (`view`) and big;
   - previous / next photo **in the same folder** — on the page and in the
     modal;
   - the same breadcrumb.

### Folder sidecar

A user may place a Markdown file in any folder to supply an intro and/or choose
a special cover image. Without it, defaults apply (first image as cover, folder
name as title, no intro).

### URL

The gallery is served under a configurable base URL, default `/gallery`.

### Optional features (owner, DECIDED)

- **Search:** works with the owner's own **jekyll-client-search** plugin
  (`../jekyll-client-search`): gallery photos are indexed as a collection, the
  way `jekyll-documents` documents already are. ImgFlow ships no search index
  and no search JavaScript of its own.
- **Image information:** read with the `exiftool` gem, which is **optional**
  (lazy-loaded; features that need it are skipped with one warning when it is
  missing). A config switch turns image information off entirely.
- **Metadata dump:** extracted data is written to a JSON file (internal cache,
  and the published search index) so exiftool does not run on every build.
- **GPS:** off by default; opt-in links to **both OpenStreetMap and Google
  Maps** are offered.
- **Location tags:** optional; a country (optionally region and city) derived from
  the photo's GPS, or taken from place tags the photographer already wrote, used
  as search tags and shown as text on the photo page. Offline only, separate
  opt-in, default off. Optional **places pages** group photos by place.
- **Date pages:** later, from EXIF — clicking a year (or month) shows a gallery
  of all photos taken then.
- **Map page:** optional, via **jekyll-leaflet**, showing the geotagged photos
  on a map.

## Why this fits Jekyll's built-ins — and the sibling-plugin precedent

Liquid, layouts and Markdown can *render* all of this. They cannot *create pages
from a directory tree* — Liquid has no filesystem access, and since 1.0
originals are filtered out of `site.static_files` after the read phase anyway.
Jekyll's sanctioned answer is a **generator plugin** (the same mechanism
`jekyll-paginate`, `jekyll-feed` and `jekyll-sitemap` use). ImgFlow is already a
plugin, so this adds no new kind of dependency.

Two sibling plugins by the same author already solve the same shape of problem
(read from `../jekyll-documents` and `../jekyll-client-search`). The gallery
follows them:

- **jekyll-documents** — a `Jekyll::Generator` (priority `:normal`) scans
  `assets/documents/**`, creates `Jekyll::Document` objects in an output
  collection (`documents`: `site.collections[label]` plus
  `site.config["collections"][label] = { "output" => true }`) and bakes their
  front matter (layout, title, date, categories, permalink, icon, searchable
  `content`). A `LayoutRegistrar` (`:site, :after_init`) copies the gem's
  `_layouts/` and `_includes/` into the site source when they are absent, so user
  overrides always win. When `client_search` lists the collection, it injects the
  needed `passthrough_fields` automatically (`configure_client_search`).
- **jekyll-client-search** — a `:low`-priority generator that indexes the
  configured collections (and, optionally, titled pages) into one JSON index
  (`id`, `title`, `url`, `excerpt`, `content`, `categories`, `tags`, `date`,
  `date_timestamp`, `source`, plus passthrough fields) and ships the MiniSearch /
  ElasticLunr / semantic browser runtimes and the `{% search_form %}` /
  `{% search_dropdown %}` tags. Because it runs after normal-priority generators,
  everything ImgFlow's generator creates is visible to it.

So: **photos become documents in a `gallery` collection; folders, date pages and
the map are virtual pages; templates are layouts shipped with the gem; search is a
*consumer* of the gallery's documents** — nothing new to invent, and the same
conventions the owner already maintains.

| Need | Mechanism | New code |
| --- | --- | --- |
| Photo pages | `Jekyll::Document` in an output collection (jekyll-documents pattern) | `Gallery::PhotoDocument` |
| Folder, date, map pages | `Jekyll::PageWithoutAFile` | `Gallery::Generator` |
| HTML | layouts + includes shipped in the gem and registered **in memory** (no files copied into the user's source; verified 2026-12-17) | `_layouts/*.html`, `_includes/*.html`, `Gallery::GemLayout` |
| Folder intro / cover | Markdown file + front matter; Jekyll's Markdown converter | `Gallery::Sidecar` |
| Breadcrumb, prev/next, counts, covers, dates | Computed at generate time (knowable before rendering), baked into page/document data | `Gallery::Tree` / generator |
| Image URLs inside templates | Liquid **filter** | `gallery_image` filter |
| Resizing, caching, registration, cleanup | **existing ImgFlow engine** | scoped-config seam |
| Modal | existing `ModalAssets` | ~10 lines of JS for navigation |
| Search | **jekyll-client-search** indexes the `gallery` collection | `Gallery::SearchIntegration` (auto-injects passthrough fields) |
| Map rendering | GeoJSON page + optional jekyll-leaflet tags | map layout |

Because the generator runs on every build (including `jekyll serve` rebuilds),
adding a photo or folder makes its page, thumbnail, counts, navigation and search
entry appear with no authored file per photo.

A pure-Liquid/no-plugin variant was considered and rejected: no way to enumerate
folders or create per-photo pages, no thumbnail generation, and the
`site.static_files` loop no longer sees originals.

## Folder naming and publication — PROPOSED

`assets/images/originals_gallery/` and `assets/images/optimized_gallery/` sit
next to the existing `originals/` and `optimized/` folders. Verified against the
current code:

- **No overlap false positives.** `validate_disjoint_directories` compares with a
  trailing slash (`a.start_with?("#{b}/")`), so `originals_gallery` is not
  treated as nested in `originals`. Exclusion patterns also use a trailing
  slash, so excluding `optimized_gallery/` does not swallow `optimized/`.
- **Gallery originals must be unpublished like website originals.** They sit
  under `assets/`, which Jekyll reads, so the post-read filter
  (`HooksSetup.filter_originals_from_static_files`) must cover the gallery
  originals prefix too — never Jekyll `exclude` (jekyll-watch would stop
  rebuilding on photo edits). There is no `publish_originals` for the gallery:
  gallery originals are never published; only the registered variants are.
- **Do not name the folder `gallery/` at the site root.** It would collide with
  the `/gallery/` page URL.
- **Sidecar names must start with `_`.** Jekyll's reader skips files and
  directories starting with `_`. A plain `index.md` with front matter inside
  `assets/images/originals_gallery/` would be rendered as a stray page.
  Recommended name: **`_index.md`**.
- **Reserved URL segments.** Generated pages and files use fixed segments under
  the gallery URL: `dates/`, `places/`, `map/`, `map.geojson` (names configurable). A photo or folder whose slug equals a reserved name is a
  build error naming both paths.
- Alternative considered: an underscore root such as `_gallery/` (never read by
  Jekyll, so no filter needed). **VERIFY** that jekyll-watch still rebuilds on
  edits inside an underscore directory if that route is taken.
- Directory validation (`validate_image_directories`) must include the gallery
  originals and output: dedicated subdirectories inside the source, no `..`,
  symlink-contained, disjoint from `originals`, `output`, `cache_dir`.
  Out-of-tree photo libraries are **not** supported (containment checks and the
  registrar only accept files inside `site.source`).

## Reusing the engine and its cleanup — second root, same engine

The engine reads its roots from `Config` (`originals`, `output`, sizes, formats).
The gallery is therefore **a second instance of the same engine with a scoped
`Config`**, not a parallel pipeline:

- `Config.new(site, scope: :gallery)` — reads `imgflow.gallery` as an overlay on
  top of `imgflow`. It overrides `originals`, `output`, `sizes`, `formats`,
  `quality`; it inherits `backend_priority`, provider URLs, `cache_dir`. It
  **forces** `pregenerate: false`, `publish_originals: false`,
  `image_modal: false`: gallery variants have per-photo dimensions, so a matrix
  would warm files nobody uses, gallery originals are never published, and the
  gallery builds its own modal markup.
- A **separate manifest** for the gallery
  (`<cache_dir>/imgflow-gallery-manifest.json`). Reason: deleted-original
  cleanup (`ManifestManager#cleanup_deleted_originals`) compares manifest keys
  to the originals-relative file list of *one* root, and skips entries it
  classifies as external. A shared manifest would either delete gallery entries
  (keys not found under `originals`) or never clean them. With a manifest per
  root, gallery photos are plain originals of their own root and the existing
  cleanup — including its missing-directory guard — works unchanged.
  Rejected alternative: a key prefix inside the single manifest (requires
  special-casing cleanup and provider-change handling).
- Gallery components live under `site.imgflow_components[:gallery]` with the same
  keys as the main set (`config`, `manifest`, `path_resolver`,
  `filename_generator`, `operation_processor`, …); the provider/registry is
  shared.

### Seam: the places that hard-code one root

`Config.new(site)` is called in six places; all need to be scope-aware or loop
over both roots. Existing constructor signatures stay valid (keyword arguments
with defaults), so current callers and specs keep working:

| Where | Change |
| --- | --- |
| `ManifestManager#initialize` (builds its own `Config`; fixed manifest filename) | accept a config and a manifest name |
| `BuildTimeProcessor` (`build_components`, `adopt_components`, `prepare_manifest`, `find_original_images`) | run once per root; gallery run does manifest maintenance only (no matrix) |
| `ImgflowTag#get_imgflow_components` | stays for the main root; gallery components built by the gallery setup |
| `HooksSetup.validate_image_directories`, `exclude_generated_directories`, `warn_on_include_collision` (`:after_init`) | loop over both configs |
| `HooksSetup.filter_originals_from_static_files` (`:post_read`) | also filter the gallery originals prefix |
| `HooksSetup.warn_on_unpublished_original_references`, post-write manifest save, `reset_per_build_state` | cover both roots / both manifests |
| `Tasks.clean_cache` / `cleanable_directories` (`rake imgflow:clean`) | also remove the gallery output directory (cache dir is shared) |

Cleanup behavior after the seam: deleting a photo from `originals_gallery`
removes its variants from `optimized_gallery` and its manifest entry (existing
logic); everything else stays disposable cache (`rake imgflow:clean`).

## Image variants, sizes and quality

### Configurable sizes and quality — DECIDED

```yaml
gallery:
  sizes: { thumb: 120, view: 512, big: 2000 }   # user-defined pixel values
  quality: 85                                    # one number …
  # quality: { thumb: 60, view: 70, big: 75 }    # … or per size
  formats: [avif]
```

Validation (build error with a clear message): all three roles present,
positive integers, `thumb <= view <= big`; quality integers 1–100.

Changing sizes or quality changes generated file names (width and quality feed
the name hash). Old variants stay on disk until `rake imgflow:clean`, because
automatic orphan cleanup was retired in 1.0 — document this in the gallery docs.

### Geometry — PROPOSED

- **`view` and `big` are fit-within, not stretched squares.** The resize path
  treats an explicit width *and* height as-is (it can change the aspect ratio —
  `ResizeTag#calculate_missing_dimension`). So "512 × 512" means: scale the
  photo to fit inside a 512 × 512 box. The generator computes the target
  **width** from the original's dimensions (landscape: width = size; portrait:
  width = round(size × w / h)), caps it at the original size (**never
  upscale**), and passes width only.
- **`thumb` is a square.** Two options; decide after a probe (**VERIFY**):
  - *A (preferred):* server-side square crop — ratio `1:1` plus width. The
    parser emits crop and resize as two operations (`add_crop_resize_operations`)
    but the render path processes only `operations.first`
    (`ImgflowTag#process_image_variants`), so it must be confirmed that
    `ratio:1:1 width:120` actually yields a 120 × 120 file through the render
    path. If not, that is a bug to fix (with a test) — it also affects
    `{% imgflow %}`.
  - *B (fallback):* resize so the short side equals the thumb size and let CSS
    `object-fit: cover` make the square tile. No new engine behavior.
- **Filename identity for tiny originals.** The output name is
  `<base>-<width>-<hash>.<fmt>` where the hash covers basename, crop, keep and
  quality. After capping at the original size, a small original can make
  `thumb` and `view` the same width; they must not collide when one is cropped.
- **Orientation.** `FastImage.size` reports stored dimensions. For EXIF
  orientations 5–8 swap width/height before computing targets
  (`FastImage#orientation` — **VERIFY** availability). Depends on provider
  orientation normalization (known gap).
- **High-DPI thumbnails.** A small thumb is soft on 2× screens; since sizes are
  configurable, a user can set a larger thumb. No separate 2× variant in v1.
- **Formats.** Default `formats: [avif]` → a single `<img>` per image, no
  `<picture>`. Add `jpg` via config if downloads should be universally openable
  (AVIF is not supported by every editor).

## Generator and data contract — PROPOSED

`Gallery::Tree` scans the gallery originals root with `Dir.glob` (never
`site.static_files`) and builds an in-memory model. `Gallery::Generator`
(`Jekyll::Generator`, priority `:normal` — jekyll-client-search runs at `:low`
and therefore sees its output) turns the model into documents and pages. All
derived values are computed at generate time — only the image *files* are
produced at render time.

### Photos are collection documents

Pattern taken from jekyll-documents (`ensure_collection`,
`Jekyll::Document.new(stub, site:, collection:)`, baked data):

- Collection label `gallery` (config `gallery.collection`), created with
  `output: true` when absent. **Order matters (verified 2026-12-17):**
  `Jekyll::Collection#initialize` captures its metadata immediately, so
  `site.config["collections"][label] = { "output" => true }` must be set
  **before** `Collection.new`; in the reverse order the documents exist but no
  page is written, with no warning. (`jekyll-documents`' `ensure_collection` uses
  the reverse order — worth checking there whether it only works because the user
  also declares the collection in `_config.yml`.) If the site already defines a collection with that
  label, the build fails with a message naming the setting to change (a site's own
  `gallery` collection is common).
- Virtual source stub `_gallery/<path>.md`, never read from disk.
- `doc.content` is the sanitized **searchable text** (see Search); the layout
  ignores it, so it is never rendered into the page.
- **Stable `date`.** `Jekyll::Document#date` silently falls back to `site.time`
  (build time; confirmed in the probe: the page showed today's date). Set it explicitly: date taken when known, otherwise the file's
  mtime (used for the index and ordering only — date *pages* use date taken only).
- **Never evaluated as Liquid.** File names, sidecar text and metadata are
  untrusted: `render_with_liquid: false` in the data, and Liquid/Markdown markers
  are stripped from `content` and `excerpt` text. **VERIFY** with a hostile-name
  probe that nothing in `content`/`excerpt` is rendered as Liquid.
- Generated documents appear in `site.gallery` / `site.collections["gallery"]`
  and `site.documents`, **not** in `site.pages`, so menus looping over
  `site.pages` are unaffected. Every generated page/document carries
  `gallery: true` and `sitemap: false` by default (`gallery.sitemap: true` opts
  in).
- Incremental builds: documents have a `path`, and the existing
  `force_rerender_when_incremental` and `register_image_dependency` already handle
  collection documents (`page["collection"]` branch). **VERIFY** with a probe.

### Folders, date pages and the map are virtual pages

`Jekyll::PageWithoutAFile` objects with a layout, a title and baked data
(`gallery_kind: folder | date | map`).

### Rules

- **Order:** natural, case-insensitive sort by file/folder name (so `IMG_2`
  precedes `IMG_10`). A `date_taken` sort becomes possible once metadata exists
  (default stays name).
- **Folder cover:** `cover:` from the sidecar if set; otherwise the first image
  of the folder; if the folder has no direct images, the first image found in
  its sub-folders.
- **Count:** recursive (the folder and all sub-folders).
- **Slugs:** same rules as jekyll-documents so URLs are consistent across the
  author's plugins — Danish letters mapped (æ→ae, ø→oe, å→aa), punctuation
  dropped, spaces to `-`, lowercase. Photo pages use the file name without
  extension; if two photos in one folder slug-collide (`a.jpg`, `a.png`), include
  the extension in both. A photo/folder collision, a reserved-name collision or
  any duplicate final URL is a build error naming both paths (as
  `detect_permalink_collisions` does in jekyll-documents).
- **Input formats:** only extensions in the configured `input_formats`; HEIC is
  a later item (known gaps).
- **Exposed data:** photos are available as `site.gallery`; the folder tree is
  also exposed as `site.data["imgflow_gallery"]` (read-only) so site authors can
  build their own pages (e.g. "latest photos" on the home page).

Folder page data:

```yaml
layout: imgflow_gallery_folder
gallery_kind: folder
gallery: true
sitemap: false
title: "Kyoto"                 # sidecar title or folder name
breadcrumbs: [{ title: "Gallery", url: "/gallery/" }, { title: "Japan", url: "/gallery/japan/" }]
intro_html: "<p>…</p>"         # rendered sidecar body, or empty
folders:                       # sub-folders first
  - { title: "Temples", url: "/gallery/japan/kyoto/temples/", count: 42,
      cover: { path: "japan/kyoto/temples/IMG_0012.jpg", variants: {…} } }
photos:                        # then photos in this folder
  - { name: "IMG_0690.JPG", url: "/gallery/japan/kyoto/img_0690/",
      path: "japan/kyoto/IMG_0690.JPG", variants: {…} }
```

Photo document data (front matter baked by `Gallery::PhotoDocument`):

```yaml
layout: imgflow_gallery_photo
gallery_kind: photo
gallery: true
sitemap: false
render_with_liquid: false
title: "IMG_0690"                       # file name without extension
date: 2024-06-14 09:12:00 +0200         # date taken, else file mtime
permalink: /gallery/japan/kyoto/img_0690/
categories: [Japan, Kyoto]              # folder names (search, related)
tags: [kyoto, temple, "Canon EOS R5", "RF24-70mm F2.8", "2024"]   # keywords + camera + lens + year; only with info enabled (DECIDED)
excerpt: "Japan / Kyoto · 14 June 2024 · Canon EOS R5"
icon_url: /assets/images/optimized_gallery/japan/kyoto/IMG_0690-120-ab12cd34e.avif
breadcrumbs: […]
photo:
  name: "IMG_0690.JPG"
  path: "japan/kyoto/IMG_0690.JPG"     # relative to the gallery originals root
  variants:                            # computed once, single source of truth
    thumb: { width: 120, height: 120 }
    view:  { width: 512, height: 341 }
    big:   { width: 2000, height: 1333 }
  info: { camera: "…", lens: "…", exposure: "…" }   # whitelisted strings; empty if disabled/none
  date: { iso: "2024-06-14", year: 2024, month: 6, year_url: "…", month_url: "…" }  # if known
  gps: { lat: 48.858, lon: 2.294, links: [{ name: "OpenStreetMap", url: "…" }] }   # opt-in only
prev: { url: "/gallery/japan/kyoto/img_0689/", path: "…" }   # same folder only
next: { url: "…", path: "…" }
```

`variants` carries the exact sizes the filter must request, so the generator and
the filter never disagree about dimensions, and templates can emit `width` /
`height` attributes (no layout shift). `info`, `date` and `gps` are present only
when the feature is enabled, exiftool is available and the photo has the data.

`icon_url` (the thumbnail, used by search results) is computed at generate time
with `FilenameGenerator#generate_filename` and the *same* parameters the filter
will request (`Gallery::Sizing` is the single source for both), so the URL is
deterministic. The file exists because the photo page and the folder tiles both
render the thumbnail. **VERIFY** that prediction and render agree (test: for every
fixture photo, `icon_url` equals the URL returned by the filter).

## Templates and layouts — DECIDED (revised after review, 2026-12-17)

Two main templates (folder, photo), reused for date and places pages, and a few
includes — shipped in the gem as real Jekyll layouts and includes and **registered
in memory**, so nothing is copied into the user's source tree.

- **Ship** `_layouts/imgflow_gallery_folder.html`,
  `_layouts/imgflow_gallery_photo.html` (+ map layout) and small includes
  (`imgflow_gallery_breadcrumb.html`, `imgflow_gallery_tile.html`,
  `imgflow_gallery_info.html`, an empty `imgflow_gallery_search.html` hook,
  `imgflow_gallery_photo_extra.html`) under `lib/jekyll-imgflow/gallery/` so they
  are packaged by `Dir["lib/**/*"]`.
- **Layouts: `Gallery::GemLayout < Jekyll::Layout`** whose `initialize` takes an
  absolute gem path (sets `@site`, `@base`, `@name`, `@path`, `@relative_path`,
  `data`, calls `process` and `read_yaml`, which reads `@path`). A
  `:site, :post_read` hook (runs after `LayoutReader` has read the user's
  `_layouts/` and any theme) does
  `site.layouts[name] ||= GemLayout.new(site, path)`. `||=` makes a user's own
  layout of the same name win, exactly like a theme layout does in Jekyll's own
  `LayoutReader`. The hook re-runs on every rebuild, so `jekyll serve` is
  unaffected. **Verified 2026-12-17 on Jekyll 4.4.1** with a throw-away site: a
  gem layout rendered a page and a collection document with no file in the site.
- **Includes: `site.includes_load_paths`** is a plain Array that Jekyll's
  `{% include %}` searches in order. A `:site, :after_init` hook appends the gem's
  `_includes` directory (after the user's, so a user file of the same name wins).
  **Verified** on 4.4.1 (the include came from the gem path).
- **Base layout.** The gem layouts' front matter names the site's base layout;
  `gallery.layout` is applied to `layout.data["layout"]` at registration.
- **Customization surface.** The page/document-data contract above is the
  documented API. To customize, the user copies a gem layout into their own
  `_layouts/` — `rake imgflow:install_gallery_templates` copies them (an explicit
  "eject", like `imgflow:install_presets`); after that, the user's copy wins.
  There are no version markers, stale-copy warnings or surprise files — only
  users who eject own a copy.
- **Compatibility risk, accepted:** `GemLayout` relies on `Layout`/`Convertible`
  internals (`@path`, `read_yaml`, `process`) that have been stable across Jekyll 4
  but are not a public API. Mitigation: probe 11 runs on Jekyll 4.0 and the
  current 4.x; a spec renders a layout on the CI Jekyll; fallback if it ever
  breaks is the copy-if-absent approach `jekyll-documents` uses.
- **Rejected:** shipping the templates as page *content* — jekyll-client-search
  would index it as searchable text for every page; and copy-if-absent into the
  user's source (`jekyll-documents`' `LayoutRegistrar`) — it works, but leaves
  files in the user's tree and lets old copies go stale, which the in-memory
  registration avoids.
- **Escape everything.** Jekyll's Liquid does not auto-escape. Every file name,
  title, breadcrumb label and metadata value in the templates must use
  `| escape`.
- **Navigation JS** (arrow keys on the photo page) is a few lines inline in the
  photo layout; `<link rel="prev"/"next">` for progressive enhancement.
- **Styling** is a minimal inline `<style>` (CSS grid, `object-fit: cover` for
  tiles), like `ModalAssets` — no asset files to register.
- **Pages whose content embeds user text as data** (the GeoJSON page) build JSON
  only with `| jsonify`, so a file name containing `{{ … }}` is never evaluated as
  Liquid.

## Image URLs: the `gallery_image` filter — PROPOSED

```liquid
<img src="{{ photo | gallery_image: 'thumb' | relative_url }}"
     width="{{ photo.variants.thumb.width }}" height="{{ photo.variants.thumb.height }}"
     alt="{{ photo.name | escape }}">
```

Why a filter, not a tag: `{% imgflow %}` cannot take Liquid variables
(`Parser.parse` ignores its context), and with single-format AVIF each image is
one URL, so templates need no `<picture>` markup. The `"filters"` slot already
exists in `Interface.to_h`.

`gallery_image(photo, size)`:

- builds the operation from `photo.variants[size]` itself (structured data — no
  markup string, so file names and sidecar text can never inject parameters);
- runs it through the shared variant-processing core with the **gallery**
  components and the current page path;
- registers the resulting file through `StaticFileRegistrar.register` and returns
  its URL;
- on failure records the processing failure (production builds then fail fast
  via `fail_on_production_processing_errors`) and returns an empty string.

It has a side effect (file registration, deduplicated per build). That is
intentional and mirrors what `{% imgflow %}` does at render time.

Prerequisite: the variant-processing core currently lives as private methods on
`Jekyll::ImgflowTag` (`process_variant`, `variant_cached?`, `cached_variant`,
`process_variant_output`, `get_imgflow_components`). Extract it into a small
shared module that takes components and an operation hash; `ImgflowTag` and the
filter both call it. Do not rely on `Parser.parse`'s structured-`Hash` shortcut
as is (`validate_structured_data` defaults `operations` to `{}`, not the array
`detect_operations` returns) — build the operation hash directly.

## Modal and navigation — PROPOSED

- The photo template wraps the `view` image in
  `<a href="…big.avif" data-imgflow-modal …>`. `ModalAssets.inject` already adds
  its CSS/JS to any page containing `data-imgflow-modal`; with a single format no
  `data-imgflow-modal-formats` is needed.
- **Previous/next in the modal, KISS version:** extend `ModalAssets` with
  optional `data-imgflow-modal-prev` / `-next` attributes (neighbour *photo page*
  URLs). In the modal, `←`/`→` and two overlay buttons navigate to that URL plus
  `#big`; on load, a page whose `location.hash` is `#big` opens its modal
  automatically. Plain static pages, working back button, no overlay state.
  Rejected alternative: swapping images inside the overlay without navigation —
  more JS and state (current index, history handling).
- Navigation attributes are only emitted by the gallery template, so existing
  `{% imgflow %}` modals are unchanged.

## Folder sidecar `_index.md` — PROPOSED

```markdown
---
title: Japan 2026          # optional; default: folder name
cover: kyoto/IMG_0690.JPG  # optional; path relative to this folder
gps: false                 # optional; never show/export GPS for photos in this folder
---
Free-text intro, rendered above the tiles.
```

- Parsed like `Jekyll::Convertible#read_yaml` (front-matter match +
  `SafeYAML.load` — **VERIFY**, never `YAML.load`); body rendered with Jekyll's
  Markdown converter. Liquid in the body is **not** processed (KISS).
- `cover:` must resolve to an image *inside that folder tree* (traversal check
  with `File.realpath` + trailing-separator `start_with?`).
- The root folder may also have an `_index.md` (root title/intro).
- Out of the first release: `hidden`, per-photo titles/captions, per-folder sort
  overrides.

## Metadata, `exiftool` (optional) and the metadata cache

### exiftool is optional — DECIDED

Reader: the `exiftool` gem (1.4.3 at time of writing; exiftool-rb; wraps the
exiftool binary, reads many files in one call; `exiftool_vendored` bundles the
binary). It is **not** a runtime dependency in the gemspec:

- lazy `require` inside `Gallery::Metadata` (`begin/rescue LoadError`) plus a
  binary check, like provider `available?`;
- when unavailable, features that need it are skipped and **one** warning names
  the missing piece and the fix (`gem "exiftool"`, optionally
  `gem "exiftool_vendored"`);
- **VERIFY** compatibility with Ruby 3.4 and the supported Jekyll range, and how
  the gem passes file names to the binary (use absolute paths so a name starting
  with `-` can never be read as an option; array-form process arguments only);
  confirm the exact API (`Exiftool.new(paths)` / multiget) before coding.

| Feature | Needs exiftool? |
| --- | --- |
| Folder and photo pages, sizes, downloads, modal, sidecar | no |
| Search by folder path / breadcrumb / file name | no |
| Image information panel | **yes** |
| Search over camera / date / keywords | **yes** |
| GPS links, map page | **yes** |
| Location tags, places pages | **yes** (exiftool with its offline geolocation feature, or place tags already in the file) |
| Year / month date pages | **yes** |

### What is read

A whitelist only: date taken (`DateTimeOriginal`, no timezone conversion —
shown as recorded), camera (make + model), lens, exposure time, aperture, ISO,
focal length, keywords (IPTC/XMP), and — only when GPS is enabled — latitude and
longitude (the gem parses these as signed floats: north/east positive). With
location tags enabled, also the place names described in the Location section. Every
value is untrusted text from a file: coerce to strings/numbers, cap lengths,
drop unknown tags, `| escape` at render.

### Metadata cache and dump — DECIDED (location PROPOSED)

`.cache/imgflow/gallery-metadata.json` (inside the existing, gitignored cache
directory, so `rake imgflow:clean` removes it and it regenerates):

```json
{ "version": 1,
  "photos": { "japan/kyoto/IMG_0690.JPG": { "size": 5123456, "mtime": 1718352000,
                                          "info": {…}, "date": "2024-06-14T09:12:00", "gps": [35.01, 135.76],
                                          "place": { "country": "Japan", "country_code": "JP",
                                                     "region": "Kyoto", "city": "Kyoto" } } } }
```

- exiftool runs **once, in batch**, for photos whose `size`/`mtime` changed or
  that are new — never per photo and never for unchanged files.
- Entries for deleted photos are dropped on each build.
- The cache holds the whitelisted data only, not raw exiftool output.
- The file is internal. What is *published* is the search index (below); nothing
  is ever written into the user's `_data/`.

### Show / hide image information — DECIDED

```yaml
gallery:
  info:
    enabled: true            # false: nothing extracted, shown, or indexed
    fields: [date_taken, camera, lens, exposure, aperture, iso, focal_length]
```

Anything in the search index is public, so this one switch covers page *and*
index: the index never contains more than the photo page would show. With
`info.enabled: false` exiftool is not needed (except for features that are
explicitly enabled and need it, which then warn).

## Search: integration with `jekyll-client-search` — DECIDED

Search is **not a feature of ImgFlow**: the gallery is a good producer for the
owner's `jekyll-client-search` plugin (`../jekyll-client-search`, 0.5.x), exactly
as `jekyll-documents` is. ImgFlow emits no `search.json`, ships no search
JavaScript and has no dependency on the plugin; a site that uses both gets
gallery search by configuration alone:

```yaml
plugins:
  - jekyll-imgflow
  - jekyll-client-search
client_search:
  collections: [posts, gallery]     # the gallery collection label
  # include_pages: true             # optional: also index folder pages by name
```

**What the plugin does today (verified in its source):** the generator indexes each
listed collection through `DocumentBuilder#from_document`, reading `title`,
`excerpt`, `content`, `categories`, `tags`, `date` and any `passthrough_fields`
from the document; MiniSearch searches `title` (boost 10), `categories` (5),
`tags` (4), `excerpt` (2), `content` (1); results can show an icon image from the
configured `icon_field` (default `icon_url`). `include_pages: true` additionally
indexes every *titled* page of the site.

**Field mapping — what the gallery bakes into each photo document:**

| Index field | Gallery source |
| --- | --- |
| `url` / `id` | the photo page URL |
| `title` | file name without extension |
| `excerpt` | `Japan / Kyoto · 14 June 2024 · Canon EOS R5` (only the parts the info settings allow; the place appears here only with location tags enabled) |
| `content` | sanitized searchable text: file name, folder path, and — with `info.enabled` — camera, lens, keywords. **Never GPS.** |
| `categories` | folder names (`[Japan, Kyoto]`) — boosted, so searching a folder name finds its photos |
| `tags` | keywords, camera, lens and year (DECIDED; only with `info.enabled`; each value that is missing for a photo is simply left out), plus the place names up to `location.level` when location tags are enabled |
| `date`, `date_timestamp` | date taken, else file mtime |
| `source` | the collection label |
| passthrough `icon_url` | the thumbnail URL (see data contract) |

**Auto-wiring (same as jekyll-documents' `configure_client_search`):** in
`Gallery::SearchIntegration`, when `site.config["client_search"]` is a hash whose
`collections` include the gallery label, merge `icon_url` into its
`passthrough_fields` and set `icon_field` unless the site already did. It does
nothing when jekyll-client-search is not used. Ordering is already right:
ImgFlow's generator is `:normal`, the search generator `:low`.

**Privacy.** Anything in the index is public. With `info.enabled: false`, the
camera/lens/keywords/date-taken parts are simply absent from `content`, `tags`
and `excerpt`; GPS is never indexed. The index therefore never contains more than
the photo page shows.

**Search UI.** Comes from jekyll-client-search (`{% search_form %}`,
`{% search_dropdown %}`). The gallery layouts include an empty
`imgflow_gallery_search.html` hook; the docs show how to put the dropdown there.
A shipped layout cannot call the tags directly: an unknown Liquid tag is an error
when the plugin is not installed. Thumbnails in results are sized `1em` by the
plugin by default — the docs show the CSS override
(`.client-search-result-icon`).

**Folder pages in search.** Folder pages are pages, indexed only if the site sets
`include_pages: true` (which also indexes all its other titled pages). Optional,
not required, small upstream improvement in jekyll-client-search: a per-document
opt-out (e.g. `search: false`) so generated date/map pages can be excluded while
`include_pages` stays on.

**Contract.** jekyll-client-search's `README.todo.md` makes the search-index
contract (fields it relies on from producers) the shared surface. The gallery
pins a copy of that contract's fixtures in its own specs (see the plan, WP6), and
requires jekyll-client-search only as a development/test dependency (for a real
integration build), never at runtime.

## GPS: map links — DECIDED (defaults PROPOSED)

```yaml
gallery:
  gps:
    enabled: false                       # opt-in; off by default
    links: [openstreetmap, google]       # which links appear on the photo page
    precision: 3                         # decimals (≈110 m); null = full precision
```

- **Both OpenStreetMap and Google are supported.** Built-in URL templates:
  `https://www.openstreetmap.org/?mlat={lat}&mlon={lon}#map=15/{lat}/{lon}` and
  `https://www.google.com/maps?q={lat},{lon}`. The photo page shows one link per
  provider listed in `links`.
- **Plain outbound links only** — no embed, no API key, no request to a map
  provider until the visitor clicks. Links use `rel="noopener noreferrer"` so
  the gallery URL is not leaked as referrer.
- **Coordinates are never used raw.** Parse as floats, check range
  (−90..90, −180..180), round to `precision`, format as numbers; nothing from the
  file is interpolated as text. Geotagged photos with out-of-range or missing
  values simply show no link.
- **Privacy:** GPS is excluded from the search index and from every `info`
  display unless `gps.enabled`; a folder sidecar `gps: false` suppresses it per
  folder. Publishing coordinates often reveals a home address — documented
  prominently.
- **The published variants must not carry GPS either.** sharp and libvips strip
  metadata by default; ImageMagick does not unless told to, and none of the
  providers set a strip flag. **VERIFY** per provider that gallery variants
  contain no EXIF/GPS, and add an explicit strip where needed (a test with a
  geotagged fixture).

## Location tags (country / region / city) — DECIDED (defaults PROPOSED)

A photo's GPS can be turned into a place name for search tags and display,
**offline**, with no coordinates leaving the machine.

```yaml
gallery:
  location:
    enabled: false          # opt-in; needs exiftool and info.enabled
    level: country          # country | region | city — the finest level that is published
    max_distance_km: 50     # ignore a geolocation match further away than this
```

- **Source order (fixed, KISS):**
  1. **Place tags the photographer already wrote** — IPTC/XMP `Country`, `State`
     (province/state), `City` (Lightroom and similar tools write them). They win
     because they are deliberate.
  2. **exiftool's offline geolocation** — from the GPS position it returns the
     nearest known place from a bundled GeoNames-style database (it includes some
     very small places — a population-90 island came back in the test below — but
     not every village): city, region, subregion, country, country code, time zone,
     and the place's own position (`Geolocation Position`). Requested with
     `-api geolocation` and the `Geolocation*` tags in the **same single batch
     call** as the rest of the metadata, so there is no extra process.
  3. Neither available → the photo simply has no place.
- **Verified locally on 2026-12-17** with exiftool 13.68 on a synthetic copy of a
  fixture tagged with Kyoto's coordinates: City Kyoto, Region Kyoto, Country
  Japan, Country Code JP, Time Zone Asia/Tokyo. **VERIFY** the minimum exiftool
  version that has the feature (believed 12.40) and what a pinned
  `exiftool_vendored` ships; when the feature is missing, skip source 2 and log
  one warning naming the minimum version.
- **What is published:** names only, never coordinates. `level: country` →
  tag `Japan`; `region` → `Japan`, `Kyoto`; `city` → adds `Kyoto` (duplicates
  removed, order coarse → fine). The photo page shows plain text ("Kyoto, Japan"),
  not a link to a map. Names are English (the database's language); localized
  names are out of scope.
- **Accuracy:** it is the *nearest known place*, not a border test, and there
  is no distance limit in the database. Local test results (exiftool 13.68,
  2026-12-17):

  | Test point | Result |
  | --- | --- |
  | Kyoto centre | Kyoto, Kyoto, Japan |
  | Budapest | Budapest, Budapest, Hungary |
  | Rønne (Bornholm) | Rønne, Capital Region, Denmark |
  | A village on Bornholm | **Christiansø** (a small island ~14 km away), Capital Region, Denmark |
  | Point at the Swiss/French border near Basel | Huningue, Grand Est, **France** |
  | Mid-Atlantic point (36°N 30°W, ~450 km from land) | Ribeira Grande, Azores, **Portugal** |

  So `city` (city, town or village) means "the nearest known populated place",
  which is right in towns and usually close in the countryside, but can be a
  neighbouring village or island; border and open-sea points can land in the wrong
  country.
- **Distance guard.** exiftool returns the matched place's own position, so the
  gallery computes the great-circle distance (a few lines of Ruby) between the
  photo's GPS and that position and **drops the geolocation result when it is
  further than `location.max_distance_km`** (default 50). The open-sea point above
  would get no place instead of "Portugal". Photographer-written tags are used
  as-is and are not subject to the guard.
- **Privacy — a separate switch, off by default.** A country tag still reveals
  where a photo was taken, including for a photo whose GPS links the owner chose to
  keep off. Therefore:
  - `location.enabled` is independent of `gps.enabled`, and a folder sidecar
    `gps: false` suppresses location data for that folder too ("no location of
    any kind");
  - `location.enabled` with `info.enabled: false` is a build error naming the
    missing setting (same rule as `map` without `gps`), because `info.enabled:
    false` means no metadata-derived output at all;
  - the index never contains more than the photo page shows, and never
    coordinates (unchanged rule);
  - `level` bounds the precision: the default `country` publishes the coarsest
    useful value, and a finer level is a deliberate choice.
- **Cache:** the whitelisted `place` object (all four levels, so changing `level`
  does not re-read files) is stored in the metadata cache; an entry is re-read
  when `size`/`mtime` change or when `location.enabled` is switched on for a cache
  written without it (the cache carries a `location` flag; a mismatch rebuilds
  only those entries).
- **Data contract:** the photo document gets
  `place: { country: "Japan", country_code: "JP", region: "Kyoto", city: "Kyoto" }`
  limited to the configured level (`region`/`city` keys absent below it) and
  `places: [{ title: "Japan", url: "/gallery/places/japan/" }, …]` when places
  pages exist. Absent entirely when disabled or unknown.
- **Untrusted text:** names are coerced to strings, length-capped, stripped of
  Liquid/Markdown markers like every other metadata value, and escaped at render.
- **Places pages (optional, after the core):** virtual pages under the gallery URL
  reusing the folder layout, exactly like the date pages:
  `/gallery/places/` (countries with photo counts), `/gallery/places/japan/`
  (its photos, plus region tiles when `level` is finer), `/gallery/places/japan/kyoto/`.
  Breadcrumb Gallery › Places › Japan › Kyoto; `gallery_kind: place`; no new image
  files; reserved segment `places`. `places: { enabled: false, path: places }`;
  requires `location.enabled` (build error otherwise). The photo page links the
  place names to these pages.
- **Deferred:** time-zone use (for date-taken), per-folder place overrides, a
  custom place-name map (renaming "Czechia", etc.), and listing photos inside a
  map area (see the Map section).

## Date pages (year / month) — DECIDED (timing: after the core)

From the cached `date`, the generator adds virtual pages under the gallery URL:

- `/gallery/dates/` — years that have photos;
- `/gallery/dates/2024/` — months of that year as tiles, plus all photos of the
  year;
- `/gallery/dates/2024/06/` — all photos of that month.

They reuse the **folder layout** (tiles only, `gallery_kind: date`, breadcrumb
Gallery › Dates › 2024 › June). No new image files are created — they reference
the same thumbnails. The photo page shows "Taken: 14 June 2024" with the year and
month linked to these pages.

- Photos without a date go into an "undated" bucket only if the site opts in;
  otherwise they are simply absent from date pages (no mtime fallback — it would
  mislead).
- Sorted by date taken, then name. Photo pages keep a single canonical URL;
  prev/next stays folder-based.
- Requires exiftool; skipped (with the one warning) when it is missing.
- The same mechanism can later serve keyword or camera pages.

## Map page (optional, jekyll-leaflet) — DECIDED (design PROPOSED)

Facts from the [jekyll-leaflet getting-started page](https://davidjvitale.com/tech/jekyll-leaflet/getting-started/):
Liquid tags `{% leaflet_map {…} %}…{% endleaflet_map %}` (`center`, `zoom`,
`providerBasemap`), `{% leaflet_marker {…} %}` (`latitude`, `longitude`,
`popupContent`) and `{% leaflet_geojson … %}` (inline GeoJSON or a file path;
feature properties `popupContent`, `href`). Not stated: how Leaflet's JS/CSS is
loaded, clustering, license, Jekyll/Ruby compatibility. RubyGems lists 0.2.1
from April 2020 — **VERIFY** it works with Jekyll 4 and Ruby 3.4.

Design:

1. **The data is GeoJSON, always the same contract.** With GPS enabled the
   plugin emits `<gallery url>/map.geojson`: a FeatureCollection with one point
   feature per geotagged photo — `popupContent` (escaped HTML: thumbnail + file
   name), `href` (photo page URL). Coordinates are rounded per `gps.precision`.
   Because the data is neutral, the renderer can be swapped later (another
   plugin or plain Leaflet).
2. **jekyll-leaflet is the optional renderer.** The shipped map layout uses
   `{% leaflet_geojson "/gallery/map.geojson" %}` on a generated page
   `/gallery/map/`. The gem is **not** a dependency; with `map.enabled: true`
   but the plugin not loaded, the build warns and skips the map page (detection
   via the registered Liquid tags — **VERIFY** `Liquid::Template.tags`).
3. **One `leaflet_geojson` file, not one `leaflet_marker` per photo.** Hundreds
   of tags in a loop bloat the page and the page-render time. Clustering is not
   documented for the plugin; if it proves necessary the fallback is a small
   page-owned Leaflet script with the markercluster add-on reading the same
   GeoJSON.
4. **`popupContent` is HTML** injected into the popup: file names and metadata
   must be HTML-escaped when the popup string is built (XSS test required).
5. **Third-party requests and privacy.** A map page makes every visitor's browser
   request tiles (and possibly Leaflet assets) from third parties — IP exposure,
   tile-usage policy and attribution for OpenStreetMap, possible consent
   requirements. Hence opt-in; the per-photo link stays the zero-request
   default. Document where Leaflet's own assets come from.
6. **Bulk exposure.** `map.geojson` publishes every coordinate in one
   machine-readable file; `gps.precision` and the per-folder `gps: false` opt-out
   apply, and the docs warn.
7. **"Images in an area."** The map page shows all geotagged photos as markers
   with thumbnail popups linking to the photo page. *Selecting* an area and
   listing the photos inside it needs custom JavaScript that jekyll-leaflet's
   tags cannot provide — deferred. A per-folder map is also deferred.

## Configuration

Complete sketch (all gallery keys under `imgflow.gallery`; everything inert when
`enabled: false`):

```yaml
imgflow:
  originals: assets/images/originals          # website photos (unchanged)
  gallery:
    enabled: false
    url: /gallery
    title: Gallery
    collection: gallery                       # label of the photo collection (site.gallery)
    layout: default                           # base layout the gallery layouts extend
    sitemap: false                            # include generated pages in jekyll-sitemap
    originals: assets/images/originals_gallery
    output: assets/images/optimized_gallery
    sizes: { thumb: 120, view: 512, big: 2000 }
    quality: 85                               # or { thumb: 60, view: 70, big: 75 }
    formats: [avif]
    info: { enabled: true, fields: [date_taken, camera, lens, exposure, aperture, iso, focal_length] }
    search: { enabled: true }                 # auto-wire jekyll-client-search when it is configured
    gps: { enabled: false, links: [openstreetmap, google], precision: 3 }
    location: { enabled: false, level: country, max_distance_km: 50 }   # needs exiftool + info.enabled
    places: { enabled: false, path: places }       # needs location.enabled
    dates: { enabled: false, path: dates }
    map: { enabled: false, path: map }        # needs jekyll-leaflet
```

Config rules (current conventions):

- Read gallery settings through the scoped `Config`; booleans use the strict
  `cfg.fetch` + boolean validation already used for `pregenerate` /
  `publish_originals`, not `cfg[key] || default`.
- Add `gallery` to `Config::IMGFLOW_ONLY_KEYS` so a `shared_images_configs`
  layer (jekyll_picture_tag compatibility) cannot enable the gallery.
- `Interface` / `rake interface`: list the `gallery` keys and the
  `gallery_image` filter, regenerate `interface.yml` (the VS Code extension's
  parity suite reads it — a cross-repo contract change), and satisfy
  `spec/interface_spec.rb` documentation coverage in the same PR.
- Dependent switches are validated: `dates`, `map`, `gps`, `location` or
  search-over-EXIF without exiftool → one warning, feature skipped; `map` without
  `gps.enabled`, `location` without `info.enabled` and `places` without
  `location.enabled` → build error naming the missing setting; `level` outside
  `country|region|city` or a non-positive `max_distance_km` → build error naming
  the setting.
- The user adds their own navigation link to `/gallery/` (or the configured URL);
  no menu is generated.

## Plugin file layout

Current convention: flat files in `lib/jekyll-imgflow/`, each `require_relative`d
from `lib/jekyll-imgflow.rb`; subdirectories for families (`providers/`,
`tags/`, `helpers/`, `presets/`); the gem ships `Dir["lib/**/*"]` minus `.md`, so
`.html` layouts/includes under `lib/` are packaged automatically.

```text
lib/jekyll-imgflow/
├── variant_processor.rb     # extracted render-time core, shared by ImgflowTag and the filter
├── gallery.rb               # requires gallery/*, registers hooks (inert unless enabled)
└── gallery/
    ├── setup.rb             # builds scoped components (config, manifest, processor)
    ├── tree.rb              # scan root → Folder/Photo model (natural sort, counts, covers)
    ├── slug.rb              # URL slugs (same rules as jekyll-documents)
    ├── sidecar.rb           # _index.md reader (safe YAML + Markdown body)
    ├── sizing.rb            # fit-within, no upscale, orientation-aware dimensions
    ├── generator.rb         # Jekyll::Generator: photo documents + folder/date/map pages
    ├── photo_document.rb    # bakes Jekyll::Document data (layout, permalink, search fields)
    ├── layouts.rb           # GemLayout + in-memory registration of gem _layouts/_includes
    ├── search_integration.rb# auto-inject passthrough fields into client_search config
    ├── filter.rb            # gallery_image Liquid filter
    ├── metadata.rb          # optional exiftool reader (lazy), whitelist, batch
    ├── metadata_cache.rb    # .cache/imgflow/gallery-metadata.json
    ├── gps.rb               # coordinate validation, rounding, link templates
    ├── location.rb          # place names: photographer tags → exiftool geolocation, level cut-off
    ├── _layouts/            # imgflow_gallery_folder.html, _photo.html, _map.html
    ├── _includes/           # breadcrumb, tile, info, search hook, photo extra
    └── templates/
        └── map.geojson      # page content for the GeoJSON file
```

Plus seam changes in `config.rb`, `manifest_manager.rb`,
`build_time_processor.rb`, `hooks.rb`, `tasks.rb` (clean + template install),
`imgflow_tag.rb` / `tag_render_helpers.rb` (extraction), `filename_generator.rb`
(digest memoization), `modal_assets.rb` (navigation), `providers/*`
(orientation/strip), `interface.rb`. `gallery.rb` is required from
`lib/jekyll-imgflow.rb` after `hooks` and `imgflow_tag`. Nothing named
`*_tag.rb` goes in `lib/jekyll-imgflow/tags/` — `TagRegistry.discover_tags` would
load it as an *operation* tag (not needed: the design uses a filter).

Keep classes small (RuboCop: methods ≤ 65 lines, classes ≤ 250, cyclomatic ≤ 12);
each file above has one responsibility.

## Known gaps, cost and security

### Known gaps that affect the gallery

- **EXIF orientation (blocker).** ImgFlow has no orientation handling anywhere in
  `lib/`: `vipsthumbnail` and imgproxy/weserv auto-rotate by default; sharp and
  ImageMagick need explicit flags (`rotate()` / `-auto-orient`). Phone photos
  would produce sideways thumbnails. Normalize per provider in
  `lib/jekyll-imgflow/providers/` (also fixes `{% imgflow %}`).
- **Metadata stripping** per provider (see GPS section) — **VERIFY**.
- **Whole-file hashing.** `FilenameGenerator#file_digest` SHA-256-hashes the full
  original once per variant (`variant_context`). Three variants per photo × 500
  photos = 1,500 full reads per warm build. Memoize per `[path, mtime, size]`
  (components persist across watch rebuilds, so mtime/size must be in the key).
- **HEIC/HEIF** is not in `DEFAULT_INPUT_FORMATS`. The old
  `supported_input_format?` gating API was removed in 1.0.0; add HEIC only with
  provider capability reporting (sharp needs libheif, ImageMagick the delegate).
  Out of scope for now.
- **`{% imgflow %}` Liquid variables** (`Parser.parse` ignores context) — not
  needed by this design; still a worthwhile separate improvement.

### Cost and operational notes

- **Files:** 3 published AVIF files per photo (500 photos → 1,500 files); the
  `big` files dominate disk and deploy size. Measure before documenting numbers.
- **Cold builds:** render-time processing is sequential and AVIF encoding is
  slow; a cold 500-photo build can take a long time. Cache the optimized gallery
  folder and `.cache/imgflow` (both gitignored by default; CI needs a cache
  restore, a committed cache, or a local build + upload). Parallel pre-warming
  via `BatchManager` is a later optimization — measure first.
- **Providers:** gallery originals are unpublished, so HTTP providers
  (imgproxy/weserv/flyimg, which fetch originals over HTTP) cannot process
  them. Document that the gallery needs a CLI provider (sharp, libvips,
  imagemagick), and extend
  `HooksSetup.warn_on_http_provider_without_published_originals` for the gallery.
- **Incremental builds:** `force_rerender_when_incremental` forces `site.pages`
  and every collection document, which covers the generated folder pages and the
  photo documents — **VERIFY** that the virtual pages and documents have
  `relative_path`/`path` set so forcing and `register_image_dependency` (needs
  `page.key?("path")`) work; otherwise `--incremental` would delete gallery
  images (README.todo.md, fact 6).
- **Downloads publish all three sizes** — the `view` and `big` files are always
  referenced by the photo page and therefore always published, even if nobody
  clicks. Consistent with "ship only what is referenced".

### Security checklist

- Path traversal: folder/photo paths come from `Dir.glob` results and sidecar
  `cover:` values; resolve with `File.realpath` and require the gallery originals
  root as prefix (trailing separator), same discipline as `GeneratedFileCleaner`
  and `HooksSetup.validate_containment`.
- Sidecar front matter: safe YAML only.
- Never build `{% imgflow %}` markup strings from file names, sidecar text or
  metadata — pass structured operation data.
- Never let untrusted text reach Liquid *source*: photo documents set
  `render_with_liquid: false` and strip Liquid/Markdown markers from `content` /
  `excerpt`; templates escape output with `| escape`.
- Escape all untrusted text: `| escape` in HTML templates, `| jsonify` in JSON,
  explicit HTML-escaping when building GeoJSON `popupContent`; never let user
  text reach Liquid *source* (`render_with_liquid: false` / data-only).
- exiftool: absolute paths, array-form arguments, whitelist fields, cap lengths,
  `rescue` specific errors for malformed files.
- GPS: opt-in, rounded, range-checked, per-folder opt-out, never in the search
  index, not embedded in published variants, `rel="noopener noreferrer"` on map
  links.
- Location: separate opt-in, offline only (no geocoding service is ever called),
  names only and bounded by `level`, same folder opt-out, never coordinates.
- Third-party requests only on user action (links) or on an opt-in map page.
- New dependencies: none at runtime (exiftool, jekyll-leaflet are optional and
  user-installed); development/test gems go through `rake bundler_audit`.

## Implementation plan

### Principles

- **Behavior-preserving first.** Anything that touches existing code (the seam,
  extraction, memoization) lands **before** gallery code, each as its own small
  change, protected by *characterization tests* written first when existing
  coverage is thin. The existing suite must stay green and coverage must not
  drop.
- **Feature flag.** The gallery is inert unless `imgflow.gallery.enabled: true`;
  a site that never sets it sees no behavior change except bug fixes made in the
  prerequisites (orientation, thumbnail crop).
- **Additive releases.** 1.1.0 = core gallery; 1.2.0 = information, search, GPS
  links, location tags, date pages; 1.3.0 = map page and places pages. Each release is shippable on its own
  (version bump, changelog and docs per `AGENTS.md`).
- **Follow the proven sibling patterns** (jekyll-documents: collection
  documents, layout registration, search auto-wiring; jekyll-client-search:
  index contract) — deviate only with a recorded reason.
- **One concern per change**, one branch per work package (WP), conventional
  commit messages in the repo's existing style; open PRs against `main`.
- **Spike before build.** Every VERIFY item becomes a probe in WP0 with a
  recorded result; decisions that depend on it are updated in this document
  before code is written.

### Dependency order

```text
WP0 probes ──► WP1 engine prerequisites ──► WP2 second root ──► WP3 core gallery ──► WP4 docs/release 1.1.0
                                                                   │
                                                                   ├─► WP5 metadata ─► WP6 search ─┐
                                                                   │                  ├─► WP7 gps ──┼─► release 1.2.0
                                                                   │                  └─► WP8 dates ┘
                                                                   ├─► WP10 location tags (needs WP5, WP6; part of 1.2.0)
                                                                   └──────────────► WP9 map (needs WP5, WP7) ─┐
                                                                       WP11 places pages (needs WP8, WP10) ──────┴─► release 1.3.0
```

WP5 → WP6/WP7/WP8 can run in parallel after WP5 (separate files), WP9 after WP7.
WP6 (search integration) needs only WP3 for the no-metadata fields and WP5 for
the EXIF-derived ones.

### Work packages

Each WP lists its tasks, its tests, and "done when". Sizes are relative (S/M/L).

#### WP0 — Baseline and probes (S, no production code)

- [ ] Run the full suite once on a clean `main` (`rake ci`, plus
  `bundle exec rspec --tag slow` where a provider is installed) and record the
  baseline (examples, failures, coverage) — "no regressions" is measured
  against this.
- [ ] Write disposable probe scripts (in the scratchpad, not the repo) and record
  pass/fail with the Jekyll/Liquid/Ruby versions in this document:
  1. `ratio:1:1 width:120` through the render path → 120 × 120 output?
  2. A generator-created `Jekyll::Document` in a new output collection (virtual
     stub path, baked front matter incl. `permalink`, `layout`,
     `render_with_liquid: false`) renders with its layout on Jekyll 4.0 and the
     bundled 4.4.x; hostile text in `content`/`excerpt` is not evaluated.
  3. Documents and virtual pages under `--incremental` and
     `force_rerender_when_incremental` (path set? images kept? the
     `register_image_dependency` collection branch works?).
  4. jekyll-watch rebuilds on edits inside the gallery originals folder
     (non-underscore and underscore variants).
  5. A `.md` named `_index.md` under `assets/…` is not read by Jekyll.
  6. `FastImage#orientation` availability and values.
  7. Provider output metadata: do sharp/libvips/ImageMagick variants of a
     geotagged JPEG contain EXIF/GPS?
  8. `exiftool` gem: Ruby 3.4 compatibility, API, argument passing, batch call,
     GPS float parsing.
  9. Detecting a registered Liquid tag (`leaflet_map`) at generate time;
     jekyll-leaflet behavior on Jekyll 4 / Ruby 3.4.
  10. `SafeYAML`-based front-matter parsing of a sidecar.
  11. In-memory gem layouts/includes (`GemLayout` + `site.layouts ||=` +
      `includes_load_paths`): **confirmed on Jekyll 4.4.1 (2026-12-17)**; still to
      do on Jekyll 4.0, with a user override of the same name, with a theme, and
      under `jekyll serve` rebuilds.
  12. jekyll-client-search integration: with `collections: [gallery]`, photo
      documents appear in the index with the expected fields; `icon_url`
      passthrough is auto-injected; generator ordering (`:normal` before `:low`)
      holds; `@context` is available inside a Liquid filter (as Jekyll's own
      `relative_url` uses it) — jekyll-documents notes that filters do not get a
      `context:` argument, so use the filter instance's `@context`, or fall back to
      a tag.
  13. `icon_url` predicted from `FilenameGenerator` equals the URL the render
      path produces.
  14. exiftool offline geolocation: minimum version, behavior with the gem's
      argument passing (`-api geolocation` plus `Geolocation*` tags in the batch
      call), cost of the first run, result for coordinates at a border/at sea,
      and the version a pinned `exiftool_vendored` ships.
  15. IPTC/XMP `Country`/`State`/`City` tags: names and precedence as returned by
      the gem for a Lightroom-style tagged fixture.
- Done when: every VERIFY marker in this document is resolved (confirmed,
  changed or dropped) and the document is updated.

#### WP1 — Engine prerequisites (M; four independent PRs)

- [ ] **1a. Digest memoization** (`FilenameGenerator#file_digest`, keyed
  `[path, mtime, size]`). Tests: N calls hash once; changed mtime/size
  re-hashes; different paths independent; existing `filename_generator_spec`
  unchanged. Add a counter-based performance regression test (no timing).
- [ ] **1b. Extract the variant-processing core** from `ImgflowTag` into
  `JekyllImgFlow::VariantProcessor` (components + operation hash in, registered
  output path out). Characterization first: confirm `imgflow_tag_spec`,
  `imgflow_tag_unit_spec`, `static_file_registrar_spec` and the realworld spec
  pin cache hits, registration and failure recording; add cases where thin.
  Tests: the tag's rendered output is byte-identical before/after for the
  existing fixtures; the new unit spec covers cached/new/no-provider paths.
- [ ] **1c. Orientation normalization** in providers
  (`lib/jekyll-imgflow/providers/*`) and metadata-strip behavior from the probe.
  Tests: a rotated fixture (EXIF orientation 6 and 8) yields upright output per
  provider (skip unavailable providers the way the provider specs already do);
  a geotagged fixture's variants contain no GPS (via FastImage/exiftool when
  available).
- [ ] **1d. Square thumbnail path** — only if probe 1 fails: fix the
  crop-then-resize composition in the render path. Tests: `ratio:1:1 width:N`
  produces N × N; regression for `{% imgflow %}` with and without ratio.
- Done when: `rake ci` green, coverage not lower, no behavior change for sites
  not using the new features (except fixed bugs, noted in the changelog).

#### WP2 — Second image root (L)

- [ ] `Config.new(site, scope:)` overlay (forced keys), `Gallery::Setup` builds
  scoped components; `ManifestManager` and `BuildTimeProcessor` accept a config
  and manifest name (defaults preserve current behavior).
- [ ] Hook loops: directory validation (incl. disjointness across all roots),
  exclusion of the gallery output, include-collision warning, post-read originals
  filter, broken-link scan, post-write manifest saves, per-build reset.
- [ ] `rake imgflow:clean` removes the gallery output.
- Tests (write the seam's characterization tests first):
  - `config_spec`: scope overlay, inherited vs overridden vs forced keys, strict
    booleans, `gallery` ignored in `shared_images_configs`, size/quality
    validation (missing role, non-integer, descending sizes, quality range).
  - `manifest_manager_spec`: custom config/manifest name; two managers do not see
    each other's entries; deleted-original cleanup in the gallery root; missing
    originals directory does not purge.
  - `build_time_processor_spec`: per-root maintenance; no matrix for the
    gallery even with `pregenerate: true` in development.
  - `hooks_spec`: validation errors (nesting, `..`, symlink escape), `originals`
    vs `originals_gallery` sibling not flagged, filter removes both prefixes and
    never touches `site.exclude`, watcher-visible, include-collision warning.
  - `tasks_spec`: clean removes both outputs and the cache, reports correctly.
  - `spec/realworld_build_spec.rb`-style `:slow` test: a site with both roots
    builds twice; only referenced files publish; gallery originals never reach
    `_site`.
- Done when: a site with the gallery disabled behaves exactly as before (suite
  unchanged) and a site with it enabled has two isolated engine instances.

#### WP3 — Core gallery (L)

- [ ] `Gallery::Tree`, `Gallery::Slug`, `Gallery::Sizing`, `Gallery::Sidecar`,
  `Gallery::Generator` + `Gallery::PhotoDocument` (collection documents, virtual
  folder pages), `Gallery::GemLayout` registration, the `gallery_image` filter, shipped
  layouts/includes, modal navigation in `ModalAssets`, config + interface.
- Tests:
  - `tree_spec`: natural sort, recursive counts, cover rules (sidecar → first
    image → first image in sub-folders), empty folders, root without images,
    ignored non-image files and `_`-prefixed files, symlink and traversal safety.
  - `slug_spec`: Danish letters, punctuation, spaces, unicode, collisions
    (photo/photo, photo/folder, reserved names) → build error naming both paths.
  - `sizing_spec`: fit-within for landscape/portrait/square, no upscaling,
    orientations 5–8, tiny originals (thumb/view/big collisions and identical-file
    dedupe), configurable sizes.
  - `sidecar_spec`: valid/invalid/missing front matter, safe-YAML (no object
    deserialization), Markdown body, `cover:` escaping the folder is rejected,
    Liquid in the body is not evaluated.
  - `photo_document_spec`: baked data matches the documented contract (layout,
    permalink, categories, explicit `date`, `render_with_liquid: false`,
    `sitemap: false`, `gallery: true`), hostile names/metadata sanitized in
    `content`/`excerpt`, `icon_url` equals the filter's URL, collection-label
    collision with a site's own collection errors clearly.
  - `generator_spec`: documents and pages for a fixture tree, URLs, prev/next only
    within a folder, breadcrumbs, `site.gallery` and `site.data` exposure,
    configurable URL with and without `baseurl`, generated items absent from
    `site.pages` (photos) and flagged `gallery: true`.
  - `gem_layout_spec`: gem layout and include are used on a fresh site; a user
    layout/include of the same name wins; no file is written into the source; the
    install (eject) task copies and never overwrites without `overwrite=true`;
    renders on the oldest and newest supported Jekyll.
  - `filter_spec`: registers files through `StaticFileRegistrar`, returns the
    registered URL, records failures (production fail-fast), structured input
    only (injection test: names/titles with `width:9999`, quotes, `{{ }}`, HTML).
  - `templates_spec`: render both layouts through real Liquid with fixture data —
    all untrusted values escaped, `width`/`height` attributes present, modal
    attributes present, a site override takes precedence.
  - `modal_assets_spec` (new): existing modal output unchanged; prev/next
    attributes, `#big` auto-open, Escape/arrow handling present.
  - Real build (`:slow`, `:system`): two consecutive builds and an
    `--incremental` build keep all files; every URL in generated HTML resolves to
    a file in `_site`; unreferenced gallery photos and `_index.md` are absent;
    deleting a photo removes its destination file and manifest entry; adding a
    photo adds its pages; sibling `originals` website photos still work.
  - HTTP provider + gallery: the warning is emitted (unit, no Docker).
- Done when: the specification's two templates work end to end on a fixture site
  with sharp or libvips; all WP3 tests pass; manual check in a browser (folder →
  photo → modal → prev/next → breadcrumb → downloads) is recorded.

#### WP4 — Docs and release 1.1.0 (S)

- [ ] `docs/usage/gallery.md` (layout, sidecar, layouts/includes and the
  page/document-data contract, filter, URL, sizes/quality, cache/clean, the
  two-line jekyll-client-search setup), `README.md`,
  `docs/installation.md`, `docs/ARCHITECTURE.md`, `docs/providers.md`,
  `docs/docker.md`, `docs/picture_tag_migration.md` if affected, preset-name
  disambiguation note, `AGENTS.md` architecture notes.
- [ ] `rake interface` → commit `interface.yml`; `interface_spec` green; note the
  cross-repo sync for `jekyll-imgflow-vscode`.
- [ ] `CHANGELOG.md` entry; `rake version:bump[minor]`; `rake version:pre_release`;
  tag per the release process in `AGENTS.md`.
- Done when: docs describe exactly what ships and `rake quality` passes.

#### WP5 — Metadata, optional exiftool (M)

- [ ] `Gallery::Metadata` (lazy exiftool, whitelist, batch), `MetadataCache`,
  photo-page information panel, `info.enabled` switch, missing-exiftool warning.
- Tests:
  - `metadata_spec` with a **stub reader** returning recorded exiftool hashes
    (runs everywhere): whitelist, type coercion, length caps, malformed values,
    unknown tags dropped, missing exiftool → one warning and features skipped.
  - Real-exiftool specs tagged `:external` and skipped when the binary/gem is
    absent; fixtures: a few tiny JPEGs with EXIF (and synthetic GPS) committed
    under `spec/fixtures/gallery/` (RuboCop excludes fixtures).
  - `metadata_cache_spec`: only changed/new files are re-read (assert the batch
    call receives exactly those), deleted files pruned, `rake imgflow:clean`
    invalidates, corrupt cache file is ignored and rebuilt, version mismatch
    rebuilds.
  - Templates: escaping of hostile metadata strings; `info.enabled: false` →
    exiftool never called, panel absent.
- Done when: unchanged builds do not invoke exiftool (verified by a spy) and the
  information panel renders only whitelisted, escaped values.

#### WP6 — Search integration with jekyll-client-search (S)

- [ ] `Gallery::SearchIntegration` (auto-inject passthrough fields / icon field
  into `client_search` when its collections include the gallery label), the
  search-field mapping in `PhotoDocument` (`categories`, `tags`, `excerpt`,
  `content`, `icon_url`), the empty `imgflow_gallery_search.html` hook, docs
  (config example, dropdown snippet, thumbnail CSS).
- No ImgFlow-owned index file and no search JavaScript.
- Tests:
  - `search_integration_spec` (mirrors jekyll-documents' behavior): injects
    `icon_url` once, keeps user entries, sets `icon_field` only when absent, does
    nothing when `client_search` is missing/`false`/does not list the collection,
    idempotent across rebuilds.
  - `photo_document_spec` additions: field mapping per `info.enabled` /
    exiftool availability (no camera/lens/keywords/date-taken when disabled),
    GPS never present, hostile strings neutralized.
  - **Contract spec:** a pinned copy of jekyll-client-search's search-index
    contract fixtures (fields it requires from producers: `title`, `excerpt`,
    `content`, `categories` array, `tags`, `date`, passthrough/icon fields) is
    checked against the baked documents.
  - Real build (`:slow`, `:external`) with jekyll-client-search installed as a
    development/test-only gem: `search-index.json` contains the gallery documents
    with the expected fields; `icon_url` thumbnails resolve to published files; a
    search for a folder name finds its photos (a Node/JS-free check on the JSON is
    enough). Skipped when the gem is absent.
- Done when: a fixture site with both plugins shows working gallery search in a
  browser (manual check recorded) and the docs describe the two-line setup.

#### WP7 — GPS links (S)

- [ ] `Gallery::Gps` (validation, rounding, templates), photo-page links,
  per-folder `gps: false`.
- Tests: range checks, rounding at several precisions, `null` precision,
  hemisphere signs, NaN/strings/extreme values rejected, both providers' URLs
  exact, `rel` attribute, disabled by default, folder opt-out, absent from the
  search index, absent when exiftool missing.
- Done when: a geotagged fixture shows both links and an untagged one shows none.

#### WP8 — Date pages (M)

- [ ] Date grouping in `Tree`, `dates/` pages through the folder layout, year
  and month links on the photo page.
- Tests: grouping across year boundaries, month zero-padding in URLs, photos
  without dates absent (or in the opt-in bucket), ordering (date then name),
  breadcrumbs, reserved name `dates` collision, disabled when exiftool missing,
  no new image files created (variant registry unchanged by date pages).
- Done when: release 1.2.0 checklist (docs, interface, changelog, version) passes
  for WP5–WP8 and WP10.

#### WP9 — Map page (M)

- [ ] `map.geojson` page, `imgflow_gallery_map` layout using jekyll-leaflet, plugin
  detection, `map.enabled` validation, docs.
- Tests: GeoJSON validity (parse, FeatureCollection shape, `[lon, lat]` order),
  `popupContent` HTML-escaped (XSS test with hostile file names/metadata),
  precision and per-folder opt-out applied, geotag-less photos excluded,
  warning and skipped page when jekyll-leaflet is not loaded, build error when
  `map.enabled` without `gps.enabled`; if jekyll-leaflet is installable in the
  test bundle, one `:slow` real build asserts the map page renders; otherwise the
  template is rendered with a stubbed `leaflet_geojson` tag.
- Done when: release 1.3.0 checklist passes; the docs state where Leaflet's
  assets and tiles come from and the privacy consequences.

#### WP10 — Location tags (S)

- [ ] `Gallery::Location` (source order, level cut-off, normalisation), batch
  request extension in `Gallery::Metadata`, `place` in the cache, `place`/tags/
  excerpt/content mapping in `PhotoDocument`, plain-text place on the photo page,
  config + validation, docs (privacy and accuracy notes).
- Tests (stub reader, no real exiftool needed):
  - `location_spec`: photographer tags win over geolocation; geolocation used when
    no tags; neither → no place; each `level` yields the right tag list and
    de-duplicates (Kyoto/Kyoto); the distance guard drops a far match and keeps a
    near one (great-circle maths against known city pairs); hostile or over-long
    names sanitised; non-string
    values dropped; missing geolocation feature → one warning, source skipped.
  - Cache: `place` stored and reused without re-calling exiftool; switching
    `location.enabled` on re-reads only entries lacking `place`; changing `level`
    re-reads nothing.
  - Privacy: disabled by default → no place anywhere (page, tags, excerpt,
    content); `gps: false` folder → none; `location` without `info.enabled` →
    build error; coordinates never in the index or page when only location is on.
  - Search integration: `tags` contain the names, the contract spec still passes.
  - `:external` real-exiftool spec on a synthetic geotagged fixture (Kyoto →
    Japan) and a Lightroom-style tagged fixture; skipped when exiftool is absent
    or too old.
- Done when: a geotagged fixture shows "Kyoto, Japan" as text and the tag `Japan`
  in the index at `level: country`, and an untagged one shows nothing.

#### WP11 — Places pages (S)

- [ ] Place grouping in `Tree`/generator, `places/` pages through the folder
  layout, place links on the photo page, `places` config + validation.
- Tests: grouping by country/region/city per `level`, slugs and reserved-name
  collision (`places`), counts, ordering, photos without a place absent, breadcrumbs,
  build error when `places.enabled` without `location.enabled`, no new image
  files created.
- Done when: release 1.3.0 checklist passes together with WP9.

### Test strategy

- **Pyramid.** Most coverage is fast `:unit` specs with doubles for `Jekyll::Site`
  (existing convention); a layer of Liquid-render specs (real Liquid, fixture
  data) for templates and filters; a small number of `:slow`/`:system` real
  `jekyll build` specs (twice-built, incremental, deletion) because mock sites
  hide exactly the lifecycle bugs this feature can have (see the v0.1.6 lessons
  in `AGENTS.md`). Do not re-add `keep_files` for image paths.
- **Real vs mocked tools.** No Docker, no network and no exiftool in unit specs
  (WebMock already blocks the network). Real-provider and real-exiftool specs
  skip themselves when the tool is absent, like the provider specs. Consider
  `exiftool_vendored` as a **development/test-only** gem so EXIF specs run in
  CI — decide in WP5; it must not become a runtime dependency.
- **Fixtures.** Reuse `spec/fixtures/originals` and `spec/fixtures/realworld`
  where possible; add a small `spec/fixtures/gallery/` tree (nested folders,
  `_index.md`, natural-sort names, a portrait, a rotated image, a tiny image,
  hostile file names, EXIF/GPS JPEGs with synthetic coordinates). Keep fixture
  files small (KB).
- **Contract tests.** The page/document-data contract documented for template
  overrides, the pinned jekyll-client-search search-index contract and the
  GeoJSON shape are pinned by specs so a refactor
  cannot silently break user overrides or client code.
- **Security tests** are first-class: injection (markup, Liquid, HTML, JSON,
  popup HTML), traversal (`cover:`, symlinks, `..`), safe YAML, GPS exposure.
- **No timing assertions.** Performance regressions are asserted by counters
  (hash calls, exiftool invocations, provider calls), not stopwatch values.
  A one-off benchmark with ~500 photos is recorded in `docs/performance/` for the
  release, not in CI.
- **Isolation.** Reset singleton methods, registries and shared state in
  `after` blocks (`AGENTS.md`); per-build state lives in
  `site.imgflow_components` and is reset in `:after_reset`.
- **Tags.** `:unit` for fast specs; `:slow` for real builds; `:external` for
  real exiftool, jekyll-leaflet and jekyll-client-search (never required for
  `rake ci`).

### Definition of done (every WP)

- [ ] `rake ci` (RuboCop + non-slow specs) green; relevant `:slow` specs green
  locally with a real provider; coverage not reduced; no skipped-without-reason
  specs.
- [ ] Style per `AGENTS.md`: frozen string literals, double quotes, line ≤ 100,
  methods ≤ 65 lines, cyclomatic ≤ 12, no `puts` (use `Jekyll.logger`), no
  `rescue Exception`, no `eval`/`send` with user input, no new comments unless
  asked, no config weakened to pass RuboCop.
- [ ] Semgrep (pre-commit hook) clean; `rake bundler_audit` clean if gems
  changed; `/security-review` run on the WP's diff for WP3, WP5, WP7, WP9.
- [ ] Docs updated in the same change; CHANGELOG "Unreleased" entry; markdownlint
  clean; `rake interface` regenerated whenever config keys, tags or filters
  change.
- [ ] Manual verification recorded for UI behavior (browser: keyboard, modal,
  narrow viewport) — type checks and tests do not prove the templates work.
- [ ] Behavior-preserving WPs (1a, 1b, 2): the pre-existing specs pass
  **unmodified**.

### Risks and mitigations

| Risk | Mitigation |
| --- | --- |
| Seam change regresses website-image behavior | Characterization tests first; defaults preserve signatures; gallery inert unless enabled; PRs small |
| Probes invalidate the design (e.g. generator-created documents or the layout copy) | WP0 before any build; documented fallback for each |
| Large galleries make builds slow | Digest memoization, batch metadata, counters in tests, documented cache transport, later parallel pre-warm |
| Location names leak where a photo was taken | Separate opt-in (default off), `level` bound (default country), folder opt-out, names only, tests that nothing appears when disabled, prominent docs |
| exiftool geolocation missing/old, or wrong country near borders | Version probe, one warning + skip, nearest-place caveat documented, photographer tags win |
| Privacy leaks (GPS in variants, index or map) | Opt-in, rounding, folder opt-out, strip check, index exclusion tests, prominent docs |
| Optional dependencies break on version drift (exiftool, jekyll-leaflet) | Lazy load, availability checks, one warning, version notes in docs, `:external` specs |
| Generated items pollute site menus / sitemaps / search | photos live in a collection (not `site.pages`); `gallery: true`, `sitemap: false`; `include_pages` is the site's choice |
| Coupling to jekyll-client-search's index contract | pinned contract fixtures; no runtime dependency; passthrough injection mirrors the proven jekyll-documents code |
| `GemLayout` depends on Jekyll `Layout` internals | probe on 4.0 and 4.x, a render spec on CI, fallback to copy-if-absent; users who eject own their copy |
| Photo `content`/`excerpt` evaluated as Liquid (hostile file names/EXIF) | `render_with_liquid: false`, marker stripping, hostile-name specs |
| Interface/VS Code parity breaks | Regenerate `interface.yml` in the same PR; sync note in release checklist |

## Plan review (2026-12-17)

**Verdict: sound, with the corrections below applied.** The structure follows
Jekyll's own extension points (a generator creating collection documents and
virtual pages; layouts, includes and Liquid for rendering; the Markdown converter
for sidecars; Liquid filters; hooks), reuses the proven engine and the sibling
plugins' patterns, keeps every heavy feature optional and behind an off-by-default
switch, and spikes the risky unknowns before building.

### Verified against real Jekyll 4.4.1 (throw-away site)

| Question | Result |
| --- | --- |
| Can a generator create output documents with no file on disk? | Yes (`Jekyll::Document` with a virtual path in a collection with `output: true`), and `site.gallery` works in Liquid |
| Is the collection config order important? | **Yes** — set `site.config["collections"][label]` before `Collection.new`, otherwise nothing is written |
| Does `Document#date` default to build time? | Yes — set it explicitly |
| Are hostile titles/content evaluated as Liquid? | No — `render_with_liquid: false`, and the layout applies the `escape` filter to titles |
| Can gem layouts and includes work without copying files? | **Yes** — a `GemLayout` registered into `site.layouts` in `:post_read` and the gem include directory appended to `site.includes_load_paths` in `:after_init`; a user layout/include of the same name takes precedence |
| `PageWithoutAFile` folder pages with a gem layout | Yes |
| exiftool offline geolocation | Works on 13.68 (see Location); needs a distance guard |

### Changes made because of the review

1. Layouts: in-memory registration instead of copying files into the user's
   source (less surprising, no stale copies).
2. Collection creation order and explicit `date` recorded as hard requirements.
3. Location: corrected the population claim, added the distance guard and the
   village/open-sea/border caveats, and documented what `city` really means.
4. WP3 should be built as a **walking skeleton first** (one folder, one photo,
   hard-coded sizes, real build) before the breadth work: tree + sidecar + slugs,
   then layouts + modal. Every later WP builds on that skeleton, and probes 1–3
   gate it.

### Remaining concerns (tracked, not blockers)

- **WP2 (second image root) is the riskiest change**: it touches six
  `Config.new` call sites and the manifest. Make WP2's characterization tests and
  the single-root regression run first; if the scoped-config seam turns out larger
  than estimated, stop and reconsider before WP3.
- **Large folders**: a folder with thousands of photos renders thousands of
  tiles on one page. `loading="lazy"` and `decoding="async"` on tiles are in scope
  for WP3; pagination is deferred (listed in the deferred items).
- **First-build cost**: three AVIF variants per photo, all generated on the first
  build because every photo page references them. The cache makes later builds
  cheap; document the one-off cost and show how to limit it (`formats`, `sizes`).
- **Accessibility**: every `<img>` needs meaningful `alt` text (file name or
  caption when no EXIF title), keyboard operation and focus handling in the
  modal, visible focus styles, and prev/next links reachable without JavaScript.
  Add to the WP3 definition of done and the `templates_spec`.
- **Jekyll-internal reliance** (`GemLayout`, collection metadata timing): covered
  by probes and a CI render spec; each has a documented fallback.
- **Upstream check**: confirm whether `jekyll-documents`' `ensure_collection`
  ordering is a latent bug (see Data contract).

## Documentation and release checklist

Per `AGENTS.md`, documentation must describe what ships: `README.md` (feature +
config), a new `docs/usage/gallery.md`, `docs/installation.md` (config
reference), `docs/ARCHITECTURE.md` (second root, file tree, flow),
`docs/providers.md` and `docs/docker.md` (gallery needs a CLI provider),
`CHANGELOG.md`, regenerated `interface.yml`, and a sync note for
`jekyll-imgflow-vscode`. Release scope: additive → **minor** versions 1.1.0
(core), 1.2.0 (information, search, GPS links, location tags, date pages), 1.3.0 (map,
places pages), each
with `enabled: false` default behavior unchanged.

Naming clash: the built-in preset `gallery`
(`lib/jekyll-imgflow/presets/gallery.yml`: 400px, avif/webp/jpg, Q80) is a plain
size preset for `{% imgflow preset:gallery %}` and is unrelated to this module
and to the `imgflow.gallery` config key. Document the difference prominently;
renaming the preset would be a breaking change.

## Open questions

- **Folder pages in search:** rely on `include_pages: true`, or propose the small
  per-document `search: false` opt-out upstream in jekyll-client-search?
- **Filter vs tag for `gallery_image`:** filter (proposed; composable with
  `relative_url`/`escape`, uses the filter instance's `@context`) vs a tag, which
  is what jekyll-documents prefers (`{% document_icon doc %}`) because filters
  receive no context argument.
- **Folder names:** `originals_gallery` / `optimized_gallery` under
  `assets/images/` (proposed) vs an underscore root such as `_gallery`.
- **Sidecar name:** `_index.md` (proposed) vs `_album.md`.
- **Thumbnails:** server-side square crop (preferred, pending probe 1) vs
  short-side resize + CSS `object-fit: cover`.
- **Modal navigation:** page navigation with `#big` (proposed) vs in-overlay
  image swapping.
- **Location level default:** `country` (proposed, coarsest) vs `region`; and
  `max_distance_km` default 50 (proposed) vs stricter/looser.
- **Place source order:** photographer-written tags first, then exiftool
  geolocation (proposed) vs geolocation only (simpler, but ignores deliberate
  tags).
- **GPS precision default:** 3 decimals (≈110 m, proposed) vs full precision.
- **Undated photos:** omit from date pages (proposed) vs an opt-in "undated"
  bucket.
- **exiftool in CI:** add `exiftool_vendored` as a development/test-only gem so
  EXIF specs run in CI, or keep them local/`:external`?
- **Map renderer:** jekyll-leaflet only (decided as the optional renderer) vs
  also shipping a minimal Leaflet fallback if clustering is needed.
- Deferred, not scheduled: select-an-area listing on the map, per-folder maps,
  keyword/camera pages, `hidden` folders, per-photo captions, HEIC input,
  parallel pre-warming.
