# frozen_string_literal: true

require "spec_helper"

RSpec.describe JekyllImgFlow::Gallery::SearchIntegration, :unit do
  let(:gallery) { { "enabled" => true } }

  def wired(config)
    described_class.configure({ "imgflow" => { "gallery" => gallery } }.merge(config))
  end

  def search_settings(config)
    wired(config)["client_search"]
  end

  it "searches posts and the gallery when only the plugin is listed" do
    expect(search_settings("plugins" => ["jekyll-client-search"]))
      .to eq("collections" => %w[posts gallery], "passthrough_fields" => ["icon_url"],
             "icon_field" => "icon_url")
  end

  it "searches the gallery when the plugin was loaded from the Gemfile" do
    stub_const("Jekyll::ClientSearch", Module.new)

    expect(search_settings({})).to include("collections" => %w[posts gallery])
  end

  it "adds the gallery to the listed collections and keeps the other settings" do
    search = search_settings("client_search" => { "collections" => ["docs"], "engine" => "x",
                                                  "icon_field" => "logo" })

    expect(search).to include("collections" => %w[docs gallery], "engine" => "x",
                              "icon_field" => "logo")
  end

  it "does not add the collection or icon_url twice" do
    given = { "client_search" => { "collections" => %w[posts gallery],
                                   "passthrough_fields" => ["author", { "icon_url" => "t" }] } }

    search = search_settings(given)

    expect(search["collections"]).to eq(%w[posts gallery])
    expect(search["passthrough_fields"]).to eq(["author", { "icon_url" => "t" }])
  end

  it "uses the configured gallery collection name" do
    gallery["collection"] = "photos"

    expect(search_settings("client_search" => {})["collections"]).to eq(%w[posts photos])
  end

  [
    ["there is no search plugin", {}],
    ["client_search is false", { "client_search" => false }],
    ["client_search is disabled", { "client_search" => { "enabled" => false } }]
  ].each do |name, config|
    it "does nothing when #{name}" do
      expect(wired(config)).to eq({ "imgflow" => { "gallery" => gallery } }.merge(config))
    end
  end

  [{ "enabled" => false }, { "enabled" => true, "search" => false },
   { "enabled" => true, "nonsense" => 1 }].each do |settings|
    it "does nothing with gallery settings #{settings}" do
      gallery.replace(settings)

      expect(search_settings("client_search" => {})).to eq({})
    end
  end

  context "with a jekyll-client-search that has no per-page switches" do
    before { stub_const("Jekyll::ClientSearch::RelatedConfiguration", Class.new) }

    it "leaves the gallery out while related articles are on, and says why" do
      allow(Jekyll.logger).to receive(:warn)

      search = search_settings("client_search" => { "related" => { "enabled" => true } })

      expect(search).not_to have_key("collections")
      expect(Jekyll.logger).to have_received(:warn).with("ImgFlow gallery:", /update/)
    end

    it "adds it when related articles are off" do
      expect(search_settings("client_search" => {})["collections"]).to eq(%w[posts gallery])
    end
  end

  it "is applied while Jekyll reads the configuration, before the site exists" do
    config = Jekyll.configuration("imgflow" => { "gallery" => gallery },
                                  "client_search" => {})

    expect(config["client_search"]["collections"]).to eq(%w[posts gallery])
  end
end
