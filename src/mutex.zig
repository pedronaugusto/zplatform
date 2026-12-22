//! Locks threads wait on: mutexes, reader-writer locks, semaphores and
//! condition variables, and a state for one-time initialisation
//! (`SDL_mutex.h`).
//!
//! std's own (`std.Io.Mutex` and its kin) differ: each blocking call takes
//! an `Io`, the mutex is not recursive, and none can be handed to C code
//! that uses SDL's. Use these where a lock is shared with such code, is
//! taken again by the thread that holds it, or is used where there is no
//! `Io`. Only a wait with a timeout takes one here, to read a deadline by.
//!
//! Each `create` allocates; no other call does. The objects are SDL's, by
//! pointer, and may be used from any thread, before `zplatform.init` and after
//! `zplatform.quit`. A handle is not checked: used after `destroy`, it is a use
//! after free.
//!
//! On Windows, SDL picks its implementation of each kind the first time one
//! is created, with no lock: two threads creating the first of a kind at the
//! same moment can call a function pointer that is not set yet. Create one
//! of each kind the program uses before starting threads that do.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const span = @import("span.zig");
const thread = @import("thread.zig");
const thread_class = @import("thread/class.zig");

const Error = err.Error;

/// A new, open mutex. Destroy it with `Mutex.destroy`.
pub fn create() Error!*Mutex {
    return .fromRaw(try err.nonNull(c.mutex.SDL_CreateMutex()));
}

/// A new, open reader-writer lock. Destroy it with `RwLock.destroy`.
pub fn createRwLock() Error!*RwLock {
    return .fromRaw(try err.nonNull(c.mutex.SDL_CreateRWLock()));
}

/// A new semaphore holding `initial_value`. Destroy it with
/// `Semaphore.destroy`. Keep the count at or below 2,147,483,647: above it
/// Linux fails, and Windows counts in a signed 32-bit integer. Before
/// Windows 8, or with `SDL_HINT_WINDOWS_FORCE_SEMAPHORE_KERNEL` set, the
/// most is 32,768, and creation fails above it.
pub fn createSemaphore(initial_value: u32) Error!*Semaphore {
    return .fromRaw(try err.nonNull(c.mutex.SDL_CreateSemaphore(initial_value)));
}

/// A new condition variable. Destroy it with `Condition.destroy`.
pub fn createCondition() Error!*Condition {
    return .fromRaw(try err.nonNull(c.mutex.SDL_CreateCondition()));
}

/// A recursive mutex: the thread that holds it may take it again, and it
/// opens when each lock has been released.
pub const Mutex = opaque {
    /// SDL's type, which a `*Mutex` is a pointer to.
    pub const Raw = c.mutex.SDL_Mutex;

    /// The mutex SDL's pointer stands for.
    pub fn fromRaw(raw: *c.mutex.SDL_Mutex) *Mutex {
        return mirror.cast(*Mutex, raw);
    }

    /// The mutex SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.mutex.SDL_Mutex) ?*Mutex {
        return if (raw) |mutex| fromRaw(mutex) else null;
    }

    /// SDL's pointer for the mutex.
    pub fn toRaw(self: *Mutex) *c.mutex.SDL_Mutex {
        return mirror.cast(*c.mutex.SDL_Mutex, self);
    }

    /// Takes the mutex, waiting until it is open. Release the result with
    /// `MutexLock.unlock`, on this thread:
    ///
    ///     const held = mutex.lock();
    ///     defer held.unlock();
    pub fn lock(self: *Mutex) MutexLock {
        c.mutex.SDL_LockMutex(self.toRaw());
        return .{ .mutex = self, .owner = .current() };
    }

    /// Takes the mutex if it is open or this thread holds it, and returns
    /// null when another thread does.
    pub fn tryLock(self: *Mutex) ?MutexLock {
        if (!c.mutex.SDL_TryLockMutex(self.toRaw())) return null;
        return .{ .mutex = self, .owner = .current() };
    }

    /// Frees the mutex, which nobody may hold or wait for. Destroying one
    /// another thread holds stops the program in every build: SDL would free
    /// it under that thread. One this thread still holds cannot be told from
    /// an open one, and its `unlock` afterwards is a use after free.
    pub fn destroy(self: *Mutex) void {
        aegis.assert.invariant(
            c.mutex.SDL_TryLockMutex(self.toRaw()),
            "zplatform.mutex: Mutex.destroy on a mutex another thread holds",
        );
        c.mutex.SDL_UnlockMutex(self.toRaw());
        c.mutex.SDL_DestroyMutex(self.toRaw());
    }
};

