//! The death tests of the thread and lock contracts: a thread waited for
//! twice or by itself, a lock destroyed under its holder, a wait that
//! cannot be made, an initialisation left unfinished, and thread storage
//! changed while SDL frees it must stop the process, naming the contract.
//! These checks are `aegis.assert.invariant`, on in every build, so each
//! must fire in Debug, ReleaseSafe and ReleaseFast alike. A lock released on
//! another thread than the one that took it is checked in Debug and
//! ReleaseSafe only, and its cases are listed only there: without the check
//! SDL's own assertion or a wrong unlock follows.
//!
//! Cases that must run through stand beside them. One is a program that is
//! right and that SDL's main-thread record could make wrong
//! (`create-before-init-elsewhere`). It and the other `-before-init` cases
//! need a process in which SDL has recorded no main thread, which no test
//! of the suite has.
//!
//! Run with no argument, the program spawns itself once per case and passes
//! only when each child ended as its case requires. Run with a case name, it
//! is that child. Several of the mistakes would wait for ever where their
//! check was missing, so a child that is not over after `limit` ends itself
//! as a failure.

const builtin = @import("builtin");
const std = @import("std");
const zplatform = @import("zplatform");

const mutex = zplatform.mutex;
const thread = zplatform.thread;

/// How long a child may take, in milliseconds. A right one takes none of it.
const limit = 30_000;

const Case = struct {
    name: []const u8,
    /// Text the child's stderr must hold when it stops; null for a case that
    /// must exit cleanly.
    message: ?[]const u8,
};

const unknown_thread = "SDL does not know this Thread";
const no_value = "a Tls value's cleanup set a slot its thread has no value in";
const rwlock_held = "RwLock.destroy on a lock a thread holds";
const wrong_end = "InitChange.setInitialized twice, or off the thread that took the change";
const unfinished = "this thread took a change of an InitState and has not called setInitialized";
const off_thread = "was used on thread";

const cases = [_]Case{
    .{ .name = "create-before-init-elsewhere", .message = null },
    .{ .name = "create-before-init-then-ready", .message = null },
    .{ .name = "others-before-init", .message = null },
    .{ .name = "thread-wait-twice", .message = unknown_thread },
    .{ .name = "thread-detach-after-wait", .message = unknown_thread },
    .{ .name = "thread-wait-after-detach", .message = unknown_thread },
    .{ .name = "thread-wait-after-quit", .message = unknown_thread },
    .{ .name = "thread-wait-on-itself", .message = "a thread called Thread.wait on itself" },
    .{ .name = "thread-detach-itself", .message = null },
    .{ .name = "tls-set-new-slot-in-cleanup", .message = no_value },
    .{ .name = "tls-cleanup-in-cleanup", .message = "a Tls value's cleanup called cleanupTls" },
    .{ .name = "tls-get-and-replace-in-cleanup", .message = null },
    .{ .name = "mutex-destroy-held-elsewhere", .message = "Mutex.destroy on a mutex another thread holds" },
    .{ .name = "mutex-destroy-open", .message = null },
    .{ .name = "rwlock-destroy-read-elsewhere", .message = rwlock_held },
    .{ .name = "rwlock-destroy-written-elsewhere", .message = rwlock_held },
    .{ .name = "rwlock-destroy-read-here", .message = rwlock_held },
    .{ .name = "rwlock-destroy-written-here", .message = rwlock_held },
    .{ .name = "rwlock-destroy-open", .message = null },
    .{ .name = "init-state-asked-again", .message = unfinished },
    .{ .name = "init-change-ended-twice", .message = wrong_end },
    .{ .name = "init-change-ended-elsewhere", .message = wrong_end },
    .{ .name = "spinlock-unlock-open", .message = "SpinLock.unlock on a lock nobody holds" },
} ++ (if (builtin.target.os.tag == .windows) [_]Case{
    // Elsewhere a mutex held twice does not open, and the wait is one no
    // signal can end: nothing reports it.
    .{ .name = "condition-wait-held-twice", .message = "Condition.wait could not wait" },
} else [_]Case{}) ++ (if (builtin.optimize.runtimeSafety()) [_]Case{
    .{ .name = "mutex-unlock-elsewhere", .message = off_thread },
    .{ .name = "rwlock-unlock-elsewhere", .message = off_thread },
    .{ .name = "condition-wait-elsewhere", .message = off_thread },
} else [_]Case{});

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len == 2) return child(args[1]);
    if (args.len != 1) return error.Usage;
    const self = try std.process.executablePathAlloc(init.io, arena);
    for (cases) |case| {
        const run = try std.process.run(arena, init.io, .{ .argv = &.{ self, case.name } });
        const exited_cleanly = run.term == .exited and run.term.exited == 0;
        const ended = if (case.message) |message|
            !exited_cleanly and std.mem.find(u8, run.stderr, message) != null
        else
            exited_cleanly;
        if (!ended) {
            std.debug.print("{s} ({t}): the child {f}, where it had to {s}; it wrote:\n{s}\n", .{
                case.name, builtin.optimize, run.term, if (case.message != null) "stop, naming the contract" else "run through", run.stderr,
            });
            return error.WrongEnd;
        }
    }
}

