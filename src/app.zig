//! The program's entry into SDL (`SDL_main.h`): the main callbacks, and the
//! platform entry points some targets need.
//!
//! An app runs in one of two shapes, equally supported:
//!
//! - its own loop: `init.init`, then `events.pollEvents` and drawing, each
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
//! `exportMain` exports. `init.init` on those targets fails with
//! `error.MainNotReady` until one of them (or `setMainReady`) has run.
//! (`main_needed` says whether the target is one of them. SDL also needs
//! this on Microsoft's GDK, which Zig does not target.)

const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const err = @import("error.zig");
const log = @import("log.zig");
const Event = @import("events/event.zig").Event;

const Error = err.Error;

/// Whether this target must enter through SDL before `init.init` works:
/// iOS, tvOS, visionOS and Android, where SDL's header defines
/// `SDL_MAIN_NEEDED`.
pub const main_needed = switch (builtin.target.os.tag) {
    .ios, .tvos, .visionos => true,
    else => builtin.target.abi.isAndroid(),
};

/// What a main callback tells SDL to do next, as SDL's `SDL_AppResult`.
pub const Flow = enum(c.init.SDL_AppResult) {
    /// Keep running.
    @"continue" = c.init.SDL_APP_CONTINUE,
    /// End the app, as a success.
    success = c.init.SDL_APP_SUCCESS,
    /// End the app, as a failure: `run` returns `error.AppFailed`.
    failure = c.init.SDL_APP_FAILURE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.init.SDL_AppResult;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_APP_";
};

/// How an app ended, as the app's `quit` hears it: SDL's `SDL_AppResult`
/// without `SDL_APP_CONTINUE`, which is no ending.
pub const Outcome = enum(c.init.SDL_AppResult) {
    /// A callback returned `Flow.success`, or the user asked to quit.
    success = c.init.SDL_APP_SUCCESS,
    /// A callback failed or returned `Flow.failure`.
    failure = c.init.SDL_APP_FAILURE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.init.SDL_AppResult;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_APP_";
    /// SDL's constants with the prefix and no field here: not an ending.
    pub const raw_omitted = .{"SDL_APP_CONTINUE"};
};

/// Whether the main is ready, as far as zplatform has seen it.
const Readiness = enum(u8) { waiting, ready };

var readiness: aegis.Atomic(Readiness) = .init(.waiting);

fn markReady() void {
    readiness.store(.ready, .release);
}

/// Whether `init.init` may start SDL: always on a target that does not need
/// to enter through SDL (`main_needed`), and elsewhere once `runMain`, an
/// exported main, or `setMainReady` has run. Any thread may call it.
pub fn isMainReady() bool {
    return !main_needed or readiness.load(.acquire) == .ready;
}

/// Tells SDL the program's entry has done what SDL's own entry point would
/// have, so that `init.init` works where it would fail with
/// `error.MainNotReady`. A program that sets up the platform itself (its
/// own iOS application delegate, its own Android activity) calls it before
/// `init.init`. It does nothing on desktop targets, where SDL starts ready.
/// SDL does not make it thread-safe: call it before starting SDL, on the
/// thread that will.
pub fn setMainReady() void {
    c.sdl_main.SDL_SetMainReady();
    markReady();
}

/// SDL's `SDL_AppResult` for `flow`.
fn resultOf(flow: Flow) c.init.SDL_AppResult {
    return @backingInt(flow);
}

/// The error set of a function's result, empty for one that cannot fail.
fn ErrorOf(comptime function: anytype) type {
    const Result = @typeInfo(@TypeOf(function)).@"fn".return_type.?;
    return switch (@typeInfo(Result)) {
        .error_union => |u| u.error_set,
        else => error{},
    };
}

/// The errors `run(App, ...)` returns: those of `App`'s callbacks, and
/// `error.AppFailed` and `error.SdlFailed`.
pub fn RunError(comptime App: type) type {
    return ErrorOf(App.init) || ErrorOf(App.iterate) || ErrorOf(App.event) || error{AppFailed} || Error;
}

