const std = @import("std");
const builtin = @import("builtin");
const atomic = @import("atomic.zig");
const c = @import("c.zig");
const thread = @import("thread.zig");
const allocation = @import("testing/allocation.zig");
const bounded = @import("testing/bounded.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "a spinlock is held from lock or tryLock until unlock" {
    try headless.setUp();
    var spin: atomic.SpinLock = .{};
    spin.lock();
    try expect(!spin.tryLock());
    spin.unlock();
    try expect(spin.tryLock());
    try expect(!spin.tryLock());
    spin.unlock();
    try expectEqual(@as(c.atomic.SDL_SpinLock, 0), spin.raw);
}

/// Adds to a plain counter under a spinlock.
const Adder = struct {
    spin: *atomic.SpinLock,
    total: *u32,

    const rounds = 10_000;

    pub fn run(self: *Adder) c_int {
        for (0..rounds) |_| {
            self.spin.lock();
            defer self.spin.unlock();
            self.total.* += 1;
        }
        return 0;
    }
};

test "a spinlock keeps threads out of each other's way" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            var spin: atomic.SpinLock = .{};
            var total: u32 = 0;
            var adder: Adder = .{ .spin = &spin, .total = &total };
            const first = try thread.create(.{}, &adder);
            _ = adder.run();
            _ = first.wait();
            try expectEqual(@as(u32, 2 * Adder.rounds), total);
        }
    }.body);
}

/// Publishes a plain value to another thread through a monotonic flag, with
/// the barriers alone giving the order, and gets an answer the same way.
const Mailbox = struct {
    value: u32 = 0,
    turn: std.atomic.Value(u32) = .init(0),

    const rounds = 2_000;

    // ThreadSanitizer does not model a barrier that stands alone, and would
    // report the value as raced for. Under it the flag carries the order too,
    // so there this test shows only that the barriers are called; every other
    // build tests them.
    const checked = builtin.sanitize_thread;
    const store_order: std.lang.AtomicOrder = if (checked) .release else .monotonic;
    const load_order: std.lang.AtomicOrder = if (checked) .acquire else .monotonic;

    fn send(self: *Mailbox, value: u32, turn: u32) void {
        self.value = value;
        atomic.memoryBarrierRelease();
        self.turn.store(turn, store_order);
    }

    fn receive(self: *Mailbox, turn: u32) u32 {
        while (self.turn.load(load_order) != turn) std.atomic.spinLoopHint();
        atomic.memoryBarrierAcquire();
        return self.value;
    }

    /// Answers each value with its double.
    pub fn run(self: *Mailbox) c_int {
        for (0..rounds) |round| {
            const turn: u32 = @intCast(2 * round + 1);
            self.send(2 * self.receive(turn), turn + 1);
        }
        return 0;
    }
};

test "what is written before a release barrier is read after an acquire barrier" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            var mailbox: Mailbox = .{};
            const answering = try thread.create(.{}, &mailbox);
            var wrong: u32 = 0;
            for (0..Mailbox.rounds) |round| {
                const turn: u32 = @intCast(2 * round + 1);
                mailbox.send(turn, turn);
                if (mailbox.receive(turn + 1) != 2 * turn) wrong += 1;
            }
            _ = answering.wait();
            try expectEqual(@as(u32, 0), wrong);
        }
    }.body);
}

test "std.atomic.Value returns what SDL's atomic integers return, wrapping included" {
    try headless.setUp();
    const start = std.math.maxInt(c_int) - 1;
    var sdl: c.atomic.SDL_AtomicInt = .{ .value = start };
    var zig: std.atomic.Value(c_int) = .init(start);
    for ([_]c_int{ 1, 1, -3, 0 }) |n| {
        try expectEqual(c.atomic.SDL_AddAtomicInt(&sdl, n), zig.fetchAdd(n, .seq_cst));
        try expectEqual(c.atomic.SDL_GetAtomicInt(&sdl), zig.load(.seq_cst));
    }
    try expectEqual(c.atomic.SDL_SetAtomicInt(&sdl, 7), zig.swap(7, .seq_cst));
    for ([_]c_int{ 6, 7 }) |expected| {
        try expectEqual(
            c.atomic.SDL_CompareAndSwapAtomicInt(&sdl, expected, 9),
            zig.cmpxchgStrong(expected, 9, .seq_cst, .seq_cst) == null,
        );
        try expectEqual(sdl.value, zig.raw);
    }
    try expectEqual(@as(c_int, 9), zig.raw);
}

test "std.atomic.Value returns what SDL's unsigned atomics return, a negative addend included" {
    try headless.setUp();
    var sdl: c.atomic.SDL_AtomicU32 = .{ .value = 1 };
    var zig: std.atomic.Value(u32) = .init(1);
    for ([_]c_int{ -2, 5, std.math.minInt(c_int) }) |n| {
        const addend: u32 = @bitCast(n);
        try expectEqual(c.atomic.SDL_AddAtomicU32(&sdl, n), zig.fetchAdd(addend, .seq_cst));
        try expectEqual(c.atomic.SDL_GetAtomicU32(&sdl), zig.load(.seq_cst));
    }
    try expectEqual(c.atomic.SDL_SetAtomicU32(&sdl, 7), zig.swap(7, .seq_cst));
    for ([_]u32{ 6, 7 }) |expected| {
        try expectEqual(
            c.atomic.SDL_CompareAndSwapAtomicU32(&sdl, expected, 9),
            zig.cmpxchgStrong(expected, 9, .seq_cst, .seq_cst) == null,
        );
        try expectEqual(sdl.value, zig.raw);
    }
    try expectEqual(@as(u32, 9), zig.raw);
}

test "std.atomic.Value returns what SDL's atomic pointers return" {
    try headless.setUp();
    var a: u8 = 0;
    var b: u8 = 0;
    var sdl: ?*anyopaque = null;
    var zig: std.atomic.Value(?*anyopaque) = .init(null);
    try expectEqual(c.atomic.SDL_SetAtomicPointer(&sdl, &a), zig.swap(&a, .seq_cst));
    try expectEqual(c.atomic.SDL_GetAtomicPointer(&sdl), zig.load(.seq_cst));
    for ([_]?*anyopaque{ &b, &a }) |expected| {
        try expectEqual(
            c.atomic.SDL_CompareAndSwapAtomicPointer(&sdl, expected, &b),
            zig.cmpxchgStrong(expected, &b, .seq_cst, .seq_cst) == null,
        );
        try expectEqual(sdl, zig.raw);
    }
    try expectEqual(@as(?*anyopaque, &b), zig.raw);
}

const Uncontended = struct {
    spin: atomic.SpinLock = .{},

    pub fn run(self: *Uncontended) void {
        self.spin.lock();
        self.spin.unlock();
        atomic.memoryBarrierRelease();
        atomic.memoryBarrierAcquire();
    }
};

test "the spinlock and the barriers allocate nothing" {
    try headless.setUp();
    var uncontended: Uncontended = .{};
    try allocation.expectNone(&uncontended);
}
