const std = @import("std");
const android = @import("build/android.zig");
const sdl_build = @import("build/sdl.zig");
const linux = @import("build/linux.zig");
const abi = @import("build/abi.zig");
const ios = @import("build/ios.zig");
const probes = @import("build/linux/probes.zig");
const sdl_target = @import("build/target.zig");

/// The package: module `zplatform`, which links SDL 3.4.22 built from source,
/// and the `SDL3` static library with SDL's public headers. It builds for
/// Linux, macOS, Windows, iOS and Android, which take no options beyond the
/// target and the optimize mode. What else a build can need, a maker's kit or
/// an SDL from elsewhere, goes through `add`, never through a `-D` option.
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const lib = sdl_build.library(b, b.dependency("sdl", .{}), target, optimize, .{});
    b.installArtifact(lib);

    const module = b.addModule("zplatform", .{
        .root_source_file = b.path("src/zplatform.zig"),
        .target = target,
        .optimize = optimize,
        .imports = imports(b, target, optimize, sdl_target.module(b, false)),
    });
    module.linkLibrary(lib);
    sdl_build.addSystem(b, module, target, null);
}

/// What `add` builds zplatform with. Only the target and the optimize mode have
/// no default.
pub const Options = struct {
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    /// The SDL under zplatform.
    sdl: Sdl = .vendored,
    /// The folder of Android's NDK, the one that holds `source.properties`.
    /// Null takes the one `ANDROID_NDK_HOME` or `ANDROID_NDK_ROOT` names, or
    /// the newest under `ndk` in `ANDROID_HOME`. Other targets read none.
    android_ndk: ?std.Build.LazyPath = null,
    /// Whether the program is for Microsoft's GDK, which Zig's target does not
    /// tell from plain Windows. The vendored SDL has no GDK in it: it needs an
    /// `sdl` of your own.
    gdk: bool = false,
};

/// The SDL a zplatform stands on.
pub const Sdl = union(enum) {
    /// SDL 3.4.22 from this package's `sdl` dependency, for the systems this
    /// package builds it for.
    vendored,
    /// An SDL that is built already, such as a console port's.
    library: Library,
    /// An SDL to compile: `commonSdl`'s, with a system's own half added.
    source: Source,
};

/// An SDL that is built already.
pub const Library = struct {
    /// The folder of its public headers, which holds `SDL3`. SDL 3.4 or a newer
    /// SDL 3 serves. An older one is refused as zplatform is compiled.
    headers: std.Build.LazyPath,
    /// The static or the shared library, linked with the C library. Null links
    /// neither: the program brings SDL's symbols some other way. A static one does
    /// not say which libraries of the system it needs: link those to the program as
    /// well.
    file: ?std.Build.LazyPath = null,
};

/// An SDL to compile, as `commonSdl` returns it.
pub const Source = sdl_build.Source;
/// A tree of SDL's sources, for `commonSdl`.
pub const Tree = sdl_build.Tree;
/// What every system shares of an SDL tree: the portable files and a
/// configuration with no system's drivers in it. A port adds its files, its
/// libraries and its keys to what this returns, and gives it to `add` as
/// `.source`. The port itself, and the kit it needs, stay in the build script
/// of whoever has the right to them.
pub const commonSdl = sdl_build.common;

/// A zplatform `add` made.
pub const Added = struct {
    /// The module `zplatform`. Every package of a program that uses it takes
    /// this one: two of them in a program are two sets of types.
    module: *std.Build.Module,
    /// The library `SDL3`, where one was compiled.
    library: ?*std.Build.Step.Compile,
    /// The C library of a target Zig has none for, as `zig libc` prints one.
    libc: ?std.Build.LazyPath,
    /// The folder of SDL's Java sources (`org/libsdl/app`), which an Android
    /// app's package is compiled with. Null for other targets, and for an SDL
    /// that is not the vendored one, whose own Java goes with it.
    java: ?std.Build.LazyPath,

    /// Gives `program` the import `zplatform`, and what its target needs to
    /// link it: on Android the NDK's C library, and the alignment of devices
    /// whose memory pages are 16 KB, for which LLVM's linker links it.
    pub fn addTo(added: Added, program: *std.Build.Step.Compile) void {
        program.root_module.addImport("zplatform", added.module);
        if (added.libc) |file| program.setLibCFile(file);
        if (program.rootModuleTarget().abi.isAndroid()) android.fit(program);
    }
};

/// zplatform for a program whose build needs to say more than a target: one for
/// Android, for a console, for Microsoft's GDK, or over an SDL of its own.
/// Called from a build script that has this package as a dependency:
///
///     const zplatform = @import("zplatform").add(b, .{ .target = target, .optimize = optimize });
///     zplatform.addTo(app);
pub fn add(b: *std.Build, options: Options) Added {
    const target = options.target;
    const android_target = target.result.abi.isAndroid();
    const package = b.dependencyFromBuildZig(@This(), .{ .target = target, .optimize = options.optimize });
    const p = package.builder;
    const ndk = if (android_target) options.android_ndk orelse android.findNdk(p) else null;
    const refused: ?[]const u8 = if (android_target and ndk == null) android.no_ndk else null;
    var added: Added = .{
        .module = undefined,
        .library = null,
        .libc = if (ndk) |folder| android.libcFile(p, folder, target.result) else null,
        .java = null,
    };
    switch (options.sdl) {
        .vendored => {
            const sdl = p.dependency("sdl", .{});
            if (android_target) added.java = android.java(sdl);
            // The module a plain dependency has, unless this one differs.
            if (options.android_ndk == null and !options.gdk) {
                added.module = package.module("zplatform");
                added.library = package.artifact("SDL3");
                return added;
            }
            var source = sdl_build.platform(p, sdl, target, options.optimize, .{ .ndk = options.android_ndk });
            if (options.gdk) source.refused = "the vendored SDL is not built for Microsoft's GDK: give `add` an SDL that is, as `sdl`";
            added.library = sdl_build.compile(p, source);
            added.module = handedIn(p, options, sdl_target.module(p, options.gdk));
        },
        .library => |library| {
            added.module = handedIn(p, options, sdl_target.over(p, library.headers, options.gdk, refused));
            if (library.file) |file| {
                added.module.addObjectFile(file);
                // Every SDL stands on the C library, and the file does not say
                // so: on a Mac it is there by itself, and nowhere else. HIDAPI's
                // Android half is C++ besides.
                added.module.link_libc = true;
                if (android_target) added.module.link_libcpp = true;
            }
        },
        .source => |given| {
            var source = given;
            // Without it Zig has no C library to compile a port's C with.
            if (source.libc == null) source.libc = added.libc else added.libc = source.libc;
            if (source.refused == null) source.refused = refused;
            added.library = sdl_build.compile(p, source);
            added.module = handedIn(p, options, sdl_target.over(p, source.headers, options.gdk, refused));
        },
    }
    if (added.library) |library| added.module.linkLibrary(library);
    sdl_build.addSystem(p, added.module, target, ndk);
    return added;
}

/// The headers and the export list of an SDL, for `checkAbi`.
pub const Headers = abi.Headers;

/// A step that compares every declaration of zplatform's raw layer with the
/// headers of an SDL of your own, as `target` reads them, and fails with the
/// first that differs or that its export list lacks. A newer SDL's version and
/// the functions only it has are no difference. It compiles, and links and runs
/// nothing. For a target Zig has no C headers for, name one that has them and
/// lays out C types the same way.
pub fn checkAbi(b: *std.Build, target: std.Build.ResolvedTarget, headers: Headers) *std.Build.Step {
    const p = b.dependencyFromBuildZig(@This(), .{ .target = target, .optimize = .debug }).builder;
    return &abi.addCheck(p, p, headers, target, .debug).declarations.step;
}

