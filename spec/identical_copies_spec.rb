# frozen_string_literal: true

require "spec_helper"

RSpec.describe JekyllImgFlow::IdenticalCopies, :unit do
  let(:source_dir) { create_test_dir("identical_copies_test") }
  let(:dest) { File.join(source_dir, "_site") }
  let(:site) do
    Jekyll::Site.new(Jekyll.configuration(
                       "source" => source_dir, "destination" => dest,
                       "imgflow" => TEST_CONFIG["imgflow"]
                     ))
  end

  after { FileUtils.rm_rf(source_dir) }

  def source_file(name, content = "image bytes")
    path = File.join(source_dir, "assets", name)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
    File.utime(Time.at(1_700_000_000), Time.at(1_700_000_000), path)
    path
  end

  # A fresh StaticFile with Jekyll's in-memory copy record emptied: what a new
  # `jekyll build` or `jekyll serve` process sees.
  def write_in_new_process(name, klass = Jekyll::StaticFile)
    [Jekyll::StaticFile, klass].each(&:reset_cache) # each class keeps its own record
    klass.new(site, source_dir, "/assets", name).write(dest)
  end

  def dest_inode(name)
    File.stat(File.join(dest, "assets", name)).ino
  end

  it "copies an image that is not in the destination yet" do
    source_file("photo.webp")

    expect(write_in_new_process("photo.webp")).to be true
    expect(File.mtime(File.join(dest, "assets/photo.webp")).to_i).to eq(1_700_000_000)
  end

  it "leaves an identical copy alone in a new process" do
    source_file("photo.webp")
    write_in_new_process("photo.webp")
    before = dest_inode("photo.webp")

    expect(write_in_new_process("photo.webp")).to be false
    expect(dest_inode("photo.webp")).to eq(before)
  end

  it "copies again when the source changed, even at the same size" do
    path = source_file("photo.jpg", "aaaa")
    write_in_new_process("photo.jpg")
    File.write(path, "bbbb")
    File.utime(Time.at(1_700_000_100), Time.at(1_700_000_100), path)

    expect(write_in_new_process("photo.jpg")).to be true
    expect(File.read(File.join(dest, "assets/photo.jpg"))).to eq("bbbb")
  end

  it "copies again when the copy in the destination has another size" do
    source_file("photo.png")
    write_in_new_process("photo.png")
    copy = File.join(dest, "assets/photo.png")
    File.write(copy, "truncated")
    File.utime(Time.at(1_700_000_000), Time.at(1_700_000_000), copy)

    expect(write_in_new_process("photo.png")).to be true
    expect(File.read(copy)).to eq("image bytes")
  end

  it "keeps Jekyll's own behaviour for files that are not images" do
    source_file("site.css")
    write_in_new_process("site.css")

    expect(write_in_new_process("site.css")).to be true
  end

  it "keeps Jekyll's own behaviour for StaticFile subclasses" do
    subclass = Class.new(Jekyll::StaticFile)
    source_file("photo.avif")
    write_in_new_process("photo.avif", subclass)

    expect(write_in_new_process("photo.avif", subclass)).to be true
  end
end
