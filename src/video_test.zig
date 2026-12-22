const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const err = @import("error.zig");
const init = @import("init.zig");
const properties = @import("properties.zig");
const video = @import("video.zig");
const headless = @import("testing/headless.zig");
const windows = @import("testing/windows.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

test {
    try headless.setUp();
    _ = @import("video/window_test.zig");
    _ = @import("video/display_test.zig");
    _ = @import("video/gl_test.zig");
    _ = @import("video/egl_test.zig");
}

/// Starts video on the offscreen driver; `init.quitSubSystem` stops it.
fn startVideo() !void {
    try headless.setUp();
    try init.init(.{ .video = true });
}

const stop: init.InitFlags = .{ .video = true };

test "the driver list names offscreen, and the current driver is it once video starts" {
    try headless.setUp();
    try expectEqual(@as(?[:0]const u8, null), video.getCurrentDriver());
    const count = video.getNumDrivers();
    try expect(count > 0);
    var found = false;
    var index: c_int = 0;
    while (index < count) : (index += 1) {
        const name = video.getDriver(index).?;
        found = found or std.mem.eql(u8, name, "offscreen");
    }
    try expect(found);
    try expectEqual(@as(?[:0]const u8, null), video.getDriver(count));
    try expectEqual(@as(?[:0]const u8, null), video.getDriver(-1));

    try startVideo();
    defer init.quitSubSystem(stop);
    try expectEqualStrings("offscreen", video.getCurrentDriver().?);
}

test "the system theme reads as one of SDL's values" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(stop);
    // The offscreen driver reads no theme.
    try expectEqual(video.SystemTheme.unknown, video.getSystemTheme());
}

test "the screen saver is off once video starts; offscreen cannot change it, and says so" {
    try headless.setUp();
    try expect(video.screenSaverEnabled());
    try expectError(error.SdlFailed, video.disableScreenSaver());

    try startVideo();
    defer init.quitSubSystem(stop);
    try expect(!video.screenSaverEnabled());
    // SDL records the request, then fails: the driver has no screen saver.
    try expectError(error.SdlFailed, video.enableScreenSaver());
    try expect(video.screenSaverEnabled());
    try expectError(error.SdlFailed, video.disableScreenSaver());
    try expect(!video.screenSaverEnabled());
}

test "the display list holds the primary display, and points and rects find it" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(stop);
    const displays = try video.getDisplays();
    defer displays.deinit();
    try expectEqual(@as(usize, 1), displays.items.len);
    const primary = try video.getPrimaryDisplay();
    try expectEqual(primary, displays.items[0]);
    try expectEqual(primary, try video.getDisplayForPoint(.{ .x = 10, .y = 10 }));
    // A point off every display finds the closest.
    try expectEqual(primary, try video.getDisplayForPoint(.{ .x = -5000, .y = 9000 }));
    try expectEqual(primary, try video.getDisplayForRect(.{ .x = 0, .y = 0, .w = 100, .h = 100 }));
}

test "before video starts, the display and window lists fail with SDL's message" {
    try headless.setUp();
    try expectError(error.SdlFailed, video.getDisplays());
    try expect(std.mem.find(u8, err.lastError(), "not been initialized") != null);
    try expectError(error.SdlFailed, video.getPrimaryDisplay());
    try expectError(error.SdlFailed, video.getWindows());
    try expectEqual(@as(?*video.Window, null), video.getGrabbedWindow());
}

test "creating a window starts video, which one quit then stops" {
    try headless.setUp();
    try expect(!init.wasInit(.{}).video);
    const window = try windows.create("starts video", 64, 64, .{});
    try expect(init.wasInit(.{}).video);
    window.destroy();
    init.quitSubSystem(stop);
    try expect(!init.wasInit(.{}).video);
}

