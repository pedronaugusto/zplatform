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
/// do not go together.
const includes = [_]struct { keys: []const []const u8, source: []const u8 }{
    .{ .keys = &.{ "SDL_VIDEO_OPENGL", "SDL_VIDEO_RENDER_OGL" }, .source = "#include <GL/gl.h>\n#include <GL/glext.h>\n" },
    .{ .keys = &.{"SDL_VIDEO_OPENGL_GLX"}, .source = "#include <GL/glx.h>\n" },
    .{
        .keys = &.{"SDL_VIDEO_OPENGL_EGL"},
        .source = "#define EGL_API_FB\n#define MESA_EGL_NO_X11_HEADERS\n#define EGL_NO_X11\n#include <EGL/egl.h>\n#include <EGL/eglext.h>\n",
    },
    .{ .keys = &.{ "SDL_VIDEO_OPENGL_ES2", "SDL_VIDEO_RENDER_OGL_ES2" }, .source = "#include <GLES2/gl2.h>\n#include <GLES2/gl2ext.h>\n" },
};

/// Defines that are on with no probe, though SDL's CMake looks for a header.
/// SDL's sources include `GLES/gl.h` only in a build without desktop OpenGL, so
/// it is not pinned.
pub const not_compiled = [_][]const u8{"SDL_VIDEO_OPENGL_ES"};

/// Whether a probe names `key`.
pub fn covers(key: []const u8) bool {
    for (includes) |i| for (i.keys) |k| if (std.mem.eql(u8, k, key)) return true;
    var words = std.mem.tokenizeAny(u8, @embedFile("probes.c"), " \t\n(),;");
    while (words.next()) |word| if (std.mem.eql(u8, word, key)) return true;
    return false;
}

/// Makes `step` build the probes for each of `targets`. `addHeaders` puts the
/// include directories of SDL's Linux build on a module, and returns false
/// while a package of them is still to be fetched.
pub fn add(
    b: *std.Build,
    step: *std.Build.Step,
    sdl: *std.Build.Dependency,
    addHeaders: *const fn (*std.Build, *std.Build.Dependency, *std.Build.Module, std.Build.ResolvedTarget) bool,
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
        if (!addHeaders(package, sdl, module, target)) return;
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

/// The upstream files build/linux/configured_test.zig and config_test.zig read,
/// in one directory. Null while a package is still to be fetched.
pub fn inputs(b: *std.Build, package: *std.Build) ?std.Build.LazyPath {
    const dir = b.addWriteFiles();
    const Directory = struct { pin: []const u8, from: []const u8, to: []const u8 };
    for ([_]Directory{
        .{ .pin = "ibus", .from = "src", .to = "ibus" },
        .{ .pin = "glib_glib", .from = "glib", .to = "glib" },
        .{ .pin = "glib_gio", .from = "gio", .to = "gio" },
        .{ .pin = "alsa_lib", .from = "include", .to = "alsa" },
    }) |c| {
        const pin = package.dependencyLazy(c.pin, .{}) catch return null;
        _ = dir.addCopyDirectory(pin.path(c.from), c.to, .{ .include_extensions = &.{ ".h", ".h.in", ".template", "Makefile.am" } });
    }
    const File = struct { pin: []const u8, from: []const u8, to: []const u8 };
    for ([_]File{
        .{ .pin = "fribidi", .from = "meson.build", .to = "fribidi/meson.build" },
        .{ .pin = "fribidi", .from = "gen.tab/unidata/ReadMe.txt", .to = "fribidi/ReadMe.txt" },
        .{ .pin = "alsa_lib", .from = "configure.ac", .to = "alsa/configure.ac" },
        .{ .pin = "alsa_lib", .from = "acinclude.m4", .to = "alsa/acinclude.m4" },
        .{ .pin = "glib_tools", .from = "tools/gen-visibility-macros.py", .to = "glib/gen-visibility-macros.py" },
    }) |c| {
        const pin = package.dependencyLazy(c.pin, .{}) catch return null;
        _ = dir.addCopyFile(pin.path(c.from), c.to);
    }
    // Pinned for these tests only, so it is the development build's own.
    const pulseaudio = b.dependencyLazy("pulseaudio_meson", .{}) catch return null;
    _ = dir.addCopyFile(pulseaudio.path("meson.build"), "sources/pulseaudio/meson.build");
    // The build files the sonames are quoted from, where the pin holds them.
    for (config.packages) |p| for (p.libraries) |l| for (l.source) |q| {
        for (p.pins) |pin| {
            const dep = package.dependencyLazy(pin, .{}) catch return null;
            // glint-ignore: Z026 -- another pin may hold the file; config_test.zig refuses one said to be pinned that none holds
            dep.builder.root.access(b.graph.io, q.file, .{}) catch continue;
            _ = dir.addCopyFile(dep.path(q.file), b.fmt("sources/{s}/{s}", .{ p.pins[0], q.file }));
            break;
        }
    };
    return dir.getDirectory();
}
