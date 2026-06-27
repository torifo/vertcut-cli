//! Statistics over a parsed track: distance, elevation gain/loss (with
//! jitter-rejecting hysteresis), min/max elevation, elapsed time, grade
//! distribution, and lap splitting.

const std = @import("std");
const geo = @import("geo.zig");
const types = @import("types.zig");
const TrackPoint = types.TrackPoint;
const Summary = types.Summary;
const Lap = types.Lap;
const Config = types.Config;
const LapSpec = types.LapSpec;
const VertcutError = types.VertcutError;

/// Minimum horizontal run (meters) for a segment to contribute to `grade_max`.
/// Guards against divide-by-tiny grade spikes on near-stationary points.
const min_grade_run_m: f64 = 5.0;

/// Compute the full `Summary` for a track. `laps` is allocated with `gpa`.
pub fn summarize(gpa: std.mem.Allocator, points: []const TrackPoint, cfg: Config) !Summary {
    if (points.len == 0) return VertcutError.NoTrackPoints;

    const distance_m = geo.totalDistance(points);
    const ge = elevationGainLoss(points, cfg.threshold_m);
    const mm = elevationMinMax(points);
    const elapsed = elapsedSeconds(points);
    const gr = gradeStats(points, cfg.steep_pct);
    const laps = try splitLaps(gpa, points, cfg);

    return .{
        .point_count = points.len,
        .distance_m = distance_m,
        .gain_m = ge.gain,
        .loss_m = ge.loss,
        .ele_min = mm.min,
        .ele_max = mm.max,
        .elapsed_s = elapsed,
        .grade_avg = gr.avg,
        .grade_max = gr.max,
        .steep_pct = gr.steep_pct,
        .laps = laps,
    };
}

const GainLoss = struct { gain: f64, loss: f64 };

/// Elevation gain/loss using running-reference hysteresis: only commit a delta
/// to gain (or loss) once |ele - reference| crosses `threshold_m`, then advance
/// the reference to the current elevation. This rejects GPS elevation jitter.
pub fn elevationGainLoss(points: []const TrackPoint, threshold_m: f64) GainLoss {
    var gain: f64 = 0.0;
    var loss: f64 = 0.0;

    // Establish the first known elevation as the initial reference.
    var ref: ?f64 = null;
    for (points) |p| {
        const e = p.ele orelse continue;
        if (ref == null) {
            ref = e;
            continue;
        }
        const delta = e - ref.?;
        if (delta >= threshold_m) {
            gain += delta;
            ref = e;
        } else if (delta <= -threshold_m) {
            loss += -delta;
            ref = e;
        }
        // else: within the deadband; reference unchanged.
    }
    return .{ .gain = gain, .loss = loss };
}

const MinMax = struct { min: ?f64, max: ?f64 };

pub fn elevationMinMax(points: []const TrackPoint) MinMax {
    var min: ?f64 = null;
    var max: ?f64 = null;
    for (points) |p| {
        const e = p.ele orelse continue;
        if (min == null or e < min.?) min = e;
        if (max == null or e > max.?) max = e;
    }
    return .{ .min = min, .max = max };
}

/// Elapsed seconds from first timestamped point to last. Null if fewer than two
/// points carry timestamps.
pub fn elapsedSeconds(points: []const TrackPoint) ?i64 {
    var first: ?i64 = null;
    var last: ?i64 = null;
    for (points) |p| {
        const t = p.time orelse continue;
        if (first == null) first = t;
        last = t;
    }
    if (first == null or last == null) return null;
    if (first.? == last.?) return 0;
    return last.? - first.?;
}

const GradeStats = struct { avg: f64, max: f64, steep_pct: f64 };

