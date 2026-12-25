//! The system headers of SDL's Linux build that build/linux.zig configures or
//! generates, held to the upstream files they are made from.
//! build/linux/headers.zig lists them, with what each test here proves;
//! build/linux/configured.c compares what they say of the compiler and the
//! libc.
//!
//! The development build (`bay test`) configures the headers for
//! x86_64-linux-gnu on any host and names three directories in the environment:
//! the headers, what wayland-scanner writes and SDL's source. The upstream files
//! are those of third_party/, in the directory the tests run in.
const std = @import("std");
const config = @import("config.zig");
const gen = @import("gen.zig");
const headers = @import("headers.zig");

test {
    _ = gen;
}

test "the build configures exactly the headers listed" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var dir = try std.Io.Dir.cwd().openDir(io, try variable(arena, configured_variable), .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(arena);
    var count: usize = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        count += 1;
        const path = try arena.dupe(u8, entry.path);
        std.mem.replaceScalar(u8, path, '\\', '/');
        const known = for (headers.configured) |h| {
            if (std.mem.eql(u8, h.name, path)) break true;
        } else false;
        if (!known) {
            std.debug.print("configured by the build but not in build/linux/headers.zig: {s}\n", .{path});
            return error.UnlistedHeader;
        }
    }
    try std.testing.expectEqual(headers.configured.len, count);
}

test "no generated file has a carriage return, on any host" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    for ([_][]const u8{ configured_variable, protocols_variable }) |name| {
        const root = try variable(arena, name);
        var dir = try std.Io.Dir.cwd().openDir(io, root, .{ .iterate = true });
        defer dir.close(io);
        var walker = try dir.walk(arena);
        var count: usize = 0;
        while (try walker.next(io)) |entry| {
            if (entry.kind != .file) continue;
            count += 1;
            const text = try read(arena, try std.Io.Dir.path.join(arena, &.{ root, entry.path }));
            const at = std.mem.findScalar(u8, text, '\r') orelse continue;
            std.debug.print("{s}: a carriage return at byte {d}\n", .{ entry.path, at });
            return error.CarriageReturn;
        }
        try std.testing.expect(count != 0);
    }
}

test "no placeholder is left" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    // The #undef lines upstream means to write.
    const meant = [_][]const u8{
        "#undef G_HAVE_FREE_SIZED",        "#undef GLIB_VERSION_MIN_REQUIRED",
        "#undef GLIB_VERSION_MAX_ALLOWED", "#undef FRIBIDI_BUILT_WITH_MSVC",
    };
    for (headers.configured) |h| {
        var lines = std.mem.splitScalar(u8, try configured(arena, h.name), '\n');
        while (lines.next()) |line| {
            const left = placeholder(line) or
                std.mem.startsWith(u8, line, "#mesondefine") or
                std.mem.startsWith(u8, line, "#cmakedefine") or
                (std.mem.startsWith(u8, line, "#undef") and !contains(&meant, line));
            if (!left) continue;
            std.debug.print("{s}: {s}\n", .{ h.name, line });
            return error.PlaceholderLeft;
        }
    }
}

/// Whether `line` holds an `@NAME@`.
fn placeholder(line: []const u8) bool {
    var at = std.mem.findScalar(u8, line, '@') orelse return false;
    while (std.mem.findScalarPos(u8, line, at + 1, '@')) |end| : (at = end) {
        if (end == at + 1) continue;
        for (line[at + 1 .. end]) |c| {
            if (!std.ascii.isAlphanumeric(c) and c != '_') break;
        } else return true;
    }
    return false;
}

