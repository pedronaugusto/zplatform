//! Starting and stopping SDL (`SDL_init.h`). `zplatform.zig` exports what is
//! here under its own name: `zplatform.init`, `zplatform.quit` and the rest.
//!
//! SDL counts the starts of each subsystem. A program starts what it needs
//! with `init` and ends with one `quit`, which stops everything whatever the
//! counts. A library inside a program must not do that: it pairs each
//! `init(flags)` with a `quitSubSystem(flags)`.

const app = @import("app.zig");
const c = @import("c.zig");
const err = @import("error.zig");
const main_thread = @import("main_thread.zig");
const thread_class = @import("thread/class.zig");

const Error = err.Error;

/// The errors `init` returns: SDL's failure, and `error.MainNotReady` on a
/// target that must enter through SDL first (`app.main_needed`) before it
/// has. Desktop targets never return `MainNotReady`; the set is the same
/// everywhere so that one program compiles for every target.
pub const InitError = Error || err.MainNotReady;

/// A set of SDL subsystems, as `SDL_InitFlags`. Starting a subsystem also
/// starts the ones it needs: video, joystick, sensor and camera start
/// events, and gamepad starts joystick.
pub const InitFlags = packed struct(c.init.SDL_InitFlags) {
    reserved_0_3: u4 = 0,
    /// The audio subsystem, which starts events.
    audio: bool = false,
    /// The video subsystem, which starts events. Start it on the main thread.
    video: bool = false,
    reserved_6_8: u3 = 0,
    /// The joystick subsystem, which starts events.
    joystick: bool = false,
    reserved_10_11: u2 = 0,
    /// The haptic (force feedback) subsystem.
    haptic: bool = false,
    /// The gamepad subsystem, which starts joystick.
    gamepad: bool = false,
    /// The events subsystem.
    events: bool = false,
    /// The sensor subsystem, which starts events.
    sensor: bool = false,
    /// The camera subsystem, which starts events.
    camera: bool = false,
    reserved_17_31: u15 = 0,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.init.SDL_InitFlags;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_INIT_";
};

/// Starts the subsystems in `flags`, and SDL itself on the first call. Call
/// it again for more of them: SDL counts the starts of each. Call it on the
/// main thread. On macOS that is the process's first thread.
///
/// A program ends what it started with one `quit`. A library inside a
/// program ends each start of its own with `quitSubSystem`, and leaves
/// `quit` to the program.
///
/// Set the app's metadata (`app.setMetadata`) before it where you can.
pub fn init(flags: InitFlags) InitError!void {
    thread_class.main();
    if (!app.isMainReady()) return error.MainNotReady;
    try err.ok(c.init.SDL_Init(@backingInt(flags)));
    main_thread.made();
}

/// Ends one `init` of each subsystem in `flags`; one whose starts have all
/// ended stops. It is a library's end of its own `init`. The program still
/// calls `quit` after the last.
///
/// SDL does not make it thread-safe: no other thread may start or stop
/// subsystems at the same time.
pub fn quitSubSystem(flags: InitFlags) void {
    c.init.SDL_QuitSubSystem(@backingInt(flags));
}

/// The subsystems of `flags` that are running, or every running subsystem
/// when `flags` is empty.
///
/// SDL does not make it thread-safe: no other thread may start or stop
/// subsystems at the same time.
pub fn wasInit(flags: InitFlags) InitFlags {
    return @fromBackingInt(c.init.SDL_WasInit(@backingInt(flags)));
}

/// Stops every subsystem and SDL itself, however often each was started. It
/// is for the program, at its end; a library uses `quitSubSystem`. It is safe
/// after a failed `init`. Call it on the main thread.
pub fn quit() void {
    thread_class.main();
    c.init.SDL_Quit();
}
