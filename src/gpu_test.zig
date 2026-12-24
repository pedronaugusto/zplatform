//! The GPU API on a real device: Metal on macOS, and whatever backend SDL
//! picks elsewhere. A host with no GPU backend at all (a Linux runner with
//! no Vulkan driver) skips the device tests, saying so. On macOS a device
//! that cannot be made fails them, but for an Intel Mac whose GPU is older
//! than SDL's Metal backend takes, which skips them.
//!
//! The build's `gpu-vulkan` step runs these same tests on SDL's Vulkan
//! backend, on a software Vulkan driver it brings along
//! (`testing/vulkan_proof.zig`). There nothing may skip.
//!
//! The shaders are embedded: MSL source for Metal, and for Vulkan the
//! SPIR-V modules Zig compiles from `testing/shaders/`. Each target is
//! 64x64 and each test draws a handful of primitives, so the GPU work is
//! tiny.

const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const err = @import("error.zig");
const gpu = @import("gpu.zig");
const device_options = @import("gpu/options.zig");
const pipelines = @import("gpu/pipeline.zig");
const init = @import("init.zig");
const pixels = @import("pixels.zig");
const properties = @import("properties.zig");
const Window = @import("video.zig").Window;
const allocation = @import("testing/allocation.zig");
const creation_properties = @import("testing/creation_properties.zig");
const gpu_video = @import("testing/gpu_video.zig");
const headless = @import("testing/headless.zig");
const vulkan_proof = @import("testing/vulkan_proof.zig");
const windows = @import("testing/windows.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const video: init.InitFlags = .{ .video = true };

// ---------------------------------------------------------------------------
// Shaders

/// The triangle's vertex shader: a `float2` position from vertex buffer 0,
/// moved by the `float4` offset in vertex uniform slot 0.
const msl_triangle_vertex =
    \\#include <metal_stdlib>
    \\using namespace metal;
    \\struct In { float2 position [[attribute(0)]]; };
    \\struct Out { float4 position [[position]]; };
    \\struct Shift { float4 offset; };
    \\vertex Out vs_main(In in [[stage_in]], constant Shift &shift [[buffer(0)]]) {
    \\    Out out;
    \\    out.position = float4(in.position + shift.offset.xy, 0.0, 1.0);
    \\    return out;
    \\}
;

/// The triangle's fragment shader: the texel at the middle of sampler 0's
/// texture, times the `float4` tint in fragment uniform slot 0.
const msl_triangle_fragment =
    \\#include <metal_stdlib>
    \\using namespace metal;
    \\struct Tint { float4 color; };
    \\fragment float4 fs_main(texture2d<float> tex [[texture(0)]], sampler smp [[sampler(0)]],
    \\                        constant Tint &tint [[buffer(0)]]) {
    \\    return tex.sample(smp, float2(0.5, 0.5)) * tint.color;
    \\}
;

/// The compute shader: `data[i] = i * 3 + k`, `data` the read-write
/// storage buffer and `k` compute uniform slot 0. Uniform buffers come
/// first in MSL's buffer table, so the storage buffer is `buffer(1)`.
const msl_compute =
    \\#include <metal_stdlib>
    \\using namespace metal;
    \\struct Params { uint k; };
    \\kernel void cs_main(constant Params &params [[buffer(0)]], device uint *data [[buffer(1)]],
    \\                    uint id [[thread_position_in_grid]]) {
    \\    data[id] = id * 3 + params.k;
    \\}
;

/// The same three shaders as SPIR-V, compiled from `testing/shaders/` by
/// Zig (`build.zig`, `spirv_shaders`). A SPIR-V module is an array of
/// 32-bit words, so each is embedded aligned as one.
const spirv_triangle_vertex: []const u8 = &struct {
    const words align(4) = @embedFile("triangle_vertex.spv").*;
}.words;
const spirv_triangle_fragment: []const u8 = &struct {
    const words align(4) = @embedFile("triangle_fragment.spv").*;
}.words;
const spirv_compute: []const u8 = &struct {
    const words align(4) = @embedFile("compute.spv").*;
}.words;

/// One shader in each format the tests carry.
const Shader = struct { msl: []const u8, spirv: []const u8, entrypoint: [:0]const u8 };

const triangle_vertex: Shader = .{ .msl = msl_triangle_vertex, .spirv = spirv_triangle_vertex, .entrypoint = "vs_main" };
const triangle_fragment: Shader = .{ .msl = msl_triangle_fragment, .spirv = spirv_triangle_fragment, .entrypoint = "fs_main" };
const compute: Shader = .{ .msl = msl_compute, .spirv = spirv_compute, .entrypoint = "cs_main" };

/// The code and entry point of a shader for `device`, or a skip, saying
/// why, on a device that takes neither format.
const Code = struct { format: gpu.ShaderFormat, bytes: []const u8, entrypoint: [:0]const u8 };

fn shaderCode(device: *gpu.Device, shader: Shader) !Code {
    const formats = device.getShaderFormats();
    if (formats.msl) return .{ .format = .{ .msl = true }, .bytes = shader.msl, .entrypoint = shader.entrypoint };
    if (formats.spirv) return .{ .format = .{ .spirv = true }, .bytes = shader.spirv, .entrypoint = shader.entrypoint };
    return vulkan_proof.skip("the {s} device takes neither MSL nor SPIR-V", .{try device.getDriver()});
}

// ---------------------------------------------------------------------------
// The device

/// A device on the backend SDL picks for MSL or SPIR-V, or on Vulkan in the
/// Vulkan proof; without one, `noDevice`. Video is started first
/// (`gpu_video.start`).
fn openDevice() !*gpu.Device {
    try gpu_video.start();
    errdefer init.quitSubSystem(video);
    const driver: ?[:0]const u8 = if (vulkan_proof.running()) "vulkan" else null;
    return gpu.createDevice(.{ .shader_formats = .{ .msl = true, .spirv = true }, .name = driver }) catch |e| return noDevice(e);
}

/// The error of a test SDL made no device for, `e` being SDL's, with why
/// printed. On macOS it is a failure, but for the one reason an Intel Mac can
/// have; elsewhere, and there, a skip, which the proof makes a failure.
fn noDevice(e: anyerror) anyerror {
    const why = err.lastError();
    if (builtin.target.os.tag == .macos and !(builtin.target.cpu.arch == .x86_64 and std.mem.eql(u8, why, old_gpu))) {
        std.debug.print("zplatform gpu tests: SDL made no device: {s}\n", .{why});
        return e;
    }
    return vulkan_proof.skip("no GPU backend on this host ({s})", .{why});
}

/// SDL's words for a Mac whose GPU is not of Apple's Mac2 family
/// (`SDL_gpu_metal.m:4561-4587`), as the virtual GPU of the hosted Intel Mac
/// is not. Every Apple silicon GPU is of it.
const old_gpu = "Device does not meet the hardware requirements for SDL_GPU Metal";

/// `openDevice` for the compute shader, whose SPIR-V is 1.3: on Vulkan, a
/// device of version 1.1, which takes it. SDL asks for 1.0 by itself.
fn openComputeDevice() !*gpu.Device {
    const device = try openDevice();
    if (!device.getShaderFormats().spirv) return device;
    device.destroy();
    errdefer init.quitSubSystem(video);
    var options: gpu.VulkanOptions = .{ .vulkan_api_version = vulkan_1_1 };
    return gpu.createDevice(.{ .shader_formats = .{ .spirv = true }, .name = "vulkan", .vulkan_options = &options }) catch |e| {
        std.debug.print("zplatform gpu tests: SDL made no Vulkan 1.1 device: {s}\n", .{err.lastError()});
        return e;
    };
}

/// `VK_API_VERSION_1_1`: the major version from bit 22, the minor from 12.
const vulkan_1_1: u32 = (1 << 22) | (1 << 12);

fn closeDevice(device: *gpu.Device) void {
    device.destroy();
    init.quitSubSystem(video);
}

const size = 64;
const rgba8: gpu.TextureFormat = .r8g8b8a8_unorm;

/// A clear color whose channels are exact in 8 bits.
const clear_bytes = [4]u8{ 16, 32, 48, 255 };
const clear_color: pixels.FColor = .{ .r = 16.0 / 255.0, .g = 32.0 / 255.0, .b = 48.0 / 255.0, .a = 1 };
/// The 1x1 texture's texel, and the tint the fragment shader multiplies it
/// by: the triangle is (0, 100, 50, 255).
const texel = [4]u8{ 200, 100, 50, 255 };
const tint = [4]f32{ 0, 1, 1, 1 };
const covered = [4]u8{ 0, 100, 50, 255 };
/// The triangle's vertices, one to the left of where they are drawn: the
/// vertex uniform's offset moves them right by 1, to (-1, -1), (-1, 1) and
/// (0, 0), a triangle along the left edge, its tip at the centre.
const vertices = [3][2]f32{ .{ -2, -1 }, .{ -2, 1 }, .{ -1, 0 } };
const shift = [4]f32{ 1, 0, 0, 0 };

/// What the triangle test and the frame test share: the pipeline, the
/// vertices, the sampled texture and sampler, and the 64x64 target.
const Scene = struct {
    device: *gpu.Device,
    pipeline: *gpu.GraphicsPipeline,
    vertex_buffer: *gpu.Buffer,
    sampled: *gpu.Texture,
    sampler: *gpu.Sampler,
    target: *gpu.Texture,

    fn create(device: *gpu.Device) !Scene {
        const vertex_code = try shaderCode(device, triangle_vertex);
        const fragment_code = try shaderCode(device, triangle_fragment);
        const vertex_shader = try device.createShader(&.{
            .code_size = vertex_code.bytes.len,
            .code = vertex_code.bytes.ptr,
            .entrypoint = vertex_code.entrypoint,
            .format = vertex_code.format,
            .stage = .vertex,
            .num_uniform_buffers = 1,
        });
        defer device.release(vertex_shader);
        const fragment_shader = try device.createShader(&.{
            .code_size = fragment_code.bytes.len,
            .code = fragment_code.bytes.ptr,
            .entrypoint = fragment_code.entrypoint,
            .format = fragment_code.format,
            .stage = .fragment,
            .num_samplers = 1,
            .num_uniform_buffers = 1,
        });
        defer device.release(fragment_shader);

        const buffers = [_]gpu.VertexBufferDescription{.{ .slot = 0, .pitch = @sizeOf([2]f32) }};
        const attributes = [_]gpu.VertexAttribute{.{ .location = 0, .buffer_slot = 0, .format = .float2, .offset = 0 }};
        const colors = [_]gpu.ColorTargetDescription{.{ .format = rgba8 }};
        const pipeline = try device.createGraphicsPipeline(&.{
            .vertex_shader = vertex_shader,
            .fragment_shader = fragment_shader,
            .vertex_input_state = try .init(&buffers, &attributes),
            .target_info = try .init(&colors, null),
        });
        errdefer device.release(pipeline);

        const vertex_buffer = try device.createBuffer(&.{ .usage = .{ .vertex = true }, .size = @sizeOf(@TypeOf(vertices)) });
        errdefer device.release(vertex_buffer);
        const sampled = try device.createTexture(&.{ .format = rgba8, .usage = .{ .sampler = true }, .width = 1, .height = 1 });
        errdefer device.release(sampled);
        const sampler = try device.createSampler(&.{ .address_mode_u = .clamp_to_edge, .address_mode_v = .clamp_to_edge });
        errdefer device.release(sampler);
        const target = try device.createTexture(&.{ .format = rgba8, .usage = .{ .color_target = true }, .width = size, .height = size });
        errdefer device.release(target);

        // The vertices and the texel, through two upload transfer buffers.
        const vertex_upload = try device.createTransferBuffer(&.{ .usage = .upload, .size = @sizeOf(@TypeOf(vertices)) });
        defer device.release(vertex_upload);
        const mapped_vertices = try device.mapTransferBuffer([2]f32, vertex_upload, vertices.len, false);
        @memcpy(mapped_vertices, &vertices);
        device.unmapTransferBuffer(vertex_upload);
        const texel_upload = try device.createTransferBuffer(&.{ .usage = .upload, .size = 4 });
        defer device.release(texel_upload);
        const mapped_texel = try device.mapTransferBuffer([4]u8, texel_upload, 1, false);
        mapped_texel[0] = texel;
        device.unmapTransferBuffer(texel_upload);

        const commands = try device.acquireCommandBuffer();
        const copy = try commands.beginCopyPass();
        copy.uploadToBuffer(&.{ .transfer_buffer = vertex_upload }, &.{ .buffer = vertex_buffer, .size = @sizeOf(@TypeOf(vertices)) }, false);
        copy.uploadToTexture(&.{ .transfer_buffer = texel_upload }, &.{ .texture = sampled, .w = 1, .h = 1 }, false);
        copy.end();
        try commands.submit();

        return .{ .device = device, .pipeline = pipeline, .vertex_buffer = vertex_buffer, .sampled = sampled, .sampler = sampler, .target = target };
    }

    fn destroy(self: Scene) void {
        self.device.release(self.target);
        self.device.release(self.sampler);
        self.device.release(self.sampled);
        self.device.release(self.vertex_buffer);
        self.device.release(self.pipeline);
    }

    /// Records the triangle into `commands`: a render pass clearing the
    /// target, the pipeline, the vertices, the sampler, both uniforms and
    /// one draw.
    fn draw(self: Scene, commands: gpu.CommandBuffer) !void {
        const pass = try commands.beginRenderPass(&.{.{ .texture = self.target, .load_op = .clear, .clear_color = clear_color }}, null);
        pass.bindGraphicsPipeline(self.pipeline);
        pass.bindVertexBuffers(0, &.{.{ .buffer = self.vertex_buffer }});
        pass.bindFragmentSamplers(0, &.{.{ .texture = self.sampled, .sampler = self.sampler }});
        commands.pushVertexUniformData(0, &shift);
        commands.pushFragmentUniformData(0, &tint);
        pass.drawPrimitives(3, 1, 0, 0);
        pass.end();
    }
};

/// Downloads `texture`'s `w` by `h` level `level` in a copy pass of its
/// own, waits on the fence, and returns its RGBA8 pixels in `out`.
fn download(device: *gpu.Device, texture: *gpu.Texture, level: u32, w: u32, h: u32, out: [][4]u8) !void {
    const transfer = try device.createTransferBuffer(&.{ .usage = .download, .size = w * h * 4 });
    defer device.release(transfer);
    const commands = try device.acquireCommandBuffer();
    const copy = try commands.beginCopyPass();
    copy.downloadFromTexture(&.{ .texture = texture, .mip_level = level, .w = w, .h = h }, &.{ .transfer_buffer = transfer });
    copy.end();
    const fence = try commands.submitAndAcquireFence();
    defer device.release(fence);
    try device.waitForFences(true, &.{fence});
    try expect(device.queryFence(fence));
    const mapped = try device.mapTransferBuffer([4]u8, transfer, w * h, false);
    defer device.unmapTransferBuffer(transfer);
    @memcpy(out, mapped);
}

fn pixelAt(image: []const [4]u8, x: usize, y: usize) [4]u8 {
    return image[y * size + x];
}

// ---------------------------------------------------------------------------
// Tests that need no device

test "the texture format helpers agree with SDL's own block tables" {
    try headless.setUp();
    try expectEqual(4, gpu.TextureFormat.r8g8b8a8_unorm.texelBlockSize());
    try expectEqual(8, gpu.TextureFormat.bc1_rgba_unorm.texelBlockSize());
    try expectEqual(16, gpu.TextureFormat.r32g32b32a32_float.texelBlockSize());
    try expectEqual(64 * 64 * 4, gpu.TextureFormat.r8g8b8a8_unorm.calculateSize(64, 64, 1));
    // A BC1 block is 4x4 texels in 8 bytes: 5x5 rounds up to 2x2 blocks.
    try expectEqual(4 * 8, gpu.TextureFormat.bc1_rgba_unorm.calculateSize(5, 5, 1));

    // A compressed format stores a 1x1 and a 2x2 image in one block alike;
    // an uncompressed one stores four texels in four times the bytes.
    inline for (@typeInfo(gpu.TextureFormat).@"enum".field_names) |name| {
        const format = @field(gpu.TextureFormat, name);
        if (format == .invalid) continue;
        const one = format.calculateSize(1, 1, 1);
        const four = format.calculateSize(2, 2, 1);
        try expectEqual(format.isCompressed(), one == four);
        try expect(format.texelBlockSize() > 0);
    }

    try expectEqual(pixels.Format.rgba32, gpu.TextureFormat.r8g8b8a8_unorm.toPixelFormat().?);
    try expectEqual(gpu.TextureFormat.r8g8b8a8_unorm, gpu.TextureFormat.fromPixelFormat(pixels.Format.rgba32).?);
    try expectEqual(@as(?pixels.Format, null), gpu.TextureFormat.bc1_rgba_unorm.toPixelFormat());
    try expectEqual(@as(?pixels.Format, null), gpu.TextureFormat.invalid.toPixelFormat());
    try expectEqual(@as(?gpu.TextureFormat, null), gpu.TextureFormat.fromPixelFormat(.index8));
}

test "the GPU drivers are listed in the order SDL tries them, the list ends in null, and the platform's own is among them" {
    try headless.setUp();
    const count = gpu.getNumDrivers();
    try expect(count >= 1);
    const order = [_][]const u8{ "metal", "direct3d12", "vulkan" };
    var next: usize = 0;
    var found_metal = false;
    for (0..count) |index| {
        const name = gpu.getDriver(index).?;
        found_metal = found_metal or std.mem.eql(u8, name, "metal");
        while (next < order.len and !std.mem.eql(u8, order[next], name)) next += 1;
        try expect(next < order.len);
        next += 1;
    }
    try expectEqual(builtin.target.os.tag == .macos, found_metal);
    try expectEqual(@as(?[:0]const u8, null), gpu.getDriver(count));
    // One past int reads as past the end.
    try expectEqual(@as(?[:0]const u8, null), gpu.getDriver(std.math.maxInt(usize)));
}

test "the lists a create info points at are refused past SDL's Uint32 counts, before SDL" {
    try headless.setUp();
    const one = [_]gpu.VertexAttribute{.{ .location = 0, .buffer_slot = 0, .format = .float2, .offset = 0 }};
    const too_many = @as([*]const gpu.VertexAttribute, &one)[0 .. @as(usize, std.math.maxInt(u32)) + 1];
    try expectError(error.TooLong, gpu.VertexInputState.init(&.{}, too_many));
    const color = [_]gpu.ColorTargetDescription{.{ .format = rgba8 }};
    const too_many_colors = @as([*]const gpu.ColorTargetDescription, &color)[0 .. @as(usize, std.math.maxInt(u32)) + 1];
    try expectError(error.TooLong, gpu.GraphicsPipelineTargetInfo.init(too_many_colors, null));
    const lists: gpu.VertexInputState = try .init(&.{}, &one);
    try expectEqual(1, lists.num_vertex_attributes);
    const targets: gpu.GraphicsPipelineTargetInfo = try .init(&color, .d24_unorm);
    try expect(targets.has_depth_stencil_target);
    try expectEqual(gpu.TextureFormat.d24_unorm, targets.depth_stencil_format);
}

test "the lists a pipeline points at are refused past the slots SDL has for them" {
    try headless.setUp();
    const buffers: [gpu.vertex_buffer_slots + 1]gpu.VertexBufferDescription = @splat(.{ .slot = 0, .pitch = 8 });
    const attributes: [gpu.vertex_attribute_slots + 1]gpu.VertexAttribute = @splat(.{ .location = 0, .buffer_slot = 0, .format = .float2, .offset = 0 });
    try expectError(error.TooLong, gpu.VertexInputState.init(&buffers, &.{}));
    try expectError(error.TooLong, gpu.VertexInputState.init(&.{}, &attributes));
    const full: gpu.VertexInputState = try .init(buffers[0..gpu.vertex_buffer_slots], attributes[0..gpu.vertex_attribute_slots]);
    try expectEqual(16, full.num_vertex_buffers);
    try expectEqual(16, full.num_vertex_attributes);
    const colors: [gpu.color_target_slots + 1]gpu.ColorTargetDescription = @splat(.{ .format = rgba8 });
    try expectError(error.TooLong, gpu.GraphicsPipelineTargetInfo.init(&colors, null));
    const targets: gpu.GraphicsPipelineTargetInfo = try .init(colors[0..gpu.color_target_slots], null);
    try expectEqual(8, targets.num_color_targets);
}

test "an attribute's buffer slot indexes the pipeline's buffers when they are listed by slot" {
    try headless.setUp();
    const buffers = [_]gpu.VertexBufferDescription{ .{ .slot = 0, .pitch = 8 }, .{ .slot = 3, .pitch = 8 } };
    const first: gpu.VertexAttribute = .{ .location = 0, .buffer_slot = 0, .format = .float2, .offset = 0 };
    const sparse: gpu.VertexAttribute = .{ .location = 1, .buffer_slot = 3, .format = .float2, .offset = 0 };
    try expect(pipelines.slotsIndexBuffers(&buffers, &.{first}));
    try expect(!pipelines.slotsIndexBuffers(&buffers, &.{ first, sparse }));
    try expect(!pipelines.slotsIndexBuffers(&.{}, &.{first}));
    try expect(pipelines.slotsIndexBuffers(&.{}, &.{}));
    // Out of order, an index gives another buffer, which matters where its
    // rate is another.
    const second: gpu.VertexAttribute = .{ .location = 1, .buffer_slot = 1, .format = .float2, .offset = 0 };
    const swapped = [_]gpu.VertexBufferDescription{ .{ .slot = 1, .pitch = 8, .input_rate = .instance }, .{ .slot = 0, .pitch = 8 } };
    try expect(!pipelines.slotsIndexBuffers(&swapped, &.{ first, second }));
    const alike = [_]gpu.VertexBufferDescription{ .{ .slot = 1, .pitch = 8 }, .{ .slot = 0, .pitch = 8 } };
    try expect(pipelines.slotsIndexBuffers(&alike, &.{ first, second }));
}

test "the options name SDL's properties" {
    try headless.setUp();
    const props = try properties.Properties.create();
    defer props.destroy();
    var vulkan_options: gpu.VulkanOptions = .{ .vulkan_api_version = 1 << 22 };
    const options: gpu.DeviceOptions = .{
        .shader_formats = .{ .msl = true, .spirv = true },
        .debug_mode = true,
        .name = "metal",
        .feature_anisotropy = false,
        .d3d12_agility_sdk_version = 615,
        .vulkan_options = &vulkan_options,
    };
    try device_options.write(options, props);
    try expect(props.get(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_MSL_BOOLEAN, false));
    try expect(props.get(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_SPIRV_BOOLEAN, false));
    try expect(!props.get(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_DXIL_BOOLEAN, false));
    try expect(props.get(.SDL_PROP_GPU_DEVICE_CREATE_DEBUGMODE_BOOLEAN, false));
    try expectEqualStrings("metal", props.get(.SDL_PROP_GPU_DEVICE_CREATE_NAME_STRING, null).?);
    try expect(!props.get(.SDL_PROP_GPU_DEVICE_CREATE_FEATURE_ANISOTROPY_BOOLEAN, true));
    try expectEqual(615, props.get(.SDL_PROP_GPU_DEVICE_CREATE_D3D12_AGILITY_SDK_VERSION_NUMBER, 0));
    try expectEqual(@as(?*anyopaque, &vulkan_options), props.get(.SDL_PROP_GPU_DEVICE_CREATE_VULKAN_OPTIONS_POINTER, null));
    // Unset options leave SDL's defaults: no property at all.
    try expect(props.get(.SDL_PROP_GPU_DEVICE_CREATE_VERBOSE_BOOLEAN, true));
}

test "options cover SDL's creation properties" {
    try headless.setUp();
    const props = try properties.Properties.create();
    defer props.destroy();
    var vulkan_options: gpu.VulkanOptions = .{};
    try device_options.write(.{
        .shader_formats = .{ .private = true, .spirv = true, .dxbc = true, .dxil = true, .msl = true, .metallib = true },
        .debug_mode = true,
        .prefer_low_power = true,
        .verbose = false,
        .name = "metal",
        .feature_clip_distance = false,
        .feature_depth_clamping = false,
        .feature_indirect_draw_first_instance = false,
        .feature_anisotropy = false,
        .d3d12_allow_fewer_resource_slots = true,
        .d3d12_semantic_name = "ATTRIBUTE",
        .d3d12_agility_sdk_version = 615,
        .d3d12_agility_sdk_path = "D3D12",
        .vulkan_require_hardware_acceleration = true,
        .vulkan_options = &vulkan_options,
        .metal_allow_macfamily1 = true,
    }, props);
    try creation_properties.expectCovered("SDL_PROP_GPU_DEVICE_CREATE_", props, &.{});
}

test "each option is written as its own property" {
    try headless.setUp();
    const msl_and_debug = [_][:0]const u8{
        c.gpu.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_MSL_BOOLEAN,
        c.gpu.SDL_PROP_GPU_DEVICE_CREATE_DEBUGMODE_BOOLEAN,
    };
    // One option at a time, so that two of one type cannot trade places.
    inline for (.{
        .{ "prefer_low_power", true, .SDL_PROP_GPU_DEVICE_CREATE_PREFERLOWPOWER_BOOLEAN },
        .{ "verbose", false, .SDL_PROP_GPU_DEVICE_CREATE_VERBOSE_BOOLEAN },
        .{ "name", "metal", .SDL_PROP_GPU_DEVICE_CREATE_NAME_STRING },
        .{ "feature_clip_distance", false, .SDL_PROP_GPU_DEVICE_CREATE_FEATURE_CLIP_DISTANCE_BOOLEAN },
        .{ "feature_depth_clamping", false, .SDL_PROP_GPU_DEVICE_CREATE_FEATURE_DEPTH_CLAMPING_BOOLEAN },
        .{ "feature_indirect_draw_first_instance", false, .SDL_PROP_GPU_DEVICE_CREATE_FEATURE_INDIRECT_DRAW_FIRST_INSTANCE_BOOLEAN },
        .{ "feature_anisotropy", false, .SDL_PROP_GPU_DEVICE_CREATE_FEATURE_ANISOTROPY_BOOLEAN },
        .{ "d3d12_allow_fewer_resource_slots", true, .SDL_PROP_GPU_DEVICE_CREATE_D3D12_ALLOW_FEWER_RESOURCE_SLOTS_BOOLEAN },
        .{ "d3d12_semantic_name", "ATTRIBUTE", .SDL_PROP_GPU_DEVICE_CREATE_D3D12_SEMANTIC_NAME_STRING },
        .{ "d3d12_agility_sdk_version", 615, .SDL_PROP_GPU_DEVICE_CREATE_D3D12_AGILITY_SDK_VERSION_NUMBER },
        .{ "d3d12_agility_sdk_path", "D3D12", .SDL_PROP_GPU_DEVICE_CREATE_D3D12_AGILITY_SDK_PATH_STRING },
        .{ "vulkan_require_hardware_acceleration", true, .SDL_PROP_GPU_DEVICE_CREATE_VULKAN_REQUIRE_HARDWARE_ACCELERATION_BOOLEAN },
        .{ "metal_allow_macfamily1", true, .SDL_PROP_GPU_DEVICE_CREATE_METAL_ALLOW_MACFAMILY1_BOOLEAN },
    }) |case| {
        const field, const value, const property = case;
        const props = try properties.Properties.create();
        defer props.destroy();
        var options: gpu.DeviceOptions = .{ .shader_formats = .{ .msl = true } };
        @field(options, field) = value;
        try device_options.write(options, props);
        try creation_properties.expectOnly(props, &(msl_and_debug ++ .{@field(c.gpu, @tagName(property))}));
        switch (@TypeOf(value)) {
            bool => try expectEqual(value, props.get(property, !value)),
            comptime_int => try expectEqual(@as(i64, value), props.get(property, 0)),
            else => try expectEqualStrings(value, props.get(property, null) orelse return error.PropertyMissing),
        }
    }
}

test "defaults write no property" {
    try headless.setUp();
    const props = try properties.Properties.create();
    defer props.destroy();
    try device_options.write(.{ .shader_formats = .{ .msl = true } }, props);
    try creation_properties.expectOnly(props, &.{
        c.gpu.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_MSL_BOOLEAN,
        c.gpu.SDL_PROP_GPU_DEVICE_CREATE_DEBUGMODE_BOOLEAN,
    });
    // SDL reads a missing debug mode as true, so it is written as false.
    try expect(!props.get(.SDL_PROP_GPU_DEVICE_CREATE_DEBUGMODE_BOOLEAN, true));
}

// ---------------------------------------------------------------------------
// Tests on a device

test "a device reports its driver, its shader formats and its properties" {
    try headless.setUp();
    const device = try openDevice();
    defer closeDevice(device);
    const driver = try device.getDriver();
    if (vulkan_proof.running()) {
        try expectEqualStrings("vulkan", driver);
        try expect(device.getShaderFormats().spirv);
    } else if (builtin.target.os.tag == .macos) {
        try expectEqualStrings("metal", driver);
        try expect(device.getShaderFormats().msl);
    }
    const props = try device.getProperties();
    try expect(props.get(.SDL_PROP_GPU_DEVICE_NAME_STRING, null) != null);
    try expect(device.textureSupportsFormat(rgba8, .@"2d", .{ .sampler = true, .color_target = true }));
    try expect(device.textureSupportsSampleCount(rgba8, .@"1"));
    try expect(try gpu.supports(.{ .shader_formats = .{ .msl = true, .spirv = true } }));
    try expect(!try gpu.supports(.{ .shader_formats = .{ .msl = true }, .name = "no-such-driver" }));
}

test "a device is the one its options ask for" {
    try headless.setUp();
    const vulkan = vulkan_proof.running();
    if (builtin.target.os.tag != .macos and !vulkan) return error.SkipZigTest;
    try gpu_video.start();
    defer init.quitSubSystem(video);
    const options: gpu.DeviceOptions = if (vulkan)
        .{ .shader_formats = .{ .spirv = true }, .name = "vulkan", .verbose = false }
    else
        .{ .shader_formats = .{ .msl = true }, .name = "metal", .verbose = false };
    try expect(try gpu.supports(options));
    const device = gpu.createDevice(options) catch |e| return noDevice(e);
    defer device.destroy();
    try expectEqualStrings(options.name.?, try device.getDriver());
}

test "a sampled, tinted triangle renders into an offscreen texture and reads back" {
    try headless.setUp();
    const device = try openDevice();
    defer closeDevice(device);
    const scene = try Scene.create(device);
    defer scene.destroy();

    const commands = try device.acquireCommandBuffer();
    try scene.draw(commands);
    try commands.submit();

    var image: [size * size][4]u8 = undefined;
    try download(device, scene.target, 0, size, size, &image);
    // Inside the triangle: along the left edge, at mid-height.
    try expectEqual(covered, pixelAt(&image, 4, 32));
    try expectEqual(covered, pixelAt(&image, 24, 32));
    // Outside it: the right half, and the left corners.
    try expectEqual(clear_bytes, pixelAt(&image, 48, 32));
    try expectEqual(clear_bytes, pixelAt(&image, 4, 2));
    try expectEqual(clear_bytes, pixelAt(&image, 4, 61));
}

test "an image uploads tightly packed, and a download given both pitches spaces its rows by them" {
    try headless.setUp();
    const device = try openDevice();
    defer closeDevice(device);
    const w = 3;
    const h = 2;
    const image = [h][w][4]u8{
        .{ .{ 1, 2, 3, 4 }, .{ 5, 6, 7, 8 }, .{ 9, 10, 11, 12 } },
        .{ .{ 13, 14, 15, 16 }, .{ 17, 18, 19, 20 }, .{ 21, 22, 23, 24 } },
    };
    const texture = try device.createTexture(&.{ .format = rgba8, .usage = .{ .sampler = true }, .width = w, .height = h });
    defer device.release(texture);
    const upload = try device.createTransferBuffer(&.{ .usage = .upload, .size = @sizeOf(@TypeOf(image)) });
    defer device.release(upload);
    const source = try device.mapTransferBuffer([w][4]u8, upload, h, false);
    @memcpy(source, &image);
    device.unmapTransferBuffer(upload);
    const pitch = 5;
    const spaced = try device.createTransferBuffer(&.{ .usage = .download, .size = pitch * h * 4 });
    defer device.release(spaced);

    const commands = try device.acquireCommandBuffer();
    const copy = try commands.beginCopyPass();
    copy.uploadToTexture(&.{ .transfer_buffer = upload }, &.{ .texture = texture, .w = w, .h = h }, false);
    copy.downloadFromTexture(
        &.{ .texture = texture, .w = w, .h = h },
        &.{ .transfer_buffer = spaced, .pixels_per_row = pitch, .rows_per_layer = h },
    );
    copy.end();
    const fence = try commands.submitAndAcquireFence();
    defer device.release(fence);
    try device.waitForFences(true, &.{fence});
    const rows = try device.mapTransferBuffer([pitch][4]u8, spaced, h, false);
    defer device.unmapTransferBuffer(spaced);
    for (rows, image) |row, expected| try expectEqual(expected, row[0..w].*);
}

test "a compute shader writes a storage buffer, read back through a download" {
    try headless.setUp();
    const device = try openComputeDevice();
    defer closeDevice(device);
    const code = try shaderCode(device, compute);
    const pipeline = try device.createComputePipeline(&.{
        .code_size = code.bytes.len,
        .code = code.bytes.ptr,
        .entrypoint = code.entrypoint,
        .format = code.format,
        .num_readwrite_storage_buffers = 1,
        .num_uniform_buffers = 1,
        .threadcount_x = 64,
    });
    defer device.release(pipeline);
    const count = 64;
    const storage = try device.createBuffer(&.{ .usage = .{ .compute_storage_write = true }, .size = count * 4 });
    defer device.release(storage);
    device.setName(storage, "zplatform compute storage");
    const transfer = try device.createTransferBuffer(&.{ .usage = .download, .size = count * 4 });
    defer device.release(transfer);

    const k: u32 = 7;
    const commands = try device.acquireCommandBuffer();
    commands.pushDebugGroup("zplatform compute");
    const pass = try commands.beginComputePass(&.{}, &.{.{ .buffer = storage }});
    pass.bindPipeline(pipeline);
    commands.pushComputeUniformData(0, &k);
    pass.dispatch(1, 1, 1);
    pass.end();
    commands.popDebugGroup();
    const copy = try commands.beginCopyPass();
    copy.downloadFromBuffer(&.{ .buffer = storage, .size = count * 4 }, &.{ .transfer_buffer = transfer });
    copy.end();
    const fence = try commands.submitAndAcquireFence();
    defer device.release(fence);
    try device.waitForFences(true, &.{fence});

    const values = try device.mapTransferBuffer(u32, transfer, count, false);
    defer device.unmapTransferBuffer(transfer);
    for (values, 0..) |value, i| try expectEqual(@as(u32, @intCast(i)) * 3 + k, value);
}

test "a blit scales and clears, and generated mipmaps carry level 0 down to 1x1" {
    try headless.setUp();
    const device = try openDevice();
    defer closeDevice(device);
    const levels = 7; // 64, 32, 16, 8, 4, 2, 1
    const source = try device.createTexture(&.{ .format = rgba8, .usage = .{ .sampler = true, .color_target = true }, .width = size, .height = size, .num_levels = levels });
    defer device.release(source);
    device.setName(source, "zplatform mipmapped");
    const small = 8;
    const destination = try device.createTexture(&.{ .format = rgba8, .usage = .{ .sampler = true, .color_target = true }, .width = small, .height = small });
    defer device.release(destination);

    const other: pixels.FColor = .{ .r = 1, .g = 0, .b = 0, .a = 1 };
    const commands = try device.acquireCommandBuffer();
    commands.insertDebugLabel("zplatform clear level 0");
    const pass = try commands.beginRenderPass(&.{.{ .texture = source, .load_op = .clear, .clear_color = clear_color }}, null);
    pass.end();
    commands.generateMipmaps(source);
    // The whole 64x64 level 0 into the top-left 4x4 of an 8x8 texture,
    // whose rest the blit clears to red.
    commands.blitTexture(&.{
        .source = .{ .texture = source, .w = size, .h = size },
        .destination = .{ .texture = destination, .w = 4, .h = 4 },
        .load_op = .clear,
        .clear_color = other,
        .filter = .linear,
    });
    try commands.submit();

    var lowest: [1][4]u8 = undefined;
    try download(device, source, levels - 1, 1, 1, &lowest);
    try expectEqual(clear_bytes, lowest[0]);
    var blitted: [small * small][4]u8 = undefined;
    try download(device, destination, 0, small, small, &blitted);
    try expectEqual(clear_bytes, blitted[1 * small + 1]);
    try expectEqual([4]u8{ 255, 0, 0, 255 }, blitted[6 * small + 6]);
}

test "fences signal, are waited on all or any, and a buffer is cancelled before it is submitted" {
    try headless.setUp();
    const device = try openDevice();
    defer closeDevice(device);
    const first = try (try device.acquireCommandBuffer()).submitAndAcquireFence();
    defer device.release(first);
    const second = try (try device.acquireCommandBuffer()).submitAndAcquireFence();
    defer device.release(second);
    try device.waitForFences(false, &.{ first, second });
    try device.waitForFences(true, &.{ first, second });
    try expect(device.queryFence(first));
    try expect(device.queryFence(second));

    const cancelled = try device.acquireCommandBuffer();
    cancelled.pushDebugGroup("never run");
    cancelled.insertDebugLabel("never run");
    cancelled.popDebugGroup();
    // Metal takes no missing string, which these would be (UPSTREAM.md).
    cancelled.pushDebugGroup("cut \xe2\x9c");
    cancelled.insertDebugLabel("cut \xe2\x9c");
    cancelled.popDebugGroup();
    try cancelled.cancel();
    try device.waitForIdle();
    try device.setAllowedFramesInFlight(3);
    device.gdkSuspend();
    device.gdkResume();
}

test "SDL's refusals reach the caller as errors" {
    try headless.setUp();
    try gpu_video.start();
    defer init.quitSubSystem(video);
    try expectError(error.SdlFailed, gpu.createDevice(.{ .shader_formats = .{ .msl = true, .spirv = true }, .name = "no-such-driver" }));

    const device = try openDevice();
    defer closeDevice(device);
    const code = try shaderCode(device, .{ .msl = "this is not MSL", .spirv = "this is no SPIRV", .entrypoint = "main" });
    err.setError("an older failure", .{});
    try expectError(error.SdlFailed, device.createShader(&.{
        .code_size = code.bytes.len,
        .code = code.bytes.ptr,
        .entrypoint = code.entrypoint,
        .format = code.format,
        .stage = .vertex,
    }));
    // Metal's reason goes only to SDL's log. A failure of this line means
    // SDL sets an error now, and `createShader`'s doc should say so.
    try expectEqual(code.format.msl, std.mem.eql(u8, "an older failure", err.lastError()));

    // An entry point's name that is not UTF-8, before SDL is called.
    try expectError(error.SdlFailed, device.createShader(&.{
        .code_size = code.bytes.len,
        .code = code.bytes.ptr,
        .entrypoint = "cut \xe2\x9c",
        .format = code.format,
        .stage = .vertex,
    }));
    try expect(std.mem.find(u8, err.lastError(), "entry point is not UTF-8") != null);
    try expectError(error.SdlFailed, device.createComputePipeline(&.{
        .code_size = code.bytes.len,
        .code = code.bytes.ptr,
        .entrypoint = "cut \xe2\x9c",
        .format = code.format,
    }));
    try expect(std.mem.find(u8, err.lastError(), "entry point is not UTF-8") != null);

    const target = try device.createTexture(&.{ .format = rgba8, .usage = .{ .color_target = true }, .width = 4, .height = 4 });
    defer device.release(target);
    const buffer = try device.createBuffer(&.{ .usage = .{ .compute_storage_write = true }, .size = 4 });
    defer device.release(buffer);
    const commands = try device.acquireCommandBuffer();
    // More color targets than SDL's 8, and more written storage buffers.
    const nine_targets: [9]gpu.ColorTargetInfo = @splat(.{ .texture = target });
    try expectError(error.SdlFailed, commands.beginRenderPass(&nine_targets, null));
    const nine_buffers: [9]gpu.StorageBufferReadWriteBinding = @splat(.{ .buffer = buffer });
    try expectError(error.SdlFailed, commands.beginComputePass(&.{}, &nine_buffers));
    // Past SDL's Uint32 count, before SDL is called.
    const too_many = @as([*]const gpu.ColorTargetInfo, &nine_targets)[0 .. @as(usize, std.math.maxInt(u32)) + 1];
    try expectError(error.TooLong, commands.beginRenderPass(too_many, null));
    try commands.cancel();
}

test "a window's swapchain: refused before the claim, then its format, parameters and a frame presented" {
    try headless.setUp();
    const device = try openDevice();
    defer closeDevice(device);
    // A hidden window, so nothing shows. The claim needs a video driver
    // that makes the backend's surfaces: Metal's always does, and Vulkan's
    // is known to in the proof.
    const metal = std.mem.eql(u8, try device.getDriver(), "metal");
    if (!metal and !vulkan_proof.running()) return error.SkipZigTest;
    const window = try windows.create("zplatform gpu test", 64, 64, .{ .hidden = true });
    defer window.destroy();

    // Unclaimed: every swapchain call fails.
    try expectError(error.SdlFailed, device.getSwapchainTextureFormat(window));
    try expectError(error.SdlFailed, device.setSwapchainParameters(window, .sdr, .vsync));
    try expectError(error.SdlFailed, device.waitForSwapchain(window));
    const refused = try device.acquireCommandBuffer();
    try expectError(error.SdlFailed, refused.acquireSwapchainTexture(window));
    try expectError(error.SdlFailed, refused.waitAndAcquireSwapchainTexture(window));
    try refused.cancel();
    const transparent = try windows.create("zplatform gpu test", 64, 64, .{ .hidden = true, .transparent = true });
    defer transparent.destroy();
    try expectError(error.SdlFailed, device.claimWindow(transparent));

    // Claimed twice, it takes two releases; the last leaves it unclaimed.
    try device.claimWindow(window);
    try device.claimWindow(window);
    device.releaseWindow(window);
    _ = try device.getSwapchainTextureFormat(window);
    device.releaseWindow(window);
    try expectError(error.SdlFailed, device.getSwapchainTextureFormat(window));

    try device.claimWindow(window);
    defer device.releaseWindow(window);
    try expectEqual(gpu.TextureFormat.b8g8r8a8_unorm, try device.getSwapchainTextureFormat(window));
    try expect(device.windowSupportsPresentMode(window, .vsync));
    try expect(device.windowSupportsSwapchainComposition(window, .sdr));
    // Metal has no mailbox mode; a Vulkan driver may. Either way SDL sets
    // the mode exactly when it says the window supports it.
    const mailbox = device.windowSupportsPresentMode(window, .mailbox);
    if (metal) try expect(!mailbox);
    if (mailbox) {
        try device.setSwapchainParameters(window, .sdr, .mailbox);
    } else try expectError(error.SdlFailed, device.setSwapchainParameters(window, .sdr, .mailbox));
    try device.setSwapchainParameters(window, .sdr, .vsync);
    try device.setAllowedFramesInFlight(2);

    // One frame: clear the swapchain texture, and present it with the
    // submit. Metal, after the wait, has one; Vulkan gives a hidden window
    // none.
    try device.waitForSwapchain(window);
    const commands = try device.acquireCommandBuffer();
    if (try commands.acquireSwapchainTexture(window)) |swapchain| {
        try expect(swapchain.width > 0 and swapchain.height > 0);
        const pass = try commands.beginRenderPass(&.{.{ .texture = swapchain.texture, .load_op = .clear, .clear_color = clear_color }}, null);
        pass.end();
    } else try expect(!metal);
    try commands.submit();

    // Frames whose recording fails after the acquire, more of them than a
    // swapchain has textures: submitted all the same, they leave the
    // swapchain able to present the next.
    for (0..5) |_| try expectError(error.RecordingFailed, failingFrame(device, window));

    // The presenting frame allocates nothing once SDL's fences and its
    // command buffer's window list have grown to the frames in flight. Each
    // waits for the GPU, or how many are in flight would be up to its speed.
    const presenting: PresentFrame = .{ .device = device, .window = window, .always_drawn = metal };
    for (0..4) |_| try presenting.run();
    try headless.requireSeam();
    try allocation.expectNone(presenting);
    try device.waitForIdle();
}

/// A frame that fails once it has acquired the swapchain texture, in the
/// shape `CommandBuffer.cancel` documents.
fn failingFrame(device: *gpu.Device, window: *Window) !void {
    const commands = try device.acquireCommandBuffer();
    const swapchain = commands.waitAndAcquireSwapchainTexture(window) catch |e| {
        commands.cancel() catch {};
        return e;
    };
    const recorded = recordAndFail(commands, swapchain);
    try commands.submit();
    try recorded;
}

fn recordAndFail(commands: gpu.CommandBuffer, swapchain: ?gpu.SwapchainTexture) !void {
    if (swapchain) |target| {
        const pass = try commands.beginRenderPass(&.{.{ .texture = target.texture, .load_op = .clear, .clear_color = clear_color }}, null);
        defer pass.end();
        return error.RecordingFailed;
    }
    return error.RecordingFailed;
}

/// A presenting frame: wait for and acquire the swapchain texture, clear
/// it, submit, and wait until the GPU has finished it.
const PresentFrame = struct {
    device: *gpu.Device,
    window: *Window,
    /// Whether SDL must give a texture once it has waited.
    always_drawn: bool,

    pub fn run(self: PresentFrame) !void {
        const commands = try self.device.acquireCommandBuffer();
        if (try commands.waitAndAcquireSwapchainTexture(self.window)) |swapchain| {
            const pass = try commands.beginRenderPass(&.{.{ .texture = swapchain.texture, .load_op = .clear, .clear_color = clear_color }}, null);
            pass.end();
        } else if (self.always_drawn) {
            try commands.submit();
            return error.NoSwapchainTexture;
        }
        const fence = try commands.submitAndAcquireFence();
        defer self.device.release(fence);
        var waited: u32 = 0;
        while (!self.device.queryFence(fence)) : (waited += 1) {
            if (waited == 5_000) return error.GpuNeverFinishedTheFrame;
            c.timer.SDL_Delay(1);
        }
        // With the frame done this returns at once: it puts what the frame
        // used back in SDL's pools.
        try self.device.waitForIdle();
    }
};

test "the steady frame allocates nothing: acquire, a render pass with pipeline, vertices, sampler and uniforms, a draw, submit" {
    try headless.requireSeam();
    const device = try openDevice();
    defer closeDevice(device);
    const scene = try Scene.create(device);
    defer scene.destroy();
    try device.waitForIdle();
    try allocation.expectNone(Frame{ .scene = scene, .fenced = false });
    try allocation.expectNone(Frame{ .scene = scene, .fenced = true });
}

test "frames that only wait on their fence allocate for a second frame in flight, once" {
    try headless.requireSeam();
    const device = try openDevice();
    defer closeDevice(device);
    const scene = try Scene.create(device);
    defer scene.destroy();
    try device.waitForIdle();
    const frame: Frame = .{ .scene = scene, .fenced = true };
    try frame.run();
    // Waiting on the fence cleans nothing: the next submit does. It also
    // cleans the frame it submits, if the GPU has finished that one already
    // (`SDL_gpu_metal.m:4119-4126`). So the first frame that finds the one
    // before it uncleaned makes the second fence, a second place in the list
    // of submitted command buffers, and two in the second command buffer's
    // list of uniform buffers. Which frame that is depends on the GPU's speed.
    // Those four are Metal's; elsewhere the test asks for no more than that
    // the frames do not each allocate.
    const metal = builtin.target.os.tag == .macos and !vulkan_proof.running();
    const frames = 64;
    const most: usize = if (metal) 4 else frames / 2;
    const before = headless.counts().allocations;
    for (0..frames) |_| {
        const commands = try device.acquireCommandBuffer();
        try scene.draw(commands);
        const fence = try commands.submitAndAcquireFence();
        defer device.release(fence);
        try device.waitForFences(true, &.{fence});
    }
    try expect(headless.counts().allocations - before <= most);
}

/// One frame of the triangle, waited on with its fence where `fenced`. It
/// then waits for the device to be idle, which puts what it used back in
/// SDL's pools: each frame finds them as the last one did, however fast the
/// GPU is.
const Frame = struct {
    scene: Scene,
    fenced: bool,

    pub fn run(self: Frame) !void {
        const device = self.scene.device;
        const commands = try device.acquireCommandBuffer();
        try self.scene.draw(commands);
        if (self.fenced) {
            const fence = try commands.submitAndAcquireFence();
            defer device.release(fence);
            try device.waitForFences(true, &.{fence});
        } else try commands.submit();
        try device.waitForIdle();
    }
};

test "a Vulkan device, where the host has a Vulkan driver, clears a texture and reads it back" {
    try headless.setUp();
    try gpu_video.start();
    defer init.quitSubSystem(video);
    const device = gpu.createDevice(.{ .shader_formats = .{ .spirv = true }, .name = "vulkan" }) catch
        return vulkan_proof.skip("no Vulkan device on this host ({s}); the Vulkan backend is not exercised here", .{err.lastError()});
    defer device.destroy();
    try expectEqualStrings("vulkan", try device.getDriver());
    const target = try device.createTexture(&.{ .format = rgba8, .usage = .{ .color_target = true }, .width = size, .height = size });
    defer device.release(target);
    const commands = try device.acquireCommandBuffer();
    const pass = try commands.beginRenderPass(&.{.{ .texture = target, .load_op = .clear, .clear_color = clear_color }}, null);
    pass.end();
    try commands.submit();
    var image: [size * size][4]u8 = undefined;
    try download(device, target, 0, size, size, &image);
    for (image) |pixel| try expectEqual(clear_bytes, pixel);
}
