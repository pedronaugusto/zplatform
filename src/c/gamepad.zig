//! SDL_gamepad.h, SDL 3.4.22.
const SDL_GUID = @import("guid.zig").SDL_GUID;
const SDL_IOStream = @import("iostream.zig").SDL_IOStream;
const SDL_Joystick = @import("joystick.zig").SDL_Joystick;
const SDL_JoystickConnectionState = @import("joystick.zig").SDL_JoystickConnectionState;
const SDL_JoystickID = @import("joystick.zig").SDL_JoystickID;
const SDL_PowerState = @import("power.zig").SDL_PowerState;
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;
const SDL_SensorType = @import("sensor.zig").SDL_SensorType;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_Gamepad = opaque {};

pub const SDL_GamepadType = CEnum;
pub const SDL_GAMEPAD_TYPE_UNKNOWN: SDL_GamepadType = 0;
pub const SDL_GAMEPAD_TYPE_STANDARD: SDL_GamepadType = 1;
pub const SDL_GAMEPAD_TYPE_XBOX360: SDL_GamepadType = 2;
pub const SDL_GAMEPAD_TYPE_XBOXONE: SDL_GamepadType = 3;
pub const SDL_GAMEPAD_TYPE_PS3: SDL_GamepadType = 4;
pub const SDL_GAMEPAD_TYPE_PS4: SDL_GamepadType = 5;
pub const SDL_GAMEPAD_TYPE_PS5: SDL_GamepadType = 6;
pub const SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_PRO: SDL_GamepadType = 7;
pub const SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_JOYCON_LEFT: SDL_GamepadType = 8;
pub const SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_JOYCON_RIGHT: SDL_GamepadType = 9;
pub const SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_JOYCON_PAIR: SDL_GamepadType = 10;
pub const SDL_GAMEPAD_TYPE_GAMECUBE: SDL_GamepadType = 11;
pub const SDL_GAMEPAD_TYPE_STEAM: SDL_GamepadType = 12;
pub const SDL_GAMEPAD_TYPE_COUNT: SDL_GamepadType = 13;

pub const SDL_GamepadButton = c_int;
pub const SDL_GAMEPAD_BUTTON_INVALID: SDL_GamepadButton = -1;
pub const SDL_GAMEPAD_BUTTON_SOUTH: SDL_GamepadButton = 0;
pub const SDL_GAMEPAD_BUTTON_EAST: SDL_GamepadButton = 1;
pub const SDL_GAMEPAD_BUTTON_WEST: SDL_GamepadButton = 2;
pub const SDL_GAMEPAD_BUTTON_NORTH: SDL_GamepadButton = 3;
pub const SDL_GAMEPAD_BUTTON_BACK: SDL_GamepadButton = 4;
pub const SDL_GAMEPAD_BUTTON_GUIDE: SDL_GamepadButton = 5;
pub const SDL_GAMEPAD_BUTTON_START: SDL_GamepadButton = 6;
pub const SDL_GAMEPAD_BUTTON_LEFT_STICK: SDL_GamepadButton = 7;
pub const SDL_GAMEPAD_BUTTON_RIGHT_STICK: SDL_GamepadButton = 8;
pub const SDL_GAMEPAD_BUTTON_LEFT_SHOULDER: SDL_GamepadButton = 9;
pub const SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER: SDL_GamepadButton = 10;
pub const SDL_GAMEPAD_BUTTON_DPAD_UP: SDL_GamepadButton = 11;
pub const SDL_GAMEPAD_BUTTON_DPAD_DOWN: SDL_GamepadButton = 12;
pub const SDL_GAMEPAD_BUTTON_DPAD_LEFT: SDL_GamepadButton = 13;
pub const SDL_GAMEPAD_BUTTON_DPAD_RIGHT: SDL_GamepadButton = 14;
pub const SDL_GAMEPAD_BUTTON_MISC1: SDL_GamepadButton = 15;
pub const SDL_GAMEPAD_BUTTON_RIGHT_PADDLE1: SDL_GamepadButton = 16;
pub const SDL_GAMEPAD_BUTTON_LEFT_PADDLE1: SDL_GamepadButton = 17;
pub const SDL_GAMEPAD_BUTTON_RIGHT_PADDLE2: SDL_GamepadButton = 18;
pub const SDL_GAMEPAD_BUTTON_LEFT_PADDLE2: SDL_GamepadButton = 19;
pub const SDL_GAMEPAD_BUTTON_TOUCHPAD: SDL_GamepadButton = 20;
pub const SDL_GAMEPAD_BUTTON_MISC2: SDL_GamepadButton = 21;
pub const SDL_GAMEPAD_BUTTON_MISC3: SDL_GamepadButton = 22;
pub const SDL_GAMEPAD_BUTTON_MISC4: SDL_GamepadButton = 23;
pub const SDL_GAMEPAD_BUTTON_MISC5: SDL_GamepadButton = 24;
pub const SDL_GAMEPAD_BUTTON_MISC6: SDL_GamepadButton = 25;
pub const SDL_GAMEPAD_BUTTON_COUNT: SDL_GamepadButton = 26;

