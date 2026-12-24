const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const events = @import("events.zig");
const gpu = @import("gpu.zig");
const hints = @import("hints.zig");
const init = @import("init.zig");
const pixels = @import("pixels.zig");
const properties = @import("properties.zig");
const PropertyGroup = @import("property_group.zig").PropertyGroup;
const render = @import("render.zig");
const creation = @import("render/options.zig");
const gpu_state = @import("render/gpu_state.zig");
const surface = @import("surface.zig");
const video = @import("video.zig");
const allocation = @import("testing/allocation.zig");
const creation_properties = @import("testing/creation_properties.zig");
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

const stop: init.InitFlags = .{ .video = true };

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
    for (0..count) |i| {
        const name = render.getDriver(i) orelse return error.TestUnexpectedNull;
        software = software or std.mem.eql(u8, name, render.software_renderer);
    }
    try expect(software);
    try expectEqual(@as(?[:0]const u8, null), render.getDriver(count));
    try expectEqual(@as(?[:0]const u8, null), render.getDriver(std.math.maxInt(usize)));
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

    const renderer = try render.createRenderer(window, .{ .name = render.software_renderer });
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
    try expectError(error.SdlFailed, render.createRenderer(window, .{ .name = "no-such-driver" }));
    try expectMessage("no-such-driver");
    const renderer = try render.createRenderer(window, .{ .name = render.software_renderer });
    defer renderer.destroy();
    try expectError(error.SdlFailed, render.createRenderer(window, .{ .name = render.software_renderer }));
    try expectMessage("already associated");
}

test "a set field wins over props, an unset one leaves it" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(stop);
    const window = try windows.create("zplatform render test", 16, 16, .{});
    defer window.destroy();
    const props = try properties.Properties.create();
    defer props.destroy();
    try props.set(.SDL_PROP_RENDERER_CREATE_NAME_STRING, render.software_renderer);
    {
        const renderer = try render.createRenderer(window, .{ .props = props });
        defer renderer.destroy();
        try expectEqualStrings(render.software_renderer, try renderer.getName());
    }
    try expectError(error.SdlFailed, render.createRenderer(window, .{ .name = "no-such-driver", .props = props }));
    try expectMessage("no-such-driver");

    // The software renderer draws in sRGB alone, so its refusal shows that
    // the colorspace in props reached it.
    try props.set(.SDL_PROP_RENDERER_CREATE_OUTPUT_COLORSPACE_NUMBER, c.pixels.SDL_COLORSPACE_SRGB_LINEAR);
    try expectError(error.SdlFailed, render.createRenderer(window, .{ .props = props }));
    try expectMessage("colorspace");
}

test "creating a renderer leaves the caller's group as it was" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(stop);
    const window = try windows.create("zplatform render test", 16, 16, .{});
    defer window.destroy();
    // With the hint set, SDL writes its value into the group it is given.
    try hints.set(c.hints.SDL_HINT_RENDER_VSYNC, "1", .{ .priority = .override });
    defer hints.reset(c.hints.SDL_HINT_RENDER_VSYNC) catch {};
    const props = try properties.Properties.create();
    defer props.destroy();
    try props.set(.SDL_PROP_RENDERER_CREATE_NAME_STRING, render.software_renderer);
    const renderer = try render.createRenderer(window, .{ .props = props });
    defer renderer.destroy();
    try creation_properties.expectOnly(props, &.{c.render.SDL_PROP_RENDERER_CREATE_NAME_STRING});
}

/// A window to stand in for one whose address alone is stored.
fn fakeWindow() *video.Window {
    // safe: the pointer is stored in a group of properties and never read through; no window lives there.
    return @ptrFromInt(@alignOf(usize));
}

/// A palette to stand in for one whose address alone is stored.
fn fakePalette() *pixels.Palette {
    // safe: the pointer is stored in a group of properties and never read through; no palette lives there.
    return @ptrFromInt(@alignOf(usize));
}

