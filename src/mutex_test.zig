const std = @import("std");
const mutex = @import("mutex.zig");
const thread = @import("thread.zig");
const allocation = @import("testing/allocation.zig");
const bounded = @import("testing/bounded.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

/// The most waits a test makes for one that ends by its timeout: any wait
/// may end early with nothing signalled.
const wait_limit = 10_000;

/// Runs `context.run()` on a thread of its own and returns its result.
fn elsewhere(context: anytype) !c_int {
    const worker = try thread.create(.{}, context);
    return worker.wait();
}

/// Tries a mutex, and returns 1 when it was open.
const TryMutex = struct {
    lock: *mutex.Mutex,

    pub fn run(self: *TryMutex) c_int {
        const held = self.lock.tryLock() orelse return 0;
        held.unlock();
        return 1;
    }
};

test "a mutex is recursive on its thread and closed to others until each lock is released" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            const lock = try mutex.create();
            defer lock.destroy();
            var other: TryMutex = .{ .lock = lock };

            const first = lock.lock();
            const second = lock.lock();
            const third = lock.tryLock();
            const held_thrice = elsewhere(&other);
            if (third) |held| held.unlock();
            second.unlock();
            const held_once = elsewhere(&other);
            first.unlock();

            try expect(third != null);
            try expectEqual(@as(c_int, 0), try held_thrice);
            try expectEqual(@as(c_int, 0), try held_once);
            try expectEqual(@as(c_int, 1), try elsewhere(&other));
        }
    }.body);
}

/// Adds to a plain counter under a mutex.
const Adder = struct {
    lock: *mutex.Mutex,
    total: *u32,

    const rounds = 10_000;

    pub fn run(self: *Adder) c_int {
        for (0..rounds) |_| {
            const held = self.lock.lock();
            defer held.unlock();
            self.total.* += 1;
        }
        return 0;
    }
};

test "a mutex keeps threads out of each other's way" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            const lock = try mutex.create();
            defer lock.destroy();
            var total: u32 = 0;
            var adder: Adder = .{ .lock = lock, .total = &total };
            const worker = try thread.create(.{}, &adder);
            _ = adder.run();
            _ = worker.wait();
            try expectEqual(@as(u32, 2 * Adder.rounds), total);
        }
    }.body);
}

/// Tries a reader-writer lock both ways: 1 for reading, 2 for writing.
const TryRwLock = struct {
    lock: *mutex.RwLock,

    pub fn run(self: *TryRwLock) c_int {
        var open: c_int = 0;
        if (self.lock.tryLockForReading()) |held| {
            open |= 1;
            held.unlock();
        }
        if (self.lock.tryLockForWriting()) |held| {
            open |= 2;
            held.unlock();
        }
        return open;
    }
};

test "a reader-writer lock is open to readers while read, and to nobody while written" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            const lock = try mutex.createRwLock();
            defer lock.destroy();
            var other: TryRwLock = .{ .lock = lock };

            const reading = lock.lockForReading();
            const while_read = elsewhere(&other);
            reading.unlock();
            const writing = lock.lockForWriting();
            const while_written = elsewhere(&other);
            writing.unlock();

            try expectEqual(@as(c_int, 1), try while_read);
            try expectEqual(@as(c_int, 0), try while_written);
            try expectEqual(@as(c_int, 3), try elsewhere(&other));
        }
    }.body);
}

/// Takes a reader-writer lock another thread holds, and says when it has it.
const Follower = struct {
    lock: *mutex.RwLock,
    writes: bool,
    asking: *mutex.Semaphore,
    inside: *mutex.Semaphore,

    pub fn run(self: *Follower) c_int {
        self.asking.signal();
        const held = if (self.writes) self.lock.lockForWriting() else self.lock.lockForReading();
        self.inside.signal();
        held.unlock();
        return 0;
    }
};

test "a writer waits for a reader and for a writer, and a reader waits for a writer" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            const lock = try mutex.createRwLock();
            defer lock.destroy();
            const asking = try mutex.createSemaphore(0);
            defer asking.destroy();
            const inside = try mutex.createSemaphore(0);
            defer inside.destroy();
            const Pair = struct { holder_writes: bool, follower_writes: bool };
            for ([_]Pair{
                .{ .holder_writes = false, .follower_writes = true },
                .{ .holder_writes = true, .follower_writes = false },
                .{ .holder_writes = true, .follower_writes = true },
            }) |pair| {
                var follower: Follower = .{ .lock = lock, .writes = pair.follower_writes, .asking = asking, .inside = inside };
                const held = if (pair.holder_writes) lock.lockForWriting() else lock.lockForReading();
                const worker = thread.create(.{}, &follower) catch |failure| {
                    held.unlock();
                    return failure;
                };
                asking.wait();
                // The follower cannot get in while the lock is held here,
                // however long this waits. The time is only for one that
                // does not wait to show itself.
                const early = inside.waitTimeout(.fromRaw(50));
                held.unlock();
                _ = worker.wait();
                try expect(!try early);
                // It got in once the lock was open.
                try expect(inside.tryWait());
            }
        }
    }.body);
}

