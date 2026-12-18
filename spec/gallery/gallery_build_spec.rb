# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

# Real, in-process Jekyll builds of a small gallery with a real image provider.
# Tagged :slow — run with: bundle exec rspec spec/gallery/gallery_build_spec.rb --tag slow
GALLERY_FIXTURES = File.expand_path("../fixtures/originals", __dir__)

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

  it "makes square thumbnails and fits view and big within their boxes" do
    scaffold
    build

    thumb = site_files("assets/images/optimized_gallery/Lonely-120-*.avif").first
    expect(FastImage.size(File.join(dest, thumb))).to eq([120, 120])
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
    expect(root).to include("IMG_10-120-")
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
    expect(FastImage.size(File.join(dest, thumb))).to eq([64, 64])
    expect(site_files("assets/images/optimized_gallery/Lonely-300-*.avif")).not_to be_empty
    expect(site_files("assets/images/optimized_gallery/Lonely-600-*.avif")).not_to be_empty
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

  it "adds the thumbnail to client-search results through passthrough fields" do
    scaffold
    site = build(extra: { "client_search" => { "collections" => %w[posts gallery] } })

    expect(site.config["client_search"]["passthrough_fields"]).to include("icon_url")
    document = site.collections["gallery"].docs.find { |doc| doc.data["title"] == "Lonely" }
    expect(document.data["icon_url"]).to match(%r{\A/assets/images/optimized_gallery/Lonely-120-\h+\.avif\z})
    expect(site_files(document.data["icon_url"].delete_prefix("/"))).not_to be_empty
    expect(document.data).to include("categories" => [], "excerpt" => "Lonely")
  end
end
