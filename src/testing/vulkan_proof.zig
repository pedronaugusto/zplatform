//! Whether this run of the tests is the Vulkan proof.
//!
//! The build's `gpu-vulkan` step runs the GPU and Vulkan tests once more,
//! and names a software Vulkan driver (SwiftShader) for SDL to load. In
//! that run the tests ask for SDL's Vulkan backend by name, and a test that
//! would skip fails: a proof that skips proves nothing.

const std = @import("std");
const c = @import("../c.zig");

/// The variable the `gpu-vulkan` step sets, to the driver's path.
const variable = "ZPLATFORM_VULKAN_PROOF";

pub fn running() bool {
    return std.testing.environ.containsUnempty(std.testing.allocator, variable) catch |e|
        std.debug.panic("reading {s}: {t}", .{ variable, e });
}

/// Points SDL at the proof's driver; does nothing in any other run. SDL
/// loads the library a hint names in the place of the Vulkan loader, and a
/// driver that exports `vkGetInstanceProcAddr`, as SwiftShader does, serves
/// as one. So no loader takes part, nor the environment it reads, which it
/// ignores in an elevated process, as a hosted Windows job is.
pub fn applyHint() !void {
    const gpa = std.testing.allocator;
    const path = std.testing.environ.getAlloc(gpa, variable) catch |e| switch (e) {
        error.EnvironmentVariableMissing => return,
        else => return e,
    };
    defer gpa.free(path);
    const text = try gpa.dupeSentinel(u8, path, 0);
    defer gpa.free(text);
    if (!c.hints.SDL_SetHintWithPriority(c.hints.SDL_HINT_VULKAN_LIBRARY, text, c.hints.SDL_HINT_OVERRIDE)) return error.SdlFailed;
}

/// The error of a test that cannot run on this host, with why printed: a
/// skip, or a failure in the proof.
pub fn skip(comptime why: []const u8, args: anytype) error{ SkipZigTest, SkippedInVulkanProof } {
    std.debug.print("zplatform: " ++ why ++ "\n", args);
    return if (running()) error.SkippedInVulkanProof else error.SkipZigTest;
}
