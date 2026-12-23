//! The death tests of the GPU API's contracts and thread checks.
//!
//! The contracts keep SDL inside its own arrays: a bind whose slots reach
//! past the stage's (SDL's own check wraps in `Uint32`, and its backends
//! then write past their arrays), a uniform push longer than SDL's
//! 32768-byte uniform buffer, and a shader or pipeline that counts more
//! resources, vertex buffers, attributes or color targets than SDL's arrays
//! hold (which SDL checks only in debug mode). They are `aegis.assert.invariant`, on in
//! every build, so each must stop the child in Debug, ReleaseSafe and
//! ReleaseFast alike, naming the contract, before SDL is called; the dying
//! cases use a pass, command buffer or device no SDL call made, which SDL is
//! never reached with. The binds and the pushes have a case at their bound
//! that must run through on a real device.
//!
//! The thread checks: a command buffer used off the thread that acquired
//! it, and a main-thread call (`metal.createView`) made on another thread,
//! must stop the child in Debug and ReleaseSafe; in ReleaseFast, where the
//! checks are compiled out, they must run through.
//!
//! The cases that need a real device (the bounds, the command buffer's
//! thread) run where SDL makes one; elsewhere each prints why and runs
//! through.
//!
//! Run with no argument, the program spawns itself once per case and passes
//! only when each child ended as its case requires. Run with a case name, it
//! is that child.

const builtin = @import("builtin");
const std = @import("std");
const zplatform = @import("zplatform");

const c = zplatform.c;
const gpu = zplatform.gpu;
const checks_enabled = builtin.optimize.runtimeSafety();

const Case = struct {
    name: []const u8,
    /// Text the child's stderr must hold when it stops; null for a case
    /// that must run through.
    message: ?[]const u8,
};

const off_thread = "was used on thread";
const main_only = "allows only on the main thread was called on thread";
const uniform_too_long = "a uniform push is longer than SDL's 32768-byte uniform buffer";

const cases = [_]Case{
    .{ .name = "bind-vertex-buffers-past", .message = "bindVertexBuffers reaches past" },
    .{ .name = "bind-vertex-buffers-wrapping", .message = "bindVertexBuffers reaches past" },
    .{ .name = "bind-vertex-buffers-first-past", .message = "bindVertexBuffers reaches past" },
    .{ .name = "bind-vertex-samplers-past", .message = "bindVertexSamplers reaches past" },
    .{ .name = "bind-vertex-storage-textures-past", .message = "bindVertexStorageTextures reaches past" },
    .{ .name = "bind-vertex-storage-buffers-past", .message = "bindVertexStorageBuffers reaches past" },
    .{ .name = "bind-fragment-samplers-past", .message = "bindFragmentSamplers reaches past" },
    .{ .name = "bind-fragment-storage-textures-past", .message = "bindFragmentStorageTextures reaches past" },
    .{ .name = "bind-fragment-storage-buffers-past", .message = "bindFragmentStorageBuffers reaches past" },
    .{ .name = "bind-compute-samplers-past", .message = "bindSamplers reaches past" },
    .{ .name = "bind-compute-storage-textures-past", .message = "bindStorageTextures reaches past" },
    .{ .name = "bind-compute-storage-buffers-past", .message = "bindStorageBuffers reaches past" },
    .{ .name = "bind-at-bound", .message = null },
    .{ .name = "push-vertex-uniform-too-long", .message = uniform_too_long },
    .{ .name = "push-fragment-uniform-too-long", .message = uniform_too_long },
    .{ .name = "push-compute-uniform-too-long", .message = uniform_too_long },
    .{ .name = "push-uniform-at-bound", .message = null },
    .{ .name = "pipeline-vertex-buffers-past", .message = "more vertex buffers than SDL's 16 slots" },
    .{ .name = "pipeline-vertex-attributes-past", .message = "more vertex attributes than SDL's 16" },
    .{ .name = "pipeline-vertex-slot-past", .message = "a vertex buffer in a slot past SDL's 16" },
    .{ .name = "pipeline-vertex-list-null", .message = "counts items in a list that is null" },
    .{ .name = "pipeline-color-targets-past", .message = "more color targets than SDL's 8" },
    .{ .name = "shader-samplers-past", .message = "more samplers than SDL's 16 slots" },
    .{ .name = "shader-storage-textures-past", .message = "more storage textures than SDL's 8 slots" },
    .{ .name = "shader-storage-buffers-past", .message = "more storage buffers than SDL's 8 slots" },
    .{ .name = "shader-uniform-buffers-past", .message = "more uniform buffers than SDL's 4 slots" },
    .{ .name = "compute-uniform-buffers-past", .message = "more uniform buffers than SDL's 4 slots" },
    .{ .name = "compute-write-textures-past", .message = "more storage textures or buffers than SDL's 8 of each" },
    .{ .name = "compute-write-buffers-past", .message = "more storage textures or buffers than SDL's 8 of each" },
    .{ .name = "command-buffer-off-thread", .message = if (checks_enabled) off_thread else null },
    .{ .name = "command-buffer-on-owner", .message = null },
    .{ .name = "metal-view-off-thread", .message = if (checks_enabled) main_only else null },
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len == 2) return child(args[1]);
    if (args.len != 1) return error.Usage;
    const self = try std.process.executablePathAlloc(init.io, arena);
    for (cases) |case| {
        const run = try std.process.run(arena, init.io, .{ .argv = &.{ self, case.name } });
        const exited_cleanly = run.term == .exited and run.term.exited == 0;
        const ended = if (case.message) |message|
            !exited_cleanly and std.mem.find(u8, run.stderr, message) != null
        else
            exited_cleanly;
        if (!ended) {
            std.debug.print("{s} ({t}): the child {f}, where it had to {s}; it wrote:\n{s}\n", .{
                case.name, builtin.optimize, run.term, if (case.message != null) "stop, naming the check" else "run through", run.stderr,
            });
            return error.WrongEnd;
        }
    }
}

