//! Command buffers and the passes recorded into them.
//!
//! A `CommandBuffer` is SDL's `SDL_GPUCommandBuffer *` and, in safe builds,
//! the thread that acquired it: SDL binds a command buffer to its acquiring
//! thread (`SDL_gpu.h:538-539`; Vulkan records into a command pool of that
//! thread's own, `SDL_gpu_vulkan.c:9549-9608`), so every method checks the
//! thread first and stops the program, naming both threads, when it is
//! another. In ReleaseFast and ReleaseSmall the thread is not kept and the
//! struct is the pointer alone. A pass (`RenderPass`, `ComputePass`,
//! `CopyPass`) is SDL's pass pointer and the same owner.
//!
//! Each method is SDL's one call. Struct arguments are SDL's own structs
//! (`pass.zig`), passed by pointer as the caller made them; a slice goes to
//! SDL as its pointer and its length. The checks the wrapper adds are the
//! contracts that keep SDL inside its own arrays (`bind*`, the uniform
//! pushes), which hold in every build and cost a compare when the slot or
//! the length is known only at run time, nothing when both are known at
//! compile time.
//!
//! A command buffer ends in `submit`, `submitAndAcquireFence` or `cancel`;
//! SDL keeps it until then. A pass ends in its `end`, before the next pass
//! begins and before the buffer is submitted. The wrapper tracks none of
//! this. A device created with debug mode on checks pass order, bindings and
//! pipeline limits; it reports neither a buffer that is never submitted or
//! cancelled, nor one used after that once SDL has handed it out again.

const aegis = @import("aegis");
const std = @import("std");
const builtin = @import("builtin");
const c = @import("../c.zig");
const err = @import("../error.zig");
const mirror = @import("../mirror.zig");
const ownership = @import("../ownership.zig");
const pixels = @import("../pixels.zig");
const rect = @import("../rect.zig");
const thread_class = @import("../thread/class.zig");
const window_zig = @import("../video/window.zig");
const pass = @import("pass.zig");
const resource = @import("resource.zig");

const Error = err.Error;
const FColor = pixels.FColor;
const Owner = thread_class.Owner;
const Rect = rect.Rect;
const Window = window_zig.Window;
const Buffer = resource.Buffer;
const ComputePipeline = resource.ComputePipeline;
const Fence = resource.Fence;
const GraphicsPipeline = resource.GraphicsPipeline;
const Texture = resource.Texture;

/// The most bytes one uniform push takes: SDL's `UNIFORM_BUFFER_SIZE`
/// (`src/gpu/SDL_sysgpu.h:35`). SDL copies a push into a uniform buffer of
/// this size without checking the length, so a longer push would write past
/// it; the push methods refuse one. Vulkan shows the shader 4096 bytes of
/// it per draw (`MAX_UBO_SECTION_SIZE`, `SDL_gpu_vulkan.c:71`).
pub const uniform_buffer_size = 32768;
/// The uniform slots per stage: SDL's `MAX_UNIFORM_BUFFERS_PER_STAGE`.
/// SDL refuses a push to a slot past it.
pub const uniform_buffers_per_stage = 4;
/// The texture-sampler slots per stage: SDL's
/// `MAX_TEXTURE_SAMPLERS_PER_STAGE`.
pub const texture_samplers_per_stage = 16;
/// The storage texture slots per stage: SDL's
/// `MAX_STORAGE_TEXTURES_PER_STAGE`.
pub const storage_textures_per_stage = 8;
/// The storage buffer slots per stage: SDL's
/// `MAX_STORAGE_BUFFERS_PER_STAGE`.
pub const storage_buffers_per_stage = 8;
/// The vertex buffer slots: SDL's `MAX_VERTEX_BUFFERS`.
pub const vertex_buffer_slots = 16;
/// The vertex attributes of a graphics pipeline: SDL's
/// `MAX_VERTEX_ATTRIBUTES`.
pub const vertex_attribute_slots = 16;
/// The color targets of a render pass: SDL's `MAX_COLOR_TARGET_BINDINGS`.
pub const color_target_slots = 8;
/// The storage textures a compute pass writes: SDL's
/// `MAX_COMPUTE_WRITE_TEXTURES`.
pub const compute_write_textures = 8;
/// The storage buffers a compute pass writes: SDL's
/// `MAX_COMPUTE_WRITE_BUFFERS`.
pub const compute_write_buffers = 8;