pub const SDL_GamepadButtonLabel = CEnum;
pub const SDL_GAMEPAD_BUTTON_LABEL_UNKNOWN: SDL_GamepadButtonLabel = 0;
pub const SDL_GAMEPAD_BUTTON_LABEL_A: SDL_GamepadButtonLabel = 1;
pub const SDL_GAMEPAD_BUTTON_LABEL_B: SDL_GamepadButtonLabel = 2;
pub const SDL_GAMEPAD_BUTTON_LABEL_X: SDL_GamepadButtonLabel = 3;
pub const SDL_GAMEPAD_BUTTON_LABEL_Y: SDL_GamepadButtonLabel = 4;
pub const SDL_GAMEPAD_BUTTON_LABEL_CROSS: SDL_GamepadButtonLabel = 5;
pub const SDL_GAMEPAD_BUTTON_LABEL_CIRCLE: SDL_GamepadButtonLabel = 6;
pub const SDL_GAMEPAD_BUTTON_LABEL_SQUARE: SDL_GamepadButtonLabel = 7;
pub const SDL_GAMEPAD_BUTTON_LABEL_TRIANGLE: SDL_GamepadButtonLabel = 8;

pub const SDL_GamepadAxis = c_int;
pub const SDL_GAMEPAD_AXIS_INVALID: SDL_GamepadAxis = -1;
pub const SDL_GAMEPAD_AXIS_LEFTX: SDL_GamepadAxis = 0;
pub const SDL_GAMEPAD_AXIS_LEFTY: SDL_GamepadAxis = 1;
pub const SDL_GAMEPAD_AXIS_RIGHTX: SDL_GamepadAxis = 2;
pub const SDL_GAMEPAD_AXIS_RIGHTY: SDL_GamepadAxis = 3;
pub const SDL_GAMEPAD_AXIS_LEFT_TRIGGER: SDL_GamepadAxis = 4;
pub const SDL_GAMEPAD_AXIS_RIGHT_TRIGGER: SDL_GamepadAxis = 5;
pub const SDL_GAMEPAD_AXIS_COUNT: SDL_GamepadAxis = 6;

pub const SDL_GamepadBindingType = CEnum;
pub const SDL_GAMEPAD_BINDTYPE_NONE: SDL_GamepadBindingType = 0;
pub const SDL_GAMEPAD_BINDTYPE_BUTTON: SDL_GamepadBindingType = 1;
pub const SDL_GAMEPAD_BINDTYPE_AXIS: SDL_GamepadBindingType = 2;
pub const SDL_GAMEPAD_BINDTYPE_HAT: SDL_GamepadBindingType = 3;

pub const SDL_GamepadBinding = extern struct {
    input_type: SDL_GamepadBindingType,
    input: extern union {
        button: c_int,
        axis: extern struct {
            axis: c_int,
            axis_min: c_int,
            axis_max: c_int,
        },
        hat: extern struct {
            hat: c_int,
            hat_mask: c_int,
        },
    },
    output_type: SDL_GamepadBindingType,
    output: extern union {
        button: SDL_GamepadButton,
        axis: extern struct {
            axis: SDL_GamepadAxis,
            axis_min: c_int,
            axis_max: c_int,
        },
    },
};

