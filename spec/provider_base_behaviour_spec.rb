# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

# Minimal subclasses exercising the abstract hooks and default behaviour of
# BaseProvider, HttpBase and CliBase (the parts the real providers override).
module ProviderContractSpec
  class HttpProvider < JekyllImgFlow::Providers::HttpBase
    TIMEOUT = 5
    attr_reader :fetched

    def build_combined_url(input_path) = "http://example.test/#{File.basename(input_path)}"

    protected

    def service_url = "http://example.test"
    def fetch_and_save(url, output_path) = (@fetched = [url, output_path])
  end

  class AbstractHttp < JekyllImgFlow::Providers::HttpBase
    TIMEOUT = 5
  end

  class AbstractCli < JekyllImgFlow::Providers::CliBase
  end
end

RSpec.describe "Provider base classes", :unit do
  describe JekyllImgFlow::Providers::HttpBase do
    it "does nothing when executed without operations" do
      provider = ProviderContractSpec::AbstractHttp.new({})

      expect(provider.execute("in.jpg", "out.jpg")).to be_nil
    end

    it "builds the URL, fetches the output and resets the operations" do
      provider = ProviderContractSpec::HttpProvider.new({})
      provider.instance_variable_set(:@operations, [{ type: :resize, params: { width: 100 } }])

      expect(provider.execute("in.jpg", "out.jpg")).to eq("out.jpg")
      expect(provider.fetched).to eq(["http://example.test/in.jpg", "out.jpg"])
      expect(provider.operations).to be_empty
    end

    it "raises NotImplementedError for the abstract hooks" do
      provider = ProviderContractSpec::AbstractHttp.new({})

      expect { provider.send(:service_url) }.to raise_error(NotImplementedError)
      expect { provider.send(:build_combined_url, "in.jpg") }.to raise_error(NotImplementedError)
    end
  end

  describe JekyllImgFlow::Providers::CliBase do
    it "raises NotImplementedError when the subclass defines no commands" do
      provider = ProviderContractSpec::AbstractCli.new({})

      expect { provider.send(:build_commands, "in.jpg", "out.jpg") }
        .to raise_error(NotImplementedError)
    end

    it "removes the cleanup target and returns" do
      provider = ProviderContractSpec::AbstractCli.new({})
      Dir.mktmpdir do |dir|
        path = File.join(dir, "temp.jpg")
        File.write(path, "x")

        provider.send(:run_command, [:cleanup, path])

        expect(File).not_to exist(path)
      end
    end
  end

  describe JekyllImgFlow::Providers::BaseProvider do
    let(:provider) { described_class.new({}) }
    let(:fixture) { File.expand_path("fixtures/originals/artificial-small.jpg", __dir__) }

    it "reads image dimensions through FastImage" do
      expect(provider.send(:get_image_dimensions, fixture)).to eq(FastImage.size(fixture))
    end

    it "raises for a file whose dimensions cannot be read" do
      Dir.mktmpdir do |dir|
        path = File.join(dir, "broken.jpg")
        File.write(path, "not an image")
        allow(FastImage).to receive(:size).and_return(nil)

        expect { provider.send(:get_image_dimensions, path) }.to raise_error(ArgumentError)
      end
    end

    it "treats an unreadable image as not rotated" do
      cli_provider = ProviderContractSpec::AbstractCli.new({})
      Dir.mktmpdir do |dir|
        path = File.join(dir, "broken.jpg")
        File.write(path, "not an image")
        allow(FastImage).to receive(:new).and_raise(FastImage::FastImageException, "unreadable")

        expect(cli_provider.send(:rotated?, path)).to be false
      end
    end
  end

  describe "provider-specific helpers" do
    it "keeps the northeast smartcrop position in Sharp" do
      provider = JekyllImgFlow::Providers::Sharp.allocate

      expect(provider.send(:translate_position, "northeast")).to eq("northeast")
    end

    it "reads vips header dimensions and falls back to zero" do
      provider = JekyllImgFlow::Providers::Libvips.allocate
      ok = double("status", success?: true)
      bad = double("status", success?: false)
      allow(Open3).to receive(:capture3).with("vips", "header", "x.jpg", "width")
                                        .and_return(["800\n", "", ok])

      expect(provider.send(:vips_image_dimension, "x.jpg", "width")).to eq(800)

      allow(Open3).to receive(:capture3).and_return(["", "", bad])
      expect(provider.send(:vips_image_dimension, "x.jpg", "width")).to eq(0)

      allow(Open3).to receive(:capture3).and_raise(StandardError, "missing vips")
      expect(provider.send(:vips_image_dimension, "x.jpg", "width")).to eq(0)
    end

    it "warns once when ImageMagick processes SVGs without rsvg" do
      klass = JekyllImgFlow::Providers::Imagemagick
      klass.instance_variable_set(:@svg_warning_shown, nil)
      provider = klass.allocate
      allow(provider).to receive(:rsvg_available?).and_return(false)
      expect(Jekyll.logger).to receive(:warn).with("ImgFlow:", /rsvg delegate/).once

      provider.send(:warn_svg_performance)
      provider.send(:warn_svg_performance)
    end
  end
end