fn child(name: []const u8) !void {
    // An assertion of SDL's own would stop to ask what to do. This is the
    // program's first call to SDL, which fills SDL's table of functions: no
    // other thread may be in SDL yet (UPSTREAM.md).
    _ = zplatform.assert.setHandler(&ignorer);
    const watch = try std.Thread.spawn(.{}, endAfterLimit, .{});
    watch.detach();
    inline for (cases) |case| {
        if (std.mem.eql(u8, name, case.name)) return @field(Cases, case.name)();
    }
    return error.UnknownCase;
}

fn endAfterLimit() void {
    zplatform.c.timer.SDL_Delay(limit);
    std.debug.print("the case did not end\n", .{});
    std.process.exit(1);
}

const Ignorer = struct {
    failed: u32 = 0,

    pub fn handle(self: *Ignorer, data: ?*const zplatform.assert.Data) zplatform.assert.State {
        _ = data;
        self.failed += 1;
        return .ignore;
    }
};

var ignorer: Ignorer = .{};

/// Runs `function` on another thread and waits for it.
fn elsewhere(comptime function: anytype, args: anytype) !void {
    const other = try std.Thread.spawn(.{}, function, args);
    other.join();
}

/// A thread's context that returns at once.
const Worker = struct {
    ran: bool = false,

    pub fn run(self: *Worker) c_int {
        self.ran = true;
        return 0;
    }
};

