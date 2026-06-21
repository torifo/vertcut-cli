# vertcut Design

## Overview
A single-binary Zig CLI. The pipeline is: read GPX → pull-parse track points → compute geo/elevation/grade statistics → split into laps → render output (human table, JSON, or SVG profile). No third-party libraries; only the Zig standard library. An arena allocator is used per input file so all parsed points are freed in one shot.

## Architecture

### Components
- **`main.zig` (cli)**: parse argv, build a `Config`, dispatch over inputs, choose output writer, set exit code.
- **`args.zig`**: minimal flag parser (`--profile`, `--laps`, `--threshold`, `--steep`, `--json`, `-` for stdin).
- **`gpx.zig`**: streaming pull-parser that scans for `<trkpt lat=".." lon="..">…<ele>..</ele><time>..</time></trkpt>` and yields `TrackPoint`s. Tolerant of unknown elements/attributes.
- **`geo.zig`**: haversine distance between two lat/lon points.
- **`stats.zig`**: elevation gain/loss with threshold smoothing, grade stats, min/max elevation, elapsed time, lap splitting.
- **`svg.zig`**: render a self-contained SVG elevation-over-distance polyline with axes/labels.
- **`output.zig`**: human-readable table and JSON serialization of `Summary`.

### Data Flow
```mermaid
sequenceDiagram
  main->>args: parse argv
  main->>gpx: parse(file or stdin)
  gpx-->>main: []TrackPoint
  main->>stats: summarize(points, config)
  stats-->>main: Summary
  alt --profile
    main->>svg: render(points) -> out.svg
  else --json
    main->>output: writeJson(Summary)
  else default
    main->>output: writeTable(Summary)
  end
```

## Data Models
```zig
const TrackPoint = struct {
    lat: f64,
    lon: f64,
    ele: ?f64,        // meters; null if absent
    time: ?i64,       // unix seconds; null if absent
};

const Lap = struct {
    index: usize,
    distance_m: f64,
    gain_m: f64,
    duration_s: ?i64,
};

const Summary = struct {
    distance_m: f64,
    gain_m: f64,
    loss_m: f64,
    ele_min: ?f64,
    ele_max: ?f64,
    elapsed_s: ?i64,
    grade_avg: f64,    // percent
    grade_max: f64,    // percent
    steep_pct: f64,    // % of distance above steep threshold
    laps: []Lap,
};

const Config = struct {
    threshold_m: f64 = 3.0,
    steep_pct: f64 = 10.0,
    lap_by: ?Lap_Spec = null,  // distance_m or duration_s
    profile_path: ?[]const u8 = null,
    json: bool = false,
};
```

## Algorithms
- **Distance**: haversine on consecutive points; accumulate.
- **Elevation gain/loss**: walk points tracking a running reference elevation; only commit a delta to gain/loss when |ele - reference| ≥ `threshold_m`, then advance the reference. This is the standard hysteresis approach that rejects GPS jitter (US-002).
- **Grade**: per-segment `rise/run * 100`; `grade_avg` = total rise over total run; `grade_max` = max per-segment grade over a minimum run length (to avoid divide-by-tiny spikes); `steep_pct` = sum of segment distances with grade ≥ `steep_pct` / total distance.
- **Laps**: accumulate distance or time; emit a `Lap` each time the configured span is crossed; final partial lap included.

## CLI Surface
| Invocation | Behavior |
|---|---|
| `vertcut file.gpx` | human table summary |
| `vertcut file.gpx --json` | JSON object |
| `vertcut file.gpx --profile out.svg` | write SVG profile (still prints summary) |
| `vertcut file.gpx --laps 1km` | per-lap table by distance |
| `vertcut file.gpx --laps 10min` | per-lap table by time |
| `vertcut - ` | read GPX from stdin |
| `vertcut a.gpx b.gpx` | summarize each, labeled |

## Error Handling
- Custom error set `VertcutError { FileNotFound, ParseError, InvalidArg, OutputNotWritable, NoTrackPoints }`.
- Errors print `vertcut: <file>: <message>` to stderr; exit code 1 (usage errors exit 2).
- Missing `<ele>` on all points → elevation stats reported as `n/a`, not an error.

## Testing Strategy
- **Unit**: `geo` haversine against known coordinate pairs; `stats` gain/loss against a synthetic profile with injected jitter; grade math; lap boundaries.
- **Golden**: a committed fixture `testdata/sample.gpx` → assert `Summary` JSON matches a checked-in golden; assert SVG output byte-stable.
- **Correctness gate**: hand-verified reference track; assert gain within 1% (NFR).
- All tests run via `zig build test`.

## Build & Distribution
- `build.zig` produces `vertcut` executable; `zig build test` runs unit tests.
- Cross-compile targets: `aarch64-macos`, `x86_64-macos`, `x86_64-linux` via `-Dtarget`.
- Release: GitHub Actions matrix builds static binaries; Homebrew formula points at release tarballs.
