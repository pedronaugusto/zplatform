//! Reads the version in the headers of an SDL this package did not pin, and
//! fails where zplatform cannot stand on it:
//!
//!     sdl-headers INCLUDE OLDEST
//!
//! INCLUDE holds `SDL3`, and OLDEST is the version the raw layer needs, as 3.4.
//! It runs in every build, as the headers may change where their folder does not.
//! The module `sdl_target` of a zplatform over those headers waits for it, and
//! every source of zplatform's imports that, so none compiles over an SDL that is
//! too old, whose functions and structs the raw layer would state wrongly. A
//! newer one has all of this one's: SDL 3 keeps its ABI.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 3) std.process.fatal("usage: sdl-headers INCLUDE OLDEST", .{});
    const include, const oldest_text = args[1..3].*;

    const path = try std.Io.Dir.path.join(arena, &.{ include, "SDL3", "SDL_version.h" });
    const header = std.Io.Dir.cwd().readFileAlloc(init.io, path, arena, .limited(1 << 20)) catch |e|
        std.process.fatal("zplatform: no SDL 3 headers in {s} ({t}): the folder is the one that holds SDL3/SDL_version.h", .{ include, e });
    const found = versionIn(header) orelse
        std.process.fatal("zplatform: {s} states no SDL version", .{path});
    const oldest = try std.SemanticVersion.parse(try arena.print("{s}.0", .{oldest_text}));
    if (!serves(found, oldest)) std.process.fatal(
        "zplatform: the headers in {s} are SDL {f}'s, and this zplatform needs SDL {s} or a newer SDL 3",
        .{ include, found, oldest_text },
    );
}

/// The version `SDL_version.h` defines.
fn versionIn(header: []const u8) ?std.SemanticVersion {
    return .{
        .major = defined(header, "SDL_MAJOR_VERSION") orelse return null,
        .minor = defined(header, "SDL_MINOR_VERSION") orelse return null,
        .patch = defined(header, "SDL_MICRO_VERSION") orelse return null,
    };
}

/// The number `#define name` gives.
fn defined(header: []const u8, name: []const u8) ?u32 {
    var lines = std.mem.tokenizeAny(u8, header, "\r\n");
    while (lines.next()) |line| {
        var words = std.mem.tokenizeAny(u8, line, " \t");
        if (!std.mem.eql(u8, words.next() orelse continue, "#define")) continue;
        if (!std.mem.eql(u8, words.next() orelse continue, name)) continue;
        return std.fmt.parseInt(u32, words.next() orelse return null, 10) catch null;
    }
    return null;
}

fn serves(found: std.SemanticVersion, oldest: std.SemanticVersion) bool {
    return found.major == oldest.major and found.order(oldest) != .lt;
}

test versionIn {
    const header =
        \\ *  This macro is a string describing the version: SDL_MAJOR_VERSION 9
        \\#define SDL_MAJOR_VERSION   3
        \\#define SDL_MINOR_VERSION   4
        \\#define SDL_MICRO_VERSION   22
        \\#define SDL_VERSIONNUM(major, minor, patch) \
        \\    ((major) * 1000000 + (minor) * 1000 + (patch))
    ;
    try std.testing.expectEqual(std.SemanticVersion{ .major = 3, .minor = 4, .patch = 22 }, versionIn(header).?);
    try std.testing.expectEqual(null, versionIn("#define SDL_MAJOR_VERSION 3\n"));
    try std.testing.expectEqual(null, versionIn("#define SDL_MAJOR_VERSION three\n"));
}

test serves {
    const oldest: std.SemanticVersion = .{ .major = 3, .minor = 4, .patch = 0 };
    try std.testing.expect(serves(oldest, oldest));
    try std.testing.expect(serves(.{ .major = 3, .minor = 4, .patch = 1 }, oldest));
    try std.testing.expect(serves(.{ .major = 3, .minor = 6, .patch = 0 }, oldest));
    try std.testing.expect(!serves(.{ .major = 3, .minor = 2, .patch = 30 }, oldest));
    try std.testing.expect(!serves(.{ .major = 4, .minor = 0, .patch = 0 }, oldest));
}