/// A swapchain texture `acquireSwapchainTexture` acquired, with its size.
/// SDL presents it when the command buffer is submitted; it is not
/// released.
pub const SwapchainTexture = struct {
    /// The texture, to draw to as a color target.
    texture: *Texture,
    /// Its width in pixels.
    width: u32,
    /// Its height in pixels.
    height: u32,
};

/// A command buffer, as SDL's `SDL_GPUCommandBuffer *`, bound to the
/// thread that acquired it (`Device.acquireCommandBuffer`). See the file's
/// comment.
pub const CommandBuffer = struct {
    handle: *c.gpu.SDL_GPUCommandBuffer,
    owner: Owner,

    /// SDL's pointer.
    pub inline fn toRaw(self: CommandBuffer) *c.gpu.SDL_GPUCommandBuffer {
        return self.handle;
    }

    /// The command buffer `raw` is, owned by the calling thread, which
    /// must be the thread that acquired it.
    pub inline fn fromRaw(raw: *c.gpu.SDL_GPUCommandBuffer) CommandBuffer {
        return .{ .handle = raw, .owner = .current() };
    }

    /// Pushes `data` to uniform slot `slot` of the vertex stage, for the
    /// draws that follow in this command buffer: a pointer to one value
    /// (`&transform`) or a slice. SDL copies it now. SDL refuses a slot past
    /// `uniform_buffers_per_stage` with an error it only records; a pointer
    /// to a type larger than `uniform_buffer_size` does not compile, and a
    /// longer slice stops the program in every build.
    pub inline fn pushVertexUniformData(self: CommandBuffer, slot: u32, data: anytype) void {
        self.owner.check();
        const bytes = uniformBytes(data);
        c.gpu.SDL_PushGPUVertexUniformData(self.handle, slot, bytes.ptr, uniformLen(bytes));
    }

    /// `pushVertexUniformData`, for the fragment stage.
    pub inline fn pushFragmentUniformData(self: CommandBuffer, slot: u32, data: anytype) void {
        self.owner.check();
        const bytes = uniformBytes(data);
        c.gpu.SDL_PushGPUFragmentUniformData(self.handle, slot, bytes.ptr, uniformLen(bytes));
    }

    /// `pushVertexUniformData`, for compute dispatches.
    pub inline fn pushComputeUniformData(self: CommandBuffer, slot: u32, data: anytype) void {
        self.owner.check();
        const bytes = uniformBytes(data);
        c.gpu.SDL_PushGPUComputeUniformData(self.handle, slot, bytes.ptr, uniformLen(bytes));
    }

    /// Marks this point of the command buffer with `text`, for GPU
    /// debugging tools. On macOS a text that is not UTF-8 is shown as "not
    /// UTF-8".
    pub inline fn insertDebugLabel(self: CommandBuffer, text: [:0]const u8) void {
        self.owner.check();
        c.gpu.SDL_InsertGPUDebugLabel(self.handle, label(text).ptr);
    }

    /// Opens a group named `name` for GPU debugging tools, until the
    /// matching `popDebugGroup`. A group opened in a pass is closed in it.
    /// `name` is shown as `insertDebugLabel`'s text is.
    pub inline fn pushDebugGroup(self: CommandBuffer, name: [:0]const u8) void {
        self.owner.check();
        c.gpu.SDL_PushGPUDebugGroup(self.handle, label(name).ptr);
    }

    /// Closes the group the last `pushDebugGroup` opened.
    pub inline fn popDebugGroup(self: CommandBuffer) void {
        self.owner.check();
        c.gpu.SDL_PopGPUDebugGroup(self.handle);
    }

    /// Begins a render pass drawing to `color_target_infos` and, unless
    /// null, the depth-stencil target. SDL reads both now. End it with
    /// `RenderPass.end` before anything else is recorded here. Fails for
    /// more than `color_target_slots` targets (`error.SdlFailed`), and past
    /// SDL's `Uint32` count (`error.TooLong`). When Vulkan cannot make its
    /// render pass or framebuffer, SDL returns the pass all the same, with
    /// only `lastError` set.
    pub inline fn beginRenderPass(
        self: CommandBuffer,
        color_target_infos: []const pass.ColorTargetInfo,
        depth_stencil_target_info: ?*const pass.DepthStencilTargetInfo,
    ) (Error || err.TooLong)!RenderPass {
        self.owner.check();
        const count = aegis.int.cast(u32, color_target_infos.len) catch return error.TooLong;
        const raw = c.gpu.SDL_BeginGPURenderPass(
            self.handle,
            mirror.cast([*]const c.gpu.SDL_GPUColorTargetInfo, color_target_infos.ptr),
            count,
            mirror.cast(?*const c.gpu.SDL_GPUDepthStencilTargetInfo, depth_stencil_target_info),
        );
        return .{ .handle = try err.nonNull(raw), .owner = self.owner };
    }

    /// Begins a compute pass writing the storage textures and buffers
    /// given; SDL reads both lists now. What the pass only reads is bound
    /// later, on the pass. End it with `ComputePass.end` before anything
    /// else is recorded here. Fails for more than
    /// `compute_write_textures` or `compute_write_buffers` bindings
    /// (`error.SdlFailed`), and past SDL's `Uint32` counts
    /// (`error.TooLong`).
    pub inline fn beginComputePass(
        self: CommandBuffer,
        storage_texture_bindings: []const pass.StorageTextureReadWriteBinding,
        storage_buffer_bindings: []const pass.StorageBufferReadWriteBinding,
    ) (Error || err.TooLong)!ComputePass {
        self.owner.check();
        const textures = aegis.int.cast(u32, storage_texture_bindings.len) catch return error.TooLong;
        const buffers = aegis.int.cast(u32, storage_buffer_bindings.len) catch return error.TooLong;
        const raw = c.gpu.SDL_BeginGPUComputePass(
            self.handle,
            mirror.cast([*]const c.gpu.SDL_GPUStorageTextureReadWriteBinding, storage_texture_bindings.ptr),
            textures,
            mirror.cast([*]const c.gpu.SDL_GPUStorageBufferReadWriteBinding, storage_buffer_bindings.ptr),
            buffers,
        );
        return .{ .handle = try err.nonNull(raw), .owner = self.owner };
    }

    /// Begins a copy pass, for uploads, downloads and copies. End it with
    /// `CopyPass.end` before anything else is recorded here.
    pub inline fn beginCopyPass(self: CommandBuffer) Error!CopyPass {
        self.owner.check();
        const raw = c.gpu.SDL_BeginGPUCopyPass(self.handle);
        return .{ .handle = try err.nonNull(raw), .owner = self.owner };
    }

    /// Fills every mip level of `texture` but the first from the first.
    /// The texture needs more than one level, and the sampler and color
    /// target usages; not inside a pass. On Vulkan a texture that is not
    /// square gets nothing in the levels below the one whose shorter side is
    /// 1: fill those with `blitTexture`. One thread at a time per device, as
    /// `blitTexture`.
    pub inline fn generateMipmaps(self: CommandBuffer, texture: *Texture) void {
        self.owner.check();
        c.gpu.SDL_GenerateMipmapsForGPUTexture(self.handle, texture.toRaw());
    }

    /// Blits `info.source` into `info.destination`, scaled, flipped and
    /// filtered as `info` says; not inside a pass. On Metal and Direct3D 12
    /// it uses the device's blit pipeline cache, which SDL grows without a
    /// lock, as Direct3D 12 does for `generateMipmaps`: record either on one
    /// thread at a time per device, and never during `Device.claimWindow`
    /// or `Device.setSwapchainParameters`.
    pub inline fn blitTexture(self: CommandBuffer, info: *const pass.BlitInfo) void {
        self.owner.check();
        c.gpu.SDL_BlitGPUTexture(self.handle, mirror.cast(*const c.gpu.SDL_GPUBlitInfo, info));
    }

    /// The swapchain texture of `window`, which the device has claimed, to
    /// draw this frame to; SDL presents it when this command buffer is
    /// submitted. Once this returns a texture, submit the buffer even when
    /// recording fails, and never cancel it (`cancel` shows how). Acquire a
    /// window once per command buffer, and submit before acquiring it again.
    ///
    /// Null is not an error: too many frames are in flight, or, on Vulkan,
    /// the window is hidden, or minimized with some drivers. Submit the
    /// buffer as usual. Metal and Direct3D 12 give a minimized window a
    /// texture, so to stop drawing then, ask `Window.getFlags`.
    ///
    /// It can block: on Vulkan for a free image, and on Vulkan and Direct3D
    /// 12 for the GPU after the window is resized. Call it on the thread
    /// that created the window, the main thread.
    pub inline fn acquireSwapchainTexture(self: CommandBuffer, window: *Window) Error!?SwapchainTexture {
        thread_class.main();
        self.owner.check();
        var texture: ?*c.gpu.SDL_GPUTexture = null;
        var width: u32 = 0;
        var height: u32 = 0;
        try err.ok(c.gpu.SDL_AcquireGPUSwapchainTexture(self.handle, window.toRaw(), &texture, &width, &height));
        const raw = texture orelse return null;
        return .{ .texture = .fromRaw(raw), .width = width, .height = height };
    }

    /// `acquireSwapchainTexture`, first blocking until a swapchain texture
    /// is free (`Device.waitForSwapchain`). It can still be null, on
    /// Vulkan. Call it on the main thread.
    pub inline fn waitAndAcquireSwapchainTexture(self: CommandBuffer, window: *Window) Error!?SwapchainTexture {
        thread_class.main();
        self.owner.check();
        var texture: ?*c.gpu.SDL_GPUTexture = null;
        var width: u32 = 0;
        var height: u32 = 0;
        try err.ok(c.gpu.SDL_WaitAndAcquireGPUSwapchainTexture(self.handle, window.toRaw(), &texture, &width, &height));
        const raw = texture orelse return null;
        return .{ .texture = .fromRaw(raw), .width = width, .height = height };
    }

    /// Submits the command buffer to the GPU, presenting the swapchain
    /// textures it acquired, and gives it back to SDL: it is not used
    /// again, whether this succeeds or fails.
    ///
    /// After a failure, destroy the device, on this thread: Direct3D 12 can
    /// fail with SDL's submit lock still held, and every other thread's
    /// submit then blocks for ever. A lost Vulkan or Direct3D 12 device
    /// fails here, a lost Metal one does not (see `Device`). When it is the
    /// present that fails on Direct3D 12, `lastError` is not about it.
    pub inline fn submit(self: CommandBuffer) Error!void {
        self.owner.check();
        return err.ok(c.gpu.SDL_SubmitGPUCommandBuffer(self.handle));
    }

    /// `submit`, with a fence that is signalled when the GPU has finished
    /// the buffer: query or wait on it with the device, and release it
    /// with `Device.release` once it is signalled, never before.
    pub inline fn submitAndAcquireFence(self: CommandBuffer) Error!*Fence {
        self.owner.check();
        return .fromRaw(try err.nonNull(c.gpu.SDL_SubmitGPUCommandBufferAndAcquireFence(self.handle)));
    }

    /// Gives the command buffer back to SDL with nothing it recorded run.
    /// It is not used again.
    ///
    /// Never after this buffer acquired a swapchain texture: submit it
    /// instead. SDL refuses only in debug mode; otherwise the image is lost,
    /// and on Vulkan a later acquire hangs. So a frame has no
    /// `errdefer commands.cancel()`. It submits, then reports what failed:
    ///
    /// ```zig
    /// const commands = try device.acquireCommandBuffer();
    /// const swapchain = commands.waitAndAcquireSwapchainTexture(window) catch |e| {
    ///     commands.cancel() catch {};
    ///     return e;
    /// };
    /// const recorded = record(commands, swapchain); // ends its passes, with defer
    /// try commands.submit();
    /// try recorded;
    /// ```
    pub inline fn cancel(self: CommandBuffer) Error!void {
        self.owner.check();
        return err.ok(c.gpu.SDL_CancelGPUCommandBuffer(self.handle));
    }
};

