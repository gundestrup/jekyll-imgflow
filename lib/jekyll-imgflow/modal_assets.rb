# frozen_string_literal: true

module JekyllImgFlow
  # Inline CSS and JS for the image modal/lightbox feature.
  # Injected by hooks.rb into pages that contain data-imgflow-modal triggers.
  module ModalAssets
    CSS = <<~CSS
      .imgflow-modal-overlay{position:fixed;inset:0;background:rgba(0,0,0,.85);
      display:flex;align-items:center;justify-content:center;z-index:9999;
      cursor:pointer;animation:imgflow-fade .15s ease-out}
      .imgflow-modal-image{max-width:90vw;max-height:90vh;object-fit:contain;
      cursor:auto;border-radius:4px;box-shadow:0 4px 30px rgba(0,0,0,.5)}
      .imgflow-modal-close{position:absolute;top:1rem;right:1rem;
      background:rgba(255,255,255,.2);border:none;color:#fff;font-size:2rem;
      width:3rem;height:3rem;border-radius:50%;cursor:pointer;
      display:flex;align-items:center;justify-content:center;line-height:1}
      .imgflow-modal-close:hover{background:rgba(255,255,255,.4)}
      .imgflow-modal-nav{position:absolute;top:50%;transform:translateY(-50%);
      background:rgba(255,255,255,.2);border:none;color:#fff;font-size:2.5rem;
      width:3rem;height:4rem;border-radius:4px;cursor:pointer;line-height:1}
      .imgflow-modal-nav:hover{background:rgba(255,255,255,.4)}
      .imgflow-modal-prev{left:1rem}.imgflow-modal-next{right:1rem}
      @keyframes imgflow-fade{from{opacity:0}to{opacity:1}}
    CSS

    JS = <<~JS
      (function(){
      var t=window.imgflowModalLabels||{};
      function openModal(trigger,alt){
      var o=document.createElement('div');
      o.className='imgflow-modal-overlay';
      var p=document.createElement('picture');
      var href=trigger.getAttribute('href');
      var types={avif:'image/avif',webp:'image/webp',png:'image/png',jpg:'image/jpeg',jpeg:'image/jpeg'};
      var formats=(trigger.getAttribute('data-imgflow-modal-formats')||'').split(',');
      formats.forEach(function(format){
      if(!format)return;
      var s=document.createElement('source');
      s.srcset=href.replace(/.[^.]+$/,'.'+format);s.type=types[format];p.appendChild(s);});
      var i=document.createElement('img');
      i.src=href;
      i.alt=alt||'';i.className='imgflow-modal-image';p.appendChild(i);
      var b=document.createElement('button');
      b.className='imgflow-modal-close';b.setAttribute('aria-label',t.close||'Close');
      b.innerHTML='&times;';
      o.appendChild(b);o.appendChild(p);document.body.appendChild(o);
      var prev=trigger.getAttribute('data-imgflow-prev');
      var next=trigger.getAttribute('data-imgflow-next');
      function go(u){window.location.href=u+'#big';}
      function nav(u,cls,label,sign){if(!u)return;
      var n=document.createElement('button');
      n.className='imgflow-modal-nav '+cls;n.setAttribute('aria-label',label);
      n.textContent=sign;
      n.addEventListener('click',function(e){e.stopPropagation();go(u);});
      o.appendChild(n);}
      nav(prev,'imgflow-modal-prev',t.previous||'Previous image','\u2039');
      nav(next,'imgflow-modal-next',t.next||'Next image','\u203a');
      function c(){document.body.removeChild(o);
      document.removeEventListener('keydown',k);
      if(window.location.hash==='#big'&&window.history.replaceState)
      window.history.replaceState(null,'',window.location.pathname+window.location.search);}
      function k(e){if(e.key==='Escape')c();
      else if(e.key==='ArrowLeft'&&prev)go(prev);
      else if(e.key==='ArrowRight'&&next)go(next);}
      o.addEventListener('click',function(e){
      if(e.target===o||e.target===b)c();});
      document.addEventListener('keydown',k);}
      document.addEventListener('click',function(e){
      var a=e.target.closest('[data-imgflow-modal]');
      if(!a)return;e.preventDefault();
      openModal(a,a.getAttribute('data-imgflow-alt'));});
      if(window.location.hash==='#big'){
      var auto=document.querySelector('[data-imgflow-modal][data-imgflow-autoopen]');
      if(auto)openModal(auto,auto.getAttribute('data-imgflow-alt'));}
      })();
    JS

    # @param labels [Hash] texts that replace the script's English ones:
    #   "close", "previous" and "next"
    def self.inject(html, labels = {})
      return html unless html&.include?("data-imgflow-modal")

      style_tag = "<style>\n#{CSS}</style>"
      script_tag = "<script>\n#{labels_js(labels)}#{JS}</script>"

      if html.include?("</head>")
        html = html.sub("</head>") { "#{style_tag}\n</head>" }
        html = html.sub("</body>") { "#{script_tag}\n</body>" } if html.include?("</body>")
      elsif html.include?("</body>")
        html = html.sub("</body>") { "#{style_tag}\n#{script_tag}\n</body>" }
      else
        html = "#{html}\n#{style_tag}\n#{script_tag}"
      end

      html
    end

    # "<" is escaped so that no text can end the script element.
    def self.labels_js(labels)
      return "" if labels.empty?

      "window.imgflowModalLabels=#{JSON.generate(labels).gsub('<', '\\u003c')};\n"
    end
    private_class_method :labels_js
  end

  # Modal wrapping logic for HtmlGenerator — extracted to keep HtmlGenerator
  # under the RuboCop class length limit.
  module ModalWrapper
    # Formats that produce raw URLs/srcsets (not wrappable HTML elements)
    NON_HTML_FORMATS = %w[direct_url naked_srcset].freeze

    # Check if the current markup format produces an HTML element
    def html_element?
      !NON_HTML_FORMATS.include?(@markup_format)
    end

    # Determine if modal behavior is enabled for this image
    # Per-image modal:true/false overrides config default
    # Modal is skipped when an explicit link is set
    def modal_enabled?
      return false if @attributes[:link]

      modal_attr = @attributes[:modal]
      return modal_attr.to_s == "true" if modal_attr

      @config&.image_modal ? true : false
    end

    # Pick the largest existing fallback-format variant for the modal.
    def modal_image_path
      variants = modal_variants
      variants[modal_fallback_format] || @results.last
    end

    # Modal candidates are exactly the explicitly generated modal results plus
    # the tag's own results — never a filesystem scan. Scanning made rendered
    # output depend on cache warmth (fresh CI vs warm dev emitted different
    # candidates) and could construct URLs for files that do not exist.
    def modal_variants
      candidates = @attributes[:modal_results] + @results
      max_width = modal_max_width

      candidates.each_with_object({}) do |result, variants|
        parsed = JekyllImgFlow::FilenameGenerator.new.parse_filename(File.basename(result))
        next if parsed.empty? || (max_width && parsed[:width] > max_width)
        next if variants[parsed[:format]] && modal_width(variants[parsed[:format]]) >= parsed[:width]

        variants[parsed[:format]] = result
      end
    end

    def modal_fallback_format
      @config&.fallback_format.to_s
    end

    def modal_max_width
      return unless @config.respond_to?(:sizes)

      @config.sizes.values.max
    end

    def modal_width(result)
      JekyllImgFlow::FilenameGenerator.new.parse_filename(File.basename(result))[:width] || 0
    end

    # Wrap HTML in modal trigger anchor
    def wrap_with_modal(html)
      variants = modal_variants
      modal_href = html_path(variants[modal_fallback_format] || @results.last)
      return html unless modal_href

      source_formats = variants.keys.reject { |format| format == modal_fallback_format }
      data_attrs = " data-imgflow-modal"
      data_attrs += " data-imgflow-modal-formats=\"#{source_formats.join(',')}\"" unless source_formats.empty?
      alt = @attributes[:alt]
      data_attrs += " data-imgflow-alt=\"#{escape_attr_value(alt)}\"" if alt

      "<a href=\"#{modal_href}\"#{data_attrs}>#{html}</a>"
    end
  end
end
