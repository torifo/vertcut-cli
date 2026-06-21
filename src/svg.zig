//! Self-contained SVG elevation-over-distance profile.
//!
//! Renders a polyline of elevation vs. cumulative distance with simple axes
//! and min/max/distance labels. No external fonts, scripts, or images.

const std = @import("std");
const geo = @import("geo.zig");
const types = @import("types.zig");
const TrackPoint = types.TrackPoint;
const Writer = std.Io.Writer;

const width: f64 = 800.0;
const height: f64 = 300.0;
const margin_left: f64 = 50.0;
const margin_right: f64 = 20.0;
const margin_top: f64 = 20.0;
const margin_bottom: f64 = 30.0;

/// Render the elevation profile for `points` to `w`. Points without elevation
/// are skipped; if fewer than two have elevation, a placeholder chart is drawn.
pub fn render(w: *Writer, points: []const TrackPoint) !void {
    const plot_w = width - margin_left - margin_right;
    const plot_h = height - margin_top - margin_bottom;

    // Collect (cumulative distance, elevation) pairs.
    var total_dist: f64 = 0.0;
    var ele_min: f64 = std.math.floatMax(f64);
    var ele_max: f64 = -std.math.floatMax(f64);
    var count: usize = 0;
    {
        var prev: ?TrackPoint = null;
        for (points) |p| {
            if (prev) |pv| total_dist += geo.haversine(pv.lat, pv.lon, p.lat, p.lon);
            prev = p;
            if (p.ele) |e| {
                if (e < ele_min) ele_min = e;
                if (e > ele_max) ele_max = e;
                count += 1;
            }
        }
    }

    try writeHeader(w);

    if (count < 2 or total_dist <= 0.0) {
        try w.print(
            \\  <text x="{d}" y="{d}" font-family="sans-serif" font-size="14" text-anchor="middle" fill="#666">no elevation data</text>
            \\
        , .{ width / 2.0, height / 2.0 });
        try writeFooter(w);
        return;
    }

    // Pad the elevation range so a flat track still renders sensibly.
    var span = ele_max - ele_min;
    if (span <= 0.0) span = 1.0;

    // Axes.
    try w.print(
        \\  <line x1="{d:.1}" y1="{d:.1}" x2="{d:.1}" y2="{d:.1}" stroke="#999" stroke-width="1"/>
        \\  <line x1="{d:.1}" y1="{d:.1}" x2="{d:.1}" y2="{d:.1}" stroke="#999" stroke-width="1"/>
        \\
    , .{
        margin_left,                margin_top, margin_left, margin_top + plot_h,
        margin_left, margin_top + plot_h, margin_left + plot_w, margin_top + plot_h,
    });

    // Polyline points.
    try w.writeAll("  <polyline fill=\"none\" stroke=\"#2c7fb8\" stroke-width=\"1.5\" points=\"");
    var cum: f64 = 0.0;
    var prev: ?TrackPoint = null;
    var first = true;
    for (points) |p| {
        if (prev) |pv| cum += geo.haversine(pv.lat, pv.lon, p.lat, p.lon);
        prev = p;
        const e = p.ele orelse continue;
        const x = margin_left + (cum / total_dist) * plot_w;
        const y = margin_top + plot_h - ((e - ele_min) / span) * plot_h;
        if (!first) try w.writeByte(' ');
        first = false;
        try w.print("{d:.2},{d:.2}", .{ x, y });
    }
    try w.writeAll("\"/>\n");

    // Labels: elevation min/max on the left, distance on the right.
    try w.print(
        \\  <text x="{d:.1}" y="{d:.1}" font-family="sans-serif" font-size="11" text-anchor="end" fill="#333">{d:.0} m</text>
        \\  <text x="{d:.1}" y="{d:.1}" font-family="sans-serif" font-size="11" text-anchor="end" fill="#333">{d:.0} m</text>
        \\  <text x="{d:.1}" y="{d:.1}" font-family="sans-serif" font-size="11" text-anchor="middle" fill="#333">{d:.2} km</text>
        \\
    , .{
        margin_left - 5.0, margin_top + 10.0,            ele_max,
        margin_left - 5.0, margin_top + plot_h,          ele_min,
        margin_left + plot_w / 2.0, height - 8.0, total_dist / 1000.0,
    });

    try writeFooter(w);
}

fn writeHeader(w: *Writer) !void {
    try w.print(
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<svg xmlns="http://www.w3.org/2000/svg" width="{d:.0}" height="{d:.0}" viewBox="0 0 {d:.0} {d:.0}">
        \\  <rect width="{d:.0}" height="{d:.0}" fill="#ffffff"/>
        \\
    , .{ width, height, width, height, width, height });
}

fn writeFooter(w: *Writer) !void {
    try w.writeAll("</svg>\n");
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
const testing = std.testing;
const gpx = @import("gpx.zig");

fn renderToOwned(points: []const TrackPoint) ![]u8 {
    var aw: Writer.Allocating = .init(testing.allocator);
    defer aw.deinit();
    try render(&aw.writer, points);
    return testing.allocator.dupe(u8, aw.written());
}

test "svg: self-contained, well-formed, no remote refs" {
    const xml = @embedFile("sample.gpx");
    const pts = try gpx.parse(testing.allocator, xml);
    defer testing.allocator.free(pts);
    const out = try renderToOwned(pts);
    defer testing.allocator.free(out);

    try testing.expect(std.mem.startsWith(u8, out, "<?xml"));
    try testing.expect(std.mem.indexOf(u8, out, "<svg") != null);
    try testing.expect(std.mem.endsWith(u8, out, "</svg>\n"));
    try testing.expect(std.mem.indexOf(u8, out, "<polyline") != null);
    // No external dependencies: the only URL permitted is the SVG namespace.
    try testing.expect(std.mem.indexOf(u8, out, "<script") == null);
    try testing.expect(std.mem.indexOf(u8, out, "<image") == null);
    try testing.expect(std.mem.indexOf(u8, out, "xlink:href") == null);
    try testing.expect(std.mem.indexOf(u8, out, "@import") == null);
    try testing.expect(std.mem.indexOf(u8, out, "url(http") == null);
}

test "svg: no-elevation track renders placeholder" {
    const pts = [_]TrackPoint{
        .{ .lat = 0, .lon = 0 },
        .{ .lat = 0, .lon = 0.001 },
    };
    const out = try renderToOwned(&pts);
    defer testing.allocator.free(out);
    try testing.expect(std.mem.indexOf(u8, out, "no elevation data") != null);
}
