//! SDL's Linux build: the system headers SDL compiles against (every library is
//! opened at run time), the headers generated per target, the Wayland protocol
//! code and the Linux-only sources. The keys of SDL_build_config.h are in
//! build/linux/config.zig.
//!
//! Every driver SDL's CMake builds on Linux by default is compiled, each one
//! against the headers of its own upstream. SDL opens every one of those
//! libraries with dlopen() at run time, so the library needs only libc, libm,
//! libdl and libpthread to load.
//!
//! The headers, the templates of the configured ones and the sources of the
//! host tools stand in third_party/, one directory for each project with
//! upstream's paths inside it, so a build fetches none of them.
//! third_party/files.zon lists them, third_party/README.md names their licences,
//! and tools/linux-headers copies them from upstream (UPSTREAM.md). Only the
//! files a build reads are there: an SDL that includes another header does not
//! compile until that header is in the list.
//!
//! Left out, and why:
//!
//! - io_uring asynchronous I/O (src/io/io_uring, HAVE_LIBURING_H). liburing's
//!   tree holds two paths that differ only in case
//!   (man/IO_URING_CHECK_VERSION.3 and man/io_uring_check_version.3, in every
//!   tag to liburing-2.15). liburing's GitHub releases carry no archive, and
//!   both the tag archive and the tarball in its maintainer's snapshot
//!   directory (brick.kernel.dk/snaps/liburing-2.15.tar.gz) hold the same two
//!   paths. The Zig package manager cannot unpack any of them on a
//!   case-insensitive file system (macOS, Windows), so liburing cannot be
//!   pinned, and tools/linux-headers cannot copy from it. SDL falls back to
//!   its generic asynchronous I/O, which it also uses when the kernel refuses
//!   io_uring.
//! - OSS (/dev/dsp). Off by default on Linux in SDL's CMake
//!   (CMakeLists.txt:208-212, SDL_OSS_DEFAULT is OFF for Linux, NetBSD and
//!   OpenBSD); ALSA, PulseAudio and PipeWire cover the same devices.
//! - OpenVR video. Off by default upstream, and it links libEGL directly
//!   (cmake/sdlchecks.cmake CheckOpenVR, `sdl_link_dependency(egl LIBS EGL)`),
//!   which would add a load-time dependency beyond libc.
//! - Raspberry Pi and Rockchip video. Both need vendor headers and libraries
//!   that are not part of any upstream third_party/ holds (the Broadcom
//!   VideoCore SDK; Rockchip's mali/libmali).
//! - Vivante video. ARM32 i.MX only, and needs the vendor's gc_vdk.h.
//! - QNX Screen video and QNX audio. QNX only.
//!
//! musl targets build, with the same drivers. Zig links a musl executable
//! statically by default, and a static musl program cannot dlopen(), so such
//! a program gets only the drivers that need no library: offscreen and dummy
//! video, dummy and disk audio, evdev and hidraw input, V4L2.
const std = @import("std");
const config = @import("linux/config.zig");
const third_party = @import("linux/third_party.zig");

/// The files of third_party/.
const carried: []const third_party.Project = @import("../third_party/files.zon");

// ---------------------------------------------------------------------------
// Versions of the upstreams that the generated headers need. They match the
// versions tools/linux-headers/build.zig.zon pins; a new pin updates its row
// here.

const glib_version = "2.90.3";
const dbus_version = .{ 1, 16, 6 };
const wayland_version = .{ 1, 26, 0 };
const pulseaudio_version = .{ 17, 0 };
const pipewire_version = .{ 1, 6, 12 };
/// pipewire meson.build:24.
const pipewire_api_version = "0.3";
const fribidi_version = .{ 1, 0, 18 };
const alsa_version = "1.2.16.1";
const expat_version = "2.11.0";
const xcursor_version = .{ 1, 2, 3 };

/// A file or directory of third_party/, by its project and path in it.
fn upstream(b: *std.Build, path: []const u8) std.Build.LazyPath {
    return b.path(b.fmt("third_party/{s}", .{path}));
}

/// The generated parts of the build for one target. sdl.zig calls `configure`
/// once per SDL library it builds (the library and the smoke test's copy), so
/// the steps are made once per target and shared.
const Generated = struct {
    /// Headers in their installed layout: the copied ones whose source layout
    /// differs from it, the configured ones and the xcb shim.
    include: std.Build.LazyPath,
    /// The Wayland protocol headers.
    protocols: std.Build.LazyPath,
    /// The Wayland protocol code.
    protocol_sources: []const std.Build.LazyPath,
    /// Both, by file name.
    protocol_files: []const Configured,
    /// Configured headers, by project and path in its build tree.
    configured: []const Configured,
};

const Configured = struct {
    /// "<project>/<path in the upstream build tree>", or a protocol file's name
    name: []const u8,
    file: std.Build.LazyPath,
};

const Memo = struct {
    b: *std.Build,
    triple: []const u8,
    generated: Generated,
};

var memo: std.ArrayList(Memo) = .empty;

/// The host tools; one set per build.
const Tools = struct {
    gen: *std.Build.Step.Compile,
    wayland_scanner: *std.Build.Step.Compile,
    fribidi_gen_unicode_version: *std.Build.Step.Compile,
};

var tools_memo: ?struct { b: *std.Build, tools: Tools } = null;

/// Adds to `module` (SDL's C module) everything a Linux `target` needs, and sets
/// every key of `config_h` (SDL_build_config.h, cmake style) from
/// build/linux/config.zig. Called by `sdl.zig` only when
/// `target.result.os.tag == .linux`.
pub fn configure(
    b: *std.Build,
    sdl: *std.Build.Dependency,
    module: *std.Build.Module,
    config_h: *std.Build.Step.ConfigHeader,
    target: std.Build.ResolvedTarget,
) void {
    const t = target.result;
    if (!t.abi.isGnu() and !t.abi.isMusl()) {
        std.process.fatal("zplatform: a Linux target must use the gnu or musl ABI; the target ABI is {t}", .{t.abi});
    }
    switch (t.cpu.arch) {
        .x86_64, .aarch64 => {},
        else => std.process.fatal(
            "zplatform: SDL's Linux build is for x86_64 and aarch64; the target CPU is {t}",
            .{t.cpu.arch},
        ),
    }

    const generated = generate(b, sdl, target);

    config.apply(config_h, t);

    // CheckPTHREAD (cmake/sdlchecks.cmake) on Linux: -D_REENTRANT, and
    // -pthread at link time, which Zig's libc linking already covers.
    module.addCMacro("_REENTRANT", "1");

    addIncludePaths(b, generated, module);

    const src = sdl.path("src");
    module.addCSourceFiles(.{ .root = src, .files = &linux_sources, .flags = &c_flags });
    for (generated.protocol_sources) |file| {
        module.addCSourceFile(.{ .file = file, .flags = &c_flags });
    }
}

