//! Gives a program for an iOS device segments of whole memory pages. iOS
//! starts no other: it refuses the file as a bad executable before any of its
//! code runs, and leaves no crash report. Zig 0.17.1's linker writes the exact
//! size of what is in a segment, which the simulator takes.
//!
//!     pages <program> <output>
//!     pages --check <program>
//!     pages --needed <program>
//!
//! The first writes the program with each size rounded up, in memory and in the
//! file. The linker starts each segment on a page, so what that adds is padding,
//! and a byte there that is not zero, or a segment that would reach into the
//! next, is refused. A signature covers the sizes, so a signed program is
//! refused too: sign what this writes. The second changes nothing and fails on a
//! segment that does not end on a page. The third is for a program as the linker
//! left it, and fails once there is nothing to round: then this step can go.
const builtin = @import("builtin");
const std = @import("std");
const Io = std.Io;
const macho = std.macho;

/// The memory page of every iOS device.
const page = 16384;

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 3) std.process.fatal("usage: pages <program> <output> | pages --check <program> | pages --needed <program>", .{});
    const check = std.mem.eql(u8, args[1], "--check");
    const needed = std.mem.eql(u8, args[1], "--needed");
    const path = if (check or needed) args[2] else args[1];
    const cwd = Io.Dir.cwd();
    const program = try cwd.readFileAlloc(init.io, path, a, .limited(1 << 32));
    if (check or needed) {
        const found = short(program) catch |err| std.process.fatal("{s}: {t}", .{ path, err });
        if (needed and found == null) std.process.fatal("{s}: Zig {s} links every segment to the end of a page: this step has nothing to do and can go", .{ path, builtin.zig_version_string });
        if (check) if (found) |name| std.process.fatal("{s}: the segment {s} does not end on a {d}-byte page, and no iOS device starts the program", .{ path, name, page });
        return;
    }
    round(program) catch |err| std.process.fatal("{s}: {t}", .{ path, err });
    try cwd.writeFile(init.io, .{ .sub_path = args[2], .data = program, .flags = .{ .permissions = .executable_file } });
}

const Error = error{
    /// It is no 64-bit Mach-O file, or its load commands do not fit in it.
    NotMachO,
    /// It is signed already.
    Signed,
    /// A byte after a segment's end, up to the page's, is not zero.
    PaddingInUse,
    /// The page a segment ends in holds the start of another.
    SegmentsOverlap,
};

/// The load commands of a Mach-O file that describe segments.
const Segments = struct {
    program: []u8,
    at: usize = @sizeOf(macho.mach_header_64),
    left: u32,

    fn of(program: []u8) Error!Segments {
        if (program.len < @sizeOf(macho.mach_header_64) or read(u32, program, 0) != macho.MH_MAGIC_64) return error.NotMachO;
        return .{ .program = program, .left = read(u32, program, @offsetOf(macho.mach_header_64, "ncmds")) };
    }

    /// The next segment to round, or null after the last. `__LINKEDIT` is none:
    /// it ends the file, and the linker rounds its size in memory.
    fn next(s: *Segments) Error!?Segment {
        while (s.left > 0) {
            const at = s.at;
            if (s.program.len - at < @sizeOf(macho.load_command)) return error.NotMachO;
            const size = read(u32, s.program, at + @offsetOf(macho.load_command, "cmdsize"));
            if (size < @sizeOf(macho.load_command) or size > s.program.len - at) return error.NotMachO;
            s.at += size;
            s.left -= 1;
            switch (@as(macho.LC, @fromBackingInt(read(u32, s.program, at)))) {
                .CODE_SIGNATURE => return error.Signed,
                .SEGMENT_64 => {
                    if (size < @sizeOf(macho.segment_command_64)) return error.NotMachO;
                    const segment: Segment = .{ .program = s.program, .at = at };
                    if (!std.mem.eql(u8, segment.name(), "__LINKEDIT")) return segment;
                },
                else => {},
            }
        }
        return null;
    }
};

const Segment = struct {
    program: []u8,
    at: usize,

    const Field = enum { vmaddr, vmsize, fileoff, filesize };

    fn name(s: Segment) []const u8 {
        const field = s.program[s.at + @offsetOf(macho.segment_command_64, "segname") ..][0..16];
        return std.mem.sliceTo(field, 0);
    }

    fn get(s: Segment, comptime field: Field) u64 {
        return read(u64, s.program, s.at + @offsetOf(macho.segment_command_64, @tagName(field)));
    }

    fn set(s: Segment, comptime field: Field, value: u64) void {
        std.mem.writeInt(u64, s.program[s.at + @offsetOf(macho.segment_command_64, @tagName(field)) ..][0..8], value, .little);
    }
};

fn read(comptime T: type, bytes: []const u8, at: usize) T {
    return std.mem.readInt(T, bytes[at..][0..@sizeOf(T)], .little);
}

/// Up to the next page's start.
fn up(size: u64) Error!u64 {
    return std.mem.alignForward(u64, std.math.cast(u48, size) orelse return error.NotMachO, page);
}

/// The first segment that does not end on a page.
fn short(program: []u8) Error!?[]const u8 {
    var segments: Segments = try .of(program);
    while (try segments.next()) |s| {
        if (s.get(.vmsize) % page != 0 or s.get(.filesize) % page != 0) return s.name();
    }
    return null;
}