/// Per-segment grade = rise/run*100. `avg` is total rise over total run (signed
/// rise summed, then divided by run). `max` is the steepest *climb* — the
/// largest signed per-segment grade with run >= `min_grade_run_m` (so a steep
/// descent never masquerades as the "maximum grade"); it is 0 for a track with
/// no qualifying ascent. `steep_pct` is the fraction of horizontal distance
/// spent on segments at or above `steep_threshold` percent (by magnitude).
pub fn gradeStats(points: []const TrackPoint, steep_threshold: f64) GradeStats {
    if (points.len < 2) return .{ .avg = 0, .max = 0, .steep_pct = 0 };

    var total_run: f64 = 0.0;
    var total_rise: f64 = 0.0;
    var max_grade: f64 = 0.0;
    var steep_run: f64 = 0.0;

    var prev = points[0];
    for (points[1..]) |p| {
        const run = geo.haversine(prev.lat, prev.lon, p.lat, p.lon);
        defer prev = p;
        if (run <= 0.0) continue;

        total_run += run;

        if (prev.ele != null and p.ele != null) {
            const rise = p.ele.? - prev.ele.?;
            total_rise += rise;
            const grade = rise / run * 100.0;
            if (run >= min_grade_run_m and grade > max_grade) {
                max_grade = grade;
            }
            if (@abs(grade) >= steep_threshold) {
                steep_run += run;
            }
        }
    }

    const avg = if (total_run > 0.0) total_rise / total_run * 100.0 else 0.0;
    const steep_pct = if (total_run > 0.0) steep_run / total_run * 100.0 else 0.0;
    return .{ .avg = avg, .max = max_grade, .steep_pct = steep_pct };
}

/// Split the track into laps per `cfg.lap_by`. With no lap spec, returns a
/// single lap covering the whole track. A trailing partial lap is included.
pub fn splitLaps(gpa: std.mem.Allocator, points: []const TrackPoint, cfg: Config) ![]const Lap {
    var laps: std.ArrayList(Lap) = .empty;
    errdefer laps.deinit(gpa);

    if (points.len < 2) {
        // Degenerate: one lap, zero distance.
        try laps.append(gpa, .{ .index = 0, .distance_m = 0, .gain_m = 0, .duration_s = null });
        return laps.toOwnedSlice(gpa);
    }

    const spec = cfg.lap_by orelse {
        // Whole-track single lap.
        const ge = elevationGainLoss(points, cfg.threshold_m);
        try laps.append(gpa, .{
            .index = 0,
            .distance_m = geo.totalDistance(points),
            .gain_m = ge.gain,
            .duration_s = elapsedSeconds(points),
        });
        return laps.toOwnedSlice(gpa);
    };

    var lap_index: usize = 0;
    var lap_start: usize = 0; // index of first point in current lap
    var lap_dist: f64 = 0.0;
    var lap_start_time: ?i64 = points[0].time;

    var prev = points[0];
    var idx: usize = 1;
    while (idx < points.len) : (idx += 1) {
        const p = points[idx];
        const seg = geo.haversine(prev.lat, prev.lon, p.lat, p.lon);
        lap_dist += seg;
        prev = p;

        const crossed = switch (spec) {
            .distance_m => |target| lap_dist >= target,
            .duration_s => |target| blk: {
                if (lap_start_time) |st| {
                    if (p.time) |t| break :blk (t - st) >= target;
                }
                break :blk false;
            },
        };

        if (crossed) {
            const slice = points[lap_start .. idx + 1];
            const ge = elevationGainLoss(slice, cfg.threshold_m);
            try laps.append(gpa, .{
                .index = lap_index,
                .distance_m = lap_dist,
                .gain_m = ge.gain,
                .duration_s = lapDuration(lap_start_time, p.time),
            });
            lap_index += 1;
            lap_start = idx;
            lap_dist = 0.0;
            lap_start_time = p.time;
        }
    }

    // Trailing partial lap (if any points remain after the last boundary).
    if (lap_start < points.len - 1) {
        const slice = points[lap_start..points.len];
        const ge = elevationGainLoss(slice, cfg.threshold_m);
        try laps.append(gpa, .{
            .index = lap_index,
            .distance_m = lap_dist,
            .gain_m = ge.gain,
            .duration_s = lapDuration(lap_start_time, points[points.len - 1].time),
        });
    }

    return laps.toOwnedSlice(gpa);
}

