//! The device IDs the events carry. Each is SDL's ID type, typed, so that
//! an event's `which` cannot be mistaken for another device's. Each
//! subsystem's API file owns its ID, and this file names it from there
//! (joysticks and gamepads: `joystick.Id`; sensors:
//! `sensor.Id`; audio devices: `audio.DeviceId`; cameras:
//! `camera.Id`).

/// A joystick's ID, which gamepads share: `joystick.Id`.
pub const JoystickId = @import("../joystick.zig").Id;

/// An audio device's ID: `audio.DeviceId`.
pub const AudioDeviceId = @import("../audio.zig").DeviceId;

/// A camera's ID: `camera.Id`.
pub const CameraId = @import("../camera.zig").Id;

/// A sensor's ID: `sensor.Id`.
pub const SensorId = @import("../sensor.zig").Id;
