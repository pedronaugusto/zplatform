//! A bound on a test that waits for other threads: where a wake-up is
//! broken, the test fails instead of never ending.

const std = @import("std");
const app = @import("../app.zig");
const c = @import("../c.zig");
const thread = @import("../thread.zig");

/// How long a body may take, in sleeps of a millisecond. A right body takes
/// a small part of it: this bounds a failure and paces nothing.
const limit = 30_000;

/// Runs `body` on a thread of its own and returns what it returned, or
/// `error.Stuck` when it has not returned after `limit`. A stuck body is
/// left where it is, with everything on its stack, for the rest of the
/// process, so whatever it started keeps valid memory.
///
/// The calling thread becomes SDL's main thread if there is none yet, which
/// `thread.create` needs.
pub fn run(comptime body: fn () anyerror!void) !void {
    const Watched = struct {
        var over: std.atomic.Value(bool) = .init(false);
        var result: anyerror!void = {};

        fn work() void {
            result = body();
            thread.cleanupTls();
            over.store(true, .release);
        }
    };
    app.setMainReady();
    const worker = try std.Thread.spawn(.{}, Watched.work, .{});
    var waited: u32 = 0;
    while (!Watched.over.load(.acquire)) : (waited += 1) {
        if (waited == limit) {
            worker.detach();
            return error.Stuck;
        }
        c.timer.SDL_Delay(1);
    }
    worker.join();
    return Watched.result;
}
