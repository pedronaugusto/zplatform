//! The system headers build/linux.zig configures or generates: how upstream
//! makes each, how this build does, and what the tests compare. The
//! table is part of docs/linux-config.md, and build/linux/configured_test.zig
//! checks that the build configures these headers and no others.
//!
//! Development only: a consumer's build does not run this file.
const std = @import("std");

pub const Header = struct {
    /// "<project>/<path in the upstream build tree>"
    name: []const u8,
    upstream: []const u8,
    ours: []const u8,
    proof: []const u8,
};

const template = "Zig's ConfigHeader, from upstream's template";
const facts = "What it says of the compiler and the libc is compared with Zig's, for each Linux target (build/linux/configured.c).";
const version = "Its version is the pinned one.";
const visibility = "Its preprocessor lines are those of the script, for each GLib release up to the pinned one.";
const generator = "build/linux/gen.zig";

pub const configured = [_]Header{
    .{
        .name = "libx11/include/X11/XlibConf.h",
        .upstream = "configure",
        .ours = template,
        .proof = "Both of its defines are set, for threads (build/linux/configured.c).",
    },
    .{ .name = "libxcursor/include/X11/Xcursor/Xcursor.h", .upstream = "configure", .ours = template, .proof = version },
    .{
        .name = "alsa-lib/include/asoundlib.h",
        .upstream = "configure.ac, a shell block",
        .ours = generator ++ ", which runs that block for Linux",
        .proof = "It begins and ends with upstream's asoundlib-head.h and asoundlib-tail.h, and includes the headers configure.ac names, in that order.",
    },
    .{
        .name = "alsa-lib/include/version.h",
        .upstream = "include/Makefile.am, the rule of stamp-vh",
        .ours = generator ++ ", which runs that rule",
        .proof = version ++ " SND_LIB_EXTRAVER is the number in acinclude.m4 (*).",
    },
    .{ .name = "pulseaudio/src/pulse/version.h", .upstream = "meson, a template", .ours = template, .proof = version ++ " The API and protocol numbers are those of its meson.build (*)." },
    .{ .name = "pipewire/src/pipewire/version.h", .upstream = "meson, a template", .ours = template, .proof = version ++ " The API version is the one in the pkg-config name SDL's CMake looks for." },
    .{ .name = "dbus/dbus/dbus-arch-deps.h", .upstream = "meson, a template", .ours = template, .proof = facts ++ " " ++ version },
    .{
        .name = "glib/glib/glibconfig.h",
        .upstream = "meson, a template",
        .ours = template,
        .proof = facts ++ " " ++ version ++ " Not compared: G_HAVE_GROWING_STACK, GLIB_USING_SYSTEM_PRINTF, G_MODULE_SUFFIX and the types pointers are cast through. G_HAVE_FREE_SIZED is left off, though glibc has free_sized from 2.43.",
    },
    .{ .name = "glib/glib/gversionmacros.h", .upstream = "tools/gen-visibility-macros.py", .ours = generator ++ ", with the script's own text", .proof = visibility ++ " The rest is upstream's template." },
    .{ .name = "glib/glib/glib-visibility.h", .upstream = "tools/gen-visibility-macros.py", .ours = generator ++ ", with the script's own text", .proof = visibility },
    .{ .name = "glib/gobject/gobject-visibility.h", .upstream = "tools/gen-visibility-macros.py", .ours = generator ++ ", with the script's own text", .proof = visibility },
    .{ .name = "glib/gio/gio-visibility.h", .upstream = "tools/gen-visibility-macros.py", .ours = generator ++ ", with the script's own text", .proof = visibility },
    .{ .name = "glib/gmodule/gmodule-visibility.h", .upstream = "tools/gen-visibility-macros.py", .ours = generator ++ ", with the script's own text", .proof = visibility },
    .{ .name = "glib/gobject/glib-enumtypes.h", .upstream = "gobject/glib-mkenums", .ours = generator, .proof = enums },
    .{ .name = "glib/gio/gioenumtypes.h", .upstream = "gobject/glib-mkenums", .ours = generator, .proof = enums },
    .{
        .name = "ibus/src/ibusversion.h",
        .upstream = "configure",
        .ours = "Used as the release archive ships it",
        .proof = "Upstream's own output. " ++ version,
    },
    .{
        .name = "ibus/src/ibusenumtypes.h",
        .upstream = "glib-mkenums",
        .ours = "Used as the release archive ships it",
        .proof = "Upstream's own output.",
    },
    .{ .name = "fribidi/lib/fribidi-config.h", .upstream = "meson, a template", .ours = template, .proof = facts ++ " " ++ version ++ " The interface version is the one in meson.build (*)." },
    .{
        .name = "fribidi/gen.tab/fribidi-unicode-version.h",
        .upstream = "gen.tab/gen-unicode-version.c",
        .ours = "The same program, built for the host",
        .proof = "Its version is the one the archive's Unicode data names.",
    },
    .{ .name = "wayland/src/wayland-version.h", .upstream = "meson, a template", .ours = template, .proof = version },
};

const enums = "Each public enumeration of the headers has its type function. The same generator writes IBus's ibusenumtypes.h, from IBus's template and headers, as the IBus archive ships it (*).";

pub fn render(w: *std.Io.Writer) !void {
    try w.writeAll(
        \\
        \\## The system headers
        \\
        \\What is marked (*) needs a file `third_party/` does not have: the comparison
        \\with upstream checks it, and no test does.
        \\
        \\| Header | How upstream makes it | How this build does | What a test compares |
        \\|---|---|---|---|
        \\
    );
    for (configured) |h| try w.print("| `{s}` | {s} | {s} | {s} |\n", .{ h.name, h.upstream, h.ours, h.proof });
}