fn addIncludePaths(b: *std.Build, generated: Generated, module: *std.Build.Module) void {
    // Include order: the Wayland protocol headers, the generated and staged
    // headers, then each upstream's own include directory where its layout is
    // the installed one. All are system include directories, as SDL's CMake
    // adds them (sdl_include_directories(PRIVATE SYSTEM ...)): warnings in
    // other projects' headers are not SDL's.
    module.addSystemIncludePath(generated.protocols);
    module.addSystemIncludePath(generated.include);
    // pkg-config's -I for fribidi is <includedir>/fribidi.
    module.addSystemIncludePath(generated.include.path(b, "fribidi"));
    // Each beside the SDL source that includes it, or the header that does.
    for ([_][]const u8{
        // <X11/Xlib.h> and friends: src/video/x11/SDL_x11video.h.
        "libx11/include",
        // <X11/X.h>, <X11/Xproto.h>, the extension protocol headers: via Xlib.h.
        "xorgproto/include",
        // <X11/extensions/Xext.h>, XShm.h, shape.h, sync.h, Xdbe.h: SDL_x11video.h.
        "libxext/include",
        // <X11/extensions/Xrandr.h>: SDL_x11video.h.
        "libxrandr/include",
        // <X11/extensions/Xrender.h>: included by Xrandr.h.
        "libxrender/include",
        // <X11/extensions/XInput2.h>: SDL_x11video.h.
        "libxi/include",
        // <X11/extensions/Xfixes.h>: SDL_x11video.h.
        "libxfixes/include",
        // <X11/extensions/scrnsaver.h>: SDL_x11video.h.
        "libxscrnsaver/include",
        // <X11/extensions/XTest.h>: SDL_x11video.h.
        "libxtst/include",
        // <xkbcommon/xkbcommon.h>: src/video/wayland/SDL_waylanddyn.h, SDL_x11video.h.
        "libxkbcommon/include",
        // wayland-client.h, wayland-cursor.h, wayland-egl.h: src/video/wayland.
        "wayland/src",
        "wayland/cursor",
        "wayland/egl",
        // <spa/...>, through <pipewire/pipewire.h>.
        "pipewire/spa/include",
        // glib's root, as <glib/...>, <gobject/...>, <gio/...>, <gmodule/...>,
        // through <ibus.h>.
        "glib",
        // <ibus.h>: src/core/linux/SDL_ibus.c.
        "ibus/src",
        // <drm.h>, through xf86drm.h.
        "libdrm/include/drm",
        // <thai/thcell.h>: src/core/unix/SDL_libthai.h.
        "libthai/include",
    }) |path| module.addSystemIncludePath(upstream(b, path));
}

/// Puts the include directories SDL's own sources are compiled with on `module`,
/// for the programs of build/linux/probes.zig.
pub fn addHeaders(b: *std.Build, sdl: *std.Build.Dependency, module: *std.Build.Module, target: std.Build.ResolvedTarget) void {
    addIncludePaths(b, generate(b, sdl, target), module);
    module.addAfterIncludePath(sdl.path("src/video/khronos"));
}

/// SDL_AddCommonCompilerFlags for clang, as sdl.zig compiles SDL's other
/// sources.
const c_flags = @import("sdl.zig").c_flags;

/// Every header the Linux build configures for `target`, in one directory with
/// one directory for each project, for build/linux/configured_test.zig.
pub fn configuredHeaders(b: *std.Build, sdl: *std.Build.Dependency, target: std.Build.ResolvedTarget) std.Build.LazyPath {
    const generated = generate(b, sdl, target);
    const dir = b.addWriteFiles();
    for (generated.configured) |c| _ = dir.addCopyFile(c.file, c.name);
    return dir.getDirectory();
}

/// Every file wayland-scanner writes for `target`, headers and code, in one
/// directory, for the same test.
pub fn protocolFiles(b: *std.Build, sdl: *std.Build.Dependency, target: std.Build.ResolvedTarget) std.Build.LazyPath {
    const generated = generate(b, sdl, target);
    const dir = b.addWriteFiles();
    for (generated.protocol_files) |f| _ = dir.addCopyFile(f.file, f.name);
    return dir.getDirectory();
}

