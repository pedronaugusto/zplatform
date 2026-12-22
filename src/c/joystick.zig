//! SDL_joystick.h, SDL 3.4.22.
const SDL_GUID = @import("guid.zig").SDL_GUID;
const SDL_PowerState = @import("power.zig").SDL_PowerState;
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;
const SDL_SensorType = @import("sensor.zig").SDL_SensorType;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_Joystick = opaque {};
pub const SDL_JoystickID = u32;

pub const SDL_JoystickType = CEnum;
pub const SDL_JOYSTICK_TYPE_UNKNOWN: SDL_JoystickType = 0;
pub const SDL_JOYSTICK_TYPE_GAMEPAD: SDL_JoystickType = 1;
pub const SDL_JOYSTICK_TYPE_WHEEL: SDL_JoystickType = 2;
pub const SDL_JOYSTICK_TYPE_ARCADE_STICK: SDL_JoystickType = 3;
pub const SDL_JOYSTICK_TYPE_FLIGHT_STICK: SDL_JoystickType = 4;
pub const SDL_JOYSTICK_TYPE_DANCE_PAD: SDL_JoystickType = 5;
pub const SDL_JOYSTICK_TYPE_GUITAR: SDL_JoystickType = 6;
pub const SDL_JOYSTICK_TYPE_DRUM_KIT: SDL_JoystickType = 7;
pub const SDL_JOYSTICK_TYPE_ARCADE_PAD: SDL_JoystickType = 8;
pub const SDL_JOYSTICK_TYPE_THROTTLE: SDL_JoystickType = 9;
pub const SDL_JOYSTICK_TYPE_COUNT: SDL_JoystickType = 10;

pub const SDL_JoystickConnectionState = c_int;
pub const SDL_JOYSTICK_CONNECTION_INVALID: SDL_JoystickConnectionState = -1;
pub const SDL_JOYSTICK_CONNECTION_UNKNOWN: SDL_JoystickConnectionState = 0;
pub const SDL_JOYSTICK_CONNECTION_WIRED: SDL_JoystickConnectionState = 1;
pub const SDL_JOYSTICK_CONNECTION_WIRELESS: SDL_JoystickConnectionState = 2;

pub const SDL_JOYSTICK_AXIS_MAX: i16 = 32767;
pub const SDL_JOYSTICK_AXIS_MIN: i16 = -32768;

pub extern fn SDL_LockJoysticks() void;
pub extern fn SDL_UnlockJoysticks() void;
pub extern fn SDL_HasJoystick() bool;
pub extern fn SDL_GetJoysticks(count: ?*c_int) ?[*:0]SDL_JoystickID;
pub extern fn SDL_GetJoystickNameForID(instance_id: SDL_JoystickID) ?[*:0]const u8;
pub extern fn SDL_GetJoystickPathForID(instance_id: SDL_JoystickID) ?[*:0]const u8;
pub extern fn SDL_GetJoystickPlayerIndexForID(instance_id: SDL_JoystickID) c_int;
pub extern fn SDL_GetJoystickGUIDForID(instance_id: SDL_JoystickID) SDL_GUID;
pub extern fn SDL_GetJoystickVendorForID(instance_id: SDL_JoystickID) u16;
pub extern fn SDL_GetJoystickProductForID(instance_id: SDL_JoystickID) u16;
pub extern fn SDL_GetJoystickProductVersionForID(instance_id: SDL_JoystickID) u16;
pub extern fn SDL_GetJoystickTypeForID(instance_id: SDL_JoystickID) SDL_JoystickType;
pub extern fn SDL_OpenJoystick(instance_id: SDL_JoystickID) ?*SDL_Joystick;
pub extern fn SDL_GetJoystickFromID(instance_id: SDL_JoystickID) ?*SDL_Joystick;
pub extern fn SDL_GetJoystickFromPlayerIndex(player_index: c_int) ?*SDL_Joystick;

pub const SDL_VirtualJoystickTouchpadDesc = extern struct {
    nfingers: u16,
    padding: [3]u16,
};

pub const SDL_VirtualJoystickSensorDesc = extern struct {
    type: SDL_SensorType,
    rate: f32,
};

