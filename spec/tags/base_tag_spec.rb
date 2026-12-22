# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe JekyllImgFlow::Tags::BaseTag, :unit do
  describe "#get_image_dimensions" do
    it "returns [nil, nil] for a missing file" do
      expect(described_class.allocate.send(:get_image_dimensions, "/nonexistent.jpg"))
        .to eq([nil, nil])
    end

    it "returns [nil, nil] when FastImage cannot read the file" do
      Dir.mktmpdir do |dir|
        path = File.join(dir, "broken.jpg")
        File.write(path, "not an image")
        allow(FastImage).to receive(:size).and_raise(FastImage::UnknownImageType, "unknown")

        expect(described_class.allocate.send(:get_image_dimensions, path)).to eq([nil, nil])
      end
    end
  end
end