test "a window is created, listed, found by its ID, and gone once destroyed" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(stop);
    const window = try windows.create("zplatform", 320, 240, .{ .resizable = true });
    var destroyed = false;
    defer if (!destroyed) window.destroy();

    const flags = window.getFlags();
    try expect(flags.resizable);
    try expect(!flags.hidden);
    try expectEqualStrings("zplatform", window.getTitle());

    const listed = try video.getWindows();
    try expectEqual(@as(usize, 1), listed.items.len);
    try expectEqual(window, listed.items[0]);
    listed.deinit();

    const id = try window.getId();
    try expectEqual(@as(?*video.Window, window), id.getWindow());

    window.destroy();
    destroyed = true;
    try expectEqual(@as(?*video.Window, null), id.getWindow());
    const after = try video.getWindows();
    defer after.deinit();
    try expectEqual(@as(usize, 0), after.items.len);
}

test "a popup needs tooltip or popup_menu, and the offscreen driver has none" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(stop);
    const parent = try windows.create("parent", 320, 240, .{});
    defer parent.destroy();
    try expectError(error.SdlFailed, video.createPopupWindow(parent, 0, 0, 10, 10, .{}));
    try expect(std.mem.find(u8, err.lastError(), "SDL_WINDOW_TOOLTIP") != null);
    try expectError(error.SdlFailed, video.createPopupWindow(parent, 10, 20, 100, 50, .{ .popup_menu = true }));
    try expect(std.mem.find(u8, err.lastError(), "not supported") != null);
    try expectError(error.SdlFailed, windows.popup(parent, 10, 20, 100, 50, .{ .tooltip = true }));
    try expectEqual(@as(?*video.Window, null), parent.getParent());
}

/// Whether SDL gives every window OpenGL, which the offscreen driver loads
/// through EGL: on macOS, which has no EGL of its own (see
/// testing/windows.zig).
const opengl_by_default = builtin.target.os.tag == .macos;

test "createWindow makes a window, or fails where SDL forces OpenGL on it and EGL is missing" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(stop);
    const window = video.createWindow("plain", 64, 48, .{ .hidden = true }) catch {
        try expect(opengl_by_default);
        try expect(std.mem.find(u8, err.lastError(), "OpenGL") != null);
        return;
    };
    defer window.destroy();
    try expectEqual(video.Size{ .w = 64, .h = 48 }, try window.getSize());
    try expect(window.getFlags().hidden);
}

test "a window is created from properties typed by SDL's names" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(stop);
    const props = try properties.Properties.create();
    defer props.destroy();
    try props.set(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, "from properties");
    try props.set(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 200);
    try props.set(.SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER, 100);
    try props.set(.SDL_PROP_WINDOW_CREATE_X_NUMBER, video.position_centered);
    try props.set(.SDL_PROP_WINDOW_CREATE_HIDDEN_BOOLEAN, true);
    try props.set(.SDL_PROP_WINDOW_CREATE_BORDERLESS_BOOLEAN, true);
    // Without it, macOS would force OpenGL on the window (see testing/windows.zig).
    try props.set(.SDL_PROP_WINDOW_CREATE_EXTERNAL_GRAPHICS_CONTEXT_BOOLEAN, true);
    const window = try video.createWindowWithProperties(props);
    defer window.destroy();
    try expectEqualStrings("from properties", window.getTitle());
    const flags = window.getFlags();
    try expect(flags.hidden and flags.borderless);
    try expectEqual(video.Size{ .w = 200, .h = 100 }, try window.getSize());

    // A parent that is no window is refused.
    var not_a_window: u8 = 0;
    try props.set(.SDL_PROP_WINDOW_CREATE_PARENT_POINTER, &not_a_window);
    try props.set(.SDL_PROP_WINDOW_CREATE_TOOLTIP_BOOLEAN, true);
    try expectError(error.SdlFailed, video.createWindowWithProperties(props));
}

test "the position constants are SDL's" {
    try headless.setUp();
    try expect(@as(i64, c.video.SDL_WINDOWPOS_CENTERED) == video.position_centered);
    try expect(@as(i64, c.video.SDL_WINDOWPOS_UNDEFINED) == video.position_undefined);
}