/// Rounds each segment's two sizes up, in place. On an error some may be
/// rounded already, so the bytes are then no program to keep.
fn round(program: []u8) Error!void {
    var segments: Segments = try .of(program);
    while (try segments.next()) |s| {
        const vmsize = try up(s.get(.vmsize));
        const filesize = try up(s.get(.filesize));
        const start = try up(s.get(.fileoff));
        if (start != s.get(.fileoff)) return error.SegmentsOverlap;
        if (start + filesize > program.len) return error.NotMachO;
        for (program[@intCast(start + s.get(.filesize))..@intCast(start + filesize)]) |byte| if (byte != 0) return error.PaddingInUse;
        var others: Segments = try .of(program);
        while (try others.next()) |other| {
            if (other.at == s.at) continue;
            if (meets(s.get(.vmaddr), vmsize, other.get(.vmaddr)) or meets(start, filesize, other.get(.fileoff))) return error.SegmentsOverlap;
        }
        s.set(.vmsize, vmsize);
        s.set(.filesize, filesize);
    }
}

/// Whether `other` begins after `start` and before the end of `size` bytes from it.
fn meets(start: u64, size: u64, other: u64) bool {
    return other > start and other - start < size;
}

/// A program of two segments and `__LINKEDIT`, three pages long.
const Example = struct {
    bytes: [3 * page]u8 = @splat(0),

    fn init(text: u64, data: u64) Example {
        var e: Example = .{};
        e.put(u32, 0, macho.MH_MAGIC_64);
        e.put(u32, @offsetOf(macho.mach_header_64, "ncmds"), 3);
        for ([_][]const u8{ "__TEXT", "__DATA", "__LINKEDIT" }, [_]u64{ text, data, 40 }, 0..) |name, length, i| {
            const at = @sizeOf(macho.mach_header_64) + i * @sizeOf(macho.segment_command_64);
            e.put(u32, at, @backingInt(macho.LC.SEGMENT_64));
            e.put(u32, at + 4, @sizeOf(macho.segment_command_64));
            @memcpy(e.bytes[at + 8 ..][0..name.len], name);
            const segment: Segment = .{ .program = &e.bytes, .at = at };
            segment.set(.vmaddr, (1 << 32) + i * page);
            segment.set(.vmsize, length);
            segment.set(.fileoff, i * page);
            segment.set(.filesize, length);
        }
        return e;
    }

    fn put(e: *Example, comptime T: type, at: usize, value: T) void {
        std.mem.writeInt(T, e.bytes[at..][0..@sizeOf(T)], value, .little);
    }

    fn size(e: *Example, i: usize, comptime field: Segment.Field) u64 {
        const s: Segment = .{ .program = &e.bytes, .at = @sizeOf(macho.mach_header_64) + i * @sizeOf(macho.segment_command_64) };
        return s.get(field);
    }
};

test "both sizes of a segment end on a page afterwards, and __LINKEDIT's stay" {
    var e: Example = .init(5000, page);
    try std.testing.expectEqualStrings("__TEXT", (try short(&e.bytes)).?);
    try round(&e.bytes);
    try std.testing.expectEqual(null, try short(&e.bytes));
    try std.testing.expectEqual(page, e.size(0, .vmsize));
    try std.testing.expectEqual(page, e.size(0, .filesize));
    try std.testing.expectEqual(page, e.size(1, .vmsize));
    try std.testing.expectEqual(40, e.size(2, .filesize));
}

test "a size in memory alone that is short is found" {
    var e: Example = .init(page, page);
    try std.testing.expectEqual(null, try short(&e.bytes));
    const s: Segment = .{ .program = &e.bytes, .at = @sizeOf(macho.mach_header_64) };
    s.set(.vmsize, page - 8);
    try std.testing.expectEqualStrings("__TEXT", (try short(&e.bytes)).?);
}

test "bytes in use after a segment are refused" {
    var e: Example = .init(5000, 100);
    e.bytes[page + 200] = 1;
    try std.testing.expectError(error.PaddingInUse, round(&e.bytes));
}

test "a segment that would reach into the next is refused" {
    var e: Example = .init(5000, 100);
    const data: Segment = .{ .program = &e.bytes, .at = @sizeOf(macho.mach_header_64) + @sizeOf(macho.segment_command_64) };
    data.set(.vmaddr, (1 << 32) + 8192);
    try std.testing.expectError(error.SegmentsOverlap, round(&e.bytes));
}

test "a signed program is refused, and so is what is no program" {
    var e: Example = .init(5000, 100);
    e.put(u32, @sizeOf(macho.mach_header_64) + 2 * @sizeOf(macho.segment_command_64), @backingInt(macho.LC.CODE_SIGNATURE));
    try std.testing.expectError(error.Signed, round(&e.bytes));
    var text = "#!/bin/sh\necho this is no Mach-O file at all".*;
    try std.testing.expectError(error.NotMachO, round(&text));
    try std.testing.expectError(error.NotMachO, short(text[0..3]));
    var cut: Example = .init(page, page);
    cut.put(u32, @offsetOf(macho.mach_header_64, "ncmds"), 4000);
    try std.testing.expectError(error.NotMachO, short(&cut.bytes));
}
