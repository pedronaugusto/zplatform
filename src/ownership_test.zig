const std = @import("std");
const c = @import("c.zig");
const ownership = @import("ownership.zig");
const headless = @import("testing/headless.zig");

const expectEqual = std.testing.expectEqual;
const expectEqualSlices = std.testing.expectEqualSlices;
const expectEqualStrings = std.testing.expectEqualStrings;

/// An ID type as the subsystems will declare one: SDL's integer, typed.
const JoystickId = enum(c.joystick.SDL_JoystickID) { _ };

/// `values` and a terminating 0 in memory from SDL's allocator, as
/// `SDL_GetJoysticks` returns them.
fn sdlIds(values: []const c.joystick.SDL_JoystickID) ![*:0]c.joystick.SDL_JoystickID {
    const bytes = (values.len + 1) * @sizeOf(c.joystick.SDL_JoystickID);
    // safe: SDL_malloc's blocks are aligned for any type, and this one holds values.len + 1 IDs.
    const raw: [*]c.joystick.SDL_JoystickID = @ptrCast(@alignCast(c.stdinc.SDL_malloc(bytes) orelse return error.OutOfMemory));
    @memcpy(raw[0..values.len], values);
    raw[values.len] = 0;
    return raw[0..values.len :0].ptr;
}

test "an owned ID array reads as typed IDs and goes back to SDL's allocator" {
    try headless.requireSeam();
    const array = try sdlIds(&.{ 4, 9, 2 });
    const before = headless.counts();

    const ids = ownership.Owned([]const JoystickId).adopt(ownership.idSlice(JoystickId, array, 3));
    try expectEqual(@as(usize, 3), ids.items.len);
    try expectEqual(@as(c.joystick.SDL_JoystickID, 9), @backingInt(ids.items[1]));
    ids.deinit();

    try expectEqual(before.frees + 1, headless.counts().frees);
    try expectEqual(before.live - 1, headless.counts().live);
}

test "an ID array without a count is read up to its terminating 0" {
    try headless.setUp();
    const array = try sdlIds(&.{ 1, 2 });
    defer c.stdinc.SDL_free(array);
    try expectEqualSlices(u32, &.{ 1, 2 }, ownership.idSlice(u32, array, null));
}

test "an empty ID array is an empty slice over SDL's pointer, and still freed" {
    try headless.setUp();
    const array = try sdlIds(&.{});
    const ids = ownership.Owned([]const u32).adopt(ownership.idSlice(u32, array, 0));
    try expectEqual(@as(usize, 0), ids.items.len);
    try expectEqual(@intFromPtr(array), @intFromPtr(ids.items.ptr));
    ids.deinit();
}

test "a NULL-terminated pointer array reads as non-null pointers" {
    try headless.setUp();
    var first: c.rect.SDL_Rect = .{ .x = 1, .y = 2, .w = 3, .h = 4 };
    var second: c.rect.SDL_Rect = .{ .x = 5, .y = 6, .w = 7, .h = 8 };
    var array = [_:null]?*c.rect.SDL_Rect{ &first, &second };
    const pointer: [*:null]?*c.rect.SDL_Rect = &array;

    const counted = ownership.pointerSlice(pointer, 2);
    try expectEqual(@as(usize, 2), counted.len);
    try expectEqual(@as(c_int, 7), counted[1].w);

    const scanned = ownership.pointerSlice(pointer, null);
    try expectEqual(@as(usize, 2), scanned.len);
    try expectEqual(&first, scanned[0]);
}

