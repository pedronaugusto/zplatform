const std = @import("std");
const app = @import("../app.zig");
const c = @import("../c.zig");
const err = @import("../error.zig");
const init = @import("../init.zig");
const headless = @import("../testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "isMainThread tells the main thread from another" {
    try headless.setUp();
    try expect(app.isMainThread());
    const Probe = struct {
        fn ask(answer: *bool) void {
            answer.* = app.isMainThread();
        }
    };
    var other = true;
    const thread = try std.Thread.spawn(.{}, Probe.ask, .{&other});
    thread.join();
    try expect(!other);
}

const Recorder = struct {
    ran: std.atomic.Value(bool) = .init(false),
    thread: std.atomic.Value(std.Thread.Id) = .init(0),

    pub fn run(self: *Recorder) void {
        self.thread.store(std.Thread.getCurrentId(), .monotonic);
        self.ran.store(true, .release);
    }
};

const ByValue = struct {
    ran: *bool,
    pub fn run(self: ByValue) void {
        self.ran.* = true;
    }
};

test "on the main thread, runOnMainThread and queueOnMainThread run at once" {
    try headless.setUp();
    try init.init(.{ .events = true });
    defer init.quitSubSystem(.{ .events = true });

    var ran = false;
    try app.runOnMainThread(ByValue{ .ran = &ran });
    try expect(ran);

    var recorder: Recorder = .{};
    try app.queueOnMainThread(&recorder);
    try expect(recorder.ran.load(.acquire));
    try expectEqual(std.Thread.getCurrentId(), recorder.thread.load(.monotonic));
}

const Worker = struct {
    recorder: Recorder = .{},
    calling: std.atomic.Value(bool) = .init(false),
    result: ?err.Error = null,
    wait: bool,

    fn work(self: *Worker) void {
        self.calling.store(true, .release);
        const outcome = if (self.wait) app.runOnMainThread(&self.recorder) else app.queueOnMainThread(&self.recorder);
        outcome catch |failure| {
            self.result = failure;
        };
    }
};

/// Pumps events on this thread, which runs what other threads queued for
/// the main thread, until `done` holds.
fn pumpUntil(done: *const std.atomic.Value(bool)) !void {
    var pumps: u32 = 0;
    while (!done.load(.acquire)) : (pumps += 1) {
        if (pumps == 5_000) return error.NeverRan;
        c.events.SDL_PumpEvents();
        c.timer.SDL_Delay(1);
    }
}

test "from another thread, a call runs on the main thread when it pumps events, waited for or not" {
    try headless.setUp();
    try init.init(.{ .events = true });
    defer init.quitSubSystem(.{ .events = true });

    for ([_]bool{ true, false }) |wait| {
        var worker: Worker = .{ .wait = wait };
        const thread = try std.Thread.spawn(.{}, Worker.work, .{&worker});
        try pumpUntil(&worker.recorder.ran);
        thread.join();
        try expectEqual(@as(?err.Error, null), worker.result);
        try expectEqual(std.Thread.getCurrentId(), worker.recorder.thread.load(.monotonic));
    }
}

test "a waited call fails when the events subsystem quits before the main thread ran it" {
    try headless.setUp();
    var attempt: u32 = 0;
    while (attempt < 5) : (attempt += 1) {
        try init.init(.{ .events = true });
        var worker: Worker = .{ .wait = true };
        const thread = try std.Thread.spawn(.{}, Worker.work, .{&worker});
        while (!worker.calling.load(.acquire)) std.Thread.yield() catch {};
        // Give the worker time to queue the call, then quit without pumping.
        c.timer.SDL_Delay(50 * (attempt + 1));
        init.quitSubSystem(.{ .events = true });
        thread.join();
        // A worker that reached SDL only after the quit ran its call at once;
        // try again, waiting longer.
        if (worker.recorder.ran.load(.acquire)) continue;
        try expectEqual(@as(?err.Error, error.SdlFailed), worker.result);
        return;
    }
    return error.NeverCanceled;
}