/// A render pass, as SDL's `SDL_GPURenderPass *`, on the thread of the
/// command buffer it began in.
pub const RenderPass = struct {
    handle: *c.gpu.SDL_GPURenderPass,
    owner: Owner,

    /// SDL's pointer.
    pub inline fn toRaw(self: RenderPass) *c.gpu.SDL_GPURenderPass {
        return self.handle;
    }

    /// Binds `pipeline` for the draws that follow.
    pub inline fn bindGraphicsPipeline(self: RenderPass, pipeline: *GraphicsPipeline) void {
        self.owner.check();
        c.gpu.SDL_BindGPUGraphicsPipeline(self.handle, pipeline.toRaw());
    }

    /// Sets the viewport for the draws that follow; it starts as the whole
    /// target.
    pub inline fn setViewport(self: RenderPass, viewport: *const pass.Viewport) void {
        self.owner.check();
        c.gpu.SDL_SetGPUViewport(self.handle, mirror.cast(*const c.gpu.SDL_GPUViewport, viewport));
    }

    /// Sets the scissor rectangle, in pixels, for the draws that follow.
    pub inline fn setScissor(self: RenderPass, scissor: *const Rect) void {
        self.owner.check();
        c.gpu.SDL_SetGPUScissor(self.handle, scissor);
    }

    /// Sets the color that `BlendFactor.constant_color` blends with.
    pub inline fn setBlendConstants(self: RenderPass, blend_constants: FColor) void {
        self.owner.check();
        c.gpu.SDL_SetGPUBlendConstants(self.handle, blend_constants);
    }

    /// Sets the value the stencil test compares against.
    pub inline fn setStencilReference(self: RenderPass, reference: u8) void {
        self.owner.check();
        c.gpu.SDL_SetGPUStencilReference(self.handle, reference);
    }

    /// Binds `bindings` to the vertex buffer slots from `first_slot` on.
    /// SDL reads the list now. The slots must lie within
    /// `vertex_buffer_slots`, or the program stops in every build: SDL's
    /// own check wraps in `Uint32`, and its backends then write past their
    /// arrays.
    pub inline fn bindVertexBuffers(self: RenderPass, first_slot: u32, bindings: []const pass.BufferBinding) void {
        self.owner.check();
        const count = slotRange(first_slot, bindings.len, vertex_buffer_slots, "zplatform.gpu: bindVertexBuffers reaches past SDL's 16 vertex buffer slots");
        c.gpu.SDL_BindGPUVertexBuffers(self.handle, first_slot, mirror.cast([*]const c.gpu.SDL_GPUBufferBinding, bindings.ptr), count);
    }

    /// Binds `binding` as the index buffer, of indices of `index_element_size`.
    pub inline fn bindIndexBuffer(self: RenderPass, binding: *const pass.BufferBinding, index_element_size: pass.IndexElementSize) void {
        self.owner.check();
        c.gpu.SDL_BindGPUIndexBuffer(self.handle, mirror.cast(*const c.gpu.SDL_GPUBufferBinding, binding), @backingInt(index_element_size));
    }

    /// Binds texture-sampler pairs to the vertex shader's sampler slots
    /// from `first_slot` on, within `texture_samplers_per_stage` (a
    /// contract in every build, as `bindVertexBuffers`).
    pub inline fn bindVertexSamplers(self: RenderPass, first_slot: u32, bindings: []const pass.TextureSamplerBinding) void {
        self.owner.check();
        const count = slotRange(first_slot, bindings.len, texture_samplers_per_stage, "zplatform.gpu: bindVertexSamplers reaches past SDL's 16 sampler slots");
        c.gpu.SDL_BindGPUVertexSamplers(self.handle, first_slot, mirror.cast([*]const c.gpu.SDL_GPUTextureSamplerBinding, bindings.ptr), count);
    }

    /// Binds storage textures to the vertex shader's slots from
    /// `first_slot` on, within `storage_textures_per_stage`.
    pub inline fn bindVertexStorageTextures(self: RenderPass, first_slot: u32, textures: []const *Texture) void {
        self.owner.check();
        const count = slotRange(first_slot, textures.len, storage_textures_per_stage, "zplatform.gpu: bindVertexStorageTextures reaches past SDL's 8 storage texture slots");
        c.gpu.SDL_BindGPUVertexStorageTextures(self.handle, first_slot, textureList(textures), count);
    }

    /// Binds storage buffers to the vertex shader's slots from
    /// `first_slot` on, within `storage_buffers_per_stage`.
    pub inline fn bindVertexStorageBuffers(self: RenderPass, first_slot: u32, buffers: []const *Buffer) void {
        self.owner.check();
        const count = slotRange(first_slot, buffers.len, storage_buffers_per_stage, "zplatform.gpu: bindVertexStorageBuffers reaches past SDL's 8 storage buffer slots");
        c.gpu.SDL_BindGPUVertexStorageBuffers(self.handle, first_slot, bufferList(buffers), count);
    }

    /// `bindVertexSamplers`, for the fragment shader.
    pub inline fn bindFragmentSamplers(self: RenderPass, first_slot: u32, bindings: []const pass.TextureSamplerBinding) void {
        self.owner.check();
        const count = slotRange(first_slot, bindings.len, texture_samplers_per_stage, "zplatform.gpu: bindFragmentSamplers reaches past SDL's 16 sampler slots");
        c.gpu.SDL_BindGPUFragmentSamplers(self.handle, first_slot, mirror.cast([*]const c.gpu.SDL_GPUTextureSamplerBinding, bindings.ptr), count);
    }

    /// `bindVertexStorageTextures`, for the fragment shader.
    pub inline fn bindFragmentStorageTextures(self: RenderPass, first_slot: u32, textures: []const *Texture) void {
        self.owner.check();
        const count = slotRange(first_slot, textures.len, storage_textures_per_stage, "zplatform.gpu: bindFragmentStorageTextures reaches past SDL's 8 storage texture slots");
        c.gpu.SDL_BindGPUFragmentStorageTextures(self.handle, first_slot, textureList(textures), count);
    }

    /// `bindVertexStorageBuffers`, for the fragment shader.
    pub inline fn bindFragmentStorageBuffers(self: RenderPass, first_slot: u32, buffers: []const *Buffer) void {
        self.owner.check();
        const count = slotRange(first_slot, buffers.len, storage_buffers_per_stage, "zplatform.gpu: bindFragmentStorageBuffers reaches past SDL's 8 storage buffer slots");
        c.gpu.SDL_BindGPUFragmentStorageBuffers(self.handle, first_slot, bufferList(buffers), count);
    }

    /// Draws `num_instances` instances of `num_indices` indices from the
    /// bound index buffer, from `first_index` on, each index plus
    /// `vertex_offset` naming a vertex.
    pub inline fn drawIndexedPrimitives(self: RenderPass, num_indices: u32, num_instances: u32, first_index: u32, vertex_offset: i32, first_instance: u32) void {
        self.owner.check();
        c.gpu.SDL_DrawGPUIndexedPrimitives(self.handle, num_indices, num_instances, first_index, vertex_offset, first_instance);
    }

    /// Draws `num_instances` instances of `num_vertices` vertices from
    /// `first_vertex` on.
    pub inline fn drawPrimitives(self: RenderPass, num_vertices: u32, num_instances: u32, first_vertex: u32, first_instance: u32) void {
        self.owner.check();
        c.gpu.SDL_DrawGPUPrimitives(self.handle, num_vertices, num_instances, first_vertex, first_instance);
    }

    /// Draws `draw_count` draws whose arguments are `IndirectDrawCommand`s
    /// in `buffer` from byte `offset` on.
    pub inline fn drawPrimitivesIndirect(self: RenderPass, buffer: *Buffer, offset: u32, draw_count: u32) void {
        self.owner.check();
        c.gpu.SDL_DrawGPUPrimitivesIndirect(self.handle, buffer.toRaw(), offset, draw_count);
    }

    /// Draws `draw_count` indexed draws whose arguments are
    /// `IndexedIndirectDrawCommand`s in `buffer` from byte `offset` on.
    pub inline fn drawIndexedPrimitivesIndirect(self: RenderPass, buffer: *Buffer, offset: u32, draw_count: u32) void {
        self.owner.check();
        c.gpu.SDL_DrawGPUIndexedPrimitivesIndirect(self.handle, buffer.toRaw(), offset, draw_count);
    }

    /// Ends the pass. It is not used again.
    pub inline fn end(self: RenderPass) void {
        self.owner.check();
        c.gpu.SDL_EndGPURenderPass(self.handle);
    }
};

