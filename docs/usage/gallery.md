# Folder gallery

The gallery turns a folder tree of photos into browsable pages: folder pages
with thumbnails, a photo page with a larger view and downloads, a full-size
modal, previous/next navigation and a breadcrumb. It is meant for photo
collections that are kept apart from the photos used on the rest of the site.

It reuses the ImgFlow engine — providers, quality defaults, cache directory,
manifest and usage-driven publication — so only the gallery-specific settings
live under `imgflow.gallery`. It is **off by default**.

## Requirements

- A **local image tool**: sharp, libvips or ImageMagick. The gallery uses the same
  provider as the rest of the site, and the HTTP providers (imgproxy, Weserv, Flyimg)
  do not work for it: they fetch originals from your site's URL, and gallery originals
  are never published. libvips older than 8.15 also drops the colour profile. See
  [Providers](../providers.md).
- Optional: `exiftool`, only for camera information, date pages, GPS links and
  offline place names (`exif`/`dates`/`gps`/`location`).
- The usual viewport tag in your site's base layout, or phones show the desktop layout:
  `<meta name="viewport" content="width=device-width, initial-scale=1">`

## Quick start

```yaml
# _config.yml
imgflow:
  gallery:
    enabled: true
```

Put photos below `assets/images/originals_gallery/`, then build:

```text
assets/images/originals_gallery/
├── Lonely.jpg
├── Japan/
│   ├── _index.md          # optional: title, cover and introduction
│   ├── Tokyo.jpg
│   └── Kyoto/
│       ├── IMG_2.jpg
│       └── IMG_10.jpg
```

Generated images are rotated upright according to their EXIF orientation and carry no
EXIF metadata, so GPS positions are not published. ImageMagick and libvips 8.15+
keep the colour profile.

The gallery is served at `/gallery/`. Add a link to it from your own
navigation; no menu is generated.

## What is generated

| URL | Content |
| --- | --- |
| `/gallery/` | Sub-folders first (cover thumbnail, name, number of photos including sub-folders), then the photos of the folder |
| `/gallery/japan/` | The same for a sub-folder, with the sidecar title and introduction |
| `/gallery/japan/kyoto/img_2/` | The photo: 512 px view and a click-to-open modal with the 2000 px image. To the right of it a download icon with one link per size (`120px`, `512px`, `2000px`), then the camera information when `exif` is on. Below it a film roll of the folder's photos |

Photos in a folder are sorted by name, naturally and case-insensitively
(`IMG_2` before `IMG_10`). Hidden entries, entries starting with `_`,
symlinks, unsupported files and folders without photos are ignored.

Only the images the pages actually reference are generated and published. The
originals are never copied to `_site`.

## Configuration

All keys are optional.

```yaml
imgflow:
  gallery:
    enabled: true
    url: /gallery                              # where the gallery is served
    title: Gallery                             # title of the gallery root page; default: "Gallery" in the site's language
    collection: gallery                        # photos are documents in site.gallery
    layout: default                            # layout the gallery layouts extend; null = none
    originals: assets/images/originals_gallery
    output: assets/images/optimized_gallery
    sizes: { thumb: 120, view: 512, big: 2000 }
    quality: 85                                # or { thumb: 60, view: 75, big: 80 }
    format: avif                               # avif | webp | jpg | png
    sitemap: false                             # true = allow generated pages in jekyll-sitemap
    exif: false                                # true = show camera information (needs exiftool)
    search: true                               # false = keep the gallery out of the site search
    roll: 5                                    # film roll frames visible on each side of the photo; 0 = no roll
    jobs: 4                                    # images generated at once; default: half the CPU cores
    gps: { enabled: false, links: [openstreetmap, google], precision: 3 }
    location: { enabled: false, level: country, max_distance_km: 50 }
    dates: { enabled: false, path: dates }
    places: { enabled: false, path: places }
    map: { enabled: false, path: map }
```

- **Sizes.** Every size keeps the photo's ratio and fits the photo within a *size ×
  size* box; photos are never enlarged. Tiles and the film roll show the whole photo
  inside a square frame. For sharper tiles on high-density screens, raise `thumb` (for
  example to 240). Sizes must satisfy `thumb <= view <= big`. For a small original two
  sizes can be the same picture; it is then offered for download once.
- **Quality.** A number, or a map per size. Without it the gallery uses the
  main `imgflow.quality`.
