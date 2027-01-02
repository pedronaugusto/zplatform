//! The ABI check's build: `src/testing/abi.zig`, compiled and never linked,
//! and `src/testing/abi_macros_test.zig`, run, over `zplatform.c` and the
//! API's types, against SDL's own `SDL3/SDL.h`, with `SDL3/SDL_vulkan.h` and
//! `SDL3/SDL_main.h` which `SDL.h` does not include, as translate-c reads them from the SDL
//! `Headers` names, with SDL's export list and each header's functions for
//! the completeness checks, and the macro shim `src/testing/abi_macros.c`
//! compiled by C against the same headers.
//!
//! `addPlatformCheck` does the same for what only Android, iOS and the GDK
//! have, on any host. What iOS has, `addCheck` for an iOS target compares as
//! well, where the host has Apple's SDK.
const std = @import("std");
const android = @import("android.zig");
const sdl_build = @import("sdl.zig");
const sdl_target = @import("target.zig");

/// A platform that has functions of its own, which the headers do not show on
/// the desktop targets.
pub const Platform = struct {
    /// The checks' name for it.
    name: []const u8,
    /// The define SDL's headers test before what it alone has.
    define: []const u8,
    /// The macro that makes SDL's headers set `define` on `header_target`:
    /// the one its compilers set (`SDL_platform_defines.h`), or, for iOS,
    /// `define` itself, since the header reads Apple's SDK for that.
    macro: []const u8,
    /// A target Zig has C headers for, as near the platform's own ABI as
    /// there is, to translate SDL's headers for.
    header_target: std.Target.Query,
    /// The platform's own target, for the wrappers.
    target: std.Target.Query,
    /// Whether that target is the GDK's.
    gdk: bool = false,
};

/// Android, iOS and Microsoft's GDK.
pub const platforms = [_]Platform{
    .{
        .name = "android",
        .define = "SDL_PLATFORM_ANDROID",
        .macro = "ANDROID",
        .header_target = .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .gnu },
        .target = .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .android },
    },
    .{
        .name = "ios",
        .define = "SDL_PLATFORM_IOS",
        .macro = "SDL_PLATFORM_IOS",
        .header_target = .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .gnu },
        .target = .{ .cpu_arch = .aarch64, .os_tag = .ios },
    },
    .{
        .name = "gdk",
        .define = "SDL_PLATFORM_GDK",
        .macro = "_GAMING_DESKTOP",
        .header_target = .{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .gnu },
        .target = .{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .gnu },
        .gdk = true,
    },
};

/// The SDL a check holds the raw layer to.
pub const Headers = struct {
    /// The folder of its public headers, which holds `SDL3`.
    include: std.Build.LazyPath,
    /// Its export list, `src/dynapi/SDL_dynapi.sym` of its source.
    exports: std.Build.LazyPath,
    /// Whether it is the SDL this package pins, whose version and whole export
    /// list the raw layer has.
    pinned: bool = false,

    /// Those of a tree of SDL's sources.
    pub fn of(sdl: *std.Build.Dependency) Headers {
        return .{ .include = sdl.path("include"), .exports = sdl.path("src/dynapi/SDL_dynapi.sym"), .pinned = true };
    }
};

/// What the ABI check compiles against for `target`, beside the package's
/// own sources: SDL's header as translate-c reads it, and the lists
/// `abi_lists.zig` takes from it.
pub const Inputs = struct {
    /// `sdl_h`: the shim's translation, SDL's headers with the wrappers'
    /// prototypes.
    header: std.Build.LazyPath,
    /// `sdl_lists`: the functions each header exports, and the names
    /// translate-c could not render.
    lists: std.Build.LazyPath,
};

/// The translated header and its lists for `target`, made in `b` from the
/// sources of `package` and `sdl`, read as `platform` reads the
/// header when one is given.
pub fn inputs(
    b: *std.Build,
    package: *std.Build,
    sdl: Headers,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    platform: ?Platform,
) Inputs {
    // SDL's headers as translate-c reads them, through the shim, which
    // includes `SDL3/SDL.h`, `SDL3/SDL_vulkan.h` and `SDL3/SDL_main.h`
    // (without the last two their functions and types would have no C twin on
    // any target) and with ZP_ABI_PROTOTYPES adds only its wrappers'
    // prototypes: one translation gives the check both.
    const shim = package.path("src/testing/abi_macros.c");
    const header = b.addTranslateC(.{
        .root_source_file = shim,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    header.addIncludePath(sdl.include);
    // Zig ships macOS's C headers and neither iOS's nor Android's.
    if (target.result.os.tag == .ios) if (sdl_build.appleSdk(b, target.result)) |sdk| header.addSystemIncludePath(sdl_build.sdkHeaders(b, sdk));
    if (target.result.abi.isAndroid()) if (android.findNdk(package)) |ndk| {
        for (android.headers(package, ndk, target.result)) |folder| header.addSystemIncludePath(folder);
        // translate-c searches the host's own headers last, whatever the target.
        header.addSystemIncludePath(package.path("build/android/last"));
        // Clang sets it from the target's API level, and translate-c does not.
        header.defineCMacro("__ANDROID_MIN_SDK_VERSION__", b.fmt("{d}", .{android.apiLevel(target.result)}));
    };
    header.defineCMacro("ZP_ABI_PROTOTYPES", "1");
    if (platform) |only| header.defineCMacro(only.macro, "1");

    // The functions each header exports and the names translate-c could not
    // render, listed by a host program: scanning that much text at compile
    // time costs minutes.
    const lister = b.addExecutable(.{
        .name = "abi_lists",
        .root_module = b.createModule(.{
            .root_source_file = package.path("src/testing/abi_lists.zig"),
            .target = b.graph.host,
            .optimize = .debug,
        }),
    });
    const list = b.addRunArtifact(lister);
    list.addFileArg(header.getOutput());
    list.addDirectoryArg2(sdl.include.path(b, "SDL3"), .{});
    list.addFileArg(shim);
    const lists = list.addOutputFileArg2("sdl_lists.zig", .{});
    if (platform) |only| list.addArg(only.define) else if (!sdl.pinned) list.addArg("other");
    return .{ .header = header.getOutput(), .lists = lists };
}

/// What a check of `target` imports: the API, `sdl_h` and `sdl_lists`.
fn importsOf(b: *std.Build, api: *std.Build.Module, read: Inputs, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) []const std.Build.Module.Import {
    return b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zplatform", .module = api },
        .{ .name = "sdl_h", .module = b.createModule(.{ .root_source_file = read.header, .target = target, .optimize = optimize, .link_libc = true }) },
        .{ .name = "sdl_lists", .module = b.createModule(.{ .root_source_file = read.lists }) },
    }) catch @panic("OOM");
}

