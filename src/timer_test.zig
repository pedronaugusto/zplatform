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
    return timer.getTicksNs().raw() - start.raw();
}

test "SDL's clock never goes back, and its two units agree" {
    try headless.setUp();
    const first = timer.getTicksNs();
    const ms = timer.getTicks();
    const second = timer.getTicksNs();
    try expect(second.raw() >= first.raw());
    try expect(ms.raw() <= second.raw() / ns_per_ms);
    try expect(ms.raw() + 1 >= first.raw() / ns_per_ms);
}

test "the performance counter moves forward at its frequency" {
    try headless.setUp();
    const frequency = timer.getPerformanceFrequency();
    try expect(frequency > 0);
    try expectEqual(frequency, timer.getPerformanceFrequency());
    const before = timer.getPerformanceCounter();
    timer.delay(.fromRaw(2));
    const after = timer.getPerformanceCounter();
    try expect(after > before);
    // Two milliseconds or more passed.
    try expect((after - before) * 1000 >= frequency * 2);
}

test "each wait lasts at least what it was given" {
    try headless.setUp();
    var start = timer.getTicksNs();
    timer.delay(.fromRaw(3));
    try expect(since(start) >= 3 * ns_per_ms);
    start = timer.getTicksNs();
    timer.delayNs(.fromRaw(2 * ns_per_ms));
    try expect(since(start) >= 2 * ns_per_ms);
    start = timer.getTicksNs();
    timer.delayPrecise(.fromRaw(1_500_000));
    try expect(since(start) >= 1_500_000);
}

const Clock = struct {
    sink: u64 = 0,

    pub fn run(self: *Clock) void {
        self.sink +%= timer.getTicksNs().raw();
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

    pub fn fire(self: *Repeater, id: timer.TimerId, interval: timer.Milliseconds) timer.Milliseconds {
        self.id.store(@backingInt(id), .monotonic);
        self.thread.store(std.Thread.getCurrentId(), .monotonic);
        const count = self.fired.load(.monotonic) + 1;
        const last = count == self.limit;
        // Last, since the test may return as soon as it sees the count.
        self.fired.store(count, .release);
        return if (last) .fromRaw(0) else interval;
    }
};

const RepeaterNs = struct {
    fired: std.atomic.Value(u32) = .init(0),
    limit: u32,

    pub fn fire(self: *RepeaterNs, _: timer.TimerId, interval: timer.Nanoseconds) timer.Nanoseconds {
        const count = self.fired.load(.monotonic) + 1;
        const last = count == self.limit;
        self.fired.store(count, .release);
        return if (last) .fromRaw(0) else interval;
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
    const added = try timer.add(.fromRaw(1), &mark);
    defer _ = added.remove();
    waitFor(&mark.fired, 1) catch return error.TimerThreadStuck;
}

test "a timer fires on SDL's timer thread with its ID until it returns 0, and remove then reports it ended" {
    try headless.setUp();
    const baseline = callback.live();
    var repeater: Repeater = .{ .limit = 3 };
    const added = try timer.add(.fromRaw(1), &repeater);
    try waitFor(&repeater.fired, 3);
    // It ended itself: once SDL has seen the 0, it fires no more.
    try passTimerThread();
    try expectEqual(@as(u32, 3), repeater.fired.load(.acquire));
    try expectEqual(@backingInt(added.id), repeater.id.load(.monotonic));
    try expect(repeater.thread.load(.monotonic) != std.Thread.getCurrentId());
    try expect(!added.remove());
    try expectEqual(baseline, callback.live());
}

test "a nanosecond timer fires until it returns 0" {
    try headless.setUp();
    var repeater: RepeaterNs = .{ .limit = 2 };
    const added = try timer.addNs(.fromRaw(500_000), &repeater);
    try waitFor(&repeater.fired, 2);
    try passTimerThread();
    try expectEqual(@as(u32, 2), repeater.fired.load(.acquire));
    try expect(!added.remove());
}

test "removing a scheduled timer cancels it and reports that it was scheduled" {
    try headless.setUp();
    const baseline = callback.live();
    var slow: Repeater = .{ .limit = 1 };
    const added = try timer.add(.fromRaw(60_000), &slow);
    var slow_ns: RepeaterNs = .{ .limit = 1 };
    const added_ns = try timer.addNs(.fromRaw(60_000 * ns_per_ms), &slow_ns);
    try expect(added.id != added_ns.id);
    try expect(added.remove());
    try expect(added_ns.remove());
    try expectEqual(baseline, callback.live());
    try expectEqual(@as(u32, 0), slow.fired.load(.acquire));
}
