//! What only some systems have (`SDL_system.h`): the sandbox the program
//! runs in, hooks on the native messages of Windows and X11, the graphics
//! adapter behind a display on Windows, a thread's priority on Linux, and
//! the calls an app's own iOS delegate makes for its lifecycle.
//!
//! Every function of this file compiles on every target. One that works on a
//! single system fails with `error.NotSupported` on the others, decided at
//! compile time, before the SDL function is called: SDL itself ignores the
//! X11 hook there and says nothing (UPSTREAM.md).
//!
//! What SDL has for a system this package does not build it for is in a
//! namespace of that system: `android`, `ios` and `gdk`. A call to one of
//! those compiled for another target is a compile error that says where the
//! function exists.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const thread = @import("thread.zig");
const thread_class = @import("thread/class.zig");
const video = @import("video.zig");

/// What only Android has.
pub const android = @import("system/android.zig");
/// What only iOS, tvOS and visionOS have.
pub const ios = @import("system/ios.zig");
/// What only Microsoft's GDK has.
pub const gdk = @import("system/gdk.zig");

const Error = err.Error;

const on_windows = builtin.target.os.tag == .windows;
const on_linux = builtin.target.os.tag == .linux and !builtin.target.abi.isAndroid();

/// The container a program runs in, as SDL's `SDL_Sandbox`. The enum is
/// open, since a later SDL may know more of them.
pub const Sandbox = enum(c.system.SDL_Sandbox) {
    /// None that SDL recognises. It does not look for a Windows app
    /// container or for Docker.
    none = c.system.SDL_SANDBOX_NONE,
    /// A container of another kind, on Linux.
    unknown_container = c.system.SDL_SANDBOX_UNKNOWN_CONTAINER,
    /// Flatpak.
    flatpak = c.system.SDL_SANDBOX_FLATPAK,
    /// Snap.
    snap = c.system.SDL_SANDBOX_SNAP,
    /// macOS's app sandbox.
    macos = c.system.SDL_SANDBOX_MACOS,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.system.SDL_Sandbox;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_SANDBOX_";
};

/// The container the program runs in, from the files and environment
/// variables it leaves. SDL looks once and keeps the answer for the process.
/// Any thread may call it.
pub fn getSandbox() Sandbox {
    return @fromBackingInt(c.system.SDL_GetSandbox());
}

/// Whether the device is a tablet. SDL asks only Android and iOS: it is
/// false on every desktop system, a tablet computer included. Any thread may
/// call it.
pub fn isTablet() bool {
    return c.system.SDL_IsTablet();
}

/// Whether the device is a television. SDL asks only Android and Apple's
/// systems for devices: it is false on every desktop system. Any thread may
/// call it.
pub fn isTv() bool {
    return c.system.SDL_IsTV();
}

/// What SDL holds for a hook: its function and userdata, both null for
/// none, and the number of the `set` call that gave it them, 0 for none.
/// The pair alone does not tell one context set twice from itself.
fn Held(comptime Callback: type) type {
    return struct {
        function: Callback,
        userdata: ?*anyopaque,
        serial: u64,

        const none: @This() = .{ .function = null, .userdata = null, .serial = 0 };
    };
}

/// The type of the callback `set` takes: SDL's `SDL_WindowsMessageHook` is
/// private in the raw layer, since SDL's header declares it for Windows
/// alone, so both hooks' types are read from the functions that take them.
fn CallbackOf(comptime set: []const u8) type {
    return @typeInfo(@TypeOf(@field(c.system, set))).@"fn".param_types[0].?;
}

/// The type a hook's callback points its second argument at.
fn PointeeOf(comptime Callback: type) type {
    const function = @typeInfo(@typeInfo(Callback).optional.child).pointer.child;
    const Argument = @typeInfo(function).@"fn".param_types[1].?;
    return @typeInfo(@typeInfo(Argument).optional.child).pointer.child;
}

const MessageHook = CallbackOf("SDL_SetWindowsMessageHook");
const EventHook = CallbackOf("SDL_SetX11EventHook");

