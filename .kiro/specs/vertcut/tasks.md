# vertcut Tasks

## Implementation Plan

### Wave 1 (parallel — no dependencies)
- [ ] **Task 1.1**: Project scaffold
  - What: `build.zig`, `build.zig.zon`, `src/main.zig` hello, `zig build` + `zig build test` wired.
  - Files: `build.zig`, `build.zig.zon`, `src/main.zig`
  - Done when: `zig build test` passes on an empty test.
  - Depends on: none

- [ ] **Task 1.2**: `geo.zig` haversine
  - What: distance between two lat/lon; unit tests against known pairs.
  - Files: `src/geo.zig`
  - Done when: distance for a known pair within 0.1% of reference.
  - Depends on: none

- [ ] **Task 1.3**: GPX fixtures
  - What: add `testdata/sample.gpx` (real-ish track) and `testdata/jitter.gpx` (flat track with elevation noise).
  - Files: `testdata/*.gpx`
  - Done when: files committed and well-formed.
  - Depends on: none

### Wave 2 (after Wave 1)
- [ ] **Task 2.1**: `gpx.zig` pull-parser
  - What: scan `<trkpt>` → `[]TrackPoint`; tolerant of unknown tags/attrs; handle missing ele/time.
  - Files: `src/gpx.zig`
  - Done when: parsing `sample.gpx` yields expected point count and first/last coordinates (unit test).
  - Depends on: Task 1.1, 1.3

- [ ] **Task 2.2**: `stats.zig` core
  - What: distance sum, elevation gain/loss with threshold hysteresis, min/max ele, elapsed.
  - Files: `src/stats.zig`
  - Done when: gain on `jitter.gpx` ≈ 0 at default threshold; distance matches geo sum (unit test).
  - Depends on: Task 1.2, 2.1

### Wave 3 (after Wave 2)
- [ ] **Task 3.1**: Grade + lap stats
  - What: avg/max grade, steep_pct, lap splitting by distance and duration.
  - Files: `src/stats.zig`
  - Done when: lap boundaries and grade math verified on fixtures (unit test).
  - Depends on: Task 2.2

- [ ] **Task 3.2**: `output.zig` (table + JSON)
  - What: human table writer; JSON serializer for `Summary`.
  - Files: `src/output.zig`
  - Done when: `--json` golden matches; table renders.
  - Depends on: Task 2.2

- [ ] **Task 3.3**: `svg.zig` profile
  - What: self-contained SVG elevation-over-distance polyline with axes/labels.
  - Files: `src/svg.zig`
  - Done when: SVG output byte-stable against golden; opens in a browser.
  - Depends on: Task 2.1

### Wave 4 (after Wave 3)
- [ ] **Task 4.1**: `args.zig` + `main.zig` wiring
  - What: flag parsing, stdin (`-`), multi-file, error sets, exit codes.
  - Files: `src/args.zig`, `src/main.zig`
  - Done when: every CLI row in design.md behaves; bad args exit 2, errors exit 1.
  - Depends on: Task 3.2, 3.3

### Wave 5 (after Wave 4)
- [ ] **Task 5.1**: Correctness gate test
  - What: hand-verified reference track; assert gain within 1% (NFR).
  - Files: `src/stats_test.zig`, `testdata/reference.gpx`
  - Depends on: Task 4.1
- [ ] **Task 5.2**: Cross-compile + CI + README
  - What: GH Actions matrix (mac arm64/x86_64, linux x86_64) static builds; usage README; Homebrew formula stub.
  - Files: `.github/workflows/release.yml`, `README.md`, `Formula/vertcut.rb`
  - Depends on: Task 4.1

## Progress
- Total: 10 tasks | Completed: 0 | In Progress: 0
