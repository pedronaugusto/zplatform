//! The GPU device: what it supports, the resources it makes and releases,
//! transfer-buffer mapping, command buffers, the windows it presents to,
//! and waiting on it. `gpu.createDevice` makes one.
//!
//! Thread rules are SDL's, as `ci/ledger.zon` records them: creating and
//! releasing resources, acquiring a command buffer and fences are safe on
//! any thread; the window calls belong on the main thread, which the
//! wrappers check in safe builds.
//!
//! Six calls must also not overlap any other use of the device, a submit
//! or a blit on another thread included: `claimWindow`, `releaseWindow`,
//! `setSwapchainParameters`, `setAllowedFramesInFlight`, `waitForIdle` and
//! `destroy`. SDL goes through its lists in them without a lock
//! (UPSTREAM.md), and nothing checks it: pause the threads that submit
//! first. Their doc comments say "alone on the device" for this.

const aegis = @import("aegis");
const std = @import("std");
const c = @import("../c.zig");
const err = @import("../error.zig");
const mirror = @import("../mirror.zig");
const ownership = @import("../ownership.zig");
const properties = @import("../properties.zig");
const thread_class = @import("../thread/class.zig");
const window_zig = @import("../video/window.zig");
const buffer = @import("buffer.zig");
const command = @import("command.zig");
const pipeline = @import("pipeline.zig");
const resource = @import("resource.zig");
const texture = @import("texture.zig");

const Error = err.Error;
const Properties = properties.Properties;
const Window = window_zig.Window;
const Buffer = resource.Buffer;
const CommandBuffer = command.CommandBuffer;
const ComputePipeline = resource.ComputePipeline;
const Fence = resource.Fence;
const GraphicsPipeline = resource.GraphicsPipeline;
const Sampler = resource.Sampler;
const Shader = resource.Shader;
const ShaderFormat = pipeline.ShaderFormat;
const Texture = resource.Texture;
const TextureFormat = texture.TextureFormat;
const TransferBuffer = resource.TransferBuffer;

/// How a window's swapchain presents, as SDL's `SDL_GPUPresentMode`.
pub const PresentMode = enum(c.gpu.SDL_GPUPresentMode) {
    /// Waits for vertical blank: no tearing, and supported everywhere.
    vsync = c.gpu.SDL_GPU_PRESENTMODE_VSYNC,
    /// Presents at once, which may tear.
    immediate = c.gpu.SDL_GPU_PRESENTMODE_IMMEDIATE,
    /// Waits for vertical blank, replacing a frame already queued: no
    /// tearing, the least latency.
    mailbox = c.gpu.SDL_GPU_PRESENTMODE_MAILBOX,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUPresentMode;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_PRESENTMODE_";
};

/// A swapchain's color space and format, as SDL's
/// `SDL_GPUSwapchainComposition`.
pub const SwapchainComposition = enum(c.gpu.SDL_GPUSwapchainComposition) {
    /// 8-bit sRGB, gamma-encoded: supported everywhere.
    sdr = c.gpu.SDL_GPU_SWAPCHAINCOMPOSITION_SDR,
    /// 8-bit sRGB, linear: the GPU encodes on write.
    sdr_linear = c.gpu.SDL_GPU_SWAPCHAINCOMPOSITION_SDR_LINEAR,
    /// 16-bit float extended linear sRGB.
    hdr_extended_linear = c.gpu.SDL_GPU_SWAPCHAINCOMPOSITION_HDR_EXTENDED_LINEAR,
    /// 10-bit HDR10 (ST.2084 PQ).
    hdr10_st2084 = c.gpu.SDL_GPU_SWAPCHAINCOMPOSITION_HDR10_ST2084,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUSwapchainComposition;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_SWAPCHAINCOMPOSITION_";
};

