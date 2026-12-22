//! What `video.createWindow` and `video.createPopupWindow` take, and how it
//! becomes the `SDL_PROP_WINDOW_CREATE_*` properties SDL reads. `video`
//! re-exports the two structs; the functions here are its own.
//!
//! A field is written only where it differs from its default, which is the
//! value SDL uses for a property that is not there. So a field that is set
//! wins over the caller's property of the same name, and one that is left
//! alone does not hide it.

const c = @import("../c.zig");
const err = @import("../error.zig");
const properties = @import("../properties.zig");
const window = @import("window.zig");

const Error = err.Error;
const Properties = properties.Properties;
const Window = window.Window;
const WindowFlags = window.WindowFlags;
const WindowPosition = window.WindowPosition;

/// What `createWindow` makes. The width and height have no default.
pub const WindowOptions = struct {
    /// The title, in UTF-8. SDL copies it.
    title: [:0]const u8 = "",
    /// The client area's width, in window coordinates. SDL raises one below
    /// 1 to 1.
    width: c_int,
    /// The client area's height, in window coordinates. SDL raises one below
    /// 1 to 1.
    height: c_int,
    /// Where the window opens.
    position: WindowPosition = .any,
    /// The window this one is a child of: it stays above its parent, and is
    /// hidden, minimized and destroyed with it. `flags.modal` needs one.
    parent: ?*Window = null,
    /// The options among a window's flags. The window is shown unless
    /// `hidden` is set.
    flags: WindowFlags = .{},
    /// Whether the program brings its own graphics context. When false, SDL
    /// may give a window that asks for no graphics API one: on macOS and iOS
    /// OpenGL where the driver has it, else Metal.
    external_graphics_context: bool = false,
    /// Further `SDL_PROP_WINDOW_CREATE_*` properties, for what has no field:
    /// a native window to wrap (`SDL_PROP_WINDOW_CREATE_COCOA_WINDOW_POINTER`,
    /// `SDL_PROP_WINDOW_CREATE_WIN32_HWND_POINTER`, ...) and one window
    /// system's own options. They are read during the call only and never
    /// written. A field that is set wins over the property of its name. A
    /// flag's own property (`SDL_PROP_WINDOW_CREATE_BORDERLESS_BOOLEAN`) adds
    /// to `flags`. A pointer with a cleanup is left out.
    props: ?Properties = null,
};

/// What `createPopupWindow` makes. The kind, width and height have no
/// default.
pub const PopupOptions = struct {
    /// What the popup is. A `tooltip` takes no input and never the focus. A
    /// `menu` takes the keyboard focus when it is shown, unless
    /// `flags.not_focusable` is set.
    kind: enum { tooltip, menu },
    /// The left edge, from the left of the parent's client area.
    x: c_int = 0,
    /// The top edge, from the top of the parent's client area.
    y: c_int = 0,
    /// The width, in window coordinates. SDL raises one below 1 to 1.
    width: c_int,
    /// The height, in window coordinates. SDL raises one below 1 to 1.
    height: c_int,
    /// Whether the popup is moved where it would leave the screen.
    constrain: bool = true,
    /// Further flags. `kind` sets `tooltip` or `popup_menu`, so neither
    /// belongs here. SDL ignores `minimized`, `maximized`, `fullscreen` and
    /// `borderless`, and fails for `utility` and `modal`.
    flags: WindowFlags = .{},
    /// Further `SDL_PROP_WINDOW_CREATE_*` properties, as
    /// `WindowOptions.props` takes them.
    props: ?Properties = null,
};

/// Writes `options`, but for its `props`, into `props`.
pub fn writeWindow(props: Properties, options: WindowOptions) Error!void {
    if (options.title.len != 0) try props.set(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, options.title);
    try props.set(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, options.width);
    try props.set(.SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER, options.height);
    if (options.position != .any) {
        const point = window.coordinates(options.position);
        try props.set(.SDL_PROP_WINDOW_CREATE_X_NUMBER, point.x);
        try props.set(.SDL_PROP_WINDOW_CREATE_Y_NUMBER, point.y);
    }
    if (options.parent) |parent| try props.set(.SDL_PROP_WINDOW_CREATE_PARENT_POINTER, parent.toRaw());
    try writeFlags(props, options.flags);
    if (options.external_graphics_context) try props.set(.SDL_PROP_WINDOW_CREATE_EXTERNAL_GRAPHICS_CONTEXT_BOOLEAN, true);
}

/// Writes `options`, but for its `props`, and `parent` into `props`.
pub fn writePopup(props: Properties, parent: *Window, options: PopupOptions) Error!void {
    try props.set(.SDL_PROP_WINDOW_CREATE_PARENT_POINTER, parent.toRaw());
    try props.set(.SDL_PROP_WINDOW_CREATE_TOOLTIP_BOOLEAN, options.kind == .tooltip);
    try props.set(.SDL_PROP_WINDOW_CREATE_MENU_BOOLEAN, options.kind == .menu);
    // Without a position SDL centers a window on its display, a popup too, so
    // an offset of 0 is written unless the caller's properties have one.
    if (options.x != 0 or !props.has(properties.nameOf(.SDL_PROP_WINDOW_CREATE_X_NUMBER))) try props.set(.SDL_PROP_WINDOW_CREATE_X_NUMBER, options.x);
    if (options.y != 0 or !props.has(properties.nameOf(.SDL_PROP_WINDOW_CREATE_Y_NUMBER))) try props.set(.SDL_PROP_WINDOW_CREATE_Y_NUMBER, options.y);
    try props.set(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, options.width);
    try props.set(.SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER, options.height);
    if (!options.constrain) try props.set(.SDL_PROP_WINDOW_CREATE_CONSTRAIN_POPUP_BOOLEAN, false);
    try writeFlags(props, options.flags);
}

/// Whether SDL would create the window of `options` hidden: SDL adds the
/// hidden property to the flags number (`SDL_GetWindowFlagProperties`,
/// src/video/SDL_video.c), and `flags` replaces the number when it is set.
pub fn opensHidden(options: WindowOptions) bool {
    if (options.flags.hidden) return true;
    const props = options.props orelse return false;
    if (props.get(.SDL_PROP_WINDOW_CREATE_HIDDEN_BOOLEAN, false)) return true;
    if (@backingInt(options.flags) != 0) return false;
    // safe: SDL reads the number back as SDL_WindowFlags, the same 64 bits.
    const bits: c.video.SDL_WindowFlags = @bitCast(props.get(.SDL_PROP_WINDOW_CREATE_FLAGS_NUMBER, 0));
    const flags: WindowFlags = @fromBackingInt(bits);
    return flags.hidden;
}

fn writeFlags(props: Properties, flags: WindowFlags) Error!void {
    const bits = @backingInt(flags);
    if (bits == 0) return;
    // safe: SDL reads the number back as SDL_WindowFlags, the same 64 bits.
    try props.set(.SDL_PROP_WINDOW_CREATE_FLAGS_NUMBER, @as(i64, @bitCast(bits)));
}
