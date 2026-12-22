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
    expect(described_class.excerpt_text(excerpt)).to eq(excerpt.content)
    expect(described_class.serialize_value({ b: [1, "x"], a: { c: true } }))
      .to eq("{a={c=true},b=[1,\"x\"]}")
  end

  it "renders dates at day precision and handles nil" do
    expect(described_class.date_display(nil)).to be_nil
    expect(described_class.date_display(Time.utc(2024, 6, 14, 9, 12))).to eq("2024-06-14")
  end

  it "tracks the future-post list so a post crossing its date invalidates once" do
    write("index.md", "---\n---\nhi\n")
    write("_posts/2030-01-01-future.md", "---\ntitle: F\n---\nbody\n")
    earlier = site_for("future" => true, "time" => Time.utc(2029, 1, 1))
    later = site_for("future" => true, "time" => Time.utc(2031, 1, 1))
    still_earlier = site_for("future" => true, "time" => Time.utc(2029, 6, 1))

    expect(described_class.future_posts_digest(earlier))
      .not_to eq(described_class.future_posts_digest(later))
    expect(described_class.future_posts_digest(earlier))
      .to eq(described_class.future_posts_digest(still_earlier))
  end

  it "changes the index digest when another page's menu-visible data changes" do
    write("index.md", "---\ntitle: Home\n---\nhi\n")
    a = site_for
    write("index.md", "---\ntitle: Renamed\n---\nhi\n")
    b = site_for

    expect(described_class.index_digest(a)).not_to eq(described_class.index_digest(b))
  end

  it "carries the clock only for content that renders site.time" do
    write("index.md", "---\n---\nhi\n")
    a = site_for("time" => Time.utc(2030, 1, 1, 1))
    b = site_for("time" => Time.utc(2030, 1, 1, 2))

    expect(described_class.item_digest(a, {}, "hello"))
      .to eq(described_class.item_digest(b, {}, "hello"))
    expect(described_class.item_digest(a, {}, "{{ site.time }}"))
      .not_to eq(described_class.item_digest(b, {}, "{{ site.time }}"))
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
