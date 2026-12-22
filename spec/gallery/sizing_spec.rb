# frozen_string_literal: true

require "spec_helper"

RSpec.describe JekyllImgFlow::Gallery::Sizing, :unit do
  let(:sizes) { { "thumb" => 120, "view" => 512, "big" => 2000 } }

  describe ".fit" do
    it "fits landscape images by width" do
      expect(described_class.fit(512, 4000, 3000)).to eq("width" => 512, "height" => 384)
    end

    it "fits portrait images by height" do
      expect(described_class.fit(512, 3000, 4000)).to eq("width" => 384, "height" => 512)
    end

    it "never enlarges" do
      expect(described_class.fit(2000, 700, 466)).to eq("width" => 700, "height" => 466)
    end

    it "keeps at least one pixel" do
      expect(described_class.fit(512, 4000, 1)).to eq("width" => 512, "height" => 1)
    end
  end

  describe ".variants" do
    let(:fixture) { File.join(__dir__, "../fixtures/originals/artificial-large.jpg") }

    it "returns thumb, view and big for a real image" do
      result = described_class.variants(fixture, sizes)
      expect(result.keys).to eq(%w[thumb view big])
      expect(result["thumb"]).to eq("width" => 120, "height" => 80)
      expect(result["view"]["width"]).to be <= 512
      expect(result["big"]["width"]).to be <= 2000
    end

    it "returns nil for an unreadable file" do
      path = File.join(Dir.mktmpdir, "broken.jpg")
      File.write(path, "not an image")
      expect(described_class.variants(path, sizes)).to be_nil
    end

    it "returns nil for a missing file" do
      expect(described_class.variants("/nonexistent/x.jpg", sizes)).to be_nil
    end

    it "returns nil when FastImage raises on an unreadable file" do
      path = File.join(Dir.mktmpdir, "broken.jpg")
      File.write(path, "x")
      allow(FastImage).to receive(:new).and_raise(FastImage::UnknownImageType, "unknown")

      expect(described_class.variants(path, sizes)).to be_nil
    end

    it "gives the upright size of a photo stored sideways (EXIF orientation 6)" do
      rotated = File.join(__dir__, "fixtures/rotated-gps.jpg") # stored 300x200
      expect(described_class.dimensions(rotated)).to eq([200, 300])
    end
  end
end
