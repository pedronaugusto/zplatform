//! Every system the tests run on has the two programs these start: the
//! shell POSIX requires, at `/bin/sh`, and `cmd.exe` with `sort.exe` beside
//! it in Windows' system directory. The POSIX scripts use the shell's own
//! commands alone, so nothing depends on `PATH`. A child that must be
//! running when the test looks waits on its input, which the test holds
//! open, so no test sleeps to catch one.

const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const environment = @import("environment.zig");
const err = @import("error.zig");
const creation_properties = @import("testing/creation_properties.zig");
const headless = @import("testing/headless.zig");
const iostream = @import("iostream.zig");
const ownership = @import("ownership.zig");
const process = @import("process.zig");
const process_options = @import("process/options.zig");
const properties = @import("properties.zig");
const thread_class = @import("thread/class.zig");
const timer = @import("timer.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const Exit = process.Exit;
const IoStream = iostream.IoStream;
const Process = process.Process;

const windows = builtin.target.os.tag == .windows;
const Args = [:null]const ?[*:0]const u8;

/// The shell of the target, running `posix` or `cmd`.
fn shell(comptime posix: [:0]const u8, comptime cmd: [:0]const u8) Args {
    return comptime if (windows) &.{ "cmd.exe", "/c", cmd } else &.{ "/bin/sh", "-c", posix };
}

/// A child that waits for a line, or the end, of its input, then ends with
/// code 5.
const waits_for_input = shell("read line; exit 5", "set /p line=& exit 5");

/// A process whose input and output are pipes to the test.
fn piped(args: Args) process.Options {
    return .{ .args = args, .stdin = .app, .stdout = .app };
}

/// `text` without the end of line the shells write, `\r\n` on Windows.
fn trimmed(text: []const u8) []const u8 {
    return std.mem.trim(u8, text, " \r\n");
}

/// Ends the child's input, by closing SDL's stream for it.
fn endInput(child: Process) !void {
    if (!c.iostream.SDL_CloseIO((try child.getInput()).toRaw())) return error.SdlFailed;
}

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    try expect(std.mem.find(u8, err.lastError(), needle) != null);
}

fn expectExit(expected: Exit, actual: Exit) !void {
    try expectEqual(expected, actual);
}

test "a process's output is read, and its code comes with it" {
    try headless.setUp();
    const child = try process.create(piped(shell("printf 'zplatform\\n'; exit 7", "echo zplatform& exit 7")));
    defer child.destroy();
    const output = try child.read();
    defer output.data.deinit();
    try expectEqualStrings("zplatform", trimmed(output.data.items));
    try expectEqual(@as(u8, 0), output.data.items[output.data.items.len]);
    try expectExit(.{ .code = 7 }, output.exit);
    // It has ended: the answer stays, and there is nothing left to stop.
    try expectExit(.{ .code = 7 }, try child.wait());
    try expectExit(.{ .code = 7 }, (try child.poll()).?);
    try expectError(error.SdlFailed, child.kill(true));
    try expectMessage("running");
}

/// Longer than the small buffers it is read through, and shorter than the
/// 1,024 bytes SDL reads ahead on Windows.
const hundred = "0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789";

test "a process's output comes whole through a small buffer, to its end" {
    try headless.setUp();
    const child = try process.create(piped(shell("printf " ++ hundred, "echo " ++ hundred)));
    defer child.destroy();
    try expectExit(.{ .code = 0 }, try child.wait());
    const output = try child.getOutput();
    var text: [256]u8 = undefined;
    var len: usize = 0;
    while (true) {
        const part = try output.read(text[len..][0..64]);
        if (part.len == 0) break;
        len += part.len;
    }
    try expectEqualStrings(hundred, trimmed(text[0..len]));
}

