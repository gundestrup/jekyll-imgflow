# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe JekyllImgFlow::Gallery::Exif, :unit do
  let(:exiftool?) { system("exiftool -ver", out: File::NULL, err: File::NULL) }

  # Mirrors the manifest's metadata contract in memory (the real
  # ManifestManager is covered in manifest_manager_spec).
  let(:manifest) do
    Class.new do
      attr_reader :stored

      def initialize = @stored = {}

      def metadata_for(key, path, fields)
        return unless File.file?(path)

        entry = @stored[key]
        stat = File.stat(path)
        return unless entry && entry[:fields] == fields && entry[:size] == stat.size &&
                      (entry[:mtime] - stat.mtime.to_f).abs < 0.001

        entry[:data]
      end

      def store_metadata(key, path, fields, data)
        stat = File.stat(path)
        @stored[key] = { fields: fields, mtime: stat.mtime.to_f, size: stat.size, data: data }
      end
    end.new
  end

  describe ".parse" do
    it "keeps only the whitelisted camera fields and drops everything else" do
      json = [{ "SourceFile" => "/p/a.jpg", "Make" => "Canon", "Model" => "Canon EOS R5",
                "FNumber" => 4, "ExposureTime" => "2", "GPSLatitude" => "55 deg", "ISO" => 200 }].to_json

      result = described_class.parse(json)

      expect(result["/p/a.jpg"]).to eq(
        "exif" => [
          { "label" => "Camera", "value" => "Canon EOS R5" },
          { "label" => "Aperture", "value" => "f/4" },
          { "label" => "Shutter", "value" => "2 s" },
          { "label" => "ISO", "value" => "200" }
        ]
      )
      expect(result.to_s).not_to include("GPS")
    end

    it "joins make and model when the model does not repeat the make" do
      json = [{ "SourceFile" => "/p/a.jpg", "Make" => "SONY", "Model" => "ILCE-7M3" }].to_json

      expect(described_class.parse(json)["/p/a.jpg"]["exif"].first["value"]).to eq("SONY ILCE-7M3")
    end

    it "removes control characters and caps the length" do
      json = [{ "SourceFile" => "/p/a.jpg", "LensModel" => "Lens\u0000\n#{'x' * 500}" }].to_json

      value = described_class.parse(json)["/p/a.jpg"]["exif"].first["value"]

      expect(value.length).to be <= 120
      expect(value).not_to match(/[[:cntrl:]]/)
    end

    it "skips photos without any of the fields" do
      expect(described_class.parse([{ "SourceFile" => "/p/a.jpg" }].to_json)).to eq({})
    end

    it "keeps date taken and keywords when present" do
      json = [{ "SourceFile" => "/p/a.jpg", "DateTimeOriginal" => "2024-06-14 09:12",
                "Keywords" => ["kyoto", "temple; shrine", "kyoto", "x" * 500] }].to_json

      data = described_class.parse(json)["/p/a.jpg"]

      expect(data["date"]).to eq("2024-06-14 09:12")
      expect(data["keywords"].first(3)).to eq(%w[kyoto temple shrine])
      expect(data["keywords"].last.length).to be <= 120
    end

    it "keeps valid GPS coordinates and drops out-of-range ones" do
      good = [{ "SourceFile" => "/p/a.jpg", "GPSLatitude" => 55.6, "GPSLongitude" => 12.5 }].to_json
      bad = [{ "SourceFile" => "/p/a.jpg", "GPSLatitude" => 95, "GPSLongitude" => 12.5 }].to_json

      expect(described_class.parse(good)["/p/a.jpg"]["gps"]).to eq("lat" => 55.6, "lon" => 12.5)
      expect(described_class.parse(bad)).to eq({})
    end

    it "builds a place only when location is enabled, photographer tags first" do
      json = [{ "SourceFile" => "/p/a.jpg", "Country" => "Japan", "City" => "Kyoto",
                "GPSLatitude" => 35.0, "GPSLongitude" => 135.7,
                "GeolocationCountry" => "Elsewhere", "GeolocationCity" => "Away" }].to_json

      expect(described_class.parse(json)["/p/a.jpg"]).not_to have_key("place")
      expect(described_class.parse(json, location_max_km: 50)["/p/a.jpg"]["place"])
        .to eq("country" => "Japan", "city" => "Kyoto")
    end

    it "applies the distance guard to exiftool's comma-separated geolocation position" do
      json = [{ "SourceFile" => "/p/a.jpg", "GPSLatitude" => 55.0, "GPSLongitude" => 12.0,
                "GeolocationCountry" => "Denmark", "GeolocationPosition" => "0.0, 0.0" }].to_json

      expect(described_class.parse(json, location_max_km: 50)["/p/a.jpg"]).not_to have_key("place")
    end

    it "warns and returns nothing for invalid output" do
      expect(Jekyll.logger).to receive(:warn).with("ImgFlow gallery:", /could not parse/)

      expect(described_class.parse("not json")).to eq({})
    end
  end

  describe ".tags_for and .command" do
    it "adds the GPS tags only when gps or location is requested" do
      expect(described_class.tags_for).to eq(described_class::BASE_TAGS)
      gps_tags = described_class.tags_for(gps: true)
      expect(gps_tags).to include(*described_class::GPS_TAGS)
      expect(gps_tags).not_to include("GeolocationCity")
      location_tags = described_class.tags_for(location: true)
      expect(location_tags).to include(*described_class::GPS_TAGS, *described_class::LOCATION_TAGS)
    end

    it "requests numeric GPS values and the geolocation lookup only with location" do
      expect(described_class.command(described_class::BASE_TAGS, false))
        .to include("-@", "-", "-DateTimeOriginal")
      expect(described_class.command(described_class::BASE_TAGS, false)).not_to include("GPSLatitude#")
      with_gps = described_class.command(described_class.tags_for(gps: true), false)
      expect(with_gps).to include("-GPSLatitude#", "-GPSLongitude#")
      expect(with_gps).not_to include("-api")
      with_location = described_class.command(described_class.tags_for(location: true), true)
      expect(with_location).to include("-api", "geolocation", "-GeolocationCity")
    end
  end

  describe ".read" do
    it "warns and returns nothing when exiftool fails" do
      status = instance_double(Process::Status, exitstatus: 2)
      allow(Open3).to receive(:capture3).and_return(["", "boom", status])
      expect(Jekyll.logger).to receive(:warn).with("ImgFlow gallery:", /exiftool failed/)

      expect(described_class.read([["k", "/p/a.jpg"]], manifest: manifest)).to eq({})
    end

    it "warns once and returns nothing when exiftool is not installed" do
      allow(Open3).to receive(:capture3).and_raise(Errno::ENOENT)
      expect(Jekyll.logger).to receive(:warn).with("ImgFlow gallery:", /not installed/)

      expect(described_class.read([["k", "/p/a.jpg"]], manifest: manifest)).to eq({})
    end

    it "never passes paths containing line breaks to exiftool" do
      expect(Open3).not_to receive(:capture3)

      expect(described_class.read([["k", "/p/a\nb.jpg"]], manifest: manifest)).to eq({})
    end

    context "with the manifest" do
      let(:dir) { Dir.mktmpdir("exif-cache") }
      let(:photo) { File.join(dir, "a.jpg") }
      let(:other) { File.join(dir, "b.jpg") }
      let(:fields) { [{ "label" => "ISO", "value" => "100" }] }
      let(:asked) { [] }

      before do
        File.write(photo, "a")
        File.write(other, "b")
        allow(described_class).to receive(:run) do |paths, *|
          asked << paths
          JSON.generate(paths.map { |path| { "SourceFile" => path, "ISO" => (100 if path == photo) }.compact })
        end
      end

      after { FileUtils.rm_rf(dir) }

      it "reads only new and changed files, also those without any field" do
        items = [["a", photo], ["b", other]]
        2.times do
          expect(described_class.read(items, manifest: manifest)).to eq("a" => { "exif" => fields })
        end
        expect(asked).to eq([[photo, other]])

        File.write(photo, "changed")
        described_class.read(items, manifest: manifest)
        expect(asked.last).to eq([photo])
      end

      it "re-reads when the requested fields change (a feature is switched on)" do
        described_class.read([["a", photo]], manifest: manifest)
        expect(asked.size).to eq(1)

        described_class.read([["a", photo]], manifest: manifest, gps: true)
        expect(asked.size).to eq(2)
      end

      it "does not remember a failed run" do
        allow(described_class).to receive(:run).and_return(nil)

        expect(described_class.read([["a", photo]], manifest: manifest)).to eq({})
        expect(manifest.stored).to be_empty
      end
    end

    it "reads real files, including non-ASCII folder names" do
      skip "exiftool not installed" unless exiftool?
      Dir.mktmpdir do |dir|
        photo = File.join(dir, "Åre ø", "a.jpg")
        FileUtils.mkdir_p(File.dirname(photo))
        FileUtils.cp(File.expand_path("../fixtures/originals/file_example-small.jpg", __dir__), photo)
        system("exiftool", "-q", "-overwrite_original", "-Make=Nikon", "-Model=Z6", photo)

        result = described_class.read([["k", photo]], manifest: manifest)

        expect(result["k"]["exif"]).to include({ "label" => "Camera", "value" => "Nikon Z6" })
      end
    end
  end
end
