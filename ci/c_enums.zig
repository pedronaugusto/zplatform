//! The C enum check: the raw layer names a C enum's integer `CEnum`
//! (src/c/enum.zig), never `c_uint`, which is wrong on the msvc ABI and which
//! the ABI check refuses only there, on a Windows host.
//!
//! Run from the repository root:
//!
//!     zig run ci/c_enums.zig
//!
//! SDL's own unsigned types are of a fixed width, `Uint32` and the like, so a
//! type of the raw layer that is `c_uint` is an enum. It reads the lines of
//! `src/c/*.zig`, as zig fmt writes them.
const std = @import("std");
const Io = std.Io;

/// The name `line` declares as `c_uint`, if it declares one.
fn plainEnum(line: []const u8) ?[]const u8 {
    const rest = std.mem.cutPrefix(u8, line, "pub const ") orelse return null;
    return std.mem.cutSuffix(u8, rest, " = c_uint;");
}

/// Writes each such type in `text` to `out`, and returns how many.
fn check(path: []const u8, text: []const u8, out: *Io.Writer) !usize {
    var problems: usize = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    var number: usize = 1;
    while (lines.next()) |line| : (number += 1) {
        const name = plainEnum(std.mem.trimEnd(u8, line, "\r")) orelse continue;
        try out.print("src/c/{s}:{d}: {s} is a C enum: its integer is CEnum, or c_int where a value is negative\n", .{ path, number, name });
        problems += 1;
    }
    return problems;
}

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    var err_buffer: [4096]u8 = undefined;
    var stderr = Io.File.stderr().writerStreaming(io, &err_buffer);
    var dir = try Io.Dir.cwd().openDir(io, "src/c", .{ .iterate = true });
    defer dir.close(io);
    var files: usize = 0;
    var problems: usize = 0;
    var entries = dir.iterate();
    while (try entries.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".zig")) continue;
        const text = try dir.readFileAlloc(io, entry.name, a, .limited(16 << 20));
        files += 1;
        problems += try check(entry.name, text, &stderr.interface);
    }
    try stderr.interface.flush();
    if (problems != 0 or files == 0) std.process.exit(1);
    var out_buffer: [256]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(io, &out_buffer);
    try stdout.interface.print("c-enums: {d} files name no C enum c_uint\n", .{files});
    try stdout.interface.flush();
}

test "a type that is c_uint is refused by name and line; a field, a constant and an alias are not" {
    var output: Io.Writer.Allocating = .init(std.testing.allocator);
    defer output.deinit();
    const problems = try check("x.zig",
        \\pub const SDL_A = CEnum;
        \\pub const SDL_B = c_uint;
        \\pub const SDL_C: c_uint = 1;
        \\pub const SDL_D = extern struct {
        \\    count: c_uint,
        \\};
        \\pub const SDL_E = c_int;
        \\
    , &output.writer);
    try std.testing.expectEqual(@as(usize, 1), problems);
    try std.testing.expect(std.mem.startsWith(u8, output.written(), "src/c/x.zig:2: SDL_B is a C enum"));
}