fn generate(b: *std.Build, sdl: *std.Build.Dependency, target: std.Build.ResolvedTarget) Generated {
    const triple = target.result.zigTriple(b.allocator) catch @panic("OOM");
    for (memo.items) |m| {
        if (m.b == b and std.mem.eql(u8, m.triple, triple)) return m.generated;
    }
    const tools = hostTools(b);
    const t = target.result;
    var configured: std.ArrayList(Configured) = .empty;
    const inc = b.addWriteFiles();

    // -- X11 --------------------------------------------------------------
    // libX11 configure.ac: XTHREADS and XUSE_MTSAFE_API are set whenever
    // threads are enabled, the default.
    const xlibconf = b.addConfigHeader(.{
        .style = .{ .autoconf_undef = upstream(b, "libx11/include/X11/XlibConf.h.in") },
        .include_path = "X11/XlibConf.h",
    }, .{ .XTHREADS = 1, .XUSE_MTSAFE_API = 1 });
    stage(b, inc, &configured, xlibconf.getOutputFile(), "X11/XlibConf.h", "libx11/include/X11/XlibConf.h");
    // libXcursor configure.ac: AC_CONFIG_HEADERS substitutes only the
    // library version, so Xcursor.h is the same for every target.
    const xcursor_h = b.addConfigHeader(.{
        .style = .{ .autoconf_undef = upstream(b, "libxcursor/include/X11/Xcursor/Xcursor.h.in") },
        .include_path = "X11/Xcursor/Xcursor.h",
    }, .{
        .XCURSOR_LIB_MAJOR = xcursor_version[0],
        .XCURSOR_LIB_MINOR = xcursor_version[1],
        .XCURSOR_LIB_REVISION = xcursor_version[2],
    });
    stage(b, inc, &configured, xcursor_h.getOutputFile(), "X11/Xcursor/Xcursor.h", "libxcursor/include/X11/Xcursor/Xcursor.h");

    // xorgproto's Xdefs.h is not in third_party/: its notice grants no
    // permission. Only <X11/extensions/render.h> includes it, through
    // Xrender.h, which includes Xlib.h first. render.h uses its XID, which X.h
    // has declared by then. X.h and Xlib.h have its Atom, Mask, Font and Bool
    // too, and nothing SDL compiles uses the rest, so an empty one stands in.
    _ = inc.add("X11/Xdefs.h", "");

    // khronos vulkan.h includes <xcb/xcb.h> when VK_USE_PLATFORM_XCB_KHR is
    // defined (src/video/SDL_vulkan_internal.h), and vulkan_xcb.h needs three
    // of its types. SDL itself never calls xcb (SDL_x11vulkan.c gets the
    // connection from libX11-xcb at run time), so these three typedefs, as
    // xcb-proto's xproto.xml defines them, stand in for libxcb's headers.
    _ = inc.add("xcb/xcb.h",
        \\/* The three libxcb types Vulkan's vulkan_xcb.h needs. SDL never calls
        \\ * xcb itself; see build/linux.zig. Types as xcb-proto's xproto.xml
        \\ * and libxcb's xcb.h define them. */
        \\#ifndef ZPLATFORM_XCB_H
        \\#define ZPLATFORM_XCB_H
        \\#include <stdint.h>
        \\typedef struct xcb_connection_t xcb_connection_t;
        \\typedef uint32_t xcb_window_t;
        \\typedef uint32_t xcb_visualid_t;
        \\#endif
        \\
    );

    // -- libdecor, libudev, libusb, sndio, libdrm, mesa, jack: plain headers
    // whose installed name differs from the source path. SDL includes them in
    // SDL_waylanddyn.h, core/linux/SDL_udev.h, misc/SDL_libusb.h,
    // audio/sndio/SDL_sndioaudio.c, video/kmsdrm/SDL_kmsdrmvideo.h (libdrm's
    // and gbm.h), video/x11/SDL_x11opengl.h and audio/jack/SDL_jackaudio.c.
    _ = inc.addCopyFile(upstream(b, "libdecor/src/libdecor.h"), "libdecor.h");
    _ = inc.addCopyFile(upstream(b, "systemd/src/libudev/libudev.h"), "libudev.h");
    _ = inc.addCopyFile(upstream(b, "libusb/libusb/libusb.h"), "libusb.h");
    _ = inc.addCopyFile(upstream(b, "sndio/libsndio/sndio.h"), "sndio.h");
    _ = inc.addCopyFile(upstream(b, "libdrm/xf86drm.h"), "xf86drm.h");
    _ = inc.addCopyFile(upstream(b, "libdrm/xf86drmMode.h"), "xf86drmMode.h");
    _ = inc.addCopyFile(upstream(b, "mesa/src/gbm/main/gbm.h"), "gbm.h");
    // Of mesa's include/, GL/ alone: its EGL/, GLES2/ and KHR/ would shadow
    // SDL's own Khronos headers.
    _ = inc.addCopyDirectory(upstream(b, "mesa/include/GL"), "GL", .{ .include_extensions = &.{".h"} });
    _ = inc.addCopyDirectory(upstream(b, "jack2/common/jack"), "jack", .{ .include_extensions = &.{".h"} });

    // -- ALSA ---------------------------------------------------------------
    _ = inc.addCopyDirectory(upstream(b, "alsa-lib/include"), "alsa", .{ .include_extensions = &.{".h"} });
    {
        const run = b.addRunArtifact(tools.gen);
        run.addArg("alsa-asoundlib");
        run.addFileArg(upstream(b, "alsa-lib/configure.ac"));
        run.addDirectoryArg2(upstream(b, "alsa-lib/include"), .{});
        addInputs(b, run, "alsa-lib", "include");
        const out = run.addOutputFileArg2("asoundlib.h", .{});
        stage(b, inc, &configured, out, "alsa/asoundlib.h", "alsa-lib/include/asoundlib.h");
    }
    {
        const run = b.addRunArtifact(tools.gen);
        run.addArg("alsa-version");
        run.addFileArg(upstream(b, "alsa-lib/include/Makefile.am"));
        run.addArg(alsa_version);
        const out = run.addOutputFileArg2("version.h", .{});
        stage(b, inc, &configured, out, "alsa/version.h", "alsa-lib/include/version.h");
    }

    // -- PulseAudio, PipeWire -----------------------------------------------
    _ = inc.addCopyDirectory(upstream(b, "pulseaudio/src/pulse"), "pulse", .{ .include_extensions = &.{".h"} });
    const pulse_version_h = b.addConfigHeader(.{
        .style = .{ .meson = upstream(b, "pulseaudio/src/pulse/version.h.in") },
        .include_path = "pulse/version.h",
    }, .{
        .PA_MAJOR = pulseaudio_version[0],
        .PA_MINOR = pulseaudio_version[1],
        .PA_API_VERSION = config.pulseaudio_api_version,
        .PA_PROTOCOL_VERSION = config.pulseaudio_protocol_version,
    });
    stage(b, inc, &configured, pulse_version_h.getOutputFile(), "pulse/version.h", "pulseaudio/src/pulse/version.h");

    _ = inc.addCopyDirectory(upstream(b, "pipewire/src/pipewire"), "pipewire", .{ .include_extensions = &.{".h"} });
    const pipewire_version_h = b.addConfigHeader(.{
        .style = .{ .meson = upstream(b, "pipewire/src/pipewire/version.h.in") },
        .include_path = "pipewire/version.h",
    }, .{
        .PIPEWIRE_VERSION_MAJOR = pipewire_version[0],
        .PIPEWIRE_VERSION_MINOR = pipewire_version[1],
        .PIPEWIRE_VERSION_MICRO = pipewire_version[2],
        // set_quoted in pipewire's meson.build.
        .PIPEWIRE_API_VERSION = "\"" ++ pipewire_api_version ++ "\"",
    });
    stage(b, inc, &configured, pipewire_version_h.getOutputFile(), "pipewire/version.h", "pipewire/src/pipewire/version.h");

    // -- D-Bus ----------------------------------------------------------------
    _ = inc.addCopyDirectory(upstream(b, "dbus/dbus"), "dbus", .{ .include_extensions = &.{".h"} });
    const dbus_arch_deps = b.addConfigHeader(.{
        .style = .{ .meson = upstream(b, "dbus/dbus/dbus-arch-deps.h.in") },
        .include_path = "dbus/dbus-arch-deps.h",
    }, dbusArchDeps(t));
    stage(b, inc, &configured, dbus_arch_deps.getOutputFile(), "dbus/dbus-arch-deps.h", "dbus/dbus/dbus-arch-deps.h");

    // -- GLib, through IBus -----------------------------------------------------
    // The headers stay where they are (include path: glib's root, as
    // <glib/...>, <gobject/...>, <gio/...>, <gmodule/...>); the top-level
    // ones and the generated ones are staged.
    _ = inc.addCopyFile(upstream(b, "glib/glib/glib.h"), "glib.h");
    _ = inc.addCopyFile(upstream(b, "glib/glib/glib-object.h"), "glib-object.h");
    _ = inc.addCopyFile(upstream(b, "glib/gmodule/gmodule.h"), "gmodule.h");
    const glibconfig = b.addConfigHeader(.{
        .style = .{ .meson = upstream(b, "glib/glib/glibconfig.h.in") },
        .include_path = "glibconfig.h",
    }, glibConfig(t));
    stage(b, inc, &configured, glibconfig.getOutputFile(), "glibconfig.h", "glib/glib/glibconfig.h");
    {
        const script = upstream(b, "glib/tools/gen-visibility-macros.py");
        const run = b.addRunArtifact(tools.gen);
        run.addArg("glib-versions");
        run.addFileArg(script);
        run.addFileArg(upstream(b, "glib/glib/gversionmacros.h.in"));
        run.addArg(glib_version);
        const out = run.addOutputFileArg2("gversionmacros.h", .{});
        stage(b, inc, &configured, out, "glib/gversionmacros.h", "glib/glib/gversionmacros.h");
        for ([_][3][]const u8{
            .{ "GLIB", "glib/glib-visibility.h", "glib/glib/glib-visibility.h" },
            .{ "GOBJECT", "gobject/gobject-visibility.h", "glib/gobject/gobject-visibility.h" },
            .{ "GIO", "gio/gio-visibility.h", "glib/gio/gio-visibility.h" },
            .{ "GMODULE", "gmodule/gmodule-visibility.h", "glib/gmodule/gmodule-visibility.h" },
        }) |v| {
            const vis = b.addRunArtifact(tools.gen);
            vis.addArg("glib-visibility");
            vis.addFileArg(script);
            vis.addArg(v[0]);
            vis.addArg(glib_version);
            const vis_out = vis.addOutputFileArg2(std.Io.Dir.path.basename(v[1]), .{});
            stage(b, inc, &configured, vis_out, v[1], v[2]);
        }
    }
    {
        // gobject/meson.build: glib-mkenums over glib's gunicode.h.
        const run = b.addRunArtifact(tools.gen);
        run.addArg("mkenums");
        const out = run.addOutputFileArg2("glib-enumtypes.h", .{});
        run.addFileArg(upstream(b, "glib/gobject/glib-enumtypes.h.template"));
        run.addFileArg(upstream(b, "glib/glib/gunicode.h"));
        stage(b, inc, &configured, out, "gobject/glib-enumtypes.h", "glib/gobject/glib-enumtypes.h");
    }
    {
        // gio/meson.build: glib-mkenums over gio_headers, which is
        // gio_headers + application_headers + settings_headers +
        // gdbus_headers (gosxappinfo.h only on macOS), and gnetworking.h,
        // which declares no enumeration.
        const run = b.addRunArtifact(tools.gen);
        run.addArg("mkenums");
        const out = run.addOutputFileArg2("gioenumtypes.h", .{});
        run.addFileArg(upstream(b, "glib/gio/gioenumtypes.h.template"));
        run.addArg("--meson-files");
        run.addFileArg(upstream(b, "glib/gio/meson.build"));
        run.addArg("gio_headers,application_headers,settings_headers,gdbus_headers");
        addInputs(b, run, "glib", "gio");
        stage(b, inc, &configured, out, "gio/gioenumtypes.h", "glib/gio/gioenumtypes.h");
    }

    // -- IBus -------------------------------------------------------------------
    // The release archive is made by `make dist` and ships both headers
    // generated: ibusversion.h (the version only) and ibusenumtypes.h
    // (glib-mkenums over the public headers). Neither depends on the target.
    // The archive has no meson.build, which generating ibusenumtypes.h here
    // would read for its list of headers.
    stage(b, inc, &configured, upstream(b, "ibus/src/ibusversion.h"), "ibusversion.h", "ibus/src/ibusversion.h");
    stage(b, inc, &configured, upstream(b, "ibus/src/ibusenumtypes.h"), "ibusenumtypes.h", "ibus/src/ibusenumtypes.h");

    // -- FriBidi ----------------------------------------------------------------
    // SDL includes <fribidi.h>; pkg-config's -I is <includedir>/fribidi.
    // The release archive's lib/ also holds a fribidi-unicode-version.h left
    // over from an older release (UPSTREAM.md), which third_party/ leaves out:
    // the one generated below, from the archive's own Unicode data, replaces it.
    _ = inc.addCopyDirectory(upstream(b, "fribidi/lib"), "fribidi", .{ .include_extensions = &.{".h"} });
    const fribidi_config = b.addConfigHeader(.{
        .style = .{ .meson = upstream(b, "fribidi/lib/fribidi-config.h.in") },
        .include_path = "fribidi-config.h",
    }, .{
        // fribidi lib/meson.build.
        .configure_input = "fribidi-config.h file generated by Meson",
        .PACKAGE = "fribidi",
        .PACKAGE_NAME = "GNU FriBidi",
        .PACKAGE_BUGREPORT = "https://github.com/fribidi/fribidi/issues/new",
        .FRIBIDI_VERSION = std.fmt.comptimePrint("{d}.{d}.{d}", fribidi_version),
        .FRIBIDI_MAJOR_VERSION = fribidi_version[0],
        .FRIBIDI_MINOR_VERSION = fribidi_version[1],
        .FRIBIDI_MICRO_VERSION = fribidi_version[2],
        .FRIBIDI_INTERFACE_VERSION = config.fribidi_interface_version,
        .SIZEOF_INT = t.cTypeByteSize(.int),
        .FRIBIDI_MSVC_BUILD_PLACEHOLDER = "#undef FRIBIDI_BUILT_WITH_MSVC",
    });
    stage(b, inc, &configured, fribidi_config.getOutputFile(), "fribidi/fribidi-config.h", "fribidi/lib/fribidi-config.h");
    {
        // gen.tab/meson.build: gen-unicode-version ReadMe.txt BidiMirroring.txt,
        // standard output captured.
        const run = b.addRunArtifact(tools.fribidi_gen_unicode_version);
        run.addFileArg(upstream(b, "fribidi/gen.tab/unidata/ReadMe.txt"));
        run.addFileArg(upstream(b, "fribidi/gen.tab/unidata/BidiMirroring.txt"));
        run.addArg("gen-unicode-version");
        const out = run.captureStdOut(.{ .basename = "fribidi-unicode-version.h" });
        stage(b, inc, &configured, out, "fribidi/fribidi-unicode-version.h", "fribidi/gen.tab/fribidi-unicode-version.h");
    }

    // -- Wayland ----------------------------------------------------------------
    const wayland_version_h = b.addConfigHeader(.{
        .style = .{ .meson = upstream(b, "wayland/src/wayland-version.h.in") },
        .include_path = "wayland-version.h",
    }, waylandVersion());
    stage(b, inc, &configured, wayland_version_h.getOutputFile(), "wayland-version.h", "wayland/src/wayland-version.h");

    const protocols = b.addWriteFiles();
    var protocol_sources: std.ArrayList(std.Build.LazyPath) = .empty;
    var protocol_files: std.ArrayList(Configured) = .empty;
    // The core protocol from wayland itself (SDL's wayland-protocols/wayland.xml
    // is the same file), then every protocol SDL carries, as SDL's CMake
    // globs them (cmake/sdlchecks.cmake WaylandProtocolGen).
    scanProtocol(b, tools, protocols, &protocol_sources, &protocol_files, upstream(b, "wayland/protocol/wayland.xml"), "wayland");
    for (sdlProtocols(b, sdl)) |name| {
        if (std.mem.eql(u8, name, "wayland")) continue;
        const xml = sdl.path(b.fmt("wayland-protocols/{s}.xml", .{name}));
        scanProtocol(b, tools, protocols, &protocol_sources, &protocol_files, xml, name);
    }

    const generated: Generated = .{
        .include = inc.getDirectory(),
        .protocols = protocols.getDirectory(),
        .protocol_sources = protocol_sources.items,
        .protocol_files = protocol_files.items,
        .configured = configured.items,
    };
    memo.append(b.allocator, .{ .b = b, .triple = triple, .generated = generated }) catch @panic("OOM");
    return generated;
}