test "each version is the pinned one" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const Row = struct {
        header: []const u8,
        /// A dependency of tools/linux-headers/build.zig.zon.
        pin: []const u8,
        numbers: []const []const u8 = &.{},
        /// A define whose value is the whole version.
        text: ?[]const u8 = null,
        /// What upstream adds to its version there.
        suffix: []const u8 = "",
        /// The version has a part after the numbers.
        longer: bool = false,
    };
    const rows = [_]Row{
        .{ .header = "libxcursor/include/X11/Xcursor/Xcursor.h", .pin = "libxcursor", .numbers = &.{ "XCURSOR_LIB_MAJOR", "XCURSOR_LIB_MINOR", "XCURSOR_LIB_REVISION" } },
        .{ .header = "alsa-lib/include/version.h", .pin = "alsa_lib", .numbers = &.{ "SND_LIB_MAJOR", "SND_LIB_MINOR", "SND_LIB_SUBMINOR" }, .text = "SND_LIB_VERSION_STR", .longer = true },
        .{ .header = "pulseaudio/src/pulse/version.h", .pin = "pulseaudio", .numbers = &.{ "PA_MAJOR", "PA_MINOR" }, .text = "pa_get_headers_version()", .suffix = ".0" },
        .{ .header = "pipewire/src/pipewire/version.h", .pin = "pipewire_src", .numbers = &.{ "PW_MAJOR", "PW_MINOR", "PW_MICRO" }, .text = "pw_get_headers_version()" },
        .{ .header = "dbus/dbus/dbus-arch-deps.h", .pin = "dbus", .numbers = &.{ "DBUS_MAJOR_VERSION", "DBUS_MINOR_VERSION", "DBUS_MICRO_VERSION" }, .text = "DBUS_VERSION_STRING" },
        .{ .header = "glib/glib/glibconfig.h", .pin = "glib_glib", .numbers = &.{ "GLIB_MAJOR_VERSION", "GLIB_MINOR_VERSION", "GLIB_MICRO_VERSION" } },
        .{ .header = "ibus/src/ibusversion.h", .pin = "ibus", .numbers = &.{ "IBUS_MAJOR_VERSION", "IBUS_MINOR_VERSION", "IBUS_MICRO_VERSION" } },
        .{ .header = "fribidi/lib/fribidi-config.h", .pin = "fribidi", .numbers = &.{ "FRIBIDI_MAJOR_VERSION", "FRIBIDI_MINOR_VERSION", "FRIBIDI_MICRO_VERSION" }, .text = "FRIBIDI_VERSION" },
        .{ .header = "wayland/src/wayland-version.h", .pin = "wayland_src", .numbers = &.{ "WAYLAND_VERSION_MAJOR", "WAYLAND_VERSION_MINOR", "WAYLAND_VERSION_MICRO" }, .text = "WAYLAND_VERSION" },
    };
    const manifest = try read(arena, config.manifest_path);
    for (rows) |row| {
        errdefer std.debug.print("{s}: not the version {s} pins as {s}\n", .{ row.header, config.manifest_path, row.pin });
        const text = try configured(arena, row.header);
        var version: std.ArrayList(u8) = .empty;
        for (row.numbers, 0..) |name, i| {
            if (i != 0) try version.append(arena, '.');
            try version.appendSlice(arena, define(text, name) orelse return error.NoVersion);
        }
        if (row.text) |name| {
            const whole = define(text, name) orelse return error.NoVersion;
            const text_version = std.mem.cutSuffix(u8, whole, row.suffix) orelse return error.NoVersion;
            const rest = std.mem.cutPrefix(u8, text_version, version.items) orelse return error.NumbersDiffer;
            try std.testing.expect(if (row.longer) std.mem.startsWith(u8, rest, ".") else rest.len == 0);
            try version.appendSlice(arena, rest);
        }
        try std.testing.expect(config.pinnedAt(manifest, row.pin, version.items));
    }
}

