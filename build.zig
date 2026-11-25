const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // ---- qoi module ----
    const qoi = b.createModule(.{
        .optimize = optimize,
        .target = target,
        .root_source_file = b.path("src/qoi/qoi.zig"),
    });

    // ---- raylib dep ----
    const raylib_dep = b.dependency("raylib_zig", .{
        .target = target,
        .optimize = optimize,
    });
    const raylib = raylib_dep.module("raylib"); // main raylib module
    const raygui = raylib_dep.module("raygui"); // raygui module
    const raylib_artifact = raylib_dep.artifact("raylib"); // raylib C library

    // ---- main module ----
    const main_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .optimize = optimize,
        .target = target,
        .imports = &.{
            .{ .name = "qoi", .module = qoi },
            .{ .name = "raylib", .module = raylib },
            .{ .name = "raygui", .module = raygui },
        },
    });
    main_mod.linkLibrary(raylib_artifact);

    // ---- main exe ----
    const exe = b.addExecutable(.{
        .root_module = main_mod,
        .name = "qoi",
    });
    b.installArtifact(exe);

    // ---- Run program ----
    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();

    const run_step = b.step("run", "run the program");
    run_step.dependOn(&run_cmd.step);

    // ---- Run tests ----
    const exe_test = b.addTest(.{ .root_module = exe.root_module });
    const run_exe_test = b.addRunArtifact(exe_test);

    const qoi_test = b.addTest(.{ .root_module = qoi });
    const run_qoi_test = b.addRunArtifact(qoi_test);

    const test_step = b.step("test", "test the executable");
    test_step.dependOn(&run_exe_test.step);
    test_step.dependOn(&run_qoi_test.step);
}
