//! Textures and samplers: the texture formats, the texture's kind, usage
//! and sample count, how a sampler filters and addresses, and the create
//! infos of both. Each enum and flag word mirrors SDL's type value for
//! value (bit for bit), and each create info is SDL's struct field for
//! field, so `Device.createTexture` hands SDL the caller's own struct.
//!
//! The format helpers are SDL's pure functions: any thread, no device.

const c = @import("../c.zig");
const pixels = @import("../pixels.zig");
const properties = @import("../properties.zig");

const PixelFormat = pixels.PixelFormat;
const Properties = properties.Properties;

/// No properties: SDL's 0, which every create info takes by default.
pub const no_properties: Properties = @fromBackingInt(0);

/// A texture's format, as SDL's `SDL_GPUTextureFormat`. Field `foo` is
/// SDL's `SDL_GPU_TEXTUREFORMAT_FOO`; the ASTC block sizes keep SDL's
/// lower-case `x` (`astc_4x4_unorm` is `SDL_GPU_TEXTUREFORMAT_ASTC_4x4_UNORM`).
///
/// SDL guarantees some formats on every backend for some uses
/// (`SDL_gpu.h`, before the enum); ask `Device.textureSupportsFormat` for
/// the rest. `invalid` is SDL's "no format": the depth format of a pipeline
/// with no depth target, and what SDL's lookups return for none, which the
/// wrappers here report as null or an error.
pub const TextureFormat = enum(c.gpu.SDL_GPUTextureFormat) {
    invalid = c.gpu.SDL_GPU_TEXTUREFORMAT_INVALID,
    a8_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_A8_UNORM,
    r8_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R8_UNORM,
    r8g8_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R8G8_UNORM,
    r8g8b8a8_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM,
    r16_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R16_UNORM,
    r16g16_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R16G16_UNORM,
    r16g16b16a16_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R16G16B16A16_UNORM,
    r10g10b10a2_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R10G10B10A2_UNORM,
    b5g6r5_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_B5G6R5_UNORM,
    b5g5r5a1_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_B5G5R5A1_UNORM,
    b4g4r4a4_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_B4G4R4A4_UNORM,
    b8g8r8a8_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_B8G8R8A8_UNORM,
    bc1_rgba_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_BC1_RGBA_UNORM,
    bc2_rgba_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_BC2_RGBA_UNORM,
    bc3_rgba_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_BC3_RGBA_UNORM,
    bc4_r_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_BC4_R_UNORM,
    bc5_rg_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_BC5_RG_UNORM,
    bc7_rgba_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_BC7_RGBA_UNORM,
    bc6h_rgb_float = c.gpu.SDL_GPU_TEXTUREFORMAT_BC6H_RGB_FLOAT,
    bc6h_rgb_ufloat = c.gpu.SDL_GPU_TEXTUREFORMAT_BC6H_RGB_UFLOAT,
    r8_snorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R8_SNORM,
    r8g8_snorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R8G8_SNORM,
    r8g8b8a8_snorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_SNORM,
    r16_snorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R16_SNORM,
    r16g16_snorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R16G16_SNORM,
    r16g16b16a16_snorm = c.gpu.SDL_GPU_TEXTUREFORMAT_R16G16B16A16_SNORM,
    r16_float = c.gpu.SDL_GPU_TEXTUREFORMAT_R16_FLOAT,
    r16g16_float = c.gpu.SDL_GPU_TEXTUREFORMAT_R16G16_FLOAT,
    r16g16b16a16_float = c.gpu.SDL_GPU_TEXTUREFORMAT_R16G16B16A16_FLOAT,
    r32_float = c.gpu.SDL_GPU_TEXTUREFORMAT_R32_FLOAT,
    r32g32_float = c.gpu.SDL_GPU_TEXTUREFORMAT_R32G32_FLOAT,
    r32g32b32a32_float = c.gpu.SDL_GPU_TEXTUREFORMAT_R32G32B32A32_FLOAT,
    r11g11b10_ufloat = c.gpu.SDL_GPU_TEXTUREFORMAT_R11G11B10_UFLOAT,
    r8_uint = c.gpu.SDL_GPU_TEXTUREFORMAT_R8_UINT,
    r8g8_uint = c.gpu.SDL_GPU_TEXTUREFORMAT_R8G8_UINT,
    r8g8b8a8_uint = c.gpu.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UINT,
    r16_uint = c.gpu.SDL_GPU_TEXTUREFORMAT_R16_UINT,
    r16g16_uint = c.gpu.SDL_GPU_TEXTUREFORMAT_R16G16_UINT,
    r16g16b16a16_uint = c.gpu.SDL_GPU_TEXTUREFORMAT_R16G16B16A16_UINT,
    r32_uint = c.gpu.SDL_GPU_TEXTUREFORMAT_R32_UINT,
    r32g32_uint = c.gpu.SDL_GPU_TEXTUREFORMAT_R32G32_UINT,
    r32g32b32a32_uint = c.gpu.SDL_GPU_TEXTUREFORMAT_R32G32B32A32_UINT,
    r8_int = c.gpu.SDL_GPU_TEXTUREFORMAT_R8_INT,
    r8g8_int = c.gpu.SDL_GPU_TEXTUREFORMAT_R8G8_INT,
    r8g8b8a8_int = c.gpu.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_INT,
    r16_int = c.gpu.SDL_GPU_TEXTUREFORMAT_R16_INT,
    r16g16_int = c.gpu.SDL_GPU_TEXTUREFORMAT_R16G16_INT,
    r16g16b16a16_int = c.gpu.SDL_GPU_TEXTUREFORMAT_R16G16B16A16_INT,
    r32_int = c.gpu.SDL_GPU_TEXTUREFORMAT_R32_INT,
    r32g32_int = c.gpu.SDL_GPU_TEXTUREFORMAT_R32G32_INT,
    r32g32b32a32_int = c.gpu.SDL_GPU_TEXTUREFORMAT_R32G32B32A32_INT,
    r8g8b8a8_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM_SRGB,
    b8g8r8a8_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_B8G8R8A8_UNORM_SRGB,
    bc1_rgba_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_BC1_RGBA_UNORM_SRGB,
    bc2_rgba_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_BC2_RGBA_UNORM_SRGB,
    bc3_rgba_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_BC3_RGBA_UNORM_SRGB,
    bc7_rgba_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_BC7_RGBA_UNORM_SRGB,
    d16_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_D16_UNORM,
    d24_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_D24_UNORM,
    d32_float = c.gpu.SDL_GPU_TEXTUREFORMAT_D32_FLOAT,
    d24_unorm_s8_uint = c.gpu.SDL_GPU_TEXTUREFORMAT_D24_UNORM_S8_UINT,
    d32_float_s8_uint = c.gpu.SDL_GPU_TEXTUREFORMAT_D32_FLOAT_S8_UINT,
    astc_4x4_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_4x4_UNORM,
    astc_5x4_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_5x4_UNORM,
    astc_5x5_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_5x5_UNORM,
    astc_6x5_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_6x5_UNORM,
    astc_6x6_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_6x6_UNORM,
    astc_8x5_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_8x5_UNORM,
    astc_8x6_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_8x6_UNORM,
    astc_8x8_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_8x8_UNORM,
    astc_10x5_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_10x5_UNORM,
    astc_10x6_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_10x6_UNORM,
    astc_10x8_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_10x8_UNORM,
    astc_10x10_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_10x10_UNORM,
    astc_12x10_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_12x10_UNORM,
    astc_12x12_unorm = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_12x12_UNORM,
    astc_4x4_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_4x4_UNORM_SRGB,
    astc_5x4_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_5x4_UNORM_SRGB,
    astc_5x5_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_5x5_UNORM_SRGB,
    astc_6x5_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_6x5_UNORM_SRGB,
    astc_6x6_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_6x6_UNORM_SRGB,
    astc_8x5_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_8x5_UNORM_SRGB,
    astc_8x6_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_8x6_UNORM_SRGB,
    astc_8x8_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_8x8_UNORM_SRGB,
    astc_10x5_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_10x5_UNORM_SRGB,
    astc_10x6_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_10x6_UNORM_SRGB,
    astc_10x8_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_10x8_UNORM_SRGB,
    astc_10x10_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_10x10_UNORM_SRGB,
    astc_12x10_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_12x10_UNORM_SRGB,
    astc_12x12_unorm_srgb = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_12x12_UNORM_SRGB,
    astc_4x4_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_4x4_FLOAT,
    astc_5x4_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_5x4_FLOAT,
    astc_5x5_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_5x5_FLOAT,
    astc_6x5_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_6x5_FLOAT,
    astc_6x6_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_6x6_FLOAT,
    astc_8x5_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_8x5_FLOAT,
    astc_8x6_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_8x6_FLOAT,
    astc_8x8_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_8x8_FLOAT,
    astc_10x5_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_10x5_FLOAT,
    astc_10x6_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_10x6_FLOAT,
    astc_10x8_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_10x8_FLOAT,
    astc_10x10_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_10x10_FLOAT,
    astc_12x10_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_12x10_FLOAT,
    astc_12x12_float = c.gpu.SDL_GPU_TEXTUREFORMAT_ASTC_12x12_FLOAT,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUTextureFormat;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_TEXTUREFORMAT_";

    /// The size in bytes of one texel block: a texel of an uncompressed
    /// format, a 4x4 (or ASTC's) block of a compressed one. SDL's release
    /// assertion fires for `invalid`. Safe on any thread.
    pub fn texelBlockSize(self: TextureFormat) u32 {
        return c.gpu.SDL_GPUTextureFormatTexelBlockSize(@backingInt(self));
    }

    /// The bytes an image of this format takes: `width` by `height` texels
    /// (whole blocks, rounded up) times `depth_or_layer_count`. SDL computes
    /// it in `Uint32`, which wraps past 4 GiB with no error. Safe on any
    /// thread.
    pub fn calculateSize(self: TextureFormat, width: u32, height: u32, depth_or_layer_count: u32) u32 {
        return c.gpu.SDL_CalculateGPUTextureFormatSize(@backingInt(self), width, height, depth_or_layer_count);
    }

    /// The pixel format with this format's layout, or null where there is
    /// none (the compressed, depth and most float formats). Safe on any
    /// thread.
    pub fn toPixelFormat(self: TextureFormat) ?PixelFormat {
        const format: PixelFormat = @fromBackingInt(c.gpu.SDL_GetPixelFormatFromGPUTextureFormat(@backingInt(self)));
        return if (format == .unknown) null else format;
    }

    /// The texture format with `format`'s layout, or null where there is
    /// none. Safe on any thread.
    pub fn fromPixelFormat(format: PixelFormat) ?TextureFormat {
        const found: TextureFormat = @fromBackingInt(c.gpu.SDL_GetGPUTextureFormatFromPixelFormat(@backingInt(format)));
        return if (found == .invalid) null else found;
    }

    /// Whether the format is block-compressed (BC or ASTC), as SDL's own
    /// `IsCompressedFormat` (`src/gpu/SDL_sysgpu.h:453`) decides. Uploads
    /// and copies of one go by whole blocks.
    pub fn isCompressed(self: TextureFormat) bool {
        const value = @backingInt(self);
        return (value >= @backingInt(TextureFormat.bc1_rgba_unorm) and value <= @backingInt(TextureFormat.bc6h_rgb_ufloat)) or
            (value >= @backingInt(TextureFormat.bc1_rgba_unorm_srgb) and value <= @backingInt(TextureFormat.bc7_rgba_unorm_srgb)) or
            (value >= @backingInt(TextureFormat.astc_4x4_unorm) and value <= @backingInt(TextureFormat.astc_12x12_float));
    }
};

