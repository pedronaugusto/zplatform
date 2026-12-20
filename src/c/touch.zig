//! SDL_touch.h, SDL 3.4.22.
const SDL_MouseID = @import("mouse.zig").SDL_MouseID;

pub const SDL_TouchID = u64;
pub const SDL_FingerID = u64;

pub const SDL_TouchDeviceType = c_int;
pub const SDL_TOUCH_DEVICE_INVALID: SDL_TouchDeviceType = -1;
pub const SDL_TOUCH_DEVICE_DIRECT: SDL_TouchDeviceType = 0;
pub const SDL_TOUCH_DEVICE_INDIRECT_ABSOLUTE: SDL_TouchDeviceType = 1;
pub const SDL_TOUCH_DEVICE_INDIRECT_RELATIVE: SDL_TouchDeviceType = 2;

pub const SDL_Finger = extern struct {
    id: SDL_FingerID,
    x: f32,
    y: f32,
    pressure: f32,
};

pub const SDL_TOUCH_MOUSEID: SDL_MouseID = 0xFFFFFFFF;
pub const SDL_MOUSE_TOUCHID: SDL_TouchID = 0xFFFFFFFFFFFFFFFF;

pub extern fn SDL_GetTouchDevices(count: ?*c_int) ?[*:0]SDL_TouchID;
pub extern fn SDL_GetTouchDeviceName(touchID: SDL_TouchID) ?[*:0]const u8;
pub extern fn SDL_GetTouchDeviceType(touchID: SDL_TouchID) SDL_TouchDeviceType;
pub extern fn SDL_GetTouchFingers(touchID: SDL_TouchID, count: ?*c_int) ?[*:null]?*SDL_Finger;
