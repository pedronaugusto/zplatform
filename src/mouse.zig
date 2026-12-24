//! Mice, the mouse's state, relative mode and cursors (`SDL_mouse.h`).
//!
//! SDL reports every mouse as one pointer, in `getState`, and each mouse
//! by its `Id` in the events (`events.MouseMotionEvent`,
//! `events.MouseButtonEvent`, `events.MouseWheelEvent`). Touch and pen
//! input also move the pointer, from the IDs `touch.touch_mouse_id` and
//! `pen.pen_mouse_id`, unless their hints turn that off.
//!
//! SDL starts the mouse with video. Every function here belongs on the
//! main thread, and checks it in safe builds. A function that needs video
//! running fails, or reports nothing, without it.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const memory = @import("memory.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const thread_class = @import("thread/class.zig");
const timer = @import("timer.zig");
const unlocked = @import("surface/unlocked.zig");
const video = @import("video.zig");
const Surface = @import("surface.zig").Surface;

const Error = err.Error;
const Window = video.Window;

/// A mouse's ID, as SDL's `SDL_MouseID`. It names one mouse from when SDL
/// reports it added (`SDL_EVENT_MOUSE_ADDED`) until it is removed. 0 stands
/// for no particular mouse: an event SDL could not trace to one, or one the
/// app pushed. `touch.touch_mouse_id` and `pen.pen_mouse_id` are the IDs
/// SDL gives the pointer events it makes from touch and pen input.
pub const Id = enum(c.mouse.SDL_MouseID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.mouse.SDL_MouseID;

    /// The mouse's name, or "" when it has none. Fails for an ID that names
    /// no mouse. Call it on the main thread.
    ///
    /// The string is SDL's. It stays valid until the mouse is removed, or
    /// video quits.
    pub fn getName(self: Id) Error![:0]const u8 {
        thread_class.main();
        return std.mem.span(try err.nonNull(c.mouse.SDL_GetMouseNameForID(@backingInt(self))));
    }
};

/// The mouse buttons, as SDL's `SDL_BUTTON_*` numbers: the value of
/// `events.MouseButtonEvent.button`. A mouse with more buttons reports
/// numbers past `x2`, so the enum is open.
pub const Button = enum(c_int) {
    /// The left button.
    left = c.mouse.SDL_BUTTON_LEFT,
    /// The middle button, often the wheel.
    middle = c.mouse.SDL_BUTTON_MIDDLE,
    /// The right button.
    right = c.mouse.SDL_BUTTON_RIGHT,
    /// The first side button, often "back".
    x1 = c.mouse.SDL_BUTTON_X1,
    /// The second side button, often "forward".
    x2 = c.mouse.SDL_BUTTON_X2,
    _,

    /// The type of SDL's `SDL_BUTTON_*` constants, which this one mirrors
    /// value for value.
    pub const Raw = c_int;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_BUTTON_";
};

/// Which mouse buttons are held, as SDL's `SDL_MouseButtonFlags`: bit
/// `n - 1` for button `n`. The fields are named for SDL's constants
/// (`SDL_BUTTON_LMASK` is `lmask`); `isPressed` takes a `Button`,
/// including one past `x2`.
pub const ButtonFlags = packed struct(c.mouse.SDL_MouseButtonFlags) {
    /// The left button.
    lmask: bool = false,
    /// The middle button.
    mmask: bool = false,
    /// The right button.
    rmask: bool = false,
    /// The first side button.
    x1mask: bool = false,
    /// The second side button.
    x2mask: bool = false,
    /// The buttons past `x2`, one bit each, which SDL names no constant for.
    reserved_5_31: u27 = 0,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.mouse.SDL_MouseButtonFlags;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_BUTTON_";

    /// Whether `button` is held. False for a number past the 32 bits SDL
    /// keeps, or below 1.
    pub fn isPressed(self: ButtonFlags, button: Button) bool {
        const number = @backingInt(button);
        if (number < 1) return false;
        const bit = std.math.cast(u5, number - 1) orelse return false;
        return (@backingInt(self) >> bit) & 1 != 0;
    }
};

