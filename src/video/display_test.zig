const std = @import("std");
const c = @import("../c.zig");
const err = @import("../error.zig");
const init = @import("../init.zig");
const pixels = @import("../pixels.zig");
const video = @import("../video.zig");
const headless = @import("../testing/headless.zig");

const DisplayId = video.DisplayId;
const DisplayMode = video.DisplayMode;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const stop: init.InitFlags = .{ .video = true };

/// Starts video on the offscreen driver, whose one display is 1024x768 in
/// XRGB8888; `init.quitSubSystem(stop)` stops it.
fn start() !DisplayId {
    try headless.setUp();
    try init.init(.{ .video = true });
    errdefer init.quitSubSystem(stop);
    return video.getPrimaryDisplay();
}

/// A display ID no display has: SDL hands out IDs from 1, counting up.
const missing: DisplayId = @fromBackingInt(std.math.maxInt(u32));

test "a display's name, bounds, orientation, scale and properties" {
    try headless.setUp();
    const display = try start();
    defer init.quitSubSystem(stop);
    try expect((try display.getName()).len > 0);
    const bounds: c.rect.SDL_Rect = .{ .x = 0, .y = 0, .w = 1024, .h = 768 };
    try expectEqual(bounds, try display.getBounds());
    try expectEqual(bounds, try display.getUsableBounds());
    try expectEqual(video.Orientation.landscape, display.getNaturalOrientation());
    try expectEqual(video.Orientation.landscape, display.getCurrentOrientation());
    try expectEqual(@as(f32, 1), try display.getContentScale());
    const props = try display.getProperties();
    try expect(!props.get(.SDL_PROP_DISPLAY_HDR_ENABLED_BOOLEAN, true));
}

test "the desktop and current modes are SDL's own, read in place with typed fields" {
    try headless.setUp();
    const display = try start();
    defer init.quitSubSystem(stop);
    const desktop = try display.getDesktopMode();
    try expectEqual(display, desktop.displayID);
    try expectEqual(pixels.PixelFormat.xrgb8888, desktop.format);
    try expectEqual(@as(c_int, 1024), desktop.w);
    try expectEqual(@as(c_int, 768), desktop.h);
    try expectEqual(@as(f32, 1), desktop.pixel_density);
    // Unchanged by a fullscreen window, the current mode is the desktop's.
    try expectEqual(desktop, try display.getCurrentMode());
    // The mirror reads SDL's struct where it lies.
    const raw = c.video.SDL_GetDesktopDisplayMode(@backingInt(display)).?;
    try expectEqual(@as(*const DisplayMode, @ptrCast(raw)), desktop);
    try expectEqual(raw.format, @backingInt(desktop.format));
}

test "the offscreen display lists no fullscreen modes, so none is closest" {
    try headless.setUp();
    const display = try start();
    defer init.quitSubSystem(stop);
    const modes = try display.getFullscreenModes();
    defer modes.deinit();
    try expectEqual(@as(usize, 0), modes.items.len);
    try expectError(error.SdlFailed, display.getClosestFullscreenMode(640, 480, 0, false));
    try expect(std.mem.find(u8, err.lastError(), "Couldn't find any matching video modes") != null);
}

test "an ID no display has fails each call, and reads as unknown orientation" {
    try headless.setUp();
    _ = try start();
    defer init.quitSubSystem(stop);
    try expectError(error.SdlFailed, missing.getName());
    try expect(std.mem.find(u8, err.lastError(), "Invalid display") != null);
    try expectError(error.SdlFailed, missing.getBounds());
    try expectError(error.SdlFailed, missing.getUsableBounds());
    try expectError(error.SdlFailed, missing.getContentScale());
    try expectError(error.SdlFailed, missing.getProperties());
    try expectError(error.SdlFailed, missing.getDesktopMode());
    try expectError(error.SdlFailed, missing.getCurrentMode());
    try expectError(error.SdlFailed, missing.getFullscreenModes());
    try expectError(error.SdlFailed, missing.getClosestFullscreenMode(1, 1, 0, true));
    try expectEqual(video.Orientation.unknown, missing.getNaturalOrientation());
    try expectEqual(video.Orientation.unknown, missing.getCurrentOrientation());
}
