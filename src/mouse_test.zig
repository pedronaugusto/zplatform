const std = @import("std");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const init = @import("init.zig");
const mouse = @import("mouse.zig");
const timer = @import("timer.zig");
const video = @import("video.zig");
const headless = @import("testing/headless.zig");
const windows = @import("testing/windows.zig");
const Surface = @import("surface.zig").Surface;

const Window = video.Window;
const MouseButtonFlags = mouse.ButtonFlags;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const stop: init.InitFlags = .{ .video = true };

/// Starts video and opens a window; `finish` closes it and stops video.
fn start() !*Window {
    try headless.setUp();
    try init.init(stop);
    errdefer init.quitSubSystem(stop);
    return windows.create("zplatform mouse test", 160, 120, .{});
}

fn finish(window: *Window) void {
    window.destroy();
    init.quitSubSystem(stop);
}

/// A window no SDL call created; SDL refuses it without reading through it.
fn invalidWindow() *Window {
    // safe: a pointer SDL looks up and never reads through; no window lives there.
    return @ptrFromInt(@alignOf(usize));
}

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    try expect(std.mem.find(u8, err.lastError(), needle) != null);
}

test "button flags are SDL's bits, and isPressed reads any button's" {
    try headless.setUp();
    const pairs = [_]struct { MouseButtonFlags, c.mouse.SDL_MouseButtonFlags }{
        .{ .{ .lmask = true }, c.mouse.SDL_BUTTON_LMASK },
        .{ .{ .mmask = true }, c.mouse.SDL_BUTTON_MMASK },
        .{ .{ .rmask = true }, c.mouse.SDL_BUTTON_RMASK },
        .{ .{ .x1mask = true }, c.mouse.SDL_BUTTON_X1MASK },
        .{ .{ .x2mask = true }, c.mouse.SDL_BUTTON_X2MASK },
    };
    for (pairs) |pair| try expectEqual(pair[1], @backingInt(pair[0]));
    const held: MouseButtonFlags = .{ .rmask = true, .reserved_5_31 = 1 };
    try expect(held.isPressed(.right));
    try expect(!held.isPressed(.left));
    try expect(held.isPressed(@fromBackingInt(6)));
    try expect(!held.isPressed(@fromBackingInt(0)));
    try expect(!held.isPressed(@fromBackingInt(33)));
    try expect(!held.isPressed(@fromBackingInt(-4)));
    try expectEqual(@as(c_uint, c.mouse.SDL_BUTTON_X2MASK), c.mouse.SDL_BUTTON_MASK(@backingInt(mouse.Button.x2)));
}

test "mice list and name only the mice SDL knows, and the state reads back" {
    try headless.setUp();
    const window = try start();
    defer finish(window);
    _ = mouse.has();
    const list = try mouse.getMice();
    defer list.deinit();
    for (list.items) |id| _ = try id.getName();
    try expectError(error.SdlFailed, @as(mouse.Id, @fromBackingInt(0x1234)).getName());
    try expectMessage("not found");
    const touch = @import("touch.zig");
    _ = try touch.touch_mouse_id.getName();
    _ = try @import("pen.zig").pen_mouse_id.getName();
    _ = mouse.getFocus();

    const state = mouse.getState();
    _ = state.buttons;
    _ = mouse.getGlobalState();
    _ = mouse.getRelativeState();
    const again = mouse.getRelativeState();
    try expectEqual(@as(f32, 0), again.x);
    try expectEqual(@as(f32, 0), again.y);
}

test "warping in a window moves SDL's pointer; the driver can neither warp globally nor capture" {
    try headless.setUp();
    const window = try start();
    defer finish(window);
    mouse.warpInWindow(window, 12, 34);
    mouse.warpInWindow(null, 1, 1);
    try expectError(error.SdlFailed, mouse.warpGlobal(5, 5));
    try expectError(error.SdlFailed, mouse.capture(true));
    try expectError(error.SdlFailed, mouse.capture(false));
}

