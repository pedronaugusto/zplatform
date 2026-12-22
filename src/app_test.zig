const builtin = @import("builtin");
const std = @import("std");
const c = @import("c.zig");
const app = @import("app.zig");
const events = @import("events.zig");
const init = @import("init.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

/// What the callbacks saw, across one run.
const Log = struct {
    inits: usize = 0,
    iterations: usize = 0,
    quit_event: bool = false,
    outcome: ?app.Outcome = null,
    quits: usize = 0,
};

/// How a `Script` app ends.
const Ending = enum { success, flow_failure, iterate_error, event_error, init_error };

/// An app that iterates a few times, pushes a quit event, and ends as told.
const Script = struct {
    log: *Log,
    ending: Ending,

    const Args = struct { log: *Log, ending: Ending };

    pub fn init(args: Args) error{InitFailed}!Script {
        args.log.inits += 1;
        if (args.ending == .init_error) return error.InitFailed;
        return .{ .log = args.log, .ending = args.ending };
    }

    pub fn iterate(self: *Script) error{IterateFailed}!app.Flow {
        self.log.iterations += 1;
        if (self.log.iterations == 3) {
            if (self.ending == .iterate_error) return error.IterateFailed;
            var request: events.Event = .zero;
            request.quit = .{ .type = .quit, .reserved = 0, .timestamp = .fromRaw(0) };
            events.pushEvent(&request) catch {};
        }
        return .@"continue";
    }

    pub fn event(self: *Script, delivered: *const events.Event) error{EventFailed}!app.Flow {
        if (delivered.getType() != .quit) return .@"continue";
        self.log.quit_event = true;
        return switch (self.ending) {
            .success => .success,
            .flow_failure => .failure,
            .event_error => error.EventFailed,
            else => .@"continue",
        };
    }

    pub fn quit(self: *Script, outcome: app.Outcome) void {
        self.log.quits += 1;
        self.log.outcome = outcome;
    }
};

/// Runs a `Script` to `ending`, then selects the headless drivers again,
/// since SDL quits at the end of the callbacks.
fn runScript(log: *Log, ending: Ending) !void {
    defer headless.applyHints() catch {};
    return app.run(Script, Script.Args{ .log = log, .ending = ending });
}

test "flows and outcomes are SDL's values, and the desktop needs no main entry" {
    try headless.setUp();
    try expectEqual(c.init.SDL_APP_CONTINUE, @backingInt(app.Flow.@"continue"));
    try expectEqual(c.init.SDL_APP_FAILURE, @backingInt(app.Flow.failure));
    try expectEqual(c.init.SDL_APP_SUCCESS, @backingInt(app.Outcome.success));
    try expect(!app.main_needed);
    try expect(app.isMainReady());
}

test "run drives the callbacks until an event ends the app, then calls quit" {
    try headless.setUp();
    var log: Log = .{};
    try runScript(&log, .success);
    try expectEqual(@as(usize, 1), log.inits);
    try expect(log.iterations >= 3);
    try expect(log.quit_event);
    try expectEqual(@as(usize, 1), log.quits);
    try expectEqual(app.Outcome.success, log.outcome.?);
}

test "run returns the error a callback returned, after quit" {
    try headless.setUp();
    var iterate_log: Log = .{};
    try expectError(error.IterateFailed, runScript(&iterate_log, .iterate_error));
    try expectEqual(app.Outcome.failure, iterate_log.outcome.?);
    try expectEqual(@as(usize, 1), iterate_log.quits);

    var event_log: Log = .{};
    try expectError(error.EventFailed, runScript(&event_log, .event_error));
    try expectEqual(app.Outcome.failure, event_log.outcome.?);
}

test "a failure flow returns AppFailed, and a failed init skips quit" {
    try headless.setUp();
    var flow_log: Log = .{};
    try expectError(error.AppFailed, runScript(&flow_log, .flow_failure));
    try expectEqual(app.Outcome.failure, flow_log.outcome.?);

    var init_log: Log = .{};
    try expectError(error.InitFailed, runScript(&init_log, .init_error));
    try expectEqual(@as(usize, 1), init_log.inits);
    try expectEqual(@as(usize, 0), init_log.quits);
    try expectEqual(@as(usize, 0), init_log.iterations);
}

/// The app's main as `runMain` and an exported main call it.
const Main = struct {
    var calls: usize = 0;
    var fail = false;

    fn run() error{MainFailed}!void {
        calls += 1;
        if (fail) return error.MainFailed;
    }

    fn plain() void {
        calls += 1;
    }
};

test "runMain calls the main once and returns its error" {
    try headless.setUp();
    Main.calls = 0;
    Main.fail = false;
    try app.runMain(Main.run);
    try expectEqual(@as(usize, 1), Main.calls);
    Main.fail = true;
    defer Main.fail = false;
    try expectError(error.MainFailed, app.runMain(Main.run));
    try expectEqual(@as(usize, 2), Main.calls);
    try app.runMain(Main.plain);
    try expectEqual(@as(usize, 3), Main.calls);
    try expect(app.isMainReady());
}

comptime {
    app.exportMain(Main.run, .{ .name = "zplatform_test_exported_main" });
}

const exported_main = @extern(*const fn (c_int, ?[*]?[*:0]u8) callconv(.c) c_int, .{ .name = "zplatform_test_exported_main" });

test "an exported main is SDL's C main function for the app's own" {
    try headless.setUp();
    Main.calls = 0;
    Main.fail = false;
    try expectEqual(@as(c_int, 0), exported_main(0, null));
    try expectEqual(@as(usize, 1), Main.calls);
    Main.fail = true;
    defer Main.fail = false;
    try expectEqual(@as(c_int, 1), exported_main(0, null));
}

test "setMainReady leaves init working, a window class registers on Windows alone, and the GDK call is refused" {
    try headless.setUp();
    app.setMainReady();
    try expect(app.isMainReady());
    if (builtin.target.os.tag == .windows) {
        // Counted: the class goes with the last of the two.
        try app.registerApp("zplatform test", 0, null);
        try app.registerApp(null, 0, null);
        app.unregisterApp();
        app.unregisterApp();
        // One too many does nothing.
        app.unregisterApp();
        try app.registerApp("zplatform test", 0, null);
        app.unregisterApp();
    } else {
        try expectError(error.SdlFailed, app.registerApp("zplatform test", 0, null));
        try expect(std.mem.find(u8, @import("error.zig").lastError(), "not supported") != null);
        try expectError(error.SdlFailed, app.registerApp(null, 0, null));
        app.unregisterApp();
    }
    @import("error.zig").clearError();
    app.gdkSuspendComplete();
    try expect(std.mem.find(u8, @import("error.zig").lastError(), "not supported") != null);
    try init.init(.{ .events = true });
    init.quitSubSystem(.{ .events = true });
}
