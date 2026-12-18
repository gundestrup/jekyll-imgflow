# AGENTS.md — Jekyll ImgFlow

> **Single source of truth for all coding agents working on this project.**
> Tool-specific files (`CLAUDE.md`, `.windsurfrules`, `.devin/instructions.md`) reference this document.

## Project Summary

Jekyll ImgFlow is a Jekyll plugin for automatic image optimization with multiple providers (Sharp, ImageMagick, LibVips, Imgproxy, Weserv, Flyimg) and formats (WebP, AVIF, JPG, PNG). It generates responsive images during Jekyll build and render time.

- **Language:** Ruby 3.4+ (exact development/CI version is declared in `.ruby-version`)
- **Framework:** Jekyll 4.x plugin (Liquid tags + build hooks)
- **Gem:** `jekyll-imgflow` (version is defined in `lib/jekyll-imgflow/version.rb`)
- **License:** AGPL-3.0-or-later
- **Author:** Svend Gundestrup (<svend@gundestrup.dk>)
- **Repo:** <https://github.com/gundestrup/jekyll-imgflow>

## External Resources

- [DeepWiki](https://deepwiki.com/gundestrup/jekyll-imgflow) — supplemental generated architecture reference; repository documentation remains authoritative
- [GitHub repository](https://github.com/gundestrup/jekyll-imgflow) — source, issues, releases, and workflows

## Key Files & Structure

The full file tree with descriptions is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Key entry points:

- `lib/jekyll-imgflow.rb` — Entry point, requires all components
- `lib/jekyll-imgflow/imgflow_tag.rb` — `{% imgflow %}` Liquid tag (main render-time entry)
- `lib/jekyll-imgflow/hooks.rb` — Jekyll site lifecycle hooks
- `lib/jekyll-imgflow/gallery/` — opt-in folder gallery (generator, tree, engine seam, gem layouts); see [docs/usage/gallery.md](docs/usage/gallery.md)
- `lib/jekyll-imgflow/build_time_processor.rb` — Build-time image processing
- `lib/jekyll-imgflow/manifest_manager.rb` — Image version tracking (single source of truth)
- `lib/jekyll-imgflow/providers/` — Provider implementations (see [docs/providers.md](docs/providers.md))
- `lib/jekyll-imgflow/tags/` — Tag validation classes
- `spec/` — RSpec test suite
- `docs/` — All project documentation

## Documentation Index

### Architecture & Design

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — Full component architecture, data flow, and design decisions
- [docs/README.md](docs/README.md) — Documentation index and quick reference

### Setup & Configuration

- [docs/installation.md](docs/installation.md) — Installation guide
- [docs/providers.md](docs/providers.md) — Provider setup and comparison
- [docs/docker.md](docs/docker.md) — Docker services for HTTP providers
- [_config.yml](_config.yml) — Jekyll site configuration with `imgflow:` section

### Usage

- [docs/usage/tags.md](docs/usage/tags.md) — Available Jekyll tags
- [docs/usage/presets.md](docs/usage/presets.md) — Preset system
- [docs/usage/preset-examples.md](docs/usage/preset-examples.md) — Preset examples
- [docs/usage/gallery.md](docs/usage/gallery.md) — Folder gallery
- [docs/picture_tag_migration.md](docs/picture_tag_migration.md) — Migrate from Jekyll Picture Tag

### Development

- [docs/development.md](docs/development.md) — Development guide and workflow
- [docs/testing.md](docs/testing.md) — Testing guide
- [docs/parallel_testing.md](docs/parallel_testing.md) — Parallel testing setup
- [docs/rake.md](docs/rake.md) — All Rake tasks
- [docs/scripts.md](docs/scripts.md) — Development scripts reference

### Testing

- [spec/support/HELPER_METHODS.md](spec/support/HELPER_METHODS.md) — Test helper methods reference
- [spec/support/TEST_PICTURES_README.md](spec/support/TEST_PICTURES_README.md) — Test image fixtures

## Development Commands

See [docs/rake.md](docs/rake.md) for the full list of Rake tasks and [docs/development.md](docs/development.md) for the development workflow. Quick reference:

```bash
rake quick          # Style + fast tests (excludes slow/external)
rake ci             # CI-equivalent RuboCop + RSpec gate (includes external)
rake test           # All tests
rake quality        # Full quality checks
rake rubocop        # Check code style
rake rubocop_fix    # Auto-fix style issues
rake bundler_audit  # Security scan
rake version:show   # Print current gem version
rake version:bump[patch]  # Bump version (patch/minor/major)
rake version:check_changelog  # Verify CHANGELOG has current version entry
rake version:check_consistency  # Verify Ruby literals match .ruby-version
rake version:pre_release  # Both checks above, before tagging
rake start_services  # Start Docker test services manually (only needed to keep them up across runs)
rake stop_services   # Stop Docker test services
rake check_services  # Check if Docker services are running
rake test_http_providers  # HTTP provider end-to-end lanes (imgproxy/weserv/flyimg; auto-starts Docker daemon on macOS and Docker services, always stops services)
rake check_docker_images  # Check if pinned Docker images are outdated (run before releases)
```

See [docs/parallel_testing.md](docs/parallel_testing.md) for parallel test setup and [docs/scripts.md](docs/scripts.md) for utility scripts.

Git hooks live in `bin/hooks/` as tracked files; `bin/install-hooks.sh`
enables them by setting `core.hooksPath` (run once after cloning):

- `pre-commit` runs RuboCop + Semgrep.
- `pre-push` runs `rake ci`, which mirrors the GitHub Actions test and style
  checks, then `rake test_http_providers` — one `IMGFLOW_TEST_PROVIDER` lane per
  HTTP provider (local-only, kept out of CI to save runner resources; services
  are started automatically if down and always stopped when the lanes finish) —
  and verifies Docker image pins for release tags.

CI and local development read the exact Ruby version from the committed
`.ruby-version` file. The Sharp CLI version is declared in `package.json`.

## Code Quality Tools

| Tool | Config | Purpose |
| --- | --- | --- |
| RuboCop | `.rubocop.yml` | Code style (Ruby 3.4, double quotes, max line 100) |
| RSpec | `.rspec` / `.rspec_parallel` | Test framework with coverage |
| SimpleCov | (in spec_helper) | Coverage reporting |
| Codecov | `codecov.yml` | Coverage upload in CI (Cobertura XML via `simplecov-cobertura`) |
| SonarQube Cloud | `sonar-project.properties` | CI scan in `ci.yml`; imports `coverage/coverage.json` (SimpleCov JSON) |
| Bundler Audit | — | Security vulnerability scanning |
| Parallel Tests | `.parallel_tests.yml` | Parallel test execution |

## Coding Conventions

- **Frozen string literals:** All files must start with `# frozen_string_literal: true`
- **String quotes:** Double quotes (`"..."`) enforced by RuboCop
- **Line length:** Max 100 characters
- **Method length:** Max 50 lines (RuboCop)
- **Cyclomatic complexity:** Max 12 (RuboCop)
- **Hash syntax:** modern syntax (`key: value`), not hash rockets
- **No trailing commas** in hash literals
- **Namespace:** `JekyllImgFlow::` for library code, `Jekyll::ImgflowTag` for the Liquid tag
- **Providers:** Inherit `JekyllImgFlow::Providers::BaseProvider`, implement `available?` and `execute`
- **Tags:** Inherit `JekyllImgFlow::Tags::BaseTag`, implement `process`
- **Error handling:** Rescue specific errors, not bare `rescue` or `rescue Exception`

## Architecture Notes

**Full architecture documentation:** [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)

Key points (see the linked doc for details):

- **Usage-driven generation:** only files referenced by rendered tags are generated and published — there is no bulk matrix generation and originals are not published by default. `pregenerate: true` (development only) warms the cache without affecting what ships; `publish_originals: true` opts back into publishing originals
- **ManifestManager** is the single source of truth for image versions, persisted to `<source>/<cache_dir>/imgflow-manifest.json` (survives `_site` wipes and is excluded from Jekyll output/watch processing); per-version SHA-256 source digests drive cache invalidation
- **ProviderRegistry** auto-discovers providers from `lib/jekyll-imgflow/providers/*.rb`; first available from `config.backend_priority` is used
- **TagRegistry** auto-discovers tags from `lib/jekyll-imgflow/tags/*_tag.rb`

## Testing Conventions

**Full testing guide:** [docs/testing.md](docs/testing.md)
**Test helper reference:** [spec/support/HELPER_METHODS.md](spec/support/HELPER_METHODS.md)
**Parallel testing:** [docs/parallel_testing.md](docs/parallel_testing.md)

Key rules:

- The full test suite must pass with 0 failures; do not introduce regressions or reduce coverage
- Use `:unit` tag for unit tests, `:slow` tag for slow tests (excluded by default)
- Mock Docker services in tests; do not require real HTTP providers for unit tests
- Reset singleton methods and shared state in `after` blocks to prevent cross-test contamination
- Tests should assert concrete behavior (outputs, side effects, return values), not just absence of errors

### Test Infrastructure Lessons (v0.1.6 wipe bug)

The v0.1.6 bug (optimized images wiped from `_site` on rebuild) went undetected because:

1. **`keep_files: ["assets"]` in spec_helper.rb** — this prevented Jekyll from cleaning `_site/assets/` between builds, masking the exact bug. **Removed in v0.1.7** — do not re-add it.
2. **Most tests use mock sites (RSpec doubles)** — they never run `jekyll build` end-to-end, so they never exercise Jekyll's site reset behavior.
3. **No file placement verification** — tests checked that files existed *somewhere*, but not whether they were in the source directory (correct) vs `_site` (bug).
4. **No second-build tests** — only `spec/realworld_build_spec.rb` (tagged `:slow`) runs `jekyll build` twice to check for the wipe.

To prevent similar bugs: run `bundle exec rspec --tag slow` before releases, and add file-placement assertions to integration tests.

## Release Process

Before committing or releasing, update all relevant documentation, including
README examples, usage guides, development documentation, architecture notes,
and the changelog. Documentation must describe the behavior that is actually
being committed or released.

Release prerequisites:

- Authenticate GitHub CLI once with `gh auth login`.
- Keep the working tree free of untracked files.
- Install git hooks once with `bin/install-hooks.sh` (pre-commit: rubocop
  - semgrep, pre-push: `rake ci` + docker image check on tag pushes).

The release flow uses rake tasks and a trusted-publishing GitHub Actions
workflow (`.github/workflows/release.yml`). Pushing a `v*` tag triggers the
workflow, which builds the gem, uploads it to the GitHub release, and
publishes to RubyGems via OIDC trusted publishing.

```bash
# 1. Check if Docker image pins in docker-compose.base.yml are outdated
bundle exec rake check_docker_images
# If any are outdated, update the pins, run `rake start_services`, and re-test

# 2. Bump the version
bundle exec rake 'version:bump[patch]'    # or minor/major

# 3. Add a CHANGELOG entry: "## [0.1.12] - YYYY-MM-DD"
#    (the rake task prints the exact header to add)

# 4. Verify the CHANGELOG entry + Ruby-version consistency
bundle exec rake version:pre_release

# 5. Commit the version bump and changelog
git add lib/jekyll-imgflow/version.rb CHANGELOG.md Gemfile.lock
git commit -m "Release v0.1.12"

# 6. Tag and push (triggers the release workflow)
git tag v0.1.12
git push origin main --tags
```

Do not create GitHub Release pages manually. The release workflow creates the
GitHub release (with the `.gem` artifact) and publishes to RubyGems
automatically.

## Do NOT

- Do not modify production code beyond what is necessary for the task
- Do not add or remove comments unless explicitly requested
- Do not create unnecessary files (helpers, scripts, docs) unless required
- Do not bypass RuboCop rules — fix the code, not the config
- Do not use `puts`/`print` in production code — use `Jekyll.logger`
- Do not rescue `Exception` — rescue `StandardError` or specific error classes
- Do not use `eval`, `class_eval`, or `send` with user input
