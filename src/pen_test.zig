const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const pen = @import("pen.zig");
const headless = @import("testing/headless.zig");

const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;
const expectEqualStrings = std.testing.expectEqualStrings;

test "pen flags, axes and kinds are SDL's values" {
    try headless.setUp();
    const pairs = [_]struct { pen.PenInputFlags, c.pen.SDL_PenInputFlags }{
        .{ .{ .down = true }, c.pen.SDL_PEN_INPUT_DOWN },
        .{ .{ .button_3 = true }, c.pen.SDL_PEN_INPUT_BUTTON_3 },
        .{ .{ .eraser_tip = true }, c.pen.SDL_PEN_INPUT_ERASER_TIP },
        .{ .{ .in_proximity = true }, c.pen.SDL_PEN_INPUT_IN_PROXIMITY },
    };
    for (pairs) |pair| try expectEqual(pair[1], @backingInt(pair[0]));
    try expectEqual(c.pen.SDL_PEN_AXIS_TANGENTIAL_PRESSURE, @backingInt(pen.PenAxis.tangential_pressure));
    try expectEqual(@as(usize, 7), pen.PenAxis.count);
    try expectEqual(c.pen.SDL_PEN_DEVICE_TYPE_INDIRECT, @backingInt(pen.PenDeviceType.indirect));
    try expectEqual(c.pen.SDL_PEN_MOUSEID, @backingInt(pen.pen_mouse_id));
    try expectEqual(c.pen.SDL_PEN_TOUCHID, @backingInt(pen.pen_touch_id));
}

test "a pen SDL does not know has no device type" {
    try headless.setUp();
    try expectError(error.SdlFailed, @as(pen.PenId, @fromBackingInt(0)).getDeviceType());
    try expectEqualStrings("Invalid pen instance ID", err.lastError());
    try expectError(error.SdlFailed, @as(pen.PenId, @fromBackingInt(42)).getDeviceType());
}
