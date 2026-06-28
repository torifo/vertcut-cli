//! WebAssembly entry points: parse GPX bytes and return JSON + an SVG profile.
//!
//! Pure computation only — no file or network IO — so the whole analysis runs
//! client-side in the browser. Nothing is uploaded, preserving the same offline
//! guarantee the CLI makes. JS allocates an input buffer via `inputAlloc`,
//! writes the GPX bytes, calls `analyze`, then reads the result buffers through
//! the `*Ptr` / `*Len` getters.

const std = @import("std");
const gpx = @import("gpx.zig");
const stats = @import("stats.zig");
const output = @import("output.zig");
const svg = @import("svg.zig");
const types = @import("types.zig");

const allocator = std.heap.wasm_allocator;

var json_buf: []u8 = &.{};
var svg_buf: []u8 = &.{};
var err_buf: []u8 = &.{};

/// Allocate `len` bytes for the caller (JS) to write the GPX input into.
export fn inputAlloc(len: usize) ?[*]u8 {
    const buf = allocator.alloc(u8, len) catch return null;
    return buf.ptr;
}

export fn inputFree(ptr: [*]u8, len: usize) void {
    allocator.free(ptr[0..len]);
}

/// Analyze `len` GPX bytes at `ptr`. Returns 0 on success (json/svg buffers
/// populated) or 1 on failure (err buffer populated with a message).
export fn analyze(ptr: [*]const u8, len: usize) i32 {
    resetOutputs();
    const xml = ptr[0..len];

    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const points = gpx.parse(a, xml) catch return fail("Could not parse GPX");
    if (points.len == 0) return fail("No track points in file");

    const summary = stats.summarize(a, points, .{}) catch return fail("Analysis failed");

    json_buf = renderJson(summary) catch return fail("JSON render failed");
    svg_buf = renderSvg(points) catch return fail("SVG render failed");
    return 0;
}

fn renderJson(summary: types.Summary) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(allocator);
    defer aw.deinit();
    try output.writeJson(&aw.writer, null, summary);
    return allocator.dupe(u8, aw.written());
}

fn renderSvg(points: []const types.TrackPoint) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(allocator);
    defer aw.deinit();
    try svg.render(&aw.writer, points);
    return allocator.dupe(u8, aw.written());
}

fn resetOutputs() void {
    if (json_buf.len > 0) {
        allocator.free(json_buf);
        json_buf = &.{};
    }
    if (svg_buf.len > 0) {
        allocator.free(svg_buf);
        svg_buf = &.{};
    }
    if (err_buf.len > 0) {
        allocator.free(err_buf);
        err_buf = &.{};
    }
}

fn fail(msg: []const u8) i32 {
    err_buf = allocator.dupe(u8, msg) catch &.{};
    return 1;
}

export fn jsonPtr() [*]const u8 {
    return json_buf.ptr;
}
export fn jsonLen() usize {
    return json_buf.len;
}
export fn svgPtr() [*]const u8 {
    return svg_buf.ptr;
}
export fn svgLen() usize {
    return svg_buf.len;
}
export fn errPtr() [*]const u8 {
    return err_buf.ptr;
}
export fn errLen() usize {
    return err_buf.len;
}
