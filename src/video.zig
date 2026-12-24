//! Windows, displays, OpenGL and EGL, the screen saver, the system theme
//! and the video drivers (`SDL_video.h`).
//!
//! Video starts with `zplatform.init(.{ .video = true })`, on the main thread,
//! which picks a driver (`SDL_HINT_VIDEO_DRIVER` names one) and lists the
//! displays. Windows are created here and are `*Window` handles; displays
//! are `DisplayId`s. OpenGL is `gl`, EGL is `egl`.
//!
//! Every function here belongs on the main thread and checks that in safe
//! builds; `gl` and `egl` say which of theirs may run elsewhere.
//!
//! What video reports as events rather than errors, for the events API:
//! a display added, removed or moved (`SDL_EVENT_DISPLAY_ADDED`,
//! `SDL_EVENT_DISPLAY_REMOVED`, `SDL_EVENT_DISPLAY_MOVED`), its modes and
//! scale changed (`SDL_EVENT_DISPLAY_DESKTOP_MODE_CHANGED`,
//! `SDL_EVENT_DISPLAY_CURRENT_MODE_CHANGED`,
//! `SDL_EVENT_DISPLAY_CONTENT_SCALE_CHANGED`), the system theme changed
//! (`SDL_EVENT_SYSTEM_THEME_CHANGED`), and every change to a window
//! (`SDL_EVENT_WINDOW_*`), its destruction and the surface it must make
//! again after a resize included. A display that is removed makes its ID
//! fail every call, and the modes SDL handed out for it invalid.

const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const PropertyGroup = @import("property_group.zig").PropertyGroup;
const thread_class = @import("thread/class.zig");
const creation = @import("video/options.zig");
const window = @import("video/window.zig");
const display = @import("video/display.zig");

const Error = err.Error;
const Point = c.rect.SDL_Point;
const Rect = c.rect.SDL_Rect;

/// OpenGL: the library, contexts, attributes and swapping.
pub const gl = @import("video/gl.zig");
/// EGL: its display, config and surfaces, and attribute callbacks.
pub const egl = @import("video/egl.zig");

/// A window.
pub const Window = window.Window;
/// A window's ID.
pub const WindowId = window.WindowId;
/// A window's state and creation options.
pub const WindowFlags = window.WindowFlags;
/// A window's size.
pub const Size = window.Size;
/// A window frame's size on each side.
pub const Borders = window.Borders;
/// The width-to-height ratios a window keeps.
pub const AspectRatio = window.AspectRatio;
/// How to draw the user's attention to a window.
pub const FlashOperation = window.FlashOperation;
/// What a window's taskbar entry shows of a task's progress.
pub const ProgressState = window.ProgressState;
/// What a point of a window is, for a hit test.
pub const HitTestResult = window.HitTestResult;
/// A window's hit test, from `Window.setHitTest`.
pub const HitTest = window.HitTest;
/// How a window surface's updates wait for the display.
pub const SurfaceVSync = window.SurfaceVSync;
/// Where a window opens or moves to.
pub const WindowPosition = window.WindowPosition;
/// What `createWindow` makes.
pub const WindowOptions = creation.WindowOptions;
/// What `createPopupWindow` makes.
pub const PopupOptions = creation.PopupOptions;

/// A display's ID.
pub const DisplayId = display.DisplayId;
/// A display mode.
pub const DisplayMode = display.DisplayMode;
/// Which way a display is turned.
pub const Orientation = display.Orientation;

/// Whether the system's theme is light or dark.
pub const SystemTheme = enum(c.video.SDL_SystemTheme) {
    /// The system does not say.
    unknown = c.video.SDL_SYSTEM_THEME_UNKNOWN,
    /// A light theme.
    light = c.video.SDL_SYSTEM_THEME_LIGHT,
    /// A dark theme.
    dark = c.video.SDL_SYSTEM_THEME_DARK,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.video.SDL_SystemTheme;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_SYSTEM_THEME_";
};

/// The number of video drivers this build of SDL has.
pub fn getNumDrivers() usize {
    thread_class.main();
    return ownership.fromCount(c.video.SDL_GetNumVideoDrivers());
}

/// The name of video driver `index`, from 0 to `getNumDrivers() - 1`, in
/// the order SDL tries them, or null past the end. A name is a short ASCII
/// word ("cocoa", "x11", "offscreen") that `SDL_HINT_VIDEO_DRIVER` takes.
///
/// The string is SDL's, and lives as long as the program.
pub fn getDriver(index: usize) ?[:0]const u8 {
    thread_class.main();
    return ownership.borrowed(c.video.SDL_GetVideoDriver(ownership.toIndex(index)));
}

/// The name of the video driver in use, or null when video is not
/// started.
///
/// The string is SDL's, and lives as long as the program.
pub fn getCurrentDriver() ?[:0]const u8 {
    thread_class.main();
    return ownership.borrowed(c.video.SDL_GetCurrentVideoDriver());
}