/// A compute pass, as SDL's `SDL_GPUComputePass *`, on the thread of the
/// command buffer it began in.
pub const ComputePass = struct {
    handle: *c.gpu.SDL_GPUComputePass,
    owner: Owner,

    /// SDL's pointer.
    pub inline fn toRaw(self: ComputePass) *c.gpu.SDL_GPUComputePass {
        return self.handle;
    }

    /// Binds `pipeline` for the dispatches that follow.
    pub inline fn bindPipeline(self: ComputePass, pipeline: *ComputePipeline) void {
        self.owner.check();
        c.gpu.SDL_BindGPUComputePipeline(self.handle, pipeline.toRaw());
    }

    /// Binds texture-sampler pairs to the shader's sampler slots from
    /// `first_slot` on, within `texture_samplers_per_stage` (a contract in
    /// every build, as `RenderPass.bindVertexBuffers`).
    pub inline fn bindSamplers(self: ComputePass, first_slot: u32, bindings: []const pass.TextureSamplerBinding) void {
        self.owner.check();
        const count = slotRange(first_slot, bindings.len, texture_samplers_per_stage, "zplatform.gpu: bindSamplers reaches past SDL's 16 sampler slots");
        c.gpu.SDL_BindGPUComputeSamplers(self.handle, first_slot, mirror.cast([*]const c.gpu.SDL_GPUTextureSamplerBinding, bindings.ptr), count);
    }

    /// Binds storage textures the shader only reads to its slots from
    /// `first_slot` on, within `storage_textures_per_stage`.
    pub inline fn bindStorageTextures(self: ComputePass, first_slot: u32, textures: []const *Texture) void {
        self.owner.check();
        const count = slotRange(first_slot, textures.len, storage_textures_per_stage, "zplatform.gpu: bindStorageTextures reaches past SDL's 8 storage texture slots");
        c.gpu.SDL_BindGPUComputeStorageTextures(self.handle, first_slot, textureList(textures), count);
    }

    /// Binds storage buffers the shader only reads to its slots from
    /// `first_slot` on, within `storage_buffers_per_stage`.
    pub inline fn bindStorageBuffers(self: ComputePass, first_slot: u32, buffers: []const *Buffer) void {
        self.owner.check();
        const count = slotRange(first_slot, buffers.len, storage_buffers_per_stage, "zplatform.gpu: bindStorageBuffers reaches past SDL's 8 storage buffer slots");
        c.gpu.SDL_BindGPUComputeStorageBuffers(self.handle, first_slot, bufferList(buffers), count);
    }

    /// Runs the bound pipeline over a grid of workgroups.
    pub inline fn dispatch(self: ComputePass, groupcount_x: u32, groupcount_y: u32, groupcount_z: u32) void {
        self.owner.check();
        c.gpu.SDL_DispatchGPUCompute(self.handle, groupcount_x, groupcount_y, groupcount_z);
    }

    /// Runs the bound pipeline over the grid an `IndirectDispatchCommand`
    /// in `buffer` at byte `offset` gives.
    pub inline fn dispatchIndirect(self: ComputePass, buffer: *Buffer, offset: u32) void {
        self.owner.check();
        c.gpu.SDL_DispatchGPUComputeIndirect(self.handle, buffer.toRaw(), offset);
    }

    /// Ends the pass. It is not used again.
    pub inline fn end(self: ComputePass) void {
        self.owner.check();
        c.gpu.SDL_EndGPUComputePass(self.handle);
    }
};