test "a process's output comes whole through a small buffer while the process runs" {
    try headless.setUp();
    const child = try process.create(piped(shell("printf " ++ hundred ++ "; read line; exit 5", "echo " ++ hundred ++ "& set /p line=& exit 5")));
    defer child.destroy();
    const output = try child.getOutput();
    var text: [256]u8 = undefined;
    var len: usize = 0;
    var waits: u32 = 0;
    while (len < hundred.len) {
        const part = output.read(text[len..][0..64]) catch |failure| switch (failure) {
            error.NotReady => {
                waits += 1;
                // Ten seconds and more: the rest is not coming.
                if (waits > 10_000) return error.OutputLost;
                timer.delay(.fromMilliseconds(1));
                continue;
            },
            else => |reason| return reason,
        };
        try expect(part.len > 0);
        len += part.len;
    }
    try expectEqualStrings(hundred, trimmed(text[0..len]));
    try endInput(child);
    try expectExit(.{ .code = 5 }, try child.wait());
}

test "a process's output comes whole through a small buffer from a pipe that blocks" {
    try headless.setUp();
    if (!windows) return error.SkipZigTest;
    const child = try process.create(piped(shell("", "echo " ++ hundred ++ "& set /p line=& exit 5")));
    defer child.destroy();
    const output = try child.getOutput();
    const handle = (try output.getProperties()).get(.SDL_PROP_IOSTREAM_WINDOWS_HANDLE_POINTER, null).?;
    const nt = std.os.windows;
    var status: nt.IO_STATUS_BLOCK = undefined;
    var blocking: nt.FILE.PIPE.INFORMATION = .{ .ReadMode = .{ .MODE = .BYTE_STREAM }, .CompletionMode = .{} };
    try expectEqual(nt.NTSTATUS.SUCCESS, nt.ntdll.NtSetInformationFile(handle, &status, &blocking, @sizeOf(@TypeOf(blocking)), .Pipe));
    // The child writes no more until its input ends, so a read that waited
    // with bytes in hand would never return.
    var text: [256]u8 = undefined;
    var len: usize = 0;
    while (len < hundred.len) {
        const part = try output.read(text[len..][0..64]);
        try expect(part.len > 0);
        len += part.len;
    }
    try expectEqualStrings(hundred, trimmed(text[0..len]));
    try endInput(child);
    try expectExit(.{ .code = 5 }, try child.wait());
}

test "a process's output is loaded from where an earlier read stopped" {
    try headless.setUp();
    inline for (.{ true, false }) |through_process| {
        const child = try process.create(piped(shell("printf " ++ hundred, "echo " ++ hundred)));
        defer child.destroy();
        try expectExit(.{ .code = 0 }, try child.wait());
        const stream = try child.getOutput();
        var start: [10]u8 = undefined;
        try expectEqualStrings(hundred[0..10], try stream.read(&start));
        const rest = if (through_process) (try child.read()).data else try iostream.loadFileIo(stream);
        defer rest.deinit();
        try expectEqualStrings(hundred[10..], trimmed(rest.items));
    }
}

test "a process without pipes has no streams, and is waited for" {
    try headless.setUp();
    const child = try process.create(.{ .args = shell("exit 3", "exit 3") });
    defer child.destroy();
    try expectError(error.SdlFailed, child.getInput());
    try expectError(error.SdlFailed, child.getOutput());
    try expectEqual(@as(?*IoStream, null), try child.getErrorOutput());
    try expectError(error.SdlFailed, child.read());
    try expectMessage("I/O");
    try expectExit(.{ .code = 3 }, try child.wait());
}

test "what is written to a process's input comes back once the input ends" {
    try headless.setUp();
    // sort.exe writes nothing until its input has ended.
    const echo: Args = comptime if (windows)
        &.{"sort.exe"}
    else
        &.{ "/bin/sh", "-c", "while read -r line; do printf '%s\\n' \"$line\"; done" };
    const child = try process.create(piped(echo));
    defer child.destroy();
    const text = "through the pipe\n";
    const input = try child.getInput();
    try expectEqual(text.len, c.iostream.SDL_WriteIO(input.toRaw(), text, text.len));
    try endInput(child);
    // The closed stream is gone from the process too.
    try expectError(error.SdlFailed, child.getInput());
    const output = try child.read();
    defer output.data.deinit();
    try expectEqualStrings("through the pipe", trimmed(output.data.items));
    try expectExit(.{ .code = 0 }, output.exit);
}

