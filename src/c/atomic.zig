//! SDL_atomic.h, SDL 3.4.22.
const std = @import("std");

pub const SDL_SpinLock = c_int;

pub extern fn SDL_TryLockSpinlock(lock: ?*SDL_SpinLock) bool;
pub extern fn SDL_LockSpinlock(lock: ?*SDL_SpinLock) void;
pub extern fn SDL_UnlockSpinlock(lock: ?*SDL_SpinLock) void;

/// A compiler barrier: no memory access moves across it at compile time.
pub inline fn SDL_CompilerBarrier() void {
    asm volatile ("" ::: .{ .memory = true });
}

pub extern fn SDL_MemoryBarrierReleaseFunction() void;
pub extern fn SDL_MemoryBarrierAcquireFunction() void;

/// SDL's header inlines a release fence; Zig has no fence builtin, so this
/// calls the function SDL exports for the same barrier.
pub inline fn SDL_MemoryBarrierRelease() void {
    SDL_MemoryBarrierReleaseFunction();
}

/// SDL's header inlines an acquire fence; Zig has no fence builtin, so this
/// calls the function SDL exports for the same barrier.
pub inline fn SDL_MemoryBarrierAcquire() void {
    SDL_MemoryBarrierAcquireFunction();
}

pub inline fn SDL_CPUPauseInstruction() void {
    std.atomic.spinLoopHint();
}

pub const SDL_AtomicInt = extern struct {
    value: c_int,
};

pub extern fn SDL_CompareAndSwapAtomicInt(a: ?*SDL_AtomicInt, oldval: c_int, newval: c_int) bool;
pub extern fn SDL_SetAtomicInt(a: ?*SDL_AtomicInt, v: c_int) c_int;
pub extern fn SDL_GetAtomicInt(a: ?*SDL_AtomicInt) c_int;
pub extern fn SDL_AddAtomicInt(a: ?*SDL_AtomicInt, v: c_int) c_int;

pub inline fn SDL_AtomicIncRef(a: ?*SDL_AtomicInt) c_int {
    return SDL_AddAtomicInt(a, 1);
}

pub inline fn SDL_AtomicDecRef(a: ?*SDL_AtomicInt) bool {
    return SDL_AddAtomicInt(a, -1) == 1;
}

pub const SDL_AtomicU32 = extern struct {
    value: u32,
};

pub extern fn SDL_CompareAndSwapAtomicU32(a: ?*SDL_AtomicU32, oldval: u32, newval: u32) bool;
pub extern fn SDL_SetAtomicU32(a: ?*SDL_AtomicU32, v: u32) u32;
pub extern fn SDL_GetAtomicU32(a: ?*SDL_AtomicU32) u32;
pub extern fn SDL_AddAtomicU32(a: ?*SDL_AtomicU32, v: c_int) u32;
pub extern fn SDL_CompareAndSwapAtomicPointer(a: ?*?*anyopaque, oldval: ?*anyopaque, newval: ?*anyopaque) bool;
pub extern fn SDL_SetAtomicPointer(a: ?*?*anyopaque, v: ?*anyopaque) ?*anyopaque;
pub extern fn SDL_GetAtomicPointer(a: ?*?*anyopaque) ?*anyopaque;