fn lapDuration(start: ?i64, end: ?i64) ?i64 {
    if (start) |s| {
        if (end) |e| return e - s;
    }
    return null;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
const testing = std.testing;
const gpx = @import("gpx.zig");

test "elevation gain/loss: jitter fixture is ~0 gain at default threshold" {
    const xml = @embedFile("jitter.gpx");
    const pts = try gpx.parse(testing.allocator, xml);
    defer testing.allocator.free(pts);
    const ge = elevationGainLoss(pts, 3.0);
    // All noise is within +-2m, below the 3m threshold -> no committed gain/loss.
    try testing.expectApproxEqAbs(@as(f64, 0.0), ge.gain, 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 0.0), ge.loss, 1e-9);
}

test "elevation gain/loss: jitter with low threshold does accumulate" {
    const xml = @embedFile("jitter.gpx");
    const pts = try gpx.parse(testing.allocator, xml);
    defer testing.allocator.free(pts);
    const ge = elevationGainLoss(pts, 0.5);
    try testing.expect(ge.gain > 0.0);
}

test "elevation gain/loss: clean staircase" {
    const pts = [_]TrackPoint{
        .{ .lat = 0, .lon = 0, .ele = 100 },
        .{ .lat = 0, .lon = 0, .ele = 110 },
        .{ .lat = 0, .lon = 0, .ele = 120 },
        .{ .lat = 0, .lon = 0, .ele = 100 },
    };
    const ge = elevationGainLoss(&pts, 3.0);
    try testing.expectApproxEqAbs(@as(f64, 20.0), ge.gain, 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 20.0), ge.loss, 1e-9);
}

test "distance matches geo sum" {
    const xml = @embedFile("sample.gpx");
    const pts = try gpx.parse(testing.allocator, xml);
    defer testing.allocator.free(pts);
    const cfg: Config = .{};
    const s = try summarize(testing.allocator, pts, cfg);
    defer testing.allocator.free(s.laps);
    try testing.expectApproxEqAbs(geo.totalDistance(pts), s.distance_m, 1e-6);
}

test "grade math: known slope" {
    // 10m rise over a horizontal run; one degree of lon at equator ~111195m is
    // too large, so use closely spaced points. Place two points ~100m apart.
    const pts = [_]TrackPoint{
        .{ .lat = 0, .lon = 0, .ele = 0 },
        .{ .lat = 0, .lon = 0.0008983, .ele = 10 }, // ~100m east at equator
    };
    const run = geo.haversine(pts[0].lat, pts[0].lon, pts[1].lat, pts[1].lon);
    const expected = 10.0 / run * 100.0;
    const gr = gradeStats(&pts, 10.0);
    try testing.expectApproxEqAbs(expected, gr.avg, 1e-6);
    try testing.expectApproxEqAbs(expected, gr.max, 1e-6);
}

test "grade max is the steepest climb, never a steeper descent" {
    // A gentle climb (+10m) followed by a steeper descent (-20m). The maximum
    // grade must reflect the climb (positive), not the steeper drop.
    const pts = [_]TrackPoint{
        .{ .lat = 0, .lon = 0, .ele = 0 },
        .{ .lat = 0, .lon = 0.0008983, .ele = 10 }, // ~+10% climb
        .{ .lat = 0, .lon = 0.0017966, .ele = -10 }, // ~-20% descent (steeper)
    };
    const run = geo.haversine(pts[0].lat, pts[0].lon, pts[1].lat, pts[1].lon);
    const expected_climb = 10.0 / run * 100.0;
    const gr = gradeStats(&pts, 10.0);
    try testing.expect(gr.max > 0); // never negative while a climb exists
    try testing.expectApproxEqAbs(expected_climb, gr.max, 1e-6);
}

