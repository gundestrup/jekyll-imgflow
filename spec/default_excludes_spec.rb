# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe JekyllImgFlow::DefaultExcludes do
  around do |example|
    Dir.mktmpdir("imgflow-default-excludes") do |dir|
      @dir = dir
      example.run
    end
  end

  def configuration(extra = {})
    Jekyll.configuration({ "source" => @dir, "destination" => File.join(@dir, "_site"),
                           "quiet" => true }.merge(extra))
  end

  it "excludes the generated directories while the configuration is read" do
    exclude = configuration["exclude"]

    expect(exclude).to include("assets/images/optimized/", ".cache/imgflow/")
    expect(exclude).not_to include("assets/images/optimized_gallery/")
  end

  it "adds the gallery output when the gallery is enabled, once" do
    exclude = configuration("imgflow" => { "gallery" => { "enabled" => true } })["exclude"]

    expect(exclude.count("assets/images/optimized_gallery/")).to eq(1)
  end

  it "leaves the configuration unchanged after site creation, so Jekyll keeps its disk cache" do
    allow(Jekyll::Cache).to receive(:clear).and_call_original
    config = configuration("imgflow" => { "gallery" => { "enabled" => true } })

    2.times { Jekyll::Site.new(config).reset }

    # First build: no stored configuration yet. Afterwards it must match.
    expect(Jekyll::Cache).to have_received(:clear).at_most(:once)
  end
end