test "relative mode reads back per window, and fails on a window SDL does not know" {
    try headless.setUp();
    const window = try start();
    defer finish(window);
    // The offscreen driver has no relative mode, so SDL refuses it for the
    // window with the focus and keeps it off.
    try expect(!mouse.getWindowRelativeMode(window));
    if (mouse.setWindowRelativeMode(window, true)) |_| {
        try expect(mouse.getWindowRelativeMode(window));
    } else |failure| {
        try expectEqual(error.SdlFailed, failure);
        try expect(!mouse.getWindowRelativeMode(window));
    }
    try mouse.setWindowRelativeMode(window, false);
    try expect(!mouse.getWindowRelativeMode(window));
    try expectError(error.SdlFailed, mouse.setWindowRelativeMode(invalidWindow(), true));
    try expectMessage("Invalid window");
    try expect(!mouse.getWindowRelativeMode(invalidWindow()));
}

test "a bitmap cursor is made, made active and destroyed, and checks its bitmaps' size" {
    try headless.setUp();
    const window = try start();
    defer finish(window);
    try expectEqual(@as(?usize, 2 * 3), mouse.bitmapSize(9, 3));
    try expectEqual(@as(?usize, 0), mouse.bitmapSize(0, 3));
    try expectEqual(@as(?usize, 0), mouse.bitmapSize(8, -1));
    const data: [16 * 16 / 8]u8 = @splat(0xf0);
    const mask: [16 * 16 / 8]u8 = @splat(0xff);
    const cursor = try mouse.createCursor(&data, &mask, 16, 16, 0, 0);
    defer cursor.destroy();
    try mouse.setCursor(cursor);
    try expectEqual(cursor, mouse.getCursor().?);
    try mouse.setCursor(null);
    try expectError(error.SdlFailed, mouse.createCursor(&data, &mask, 16, 16, 16, 0));
    try expectMessage("hot spot");
}

test "a color cursor comes from a surface, and an animated one from frames" {
    try headless.setUp();
    const window = try start();
    defer finish(window);
    const image = try Surface.create(8, 8, .argb8888);
    defer image.destroy();
    const color = try mouse.createColorCursor(image, 1, 1);
    defer color.destroy();
    try expectError(error.SdlFailed, mouse.createColorCursor(image, 8, 0));

    const second = try Surface.create(8, 8, .argb8888);
    defer second.destroy();
    var frames = [_]mouse.CursorFrameInfo{
        .{ .surface = image, .duration = .fromRaw(100) },
        .{ .surface = second, .duration = .fromRaw(0) },
    };
    const animated = try mouse.createAnimatedCursor(&frames, 0, 0);
    defer animated.destroy();
    try mouse.setCursor(animated);
    try expectEqual(animated, mouse.getCursor().?);
    const single = try mouse.createAnimatedCursor(frames[0..1], 0, 0);
    single.destroy();
    // An empty list's pointer is to no frame, and is not read.
    try expectError(error.SdlFailed, mouse.createAnimatedCursor(&.{}, 0, 0));
    try expectMessage("needs a frame");
    try mouse.setCursor(mouse.getDefaultCursor());
}

/// The allocations SDL makes for a cursor from `image`, through the wrapper or
/// asked directly.
fn cursorAllocations(image: *Surface, wrapped: bool) !u64 {
    const before = headless.counts().allocations;
    const cursor = if (wrapped)
        try mouse.createColorCursor(image, 0, 0)
    else
        mouse.Cursor.fromRaw(try err.nonNull(c.mouse.SDL_CreateColorCursor(image.toRaw(), 0, 0)));
    const made = headless.counts().allocations - before;
    cursor.destroy();
    return made;
}

