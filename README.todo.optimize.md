# README TODO — Render cache & build optimization

Observations from the 2026-12-21 gundestrup.dk dev-server investigation
(2,627 HTML pages, 70 MB HTML, 2,342 gallery photos). The core issue is
`RenderCache` in `lib/jekyll-imgflow/render_cache.rb` and its persistence in
`lib/jekyll-imgflow/hooks.rb`. Related findings for `jekyll-fingerprint-flow`
and the Flow theme toolchain are noted separately at the bottom.

✅ 2026-12-22 — **Stale pages fixed.** The cache covered every page of the site but
missed `jekyll.environment`, `_data`, includes that are not HTML, `include_relative`,
other pages' addresses, tags, descriptions and text, and a second destination.
Now only gallery pages are skipped, and their fingerprint covers what the templates
around them can read (`TemplateUsage`). The notes below describe the older behaviour
where they say "every page" or "the whole site": read "every gallery page".

## Observed behaviour

- A no-change build is fast once the render cache is warm (render cache
  skips unchanged pages; ImgFlow does no image work).
- A **theme template/include/plugin change** invalidates the whole site:
  `RenderCache.source_digest` hashes the site's `_layouts`, `_includes`,
  `_plugins`, the `jekyll-imgflow` source, and the theme's `_layouts`,
  `_includes` and `lib`. A single edited include re-renders all 2,627 pages.
  (Theme `_sass` is not included in the digest, so SCSS-only changes do not
  invalidate pages.)
- A **nav change** invalidates the whole site: `RenderCache.index_digest`
  hashes every page's title/url/nav_order/parent/nav_exclude/icon/date/excerpt
  (everything except gallery documents). Adding a nav link changes the digest
  for every page; that is correct because the nav is rendered on every page.
- A **config change for build-output-only settings** also invalidates the
  whole site: `RenderCache.config_digest` hashes all config keys except
  `VOLATILE_CONFIG`. Disabling `fingerprint_flow` / `purgecss` in
  `_config_dev.yml` therefore invalidates a production-built cache (and vice
  versa), even though those settings only affect post-write output.
- A full render after invalidation took ~12–13 minutes of CPU-bound Liquid
  rendering on gundestrup.dk (no fingerprinting/PurgeCSS, no image
  recompression). Most of the pages are generated gallery pages/photo
  documents, so gallery-heavy sites pay the full render cost on any theme
  template change.

## TODO: P1 — separate render inputs from post-write settings

`config_digest` should ignore configuration that only affects post-write
processing or deployment, not rendered page content, so development and
production configs share the render cache. (Since 2026-12-22 the environment itself is
part of the fingerprint, so this only helps builds in the same environment.) Candidates:

- `fingerprint_flow` (post-write URL rewriting),
- `purgecss` (post-write CSS stripping),
- `compress_flow` (post-write sidecars),
- `minify_css` / `minify_js` (standalone asset post-write passes; keep
  `minify_html` in the digest because it changes page output).

Add a spec proving that toggling these keys does not change the context
digest, while changing `flow`, `imgflow`, `client_search`, `sass` (or
`minify_html`) still does.

## TODO: P2 — resumable render cache / safer persistence

Current flow:

1. `RenderCache.decide` runs in `pre_render`, computes the fingerprint and
   stores it in memory in `site.imgflow_components[:render_pending]`.
2. `hooks.rb` saves the manifest at `:site, :post_write` via
   `RenderCache.persist(site)` → `manifest.save`.

The cache cannot simply be written as each fingerprint is decided:

- Jekyll renders all pages into memory before writing files. Saving a
  fingerprint at `pre_render` would mark a page as current even if the build
  is interrupted before its output is written; the next build would skip it
  and keep stale/missing HTML.
- The render cache shares the single ~10 MB `imgflow-manifest.json` with
  image metadata and `used_on` page usage. `reset_page_usage` clears usage at
  build start and rebuilds it during rendering; persisting mid-build could
  record incomplete usage and let cleanup remove needed image variants.

Possible design (if full renders remain frequent):

- separate render-cache store (append-only JSONL, per-page JSON files, or
  SQLite) from the image manifest;
- record a page only after its destination file is written and exists;
- validate the output file on skip (and invalidate if it is missing);
- keep image usage persistence separate/atomic so partial builds never
  prune images.

## TODO: P3 — reduce full-render cost on gallery-heavy sites

