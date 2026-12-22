//! Starting and stopping SDL, the main thread, and the app's metadata
//! (`SDL_init.h`).
//!
//! `init` starts subsystems and `quit` stops them all. Each subsystem is
//! reference-counted: every `init` or `initSubSystem` of one needs a
//! `quitSubSystem` of it, or a `quit`. `init`, `initSubSystem` and `quit`
//! belong on the main thread, and check that in safe builds.
//!
//! Whether the calling thread is the main thread is `thread_class.isMain`.

const app = @import("app.zig");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const ownership = @import("ownership.zig");
const thread_class = @import("thread/class.zig");

const Error = err.Error;

/// The errors `init` and `initSubSystem` return: SDL's failure, and
/// `error.MainNotReady` on a target that must enter through SDL first
/// (`app.main_needed`) before it has. Desktop targets never return
/// `MainNotReady`; the set is the same everywhere so that one program
/// compiles for every target.
pub const InitError = Error || err.MainNotReady;

/// A set of SDL subsystems, as `SDL_InitFlags`. Starting a subsystem also
/// starts the ones it needs: video, joystick, sensor and camera start
/// events, and gamepad starts joystick.
pub const Flags = packed struct(c.init.SDL_InitFlags) {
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
/// it on the main thread. On macOS that is the process's first thread.
///
/// Set the app's metadata (`setAppMetadata`) before it where you can.
pub fn init(flags: Flags) InitError!void {
    thread_class.main();
    if (!app.isMainReady()) return error.MainNotReady;
    return err.ok(c.init.SDL_Init(@backingInt(flags)));
}

/// Starts the subsystems in `flags`. The same as `init`, which SDL keeps
/// beside it for code written against SDL 2. Call it on the main thread.
pub fn initSubSystem(flags: Flags) InitError!void {
    thread_class.main();
    if (!app.isMainReady()) return error.MainNotReady;
    return err.ok(c.init.SDL_InitSubSystem(@backingInt(flags)));
}

/// Stops the subsystems in `flags`, once per start of each. `quit` is still
/// needed after the last one.
///
/// SDL does not make it thread-safe: no other thread may start or stop
/// subsystems at the same time.
pub fn quitSubSystem(flags: Flags) void {
    c.init.SDL_QuitSubSystem(@backingInt(flags));
}

/// The subsystems of `flags` that are running, or every running subsystem
/// when `flags` is empty.
///
/// SDL does not make it thread-safe: no other thread may start or stop
/// subsystems at the same time.
pub fn wasInit(flags: Flags) Flags {
    return @fromBackingInt(c.init.SDL_WasInit(@backingInt(flags)));
}

/// Stops every subsystem and SDL itself. It is safe after a failed `init`.
/// Call it on the main thread.
pub fn quit() void {
    thread_class.main();
    c.init.SDL_Quit();
}

/// Runs `context.run()` on the main thread and waits for it to return. On
/// the main thread, or before the events subsystem has started, it runs at
/// once on the calling thread.
///
/// `context` is a value or a pointer whose type has
/// `pub fn run(self) void`. It is used only during this call.
///
/// The main thread runs queued calls while it pumps events, so it must not
/// be waiting for the calling thread. Fails when the events subsystem quits
/// before the main thread ran the call.
pub fn runOnMainThread(context: anytype) Error!void {
    var pair = callback.once(c.init.SDL_MainThreadCallback, "run", context);
    return err.ok(c.init.SDL_RunOnMainThread(pair.function(), pair.userdata(), true));
}

/// Queues `context.run()` to run on the main thread, and returns without
/// waiting. On the main thread, or before the events subsystem has started,
/// it runs at once on the calling thread instead.
///
/// `context` points to a value whose type has `pub fn run(self) void`.
/// It must stay valid until `run` has returned. A call still queued when
/// the events subsystem quits is dropped without running, so a context that
/// cannot outlive SDL is not safe to queue; `runOnMainThread` waits instead.
pub fn queueOnMainThread(context: anytype) Error!void {
    const pair = callback.stored(c.init.SDL_MainThreadCallback, "run", context);
    return err.ok(c.init.SDL_RunOnMainThread(pair.function, pair.userdata, false));
}

/// Sets the app's name, version and reverse-domain identifier
/// ("com.example.game"). Null removes that piece. Call it before `init`:
/// some of it is read only once. SDL copies the strings.
pub fn setAppMetadata(name: ?[:0]const u8, version: ?[:0]const u8, identifier: ?[:0]const u8) Error!void {
    return err.ok(c.init.SDL_SetAppMetadata(ownership.cString(name), ownership.cString(version), ownership.cString(identifier)));
}

/// Sets one piece of the app's metadata, named by an
/// `SDL_PROP_APP_METADATA_*` constant of `c.init`. Null removes it. SDL
/// copies the strings. Fails for a name SDL does not list.
pub fn setAppMetadataProperty(name: [:0]const u8, value: ?[:0]const u8) Error!void {
    return err.ok(c.init.SDL_SetAppMetadataProperty(name, ownership.cString(value)));
}

/// One piece of the app's metadata, or SDL's default for it, or null where
/// there is neither or SDL does not list `name`.
///
/// The string is SDL's. It stays valid until that piece is set again, by
/// this thread or another.
pub fn getAppMetadataProperty(name: [:0]const u8) ?[:0]const u8 {
    return ownership.borrowed(c.init.SDL_GetAppMetadataProperty(name));
}
