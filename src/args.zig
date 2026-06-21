//! Command-line argument parsing.
//!
//! Recognizes: `--json`, `--profile <path>`, `--laps <span>`, `--threshold
//! <m>`, `--steep <pct>`, `--help`/`-h`, `-` (stdin), and one or more input
//! paths. Usage errors return `error.InvalidArg`; the caller maps that to exit
//! code 2.

const std = @import("std");
const types = @import("types.zig");
const Config = types.Config;
const LapSpec = types.LapSpec;

pub const Parsed = struct {
    config: Config,
    inputs: []const []const u8,
    help: bool = false,
};

pub const Error = error{InvalidArg} || std.mem.Allocator.Error;

/// Parse `argv` (excluding program name). Allocates `inputs` with `gpa`.
pub fn parse(gpa: std.mem.Allocator, argv: []const []const u8) Error!Parsed {
    var cfg: Config = .{};
    var inputs: std.ArrayList([]const u8) = .empty;
    errdefer inputs.deinit(gpa);
    var help = false;

    var i: usize = 0;
    while (i < argv.len) : (i += 1) {
        const a = argv[i];
        if (std.mem.eql(u8, a, "--help") or std.mem.eql(u8, a, "-h")) {
            help = true;
        } else if (std.mem.eql(u8, a, "--json")) {
            cfg.json = true;
        } else if (std.mem.eql(u8, a, "--profile")) {
            cfg.profile_path = try nextValue(argv, &i);
        } else if (std.mem.startsWith(u8, a, "--profile=")) {
            cfg.profile_path = a["--profile=".len..];
        } else if (std.mem.eql(u8, a, "--laps")) {
            cfg.lap_by = try parseLapSpec(try nextValue(argv, &i));
        } else if (std.mem.startsWith(u8, a, "--laps=")) {
            cfg.lap_by = try parseLapSpec(a["--laps=".len..]);
        } else if (std.mem.eql(u8, a, "--threshold")) {
            cfg.threshold_m = try parseFloatArg(try nextValue(argv, &i));
        } else if (std.mem.startsWith(u8, a, "--threshold=")) {
            cfg.threshold_m = try parseFloatArg(a["--threshold=".len..]);
        } else if (std.mem.eql(u8, a, "--steep")) {
            cfg.steep_pct = try parseFloatArg(try nextValue(argv, &i));
        } else if (std.mem.startsWith(u8, a, "--steep=")) {
            cfg.steep_pct = try parseFloatArg(a["--steep=".len..]);
        } else if (std.mem.eql(u8, a, "-")) {
            try inputs.append(gpa, a); // stdin marker
        } else if (a.len > 1 and a[0] == '-' and !(a.len > 1 and isDigit(a[1]))) {
            // Unknown flag.
            return error.InvalidArg;
        } else {
            try inputs.append(gpa, a);
        }
    }

    return .{
        .config = cfg,
        .inputs = try inputs.toOwnedSlice(gpa),
        .help = help,
    };
}

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn nextValue(argv: []const []const u8, i: *usize) Error![]const u8 {
    if (i.* + 1 >= argv.len) return error.InvalidArg;
    i.* += 1;
    return argv[i.*];
}

fn parseFloatArg(s: []const u8) Error!f64 {
    return std.fmt.parseFloat(f64, s) catch error.InvalidArg;
}

