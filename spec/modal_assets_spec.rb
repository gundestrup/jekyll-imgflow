# frozen_string_literal: true

require "spec_helper"

RSpec.describe JekyllImgFlow::ModalWrapper, :unit do
  # A minimal harness mixing in the module, the way HtmlGenerator uses it.
  let(:harness_class) do
    Class.new do
      include JekyllImgFlow::ModalWrapper

      attr_accessor :attributes, :results, :config, :markup_format

      def html_path(path) = path
      def escape_attr_value(value) = value
    end
  end

  let(:harness) do
    new_harness
  end

  def new_harness(modal_results: [], results: ["/out/photo-400-abc.webp"], alt: nil)
    harness = harness_class.new
    harness.attributes = { modal_results: modal_results, img: {}, alt: alt }
    harness.results = results
    harness.config = double("config", fallback_format: "jpg",
                                      sizes: { "lg" => 800 }, image_modal: true)
    harness.markup_format = "auto"
    harness
  end

  it "picks the fallback-format variant when one exists" do
    harness = new_harness(modal_results: ["/out/photo-800-abc.jpg", "/out/photo-800-abc.avif"])

    expect(harness.modal_image_path).to eq("/out/photo-800-abc.jpg")
  end

  it "falls back to the last generated result when no fallback-format variant exists" do
    harness = new_harness(modal_results: ["/out/photo-800-abc.avif"])

    expect(harness.modal_image_path).to eq("/out/photo-400-abc.webp")
  end

  it "uses the tag results when the modal produced nothing" do
    expect(harness.modal_image_path).to eq("/out/photo-400-abc.webp")
  end

  it "wraps the html in a modal trigger with formats and alt" do
    harness = new_harness(
      modal_results: ["/out/photo-800-abc.avif", "/out/photo-800-abc.jpg"], alt: "A photo"
    )

    html = harness.wrap_with_modal("<img>")

    expect(html).to include('href="/out/photo-800-abc.jpg"', "data-imgflow-modal",
                            'data-imgflow-modal-formats="avif,webp"',
                            'data-imgflow-alt="A photo"')
  end

  it "disables the modal when an explicit link is set" do
    harness.attributes = { link: "/x.jpg", img: {} }

    expect(harness.modal_enabled?).to be false
  end
end