/// Which way the wheel scrolls, as SDL's `SDL_MouseWheelDirection`.
pub const WheelDirection = enum(c.mouse.SDL_MouseWheelDirection) {
    /// As the platform's default.
    normal = c.mouse.SDL_MOUSEWHEEL_NORMAL,
    /// Reversed ("natural" scrolling). Multiply the event's amounts by -1
    /// to undo it.
    flipped = c.mouse.SDL_MOUSEWHEEL_FLIPPED,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.mouse.SDL_MouseWheelDirection;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_MOUSEWHEEL_";
};

/// The platform's own cursors, as SDL's `SDL_SystemCursor`. SDL's
/// `SDL_SYSTEM_CURSOR_COUNT` counts them and names none: it is `count`
/// here, not a field.
pub const SystemCursor = enum(c.mouse.SDL_SystemCursor) {
    /// The default cursor, usually an arrow.
    default = c.mouse.SDL_SYSTEM_CURSOR_DEFAULT,
    /// Text selection, usually an I-beam.
    text = c.mouse.SDL_SYSTEM_CURSOR_TEXT,
    /// Busy, with no input taken: an hourglass or watch.
    wait = c.mouse.SDL_SYSTEM_CURSOR_WAIT,
    /// A crosshair.
    crosshair = c.mouse.SDL_SYSTEM_CURSOR_CROSSHAIR,
    /// Busy, with input taken: an arrow with an hourglass.
    progress = c.mouse.SDL_SYSTEM_CURSOR_PROGRESS,
    /// A double arrow pointing up-left and down-right.
    nwse_resize = c.mouse.SDL_SYSTEM_CURSOR_NWSE_RESIZE,
    /// A double arrow pointing up-right and down-left.
    nesw_resize = c.mouse.SDL_SYSTEM_CURSOR_NESW_RESIZE,
    /// A double arrow pointing left and right.
    ew_resize = c.mouse.SDL_SYSTEM_CURSOR_EW_RESIZE,
    /// A double arrow pointing up and down.
    ns_resize = c.mouse.SDL_SYSTEM_CURSOR_NS_RESIZE,
    /// A four-pointed arrow, for moving.
    move = c.mouse.SDL_SYSTEM_CURSOR_MOVE,
    /// A slashed circle or crossbones.
    not_allowed = c.mouse.SDL_SYSTEM_CURSOR_NOT_ALLOWED,
    /// A pointing hand, for links.
    pointer = c.mouse.SDL_SYSTEM_CURSOR_POINTER,
    /// Resizing from the top-left corner.
    nw_resize = c.mouse.SDL_SYSTEM_CURSOR_NW_RESIZE,
    /// Resizing from the top edge.
    n_resize = c.mouse.SDL_SYSTEM_CURSOR_N_RESIZE,
    /// Resizing from the top-right corner.
    ne_resize = c.mouse.SDL_SYSTEM_CURSOR_NE_RESIZE,
    /// Resizing from the right edge.
    e_resize = c.mouse.SDL_SYSTEM_CURSOR_E_RESIZE,
    /// Resizing from the bottom-right corner.
    se_resize = c.mouse.SDL_SYSTEM_CURSOR_SE_RESIZE,
    /// Resizing from the bottom edge.
    s_resize = c.mouse.SDL_SYSTEM_CURSOR_S_RESIZE,
    /// Resizing from the bottom-left corner.
    sw_resize = c.mouse.SDL_SYSTEM_CURSOR_SW_RESIZE,
    /// Resizing from the left edge.
    w_resize = c.mouse.SDL_SYSTEM_CURSOR_W_RESIZE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.mouse.SDL_SystemCursor;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_SYSTEM_CURSOR_";
    /// SDL's constants with the prefix and no field here: a count, which
    /// names no cursor.
    pub const raw_omitted = .{"SDL_SYSTEM_CURSOR_COUNT"};

    /// The number of system cursors.
    pub const count: usize = c.mouse.SDL_SYSTEM_CURSOR_COUNT;
};

/// One frame of an animated cursor, as SDL's `SDL_CursorFrameInfo`.
pub const CursorFrameInfo = extern struct {
    /// The frame's image. Every frame has the first frame's size.
    surface: *Surface,
    /// How long the frame shows. 0 shows it for good, which suits only the
    /// last frame.
    duration: timer.Milliseconds,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.mouse.SDL_CursorFrameInfo;
};

