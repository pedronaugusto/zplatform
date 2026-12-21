//! The ABI check's build: `src/testing/abi.zig`, compiled and never linked,
//! and `src/testing/abi_macros_test.zig`, run, over `zplatform.c` and the
//! API's types, against SDL's own `SDL3/SDL.h`, with `SDL3/SDL_vulkan.h` and
//! `SDL3/SDL_main.h` which `SDL.h` does not include, as translate-c reads them from the pinned
//! `sdl` dependency, with SDL's export list and each header's functions for
//! the completeness checks, and the macro shim `src/testing/abi_macros.c`
//! compiled by C against the same headers.
const std = @import("std");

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
/// sources of `package` and the pinned `sdl`.
pub fn inputs(
    b: *std.Build,
    package: *std.Build,
    sdl: *std.Build.Dependency,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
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
    header.addIncludePath(sdl.path("include"));
    header.defineCMacro("ZP_ABI_PROTOTYPES", "1");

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
    list.addDirectoryArg2(sdl.path("include/SDL3"), .{});
    list.addFileArg(shim);
    return .{ .header = header.getOutput(), .lists = list.addOutputFileArg2("sdl_lists.zig", .{}) };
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
    sdl: *std.Build.Dependency,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) Check {
    // The two modules that declare externs, the API's and SDL's translated
    // header, are stripped. The check's own modules keep their debug info,
    // which glint's lint reads.
    // The API, rooted at `src/zplatform.zig`, holds the raw layer as `c`: the
    // check reaches both through it, since one file cannot be in two modules.
    const api = b.createModule(.{
        .root_source_file = package.path("src/zplatform.zig"),
        .target = target,
        .optimize = optimize,
        .strip = true,
        .imports = &.{
            .{ .name = "aegis", .module = package.dependency("aegis", .{ .target = target, .optimize = optimize }).module("aegis") },
        },
    });
    const shim = package.path("src/testing/abi_macros.c");
    const read = inputs(b, package, sdl, target, optimize);
    const imports: []const std.Build.Module.Import = &.{
        .{ .name = "zplatform", .module = api },
        .{ .name = "sdl_h", .module = b.createModule(.{ .root_source_file = read.header, .target = target, .optimize = optimize, .link_libc = true, .strip = true }) },
        .{ .name = "sdl_lists", .module = b.createModule(.{ .root_source_file = read.lists }) },
    };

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
    declarations.root_module.addAnonymousImport("sdl_dynapi_sym", .{ .root_source_file = sdl.path("src/dynapi/SDL_dynapi.sym") });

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
        // of a file whose declarations the program lists, called or not and
        // stripped or not, and the link then needs all of SDL. LLVM's does not.
        .use_llvm = true,
    });
    // The shim proper: each wrapper calls SDL's macro, and stand-ins for the
    // SDL functions the macros call, since the check links no SDL.
    macros.root_module.addIncludePath(sdl.path("include"));
    macros.root_module.addCSourceFile(.{ .file = shim, .flags = &.{ "-std=c11", "-Wall", "-Wextra", "-Werror" } });
    return .{ .declarations = declarations, .macros = macros };
}
