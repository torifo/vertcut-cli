//! Tolerant GPX pull-parser.
//!
//! Scans the document for `<trkpt lat=".." lon="..">…<ele>..</ele>
//! <time>..</time></trkpt>` and yields `TrackPoint`s. It does not validate the
//! full GPX schema; unknown elements and attributes are ignored. Missing
//! `<ele>` / `<time>` yield `null` on the point.

const std = @import("std");
const types = @import("types.zig");
const TrackPoint = types.TrackPoint;
const VertcutError = types.VertcutError;

/// Parse all `<trkpt>` points from `xml`. Points are allocated with `gpa`
/// (typically an arena). Returns `ParseError` if the document contains no
/// recognizable `<gpx`/`<trkpt` structure at all.
pub fn parse(gpa: std.mem.Allocator, xml: []const u8) ![]TrackPoint {
    var points: std.ArrayList(TrackPoint) = .empty;
    errdefer points.deinit(gpa);

    // Sanity: a document that has neither <trkpt nor <gpx is not GPX.
    if (std.mem.indexOf(u8, xml, "<trkpt") == null and
        std.mem.indexOf(u8, xml, "<gpx") == null)
    {
        return VertcutError.ParseError;
    }

    var i: usize = 0;
    while (std.mem.indexOfPos(u8, xml, i, "<trkpt")) |start| {
        // Find the end of the opening tag '>'.
        const tag_open_end = std.mem.indexOfScalarPos(u8, xml, start, '>') orelse {
            return VertcutError.ParseError;
        };
        const open_tag = xml[start .. tag_open_end + 1];

        const lat = parseAttr(open_tag, "lat") orelse {
            // A <trkpt without lat/lon is malformed; skip past it tolerantly.
            i = tag_open_end + 1;
            continue;
        };
        const lon = parseAttr(open_tag, "lon") orelse {
            i = tag_open_end + 1;
            continue;
        };

        var pt: TrackPoint = .{ .lat = lat, .lon = lon };

        // Self-closing <trkpt ... /> has no inner content.
        const self_closing = tag_open_end > 0 and xml[tag_open_end - 1] == '/';
        if (!self_closing) {
            // Inner content runs until the matching </trkpt>.
            const close = std.mem.indexOfPos(u8, xml, tag_open_end + 1, "</trkpt>");
            const inner_end = close orelse xml.len;
            const inner = xml[tag_open_end + 1 .. inner_end];

            if (parseElementFloat(inner, "ele")) |e| pt.ele = e;
            if (parseElementText(inner, "time")) |t| {
                if (parseIso8601(t)) |secs| pt.time = secs;
            }
            i = if (close) |c| c + "</trkpt>".len else xml.len;
        } else {
            i = tag_open_end + 1;
        }

        try points.append(gpa, pt);
    }

    return points.toOwnedSlice(gpa);
}

/// Extract a quoted attribute value (`name="..."` or `name='...'`) and parse it
/// as f64. Tolerant of surrounding whitespace.
fn parseAttr(tag: []const u8, name: []const u8) ?f64 {
    var search: usize = 0;
    while (std.mem.indexOfPos(u8, tag, search, name)) |pos| {
        // Ensure this is an attribute boundary (preceded by space, '<', or tag start).
        if (pos > 0) {
            const prev = tag[pos - 1];
            if (prev != ' ' and prev != '\t' and prev != '\n' and prev != '<') {
                search = pos + name.len;
                continue;
            }
        }
        var j = pos + name.len;
        // Skip whitespace before '='.
        while (j < tag.len and (tag[j] == ' ' or tag[j] == '\t')) : (j += 1) {}
        if (j >= tag.len or tag[j] != '=') {
            search = pos + name.len;
            continue;
        }
        j += 1;
        while (j < tag.len and (tag[j] == ' ' or tag[j] == '\t')) : (j += 1) {}
        if (j >= tag.len) return null;
        const quote = tag[j];
        if (quote != '"' and quote != '\'') return null;
        j += 1;
        const value_start = j;
        const value_end = std.mem.indexOfScalarPos(u8, tag, j, quote) orelse return null;
        const value = std.mem.trim(u8, tag[value_start..value_end], " \t");
        return std.fmt.parseFloat(f64, value) catch null;
    }
    return null;
}

/// Find the text content of the first `<name>...</name>` element within `inner`.
fn parseElementText(inner: []const u8, name: []const u8) ?[]const u8 {
    var open_buf: [32]u8 = undefined;
    var close_buf: [34]u8 = undefined;
    const open = std.fmt.bufPrint(&open_buf, "<{s}", .{name}) catch return null;
    const close = std.fmt.bufPrint(&close_buf, "</{s}>", .{name}) catch return null;

    const open_pos = std.mem.indexOf(u8, inner, open) orelse return null;
    // Find end of opening tag (handles attributes, e.g. <ele units="m">).
    const gt = std.mem.indexOfScalarPos(u8, inner, open_pos, '>') orelse return null;
    if (gt > 0 and inner[gt - 1] == '/') return null; // self-closing, no text
    const text_start = gt + 1;
    const close_pos = std.mem.indexOfPos(u8, inner, text_start, close) orelse return null;
    return std.mem.trim(u8, inner[text_start..close_pos], " \t\r\n");
}

fn parseElementFloat(inner: []const u8, name: []const u8) ?f64 {
    const text = parseElementText(inner, name) orelse return null;
    return std.fmt.parseFloat(f64, text) catch null;
}

