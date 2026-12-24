//! Shaders and pipelines: shader stages and formats, the vertex input
//! layout, the rasterizer, multisample, depth-stencil and blend state, and
//! the create infos of shaders and of graphics and compute pipelines. Each
//! enum and flag word mirrors SDL's type, and each struct is SDL's field
//! for field, so `Device.createGraphicsPipeline` hands SDL the caller's
//! own struct with every list in it.
//!
//! A list inside a create info is SDL's pointer and count; the
//! constructors that take slices (`VertexInputState.init`,
//! `GraphicsPipelineTargetInfo.init`) fill both from one slice. SDL reads
//! the lists during the create call only.

const aegis = @import("aegis");
const c = @import("../c.zig");
const err = @import("../error.zig");
const properties = @import("../properties.zig");
const command = @import("command.zig");
const resource = @import("resource.zig");
const texture = @import("texture.zig");

const Properties = properties.Properties;
const Shader = resource.Shader;
const TextureFormat = texture.TextureFormat;
const SampleCount = texture.SampleCount;
const CompareOp = texture.CompareOp;

/// The stage a shader runs in, as SDL's `SDL_GPUShaderStage`.
pub const ShaderStage = enum(c.gpu.SDL_GPUShaderStage) {
    /// Once per vertex.
    vertex = c.gpu.SDL_GPU_SHADERSTAGE_VERTEX,
    /// Once per fragment.
    fragment = c.gpu.SDL_GPU_SHADERSTAGE_FRAGMENT,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUShaderStage;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_SHADERSTAGE_";
};

/// Shader code formats, as SDL's `SDL_GPUShaderFormat` bits: what a device
/// takes (`Device.getShaderFormats`, several bits) and what one shader is
/// (`ShaderCreateInfo.format`, one bit). SDL compiles none of them from
/// another; each backend takes its own.
///
/// SDL's `SDL_GPU_SHADERFORMAT_INVALID` is no bit: it is the empty set,
/// `.{}`.
pub const ShaderFormat = packed struct(c.gpu.SDL_GPUShaderFormat) {
    /// A format a private backend defines (consoles).
    private: bool = false,
    /// SPIR-V, for Vulkan.
    spirv: bool = false,
    /// DXBC (shader model 5.1), for Direct3D 12.
    dxbc: bool = false,
    /// DXIL (shader model 6.0), for Direct3D 12.
    dxil: bool = false,
    /// Metal Shading Language source, for Metal.
    msl: bool = false,
    /// A compiled Metal library, for Metal.
    metallib: bool = false,
    /// Bits SDL defines nothing for.
    reserved_6_31: u26 = 0,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.gpu.SDL_GPUShaderFormat;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_GPU_SHADERFORMAT_";
    /// SDL's constants with the prefix and no flag here: the empty set.
    pub const raw_omitted = .{"SDL_GPU_SHADERFORMAT_INVALID"};
};

/// The size and type of one vertex attribute, as SDL's
/// `SDL_GPUVertexElementFormat`. `invalid` is SDL's zero.
pub const VertexElementFormat = enum(c.gpu.SDL_GPUVertexElementFormat) {
    invalid = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_INVALID,
    int = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_INT,
    int2 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_INT2,
    int3 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_INT3,
    int4 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_INT4,
    uint = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_UINT,
    uint2 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_UINT2,
    uint3 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_UINT3,
    uint4 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_UINT4,
    float = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT,
    float2 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2,
    float3 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3,
    float4 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT4,
    byte2 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_BYTE2,
    byte4 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_BYTE4,
    ubyte2 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_UBYTE2,
    ubyte4 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_UBYTE4,
    byte2_norm = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_BYTE2_NORM,
    byte4_norm = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_BYTE4_NORM,
    ubyte2_norm = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_UBYTE2_NORM,
    ubyte4_norm = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_UBYTE4_NORM,
    short2 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_SHORT2,
    short4 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_SHORT4,
    ushort2 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_USHORT2,
    ushort4 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_USHORT4,
    short2_norm = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_SHORT2_NORM,
    short4_norm = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_SHORT4_NORM,
    ushort2_norm = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_USHORT2_NORM,
    ushort4_norm = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_USHORT4_NORM,
    half2 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_HALF2,
    half4 = c.gpu.SDL_GPU_VERTEXELEMENTFORMAT_HALF4,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUVertexElementFormat;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_VERTEXELEMENTFORMAT_";
};