- **Everything else is inherited** from the main `imgflow` settings: the image
  provider (`backend_priority`) and the cache directory, see
  [Requirements](#requirements).
- **Roll.** The film roll shows this many frames on each side of the current photo,
  which sits in the middle. As many again are kept off-screen so you can scroll a bit
  further; the page's size does not grow with the folder. On narrow screens frames stop
  shrinking at 3.5 rem, so fewer are visible. `0` turns the roll off.
- **Exif.** Off by default. When `true`, photo pages list camera, lens, focal length,
  aperture, shutter, ISO and the date taken, read with the `exiftool` command line tool
  (`brew install exiftool`). The camera panel uses only those whitelisted fields;
  coordinates are read only for the opt-in GPS/location/map features and are never
  shown by the camera panel. The original files are not modified. If `exiftool` is
  missing the build warns and the pages simply show no camera information. One
  `exiftool` process reads all new and changed photos; the extracted data (camera
  fields, date taken, keywords, and — when enabled — GPS and place names) is kept in
  the persistent manifest (`.cache/imgflow/imgflow-manifest.json`), so it survives
  builds and is only re-read when a photo changes or a feature is switched on.
- **Jobs.** Before rendering, missing images are generated this many at a time. The
  tools use several threads themselves, so more than half the CPU cores rarely helps.
  `1` generates each image only when a page asks for it. With custom layouts that
  leave a size out, images of that size are still generated into the cache, but never
  published.
- **GPS.** Off by default. When `enabled`, the photo page shows one plain link per
  provider in `links` (`openstreetmap`, `google`); coordinates are rounded to
  `precision` decimals (`null` = full precision). GPS is never added to the search
  text.
- **Location.** Off by default. When `enabled`, a place name is derived from the
  photographer's own `Country`/`State`/`City` tags first, else from exiftool's
  offline geolocation (`-api geolocation`), dropping a match further away than
  `max_distance_km`. `level` (`country` | `region` | `city`) bounds what is
  published. Requires `exif: true`.
- **Dates.** Off by default. When `enabled`, year and month pages are built under
  `dates.path` from the date taken. Needs `exiftool`.
- **Places.** Off by default. When `enabled`, place pages are built under
  `places.path` (countries, then regions/cities per `location.level`). Requires
  `location.enabled`.
- **Map.** Off by default. When `enabled`, a `<map.path>.geojson` file is written
  under the gallery URL and a map page is generated when `jekyll-leaflet` is loaded
  (otherwise the build warns and skips the page). Requires `gps.enabled`.
- A folder sidecar `gps: false` suppresses GPS links, place names and map points
  for the photos in that folder tree.
- **Directories** must be inside the site and must not nest with each other or
  with `imgflow.originals`, `imgflow.output` or `imgflow.cache_dir`.
- The `gallery` block cannot be taken from `shared_images_configs`.

The existing built-in preset `gallery` (`{% imgflow … preset:gallery %}`) is an
unrelated size preset and is not affected.

## Folder introduction and cover

Place an `_index.md` in any gallery folder (the underscore keeps Jekyll from
treating it as a page):

```markdown
---
title: Japan trip
cover: Kyoto/IMG_10.jpg
---
Two weeks in **Japan**, spring 2024.
```

- `title` replaces the folder name on the folder page, in breadcrumbs and in
  search.
- `cover` is a path *inside that folder* (it may point into a sub-folder). Without
  it the folder's first photo is used, or the first photo found below it.
- The Markdown body is converted to HTML and shown above the tiles. Liquid in
  it is **not** evaluated.

## Language

The gallery is in the site's language: set `lang` in `_config.yml`. Arabic,
Chinese (simplified), Danish, English, French, German, Hindi and Spanish are
included; other languages show English until you add them. The buttons of the
image viewer, which any page can use, follow the page's own `lang` first.

```yaml
lang: da
```

`imgflow.labels` changes the texts. Give one set for the whole site, or one set
per language. Texts you leave out keep the included translation:

```yaml
imgflow:
  labels:
    da:
      dates: Efter dato
    nl:
      taken: Genomen op
      date: "%{day} %{month} %{year}"
```

The keys are in
[`locales/en.yml`](../../lib/jekyll-imgflow/locales/en.yml). `month_1` to
`month_12` are the months as written inside a date. Addresses such as
`/gallery/dates/` do not follow the language; set them with `dates.path`,
`places.path` and `map.path`.

## Customizing the templates

The gallery ships two layouts and a few includes. They are loaded from the gem —
nothing is copied into your site. To change one, create a file of the same name
in your site; it always wins:

| File | Used for |
| --- | --- |
| `_layouts/imgflow_gallery_folder.html` | Folder pages |
| `_layouts/imgflow_gallery_photo.html` | Photo pages |
| `_layouts/imgflow_gallery_map.html` | Map page (needs jekyll-leaflet) |
| `_includes/imgflow_gallery_style.html` | The inline CSS |
| `_includes/imgflow_gallery_breadcrumb.html` | Breadcrumb |
| `_includes/imgflow_gallery_tile.html` | One photo tile |
| `_includes/imgflow_gallery_download.html` | Download icon and size links |
| `_includes/imgflow_gallery_exif.html` | Camera information list |
| `_includes/imgflow_gallery_place.html` | Place name (linked to the places pages) |
| `_includes/imgflow_gallery_gps.html` | Map links |
| `_includes/imgflow_gallery_roll.html` | Film roll |
| `_includes/imgflow_gallery_search.html` | Empty hook, see [Search](#search) |
| `_includes/imgflow_gallery_photo_extra.html` | Empty hook below the photo |

Images are produced by the `gallery_image` Liquid filter:

```liquid
<img src="{{ page.photo | gallery_image: 'view' | relative_url }}"
     width="{{ page.photo.variants.view.width }}"
     height="{{ page.photo.variants.view.height }}"
     alt="{{ page.title | escape }}">
```

It takes the photo hash from the page data and a size (`thumb`, `view`, `big`),
generates the file if needed, registers it for publication and returns its URL
path. Two more filters give the gallery's own texts in the site's language:
`{{ "taken" | gallery_text | escape }}` and `{{ page.photo.date | gallery_date }}`,
which is HTML with links to the date pages when those exist. Entries in
`page.photo.exif` have a translated `label` and a fixed `key`, such as `camera`.

Always `escape` file names and titles in your own templates: they come
from the file system.

### Look

The default styling is plain CSS in `imgflow_gallery_style.html`, modelled on the
default theme of [Piwigo](https://piwigo.org/): a white page, a dark breadcrumb bar,
plain black links and an orange accent. A folder is drawn as a closed book (spine, page
edges, the cover photo on the front) and photos sit in a black frame with soft rounded
corners. Re-colour it from your own CSS through the variables on `.imgflow-gallery`
(`--imgflow-bg`, `--imgflow-text`, `--imgflow-muted`, `--imgflow-soft`,
`--imgflow-line`, `--imgflow-bar`, `--imgflow-bar-text`, `--imgflow-accent`), or
override the include. A book cover uses the `view` size of the folder's cover photo,
cropped from the centre to fill the book.

The photo page puts the image on the left and a column on the right (below it on a
narrow screen). The film roll is a dark strip with sprocket holes: a horizontally
scrollable row of thumbnails of the folder's photos, the current one in the middle
in an orange frame. After you pick another frame the new page starts the strip where
you left it and glides it to the new frame (the position is kept per folder in
`sessionStorage`; with reduced motion it jumps instead). Its thumbnails are the same
files the folder page uses, so they are generated once.

### Page data

Folder pages (`gallery_kind: folder`) have `title`, `breadcrumbs` (a list of
`title`/`url` for the ancestors), `intro_html`, `folders` (each with `title`,
`url`, `count` and `cover`) and `photos`.

Photo pages are documents of the gallery collection (`gallery_kind: photo`) with
`title`, `date` (the file's modification time), `categories` (the folder names),
`photo`, `breadcrumbs`, `roll`, `roll_side`, `previous_photo`, `next_photo` (same folder
only) and `icon_url` (the thumbnail). With metadata enabled the document also carries
`tags` (keywords, camera, lens, year, and the place names) and `places` (links to the
places pages). `photo` has `name`, `path`, `url`, `variants` (`thumb`, `view`, `big`
with `width` and `height`), and when enabled `exif` (a list of `label`/`value` pairs),
`date` (`text`, `day`, `month`, `month_title`, `year`, and `month_url`/`year_url` when
date pages exist), `gps` (`lat`, `lon`, `links`) and `place` (`country`,
`country_code`, `region`, `city` limited to `location.level`, and `text` like
"Kyoto, Japan"). `roll` is the part of the folder around the current photo,
in order and in the same shape as `photo` (up to twice `roll_side` on each side, the
current photo included; empty when the roll is off); `roll_side` is the `roll` setting.

`previous_photo`/`next_photo` are named that way because `page.next` and
`page.previous` are methods Jekyll defines on collection documents and would
shadow front matter keys.

Every generated page has `gallery: true` and, unless `sitemap: true`,
`sitemap: false`. It also sets `hide_hero: true` (the bulma-clean-theme opt-out),
and the shipped layouts set `title_heading: false` (jekyll-theme-flow), so a
theme does not render a second page title above the gallery's own heading. Photo documents use `render_with_liquid: false`, so file
names are never evaluated as Liquid.

## Modal and navigation

Clicking the photo opens the `big` image in the ImgFlow modal. When the photo
has neighbours in its folder the modal shows previous/next buttons and reacts to
the arrow keys; they open the neighbouring photo page with the modal already
open (`#big`). On the photo page itself the arrow keys move between photos too.

## Search

With [jekyll-client-search](https://github.com/gundestrup/jekyll-client-search)
in the site, the gallery is searchable without any configuration: posts stay
searched, pictures and albums are added, and each result is labelled
**Picture**, **Album**, **Article** or **Page** in the site's language (this needs
jekyll-client-search 0.6.0 or newer; rename them with its `type_labels`).

ImgFlow does this while the configuration is read, when the plugin is listed in
`plugins`, loaded from the Gemfile or configured with `client_search`:

- the gallery collection is added to `client_search.collections`;
- the thumbnail becomes the result's icon (`icon_url` in `passthrough_fields`
  and as `icon_field`);
- albums are indexed even without `include_pages`, with their cover;
- pictures and gallery pages are kept out of related articles
  (`search_related: false`), so they are neither compared nor embedded for them.

A picture is found by its file name, its folder names and, with `exif: true`,
camera, lens, year, keywords and place names. An album is found by its title:
the folder name, or `title:` in the folder's `_index.md`. Search matches the
start of a word, so give a folder such as `summer2008` the title "Summer 2008"
to find it by either word.

Opt out with:

```yaml
imgflow:
  gallery:
    search: false
```

With an older jekyll-client-search and related articles on, ImgFlow leaves the
gallery out and says so, because every picture would be compared with every
document. The semantic search engine embeds every picture for its own search.

To show the search form on gallery pages,
override `_includes/imgflow_gallery_search.html` and put the plugin's tag there.
ImgFlow has no dependency on the plugin and ships no search code.

## GPS links

With `gps.enabled: true` the photo page shows plain outbound links to
OpenStreetMap and/or Google Maps (`links`), rounded to `precision` decimals. No
embed, no API key and no request to a map provider until the visitor clicks; the
links carry `rel="noopener noreferrer"`. Coordinates are never part of the search
text. Publishing coordinates often reveals a home address — keep the switch off
unless you want them public.

## Location tags

With `location.enabled: true` (requires `exif: true`) a photo's place is derived
offline — the photographer's `Country`/`State`/`City` tags first, else exiftool's
offline geolocation, dropping a match further away than `max_distance_km`. Only
names are published, bounded by `level` (`country` by default); the photo page
shows "Kyoto, Japan" and the names become search tags. A folder sidecar
`gps: false` hides location data for that folder tree.

## Date pages

With `dates.enabled: true` the generator builds `/gallery/dates/` (years),
`/gallery/dates/2024/` (months as tiles plus the year's photos) and
`/gallery/dates/2024/06/` from the date taken (sorted by date, then name; photos
without a date are left out). The pages reuse the folder layout; the photo page
links "Taken: 14 June 2024" to the year and month pages.

## Places pages

With `places.enabled: true` (requires `location.enabled`) the generator builds
`/gallery/places/` (countries), `/gallery/places/japan/` (its photos and, when
`location.level` is finer, region tiles) and so on down to cities. The photo page
links the place names to these pages.

## Map page

With `map.enabled: true` (requires `gps.enabled`) the generator writes
`/gallery/map.geojson` (a FeatureCollection with one point per geotagged photo;
`popupContent` is HTML-escaped, `href` links the photo page) and — when
[jekyll-leaflet](https://github.com/davidjvitale/jekyll-leaflet) is loaded — the
map page at `/gallery/map/` using the `{% leaflet_geojson %}` tag. Without the
plugin the build warns and skips the page. jekyll-leaflet 0.2.1 loads Leaflet
1.6.0 and esri-leaflet from unpkg in the visitor's browser and uses the
OpenStreetMap Mapnik tiles by default, so a map page is a third-party-request
and privacy choice as well as a build choice. The shipped layout assumes
`/gallery/map.geojson`; override `_layouts/imgflow_gallery_map.html` when you
change `url` or `map.path`.

## Tags, excerpt and search

With `exif: true` the photo document gets `tags` (keywords, camera, lens, year,
and the place names when location tags are enabled), a richer `excerpt`
("Japan / Kyoto · 14 June 2024 · Canon EOS R5") and searchable `content`
including camera, lens and keywords — never GPS.

## site.data

The gallery root's content is exposed read-only as
`site.data["imgflow_gallery"]`: `title`, `url`, `folders` (each with `title`,
`url`, `count`, `cover`) and `photos` (the same summary shape as the folder
page). Photos are also available as `site.gallery`.

## Metadata cache

Extracted metadata (camera fields, date taken, keywords, GPS and place names) is
stored in the persistent manifest entry of each original
(`.cache/imgflow/imgflow-manifest.json`), keyed by the file's mtime, size and the
requested field list. One `exiftool` process reads only new and changed photos;
unchanged photos are never re-read. `rake imgflow:clean` removes the manifest and
the next build reads the metadata again.

## Build caching

Rendering thousands of photo pages takes minutes, so an unchanged gallery page is
skipped and the file already in the destination is kept. Your own pages and posts
always render. Each gallery page has a fingerprint, kept in the manifest, of
everything it can show: its own data, the configuration, the environment, the
template and plugin sources, `_data`, and the address and front matter of your other
pages (menus and listings show those).

- **Adding one photo** re-renders about six gallery pages: its own page, the folder
  and its parent folders (counts and tiles), and the neighbouring photo pages.
- **Editing the text of a post** re-renders no gallery pages, unless the layout around
  them prints post texts or excerpts.
- **Changing front matter, `_data`, a template, a plugin or the configuration**
  re-renders every gallery page.
- **Switching between development and production** re-renders every gallery page,
  because templates can differ by environment. Images and metadata are reused.
- **Time passing** changes nothing by itself. A layout that prints the year is updated
  at New Year, and a future-dated post when its date arrives. A layout that prints the
  full build time makes every gallery page render on every build.

Deleting or moving a photo also removes its manifest entry and generated files right
away. If a Ruby plugin of your own puts other content into gallery pages (post texts,
files outside the site, the time of day), delete `_site` to render them all again.

## Ejecting the templates

`rake imgflow:install_gallery_templates` copies the gallery layouts and includes
into your site's `_layouts/` and `_includes/`; existing copies are kept unless you
pass `overwrite=true` (`rake 'imgflow:install_gallery_templates[true]'`).

## Cleaning

Generated gallery files are cache: `rake imgflow:clean` removes
`imgflow.gallery.output` together with the main output and cache directory, and
they are regenerated on the next build. Deleting or moving a photo removes its
pages, its manifest entry and its generated files on the next build.

## Limits

- All photos of a folder are rendered on one folder page (tiles are lazy-loaded); there
  is no pagination. Very large folders (thousands of photos) make that page heavy; split
  them into sub-folders.
- The first build generates three variants per photo, which takes time for large
  collections: minutes to hours, depending on the tool. For AVIF, ImageMagick was
  several times faster than sharp in our tests; see `backend_priority`. Later builds
  reuse the cache. Progress is saved every few seconds while images are generated ahead
  of rendering, so a build that is broken off (interrupted, killed or crashed) continues
  where it stopped. With `jobs: 1`, images are made while pages render and are saved
  when the build ends. Changing the image
  tool is the exception: it deletes the cache and starts over.
- **Wrong rotation tags.** Photos are shown as their EXIF orientation says, like a
  browser shows the original. Some older software rotated the pixels and left the tag,
  which turns such a photo sideways. A camera stores sideways pixels as landscape, so a
  portrait-shaped file that asks for a quarter turn is suspect. This lists them:
  `exiftool -r -if '$Orientation# >= 5 and $ImageHeight > $ImageWidth' -p '$Directory/$FileName' assets/images/originals_gallery`.
  Look before changing anything, then add `-Orientation#=1` to reset the tag.
- A rotated WebP original gets `width`/`height` attributes that ignore the rotation.
- The shipped map layout assumes `/gallery/map.geojson`; override
  `_layouts/imgflow_gallery_map.html` when you change `gallery.url` or `map.path`.
- Selecting photos inside a map area, per-folder maps, keyword/camera pages,
  hidden folders, per-photo captions and HEIC input are deferred; see
  `README.todo.gallery.md`.
