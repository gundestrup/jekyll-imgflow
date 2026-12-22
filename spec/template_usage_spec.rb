# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe JekyllImgFlow::TemplateUsage, :unit do
  let(:dir) { Dir.mktmpdir("template-usage") }

  after { FileUtils.rm_rf(dir) }

  def write(relative, content)
    path = File.join(dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  # The photo layout is nested in `base`, which has the given body.
  def usage(body)
    write("_layouts/imgflow_gallery_photo.html", "---\nlayout: base\n---\n{{ content }}")
    write("_layouts/base.html", "---\n---\n#{body}")
    site = Jekyll::Site.new(Jekyll.configuration("source" => dir, "quiet" => true,
                                                 "disable_disk_cache" => true))
    site.read
    described_class.new(site)
  end

  it "finds what includes of includes read" do
    write("_includes/a.html", "{%- include sub/b.html -%}")
    write("_includes/sub/b.html", "{{ post.content }}")

    expect(usage("{% include a.html %}").reads_field?("content")).to be true
  end

  it "ignores templates the gallery pages do not reach" do
    write("_layouts/category.html", "---\n---\n{{ post.content }}")
    write("_includes/post_list.html", "{{ post.content }}")

    expect(usage("{{ content }}").reads_field?("content")).to be false
  end

  it "survives includes that include themselves or do not exist" do
    write("_includes/tree.html", "{% include tree.html %}{% include missing.html %}{{ p.excerpt }}")

    expect(usage("{% include tree.html %}").reads_field?("excerpt")).to be true
  end

  {
    "{{ p.content | strip_html }}" => true,
    "{% assign all = site.posts | map: \"content\" %}" => true,
    "{{ content }}{{ page.content }}{{ layout.content }}" => false,
    "<meta name=\"content\" content=\"x\">" => false,
    "{% comment %}{{ p.content }}{% endcomment %}" => false,
    "{%- comment -%}x{%- endcomment -%}{{ p.content }}" => true
  }.each do |template, expected|
    it "answers #{expected} for reading other pages' text in #{template}" do
      expect(usage(template).reads_field?("content")).to be expected
    end
  end

  describe "includes with a computed name" do
    before do
      write("_includes/shells/left.html", "{{ p.excerpt }}")
      write("_includes/post_list.html", "{{ p.content }}")
    end

    it "follows only those that start with the assigned text" do
      found = usage('{% assign shell = "shells/" | append: page.shell | append: ".html" %}{% include {{ shell }} %}')

      expect(found.reads_field?("excerpt")).to be true
      expect(found.reads_field?("content")).to be false
    end

    ["{% include {{ page.shell }} %}",
     "{% include {{ shell }} %}",
     "{% assign shell = page.shell %}{% include {{ shell }} %}",
     "{% assign shell = \"shells/\" | replace: \"shells/\", \"\" %}{% include {{ shell }} %}"].each do |template|
      it "follows all of them for #{template}" do
        expect(usage(template).reads_field?("content")).to be true
      end
    end
  end

  {
    "{{ content }}" => nil,
    "{% assign d = docs | where_exp: \"d\", \"site.future or d.date <= site.time\" %}" => nil,
    "{{ site.time | date: '%Y' }}" => :year,
    "{{ 'now' | date: \"%Y\" }}" => :year,
    "{{ site.time | date: '%Y' }}{{ site.time | date_to_xmlschema }}" => :exact,
    "{% assign built = site.time %}" => :exact
  }.each do |template, expected|
    it "answers #{expected.inspect} for the clock in #{template}" do
      expect(usage(template).clock).to eq(expected)
    end
  end
end