/// The module `zplatform` for `add`, without an SDL to link. `p` is this
/// package's builder.
fn handedIn(p: *std.Build, options: Options, told: *std.Build.Module) *std.Build.Module {
    return p.createModule(.{
        .root_source_file = p.path("src/zplatform.zig"),
        .target = options.target,
        .optimize = options.optimize,
        .imports = imports(p, options.target, options.optimize, told),
    });
}

/// What zplatform imports. `told` says what Zig's target does not.
fn imports(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, told: *std.Build.Module) []const std.Build.Module.Import {
    return b.graph.arena.dupe(std.Build.Module.Import, &.{
        .{ .name = "aegis", .module = b.dependency("aegis", .{ .target = target, .optimize = optimize }).module("aegis") },
        .{ .name = "sdl_target", .module = told },
    }) catch @panic("OOM");
}

/// The file to sign of `program`, which a build script links for an iOS device:
/// its segments are whole memory pages, as iOS wants them and Zig's linker does
/// not leave them. For any other target it is the program's file as linked.
/// It takes any program, one that does not use zplatform too:
///
///     b.getInstallStep().dependOn(&b.addInstallBinFile(@import("zplatform").wholePages(app), "app").step);
pub fn wholePages(program: *std.Build.Step.Compile) std.Build.LazyPath {
    return ios.wholePages(program.step.owner.dependencyFromBuildZig(@This(), .{}).builder, program);
}

