//! SDL 3.4.22 compiled from source: one configuration per target, with every
//! driver SDL supports on that target, and no options.
//!
//! The source lists and the values of SDL_build_config.h come from SDL's own
//! CMake build (CMakeLists.txt, cmake/sdlchecks.cmake,
//! cmake/sdlcompilers.cmake). Each table was checked against what SDL
//! 3.4.22's CMake configure produces with its defaults for that target:
//! macOS with Xcode's SDK, and Windows with the mingw-w64 headers Zig ships,
//! for x86_64 and aarch64; iOS with Xcode's SDKs, for an arm64 device and an
//! arm64 simulator, which come out the same. The one CMake option that differs
//! is SDL_HIDAPI_LIBUSB, which is off (see below).
//!
//! Left out, and why
//! =================
//!
//! Windows, gnu ABI (the mingw-w64 headers Zig 0.17.1 ships):
//! - GameInput joystick and keyboard/mouse (SDL_JOYSTICK_GAMEINPUT,
//!   src/joystick/gdk/SDL_gameinputjoystick.cpp): needs `gameinput.h`, which
//!   mingw-w64 does not ship. The two GameInput files that SDL always lists
//!   for Windows (core/windows/SDL_gameinput.cpp,
//!   video/windows/SDL_windowsgameinput.cpp) are still compiled, as CMake
//!   does. Without HAVE_GAMEINPUT_H they are empty.
//! - Windows.Gaming.Input joystick (SDL_JOYSTICK_WGI): needs
//!   `windows.gaming.input.h`, which mingw-w64 does not ship.
//!   joystick/windows/SDL_windows_gaming_input.c is still compiled, as CMake
//!   does, and is empty.
//!
//! Windows, msvc ABI (it needs a Windows host with the Windows SDK):
//! - GameInput: `gameinput.h` comes from Microsoft's GameInput package, not
//!   from the Windows SDK, so it is left out as on gnu.
//!
//! Every target:
//! - libusb backend of HIDAPI (SDL_HIDAPI_LIBUSB): needs `libusb.h`. That
//!   header is not in Apple's SDK or in mingw-w64. HIDAPI itself is compiled,
//!   on its native backend (IOKit on macOS, CoreBluetooth on iOS, hid.dll on
//!   Windows).
//!   misc/SDL_libusb.c is compiled, as on every CMake build. Without
//!   HAVE_LIBUSB it is a stub.
//! - OpenVR video driver (SDL_VIDEO_DRIVER_OPENVR): SDL's CMake has it off
//!   by default (`set_option(SDL_OPENVR ... OFF)`). It is an opt-in driver
//!   that renders into an OpenVR overlay, and on macOS it also needs EGL.
//! - Direct3D 11 GPU backend (SDL_GPU_D3D11): SDL 3.4.22 has no such
//!   backend. The key is in the template, but src/gpu has only d3d12, metal
//!   and vulkan.
//!
//! The Linux keys, sources and headers are in linux.zig, and Android's in
//! android.zig.

const std = @import("std");
const android = @import("android.zig");
const linux = @import("linux.zig");

/// The version of the SDL this package compiles, the `sdl` dependency's.
pub const version: std.SemanticVersion = .{ .major = 3, .minor = 4, .patch = 22 };

pub const Options = struct {
    /// Zig's C sanitizer for SDL's own C. Off for the package: a sanitized
    /// object calls into a runtime that Zig links only into a compilation
    /// that is itself sanitized. A consumer that builds SDL in Debug and links
    /// it into a ReleaseFast program would get undefined `__ubsan_*` symbols.
    /// The smoke test turns it on, and bundles the runtime.
    sanitize_c: std.zig.SanitizeC = .off,
    /// The folder of Android's NDK, which an Android target needs and no other
    /// reads. Null looks for one (`android.findNdk`).
    ndk: ?std.Build.LazyPath = null,
};

/// An SDL to compile. `platform` makes one for each system this package has
/// sources for. `common` makes the part every system shares, for the owner of
/// a port to add to.
pub const Source = struct {
    /// SDL's C: the files with their flags, the include paths, the macros and
    /// the system libraries. What a port adds, it adds here.
    module: *std.Build.Module,
    /// SDL_build_config.h, whose keys say which drivers SDL has. A later
    /// `addValue` of a key replaces the earlier one.
    config: *std.Build.Step.ConfigHeader,
    /// SDL3/SDL_revision.h.
    revision: *std.Build.Step.ConfigHeader,
    /// The folder of SDL's public headers, which holds `SDL3`.
    headers: std.Build.LazyPath,
    /// The C library the target needs and Zig has none of: a file as `zig libc`
    /// prints it.
    libc: ?std.Build.LazyPath = null,
    /// Why this cannot be compiled here. The build of SDL fails with it before
    /// any file compiles.
    refused: ?[]const u8 = null,
};

/// A tree of SDL's sources. The defaults are of the SDL this package pins.
pub const Tree = struct {
    /// The folder that holds SDL's `include` and `src`.
    root: std.Build.LazyPath,
    /// SDL's version. SDL refuses to compile under another than its headers'.
    version: std.SemanticVersion = version,
    /// What SDL_GetRevision returns. SDL's CMake writes it from a git checkout
    /// of the tag as "SDL-${SDL3_VERSION}-${git describe}".
    revision: []const u8 = "SDL-3.4.22-release-3.4.22",
    /// The files every system compiles, relative to SDL's `src`.
    files: []const []const u8 = &common_sources,
};

/// The static library `SDL3`, compiled from the `sdl` dependency for `target`.
/// It installs SDL's public headers (include/SDL3 and the generated
/// SDL_revision.h), so a module that links it can `#include <SDL3/SDL.h>`.
/// For macOS, iOS and Android, the module that links it also needs `addSystem`.
///
/// A target that cannot be built is refused as SDL is built and not as the
/// build is configured: a tool that reads the build for every target, one that
/// types its Zig alone, and a program with an SDL of its own configure this
/// library and never build it.
pub fn library(
    b: *std.Build,
    sdl: *std.Build.Dependency,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    opts: Options,
) *std.Build.Step.Compile {
    return compile(b, platform(b, sdl, target, optimize, opts));
}

/// The static library `SDL3` of `source`, with its public headers installed.
pub fn compile(b: *std.Build, source: Source) *std.Build.Step.Compile {
    const lib = b.addLibrary(.{
        .linkage = .static,
        .name = "SDL3",
        .root_module = source.module,
    });
    lib.setLibCFile(source.libc);
    if (source.refused) |why| lib.step.dependOn(&b.addFail(b.fmt("zplatform: {s}", .{why})).step);

    // SDL's public headers, as CMake installs them: include/SDL3 without the
    // SDL_test headers (they belong to SDL3_test) and without the placeholder
    // SDL_revision.h, which the generated one replaces.
    lib.installHeadersDirectory(source.headers.path(b, "SDL3"), "SDL3", .{
        .exclude_extensions = &.{
            "SDL_revision.h",
            "SDL_test.h",
            "SDL_test_assert.h",
            "SDL_test_common.h",
            "SDL_test_compare.h",
            "SDL_test_crc32.h",
            "SDL_test_font.h",
            "SDL_test_fuzzer.h",
            "SDL_test_harness.h",
            "SDL_test_log.h",
            "SDL_test_md5.h",
            "SDL_test_memory.h",
        },
    });
    lib.installConfigHeader(source.revision);
    return lib;
}

/// What every system shares of the SDL in `tree`: the portable files, the
/// configuration with no system's drivers in it, the include paths and the
/// macros.
pub fn common(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, tree: Tree) Source {
    const include = tree.root.path(b, "include");
    const src = tree.root.path(b, "src");
    const module = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });

    // ConfigHeader.addValues may be called more than once on one header, and
    // a later call overrides an earlier one key by key. Each value is stored
    // with `values.put(...)` into a string-keyed array hash map
    // (std/Build/Step/ConfigHeader.zig, addValueInner, Zig 0.17.1), and `put`
    // replaces the value of an existing key. Order of calls is therefore:
    // the base table (every key), then the SIMD keys for the CPU, then the
    // system's table. Linux's has every key (build/linux/config.zig).
    const config_h = b.addConfigHeader(.{
        .style = .{ .cmake = include.path(b, "build_config/SDL_build_config.h.cmake") },
        .include_path = "SDL_build_config.h",
    }, .{});
    config_h.addValues(base_config);
    config_h.addValues(simdConfig(target.result.cpu.arch));

    // No vendor string, as upstream's default.
    const revision_h = b.addConfigHeader(.{
        .style = .{ .cmake = include.path(b, "build_config/SDL_revision.h.cmake") },
        .include_path = "SDL3/SDL_revision.h",
    }, .{
        .SDL_VENDOR_INFO = null,
        .SDL_REVISION = tree.revision,
    });

    // Include order as in SDL's CMake: the generated config, the generated
    // revision header (which shadows include/SDL3/SDL_revision.h), SDL's
    // include/ and src/, and the Khronos headers last (-idirafter).
    module.addConfigHeader(config_h);
    module.addConfigHeader(revision_h);
    module.addIncludePath(include);
    module.addIncludePath(src);
    module.addAfterIncludePath(src.path(b, "video/khronos"));

    module.addCMacro("USING_GENERATED_CONFIG_H", "1");
    module.addCMacro("SDL_STATIC_LIB", "1");
    module.addCMacro("SDL_BUILD_MAJOR_VERSION", b.fmt("{d}", .{tree.version.major}));
    module.addCMacro("SDL_BUILD_MINOR_VERSION", b.fmt("{d}", .{tree.version.minor}));
    module.addCMacro("SDL_BUILD_MICRO_VERSION", b.fmt("{d}", .{tree.version.patch}));
    // SDL_GetNumAllocations returns -1 unless this is defined
    // (src/stdlib/SDL_malloc.c). zplatform.memory needs the live count to know
    // when SDL_SetMemoryFunctions is safe, and the zero-allocation tests need
    // it to prove a path allocates nothing. Its cost is one atomic increment
    // or decrement per SDL allocation or free.
    module.addCMacro("SDL_TRACK_ALLOCATION_COUNT", "1");
    // CMake defines DEBUG for SDL's Debug configuration.
    if (optimize == .debug) module.addCMacro("DEBUG", "1");

    module.addCSourceFiles(.{ .root = src, .files = tree.files, .flags = withSysroot(b, appleSdk(b, target.result), &c_flags) });
    return .{ .module = module, .config = config_h, .revision = revision_h, .headers = include };
}

