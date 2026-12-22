const std = @import("std");
const c = @import("c.zig");
const callback = @import("callback.zig");
const timer = @import("timer.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

/// Nanoseconds in a millisecond.
const ns_per_ms = 1_000_000;

/// The nanoseconds between two readings of SDL's clock.
fn since(start: timer.Ticks) u64 {
    return timer.getTicks().raw() - start.raw();
}

test "SDL's clock never goes back, and is SDL's own" {
    try headless.setUp();
    const first = timer.getTicks();
    const ms = c.timer.SDL_GetTicks();
    const second = timer.getTicks();
    try expect(second.raw() >= first.raw());
    try expect(ms <= second.raw() / ns_per_ms);
    try expect(ms + 1 >= first.raw() / ns_per_ms);
}

test "the performance counter moves forward at its frequency" {
    try headless.setUp();
    const frequency = timer.getPerformanceFrequency();
    try expect(frequency > 0);
    try expectEqual(frequency, timer.getPerformanceFrequency());
    const before = timer.getPerformanceCounter();
    timer.delay(.fromMilliseconds(2));
    const after = timer.getPerformanceCounter();
    try expect(after > before);
    // Two milliseconds or more passed.
    try expect((after - before) * 1000 >= frequency * 2);
}

test "each wait lasts at least what it was given, and one of zero or less not at all" {
    try headless.setUp();
    var start = timer.getTicks();
    timer.delay(.fromMilliseconds(3));
    try expect(since(start) >= 3 * ns_per_ms);
    start = timer.getTicks();
    timer.delayPrecise(.fromMicroseconds(1500));
    try expect(since(start) >= 1_500_000);
    // Taken for SDL's unsigned integer, either would last for centuries.
    timer.delay(.fromMilliseconds(-1));
    timer.delayPrecise(.fromMilliseconds(-1));
}

const Clock = struct {
    sink: u64 = 0,

    pub fn run(self: *Clock) void {
        self.sink +%= timer.getTicks().raw();
        self.sink +%= timer.getPerformanceCounter();
        self.sink +%= timer.getPerformanceFrequency();
    }
};

test "reading the clock and the performance counter allocates nothing" {
    try headless.setUp();
    var clock: Clock = .{};
    try allocation.expectNone(&clock);
}

/// Fires `limit` times at the interval it was given, then ends itself.
const Repeater = struct {
    fired: std.atomic.Value(u32) = .init(0),
    limit: u32,
    id: std.atomic.Value(u32) = .init(0),
    thread: std.atomic.Value(std.Thread.Id) = .init(0),
    interval: std.atomic.Value(u64) = .init(0),
    /// What it asks for as the span to its next call; null for the one given.
    next: ?std.Io.Duration = null,

    pub fn fire(self: *Repeater, id: timer.Id, interval: std.Io.Duration) ?std.Io.Duration {
        self.id.store(@backingInt(id), .monotonic);
        self.thread.store(std.Thread.getCurrentId(), .monotonic);
        self.interval.store(@intCast(interval.nanoseconds), .monotonic); // safe: SDL's u64, back in one
        const count = self.fired.load(.monotonic) + 1;
        const last = count == self.limit;
        // Last, since the test may return as soon as it sees the count.
        self.fired.store(count, .release);
        if (last) return null;
        return self.next orelse interval;
    }
};

fn waitFor(fired: *const std.atomic.Value(u32), count: u32) !void {
    var waited: u32 = 0;
    while (fired.load(.acquire) < count) : (waited += 1) {
        if (waited == 5_000) return error.TimerNeverFired;
        c.timer.SDL_Delay(1);
    }
}

/// Returns once SDL's timer thread is done with every timer that fired before
/// this call: it runs one callback after another in the order they are due, and
/// this one is due after them.
fn passTimerThread() !void {
    var mark: Repeater = .{ .limit = 1 };
    const added = try timer.add(.fromMilliseconds(1), &mark);
    defer _ = added.remove();
    waitFor(&mark.fired, 1) catch return error.TimerThreadStuck;
}

test "a timer fires on SDL's timer thread with its ID until it returns null, and remove then reports it ended" {
    try headless.setUp();
    const baseline = callback.live();
    var repeater: Repeater = .{ .limit = 3 };
    const added = try timer.add(.fromMilliseconds(1), &repeater);
    try waitFor(&repeater.fired, 3);
    // It ended itself: once SDL has seen that, it fires no more.
    try passTimerThread();
    try expectEqual(@as(u32, 3), repeater.fired.load(.acquire));
    try expectEqual(@backingInt(added.id), repeater.id.load(.monotonic));
    try expect(repeater.thread.load(.monotonic) != std.Thread.getCurrentId());
    try expect(!added.remove());
    try expectEqual(baseline, callback.live());
}

test "a timer's callback hears its interval, to the nanosecond, and may change it" {
    try headless.setUp();
    var repeater: Repeater = .{ .limit = 2, .next = .fromNanoseconds(700_001) };
    const added = try timer.add(.fromNanoseconds(500_003), &repeater);
    defer _ = added.remove();
    try waitFor(&repeater.fired, 2);
    try passTimerThread();
    try expectEqual(@as(u64, 700_001), repeater.interval.load(.monotonic));
}

test "an interval of zero or less fires at once and does not end the timer" {
    try headless.setUp();
    for ([_]std.Io.Duration{ .zero, .fromMilliseconds(-5) }) |none| {
        var repeater: Repeater = .{ .limit = 3, .next = none };
        const added = try timer.add(none, &repeater);
        try waitFor(&repeater.fired, 3);
        try passTimerThread();
        try expectEqual(@as(u64, 1), repeater.interval.load(.monotonic));
        try expect(!added.remove());
    }
}

test "removing a scheduled timer cancels it and reports that it was scheduled" {
    try headless.setUp();
    const baseline = callback.live();
    var slow: Repeater = .{ .limit = 1 };
    const added = try timer.add(.fromSeconds(60), &slow);
    // The longest span must not wrap SDL's clock round to now.
    var slowest: Repeater = .{ .limit = 1 };
    const added_last = try timer.add(.max, &slowest);
    try expect(added.id != added_last.id);
    try passTimerThread();
    try expect(added.remove());
    try expect(added_last.remove());
    try expectEqual(baseline, callback.live());
    try expectEqual(@as(u32, 0), slow.fired.load(.acquire));
    try expectEqual(@as(u32, 0), slowest.fired.load(.acquire));
}
