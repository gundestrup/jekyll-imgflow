# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe JekyllImgFlow::RenderCache, :unit do
  let(:dir) { Dir.mktmpdir("render-cache") }
  let(:dest) { File.join(dir, "_site") }

  after { FileUtils.rm_rf(dir) }

  def write(relative, content = "x")
    path = File.join(dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def site_for(overrides = {})
    config = { "source" => dir, "destination" => dest, "quiet" => true,
               "disable_disk_cache" => true }
    site = Jekyll::Site.new(Jekyll.configuration(config.merge(overrides)))
    site.read
    site
  end

  it "excludes volatile configuration keys from the digest" do
    a = site_for("time" => Time.at(1_000_000))
    b = site_for("time" => Time.at(9_000_000), "destination" => File.join(dir, "_other"))

    expect(described_class.config_digest(a)).to eq(described_class.config_digest(b))
  end

  it "changes the config digest when a setting changes" do
    a = site_for
    b = site_for("title" => "Another")

    expect(described_class.config_digest(a)).not_to eq(described_class.config_digest(b))
  end

  it "changes the source digest when a template changes" do
    write("_layouts/default.html", "{{ content }}")
    site = site_for
    first = described_class.source_digest(site)

    write("_layouts/default.html", "<html>{{ content }}</html>")

    expect(described_class.source_digest(site)).not_to eq(first)
  end

  it "includes the theme's templates in the source digest" do
    theme_dir = File.join(dir, "theme")
    write("theme/_layouts/default.html", "v1")
    site = site_for
    allow(site).to receive(:theme).and_return(double(root: theme_dir))
    first = described_class.source_digest(site)

    write("theme/_layouts/default.html", "v2")

    expect(described_class.source_digest(site)).not_to eq(first)
  end

  it "serializes nested data deterministically and excerpts by content" do
    write("_posts/2020-01-01-post.md", "---\ntitle: P\n---\nHello *world*\n")
    site = site_for
    excerpt = site.posts.docs.first.data["excerpt"]
    expect(excerpt).to be_a(Jekyll::Excerpt)

    expect(described_class.serialize_value(excerpt)).to eq(excerpt.content)
    expect(described_class.serialize_value({ b: [1, "x"], a: { c: true } }))
      .to eq("{a={c=true},b=[1,\"x\"]}")
  end

  it "names other pages by address and reads objects the way templates do" do
    write("index.md", "---\ntitle: Home\n---\nhi\n")
    page = site_for.pages.first
    pager = Class.new { def to_liquid = { "page" => 2 } }.new

    expect(described_class.serialize_value([page])).to eq("[item:/]")
    expect(described_class.serialize_value(pager)).to eq("{page=2}")
    expect(described_class.serialize_value(Time.at(5))).to eq("5")
  end

  it "tracks the future-post list so a post crossing its date invalidates once" do
    write("index.md", "---\n---\nhi\n")
    write("_posts/2030-01-01-future.md", "---\ntitle: F\n---\nbody\n")
    earlier = site_for("future" => true, "time" => Time.utc(2029, 1, 1))
    later = site_for("future" => true, "time" => Time.utc(2031, 1, 1))
    still_earlier = site_for("future" => true, "time" => Time.utc(2029, 6, 1))

    expect(described_class.future_digest(earlier))
      .not_to eq(described_class.future_digest(later))
    expect(described_class.future_digest(earlier))
      .to eq(described_class.future_digest(still_earlier))
  end

  it "changes the index digest when another page's menu-visible data changes" do
    write("index.md", "---\ntitle: Home\n---\nhi\n")
    a = site_for
    write("index.md", "---\ntitle: Renamed\n---\nhi\n")
    b = site_for

    expect(described_class.index_digest(a)).not_to eq(described_class.index_digest(b))
  end

  it "ignores the build time given to documents without a date" do
    write("_config.yml", "")
    write("_notes/a.md", "---\ntitle: A\n---\nhi\n")
    first, second = [1, 2].map do |hour|
      site = site_for("collections" => { "notes" => { "output" => true } }, "time" => Time.utc(2030, 1, 1, hour))
      site.collections["notes"].docs.each(&:date)
      described_class.index_digest(site)
    end

    expect(first).to eq(second)
  end

  it "covers every file in the site's template directories, wherever they are configured" do
    write("_partials/icon.svg", "one")
    site = site_for("includes_dir" => "_partials")
    first = described_class.source_digest(site)

    write("_partials/icon.svg", "two")

    expect(described_class.source_digest(site)).not_to eq(first)
  end

  it "covers the static file list only when a template reads it" do
    site = site_for
    reads = instance_double(JekyllImgFlow::TemplateUsage, mentions?: true)
    ignores = instance_double(JekyllImgFlow::TemplateUsage, mentions?: false)
    before = described_class.static_files_part(site, reads)
    write("new.png", "x")
    site.static_files << Jekyll::StaticFile.new(site, dir, "", "new.png")

    expect(described_class.static_files_part(site, reads)).not_to eq(before)
    expect(described_class.static_files_part(site, ignores)).to eq("")
  end

  it "takes only generated pages for gallery pages" do
    write("index.md", "---\ngallery: true\n---\nhi\n")
    site = site_for
    generated = Jekyll::PageWithoutAFile.new(site, dir, "gallery", "index.html")

    expect(described_class.gallery_item?(site.pages.first)).to be false
    expect(described_class.gallery_item?(generated)).to be false
    generated.data["gallery"] = true
    expect(described_class.gallery_item?(generated)).to be true
  end

  it "decides skip from the stored fingerprint and the destination, and forces on request" do
    write("index.md", "---\ntitle: Home\n---\nhi\n")
    site = site_for
    page = site.pages.first
    key = site.in_source_dir(page.relative_path)
    destination = page.destination(dest)
    FileUtils.mkdir_p(File.dirname(destination))
    File.write(destination, "old")
    manifest = double("manifest", render_fingerprints: {}, store_render_fingerprints: nil)
    site.imgflow_components = { manifest: manifest }

    expect(described_class.decide(site, key, destination, page.data, page.content)).to be true
    digest = described_class.pending(site)[key]

    allow(manifest).to receive(:render_fingerprints).and_return(key => digest)
    expect(described_class.decide(site, key, destination, page.data, page.content)).to be false
    expect(site.regenerator.cache[key]).to be false

    described_class.force(site, key)
    expect(site.regenerator.cache[key]).to be true

    described_class.persist(site)
    expect(manifest).to have_received(:store_render_fingerprints).with(key => digest)
  end
end
