//! A GPU renderer's custom fragment shader and its resources
//! (`SDL_GPURenderState`): what `Renderer.createGpuRenderState` makes and
//! `Renderer.setGpuRenderState` puts in place for the draws after it.
//!
//! The shader, textures, buffers and samplers are the GPU API's (`gpu`),
//! and so is the device `Renderer.getGpuDevice` returns. Only a renderer
//! made over
//! the GPU API (`render.createGpuRenderer`, or the "gpu" driver by name)
//! takes a state; any other fails to create one.
//!
//! Threads: SDL asks for every call on a state to be made on the thread
//! that created its renderer. The state records the thread that created it,
//! which SDL's rule makes the renderer's, and checks every later call on it
//! against that thread in Debug and ReleaseSafe (`thread_class.Owner`).

const aegis = @import("aegis");
const c = @import("../c.zig");
const err = @import("../error.zig");
const gpu = @import("../gpu.zig");
const mirror = @import("../mirror.zig");
const ownership = @import("../ownership.zig");
const properties = @import("../properties.zig");
const thread_class = @import("../thread/class.zig");

const Error = err.Error;
const Properties = properties.Properties;

/// What a GPU render state holds, as SDL's `SDL_GPURenderStateCreateInfo`
/// with slices in place of its pointers and counts. SDL copies the lists;
/// the objects in them must outlive the state.
pub const CreateInfo = struct {
    /// The fragment shader the state's draws use. Required.
    fragment_shader: *gpu.Shader,
    /// The texture and sampler pairs the shader samples, bound after the
    /// one the draw's own texture takes.
    sampler_bindings: []const gpu.TextureSamplerBinding = &.{},
    /// The storage textures the shader reads.
    storage_textures: []const *gpu.Texture = &.{},
    /// The storage buffers the shader reads.
    storage_buffers: []const *gpu.Buffer = &.{},
    /// Extensions, or null for none. SDL 3.4 reads none.
    props: ?Properties = null,

    /// SDL's struct, pointing at this one's lists. Fails with
    /// `error.TooLong` for a list longer than SDL's `Sint32` counts.
    pub fn toRaw(self: *const CreateInfo) err.TooLong!c.render.SDL_GPURenderStateCreateInfo {
        return .{
            .fragment_shader = self.fragment_shader.toRaw(),
            .num_sampler_bindings = aegis.int.cast(i32, self.sampler_bindings.len) catch return error.TooLong,
            .sampler_bindings = mirror.cast([*]const c.gpu.SDL_GPUTextureSamplerBinding, self.sampler_bindings.ptr),
            .num_storage_textures = aegis.int.cast(i32, self.storage_textures.len) catch return error.TooLong,
            .storage_textures = ownership.nullablePointers(c.gpu.SDL_GPUTexture, mirror.cast([]const *c.gpu.SDL_GPUTexture, self.storage_textures)),
            .num_storage_buffers = aegis.int.cast(i32, self.storage_buffers.len) catch return error.TooLong,
            .storage_buffers = ownership.nullablePointers(c.gpu.SDL_GPUBuffer, mirror.cast([]const *c.gpu.SDL_GPUBuffer, self.storage_buffers)),
            .props = if (self.props) |p| @backingInt(p) else 0,
        };
    }
};

/// A GPU render state: SDL's `SDL_GPURenderState` and, in safe builds, the
/// thread that created it. Destroy it with `destroy`, after the last draw
/// that uses it; the renderer does not destroy it.
pub const GpuRenderState = struct {
    /// SDL's state.
    handle: *c.render.SDL_GPURenderState,
    /// The thread that created it, which SDL binds it to. Zero-sized in
    /// ReleaseFast and ReleaseSmall.
    owner: thread_class.Owner,

    /// Sets the bytes of uniform buffer `slot_index` of the state's
    /// fragment shader, which SDL copies and pushes before each draw that
    /// uses the state: `std.mem.asBytes(&value)` for a struct laid out as
    /// the shader's buffer. SDL first flushes the draws queued with the old
    /// bytes. Each call reallocates SDL's copy (`SDL_render.c:6166`), so it
    /// allocates every time, every frame if called every frame.
    ///
    /// Fails with `error.TooLong` for more bytes than
    /// `gpu.uniform_buffer_size`, which SDL's push would write past, and with
    /// `error.SdlFailed` for a `slot_index` of
    /// `gpu.uniform_buffers_per_stage` or more, which SDL would keep and
    /// refuse only at each draw, without failing it.
    pub fn setFragmentUniforms(self: GpuRenderState, slot_index: u32, data: []const u8) (Error || err.TooLong)!void {
        self.owner.check();
        if (data.len > gpu.uniform_buffer_size) return error.TooLong;
        const length = aegis.int.cast(u32, data.len) catch return error.TooLong;
        if (slot_index >= gpu.uniform_buffers_per_stage) {
            err.setError("a fragment shader's uniform buffers have slots 0 to {d}, not {d}", .{ gpu.uniform_buffers_per_stage - 1, slot_index });
            return error.SdlFailed;
        }
        return err.ok(c.render.SDL_SetGPURenderStateFragmentUniforms(self.handle, slot_index, data.ptr, length));
    }

    /// Destroys the state, after SDL flushes the draws queued with it. It
    /// must not be the renderer's current state: SDL keeps that pointer, so
    /// `Renderer.setGpuRenderState(null)` (or another state) comes first.
    pub fn destroy(self: GpuRenderState) void {
        self.owner.check();
        c.render.SDL_DestroyGPURenderState(self.handle);
    }
};