fn child(name: []const u8) !void {
    // SDL counts every thread as main until it knows its main thread.
    if (!c.init.SDL_Init(c.init.SDL_INIT_EVENTS)) return error.SdlFailed;
    defer c.init.SDL_Quit();
    inline for (@typeInfo(Cases).@"struct".decl_names) |decl| {
        if (std.mem.eql(u8, name, comptime caseName(decl))) return @field(Cases, decl)();
    }
    return error.UnknownCase;
}

/// The case name of the function `decl`: its words, lower case, joined by
/// hyphens (`bindVertexBuffersPast` is `bind-vertex-buffers-past`).
fn caseName(comptime decl: []const u8) []const u8 {
    comptime {
        @setEvalBranchQuota(10_000);
        var out: []const u8 = "";
        for (decl) |byte| {
            out = out ++ if (std.ascii.isUpper(byte)) &[_]u8{ '-', std.ascii.toLower(byte) } else &[_]u8{byte};
        }
        return out;
    }
}

comptime {
    // Every case has its function, and every function its case.
    @setEvalBranchQuota(100_000);
    var functions = 0;
    for (@typeInfo(Cases).@"struct".decl_names) |decl| {
        functions += 1;
        var found = false;
        for (cases) |case| found = found or std.mem.eql(u8, case.name, caseName(decl));
        if (!found) @compileError("gpu_death: no case for " ++ decl);
    }
    if (functions != cases.len) @compileError("gpu_death: a case has no function");
}

/// A pointer to stand for an SDL object the dying cases never reach SDL
/// with: the contract stops the child first.
fn fake(comptime T: type) *T {
    // safe: the invariant under test stops the child before SDL could read through it.
    return @ptrFromInt(@alignOf(usize));
}

fn fakeRenderPass() gpu.RenderPass {
    return .{ .handle = fake(c.gpu.SDL_GPURenderPass), .owner = .current() };
}

fn fakeComputePass() gpu.ComputePass {
    return .{ .handle = fake(c.gpu.SDL_GPUComputePass), .owner = .current() };
}

fn fakeCommandBuffer() gpu.CommandBuffer {
    return .fromRaw(fake(c.gpu.SDL_GPUCommandBuffer));
}

