//! Haptics (`SDL_haptic.h`): force feedback on joysticks, wheels and
//! mice, from a simple rumble to effects shaped in time and direction.
//!
//! Start the haptic subsystem (`zplatform.InitFlags.haptic`; on Linux it needs libudev,
//! and fails to start without it), then open a device:
//! by its ID from `getHaptics`, from an open joystick
//! (`openFromJoystick`), or from the mouse. Each open device is a
//! `Haptic`. The simplest use is a rumble:
//!
//!     const device = try haptic.openFromJoystick(joystick);
//!     defer device.close();
//!     try device.initRumble();
//!     try device.playRumble(0.5, .fromMilliseconds(250));
//!
//! An effect is described by an `Effect`, SDL's `SDL_HapticEffect` union,
//! one variant per kind, written as a literal with each kind's type
//! filled in by default:
//!
//!     const kick: haptic.Effect = .{ .constant = .{ .length = .fromRaw(200), .level = 0x6000 } };
//!     const id = try device.createEffect(&kick);
//!     try device.runEffect(id, 1);
//!
//! A gamepad's rumble does not go through here: it is the gamepad's (and
//! the joystick's) own call, which needs no haptic device, and SDL opens
//! no haptic device for a gamepad (`isJoystickHaptic` is false for one).
//!
//! Threads. SDL documents no thread rule for this header; the rules here
//! are read from SDL's source (`ci/ledger.zon`, families `haptic-list`,
//! `haptic-fixed` and `haptic-device`):
//!
//! - listing, naming, opening, looking up and closing a device walk SDL's
//!   unlocked list of open devices, which the platform's backend rewrites
//!   while events are pumped: these belong on the main thread and check it
//!   in safe builds;
//! - what a device's open fixed (its ID, name, features, effect and axis
//!   counts) any thread may read;
//! - everything that drives the device (effects, gain, autocenter, pause,
//!   rumble) is one thread at a time per device, unlocked: a `Haptic`
//!   records the thread that opened it, and those calls check it in safe
//!   builds (`thread_class.Owner`).
//!
//! A device that is unplugged while open is reported by nothing distinct:
//! SDL 3.4.22 sends no event for it (the backends say "TODO: Send a haptic
//! remove event?"), the handle stays valid until it is closed, and each call
//! that drives the device fails with `error.SdlFailed` as the platform
//! refuses it. A device opened from a joystick goes with the joystick, so
//! the joystick's `SDL_EVENT_JOYSTICK_REMOVED`
//! (`error.Recoverable.joystick_removed`) is the signal. `getHaptics` no
//! longer lists the ID of a device that is gone.

const std = @import("std");
const c = @import("c.zig");
const aegis = @import("aegis");
const err = @import("error.zig");
const ownership = @import("ownership.zig");
const mirror = @import("mirror.zig");
const span = @import("span.zig");
const thread_class = @import("thread/class.zig");
const timer = @import("timer.zig");
const Joystick = @import("joystick.zig").Joystick;

const Error = err.Error;

/// A haptic device's ID, as SDL's `SDL_HapticID`. It names one device
/// while it stays connected and is never reused while the program runs; a
/// device unplugged and plugged in again has a new one. 0 is no device.
pub const Id = enum(c.haptic.SDL_HapticID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.haptic.SDL_HapticID;

    /// The device's name. Fails for an ID that names no device, and for a
    /// device whose backend reports no name. Call it on the main thread.
    ///
    /// The string is SDL's copy for the calling thread, allocated once per
    /// distinct name. It stays valid until the thread exits or SDL quits on
    /// it.
    pub fn getName(self: Id) Error![:0]const u8 {
        thread_class.main();
        return ownership.borrowed(c.haptic.SDL_GetHapticNameForID(@backingInt(self))) orelse error.SdlFailed;
    }

    /// Opens the device, as the calling thread's (`Haptic`). SDL sets the
    /// gain to 100 and turns autocenter off where the device has them.
    /// SDL counts opens: a device opened again is the same SDL device, and
    /// it stays open until each open has its `close`. Fails for an ID
    /// that names no device. Call it on the main thread.
    pub fn open(self: Id) Error!Haptic {
        thread_class.main();
        return .fromRaw(try err.nonNull(c.haptic.SDL_OpenHaptic(@backingInt(self))));
    }

    /// The open device with this ID, or null when it is not open. This is a
    /// lookup: it neither opens the device nor counts an open, so it is not
    /// the caller's to close. The `Haptic` is the calling thread's. Call it
    /// on the main thread.
    pub fn getHaptic(self: Id) ?Haptic {
        thread_class.main();
        const raw = c.haptic.SDL_GetHapticFromID(@backingInt(self)) orelse return null;
        return .fromRaw(raw);
    }
};

/// An effect's ID on its device, as SDL's `SDL_HapticEffectID`: what
/// `Haptic.createEffect` returns, valid on that device until
/// `Haptic.destroyEffect` or `Haptic.close`.
pub const EffectId = enum(c.haptic.SDL_HapticEffectID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.haptic.SDL_HapticEffectID;
};

