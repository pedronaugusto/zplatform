//! What SDL's dynamic API costs a call (docs/design.md §2, docs/frame.md).
//!
//! SDL builds with its dynamic API on: each public function, `SDL_GetVersion`
//! say, is a stub that loads the function's entry from SDL's jump table and
//! jumps to it, and the implementation is compiled under the name
//! `SDL_GetVersion_REAL` (`src/dynapi/SDL_dynapi.c`, `SDL_dynapi_overrides.h`).
//! A static SDL keeps that name an ordinary external symbol, so this program
//! links both and calls each the same way, from the same loop:
//!
//! - `public`: SDL's public name, as `zplatform.c` and every wrapper call it,
//!   which is the stub and its indirect jump, then the implementation;
//! - `direct`: the implementation itself, as a build with no dynamic API
//!   would call it.
//!
//! The difference between the two rows of a function is the jump's cost. Two
//! functions are measured: `SDL_GetVersion`, which returns a constant, so the
//! call is almost all there is, and `SDL_GetTicksNS`, a real per-frame call
//! that reads the clock. A fifth row calls `SDL_GetTicksNS` through the Zig
//! API (`timer.getTicksNs`), which must cost what the raw call does.
//!
//! The loop calls one function many times from one call site, so the branch
//! predictor learns the jump's target at once: this is the jump's cost when
//! it is predicted, its floor. A program whose calls into SDL are many and
//! scattered can pay more, by a mispredicted indirect branch now and then.
//!
//! `zig build bench` runs it in ReleaseFast, SDL included, and each row is
//! shakedown's median of 31 samples, each a batch of at least a millisecond.

const std = @import("std");
const shakedown = @import("shakedown");
const zplatform = @import("zplatform");

const c = zplatform.c;
const measuring = shakedown.bench;

// SDL's own implementations, under the names its dynamic API gives them.
extern fn SDL_GetVersion_REAL() c_int;
extern fn SDL_GetTicksNS_REAL() u64;

const Context = struct {};

const Error = error{};

fn versionPublic(_: *Context, count: u64) Error!void {
    for (0..count) |_| std.mem.doNotOptimizeAway(c.version.SDL_GetVersion());
}

fn versionDirect(_: *Context, count: u64) Error!void {
    for (0..count) |_| std.mem.doNotOptimizeAway(SDL_GetVersion_REAL());
}

fn ticksPublic(_: *Context, count: u64) Error!void {
    for (0..count) |_| std.mem.doNotOptimizeAway(c.timer.SDL_GetTicksNS());
}

fn ticksDirect(_: *Context, count: u64) Error!void {
    for (0..count) |_| std.mem.doNotOptimizeAway(SDL_GetTicksNS_REAL());
}

fn ticksApi(_: *Context, count: u64) Error!void {
    for (0..count) |_| std.mem.doNotOptimizeAway(zplatform.timer.getTicksNs());
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const options = try measuring.Options.fromArguments(args[1..]);
    // Both names reach the same implementation: a jump table that pointed
    // anywhere else (an SDL substituted through SDL3_DYNAMIC_API) would make
    // the comparison meaningless.
    if (c.version.SDL_GetVersion() != SDL_GetVersion_REAL()) return error.NotTheSameSdl;
    var context: Context = .{};
    var buffer: [4096]u8 = undefined;
    var output = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const rows = [_]measuring.Row(Context, Error){
        .{ .name = "SDL_GetVersion/public", .unit = "call", .run = versionPublic },
        .{ .name = "SDL_GetVersion/direct", .unit = "call", .run = versionDirect },
        .{ .name = "SDL_GetTicksNS/public", .unit = "call", .run = ticksPublic },
        .{ .name = "SDL_GetTicksNS/direct", .unit = "call", .run = ticksDirect },
        .{ .name = "SDL_GetTicksNS/api", .unit = "call", .run = ticksApi },
    };
    try measuring.run(Error, init.gpa, init.io, &output.interface, &context, &rows, .{ .commit = @import("preflight_bench_options").commit }, options);
    try output.interface.flush();
}
