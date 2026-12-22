# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe JekyllImgFlow::IntrinsicDimensions, :unit do
  let(:harness_class) do
    Class.new do
      include JekyllImgFlow::IntrinsicDimensions

      attr_accessor :attributes, :context
    end
  end

  let(:fixture) { File.expand_path("fixtures/originals/artificial-small.jpg", __dir__) }

  def harness_for(source_dir)
    harness = harness_class.new
    harness.attributes = { img: {}, alt: nil }
    harness.context = double("context", registers: { site: double("site", source: source_dir,
                                                                          dest: File.join(source_dir, "_site")) })
    harness
  end

  it "reads the pixel size of a generated file in the site" do
    Dir.mktmpdir do |dir|
      output = File.join(dir, "assets", "out", "photo-400-abc.jpg")
      FileUtils.mkdir_p(File.dirname(output))
      FileUtils.cp(fixture, output)

      expect(harness_for(dir).send(:resolve_intrinsic_size, "/assets/out/photo-400-abc.jpg"))
        .to eq(FastImage.size(fixture))
    end
  end

  it "returns nil when the image cannot be read" do
    Dir.mktmpdir do |dir|
      output = File.join(dir, "assets", "out", "broken.jpg")
      FileUtils.mkdir_p(File.dirname(output))
      File.write(output, "not an image")
      allow(FastImage).to receive(:size).and_raise(FastImage::UnknownImageType, "unknown")

      expect(harness_for(dir).send(:resolve_intrinsic_size, "/assets/out/broken.jpg")).to be_nil
    end
  end

  it "returns nil without a site context" do
    harness = harness_class.new
    harness.context = nil

    expect(harness.send(:resolve_intrinsic_size, "/assets/x.jpg")).to be_nil
  end
end