// That these are upstream's numbers is for tools/linux-headers to say, which
// reads the build files they come from.
test "each number is the one build/linux/config.zig quotes" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const fribidi = try configured(arena, "fribidi/lib/fribidi-config.h");
    try expectNumber(config.fribidi_interface_version, fribidi, "FRIBIDI_INTERFACE_VERSION");
    const unicode = define(try configured(arena, "fribidi/gen.tab/fribidi-unicode-version.h"), "FRIBIDI_UNICODE_VERSION").?;
    const named = try arena.print("for version {s} of the", .{unicode});
    try std.testing.expect(std.mem.find(u8, try input(arena, "fribidi/gen.tab/unidata/ReadMe.txt"), named) != null);

    const pulseaudio = try configured(arena, "pulseaudio/src/pulse/version.h");
    try expectNumber(config.pulseaudio_api_version, pulseaudio, "PA_API_VERSION");
    try expectNumber(config.pulseaudio_protocol_version, pulseaudio, "PA_PROTOCOL_VERSION");

    // PipeWire names its pkg-config module for the API version, and SDL's CMake
    // looks for that module.
    const pipewire = try configured(arena, "pipewire/src/pipewire/version.h");
    const module = try arena.print("set(PipeWire_PKG_CONFIG_SPEC libpipewire-{s}>=", .{define(pipewire, "PW_API_VERSION").?});
    const checks = try read(arena, try std.Io.Dir.path.join(arena, &.{ try variable(arena, "ZPLATFORM_SDL"), "cmake/sdlchecks.cmake" }));
    try std.testing.expect(std.mem.find(u8, checks, module) != null);

    // The number is a release's, and not a pre-release's, whose third part
    // would have a letter.
    const alsa = try configured(arena, "alsa-lib/include/version.h");
    try std.testing.expectEqual(null, std.mem.findNone(u8, define(alsa, "SND_LIB_VERSION_STR").?, "0123456789."));
    try expectNumber(config.alsa_extraver, alsa, "SND_LIB_EXTRAVER");
}

/// `text` defines `name` as `number`.
fn expectNumber(number: u32, text: []const u8, name: []const u8) !void {
    errdefer std.debug.print("{s} is not {d}\n", .{ name, number });
    try std.testing.expectEqual(number, try std.fmt.parseInt(u32, define(text, name) orelse return error.NoNumber, 10));
}

/// The value of `#define NAME value`, without its quotes and parentheses.
fn define(text: []const u8, name: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var words = std.mem.tokenizeAny(u8, line, " \t");
        if (!std.mem.eql(u8, words.next() orelse continue, "#define")) continue;
        if (!std.mem.eql(u8, words.next() orelse continue, name)) continue;
        return std.mem.trim(u8, words.next() orelse return null, "\"()");
    }
    return null;
}

test "GLib's version macros are those of its script" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const script = try input(arena, "glib/tools/gen-visibility-macros.py");
    const last = try std.fmt.parseInt(u32, define(try configured(arena, "glib/glib/glibconfig.h"), "GLIB_MINOR_VERSION").?, 10);

    // One line of the template becomes a macro for each release.
    const versions = try configured(arena, "glib/glib/gversionmacros.h");
    const before, const after = std.mem.cut(u8, try input(arena, "glib/glib/gversionmacros.h.in"), "@GLIB_VERSIONS@\n").?;
    try std.testing.expect(std.mem.startsWith(u8, versions, before));
    try std.testing.expect(std.mem.endsWith(u8, versions, after));
    var expected: std.ArrayList([]const u8) = .empty;
    try addDirectives(arena, &expected, before, "", 0);
    var minor: u32 = 2;
    while (minor <= last) : (minor += 2) try addDirectives(arena, &expected, try literal(script, "gen_versions_macros", 0), "", minor);
    try addDirectives(arena, &expected, after, "", 0);
    try expectDirectives(arena, "glib/glib/gversionmacros.h", expected.items);

    for ([_][2][]const u8{
        .{ "GLIB", "glib/glib/glib-visibility.h" },
        .{ "GOBJECT", "glib/gobject/gobject-visibility.h" },
        .{ "GIO", "glib/gio/gio-visibility.h" },
        .{ "GMODULE", "glib/gmodule/gmodule-visibility.h" },
    }) |namespace| {
        expected = .empty;
        try addDirectives(arena, &expected, try literal(script, "gen_visibility_macros", 0), namespace[0], 0);
        minor = 26;
        while (minor <= last) : (minor += 2) {
            try addDirectives(arena, &expected, try literal(script, "gen_visibility_macros", 1), namespace[0], minor);
        }
        try expectDirectives(arena, namespace[1], expected.items);
    }
}