/// The `length` that lasts until the effect is stopped, and the
/// `iterations` that repeat until then: SDL's `SDL_HAPTIC_INFINITY`. A ramp
/// takes no infinite length.
pub const infinity: u32 = c.haptic.SDL_HAPTIC_INFINITY;

/// `infinity` as an effect's `length`.
pub const infinite_length: timer.Milliseconds = .fromRaw(infinity);

/// The kinds of effect, as SDL's `SDL_HapticEffectType`: one bit each.
/// What `Effect.type` reads; a device's kinds are `EffectTypes`.
///
/// SDL's `SDL_HAPTIC_RESERVED1` to `SDL_HAPTIC_RESERVED3` are bits SDL
/// keeps for later and names no effect with, so they are no field.
pub const EffectType = enum(c.haptic.SDL_HapticEffectType) {
    /// A constant force (`Constant`).
    constant = c.haptic.SDL_HAPTIC_CONSTANT,
    /// A sine wave (`Periodic`).
    sine = c.haptic.SDL_HAPTIC_SINE,
    /// A square wave (`Periodic`).
    square = c.haptic.SDL_HAPTIC_SQUARE,
    /// A triangle wave (`Periodic`).
    triangle = c.haptic.SDL_HAPTIC_TRIANGLE,
    /// A sawtooth wave rising (`Periodic`).
    sawtoothup = c.haptic.SDL_HAPTIC_SAWTOOTHUP,
    /// A sawtooth wave falling (`Periodic`).
    sawtoothdown = c.haptic.SDL_HAPTIC_SAWTOOTHDOWN,
    /// A force from one level to another (`Ramp`).
    ramp = c.haptic.SDL_HAPTIC_RAMP,
    /// A force from the axes' position (`Condition`).
    spring = c.haptic.SDL_HAPTIC_SPRING,
    /// A force from the axes' velocity (`Condition`).
    damper = c.haptic.SDL_HAPTIC_DAMPER,
    /// A force from the axes' acceleration (`Condition`).
    inertia = c.haptic.SDL_HAPTIC_INERTIA,
    /// A force from the axes' movement (`Condition`).
    friction = c.haptic.SDL_HAPTIC_FRICTION,
    /// A controller's two rumble motors (`LeftRight`).
    leftright = c.haptic.SDL_HAPTIC_LEFTRIGHT,
    /// A force the app samples itself (`Custom`).
    custom = c.haptic.SDL_HAPTIC_CUSTOM,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.haptic.SDL_HapticEffectType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_HAPTIC_";
    /// SDL's constants of the type with the prefix and no field here: the
    /// reserved bits.
    pub const raw_omitted = .{ "SDL_HAPTIC_RESERVED1", "SDL_HAPTIC_RESERVED2", "SDL_HAPTIC_RESERVED3" };
};

/// A set of effect kinds, as SDL's `SDL_HapticEffectType` bits: the low 16
/// bits of a device's `Features`.
pub const EffectTypes = packed struct(c.haptic.SDL_HapticEffectType) {
    /// `EffectType.constant`.
    constant: bool = false,
    /// `EffectType.sine`.
    sine: bool = false,
    /// `EffectType.square`.
    square: bool = false,
    /// `EffectType.triangle`.
    triangle: bool = false,
    /// `EffectType.sawtoothup`.
    sawtoothup: bool = false,
    /// `EffectType.sawtoothdown`.
    sawtoothdown: bool = false,
    /// `EffectType.ramp`.
    ramp: bool = false,
    /// `EffectType.spring`.
    spring: bool = false,
    /// `EffectType.damper`.
    damper: bool = false,
    /// `EffectType.inertia`.
    inertia: bool = false,
    /// `EffectType.friction`.
    friction: bool = false,
    /// `EffectType.leftright`.
    leftright: bool = false,
    /// SDL's reserved bits, `SDL_HAPTIC_RESERVED1` to `SDL_HAPTIC_RESERVED3`.
    reserved_12_14: u3 = 0,
    /// `EffectType.custom`.
    custom: bool = false,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.haptic.SDL_HapticEffectType;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_HAPTIC_";
    /// SDL's constants with the prefix and no flag here: the reserved bits.
    pub const raw_omitted = .{ "SDL_HAPTIC_RESERVED1", "SDL_HAPTIC_RESERVED2", "SDL_HAPTIC_RESERVED3" };

    /// Whether the set holds `kind`.
    pub fn has(self: EffectTypes, kind: EffectType) bool {
        return @backingInt(self) & @backingInt(kind) != 0;
    }
};

