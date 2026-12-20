const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const err = @import("error.zig");
const init = @import("init.zig");
const memory = @import("memory.zig");
const pixels = @import("pixels.zig");
const properties = @import("properties.zig");
const render = @import("render.zig");
const surface = @import("surface.zig");
const video = @import("video.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");
const windows = @import("testing/windows.zig");

const Renderer = render.Renderer;
const Texture = render.Texture;
const Surface = surface.Surface;
const Color = pixels.Color;
const FRect = c.rect.SDL_FRect;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

test {
    try headless.setUp();
    _ = @import("render/renderer_test.zig");
    _ = @import("render/bounds_test.zig");
}

const black: Color = .{ .r = 0, .g = 0, .b = 0, .a = 255 };
const red: Color = .{ .r = 255, .g = 0, .b = 0, .a = 255 };
const green: Color = .{ .r = 0, .g = 255, .b = 0, .a = 255 };
const blue: Color = .{ .r = 0, .g = 0, .b = 255, .a = 255 };
const white: Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };

const stop: init.Flags = .{ .video = true };

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    const message = err.lastError();
    if (std.mem.find(u8, message, needle) == null) {
        std.debug.print("SDL's message \"{s}\" does not contain \"{s}\"\n", .{ message, needle });
        return error.TestUnexpectedMessage;
    }
}

/// The color at `x`, `y` of what `renderer` drew, read back through
/// `readPixels` of that one pixel.
fn pixelAt(renderer: *Renderer, x: c_int, y: c_int) !Color {
    const read = try renderer.readPixels(.{ .x = x, .y = y, .w = 1, .h = 1 });
    defer read.destroy();
    return read.readPixel(0, 0);
}

/// A 2x2 texture: red, green on top; blue, white below.
fn quadTexture(renderer: *Renderer) !*Texture {
    const image = try Surface.create(2, 2, .argb8888);
    defer image.destroy();
    try image.writePixel(0, 0, red);
    try image.writePixel(1, 0, green);
    try image.writePixel(0, 1, blue);
    try image.writePixel(1, 1, white);
    const texture = try renderer.createTextureFromSurface(image);
    errdefer texture.destroy();
    try texture.setScaleMode(.nearest);
    return texture;
}

/// Draws the scene the read-back tests check on a 16x16 output: a black
/// clear, a red fill at 2,2 of 3x3, a green line along row 10 from x 1 to
/// 6, and the 2x2 texture scaled to 4x4 at 8,2.
fn drawScene(renderer: *Renderer, texture: *Texture) !void {
    try renderer.setDrawColor(black);
    try renderer.clear();
    try renderer.setDrawColor(red);
    try renderer.renderFillRect(.{ .x = 2, .y = 2, .w = 3, .h = 3 });
    try renderer.setDrawColor(green);
    try renderer.renderLine(1, 10, 6, 10);
    try renderer.renderTexture(texture, null, .{ .x = 8, .y = 2, .w = 4, .h = 4 });
}

/// Checks the scene `drawScene` drew.
fn expectScene(renderer: *Renderer) !void {
    // The clear.
    try expectEqual(black, try pixelAt(renderer, 0, 0));
    try expectEqual(black, try pixelAt(renderer, 15, 15));
    // The fill, and its edges.
    try expectEqual(red, try pixelAt(renderer, 2, 2));
    try expectEqual(red, try pixelAt(renderer, 4, 4));
    try expectEqual(black, try pixelAt(renderer, 5, 5));
    try expectEqual(black, try pixelAt(renderer, 1, 2));
    // The line, both ends included.
    try expectEqual(green, try pixelAt(renderer, 1, 10));
    try expectEqual(green, try pixelAt(renderer, 6, 10));
    try expectEqual(black, try pixelAt(renderer, 7, 10));
    try expectEqual(black, try pixelAt(renderer, 3, 11));
    // The texture, each texel 2x2.
    try expectEqual(red, try pixelAt(renderer, 8, 2));
    try expectEqual(red, try pixelAt(renderer, 9, 3));
    try expectEqual(green, try pixelAt(renderer, 10, 2));
    try expectEqual(blue, try pixelAt(renderer, 8, 4));
    try expectEqual(white, try pixelAt(renderer, 11, 5));
    try expectEqual(black, try pixelAt(renderer, 12, 2));
}

