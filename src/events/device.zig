//! The device IDs the events carry. Each is SDL's ID type, typed, so that
//! an event's `which` cannot be mistaken for another device's. Each
//! subsystem's API file owns its ID, and this file names it from there
//! (joysticks and gamepads: `joystick.JoystickId`; sensors:
//! `sensor.SensorId`; audio devices: `audio.AudioDeviceId`; cameras:
//! `camera.CameraId`).

/// A joystick's ID, which gamepads share: `joystick.JoystickId`.
pub const JoystickId = @import("../joystick.zig").JoystickId;

/// An audio device's ID: `audio.AudioDeviceId`.
pub const AudioDeviceId = @import("../audio.zig").AudioDeviceId;

/// A camera's ID: `camera.CameraId`.
pub const CameraId = @import("../camera.zig").CameraId;

/// A sensor's ID: `sensor.SensorId`.
pub const SensorId = @import("../sensor.zig").SensorId;
