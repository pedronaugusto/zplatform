//! The D3D12 proof on WARP: SDL's Direct3D 12 GPU backend must create a
//! device on a machine whose only adapter is the "Microsoft Basic Render
//! Driver", as on a hosted Windows runner, and render on it (design §10,
//! "GPU tests").
//!
//! The program forces the `direct3d12` driver, prints the driver and the
//! adapter it got, clears a 4x4 R8G8B8A8_UNORM colour target to a known
//! colour in a render pass (load op clear, no shaders), downloads it in a
//! copy pass, waits on the submission's fence and checks every pixel,
//! through the Zig GPU API (`zplatform.gpu`).
//!
//! Exit codes: 0 when every pixel is the clear colour; 2 when SDL refuses
//! the driver (the reasons SDL logs are printed above); 1 for any other
//! failure, with `SDL_GetError`.

const std = @import("std");
const zplatform = @import("zplatform");

const c = zplatform.c;
const gpu = zplatform.gpu;

/// The exit code when SDL refuses the `direct3d12` driver before trying to
/// create a device.
const exit_refused = 2;
/// The exit code of every other failure.
const exit_failed = 1;

const size = 4;
const bytes_per_pixel = 4;
/// The clear colour, each channel a multiple of 1/255 and each different,
/// so the expected bytes are exact and a swapped channel order shows.
const clear_color: zplatform.pixels.FColor = .{ .r = 1.0, .g = 0.2, .b = 0.6, .a = 1.0 };
const expected = [bytes_per_pixel]u8{ 255, 51, 153, 255 };

pub fn main() void {
    // SDL logs why a backend refuses as warnings in the GPU category, which
    // SDL's default priority hides; the adapter is logged at info.
    c.log.SDL_SetLogOutputFunction(logOutput, null);
    c.log.SDL_SetLogPriority(c.log.SDL_LOG_CATEGORY_GPU, c.log.SDL_LOG_PRIORITY_VERBOSE);

    // The GPU API needs the video subsystem, not a window: the offscreen
    // driver keeps the program headless.
    zplatform.hints.set(c.hints.SDL_HINT_VIDEO_DRIVER, "offscreen") catch fail("hints.set(SDL_VIDEO_DRIVER)");
    zplatform.init.init(.{ .video = true }) catch fail("init.init(.video)");
    defer zplatform.init.quit();

    const device = openDevice();
    defer device.destroy();
    describe(device);
    clearAndCheck(device);
}

/// The `direct3d12` device, forced by name with debug mode off and DXIL
/// shaders. Exits with `exit_refused` when SDL refuses the driver.
fn openDevice() *gpu.Device {
    const options: gpu.DeviceOptions = .{
        .shader_formats = .{ .dxil = true },
        .name = "direct3d12",
        .debug_mode = false,
        .verbose = true,
    };
    const props = zplatform.Properties.create() catch fail("Properties.create");
    defer props.destroy();
    options.apply(props) catch fail("DeviceOptions.apply");

    // gpu.supportsProperties runs the backend's preparation alone
    // (D3D12_PrepareDriver: the DLLs, adapter 0, a feature level 11_0
    // device, resource binding tier 2, shader model 6.0 for DXIL), so a
    // refusal is told apart from a failure to create the device after it.
    if (!gpu.supportsProperties(props)) {
        std.debug.print("gpu-warp: SDL refuses the direct3d12 driver: {s}\n", .{zplatform.lastError()});
        std.process.exit(exit_refused);
    }
    return gpu.createDeviceWithProperties(props) catch fail("gpu.createDeviceWithProperties(direct3d12)");
}

/// Prints the driver, the adapter and its driver version as SDL reports
/// them, and fails unless the driver is the one forced.
fn describe(device: *gpu.Device) void {
    const driver = device.getDriver() catch fail("Device.getDriver");
    const device_props = device.getProperties() catch fail("Device.getProperties");
    const adapter = device_props.get(.SDL_PROP_GPU_DEVICE_NAME_STRING, null);
    const version = device_props.get(.SDL_PROP_GPU_DEVICE_DRIVER_VERSION_STRING, null);
    std.debug.print("gpu-warp: driver {s}, adapter {s}, driver version {s}, shader formats 0x{x}\n", .{
        driver,
        adapter orelse "(not reported)",
        version orelse "(not reported)",
        @backingInt(device.getShaderFormats()),
    });
    if (!std.mem.eql(u8, driver, "direct3d12")) {
        std.debug.print("gpu-warp: SDL created a {s} device where direct3d12 was forced\n", .{driver});
        std.process.exit(exit_failed);
    }
}

/// Clears a texture in a render pass, downloads it in a copy pass, waits
/// on the fence and checks every pixel against the clear colour.
fn clearAndCheck(device: *gpu.Device) void {
    const texture = device.createTexture(&.{
        .format = .r8g8b8a8_unorm,
        .usage = .{ .color_target = true },
        .width = size,
        .height = size,
    }) catch fail("Device.createTexture");
    defer device.release(texture);

    const download = device.createTransferBuffer(&.{
        .usage = .download,
        .size = size * size * bytes_per_pixel,
    }) catch fail("Device.createTransferBuffer");
    defer device.release(download);

    const commands = device.acquireCommandBuffer() catch fail("Device.acquireCommandBuffer");
    const render_pass = commands.beginRenderPass(&.{.{
        .texture = texture,
        .clear_color = clear_color,
        .load_op = .clear,
    }}, null) catch fail("CommandBuffer.beginRenderPass");
    render_pass.end();

    const copy_pass = commands.beginCopyPass() catch fail("CommandBuffer.beginCopyPass");
    copy_pass.downloadFromTexture(
        &.{ .texture = texture, .w = size, .h = size },
        &.{ .transfer_buffer = download, .pixels_per_row = size, .rows_per_layer = size },
    );
    copy_pass.end();

    const fence = commands.submitAndAcquireFence() catch fail("CommandBuffer.submitAndAcquireFence");
    defer device.release(fence);
    device.waitForFences(true, &.{fence}) catch fail("Device.waitForFences");

    const pixels = device.mapTransferBuffer([bytes_per_pixel]u8, download, size * size, false) catch fail("Device.mapTransferBuffer");
    var wrong: usize = 0;
    for (pixels, 0..) |pixel, i| {
        if (!std.mem.eql(u8, &pixel, &expected)) {
            std.debug.print("gpu-warp: pixel ({d}, {d}) is {any}, where the clear colour is {any}\n", .{ i % size, i / size, pixel, expected });
            wrong += 1;
        }
    }
    device.unmapTransferBuffer(download);
    if (wrong != 0) {
        std.debug.print("gpu-warp: {d} of {d} pixels are not the clear colour (SDL_GetError: {s})\n", .{ wrong, size * size, zplatform.lastError() });
        std.process.exit(exit_failed);
    }

    std.debug.print("gpu-warp: all {d} pixels read back as the clear colour {any}\n", .{ size * size, expected });
}

/// Prints what failed and SDL's error, and exits with `exit_failed`.
fn fail(what: []const u8) noreturn {
    std.debug.print("gpu-warp: {s} failed: {s}\n", .{ what, zplatform.lastError() });
    std.process.exit(exit_failed);
}

/// SDL's log, on stderr, with its category and priority.
fn logOutput(_: ?*anyopaque, category: c_int, priority: c.log.SDL_LogPriority, message: ?[*:0]const u8) callconv(.c) void {
    std.debug.print("SDL log (category {d}, priority {d}): {s}\n", .{ category, priority, message orelse "" });
}