/// zplatform's development, under preflight's gate: `bay test`, `bay ci`. The
/// package is reached as a dependency here, the way a consumer reaches it, so
/// the library and the module tested are the ones a consumer gets.
pub fn dev(b: *std.Build, tools: type) void {
    const given = b.standardTargetOptions(.{});
    // The suite for a Windows host's other ABI, a hosted job of its own
    // (ci/workflow.json). It stands in for `-Dtarget=x86_64-windows-msvc`,
    // which preflight 0.23 refuses in a job's `args`; as one of its `targets`
    // it would run this suite nightly, but also compile the target on Linux,
    // where nothing has the Windows SDK. Until a target can name the one
    // system that builds it, this is a string: preflight compiles each value
    // of a boolean or an enum option on Linux too.
    const suite_abi = b.option([]const u8, "suite-abi", "msvc: build and test for x86_64-windows-msvc, on a Windows host with the Windows SDK");
    if (suite_abi) |name| if (!std.mem.eql(u8, name, "msvc")) std.process.fatal("zplatform: -Dsuite-abi takes msvc alone, not {s}", .{name});
    const msvc = b.resolveTargetQuery(.{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .msvc });
    // The lint configures every hosted job on the host it runs on, so another
    // host configures its own target and the steps refuse to run (below).
    const refused = suite_abi != null and !hostBuilds(b, msvc.result);
    const target = if (suite_abi != null and !refused) msvc else given;
    const optimize = b.standardOptimizeOption(.{});
    // What `test` leaves to another hosted job, which runs it from the same
    // sources (docs/testing.md has each program and its jobs). A string for the
    // reason `suite-abi` is one.
    const suite = b.option([]const u8, "suite", "What the test step holds: whole (the default); landing, in which a Windows host's gnu build leaves the build's own tests to the msvc one; package, the package's tests and death tests, without the examples, the C smoke test and the build's own tests") orelse "whole";
    const landing = std.mem.eql(u8, suite, "landing");
    const package_alone = std.mem.eql(u8, suite, "package");
    if (!landing and !package_alone and !std.mem.eql(u8, suite, "whole")) std.process.fatal("zplatform: -Dsuite takes whole, landing or package, not {s}", .{suite});
    const preflight = tools.preflight;
    const package = b.dependency("zplatform", .{ .target = target, .optimize = optimize });
    const p = package.builder;
    const sdl = p.dependency("sdl", .{});

    const test_step = b.step("test", "Run zplatform's tests and the ABI check; in ReleaseSafe the C smoke test, and on Linux the checks no host changes (host-free)");
    // Checks whose result is the same on every host. One host's tests run them.
    const host_free = b.step("host-free", "Run the checks whose result no host changes: the tests analysed for the msvc ABI, the Linux configuration's probes, and what only Android, iOS and the GDK have");
    // ThreadSanitizer's run checks what it runs, and preflight refuses there a
    // test program of a target that has no ThreadSanitizer: the checks that are
    // only compiled for other targets are left to the plain runs.
    if (b.graph.host.result.os.tag == .linux and hostSystem(target) and !sanitizesThreads(b)) test_step.dependOn(host_free);

    // The tests of what builds and checks zplatform, none of which ships. They
    // are Debug in every mode, which compiles far sooner.
    const tool_tests = b.step("tool-tests", "Test the build's own programs: SDL's configuration on Linux and its headers and on Android, an iOS program's memory pages, an SDL from elsewhere, the header harvester, the ABI drift program, the msvc runtime check and the ledger's std names");
    if (!package_alone and !(landing and b.graph.host.result.os.tag == .windows and suite_abi == null)) test_step.dependOn(tool_tests);

    //=====================================================================
    // The package's tests, from src/tests.zig, against the library a
    // consumer links.
    //=====================================================================

    const tests = b.addTest(.{
        .name = "zplatform-tests",
        .root_module = testsModule(b, p, target, optimize),
    });
    tests.root_module.linkLibrary(package.artifact("SDL3"));
    sdl_build.linkSystem(p, tests, target);
    // The library and the module every program below links and imports.
    // preflight instruments the test programs' Zig and no more. Without SDL's
    // own C instrumented, ThreadSanitizer sees none of SDL's atomics and
    // spinlocks, and reports what they order as races.
    if (sanitizesThreads(b)) for ([_]*std.Build.Module{ package.artifact("SDL3").root_module, package.module("zplatform") }) |module| {
        module.sanitize_thread = true;
    };
    instrument(b, p, tests.root_module);
    if (canRun(b, target.result)) {
        const run_tests = b.addRunArtifact(tests);
        run_tests.setCwd(p.path("."));
        test_step.dependOn(&run_tests.step);
    } else dependOnLinked(test_step, tests);

    // On the msvc ABI, SDL and the program must share one C runtime
    // (ci/msvc_runtime.zig).
    const runtime_program = b.addExecutable(.{
        .name = "msvc-runtime",
        .root_module = b.createModule(.{
            .root_source_file = p.path("ci/msvc_runtime.zig"),
            .target = preflight.toolTarget(b),
            .optimize = .debug,
        }),
    });
    tool_tests.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "msvc-runtime-tests", .root_module = runtime_program.root_module })).step);
    if (target.result.os.tag == .windows and target.result.abi == .msvc) {
        const run = b.addRunArtifact(runtime_program);
        run.addArtifactArg2(package.artifact("SDL3"), .{});
        run.addArtifactArg2(tests, .{});
        run.expectExitCode(0);
        test_step.dependOn(&run.step);
    }

    // The thread checks' death tests: a program that runs each case in a
    // child of its own and judges how the child ended
    // (src/testing/thread_death.zig). The checks fire in Debug and
    // ReleaseSafe and are compiled out in ReleaseFast. This program and the
    // ones below are built in the mode the tests are, and say what each case
    // must do in it. The hosted tiers run the tests in all three modes.
    addDeathTest(b, p, package, test_step, "thread", target, optimize);

    // The caller-buffer contracts' death tests: a short buffer, a
    // rectangle outside its surface or texture, a vertex attribute short of
    // the vertices drawn, an async file or a tray used after its end, a sort
    // whose order contradicts itself, a file dialog's parent destroyed, with
    // the gamepad mapping reload's pin of SDL's own behaviour
    // (src/testing/buffer_death.zig). Those checks are aegis invariants, on
    // in every build, so each case must stop its child in all three modes,
    // each over zplatform built in that mode.
    addDeathTest(b, p, package, test_step, "buffer", target, optimize);

    // The thread and lock contracts' death tests: a thread waited for twice
    // or by itself, a lock destroyed under its holder, an initialisation
    // left unfinished, thread storage changed as SDL frees it
    // (src/testing/lock_death.zig). Those checks are aegis invariants, on in
    // every build, so the program runs in all three modes, each over
    // zplatform built in that mode.
    addDeathTest(b, p, package, test_step, "lock", target, optimize);

    // The GPU API's death tests (src/testing/gpu_death.zig): a bind past
    // its stage's slots, a uniform push past SDL's uniform buffer and a
    // shader or pipeline that counts past SDL's limits must stop the child
    // in all three modes, as invariants; a command buffer
    // used off its thread and a main-thread call off the main thread must
    // stop it where the thread checks are compiled in. Built in all three
    // modes, each over zplatform built in that mode.
    addDeathTest(b, p, package, test_step, "gpu", target, optimize);

    // The device-stream misuse checks: each way of changing the binding of
    // a stream from `audio.openDeviceStream` must fail to compile, with the
    // error that says why. Each case is a file of its own in
    // src/testing/device_stream_misuse/, whose compile passes only when it
    // fails so.
    for (device_stream_misuse) |misuse| {
        const check = b.addObject(.{
            .name = b.fmt("device-stream-misuse-{s}", .{misuse.case}),
            .root_module = b.createModule(.{
                .root_source_file = p.path(b.fmt("src/testing/device_stream_misuse/{s}.zig", .{misuse.case})),
                .target = target,
                .optimize = optimize,
                .imports = &.{.{ .name = "zplatform", .module = package.module("zplatform") }},
            }),
        });
        check.expect_errors = .{ .contains = misuse.@"error" };
        host_free.dependOn(&check.step);
    }

    // The platform misuse checks: a call to a function that only Android,
    // only iOS or only the GDK has must fail to compile for this target, with
    // the error that says where it exists. Each case is a file of its own in
    // src/testing/platform_misuse/. A build for iOS leaves out iOS's own.
    for (platform_misuse) |misuse| {
        if (std.mem.eql(u8, misuse.case, @tagName(target.result.os.tag))) continue;
        const check = b.addObject(.{
            .name = b.fmt("platform-misuse-{s}", .{misuse.case}),
            .root_module = b.createModule(.{
                .root_source_file = p.path(b.fmt("src/testing/platform_misuse/{s}.zig", .{misuse.case})),
                .target = target,
                .optimize = optimize,
                .imports = &.{.{ .name = "zplatform", .module = package.module("zplatform") }},
            }),
        });
        check.expect_errors = .{ .contains = misuse.@"error" };
        host_free.dependOn(&check.step);
    }

    // The D3D12 proof on WARP: SDL's Direct3D 12 GPU backend creates a
    // device on a GPU-less Windows machine's only adapter and clears,
    // downloads and checks a texture (src/testing/gpu_warp.zig). It is a
    // step of its own, run by the release tier's Windows job, since only a
    // Windows host runs it; elsewhere the step compiles it. Its output is
    // the stdio of the job, so the adapter SDL picked is in the log.
    const gpu_warp = b.addExecutable(.{
        .name = "gpu-warp",
        .root_module = b.createModule(.{
            .root_source_file = p.path("src/testing/gpu_warp.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "zplatform", .module = package.module("zplatform") }},
        }),
    });
    sdl_build.linkSystem(p, gpu_warp, target);
    const gpu_warp_step = b.step("gpu-warp", "Prove SDL's D3D12 GPU backend renders on the adapter a Windows host has, WARP on a GPU-less runner (compile only off Windows)");
    if (target.result.os.tag == .windows and canRun(b, target.result)) {
        const run = b.addRunArtifact(gpu_warp);
        run.stdio = .inherit;
        gpu_warp_step.dependOn(&run.step);
    } else dependOnLinked(gpu_warp_step, gpu_warp);

    // The Vulkan proof: the GPU and Vulkan tests once more, on SDL's Vulkan
    // GPU backend over SwiftShader, Google's software Vulkan driver, from a
    // pinned Chrome for Testing archive. Nothing may skip there
    // (src/testing/vulkan_proof.zig). The archives are over 100 MB each, so
    // they are lazy development dependencies: -Dvulkan-driver=swiftshader
    // fetches the target's one, and nothing else fetches any. A path runs the
    // proof on a driver already on this machine, and fetches nothing. Where no
    // archive is pinned, or the host cannot run the target, it is compiled.
    const vulkan_step = b.step("gpu-vulkan", "Prove SDL's Vulkan GPU backend on a software driver (needs -Dvulkan-driver)");
    if (b.option([]const u8, "vulkan-driver", "The Vulkan driver of the gpu-vulkan step: 'swiftshader' fetches the pinned one, anything else is a driver's absolute path")) |driver| {
        const proof = b.addTest(.{
            .name = "zplatform-vulkan-proof",
            .root_module = tests.root_module,
            .filters = &.{ "gpu_test.", "vulkan_test." },
        });
        const library: error{ NotPinned, LazyDependencyNeeded }!std.Build.LazyPath =
            if (std.mem.eql(u8, driver, "swiftshader")) swiftShader(b, target.result) else b.graph.cwdRelativePath(driver);
        if (library) |path| if (canRun(b, target.result)) {
            const run = b.addRunArtifact(proof);
            run.setCwd(p.path("."));
            run.addFileArg2(path, .{ .prefix = "--preflight-env=ZPLATFORM_VULKAN_PROOF=" });
            vulkan_step.dependOn(&run.step);
            // A test run as the others are, by preflight's runner, which
            // takes `--preflight-env`.
            test_step.dependOn(&run.step);
        } else dependOnLinked(vulkan_step, proof) else |e| switch (e) {
            error.NotPinned => dependOnLinked(vulkan_step, proof),
            // Zig fetches the archive, then configures the build again.
            error.LazyDependencyNeeded => {},
        }
    } else vulkan_step.dependOn(&b.addFail("the Vulkan proof needs a driver: run this step with -Dvulkan-driver=swiftshader or -Dvulkan-driver=<path>").step);

    //=====================================================================
    // The examples: the README's code, each block a region of one of them
    // (preflight's snippets check holds the two the same). Each runs on
    // SDL's dummy video and audio drivers and the software renderer, and
    // exits on its own; where the host cannot run the target, it is
    // compiled.
    //=====================================================================

    const examples_step = b.step("examples", "Build the README's examples and run them on the dummy drivers");
    for (examples) |name| {
        const example = b.addExecutable(.{
            .name = b.fmt("example-{s}", .{name}),
            .root_module = b.createModule(.{
                .root_source_file = p.path(b.fmt("examples/{s}.zig", .{name})),
                .target = target,
                .optimize = optimize,
                .imports = &.{.{ .name = "zplatform", .module = package.module("zplatform") }},
            }),
        });
        sdl_build.linkSystem(p, example, target);
        instrument(b, p, example.root_module);
        if (canRun(b, target.result)) {
            const run = b.addRunArtifact(example);
            run.setEnvironmentVariable("SDL_VIDEO_DRIVER", "dummy");
            run.setEnvironmentVariable("SDL_AUDIO_DRIVER", "dummy");
            run.setEnvironmentVariable("SDL_RENDER_DRIVER", "software");
            run.expectExitCode(0);
            examples_step.dependOn(&run.step);
        } else dependOnLinked(examples_step, example);
    }
    if (!package_alone) test_step.dependOn(examples_step);

    //=====================================================================
    // The ABI check: run for the target, and where the target is the
    // host's own system, compiled for every other target this host
    // builds.
    // Every declaration is compared at compile time, so for those the compile
    // is the check; only the macros run.
    //=====================================================================

    const abi_step = b.step("abi", "Check zplatform.c against SDL's header (run natively, compiled for the other targets this host builds)");
    // The tests take it in Debug alone because the ABI does not depend on the
    // mode, and for no other reason: `zig build abi` passes in every mode. The one
    // thing in SDL's headers that does depend on it is SDL_ASSERT_LEVEL, which
    // the raw layer leaves out. A target that has no owner (`abiOwner`) is
    // checked wherever the tests are built for it.
    const both: []const *std.Build.Step = &.{ abi_step, test_step };
    const own = optimize == .debug and (hostSystem(target) or !isListed(target.result));
    addAbi(b, p, sdl, if (own) both else both[0..1], target, optimize);
    const no_android = addNoAndroid(b, p);
    if (hostSystem(target)) for (package_targets) |query| {
        const other = b.resolveTargetQuery(query);
        const mine = optimize == .debug and abiOwner(other.result) == b.graph.host.result.os.tag and !sanitizesThreads(b);
        if (other.result.abi.isAndroid()) if (no_android) |step| {
            for (if (mine) both else both[0..1]) |asked| asked.dependOn(step);
        };
        if (!hostBuilds(b, other.result) or sameTriple(other.result, target.result)) continue;
        addAbi(b, p, sdl, if (mine) both else both[0..1], other, optimize);
    };
    // What only Android, iOS and the GDK have: the declarations against SDL's
    // header read as each of them reads it, and the wrappers compiled for
    // each. Compiled alone, on any host, so also where iOS is not built.
    if (hostSystem(target)) for (abi.platforms) |platform| {
        const check = abi.addPlatformCheck(b, p, .of(sdl), platform, optimize);
        for ([_]*std.Build.Step{ abi_step, host_free }) |step| {
            step.dependOn(&check.declarations.step);
            step.dependOn(&check.calls.step);
        }
    };

    // The tests analysed for the msvc ABI, where every C enum is signed. Only a
    // Windows host links them; the analysis needs no SDK, emits nothing and
    // takes a second.
    host_free.dependOn(&b.addTest(.{ .name = "msvc-analysis", .root_module = testsModule(b, p, msvc, optimize) }).step);

    // The ABI check's proof: each kind of drift it must refuse, made in a
    // scratch copy of the sources, refused with the declaration's name
    // (ci/abi_drift.zig). It builds the check once per mutation, so it is a
    // step of its own, which the nightly tier runs, and runs on the host.
    const drift_program = b.addExecutable(.{
        .name = "abi-drift",
        .root_module = b.createModule(.{
            .root_source_file = p.path("ci/abi_drift.zig"),
            .target = preflight.toolTarget(b),
            .optimize = .debug,
        }),
    });
    const drift_inputs = abi.inputs(b, p, .of(sdl), b.graph.host, optimize, null);
    const drift = b.addRunArtifact(drift_program);
    drift.addArg(b.graph.zig_exe);
    drift.addDirectoryArg2(p.path("."), .{});
    drift.addDirectoryArg2(sdl.path("."), .{});
    drift.addFileArg(drift_inputs.header);
    drift.addFileArg(drift_inputs.lists);
    drift.addFileArg(p.dependency("aegis", .{ .target = b.graph.host, .optimize = optimize }).module("aegis").root_source_file.?);
    drift.addFileArg(sdl_target.module(p, false).root_source_file.?);
    drift.setCwd(b.tmpPath());
    drift.has_side_effects = true;
    drift.expectExitCode(0);
    b.step("abi-drift", "Prove the ABI check refuses each kind of drift: one build of the check per mutation, on the host").dependOn(&drift.step);
    tool_tests.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "abi-drift-tests", .root_module = drift_program.root_module })).step);

    //=====================================================================
    // The C smoke test: a C program over SDL's own API, against a second
    // SDL built with Zig's C sanitizer on. Both are Debug in every mode: the
    // sanitizer checks the same there, and an optimized SDL takes longer to
    // compile. Compiled only where the host cannot run the target.
    //=====================================================================

    const smoke_lib = sdl_build.library(p, sdl, target, .debug, .{ .sanitize_c = .full });
    const smoke = b.addExecutable(.{
        .name = "smoke",
        .root_module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = true }),
    });
    smoke.root_module.addCSourceFile(.{ .file = p.path("tests/smoke.c"), .flags = sdl_build.withSysroot(p, sdl_build.appleSdk(p, target.result), &.{ "-Wall", "-Wextra" }) });
    smoke.root_module.linkLibrary(smoke_lib);
    sdl_build.linkSystem(p, smoke, target);
    // SDL's sanitized C calls the UBSan runtime, which Zig links only into a
    // sanitized compilation; this C-only executable has to ask for it.
    smoke.bundle_ubsan_rt = true;
    const smoke_step = b.step("smoke", "Build SDL with the C sanitizer and run a C smoke test (compile only for a target this host cannot run)");
    if (canRun(b, target.result)) {
        const run = b.addRunArtifact(smoke);
        run.expectExitCode(0);
        smoke_step.dependOn(&run.step);
    } else dependOnLinked(smoke_step, smoke);
    // It builds all of SDL a second time, so the tests take it in ReleaseSafe,
    // which the release tier runs on every host.
    if (optimize == .safe and !package_alone) test_step.dependOn(smoke_step);

    // What only an SDK or the NDK builds is linked by the release tier on the
    // host that has one: a Mac an example for the other macOS architecture and,
    // with Xcode, for an iOS device and the simulator, and a Linux host with an
    // NDK one for Android. Linked, as a library alone does not show a symbol the
    // system lacks. Each of Apple's compiles all of SDL again, so on Apple
    // silicon they are a step, and a hosted job, of their own
    // (ci/workflow.json). An Intel Mac has them among its tests, and in Debug,
    // as it is slower: what it shows is that an Intel Mac builds them. `zig
    // build sdks` links in any mode all that this host builds.
    const sdks_step = b.step("sdks", "Link an example for the other macOS architecture, for iOS and for Android, where this host has their SDKs");
    const apple_step = b.step("apple-links", "Link an example for the other macOS architecture and for iOS, on a Mac with Xcode");
    // By its own name each is asked for, so there a host that cannot fails.
    const android_step = b.step("android", "Link an example for Android on aarch64 and x86_64, with Google's NDK");
    if (no_android != null) android_step.dependOn(&b.addFail("zplatform: " ++ android.no_ndk).step);
    if (hostSystem(target)) for (package_targets) |query| {
        const other = b.resolveTargetQuery(query);
        const to_android = other.result.abi.isAndroid();
        if (!other.result.os.tag.isDarwin() and !to_android) continue;
        const intel = b.graph.host.result.cpu.arch == .x86_64;
        const mine = optimize == .safe and abiOwner(other.result) == b.graph.host.result.os.tag and (to_android or intel);
        const steps: []const *std.Build.Step = if (to_android) &.{ sdks_step, test_step } else &.{ sdks_step, apple_step, test_step };
        const asking = if (mine) steps else steps[0 .. steps.len - 1];
        if (to_android) if (no_android) |step| {
            for (asking) |asked| asked.dependOn(step);
        };
        if (!to_android and !hostBuilds(b, other.result)) apple_step.dependOn(hostRefusal(b, b.fmt("zplatform: this host does not link for {t}-{t}: that takes a Mac with Xcode", .{ other.result.cpu.arch, other.result.os.tag })));
        if (!hostBuilds(b, other.result) or sameTriple(other.result, target.result)) continue;
        const mode: std.lang.Optimize = if (intel and !to_android) .debug else optimize;
        const name = b.fmt("callbacks-{t}-{t}-{t}", .{ other.result.cpu.arch, other.result.os.tag, other.result.abi });
        const root = b.createModule(.{ .root_source_file = p.path("examples/callbacks.zig"), .target = other, .optimize = mode });
        const example = if (to_android)
            b.addLibrary(.{ .name = name, .linkage = .dynamic, .root_module = root })
        else
            b.addExecutable(.{ .name = name, .root_module = root });
        // A shared library may leave symbols to its loader. Android's has no
        // others than those of the libraries it names.
        if (to_android) example.link_z_defs = true;
        add(b, .{ .target = other, .optimize = mode }).addTo(example);
        if (to_android) {
            android.checkPages(p, example, android_step);
            // A port's C takes the NDK's C library from `add`, as it names none.
            const port = add(b, .{ .target = other, .optimize = mode, .sdl = .{ .source = portSdl(p, sdl, other, mode) } });
            dependOnLinked(android_step, port.library.?);
            // An SDL that is built already: this package's own, as another's.
            const built = b.addLibrary(.{ .name = b.fmt("given-{s}", .{name}), .linkage = .dynamic, .root_module = b.createModule(.{
                .root_source_file = p.path("examples/callbacks.zig"),
                .target = other,
                .optimize = mode,
            }) });
            built.link_z_defs = true;
            const lib = b.dependency("zplatform", .{ .target = other, .optimize = mode }).artifact("SDL3");
            add(b, .{ .target = other, .optimize = mode, .sdl = .{ .library = .{
                .headers = sdl.path("include"),
                .file = lib.getEmittedBin(),
            } } }).addTo(built);
            linkAsSdl(built.root_module, lib.root_module);
            dependOnLinked(android_step, built);
        }
        for (asking) |step| {
            if (ios.isDevice(other.result))
                ios.checkPages(p, example, step)
            else if (to_android)
                android.checkPages(p, example, step)
            else
                dependOnLinked(step, example);
        }
    };

    //=====================================================================
    // The build's own tests: SDL's configuration on Linux and the system
    // headers configured for it, on any host, and the harvester behind the
    // coverage check.
    //=====================================================================

    // What build/linux/config.zig says each Linux target has, compiled and
    // linked for it, and the configured headers with it.
    const probes_step = b.step("linux-probes", "Build the probes of SDL's Linux configuration for every Linux target");
    probes.add(b, probes_step, sdl, linux.addHeaders, p);
    host_free.dependOn(probes_step);

    // The table against SDL's CMake files, the headers against the upstream
    // files they are made from, and those files against their recorded hashes.
    const linux_target = b.resolveTargetQuery(.{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .gnu });
    const configured = linux.configuredHeaders(p, sdl, linux_target);
    const protocols = linux.protocolFiles(p, sdl, linux_target);
    for ([_][]const u8{ "config", "configured", "third_party" }) |name| {
        const run = b.addRunArtifact(b.addTest(.{
            .name = b.fmt("linux-{s}", .{name}),
            .root_module = b.createModule(.{
                .root_source_file = p.path(b.fmt("build/linux/{s}_test.zig", .{name})),
                .target = preflight.toolTarget(b),
                .optimize = .debug,
            }),
        }));
        run.setCwd(p.path("."));
        run.addDirectoryArg2(configured, .{ .prefix = "--preflight-env=ZPLATFORM_LINUX_CONFIGURED=" });
        run.addDirectoryArg2(protocols, .{ .prefix = "--preflight-env=ZPLATFORM_LINUX_PROTOCOLS=" });
        run.addDirectoryArg2(sdl.path("."), .{ .prefix = "--preflight-env=ZPLATFORM_SDL=" });
        // They read third_party/, the pins and the page from the tree, which
        // the build does not see.
        run.has_side_effects = true;
        // Not one host's alone: a file may come out otherwise on another.
        tool_tests.dependOn(&run.step);
    }
    // Android's half, as far as it goes without the NDK: the configuration
    // for the lowest API level and the newest, and what reads an NDK's folder.
    for ([_][]const u8{ "config_test", "libc_file", "ndk_version", "pages", "absence" }) |name| {
        const run = b.addRunArtifact(b.addTest(.{
            .name = b.fmt("android-{s}", .{name}),
            .root_module = b.createModule(.{
                .root_source_file = p.path(b.fmt("build/android/{s}.zig", .{name})),
                .target = preflight.toolTarget(b),
                .optimize = .debug,
            }),
        }));
        for ([_]u32{ 21, 36 }) |level| {
            const android_target = b.resolveTargetQuery(.{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .android, .android_api_level = level });
            run.addDirectoryArg2(sdl_build.androidConfig(p, sdl, android_target), .{ .prefix = b.fmt("--preflight-env=ZPLATFORM_ANDROID_{d}=", .{level}) });
        }
        run.addDirectoryArg2(sdl.path("."), .{ .prefix = "--preflight-env=ZPLATFORM_SDL=" });
        tool_tests.dependOn(&run.step);
    }
    addNoNdkTest(b, p, tool_tests);
    tool_tests.dependOn(&b.addRunArtifact(b.addTest(.{
        .name = "sdl-headers",
        .root_module = b.createModule(.{
            .root_source_file = p.path("build/headers.zig"),
            .target = preflight.toolTarget(b),
            .optimize = .debug,
        }),
    })).step);
    // `add` over an SDL from elsewhere, in both its shapes, which no target of
    // this package's takes: one that is built already, and one to compile. The
    // first is the package's own library handed in as if it were another's,
    // under the consumer's program.
    if (hostSystem(target)) {
        const shapes = [_]struct { name: []const u8, program: []const u8, sdl: Sdl }{
            .{ .name = "library", .program = "ci/consumer.zig", .sdl = .{ .library = .{
                .headers = sdl.path("include"),
                .file = package.artifact("SDL3").getEmittedBin(),
            } } },
            .{ .name = "source", .program = "ci/given_sdl.zig", .sdl = .{ .source = portSdl(p, sdl, target, optimize) } },
        };
        for (shapes) |given_sdl| {
            const program = b.addExecutable(.{
                .name = b.fmt("given-{s}", .{given_sdl.name}),
                .root_module = b.createModule(.{ .root_source_file = p.path(given_sdl.program), .target = target, .optimize = optimize }),
            });
            add(b, .{ .target = target, .optimize = optimize, .sdl = given_sdl.sdl }).addTo(program);
            // A library that is built already does not say what it links, so the
            // program names it: here what this package's own says.
            if (given_sdl.sdl == .library) {
                linkAsSdl(program.root_module, package.artifact("SDL3").root_module);
                // It is the SDL that ThreadSanitizer's run instruments.
                instrument(b, p, program.root_module);
            }
            const run = b.addRunArtifact(program);
            run.expectExitCode(0);
            tool_tests.dependOn(&run.step);
        }
        // Both again for the systems that any host links for, with the small SDL:
        // what a host has by itself hides what is not said. Each names its
        // target, so no host changes the result.
        for ([_]std.Target.Query{
            .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .gnu },
            .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .musl },
            .{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .gnu },
        }) |query| {
            const other = b.resolveTargetQuery(query);
            const port = portSdl(p, sdl, other, optimize);
            for ([_]Sdl{
                .{ .library = .{ .headers = sdl.path("include"), .file = sdl_build.compile(p, port).getEmittedBin() } },
                .{ .source = portSdl(p, sdl, other, optimize) },
            }) |given_sdl| {
                const program = b.addExecutable(.{
                    .name = b.fmt("given-{t}-{t}-{t}", .{ given_sdl, query.os_tag.?, query.abi.? }),
                    .root_module = b.createModule(.{ .root_source_file = p.path("ci/given_sdl.zig"), .target = other, .optimize = optimize }),
                });
                add(b, .{ .target = other, .optimize = optimize, .sdl = given_sdl }).addTo(program);
                dependOnLinked(host_free, program);
            }
        }
    }

    const page = b.addRunArtifact(b.addExecutable(.{
        .name = "linux-config",
        .root_module = b.createModule(.{ .root_source_file = p.path("build/linux/page.zig"), .target = preflight.toolTarget(b) }),
    }));
    page.setCwd(p.path("."));
    page.addDirectoryArg2(sdl.path("."), .{});
    page.addArg("docs/linux-config.md");
    page.has_side_effects = true;
    b.step("linux-config", "Write docs/linux-config.md from build/linux/config.zig").dependOn(&page.step);

    const harvest_tests = b.addTest(.{
        .name = "harvest",
        .root_module = b.createModule(.{
            .root_source_file = p.path("tools/harvest.zig"),
            .target = preflight.toolTarget(b),
            .optimize = .debug,
        }),
    });
    tool_tests.dependOn(&b.addRunArtifact(harvest_tests).step);
    tool_tests.dependOn(&b.addRunArtifact(ios.pagesTests(p)).step);
    for (package_targets) |query| addSysrootTest(b, tool_tests, b.resolveTargetQuery(query).result);
    // The std names the ledger gives as replacements, looked up in std.
    const std_names = b.addTest(.{
        .name = "std-names",
        .root_module = b.createModule(.{
            .root_source_file = p.path("ci/std_names_test.zig"),
            .target = preflight.toolTarget(b),
            .optimize = .debug,
        }),
    });
    tool_tests.dependOn(&b.addRunArtifact(std_names).step);

    if (refused) {
        const fail = hostRefusal(b, "zplatform: -Dsuite-abi=msvc needs the Windows SDK, which only a Windows host has");
        for ([_]*std.Build.Step{ test_step, examples_step, abi_step, smoke_step, gpu_warp_step }) |step| step.dependOn(fail);
    }

    //=====================================================================
    // CI wiring
    //=====================================================================

    // Every function SDL exports is accounted for in ci/ledger.zon, against a
    // fresh harvest of the pinned SDL's headers.
    const coverage = preflight.addCheck(b, p, "check-coverage", "ci/coverage.zig");
    // No target of its own: the lint compiles the check for each system, and a
    // module of another one in it takes the compiler past 16 GB.
    coverage.root_module.addImport("harvest", b.createModule(.{ .root_source_file = p.path("tools/harvest.zig") }));
    // The tally by group, as the README's table: preflight's snippets check
    // runs this step and compares its output with the README's block.
    const coverage_table = b.addRunArtifact(coverage);
    coverage_table.addArg("--readme");
    coverage_table.setCwd(p.path("."));
    b.step("coverage-table", "Print the coverage tally by group, the README's table").dependOn(&coverage_table.step);
    // Every test begins with the test setup, so that none reaches SDL before
    // the memory seam and the headless drivers are in place.
    _ = preflight.addCheck(b, p, "check-test-setup", "ci/test_setup.zig");
    // The raw layer's enums have the integer the target's C compiler gives
    // them, also on the msvc ABI, which only a Windows host checks.
    _ = preflight.addCheck(b, p, "check-c-enums", "ci/c_enums.zig");
    // The build a consumer gets: the module and the library, fetching
    // nothing, a window, a frame and an event on the dummy driver
    // (ci/consumer.zig).
    preflight.addConsumerCheck(b, p, .{ .package = "zplatform", .program = p.path("ci/consumer.zig") });
    // preflight builds the consumer and stops there; the check also runs what
    // it built. The consumer's build is native, so the host always runs it.
    // Its project is preflight's, under the package's cache, and installs to
    // its own zig-out.
    if (b.top_level_steps.get("check-consumer")) |check| {
        const run = std.Build.Step.Run.create(b, "run consumer");
        run.addFileArg(p.path(b.fmt(".zig-cache/preflight-consumer/zig-out/bin/consumer{s}", .{b.graph.host.result.exeFileExt()})));
        run.expectExitCode(0);
        run.has_side_effects = true;
        const built = check.step.dependencies.items;
        for (built) |step| run.step.dependOn(step);
        check.step.dependOn(&run.step);
    }
    // There are no fuzz targets (docs/testing.md).
    // The benchmarks: the dynamic API's jump against SDL's implementation
    // called directly (docs/frame.md), over the package as a consumer gets it.
    preflight.addCi(b, p, .{
        .tests = test_step,
        .hardened = .{ .fuzz_step = null },
        .bench = .{
            .programs = &.{.{ .name = "dynapi", .source = "bench/dynapi.zig" }},
            .imports = preflight.Bench.importsFrom(benchImports),
            .target = target,
            .optimize = optimize,
        },
    });
}