/// A mutex this thread holds, from `Mutex.lock` or `tryLock` until `unlock`,
/// which must be called once, on the thread that locked.
/// It is a plain value: a copy used after the `unlock` is a mistake nothing
/// here catches.
pub const MutexLock = struct {
    /// The mutex held.
    mutex: *Mutex,
    /// The thread that holds it.
    owner: thread_class.Owner,

    /// Releases the lock. Called off the thread that locked, it stops the
    /// program in safe builds, naming both threads: SDL requires the locking
    /// thread, and the system refuses another's, which SDL reports to nobody
    /// but its own assertions.
    pub fn unlock(self: MutexLock) void {
        self.owner.check();
        c.mutex.SDL_UnlockMutex(self.mutex.toRaw());
    }
};

/// A lock any number of threads hold for reading, or one for writing.
///
/// It is not recursive, in any combination. A thread that holds it and locks
/// it again may wait for itself for ever; where the system reports that
/// instead, SDL drops the report and the thread goes on as if it held the
/// lock. That goes for a second read lock too, which waits behind a writer
/// that is itself waiting for the first. To write after reading, release
/// the read lock first, and check again what was read.
pub const RwLock = opaque {
    /// SDL's type, which a `*RwLock` is a pointer to.
    pub const Raw = c.mutex.SDL_RWLock;

    /// The lock SDL's pointer stands for.
    pub fn fromRaw(raw: *c.mutex.SDL_RWLock) *RwLock {
        return mirror.cast(*RwLock, raw);
    }

    /// The lock SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.mutex.SDL_RWLock) ?*RwLock {
        return if (raw) |rwlock| fromRaw(rwlock) else null;
    }

    /// SDL's pointer for the lock.
    pub fn toRaw(self: *RwLock) *c.mutex.SDL_RWLock {
        return mirror.cast(*c.mutex.SDL_RWLock, self);
    }

    /// Takes the lock for reading, waiting while a thread holds it for
    /// writing. Release the result on this thread. This thread must not hold
    /// the lock already.
    pub fn lockForReading(self: *RwLock) RwLockHeld {
        c.mutex.SDL_LockRWLockForReading(self.toRaw());
        return .{ .rwlock = self, .owner = .current() };
    }

    /// Takes the lock for writing, waiting while any thread holds it.
    /// Release the result on this thread. This thread must not hold the lock
    /// already.
    pub fn lockForWriting(self: *RwLock) RwLockHeld {
        c.mutex.SDL_LockRWLockForWriting(self.toRaw());
        return .{ .rwlock = self, .owner = .current() };
    }

    /// Takes the lock for reading if that needs no wait, else returns null.
    pub fn tryLockForReading(self: *RwLock) ?RwLockHeld {
        if (!c.mutex.SDL_TryLockRWLockForReading(self.toRaw())) return null;
        return .{ .rwlock = self, .owner = .current() };
    }

    /// Takes the lock for writing if that needs no wait, else returns null.
    pub fn tryLockForWriting(self: *RwLock) ?RwLockHeld {
        if (!c.mutex.SDL_TryLockRWLockForWriting(self.toRaw())) return null;
        return .{ .rwlock = self, .owner = .current() };
    }

    /// Frees the lock, which nobody may hold or wait for. Destroying one any
    /// thread holds, this one included, stops the program in every build:
    /// SDL would free it under its holder.
    pub fn destroy(self: *RwLock) void {
        aegis.assert.invariant(
            c.mutex.SDL_TryLockRWLockForWriting(self.toRaw()),
            "zplatform.mutex: RwLock.destroy on a lock a thread holds",
        );
        c.mutex.SDL_UnlockRWLock(self.toRaw());
        c.mutex.SDL_DestroyRWLock(self.toRaw());
    }
};