/// A comparison, as SDL's `SDL_GPUCompareOp`: a sampler's compare and the
/// depth and stencil tests. `invalid` is SDL's zero, for a test that is
/// off.
pub const CompareOp = enum(c.gpu.SDL_GPUCompareOp) {
    /// No comparison: the zero of a test that is off.
    invalid = c.gpu.SDL_GPU_COMPAREOP_INVALID,
    /// Never passes.
    never = c.gpu.SDL_GPU_COMPAREOP_NEVER,
    /// Passes when the new value is less than the old.
    less = c.gpu.SDL_GPU_COMPAREOP_LESS,
    /// Passes when they are equal.
    equal = c.gpu.SDL_GPU_COMPAREOP_EQUAL,
    /// Passes when the new value is less than or equal to the old.
    less_or_equal = c.gpu.SDL_GPU_COMPAREOP_LESS_OR_EQUAL,
    /// Passes when the new value is greater than the old.
    greater = c.gpu.SDL_GPU_COMPAREOP_GREATER,
    /// Passes when they differ.
    not_equal = c.gpu.SDL_GPU_COMPAREOP_NOT_EQUAL,
    /// Passes when the new value is greater than or equal to the old.
    greater_or_equal = c.gpu.SDL_GPU_COMPAREOP_GREATER_OR_EQUAL,
    /// Always passes.
    always = c.gpu.SDL_GPU_COMPAREOP_ALWAYS,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUCompareOp;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_COMPAREOP_";
};

