# frozen_string_literal: true

require "spec_helper"

RSpec.describe JekyllImgFlow::Gallery::Location, :unit do
  describe ".build" do
    it "prefers the photographer's own place tags" do
      entry = { "Country" => "Japan", "State" => "Kyoto", "City" => "Kyoto",
                "GeolocationCountry" => "Elsewhere" }

      expect(described_class.build(entry, nil, 50))
        .to eq("country" => "Japan", "region" => "Kyoto", "city" => "Kyoto")
    end

    it "falls back to exiftool's offline geolocation" do
      entry = { "GeolocationCountry" => "Japan", "GeolocationCountryCode" => "JP",
                "GeolocationRegion" => "Kyoto", "GeolocationCity" => "Kyoto",
                "GeolocationPosition" => "35.0116 135.7681" }
      gps = { "lat" => 35.0, "lon" => 135.7 }

      expect(described_class.build(entry, gps, 50))
        .to eq("country" => "Japan", "country_code" => "JP", "region" => "Kyoto", "city" => "Kyoto")
    end

    it "returns nothing when neither tags nor geolocation are present" do
      expect(described_class.build({}, { "lat" => 1, "lon" => 2 }, 50)).to be_nil
    end

    it "keeps a geolocation result when no position is available for the distance guard" do
      entry = { "GeolocationCountry" => "Japan" }

      expect(described_class.build(entry, { "lat" => 0, "lon" => 0 }, 1)).to eq("country" => "Japan")
    end

    it "drops a geolocation match further away than max_distance_km" do
      entry = { "GeolocationCountry" => "Portugal", "GeolocationPosition" => "0 1" }
      gps = { "lat" => 0.0, "lon" => 0.0 } # about 111 km from the match

      expect(described_class.build(entry, gps, 50)).to be_nil
      expect(described_class.build(entry, gps, 200)).to eq("country" => "Portugal")
    end

    it "does not apply the distance guard to photographer tags" do
      entry = { "Country" => "Japan" }

      expect(described_class.build(entry, { "lat" => 0, "lon" => 0 }, 1)).to eq("country" => "Japan")
    end

    it "sanitizes names and ignores non-string values" do
      entry = { "Country" => "Japan\u0000\n", "City" => 12, "State" => " " }

      expect(described_class.build(entry, nil, 50)).to eq("country" => "Japan")
    end
  end

  describe ".limited / .names / .text" do
    let(:place) do
      { "country" => "Japan", "country_code" => "JP", "region" => "Kyoto", "city" => "Kyoto" }
    end

    it "cuts the place to the configured level" do
      expect(described_class.limited(place, "country")).to eq("country" => "Japan", "country_code" => "JP")
      expect(described_class.limited(place, "region")).to include("region" => "Kyoto")
      expect(described_class.limited(place, "region")).not_to have_key("city")
      expect(described_class.limited(place, "city")).to include("city" => "Kyoto")
    end

    it "lists names coarse to fine and renders text fine to coarse without duplicates" do
      expect(described_class.names(place, "city")).to eq(%w[Japan Kyoto])
      expect(described_class.text(place, "city")).to eq("Kyoto, Japan")
      expect(described_class.text(place, "country")).to eq("Japan")
    end

    it "slugifies non-ASCII place names for the places URLs" do
      place = { "country" => "Danmark", "region" => "Rønne" }

      expect(described_class.path_parts(place, "region").last["slug"]).to eq("roenne")
    end

    it "builds URL parts with slugs" do
      expect(described_class.path_parts(place, "region"))
        .to eq([{ "name" => "Japan", "slug" => "japan" }, { "name" => "Kyoto", "slug" => "kyoto" }])
    end
  end

  describe ".distance_km" do
    it "computes the great-circle distance" do
      expect(described_class.distance_km(0, 0, 0, 0)).to eq(0)
      expect(described_class.distance_km(0, 0, 0, 1)).to be_within(0.5).of(111.19)
      expect(described_class.distance_km(35.0116, 135.7681, 34.6937, 135.5023)).to be_within(3).of(43)
    end
  end

  describe ".position" do
    it "parses both exiftool position separators and rejects garbage" do
      expect(described_class.position("35.0116 135.7681")).to eq("lat" => 35.0116, "lon" => 135.7681)
      expect(described_class.position("35.0116, 135.7681")).to eq("lat" => 35.0116, "lon" => 135.7681)
      expect(described_class.position("not a position")).to be_nil
      expect(described_class.position("95 0")).to be_nil
      expect(described_class.position(nil)).to be_nil
    end
  end
end
