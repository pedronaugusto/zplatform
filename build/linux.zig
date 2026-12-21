//! SDL's Linux build: the system headers SDL compiles against (every library is
//! opened at run time), the headers generated per target, the Wayland protocol
//! code, the Linux-only sources and the Linux keys of SDL_build_config.h.
//!
//! Every driver SDL's CMake builds on Linux by default is compiled, each one
//! against the headers of its own upstream, pinned in build.zig.zon. SDL opens
//! every one of those libraries with dlopen() at run time, so the library
//! needs only libc, libm, libdl and libpthread to load.
//!
//! Every pin is lazy, and a Linux consumer fetches all of them, so their
//! unpacked size is the size of that fetch. Most of each upstream's tree is
//! never read: mesa's release archive is 414 MB for gbm.h and GL/, glib's
//! 57 MB for its headers and three generator inputs.
//!
//! An upstream hosted on GitLab (gitlab.freedesktop.org, gitlab.gnome.org) is
//! therefore pinned at GitLab's archive of only the paths of its tag that this
//! build reads:
//!
//!   https://<host>/<group>/<project>/-/archive/<tag>/<project>-<tag>.tar.gz?path=<dir or file>
//!
//! one lazy pin per path, named `<upstream>_<part>` when there are several
//! (mesa_gbm and mesa_gl, for example). Zig strips the archive's top
//! directory, so every file keeps its path in the upstream tree, and it
//! hash-pins the unpacked contents, so the pin stays exact even if GitLab's
//! gzip bytes for the same path change. These archives are the tag's tree. For
//! the paths read here they are byte for byte the release archives they
//! replaced, except libXcursor's Xcursor.h, which only the release archive
//! ships configured. It is configured here from the tag's Xcursor.h.in.
//!
//! An upstream on GitLab keeps its whole archive where the paths it needs
//! would save under 1 MB or take more than four pins. libdecor is the one
//! case (384 KB). glib is the one exception to the four-pin limit: it takes
//! five, because SDL's include path needs its glib/, gobject/ and gio/
//! directories, gmodule/gmodule.h, and tools/gen-visibility-macros.py for the
//! generators. Together they are 35 MB, against 57 MB for the release archive.
//!
//! An upstream hosted elsewhere (GitHub, or its own server) is pinned whole,
//! at the release archive it publishes for its tag, where Zig's package fetch
//! can unpack it (.tar.gz, .tar.xz or .tar.zst). The others are pinned at the
//! archive their forge makes of the tag, which is the tag's tree:
//!
//! - libxkbcommon and JACK2 publish no release archive.
//! - alsa-lib publishes its own only as .tar.bz2, which Zig's package fetch
//!   cannot unpack.
//!
//! systemd and libusb are pinned at one path of Debian's GitLab copy of their
//! tags (salsa.debian.org, the `upstream/` tags): the tags' own archives hold
//! names or a link that cannot be unpacked on every Windows host
//! (UPSTREAM.md). One header is read from each, `libudev.h` of systemd 263 and
//! `libusb.h` of libusb 1.0.30, both under LGPL-2.1-or-later as their first
//! lines say, and both byte for byte the upstream tag's. GitLab packs these
//! archives on request; Zig hashes the files they unpack to, not the archive,
//! so one packed differently still matches its pin.
//!
//! Where a release archive differs from the tag's tree in a way the build
//! sees:
//!
//! - expat's archive is the repository's expat/ directory, so its paths have
//!   no expat/ prefix. It also ships an expat_config.h configured on the
//!   release machine; the host tools configure their own.
//! - IBus's archive (made by `make dist`, with no meson.build) ships
//!   ibusversion.h and ibusenumtypes.h. Both are the same for every target and
//!   are used as shipped.
//! - FriBidi's archive ships a stale lib/fribidi-unicode-version.h (Unicode
//!   14.0.0, from fribidi 1.0.12). It is left out, and the header is generated
//!   from the archive's Unicode data, as FriBidi's own meson build does.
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
//!   pinned. SDL falls back to its generic asynchronous I/O, which it also
//!   uses when the kernel refuses io_uring.
//! - OSS (/dev/dsp). Off by default on Linux in SDL's CMake
//!   (CMakeLists.txt:208-212, SDL_OSS_DEFAULT is OFF for Linux, NetBSD and
//!   OpenBSD); ALSA, PulseAudio and PipeWire cover the same devices.
//! - OpenVR video. Off by default upstream, and it links libEGL directly
//!   (cmake/sdlchecks.cmake CheckOpenVR, `sdl_link_dependency(egl LIBS EGL)`),
//!   which would add a load-time dependency beyond libc.
//! - Raspberry Pi and Rockchip video. Both need vendor headers and libraries
//!   that are not part of any upstream SDL's Linux build pins (the Broadcom
//!   VideoCore SDK; Rockchip's mali/libmali).
//! - Vivante video. ARM32 i.MX only, and needs the vendor's gc_vdk.h.
//! - QNX Screen video and QNX audio. QNX only.
//!
//! musl targets build, with the same drivers. Zig links a musl executable
//! statically by default, and a static musl program cannot dlopen(), so such
//! a program gets only the drivers that need no library: offscreen and dummy
//! video, dummy and disk audio, evdev and hidraw input, V4L2.
const std = @import("std");

// ---------------------------------------------------------------------------
// Versions of the pinned upstreams that the generated headers need. They
// match the versions pinned in build.zig.zon; a new pin updates its row here.

const glib_version = "2.90.3";
const dbus_version = .{ 1, 16, 6 };
const wayland_version = .{ 1, 26, 0 };
const pulseaudio_version = .{ 17, 0 };
/// pulseaudio meson.build:25-26.
const pulseaudio_api_version = 12;
const pulseaudio_protocol_version = 35;
const pipewire_version = .{ 1, 6, 12 };
/// pipewire meson.build:24.
const pipewire_api_version = "0.3";
const fribidi_version = .{ 1, 0, 18 };
/// fribidi meson.build, `interface_version`.
const fribidi_interface_version = 4;
const alsa_version = "1.2.16.1";
const xkbcommon_version = .{ 1, 13, 3 };
const libdecor_version = .{ 0, 2, 5 };
const expat_version = "2.11.0";
const xcursor_version = .{ 1, 2, 3 };

