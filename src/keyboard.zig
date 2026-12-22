//! Keyboards, the keyboard's state, keys by position and by symbol, and
//! text input with its input method (`SDL_keyboard.h`, with
//! `SDL_scancode.h` and `SDL_keycode.h`).
//!
//! A key is a `Scancode`, where it sits, or a `Keycode`, what the layout
//! prints on it; `Keymod` is the modifiers held. Key presses arrive as
//! `events.KeyboardEvent`. Typed text arrives separately, as
//! `events.TextInputEvent`, once `startTextInput` has turned text input on
//! for a window. An input method (IME) composing text first reports what
//! it has as `events.TextEditingEvent` and its candidate list as
//! `events.TextEditingCandidatesEvent`; `setTextInputArea` tells it where
//! the text is, so its window can sit beside it.
//!
//! SDL starts the keyboard with video. The functions that take no window
//! and read only SDL's own state work before that and report nothing;
//! the text input functions need a window. Which functions belong on the
//! main thread each says; those that do check it in safe builds.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const c_enum = @import("c/enum.zig");
const err = @import("error.zig");
const ownership = @import("ownership.zig");
const properties = @import("properties.zig");
const thread_class = @import("thread_class.zig");
const video = @import("video.zig");
const keys = @import("keyboard/keys.zig");

const Error = err.Error;
const Properties = properties.Properties;
const Rect = c.rect.SDL_Rect;
const Window = video.Window;

/// A key by its position on the keyboard.
pub const Scancode = keys.Scancode;
/// A key by the symbol the layout gives it.
pub const Keycode = keys.Keycode;
/// The modifier keys held.
pub const Keymod = keys.Keymod;
/// A key's position and the modifiers held, as `Keycode.getScancode` finds
/// them.
pub const Keystroke = keys.Keystroke;

/// A keyboard's ID, as SDL's `SDL_KeyboardID`. It names one keyboard from
/// when SDL reports it added (`SDL_EVENT_KEYBOARD_ADDED`) until it is
/// removed. 0 stands for no particular keyboard: a key event SDL could
/// not trace to one, or one the app pushed.
pub const KeyboardId = enum(c.keyboard.SDL_KeyboardID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.keyboard.SDL_KeyboardID;

    /// The keyboard's name, or "" when it has none. Fails for an ID that
    /// names no keyboard. Call it on the main thread.
    ///
    /// The string is SDL's copy for the calling thread, allocated once per
    /// distinct name. It stays valid until the thread exits or SDL quits on
    /// it.
    pub fn getName(self: KeyboardId) Error![:0]const u8 {
        thread_class.main();
        return std.mem.span(try err.nonNull(c.keyboard.SDL_GetKeyboardNameForID(@backingInt(self))));
    }
};

/// Whether a keyboard is connected. Call it on the main thread.
pub fn has() bool {
    thread_class.main();
    return c.keyboard.SDL_HasKeyboard();
}

/// The keyboards connected now: every device that reports keys, which
/// includes some mice, KVM switches and power buttons, so wait for a key
/// from one before treating it as in use. Free the list with `deinit`.
/// Call it on the main thread.
pub fn getKeyboards() Error!ownership.Owned([]const KeyboardId) {
    thread_class.main();
    var count: c_int = 0;
    const array = try err.nonNull(c.keyboard.SDL_GetKeyboards(&count));
    return .adopt(ownership.idSlice(KeyboardId, array, count));
}

/// The window with the keyboard focus, or null for none. Call it on the
/// main thread.
///
/// This is a lookup: the window is the one SDL holds, and whoever created
/// it destroys it.
pub fn getFocus() ?*Window {
    thread_class.main();
    return Window.fromRawOptional(c.keyboard.SDL_GetKeyboardFocus());
}

/// Which keys are down, by position: SDL's own array, read in place.
pub const KeyboardState = struct {
    /// One entry per scancode, `Scancode.count` of them: true while that
    /// key is down.
    keys: []const bool,

    /// Whether the key at `position` is down. False for a value past the
    /// array, which no key reports.
    pub fn isPressed(self: KeyboardState, position: Scancode) bool {
        const index = c_enum.unsigned(@backingInt(position));
        return index < self.keys.len and self.keys[index];
    }
};

/// Which keys are down now, as SDL last read them. Modifiers are keys like
/// any other here; `getModState` has them as a set.
///
/// The array is SDL's, the same on every call and on every thread, and it
/// lives as long as the program. SDL rewrites it as it pumps events, with
/// no lock, so a read on another thread may see a key change midway; a
/// press and release between two pumps never shows. The key events are
/// exact where this is not. Any thread may call it, and it allocates
/// nothing.
pub fn getState() KeyboardState {
    var count: c_int = 0;
    const array = c.keyboard.SDL_GetKeyboardState(&count) orelse
        aegis.assert.never("SDL_GetKeyboardState returns SDL's static array, never NULL");
    const len = aegis.int.cast(usize, count) catch
        aegis.assert.never("SDL reported a negative length for its keyboard state");
    return .{ .keys = ownership.counted(bool, array, len) };
}

