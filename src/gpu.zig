//! SDL's GPU API (`SDL_gpu.h`): one API over Metal, Vulkan and Direct3D
//! 12, for drawing and compute.
//!
//! A program makes a `Device` (`createDevice`), its resources (buffers,
//! textures, samplers, shaders and pipelines, `Device.create*`), and each
//! frame acquires a `CommandBuffer`, records passes into it and submits it.
//! Shaders are in the backend's own format (`ShaderFormat`): MSL for
//! Metal, SPIR-V for Vulkan, DXIL or DXBC for Direct3D 12.
//!
//! The binding adds nothing to SDL's calls. Every enum, flag word and
//! struct here is SDL's own layout, proved by the ABI check, so a create
//! info or a pass argument goes to SDL as the caller's pointer; a slice
//! goes as its pointer and its length. Handles are SDL's pointers. The
//! wrapper allocates nothing and takes no lock (SDL's pools of command
//! buffers and fences do allocate, whenever more frames are in flight than
//! ever before: docs/frame.md), and between acquiring a
//! command buffer and submitting it calls nothing of SDL's but the one
//! function each method wraps. What it adds in safe builds is the
//! command buffer's thread check; what it adds in every build are the
//! contracts that keep SDL inside its arrays (`CommandBuffer`, and the
//! counts of a shader or pipeline to create).
//!
//! Recoverable states are values: a swapchain texture that is not
//! available is null, an unsignalled fence is false. A lost device is
//! `error.SdlFailed` where the backend reports it (see `Device`).

const c = @import("c.zig");
const err = @import("error.zig");
const ownership = @import("ownership.zig");
const PropertyGroup = @import("property_group.zig").PropertyGroup;

const Error = err.Error;

const resource = @import("gpu/resource.zig");
const texture = @import("gpu/texture.zig");
const buffer = @import("gpu/buffer.zig");
const pipeline = @import("gpu/pipeline.zig");
const pass = @import("gpu/pass.zig");
const command = @import("gpu/command.zig");
const device = @import("gpu/device.zig");
const device_options = @import("gpu/options.zig");

pub const DeviceOptions = device_options.DeviceOptions;
pub const VulkanOptions = device_options.VulkanOptions;

pub const Device = device.Device;
pub const PresentMode = device.PresentMode;
pub const SwapchainComposition = device.SwapchainComposition;

pub const Buffer = resource.Buffer;
pub const TransferBuffer = resource.TransferBuffer;
pub const Texture = resource.Texture;
pub const Sampler = resource.Sampler;
pub const Shader = resource.Shader;
pub const ComputePipeline = resource.ComputePipeline;
pub const GraphicsPipeline = resource.GraphicsPipeline;
pub const Fence = resource.Fence;

pub const TextureFormat = texture.TextureFormat;
pub const TextureType = texture.TextureType;
pub const TextureUsage = texture.TextureUsage;
pub const SampleCount = texture.SampleCount;
pub const CubeMapFace = texture.CubeMapFace;
pub const Filter = texture.Filter;
pub const SamplerMipmapMode = texture.SamplerMipmapMode;
pub const SamplerAddressMode = texture.SamplerAddressMode;
pub const CompareOp = texture.CompareOp;
pub const TextureCreateInfo = texture.TextureCreateInfo;
pub const SamplerCreateInfo = texture.SamplerCreateInfo;

pub const BufferUsage = buffer.BufferUsage;
pub const TransferBufferUsage = buffer.TransferBufferUsage;
pub const BufferCreateInfo = buffer.BufferCreateInfo;
pub const TransferBufferCreateInfo = buffer.TransferBufferCreateInfo;

pub const ShaderStage = pipeline.ShaderStage;
pub const ShaderFormat = pipeline.ShaderFormat;
pub const VertexElementFormat = pipeline.VertexElementFormat;
pub const VertexInputRate = pipeline.VertexInputRate;
pub const PrimitiveType = pipeline.PrimitiveType;
pub const FillMode = pipeline.FillMode;
pub const CullMode = pipeline.CullMode;
pub const FrontFace = pipeline.FrontFace;
pub const StencilOp = pipeline.StencilOp;
pub const BlendOp = pipeline.BlendOp;
pub const BlendFactor = pipeline.BlendFactor;
pub const ColorComponents = pipeline.ColorComponents;
pub const ShaderCreateInfo = pipeline.ShaderCreateInfo;
pub const VertexBufferDescription = pipeline.VertexBufferDescription;
pub const VertexAttribute = pipeline.VertexAttribute;
pub const VertexInputState = pipeline.VertexInputState;
pub const StencilOpState = pipeline.StencilOpState;
pub const ColorTargetBlendState = pipeline.ColorTargetBlendState;
pub const RasterizerState = pipeline.RasterizerState;
pub const MultisampleState = pipeline.MultisampleState;
pub const DepthStencilState = pipeline.DepthStencilState;
pub const ColorTargetDescription = pipeline.ColorTargetDescription;
pub const GraphicsPipelineTargetInfo = pipeline.GraphicsPipelineTargetInfo;
pub const GraphicsPipelineCreateInfo = pipeline.GraphicsPipelineCreateInfo;
pub const ComputePipelineCreateInfo = pipeline.ComputePipelineCreateInfo;

