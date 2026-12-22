//! Video for the tests that need a GPU's surfaces.

const builtin = @import("builtin");
const c = @import("../c.zig");
const hints = @import("../hints.zig");
const init = @import("../init.zig");
const headless = @import("headless.zig");
const vulkan_proof = @import("vulkan_proof.zig");

/// Starts video for the GPU API, which needs it. SDL's Metal backend
/// refuses a video driver that cannot make Metal views, as `offscreen`
/// cannot (`METAL_PrepareDriver`, `SDL_gpu_metal.m:4357-4368`), so on
/// macOS the GPU tests start `cocoa`, as a background app (no Dock icon),
/// and open no window but hidden ones. The Vulkan proof starts the
/// platform's own driver on Windows too, for its Vulkan surface, and
/// `offscreen` on Linux, where a runner has no display server. The headless
/// hints are put back for the tests after.
pub fn start() !void {
    try headless.setUp();
    defer headless.applyHints() catch {};
    if (builtin.target.os.tag == .macos) {
        try hints.set(c.hints.SDL_HINT_VIDEO_DRIVER, "cocoa", .{ .priority = .override });
        try hints.set(c.hints.SDL_HINT_MAC_BACKGROUND_APP, "1", .{ .priority = .override });
    } else if (builtin.target.os.tag == .windows and vulkan_proof.running()) {
        try hints.set(c.hints.SDL_HINT_VIDEO_DRIVER, "windows", .{ .priority = .override });
    }
    try init.init(.{ .video = true });
}
