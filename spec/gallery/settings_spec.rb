# frozen_string_literal: true

require "spec_helper"

RSpec.describe JekyllImgFlow::Gallery::Settings, :unit do
  def settings_for(gallery, imgflow: {})
    site = Jekyll::Site.new(Jekyll.configuration(
                              "source" => Dir.pwd, "quiet" => true,
                              "imgflow" => imgflow.merge("gallery" => gallery)
                            ))
    described_class.new(JekyllImgFlow::Config.new(site))
  end

  it "is disabled by default and when the block is absent" do
    site = Jekyll::Site.new(Jekyll.configuration("source" => Dir.pwd, "quiet" => true))
    expect(described_class.enabled?(JekyllImgFlow::Config.new(site))).to be(false)
    expect(settings_for({}).enabled?).to be(false)
  end

  it "applies the documented defaults" do
    settings = settings_for({ "enabled" => true })
    expect(settings).to have_attributes(
      enabled?: true, url: "/gallery", title: "Gallery", collection: "gallery",
      layout: "default", originals: "assets/images/originals_gallery",
      output: "assets/images/optimized_gallery", format: "avif",
      sizes: { "thumb" => 120, "view" => 512, "big" => 2000 }
    )
    expect(settings.sitemap?).to be(false)
    expect(settings.exif?).to be(false)
  end

  it "defaults the film roll to 5 frames each side and validates it" do
    expect(settings_for({ "enabled" => true }).roll).to eq(5)
    expect(settings_for({ "enabled" => true, "roll" => 0 }).roll).to eq(0)
    [-1, "3", 1.5].each do |bad|
      expect { settings_for({ "enabled" => true, "roll" => bad }) }
        .to raise_error(ArgumentError, /roll must be an integer >= 0/)
    end
  end

  it "generates on half the cores by default and accepts a positive number of jobs" do
    allow(Etc).to receive(:nprocessors).and_return(8)
    expect(settings_for({ "enabled" => true }).jobs).to eq(4)
    allow(Etc).to receive(:nprocessors).and_return(1)
    expect(settings_for({ "enabled" => true }).jobs).to eq(1)
    expect(settings_for({ "enabled" => true, "jobs" => 6 }).jobs).to eq(6)
    [0, -1, "4", 1.5].each do |bad|
      expect { settings_for({ "enabled" => true, "jobs" => bad }) }
        .to raise_error(ArgumentError, /jobs must be a positive integer/)
    end
  end

  it "accepts exif as a boolean only" do
    expect(settings_for({ "enabled" => true, "exif" => true }).exif?).to be(true)
    expect { settings_for({ "enabled" => true, "exif" => "yes" }) }
      .to raise_error(ArgumentError, /exif must be true or false/)
  end

  it "reuses the main imgflow quality unless the gallery overrides it" do
    expect(settings_for({ "enabled" => true }, imgflow: { "quality" => 70 }).quality_for("big")).to eq(70)
    expect(settings_for({ "enabled" => true, "quality" => 60 }).quality_for("big")).to eq(60)
  end

  it "accepts a per-size quality map and falls back per missing role" do
    settings = settings_for({ "enabled" => true, "quality" => { "thumb" => 50, "big" => 80 } },
                            imgflow: { "quality" => 90 })
    expect([settings.quality_for("thumb"), settings.quality_for("view"),
            settings.quality_for("big")]).to eq([50, 90, 80])
  end

  it "normalizes the url and directories" do
    settings = settings_for({ "enabled" => true, "url" => "photos/", "originals" => "/pics/in/",
                              "output" => "pics/out" })
    expect(settings).to have_attributes(url: "/photos", originals: "pics/in", output: "pics/out")
    expect(settings_for({ "url" => "/" }).url).to eq("")
  end

  it "allows a custom base layout and none at all" do
    expect(settings_for({ "layout" => "page" }).layout).to eq("page")
    expect(settings_for({ "layout" => nil }).layout).to be_nil
  end

  it "applies the documented defaults for gps, location, dates, places and map" do
    settings = settings_for({ "enabled" => true })
    expect(settings.gps?).to be(false)
    expect(settings.gps_links).to eq(%w[openstreetmap google])
    expect(settings.gps_precision).to eq(3)
    expect(settings.location?).to be(false)
    expect(settings.location_level).to eq("country")
    expect(settings.location_max_distance_km).to eq(50)
    expect(settings.dates?).to be(false)
    expect(settings.dates_path).to eq("dates")
    expect(settings.places?).to be(false)
    expect(settings.places_path).to eq("places")
    expect(settings.map?).to be(false)
    expect(settings.map_path).to eq("map")
  end

  it "accepts the optional feature blocks" do
    settings = settings_for({ "enabled" => true, "exif" => true,
                              "gps" => { "enabled" => true, "links" => ["google"], "precision" => nil },
                              "location" => { "enabled" => true, "level" => "city", "max_distance_km" => 25 },
                              "dates" => { "enabled" => true, "path" => "when" },
                              "places" => { "enabled" => true, "path" => "where" },
                              "map" => { "enabled" => true, "path" => "plan" } })
    expect(settings).to have_attributes(gps?: true, gps_links: ["google"], gps_precision: nil,
                                        location?: true, location_level: "city",
                                        location_max_distance_km: 25,
                                        dates?: true, dates_path: "when",
                                        places?: true, places_path: "where",
                                        map?: true, map_path: "plan")
  end

  {
    "enabled yes" => [{ "enabled" => "yes" }, /enabled must be true or false/],
    "gps not a mapping" => [{ "gps" => "on" }, /gps must be a mapping/],
    "unknown gps key" => [{ "gps" => { "colour" => 1 } }, /gps has unknown key/],
    "bad gps link" => [{ "gps" => { "enabled" => true, "links" => ["bing"] } }, /gps\.links must be/],
    "empty gps links" => [{ "gps" => { "enabled" => true, "links" => [] } }, /gps\.links must be/],
    "bad gps precision" => [{ "gps" => { "enabled" => true, "precision" => -1 } }, /gps\.precision must be/],
    "bad location level" => [{ "location" => { "enabled" => true, "level" => "street" } }, /location\.level must be/],
    "zero max distance" => [{ "location" => { "enabled" => true, "max_distance_km" => 0 } }, /max_distance_km must be/],
    "location without exif" => [{ "enabled" => true, "location" => { "enabled" => true } },
                                /location\.enabled requires imgflow\.gallery\.exif/],
    "map without gps" => [{ "enabled" => true, "map" => { "enabled" => true } },
                          /map\.enabled requires imgflow\.gallery\.gps\.enabled/],
    "places without location" => [{ "enabled" => true, "places" => { "enabled" => true } },
                                  /places\.enabled requires imgflow\.gallery\.location\.enabled/],
    "bad dates path" => [{ "dates" => { "enabled" => true, "path" => "a/b" } }, /dates\.path must be/],
    "dates enabled not boolean" => [{ "dates" => { "enabled" => "yes" } }, /dates\.enabled must be true or false/],
    "unknown key" => [{ "colour" => 1 }, /unknown key/],
    "block not a mapping" => ["on", /must be a mapping/],
    "bad url" => [{ "url" => "/a b" }, /unsupported characters/],
    "bad collection" => [{ "collection" => "a b" }, /collection must match/],
    "empty title" => [{ "title" => "" }, /must be a non-empty string/],
    "bad format" => [{ "format" => "gif" }, /format must be one of/],
    "zero size" => [{ "sizes" => { "thumb" => 0 } }, /positive integer/],
    "string size" => [{ "sizes" => { "view" => "512" } }, /positive integer/],
    "unknown size role" => [{ "sizes" => { "huge" => 4000 } }, /unknown role/],
    "unordered sizes" => [{ "sizes" => { "thumb" => 600 } }, /thumb <= view <= big/],
    "quality too high" => [{ "quality" => 101 }, /quality must be 1\.\.100/],
    "unknown quality role" => [{ "quality" => { "huge" => 50 } }, /unknown role/]
  }.each do |name, (value, message)|
    it "rejects #{name}" do
      expect { settings_for(value) }.to raise_error(ArgumentError, message)
    end
  end
end
