const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const exe = b.addExecutable(.{
        .name = "vertcut",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    // Ship a small sample track inside the binary so `vertcut` with no
    // arguments can render a built-in demo (testdata/ lives outside src/).
    exe.root_module.addAnonymousImport("sample.gpx", .{
        .root_source_file = b.path("testdata/sample.gpx"),
    });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| run_cmd.addArgs(args);
    const run_step = b.step("run", "Run vertcut");
    run_step.dependOn(&run_cmd.step);

    // Unit tests: a dedicated test root that pulls in every module so all
    // `test` blocks across the source tree are discovered and run.
    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/test_all.zig"),
        .target = target,
        .optimize = optimize,
    });
    // Expose GPX fixtures as embeddable imports so tests can `@embedFile` them
    // even though `testdata/` lives outside the `src/` module package.
    const fixtures = [_][]const u8{ "sample.gpx", "jitter.gpx", "reference.gpx" };
    inline for (fixtures) |name| {
        test_mod.addAnonymousImport(name, .{
            .root_source_file = b.path("testdata/" ++ name),
        });
    }
    const unit_tests = b.addTest(.{ .root_module = test_mod });
    const run_unit_tests = b.addRunArtifact(unit_tests);

    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_unit_tests.step);

    // WebAssembly build for the browser demo: the pure core (parse + stats +
    // svg) compiled to wasm32-freestanding, exporting analyze()/getters. Built
    // with `zig build wasm`; the module lands in docs/ as the Pages front.
    const wasm = b.addExecutable(.{
        .name = "vertcut",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/wasm.zig"),
            .target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding }),
            .optimize = .ReleaseSmall,
        }),
    });
    wasm.entry = .disabled;
    wasm.rdynamic = true;
    const wasm_install = b.addInstallArtifact(wasm, .{
        .dest_dir = .{ .override = .{ .custom = "../docs" } },
    });
    const wasm_step = b.step("wasm", "Build the WebAssembly module into docs/");
    wasm_step.dependOn(&wasm_install.step);
}
