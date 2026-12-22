//! Threads SDL starts and tracks, and storage of each thread's own
//! (`SDL_thread.h`).
//!
//! A thread from `create` differs from one from `std.Thread.spawn` in what
//! SDL does for it: it keeps its name and state, and when the thread's
//! function returns it frees the thread's storage in SDL, running the
//! cleanup of each `Tls` value. SDL's own per-thread memory lives in the
//! same storage: its error message, the names and paths it has handed out,
//! the text of events. On any other thread that calls SDL, nothing frees
//! that memory until the thread calls `cleanupTls`.
//!
//! Every function here may be called on any thread. `create` needs SDL to
//! know its main thread first, which `zplatform.init` or `app.setMainReady` tells
//! it.

const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const main_thread = @import("main_thread.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const Properties = @import("properties.zig").Properties;

const Error = err.Error;

/// What `create` fails with: SDL's failure, and `error.MainNotReady` before
/// SDL knows its main thread.
pub const CreateError = Error || err.MainNotReady;

/// A thread's ID, as the system has it: `pthread_self` where there are
/// pthreads, the thread's number on Windows. It is not `std.Thread.Id`,
/// which is another number on Linux and macOS. The system may give an ended
/// thread's ID to a new one.
pub const ThreadId = enum(c.thread.SDL_ThreadID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.thread.SDL_ThreadID;
};

/// How much of the processor a thread is given beside others.
pub const Priority = enum(c.thread.SDL_ThreadPriority) {
    /// For work nobody waits on.
    low = c.thread.SDL_THREAD_PRIORITY_LOW,
    /// The system's default.
    normal = c.thread.SDL_THREAD_PRIORITY_NORMAL,
    /// Before `normal` threads. Often needs a privilege.
    high = c.thread.SDL_THREAD_PRIORITY_HIGH,
    /// For a deadline, such as feeding audio. Often needs a privilege.
    time_critical = c.thread.SDL_THREAD_PRIORITY_TIME_CRITICAL,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.thread.SDL_ThreadPriority;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_THREAD_PRIORITY_";
};

/// What a thread is doing, as `Thread.getState` reports it.
pub const State = enum(c.thread.SDL_ThreadState) {
    /// SDL has no such thread: it was waited for or detached, or SDL quit.
    /// See `Thread` for when SDL cannot tell.
    unknown = c.thread.SDL_THREAD_UNKNOWN,
    /// Its function is running, or is about to.
    alive = c.thread.SDL_THREAD_ALIVE,
    /// Being detached at this moment, by another thread. Once `detach` has
    /// returned the state is `unknown`.
    detached = c.thread.SDL_THREAD_DETACHED,
    /// Its function has returned, and `Thread.wait` will not block for long.
    complete = c.thread.SDL_THREAD_COMPLETE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.thread.SDL_ThreadState;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_THREAD_";
    /// SDL's constants with the prefix and no field here: the priorities,
    /// which are `Priority`'s.
    pub const raw_omitted = .{
        "SDL_THREAD_PRIORITY_LOW",
        "SDL_THREAD_PRIORITY_NORMAL",
        "SDL_THREAD_PRIORITY_HIGH",
        "SDL_THREAD_PRIORITY_TIME_CRITICAL",
    };
};

/// How `create` makes a thread.
pub const CreateOptions = struct {
    /// The thread's name, for debuggers and `Thread.getName`. SDL copies it.
    /// The system may show less of it: 15 bytes on Linux.
    name: ?[:0]const u8 = null,
    /// The stack's size in bytes, or null for the system's default, which
    /// differs widely between systems. Give a multiple of the page size.
    /// SDL says nothing when the system refuses the size, as pthreads do
    /// one below their minimum: the thread then has the default.
    stack_size: ?usize = null,
};

/// Starts a thread that calls `context.run()`, and returns its handle, which
/// `Thread.wait` or `Thread.detach` must end: a thread that gets neither
/// leaks. The thread may have run, or ended, before this returns.
///
/// `context` points to a value whose type has `pub fn run(self) c_int`. The
/// result is what `Thread.wait` returns. The context must stay valid until
/// `run` has returned: until `wait` returns, or, for a detached thread, for
/// as long as `run` uses it, so such a context owns itself or is static.
/// When this fails, `run` was not called and never will be, and SDL keeps
/// nothing of the context.
///
/// Call `zplatform.init` on the program's main thread before this, or
/// `app.setMainReady` where SDL is not to start. Until one of them has run
/// this fails with `error.MainNotReady`, on every thread: SDL would take the
/// calling thread for its main thread, for the life of the process, and
/// `zplatform.init` on the real one would then be off the main thread.
///
/// The thread starts with the signals an app handles on its main thread
/// blocked (`SIGINT`, `SIGTERM`, `SIGHUP` and others), where there are
/// signals. Fails with `error.TooLong` for a stack size the system's
/// integer cannot hold.
pub fn create(options: CreateOptions, context: anytype) CreateError!*Thread {
    const pair = callback.stored(c.thread.SDL_ThreadFunction, "run", context);
    // Windows takes an unsigned int, which SDL would cut the size to.
    const Size = if (builtin.target.os.tag == .windows) c_uint else i64;
    const stack_size: ?i64 = if (options.stack_size) |size| aegis.int.cast(Size, size) catch return error.TooLong else null;
    if (!try main_thread.isRecorded()) return error.MainNotReady;

    // Each property is checked. SDL_CreateThread sets the same ones and
    // ignores a failure, so when memory runs out it can start the thread
    // with a NULL context.
    const group = try Properties.create();
    // This sets no error, so SDL's message for a failure below survives it.
    defer group.destroy();
    // SDL takes the function as a void * property and casts it back.
    try group.set(.SDL_PROP_THREAD_CREATE_ENTRY_FUNCTION_POINTER, callback.view(anyopaque, pair.function));
    try group.setPointer(c.thread.SDL_PROP_THREAD_CREATE_USERDATA_POINTER, pair.userdata);
    if (options.name) |name| try group.set(.SDL_PROP_THREAD_CREATE_NAME_STRING, name);
    if (stack_size) |size| try group.set(.SDL_PROP_THREAD_CREATE_STACKSIZE_NUMBER, size);

    // C's macro hands SDL the C runtime's _beginthreadex and _endthreadex on
    // Windows, so that the runtime sets up and frees its own data for the
    // thread, and NULL elsewhere, where SDL refuses anything else.
    const raw = if (builtin.target.os.tag == .windows)
        c.thread.SDL_CreateThreadWithProperties(@backingInt(group))
    else
        c.thread.SDL_CreateThreadWithPropertiesRuntime(@backingInt(group), null, null);
    return .fromRaw(try err.nonNull(raw));
}

/// A thread SDL started, from `create`. The handle ends with `wait` or
/// `detach`, whichever is called, once, by one thread.
///
/// SDL looks a handle up before it uses it, so an ended one reads as unknown
/// and `wait` and `detach` stop the program for it. That is SDL's check, with
/// SDL's limits:
///
/// - `SDL_HINT_INVALID_PARAM_CHECKS` at "0" or "1", which the environment
///   can set as well, turns it off. Every call on an ended handle is then a
///   use after free.
/// - An ended handle whose address a later thread's record took reads as
///   that thread.
/// - SDL reports nothing when it has no memory to record a new thread. That
///   thread runs, and its handle reads as ended from the start.
pub const Thread = opaque {
    /// SDL's type, which a `*Thread` is a pointer to.
    pub const Raw = c.thread.SDL_Thread;

    /// The thread SDL's pointer stands for.
    pub fn fromRaw(raw: *c.thread.SDL_Thread) *Thread {
        return mirror.cast(*Thread, raw);
    }

    /// The thread SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.thread.SDL_Thread) ?*Thread {
        return if (raw) |thread| fromRaw(thread) else null;
    }

    /// SDL's pointer for the thread.
    pub fn toRaw(self: *Thread) *c.thread.SDL_Thread {
        return mirror.cast(*c.thread.SDL_Thread, self);
    }

    /// The name given to `create`, whole, or null when there was none, the
    /// handle has ended, or SDL has no memory for the copy.
    ///
    /// The string is a copy SDL keeps for the calling thread, valid until
    /// that thread ends or calls `cleanupTls`, or SDL quits. The first read
    /// of a name on a thread allocates it.
    pub fn getName(self: *Thread) ?[:0]const u8 {
        return ownership.borrowed(c.thread.SDL_GetThreadName(self.toRaw()));
    }

    /// The thread's ID, or null when the handle has ended.
    pub fn getId(self: *Thread) ?ThreadId {
        const id = c.thread.SDL_GetThreadID(self.toRaw());
        return if (id == 0) null else @fromBackingInt(id);
    }

    /// What the thread is doing. It may have changed by the time the caller
    /// looks at the answer, except that `complete` stays until the handle is
    /// ended.
    pub fn getState(self: *Thread) State {
        return @fromBackingInt(c.thread.SDL_GetThreadState(self.toRaw()));
    }

    /// Waits for the thread to end, frees it, and returns what its `run`
    /// returned. The cleanups of the thread's `Tls` values have run by then.
    /// The handle is invalid afterwards.
    ///
    /// A handle SDL finds ended stops the program, in every build: SDL would
    /// return -1 without waiting, for a thread that may still be running.
    /// SDL's quitting ends every handle this way, so wait for each thread
    /// before `zplatform.quit`. `Thread` says when SDL finds nothing.
    ///
    /// A thread that waits for itself stops the program in every build too:
    /// SDL would free the running thread's record, or, on Windows and with
    /// musl, never return.
    pub fn wait(self: *Thread) c_int {
        const id = self.getId() orelse aegis.assert.never(ended);
        aegis.assert.invariant(id != getCurrentId(), "zplatform.thread: a thread called Thread.wait on itself");
        var status: c_int = -1;
        c.thread.SDL_WaitThread(self.toRaw(), &status);
        return status;
    }

    /// Lets the thread go: SDL frees it when it ends, or now if it has. The
    /// handle is invalid afterwards, and what `run` returns is lost. A
    /// thread may detach itself.
    ///
    /// Nothing can wait for the thread any more, `zplatform.quit` included: it
    /// must stop using SDL before SDL quits, and tell the app so itself. A
    /// handle SDL finds ended stops the program in every build, as for
    /// `wait`.
    pub fn detach(self: *Thread) void {
        aegis.assert.invariant(self.getId() != null, ended);
        c.thread.SDL_DetachThread(self.toRaw());
    }
};

