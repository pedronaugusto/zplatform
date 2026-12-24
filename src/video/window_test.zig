const std = @import("std");
const c = @import("../c.zig");
const callback = @import("../callback.zig");
const err = @import("../error.zig");
const init = @import("../init.zig");
const video = @import("../video.zig");
const allocation = @import("../testing/allocation.zig");
const headless = @import("../testing/headless.zig");
const windows = @import("../testing/windows.zig");

const Window = video.Window;
const Surface = @import("../surface.zig").Surface;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const stop: init.InitFlags = .{ .video = true };

/// Starts video on the offscreen driver and creates a window of 320x240;
/// `finish` destroys it and stops video.
fn start(flags: video.WindowFlags) !*Window {
    try headless.setUp();
    try init.init(.{ .video = true });
    errdefer init.quitSubSystem(stop);
    return windows.create("zplatform test", 320, 240, flags);
}

fn finish(window: *Window) void {
    window.destroy();
    init.quitSubSystem(stop);
}

/// A window no SDL call created. SDL checks every window it is given
/// against its table of live objects, without reading through the
/// pointer, so this one fails each call as a destroyed window would.
fn invalidWindow() *Window {
    // safe: a pointer SDL looks up and never reads through; no window lives there.
    return @ptrFromInt(@alignOf(usize));
}

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    try expect(std.mem.find(u8, err.lastError(), needle) != null);
}

test "flags reach SDL as SDL's own bits" {
    try headless.setUp();
    const pairs = [_]struct { video.WindowFlags, c.video.SDL_WindowFlags }{
        .{ .{ .fullscreen = true }, c.video.SDL_WINDOW_FULLSCREEN },
        .{ .{ .opengl = true }, c.video.SDL_WINDOW_OPENGL },
        .{ .{ .hidden = true }, c.video.SDL_WINDOW_HIDDEN },
        .{ .{ .high_pixel_density = true }, c.video.SDL_WINDOW_HIGH_PIXEL_DENSITY },
        .{ .{ .fill_document = true }, c.video.SDL_WINDOW_FILL_DOCUMENT },
        .{ .{ .vulkan = true }, c.video.SDL_WINDOW_VULKAN },
        .{ .{ .not_focusable = true }, c.video.SDL_WINDOW_NOT_FOCUSABLE },
    };
    for (pairs) |pair| try expectEqual(pair[1], @backingInt(pair[0]));
}

test "size, size in pixels, density and scale read back what was set" {
    try headless.setUp();
    const window = try start(.{ .resizable = true });
    defer finish(window);
    try expectEqual(video.Size{ .w = 320, .h = 240 }, try window.getSize());
    try expectEqual(video.Size{ .w = 320, .h = 240 }, try window.getSizeInPixels());
    try expectEqual(@as(f32, 1), try window.getPixelDensity());
    try expectEqual(@as(f32, 1), try window.getDisplayScale());

    try window.setSize(400, 300);
    try window.sync();
    try expectEqual(video.Size{ .w = 400, .h = 300 }, try window.getSize());
    try expectEqual(video.Size{ .w = 400, .h = 300 }, try window.getSizeInPixels());
    try expectEqual(c.rect.SDL_Rect{ .x = 0, .y = 0, .w = 400, .h = 300 }, try window.getSafeArea());
}

test "minimum, maximum and aspect ratio limits read back, and a minimum above the maximum is refused" {
    try headless.setUp();
    const window = try start(.{ .resizable = true });
    defer finish(window);
    try window.setMinimumSize(100, 80);
    try window.setMaximumSize(800, 600);
    try expectEqual(video.Size{ .w = 100, .h = 80 }, try window.getMinimumSize());
    try expectEqual(video.Size{ .w = 800, .h = 600 }, try window.getMaximumSize());
    try expectError(error.SdlFailed, window.setMinimumSize(900, 700));
    try expectError(error.SdlFailed, window.setMaximumSize(50, 40));

    try window.setAspectRatio(1, 2);
    try expectEqual(video.AspectRatio{ .min = 1, .max = 2 }, try window.getAspectRatio());
}

test "the position is where the window opened, which the offscreen driver cannot change; the display is the primary" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    const opened = try window.getPosition();
    try expectError(error.SdlFailed, window.setPosition(.{ .at = .{ .x = 30, .y = 40 } }));
    try expectMessage("not supported");
    try expectEqual(opened, try window.getPosition());
    try expectEqual(try video.getPrimaryDisplay(), try window.getDisplay());
}

