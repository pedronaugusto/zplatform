//! SDL_pen.h, SDL 3.4.22.
const SDL_MouseID = @import("mouse.zig").SDL_MouseID;
const SDL_TouchID = @import("touch.zig").SDL_TouchID;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_PenID = u32;

pub const SDL_PEN_MOUSEID: SDL_MouseID = 0xFFFFFFFE;
pub const SDL_PEN_TOUCHID: SDL_TouchID = 0xFFFFFFFFFFFFFFFE;

pub const SDL_PenInputFlags = u32;
pub const SDL_PEN_INPUT_DOWN: SDL_PenInputFlags = 1 << 0;
pub const SDL_PEN_INPUT_BUTTON_1: SDL_PenInputFlags = 1 << 1;
pub const SDL_PEN_INPUT_BUTTON_2: SDL_PenInputFlags = 1 << 2;
pub const SDL_PEN_INPUT_BUTTON_3: SDL_PenInputFlags = 1 << 3;
pub const SDL_PEN_INPUT_BUTTON_4: SDL_PenInputFlags = 1 << 4;
pub const SDL_PEN_INPUT_BUTTON_5: SDL_PenInputFlags = 1 << 5;
pub const SDL_PEN_INPUT_ERASER_TIP: SDL_PenInputFlags = 1 << 30;
pub const SDL_PEN_INPUT_IN_PROXIMITY: SDL_PenInputFlags = 1 << 31;

pub const SDL_PenAxis = CEnum;
pub const SDL_PEN_AXIS_PRESSURE: SDL_PenAxis = 0;
pub const SDL_PEN_AXIS_XTILT: SDL_PenAxis = 1;
pub const SDL_PEN_AXIS_YTILT: SDL_PenAxis = 2;
pub const SDL_PEN_AXIS_DISTANCE: SDL_PenAxis = 3;
pub const SDL_PEN_AXIS_ROTATION: SDL_PenAxis = 4;
pub const SDL_PEN_AXIS_SLIDER: SDL_PenAxis = 5;
pub const SDL_PEN_AXIS_TANGENTIAL_PRESSURE: SDL_PenAxis = 6;
pub const SDL_PEN_AXIS_COUNT: SDL_PenAxis = 7;

pub const SDL_PenDeviceType = c_int;
pub const SDL_PEN_DEVICE_TYPE_INVALID: SDL_PenDeviceType = -1;
pub const SDL_PEN_DEVICE_TYPE_UNKNOWN: SDL_PenDeviceType = 0;
pub const SDL_PEN_DEVICE_TYPE_DIRECT: SDL_PenDeviceType = 1;
pub const SDL_PEN_DEVICE_TYPE_INDIRECT: SDL_PenDeviceType = 2;

pub extern fn SDL_GetPenDeviceType(instance_id: SDL_PenID) SDL_PenDeviceType;
