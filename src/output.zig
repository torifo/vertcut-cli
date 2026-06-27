//! Human-readable table and JSON serialization of a `Summary`.

const std = @import("std");
const types = @import("types.zig");
const Summary = types.Summary;
const Writer = std.Io.Writer;

const rule = "────────────────────────────────────────────";

/// Write a human-readable summary table. `label` is the input name (file path
/// or "<stdin>"); when there are multiple inputs the caller passes a non-null
/// label so each block is identifiable. `cfg` supplies the active thresholds so
/// the numbers are self-explaining (smoothing threshold, steep cutoff).
pub fn writeTable(w: *Writer, label: ?[]const u8, s: Summary, cfg: types.Config) !void {
    if (label) |l| {
        try w.print("vertcut · {s}\n", .{l});
    } else {
        try w.writeAll("vertcut\n");
    }
    try w.print("{s}\n", .{rule});

    try w.print("Points     {d} trackpoints\n", .{s.point_count});
    try w.print("Distance   {d:.2} km  ({d:.0} m)\n", .{ s.distance_m / 1000.0, s.distance_m });

    // Climb: gain up, loss down, and the net so the reader needn't subtract.
    const net = s.gain_m - s.loss_m;
    try w.print("Climb      ↑ {d:.0} m gain   ↓ {d:.0} m loss   (net ", .{ s.gain_m, s.loss_m });
    if (net >= 0) try w.writeByte('+');
    try w.print("{d:.0} m)\n", .{net});

    if (s.ele_min != null and s.ele_max != null) {
        const range = s.ele_max.? - s.ele_min.?;
        try w.print("Elevation  {d:.0}–{d:.0} m  (range {d:.0} m)\n", .{ s.ele_min.?, s.ele_max.?, range });
    } else {
        try w.writeAll("Elevation  n/a (no elevation data)\n");
    }

    if (s.elapsed_s) |secs| {
        try w.writeAll("Duration   ");
        try writeDurationInline(w, secs);
        if (secs > 0) {
            const kmh = s.distance_m / @as(f64, @floatFromInt(secs)) * 3.6;
            try w.print("   ·   avg {d:.1} km/h", .{kmh});
        }
        try w.writeByte('\n');
    } else {
        try w.writeAll("Duration   n/a (no timestamps)\n");
    }

    try w.print("Grade      avg {d:.1} %   ·   max ", .{s.grade_avg});
    if (s.grade_max >= 0) try w.writeByte('+');
    try w.print("{d:.1} %  (steepest climb)\n", .{s.grade_max});
    try w.print("Steep      {d:.1} % of distance steeper than {d:.0} %\n", .{ s.steep_pct, cfg.steep_pct });

    if (s.laps.len > 1) {
        try w.writeAll("Laps\n");
        for (s.laps) |lap| {
            try w.print("  #{d}: {d:.2} km, gain {d:.0} m", .{ lap.index + 1, lap.distance_m / 1000.0, lap.gain_m });
            if (lap.duration_s) |d| {
                try w.writeAll(", ");
                try writeDurationInline(w, d);
            }
            try w.writeByte('\n');
        }
    }

    try w.print("{s}\n", .{rule});
    try w.print("gain/loss smoothed with a {d:.0} m threshold\n", .{cfg.threshold_m});
}

fn writeDurationInline(w: *Writer, secs_in: i64) !void {
    const neg = secs_in < 0;
    const secs: u64 = @intCast(if (neg) -secs_in else secs_in);
    const h = secs / 3600;
    const m = (secs % 3600) / 60;
    const s = secs % 60;
    if (neg) try w.writeByte('-');
    try w.print("{d:0>2}:{d:0>2}:{d:0>2}", .{ h, m, s });
}

/// Write a single-line JSON object with all computed statistics.
pub fn writeJson(w: *Writer, label: ?[]const u8, s: Summary) !void {
    try w.writeByte('{');
    if (label) |l| {
        try w.writeAll("\"file\":");
        try writeJsonString(w, l);
        try w.writeByte(',');
    }
    try w.print("\"point_count\":{d},", .{s.point_count});
    try w.print("\"distance_m\":{d},", .{s.distance_m});
    try w.print("\"gain_m\":{d},", .{s.gain_m});
    try w.print("\"loss_m\":{d},", .{s.loss_m});
    try writeJsonNullableF64(w, "ele_min", s.ele_min);
    try w.writeByte(',');
    try writeJsonNullableF64(w, "ele_max", s.ele_max);
    try w.writeByte(',');
    try writeJsonNullableI64(w, "elapsed_s", s.elapsed_s);
    try w.writeByte(',');
    try w.print("\"grade_avg\":{d},", .{s.grade_avg});
    try w.print("\"grade_max\":{d},", .{s.grade_max});
    try w.print("\"steep_pct\":{d},", .{s.steep_pct});
    try w.writeAll("\"laps\":[");
    for (s.laps, 0..) |lap, i| {
        if (i > 0) try w.writeByte(',');
        try w.print("{{\"index\":{d},\"distance_m\":{d},\"gain_m\":{d},", .{ lap.index, lap.distance_m, lap.gain_m });
        try writeJsonNullableI64(w, "duration_s", lap.duration_s);
        try w.writeByte('}');
    }
    try w.writeAll("]}\n");
}

