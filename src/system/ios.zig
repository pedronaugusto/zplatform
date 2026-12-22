//! What only Apple's UIKit systems have (`SDL_system.h`): a callback on each
//! of the display's frames, SDL's event pump turned on and off, and one call
//! of an app's own iOS application delegate.
//!
//! These functions exist only on iOS, tvOS and visionOS, and
//! `onApplicationDidChangeStatusBarOrientation` only on iOS: a call compiled
//! for another target is a compile error.
//!
//! An app that enters through `app.run` needs none of them: SDL drives its
//! frames and its events by itself.

const std = @import("std");
const c = @import("../c.zig");
const callback = @import("../callback.zig");
const err = @import("../error.zig");
const target = @import("../target.zig");
const thread_class = @import("../thread/class.zig");
const video = @import("../video.zig");

const Error = err.Error;

/// Refuses a call of `name` compiled for a target without UIKit.
inline fn exists(comptime name: []const u8) void {
    if (comptime !target.uikit) @compileError("zplatform.system: ios." ++ name ++ " exists only on iOS, tvOS and visionOS");
}

/// SDL's `SDL_iOSAnimationCallback`, which is private in the raw layer,
/// since SDL's header declares it for iOS alone.
const FrameCallback = @typeInfo(@TypeOf(@field(c.system, "SDL_SetiOSAnimationCallback"))).@"fn".param_types[2].?;

/// A callback set with `setAnimationCallback`. A window has one: setting
/// another replaces it, and `remove` clears whichever is set, so set and
/// remove them one at a time.
pub const AnimationCallback = struct {
    /// The window whose frames it follows.
    window: *video.Window,
    /// The pair SDL holds.
    token: callback.Token(FrameCallback),

    /// Stops the callback. SDL makes no further call to the context once it
    /// returns. Remove it before destroying the window. Main thread only;
    /// the callback may remove itself.
    pub fn remove(self: AnimationCallback) void {
        thread_class.main();
        // It fails only for a window with no data of the driver's, which
        // holds no callback.
        _ = c.system.SDL_SetiOSAnimationCallback(self.window.toRaw(), 1, null, null);
        self.token.release();
    }
};

/// Has `context.frame()` called on every `interval`th frame of the display
/// `window` is on; 0 counts as 1. An `interval` above the display's frames
/// per second leaves the pace to UIKit.
///
/// `context` points to a value whose type has `pub fn frame(self) void`. It
/// must stay valid until the callback is removed, which must happen before
/// the window is destroyed.
///
/// The callback runs on the main thread, from the system's run loop, never
/// before this returns. The run loop runs once the program's main has
/// returned, and while `events.pumpEvents` runs it for a moment. So the shape
/// this is for sets the callback and returns from main, which on these
/// systems does not end the app: `context` is then static or allocated,
/// never a local of main's. SDL turns its event pump off when main returns,
/// so `frame` calls `setEventPump(true)` before it reads events. No call is
/// made while SDL shows a message box.
///
/// Fails when video was not started, or runs on another driver than
/// "uikit": SDL would take that driver's window for one of UIKit's
/// (UPSTREAM.md). Main thread only.
pub inline fn setAnimationCallback(window: *video.Window, interval: u31, context: anytype) Error!AnimationCallback {
    exists("setAnimationCallback");
    thread_class.main();
    const pending = callback.stored(FrameCallback, "frame", context);
    if (!std.mem.eql(u8, video.getCurrentDriver() orelse "", "uikit")) {
        err.setError("an animation callback needs a window of the uikit video driver", .{});
        return error.SdlFailed;
    }
    try err.ok(c.system.SDL_SetiOSAnimationCallback(window.toRaw(), interval, pending.function, pending.userdata));
    return .{ .window = window, .token = pending.commit() };
}

/// Turns SDL's event pump on or off. While it is off, `events.pumpEvents`,
/// and what pumps for it, takes nothing from the system and runs no run
/// loop.
///
/// SDL turns it on before it calls the program's main and off once main has
/// returned, so an app that goes on after that, on an animation callback,
/// turns it on again. Main thread only.
pub inline fn setEventPump(enabled: bool) void {
    exists("setEventPump");
    thread_class.main();
    c.system.SDL_SetiOSEventPump(enabled);
}

/// Tells SDL the interface was turned, for a program that has its own iOS
/// application delegate in place of SDL's, which calls it from the
/// delegate's method of that name. SDL then turns the primary display's
/// modes to match. It exists only on iOS: neither tvOS nor visionOS turns.
///
/// Main thread only. SDL's header allows any thread, but this asks UIKit and
/// changes SDL's displays with no lock (UPSTREAM.md).
pub inline fn onApplicationDidChangeStatusBarOrientation() void {
    if (comptime !target.ios) @compileError("zplatform.system: ios.onApplicationDidChangeStatusBarOrientation exists only on iOS");
    thread_class.main();
    c.system.SDL_OnApplicationDidChangeStatusBarOrientation();
}