/// The API, rooted at `src/zplatform.zig`, without SDL to link. It holds the
/// raw layer as `c`: the checks reach both through it, since one file cannot
/// be in two modules.
fn apiModule(b: *std.Build, package: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, gdk: bool) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = package.path("src/zplatform.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "aegis", .module = package.dependency("aegis", .{ .target = target, .optimize = optimize }).module("aegis") },
            .{ .name = "sdl_target", .module = sdl_target.module(package, gdk) },
        },
    });
}

/// The two halves of the ABI check for one target.
pub const Check = struct {
    /// `src/testing/abi.zig`: every declaration against SDL's header, decided
    /// while it compiles. An object whose file nothing asks for, so Zig
    /// analyzes it and links nothing: it names every function SDL exports,
    /// and a link would have to find them all.
    declarations: *std.Build.Step.Compile,
    /// `src/testing/abi_macros_test.zig`: every `inline fn` called beside C's
    /// own macro. A test program, linked and run.
    macros: *std.Build.Step.Compile,
};

/// The ABI check for `target`, made in `b` from the sources of `package`.
pub fn addCheck(
    b: *std.Build,
    package: *std.Build,
    sdl: Headers,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) Check {
    const shim = package.path("src/testing/abi_macros.c");
    const read = inputs(b, package, sdl, target, optimize, null);
    const imports = importsOf(b, apiModule(b, package, target, optimize, false), read, target, optimize);

    const declarations = b.addObject(.{
        .name = "abi",
        .root_module = b.createModule(.{
            .root_source_file = package.path("src/testing/abi.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = imports,
        }),
    });
    // SDL's export list, which the check reads at compile time.
    declarations.root_module.addAnonymousImport("sdl_dynapi_sym", .{ .root_source_file = sdl.exports });

    const macros = b.addTest(.{
        .name = "abi-macros",
        .root_module = b.createModule(.{
            .root_source_file = package.path("src/testing/abi_macros_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = imports,
        }),
        // Zig's own x86_64 backend writes debug info that names every extern
        // of a file whose declarations the program lists, called or not, also
        // in a stripped module, and the link then needs all of SDL. LLVM's does
        // not.
        .use_llvm = true,
    });
    // The shim proper: each wrapper calls SDL's macro, and stand-ins for the
    // SDL functions the macros call, since the check links no SDL.
    macros.root_module.addIncludePath(sdl.include);
    if (target.result.os.tag == .ios or target.result.abi.isAndroid()) sdl_build.linkSystem(package, macros, target);
    macros.root_module.addCSourceFile(.{ .file = shim, .flags = sdl_build.withSysroot(b, sdl_build.appleSdk(b, target.result), &.{ "-std=c11", "-Wall", "-Wextra", "-Werror" }) });
    return .{ .declarations = declarations, .macros = macros };
}

/// The two halves of a platform's check, both objects whose files nothing
/// asks for: Zig analyzes them, and emits and links nothing.
pub const PlatformCheck = struct {
    /// `src/testing/abi_platform.zig`: what SDL's headers declare for the
    /// platform alone, against the raw layer.
    declarations: *std.Build.Step.Compile,
    /// `src/testing/platform_calls.zig`: the wrappers of it, compiled for
    /// the platform's own target. It asks for no libc, which Zig has for none
    /// of them but the GDK's, and no SDK.
    calls: *std.Build.Step.Compile,
};

/// The check of what only `platform` has, made in `b` from the sources of
/// `package`.
pub fn addPlatformCheck(
    b: *std.Build,
    package: *std.Build,
    sdl: Headers,
    platform: Platform,
    optimize: std.lang.Optimize,
) PlatformCheck {
    const header_target = b.resolveTargetQuery(platform.header_target);
    const read = inputs(b, package, sdl, header_target, optimize, platform);
    const target = b.resolveTargetQuery(platform.target);
    return .{
        .declarations = b.addObject(.{
            .name = b.fmt("abi-{s}", .{platform.name}),
            .root_module = b.createModule(.{
                .root_source_file = package.path("src/testing/abi_platform.zig"),
                .target = header_target,
                .optimize = optimize,
                .link_libc = true,
                .imports = importsOf(b, apiModule(b, package, header_target, optimize, false), read, header_target, optimize),
            }),
        }),
        .calls = b.addObject(.{
            .name = b.fmt("calls-{s}", .{platform.name}),
            .root_module = b.createModule(.{
                .root_source_file = package.path("src/testing/platform_calls.zig"),
                .target = target,
                .optimize = optimize,
                .imports = &.{.{ .name = "zplatform", .module = apiModule(b, package, target, optimize, platform.gdk) }},
            }),
        }),
    };
}
