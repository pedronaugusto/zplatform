//! The configured system headers of SDL's Linux build, compared with what
//! each upstream's own build system writes for x86_64-linux-gnu.
//!
//! Run from the repository root:
//!
//!     zig test build/linux/configured_test.zig
//!
//! It runs `zig build linux-configured-headers -Dtarget=x86_64-linux-gnu`
//! into a temporary prefix, then compares each header with its capture in
//! tests/linux/x86_64-linux-gnu/ (see tests/linux/PROVENANCE.md for how each
//! was made). The generator's one-line banner is the only difference allowed:
//! the first line is dropped from both sides when it is Zig's ConfigHeader
//! banner or autoconf's "Generated from ... by configure." line.
const std = @import("std");

const fixtures = "tests/linux/x86_64-linux-gnu";

test "libx11/include/X11/XlibConf.h" {
    try expectMatches("libx11/include/X11/XlibConf.h");
}
test "libxcursor/include/X11/Xcursor/Xcursor.h" {
    try expectMatches("libxcursor/include/X11/Xcursor/Xcursor.h");
}
test "alsa-lib/include/asoundlib.h" {
    try expectMatches("alsa-lib/include/asoundlib.h");
}
test "alsa-lib/include/version.h" {
    try expectMatches("alsa-lib/include/version.h");
}
test "pulseaudio/src/pulse/version.h" {
    try expectMatches("pulseaudio/src/pulse/version.h");
}
test "pipewire/src/pipewire/version.h" {
    try expectMatches("pipewire/src/pipewire/version.h");
}
test "dbus/dbus/dbus-arch-deps.h" {
    try expectMatches("dbus/dbus/dbus-arch-deps.h");
}
test "glib/glib/glibconfig.h" {
    try expectMatches("glib/glib/glibconfig.h");
}
test "glib/glib/gversionmacros.h" {
    try expectMatches("glib/glib/gversionmacros.h");
}
test "glib/glib/glib-visibility.h" {
    try expectMatches("glib/glib/glib-visibility.h");
}
test "glib/gobject/gobject-visibility.h" {
    try expectMatches("glib/gobject/gobject-visibility.h");
}
test "glib/gio/gio-visibility.h" {
    try expectMatches("glib/gio/gio-visibility.h");
}
test "glib/gmodule/gmodule-visibility.h" {
    try expectMatches("glib/gmodule/gmodule-visibility.h");
}
test "glib/gobject/glib-enumtypes.h" {
    try expectMatches("glib/gobject/glib-enumtypes.h");
}
test "glib/gio/gioenumtypes.h" {
    try expectMatches("glib/gio/gioenumtypes.h");
}
test "ibus/src/ibusversion.h" {
    try expectMatches("ibus/src/ibusversion.h");
}
test "ibus/src/ibusenumtypes.h" {
    try expectMatches("ibus/src/ibusenumtypes.h");
}
test "fribidi/lib/fribidi-config.h" {
    try expectMatches("fribidi/lib/fribidi-config.h");
}
test "fribidi/gen.tab/fribidi-unicode-version.h" {
    try expectMatches("fribidi/gen.tab/fribidi-unicode-version.h");
}
test "wayland/src/wayland-version.h" {
    try expectMatches("wayland/src/wayland-version.h");
}

// Every header the build configures has a test above, and every test a
// header: the build's list and this file's list are the same.
test "the build configures exactly the headers tested here" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    const dir_path = try built();
    var dir = try std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(gpa);
    defer walker.deinit();
    var count: usize = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        count += 1;
        const known = for (tested) |name| {
            if (std.mem.eql(u8, name, entry.path)) break true;
        } else false;
        if (!known) {
            std.debug.print("configured by the build but not tested: {s}\n", .{entry.path});
            return error.UntestedHeader;
        }
    }
    try std.testing.expectEqual(tested.len, count);
}

const tested = [_][]const u8{
    "libx11/include/X11/XlibConf.h",
    "libxcursor/include/X11/Xcursor/Xcursor.h",
    "alsa-lib/include/asoundlib.h",
    "alsa-lib/include/version.h",
    "pulseaudio/src/pulse/version.h",
    "pipewire/src/pipewire/version.h",
    "dbus/dbus/dbus-arch-deps.h",
    "glib/glib/glibconfig.h",
    "glib/glib/gversionmacros.h",
    "glib/glib/glib-visibility.h",
    "glib/gobject/gobject-visibility.h",
    "glib/gio/gio-visibility.h",
    "glib/gmodule/gmodule-visibility.h",
    "glib/gobject/glib-enumtypes.h",
    "glib/gio/gioenumtypes.h",
    "ibus/src/ibusversion.h",
    "ibus/src/ibusenumtypes.h",
    "fribidi/lib/fribidi-config.h",
    "fribidi/gen.tab/fribidi-unicode-version.h",
    "wayland/src/wayland-version.h",
};

/// Under the repository's own .zig-cache/tmp; the build's output is small
/// and stays there for inspection after a failure.
const prefix = ".zig-cache/tmp/linux-configured-test";
var built_once = false;

/// Runs the build once for all tests; returns <prefix>/linux-configured.
fn built() ![]const u8 {
    const out = prefix ++ "/linux-configured";
    if (built_once) return out;
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    const result = try std.process.run(gpa, io, .{
        .argv = &.{ "zig", "build", "linux-configured-headers", "-Dtarget=x86_64-linux-gnu", "--prefix", prefix },
    });
    defer gpa.free(result.stdout);
    defer gpa.free(result.stderr);
    if (!result.term.success()) {
        std.debug.print("zig build linux-configured-headers failed:\n{s}\n", .{result.stderr});
        return error.BuildFailed;
    }
    built_once = true;
    return out;
}

fn expectMatches(comptime name: []const u8) !void {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    const dir_path = try built();
    const cwd = std.Io.Dir.cwd();

    const ours_path = try std.fs.path.join(gpa, &.{ dir_path, name });
    defer gpa.free(ours_path);
    const ours = try cwd.readFileAlloc(io, ours_path, gpa, .limited(16 << 20));
    defer gpa.free(ours);
    const theirs = try cwd.readFileAlloc(io, fixtures ++ "/" ++ name, gpa, .limited(16 << 20));
    defer gpa.free(theirs);

    try std.testing.expectEqualStrings(withoutBanner(theirs), withoutBanner(ours));
}

/// The text after the first line when that line is a generator's banner.
fn withoutBanner(text: []const u8) []const u8 {
    const nl = std.mem.findScalar(u8, text, '\n') orelse return text;
    const first = text[0..nl];
    const zig_banner = std.mem.eql(u8, first, "/* This file was generated by ConfigHeader using the Zig Build System. */");
    const autoconf_banner = std.mem.startsWith(u8, first, "/* ") and
        std.mem.endsWith(u8, first, " by configure.  */") and
        std.mem.find(u8, first, ".  Generated from ") != null;
    return if (zig_banner or autoconf_banner) text[nl + 1 ..] else text;
}