test "an owned pointer array goes back to SDL's allocator" {
    try headless.requireSeam();
    var only: c.rect.SDL_Rect = .{ .x = 0, .y = 0, .w = 1, .h = 1 };
    // safe: SDL_malloc's blocks are aligned for any type, and this one holds two pointers.
    const raw: [*]?*c.rect.SDL_Rect = @ptrCast(@alignCast(c.stdinc.SDL_malloc(2 * @sizeOf(?*c.rect.SDL_Rect)) orelse return error.OutOfMemory));
    raw[0] = &only;
    raw[1] = null;
    const before = headless.counts();

    const rects = ownership.Owned([]const *c.rect.SDL_Rect).adopt(ownership.pointerSlice(raw[0..1 :null].ptr, 1));
    try expectEqual(&only, rects.items[0]);
    rects.deinit();

    try expectEqual(before.frees + 1, headless.counts().frees);
}

test "a sized void * buffer reads as its bytes" {
    try headless.setUp();
    var buffer = [_]u8{ 1, 2, 3, 4 };
    try expectEqualSlices(u8, &.{ 1, 2, 3 }, ownership.bytes(&buffer, 3));
    try expectEqual(@as(usize, 0), ownership.bytes(&buffer, 0).len);
}

test "a list handed over is SDL's memory, terminated, and SDL_free frees it" {
    try headless.requireSeam();
    const before = headless.counts();
    const list = ownership.handOver(c_int, &.{ 7, 8 }, -1).?;
    try expectEqualSlices(c_int, &.{ 7, 8, -1 }, list[0..3]);
    c.stdinc.SDL_free(list);
    try expectEqual(before.live, headless.counts().live);
    const empty = ownership.handOver(isize, &.{}, 0x3038).?;
    defer c.stdinc.SDL_free(empty);
    try expectEqual(@as(isize, 0x3038), empty[0]);
}

test "an owned string reads as a 0-terminated slice and goes back to SDL's allocator" {
    try headless.setUp();
    const copy = c.stdinc.SDL_strdup("owned by the caller") orelse return error.SdlFailed;
    const string = ownership.OwnedString.adopt(std.mem.span(copy));
    defer string.deinit();
    try expectEqualStrings("owned by the caller", string.items);
    try expectEqual(@as(u8, 0), string.items.ptr[string.items.len]);
}

fn addTwo(a: c_int, b: c_int) callconv(.c) c_int {
    return a + b;
}

test "a library's function comes back as the type it has" {
    try headless.setUp();
    const Add = *const fn (c_int, c_int) callconv(.c) c_int;
    // safe: what SDL_LoadFunction does to every function's address; the call below is through the real type.
    const unnamed: *const fn () callconv(.c) void = @ptrCast(&addTwo);
    try std.testing.expectEqual(@as(c_int, 5), ownership.functionPointer(Add, unnamed)(2, 3));
}

test "a list, a read-only buffer and an object keep their address" {
    try headless.setUp();
    const list: [:null]const ?[*:0]const u8 = &.{ "one", "two" };
    try std.testing.expectEqual(@intFromPtr(list.ptr), @intFromPtr(ownership.listPointer(list)));
    const data = "bytes";
    try std.testing.expectEqual(@intFromPtr(data), @intFromPtr(ownership.readOnly(data)));
    const stream = c.iostream.SDL_IOFromConstMem(data, data.len) orelse return error.SdlFailed;
    defer _ = c.iostream.SDL_CloseIO(stream);
    try std.testing.expectEqual(stream, ownership.objectPointer(c.iostream.SDL_IOStream, stream));
    var info = std.mem.zeroes(c.hidapi.SDL_hid_device_info);
    try std.testing.expectEqual(&info, ownership.structPointer(c.hidapi.SDL_hid_device_info, &info));
}

test "terminatedText ends at the first zero unit, not the first zero byte" {
    try headless.setUp();
    const block = c.stdinc.SDL_calloc(4, 4) orelse return error.SdlFailed;
    defer c.stdinc.SDL_free(block);
    const bytes: [*]u8 = @ptrCast(block); // safe: a 16-byte block, read as bytes
    bytes[0] = 'a';
    bytes[5] = 'b';
    // The bytes are a 0 0 0, 0 b 0 0 and zeros: one byte, one u16 and two
    // u32 come before the first zero of each.
    try expectEqual(@as(usize, 1), ownership.terminatedText(u8, bytes).len);
    try expectEqual(@as(usize, 1), ownership.terminatedText(u16, bytes).len);
    try expectEqual(@as(usize, 2), ownership.terminatedText(u32, bytes).len);
}

