//! build/linux/config.zig against the pinned SDL's template and CMake files, its
//! packages against build.zig.zon and the pinned upstreams, and
//! docs/linux-config.md against both. What a target has is for the compiler to
//! say (build/linux/probes.zig).
const std = @import("std");
const config = @import("config.zig");
const page = @import("page.zig");
const probes = @import("probes.zig");
const scan = @import("scan.zig");

test {
    _ = scan;
}

test "every key of the template has one row, and no other key has one" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var sdl = try open("ZPLATFORM_SDL", arena);
    defer sdl.close(std.testing.io);
    const keys = try scan.keys(arena, try page.template(arena, std.testing.io, sdl));
    var rows: std.array_hash_map.String(void) = .empty;
    for (config.groups) |g| for (g.keys) |key| {
        errdefer std.debug.print("{s}: two rows, or not in SDL_build_config.h.cmake\n", .{key});
        try std.testing.expect(!(try rows.getOrPut(arena, key)).found_existing);
        try std.testing.expect(for (keys) |k| {
            if (std.mem.eql(u8, k, key)) break true;
        } else false);
    };
    for (keys) |key| {
        errdefer std.debug.print("{s}: no row in build/linux/config.zig\n", .{key});
        try std.testing.expect(rows.contains(key));
    }
}

test "the keys said never to be set are those no command sets" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var sdl = try open("ZPLATFORM_SDL", arena);
    defer sdl.close(std.testing.io);
    const commands = try scan.read(arena, std.testing.io, sdl);
    for (config.groups) |g| for (g.keys) |key| {
        const sites = try scan.sites(arena, commands, key);
        errdefer std.debug.print("{s}: {d} commands set it, and its row says {t}\n", .{ key, sites.len, g.how });
        try std.testing.expectEqual(g.how == .never, sites.len == 0);
        if (g.how == .probe) for (g.how.probe) |name| {
            errdefer std.debug.print("{s}: no command makes the check {s}\n", .{ key, name });
            try std.testing.expect((try scan.sites(arena, commands, name)).len != 0);
        };
    };
}

test "each check said to find something is a probe, or is named as left out" {
    for (config.groups) |g| for (g.keys) |key| {
        if (g.how != .probe or g.value == .off) continue;
        const left_out = for (probes.not_compiled) |k| {
            if (std.mem.eql(u8, k, key)) break true;
        } else false;
        errdefer std.debug.print("{s}: in build/linux/probes.c or probes.zig, or in `not_compiled`, not both\n", .{key});
        try std.testing.expect(probes.covers(key) != left_out);
    };
}

test "each package is pinned at its version" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const manifest = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, "build.zig.zon", arena_state.allocator(), .limited(1 << 20));
    for (config.packages) |p| for (p.pins) |pin| {
        errdefer std.debug.print("{s}: build.zig.zon does not pin {s} at {s}\n", .{ p.name, pin, p.version });
        try std.testing.expect(config.pinnedAt(manifest, pin, p.version));
    };
}

test "a version is not found inside a longer one" {
    const manifest =
        \\.alsa = .{
        \\    .url = "https://host/v1.2.16.1.tar.gz",
        \\},
        \\.pipewire = .{
        \\    .url = "https://host/1.6.12/pipewire-1.6.12.tar.gz",
        \\},
    ;
    try std.testing.expect(config.pinnedAt(manifest, "alsa", "1.2.16.1"));
    try std.testing.expect(!config.pinnedAt(manifest, "alsa", "1.2.16"));
    try std.testing.expect(!config.pinnedAt(manifest, "alsa", "1.6.12"));
    try std.testing.expect(config.pinnedAt(manifest, "pipewire", "1.6.12"));
    try std.testing.expect(!config.pinnedAt(manifest, "pipewire", "6.12"));
    try std.testing.expect(!config.pinnedAt(manifest, "pipewire", "1.6.1"));
}

// Where the pin holds only the headers' directory, the line was read at the
// same tag and nothing reads it here (docs/linux-config.md marks those).
test "each soname's source is as quoted" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var dir = try open("ZPLATFORM_LINUX_INPUTS", arena);
    defer dir.close(std.testing.io);
    for (config.packages) |p| for (p.libraries) |l| for (l.source) |q| {
        const path = try arena.print("sources/{s}/{s}", .{ p.pins[0], q.file });
        const text = dir.readFileAlloc(std.testing.io, path, arena, .limited(16 << 20)) catch |err| {
            if (err == error.FileNotFound and !q.pinned) continue;
            std.debug.print("{s}: {s}: {t}\n", .{ p.name, q.file, err });
            return err;
        };
        errdefer std.debug.print("{s}: line {d} of {s} is not `{s}`\n", .{ p.name, q.line, q.file, q.text });
        // The pin holds it after all.
        try std.testing.expect(q.pinned);
        var lines = std.mem.splitScalar(u8, text, '\n');
        for (1..q.line) |_| _ = lines.next();
        try std.testing.expect(std.mem.find(u8, lines.next() orelse "", q.text) != null);
    };
}

test "docs/linux-config.md is up to date" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var sdl = try open("ZPLATFORM_SDL", arena);
    defer sdl.close(std.testing.io);
    const written = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, "docs/linux-config.md", arena, .limited(1 << 22));
    var is = std.mem.splitScalar(u8, written, '\n');
    var should = std.mem.splitScalar(u8, try page.render(arena, std.testing.io, sdl), '\n');
    while (should.next()) |expected| {
        const found = is.next() orelse "";
        if (std.mem.eql(u8, expected, found)) continue;
        std.debug.print("the page has\n  {s}\nand should have\n  {s}\nCheck build/linux/config.zig, then run `bay dev linux-config`.\n", .{ found, expected });
        return error.Stale;
    }
    try std.testing.expectEqual(null, is.next());
}

fn open(name: []const u8, arena: std.mem.Allocator) !std.Io.Dir {
    const path = std.testing.environ.getAlloc(arena, name) catch |err| {
        std.debug.print("{s} is not set: run these tests through the development build (bay test)\n", .{name});
        return err;
    };
    return std.Io.Dir.cwd().openDir(std.testing.io, path, .{});
}
