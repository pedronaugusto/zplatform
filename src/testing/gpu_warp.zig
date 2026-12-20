//! The D3D12 proof on WARP: SDL's Direct3D 12 GPU backend must create a
//! device on a machine whose only adapter is the "Microsoft Basic Render
//! Driver", as on a hosted Windows runner, and render on it (design §10,
//! "GPU tests").
//!
//! The program forces the `direct3d12` driver, prints the driver and the
//! adapter it got, clears a 4x4 R8G8B8A8_UNORM colour target to a known
//! colour in a render pass (load op clear, no shaders), downloads it in a
//! copy pass, waits on the submission's fence and checks every pixel. It
//! reaches SDL through `zplatform.c` alone, since the Zig GPU API is not
//! written yet.
//!
//! Exit codes: 0 when every pixel is the clear colour; 2 when SDL refuses
//! the driver (the reasons SDL logs are printed above); 1 for any other
//! failure, with `SDL_GetError`.

const std = @import("std");
const zplatform = @import("zplatform");

const c = zplatform.c;
const gpu = c.gpu;

/// The exit code when SDL refuses the `direct3d12` driver before trying to
/// create a device.
const exit_refused = 2;
/// The exit code of every other failure.
const exit_failed = 1;

const size = 4;
const bytes_per_pixel = 4;
/// The clear colour, each channel a multiple of 1/255 and each different,
/// so the expected bytes are exact and a swapped channel order shows.
const clear_color: c.pixels.SDL_FColor = .{ .r = 1.0, .g = 0.2, .b = 0.6, .a = 1.0 };
const expected = [bytes_per_pixel]u8{ 255, 51, 153, 255 };

pub fn main() void {
    // SDL logs why a backend refuses as warnings in the GPU category, which
    // SDL's default priority hides; the adapter is logged at info.
    c.log.SDL_SetLogOutputFunction(logOutput, null);
    c.log.SDL_SetLogPriority(c.log.SDL_LOG_CATEGORY_GPU, c.log.SDL_LOG_PRIORITY_VERBOSE);

    // The GPU API needs the video subsystem, not a window: the offscreen
    // driver keeps the program headless.
    if (!c.hints.SDL_SetHint(c.hints.SDL_HINT_VIDEO_DRIVER, "offscreen")) fail("SDL_SetHint(SDL_VIDEO_DRIVER)");
    if (!c.init.SDL_Init(c.init.SDL_INIT_VIDEO)) fail("SDL_Init(SDL_INIT_VIDEO)");
    defer c.init.SDL_Quit();

    const device = openDevice();
    defer gpu.SDL_DestroyGPUDevice(device);
    describe(device);
    clearAndCheck(device);
}

/// The `direct3d12` device, forced by name with debug mode off and DXIL
/// shaders. Exits with `exit_refused` when SDL refuses the driver.
fn openDevice() *gpu.SDL_GPUDevice {
    const props = c.properties.SDL_CreateProperties();
    if (props == 0) fail("SDL_CreateProperties");
    defer c.properties.SDL_DestroyProperties(props);
    if (!c.properties.SDL_SetStringProperty(props, gpu.SDL_PROP_GPU_DEVICE_CREATE_NAME_STRING, "direct3d12") or
        !c.properties.SDL_SetBooleanProperty(props, gpu.SDL_PROP_GPU_DEVICE_CREATE_DEBUGMODE_BOOLEAN, false) or
        !c.properties.SDL_SetBooleanProperty(props, gpu.SDL_PROP_GPU_DEVICE_CREATE_VERBOSE_BOOLEAN, true) or
        !c.properties.SDL_SetBooleanProperty(props, gpu.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_DXIL_BOOLEAN, true))
        fail("SDL_Set*Property (device creation)");

    // SDL_GPUSupportsProperties runs the backend's preparation alone
    // (D3D12_PrepareDriver: the DLLs, adapter 0, a feature level 11_0
    // device, resource binding tier 2, shader model 6.0 for DXIL), so a
    // refusal is told apart from a failure to create the device after it.
    if (!gpu.SDL_GPUSupportsProperties(props)) {
        std.debug.print("gpu-warp: SDL refuses the direct3d12 driver: {s}\n", .{sdlError()});
        std.process.exit(exit_refused);
    }
    return gpu.SDL_CreateGPUDeviceWithProperties(props) orelse fail("SDL_CreateGPUDeviceWithProperties(direct3d12)");
}

/// Prints the driver, the adapter and its driver version as SDL reports
/// them, and fails unless the driver is the one forced.
fn describe(device: *gpu.SDL_GPUDevice) void {
    const driver = gpu.SDL_GetGPUDeviceDriver(device) orelse fail("SDL_GetGPUDeviceDriver");
    const device_props = gpu.SDL_GetGPUDeviceProperties(device);
    if (device_props == 0) fail("SDL_GetGPUDeviceProperties");
    const adapter = c.properties.SDL_GetStringProperty(device_props, gpu.SDL_PROP_GPU_DEVICE_NAME_STRING, null);
    const version = c.properties.SDL_GetStringProperty(device_props, gpu.SDL_PROP_GPU_DEVICE_DRIVER_VERSION_STRING, null);
    std.debug.print("gpu-warp: driver {s}, adapter {s}, driver version {s}, shader formats 0x{x}\n", .{
        driver,
        adapter orelse "(not reported)",
        version orelse "(not reported)",
        gpu.SDL_GetGPUShaderFormats(device),
    });
    if (!std.mem.eql(u8, std.mem.span(driver), "direct3d12")) {
        std.debug.print("gpu-warp: SDL created a {s} device where direct3d12 was forced\n", .{driver});
        std.process.exit(exit_failed);
    }
}

