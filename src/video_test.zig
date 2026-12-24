const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const err = @import("error.zig");
const hints = @import("hints.zig");
const init = @import("init.zig");
const properties = @import("properties.zig");
const PropertyGroup = @import("property_group.zig").PropertyGroup;
const video = @import("video.zig");
const creation = @import("video/options.zig");
const window_file = @import("video/window.zig");
const creation_properties = @import("testing/creation_properties.zig");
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
    for (0..count) |index| {
        const name = video.getDriver(index).?;
        found = found or std.mem.eql(u8, name, "offscreen");
    }
    try expect(found);
    try expectEqual(@as(?[:0]const u8, null), video.getDriver(count));
    try expectEqual(@as(?[:0]const u8, null), video.getDriver(std.math.maxInt(usize)));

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

test "a title that is not UTF-8 opens no window" {
    try headless.setUp();
    try expectError(error.InvalidUtf8, windows.create("cut \xe2\x9c", 64, 64, .{}));
    try expect(!init.wasInit(.{}).video);
}

test "the offscreen driver has no popups, of either kind" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(stop);
    const parent = try windows.create("parent", 320, 240, .{});
    defer parent.destroy();
    try expectError(error.SdlFailed, video.createPopupWindow(parent, .{ .kind = .menu, .x = 10, .y = 20, .width = 100, .height = 50 }));
    try expect(std.mem.find(u8, err.lastError(), "not supported") != null);
    try expectError(error.SdlFailed, video.createPopupWindow(parent, .{ .kind = .tooltip, .width = 100, .height = 50 }));
    try expect(std.mem.find(u8, err.lastError(), "not supported") != null);
}

/// Whether SDL gives every window OpenGL, which the offscreen driver loads
/// through EGL: on macOS, which has no EGL of its own (see
/// testing/windows.zig).
const opengl_by_default = builtin.target.os.tag == .macos;

test "createWindow makes a window, or fails where SDL forces OpenGL on it and EGL is missing" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(stop);
    const window = video.createWindow(.{ .title = "plain", .width = 64, .height = 48, .flags = .{ .hidden = true } }) catch {
        try expect(opengl_by_default);
        try expect(std.mem.find(u8, err.lastError(), "OpenGL") != null);
        return;
    };
    defer window.destroy();
    try expectEqual(video.Size{ .w = 64, .h = 48 }, try window.getSize());
    try expect(window.getFlags().hidden);
}

test "a set field wins over props, an unset one leaves it" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(stop);
    const props = try properties.Properties.create();
    defer props.destroy();
    try props.set(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, "from props");
    try props.set(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 20);
    try props.set(.SDL_PROP_WINDOW_CREATE_X_NUMBER, 5);
    try props.set(.SDL_PROP_WINDOW_CREATE_Y_NUMBER, 6);
    try props.set(.SDL_PROP_WINDOW_CREATE_BORDERLESS_BOOLEAN, true);
    // Without it, macOS would force OpenGL on the window (see testing/windows.zig).
    try props.set(.SDL_PROP_WINDOW_CREATE_EXTERNAL_GRAPHICS_CONTEXT_BOOLEAN, true);

    const left = try video.createWindow(.{ .width = 200, .height = 100, .props = props });
    defer left.destroy();
    try expectEqualStrings("from props", left.getTitle());
    try expectEqual(video.Size{ .w = 200, .h = 100 }, try left.getSize());
    try expectEqual(c.rect.SDL_Point{ .x = 5, .y = 6 }, try left.getPosition());
    try expect(left.getFlags().borderless and !left.getFlags().hidden);

    const set = try video.createWindow(.{
        .title = "from the field",
        .width = 200,
        .height = 100,
        .position = .{ .at = .{ .x = 30, .y = 40 } },
        .flags = .{ .hidden = true },
        .props = props,
    });
    defer set.destroy();
    try expectEqualStrings("from the field", set.getTitle());
    try expectEqual(c.rect.SDL_Point{ .x = 30, .y = 40 }, try set.getPosition());
    // A flag's own property adds to the flags.
    try expect(set.getFlags().borderless and set.getFlags().hidden);

    // The caller's group is as it was.
    try expectEqualStrings("from props", props.get(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, null).?);
    try expectEqual(@as(i64, 20), props.get(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 0));
    try expect(!props.has(c.video.SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER));
    try expect(!props.has(c.video.SDL_PROP_WINDOW_CREATE_FLAGS_NUMBER));
}

/// A pointer to stand for a window that only its address matters of.
fn fakeWindow() *video.Window {
    // safe: a pointer that is stored, or that SDL looks up in its table of live objects, and never read through; no window lives there.
    return @ptrFromInt(@alignOf(usize));
}

