const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // ---- export qoi module ----
    const qoi = b.addModule("qoi", .{
        .target = target,
        .optimize = optimize,
        .root_source_file = b.path("src/qoiz.zig"),
    });

    // ---- raylib dep ----
    const raylib_dep = b.dependency("raylib_zig", .{
        .target = target,
        .optimize = optimize,
    });
    const raylib = raylib_dep.module("raylib"); // main raylib module
    const raygui = raylib_dep.module("raygui"); // raygui module
    const raylib_artifact = raylib_dep.artifact("raylib"); // raylib C library

    // ---- visualizer exe ----
    const visualizer_exe = b.addExecutable(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/examples/visualizer.zig"),
            .optimize = optimize,
            .target = target,
            .imports = &.{
                .{ .name = "qoi", .module = qoi },
                .{ .name = "raylib", .module = raylib },
                .{ .name = "raygui", .module = raygui },
            },
        }),
        .name = "qoi",
    });
    visualizer_exe.root_module.linkLibrary(raylib_artifact);
    b.installArtifact(visualizer_exe);

    // ---- Run program ----
    const run_cmd = b.addRunArtifact(visualizer_exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();

    const run_step = b.step("run", "run the visualizer");
    run_step.dependOn(&run_cmd.step);

    // ---- Run tests ----
    const qoi_test = b.addTest(.{ .root_module = qoi });
    const run_qoi_test = b.addRunArtifact(qoi_test);

    const test_step = b.step("test", "Run QOI library test");
    test_step.dependOn(&run_qoi_test.step);
}
