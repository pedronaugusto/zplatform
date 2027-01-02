//! The program: its entry into SDL (`SDL_main.h`), as the main callbacks or
//! the platform entry points some targets need, its metadata and its main
//! thread (`SDL_init.h`).
//!
//! An app runs in one of two shapes, equally supported:
//!
//! - its own loop: `zplatform.init`, then `events.drain` and drawing, each
//!   frame, in a loop it owns;
//! - SDL's main callbacks: `run(App, args)`, where SDL drives the loop and
//!   calls the app's `init`, `iterate`, `event` and `quit`. On Windows and
//!   macOS SDL keeps iterating while a window is being resized, which an own
//!   loop cannot; on iOS and the web it is the shape that fits the
//!   platform.
//!
//! Desktop targets (Windows, macOS, Linux) start SDL directly. iOS, tvOS
//! and Android must enter through SDL first: iOS and tvOS through
//! `runMain`, which starts the platform's application object, and Android
//! through the C function `SDL_main`, which SDL's Java activity calls and
//! `exportMain` exports. `zplatform.init` on those targets fails with
//! `error.MainNotReady` until one of them (or `setMainReady`) has run.
//! (`main_needed` says whether the target is one of them. SDL also needs
//! this on Microsoft's GDK. Zig builds for the GDK as Windows, and nothing in
//! its target tells the two apart, so the build says it (`target.zig`); this
//! package's own never does.)

const aegis = @import("aegis");
const c = @import("c.zig");
const callbacks = @import("app/callbacks.zig");
const err = @import("error.zig");
const log = @import("log.zig");
const main_record = @import("main_thread.zig");
const main_thread = @import("app/main_thread.zig");
const metadata = @import("app/metadata.zig");
const target = @import("target.zig");

const Error = err.Error;
const ErrorOf = callbacks.ErrorOf;

/// The app's name, version and identifier.
pub const Metadata = metadata.Metadata;
/// Sets the app's name, version and identifier.
pub const setMetadata = metadata.setMetadata;
/// Sets one piece of the app's metadata, by SDL's name for it.
pub const setMetadataProperty = metadata.setMetadataProperty;
/// One piece of the app's metadata.
pub const getMetadataProperty = metadata.getMetadataProperty;

/// Whether the calling thread is SDL's main thread.
pub const isMainThread = main_thread.isMainThread;
/// Runs a call on the main thread, and waits for it.
pub const runOnMainThread = main_thread.runOnMainThread;
/// Queues a call to run on the main thread.
pub const queueOnMainThread = main_thread.queueOnMainThread;

/// Whether this target must enter through SDL before `zplatform.init` works:
/// iOS, tvOS, visionOS, Android and Microsoft's GDK, where SDL's header
/// defines `SDL_MAIN_NEEDED`.
pub const main_needed = target.uikit or target.android or target.gdk;

pub const Flow = callbacks.Flow;
pub const Outcome = callbacks.Outcome;

/// Whether the main is ready, as far as zplatform has seen it.
const Readiness = enum(u8) { waiting, ready };

var readiness: aegis.Atomic(Readiness) = .init(.waiting);

fn markReady() void {
    readiness.store(.ready, .release);
}

/// Whether `zplatform.init` may start SDL: always on a target that does not need
/// to enter through SDL (`main_needed`), and elsewhere once `runMain`, an
/// exported main, or `setMainReady` has run. Any thread may call it.
pub fn isMainReady() bool {
    return !main_needed or readiness.load(.acquire) == .ready;
}

/// Tells SDL the program's entry has done what SDL's own entry point would
/// have, so that `zplatform.init` works where it would fail with
/// `error.MainNotReady`. A program that sets up the platform itself (its
/// own iOS application delegate, its own Android activity) calls it before
/// `zplatform.init`. SDL does not make it thread-safe: call it before starting
/// SDL, on the thread that will.
///
/// On desktop targets SDL starts ready, and this only records the calling
/// thread as SDL's main thread, which `thread.create`, timers, asynchronous
/// I/O, `hid.init` and file dialogs need where SDL is not started first.
pub fn setMainReady() void {
    c.sdl_main.SDL_SetMainReady();
    main_record.made();
    markReady();
}

/// The errors `run(App, ...)` returns: those of `App`'s callbacks, and
/// `error.AppFailed` and `error.SdlFailed`.
pub fn RunError(comptime App: type) type {
    return callbacks.Failure(App) || error{AppFailed} || Error;
}