/// The sonames SDL opens at run time: the names SDL's CMake records when it
/// finds each library (target_get_dynamic_library, cmake/macros.cmake), as
/// the pinned upstreams name them.
const sonames = .{
    .asound = "libasound.so.2",
    .jack = "libjack.so.0",
    .pipewire = "libpipewire-0.3.so.0",
    .pulse = "libpulse.so.0",
    .sndio = "libsndio.so.7",
    .usb = "libusb-1.0.so.0",
    .udev = "libudev.so.1",
    .drm = "libdrm.so.2",
    .gbm = "libgbm.so.1",
    .wayland_client = "libwayland-client.so.0",
    .wayland_cursor = "libwayland-cursor.so.0",
    .wayland_egl = "libwayland-egl.so.1",
    .decor = "libdecor-0.so.0",
    .xkbcommon = "libxkbcommon.so.0",
    .x11 = "libX11.so.6",
    .xcursor = "libXcursor.so.1",
    .xext = "libXext.so.6",
    .xfixes = "libXfixes.so.3",
    .xi = "libXi.so.6",
    .xrandr = "libXrandr.so.2",
    .xss = "libXss.so.1",
    .xtst = "libXtst.so.6",
    .fribidi = "libfribidi.so.0",
    .thai = "libthai.so.0",
};

/// The lazy dependencies, each kept for the SDL source that includes it.
const Deps = struct {
    /// <X11/Xlib.h> and friends: src/video/x11/SDL_x11video.h.
    libx11: *std.Build.Dependency,
    /// <X11/X.h>, <X11/Xproto.h>, the extension protocol headers: via Xlib.h.
    xorgproto: *std.Build.Dependency,
    /// <X11/extensions/Xext.h>, XShm.h, shape.h, sync.h, Xdbe.h: SDL_x11video.h.
    libxext: *std.Build.Dependency,
    /// <X11/extensions/Xrandr.h>: SDL_x11video.h.
    libxrandr: *std.Build.Dependency,
    /// <X11/extensions/Xrender.h>: included by Xrandr.h.
    libxrender: *std.Build.Dependency,
    /// <X11/extensions/XInput2.h>: SDL_x11video.h.
    libxi: *std.Build.Dependency,
    /// <X11/extensions/Xfixes.h>: SDL_x11video.h.
    libxfixes: *std.Build.Dependency,
    /// <X11/Xcursor/Xcursor.h>: SDL_x11video.h.
    libxcursor: *std.Build.Dependency,
    /// <X11/extensions/scrnsaver.h>: SDL_x11video.h.
    libxscrnsaver: *std.Build.Dependency,
    /// <X11/extensions/XTest.h>: SDL_x11video.h.
    libxtst: *std.Build.Dependency,
    /// <xkbcommon/xkbcommon.h>: src/video/wayland/SDL_waylanddyn.h, SDL_x11video.h.
    libxkbcommon: *std.Build.Dependency,
    /// wayland's src/: wayland-client.h, wayland-version.h.in and the
    /// scanner's sources: src/video/wayland.
    wayland_src: *std.Build.Dependency,
    /// wayland's cursor/: wayland-cursor.h.
    wayland_cursor: *std.Build.Dependency,
    /// wayland's egl/: wayland-egl.h.
    wayland_egl: *std.Build.Dependency,
    /// wayland's protocol/: wayland.xml.
    wayland_protocol: *std.Build.Dependency,
    /// The XML parser wayland-scanner is built with.
    expat: *std.Build.Dependency,
    /// <libdecor.h>: SDL_waylanddyn.h.
    libdecor: *std.Build.Dependency,
    /// <alsa/asoundlib.h>: src/audio/alsa/SDL_alsa_audio.h.
    alsa_lib: *std.Build.Dependency,
    /// <pulse/pulseaudio.h>: src/audio/pulseaudio/SDL_pulseaudio.c.
    pulseaudio: *std.Build.Dependency,
    /// pipewire's src/pipewire/: <pipewire/pipewire.h>: src/audio/pipewire,
    /// src/camera/pipewire.
    pipewire_src: *std.Build.Dependency,
    /// pipewire's spa/include/: <spa/...>, through <pipewire/pipewire.h>.
    pipewire_spa: *std.Build.Dependency,
    /// <jack/jack.h>: src/audio/jack/SDL_jackaudio.c.
    jack2: *std.Build.Dependency,
    /// <sndio.h>: src/audio/sndio/SDL_sndioaudio.c.
    sndio: *std.Build.Dependency,
    /// <dbus/dbus.h>: src/core/linux/SDL_dbus.h.
    dbus: *std.Build.Dependency,
    /// glib's glib/: <glib.h> and <glib/...>, through <ibus.h>;
    /// glibconfig.h.in, gversionmacros.h.in and gunicode.h for the generators.
    glib_glib: *std.Build.Dependency,
    /// glib's gobject/: <glib-object.h> and <gobject/...>;
    /// glib-enumtypes.h.template.
    glib_gobject: *std.Build.Dependency,
    /// glib's gio/: <gio/gio.h> and <gio/...>; gioenumtypes.h.template and
    /// the meson.build that lists the headers glib-mkenums reads.
    glib_gio: *std.Build.Dependency,
    /// glib's gmodule/gmodule.h, which gio/giomodule.h includes.
    glib_gmodule: *std.Build.Dependency,
    /// glib's tools/gen-visibility-macros.py.
    glib_tools: *std.Build.Dependency,
    /// <ibus.h>: src/core/linux/SDL_ibus.c.
    ibus: *std.Build.Dependency,
    /// <libudev.h> (systemd's src/libudev): src/core/linux/SDL_udev.h.
    systemd: *std.Build.Dependency,
    /// <libusb.h>: src/misc/SDL_libusb.h, src/hidapi/libusb/hid.c.
    libusb: *std.Build.Dependency,
    /// libdrm's include/drm/: <drm.h>, through xf86drm.h.
    libdrm_drm: *std.Build.Dependency,
    /// libdrm's xf86drm.h: src/video/kmsdrm/SDL_kmsdrmvideo.h.
    libdrm_xf86drm: *std.Build.Dependency,
    /// libdrm's xf86drmMode.h: SDL_kmsdrmvideo.h.
    libdrm_xf86drmmode: *std.Build.Dependency,
    /// mesa's src/gbm/main/: <gbm.h>: SDL_kmsdrmvideo.h.
    mesa_gbm: *std.Build.Dependency,
    /// mesa's include/GL/: <GL/glx.h>: src/video/x11/SDL_x11opengl.h.
    mesa_gl: *std.Build.Dependency,
    /// <fribidi.h>: src/core/unix/SDL_fribidi.h.
    fribidi: *std.Build.Dependency,
    /// <thai/thcell.h>: src/core/unix/SDL_libthai.h.
    libthai: *std.Build.Dependency,
};

