//! The zero-allocation check: proves that a path makes no allocation
//! through SDL's allocator once it has run once.
//!
//! It counts the requests the calling thread has SDL make of the memory seam
//! while `context.run()` runs. An SDL thread's own do not count, so one that
//! another test left running cannot fail this check; a path whose work SDL
//! shares with a thread reads `headless.counts()` on that thread as well
//! (audio_test.zig, `DeviceThread`).

const headless = @import("headless.zig");

/// Runs `context.run()` twice, and fails with `error.Allocated` when the
/// calling thread had SDL ask its allocator for memory during the second run.
/// `context` is a value or a pointer, and `run` is a `pub fn` of its type that
/// returns `void` or an error union.
///
/// The first run is a warm-up and is not counted. SDL sets some state up
/// lazily on first use, once per process or once per thread, and allocates
/// for it then. The first `SDL_GetTicks` (or `SDL_Init`) registers a hint
/// callback: four allocations, which no later call repeats until `SDL_Quit`
/// (`SDL_InitTicks`, SDL's src/timer/SDL_timer.c:605). A path that runs every frame has paid for
/// that before the frames that matter, so the check counts the path as it
/// runs from then on. Because the tests run in a random order, counting the
/// first run would also make the result depend on whether another test had
/// already paid. An allocation the path makes on every run is made in the
/// second run too, and fails the check. What the warm-up cannot tell apart
/// is a path that allocates only now and then (a buffer that grows by
/// doubling): the check proves that the second run made no allocation, not
/// that no later run will.
///
/// The count goes through the memory seam. When the seam is not installed
/// (SDL built without `SDL_TRACK_ALLOCATION_COUNT`) nothing can be counted,
/// and the check fails with `error.AllocationCountingDisabled` rather than
/// pass or skip.
pub fn expectNone(context: anytype) !void {
    try headless.requireSeam();
    try runOnce(context);
    const before = headless.counts().allocations;
    try runOnce(context);
    if (headless.counts().allocations != before) return error.Allocated;
}

fn runOnce(context: anytype) !void {
    const Context = @TypeOf(context);
    const Child = switch (@typeInfo(Context)) {
        .pointer => |pointer| pointer.child,
        else => Context,
    };
    const Returned = @typeInfo(@TypeOf(Child.run)).@"fn".return_type.?;
    if (@typeInfo(Returned) == .error_union) try context.run() else context.run();
}