/// What a benchmark imports in `optimize`: module `zplatform` as a consumer
/// gets it, over SDL built in the same mode.
fn benchImports(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) []const std.Build.Module.Import {
    const package = b.dependency("zplatform", .{ .target = target, .optimize = optimize });
    return b.allocator.dupe(std.Build.Module.Import, &.{.{ .name = "zplatform", .module = package.module("zplatform") }}) catch @panic("OOM");
}

/// The GPU tests' shaders for Vulkan (src/testing/shaders/), each compiled
/// by Zig's own SPIR-V backend and embedded by src/gpu_test.zig under its
/// name. SDL asks for Vulkan 1.0, which takes SPIR-V 1.0; the compute shader
/// is SPIR-V 1.3, for its storage buffer.
const spirv_shaders = [_]struct { name: []const u8, version: std.Target.spirv.Feature }{
    .{ .name = "triangle_vertex", .version = .v1_0 },
    .{ .name = "triangle_fragment", .version = .v1_0 },
    .{ .name = "compute", .version = .v1_3 },
};

fn addSpirvShaders(b: *std.Build, p: *std.Build, module: *std.Build.Module) void {
    for (spirv_shaders) |shader| {
        const object = b.addObject(.{
            .name = shader.name,
            .root_module = b.createModule(.{
                .root_source_file = p.path(b.fmt("src/testing/shaders/{s}.zig", .{shader.name})),
                .target = b.resolveTargetQuery(.{
                    .cpu_arch = .spirv32,
                    .os_tag = .vulkan,
                    .cpu_model = .{ .explicit = &std.Target.spirv.cpu.generic },
                    .cpu_features_add = std.Target.spirv.featureSet(&.{shader.version}),
                }),
                .optimize = .fast,
            }),
            // Zig 0.17.1 picks LLVM for an optimized build, and its LLVM
            // backend crashes on a shader.
            .use_llvm = false,
        });
        module.addAnonymousImport(b.fmt("{s}.spv", .{shader.name}), .{ .root_source_file = object.getEmittedBin() });
    }
}