/// Parse a lap span: a distance (`1km`, `500m`, `1.5km`) or a duration
/// (`10min`, `30s`, `1h`, `90sec`). Plain numbers are rejected as ambiguous.
pub fn parseLapSpec(s: []const u8) Error!LapSpec {
    if (s.len == 0) return error.InvalidArg;

    // Distance suffixes.
    if (endsWithIgnoreCase(s, "km")) {
        const v = try parseFloatArg(trimSuffix(s, 2));
        return .{ .distance_m = v * 1000.0 };
    }
    if (endsWithIgnoreCase(s, "m") and !endsWithIgnoreCase(s, "min")) {
        const v = try parseFloatArg(trimSuffix(s, 1));
        return .{ .distance_m = v };
    }

    // Duration suffixes.
    if (endsWithIgnoreCase(s, "min")) {
        const v = try parseFloatArg(trimSuffix(s, 3));
        return .{ .duration_s = @intFromFloat(@round(v * 60.0)) };
    }
    if (endsWithIgnoreCase(s, "sec")) {
        const v = try parseFloatArg(trimSuffix(s, 3));
        return .{ .duration_s = @intFromFloat(@round(v)) };
    }
    if (endsWithIgnoreCase(s, "h")) {
        const v = try parseFloatArg(trimSuffix(s, 1));
        return .{ .duration_s = @intFromFloat(@round(v * 3600.0)) };
    }
    if (endsWithIgnoreCase(s, "s")) {
        const v = try parseFloatArg(trimSuffix(s, 1));
        return .{ .duration_s = @intFromFloat(@round(v)) };
    }

    // No recognized unit -> ambiguous.
    return error.InvalidArg;
}

fn trimSuffix(s: []const u8, n: usize) []const u8 {
    return s[0 .. s.len - n];
}

fn endsWithIgnoreCase(s: []const u8, suffix: []const u8) bool {
    if (s.len < suffix.len) return false;
    const tail = s[s.len - suffix.len ..];
    for (tail, suffix) |a, b| {
        if (std.ascii.toLower(a) != std.ascii.toLower(b)) return false;
    }
    return true;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
const testing = std.testing;

test "parseLapSpec: distances" {
    try testing.expectEqual(LapSpec{ .distance_m = 1000.0 }, try parseLapSpec("1km"));
    try testing.expectEqual(LapSpec{ .distance_m = 500.0 }, try parseLapSpec("500m"));
    try testing.expectEqual(LapSpec{ .distance_m = 1500.0 }, try parseLapSpec("1.5km"));
}

test "parseLapSpec: durations" {
    try testing.expectEqual(LapSpec{ .duration_s = 600 }, try parseLapSpec("10min"));
    try testing.expectEqual(LapSpec{ .duration_s = 30 }, try parseLapSpec("30s"));
    try testing.expectEqual(LapSpec{ .duration_s = 3600 }, try parseLapSpec("1h"));
    try testing.expectEqual(LapSpec{ .duration_s = 45 }, try parseLapSpec("45sec"));
}

test "parseLapSpec: ambiguous bare number is error" {
    try testing.expectError(error.InvalidArg, parseLapSpec("100"));
    try testing.expectError(error.InvalidArg, parseLapSpec(""));
}

test "parse: flags and inputs" {
    const argv = [_][]const u8{ "a.gpx", "--json", "--threshold", "5", "--laps", "1km", "b.gpx" };
    const p = try parse(testing.allocator, &argv);
    defer testing.allocator.free(p.inputs);
    try testing.expect(p.config.json);
    try testing.expectApproxEqAbs(@as(f64, 5.0), p.config.threshold_m, 1e-9);
    try testing.expectEqual(LapSpec{ .distance_m = 1000.0 }, p.config.lap_by.?);
    try testing.expectEqual(@as(usize, 2), p.inputs.len);
}

test "parse: --flag=value form" {
    const argv = [_][]const u8{ "--profile=out.svg", "--steep=8", "f.gpx" };
    const p = try parse(testing.allocator, &argv);
    defer testing.allocator.free(p.inputs);
    try testing.expectEqualStrings("out.svg", p.config.profile_path.?);
    try testing.expectApproxEqAbs(@as(f64, 8.0), p.config.steep_pct, 1e-9);
}

test "parse: unknown flag is InvalidArg" {
    const argv = [_][]const u8{"--bogus"};
    try testing.expectError(error.InvalidArg, parse(testing.allocator, &argv));
}

test "parse: missing value is InvalidArg" {
    const argv = [_][]const u8{"--threshold"};
    try testing.expectError(error.InvalidArg, parse(testing.allocator, &argv));
}

test "parse: stdin marker accepted" {
    const argv = [_][]const u8{"-"};
    const p = try parse(testing.allocator, &argv);
    defer testing.allocator.free(p.inputs);
    try testing.expectEqual(@as(usize, 1), p.inputs.len);
    try testing.expectEqualStrings("-", p.inputs[0]);
}