/// The hooks SDL holds now. SDL has no function that reads them. Only the
/// main thread uses these, as each function here checks.
var message_hook: Held(MessageHook) = .none;
var event_hook: Held(EventHook) = .none;
/// The hooks set so far, of both kinds.
var hooks_set: u64 = 0;

/// The number of a hook being set.
fn nextSerial() u64 {
    hooks_set += 1;
    return hooks_set;
}

/// A message of Windows, SDL's pointer to the Win32 `MSG`. It is valid
/// during the hook's call.
pub const WindowsMessage = opaque {
    /// The raw layer's `MSG`, whose fields it does not know.
    pub const Raw = PointeeOf(MessageHook);

    /// The `MSG`, for the caller to cast to its own declaration of it:
    /// `const msg: *MSG = @ptrCast(@alignCast(message.ptr()));`
    pub fn ptr(self: *WindowsMessage) *anyopaque {
        return self;
    }
};

/// A Windows message hook from `setWindowsMessageHook`. `remove` puts back
/// the one it replaced.
pub const WindowsMessageHook = struct {
    /// The pair SDL holds.
    token: callback.Token(MessageHook),
    /// Which call of `setWindowsMessageHook` this is.
    serial: u64,
    /// The hook this one replaced.
    previous: Held(MessageHook),

    /// Puts back the hook this one replaced. Hooks are removed in the
    /// reverse order they were set; another order, or removing one twice,
    /// stops the program, in every build. Main thread only, where SDL also
    /// calls the hook, so no call to the context begins once it returns. A
    /// hook may remove itself.
    pub fn remove(self: WindowsMessageHook) void {
        thread_class.main();
        aegis.assert.invariant(
            message_hook.serial == self.serial,
            "zplatform.system: a Windows message hook was removed twice, or while a later one was still set; remove them once, in reverse order",
        );
        c.system.SDL_SetWindowsMessageHook(self.previous.function, self.previous.userdata);
        message_hook = self.previous;
        self.token.release();
    }
};

/// Has `context.message(message)` see each Windows message SDL's event pump
/// takes from the queue, before SDL translates and dispatches it: true lets
/// the message go on, false drops it. Fails with `error.NotSupported` off
/// Windows.
///
/// `context` points to a value whose type has
/// `pub fn message(self, message: *system.WindowsMessage) bool`.
/// It must stay valid until the hook is removed; `zplatform.quit` does not remove
/// it. The hook runs on the main thread, inside `events.pump` and what
/// pumps for it. It replaces the hook set before it, which `remove` puts
/// back and which sees nothing until then; one set through the raw layer is
/// not known here, and is gone.
///
/// Return true for every message the hook does not know, and always for
/// `WM_ENTERSIZEMOVE`, `WM_EXITSIZEMOVE`, `WM_ENTERMENULOOP` and
/// `WM_EXITMENULOOP`. SDL counts the loops Windows runs by them, and with one
/// dropped it takes a drag or a menu to be going on, or not, from then on.
///
/// Not every message comes this way:
///
/// - While the user drags or resizes a window, or a menu is open, Windows
///   runs its own loop, and SDL calls the hook from the window's procedure
///   with a `MSG` it fills itself. `time` and `pt` are 0 there, and a change
///   to `hwnd` has no effect.
/// - A message sent (not posted) to a window goes to its procedure without
///   the hook, outside such a loop. So do those SDL takes while it creates
///   or destroys a window.
/// - With `SDL_HINT_WINDOWS_ENABLE_MESSAGELOOP` at "0" SDL takes none, and
///   on another video driver (`offscreen`) there are none.
///
/// Main thread only.
pub fn setWindowsMessageHook(context: anytype) err.NotSupported!WindowsMessageHook {
    thread_class.main();
    const adapter = callback.view(MessageAdapter(@TypeOf(context)), context);
    const pending = callback.stored(MessageHook, "message", adapter);
    if (comptime !on_windows) return error.NotSupported;
    c.system.SDL_SetWindowsMessageHook(pending.function, pending.userdata);
    const hook: WindowsMessageHook = .{ .token = pending.commit(), .serial = nextSerial(), .previous = message_hook };
    message_hook = .{ .function = pending.function, .userdata = pending.userdata, .serial = hook.serial };
    return hook;
}