/// What a device can do, as the `Uint32` SDL's `SDL_GetHapticFeatures`
/// returns: the effect kinds in the low 16 bits, then the features that are
/// no effect.
///
/// SDL's `SDL_HAPTIC_INFINITY` shares the prefix and the type, and is a
/// length, not a feature, so it is no field.
pub const Features = packed struct(u32) {
    /// The effect kinds the device plays.
    effects: EffectTypes = .{},
    /// `Haptic.setGain` works.
    gain: bool = false,
    /// `Haptic.setAutocenter` works.
    autocenter: bool = false,
    /// `Haptic.getEffectStatus` works.
    status: bool = false,
    /// `Haptic.pause` and `Haptic.unpause` work.
    pause: bool = false,
    /// Bits SDL defines nothing for.
    reserved_20_31: u12 = 0,

    /// SDL's type, which this one mirrors bit for bit: the return type of
    /// `SDL_GetHapticFeatures`, of which `SDL_HAPTIC_GAIN` and the rest
    /// are bits.
    pub const Raw = u32;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_HAPTIC_";
    /// SDL's constants with the prefix and no flag here: a length.
    pub const raw_omitted = .{"SDL_HAPTIC_INFINITY"};
};

/// How an effect's direction is written, as SDL's
/// `SDL_HapticDirectionType`.
pub const DirectionType = enum(c.haptic.SDL_HapticDirectionType) {
    /// `dir[0]` is hundredths of a degree, clockwise from north (away from
    /// the user): 9000 is east.
    polar = c.haptic.SDL_HAPTIC_POLAR,
    /// `dir` is a vector on x, y and z: north is (0, -1, 0), east
    /// (1, 0, 0). Only its direction counts.
    cartesian = c.haptic.SDL_HAPTIC_CARTESIAN,
    /// `dir[0]` is hundredths of a degree from (1, 0) towards (0, 1), and
    /// `dir[1]` hundredths of a degree towards (0, 0, 1), for a device with
    /// three axes.
    spherical = c.haptic.SDL_HAPTIC_SPHERICAL,
    /// The first axis of a steering wheel; `dir` is not read.
    steering_axis = c.haptic.SDL_HAPTIC_STEERING_AXIS,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.haptic.SDL_HapticDirectionType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_HAPTIC_";
};

/// Where an effect's force comes from, as SDL's `SDL_HapticDirection`: the
/// direction the user pushes against, not the one the force pushes. The
/// default is north, polar.
pub const Direction = extern struct {
    /// How `dir` is written.
    type: DirectionType = .polar,
    /// The direction, as `type` says.
    dir: [3]i32 = .{ 0, 0, 0 },

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.haptic.SDL_HapticDirection;
};

/// SDL's 16 effect-type constants, by name, in bit order.
const effect_type_constants = [_][]const u8{
    "SDL_HAPTIC_CONSTANT",   "SDL_HAPTIC_SINE",         "SDL_HAPTIC_SQUARE",    "SDL_HAPTIC_TRIANGLE",
    "SDL_HAPTIC_SAWTOOTHUP", "SDL_HAPTIC_SAWTOOTHDOWN", "SDL_HAPTIC_RAMP",      "SDL_HAPTIC_SPRING",
    "SDL_HAPTIC_DAMPER",     "SDL_HAPTIC_INERTIA",      "SDL_HAPTIC_FRICTION",  "SDL_HAPTIC_LEFTRIGHT",
    "SDL_HAPTIC_RESERVED1",  "SDL_HAPTIC_RESERVED2",    "SDL_HAPTIC_RESERVED3", "SDL_HAPTIC_CUSTOM",
};

/// The effect-type constants but those in `kept`: what the type of one
/// kind of effect leaves out, since it takes only its own.
fn allBut(comptime kept: []const []const u8) []const []const u8 {
    return comptime blk: {
        var omitted: []const []const u8 = &.{};
        for (effect_type_constants) |name| {
            var keep = false;
            for (kept) |k| keep = keep or std.mem.eql(u8, k, name);
            if (!keep) omitted = omitted ++ .{name};
        }
        break :blk omitted;
    };
}

/// The type of a `Constant`: `EffectType.constant`, its one value. Its
/// `raw_omitted` lists every other effect type, which it does not take.
pub const ConstantType = enum(c.haptic.SDL_HapticEffectType) {
    /// `SDL_HAPTIC_CONSTANT`.
    constant = c.haptic.SDL_HAPTIC_CONSTANT,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.haptic.SDL_HapticEffectType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_HAPTIC_";
    /// Every other effect type.
    pub const raw_omitted = allBut(&.{"SDL_HAPTIC_CONSTANT"});
};

/// The wave of a `Periodic`. Its `raw_omitted` lists every effect type
/// that is no wave.
pub const PeriodicType = enum(c.haptic.SDL_HapticEffectType) {
    /// `SDL_HAPTIC_SINE`.
    sine = c.haptic.SDL_HAPTIC_SINE,
    /// `SDL_HAPTIC_SQUARE`.
    square = c.haptic.SDL_HAPTIC_SQUARE,
    /// `SDL_HAPTIC_TRIANGLE`.
    triangle = c.haptic.SDL_HAPTIC_TRIANGLE,
    /// `SDL_HAPTIC_SAWTOOTHUP`.
    sawtoothup = c.haptic.SDL_HAPTIC_SAWTOOTHUP,
    /// `SDL_HAPTIC_SAWTOOTHDOWN`.
    sawtoothdown = c.haptic.SDL_HAPTIC_SAWTOOTHDOWN,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.haptic.SDL_HapticEffectType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_HAPTIC_";
    /// Every effect type that is no wave.
    pub const raw_omitted = allBut(&.{ "SDL_HAPTIC_SINE", "SDL_HAPTIC_SQUARE", "SDL_HAPTIC_TRIANGLE", "SDL_HAPTIC_SAWTOOTHUP", "SDL_HAPTIC_SAWTOOTHDOWN" });
};

