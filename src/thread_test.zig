const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const err = @import("error.zig");
const mutex = @import("mutex.zig");
const thread = @import("thread.zig");
const allocation = @import("testing/allocation.zig");
const bounded = @import("testing/bounded.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

/// Returns `result` at once, and counts that it ran.
const Returner = struct {
    result: c_int = 0,
    ran: u32 = 0,

    pub fn run(self: *Returner) c_int {
        self.ran += 1;
        return self.result;
    }
};

/// Says it is running, then stays until it is let go.
const Stayer = struct {
    running: *mutex.Semaphore,
    leave: *mutex.Semaphore,
    id: ?thread.ThreadId = null,

    pub fn run(self: *Stayer) c_int {
        self.id = thread.getCurrentId();
        self.running.signal();
        self.leave.wait();
        return 42;
    }
};

test "a thread has its name, ID and state while it runs, and wait returns its result and ends the handle" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            const running = try mutex.createSemaphore(0);
            defer running.destroy();
            const leave = try mutex.createSemaphore(0);
            defer leave.destroy();
            var stayer: Stayer = .{ .running = running, .leave = leave };
            // Longer than Linux shows: SDL keeps it whole.
            const name = "a name past fifteen bytes";
            const worker = try thread.create(.{ .name = name }, &stayer);
            running.wait();
            // Everything is read before the thread is let go, so that a failed
            // check cannot leave it running on this frame.
            const state = worker.getState();
            const id = worker.getId();
            const kept = worker.getName();
            leave.signal();
            const result = worker.wait();

            try expectEqual(thread.State.alive, state);
            try expectEqual(stayer.id, id);
            try expect(id.? != thread.getCurrentId());
            try expectEqualStrings(name, kept.?);
            try expectEqual(@as(c_int, 42), result);
            // SDL looks the ended handle up and finds nothing.
            try expectEqual(thread.State.unknown, worker.getState());
            try expectEqual(@as(?thread.ThreadId, null), worker.getId());
            try expectEqual(@as(?[:0]const u8, null), worker.getName());
        }
    }.body);
}

test "wait returns every result as it is, and a thread needs no name" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            for ([_]c_int{ 0, -1, std.math.maxInt(c_int), std.math.minInt(c_int) }) |result| {
                var returner: Returner = .{ .result = result };
                const worker = try thread.create(.{ .stack_size = 1 << 20 }, &returner);
                const name = worker.getName();
                try expectEqual(result, worker.wait());
                try expectEqual(@as(?[:0]const u8, null), name);
                try expectEqual(@as(u32, 1), returner.ran);
            }
        }
    }.body);
}

test "a thread whose function returned is complete until it is waited for" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            var returner: Returner = .{ .result = 5 };
            const worker = try thread.create(.{}, &returner);
            var polls: u32 = 0;
            while (worker.getState() == .alive and polls < 5_000) : (polls += 1) c.timer.SDL_Delay(1);
            const state = worker.getState();
            try expectEqual(@as(c_int, 5), worker.wait());
            try expectEqual(thread.State.complete, state);
        }
    }.body);
}

/// Stays until it is told to leave, and says when it does.
const Loner = struct {
    leave: std.atomic.Value(bool) = .init(false),
    left: std.atomic.Value(bool) = .init(false),

    pub fn run(self: *Loner) c_int {
        while (!self.leave.load(.acquire)) c.timer.SDL_Delay(1);
        self.left.store(true, .release);
        return 0;
    }
};

/// Static: nothing can wait for a detached thread to be done with it.
var loner: Loner = .{};

test "detach ends the handle at once and the thread goes on" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            const worker = try thread.create(.{}, &loner);
            worker.detach();
            const state = worker.getState();
            const id = worker.getId();
            const left_early = loner.left.load(.acquire);
            loner.leave.store(true, .release);
            var polls: u32 = 0;
            while (!loner.left.load(.acquire)) : (polls += 1) {
                if (polls == 5_000) return error.NeverLeft;
                c.timer.SDL_Delay(1);
            }
            try expectEqual(thread.State.unknown, state);
            try expectEqual(@as(?thread.ThreadId, null), id);
            try expect(!left_early);
        }
    }.body);
}

test "a thread that cannot start never runs its context" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            var returner: Returner = .{};
            try expectError(error.TooLong, thread.create(.{ .stack_size = std.math.maxInt(usize) }, &returner));
            // More than the address space holds. Windows takes an unsigned int.
            const failure: err.Error = if (builtin.target.os.tag == .windows) error.TooLong else error.SdlFailed;
            try expectError(failure, thread.create(.{ .stack_size = 1 << 50 }, &returner));
            if (failure == error.SdlFailed) try expectEqualStrings("Not enough resources to create thread", err.lastError());
            try expectEqual(@as(u32, 0), returner.ran);
        }
    }.body);
}