/// Releases every key SDL counts as down, sending a key-up event for
/// each. Call it on the main thread.
pub fn reset() void {
    thread_class.main();
    c.keyboard.SDL_ResetKeyboard();
}

/// The modifiers SDL counts as held, and the lock keys' states. Any thread
/// may call it.
pub fn getModState() Keymod {
    return @fromBackingInt(c.keyboard.SDL_GetModState());
}

/// Replaces the modifiers SDL reports as held, in `getModState` and in
/// later key events, until the next modifier key changes them. It does not
/// change which keys are down. Any thread may call it.
pub fn setModState(modstate: Keymod) void {
    c.keyboard.SDL_SetModState(@backingInt(modstate));
}

/// What a text field takes, for the input method and the screen keyboard
/// to adapt to, as SDL's `SDL_TextInputType`.
pub const TextInputType = enum(c.keyboard.SDL_TextInputType) {
    /// Any text.
    text = c.keyboard.SDL_TEXTINPUT_TYPE_TEXT,
    /// A person's name.
    text_name = c.keyboard.SDL_TEXTINPUT_TYPE_TEXT_NAME,
    /// An e-mail address.
    text_email = c.keyboard.SDL_TEXTINPUT_TYPE_TEXT_EMAIL,
    /// A user name.
    text_username = c.keyboard.SDL_TEXTINPUT_TYPE_TEXT_USERNAME,
    /// A password, hidden as it is typed.
    text_password_hidden = c.keyboard.SDL_TEXTINPUT_TYPE_TEXT_PASSWORD_HIDDEN,
    /// A password, shown as it is typed.
    text_password_visible = c.keyboard.SDL_TEXTINPUT_TYPE_TEXT_PASSWORD_VISIBLE,
    /// A number.
    number = c.keyboard.SDL_TEXTINPUT_TYPE_NUMBER,
    /// A numeric PIN, hidden as it is typed.
    number_password_hidden = c.keyboard.SDL_TEXTINPUT_TYPE_NUMBER_PASSWORD_HIDDEN,
    /// A numeric PIN, shown as it is typed.
    number_password_visible = c.keyboard.SDL_TEXTINPUT_TYPE_NUMBER_PASSWORD_VISIBLE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.keyboard.SDL_TextInputType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_TEXTINPUT_TYPE_";
};

/// How a text field capitalizes what is typed, as SDL's
/// `SDL_Capitalization`.
pub const Capitalization = enum(c.keyboard.SDL_Capitalization) {
    /// No capitals.
    none = c.keyboard.SDL_CAPITALIZE_NONE,
    /// The first letter of each sentence.
    sentences = c.keyboard.SDL_CAPITALIZE_SENTENCES,
    /// The first letter of each word.
    words = c.keyboard.SDL_CAPITALIZE_WORDS,
    /// Every letter.
    letters = c.keyboard.SDL_CAPITALIZE_LETTERS,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.keyboard.SDL_Capitalization;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_CAPITALIZE_";
};

/// What `startTextInputWithOptions` tells the input method and the screen
/// keyboard about a text field: SDL's `SDL_PROP_TEXTINPUT_*` properties,
/// typed. Null leaves SDL's default, which the field says.
pub const TextInputOptions = struct {
    /// What the field takes. SDL's default is `text`.
    input_type: ?TextInputType = null,
    /// How it capitalizes. SDL's default follows `input_type`: `sentences`
    /// for text, `words` for a name, `none` for an e-mail address, a user
    /// name and a password.
    capitalization: ?Capitalization = null,
    /// Whether to complete and correct words. SDL's default is true.
    autocorrect: ?bool = null,
    /// Whether the field takes more than one line, so Return types a new
    /// line rather than closing the input method. SDL's default is true
    /// unless `SDL_HINT_RETURN_KEY_HIDES_IME` is "1".
    multiline: ?bool = null,
    /// Android's own `InputType` value, which overrides the rest there and
    /// is ignored elsewhere.
    android_input_type: ?i64 = null,

    /// Writes the options that are set into `props`, by SDL's property
    /// names.
    pub fn apply(self: TextInputOptions, props: Properties) Error!void {
        if (self.input_type) |value| try props.set(.SDL_PROP_TEXTINPUT_TYPE_NUMBER, @backingInt(value));
        if (self.capitalization) |value| try props.set(.SDL_PROP_TEXTINPUT_CAPITALIZATION_NUMBER, @backingInt(value));
        if (self.autocorrect) |value| try props.set(.SDL_PROP_TEXTINPUT_AUTOCORRECT_BOOLEAN, value);
        if (self.multiline) |value| try props.set(.SDL_PROP_TEXTINPUT_MULTILINE_BOOLEAN, value);
        if (self.android_input_type) |value| try props.set(.SDL_PROP_TEXTINPUT_ANDROID_INPUTTYPE_NUMBER, value);
    }
};