/// What a `Condition` reads of the axes. Its `raw_omitted` lists every
/// effect type that is no condition.
pub const ConditionType = enum(c.haptic.SDL_HapticEffectType) {
    /// The position: `SDL_HAPTIC_SPRING`.
    spring = c.haptic.SDL_HAPTIC_SPRING,
    /// The velocity: `SDL_HAPTIC_DAMPER`.
    damper = c.haptic.SDL_HAPTIC_DAMPER,
    /// The acceleration: `SDL_HAPTIC_INERTIA`.
    inertia = c.haptic.SDL_HAPTIC_INERTIA,
    /// The movement: `SDL_HAPTIC_FRICTION`.
    friction = c.haptic.SDL_HAPTIC_FRICTION,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.haptic.SDL_HapticEffectType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_HAPTIC_";
    /// Every effect type that is no condition.
    pub const raw_omitted = allBut(&.{ "SDL_HAPTIC_SPRING", "SDL_HAPTIC_DAMPER", "SDL_HAPTIC_INERTIA", "SDL_HAPTIC_FRICTION" });
};

/// The type of a `Ramp`: `EffectType.ramp`, its one value. Its
/// `raw_omitted` lists every other effect type.
pub const RampType = enum(c.haptic.SDL_HapticEffectType) {
    /// `SDL_HAPTIC_RAMP`.
    ramp = c.haptic.SDL_HAPTIC_RAMP,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.haptic.SDL_HapticEffectType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_HAPTIC_";
    /// Every other effect type.
    pub const raw_omitted = allBut(&.{"SDL_HAPTIC_RAMP"});
};

/// The type of a `LeftRight`: `EffectType.leftright`, its one value. Its
/// `raw_omitted` lists every other effect type.
pub const LeftRightType = enum(c.haptic.SDL_HapticEffectType) {
    /// `SDL_HAPTIC_LEFTRIGHT`.
    leftright = c.haptic.SDL_HAPTIC_LEFTRIGHT,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.haptic.SDL_HapticEffectType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_HAPTIC_";
    /// Every other effect type.
    pub const raw_omitted = allBut(&.{"SDL_HAPTIC_LEFTRIGHT"});
};

/// The type of a `Custom`: `EffectType.custom`, its one value. Its
/// `raw_omitted` lists every other effect type.
pub const CustomType = enum(c.haptic.SDL_HapticEffectType) {
    /// `SDL_HAPTIC_CUSTOM`.
    custom = c.haptic.SDL_HAPTIC_CUSTOM,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.haptic.SDL_HapticEffectType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_HAPTIC_";
    /// Every other effect type.
    pub const raw_omitted = allBut(&.{"SDL_HAPTIC_CUSTOM"});
};

// Every effect but `LeftRight` shares SDL's replay, trigger and (but
// `Condition`) envelope fields, documented once here:
//
// - `length`: how long the effect plays, or `infinite_length`;
// - `delay`: milliseconds before it starts;
// - `button`: the button, from 1, that triggers it, or 0 for none (many
//   devices have no triggers);
// - `interval`: milliseconds before the button may trigger it again;
// - `attack_length`, `attack_level`: milliseconds to rise from
//   `attack_level` to the effect's level at its start;
// - `fade_length`, `fade_level`: milliseconds to fall to `fade_level` at
//   its end. With `attack_length` and `fade_level` both 0 there is no
//   envelope.
//
// Levels and magnitudes go to 0x7FFF; SDL's own rumble plays 0x4000.

/// A constant force, as SDL's `SDL_HapticConstant`.
pub const Constant = extern struct {
    /// Always `constant`.
    type: ConstantType = .constant,
    /// Where the force comes from.
    direction: Direction = .{},
    /// How long it plays.
    length: timer.Milliseconds,
    /// Milliseconds before it starts.
    delay: u16 = 0,
    /// The trigger button, or 0.
    button: u16 = 0,
    /// Milliseconds before the button triggers it again.
    interval: u16 = 0,
    /// The force, negative for the opposite direction.
    level: i16,
    /// Milliseconds of the attack.
    attack_length: u16 = 0,
    /// The level the attack starts from.
    attack_level: u16 = 0,
    /// Milliseconds of the fade.
    fade_length: u16 = 0,
    /// The level the fade ends at.
    fade_level: u16 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.haptic.SDL_HapticConstant;
};

