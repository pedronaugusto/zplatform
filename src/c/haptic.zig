//! SDL_haptic.h, SDL 3.4.22.
const SDL_Joystick = @import("joystick.zig").SDL_Joystick;

pub const SDL_Haptic = opaque {};

pub const SDL_HAPTIC_INFINITY: u32 = 4294967295;

pub const SDL_HapticEffectType = u16;
pub const SDL_HAPTIC_CONSTANT: SDL_HapticEffectType = 1 << 0;
pub const SDL_HAPTIC_SINE: SDL_HapticEffectType = 1 << 1;
pub const SDL_HAPTIC_SQUARE: SDL_HapticEffectType = 1 << 2;
pub const SDL_HAPTIC_TRIANGLE: SDL_HapticEffectType = 1 << 3;
pub const SDL_HAPTIC_SAWTOOTHUP: SDL_HapticEffectType = 1 << 4;
pub const SDL_HAPTIC_SAWTOOTHDOWN: SDL_HapticEffectType = 1 << 5;
pub const SDL_HAPTIC_RAMP: SDL_HapticEffectType = 1 << 6;
pub const SDL_HAPTIC_SPRING: SDL_HapticEffectType = 1 << 7;
pub const SDL_HAPTIC_DAMPER: SDL_HapticEffectType = 1 << 8;
pub const SDL_HAPTIC_INERTIA: SDL_HapticEffectType = 1 << 9;
pub const SDL_HAPTIC_FRICTION: SDL_HapticEffectType = 1 << 10;
pub const SDL_HAPTIC_LEFTRIGHT: SDL_HapticEffectType = 1 << 11;
pub const SDL_HAPTIC_RESERVED1: SDL_HapticEffectType = 1 << 12;
pub const SDL_HAPTIC_RESERVED2: SDL_HapticEffectType = 1 << 13;
pub const SDL_HAPTIC_RESERVED3: SDL_HapticEffectType = 1 << 14;
pub const SDL_HAPTIC_CUSTOM: SDL_HapticEffectType = 1 << 15;

// Features a device has that are not effects: bits of the `Uint32` that
// `SDL_GetHapticFeatures` returns, past the 16 bits an effect type holds.
pub const SDL_HAPTIC_GAIN: u32 = 1 << 16;
pub const SDL_HAPTIC_AUTOCENTER: u32 = 1 << 17;
pub const SDL_HAPTIC_STATUS: u32 = 1 << 18;
pub const SDL_HAPTIC_PAUSE: u32 = 1 << 19;

pub const SDL_HapticDirectionType = u8;
pub const SDL_HAPTIC_POLAR: SDL_HapticDirectionType = 0;
pub const SDL_HAPTIC_CARTESIAN: SDL_HapticDirectionType = 1;
pub const SDL_HAPTIC_SPHERICAL: SDL_HapticDirectionType = 2;
pub const SDL_HAPTIC_STEERING_AXIS: SDL_HapticDirectionType = 3;

pub const SDL_HapticEffectID = c_int;

pub const SDL_HapticDirection = extern struct {
    type: SDL_HapticDirectionType,
    dir: [3]i32,
};

pub const SDL_HapticConstant = extern struct {
    type: SDL_HapticEffectType,
    direction: SDL_HapticDirection,
    length: u32,
    delay: u16,
    button: u16,
    interval: u16,
    level: i16,
    attack_length: u16,
    attack_level: u16,
    fade_length: u16,
    fade_level: u16,
};

pub const SDL_HapticPeriodic = extern struct {
    type: SDL_HapticEffectType,
    direction: SDL_HapticDirection,
    length: u32,
    delay: u16,
    button: u16,
    interval: u16,
    period: u16,
    magnitude: i16,
    offset: i16,
    phase: u16,
    attack_length: u16,
    attack_level: u16,
    fade_length: u16,
    fade_level: u16,
};

pub const SDL_HapticCondition = extern struct {
    type: SDL_HapticEffectType,
    direction: SDL_HapticDirection,
    length: u32,
    delay: u16,
    button: u16,
    interval: u16,
    right_sat: [3]u16,
    left_sat: [3]u16,
    right_coeff: [3]i16,
    left_coeff: [3]i16,
    deadband: [3]u16,
    center: [3]i16,
};

pub const SDL_HapticRamp = extern struct {
    type: SDL_HapticEffectType,
    direction: SDL_HapticDirection,
    length: u32,
    delay: u16,
    button: u16,
    interval: u16,
    start: i16,
    end: i16,
    attack_length: u16,
    attack_level: u16,
    fade_length: u16,
    fade_level: u16,
};