/// SDL's view of a message hook's context: SDL's pointer, never null, handed
/// on as a `*WindowsMessage`.
fn MessageAdapter(comptime Context: type) type {
    return opaque {
        const Self = @This();

        /// SDL's message hook.
        pub fn message(self: *Self, raw: ?*WindowsMessage.Raw) bool {
            const context = callback.contextOf(Context, self);
            return context.message(mirror.cast(*WindowsMessage, raw orelse return true));
        }
    };
}

/// An event of X11, SDL's pointer to Xlib's `XEvent`. It is valid during
/// the hook's call.
pub const X11Event = opaque {
    /// SDL's type, whose fields it does not declare.
    pub const Raw = PointeeOf(EventHook);

    /// The `XEvent`, for the caller to cast to its own declaration of it:
    /// `const event: *XEvent = @ptrCast(@alignCast(x11_event.ptr()));`
    pub fn ptr(self: *X11Event) *anyopaque {
        return self;
    }
};

/// An X11 event hook from `setX11EventHook`. `remove` puts back the one it
/// replaced.
pub const X11EventHook = struct {
    /// The pair SDL holds.
    token: callback.Token(EventHook),
    /// Which call of `setX11EventHook` this is.
    serial: u64,
    /// The hook this one replaced.
    previous: Held(EventHook),

    /// Puts back the hook this one replaced. Hooks are removed in the
    /// reverse order they were set; another order, or removing one twice,
    /// stops the program, in every build. Main thread only, where SDL also
    /// calls the hook, so no call to the context begins once it returns. A
    /// hook may remove itself.
    pub fn remove(self: X11EventHook) void {
        thread_class.main();
        aegis.assert.invariant(
            event_hook.serial == self.serial,
            "zplatform.system: an X11 event hook was removed twice, or while a later one was still set; remove them once, in reverse order",
        );
        c.system.SDL_SetX11EventHook(self.previous.function, self.previous.userdata);
        event_hook = self.previous;
        self.token.release();
    }
};

/// Has `context.event(event)` see each X11 event SDL's event pump takes,
/// before SDL handles it: true lets SDL handle it, false drops it. Fails
/// with `error.NotSupported` off Linux.
///
/// `context` points to a value whose type has
/// `pub fn event(self, event: *system.X11Event) bool`.
/// It must stay valid until the hook is removed; `zplatform.quit` does not remove
/// it. The hook runs on the main thread, inside `events.pump` and also
/// inside the window, clipboard and OpenGL calls that wait for the X server.
/// It replaces the hook set before it, which `remove` puts back and which
/// sees nothing until then; one set through the raw layer is not known here,
/// and is gone.
///
/// It succeeds on Linux whichever video driver runs, and is called only by
/// the X11 one: under Wayland, SDL's choice where there is both, it is never
/// called (`video.getCurrentDriver`). Not every event comes this way:
///
/// - Showing a window takes its `MapNotify`, and hiding one its
///   `UnmapNotify`, straight from Xlib's queue, inside that call. Turning a
///   window's border on or off takes one of each, if they have come. To learn
///   that a window was shown or hidden, watch SDL's own window events.
/// - When a window manager gives a window a new parent, the hook sees the
///   `UnmapNotify`, and SDL takes the `ReparentNotify` and the `MapNotify`
///   after it.
/// - An event the input method keeps for itself does not come, unless it is a
///   key's.
/// - SDL's own message box reads its events itself.
///
/// For a `GenericEvent` its data is already fetched, and false keeps it from
/// SDL's XInput2 code alone.
///
/// Main thread only.
pub fn setX11EventHook(context: anytype) err.NotSupported!X11EventHook {
    thread_class.main();
    const adapter = callback.view(EventAdapter(@TypeOf(context)), context);
    const pending = callback.stored(EventHook, "event", adapter);
    if (comptime !on_linux) return error.NotSupported;
    c.system.SDL_SetX11EventHook(pending.function, pending.userdata);
    const hook: X11EventHook = .{ .token = pending.commit(), .serial = nextSerial(), .previous = event_hook };
    event_hook = .{ .function = pending.function, .userdata = pending.userdata, .serial = hook.serial };
    return hook;
}

