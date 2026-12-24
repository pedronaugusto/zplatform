const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const init = @import("init.zig");
const touch = @import("touch.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const stop: init.InitFlags = .{ .video = true };

test "the virtual IDs and the device kinds are SDL's values" {
    try headless.setUp();
    try expectEqual(c.touch.SDL_TOUCH_MOUSEID, @backingInt(touch.touch_mouse_id));
    try expectEqual(c.touch.SDL_MOUSE_TOUCHID, @backingInt(touch.mouse_touch_id));
    try expectEqual(c.touch.SDL_TOUCH_DEVICE_INDIRECT_RELATIVE, @backingInt(touch.DeviceType.indirect_relative));
}

test "the offscreen driver has no touch devices, and an unknown ID fails each lookup" {
    try headless.setUp();
    try init.init(stop);
    defer init.quitSubSystem(stop);
    const devices = try touch.getDevices();
    defer devices.deinit();
    for (devices.items) |id| {
        _ = try id.getName();
        _ = try id.getType();
        const fingers = try id.getFingers();
        fingers.deinit();
    }
    try expectUnknown();
}

/// Each lookup of an ID that names no device fails, and the message is the
/// wrapper's: SDL, whose own begins "Unknown touch", was not given the ID.
fn expectUnknown() !void {
    const message = "names no touch device";
    for ([_]touch.Id{ @fromBackingInt(0x5eed), touch.mouse_touch_id }) |unknown| {
        err.clearError();
        try expectError(error.SdlFailed, unknown.getName());
        try expect(std.mem.find(u8, err.lastError(), message) != null);
        err.clearError();
        try expectError(error.SdlFailed, unknown.getType());
        try expect(std.mem.find(u8, err.lastError(), message) != null);
        err.clearError();
        try expectError(error.SdlFailed, unknown.getFingers());
        try expect(std.mem.find(u8, err.lastError(), message) != null);
    }
}

test "without video the device list is empty, and an ID fails each lookup" {
    try headless.setUp();
    const devices = try touch.getDevices();
    defer devices.deinit();
    try expectEqual(@as(usize, 0), devices.items.len);
    try expectUnknown();
}