/// Parse an ISO 8601 timestamp like `2024-01-01T12:34:56Z` (optionally with
/// fractional seconds and/or a numeric offset) into unix seconds. Returns null
/// if the shape is not recognized. Computed in UTC.
pub fn parseIso8601(s: []const u8) ?i64 {
    if (s.len < 19) return null;
    const year = parseUint(s[0..4]) orelse return null;
    if (s[4] != '-') return null;
    const month = parseUint(s[5..7]) orelse return null;
    if (s[7] != '-') return null;
    const day = parseUint(s[8..10]) orelse return null;
    if (s[10] != 'T' and s[10] != ' ') return null;
    const hour = parseUint(s[11..13]) orelse return null;
    if (s[13] != ':') return null;
    const min = parseUint(s[14..16]) orelse return null;
    if (s[16] != ':') return null;
    const sec = parseUint(s[17..19]) orelse return null;

    if (month < 1 or month > 12 or day < 1 or day > 31) return null;

    const days = daysFromCivil(@intCast(year), @intCast(month), @intCast(day));
    var total: i64 = days * 86400;
    total += @as(i64, @intCast(hour)) * 3600;
    total += @as(i64, @intCast(min)) * 60;
    total += @as(i64, @intCast(sec));

    // Handle a trailing numeric timezone offset (+HH:MM / -HH:MM). 'Z' = UTC.
    var idx: usize = 19;
    // skip fractional seconds
    if (idx < s.len and s[idx] == '.') {
        idx += 1;
        while (idx < s.len and s[idx] >= '0' and s[idx] <= '9') : (idx += 1) {}
    }
    if (idx < s.len and (s[idx] == '+' or s[idx] == '-') and idx + 5 < s.len + 1) {
        if (idx + 3 <= s.len) {
            const sign: i64 = if (s[idx] == '+') -1 else 1; // convert local->UTC
            const oh = parseUint(s[idx + 1 .. idx + 3]) orelse 0;
            var om: u64 = 0;
            if (idx + 6 <= s.len and s[idx + 3] == ':') {
                om = parseUint(s[idx + 4 .. idx + 6]) orelse 0;
            } else if (idx + 5 <= s.len) {
                om = parseUint(s[idx + 3 .. idx + 5]) orelse 0;
            }
            total += sign * (@as(i64, @intCast(oh)) * 3600 + @as(i64, @intCast(om)) * 60);
        }
    }
    return total;
}

fn parseUint(s: []const u8) ?u64 {
    if (s.len == 0) return null;
    var v: u64 = 0;
    for (s) |c| {
        if (c < '0' or c > '9') return null;
        v = v * 10 + (c - '0');
    }
    return v;
}

/// Days since the unix epoch (1970-01-01) for a civil date, using the
/// well-known Howard Hinnant algorithm. Valid for the Gregorian calendar.
fn daysFromCivil(y_in: i64, m: i64, d: i64) i64 {
    var y = y_in;
    if (m <= 2) y -= 1;
    const era = @divFloor(if (y >= 0) y else y - 399, 400);
    const yoe = y - era * 400; // [0, 399]
    const doy = @divFloor(153 * (if (m > 2) m - 3 else m + 9) + 2, 5) + d - 1; // [0, 365]
    const doe = yoe * 365 + @divFloor(yoe, 4) - @divFloor(yoe, 100) + doy; // [0, 146096]
    return era * 146097 + doe - 719468;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
const testing = std.testing;

test "parse: sample fixture point count and first/last coords" {
    const xml = @embedFile("sample.gpx");
    const pts = try parse(testing.allocator, xml);
    defer testing.allocator.free(pts);
    try testing.expectEqual(@as(usize, 15), pts.len);
    try testing.expectApproxEqAbs(@as(f64, 37.7703), pts[0].lat, 1e-4);
    try testing.expect(pts[0].ele != null);
    try testing.expectApproxEqAbs(@as(f64, 50.0), pts[0].ele.?, 1e-6);
    try testing.expectApproxEqAbs(@as(f64, 50.0), pts[pts.len - 1].ele.?, 1e-6);
}

test "parse: reference fixture has 21 points" {
    const xml = @embedFile("reference.gpx");
    const pts = try parse(testing.allocator, xml);
    defer testing.allocator.free(pts);
    try testing.expectEqual(@as(usize, 21), pts.len);
}

test "parse: tolerant of unknown attrs and elements, missing ele/time" {
    const xml =
        \\<gpx><trk><trkseg>
        \\<trkpt lat="10.0" lon="20.0" foo="bar"><extensions><x>1</x></extensions></trkpt>
        \\<trkpt lon="21.0" lat="11.0"><ele>5.5</ele></trkpt>
        \\</trkseg></trk></gpx>
    ;
    const pts = try parse(testing.allocator, xml);
    defer testing.allocator.free(pts);
    try testing.expectEqual(@as(usize, 2), pts.len);
    try testing.expectEqual(@as(?f64, null), pts[0].ele);
    try testing.expectEqual(@as(?i64, null), pts[0].time);
    try testing.expectApproxEqAbs(@as(f64, 5.5), pts[1].ele.?, 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 11.0), pts[1].lat, 1e-9);
}

test "parse: not GPX is a ParseError" {
    try testing.expectError(VertcutError.ParseError, parse(testing.allocator, "hello world"));
}

test "parseIso8601: known instant" {
    // 2024-01-01T00:00:00Z = 1704067200
    try testing.expectEqual(@as(?i64, 1704067200), parseIso8601("2024-01-01T00:00:00Z"));
    // one minute later
    try testing.expectEqual(@as(?i64, 1704067260), parseIso8601("2024-01-01T00:01:00Z"));
    // with offset +01:00 -> earlier UTC
    try testing.expectEqual(@as(?i64, 1704063600), parseIso8601("2024-01-01T00:00:00+01:00"));
}
