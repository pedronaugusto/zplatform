const std = @import("std");
const c = @import("../c.zig");
const allocation = @import("allocation.zig");
const headless = @import("headless.zig");
const memory = @import("../memory.zig");

const Allocates = struct {
    pub fn run(_: Allocates) !void {
        const block = c.stdinc.SDL_malloc(8) orelse return error.SdlFailed;
        c.stdinc.SDL_free(block);
    }
};

const Quiet = struct {
    ticks: u64 = 0,
    pub fn run(self: *Quiet) void {
        self.ticks = c.timer.SDL_GetTicks();
        _ = c.init.SDL_IsMainThread();
    }
};

/// Allocates on the run numbered `on` (0 for the first), and on no other.
const AllocatesOnce = struct {
    on: u8,
    runs: u8 = 0,
    pub fn run(self: *AllocatesOnce) !void {
        defer self.runs += 1;
        if (self.runs != self.on) return;
        const block = c.stdinc.SDL_malloc(8) orelse return error.SdlFailed;
        c.stdinc.SDL_free(block);
    }
};

test "a path that asks SDL's allocator for memory fails the check, even when it frees it again" {
    try headless.setUp();
    allocation.expectNone(Allocates{}) catch |err| switch (err) {
        error.Allocated => return,
        else => return err,
    };
    return error.AllocationNotSeen;
}

test "a path that does not allocate passes the check" {
    try headless.setUp();
    var quiet: Quiet = .{};
    try allocation.expectNone(&quiet);
}

test "the check counts the second run: an allocation on the first is a warm-up, on the second a failure" {
    try headless.setUp();
    var first: AllocatesOnce = .{ .on = 0 };
    try allocation.expectNone(&first);
    if (first.runs != 2) return error.NotRunTwice;

    var second: AllocatesOnce = .{ .on = 1 };
    allocation.expectNone(&second) catch |err| switch (err) {
        error.Allocated => return,
        else => return err,
    };
    return error.AllocationNotSeen;
}

/// Allocates on a thread of its own, and is done before `run` returns.
const AllocatesElsewhere = struct {
    pub fn run(_: AllocatesElsewhere) !void {
        const thread = try std.Thread.spawn(.{}, work, .{});
        thread.join();
    }

    fn work() void {
        c.stdinc.SDL_free(c.stdinc.SDL_malloc(8));
    }
};

test "another thread's allocation is not counted" {
    try headless.requireSeam();
    const before = memory.counts().allocations;
    try allocation.expectNone(AllocatesElsewhere{});
    try std.testing.expect(memory.counts().allocations >= before + 2);
}