pub const SDL_HapticLeftRight = extern struct {
    type: SDL_HapticEffectType,
    length: u32,
    large_magnitude: u16,
    small_magnitude: u16,
};

pub const SDL_HapticCustom = extern struct {
    type: SDL_HapticEffectType,
    direction: SDL_HapticDirection,
    length: u32,
    delay: u16,
    button: u16,
    interval: u16,
    channels: u8,
    period: u16,
    samples: u16,
    data: ?[*]u16,
    attack_length: u16,
    attack_level: u16,
    fade_length: u16,
    fade_level: u16,
};

pub const SDL_HapticEffect = extern union {
    type: SDL_HapticEffectType,
    constant: SDL_HapticConstant,
    periodic: SDL_HapticPeriodic,
    condition: SDL_HapticCondition,
    ramp: SDL_HapticRamp,
    leftright: SDL_HapticLeftRight,
    custom: SDL_HapticCustom,
};

pub const SDL_HapticID = u32;

pub extern fn SDL_GetHaptics(count: ?*c_int) ?[*:0]SDL_HapticID;
pub extern fn SDL_GetHapticNameForID(instance_id: SDL_HapticID) ?[*:0]const u8;
pub extern fn SDL_OpenHaptic(instance_id: SDL_HapticID) ?*SDL_Haptic;
pub extern fn SDL_GetHapticFromID(instance_id: SDL_HapticID) ?*SDL_Haptic;
pub extern fn SDL_GetHapticID(haptic: ?*SDL_Haptic) SDL_HapticID;
pub extern fn SDL_GetHapticName(haptic: ?*SDL_Haptic) ?[*:0]const u8;
pub extern fn SDL_IsMouseHaptic() bool;
pub extern fn SDL_OpenHapticFromMouse() ?*SDL_Haptic;
pub extern fn SDL_IsJoystickHaptic(joystick: ?*SDL_Joystick) bool;
pub extern fn SDL_OpenHapticFromJoystick(joystick: ?*SDL_Joystick) ?*SDL_Haptic;
pub extern fn SDL_CloseHaptic(haptic: ?*SDL_Haptic) void;
pub extern fn SDL_GetMaxHapticEffects(haptic: ?*SDL_Haptic) c_int;
pub extern fn SDL_GetMaxHapticEffectsPlaying(haptic: ?*SDL_Haptic) c_int;
pub extern fn SDL_GetHapticFeatures(haptic: ?*SDL_Haptic) u32;
pub extern fn SDL_GetNumHapticAxes(haptic: ?*SDL_Haptic) c_int;
pub extern fn SDL_HapticEffectSupported(haptic: ?*SDL_Haptic, effect: ?*const SDL_HapticEffect) bool;
pub extern fn SDL_CreateHapticEffect(haptic: ?*SDL_Haptic, effect: ?*const SDL_HapticEffect) SDL_HapticEffectID;
pub extern fn SDL_UpdateHapticEffect(haptic: ?*SDL_Haptic, effect: SDL_HapticEffectID, data: ?*const SDL_HapticEffect) bool;
pub extern fn SDL_RunHapticEffect(haptic: ?*SDL_Haptic, effect: SDL_HapticEffectID, iterations: u32) bool;
pub extern fn SDL_StopHapticEffect(haptic: ?*SDL_Haptic, effect: SDL_HapticEffectID) bool;
pub extern fn SDL_DestroyHapticEffect(haptic: ?*SDL_Haptic, effect: SDL_HapticEffectID) void;
pub extern fn SDL_GetHapticEffectStatus(haptic: ?*SDL_Haptic, effect: SDL_HapticEffectID) bool;
pub extern fn SDL_SetHapticGain(haptic: ?*SDL_Haptic, gain: c_int) bool;
pub extern fn SDL_SetHapticAutocenter(haptic: ?*SDL_Haptic, autocenter: c_int) bool;
pub extern fn SDL_PauseHaptic(haptic: ?*SDL_Haptic) bool;
pub extern fn SDL_ResumeHaptic(haptic: ?*SDL_Haptic) bool;
pub extern fn SDL_StopHapticEffects(haptic: ?*SDL_Haptic) bool;
pub extern fn SDL_HapticRumbleSupported(haptic: ?*SDL_Haptic) bool;
pub extern fn SDL_InitHapticRumble(haptic: ?*SDL_Haptic) bool;
pub extern fn SDL_PlayHapticRumble(haptic: ?*SDL_Haptic, strength: f32, length: u32) bool;
pub extern fn SDL_StopHapticRumble(haptic: ?*SDL_Haptic) bool;
