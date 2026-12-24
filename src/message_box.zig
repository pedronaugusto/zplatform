//! Message boxes: a modal dialog with a message and buttons
//! (`SDL_messagebox.h`).
//!
//! Both functions may run at any time, before `init` too, which makes them
//! the way to report that `init` or window creation failed. Each blocks
//! the calling thread until the user answers. The system's own dialog is
//! used where there is one; on X11 SDL draws its own. Where the video
//! driver has no dialogs (the offscreen and dummy drivers), they fail.
//!
//! SDL tags both main-thread only, and the wrappers check that in safe
//! builds. SDL's own wording is the thread that created the parent window,
//! or the main thread when there is none; before `init`, SDL counts every
//! thread as the main thread, so the check passes anywhere then.

const std = @import("std");
const c = @import("c.zig");
const aegis = @import("aegis");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const thread_class = @import("thread/class.zig");
const Window = @import("video/window.zig").Window;

const Error = err.Error;

/// The kind of a message box, and the order of its buttons, as
/// `SDL_MessageBoxFlags`. Set one kind at most.
pub const Flags = packed struct(c.messagebox.SDL_MessageBoxFlags) {
    reserved_0_3: u4 = 0,
    /// An error.
    @"error": bool = false,
    /// A warning.
    warning: bool = false,
    /// Information.
    information: bool = false,
    /// Buttons from left to right: SDL's default.
    buttons_left_to_right: bool = false,
    /// Buttons from right to left.
    buttons_right_to_left: bool = false,
    reserved_9_31: u23 = 0,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.messagebox.SDL_MessageBoxFlags;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_MESSAGEBOX_";
    /// SDL's constants of this type with the prefix and no field here:
    /// they are a button's flags (`ButtonFlags`), which SDL types the same.
    pub const raw_omitted = .{ "SDL_MESSAGEBOX_BUTTON_RETURNKEY_DEFAULT", "SDL_MESSAGEBOX_BUTTON_ESCAPEKEY_DEFAULT" };
};

/// Which key presses a button, as `SDL_MessageBoxButtonFlags`.
pub const ButtonFlags = packed struct(c.messagebox.SDL_MessageBoxButtonFlags) {
    /// Return presses it.
    returnkey_default: bool = false,
    /// Escape presses it.
    escapekey_default: bool = false,
    reserved_2_31: u30 = 0,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.messagebox.SDL_MessageBoxButtonFlags;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_MESSAGEBOX_BUTTON_";
};

/// A button, as SDL's `SDL_MessageBoxButtonData`, field for field, with
/// its flags typed.
pub const Button = extern struct {
    /// The keys that press it.
    flags: ButtonFlags = .{},
    /// The app's own ID for it, which `show` returns when it is pressed.
    buttonID: c_int,
    /// Its label, in UTF-8. SDL's type allows null, which `show` refuses.
    text: ?[*:0]const u8,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.messagebox.SDL_MessageBoxButtonData;
};

/// A colour of a message box's scheme, as SDL's `SDL_MessageBoxColor`.
pub const Color = c.messagebox.SDL_MessageBoxColor;

/// The colours of a message box, as SDL's `SDL_MessageBoxColorScheme`:
/// `colors` indexed by `ColorType`.
pub const ColorScheme = c.messagebox.SDL_MessageBoxColorScheme;

/// What each entry of a `ColorScheme` colours.
pub const ColorType = enum(c.messagebox.SDL_MessageBoxColorType) {
    /// The background.
    background = c.messagebox.SDL_MESSAGEBOX_COLOR_BACKGROUND,
    /// The text.
    text = c.messagebox.SDL_MESSAGEBOX_COLOR_TEXT,
    /// A button's border.
    button_border = c.messagebox.SDL_MESSAGEBOX_COLOR_BUTTON_BORDER,
    /// A button's background.
    button_background = c.messagebox.SDL_MESSAGEBOX_COLOR_BUTTON_BACKGROUND,
    /// The selected button.
    button_selected = c.messagebox.SDL_MESSAGEBOX_COLOR_BUTTON_SELECTED,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.messagebox.SDL_MessageBoxColorType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_MESSAGEBOX_COLOR_";
    /// SDL's constants with the prefix and no field here. `COUNT` is the
    /// number of colours, the length of `ColorScheme.colors`.
    pub const raw_omitted = .{"SDL_MESSAGEBOX_COLOR_COUNT"};
};

/// A message box for `show`.
pub const MessageBox = struct {
    /// Its kind and button order.
    flags: Flags = .{},
    /// The window it belongs to, or null for none.
    window: ?*Window = null,
    /// Its title, in UTF-8.
    title: [:0]const u8,
    /// Its message, in UTF-8.
    message: [:0]const u8,
    /// Its buttons. With none, it has one "OK" button, which Return and
    /// Escape press and whose ID is -1.
    buttons: []const Button,
    /// Its colours, or null for the system's. Only SDL's own X11 dialog
    /// reads them.
    color_scheme: ?*const ColorScheme = null,
};

/// Shows `box` and waits for the user to press a button, then returns
/// that button's ID. Closing the box without a button returns the ID of
/// the first button `escapekey_default` marks, or -1 where there is none. SDL
/// copies what it keeps. Fails where no dialog can be shown and for a button
/// with no label, with `error.TooLong` for more buttons than SDL's `int`
/// counts, and with `error.InvalidUtf8` for a title, a message or a label that
/// is not UTF-8.
pub fn show(box: MessageBox) (Error || err.TooLong || err.InvalidUtf8)!c_int {
    thread_class.main();
    // Never SDL's own empty list (UPSTREAM.md).
    const buttons: []const Button = if (box.buttons.len != 0) box.buttons else &.{ok};
    const count = aegis.int.cast(c_int, buttons.len) catch return error.TooLong;
    try err.utf8(box.title);
    try err.utf8(box.message);
    for (buttons) |button| {
        const text = button.text orelse {
            err.setError("the message box's button {d} has no label", .{button.buttonID});
            return error.SdlFailed;
        };
        try err.utf8(std.mem.span(text));
    }
    const data: c.messagebox.SDL_MessageBoxData = .{
        .flags = @backingInt(box.flags),
        .window = if (box.window) |w| w.toRaw() else null,
        .title = box.title,
        .message = box.message,
        .numbuttons = count,
        .buttons = mirror.cast([*]const c.messagebox.SDL_MessageBoxButtonData, buttons.ptr),
        .colorScheme = box.color_scheme,
    };
    // The dialogs of Linux leave it as it is when they are closed (UPSTREAM.md).
    var pressed: c_int = for (buttons) |button| {
        if (button.flags.escapekey_default) break button.buttonID;
    } else -1;
    try err.ok(c.messagebox.SDL_ShowMessageBox(&data, &pressed));
    return pressed;
}

/// The button of a box given none.
const ok: Button = .{
    .flags = .{ .returnkey_default = true, .escapekey_default = true },
    .buttonID = -1,
    .text = "OK",
};

/// Shows a message box with one "OK" button, which Return and Escape
/// press, and waits for the user to close it. `flags` gives its kind.
/// Fails where no dialog can be shown, and with `error.InvalidUtf8` for a title
/// or a message that is not UTF-8.
pub fn showSimple(flags: Flags, title: [:0]const u8, message: [:0]const u8, window: ?*Window) (Error || err.InvalidUtf8)!void {
    thread_class.main();
    try err.utf8(title);
    try err.utf8(message);
    return err.ok(c.messagebox.SDL_ShowSimpleMessageBox(@backingInt(flags), title, message, if (window) |w| w.toRaw() else null));
}
