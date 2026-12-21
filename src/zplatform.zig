//! zplatform: all of SDL3 for Zig.
//!
//! `c` is SDL exactly, one namespace per header. The rest is the Zig API
//! over it: errors, owned memory and the memory seam, then one namespace per
//! SDL subsystem.
//!
//! The binding's own machinery (thread checks, callback thunks, ownership
//! helpers, type mirrors) is internal and not exported: each subsystem's
//! types carry what a user needs of it.

/// The raw layer: SDL 3.4.22 exactly, one namespace per SDL header.
pub const c = @import("c.zig");

/// SDL's failure convention as Zig errors, and SDL's message.
pub const @"error" = @import("error.zig");
/// The errors a wrapper returns.
pub const Error = @"error".Error;
/// SDL's message for the last failure on the calling thread, borrowed.
pub const lastError = @"error".lastError;

/// Memory SDL allocated for the caller to free with `deinit`.
pub const Owned = @import("ownership.zig").Owned;
/// A string SDL allocated for the caller to free with `deinit`.
pub const OwnedString = @import("ownership.zig").OwnedString;

/// The memory seam: SDL's allocations through a Zig allocator.
pub const memory = @import("memory.zig");

/// Starting and stopping SDL, the main thread, and the app's metadata.
pub const init = @import("init.zig");

/// Hints: named strings that change how SDL behaves.
pub const hints = @import("hints.zig");

/// Properties: SDL's named values, grouped under an ID.
pub const properties = @import("properties.zig");
/// A group of properties.
pub const Properties = properties.Properties;

/// SDL's log.
pub const log = @import("log.zig");

/// SDL's version, built against and running.
pub const version = @import("version.zig");

/// SDL's assertions, their handler and their report.
pub const assert = @import("assert.zig");

/// GUIDs: SDL's 16-byte device IDs.
pub const guid = @import("guid.zig");

/// The platform SDL runs on.
pub const platform = @import("platform.zig");

/// SDL's clock, waiting, and timers.
pub const timer = @import("timer.zig");

/// Wall-clock time and the calendar.
pub const time = @import("time.zig");

/// Windows, displays, OpenGL and EGL, the screen saver and the video drivers.
pub const video = @import("video.zig");

/// Modal message boxes, callable before `init`.
pub const message_box = @import("message_box.zig");

/// Pixel formats, colorspaces, colors and palettes.
pub const pixels = @import("pixels.zig");

/// Points and rectangles.
pub const rect = @import("rect.zig");

/// How drawing combines with what is under it.
pub const blend_mode = @import("blend_mode.zig");

/// Surfaces: images in memory, blitted on the CPU.
pub const surface = @import("surface.zig");

/// The 2D renderer: textures and shapes drawn to a window, a surface or
/// a texture.
pub const render = @import("render.zig");

/// The clipboard and the primary selection.
pub const clipboard = @import("clipboard.zig");

/// Events: the queue, the app's own events, filters and watches.
pub const events = @import("events.zig");

/// Keyboards, keys by position and symbol, and text input with its input
/// method.
pub const keyboard = @import("keyboard.zig");

/// Mice, the mouse's state, relative mode and cursors.
pub const mouse = @import("mouse.zig");

/// Touch devices and their fingers.
pub const touch = @import("touch.zig");

/// Pens.
pub const pen = @import("pen.zig");

/// Joysticks: devices read as numbered axes, buttons, hats and trackballs,
/// and virtual joysticks.
pub const joystick = @import("joystick.zig");

/// Gamepads: joysticks with a mapping, read as named sticks, triggers and
/// buttons, with their touchpads, sensors, rumble and mappings.
pub const gamepad = @import("gamepad.zig");

/// Force feedback: rumble and shaped effects on joysticks, wheels and mice.
pub const haptic = @import("haptic.zig");

/// Sensors of the device the program runs on: accelerometers and gyroscopes.
pub const sensor = @import("sensor.zig");

/// HID devices read and written directly, through SDL's HIDAPI.
pub const hid = @import("hid.zig");

/// USB vendor and product IDs, which joysticks, gamepads and HID devices
/// share.
pub const usb = @import("usb.zig");

/// Audio: playback and recording devices, the streams that feed and drain
/// them, and WAV loading, mixing and conversion.
pub const audio = @import("audio.zig");

/// Cameras and the frames they capture.
pub const camera = @import("camera.zig");

/// The program's entry into SDL: the main callbacks and platform entry
/// points.
pub const app = @import("app.zig");