/// Creates a graphics pipeline of `input` and `targets` on no device.
fn createPipeline(input: gpu.VertexInputState, targets: gpu.GraphicsPipelineTargetInfo) !void {
    _ = try fake(gpu.Device).createGraphicsPipeline(&.{
        .vertex_shader = fake(gpu.Shader),
        .fragment_shader = fake(gpu.Shader),
        .vertex_input_state = input,
        .target_info = targets,
    });
}

/// A shader of no code that counts nothing.
fn emptyShader() gpu.ShaderCreateInfo {
    return .{ .code_size = 0, .code = null, .entrypoint = null, .format = .{ .msl = true }, .stage = .vertex };
}

/// A compute pipeline of no code that counts nothing.
fn emptyCompute() gpu.ComputePipelineCreateInfo {
    return .{ .code_size = 0, .code = null, .entrypoint = null, .format = .{ .msl = true } };
}

/// A device on the backend SDL picks, with video started; null, saying
/// why, on a host with none.
fn openDevice() !?*gpu.Device {
    // SDL's Metal backend needs a video driver that makes Metal views:
    // cocoa, as a background app, opening no window.
    const driver = if (builtin.target.os.tag == .macos) "cocoa" else "offscreen";
    if (!c.hints.SDL_SetHint(c.hints.SDL_HINT_VIDEO_DRIVER, driver)) return error.SdlFailed;
    if (!c.hints.SDL_SetHint(c.hints.SDL_HINT_MAC_BACKGROUND_APP, "1")) return error.SdlFailed;
    try zplatform.init(.{ .video = true });
    return gpu.createDevice(.{ .shader_formats = .{ .msl = true, .spirv = true, .dxil = true } }) catch {
        std.debug.print("gpu_death: no GPU device on this host ({s}); the case runs through without one\n", .{zplatform.lastError()});
        return null;
    };
}

