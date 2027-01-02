//! The predicates behind the thread checks, tested in the test runner. A
//! check that fires ends its process, so the firing itself is proved by the
//! death tests in `testing/thread_death.zig`, which run each case in a child.

const std = @import("std");
const c = @import("../c.zig");
const thread_class = @import("class.zig");
const headless = @import("../testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

fn recordIsMain(result: *bool) void {
    result.* = thread_class.isMain();
}

test "once SDL knows its main thread, a spawned thread is not it" {
    try headless.setUp();
    if (!c.init.SDL_Init(c.init.SDL_INIT_EVENTS)) return error.SdlFailed;
    defer c.init.SDL_QuitSubSystem(c.init.SDL_INIT_EVENTS);

    try expect(thread_class.isMain());
    thread_class.main(); // the test's own thread: passes

    var spawned_is_main = true;
    const thread = try std.Thread.spawn(.{}, recordIsMain, .{&spawned_is_main});
    thread.join();
    try expect(!spawned_is_main);
}

fn recordIsCurrent(owner: thread_class.Owner, result: *bool) void {
    result.* = owner.isCurrent();
}

test "an owner is current on the thread that made it and, in safe builds, on no other" {
    try headless.setUp();
    const owner = thread_class.Owner.current();
    try expect(owner.isCurrent());
    owner.check(); // the owning thread: passes

    var elsewhere = true;
    const thread = try std.Thread.spawn(.{}, recordIsCurrent, .{ owner, &elsewhere });
    thread.join();
    // Fast and small builds record nothing, so every thread passes there.
    try expectEqual(!thread_class.enabled, elsewhere);
}

test "the checks are on in Debug and ReleaseSafe, and cost nothing in ReleaseFast and ReleaseSmall" {
    try headless.setUp();
    const optimize = @import("builtin").optimize;
    const safe = optimize == .debug or optimize == .safe;
    try expectEqual(safe, thread_class.enabled);
    if (safe) {
        try expectEqual(@sizeOf(c.thread.SDL_ThreadID), @sizeOf(thread_class.Owner));
    } else {
        try expectEqual(@as(usize, 0), @sizeOf(thread_class.Owner));
    }
}