/// The SDL of the `sdl` dependency for `target`, with every driver it has
/// there, or one that says why `target` is refused.
pub fn platform(
    b: *std.Build,
    sdl: *std.Build.Dependency,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    opts: Options,
) Source {
    var source = common(b, target, optimize, .{ .root = sdl.path("") });
    source.module.sanitize_c = opts.sanitize_c;
    const ndk = if (target.result.abi.isAndroid()) opts.ndk orelse android.findNdk(b) else null;
    source.refused = refusal(b, target.result, ndk);
    if (source.refused != null) return source;

    const src = sdl.path("src");
    switch (target.result.os.tag) {
        .macos, .ios => addApple(b, source, src, target.result),
        .windows => addWindows(b, source, src, target.result),
        // Zig gives Android as Linux with an ABI of its own.
        .linux => if (target.result.abi.isAndroid()) {
            android.configure(b, src, source.module, source.config, target.result, ndk.?);
            source.libc = android.libcFile(b, ndk.?, target.result);
        } else {
            source.module.addCSourceFiles(.{ .root = src, .files = &desktop_sources, .flags = &c_flags });
            linux.configure(b, sdl, source.module, source.config, target);
        },
        else => unreachable,
    }
    return source;
}

/// The folder of the SDL_build_config.h that an Android `target` compiles with,
/// which needs no NDK, for the test that reads it (build/android/config_test.zig).
pub fn androidConfig(b: *std.Build, sdl: *std.Build.Dependency, target: std.Build.ResolvedTarget) std.Build.LazyPath {
    const source = common(b, target, .debug, .{ .root = sdl.path("") });
    android.setKeys(source.config, android.apiLevel(target.result));
    return source.config.getOutputDir();
}

/// Why the package's SDL is not built for `target` on this host, or null.
/// `ndk` is the one found for an Android target.
fn refusal(b: *std.Build, target: std.Target, ndk: ?std.Build.LazyPath) ?[]const u8 {
    const host = b.graph.host.result.os.tag;
    switch (target.os.tag) {
        .macos, .ios => {
            const name = appleSdkName(target).?;
            if (appleSdk(b, target) == null) return b.fmt(
                "the target {t} needs Apple's {s} SDK, which `xcrun --sdk {s} --show-sdk-path` does not find here; " ++
                    "only a macOS host can have it ({s}); this host is {t}",
                .{ target.os.tag, name, name, if (target.os.tag == .ios) "with Xcode" else "with Xcode or its Command Line Tools", host },
            );
        },
        .windows => switch (target.abi) {
            .gnu => {},
            .msvc => if (host != .windows) return b.fmt(
                "an msvc target needs the Windows SDK, which only a Windows host has; " ++
                    "this host is {t} (the gnu ABI cross-compiles from any host)",
                .{host},
            ),
            else => |abi| return b.fmt("a Windows target must use the gnu or msvc ABI; the target ABI is {t}", .{abi}),
        },
        .linux => {
            if (!target.abi.isAndroid() and !target.abi.isGnu() and !target.abi.isMusl()) return b.fmt(
                "a Linux target must use the gnu, musl or android ABI; the target ABI is {t}",
                .{target.abi},
            );
            switch (target.cpu.arch) {
                .x86_64, .aarch64 => {},
                else => |arch| return b.fmt("SDL's Linux and Android builds are for x86_64 and aarch64; the target CPU is {t}", .{arch}),
            }
            if (target.abi.isAndroid() and ndk == null) return android.no_ndk;
        },
        else => |os| return b.fmt(
            "SDL is built for linux, macos, windows, ios and android only; the target OS is {t}. " ++
                "`add` in zplatform's build.zig takes an SDL of another system",
            .{os},
        ),
    }
    return null;
}

/// macOS and iOS. Only a target whose SDK is here gets so far.
fn addApple(b: *std.Build, source: Source, src: std.Build.LazyPath, target: std.Target) void {
    const module = source.module;
    const sdk = appleSdk(b, target).?;
    addSdkPaths(b, module, sdk, target.os.tag);

    source.config.addValues(apple_config);
    // CheckPTHREAD: Darwin is not one of its named platforms, so it
    // takes the default branch, "-D_REENTRANT".
    module.addCMacro("_REENTRANT", "1");
    addAppleSources(b, module, sdk, src, &apple_c_sources, &apple_objc_sources);
    for (apple_frameworks) |name| module.linkFramework(name, .{});
    for (apple_weak_frameworks) |name| module.linkFramework(name, .{ .weak = true });
    if (target.os.tag == .macos) {
        source.config.addValues(macos_config);
        module.addCSourceFiles(.{ .root = src, .files = &desktop_sources, .flags = withSysroot(b, sdk, &c_flags) });
        addAppleSources(b, module, sdk, src, &macos_c_sources, &macos_objc_sources);
        for (macos_frameworks) |name| module.linkFramework(name, .{});
        for (macos_weak_frameworks) |name| module.linkFramework(name, .{ .weak = true });
    } else {
        source.config.addValues(ios_config);
        addAppleSources(b, module, sdk, src, &ios_c_sources, &ios_objc_sources);
        for (ios_frameworks) |name| module.linkFramework(name, .{});
        // The Objective-C runtime. clang's driver links it for
        // -fobjc-arc, and on macOS Cocoa brings it along.
        module.linkSystemLibrary("objc", .{});
    }
}

fn addWindows(b: *std.Build, source: Source, src: std.Build.LazyPath, target: std.Target) void {
    const module = source.module;
    source.config.addValues(windows_config);
    if (target.abi == .msvc) {
        source.config.addValues(windows_msvc_config);
        module.addCMacro("_CRT_SECURE_NO_DEPRECATE", "1");
        module.addCMacro("_CRT_NONSTDC_NO_DEPRECATE", "1");
        module.addCMacro("_CRT_SECURE_NO_WARNINGS", "1");
        addWinrtHeaders(b, module);
    }
    module.addCSourceFiles(.{ .root = src, .files = &desktop_sources, .flags = &c_flags });
    module.addCSourceFiles(.{ .root = src, .files = &windows_c_sources, .flags = &c_flags });
    module.addCSourceFiles(.{ .root = src, .files = &windows_cpp_sources, .flags = &c_flags });
    for (windows_libraries) |name| module.linkSystemLibrary(name, .{});
}

/// Compiles SDL's C and Objective-C sources for an Apple system, whose SDK is
/// at `sdk`.
fn addAppleSources(b: *std.Build, module: *std.Build.Module, sdk: []const u8, src: std.Build.LazyPath, c: []const []const u8, objc: []const []const u8) void {
    module.addCSourceFiles(.{ .root = src, .files = c, .flags = withSysroot(b, sdk, &(c_flags ++ apple_flags)) });
    module.addCSourceFiles(.{ .root = src, .files = objc, .flags = withSysroot(b, sdk, &(c_flags ++ apple_flags ++ objc_flags)) });
}

/// The `flags` of a C file, and with an `sdk` of Apple's the one that names it.
/// Without that clang takes the SDK in the variable `SDKROOT`, which Xcode and
/// many a CI machine set for everything they run. It may be another system's
/// than the target's, and clang warns of that in each file: an error under
/// `-Werror`.
pub fn withSysroot(b: *std.Build, sdk: ?[]const u8, flags: []const []const u8) []const []const u8 {
    const root = sdk orelse return flags;
    return std.mem.concat(b.allocator, []const u8, &.{ flags, &.{ "-isysroot", root } }) catch @panic("OOM");
}

/// Adds to `module`'s search paths where the system of `target` keeps its
/// libraries and headers, if Zig has none of them: Apple's SDK for macOS and
/// iOS, and the libraries of `ndk` for Android (null looks for one). For any
/// other target it does nothing. SDL's module has them, but search paths do not
/// travel with a static library: the module of every compilation that links
/// SDL3 for these needs them too, or a cross build (iOS, Android, or x86_64
/// macOS from an arm64 Mac) cannot find the libraries at link time. A native
/// build for macOS finds the SDK by itself; adding it again is harmless.
pub fn addSystem(b: *std.Build, module: *std.Build.Module, target: std.Build.ResolvedTarget, ndk: ?std.Build.LazyPath) void {
    if (target.result.abi.isAndroid()) {
        if (ndk orelse android.findNdk(b)) |folder| module.addLibraryPath(android.libraries(b, folder, target.result));
    } else if (appleSdk(b, target.result)) |sdk| addSdkPaths(b, module, sdk, target.result.os.tag);
}

/// Gives `program`, which links SDL3 for `target`, what `addSystem` gives its
/// module, and on Android what every program needs there (`android.fit`).
pub fn linkSystem(b: *std.Build, program: *std.Build.Step.Compile, target: std.Build.ResolvedTarget) void {
    addSystem(b, program.root_module, target, null);
    if (!target.result.abi.isAndroid()) return;
    android.fit(program);
    if (android.findNdk(b)) |ndk| program.setLibCFile(android.libcFile(b, ndk, target.result));
}