/// SwiftShader's library for `target`, from the archive pinned for it.
/// None is pinned for macOS, which has Metal, and Chrome for Testing
/// publishes none for the other targets. The library exports
/// `vkGetInstanceProcAddr` itself, so SDL loads it directly: no Vulkan
/// loader, no driver manifest and no environment a loader would read.
fn swiftShader(b: *std.Build, target: std.Target) error{ NotPinned, LazyDependencyNeeded }!std.Build.LazyPath {
    const dependency: []const u8, const library: []const u8 = switch (target.os.tag) {
        .linux => switch (target.cpu.arch) {
            .x86_64 => .{ "swiftshader_linux_x64", "libvk_swiftshader.so" },
            .aarch64 => .{ "swiftshader_linux_arm64", "libvk_swiftshader.so" },
            else => return error.NotPinned,
        },
        .windows => if (target.cpu.arch == .x86_64) .{ "swiftshader_windows_x64", "vk_swiftshader.dll" } else return error.NotPinned,
        else => return error.NotPinned,
    };
    const archive = try b.dependencyLazy(dependency, .{});
    return archive.path(library);
}

/// The examples under examples/, by file name.
const examples = [_][]const u8{ "window", "callbacks", "text_input", "properties", "raw", "memory" };

/// The files of src/testing/device_stream_misuse/, each with the end of
/// the compile error it must fail with.
const device_stream_misuse = [_]struct { case: []const u8, @"error": []const u8 }{
    .{ .case = "unbind", .@"error" = ":?:?: error: zplatform.audio: a DeviceStream stays bound to its device for life, so it has no unbind " ++
        "(SDL would half unbind it, UPSTREAM.md); destroy it, which closes its device" },
    .{ .case = "bind_stream", .@"error" = wrong_stream },
    .{ .case = "bind_streams", .@"error" = wrong_stream },
    .{ .case = "unbind_streams", .@"error" = wrong_stream },
};