pub extern fn SDL_AddGamepadMapping(mapping: ?[*:0]const u8) c_int;
pub extern fn SDL_AddGamepadMappingsFromIO(src: ?*SDL_IOStream, closeio: bool) c_int;
pub extern fn SDL_AddGamepadMappingsFromFile(file: ?[*:0]const u8) c_int;
pub extern fn SDL_ReloadGamepadMappings() bool;
pub extern fn SDL_GetGamepadMappings(count: ?*c_int) ?[*:null]?[*:0]u8;
pub extern fn SDL_GetGamepadMappingForGUID(guid: SDL_GUID) ?[*:0]u8;
pub extern fn SDL_GetGamepadMapping(gamepad: ?*SDL_Gamepad) ?[*:0]u8;
pub extern fn SDL_SetGamepadMapping(instance_id: SDL_JoystickID, mapping: ?[*:0]const u8) bool;
pub extern fn SDL_HasGamepad() bool;
pub extern fn SDL_GetGamepads(count: ?*c_int) ?[*:0]SDL_JoystickID;
pub extern fn SDL_IsGamepad(instance_id: SDL_JoystickID) bool;
pub extern fn SDL_GetGamepadNameForID(instance_id: SDL_JoystickID) ?[*:0]const u8;
pub extern fn SDL_GetGamepadPathForID(instance_id: SDL_JoystickID) ?[*:0]const u8;
pub extern fn SDL_GetGamepadPlayerIndexForID(instance_id: SDL_JoystickID) c_int;
pub extern fn SDL_GetGamepadGUIDForID(instance_id: SDL_JoystickID) SDL_GUID;
pub extern fn SDL_GetGamepadVendorForID(instance_id: SDL_JoystickID) u16;
pub extern fn SDL_GetGamepadProductForID(instance_id: SDL_JoystickID) u16;
pub extern fn SDL_GetGamepadProductVersionForID(instance_id: SDL_JoystickID) u16;
pub extern fn SDL_GetGamepadTypeForID(instance_id: SDL_JoystickID) SDL_GamepadType;
pub extern fn SDL_GetRealGamepadTypeForID(instance_id: SDL_JoystickID) SDL_GamepadType;
pub extern fn SDL_GetGamepadMappingForID(instance_id: SDL_JoystickID) ?[*:0]u8;
pub extern fn SDL_OpenGamepad(instance_id: SDL_JoystickID) ?*SDL_Gamepad;
pub extern fn SDL_GetGamepadFromID(instance_id: SDL_JoystickID) ?*SDL_Gamepad;
pub extern fn SDL_GetGamepadFromPlayerIndex(player_index: c_int) ?*SDL_Gamepad;
pub extern fn SDL_GetGamepadProperties(gamepad: ?*SDL_Gamepad) SDL_PropertiesID;

pub const SDL_PROP_GAMEPAD_CAP_MONO_LED_BOOLEAN = "SDL.joystick.cap.mono_led";
pub const SDL_PROP_GAMEPAD_CAP_RGB_LED_BOOLEAN = "SDL.joystick.cap.rgb_led";
pub const SDL_PROP_GAMEPAD_CAP_PLAYER_LED_BOOLEAN = "SDL.joystick.cap.player_led";
pub const SDL_PROP_GAMEPAD_CAP_RUMBLE_BOOLEAN = "SDL.joystick.cap.rumble";
pub const SDL_PROP_GAMEPAD_CAP_TRIGGER_RUMBLE_BOOLEAN = "SDL.joystick.cap.trigger_rumble";

