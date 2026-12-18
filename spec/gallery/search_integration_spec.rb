# frozen_string_literal: true

require "spec_helper"

RSpec.describe JekyllImgFlow::Gallery::SearchIntegration, :unit do
  let(:site) { instance_double(Jekyll::Site, config: config) }

  context "when client_search lists the gallery collection" do
    let(:config) { { "client_search" => { "collections" => %w[posts gallery] } } }

    it "adds icon_url to the passthrough fields and sets icon_field" do
      described_class.configure(site, "gallery")
      expect(config["client_search"]).to include("passthrough_fields" => ["icon_url"],
                                                 "icon_field" => "icon_url")
    end

    it "keeps existing fields and does not add icon_url twice" do
      config["client_search"]["passthrough_fields"] = ["author", { "icon_url" => "thumb" }]
      2.times { described_class.configure(site, "gallery") }
      expect(config["client_search"]["passthrough_fields"]).to eq(["author", { "icon_url" => "thumb" }])
    end

    it "does not override a configured icon_field" do
      config["client_search"]["icon_field"] = "logo"
      described_class.configure(site, "gallery")
      expect(config["client_search"]["icon_field"]).to eq("logo")
    end
  end

  [
    ["client_search is missing", {}],
    ["client_search is false", { "client_search" => false }],
    ["the gallery collection is not indexed", { "client_search" => { "collections" => ["posts"] } }]
  ].each do |name, cfg|
    it "does nothing when #{name}" do
      expect { described_class.configure(instance_double(Jekyll::Site, config: cfg), "gallery") }
        .not_to(change { Marshal.load(Marshal.dump(cfg)) })
    end
  end
end
