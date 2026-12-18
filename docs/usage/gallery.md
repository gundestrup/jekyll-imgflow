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
  are never published. See [Providers](../providers.md).
- Optional: `exiftool`, only for camera information (`exif: true`).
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
    title: Gallery                             # title of the gallery root page
    collection: gallery                        # photos are documents in site.gallery
    layout: default                            # layout the gallery layouts extend; null = none
    originals: assets/images/originals_gallery
    output: assets/images/optimized_gallery
    sizes: { thumb: 120, view: 512, big: 2000 }
    quality: 85                                # or { thumb: 60, view: 75, big: 80 }
    format: avif                               # avif | webp | jpg | png
    sitemap: false                             # true = leave generated pages in jekyll-sitemap
    exif: false                                # true = show camera information (needs exiftool)
    roll: 5                                    # film roll frames visible on each side of the photo; 0 = no roll
```

- **Sizes.** `thumb` is a square cropped from the centre of the photo (never
  larger than the photo's shorter side). `view` and `big` fit the photo within a
  *size × size* box and are never enlarged. Sizes must satisfy
  `thumb <= view <= big`.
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
  (`brew install exiftool`). Only those fields are read: GPS and every other tag never
  reach a page, and the original files are not modified. If `exiftool` is missing the
  build warns and the pages simply show no camera information. One `exiftool` process
  reads all photos.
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

## Customizing the templates

The gallery ships two layouts and a few includes. They are loaded from the gem —
nothing is copied into your site. To change one, create a file of the same name
in your site; it always wins:

| File | Used for |
| --- | --- |
| `_layouts/imgflow_gallery_folder.html` | Folder pages |
| `_layouts/imgflow_gallery_photo.html` | Photo pages |
| `_includes/imgflow_gallery_style.html` | The inline CSS |
| `_includes/imgflow_gallery_breadcrumb.html` | Breadcrumb |
| `_includes/imgflow_gallery_tile.html` | One photo tile |
| `_includes/imgflow_gallery_download.html` | Download icon and size links |
| `_includes/imgflow_gallery_exif.html` | Camera information list |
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
path. Always `escape` file names and titles in your own templates: they come
from the file system.

### Look

The default styling is plain CSS in `imgflow_gallery_style.html`, modelled on the
default theme of [Piwigo](https://piwigo.org/): a white page, a dark breadcrumb bar,
plain black links and an orange accent. A folder is drawn as a closed book (spine, page
edges, the cover photo on the front) and photos sit in a black frame with soft rounded
corners. Re-colour it from your own CSS through the variables on `.imgflow-gallery`
(`--imgflow-bg`, `--imgflow-text`, `--imgflow-muted`, `--imgflow-soft`,
`--imgflow-line`, `--imgflow-bar`, `--imgflow-bar-text`, `--imgflow-accent`), or
override the include. The book cover is portrait and the thumbnail is square, so the
cover photo is cropped from the centre.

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
only) and `icon_url` (the thumbnail). `photo` has `name`, `path`, `url`, `variants`
(`thumb`, `view`, `big` with `width` and `height`) and, with `exif: true`, `exif`: a
list of `label`/`value` pairs. `roll` is the part of the folder around the current photo,
in order and in the same shape as `photo` (up to twice `roll_side` on each side, the
current photo included; empty when the roll is off); `roll_side` is the `roll` setting.

`previous_photo`/`next_photo` are named that way because `page.next` and
`page.previous` are methods Jekyll defines on collection documents and would
shadow front matter keys.

Every generated page has `gallery: true` and, unless `sitemap: true`,
`sitemap: false`. Photo documents use `render_with_liquid: false`, so file
names are never evaluated as Liquid.

## Modal and navigation

Clicking the photo opens the `big` image in the ImgFlow modal. When the photo
has neighbours in its folder the modal shows previous/next buttons and reacts to
the arrow keys; they open the neighbouring photo page with the modal already
open (`#big`). On the photo page itself the arrow keys move between photos too.

## Search

Photos are documents in the `gallery` collection, so they can be indexed by
[jekyll-client-search](https://github.com/gundestrup/jekyll-client-search) like
posts:

```yaml
client_search:
  collections: [posts, gallery]
```

Each photo carries `title`, `categories` (its folder path), an `excerpt` and
the thumbnail as `icon_url`; ImgFlow adds `icon_url` to the plugin's
`passthrough_fields` automatically. To show the search form on gallery pages,
override `_includes/imgflow_gallery_search.html` and put the plugin's tag there.
ImgFlow has no dependency on the plugin and ships no search code.

## Cleaning

Generated gallery files are cache: `rake imgflow:clean` removes
`imgflow.gallery.output` together with the main output and cache directory, and
they are regenerated on the next build. Deleting a photo removes its pages
immediately; its old generated files stay in the output directory (unpublished)
until you clean.

## Limits

- All photos of a folder are rendered on one folder page (tiles are lazy-loaded); there
  is no pagination. Very large folders (thousands of photos) make that page heavy; split
  them into sub-folders.
- The first build generates three variants per photo, which takes time for large
  collections: with the sharp command line tool, 200 photos took more than ten minutes.
  Later builds reuse the cache.
- With `exif: true` the camera information is read again on every build.
- EXIF orientation: the view and big sizes use the orientation-corrected
  dimensions, but rotating the pixels is up to the image provider. Check your
  provider with a portrait phone photo.
- GPS links, date pages, places and a map are planned
  but not part of this release; see `README.todo.gallery.md`.
