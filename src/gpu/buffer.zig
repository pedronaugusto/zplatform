//! Buffers and transfer buffers: what each is used for, and the create
//! infos of both, each SDL's struct field for field.

const c = @import("../c.zig");
const properties = @import("../properties.zig");
const texture = @import("texture.zig");

const Properties = properties.Properties;

/// What a buffer is used for, as SDL's `SDL_GPUBufferUsageFlags`. A
/// buffer may have several uses, but not be written by a compute shader
/// and read by a graphics stage at once.
pub const BufferUsage = packed struct(c.gpu.SDL_GPUBufferUsageFlags) {
    /// Vertices (`RenderPass.bindVertexBuffers`).
    vertex: bool = false,
    /// Indices (`RenderPass.bindIndexBuffer`).
    index: bool = false,
    /// Indirect draw or dispatch arguments.
    indirect: bool = false,
    /// Graphics shaders read it as storage.
    graphics_storage_read: bool = false,
    /// Compute shaders read it as storage.
    compute_storage_read: bool = false,
    /// Compute shaders write it as storage.
    compute_storage_write: bool = false,
    /// Bits SDL defines nothing for.
    reserved_6_31: u26 = 0,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.gpu.SDL_GPUBufferUsageFlags;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_GPU_BUFFERUSAGE_";
};

/// Which way a transfer buffer moves data, as SDL's
/// `SDL_GPUTransferBufferUsage`.
pub const TransferBufferUsage = enum(c.gpu.SDL_GPUTransferBufferUsage) {
    /// The CPU writes it, a copy pass uploads from it.
    upload = c.gpu.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD,
    /// A copy pass downloads into it, the CPU reads it.
    download = c.gpu.SDL_GPU_TRANSFERBUFFERUSAGE_DOWNLOAD,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUTransferBufferUsage;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_TRANSFERBUFFERUSAGE_";
};

/// A buffer to create, as SDL's `SDL_GPUBufferCreateInfo`, field for
/// field. `props` takes `SDL_PROP_GPU_BUFFER_CREATE_NAME_STRING`.
pub const BufferCreateInfo = extern struct {
    /// What it is used for.
    usage: BufferUsage,
    /// Its size in bytes.
    size: u32,
    /// Extensions, or none.
    props: Properties = texture.no_properties,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUBufferCreateInfo;
};

/// A transfer buffer to create, as SDL's
/// `SDL_GPUTransferBufferCreateInfo`, field for field. `props` takes
/// `SDL_PROP_GPU_TRANSFERBUFFER_CREATE_NAME_STRING`.
pub const TransferBufferCreateInfo = extern struct {
    /// Which way it moves data.
    usage: TransferBufferUsage,
    /// Its size in bytes: what `Device.mapTransferBuffer` may map of it.
    size: u32,
    /// Extensions, or none.
    props: Properties = texture.no_properties,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUTransferBufferCreateInfo;
};
