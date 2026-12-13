# Enhanced ImgFlow Performance Benchmark Report (DEFAULT SET)

**Generated:** 2026-12-13T14:56:40+0100
**Ruby Version:** 3.4.13
**Operating System:** macOS 27.2.1
**CPU:** Apple M2
**Memory:** 24.0 GB
**CPU Cores:** 8 total, 7 used for testing
**Test Set:** DEFAULT SET (1 image)

## Summary Table

| Provider | Cold (s) | Warm (s) | Images Generated | Total Size (MB) | Avg Size (KB) |
| --- | ---: | ---: | ---: | ---: | ---: |
| SHARP | 77.51 | 0.87 | 20 | 18.23 | 933.26 |
| LIBVIPS | 55.89 | 0.96 | 20 | 18.44 | 944.16 |
| IMAGEMAGICK | 33.4 | 0.81 | 20 | 14.05 | 719.12 |

## Cache Performance

| Provider | Cold Misses | Warm Hits | Warm Misses | Warm Hit Rate (%) |
| --- | ---: | ---: | ---: | ---: |
| SHARP | 20 | 40 | 0 | 100.0 |
| LIBVIPS | 20 | 40 | 0 | 100.0 |
| IMAGEMAGICK | 20 | 40 | 0 | 100.0 |

## Processing Time by Primary Operation (s)

| Provider | resize |
| --- | ---: |
| SHARP | 76.975 |
| LIBVIPS | 55.514 |
| IMAGEMAGICK | 33.039 |

## Compression Ratio by Format (% saved)

| Provider | avif | jpg | png | webp |
| --- | ---: | ---: | ---: | ---: |
| SHARP | 93.2% | 93.5% | 20.3% | 94.2% |
| LIBVIPS | 93.0% | 92.9% | 20.0% | 94.1% |
| IMAGEMAGICK | 91.4% | 90.0% | 49.1% | 93.3% |

## Test Library Information

**Total Input Library Size:** 3.69 MB
**Number of Test Images:** 1
**Test Sizes:** 400, 800, 1200, 1600px
**Output Formats:** avif, webp, png, jpg

## Key Findings

- **Fastest Provider:** imagemagick
- **Total Processing Time:** 166.8s

---

*This report was generated automatically by the ImgFlow performance benchmark test.*