test "options cover SDL's creation properties" {
    try headless.setUp();
    const group: PropertyGroup = try .init(null);
    defer group.deinit();
    try creation.writeRenderer(group.props, fakeWindow(), .{ .name = "name", .vsync = .adaptive, .output_colorspace = .srgb_linear });
    try creation.writeGpuRenderer(group.props, .{
        .device = fakeGpu(gpu.Device),
        .window = fakeWindow(),
        .shader_formats = .{ .spirv = true, .dxil = true, .msl = true },
        .vsync = .adaptive,
        .output_colorspace = .srgb_linear,
    });
    try creation_properties.expectCovered("SDL_PROP_RENDERER_CREATE_", group.props, &.{
        // createSoftwareRenderer's own parameter.
        "SDL_PROP_RENDERER_CREATE_SURFACE_POINTER",
        // The Vulkan objects to share, left to props.
        "SDL_PROP_RENDERER_CREATE_VULKAN_INSTANCE_POINTER",
        "SDL_PROP_RENDERER_CREATE_VULKAN_SURFACE_NUMBER",
        "SDL_PROP_RENDERER_CREATE_VULKAN_PHYSICAL_DEVICE_POINTER",
        "SDL_PROP_RENDERER_CREATE_VULKAN_DEVICE_POINTER",
        "SDL_PROP_RENDERER_CREATE_VULKAN_GRAPHICS_QUEUE_FAMILY_INDEX_NUMBER",
        "SDL_PROP_RENDERER_CREATE_VULKAN_PRESENT_QUEUE_FAMILY_INDEX_NUMBER",
    });

    try creation.writeTexture(group.props, .{
        .format = .argb8888,
        .access = .target,
        .width = 1,
        .height = 1,
        .colorspace = .srgb,
        .palette = fakePalette(),
        .sdr_white_point = 1,
        .hdr_headroom = 1,
    });
    try creation_properties.expectCovered("SDL_PROP_TEXTURE_CREATE_", group.props, &.{
        // A backend's own texture to wrap, left to props.
        "SDL_PROP_TEXTURE_CREATE_D3D11_TEXTURE_POINTER",
        "SDL_PROP_TEXTURE_CREATE_D3D11_TEXTURE_U_POINTER",
        "SDL_PROP_TEXTURE_CREATE_D3D11_TEXTURE_V_POINTER",
        "SDL_PROP_TEXTURE_CREATE_D3D12_TEXTURE_POINTER",
        "SDL_PROP_TEXTURE_CREATE_D3D12_TEXTURE_U_POINTER",
        "SDL_PROP_TEXTURE_CREATE_D3D12_TEXTURE_V_POINTER",
        "SDL_PROP_TEXTURE_CREATE_METAL_PIXELBUFFER_POINTER",
        "SDL_PROP_TEXTURE_CREATE_OPENGL_TEXTURE_NUMBER",
        "SDL_PROP_TEXTURE_CREATE_OPENGL_TEXTURE_UV_NUMBER",
        "SDL_PROP_TEXTURE_CREATE_OPENGL_TEXTURE_U_NUMBER",
        "SDL_PROP_TEXTURE_CREATE_OPENGL_TEXTURE_V_NUMBER",
        "SDL_PROP_TEXTURE_CREATE_OPENGLES2_TEXTURE_NUMBER",
        "SDL_PROP_TEXTURE_CREATE_OPENGLES2_TEXTURE_UV_NUMBER",
        "SDL_PROP_TEXTURE_CREATE_OPENGLES2_TEXTURE_U_NUMBER",
        "SDL_PROP_TEXTURE_CREATE_OPENGLES2_TEXTURE_V_NUMBER",
        "SDL_PROP_TEXTURE_CREATE_VULKAN_TEXTURE_NUMBER",
        "SDL_PROP_TEXTURE_CREATE_VULKAN_LAYOUT_NUMBER",
        "SDL_PROP_TEXTURE_CREATE_GPU_TEXTURE_POINTER",
        "SDL_PROP_TEXTURE_CREATE_GPU_TEXTURE_UV_POINTER",
        "SDL_PROP_TEXTURE_CREATE_GPU_TEXTURE_U_POINTER",
        "SDL_PROP_TEXTURE_CREATE_GPU_TEXTURE_V_POINTER",
    });
}