/// A reader-writer lock this thread holds, for reading or writing, until
/// `unlock`, which must be called once, on the thread that locked.
pub const RwLockHeld = struct {
    /// The lock held.
    rwlock: *RwLock,
    /// The thread that holds it.
    owner: thread_class.Owner,

    /// Releases the lock. Called off the thread that locked, it stops the
    /// program in safe builds, naming both threads: on Windows SDL would
    /// release a write lock as a read lock.
    pub fn unlock(self: RwLockHeld) void {
        self.owner.check();
        c.mutex.SDL_UnlockRWLock(self.rwlock.toRaw());
    }
};

/// A count threads take from and add to. Taking from 0 waits. It has no
/// owner: any thread may signal it.
pub const Semaphore = opaque {
    /// SDL's type, which a `*Semaphore` is a pointer to.
    pub const Raw = c.mutex.SDL_Semaphore;

    /// The semaphore SDL's pointer stands for.
    pub fn fromRaw(raw: *c.mutex.SDL_Semaphore) *Semaphore {
        return mirror.cast(*Semaphore, raw);
    }

    /// The semaphore SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.mutex.SDL_Semaphore) ?*Semaphore {
        return if (raw) |semaphore| fromRaw(semaphore) else null;
    }

    /// SDL's pointer for the semaphore.
    pub fn toRaw(self: *Semaphore) *c.mutex.SDL_Semaphore {
        return mirror.cast(*c.mutex.SDL_Semaphore, self);
    }

    /// Takes 1 from the count, waiting while it is 0. A wait the system
    /// could not make stops the program in every build: `SDL_WaitSemaphore`
    /// says nothing of it, and returns with nothing taken.
    pub fn wait(self: *Semaphore) void {
        aegis.assert.invariant(
            c.mutex.SDL_WaitSemaphoreTimeout(self.toRaw(), -1),
            "zplatform.mutex: Semaphore.wait could not wait",
        );
    }

    /// Takes 1 from the count and returns true, or returns false when it is
    /// 0. On Windows it can also return false when another thread changed the
    /// count at the same moment.
    pub fn tryWait(self: *Semaphore) bool {
        return c.mutex.SDL_TryWaitSemaphore(self.toRaw());
    }

    /// `wait` for at most `timeout`: true when it took 1 from the count,
    /// false when the time ran out first. A timeout of zero or less takes
    /// what is there and does not wait. With `.none` it waits without a
    /// limit, and false means that the system could not wait.
    ///
    /// `io` is read for a deadline only. The wait is not a cancellation
    /// point: cancelling the task does not end it. A wait longer than 24.8
    /// days, the most SDL's `int` of milliseconds holds, returns early, as a
    /// timeout.
    ///
    /// On Linux with musl the time comes from the wall clock, so a clock set
    /// while the wait starts, or as it goes on after a signal handler ran,
    /// changes its length.
    pub fn waitTimeout(self: *Semaphore, io: std.Io, timeout: std.Io.Timeout) bool {
        return c.mutex.SDL_WaitSemaphoreTimeout(self.toRaw(), span.waitMs(io, timeout));
    }

    /// Adds 1 to the count, waking one waiting thread. Past the most a
    /// system counts to, SDL says nothing and does what the system does: the
    /// signal is dropped (Linux, and Windows' kernel semaphores), or the
    /// count goes wrong (it starts again at 0 on macOS).
    pub fn signal(self: *Semaphore) void {
        c.mutex.SDL_SignalSemaphore(self.toRaw());
    }

    /// The count now. Another thread may change it before the caller looks.
    pub fn getValue(self: *Semaphore) u32 {
        return c.mutex.SDL_GetSemaphoreValue(self.toRaw());
    }

    /// Frees the semaphore. No thread may be waiting on it or use it again,
    /// which SDL does not check.
    pub fn destroy(self: *Semaphore) void {
        c.mutex.SDL_DestroySemaphore(self.toRaw());
    }
};