/// Puts a generated header into the staged include tree at `include_path`,
/// and records it as `test_name` for the configured-header test.
fn stage(
    b: *std.Build,
    inc: *std.Build.Step.WriteFile,
    configured: *std.ArrayList(Configured),
    file: std.Build.LazyPath,
    include_path: []const u8,
    test_name: []const u8,
) void {
    _ = inc.addCopyFile(file, include_path);
    configured.append(b.allocator, .{ .name = test_name, .file = file }) catch @panic("OOM");
}

/// Runs `run` again when a file under `dir` of a project in third_party/
/// changes. A directory argument is only its path to the build system, and a
/// meson.build's list of headers is read at run time.
fn addInputs(b: *std.Build, run: *std.Build.Step.Run, project: []const u8, dir: []const u8) void {
    for (carried) |p| {
        if (!std.mem.eql(u8, p.dir, project)) continue;
        for (p.pins) |pin| for (pin.files) |file| {
            if (!std.mem.startsWith(u8, file.path, b.fmt("{s}/", .{dir}))) continue;
            run.addFileInput(upstream(b, b.fmt("{s}/{s}", .{ project, file.path })));
        };
    }
}

fn scanProtocol(
    b: *std.Build,
    tools: Tools,
    protocols: *std.Build.Step.WriteFile,
    sources: *std.ArrayList(std.Build.LazyPath),
    files: *std.ArrayList(Configured),
    xml: std.Build.LazyPath,
    name: []const u8,
) void {
    const header = b.addRunArtifact(tools.wayland_scanner);
    header.addArg("client-header");
    header.addFileArg(xml);
    const header_name = b.fmt("{s}-client-protocol.h", .{name});
    const header_file = header.addOutputFileArg2(header_name, .{});
    _ = protocols.addCopyFile(header_file, header_name);

    // SDL's CMake uses private-code with a wayland-scanner of 1.15 or newer.
    const code = b.addRunArtifact(tools.wayland_scanner);
    code.addArg("private-code");
    code.addFileArg(xml);
    const code_name = b.fmt("{s}-protocol.c", .{name});
    const code_file = code.addOutputFileArg2(code_name, .{});
    sources.append(b.allocator, code_file) catch @panic("OOM");

    files.append(b.allocator, .{ .name = header_name, .file = header_file }) catch @panic("OOM");
    files.append(b.allocator, .{ .name = code_name, .file = code_file }) catch @panic("OOM");
}

