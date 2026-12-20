const std = @import("std");
const c = @import("c.zig");
const memory = @import("memory.zig");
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
    const before = memory.counts();

    const ids = ownership.Owned([]const JoystickId).adopt(ownership.idSlice(JoystickId, array, 3));
    try expectEqual(@as(usize, 3), ids.items.len);
    try expectEqual(@as(c.joystick.SDL_JoystickID, 9), @backingInt(ids.items[1]));
    ids.deinit();

    try expectEqual(before.frees + 1, memory.counts().frees);
    try expectEqual(before.live - 1, memory.counts().live);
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
    const before = memory.counts();

    const rects = ownership.Owned([]const *c.rect.SDL_Rect).adopt(ownership.pointerSlice(raw[0..1 :null].ptr, 1));
    try expectEqual(&only, rects.items[0]);
    rects.deinit();

    try expectEqual(before.frees + 1, memory.counts().frees);
}

test "a sized void * buffer reads as its bytes" {
    try headless.setUp();
    var buffer = [_]u8{ 1, 2, 3, 4 };
    try expectEqualSlices(u8, &.{ 1, 2, 3 }, ownership.bytes(&buffer, 3));
    try expectEqual(@as(usize, 0), ownership.bytes(&buffer, 0).len);
}

test "a list handed over is SDL's memory, terminated, and SDL_free frees it" {
    try headless.requireSeam();
    const before = memory.counts();
    const list = ownership.handOver(c_int, &.{ 7, 8 }, -1).?;
    try expectEqualSlices(c_int, &.{ 7, 8, -1 }, list[0..3]);
    c.stdinc.SDL_free(list);
    try expectEqual(before.live, memory.counts().live);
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
