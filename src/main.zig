//! vertcut — GPS track vertical/terrain statistics CLI.

const std = @import("std");
const args = @import("args.zig");
const gpx = @import("gpx.zig");
const stats = @import("stats.zig");
const output = @import("output.zig");
const svg = @import("svg.zig");
const types = @import("types.zig");

const usage_text =
    \\vertcut — GPS track vertical/terrain statistics
    \\
    \\USAGE:
    \\  vertcut [OPTIONS] <file.gpx> [more.gpx ...]
    \\  vertcut [OPTIONS] -            (read GPX from stdin)
    \\
    \\OPTIONS:
    \\  --json                Emit statistics as JSON (suppresses the table)
    \\  --profile <out.svg>   Write a standalone SVG elevation profile
    \\  --laps <span>         Split into laps by distance (1km, 500m) or time (10min, 30s)
    \\  --threshold <meters>  Elevation smoothing threshold (default 3)
    \\  --steep <percent>     Steep-grade threshold (default 10)
    \\  -h, --help            Show this help
    \\
;

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const gpa = init.gpa;

    // Collect argv (excluding program name) into a slice.
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(gpa);
    {
        var it = init.minimal.args.iterate();
        _ = it.skip(); // program name
        while (it.next()) |a| try argv.append(gpa, a);
    }

    var stderr_buf: [1024]u8 = undefined;
    var ew = std.Io.File.stderr().writer(io, &stderr_buf);
    const errw = &ew.interface;

    const parsed = args.parse(gpa, argv.items) catch |e| switch (e) {
        error.InvalidArg => {
            try errw.writeAll("vertcut: invalid arguments\n\n");
            try errw.writeAll(usage_text);
            try errw.flush();
            return 2;
        },
        else => return e,
    };
    defer gpa.free(parsed.inputs);

    if (parsed.help) {
        var out_buf: [4096]u8 = undefined;
        var ow = std.Io.File.stdout().writer(io, &out_buf);
        try ow.interface.writeAll(usage_text);
        try ow.interface.flush();
        return 0;
    }

    if (parsed.inputs.len == 0) {
        try errw.writeAll("vertcut: no input file (use '-' to read stdin)\n\n");
        try errw.writeAll(usage_text);
        try errw.flush();
        return 2;
    }

    var out_buf: [1 << 16]u8 = undefined;
    var ow = std.Io.File.stdout().writer(io, &out_buf);
    const outw = &ow.interface;

    const multi = parsed.inputs.len > 1;
    var had_error = false;

    for (parsed.inputs) |input| {
        processOne(io, gpa, input, parsed.config, outw, multi) catch |e| {
            try outw.flush();
            try reportError(errw, input, e);
            had_error = true;
            continue;
        };
    }

    try outw.flush();
    try errw.flush();
    return if (had_error) 1 else 0;
}

fn processOne(
    io: std.Io,
    gpa: std.mem.Allocator,
    input: []const u8,
    cfg: types.Config,
    outw: *std.Io.Writer,
    multi: bool,
) !void {
    // Per-file arena: all parsed points and laps freed in one shot.
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const is_stdin = std.mem.eql(u8, input, "-");
    const xml = if (is_stdin)
        try readStdin(io, arena)
    else
        readFile(io, arena, input) catch |e| return e;

    const points = try gpx.parse(arena, xml);
    if (points.len == 0) return types.VertcutError.NoTrackPoints;

    const summary = try stats.summarize(arena, points, cfg);

    const label: ?[]const u8 = if (multi) (if (is_stdin) "<stdin>" else input) else null;

    if (cfg.json) {
        try output.writeJson(outw, label, summary);
    } else {
        try output.writeTable(outw, label, summary, cfg);
        if (multi) try outw.writeByte('\n');
    }

    if (cfg.profile_path) |path| {
        try writeSvg(io, arena, path, points);
    }
}

fn readFile(io: std.Io, gpa: std.mem.Allocator, path: []const u8) ![]u8 {
    return std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .unlimited) catch |e| switch (e) {
        error.FileNotFound => types.VertcutError.FileNotFound,
        else => types.VertcutError.ParseError,
    };
}

fn readStdin(io: std.Io, gpa: std.mem.Allocator) ![]u8 {
    var buf: [4096]u8 = undefined;
    var r = std.Io.File.stdin().reader(io, &buf);
    return r.interface.allocRemaining(gpa, .unlimited) catch types.VertcutError.ParseError;
}

fn writeSvg(io: std.Io, gpa: std.mem.Allocator, path: []const u8, points: []const types.TrackPoint) !void {
    var aw: std.Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    try svg.render(&aw.writer, points);
    std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = aw.written() }) catch
        return types.VertcutError.OutputNotWritable;
}

fn reportError(errw: *std.Io.Writer, input: []const u8, e: anyerror) !void {
    const msg = switch (e) {
        types.VertcutError.FileNotFound => "file not found",
        types.VertcutError.ParseError => "could not parse GPX",
        types.VertcutError.NoTrackPoints => "no track points",
        types.VertcutError.OutputNotWritable => "could not write output file",
        else => @errorName(e),
    };
    try errw.print("vertcut: {s}: {s}\n", .{ input, msg });
    try errw.flush();
}
