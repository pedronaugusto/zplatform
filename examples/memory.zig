//! The memory seam: SDL's allocations through a Zig allocator, and its
//! counts, here used to prove a frame of polling allocates nothing.
const std = @import("std");
const zplatform = @import("zplatform");

// --- README:memory ---
const events = zplatform.events;

pub fn main() !void {
    // First, before any other SDL call. It must be thread-safe: SDL
    // allocates on its own threads too.
    try zplatform.memory.set(std.heap.smp_allocator);
    try zplatform.init(.{ .video = true });
    defer zplatform.quit();

    var buffer: [64]events.Event = undefined;
    _ = try events.drain(&buffer); // the first drain sets SDL's queue up
    const before = zplatform.memory.counts();
    for (0..100) |_| _ = try events.drain(&buffer);
    if (zplatform.memory.counts().allocations != before.allocations) return error.FrameAllocated;
}
// --- README:memory ---