const ended = "zplatform.thread: SDL does not know this Thread; " ++
    "wait, detach or zplatform.quit ended it, or SDL had no memory to record it";

/// The calling thread's ID, whether SDL started it or not.
pub fn getCurrentId() ThreadId {
    return @fromBackingInt(c.thread.SDL_GetCurrentThreadID());
}

/// Sets the calling thread's priority. Be ready for it to fail: raising a
/// priority often needs a privilege. On Linux a refusal by the kernel sends
/// SDL to ask RealtimeKit over D-Bus and wait for the answer, so call it as
/// the thread starts and not in a loop.
///
/// SDL may change the thread's scheduling policy with it, which
/// `SDL_HINT_THREAD_PRIORITY_POLICY` and
/// `SDL_HINT_THREAD_FORCE_REALTIME_TIME_CRITICAL` steer.
pub fn setCurrentPriority(priority: Priority) Error!void {
    return err.ok(c.thread.SDL_SetCurrentThreadPriority(@backingInt(priority)));
}

/// Whether this thread is inside a `Tls` value's `cleanup`.
threadlocal var cleaning: bool = false;

/// What a `Tls` slot is told of its values.
pub const TlsOptions = struct {
    /// Whether `T` has a `cleanup` SDL is to call. It has no default: Zig
    /// cannot see a method another file did not make `pub`, so a slot that
    /// looked for one by itself would leak every value in silence.
    cleanup: bool,
};