test "the drivers list the software renderer, and past the end is null" {
    try headless.setUp();
    const count = render.getNumDrivers();
    try expect(count > 0);
    var software = false;
    var i: c_int = 0;
    while (i < count) : (i += 1) {
        const name = render.getDriver(i) orelse return error.TestUnexpectedNull;
        software = software or std.mem.eql(u8, name, render.software_renderer);
    }
    try expect(software);
    try expectEqual(@as(?[:0]const u8, null), render.getDriver(count));
    try expectEqual(@as(?[:0]const u8, null), render.getDriver(-1));
}

test "a software renderer draws into its surface: a clear, a fill, a line and a textured quad read back" {
    try headless.setUp();
    const target = try Surface.create(16, 16, .argb8888);
    defer target.destroy();
    const renderer = try render.createSoftwareRenderer(target);
    defer renderer.destroy();
    try expectEqualStrings(render.software_renderer, try renderer.getName());
    try expectEqual(@as(?*video.Window, null), renderer.getWindow());
    try expectEqual(video.Size{ .w = 16, .h = 16 }, try renderer.getOutputSize());
    try expectEqual(video.Size{ .w = 16, .h = 16 }, try renderer.getCurrentOutputSize());
    const props = try renderer.getProperties();
    try expectEqual(@as(?*anyopaque, target.toRaw()), props.get(.SDL_PROP_RENDERER_SURFACE_POINTER, null));

    const texture = try quadTexture(renderer);
    defer texture.destroy();
    try expectEqual(renderer, try texture.getRenderer());
    try drawScene(renderer, texture);
    try expectScene(renderer);

    // present flushes into the surface itself.
    try renderer.present();
    try expectEqual(red, try target.readPixel(3, 3));
    try expectEqual(green, try target.readPixel(4, 10));
    try expectEqual(white, try target.readPixel(10, 4));
}

test "a window renderer on the offscreen driver draws and reads back, and is the window's" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(stop);
    const window = try windows.create("zplatform render test", 16, 16, .{});
    defer window.destroy();
    try expectEqual(@as(?*Renderer, null), render.getRenderer(window));

    const renderer = try render.createRenderer(window, render.software_renderer);
    defer renderer.destroy();
    try expectEqual(@as(?*Renderer, renderer), render.getRenderer(window));
    try expectEqual(@as(?*video.Window, window), renderer.getWindow());
    try expectEqualStrings(render.software_renderer, try renderer.getName());
    try expectEqual(video.Size{ .w = 16, .h = 16 }, try renderer.getOutputSize());
    const props = try renderer.getProperties();
    try expectEqual(@as(?*anyopaque, window.toRaw()), props.get(.SDL_PROP_RENDERER_WINDOW_POINTER, null));

    const texture = try quadTexture(renderer);
    defer texture.destroy();
    try drawScene(renderer, texture);
    try expectScene(renderer);
    try renderer.present();
}

test "creating a renderer fails for a driver that does not exist and for a window that has one" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(stop);
    const window = try windows.create("zplatform render test", 16, 16, .{});
    defer window.destroy();
    try expectError(error.SdlFailed, render.createRenderer(window, "no-such-driver"));
    try expectMessage("no-such-driver");
    const renderer = try render.createRenderer(window, render.software_renderer);
    defer renderer.destroy();
    try expectError(error.SdlFailed, render.createRenderer(window, render.software_renderer));
    try expectMessage("already associated");
}

test "a renderer from properties takes its surface and driver by SDL's names" {
    try headless.setUp();
    const target = try Surface.create(8, 8, .argb8888);
    defer target.destroy();
    const props = try properties.Properties.create();
    defer props.destroy();
    try props.set(.SDL_PROP_RENDERER_CREATE_SURFACE_POINTER, target.toRaw());
    try props.set(.SDL_PROP_RENDERER_CREATE_NAME_STRING, render.software_renderer);
    const renderer = try render.createRendererWithProperties(props);
    defer renderer.destroy();
    try expectEqualStrings(render.software_renderer, try renderer.getName());
    try expectEqual(video.Size{ .w = 8, .h = 8 }, try renderer.getOutputSize());

    // With neither a window nor a surface, the software driver has nothing
    // to draw to.
    const empty = try properties.Properties.create();
    defer empty.destroy();
    try empty.set(.SDL_PROP_RENDERER_CREATE_NAME_STRING, render.software_renderer);
    try expectError(error.SdlFailed, render.createRendererWithProperties(empty));
}

