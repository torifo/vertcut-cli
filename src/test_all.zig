//! Test root: pulls in every module so all `test` blocks across the source
//! tree are discovered and run by `zig build test`.

comptime {
    _ = @import("types.zig");
    _ = @import("geo.zig");
    _ = @import("gpx.zig");
    _ = @import("stats.zig");
    _ = @import("output.zig");
    _ = @import("svg.zig");
    _ = @import("args.zig");
    _ = @import("main.zig");
    _ = @import("stats_test.zig");
}