fn writeJsonNullableF64(w: *Writer, key: []const u8, v: ?f64) !void {
    if (v) |x| {
        try w.print("\"{s}\":{d}", .{ key, x });
    } else {
        try w.print("\"{s}\":null", .{key});
    }
}

fn writeJsonNullableI64(w: *Writer, key: []const u8, v: ?i64) !void {
    if (v) |x| {
        try w.print("\"{s}\":{d}", .{ key, x });
    } else {
        try w.print("\"{s}\":null", .{key});
    }
}

fn writeJsonString(w: *Writer, s: []const u8) !void {
    try w.writeByte('"');
    for (s) |c| {
        switch (c) {
            '"' => try w.writeAll("\\\""),
            '\\' => try w.writeAll("\\\\"),
            '\n' => try w.writeAll("\\n"),
            '\r' => try w.writeAll("\\r"),
            '\t' => try w.writeAll("\\t"),
            else => try w.writeByte(c),
        }
    }
    try w.writeByte('"');
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
const testing = std.testing;

fn renderToOwned(comptime f: anytype, label: ?[]const u8, s: Summary) ![]u8 {
    var aw: Writer.Allocating = .init(testing.allocator);
    defer aw.deinit();
    try f(&aw.writer, label, s);
    return testing.allocator.dupe(u8, aw.written());
}

const sample_summary: Summary = .{
    .point_count = 3,
    .distance_m = 1234.5,
    .gain_m = 100.0,
    .loss_m = 50.0,
    .ele_min = 10.0,
    .ele_max = 110.0,
    .elapsed_s = 3661,
    .grade_avg = 4.5,
    .grade_max = 12.0,
    .steep_pct = 25.0,
    .laps = &.{},
};

test "writeJson: valid parseable JSON" {
    const out = try renderToOwned(writeJson, "track.gpx", sample_summary);
    defer testing.allocator.free(out);
    // Must parse as JSON.
    const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, out, .{});
    defer parsed.deinit();
    const obj = parsed.value.object;
    try testing.expectEqual(@as(i64, 3), obj.get("point_count").?.integer);
    try testing.expectApproxEqAbs(@as(f64, 100.0), jsonNumber(obj.get("gain_m").?), 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 1234.5), jsonNumber(obj.get("distance_m").?), 1e-9);
    try testing.expectEqualStrings("track.gpx", obj.get("file").?.string);
    try testing.expectEqual(@as(i64, 3661), obj.get("elapsed_s").?.integer);
}

/// Read a JSON number value as f64, tolerating integer-vs-float representation.
fn jsonNumber(v: std.json.Value) f64 {
    return switch (v) {
        .integer => |i| @floatFromInt(i),
        .float => |f| f,
        .number_string => |s| std.fmt.parseFloat(f64, s) catch 0,
        else => unreachable,
    };
}

test "writeJson: null ele/elapsed serialize as null" {
    var s = sample_summary;
    s.ele_min = null;
    s.ele_max = null;
    s.elapsed_s = null;
    const out = try renderToOwned(writeJson, null, s);
    defer testing.allocator.free(out);
    const parsed = try std.json.parseFromSlice(std.json.Value, testing.allocator, out, .{});
    defer parsed.deinit();
    const obj = parsed.value.object;
    try testing.expectEqual(std.json.Value.null, obj.get("ele_min").?);
    try testing.expectEqual(std.json.Value.null, obj.get("elapsed_s").?);
}

test "writeTable: renders key fields" {
    var aw: Writer.Allocating = .init(testing.allocator);
    defer aw.deinit();
    try writeTable(&aw.writer, null, sample_summary, .{});
    const out = aw.written();
    try testing.expect(std.mem.indexOf(u8, out, "Distance") != null);
    try testing.expect(std.mem.indexOf(u8, out, "Climb") != null);
    try testing.expect(std.mem.indexOf(u8, out, "01:01:01") != null);
    try testing.expect(std.mem.indexOf(u8, out, "(net +50 m)") != null); // gain 100 - loss 50
    try testing.expect(std.mem.indexOf(u8, out, "steeper than 10 %") != null); // default steep cfg
    try testing.expect(std.mem.indexOf(u8, out, "3 m threshold") != null); // default smoothing cfg
}