/// A wave, as SDL's `SDL_HapticPeriodic`.
pub const Periodic = extern struct {
    /// The wave's shape.
    type: PeriodicType,
    /// Where the force comes from.
    direction: Direction = .{},
    /// How long it plays.
    length: timer.Milliseconds,
    /// Milliseconds before it starts.
    delay: u16 = 0,
    /// The trigger button, or 0.
    button: u16 = 0,
    /// Milliseconds before the button triggers it again.
    interval: u16 = 0,
    /// The wave's period, in milliseconds.
    period: u16,
    /// Its peak; a negative one shifts the phase by half a period.
    magnitude: i16,
    /// Its mean.
    offset: i16 = 0,
    /// Its phase shift, in hundredths of a degree: 9000 is a quarter
    /// period.
    phase: u16 = 0,
    /// Milliseconds of the attack.
    attack_length: u16 = 0,
    /// The level the attack starts from.
    attack_level: u16 = 0,
    /// Milliseconds of the fade.
    fade_length: u16 = 0,
    /// The level the fade ends at.
    fade_level: u16 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.haptic.SDL_HapticPeriodic;
};

/// A force from the axes' state, as SDL's `SDL_HapticCondition`. Each
/// array holds the x, y and z axes; "right" is an axis's positive side and
/// "left" its negative one. The direction is the axes', so `direction` is
/// not read.
pub const Condition = extern struct {
    /// What the force follows.
    type: ConditionType,
    /// Not read for a condition.
    direction: Direction = .{},
    /// How long it plays.
    length: timer.Milliseconds,
    /// Milliseconds before it starts.
    delay: u16 = 0,
    /// The trigger button, or 0.
    button: u16 = 0,
    /// Milliseconds before the button triggers it again.
    interval: u16 = 0,
    /// The level on each axis's positive side, up to 0xFFFF.
    right_sat: [3]u16 = .{ 0, 0, 0 },
    /// The level on each axis's negative side, up to 0xFFFF.
    left_sat: [3]u16 = .{ 0, 0, 0 },
    /// How fast the force grows towards each axis's positive side.
    right_coeff: [3]i16 = .{ 0, 0, 0 },
    /// How fast the force grows towards each axis's negative side.
    left_coeff: [3]i16 = .{ 0, 0, 0 },
    /// The dead zone's size on each axis, up to 0xFFFF (the whole axis).
    deadband: [3]u16 = .{ 0, 0, 0 },
    /// The dead zone's centre on each axis.
    center: [3]i16 = .{ 0, 0, 0 },

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.haptic.SDL_HapticCondition;
};

/// A force from one level to another, as SDL's `SDL_HapticRamp`. Its
/// length cannot be `infinite_length`.
pub const Ramp = extern struct {
    /// Always `ramp`.
    type: RampType = .ramp,
    /// Where the force comes from.
    direction: Direction = .{},
    /// How long it plays.
    length: timer.Milliseconds,
    /// Milliseconds before it starts.
    delay: u16 = 0,
    /// The trigger button, or 0.
    button: u16 = 0,
    /// Milliseconds before the button triggers it again.
    interval: u16 = 0,
    /// The level it starts at.
    start: i16,
    /// The level it ends at.
    end: i16,
    /// Milliseconds of the attack.
    attack_length: u16 = 0,
    /// The level the attack starts from.
    attack_level: u16 = 0,
    /// Milliseconds of the fade.
    fade_length: u16 = 0,
    /// The level the fade ends at.
    fade_level: u16 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.haptic.SDL_HapticRamp;
};

/// A controller's two rumble motors, as SDL's `SDL_HapticLeftRight`: the
/// large (left, low-frequency) one and the small (right, high-frequency)
/// one.
pub const LeftRight = extern struct {
    /// Always `leftright`.
    type: LeftRightType = .leftright,
    /// How long it plays.
    length: timer.Milliseconds,
    /// The large motor's strength.
    large_magnitude: u16,
    /// The small motor's strength.
    small_magnitude: u16,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.haptic.SDL_HapticLeftRight;
};

/// A force the app samples, as SDL's `SDL_HapticCustom`: `samples` values
/// for each of `channels` axes, one every `period` milliseconds. With one
/// channel the force turns with `direction`. Set `data`, `channels` and
/// `samples` together with `setData`.
pub const Custom = extern struct {
    /// Always `custom`.
    type: CustomType = .custom,
    /// Where the force comes from, with one channel.
    direction: Direction = .{},
    /// How long it plays.
    length: timer.Milliseconds,
    /// Milliseconds before it starts.
    delay: u16 = 0,
    /// The trigger button, or 0.
    button: u16 = 0,
    /// Milliseconds before the button triggers it again.
    interval: u16 = 0,
    /// The axes the samples are for, at least one.
    channels: u8 = 1,
    /// Milliseconds between samples.
    period: u16,
    /// The samples for each channel.
    samples: u16 = 0,
    /// `channels * samples` values, channel by channel within each sample,
    /// which SDL reads while it creates or updates the effect (the backends
    /// copy them). SDL's field is mutable; SDL writes none.
    data: ?[*]u16 = null,
    /// Milliseconds of the attack.
    attack_length: u16 = 0,
    /// The level the attack starts from.
    attack_level: u16 = 0,
    /// Milliseconds of the fade.
    fade_length: u16 = 0,
    /// The level the fade ends at.
    fade_level: u16 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.haptic.SDL_HapticCustom;

    /// Points `data` at `values`, a whole number of samples of `channels`
    /// values each, and sets `channels` and `samples` to match. `values`
    /// must outlive the `createEffect` or `updateEffect` call that reads
    /// it; it is mutable only because SDL's field is, and SDL writes
    /// nothing to it. A `channels` of 0, or `values` that are no whole
    /// number of samples, stops the program, in every build; more samples
    /// than SDL's `Uint16` counts fail with `error.TooLong`.
    pub fn setData(self: *Custom, channels: u8, values: []u16) err.TooLong!void {
        aegis.assert.invariant(channels > 0 and values.len % channels == 0, "zplatform.haptic.Custom.setData: the values are no whole number of samples of `channels` each");
        self.samples = aegis.int.cast(u16, values.len / channels) catch return error.TooLong;
        self.channels = channels;
        self.data = values.ptr;
    }
};

