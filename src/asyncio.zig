//! Asynchronous file I/O (`SDL_asyncio.h`): reads, writes and closes that
//! run while the program goes on, and whole files loaded the same way.
//!
//!     const queue = try asyncio.Queue.create();
//!     defer queue.destroy();
//!     try queue.loadFile("level.dat", null);
//!
//!     // Once a frame:
//!     while (queue.getResult()) |outcome| switch (outcome.task) {
//!         .load => |file| {
//!             defer file.data.deinit();
//!             if (outcome.result == .complete) use(file.data.items);
//!         },
//!         .read, .write, .close => {},
//!     };
//!
//! A `Queue` runs tasks and hands back what became of them; a `File` is
//! opened on one queue, and all its tasks go there. Each task that starts
//! gives exactly one `Outcome`, collected with `Queue.getResult` or
//! `Queue.waitResult`, or dropped by `Queue.destroy`.
//!
//! **Buffers.** SDL copies nothing. The slice given to `File.read` or
//! `File.write` is used by another thread, or by the system, until that
//! task's outcome has been collected or the queue's `destroy` has returned:
//! keep it alive, keep a read's untouched and a write's unchanged until
//! then. A slice of the calling function's stack is a use after return
//! unless the function waits. Closing the file does not shorten this, and
//! nothing cancels a task. A call that returns an error kept nothing.
//!
//! **Order.** Tasks run in no order, on one file too. The thread pool below
//! starts the newest first, and hands out the newest result first. Wait for
//! a write's outcome before reading what it wrote or writing over it. Only a
//! close is ordered: it runs after every other task of its file.
//!
//! **Saving.** A write that is `.complete` may not be in the file yet. On
//! Linux and macOS the C library holds its bytes until the file's next task
//! moves them out, so a full disk can fail that task, a read among them,
//! and leave the write's own outcome and the close's `.complete`. A file is
//! saved when every outcome of its tasks is `.complete`, the close's
//! included.
//!
//! **Closing.** `File.close` is a task too, and the `File` is dead from the
//! call. It runs only once the outcomes of the file's other tasks have been
//! collected, not just reached: a program that stops collecting never closes
//! its files.
//!
//! **Quitting.** Destroy every queue before `zplatform.quit`. SDL stops the
//! threads that run the tasks there: a task not begun ends as `.canceled`,
//! and a close still waiting for its file's outcomes never runs, so a later
//! `Queue.destroy` waits for it for ever.
//!
//! **Backends.** zplatform's SDL runs the tasks on a pool of up to 8 threads
//! on every system (UPSTREAM.md says why its `io_uring` and Windows IoRing
//! backends are not built). A file's tasks run one at a time there; open the
//! file twice to read two parts at once.
//!
//! Any thread may call every function here, and several may collect from one
//! queue: each outcome goes to one of them. Two exceptions, both a file's:
//! `File.getSize`, and `File.close`, during and after which no other thread
//! may use the file.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const main_thread = @import("main_thread.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const span = @import("span.zig");

const Error = err.Error;

/// What `Queue.create` fails with: SDL's failure, and `error.MainNotReady`
/// before SDL knows its main thread.
pub const CreateError = Error || err.MainNotReady;

/// How a task ended, as SDL's `SDL_AsyncIOResult`.
///
/// SDL's constants for the types of tasks share the prefix
/// (`SDL_ASYNCIO_TASK_*`) and name no result; `Task` holds them.
pub const Result = enum(c.asyncio.SDL_AsyncIOResult) {
    /// The task did its work. A read may still have transferred fewer bytes
    /// than asked: the file ended.
    complete = c.asyncio.SDL_ASYNCIO_COMPLETE,
    /// The task failed. SDL keeps no reason: the message was set on the
    /// thread that ran the task, so `lastError` has nothing for it.
    failure = c.asyncio.SDL_ASYNCIO_FAILURE,
    /// SDL quit before the task began.
    canceled = c.asyncio.SDL_ASYNCIO_CANCELED,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.asyncio.SDL_AsyncIOResult;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_ASYNCIO_";
    /// SDL's constants with the prefix that name a task's type, not a
    /// result.
    pub const raw_omitted = .{ "SDL_ASYNCIO_TASK_READ", "SDL_ASYNCIO_TASK_WRITE", "SDL_ASYNCIO_TASK_CLOSE" };
};

