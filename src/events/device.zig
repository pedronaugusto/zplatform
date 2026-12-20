//! The device IDs the events carry for subsystems whose own API files are
//! not written yet: joysticks and gamepads, audio devices, cameras and
//! sensors. Each is SDL's ID type, typed, so that an event's `which` cannot
//! be mistaken for another device's. The subsystems' files will name these
//! same types when they land.

const c = @import("../c.zig");

/// A joystick's ID, as SDL's `SDL_JoystickID`, which gamepads share: a
/// gamepad is a joystick SDL has a mapping for. It names one device from
/// when SDL reports it added until it is removed, and is never reused
/// while the program runs. 0 is no joystick.
pub const JoystickId = enum(c.joystick.SDL_JoystickID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.joystick.SDL_JoystickID;
};

/// An audio device's ID, as SDL's `SDL_AudioDeviceID`: a physical device
/// or one the app opened. 0 is no device.
pub const AudioDeviceId = enum(c.audio.SDL_AudioDeviceID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.audio.SDL_AudioDeviceID;
};

/// A camera's ID, as SDL's `SDL_CameraID`. 0 is no camera.
pub const CameraId = enum(c.camera.SDL_CameraID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.camera.SDL_CameraID;
};

/// A sensor's ID, as SDL's `SDL_SensorID`. 0 is no sensor.
pub const SensorId = enum(c.sensor.SDL_SensorID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.sensor.SDL_SensorID;
};