/// The error of a `*DeviceStream` given where a `*Stream` is taken.
const wrong_stream = ":?:?: error: expected type '*audio.StreamOf(.app)', found '*audio.StreamOf(.device)'";

/// The files of src/testing/platform_misuse/, each with the end of the
/// compile error it must fail with.
const platform_misuse = [_]struct { case: []const u8, @"error": []const u8 }{
    .{ .case = "android", .@"error" = ":?:?: error: zplatform.system: android.getActivity exists only on Android" },
    .{ .case = "ios", .@"error" = ":?:?: error: zplatform.system: ios.setEventPump exists only on iOS, tvOS and visionOS" },
    .{ .case = "gdk", .@"error" = ":?:?: error: zplatform.system: gdk.getTaskQueue exists only with Microsoft's GDK" },
};

/// The ABI check of `target` under each of `steps`: its declarations compiled, never
/// linked (`abi.Check`), and its macros run where the host runs the target,
/// linked otherwise.
fn addAbi(
    b: *std.Build,
    package: *std.Build,
    sdl: *std.Build.Dependency,
    steps: []const *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) void {
    const check = abi.addCheck(b, package, .of(sdl), target, optimize);
    const run: ?*std.Build.Step.Run = if (canRun(b, target.result)) b.addRunArtifact(check.macros) else null;
    for (steps) |step| {
        step.dependOn(&check.declarations.step);
        if (run) |r| step.dependOn(&r.step) else dependOnLinked(step, check.macros);
    }
}

