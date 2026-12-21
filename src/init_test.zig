const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const init = @import("init.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

test "flags reach SDL as SDL's own bits" {
    try headless.setUp();
    const pairs = [_]struct { init.Flags, c.init.SDL_InitFlags }{
        .{ .{ .audio = true }, c.init.SDL_INIT_AUDIO },
        .{ .{ .video = true }, c.init.SDL_INIT_VIDEO },
        .{ .{ .joystick = true }, c.init.SDL_INIT_JOYSTICK },
        .{ .{ .haptic = true }, c.init.SDL_INIT_HAPTIC },
        .{ .{ .gamepad = true }, c.init.SDL_INIT_GAMEPAD },
        .{ .{ .events = true }, c.init.SDL_INIT_EVENTS },
        .{ .{ .sensor = true }, c.init.SDL_INIT_SENSOR },
        .{ .{ .camera = true }, c.init.SDL_INIT_CAMERA },
    };
    for (pairs) |pair| try expectEqual(pair[1], @backingInt(pair[0]));
}

test "a subsystem runs between its init and its quit, and wasInit reports it" {
    try headless.setUp();
    try expect(!init.wasInit(.{ .events = true }).events);
    try init.init(.{ .events = true });
    try expect(init.wasInit(.{ .events = true }).events);
    try expect(init.wasInit(.{}).events);
    try init.initSubSystem(.{ .events = true });
    init.quitSubSystem(.{ .events = true });
    try expect(init.wasInit(.{}).events);
    init.quitSubSystem(.{ .events = true });
    try expect(!init.wasInit(.{ .events = true }).events);
}

test "init fails with SDL's message for a subsystem this build cannot start" {
    try headless.setUp();
    // The camera driver is chosen by name; one that does not exist fails.
    const hint = c.hints.SDL_HINT_CAMERA_DRIVER;
    if (!c.hints.SDL_SetHintWithPriority(hint, "zplatform-no-such-driver", c.hints.SDL_HINT_OVERRIDE)) return error.SdlFailed;
    // Restores the headless camera driver, which setUp selected.
    defer headless.applyHints() catch {};
    try expectError(error.SdlFailed, init.init(.{ .camera = true }));
    try expect(err.lastError().len > 0);
    try expectError(error.SdlFailed, init.initSubSystem(.{ .camera = true }));
    try expect(!init.wasInit(.{}).camera);
}

test "quit stops every subsystem, and SDL starts again after it" {
    try headless.setUp();
    try init.init(.{ .events = true });
    init.quit();
    try expect(!init.wasInit(.{}).events);
    // SDL_Quit dropped every hint, the headless drivers' included.
    try headless.applyHints();
    try init.init(.{ .events = true });
    init.quitSubSystem(.{ .events = true });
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
    try init.runOnMainThread(ByValue{ .ran = &ran });
    try expect(ran);

    var recorder: Recorder = .{};
    try init.queueOnMainThread(&recorder);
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
        const outcome = if (self.wait) init.runOnMainThread(&self.recorder) else init.queueOnMainThread(&self.recorder);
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

test "the app's metadata reads back, and null removes it" {
    try headless.setUp();
    const props = c.init;
    try init.setAppMetadata("zplatform tests", "1.2.3", "org.zplatform.tests");
    try expectEqualStrings("zplatform tests", init.getAppMetadataProperty(props.SDL_PROP_APP_METADATA_NAME_STRING).?);
    try expectEqualStrings("1.2.3", init.getAppMetadataProperty(props.SDL_PROP_APP_METADATA_VERSION_STRING).?);
    try expectEqualStrings("org.zplatform.tests", init.getAppMetadataProperty(props.SDL_PROP_APP_METADATA_IDENTIFIER_STRING).?);

    try init.setAppMetadataProperty(props.SDL_PROP_APP_METADATA_CREATOR_STRING, "the zplatform authors");
    try expectEqualStrings("the zplatform authors", init.getAppMetadataProperty(props.SDL_PROP_APP_METADATA_CREATOR_STRING).?);
    try init.setAppMetadataProperty(props.SDL_PROP_APP_METADATA_CREATOR_STRING, null);
    try expectEqual(@as(?[:0]const u8, null), init.getAppMetadataProperty(props.SDL_PROP_APP_METADATA_CREATOR_STRING));

    try init.setAppMetadata(null, null, null);
    try expectEqual(@as(?[:0]const u8, null), init.getAppMetadataProperty(props.SDL_PROP_APP_METADATA_VERSION_STRING));
    // The type has a default.
    try expectEqualStrings("application", init.getAppMetadataProperty(props.SDL_PROP_APP_METADATA_TYPE_STRING).?);
}

test "a metadata name SDL does not list is refused" {
    try headless.setUp();
    try expectError(error.SdlFailed, init.setAppMetadataProperty("zplatform.not.metadata", "x"));
    try expectEqual(@as(?[:0]const u8, null), init.getAppMetadataProperty("zplatform.not.metadata"));
}
