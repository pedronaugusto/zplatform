const std = @import("std");
const sdl_build = @import("build/sdl.zig");
const abi = @import("build/abi.zig");

/// The package: module `zplatform`, which links SDL 3.4.22 built from source,
/// and the `SDL3` static library with SDL's public headers. There are no
/// options beyond the target and the optimize mode.
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const sdl = b.dependency("sdl", .{});

    const lib = sdl_build.library(b, sdl, target, optimize, .{});
    b.installArtifact(lib);

    const module = b.addModule("zplatform", .{
        .root_source_file = b.path("src/zplatform.zig"),
        .target = target,
        .optimize = optimize,
    });
    module.linkLibrary(lib);
    sdl_build.addAppleSdk(b, module, target);

    // Development only, until it moves under dev(): a C program over SDL's
    // own API, against a second SDL built with Zig's C sanitizer on.
    const smoke_lib = sdl_build.library(b, sdl, target, optimize, .{ .sanitize_c = .full });
    const smoke = b.addExecutable(.{
        .name = "smoke",
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });
    smoke.root_module.addCSourceFile(.{ .file = b.path("tests/smoke.c"), .flags = &.{ "-Wall", "-Wextra" } });
    smoke.root_module.linkLibrary(smoke_lib);
    sdl_build.addAppleSdk(b, smoke.root_module, target);
    // SDL's sanitized C calls the UBSan runtime, which Zig links only into a
    // sanitized compilation; this C-only executable has to ask for it.
    smoke.bundle_ubsan_rt = true;

    // Development only, until it moves under dev(): the ABI check of
    // zplatform.c against SDL's header. Every comparison is made at compile
    // time, so for a target this host cannot run it is compiled only.
    const abi_check = abi.addCheck(b, sdl, target, optimize);
    const abi_step = b.step("abi", "Check zplatform.c against SDL's header");
    if (canRun(b, target)) abi_step.dependOn(&b.addRunArtifact(abi_check).step) else abi_step.dependOn(&abi_check.step);

    const smoke_step = b.step("smoke", "Build SDL with the C sanitizer and run a C smoke test (compile only for a target this host cannot run)");
    if (canRun(b, target)) {
        const run = b.addRunArtifact(smoke);
        run.expectExitCode(0);
        run.has_side_effects = true; // a smoke test runs every time it is asked for
        smoke_step.dependOn(&run.step);
    } else {
        smoke_step.dependOn(&smoke.step);
    }
}

/// Whether the smoke test can run here: the target is the host's OS and CPU.
fn canRun(b: *std.Build, target: std.Build.ResolvedTarget) bool {
    const host = b.graph.host.result;
    return target.result.os.tag == host.os.tag and target.result.cpu.arch == host.cpu.arch;
}

/// The development build: `bay <step>` runs the steps added here, with the
/// dev dependencies of build.zig.zon as `tools` (`tools.<name>` is that
/// package's build.zig). A package that depends on this one never runs it.
pub fn dev(b: *std.Build, tools: type) void {
    _ = b;
    _ = tools;
}
