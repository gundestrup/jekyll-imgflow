# frozen_string_literal: true

require "spec_helper"

RSpec.describe JekyllImgFlow::Gallery::Gps, :unit do
  describe ".round" do
    it "rounds to the configured decimals" do
      expect(described_class.round({ "lat" => 35.01161, "lon" => 135.76812 }, 3))
        .to eq("lat" => 35.012, "lon" => 135.768)
    end

    it "keeps full precision when precision is nil" do
      coords = { "lat" => 35.01161, "lon" => 135.76812 }
      expect(described_class.round(coords, nil)).to eq(coords)
    end
  end

  describe ".format" do
    it "formats with fixed decimals or as-is when nil" do
      expect(described_class.format(35.5, 3)).to eq("35.500")
      expect(described_class.format(35.5, nil)).to eq("35.5")
    end
  end

  describe ".links" do
    let(:coords) { { "lat" => 35.0116, "lon" => 135.7681 } }

    it "builds both providers' links from formatted numbers" do
      links = described_class.links(coords, %w[openstreetmap google], 3)

      expect(links).to eq([
                            { "name" => "OpenStreetMap",
                              "url" => "https://www.openstreetmap.org/?mlat=35.012&mlon=135.768#map=15/35.012/135.768" },
                            { "name" => "Google Maps",
                              "url" => "https://www.google.com/maps?q=35.012,135.768" }
                          ])
    end

    it "honours the configured provider order and ignores unknown names" do
      links = described_class.links(coords, %w[google unknown], 3)

      expect(links.map { |link| link["name"] }).to eq(["Google Maps"])
    end

    it "keeps full precision when precision is nil" do
      links = described_class.links({ "lat" => -33.8568, "lon" => 151.2153 }, ["google"], nil)

      expect(links.first["url"]).to eq("https://www.google.com/maps?q=-33.8568,151.2153")
    end
  end
end