test "a running process polls as null, not as a failure" {
    try headless.setUp();
    // SDL clears an older message itself here. The background test, on Linux
    // and macOS, is the one that needs poll to clear it.
    const child = try process.create(piped(waits_for_input));
    defer child.destroy();
    err.setError("left by an earlier call", .{});
    try expectEqual(@as(?Exit, null), try child.poll());
    try expectEqual(@as(?Exit, null), try child.poll());
    try endInput(child);
    try expectExit(.{ .code = 5 }, try child.wait());
}

test "a killed process says how it was stopped" {
    try headless.setUp();
    {
        const child = try process.create(piped(waits_for_input));
        defer child.destroy();
        try child.kill(true);
        try expectExit(if (windows) .{ .code = 1 } else .{ .signal = 9 }, try child.wait());
    }
    // Asking a console program on Windows may send Ctrl+Break to the console
    // the tests share, so it is tried where asking is a signal to the child.
    if (windows) return;
    const child = try process.create(piped(waits_for_input));
    defer child.destroy();
    try child.kill(false);
    try expectExit(.{ .signal = 15 }, try child.wait());
}

const both_outputs = shell("echo out; echo err >&2", "echo out& echo err>&2");

test "the error output has a pipe of its own, or joins the output" {
    try headless.setUp();
    {
        const child = try process.create(.{ .args = both_outputs, .stdout = .app, .stderr = .app });
        defer child.destroy();
        const output = try child.read();
        defer output.data.deinit();
        try expectEqualStrings("out", trimmed(output.data.items));
        const stream = (try child.getErrorOutput()).?;
        var size: usize = 0;
        const errors = c.iostream.SDL_LoadFile_IO(stream.toRaw(), &size, false) orelse return error.SdlFailed;
        defer c.stdinc.SDL_free(errors);
        try expectEqualStrings("err", trimmed(ownership.bytes(errors, size)));
    }
    const child = try process.create(.{ .args = both_outputs, .stdout = .app, .stderr = .stdout });
    defer child.destroy();
    try expectEqual(@as(?*IoStream, null), try child.getErrorOutput());
    const output = try child.read();
    defer output.data.deinit();
    const out = std.mem.find(u8, output.data.items, "out") orelse return error.NoOutput;
    const errors = std.mem.find(u8, output.data.items, "err") orelse return error.NoErrorOutput;
    try expect(out < errors);
}

test "a process's output goes to a file the program opened" {
    try headless.setUp();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [128]u8 = undefined;
    const path = try std.mem.printSentinel(&buffer, ".zig-cache/tmp/{s}/output", .{tmp.sub_path}, 0);
    {
        const raw = c.iostream.SDL_IOFromFile(path, "w") orelse return error.SdlFailed;
        defer _ = c.iostream.SDL_CloseIO(raw);
        const child = try process.create(.{ .args = both_outputs, .stdout = .{ .redirect = .fromRaw(raw) }, .stderr = .none });
        defer child.destroy();
        try expectError(error.SdlFailed, child.getOutput());
        try expectExit(.{ .code = 0 }, try child.wait());
    }
    var size: usize = 0;
    const data = c.iostream.SDL_LoadFile(path, &size) orelse return error.SdlFailed;
    defer c.stdinc.SDL_free(data);
    try expectEqualStrings("out", trimmed(ownership.bytes(data, size)));
}

test "a stream over memory cannot be a process's output" {
    try headless.setUp();
    const raw = c.iostream.SDL_IOFromDynamicMem() orelse return error.SdlFailed;
    defer _ = c.iostream.SDL_CloseIO(raw);
    try expectError(error.SdlFailed, process.create(.{ .args = both_outputs, .stdout = .{ .redirect = .fromRaw(raw) } }));
    try expectMessage("available");
}

