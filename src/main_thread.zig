//! Whether SDL has recorded its main thread. Internal: a wrapper of a call
//! that would record its caller asks here first.
//!
//! SDL records its main thread once in the life of the process: the first
//! thread to call `SDL_Init` or `SDL_SetMainReady`, or to have SDL start a
//! thread for it (`SDL_InitMainThread`, SDL's src/SDL.c:292, called from
//! src/thread/SDL_thread.c:377). The last is a trap. Where another thread
//! than the program's own main one starts a thread before SDL is
//! initialised, SDL takes it for the main thread, and every later call that
//! belongs on the main thread is on the wrong one.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const err = @import("error.zig");
const target = @import("target.zig");
const thread_class = @import("thread/class.zig");

const Record = enum(u8) { unknown, made };

/// `made` once SDL is known to have a main thread, which it then keeps,
/// through `zplatform.quit` too.
var record: aegis.Atomic(Record) = .init(.unknown);

/// Notes that SDL has its main thread: `zplatform.init` and
/// `app.setMainReady` call it once SDL has recorded their caller.
pub fn made() void {
    record.store(.made, .release);
}

/// Whether SDL has recorded its main thread. It asks SDL, so a program that
/// starts SDL through the raw layer or from C is seen too.
///
/// SDL answers "yes, main" both to the main thread and, with none recorded,
/// to every thread. Where the caller gets that answer, a second thread, made
/// for the question and ended before this returns, asks as well: two threads
/// are both main only while there is no record. The answer yes is kept, so
/// this happens once in a program that starts SDL first. Fails when the
/// system starts no thread.
///
/// On a console the package starts no thread of its own, and SDL's would be
/// what makes the record. There the answer is whether SDL has a subsystem
/// started, which is no for a program that called `SDL_SetMainReady` or
/// `SDL_Init(0)` past the package.
pub fn isRecorded() err.Error!bool {
    if (record.load(.acquire) == .made) return true;
    if (comptime !target.std_threads) return isStarted();
    if (thread_class.isMain()) {
        var other_is_main = true;
        const other = std.Thread.spawn(.{}, ask, .{&other_is_main}) catch {
            err.setError("the system started no thread to ask SDL for its main thread", .{});
            return error.SdlFailed;
        };
        other.join();
        if (other_is_main) return false;
    }
    record.store(.made, .release);
    return true;
}

/// Whether SDL has a subsystem started, which takes a main thread.
pub fn isStarted() bool {
    return c.init.SDL_WasInit(0) != 0;
}

fn ask(answer: *bool) void {
    answer.* = thread_class.isMain();
}
