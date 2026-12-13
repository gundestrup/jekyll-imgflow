# frozen_string_literal: true

require "spec_helper"
require_relative "../../lib/jekyll-imgflow/providers/imagemagick"

RSpec.describe JekyllImgFlow::Providers::Imagemagick, :unit do
  let(:provider) { described_class.new }

  describe "#svg_density" do
    it "defaults to 36 DPI when no resize operation is present" do
      provider.instance_variable_set(:@operations, [{ type: :format, format: "webp" }])

      expect(provider.send(:svg_density)).to eq(36)
    end

    it "scales with the largest resize width for quality rendering" do
      provider.instance_variable_set(:@operations, [
                                       { type: :resize, width: 400 },
                                       { type: :resize, width: 800 }
                                     ])

      # 2x the widest output, assuming ~10 inch viewBox: 800 * 2 / 10
      expect(provider.send(:svg_density)).to eq(160)
    end
  end

  describe "SVG input command construction" do
    it "places -density before the input so rasterization stays cheap" do
      provider.instance_variable_set(:@operations, [{ type: :resize, width: 400 }])

      command = provider.send(:build_combined_imagemagick_command, "/input.svg", "/output.webp")

      expect(command).to include("-density 80")
      expect(command.index("-density")).to be < command.index("/input.svg")
    end

    it "omits -density for raster inputs" do
      provider.instance_variable_set(:@operations, [{ type: :resize, width: 400 }])

      command = provider.send(:build_combined_imagemagick_command, "/input.jpg", "/output.webp")

      expect(command).not_to include("-density")
    end
  end

  describe "#rsvg_available?" do
    it "memoizes the delegate detection and only shells out once" do
      described_class.instance_variable_set(:@rsvg_available, nil)

      expect(Open3).to receive(:capture3).with("magick", "-list", "delegate").once
                                         .and_return(["rsvg-convert", "", instance_double(Process::Status, success?: true)])

      2.times { provider.send(:rsvg_available?) }
    ensure
      described_class.instance_variable_set(:@rsvg_available, nil)
    end
  end

  describe "#warn_svg_performance" do
    it "warns at most once per build" do
      described_class.instance_variable_set(:@svg_warning_shown, nil)
      described_class.instance_variable_set(:@rsvg_available, true)
      provider.instance_variable_set(:@operations, [{ type: :resize, width: 400 }])
      allow(Jekyll.logger).to receive(:info)

      2.times { provider.send(:warn_svg_performance) }

      expect(Jekyll.logger).to have_received(:info).once
    ensure
      described_class.instance_variable_set(:@svg_warning_shown, nil)
    end
  end
end
