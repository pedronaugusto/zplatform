//! Child processes (`SDL_process.h`): starting a program, writing its input,
//! reading its output, and learning how it ended.
//!
//!     const child = try process.create(.{ .args = &.{ "git", "rev-parse", "HEAD" }, .stdout = .app });
//!     defer child.destroy();
//!     const output = try child.read();
//!     defer output.data.deinit();
//!     if (output.exit == .code and output.exit.code == 0) use(output.data.items);
//!
//! **The argument list** ends with a null, which its type carries:
//! `&.{ "git", "status" }` is one. Its first entry is the program, looked
//! for by the system's rules (`PATH` among them) when it has no directory.
//! SDL reads the list during the call and keeps none of it. No shell reads it, so nothing in it is
//! expanded; on Windows it becomes one command line, with the limits
//! `Options.args` states.
//!
//! **Streams belong to the process.** `getInput`, `getOutput` and
//! `getErrorOutput` lend SDL's own streams, which `destroy` closes: use none
//! after it. Closing one earlier is allowed, and closing the input is how a
//! child is told that its input has ended; its getter fails from then on.
//! They do not block: `IoStream.read` fails with `error.NotReady` while the
//! child has written nothing, and returns an empty slice only at the end.
//!
//! **Pipes fill up.** A child that writes to a pipe nobody reads stops when
//! the pipe is full, and never ends. Read the output before `wait`, and
//! read an error output piped to `.app` as well. A child that reads its
//! input until the end does not finish, nor does `read`, until the input is
//! closed.
//!
//! **`destroy` does not stop the child.** It frees SDL's record of it. A
//! child still running goes on, with its pipes to the program closed. On
//! Linux and macOS it then stays a zombie once it ends, until the program
//! does, since nothing waits for it: `kill` it and `wait` for it first.
//!
//! **Quitting.** Destroy every process before `zplatform.quit`. SDL destroys all
//! properties there, and with them the way to a process's streams: their
//! pipes then stay open for good, and a child that waits for the end of its
//! input never sees it.
//!
//! **Signals, on Linux and macOS.** The first process with a pipe, or in the
//! background, makes the program ignore `SIGPIPE`, if it had the default
//! action, for good; that child and every later one inherit it. SDL learns of a child's end through
//! `waitpid`: a program that ignores `SIGCHLD`, or waits for any child
//! itself, takes the answer away, and the exit is `.unknown`.
//!
//! **Threads.** Any thread may start a process, and ask for its streams and
//! properties. The rest SDL does not guard: `read`, `wait`, `poll`, `kill`
//! and `destroy` belong to the thread that started the process and check it
//! in safe builds. `Process.takeOver` hands the process to another thread,
//! for a `wait` off the main thread. Processes started here start one at a
//! time (`create` says why, and what that leaves open).

const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const err = @import("error.zig");
const iostream = @import("iostream.zig");
const ownership = @import("ownership.zig");
const process_options = @import("process/options.zig");
const properties = @import("properties.zig");
const PropertyGroup = @import("property_group.zig").PropertyGroup;
const thread_class = @import("thread/class.zig");
const timer = @import("timer.zig");
const windows_pipe = @import("windows_pipe.zig");

const Error = err.Error;
const IoStream = iostream.IoStream;
const Properties = properties.Properties;

/// How a process starts.
pub const Options = process_options.Options;
/// Where a process's standard input comes from or its output goes.
pub const Stdio = process_options.Stdio;
/// Where a process's standard error goes.
pub const ErrorOutput = process_options.ErrorOutput;

/// Held while SDL starts a process: `create` says why.
var starting: aegis.Atomic(enum(u8) { free, held }) = .init(.free);

fn lockStarting() void {
    // Contended only while another thread starts a process, which takes
    // milliseconds, so waiting sleeps.
    while (starting.swap(.held, .acquire) == .held) timer.delay(timer.Milliseconds.literal("1ms").toIoDuration());
}

fn unlockStarting() void {
    starting.store(.free, .release);
}

/// Starts the program `options.args[0]` with the arguments after it. Unless
/// `options` says otherwise its input is empty, and its output and error
/// output are the program's own; `.app` makes one a pipe to the program
/// (`Process.getInput`, `getOutput`, `getErrorOutput`, `read`). SDL reads the
/// options during the call, with what their pointers point at, and keeps
/// none.
///
/// The process is the calling thread's (`Process`); free it with
/// `Process.destroy`. Fails for an empty list or program name, and for a
/// program that cannot be started. Any thread may call it.
///
/// **One at a time.** While SDL starts a process, its ends of the pipes can
/// be inherited by any other process the program starts, which then holds
/// them open: `read` would wait for that one to end as well, and a child
/// would not see the end of its input. So calls of this function wait for
/// each other. They cannot hold back a process started another way: by
/// `std.process`, by another library, or by SDL for itself (a file dialog or
/// a URL opened on Linux). Start none of those on another thread at the same
/// time. The time it matters is the whole call on Windows, and a few
/// instructions of it on Linux and macOS.
pub fn create(options: Options) Error!Process {
    const group: PropertyGroup = try .init(null);
    defer group.deinit();
    try process_options.write(options, group.props);
    lockStarting();
    defer unlockStarting();
    return .fromRaw(try err.nonNull(c.process.SDL_CreateProcessWithProperties(@backingInt(group.props))));
}