test "SDL is given a copy of an RLE surface for a cursor, and any other as it is" {
    try headless.requireSeam();
    const window = try start();
    defer finish(window);
    const image = try Surface.create(8, 8, .argb8888);
    defer image.destroy();
    // SDL makes the surface's properties once.
    _ = try image.getProperties();
    try expectEqual(try cursorAllocations(image, false), try cursorAllocations(image, true));

    try image.fillRect(null, 0xFFFF0000);
    try image.setColorKey(0);
    try image.setRle(true);
    const dst = try Surface.create(8, 8, .argb8888);
    defer dst.destroy();
    try image.setBlendMode(.none);
    try image.blit(null, dst, null);
    try expect(image.mustLock());
    try expect(try cursorAllocations(image, true) > try cursorAllocations(image, false));
    try expect(image.hasRle());

    // The hot spot on the surface counts, from the copy as well.
    try (try image.getProperties()).setNumber(c.surface.SDL_PROP_SURFACE_HOTSPOT_X_NUMBER, 8);
    try expectError(error.SdlFailed, mouse.createColorCursor(image, 0, 0));
    try expectMessage("hot spot");
    try (try image.getProperties()).setNumber(c.surface.SDL_PROP_SURFACE_HOTSPOT_X_NUMBER, 7);

    // Frames are copied one by one, and the caller's list is not written.
    _ = try dst.getProperties();
    const live = headless.counts().live;
    var frames = [_]mouse.CursorFrameInfo{
        .{ .surface = dst, .duration = .fromRaw(100) },
        .{ .surface = image, .duration = .fromRaw(0) },
    };
    const animated = try mouse.createAnimatedCursor(&frames, 0, 0);
    try expectEqual(dst, frames[0].surface);
    try expectEqual(image, frames[1].surface);
    try expect(image.hasRle());
    animated.destroy();
    try expectEqual(live, headless.counts().live);
}

test "system cursors are refused by the offscreen driver, and a foreign cursor by setCursor" {
    try headless.setUp();
    const window = try start();
    defer finish(window);
    try expectError(error.SdlFailed, mouse.createSystemCursor(.pointer));
    try expectMessage("not currently supported");
    try expectEqual(@as(usize, 20), mouse.SystemCursor.count);
    // safe: a pointer SDL compares with its own cursors and never reads through.
    const foreign: *mouse.Cursor = @ptrFromInt(@alignOf(usize));
    try expectError(error.SdlFailed, mouse.setCursor(foreign));
    try expectMessage("Cursor not associated");
    if (mouse.getDefaultCursor()) |default| default.destroy();
}

test "the cursor hides and shows" {
    try headless.setUp();
    const window = try start();
    defer finish(window);
    try mouse.hideCursor();
    try expect(!mouse.cursorVisible());
    try mouse.showCursor();
    try expect(mouse.cursorVisible());
}

const Doubler = struct {
    calls: usize = 0,

    pub fn transform(self: *Doubler, timestamp: timer.Ticks, window: ?*Window, which: mouse.Id, x: *f32, y: *f32) void {
        _ = timestamp;
        _ = window;
        _ = which;
        self.calls += 1;
        x.* *= 2;
        y.* *= 2;
    }
};

test "a motion transform needs video, which forgets one when it stops" {
    try headless.setUp();
    const baseline = callback.live();
    var doubler: Doubler = .{};
    try expectError(error.SdlFailed, mouse.setRelativeTransform(&doubler));
    try expectMessage("needs video running");
    try expectEqual(baseline, callback.live());

    try init.init(stop);
    const held = held: {
        defer init.quitSubSystem(stop);
        break :held try mouse.setRelativeTransform(&doubler);
    };
    try held.remove();
    try expectEqual(baseline, callback.live());
}

test "a motion transform is set and removed, one at a time" {
    try headless.setUp();
    const window = try start();
    defer finish(window);
    const baseline = callback.live();
    var doubler: Doubler = .{};
    const transform = try mouse.setRelativeTransform(&doubler);
    if (baseline) |count| try expectEqual(count + 1, callback.live().?);
    try transform.remove();
    try expectEqual(baseline, callback.live());
    const again = try mouse.setRelativeTransform(&doubler);
    try again.remove();
    try expectEqual(@as(usize, 0), doubler.calls);
}
