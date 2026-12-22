//! SDL_keyboard.h, SDL 3.4.22.
const SDL_Keycode = @import("keycode.zig").SDL_Keycode;
const SDL_Keymod = @import("keycode.zig").SDL_Keymod;
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;
const SDL_Rect = @import("rect.zig").SDL_Rect;
const SDL_Scancode = @import("scancode.zig").SDL_Scancode;
const SDL_Window = @import("video.zig").SDL_Window;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_KeyboardID = u32;

pub extern fn SDL_HasKeyboard() bool;
pub extern fn SDL_GetKeyboards(count: ?*c_int) ?[*:0]SDL_KeyboardID;
pub extern fn SDL_GetKeyboardNameForID(instance_id: SDL_KeyboardID) ?[*:0]const u8;
pub extern fn SDL_GetKeyboardFocus() ?*SDL_Window;
pub extern fn SDL_GetKeyboardState(numkeys: ?*c_int) ?[*]const bool;
pub extern fn SDL_ResetKeyboard() void;
pub extern fn SDL_GetModState() SDL_Keymod;
pub extern fn SDL_SetModState(modstate: SDL_Keymod) void;
pub extern fn SDL_GetKeyFromScancode(scancode: SDL_Scancode, modstate: SDL_Keymod, key_event: bool) SDL_Keycode;
pub extern fn SDL_GetScancodeFromKey(key: SDL_Keycode, modstate: ?*SDL_Keymod) SDL_Scancode;
pub extern fn SDL_SetScancodeName(scancode: SDL_Scancode, name: ?[*:0]const u8) bool;
pub extern fn SDL_GetScancodeName(scancode: SDL_Scancode) ?[*:0]const u8;
pub extern fn SDL_GetScancodeFromName(name: ?[*:0]const u8) SDL_Scancode;
pub extern fn SDL_GetKeyName(key: SDL_Keycode) ?[*:0]const u8;
pub extern fn SDL_GetKeyFromName(name: ?[*:0]const u8) SDL_Keycode;
pub extern fn SDL_StartTextInput(window: ?*SDL_Window) bool;

pub const SDL_TextInputType = CEnum;
pub const SDL_TEXTINPUT_TYPE_TEXT: SDL_TextInputType = 0;
pub const SDL_TEXTINPUT_TYPE_TEXT_NAME: SDL_TextInputType = 1;
pub const SDL_TEXTINPUT_TYPE_TEXT_EMAIL: SDL_TextInputType = 2;
pub const SDL_TEXTINPUT_TYPE_TEXT_USERNAME: SDL_TextInputType = 3;
pub const SDL_TEXTINPUT_TYPE_TEXT_PASSWORD_HIDDEN: SDL_TextInputType = 4;
pub const SDL_TEXTINPUT_TYPE_TEXT_PASSWORD_VISIBLE: SDL_TextInputType = 5;
pub const SDL_TEXTINPUT_TYPE_NUMBER: SDL_TextInputType = 6;
pub const SDL_TEXTINPUT_TYPE_NUMBER_PASSWORD_HIDDEN: SDL_TextInputType = 7;
pub const SDL_TEXTINPUT_TYPE_NUMBER_PASSWORD_VISIBLE: SDL_TextInputType = 8;

pub const SDL_Capitalization = CEnum;
pub const SDL_CAPITALIZE_NONE: SDL_Capitalization = 0;
pub const SDL_CAPITALIZE_SENTENCES: SDL_Capitalization = 1;
pub const SDL_CAPITALIZE_WORDS: SDL_Capitalization = 2;
pub const SDL_CAPITALIZE_LETTERS: SDL_Capitalization = 3;

pub extern fn SDL_StartTextInputWithProperties(window: ?*SDL_Window, props: SDL_PropertiesID) bool;

pub const SDL_PROP_TEXTINPUT_TYPE_NUMBER = "SDL.textinput.type";
pub const SDL_PROP_TEXTINPUT_CAPITALIZATION_NUMBER = "SDL.textinput.capitalization";
pub const SDL_PROP_TEXTINPUT_AUTOCORRECT_BOOLEAN = "SDL.textinput.autocorrect";
pub const SDL_PROP_TEXTINPUT_MULTILINE_BOOLEAN = "SDL.textinput.multiline";
pub const SDL_PROP_TEXTINPUT_ANDROID_INPUTTYPE_NUMBER = "SDL.textinput.android.inputtype";

pub extern fn SDL_TextInputActive(window: ?*SDL_Window) bool;
pub extern fn SDL_StopTextInput(window: ?*SDL_Window) bool;
pub extern fn SDL_ClearComposition(window: ?*SDL_Window) bool;
pub extern fn SDL_SetTextInputArea(window: ?*SDL_Window, rect: ?*const SDL_Rect, cursor: c_int) bool;
pub extern fn SDL_GetTextInputArea(window: ?*SDL_Window, rect: ?*SDL_Rect, cursor: ?*c_int) bool;
pub extern fn SDL_HasScreenKeyboardSupport() bool;
pub extern fn SDL_ScreenKeyboardShown(window: ?*SDL_Window) bool;
