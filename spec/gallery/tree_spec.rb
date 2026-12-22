# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe JekyllImgFlow::Gallery::Tree, :unit do
  let(:root) { Dir.mktmpdir("gallery-tree") }
  let(:site) { Jekyll::Site.new(Jekyll.configuration("source" => root, "quiet" => true)) }
  let(:extensions) { %w[jpg jpeg png] }

  after { FileUtils.rm_rf(root) }

  def touch(relative, content = "x")
    path = File.join(root, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def build
    described_class.build(root, extensions, site, "Gallery")
  end

  it "returns nil when the directory does not exist" do
    expect(described_class.build(File.join(root, "missing"), extensions, site, "G")).to be_nil
  end

  it "builds folders and photos with relative paths" do
    touch("a.jpg")
    touch("Japan/Kyoto/b.png")
    tree = build

    expect(tree.photos.map(&:path)).to eq(["a.jpg"])
    kyoto = tree.folders.first.folders.first
    expect(kyoto.path).to eq("Japan/Kyoto")
    expect(kyoto.photos.first).to have_attributes(path: "Japan/Kyoto/b.png", name: "b.png",
                                                  title: "b", extension: "png")
    expect(kyoto.photos.first.folder).to equal(kyoto)
  end

  it "counts photos recursively" do
    touch("Japan/a.jpg")
    touch("Japan/Kyoto/b.jpg")
    touch("Japan/Kyoto/c.jpg")
    expect(build.photo_count).to eq(3)
    expect(build.folders.first.photo_count).to eq(3)
  end

  it "sorts naturally and case-insensitively" do
    %w[IMG_10.jpg img_2.jpg IMG_1.jpg].each { |name| touch(name) }
    expect(build.photos.map(&:name)).to eq(%w[IMG_1.jpg img_2.jpg IMG_10.jpg])
  end

  it "ignores hidden entries, underscore entries, unsupported files and empty folders" do
    touch(".hidden.jpg")
    touch("_draft/x.jpg")
    touch("notes.txt")
    touch("Empty/readme.txt")
    touch("ok.jpg")
    tree = build
    expect(tree.photos.map(&:name)).to eq(["ok.jpg"])
    expect(tree.folders).to be_empty
  end

  it "skips symlinks" do
    touch("real.jpg")
    outside = Dir.mktmpdir("outside")
    File.write(File.join(outside, "secret.jpg"), "x")
    File.symlink(File.join(outside, "secret.jpg"), File.join(root, "link.jpg"))
    File.symlink(outside, File.join(root, "linked-dir"))
    expect(build.each_photo.map(&:name)).to eq(["real.jpg"])
  ensure
    FileUtils.rm_rf(outside)
  end

  it "assigns slugs to folders and photos" do
    touch("Åre ø/space name.jpg")
    tree = build
    expect(tree.folders.first.slug).to eq("aare-oe")
    expect(tree.folders.first.photos.first.slug).to eq("space-name")
    expect(tree.folders.first.segments).to eq(["aare-oe"])
  end

  it "keeps the extension in the slug when two photos differ only by extension" do
    touch("a.jpg")
    touch("a.png")
    expect(build.photos.map(&:slug)).to eq(%w[a-jpg a-png])
  end

  it "fails the build when a photo and a folder share a URL segment" do
    touch("japan.jpg")
    touch("Japan/b.jpg")
    expect { build }.to raise_error(Jekyll::Errors::FatalException, /Japan and japan\.jpg.*"japan"/)
  end

  describe "covers" do
    it "uses the first photo of the folder" do
      touch("Trip/b.jpg")
      touch("Trip/a.jpg")
      expect(build.folders.first.cover.name).to eq("a.jpg")
    end

    it "falls back to the first photo in a sub-folder" do
      touch("Trip/Day1/x.jpg")
      expect(build.folders.first.cover.path).to eq("Trip/Day1/x.jpg")
    end

    it "honours the sidecar cover relative to the folder" do
      touch("Trip/a.jpg")
      touch("Trip/Day1/x.jpg")
      touch("Trip/_index.md", "---\ncover: Day1/x.jpg\n---\n")
      expect(build.folders.first.cover.path).to eq("Trip/Day1/x.jpg")
    end

    it "ignores a sidecar cover that is not a photo of the folder" do
      touch("Trip/a.jpg")
      touch("Trip/_index.md", "---\ncover: nope.jpg\n---\n")
      expect(build.folders.first.cover.name).to eq("a.jpg")
    end
  end

  it "marks a folder and its photos gps-hidden from a sidecar gps: false, inherited by sub-folders" do
    touch("Japan/Kyoto/a.jpg")
    touch("Japan/_index.md", "---\ngps: false\n---\n")
    touch("Elsewhere/b.jpg")
    tree = build

    japan = tree.folders.find { |folder| folder.name == "Japan" }
    kyoto = japan.folders.first
    expect(japan.gps_hidden?).to be true
    expect(kyoto.gps_hidden?).to be true
    expect(kyoto.photos.first.gps_hidden?).to be true
    expect(tree.gps_hidden?).to be false
    elsewhere = tree.folders.find { |folder| folder.name == "Elsewhere" }
    expect(elsewhere.gps_hidden?).to be false
  end

  it "prunes folders that lost all photos" do
    touch("Trip/a.jpg")
    tree = build
    tree.folders.first.photos.clear
    tree.prune!
    expect(tree.folders).to be_empty
  end

  it "has no cover when neither the folder nor its sub-folders have photos" do
    root = JekyllImgFlow::Gallery::Folder.new("Root", "", nil)
    child = JekyllImgFlow::Gallery::Folder.new("Empty", "Empty", root)
    root.folders << child

    expect(root.cover).to be_nil
  end
end
