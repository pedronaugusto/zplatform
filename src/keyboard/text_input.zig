//! What a text field takes, and how that reaches SDL: the
//! `SDL_PROP_TEXTINPUT_*` properties, typed. `keyboard` re-exports the
//! types; `isUnset` and `write` are not part of the API.

const std = @import("std");
const c = @import("../c.zig");
const err = @import("../error.zig");
const Properties = @import("../properties.zig").Properties;

const Error = err.Error;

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

/// What `keyboard.startTextInput` tells the input method and the screen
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
};

/// Whether every option is unset, so that there is nothing to write.
pub fn isUnset(options: TextInputOptions) bool {
    return std.meta.eql(options, .{});
}

/// Writes the options that are set into `props`.
pub fn write(options: TextInputOptions, props: Properties) Error!void {
    if (options.input_type) |value| try props.set(.SDL_PROP_TEXTINPUT_TYPE_NUMBER, @backingInt(value));
    if (options.capitalization) |value| try props.set(.SDL_PROP_TEXTINPUT_CAPITALIZATION_NUMBER, @backingInt(value));
    if (options.autocorrect) |value| try props.set(.SDL_PROP_TEXTINPUT_AUTOCORRECT_BOOLEAN, value);
    if (options.multiline) |value| try props.set(.SDL_PROP_TEXTINPUT_MULTILINE_BOOLEAN, value);
    if (options.android_input_type) |value| try props.set(.SDL_PROP_TEXTINPUT_ANDROID_INPUTTYPE_NUMBER, value);
}
