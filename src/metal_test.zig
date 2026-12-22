const std = @import("std");
const builtin = @import("builtin");
const init = @import("init.zig");
const metal = @import("metal.zig");
const gpu_video = @import("testing/gpu_video.zig");
const headless = @import("testing/headless.zig");
const windows = @import("testing/windows.zig");

const expectError = std.testing.expectError;

const video: init.Flags = .{ .video = true };

test "the offscreen driver has no Metal views, so making one fails" {
    try headless.setUp();
    try init.initSubSystem(video);
    defer init.quitSubSystem(video);
    const window = try windows.create("zplatform metal test", 16, 16, .{});
    defer window.destroy();
    try expectError(error.SdlFailed, metal.createView(window));
}

test "a Metal view in a hidden window has a layer, and is destroyed" {
    try headless.setUp();
    if (builtin.target.os.tag != .macos) return error.SkipZigTest;
    try gpu_video.start();
    defer init.quitSubSystem(video);
    const window = try windows.create("zplatform metal test", 16, 16, .{ .hidden = true });
    defer window.destroy();
    const view = try metal.createView(window);
    defer view.destroy();
    _ = try view.getLayer();
}