fn addSdkPaths(b: *std.Build, module: *std.Build.Module, sdk: []const u8, os: std.Target.Os.Tag) void {
    module.addSystemIncludePath(sdkHeaders(b, sdk));
    module.addSystemFrameworkPath(b.graph.cwdRelativePath(b.pathJoin(&.{ sdk, "System/Library/Frameworks" })));
    // UIKit re-exports frameworks that are in this folder. Apple's linker
    // searches it by itself, Zig's does not.
    if (os == .ios) module.addSystemFrameworkPath(b.graph.cwdRelativePath(b.pathJoin(&.{ sdk, "System/Library/SubFrameworks" })));
    module.addLibraryPath(b.graph.cwdRelativePath(b.pathJoin(&.{ sdk, "usr/lib" })));
    // For libc Zig links a libSystem of its own, which has macOS's symbols and
    // none for an iOS device. By this name it takes the SDK's.
    if (os == .ios) module.linkSystemLibrary("System.B", .{ .use_pkg_config = .no });
}

/// The C headers of the Apple SDK at `sdk`.
pub fn sdkHeaders(b: *std.Build, sdk: []const u8) std.Build.LazyPath {
    return b.graph.cwdRelativePath(b.pathJoin(&.{ sdk, "usr/include" }));
}

/// The path of Apple's SDK for `target`, from `xcrun`, found as the build is
/// configured. Null for a target that is not Apple's, on a host that is no
/// Mac, and on a Mac without that SDK: Apple's Command Line Tools hold
/// macOS's alone, and Xcode iOS's too.
pub fn appleSdk(b: *std.Build, target: std.Target) ?[]const u8 {
    const name = appleSdkName(target) orelse return null;
    if (b.graph.host.result.os.tag != .macos) return null;
    switch (b.runFallible(&.{ "xcrun", "--sdk", name, "--show-sdk-path" }, .{ .stderr_behavior = .ignore })) {
        .success => |out| return std.mem.trimEnd(u8, out, "\r\n"),
        .spawn_failed, .bad_exit_code, .crashed => {
            // A later build looks again: the SDK may be installed by then.
            b.graph.poisonCache();
            return null;
        },
    }
}

/// The name `xcrun` knows the SDK of `target` by, or null for a target that
/// needs no SDK of Apple's.
fn appleSdkName(target: std.Target) ?[]const u8 {
    return switch (target.os.tag) {
        .macos => "macosx",
        .ios => if (target.abi == .simulator) "iphonesimulator" else "iphoneos",
        else => null,
    };
}

/// Lets SDL include the Windows SDK's WinRT headers on the msvc ABI. They are
/// in the SDK's `winrt` folder, and Zig 0.17.1 puts only its neighbours
/// `ucrt`, `um` and `shared` on the search paths. The build script cannot see
/// which SDK Zig takes (`--libc` can name one), so it looks for none: each of
/// these files includes `<../winrt/NAME>`, which the compiler finds from the
/// neighbours, in the same SDK.
fn addWinrtHeaders(b: *std.Build, module: *std.Build.Module) void {
    const files = b.addWriteFiles();
    for (winrt_headers) |name| _ = files.add(name, b.fmt("#include <../winrt/{s}>\n", .{name}));
    module.addSystemIncludePath(files.getDirectory());
}

/// The two WinRT headers SDL includes, then those they reach by `<NAME>`. What
/// they include by `"NAME"` the compiler finds beside them. SDL compiles with
/// this list against the Windows SDK 10.0.26100, servicing 9457. Another SDK's
/// headers may reach others.
const winrt_headers = [_][]const u8{
    "roapi.h",
    "windows.gaming.input.h",
    "activation.h",
    "asyncinfo.h",
    "eventtoken.h",
    "hstring.h",
    "inspectable.h",
    "ivectorchangedeventargs.h",
    "windows.foundation.collections.h",
    "winstring.h",
};

// ---------------------------------------------------------------------------
// Compiler flags

/// SDL_AddCommonCompilerFlags (cmake/sdlcompilers.cmake) for clang. SDL's
/// CMake applies them to C, C++ and Objective-C alike. linux.zig compiles
/// the Linux sources with them too.
pub const c_flags = [_][]const u8{
    "-Wall",
    "-Wundef",
    "-Wfloat-conversion",
    "-fno-strict-aliasing",
    "-Wdocumentation",
    "-Wdocumentation-unknown-command",
    "-fcomment-block-commands=threadsafety",
    "-Wshadow",
    "-Wno-unused-local-typedefs",
    "-Wimplicit-fallthrough",
};

/// CMakeLists.txt adds these on Apple: SDL calls APIs that are deprecated in
/// current SDKs on purpose, to keep older system versions working.
const apple_flags = [_][]const u8{
    "-Wno-deprecated-declarations",
};

/// CMakeLists.txt requires ARC on Apple. Here it goes to Objective-C files only.
const objc_flags = [_][]const u8{
    "-fobjc-arc",
};

// ---------------------------------------------------------------------------
// Translation units, relative to SDL's src/

