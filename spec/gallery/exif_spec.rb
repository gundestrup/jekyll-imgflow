# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe JekyllImgFlow::Gallery::Exif, :unit do
  let(:exiftool?) { system("exiftool -ver", out: File::NULL, err: File::NULL) }

  describe ".parse" do
    it "keeps only the whitelisted camera fields and drops everything else" do
      json = [{ "SourceFile" => "/p/a.jpg", "Make" => "Canon", "Model" => "Canon EOS R5",
                "FNumber" => 4, "ExposureTime" => "2", "GPSLatitude" => "55 deg", "ISO" => 200 }].to_json

      result = described_class.parse(json)

      expect(result["/p/a.jpg"]).to eq([
                                         { "label" => "Camera", "value" => "Canon EOS R5" },
                                         { "label" => "Aperture", "value" => "f/4" },
                                         { "label" => "Shutter", "value" => "2 s" },
                                         { "label" => "ISO", "value" => "200" }
                                       ])
      expect(result.to_s).not_to include("GPS")
    end

    it "joins make and model when the model does not repeat the make" do
      json = [{ "SourceFile" => "/p/a.jpg", "Make" => "SONY", "Model" => "ILCE-7M3" }].to_json

      expect(described_class.parse(json)["/p/a.jpg"].first["value"]).to eq("SONY ILCE-7M3")
    end

    it "removes control characters and caps the length" do
      json = [{ "SourceFile" => "/p/a.jpg", "LensModel" => "Lens\u0000\n#{'x' * 500}" }].to_json

      value = described_class.parse(json)["/p/a.jpg"].first["value"]

      expect(value.length).to be <= 120
      expect(value).not_to match(/[[:cntrl:]]/)
    end

    it "skips photos without any of the fields" do
      expect(described_class.parse([{ "SourceFile" => "/p/a.jpg" }].to_json)).to eq({})
    end

    it "warns and returns nothing for invalid output" do
      expect(Jekyll.logger).to receive(:warn).with("ImgFlow gallery:", /could not parse/)

      expect(described_class.parse("not json")).to eq({})
    end
  end

  describe ".read" do
    it "warns once and returns nothing when exiftool is not installed" do
      allow(Open3).to receive(:capture3).and_raise(Errno::ENOENT)
      expect(Jekyll.logger).to receive(:warn).with("ImgFlow gallery:", /not installed/)

      expect(described_class.read(["/p/a.jpg"])).to eq({})
    end

    it "never passes paths containing line breaks to exiftool" do
      expect(Open3).not_to receive(:capture3)

      expect(described_class.read(["/p/a\nb.jpg"])).to eq({})
    end

    it "reads real files, including non-ASCII folder names" do
      skip "exiftool not installed" unless exiftool?
      Dir.mktmpdir do |dir|
        photo = File.join(dir, "Åre ø", "a.jpg")
        FileUtils.mkdir_p(File.dirname(photo))
        FileUtils.cp(File.expand_path("../fixtures/originals/file_example-small.jpg", __dir__), photo)
        system("exiftool", "-q", "-overwrite_original", "-Make=Nikon", "-Model=Z6", photo)

        result = described_class.read([photo])

        expect(result[photo.unicode_normalize(:nfc)]).to include({ "label" => "Camera", "value" => "Nikon Z6" })
      end
    end
  end
end
