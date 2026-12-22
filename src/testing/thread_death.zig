//! The death tests of the thread checks: a main-thread-only call made on
//! another thread, an object used off the thread that created it (or last
//! took it over), a child process among them, and the joystick lock or an
//! audio stream's lock released off the thread that took it, must stop the
//! process in Debug and ReleaseSafe, naming what happened. In ReleaseFast
//! and ReleaseSmall the same calls must run through, since the checks are
//! compiled out there.
//!
//! Run with no argument, the program spawns itself once per case and passes
//! only when each child ended as its build mode requires. Run with a case
//! name, it is that child.

const builtin = @import("builtin");
const std = @import("std");
const zplatform = @import("zplatform");

const c = zplatform.c;
/// The thread checks are internal to zplatform, so the cases reach them as
/// a user does: the check of a main-thread wrapper, and the owner a
/// thread-bound object carries (the GPU render state's).
const Owner = @FieldType(zplatform.render.GpuRenderState, "owner");
/// Whether the checks are compiled in, as zplatform decides it: in the
/// modes with runtime safety, which zplatform is built in here as well.
const checks_enabled = builtin.optimize.runtimeSafety();

const Case = struct {
    name: []const u8,
    /// Text the child's stderr must hold when the check fires.
    message: []const u8,
    /// Whether the check fires in this build mode.
    fires: bool,
};

const cases = [_]Case{
    .{ .name = "main-off-thread", .message = "allows only on the main thread was called on thread", .fires = checks_enabled },
    .{ .name = "owner-off-thread", .message = "was used on thread", .fires = checks_enabled },
    .{ .name = "main-on-main", .message = "", .fires = false },
    .{ .name = "owner-on-owner", .message = "", .fires = false },
    .{ .name = "joystick-unlock-on-owner", .message = "", .fires = false },
    .{ .name = "audio-stream-unlock-on-owner", .message = "", .fires = false },
    .{ .name = "hid-device-off-thread", .message = "was used on thread", .fires = checks_enabled },
    .{ .name = "hid-device-taken-over", .message = "", .fires = false },
    .{ .name = "process-off-thread", .message = "was used on thread", .fires = checks_enabled },
    .{ .name = "process-taken-over", .message = "", .fires = false },
    .{ .name = "haptic-off-thread", .message = "was used on thread", .fires = checks_enabled },
} ++ if (checks_enabled) [_]Case{
    // Only where the check stops it. Without the check, the OS refuses the
    // other thread's unlock and SDL's own assertion fires
    // (src/thread/pthread/SDL_sysmutex.c:151), whose prompt waits on the
    // main thread, blocked joining this one: the child never ends.
    .{ .name = "joystick-unlock-off-thread", .message = "was used on thread", .fires = true },
    // The same for an audio stream's lock, another of SDL's mutexes.
    .{ .name = "audio-stream-unlock-off-thread", .message = "was used on thread", .fires = true },
} else [_]Case{};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len == 2) return child(args[1]);
    if (args.len != 1) return error.Usage;
    const self = try std.process.executablePathAlloc(init.io, arena);
    for (cases) |case| {
        const run = try std.process.run(arena, init.io, .{ .argv = &.{ self, case.name } });
        const exited_cleanly = run.term == .exited and run.term.exited == 0;
        const ended = if (case.fires)
            !exited_cleanly and std.mem.find(u8, run.stderr, case.message) != null
        else
            exited_cleanly;
        if (!ended) {
            std.debug.print("{s} ({t}): the child {f}, where the check had to {s}; it wrote:\n{s}\n", .{
                case.name, builtin.optimize, run.term, if (case.fires) "stop it" else "let it run", run.stderr,
            });
            return error.WrongEnd;
        }
    }
}