fn lazyDeps(b: *std.Build) ?Deps {
    var deps: Deps = undefined;
    var complete = true;
    inline for (@typeInfo(Deps).@"struct".field_names) |name| {
        if (b.dependencyLazy(name, .{})) |dep| {
            @field(deps, name) = dep;
        } else |_| complete = false;
    }
    return if (complete) deps else null;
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
    /// Configured headers, by project and path in its build tree.
    configured: []const Configured,
};

const Configured = struct {
    /// "<project>/<path in the upstream build tree>"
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
/// on `config_h` (SDL_build_config.h, cmake style) every key whose Linux value
/// differs from the value `sdl.zig` sets for all targets. Called by `sdl.zig`
/// only when `target.result.os.tag == .linux`.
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

    const deps = lazyDeps(b) orelse return;
    const generated = generate(b, sdl, deps, target);

    config_h.addValues(linuxConfig(t));

    // CheckPTHREAD (cmake/sdlchecks.cmake) on Linux: -D_REENTRANT, and
    // -pthread at link time, which Zig's libc linking already covers.
    module.addCMacro("_REENTRANT", "1");

    // Include order: the Wayland protocol headers, the generated and staged
    // headers, then each upstream's own include directory where its layout is
    // the installed one. All are system include directories, as SDL's CMake
    // adds them (sdl_include_directories(PRIVATE SYSTEM ...)): warnings in
    // other projects' headers are not SDL's.
    module.addSystemIncludePath(generated.protocols);
    module.addSystemIncludePath(generated.include);
    // pkg-config's -I for fribidi is <includedir>/fribidi.
    module.addSystemIncludePath(generated.include.path(b, "fribidi"));
    const plain_includes = [_]struct { *std.Build.Dependency, []const u8 }{
        .{ deps.libx11, "include" },
        .{ deps.xorgproto, "include" },
        .{ deps.libxext, "include" },
        .{ deps.libxrandr, "include" },
        .{ deps.libxrender, "include" },
        .{ deps.libxi, "include" },
        .{ deps.libxfixes, "include" },
        .{ deps.libxscrnsaver, "include" },
        .{ deps.libxtst, "include" },
        .{ deps.libxkbcommon, "include" },
        .{ deps.wayland_src, "src" },
        .{ deps.wayland_cursor, "cursor" },
        .{ deps.wayland_egl, "egl" },
        .{ deps.pipewire_spa, "spa/include" },
        // glib's root, as <glib/...>, <gobject/...>, <gio/...>, <gmodule/...>:
        // one pin per directory, each unpacked under its own name.
        .{ deps.glib_glib, "." },
        .{ deps.glib_gobject, "." },
        .{ deps.glib_gio, "." },
        .{ deps.glib_gmodule, "." },
        .{ deps.ibus, "src" },
        .{ deps.libdrm_drm, "include/drm" },
        .{ deps.libthai, "include" },
    };
    for (plain_includes) |inc| module.addSystemIncludePath(inc[0].path(inc[1]));

    const src = sdl.path("src");
    module.addCSourceFiles(.{ .root = src, .files = &linux_sources, .flags = &c_flags });
    for (generated.protocol_sources) |file| {
        module.addCSourceFile(.{ .file = file, .flags = &c_flags });
    }
}

/// SDL_AddCommonCompilerFlags for clang, as sdl.zig compiles SDL's other
/// sources.
const c_flags = @import("sdl.zig").c_flags;

/// Every header the Linux build configures for `target`, in one directory by
/// project and path in its build tree, which build/linux/configured_test.zig
/// checks holds exactly the headers it lists. Null while a lazy dependency is
/// still to be fetched: the build is configured again once it is.
pub fn configuredHeaders(b: *std.Build, sdl: *std.Build.Dependency, target: std.Build.ResolvedTarget) ?std.Build.LazyPath {
    const deps = lazyDeps(b) orelse return null;
    const generated = generate(b, sdl, deps, target);
    const dir = b.addWriteFiles();
    for (generated.configured) |c| _ = dir.addCopyFile(c.file, c.name);
    return dir.getDirectory();
}