pub extern fn SDL_GetGamepadID(gamepad: ?*SDL_Gamepad) SDL_JoystickID;
pub extern fn SDL_GetGamepadName(gamepad: ?*SDL_Gamepad) ?[*:0]const u8;
pub extern fn SDL_GetGamepadPath(gamepad: ?*SDL_Gamepad) ?[*:0]const u8;
pub extern fn SDL_GetGamepadType(gamepad: ?*SDL_Gamepad) SDL_GamepadType;
pub extern fn SDL_GetRealGamepadType(gamepad: ?*SDL_Gamepad) SDL_GamepadType;
pub extern fn SDL_GetGamepadPlayerIndex(gamepad: ?*SDL_Gamepad) c_int;
pub extern fn SDL_SetGamepadPlayerIndex(gamepad: ?*SDL_Gamepad, player_index: c_int) bool;
pub extern fn SDL_GetGamepadVendor(gamepad: ?*SDL_Gamepad) u16;
pub extern fn SDL_GetGamepadProduct(gamepad: ?*SDL_Gamepad) u16;
pub extern fn SDL_GetGamepadProductVersion(gamepad: ?*SDL_Gamepad) u16;
pub extern fn SDL_GetGamepadFirmwareVersion(gamepad: ?*SDL_Gamepad) u16;
pub extern fn SDL_GetGamepadSerial(gamepad: ?*SDL_Gamepad) ?[*:0]const u8;
pub extern fn SDL_GetGamepadSteamHandle(gamepad: ?*SDL_Gamepad) u64;
pub extern fn SDL_GetGamepadConnectionState(gamepad: ?*SDL_Gamepad) SDL_JoystickConnectionState;
pub extern fn SDL_GetGamepadPowerInfo(gamepad: ?*SDL_Gamepad, percent: ?*c_int) SDL_PowerState;
pub extern fn SDL_GamepadConnected(gamepad: ?*SDL_Gamepad) bool;
pub extern fn SDL_GetGamepadJoystick(gamepad: ?*SDL_Gamepad) ?*SDL_Joystick;
pub extern fn SDL_SetGamepadEventsEnabled(enabled: bool) void;
pub extern fn SDL_GamepadEventsEnabled() bool;
pub extern fn SDL_GetGamepadBindings(gamepad: ?*SDL_Gamepad, count: ?*c_int) ?[*:null]?*SDL_GamepadBinding;
pub extern fn SDL_UpdateGamepads() void;
pub extern fn SDL_GetGamepadTypeFromString(str: ?[*:0]const u8) SDL_GamepadType;
pub extern fn SDL_GetGamepadStringForType(@"type": SDL_GamepadType) ?[*:0]const u8;
pub extern fn SDL_GetGamepadAxisFromString(str: ?[*:0]const u8) SDL_GamepadAxis;
pub extern fn SDL_GetGamepadStringForAxis(axis: SDL_GamepadAxis) ?[*:0]const u8;
pub extern fn SDL_GamepadHasAxis(gamepad: ?*SDL_Gamepad, axis: SDL_GamepadAxis) bool;
pub extern fn SDL_GetGamepadAxis(gamepad: ?*SDL_Gamepad, axis: SDL_GamepadAxis) i16;
pub extern fn SDL_GetGamepadButtonFromString(str: ?[*:0]const u8) SDL_GamepadButton;
pub extern fn SDL_GetGamepadStringForButton(button: SDL_GamepadButton) ?[*:0]const u8;
pub extern fn SDL_GamepadHasButton(gamepad: ?*SDL_Gamepad, button: SDL_GamepadButton) bool;
pub extern fn SDL_GetGamepadButton(gamepad: ?*SDL_Gamepad, button: SDL_GamepadButton) bool;
pub extern fn SDL_GetGamepadButtonLabelForType(@"type": SDL_GamepadType, button: SDL_GamepadButton) SDL_GamepadButtonLabel;
pub extern fn SDL_GetGamepadButtonLabel(gamepad: ?*SDL_Gamepad, button: SDL_GamepadButton) SDL_GamepadButtonLabel;
pub extern fn SDL_GetNumGamepadTouchpads(gamepad: ?*SDL_Gamepad) c_int;
pub extern fn SDL_GetNumGamepadTouchpadFingers(gamepad: ?*SDL_Gamepad, touchpad: c_int) c_int;
pub extern fn SDL_GetGamepadTouchpadFinger(gamepad: ?*SDL_Gamepad, touchpad: c_int, finger: c_int, down: ?*bool, x: ?*f32, y: ?*f32, pressure: ?*f32) bool;
pub extern fn SDL_GamepadHasSensor(gamepad: ?*SDL_Gamepad, @"type": SDL_SensorType) bool;
pub extern fn SDL_SetGamepadSensorEnabled(gamepad: ?*SDL_Gamepad, @"type": SDL_SensorType, enabled: bool) bool;
pub extern fn SDL_GamepadSensorEnabled(gamepad: ?*SDL_Gamepad, @"type": SDL_SensorType) bool;
pub extern fn SDL_GetGamepadSensorDataRate(gamepad: ?*SDL_Gamepad, @"type": SDL_SensorType) f32;
pub extern fn SDL_GetGamepadSensorData(gamepad: ?*SDL_Gamepad, @"type": SDL_SensorType, data: ?[*]f32, num_values: c_int) bool;
pub extern fn SDL_RumbleGamepad(gamepad: ?*SDL_Gamepad, low_frequency_rumble: u16, high_frequency_rumble: u16, duration_ms: u32) bool;
pub extern fn SDL_RumbleGamepadTriggers(gamepad: ?*SDL_Gamepad, left_rumble: u16, right_rumble: u16, duration_ms: u32) bool;
pub extern fn SDL_SetGamepadLED(gamepad: ?*SDL_Gamepad, red: u8, green: u8, blue: u8) bool;
pub extern fn SDL_SendGamepadEffect(gamepad: ?*SDL_Gamepad, data: ?*const anyopaque, size: c_int) bool;
pub extern fn SDL_CloseGamepad(gamepad: ?*SDL_Gamepad) void;
pub extern fn SDL_GetGamepadAppleSFSymbolsNameForButton(gamepad: ?*SDL_Gamepad, button: SDL_GamepadButton) ?[*:0]const u8;
pub extern fn SDL_GetGamepadAppleSFSymbolsNameForAxis(gamepad: ?*SDL_Gamepad, axis: SDL_GamepadAxis) ?[*:0]const u8;