/// A copy pass, as SDL's `SDL_GPUCopyPass *`, on the thread of the command
/// buffer it began in. Each copy runs on the GPU when the buffer does;
/// SDL reads the argument structs now. Write an upload's data, and unmap it,
/// before recording the upload: Direct3D 12 may read it then.
pub const CopyPass = struct {
    handle: *c.gpu.SDL_GPUCopyPass,
    owner: Owner,

    /// SDL's pointer.
    pub inline fn toRaw(self: CopyPass) *c.gpu.SDL_GPUCopyPass {
        return self.handle;
    }

    /// Uploads image data from a transfer buffer into a texture region.
    /// Pack its rows tightly (`TextureTransferInfo`): padded rows can make
    /// SDL write past a buffer of its own. `cycle` writes a fresh copy of
    /// the texture if it is in use.
    pub inline fn uploadToTexture(self: CopyPass, source: *const pass.TextureTransferInfo, destination: *const pass.TextureRegion, cycle: bool) void {
        self.owner.check();
        c.gpu.SDL_UploadToGPUTexture(
            self.handle,
            mirror.cast(*const c.gpu.SDL_GPUTextureTransferInfo, source),
            mirror.cast(*const c.gpu.SDL_GPUTextureRegion, destination),
            cycle,
        );
    }

    /// Uploads bytes from a transfer buffer into a buffer region.
    pub inline fn uploadToBuffer(self: CopyPass, source: *const pass.TransferBufferLocation, destination: *const pass.BufferRegion, cycle: bool) void {
        self.owner.check();
        c.gpu.SDL_UploadToGPUBuffer(
            self.handle,
            mirror.cast(*const c.gpu.SDL_GPUTransferBufferLocation, source),
            mirror.cast(*const c.gpu.SDL_GPUBufferRegion, destination),
            cycle,
        );
    }

    /// Copies a `w` by `h` by `d` box from one texture to another.
    pub inline fn copyTextureToTexture(self: CopyPass, source: *const pass.TextureLocation, destination: *const pass.TextureLocation, w: u32, h: u32, d: u32, cycle: bool) void {
        self.owner.check();
        c.gpu.SDL_CopyGPUTextureToTexture(
            self.handle,
            mirror.cast(*const c.gpu.SDL_GPUTextureLocation, source),
            mirror.cast(*const c.gpu.SDL_GPUTextureLocation, destination),
            w,
            h,
            d,
            cycle,
        );
    }

    /// Copies `size` bytes from one buffer to another.
    pub inline fn copyBufferToBuffer(self: CopyPass, source: *const pass.BufferLocation, destination: *const pass.BufferLocation, size: u32, cycle: bool) void {
        self.owner.check();
        c.gpu.SDL_CopyGPUBufferToBuffer(
            self.handle,
            mirror.cast(*const c.gpu.SDL_GPUBufferLocation, source),
            mirror.cast(*const c.gpu.SDL_GPUBufferLocation, destination),
            size,
            cycle,
        );
    }

    /// Downloads a texture region into a transfer buffer, readable once
    /// `Device.waitForFences` on the buffer's fence, or `Device.waitForIdle`,
    /// has returned. `Device.queryFence` is not enough: on Direct3D 12 the
    /// wait itself may do the last copy. On a signalled fence it returns at
    /// once. Take a 3D texture one depth slice at a time: Direct3D 12 can
    /// misread several.
    pub inline fn downloadFromTexture(self: CopyPass, source: *const pass.TextureRegion, destination: *const pass.TextureTransferInfo) void {
        self.owner.check();
        c.gpu.SDL_DownloadFromGPUTexture(
            self.handle,
            mirror.cast(*const c.gpu.SDL_GPUTextureRegion, source),
            mirror.cast(*const c.gpu.SDL_GPUTextureTransferInfo, destination),
        );
    }

    /// Downloads a buffer region into a transfer buffer, readable once the
    /// command buffer has finished.
    pub inline fn downloadFromBuffer(self: CopyPass, source: *const pass.BufferRegion, destination: *const pass.TransferBufferLocation) void {
        self.owner.check();
        c.gpu.SDL_DownloadFromGPUBuffer(
            self.handle,
            mirror.cast(*const c.gpu.SDL_GPUBufferRegion, source),
            mirror.cast(*const c.gpu.SDL_GPUTransferBufferLocation, destination),
        );
    }

    /// Ends the pass. It is not used again.
    pub inline fn end(self: CopyPass) void {
        self.owner.check();
        c.gpu.SDL_EndGPUCopyPass(self.handle);
    }
};

