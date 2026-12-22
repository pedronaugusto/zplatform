//! SDL's spinlock and memory barriers (`SDL_atomic.h`).
//!
//! SDL's atomic integers and pointers have no wrapper: `std.atomic.Value`
//! does the same job. SDL makes every one of its operations sequentially
//! consistent, so `.seq_cst` is the order that matches it:
//!
//! | SDL | std |
//! |---|---|
//! | `SDL_GetAtomicInt`, `U32`, `Pointer` | `value.load(.seq_cst)` |
//! | `SDL_SetAtomicInt`, ... (returns the old value) | `value.swap(new, .seq_cst)` |
//! | `SDL_AddAtomicInt`, `U32` (returns the old value, wraps) | `value.fetchAdd(n, .seq_cst)`, or `fetchSub` |
//! | `SDL_CompareAndSwapAtomicInt`, ... (returns whether it swapped) | `value.cmpxchgStrong(old, new, .seq_cst, .seq_cst) == null` |
//!
//! Nothing here allocates, but for a wait in `SpinLock.lock` on Windows,
//! which says what.

const aegis = @import("aegis");
const c = @import("c.zig");

/// A lock that spins instead of sleeping, for a section of a few
/// instructions. It needs no creation and no destruction: `.{}` is an open
/// lock, in static storage or in a struct. Keep it in place while in use.
///
/// It is not recursive: `lock` on the thread that holds it never returns.
/// It has no fairness and no owner. Prefer `mutex.Mutex` for anything
/// longer.
pub const SpinLock = struct {
    /// SDL's lock: 0 open, 1 held.
    raw: c.atomic.SDL_SpinLock = 0,

    /// Takes the lock, waiting until it is open: SDL spins 32 times and then
    /// gives up its time slice between tries, for ever. Reads and writes
    /// after it stay after it.
    ///
    /// On Windows, giving up the time slice is one of SDL's sleeps, and a
    /// thread's first one makes a timer SDL keeps with the thread, which
    /// allocates. So do not guard with this an allocator given to
    /// `memory.set`: a thread that waited would come back into it and wait
    /// for itself. A thread from `std.Thread.spawn` that waited owes a
    /// `thread.cleanupTls`. A loop on `tryLock` does neither.
    pub fn lock(self: *SpinLock) void {
        c.atomic.SDL_LockSpinlock(&self.raw);
    }

    /// Takes the lock if it is open, and returns whether it did. Reads and
    /// writes after a success stay after it.
    pub fn tryLock(self: *SpinLock) bool {
        return c.atomic.SDL_TryLockSpinlock(&self.raw);
    }

    /// Opens the lock. Reads and writes before it stay before it. Only the
    /// holder calls it: SDL does not know who that is. Opening a lock nobody
    /// holds stops the program in every build, since SDL would let it pass
    /// and hide a section that ran unlocked.
    pub fn unlock(self: *SpinLock) void {
        aegis.assert.invariant(
            // glint-ignore: A007 -- the lock is a plain C int that SDL's own functions write, so no Atomic can stand in for it
            @atomicLoad(c.atomic.SDL_SpinLock, &self.raw, .monotonic) != 0,
            "zplatform.atomic: SpinLock.unlock on a lock nobody holds",
        );
        c.atomic.SDL_UnlockSpinlock(&self.raw);
    }
};

/// A release barrier: no read or write before it moves past a write after
/// it, for every thread that sees that write and then passes
/// `memoryBarrierAcquire`. The write that publishes, and the read that sees
/// it, must be atomic themselves (`.monotonic` is enough).
///
/// Zig has no fence of its own. Where one atomic can carry the order,
/// `.release` and `.acquire` on it say the same and cost less.
pub fn memoryBarrierRelease() void {
    c.atomic.SDL_MemoryBarrierReleaseFunction();
}

/// An acquire barrier: no read or write after it moves before a read that
/// came before it. The other half of `memoryBarrierRelease`.
pub fn memoryBarrierAcquire() void {
    c.atomic.SDL_MemoryBarrierAcquireFunction();
}