/// SDL's view of an event hook's context: SDL's pointer, never null, handed
/// on as an `*X11Event`.
fn EventAdapter(comptime Context: type) type {
    return opaque {
        const Self = @This();

        /// SDL's event hook.
        pub fn event(self: *Self, raw: ?*X11Event.Raw) bool {
            const context = callback.contextOf(Context, self);
            return context.event(mirror.cast(*X11Event, raw orelse return true));
        }
    };
}

/// The Direct3D 9 adapter that drives `display`, for
/// `IDirect3D9::CreateDevice`. Fails with `error.NotSupported` off Windows,
/// and with `error.SdlFailed` when Direct3D 9 is missing or `display` is
/// unknown, or is not of the `windows` video driver.
///
/// When no adapter has the display's name SDL answers 0, the default
/// adapter, and nothing tells that apart from a match. SDL loads Direct3D 9
/// for each call: ask once, not per frame. Main thread only.
pub fn getDirect3D9AdapterIndex(display: video.DisplayId) (Error || err.NotSupported)!c_int {
    thread_class.main();
    if (comptime !on_windows) return error.NotSupported;
    return err.nonNegative(c.system.SDL_GetDirect3D9AdapterIndex(@backingInt(display)));
}

/// Where DXGI has a display.
pub const DxgiOutput = struct {
    /// The adapter, for `IDXGIFactory::EnumAdapters`.
    adapter: c_int,
    /// The adapter's output, for `IDXGIAdapter::EnumOutputs`.
    output: c_int,
};

/// The DXGI adapter and output of `display`. Fails with `error.NotSupported`
/// off Windows, and with `error.SdlFailed` when DXGI is missing, has no
/// output of the display's name, or `display` is unknown or is not of the
/// `windows` video driver. SDL walks the adapters for each call: ask once,
/// not per frame. Main thread only.
pub fn getDxgiOutputInfo(display: video.DisplayId) (Error || err.NotSupported)!DxgiOutput {
    thread_class.main();
    if (comptime !on_windows) return error.NotSupported;
    var found: DxgiOutput = .{ .adapter = -1, .output = -1 };
    try err.ok(c.system.SDL_GetDXGIOutputInfo(@backingInt(display), &found.adapter, &found.output));
    return found;
}

/// Sets the nice value of a thread of this process on Linux, from -20, the
/// most of the processor, to 19, the least; the kernel cuts one outside that
/// range to it. Fails with `error.NotSupported` off Linux.
///
/// `id` is the kernel's number for the thread, `std.Thread.getCurrentId()`
/// on it, not a `thread.Id`. Do not pass 0 for the calling thread: the
/// kernel takes it, RealtimeKit does not.
///
/// Lowering a nice value needs a privilege. When the kernel refuses, SDL
/// asks RealtimeKit over D-Bus and waits for the answer, which can take more
/// than a second, and which may set a higher nice value than was asked for.
/// Call it once as the thread starts. Any thread may call it.
pub fn setLinuxThreadPriority(id: std.Thread.Id, nice: c_int) (Error || err.NotSupported)!void {
    if (comptime !on_linux) return error.NotSupported;
    return err.ok(c.system.SDL_SetLinuxThreadPriority(id, nice));
}

/// How `setLinuxThreadPriorityAndPolicy` has a thread scheduled.
pub const LinuxScheduling = enum {
    /// By a nice value: 19 for `low`, 0 for `normal`, -10 for `high` and
    /// -20 for `time_critical`. The thread keeps the policy it has.
    nice,
    /// Before every thread that is not realtime (`SCHED_RR`), at a priority
    /// RealtimeKit allows.
    realtime,
};

