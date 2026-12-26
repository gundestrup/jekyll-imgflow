# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe JekyllImgFlow::Texts do
  def config_for(lang: nil, labels: nil)
    site = Struct.new(:config).new({ "lang" => lang, "imgflow" => { "labels" => labels } })
    JekyllImgFlow::Config.new(site)
  end

  def texts(page: nil, **)
    described_class.for(config_for(**), page: page)
  end

  it "has complete translations" do
    expect(Jekyll::I18nFlow::LocaleCheck.new(described_class::CATALOG).problems).to be_empty
  end

  it "follows the page's language, then the site's, then English" do
    expect(texts["taken"]).to eq("Taken")
    expect(texts(lang: "da-DK")["taken"]).to eq("Taget")
    expect(texts(lang: "da", page: { "lang" => "en" })["taken"]).to eq("Taken")
    expect(texts(lang: "ja")["taken"]).to eq("Taken")
  end

  it "writes dates and camera fields in Spanish, German and French" do
    written = %w[es de fr].map do |lang|
      own = texts(lang: lang)
      [own["date", day: 14, month: own.month(3), year: 2024], own["aperture"]]
    end
    expect(written).to eq([["14 de marzo de 2024", "Apertura"], ["14. März 2024", "Blende"],
                           ["14 mars 2024", "Ouverture"]])
  end

  it "writes dates and camera fields in Arabic, Hindi and Chinese" do
    written = %w[ar hi zh].map do |lang|
      own = texts(lang: lang)
      [own["date", day: 14, month: own.month(3), year: 2024], own["aperture"]]
    end
    expect(written).to eq([["14 مارس 2024", "فتحة العدسة"], ["14 मार्च 2024", "एपर्चर"],
                           ["2024年3月14日", "光圈"]])
  end

  { "ar" => /\p{Arabic}/, "hi" => /\p{Devanagari}/, "zh" => /\p{Han}/ }.each do |lang, script|
    it "has every #{lang} text in the language's own script" do
      own = described_class::CATALOG.locale(lang).except("iso", "date", "month_year")
      expect(own.values).to all(match(script))
    end
  end

  it "uses the site's own texts and fills the rest from the gem" do
    own = texts(lang: "da", labels: { "da" => { "dates" => "Efter dato" } })
    expect(own["dates"]).to eq("Efter dato")
    expect(own["places"]).to eq("Steder")
  end

  it "capitalises a month only at the start of a title" do
    danish = texts(lang: "da")
    expect([danish.month(6), danish.month_title(6)]).to eq(%w[juni Juni])
    expect(texts.month_title(6)).to eq("June")
  end

  it "names camera fields without changing the stored ones" do
    stored = [{ "label" => "Aperture", "value" => "f/4" }, { "label" => "Other", "value" => "x" }].freeze
    expect(texts(lang: "da").exif(stored))
      .to eq([{ "key" => "aperture", "label" => "Blænde", "value" => "f/4" },
              { "label" => "Other", "value" => "x" }])
    expect(stored.first).to eq("label" => "Aperture", "value" => "f/4")
  end

  it "knows every camera field ImgFlow reads" do
    entry = { "Model" => "M", "LensModel" => "L", "FocalLength" => "50 mm", "FNumber" => 4,
              "ExposureTime" => "1/250", "ISO" => 100, "DateTimeOriginal" => "2024-06-14 09:12" }
    labels = JekyllImgFlow::Gallery::Exif.fields_for(entry).map { |field| field["label"] }
    expect(labels).to match_array(described_class::EXIF_KEYS.keys)
  end

  describe "the image viewer" do
    let(:page) { '<html><head></head><body><a href="x.jpg" data-imgflow-modal></a></body></html>' }

    it "sends only texts that differ from the script's English ones" do
      expect(texts.modal).to eq({})
      expect(texts(lang: "da").modal)
        .to eq("close" => "Luk", "previous" => "Forrige billede", "next" => "Næste billede")
      expect(JekyllImgFlow::ModalAssets.inject(page)).not_to include("window.imgflowModalLabels=")
    end

    it "has the same English texts as the language file" do
      english = described_class::CATALOG.locale("en")
      described_class::MODAL_KEYS.each do |key|
        expect(JekyllImgFlow::ModalAssets::JS).to include("t.#{key.delete_prefix('modal_')}||'#{english[key]}'")
      end
    end

    it "keeps a text from ending the script" do
      html = JekyllImgFlow::ModalAssets.inject(page, { "close" => '</script>\\0"' })
      expect(html.scan("</script>").size).to eq(1)
      line = html.lines(chomp: true).find { |text| text.include?("window.imgflowModalLabels=") }
      json = line.partition("window.imgflowModalLabels=").last.delete_suffix(";")
      expect(JSON.parse(json)).to eq("close" => '</script>\\0"')
    end
  end

  describe "gallery filters" do
    let(:date) do
      { "text" => "14. juni 2024", "day" => 14, "month_title" => "juni", "year" => 2024 }
    end

    def render(template, lang: "da", labels: nil, **assigns)
      site = instance_double(Jekyll::Site, config: { "lang" => lang, "baseurl" => "/x",
                                                     "imgflow" => { "labels" => labels } },
                                           filter_cache: {})
      Liquid::Template.parse(template)
                      .render!(assigns.transform_keys(&:to_s), registers: { site: site })
    end

    it "gives a text by name" do
      expect(render('{{ "roll" | gallery_text }}')).to eq("Billeder i denne mappe")
    end

    it "writes a date as text, or with links in the language's word order" do
      expect(render("{{ d | gallery_date }}", d: date)).to eq("14. juni 2024")
      linked = date.merge("month_url" => "/g/2024/06/", "year_url" => "/g/2024/")
      expect(render("{{ d | gallery_date }}", d: linked))
        .to eq('14. <a href="/x/g/2024/06/">juni</a> <a href="/x/g/2024/">2024</a>')
      own = { "date" => "%{year} <%{month}> %{day}" } # rubocop:disable Style/FormatStringToken
      expect(render("{{ d | gallery_date }}", d: linked, labels: own))
        .to eq('<a href="/x/g/2024/">2024</a> &lt;<a href="/x/g/2024/06/">juni</a>&gt; 14')
      expect(render("{{ nothing | gallery_date }}")).to eq("")
    end
  end

  describe "search result names" do
    def type_labels(config)
      base = { "plugins" => ["jekyll-client-search"], "imgflow" => { "gallery" => { "enabled" => true } } }
      JekyllImgFlow::Gallery::SearchIntegration.configure(base.merge(config)).dig("client_search", "type_labels")
    end

    it "are in the site's language, unless the site chose them" do
      expect(type_labels("lang" => "da")).to eq("picture" => "Billede", "album" => "Album")
      expect(type_labels("lang" => "da", "client_search" => { "type_labels" => { "picture" => "Foto" } }))
        .to eq("picture" => "Foto", "album" => "Album")
      expect(type_labels("lang" => "da", "client_search" => { "type_labels" => false })).to be(false)
      expect(type_labels({})).to be_nil
    end
  end

  # A real build. Not tagged :slow, so that CI runs it.
  describe "a Danish gallery", :integration do
    let(:dir) { Dir.mktmpdir("gallery-danish") }

    before do
      available = TestEnvironment::CLI_PROVIDERS.any? { |provider| provider_available_for_test?(provider) }
      skip "No CLI image provider available" unless available

      photos = File.join(dir, "assets/images/originals_gallery/A")
      FileUtils.mkdir_p([photos, File.join(dir, "_layouts")])
      %w[one two].each { |name| FileUtils.cp(File.expand_path("gallery/fixtures/places/malmo.jpg", __dir__), File.join(photos, "#{name}.jpg")) }
      # The filters jekyll-seo-tag uses for a page's description.
      description = "{{ page.excerpt | markdownify | strip_html | normalize_whitespace }}"
      File.write(File.join(dir, "_layouts/default.html"),
                 "<html><head><meta name=\"description\" content=\"#{description}\"></head><body>{{ content }}</body></html>")
      metadata = { "exif" => [{ "label" => "Aperture", "value" => "f/4" },
                              { "label" => "Taken", "value" => "2024-06-14 09:12" }],
                   "date" => "2024-06-14 09:12" }
      allow(JekyllImgFlow::Gallery::Exif).to receive(:read) { |items, **| items.to_h { |key, _path| [key, metadata] } }
    end

    after { FileUtils.rm_rf(dir) }

    def build(lang)
      gallery = { "enabled" => true, "exif" => true, "dates" => { "enabled" => true } }
      Jekyll::Site.new(Jekyll.configuration(
                         "source" => dir, "destination" => File.join(dir, "_site"), "quiet" => true,
                         "disable_disk_cache" => true, "lang" => lang, "imgflow" => { "gallery" => gallery }
                       )).process
    end

    def html(path) = File.read(File.join(dir, "_site/gallery", path, "index.html"))

    it "is Danish throughout, at the same addresses, and changes with the site's language" do
      build("en")
      expect(html("a/one")).to include("Taken: 14 ", ">June</a>", "<dt>Aperture</dt>", 'title="Download ')

      build("da")
      photo = html("a/one")
      expect(photo).to include("Taget: 14. ", '<a href="/gallery/dates/2024/06/">juni</a>', "<dt>Blænde</dt>",
                               'title="Hent ', 'aria-label="Forrige og næste billede"',
                               'aria-label="Billeder i denne mappe"', 'aria-label="Brødkrummesti"',
                               '"close":"Luk"')
      expect(photo).not_to match(/Taken|<dt>Taget|Download|Gallery</)
      expect(photo).to include("content=\"14.\u00a0juni 2024")
      expect(html("")).to include("<h1>Galleri</h1>")
      expect(html("dates")).to include("<h1>Datoer</h1>")
      expect(html("dates/2024")).to include(">Juni</span>")
      expect(html("dates/2024/06")).to include("<h1>Juni 2024</h1>")

      build("zh")
      expect(html("a/one")).to include('>2024</a>年<a href="/gallery/dates/2024/06/">6月</a>14日')
      expect(html("dates/2024/06")).to include("<h1>2024年6月</h1>")
    end
  end
end
