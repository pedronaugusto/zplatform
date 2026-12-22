//! How a process starts, and how that reaches SDL: the
//! `SDL_PROP_PROCESS_CREATE_*` properties, typed. `process` re-exports the
//! types; `write` is not part of the API.

const c = @import("../c.zig");
const err = @import("../error.zig");
const ownership = @import("../ownership.zig");
const Environment = @import("../environment.zig").Environment;
const IoStream = @import("../iostream.zig").IoStream;
const Properties = @import("../properties.zig").Properties;

const Error = err.Error;

/// Where a process's standard input comes from or its output goes.
pub const Stdio = union(enum) {
    /// The program's own stream.
    inherited,
    /// The null device: an empty input, an output thrown away.
    none,
    /// A pipe to the program: `Process.getInput`, `getOutput` or
    /// `getErrorOutput`.
    app,
    /// A stream the program has open: a file, or another process's stream.
    /// It must be one the system knows (a file descriptor or a handle), not
    /// a stream over memory. Flush it first, and close it once the process
    /// has started.
    ///
    /// On Linux and macOS, another process's output given here as an input
    /// is non-blocking for the child too, so one that does not expect that
    /// (most) fails to read as soon as nothing is there (UPSTREAM.md). Pipe
    /// through the program, or through a shell, there.
    redirect: *IoStream,

    /// SDL's value for the choice.
    fn mode(self: Stdio) c.process.SDL_ProcessIO {
        return switch (self) {
            .inherited => c.process.SDL_PROCESS_STDIO_INHERITED,
            .none => c.process.SDL_PROCESS_STDIO_NULL,
            .app => c.process.SDL_PROCESS_STDIO_APP,
            .redirect => c.process.SDL_PROCESS_STDIO_REDIRECT,
        };
    }
};

/// Where a process's standard error goes: as `Stdio`, or with the standard
/// output.
pub const ErrorOutput = union(enum) {
    /// The program's own stream.
    inherited,
    /// The null device.
    none,
    /// A pipe to the program: `Process.getErrorOutput`.
    app,
    /// A stream the program has open, as `Stdio.redirect`.
    redirect: *IoStream,
    /// Wherever the standard output goes, in the order written.
    stdout,

    /// The choice as `Stdio`, or null for `.stdout`, which has none.
    fn stdio(self: ErrorOutput) ?Stdio {
        return switch (self) {
            .inherited => .inherited,
            .none => .none,
            .app => .app,
            .redirect => |stream| .{ .redirect = stream },
            .stdout => null,
        };
    }
};

/// How `process.create` starts a process: SDL's `SDL_PROP_PROCESS_CREATE_*`
/// properties, typed. The defaults are SDL's.
pub const Options = struct {
    /// The program and its arguments, ended by the null of the slice's type.
    ///
    /// On Windows SDL joins them into one command line, quoted by the rules
    /// most programs read it by, with gaps (UPSTREAM.md). An argument with
    /// two or more backslashes in a row before a `"`, or at the end of one
    /// with spaces, arrives changed, and may swallow the next. A `.bat` or
    /// `.cmd` file is read by `cmd.exe`, which still expands `%NAME%`, and
    /// an argument with a space arrives there with a `^` before each space
    /// and each of `&|<>^`. Give such a file only plain words, and never one
    /// from outside the program.
    args: [:null]const ?[*:0]const u8,
    /// The child's whole environment, or null for the program's
    /// (SDL's copy of it). SDL reads it during the call.
    environment: ?*Environment = null,
    /// The directory the child starts in, or null for the program's. Give a
    /// full path: Windows asks for one. Give `args[0]` one too, or no
    /// directory: a relative one is looked for from this directory on Linux
    /// and macOS, and from the program's on Windows.
    working_directory: ?[:0]const u8 = null,
    /// The child's standard input.
    stdin: Stdio = .none,
    /// The child's standard output.
    stdout: Stdio = .inherited,
    /// The child's standard error.
    stderr: ErrorOutput = .inherited,
    /// Whether the child runs in the background, apart from the program's
    /// terminal: an `.inherited` stream is then `.none`. SDL cannot tell how
    /// such a child ended (`Exit.unknown`).
    ///
    /// On Linux and macOS it is not a child of the program: SDL asks
    /// whether its process ID is still in use. Where nothing reaps orphans
    /// (a container with no init) it seems to run for ever, and once it has
    /// ended the ID may be another program's, which `kill` would hit. One
    /// that runs as another user (a setuid program) seems to have ended at
    /// once, since SDL may not ask about it.
    background: bool = false,
    /// The command line, on Windows only, in place of `args`, which may then
    /// be empty: for a program that reads its command line its own way.
    /// Elsewhere it does nothing. An empty one is as null.
    cmdline: ?[:0]const u8 = null,
};

/// Writes into `props` the arguments, and each other option that differs
/// from SDL's default.
pub fn write(options: Options, props: Properties) Error!void {
    try props.set(.SDL_PROP_PROCESS_CREATE_ARGS_POINTER, ownership.listPointer(options.args));
    if (options.environment) |env| try props.set(.SDL_PROP_PROCESS_CREATE_ENVIRONMENT_POINTER, env.toRaw());
    if (options.working_directory) |path| try props.set(.SDL_PROP_PROCESS_CREATE_WORKING_DIRECTORY_STRING, path);
    if (options.stdin != .none) try props.set(.SDL_PROP_PROCESS_CREATE_STDIN_NUMBER, options.stdin.mode());
    if (options.stdin == .redirect) try props.set(.SDL_PROP_PROCESS_CREATE_STDIN_POINTER, options.stdin.redirect.toRaw());
    if (options.stdout != .inherited) try props.set(.SDL_PROP_PROCESS_CREATE_STDOUT_NUMBER, options.stdout.mode());
    if (options.stdout == .redirect) try props.set(.SDL_PROP_PROCESS_CREATE_STDOUT_POINTER, options.stdout.redirect.toRaw());
    if (options.stderr.stdio()) |stderr| {
        if (stderr != .inherited) try props.set(.SDL_PROP_PROCESS_CREATE_STDERR_NUMBER, stderr.mode());
        if (stderr == .redirect) try props.set(.SDL_PROP_PROCESS_CREATE_STDERR_POINTER, stderr.redirect.toRaw());
    } else {
        // SDL reads this one only while the number above is unset.
        try props.set(.SDL_PROP_PROCESS_CREATE_STDERR_TO_STDOUT_BOOLEAN, true);
    }
    if (options.background) try props.set(.SDL_PROP_PROCESS_CREATE_BACKGROUND_BOOLEAN, true);
    // SDL would take an empty line over the arguments, and then fail.
    if (options.cmdline) |line| if (line.len > 0) try props.set(.SDL_PROP_PROCESS_CREATE_CMDLINE_STRING, line);
}