/// Lowers its own priority and reads back what the system made of it.
const Lowerer = struct {
    failure: ?err.Error = null,
    priority: c_int = 0,

    pub fn run(self: *Lowerer) c_int {
        thread.setCurrentPriority(.low) catch |failure| {
            self.failure = failure;
        };
        self.priority = system.priority();
        return 0;
    }
};

/// The system's own word on the calling thread's priority.
const system = switch (builtin.target.os.tag) {
    .linux => struct {
        /// getpriority gives 20 less the nice value, and SDL's low is 19.
        const lowest = 1;

        fn priority() c_int {
            // PRIO_PROCESS (0) of 0 is the calling thread.
            return @intCast(std.os.linux.syscall2(.getpriority, 0, 0));
        }
    },
    .windows => struct {
        /// THREAD_PRIORITY_LOWEST.
        const lowest = -2;

        extern "kernel32" fn GetCurrentThread() callconv(.winapi) *anyopaque;
        extern "kernel32" fn GetThreadPriority(*anyopaque) callconv(.winapi) c_int;

        fn priority() c_int {
            return GetThreadPriority(GetCurrentThread());
        }
    },
    else => struct {
        /// What macOS answers for sched_get_priority_min(SCHED_OTHER).
        const lowest = 15;

        const Param = extern struct { priority: c_int, reserved: [4]u8 };
        extern "c" fn pthread_getschedparam(std.c.pthread_t, *c_int, *Param) c_int;

        fn priority() c_int {
            var policy: c_int = 0;
            var param: Param = .{ .priority = -1, .reserved = @splat(0) };
            _ = pthread_getschedparam(std.c.pthread_self(), &policy, &param);
            return param.priority;
        }
    },
};

test "a thread may lower its own priority, and the system has it at the lowest" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            var lowerer: Lowerer = .{};
            const worker = try thread.create(.{}, &lowerer);
            _ = worker.wait();
            try expectEqual(@as(?err.Error, null), lowerer.failure);
            try expectEqual(@as(c_int, system.lowest), lowerer.priority);
        }
    }.body);
}

//=============================================================================
// Storage per thread
//=============================================================================

/// A value that records its cleanup.
const Tracked = struct {
    cleaned: u32 = 0,
    cleaned_on: ?thread.ThreadId = null,

    pub fn cleanup(self: *Tracked) void {
        self.cleaned += 1;
        self.cleaned_on = thread.getCurrentId();
    }
};

var tracked_slot: thread.Tls(Tracked, .{ .cleanup = true }) = .{};

/// Sets the slot to `value` and reads it back.
const Setter = struct {
    value: *Tracked,
    before: ?*Tracked = null,
    after: ?*Tracked = null,
    id: ?thread.ThreadId = null,

    pub fn run(self: *Setter) c_int {
        self.id = thread.getCurrentId();
        self.before = tracked_slot.get();
        tracked_slot.set(self.value) catch return 1;
        self.after = tracked_slot.get();
        return 0;
    }
};

test "each thread has its own value, cleaned up on that thread before wait returns" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            var mine: Tracked = .{};
            try tracked_slot.set(&mine);
            defer tracked_slot.set(null) catch {};

            var theirs: Tracked = .{};
            var setter: Setter = .{ .value = &theirs };
            const worker = try thread.create(.{}, &setter);
            try expectEqual(@as(c_int, 0), worker.wait());

            try expectEqual(@as(?*Tracked, null), setter.before);
            try expectEqual(@as(?*Tracked, &theirs), setter.after);
            try expectEqual(@as(u32, 1), theirs.cleaned);
            try expectEqual(setter.id, theirs.cleaned_on);
            try expectEqual(@as(?*Tracked, &mine), tracked_slot.get());
            try expectEqual(@as(u32, 0), mine.cleaned);
        }
    }.body);
}

/// Replaces one value with another, then removes that one.
const Replacer = struct {
    first: Tracked = .{},
    second: Tracked = .{},
    after: ?*Tracked = null,

    pub fn run(self: *Replacer) c_int {
        tracked_slot.set(&self.first) catch return 1;
        tracked_slot.set(&self.second) catch return 2;
        tracked_slot.set(null) catch return 3;
        self.after = tracked_slot.get();
        return 0;
    }
};

