//! third_party/ against its own list, with no network: each file has the hash
//! recorded for it, and there is no other. That the files are upstream's is for
//! tools/linux-headers to say. The tests run in the repository's root.
const std = @import("std");
const config = @import("config.zig");
const third_party = @import("third_party.zig");

/// The files of the folder that are this package's own.
const own = [_][]const u8{ "files.zon", "README.md" };

test "each file listed is there, with the hash recorded for it" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var wrong: usize = 0;
    for (try third_party.parse(arena, try list(arena))) |project| for (project.pins) |pin| for (pin.files) |file| {
        const path = try arena.print("third_party/{s}/{s}", .{ project.dir, file.path });
        const bytes = std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, arena, .limited(16 << 20)) catch |err| {
            std.debug.print("{s}: {t}\n", .{ path, err });
            wrong += 1;
            continue;
        };
        const found = third_party.digest(bytes);
        if (std.mem.eql(u8, &found, file.sha256)) continue;
        std.debug.print("{s}: its SHA-256 is {s}, and files.zon has {s}\n", .{ path, &found, file.sha256 });
        wrong += 1;
    };
    try std.testing.expectEqual(0, wrong);
}

test "no file is there that the list does not name" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var listed: std.array_hash_map.String(void) = .empty;
    for (own) |name| try listed.put(arena, name, {});
    for (try third_party.parse(arena, try list(arena))) |project| for (project.pins) |pin| for (pin.files) |file| {
        const path = try arena.print("{s}/{s}", .{ project.dir, file.path });
        errdefer std.debug.print("{s} is listed twice\n", .{path});
        try std.testing.expect(!(try listed.getOrPut(arena, path)).found_existing);
    };

    var dir = try std.Io.Dir.cwd().openDir(std.testing.io, "third_party", .{ .iterate = true });
    defer dir.close(std.testing.io);
    var walker = try dir.walk(arena);
    defer walker.deinit();
    var unlisted: usize = 0;
    while (try walker.next(std.testing.io)) |entry| {
        if (entry.kind == .directory) continue;
        const path = try arena.dupe(u8, entry.path);
        std.mem.replaceScalar(u8, path, '\\', '/');
        if (listed.contains(path)) continue;
        std.debug.print("third_party/{s} is not in files.zon\n", .{path});
        unlisted += 1;
    }
    try std.testing.expectEqual(0, unlisted);
}

test "files.zon is as the update writes it" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const source = try list(arena);
    var written: std.Io.Writer.Allocating = .init(arena);
    try third_party.render(try third_party.parse(arena, source), &written.writer);
    try std.testing.expectEqualStrings(source, written.written());
}

test "README.md has a row for each project, with its version and count of files" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const readme = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, "third_party/README.md", arena, .limited(1 << 20));
    const manifest = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, config.manifest_path, arena, .limited(1 << 20));
    const projects = try third_party.parse(arena, try list(arena));
    var rows: usize = 0;
    var lines = std.mem.splitScalar(u8, readme, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "| [")) rows += 1;
    }
    try std.testing.expectEqual(projects.len, rows);

    for (projects) |project| {
        errdefer std.debug.print("third_party/README.md: the row of {s} is missing or wrong\n", .{project.dir});
        _, const rest = std.mem.cut(u8, readme, try arena.print("\n| [{s}](", .{project.dir})) orelse return error.NoRow;
        var cells = std.mem.splitSequence(u8, rest, " | ");
        _ = cells.next();
        const version = cells.next() orelse return error.NoVersion;
        const count = try std.fmt.parseInt(usize, cells.next() orelse return error.NoCount, 10);
        var files: usize = 0;
        for (project.pins) |pin| {
            files += pin.files.len;
            try std.testing.expect(config.pinnedAt(manifest, pin.name, version));
        }
        try std.testing.expectEqual(files, count);
    }
}

/// The text of third_party/files.zon.
fn list(arena: std.mem.Allocator) ![:0]const u8 {
    return std.Io.Dir.cwd().readFileAllocOptions(std.testing.io, "third_party/files.zon", arena, .limited(1 << 20), .of(u8), 0);
}