/// A texture's dimensionality, as SDL's `SDL_GPUTextureType`.
pub const TextureType = enum(c.gpu.SDL_GPUTextureType) {
    /// A 2D image.
    @"2d" = c.gpu.SDL_GPU_TEXTURETYPE_2D,
    /// An array of 2D images: `layer_count_or_depth` is the layer count.
    @"2d_array" = c.gpu.SDL_GPU_TEXTURETYPE_2D_ARRAY,
    /// A 3D image: `layer_count_or_depth` is the depth.
    @"3d" = c.gpu.SDL_GPU_TEXTURETYPE_3D,
    /// A cube: six square faces, in `CubeMapFace` order.
    cube = c.gpu.SDL_GPU_TEXTURETYPE_CUBE,
    /// An array of cubes: six layers per cube.
    cube_array = c.gpu.SDL_GPU_TEXTURETYPE_CUBE_ARRAY,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUTextureType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_TEXTURETYPE_";
};

/// What a texture is used for, as SDL's `SDL_GPUTextureUsageFlags`: at
/// least one flag. `sampler` with a `*_storage_read` flag is invalid.
pub const TextureUsage = packed struct(c.gpu.SDL_GPUTextureUsageFlags) {
    /// Shaders sample it.
    sampler: bool = false,
    /// A render pass draws to it.
    color_target: bool = false,
    /// A render pass's depth and stencil target.
    depth_stencil_target: bool = false,
    /// Graphics shaders read it as storage.
    graphics_storage_read: bool = false,
    /// Compute shaders read it as storage.
    compute_storage_read: bool = false,
    /// Compute shaders write it as storage.
    compute_storage_write: bool = false,
    /// A compute shader reads and writes it in one dispatch; not the same
    /// as `compute_storage_read` and `compute_storage_write` together.
    compute_storage_simultaneous_read_write: bool = false,
    /// Bits SDL defines nothing for.
    reserved_7_31: u25 = 0,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.gpu.SDL_GPUTextureUsageFlags;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_GPU_TEXTUREUSAGE_";
};