/// Sets the priority of a thread of this process on Linux, by nice value or
/// as a realtime thread. `id` is as in `setLinuxThreadPriority`, and so are
/// the D-Bus request and its wait. Fails with `error.NotSupported` off
/// Linux.
///
/// SDL's own function takes any scheduling policy, and sets none of them:
/// it hears only whether the policy is a realtime one, and RealtimeKit
/// gives `SCHED_RR` for `SCHED_FIFO` too. So this one offers the two things
/// it does.
///
/// `realtime` always goes through RealtimeKit, even in a program with the
/// privilege to set it itself, and fails without it. Before it asks, and so
/// even when it then fails, SDL
///
/// - sets the process's limit on the processor time a realtime thread takes
///   without a blocking call (`RLIMIT_RTTIME`) to what RealtimeKit allows,
///   or to 0.2 seconds when it does not say, for good. At half of that the
///   kernel sends SIGXCPU, which ends a program that does not handle it, and
///   at the whole it kills the program;
/// - has the calling thread's children start with the normal policy
///   (`SCHED_RESET_ON_FORK`), whichever thread `id` names.
///
/// Any thread may call it.
pub fn setLinuxThreadPriorityAndPolicy(id: std.Thread.Id, priority: thread.Priority, scheduling: LinuxScheduling) (Error || err.NotSupported)!void {
    if (comptime !on_linux) return error.NotSupported;
    // glint-ignore: P007 -- the kernel's numbers for its scheduling policies, by name; no call is made through them
    const mode: std.os.linux.SCHED.Mode = switch (scheduling) {
        .nice => .NORMAL,
        .realtime => .RR,
    };
    // safe: SDL numbers its four priorities from 0, which an int holds.
    const level: c_int = @intCast(@backingInt(priority));
    return err.ok(c.system.SDL_SetLinuxThreadPriorityAndPolicy(id, level, @backingInt(mode)));
}

// The calls an app makes from its own iOS application delegate, in place of
// SDL's. SDL has these on every system, so that they can be tested on one;
// `ios` has the one more that only iOS does.

/// Tells SDL the app is about to be ended: SDL sends
/// `events.EventType.terminating`.
///
/// This and the five functions after it are for a program that has its own
/// iOS application delegate in place of SDL's, which calls each from the
/// delegate's method of that name. The event is never queued: event watches
/// (`events.addWatch`) and the filter see it on the calling thread, before
/// the call returns. Its timestamp is 0, and only its type and timestamp are
/// set. Nothing is sent while the event is turned off
/// (`events.setEnabled`). Any thread may call it.
pub fn onApplicationWillTerminate() void {
    c.system.SDL_OnApplicationWillTerminate();
}

/// Tells SDL the system is low on memory: SDL sends
/// `events.EventType.low_memory`, as `onApplicationWillTerminate` says. Any
/// thread may call it.
pub fn onApplicationDidReceiveMemoryWarning() void {
    c.system.SDL_OnApplicationDidReceiveMemoryWarning();
}

/// Tells SDL the app is about to go to the background. SDL marks every
/// window minimized, takes the keyboard focus from the one that has it, and
/// sends `events.EventType.will_enter_background`, as
/// `onApplicationWillTerminate` says.
///
/// Main thread only. SDL's header allows any thread, but this walks SDL's
/// windows with no lock (UPSTREAM.md).
pub fn onApplicationWillEnterBackground() void {
    thread_class.main();
    c.system.SDL_OnApplicationWillEnterBackground();
}

/// Tells SDL the app went to the background: SDL sends
/// `events.EventType.did_enter_background`, as
/// `onApplicationWillTerminate` says. Any thread may call it.
pub fn onApplicationDidEnterBackground() void {
    c.system.SDL_OnApplicationDidEnterBackground();
}

/// Tells SDL the app is about to come to the foreground: SDL sends
/// `events.EventType.will_enter_foreground`, as
/// `onApplicationWillTerminate` says. Any thread may call it.
pub fn onApplicationWillEnterForeground() void {
    c.system.SDL_OnApplicationWillEnterForeground();
}

/// Tells SDL the app came to the foreground. SDL sends
/// `events.EventType.did_enter_foreground`, as `onApplicationWillTerminate`
/// says, then marks every window restored, which clears a window's maximized
/// flag too, and gives the keyboard focus back to the window
/// `onApplicationWillEnterBackground` took it from.
///
/// Main thread only, for the reason given there.
pub fn onApplicationDidEnterForeground() void {
    thread_class.main();
    c.system.SDL_OnApplicationDidEnterForeground();
}