/// The stems of SDL's wayland-protocols/*.xml, sorted.
fn sdlProtocols(b: *std.Build, sdl: *std.Build.Dependency) []const []const u8 {
    const io = b.graph.io;
    var dir = sdl.builder.root.openDir(io, "wayland-protocols", .{ .iterate = true }) catch |err|
        std.process.fatal("zplatform: cannot list SDL's wayland-protocols: {t}", .{err});
    defer dir.close(io);
    var names: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (it.next(io) catch |err| std.process.fatal("zplatform: cannot list SDL's wayland-protocols: {t}", .{err})) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".xml")) continue;
        names.append(b.allocator, b.graph.dupeString(entry.name[0 .. entry.name.len - ".xml".len])) catch @panic("OOM");
    }
    std.mem.sort([]const u8, names.items, {}, struct {
        fn lessThan(_: void, a: []const u8, c: []const u8) bool {
            return std.mem.order(u8, a, c) == .lt;
        }
    }.lessThan);
    return names.items;
}

/// A C program of an upstream project that the build runs to write files. Every
/// one is made here: on Windows it gets build/linux/binary_output.c, so that
/// what it writes is the same bytes on every host.
fn cTool(b: *std.Build, name: []const u8, module: *std.Build.Module) *std.Build.Step.Compile {
    if (b.graph.host.result.os.tag == .windows) {
        module.addCSourceFile(.{ .file = b.path("build/linux/binary_output.c") });
    }
    return b.addExecutable(.{ .name = name, .root_module = module });
}