test "a process starts with the environment and in the directory it is given" {
    try headless.setUp();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var file_buffer: [128]u8 = undefined;
    const file = try std.mem.printSentinel(&file_buffer, ".zig-cache/tmp/{s}/here", .{tmp.sub_path}, 0);
    const found = "found it\n";
    if (!c.iostream.SDL_SaveFile(file, found, found.len)) return error.SdlFailed;

    // Windows asks for a full path. SDL's ends with a separator.
    const current = c.filesystem.SDL_GetCurrentDirectory() orelse return error.SdlFailed;
    defer c.stdinc.SDL_free(current);
    var directory_buffer: [4096]u8 = undefined;
    const directory = try std.mem.printSentinel(&directory_buffer, "{s}.zig-cache/tmp/{s}", .{ std.mem.span(current), tmp.sub_path }, 0);

    const variables = c.stdinc.SDL_CreateEnvironment(true) orelse return error.SdlFailed;
    defer c.stdinc.SDL_DestroyEnvironment(variables);
    if (!c.stdinc.SDL_SetEnvironmentVariable(variables, "ZPLATFORM_TEST", "forty-two", true)) return error.SdlFailed;

    const child = try process.create(.{
        .args = shell("read line < here; echo \"$line, $ZPLATFORM_TEST\"", "type here& echo %ZPLATFORM_TEST%"),
        .stdout = .app,
        .working_directory = directory,
        .environment = environment.Environment.fromRaw(variables),
    });
    defer child.destroy();
    const output = try child.read();
    defer output.data.deinit();
    try expect(std.mem.find(u8, output.data.items, "found it") != null);
    try expect(std.mem.find(u8, output.data.items, "forty-two") != null);
}

test "a command line replaces the arguments on Windows, and does nothing elsewhere" {
    try headless.setUp();
    const child = try process.create(.{ .args = shell("exit 4", "exit 4"), .cmdline = "cmd.exe /c exit 6" });
    defer child.destroy();
    try expectExit(.{ .code = if (windows) 6 else 4 }, try child.wait());

    // An empty line is none.
    const plain = try process.create(.{ .args = shell("exit 4", "exit 4"), .cmdline = "" });
    defer plain.destroy();
    try expectExit(.{ .code = 4 }, try plain.wait());
}

test "a process lists its own properties" {
    try headless.setUp();
    const child = try process.create(.{ .args = waits_for_input, .stdin = .app });
    defer child.destroy();
    const own = try child.getProperties();
    try expect(own.get(.SDL_PROP_PROCESS_PID_NUMBER, 0) > 0);
    try expect(!own.get(.SDL_PROP_PROCESS_BACKGROUND_BOOLEAN, true));
    try endInput(child);
    try expectExit(.{ .code = 5 }, try child.wait());
}

test "options cover SDL's creation properties" {
    try headless.setUp();
    const variables = c.stdinc.SDL_CreateEnvironment(false) orelse return error.SdlFailed;
    defer c.stdinc.SDL_DestroyEnvironment(variables);
    // A stream each, so that two cannot trade places.
    var streams: [3]*c.iostream.SDL_IOStream = undefined;
    var opened: usize = 0;
    defer for (streams[0..opened]) |stream| {
        _ = c.iostream.SDL_CloseIO(stream);
    };
    for (&streams) |*stream| {
        stream.* = c.iostream.SDL_IOFromDynamicMem() orelse return error.SdlFailed;
        opened += 1;
    }

    const props = try properties.Properties.create();
    defer props.destroy();
    try process_options.write(.{
        .args = waits_for_input,
        .environment = environment.Environment.fromRaw(variables),
        .working_directory = "/",
        .stdin = .{ .redirect = .fromRaw(streams[0]) },
        .stdout = .{ .redirect = .fromRaw(streams[1]) },
        .stderr = .{ .redirect = .fromRaw(streams[2]) },
        .background = true,
        .cmdline = "a line",
    }, props);
    inline for (.{
        .{ .SDL_PROP_PROCESS_CREATE_STDIN_NUMBER, .SDL_PROP_PROCESS_CREATE_STDIN_POINTER },
        .{ .SDL_PROP_PROCESS_CREATE_STDOUT_NUMBER, .SDL_PROP_PROCESS_CREATE_STDOUT_POINTER },
        .{ .SDL_PROP_PROCESS_CREATE_STDERR_NUMBER, .SDL_PROP_PROCESS_CREATE_STDERR_POINTER },
    }, streams) |names, stream| {
        try expectEqual(@as(i64, c.process.SDL_PROCESS_STDIO_REDIRECT), props.get(names[0], 0));
        try expectEqual(@as(?*anyopaque, stream), props.get(names[1], null));
    }
    // The error output goes to one place, so the last property takes a
    // second set of options.
    try process_options.write(.{ .args = waits_for_input, .stderr = .stdout }, props);
    try creation_properties.expectCovered("SDL_PROP_PROCESS_CREATE_", props, &.{});
}