/// The state of one `run` of `App`: static, since on iOS and the web SDL
/// returns from `SDL_EnterAppMainCallbacks` at once and keeps calling the
/// callbacks after `run` has returned.
fn Callbacks(comptime App: type, comptime Args: type) type {
    const Failure = ErrorOf(App.init) || ErrorOf(App.iterate) || ErrorOf(App.event);
    return struct {
        /// The app, once its `init` has returned it.
        var app: App = undefined;
        /// The arguments for `App.init`.
        var args: Args = undefined;
        /// Whether `app` holds a value.
        var started = false;
        /// Whether a `run` of `App` is under way.
        var running = false;
        /// The error that ended the app, kept for `run` to return.
        var failure: ?Failure = null;
        /// Whether a callback ended the app with `Flow.failure`.
        var failed = false;

        /// Records a callback's result for SDL.
        fn flow(result: anytype) c.init.SDL_AppResult {
            const next: Flow = if (@typeInfo(@TypeOf(result)) == .error_union) result catch |e| {
                if (failure == null) failure = e;
                return c.init.SDL_APP_FAILURE;
            } else result;
            if (next == .failure) failed = true;
            return resultOf(next);
        }

        fn init(appstate: ?*?*anyopaque, argc: c_int, argv: ?[*]?[*:0]u8) callconv(.c) c.init.SDL_AppResult {
            _ = argc;
            _ = argv;
            if (appstate) |slot| slot.* = &app;
            const made = App.init(args);
            app = if (@typeInfo(@TypeOf(made)) == .error_union) made catch |e| {
                failure = e;
                return c.init.SDL_APP_FAILURE;
            } else made;
            started = true;
            return c.init.SDL_APP_CONTINUE;
        }

        fn iterate(appstate: ?*anyopaque) callconv(.c) c.init.SDL_AppResult {
            _ = appstate;
            return flow(App.iterate(&app));
        }

        fn event(appstate: ?*anyopaque, raw: ?*c.events.SDL_Event) callconv(.c) c.init.SDL_AppResult {
            _ = appstate;
            const delivered = raw orelse return c.init.SDL_APP_CONTINUE;
            return flow(App.event(&app, Event.fromRaw(delivered)));
        }

        fn quit(appstate: ?*anyopaque, result: c.init.SDL_AppResult) callconv(.c) void {
            _ = appstate;
            if (!started) return;
            started = false;
            App.quit(&app, if (result == c.init.SDL_APP_FAILURE) .failure else .success);
        }
    };
}

/// Runs the app as SDL's main callbacks, on the calling thread, which must
/// be the program's main thread. `App` is a type with
///
/// - `pub fn init(args: @TypeOf(args)) !App`, which starts SDL's subsystems
///   (`init.init`) and returns the app;
/// - `pub fn iterate(self: *App) !Flow`, called once per frame;
/// - `pub fn event(self: *App, event: *const events.Event) !Flow`, called
///   for each event, on the thread `iterate` runs on, between iterations;
/// - `pub fn quit(self: *App, outcome: Outcome) void`, called once at the
///   end when `init` succeeded, to free what the app holds.
///
/// A callback's error ends the app as a failure, and `run` returns it once
/// SDL has called `quit`: the first error, if several. `Flow.failure`
/// returns `error.AppFailed`, and a failure of SDL's own (events would not
/// start) `error.SdlFailed`. SDL calls `init.quit` itself at the end.
///
/// The app lives in storage `run` keeps for `App`, not on the stack: on
/// iOS and the web SDL returns from this call at once and keeps calling the
/// callbacks, and the errors then go nowhere (iOS exits when the app ends).
/// One `run` of an `App` at a time; a second stops the program, in every
/// build.
pub fn run(comptime App: type, args: anytype) RunError(App)!void {
    const State = Callbacks(App, @TypeOf(args));
    aegis.assert.invariant(!State.running, "zplatform.app: run(App) was called while a run of the same App was under way");
    State.running = true;
    defer State.running = false;
    State.args = args;
    State.failure = null;
    State.failed = false;
    const code = c.sdl_main.SDL_EnterAppMainCallbacks(0, null, State.init, State.iterate, State.event, State.quit);
    if (State.failure) |failure| return failure;
    if (State.failed) return error.AppFailed;
    if (code != 0) return error.SdlFailed;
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
/// what the platform needs before `init.init` works there: on iOS and tvOS
/// it starts the application object and calls `main_fn` from inside it
/// (and never returns; the process exits when the app ends), on desktop it
/// calls `main_fn` directly. Call it on the program's main thread, from
/// `main`, as the program's only work. `main_fn` is a `fn () !void` or
/// `fn () void`, called with no arguments: the program reads its own from
/// `std.process`. Returns `main_fn`'s error, or `error.SdlFailed` when the
/// platform entry failed before calling it.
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
/// log.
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
