# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "json"

# A build can be broken off at any moment: what is done must be on record, and an
# image that is half written must never pass for a finished one.
RSpec.describe "Broken-off builds", :unit do
  let(:dir) { Dir.mktmpdir("broken-off") }

  after { FileUtils.rm_rf(dir) }

  describe "manifest checkpoints" do
    let(:manifest) do
      site = Struct.new(:source, :dest, :config).new(dir, File.join(dir, "_site"), {})
      JekyllImgFlow::ManifestManager.new(site)
    end

    def saved
      JSON.parse(File.read(manifest.manifest_path))["images"].keys
    end

    def add(name)
      manifest.register_version(name, "/#{name}", { width: 1 }, :specialized, nil, "digest", "sharp")
    end

    it "saves at once, then at most once per interval" do
      clock = 100.0
      allow(Process).to receive(:clock_gettime).and_call_original
      allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC) { clock }

      add("a.jpg")
      manifest.checkpoint
      add("b.jpg")
      manifest.checkpoint
      expect(saved).to eq(["a.jpg"])

      clock += JekyllImgFlow::ManifestManager::CHECKPOINT_SECONDS
      manifest.checkpoint
      expect(saved).to eq(["a.jpg", "b.jpg"])
    end
  end

  describe "manifest checkpoints while pages render" do
    let(:manifest) do
      site = Struct.new(:source, :dest, :config).new(dir, File.join(dir, "_site"), {})
      JekyllImgFlow::ManifestManager.new(site)
    end

    it "wait for the full save once page usage has been reset" do
      manifest.register_version("a.jpg", "/a", { width: 1 }, :specialized, "page.md", "d", "sharp")
      manifest.reset_page_usage(["page.md"])
      manifest.checkpoint
      expect(File).not_to exist(manifest.manifest_path)

      manifest.save
      expect(File).to exist(manifest.manifest_path)
      File.delete(manifest.manifest_path)
      manifest.checkpoint
      expect(File).to exist(manifest.manifest_path)
    end
  end

  describe "half-written images" do
    let(:processor) { JekyllImgFlow::OperationProcessor.new(nil, nil) }
    let(:output) { File.join(dir, "photo.avif") }

    it "gets its final name only when it is complete" do
      processor.write_complete(output) do |partial|
        expect(File.extname(partial)).to eq(".avif")
        File.write(partial, "whole")
        expect(File).not_to exist(output)
      end

      expect(File.read(output)).to eq("whole")
    end

    it "leaves nothing behind when the tool fails half-way" do
      expect do
        processor.write_complete(output) do |partial|
          File.write(partial, "half")
          raise "killed"
        end
      end.to raise_error("killed")

      expect(Dir.children(dir)).to be_empty
    end
  end
end
