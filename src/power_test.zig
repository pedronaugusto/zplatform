const std = @import("std");
const c = @import("c.zig");
const joystick = @import("joystick.zig");
const power = @import("power.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

test "SDL's answer becomes a state and two numbers, each null where SDL has none" {
    try headless.setUp();
    const charging = c.power.SDL_POWERSTATE_CHARGING;
    try expectEqual(power.Info{ .state = .charging, .seconds = 3600, .percent = 42 }, try power.Info.fromRaw(charging, 3600, 42));
    try expectEqual(power.Info{ .state = .charging, .seconds = null, .percent = 42 }, try power.Info.fromRaw(charging, -1, 42));
    try expectEqual(power.Info{ .state = .charging, .seconds = 3600, .percent = null }, try power.Info.fromRaw(charging, 3600, -1));
    // 0 is a number, not an unknown.
    try expectEqual(power.Info{ .state = .on_battery, .seconds = 0, .percent = 0 }, try power.Info.fromRaw(c.power.SDL_POWERSTATE_ON_BATTERY, 0, 0));
    try expectError(error.SdlFailed, power.Info.fromRaw(c.power.SDL_POWERSTATE_ERROR, 3600, 42));
}

test "the system's battery reads as a state SDL names, with its numbers in range" {
    try headless.setUp();
    // Two calls can differ, by a moment or by a query that timed out, so
    // this one is not compared with SDL's.
    const info = try power.getInfo();
    try expect(std.enums.tagName(power.PowerState, info.state) != null);
    if (info.percent) |value| try expect(value >= 0 and value <= 100);
    if (info.seconds) |value| try expect(value >= 0);
}

test "a joystick's battery has the system battery's type" {
    try headless.setUp();
    try expect(joystick.PowerState == power.PowerState);
    try expectEqual(c.power.SDL_POWERSTATE_CHARGED, @backingInt(power.PowerState.charged));
}