/// Whether a vertex buffer advances per vertex or per instance, as SDL's
/// `SDL_GPUVertexInputRate`.
pub const VertexInputRate = enum(c.gpu.SDL_GPUVertexInputRate) {
    /// By the vertex index.
    vertex = c.gpu.SDL_GPU_VERTEXINPUTRATE_VERTEX,
    /// By the instance index.
    instance = c.gpu.SDL_GPU_VERTEXINPUTRATE_INSTANCE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUVertexInputRate;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_VERTEXINPUTRATE_";
};

/// How vertices form primitives, as SDL's `SDL_GPUPrimitiveType`. A point
/// list needs a point size from the vertex shader, and D3D12 draws every
/// point at size 1.
pub const PrimitiveType = enum(c.gpu.SDL_GPUPrimitiveType) {
    /// Separate triangles.
    trianglelist = c.gpu.SDL_GPU_PRIMITIVETYPE_TRIANGLELIST,
    /// Connected triangles.
    trianglestrip = c.gpu.SDL_GPU_PRIMITIVETYPE_TRIANGLESTRIP,
    /// Separate lines.
    linelist = c.gpu.SDL_GPU_PRIMITIVETYPE_LINELIST,
    /// Connected lines.
    linestrip = c.gpu.SDL_GPU_PRIMITIVETYPE_LINESTRIP,
    /// Separate points.
    pointlist = c.gpu.SDL_GPU_PRIMITIVETYPE_POINTLIST,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUPrimitiveType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_PRIMITIVETYPE_";
};

/// Whether polygons are filled or drawn as lines, as SDL's
/// `SDL_GPUFillMode`.
pub const FillMode = enum(c.gpu.SDL_GPUFillMode) {
    /// Filled.
    fill = c.gpu.SDL_GPU_FILLMODE_FILL,
    /// Their edges.
    line = c.gpu.SDL_GPU_FILLMODE_LINE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUFillMode;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_FILLMODE_";
};

/// Which triangles are culled, as SDL's `SDL_GPUCullMode`.
pub const CullMode = enum(c.gpu.SDL_GPUCullMode) {
    /// None.
    none = c.gpu.SDL_GPU_CULLMODE_NONE,
    /// Those facing the viewer.
    front = c.gpu.SDL_GPU_CULLMODE_FRONT,
    /// Those facing away.
    back = c.gpu.SDL_GPU_CULLMODE_BACK,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUCullMode;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_CULLMODE_";
};

/// The winding of a front-facing triangle, as SDL's `SDL_GPUFrontFace`.
pub const FrontFace = enum(c.gpu.SDL_GPUFrontFace) {
    /// Counter-clockwise.
    counter_clockwise = c.gpu.SDL_GPU_FRONTFACE_COUNTER_CLOCKWISE,
    /// Clockwise.
    clockwise = c.gpu.SDL_GPU_FRONTFACE_CLOCKWISE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUFrontFace;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_FRONTFACE_";
};

/// What the stencil test does to the stencil value, as SDL's
/// `SDL_GPUStencilOp`. `invalid` is SDL's zero, for a test that is off.
pub const StencilOp = enum(c.gpu.SDL_GPUStencilOp) {
    invalid = c.gpu.SDL_GPU_STENCILOP_INVALID,
    keep = c.gpu.SDL_GPU_STENCILOP_KEEP,
    zero = c.gpu.SDL_GPU_STENCILOP_ZERO,
    replace = c.gpu.SDL_GPU_STENCILOP_REPLACE,
    increment_and_clamp = c.gpu.SDL_GPU_STENCILOP_INCREMENT_AND_CLAMP,
    decrement_and_clamp = c.gpu.SDL_GPU_STENCILOP_DECREMENT_AND_CLAMP,
    invert = c.gpu.SDL_GPU_STENCILOP_INVERT,
    increment_and_wrap = c.gpu.SDL_GPU_STENCILOP_INCREMENT_AND_WRAP,
    decrement_and_wrap = c.gpu.SDL_GPU_STENCILOP_DECREMENT_AND_WRAP,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUStencilOp;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_STENCILOP_";
};