/// A cursor, as SDL's `SDL_Cursor`. The caller that creates one owns it:
/// free it with `destroy`, on the main thread. Video quitting frees every
/// cursor, after which none may be used.
pub const Cursor = opaque {
    /// SDL's type, which a `*Cursor` is a pointer to.
    pub const Raw = c.mouse.SDL_Cursor;

    /// The cursor SDL's pointer stands for.
    pub fn fromRaw(raw: *c.mouse.SDL_Cursor) *Cursor {
        return mirror.cast(*Cursor, raw);
    }

    /// The cursor SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.mouse.SDL_Cursor) ?*Cursor {
        return if (raw) |cursor| fromRaw(cursor) else null;
    }

    /// SDL's pointer for the cursor.
    pub fn toRaw(self: *Cursor) *c.mouse.SDL_Cursor {
        return mirror.cast(*c.mouse.SDL_Cursor, self);
    }

    /// Frees the cursor. If it is the active one, the default cursor takes
    /// its place. The default cursor is SDL's, and SDL ignores a call to
    /// destroy it. Call it on the main thread.
    pub fn destroy(self: *Cursor) void {
        thread_class.main();
        c.mouse.SDL_DestroyCursor(self.toRaw());
    }
};

/// The bytes each of `createCursor`'s bitmaps holds for a `width` by
/// `height` cursor: one bit a pixel, each row rounded up to whole bytes.
/// Zero for a size SDL refuses, null when the size overflows.
pub fn bitmapSize(width: c_int, height: c_int) ?usize {
    if (width <= 0 or height <= 0) return 0;
    const w = aegis.int.cast(usize, width) catch return null;
    const h = aegis.int.cast(usize, height) catch return null;
    return std.math.mul(usize, (w + 7) / 8, h) catch null;
}

/// A black and white cursor of `width` by `height` pixels, from two
/// bitmaps of one bit a pixel, high bit first, each row rounded up to
/// whole bytes (`bitmapSize`):
///
/// | data | mask | pixel |
/// |------|------|-------|
/// | 0 | 1 | white |
/// | 1 | 1 | black |
/// | 0 | 0 | transparent |
/// | 1 | 0 | inverted where the platform can, else black |
///
/// SDL rounds `width` up to a multiple of 8. (`hot_x`, `hot_y`) is the
/// pixel the pointer's position names, which must lie inside. SDL copies
/// the bitmaps. The caller owns the cursor: free it with `destroy`. Both
/// bitmaps must hold `bitmapSize(width, height)` bytes; shorter ones stop
/// the program, in every build. Call it on the main thread.
pub fn createCursor(data: []const u8, mask: []const u8, width: c_int, height: c_int, hot_x: c_int, hot_y: c_int) (Error || err.TooLong)!*Cursor {
    thread_class.main();
    const size = bitmapSize(width, height) orelse return error.TooLong;
    aegis.assert.invariant(data.len >= size and mask.len >= size, "zplatform.mouse.createCursor: a bitmap is shorter than bitmapSize(width, height)");
    return .fromRaw(try err.nonNull(c.mouse.SDL_CreateCursor(data.ptr, mask.ptr, width, height, hot_x, hot_y)));
}

/// A cursor from a color image. The surface stays the caller's, and may be
/// destroyed after the call. Its `SDL_PROP_SURFACE_HOTSPOT_X_NUMBER` and
/// `SDL_PROP_SURFACE_HOTSPOT_Y_NUMBER` properties, when set, take the place
/// of `hot_x` and `hot_y`; the hot spot must lie inside. Alternate images
/// added with `Surface.addAlternateImage` serve high-density displays.
///
/// An image with RLE on (`Surface.setRle`) is copied, since SDL reads the
/// pixels without locking the surface (UPSTREAM.md). Windows keeps any other
/// image itself, and reads it when the cursor is first shown and again at
/// another display scale: while the cursor lives, do not turn RLE on for it,
/// and a change to its pixels may show.
///
/// The caller owns the cursor: free it with `destroy`. Call it on the main
/// thread.
pub fn createColorCursor(surface: *Surface, hot_x: c_int, hot_y: c_int) Error!*Cursor {
    thread_class.main();
    const copy = try unlocked.copyOf(surface);
    defer if (copy) |made| made.destroy();
    const image = copy orelse surface;
    return .fromRaw(try err.nonNull(c.mouse.SDL_CreateColorCursor(image.toRaw(), hot_x, hot_y)));
}