/// The text the Python function `name` writes with its f-string number `index`.
fn literal(script: []const u8, comptime name: []const u8, index: usize) ![]const u8 {
    _, var rest = std.mem.cut(u8, script, "def " ++ name ++ "(") orelse return error.NoFunction;
    for (0..index + 1) |i| {
        _, const from = std.mem.cut(u8, rest, "f\"\"\"") orelse return error.NoText;
        const text, rest = std.mem.cut(u8, from, "\"\"\"") orelse return error.NoText;
        if (i == index) return text;
    }
    unreachable;
}

/// The preprocessor lines of `text`, with the script's two fields filled in.
fn addDirectives(arena: std.mem.Allocator, out: *std.ArrayList([]const u8), text: []const u8, namespace: []const u8, minor: u32) !void {
    const number = try arena.print("{d}", .{minor});
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const directive = std.mem.trimStart(u8, line, " ");
        if (!std.mem.startsWith(u8, directive, "#")) continue;
        const named = try std.mem.replaceOwned(u8, arena, directive, "{ns}", namespace);
        try out.append(arena, try std.mem.replaceOwned(u8, arena, named, "{minor}", number));
    }
}

/// The header `name` has these preprocessor lines and no others.
fn expectDirectives(arena: std.mem.Allocator, name: []const u8, expected: []const []const u8) !void {
    errdefer std.debug.print("{s} is not what the script writes\n", .{name});
    var found: std.ArrayList([]const u8) = .empty;
    try addDirectives(arena, &found, try configured(arena, name), "", 0);
    for (0..@min(expected.len, found.items.len)) |i| try std.testing.expectEqualStrings(expected[i], found.items[i]);
    try std.testing.expectEqual(expected.len, found.items.len);
}

test "each enumeration of GLib's headers has its type function" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const unicode = [_][]const u8{"glib/glib/gunicode.h"};
    try std.testing.expectEqual(try enumerations(arena, &unicode, "glib/gobject/glib-enumtypes.h"), typeFunctions(try configured(arena, "glib/gobject/glib-enumtypes.h")));

    // gio.h includes each header of the platform-independent API.
    var included: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, try input(arena, "glib/gio/gio.h"), '\n');
    while (lines.next()) |line| {
        const prefix = "#include <gio/";
        if (!std.mem.startsWith(u8, line, prefix)) continue;
        const name = line[prefix.len..std.mem.findScalar(u8, line, '>').?];
        // The header under test.
        if (std.mem.eql(u8, name, "gioenumtypes.h")) continue;
        try included.append(arena, try arena.print("glib/gio/{s}", .{name}));
    }
    try std.testing.expect(included.items.len > 100);
    try std.testing.expectEqual(try enumerations(arena, included.items, "glib/gio/gioenumtypes.h"), typeFunctions(try configured(arena, "glib/gio/gioenumtypes.h")));
}