test "the title reads back" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    try window.setTitle("renamed ✓");
    try expectEqualStrings("renamed ✓", window.getTitle());
    try expectError(error.InvalidUtf8, window.setTitle("cut \xe2\x9c"));
    try expectEqualStrings("renamed ✓", window.getTitle());
}

test "show, hide, raise, fullscreen and the state flags" {
    try headless.setUp();
    const window = try start(.{ .hidden = true });
    defer finish(window);
    try expect(window.getFlags().hidden);
    try window.show();
    try expect(!window.getFlags().hidden);
    try window.raise();
    try window.hide();
    try expect(window.getFlags().hidden);
    try window.show();
    try window.setFillDocument(true);
    try window.setFocusable(false);
    try window.setFullscreen(true);
    try window.sync();
    try expect(window.getFlags().fullscreen);
    try window.setFullscreen(false);
    try window.sync();
    try expect(!window.getFlags().fullscreen);
}

test "what the offscreen driver cannot do fails with SDL's message" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    try expectError(error.SdlFailed, window.maximize());
    try expectError(error.SdlFailed, window.minimize());
    try expectError(error.SdlFailed, window.restore());
    try expectError(error.SdlFailed, window.setResizable(true));
    try expectError(error.SdlFailed, window.setAlwaysOnTop(true));
    try expectError(error.SdlFailed, window.setBordered(false));
    try expectError(error.SdlFailed, window.getBordersSize());
    try expectError(error.SdlFailed, window.setOpacity(0.5));
    try expectEqual(@as(f32, 1), try window.getOpacity());
    try expectError(error.SdlFailed, window.flash(.briefly));
    try expectError(error.SdlFailed, window.showSystemMenu(5, 5));
    try expectError(error.SdlFailed, window.setMouseRect(.{ .x = 0, .y = 0, .w = 10, .h = 10 }));
    try expectEqual(@as(?c.rect.SDL_Rect, null), window.getMouseRect());
    try expectError(error.SdlFailed, window.getIccProfile());
    try expectMessage("not supported");
}

test "parent and modal: the offscreen driver has neither, and a modal window needs a parent" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    const other = try windows.create("other", 64, 64, .{});
    defer other.destroy();
    try expectError(error.SdlFailed, window.setParent(window));
    try expectMessage("itself");
    try expectError(error.SdlFailed, window.setParent(other));
    try expectError(error.SdlFailed, window.setModal(true));
}

test "keyboard and mouse grabs read back, and the grabbed window is found" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    try expect(!window.getKeyboardGrab());
    try expect(!window.getMouseGrab());
    try window.setMouseGrab(true);
    try window.setKeyboardGrab(true);
    try expect(window.getFlags().mouse_grabbed);
    try expect(window.getFlags().keyboard_grabbed);
    try window.setMouseGrab(false);
    try window.setKeyboardGrab(false);
    try expect(!window.getFlags().mouse_grabbed);
    try expectEqual(@as(?*Window, null), video.getGrabbedWindow());
}

test "progress state and value read back" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    try expectEqual(video.ProgressState.none, try window.getProgressState());
    try window.setProgressState(.paused);
    try expectEqual(video.ProgressState.paused, try window.getProgressState());
    try window.setProgressState(.@"error");
    try expectEqual(video.ProgressState.@"error", try window.getProgressState());
    try window.setProgressValue(0.25);
    try expectEqual(@as(f32, 0.25), try window.getProgressValue());
    // SDL clamps the value.
    try window.setProgressValue(3);
    try expectEqual(@as(f32, 1), try window.getProgressValue());
}

test "the window surface is the window's size, shows, and is destroyed" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    try expect(!window.hasSurface());
    const surface = try window.getSurface();
    try expect(window.hasSurface());
    try expectEqual(@as(c_int, 320), surface.getWidth());
    try expectEqual(@as(c_int, 240), surface.getHeight());
    try expectEqual(@import("../pixels.zig").Format.xrgb8888, surface.getFormat());
    try expectEqual(surface, try window.getSurface());
    try window.updateSurface();
    try window.updateSurfaceRects(&.{ .{ .x = 0, .y = 0, .w = 10, .h = 10 }, .{ .x = 20, .y = 20, .w = 5, .h = 5 } });
    try window.updateSurfaceRects(&.{});
    try window.destroySurface();
    try expect(!window.hasSurface());
    try expectError(error.SdlFailed, window.updateSurface());
    try expectMessage("Window surface is invalid");
    try window.destroySurface();
}

