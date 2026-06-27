//! vertcut — GPS track vertical/terrain statistics CLI.

const std = @import("std");
const args = @import("args.zig");
const gpx = @import("gpx.zig");
const stats = @import("stats.zig");
const output = @import("output.zig");
const svg = @import("svg.zig");
const types = @import("types.zig");

/// A small recorded track shipped inside the binary so the no-argument
/// invocation can show a real demo (see build.zig).
const demo_gpx = @embedFile("sample.gpx");

const usage_text =
    \\vertcut — GPS track vertical/terrain statistics
    \\
    \\Analyzes a GPX track you recorded (e.g. a watch/app export). Fully offline,
    \\no upload. It takes a GPX file, not a place name. Run with no arguments to
    \\see a built-in demo.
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
        return runDemo(io, gpa, parsed.config);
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

/// Render a built-in demo when invoked with no track file, so a first-time user
/// immediately sees what vertcut produces and how to feed their own track.
fn runDemo(io: std.Io, gpa: std.mem.Allocator, cfg: types.Config) !u8 {
    var out_buf: [1 << 16]u8 = undefined;
    var ow = std.Io.File.stdout().writer(io, &out_buf);
    const outw = &ow.interface;

    try outw.writeAll("vertcut: no track file given — here's a built-in demo.\n");
    try outw.writeAll("(vertcut analyzes a GPX track you recorded; it does not take a place name.)\n\n");

    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const points = try gpx.parse(arena, demo_gpx);
    const summary = try stats.summarize(arena, points, cfg);
    try output.writeTable(outw, "demo · built-in sample ride", summary, cfg);

    try outw.writeAll(
        \\
        \\That was a built-in sample. To analyze your own GPS track:
        \\  vertcut your-ride.gpx                  summary table (like above)
        \\  vertcut your-ride.gpx --json           machine-readable output
        \\  vertcut your-ride.gpx --profile p.svg  standalone SVG elevation profile
        \\  cat your-ride.gpx | vertcut -          read GPX from stdin
        \\  vertcut --help                         all options
        \\
    );
    try outw.flush();
    return 0;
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

    // A common first mistake is passing a place name (e.g. `vertcut Tokyo`).
    // If the missing input looks like a bare word rather than a path, remind
    // the user that vertcut reads a recorded GPX file, not a location.
    if (e == types.VertcutError.FileNotFound and looksLikePlaceName(input)) {
        try errw.writeAll("  hint: vertcut reads a recorded GPX track file, not a place name. Try: vertcut your-ride.gpx\n");
    }
    try errw.flush();
}

/// True when `s` has no path separator and no `.gpx`/`.xml` extension — i.e. it
/// reads more like a typed word ("Tokyo") than a file path the user meant.
fn looksLikePlaceName(s: []const u8) bool {
    if (std.mem.indexOfScalar(u8, s, '/') != null) return false;
    if (std.mem.indexOfScalar(u8, s, '.') != null) return false;
    return s.len > 0;
}
