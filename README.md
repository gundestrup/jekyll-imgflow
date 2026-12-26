<!-- markdownlint-disable MD033 -->
# ImgFlow <a href="https://gundestrup.github.io/flow/"><img align="right" src="https://gundestrup.github.io/flow/assets/badges/part-of-flow.svg?v=2" alt="Part of Flow software" height="40"></a>

<!-- markdownlint-enable MD033 -->
![Jekyll ImgFlow](docs/assets/images/jekyll-imgflow-logo.png)

A [Jekyll](https://jekyllrb.com/) plugin for automatic image optimization with multiple providers and formats.
Requires Ruby 3.4+ and Jekyll 4.4.1–4.x.

[![CI](https://github.com/gundestrup/jekyll-imgflow/actions/workflows/ci.yml/badge.svg)](https://github.com/gundestrup/jekyll-imgflow/actions/workflows/ci.yml)
[![Gem Version](https://img.shields.io/gem/v/jekyll-imgflow)](https://rubygems.org/gems/jekyll-imgflow)
<!-- markdownlint-disable MD033 -->
[<img src="https://devin.ai/assets/askdeepwiki.png" alt="Ask DeepWiki" height="20"/>](https://deepwiki.com/gundestrup/jekyll-imgflow)
<!-- markdownlint-enable MD033 -->
[![Status](https://img.shields.io/badge/status-active-success)](https://github.com/gundestrup/jekyll-imgflow)
[![Semgrep](https://img.shields.io/badge/Semgrep-scanned-1B2B34?logo=semgrep&logoColor=white)](https://semgrep.dev/)
[![CodeFactor](https://www.codefactor.io/repository/github/gundestrup/jekyll-imgflow/badge)](https://www.codefactor.io/repository/github/gundestrup/jekyll-imgflow)
[![Quality Gate Status](https://sonarcloud.io/api/project_badges/measure?project=gundestrup_jekyll-imgflow&metric=alert_status)](https://sonarcloud.io/summary/new_code?id=gundestrup_jekyll-imgflow)
[![codecov](https://codecov.io/gh/gundestrup/jekyll-imgflow/branch/main/graph/badge.svg)](https://codecov.io/gh/gundestrup/jekyll-imgflow)
[![VS Code Extension](https://img.shields.io/badge/VS%20Code%20Companion-jekyll--imgflow-blue?logo=visual-studio-code)](https://github.com/gundestrup/jekyll-imgflow-vscode)
[![License](https://img.shields.io/github/license/gundestrup/jekyll-imgflow)](LICENSE)

<!-- markdownlint-disable MD033 -->
<picture>
  <source
    srcset="docs/assets/jekyll-imgflow-demo.avif"
    type="image/avif">
  <source
    srcset="docs/assets/jekyll-imgflow-demo.webp"
    type="image/webp">
  <img src="docs/assets/jekyll-imgflow-demo.png"
       alt="jekyll-imgflow demo">
</picture>
<!-- markdownlint-enable MD033 -->

## 🚀 Quick Start

```bash
# Add to your Gemfile
gem 'jekyll-imgflow'

# Install
bundle install

# Configure (_config.yml) — only originals and output are required,
# everything else has sensible defaults:
imgflow:
  originals: "assets/images/originals"
  output: "assets/images/optimized"

# Use in templates
{% imgflow photo.jpg resize width:800 %}
```

> **Configuration:** Only `originals` and `output` are required in `_config.yml`
> — everything else has sensible defaults. See the
> [Installation Guide](docs/installation.md#4-add-to-_configyml) for full options.
>
> **Note:** Image references require exact filenames (or paths relative to
> `originals`). There is no fuzzy matching during the build yet — if you type
> `photo.jpg` but the file is `photo.jpeg`, the build will fail with an error.
>
> For editor autocomplete while writing `{% imgflow %}` tags, install the
> [VS Code companion extension](https://github.com/gundestrup/jekyll-imgflow-vscode).

<!-- markdownlint-disable MD033 -->
<picture>
  <source
    srcset="https://raw.githubusercontent.com/gundestrup/jekyll-imgflow-vscode/main/docs/assets/image-flow.avif"
    type="image/avif">
  <source
    srcset="https://raw.githubusercontent.com/gundestrup/jekyll-imgflow-vscode/main/docs/assets/image-flow.webp"
    type="image/webp">
  <img src="https://raw.githubusercontent.com/gundestrup/jekyll-imgflow-vscode/main/docs/assets/image-flow.png"
       alt="jekyll-imgflow-vscode: filename, width/format and markup parameter autocomplete">
</picture>
<!-- markdownlint-enable MD033 -->

## ✨ Key Features

- **Multiple Providers**: [Sharp](https://github.com/lovell/sharp), [ImageMagick](https://github.com/ImageMagick/ImageMagick), [LibVips](https://github.com/libvips/libvips), [Imgproxy](https://github.com/imgproxy/imgproxy), [Weserv](https://github.com/weserv/images), [Flyimg](https://github.com/flyimg/flyimg)
- **Modern Formats**: WebP, AVIF, JPG, PNG with automatic fallbacks
- **Folder Gallery** (opt-in): a browsable photo gallery built from a folder tree, with downloads, optional camera/place metadata, date/place/map pages and a film roll; with jekyll-client-search installed, pictures and albums are searchable without configuration. See [Folder gallery](docs/usage/gallery.md)
- **Eight Languages**: The gallery and image viewer speak Arabic, Chinese (simplified), Danish, English, French, German, Hindi and Spanish; you can [change the texts or add a language](docs/usage/gallery.md#language)
- **Picture Tag Support**: Full [Jekyll Picture Tag](https://github.com/robwierzbowski/jekyll_picture_tag) compatibility
- **Usage-Driven Generation**: Only the images your pages actually reference are generated and shipped — no bulk matrix, no unused files in `_site`
- **Docker Services**: Ready-to-use image processing containers
- **Parallel Testing**: Fast test execution with CPU optimization

## 📚 Documentation

### Getting Started

- **[Installation Guide](docs/installation.md)** - Detailed setup instructions
- **[Basic Usage](docs/usage/)** - Core functionality and examples
- **[Tag Options](docs/usage/tag-options.md)** - Every `{% imgflow %}` parameter
- **[Picture Tag Migration](docs/picture_tag_migration.md)** - Migrate from Picture Tag

### Configuration

- **[Provider Setup](docs/providers.md)** - Configure image providers
- **[Docker Services](docs/docker.md)** - Using Docker containers
- **[Presets System](docs/usage/presets.md)** - Predefined configurations
- **[Folder Gallery](docs/usage/gallery.md)** - Browsable photo gallery from a folder tree (opt-in)

### Development

- **[Development Guide](docs/development.md)** - Contributing and setup
- **[Testing Guide](docs/testing.md)** - Running and writing tests
- **[Scripts Reference](docs/scripts.md)** - Development utilities

### Performance

- **[Provider Comparison](docs/providers.md)** - Performance benchmarks
- **[Parallel Testing](docs/parallel_testing.md)** - Fast test execution

## 🏗️ Architecture Overview

ImgFlow generation is **usage-driven**: only the image files referenced by rendered
tags are generated and published. There is no bulk size/format matrix generation, and
originals are not copied into `_site` by default — shipping content nobody references
is waste. (`pregenerate: true` warms the cache in development without changing what
ships; `publish_originals: true` opts back into publishing originals.)

**See:** [ARCHITECTURE.md](docs/ARCHITECTURE.md) for detailed component architecture and data flow

### Quick Overview

- **Runtime Flow** - Process images on-demand during template rendering; every emitted file is registered for publication
- **Build-Time Flow** - Manifest maintenance during Jekyll build, plus optional cache warming (`pregenerate`)
- **Providers** - Image processing backends (CLI tools, HTTP APIs)
- **Tags** - Jekyll template tags for image optimization

## 🎯 Provider Support

### HTTP API Services (Recommended)

- **[Imgproxy](https://github.com/imgproxy/imgproxy)** - Fast, reliable (Port 4022)
- **[Weserv](https://github.com/weserv/images)** - Battle-tested (Port 4026)
- **[Flyimg](https://github.com/flyimg/flyimg)** - On-the-fly processing (Port 4030)

### CLI Tools (Local)

- **[Sharp](https://github.com/lovell/sharp)** - Node.js/libvips processing
- **[ImageMagick](https://github.com/ImageMagick/ImageMagick)** - Feature-rich
- **[LibVips](https://github.com/libvips/libvips)** - Memory efficient

**See:** [providers.md](docs/providers.md) for detailed provider comparison and setup

### SVG File Handling

SVG files are supported as input by all providers. Since SVGs are vector
graphics, they are rasterized before format conversion (WebP, AVIF, JPG, PNG).

- **Weserv** (via librsvg): When an SVG has no explicit pixel dimensions
  (e.g. `width="100%"` with a large `viewBox`), ImgFlow automatically
  caps the rasterization at 2000px wide to prevent memory exhaustion.
  If a resize or crop operation is present, the target dimensions are used
  directly.
- **Sharp, LibVips, Imgproxy, Flyimg**: Handle SVGs via their respective
  rasterization backends. SVGs with very large viewBox dimensions may be
  slow or fail depending on the provider's memory limits.
- **ImageMagick**: SVG processing is slower than other providers without
  the `librsvg` delegate installed. Set `FULL_SVG_TEST=true` to include
  SVGs in ImageMagick test runs.

SVGs with explicit `width` and `height` attributes (in pixels, not
percentages) are always processed at the specified size first, then resized
to the target dimensions — this is the recommended way to author SVGs for
image processing.

## 🚀 Quick Commands

```bash
# Development
bundle exec jekyll serve              # Start development server
bundle exec jekyll build              # Build site

# Testing
rake quick                           # Quick checks (style + tests)
rake test                            # All tests
rake parallel:test                   # Parallel testing (faster)

# Docker Services (test tasks start/stop these automatically)
rake start_services                  # Start services manually for repeated test runs
rake check_services                  # Verify services
rake stop_services                   # Stop services
```

**See:** [testing.md](docs/testing.md) for comprehensive testing guide, [scripts.md](docs/scripts.md) for development utilities, and [rake.md](docs/rake.md) for all available Rake tasks

## 📦 Installation

### Quick Setup

```bash
# Add to Gemfile
gem 'jekyll-imgflow'

# Install
bundle install

# Configure (_config.yml) — only originals and output required:
imgflow:
  originals: "assets/images/originals"
  output: "assets/images/optimized"
  # cache_dir defaults to ".cache/imgflow" (stores manifest, survives _site wipes)

# Use in templates
{% imgflow photo.jpg resize width:800 %}

# Or use built-in presets:
{% imgflow photo.jpg preset:gallery %}
```

**Built-in presets:** `gallery` (400px, avif/webp/jpg, Q80), `hero` (800px, avif/webp/jpg, Q85), `thumbnail` (150px, webp/jpg, Q75). They work without installation. To copy editable versions, add `require "jekyll-imgflow/tasks"` to the site's `Rakefile`, then run `rake imgflow:install_presets`.

**See:** [installation.md](docs/installation.md) for detailed installation and
[all configuration options](docs/installation.md#4-add-to-_configyml),
[tag-options.md](docs/usage/tag-options.md) for every `{% imgflow %}` option
(operations, HTML attributes, `markup:` output formats),
[presets.md](docs/usage/presets.md) for the preset system

## 🐳 Docker Setup (Recommended)

Test tasks that need the HTTP providers (e.g. `rake test_http_providers`)
start these services automatically and stop them when the run finishes.
Use the commands below only to keep services up across repeated runs:

```bash
# Start all services (pulls latest pinned images first)
rake start_services

# Check services
rake check_services

# Check if pinned images are outdated (run before releases)
rake check_docker_images

# Stop services
rake stop_services
```

**See:** [docker.md](docs/docker.md) for detailed Docker configuration and services

## 🔄 Picture Tag Migration

ImgFlow provides full compatibility with [Jekyll Picture Tag](https://github.com/robwierzbowski/jekyll_picture_tag):

```bash
# Preview migration
bin/imgflow_migrate_presets --preview

# Migrate presets
bin/imgflow_migrate_presets
```

**See:** [Picture Tag Migration Guide](docs/picture_tag_migration.md)

## 📊 Performance

Latest benchmarks show **Sharp** as the fastest provider:

| Provider | Time (s) | Speed |
| ---------- | ---------- | ------- |
| [Sharp](https://github.com/lovell/sharp) | 13.97 | 🏆 Fastest |
| [LibVips](https://github.com/libvips/libvips) | 21.89 | Very Fast |
| [Weserv](https://github.com/weserv/images) | 30.19 | Fast |
| [ImageMagick](https://github.com/ImageMagick/ImageMagick) | 30.62 | Fast |
| [Imgproxy](https://github.com/imgproxy/imgproxy) | 31.27 | Fast |

**See:** [Provider Comparison](docs/providers.md) for detailed benchmarks

## 🛠️ Development

### Quick Setup

```bash
# Clone and setup
git clone <repository>
cd jekyll-imgflow
bundle install

# Download test images
rake download_test_images

# Run the CI-equivalent checks locally
rake ci

# Run the local Semgrep Pro rules directly
semgrep scan --pro --config .semgrep.yml --error .

# Sync the repository scan and findings with the Semgrep dashboard
# (requires semgrep login or SEMGREP_APP_TOKEN)
semgrep ci
```

### Key Files

- **`lib/jekyll-imgflow.rb`** - Main module
- **`lib/jekyll-imgflow/imgflow_tag.rb`** - Main tag implementation
- **`lib/jekyll-imgflow/html_generator.rb`** - HTML generation
- **`lib/jekyll-imgflow/picture_tag_adaptor.rb`** - Picture Tag compatibility

**See:** [development.md](docs/development.md) for complete development setup, scripts, and workflows

## 🤝 Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests for new functionality
5. Run `rake quality` to check all quality metrics
6. Submit a pull request

**See:** [development.md](docs/development.md) for detailed guidelines and [scripts.md](docs/scripts.md) for development utilities

### Help improve a translation

No native speaker has checked the Arabic, Chinese, French, German, Hindi and
Spanish texts yet. If something sounds wrong in your language, correct the file
in [`locales/`](lib/jekyll-imgflow/locales) and open a pull request, or describe it in
an [issue](https://github.com/gundestrup/jekyll-imgflow/issues).

## 📄 License

This project is licensed under the AGPL-3.0-or-later License - see the [LICENSE](LICENSE) file for details.

## 🔗 Links

- **[Documentation](docs/README.md)** - Complete documentation
- **[GitHub Repository](https://github.com/gundestrup/jekyll-imgflow)** - Source code
- **[Issue Tracker](https://github.com/gundestrup/jekyll-imgflow/issues)** - Report issues
- **[Releases](https://github.com/gundestrup/jekyll-imgflow/releases)** - Latest versions

---

**ImgFlow** - Fast, flexible image optimization for Jekyll sites 🚀
