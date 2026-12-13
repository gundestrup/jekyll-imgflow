# frozen_string_literal: true

require "spec_helper"
require_relative "../../lib/jekyll-imgflow/providers/libvips"

RSpec.describe JekyllImgFlow::Providers::Libvips, :unit do
  let(:provider) { described_class.new }

  # Helper: flatten command arrays to a single string for assertion
  def cmd_str(commands)
    commands.map { |cmd| cmd.is_a?(Array) ? cmd.join(" ") : cmd.to_s }.join(" && ")
  end

  describe "#build_alpha_pipeline" do
    it "builds crop+resize base for alpha pipeline" do
      provider.instance_variable_set(:@operations, [
                                       { type: :crop, ratio: "1:1", options: { calculated_width: 200, calculated_height: 200,
                                                                               calculated_x: 0, calculated_y: 0 } },
                                       { type: :resize, width: 100, height: 100, options: { scale_x: 0.5, scale_y: 0.5 } },
                                       { type: :alpha_opacity, opacity: 0.5 }
                                     ])

      result = provider.build_alpha_pipeline("/input.jpg", "/output.jpg", true, true)
      flat = cmd_str(result)
      expect(flat).to include("extract_area")
      expect(flat).to include("thumbnail")
      expect(flat).to include("linear")
      expect(result).to include([:cleanup, "/input.tmp_base.jpg"])
    end

    it "builds crop-only base for alpha pipeline" do
      provider.instance_variable_set(:@operations, [
                                       { type: :crop, ratio: "1:1", options: { calculated_width: 200, calculated_height: 200,
                                                                               calculated_x: 0, calculated_y: 0 } },
                                       { type: :alpha_opacity, opacity: 0.5 }
                                     ])

      result = provider.build_alpha_pipeline("/input.jpg", "/output.jpg", true, false)
      flat = cmd_str(result)
      expect(flat).to include("extract_area")
      expect(flat).to include("linear")
      expect(result).to include([:cleanup, "/input.tmp_base.jpg"])
    end
  end

  describe "#build_sequential_crop_resize SVG branch" do
    it "uses a single thumbnail command with attention crop for SVG inputs" do
      provider.instance_variable_set(:@operations, [
                                       { type: :resize, width: 300, height: 200 }
                                     ])

      result = provider.build_sequential_crop_resize("/input.svg", "/output.webp")

      expect(result.length).to eq(1)
      flat = result.first.join(" ")
      expect(flat).to include("thumbnail")
      expect(flat).to include("--crop=attention")
      expect(flat).to include("--height=200")
    end
  end

  describe "#build_svg_crop_pipeline" do
    it "builds a thumbnail crop pipeline using crop geometry dimensions" do
      provider.instance_variable_set(:@operations, [
                                       { type: :crop, ratio: "1:1", options: { calculated_width: 500, calculated_height: 400 } }
                                     ])

      result = provider.build_svg_crop_pipeline("/input.svg", "/output.webp")

      expect(result.length).to eq(1)
      flat = result.first.join(" ")
      expect(flat).to include("thumbnail")
      expect(flat).to include("500")
      expect(flat).to include("--height=400")
      expect(flat).to match(/--crop=(attention|entropy|centre|low|high)/)
    end
  end

  describe "#build_watermark_pipeline with crop only" do
    it "builds crop command as base for watermark" do
      provider.instance_variable_set(:@operations, [
                                       { type: :crop, ratio: "1:1", options: { calculated_width: 200, calculated_height: 200,
                                                                               calculated_x: 0, calculated_y: 0 } },
                                       { type: :watermark, watermark_path: "/wm.png", options: { position: "center", opacity: nil } }
                                     ])

      result = provider.build_watermark_pipeline("/input.jpg", "/output.jpg", true, false)
      flat = cmd_str(result)
      expect(flat).to include("extract_area")
      expect(flat).to include("composite2")
      expect(result).to include([:cleanup, "/input.tmp_base.jpg"])
    end
  end

  describe "#build_watermark_pipeline with alpha" do
    it "applies alpha before watermark" do
      provider.instance_variable_set(:@operations, [
                                       { type: :watermark, watermark_path: "/wm.png", options: { position: "center", opacity: nil } },
                                       { type: :alpha_opacity, opacity: 0.5 }
                                     ])

      result = provider.build_watermark_pipeline("/input.jpg", "/output.jpg", false, false)
      flat = cmd_str(result)
      expect(flat).to include("linear")
      expect(flat).to include("composite2")
    end
  end

  describe "#position_to_vips_xy" do
    it "translates southwest position" do
      result = provider.position_to_vips_xy("southwest", "/base.jpg", "/wm.png")
      expect(result).to include("--x")
      expect(result).to include("0")
      expect(result).to include("--y")
    end

    it "translates southeast position" do
      result = provider.position_to_vips_xy("southeast", "/base.jpg", "/wm.png")
      expect(result).to include("--x")
      expect(result).to include("--y")
    end

    it "translates northeast position" do
      result = provider.position_to_vips_xy("northeast", "/base.jpg", "/wm.png")
      expect(result).to include("--x")
      expect(result).to include("--y")
      expect(result).to include("0")
    end

    it "defaults to northwest for unknown positions" do
      result = provider.position_to_vips_xy("unknown", "/base.jpg", "/wm.png")
      expect(result).to eq(["--x", "0", "--y", "0"])
    end
  end
end