pub const LoadOp = pass.LoadOp;
pub const StoreOp = pass.StoreOp;
pub const IndexElementSize = pass.IndexElementSize;
pub const Viewport = pass.Viewport;
pub const ColorTargetInfo = pass.ColorTargetInfo;
pub const DepthStencilTargetInfo = pass.DepthStencilTargetInfo;
pub const BufferBinding = pass.BufferBinding;
pub const TextureSamplerBinding = pass.TextureSamplerBinding;
pub const StorageBufferReadWriteBinding = pass.StorageBufferReadWriteBinding;
pub const StorageTextureReadWriteBinding = pass.StorageTextureReadWriteBinding;
pub const TextureTransferInfo = pass.TextureTransferInfo;
pub const TransferBufferLocation = pass.TransferBufferLocation;
pub const TextureLocation = pass.TextureLocation;
pub const TextureRegion = pass.TextureRegion;
pub const BlitRegion = pass.BlitRegion;
pub const BufferLocation = pass.BufferLocation;
pub const BufferRegion = pass.BufferRegion;
pub const BlitInfo = pass.BlitInfo;
pub const IndirectDrawCommand = pass.IndirectDrawCommand;
pub const IndexedIndirectDrawCommand = pass.IndexedIndirectDrawCommand;
pub const IndirectDispatchCommand = pass.IndirectDispatchCommand;

pub const CommandBuffer = command.CommandBuffer;
pub const RenderPass = command.RenderPass;
pub const ComputePass = command.ComputePass;
pub const CopyPass = command.CopyPass;
pub const SwapchainTexture = command.SwapchainTexture;
pub const uniform_buffer_size = command.uniform_buffer_size;
pub const uniform_buffers_per_stage = command.uniform_buffers_per_stage;
pub const texture_samplers_per_stage = command.texture_samplers_per_stage;
pub const storage_textures_per_stage = command.storage_textures_per_stage;
pub const storage_buffers_per_stage = command.storage_buffers_per_stage;
pub const vertex_buffer_slots = command.vertex_buffer_slots;
pub const vertex_attribute_slots = command.vertex_attribute_slots;
pub const color_target_slots = command.color_target_slots;
pub const compute_write_textures = command.compute_write_textures;
pub const compute_write_buffers = command.compute_write_buffers;

/// The number of GPU backends this build of SDL has. Safe on any thread.
pub fn getNumDrivers() usize {
    return ownership.fromCount(c.gpu.SDL_GetNumGPUDrivers());
}

/// The name of GPU backend `index`, from 0 to `getNumDrivers() - 1`, in
/// the order SDL tries them ("metal", "direct3d12", "vulkan", those the
/// platform has), or null past the end. Safe on any thread.
///
/// The string is SDL's, and lives as long as the program.
pub fn getDriver(index: usize) ?[:0]const u8 {
    return ownership.borrowed(c.gpu.SDL_GetGPUDriver(ownership.toIndex(index)));
}

/// Whether a backend works here that takes what `options` asks for, as
/// `createDevice` would find it: one that takes one of the shader formats, or
/// the one `options.name` names. False too before video is started;
/// `lastError` then says why. It fails only when SDL has no memory for the
/// question.
///
/// It loads and unloads the backend's library to see, so it must not overlap
/// another device's creation or `SDL_Vulkan_*` library calls.
///
/// For Metal, SDL does not look at the GPU here: on an Intel Mac whose GPU is
/// older than Apple's Mac2 family this is true, and `createDevice` fails
/// (`DeviceOptions.metal_allow_macfamily1`).
pub fn supports(options: DeviceOptions) Error!bool {
    const group: PropertyGroup = try .init(null);
    defer group.deinit();
    try device_options.write(options, group.props);
    return c.gpu.SDL_GPUSupportsProperties(@backingInt(group.props));
}

/// A device on the first backend that takes one of
/// `options.shader_formats`, or on backend `options.name` for a name. Video
/// must be started, and the hint `SDL_HINT_GPU_DRIVER` overrides the name.
/// Destroy it with `Device.destroy`. It must not overlap another device's
/// creation, `supports` or `SDL_Vulkan_*` library calls.
///
/// On an Intel Mac whose GPU is older than Apple's Mac2 family it fails with
/// `error.SdlFailed`, and `lastError` says the device does not meet the
/// hardware requirements. `DeviceOptions.metal_allow_macfamily1` allows
/// MTLGPUFamilyMac1; zplatform has not been tested on one.
pub fn createDevice(options: DeviceOptions) Error!*Device {
    const group: PropertyGroup = try .init(null);
    defer group.deinit();
    try device_options.write(options, group.props);
    return .fromRaw(try err.nonNull(c.gpu.SDL_CreateGPUDeviceWithProperties(@backingInt(group.props))));
}
