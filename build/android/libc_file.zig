//! Tells Zig where Android's C library is, in a file as `zig libc` prints one:
//!
//!     android-libc-file NDK SYSROOT TRIPLE LEVEL
//!     android-libc-file NDK SYSROOT TRIPLE LEVEL OUT
//!
//! The library is the NDK's, whose headers serve every API level and whose
//! libraries are a folder a level. The first form looks whether the NDK has that
//! level, and says in words what is missing: the compiler would only name a
//! header or an object it did not find. It runs in every build, as an NDK may
//! change behind its path.
//!
//! The second writes the file. It reads nothing: the paths stay as they are
//! given, links in them too, so the same arguments always give the same file.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 5 and args.len != 6) std.process.fatal("usage: android-libc-file NDK SYSROOT TRIPLE LEVEL [OUT]", .{});
    const ndk, const sysroot, const triple, const level = args[1..5].*;
    if (args.len == 5) return look(arena, init.io, ndk, sysroot, triple, level);

    // Put in its place whole: a compiler may read the one another run wrote.
    var file = try std.Io.Dir.cwd().createFileAtomic(init.io, args[5], .{ .replace = true });
    defer file.deinit(init.io);
    try file.file.writeStreamingAll(init.io, try libcFile(arena, sysroot, triple, level));
    try file.replace(init.io);
}

fn look(arena: std.mem.Allocator, io: std.Io, ndk: []const u8, sysroot: []const u8, triple: []const u8, level: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    const properties = try std.Io.Dir.path.join(arena, &.{ ndk, "source.properties" });
    for ([_][]const u8{ properties, sysroot }) |path| cwd.access(io, path, .{}) catch |e|
        std.process.fatal("no NDK for this system in {s} ({t}); the folder is the one that holds source.properties", .{ ndk, e });
    const libraries = try std.Io.Dir.path.join(arena, &.{ sysroot, "usr", "lib", triple });
    const start = try std.Io.Dir.path.join(arena, &.{ libraries, level, "crtbegin_so.o" });
    cwd.access(io, start, .{}) catch |e| switch (e) {
        error.FileNotFound => std.process.fatal(
            "the NDK in {s} has no API level {s} for {s}; it has {s}",
            .{ ndk, level, triple, try levels(arena, io, libraries) },
        ),
        else => return e,
    };
}

/// Every key must be there, and those of other systems are empty.
fn libcFile(arena: std.mem.Allocator, sysroot: []const u8, triple: []const u8, level: []const u8) ![]const u8 {
    const include = try std.Io.Dir.path.join(arena, &.{ sysroot, "usr", "include" });
    const crt = try std.Io.Dir.path.join(arena, &.{ sysroot, "usr", "lib", triple, level });
    return arena.print(
        \\include_dir={s}
        \\sys_include_dir={s}
        \\cc_dir={s}
        \\crt_dir={s}
        \\msvc_lib_dir=
        \\kernel32_lib_dir=
        \\darwin_sdk_dir=
        \\
    , .{ include, try std.Io.Dir.path.join(arena, &.{ include, triple }), crt, crt });
}

/// The API levels in `path`, lowest first, as "21, 22, 23".
fn levels(arena: std.mem.Allocator, io: std.Io, path: []const u8) ![]const u8 {
    var dir = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return "none";
    defer dir.close(io);
    var found: std.ArrayList(u32) = .empty;
    var entries = dir.iterate();
    while (try entries.next(io)) |entry| {
        // The static libraries lie beside the levels' folders.
        if (std.mem.findNone(u8, entry.name, "0123456789") != null) continue;
        try found.append(arena, try std.fmt.parseInt(u32, entry.name, 10));
    }
    if (found.items.len == 0) return "none";
    std.mem.sort(u32, found.items, {}, std.sort.asc(u32));
    var text: std.ArrayList(u8) = .empty;
    for (found.items, 0..) |level, i| try text.print(arena, "{s}{d}", .{ if (i == 0) "" else ", ", level });
    return text.items;
}

test libcFile {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const text = try libcFile(arena, "root", "aarch64-linux-android", "29");
    // Zig refuses a file without one of its keys.
    inline for (@typeInfo(std.zig.LibCInstallation).@"struct".field_names) |name| {
        errdefer std.debug.print("{s}: not in the file\n", .{name});
        try std.testing.expect(std.mem.find(u8, text, name ++ "=") != null);
    }
    const crt = try std.Io.Dir.path.join(arena, &.{ "crt_dir=root", "usr", "lib", "aarch64-linux-android", "29" });
    try std.testing.expect(std.mem.find(u8, text, crt) != null);
}