pub const SDL_VirtualJoystickDesc = extern struct {
    version: u32,
    type: u16,
    padding: u16,
    vendor_id: u16,
    product_id: u16,
    naxes: u16,
    nbuttons: u16,
    nballs: u16,
    nhats: u16,
    ntouchpads: u16,
    nsensors: u16,
    padding2: [2]u16,
    button_mask: u32,
    axis_mask: u32,
    name: ?[*:0]const u8,
    touchpads: ?[*]const SDL_VirtualJoystickTouchpadDesc,
    sensors: ?[*]const SDL_VirtualJoystickSensorDesc,
    userdata: ?*anyopaque,
    Update: ?*const fn (userdata: ?*anyopaque) callconv(.c) void,
    SetPlayerIndex: ?*const fn (userdata: ?*anyopaque, player_index: c_int) callconv(.c) void,
    Rumble: ?*const fn (userdata: ?*anyopaque, low_frequency_rumble: u16, high_frequency_rumble: u16) callconv(.c) bool,
    RumbleTriggers: ?*const fn (userdata: ?*anyopaque, left_rumble: u16, right_rumble: u16) callconv(.c) bool,
    SetLED: ?*const fn (userdata: ?*anyopaque, red: u8, green: u8, blue: u8) callconv(.c) bool,
    SendEffect: ?*const fn (userdata: ?*anyopaque, data: ?*const anyopaque, size: c_int) callconv(.c) bool,
    SetSensorsEnabled: ?*const fn (userdata: ?*anyopaque, enabled: bool) callconv(.c) bool,
    Cleanup: ?*const fn (userdata: ?*anyopaque) callconv(.c) void,
};

pub extern fn SDL_AttachVirtualJoystick(desc: ?*const SDL_VirtualJoystickDesc) SDL_JoystickID;
pub extern fn SDL_DetachVirtualJoystick(instance_id: SDL_JoystickID) bool;
pub extern fn SDL_IsJoystickVirtual(instance_id: SDL_JoystickID) bool;
pub extern fn SDL_SetJoystickVirtualAxis(joystick: ?*SDL_Joystick, axis: c_int, value: i16) bool;
pub extern fn SDL_SetJoystickVirtualBall(joystick: ?*SDL_Joystick, ball: c_int, xrel: i16, yrel: i16) bool;
pub extern fn SDL_SetJoystickVirtualButton(joystick: ?*SDL_Joystick, button: c_int, down: bool) bool;
pub extern fn SDL_SetJoystickVirtualHat(joystick: ?*SDL_Joystick, hat: c_int, value: u8) bool;
pub extern fn SDL_SetJoystickVirtualTouchpad(joystick: ?*SDL_Joystick, touchpad: c_int, finger: c_int, down: bool, x: f32, y: f32, pressure: f32) bool;
pub extern fn SDL_SendJoystickVirtualSensorData(joystick: ?*SDL_Joystick, @"type": SDL_SensorType, sensor_timestamp: u64, data: ?[*]const f32, num_values: c_int) bool;
pub extern fn SDL_GetJoystickProperties(joystick: ?*SDL_Joystick) SDL_PropertiesID;

pub const SDL_PROP_JOYSTICK_CAP_MONO_LED_BOOLEAN = "SDL.joystick.cap.mono_led";
pub const SDL_PROP_JOYSTICK_CAP_RGB_LED_BOOLEAN = "SDL.joystick.cap.rgb_led";
pub const SDL_PROP_JOYSTICK_CAP_PLAYER_LED_BOOLEAN = "SDL.joystick.cap.player_led";
pub const SDL_PROP_JOYSTICK_CAP_RUMBLE_BOOLEAN = "SDL.joystick.cap.rumble";
pub const SDL_PROP_JOYSTICK_CAP_TRIGGER_RUMBLE_BOOLEAN = "SDL.joystick.cap.trigger_rumble";

