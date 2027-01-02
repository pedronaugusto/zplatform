//! Thread rules, enforced. `main` stops a call made off SDL's main thread.
//! `Owner` records the thread that created an object and stops a call on
//! that object from any other thread.
//!
//! Both check in Debug and ReleaseSafe and compile to nothing in
//! ReleaseFast and ReleaseSmall:
//!
//! - `main` costs one call to `SDL_IsMainThread` in a safe build: an
//!   indirect jump through SDL's dynamic API, the OS's current-thread query
//!   and up to three compares. It costs nothing in a fast or small build.
//! - `Owner` holds one thread ID in a safe build, and `check` costs one
//!   current-thread query and one compare. In a fast or small build it is
//!   zero-sized and `check` is empty.
//!
//! "Main thread" is SDL's definition: the thread that initialised video,
//! else the thread that initialised events, else the first thread that
//! called `SDL_Init` or `SDL_SetMainReady` or had SDL start a thread. Until
//! one of those has happened, SDL counts every thread as main, so `main`
//! passes on any thread.

const std = @import("std");
const builtin = @import("builtin");
const c = @import("../c.zig");

/// Whether the checks run: true in Debug and ReleaseSafe, false in
/// ReleaseFast and ReleaseSmall. The mode is zplatform's own.
pub const enabled = builtin.optimize.runtimeSafety();

/// Whether the calling thread is SDL's main thread. Unlike `main`, this asks
/// SDL in every build.
pub fn isMain() bool {
    return c.init.SDL_IsMainThread();
}

/// Stops the program when called off SDL's main thread. Every wrapper of a
/// function that SDL allows only on the main thread calls it first. It is
/// empty in ReleaseFast and ReleaseSmall.
pub inline fn main() void {
    if (!enabled) return;
    if (!c.init.SDL_IsMainThread()) offMain();
}

fn offMain() noreturn {
    @branchHint(.cold);
    std.debug.panic(
        "zplatform: a function SDL allows only on the main thread was called on thread {d}",
        .{c.thread.SDL_GetCurrentThreadID()},
    );
}

/// The thread that created an object, for objects SDL binds to that thread
/// (a GPU command buffer, a renderer). A handle stores one and calls `check`
/// in every method. Zero-sized in ReleaseFast and ReleaseSmall.
pub const Owner = struct {
    id: if (enabled) c.thread.SDL_ThreadID else void,

    /// The calling thread, as the owner.
    pub fn current() Owner {
        return .{ .id = if (enabled) c.thread.SDL_GetCurrentThreadID() else {} };
    }

    /// Whether the calling thread is the owner. Always true in ReleaseFast
    /// and ReleaseSmall, where nothing is recorded.
    pub fn isCurrent(self: Owner) bool {
        if (!enabled) return true;
        return self.id == c.thread.SDL_GetCurrentThreadID();
    }

    /// Stops the program, naming both threads, when called off the owning
    /// thread. It is empty in ReleaseFast and ReleaseSmall.
    pub inline fn check(self: Owner) void {
        if (!enabled) return;
        const here = c.thread.SDL_GetCurrentThreadID();
        if (self.id != here) wrongThread(self.id, here);
    }
};

fn wrongThread(owner: c.thread.SDL_ThreadID, here: c.thread.SDL_ThreadID) noreturn {
    @branchHint(.cold);
    std.debug.panic(
        "zplatform: an object created on thread {d} was used on thread {d}; SDL binds it to the thread that created it",
        .{ owner, here },
    );
}

comptime {
    if (!enabled) std.debug.assert(@sizeOf(Owner) == 0);
}
