# frozen_string_literal: true

require "spec_helper"

RSpec.describe "JekyllImgFlow::HtmlGenerator", :unit do
  # Use TestPictures for realistic filename patterns with JPT hashes
  let(:test_image_name) { "mars-crater-large.jpg" }
  let(:test_results) do
    # Generate realistic optimized filenames using TestPictures (raster formats only)
    [
      "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :md, :webp)}",
      "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :md, :avif)}",
      "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :md, :jpg)}",
      "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :lg, :webp)}",
      "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :lg, :avif)}",
      "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :lg, :jpg)}",
      # Add PNG format for non-fallback testing
      "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :md, :png)}",
      "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :lg, :png)}"
    ]
  end

  # Use standardized RSpec helper for site creation with proper URL config
  let(:site) { create_mock_site(config: { "url" => "https://example.com" }) }
  let(:context) do
    double("context", registers: { site: site })
  end

  # Use proper config with TestPictures formats
  let(:config) do
    double("config", formats: %w[avif webp png jpg], fallback_format: "jpg", image_modal: true)
  end

  let(:attributes) do
    {
      img: { "class" => "responsive", "alt" => "Test Image" },
      picture: { "class" => "picture-wrapper" }
    }
  end

  describe ".generate" do
    context "with img format" do
      it "generates img element with srcset" do
        html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "img", context,
                                                     config)

        expect(html).to include("<img")
        expect(html).to include('class="responsive"')
        expect(html).to include('alt="Test Image"')
        expect(html).to include("src=\"/assets/images/optimized/#{TestPictures.expected_filename(
          test_image_name, :md, :webp
        )}\"")
        expect(html).to include("srcset=")
        expect(html).to include("loading=\"lazy\"")
      end
    end

    context "with picture format" do
      it "generates picture element with sources for all non-fallback formats" do
        html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "picture", context,
                                                     config)

        expect(html).to include("<picture")
        expect(html).to include('class="picture-wrapper"')
        expect(html).to include("<source")
        # Modern formats get <source> tags
        expect(html).to include("type=\"image/webp\"")
        expect(html).to include("type=\"image/avif\"")
        expect(html).to include("type=\"image/png\"")
        # jpg is the fallback format — should NOT get a <source> tag
        expect(html).not_to include("type=\"image/jpeg\"")
        expect(html).to include("<img")
        expect(html).to include('class="responsive"')
      end

      it "emits <source> tags in priority order: avif, webp, png" do
        html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "picture", context,
                                                     config)

        # The browser picks the first <source> it supports, so order matters:
        # avif (best compression) → webp (wide support) → png (transparency)
        avif_pos = html.index('type="image/avif"')
        webp_pos = html.index('type="image/webp"')
        png_pos = html.index('type="image/png"')

        expect(avif_pos).not_to be_nil, "avif <source> not found"
        expect(webp_pos).not_to be_nil, "webp <source> not found"
        expect(png_pos).not_to be_nil, "png <source> not found"
        expect(avif_pos).to be < webp_pos,
                            "avif <source> must come before webp (avif at #{avif_pos}, webp at #{webp_pos})"
        expect(webp_pos).to be < png_pos,
                            "webp <source> must come before png (webp at #{webp_pos}, png at #{png_pos})"
      end
    end

    context "without config" do
      it "uses default fallback formats" do
        html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "picture", context,
                                                     nil)

        expect(html).to include("<picture")
        expect(html).to include("<source")
        # Should skip .jpg, .jpeg, .png as fallback formats
        expect(html).not_to include("type=\"image/jpeg\"")
      end
    end

    context "with empty results" do
      it "returns empty string" do
        html = JekyllImgFlow::HtmlGenerator.generate([], attributes, "img", context, config)
        expect(html).to eq("")
      end
    end
  end

  describe "config integration" do
    context "with custom formats" do
      let(:custom_config) do
        double("config", formats: %w[avif webp png], fallback_format: "jpg", image_modal: false)
      end

      it "uses fallback_format for <img> and other formats for <source>" do
        html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "picture", context,
                                                     custom_config)

        expect(html).to include("<picture")
        # Only jpg is the fallback format — all others get <source> tags
        expect(html).to include("type=\"image/webp\"")
        expect(html).to include("type=\"image/png\"")
        expect(html).to include("type=\"image/avif\"")
        # jpg should NOT get a <source> tag — it's the <img> fallback
        expect(html).not_to include("type=\"image/jpeg\"")
      end
    end

    context "with png as fallback_format" do
      let(:png_fallback_config) do
        double("config", formats: %w[avif webp jpg png], fallback_format: "png", image_modal: false)
      end

      it "uses png for <img> fallback and serves webp/avif/jpg via <source>" do
        html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "picture", context,
                                                     png_fallback_config)

        expect(html).to include("<picture")
        # webp, avif, jpg all get <source> tags
        expect(html).to include("type=\"image/webp\"")
        expect(html).to include("type=\"image/avif\"")
        expect(html).to include("type=\"image/jpeg\"")
        # png should NOT get a <source> tag — it's the <img> fallback
        expect(html).not_to include("type=\"image/png\"")
        # <img> should use a png file
        expect(html).to include("src=\"/assets/images/optimized/")
        # Find the img src and verify it ends with .png
        img_src = html.match(/<img src="([^"]+)"/)
        expect(img_src).not_to be_nil
        expect(img_src[1]).to end_with(".png")
      end
    end
  end

  describe "different markup formats" do
    it "handles data_img format" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "data_img", context,
                                                   config)

      expect(html).to include("<img")
      expect(html).to include("data-src=\"")
    end

    it "handles data_picture format" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "data_picture",
                                                   context, config)

      expect(html).to include("<picture")
      expect(html).to include("data-srcset=\"")
    end

    it "handles direct_url format" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, {}, "direct_url", context, config)

      expect(html).to eq("https://example.com/assets/images/optimized/#{TestPictures.expected_filename(
        test_image_name, :md, :webp
      )}")
    end

    it "handles naked_srcset format" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, {}, "naked_srcset", context,
                                                   config)

      expect(html).to include("https://example.com")
      expect(html).to include("800w")
      expect(html).to include("1200w")
      expect(html).not_to include("<")
      expect(html).not_to include(">")
    end
  end

  describe "attribute handling" do
    context "with link wrapping" do
      let(:link_attributes) do
        {
          img: { "alt" => "Linked Image" },
          a: { "href" => "/gallery", "class" => "gallery-link" },
          link: "/gallery"
        }
      end

      it "wraps img in link" do
        html = JekyllImgFlow::HtmlGenerator.generate(test_results, link_attributes, "img", context,
                                                     config)

        expect(html).to include("<a")
        expect(html).to include('href="/gallery"')
        expect(html).to include('class="gallery-link"')
        expect(html).to include("<img")
      end
    end

    context "with parent container" do
      let(:parent_attributes) do
        {
          img: { "alt" => "Container Image" },
          parent: { "class" => "image-wrapper", "data-component" => "image" }
        }
      end

      it "wraps in parent container" do
        html = JekyllImgFlow::HtmlGenerator.generate(test_results, parent_attributes, "img",
                                                     context, config)

        expect(html).to include("<div")
        expect(html).to include('class="image-wrapper"')
        expect(html).to include('data-component="image"')
        expect(html).to include("<img")
      end
    end
  end

  describe "fallback behavior" do
    let(:mixed_results) do
      [
        "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :md, :webp)}",
        "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :md, :jpg)}",
        "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :lg, :webp)}",
        "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :lg, :jpg)}",
        "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :md, :png)}", # Non-fallback for sources
        "/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :lg, :png)}" # Non-fallback for sources
      ]
    end

    it "finds appropriate fallback image and generates sources" do
      html = JekyllImgFlow::HtmlGenerator.generate(mixed_results, attributes, "picture", context,
                                                   config)

      expect(html).to include("<picture")
      expect(html).to include("<source")
      expect(html).to include("type=\"image/png\"")
      expect(html).to include("<img")
      # Should use jpg as fallback
      expect(html).to include("src=\"/assets/images/optimized/#{TestPictures.expected_filename(
        test_image_name, :md, :jpg
      )}\"")
    end
  end

  describe "realistic filename patterns" do
    it "uses JPT hash patterns in generated HTML" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "img", context, config)

      # Should contain the actual JPT hash from TestPictures
      expected_webp = TestPictures.expected_filename(test_image_name, :md, :webp)
      expect(expected_webp).to include("f33ea0792") # JPT hash for mars-crater-large.jpg
      expect(html).to include(expected_webp)
    end

    it "generates correct srcset with multiple sizes and formats" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "img", context, config)

      # Should include both md and lg sizes with different formats
      md_webp = TestPictures.expected_filename(test_image_name, :md, :webp)
      lg_webp = TestPictures.expected_filename(test_image_name, :lg, :webp)

      expect(html).to include(md_webp)
      expect(html).to include(lg_webp)
      expect(html).to include("srcset=")
    end

    it "handles different image types with correct hashes" do
      # Test with a different image to verify hash uniqueness
      png_results = [
        "/assets/images/optimized/#{TestPictures.expected_filename('file_example-large.png', :md,
                                                                   :webp)}",
        "/assets/images/optimized/#{TestPictures.expected_filename('file_example-large.png', :md,
                                                                   :jpg)}"
      ]

      html = JekyllImgFlow::HtmlGenerator.generate(png_results, attributes, "img", context, config)

      # Should use the correct hash for file_example-large.png
      expected_png_webp = TestPictures.expected_filename("file_example-large.png", :md, :webp)
      expect(expected_png_webp).to include("aa4ec6a4c") # JPT hash for file_example-large.png
      expect(html).to include(expected_png_webp)
    end
  end

  describe "security and edge cases" do
    it "escapes HTML attributes properly" do
      malicious_attrs = {
        img: {
          "alt" => "<script>alert('xss')</script>",
          "class" => "img\" onerror=\"alert('xss')",
          "data-test" => "test&value"
        }
      }

      html = JekyllImgFlow::HtmlGenerator.generate(test_results, malicious_attrs, "img", context,
                                                   config)

      # Should escape dangerous characters
      expect(html).not_to include("<script>")
      # NOTE: onerror appears in escaped form within the attribute value
      expect(html).to include("&lt;script&gt;alert(&#39;xss&#39;)&lt;/script&gt;")
      expect(html).to include("img&quot; onerror=&quot;alert(&#39;xss&#39;)")
      expect(html).to include("test&amp;value")
    end

    it "escapes link attributes properly" do
      link_attrs = {
        img: { "alt" => "Safe Image" },
        link: "/path?param=<script>alert('xss')</script>",
        a: { "data-test" => "value\" onclick='alert()'" }
      }

      html = JekyllImgFlow::HtmlGenerator.generate(test_results, link_attrs, "img", context, config)

      # Should escape dangerous characters in link href and attributes
      expect(html).not_to include("<script>")
      expect(html).to include("/path?param=&lt;script&gt;alert(&#39;xss&#39;)&lt;/script&gt;")
      expect(html).to include("value&quot; onclick=&#39;alert()")
      expect(html).to include("<a")
      expect(html).to include("</a>")
      # The onclick appears in escaped form within the attribute value, which is expected
    end

    it "handles invalid markup format gracefully" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "invalid_format",
                                                   context, config)

      # Should fallback to img element
      expect(html).to include("<img")
      expect(html).to include("src=")
      expect(html).to include('class="responsive"')
    end

    it "handles unknown markup format gracefully" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "unknown_format_xyz",
                                                   context, config)

      # Should fallback to img element
      expect(html).to include("<img")
      expect(html).not_to include("<picture")
      expect(html).not_to include("data-src")
    end

    it "handles nil context gracefully" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "direct_url", nil,
                                                   config)

      # Should return the path as-is when no context (includes leading slash)
      expected_filename = TestPictures.expected_filename(test_image_name, :md, :webp)
      expect(html).to eq("/assets/images/optimized/#{expected_filename}")
    end

    it "handles context without site gracefully" do
      bad_context = double("context", registers: {})
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "direct_url",
                                                   bad_context, config)

      # Should return the path as-is when no site in context (includes leading slash)
      expected_filename = TestPictures.expected_filename(test_image_name, :md, :webp)
      expect(html).to eq("/assets/images/optimized/#{expected_filename}")
    end

    it "does not duplicate attributes when img keys are symbols" do
      symbol_attrs = { img: { alt: "Test Image", loading: "eager", class: "hero" },
                       alt: "Test Image" }
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, symbol_attrs, "img", context,
                                                   config)
      img_tag = html[/<img[^<>]*>/]

      expect(img_tag.scan(" alt=").size).to eq(1)
      expect(img_tag.scan(" loading=").size).to eq(1)
      expect(img_tag).to include('loading="eager"')
    end

    it "handles empty attributes hash gracefully" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, {}, "img", context, config)

      # Should generate valid HTML with default attributes
      expect(html).to include("<img")
      expect(html).to include("src=")
      expect(html).to include("loading=\"lazy\"") # Default loading attribute
      expect(html).not_to include("alt=") # No alt when not provided
    end

    it "handles nil attributes gracefully" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, nil, "img", context, config)

      # Should generate valid HTML with default attributes
      expect(html).to include("<img")
      expect(html).to include("src=")
      expect(html).to include("loading=\"lazy\"")
    end

    it "handles malformed file extensions in MIME type detection" do
      # Test with unknown file extension
      malformed_results = ["/assets/images/optimized/test-image.unknown"]
      html = JekyllImgFlow::HtmlGenerator.generate(malformed_results, attributes, "picture",
                                                   context, config)

      # Should still generate HTML, MIME type might default to image/jpeg
      expect(html).to include("<picture")
      expect(html).to include("<img")
    end

    it "handles uppercase file extensions" do
      # Test with uppercase extensions - use config that allows webp as source
      uppercase_config = double("config", formats: %w[avif webp png jpg],
                                          fallback_format: "jpg", image_modal: false)
      uppercase_results = [
        "/assets/images/optimized/test-image.WEBP",
        "/assets/images/optimized/test-image.AVIF",
        "/assets/images/optimized/test-image.JPG"
      ]
      html = JekyllImgFlow::HtmlGenerator.generate(uppercase_results, attributes, "picture",
                                                   context, uppercase_config)

      # Should handle uppercase extensions correctly
      expect(html).to include("<picture")
      expect(html).to include("type=\"image/webp\"")
      expect(html).to include("type=\"image/avif\"")
      expect(html).to include("<img")
    end

    it "handles special characters in filenames" do
      # Test with special characters in filenames (though unlikely in practice)
      special_results = ["/assets/images/optimized/test image-800.webp"]
      html = JekyllImgFlow::HtmlGenerator.generate(special_results, attributes, "img", context,
                                                   config)

      # Should still generate valid HTML
      expect(html).to include("<img")
      expect(html).to include("src=")
    end
  end

  describe "data_auto format" do
    it "generates data_img element for data_auto" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "data_auto",
                                                   context, config)
      expect(html).to include("<img")
      expect(html).to include("data-src=")
    end
  end

  describe "build_data_img_attributes" do
    it "adds lazy class to existing class" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attributes, "data_img",
                                                   context, config)
      expect(html).to include("class=\"responsive lazy\"")
    end

    it "adds lazy class when no existing class" do
      attrs = { img: { "alt" => "Test" } }
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attrs, "data_img",
                                                   context, config)
      expect(html).to include("class=\"lazy\"")
    end
  end

  describe "mime_type_for" do
    it "returns correct mime types" do
      generator = JekyllImgFlow::HtmlGenerator.new(test_results, attributes, "picture",
                                                   context, config)
      expect(generator.send(:mime_type_for, ".webp")).to eq("image/webp")
      expect(generator.send(:mime_type_for, ".avif")).to eq("image/avif")
      expect(generator.send(:mime_type_for, ".png")).to eq("image/png")
      expect(generator.send(:mime_type_for, ".jpg")).to eq("image/jpeg")
      expect(generator.send(:mime_type_for, ".jpeg")).to eq("image/jpeg")
      expect(generator.send(:mime_type_for, ".gif")).to eq("image/gif")
      expect(generator.send(:mime_type_for, ".svg")).to eq("image/svg+xml")
      expect(generator.send(:mime_type_for, ".jp2")).to eq("image/jp2")
      expect(generator.send(:mime_type_for, ".jxr")).to eq("image/jxr")
      expect(generator.send(:mime_type_for, ".unknown")).to eq("image/jpeg")
    end
  end

  describe "absolute_url with baseurl" do
    let(:site_with_baseurl) do
      create_mock_site(config: { "url" => "https://example.com", "baseurl" => "/blog" })
    end
    let(:context_with_baseurl) do
      double("context", registers: { site: site_with_baseurl })
    end

    it "includes baseurl in generated URLs" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, {}, "direct_url",
                                                   context_with_baseurl, config)
      expect(html).to start_with("https://example.com/blog/")
    end

    it "includes baseurl in regular image paths" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results.first(1), {}, "img",
                                                   context_with_baseurl, config)
      expect(html).to include("src=\"/blog/assets/images/optimized/")
    end

    it "does not duplicate an existing baseurl" do
      generator = JekyllImgFlow::HtmlGenerator.new(test_results, {}, "img",
                                                   context_with_baseurl, config)
      expect(generator.send(:html_path, "/blog/assets/img.webp"))
        .to eq("/blog/assets/img.webp")
    end
  end

  describe "extract_width_from_filename" do
    it "extracts width from JPT hash filename" do
      generator = JekyllImgFlow::HtmlGenerator.new(test_results, attributes, "img",
                                                   context, config)
      filename = TestPictures.expected_filename(test_image_name, :md, :webp)
      width = generator.send(:extract_width_from_filename, filename)
      expect(width).to eq(800)
    end

    it "returns nil for filename without width pattern" do
      generator = JekyllImgFlow::HtmlGenerator.new(test_results, attributes, "img",
                                                   context, config)
      width = generator.send(:extract_width_from_filename, "simple-image.webp")
      expect(width).to be_nil
    end
  end

  describe "html_path" do
    it "keeps root-absolute path (leading slash) for deep permalink compatibility" do
      generator = JekyllImgFlow::HtmlGenerator.new(test_results, attributes, "img",
                                                   context, config)
      expect(generator.send(:html_path, "/assets/img.webp")).to eq("/assets/img.webp")
    end

    it "adds leading slash to relative paths" do
      generator = JekyllImgFlow::HtmlGenerator.new(test_results, attributes, "img",
                                                   context, config)
      expect(generator.send(:html_path, "assets/img.webp")).to eq("/assets/img.webp")
    end

    it "percent-encodes spaces and commas so srcset candidates stay valid" do
      generator = JekyllImgFlow::HtmlGenerator.new(test_results, attributes, "img",
                                                   context, config)
      expect(generator.send(:html_path, "assets/img/niels start of NGRIP-400-abc123def.jpg"))
        .to eq("/assets/img/niels%20start%20of%20NGRIP-400-abc123def.jpg")
      expect(generator.send(:html_path, "assets/img/Maja, Andrew-150-abc123def.jpg"))
        .to eq("/assets/img/Maja%2C%20Andrew-150-abc123def.jpg")
    end

    it "percent-encodes non-ASCII characters as UTF-8" do
      generator = JekyllImgFlow::HtmlGenerator.new(test_results, attributes, "img",
                                                   context, config)
      expect(generator.send(:html_path, "assets/img/Førsteweekend 002-400-abc123def.jpg"))
        .to eq("/assets/img/F%C3%B8rsteweekend%20002-400-abc123def.jpg")
    end

    it "keeps width descriptors intact for spaced filenames in srcset" do
      results = [
        "assets/images/optimized/dir/Glad baby-400-abc123def.jpg",
        "assets/images/optimized/dir/Glad baby-800-def456abc.jpg"
      ]
      html = JekyllImgFlow::HtmlGenerator.generate(results, {}, "img", context, config)
      expect(html).to include("Glad%20baby-400-abc123def.jpg 400w")
      expect(html).to include("Glad%20baby-800-def456abc.jpg 800w")
      expect(html).not_to include("Glad baby")
    end

    it "emits a single valid <source> candidate for comma-containing filenames" do
      results = [
        "assets/images/optimized/dir/Maja, Andrew og Hadrian-150-abc123def.webp",
        "assets/images/optimized/dir/Maja, Andrew og Hadrian-150-abc123def.jpg"
      ]
      html = JekyllImgFlow::HtmlGenerator.generate(results, {}, "picture", context, config)
      expect(html).to include('srcset="/assets/images/optimized/dir/' \
                              'Maja%2C%20Andrew%20og%20Hadrian-150-abc123def.webp"')
      expect(html).to include('src="/assets/images/optimized/dir/' \
                              'Maja%2C%20Andrew%20og%20Hadrian-150-abc123def.jpg"')
    end
  end

  describe "URL path encoding for valid filename characters" do
    let(:generator) do
      JekyllImgFlow::HtmlGenerator.new(test_results, attributes, "img", context, config)
    end

    # Filenames that are legal on disk but unsafe raw in markup: "?" and "#"
    # truncate any URL, "," splits srcset candidates, whitespace terminates
    # them, a backslash normalizes to "/", and '"' breaks out of the quoted
    # attribute. Input is a filesystem path, never a pre-encoded URL.
    {
      "space" => ["dir/photo 1-400-abc123def.jpg", "dir/photo%201-400-abc123def.jpg"],
      "comma" => ["dir/Maja, A-400-abc123def.jpg", "dir/Maja%2C%20A-400-abc123def.jpg"],
      "fragment delimiter" => ["dir/photo #1-400-abc123def.jpg",
                               "dir/photo%20%231-400-abc123def.jpg"],
      "query delimiter" => ["dir/what?-400-abc123def.jpg", "dir/what%3F-400-abc123def.jpg"],
      "ampersand" => ["dir/Q&A-400-abc123def.jpg", "dir/Q%26A-400-abc123def.jpg"],
      "literal percent" => ["dir/100% legit-400-abc123def.jpg",
                            "dir/100%25%20legit-400-abc123def.jpg"],
      "apostrophe" => ["dir/it's-400-abc123def.jpg", "dir/it%27s-400-abc123def.jpg"],
      "double quote" => ['dir/"quoted"-400-abc123def.jpg',
                         "dir/%22quoted%22-400-abc123def.jpg"],
      "angle brackets" => ["dir/<xss>-400-abc123def.jpg", "dir/%3Cxss%3E-400-abc123def.jpg"],
      "plus and equals" => ["dir/a+b=c-400-abc123def.jpg", "dir/a%2Bb%3Dc-400-abc123def.jpg"],
      "semicolon" => ["dir/semi;colon-400-abc123def.jpg", "dir/semi%3Bcolon-400-abc123def.jpg"],
      "brackets" => ["dir/file[1]-400-abc123def.jpg", "dir/file%5B1%5D-400-abc123def.jpg"],
      "backslash" => ['dir/back\slash-400-abc123def.jpg', "dir/back%5Cslash-400-abc123def.jpg"],
      "2-byte UTF-8" => ["dir/café touché-400-abc123def.jpg",
                         "dir/caf%C3%A9%20touch%C3%A9-400-abc123def.jpg"],
      "3-byte UTF-8 (CJK)" => ["dir/日本語-400-abc123def.jpg",
                               "dir/%E6%97%A5%E6%9C%AC%E8%AA%9E-400-abc123def.jpg"],
      "4-byte UTF-8 (emoji)" => ["dir/emoji📸-400-abc123def.jpg",
                                 "dir/emoji%F0%9F%93%B8-400-abc123def.jpg"]
    }.each do |name, (input, expected)|
      it "percent-encodes #{name} in emitted URLs" do
        expect(generator.send(:html_path, "assets/images/optimized/#{input}"))
          .to eq("/assets/images/optimized/#{expected}")
      end
    end

    it "leaves RFC 3986 unreserved characters unencoded" do
      expect(generator.send(:html_path, "assets/img/niels_and-marie.2006-400-abc123def.jpg"))
        .to eq("/assets/img/niels_and-marie.2006-400-abc123def.jpg")
      expect(generator.send(:html_path, "assets/img/~tilde-400-abc123def.jpg"))
        .to eq("/assets/img/~tilde-400-abc123def.jpg")
    end

    it "cannot inject attributes through a crafted filename" do
      results = ['assets/images/optimized/dir/x" onerror="alert(1)-400-abc123def.jpg']
      html = JekyllImgFlow::HtmlGenerator.generate(results, {}, "img", context, config)
      expect(html).not_to include('" onerror="')
      expect(html).to include('src="/assets/images/optimized/dir/' \
                              'x%22%20onerror%3D%22alert%281%29-400-abc123def.jpg"')
    end

    it "emits no unescaped URL delimiters anywhere in picture markup" do
      results = [
        "assets/images/optimized/dir/Q&A #1-400-abc123def.webp",
        "assets/images/optimized/dir/Q&A #1-400-abc123def.jpg"
      ]
      html = JekyllImgFlow::HtmlGenerator.generate(results, {}, "picture", context, config)
      expect(html).not_to match(/[?&#]/)
      expect(html).not_to include("Q&A")
      expect(html).to include("Q%26A%20%231")
    end
  end

  describe "build_attributes edge cases" do
    it "handles boolean true attributes" do
      attrs = { img: { "async" => true, "class" => "test" } }
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attrs, "img", context, config)
      expect(html).to include(" async")
    end

    it "skips false and nil attributes" do
      attrs = { img: { "hidden" => false, "data-nil" => nil, "class" => "test" } }
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, attrs, "img", context, config)
      expect(html).not_to include("hidden")
      expect(html).not_to include("data-nil")
    end
  end

  describe "intrinsic width/height attributes" do
    let(:source) { Dir.mktmpdir("imgflow-generator-spec") }
    let(:site) { create_mock_site(config: { "url" => "https://example.com" }, source: source) }
    let(:context) { double("context", registers: { site: site }) }
    let(:config) do
      double("config", formats: %w[avif webp png jpg], fallback_format: "jpg", image_modal: false)
    end
    let(:image_rel) { "assets/images/optimized/photo-800-abc123.jpg" }
    let(:image_abs) { File.join(source, image_rel) }

    before do
      FileUtils.mkdir_p(File.dirname(image_abs))
      # 200x133 fixture
      FileUtils.cp("spec/fixtures/originals/artificial-small.jpg", image_abs)
    end

    after { FileUtils.remove_entry(source) }

    it "emits intrinsic width and height on the img element" do
      html = JekyllImgFlow::HtmlGenerator.generate([image_rel], {}, "img", context, config)

      expect(html).to include('width="200"')
      expect(html).to include('height="133"')
    end

    it "emits intrinsic width and height on the picture fallback img" do
      results = [image_rel.sub(".jpg", ".avif"), image_rel]
      html = JekyllImgFlow::HtmlGenerator.generate(results, {}, "picture", context, config)

      expect(html).to match(/<img [^<>]*width="200"[^<>]*>/)
      expect(html).to match(/<img [^<>]*height="133"[^<>]*>/)
    end

    it "emits intrinsic width and height on data_img markup" do
      html = JekyllImgFlow::HtmlGenerator.generate([image_rel], {}, "data_img", context, config)

      expect(html).to include('width="200"')
      expect(html).to include('height="133"')
    end

    it "keeps user-supplied dimensions" do
      attrs = { img: { "width" => "50", "height" => "33" } }
      html = JekyllImgFlow::HtmlGenerator.generate([image_rel], attrs, "img", context, config)

      expect(html).to include('width="50"')
      expect(html).to include('height="33"')
      expect(html).not_to include('width="200"')
    end

    it "does not emit dimensions it cannot read" do
      html = JekyllImgFlow::HtmlGenerator.generate(["assets/images/optimized/missing-400-deadbeef.jpg"],
                                                   {}, "img", context, config)

      expect(html).not_to include('width="')
      expect(html).not_to include('height="')
    end
  end

  describe "modal behavior" do
    let(:modal_config) do
      double("config", formats: %w[avif webp png jpg], fallback_format: "jpg", image_modal: true)
    end

    let(:no_modal_config) do
      double("config", formats: %w[avif webp png jpg], fallback_format: "jpg", image_modal: false)
    end

    let(:single_result) do
      ["/assets/images/optimized/#{TestPictures.expected_filename(test_image_name, :md, :jpg)}"]
    end

    it "wraps image in modal trigger when config image_modal is true" do
      html = JekyllImgFlow::HtmlGenerator.generate(single_result, {}, "img", context,
                                                   modal_config)
      expect(html).to include("data-imgflow-modal")
      expect(html).to include("<a href=\"")
      expect(html).to include(single_result.first)
    end

    it "does not wrap in modal when config image_modal is false" do
      html = JekyllImgFlow::HtmlGenerator.generate(single_result, {}, "img", context,
                                                   no_modal_config)
      expect(html).not_to include("data-imgflow-modal")
      expect(html).not_to include("<a href=\"")
    end

    it "does not wrap in modal when link attribute is set" do
      attrs = { link: "https://example.com/page" }
      html = JekyllImgFlow::HtmlGenerator.generate(single_result, attrs, "img", context,
                                                   modal_config)
      expect(html).not_to include("data-imgflow-modal")
      expect(html).to include("<a href=\"https://example.com/page\"")
    end

    it "forces modal on with modal:true even when config image_modal is false" do
      attrs = { modal: "true" }
      html = JekyllImgFlow::HtmlGenerator.generate(single_result, attrs, "img", context,
                                                   no_modal_config)
      expect(html).to include("data-imgflow-modal")
    end

    it "forces modal off with modal:false even when config image_modal is true" do
      attrs = { modal: "false" }
      html = JekyllImgFlow::HtmlGenerator.generate(single_result, attrs, "img", context,
                                                   modal_config)
      expect(html).not_to include("data-imgflow-modal")
    end

    it "includes data-imgflow-alt when alt attribute is set" do
      attrs = { alt: "Test description" }
      html = JekyllImgFlow::HtmlGenerator.generate(single_result, attrs, "img", context,
                                                   modal_config)
      expect(html).to include("data-imgflow-alt=\"Test description\"")
    end

    it "uses fallback format image for modal href" do
      results = [
        "/assets/images/optimized/test-800-a1b2c3d4e.avif",
        "/assets/images/optimized/test-800-a1b2c3d4e.webp",
        "/assets/images/optimized/test-800-a1b2c3d4e.png",
        "/assets/images/optimized/test-800-a1b2c3d4e.jpg"
      ]
      html = JekyllImgFlow::HtmlGenerator.generate(results, {}, "picture", context, modal_config)
      expect(html).to include('href="/assets/images/optimized/test-800-a1b2c3d4e.jpg"')
      expect(html).to include('data-imgflow-modal-formats="avif,webp,png"')
    end

    it "never discovers modal candidates by scanning the filesystem" do
      # Regression test for the removed modal scanner: files present in the output
      # cache must NOT influence modal output. Scanning made rendered HTML depend
      # on cache warmth (fresh CI vs warm dev emitted different candidates) and
      # could construct URLs for files that do not exist in a deploy.
      Dir.mktmpdir do |source|
        output_dir = File.join(source, "assets/images/optimized")
        FileUtils.mkdir_p(output_dir)
        FileUtils.touch(File.join(output_dir, "test-2000-a1b2c3d4e.jpg"))
        FileUtils.touch(File.join(output_dir, "test-200-a1b2c3d4e.jpg"))

        modal_site = double("site", source: source, config: { "baseurl" => "" })
        modal_context = double("context", registers: { site: modal_site })
        sized_config = double(
          "config",
          formats: %w[avif webp png jpg],
          fallback_format: "jpg",
          image_modal: true,
          sizes: { "sm" => 400, "md" => 800, "lg" => 1200, "xl" => 2000 }
        )
        results = ["assets/images/optimized/test-200-a1b2c3d4e.jpg"]

        html = JekyllImgFlow::HtmlGenerator.generate(results, {}, "img", modal_context,
                                                     sized_config)

        expect(html).to include('href="/assets/images/optimized/test-200-a1b2c3d4e.jpg"')
        expect(html).not_to include("test-2000-a1b2c3d4e")
      end
    end

    it "uses the largest explicitly generated modal_results variant for modal href" do
      sized_config = double(
        "config",
        formats: %w[avif webp png jpg],
        fallback_format: "jpg",
        image_modal: true,
        sizes: { "sm" => 400, "md" => 800, "lg" => 1200, "xl" => 2000 }
      )
      results = ["assets/images/optimized/test-200-a1b2c3d4e.jpg"]
      attrs = { modal_results: ["assets/images/optimized/test-2000-a1b2c3d4e.jpg"] }

      html = JekyllImgFlow::HtmlGenerator.generate(results, attrs, "img", context,
                                                   sized_config)

      expect(html).to include('href="/assets/images/optimized/test-2000-a1b2c3d4e.jpg"')
    end

    it "wraps picture element in modal trigger" do
      html = JekyllImgFlow::HtmlGenerator.generate(test_results, {}, "picture", context,
                                                   modal_config)
      expect(html).to include("data-imgflow-modal")
      expect(html).to match(/<a\s+href=.*<picture/)
    end

    it "does not wrap in modal when config is nil" do
      nil_config = double("config", formats: %w[avif webp png jpg], fallback_format: "jpg",
                                    image_modal: nil)
      html = JekyllImgFlow::HtmlGenerator.generate(single_result, {}, "img", context,
                                                   nil_config)
      expect(html).not_to include("data-imgflow-modal")
    end
  end

  describe "JekyllImgFlow::ModalAssets" do
    it "injects style and script tags when data-imgflow-modal is present" do
      html = "<html><head><title>Test</title></head><body>" \
             "<a href=\"/img.jpg\" data-imgflow-modal>img</a></body></html>"
      result = JekyllImgFlow::ModalAssets.inject(html)

      expect(result).to include("<style>")
      expect(result).to include("imgflow-modal-overlay")
      expect(result).to include("<script>")
      expect(result).to include("data-imgflow-modal")
    end

    it "does not inject when data-imgflow-modal is absent" do
      html = "<html><head><title>Test</title></head><body><p>hello</p></body></html>"
      result = JekyllImgFlow::ModalAssets.inject(html)

      expect(result).not_to include("<style>")
      expect(result).not_to include("<script>")
    end

    it "injects into head when head tag exists" do
      html = "<html><head><title>Test</title></head><body>content</body></html>"
      result = JekyllImgFlow::ModalAssets.inject(
        html.sub("content", "<a data-imgflow-modal>img</a>")
      )

      expect(result).to include("<style>\n.imgflow-modal-overlay")
      expect(result.index("<style>")).to be < result.index("</head>")
    end

    it "appends assets when no head or body tags exist" do
      html = "<a data-imgflow-modal>img</a>"
      result = JekyllImgFlow::ModalAssets.inject(html)

      expect(result).to include("<style>")
      expect(result).to include("<script>")
    end

    it "returns nil input unchanged" do
      expect(JekyllImgFlow::ModalAssets.inject(nil)).to be_nil
    end
  end
end