/// Compiled for every target: the sources SDL's CMake compiles on macOS,
/// Windows, Linux and iOS alike. That covers the core, the portable drivers
/// (dummy, disk, offscreen, virtual joystick, HIDAPI joystick, generic
/// storage and async I/O), every renderer file and the Vulkan GPU backend.
/// Renderer files for other platforms compile to nothing without their
/// SDL_VIDEO_RENDER_* key, as they do in SDL's CMake build.
pub const common_sources = [_][]const u8{
    "SDL.c",
    "SDL_assert.c",
    "SDL_error.c",
    "SDL_guid.c",
    "SDL_hashtable.c",
    "SDL_hints.c",
    "SDL_list.c",
    "SDL_log.c",
    "SDL_properties.c",
    "SDL_utils.c",
    "atomic/SDL_atomic.c",
    "atomic/SDL_spinlock.c",
    "audio/SDL_audio.c",
    "audio/SDL_audiocvt.c",
    "audio/SDL_audiodev.c",
    "audio/SDL_audioqueue.c",
    "audio/SDL_audioresample.c",
    "audio/SDL_audiotypecvt.c",
    "audio/SDL_mixer.c",
    "audio/SDL_wave.c",
    "audio/disk/SDL_diskaudio.c",
    "audio/dummy/SDL_dummyaudio.c",
    "camera/SDL_camera.c",
    "camera/dummy/SDL_camera_dummy.c",
    "core/SDL_core_unsupported.c",
    "cpuinfo/SDL_cpuinfo.c",
    "dialog/SDL_dialog.c",
    "dialog/SDL_dialog_utils.c",
    "dynapi/SDL_dynapi.c",
    "events/SDL_categories.c",
    "events/SDL_clipboardevents.c",
    "events/SDL_displayevents.c",
    "events/SDL_dropevents.c",
    "events/SDL_events.c",
    "events/SDL_eventwatch.c",
    "events/SDL_keyboard.c",
    "events/SDL_keymap.c",
    "events/SDL_keysym_to_keycode.c",
    "events/SDL_keysym_to_scancode.c",
    "events/SDL_mouse.c",
    "events/SDL_pen.c",
    "events/SDL_quit.c",
    "events/SDL_scancode_tables.c",
    "events/SDL_touch.c",
    "events/SDL_windowevents.c",
    "events/imKStoUCS.c",
    "filesystem/SDL_filesystem.c",
    "gpu/SDL_gpu.c",
    "gpu/vulkan/SDL_gpu_vulkan.c",
    "haptic/SDL_haptic.c",
    "haptic/hidapi/SDL_hidapihaptic.c",
    "haptic/hidapi/SDL_hidapihaptic_lg4ff.c",
    "hidapi/SDL_hidapi.c",
    "io/SDL_asyncio.c",
    "io/SDL_iostream.c",
    "io/generic/SDL_asyncio_generic.c",
    "joystick/SDL_gamepad.c",
    "joystick/SDL_joystick.c",
    "joystick/SDL_steam_virtual_gamepad.c",
    "joystick/controller_type.c",
    "joystick/hidapi/SDL_hidapi_8bitdo.c",
    "joystick/hidapi/SDL_hidapi_combined.c",
    "joystick/hidapi/SDL_hidapi_flydigi.c",
    "joystick/hidapi/SDL_hidapi_gamecube.c",
    "joystick/hidapi/SDL_hidapi_gip.c",
    "joystick/hidapi/SDL_hidapi_lg4ff.c",
    "joystick/hidapi/SDL_hidapi_luna.c",
    "joystick/hidapi/SDL_hidapi_ps3.c",
    "joystick/hidapi/SDL_hidapi_ps4.c",
    "joystick/hidapi/SDL_hidapi_ps5.c",
    "joystick/hidapi/SDL_hidapi_rumble.c",
    "joystick/hidapi/SDL_hidapi_shield.c",
    "joystick/hidapi/SDL_hidapi_sinput.c",
    "joystick/hidapi/SDL_hidapi_stadia.c",
    "joystick/hidapi/SDL_hidapi_steam.c",
    "joystick/hidapi/SDL_hidapi_steam_hori.c",
    "joystick/hidapi/SDL_hidapi_steam_triton.c",
    "joystick/hidapi/SDL_hidapi_steamdeck.c",
    "joystick/hidapi/SDL_hidapi_switch.c",
    "joystick/hidapi/SDL_hidapi_switch2.c",
    "joystick/hidapi/SDL_hidapi_wii.c",
    "joystick/hidapi/SDL_hidapi_xbox360.c",
    "joystick/hidapi/SDL_hidapi_xbox360w.c",
    "joystick/hidapi/SDL_hidapi_xboxone.c",
    "joystick/hidapi/SDL_hidapi_zuiki.c",
    "joystick/hidapi/SDL_hidapijoystick.c",
    "joystick/hidapi/SDL_report_descriptor.c",
    "joystick/virtual/SDL_virtualjoystick.c",
    "libm/e_atan2.c",
    "libm/e_exp.c",
    "libm/e_fmod.c",
    "libm/e_log.c",
    "libm/e_log10.c",
    "libm/e_pow.c",
    "libm/e_rem_pio2.c",
    "libm/e_sqrt.c",
    "libm/k_cos.c",
    "libm/k_rem_pio2.c",
    "libm/k_sin.c",
    "libm/k_tan.c",
    "libm/s_atan.c",
    "libm/s_copysign.c",
    "libm/s_cos.c",
    "libm/s_fabs.c",
    "libm/s_floor.c",
    "libm/s_isinf.c",
    "libm/s_isinff.c",
    "libm/s_isnan.c",
    "libm/s_isnanf.c",
    "libm/s_modf.c",
    "libm/s_scalbn.c",
    "libm/s_sin.c",
    "libm/s_tan.c",
    "locale/SDL_locale.c",
    "main/SDL_main_callbacks.c",
    "main/SDL_runapp.c",
    "misc/SDL_libusb.c",
    "misc/SDL_url.c",
    "power/SDL_power.c",
    "process/SDL_process.c",
    "render/SDL_render.c",
    "render/SDL_render_unsupported.c",
    "render/SDL_yuv_sw.c",
    "render/direct3d/SDL_render_d3d.c",
    "render/direct3d/SDL_shaders_d3d.c",
    "render/direct3d11/SDL_render_d3d11.c",
    "render/direct3d11/SDL_shaders_d3d11.c",
    "render/direct3d12/SDL_render_d3d12.c",
    "render/direct3d12/SDL_shaders_d3d12.c",
    "render/gpu/SDL_pipeline_gpu.c",
    "render/gpu/SDL_render_gpu.c",
    "render/gpu/SDL_shaders_gpu.c",
    "render/ngage/SDL_render_ngage.c",
    "render/opengl/SDL_render_gl.c",
    "render/opengl/SDL_shaders_gl.c",
    "render/opengles2/SDL_render_gles2.c",
    "render/opengles2/SDL_shaders_gles2.c",
    "render/ps2/SDL_render_ps2.c",
    "render/psp/SDL_render_psp.c",
    "render/software/SDL_blendfillrect.c",
    "render/software/SDL_blendline.c",
    "render/software/SDL_blendpoint.c",
    "render/software/SDL_drawline.c",
    "render/software/SDL_drawpoint.c",
    "render/software/SDL_render_sw.c",
    "render/software/SDL_triangle.c",
    "render/vitagxm/SDL_render_vita_gxm.c",
    "render/vitagxm/SDL_render_vita_gxm_memory.c",
    "render/vitagxm/SDL_render_vita_gxm_tools.c",
    "render/vulkan/SDL_render_vulkan.c",
    "render/vulkan/SDL_shaders_vulkan.c",
    "sensor/SDL_sensor.c",
    "stdlib/SDL_crc16.c",
    "stdlib/SDL_crc32.c",
    "stdlib/SDL_getenv.c",
    "stdlib/SDL_iconv.c",
    "stdlib/SDL_malloc.c",
    "stdlib/SDL_memcpy.c",
    "stdlib/SDL_memmove.c",
    "stdlib/SDL_memset.c",
    "stdlib/SDL_mslibc.c",
    "stdlib/SDL_murmur3.c",
    "stdlib/SDL_qsort.c",
    "stdlib/SDL_random.c",
    "stdlib/SDL_stdlib.c",
    "stdlib/SDL_string.c",
    "stdlib/SDL_strtokr.c",
    "storage/SDL_storage.c",
    "storage/generic/SDL_genericstorage.c",
    "thread/SDL_thread.c",
    "time/SDL_time.c",
    "timer/SDL_timer.c",
    "tray/SDL_tray_utils.c",
    "video/SDL_RLEaccel.c",
    "video/SDL_blit.c",
    "video/SDL_blit_0.c",
    "video/SDL_blit_1.c",
    "video/SDL_blit_A.c",
    "video/SDL_blit_N.c",
    "video/SDL_blit_auto.c",
    "video/SDL_blit_copy.c",
    "video/SDL_blit_slow.c",
    "video/SDL_bmp.c",
    "video/SDL_clipboard.c",
    "video/SDL_egl.c",
    "video/SDL_fillrect.c",
    "video/SDL_pixels.c",
    "video/SDL_rect.c",
    "video/SDL_rotate.c",
    "video/SDL_stb.c",
    "video/SDL_stretch.c",
    "video/SDL_surface.c",
    "video/SDL_video.c",
    "video/SDL_video_unsupported.c",
    "video/SDL_vulkan_utils.c",
    "video/SDL_yuv.c",
    "video/dummy/SDL_nullevents.c",
    "video/dummy/SDL_nullframebuffer.c",
    "video/dummy/SDL_nullvideo.c",
    "video/offscreen/SDL_offscreenevents.c",
    "video/offscreen/SDL_offscreenframebuffer.c",
    "video/offscreen/SDL_offscreenopengles.c",
    "video/offscreen/SDL_offscreenvideo.c",
    "video/offscreen/SDL_offscreenvulkan.c",
    "video/offscreen/SDL_offscreenwindow.c",
    "video/yuv2rgb/yuv_rgb_lsx.c",
    "video/yuv2rgb/yuv_rgb_sse.c",
    "video/yuv2rgb/yuv_rgb_std.c",
};

/// macOS, Windows and Linux. iOS and Android have a callback entry point of
/// their own, and no Steam.
const desktop_sources = [_][]const u8{
    "main/generic/SDL_sysmain_callbacks.c",
    "storage/steam/SDL_steamstorage.c",
};

/// macOS and iOS, C.
const apple_c_sources = [_][]const u8{
    "filesystem/posix/SDL_sysfsops.c",
    "loadso/dlopen/SDL_sysloadso.c",
    "process/posix/SDL_posixprocess.c",
    "thread/pthread/SDL_syscond.c",
    "thread/pthread/SDL_sysmutex.c",
    "thread/pthread/SDL_sysrwlock.c",
    "thread/pthread/SDL_syssem.c",
    "thread/pthread/SDL_systhread.c",
    "thread/pthread/SDL_systls.c",
    "time/unix/SDL_systime.c",
    "timer/unix/SDL_systimer.c",
};

/// macOS and iOS, Objective-C (compiled with -fobjc-arc, as the two lists of
/// their own below).
const apple_objc_sources = [_][]const u8{
    "audio/coreaudio/SDL_coreaudio.m",
    "camera/coremedia/SDL_camera_coremedia.m",
    "filesystem/cocoa/SDL_sysfilesystem.m",
    "gpu/metal/SDL_gpu_metal.m",
    "joystick/apple/SDL_mfijoystick.m",
    "locale/macos/SDL_syslocale.m",
    "render/metal/SDL_render_metal.m",
};

/// macOS alone, C.
const macos_c_sources = [_][]const u8{
    "haptic/darwin/SDL_syshaptic.c",
    "joystick/darwin/SDL_iokitjoystick.c",
    "power/macos/SDL_syspower.c",
    "sensor/dummy/SDL_dummysensor.c",
};

/// macOS alone, Objective-C.
const macos_objc_sources = [_][]const u8{
    "dialog/cocoa/SDL_cocoadialog.m",
    "misc/macos/SDL_sysurl.m",
    "tray/cocoa/SDL_tray.m",
    "video/cocoa/SDL_cocoaclipboard.m",
    "video/cocoa/SDL_cocoaevents.m",
    "video/cocoa/SDL_cocoakeyboard.m",
    "video/cocoa/SDL_cocoamessagebox.m",
    "video/cocoa/SDL_cocoametalview.m",
    "video/cocoa/SDL_cocoamodes.m",
    "video/cocoa/SDL_cocoamouse.m",
    "video/cocoa/SDL_cocoaopengl.m",
    "video/cocoa/SDL_cocoaopengles.m",
    "video/cocoa/SDL_cocoapen.m",
    "video/cocoa/SDL_cocoashape.m",
    "video/cocoa/SDL_cocoavideo.m",
    "video/cocoa/SDL_cocoavulkan.m",
    "video/cocoa/SDL_cocoawindow.m",
};

/// iOS alone, C. SDL has no file dialog, haptic device or tray there; a
/// gamepad rumbles through CoreHaptics (joystick/apple).
const ios_c_sources = [_][]const u8{
    "dialog/dummy/SDL_dummydialog.c",
    "haptic/dummy/SDL_syshaptic.c",
    "tray/dummy/SDL_tray.c",
};

/// iOS alone, Objective-C.
const ios_objc_sources = [_][]const u8{
    "hidapi/ios/hid.m",
    "main/ios/SDL_sysmain_callbacks.m",
    "misc/ios/SDL_sysurl.m",
    "power/uikit/SDL_syspower.m",
    "sensor/coremotion/SDL_coremotionsensor.m",
    "video/uikit/SDL_uikitappdelegate.m",
    "video/uikit/SDL_uikitclipboard.m",
    "video/uikit/SDL_uikitevents.m",
    "video/uikit/SDL_uikitmessagebox.m",
    "video/uikit/SDL_uikitmetalview.m",
    "video/uikit/SDL_uikitmodes.m",
    "video/uikit/SDL_uikitopengles.m",
    "video/uikit/SDL_uikitopenglview.m",
    "video/uikit/SDL_uikitpen.m",
    "video/uikit/SDL_uikitvideo.m",
    "video/uikit/SDL_uikitview.m",
    "video/uikit/SDL_uikitviewcontroller.m",
    "video/uikit/SDL_uikitvulkan.m",
    "video/uikit/SDL_uikitwindow.m",
};