const Cases = struct {
    pub fn bindVertexBuffersPast() void {
        const binding: gpu.BufferBinding = .{ .buffer = fake(gpu.Buffer) };
        fakeRenderPass().bindVertexBuffers(16, &.{binding});
    }

    /// SDL's own check, `first_slot + num_bindings > 16` in `Uint32`,
    /// passes this one: 0xffffffff + 2 wraps to 1.
    pub fn bindVertexBuffersWrapping() void {
        const binding: gpu.BufferBinding = .{ .buffer = fake(gpu.Buffer) };
        fakeRenderPass().bindVertexBuffers(std.math.maxInt(u32), &.{ binding, binding });
    }

    pub fn bindVertexBuffersFirstPast() void {
        fakeRenderPass().bindVertexBuffers(17, &.{});
    }

    pub fn bindVertexSamplersPast() void {
        const binding: gpu.TextureSamplerBinding = .{ .texture = fake(gpu.Texture), .sampler = fake(gpu.Sampler) };
        fakeRenderPass().bindVertexSamplers(15, &.{ binding, binding });
    }

    pub fn bindVertexStorageTexturesPast() void {
        fakeRenderPass().bindVertexStorageTextures(8, &.{fake(gpu.Texture)});
    }

    pub fn bindVertexStorageBuffersPast() void {
        fakeRenderPass().bindVertexStorageBuffers(8, &.{fake(gpu.Buffer)});
    }

    pub fn bindFragmentSamplersPast() void {
        const binding: gpu.TextureSamplerBinding = .{ .texture = fake(gpu.Texture), .sampler = fake(gpu.Sampler) };
        fakeRenderPass().bindFragmentSamplers(16, &.{binding});
    }

    pub fn bindFragmentStorageTexturesPast() void {
        fakeRenderPass().bindFragmentStorageTextures(7, &.{ fake(gpu.Texture), fake(gpu.Texture) });
    }

    pub fn bindFragmentStorageBuffersPast() void {
        fakeRenderPass().bindFragmentStorageBuffers(std.math.maxInt(u32), &.{fake(gpu.Buffer)});
    }

    pub fn bindComputeSamplersPast() void {
        const binding: gpu.TextureSamplerBinding = .{ .texture = fake(gpu.Texture), .sampler = fake(gpu.Sampler) };
        fakeComputePass().bindSamplers(16, &.{binding});
    }

    pub fn bindComputeStorageTexturesPast() void {
        fakeComputePass().bindStorageTextures(8, &.{fake(gpu.Texture)});
    }

    pub fn bindComputeStorageBuffersPast() void {
        fakeComputePass().bindStorageBuffers(8, &.{fake(gpu.Buffer)});
    }

    /// Every bind at the last slot of its stage, on a real render pass and
    /// compute pass.
    pub fn bindAtBound() !void {
        const device = try openDevice() orelse return;
        defer device.destroy();
        const target = try device.createTexture(&.{ .format = .r8g8b8a8_unorm, .usage = .{ .color_target = true, .sampler = true }, .width = 4, .height = 4 });
        defer device.release(target);
        const sampled = try device.createTexture(&.{ .format = .r8g8b8a8_unorm, .usage = .{ .sampler = true }, .width = 4, .height = 4 });
        defer device.release(sampled);
        const storage = try device.createTexture(&.{ .format = .r8g8b8a8_unorm, .usage = .{ .graphics_storage_read = true, .compute_storage_read = true }, .width = 4, .height = 4 });
        defer device.release(storage);
        const buffer = try device.createBuffer(&.{ .usage = .{ .vertex = true, .graphics_storage_read = true, .compute_storage_read = true }, .size = 64 });
        defer device.release(buffer);
        const sampler = try device.createSampler(&.{});
        defer device.release(sampler);
        const sampler_binding: gpu.TextureSamplerBinding = .{ .texture = sampled, .sampler = sampler };

        const commands = try device.acquireCommandBuffer();
        const pass = try commands.beginRenderPass(&.{.{ .texture = target, .load_op = .clear }}, null);
        pass.bindVertexBuffers(15, &.{.{ .buffer = buffer }});
        const all: [16]gpu.BufferBinding = @splat(.{ .buffer = buffer });
        pass.bindVertexBuffers(0, &all);
        pass.bindVertexSamplers(15, &.{sampler_binding});
        pass.bindVertexStorageTextures(7, &.{storage});
        pass.bindVertexStorageBuffers(7, &.{buffer});
        pass.bindFragmentSamplers(15, &.{sampler_binding});
        pass.bindFragmentStorageTextures(7, &.{storage});
        pass.bindFragmentStorageBuffers(7, &.{buffer});
        pass.bindVertexBuffers(16, &.{});
        pass.end();
        const compute = try commands.beginComputePass(&.{}, &.{});
        compute.bindSamplers(15, &.{sampler_binding});
        compute.bindStorageTextures(7, &.{storage});
        compute.bindStorageBuffers(7, &.{buffer});
        compute.end();
        try commands.submit();
        try device.waitForIdle();
    }

    pub fn pushVertexUniformTooLong() void {
        const bytes: [gpu.uniform_buffer_size + 1]u8 = @splat(0);
        const slice: []const u8 = &bytes;
        fakeCommandBuffer().pushVertexUniformData(0, slice);
    }

    pub fn pushFragmentUniformTooLong() void {
        const words: [gpu.uniform_buffer_size / 4 + 1]u32 = @splat(0);
        const slice: []const u32 = &words;
        fakeCommandBuffer().pushFragmentUniformData(0, slice);
    }

    pub fn pushComputeUniformTooLong() void {
        const bytes: [gpu.uniform_buffer_size + 1]u8 = @splat(0);
        const slice: []const u8 = &bytes;
        fakeCommandBuffer().pushComputeUniformData(0, slice);
    }

    /// A push of exactly 32768 bytes to each stage, as a slice and as one
    /// value, on a real command buffer.
    pub fn pushUniformAtBound() !void {
        const device = try openDevice() orelse return;
        defer device.destroy();
        const block: [gpu.uniform_buffer_size]u8 = @splat(0);
        const slice: []const u8 = &block;
        const commands = try device.acquireCommandBuffer();
        commands.pushVertexUniformData(0, slice);
        commands.pushFragmentUniformData(0, &block);
        commands.pushComputeUniformData(0, slice);
        try commands.submit();
        try device.waitForIdle();
    }

    pub fn pipelineVertexBuffersPast() !void {
        const buffers: [17]gpu.VertexBufferDescription = @splat(.{ .slot = 0, .pitch = 4 });
        try createPipeline(.{ .vertex_buffer_descriptions = &buffers, .num_vertex_buffers = buffers.len }, .{});
    }

    pub fn pipelineVertexAttributesPast() !void {
        const attributes: [17]gpu.VertexAttribute = @splat(.{ .location = 0, .buffer_slot = 0, .format = .float, .offset = 0 });
        try createPipeline(.{ .vertex_attributes = &attributes, .num_vertex_attributes = attributes.len }, .{});
    }

    pub fn pipelineVertexSlotPast() !void {
        try createPipeline(try .init(&.{ .{ .slot = 15, .pitch = 4 }, .{ .slot = 16, .pitch = 4 } }, &.{}), .{});
    }

    pub fn pipelineVertexListNull() !void {
        try createPipeline(.{ .num_vertex_buffers = 1 }, .{});
    }

    pub fn pipelineColorTargetsPast() !void {
        const colors: [9]gpu.ColorTargetDescription = @splat(.{ .format = .r8g8b8a8_unorm });
        try createPipeline(.{}, .{ .color_target_descriptions = &colors, .num_color_targets = colors.len });
    }

    pub fn shaderSamplersPast() !void {
        var info = emptyShader();
        info.num_samplers = 17;
        _ = try fake(gpu.Device).createShader(&info);
    }

    pub fn shaderStorageTexturesPast() !void {
        var info = emptyShader();
        info.num_storage_textures = 9;
        _ = try fake(gpu.Device).createShader(&info);
    }

    pub fn shaderStorageBuffersPast() !void {
        var info = emptyShader();
        info.num_storage_buffers = 9;
        _ = try fake(gpu.Device).createShader(&info);
    }

    pub fn shaderUniformBuffersPast() !void {
        var info = emptyShader();
        info.num_uniform_buffers = 5;
        _ = try fake(gpu.Device).createShader(&info);
    }

    pub fn computeUniformBuffersPast() !void {
        var info = emptyCompute();
        info.num_uniform_buffers = 5;
        _ = try fake(gpu.Device).createComputePipeline(&info);
    }

    pub fn computeWriteTexturesPast() !void {
        var info = emptyCompute();
        info.num_readwrite_storage_textures = 9;
        _ = try fake(gpu.Device).createComputePipeline(&info);
    }

    pub fn computeWriteBuffersPast() !void {
        var info = emptyCompute();
        info.num_readwrite_storage_buffers = 9;
        _ = try fake(gpu.Device).createComputePipeline(&info);
    }

    /// A command buffer acquired on this thread, labelled on another.
    pub fn commandBufferOffThread() !void {
        const device = try openDevice() orelse return offThreadWithoutDevice();
        defer device.destroy();
        const commands = try device.acquireCommandBuffer();
        const thread = try std.Thread.spawn(.{}, label, .{commands});
        thread.join();
        try commands.cancel();
    }

    pub fn commandBufferOnOwner() !void {
        const device = try openDevice() orelse return;
        defer device.destroy();
        const commands = try device.acquireCommandBuffer();
        label(commands);
        try commands.cancel();
    }

    /// `metal.createView`, a main-thread call, on another thread, with a
    /// window SDL refuses once the check lets the call through.
    pub fn metalViewOffThread() !void {
        const thread = try std.Thread.spawn(.{}, createView, .{});
        thread.join();
    }
};

fn label(commands: gpu.CommandBuffer) void {
    commands.insertDebugLabel("gpu_death");
}

/// With no device, the owner check alone, on a command buffer no SDL call
/// made: it stops the child where the check is compiled in. Where it is
/// not, the label would reach SDL with a pointer it never made, so the case
/// runs through without calling it.
fn offThreadWithoutDevice() !void {
    if (!checks_enabled) return;
    const thread = try std.Thread.spawn(.{}, label, .{fakeCommandBuffer()});
    thread.join();
}

fn createView() void {
    // safe: a pointer SDL looks up in its table of live windows and never reads through; no window lives there.
    const window: *zplatform.video.Window = .fromRaw(@ptrFromInt(@alignOf(usize)));
    _ = zplatform.metal.createView(window) catch {};
}