/// How `Queue.open` opens a file. SDL takes these four and no other: there
/// is no append, since each task names its offset, and no "b", since every
/// file is binary.
pub const Mode = struct {
    /// SDL's string for the mode.
    string: [:0]const u8,

    /// For reading only. The file must exist. SDL's "r".
    pub const read: Mode = .{ .string = "r" };
    /// For writing only. The file is created, or emptied. SDL's "w".
    pub const write: Mode = .{ .string = "w" };
    /// For reading and writing. The file must exist. SDL's "r+".
    pub const update: Mode = .{ .string = "r+" };
    /// For reading and writing. The file is created, or emptied. SDL's
    /// "w+".
    pub const create: Mode = .{ .string = "w+" };
};

/// A read that ended.
pub const Read = struct {
    /// SDL's file, as `File.handle` held it, to tell files apart. It is no
    /// `File`, because the file may be closed by now: start the next task on
    /// the `File` that `Queue.open` gave.
    handle: *c.asyncio.SDL_AsyncIO,
    /// The caller's buffer, which is the caller's again. All of it that SDL
    /// was asked to fill (`File.read` may ask for less than it was given).
    buffer: []u8,
    /// Where in the file the read began.
    offset: u64,
    /// How many bytes were read.
    transferred: usize,

    /// The part of `buffer` that was read. What is after it is not the
    /// file's.
    pub fn data(self: Read) []u8 {
        return self.buffer[0..self.transferred];
    }
};

/// A write that ended.
pub const Write = struct {
    /// SDL's file, as `Read.handle`.
    handle: *c.asyncio.SDL_AsyncIO,
    /// The caller's bytes, which are the caller's again.
    data: []const u8,
    /// Where in the file the write began.
    offset: u64,
    /// How many bytes were written. A write that wrote fewer than it was
    /// given is a `.failure`.
    transferred: usize,
};

/// A file `Queue.loadFile` loaded.
pub const Load = struct {
    /// What was read, with a 0 after it. **The caller's to free, with
    /// `data.deinit`, whatever the result**: SDL allocates it before the
    /// read, so a failed load holds memory too, and an empty slice.
    data: ownership.Owned([:0]u8),
    /// The file's size when the load began. `data` is shorter when the file
    /// shrank meanwhile.
    size: u64,
};

/// What a task was, and what it hands back.
pub const Task = union(enum) {
    /// `File.read`.
    read: Read,
    /// `File.write`.
    write: Write,
    /// `File.close`. The file is gone, so nothing names it here: tell
    /// closes apart by their `userdata`. A write's data may fail to reach
    /// the file only now, so check the result of a file written to (the
    /// file's doc comment, "Saving").
    close,
    /// `Queue.loadFile`. The caller frees its data.
    load: Load,
};

/// What became of one task.
pub const Outcome = struct {
    /// The task, with its buffers.
    task: Task,
    /// How it ended.
    result: Result,
    /// The pointer given when the task was started.
    userdata: ?*anyopaque,

    /// `userdata` as `Context`, the pointer type the caller gave when it
    /// started the task (`*Request`), or null for null.
    pub fn context(self: Outcome, comptime Context: type) ?Context {
        return if (self.userdata) |pointer| callback.contextOf(Context, pointer) else null;
    }

    /// SDL's `raw`, just collected.
    fn fromRaw(raw: c.asyncio.SDL_AsyncIOOutcome) Outcome {
        return .{
            .task = taskOf(raw),
            .result = std.enums.fromInt(Result, raw.result) orelse
                aegis.assert.never("zplatform.asyncio: SDL reported a result it does not name"),
            .userdata = raw.userdata,
        };
    }
};

