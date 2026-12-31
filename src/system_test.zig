const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const events = @import("events.zig");
const init = @import("init.zig");
const keyboard = @import("keyboard.zig");
const system = @import("system.zig");
const video = @import("video.zig");
const headless = @import("testing/headless.zig");
const windows = @import("testing/windows.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualSlices = std.testing.expectEqualSlices;
const expectError = std.testing.expectError;

const EventType = events.EventType;

const on_windows = builtin.target.os.tag == .windows;
const on_linux = builtin.target.os.tag == .linux and !builtin.target.abi.isAndroid();

test "a desktop system is no tablet and no television, and its sandbox is one SDL names" {
    try headless.setUp();
    try expectEqual(false, system.isTablet());
    try expectEqual(false, system.isTv());
    const sandbox = system.getSandbox();
    try expectEqual(c.system.SDL_GetSandbox(), @backingInt(sandbox));
    switch (sandbox) {
        .none => {},
        .macos => try expect(builtin.target.os.tag == .macos),
        .flatpak, .snap, .unknown_container => try expect(on_linux),
        _ => return error.TestUnexpectedResult,
    }
}

test "what one platform alone has can be named on every target" {
    try headless.setUp();
    // A call would not compile here (src/testing/platform_misuse/). The
    // address of each function must.
    comptime {
        for ([_]type{ system.android, system.ios, system.gdk }) |Namespace| {
            for (@typeInfo(Namespace).@"struct".decl_names) |name| {
                const F = @TypeOf(@field(Namespace, name));
                if (@typeInfo(F) != .@"fn" or @typeInfo(F).@"fn".is_generic) continue;
                _ = &@field(Namespace, name);
            }
        }
    }
}

//=============================================================================
// The app's lifecycle
//=============================================================================

/// The lifecycle events an event watch sees, and what SDL makes of the
/// windows beside them.
const Lifecycle = struct {
    seen: [16]EventType = undefined,
    count: usize = 0,
    /// Whether each was seen on the thread that made the watch, with a
    /// timestamp of 0 where it is the app's.
    as_said: bool = true,
    thread: std.Thread.Id,

    pub fn watch(self: *Lifecycle, event: *const events.Event) void {
        const of_app = switch (event.getType()) {
            .terminating, .low_memory, .will_enter_background, .did_enter_background, .will_enter_foreground, .did_enter_foreground => true,
            .window_minimized, .window_restored => false,
            else => return,
        };
        if (self.thread != std.Thread.getCurrentId()) self.as_said = false;
        if (of_app and event.common.timestamp.raw() != 0) self.as_said = false;
        if (self.count == self.seen.len) return;
        self.seen[self.count] = event.getType();
        self.count += 1;
    }

    fn expectSeen(self: *Lifecycle, wanted: []const EventType) !void {
        try expectEqualSlices(EventType, wanted, self.seen[0..self.count]);
        try expect(self.as_said);
        self.count = 0;
    }
};

test "each lifecycle call sends its event to the watches, at once and unqueued" {
    try headless.setUp();
    try init.init(.{ .events = true });
    defer init.quitSubSystem(.{ .events = true });
    var lifecycle: Lifecycle = .{ .thread = std.Thread.getCurrentId() };
    const watch = try events.addWatch(&lifecycle);
    defer watch.remove();

    const calls = [_]struct { *const fn () void, EventType }{
        .{ system.onApplicationWillTerminate, .terminating },
        .{ system.onApplicationDidReceiveMemoryWarning, .low_memory },
        .{ system.onApplicationWillEnterBackground, .will_enter_background },
        .{ system.onApplicationDidEnterBackground, .did_enter_background },
        .{ system.onApplicationWillEnterForeground, .will_enter_foreground },
        .{ system.onApplicationDidEnterForeground, .did_enter_foreground },
    };
    for (calls) |call| {
        call[0]();
        try lifecycle.expectSeen(&.{call[1]});
        try expect(!events.has(.only(call[1])));

        events.setEnabled(call[1], false);
        defer events.setEnabled(call[1], true);
        call[0]();
        try lifecycle.expectSeen(&.{});
    }
}

test "going to the background minimizes the windows and takes the focus; coming back undoes both" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(.{ .video = true });
    const window = try windows.create("lifecycle", 64, 64, .{});
    defer window.destroy();
    try expect(!window.getFlags().minimized);
    // The offscreen driver gives a window it shows the focus.
    try expectEqual(@as(?*video.Window, window), keyboard.getFocus());

    var lifecycle: Lifecycle = .{ .thread = std.Thread.getCurrentId() };
    const watch = try events.addWatch(&lifecycle);
    defer watch.remove();

    system.onApplicationWillEnterBackground();
    try lifecycle.expectSeen(&.{ .window_minimized, .will_enter_background });
    try expect(window.getFlags().minimized);
    try expectEqual(@as(?*video.Window, null), keyboard.getFocus());

    system.onApplicationDidEnterBackground();
    system.onApplicationWillEnterForeground();
    try lifecycle.expectSeen(&.{ .did_enter_background, .will_enter_foreground });
    try expect(window.getFlags().minimized);

    system.onApplicationDidEnterForeground();
    try lifecycle.expectSeen(&.{ .did_enter_foreground, .window_restored });
    try expect(!window.getFlags().minimized);
    try expectEqual(@as(?*video.Window, window), keyboard.getFocus());
}

//=============================================================================
// The hooks
//=============================================================================

/// A context for both hooks.
const Hooked = struct {
    keep: bool,
    count: usize = 0,
    last: ?*anyopaque = null,

    pub fn message(self: *Hooked, native: *system.WindowsMessage) bool {
        return self.saw(native.ptr());
    }

    pub fn event(self: *Hooked, native: *system.X11Event) bool {
        return self.saw(native.ptr());
    }

    fn saw(self: *Hooked, native: *anyopaque) bool {
        self.count += 1;
        self.last = native;
        return self.keep;
    }
};

