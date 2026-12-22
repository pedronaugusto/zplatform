//! The system's battery (`SDL_power.h`). A joystick's own battery is
//! `joystick.Joystick.getPowerInfo`'s to report, in the same `PowerState`.

const c = @import("c.zig");
const err = @import("error.zig");

const Error = err.Error;

/// A battery's state, as SDL's `SDL_PowerState`. SDL's
/// `SDL_POWERSTATE_ERROR` is its failure value, which a wrapper reports as
/// an error. The enum is open: a battery event (`events.JoyBatteryEvent`)
/// holds the state a driver, or the app, put in it, which may be a value
/// SDL does not name.
pub const PowerState = enum(c.power.SDL_PowerState) {
    /// Not known.
    unknown = c.power.SDL_POWERSTATE_UNKNOWN,
    /// Not plugged in, running on the battery.
    on_battery = c.power.SDL_POWERSTATE_ON_BATTERY,
    /// Plugged in, with no battery.
    no_battery = c.power.SDL_POWERSTATE_NO_BATTERY,
    /// Plugged in, charging the battery.
    charging = c.power.SDL_POWERSTATE_CHARGING,
    /// Plugged in, the battery full.
    charged = c.power.SDL_POWERSTATE_CHARGED,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.power.SDL_PowerState;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_POWERSTATE_";
    /// SDL's constants with the prefix and no field here: the failure
    /// value, reported as an error.
    pub const raw_omitted = .{"SDL_POWERSTATE_ERROR"};
};

/// The system's battery, as `getInfo` reads it.
pub const Info = struct {
    /// Its state.
    state: PowerState,
    /// The seconds the charge is estimated to last, or null when that is not
    /// known.
    seconds: ?c_int,
    /// The charge left, from 0 to 100, or null when it is not known.
    percent: ?c_int,

    /// What `SDL_GetPowerInfo` returned, and wrote to its two outputs, as an
    /// `Info`: a number below 0 is null. Fails for SDL's
    /// `SDL_POWERSTATE_ERROR`.
    pub fn fromRaw(state: PowerState.Raw, seconds: c_int, percent: c_int) Error!Info {
        if (state == c.power.SDL_POWERSTATE_ERROR) return error.SdlFailed;
        return .{
            .state = @fromBackingInt(state),
            .seconds = if (seconds < 0) null else seconds,
            .percent = if (percent < 0) null else percent,
        };
    }
};

/// The state of the system's battery now.
///
/// It cannot tell every failed query from an answer. `unknown` can be a
/// failure, for which SDL sets no message. So can `no_battery`, on Linux and
/// macOS: SDL presumes there is none, and passes over a battery that does not
/// answer, as one on Linux that takes 0.3 seconds. One such answer is no
/// proof that the machine has no battery; ask again before acting on it. SDL
/// 3.4.22 never fails with `error.SdlFailed` on a desktop system.
///
/// Where there are several batteries, Windows, and UPower on Linux, give the
/// numbers for all of them together. On macOS, and on Linux without UPower,
/// they are those of one: the one that lasts longest, else the fullest.
///
/// It is for a program that asks now and then. On Linux SDL asks UPower over
/// D-Bus and waits for the answers, then may read files, and it allocates.
/// SDL's header does not call it thread-safe: call it from one thread at a
/// time.
pub fn getInfo() Error!Info {
    var seconds: c_int = -1;
    var percent: c_int = -1;
    const state = c.power.SDL_GetPowerInfo(&seconds, &percent);
    return Info.fromRaw(state, seconds, percent);
}
