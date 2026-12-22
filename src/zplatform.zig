//! zplatform: all of SDL3 for Zig.
//!
//! `c` is SDL exactly, one namespace per header. The rest is the Zig API
//! over it: `init` and `quit`, errors, owned memory and the memory seam, then
//! one namespace per SDL subsystem.
//!
//! The binding's own machinery (thread checks, callback thunks, ownership
//! helpers, type mirrors) is internal and not exported: each subsystem's
//! types carry what a user needs of it.

/// The raw layer: SDL 3.4.22 exactly, one namespace per SDL header.
pub const c = @import("c.zig");

/// SDL's failure convention as Zig errors, and SDL's message.
pub const errors = @import("error.zig");
/// The error a wrapper returns where SDL reports a failure.
pub const Error = errors.Error;
/// SDL's message for the last failure on the calling thread, borrowed.
pub const lastError = errors.lastError;

const starting = @import("init.zig");

/// Starts SDL's subsystems, and SDL itself on the first call.
pub const init = starting.init;
/// Ends one `init` of each subsystem named: a library's end of its own.
pub const quitSubSystem = starting.quitSubSystem;
/// Which subsystems are running.
pub const wasInit = starting.wasInit;
/// Stops everything, whatever was started how often: the program's end.
pub const quit = starting.quit;
/// A set of SDL's subsystems.
pub const InitFlags = starting.InitFlags;
/// What `init` can fail with.
pub const InitError = starting.InitError;

/// Memory SDL allocated for the caller to free with `deinit`.
pub const Owned = @import("ownership.zig").Owned;
/// A string SDL allocated for the caller to free with `deinit`.
pub const OwnedString = @import("ownership.zig").OwnedString;
/// A list of strings SDL allocated for the caller to free with `deinit`.
pub const OwnedStrings = @import("ownership.zig").OwnedStrings;
/// A list of strings SDL keeps, read in place.
pub const Strings = @import("ownership.zig").Strings;

/// The memory seam: SDL's allocations through a Zig allocator.
pub const memory = @import("memory.zig");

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

/// The GPU API: one API over Metal, Vulkan and Direct3D 12, for drawing
/// and compute.
pub const gpu = @import("gpu.zig");

/// Vulkan through SDL: the loader, instance extensions and window surfaces.
pub const vulkan = @import("vulkan.zig");

/// Metal views in windows, for a program that drives Metal itself.
pub const metal = @import("metal.zig");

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

/// Streams of bytes: files, memory and the app's own sources behind one
/// handle, and whole files loaded and saved.
pub const iostream = @import("iostream.zig");

/// Asynchronous file reads, writes and whole-file loads, on queues whose
/// outcomes the program collects.
pub const asyncio = @import("asyncio.zig");

/// Child processes: starting a program, its standard streams, its exit.
pub const process = @import("process.zig");

/// Shared libraries loaded at run time, and the functions in them.
pub const loadso = @import("loadso.zig");

/// The program's and the user's folders, and files and directories by path.
pub const filesystem = @import("filesystem.zig");

/// Storage: the program's files, the user's saves, or a tree of the app's
/// own, behind one handle.
pub const storage = @import("storage.zig");

/// The system's dialogs for choosing files and folders.
pub const dialog = @import("dialog.zig");

/// Mutexes, reader-writer locks, semaphores, condition variables and
/// one-time initialisation.
pub const mutex = @import("mutex.zig");

/// Threads SDL starts and tracks, and storage per thread.
pub const thread = @import("thread.zig");

/// The spinlock and the memory barriers.
pub const atomic = @import("atomic.zig");

/// Environment variables: SDL's copy of the process's, sets of the
/// program's own, and the process's real ones.
pub const environment = @import("environment.zig");

/// Text from one encoding to another, whole or piece by piece.
pub const iconv = @import("iconv.zig");

/// Sorting and searching a slice with SDL's own sort and search.
pub const sort = @import("sort.zig");

/// The sandbox, native message hooks, a display's adapter on Windows, thread
/// priorities on Linux, and an iOS delegate's lifecycle calls.
pub const system = @import("system.zig");

/// The machine's processor and memory.
pub const cpu_info = @import("cpu_info.zig");

/// The system's battery.
pub const power = @import("power.zig");

/// The languages the user prefers.
pub const locale = @import("locale.zig");

/// Opening a URL in the user's own program for it.
pub const misc = @import("misc.zig");

/// Icons in the system's tray, with their menus.
pub const tray = @import("tray.zig");

/// Text: UTF-8 stepped through, compared and searched without regard to
/// case, copied and formatted into fixed buffers, and numbers read from it.
pub const text = @import("text.zig");

/// Pseudo-random numbers in SDL's sequence: a generator of the caller's own,
/// and the process's.
pub const random = @import("random.zig");

/// The math std has no equal for: powers, scaling by a power of two, and a
/// float's whole and fractional parts.
pub const math = @import("math.zig");

/// The program: its metadata, its main thread, and its entry into SDL by the
/// main callbacks or the platform's entry point.
pub const app = @import("app.zig");
