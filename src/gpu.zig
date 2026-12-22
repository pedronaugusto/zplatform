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
//! contracts that keep SDL inside its arrays (`CommandBuffer`).
//!
//! Recoverable states are values: a swapchain texture that is not
//! available is null, an unsignalled fence is false. A lost device is
//! `error.SdlFailed` where the backend reports it (see `Device`).

const c = @import("c.zig");
const err = @import("error.zig");
const ownership = @import("ownership.zig");
const properties = @import("properties.zig");

const Error = err.Error;
const Properties = properties.Properties;

const resource = @import("gpu/resource.zig");
const texture = @import("gpu/texture.zig");
const buffer = @import("gpu/buffer.zig");
const pipeline = @import("gpu/pipeline.zig");
const pass = @import("gpu/pass.zig");
const command = @import("gpu/command.zig");
const device = @import("gpu/device.zig");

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
pub const color_target_slots = command.color_target_slots;
pub const compute_write_textures = command.compute_write_textures;
pub const compute_write_buffers = command.compute_write_buffers;

/// Options for the Vulkan backend, as SDL's `SDL_GPUVulkanOptions`, field
/// for field: `DeviceOptions.vulkan_options` points at one. SDL reads it
/// while creating the device. The pointers are Vulkan's own structures and
/// lists, which SDL takes as `void *`.
pub const VulkanOptions = extern struct {
    /// The Vulkan API version to ask the instance for, as
    /// `VK_MAKE_API_VERSION` makes it; 0 is SDL's 1.0.
    vulkan_api_version: u32 = 0,
    /// The first of a chain of Vulkan feature structs to enable (API 1.1
    /// and up).
    feature_list: ?*anyopaque = null,
    /// A `VkPhysicalDeviceFeatures` of Vulkan 1.0 features to enable.
    vulkan_10_physical_device_features: ?*anyopaque = null,
    /// How many device extensions `device_extension_names` lists.
    device_extension_count: u32 = 0,
    /// Device extensions to require beside SDL's.
    device_extension_names: ?[*]?[*:0]const u8 = null,
    /// How many instance extensions `instance_extension_names` lists.
    instance_extension_count: u32 = 0,
    /// Instance extensions to require beside SDL's.
    instance_extension_names: ?[*]?[*:0]const u8 = null,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUVulkanOptions;
};

/// What `createDeviceWithOptions` asks of the device: SDL's
/// `SDL_PROP_GPU_DEVICE_CREATE_*` properties, typed. Null leaves SDL's
/// default, which is false for each switch unless its field says otherwise.
pub const DeviceOptions = struct {
    /// The shader formats the app provides; SDL picks a backend that
    /// takes one of them. At least one is needed.
    shader_formats: ShaderFormat = .{},
    /// SDL's validation, whose failures are assertions that stop the
    /// program, and the backend's debug layers. Null is false: SDL's own
    /// default is true, so `apply` always writes this one.
    debug_mode: ?bool = null,
    /// Prefers the low-power GPU of a machine with two.
    prefer_low_power: ?bool = null,
    /// Logs what SDL learns about the device as it creates it. SDL's
    /// default is true.
    verbose: ?bool = null,
    /// The backend to use ("metal", "vulkan", "direct3d12"), or SDL's
    /// choice for null. The hint `SDL_HINT_GPU_DRIVER` overrides it.
    name: ?[:0]const u8 = null,
    /// Requires clip distances. SDL's default is true.
    feature_clip_distance: ?bool = null,
    /// Requires depth clamping. SDL's default is true.
    feature_depth_clamping: ?bool = null,
    /// Requires a first instance other than 0 in indirect draws. SDL's
    /// default is true.
    feature_indirect_draw_first_instance: ?bool = null,
    /// Requires anisotropic filtering. SDL's default is true.
    feature_anisotropy: ?bool = null,
    /// Direct3D 12: allows resource binding tier 1, for an app that uses 8
    /// or fewer storage resources in all.
    d3d12_allow_fewer_resource_slots: ?bool = null,
    /// Direct3D 12: the prefix of every vertex semantic; SDL's default is
    /// "TEXCOORD".
    d3d12_semantic_name: ?[:0]const u8 = null,
    /// Direct3D 12: the Agility SDK version of the vendored
    /// D3D12Core.dll, with `d3d12_agility_sdk_path`.
    d3d12_agility_sdk_version: ?i64 = null,
    /// Direct3D 12: the vendored D3D12Core.dll's directory, relative to
    /// the executable's.
    d3d12_agility_sdk_path: ?[:0]const u8 = null,
    /// Vulkan: refuses software drivers.
    vulkan_require_hardware_acceleration: ?bool = null,
    /// Vulkan: API version, features and extensions beyond SDL's minimum.
    vulkan_options: ?*VulkanOptions = null,
    /// Metal: allows MTLGPUFamilyMac1 hardware, for an app that writes no
    /// sRGB texture. Without it SDL makes no device on such a GPU, which only
    /// an Intel Mac can have.
    metal_allow_macfamily1: ?bool = null,

    /// Writes the options that are set, and `debug_mode` either way, into
    /// `props`, by SDL's property names.
    pub fn apply(self: DeviceOptions, props: Properties) Error!void {
        const formats = self.shader_formats;
        if (formats.private) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_PRIVATE_BOOLEAN, true);
        if (formats.spirv) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_SPIRV_BOOLEAN, true);
        if (formats.dxbc) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_DXBC_BOOLEAN, true);
        if (formats.dxil) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_DXIL_BOOLEAN, true);
        if (formats.msl) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_MSL_BOOLEAN, true);
        if (formats.metallib) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_METALLIB_BOOLEAN, true);
        try props.set(.SDL_PROP_GPU_DEVICE_CREATE_DEBUGMODE_BOOLEAN, self.debug_mode orelse false);
        if (self.prefer_low_power) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_PREFERLOWPOWER_BOOLEAN, value);
        if (self.verbose) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_VERBOSE_BOOLEAN, value);
        if (self.name) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_NAME_STRING, value);
        if (self.feature_clip_distance) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_FEATURE_CLIP_DISTANCE_BOOLEAN, value);
        if (self.feature_depth_clamping) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_FEATURE_DEPTH_CLAMPING_BOOLEAN, value);
        if (self.feature_indirect_draw_first_instance) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_FEATURE_INDIRECT_DRAW_FIRST_INSTANCE_BOOLEAN, value);
        if (self.feature_anisotropy) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_FEATURE_ANISOTROPY_BOOLEAN, value);
        if (self.d3d12_allow_fewer_resource_slots) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_D3D12_ALLOW_FEWER_RESOURCE_SLOTS_BOOLEAN, value);
        if (self.d3d12_semantic_name) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_D3D12_SEMANTIC_NAME_STRING, value);
        if (self.d3d12_agility_sdk_version) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_D3D12_AGILITY_SDK_VERSION_NUMBER, value);
        if (self.d3d12_agility_sdk_path) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_D3D12_AGILITY_SDK_PATH_STRING, value);
        if (self.vulkan_require_hardware_acceleration) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_VULKAN_REQUIRE_HARDWARE_ACCELERATION_BOOLEAN, value);
        if (self.vulkan_options) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_VULKAN_OPTIONS_POINTER, value);
        if (self.metal_allow_macfamily1) |value| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_METAL_ALLOW_MACFAMILY1_BOOLEAN, value);
    }
};