/// How a blend combines source and destination, as SDL's
/// `SDL_GPUBlendOp`. `invalid` is SDL's zero, for blending that is off.
pub const BlendOp = enum(c.gpu.SDL_GPUBlendOp) {
    invalid = c.gpu.SDL_GPU_BLENDOP_INVALID,
    add = c.gpu.SDL_GPU_BLENDOP_ADD,
    subtract = c.gpu.SDL_GPU_BLENDOP_SUBTRACT,
    reverse_subtract = c.gpu.SDL_GPU_BLENDOP_REVERSE_SUBTRACT,
    min = c.gpu.SDL_GPU_BLENDOP_MIN,
    max = c.gpu.SDL_GPU_BLENDOP_MAX,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUBlendOp;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_BLENDOP_";
};

/// What a blend multiplies a value by, as SDL's `SDL_GPUBlendFactor`.
/// `invalid` is SDL's zero, for blending that is off.
pub const BlendFactor = enum(c.gpu.SDL_GPUBlendFactor) {
    invalid = c.gpu.SDL_GPU_BLENDFACTOR_INVALID,
    zero = c.gpu.SDL_GPU_BLENDFACTOR_ZERO,
    one = c.gpu.SDL_GPU_BLENDFACTOR_ONE,
    src_color = c.gpu.SDL_GPU_BLENDFACTOR_SRC_COLOR,
    one_minus_src_color = c.gpu.SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_COLOR,
    dst_color = c.gpu.SDL_GPU_BLENDFACTOR_DST_COLOR,
    one_minus_dst_color = c.gpu.SDL_GPU_BLENDFACTOR_ONE_MINUS_DST_COLOR,
    src_alpha = c.gpu.SDL_GPU_BLENDFACTOR_SRC_ALPHA,
    one_minus_src_alpha = c.gpu.SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA,
    dst_alpha = c.gpu.SDL_GPU_BLENDFACTOR_DST_ALPHA,
    one_minus_dst_alpha = c.gpu.SDL_GPU_BLENDFACTOR_ONE_MINUS_DST_ALPHA,
    constant_color = c.gpu.SDL_GPU_BLENDFACTOR_CONSTANT_COLOR,
    one_minus_constant_color = c.gpu.SDL_GPU_BLENDFACTOR_ONE_MINUS_CONSTANT_COLOR,
    src_alpha_saturate = c.gpu.SDL_GPU_BLENDFACTOR_SRC_ALPHA_SATURATE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUBlendFactor;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_BLENDFACTOR_";
};

/// The color channels a draw writes, as SDL's
/// `SDL_GPUColorComponentFlags`.
pub const ColorComponents = packed struct(c.gpu.SDL_GPUColorComponentFlags) {
    /// Red.
    r: bool = false,
    /// Green.
    g: bool = false,
    /// Blue.
    b: bool = false,
    /// Alpha.
    a: bool = false,
    /// Bits SDL defines nothing for.
    reserved_4_7: u4 = 0,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.gpu.SDL_GPUColorComponentFlags;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_GPU_COLORCOMPONENT_";
};

/// A shader to create, as SDL's `SDL_GPUShaderCreateInfo`, field for
/// field. `code` and `code_size` are the code's bytes (MSL as source text,
/// the rest as binaries), which SDL reads during the create call only.
/// The counts must match the shader's own resources, and none may be past
/// the stage's slots (`gpu.uniform_buffers_per_stage` and the rest); how each
/// backend numbers them is in `SDL_CreateGPUShader`'s documentation
/// (`SDL_gpu.h`).
///
/// `props` takes `SDL_PROP_GPU_SHADER_CREATE_NAME_STRING`.
pub const ShaderCreateInfo = extern struct {
    /// The code's size in bytes.
    code_size: usize,
    /// The code.
    code: ?[*]const u8,
    /// The entry point's name, in UTF-8. Null is `main` on Vulkan and `main0`
    /// on Metal. Direct3D 12's code has its own.
    entrypoint: ?[*:0]const u8,
    /// The code's format: one flag.
    format: ShaderFormat,
    /// The stage it runs in.
    stage: ShaderStage,
    /// The texture-sampler pairs it samples.
    num_samplers: u32 = 0,
    /// The storage textures it reads.
    num_storage_textures: u32 = 0,
    /// The storage buffers it reads.
    num_storage_buffers: u32 = 0,
    /// The uniform buffers it reads.
    num_uniform_buffers: u32 = 0,
    /// Extensions, or none.
    props: Properties = texture.no_properties,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUShaderCreateInfo;
};