/// An animated cursor from `frames`, each the first frame's size, shown in
/// turn and repeated. The hot spot works as in `createColorCursor`, read
/// from the first frame. One frame makes a color cursor. Where the
/// platform has no animated cursors, SDL animates it itself, as it pumps
/// events. The frames' surfaces are read, copied and kept as
/// `createColorCursor` says. `frames` is mutable only because SDL's
/// parameter is, and nothing is written to it. The caller owns the cursor:
/// free it with `destroy`. Fails for no frames, and with `error.TooLong`
/// for more than an `int` counts. Call it on the main thread.
pub fn createAnimatedCursor(frames: []CursorFrameInfo, hot_x: c_int, hot_y: c_int) (Error || err.TooLong)!*Cursor {
    thread_class.main();
    // SDL reads the first frame before it looks at the count (UPSTREAM.md).
    if (frames.len == 0) {
        err.setError("an animated cursor needs a frame", .{});
        return error.SdlFailed;
    }
    const count = aegis.int.cast(c_int, frames.len) catch return error.TooLong;
    const copies = try unlockedFrames(frames);
    defer if (copies) |made| destroyFrames(made, frames);
    const raw = mirror.cast([]c.mouse.SDL_CursorFrameInfo, copies orelse frames);
    return .fromRaw(try err.nonNull(c.mouse.SDL_CreateAnimatedCursor(raw.ptr, count, hot_x, hot_y)));
}

/// `frames` with a copy in place of each surface SDL must not be given as it
/// is, or null when there is none. End it with `destroyFrames`.
fn unlockedFrames(frames: []const CursorFrameInfo) Error!?[]CursorFrameInfo {
    var copies: ?[]CursorFrameInfo = null;
    errdefer if (copies) |made| destroyFrames(made, frames);
    for (frames, 0..) |frame, index| {
        const copy = try unlocked.copyOf(frame.surface) orelse continue;
        errdefer copy.destroy();
        const made = copies orelse (memory.allocator.dupe(CursorFrameInfo, frames) catch {
            err.outOfMemory();
            return error.SdlFailed;
        });
        copies = made;
        made[index].surface = copy;
    }
    return copies;
}

/// Ends what `unlockedFrames` made of `frames`: the copies, and their list.
fn destroyFrames(copies: []CursorFrameInfo, frames: []const CursorFrameInfo) void {
    for (copies, frames) |copy, frame| {
        if (copy.surface != frame.surface) copy.surface.destroy();
    }
    memory.allocator.free(copies);
}

/// One of the platform's own cursors. Fails where the video driver has
/// none (the offscreen and dummy drivers). The caller owns the cursor:
/// free it with `destroy`. Call it on the main thread.
pub fn createSystemCursor(id: SystemCursor) Error!*Cursor {
    thread_class.main();
    return .fromRaw(try err.nonNull(c.mouse.SDL_CreateSystemCursor(@backingInt(id))));
}

/// Makes `cursor` the active cursor, shown while the pointer is over one
/// of the app's windows. Null shows the active cursor again, which is
/// what a cursor that was drawn over needs. The cursor stays the caller's.
/// Fails for a cursor video's mouse did not create. Call it on the main
/// thread.
pub fn setCursor(cursor: ?*Cursor) Error!void {
    thread_class.main();
    return err.ok(c.mouse.SDL_SetCursor(if (cursor) |active| active.toRaw() else null));
}

/// The active cursor, or null before video's mouse has one. This is a
/// lookup: whoever created the cursor destroys it. Call it on the main
/// thread.
pub fn getCursor() ?*Cursor {
    thread_class.main();
    return .fromRawOptional(c.mouse.SDL_GetCursor());
}

/// The default cursor, or null when video's mouse has none. It is SDL's:
/// destroying it does nothing. Call it on the main thread.
pub fn getDefaultCursor() ?*Cursor {
    thread_class.main();
    return .fromRawOptional(c.mouse.SDL_GetDefaultCursor());
}