test "a value replaced or removed is not cleaned up, then or when the thread ends" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            var replacer: Replacer = .{};
            const worker = try thread.create(.{}, &replacer);
            try expectEqual(@as(c_int, 0), worker.wait());
            try expectEqual(@as(?*Tracked, null), replacer.after);
            try expectEqual(@as(u32, 0), replacer.first.cleaned);
            try expectEqual(@as(u32, 0), replacer.second.cleaned);
        }
    }.body);
}

/// More slots than SDL makes room for at once, of a type with no cleanup.
const Filler = struct {
    var slots: [9]thread.Tls(u32, .{ .cleanup = false }) = @splat(.{});
    /// A slot whose values are pointers themselves.
    var pointers: thread.Tls(*u32, .{ .cleanup = false }) = .{};

    values: [slots.len]u32 = undefined,

    pub fn run(self: *Filler) c_int {
        for (&slots, &self.values) |*slot, *value| slot.set(value) catch return 1;
        for (&slots, &self.values) |*slot, *value| if (slot.get() != value) return 2;
        var pointer: *u32 = &self.values[0];
        pointers.set(&pointer) catch return 3;
        if (pointers.get() != &pointer) return 4;
        pointers.set(null) catch return 5;
        return 0;
    }
};

test "slots keep their values as the thread's storage grows" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            var filler: Filler = .{};
            const worker = try thread.create(.{}, &filler);
            try expectEqual(@as(c_int, 0), worker.wait());
        }
    }.body);
}

/// What a thread SDL did not start does before it ends.
const Foreigner = struct {
    value: Tracked = .{},
    failed: bool = false,
    cleaned_before: u32 = 0,
    cleaned_after: u32 = 0,
    after: ?*Tracked = null,

    fn work(self: *Foreigner) void {
        tracked_slot.set(&self.value) catch {
            self.failed = true;
        };
        self.cleaned_before = self.value.cleaned;
        thread.cleanupTls();
        self.cleaned_after = self.value.cleaned;
        self.after = tracked_slot.get();
        // There is nothing left to clean up.
        thread.cleanupTls();
    }
};

test "cleanupTls cleans up a thread SDL did not start, once, and its slots read null" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            var foreigner: Foreigner = .{};
            const worker = try std.Thread.spawn(.{}, Foreigner.work, .{&foreigner});
            worker.join();
            try expect(!foreigner.failed);
            try expectEqual(@as(u32, 0), foreigner.cleaned_before);
            try expectEqual(@as(u32, 1), foreigner.cleaned_after);
            try expectEqual(@as(u32, 1), foreigner.value.cleaned);
            try expectEqual(@as(?*Tracked, null), foreigner.after);
        }
    }.body);
}

/// Uses the slots while it is cleaned up, as far as SDL can take it.
const Leaver = struct {
    var slot: thread.Tls(Leaver, .{ .cleanup = true }) = .{};
    /// Numbered before `slot`, so that its turn has passed.
    var passed: thread.Tls(u32, .{ .cleanup = false }) = .{};
    var never_set: thread.Tls(u32, .{ .cleanup = false }) = .{};

    before: u32 = 1,
    after: u32 = 2,
    saw_itself: bool = false,
    saw_before: bool = false,
    saw_after: bool = false,
    cleaned: u32 = 0,

    pub fn cleanup(self: *Leaver) void {
        self.cleaned += 1;
        self.saw_itself = slot.get() == self;
        self.saw_before = passed.get() == &self.before;
        passed.set(&self.after) catch return;
        self.saw_after = passed.get() == &self.after;
        slot.set(null) catch return;
        never_set.set(null) catch return;
    }

    pub fn run(self: *Leaver) c_int {
        passed.set(&self.before) catch return 1;
        slot.set(self) catch return 2;
        return 0;
    }
};

test "a cleanup may read the slots, and set one its thread has a value in" {
    try headless.setUp();
    try bounded.run(struct {
        fn body() anyerror!void {
            var leaver: Leaver = .{};
            const worker = try thread.create(.{}, &leaver);
            try expectEqual(@as(c_int, 0), worker.wait());
            try expectEqual(@as(u32, 1), leaver.cleaned);
            try expect(leaver.saw_itself and leaver.saw_before and leaver.saw_after);
        }
    }.body);
}

const Reader = struct {
    value: Tracked = .{},

    pub fn run(self: *Reader) !void {
        try tracked_slot.set(&self.value);
        if (tracked_slot.get() != &self.value) return error.WrongValue;
    }
};

test "once a thread has its storage, setting and reading a slot allocates nothing" {
    try headless.setUp();
    var reader: Reader = .{};
    defer tracked_slot.set(null) catch {};
    try allocation.expectNone(&reader);
}
