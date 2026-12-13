# frozen_string_literal: true

require "spec_helper"

# Direct tests for the render-time dependency wiring. The collection-page
# branch and the metadata-entry precondition are easy to regress silently —
# add_dependency is a no-op without a metadata entry, and failure is invisible
# outside incremental mode.
RSpec.describe "TagRenderHelpers dependency wiring", :unit do
  before(:all) do
    @test_site_dir = create_test_dir("tag_render_helpers_test")
  end

  after(:all) { FileUtils.rm_rf(@test_site_dir) }

  # incremental: true — Jekyll disables the regenerator otherwise, and
  # add_dependency becomes a no-op by design. The wiring under test only
  # matters in incremental mode.
  let(:site) do
    Jekyll::Site.new(Jekyll.configuration(
                       "source" => @test_site_dir,
                       "destination" => File.join(@test_site_dir, "_site"),
                       "incremental" => true,
                       "imgflow" => TEST_CONFIG["imgflow"]
                     ))
  end

  # The helpers are private module methods mixed into the tag; instantiate a
  # tag and exercise through send to test the real wiring.
  let(:tag) do
    template = Liquid::Template.parse("{% imgflow photo.jpg width:400 %}")
    template.root.nodelist.find { |node| node.is_a?(Jekyll::ImgflowTag) }
  end

  def context_for(page)
    instance_double(Liquid::Context, registers: { site: site, page: page })
  end

  def register(page, input = "/input/photo.jpg")
    tag.send(:register_image_dependency, site, context_for(page), input)
  end

  describe "plain pages" do
    it "registers the input as a dependency of the page path" do
      File.write(File.join(@test_site_dir, "index.md"), "# index")
      page = { "path" => "index.md" }

      register(page)

      absolute = site.in_source_dir("index.md")
      metadata_entry = site.regenerator.metadata[absolute]
      expect(metadata_entry).not_to be_nil
      expect(metadata_entry["deps"]).to include("/input/photo.jpg")
    end

    it "creates the metadata entry before adding the dependency" do
      # Force-rendered pages never pass through modified?, so without explicit
      # registration the entry would never exist and add_dependency would
      # silently no-op — the wiring would be dead.
      File.write(File.join(@test_site_dir, "fresh.md"), "# fresh")
      page = { "path" => "fresh.md" }

      register(page)

      expect(site.regenerator.metadata).to have_key(site.in_source_dir("fresh.md"))
    end
  end

  describe "collection pages" do
    it "resolves the page path inside collections_dir" do
      collections_site = Jekyll::Site.new(Jekyll.configuration(
                                            "source" => @test_site_dir,
                                            "destination" => File.join(@test_site_dir, "_site"),
                                            "incremental" => true,
                                            "collections_dir" => "collections",
                                            "imgflow" => TEST_CONFIG["imgflow"]
                                          ))
      collection_template = Liquid::Template.parse("{% imgflow photo.jpg width:400 %}")
      collection_tag = collection_template.root.nodelist.find { |node| node.is_a?(Jekyll::ImgflowTag) }
      FileUtils.mkdir_p(File.join(@test_site_dir, "collections/photos"))
      File.write(File.join(@test_site_dir, "collections/photos/one.md"), "# one")
      page = { "path" => "photos/one.md", "collection" => "photos" }
      context = instance_double(Liquid::Context, registers: { site: collections_site, page: page })

      collection_tag.send(:register_image_dependency, collections_site, context, "/input/photo.jpg")

      expected = collections_site.in_source_dir("collections", "photos/one.md")
      expect(collections_site.regenerator.metadata).to have_key(expected)
      expect(collections_site.regenerator.metadata[expected]["deps"]).to include("/input/photo.jpg")
    end
  end

  describe "defensive behavior" do
    it "does not raise when the regenerator misbehaves" do
      page = { "path" => "index.md" }
      allow(site.regenerator).to receive(:add).and_raise(StandardError, "broken regenerator")

      expect { register(page) }.not_to raise_error
    end

    it "skips registration when the page has no path" do
      expect { register({ "url" => "/orphan" }) }.not_to raise_error
      expect(site.regenerator.metadata).to be_empty
    end
  end
end