test "load reads a value at any address" {
    try headless.setUp();
    var bytes: [12]u8 = @splat(0xff);
    const value: u64 = 0x0102_0304_0506_0708;
    @memcpy(bytes[3..11], std.mem.asBytes(&value));
    try expectEqual(value, ownership.load(u64, &bytes[3]));
}

test "an array of pointers reaches SDL at its own address" {
    try headless.setUp();
    var a: u8 = 1;
    var items = [_]*u8{ &a, &a };
    try expectEqual(@intFromPtr(&items), @intFromPtr(ownership.itemsPointer(*u8, &items)));
    try expectEqual(@intFromPtr(&items), @intFromPtr(ownership.constItemsPointer(*u8, &items)));
}

test "a list of strings SDL keeps reads as slices, and a null entry as an empty one" {
    try headless.setUp();
    const strings: ownership.Strings = .{ .items = &.{ "one", null, "three" } };
    try expectEqual(@as(usize, 3), strings.len());
    try expectEqualStrings("one", strings.at(0));
    try expectEqualStrings("", strings.at(1));
    try expectEqualStrings("three", strings.at(2));
}

test "an owned list of strings goes back to SDL's allocator in one free" {
    try headless.requireSeam();
    // As SDL makes one: the pointers, a NULL and the text in one block.
    const size = 3 * @sizeOf(?[*:0]u8);
    const text = "alpha\x00beta\x00";
    const block = c.stdinc.SDL_malloc(size + text.len) orelse return error.SdlFailed;
    const bytes: [*]u8 = @ptrCast(block); // safe: the block holds size + text.len bytes
    @memcpy(bytes[size..][0..text.len], text);
    // safe: SDL_malloc's blocks are aligned for any type, and the pointers fill the first size bytes.
    const array: [*]?[*:0]u8 = @ptrCast(@alignCast(block));
    array[0] = bytes[size .. size + 5 :0];
    array[1] = bytes[size + 6 .. size + 10 :0];
    array[2] = null;
    const before = headless.counts();

    const counted: ownership.OwnedStrings = .adopt(array[0..2 :null], 2);
    const scanned: ownership.OwnedStrings = .adopt(array[0..2 :null], null);
    for ([_]ownership.OwnedStrings{ counted, scanned }) |strings| {
        try expectEqual(@as(usize, 2), strings.len());
        try expectEqualStrings("alpha", strings.at(0));
        try expectEqualStrings("beta", strings.at(1));
    }
    counted.deinit();

    try expectEqual(before.frees + 1, headless.counts().frees);
    try expectEqual(before.live - 1, headless.counts().live);
}

test "an index past int is the largest int, and a count comes back as it is" {
    try headless.setUp();
    const most = std.math.maxInt(c_int);
    try expectEqual(@as(c_int, 7), ownership.toIndex(7));
    try expectEqual(@as(c_int, most), ownership.toIndex(most));
    try expectEqual(@as(c_int, most), ownership.toIndex(most + 1));
    try expectEqual(@as(c_int, most), ownership.toIndex(std.math.maxInt(usize)));
    try expectEqual(@as(usize, 3), ownership.fromCount(3));
}

test "a text handed over is a copy with a zero behind it, for SDL to free" {
    try headless.requireSeam();
    const before = headless.counts().live;
    for ([_][]const u8{ "", "text", "a\x00b" }) |text| {
        const copy = ownership.handOverText(text).?;
        defer c.stdinc.SDL_free(copy.ptr);
        try expectEqualStrings(text, copy);
        try expectEqual(@as(u8, 0), copy[copy.len]);
    }
    try expectEqual(before, headless.counts().live);
}
