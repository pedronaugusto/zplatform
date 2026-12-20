//! The ABI check's build: `src/testing/abi.zig` over `zplatform.c`, against
//! SDL's own `SDL3/SDL.h`, with `SDL3/SDL_vulkan.h` and `SDL3/SDL_main.h`
//! which `SDL.h` does not include, as translate-c reads them from the pinned
//! `sdl` dependency, with SDL's export list and each header's functions for
//! the completeness checks, and the macro shim `src/testing/abi_macros.c`
//! compiled by C against the same headers.
const std = @import("std");

/// The test artifact of the ABI check for `target`. Every comparison is made
/// at compile time, so compiling it for a target checks that target's layout.
pub fn addCheck(
    b: *std.Build,
    sdl: *std.Build.Dependency,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) *std.Build.Step.Compile {
    // Stripped: the check is made at compile time, and debug info would make
    // every extern it inspects a symbol the link must find.
    const raw = b.createModule(.{
        .root_source_file = b.path("src/c.zig"),
        .target = target,
        .optimize = optimize,
        .strip = true,
    });

    // SDL's headers as translate-c reads them, through the shim, which
    // includes `SDL3/SDL.h`, `SDL3/SDL_vulkan.h` and `SDL3/SDL_main.h`
    // (without the last two their functions and types would have no C twin on
    // any target) and with ZP_ABI_PROTOTYPES adds only its wrappers'
    // prototypes: one translation gives the check both.
    const shim = b.path("src/testing/abi_macros.c");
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
            .root_source_file = b.path("src/testing/abi_lists.zig"),
            .target = b.graph.host,
            .optimize = .debug,
        }),
    });
    const list = b.addRunArtifact(lister);
    list.addFileArg(header.getOutput());
    list.addDirectoryArg(sdl.path("include/SDL3"));
    list.addFileArg(shim);
    const lists = list.addOutputFileArg("sdl_lists.zig");

    const check = b.addTest(.{
        .name = "abi",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/testing/abi.zig"),
            .target = target,
            .optimize = optimize,
            .strip = true,
            .link_libc = true,
            .imports = &.{
                .{ .name = "zplatform_c", .module = raw },
                .{ .name = "sdl_h", .module = header.createModule() },
                .{ .name = "sdl_lists", .module = b.createModule(.{ .root_source_file = lists }) },
            },
        }),
    });
    // SDL's export list, which the check reads at compile time.
    check.root_module.addAnonymousImport("sdl_dynapi_sym", .{ .root_source_file = sdl.path("src/dynapi/SDL_dynapi.sym") });
    // The shim proper: each wrapper calls SDL's macro, and stand-ins for the
    // SDL functions the macros call, since the check links no SDL.
    check.root_module.addIncludePath(sdl.path("include"));
    check.root_module.addCSourceFile(.{ .file = shim, .flags = &.{ "-std=c11", "-Wall", "-Wextra", "-Werror" } });
    return check;
}