/// Runs the app as SDL's main callbacks, on the calling thread, which must
/// be the program's main thread. `App` is a type with
///
/// - `pub fn init(args: @TypeOf(args)) !App`, which starts SDL's subsystems
///   (`zplatform.init`) and returns the app;
/// - `pub fn iterate(self: *App) !Flow`, called once per frame;
/// - `pub fn event(self: *App, event: *const events.Event) !Flow`, called
///   for each event, between iterations but for the six below;
/// - `pub fn quit(self: *App, outcome: Outcome) void`, called once at the
///   end when `init` succeeded, to free what the app holds.
///
/// Six events do not wait for the next iteration: `terminating`,
/// `low_memory`, and `will_enter_background`, `did_enter_background`,
/// `will_enter_foreground` and `did_enter_foreground`. SDL calls `event` for
/// them at once, on the thread that sent them, since the system may stop the
/// program when the call returns. It first calls `event` there for every
/// event still queued, so any event can come on that thread, and while
/// `iterate` runs on its own. The desktop systems send none of the six
/// themselves, but a program can push one. An app that may get them from
/// another thread guards what `event` and `iterate` share, does what is
/// urgent in `event`, and does not wait there for the main thread: SDL holds
/// its lock on the event watches for the length of the call.
///
/// A callback's error ends the app as a failure, and `run` returns it once
/// SDL has called `quit`. `Flow.failure` returns `error.AppFailed`, and a
/// failure of SDL's own (events would not start) `error.SdlFailed`. Of
/// several, the first counts. SDL calls `zplatform.quit` itself at the end.
///
/// On desktop `run` returns when the app has ended. On iOS and the web it
/// may return at once, with the app alive and SDL still calling it, or
/// never: when the app ends, the process does, and its error goes nowhere.
/// So a program for those too
///
/// - gives the app no pointer into the caller's stack, and neither the `io`
///   nor the arena of `std.process.Init`, which Zig ends when `main` returns.
///   The app itself lives in storage `run` keeps for `App`;
/// - has no `defer zplatform.quit()` in `main`: it would stop the running app;
/// - calls `run`, where the target must enter through SDL (`main_needed`),
///   from the function it gives `runMain` or `exportMain`.
///
/// One `run` of an `App` at a time, from the call until `quit` has returned;
/// a second stops the program, in every build.
pub fn run(comptime App: type, args: anytype) RunError(App)!void {
    return callbacks.run(App, args, c.sdl_main.SDL_EnterAppMainCallbacks);
}

/// The C main function SDL calls for `main_fn`, a `fn () !void` or
/// `fn () void`: it marks the main ready, calls `main_fn`, and returns 0,
/// or 1 after an error, which it logs through SDL's log in the application
/// category and keeps for `runMain`.
pub fn MainFunction(comptime main_fn: anytype) type {
    return struct {
        /// The error `main_fn` returned, until `runMain` takes it.
        pub var failure: ?ErrorOf(main_fn) = null;

        /// SDL's `SDL_main_func`.
        pub fn main(argc: c_int, argv: ?[*]?[*:0]u8) callconv(.c) c_int {
            _ = argc;
            _ = argv;
            markReady();
            failure = null;
            const Result = @typeInfo(@TypeOf(main_fn)).@"fn".return_type.?;
            if (@typeInfo(Result) == .error_union) {
                main_fn() catch |e| {
                    failure = e;
                    log.err(.application, "the program's main failed: {t}", .{e});
                    return 1;
                };
            } else main_fn();
            return 0;
        }
    };
}

/// Runs `main_fn` through SDL's platform entry, `SDL_RunApp`, which does
/// what the platform needs before `zplatform.init` works there: on iOS and tvOS
/// it starts the application object and calls `main_fn` from inside it
/// (and never returns; the process exits when the app ends), on desktop it
/// calls `main_fn` directly. Call it on the program's main thread, from
/// `main`, as the program's only work. `main_fn` is a `fn () !void` or
/// `fn () void`, called with no arguments: the program reads its own from
/// `std.process`. Returns `main_fn`'s error, or `error.SdlFailed` when the
/// platform entry failed before calling it. Tested on desktop, and run by hand
/// on iOS; it has never run on tvOS or the GDK.
pub fn runMain(comptime main_fn: anytype) (ErrorOf(main_fn) || Error)!void {
    const Main = MainFunction(main_fn);
    const code = c.sdl_main.SDL_RunApp(0, null, Main.main, null);
    if (Main.failure) |failure| {
        Main.failure = null;
        return failure;
    }
    if (code != 0) return error.SdlFailed;
}

/// Options for `exportMain`.
pub const ExportOptions = struct {
    /// The C symbol to export: SDL's Java activity calls `SDL_main` unless
    /// its `getMainFunction()` names another.
    name: []const u8 = "SDL_main",
};

/// Exports `main_fn` as the C function SDL's Android activity calls, in
/// place of a C `SDL_main`: SDL's Java side loads the program's library and
/// calls it on the thread SDL treats as main. Call it at comptime, in a
/// `comptime` block of the program's root file:
///
///     comptime {
///         if (builtin.target.abi.isAndroid()) zplatform.app.exportMain(main, .{});
///     }
///
/// The function marks the main ready, calls `main_fn` (a `fn () !void` or
/// `fn () void`), and returns 0, or 1 after logging its error through SDL's
/// log. A test calls such a function; none has ever run on Android.
pub fn exportMain(comptime main_fn: anytype, comptime options: ExportOptions) void {
    @export(&MainFunction(main_fn).main, .{ .name = options.name });
}

/// Registers the window class SDL's windows use, under `name`, with the
/// window class `style` (Windows' `CS_*` bits; 0 for SDL's default) and the
/// module `instance` (null for the program's own): for a program that
/// gives SDL windows of its own class. SDL counts registrations, and
/// `unregisterApp` undoes one. Fails off Windows, where there is nothing
/// to register. SDL does not make it thread-safe: call it before starting
/// video, on the thread that will.
pub fn registerApp(name: ?[:0]const u8, style: u32, instance: ?*anyopaque) Error!void {
    return err.ok(c.sdl_main.SDL_RegisterApp(if (name) |n| n.ptr else null, style, instance));
}

/// Undoes one `registerApp`, unregistering the class on the last. Off
/// Windows it does nothing but set `lastError`. SDL does not make it
/// thread-safe, as `registerApp` says.
pub fn unregisterApp() void {
    c.sdl_main.SDL_UnregisterApp();
}

/// Tells Microsoft's GDK runtime the app has handled a suspend
/// (`events.EventType.did_enter_background`) and may be suspended. Does
/// nothing elsewhere but set `lastError`. SDL does not make it
/// thread-safe: call it from the event watch that saw the event.
pub fn gdkSuspendComplete() void {
    c.sdl_main.SDL_GDKSuspendComplete();
}