test "a modal window needs a parent that is a window" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(stop);
    try expectError(error.SdlFailed, video.createWindow(.{ .width = 64, .height = 64, .flags = .{ .modal = true } }));
    try expect(std.mem.find(u8, err.lastError(), "parent") != null);
    // SDL looks the parent up in its table of live windows, which this hint,
    // set in the environment, could turn off.
    try hints.set(c.hints.SDL_HINT_INVALID_PARAM_CHECKS, "2", .{ .priority = .override });
    defer hints.reset(c.hints.SDL_HINT_INVALID_PARAM_CHECKS) catch {};
    try expectError(error.SdlFailed, video.createWindow(.{ .width = 64, .height = 64, .parent = fakeWindow(), .flags = .{ .modal = true } }));
    try expect(std.mem.find(u8, err.lastError(), "parent") != null);
}

test "options cover SDL's creation properties" {
    try headless.setUp();
    const group: PropertyGroup = try .init(null);
    defer group.deinit();
    try creation.writeWindow(group.props, .{
        .title = "title",
        .width = 1,
        .height = 1,
        .position = .centered,
        .parent = fakeWindow(),
        .flags = .{ .hidden = true },
        .external_graphics_context = true,
    });
    try creation.writePopup(group.props, fakeWindow(), .{ .kind = .menu, .x = 1, .y = 1, .width = 1, .height = 1, .constrain = false, .flags = .{ .transparent = true } });
    try creation_properties.expectCovered("SDL_PROP_WINDOW_CREATE_", group.props, &.{
        // Each is one flag, which the flags number carries.
        "SDL_PROP_WINDOW_CREATE_ALWAYS_ON_TOP_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_BORDERLESS_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_FOCUSABLE_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_FULLSCREEN_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_HIDDEN_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_HIGH_PIXEL_DENSITY_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_MAXIMIZED_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_METAL_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_MINIMIZED_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_MODAL_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_MOUSE_GRABBED_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_OPENGL_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_RESIZABLE_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_TRANSPARENT_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_UTILITY_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_VULKAN_BOOLEAN",
        // One window system's own, left to props.
        "SDL_PROP_WINDOW_CREATE_COCOA_WINDOW_POINTER",
        "SDL_PROP_WINDOW_CREATE_COCOA_VIEW_POINTER",
        "SDL_PROP_WINDOW_CREATE_WINDOWSCENE_POINTER",
        "SDL_PROP_WINDOW_CREATE_WAYLAND_SURFACE_ROLE_CUSTOM_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_WAYLAND_CREATE_EGL_WINDOW_BOOLEAN",
        "SDL_PROP_WINDOW_CREATE_WAYLAND_WL_SURFACE_POINTER",
        "SDL_PROP_WINDOW_CREATE_WIN32_HWND_POINTER",
        "SDL_PROP_WINDOW_CREATE_WIN32_PIXEL_FORMAT_HWND_POINTER",
        "SDL_PROP_WINDOW_CREATE_X11_WINDOW_NUMBER",
        "SDL_PROP_WINDOW_CREATE_EMSCRIPTEN_CANVAS_ID_STRING",
        "SDL_PROP_WINDOW_CREATE_EMSCRIPTEN_KEYBOARD_ELEMENT_STRING",
    });
}

test "a popup's options are SDL's properties" {
    try headless.setUp();
    // The offscreen driver makes no popup, so the group itself is read.
    const group: PropertyGroup = try .init(null);
    defer group.deinit();
    const props = group.props;
    const flags: video.WindowFlags = .{ .transparent = true, .not_focusable = true };
    try creation.writePopup(props, fakeWindow(), .{ .kind = .menu, .x = -3, .y = 4, .width = 50, .height = 60, .constrain = false, .flags = flags });
    try expectEqual(@as(?*anyopaque, fakeWindow()), props.get(.SDL_PROP_WINDOW_CREATE_PARENT_POINTER, null));
    try expect(props.get(.SDL_PROP_WINDOW_CREATE_MENU_BOOLEAN, false));
    try expect(!props.get(.SDL_PROP_WINDOW_CREATE_TOOLTIP_BOOLEAN, true));
    try expectEqual(@as(i64, -3), props.get(.SDL_PROP_WINDOW_CREATE_X_NUMBER, 0));
    try expectEqual(@as(i64, 4), props.get(.SDL_PROP_WINDOW_CREATE_Y_NUMBER, 0));
    try expectEqual(@as(i64, 50), props.get(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 0));
    try expectEqual(@as(i64, 60), props.get(.SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER, 0));
    try expect(!props.get(.SDL_PROP_WINDOW_CREATE_CONSTRAIN_POPUP_BOOLEAN, true));
    try expectEqual(@as(i64, @bitCast(@backingInt(flags))), props.get(.SDL_PROP_WINDOW_CREATE_FLAGS_NUMBER, 0));

    // The other kind wins over the first, and an offset of 0 leaves the one
    // in the group.
    try creation.writePopup(props, fakeWindow(), .{ .kind = .tooltip, .width = 50, .height = 60 });
    try expect(!props.get(.SDL_PROP_WINDOW_CREATE_MENU_BOOLEAN, true));
    try expect(props.get(.SDL_PROP_WINDOW_CREATE_TOOLTIP_BOOLEAN, false));
    try expectEqual(@as(i64, -3), props.get(.SDL_PROP_WINDOW_CREATE_X_NUMBER, 0));
}