/// Shows the cursor. Call it on the main thread.
pub fn showCursor() Error!void {
    thread_class.main();
    return err.ok(c.mouse.SDL_ShowCursor());
}

/// Hides the cursor. Call it on the main thread.
pub fn hideCursor() Error!void {
    thread_class.main();
    return err.ok(c.mouse.SDL_HideCursor());
}

/// Whether the cursor shows. Call it on the main thread.
pub fn cursorVisible() bool {
    thread_class.main();
    return c.mouse.SDL_CursorVisible();
}

/// Whether a mouse is connected. Call it on the main thread.
pub fn has() bool {
    thread_class.main();
    return c.mouse.SDL_HasMouse();
}

/// The mice connected now. Some platforms report mice by their real
/// hardware; others report one mouse for all of them, and a touch screen
/// or pen may appear as one. Free the list with `deinit`. Call it on the
/// main thread.
pub fn getMice() Error!ownership.Owned([]const Id) {
    thread_class.main();
    var count: c_int = 0;
    const array = try err.nonNull(c.mouse.SDL_GetMice(&count));
    return .adopt(ownership.idSlice(Id, array, count));
}

/// The window with the mouse focus, or null for none. This is a lookup:
/// whoever created the window destroys it. Call it on the main thread.
pub fn getFocus() ?*Window {
    thread_class.main();
    return Window.fromRawOptional(c.mouse.SDL_GetMouseFocus());
}

/// The buttons held and the pointer's position, as one of the state
/// functions reads them.
pub const State = struct {
    /// The buttons held.
    buttons: ButtonFlags,
    /// The position, or the motion, on x.
    x: f32,
    /// The position, or the motion, on y.
    y: f32,
};

/// The buttons held and the pointer's position relative to the focus
/// window, as SDL last read them from its events: cached, with no call to
/// the platform and no lock. Call it on the main thread.
pub fn getState() State {
    thread_class.main();
    var state: State = .{ .buttons = .{}, .x = 0, .y = 0 };
    state.buttons = @fromBackingInt(c.mouse.SDL_GetMouseState(&state.x, &state.y));
    return state;
}

/// The buttons held and the pointer's position on the desktop, asked of
/// the platform now, which sees the mouse outside the app's windows too.
/// It costs a call to the platform; `getState` is the one for each frame.
/// Where the platform cannot answer, it is `getState`'s answer. Call it on
/// the main thread.
pub fn getGlobalState() State {
    thread_class.main();
    var state: State = .{ .buttons = .{}, .x = 0, .y = 0 };
    state.buttons = @fromBackingInt(c.mouse.SDL_GetGlobalMouseState(&state.x, &state.y));
    return state;
}

/// The buttons held and the motion since the last call: SDL adds up every
/// motion event, and this call reads and clears the sum. Call it on the
/// main thread.
pub fn getRelativeState() State {
    thread_class.main();
    var state: State = .{ .buttons = .{}, .x = 0, .y = 0 };
    state.buttons = @fromBackingInt(c.mouse.SDL_GetRelativeMouseState(&state.x, &state.y));
    return state;
}

/// Moves the pointer to (`x`, `y`) in `window`, or in the focus window for
/// null. SDL sends a motion event for it, though some platforms drop the
/// event when the window is not in front. With no focus window it does
/// nothing. Call it on the main thread.
pub fn warpInWindow(window: ?*Window, x: f32, y: f32) void {
    thread_class.main();
    c.mouse.SDL_WarpMouseInWindow(if (window) |w| w.toRaw() else null, x, y);
}

/// Moves the pointer to (`x`, `y`) on the desktop. Fails where the
/// platform cannot (Wayland, the web, the offscreen and dummy drivers).
/// Call it on the main thread.
pub fn warpGlobal(x: f32, y: f32) Error!void {
    thread_class.main();
    return err.ok(c.mouse.SDL_WarpMouseGlobal(x, y));
}

/// Turns relative mode on or off for `window`. While it is on and the
/// window has the keyboard focus, SDL hides the cursor, holds the pointer
/// inside the window, and reports motion without the pointer's limits.
/// Fails where the video driver has no relative mode. Call it on the main
/// thread.
pub fn setWindowRelativeMode(window: *Window, enabled: bool) Error!void {
    thread_class.main();
    return err.ok(c.mouse.SDL_SetWindowRelativeMouseMode(window.toRaw(), enabled));
}

