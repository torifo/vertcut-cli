//! Human-readable table and JSON serialization of a `Summary`.

const std = @import("std");
const types = @import("types.zig");
const Summary = types.Summary;
const Writer = std.Io.Writer;

/// Write a human-readable summary table. `label` is the input name (file path
/// or "<stdin>"); when there are multiple inputs the caller passes a non-null
/// label so each block is identifiable.
pub fn writeTable(w: *Writer, label: ?[]const u8, s: Summary) !void {
    if (label) |l| {
        try w.print("== {s} ==\n", .{l});
    }
    try w.print("points:    {d}\n", .{s.point_count});
    try w.print("distance:  {d:.2} km ({d:.0} m)\n", .{ s.distance_m / 1000.0, s.distance_m });
    try w.print("gain:      {d:.0} m\n", .{s.gain_m});
    try w.print("loss:      {d:.0} m\n", .{s.loss_m});

    if (s.ele_min != null and s.ele_max != null) {
        try w.print("elevation: {d:.0} m min / {d:.0} m max\n", .{ s.ele_min.?, s.ele_max.? });
    } else {
        try w.writeAll("elevation: n/a\n");
    }

    if (s.elapsed_s) |secs| {
        try writeDuration(w, "elapsed:   ", secs);
    } else {
        try w.writeAll("elapsed:   n/a\n");
    }

    try w.print("grade avg: {d:.1} %\n", .{s.grade_avg});
    try w.print("grade max: {d:.1} %\n", .{s.grade_max});
    try w.print("steep:     {d:.1} % of distance\n", .{s.steep_pct});

    if (s.laps.len > 1) {
        try w.writeAll("laps:\n");
        for (s.laps) |lap| {
            try w.print("  #{d}: {d:.2} km, gain {d:.0} m", .{ lap.index + 1, lap.distance_m / 1000.0, lap.gain_m });
            if (lap.duration_s) |d| {
                try w.writeAll(", ");
                try writeDurationInline(w, d);
            }
            try w.writeByte('\n');
        }
    }
}

fn writeDuration(w: *Writer, prefix: []const u8, secs: i64) !void {
    try w.writeAll(prefix);
    try writeDurationInline(w, secs);
    try w.writeByte('\n');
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
    const out = try renderToOwned(writeTable, null, sample_summary);
    defer testing.allocator.free(out);
    try testing.expect(std.mem.indexOf(u8, out, "distance:") != null);
    try testing.expect(std.mem.indexOf(u8, out, "gain:") != null);
    try testing.expect(std.mem.indexOf(u8, out, "01:01:01") != null);
}
