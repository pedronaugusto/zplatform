//! The main thread, for the program: whether the caller is on it, and calls
//! run on it. `app.zig` exports what is here.

const c = @import("../c.zig");
const callback = @import("../callback.zig");
const err = @import("../error.zig");
const thread_class = @import("../thread/class.zig");

const Error = err.Error;

/// Whether the calling thread is SDL's main thread: the one that started
/// video, or else events, or else SDL. Until SDL has one it is true on every
/// thread. Any thread may call it.
pub fn isMainThread() bool {
    return thread_class.isMain();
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