/// Samples per texel of a render target, as SDL's `SDL_GPUSampleCount`.
/// Ask `Device.textureSupportsSampleCount` first: SDL does not lower a
/// count the device lacks.
pub const SampleCount = enum(c.gpu.SDL_GPUSampleCount) {
    /// One sample: no multisampling.
    @"1" = c.gpu.SDL_GPU_SAMPLECOUNT_1,
    /// Two samples.
    @"2" = c.gpu.SDL_GPU_SAMPLECOUNT_2,
    /// Four samples.
    @"4" = c.gpu.SDL_GPU_SAMPLECOUNT_4,
    /// Eight samples.
    @"8" = c.gpu.SDL_GPU_SAMPLECOUNT_8,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUSampleCount;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_SAMPLECOUNT_";
};

/// A face of a cube texture, as SDL's `SDL_GPUCubeMapFace`: its layer
/// index within the cube.
pub const CubeMapFace = enum(c.gpu.SDL_GPUCubeMapFace) {
    positivex = c.gpu.SDL_GPU_CUBEMAPFACE_POSITIVEX,
    negativex = c.gpu.SDL_GPU_CUBEMAPFACE_NEGATIVEX,
    positivey = c.gpu.SDL_GPU_CUBEMAPFACE_POSITIVEY,
    negativey = c.gpu.SDL_GPU_CUBEMAPFACE_NEGATIVEY,
    positivez = c.gpu.SDL_GPU_CUBEMAPFACE_POSITIVEZ,
    negativez = c.gpu.SDL_GPU_CUBEMAPFACE_NEGATIVEZ,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUCubeMapFace;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_CUBEMAPFACE_";
};

/// How a sampler or a blit filters, as SDL's `SDL_GPUFilter`.
pub const Filter = enum(c.gpu.SDL_GPUFilter) {
    /// The nearest texel.
    nearest = c.gpu.SDL_GPU_FILTER_NEAREST,
    /// The texels around, blended.
    linear = c.gpu.SDL_GPU_FILTER_LINEAR,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUFilter;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_FILTER_";
};