test "defaults write no property" {
    try headless.setUp();
    const window_group: PropertyGroup = try .init(null);
    defer window_group.deinit();
    try creation.writeWindow(window_group.props, .{ .width = 1, .height = 1 });
    try creation_properties.expectOnly(window_group.props, &.{
        c.video.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER,
        c.video.SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER,
    });

    const popup_group: PropertyGroup = try .init(null);
    defer popup_group.deinit();
    try creation.writePopup(popup_group.props, fakeWindow(), .{ .kind = .tooltip, .width = 1, .height = 1 });
    try creation_properties.expectOnly(popup_group.props, &.{
        c.video.SDL_PROP_WINDOW_CREATE_PARENT_POINTER,
        c.video.SDL_PROP_WINDOW_CREATE_TOOLTIP_BOOLEAN,
        c.video.SDL_PROP_WINDOW_CREATE_MENU_BOOLEAN,
        // SDL has no offset of its own for a popup: without one it centers it.
        c.video.SDL_PROP_WINDOW_CREATE_X_NUMBER,
        c.video.SDL_PROP_WINDOW_CREATE_Y_NUMBER,
        c.video.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER,
        c.video.SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER,
    });
}

test "a popup is of the kind asked for and at its parent's corner, unless props say where" {
    try headless.setUp();
    const props = try properties.Properties.create();
    defer props.destroy();
    try props.set(.SDL_PROP_WINDOW_CREATE_TOOLTIP_BOOLEAN, true);
    try props.set(.SDL_PROP_WINDOW_CREATE_X_NUMBER, 7);
    const group: PropertyGroup = try .init(props);
    defer group.deinit();
    try creation.writePopup(group.props, fakeWindow(), .{ .kind = .menu, .width = 1, .height = 1 });
    try expect(group.props.get(.SDL_PROP_WINDOW_CREATE_MENU_BOOLEAN, false));
    try expect(!group.props.get(.SDL_PROP_WINDOW_CREATE_TOOLTIP_BOOLEAN, true));
    try expectEqual(@as(i64, 7), group.props.get(.SDL_PROP_WINDOW_CREATE_X_NUMBER, -1));
    try expectEqual(@as(i64, 0), group.props.get(.SDL_PROP_WINDOW_CREATE_Y_NUMBER, -1));
}

test "a window opens hidden by its flags, or by either property in props" {
    try headless.setUp();
    try expect(!creation.opensHidden(.{ .width = 1, .height = 1 }));
    try expect(creation.opensHidden(.{ .width = 1, .height = 1, .flags = .{ .hidden = true } }));
    const by_flags = try properties.Properties.create();
    defer by_flags.destroy();
    try by_flags.set(.SDL_PROP_WINDOW_CREATE_FLAGS_NUMBER, c.video.SDL_WINDOW_HIDDEN);
    try expect(creation.opensHidden(.{ .width = 1, .height = 1, .props = by_flags }));
    // Flags that are set replace the number.
    try expect(!creation.opensHidden(.{ .width = 1, .height = 1, .flags = .{ .resizable = true }, .props = by_flags }));
    const by_name = try properties.Properties.create();
    defer by_name.destroy();
    try by_name.set(.SDL_PROP_WINDOW_CREATE_HIDDEN_BOOLEAN, true);
    try expect(creation.opensHidden(.{ .width = 1, .height = 1, .flags = .{ .resizable = true }, .props = by_name }));
}

test "a position is the numbers SDL takes" {
    try headless.setUp();
    const display: video.DisplayId = @fromBackingInt(3);
    const undefined_mark = 0x1FFF0000;
    const centered_mark = 0x2FFF0000;
    const cases = [_]struct { video.WindowPosition, c_int }{
        .{ .any, undefined_mark },
        .{ .centered, centered_mark },
        .{ .{ .any_on = display }, undefined_mark + 3 },
        .{ .{ .centered_on = display }, centered_mark + 3 },
        // An ID that does not fit beside the mark is no display.
        .{ .{ .centered_on = @fromBackingInt(0x10000) }, centered_mark },
    };
    for (cases) |case| {
        const point = window_file.coordinates(case[0]);
        try expectEqual(case[1], point.x);
        try expectEqual(case[1], point.y);
    }
    try expectEqual(c.rect.SDL_Point{ .x = -5, .y = 9 }, window_file.coordinates(.{ .at = .{ .x = -5, .y = 9 } }));
}

test "a centered window opens in the middle of its display" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(stop);
    const primary = try video.getPrimaryDisplay();
    const area = try primary.getUsableBounds();
    const middle: c.rect.SDL_Point = .{ .x = area.x + @divTrunc(area.w - 64, 2), .y = area.y + @divTrunc(area.h - 48, 2) };
    for ([_]video.WindowPosition{ .centered, .{ .centered_on = primary } }) |position| {
        const window = try video.createWindow(.{ .width = 64, .height = 48, .position = position, .external_graphics_context = true });
        defer window.destroy();
        try expectEqual(middle, try window.getPosition());
    }
}
