# Scripts & Utilities

## Overview

ImgFlow includes various scripts for development, testing, and maintenance tasks.

## Development Scripts

### Debugging Tools

```bash
ruby scripts/debug_picture_tag.rb      # Test Picture Tag adaptor
ruby scripts/debug_test_url.rb         # Test URL handling
ruby scripts/test_enhanced_adaptor.rb  # Test adaptor with attributes
ruby scripts/test_html_generator.rb    # Test HTML generation
```

### Testing Tools

```bash
./scripts/run_tests.sh                # Run test suite
ruby scripts/test_logger.rb status    # Show test status
```

### Maintenance Tools

```bash
npm run audit                         # Dependency vulnerability audit gate
rake docs:demo                        # Regenerate docs/assets demo captures
                                      # (needs Chrome, ffmpeg, img2webp)
```

### Cleanup Tools

```bash
ruby scripts/cleanup_test_artifacts.rb # Clean test files and services
```

## Bin Scripts

### CLI Tools

```bash
bin/imgflow_migrate_presets            # Migrate Picture Tag presets
bin/imgflow_migrate_presets --preview  # Preview migration
```

### Git Hooks

```bash
bin/install-hooks.sh                  # Enable tracked bin/hooks/ via core.hooksPath
                                      # pre-commit: rubocop + semgrep, pre-push: rake ci
```

## Quick Reference

| Script | Purpose | Usage |
| --- | --- | --- |
| `debug_picture_tag.rb` | Picture Tag adaptor testing | `ruby scripts/debug_picture_tag.rb` |
| `debug_test_url.rb` | URL testing | `ruby scripts/debug_test_url.rb` |
| `test_enhanced_adaptor.rb` | Adaptor attributes | `ruby scripts/test_enhanced_adaptor.rb` |
| `test_html_generator.rb` | HTML generation | `ruby scripts/test_html_generator.rb` |
| `run_tests.sh` | Test runner | `./scripts/run_tests.sh` |
| `test_logger.rb` | Test status | `ruby scripts/test_logger.rb status` |
| `npm-audit.mjs` | Dependency audit gate | `npm run audit` |
| `docs-demo.sh` | Demo capture generation | `rake docs:demo` |
| `cleanup_test_artifacts.rb` | Cleanup | `ruby scripts/cleanup_test_artifacts.rb` |
| `imgflow_migrate_presets` | Preset migration | `bin/imgflow_migrate_presets` |
| `install-hooks.sh` | Git hooks setup | `bin/install-hooks.sh` |

## Development Workflow

```bash
# 1. Debug issues
ruby scripts/debug_picture_tag.rb

# 2. Run tests
./scripts/run_tests.sh

# 3. Check status
ruby scripts/test_logger.rb status

# 4. Clean up if needed
ruby scripts/cleanup_test_artifacts.rb
```

## Migration Workflow

```bash
# 1. Preview migration
bin/imgflow_migrate_presets --preview

# 2. Perform migration
bin/imgflow_migrate_presets

# 3. Test results
bundle exec rspec spec/picture_tag_*_spec.rb
```

## Performance Testing

```bash
# Run the performance benchmark spec (sequential, with profiling)
rake spec_performance

# View results
cat docs/performance/README.Performance.md
```

For comprehensive testing via Rake tasks, see [rake.md](rake.md).

---

**Related:**

- [development.md](development.md) - Development workflow
- [testing.md](testing.md) - Testing guide
- [rake.md](rake.md) - Rake tasks reference
- [picture_tag_migration.md](picture_tag_migration.md) - Migration guide
