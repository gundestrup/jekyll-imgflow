# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe JekyllImgFlow::Gallery::Sidecar, :unit do
  let(:dir) { Dir.mktmpdir("sidecar") }
  let!(:site) { Jekyll::Site.new(Jekyll.configuration("source" => dir, "quiet" => true)) }

  after { FileUtils.rm_rf(dir) }

  def write(content)
    File.write(File.join(dir, "_index.md"), content)
  end

  it "returns the empty sidecar when there is no file" do
    expect(described_class.read(dir, site)).to eq(described_class::EMPTY)
  end

  it "reads title, cover and the Markdown body" do
    write("---\ntitle: Japan trip\ncover: a.jpg\n---\nSome **intro**.\n")
    result = described_class.read(dir, site)
    expect(result["title"]).to eq("Japan trip")
    expect(result["cover"]).to eq("a.jpg")
    expect(result["intro_html"]).to include("<strong>intro</strong>")
  end

  it "does not evaluate Liquid in the body" do
    write("{{ site.title }} {% include evil.html %}\n")
    expect(described_class.read(dir, site)["intro_html"]).to include("{{ site.title }}")
  end

  it "accepts a body without front matter" do
    write("Just text\n")
    expect(described_class.read(dir, site)).to include("title" => nil, "intro_html" => a_string_including("Just text"))
  end

  it "rejects covers that escape the folder" do
    ["../x.jpg", "/etc/passwd", "a/../../x.jpg"].each do |cover|
      write("---\ncover: #{cover}\n---\n")
      expect(described_class.read(dir, site)["cover"]).to be_nil
    end
  end

  it "caps the title length and ignores non-string values" do
    write("---\ntitle: #{'x' * 500}\n---\n")
    expect(described_class.read(dir, site)["title"].length).to eq(200)
    write("---\ntitle: [1, 2]\ncover: 5\n---\n")
    expect(described_class.read(dir, site)).to include("title" => nil, "cover" => nil)
  end

  it "ignores a broken sidecar with a warning" do
    write("---\ntitle: [unclosed\n---\nbody\n")
    expect(Jekyll.logger).to receive(:warn).with("ImgFlow:", /sidecar ignored/)
    expect(described_class.read(dir, site)).to eq(described_class::EMPTY)
  end

  it "ignores a front matter that is not a mapping" do
    write("---\n- a\n- b\n---\nbody\n")
    expect(Jekyll.logger).to receive(:warn).with("ImgFlow:", /not a mapping/)
    expect(described_class.read(dir, site)["title"]).to be_nil
  end

  it "reads gps: false as the location suppression flag and ignores other values" do
    write("---\ngps: false\n---\n")
    expect(described_class.read(dir, site)["gps"]).to be(false)
    write("---\ngps: true\n---\n")
    expect(described_class.read(dir, site)["gps"]).to be_nil
    write("---\ntitle: T\n---\n")
    expect(described_class.read(dir, site)["gps"]).to be_nil
  end

  it "ignores oversized sidecars" do
    write("x" * (described_class::MAX_BYTES + 1))
    expect(Jekyll.logger).to receive(:warn).with("ImgFlow:", /larger than/)
    expect(described_class.read(dir, site)).to eq(described_class::EMPTY)
  end
end
