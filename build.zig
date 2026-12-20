const std = @import("std");
const sdl_build = @import("build/sdl.zig");
const linux = @import("build/linux.zig");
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
        .imports = &.{
            .{ .name = "aegis", .module = b.dependency("aegis", .{ .target = target, .optimize = optimize }).module("aegis") },
        },
    });
    module.linkLibrary(lib);
    sdl_build.addAppleSdk(b, module, target);
}

/// zplatform's development, under preflight's gate: `bay test`, `bay ci`. The
/// package is reached as a dependency here, the way a consumer reaches it, so
/// the library and the module tested are the ones a consumer gets.
pub fn dev(b: *std.Build, tools: type) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const preflight = tools.preflight;
    const package = b.dependency("zplatform", .{ .target = target, .optimize = optimize });
    const p = package.builder;
    const sdl = p.dependency("sdl", .{});

    const test_step = b.step("test", "Run zplatform's tests, the ABI check, the C smoke test and the build's own tests");

    //=====================================================================
    // The package's tests, from src/tests.zig, against the library a
    // consumer links.
    //=====================================================================

    const tests = b.addTest(.{
        .name = "zplatform-tests",
        .root_module = b.createModule(.{
            .root_source_file = p.path("src/tests.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "aegis", .module = p.dependency("aegis", .{ .target = target, .optimize = optimize }).module("aegis") },
                .{ .name = "shakedown", .module = b.dependency("shakedown", .{ .target = target, .optimize = optimize }).module("shakedown") },
            },
        }),
    });
    tests.root_module.linkLibrary(package.artifact("SDL3"));
    sdl_build.addAppleSdk(p, tests.root_module, target);
    const run_tests = b.addRunArtifact(tests);
    run_tests.setCwd(p.path("."));
    test_step.dependOn(&run_tests.step);

    // The thread checks' death tests: a program that runs each case in a
    // child of its own and judges how the child ended
    // (src/testing/thread_death.zig). The checks fire in Debug and
    // ReleaseSafe and are compiled out in ReleaseFast, so the program is built
    // in all three whatever the gate's mode, each over zplatform built in that
    // mode; SDL is the gate's, as the checks are zplatform's own code.
    for ([_]std.lang.Optimize{ .debug, .safe, .fast }) |mode| {
        const thread_death = b.addExecutable(.{
            .name = b.fmt("thread-death-{t}", .{mode}),
            .root_module = b.createModule(.{
                .root_source_file = p.path("src/testing/thread_death.zig"),
                .target = target,
                .optimize = mode,
                .imports = &.{.{ .name = "zplatform", .module = zplatformModule(p, package, target, mode) }},
            }),
        });
        if (canRun(b, target.result)) {
            const run = b.addRunArtifact(thread_death);
            run.expectExitCode(0);
            test_step.dependOn(&run.step);
        } else test_step.dependOn(&thread_death.step);
    }

    //=====================================================================
    // The ABI check: run for the target, and where the target is the
    // host's own system, compiled for every other family target this host
    // builds.
    // Every comparison is made at compile time, so the compile is the check.
    //=====================================================================

    const abi_step = b.step("abi", "Check zplatform.c against SDL's header (run natively, compiled for the other targets this host builds)");
    addAbi(b, p, sdl, abi_step, target, optimize);
    if (hostSystem(target)) for (family_targets) |query| {
        const other = b.resolveTargetQuery(query);
        if (!hostBuilds(b, other.result) or sameTriple(other.result, target.result)) continue;
        addAbi(b, p, sdl, abi_step, other, optimize);
    };
    test_step.dependOn(abi_step);

    //=====================================================================
    // The C smoke test: a C program over SDL's own API, against a second
    // SDL built with Zig's C sanitizer on. Compiled only where the host
    // cannot run the target.
    //=====================================================================

    const smoke_lib = sdl_build.library(p, sdl, target, optimize, .{ .sanitize_c = .full });
    const smoke = b.addExecutable(.{
        .name = "smoke",
        .root_module = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true }),
    });
    smoke.root_module.addCSourceFile(.{ .file = p.path("tests/smoke.c"), .flags = &.{ "-Wall", "-Wextra" } });
    smoke.root_module.linkLibrary(smoke_lib);
    sdl_build.addAppleSdk(p, smoke.root_module, target);
    // SDL's sanitized C calls the UBSan runtime, which Zig links only into a
    // sanitized compilation; this C-only executable has to ask for it.
    smoke.bundle_ubsan_rt = true;
    const smoke_step = b.step("smoke", "Build SDL with the C sanitizer and run a C smoke test (compile only for a target this host cannot run)");
    if (canRun(b, target.result)) {
        const run = b.addRunArtifact(smoke);
        run.expectExitCode(0);
        smoke_step.dependOn(&run.step);
    } else smoke_step.dependOn(&smoke.step);
    test_step.dependOn(smoke_step);

    // A macOS target needs Apple's SDK, which only a Mac has, so the release
    // tier's cross job (on Linux) leaves it out: a Mac's own run compiles
    // the library for the other macOS architecture.
    if (hostSystem(target)) for (family_targets) |query| {
        const other = b.resolveTargetQuery(query);
        if (other.result.os.tag != .macos or !hostBuilds(b, other.result) or sameTriple(other.result, target.result)) continue;
        test_step.dependOn(&sdl_build.library(p, sdl, other, optimize, .{}).step);
    };

    //=====================================================================
    // The build's own tests: the Linux configured headers against the
    // upstream captures (configured for x86_64-linux-gnu on any host), and
    // the harvester behind the coverage check.
    //=====================================================================

    const linux_target = b.resolveTargetQuery(.{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .gnu });
    if (linux.configuredHeaders(p, sdl, linux_target)) |configured| {
        const configured_tests = b.addTest(.{
            .name = "linux-configured",
            .root_module = b.createModule(.{
                .root_source_file = p.path("build/linux/configured_test.zig"),
                .target = b.graph.host,
                .optimize = optimize,
            }),
        });
        const run = b.addRunArtifact(configured_tests);
        run.setCwd(p.path("."));
        run.addDirectoryArg2(configured, .{ .prefix = "--preflight-env=ZPLATFORM_LINUX_CONFIGURED=" });
        test_step.dependOn(&run.step);
    }

    const harvest_tests = b.addTest(.{
        .name = "harvest",
        .root_module = b.createModule(.{
            .root_source_file = p.path("tools/harvest.zig"),
            .target = b.graph.host,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(harvest_tests).step);

    //=====================================================================
    // CI wiring
    //=====================================================================

    // Every function SDL exports is accounted for in ci/ledger.zon, against a
    // fresh harvest of the pinned SDL's headers.
    const coverage = preflight.addCheck(b, p, "check-coverage", "ci/coverage.zig");
    coverage.root_module.addImport("harvest", b.createModule(.{
        .root_source_file = p.path("tools/harvest.zig"),
        .target = b.graph.host,
    }));
    // Every test begins with the test setup, so that none reaches SDL before
    // the memory seam and the headless drivers are in place.
    _ = preflight.addCheck(b, p, "check-test-setup", "ci/test_setup.zig");
    // No fuzz targets yet: the parsers' targets (BMP, PNG, WAV, gamepad
    // mappings) come with the API that takes their input.
    preflight.addCi(b, p, .{ .tests = test_step, .hardened = .{ .fuzz_step = null } });
    // The build a consumer gets: the module and the library, fetching
    // nothing, calling SDL through zplatform.c.
    preflight.addConsumerCheck(b, p, .{ .package = "zplatform", .program = p.path("ci/consumer.zig") });
}

/// Module `zplatform` as build() makes it, in `mode`, over the gate's SDL
/// library.
fn zplatformModule(p: *std.Build, package: *std.Build.Dependency, target: std.Build.ResolvedTarget, mode: std.lang.Optimize) *std.Build.Module {
    const module = p.createModule(.{
        .root_source_file = p.path("src/zplatform.zig"),
        .target = target,
        .optimize = mode,
        .imports = &.{
            .{ .name = "aegis", .module = p.dependency("aegis", .{ .target = target, .optimize = mode }).module("aegis") },
        },
    });
    module.linkLibrary(package.artifact("SDL3"));
    sdl_build.addAppleSdk(p, module, target);
    return module;
}

/// One ABI check of `target` under `step`: run where the host runs the
/// target, compiled otherwise.
fn addAbi(
    b: *std.Build,
    package: *std.Build,
    sdl: *std.Build.Dependency,
    step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) void {
    const check = abi.addCheck(b, package, sdl, target, optimize);
    if (canRun(b, target.result)) step.dependOn(&b.addRunArtifact(check).step) else step.dependOn(&check.step);
}

/// The targets the family builds (docs/design.md §2).
const family_targets = [_]std.Target.Query{
    .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .gnu },
    .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .gnu },
    .{ .cpu_arch = .aarch64, .os_tag = .macos },
    .{ .cpu_arch = .x86_64, .os_tag = .macos },
    .{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .gnu },
    .{ .cpu_arch = .aarch64, .os_tag = .windows, .abi = .gnu },
    .{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .msvc },
};

/// Whether this host builds `target`: a macOS target needs Apple's SDK and an
/// msvc one the Windows SDK, each only on its own system (build/sdl.zig).
fn hostBuilds(b: *std.Build, target: std.Target) bool {
    const host = b.graph.host.result.os.tag;
    if (target.os.tag == .macos) return host == .macos;
    if (target.os.tag == .windows and target.abi == .msvc) return host == .windows;
    return true;
}

/// Whether `target` is the host's own system: no CPU architecture, OS or ABI
/// given, whatever CPU model (hosted suites name one with `-Dcpu`).
fn hostSystem(target: std.Build.ResolvedTarget) bool {
    return target.query.cpu_arch == null and target.query.os_tag == null and target.query.abi == null;
}

fn sameTriple(x: std.Target, y: std.Target) bool {
    return x.cpu.arch == y.cpu.arch and x.os.tag == y.os.tag and x.abi == y.abi;
}

/// Whether this host runs `target`: the host's OS and CPU.
fn canRun(b: *std.Build, target: std.Target) bool {
    const host = b.graph.host.result;
    return target.os.tag == host.os.tag and target.cpu.arch == host.cpu.arch;
}