test "the window surface's vsync is unsupported on the offscreen driver" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    _ = try window.getSurface();
    try expectError(error.SdlFailed, window.setSurfaceVSync(.disabled));
    try expectError(error.SdlFailed, window.getSurfaceVSync());
    try expectEqual(@as(c_int, 2), @backingInt(@as(video.SurfaceVSync, @fromBackingInt(2))));
}

test "the window's pixel format is its display's, and its properties carry no native handle offscreen" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    try expectEqual(@import("../pixels.zig").Format.xrgb8888, try window.getPixelFormat());
    const props = try window.getProperties();
    try expectEqual(@as(?*anyopaque, null), props.get(.SDL_PROP_WINDOW_COCOA_WINDOW_POINTER, null));
    try expectEqual(@as(?*anyopaque, null), props.get(.SDL_PROP_WINDOW_WIN32_HWND_POINTER, null));
    try expectEqual(@as(i64, 0), props.get(.SDL_PROP_WINDOW_X11_WINDOW_NUMBER, 0));
    try expectEqual(@as(?*anyopaque, null), props.get(.SDL_PROP_WINDOW_WAYLAND_SURFACE_POINTER, null));
}

test "the fullscreen mode is the desktop's until set, and a mode the display does not list is refused" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    try expectEqual(@as(?*const video.DisplayMode, null), window.getFullscreenMode());
    try window.setFullscreenMode(null);
    const display = try window.getDisplay();
    var mode = (try display.getDesktopMode()).*;
    mode.w = 123;
    mode.h = 45;
    try expectError(error.SdlFailed, window.setFullscreenMode(&mode));
    try expectMessage("Invalid fullscreen display mode");
}

/// A surface of `w` by `h` in ARGB8888, filled with `pixel`.
fn testSurface(w: c_int, h: c_int, pixel: u32) !*Surface {
    const image = try Surface.create(w, h, .argb8888);
    errdefer image.destroy();
    try image.fillRect(null, pixel);
    return image;
}

test "an icon is converted and refused by the offscreen driver; a shape needs a transparent window" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    const icon = try testSurface(16, 16, 0xFF00FF00);
    defer icon.destroy();
    try expectError(error.SdlFailed, window.setIcon(icon));
    try expectMessage("not supported");
    try expectError(error.SdlFailed, window.setShape(icon));
    try expectMessage("SDL_WINDOW_TRANSPARENT");

    const clear = try windows.create("shaped", 16, 16, .{ .transparent = true });
    defer clear.destroy();
    try clear.setShape(icon);
    const props = try clear.getProperties();
    try expect(props.get(.SDL_PROP_WINDOW_SHAPE_POINTER, null) != null);
    try clear.setShape(null);
    try expectEqual(@as(?*anyopaque, null), props.get(.SDL_PROP_WINDOW_SHAPE_POINTER, null));
}

test "an icon's alternate image with RLE is not the one SDL keeps" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    const icon = try testSurface(16, 16, 0xFF00FF00);
    defer icon.destroy();
    const large = try testSurface(32, 32, 0xFF00FF00);
    defer large.destroy();
    try icon.addAlternateImage(large);
    const shared = large.toRaw().refcount;
    // The driver refuses the icon that SDL has converted and kept.
    try expectError(error.SdlFailed, window.setIcon(icon));
    try expectMessage("not supported");
    try expectEqual(shared + 1, large.toRaw().refcount);

    try large.setRle(true);
    try expectError(error.SdlFailed, window.setIcon(icon));
    try expectMessage("not supported");
    try expectEqual(shared, large.toRaw().refcount);
    try expect(large.hasRle());
}

const Areas = struct {
    calls: u32 = 0,
    window: ?*Window = null,

    pub fn hitTest(self: *Areas, window: ?*Window, area: ?*const c.rect.SDL_Point) video.HitTestResult {
        self.calls += 1;
        self.window = window;
        return if (area.?.y < 20) .draggable else .normal;
    }
};

