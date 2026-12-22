//! SDL_messagebox.h, SDL 3.4.22.
const SDL_Window = @import("video.zig").SDL_Window;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_MessageBoxFlags = u32;
pub const SDL_MESSAGEBOX_ERROR: SDL_MessageBoxFlags = 0x00000010;
pub const SDL_MESSAGEBOX_WARNING: SDL_MessageBoxFlags = 0x00000020;
pub const SDL_MESSAGEBOX_INFORMATION: SDL_MessageBoxFlags = 0x00000040;
pub const SDL_MESSAGEBOX_BUTTONS_LEFT_TO_RIGHT: SDL_MessageBoxFlags = 0x00000080;
pub const SDL_MESSAGEBOX_BUTTONS_RIGHT_TO_LEFT: SDL_MessageBoxFlags = 0x00000100;

pub const SDL_MessageBoxButtonFlags = u32;
pub const SDL_MESSAGEBOX_BUTTON_RETURNKEY_DEFAULT: SDL_MessageBoxButtonFlags = 0x00000001;
pub const SDL_MESSAGEBOX_BUTTON_ESCAPEKEY_DEFAULT: SDL_MessageBoxButtonFlags = 0x00000002;

pub const SDL_MessageBoxButtonData = extern struct {
    flags: SDL_MessageBoxButtonFlags,
    buttonID: c_int,
    text: ?[*:0]const u8,
};

pub const SDL_MessageBoxColor = extern struct {
    r: u8,
    g: u8,
    b: u8,
};

pub const SDL_MessageBoxColorType = CEnum;
pub const SDL_MESSAGEBOX_COLOR_BACKGROUND: SDL_MessageBoxColorType = 0;
pub const SDL_MESSAGEBOX_COLOR_TEXT: SDL_MessageBoxColorType = 1;
pub const SDL_MESSAGEBOX_COLOR_BUTTON_BORDER: SDL_MessageBoxColorType = 2;
pub const SDL_MESSAGEBOX_COLOR_BUTTON_BACKGROUND: SDL_MessageBoxColorType = 3;
pub const SDL_MESSAGEBOX_COLOR_BUTTON_SELECTED: SDL_MessageBoxColorType = 4;
pub const SDL_MESSAGEBOX_COLOR_COUNT: SDL_MessageBoxColorType = 5;

pub const SDL_MessageBoxColorScheme = extern struct {
    colors: [SDL_MESSAGEBOX_COLOR_COUNT]SDL_MessageBoxColor,
};

pub const SDL_MessageBoxData = extern struct {
    flags: SDL_MessageBoxFlags,
    window: ?*SDL_Window,
    title: ?[*:0]const u8,
    message: ?[*:0]const u8,
    numbuttons: c_int,
    buttons: ?[*]const SDL_MessageBoxButtonData,
    colorScheme: ?*const SDL_MessageBoxColorScheme,
};

pub extern fn SDL_ShowMessageBox(messageboxdata: ?*const SDL_MessageBoxData, buttonid: ?*c_int) bool;
pub extern fn SDL_ShowSimpleMessageBox(flags: SDL_MessageBoxFlags, title: ?[*:0]const u8, message: ?[*:0]const u8, window: ?*SDL_Window) bool;