test "a semaphore counts signals down to 0, and a timed wait on 0 ends false" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            const semaphore = try mutex.createSemaphore(2);
            defer semaphore.destroy();
            try expectEqual(@as(u32, 2), semaphore.getValue());
            semaphore.wait();
            try expect(semaphore.tryWait());
            try expect(!semaphore.tryWait());
            try expectEqual(@as(u32, 0), semaphore.getValue());
            try expect(!try semaphore.waitTimeout(.fromRaw(0)));
            try expect(!try semaphore.waitTimeout(.fromRaw(1)));
            semaphore.signal();
            semaphore.signal();
            try expectEqual(@as(u32, 2), semaphore.getValue());
            // Nothing competes for it, so it is taken at once, however long the
            // timeout is.
            try expect(try semaphore.waitTimeout(.fromRaw(std.math.maxInt(i32))));
            try expectEqual(@as(u32, 1), semaphore.getValue());
        }
    }.body);
}

test "a timeout past SDL's int milliseconds is refused and takes nothing" {
    try headless.setUp();
    const past = std.math.maxInt(i32) + 1;
    const semaphore = try mutex.createSemaphore(1);
    defer semaphore.destroy();
    try expectError(error.TooLong, semaphore.waitTimeout(.fromRaw(past)));
    try expectEqual(@as(u32, 1), semaphore.getValue());

    const lock = try mutex.create();
    defer lock.destroy();
    const condition = try mutex.createCondition();
    defer condition.destroy();
    const held = lock.lock();
    defer held.unlock();
    try expectError(error.TooLong, condition.waitTimeout(held, .fromRaw(past)));
}

/// Sends numbers through a one-place box, one semaphore for full and one
/// for empty.
const Box = struct {
    full: *mutex.Semaphore,
    empty: *mutex.Semaphore,
    value: c_int = 0,

    const count = 1_000;

    pub fn run(self: *Box) c_int {
        for (0..count) |i| {
            self.empty.wait();
            self.value = @intCast(i);
            self.full.signal();
        }
        return 0;
    }
};

test "a signal wakes a thread waiting on another" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            const full = try mutex.createSemaphore(0);
            defer full.destroy();
            const empty = try mutex.createSemaphore(1);
            defer empty.destroy();
            var box: Box = .{ .full = full, .empty = empty };
            const worker = try thread.create(.{}, &box);
            var wrong: u32 = 0;
            for (0..Box.count) |i| {
                full.wait();
                if (box.value != @as(c_int, @intCast(i))) wrong += 1;
                empty.signal();
            }
            _ = worker.wait();
            try expectEqual(@as(u32, 0), wrong);
        }
    }.body);
}

/// A gate threads wait at, counted in, until it is opened.
const Gate = struct {
    lock: *mutex.Mutex,
    changed: *mutex.Condition,
    waiting: u32 = 0,
    open: bool = false,

    pub fn run(self: *Gate) c_int {
        const held = self.lock.lock();
        defer held.unlock();
        self.waiting += 1;
        self.changed.broadcast();
        while (!self.open) self.changed.wait(held);
        self.waiting -= 1;
        return 7;
    }
};

test "a condition's wait opens the mutex, and a broadcast wakes every waiter" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            const lock = try mutex.create();
            defer lock.destroy();
            const changed = try mutex.createCondition();
            defer changed.destroy();
            var gate: Gate = .{ .lock = lock, .changed = changed };
            const first = try thread.create(.{}, &gate);
            const second = thread.create(.{}, &gate) catch |failure| {
                const held = lock.lock();
                gate.open = true;
                held.unlock();
                changed.broadcast();
                _ = first.wait();
                return failure;
            };
            {
                // Both get in only if the first one's wait released the mutex, and
                // this thread's does too.
                const held = lock.lock();
                defer held.unlock();
                while (gate.waiting < 2) changed.wait(held);
                gate.open = true;
            }
            changed.broadcast();
            try expectEqual(@as(c_int, 7), first.wait());
            try expectEqual(@as(c_int, 7), second.wait());
            try expectEqual(@as(u32, 0), gate.waiting);
        }
    }.body);
}

/// Sets a flag under the mutex and signals it.
const Setter = struct {
    lock: *mutex.Mutex,
    changed: *mutex.Condition,
    set: bool = false,

    pub fn run(self: *Setter) c_int {
        const held = self.lock.lock();
        self.set = true;
        held.unlock();
        self.changed.signal();
        return 0;
    }
};

