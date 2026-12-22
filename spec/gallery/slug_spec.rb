# frozen_string_literal: true

require "spec_helper"

RSpec.describe JekyllImgFlow::Gallery::Slug, :unit do
  it "lowercases and dashes spaces" do
    expect(described_class.slugify("My Holiday Photos")).to eq("my-holiday-photos")
  end

  it "transliterates Danish letters like jekyll-documents" do
    expect(described_class.slugify("Blåbærgrød på Ærø")).to eq("blaabaergroed-paa-aeroe")
  end

  it "drops punctuation and squeezes dashes" do
    expect(described_class.slugify("IMG_0690 (final).JPG")).to eq("img_0690-finaljpg")
    expect(described_class.slugify("a -- b")).to eq("a-b")
  end

  it "keeps other letters and digits" do
    expect(described_class.slugify("Café 2024")).to eq("café-2024")
  end

  it "never returns an empty slug" do
    expect(described_class.slugify("???")).to eq("untitled")
    expect(described_class.slugify("")).to eq("untitled")
  end

  it "keeps Liquid and HTML markers out of the slug" do
    expect(described_class.slugify("{{ 7 | plus: 1 }}<script>")).to eq("7-plus-1-script")
  end
end