/// How a process ended.
pub const Exit = union(enum) {
    /// It ended with this code, 0 for success by custom: 0 to 255 on Linux
    /// and macOS, 32 bits on Windows. There a killed process has code 1, and
    /// one that crashed its exception's (0xC0000005).
    code: u32,
    /// A signal of this number ended it, on Linux and macOS: 9 after
    /// `kill(true)`, 15 after `kill(false)` if the child let it.
    signal: u32,
    /// SDL cannot say how it ended: a background process, or one whose
    /// status another part of the program took (the file's doc comment).
    unknown,

    /// SDL's `raw` for a process not in the background.
    fn fromRaw(raw: c_int) Exit {
        // safe: a Windows exit code is 32 bits without a sign, which SDL hands over as an int.
        if (builtin.target.os.tag == .windows) return .{ .code = @bitCast(raw) };
        if (raw == exit_unknown) return .unknown;
        return if (raw < 0) .{ .signal = @abs(raw) } else .{ .code = @abs(raw) };
    }
};

/// SDL's code for an exit it cannot read (`SDL_PROCESS_EXITCODE_UNKNOWN`,
/// `src/process/SDL_sysprocess.h:27`), which `SDL_WaitProcess` documents.
const exit_unknown = -255;

/// What `Process.read` read, and how the process ended.
pub const Output = struct {
    /// Everything the process wrote to its standard output, with a 0 after
    /// it. The caller frees it with `data.deinit`.
    data: ownership.Owned([:0]u8),
    /// How the process ended.
    exit: Exit,
};

