//! The SDL_build_config.h that build/android.zig makes, against the one SDL
//! keeps for Android by hand (include/build_config/SDL_build_config_android.h),
//! which its ndk-build uses. What that one has, this has: it is older than some
//! of the functions here and has no API levels, so this has more.
//!
//! The development build (`bay test`) makes the header for two API levels and
//! names their folders, and SDL's, in the environment. None of it needs the
//! NDK.
const std = @import("std");

/// The functions Android has from a level between the two on, and the one SDL
/// takes only below.
const newer = [_][]const u8{ "HAVE_SIGTIMEDWAIT", "HAVE_FSEEKO64", "HAVE_NL_LANGINFO", "HAVE_ICONV", "HAVE_MEMFD_CREATE", "HAVE_SEM_CLOCKWAIT" };
const older = [_][]const u8{"HAVE_SEM_TIMEDWAIT"};

test "what SDL's own configuration for Android has, the newest API level's has" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const by_hand = try defined(arena, "ZPLATFORM_SDL", "include/build_config/SDL_build_config_android.h");
    try std.testing.expect(by_hand.count() > 100);
    const made = try defined(arena, levels[1], "SDL_build_config.h");
    for (by_hand.keys()) |key| {
        // The header's own guard, and the one of the file that includes it.
        if (std.mem.endsWith(u8, key, "_h_")) continue;
        errdefer std.debug.print("{s}: SDL's own configuration has it, and build/android.zig's does not\n", .{key});
        try std.testing.expect(made.contains(key));
    }
}

test "a function is there from its API level on" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const lowest = try defined(arena, levels[0], "SDL_build_config.h");
    const highest = try defined(arena, levels[1], "SDL_build_config.h");
    for (newer) |key| {
        errdefer std.debug.print("{s}\n", .{key});
        try std.testing.expect(!lowest.contains(key));
        try std.testing.expect(highest.contains(key));
    }
    for (older) |key| {
        errdefer std.debug.print("{s}\n", .{key});
        try std.testing.expect(lowest.contains(key));
        try std.testing.expect(!highest.contains(key));
    }
}

/// The folders of the header for API level 21, SDL's lowest, and for 36.
const levels = [_][]const u8{ "ZPLATFORM_ANDROID_21", "ZPLATFORM_ANDROID_36" };

/// The names `#define`d in `file` of the folder the variable names.
fn defined(arena: std.mem.Allocator, variable: []const u8, file: []const u8) !std.array_hash_map.String(void) {
    const path = std.testing.environ.getAlloc(arena, variable) catch |err| {
        std.debug.print("{s} is not set: run these tests through the development build (bay test)\n", .{variable});
        return err;
    };
    var dir = try std.Io.Dir.cwd().openDir(std.testing.io, path, .{});
    defer dir.close(std.testing.io);
    const text = try dir.readFileAlloc(std.testing.io, file, arena, .limited(1 << 20));
    var names: std.array_hash_map.String(void) = .empty;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        // `# define`, as some of them have it.
        var words = std.mem.tokenizeAny(u8, line, "# \t");
        if (!std.mem.startsWith(u8, std.mem.trimStart(u8, line, " \t"), "#")) continue;
        if (!std.mem.eql(u8, words.next() orelse continue, "define")) continue;
        try names.put(arena, words.next() orelse continue, {});
    }
    return names;
}
