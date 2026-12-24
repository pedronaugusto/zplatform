//! Windows (`SDL_video.h`): the handle, its ID and flags, and every getter
//! and setter SDL has for one.
//!
//! A window is a `*Window`, the same pointer SDL hands out: creation is in
//! `video` (`createWindow`, `createPopupWindow`), and `destroy` ends it.
//! Every method belongs on the main thread and checks that in safe builds.
//!
//! Many changes are requests to the window system, which may apply them
//! later or not at all (a tiling window manager, a fullscreen window). SDL
//! reports what happened as window events; `sync` waits for the requests
//! made so far.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("../c.zig");
const callback = @import("../callback.zig");
const dialog_parent = @import("../dialog/parent.zig");
const err = @import("../error.zig");
const mirror = @import("../mirror.zig");
const ownership = @import("../ownership.zig");
const pixels = @import("../pixels.zig");
const properties = @import("../properties.zig");
const unlocked = @import("../surface/unlocked.zig");
const thread_class = @import("../thread/class.zig");
const display = @import("display.zig");

const Error = err.Error;
const Properties = properties.Properties;
const Point = c.rect.SDL_Point;
const Rect = c.rect.SDL_Rect;
const Surface = @import("../surface.zig").Surface;
const DisplayId = display.DisplayId;
const DisplayMode = display.DisplayMode;

/// A window's ID, as SDL's `SDL_WindowID`. Events name windows by it. SDL
/// never reuses an ID while it runs.
pub const WindowId = enum(c.video.SDL_WindowID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.video.SDL_WindowID;

    /// The window with this ID, or null when there is none (it was
    /// destroyed, or video is not started).
    ///
    /// This is a lookup, not a creation: the window is the one SDL holds,
    /// and whoever created it destroys it.
    pub fn getWindow(self: WindowId) ?*Window {
        thread_class.main();
        return Window.fromRawOptional(c.video.SDL_GetWindowFromID(@backingInt(self)));
    }
};

/// A window's state and the options it was created with, as
/// `SDL_WindowFlags`. Creation takes the options; `getFlags` reports the
/// state, which SDL keeps up to date as window events arrive.
pub const WindowFlags = packed struct(c.video.SDL_WindowFlags) {
    /// Fullscreen, in the display mode `setFullscreenMode` chose.
    fullscreen: bool = false,
    /// Usable with an OpenGL context.
    opengl: bool = false,
    /// Fully covered by other windows, or on another workspace.
    occluded: bool = false,
    /// Not shown.
    hidden: bool = false,
    /// Without a frame.
    borderless: bool = false,
    /// The user can resize it.
    resizable: bool = false,
    /// Minimized.
    minimized: bool = false,
    /// Maximized.
    maximized: bool = false,
    /// It holds the mouse.
    mouse_grabbed: bool = false,
    /// It has the keyboard focus.
    input_focus: bool = false,
    /// It has the mouse focus.
    mouse_focus: bool = false,
    /// It wraps a window SDL did not create.
    external: bool = false,
    /// Modal to its parent.
    modal: bool = false,
    /// Wants a high pixel density back buffer where the system offers one.
    high_pixel_density: bool = false,
    /// It holds the mouse even outside, while a button is down.
    mouse_capture: bool = false,
    /// The mouse moves relative to it, with the cursor hidden.
    mouse_relative_mode: bool = false,
    /// Kept above other windows.
    always_on_top: bool = false,
    /// A utility window, left out of the taskbar and window switcher.
    utility: bool = false,
    /// A tooltip: a popup that never takes focus. Needs a parent.
    tooltip: bool = false,
    /// A popup menu. Needs a parent.
    popup_menu: bool = false,
    /// It holds the keyboard.
    keyboard_grabbed: bool = false,
    /// It fills the web page or document it is in (Emscripten).
    fill_document: bool = false,
    reserved_22_27: u6 = 0,
    /// Usable with a Vulkan surface.
    vulkan: bool = false,
    /// Usable with a Metal view.
    metal: bool = false,
    /// With an alpha channel the system composes.
    transparent: bool = false,
    /// It cannot take the keyboard focus.
    not_focusable: bool = false,
    reserved_32_63: u32 = 0,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.video.SDL_WindowFlags;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_WINDOW_";
};