fn generate(b: *std.Build, sdl: *std.Build.Dependency, deps: Deps, target: std.Build.ResolvedTarget) Generated {
    const triple = target.result.zigTriple(b.allocator) catch @panic("OOM");
    for (memo.items) |m| {
        if (m.b == b and std.mem.eql(u8, m.triple, triple)) return m.generated;
    }
    const tools = hostTools(b, deps);
    const t = target.result;
    var configured: std.ArrayList(Configured) = .empty;
    const inc = b.addWriteFiles();

    // -- X11 --------------------------------------------------------------
    // libX11 configure.ac: XTHREADS and XUSE_MTSAFE_API are set whenever
    // threads are enabled, the default.
    const xlibconf = b.addConfigHeader(.{
        .style = .{ .autoconf_undef = deps.libx11.path("include/X11/XlibConf.h.in") },
        .include_path = "X11/XlibConf.h",
    }, .{ .XTHREADS = 1, .XUSE_MTSAFE_API = 1 });
    stage(b, inc, &configured, xlibconf.getOutputFile(), "X11/XlibConf.h", "libx11/include/X11/XlibConf.h");
    // libXcursor configure.ac: AC_CONFIG_HEADERS substitutes only the
    // library version, so Xcursor.h is the same for every target.
    const xcursor_h = b.addConfigHeader(.{
        .style = .{ .autoconf_undef = deps.libxcursor.path("include/X11/Xcursor/Xcursor.h.in") },
        .include_path = "X11/Xcursor/Xcursor.h",
    }, .{
        .XCURSOR_LIB_MAJOR = xcursor_version[0],
        .XCURSOR_LIB_MINOR = xcursor_version[1],
        .XCURSOR_LIB_REVISION = xcursor_version[2],
    });
    stage(b, inc, &configured, xcursor_h.getOutputFile(), "X11/Xcursor/Xcursor.h", "libxcursor/include/X11/Xcursor/Xcursor.h");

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

    // -- libdecor, libudev, libusb, sndio, libdrm, mesa: plain headers whose
    // installed name differs from the source path.
    _ = inc.addCopyFile(deps.libdecor.path("src/libdecor.h"), "libdecor.h");
    _ = inc.addCopyFile(deps.systemd.path("src/libudev/libudev.h"), "libudev.h");
    _ = inc.addCopyFile(deps.libusb.path("libusb/libusb.h"), "libusb.h");
    _ = inc.addCopyFile(deps.sndio.path("libsndio/sndio.h"), "sndio.h");
    _ = inc.addCopyFile(deps.libdrm_xf86drm.path("xf86drm.h"), "xf86drm.h");
    _ = inc.addCopyFile(deps.libdrm_xf86drmmode.path("xf86drmMode.h"), "xf86drmMode.h");
    _ = inc.addCopyFile(deps.mesa_gbm.path("src/gbm/main/gbm.h"), "gbm.h");
    // Only GL/: mesa's include/ also has EGL/, GLES2/ and KHR/, which must
    // not shadow SDL's own Khronos headers.
    _ = inc.addCopyDirectory(deps.mesa_gl.path("include/GL"), "GL", .{ .include_extensions = &.{".h"} });
    _ = inc.addCopyDirectory(deps.jack2.path("common/jack"), "jack", .{ .include_extensions = &.{".h"} });

    // -- ALSA ---------------------------------------------------------------
    _ = inc.addCopyDirectory(deps.alsa_lib.path("include"), "alsa", .{ .include_extensions = &.{".h"} });
    {
        const run = b.addRunArtifact(tools.gen);
        run.addArg("alsa-asoundlib");
        run.addFileArg(deps.alsa_lib.path("configure.ac"));
        run.addDirectoryArg2(deps.alsa_lib.path("include"), .{});
        const out = run.addOutputFileArg2("asoundlib.h", .{});
        stage(b, inc, &configured, out, "alsa/asoundlib.h", "alsa-lib/include/asoundlib.h");
    }
    {
        const run = b.addRunArtifact(tools.gen);
        run.addArg("alsa-version");
        run.addFileArg(deps.alsa_lib.path("include/Makefile.am"));
        run.addArg(alsa_version);
        const out = run.addOutputFileArg2("version.h", .{});
        stage(b, inc, &configured, out, "alsa/version.h", "alsa-lib/include/version.h");
    }

    // -- PulseAudio, PipeWire -----------------------------------------------
    _ = inc.addCopyDirectory(deps.pulseaudio.path("src/pulse"), "pulse", .{ .include_extensions = &.{".h"} });
    const pulse_version_h = b.addConfigHeader(.{
        .style = .{ .meson = deps.pulseaudio.path("src/pulse/version.h.in") },
        .include_path = "pulse/version.h",
    }, .{
        .PA_MAJOR = pulseaudio_version[0],
        .PA_MINOR = pulseaudio_version[1],
        .PA_API_VERSION = pulseaudio_api_version,
        .PA_PROTOCOL_VERSION = pulseaudio_protocol_version,
    });
    stage(b, inc, &configured, pulse_version_h.getOutputFile(), "pulse/version.h", "pulseaudio/src/pulse/version.h");

    _ = inc.addCopyDirectory(deps.pipewire_src.path("src/pipewire"), "pipewire", .{ .include_extensions = &.{".h"} });
    const pipewire_version_h = b.addConfigHeader(.{
        .style = .{ .meson = deps.pipewire_src.path("src/pipewire/version.h.in") },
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
    _ = inc.addCopyDirectory(deps.dbus.path("dbus"), "dbus", .{ .include_extensions = &.{".h"} });
    const dbus_arch_deps = b.addConfigHeader(.{
        .style = .{ .meson = deps.dbus.path("dbus/dbus-arch-deps.h.in") },
        .include_path = "dbus/dbus-arch-deps.h",
    }, dbusArchDeps(t));
    stage(b, inc, &configured, dbus_arch_deps.getOutputFile(), "dbus/dbus-arch-deps.h", "dbus/dbus/dbus-arch-deps.h");

    // -- GLib, through IBus -----------------------------------------------------
    // The headers stay where they are (include path: glib's root, as
    // <glib/...>, <gobject/...>, <gio/...>, <gmodule/...>); the top-level
    // ones and the generated ones are staged.
    _ = inc.addCopyFile(deps.glib_glib.path("glib/glib.h"), "glib.h");
    _ = inc.addCopyFile(deps.glib_glib.path("glib/glib-object.h"), "glib-object.h");
    _ = inc.addCopyFile(deps.glib_gmodule.path("gmodule/gmodule.h"), "gmodule.h");
    const glibconfig = b.addConfigHeader(.{
        .style = .{ .meson = deps.glib_glib.path("glib/glibconfig.h.in") },
        .include_path = "glibconfig.h",
    }, glibConfig(t));
    stage(b, inc, &configured, glibconfig.getOutputFile(), "glibconfig.h", "glib/glib/glibconfig.h");
    {
        const script = deps.glib_tools.path("tools/gen-visibility-macros.py");
        const run = b.addRunArtifact(tools.gen);
        run.addArg("glib-versions");
        run.addFileArg(script);
        run.addFileArg(deps.glib_glib.path("glib/gversionmacros.h.in"));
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
        run.addFileArg(deps.glib_gobject.path("gobject/glib-enumtypes.h.template"));
        run.addFileArg(deps.glib_glib.path("glib/gunicode.h"));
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
        run.addFileArg(deps.glib_gio.path("gio/gioenumtypes.h.template"));
        run.addArg("--meson-files");
        run.addFileArg(deps.glib_gio.path("gio/meson.build"));
        run.addArg("gio_headers,application_headers,settings_headers,gdbus_headers");
        addDirectoryInput(run, deps.glib_gio.path("gio"));
        stage(b, inc, &configured, out, "gio/gioenumtypes.h", "glib/gio/gioenumtypes.h");
    }

    // -- IBus -------------------------------------------------------------------
    // The release archive is made by `make dist` and ships both headers
    // generated: ibusversion.h (the version only) and ibusenumtypes.h
    // (glib-mkenums over the public headers). Neither depends on the target.
    // The archive has no meson.build, which generating ibusenumtypes.h here
    // would read for its list of headers.
    stage(b, inc, &configured, deps.ibus.path("src/ibusversion.h"), "ibusversion.h", "ibus/src/ibusversion.h");
    stage(b, inc, &configured, deps.ibus.path("src/ibusenumtypes.h"), "ibusenumtypes.h", "ibus/src/ibusenumtypes.h");

    // -- FriBidi ----------------------------------------------------------------
    // SDL includes <fribidi.h>; pkg-config's -I is <includedir>/fribidi.
    // The release archive's lib/ also holds a fribidi-unicode-version.h left
    // over from an older release (Unicode 14.0.0, fribidi 1.0.12); the one
    // generated below, from the archive's own Unicode data, replaces it.
    _ = inc.addCopyDirectory(deps.fribidi.path("lib"), "fribidi", .{
        .include_extensions = &.{".h"},
        .exclude_extensions = &.{"fribidi-unicode-version.h"},
    });
    const fribidi_config = b.addConfigHeader(.{
        .style = .{ .meson = deps.fribidi.path("lib/fribidi-config.h.in") },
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
        .FRIBIDI_INTERFACE_VERSION = fribidi_interface_version,
        .SIZEOF_INT = t.cTypeByteSize(.int),
        .FRIBIDI_MSVC_BUILD_PLACEHOLDER = "#undef FRIBIDI_BUILT_WITH_MSVC",
    });
    stage(b, inc, &configured, fribidi_config.getOutputFile(), "fribidi/fribidi-config.h", "fribidi/lib/fribidi-config.h");
    {
        // gen.tab/meson.build: gen-unicode-version ReadMe.txt BidiMirroring.txt,
        // standard output captured.
        const run = b.addRunArtifact(tools.fribidi_gen_unicode_version);
        run.addFileArg(deps.fribidi.path("gen.tab/unidata/ReadMe.txt"));
        run.addFileArg(deps.fribidi.path("gen.tab/unidata/BidiMirroring.txt"));
        run.addArg("gen-unicode-version");
        const out = run.captureStdOut(.{ .basename = "fribidi-unicode-version.h" });
        stage(b, inc, &configured, out, "fribidi/fribidi-unicode-version.h", "fribidi/gen.tab/fribidi-unicode-version.h");
    }

    // -- Wayland ----------------------------------------------------------------
    const wayland_version_h = b.addConfigHeader(.{
        .style = .{ .meson = deps.wayland_src.path("src/wayland-version.h.in") },
        .include_path = "wayland-version.h",
    }, waylandVersion());
    stage(b, inc, &configured, wayland_version_h.getOutputFile(), "wayland-version.h", "wayland/src/wayland-version.h");

    const protocols = b.addWriteFiles();
    var protocol_sources: std.ArrayList(std.Build.LazyPath) = .empty;
    // The core protocol from wayland itself (SDL's wayland-protocols/wayland.xml
    // is the same file), then every protocol SDL carries, as SDL's CMake
    // globs them (cmake/sdlchecks.cmake WaylandProtocolGen).
    scanProtocol(b, tools, protocols, &protocol_sources, deps.wayland_protocol.path("protocol/wayland.xml"), "wayland");
    for (sdlProtocols(b, sdl)) |name| {
        if (std.mem.eql(u8, name, "wayland")) continue;
        const xml = sdl.path(b.fmt("wayland-protocols/{s}.xml", .{name}));
        scanProtocol(b, tools, protocols, &protocol_sources, xml, name);
    }

    const generated: Generated = .{
        .include = inc.getDirectory(),
        .protocols = protocols.getDirectory(),
        .protocol_sources = protocol_sources.items,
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

/// A run step that reads files of `dir` it learns about only at run time
/// (the headers a meson.build lists) depends on the whole directory.
fn addDirectoryInput(run: *std.Build.Step.Run, dir: std.Build.LazyPath) void {
    run.addDirectoryArg2(dir, .{ .prefix = "--input-dir=" });
}

fn scanProtocol(
    b: *std.Build,
    tools: Tools,
    protocols: *std.Build.Step.WriteFile,
    sources: *std.ArrayList(std.Build.LazyPath),
    xml: std.Build.LazyPath,
    name: []const u8,
) void {
    const header = b.addRunArtifact(tools.wayland_scanner);
    header.addArg("client-header");
    header.addFileArg(xml);
    const header_name = b.fmt("{s}-client-protocol.h", .{name});
    _ = protocols.addCopyFile(header.addOutputFileArg2(header_name, .{}), header_name);

    // SDL's CMake uses private-code with a wayland-scanner of 1.15 or newer.
    const code = b.addRunArtifact(tools.wayland_scanner);
    code.addArg("private-code");
    code.addFileArg(xml);
    sources.append(b.allocator, code.addOutputFileArg2(b.fmt("{s}-protocol.c", .{name}), .{})) catch @panic("OOM");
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

fn hostTools(b: *std.Build, deps: Deps) Tools {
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
        .style = .{ .cmake = deps.expat.path("expat_config.h.cmake") },
        .include_path = "expat_config.h",
    }, expatConfig(host.result));
    const scanner_module = b.createModule(.{ .target = host, .optimize = .safe, .link_libc = true });
    scanner_module.addConfigHeader(expat_config);
    scanner_module.addIncludePath(deps.expat.path("lib"));
    scanner_module.addIncludePath(deps.wayland_src.path("src"));
    scanner_module.addIncludePath(deps.wayland_protocol.path("protocol"));
    const wayland_version_h = b.addConfigHeader(.{
        .style = .{ .meson = deps.wayland_src.path("src/wayland-version.h.in") },
        .include_path = "wayland-version.h",
    }, waylandVersion());
    scanner_module.addConfigHeader(wayland_version_h);
    scanner_module.addCMacro("HAVE_EXPAT_CONFIG_H", "1");
    if (host.result.os.tag != .windows) scanner_module.addCMacro("HAVE_STRNDUP", "1");
    scanner_module.addCSourceFiles(.{
        .root = deps.expat.path("lib"),
        .files = &.{ "xcs.c", "xmlparse.c", "xmlrole.c", "xmltok.c" },
    });
    scanner_module.addCSourceFile(.{
        .file = deps.expat.path(if (host.result.os.tag == .windows)
            "lib/random_rand_s.c"
        else
            "lib/random_dev_urandom.c"),
    });
    scanner_module.addCSourceFiles(.{
        .root = deps.wayland_src.path("src"),
        .files = &.{ "scanner.c", "wayland-util.c" },
    });
    const wayland_scanner = b.addExecutable(.{ .name = "wayland-scanner", .root_module = scanner_module });

    // fribidi gen.tab/meson.build, gen-unicode-version: built without
    // fribidi's config.h, with the few defines it passes on the command line.
    const fribidi_module = b.createModule(.{ .target = host, .optimize = .safe, .link_libc = true });
    for ([_][]const u8{ ".", "lib", "gen.tab" }) |p| fribidi_module.addIncludePath(deps.fribidi.path(p));
    fribidi_module.addCMacro("HAVE_STRINGIZE", "1");
    fribidi_module.addCMacro("DONT_HAVE_FRIBIDI_CONFIG_H", "1");
    fribidi_module.addCMacro("HAVE_STDLIB_H", "1");
    fribidi_module.addCMacro("HAVE_STRING_H", "1");
    if (host.result.os.tag != .windows) {
        fribidi_module.addCMacro("HAVE_STRINGS_H", "1");
        fribidi_module.addCMacro("STDC_HEADERS", "1");
    }
    fribidi_module.addCSourceFile(.{ .file = deps.fribidi.path("gen.tab/gen-unicode-version.c") });
    const fribidi_gen = b.addExecutable(.{ .name = "fribidi-gen-unicode-version", .root_module = fribidi_module });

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
        // free_sized() is in glibc from 2.43, newer than any target here.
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
// SDL_build_config.h

fn dynamic(comptime soname: []const u8) []const u8 {
    return "\"" ++ soname ++ "\"";
}

/// The Linux keys of SDL_build_config.h, as SDL's CMake sets them on a glibc
/// system with every backend's headers present. The few that depend on the
/// glibc version follow the target's.
fn linuxConfig(t: std.Target) LinuxConfig {
    const musl = t.abi.isMusl();
    const glibc_2_38 = if (t.os.versionRange().gnuLibCVersion()) |v|
        v.order(.{ .major = 2, .minor = 38, .patch = 0 }) != .lt
    else
        false;
    return .{
        .HAVE_ALLOCA_H = true,
        .HAVE_ICONV_H = true,
        .HAVE_MALLOC_H = true,
        .HAVE_DLOPEN = true,
        .HAVE_FDATASYNC = true,
        .HAVE_GETHOSTNAME = true,
        .HAVE_SETENV = true,
        .HAVE_UNSETENV = true,
        .HAVE_BCOPY = true,
        .HAVE_WCSLCPY = glibc_2_38,
        .HAVE_WCSLCAT = glibc_2_38,
        .HAVE_STRLCPY = glibc_2_38 or musl,
        .HAVE_STRLCAT = glibc_2_38 or musl,
        .HAVE_INDEX = true,
        .HAVE_RINDEX = true,
        .HAVE_ISINFF = !musl,
        .HAVE_ISNANF = !musl,
        .HAVE_FOPEN64 = !musl,
        .HAVE_FSEEKO64 = !musl,
        .HAVE_MEMFD_CREATE = true,
        .HAVE_POSIX_FALLOCATE = true,
        .HAVE_SIGACTION = true,
        .HAVE_SIGTIMEDWAIT = true,
        .HAVE_SA_SIGACTION = true,
        .HAVE_ST_MTIM = true,
        .HAVE_SETJMP = true,
        .HAVE_NANOSLEEP = true,
        .HAVE_GMTIME_R = true,
        .HAVE_LOCALTIME_R = true,
        .HAVE_NL_LANGINFO = true,
        .HAVE_SYSCONF = true,
        .HAVE_CLOCK_GETTIME = true,
        .HAVE_GETPAGESIZE = true,
        .HAVE_ICONV = true,
        .HAVE_PTHREAD_CONDATTR_SETCLOCK = true,
        .HAVE_PTHREAD_SETNAME_NP = true,
        // CheckPTHREAD: sem_clockwait (glibc 2.30) when present, and then
        // HAVE_SEM_TIMEDWAIT is left unset. musl has only sem_timedwait.
        .HAVE_SEM_CLOCKWAIT = !musl,
        .HAVE_SEM_TIMEDWAIT = musl,
        .HAVE_GETAUXVAL = true,
        .HAVE_PPOLL = true,
        .HAVE_GETRESUID = true,
        .HAVE_GETRESGID = true,
        .HAVE_DBUS_DBUS_H = true,
        .HAVE_FCITX = true,
        .HAVE_IBUS_IBUS_H = true,
        .HAVE_INOTIFY_INIT1 = true,
        .HAVE_INOTIFY = true,
        .HAVE_LIBUSB = true,
        .HAVE_O_CLOEXEC = true,
        .HAVE_LINUX_INPUT_H = true,
        .HAVE_LIBUDEV_H = true,
        .HAVE_LIBDECOR_H = true,
        .HAVE_FRIBIDI_H = true,
        .SDL_FRIBIDI_DYNAMIC = dynamic(sonames.fribidi),
        .HAVE_LIBTHAI_H = true,
        .SDL_LIBTHAI_DYNAMIC = dynamic(sonames.thai),
        .HAVE_POSIX_SPAWN_FILE_ACTIONS_ADDCHDIR_NP = true,

        .SDL_AUDIO_DRIVER_ALSA = true,
        .SDL_AUDIO_DRIVER_ALSA_DYNAMIC = dynamic(sonames.asound),
        .SDL_AUDIO_DRIVER_JACK = true,
        .SDL_AUDIO_DRIVER_JACK_DYNAMIC = dynamic(sonames.jack),
        .SDL_AUDIO_DRIVER_PIPEWIRE = true,
        .SDL_AUDIO_DRIVER_PIPEWIRE_DYNAMIC = dynamic(sonames.pipewire),
        .SDL_AUDIO_DRIVER_PULSEAUDIO = true,
        .SDL_AUDIO_DRIVER_PULSEAUDIO_DYNAMIC = dynamic(sonames.pulse),
        .SDL_AUDIO_DRIVER_SNDIO = true,
        .SDL_AUDIO_DRIVER_SNDIO_DYNAMIC = dynamic(sonames.sndio),
        .SDL_INPUT_LINUXEV = true,
        .SDL_INPUT_LINUXKD = true,
        .SDL_JOYSTICK_LINUX = true,
        .SDL_HAPTIC_LINUX = true,
        .SDL_LIBUSB_DYNAMIC = dynamic(sonames.usb),
        .SDL_UDEV_DYNAMIC = dynamic(sonames.udev),
        .SDL_PROCESS_POSIX = true,
        .SDL_SENSOR_DUMMY = true,
        .SDL_LOADSO_DLOPEN = true,
        .SDL_THREAD_PTHREAD = true,
        .SDL_THREAD_PTHREAD_RECURSIVE_MUTEX = true,
        .SDL_TIME_UNIX = true,
        .SDL_TIMER_UNIX = true,

        .SDL_VIDEO_DRIVER_KMSDRM = true,
        .SDL_VIDEO_DRIVER_KMSDRM_DYNAMIC = dynamic(sonames.drm),
        .SDL_VIDEO_DRIVER_KMSDRM_DYNAMIC_GBM = dynamic(sonames.gbm),
        .SDL_VIDEO_DRIVER_WAYLAND = true,
        .SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC = dynamic(sonames.wayland_client),
        .SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_CURSOR = dynamic(sonames.wayland_cursor),
        .SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_EGL = dynamic(sonames.wayland_egl),
        .SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_LIBDECOR = dynamic(sonames.decor),
        .SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_XKBCOMMON = dynamic(sonames.xkbcommon),
        .SDL_VIDEO_DRIVER_X11 = true,
        .SDL_VIDEO_DRIVER_X11_DYNAMIC = dynamic(sonames.x11),
        .SDL_VIDEO_DRIVER_X11_DYNAMIC_XCURSOR = dynamic(sonames.xcursor),
        .SDL_VIDEO_DRIVER_X11_DYNAMIC_XEXT = dynamic(sonames.xext),
        .SDL_VIDEO_DRIVER_X11_DYNAMIC_XFIXES = dynamic(sonames.xfixes),
        .SDL_VIDEO_DRIVER_X11_DYNAMIC_XINPUT2 = dynamic(sonames.xi),
        .SDL_VIDEO_DRIVER_X11_DYNAMIC_XRANDR = dynamic(sonames.xrandr),
        .SDL_VIDEO_DRIVER_X11_DYNAMIC_XSS = dynamic(sonames.xss),
        .SDL_VIDEO_DRIVER_X11_DYNAMIC_XTEST = dynamic(sonames.xtst),
        .SDL_VIDEO_DRIVER_X11_HAS_XKBLIB = true,
        .SDL_VIDEO_DRIVER_X11_SUPPORTS_GENERIC_EVENTS = true,
        .SDL_VIDEO_DRIVER_X11_XCURSOR = true,
        .SDL_VIDEO_DRIVER_X11_XDBE = true,
        .SDL_VIDEO_DRIVER_X11_XFIXES = true,
        .SDL_VIDEO_DRIVER_X11_XINPUT2 = true,
        .SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_MULTITOUCH = true,
        .SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_SCROLLINFO = true,
        .SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_GESTURE = true,
        .SDL_VIDEO_DRIVER_X11_XRANDR = true,
        .SDL_VIDEO_DRIVER_X11_XSCRNSAVER = true,
        .SDL_VIDEO_DRIVER_X11_XSHAPE = true,
        .SDL_VIDEO_DRIVER_X11_XSYNC = true,
        .SDL_VIDEO_DRIVER_X11_XTEST = true,
        .SDL_VIDEO_OPENGL_ES = true,
        .SDL_VIDEO_OPENGL_GLX = true,
        .SDL_POWER_LINUX = true,
        .SDL_FILESYSTEM_UNIX = true,
        .SDL_FSOPS_POSIX = true,
        .SDL_CAMERA_DRIVER_V4L2 = true,
        .SDL_CAMERA_DRIVER_PIPEWIRE = true,
        .SDL_CAMERA_DRIVER_PIPEWIRE_DYNAMIC = dynamic(sonames.pipewire),
        .DYNAPI_NEEDS_DLOPEN = true,
        .SDL_USE_IME = true,
        .SDL_XKBCOMMON_VERSION_MAJOR = xkbcommon_version[0],
        .SDL_XKBCOMMON_VERSION_MINOR = xkbcommon_version[1],
        .SDL_XKBCOMMON_VERSION_PATCH = xkbcommon_version[2],
        .SDL_LIBDECOR_VERSION_MAJOR = libdecor_version[0],
        .SDL_LIBDECOR_VERSION_MINOR = libdecor_version[1],
        .SDL_LIBDECOR_VERSION_PATCH = libdecor_version[2],
    };
}

const LinuxConfig = struct {
    HAVE_ALLOCA_H: bool,
    HAVE_ICONV_H: bool,
    HAVE_MALLOC_H: bool,
    HAVE_DLOPEN: bool,
    HAVE_FDATASYNC: bool,
    HAVE_GETHOSTNAME: bool,
    HAVE_SETENV: bool,
    HAVE_UNSETENV: bool,
    HAVE_BCOPY: bool,
    HAVE_WCSLCPY: bool,
    HAVE_WCSLCAT: bool,
    HAVE_STRLCPY: bool,
    HAVE_STRLCAT: bool,
    HAVE_INDEX: bool,
    HAVE_RINDEX: bool,
    HAVE_ISINFF: bool,
    HAVE_ISNANF: bool,
    HAVE_FOPEN64: bool,
    HAVE_FSEEKO64: bool,
    HAVE_MEMFD_CREATE: bool,
    HAVE_POSIX_FALLOCATE: bool,
    HAVE_SIGACTION: bool,
    HAVE_SIGTIMEDWAIT: bool,
    HAVE_SA_SIGACTION: bool,
    HAVE_ST_MTIM: bool,
    HAVE_SETJMP: bool,
    HAVE_NANOSLEEP: bool,
    HAVE_GMTIME_R: bool,
    HAVE_LOCALTIME_R: bool,
    HAVE_NL_LANGINFO: bool,
    HAVE_SYSCONF: bool,
    HAVE_CLOCK_GETTIME: bool,
    HAVE_GETPAGESIZE: bool,
    HAVE_ICONV: bool,
    HAVE_PTHREAD_CONDATTR_SETCLOCK: bool,
    HAVE_PTHREAD_SETNAME_NP: bool,
    HAVE_SEM_CLOCKWAIT: bool,
    HAVE_SEM_TIMEDWAIT: bool,
    HAVE_GETAUXVAL: bool,
    HAVE_PPOLL: bool,
    HAVE_GETRESUID: bool,
    HAVE_GETRESGID: bool,
    HAVE_DBUS_DBUS_H: bool,
    HAVE_FCITX: bool,
    HAVE_IBUS_IBUS_H: bool,
    HAVE_INOTIFY_INIT1: bool,
    HAVE_INOTIFY: bool,
    HAVE_LIBUSB: bool,
    HAVE_O_CLOEXEC: bool,
    HAVE_LINUX_INPUT_H: bool,
    HAVE_LIBUDEV_H: bool,
    HAVE_LIBDECOR_H: bool,
    HAVE_FRIBIDI_H: bool,
    SDL_FRIBIDI_DYNAMIC: []const u8,
    HAVE_LIBTHAI_H: bool,
    SDL_LIBTHAI_DYNAMIC: []const u8,
    HAVE_POSIX_SPAWN_FILE_ACTIONS_ADDCHDIR_NP: bool,
    SDL_AUDIO_DRIVER_ALSA: bool,
    SDL_AUDIO_DRIVER_ALSA_DYNAMIC: []const u8,
    SDL_AUDIO_DRIVER_JACK: bool,
    SDL_AUDIO_DRIVER_JACK_DYNAMIC: []const u8,
    SDL_AUDIO_DRIVER_PIPEWIRE: bool,
    SDL_AUDIO_DRIVER_PIPEWIRE_DYNAMIC: []const u8,
    SDL_AUDIO_DRIVER_PULSEAUDIO: bool,
    SDL_AUDIO_DRIVER_PULSEAUDIO_DYNAMIC: []const u8,
    SDL_AUDIO_DRIVER_SNDIO: bool,
    SDL_AUDIO_DRIVER_SNDIO_DYNAMIC: []const u8,
    SDL_INPUT_LINUXEV: bool,
    SDL_INPUT_LINUXKD: bool,
    SDL_JOYSTICK_LINUX: bool,
    SDL_HAPTIC_LINUX: bool,
    SDL_LIBUSB_DYNAMIC: []const u8,
    SDL_UDEV_DYNAMIC: []const u8,
    SDL_PROCESS_POSIX: bool,
    SDL_SENSOR_DUMMY: bool,
    SDL_LOADSO_DLOPEN: bool,
    SDL_THREAD_PTHREAD: bool,
    SDL_THREAD_PTHREAD_RECURSIVE_MUTEX: bool,
    SDL_TIME_UNIX: bool,
    SDL_TIMER_UNIX: bool,
    SDL_VIDEO_DRIVER_KMSDRM: bool,
    SDL_VIDEO_DRIVER_KMSDRM_DYNAMIC: []const u8,
    SDL_VIDEO_DRIVER_KMSDRM_DYNAMIC_GBM: []const u8,
    SDL_VIDEO_DRIVER_WAYLAND: bool,
    SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC: []const u8,
    SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_CURSOR: []const u8,
    SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_EGL: []const u8,
    SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_LIBDECOR: []const u8,
    SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_XKBCOMMON: []const u8,
    SDL_VIDEO_DRIVER_X11: bool,
    SDL_VIDEO_DRIVER_X11_DYNAMIC: []const u8,
    SDL_VIDEO_DRIVER_X11_DYNAMIC_XCURSOR: []const u8,
    SDL_VIDEO_DRIVER_X11_DYNAMIC_XEXT: []const u8,
    SDL_VIDEO_DRIVER_X11_DYNAMIC_XFIXES: []const u8,
    SDL_VIDEO_DRIVER_X11_DYNAMIC_XINPUT2: []const u8,
    SDL_VIDEO_DRIVER_X11_DYNAMIC_XRANDR: []const u8,
    SDL_VIDEO_DRIVER_X11_DYNAMIC_XSS: []const u8,
    SDL_VIDEO_DRIVER_X11_DYNAMIC_XTEST: []const u8,
    SDL_VIDEO_DRIVER_X11_HAS_XKBLIB: bool,
    SDL_VIDEO_DRIVER_X11_SUPPORTS_GENERIC_EVENTS: bool,
    SDL_VIDEO_DRIVER_X11_XCURSOR: bool,
    SDL_VIDEO_DRIVER_X11_XDBE: bool,
    SDL_VIDEO_DRIVER_X11_XFIXES: bool,
    SDL_VIDEO_DRIVER_X11_XINPUT2: bool,
    SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_MULTITOUCH: bool,
    SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_SCROLLINFO: bool,
    SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_GESTURE: bool,
    SDL_VIDEO_DRIVER_X11_XRANDR: bool,
    SDL_VIDEO_DRIVER_X11_XSCRNSAVER: bool,
    SDL_VIDEO_DRIVER_X11_XSHAPE: bool,
    SDL_VIDEO_DRIVER_X11_XSYNC: bool,
    SDL_VIDEO_DRIVER_X11_XTEST: bool,
    SDL_VIDEO_OPENGL_ES: bool,
    SDL_VIDEO_OPENGL_GLX: bool,
    SDL_POWER_LINUX: bool,
    SDL_FILESYSTEM_UNIX: bool,
    SDL_FSOPS_POSIX: bool,
    SDL_CAMERA_DRIVER_V4L2: bool,
    SDL_CAMERA_DRIVER_PIPEWIRE: bool,
    SDL_CAMERA_DRIVER_PIPEWIRE_DYNAMIC: []const u8,
    DYNAPI_NEEDS_DLOPEN: bool,
    SDL_USE_IME: bool,
    SDL_XKBCOMMON_VERSION_MAJOR: i64,
    SDL_XKBCOMMON_VERSION_MINOR: i64,
    SDL_XKBCOMMON_VERSION_PATCH: i64,
    SDL_LIBDECOR_VERSION_MAJOR: i64,
    SDL_LIBDECOR_VERSION_MINOR: i64,
    SDL_LIBDECOR_VERSION_PATCH: i64,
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
