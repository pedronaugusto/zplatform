const std = @import("std");
const c = @import("c.zig");
const assert = @import("assert.zig");
const log = @import("log.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// Decides every assertion as `decision` says, and keeps the last one.
const Decider = struct {
    decision: assert.State,
    calls: usize = 0,
    last: ?*const assert.Data = null,

    pub fn handle(self: *Decider, data: ?*const assert.Data) assert.State {
        self.calls += 1;
        self.last = data;
        return self.decision;
    }
};

/// Fails one assertion at its own call site.
fn failOnce() assert.State {
    return assert.report("1 + 1 == 3", @src());
}

test "a failed assertion reaches the handler with its condition and place, and its decision comes back" {
    try headless.setUp();
    assert.resetReport();
    defer assert.resetReport();
    var decider: Decider = .{ .decision = .retry };
    const handler = assert.setHandler(&decider);
    defer handler.remove();

    try expectEqual(assert.State.retry, failOnce());
    try expectEqual(@as(usize, 1), decider.calls);
    const data = decider.last.?;
    try expectEqualStrings("1 + 1 == 3", std.mem.span(data.condition.?));
    try expectEqualStrings("failOnce", std.mem.span(data.function.?));
    try expect(std.mem.endsWith(u8, std.mem.span(data.filename.?), "assert_test.zig"));
    try expect(data.linenum > 0);
    try expectEqual(@as(c_uint, 1), data.trigger_count);

    decider.decision = .@"break";
    try expectEqual(assert.State.@"break", failOnce());
    decider.decision = .ignore;
    try expectEqual(assert.State.ignore, failOnce());
    try expectEqual(@as(c_uint, 3), data.trigger_count);
}

test "always_ignore reads as ignore, and the handler is not asked again until the report is reset" {
    try headless.setUp();
    assert.resetReport();
    defer assert.resetReport();
    var decider: Decider = .{ .decision = .always_ignore };
    const handler = assert.setHandler(&decider);
    defer handler.remove();

    try expectEqual(assert.State.ignore, failOnce());
    try expectEqual(assert.State.ignore, failOnce());
    try expectEqual(@as(usize, 1), decider.calls);
    try expect(decider.last.?.always_ignore);
    try expectEqual(@as(c_uint, 2), decider.last.?.trigger_count);

    assert.resetReport();
    decider.decision = .retry;
    try expectEqual(assert.State.retry, failOnce());
    try expectEqual(@as(usize, 2), decider.calls);
}

fn failElsewhere() assert.State {
    return assert.report("false", @src());
}

/// Answers `always_ignore`, and keeps the line of each assertion it is given.
const Lines = struct {
    seen: [4]c_int = undefined,
    count: usize = 0,

    pub fn handle(self: *Lines, data: ?*const assert.Data) assert.State {
        self.seen[self.count] = data.?.linenum;
        self.count += 1;
        return .always_ignore;
    }
};

test "two places with one condition are two assertions, each ignored on its own" {
    try headless.setUp();
    assert.resetReport();
    defer assert.resetReport();
    var lines: Lines = .{};
    const handler = assert.setHandler(&lines);
    defer handler.remove();

    const first = @src();
    const second = @src();
    for (0..2) |_| {
        try expectEqual(assert.State.ignore, assert.report("same", first));
        try expectEqual(assert.State.ignore, assert.report("same", second));
    }
    try expectEqual(@as(usize, 2), lines.count);
    try expectEqual(@as(c_int, @intCast(first.line)), lines.seen[0]);
    try expectEqual(@as(c_int, @intCast(second.line)), lines.seen[1]);

    var report = assert.getReport();
    for (0..2) |_| try expectEqual(@as(c_uint, 2), report.next().?.trigger_count);
    try expectEqual(@as(?*const assert.Data, null), report.next());
}

test "the report lists each failed assertion once, latest first, until reset" {
    try headless.setUp();
    assert.resetReport();
    defer assert.resetReport();
    var decider: Decider = .{ .decision = .ignore };
    const handler = assert.setHandler(&decider);
    defer handler.remove();

    var empty = assert.getReport();
    try expectEqual(@as(?*const assert.Data, null), empty.next());

    _ = failOnce();
    _ = failElsewhere();
    _ = failOnce();
    var report = assert.getReport();
    try expectEqualStrings("false", std.mem.span(report.next().?.condition.?));
    const first = report.next().?;
    try expectEqualStrings("1 + 1 == 3", std.mem.span(first.condition.?));
    try expectEqual(@as(c_uint, 2), first.trigger_count);
    try expectEqual(@as(?*const assert.Data, null), report.next());

    assert.resetReport();
    var reset = assert.getReport();
    try expectEqual(@as(?*const assert.Data, null), reset.next());
}

test "handlers nest, and removing one puts back the one before" {
    try headless.setUp();
    assert.resetReport();
    defer assert.resetReport();
    var outer: Decider = .{ .decision = .ignore };
    var inner: Decider = .{ .decision = .retry };
    const first = assert.setHandler(&outer);
    const second = assert.setHandler(&inner);
    try expectEqual(assert.State.retry, failOnce());
    second.remove();
    try expectEqual(assert.State.ignore, failOnce());
    first.remove();
    try expectEqual(@as(usize, 1), inner.calls);
    try expectEqual(@as(usize, 1), outer.calls);
}

const Quiet = struct {
    count: usize = 0,
    pub fn output(self: *Quiet, _: log.Category, _: ?log.Priority, _: ?[:0]const u8) void {
        self.count += 1;
    }
};

/// Hands every assertion to SDL's default handler.
const Deferring = struct {
    pub fn handle(_: *const Deferring, data: ?*const assert.Data) assert.State {
        return assert.defaultHandler(data.?);
    }
};

test "the default handler logs the failure and follows the SDL_ASSERT hint" {
    try headless.setUp();
    assert.resetReport();
    defer assert.resetReport();
    var quiet: Quiet = .{};
    const output = log.setOutputFunction(&quiet);
    defer output.remove();
    defer _ = c.hints.SDL_ResetHint(c.hints.SDL_HINT_ASSERT);

    const deferring: Deferring = .{};
    const handler = assert.setHandler(&deferring);
    defer handler.remove();

    const cases = [_]struct { [:0]const u8, assert.State }{
        .{ "ignore", .ignore },
        .{ "retry", .retry },
        .{ "break", .@"break" },
    };
    for (cases) |case| {
        if (!c.hints.SDL_SetHint(c.hints.SDL_HINT_ASSERT, case[0])) return error.SdlFailed;
        try expectEqual(case[1], failOnce());
    }
    // always_ignore comes back from the handler as is, and `report` reads it
    // as ignore.
    if (!c.hints.SDL_SetHint(c.hints.SDL_HINT_ASSERT, "always_ignore")) return error.SdlFailed;
    var data: assert.Data = .{ .always_ignore = false, .trigger_count = 1, .condition = "direct", .filename = "here.zig", .linenum = 1, .function = "direct", .next = null };
    try expectEqual(assert.State.always_ignore, assert.defaultHandler(&data));
    try expectEqual(assert.State.ignore, failOnce());
    try expect(quiet.count >= cases.len + 2);
}
