const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const init = @import("init.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

test "flags reach SDL as SDL's own bits" {
    try headless.setUp();
    const pairs = [_]struct { init.InitFlags, c.init.SDL_InitFlags }{
        .{ .{ .audio = true }, c.init.SDL_INIT_AUDIO },
        .{ .{ .video = true }, c.init.SDL_INIT_VIDEO },
        .{ .{ .joystick = true }, c.init.SDL_INIT_JOYSTICK },
        .{ .{ .haptic = true }, c.init.SDL_INIT_HAPTIC },
        .{ .{ .gamepad = true }, c.init.SDL_INIT_GAMEPAD },
        .{ .{ .events = true }, c.init.SDL_INIT_EVENTS },
        .{ .{ .sensor = true }, c.init.SDL_INIT_SENSOR },
        .{ .{ .camera = true }, c.init.SDL_INIT_CAMERA },
    };
    for (pairs) |pair| try expectEqual(pair[1], @backingInt(pair[0]));
}

test "a subsystem runs until each init has its quitSubSystem, and wasInit reports it" {
    try headless.setUp();
    try expect(!init.wasInit(.{ .events = true }).events);
    try init.init(.{ .events = true });
    try expect(init.wasInit(.{ .events = true }).events);
    try expect(init.wasInit(.{}).events);
    try init.init(.{ .events = true });
    init.quitSubSystem(.{ .events = true });
    try expect(init.wasInit(.{}).events);
    init.quitSubSystem(.{ .events = true });
    try expect(!init.wasInit(.{ .events = true }).events);
}

test "init fails with SDL's message for a subsystem this build cannot start" {
    try headless.setUp();
    // The camera driver is chosen by name; one that does not exist fails.
    const hint = c.hints.SDL_HINT_CAMERA_DRIVER;
    if (!c.hints.SDL_SetHintWithPriority(hint, "zplatform-no-such-driver", c.hints.SDL_HINT_OVERRIDE)) return error.SdlFailed;
    // Restores the headless camera driver, which setUp selected.
    defer headless.applyHints() catch {};
    try expectError(error.SdlFailed, init.init(.{ .camera = true }));
    try expect(err.lastError().len > 0);
    try expect(!init.wasInit(.{}).camera);
}

test "quit stops every subsystem however often it was started, and SDL starts again after it" {
    try headless.setUp();
    try init.init(.{ .events = true });
    try init.init(.{ .events = true });
    init.quit();
    try expect(!init.wasInit(.{}).events);
    // SDL_Quit dropped every hint, the headless drivers' included.
    try headless.applyHints();
    try init.init(.{ .events = true });
    init.quitSubSystem(.{ .events = true });
}