test "a hit test's handler takes the window as a *Window; the offscreen driver refuses it" {
    try headless.setUp();
    const window = try start(.{ .borderless = true });
    defer finish(window);
    const baseline = callback.live();
    var areas: Areas = .{};
    try expectError(error.SdlFailed, window.setHitTest(&areas));
    try expectEqual(baseline, callback.live());

    // The thunk SDL would call, called as SDL calls it.
    const token = callback.stored(c.video.SDL_HitTest, "hitTest", &areas);
    const top: c.rect.SDL_Point = .{ .x = 5, .y = 5 };
    const body: c.rect.SDL_Point = .{ .x = 5, .y = 50 };
    try expectEqual(c.video.SDL_HITTEST_DRAGGABLE, token.function(window.toRaw(), &top, token.userdata));
    try expectEqual(c.video.SDL_HITTEST_NORMAL, token.function(window.toRaw(), &body, token.userdata));
    try expectEqual(@as(u32, 2), areas.calls);
    try expectEqual(@as(?*Window, window), areas.window);
}

test "a window no SDL call created fails each call with SDL's message" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(stop);
    const window = invalidWindow();
    try expectError(error.SdlFailed, window.getSize());
    try expectMessage("Invalid window");
    try expectError(error.SdlFailed, window.getSizeInPixels());
    try expectError(error.SdlFailed, window.getId());
    try expectError(error.SdlFailed, window.getPixelDensity());
    try expectError(error.SdlFailed, window.getDisplayScale());
    try expectError(error.SdlFailed, window.getProperties());
    try expectError(error.SdlFailed, window.getOpacity());
    try expectError(error.SdlFailed, window.getProgressState());
    try expectError(error.SdlFailed, window.getProgressValue());
    try expectError(error.SdlFailed, window.getPixelFormat());
    try expectError(error.SdlFailed, window.getDisplay());
    try expectError(error.SdlFailed, window.getPosition());
    try expectError(error.SdlFailed, window.getSurface());
    try expectError(error.SdlFailed, window.sync());
    try expectError(error.SdlFailed, window.show());
    try expectError(error.SdlFailed, window.updateSurfaceRects(&.{}));
    try expectEqual(video.WindowFlags{}, window.getFlags());
    try expectEqualStrings("", window.getTitle());
    try expectEqual(@as(?*Window, null), window.getParent());
    try expect(!window.hasSurface());
}

const FrameReads = struct {
    window: *Window,
    size: video.Size = .{ .w = 0, .h = 0 },
    scale: f32 = 0,
    flags: video.WindowFlags = .{},

    pub fn run(self: *FrameReads) !void {
        self.size = try self.window.getSize();
        self.scale = try self.window.getDisplayScale();
        self.flags = self.window.getFlags();
    }
};

test "the per-frame reads of size, display scale and flags allocate nothing" {
    try headless.setUp();
    const window = try start(.{});
    defer finish(window);
    var reads: FrameReads = .{ .window = window };
    try allocation.expectNone(&reads);
    try expectEqual(video.Size{ .w = 320, .h = 240 }, reads.size);
    try expectEqual(@as(f32, 1), reads.scale);
}

const PixelReads = struct {
    window: *Window,
    pixels: video.Size = .{ .w = 0, .h = 0 },
    density: f32 = 0,

    pub fn run(self: *PixelReads) !void {
        self.pixels = try self.window.getSizeInPixels();
        self.density = try self.window.getPixelDensity();
    }
};

test "the size in pixels and pixel density allocate on the offscreen driver, as on every driver without its own pixel size" {
    try headless.setUp();
    // SDL works the pixel size out from the window's display, and finding
    // the display sets a window property on every call (SDL_video.c:1791,
    // SDL_GetDisplayForWindow): two allocations. Cocoa, Windows, Wayland,
    // UIKit and Emscripten report the pixel size themselves and skip it.
    // Should SDL stop allocating, this test fails, and the per-frame
    // claim in Window.getSizeInPixels can widen.
    const window = try start(.{});
    defer finish(window);
    var reads: PixelReads = .{ .window = window };
    try expectError(error.Allocated, allocation.expectNone(&reads));
    try expectEqual(video.Size{ .w = 320, .h = 240 }, reads.pixels);
    try expectEqual(@as(f32, 1), reads.density);
}