test "a renderer's options are SDL's properties" {
    try headless.setUp();
    const window_group: PropertyGroup = try .init(null);
    defer window_group.deinit();
    // A field that is set wins over what the group has.
    try window_group.props.set(.SDL_PROP_RENDERER_CREATE_PRESENT_VSYNC_NUMBER, 2);
    try window_group.props.set(.SDL_PROP_RENDERER_CREATE_OUTPUT_COLORSPACE_NUMBER, c.pixels.SDL_COLORSPACE_HDR10);
    try creation.writeRenderer(window_group.props, fakeWindow(), .{ .name = "name", .vsync = .adaptive, .output_colorspace = .srgb_linear });
    try expectEqual(@as(?*anyopaque, fakeWindow()), window_group.props.get(.SDL_PROP_RENDERER_CREATE_WINDOW_POINTER, null));
    try expectEqualStrings("name", window_group.props.get(.SDL_PROP_RENDERER_CREATE_NAME_STRING, null).?);
    try expectEqual(@as(i64, c.render.SDL_RENDERER_VSYNC_ADAPTIVE), window_group.props.get(.SDL_PROP_RENDERER_CREATE_PRESENT_VSYNC_NUMBER, 0));
    try expectEqual(@as(i64, c.pixels.SDL_COLORSPACE_SRGB_LINEAR), window_group.props.get(.SDL_PROP_RENDERER_CREATE_OUTPUT_COLORSPACE_NUMBER, 0));

    // One shader format at a time, so that two cannot trade places.
    inline for (.{
        .{ gpu.ShaderFormat{ .spirv = true }, c.render.SDL_PROP_RENDERER_CREATE_GPU_SHADERS_SPIRV_BOOLEAN },
        .{ gpu.ShaderFormat{ .dxil = true }, c.render.SDL_PROP_RENDERER_CREATE_GPU_SHADERS_DXIL_BOOLEAN },
        .{ gpu.ShaderFormat{ .msl = true }, c.render.SDL_PROP_RENDERER_CREATE_GPU_SHADERS_MSL_BOOLEAN },
    }) |case| {
        const group: PropertyGroup = try .init(null);
        defer group.deinit();
        // A surface would have SDL make a software renderer.
        try group.props.set(.SDL_PROP_RENDERER_CREATE_SURFACE_POINTER, fakeWindow());
        try creation.writeGpuRenderer(group.props, .{ .device = fakeGpu(gpu.Device), .shader_formats = case[0], .vsync = @fromBackingInt(1) });
        try creation_properties.expectOnly(group.props, &.{
            c.render.SDL_PROP_RENDERER_CREATE_NAME_STRING,
            c.render.SDL_PROP_RENDERER_CREATE_GPU_DEVICE_POINTER,
            c.render.SDL_PROP_RENDERER_CREATE_PRESENT_VSYNC_NUMBER,
            case[1],
        });
        try expect(group.props.getBoolean(case[1], false));
        try expectEqualStrings("gpu", group.props.get(.SDL_PROP_RENDERER_CREATE_NAME_STRING, null).?);
        try expectEqual(@as(?*anyopaque, fakeGpu(gpu.Device)), group.props.get(.SDL_PROP_RENDERER_CREATE_GPU_DEVICE_POINTER, null));
        try expectEqual(@as(i64, 1), group.props.get(.SDL_PROP_RENDERER_CREATE_PRESENT_VSYNC_NUMBER, 0));
    }
}

test "defaults write no property" {
    try headless.setUp();
    const window_group: PropertyGroup = try .init(null);
    defer window_group.deinit();
    try creation.writeRenderer(window_group.props, fakeWindow(), .{});
    try creation_properties.expectOnly(window_group.props, &.{c.render.SDL_PROP_RENDERER_CREATE_WINDOW_POINTER});

    const gpu_group: PropertyGroup = try .init(null);
    defer gpu_group.deinit();
    try creation.writeGpuRenderer(gpu_group.props, .{});
    try creation_properties.expectOnly(gpu_group.props, &.{c.render.SDL_PROP_RENDERER_CREATE_NAME_STRING});

    const texture_group: PropertyGroup = try .init(null);
    defer texture_group.deinit();
    try creation.writeTexture(texture_group.props, .{ .width = 1, .height = 1 });
    try creation_properties.expectOnly(texture_group.props, &.{
        c.render.SDL_PROP_TEXTURE_CREATE_WIDTH_NUMBER,
        c.render.SDL_PROP_TEXTURE_CREATE_HEIGHT_NUMBER,
    });
}