fn taskOf(raw: c.asyncio.SDL_AsyncIOOutcome) Task {
    // The close's file is freed by now, so its pointer goes no further.
    if (raw.type == c.asyncio.SDL_ASYNCIO_TASK_CLOSE) return .close;
    const buffer = raw.buffer orelse aegis.assert.never("zplatform.asyncio: SDL reported a read or a write with no buffer");
    const requested = fits(raw.bytes_requested);
    const transferred = fits(raw.bytes_transferred);
    // SDL names no file for a load, whose file it closes itself.
    const handle = raw.asyncio orelse {
        // SDL puts its 0 after the bytes it asked for. A shorter read leaves
        // what lies between unset, so the 0 goes after what was read.
        const block = ownership.writableBytes(buffer, requested + 1);
        block[transferred] = 0;
        return .{ .load = .{ .data = .adopt(block[0..transferred :0]), .size = raw.bytes_requested } };
    };
    const bytes = ownership.writableBytes(buffer, requested);
    if (raw.type == c.asyncio.SDL_ASYNCIO_TASK_WRITE)
        return .{ .write = .{ .handle = handle, .data = bytes, .offset = raw.offset, .transferred = transferred } };
    return .{ .read = .{ .handle = handle, .buffer = bytes, .offset = raw.offset, .transferred = transferred } };
}

/// SDL's count of a buffer in memory, as Zig's.
fn fits(size: u64) usize {
    return aegis.int.cast(usize, size) catch
        aegis.assert.never("zplatform.asyncio: SDL counted more bytes than memory holds");
}

/// A queue of tasks and their outcomes, as SDL's `SDL_AsyncIOQueue`. A
/// program needs one, or one for each part that collects its own; one per
/// task is a waste.
pub const Queue = opaque {
    /// SDL's type, which a `*Queue` is a pointer to.
    pub const Raw = c.asyncio.SDL_AsyncIOQueue;

    /// The queue SDL's pointer stands for.
    pub fn fromRaw(raw: *c.asyncio.SDL_AsyncIOQueue) *Queue {
        return mirror.cast(*Queue, raw);
    }

    /// The queue SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.asyncio.SDL_AsyncIOQueue) ?*Queue {
        return if (raw) |queue| fromRaw(queue) else null;
    }

    /// SDL's pointer for the queue.
    pub fn toRaw(self: *Queue) *c.asyncio.SDL_AsyncIOQueue {
        return mirror.cast(*c.asyncio.SDL_AsyncIOQueue, self);
    }

    /// A new queue, with no tasks. The first one starts the thread pool,
    /// with one thread that stays until `zplatform.quit`.
    /// Destroy it with `destroy`, before `zplatform.quit`.
    ///
    /// Call `zplatform.init` on the program's main thread first, or
    /// `app.setMainReady` where SDL is not to start. Until one of them has
    /// run this fails with `error.MainNotReady`, on every thread, as
    /// `thread.create` does and for its reason.
    pub fn create() CreateError!*Queue {
        if (!try main_thread.isRecorded()) return error.MainNotReady;
        return .fromRaw(try err.nonNull(c.asyncio.SDL_CreateAsyncIOQueue()));
    }

    /// Waits for every task of the queue to end, then frees the queue. It
    /// cancels nothing: reads and writes begun are done when this returns,
    /// closes asked for are made, and every buffer is the caller's again.
    /// Their outcomes are dropped, failures too, and the data of loads not
    /// collected is freed.
    ///
    /// Close the queue's files first: one still open stays open, with no
    /// queue to close it on. No other thread may use the queue from this
    /// call on, and none may be inside `waitResult`: wake it with `signal`,
    /// and join it. After `zplatform.quit` this may never return (the file's doc
    /// comment).
    pub fn destroy(self: *Queue) void {
        c.asyncio.SDL_DestroyAsyncIOQueue(self.toRaw());
    }

    /// Opens the file at `path`, whose tasks all go to this queue. The
    /// opening itself is not asynchronous. Close it with `File.close`. Fails
    /// for a file that cannot be opened in `mode`, a directory among them.
    ///
    /// SDL lets each task of a file name a queue of its own, and then frees
    /// a queue that a file's close still waits to join, if it is destroyed
    /// first (UPSTREAM.md). One queue for each file cannot reach that.
    pub fn open(self: *Queue, path: [:0]const u8, mode: Mode) Error!File {
        return .fromRaw(try err.nonNull(c.asyncio.SDL_AsyncIOFromFile(path.ptr, mode.string.ptr)), self);
    }

    /// Starts loading the whole file at `path`, into memory SDL allocates.
    /// The outcome is a `.load`, whose data the caller frees. `userdata`
    /// comes back in it. The file is opened, and its size read, before this
    /// returns: a missing file fails here.
    ///
    /// SDL closes the file with a task of its own, whose outcome it keeps to
    /// itself: `getResult` and `waitResult` return null once for it.
    ///
    /// On Windows read a file of 4 GiB or more in parts instead: SDL reads
    /// its size modulo 4 GiB, so a load comes back short, even `.complete`,
    /// and one of SDL's assertions stops a Debug build of it.
    pub fn loadFile(self: *Queue, path: [:0]const u8, userdata: ?*anyopaque) Error!void {
        return err.ok(c.asyncio.SDL_LoadFileAsync(path.ptr, self.toRaw(), userdata));
    }

    /// The outcome of a task that has ended, or null for none, without
    /// waiting. With none ready it allocates nothing. Collecting the last
    /// outcome before a file's close, `loadFile`'s own included, queues that
    /// close, which may start one of the pool's threads, and SDL allocates
    /// for a thread.
    ///
    /// Null means none this time, not that none is ready: the close of a
    /// loaded file reads as null too, with other outcomes behind it. A loop
    /// that polls every frame picks them up on the next.
    pub fn getResult(self: *Queue) ?Outcome {
        var raw: c.asyncio.SDL_AsyncIOOutcome = undefined;
        if (!c.asyncio.SDL_GetAsyncIOResult(self.toRaw(), &raw)) return null;
        return .fromRaw(raw);
    }

    /// The outcome of a task that has ended, waiting up to `timeout` for
    /// one. With `.none` it waits without a limit, and with zero or less it
    /// does not wait.
    ///
    /// Null means none this time, whatever `timeout` was: the time passed,
    /// `signal` woke the thread, another thread took the outcome, or SDL
    /// closed a loaded file. So count the tasks started, and wait again
    /// until as many outcomes have come. With no task under way and `.none`,
    /// only `signal` ends the wait.
    ///
    /// `io` is read for a deadline only. The wait is not a cancellation
    /// point: cancelling the task does not end it. A wait longer than 24.8
    /// days, the most SDL's `Sint32` of milliseconds holds, returns early, as
    /// a timeout.
    pub fn waitResult(self: *Queue, io: std.Io, timeout: std.Io.Timeout) ?Outcome {
        var raw: c.asyncio.SDL_AsyncIOOutcome = undefined;
        if (!c.asyncio.SDL_WaitAsyncIOResult(self.toRaw(), &raw, span.waitMs(io, timeout))) return null;
        return .fromRaw(raw);
    }

    /// Wakes every thread waiting in `waitResult`, which returns null there.
    ///
    /// It is not remembered: a thread about to wait is not woken. To stop a
    /// thread that waits in a loop, set a flag it reads and give its waits a
    /// timeout, or call this until the thread has gone.
    pub fn signal(self: *Queue) void {
        c.asyncio.SDL_SignalAsyncIOQueue(self.toRaw());
    }
};