/// One function per case, named as the case.
const Cases = struct {
    pub fn @"create-before-init-elsewhere"() !void {
        // Asked too early, on another thread than the main one: refused,
        // where SDL would take that thread for its main thread.
        var early: Early = .{};
        try elsewhere(Early.work, .{&early});
        const refusal = early.outcome orelse return error.NotRefused;
        if (refusal != error.MainNotReady or early.worker.ran) return error.NotRefused;
        // So the main thread is still free to be SDL's: this stops the
        // program in a safe build where SDL has another.
        try zplatform.init.init(.{ .events = true });
        defer zplatform.init.quit();
        // And now threads start from either.
        var late: Early = .{};
        try elsewhere(Early.work, .{&late});
        if (late.outcome != null or !late.worker.ran) return error.Refused;
        var worker: Worker = .{};
        _ = (try thread.create(.{}, &worker)).wait();
    }

    pub fn @"create-before-init-then-ready"() !void {
        var worker: Worker = .{};
        // The main thread itself is refused too: SDL cannot tell it apart.
        if (thread.create(.{}, &worker)) |_| return error.NotRefused else |failure| {
            if (failure != error.MainNotReady) return failure;
        }
        zplatform.app.setMainReady();
        _ = (try thread.create(.{}, &worker)).wait();
        if (!worker.ran) return error.NeverRan;
    }

    /// The other calls that have SDL start a thread are refused as
    /// `thread.create` is, and work after.
    pub fn @"others-before-init"() !void {
        // SDL refuses a dialog driver of this name, so no fault here can
        // put a dialog on a screen.
        try zplatform.hints.setWithPriority(zplatform.c.hints.SDL_HINT_FILE_DIALOG_DRIVER, "none", .override);
        var never: Never = .{};
        var never_ns: NeverNs = .{};
        try expectNotReady(zplatform.timer.add(.fromRaw(60_000), &never));
        try expectNotReady(zplatform.timer.addNs(.fromRaw(60_000_000_000), &never_ns));
        try expectNotReady(zplatform.asyncio.Queue.create());
        try expectNotReady(zplatform.hid.init());
        try expectNotReady(zplatform.dialog.showOpenFolder(&never, null, null, false));
        try expectNotReady(zplatform.dialog.showOpenFile(&never, null, &.{}, null, false));
        try expectNotReady(zplatform.dialog.showSaveFile(&never, null, &.{}, null));
        try expectNotReady(zplatform.dialog.showFileWithProperties(.openfile, &never, .{}));
        if (never.answers != 0) return error.Answered;
        zplatform.app.setMainReady();
        _ = (try zplatform.timer.add(.fromRaw(60_000), &never)).remove();
        _ = (try zplatform.timer.addNs(.fromRaw(60_000_000_000), &never_ns)).remove();
        (try zplatform.asyncio.Queue.create()).destroy();
    }

    pub fn @"thread-wait-twice"() !void {
        zplatform.app.setMainReady();
        var worker: Worker = .{};
        const started = try thread.create(.{}, &worker);
        _ = started.wait();
        _ = started.wait();
    }

    pub fn @"thread-detach-after-wait"() !void {
        zplatform.app.setMainReady();
        var worker: Worker = .{};
        const started = try thread.create(.{}, &worker);
        _ = started.wait();
        started.detach();
    }

    pub fn @"thread-wait-after-detach"() !void {
        zplatform.app.setMainReady();
        var stayer: Stayer = .{ .leave = try mutex.createSemaphore(0) };
        const started = try thread.create(.{}, &stayer);
        started.detach();
        _ = started.wait();
    }

    pub fn @"thread-wait-after-quit"() !void {
        try zplatform.init.init(.{});
        var stayer: Stayer = .{ .leave = try mutex.createSemaphore(0) };
        const started = try thread.create(.{}, &stayer);
        zplatform.init.quit();
        _ = started.wait();
    }

    pub fn @"thread-wait-on-itself"() !void {
        zplatform.app.setMainReady();
        const given = try mutex.createSemaphore(0);
        var waiter: SelfWaiter = .{ .given = given };
        const started = try thread.create(.{}, &waiter);
        waiter.self = started;
        given.signal();
        _ = started.wait();
    }

    pub fn @"thread-detach-itself"() !void {
        zplatform.app.setMainReady();
        const given = try mutex.createSemaphore(0);
        const detached = try mutex.createSemaphore(0);
        var leaver: SelfDetacher = .{ .given = given, .detached = detached };
        leaver.self = try thread.create(.{}, &leaver);
        given.signal();
        detached.wait();
    }

    pub fn @"tls-set-new-slot-in-cleanup"() !void {
        try cleanUp(.set_new);
    }

    pub fn @"tls-cleanup-in-cleanup"() !void {
        try cleanUp(.clean_up);
    }

    pub fn @"tls-get-and-replace-in-cleanup"() !void {
        try cleanUp(.replace);
    }

    pub fn @"mutex-destroy-held-elsewhere"() !void {
        const lock = try mutex.create();
        _ = lock.lock();
        try elsewhere(mutex.Mutex.destroy, .{lock});
    }

    pub fn @"mutex-destroy-open"() !void {
        const lock = try mutex.create();
        lock.lock().unlock();
        lock.destroy();
    }

    pub fn @"rwlock-destroy-read-elsewhere"() !void {
        const lock = try mutex.createRwLock();
        _ = lock.lockForReading();
        try elsewhere(mutex.RwLock.destroy, .{lock});
    }

    pub fn @"rwlock-destroy-written-elsewhere"() !void {
        const lock = try mutex.createRwLock();
        _ = lock.lockForWriting();
        try elsewhere(mutex.RwLock.destroy, .{lock});
    }

    pub fn @"rwlock-destroy-read-here"() !void {
        const lock = try mutex.createRwLock();
        _ = lock.lockForReading();
        lock.destroy();
    }

    pub fn @"rwlock-destroy-written-here"() !void {
        const lock = try mutex.createRwLock();
        _ = lock.lockForWriting();
        lock.destroy();
    }

    pub fn @"rwlock-destroy-open"() !void {
        const lock = try mutex.createRwLock();
        lock.lockForReading().unlock();
        lock.lockForWriting().unlock();
        lock.destroy();
    }

    pub fn @"init-state-asked-again"() !void {
        var state: mutex.InitState = .{};
        _ = state.shouldInit();
        _ = state.shouldQuit();
    }

    pub fn @"init-change-ended-twice"() !void {
        var state: mutex.InitState = .{};
        const change = state.shouldInit() orelse return error.NoChange;
        change.setInitialized(true);
        change.setInitialized(false);
    }

    pub fn @"init-change-ended-elsewhere"() !void {
        var state: mutex.InitState = .{};
        const change = state.shouldInit() orelse return error.NoChange;
        try elsewhere(mutex.InitChange.setInitialized, .{ change, true });
    }

    pub fn @"spinlock-unlock-open"() !void {
        var spin: zplatform.atomic.SpinLock = .{};
        spin.lock();
        spin.unlock();
        spin.unlock();
    }

    pub fn @"condition-wait-held-twice"() !void {
        const lock = try mutex.create();
        const condition = try mutex.createCondition();
        _ = lock.lock();
        condition.wait(lock.lock());
    }

    pub fn @"mutex-unlock-elsewhere"() !void {
        const lock = try mutex.create();
        try elsewhere(mutex.MutexLock.unlock, .{lock.lock()});
    }

    pub fn @"rwlock-unlock-elsewhere"() !void {
        const lock = try mutex.createRwLock();
        try elsewhere(mutex.RwLockHeld.unlock, .{lock.lockForWriting()});
    }

    pub fn @"condition-wait-elsewhere"() !void {
        const lock = try mutex.create();
        const condition = try mutex.createCondition();
        try elsewhere(mutex.Condition.wait, .{ condition, lock.lock() });
    }
};