/// Where a window opens (`video.WindowOptions.position`), or where
/// `Window.setPosition` moves it.
///
/// SDL holds a display's ID here in 16 bits. With an ID past 65535, which SDL
/// gives out only after making that many windows, timers, devices and
/// displays, `any_on` is `any` and `centered_on` is `centered`.
pub const WindowPosition = union(enum) {
    /// At creation, a place on the primary display that SDL or the window
    /// system chooses. `setPosition` leaves the window where it is.
    any,
    /// Centered: at creation on the primary display, in `setPosition` on the
    /// display the window is on.
    centered,
    /// As `any`, on this display: the primary one if it is gone.
    /// `setPosition` leaves the window where it is.
    any_on: DisplayId,
    /// Centered on this display: the primary one if it is gone.
    centered_on: DisplayId,
    /// The top left corner of the client area here, in desktop coordinates.
    at: Point,
};

/// `position` as the two numbers SDL takes for x and y: a point's own, or
/// one of SDL's marks for a place it works out, with the display's ID in the
/// low 16 bits.
pub fn coordinates(position: WindowPosition) Point {
    const mark = switch (position) {
        .any => c.video.SDL_WINDOWPOS_UNDEFINED,
        .centered => c.video.SDL_WINDOWPOS_CENTERED,
        .any_on => |id| c.video.SDL_WINDOWPOS_UNDEFINED_DISPLAY(displayBits(id)),
        .centered_on => |id| c.video.SDL_WINDOWPOS_CENTERED_DISPLAY(displayBits(id)),
        .at => |point| return point,
    };
    const number = aegis.int.cast(c_int, mark) catch aegis.assert.never("SDL's position marks fit an int");
    return .{ .x = number, .y = number };
}

/// A display's ID as a position mark holds it. One that does not fit would
/// change the mark, so it is 0, no display, for which SDL uses its default.
fn displayBits(id: DisplayId) c_uint {
    return aegis.int.cast(u16, @backingInt(id)) catch 0;
}

/// A window's size, in SDL's window coordinates or in pixels, as the
/// function that returns it says.
pub const Size = struct {
    /// The width.
    w: c_int,
    /// The height.
    h: c_int,
};

/// The size of a window's frame on each side, in window coordinates.
pub const Borders = struct {
    /// Above the client area: the title bar, usually.
    top: c_int,
    /// Left of the client area.
    left: c_int,
    /// Below the client area.
    bottom: c_int,
    /// Right of the client area.
    right: c_int,
};

/// The range of width-to-height ratios a window keeps when resized. 0
/// on either side means no limit there.
pub const AspectRatio = struct {
    /// The smallest ratio.
    min: f32,
    /// The largest ratio.
    max: f32,
};

/// How to draw the user's attention to a window.
pub const FlashOperation = enum(c.video.SDL_FlashOperation) {
    /// Stop flashing.
    cancel = c.video.SDL_FLASH_CANCEL,
    /// Flash briefly.
    briefly = c.video.SDL_FLASH_BRIEFLY,
    /// Flash until the window has the focus.
    until_focused = c.video.SDL_FLASH_UNTIL_FOCUSED,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.video.SDL_FlashOperation;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_FLASH_";
};

/// What a window's taskbar entry shows of a task's progress.
pub const ProgressState = enum(c.video.SDL_ProgressState) {
    /// No progress.
    none = c.video.SDL_PROGRESS_STATE_NONE,
    /// Progress of an unknown amount.
    indeterminate = c.video.SDL_PROGRESS_STATE_INDETERMINATE,
    /// Progress at the window's progress value.
    normal = c.video.SDL_PROGRESS_STATE_NORMAL,
    /// Paused progress.
    paused = c.video.SDL_PROGRESS_STATE_PAUSED,
    /// Progress that failed.
    @"error" = c.video.SDL_PROGRESS_STATE_ERROR,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.video.SDL_ProgressState;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_PROGRESS_STATE_";
    /// SDL's constants with the prefix and no field here. `INVALID` is
    /// SDL's failure value, which `getProgressState` returns as an error.
    pub const raw_omitted = .{"SDL_PROGRESS_STATE_INVALID"};
};

/// What a point of a window is, as a hit test answers it: the window
/// system then moves or resizes the window from there.
pub const HitTestResult = enum(c.video.SDL_HitTestResult) {
    /// An ordinary point: the app gets the mouse event.
    normal = c.video.SDL_HITTEST_NORMAL,
    /// A point that drags the window, as a title bar does.
    draggable = c.video.SDL_HITTEST_DRAGGABLE,
    /// The top left corner, which resizes.
    resize_topleft = c.video.SDL_HITTEST_RESIZE_TOPLEFT,
    /// The top edge, which resizes.
    resize_top = c.video.SDL_HITTEST_RESIZE_TOP,
    /// The top right corner, which resizes.
    resize_topright = c.video.SDL_HITTEST_RESIZE_TOPRIGHT,
    /// The right edge, which resizes.
    resize_right = c.video.SDL_HITTEST_RESIZE_RIGHT,
    /// The bottom right corner, which resizes.
    resize_bottomright = c.video.SDL_HITTEST_RESIZE_BOTTOMRIGHT,
    /// The bottom edge, which resizes.
    resize_bottom = c.video.SDL_HITTEST_RESIZE_BOTTOM,
    /// The bottom left corner, which resizes.
    resize_bottomleft = c.video.SDL_HITTEST_RESIZE_BOTTOMLEFT,
    /// The left edge, which resizes.
    resize_left = c.video.SDL_HITTEST_RESIZE_LEFT,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.video.SDL_HitTestResult;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_HITTEST_";
};

