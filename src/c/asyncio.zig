//! SDL_asyncio.h, SDL 3.4.22.

const CEnum = @import("enum.zig").CEnum;

pub const SDL_AsyncIO = opaque {};

pub const SDL_AsyncIOTaskType = CEnum;
pub const SDL_ASYNCIO_TASK_READ: SDL_AsyncIOTaskType = 0;
pub const SDL_ASYNCIO_TASK_WRITE: SDL_AsyncIOTaskType = 1;
pub const SDL_ASYNCIO_TASK_CLOSE: SDL_AsyncIOTaskType = 2;

pub const SDL_AsyncIOResult = CEnum;
pub const SDL_ASYNCIO_COMPLETE: SDL_AsyncIOResult = 0;
pub const SDL_ASYNCIO_FAILURE: SDL_AsyncIOResult = 1;
pub const SDL_ASYNCIO_CANCELED: SDL_AsyncIOResult = 2;

pub const SDL_AsyncIOOutcome = extern struct {
    asyncio: ?*SDL_AsyncIO,
    type: SDL_AsyncIOTaskType,
    result: SDL_AsyncIOResult,
    buffer: ?*anyopaque,
    offset: u64,
    bytes_requested: u64,
    bytes_transferred: u64,
    userdata: ?*anyopaque,
};

pub const SDL_AsyncIOQueue = opaque {};

pub extern fn SDL_AsyncIOFromFile(file: ?[*:0]const u8, mode: ?[*:0]const u8) ?*SDL_AsyncIO;
pub extern fn SDL_GetAsyncIOSize(asyncio: ?*SDL_AsyncIO) i64;
pub extern fn SDL_ReadAsyncIO(asyncio: ?*SDL_AsyncIO, ptr: ?*anyopaque, offset: u64, size: u64, queue: ?*SDL_AsyncIOQueue, userdata: ?*anyopaque) bool;
pub extern fn SDL_WriteAsyncIO(asyncio: ?*SDL_AsyncIO, ptr: ?*anyopaque, offset: u64, size: u64, queue: ?*SDL_AsyncIOQueue, userdata: ?*anyopaque) bool;
pub extern fn SDL_CloseAsyncIO(asyncio: ?*SDL_AsyncIO, flush: bool, queue: ?*SDL_AsyncIOQueue, userdata: ?*anyopaque) bool;
pub extern fn SDL_CreateAsyncIOQueue() ?*SDL_AsyncIOQueue;
pub extern fn SDL_DestroyAsyncIOQueue(queue: ?*SDL_AsyncIOQueue) void;
pub extern fn SDL_GetAsyncIOResult(queue: ?*SDL_AsyncIOQueue, outcome: ?*SDL_AsyncIOOutcome) bool;
pub extern fn SDL_WaitAsyncIOResult(queue: ?*SDL_AsyncIOQueue, outcome: ?*SDL_AsyncIOOutcome, timeoutMS: i32) bool;
pub extern fn SDL_SignalAsyncIOQueue(queue: ?*SDL_AsyncIOQueue) void;
pub extern fn SDL_LoadFileAsync(file: ?[*:0]const u8, queue: ?*SDL_AsyncIOQueue, userdata: ?*anyopaque) bool;