/// An effect, as SDL's `SDL_HapticEffect`: one variant per kind, each with
/// its `type` first, so `type` reads the kind of any of them. Write one as
/// a literal of its variant, whose type is filled in by default where the
/// kind has one type:
///
///     const wave: haptic.Effect = .{ .periodic = .{ .type = .sine, .length = .fromRaw(500), .period = 100, .magnitude = 0x4000 } };
///
/// It is SDL's bytes, so a wrapper passes a pointer to it as it is.
pub const Effect = extern union {
    /// The kind, whatever the variant.
    type: EffectType,
    /// A constant force.
    constant: Constant,
    /// A wave.
    periodic: Periodic,
    /// A force from the axes' state.
    condition: Condition,
    /// A ramp.
    ramp: Ramp,
    /// A rumble on two motors.
    leftright: LeftRight,
    /// A sampled force.
    custom: Custom,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.haptic.SDL_HapticEffect;

    fn toRaw(self: *const Effect) *const c.haptic.SDL_HapticEffect {
        return mirror.cast(*const c.haptic.SDL_HapticEffect, self);
    }
};

/// An open haptic device: SDL's `SDL_Haptic` and, in safe builds, the
/// thread that opened it. SDL lets one thread at a time drive a device, so
/// the calls that drive it check that thread (`thread_class.Owner`); the
/// reads of what the device's open fixed check nothing.
///
/// The caller that opens a device closes it with `close`, on the main
/// thread. Quitting the haptic subsystem closes every device, after which
/// none may be used.
pub const Haptic = struct {
    /// SDL's device.
    handle: *c.haptic.SDL_Haptic,
    /// The thread that opened it. Zero-sized in ReleaseFast and
    /// ReleaseSmall.
    owner: thread_class.Owner,

    /// The device SDL's pointer stands for, as the calling thread's.
    pub fn fromRaw(raw: *c.haptic.SDL_Haptic) Haptic {
        return .{ .handle = raw, .owner = .current() };
    }

    /// Closes the device: one open fewer, and the device goes, with its
    /// effects, when none is left. Call it on the main thread.
    pub fn close(self: Haptic) void {
        thread_class.main();
        c.haptic.SDL_CloseHaptic(self.handle);
    }

    /// The device's ID. Fails for a device that is not open.
    pub fn getId(self: Haptic) Error!Id {
        return @fromBackingInt(try err.nonZero(c.haptic.SDL_GetHapticID(self.handle)));
    }

    /// The device's name. Fails for a device that is not open, and for one
    /// whose backend reports no name.
    ///
    /// The string is SDL's copy for the calling thread, allocated once per
    /// distinct name. It stays valid until the thread exits or SDL quits on
    /// it.
    pub fn getName(self: Haptic) Error![:0]const u8 {
        return ownership.borrowed(c.haptic.SDL_GetHapticName(self.handle)) orelse error.SdlFailed;
    }

    /// The most effects the device holds at once. Fails for a device that
    /// is not open. Some platforms report a guess.
    pub fn getMaxEffects(self: Haptic) Error!usize {
        return ownership.fromCount(try err.nonNegative(c.haptic.SDL_GetMaxHapticEffects(self.handle)));
    }

    /// The most effects the device plays at once. Fails for a device that
    /// is not open. Some platforms report a guess.
    pub fn getMaxEffectsPlaying(self: Haptic) Error!usize {
        return ownership.fromCount(try err.nonNegative(c.haptic.SDL_GetMaxHapticEffectsPlaying(self.handle)));
    }

    /// What the device can do. None for a device that is not open.
    pub fn getFeatures(self: Haptic) Features {
        return @fromBackingInt(c.haptic.SDL_GetHapticFeatures(self.handle));
    }

    /// The device's axes, which an effect's `Direction` turns among. Fails
    /// for a device that is not open.
    pub fn getNumAxes(self: Haptic) Error!usize {
        return ownership.fromCount(try err.nonNegative(c.haptic.SDL_GetNumHapticAxes(self.handle)));
    }

    /// Whether the device plays `effect`'s kind. False for a device that
    /// is not open.
    pub fn effectSupported(self: Haptic, effect: *const Effect) bool {
        return c.haptic.SDL_HapticEffectSupported(self.handle, effect.toRaw());
    }

    /// Uploads `effect` to the device, ready to run. SDL copies it. Fails
    /// for a kind the device does not play, and when the device holds no
    /// more effects. Call it on the thread that opened the device.
    pub fn createEffect(self: Haptic, effect: *const Effect) Error!EffectId {
        self.owner.check();
        return @fromBackingInt(try err.nonNegative(c.haptic.SDL_CreateHapticEffect(self.handle, effect.toRaw())));
    }

    /// Replaces effect `id`'s parameters with `effect`'s, of the same kind
    /// and type, even while it runs; its direction and trigger may not
    /// change on every device. Fails for another kind or type, and for an
    /// ID the device does not hold. Call it on the thread that opened the
    /// device.
    pub fn updateEffect(self: Haptic, id: EffectId, effect: *const Effect) Error!void {
        self.owner.check();
        return err.ok(c.haptic.SDL_UpdateHapticEffect(self.handle, @backingInt(id), effect.toRaw()));
    }

    /// Runs effect `id` `iterations` times, or until stopped for
    /// `infinity`. The envelope is not repeated: an attack and a fade play
    /// once each. Fails for an ID the device does not hold. Call it on the
    /// thread that opened the device.
    pub fn runEffect(self: Haptic, id: EffectId, iterations: u32) Error!void {
        self.owner.check();
        return err.ok(c.haptic.SDL_RunHapticEffect(self.handle, @backingInt(id), iterations));
    }

    /// Stops effect `id`. Fails for an ID the device does not hold. Call it
    /// on the thread that opened the device.
    pub fn stopEffect(self: Haptic, id: EffectId) Error!void {
        self.owner.check();
        return err.ok(c.haptic.SDL_StopHapticEffect(self.handle, @backingInt(id)));
    }

    /// Stops effect `id` and removes it from the device, freeing its slot.
    /// An ID the device does not hold is ignored. Call it on the thread
    /// that opened the device.
    pub fn destroyEffect(self: Haptic, id: EffectId) void {
        self.owner.check();
        c.haptic.SDL_DestroyHapticEffect(self.handle, @backingInt(id));
    }

    /// Whether effect `id` is playing. Fails where the device cannot say
    /// (`Features.status`) and for an ID the device does not hold.
    ///
    /// SDL returns false both for "not playing" and for a failure, and
    /// clears its message before it asks the device, so a failure is the
    /// false that comes with a message: the wrapper clears the message
    /// first too and reads it after. Call it on the thread that opened the
    /// device.
    pub fn getEffectStatus(self: Haptic, id: EffectId) Error!bool {
        self.owner.check();
        err.clearError();
        if (c.haptic.SDL_GetHapticEffectStatus(self.handle, @backingInt(id))) return true;
        if (err.lastError().len != 0) return error.SdlFailed;
        return false;
    }

    /// Sets the device's overall strength, from 0 to 100; the environment
    /// variable `SDL_HAPTIC_GAIN_MAX` scales it. Fails where the device has
    /// no gain (`Features.gain`) and for a gain past 100. Call it on the
    /// thread that opened the device.
    pub fn setGain(self: Haptic, gain: c_int) Error!void {
        self.owner.check();
        return err.ok(c.haptic.SDL_SetHapticGain(self.handle, gain));
    }

    /// Sets how strongly the device pulls back to its centre, from 0 (off)
    /// to 100. Fails where the device has no autocenter
    /// (`Features.autocenter`) and for a value past 100. Call it on the
    /// thread that opened the device.
    pub fn setAutocenter(self: Haptic, autocenter: c_int) Error!void {
        self.owner.check();
        return err.ok(c.haptic.SDL_SetHapticAutocenter(self.handle, autocenter));
    }

    /// Pauses the device: its effects stop until `unpause`. No effect may be
    /// created, updated or destroyed while it is paused. Fails where the
    /// device cannot pause (`Features.pause`). Call it on the thread that
    /// opened the device.
    pub fn pause(self: Haptic) Error!void {
        self.owner.check();
        return err.ok(c.haptic.SDL_PauseHaptic(self.handle));
    }

    /// Resumes a paused device: SDL's `SDL_ResumeHaptic`, named for what it
    /// undoes since `resume` is a Zig keyword. On a device that cannot pause
    /// it does nothing. Call it on the thread that opened the device.
    pub fn unpause(self: Haptic) Error!void {
        self.owner.check();
        return err.ok(c.haptic.SDL_ResumeHaptic(self.handle));
    }

    /// Stops every effect on the device. Call it on the thread that opened
    /// the device.
    pub fn stopEffects(self: Haptic) Error!void {
        self.owner.check();
        return err.ok(c.haptic.SDL_StopHapticEffects(self.handle));
    }

    /// Whether the device can rumble: whether it plays a sine wave or a
    /// left-right effect, which SDL's rumble uses. False for a device that
    /// is not open.
    pub fn rumbleSupported(self: Haptic) bool {
        return c.haptic.SDL_HapticRumbleSupported(self.handle);
    }

    /// Readies the rumble: SDL creates one effect of its own on the device
    /// (a sine wave, or a left-right effect where there is none), once.
    /// Fails where the device cannot rumble. Call it on the thread that
    /// opened the device.
    pub fn initRumble(self: Haptic) Error!void {
        self.owner.check();
        return err.ok(c.haptic.SDL_InitHapticRumble(self.handle));
    }

    /// Rumbles at `strength`, from 0 to 1 (SDL clamps it), for `length`, or
    /// until `stopRumble` or the next call for null. A length of zero or less
    /// stops the rumble, as `stopRumble` does. SDL counts whole milliseconds,
    /// a part of one as a whole.
    ///
    /// The systems have limits of their own: on macOS and Windows a rumble,
    /// one for null too, ends after 71 minutes, and on Linux one with a
    /// length after 32 seconds.
    ///
    /// Fails before `initRumble`. Call it on the thread that opened the
    /// device.
    pub fn playRumble(self: Haptic, strength: f32, length: ?std.Io.Duration) Error!void {
        self.owner.check();
        return err.ok(switch (span.rumble(length)) {
            .stop => c.haptic.SDL_StopHapticRumble(self.handle),
            .endless => c.haptic.SDL_PlayHapticRumble(self.handle, strength, c.haptic.SDL_HAPTIC_INFINITY),
            .ms => |ms| c.haptic.SDL_PlayHapticRumble(self.handle, strength, @min(ms, longest_rumble)),
        });
    }

    /// Stops the rumble. Fails before `initRumble`. Call it on the thread
    /// that opened the device.
    pub fn stopRumble(self: Haptic) Error!void {
        self.owner.check();
        return err.ok(c.haptic.SDL_StopHapticRumble(self.handle));
    }
};