/// A GPU device, as SDL's `SDL_GPUDevice`. It is the pointer SDL hands
/// out, so it costs nothing to pass either way (`toRaw`, `fromRaw`).
///
/// A lost device (a driver reset, a removed GPU) has no state of its own
/// in SDL, and not every backend reports it:
/// - Vulkan: `CommandBuffer.submit`, `waitForFences`, `waitForIdle` and
///   swapchain acquisition fail with `error.SdlFailed`, SDL's message
///   naming Vulkan's error.
/// - Direct3D 12: submitting fails; `waitForFences` may succeed.
/// - Metal: nothing fails. Work the GPU gave up on counts as finished.
///
/// On Vulkan and Direct3D 12 `queryFence` is then false for ever. Destroy
/// the device and make another.
pub const Device = opaque {
    /// SDL's type, which a `*Device` is a pointer to.
    pub const Raw = c.gpu.SDL_GPUDevice;

    /// The device SDL's pointer is.
    pub inline fn fromRaw(raw: *c.gpu.SDL_GPUDevice) *Device {
        return mirror.cast(*Device, raw);
    }

    /// SDL's pointer.
    pub inline fn toRaw(self: *Device) *c.gpu.SDL_GPUDevice {
        return mirror.cast(*c.gpu.SDL_GPUDevice, self);
    }

    /// Destroys the device, after the GPU has finished its work. Release
    /// every resource and window first. Call it alone on the device.
    pub fn destroy(self: *Device) void {
        c.gpu.SDL_DestroyGPUDevice(self.toRaw());
    }

    /// The name of the backend the device runs on ("metal", "vulkan",
    /// "direct3d12"). The string is SDL's, and lives as long as the
    /// device. Safe on any thread.
    pub fn getDriver(self: *Device) Error![:0]const u8 {
        return ownership.borrowed(try err.nonNull(c.gpu.SDL_GetGPUDeviceDriver(self.toRaw()))).?;
    }

    /// The shader formats the device takes. Safe on any thread.
    pub fn getShaderFormats(self: *Device) ShaderFormat {
        return @fromBackingInt(c.gpu.SDL_GetGPUShaderFormats(self.toRaw()));
    }

    /// The device's properties: `SDL_PROP_GPU_DEVICE_NAME_STRING`, and the
    /// driver's name, version and information where the backend knows
    /// them. The group lives as long as the device. Safe on any thread.
    pub fn getProperties(self: *Device) Error!Properties {
        return @fromBackingInt(try err.nonZero(c.gpu.SDL_GetGPUDeviceProperties(self.toRaw())));
    }

    /// Whether the device has `format` for a texture of `kind` with `usage`.
    /// Safe on any thread.
    pub fn textureSupportsFormat(self: *Device, format: TextureFormat, kind: texture.TextureType, usage: texture.TextureUsage) bool {
        return c.gpu.SDL_GPUTextureSupportsFormat(self.toRaw(), @backingInt(format), @backingInt(kind), @backingInt(usage));
    }

    /// Whether the device has `sample_count` for a texture of `format`.
    /// Safe on any thread.
    pub fn textureSupportsSampleCount(self: *Device, format: TextureFormat, sample_count: texture.SampleCount) bool {
        return c.gpu.SDL_GPUTextureSupportsSampleCount(self.toRaw(), @backingInt(format), @backingInt(sample_count));
    }

    /// A compute pipeline, as `info` describes it; SDL reads `info` now.
    /// On Metal, why its shader failed goes only to SDL's log: `lastError`
    /// is not about it. Release it with `release`. Safe on any thread.
    ///
    /// A count in `info` past the stage's slots (`uniform_buffers_per_stage`
    /// and the rest, `compute_write_textures`, `compute_write_buffers`)
    /// stops the program, in every build: SDL would write past its arrays.
    /// Fails for an entry point's name that is not UTF-8, and for SPIR-V
    /// without one, which Vulkan reads all the same.
    pub fn createComputePipeline(self: *Device, info: *const pipeline.ComputePipelineCreateInfo) Error!*ComputePipeline {
        try expectEntrypoint(info.entrypoint);
        if (info.entrypoint == null and info.format.spirv) {
            err.setError("a compute pipeline in SPIR-V needs its entry point's name", .{});
            return error.SdlFailed;
        }
        expectStageCounts(info.num_samplers, info.num_readonly_storage_textures, info.num_readonly_storage_buffers, info.num_uniform_buffers);
        aegis.assert.invariant(info.num_readwrite_storage_textures <= command.compute_write_textures and info.num_readwrite_storage_buffers <= command.compute_write_buffers, "zplatform.gpu: a compute pipeline writes more storage textures or buffers than SDL's 8 of each");
        return .fromRaw(try err.nonNull(c.gpu.SDL_CreateGPUComputePipeline(self.toRaw(), mirror.cast(*const c.gpu.SDL_GPUComputePipelineCreateInfo, info))));
    }

    /// A graphics pipeline, as `info` describes it; SDL reads `info` and
    /// its lists now. Release it with `release`. Safe on any thread.
    ///
    /// More vertex buffers than `vertex_buffer_slots`, attributes than
    /// `vertex_attribute_slots` or color targets than `color_target_slots`,
    /// and a vertex buffer in a slot past the last, stop the program, in
    /// every build: SDL would write past its arrays. On Direct3D 12 it fails
    /// for an attribute whose `buffer_slot` is no index into the list of
    /// vertex buffers, or the index of one with another input rate than the
    /// buffer in that slot.
    pub fn createGraphicsPipeline(self: *Device, info: *const pipeline.GraphicsPipelineCreateInfo) Error!*GraphicsPipeline {
        aegis.assert.invariant(info.target_info.num_color_targets <= command.color_target_slots, "zplatform.gpu: a graphics pipeline has more color targets than SDL's 8");
        try self.expectVertexInput(&info.vertex_input_state);
        return .fromRaw(try err.nonNull(c.gpu.SDL_CreateGPUGraphicsPipeline(self.toRaw(), mirror.cast(*const c.gpu.SDL_GPUGraphicsPipelineCreateInfo, info))));
    }

    /// A sampler, as `info` describes it. Release it with `release`. Safe
    /// on any thread.
    pub fn createSampler(self: *Device, info: *const texture.SamplerCreateInfo) Error!*Sampler {
        return .fromRaw(try err.nonNull(c.gpu.SDL_CreateGPUSampler(self.toRaw(), mirror.cast(*const c.gpu.SDL_GPUSamplerCreateInfo, info))));
    }

    /// A shader, from the code `info` holds, in one of the device's
    /// formats (`getShaderFormats`); SDL reads the code now. Pipelines
    /// keep what they need of it, so it may be released once they are
    /// made. On Metal, why it failed (the compiler's text, a missing entry
    /// point) goes only to SDL's log: `lastError` is not about it. Release
    /// it with `release`. Safe on any thread.
    ///
    /// A count in `info` past the stage's slots (`uniform_buffers_per_stage`
    /// and the rest) stops the program, in every build: SDL would write past
    /// its arrays once a pipeline uses the shader. Fails for an entry point's
    /// name that is not UTF-8.
    pub fn createShader(self: *Device, info: *const pipeline.ShaderCreateInfo) Error!*Shader {
        try expectEntrypoint(info.entrypoint);
        expectStageCounts(info.num_samplers, info.num_storage_textures, info.num_storage_buffers, info.num_uniform_buffers);
        return .fromRaw(try err.nonNull(c.gpu.SDL_CreateGPUShader(self.toRaw(), mirror.cast(*const c.gpu.SDL_GPUShaderCreateInfo, info))));
    }

    /// A texture, as `info` describes it, its contents undefined. On Metal
    /// a failure is only logged, as `createShader`'s. Release it with
    /// `release`. Safe on any thread.
    pub fn createTexture(self: *Device, info: *const texture.TextureCreateInfo) Error!*Texture {
        return .fromRaw(try err.nonNull(c.gpu.SDL_CreateGPUTexture(self.toRaw(), mirror.cast(*const c.gpu.SDL_GPUTextureCreateInfo, info))));
    }

    /// A buffer, as `info` describes it, its contents undefined. On Metal
    /// SDL only logs that memory ran out and returns the buffer all the
    /// same, and its first use crashes. Release it with `release`. Safe on
    /// any thread.
    pub fn createBuffer(self: *Device, info: *const buffer.BufferCreateInfo) Error!*Buffer {
        return .fromRaw(try err.nonNull(c.gpu.SDL_CreateGPUBuffer(self.toRaw(), mirror.cast(*const c.gpu.SDL_GPUBufferCreateInfo, info))));
    }

    /// A transfer buffer, as `info` describes it, for moving data between
    /// the CPU and the GPU. Metal hides a lack of memory, as in
    /// `createBuffer`. Release it with `release`. Safe on any thread.
    pub fn createTransferBuffer(self: *Device, info: *const buffer.TransferBufferCreateInfo) Error!*TransferBuffer {
        return .fromRaw(try err.nonNull(c.gpu.SDL_CreateGPUTransferBuffer(self.toRaw(), mirror.cast(*const c.gpu.SDL_GPUTransferBufferCreateInfo, info))));
    }

    /// Names `handle`, a `*Buffer` or a `*Texture`, for GPU debugging
    /// tools; it does nothing on a device made without debug mode. SDL
    /// copies the name. Not while another thread uses the buffer or
    /// texture.
    pub fn setName(self: *Device, handle: anytype, name: [:0]const u8) void {
        switch (@TypeOf(handle)) {
            *Buffer => c.gpu.SDL_SetGPUBufferName(self.toRaw(), handle.toRaw(), name.ptr),
            *Texture => c.gpu.SDL_SetGPUTextureName(self.toRaw(), handle.toRaw(), name.ptr),
            else => @compileError("zplatform.gpu: Device.setName names a *Buffer or a *Texture, not " ++ @typeName(@TypeOf(handle))),
        }
    }

    /// Releases `handle`, which is not used again.
    ///
    /// A `*Fence`: only once it is signalled (`waitForFences`,
    /// `queryFence`) or the device is lost. Released sooner, on Vulkan and
    /// Direct3D 12 SDL gives it to a later submission too, and then
    /// recycles that one's resources while the GPU still uses them. Nothing
    /// checks this.
    ///
    /// A resource the device made (`*Buffer`, `*TransferBuffer`,
    /// `*Texture`, `*Sampler`, `*Shader`, `*GraphicsPipeline` or
    /// `*ComputePipeline`): as soon as the last command buffer that uses it
    /// is submitted, since SDL frees it once the GPU has finished with it.
    ///
    /// Safe on any thread.
    pub fn release(self: *Device, handle: anytype) void {
        switch (@TypeOf(handle)) {
            *Buffer => c.gpu.SDL_ReleaseGPUBuffer(self.toRaw(), handle.toRaw()),
            *TransferBuffer => c.gpu.SDL_ReleaseGPUTransferBuffer(self.toRaw(), handle.toRaw()),
            *Texture => c.gpu.SDL_ReleaseGPUTexture(self.toRaw(), handle.toRaw()),
            *Sampler => c.gpu.SDL_ReleaseGPUSampler(self.toRaw(), handle.toRaw()),
            *Shader => c.gpu.SDL_ReleaseGPUShader(self.toRaw(), handle.toRaw()),
            *GraphicsPipeline => c.gpu.SDL_ReleaseGPUGraphicsPipeline(self.toRaw(), handle.toRaw()),
            *ComputePipeline => c.gpu.SDL_ReleaseGPUComputePipeline(self.toRaw(), handle.toRaw()),
            *Fence => c.gpu.SDL_ReleaseGPUFence(self.toRaw(), handle.toRaw()),
            else => @compileError("zplatform.gpu: Device.release takes a GPU resource or fence pointer, not " ++ @typeName(@TypeOf(handle))),
        }
    }

    /// The transfer buffer's memory, as `len` items of `T`, to write
    /// (upload) or read (download, see `CopyPass.downloadFromTexture`)
    /// until `unmapTransferBuffer`. SDL reports no size, so `len` items
    /// must fit the size the buffer was made with; the wrapper cannot check
    /// it. `cycle` maps a fresh copy if the GPU is still using the buffer;
    /// out of memory for one, SDL maps the copy in use (Vulkan, Direct3D
    /// 12) or crashes (Metal). The address is aligned for any `T` of
    /// alignment up to 64 on Vulkan and Direct3D 12, and Metal documents no
    /// alignment: safe builds check it. One thread at a time per transfer
    /// buffer.
    pub fn mapTransferBuffer(self: *Device, comptime T: type, transfer_buffer: *TransferBuffer, len: usize, cycle: bool) Error![]T {
        const data = try err.nonNull(c.gpu.SDL_MapGPUTransferBuffer(self.toRaw(), transfer_buffer.toRaw(), cycle));
        return ownership.mapped(T, data, len);
    }

    /// Ends the mapping `mapTransferBuffer` made: its slice is not used
    /// again.
    pub fn unmapTransferBuffer(self: *Device, transfer_buffer: *TransferBuffer) void {
        c.gpu.SDL_UnmapGPUTransferBuffer(self.toRaw(), transfer_buffer.toRaw());
    }

    /// A command buffer to record into, bound to the calling thread (see
    /// `CommandBuffer`). It must end in `submit`, `submitAndAcquireFence`
    /// or `cancel`. Safe on any thread. Several may be held at once, but
    /// keep the device well under 64, those the GPU still runs included:
    /// Metal's queue has no more, and the next acquire then blocks every
    /// thread's.
    pub fn acquireCommandBuffer(self: *Device) Error!CommandBuffer {
        return .fromRaw(try err.nonNull(c.gpu.SDL_AcquireGPUCommandBuffer(self.toRaw())));
    }

    /// Whether `window`, which the device has claimed, can use
    /// `composition`. Call it on the main thread.
    pub fn windowSupportsSwapchainComposition(self: *Device, window: *Window, composition: SwapchainComposition) bool {
        thread_class.main();
        return c.gpu.SDL_WindowSupportsGPUSwapchainComposition(self.toRaw(), window.toRaw(), @backingInt(composition));
    }

    /// Whether `window`, which the device has claimed, can use
    /// `present_mode`. Call it on the main thread.
    pub fn windowSupportsPresentMode(self: *Device, window: *Window, present_mode: PresentMode) bool {
        thread_class.main();
        return c.gpu.SDL_WindowSupportsGPUPresentMode(self.toRaw(), window.toRaw(), @backingInt(present_mode));
    }

    /// Claims `window` for the device: SDL makes its swapchain, at `sdr`
    /// and `vsync`. A window has one device, and one made
    /// `WindowFlags.transparent` is refused. Each claim, a repeated one
    /// included, needs its own `releaseWindow`, before the window or the
    /// device ends. Call it on the main thread, alone on the device.
    pub fn claimWindow(self: *Device, window: *Window) Error!void {
        thread_class.main();
        return err.ok(c.gpu.SDL_ClaimWindowForGPUDevice(self.toRaw(), window.toRaw()));
    }

    /// Undoes one `claimWindow` of `window`; the last one releases its
    /// swapchain, after waiting for the GPU. Call it on the main thread,
    /// alone on the device.
    pub fn releaseWindow(self: *Device, window: *Window) void {
        thread_class.main();
        c.gpu.SDL_ReleaseWindowFromGPUDevice(self.toRaw(), window.toRaw());
    }

    /// Changes the swapchain of `window`, which the device has claimed.
    /// Fails for a composition or present mode it does not support; `sdr`
    /// with `vsync` is always supported. It waits for the GPU. Call it on
    /// the main thread, alone on the device.
    pub fn setSwapchainParameters(self: *Device, window: *Window, composition: SwapchainComposition, present_mode: PresentMode) Error!void {
        thread_class.main();
        return err.ok(c.gpu.SDL_SetGPUSwapchainParameters(self.toRaw(), window.toRaw(), @backingInt(composition), @backingInt(present_mode)));
    }

    /// Sets how many submitted frames may be in flight before acquiring a
    /// swapchain texture waits or comes back empty, from 1 to 3; it starts
    /// at 2, and Direct3D 12 takes 1 as 2. Call it alone on the device, and
    /// on the main thread once a window is claimed: Direct3D 12 makes every
    /// swapchain again.
    pub fn setAllowedFramesInFlight(self: *Device, allowed_frames_in_flight: u32) Error!void {
        return err.ok(c.gpu.SDL_SetGPUAllowedFramesInFlight(self.toRaw(), allowed_frames_in_flight));
    }

    /// The format of the swapchain textures of `window`, which the device
    /// has claimed: the format of a pipeline's color target that draws to
    /// them. Fails for a window it has not claimed. Call it on the main
    /// thread.
    pub fn getSwapchainTextureFormat(self: *Device, window: *Window) Error!TextureFormat {
        thread_class.main();
        const format: TextureFormat = @fromBackingInt(c.gpu.SDL_GetGPUSwapchainTextureFormat(self.toRaw(), window.toRaw()));
        return if (format == .invalid) error.SdlFailed else format;
    }

    /// Blocks until a swapchain texture of `window` is free, so that
    /// `CommandBuffer.acquireSwapchainTexture` gets one. Call it on the
    /// main thread.
    pub fn waitForSwapchain(self: *Device, window: *Window) Error!void {
        thread_class.main();
        return err.ok(c.gpu.SDL_WaitForGPUSwapchain(self.toRaw(), window.toRaw()));
    }

    /// Blocks until the GPU has finished all submitted work. Call it alone
    /// on the device.
    pub fn waitForIdle(self: *Device) Error!void {
        return err.ok(c.gpu.SDL_WaitForGPUIdle(self.toRaw()));
    }

    /// Blocks until all of `fences` are signalled, or any one for
    /// `wait_all` false. Pass from 1 to 64, each once: Direct3D 12 fails
    /// for none, for more and for a repeat. Fails with `error.TooLong` past
    /// SDL's `Uint32` count.
    ///
    /// Do not pass `wait_all` false with several fences if the program runs
    /// on Direct3D 12: a later wait, `waitForIdle` included, may then return
    /// before its work is done. Poll `queryFence` instead. On Metal such a
    /// wait spins a core.
    ///
    /// Safe on any thread, but on Direct3D 12 every other thread's submit
    /// blocks until it returns.
    pub fn waitForFences(self: *Device, wait_all: bool, fences: []const *Fence) (Error || err.TooLong)!void {
        const count = aegis.int.cast(u32, fences.len) catch return error.TooLong;
        const list = ownership.nullablePointers(c.gpu.SDL_GPUFence, mirror.cast([]const *c.gpu.SDL_GPUFence, fences));
        return err.ok(c.gpu.SDL_WaitForGPUFences(self.toRaw(), wait_all, list, count));
    }

    /// Whether `fence` is signalled: the GPU has finished its command
    /// buffer. False also when the query fails, and for ever on a lost
    /// Vulkan or Direct3D 12 device, so bound a loop on it. To read a
    /// download, wait on the fence even after true
    /// (`CopyPass.downloadFromTexture`). Safe on any thread.
    pub fn queryFence(self: *Device, fence: *Fence) bool {
        return c.gpu.SDL_QueryGPUFence(self.toRaw(), fence.toRaw());
    }

    /// Tells the device the app is suspending, on Xbox (GDK): call it on
    /// `SDL_EVENT_DID_ENTER_BACKGROUND`, after the last frame. SDL's stub
    /// elsewhere does nothing. Nothing else may use the device meanwhile.
    pub fn gdkSuspend(self: *Device) void {
        c.gpu.SDL_GDKSuspendGPU(self.toRaw());
    }

    /// Tells the device the app is resuming, on Xbox (GDK): call it on
    /// `SDL_EVENT_WILL_ENTER_FOREGROUND`, before the next frame. SDL's stub
    /// elsewhere does nothing. Nothing else may use the device meanwhile.
    pub fn gdkResume(self: *Device) void {
        c.gpu.SDL_GDKResumeGPU(self.toRaw());
    }

    /// Holds a pipeline's vertex layout to what SDL's arrays hold, and on
    /// Direct3D 12 to what the backend reads by slot from the caller's list.
    fn expectVertexInput(self: *Device, input: *const pipeline.VertexInputState) Error!void {
        aegis.assert.invariant(input.num_vertex_buffers <= command.vertex_buffer_slots, "zplatform.gpu: a graphics pipeline has more vertex buffers than SDL's 16 slots");
        aegis.assert.invariant(input.num_vertex_attributes <= command.vertex_attribute_slots, "zplatform.gpu: a graphics pipeline has more vertex attributes than SDL's 16");
        const buffers = counted(pipeline.VertexBufferDescription, input.vertex_buffer_descriptions, input.num_vertex_buffers);
        const attributes = counted(pipeline.VertexAttribute, input.vertex_attributes, input.num_vertex_attributes);
        for (buffers) |description| {
            aegis.assert.invariant(description.slot < command.vertex_buffer_slots, "zplatform.gpu: a graphics pipeline has a vertex buffer in a slot past SDL's 16");
        }
        if (pipeline.slotsIndexBuffers(buffers, attributes)) return;
        if (!std.mem.eql(u8, try self.getDriver(), "direct3d12")) return;
        err.setError("on direct3d12 a vertex attribute's buffer_slot must be an index into the pipeline's vertex buffers: list them by slot, from 0", .{});
        return error.SdlFailed;
    }
};

