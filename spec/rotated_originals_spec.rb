# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "open3"

# The fixture is stored 300x200 with EXIF orientation 6 and a GPS position. Upright it
# is 200x300, navy on the left and orange on the right.
RSpec.describe "Rotated originals", :integration, :system do
  let(:dir) { Dir.mktmpdir("rotated") }
  let(:original) { File.join(dir, "turned.jpg") }
  let(:output) { File.join(dir, "out.jpg") }

  before do
    FileUtils.cp(File.join(__dir__, "gallery/fixtures/rotated-gps.jpg"), original)
  end

  after { FileUtils.rm_rf(dir) }

  def provider_for(name)
    skip "#{name} not available" unless provider_available_for_test?(name)

    config = JekyllImgFlow::Config.new(MockSite.new(TEST_CONFIG))
    JekyllImgFlow::Providers.const_get(name.capitalize).new(config)
  end

  # Red and blue of the leftmost and rightmost third of the picture.
  def expect_upright(file, width, height)
    expect(FastImage.size(file)).to eq([width, height])
    expect(File.binread(file)).not_to include("Exif")
    pixels, _, status = Open3.capture3("magick", file, "-resize", "3x1!", "-depth", "8", "rgb:-")
    skip "magick is needed to read pixels" unless status.success?

    bytes = pixels.bytes
    expect(bytes[2]).to be > bytes[0]
    expect(bytes[6]).to be > bytes[8]
  end

  TestEnvironment::CLI_PROVIDERS.each do |name|
    context "with #{name}" do
      let(:provider) { provider_for(name) }

      def run
        yield provider
        provider.execute(original, output)
      end

      it "resizes to the asked width" do
        run { |p| p.resize(100, nil) }
        expect_upright(output, 100, 150)
      end

      it "resizes to a width and height" do
        run { |p| p.resize(100, 150) }
        expect_upright(output, 100, 150)
      end

      it "crops in upright coordinates" do
        run { |p| p.crop(nil, x: 0, y: 100, width: 200, height: 200) }
        expect_upright(output, 200, 200)
      end

      it "crops and then resizes" do
        run do |p|
          p.crop(nil, x: 0, y: 100, width: 200, height: 200)
          p.resize(100, 100)
        end
        expect_upright(output, 100, 100)
      end

      it "turns the picture upright when only converting it" do
        run { |p| p.quality(80) }
        expect_upright(output, 200, 300)
      end
    end
  end

  describe "libvips metadata option" do
    let(:provider) { JekyllImgFlow::Providers::Libvips.new(JekyllImgFlow::Config.new(MockSite.new(TEST_CONFIG))) }

    around do |example|
      known = JekyllImgFlow::Providers::Libvips.metadata_option
      JekyllImgFlow::Providers::Libvips.metadata_option = nil
      example.run
      JekyllImgFlow::Providers::Libvips.metadata_option = known
    end

    { "vips-8.14.1" => "strip", "vips-8.15.0" => "keep=icc" }.each do |version, option|
      it "is #{option} for #{version}" do
        allow(Open3).to receive(:capture3).with("vips", "--version").and_return([version, "", nil])
        expect(provider.metadata_save_option).to eq(option)
      end
    end
  end
end