/// The haptic devices connected now, empty when there are none or the
/// haptic subsystem is not running. Free the list with `deinit`. Call it on
/// the main thread.
pub fn getHaptics() Error!ownership.Owned([]const Id) {
    thread_class.main();
    var count: c_int = 0;
    const array = try err.nonNull(c.haptic.SDL_GetHaptics(&count));
    return .adopt(ownership.idSlice(Id, array, count));
}

/// Whether the mouse has force feedback.
///
/// SDL 3.4.22 answers true on macOS whenever the haptic subsystem runs,
/// mouse or no mouse: its IOKit backend reports the first device, 0, when
/// it finds no haptic mouse (src/haptic/darwin/SDL_syshaptic.c:582), where
/// the other backends report none. `openFromMouse` then fails. Call it on
/// the main thread.
pub fn isMouseHaptic() bool {
    thread_class.main();
    return c.haptic.SDL_IsMouseHaptic();
}

/// Opens the mouse's force feedback, as the calling thread's (`Haptic`).
/// Fails where the mouse has none.
///
/// SDL 3.4.22 opens the device whose ID equals the mouse's place in the
/// backend's list (src/haptic/SDL_haptic.c:288-298), not its ID: the
/// first device's place is 0, which is no ID, so a haptic mouse listed
/// first fails, and one listed later opens whichever device has that ID.
/// Call it on the main thread.
pub fn openFromMouse() Error!Haptic {
    thread_class.main();
    return .fromRaw(try err.nonNull(c.haptic.SDL_OpenHapticFromMouse()));
}