/// One vertex buffer of a pipeline's input, as SDL's
/// `SDL_GPUVertexBufferDescription`.
pub const VertexBufferDescription = extern struct {
    /// The binding slot it is bound to, below `gpu.vertex_buffer_slots`.
    slot: u32,
    /// The bytes from one element to the next.
    pitch: u32,
    /// Per vertex or per instance.
    input_rate: VertexInputRate = .vertex,
    /// Reserved by SDL: 0.
    instance_step_rate: u32 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUVertexBufferDescription;
};

/// One vertex attribute of a pipeline's input, as SDL's
/// `SDL_GPUVertexAttribute`.
pub const VertexAttribute = extern struct {
    /// The shader's input location.
    location: u32,
    /// The slot of the vertex buffer it is read from. Direct3D 12 takes it
    /// as an index into the pipeline's list of buffers too, so list them by
    /// slot, from 0.
    buffer_slot: u32,
    /// Its size and type.
    format: VertexElementFormat,
    /// Its offset in bytes within an element.
    offset: u32,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUVertexAttribute;
};

/// A pipeline's vertex input layout, as SDL's `SDL_GPUVertexInputState`:
/// two lists as pointers and counts. `init` fills them from slices; the
/// default has no vertex buffer, for a shader that makes its vertices.
pub const VertexInputState = extern struct {
    /// The vertex buffers.
    vertex_buffer_descriptions: ?[*]const VertexBufferDescription = null,
    /// How many.
    num_vertex_buffers: u32 = 0,
    /// The attributes.
    vertex_attributes: ?[*]const VertexAttribute = null,
    /// How many.
    num_vertex_attributes: u32 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUVertexInputState;

    /// The layout of `buffers` and `attributes`, which it points at: both
    /// must outlive the create call. Fails with `error.TooLong` for more
    /// buffers than `gpu.vertex_buffer_slots`, or more attributes than
    /// `gpu.vertex_attribute_slots`.
    pub fn init(buffers: []const VertexBufferDescription, attributes: []const VertexAttribute) err.TooLong!VertexInputState {
        if (buffers.len > command.vertex_buffer_slots or attributes.len > command.vertex_attribute_slots) return error.TooLong;
        return .{
            .vertex_buffer_descriptions = buffers.ptr,
            .num_vertex_buffers = aegis.int.cast(u32, buffers.len) catch return error.TooLong,
            .vertex_attributes = attributes.ptr,
            .num_vertex_attributes = aegis.int.cast(u32, attributes.len) catch return error.TooLong,
        };
    }
};

/// Whether the buffer slot of each of `attributes`, as an index into
/// `buffers`, gives the input rate of the buffer in that slot: Direct3D 12
/// looks for the rate there (`SDL_gpu_d3d12.c:3169`).
pub fn slotsIndexBuffers(buffers: []const VertexBufferDescription, attributes: []const VertexAttribute) bool {
    for (attributes) |attribute| {
        if (attribute.buffer_slot >= buffers.len) return false;
        const read = buffers[attribute.buffer_slot].input_rate;
        for (buffers) |buffer| {
            if (buffer.slot == attribute.buffer_slot and buffer.input_rate != read) return false;
        }
    }
    return true;
}

/// One face's stencil test, as SDL's `SDL_GPUStencilOpState`.
pub const StencilOpState = extern struct {
    /// What a sample that fails the stencil test does.
    fail_op: StencilOp = .invalid,
    /// What a sample that passes both tests does.
    pass_op: StencilOp = .invalid,
    /// What a sample that passes the stencil test and fails the depth test
    /// does.
    depth_fail_op: StencilOp = .invalid,
    /// The stencil test.
    compare_op: CompareOp = .invalid,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUStencilOpState;
};