fn hostTools(b: *std.Build) Tools {
    if (tools_memo) |m| if (m.b == b) return m.tools;
    const host = b.graph.host;

    const gen = b.addExecutable(.{
        .name = "zplatform-linux-gen",
        .root_module = b.createModule(.{
            .root_source_file = b.path("build/linux/gen.zig"),
            .target = host,
            .optimize = .debug,
        }),
    });

    // wayland-scanner: src/scanner.c and src/wayland-util.c with expat, as
    // wayland's src/meson.build builds it (DTD validation off, its default
    // when libxml2 is absent). The config.h it force-includes holds only
    // HAVE_* checks; scanner.c reads HAVE_STRNDUP, which every POSIX libc has.
    const expat_config = b.addConfigHeader(.{
        .style = .{ .cmake = upstream(b, "expat/expat_config.h.cmake") },
        .include_path = "expat_config.h",
    }, expatConfig(host.result));
    const scanner_module = b.createModule(.{ .target = host, .optimize = .safe, .link_libc = true });
    scanner_module.addConfigHeader(expat_config);
    scanner_module.addIncludePath(upstream(b, "expat/lib"));
    scanner_module.addIncludePath(upstream(b, "wayland/src"));
    const wayland_version_h = b.addConfigHeader(.{
        .style = .{ .meson = upstream(b, "wayland/src/wayland-version.h.in") },
        .include_path = "wayland-version.h",
    }, waylandVersion());
    scanner_module.addConfigHeader(wayland_version_h);
    scanner_module.addCMacro("HAVE_EXPAT_CONFIG_H", "1");
    if (host.result.os.tag != .windows) scanner_module.addCMacro("HAVE_STRNDUP", "1");
    scanner_module.addCSourceFiles(.{
        .root = upstream(b, "expat/lib"),
        .files = &.{ "xcs.c", "xmlparse.c", "xmlrole.c", "xmltok.c" },
    });
    scanner_module.addCSourceFile(.{
        .file = upstream(b, if (host.result.os.tag == .windows)
            "expat/lib/random_rand_s.c"
        else
            "expat/lib/random_dev_urandom.c"),
    });
    scanner_module.addCSourceFiles(.{
        .root = upstream(b, "wayland/src"),
        .files = &.{ "scanner.c", "wayland-util.c" },
    });
    const wayland_scanner = cTool(b, "wayland-scanner", scanner_module);

    // fribidi gen.tab/meson.build, gen-unicode-version: built without
    // fribidi's config.h, with the few defines it passes on the command line.
    const fribidi_module = b.createModule(.{ .target = host, .optimize = .safe, .link_libc = true });
    for ([_][]const u8{ "fribidi", "fribidi/lib", "fribidi/gen.tab" }) |path| fribidi_module.addIncludePath(upstream(b, path));
    fribidi_module.addCMacro("HAVE_STRINGIZE", "1");
    fribidi_module.addCMacro("DONT_HAVE_FRIBIDI_CONFIG_H", "1");
    fribidi_module.addCMacro("HAVE_STDLIB_H", "1");
    fribidi_module.addCMacro("HAVE_STRING_H", "1");
    if (host.result.os.tag != .windows) {
        fribidi_module.addCMacro("HAVE_STRINGS_H", "1");
        fribidi_module.addCMacro("STDC_HEADERS", "1");
    }
    fribidi_module.addCSourceFile(.{ .file = upstream(b, "fribidi/gen.tab/gen-unicode-version.c") });
    const fribidi_gen = cTool(b, "fribidi-gen-unicode-version", fribidi_module);

    const tools: Tools = .{
        .gen = gen,
        .wayland_scanner = wayland_scanner,
        .fribidi_gen_unicode_version = fribidi_gen,
    };
    tools_memo = .{ .b = b, .tools = tools };
    return tools;
}

fn expatConfig(host: std.Target) ExpatConfig {
    const posix = host.os.tag != .windows;
    return .{
        .BYTEORDER = if (host.cpu.arch.endian() == .little) 1234 else 4321,
        .HAVE_ARC4RANDOM = false,
        .HAVE_ARC4RANDOM_BUF = false,
        .HAVE_DLFCN_H = posix,
        .HAVE_FCNTL_H = true,
        .HAVE_GETPAGESIZE = posix,
        .HAVE_GETRANDOM = false,
        .HAVE_GETENTROPY = false,
        .HAVE_INTTYPES_H = true,
        .HAVE_MEMORY_H = true,
        .HAVE_MMAP = posix,
        .HAVE_STDINT_H = true,
        .HAVE_STDLIB_H = true,
        .HAVE_STRINGS_H = posix,
        .HAVE_STRING_H = true,
        .HAVE_SYSCALL_GETRANDOM = false,
        .HAVE_SYS_STAT_H = true,
        .HAVE_SYS_TYPES_H = true,
        .HAVE_UNISTD_H = posix,
        .PACKAGE_NAME = "expat",
        .PACKAGE_BUGREPORT = "https://github.com/libexpat/libexpat/issues",
        .PACKAGE_STRING = "expat " ++ expat_version,
        .PACKAGE_TARNAME = "expat",
        .PACKAGE_VERSION = expat_version,
        .STDC_HEADERS = true,
        .WORDS_BIGENDIAN = host.cpu.arch.endian() == .big,
        // expat's CMake defaults: EXPAT_CONTEXT_BYTES 1024, DTD, GE and NS on.
        .XML_CONTEXT_BYTES = 1024,
        .XML_DEV_URANDOM = posix,
        .XML_DTD = true,
        .XML_GE = 1,
        .XML_NS = true,
        .off_t = null,
    };
}

const ExpatConfig = struct {
    BYTEORDER: i64,
    HAVE_ARC4RANDOM: bool,
    HAVE_ARC4RANDOM_BUF: bool,
    HAVE_DLFCN_H: bool,
    HAVE_FCNTL_H: bool,
    HAVE_GETPAGESIZE: bool,
    HAVE_GETRANDOM: bool,
    HAVE_GETENTROPY: bool,
    HAVE_INTTYPES_H: bool,
    HAVE_MEMORY_H: bool,
    HAVE_MMAP: bool,
    HAVE_STDINT_H: bool,
    HAVE_STDLIB_H: bool,
    HAVE_STRINGS_H: bool,
    HAVE_STRING_H: bool,
    HAVE_SYSCALL_GETRANDOM: bool,
    HAVE_SYS_STAT_H: bool,
    HAVE_SYS_TYPES_H: bool,
    HAVE_UNISTD_H: bool,
    PACKAGE_NAME: []const u8,
    PACKAGE_BUGREPORT: []const u8,
    PACKAGE_STRING: []const u8,
    PACKAGE_TARNAME: []const u8,
    PACKAGE_VERSION: []const u8,
    STDC_HEADERS: bool,
    WORDS_BIGENDIAN: bool,
    XML_CONTEXT_BYTES: i64,
    XML_DEV_URANDOM: bool,
    XML_DTD: bool,
    XML_GE: i64,
    XML_NS: bool,
    off_t: ?[]const u8,
};

fn waylandVersion() WaylandVersion {
    return .{
        .WAYLAND_VERSION = std.fmt.comptimePrint("{d}.{d}.{d}", wayland_version),
        .WAYLAND_VERSION_MAJOR = wayland_version[0],
        .WAYLAND_VERSION_MINOR = wayland_version[1],
        .WAYLAND_VERSION_MICRO = wayland_version[2],
    };
}

const WaylandVersion = struct {
    WAYLAND_VERSION: []const u8,
    WAYLAND_VERSION_MAJOR: i64,
    WAYLAND_VERSION_MINOR: i64,
    WAYLAND_VERSION_MICRO: i64,
};

/// dbus meson.build:236-307, for the LP64 targets this build supports:
/// the first type of each size in short, int, long, long long.
fn dbusArchDeps(t: std.Target) DbusArchDeps {
    std.debug.assert(t.cTypeByteSize(.long) == 8);
    std.debug.assert(t.cTypeByteSize(.int) == 4);
    std.debug.assert(t.cTypeByteSize(.short) == 2);
    return .{
        .DBUS_INT64_TYPE = "long",
        .DBUS_INT64_CONSTANT = "(val##L)",
        .DBUS_UINT64_CONSTANT = "(val##UL)",
        .DBUS_INT64_MODIFIER = "l",
        .DBUS_INT32_TYPE = "int",
        .DBUS_INT16_TYPE = "short",
        .DBUS_SIZEOF_VOID_P = t.ptrBitWidth() / 8,
        .DBUS_MAJOR_VERSION = dbus_version[0],
        .DBUS_MINOR_VERSION = dbus_version[1],
        .DBUS_MICRO_VERSION = dbus_version[2],
        .DBUS_VERSION = std.fmt.comptimePrint("{d}.{d}.{d}", dbus_version),
    };
}