/// A process SDL started: its `SDL_Process` and, in safe builds, the thread
/// that uses it. SDL lets one thread at a time wait for, stop or free a
/// process, so those calls check that thread (`thread_class.Owner`).
pub const Process = struct {
    /// SDL's process.
    handle: *c.process.SDL_Process,
    /// The thread that uses it. Zero-sized in ReleaseFast and ReleaseSmall.
    owner: thread_class.Owner,

    /// The process SDL's pointer stands for, as the calling thread's.
    pub fn fromRaw(raw: *c.process.SDL_Process) Process {
        return .{ .handle = raw, .owner = .current() };
    }

    /// Makes the process the calling thread's. The thread that had it must
    /// make no call on it after: the record moves without checking that the
    /// old thread is done.
    pub fn takeOver(self: *Process) void {
        self.owner = .current();
    }

    /// The process's properties: `SDL_PROP_PROCESS_PID_NUMBER`, its ID, and
    /// `SDL_PROP_PROCESS_BACKGROUND_BOOLEAN` among them. They go with
    /// `destroy`. Any thread may call it.
    pub fn getProperties(self: Process) Error!Properties {
        return @fromBackingInt(try err.nonZero(c.process.SDL_GetProcessProperties(self.handle)));
    }

    /// The stream that writes the process's standard input, when it is
    /// `.app`. It is the process's, and ends with `destroy`. Close it to end
    /// the child's input; this fails from then on, as for a process with no
    /// such pipe. A write may take less than it was given while the child
    /// has not read. Any thread may call it.
    pub fn getInput(self: Process) Error!*IoStream {
        return .fromRaw(try err.nonNull(c.process.SDL_GetProcessInput(self.handle)));
    }

    /// The stream that reads the process's standard output, when it is
    /// `.app`. It is the process's, and ends with `destroy`. Fails for a
    /// process with no such pipe. Any thread may call it.
    pub fn getOutput(self: Process) Error!*IoStream {
        return .fromRaw(try err.nonNull(c.process.SDL_GetProcessOutput(self.handle)));
    }

    /// The stream that reads the process's standard error, when it is
    /// `.app`, or null. It is the process's, and ends with `destroy`. SDL
    /// has no function for it: it is the property
    /// `SDL_PROP_PROCESS_STDERR_POINTER`. Any thread may call it.
    pub fn getErrorOutput(self: Process) Error!?*IoStream {
        const props = try self.getProperties();
        const stream = props.get(.SDL_PROP_PROCESS_STDERR_POINTER, null) orelse return null;
        return IoStream.fromRaw(ownership.objectPointer(IoStream.Raw, stream));
    }

    /// Reads the process's standard output to its end, from where
    /// `getOutput`'s stream is, then waits for the process to end. Blocks
    /// until both, so close a piped input first when the child reads it, and
    /// read a piped error output on another thread when it may be long. A
    /// process the child leaves running with the same output keeps this
    /// waiting too.
    ///
    /// Fails for a process whose output is not `.app`, and when memory runs
    /// out. SDL reports a read that broke off as it reports the end, with
    /// what came before: the status of `getOutput`'s stream tells which.
    /// Once the output is read it is returned, whatever becomes of the wait.
    /// A signal the program handles meanwhile does not end it, as it does
    /// `wait`. Should Windows refuse to wait, the exit is `.unknown`, and
    /// `wait` may be tried again.
    pub fn read(self: Process) Error!Output {
        self.owner.check();
        // SDL_ReadProcess loses what an earlier read of a Windows pipe left
        // with SDL. A process with no such pipe is SDL's to refuse.
        const props = try self.getProperties();
        if (props.get(.SDL_PROP_PROCESS_STDOUT_POINTER, null)) |pointer| {
            const stream = ownership.objectPointer(IoStream.Raw, pointer);
            if (windows_pipe.is(stream)) {
                const data = windows_pipe.load(stream) orelse return error.SdlFailed;
                return .{ .data = data, .exit = self.exitAfterRead() };
            }
        }
        var size: usize = 0;
        const block = try err.nonNull(c.process.SDL_ReadProcess(self.handle, &size, null));
        // SDL allocates one byte more than it read, and puts a 0 there.
        const bytes = ownership.writableBytes(block, size + 1);
        const data: ownership.Owned([:0]u8) = .adopt(bytes[0..size :0]);
        return .{ .data = data, .exit = self.exitAfterRead() };
    }

    /// How the process ended, for `read`, which must not lose what it read.
    /// `SDL_ReadProcess` has waited once, but tells a failed wait only by its
    /// -1, which is also a signal's, so this asks again for what SDL kept.
    fn exitAfterRead(self: Process) Exit {
        while (true) {
            return self.wait() catch {
                // On Linux and macOS a signal interrupted the wait, its one
                // failure (src/process/posix/SDL_posixprocess.c:485-494).
                if (builtin.target.os.tag != .windows) continue;
                return .unknown;
            };
        }
    }

    /// Waits for the process to end, and returns how it did; at once when
    /// it has ended before. Read piped output first: a child stopped at a
    /// full pipe never ends. On Linux and macOS a signal the program handles
    /// meanwhile ends the wait with an error; wait again.
    pub fn wait(self: Process) Error!Exit {
        self.owner.check();
        var raw: c_int = 0;
        try err.ok(c.process.SDL_WaitProcess(self.handle, true, &raw));
        return self.exitOf(raw);
    }

    /// How the process ended, or null while it runs, without waiting. It
    /// allocates nothing, so a frame loop may call it.
    pub fn poll(self: Process) Error!?Exit {
        self.owner.check();
        // SDL returns false for a running process and for a failure, and
        // sets a message only for the failure. It clears an older message
        // for some running processes and not for one in the background, so
        // clear it here: what is there afterwards is this call's.
        err.clearError();
        var raw: c_int = 0;
        if (c.process.SDL_WaitProcess(self.handle, false, &raw)) return self.exitOf(raw);
        return if (err.lastError().len > 0) error.SdlFailed else null;
    }

    /// Asks the process to stop, or with `force` stops it. Learn that it has
    /// with `wait`: this returns before. Ask first, since a process stopped
    /// by force leaves its files as they are.
    ///
    /// On Linux and macOS these are `SIGTERM`, which a child may ignore, and
    /// `SIGKILL`. On Windows asking closes the child's windows, or posts it a
    /// message, or sends it Ctrl+Break; when none can be sent it is stopped
    /// by force all the same. SDL gives the child no process group of its
    /// own, so that Ctrl+Break may reach the program itself, and others on
    /// its console: a console program there is better stopped by a word on
    /// its input, or with `force`. Fails for a process that `wait`, `poll` or
    /// `read` has seen end. Processes the child started are not stopped.
    pub fn kill(self: Process, force: bool) Error!void {
        self.owner.check();
        return err.ok(c.process.SDL_KillProcess(self.handle, force));
    }

    /// Frees SDL's record of the process, its streams and its properties. It
    /// does not stop the child and does not wait for it (the file's doc
    /// comment). The process and the streams it lent are invalid after.
    pub fn destroy(self: Process) void {
        self.owner.check();
        c.process.SDL_DestroyProcess(self.handle);
    }

    /// What SDL's exit code `raw` says of this process. A background one's
    /// is always 0, whatever happened, or a real one by SDL's oversight, so
    /// it says nothing. SDL sets the property on every process, so one that
    /// lacks it outlived `zplatform.quit`, and nothing is known of it either.
    fn exitOf(self: Process, raw: c_int) Exit {
        const props = self.getProperties() catch return .unknown;
        if (props.get(.SDL_PROP_PROCESS_BACKGROUND_BOOLEAN, true)) return .unknown;
        return .fromRaw(raw);
    }
};
