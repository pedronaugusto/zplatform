//! The device IDs the events carry. Each is SDL's ID type, typed, so that
//! an event's `which` cannot be mistaken for another device's. A subsystem
//! whose API file is written owns its ID, and this file names it from
//! there (joysticks and gamepads: `joystick.JoystickId`; sensors:
//! `sensor.SensorId`); the rest (audio devices, cameras) live here until
//! their subsystems' files land and take them over.

const c = @import("../c.zig");

/// A joystick's ID, which gamepads share: `joystick.JoystickId`.
pub const JoystickId = @import("../joystick.zig").JoystickId;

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

/// A sensor's ID: `sensor.SensorId`.
pub const SensorId = @import("../sensor.zig").SensorId;
