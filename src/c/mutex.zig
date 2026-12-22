//! SDL_mutex.h, SDL 3.4.22. The thread-safety annotation macros
//! (`SDL_CAPABILITY`, `SDL_ACQUIRE`, ...) are clang attributes, not API.
const SDL_AtomicInt = @import("atomic.zig").SDL_AtomicInt;
const SDL_ThreadID = @import("thread.zig").SDL_ThreadID;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_Mutex = opaque {};

pub extern fn SDL_CreateMutex() ?*SDL_Mutex;
pub extern fn SDL_LockMutex(mutex: ?*SDL_Mutex) void;
pub extern fn SDL_TryLockMutex(mutex: ?*SDL_Mutex) bool;
pub extern fn SDL_UnlockMutex(mutex: ?*SDL_Mutex) void;
pub extern fn SDL_DestroyMutex(mutex: ?*SDL_Mutex) void;

pub const SDL_RWLock = opaque {};

pub extern fn SDL_CreateRWLock() ?*SDL_RWLock;
pub extern fn SDL_LockRWLockForReading(rwlock: ?*SDL_RWLock) void;
pub extern fn SDL_LockRWLockForWriting(rwlock: ?*SDL_RWLock) void;
pub extern fn SDL_TryLockRWLockForReading(rwlock: ?*SDL_RWLock) bool;
pub extern fn SDL_TryLockRWLockForWriting(rwlock: ?*SDL_RWLock) bool;
pub extern fn SDL_UnlockRWLock(rwlock: ?*SDL_RWLock) void;
pub extern fn SDL_DestroyRWLock(rwlock: ?*SDL_RWLock) void;

pub const SDL_Semaphore = opaque {};

pub extern fn SDL_CreateSemaphore(initial_value: u32) ?*SDL_Semaphore;
pub extern fn SDL_DestroySemaphore(sem: ?*SDL_Semaphore) void;
pub extern fn SDL_WaitSemaphore(sem: ?*SDL_Semaphore) void;
pub extern fn SDL_TryWaitSemaphore(sem: ?*SDL_Semaphore) bool;
pub extern fn SDL_WaitSemaphoreTimeout(sem: ?*SDL_Semaphore, timeoutMS: i32) bool;
pub extern fn SDL_SignalSemaphore(sem: ?*SDL_Semaphore) void;
pub extern fn SDL_GetSemaphoreValue(sem: ?*SDL_Semaphore) u32;

pub const SDL_Condition = opaque {};

pub extern fn SDL_CreateCondition() ?*SDL_Condition;
pub extern fn SDL_DestroyCondition(cond: ?*SDL_Condition) void;
pub extern fn SDL_SignalCondition(cond: ?*SDL_Condition) void;
pub extern fn SDL_BroadcastCondition(cond: ?*SDL_Condition) void;
pub extern fn SDL_WaitCondition(cond: ?*SDL_Condition, mutex: ?*SDL_Mutex) void;
pub extern fn SDL_WaitConditionTimeout(cond: ?*SDL_Condition, mutex: ?*SDL_Mutex, timeoutMS: i32) bool;

pub const SDL_InitStatus = CEnum;
pub const SDL_INIT_STATUS_UNINITIALIZED: SDL_InitStatus = 0;
pub const SDL_INIT_STATUS_INITIALIZING: SDL_InitStatus = 1;
pub const SDL_INIT_STATUS_INITIALIZED: SDL_InitStatus = 2;
pub const SDL_INIT_STATUS_UNINITIALIZING: SDL_InitStatus = 3;

pub const SDL_InitState = extern struct {
    status: SDL_AtomicInt,
    thread: SDL_ThreadID,
    reserved: ?*anyopaque,
};

pub extern fn SDL_ShouldInit(state: ?*SDL_InitState) bool;
pub extern fn SDL_ShouldQuit(state: ?*SDL_InitState) bool;
pub extern fn SDL_SetInitialized(state: ?*SDL_InitState, initialized: bool) void;