test "defaults write no property" {
    try headless.setUp();
    const props = try properties.Properties.create();
    defer props.destroy();
    try process_options.write(.{ .args = waits_for_input }, props);
    try creation_properties.expectOnly(props, &.{c.process.SDL_PROP_PROCESS_CREATE_ARGS_POINTER});
}

test "a background process ends, and its code is not known" {
    try headless.setUp();
    // On Linux and macOS SDL sees the end only once something has reaped the
    // process. On Linux that need not be so (a container with no init), so
    // there the test takes the orphan as its own child and reaps it. macOS
    // always has launchd, and Windows needs nobody.
    const linux = builtin.target.os.tag == .linux;
    if (linux) _ = try std.posix.prctl(.SET_CHILD_SUBREAPER, .{@as(usize, 1)});
    defer if (linux) {
        _ = std.posix.prctl(.SET_CHILD_SUBREAPER, .{@as(usize, 0)}) catch |failure| std.debug.panic("prctl: {t}", .{failure});
    };
    const child = try process.create(.{ .args = waits_for_input, .stdin = .app, .background = true });
    defer child.destroy();
    // SDL leaves this message in place for a background process.
    err.setError("left by an earlier call", .{});
    try expectEqual(@as(?Exit, null), try child.poll());
    const pid = (try child.getProperties()).get(.SDL_PROP_PROCESS_PID_NUMBER, 0);
    try expect(pid > 0);
    try endInput(child);
    if (linux) {
        var status: i32 = 0;
        try expectEqual(@as(usize, @intCast(pid)), std.os.linux.waitpid(@intCast(pid), &status, 0));
        // It ended with 5, which SDL cannot see.
        try expectEqual(@as(i32, 5 << 8), status);
    }
    const start = c.timer.SDL_GetTicks();
    const exit = while (c.timer.SDL_GetTicks() - start < 20_000) {
        if (try child.poll()) |ended| break ended;
        c.timer.SDL_Delay(5);
    } else return error.BackgroundProcessStillThere;
    try expectExit(.unknown, exit);
    try expectExit(.unknown, try child.wait());
}

