//! What only Microsoft's GDK has (`SDL_system.h`): SDL's asynchronous task
//! queue and the user signed in, as the GDK's own handles.
//!
//! These functions exist only in a build for the GDK (`src/target.zig`): a
//! call compiled for another target, plain Windows included, is a compile
//! error.

const c = @import("../c.zig");
const err = @import("../error.zig");
const mirror = @import("../mirror.zig");
const mutex = @import("../mutex.zig");
const target = @import("../target.zig");

const Error = err.Error;

/// Refuses a call of `name` compiled for a target that is not the GDK's.
inline fn exists(comptime name: []const u8) void {
    if (comptime !target.gdk) @compileError("zplatform.system: gdk." ++ name ++ " exists only with Microsoft's GDK");
}

/// What the handle `function` fills in points at. The types are private in
/// the raw layer, since SDL's header declares them for the GDK alone.
fn PointeeOf(comptime function: anytype) type {
    const Out = @typeInfo(@TypeOf(function)).@"fn".param_types[0].?;
    const Handle = @typeInfo(@typeInfo(Out).optional.child).pointer.child;
    return @typeInfo(@typeInfo(Handle).optional.child).pointer.child;
}

/// A handle on a task queue, the GDK's `XTaskQueueHandle`.
pub const TaskQueue = opaque {
    /// The raw layer's `XTaskQueueObject`, which has no fields.
    pub const Raw = PointeeOf(c.system.SDL_GetGDKTaskQueue);

    /// The `XTaskQueueHandle`, for the caller to cast to its own
    /// declaration of it: `const queue: XTaskQueueHandle = @ptrCast(q.ptr());`
    pub fn ptr(self: *TaskQueue) *anyopaque {
        return self;
    }
};

/// Whether SDL's first handle on its queue was taken, for `getTaskQueue`.
var first_handle: mutex.InitState = .{};

/// A handle on SDL's task queue, which the GDK's asynchronous calls take in
/// their `XAsyncBlock`. Its completions run on the thread that pumps events,
/// while it pumps them; its work runs on the system's thread pool.
///
/// Each call gives a handle of its own, which the caller closes with the
/// GDK's `XTaskQueueCloseHandle` when done. Any thread may call it.
///
/// SDL gives the first caller in the process the one handle it goes on using
/// itself, and closing that breaks its queue (UPSTREAM.md). So the first call
/// here takes a handle that is never closed, and only then one to give out.
pub inline fn getTaskQueue() Error!*TaskQueue {
    exists("getTaskQueue");
    if (first_handle.shouldInit()) |change| {
        var kept: ?*TaskQueue.Raw = null;
        const taken = c.system.SDL_GetGDKTaskQueue(&kept);
        change.setInitialized(taken);
        try err.ok(taken);
    }
    var queue: ?*TaskQueue.Raw = null;
    try err.ok(c.system.SDL_GetGDKTaskQueue(&queue));
    return mirror.cast(*TaskQueue, try err.nonNull(queue));
}

/// A handle on a user, the GDK's `XUserHandle`.
pub const User = opaque {
    /// The raw layer's `XUser`, which has no fields.
    pub const Raw = PointeeOf(c.system.SDL_GetGDKDefaultUser);

    /// The `XUserHandle`, for the caller to cast to its own declaration of
    /// it: `const user: XUserHandle = @ptrCast(u.ptr());`
    pub fn ptr(self: *User) *anyopaque {
        return self;
    }
};

/// A handle on the default user, who is asked to sign in when nobody is.
///
/// It waits for that, a processor busy all the while, with no limit: call it
/// once, on a thread that draws nothing. Each call gives a new handle, which
/// the caller closes with the GDK's `XUserCloseHandle`. Fails when the user
/// does not sign in. Any thread may call it.
pub inline fn getDefaultUser() Error!*User {
    exists("getDefaultUser");
    var user: ?*User.Raw = null;
    try err.ok(c.system.SDL_GetGDKDefaultUser(&user));
    return mirror.cast(*User, try err.nonNull(user));
}