const DbusArchDeps = struct {
    DBUS_INT64_TYPE: []const u8,
    DBUS_INT64_CONSTANT: []const u8,
    DBUS_UINT64_CONSTANT: []const u8,
    DBUS_INT64_MODIFIER: []const u8,
    DBUS_INT32_TYPE: []const u8,
    DBUS_INT16_TYPE: []const u8,
    DBUS_SIZEOF_VOID_P: i64,
    DBUS_MAJOR_VERSION: i64,
    DBUS_MINOR_VERSION: i64,
    DBUS_MICRO_VERSION: i64,
    DBUS_VERSION: []const u8,
};

fn quoted(comptime s: []const u8) []const u8 {
    return "\"" ++ s ++ "\"";
}

/// The minor and micro numbers of `glib_version`, read at compile time.
fn glibMinorMicro() struct { i64, i64 } {
    var it = std.mem.splitScalar(u8, glib_version, '.');
    _ = it.next();
    const minor = std.fmt.parseInt(i64, it.next() orelse @compileError("glib_version has no minor"), 10) catch
        @compileError("glib_version's minor is no number");
    const micro = std.fmt.parseInt(i64, it.next() orelse @compileError("glib_version has no micro"), 10) catch
        @compileError("glib_version's micro is no number");
    return .{ minor, micro };
}

/// glib meson.build, for the LP64 Linux targets this build supports. A
/// set_quoted value carries its quotes here, since a meson-style ConfigHeader
/// substitutes @VAR@ text as given.
fn glibConfig(t: std.Target) GlibConfig {
    std.debug.assert(t.os.tag == .linux);
    std.debug.assert(t.cTypeByteSize(.long) == 8);
    std.debug.assert(t.ptrBitWidth() == 64);
    const minor, const micro = comptime glibMinorMicro();
    return .{
        .gint16 = "short",
        .gint16_modifier = quoted("h"),
        .gint16_format = quoted("hi"),
        .guint16_format = quoted("hu"),
        .gint32 = "int",
        .gint32_modifier = quoted(""),
        .gint32_format = quoted("i"),
        .guint32_format = quoted("u"),
        .glib_extension = "",
        .gint64 = "long",
        .gint64_modifier = quoted("l"),
        .gint64_format = quoted("li"),
        .guint64_format = quoted("lu"),
        .gint64_constant = "(val##L)",
        .guint64_constant = "(val##UL)",
        .glib_void_p = 8,
        .glib_long = 8,
        .glib_size_t = 8,
        .glib_ssize_t = 8,
        .glib_size_type_define = "long",
        .gsize_modifier = quoted("l"),
        .gssize_modifier = quoted("l"),
        .gsize_format = quoted("lu"),
        .gssize_format = quoted("li"),
        .glib_msize_type = "LONG",
        .g_pollfd_format = quoted("%d"),
        .glib_gpi_cast = "(glong)",
        .glib_gpui_cast = "(gulong)",
        .glib_intptr_type_define = "long",
        .gintptr_modifier = quoted("l"),
        .gintptr_format = quoted("li"),
        .guintptr_format = quoted("lu"),
        .GLIB_MAJOR_VERSION = 2,
        .GLIB_MINOR_VERSION = minor,
        .GLIB_MICRO_VERSION = micro,
        .glib_os = "#define G_OS_UNIX",
        // meson.build: a va_list that cannot be copied by assignment (an
        // array type, as on x86_64) gets G_VA_COPY_AS_ARRAY.
        .glib_vacopy = if (t.cpu.arch == .x86_64) "\n#define G_VA_COPY_AS_ARRAY 1" else "",
        .g_threads_impl_def = "POSIX",
        .g_bs_native = if (t.cpu.arch.endian() == .little) "LE" else "BE",
        .g_bs_alien = if (t.cpu.arch.endian() == .little) "BE" else "LE",
        .glongbits = 64,
        .gintbits = 32,
        .gsizebits = 64,
        .g_byte_order = if (t.cpu.arch.endian() == .little) "G_LITTLE_ENDIAN" else "G_BIG_ENDIAN",
        // <poll.h>, <sys/socket.h> values, the same on every Linux CPU.
        .g_pollin = 1,
        .g_pollout = 4,
        .g_pollpri = 2,
        .g_pollhup = 16,
        .g_pollerr = 8,
        .g_pollnval = 32,
        .g_module_suffix = "so",
        .g_pid_type = "int",
        .g_pid_format = quoted("i"),
        .g_af_unix = 1,
        .g_af_inet = 2,
        .g_af_inet6 = 10,
        .g_msg_oob = 1,
        .g_msg_peek = 2,
        .g_msg_dontroute = 4,
        .g_dir_separator = "/",
        .g_searchpath_separator = ":",
        .G_ATOMIC_LOCK_FREE = true,
        // free_sized() is in glibc from 2.43. GLib works without it, so it
        // stays off for every target.
        .G_HAVE_FREE_SIZED = false,
        .G_HAVE_GROWING_STACK = 0,
        .GLIB_HAVE_ALLOCA_H = true,
        .GLIB_USING_SYSTEM_PRINTF = true,
        .GLIB_STATIC_COMPILATION = null,
        .GOBJECT_STATIC_COMPILATION = null,
        .GIO_STATIC_COMPILATION = null,
        .GMODULE_STATIC_COMPILATION = null,
        .GI_STATIC_COMPILATION = null,
    };
}