test "signals during the wait do not lose what was read" {
    try headless.setUp();
    if (windows) return;
    const Interrupter = struct {
        target: std.c.pthread_t,
        child: Process,

        // Named with no library, as SDL's own C needs them: std's want libc
        // linked, and the build analyses these tests for Linux without it.
        extern fn pthread_self() std.c.pthread_t;
        extern fn pthread_kill(std.c.pthread_t, std.posix.SIG) c_int;

        fn handle(_: std.posix.SIG) callconv(.c) void {}

        /// Interrupts the thread that reads, over and over, then lets the
        /// child end.
        fn run(self: *@This()) void {
            for (0..50) |_| {
                _ = pthread_kill(self.target, .USR1);
                c.timer.SDL_Delay(2);
            }
            endInput(self.child) catch |failure| std.debug.panic("the child's input: {t}", .{failure});
        }
    };
    // Without SA_RESTART, so that a signal ends waitpid.
    const action: std.posix.Sigaction = .{
        .handler = .{ .handler = Interrupter.handle },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    };
    var before: std.posix.Sigaction = undefined;
    std.posix.sigaction(.USR1, &action, &before);
    defer std.posix.sigaction(.USR1, &before, null);

    // Its output ends at once, and it goes on until its input ends.
    const child = try process.create(piped(shell("echo out; exec >&-; read line; exit 5", "")));
    defer child.destroy();
    var interrupter: Interrupter = .{ .target = Interrupter.pthread_self(), .child = child };
    const thread = try std.Thread.spawn(.{}, Interrupter.run, .{&interrupter});
    defer thread.join();
    const output = try child.read();
    defer output.data.deinit();
    try expectEqualStrings("out", trimmed(output.data.items));
    try expectExit(.{ .code = 5 }, output.exit);
}

/// Starts processes that stay, while the test starts others.
const Holder = struct {
    done: std.atomic.Value(bool) = .init(false),
    started: std.atomic.Value(usize) = .init(0),

    const count = 16;

    fn run(self: *Holder) void {
        var children: [count]Process = undefined;
        var len: usize = 0;
        for (&children) |*child| {
            child.* = process.create(piped(waits_for_input)) catch break;
            len += 1;
            self.started.store(len, .release);
        }
        // Not for ever, so that a leaked pipe fails the test, not hangs it.
        const start = c.timer.SDL_GetTicks();
        while (!self.done.load(.acquire) and c.timer.SDL_GetTicks() - start < 20_000) c.timer.SDL_Delay(1);
        for (children[0..len]) |child| {
            // By force: with a pipe leaked, the end of input would not come.
            child.kill(true) catch |failure| std.debug.panic("kill: {t}", .{failure});
            _ = child.wait() catch |failure| std.debug.panic("wait: {t}", .{failure});
            child.destroy();
        }
    }
};

test "processes started on two threads do not hold each other's pipes" {
    try headless.setUp();
    var holder: Holder = .{};
    const start = c.timer.SDL_GetTicks();
    const thread = try std.Thread.spawn(.{}, Holder.run, .{&holder});
    {
        defer thread.join();
        defer holder.done.store(true, .release);
        for (0..Holder.count) |_| {
            const child = try process.create(piped(shell("echo out", "echo out")));
            defer child.destroy();
            // Waits for every process that inherited the pipe's other end.
            const output = try child.read();
            defer output.data.deinit();
            try expectEqualStrings("out", trimmed(output.data.items));
        }
        try expect(c.timer.SDL_GetTicks() - start < 20_000);
    }
    try expectEqual(@as(usize, Holder.count), holder.started.load(.acquire));
}

test "a program that is not there, or not named, fails" {
    try headless.setUp();
    try expectError(error.SdlFailed, process.create(piped(&.{"zplatform-no-such-program"})));
    try expect(err.lastError().len > 0);
    try expectError(error.SdlFailed, process.create(.{ .args = &.{} }));
    try expectMessage("SDL_PROP_PROCESS_CREATE_ARGS_POINTER");
    try expectError(error.SdlFailed, process.create(.{ .args = &.{""} }));
}

test "a process taken over by another thread is that thread's" {
    try headless.setUp();
    const Worker = struct {
        fn run(child: *Process, exit: *?Exit) void {
            child.takeOver();
            exit.* = child.wait() catch null;
        }
    };
    var child = try process.create(.{ .args = shell("exit 9", "exit 9") });
    var exit: ?Exit = null;
    const thread = try std.Thread.spawn(.{}, Worker.run, .{ &child, &exit });
    thread.join();
    // Off the thread that has it, in a safe build the check would stop a call.
    if (thread_class.enabled) try expect(!child.owner.isCurrent());
    child.takeOver();
    defer child.destroy();
    try expectExit(.{ .code = 9 }, exit orelse return error.WaitFailedOnWorker);
}