/// Starts a thread and waits for it, and keeps how that went.
const Early = struct {
    worker: Worker = .{},
    outcome: ?thread.CreateError = null,

    fn work(self: *Early) void {
        defer thread.cleanupTls();
        const started = thread.create(.{}, &self.worker) catch |failure| {
            self.outcome = failure;
            return;
        };
        _ = started.wait();
    }
};

/// Passes when `result` is the refusal of a call made before SDL has a main
/// thread.
fn expectNotReady(result: anytype) !void {
    if (result) |_| return error.NotRefused else |failure| {
        if (failure != error.MainNotReady) return failure;
    }
}

/// A timer and a dialog that never come.
const Never = struct {
    answers: u32 = 0,

    pub fn fire(_: *Never, _: zplatform.timer.TimerId, _: zplatform.timer.Milliseconds) zplatform.timer.Milliseconds {
        return .fromRaw(0);
    }

    pub fn chosen(self: *Never, _: zplatform.dialog.Selection) void {
        self.answers += 1;
    }
};

const NeverNs = struct {
    pub fn fire(_: *NeverNs, _: zplatform.timer.TimerId, _: zplatform.timer.Nanoseconds) zplatform.timer.Nanoseconds {
        return .fromRaw(0);
    }
};

/// A thread that is still running when the process ends.
const Stayer = struct {
    leave: *mutex.Semaphore,

    pub fn run(self: *Stayer) c_int {
        self.leave.wait();
        return 0;
    }
};

/// Waits for the thread it runs on, once it is given the handle.
const SelfWaiter = struct {
    given: *mutex.Semaphore,
    self: ?*thread.Thread = null,

    pub fn run(self: *SelfWaiter) c_int {
        self.given.wait();
        return self.self.?.wait();
    }
};

/// Detaches the thread it runs on, once it is given the handle.
const SelfDetacher = struct {
    given: *mutex.Semaphore,
    detached: *mutex.Semaphore,
    self: ?*thread.Thread = null,

    pub fn run(self: *SelfDetacher) c_int {
        self.given.wait();
        self.self.?.detach();
        self.detached.signal();
        return 0;
    }
};

/// Cleans up this thread's storage with a value in it that does `what` in
/// its own cleanup.
fn cleanUp(what: Mischief.What) !void {
    var number: u32 = 0;
    var value: Mischief = .{ .what = what, .number = &number };
    try Mischief.other.set(&number);
    try Mischief.slot.set(&value);
    thread.cleanupTls();
    if (!value.cleaned) return error.NotCleaned;
}

/// A value that uses thread storage as it is cleaned up.
const Mischief = struct {
    const What = enum { set_new, clean_up, replace };

    var slot: thread.Tls(Mischief, .{ .cleanup = true }) = .{};
    var other: thread.Tls(u32, .{ .cleanup = false }) = .{};
    var never_set: thread.Tls(u32, .{ .cleanup = false }) = .{};

    what: What,
    number: *u32,
    cleaned: bool = false,

    pub fn cleanup(self: *Mischief) void {
        switch (self.what) {
            .set_new => never_set.set(self.number) catch return,
            .clean_up => thread.cleanupTls(),
            .replace => {
                if (other.get() != self.number) return;
                other.set(self.number) catch return;
                slot.set(null) catch return;
                never_set.set(null) catch return;
            },
        }
        self.cleaned = true;
    }
};
