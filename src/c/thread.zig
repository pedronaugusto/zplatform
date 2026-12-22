//! SDL_thread.h, SDL 3.4.22.
const builtin = @import("builtin");
const SDL_AtomicInt = @import("atomic.zig").SDL_AtomicInt;
const SDL_FunctionPointer = @import("stdinc.zig").SDL_FunctionPointer;
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_Thread = opaque {};
pub const SDL_ThreadID = u64;
pub const SDL_TLSID = SDL_AtomicInt;

pub const SDL_ThreadPriority = CEnum;
pub const SDL_THREAD_PRIORITY_LOW: SDL_ThreadPriority = 0;
pub const SDL_THREAD_PRIORITY_NORMAL: SDL_ThreadPriority = 1;
pub const SDL_THREAD_PRIORITY_HIGH: SDL_ThreadPriority = 2;
pub const SDL_THREAD_PRIORITY_TIME_CRITICAL: SDL_ThreadPriority = 3;

pub const SDL_ThreadState = CEnum;
pub const SDL_THREAD_UNKNOWN: SDL_ThreadState = 0;
pub const SDL_THREAD_ALIVE: SDL_ThreadState = 1;
pub const SDL_THREAD_DETACHED: SDL_ThreadState = 2;
pub const SDL_THREAD_COMPLETE: SDL_ThreadState = 3;

pub const SDL_ThreadFunction = ?*const fn (data: ?*anyopaque) callconv(.c) c_int;

pub extern fn SDL_CreateThreadRuntime(@"fn": SDL_ThreadFunction, name: ?[*:0]const u8, data: ?*anyopaque, pfnBeginThread: SDL_FunctionPointer, pfnEndThread: SDL_FunctionPointer) ?*SDL_Thread;
pub extern fn SDL_CreateThreadWithPropertiesRuntime(props: SDL_PropertiesID, pfnBeginThread: SDL_FunctionPointer, pfnEndThread: SDL_FunctionPointer) ?*SDL_Thread;

// SDL_BeginThreadFunction and SDL_EndThreadFunction, which C passes to the
// `Runtime` functions: on Windows the C runtime's `_beginthreadex` and
// `_endthreadex`; NULL elsewhere. MinGW's <process.h> declares them
// dllimport, so C passes the address it reads from `__imp__beginthreadex`.
// On the msvc ABI Zig links the C runtime statically, and the two are plain
// symbols of the program.
const from_dll = builtin.target.abi != .msvc;
const _beginthreadex = fn (_Security: ?*anyopaque, _StackSize: c_uint, _StartAddress: ?*const fn (?*anyopaque) callconv(.winapi) c_uint, _ArgList: ?*anyopaque, _InitFlag: c_uint, _ThrdAddr: ?*c_uint) callconv(.c) usize;
const _endthreadex = fn (_Retval: c_uint) callconv(.c) void;

inline fn SDL_BeginThreadFunction() SDL_FunctionPointer {
    return if (builtin.target.os.tag == .windows) @ptrCast(@extern(*const _beginthreadex, .{ .name = "_beginthreadex", .is_dll_import = from_dll })) else null;
}

inline fn SDL_EndThreadFunction() SDL_FunctionPointer {
    return if (builtin.target.os.tag == .windows) @ptrCast(@extern(*const _endthreadex, .{ .name = "_endthreadex", .is_dll_import = from_dll })) else null;
}

pub inline fn SDL_CreateThread(@"fn": SDL_ThreadFunction, name: ?[*:0]const u8, data: ?*anyopaque) ?*SDL_Thread {
    return SDL_CreateThreadRuntime(@"fn", name, data, SDL_BeginThreadFunction(), SDL_EndThreadFunction());
}

pub inline fn SDL_CreateThreadWithProperties(props: SDL_PropertiesID) ?*SDL_Thread {
    return SDL_CreateThreadWithPropertiesRuntime(props, SDL_BeginThreadFunction(), SDL_EndThreadFunction());
}

pub const SDL_PROP_THREAD_CREATE_ENTRY_FUNCTION_POINTER = "SDL.thread.create.entry_function";
pub const SDL_PROP_THREAD_CREATE_NAME_STRING = "SDL.thread.create.name";
pub const SDL_PROP_THREAD_CREATE_USERDATA_POINTER = "SDL.thread.create.userdata";
pub const SDL_PROP_THREAD_CREATE_STACKSIZE_NUMBER = "SDL.thread.create.stacksize";

pub extern fn SDL_GetThreadName(thread: ?*SDL_Thread) ?[*:0]const u8;
pub extern fn SDL_GetCurrentThreadID() SDL_ThreadID;
pub extern fn SDL_GetThreadID(thread: ?*SDL_Thread) SDL_ThreadID;
pub extern fn SDL_SetCurrentThreadPriority(priority: SDL_ThreadPriority) bool;
pub extern fn SDL_WaitThread(thread: ?*SDL_Thread, status: ?*c_int) void;
pub extern fn SDL_GetThreadState(thread: ?*SDL_Thread) SDL_ThreadState;
pub extern fn SDL_DetachThread(thread: ?*SDL_Thread) void;
pub extern fn SDL_GetTLS(id: ?*SDL_TLSID) ?*anyopaque;

pub const SDL_TLSDestructorCallback = ?*const fn (value: ?*anyopaque) callconv(.c) void;

pub extern fn SDL_SetTLS(id: ?*SDL_TLSID, value: ?*const anyopaque, destructor: SDL_TLSDestructorCallback) bool;
pub extern fn SDL_CleanupTLS() void;