- ✅ 2026-12-21 — Profiled on gundestrup.dk (`jekyll build --profile`): the
  gallery's own includes cost ~100 s; the theme's `children_toc.html` cost
  1,381 of the 1,508 render seconds, because on every page without a nav entry
  it filtered all ~5,000 pages and documents. Fix: every gallery page now sets
  `has_toc: false` (`PageData#base`), the theme's own per-page switch. Full
  `rake serve` re-render: 1,669 s → 200 s; a no-change start stayed ~160 s
  until the fixes below (now ~10 s).
- The ~160 s no-change start, first split on 2026-12-21: jekyll-client-search
  generator ~60 s (its own gem), gallery generator ~5 s, read ~3 s, write ~12 s;
  the rest (gem loading, render-cache digests, manifest save) is not yet split.
- ✅ 2026-12-21 — jekyll-client-search's 54 s was its related-articles step
  (embeddings were all cached): vectors re-validated and re-normed per pair.
  Fixed there (`SimilarityMatrix`, identical output, 38 s → 6 s) and the result
  is now kept in Jekyll's disk cache: an unchanged start takes 0.5 s.
- ✅ 2026-12-21 — Jekyll emptied `.jekyll-cache` twice on every start, because
  ImgFlow (`exclude`) and jekyll-theme-flow (`sass.quiet_deps`) changed
  `site.config` after the site was created. Now set before the site exists
  (`DefaultExcludes` via `Configuration#add_default_excludes`; the theme's
  `_config.yml`).
- ✅ 2026-12-22 — Registering images as static files scanned the whole
  `site.static_files` list on every call. `StaticFileRegistrar` now indexes the
  listed paths: publishing 8,653 images of skipped pages took 6.8 s → 0.4 s
  (0.1 s on a quieter machine).
- ✅ 2026-12-22 — Every new process copied all static images into `_site` again.
  A copy with the same size and modification time as its source is now left
  alone (`IdenticalCopies`): 5.75 s → under 0.05 s.
- ✅ 2026-12-22 — No-change `rake serve` start on gundestrup.dk: **10 s** (was
  24.5 s before the two fixes above). What is left: Ruby and Jekyll start-up
  ~2 s, read and generators ~2 s, rendering 203 items ~4 s (mostly post
  excerpts, which jekyll-client-search reads for every post, plus pages that
  print the build time) and the render-cache check ~1 s.
- Images are not re-encoded between development and production: outputs live
  in the source tree and one manifest is shared, so a production build copies
  them (verified 2026-12-21: production start generated nothing). Production
  still re-renders every page, since `url`, `fingerprint_flow` and `purgecss`
  differ (see P1).
- Check whether gallery generated pages can share/cache expensive template
  fragments (breadcrumbs, roll, download links) or reduce includes.
- Consider separating gallery render fingerprints from the image manifest so
  gallery cache entries can be checkpointed independently.
- Keep gallery-generated pages/photo documents `nav_exclude: true` except the
  gallery root, and keep the gallery generator at `priority :high` so the
  root page exists before the theme's `NavGenerator` runs (✅ done 2026-12-21).

## Related observations (other Flow gems, not jekyll-imgflow core)

- `jekyll-fingerprint-flow`: always scans all HTML at post-write (2,627 files
  / 90,474 refs took ~905 s on gundestrup.dk). It has no changed-pages-only
  mode; `UrlTagger#confined_file` calls `File.realpath(@dest)` per reference
  and the HTML scanner is pure Ruby. Optimize by memoizing the destination
  realpath/path resolution, caching resolved files/hashes, and/or skipping
  files with no changed references. `--incremental` does not skip
  post-write hooks.
- `jekyll-minify-flow`: minifies HTML/CSS/JS (minify-html, Lightning CSS,
  Oxc) but does **not** remove unused CSS; PurgeCSS (shipped by
  jekyll-theme-flow) remains the unused-selector pass. In dev, disabling
  PurgeCSS and fingerprinting via `_config_dev.yml` avoids their post-write
  cost; fingerprinting is optional on Cloudflare Workers static assets when
  no immutable cache headers are set (`cache-control: public, max-age=0,
  must-revalidate` + ETag).
- gundestrup.dk production context: `_site` is ~10,563 files, under the
  Cloudflare Workers Free cap of 20,000 static-asset files; `compress_flow`
  stays disabled (Cloudflare Brotli).
