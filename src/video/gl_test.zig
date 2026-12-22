const std = @import("std");
const c = @import("../c.zig");
const err = @import("../error.zig");
const init = @import("../init.zig");
const video = @import("../video.zig");
const allocation = @import("../testing/allocation.zig");
const headless = @import("../testing/headless.zig");
const windows = @import("../testing/windows.zig");

const gl = video.gl;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const stop: init.InitFlags = .{ .video = true };

fn start() !void {
    try headless.setUp();
    try init.init(.{ .video = true });
}

test "attributes SDL keeps read back what was set, and reset restores the defaults" {
    try headless.setUp();
    try start();
    defer init.quitSubSystem(stop);
    defer gl.resetAttributes();
    try gl.setAttribute(.context_major_version, 3);
    try gl.setAttribute(.context_minor_version, 3);
    try gl.setAttribute(.context_profile_mask, c.video.SDL_GL_CONTEXT_PROFILE_CORE);
    try gl.setAttribute(.context_flags, c.video.SDL_GL_CONTEXT_DEBUG_FLAG);
    try gl.setAttribute(.share_with_current_context, 1);
    try expectEqual(@as(c_int, 3), try gl.getAttribute(.context_major_version));
    try expectEqual(@as(c_int, 3), try gl.getAttribute(.context_minor_version));
    try expectEqual(@as(c_int, c.video.SDL_GL_CONTEXT_PROFILE_CORE), try gl.getAttribute(.context_profile_mask));
    try expectEqual(@as(c_int, c.video.SDL_GL_CONTEXT_DEBUG_FLAG), try gl.getAttribute(.context_flags));
    try expectEqual(@as(c_int, 1), try gl.getAttribute(.share_with_current_context));
    gl.resetAttributes();
    try expectEqual(@as(c_int, 0), try gl.getAttribute(.context_flags));
    try expectEqual(@as(c_int, 0), try gl.getAttribute(.share_with_current_context));
}

test "attributes before video fail, and one read from OpenGL fails without its library" {
    try headless.setUp();
    try expectError(error.SdlFailed, gl.setAttribute(.depth_size, 16));
    try expectError(error.SdlFailed, gl.getAttribute(.context_major_version));
    try start();
    defer init.quitSubSystem(stop);
    // The offscreen driver loads OpenGL with the first OpenGL window, not
    // before: with none, SDL cannot ask OpenGL for the framebuffer's sizes.
    try expectError(error.SdlFailed, gl.getAttribute(.red_size));
}

test "with no context, nothing is current, and what needs one fails" {
    try headless.setUp();
    try start();
    defer init.quitSubSystem(stop);
    try expectEqual(@as(?*video.Window, null), gl.getCurrentWindow());
    try expectEqual(@as(?*gl.Context, null), gl.getCurrentContext());
    try expectError(error.SdlFailed, gl.setSwapInterval(1));
    try expectError(error.SdlFailed, gl.getSwapInterval());
    try expect(!gl.extensionSupported("GL_ARB_debug_output"));
    // Making nothing current always succeeds.
    try gl.makeCurrent(null, null);
}

test "a window without opengl in its flags gets no context and no swap" {
    try headless.setUp();
    try start();
    defer init.quitSubSystem(stop);
    const window = try windows.create("no gl", 64, 64, .{});
    defer window.destroy();
    try expectError(error.SdlFailed, gl.createContext(window));
    try expect(std.mem.find(u8, err.lastError(), "isn't an OpenGL window") != null);
    try expectError(error.SdlFailed, gl.swapWindow(window));
}

/// Loads the platform's OpenGL through the offscreen driver, which goes
/// through EGL; where there is no EGL (macOS has none) this skips.
fn loadOrSkip() !void {
    gl.loadLibrary(null) catch return error.SkipZigTest;
}

test "the library loads, or fails with SDL's message where the offscreen driver has no EGL" {
    try headless.setUp();
    try start();
    defer init.quitSubSystem(stop);
    gl.loadLibrary(null) catch {
        try expect(err.lastError().len > 0);
        try expectEqual(@as(?*const anyopaque, null), gl.getProcAddress("glClear"));
        return;
    };
    defer gl.unloadLibrary();
    try expect(gl.getProcAddress("glClear") != null);
    try expectEqual(@as(?*const anyopaque, null), gl.getProcAddress("glNoSuchFunction"));
    // A second load of another library fails while one is loaded.
    try expectError(error.SdlFailed, gl.loadLibrary("/no/such/libGL.so"));
}

test "a library that does not exist does not load" {
    try headless.setUp();
    try start();
    defer init.quitSubSystem(stop);
    try expectError(error.SdlFailed, gl.loadLibrary("/no/such/libGL.so"));
}

const Swap = struct {
    window: *video.Window,

    pub fn run(self: *Swap) !void {
        try gl.swapWindow(self.window);
    }
};

test "a context is made, current, swapped without allocating, and destroyed" {
    try headless.setUp();
    try start();
    defer init.quitSubSystem(stop);
    try loadOrSkip();
    defer gl.unloadLibrary();
    const window = windows.create("gl", 64, 64, .{ .opengl = true }) catch return error.SkipZigTest;
    defer window.destroy();
    const context = gl.createContext(window) catch return error.SkipZigTest;
    try expectEqual(@as(?*gl.Context, context), gl.getCurrentContext());
    try expectEqual(@as(?*video.Window, window), gl.getCurrentWindow());
    try gl.setSwapInterval(0);
    try expectEqual(@as(c_int, 0), try gl.getSwapInterval());
    try expect(try gl.getAttribute(.red_size) > 0);
    var swap: Swap = .{ .window = window };
    try allocation.expectNone(&swap);
    try gl.makeCurrent(null, null);
    try expectEqual(@as(?*gl.Context, null), gl.getCurrentContext());
    try context.destroy();
}

test "the attribute mirror names each SDL attribute" {
    try headless.setUp();
    try expectEqual(c.video.SDL_GL_EGL_PLATFORM, @backingInt(gl.Attribute.egl_platform));
    try expectEqual(c.video.SDL_GL_RED_SIZE, @backingInt(gl.Attribute.red_size));
}