/// `text` as SDL is given it for a debugging tool. On macOS SDL makes a string
/// of it, which Metal does not take when it is missing, as it is for a text
/// that is not UTF-8 (UPSTREAM.md). A label is no reason to end a program.
inline fn label(text: [:0]const u8) [:0]const u8 {
    if (builtin.target.os.tag != .macos or std.unicode.utf8ValidateSlice(text)) return text;
    return "not UTF-8";
}

/// The bytes of `data`, a pointer to one value or a slice, as a uniform
/// push takes them. A value larger than a uniform buffer is refused at
/// compile time.
inline fn uniformBytes(data: anytype) []const u8 {
    const info = @typeInfo(@TypeOf(data)).pointer;
    switch (info.size) {
        .one => {
            if (@sizeOf(info.child) > uniform_buffer_size) @compileError("zplatform.gpu: a uniform push takes at most 32768 bytes, and " ++ @typeName(info.child) ++ " is larger");
            return std.mem.asBytes(data);
        },
        .slice => return std.mem.sliceAsBytes(data),
        else => @compileError("zplatform.gpu: a uniform push takes a pointer to one value or a slice, not " ++ @typeName(@TypeOf(data))),
    }
}

/// `bytes.len` as SDL's `Uint32`, stopping the program in every build past
/// `uniform_buffer_size`, which SDL would copy past its uniform buffer's
/// end (`src/gpu/metal/SDL_gpu_metal.m:3005-3030`,
/// `src/gpu/vulkan/SDL_gpu_vulkan.c:7831-7862`).
inline fn uniformLen(bytes: []const u8) u32 {
    aegis.assert.invariant(bytes.len <= uniform_buffer_size, "zplatform.gpu: a uniform push is longer than SDL's 32768-byte uniform buffer");
    // safe: the invariant above bounds the length by 32768.
    return @intCast(bytes.len);
}