/// Whether the system's theme is light or dark, as SDL last read it.
pub fn getSystemTheme() SystemTheme {
    thread_class.main();
    return std.enums.fromInt(SystemTheme, c.video.SDL_GetSystemTheme()) orelse .unknown;
}

/// Whether the screen saver may start. Video starts with it off unless
/// `SDL_HINT_VIDEO_ALLOW_SCREENSAVER` says otherwise; it is on when video
/// is not started.
pub fn screenSaverEnabled() bool {
    thread_class.main();
    return c.video.SDL_ScreenSaverEnabled();
}

/// Lets the screen saver start. Fails when video is not started, and
/// where the driver cannot change it: SDL then still reports it enabled.
pub fn enableScreenSaver() Error!void {
    thread_class.main();
    return err.ok(c.video.SDL_EnableScreenSaver());
}

/// Keeps the screen saver from starting, and the display from sleeping.
/// Fails as `enableScreenSaver` does.
pub fn disableScreenSaver() Error!void {
    thread_class.main();
    return err.ok(c.video.SDL_DisableScreenSaver());
}

/// The displays connected now. Fails when video is not started. Free it
/// with `deinit`.
pub fn getDisplays() Error!ownership.Owned([]const DisplayId) {
    thread_class.main();
    var count: c_int = 0;
    const array = try err.nonNull(c.video.SDL_GetDisplays(&count));
    return .adopt(ownership.idSlice(DisplayId, array, count));
}

/// The primary display. Fails when video is not started.
pub fn getPrimaryDisplay() Error!DisplayId {
    thread_class.main();
    return @fromBackingInt(try err.nonZero(c.video.SDL_GetPrimaryDisplay()));
}

/// The display that contains `point`, in screen coordinates, or the one
/// closest to it.
pub fn getDisplayForPoint(point: Point) Error!DisplayId {
    thread_class.main();
    return @fromBackingInt(try err.nonZero(c.video.SDL_GetDisplayForPoint(&point)));
}

/// The display that contains `rect`, in screen coordinates, or the one
/// closest to its center.
pub fn getDisplayForRect(rect: Rect) Error!DisplayId {
    thread_class.main();
    return @fromBackingInt(try err.nonZero(c.video.SDL_GetDisplayForRect(&rect)));
}

/// Creates a window:
///
///     const window = try video.createWindow(.{ .title = "Game", .width = 1280, .height = 720 });
///
/// Destroy it with `Window.destroy`. SDL reads `options` during the call
/// only. Fails with `error.InvalidUtf8` for a title that is not UTF-8.
///
/// `flags.opengl`, `vulkan` and `metal` prepare the window for that API, and
/// fail where SDL cannot load it. With none of them, SDL picks one on macOS
/// and iOS (OpenGL where the driver has it, else Metal): the offscreen
/// driver's OpenGL is EGL, which macOS lacks, so there it fails.
/// `external_graphics_context` keeps SDL from picking.
///
/// When video is not started, this starts it, and that start, like any
/// other, needs its own `zplatform.quitSubSystem(.{ .video = true })` or
/// `zplatform.quit`.
pub fn createWindow(options: WindowOptions) (Error || err.InvalidUtf8)!*Window {
    thread_class.main();
    try err.utf8(options.title);
    const group: PropertyGroup = try .init(options.props);
    defer group.deinit();
    try creation.writeWindow(group.props, options);
    return Window.fromRaw(try err.nonNull(c.video.SDL_CreateWindowWithProperties(@backingInt(group.props))));
}

/// Creates a tooltip or a menu over `parent`, which may be a popup itself:
///
///     const menu = try video.createPopupWindow(window, .{ .kind = .menu, .x = 10, .y = 30, .width = 200, .height = 120 });
///
/// It is hidden and destroyed with `parent`; `Window.destroy` ends it
/// before. SDL reads `options` during the call only. Fails where the driver
/// has no popups, as the offscreen driver has none.
pub fn createPopupWindow(parent: *Window, options: PopupOptions) Error!*Window {
    thread_class.main();
    const group: PropertyGroup = try .init(options.props);
    defer group.deinit();
    try creation.writePopup(group.props, parent, options);
    return Window.fromRaw(try err.nonNull(c.video.SDL_CreateWindowWithProperties(@backingInt(group.props))));
}

/// The windows that exist now, popups included. Fails when video is not
/// started. Free the list with `deinit`; the windows are SDL's, as
/// `WindowId.getWindow` says.
pub fn getWindows() Error!ownership.Owned([]const *Window) {
    thread_class.main();
    var count: c_int = 0;
    const array = try err.nonNull(c.video.SDL_GetWindows(&count));
    return .adopt(mirror.cast([]const *Window, ownership.pointerSlice(array, count)));
}

/// The window that holds the mouse or the keyboard, or null for none.
pub fn getGrabbedWindow() ?*Window {
    thread_class.main();
    return Window.fromRawOptional(c.video.SDL_GetGrabbedWindow());
}