/// The system whose hosts' tests check the ABI of `target`, so that the three
/// hosts of the hosted suites check each target once: a Mac and a Windows host
/// what only they build, a Windows host its own gnu target too, a Linux host
/// the rest. `zig build abi` checks all this host builds.
///
/// The tests check it in Debug alone. The landing tier runs them so on all three
/// hosts, and a release tag needs that tier green on its commit beside the
/// release tier, whose Windows and macOS suites are ReleaseSafe.
fn abiOwner(target: std.Target) std.Target.Os.Tag {
    return switch (target.os.tag) {
        .macos, .ios => .macos,
        .windows => if (target.abi == .msvc or target.cpu.arch == .x86_64) .windows else .linux,
        else => .linux,
    };
}

/// The tests, linked to no SDL yet.
fn testsModule(b: *std.Build, p: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Module {
    const module = b.createModule(.{
        .root_source_file = p.path("src/tests.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "aegis", .module = p.dependency("aegis", .{ .target = target, .optimize = optimize }).module("aegis") },
            .{ .name = "sdl_target", .module = sdl_target.module(p, false) },
            .{ .name = "shakedown", .module = b.dependency("shakedown", .{ .target = target, .optimize = optimize }).module("shakedown") },
        },
    });
    addSpirvShaders(b, p, module);
    return module;
}

/// An SDL as the owner of a port hands one in: one file of SDL's and one of its
/// own (ci/given_sdl.c).
fn portSdl(p: *std.Build, sdl: *std.Build.Dependency, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) Source {
    const port = commonSdl(p, target, optimize, .{
        .root = sdl.path(""),
        .revision = "a port's",
        .files = &.{"stdlib/SDL_crc32.c"},
    });
    port.config.addValue("SDL_THREADS_DISABLED", u1, 1);
    const flags = sdl_build.withSysroot(p, sdl_build.appleSdk(p, target.result), &.{ "-Wall", "-Wextra", "-Werror" });
    port.module.addCSourceFile(.{ .file = p.path("ci/given_sdl.c"), .flags = flags });
    return port;
}

/// A program that runs each of its cases in a child of its own and judges how
/// the child ended: src/testing/<name>_death.zig, run in `step`, or linked
/// where the host cannot run the target.
fn addDeathTest(
    b: *std.Build,
    p: *std.Build,
    package: *std.Build.Dependency,
    step: *std.Build.Step,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) void {
    const program = b.addExecutable(.{
        .name = b.fmt("{s}-death", .{name}),
        .root_module = b.createModule(.{
            .root_source_file = p.path(b.fmt("src/testing/{s}_death.zig", .{name})),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "zplatform", .module = package.module("zplatform") }},
        }),
    });
    instrument(b, p, program.root_module);
    sdl_build.linkSystem(p, program, target);
    if (canRun(b, target.result)) {
        const run = b.addRunArtifact(program);
        run.expectExitCode(0);
        step.dependOn(&run.step);
    } else dependOnLinked(step, program);
}

/// Whether this build is ThreadSanitizer's run of the tests (`zig build
/// hardened-tsan`), which preflight makes with an option it declares in
/// `addCi`, after the steps are made.
fn sanitizesThreads(b: *std.Build) bool {
    return switch (b.user_input_options.get("ci-tsan") orelse return false) {
        .scalar => |given| std.mem.eql(u8, given, "true"),
        else => false,
    };
}