/// An open file, as SDL's `SDL_AsyncIO`, and the queue its tasks go to.
///
/// `close` ends it, and takes the `File` by pointer to mark it so: every
/// call on it after that stops the program, in every build. SDL would refuse
/// a new task on a closing file, but not a size (which `read` asks for on
/// Windows), and would take it from a stream that one of its threads may
/// have freed. The mark is this value's: a copy made before `close` does
/// not have it, so keep one `File` and pass a pointer to it.
pub const File = struct {
    /// SDL's file, or null once `close` has succeeded.
    handle: ?*c.asyncio.SDL_AsyncIO,
    /// The queue every task of the file goes to. It must outlive the file.
    queue: *Queue,

    /// The file SDL's pointer stands for, with its tasks going to `queue`.
    /// A file with tasks on another queue must not be closed on this one
    /// before their outcomes are collected (`Queue.open`).
    pub fn fromRaw(raw: *c.asyncio.SDL_AsyncIO, queue: *Queue) File {
        return .{ .handle = raw, .queue = queue };
    }

    /// SDL's file, for one more call on it.
    fn live(self: File) *c.asyncio.SDL_AsyncIO {
        return self.handle orelse aegis.assert.never("zplatform.asyncio: a File was used after its close");
    }

    /// The file's size in bytes, asked of the system before this returns.
    ///
    /// **Call it only with none of the file's tasks under way, and from one
    /// thread at a time.** On Linux and macOS SDL measures a file by moving
    /// its position to the end and back, which a running task shares and SDL does not guard: the task
    /// may then read or write at the wrong place, and report success. Two
    /// calls at once move it for each other, and may return a wrong size.
    pub fn getSize(self: File) Error!u64 {
        return sizeOf(self.live());
    }

    /// Starts reading from `offset` in the file into `buffer`, which must
    /// stay valid and untouched until the outcome is collected (the file's
    /// doc comment). The outcome is a `.read`; `userdata` comes back in it.
    /// SDL allocates a small record for each task.
    ///
    /// The read stops at the end of the file, and is still `.complete`: use
    /// `Read.data`, not the whole buffer. A failure to read is in the
    /// outcome; an error here means the task did not start.
    ///
    /// On Linux and macOS a file that has failed one read keeps that mark
    /// in the C library: a later read that stops at the end of the file is
    /// then a `.failure` too, with the bytes there were in `Read.data`.
    ///
    /// On Windows a read is first cut to the file's size, so the outcome's
    /// `buffer` may be shorter than the one given: SDL would report one that
    /// crosses the end as a failure (UPSTREAM.md). One of 4 GiB or more fails
    /// there with `error.TooLong`: SDL would read its size modulo 4 GiB. And a
    /// read at or past the end is cut to nothing, which is `.complete` even
    /// on a file opened with `.write`, where other systems fail it.
    pub fn read(self: File, buffer: []u8, offset: u64, userdata: ?*anyopaque) (Error || err.TooLong)!void {
        const handle = self.live();
        var len: u64 = buffer.len;
        if (builtin.target.os.tag == .windows) {
            // SDL has a true size call on Windows, which moves nothing.
            const size = try sizeOf(handle);
            len = @min(len, size -| offset);
            if (len > windows_transfer_max) return error.TooLong;
        }
        return err.ok(c.asyncio.SDL_ReadAsyncIO(handle, buffer.ptr, offset, len, self.queue.toRaw(), userdata));
    }

    /// Starts writing `data` at `offset` in the file. `data` must stay valid
    /// and unchanged until the outcome is collected (the file's doc
    /// comment). The outcome is a `.write`; `userdata` comes back in it. SDL
    /// allocates a small record for each task.
    ///
    /// A failure to write may be in this outcome, in that of any later task
    /// of the file, or in the close's, and in one of them only: the data is
    /// saved when all are `.complete` (the file's doc comment, "Saving"). An
    /// error here means the task did not start. On Windows `data` of 4 GiB
    /// or more fails with `error.TooLong`: SDL would write its size modulo
    /// 4 GiB.
    pub fn write(self: File, data: []const u8, offset: u64, userdata: ?*anyopaque) (Error || err.TooLong)!void {
        const handle = self.live();
        if (builtin.target.os.tag == .windows and data.len > windows_transfer_max) return error.TooLong;
        return err.ok(c.asyncio.SDL_WriteAsyncIO(handle, ownership.readOnly(data), offset, data.len, self.queue.toRaw(), userdata));
    }

    /// Starts closing the file, after its other tasks. The outcome is a
    /// `.close`; `userdata` comes back in it. `flush` has the data written
    /// to the disk itself before the task ends, which takes longer and is
    /// what a saved game wants; without it, a power cut may lose what was
    /// written. Pass it only for a file open to writing: Windows refuses to
    /// flush another, which makes the outcome a `.failure`.
    ///
    /// The file is dead once this succeeds, whatever the outcome, and
    /// `handle` is null: another call on it, a second close too, stops the
    /// program. When this fails the file is still open, and may be closed
    /// again. No other thread may be in a call on the file.
    pub fn close(self: *File, flush: bool, userdata: ?*anyopaque) Error!void {
        try err.ok(c.asyncio.SDL_CloseAsyncIO(self.live(), flush, self.queue.toRaw(), userdata));
        self.handle = null;
    }
};

/// The most bytes one `ReadFile` or `WriteFile` moves. SDL casts a task's
/// size to it unchecked (`src/io/SDL_iostream.c:248`, `:296`).
const windows_transfer_max = std.math.maxInt(u32);

fn sizeOf(handle: *c.asyncio.SDL_AsyncIO) Error!u64 {
    return aegis.int.cast(u64, c.asyncio.SDL_GetAsyncIOSize(handle)) catch return error.SdlFailed;
}