/// How many windows there are.
fn windowCount() !usize {
    const list = try video.getWindows();
    defer list.deinit();
    return list.items.len;
}

test "a renderer whose window ended is freed by its own destroy" {
    try headless.requireSeam();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(stop);
    // Two rounds: SDL keeps what it makes once, its queue's entries among
    // it, in the first.
    for (0..2) |round| {
        events.flush(.all);
        const before = headless.counts().live;
        const window = try windows.create("zplatform render test", 16, 16, .{});
        const renderer = try render.createRenderer(window, .{ .name = render.software_renderer });
        window.destroy();
        try expectError(error.SdlFailed, renderer.clear());
        const held = headless.counts().live;
        renderer.destroy();
        try expect(headless.counts().live < held);
        if (round == 1) try expectEqual(before, headless.counts().live);
    }
}

test "a window and its renderer in one call, or neither" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(stop);
    const before = try windowCount();
    // Without its context said to be external, macOS would force OpenGL on
    // the window (see testing/windows.zig).
    var options: video.WindowOptions = .{ .title = "zplatform render test", .width = 16, .height = 16, .flags = .{ .resizable = true }, .external_graphics_context = true };
    {
        const pair = try render.createWindowAndRenderer(options, .{ .name = render.software_renderer });
        defer pair.window.destroy();
        defer pair.renderer.destroy();
        try expectEqual(@as(?*Renderer, pair.renderer), render.getRenderer(pair.window));
        try expectEqualStrings("zplatform render test", pair.window.getTitle());
        try expect(pair.window.getFlags().resizable and !pair.window.getFlags().hidden);
    }

    // The window is there when its renderer fails, and gone after. The
    // message is the renderer's, and the window was never shown.
    events.flush(.all);
    try expectError(error.SdlFailed, render.createWindowAndRenderer(options, .{ .name = "no-such-driver" }));
    try expectMessage("no-such-driver");
    try expect(!events.has(.only(.window_shown)));
    try expectEqual(before, try windowCount());

    // The caller's own properties reach the window and are not written.
    {
        const props = try properties.Properties.create();
        defer props.destroy();
        try props.set(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, "from props");
        const names = [_][:0]const u8{ c.video.SDL_PROP_WINDOW_CREATE_TITLE_STRING, c.video.SDL_PROP_WINDOW_CREATE_HIDDEN_BOOLEAN };
        var given = options;
        given.title = "";
        given.props = props;
        const shown = try render.createWindowAndRenderer(given, .{ .name = render.software_renderer });
        defer shown.window.destroy();
        defer shown.renderer.destroy();
        try expectEqualStrings("from props", shown.window.getTitle());
        try expect(!shown.window.getFlags().hidden);
        try creation_properties.expectOnly(props, names[0..1]);

        try props.set(.SDL_PROP_WINDOW_CREATE_HIDDEN_BOOLEAN, true);
        const hidden = try render.createWindowAndRenderer(given, .{ .name = render.software_renderer });
        defer hidden.window.destroy();
        defer hidden.renderer.destroy();
        try expect(hidden.window.getFlags().hidden);
        try creation_properties.expectOnly(props, &names);
    }

    // One asked for hidden stays hidden.
    options.flags.hidden = true;
    {
        const pair = try render.createWindowAndRenderer(options, .{ .name = render.software_renderer });
        defer pair.window.destroy();
        defer pair.renderer.destroy();
        try expect(pair.window.getFlags().hidden);
    }

    // A window that cannot be made leaves nothing either.
    options.flags.modal = true;
    try expectError(error.SdlFailed, render.createWindowAndRenderer(options, .{ .name = render.software_renderer }));
    try expectMessage("parent");
    try expectEqual(before, try windowCount());
}

test "the backends' own objects are null or refused on the software renderer" {
    try headless.setUp();
    const target = try Surface.create(8, 8, .argb8888);
    defer target.destroy();
    const renderer = try render.createSoftwareRenderer(target);
    defer renderer.destroy();
    try expectEqual(@as(?*gpu.Device, null), renderer.getGpuDevice());
    try expectEqual(@as(?*anyopaque, null), renderer.getMetalLayer());
    try expectEqual(@as(?*anyopaque, null), renderer.getMetalCommandEncoder());
    try expectError(error.SdlFailed, renderer.addVulkanSemaphores(0, 0, 0));
    try renderer.flush();
}

