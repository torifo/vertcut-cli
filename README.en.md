[日本語](./README.md) ・ [**English**](./README.en.md)

# GPX Elevation Profile CLI (vertcut-cli)

<!-- tech-stack:start (auto-generated) -->
<p align="center">
  <img src="https://img.shields.io/badge/Zig-F7A41D?style=for-the-badge&logo=zig&logoColor=white" alt="Zig">
  <img src="https://img.shields.io/badge/Homebrew-FBB040?style=for-the-badge&logo=homebrew&logoColor=white" alt="Homebrew">
</p>
<!-- tech-stack:end -->

A single-binary CLI that parses GPX / position logs and emits **elevation gain, grade, laps, and an
SVG elevation profile**. It turns your tracks into numbers locally — nothing is uploaded to the cloud.
A derivative of `reachtrail`, but a different surface: a scriptable analysis tool, not an app.
Zero dependencies, no network access.

## Quick start
```sh
zig build                                   # → zig-out/bin/vertcut
./zig-out/bin/vertcut testdata/sample.gpx   # distance, gain, grade summary
```

```sh
vertcut ride.gpx --json                 # all stats as JSON
vertcut ride.gpx --profile out.svg      # self-contained SVG elevation profile
vertcut ride.gpx --laps 1km             # split laps by distance
vertcut ride.gpx --laps 10min           # split laps by time
cat ride.gpx | vertcut -                # read from stdin
```

## Core experience
- **Accurate elevation gain**: rejects GPS jitter with threshold hysteresis (default 3 m) so gain isn't inflated.
- **Grade statistics**: average grade, max grade, and the share of distance above a steep threshold (default 10%).
- **Lap splits**: segment by distance (`1km`) or time (`10min`); reports per-lap distance, gain, and time.
- **SVG elevation profile**: self-contained SVG with no external dependencies — embed it directly in a README or page.
- **Machine-readable**: `--json` emits every statistic as one JSON object to pipe into other tools.

> v1 input is **GPX only** (FIT / TCX out of scope). No map rendering — elevation profile only.

## Stack
- **Language**: Zig 0.16 (standard library only, no third-party deps)
- **Parser**: tolerant GPX pull-parser (ignores unknown tags/attributes)
- **Distribution**: single static binary (Homebrew / GitHub Release)
- **Targets**: macOS (arm64 / x86_64), Linux (x86_64)

## Development

### 1. Toolchain
Zig 0.16+. On macOS via Homebrew:
```sh
brew install zig
```

### 2. Build and test
```sh
zig build                     # build
zig build test --summary all  # all tests (33)
```

Tests cover haversine distance, elevation hysteresis, grade/lap math, GPX parsing, and JSON output,
plus a correctness gate asserting elevation gain stays within 1% on a hand-verified reference track.