/// Turns text input on for `window`: SDL then sends what is typed there as
/// `events.TextInputEvent`, and an input method's composition as
/// `events.TextEditingEvent` and `events.TextEditingCandidatesEvent`.
/// Where the platform does so, it also activates the input method and
/// shows the screen keyboard, which may keep some key presses from
/// arriving as key events. Text input starts off. Pair each start with
/// `stopTextInput`. Call it on the main thread.
pub fn startTextInput(window: *Window) Error!void {
    thread_class.main();
    return err.ok(c.keyboard.SDL_StartTextInput(window.toRaw()));
}

/// `startTextInput`, telling the input method and the screen keyboard what
/// the field takes, by the `SDL_PROP_TEXTINPUT_*` properties of `props`:
///
///     try props.set(.SDL_PROP_TEXTINPUT_TYPE_NUMBER, @backingInt(keyboard.TextInputType.number));
///
/// SDL copies `props`. Calling it again while text input is on replaces
/// the properties. `startTextInputWithOptions` takes them typed. Call it on
/// the main thread.
pub fn startTextInputWithProperties(window: *Window, props: Properties) Error!void {
    thread_class.main();
    return err.ok(c.keyboard.SDL_StartTextInputWithProperties(window.toRaw(), @backingInt(props)));
}

/// `startTextInputWithProperties` with the properties typed: it puts
/// `options` in a group of its own for the call. Call it on the main
/// thread.
pub fn startTextInputWithOptions(window: *Window, options: TextInputOptions) Error!void {
    const props = try Properties.create();
    defer props.destroy();
    try options.apply(props);
    return startTextInputWithProperties(window, props);
}

/// Whether text input is on for `window`. False also for a window SDL does
/// not know. Call it on the main thread.
pub fn textInputActive(window: *Window) bool {
    thread_class.main();
    return c.keyboard.SDL_TextInputActive(window.toRaw());
}

/// Turns text input off for `window`, and hides the screen keyboard that
/// `startTextInput` showed. Call it on the main thread.
pub fn stopTextInput(window: *Window) Error!void {
    thread_class.main();
    return err.ok(c.keyboard.SDL_StopTextInput(window.toRaw()));
}

/// Dismisses the input method's composition in `window`, leaving text
/// input on. Call it on the main thread.
pub fn clearComposition(window: *Window) Error!void {
    thread_class.main();
    return err.ok(c.keyboard.SDL_ClearComposition(window.toRaw()));
}

/// Tells the input method where the text being typed is in `window`, so
/// that its window of candidates sits beside the text without covering it:
/// `area` in window coordinates, and `cursor` the cursor's offset from
/// `area.x`. Null clears it. Call it on the main thread.
pub fn setTextInputArea(window: *Window, area: ?Rect, cursor: c_int) Error!void {
    thread_class.main();
    const rect: ?*const Rect = if (area) |*r| r else null;
    return err.ok(c.keyboard.SDL_SetTextInputArea(window.toRaw(), rect, cursor));
}

/// Where the text being typed is, as `setTextInputArea` set it.
pub const TextInputArea = struct {
    /// The area, in window coordinates; all zero when cleared.
    rect: Rect,
    /// The cursor's offset from `rect.x`.
    cursor: c_int,
};

/// The area `setTextInputArea` last set for `window`. Call it on the main
/// thread.
pub fn getTextInputArea(window: *Window) Error!TextInputArea {
    thread_class.main();
    var area: TextInputArea = .{ .rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 }, .cursor = 0 };
    try err.ok(c.keyboard.SDL_GetTextInputArea(window.toRaw(), &area.rect, &area.cursor));
    return area;
}

/// Whether the platform has a screen keyboard. False when video is not
/// started. Call it on the main thread.
pub fn hasScreenKeyboardSupport() bool {
    thread_class.main();
    return c.keyboard.SDL_HasScreenKeyboardSupport();
}

/// Whether the screen keyboard is shown. SDL tracks one screen keyboard,
/// whatever `window`; false for a window SDL does not know. Call it on the
/// main thread.
pub fn screenKeyboardShown(window: *Window) bool {
    thread_class.main();
    return c.keyboard.SDL_ScreenKeyboardShown(window.toRaw());
}
