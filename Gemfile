# frozen_string_literal: true

source "https://rubygems.org"

# Ruby version comes from .ruby-version — one file drives dev, CI, gemspec.
ruby File.read(File.expand_path(".ruby-version", __dir__)).strip

# Pull runtime dependencies from the gemspec automatically.
# Development dependencies are declared below in the :development group,
# not in the gemspec, to avoid drift between the two files.
# See: https://github.com/rubygems/guides/blob/main/gemfile-and-gemspec.md
gemspec

# Pin Jekyll to the 4.4.x line for development/testing.
# The gemspec declares ">= 4.4.1" (the version used by the integration site);
# the Gemfile pins tighter for reproducible dev environments.
gem "jekyll", "~> 4.4.1"

group :jekyll_plugins do
  gem "jekyll_picture_tag", "~> 2.1.3"
end

group :development do
  gem "bundler-audit", "~> 0.9.3"
  gem "debug", "~> 1.11.2", require: false
  gem "exiftool_vendored", "~> 13.59.0"
  gem "jekyll-leaflet", "= 0.2.1"
  gem "ostruct", "~> 0.6.1"
  gem "parallel", "~> 2.2"
  gem "parallel_tests", "~> 5.9.0"
  gem "rake", "~> 13.4.2"
  gem "rspec", "~> 3.13.2"
  gem "rubocop", "~> 1.93.0"
  gem "rubocop-md", "~> 3.0"
  gem "rubocop-performance", "~> 1.27.0"
  gem "rubocop-rake", "~> 0.7.1"
  gem "rubocop-rspec", "~> 3.11.0"
  gem "ruby-lsp-rspec", "~> 0.1.29", require: false
  gem "simplecov", "~> 1.3.0"
  gem "simplecov-cobertura", "~> 4.0.0"
  gem "webmock", "~> 3.38.0"
  gem "yard", "~> 0.9.45"
end
