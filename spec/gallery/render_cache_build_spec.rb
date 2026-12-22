# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

# The render cache in real builds of a one-photo gallery: whatever changes, a
# rebuild must give the pages a clean build gives. Not tagged :slow, so that CI
# runs it.
RSpec.describe "Gallery render cache", :integration do
  before(:all) do
    @provider_available = TestEnvironment::CLI_PROVIDERS.any? do |provider|
      provider_available_for_test?(provider)
    end
  end

  before { skip "No CLI image provider available" unless @provider_available }

  let(:dir) { Dir.mktmpdir("gallery-render-cache") }
  let(:photo_page) { "gallery/a/one/index.html" }

  after { FileUtils.rm_rf(dir) }

  def write(relative, content)
    path = File.join(dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def write_post(tag: "tag1", description: "desc1", body: "body1")
    write("_posts/2020-01-01-post.md",
          "---\ntitle: Post\ntags: [#{tag}]\ndescription: #{description}\n---\nintro\n\n#{body}\n")
  end

  # `footer` is what the layout shows around every page.
  def scaffold(footer)
    write("_layouts/default.html", "<html><body>{{ content }}<footer>#{footer}</footer></body></html>")
    photo = File.join(dir, "assets/images/originals_gallery/A/one.jpg")
    FileUtils.mkdir_p(File.dirname(photo))
    FileUtils.cp(File.expand_path("fixtures/places/malmo.jpg", __dir__), photo)
    write_post
  end

  def build(env: "development", dest: "_site", extra: {})
    allow(Jekyll).to receive(:env).and_return(env)
    config = { "source" => dir, "destination" => File.join(dir, dest), "quiet" => true,
               "disable_disk_cache" => true, "exclude" => %w[_site _other],
               "imgflow" => { "gallery" => { "enabled" => true } } }
    Jekyll::Site.new(Jekyll.configuration(config.merge(extra))).process
  end

  def footer(relative = photo_page, dest: "_site")
    File.read(File.join(dir, dest, relative))[%r{<footer>(.*)</footer>}m, 1]
  end

  def written_at(relative)
    File.stat(File.join(dir, "_site", relative)).mtime
  end

  it "skips unchanged gallery pages and always renders the site's own pages" do
    scaffold("x")
    write("index.md", "---\nlayout: default\ntitle: Home\n---\nHome\n")
    build
    gallery_before = [photo_page, "gallery/a/index.html", "gallery/index.html"].to_h { |f| [f, written_at(f)] }
    home_before = written_at("index.html")

    build

    expect(gallery_before.keys.to_h { |f| [f, written_at(f)] }).to eq(gallery_before)
    expect(written_at("index.html")).to be > home_before
  end

  it "keeps gallery pages when only the text of a post changes" do
    scaffold("{% for p in site.posts %}{{ p.title }}{% endfor %}")
    build
    before = written_at(photo_page)

    write_post(body: "body2")
    build

    expect(written_at(photo_page)).to eq(before)
    expect(File.read(File.join(dir, "_site/2020/01/01/post.html"))).to include("body2")
  end

  # Jekyll adds derived settings to `config["kramdown"]` when it first converts
  # Markdown, which is before the check only in builds that need an excerpt.
  it "skips unchanged gallery pages whether or not Markdown was converted before the check" do
    scaffold("x")
    build
    before = written_at(photo_page)

    allow(JekyllImgFlow::HooksSetup).to receive(:apply_render_cache).and_wrap_original do |original, site|
      site.find_converter_instance(Jekyll::Converters::Markdown).convert("*text*")
      original.call(site)
    end
    build

    expect(written_at(photo_page)).to eq(before)
  end

  it "renders again for another environment" do
    scaffold("{{ jekyll.environment }}")
    build
    build(env: "production")

    expect(footer).to eq("production")
  end

  {
    "a data file" =>
      ["{{ site.data.info.name }}", "_data/info.yml", "name: one", "name: two"],
    "an include that is not HTML" =>
      ["{% include icon.svg %}", "_includes/icon.svg", "one", "two"],
    "the address of another page" =>
      ["{% for p in site.pages %}{% if p.title == 'T' %}{{ p.url }}{% endif %}{% endfor %}", "target.html",
       "---\ntitle: T\npermalink: /one/\n---\n", "---\ntitle: T\npermalink: /two/\n---\n"]
  }.each do |name, (template, file, before, after)|
    it "shows a change to #{name}" do
      scaffold(template)
      write(file, before)
      build
      expect(footer).to include("one")

      write(file, after)
      build

      expect(footer).to include("two")
    end
  end

  { "tags" => { tag: "tag2" }, "description" => { description: "desc2" },
    "content" => { body: "body2" } }.each do |field, change|
    it "shows a changed post's #{field} where the layout prints it" do
      scaffold("{% for p in site.posts %}{{ p.#{field} }}{% endfor %}")
      build
      write_post(**change)
      build

      expect(footer).to include(change.values.first)
    end
  end

  it "shows a change to the gallery overview where the layout prints it" do
    scaffold("{% for f in site.data.imgflow_gallery.folders %}{{ f.count }}{% endfor %}")
    build
    expect(footer).to eq("1")

    FileUtils.cp(File.join(dir, "assets/images/originals_gallery/A/one.jpg"),
                 File.join(dir, "assets/images/originals_gallery/A/two.jpg"))
    FileUtils.mkdir_p(File.join(dir, "assets/images/originals_gallery/B"))
    FileUtils.cp(File.join(dir, "assets/images/originals_gallery/A/one.jpg"),
                 File.join(dir, "assets/images/originals_gallery/B/one.jpg"))
    build

    expect(footer("gallery/b/one/index.html")).to eq("21")
    expect(footer).to eq("21")
  end

  it "updates the year a layout prints when the year changes" do
    scaffold("{{ site.time | date: '%Y' }}")
    build(extra: { "time" => Time.utc(2030, 6, 1) })
    before = written_at(photo_page)
    build(extra: { "time" => Time.utc(2030, 7, 1) })
    expect(written_at(photo_page)).to eq(before)

    build(extra: { "time" => Time.utc(2031, 6, 1) })

    expect(footer).to eq("2031")
  end

  it "does not take one destination's pages for another's" do
    scaffold("{{ site.data.info.name }}")
    write("_data/info.yml", "name: one")
    build
    write("_data/info.yml", "name: two")
    build(dest: "_other")
    build

    expect(footer(dest: "_other")).to eq("two")
    expect(footer).to eq("two")
  end
end