/// How a window surface's updates wait for the display: `disabled`,
/// `adaptive`, or every Nth refresh for a positive N
/// (`@fromBackingInt(n)`; 1 is every refresh).
pub const SurfaceVSync = enum(c_int) {
    /// Updates show at once.
    disabled = c.video.SDL_WINDOW_SURFACE_VSYNC_DISABLED,
    /// Updates wait for a refresh unless they are late for it.
    adaptive = c.video.SDL_WINDOW_SURFACE_VSYNC_ADAPTIVE,
    _,

    /// SDL's type, which this one mirrors: the `int` SDL takes, whose
    /// named values are `SDL_WINDOW_SURFACE_VSYNC_*`.
    pub const Raw = c_int;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_WINDOW_SURFACE_VSYNC_";
};

/// A hit test set with `Window.setHitTest`. A window has one: setting
/// another replaces it, and `remove` clears whichever is set, so set and
/// remove them one at a time.
pub const HitTest = struct {
    /// The window tested.
    window: *Window,
    /// The pair SDL holds.
    token: callback.Token(c.video.SDL_HitTest),

    /// Stops testing. SDL makes no further call to the context once it
    /// returns. Remove it before destroying the window.
    pub fn remove(self: HitTest) void {
        thread_class.main();
        // A failure leaves nothing to undo: SDL clears its pair before it
        // asks the window system, and an invalid window holds no pair.
        _ = c.video.SDL_SetWindowHitTest(self.window.toRaw(), null, null);
        self.token.release();
    }
};

