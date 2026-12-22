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
const properties = @import("properties.zig");
const thread_class = @import("thread/class.zig");
const window = @import("video/window.zig");
const display = @import("video/display.zig");

const Error = err.Error;
const Properties = properties.Properties;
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
/// A window position SDL chooses.
pub const position_undefined = window.position_undefined;
/// A window position centered on the primary display.
pub const position_centered = window.position_centered;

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
pub fn getNumDrivers() c_int {
    thread_class.main();
    return c.video.SDL_GetNumVideoDrivers();
}

/// The name of video driver `index`, from 0 to `getNumDrivers() - 1`, in
/// the order SDL tries them, or null past the end. A name is a short ASCII
/// word ("cocoa", "x11", "offscreen") that `SDL_HINT_VIDEO_DRIVER` takes.
///
/// The string is SDL's, and lives as long as the program.
pub fn getDriver(index: c_int) ?[:0]const u8 {
    thread_class.main();
    return ownership.borrowed(c.video.SDL_GetVideoDriver(index));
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

/// Creates a window of `w` by `h` window coordinates with `title`, which
/// SDL copies, centered on the primary display. `flags` takes the options
/// among them; a window is shown unless `hidden`. Destroy it with
/// `Window.destroy`.
///
/// `opengl`, `vulkan` and `metal` prepare the window for that API, and
/// fail where SDL cannot load it. With none of them, SDL picks one on
/// macOS and iOS (OpenGL where the driver has it, else Metal): the
/// offscreen driver's OpenGL is EGL, which macOS lacks, so there it
/// fails; `SDL_PROP_WINDOW_CREATE_EXTERNAL_GRAPHICS_CONTEXT_BOOLEAN`
/// (through `createWindowWithProperties`, which takes every creation
/// property) keeps SDL from picking.
///
/// When video is not started, this starts it, and that start, like any
/// other, needs its own `zplatform.quitSubSystem(.{ .video = true })` or
/// `zplatform.quit`.
pub fn createWindow(title: [:0]const u8, w: c_int, h: c_int, flags: WindowFlags) Error!*Window {
    thread_class.main();
    return Window.fromRaw(try err.nonNull(c.video.SDL_CreateWindow(title, w, h, @backingInt(flags))));
}

/// Creates a popup of `w` by `h` window coordinates at `offset_x`,
/// `offset_y` of `parent`'s client area: `flags` has `tooltip` (it never
/// takes the focus) or `popup_menu` (it does). It is destroyed with its
/// parent, and hidden with it. The window system may move it to keep it
/// on screen (`SDL_PROP_WINDOW_CREATE_CONSTRAIN_POPUP_BOOLEAN`). Fails
/// where the driver has no popups, as the offscreen driver has none.
pub fn createPopupWindow(parent: *Window, offset_x: c_int, offset_y: c_int, w: c_int, h: c_int, flags: WindowFlags) Error!*Window {
    thread_class.main();
    return Window.fromRaw(try err.nonNull(c.video.SDL_CreatePopupWindow(parent.toRaw(), offset_x, offset_y, w, h, @backingInt(flags))));
}

/// Creates a window from the `SDL_PROP_WINDOW_CREATE_*` properties of
/// `props`, set by name and typed at compile time:
///
///     const props = try Properties.create();
///     defer props.destroy();
///     try props.set(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, "Game");
///     try props.set(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 1280);
///     try props.set(.SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER, 720);
///     try props.set(.SDL_PROP_WINDOW_CREATE_HIGH_PIXEL_DENSITY_BOOLEAN, true);
///     const window = try video.createWindowWithProperties(props);
///
/// Among them are the ones `createWindow` has no argument for: the
/// position, a parent, an existing native window to wrap
/// (`SDL_PROP_WINDOW_CREATE_COCOA_WINDOW_POINTER`,
/// `SDL_PROP_WINDOW_CREATE_WIN32_HWND_POINTER`, ...). SDL reads `props`
/// during the call only. Like `createWindow`, it starts video when video
/// is not started.
pub fn createWindowWithProperties(props: Properties) Error!*Window {
    thread_class.main();
    return Window.fromRaw(try err.nonNull(c.video.SDL_CreateWindowWithProperties(@backingInt(props))));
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