test "a signal wakes a waiter that looks at the state" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            const lock = try mutex.create();
            defer lock.destroy();
            const changed = try mutex.createCondition();
            defer changed.destroy();
            var setter: Setter = .{ .lock = lock, .changed = changed };
            // Held before the thread starts, so it can set nothing until the wait
            // opens the mutex.
            const held = lock.lock();
            const worker = thread.create(.{}, &setter) catch |failure| {
                held.unlock();
                return failure;
            };
            const early = setter.set;
            while (!setter.set) changed.wait(held);
            held.unlock();
            _ = worker.wait();
            try expect(!early);
        }
    }.body);
}

test "a timed wait nobody signals ends false, with the mutex held again" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            const lock = try mutex.create();
            defer lock.destroy();
            const condition = try mutex.createCondition();
            defer condition.destroy();
            const held = lock.lock();
            var waits: u32 = 0;
            while (waits < wait_limit) : (waits += 1) {
                if (!try condition.waitTimeout(held, .fromRaw(1))) break;
            }
            var other: TryMutex = .{ .lock = lock };
            const while_held = elsewhere(&other);
            held.unlock();
            try expect(waits < wait_limit);
            try expectEqual(@as(c_int, 0), try while_held);
            try expectEqual(@as(c_int, 1), try elsewhere(&other));
        }
    }.body);
}

test "an init state asks for initialisation until it succeeds, and for clean-up once" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            var state: mutex.InitState = .{};
            try expect(state.shouldQuit() == null);
            // A failed initialisation leaves it to the next caller.
            (state.shouldInit() orelse return error.NoChange).setInitialized(false);
            (state.shouldInit() orelse return error.NoChange).setInitialized(true);
            try expect(state.shouldInit() == null);
            // So does a clean-up that could not be done.
            (state.shouldQuit() orelse return error.NoChange).setInitialized(true);
            (state.shouldQuit() orelse return error.NoChange).setInitialized(false);
            try expect(state.shouldQuit() == null);
            (state.shouldInit() orelse return error.NoChange).setInitialized(true);
        }
    }.body);
}

/// Initialises a value several threads need, and reads it.
const Lazy = struct {
    state: mutex.InitState = .{},
    entered: *mutex.Semaphore,
    /// Plain memory: the state alone orders the threads' use of it.
    value: c_int = 0,
    loads: u32 = 0,

    pub fn run(self: *Lazy) c_int {
        self.entered.signal();
        if (self.state.shouldInit()) |change| {
            self.loads += 1;
            self.value = 11;
            change.setInitialized(true);
        }
        return self.value;
    }
};

test "of several threads one initialises, and the rest wait for it" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            const entered = try mutex.createSemaphore(0);
            defer entered.destroy();
            var lazy: Lazy = .{ .entered = entered };
            // Taken here first, so that every thread meets a change under way.
            const change = lazy.state.shouldInit() orelse return error.NoChange;
            var workers: [4]*thread.Thread = undefined;
            var started: usize = 0;
            var failure: ?anyerror = null;
            for (&workers) |*worker| {
                worker.* = thread.create(.{}, &lazy) catch |e| {
                    failure = e;
                    break;
                };
                started += 1;
            }
            for (0..started) |_| entered.wait();
            // This one fails, so one of the threads takes the next.
            change.setInitialized(false);
            var right: usize = 0;
            for (workers[0..started]) |worker| {
                if (worker.wait() == 11) right += 1;
            }
            if (failure) |e| return e;
            try expectEqual(workers.len, right);
            try expectEqual(@as(u32, 1), lazy.loads);
        }
    }.body);
}

const Uncontended = struct {
    lock: *mutex.Mutex,
    rwlock: *mutex.RwLock,
    semaphore: *mutex.Semaphore,
    condition: *mutex.Condition,

    pub fn run(self: *Uncontended) !void {
        const held = self.lock.lock();
        _ = try self.condition.waitTimeout(held, .fromRaw(0));
        held.unlock();
        self.condition.signal();
        self.condition.broadcast();
        self.rwlock.lockForReading().unlock();
        self.rwlock.lockForWriting().unlock();
        self.semaphore.signal();
        self.semaphore.wait();
    }
};

test "using a lock, a semaphore or a condition allocates nothing" {
    try headless.setUp();
    const lock = try mutex.create();
    defer lock.destroy();
    const rwlock = try mutex.createRwLock();
    defer rwlock.destroy();
    const semaphore = try mutex.createSemaphore(0);
    defer semaphore.destroy();
    const condition = try mutex.createCondition();
    defer condition.destroy();
    var uncontended: Uncontended = .{ .lock = lock, .rwlock = rwlock, .semaphore = semaphore, .condition = condition };
    try allocation.expectNone(&uncontended);
}