fn child(name: []const u8) !void {
    // SDL counts every thread as main until it knows its main thread.
    if (!c.init.SDL_Init(c.init.SDL_INIT_EVENTS)) return error.SdlFailed;
    defer c.init.SDL_Quit();
    if (std.mem.eql(u8, name, "main-off-thread")) {
        const thread = try std.Thread.spawn(.{}, callMain, .{});
        thread.join();
    } else if (std.mem.eql(u8, name, "owner-off-thread")) {
        const owner = Owner.current();
        const thread = try std.Thread.spawn(.{}, checkOwner, .{owner});
        thread.join();
    } else if (std.mem.eql(u8, name, "main-on-main")) {
        callMain();
    } else if (std.mem.eql(u8, name, "owner-on-owner")) {
        checkOwner(Owner.current());
    } else if (std.mem.eql(u8, name, "joystick-unlock-off-thread")) {
        try zplatform.init(.{ .joystick = true });
        const held = zplatform.joystick.lock();
        const thread = try std.Thread.spawn(.{}, unlockJoysticks, .{held});
        thread.join();
    } else if (std.mem.eql(u8, name, "joystick-unlock-on-owner")) {
        try zplatform.init(.{ .joystick = true });
        unlockJoysticks(zplatform.joystick.lock());
    } else if (std.mem.eql(u8, name, "audio-stream-unlock-off-thread")) {
        const stream = try zplatform.audio.createStream(null, null);
        defer stream.destroy();
        const held = stream.lock();
        const thread = try std.Thread.spawn(.{}, unlockStream, .{held});
        thread.join();
    } else if (std.mem.eql(u8, name, "audio-stream-unlock-on-owner")) {
        const stream = try zplatform.audio.createStream(null, null);
        defer stream.destroy();
        unlockStream(stream.lock());
    } else if (std.mem.eql(u8, name, "hid-device-off-thread")) {
        var device = notOpenDevice();
        const thread = try std.Thread.spawn(.{}, useDevice, .{ &device, false });
        thread.join();
    } else if (std.mem.eql(u8, name, "hid-device-taken-over")) {
        var device = notOpenDevice();
        const thread = try std.Thread.spawn(.{}, useDevice, .{ &device, true });
        thread.join();
    } else if (std.mem.eql(u8, name, "process-off-thread")) {
        var process = try startedProcess();
        const thread = try std.Thread.spawn(.{}, waitFor, .{ &process, false });
        thread.join();
    } else if (std.mem.eql(u8, name, "process-taken-over")) {
        var process = try startedProcess();
        const thread = try std.Thread.spawn(.{}, waitFor, .{ &process, true });
        thread.join();
    } else if (std.mem.eql(u8, name, "haptic-off-thread")) {
        // safe: a pointer SDL looks up in its table of live objects and never reads through; no device lives there.
        const device: zplatform.haptic.Haptic = .fromRaw(@ptrFromInt(@alignOf(usize)));
        const thread = try std.Thread.spawn(.{}, pauseHaptic, .{device});
        thread.join();
    } else return error.UnknownCase;
}

/// A HID device handle no SDL call opened, owned by the calling thread;
/// SDL refuses it once the owner check lets a call through.
fn notOpenDevice() zplatform.hid.Device {
    // safe: a pointer SDL looks up in its table of live objects and never reads through; no device lives there.
    return .fromRaw(@ptrFromInt(@alignOf(usize)));
}

/// Uses `device` on this thread, after taking it over when `take_over`.
fn useDevice(device: *zplatform.hid.Device, take_over: bool) void {
    if (take_over) device.takeOver();
    device.setNonblocking(true) catch |failure| switch (failure) {
        // The device was never opened, so SDL refuses it; the check is
        // what the case is about.
        error.SdlFailed => {},
        else => unreachable, // unreachable: setNonblocking fails only with SdlFailed
    };
}

/// A process that ends at once, owned by the calling thread. A real one:
/// SDL keeps no table of its processes, so it reads any pointer it is given.
fn startedProcess() !zplatform.process.Process {
    const args: [:null]const ?[*:0]const u8 = if (builtin.target.os.tag == .windows)
        &.{ "cmd.exe", "/c", "exit 0" }
    else
        &.{ "/bin/sh", "-c", "exit 0" };
    return zplatform.process.create(.{ .args = args });
}

/// Waits for `process` on this thread, after taking it over when
/// `take_over`, and ends the program with 1 when it did not end with 0.
fn waitFor(process: *zplatform.process.Process, take_over: bool) void {
    if (take_over) process.takeOver();
    const exit = process.wait() catch std.process.exit(1);
    if (exit != .code or exit.code != 0) std.process.exit(1);
}

/// Pauses `device`, which checks its owner first.
fn pauseHaptic(device: zplatform.haptic.Haptic) void {
    device.pause() catch |failure| switch (failure) {
        // The device was never opened, so SDL refuses it.
        error.SdlFailed => {},
        else => unreachable, // unreachable: pause fails only with SdlFailed
    };
}

/// A wrapper SDL allows only on the main thread, which checks it first.
fn callMain() void {
    _ = zplatform.video.getNumDrivers();
}

fn checkOwner(owner: Owner) void {
    owner.check();
}

/// Releases the joystick lock, which checks it is the thread that took it.
fn unlockJoysticks(held: zplatform.joystick.Lock) void {
    held.unlock();
}

/// Releases a stream's lock, which checks it is the thread that took it.
fn unlockStream(held: zplatform.audio.StreamLock) void {
    held.unlock();
}
