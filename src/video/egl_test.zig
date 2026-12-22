const std = @import("std");
const c = @import("../c.zig");
const callback = @import("../callback.zig");
const init = @import("../init.zig");
const video = @import("../video.zig");
const headless = @import("../testing/headless.zig");
const windows = @import("../testing/windows.zig");

const egl = video.egl;

const expectEqual = std.testing.expectEqual;
const expectEqualSlices = std.testing.expectEqualSlices;
const expectError = std.testing.expectError;

const stop: init.InitFlags = .{ .video = true };

fn start() !void {
    try headless.setUp();
    try init.init(.{ .video = true });
}

test "with no EGL loaded, the getters fail and nothing resolves" {
    try headless.setUp();
    try start();
    defer init.quitSubSystem(stop);
    const window = try windows.create("egl", 64, 64, .{});
    defer window.destroy();
    try expectError(error.SdlFailed, egl.getCurrentDisplay());
    try expectError(error.SdlFailed, egl.getCurrentConfig());
    try expectError(error.SdlFailed, egl.getWindowSurface(window));
    try expectEqual(@as(?*const anyopaque, null), egl.getProcAddress("eglQueryString"));
}

test "an attribute list is SDL's memory, ending in EGL_NONE" {
    try headless.setUp();
    const ints = egl.attributeList(c.video.SDL_EGLint, &.{ 0x3098, 3 }).?;
    defer c.stdinc.SDL_free(ints);
    try expectEqualSlices(c.video.SDL_EGLint, &.{ 0x3098, 3, egl.none }, ints[0..3]);
    const empty = egl.attributeList(c.video.SDL_EGLAttrib, &.{}).?;
    defer c.stdinc.SDL_free(empty);
    try expectEqual(@as(c.video.SDL_EGLAttrib, egl.none), empty[0]);
}

const Attributes = struct {
    platform_calls: u32 = 0,
    context_calls: u32 = 0,
    config: ?*anyopaque = null,

    pub fn platformAttributes(self: *Attributes) ?[*]c.video.SDL_EGLAttrib {
        self.platform_calls += 1;
        return egl.attributeList(c.video.SDL_EGLAttrib, &.{});
    }

    pub fn contextAttributes(self: *Attributes, display: ?*anyopaque, config: ?*anyopaque) ?[*]c.video.SDL_EGLint {
        _ = display;
        self.context_calls += 1;
        self.config = config;
        return null;
    }
};

test "attribute callbacks are held until removed, and call the context's methods as SDL would" {
    try headless.setUp();
    try start();
    defer init.quitSubSystem(stop);
    const baseline = callback.live();
    var attributes: Attributes = .{};
    const callbacks = egl.setAttributeCallbacks(&attributes);
    try expectEqual(@as(?callback.Token(c.video.SDL_EGLIntArrayCallback), null), callbacks.surface);
    if (baseline) |count| try expectEqual(count + 2, callback.live().?);

    // The thunks SDL holds, called as SDL calls them.
    const platform = callbacks.platform.?;
    const list = platform.function(platform.userdata).?;
    c.stdinc.SDL_free(list);
    const context = callbacks.context.?;
    var config: u8 = 0;
    try expectEqual(@as(?[*]c.video.SDL_EGLint, null), context.function(context.userdata, null, &config));
    try expectEqual(@as(u32, 1), attributes.platform_calls);
    try expectEqual(@as(u32, 1), attributes.context_calls);
    try expectEqual(@as(?*anyopaque, &config), attributes.config);

    callbacks.remove();
    try expectEqual(baseline, callback.live());
}

test "callbacks set before video starts are kept by no one, and remove still balances" {
    try headless.setUp();
    const baseline = callback.live();
    var attributes: Attributes = .{};
    const callbacks = egl.setAttributeCallbacks(&attributes);
    callbacks.remove();
    try expectEqual(baseline, callback.live());
}
