//! The death tests of the thread checks: a main-thread-only call made on
//! another thread, and an object used off the thread that created it, must
//! stop the process in Debug and ReleaseSafe, naming what happened. In
//! ReleaseFast and ReleaseSmall the same calls must run through, since the
//! checks are compiled out there.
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
};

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
    } else return error.UnknownCase;
}

/// A wrapper SDL allows only on the main thread, which checks it first.
fn callMain() void {
    _ = zplatform.video.getNumDrivers();
}

fn checkOwner(owner: Owner) void {
    owner.check();
}