/// In ThreadSanitizer's run, instruments a program's own module and gives the
/// program the reports it leaves out (src/testing/thread_sanitizer.c).
fn instrument(b: *std.Build, p: *std.Build, program: *std.Build.Module) void {
    if (!sanitizesThreads(b)) return;
    program.sanitize_thread = true;
    program.link_libc = true;
    program.addCSourceFile(.{ .file = p.path("src/testing/thread_sanitizer.c"), .flags = &.{ "-Wall", "-Wextra" } });
}

/// Links to `program` the system's libraries and frameworks that `sdl` links.
fn linkAsSdl(program: *std.Build.Module, sdl: *std.Build.Module) void {
    for (sdl.frameworks.keys(), sdl.frameworks.values()) |name, options| program.linkFramework(name, options);
    for (sdl.link_objects.items) |object| switch (object) {
        .system_lib => |library| program.linkSystemLibrary(library.name, .{ .use_pkg_config = library.use_pkg_config }),
        else => {},
    };
}

/// What stands in for the checks of Android where no NDK is found, or null where
/// one is (`build/android/absence.zig`).
fn addNoAndroid(b: *std.Build, p: *std.Build) ?*std.Build.Step {
    const why = "zplatform: not checked for Android: no example is linked, and SDL's header is not compared as Android reads it. " ++ android.no_ndk;
    switch (android.onThisHost(b)) {
        .check => return null,
        .fail => return &b.addFail(why).step,
        .say => {},
    }
    const run = b.addRunArtifact(b.addExecutable(.{
        .name = "left-out",
        .root_module = b.createModule(.{ .root_source_file = p.path("ci/left_out.zig"), .target = b.graph.host, .optimize = .debug }),
    }));
    run.addArg(why);
    run.has_side_effects = true;
    return &run.step;
}

/// Builds the package for Android in an environment that names no NDK: it is
/// refused, with every place that was looked at.
fn addNoNdkTest(b: *std.Build, p: *std.Build, step: *std.Build.Step) void {
    const run = b.addSystemCommand(&.{ b.graph.zig_exe, "build", "-Dtarget=aarch64-linux-android", "--cache-dir" });
    run.setName("android without an NDK");
    _ = run.addOutputDirectoryArg2("cache", .{});
    run.setCwd(p.path("."));
    for ([_][]const u8{ "ANDROID_NDK_HOME", "ANDROID_NDK_ROOT", "ANDROID_HOME", "ANDROID_SDK_ROOT" }) |name| run.removeEnvironmentVariable(name);
    run.expectExitCode(1);
    run.expectStdErrMatch("zplatform: " ++ android.no_ndk);
    // It reads the build's own files, which this build does not see.
    run.has_side_effects = true;
    step.dependOn(&run.step);
}

/// For a target of Apple's, compiles a C file as SDL's are while `SDKROOT` names
/// the SDK of another system, as it does under Xcode and on many a CI machine.
/// Nothing is tested where either SDK is missing.
fn addSysrootTest(b: *std.Build, step: *std.Build.Step, target: std.Target) void {
    const sdk = sdl_build.appleSdk(b, target) orelse return;
    const other: std.Target.Query = .{ .cpu_arch = .aarch64, .os_tag = if (target.os.tag == .macos) .ios else .macos };
    const wrong = sdl_build.appleSdk(b, b.resolveTargetQuery(other).result) orelse return;
    const run = b.addSystemCommand(&.{ b.graph.zig_exe, "build-obj", "-fno-emit-bin", "-target" });
    run.setName(b.fmt("sysroot {t}-{t}-{t}", .{ target.cpu.arch, target.os.tag, target.abi }));
    run.addArg(target.zigTriple(b.allocator) catch @panic("OOM"));
    run.addArg("--cache-dir");
    _ = run.addOutputDirectoryArg2("cache", .{});
    run.addArg("-cflags");
    run.addArgs(sdl_build.withSysroot(b, sdk, &.{"-Werror"}));
    run.addArg("--");
    run.addFileArg2(b.addWriteFiles().add("sysroot.c", "int zplatform_sysroot;\n"), .{});
    run.setEnvironmentVariable("SDKROOT", wrong);
    run.expectExitCode(0);
    step.dependOn(&run.step);
}

/// The targets this package builds for (docs/design.md §2).
const package_targets = [_]std.Target.Query{
    .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .gnu },
    .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .gnu },
    .{ .cpu_arch = .aarch64, .os_tag = .macos },
    .{ .cpu_arch = .x86_64, .os_tag = .macos },
    .{ .cpu_arch = .aarch64, .os_tag = .ios },
    .{ .cpu_arch = .aarch64, .os_tag = .ios, .abi = .simulator },
    .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .android },
    .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .android },
    .{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .gnu },
    .{ .cpu_arch = .aarch64, .os_tag = .windows, .abi = .gnu },
    .{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .msvc },
};

/// A step that fails with `message` as this host cannot do what it stands for. preflight's
/// lint knows it by its name, and reports it for no job of another system.
fn hostRefusal(b: *std.Build, message: []const u8) *std.Build.Step {
    const fail = b.addFail(message);
    fail.step.name = "preflight: refused on this host";
    return &fail.step;
}

/// Whether this host builds `target`: a macOS target needs Apple's SDK and an
/// msvc one the Windows SDK, each only on its own system (build/sdl.zig). An
/// iOS target needs the SDK that comes with Xcode, which a Mac may lack, and an
/// Android target Google's NDK, which any host may have.
fn hostBuilds(b: *std.Build, target: std.Target) bool {
    const host = b.graph.host.result.os.tag;
    if (target.os.tag == .macos) return host == .macos;
    if (target.os.tag == .ios) return sdl_build.appleSdk(b, target) != null;
    if (target.os.tag == .windows and target.abi == .msvc) return host == .windows;
    if (target.abi.isAndroid()) return android.findNdk(b) != null;
    return true;
}

/// Whether `target` is the host's own system: no CPU architecture, OS or ABI
/// given, whatever CPU model (hosted suites name one with `-Dcpu`).
fn hostSystem(target: std.Build.ResolvedTarget) bool {
    return target.query.cpu_arch == null and target.query.os_tag == null and target.query.abi == null;
}

/// Whether `target` is one of `package_targets`.
fn isListed(target: std.Target) bool {
    for (package_targets) |query| {
        if (query.cpu_arch.? == target.cpu.arch and query.os_tag.? == target.os.tag and (query.abi orelse target.abi) == target.abi) return true;
    }
    return false;
}

fn sameTriple(x: std.Target, y: std.Target) bool {
    return x.cpu.arch == y.cpu.arch and x.os.tag == y.os.tag and x.abi == y.abi;
}

/// Makes `step` build `program` for a target this host cannot run, down to the
/// linked file. Zig builds a program whose file nothing asks for without
/// linking it (`-fno-emit-bin`), and a symbol the link cannot find then fails
/// first on the target's own host.
fn dependOnLinked(step: *std.Build.Step, program: *std.Build.Step.Compile) void {
    _ = program.getEmittedBin();
    step.dependOn(&program.step);
}

/// Whether this host runs `target`: the host's OS and CPU. Android is Linux to
/// Zig, and its programs need Android's C library.
fn canRun(b: *std.Build, target: std.Target) bool {
    const host = b.graph.host.result;
    return target.os.tag == host.os.tag and target.cpu.arch == host.cpu.arch and target.abi.isAndroid() == host.abi.isAndroid();
}