/// How a sampler picks between mip levels, as SDL's
/// `SDL_GPUSamplerMipmapMode`.
pub const SamplerMipmapMode = enum(c.gpu.SDL_GPUSamplerMipmapMode) {
    /// The nearest level.
    nearest = c.gpu.SDL_GPU_SAMPLERMIPMAPMODE_NEAREST,
    /// The two nearest levels, blended.
    linear = c.gpu.SDL_GPU_SAMPLERMIPMAPMODE_LINEAR,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUSamplerMipmapMode;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_SAMPLERMIPMAPMODE_";
};

/// What a sampler reads for a coordinate outside 0 to 1, as SDL's
/// `SDL_GPUSamplerAddressMode`.
pub const SamplerAddressMode = enum(c.gpu.SDL_GPUSamplerAddressMode) {
    /// The texture again.
    repeat = c.gpu.SDL_GPU_SAMPLERADDRESSMODE_REPEAT,
    /// The texture again, mirrored every other time.
    mirrored_repeat = c.gpu.SDL_GPU_SAMPLERADDRESSMODE_MIRRORED_REPEAT,
    /// The texel at the edge.
    clamp_to_edge = c.gpu.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUSamplerAddressMode;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_SAMPLERADDRESSMODE_";
};

/// A texture to create, as SDL's `SDL_GPUTextureCreateInfo`, field for
/// field: `Device.createTexture` hands SDL this struct. The defaults are a
/// single-level 2D texture with no multisampling.
///
/// `props` takes `SDL_PROP_GPU_TEXTURE_CREATE_NAME_STRING` (a name for
/// debugging tools) and the D3D12 clear values
/// (`SDL_PROP_GPU_TEXTURE_CREATE_D3D12_CLEAR_*`).
pub const TextureCreateInfo = extern struct {
    /// Its dimensionality.
    type: TextureType = .@"2d",
    /// Its format.
    format: TextureFormat,
    /// What it is used for.
    usage: TextureUsage,
    /// Its width in texels.
    width: u32,
    /// Its height in texels.
    height: u32,
    /// The layer count of an array texture, the depth of a 3D one, 6 for a
    /// cube.
    layer_count_or_depth: u32 = 1,
    /// Its mip levels.
    num_levels: u32 = 1,
    /// Samples per texel, for a render target.
    sample_count: SampleCount = .@"1",
    /// Extensions, or none.
    props: Properties = no_properties,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUTextureCreateInfo;
};

/// A sampler to create, as SDL's `SDL_GPUSamplerCreateInfo`, field for
/// field. The defaults are nearest filtering and repeat addressing, with no
/// anisotropy and no compare.
///
/// `props` takes `SDL_PROP_GPU_SAMPLER_CREATE_NAME_STRING`.
pub const SamplerCreateInfo = extern struct {
    /// The filter when the texture is shrunk.
    min_filter: Filter = .nearest,
    /// The filter when the texture is enlarged.
    mag_filter: Filter = .nearest,
    /// How it picks between mip levels.
    mipmap_mode: SamplerMipmapMode = .nearest,
    /// U outside 0 to 1.
    address_mode_u: SamplerAddressMode = .repeat,
    /// V outside 0 to 1.
    address_mode_v: SamplerAddressMode = .repeat,
    /// W outside 0 to 1.
    address_mode_w: SamplerAddressMode = .repeat,
    /// Added to the computed mip level.
    mip_lod_bias: f32 = 0,
    /// The anisotropy clamp, read when `enable_anisotropy` is true.
    max_anisotropy: f32 = 0,
    /// The comparison applied to what it fetches, when `enable_compare` is
    /// true.
    compare_op: CompareOp = .invalid,
    /// The lowest mip level it reads.
    min_lod: f32 = 0,
    /// The highest mip level it reads.
    max_lod: f32 = 0,
    /// Anisotropic filtering.
    enable_anisotropy: bool = false,
    /// Comparison against a reference value.
    enable_compare: bool = false,
    /// SDL's padding.
    padding1: u8 = 0,
    /// SDL's padding.
    padding2: u8 = 0,
    /// Extensions, or none.
    props: Properties = no_properties,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUSamplerCreateInfo;
};