pub extern fn SDL_GetJoystickName(joystick: ?*SDL_Joystick) ?[*:0]const u8;
pub extern fn SDL_GetJoystickPath(joystick: ?*SDL_Joystick) ?[*:0]const u8;
pub extern fn SDL_GetJoystickPlayerIndex(joystick: ?*SDL_Joystick) c_int;
pub extern fn SDL_SetJoystickPlayerIndex(joystick: ?*SDL_Joystick, player_index: c_int) bool;
pub extern fn SDL_GetJoystickGUID(joystick: ?*SDL_Joystick) SDL_GUID;
pub extern fn SDL_GetJoystickVendor(joystick: ?*SDL_Joystick) u16;
pub extern fn SDL_GetJoystickProduct(joystick: ?*SDL_Joystick) u16;
pub extern fn SDL_GetJoystickProductVersion(joystick: ?*SDL_Joystick) u16;
pub extern fn SDL_GetJoystickFirmwareVersion(joystick: ?*SDL_Joystick) u16;
pub extern fn SDL_GetJoystickSerial(joystick: ?*SDL_Joystick) ?[*:0]const u8;
pub extern fn SDL_GetJoystickType(joystick: ?*SDL_Joystick) SDL_JoystickType;
pub extern fn SDL_GetJoystickGUIDInfo(guid: SDL_GUID, vendor: ?*u16, product: ?*u16, version: ?*u16, crc16: ?*u16) void;
pub extern fn SDL_JoystickConnected(joystick: ?*SDL_Joystick) bool;
pub extern fn SDL_GetJoystickID(joystick: ?*SDL_Joystick) SDL_JoystickID;
pub extern fn SDL_GetNumJoystickAxes(joystick: ?*SDL_Joystick) c_int;
pub extern fn SDL_GetNumJoystickBalls(joystick: ?*SDL_Joystick) c_int;
pub extern fn SDL_GetNumJoystickHats(joystick: ?*SDL_Joystick) c_int;
pub extern fn SDL_GetNumJoystickButtons(joystick: ?*SDL_Joystick) c_int;
pub extern fn SDL_SetJoystickEventsEnabled(enabled: bool) void;
pub extern fn SDL_JoystickEventsEnabled() bool;
pub extern fn SDL_UpdateJoysticks() void;
pub extern fn SDL_GetJoystickAxis(joystick: ?*SDL_Joystick, axis: c_int) i16;
pub extern fn SDL_GetJoystickAxisInitialState(joystick: ?*SDL_Joystick, axis: c_int, state: ?*i16) bool;
pub extern fn SDL_GetJoystickBall(joystick: ?*SDL_Joystick, ball: c_int, dx: ?*c_int, dy: ?*c_int) bool;
pub extern fn SDL_GetJoystickHat(joystick: ?*SDL_Joystick, hat: c_int) u8;

pub const SDL_HAT_CENTERED: u8 = 0x00;
pub const SDL_HAT_UP: u8 = 0x01;
pub const SDL_HAT_RIGHT: u8 = 0x02;
pub const SDL_HAT_DOWN: u8 = 0x04;
pub const SDL_HAT_LEFT: u8 = 0x08;
pub const SDL_HAT_RIGHTUP: u8 = 0x03;
pub const SDL_HAT_RIGHTDOWN: u8 = 0x06;
pub const SDL_HAT_LEFTUP: u8 = 0x09;
pub const SDL_HAT_LEFTDOWN: u8 = 0x0C;

pub extern fn SDL_GetJoystickButton(joystick: ?*SDL_Joystick, button: c_int) bool;
pub extern fn SDL_RumbleJoystick(joystick: ?*SDL_Joystick, low_frequency_rumble: u16, high_frequency_rumble: u16, duration_ms: u32) bool;
pub extern fn SDL_RumbleJoystickTriggers(joystick: ?*SDL_Joystick, left_rumble: u16, right_rumble: u16, duration_ms: u32) bool;
pub extern fn SDL_SetJoystickLED(joystick: ?*SDL_Joystick, red: u8, green: u8, blue: u8) bool;
pub extern fn SDL_SendJoystickEffect(joystick: ?*SDL_Joystick, data: ?*const anyopaque, size: c_int) bool;
pub extern fn SDL_CloseJoystick(joystick: ?*SDL_Joystick) void;
pub extern fn SDL_GetJoystickConnectionState(joystick: ?*SDL_Joystick) SDL_JoystickConnectionState;
pub extern fn SDL_GetJoystickPowerInfo(joystick: ?*SDL_Joystick, percent: ?*c_int) SDL_PowerState;