/// `len` bindings from `first_slot` as SDL's `Uint32` count, stopping the
/// program in every build when they reach past `slots`. SDL's own check,
/// `first_slot + num_bindings > MAX`, wraps in `Uint32` and lets the
/// backends write past their arrays (`src/gpu/SDL_gpu.c:2062`,
/// `src/gpu/metal/SDL_gpu_metal.m:2466-2486`).
inline fn slotRange(first_slot: u32, len: usize, comptime slots: u32, comptime message: []const u8) u32 {
    aegis.assert.invariant(first_slot <= slots and len <= slots - first_slot, message);
    // safe: the invariant above bounds the length by `slots`.
    return @intCast(len);
}

/// `textures` as SDL takes a list of texture pointers.
inline fn textureList(textures: []const *Texture) [*]const ?*c.gpu.SDL_GPUTexture {
    return ownership.nullablePointers(c.gpu.SDL_GPUTexture, mirror.cast([]const *c.gpu.SDL_GPUTexture, textures));
}

/// `buffers` as SDL takes a list of buffer pointers.
inline fn bufferList(buffers: []const *Buffer) [*]const ?*c.gpu.SDL_GPUBuffer {
    return ownership.nullablePointers(c.gpu.SDL_GPUBuffer, mirror.cast([]const *c.gpu.SDL_GPUBuffer, buffers));
}