/// Whether `joystick` has force feedback of its own: a joystick SDL reads
/// through the platform's force-feedback interface (DirectInput, IOKit,
/// Linux's evdev) or a Logitech wheel. False for a gamepad, whose rumble is
/// the gamepad's own call, and for a virtual joystick. Any thread may call
/// it; SDL holds its joystick lock.
pub fn isJoystickHaptic(joystick: *Joystick) bool {
    return c.haptic.SDL_IsJoystickHaptic(joystick.toRaw());
}

/// Opens `joystick`'s force feedback, as the calling thread's (`Haptic`).
/// Opening it again gives the same SDL device and counts one more open.
/// Closing the joystick does not close the device; close the device first,
/// since some backends free it with the joystick. Fails where
/// `isJoystickHaptic` is false. Call it on the main thread.
pub fn openFromJoystick(joystick: *Joystick) Error!Haptic {
    thread_class.main();
    return .fromRaw(try err.nonNull(c.haptic.SDL_OpenHapticFromJoystick(joystick.toRaw())));
}

/// The longest rumble, in milliseconds, whose microseconds fit 32 bits. macOS
/// and Windows count in those, and SDL lets a longer one wrap to a short one
/// (src/haptic/darwin/SDL_syshaptic.c:882,
/// src/haptic/windows/SDL_dinputhaptic.c:696).
const longest_rumble = aegis.units.Duration(.microsecond, u32).fromRaw(std.math.maxInt(u32)).convert(.millisecond, u32, .down).raw();