const GlibConfig = struct {
    gint16: []const u8,
    gint16_modifier: []const u8,
    gint16_format: []const u8,
    guint16_format: []const u8,
    gint32: []const u8,
    gint32_modifier: []const u8,
    gint32_format: []const u8,
    guint32_format: []const u8,
    glib_extension: []const u8,
    gint64: []const u8,
    gint64_modifier: []const u8,
    gint64_format: []const u8,
    guint64_format: []const u8,
    gint64_constant: []const u8,
    guint64_constant: []const u8,
    glib_void_p: i64,
    glib_long: i64,
    glib_size_t: i64,
    glib_ssize_t: i64,
    glib_size_type_define: []const u8,
    gsize_modifier: []const u8,
    gssize_modifier: []const u8,
    gsize_format: []const u8,
    gssize_format: []const u8,
    glib_msize_type: []const u8,
    g_pollfd_format: []const u8,
    glib_gpi_cast: []const u8,
    glib_gpui_cast: []const u8,
    glib_intptr_type_define: []const u8,
    gintptr_modifier: []const u8,
    gintptr_format: []const u8,
    guintptr_format: []const u8,
    GLIB_MAJOR_VERSION: i64,
    GLIB_MINOR_VERSION: i64,
    GLIB_MICRO_VERSION: i64,
    glib_os: []const u8,
    glib_vacopy: []const u8,
    g_threads_impl_def: []const u8,
    g_bs_native: []const u8,
    g_bs_alien: []const u8,
    glongbits: i64,
    gintbits: i64,
    gsizebits: i64,
    g_byte_order: []const u8,
    g_pollin: i64,
    g_pollout: i64,
    g_pollpri: i64,
    g_pollhup: i64,
    g_pollerr: i64,
    g_pollnval: i64,
    g_module_suffix: []const u8,
    g_pid_type: []const u8,
    g_pid_format: []const u8,
    g_af_unix: i64,
    g_af_inet: i64,
    g_af_inet6: i64,
    g_msg_oob: i64,
    g_msg_peek: i64,
    g_msg_dontroute: i64,
    g_dir_separator: []const u8,
    g_searchpath_separator: []const u8,
    G_ATOMIC_LOCK_FREE: bool,
    G_HAVE_FREE_SIZED: bool,
    G_HAVE_GROWING_STACK: i64,
    GLIB_HAVE_ALLOCA_H: bool,
    GLIB_USING_SYSTEM_PRINTF: bool,
    GLIB_STATIC_COMPILATION: ?bool,
    GOBJECT_STATIC_COMPILATION: ?bool,
    GIO_STATIC_COMPILATION: ?bool,
    GMODULE_STATIC_COMPILATION: ?bool,
    GI_STATIC_COMPILATION: ?bool,
};

// ---------------------------------------------------------------------------
// Translation units, relative to SDL's src/: the Linux-only ones, as SDL's
// CMake adds them on Linux (CMakeLists.txt, the UNIX branch, and the Check*
// macros of cmake/sdlchecks.cmake). sdl.zig compiles the rest.

const linux_sources = [_][]const u8{
    "audio/alsa/SDL_alsa_audio.c",
    "audio/jack/SDL_jackaudio.c",
    "audio/pipewire/SDL_pipewire.c",
    "audio/pulseaudio/SDL_pulseaudio.c",
    "audio/sndio/SDL_sndioaudio.c",
    "camera/pipewire/SDL_camera_pipewire.c",
    "camera/v4l2/SDL_camera_v4l2.c",
    "core/linux/SDL_dbus.c",
    "core/linux/SDL_evdev.c",
    "core/linux/SDL_evdev_capabilities.c",
    "core/linux/SDL_evdev_kbd.c",
    "core/linux/SDL_fcitx.c",
    "core/linux/SDL_ibus.c",
    "core/linux/SDL_ime.c",
    "core/linux/SDL_progressbar.c",
    "core/linux/SDL_system_theme.c",
    "core/linux/SDL_threadprio.c",
    "core/linux/SDL_udev.c",
    "core/unix/SDL_appid.c",
    "core/unix/SDL_fribidi.c",
    "core/unix/SDL_gtk.c",
    "core/unix/SDL_libthai.c",
    "core/unix/SDL_poll.c",
    "dialog/unix/SDL_portaldialog.c",
    "dialog/unix/SDL_unixdialog.c",
    "dialog/unix/SDL_zenitydialog.c",
    "dialog/unix/SDL_zenitymessagebox.c",
    "filesystem/posix/SDL_sysfsops.c",
    "filesystem/unix/SDL_sysfilesystem.c",
    "haptic/linux/SDL_syshaptic.c",
    "joystick/linux/SDL_sysjoystick.c",
    "loadso/dlopen/SDL_sysloadso.c",
    "locale/unix/SDL_syslocale.c",
    "misc/unix/SDL_sysurl.c",
    "power/linux/SDL_syspower.c",
    "process/posix/SDL_posixprocess.c",
    "sensor/dummy/SDL_dummysensor.c",
    "thread/pthread/SDL_syscond.c",
    "thread/pthread/SDL_sysmutex.c",
    "thread/pthread/SDL_sysrwlock.c",
    "thread/pthread/SDL_syssem.c",
    "thread/pthread/SDL_systhread.c",
    "thread/pthread/SDL_systls.c",
    "time/unix/SDL_systime.c",
    "timer/unix/SDL_systimer.c",
    "tray/unix/SDL_tray.c",
    "video/kmsdrm/SDL_kmsdrmdyn.c",
    "video/kmsdrm/SDL_kmsdrmevents.c",
    "video/kmsdrm/SDL_kmsdrmmouse.c",
    "video/kmsdrm/SDL_kmsdrmopengles.c",
    "video/kmsdrm/SDL_kmsdrmvideo.c",
    "video/kmsdrm/SDL_kmsdrmvulkan.c",
    "video/wayland/SDL_waylandclipboard.c",
    "video/wayland/SDL_waylandcolor.c",
    "video/wayland/SDL_waylanddatamanager.c",
    "video/wayland/SDL_waylanddyn.c",
    "video/wayland/SDL_waylandevents.c",
    "video/wayland/SDL_waylandkeyboard.c",
    "video/wayland/SDL_waylandmessagebox.c",
    "video/wayland/SDL_waylandmouse.c",
    "video/wayland/SDL_waylandopengles.c",
    "video/wayland/SDL_waylandshmbuffer.c",
    "video/wayland/SDL_waylandutil.c",
    "video/wayland/SDL_waylandvideo.c",
    "video/wayland/SDL_waylandvulkan.c",
    "video/wayland/SDL_waylandwindow.c",
    "video/x11/SDL_x11clipboard.c",
    "video/x11/SDL_x11dyn.c",
    "video/x11/SDL_x11events.c",
    "video/x11/SDL_x11framebuffer.c",
    "video/x11/SDL_x11keyboard.c",
    "video/x11/SDL_x11messagebox.c",
    "video/x11/SDL_x11modes.c",
    "video/x11/SDL_x11mouse.c",
    "video/x11/SDL_x11opengl.c",
    "video/x11/SDL_x11opengles.c",
    "video/x11/SDL_x11pen.c",
    "video/x11/SDL_x11settings.c",
    "video/x11/SDL_x11shape.c",
    "video/x11/SDL_x11toolkit.c",
    "video/x11/SDL_x11touch.c",
    "video/x11/SDL_x11video.c",
    "video/x11/SDL_x11vulkan.c",
    "video/x11/SDL_x11window.c",
    "video/x11/SDL_x11xfixes.c",
    "video/x11/SDL_x11xinput2.c",
    "video/x11/SDL_x11xsync.c",
    "video/x11/SDL_x11xtest.c",
    "video/x11/edid-parse.c",
    "video/x11/xsettings-client.c",
};
