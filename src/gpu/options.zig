//! What a GPU device is made with, and how it reaches SDL: the
//! `SDL_PROP_GPU_DEVICE_CREATE_*` properties, typed. `gpu` re-exports the
//! types; `write` is not part of the API.

const std = @import("std");
const c = @import("../c.zig");
const err = @import("../error.zig");
const pipeline = @import("pipeline.zig");
const Properties = @import("../properties.zig").Properties;

const Error = err.Error;
const ShaderFormat = pipeline.ShaderFormat;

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

/// What `gpu.createDevice` asks of the device, and what `gpu.supports` asks
/// about: every `SDL_PROP_GPU_DEVICE_CREATE_*` property, typed. The defaults
/// are SDL's, but for `debug_mode`. SDL reads the strings and
/// `vulkan_options` during the call.
pub const DeviceOptions = struct {
    /// The shader formats the app provides; SDL picks a backend that
    /// takes one of them. With none, SDL makes no device.
    shader_formats: ShaderFormat,
    /// SDL's validation, whose failures are assertions that stop the
    /// program, and the backend's debug layers. It is off unless asked for:
    /// SDL reads a missing property as true, so this one is always written.
    debug_mode: bool = false,
    /// Prefers the low-power GPU of a machine with two.
    prefer_low_power: bool = false,
    /// Logs what SDL learns about the device as it creates it.
    verbose: bool = true,
    /// The backend to use ("metal", "vulkan", "direct3d12"), or SDL's
    /// choice for null. The hint `SDL_HINT_GPU_DRIVER` overrides it.
    name: ?[:0]const u8 = null,
    /// Requires clip distances.
    feature_clip_distance: bool = true,
    /// Requires depth clamping.
    feature_depth_clamping: bool = true,
    /// Requires a first instance other than 0 in indirect draws.
    feature_indirect_draw_first_instance: bool = true,
    /// Requires anisotropic filtering.
    feature_anisotropy: bool = true,
    /// Direct3D 12: allows resource binding tier 1, for an app that uses 8
    /// or fewer storage resources in all.
    d3d12_allow_fewer_resource_slots: bool = false,
    /// Direct3D 12: the prefix of every vertex semantic, "TEXCOORD" unless
    /// given.
    d3d12_semantic_name: [:0]const u8 = default_semantic_name,
    /// Direct3D 12: the Agility SDK version of the vendored
    /// D3D12Core.dll. SDL reads it only beside `d3d12_agility_sdk_path`.
    /// Null leaves the system's Direct3D.
    d3d12_agility_sdk_version: ?i64 = null,
    /// Direct3D 12: the vendored D3D12Core.dll's directory, relative to
    /// the executable's. SDL reads it only beside
    /// `d3d12_agility_sdk_version`. Null leaves the system's Direct3D.
    d3d12_agility_sdk_path: ?[:0]const u8 = null,
    /// Vulkan: refuses software drivers.
    vulkan_require_hardware_acceleration: bool = false,
    /// Vulkan: API version, features and extensions beyond SDL's minimum,
    /// or null for that minimum.
    vulkan_options: ?*VulkanOptions = null,
    /// Metal: allows MTLGPUFamilyMac1 hardware, for an app that writes no
    /// sRGB texture. Without it SDL makes no device on such a GPU, which only
    /// an Intel Mac can have.
    metal_allow_macfamily1: bool = false,
};

/// SDL's own prefix (`src/gpu/d3d12/SDL_gpu_d3d12.c:9613`).
const default_semantic_name = "TEXCOORD";

/// Writes into `props` the shader formats, the debug mode, and each other
/// option that differs from SDL's default.
pub fn write(options: DeviceOptions, props: Properties) Error!void {
    const formats = options.shader_formats;
    if (formats.private) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_PRIVATE_BOOLEAN, true);
    if (formats.spirv) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_SPIRV_BOOLEAN, true);
    if (formats.dxbc) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_DXBC_BOOLEAN, true);
    if (formats.dxil) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_DXIL_BOOLEAN, true);
    if (formats.msl) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_MSL_BOOLEAN, true);
    if (formats.metallib) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_SHADERS_METALLIB_BOOLEAN, true);
    // SDL_CreateGPUDeviceWithProperties reads a missing one as true
    // (src/gpu/SDL_gpu.c:724), which nobody asked for.
    try props.set(.SDL_PROP_GPU_DEVICE_CREATE_DEBUGMODE_BOOLEAN, options.debug_mode);
    if (options.prefer_low_power) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_PREFERLOWPOWER_BOOLEAN, true);
    if (!options.verbose) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_VERBOSE_BOOLEAN, false);
    if (options.name) |name| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_NAME_STRING, name);
    if (!options.feature_clip_distance) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_FEATURE_CLIP_DISTANCE_BOOLEAN, false);
    if (!options.feature_depth_clamping) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_FEATURE_DEPTH_CLAMPING_BOOLEAN, false);
    if (!options.feature_indirect_draw_first_instance) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_FEATURE_INDIRECT_DRAW_FIRST_INSTANCE_BOOLEAN, false);
    if (!options.feature_anisotropy) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_FEATURE_ANISOTROPY_BOOLEAN, false);
    if (options.d3d12_allow_fewer_resource_slots) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_D3D12_ALLOW_FEWER_RESOURCE_SLOTS_BOOLEAN, true);
    if (!std.mem.eql(u8, options.d3d12_semantic_name, default_semantic_name)) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_D3D12_SEMANTIC_NAME_STRING, options.d3d12_semantic_name);
    if (options.d3d12_agility_sdk_version) |version| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_D3D12_AGILITY_SDK_VERSION_NUMBER, version);
    if (options.d3d12_agility_sdk_path) |path| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_D3D12_AGILITY_SDK_PATH_STRING, path);
    if (options.vulkan_require_hardware_acceleration) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_VULKAN_REQUIRE_HARDWARE_ACCELERATION_BOOLEAN, true);
    if (options.vulkan_options) |vulkan| try props.set(.SDL_PROP_GPU_DEVICE_CREATE_VULKAN_OPTIONS_POINTER, vulkan);
    if (options.metal_allow_macfamily1) try props.set(.SDL_PROP_GPU_DEVICE_CREATE_METAL_ALLOW_MACFAMILY1_BOOLEAN, true);
}
