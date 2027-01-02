//! Refuses a library or a program for Android that a device with memory pages of
//! 16 KB cannot load, as a linker that does not know the option says nothing:
//!
//!     android-pages FILE
const std = @import("std");

/// The largest memory page of an Android device (build/android.zig).
const page = 16384;
const header_len = 64;
const segment_len = 56;
const load = 1;

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 2) std.process.fatal("usage: android-pages FILE", .{});
    const bytes = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], arena, .unlimited);
    if (try short(bytes)) |alignment| std.process.fatal(
        "{s} has a segment aligned to {d} bytes, and a device with pages of {d} bytes does not load it",
        .{ std.Io.Dir.path.basename(args[1]), alignment, page },
    );
}

/// What the first segment is aligned to that no whole page of 16 KB holds, or
/// null where each can be mapped.
fn short(bytes: []const u8) error{ NotElf64, Cut, NothingToLoad }!?u64 {
    if (bytes.len < header_len or !std.mem.startsWith(u8, bytes, "\x7fELF\x02\x01")) return error.NotElf64;
    const at = int(u64, bytes, 32);
    const count = int(u16, bytes, 56);
    if (int(u16, bytes, 54) != segment_len) return error.NotElf64;
    if (at > bytes.len or (bytes.len - at) / segment_len < count) return error.Cut;
    var loads: usize = 0;
    for (0..count) |index| {
        const segment = bytes[@intCast(at)..][index * segment_len ..][0..segment_len]; // safe: at most the file's length
        if (int(u32, segment, 0) != load) continue;
        loads += 1;
        const offset = int(u64, segment, 8);
        if (offset > bytes.len or int(u64, segment, 32) > bytes.len - offset) return error.Cut;
        const alignment = int(u64, segment, 48);
        if (alignment < page or !std.math.isPowerOfTwo(alignment)) return alignment;
        if (offset % page != int(u64, segment, 16) % page) return alignment;
    }
    return if (loads == 0) error.NothingToLoad else null;
}

fn int(comptime T: type, bytes: []const u8, at: usize) T {
    return std.mem.readInt(T, bytes[at..][0..@sizeOf(T)], .little);
}

const Example = struct {
    bytes: [header_len + 2 * segment_len]u8,

    /// Two segments to load, the second as given.
    fn init(offset: u64, address: u64, alignment: u64) Example {
        var e: Example = .{ .bytes = @splat(0) };
        @memcpy(e.bytes[0..6], "\x7fELF\x02\x01");
        e.put(u64, 32, header_len);
        e.put(u16, 54, segment_len);
        e.put(u16, 56, 2);
        e.put(u32, header_len, load);
        e.put(u64, header_len + 48, page);
        e.put(u32, second, load);
        e.put(u64, second + 8, offset);
        e.put(u64, second + 16, address);
        e.put(u64, second + 48, alignment);
        return e;
    }

    fn put(e: *Example, comptime T: type, at: usize, value: T) void {
        std.mem.writeInt(T, e.bytes[at..][0..@sizeOf(T)], value, .little);
    }

    const second = header_len + segment_len;
};

test "segments of whole pages pass, and one for pages of 4 KB is found" {
    try std.testing.expectEqual(null, try short(&Example.init(100, page + 100, page).bytes));
    try std.testing.expectEqual(null, try short(&Example.init(0, 4 * page, 4 * page).bytes));
    for ([_]u64{ 0, 1, 4096, page + 4096, 3 * page }) |alignment|
        try std.testing.expectEqual(alignment, (try short(&Example.init(0, page, alignment).bytes)).?);
}

test "a segment whose place in the file is not its place in a page is found" {
    try std.testing.expectEqual(page, (try short(&Example.init(100, page, page).bytes)).?);
}

test "what is no 64-bit ELF file is refused, and one that is cut or has nothing to load" {
    var e: Example = .init(0, page, page);
    try std.testing.expectError(error.NotElf64, short("#!/bin/sh"));
    for (0..header_len) |len| try std.testing.expectError(error.NotElf64, short(e.bytes[0..len]));
    for (header_len..e.bytes.len) |len| try std.testing.expectError(error.Cut, short(e.bytes[0..len]));
    e.put(u64, Example.second + 32, e.bytes.len + 1);
    try std.testing.expectError(error.Cut, short(&e.bytes));
    e.put(u32, header_len, 0);
    e.put(u32, Example.second, 0);
    try std.testing.expectError(error.NothingToLoad, short(&e.bytes));
    e.put(u16, 56, 0);
    try std.testing.expectError(error.NothingToLoad, short(&e.bytes));
}
