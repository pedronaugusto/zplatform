//! The GPU's resource handles: buffers, transfer buffers, textures,
//! samplers, shaders, pipelines and fences. Each is an opaque type over
//! SDL's, so `*Buffer` is SDL's `SDL_GPUBuffer *`, crossing either way for
//! nothing. A device makes each one and releases it (`Device.release`);
//! nothing here calls SDL.

const c = @import("../c.zig");
const mirror = @import("../mirror.zig");

/// An opaque handle type over SDL's opaque `T`.
fn Handle(comptime T: type) type {
    return opaque {
        const Self = @This();

        /// SDL's type, which a pointer to this one is a pointer to.
        pub const Raw = T;

        /// The handle SDL's pointer stands for.
        pub inline fn fromRaw(raw: *T) *Self {
            return mirror.cast(*Self, raw);
        }

        /// The handle SDL's pointer stands for, or null for SDL's NULL.
        pub inline fn fromRawOptional(raw: ?*T) ?*Self {
            return mirror.cast(?*Self, raw);
        }

        /// SDL's pointer for the handle.
        pub inline fn toRaw(self: *Self) *T {
            return mirror.cast(*T, self);
        }
    };
}

/// A buffer in GPU memory: vertices, indices, indirect arguments or
/// storage, as its `BufferUsage` says. SDL's `SDL_GPUBuffer`.
pub const Buffer = Handle(c.gpu.SDL_GPUBuffer);
/// A buffer the CPU maps, to upload into or download from GPU memory.
/// SDL's `SDL_GPUTransferBuffer`.
pub const TransferBuffer = Handle(c.gpu.SDL_GPUTransferBuffer);
/// A texture: an image of one or more layers and levels. SDL's
/// `SDL_GPUTexture`. A swapchain texture is SDL's and is never released.
pub const Texture = Handle(c.gpu.SDL_GPUTexture);
/// How a shader samples a texture. SDL's `SDL_GPUSampler`.
pub const Sampler = Handle(c.gpu.SDL_GPUSampler);
/// A vertex or fragment shader, for a graphics pipeline. SDL's
/// `SDL_GPUShader`.
pub const Shader = Handle(c.gpu.SDL_GPUShader);
/// A compute shader with its resource layout. SDL's
/// `SDL_GPUComputePipeline`.
pub const ComputePipeline = Handle(c.gpu.SDL_GPUComputePipeline);
/// Shaders with the fixed-function state a draw uses. SDL's
/// `SDL_GPUGraphicsPipeline`.
pub const GraphicsPipeline = Handle(c.gpu.SDL_GPUGraphicsPipeline);
/// What a submission signals when the GPU has finished it. Release it only
/// once it is signalled (`Device.release`). SDL's `SDL_GPUFence`.
pub const Fence = Handle(c.gpu.SDL_GPUFence);