test "setWindowsMessageHook: hooks nest on Windows, and are not supported elsewhere" {
    try headless.setUp();
    try expectHook(on_windows, system.WindowsMessage, setMessage);
}

test "setX11EventHook: hooks nest on Linux, and are not supported elsewhere" {
    try headless.setUp();
    try expectHook(on_linux, system.X11Event, setEvent);
}

fn setMessage(context: *Hooked) err.NotSupported!system.WindowsMessageHook {
    return system.setWindowsMessageHook(context);
}

fn setEvent(context: *Hooked) err.NotSupported!system.X11EventHook {
    return system.setX11EventHook(context);
}

/// Sets a hook, and a second over it, with `set`, and calls the pair each
/// gave SDL as SDL does, with a pointer to a `Native`.
fn expectHook(comptime supported: bool, comptime Native: type, comptime set: anytype) !void {
    const baseline = callback.live();
    var outer: Hooked = .{ .keep = true };
    if (!supported) {
        try expectError(error.NotSupported, set(&outer));
        try expectEqual(baseline, callback.live());
        return;
    }

    const first = try set(&outer);
    if (baseline) |count| try expectEqual(count + 1, callback.live().?);
    var native: [32]u64 = @splat(0);
    const raw: *Native.Raw = @ptrCast(&native);
    try expectEqual(true, first.token.function(first.token.userdata, raw));
    try expectEqual(@as(usize, 1), outer.count);
    try expectEqual(@as(?*anyopaque, &native), outer.last);
    // SDL passes no null; the context is not called with one.
    try expectEqual(true, first.token.function(first.token.userdata, null));
    try expectEqual(@as(usize, 1), outer.count);

    var inner: Hooked = .{ .keep = false };
    const second = try set(&inner);
    try expect(second.previous.function == first.token.function);
    try expectEqual(first.token.userdata, second.previous.userdata);
    try expectEqual(false, second.token.function(second.token.userdata, raw));
    try expectEqual(@as(usize, 1), inner.count);
    try expectEqual(@as(usize, 1), outer.count);

    // Each removal checks that its own hook is the one set, so the first
    // goes only if the second's put it back.
    second.remove();
    first.remove();
    try expectEqual(baseline, callback.live());
    // Nothing is left behind the next one.
    const again = try set(&outer);
    try expect(again.previous.function == null);
    again.remove();

    // One context set twice gives SDL one pair twice, and is two hooks.
    const lower = try set(&outer);
    const upper = try set(&outer);
    try expectEqual(lower.token.userdata, upper.token.userdata);
    try expect(lower.serial != upper.serial);
    try expectEqual(lower.serial, upper.previous.serial);
    upper.remove();
    lower.remove();
    try expectEqual(baseline, callback.live());
}

//=============================================================================
// Windows' adapters and Linux's priorities
//=============================================================================

test "the adapter lookups are not supported off Windows, and refuse another driver's display on it" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(.{ .video = true });
    const display = try video.getPrimaryDisplay();
    const wanted = if (on_windows) error.SdlFailed else error.NotSupported;
    try expectError(wanted, system.getDirect3D9AdapterIndex(display));
    try expectError(wanted, system.getDxgiOutputInfo(display));
}

/// The nice value of thread `id`, as the kernel has it.
fn niceOf(id: std.Thread.Id) i64 {
    // The system call answers 20 less the nice value, to keep above 0.
    const answer = std.os.linux.syscall2(.getpriority, 0, id);
    return 20 - @as(i64, @intCast(answer));
}

const Worker = struct {
    by_nice: ?anyerror = null,
    by_priority: ?anyerror = null,
    nice: i64 = 0,
    low: i64 = 0,

    /// Lowers its own thread's priority twice, which needs no privilege.
    fn run(self: *Worker) void {
        const id = std.Thread.getCurrentId();
        system.setLinuxThreadPriority(id, 10) catch |e| {
            self.by_nice = e;
        };
        if (on_linux) self.nice = niceOf(id);
        system.setLinuxThreadPriorityAndPolicy(id, .low, .nice) catch |e| {
            self.by_priority = e;
        };
        if (on_linux) self.low = niceOf(id);
    }
};

test "a way of scheduling a Linux thread is the kernel's number for its policy" {
    try headless.setUp();
    const Mode = std.os.linux.SCHED.Mode;
    try expectEqual(@as(c_int, @backingInt(Mode.NORMAL)), @backingInt(system.LinuxScheduling.nice));
    try expectEqual(@as(c_int, @backingInt(Mode.RR)), @backingInt(system.LinuxScheduling.realtime));
}

test "a thread's nice value is set on Linux, for that thread alone, and not supported elsewhere" {
    try headless.setUp();
    const here = if (on_linux) niceOf(std.Thread.getCurrentId()) else 0;
    var worker: Worker = .{};
    const thread = try std.Thread.spawn(.{}, Worker.run, .{&worker});
    thread.join();
    if (!on_linux) {
        try expectEqual(@as(?anyerror, error.NotSupported), worker.by_nice);
        try expectEqual(@as(?anyerror, error.NotSupported), worker.by_priority);
        return;
    }
    // Under a runner that is nicer than 10 already, 10 needs a privilege.
    if (here <= 10) {
        try expectEqual(@as(?anyerror, null), worker.by_nice);
        try expectEqual(@as(i64, 10), worker.nice);
    }
    try expectEqual(@as(?anyerror, null), worker.by_priority);
    try expectEqual(@as(i64, 19), worker.low);
    try expectEqual(here, niceOf(std.Thread.getCurrentId()));
}