test "a window and its renderer in one call, or neither" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(stop);
    const windows_before = try video.getWindows();
    const before = windows_before.items.len;
    windows_before.deinit();
    if (builtin.target.os.tag == .macos) {
        // On macOS SDL gives a window with no graphics API OpenGL, which
        // the offscreen driver has only through EGL, which macOS lacks:
        // the window fails, and nothing is left.
        try expectError(error.SdlFailed, render.createWindowAndRenderer("zplatform render test", 16, 16, .{ .hidden = true }));
    } else {
        const pair = try render.createWindowAndRenderer("zplatform render test", 16, 16, .{ .hidden = true });
        defer pair.window.destroy();
        defer pair.renderer.destroy();
        try expectEqual(@as(?*Renderer, pair.renderer), render.getRenderer(pair.window));
        try expect(pair.window.getFlags().hidden);
    }
    const windows_after = try video.getWindows();
    defer windows_after.deinit();
    if (builtin.target.os.tag == .macos) try expectEqual(before, windows_after.items.len);
}

test "the backends' own objects are null or refused on the software renderer" {
    try headless.setUp();
    const target = try Surface.create(8, 8, .argb8888);
    defer target.destroy();
    const renderer = try render.createSoftwareRenderer(target);
    defer renderer.destroy();
    try expectEqual(@as(?*c.gpu.SDL_GPUDevice, null), renderer.getGpuDevice());
    try expectEqual(@as(?*anyopaque, null), renderer.getMetalLayer());
    try expectEqual(@as(?*anyopaque, null), renderer.getMetalCommandEncoder());
    try expectError(error.SdlFailed, renderer.addVulkanSemaphores(0, 0, 0));
    try renderer.flush();
}

/// A pointer to stand for a GPU object SDL refuses before reading.
fn fakeGpu(comptime T: type) *T {
    // safe: SDL checks the renderer's GPU device and fails before it reads through this pointer.
    return @ptrFromInt(@alignOf(usize));
}

test "a GPU render state is refused on a renderer that is not over the GPU API, and too long a list never reaches SDL" {
    try headless.setUp();
    const target = try Surface.create(8, 8, .argb8888);
    defer target.destroy();
    const renderer = try render.createSoftwareRenderer(target);
    defer renderer.destroy();
    const shader = fakeGpu(c.gpu.SDL_GPUShader);
    try expectError(error.SdlFailed, renderer.createGpuRenderState(.{ .fragment_shader = shader }));
    try expectMessage("GPU device");

    const texture = fakeGpu(c.gpu.SDL_GPUTexture);
    const one = [_]?*c.gpu.SDL_GPUTexture{texture};
    const too_many = @as([*]const ?*c.gpu.SDL_GPUTexture, &one)[0 .. @as(usize, std.math.maxInt(i32)) + 1];
    try expectError(error.TooLong, renderer.createGpuRenderState(.{ .fragment_shader = shader, .storage_textures = too_many }));
    // A null state puts SDL's own shaders back.
    try renderer.setGpuRenderState(null);
}

test "the steady frame allocates nothing: a clear, fills of up to 7 rects, a texture copy, geometry and present" {
    try headless.requireSeam();
    const target = try Surface.create(32, 32, .argb8888);
    defer target.destroy();
    const renderer = try render.createSoftwareRenderer(target);
    defer renderer.destroy();
    const texture = try quadTexture(renderer);
    defer texture.destroy();
    var frame: Frame = .{ .renderer = renderer, .texture = texture };
    try allocation.expectNone(&frame);
    try expectEqual(red, try target.readPixel(1, 1));
}