/// Windows, C.
const windows_c_sources = [_][]const u8{
    "audio/directsound/SDL_directsound.c",
    "audio/wasapi/SDL_wasapi.c",
    "camera/mediafoundation/SDL_camera_mediafoundation.c",
    "core/windows/SDL_hid.c",
    "core/windows/SDL_immdevice.c",
    "core/windows/SDL_windows.c",
    "core/windows/SDL_xinput.c",
    "core/windows/pch.c",
    "dialog/windows/SDL_windowsdialog.c",
    "filesystem/windows/SDL_sysfilesystem.c",
    "filesystem/windows/SDL_sysfsops.c",
    "gpu/d3d12/SDL_gpu_d3d12.c",
    "haptic/windows/SDL_dinputhaptic.c",
    "haptic/windows/SDL_windowshaptic.c",
    "io/windows/SDL_asyncio_windows_ioring.c",
    "joystick/windows/SDL_dinputjoystick.c",
    "joystick/windows/SDL_rawinputjoystick.c",
    "joystick/windows/SDL_windows_gaming_input.c",
    "joystick/windows/SDL_windowsjoystick.c",
    "joystick/windows/SDL_xinputjoystick.c",
    "loadso/windows/SDL_sysloadso.c",
    "locale/windows/SDL_syslocale.c",
    "main/windows/SDL_sysmain_runapp.c",
    "misc/windows/SDL_sysurl.c",
    "power/windows/SDL_syspower.c",
    "process/windows/SDL_windowsprocess.c",
    "sensor/windows/SDL_windowssensor.c",
    "thread/generic/SDL_syscond.c",
    "thread/generic/SDL_sysrwlock.c",
    "thread/windows/SDL_syscond_cv.c",
    "thread/windows/SDL_sysmutex.c",
    "thread/windows/SDL_sysrwlock_srw.c",
    "thread/windows/SDL_syssem.c",
    "thread/windows/SDL_systhread.c",
    "thread/windows/SDL_systls.c",
    "time/windows/SDL_systime.c",
    "timer/windows/SDL_systimer.c",
    "tray/windows/SDL_tray.c",
    "video/windows/SDL_windowsclipboard.c",
    "video/windows/SDL_windowsevents.c",
    "video/windows/SDL_windowsframebuffer.c",
    "video/windows/SDL_windowskeyboard.c",
    "video/windows/SDL_windowsmessagebox.c",
    "video/windows/SDL_windowsmodes.c",
    "video/windows/SDL_windowsmouse.c",
    "video/windows/SDL_windowsopengl.c",
    "video/windows/SDL_windowsopengles.c",
    "video/windows/SDL_windowsrawinput.c",
    "video/windows/SDL_windowsshape.c",
    "video/windows/SDL_windowsvideo.c",
    "video/windows/SDL_windowsvulkan.c",
    "video/windows/SDL_windowswindow.c",
};

/// Windows, C++. SDL's CMake globs these on every Windows build. Without
/// HAVE_GAMEINPUT_H the GameInput files are empty; pch_cpp.cpp is the C++
/// precompiled-header stub and only includes SDL_internal.h.
const windows_cpp_sources = [_][]const u8{
    "core/windows/SDL_gameinput.cpp",
    "core/windows/pch_cpp.cpp",
    "video/windows/SDL_windowsgameinput.cpp",
};

// ---------------------------------------------------------------------------
// Link dependencies

/// CMakeLists.txt, APPLE branch: the frameworks SDL links on macOS and iOS.
const apple_frameworks = [_][]const u8{
    "CoreMedia",
    "CoreVideo",
    "CoreAudio",
    "AudioToolbox",
    "AVFoundation",
    "Foundation",
    "GameController",
    "Metal",
    "QuartzCore",
};

/// Weakly linked, as SDL's CMake does: CoreHaptics (macOS 10.15+, iOS 13+).
const apple_weak_frameworks = [_][]const u8{
    "CoreHaptics",
};

/// The frameworks SDL links on macOS alone.
const macos_frameworks = [_][]const u8{
    "Cocoa",
    "IOKit",
    "ForceFeedback",
    "Carbon",
};

/// Weakly linked, as SDL's CMake does: UniformTypeIdentifiers (macOS 11+).
const macos_weak_frameworks = [_][]const u8{
    "UniformTypeIdentifiers",
};

/// The frameworks SDL links on iOS alone.
const ios_frameworks = [_][]const u8{
    "CoreBluetooth",
    "CoreGraphics",
    "CoreMotion",
    "OpenGLES",
    "UIKit",
};

/// CMakeLists.txt, WINDOWS branch: "Libraries for Win32 native and MinGW",
/// plus dinput8 for the DirectInput joystick. Everything else SDL uses on
/// Windows (cfgmgr32, hid, xinput, dxgi, d3d11, d3d12, mfplat, ...) is loaded
/// at run time with LoadLibrary.
const windows_libraries = [_][]const u8{
    "kernel32",
    "user32",
    "gdi32",
    "winmm",
    "imm32",
    "ole32",
    "oleaut32",
    "version",
    "uuid",
    "advapi32",
    "setupapi",
    "shell32",
    "dinput8",
};

// ---------------------------------------------------------------------------
// SDL_build_config.h