/// A place to wait for something a mutex guards to change.
///
/// A wait can end with nothing signalled, so wait in a loop on the state
/// itself, and change that state with the mutex held:
///
///     const held = mutex.lock();
///     defer held.unlock();
///     while (!ready) ready_changed.wait(held);
pub const Condition = opaque {
    /// SDL's type, which a `*Condition` is a pointer to.
    pub const Raw = c.mutex.SDL_Condition;

    /// The condition variable SDL's pointer stands for.
    pub fn fromRaw(raw: *c.mutex.SDL_Condition) *Condition {
        return mirror.cast(*Condition, raw);
    }

    /// The condition variable SDL's pointer stands for, or null for SDL's
    /// NULL.
    pub fn fromRawOptional(raw: ?*c.mutex.SDL_Condition) ?*Condition {
        return if (raw) |condition| fromRaw(condition) else null;
    }

    /// SDL's pointer for the condition variable.
    pub fn toRaw(self: *Condition) *c.mutex.SDL_Condition {
        return mirror.cast(*c.mutex.SDL_Condition, self);
    }

    /// Releases the mutex `held` holds, waits for a signal, and takes it
    /// again before returning. `held` stays valid across the wait.
    ///
    /// This thread must hold the mutex exactly once. Held twice, it does not
    /// open: where there are pthreads no other thread can then take it to
    /// signal, and on Windows SDL returns at once without waiting. A wait
    /// SDL could not make stops the program in every build, since
    /// `SDL_WaitCondition` says nothing of it and the loop around it would
    /// spin with the mutex held.
    pub fn wait(self: *Condition, held: MutexLock) void {
        held.owner.check();
        aegis.assert.invariant(
            c.mutex.SDL_WaitConditionTimeout(self.toRaw(), held.mutex.toRaw(), -1),
            "zplatform.mutex: Condition.wait could not wait; the mutex must be held exactly once, by this thread",
        );
    }

    /// `wait` for at most `timeout`: false when the time ran out, true
    /// otherwise. True does not promise a signal and false does not promise
    /// that none came, so look at the state itself after either. The mutex
    /// is held again in both cases. With `.none` it waits without a limit.
    ///
    /// `io` is read for a deadline only. The wait is not a cancellation
    /// point: cancelling the task does not end it. A wait longer than 24.8
    /// days, the most SDL's `int` of milliseconds holds, returns early, as a
    /// timeout.
    ///
    /// The mutex must be held exactly once, as for `wait`, and here nothing
    /// can check it. A `held` that was unlocked already returns at once,
    /// without the mutex: false on Windows, as if by a timeout, and true
    /// where the system's pthreads report it for a wait with a limit, so a
    /// loop around the wait spins. A mutex held twice returns false at once
    /// on Windows. With `.none`, false means that the wait could not be made.
    ///
    /// On macOS the time comes from the wall clock, so a clock set as the
    /// wait starts can change its length.
    pub fn waitTimeout(self: *Condition, io: std.Io, held: MutexLock, timeout: std.Io.Timeout) bool {
        held.owner.check();
        return c.mutex.SDL_WaitConditionTimeout(self.toRaw(), held.mutex.toRaw(), span.waitMs(io, timeout));
    }

    /// Wakes one thread that is waiting, if any is. A signal with nobody
    /// waiting is lost.
    pub fn signal(self: *Condition) void {
        c.mutex.SDL_SignalCondition(self.toRaw());
    }

    /// Wakes every thread that is waiting.
    pub fn broadcast(self: *Condition) void {
        c.mutex.SDL_BroadcastCondition(self.toRaw());
    }

    /// Frees the condition variable. No thread may be waiting on it, which
    /// SDL does not check.
    pub fn destroy(self: *Condition) void {
        c.mutex.SDL_DestroyCondition(self.toRaw());
    }
};