/// A slot that holds one `*T` for each thread. Declare it once, in static
/// storage, and never copy it: SDL numbers it on the first `set`, and that
/// number is the slot for as long as the process runs. SDL never takes a
/// number back, so a slot made over and over makes every thread's storage
/// grow.
///
///     var scratch: thread.Tls(Scratch, .{ .cleanup = true }) = .{};
///
/// Zig's `threadlocal` is cheaper where a value needs no cleanup.
///
/// With `.cleanup = true`, `T` has `pub fn cleanup(self) void` (`self` by
/// value or pointer), and a `T` that has not does not compile, one whose
/// `cleanup` is not `pub` included. SDL calls it on the thread that set the
/// value, when a thread from `create` ends or when the thread calls
/// `cleanupTls`. For the thread that calls `zplatform.quit`, that is during the
/// quit. A thread from `std.Thread.spawn` that never calls `cleanupTls`
/// leaks the value and all SDL keeps for it.
///
/// `cleanup` runs while SDL goes through the thread's storage, in the order
/// the slots were numbered, and SDL leaves its pointers to what it has freed
/// in place, its error message among them. So a `cleanup` calls nothing of
/// SDL's but `SDL_free` and `getCurrentId`, and of the slots:
///
/// - `get` works. The value may have been cleaned up already.
/// - `set` works on a slot this thread has a value in, and what it puts
///   there is cleaned up only if the slot's turn has not come yet. On a slot
///   with none it stops the program in every build: SDL may move the storage
///   to make room, and then goes on in the old block and frees it again.
///   Whether there was room it does not say. Setting null there does
///   nothing.
/// - `cleanupTls` stops the program in every build: it would run every
///   cleanup again, this one included.
pub fn Tls(comptime T: type, comptime options: TlsOptions) type {
    if (options.cleanup) {
        if (callback.problem(c.thread.SDL_TLSDestructorCallback, *T, "cleanup")) |why| @compileError(why);
    }
    return struct {
        const Self = @This();

        /// SDL's number for the slot, 0 until the first `set`.
        id: c.thread.SDL_TLSID = .{ .value = 0 },

        /// The calling thread's value, or null when it has set none, or has
        /// cleared its storage since. It takes no lock and allocates
        /// nothing.
        pub fn get(self: *Self) ?*T {
            const value = c.thread.SDL_GetTLS(&self.id) orelse return null;
            return callback.contextOf(*T, value);
        }

        /// Sets the calling thread's value, or removes it for null. The
        /// value must stay valid until it is replaced, removed or cleaned
        /// up. The value it replaces is not cleaned up: read it with `get`
        /// first and free it.
        ///
        /// A thread's first `set`, and one that needs more slots than SDL
        /// has made room for (four at a time), allocates; when that fails
        /// the slot is as it was. Initialise SDL, or make one call, before
        /// several threads that SDL did not start race to be the first: SDL
        /// creates its storage key with no lock.
        pub fn set(self: *Self, value: ?*T) Error!void {
            if (cleaning and self.get() == null) {
                if (value == null) return;
                aegis.assert.never("zplatform.thread: a Tls value's cleanup set a slot its thread has no value in; " ++
                    "SDL may move the storage it is freeing");
            }
            // SDL calls a destructor even for a NULL value, so a removal
            // passes none.
            const present = value orelse return err.ok(c.thread.SDL_SetTLS(&self.id, null, null));
            const destructor: c.thread.SDL_TLSDestructorCallback = if (options.cleanup)
                comptime callback.thunk(c.thread.SDL_TLSDestructorCallback, *Cleanup(T), "cleanup")
            else
                null;
            return err.ok(c.thread.SDL_SetTLS(&self.id, callback.view(anyopaque, present), destructor));
        }
    };
}

/// The value as SDL's destructor takes it: it marks the thread as cleaning
/// up around the value's own `cleanup`.
fn Cleanup(comptime T: type) type {
    return opaque {
        const Self = @This();

        pub fn cleanup(self: *Self) void {
            cleaning = true;
            defer cleaning = false;
            callback.contextOf(*T, self).cleanup();
        }
    };
}

/// Cleans up and frees all the storage SDL keeps for the calling thread:
/// each `Tls` value's `cleanup` runs, and the slots read null until set
/// again. Call it last on a thread SDL did not start that has called SDL.
/// A thread from `create` needs no call: SDL makes it when `run` returns.
///
/// It also frees what SDL handed out to this thread: `lastError`'s text,
/// device names, paths and serials, thread names, and the text of events
/// taken from the queue. Every such slice is dangling afterwards. Called in
/// a `Tls` value's `cleanup` it stops the program in every build.
pub fn cleanupTls() void {
    aegis.assert.invariant(
        !cleaning,
        "zplatform.thread: a Tls value's cleanup called cleanupTls, which would run every cleanup again",
    );
    c.thread.SDL_CleanupTLS();
}
