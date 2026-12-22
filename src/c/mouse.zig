//! SDL_mouse.h, SDL 3.4.22.
const SDL_Surface = @import("surface.zig").SDL_Surface;
const SDL_Window = @import("video.zig").SDL_Window;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_MouseID = u32;

pub const SDL_Cursor = opaque {};

pub const SDL_SystemCursor = CEnum;
pub const SDL_SYSTEM_CURSOR_DEFAULT: SDL_SystemCursor = 0;
pub const SDL_SYSTEM_CURSOR_TEXT: SDL_SystemCursor = 1;
pub const SDL_SYSTEM_CURSOR_WAIT: SDL_SystemCursor = 2;
pub const SDL_SYSTEM_CURSOR_CROSSHAIR: SDL_SystemCursor = 3;
pub const SDL_SYSTEM_CURSOR_PROGRESS: SDL_SystemCursor = 4;
pub const SDL_SYSTEM_CURSOR_NWSE_RESIZE: SDL_SystemCursor = 5;
pub const SDL_SYSTEM_CURSOR_NESW_RESIZE: SDL_SystemCursor = 6;
pub const SDL_SYSTEM_CURSOR_EW_RESIZE: SDL_SystemCursor = 7;
pub const SDL_SYSTEM_CURSOR_NS_RESIZE: SDL_SystemCursor = 8;
pub const SDL_SYSTEM_CURSOR_MOVE: SDL_SystemCursor = 9;
pub const SDL_SYSTEM_CURSOR_NOT_ALLOWED: SDL_SystemCursor = 10;
pub const SDL_SYSTEM_CURSOR_POINTER: SDL_SystemCursor = 11;
pub const SDL_SYSTEM_CURSOR_NW_RESIZE: SDL_SystemCursor = 12;
pub const SDL_SYSTEM_CURSOR_N_RESIZE: SDL_SystemCursor = 13;
pub const SDL_SYSTEM_CURSOR_NE_RESIZE: SDL_SystemCursor = 14;
pub const SDL_SYSTEM_CURSOR_E_RESIZE: SDL_SystemCursor = 15;
pub const SDL_SYSTEM_CURSOR_SE_RESIZE: SDL_SystemCursor = 16;
pub const SDL_SYSTEM_CURSOR_S_RESIZE: SDL_SystemCursor = 17;
pub const SDL_SYSTEM_CURSOR_SW_RESIZE: SDL_SystemCursor = 18;
pub const SDL_SYSTEM_CURSOR_W_RESIZE: SDL_SystemCursor = 19;
pub const SDL_SYSTEM_CURSOR_COUNT: SDL_SystemCursor = 20;

pub const SDL_MouseWheelDirection = CEnum;
pub const SDL_MOUSEWHEEL_NORMAL: SDL_MouseWheelDirection = 0;
pub const SDL_MOUSEWHEEL_FLIPPED: SDL_MouseWheelDirection = 1;

pub const SDL_CursorFrameInfo = extern struct {
    surface: ?*SDL_Surface,
    duration: u32,
};

pub const SDL_MouseButtonFlags = u32;
pub const SDL_BUTTON_LEFT: c_int = 1;
pub const SDL_BUTTON_MIDDLE: c_int = 2;
pub const SDL_BUTTON_RIGHT: c_int = 3;
pub const SDL_BUTTON_X1: c_int = 4;
pub const SDL_BUTTON_X2: c_int = 5;

pub inline fn SDL_BUTTON_MASK(X: c_int) c_uint {
    return @as(c_uint, 1) << @intCast(X - 1);
}

pub const SDL_BUTTON_LMASK: SDL_MouseButtonFlags = 0x01;
pub const SDL_BUTTON_MMASK: SDL_MouseButtonFlags = 0x02;
pub const SDL_BUTTON_RMASK: SDL_MouseButtonFlags = 0x04;
pub const SDL_BUTTON_X1MASK: SDL_MouseButtonFlags = 0x08;
pub const SDL_BUTTON_X2MASK: SDL_MouseButtonFlags = 0x10;

pub const SDL_MouseMotionTransformCallback = ?*const fn (userdata: ?*anyopaque, timestamp: u64, window: ?*SDL_Window, mouseID: SDL_MouseID, x: ?*f32, y: ?*f32) callconv(.c) void;

pub extern fn SDL_HasMouse() bool;
pub extern fn SDL_GetMice(count: ?*c_int) ?[*:0]SDL_MouseID;
pub extern fn SDL_GetMouseNameForID(instance_id: SDL_MouseID) ?[*:0]const u8;
pub extern fn SDL_GetMouseFocus() ?*SDL_Window;
pub extern fn SDL_GetMouseState(x: ?*f32, y: ?*f32) SDL_MouseButtonFlags;
pub extern fn SDL_GetGlobalMouseState(x: ?*f32, y: ?*f32) SDL_MouseButtonFlags;
pub extern fn SDL_GetRelativeMouseState(x: ?*f32, y: ?*f32) SDL_MouseButtonFlags;
pub extern fn SDL_WarpMouseInWindow(window: ?*SDL_Window, x: f32, y: f32) void;
pub extern fn SDL_WarpMouseGlobal(x: f32, y: f32) bool;
pub extern fn SDL_SetRelativeMouseTransform(callback: SDL_MouseMotionTransformCallback, userdata: ?*anyopaque) bool;
pub extern fn SDL_SetWindowRelativeMouseMode(window: ?*SDL_Window, enabled: bool) bool;
pub extern fn SDL_GetWindowRelativeMouseMode(window: ?*SDL_Window) bool;
pub extern fn SDL_CaptureMouse(enabled: bool) bool;
pub extern fn SDL_CreateCursor(data: ?[*]const u8, mask: ?[*]const u8, w: c_int, h: c_int, hot_x: c_int, hot_y: c_int) ?*SDL_Cursor;
pub extern fn SDL_CreateColorCursor(surface: ?*SDL_Surface, hot_x: c_int, hot_y: c_int) ?*SDL_Cursor;
pub extern fn SDL_CreateAnimatedCursor(frames: ?[*]SDL_CursorFrameInfo, frame_count: c_int, hot_x: c_int, hot_y: c_int) ?*SDL_Cursor;
pub extern fn SDL_CreateSystemCursor(id: SDL_SystemCursor) ?*SDL_Cursor;
pub extern fn SDL_SetCursor(cursor: ?*SDL_Cursor) bool;
pub extern fn SDL_GetCursor() ?*SDL_Cursor;
pub extern fn SDL_GetDefaultCursor() ?*SDL_Cursor;
pub extern fn SDL_DestroyCursor(cursor: ?*SDL_Cursor) void;
pub extern fn SDL_ShowCursor() bool;
pub extern fn SDL_HideCursor() bool;
pub extern fn SDL_CursorVisible() bool;
