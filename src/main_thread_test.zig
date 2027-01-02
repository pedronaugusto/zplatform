//! Whether SDL has its main thread, as the package asks it: the thread that
//! asks SDL, and the answer for a console, where the package starts no thread.
//! A process has one main thread for good, so the answer no is the death
//! tests' (`testing/lock_death.zig`), which have a process for each case.

const std = @import("std");
const c = @import("c.zig");
const main_thread = @import("main_thread.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;

test "SDL has its main thread once a subsystem has started, and keeps it" {
    try headless.setUp();
    if (!c.init.SDL_Init(c.init.SDL_INIT_EVENTS)) return error.SdlFailed;
    {
        defer c.init.SDL_QuitSubSystem(c.init.SDL_INIT_EVENTS);
        try expect(main_thread.isStarted());
        try expect(try main_thread.isRecorded());
    }
    try expect(try main_thread.isRecorded());
}
