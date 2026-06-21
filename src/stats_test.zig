//! Correctness gate (NFR): elevation gain for a hand-verified reference track
//! must be within 1% of the known value.
//!
//! `testdata/reference.gpx` is a deterministic staircase: it climbs from 100 m
//! to 200 m in ten 10 m steps (total gain = 100 m), then descends back to
//! 100 m in ten 10 m steps (total loss = 100 m). Every step (10 m) exceeds the
//! default 3 m smoothing threshold, so the full gain/loss is committed.

const std = @import("std");
const gpx = @import("gpx.zig");
const stats = @import("stats.zig");
const geo = @import("geo.zig");
const types = @import("types.zig");

const testing = std.testing;

test "correctness gate: reference gain within 1%" {
    const xml = @embedFile("reference.gpx");
    const pts = try gpx.parse(testing.allocator, xml);
    defer testing.allocator.free(pts);

    const reference_gain_m: f64 = 100.0;
    const reference_loss_m: f64 = 100.0;

    const ge = stats.elevationGainLoss(pts, 3.0);

    const gain_err = @abs(ge.gain - reference_gain_m) / reference_gain_m;
    const loss_err = @abs(ge.loss - reference_loss_m) / reference_loss_m;

    try testing.expect(gain_err <= 0.01);
    try testing.expect(loss_err <= 0.01);
}

test "correctness gate: full summary on reference track" {
    const xml = @embedFile("reference.gpx");
    const pts = try gpx.parse(testing.allocator, xml);
    defer testing.allocator.free(pts);

    const s = try stats.summarize(testing.allocator, pts, .{});
    defer testing.allocator.free(s.laps);

    try testing.expectEqual(@as(usize, 21), s.point_count);
    try testing.expectApproxEqAbs(@as(f64, 100.0), s.ele_min.?, 1e-6);
    try testing.expectApproxEqAbs(@as(f64, 200.0), s.ele_max.?, 1e-6);
    // The reference climbs and descends symmetrically over equal-length
    // segments, so net rise is ~0 and average grade is ~0.
    try testing.expectApproxEqAbs(@as(f64, 0.0), s.grade_avg, 0.01);
    // Elapsed: 20 steps * 30 s = 600 s.
    try testing.expectEqual(@as(?i64, 600), s.elapsed_s);
}
