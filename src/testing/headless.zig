//! The setup every test that calls SDL makes first. It installs the memory
//! seam before SDL allocates anything, selects SDL's headless drivers
//! (`offscreen` video, `dummy` audio, `dummy` camera) through hints, which
//! override the environment, and makes the tests' thread SDL's main thread,
//! which the calls that start a thread need.
//!
//! Zig runs tests in no promised order, so each test calls `setUp` and the
//! first call does the work.

const std = @import("std");
const app = @import("../app.zig");
const c = @import("../c.zig");
const memory = @import("../memory.zig");
const vulkan_proof = @import("vulkan_proof.zig");

const Progress = enum { fresh, ready, failed };

var progress: Progress = .fresh;
/// Thread-safe, since SDL allocates on its own threads. It is never torn
/// down: SDL keeps memory (hints, per-thread storage) until the process
/// ends.
var seam_allocator: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{});

/// The process-wide setup, done once. When SDL does not count its
/// allocations, the seam is left out and `seamInstalled` says so.
pub fn setUp() !void {
    switch (progress) {
        .ready => return,
        .failed => return error.SetUpFailed,
        .fresh => {},
    }
    errdefer progress = .failed;
    memory.set(seam_allocator.allocator()) catch |err| switch (err) {
        error.CountingDisabled => {},
        else => return err,
    };
    try applyHints();
    app.setMainReady();
    progress = .ready;
}

/// Selects the headless drivers again. A test that resets every hint or
/// quits SDL calls it before it returns, since both drop the hints `setUp`
/// set.
pub fn applyHints() !void {
    const override = c.hints.SDL_HINT_OVERRIDE;
    if (!c.hints.SDL_SetHintWithPriority(c.hints.SDL_HINT_VIDEO_DRIVER, "offscreen", override)) return error.SdlFailed;
    if (!c.hints.SDL_SetHintWithPriority(c.hints.SDL_HINT_AUDIO_DRIVER, "dummy", override)) return error.SdlFailed;
    if (!c.hints.SDL_SetHintWithPriority(c.hints.SDL_HINT_CAMERA_DRIVER, "dummy", override)) return error.SdlFailed;
    try vulkan_proof.applyHint();
}

/// Whether the memory seam is installed. False when SDL was built without
/// `SDL_TRACK_ALLOCATION_COUNT`.
pub fn seamInstalled() bool {
    return memory.installed();
}

/// Why a test that counts SDL's allocations cannot run.
pub const SeamError = error{
    /// SDL does not count its allocations, so `memory.set` refused and the
    /// seam is not installed.
    AllocationCountingDisabled,
};

/// Fails, naming the cause, unless the memory seam is installed. Every
/// host the tests run on builds SDL with `SDL_TRACK_ALLOCATION_COUNT`, so a
/// seam that is missing is a fault, not a reason to skip: the SDL linked
/// was built without it, or the dynamic API (`SDL3_DYNAMIC_API`) put
/// another SDL in its place.
pub fn requireSeam() !void {
    try setUp();
    if (memory.installed()) return;
    std.debug.print(
        "zplatform tests: the memory seam is not installed because SDL does not count its allocations " ++
            "(SDL_GetNumAllocations() is {d}): the SDL linked was built without SDL_TRACK_ALLOCATION_COUNT, " ++
            "or SDL3_DYNAMIC_API substituted another SDL\n",
        .{c.stdinc.SDL_GetNumAllocations()},
    );
    return error.AllocationCountingDisabled;
}