/// A pointer to stand for a GPU object that SDL is not given, or refuses
/// before reading.
fn fakeGpu(comptime T: type) *T {
    // safe: stored only, or SDL checks the renderer's GPU device and fails before it reads through this pointer.
    return @ptrFromInt(@alignOf(usize));
}

test "a GPU render state is refused on a renderer that is not over the GPU API, and too long a list never reaches SDL" {
    try headless.setUp();
    const target = try Surface.create(8, 8, .argb8888);
    defer target.destroy();
    const renderer = try render.createSoftwareRenderer(target);
    defer renderer.destroy();
    const shader = fakeGpu(gpu.Shader);
    try expectError(error.SdlFailed, renderer.createGpuRenderState(.{ .fragment_shader = shader }));
    try expectMessage("GPU device");

    const texture = fakeGpu(gpu.Texture);
    const one = [_]*gpu.Texture{texture};
    const too_many = @as([*]const *gpu.Texture, &one)[0 .. @as(usize, std.math.maxInt(i32)) + 1];
    try expectError(error.TooLong, renderer.createGpuRenderState(.{ .fragment_shader = shader, .storage_textures = too_many }));

    // As many as a shader has slots reach SDL, which refuses the renderer.
    const buffer = fakeGpu(gpu.Buffer);
    const pairs: [gpu.texture_samplers_per_stage + 1]gpu.TextureSamplerBinding = @splat(.{ .texture = texture, .sampler = fakeGpu(gpu.Sampler) });
    const textures: [gpu.storage_textures_per_stage + 1]*gpu.Texture = @splat(texture);
    const buffers: [gpu.storage_buffers_per_stage + 1]*gpu.Buffer = @splat(buffer);
    try expectError(error.TooLong, renderer.createGpuRenderState(.{ .fragment_shader = shader, .sampler_bindings = &pairs }));
    try expectError(error.SdlFailed, renderer.createGpuRenderState(.{ .fragment_shader = shader, .sampler_bindings = pairs[1..] }));
    try expectError(error.TooLong, renderer.createGpuRenderState(.{ .fragment_shader = shader, .storage_textures = &textures }));
    try expectError(error.SdlFailed, renderer.createGpuRenderState(.{ .fragment_shader = shader, .storage_textures = textures[1..] }));
    try expectError(error.TooLong, renderer.createGpuRenderState(.{ .fragment_shader = shader, .storage_buffers = &buffers }));
    try expectError(error.SdlFailed, renderer.createGpuRenderState(.{ .fragment_shader = shader, .storage_buffers = buffers[1..] }));
    // A null state puts SDL's own shaders back.
    try renderer.setGpuRenderState(null);
}

test "a renderer is freed by its destroy, not by the end of its window" {
    try headless.setUp();
    try init.init(stop);
    defer init.quitSubSystem(stop);
    const pair = try render.createWindowAndRenderer(.{ .title = "states", .width = 16, .height = 16, .flags = .{ .hidden = true }, .external_graphics_context = true }, .{ .name = render.software_renderer });
    const raw = pair.renderer.toRaw();
    try expect(!gpu_state.rendererFreed(raw));
    pair.window.destroy();
    try expect(!gpu_state.rendererFreed(raw));
    pair.renderer.destroy();
    try expect(gpu_state.rendererFreed(raw));
}

test "a GPU render state's uniform push fits the uniform buffer SDL copies it into, in a slot there is" {
    try headless.setUp();
    const state: render.GpuRenderState = .{ .handle = fakeGpu(c.render.SDL_GPURenderState), .renderer = fakeGpu(c.render.SDL_Renderer), .owner = .current() };
    const bytes: [gpu.uniform_buffer_size + 1]u8 = @splat(0);
    try expectError(error.TooLong, state.setFragmentUniforms(0, &bytes));
    try expectError(error.SdlFailed, state.setFragmentUniforms(gpu.uniform_buffers_per_stage, bytes[0..16]));
    try expectMessage("slots 0 to 3, not 4");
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
    const renderer = try render.createRenderer(window, .{ .name = render.software_renderer });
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
    const before = headless.counts();
    try presented.run();
    const after = headless.counts();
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
    const before = headless.counts();
    try frame.run();
    const after = headless.counts();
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