/// The `count` items of a list in a create info, which may be null for
/// none.
fn counted(comptime T: type, list: ?[*]const T, count: u32) []const T {
    if (count == 0) return &.{};
    aegis.assert.invariant(list != null, "zplatform.gpu: a create info counts items in a list that is null");
    return ownership.counted(T, list.?, count);
}

/// Fails for an entry point's name that is not UTF-8, which ends the program
/// on macOS (UPSTREAM.md).
fn expectEntrypoint(name: ?[*:0]const u8) Error!void {
    if (std.unicode.utf8ValidateSlice(std.mem.span(name orelse return))) return;
    err.setError("the shader's entry point is not UTF-8", .{});
    return error.SdlFailed;
}

/// Stops the program, in every build, when a shader or compute pipeline
/// counts more resources than a stage has slots. SDL checks it only in debug
/// mode; without it, the backends write each into an array of that many
/// (`SDL_gpu_d3d12.c:2588-2594`, `:2908-2914`).
fn expectStageCounts(samplers: u32, storage_textures: u32, storage_buffers: u32, uniform_buffers: u32) void {
    aegis.assert.invariant(samplers <= command.texture_samplers_per_stage, "zplatform.gpu: a shader stage counts more samplers than SDL's 16 slots");
    aegis.assert.invariant(storage_textures <= command.storage_textures_per_stage, "zplatform.gpu: a shader stage counts more storage textures than SDL's 8 slots");
    aegis.assert.invariant(storage_buffers <= command.storage_buffers_per_stage, "zplatform.gpu: a shader stage counts more storage buffers than SDL's 8 slots");
    aegis.assert.invariant(uniform_buffers <= command.uniform_buffers_per_stage, "zplatform.gpu: a shader stage counts more uniform buffers than SDL's 4 slots");
}