/// Whether something is initialised, for threads that may all be the first
/// to need it. One thread does the work and the others wait for it:
///
///     var state: mutex.InitState = .{};
///
///     fn ensure() !void {
///         const change = state.shouldInit() orelse return;
///         errdefer change.setInitialized(false);
///         try load();
///         change.setInitialized(true);
///     }
///
/// Declare it in static storage or keep it in place while in use. It guards
/// the change alone: nothing stops one thread from quitting what another is
/// still using.
///
/// The threads that wait do so in sleeps of a millisecond, with no limit.
/// On Windows a thread's first sleep in SDL makes a timer it keeps with the
/// thread, which allocates: a thread from `std.Thread.spawn` that waited here
/// owes a `thread.cleanupTls`.
pub const InitState = struct {
    /// SDL's state.
    raw: c.mutex.SDL_InitState = .{
        .status = .{ .value = c.mutex.SDL_INIT_STATUS_UNINITIALIZED },
        .thread = 0,
        .reserved = null,
    },
    /// The thread between `shouldInit` or `shouldQuit` and
    /// `setInitialized`, or `nobody`. SDL's own record of it is written with
    /// no lock and never cleared, so another thread cannot read it.
    changing: aegis.Atomic(thread.Id) = .init(nobody),

    /// No thread: SDL's 0, which no thread has.
    const nobody: thread.Id = @fromBackingInt(0);

    /// The change to make, when the state is not initialised: initialise,
    /// then call `InitChange.setInitialized`. Null when it is initialised.
    /// While another thread is changing the state, this waits for it.
    ///
    /// A returned change must be finished on every path, errors included.
    /// Until it is, each `shouldInit` and `shouldQuit` on any other thread
    /// waits, for ever if it never is. On the thread that owes it, they stop
    /// the program in every build, where SDL would have it wait for itself.
    pub fn shouldInit(self: *InitState) ?InitChange {
        self.checkNotChanging();
        if (!c.mutex.SDL_ShouldInit(&self.raw)) return null;
        return self.begin();
    }

    /// The change to make, when the state is initialised: clean up, then
    /// call `InitChange.setInitialized(false)`. Null when it is not
    /// initialised. It waits and must be finished as `shouldInit` says.
    pub fn shouldQuit(self: *InitState) ?InitChange {
        self.checkNotChanging();
        if (!c.mutex.SDL_ShouldQuit(&self.raw)) return null;
        return self.begin();
    }

    fn begin(self: *InitState) InitChange {
        self.changing.store(thread.getCurrentId(), .monotonic);
        return .{ .state = self };
    }

    /// Only this thread stores its own ID in `changing`, and it clears it
    /// before the change ends, so finding it there means the change is this
    /// thread's and unfinished.
    fn checkNotChanging(self: *InitState) void {
        aegis.assert.invariant(
            self.changing.load(.monotonic) != thread.getCurrentId(),
            "zplatform.mutex: this thread took a change of an InitState and has not called setInitialized",
        );
    }
};

/// A change of an `InitState` this thread owes the end of.
pub const InitChange = struct {
    /// The state being changed.
    state: *InitState,

    /// Ends the change: the state is initialised, or is not, and the threads
    /// waiting for it go on. After a failed initialisation pass false, and
    /// the next `shouldInit` tries again; after a clean-up that could not be
    /// done pass true. Called twice, or on another thread than the one that
    /// took the change, it stops the program in every build.
    pub fn setInitialized(self: InitChange, initialized: bool) void {
        aegis.assert.invariant(
            self.state.changing.load(.monotonic) == thread.getCurrentId(),
            "zplatform.mutex: InitChange.setInitialized twice, or off the thread that took the change",
        );
        self.state.changing.store(InitState.nobody, .monotonic);
        c.mutex.SDL_SetInitialized(&self.state.raw, initialized);
    }
};
