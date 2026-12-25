//! Compiles what build/linux/config.zig says each Linux target has, with Zig's
//! C compiler and libc headers: build/linux/probes.c, and build/linux/configured.c
//! for the headers the build configures. The programs are linked, not run.
//!
//! Development only: a consumer's build does not run this file.
const std = @import("std");
const config = @import("config.zig");

/// The four targets at Zig's default glibc, the oldest glibc Zig links, and
/// each version that turns a key on.
const targets = [_][]const u8{
    "x86_64-linux-gnu",      "aarch64-linux-gnu",
    "x86_64-linux-musl",     "aarch64-linux-musl",
    "x86_64-linux-gnu.2.17", "x86_64-linux-gnu.2.27",
    "x86_64-linux-gnu.2.29", "x86_64-linux-gnu.2.30",
    "x86_64-linux-gnu.2.38",
};

/// SDL's CMake compiles these alone, and the headers of OpenGL and of OpenGL ES
/// do not go together. Its check for OpenGL also includes Mesa's GL/glext.h. No
/// source of SDL's reads that one on Linux, so third_party/ does not have it:
/// GL/gl.h is told to leave it out, and GL/glx.h comes after SDL's own OpenGL
/// header, whose types it needs, as in SDL's sources.
const includes = [_]struct { keys: []const []const u8, source: []const u8 }{
    .{ .keys = &.{ "SDL_VIDEO_OPENGL", "SDL_VIDEO_RENDER_OGL" }, .source = "#define GL_GLEXT_LEGACY\n#include <GL/gl.h>\n" },
    .{ .keys = &.{"SDL_VIDEO_OPENGL_GLX"}, .source = "#include <SDL3/SDL_opengl.h>\n#include <GL/glx.h>\n" },
    .{
        .keys = &.{"SDL_VIDEO_OPENGL_EGL"},
        .source = "#define EGL_API_FB\n#define MESA_EGL_NO_X11_HEADERS\n#define EGL_NO_X11\n#include <EGL/egl.h>\n#include <EGL/eglext.h>\n",
    },
    .{ .keys = &.{ "SDL_VIDEO_OPENGL_ES2", "SDL_VIDEO_RENDER_OGL_ES2" }, .source = "#include <GLES2/gl2.h>\n#include <GLES2/gl2ext.h>\n" },
};

/// Defines that are on with no probe, though SDL's CMake looks for a header.
/// SDL's sources include `GLES/gl.h` only in a build without desktop OpenGL, so
/// third_party/ does not have it.
pub const not_compiled = [_][]const u8{"SDL_VIDEO_OPENGL_ES"};

/// Whether a probe names `key`.
pub fn covers(key: []const u8) bool {
    for (includes) |i| for (i.keys) |k| if (std.mem.eql(u8, k, key)) return true;
    var words = std.mem.tokenizeAny(u8, @embedFile("probes.c"), " \t\n(),;");
    while (words.next()) |word| if (std.mem.eql(u8, word, key)) return true;
    return false;
}

/// Makes `step` build the probes for each of `targets`. `addHeaders` puts the
/// include directories of SDL's Linux build on a module.
pub fn add(
    b: *std.Build,
    step: *std.Build.Step,
    sdl: *std.Build.Dependency,
    addHeaders: *const fn (*std.Build, *std.Build.Dependency, *std.Build.Module, std.Build.ResolvedTarget) void,
    package: *std.Build,
) void {
    const written = b.addWriteFiles();
    var sources: [includes.len]std.Build.LazyPath = undefined;
    for (&sources, includes) |*source, i| source.* = written.add(b.fmt("{s}.c", .{i.keys[0]}), i.source);
    for (targets) |triple| {
        const target = b.resolveTargetQuery(std.Target.Query.parse(.{ .arch_os_abi = triple }) catch |err|
            std.process.fatal("zplatform: the probes' target {s}: {t}", .{ triple, err }));
        const module = b.createModule(.{ .target = target, .optimize = .debug, .link_libc = true, .sanitize_c = .off });
        const config_h = b.addConfigHeader(.{
            .style = .{ .cmake = sdl.path("include/build_config/SDL_build_config.h.cmake") },
            .include_path = "SDL_build_config.h",
        }, .{});
        config.apply(config_h, target.result);
        module.addConfigHeader(config_h);
        module.addIncludePath(sdl.path("include"));
        addHeaders(package, sdl, module, target);
        // -D_GNU_SOURCE as SDL's CMake checks with it, and -D_REENTRANT as its
        // thread checks do.
        const flags = [_][]const u8{ "-D_GNU_SOURCE=1", "-D_REENTRANT", "-Werror=format" };
        module.addCSourceFiles(.{ .root = package.path("build/linux"), .files = &.{ "probes.c", "configured.c" }, .flags = &flags });
        for (sources) |source| module.addCSourceFile(.{ .file = source, .flags = &flags });
        const program = b.addExecutable(.{ .name = b.fmt("linux-probes-{s}", .{triple}), .root_module = module });
        // Zig links a program only when something asks for its file.
        _ = program.getEmittedBin();
        step.dependOn(&program.step);
    }
}
