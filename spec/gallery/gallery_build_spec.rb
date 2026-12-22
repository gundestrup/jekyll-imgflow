# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

# Real, in-process Jekyll builds of a small gallery with a real image provider.
# Tagged :slow — run with: bundle exec rspec spec/gallery/gallery_build_spec.rb --tag slow
GALLERY_FIXTURES = File.expand_path("../fixtures/originals", __dir__)

# Stand-ins for jekyll-leaflet's Liquid tags, so the map page can be built
# without the plugin installed.
module GalleryLeafletStubs
  class Map < Liquid::Block
    def render(context) = %(<div class="leaflet-map">#{super}</div>)
  end

  class Geojson < Liquid::Tag
    def render(_context) = %(<div class="leaflet-geojson">#{@markup}</div>)
  end
end

RSpec.describe "Gallery build", :integration, :slow, :system do
  before(:all) do
    @provider_available = TestEnvironment::CLI_PROVIDERS.any? do |provider|
      provider_available_for_test?(provider)
    end
  end

  before { skip "No CLI image provider available" unless @provider_available }

  let(:dir) { Dir.mktmpdir("gallery-build") }
  let(:gallery_dir) { File.join(dir, "assets/images/originals_gallery") }
  let(:dest) { File.join(dir, "_site") }

  after { FileUtils.rm_rf(dir) }

  def add_photo(relative, fixture = "file_example-small.jpg")
    path = File.join(gallery_dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    FileUtils.cp(File.join(GALLERY_FIXTURES, fixture), path)
  end

  def write(relative, content)
    path = File.join(dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def scaffold
    write("_layouts/default.html", "<html><body>{{ content }}</body></html>")
    write("index.md", "---\nlayout: default\n---\nHome\n")
    add_photo("Lonely.jpg", "artificial-large.jpg")
    add_photo("Japan/Kyoto/IMG_10.jpg", "spider_web-large.jpg")
    add_photo("Japan/Kyoto/IMG_2.jpg", "mars-crater-large.jpg")
    add_photo("Japan/Tokyo.jpg")
    write("assets/images/originals_gallery/Japan/_index.md",
          "---\ntitle: Japan trip\ncover: Kyoto/IMG_10.jpg\n---\nIntro **text**.\n")
  end

  def build(gallery: {}, extra: {})
    config = {
      "source" => dir, "destination" => dest, "quiet" => true, "title" => "Gallery test",
      "url" => "http://localhost:4000", "disable_disk_cache" => true,
      "imgflow" => { "gallery" => { "enabled" => true }.merge(gallery) }
    }.merge(extra)
    site = Jekyll::Site.new(Jekyll.configuration(config))
    site.process
    site
  end

  def html(relative)
    File.read(File.join(dest, relative))
  end

  def site_files(pattern)
    Dir.glob(File.join(dest, pattern)).map { |path| path.delete_prefix("#{dest}/") }
  end

  it "shows download links by size, and a film roll only when the folder has several photos" do
    scaffold
    build

    page = html("gallery/japan/kyoto/img_2/index.html")
    expect(page.lines.grep(/download title="Download \d+&times;\d+">\d+px</).size).to eq(3)
    expect(page).to include('class="imgflow-icon-download"')
    roll = page[%r{<nav class="imgflow-roll".*?</nav>}m]
    expect(roll.scan("<li>").size).to eq(2)
    expect(roll.scan("aria-current").size).to eq(1)
    expect(roll[%r{<a href="[^"]*img_2/"[^>]*aria-current}]).not_to be_nil
    expect(roll).not_to include("tokyo")
    expect(html("gallery/japan/tokyo/index.html")).not_to include('class="imgflow-roll"')
    expect(page).to include("sessionStorage")
  end

  it "keeps twice the visible number of frames on each side of the current photo" do
    scaffold
    (1..7).each { |n| add_photo("Many/P#{n}.jpg") }
    build(gallery: { "roll" => 1 })

    roll = html("gallery/many/p4/index.html")[%r{<nav class="imgflow-roll".*?</nav>}m]
    expect(roll.scan("<li>").size).to eq(5)
    expect(roll).to include("/p2/", "/p6/")
    expect(roll).not_to match(%r{/p1/|/p7/})
    expect(roll).to include("--imgflow-roll-side:1")
    expect(html("gallery/many/p1/index.html")[%r{<nav class="imgflow-roll".*?</nav>}m].scan("<li>").size).to eq(3)
  end

  it "has no film roll when roll is 0" do
    scaffold
    build(gallery: { "roll" => 0 })

    expect(html("gallery/japan/kyoto/img_2/index.html")).not_to include('<nav class="imgflow-roll"')
  end

  it "shows no camera information unless exif is enabled" do
    scaffold
    build

    expect(html("gallery/japan/kyoto/img_2/index.html")).not_to include('<dl class="imgflow-exif">')
  end

  context "with exif enabled and exiftool installed" do
    before { skip "exiftool not installed" unless system("exiftool -ver", out: File::NULL, err: File::NULL) }

    it "shows the camera tags and never any GPS data" do
      scaffold
      photo = File.join(gallery_dir, "Japan/Kyoto/IMG_2.jpg")
      system("exiftool", "-q", "-overwrite_original", "-Make=SONY", "-Model=ILCE-7M3",
             "-FNumber=2.8", "-ExposureTime=0.004", "-ISO=100", "-GPSLatitude=55.6",
             "-GPSLatitudeRef=N", "-GPSLongitude=12.5", "-GPSLongitudeRef=E", photo)
      build(gallery: { "exif" => true })

      page = html("gallery/japan/kyoto/img_2/index.html")
      expect(page).to include("<dt>Camera</dt><dd>SONY ILCE-7M3</dd>", "<dd>f/2.8</dd>", "<dd>1/250</dd>")
      expect(page).not_to match(/GPS|55\.6|12\.5/)
      expect(html("gallery/japan/tokyo/index.html")).not_to include('<dl class="imgflow-exif">')
    end
  end

  it "builds folder pages, photo pages and the three AVIF variants of every photo" do
    scaffold
    build

    expect(site_files("gallery/**/index.html")).to contain_exactly(
      "gallery/index.html", "gallery/japan/index.html", "gallery/japan/kyoto/index.html",
      "gallery/japan/kyoto/img_10/index.html", "gallery/japan/kyoto/img_2/index.html",
      "gallery/japan/tokyo/index.html", "gallery/lonely/index.html"
    )
    expect(site_files("assets/images/optimized_gallery/**/*.avif").size).to eq(12)
  end

  it "lists a size once when a small original makes two sizes the same" do
    scaffold
    build(gallery: { "sizes" => { "view" => 700 } }) # Lonely.jpg is 700 px wide

    expect(html("gallery/lonely/index.html").scan("download title=").size).to eq(2)
  end

  it "resizes every variant within its box, keeping the ratio" do
    scaffold
    build

    thumb = site_files("assets/images/optimized_gallery/Lonely-120-*.avif").first
    expect(FastImage.size(File.join(dest, thumb))).to eq([120, 80])
    view = site_files("assets/images/optimized_gallery/Lonely-512-*.avif").first
    width, height = FastImage.size(File.join(dest, view))
    expect([width, height].max).to eq(512)
  end

  it "shows the breadcrumb, sidecar title and intro, counts and covers on folder pages" do
    scaffold
    build

    root = html("gallery/index.html")
    expect(root).to include('href="/gallery/japan/"', "Japan trip", ">3<")
    japan = html("gallery/japan/index.html")
    expect(japan).to include("<strong>text</strong>")
    expect(japan).to include('<a href="/gallery/">Gallery</a>')
    expect(root).to include("IMG_10-512-")
  end

  it "links previous and next photos within one folder only and wires the modal" do
    scaffold
    build

    first = html("gallery/japan/kyoto/img_2/index.html")
    expect(first).to include('rel="next" href="/gallery/japan/kyoto/img_10/"')
    expect(first).not_to include('rel="prev"')
    expect(first).to include("data-imgflow-modal", 'data-imgflow-next="', "imgflow-modal-overlay")
    expect(first).to include("download")
    expect(html("gallery/japan/tokyo/index.html")).not_to include('data-imgflow-next="')
  end

  it "does not publish the gallery originals or unreferenced generated files" do
    scaffold
    stray = File.join(dir, "assets/images/optimized_gallery/stray-120-abc.avif")
    FileUtils.mkdir_p(File.dirname(stray))
    FileUtils.cp(File.join(GALLERY_FIXTURES, "parrot-avif.avif"), stray)
    build

    expect(site_files("assets/images/originals_gallery/**/*")).to be_empty
    expect(site_files("assets/images/optimized_gallery/stray*")).to be_empty
  end

  it "keeps all files across a second build without regenerating" do
    scaffold
    build
    generated = Dir.glob(File.join(dir, "assets/images/optimized_gallery/**/*.avif"))
    mtimes = generated.to_h { |path| [path, File.mtime(path)] }

    build
    expect(site_files("assets/images/optimized_gallery/**/*.avif").size).to eq(12)
    expect(generated.to_h { |path| [path, File.mtime(path)] }).to eq(mtimes)
  end

  it "adds a new photo and drops a deleted one on the next build" do
    scaffold
    build
    add_photo("Japan/New.jpg", "artificial-small.jpg")
    FileUtils.rm_f(File.join(gallery_dir, "Japan/Tokyo.jpg"))
    build

    expect(File).to exist(File.join(dest, "gallery/japan/new/index.html"))
    expect(File).not_to exist(File.join(dest, "gallery/japan/tokyo/index.html"))
  end

  it "keys gallery originals by site path so they never collide with website originals" do
    scaffold
    add_photo("Japan/Same.jpg")
    FileUtils.mkdir_p(File.join(dir, "assets/images/originals/Japan"))
    FileUtils.cp(File.join(GALLERY_FIXTURES, "artificial-small.jpg"), File.join(dir, "assets/images/originals/Japan/Same.jpg"))
    write("web.md", "---\nlayout: default\n---\n{% imgflow Japan/Same.jpg width:300 markup:direct_url %}\n")
    build

    images = JSON.parse(File.read(File.join(dir, ".cache/imgflow/imgflow-manifest.json")))["images"]
    expect(images.keys).to include("Japan/Same.jpg", "assets/images/originals_gallery/Japan/Same.jpg")
    expect(images["assets/images/originals_gallery/Japan/Same.jpg"]["external"]).to be(true)
    expect(html("web.html")).to include("assets/images/optimized/Japan/Same-300-")
  end

  it "never evaluates file names as Liquid and escapes them" do
    scaffold
    add_photo("{{ site.title }}<b>.jpg")
    build

    page = Dir.glob(File.join(dest, "gallery/*/index.html")).map { |path| File.read(path) }.join
    expect(page).to include("&lt;b&gt;")
    expect(page).not_to include("<b>.jpg")
    expect(page).not_to include("<h1>Gallery test")
  end

  it "uses a layout from the user's site in place of the gem layout" do
    scaffold
    write("_layouts/imgflow_gallery_photo.html", "CUSTOM PHOTO {{ page.title }}")
    build

    expect(html("gallery/lonely/index.html")).to eq("CUSTOM PHOTO Lonely")
    expect(html("gallery/index.html")).to include("imgflow-gallery-folder")
  end

  it "does not write layouts or includes into the user's source" do
    scaffold
    build

    expect(Dir.glob(File.join(dir, "_layouts/imgflow_gallery*"))).to be_empty
    expect(Dir.exist?(File.join(dir, "_includes"))).to be(false)
  end

  it "serves a gallery under a configured url, collection and without a base layout" do
    scaffold
    build(gallery: { "url" => "/photos", "collection" => "pics", "layout" => nil })

    expect(File).to exist(File.join(dest, "photos/lonely/index.html"))
    expect(html("photos/index.html")).not_to include("<html>")
    expect(File).not_to exist(File.join(dest, "gallery/index.html"))
  end

  it "uses custom sizes and the per-size quality" do
    scaffold
    build(gallery: { "sizes" => { "thumb" => 64, "view" => 300, "big" => 600 },
                     "quality" => { "thumb" => 40, "view" => 60, "big" => 70 } })

    thumb = site_files("assets/images/optimized_gallery/Lonely-64-*.avif").first
    expect(FastImage.size(File.join(dest, thumb))).to eq([64, 43])
    expect(site_files("assets/images/optimized_gallery/Lonely-300-*.avif")).not_to be_empty
    expect(site_files("assets/images/optimized_gallery/Lonely-600-*.avif")).not_to be_empty
  end

  # A portrait photo stored sideways (EXIF orientation 6) with a GPS position.
  TestEnvironment::CLI_PROVIDERS.each do |provider|
    it "publishes rotated photos upright and without EXIF using #{provider}" do
      skip "#{provider} not available" unless provider_available_for_test?(provider)
      FileUtils.mkdir_p(gallery_dir)
      FileUtils.cp(File.join(__dir__, "fixtures/rotated-gps.jpg"), File.join(gallery_dir, "Turned.jpg"))
      build(extra: { "imgflow" => { "backend_priority" => [provider], "gallery" => { "enabled" => true } } })

      files = site_files("assets/images/optimized_gallery/Turned-*.avif").map { |file| File.join(dest, file) }
      expect(files.map { |file| FastImage.size(file) }).to contain_exactly([80, 120], [200, 300])
      expect(files.map { |file| File.binread(file).include?("Exif") }).to all(be(false))
    end
  end

  it "reports a photo that cannot be processed once per size, not on every page" do
    scaffold
    allow_any_instance_of(JekyllImgFlow::Gallery::OperationProcessor)
      .to receive(:process_operation).and_raise("boom")

    site = build

    expect(site.imgflow_components[:processing_failures].size).to eq(12)
  end

  it "publishes the same files whether images are generated ahead or one at a time" do
    scaffold
    build(gallery: { "jobs" => 1 })
    one_at_a_time = site_files("assets/**/*").sort
    FileUtils.rm_rf([dest, File.join(dir, ".cache"), File.join(dir, "assets/images/optimized_gallery")])
    messages = []
    allow(Jekyll.logger).to receive(:info) { |*args| messages << args.join(" ") }

    build(gallery: { "jobs" => 4 })

    expect(site_files("assets/**/*").sort).to eq(one_at_a_time)
    expect(messages.grep(/generating 12 image\(s\) on 4 threads/).size).to eq(1)
  end

  it "generates nothing ahead on a second build and only what changed after that" do
    scaffold
    build(gallery: { "jobs" => 4 })
    messages = []
    allow(Jekyll.logger).to receive(:info) { |*args| messages << args.join(" ") }

    build(gallery: { "jobs" => 4 })
    expect(messages.grep(/generating/)).to be_empty

    add_photo("Japan/Tokyo.jpg", "mars-crater-large.jpg")
    build(gallery: { "jobs" => 4 })
    expect(messages.grep(/generating 3 image\(s\)/).size).to eq(1)
  end

  it "does not publish images generated ahead that no page asks for" do
    scaffold
    write("_layouts/imgflow_gallery_photo.html", "<p>no pictures</p>")
    write("_layouts/imgflow_gallery_folder.html", "<p>no pictures</p>")

    build(gallery: { "jobs" => 4 })

    expect(site_files("assets/images/optimized_gallery/**/*")).to be_empty
  end

  it "fails with a clear message when the site already defines the collection" do
    scaffold
    expect do
      build(extra: { "collections" => { "gallery" => { "output" => true } } })
    end.to raise_error(Jekyll::Errors::FatalException, /already defines a collection named "gallery"/)
  end

  it "creates no gallery pages when it is disabled" do
    scaffold
    build(gallery: { "enabled" => false })

    expect(site_files("gallery/**/*")).to be_empty
    expect(Dir.glob(File.join(dest, "assets/images/optimized_gallery/*"))).to be_empty
  end

  it "builds with a missing gallery directory without error" do
    write("index.md", "---\n---\nHome\n")
    expect { build }.not_to raise_error
    expect(site_files("gallery/**/*")).to be_empty
  end

  it "rejects gallery directories that nest with the other image directories" do
    scaffold
    expect do
      build(gallery: { "output" => "assets/images/originals_gallery/out" })
    end.to raise_error(ArgumentError, /must not nest/)
  end

  it "turns off a theme's child-page list on every gallery page" do
    scaffold
    site = build

    gallery_items = site.pages.select { |page| page.data["gallery"] } + site.collections["gallery"].docs
    expect(gallery_items.size).to be > 3
    expect(gallery_items.map { |item| item.data["has_toc"] }.uniq).to eq([false])
  end

  it "adds the thumbnail to client-search results through passthrough fields" do
    scaffold
    site = build(extra: { "client_search" => { "collections" => %w[posts gallery] } })

    expect(site.config["client_search"]["passthrough_fields"]).to include("icon_url")
    document = site.collections["gallery"].docs.find { |doc| doc.data["title"] == "Lonely" }
    expect(document.data["icon_url"]).to match(%r{\A/assets/images/optimized_gallery/Lonely-120-\h+\.avif\z})
    expect(site_files(document.data["icon_url"].delete_prefix("/"))).not_to be_empty
    expect(document.data).to include("categories" => [], "excerpt" => "Lonely")
  end

  it "tells the search what each gallery page is, without related articles" do
    scaffold
    site = build(extra: { "client_search" => {} })

    expect(site.config["client_search"]["collections"]).to eq(%w[posts gallery])
    photo = site.collections["gallery"].docs.find { |doc| doc.data["title"] == "Lonely" }
    expect(photo.data).to include("search_type" => "picture", "search_related" => false)
    folders = site.pages.select { |page| page.data["gallery_kind"] == "folder" }
    root, albums = folders.partition { |page| page.url == "/gallery/" }
    expect(root.first.data).to include("search" => true)
    expect(root.first.data).not_to have_key("search_type")
    expect(albums).not_to be_empty
    expect(albums.map(&:data)).to all(include("search" => true, "search_type" => "album",
                                              "search_related" => false, "icon_url" => be_a(String)))
  end

  it "keeps every gallery page out of the search with gallery.search: false" do
    scaffold
    site = build(gallery: { "search" => false }, extra: { "client_search" => {} })

    expect(site.config["client_search"]).to eq({})
    pages = site.pages.select { |page| page.data["gallery"] } + site.collections["gallery"].docs
    expect(pages.map { |page| page.data["search"] }).to all(be(false))
  end

  def mtimes(pattern)
    Dir.glob(File.join(dest, pattern)).to_h { |path| [path, File.mtime(path).to_f] }
  end

  it "rebuilds nothing and keeps every image when nothing changed" do
    scaffold
    build
    pages = mtimes("gallery/**/index.html")
    variants = mtimes("assets/images/optimized_gallery/**/*")
    expect(pages).not_to be_empty
    expect(variants).not_to be_empty

    expect_any_instance_of(JekyllImgFlow::OperationProcessor).not_to receive(:process_operation)
    expect(JekyllImgFlow::Gallery::Exif).not_to receive(:run)
    build

    expect(mtimes("gallery/**/index.html")).to eq(pages)
    expect(mtimes("assets/images/optimized_gallery/**/*")).to eq(variants)
  end

  it "rebuilds no gallery page when only the date changes" do
    scaffold
    build
    pages = mtimes("gallery/**/*.html")

    build(extra: { "time" => Time.now + (2 * 24 * 60 * 60) })

    expect(mtimes("gallery/**/*.html")).to eq(pages)
  end

  it "re-renders the site's own pages, but no gallery page, when time passes" do
    scaffold
    write("stamp.html", "---\n---\n{{ site.time }}\n")
    build
    before_pages = mtimes("gallery/**/index.html")
    first = File.read(File.join(dest, "stamp.html"))

    build(extra: { "time" => Time.now + 3600 })

    expect(File.read(File.join(dest, "stamp.html"))).not_to eq(first)
    expect(mtimes("gallery/**/index.html")).to eq(before_pages)
  end

  it "re-renders the pages of a missing generated file and regenerates it" do
    scaffold
    build(gallery: { "jobs" => 1 })
    before_pages = mtimes("gallery/**/index.html")
    variant = Dir.glob(File.join(dir, "assets/images/optimized_gallery/**/*.avif")).first
    expect(variant).not_to be_nil
    FileUtils.rm(variant)

    build(gallery: { "jobs" => 1 })

    expect(File).to exist(variant)
    after_pages = mtimes("gallery/**/index.html")
    changed = before_pages.reject { |path, time| after_pages[path] == time }
    expect(changed).not_to be_empty
    expect(changed.size).to be < before_pages.size
  end

  it "renders again for production but reuses the images and metadata" do
    scaffold
    build
    pages = mtimes("gallery/**/*.html")

    allow(Jekyll).to receive(:env).and_return("production")
    expect_any_instance_of(JekyllImgFlow::OperationProcessor).not_to receive(:process_operation)
    expect(JekyllImgFlow::Gallery::Exif).not_to receive(:run)
    build

    rebuilt = mtimes("gallery/**/*.html")
    expect(rebuilt.keys).to match_array(pages.keys)
    expect(rebuilt.reject { |path, time| pages[path] == time }.keys).to match_array(pages.keys)
  end

  it "rebuilds only the affected pages when one photo is added" do
    scaffold
    build
    before = mtimes("gallery/**/index.html")

    add_photo("Japan/Kyoto/IMG_3.jpg")
    build

    after = mtimes("gallery/**/index.html")
    changed = before.reject { |path, time| after[path] == time }.keys
    expect(after).to have_key("#{dest}/gallery/japan/kyoto/img_3/index.html") # the new page
    expect(changed).to contain_exactly(
      "#{dest}/gallery/japan/kyoto/img_2/index.html",   # roll + next
      "#{dest}/gallery/japan/kyoto/img_10/index.html",  # roll + prev
      "#{dest}/gallery/japan/kyoto/index.html",         # tile + count
      "#{dest}/gallery/japan/index.html",               # recursive count
      "#{dest}/gallery/index.html"                      # recursive count
    )
  end

  it "removes the page, manifest entry and files of a deleted photo" do
    scaffold
    build
    FileUtils.rm(File.join(gallery_dir, "Japan/Kyoto/IMG_10.jpg"))
    build

    expect(File).not_to exist("#{dest}/gallery/japan/kyoto/img_10/index.html")
    expect(Dir.glob(File.join(dest, "assets/images/optimized_gallery/**/*IMG_10*"))).to be_empty
    manifest = JSON.parse(File.read(File.join(dir, ".cache/imgflow/imgflow-manifest.json")))
    expect(manifest["images"].keys.grep(/IMG_10/)).to be_empty
  end

  it "follows a moved photo and cleans up its old location" do
    scaffold
    build
    FileUtils.mv(File.join(gallery_dir, "Japan/Kyoto/IMG_2.jpg"), File.join(gallery_dir, "Japan/IMG_2.jpg"))
    build

    expect(File).not_to exist("#{dest}/gallery/japan/kyoto/img_2/index.html")
    expect(File).to exist("#{dest}/gallery/japan/img_2/index.html")
    manifest = JSON.parse(File.read(File.join(dir, ".cache/imgflow/imgflow-manifest.json")))
    expect(manifest["images"].keys.grep(%r{Kyoto/IMG_2})).to be_empty
    expect(manifest["images"].keys.grep(%r{Japan/IMG_2})).not_to be_empty
  end

  it "exposes the gallery root tree as site.data['imgflow_gallery']" do
    scaffold
    site = build
    data = site.data["imgflow_gallery"]

    expect(data["title"]).to eq("Gallery")
    expect(data["folders"].map { |folder| folder["title"] }).to eq(["Japan trip"])
    expect(data["folders"].first["count"]).to eq(3)
    expect(data["photos"].map { |photo| photo["name"] }).to eq(["Lonely.jpg"])
  end

  context "with metadata enabled and exiftool installed" do
    before { skip "exiftool not installed" unless system("exiftool -ver", out: File::NULL, err: File::NULL) }

    def tag(relative, *)
      system("exiftool", "-q", "-overwrite_original", *, File.join(gallery_dir, relative))
    end

    it "stores the extracted metadata in the manifest and reuses it on the next build" do
      scaffold
      tag("Japan/Kyoto/IMG_2.jpg", "-Make=SONY", "-Model=ILCE-7M3",
          "-DateTimeOriginal=2024:06:14 09:12:00", "-Keywords=kyoto")
      site = build(gallery: { "exif" => true })

      manifest = JSON.parse(File.read(File.join(dir, ".cache/imgflow/imgflow-manifest.json")))
      entry = manifest["images"].values.find { |item| item.dig("metadata", "data", "exif") }
      expect(entry.dig("metadata", "data", "exif")).to include("label" => "Camera", "value" => "SONY ILCE-7M3")
      expect(entry.dig("metadata", "data", "date")).to eq("2024-06-14 09:12")
      page = html("gallery/japan/kyoto/img_2/index.html")
      expect(page).to include("imgflow-gallery-taken", "14 June 2024")
      document = site.collections["gallery"].docs.find { |doc| doc.data["title"] == "IMG_2" }
      expect(document.data["tags"]).to include("kyoto", "SONY ILCE-7M3", "2024")
      expect(document.data["excerpt"]).to eq("14 June 2024 · SONY ILCE-7M3")
      expect(document.content).to include("SONY ILCE-7M3", "kyoto")

      expect(JekyllImgFlow::Gallery::Exif).not_to receive(:run)
      build(gallery: { "exif" => true })
      expect(html("gallery/japan/kyoto/img_2/index.html")).to include("<dt>Camera</dt><dd>SONY ILCE-7M3</dd>")
    end

    it "reads the metadata again when the photo changes" do
      scaffold
      tag("Japan/Kyoto/IMG_2.jpg", "-Make=SONY", "-Model=ILCE-7M3")
      build(gallery: { "exif" => true })

      tag("Japan/Kyoto/IMG_2.jpg", "-Make=Nikon", "-Model=Z6")
      expect(JekyllImgFlow::Gallery::Exif).to receive(:run).and_call_original
      build(gallery: { "exif" => true })
      expect(html("gallery/japan/kyoto/img_2/index.html")).to include("<dt>Camera</dt><dd>Nikon Z6</dd>")
    end

    it "builds date pages and links them from the photo page" do
      scaffold
      tag("Japan/Kyoto/IMG_2.jpg", "-DateTimeOriginal=2024:06:14 09:12:00")
      tag("Japan/Kyoto/IMG_10.jpg", "-DateTimeOriginal=2024:03:02 10:00:00")
      build(gallery: { "exif" => true, "dates" => { "enabled" => true } })

      expect(site_files("gallery/dates/**/index.html")).to contain_exactly(
        "gallery/dates/index.html", "gallery/dates/2024/index.html",
        "gallery/dates/2024/03/index.html", "gallery/dates/2024/06/index.html"
      )
      june = html("gallery/dates/2024/06/index.html")
      expect(june).to include("June 2024", "IMG_2.jpg")
      expect(june).not_to include("IMG_10.jpg")
      year = html("gallery/dates/2024/index.html")
      expect(year).to include("March", "June", "IMG_2.jpg", "IMG_10.jpg")
      expect(year.index("IMG_10.jpg")).to be < year.index("IMG_2.jpg")
      expect(year).not_to include("Lonely.jpg", "Tokyo.jpg")
      photo = html("gallery/japan/kyoto/img_2/index.html")
      expect(photo).to include("imgflow-gallery-taken", "Taken: 14 ",
                               'href="/gallery/dates/2024/06/"', ">June</a>",
                               'href="/gallery/dates/2024/"', ">2024</a>")
    end

    it "fails when a top-level folder slugs to the reserved dates segment" do
      scaffold
      add_photo("dates/one.jpg")
      expect { build(gallery: { "exif" => true, "dates" => { "enabled" => true } }) }
        .to raise_error(Jekyll::Errors::FatalException, /collides with the generated page/)
    end

    it "shows GPS links, never puts coordinates in the search text, and obeys gps: false" do
      scaffold
      tag("Japan/Kyoto/IMG_2.jpg", "-GPSLatitude=35.0116", "-GPSLatitudeRef=N",
          "-GPSLongitude=135.7681", "-GPSLongitudeRef=E")
      site = build(gallery: { "exif" => true, "gps" => { "enabled" => true } })

      page = html("gallery/japan/kyoto/img_2/index.html")
      expect(page).to include("imgflow-gallery-gps", "openstreetmap.org/?mlat=35.012",
                              "google.com/maps?q=35.012,135.768", 'rel="noopener noreferrer"')
      document = site.collections["gallery"].docs.find { |doc| doc.data["title"] == "IMG_2" }
      expect(document.content).not_to include("35.012", "135.768")
      expect(Array(document.data["tags"])).not_to include("35.012")

      write("assets/images/originals_gallery/Japan/Kyoto/_index.md", "---\ngps: false\n---\n")
      build(gallery: { "exif" => true, "gps" => { "enabled" => true } })
      expect(html("gallery/japan/kyoto/img_2/index.html")).not_to include("imgflow-gallery-gps")
    end

    it "derives place names and builds places pages" do
      scaffold
      tag("Japan/Kyoto/IMG_2.jpg", "-Country=Japan", "-State=Kyoto", "-City=Kyoto")
      site = build(gallery: { "exif" => true,
                              "location" => { "enabled" => true, "level" => "city" },
                              "places" => { "enabled" => true } })

      page = html("gallery/japan/kyoto/img_2/index.html")
      expect(page).to include("imgflow-gallery-place", ">Japan</a>", ">Kyoto</a>")
      expect(site_files("gallery/places/**/index.html")).to contain_exactly(
        "gallery/places/index.html", "gallery/places/japan/index.html",
        "gallery/places/japan/kyoto/index.html"
      )
      expect(html("gallery/places/japan/kyoto/index.html")).to include("IMG_2.jpg")
      expect(html("gallery/places/japan/index.html")).to include('href="/gallery/places/japan/kyoto/"')
      document = site.collections["gallery"].docs.find { |doc| doc.data["title"] == "IMG_2" }
      expect(document.data["tags"]).to include("Japan", "Kyoto")
      expect(document.data["places"].map { |place| place["url"] })
        .to eq(["/gallery/places/japan/", "/gallery/places/japan/kyoto/"])
    end

    it "hides place names for a folder with a gps: false sidecar" do
      scaffold
      tag("Japan/Kyoto/IMG_2.jpg", "-Country=Japan", "-City=Kyoto")
      write("assets/images/originals_gallery/Japan/Kyoto/_index.md", "---\ngps: false\n---\n")
      site = build(gallery: { "exif" => true,
                              "location" => { "enabled" => true, "level" => "city" } })

      expect(html("gallery/japan/kyoto/img_2/index.html")).not_to include("imgflow-gallery-place")
      document = site.collections["gallery"].docs.find { |doc| doc.data["title"] == "IMG_2" }
      expect(Array(document.data["tags"])).not_to include("Japan")
    end

    it "resolves real geotagged fixtures and renders the real jekyll-leaflet map" do
      write("_layouts/default.html", "<html><body>{{ content }}</body></html>")
      write("index.md", "---\nlayout: default\n---\nHome\n")
      expected = {
        "amalienborg" => ["Denmark", "Capital Region", "Christianshavn", [12.593, 55.684]],
        "kongens-nytorv" => ["Denmark", "Capital Region", "Indre By", [12.585, 55.68]],
        "malmo" => ["Sweden", "Skåne", "Malmö", [12.976, 55.614]],
        "slagelse" => ["Denmark", "Zealand", "Slagelse", [11.355, 55.403]]
      }
      expected.each_key do |name|
        path = File.join(gallery_dir, "Geo", "#{name}.jpg")
        FileUtils.mkdir_p(File.dirname(path))
        FileUtils.cp(File.join(__dir__, "fixtures/places", "#{name}.jpg"), path)
      end
      require "jekyll-leaflet"

      site = build(gallery: { "exif" => true, "gps" => { "enabled" => true },
                              "location" => { "enabled" => true, "level" => "city" },
                              "places" => { "enabled" => true }, "dates" => { "enabled" => true },
                              "map" => { "enabled" => true } })

      documents = site.collections["gallery"].docs
      expect(documents.size).to eq(4)
      expected.each do |title, (country, region, city, coordinates)|
        document = documents.find { |doc| doc.data["title"] == title }
        expect(document).not_to be_nil
        expect(document.data.dig("photo", "place"))
          .to include("country" => country, "region" => region, "city" => city)
        expect(document.data["places"].map { |place| place["title"] }).to eq([country, region, city])
        expect(document.data["tags"]).to include(country, region, city, "NIKON Z6", "2024")
        expect(document.data.dig("photo", "date", "text")).to eq("14 June 2024")
        expect(document.data.dig("photo", "gps")).to include("lon" => coordinates[0], "lat" => coordinates[1])
      end

      positions = documents.to_h do |doc|
        [doc.data["title"], doc.data["photo"]["gps"].values_at("lat", "lon")]
      end
      near = JekyllImgFlow::Gallery::Location.distance_km(*positions["amalienborg"], *positions["kongens-nytorv"])
      cross_border = JekyllImgFlow::Gallery::Location.distance_km(*positions["amalienborg"], *positions["malmo"])
      distant = JekyllImgFlow::Gallery::Location.distance_km(*positions["amalienborg"], *positions["slagelse"])
      expect(near).to be_between(0.5, 1.0)
      expect(cross_border).to be_between(20.0, 35.0)
      expect(distant).to be_between(70.0, 110.0)

      paths = site_files("gallery/places/**/index.html")
      expect(paths).to include(
        "gallery/places/index.html",
        "gallery/places/denmark/capital-region/christianshavn/index.html",
        "gallery/places/denmark/capital-region/indre-by/index.html",
        "gallery/places/denmark/zealand/slagelse/index.html",
        "gallery/places/sweden/skaane/malmö/index.html"
      )
      expect(html("gallery/dates/2024/06/index.html"))
        .to include("amalienborg.jpg", "kongens-nytorv.jpg", "malmo.jpg", "slagelse.jpg")

      page = html("gallery/geo/amalienborg/index.html")
      expect(page).to include("imgflow-gallery-place", "Christianshavn", "Capital Region", "Denmark")
      expect(page).to include('href="/gallery/dates/2024/06/"')
      expect(page).to include("openstreetmap.org/?mlat=55.684", "google.com/maps?q=55.684,12.593")

      geojson = JSON.parse(File.read(File.join(dest, "gallery/map.geojson")))
      expect(geojson["features"].size).to eq(4)
      expected.each do |title, (_country, _region, _city, coordinates)|
        feature = geojson["features"].find { |item| item.dig("properties", "href") == "/gallery/geo/#{title}/" }
        expect(feature.dig("geometry", "coordinates")).to eq(coordinates)
        expect(feature.dig("properties", "popupContent")).to include("<img", title)
      end

      map = html("gallery/map/index.html")
      expect(map).to include('class="leaflet-map"', 'type: "LeafletGeoJSON"',
                             'value: "/gallery/map.geojson"',
                             "https://unpkg.com/leaflet@1.6.0/dist/", "fetch(leafletItem.value)")
    ensure
      Liquid::Template.tags.delete("leaflet_map")
      Liquid::Template.tags.delete("leaflet_geojson")
    end

    it "emits map.geojson, escapes popup HTML and skips the map page without jekyll-leaflet" do
      scaffold
      tag("Japan/Kyoto/IMG_2.jpg", "-GPSLatitude=35.0116", "-GPSLatitudeRef=N",
          "-GPSLongitude=135.7681", "-GPSLongitudeRef=E")
      add_photo('Japan/Kyoto/Weird "<b>" & name.jpg')
      tag('Japan/Kyoto/Weird "<b>" & name.jpg', "-GPSLatitude=35.0", "-GPSLatitudeRef=N",
          "-GPSLongitude=135.7", "-GPSLongitudeRef=E")
      allow(Jekyll.logger).to receive(:warn)
      build(gallery: { "exif" => true, "gps" => { "enabled" => true },
                       "map" => { "enabled" => true } })

      expect(Jekyll.logger).to have_received(:warn).with("ImgFlow gallery:", /jekyll-leaflet/)
      expect(site_files("gallery/map/index.html")).to be_empty
      geojson = JSON.parse(File.read(File.join(dest, "gallery/map.geojson")))
      expect(geojson["type"]).to eq("FeatureCollection")
      expect(geojson["features"].size).to eq(2)
      img2 = geojson["features"].find { |f| f.dig("properties", "href") == "/gallery/japan/kyoto/img_2/" }
      expect(img2.dig("geometry", "coordinates")).to eq([135.768, 35.012])
      weird = geojson["features"].find { |f| f.dig("properties", "href").include?("weird") }
      expect(weird.dig("properties", "popupContent")).to include("&lt;b&gt;")
      expect(weird.dig("properties", "popupContent")).not_to include("<b>")

      write("assets/images/originals_gallery/Japan/Kyoto/_index.md", "---\ngps: false\n---\n")
      build(gallery: { "exif" => true, "gps" => { "enabled" => true },
                       "map" => { "enabled" => true } })
      expect(JSON.parse(File.read(File.join(dest, "gallery/map.geojson")))["features"]).to be_empty
    end

    it "builds the map page at a custom path when jekyll-leaflet is loaded" do
      scaffold
      tag("Japan/Kyoto/IMG_2.jpg", "-GPSLatitude=35.0116", "-GPSLatitudeRef=N",
          "-GPSLongitude=135.7681", "-GPSLongitudeRef=E")
      Liquid::Template.register_tag("leaflet_map", GalleryLeafletStubs::Map)
      Liquid::Template.register_tag("leaflet_geojson", GalleryLeafletStubs::Geojson)
      allow(Jekyll.logger).to receive(:warn)
      build(gallery: { "exif" => true, "gps" => { "enabled" => true },
                       "map" => { "enabled" => true, "path" => "plan" } })

      expect(site_files("gallery/plan.geojson")).to eq(["gallery/plan.geojson"])
      expect(site_files("gallery/plan/index.html")).to eq(["gallery/plan/index.html"])
      expect(html("gallery/plan/index.html")).to include("leaflet-map", "leaflet-geojson")
      expect(Jekyll.logger).not_to have_received(:warn).with("ImgFlow gallery:", /jekyll-leaflet/)
    ensure
      Liquid::Template.tags.delete("leaflet_map")
      Liquid::Template.tags.delete("leaflet_geojson")
    end
  end
end