/// Every key of SDL_build_config.h.cmake except the SIMD keys, in template
/// order. A key is on when SDL's CMake turns it on for both macOS and Windows.
/// That is the C library common to them and the drivers both build (dummy,
/// disk, offscreen, HIDAPI, virtual joystick, OpenGL, OpenGL ES 2 over EGL,
/// Vulkan, the GPU renderer, Steam storage, dummy camera). Every other key is
/// off here. The OS tables below turn on what their OS adds, and iOS's turns
/// off what it lacks. Keys whose template line also expands `@KEY@` are off or
/// null here, so the line expands to the same thing as an unset CMake
/// variable. Linux does not start from it (build/linux/config.zig).
const base_config = .{
    .SDL_PLATFORM_PRIVATE = false,
    .HAVE_GCC_ATOMICS = true,
    .HAVE_GCC_SYNC_LOCK_TEST_AND_SET = false,
    .SDL_DISABLE_ALLOCA = false,
    .HAVE_FLOAT_H = true,
    .HAVE_STDARG_H = true,
    .HAVE_STDDEF_H = true,
    .HAVE_STDINT_H = true,
    .HAVE_LIBC = true,
    .HAVE_ALLOCA_H = false,
    .HAVE_ICONV_H = false,
    .HAVE_INTTYPES_H = true,
    .HAVE_LIMITS_H = true,
    .HAVE_MALLOC_H = false,
    .HAVE_MATH_H = true,
    .HAVE_MEMORY_H = true,
    .HAVE_SIGNAL_H = true,
    .HAVE_STDIO_H = true,
    .HAVE_STDLIB_H = true,
    .HAVE_STRINGS_H = true,
    .HAVE_STRING_H = true,
    .HAVE_SYS_TYPES_H = true,
    .HAVE_WCHAR_H = true,
    .HAVE_PTHREAD_NP_H = false,
    .HAVE_DLOPEN = false,
    .HAVE_MALLOC = true,
    .HAVE_FDATASYNC = false,
    .HAVE_GETENV = true,
    .HAVE_GETHOSTNAME = false,
    .HAVE_SETENV = false,
    .HAVE_PUTENV = true,
    .HAVE_UNSETENV = false,
    .HAVE_ABS = true,
    .HAVE_BCOPY = false,
    .HAVE_MEMSET = true,
    .HAVE_MEMCPY = true,
    .HAVE_MEMMOVE = true,
    .HAVE_MEMCMP = true,
    .HAVE_WCSLEN = true,
    .HAVE_WCSNLEN = true,
    .HAVE_WCSLCPY = false,
    .HAVE_WCSLCAT = false,
    .HAVE_WCSSTR = true,
    .HAVE_WCSCMP = true,
    .HAVE_WCSNCMP = true,
    .HAVE_WCSTOL = true,
    .HAVE_STRLEN = true,
    .HAVE_STRNLEN = true,
    .HAVE_STRLCPY = false,
    .HAVE_STRLCAT = false,
    .HAVE_STRPBRK = true,
    .HAVE__STRREV = false,
    .HAVE_INDEX = false,
    .HAVE_RINDEX = false,
    .HAVE_STRCHR = true,
    .HAVE_STRRCHR = true,
    .HAVE_STRSTR = true,
    .HAVE_STRNSTR = false,
    .HAVE_STRTOK_R = true,
    .HAVE_ITOA = false,
    .HAVE__LTOA = false,
    .HAVE__ULTOA = false,
    .HAVE_STRTOL = true,
    .HAVE_STRTOUL = true,
    .HAVE__I64TOA = false,
    .HAVE__UI64TOA = false,
    .HAVE_STRTOLL = true,
    .HAVE_STRTOULL = true,
    .HAVE_STRTOD = true,
    .HAVE_ATOI = true,
    .HAVE_ATOF = true,
    .HAVE_STRCMP = true,
    .HAVE_STRNCMP = true,
    .HAVE_VSSCANF = true,
    .HAVE_VSNPRINTF = true,
    .HAVE_ACOS = true,
    .HAVE_ACOSF = true,
    .HAVE_ASIN = true,
    .HAVE_ASINF = true,
    .HAVE_ATAN = true,
    .HAVE_ATANF = true,
    .HAVE_ATAN2 = true,
    .HAVE_ATAN2F = true,
    .HAVE_CEIL = true,
    .HAVE_CEILF = true,
    .HAVE_COPYSIGN = true,
    .HAVE_COPYSIGNF = true,
    .HAVE__COPYSIGN = false,
    .HAVE_COS = true,
    .HAVE_COSF = true,
    .HAVE_EXP = true,
    .HAVE_EXPF = true,
    .HAVE_FABS = true,
    .HAVE_FABSF = true,
    .HAVE_FLOOR = true,
    .HAVE_FLOORF = true,
    .HAVE_FMOD = true,
    .HAVE_FMODF = true,
    .HAVE_ISINF = true,
    .HAVE_ISINFF = false,
    .HAVE_ISINF_FLOAT_MACRO = true,
    .HAVE_ISNAN = true,
    .HAVE_ISNANF = false,
    .HAVE_ISNAN_FLOAT_MACRO = true,
    .HAVE_LOG = true,
    .HAVE_LOGF = true,
    .HAVE_LOG10 = true,
    .HAVE_LOG10F = true,
    .HAVE_LROUND = true,
    .HAVE_LROUNDF = true,
    .HAVE_MODF = true,
    .HAVE_MODFF = true,
    .HAVE_POW = true,
    .HAVE_POWF = true,
    .HAVE_ROUND = true,
    .HAVE_ROUNDF = true,
    .HAVE_SCALBN = true,
    .HAVE_SCALBNF = true,
    .HAVE_SIN = true,
    .HAVE_SINF = true,
    .HAVE_SQRT = true,
    .HAVE_SQRTF = true,
    .HAVE_TAN = true,
    .HAVE_TANF = true,
    .HAVE_TRUNC = true,
    .HAVE_TRUNCF = true,
    .HAVE__FSEEKI64 = false,
    .HAVE_FOPEN64 = false,
    .HAVE_FSEEKO = true,
    .HAVE_FSEEKO64 = false,
    .HAVE_MEMFD_CREATE = false,
    .HAVE_POSIX_FALLOCATE = false,
    .HAVE_SIGACTION = false,
    .HAVE_SIGTIMEDWAIT = false,
    .HAVE_SA_SIGACTION = false,
    .HAVE_ST_MTIM = false,
    .HAVE_SETJMP = false,
    .HAVE_NANOSLEEP = false,
    .HAVE_GMTIME_R = false,
    .HAVE_LOCALTIME_R = false,
    .HAVE_NL_LANGINFO = false,
    .HAVE_SYSCONF = false,
    .HAVE_SYSCTLBYNAME = false,
    .HAVE_CLOCK_GETTIME = false,
    .HAVE_GETPAGESIZE = false,
    .HAVE_ICONV = false,
    .SDL_USE_LIBICONV = false,
    .HAVE_PTHREAD_CONDATTR_SETCLOCK = false,
    .HAVE_PTHREAD_SETNAME_NP = false,
    .HAVE_PTHREAD_SET_NAME_NP = false,
    .HAVE_SEM_CLOCKWAIT = false,
    .HAVE_SEM_CLOCKWAIT_NP = false,
    .HAVE_SEM_TIMEDWAIT = false,
    .HAVE_GETAUXVAL = false,
    .HAVE_ELF_AUX_INFO = false,
    .HAVE_PPOLL = false,
    .HAVE__EXIT = true,
    .HAVE_GETRESUID = false,
    .HAVE_GETRESGID = false,
    .HAVE_DBUS_DBUS_H = false,
    .HAVE_FCITX = false,
    .HAVE_IBUS_IBUS_H = false,
    .HAVE_INOTIFY_INIT1 = false,
    .HAVE_INOTIFY = false,
    .HAVE_LIBUSB = false,
    .HAVE_O_CLOEXEC = false,
    .HAVE_LINUX_INPUT_H = false,
    .HAVE_LIBUDEV_H = false,
    .HAVE_LIBDECOR_H = false,
    .HAVE_LIBURING_H = false,
    .HAVE_FRIBIDI_H = false,
    .SDL_FRIBIDI_DYNAMIC = false,
    .HAVE_LIBTHAI_H = false,
    .SDL_LIBTHAI_DYNAMIC = false,
    .HAVE_DDRAW_H = false,
    .HAVE_DSOUND_H = false,
    .HAVE_DINPUT_H = false,
    .HAVE_XINPUT_H = false,
    .HAVE_WINDOWS_GAMING_INPUT_H = false,
    .HAVE_GAMEINPUT_H = false,
    .HAVE_DXGI_H = false,
    .HAVE_DXGI1_5_H = false,
    .HAVE_DXGI1_6_H = false,
    .HAVE_MMDEVICEAPI_H = false,
    .HAVE_TPCSHRD_H = false,
    .HAVE_ROAPI_H = false,
    .HAVE_SHELLSCALINGAPI_H = false,
    .USE_POSIX_SPAWN = false,
    .HAVE_POSIX_SPAWN_FILE_ACTIONS_ADDCHDIR = false,
    .HAVE_POSIX_SPAWN_FILE_ACTIONS_ADDCHDIR_NP = false,
    .SDL_DISABLE_DLOPEN_NOTES = false,
    .SDL_DEFAULT_ASSERT_LEVEL_CONFIGURED = false,
    .SDL_DEFAULT_ASSERT_LEVEL = null,
    .SDL_AUDIO_DISABLED = false,
    .SDL_VIDEO_DISABLED = false,
    .SDL_GPU_DISABLED = false,
    .SDL_RENDER_DISABLED = false,
    .SDL_CAMERA_DISABLED = false,
    .SDL_JOYSTICK_DISABLED = false,
    .SDL_HAPTIC_DISABLED = false,
    .SDL_HIDAPI_DISABLED = false,
    .SDL_POWER_DISABLED = false,
    .SDL_SENSOR_DISABLED = false,
    .SDL_DIALOG_DISABLED = false,
    .SDL_THREADS_DISABLED = false,
    .SDL_AUDIO_DRIVER_ALSA = false,
    .SDL_AUDIO_DRIVER_ALSA_DYNAMIC = false,
    .SDL_AUDIO_DRIVER_OPENSLES = false,
    .SDL_AUDIO_DRIVER_AAUDIO = false,
    .SDL_AUDIO_DRIVER_COREAUDIO = false,
    .SDL_AUDIO_DRIVER_DISK = true,
    .SDL_AUDIO_DRIVER_DSOUND = false,
    .SDL_AUDIO_DRIVER_DUMMY = true,
    .SDL_AUDIO_DRIVER_EMSCRIPTEN = false,
    .SDL_AUDIO_DRIVER_HAIKU = false,
    .SDL_AUDIO_DRIVER_JACK = false,
    .SDL_AUDIO_DRIVER_JACK_DYNAMIC = false,
    .SDL_AUDIO_DRIVER_NETBSD = false,
    .SDL_AUDIO_DRIVER_OSS = false,
    .SDL_AUDIO_DRIVER_PIPEWIRE = false,
    .SDL_AUDIO_DRIVER_PIPEWIRE_DYNAMIC = false,
    .SDL_AUDIO_DRIVER_PULSEAUDIO = false,
    .SDL_AUDIO_DRIVER_PULSEAUDIO_DYNAMIC = false,
    .SDL_AUDIO_DRIVER_SNDIO = false,
    .SDL_AUDIO_DRIVER_SNDIO_DYNAMIC = false,
    .SDL_AUDIO_DRIVER_WASAPI = false,
    .SDL_AUDIO_DRIVER_VITA = false,
    .SDL_AUDIO_DRIVER_PSP = false,
    .SDL_AUDIO_DRIVER_PS2 = false,
    .SDL_AUDIO_DRIVER_N3DS = false,
    .SDL_AUDIO_DRIVER_NGAGE = false,
    .SDL_AUDIO_DRIVER_QNX = false,
    .SDL_AUDIO_DRIVER_PRIVATE = false,
    .SDL_INPUT_LINUXEV = false,
    .SDL_INPUT_LINUXKD = false,
    .SDL_INPUT_FBSDKBIO = false,
    .SDL_INPUT_WSCONS = false,
    .SDL_HAVE_MACHINE_JOYSTICK_H = false,
    .SDL_JOYSTICK_ANDROID = false,
    .SDL_JOYSTICK_DINPUT = false,
    .SDL_JOYSTICK_DUMMY = false,
    .SDL_JOYSTICK_EMSCRIPTEN = false,
    .SDL_JOYSTICK_GAMEINPUT = false,
    .SDL_JOYSTICK_HAIKU = false,
    .SDL_JOYSTICK_HIDAPI = true,
    .SDL_JOYSTICK_IOKIT = false,
    .SDL_JOYSTICK_LINUX = false,
    .SDL_JOYSTICK_MFI = false,
    .SDL_JOYSTICK_N3DS = false,
    .SDL_JOYSTICK_PS2 = false,
    .SDL_JOYSTICK_PSP = false,
    .SDL_JOYSTICK_RAWINPUT = false,
    .SDL_JOYSTICK_USBHID = false,
    .SDL_JOYSTICK_VIRTUAL = true,
    .SDL_JOYSTICK_VITA = false,
    .SDL_JOYSTICK_WGI = false,
    .SDL_JOYSTICK_XINPUT = false,
    .SDL_JOYSTICK_PRIVATE = false,
    .SDL_HAPTIC_DUMMY = false,
    .SDL_HAPTIC_LINUX = false,
    .SDL_HAPTIC_IOKIT = false,
    .SDL_HAPTIC_DINPUT = false,
    .SDL_HAPTIC_ANDROID = false,
    .SDL_HAPTIC_PRIVATE = false,
    .SDL_LIBUSB_DYNAMIC = false,
    .SDL_UDEV_DYNAMIC = false,
    .SDL_PROCESS_DUMMY = false,
    .SDL_PROCESS_POSIX = false,
    .SDL_PROCESS_WINDOWS = false,
    .SDL_PROCESS_PRIVATE = false,
    .SDL_SENSOR_ANDROID = false,
    .SDL_SENSOR_COREMOTION = false,
    .SDL_SENSOR_WINDOWS = false,
    .SDL_SENSOR_DUMMY = false,
    .SDL_SENSOR_VITA = false,
    .SDL_SENSOR_N3DS = false,
    .SDL_SENSOR_EMSCRIPTEN = false,
    .SDL_SENSOR_PRIVATE = false,
    .SDL_LOADSO_DLOPEN = false,
    .SDL_LOADSO_DUMMY = false,
    .SDL_LOADSO_WINDOWS = false,
    .SDL_LOADSO_PRIVATE = false,
    .SDL_THREAD_GENERIC_COND_SUFFIX = false,
    .SDL_THREAD_GENERIC_RWLOCK_SUFFIX = false,
    .SDL_THREAD_PTHREAD = false,
    .SDL_THREAD_PTHREAD_RECURSIVE_MUTEX = false,
    .SDL_THREAD_PTHREAD_RECURSIVE_MUTEX_NP = false,
    .SDL_THREAD_WINDOWS = false,
    .SDL_THREAD_VITA = false,
    .SDL_THREAD_PSP = false,
    .SDL_THREAD_PS2 = false,
    .SDL_THREAD_N3DS = false,
    .SDL_THREAD_PRIVATE = false,
    .SDL_TIME_UNIX = false,
    .SDL_TIME_WINDOWS = false,
    .SDL_TIME_VITA = false,
    .SDL_TIME_PSP = false,
    .SDL_TIME_PS2 = false,
    .SDL_TIME_N3DS = false,
    .SDL_TIME_NGAGE = false,
    .SDL_TIME_PRIVATE = false,
    .SDL_TIMER_HAIKU = false,
    .SDL_TIMER_UNIX = false,
    .SDL_TIMER_WINDOWS = false,
    .SDL_TIMER_VITA = false,
    .SDL_TIMER_PSP = false,
    .SDL_TIMER_PS2 = false,
    .SDL_TIMER_N3DS = false,
    .SDL_TIMER_PRIVATE = false,
    .SDL_VIDEO_DRIVER_ANDROID = false,
    .SDL_VIDEO_DRIVER_COCOA = false,
    .SDL_VIDEO_DRIVER_DUMMY = true,
    .SDL_VIDEO_DRIVER_EMSCRIPTEN = false,
    .SDL_VIDEO_DRIVER_HAIKU = false,
    .SDL_VIDEO_DRIVER_KMSDRM = false,
    .SDL_VIDEO_DRIVER_KMSDRM_DYNAMIC = false,
    .SDL_VIDEO_DRIVER_KMSDRM_DYNAMIC_GBM = false,
    .SDL_VIDEO_DRIVER_N3DS = false,
    .SDL_VIDEO_DRIVER_NGAGE = false,
    .SDL_VIDEO_DRIVER_OFFSCREEN = true,
    .SDL_VIDEO_DRIVER_PS2 = false,
    .SDL_VIDEO_DRIVER_PSP = false,
    .SDL_VIDEO_DRIVER_RISCOS = false,
    .SDL_VIDEO_DRIVER_ROCKCHIP = false,
    .SDL_VIDEO_DRIVER_RPI = false,
    .SDL_VIDEO_DRIVER_UIKIT = false,
    .SDL_VIDEO_DRIVER_VITA = false,
    .SDL_VIDEO_DRIVER_VIVANTE = false,
    .SDL_VIDEO_DRIVER_VIVANTE_VDK = false,
    .SDL_VIDEO_DRIVER_OPENVR = false,
    .SDL_VIDEO_DRIVER_WAYLAND = false,
    .SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC = false,
    .SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_CURSOR = false,
    .SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_EGL = false,
    .SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_LIBDECOR = false,
    .SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_XKBCOMMON = false,
    .SDL_VIDEO_DRIVER_WINDOWS = false,
    .SDL_VIDEO_DRIVER_X11 = false,
    .SDL_VIDEO_DRIVER_X11_DYNAMIC = false,
    .SDL_VIDEO_DRIVER_X11_DYNAMIC_XCURSOR = false,
    .SDL_VIDEO_DRIVER_X11_DYNAMIC_XEXT = false,
    .SDL_VIDEO_DRIVER_X11_DYNAMIC_XFIXES = false,
    .SDL_VIDEO_DRIVER_X11_DYNAMIC_XINPUT2 = false,
    .SDL_VIDEO_DRIVER_X11_DYNAMIC_XRANDR = false,
    .SDL_VIDEO_DRIVER_X11_DYNAMIC_XSS = false,
    .SDL_VIDEO_DRIVER_X11_DYNAMIC_XTEST = false,
    .SDL_VIDEO_DRIVER_X11_HAS_XKBLIB = false,
    .SDL_VIDEO_DRIVER_X11_SUPPORTS_GENERIC_EVENTS = false,
    .SDL_VIDEO_DRIVER_X11_XCURSOR = false,
    .SDL_VIDEO_DRIVER_X11_XDBE = false,
    .SDL_VIDEO_DRIVER_X11_XFIXES = false,
    .SDL_VIDEO_DRIVER_X11_XINPUT2 = false,
    .SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_MULTITOUCH = false,
    .SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_SCROLLINFO = false,
    .SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_GESTURE = false,
    .SDL_VIDEO_DRIVER_X11_XRANDR = false,
    .SDL_VIDEO_DRIVER_X11_XSCRNSAVER = false,
    .SDL_VIDEO_DRIVER_X11_XSHAPE = false,
    .SDL_VIDEO_DRIVER_X11_XSYNC = false,
    .SDL_VIDEO_DRIVER_X11_XTEST = false,
    .SDL_VIDEO_DRIVER_QNX = false,
    .SDL_VIDEO_DRIVER_PRIVATE = false,
    .SDL_VIDEO_RENDER_D3D = false,
    .SDL_VIDEO_RENDER_D3D11 = false,
    .SDL_VIDEO_RENDER_D3D12 = false,
    .SDL_VIDEO_RENDER_GPU = true,
    .SDL_VIDEO_RENDER_METAL = false,
    .SDL_VIDEO_RENDER_VULKAN = true,
    .SDL_VIDEO_RENDER_OGL = true,
    .SDL_VIDEO_RENDER_OGL_ES2 = true,
    .SDL_VIDEO_RENDER_NGAGE = false,
    .SDL_VIDEO_RENDER_PS2 = false,
    .SDL_VIDEO_RENDER_PSP = false,
    .SDL_VIDEO_RENDER_VITA_GXM = false,
    .SDL_VIDEO_RENDER_PRIVATE = false,
    .SDL_VIDEO_OPENGL = true,
    .SDL_VIDEO_OPENGL_ES = false,
    .SDL_VIDEO_OPENGL_ES2 = true,
    .SDL_VIDEO_OPENGL_CGL = false,
    .SDL_VIDEO_OPENGL_GLX = false,
    .SDL_VIDEO_OPENGL_WGL = false,
    .SDL_VIDEO_OPENGL_EGL = true,
    .SDL_VIDEO_STATIC_ANGLE = false,
    .SDL_VIDEO_VULKAN = true,
    .SDL_VIDEO_METAL = false,
    .SDL_GPU_D3D11 = false,
    .SDL_GPU_D3D12 = false,
    .SDL_GPU_VULKAN = true,
    .SDL_GPU_METAL = false,
    .SDL_GPU_PRIVATE = false,
    .SDL_POWER_ANDROID = false,
    .SDL_POWER_LINUX = false,
    .SDL_POWER_WINDOWS = false,
    .SDL_POWER_MACOSX = false,
    .SDL_POWER_UIKIT = false,
    .SDL_POWER_HAIKU = false,
    .SDL_POWER_EMSCRIPTEN = false,
    .SDL_POWER_HARDWIRED = false,
    .SDL_POWER_VITA = false,
    .SDL_POWER_PSP = false,
    .SDL_POWER_N3DS = false,
    .SDL_POWER_PRIVATE = false,
    .SDL_FILESYSTEM_ANDROID = false,
    .SDL_FILESYSTEM_HAIKU = false,
    .SDL_FILESYSTEM_COCOA = false,
    .SDL_FILESYSTEM_DUMMY = false,
    .SDL_FILESYSTEM_RISCOS = false,
    .SDL_FILESYSTEM_UNIX = false,
    .SDL_FILESYSTEM_WINDOWS = false,
    .SDL_FILESYSTEM_EMSCRIPTEN = false,
    .SDL_FILESYSTEM_VITA = false,
    .SDL_FILESYSTEM_PSP = false,
    .SDL_FILESYSTEM_PS2 = false,
    .SDL_FILESYSTEM_N3DS = false,
    .SDL_FILESYSTEM_PRIVATE = false,
    .SDL_STORAGE_STEAM = true,
    .SDL_STORAGE_PRIVATE = false,
    .SDL_FSOPS_POSIX = false,
    .SDL_FSOPS_WINDOWS = false,
    .SDL_FSOPS_DUMMY = false,
    .SDL_FSOPS_PRIVATE = false,
    .SDL_CAMERA_DRIVER_DUMMY = true,
    .SDL_CAMERA_DRIVER_V4L2 = false,
    .SDL_CAMERA_DRIVER_COREMEDIA = false,
    .SDL_CAMERA_DRIVER_ANDROID = false,
    .SDL_CAMERA_DRIVER_EMSCRIPTEN = false,
    .SDL_CAMERA_DRIVER_MEDIAFOUNDATION = false,
    .SDL_CAMERA_DRIVER_PIPEWIRE = false,
    .SDL_CAMERA_DRIVER_PIPEWIRE_DYNAMIC = false,
    .SDL_CAMERA_DRIVER_VITA = false,
    .SDL_CAMERA_DRIVER_PRIVATE = false,
    .SDL_DIALOG_DUMMY = false,
    .SDL_TRAY_DUMMY = false,
    .SDL_ALTIVEC_BLITTERS = false,
    .DYNAPI_NEEDS_DLOPEN = false,
    .SDL_USE_IME = false,
    .SDL_DISABLE_WINDOWS_IME = false,
    .SDL_GDK_TEXTINPUT = false,
    .SDL_IPHONE_KEYBOARD = false,
    .SDL_IPHONE_LAUNCHSCREEN = false,
    .SDL_VIDEO_VITA_PIB = false,
    .SDL_VIDEO_VITA_PVR = false,
    .SDL_VIDEO_VITA_PVR_OGL = false,
    .SDL_EMSCRIPTEN_PERSISTENT_PATH_STRING = false,
    .SDL_XKBCOMMON_VERSION_MAJOR = null,
    .SDL_XKBCOMMON_VERSION_MINOR = null,
    .SDL_XKBCOMMON_VERSION_PATCH = null,
    .SDL_LIBDECOR_VERSION_MAJOR = null,
    .SDL_LIBDECOR_VERSION_MINOR = null,
    .SDL_LIBDECOR_VERSION_PATCH = null,
};