/// The number of public enumerations in `files`, each of which must have its
/// function in the configured header `name`.
fn enumerations(arena: std.mem.Allocator, files: []const []const u8, name: []const u8) !usize {
    // g_socket_family_get_type and GSocketFamily are the same without case
    // and underscores.
    const functions = try std.mem.replaceOwned(u8, arena, try configured(arena, name), "_", "");
    var count: usize = 0;
    for (files) |file| {
        const text = try input(arena, file);
        var at: usize = 0;
        while (std.mem.findPos(u8, text, at, "typedef enum")) |start| {
            const open = std.mem.findScalarPos(u8, text, start, '{') orelse break;
            at = std.mem.findPos(u8, text, open, "\n}") orelse break;
            // glib-mkenums' own mark for one it is to leave out.
            const line_end = std.mem.findScalarPos(u8, text, open, '\n').?;
            if (std.mem.find(u8, text[start..line_end], "< skip >") != null) continue;
            const end = std.mem.findScalarPos(u8, text, at, ';') orelse break;
            // A macro may come before the name or after it.
            var words = std.mem.tokenizeAny(u8, text[at + 2 .. end], " \t\n");
            const type_name = while (words.next()) |word| {
                const plain = for (word) |c| {
                    if (!std.ascii.isAlphanumeric(c)) break false;
                } else true;
                if (plain and std.mem.findAny(u8, word, "abcdefghijklmnopqrstuvwxyz") != null) break word;
            } else return error.NoTypeName;
            const function = try arena.print("GType {s}gettype (void)", .{try std.ascii.allocLowerString(arena, type_name)});
            if (std.mem.find(u8, functions, function) == null) {
                std.debug.print("{s}: no type function for {s} of {s}\n", .{ name, type_name, file });
                return error.MissingTypeFunction;
            }
            count += 1;
        }
    }
    try std.testing.expect(count != 0);
    return count;
}

fn typeFunctions(text: []const u8) usize {
    return std.mem.count(u8, text, "_get_type (void)");
}

test "asoundlib.h is what alsa-lib's configure.ac writes" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const text = try configured(arena, "alsa-lib/include/asoundlib.h");
    try std.testing.expect(std.mem.startsWith(u8, text, try input(arena, "alsa-lib/include/asoundlib-head.h")));
    try std.testing.expect(std.mem.endsWith(u8, text, try input(arena, "alsa-lib/include/asoundlib-tail.h")));
    // Every part of the library is on by default, so each of its headers is there.
    _, const block = std.mem.cut(u8, try input(arena, "alsa-lib/configure.ac"), "echo \"Creating asoundlib.h...\"").?;
    var upstream = std.mem.splitSequence(u8, block, "#include <alsa/");
    var ours = std.mem.splitSequence(u8, text, "#include <alsa/");
    _ = upstream.next();
    _ = ours.next();
    var count: usize = 0;
    while (upstream.next()) |part| : (count += 1) {
        const name, _ = std.mem.cutScalar(u8, part, '>').?;
        const found, _ = std.mem.cutScalar(u8, ours.next() orelse "missing>", '>').?;
        try std.testing.expectEqualStrings(name, found);
    }
    try std.testing.expectEqual(null, ours.next());
    try std.testing.expect(count != 0);
}

// ---------------------------------------------------------------------------

const configured_variable = "ZPLATFORM_LINUX_CONFIGURED";
const protocols_variable = "ZPLATFORM_LINUX_PROTOCOLS";

fn configured(arena: std.mem.Allocator, name: []const u8) ![]const u8 {
    return read(arena, try std.Io.Dir.path.join(arena, &.{ try variable(arena, configured_variable), name }));
}

/// A file of third_party/, by its project and path there.
fn input(arena: std.mem.Allocator, name: []const u8) ![]const u8 {
    return read(arena, try arena.print("third_party/{s}", .{name}));
}

fn read(arena: std.mem.Allocator, path: []const u8) ![]const u8 {
    errdefer std.debug.print("cannot read {s}\n", .{path});
    return std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, arena, .limited(16 << 20));
}

fn variable(arena: std.mem.Allocator, name: []const u8) ![]const u8 {
    return std.testing.environ.getAlloc(arena, name) catch |err| switch (err) {
        error.EnvironmentVariableMissing => {
            std.debug.print("{s} is not set: run these tests through the development build (bay test)\n", .{name});
            return error.VariableMissing;
        },
        else => |e| return e,
    };
}

fn contains(list: []const []const u8, text: []const u8) bool {
    for (list) |item| if (std.mem.eql(u8, item, text)) return true;
    return false;
}
