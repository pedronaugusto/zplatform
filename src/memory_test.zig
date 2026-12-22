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

test "set refuses SDL's own allocator, before asking SDL anything" {
    try headless.setUp();
    try expectError(error.UsesSdl, memory.set(memory.allocator));
}

/// Functions other code might put in front of SDL's: each calls the one it
/// replaced.
const Other = struct {
    var malloc_func: c.stdinc.SDL_malloc_func = null;
    var calloc_func: c.stdinc.SDL_calloc_func = null;
    var realloc_func: c.stdinc.SDL_realloc_func = null;
    var free_func: c.stdinc.SDL_free_func = null;

    fn malloc(size: usize) callconv(.c) ?*anyopaque {
        return (malloc_func orelse return null)(size);
    }

    fn calloc(count: usize, size: usize) callconv(.c) ?*anyopaque {
        return (calloc_func orelse return null)(count, size);
    }

    fn realloc(block: ?*anyopaque, size: usize) callconv(.c) ?*anyopaque {
        return (realloc_func orelse return null)(block, size);
    }

    fn free(block: ?*anyopaque) callconv(.c) void {
        (free_func orelse return)(block);
    }
};

test "installed and reset notice any one function put in the seam's place" {
    try headless.requireSeam();
    c.stdinc.SDL_GetMemoryFunctions(&Other.malloc_func, &Other.calloc_func, &Other.realloc_func, &Other.free_func);
    for (0..4) |replaced| {
        const set = c.stdinc.SDL_SetMemoryFunctions(
            if (replaced == 0) Other.malloc else Other.malloc_func,
            if (replaced == 1) Other.calloc else Other.calloc_func,
            if (replaced == 2) Other.realloc else Other.realloc_func,
            if (replaced == 3) Other.free else Other.free_func,
        );
        const installed = memory.installed();
        const refused = memory.reset();
        try expect(c.stdinc.SDL_SetMemoryFunctions(Other.malloc_func, Other.calloc_func, Other.realloc_func, Other.free_func));
        try expect(set);
        try expect(!installed);
        try expectError(error.NotInstalled, refused);
        try expect(memory.installed());
    }
}

test "getNumAllocations counts what SDL's allocator holds" {
    try headless.requireSeam();
    const before = memory.getNumAllocations() orelse return error.AllocationCountingDisabled;
    const block = try memory.allocator.alloc(u8, 10);
    try expectEqual(@as(?usize, before + 1), memory.getNumAllocations());
    memory.allocator.free(block);
    try expectEqual(@as(?usize, before), memory.getNumAllocations());
}

test "SDL's allocator serves every alignment, and frees each block its own way" {
    try headless.requireSeam();
    const before = headless.counts().live;
    inline for (.{ 1, 2, 4, 8, 16, 32, 64, 4096 }) |bytes| {
        const block = try memory.allocator.alignedAlloc(u8, .fromByteUnits(bytes), 100);
        try expectEqual(@as(usize, 0), @intFromPtr(block.ptr) % bytes);
        @memset(block, 0xAB);
        try expectEqual(before + 1, headless.counts().live);
        // In a safe build the seam stops the program on a block freed the
        // wrong way.
        memory.allocator.free(block);
        try expectEqual(before, headless.counts().live);
    }
}

test "SDL's allocator keeps the contents growing and shrinking, aligned or not" {
    try headless.requireSeam();
    const before = headless.counts().live;
    inline for (.{ 1, 64 }) |bytes| {
        var block = try memory.allocator.alignedAlloc(u8, .fromByteUnits(bytes), 40);
        defer memory.allocator.free(block);
        for (block, 0..) |*byte, i| byte.* = @truncate(i); // safe: i < 40
        block = try memory.allocator.realloc(block, 5000);
        try expectEqual(@as(usize, 5000), block.len);
        try expectEqual(@as(usize, 0), @intFromPtr(block.ptr) % bytes);
        for (block[0..40], 0..) |byte, i| try expectEqual(@as(u8, @truncate(i)), byte); // safe: i < 40
        @memset(block[40..], 0xCD);
        block = try memory.allocator.realloc(block, 7);
        try expectEqual(@as(usize, 7), block.len);
        for (block, 0..) |byte, i| try expectEqual(@as(u8, @truncate(i)), byte); // safe: i < 7
        try expectEqual(before + 1, headless.counts().live);
    }
    try expectEqual(before, headless.counts().live);
}

test "SDL's allocator refuses a size no memory has, as error.OutOfMemory" {
    try headless.setUp();
    const most = std.math.maxInt(usize);
    try expect(memory.allocator.rawAlloc(most, .@"1", @returnAddress()) == null);
    try expect(memory.allocator.rawAlloc(most, .@"64", @returnAddress()) == null);
}

test "SDL's allocator passes std's tests of an allocator" {
    try headless.setUp();
    try std.heap.testAllocator(memory.allocator);
    try std.heap.testAllocatorAligned(memory.allocator);
    try std.heap.testAllocatorLargeAlignment(memory.allocator);
    try std.heap.testAllocatorAlignedShrink(memory.allocator);
}

test "calloc gives zeroed items, and refuses a size that overflows" {
    try headless.requireSeam();
    const Item = extern struct { id: u32, next: ?*anyopaque, size: [2]f32 };
    const before = headless.counts().live;
    const items = try memory.calloc(Item, 5);
    try expectEqual(@as(usize, 5), items.items.len);
    for (items.items) |item| try expectEqual(Item{ .id = 0, .next = null, .size = .{ 0, 0 } }, item);
    items.items[4].id = 7;
    try expectEqual(before + 1, headless.counts().live);
    items.deinit();
    try expectEqual(before, headless.counts().live);

    // Zero bytes are a value of an array that ends in a zero.
    const names = try memory.calloc([3:0]u8, 2);
    try expectEqual(@as(usize, 0), std.mem.span(@as([*:0]const u8, &names.items[1])).len);
    names.deinit();

    // No items is still a block, which SDL may be given to free.
    const none = try memory.calloc(u64, 0);
    try expectEqual(@as(usize, 0), none.items.len);
    try expectEqual(before + 1, headless.counts().live);
    none.deinit();
    try expectEqual(before, headless.counts().live);
    try expectError(error.SdlFailed, memory.calloc(u64, std.math.maxInt(usize)));
}