/// A color target's blending, as SDL's `SDL_GPUColorTargetBlendState`.
/// The default blends nothing and writes every channel.
pub const ColorTargetBlendState = extern struct {
    /// What the source color is multiplied by.
    src_color_blendfactor: BlendFactor = .invalid,
    /// What the destination color is multiplied by.
    dst_color_blendfactor: BlendFactor = .invalid,
    /// How the two colors combine.
    color_blend_op: BlendOp = .invalid,
    /// What the source alpha is multiplied by.
    src_alpha_blendfactor: BlendFactor = .invalid,
    /// What the destination alpha is multiplied by.
    dst_alpha_blendfactor: BlendFactor = .invalid,
    /// How the two alphas combine.
    alpha_blend_op: BlendOp = .invalid,
    /// The channels written, when `enable_color_write_mask` is true.
    color_write_mask: ColorComponents = .{},
    /// Blending on.
    enable_blend: bool = false,
    /// `color_write_mask` on; off writes every channel.
    enable_color_write_mask: bool = false,
    /// SDL's padding.
    padding1: u8 = 0,
    /// SDL's padding.
    padding2: u8 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUColorTargetBlendState;
};

/// How a pipeline rasterizes, as SDL's `SDL_GPURasterizerState`. The
/// default is C's zero: filled, nothing culled, counter-clockwise front
/// faces, no depth bias, and depth clamped rather than clipped.
pub const RasterizerState = extern struct {
    /// Filled or lines.
    fill_mode: FillMode = .fill,
    /// Which faces are culled.
    cull_mode: CullMode = .none,
    /// The winding of a front face.
    front_face: FrontFace = .counter_clockwise,
    /// The constant depth added to each fragment.
    depth_bias_constant_factor: f32 = 0,
    /// The largest depth bias.
    depth_bias_clamp: f32 = 0,
    /// The depth bias per unit of slope.
    depth_bias_slope_factor: f32 = 0,
    /// Depth bias on.
    enable_depth_bias: bool = false,
    /// Depth clip on; off clamps depth instead.
    enable_depth_clip: bool = false,
    /// SDL's padding.
    padding1: u8 = 0,
    /// SDL's padding.
    padding2: u8 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPURasterizerState;
};

/// A pipeline's multisampling, as SDL's `SDL_GPUMultisampleState`.
pub const MultisampleState = extern struct {
    /// Samples per pixel, as its targets'.
    sample_count: SampleCount = .@"1",
    /// Reserved by SDL: 0.
    sample_mask: u32 = 0,
    /// Reserved by SDL: false.
    enable_mask: bool = false,
    /// Alpha to coverage on.
    enable_alpha_to_coverage: bool = false,
    /// SDL's padding.
    padding2: u8 = 0,
    /// SDL's padding.
    padding3: u8 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUMultisampleState;
};

/// A pipeline's depth and stencil tests, as SDL's
/// `SDL_GPUDepthStencilState`. The default tests nothing.
pub const DepthStencilState = extern struct {
    /// The depth test.
    compare_op: CompareOp = .invalid,
    /// The stencil test of back faces.
    back_stencil_state: StencilOpState = .{},
    /// The stencil test of front faces.
    front_stencil_state: StencilOpState = .{},
    /// The stencil bits the test reads.
    compare_mask: u8 = 0,
    /// The stencil bits the test writes.
    write_mask: u8 = 0,
    /// The depth test on.
    enable_depth_test: bool = false,
    /// Depth writes on; never with the depth test off.
    enable_depth_write: bool = false,
    /// The stencil test on.
    enable_stencil_test: bool = false,
    /// SDL's padding.
    padding1: u8 = 0,
    /// SDL's padding.
    padding2: u8 = 0,
    /// SDL's padding.
    padding3: u8 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUDepthStencilState;
};

/// One color target of a pipeline, as SDL's
/// `SDL_GPUColorTargetDescription`.
pub const ColorTargetDescription = extern struct {
    /// The target texture's format.
    format: TextureFormat,
    /// Its blending.
    blend_state: ColorTargetBlendState = .{},

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUColorTargetDescription;
};