/// Whether relative mode is on for `window`. False for a window SDL does
/// not know. Call it on the main thread.
pub fn getWindowRelativeMode(window: *Window) bool {
    thread_class.main();
    return c.mouse.SDL_GetWindowRelativeMouseMode(window.toRaw());
}

/// Captures the mouse, or ends the capture: while captured, the window with
/// the keyboard focus gets mouse events even with the pointer outside it,
/// as when dragging. SDL captures on its own while a button is held, so
/// most apps never call this. Fails with no focus window, and where the
/// video driver cannot capture (the offscreen and dummy drivers). Call it
/// on the main thread.
pub fn capture(enabled: bool) Error!void {
    thread_class.main();
    return err.ok(c.mouse.SDL_CaptureMouse(enabled));
}

/// A motion transform set with `setRelativeTransform`. `remove` clears it.
pub const Transform = struct {
    /// The pair SDL holds.
    token: callback.Token(c.mouse.SDL_MouseMotionTransformCallback),

    /// Clears the transform. Fails while relative mode is on, as SDL
    /// refuses then; the transform then stays set and `remove` may be
    /// called again once relative mode is off. Once it succeeds SDL makes
    /// no further call to the context. Call it on the main thread.
    pub fn remove(self: Transform) Error!void {
        thread_class.main();
        aegis.assert.invariant(
            transform_set != null and transform_set.? == self.token.userdata,
            "zplatform.mouse: a transform was removed that is not the one set",
        );
        try err.ok(c.mouse.SDL_SetRelativeMouseTransform(null, null));
        transform_set = null;
        self.token.release();
    }
};

/// The userdata of the transform set through `setRelativeTransform`, or
/// null for none. SDL has no getter for its slot; the wrapper keeps this
/// one, on the main thread, to refuse a second transform that would leave
/// the first one's registration dangling.
var transform_set: ?*anyopaque = null;

/// Hands each relative motion SDL reads in relative mode to
/// `context.transform(timestamp, window, mouse, x, y)`, which may change
/// the motion before SDL applies its scaling and sends the event, until
/// the returned `Transform` is removed.
///
/// `context` points to a value whose type has
/// `pub fn transform(self, timestamp: timer.Ticks, window: ?*video.Window, mouse: Id, x: *f32, y: *f32) void`.
/// It runs on the thread pumping events, the main thread, while SDL
/// processes the platform's input. `context` must stay valid until the
/// transform is removed.
///
/// SDL keeps one transform. Setting one while another set here is still
/// set stops the program, in every build: remove the first. Fails while
/// relative mode is on, and while video is not running: SDL forgets the
/// transform when video starts, and when it stops. A `Transform` still held
/// when video stops is called no more, and has to be removed all the same.
/// Call it on the main thread.
pub fn setRelativeTransform(context: anytype) Error!Transform {
    thread_class.main();
    aegis.assert.invariant(transform_set == null, "zplatform.mouse: a transform is already set; remove it first");
    if (c.init.SDL_WasInit(c.init.SDL_INIT_VIDEO) == 0) {
        err.setError("a mouse transform needs video running", .{});
        return error.SdlFailed;
    }
    const adapter = callback.view(TransformAdapter(@TypeOf(context)), context);
    const pending = callback.stored(c.mouse.SDL_MouseMotionTransformCallback, "transform", adapter);
    try err.ok(c.mouse.SDL_SetRelativeMouseTransform(pending.function, pending.userdata));
    transform_set = pending.userdata;
    return .{ .token = pending.commit() };
}

/// SDL's view of a `setRelativeTransform` context: SDL's motion
/// out-parameters, never null, handed on as plain pointers.
fn TransformAdapter(comptime Context: type) type {
    return opaque {
        const Self = @This();

        /// SDL's transform callback.
        pub fn transform(self: *Self, timestamp: timer.Ticks, window: ?*Window, mouse: Id, x: ?*f32, y: ?*f32) void {
            const context = callback.contextOf(Context, self);
            context.transform(timestamp, window, mouse, x orelse return, y orelse return);
        }
    };
}