test "a window renderer's present allocates twice and frees twice on a video driver that has no size in pixels of its own" {
    try headless.requireSeam();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(stop);
    const window = try windows.create("zplatform render test", 32, 32, .{});
    defer window.destroy();
    const renderer = try render.createRenderer(window, render.software_renderer);
    defer renderer.destroy();
    const texture = try quadTexture(renderer);
    defer texture.destroy();

    // Up to the queue's flush, the frame is the steady one: nothing.
    var drawn: Frame = .{ .renderer = renderer, .texture = texture, .end = .flush };
    try allocation.expectNone(&drawn);

    // present asks the window its size in pixels (SDL_UpdateWindowSurface,
    // SDL_video.c:3758). The offscreen driver, as X11 and KMSDRM, has no
    // size of its own to give, so SDL works it out from the window's
    // display (SDL_video.c:3320), and SDL_GetDisplayForWindow sets a window
    // property on every call (SDL_video.c:1791): a property and its key,
    // allocated, and the last ones freed. Cocoa, Windows and Wayland give
    // the size themselves and skip it.
    var presented: Frame = .{ .renderer = renderer, .texture = texture };
    try presented.run();
    const before = memory.counts();
    try presented.run();
    const after = memory.counts();
    try expectEqual(@as(u64, 2), after.allocations - before.allocations);
    try expectEqual(@as(u64, 2), after.frees - before.frees);
    try expectEqual(before.live, after.live);
}

/// One frame of the zero-allocation tests.
const Frame = struct {
    renderer: *Renderer,
    texture: *Texture,
    rects: usize = 7,
    blend: @import("blend_mode.zig").BlendMode = .none,
    end: enum { present, flush } = .present,

    const all_rects = [_]FRect{
        .{ .x = 0, .y = 0, .w = 2, .h = 2 },  .{ .x = 3, .y = 0, .w = 2, .h = 2 },  .{ .x = 6, .y = 0, .w = 2, .h = 2 },
        .{ .x = 9, .y = 0, .w = 2, .h = 2 },  .{ .x = 12, .y = 0, .w = 2, .h = 2 }, .{ .x = 15, .y = 0, .w = 2, .h = 2 },
        .{ .x = 18, .y = 0, .w = 2, .h = 2 }, .{ .x = 21, .y = 0, .w = 2, .h = 2 },
    };

    pub fn run(self: *Frame) !void {
        const renderer = self.renderer;
        try renderer.setDrawColor(black);
        try renderer.clear();
        try renderer.setDrawColor(red);
        try renderer.setDrawBlendMode(self.blend);
        try renderer.renderFillRects(all_rects[0..self.rects]);
        try renderer.renderTexture(self.texture, null, .{ .x = 4, .y = 4, .w = 2, .h = 2 });
        const vertices = [_]render.Vertex{
            .{ .position = .{ .x = 10, .y = 10 }, .color = .{ .r = 0, .g = 0, .b = 1, .a = 0.5 }, .tex_coord = .{ .x = 0, .y = 0 } },
            .{ .position = .{ .x = 20, .y = 10 }, .color = .{ .r = 0, .g = 0, .b = 1, .a = 0.5 }, .tex_coord = .{ .x = 0, .y = 0 } },
            .{ .position = .{ .x = 10, .y = 20 }, .color = .{ .r = 0, .g = 0, .b = 1, .a = 0.5 }, .tex_coord = .{ .x = 0, .y = 0 } },
        };
        try renderer.renderGeometry(null, &vertices, null);
        switch (self.end) {
            .present => try renderer.present(),
            .flush => try renderer.flush(),
        }
    }
};

test "a fill of 8 rects or more allocates on every call: SDL scales them into a buffer from its allocator" {
    try headless.requireSeam();
    const target = try Surface.create(32, 32, .argb8888);
    defer target.destroy();
    const renderer = try render.createSoftwareRenderer(target);
    defer renderer.destroy();
    const texture = try quadTexture(renderer);
    defer texture.destroy();
    var frame: Frame = .{ .renderer = renderer, .texture = texture, .rects = 8 };
    try expectError(error.Allocated, allocation.expectNone(&frame));
    // Once per call, whatever the frame before: warm it, then count.
    try frame.run();
    const before = memory.counts();
    try frame.run();
    const after = memory.counts();
    try expectEqual(@as(u64, 1), after.allocations - before.allocations);
    try expectEqual(before.live, after.live);
}

test "blended geometry on the software renderer allocates a surface per triangle on every frame" {
    try headless.requireSeam();
    const target = try Surface.create(32, 32, .argb8888);
    defer target.destroy();
    const renderer = try render.createSoftwareRenderer(target);
    defer renderer.destroy();
    const texture = try quadTexture(renderer);
    defer texture.destroy();
    var frame: Frame = .{ .renderer = renderer, .texture = texture, .blend = .blend };
    try expectError(error.Allocated, allocation.expectNone(&frame));
}
