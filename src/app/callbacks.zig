//! `app.run`'s types, and the state and C functions behind it. Internal: `app.zig` passes
//! SDL's `SDL_EnterAppMainCallbacks`, and a test one that returns while the
//! app runs, as SDL's does on iOS and the web.
//!
//! SDL calls the functions from more than one thread: `init`, `iterate` and
//! `quit` on the one that entered, and `event` also on any that sends one of
//! the events `SDL_MainCallbackEventWatcher` (SDL_main_callbacks.c) does not
//! leave in the queue. It removes that watch before it calls `quit`, under
//! the lock its calls hold, so `quit` runs alone.

const aegis = @import("aegis");
const c = @import("../c.zig");
const err = @import("../error.zig");
const Event = @import("../events/event.zig").Event;

/// SDL's `SDL_EnterAppMainCallbacks`.
pub const Enter = @TypeOf(&c.sdl_main.SDL_EnterAppMainCallbacks);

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

/// The error set of a function's result, empty for one that cannot fail.
pub fn ErrorOf(comptime function: anytype) type {
    const Result = @typeInfo(@TypeOf(function)).@"fn".return_type.?;
    return switch (@typeInfo(Result)) {
        .error_union => |u| u.error_set,
        else => error{},
    };
}

/// The errors of `App`'s callbacks.
pub fn Failure(comptime App: type) type {
    return ErrorOf(App.init) || ErrorOf(App.iterate) || ErrorOf(App.event);
}

/// `app.run`, through `enter`.
pub fn run(comptime App: type, args: anytype, enter: Enter) (Failure(App) || error{AppFailed} || err.Error)!void {
    const State = Callbacks(App, @TypeOf(args));
    aegis.assert.invariant(!State.running, "zplatform.app: run(App) was called while a run of the same App was under way");
    State.running = true;
    State.args = args;
    State.cause.store(.none, .release);
    const code = enter(0, null, State.init, State.iterate, State.event, State.quit);
    // SDL calls `quit` for every app that ends, but for one that the web's
    // `SDL_EnterAppMainCallbacks` fails to start after its `init`.
    if (code != 0 and State.running) State.quit(null, c.init.SDL_APP_FAILURE);
    // Still running: SDL returned at once.
    if (State.running) return;
    switch (State.cause.load(.acquire)) {
        .recorded => return State.failure.?,
        .failed => return error.AppFailed,
        .none, .recording => if (code != 0) return error.SdlFailed,
    }
}

/// Why an app fails. The first cause counts, as in SDL.
const Cause = enum(u8) {
    none,
    /// A callback is writing its error.
    recording,
    /// A callback returned an error, and it is written.
    recorded,
    /// A callback returned `Flow.failure`.
    failed,
};

/// The state of one `run` of `App`: static, since the callbacks may outlive
/// the call.
fn Callbacks(comptime App: type, comptime Args: type) type {
    return struct {
        /// The app, once its `init` has returned it.
        var instance: App = undefined;
        /// The arguments for `App.init`.
        var args: Args = undefined;
        /// Whether `instance` holds a value.
        var started = false;
        /// Whether a `run` of `App` is under way: until `quit` has returned.
        var running = false;
        var cause: aegis.Atomic(Cause) = .init(.none);
        /// The error of the callback that ended the app, where `cause` is
        /// `recorded`.
        var failure: ?Failure(App) = null;

        fn record(e: Failure(App)) c.init.SDL_AppResult {
            if (cause.cmpxchgStrong(.none, .recording, .acquire, .monotonic) == null) {
                failure = e;
                cause.store(.recorded, .release);
            }
            return c.init.SDL_APP_FAILURE;
        }

        /// Records a callback's result for SDL.
        fn flow(result: anytype) c.init.SDL_AppResult {
            const next: Flow = if (@typeInfo(@TypeOf(result)) == .error_union) result catch |e| return record(e) else result;
            if (next == .failure) _ = cause.cmpxchgStrong(.none, .failed, .release, .monotonic);
            return @backingInt(next);
        }

        fn init(appstate: ?*?*anyopaque, argc: c_int, argv: ?[*]?[*:0]u8) callconv(.c) c.init.SDL_AppResult {
            _ = argc;
            _ = argv;
            if (appstate) |slot| slot.* = &instance;
            const made = App.init(args);
            instance = if (@typeInfo(@TypeOf(made)) == .error_union) made catch |e| return record(e) else made;
            started = true;
            return c.init.SDL_APP_CONTINUE;
        }

        fn iterate(appstate: ?*anyopaque) callconv(.c) c.init.SDL_AppResult {
            _ = appstate;
            return flow(App.iterate(&instance));
        }

        fn event(appstate: ?*anyopaque, raw: ?*c.events.SDL_Event) callconv(.c) c.init.SDL_AppResult {
            _ = appstate;
            const delivered = raw orelse return c.init.SDL_APP_CONTINUE;
            return flow(App.event(&instance, Event.fromRaw(delivered)));
        }

        fn quit(appstate: ?*anyopaque, result: c.init.SDL_AppResult) callconv(.c) void {
            _ = appstate;
            defer running = false;
            if (!started) return;
            started = false;
            App.quit(&instance, if (result == c.init.SDL_APP_FAILURE) .failure else .success);
        }
    };
}