/// The number of GPU backends this build of SDL has. Safe on any thread.
pub fn getNumDrivers() c_int {
    return c.gpu.SDL_GetNumGPUDrivers();
}

/// The name of GPU backend `index`, from 0 to `getNumDrivers() - 1`, in
/// the order SDL tries them ("metal", "direct3d12", "vulkan", those the
/// platform has), or null past the end. Safe on any thread.
///
/// The string is SDL's, and lives as long as the program.
pub fn getDriver(index: c_int) ?[:0]const u8 {
    return ownership.borrowed(c.gpu.SDL_GetGPUDriver(index));
}

/// Whether a backend that takes one of `formats` works here, or backend
/// `name` for a name, as `createDevice` would find it: false too before
/// video is started. It loads and unloads the backend's library to see, so
/// it must not overlap another device's creation or `SDL_Vulkan_*` library
/// calls.
///
/// For Metal, SDL does not look at the GPU here: on an Intel Mac whose GPU is
/// older than Apple's Mac2 family this is true, and `createDevice` fails
/// (`DeviceOptions.metal_allow_macfamily1`).
pub fn supportsShaderFormats(formats: ShaderFormat, name: ?[:0]const u8) bool {
    return c.gpu.SDL_GPUSupportsShaderFormats(@backingInt(formats), ownership.cString(name));
}

/// `supportsShaderFormats`, asked with `SDL_PROP_GPU_DEVICE_CREATE_*`
/// properties, as `createDeviceWithProperties` takes them.
pub fn supportsProperties(props: Properties) bool {
    return c.gpu.SDL_GPUSupportsProperties(@backingInt(props));
}

/// A device on the first backend that takes one of `formats`, or on
/// backend `name` for a name, with SDL's validation on for `debug_mode`.
/// Video must be started, and the hint `SDL_HINT_GPU_DRIVER` overrides
/// `name`. Destroy it with `Device.destroy`. It must not overlap another
/// device's creation, `supportsShaderFormats` or `SDL_Vulkan_*` library
/// calls.
///
/// On an Intel Mac whose GPU is older than Apple's Mac2 family it fails with
/// `error.SdlFailed`, and `lastError` says the device does not meet the
/// hardware requirements. `DeviceOptions.metal_allow_macfamily1` allows
/// MTLGPUFamilyMac1; zplatform has not been tested on one.
pub fn createDevice(formats: ShaderFormat, debug_mode: bool, name: ?[:0]const u8) Error!*Device {
    return .fromRaw(try err.nonNull(c.gpu.SDL_CreateGPUDevice(@backingInt(formats), debug_mode, ownership.cString(name))));
}

/// `createDevice`, by the `SDL_PROP_GPU_DEVICE_CREATE_*` properties of
/// `props`, which SDL reads now; debug mode is on unless they turn it off.
/// `createDeviceWithOptions` takes them typed.
pub fn createDeviceWithProperties(props: Properties) Error!*Device {
    return .fromRaw(try err.nonNull(c.gpu.SDL_CreateGPUDeviceWithProperties(@backingInt(props))));
}

/// `createDeviceWithProperties` with the properties typed: it puts
/// `options` in a group of its own for the call.
pub fn createDeviceWithOptions(options: DeviceOptions) Error!*Device {
    const props = try Properties.create();
    defer props.destroy();
    try options.apply(props);
    return createDeviceWithProperties(props);
}