/// The SIMD keys. SDL's CMake checks only the instruction sets of the
/// target's own CPU family and disables the rest (SDL_DISABLE_*). Clang
/// supports every set of its own family, so none of those is disabled.
fn simdConfig(arch: std.Target.Cpu.Arch) SimdConfig {
    const x86 = arch.isX86();
    const arm = arch.isArm() or arch.isAarch64();
    const loongarch = arch.isLoongarch();
    return .{
        .SDL_DISABLE_SSE = !x86,
        .SDL_DISABLE_SSE2 = !x86,
        .SDL_DISABLE_SSE3 = !x86,
        .SDL_DISABLE_SSE4_1 = !x86,
        .SDL_DISABLE_SSE4_2 = !x86,
        .SDL_DISABLE_AVX = !x86,
        .SDL_DISABLE_AVX2 = !x86,
        .SDL_DISABLE_AVX512F = !x86,
        .SDL_DISABLE_MMX = !x86,
        .SDL_DISABLE_LSX = !loongarch,
        .SDL_DISABLE_LASX = !loongarch,
        .SDL_DISABLE_NEON = !arm,
    };
}

const SimdConfig = struct {
    SDL_DISABLE_SSE: bool,
    SDL_DISABLE_SSE2: bool,
    SDL_DISABLE_SSE3: bool,
    SDL_DISABLE_SSE4_1: bool,
    SDL_DISABLE_SSE4_2: bool,
    SDL_DISABLE_AVX: bool,
    SDL_DISABLE_AVX2: bool,
    SDL_DISABLE_AVX512F: bool,
    SDL_DISABLE_MMX: bool,
    SDL_DISABLE_LSX: bool,
    SDL_DISABLE_LASX: bool,
    SDL_DISABLE_NEON: bool,
};

