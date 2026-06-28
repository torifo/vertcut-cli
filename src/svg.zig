//! Self-contained SVG elevation-over-distance profile.
//!
//! Renders a polyline of elevation vs. cumulative distance with simple axes
//! and min/max/distance labels. No external fonts, scripts, or images.

const std = @import("std");
const geo = @import("geo.zig");
const types = @import("types.zig");
const TrackPoint = types.TrackPoint;
const Writer = std.Io.Writer;

const width: f64 = 880.0;
const height: f64 = 320.0;
const margin_left: f64 = 56.0;
const margin_right: f64 = 24.0;
const margin_top: f64 = 44.0;
const margin_bottom: f64 = 36.0;

// Palette — a quiet editorial look that embeds cleanly on light or dark pages
// (the chart carries its own white card). No remote fonts or assets.
const accent = "#0d9488";
const ink = "#334155";
const muted = "#94a3b8";
const grid = "#eceff1";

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

    const base_y = margin_top + plot_h;

    // Horizontal gridlines + elevation labels at max / mid / min.
    {
        const levels = [_]f64{ ele_max, (ele_max + ele_min) / 2.0, ele_min };
        for (levels) |lv| {
            const y = base_y - ((lv - ele_min) / span) * plot_h;
            try w.print(
                \\  <line x1="{d:.1}" y1="{d:.1}" x2="{d:.1}" y2="{d:.1}" stroke="{s}" stroke-width="1"/>
                \\  <text x="{d:.1}" y="{d:.1}" font-size="11" text-anchor="end" fill="{s}">{d:.0} m</text>
                \\
            , .{ margin_left, y, margin_left + plot_w, y, grid, margin_left - 8.0, y + 3.5, muted, lv });
        }
    }

    // Filled area under the elevation curve.
    try w.writeAll("  <polygon fill=\"url(#vc-area)\" stroke=\"none\" points=\"");
    {
        var cum: f64 = 0.0;
        var prev: ?TrackPoint = null;
        var first = true;
        var last_x: f64 = margin_left;
        for (points) |p| {
            if (prev) |pv| cum += geo.haversine(pv.lat, pv.lon, p.lat, p.lon);
            prev = p;
            const e = p.ele orelse continue;
            const x = margin_left + (cum / total_dist) * plot_w;
            const y = base_y - ((e - ele_min) / span) * plot_h;
            if (first) {
                try w.print("{d:.2},{d:.2} {d:.2},{d:.2}", .{ x, base_y, x, y });
                first = false;
            } else {
                try w.print(" {d:.2},{d:.2}", .{ x, y });
            }
            last_x = x;
        }
        try w.print(" {d:.2},{d:.2}", .{ last_x, base_y });
    }
    try w.writeAll("\"/>\n");

    // Elevation curve (kept as a <polyline>), tracking the peak as we go.
    try w.print("  <polyline fill=\"none\" stroke=\"{s}\" stroke-width=\"2.5\" stroke-linejoin=\"round\" stroke-linecap=\"round\" points=\"", .{accent});
    var peak_e: f64 = -std.math.floatMax(f64);
    var peak_x: f64 = margin_left;
    var peak_y: f64 = base_y;
    {
        var cum: f64 = 0.0;
        var prev: ?TrackPoint = null;
        var first = true;
        for (points) |p| {
            if (prev) |pv| cum += geo.haversine(pv.lat, pv.lon, p.lat, p.lon);
            prev = p;
            const e = p.ele orelse continue;
            const x = margin_left + (cum / total_dist) * plot_w;
            const y = base_y - ((e - ele_min) / span) * plot_h;
            if (!first) try w.writeByte(' ');
            first = false;
            try w.print("{d:.2},{d:.2}", .{ x, y });
            if (e > peak_e) {
                peak_e = e;
                peak_x = x;
                peak_y = y;
            }
        }
    }
    try w.writeAll("\"/>\n");

    // Peak marker + label.
    try w.print(
        \\  <circle cx="{d:.2}" cy="{d:.2}" r="3.5" fill="{s}"/>
        \\  <text x="{d:.2}" y="{d:.2}" font-size="11" text-anchor="middle" fill="{s}">{d:.0} m</text>
        \\
    , .{ peak_x, peak_y, accent, peak_x, peak_y - 9.0, ink, peak_e });

    // Caption: title (left), elevation range (right), distance axis (bottom).
    try w.print(
        \\  <text x="{d:.1}" y="26.0" font-size="13" font-weight="600" fill="{s}">Elevation profile</text>
        \\  <text x="{d:.1}" y="26.0" font-size="12" text-anchor="end" fill="{s}">{d:.0}–{d:.0} m</text>
        \\  <text x="{d:.1}" y="{d:.1}" font-size="11" fill="{s}">0</text>
        \\  <text x="{d:.1}" y="{d:.1}" font-size="11" text-anchor="end" fill="{s}">{d:.2} km</text>
        \\
    , .{
        margin_left,                   ink,
        width - margin_right,          muted, ele_min, ele_max,
        margin_left,                   height - 12.0, muted,
        margin_left + plot_w,          height - 12.0, muted, total_dist / 1000.0,
    });

    try writeFooter(w);
}

fn writeHeader(w: *Writer) !void {
    try w.print(
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<svg xmlns="http://www.w3.org/2000/svg" width="{d:.0}" height="{d:.0}" viewBox="0 0 {d:.0} {d:.0}" font-family="-apple-system, Segoe UI, Roboto, Helvetica, Arial, sans-serif">
        \\  <defs>
        \\    <linearGradient id="vc-area" x1="0" y1="0" x2="0" y2="1">
        \\      <stop offset="0%" stop-color="{s}" stop-opacity="0.28"/>
        \\      <stop offset="100%" stop-color="{s}" stop-opacity="0.02"/>
        \\    </linearGradient>
        \\  </defs>
        \\  <rect x="0.5" y="0.5" width="{d:.1}" height="{d:.1}" rx="12" fill="#ffffff" stroke="#e2e8f0"/>
        \\
    , .{ width, height, width, height, accent, accent, width - 1.0, height - 1.0 });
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