test "grade max is 0 for an all-downhill track" {
    const pts = [_]TrackPoint{
        .{ .lat = 0, .lon = 0, .ele = 100 },
        .{ .lat = 0, .lon = 0.0008983, .ele = 50 },
    };
    const gr = gradeStats(&pts, 10.0);
    try testing.expectEqual(@as(f64, 0.0), gr.max);
}

test "steep_pct: half of distance is steep" {
    // Two equal-length segments: one steep (~20%), one flat (0%).
    const pts = [_]TrackPoint{
        .{ .lat = 0, .lon = 0, .ele = 0 },
        .{ .lat = 0, .lon = 0.0008983, .ele = 20 }, // steep
        .{ .lat = 0, .lon = 0.0017966, .ele = 20 }, // flat
    };
    const gr = gradeStats(&pts, 10.0);
    try testing.expectApproxEqAbs(@as(f64, 50.0), gr.steep_pct, 0.5);
}

test "lap splitting by distance: boundaries and count" {
    // 4 points each ~100m apart along the equator -> total ~300m.
    const pts = [_]TrackPoint{
        .{ .lat = 0, .lon = 0.0000000, .ele = 0, .time = 0 },
        .{ .lat = 0, .lon = 0.0008983, .ele = 0, .time = 60 },
        .{ .lat = 0, .lon = 0.0017966, .ele = 0, .time = 120 },
        .{ .lat = 0, .lon = 0.0026949, .ele = 0, .time = 180 },
    };
    var cfg: Config = .{};
    // Each segment is ~99.9m; a 90m target means each segment crosses a boundary.
    cfg.lap_by = .{ .distance_m = 90.0 };
    const laps = try splitLaps(testing.allocator, &pts, cfg);
    defer testing.allocator.free(laps);
    // Three segments, each crossing the 90m boundary -> 3 laps.
    try testing.expectEqual(@as(usize, 3), laps.len);
    try testing.expectApproxEqAbs(@as(f64, 99.9), laps[0].distance_m, 1.0);
    try testing.expectEqual(@as(usize, 0), laps[0].index);
    try testing.expectEqual(@as(usize, 2), laps[2].index);
}

test "lap splitting by duration" {
    const pts = [_]TrackPoint{
        .{ .lat = 0, .lon = 0.0000000, .ele = 0, .time = 0 },
        .{ .lat = 0, .lon = 0.0008983, .ele = 0, .time = 300 },
        .{ .lat = 0, .lon = 0.0017966, .ele = 0, .time = 600 },
        .{ .lat = 0, .lon = 0.0026949, .ele = 0, .time = 900 },
    };
    var cfg: Config = .{};
    cfg.lap_by = .{ .duration_s = 600 }; // 10 minutes
    const laps = try splitLaps(testing.allocator, &pts, cfg);
    defer testing.allocator.free(laps);
    // 900s of data split at 600s -> one full 600s lap + a 300s partial lap.
    try testing.expectEqual(@as(usize, 2), laps.len);
    try testing.expectEqual(@as(?i64, 600), laps[0].duration_s);
}

test "no lap spec yields single whole-track lap" {
    const xml = @embedFile("reference.gpx");
    const pts = try gpx.parse(testing.allocator, xml);
    defer testing.allocator.free(pts);
    const cfg: Config = .{};
    const laps = try splitLaps(testing.allocator, pts, cfg);
    defer testing.allocator.free(laps);
    try testing.expectEqual(@as(usize, 1), laps.len);
    try testing.expectApproxEqAbs(geo.totalDistance(pts), laps[0].distance_m, 1e-6);
}

test "empty track is NoTrackPoints" {
    const pts = [_]TrackPoint{};
    try testing.expectError(VertcutError.NoTrackPoints, summarize(testing.allocator, &pts, .{}));
}