/// macOS and iOS: the keys SDL's CMake turns on for both beyond the base
/// table. SDL_SYSTEM_ICONV defaults off on Apple, so HAVE_ICONV stays off and
/// SDL uses its own iconv. MFi is on because GameController and CoreHaptics
/// are in both SDKs.
const apple_config = .{
    .HAVE_ALLOCA_H = true,
    .HAVE_ICONV_H = true,
    .HAVE_DLOPEN = true,
    .HAVE_GETHOSTNAME = true,
    .HAVE_SETENV = true,
    .HAVE_UNSETENV = true,
    .HAVE_BCOPY = true,
    .HAVE_WCSLCPY = true,
    .HAVE_WCSLCAT = true,
    .HAVE_STRLCPY = true,
    .HAVE_STRLCAT = true,
    .HAVE_INDEX = true,
    .HAVE_RINDEX = true,
    .HAVE_STRNSTR = true,
    .HAVE_SIGACTION = true,
    .HAVE_SETJMP = true,
    .HAVE_NANOSLEEP = true,
    .HAVE_GMTIME_R = true,
    .HAVE_LOCALTIME_R = true,
    .HAVE_NL_LANGINFO = true,
    .HAVE_SYSCONF = true,
    .HAVE_SYSCTLBYNAME = true,
    .HAVE_GETPAGESIZE = true,
    .HAVE_PTHREAD_SETNAME_NP = true,
    .HAVE_O_CLOEXEC = true,
    .SDL_AUDIO_DRIVER_COREAUDIO = true,
    .SDL_JOYSTICK_MFI = true,
    .SDL_PROCESS_POSIX = true,
    .SDL_LOADSO_DLOPEN = true,
    .SDL_THREAD_PTHREAD = true,
    .SDL_THREAD_PTHREAD_RECURSIVE_MUTEX = true,
    .SDL_TIME_UNIX = true,
    .SDL_TIMER_UNIX = true,
    .SDL_VIDEO_RENDER_METAL = true,
    .SDL_VIDEO_METAL = true,
    .SDL_GPU_METAL = true,
    .SDL_FILESYSTEM_COCOA = true,
    .SDL_FSOPS_POSIX = true,
    .SDL_CAMERA_DRIVER_COREMEDIA = true,
    .DYNAPI_NEEDS_DLOPEN = true,
};

/// macOS (x86_64 and aarch64 alike), applied on top of `apple_config`.
const macos_config = .{
    .HAVE_POSIX_SPAWN_FILE_ACTIONS_ADDCHDIR = true,
    .HAVE_POSIX_SPAWN_FILE_ACTIONS_ADDCHDIR_NP = true,
    .SDL_JOYSTICK_IOKIT = true,
    .SDL_HAPTIC_IOKIT = true,
    .SDL_SENSOR_DUMMY = true,
    .SDL_VIDEO_DRIVER_COCOA = true,
    .SDL_VIDEO_OPENGL_CGL = true,
    .SDL_POWER_MACOSX = true,
};

/// iOS (device and simulator alike), applied on top of `apple_config`. The keys
/// the base table has on and iOS does not are desktop OpenGL, EGL, whose place
/// EAGL takes there, and Steam storage.
const ios_config = .{
    .SDL_HAPTIC_DUMMY = true,
    .SDL_SENSOR_COREMOTION = true,
    .SDL_VIDEO_DRIVER_UIKIT = true,
    .SDL_VIDEO_OPENGL_ES = true,
    .SDL_POWER_UIKIT = true,
    .SDL_DIALOG_DUMMY = true,
    .SDL_TRAY_DUMMY = true,
    .SDL_IPHONE_KEYBOARD = true,
    .SDL_IPHONE_LAUNCHSCREEN = true,
    .SDL_VIDEO_RENDER_OGL = false,
    .SDL_VIDEO_OPENGL = false,
    .SDL_VIDEO_OPENGL_EGL = false,
    .SDL_STORAGE_STEAM = false,
};

/// Windows, gnu ABI (x86_64 and aarch64 alike): the keys SDL's CMake turns on
/// beyond the base table, with the mingw-w64 headers Zig ships.
const windows_config = .{
    .HAVE_MALLOC_H = true,
    .HAVE__STRREV = true,
    .HAVE_ITOA = true,
    .HAVE__LTOA = true,
    .HAVE__ULTOA = true,
    .HAVE__I64TOA = true,
    .HAVE__UI64TOA = true,
    .HAVE__COPYSIGN = true,
    .HAVE__FSEEKI64 = true,
    .HAVE_FOPEN64 = true,
    .HAVE_FSEEKO64 = true,
    .HAVE_DDRAW_H = true,
    .HAVE_DSOUND_H = true,
    .HAVE_DINPUT_H = true,
    .HAVE_XINPUT_H = true,
    .HAVE_DXGI_H = true,
    .HAVE_DXGI1_5_H = true,
    .HAVE_DXGI1_6_H = true,
    .HAVE_MMDEVICEAPI_H = true,
    .HAVE_TPCSHRD_H = true,
    .HAVE_ROAPI_H = true,
    .HAVE_SHELLSCALINGAPI_H = true,
    .SDL_AUDIO_DRIVER_DSOUND = true,
    .SDL_AUDIO_DRIVER_WASAPI = true,
    .SDL_JOYSTICK_DINPUT = true,
    .SDL_JOYSTICK_RAWINPUT = true,
    .SDL_JOYSTICK_XINPUT = true,
    .SDL_HAPTIC_DINPUT = true,
    .SDL_PROCESS_WINDOWS = true,
    .SDL_SENSOR_WINDOWS = true,
    .SDL_LOADSO_WINDOWS = true,
    .SDL_THREAD_GENERIC_COND_SUFFIX = true,
    .SDL_THREAD_GENERIC_RWLOCK_SUFFIX = true,
    .SDL_THREAD_WINDOWS = true,
    .SDL_TIME_WINDOWS = true,
    .SDL_TIMER_WINDOWS = true,
    .SDL_VIDEO_DRIVER_WINDOWS = true,
    .SDL_VIDEO_RENDER_D3D = true,
    .SDL_VIDEO_RENDER_D3D11 = true,
    .SDL_VIDEO_RENDER_D3D12 = true,
    .SDL_VIDEO_OPENGL_WGL = true,
    .SDL_GPU_D3D12 = true,
    .SDL_POWER_WINDOWS = true,
    .SDL_FILESYSTEM_WINDOWS = true,
    .SDL_FSOPS_WINDOWS = true,
    .SDL_CAMERA_DRIVER_MEDIAFOUNDATION = true,
};

/// Windows, msvc ABI, applied on top of `windows_config`. An msvc target
/// builds only on a Windows host with the Windows SDK, where CI tests it. This
/// follows SDL's CMake checks against the UCRT and the Windows SDK. They find
/// no strings.h, no strtok_r, and none of mingw's fseeko/fseeko64/fopen64.
/// itoa needs oldnames.lib, so SDL's own is used. The Windows SDK ships
/// windows.gaming.input.h, so Windows.Gaming.Input is on.
const windows_msvc_config = .{
    .HAVE_STRINGS_H = false,
    .HAVE_STRTOK_R = false,
    .HAVE_ITOA = false,
    .HAVE_FSEEKO = false,
    .HAVE_FSEEKO64 = false,
    .HAVE_FOPEN64 = false,
    .HAVE_WINDOWS_GAMING_INPUT_H = true,
    .SDL_JOYSTICK_WGI = true,
};