/// The targets a pipeline draws to, as SDL's
/// `SDL_GPUGraphicsPipelineTargetInfo`: a list as a pointer and a count,
/// and the depth target's format. `init` fills it from a slice.
pub const GraphicsPipelineTargetInfo = extern struct {
    /// The color targets.
    color_target_descriptions: ?[*]const ColorTargetDescription = null,
    /// How many.
    num_color_targets: u32 = 0,
    /// The depth-stencil target's format, read when
    /// `has_depth_stencil_target` is true.
    depth_stencil_format: TextureFormat = .invalid,
    /// A depth-stencil target.
    has_depth_stencil_target: bool = false,
    /// SDL's padding.
    padding1: u8 = 0,
    /// SDL's padding.
    padding2: u8 = 0,
    /// SDL's padding.
    padding3: u8 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUGraphicsPipelineTargetInfo;

    /// The targets `colors`, which it points at and which must outlive the
    /// create call, and a depth-stencil target of `depth_stencil` or none
    /// for null. Fails with `error.TooLong` for more colors than
    /// `gpu.color_target_slots`.
    pub fn init(colors: []const ColorTargetDescription, depth_stencil: ?TextureFormat) err.TooLong!GraphicsPipelineTargetInfo {
        if (colors.len > command.color_target_slots) return error.TooLong;
        return .{
            .color_target_descriptions = colors.ptr,
            .num_color_targets = aegis.int.cast(u32, colors.len) catch return error.TooLong,
            .depth_stencil_format = depth_stencil orelse .invalid,
            .has_depth_stencil_target = depth_stencil != null,
        };
    }
};

/// A graphics pipeline to create, as SDL's
/// `SDL_GPUGraphicsPipelineCreateInfo`, field for field: both shaders and
/// every fixed-function state. `props` takes
/// `SDL_PROP_GPU_GRAPHICSPIPELINE_CREATE_NAME_STRING`.
pub const GraphicsPipelineCreateInfo = extern struct {
    /// The vertex shader.
    vertex_shader: *Shader,
    /// The fragment shader.
    fragment_shader: *Shader,
    /// The vertex layout.
    vertex_input_state: VertexInputState = .{},
    /// How vertices form primitives.
    primitive_type: PrimitiveType = .trianglelist,
    /// Rasterization.
    rasterizer_state: RasterizerState = .{},
    /// Multisampling.
    multisample_state: MultisampleState = .{},
    /// The depth and stencil tests.
    depth_stencil_state: DepthStencilState = .{},
    /// The targets' formats and blending.
    target_info: GraphicsPipelineTargetInfo,
    /// Extensions, or none.
    props: Properties = texture.no_properties,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUGraphicsPipelineCreateInfo;
};

/// A compute pipeline to create, as SDL's
/// `SDL_GPUComputePipelineCreateInfo`, field for field: the shader's code
/// and its resources. `code` and `code_size` are the code's bytes, which
/// SDL reads during the create call only; the thread counts must match the
/// shader's. `props` takes
/// `SDL_PROP_GPU_COMPUTEPIPELINE_CREATE_NAME_STRING`.
pub const ComputePipelineCreateInfo = extern struct {
    /// The code's size in bytes.
    code_size: usize,
    /// The code.
    code: ?[*]const u8,
    /// The entry point's name, in UTF-8. SPIR-V needs one. Null is `main0` on
    /// Metal, and Direct3D 12's code has its own.
    entrypoint: ?[*:0]const u8,
    /// The code's format: one flag.
    format: ShaderFormat,
    /// The texture-sampler pairs it samples.
    num_samplers: u32 = 0,
    /// The storage textures it only reads.
    num_readonly_storage_textures: u32 = 0,
    /// The storage buffers it only reads.
    num_readonly_storage_buffers: u32 = 0,
    /// The storage textures it writes.
    num_readwrite_storage_textures: u32 = 0,
    /// The storage buffers it writes.
    num_readwrite_storage_buffers: u32 = 0,
    /// The uniform buffers it reads.
    num_uniform_buffers: u32 = 0,
    /// Threads per workgroup on x.
    threadcount_x: u32 = 1,
    /// Threads per workgroup on y.
    threadcount_y: u32 = 1,
    /// Threads per workgroup on z.
    threadcount_z: u32 = 1,
    /// Extensions, or none.
    props: Properties = texture.no_properties,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUComputePipelineCreateInfo;
};
