//! The configured system headers of SDL's Linux build: which ones there are.
//!
//! The development build (`bay test`) configures the headers for
//! x86_64-linux-gnu on any host and names their directory in the environment
//! as `ZPLATFORM_LINUX_CONFIGURED`; the test checks that it holds exactly the
//! headers listed here. Their text is not compared with upstream's own
//! configure output (docs/testing.md, "The Linux headers").
const std = @import("std");

test "the build configures exactly these headers" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    const dir_path = try built();
    defer gpa.free(dir_path);
    var dir = try std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(gpa);
    defer walker.deinit();
    var count: usize = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        count += 1;
        const path = try gpa.dupe(u8, entry.path);
        defer gpa.free(path);
        std.mem.replaceScalar(u8, path, '\\', '/');
        const known = for (expected) |name| {
            if (std.mem.eql(u8, name, path)) break true;
        } else false;
        if (!known) {
            std.debug.print("configured by the build but not listed here: {s}\n", .{path});
            return error.UnlistedHeader;
        }
    }
    try std.testing.expectEqual(expected.len, count);
}

const expected = [_][]const u8{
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

/// The environment variable naming the directory of configured headers.
const configured_variable = "ZPLATFORM_LINUX_CONFIGURED";

/// The directory the build configured the headers into; the caller frees it.
fn built() ![]u8 {
    return std.testing.environ.getAlloc(std.testing.allocator, configured_variable) catch |err| switch (err) {
        error.EnvironmentVariableMissing => {
            std.debug.print("{s} is not set: run these tests through the development build (bay test)\n", .{configured_variable});
            return error.ConfiguredHeadersUnnamed;
        },
        else => |e| return e,
    };
}
