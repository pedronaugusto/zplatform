//! The memory seam. Tests that need it installed fail when SDL does not
//! count its allocations, since `set` refuses there (see memory.zig) and
//! every host the tests run on builds SDL to count them.

const std = @import("std");
const c = @import("c.zig");
const memory = @import("memory.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

test "set refuses an allocator known not to be thread-safe, before asking SDL anything" {
    try headless.setUp();
    var buffer: [64]u8 = undefined;
    var fixed: std.heap.FixedBufferAllocator = .init(&buffer);
    try expectError(error.NotThreadSafe, memory.set(fixed.allocator()));
}

test "set refuses once SDL has allocated, or when SDL cannot say" {
    try headless.setUp();
    if (!c.hints.SDL_SetHint("ZPLATFORM_TEST_ALLOCATES", "1")) return error.SdlFailed;
    const expected: memory.SetError = if (c.stdinc.SDL_GetNumAllocations() < 0)
        error.CountingDisabled
    else
        error.AlreadyAllocated;
    try expectError(expected, memory.set(std.heap.page_allocator));
}

test "SDL's malloc and free pass through the seam, counted, at malloc's alignment" {
    try headless.requireSeam();
    const before = memory.counts();
    const block = c.stdinc.SDL_malloc(100) orelse return error.SdlFailed;
    try expectEqual(@as(usize, 0), @intFromPtr(block) % 16);
    const bytes: [*]u8 = @ptrCast(block); // safe: a 100-byte block, read as bytes
    @memset(bytes[0..100], 0xAB);
    try expectEqual(before.allocations + 1, memory.counts().allocations);
    try expectEqual(before.live + 1, memory.counts().live);
    c.stdinc.SDL_free(block);
    try expectEqual(before.frees + 1, memory.counts().frees);
    try expectEqual(before.live, memory.counts().live);
}

test "SDL's calloc zeroes, and its realloc keeps the contents growing and shrinking" {
    try headless.requireSeam();
    const zeroed: [*]u8 = @ptrCast(c.stdinc.SDL_calloc(8, 8) orelse return error.SdlFailed); // safe: 64 bytes, read as bytes
    for (zeroed[0..64]) |byte| try expectEqual(@as(u8, 0), byte);
    for (zeroed[0..64], 0..) |*byte, i| byte.* = @truncate(i); // safe: i < 64

    const grown: [*]u8 = @ptrCast(c.stdinc.SDL_realloc(zeroed, 4096) orelse return error.SdlFailed); // safe: 4096 bytes, read as bytes
    for (grown[0..64], 0..) |byte, i| try expectEqual(@as(u8, @truncate(i)), byte); // safe: i < 64
    @memset(grown[64..4096], 0xCD);

    const shrunk: [*]u8 = @ptrCast(c.stdinc.SDL_realloc(grown, 16) orelse return error.SdlFailed); // safe: 16 bytes, read as bytes
    for (shrunk[0..16], 0..) |byte, i| try expectEqual(@as(u8, @truncate(i)), byte); // safe: i < 16
    c.stdinc.SDL_free(shrunk);
}

test "SDL's realloc of null allocates, and its free of null does nothing" {
    try headless.requireSeam();
    const before = memory.counts();
    const block = c.stdinc.SDL_realloc(null, 32) orelse return error.SdlFailed;
    try expectEqual(before.live + 1, memory.counts().live);
    c.stdinc.SDL_free(block);
    c.stdinc.SDL_free(null);
    try expectEqual(before.live, memory.counts().live);
    try expectEqual(before.frees + 1, memory.counts().frees);
}

test "the seam sees every live SDL allocation that SDL counts" {
    try headless.requireSeam();
    // SDL counted nothing before the seam went in, so from then on its count
    // of live blocks and the seam's are the same blocks.
    // safe: SDL's count is not negative while the seam is installed, which needed it to be 0 or more.
    try expectEqual(@as(usize, @intCast(c.stdinc.SDL_GetNumAllocations())), memory.counts().live);
    try expect(memory.counts().live > 0);
}

test "reset refuses while SDL holds blocks from the seam" {
    try headless.requireSeam();
    try expect(memory.counts().live > 0);
    try expectError(error.StillAllocated, memory.reset());
    try expect(memory.installed());
}