/// Clears a texture in a render pass, downloads it in a copy pass, waits
/// on the fence and checks every pixel against the clear colour.
fn clearAndCheck(device: *gpu.SDL_GPUDevice) void {
    const texture = gpu.SDL_CreateGPUTexture(device, &.{
        .type = gpu.SDL_GPU_TEXTURETYPE_2D,
        .format = gpu.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM,
        .usage = gpu.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET,
        .width = size,
        .height = size,
        .layer_count_or_depth = 1,
        .num_levels = 1,
        .sample_count = gpu.SDL_GPU_SAMPLECOUNT_1,
        .props = 0,
    }) orelse fail("SDL_CreateGPUTexture");
    defer gpu.SDL_ReleaseGPUTexture(device, texture);

    const download = gpu.SDL_CreateGPUTransferBuffer(device, &.{
        .usage = gpu.SDL_GPU_TRANSFERBUFFERUSAGE_DOWNLOAD,
        .size = size * size * bytes_per_pixel,
        .props = 0,
    }) orelse fail("SDL_CreateGPUTransferBuffer");
    defer gpu.SDL_ReleaseGPUTransferBuffer(device, download);

    const cmd = gpu.SDL_AcquireGPUCommandBuffer(device) orelse fail("SDL_AcquireGPUCommandBuffer");

    const targets = [_]gpu.SDL_GPUColorTargetInfo{.{
        .texture = texture,
        .mip_level = 0,
        .layer_or_depth_plane = 0,
        .clear_color = clear_color,
        .load_op = gpu.SDL_GPU_LOADOP_CLEAR,
        .store_op = gpu.SDL_GPU_STOREOP_STORE,
        .resolve_texture = null,
        .resolve_mip_level = 0,
        .resolve_layer = 0,
        .cycle = false,
        .cycle_resolve_texture = false,
        .padding1 = 0,
        .padding2 = 0,
    }};
    const render_pass = gpu.SDL_BeginGPURenderPass(cmd, &targets, targets.len, null) orelse fail("SDL_BeginGPURenderPass");
    gpu.SDL_EndGPURenderPass(render_pass);

    const copy_pass = gpu.SDL_BeginGPUCopyPass(cmd) orelse fail("SDL_BeginGPUCopyPass");
    gpu.SDL_DownloadFromGPUTexture(copy_pass, &.{
        .texture = texture,
        .mip_level = 0,
        .layer = 0,
        .x = 0,
        .y = 0,
        .z = 0,
        .w = size,
        .h = size,
        .d = 1,
    }, &.{
        .transfer_buffer = download,
        .offset = 0,
        .pixels_per_row = size,
        .rows_per_layer = size,
    });
    gpu.SDL_EndGPUCopyPass(copy_pass);

    const fence = gpu.SDL_SubmitGPUCommandBufferAndAcquireFence(cmd) orelse fail("SDL_SubmitGPUCommandBufferAndAcquireFence");
    defer gpu.SDL_ReleaseGPUFence(device, fence);
    const fences = [_]?*gpu.SDL_GPUFence{fence};
    if (!gpu.SDL_WaitForGPUFences(device, true, &fences, fences.len)) fail("SDL_WaitForGPUFences");

    const mapped = gpu.SDL_MapGPUTransferBuffer(device, download, false) orelse fail("SDL_MapGPUTransferBuffer");
    const pixels: *const [size * size * bytes_per_pixel]u8 = @ptrCast(mapped);
    var wrong: usize = 0;
    for (0..size * size) |i| {
        const pixel = pixels[i * bytes_per_pixel ..][0..bytes_per_pixel];
        if (!std.mem.eql(u8, pixel, &expected)) {
            std.debug.print("gpu-warp: pixel ({d}, {d}) is {any}, where the clear colour is {any}\n", .{ i % size, i / size, pixel.*, expected });
            wrong += 1;
        }
    }
    gpu.SDL_UnmapGPUTransferBuffer(device, download);
    if (wrong != 0) {
        std.debug.print("gpu-warp: {d} of {d} pixels are not the clear colour (SDL_GetError: {s})\n", .{ wrong, size * size, sdlError() });
        std.process.exit(exit_failed);
    }

    std.debug.print("gpu-warp: all {d} pixels read back as the clear colour {any}\n", .{ size * size, expected });
}

/// Prints what failed and SDL's error, and exits with `exit_failed`.
fn fail(what: []const u8) noreturn {
    std.debug.print("gpu-warp: {s} failed: {s}\n", .{ what, sdlError() });
    std.process.exit(exit_failed);
}

fn sdlError() [*:0]const u8 {
    return c.@"error".SDL_GetError() orelse "(no error set)";
}

/// SDL's log, on stderr, with its category and priority.
fn logOutput(_: ?*anyopaque, category: c_int, priority: c.log.SDL_LogPriority, message: ?[*:0]const u8) callconv(.c) void {
    std.debug.print("SDL log (category {d}, priority {d}): {s}\n", .{ category, priority, message orelse "" });
}
