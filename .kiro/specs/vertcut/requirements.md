# vertcut Requirements

## Overview
`vertcut` is a fast, single-binary CLI (written in Zig) that parses GPS track logs and reports vertical/terrain statistics: total elevation gain & loss, grade distribution, distance, lap splits, and an SVG elevation profile. It is a derivative of `reachtrail` but a distinct surface — a scriptable analysis tool rather than an app. MVP targets the **GPX** format; FIT/TCX are out of scope for v1.

## Personas
- **Athlete** — trail runner / cyclist / hiker who wants quick, accurate stats from a recorded track without uploading to a cloud service.
- **Tinkerer/dev** — wants a scriptable, JSON-emitting tool to pipe track data into other workflows.

## User Stories

### US-001: Summarize a track
**As an** athlete **I want to** run one command on a GPX file **So that** I see distance, elevation gain/loss, and duration immediately.

**Acceptance Criteria:**
- WHEN the user runs `vertcut <file.gpx>` with a valid file THE SYSTEM SHALL print total distance, total elevation gain, total elevation loss, min/max elevation, and elapsed time to stdout.
- IF the file path does not exist THEN THE SYSTEM SHALL print an error to stderr and exit with a non-zero status.
- IF the file is not valid GPX THEN THE SYSTEM SHALL print a parse error naming the file and exit with a non-zero status.

### US-002: Accurate elevation gain (noise handling)
**As an** athlete **I want** elevation gain computed with smoothing **So that** GPS jitter does not inflate the number.

**Acceptance Criteria:**
- THE SYSTEM SHALL apply an elevation-smoothing threshold before accumulating gain/loss.
- WHEN the user passes `--threshold <meters>` THE SYSTEM SHALL use that value as the minimum elevation delta counted toward gain/loss.
- IF `--threshold` is not provided THEN THE SYSTEM SHALL use a documented default (3 m).

### US-003: Grade / gradient stats
**As an** athlete **I want** gradient statistics **So that** I understand how steep the route was.

**Acceptance Criteria:**
- WHEN summarizing THE SYSTEM SHALL report average grade, maximum grade, and the percentage of distance spent above a steep threshold.
- WHEN the user passes `--steep <percent>` THE SYSTEM SHALL use that value as the steep-grade threshold (default 10%).

### US-004: Lap / split breakdown
**As an** athlete **I want** the track split into laps **So that** I can compare segments.

**Acceptance Criteria:**
- WHEN the user passes `--laps <distance>` (e.g. `1km`) THE SYSTEM SHALL split the track by that distance and print per-lap distance, gain, and time.
- WHEN the user passes `--laps <duration>` (e.g. `10min`) THE SYSTEM SHALL split the track by that time interval.
- IF the lap argument cannot be parsed as a distance or duration THEN THE SYSTEM SHALL print an error and exit non-zero.

### US-005: SVG elevation profile
**As a** tinkerer **I want** an SVG elevation profile **So that** I can embed it in a page or README.

**Acceptance Criteria:**
- WHEN the user passes `--profile <out.svg>` THE SYSTEM SHALL write a standalone SVG charting elevation over distance.
- THE SYSTEM SHALL render the SVG with no external dependencies (self-contained markup, no remote fonts/scripts).
- IF the output path is not writable THEN THE SYSTEM SHALL print an error and exit non-zero.

### US-006: Machine-readable output
**As a** tinkerer **I want** JSON output **So that** I can script on top of vertcut.

**Acceptance Criteria:**
- WHEN the user passes `--json` THE SYSTEM SHALL emit all computed statistics as a single JSON object to stdout and suppress the human-readable table.
- THE SYSTEM SHALL emit valid, parseable JSON for any successfully parsed input.

## Functional Requirements

### FR-001: GPX parsing
**Priority:** P0 | **Persona:** all
THE SYSTEM SHALL parse GPX 1.1 `<trkpt>` points including `lat`, `lon`, `<ele>`, and `<time>`.
**Rationale:** Core input format.

### FR-002: Distance computation
**Priority:** P0 | **Persona:** all
THE SYSTEM SHALL compute great-circle distance between consecutive points (haversine) and sum to total distance.

### FR-003: Multiple inputs
**Priority:** P2 | **Persona:** tinkerer
WHEN multiple GPX files are passed THE SYSTEM SHALL process each and print results per file.

### FR-004: Read from stdin
**Priority:** P2 | **Persona:** tinkerer
WHEN input path is `-` THE SYSTEM SHALL read GPX from stdin.

## Non-Functional Requirements
- **Performance:** Parse and summarize a 50,000-point GPX file in under 200 ms on a modern laptop.
- **Distribution:** Ship as a single statically-linked binary; installable via Homebrew and GitHub release binaries.
- **Footprint:** No runtime dependencies; no network access at any time.
- **Portability:** Build for macOS (arm64/x86_64) and Linux (x86_64).
- **Correctness:** Elevation gain for a known fixture track SHALL be within 1% of a hand-verified reference.

## Out of Scope (v1)
- FIT and TCX formats.
- Map rendering / lat-lon plotting (elevation profile only).
- Cloud upload, accounts, or any network feature.