/// A window, as SDL's `SDL_Window`. It is the pointer SDL hands out, so it
/// costs nothing to pass either way (`toRaw`, `fromRaw`).
pub const Window = opaque {
    /// SDL's type, which a `*Window` is a pointer to.
    pub const Raw = c.video.SDL_Window;

    /// The window SDL's pointer stands for.
    pub fn fromRaw(raw: *c.video.SDL_Window) *Window {
        return mirror.cast(*Window, raw);
    }

    /// SDL's pointer for the window.
    pub fn toRaw(self: *Window) *c.video.SDL_Window {
        return mirror.cast(*c.video.SDL_Window, self);
    }

    /// The window SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.video.SDL_Window) ?*Window {
        return if (raw) |window| fromRaw(window) else null;
    }

    /// Destroys the window, its children and popups, its surface and its
    /// renderer's textures. The pointer is invalid afterwards, and so is
    /// every pointer to one of its children. The renderer draws no more, and
    /// is still to be destroyed (`render.Renderer.destroy`).
    ///
    /// In every build this stops the program for a window that is the parent
    /// of a file dialog, or has the parent among its children, while SDL may
    /// still use it: until the dialog's `chosen` has returned (on Linux only
    /// inside `chosen`, and inside the `show` function). Destroy it after
    /// that.
    pub fn destroy(self: *Window) void {
        thread_class.main();
        aegis.assert.invariant(!dialog_parent.holds(self.toRaw()), "zplatform.video: Window.destroy was given the parent of a file dialog that is not over, or a window above it");
        c.video.SDL_DestroyWindow(self.toRaw());
    }

    /// The window's ID, which events name it by.
    pub fn getId(self: *Window) Error!WindowId {
        thread_class.main();
        return @fromBackingInt(try err.nonZero(c.video.SDL_GetWindowID(self.toRaw())));
    }

    /// The window's parent, or null when it has none.
    pub fn getParent(self: *Window) ?*Window {
        thread_class.main();
        return fromRawOptional(c.video.SDL_GetWindowParent(self.toRaw()));
    }

    /// The window's properties: SDL's details of it, among them the
    /// window system's own handles, which a renderer outside SDL needs:
    ///
    ///     const props = try window.getProperties();
    ///     const ns_window = props.get(.SDL_PROP_WINDOW_COCOA_WINDOW_POINTER, null);
    ///     const hwnd = props.get(.SDL_PROP_WINDOW_WIN32_HWND_POINTER, null);
    ///     const wl_surface = props.get(.SDL_PROP_WINDOW_WAYLAND_SURFACE_POINTER, null);
    ///     const x11_window = props.get(.SDL_PROP_WINDOW_X11_WINDOW_NUMBER, 0);
    ///
    /// Each handle is set only on its own window system, and lives as long
    /// as the window. The group is destroyed with the window.
    pub fn getProperties(self: *Window) Error!Properties {
        thread_class.main();
        return @fromBackingInt(try err.nonZero(c.video.SDL_GetWindowProperties(self.toRaw())));
    }

    /// The window's state. It allocates nothing, so it suits a frame loop;
    /// like every call on a window, it takes the read lock of SDL's table
    /// of live objects once, unless `SDL_HINT_INVALID_PARAM_CHECKS` is
    /// "1". All bits are clear for an invalid window.
    pub fn getFlags(self: *Window) WindowFlags {
        thread_class.main();
        return @fromBackingInt(c.video.SDL_GetWindowFlags(self.toRaw()));
    }

    /// Sets the window's title. SDL copies it. Fails for a popup, and with
    /// `error.InvalidUtf8`, on every system, for a title that is not UTF-8: the
    /// window keeps the one it has.
    pub fn setTitle(self: *Window, title: [:0]const u8) (Error || err.InvalidUtf8)!void {
        thread_class.main();
        try err.utf8(title);
        return err.ok(c.video.SDL_SetWindowTitle(self.toRaw(), title));
    }

    /// The window's title, empty when it has none.
    ///
    /// The string is SDL's. It stays valid until the title is set again or
    /// the window is destroyed.
    pub fn getTitle(self: *Window) [:0]const u8 {
        thread_class.main();
        return ownership.borrowed(c.video.SDL_GetWindowTitle(self.toRaw())) orelse "";
    }

    /// Sets the window's icon. SDL keeps a converted copy, so `icon` may be
    /// destroyed after the call. A surface with alternate images for other
    /// pixel densities gives the window system each of them; SDL shares those
    /// with `icon` and may read them again when it makes the window anew, so
    /// do not turn RLE on for one while the window lives. One that has it on
    /// already is copied, as is one over the caller's memory
    /// (`Surface.createFrom`). Fails where the window system has no icons for
    /// windows.
    pub fn setIcon(self: *Window, icon: *Surface) Error!void {
        thread_class.main();
        // SDL converts the icon, but reads its alternate images unlocked (UPSTREAM.md).
        const copy = if (icon.hasAlternateImages()) try unlocked.copyOf(icon) else null;
        defer if (copy) |made| made.destroy();
        const image = copy orelse icon;
        return err.ok(c.video.SDL_SetWindowIcon(self.toRaw(), image.toRaw()));
    }

    /// Asks to move the window's top left corner, frame excluded, to
    /// `position`. A fullscreen window moves when it leaves fullscreen. The
    /// move arrives as `SDL_EVENT_WINDOW_MOVED`, perhaps later. Fails where
    /// the window system does not let a program move its windows.
    pub fn setPosition(self: *Window, position: WindowPosition) Error!void {
        thread_class.main();
        const point = coordinates(position);
        return err.ok(c.video.SDL_SetWindowPosition(self.toRaw(), point.x, point.y));
    }

    /// The window's top left corner, frame excluded, in desktop
    /// coordinates.
    pub fn getPosition(self: *Window) Error!Point {
        thread_class.main();
        var point: Point = .{ .x = 0, .y = 0 };
        try err.ok(c.video.SDL_GetWindowPosition(self.toRaw(), &point.x, &point.y));
        return point;
    }

    /// Asks to resize the window's client area to `w` by `h` in window
    /// coordinates. A fullscreen or maximized window resizes when it
    /// leaves that state. The size arrives as `SDL_EVENT_WINDOW_RESIZED`,
    /// perhaps later.
    pub fn setSize(self: *Window, w: c_int, h: c_int) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowSize(self.toRaw(), w, h));
    }

    /// The window's client area in window coordinates. It allocates
    /// nothing, so it suits a frame loop (it takes the object-table lock as
    /// `getFlags` says); the size in pixels is `getSizeInPixels`.
    pub fn getSize(self: *Window) Error!Size {
        thread_class.main();
        var size: Size = .{ .w = 0, .h = 0 };
        try err.ok(c.video.SDL_GetWindowSize(self.toRaw(), &size.w, &size.h));
        return size;
    }

    /// The part of the window, in window coordinates, that no notch,
    /// rounded corner or system bar covers: the whole window where nothing
    /// does.
    pub fn getSafeArea(self: *Window) Error!Rect {
        thread_class.main();
        var rect: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        try err.ok(c.video.SDL_GetWindowSafeArea(self.toRaw(), &rect));
        return rect;
    }

    /// Asks the window to keep its width-to-height ratio between `min`
    /// and `max` when resized; 0 lifts that side's limit. SDL resizes the
    /// window at once to fit.
    pub fn setAspectRatio(self: *Window, min: f32, max: f32) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowAspectRatio(self.toRaw(), min, max));
    }

    /// The ratio range `setAspectRatio` set.
    pub fn getAspectRatio(self: *Window) Error!AspectRatio {
        thread_class.main();
        var ratio: AspectRatio = .{ .min = 0, .max = 0 };
        try err.ok(c.video.SDL_GetWindowAspectRatio(self.toRaw(), &ratio.min, &ratio.max));
        return ratio;
    }

    /// The size of the window's frame on each side. Fails where the window
    /// system does not say, and can fail just after the window is first
    /// shown, before it has a frame.
    pub fn getBordersSize(self: *Window) Error!Borders {
        thread_class.main();
        var borders: Borders = .{ .top = 0, .left = 0, .bottom = 0, .right = 0 };
        try err.ok(c.video.SDL_GetWindowBordersSize(self.toRaw(), &borders.top, &borders.left, &borders.bottom, &borders.right));
        return borders;
    }

    /// The window's client area in pixels: the size to render at.
    ///
    /// Where the driver reports it (Cocoa, Windows, Wayland, UIKit,
    /// Emscripten) it allocates nothing. Elsewhere (X11, KMSDRM, Android,
    /// offscreen) SDL works it out from the window's display, which costs
    /// two allocations per call (see `getDisplay`); a frame loop there
    /// keeps the size from `SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED` instead.
    pub fn getSizeInPixels(self: *Window) Error!Size {
        thread_class.main();
        var size: Size = .{ .w = 0, .h = 0 };
        try err.ok(c.video.SDL_GetWindowSizeInPixels(self.toRaw(), &size.w, &size.h));
        return size;
    }

    /// Sets the smallest client area the window resizes to; 0 lifts that
    /// side's limit. Fails when it exceeds the maximum.
    pub fn setMinimumSize(self: *Window, min_w: c_int, min_h: c_int) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowMinimumSize(self.toRaw(), min_w, min_h));
    }

    /// The smallest client area the window resizes to.
    pub fn getMinimumSize(self: *Window) Error!Size {
        thread_class.main();
        var size: Size = .{ .w = 0, .h = 0 };
        try err.ok(c.video.SDL_GetWindowMinimumSize(self.toRaw(), &size.w, &size.h));
        return size;
    }

    /// Sets the largest client area the window resizes to; 0 lifts that
    /// side's limit. Fails when it is below the minimum.
    pub fn setMaximumSize(self: *Window, max_w: c_int, max_h: c_int) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowMaximumSize(self.toRaw(), max_w, max_h));
    }

    /// The largest client area the window resizes to.
    pub fn getMaximumSize(self: *Window) Error!Size {
        thread_class.main();
        var size: Size = .{ .w = 0, .h = 0 };
        try err.ok(c.video.SDL_GetWindowMaximumSize(self.toRaw(), &size.w, &size.h));
        return size;
    }

    /// Adds or removes the window's frame. A fullscreen window changes
    /// when it leaves fullscreen.
    pub fn setBordered(self: *Window, bordered: bool) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowBordered(self.toRaw(), bordered));
    }

    /// Lets the user resize the window, or stops it.
    pub fn setResizable(self: *Window, resizable: bool) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowResizable(self.toRaw(), resizable));
    }

    /// Keeps the window above other windows, or stops it.
    pub fn setAlwaysOnTop(self: *Window, on_top: bool) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowAlwaysOnTop(self.toRaw(), on_top));
    }

    /// Makes the window fill the web page it is in, or stops it. Only
    /// Emscripten does anything with it; elsewhere it succeeds and does
    /// nothing.
    pub fn setFillDocument(self: *Window, fill: bool) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowFillDocument(self.toRaw(), fill));
    }

    /// Shows the window.
    pub fn show(self: *Window) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_ShowWindow(self.toRaw()));
    }

    /// Hides the window.
    pub fn hide(self: *Window) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_HideWindow(self.toRaw()));
    }

    /// Asks to raise the window above the others and give it the keyboard
    /// focus. The window system may refuse the focus (`SDL_HINT_FORCE_RAISEWINDOW`).
    pub fn raise(self: *Window) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_RaiseWindow(self.toRaw()));
    }

    /// Asks to maximize a resizable window. The change arrives as
    /// `SDL_EVENT_WINDOW_MAXIMIZED`, perhaps later.
    pub fn maximize(self: *Window) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_MaximizeWindow(self.toRaw()));
    }

    /// Asks to minimize the window. The change arrives as
    /// `SDL_EVENT_WINDOW_MINIMIZED`, perhaps later.
    pub fn minimize(self: *Window) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_MinimizeWindow(self.toRaw()));
    }

    /// Asks to restore a minimized or maximized window. The change arrives
    /// as `SDL_EVENT_WINDOW_RESTORED`, perhaps later.
    pub fn restore(self: *Window) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_RestoreWindow(self.toRaw()));
    }

    /// Asks to enter or leave fullscreen, in the mode `setFullscreenMode`
    /// chose. The change arrives as `SDL_EVENT_WINDOW_ENTER_FULLSCREEN` or
    /// `SDL_EVENT_WINDOW_LEAVE_FULLSCREEN`, perhaps later.
    pub fn setFullscreen(self: *Window, fullscreen: bool) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowFullscreen(self.toRaw(), fullscreen));
    }

    /// Chooses the display mode the window uses while fullscreen: one of
    /// `DisplayId.getFullscreenModes`, or null for fullscreen at the
    /// desktop's mode, without a mode change. SDL copies the mode. Fails
    /// for a mode the display does not list, and for a popup.
    pub fn setFullscreenMode(self: *Window, mode: ?*const DisplayMode) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowFullscreenMode(self.toRaw(), if (mode) |m| m.toRaw() else null));
    }

    /// The display mode the window uses while fullscreen, or null for the
    /// desktop's mode.
    ///
    /// The mode is SDL's entry in its display's list. It stays valid until
    /// the display's modes change (`SDL_EVENT_DISPLAY_*` events, read on
    /// the next event pump), the display is removed or video quits; copy it
    /// to keep it.
    pub fn getFullscreenMode(self: *Window) ?*const DisplayMode {
        thread_class.main();
        return DisplayMode.fromRawOptional(c.video.SDL_GetWindowFullscreenMode(self.toRaw()));
    }

    /// Waits until the window system has applied the changes asked of this
    /// window so far (position, size, fullscreen, minimized, maximized),
    /// or SDL's timeout (`SDL_HINT_VIDEO_SYNC_WINDOW_OPERATIONS` makes
    /// every change wait). Fails on the timeout; the window may still
    /// change later, as events report.
    pub fn sync(self: *Window) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SyncWindow(self.toRaw()));
    }

    /// Whether the window has a surface from `getSurface`.
    pub fn hasSurface(self: *Window) bool {
        thread_class.main();
        return c.video.SDL_WindowHasSurface(self.toRaw());
    }

    /// The window's surface, for drawing in software: SDL creates it on the
    /// first call, at the window's size in pixels, and shows it on
    /// `updateSurface`. A window has a surface or a renderer, not both.
    ///
    /// The surface is SDL's and is not to be destroyed. It stays valid
    /// until the window is resized, `destroySurface` is called, or the
    /// window is destroyed; call this again after a resize.
    pub fn getSurface(self: *Window) Error!*Surface {
        thread_class.main();
        return Surface.fromRaw(try err.nonNull(c.video.SDL_GetWindowSurface(self.toRaw())));
    }

    /// Sets how the window surface's updates wait for the display. Fails
    /// where the window system offers no choice.
    pub fn setSurfaceVSync(self: *Window, vsync: SurfaceVSync) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowSurfaceVSync(self.toRaw(), @backingInt(vsync)));
    }

    /// How the window surface's updates wait for the display.
    pub fn getSurfaceVSync(self: *Window) Error!SurfaceVSync {
        thread_class.main();
        var vsync: c_int = 0;
        try err.ok(c.video.SDL_GetWindowSurfaceVSync(self.toRaw(), &vsync));
        return @fromBackingInt(vsync);
    }

    /// Shows the window surface on screen. Fails once the surface is
    /// invalid (after a resize), until `getSurface` makes a new one.
    pub fn updateSurface(self: *Window) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_UpdateWindowSurface(self.toRaw()));
    }

    /// Shows the parts `rects` of the window surface on screen, in pixels.
    /// Fails as `updateSurface` does, and with `error.TooLong` for more
    /// rects than SDL's `int` counts.
    pub fn updateSurfaceRects(self: *Window, rects: []const Rect) (Error || err.TooLong)!void {
        thread_class.main();
        const count = aegis.int.cast(c_int, rects.len) catch return error.TooLong;
        return err.ok(c.video.SDL_UpdateWindowSurfaceRects(self.toRaw(), rects.ptr, count));
    }

    /// Destroys the window's surface, so that a renderer can take the
    /// window. It succeeds when there is none.
    pub fn destroySurface(self: *Window) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_DestroyWindowSurface(self.toRaw()));
    }

    /// Grabs the keyboard, so that system shortcuts (Alt+Tab, the Windows
    /// key) reach the window while it has the focus, or lets it go. A
    /// hidden window grabs once shown. Fails when the window system
    /// refused. `SDL_HINT_GRAB_KEYBOARD` decides what a grab takes.
    pub fn setKeyboardGrab(self: *Window, grabbed: bool) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowKeyboardGrab(self.toRaw(), grabbed));
    }

    /// Confines the mouse to the window, or lets it go. A hidden window
    /// grabs once shown. Fails when the window system refused.
    pub fn setMouseGrab(self: *Window, grabbed: bool) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowMouseGrab(self.toRaw(), grabbed));
    }

    /// Whether the window holds the keyboard.
    pub fn getKeyboardGrab(self: *Window) bool {
        thread_class.main();
        return c.video.SDL_GetWindowKeyboardGrab(self.toRaw());
    }

    /// Whether the window holds the mouse.
    pub fn getMouseGrab(self: *Window) bool {
        thread_class.main();
        return c.video.SDL_GetWindowMouseGrab(self.toRaw());
    }

    /// Confines the mouse to `rect` of the window, in window coordinates,
    /// while it has the focus, or lifts that with null. SDL copies the
    /// rect. Fails where the window system cannot confine the mouse.
    pub fn setMouseRect(self: *Window, rect: ?Rect) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowMouseRect(self.toRaw(), if (rect) |*r| r else null));
    }

    /// The rect `setMouseRect` confines the mouse to, or null for none.
    pub fn getMouseRect(self: *Window) ?Rect {
        thread_class.main();
        const rect = c.video.SDL_GetWindowMouseRect(self.toRaw()) orelse return null;
        return rect.*;
    }

    /// Sets the window's opacity, from 0 (transparent) to 1 (opaque); SDL
    /// clamps it to that range. Fails where the window system has none.
    pub fn setOpacity(self: *Window, opacity: f32) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowOpacity(self.toRaw(), opacity));
    }

    /// The window's opacity, from 0 (transparent) to 1 (opaque): 1 unless
    /// `setOpacity` changed it.
    pub fn getOpacity(self: *Window) Error!f32 {
        thread_class.main();
        const opacity = c.video.SDL_GetWindowOpacity(self.toRaw());
        if (opacity < 0) return error.SdlFailed;
        return opacity;
    }

    /// Makes the window a child of `parent`, which it then stays above and
    /// is hidden, minimized and destroyed with, or a toplevel window again
    /// with null. Fails for a modal window (clear `setModal` first) and for
    /// a popup, and where the window system has no parents.
    pub fn setParent(self: *Window, parent: ?*Window) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowParent(self.toRaw(), if (parent) |p| p.toRaw() else null));
    }

    /// Makes the window modal to its parent, which then takes no input
    /// while the window is shown, or stops it. Fails without a parent
    /// (`setParent` first) and where the window system has no modal
    /// windows.
    pub fn setModal(self: *Window, modal: bool) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowModal(self.toRaw(), modal));
    }

    /// Lets the window take the keyboard focus, or stops it. Where the
    /// window system cannot refuse the focus, it succeeds and changes
    /// nothing.
    pub fn setFocusable(self: *Window, focusable: bool) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowFocusable(self.toRaw(), focusable));
    }

    /// Shows the window system's menu for the window (move, resize, close)
    /// at `x`, `y` of the window, as a right click on a title bar does.
    /// For a borderless window that draws its own title bar. Fails where
    /// the window system has no such menu.
    pub fn showSystemMenu(self: *Window, x: c_int, y: c_int) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_ShowWindowSystemMenu(self.toRaw(), x, y));
    }

    /// Lets `context` say what each point of the window is, so that a
    /// borderless window drags and resizes from where its own title bar
    /// and edges are drawn: SDL calls `context.hitTest(window, area)` for
    /// a mouse press and as the mouse moves over the window.
    ///
    /// `context` points to a value whose type has
    /// `pub fn hitTest(self, window: ?*Window, area: ?*const c.rect.SDL_Point) HitTestResult`.
    /// `area` is in window coordinates and valid only during the call. It
    /// runs on the main thread, from the window system's event handling,
    /// and must be fast. `context` must stay valid until the hit test is
    /// removed, which must happen before the window is destroyed. Fails
    /// where the window system has no hit testing.
    pub fn setHitTest(self: *Window, context: anytype) Error!HitTest {
        thread_class.main();
        const pending = callback.stored(c.video.SDL_HitTest, "hitTest", context);
        try err.ok(c.video.SDL_SetWindowHitTest(self.toRaw(), pending.function, pending.userdata));
        return .{ .window = self, .token = pending.commit() };
    }

    /// Gives a window created `transparent` the shape of `shape`'s alpha
    /// channel, or its full rectangle again with null. SDL keeps a
    /// converted copy, in the window's `SDL_PROP_WINDOW_SHAPE_POINTER`
    /// property.
    pub fn setShape(self: *Window, shape: ?*Surface) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowShape(self.toRaw(), if (shape) |image| image.toRaw() else null));
    }

    /// Draws the user's attention to the window. Fails for a popup and
    /// where the window system cannot.
    pub fn flash(self: *Window, operation: FlashOperation) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_FlashWindow(self.toRaw(), @backingInt(operation)));
    }

    /// Sets what the window's taskbar entry shows of a task's progress.
    /// Fails for a popup. Where the taskbar shows none, it succeeds and
    /// shows nothing.
    pub fn setProgressState(self: *Window, state: ProgressState) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowProgressState(self.toRaw(), @backingInt(state)));
    }

    /// What the window's taskbar entry shows of a task's progress. Fails
    /// for a popup.
    pub fn getProgressState(self: *Window) Error!ProgressState {
        thread_class.main();
        const state = c.video.SDL_GetWindowProgressState(self.toRaw());
        if (state == c.video.SDL_PROGRESS_STATE_INVALID) return error.SdlFailed;
        return std.enums.fromInt(ProgressState, state) orelse error.SdlFailed;
    }

    /// Sets the progress the window's taskbar entry shows, from 0 to 1;
    /// SDL clamps it to that range. Fails for a popup.
    pub fn setProgressValue(self: *Window, value: f32) Error!void {
        thread_class.main();
        return err.ok(c.video.SDL_SetWindowProgressValue(self.toRaw(), value));
    }

    /// The progress the window's taskbar entry shows, from 0 to 1. Fails
    /// for a popup.
    pub fn getProgressValue(self: *Window) Error!f32 {
        thread_class.main();
        const value = c.video.SDL_GetWindowProgressValue(self.toRaw());
        if (value < 0) return error.SdlFailed;
        return value;
    }

    /// The display the window's center is on, or the closest one. SDL
    /// records it in a window property on every call, which allocates.
    pub fn getDisplay(self: *Window) Error!DisplayId {
        thread_class.main();
        return @fromBackingInt(try err.nonZero(c.video.SDL_GetDisplayForWindow(self.toRaw())));
    }

    /// The window's pixels per window coordinate: 2 for a 1920x1080
    /// window with a 3840x2160 back buffer. It reads `getSizeInPixels`,
    /// and allocates where that does. `SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED`
    /// says when it changes.
    pub fn getPixelDensity(self: *Window) Error!f32 {
        thread_class.main();
        const density = c.video.SDL_GetWindowPixelDensity(self.toRaw());
        if (density == 0) return error.SdlFailed;
        return density;
    }

    /// The scale the user expects content in the window drawn at: its
    /// pixel density times its display's content scale.
    pub fn getDisplayScale(self: *Window) Error!f32 {
        thread_class.main();
        const scale = c.video.SDL_GetWindowDisplayScale(self.toRaw());
        if (scale == 0) return error.SdlFailed;
        return scale;
    }

    /// The pixel format of the display mode the window is shown in.
    pub fn getPixelFormat(self: *Window) Error!pixels.Format {
        thread_class.main();
        const format = c.video.SDL_GetWindowPixelFormat(self.toRaw());
        if (format == c.pixels.SDL_PIXELFORMAT_UNKNOWN) return error.SdlFailed;
        return @fromBackingInt(format);
    }

    /// The ICC colour profile of the display the window is on, as the
    /// profile's raw bytes. Fails where the window system does not say.
    /// Free it with `deinit`.
    pub fn getIccProfile(self: *Window) Error!ownership.Owned([]const u8) {
        thread_class.main();
        var size: usize = 0;
        const data = try err.nonNull(c.video.SDL_GetWindowICCProfile(self.toRaw(), &size));
        return .adopt(ownership.bytes(data, size));
    }
};
