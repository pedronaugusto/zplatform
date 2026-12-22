//! What the passes take: render targets with their load and store ops,
//! the viewport, bindings, transfer locations and regions, blits and the
//! indirect commands a buffer holds. Each struct is SDL's field for field,
//! so a pass hands SDL the caller's own struct or slice of them.

const c = @import("../c.zig");
const pixels = @import("../pixels.zig");
const surface = @import("../surface.zig");
const resource = @import("resource.zig");
const texture = @import("texture.zig");

const FColor = pixels.FColor;
const FlipMode = surface.FlipMode;
const Buffer = resource.Buffer;
const Filter = texture.Filter;
const Sampler = resource.Sampler;
const Texture = resource.Texture;
const TransferBuffer = resource.TransferBuffer;

/// What a pass does first with a target's contents, as SDL's
/// `SDL_GPULoadOp`.
pub const LoadOp = enum(c.gpu.SDL_GPULoadOp) {
    /// Keeps them.
    load = c.gpu.SDL_GPU_LOADOP_LOAD,
    /// Clears them to the clear value.
    clear = c.gpu.SDL_GPU_LOADOP_CLEAR,
    /// Leaves them undefined: the pass writes every texel it needs.
    dont_care = c.gpu.SDL_GPU_LOADOP_DONT_CARE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPULoadOp;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_LOADOP_";
};

/// What a render pass does last with a target's results, as SDL's
/// `SDL_GPUStoreOp`.
pub const StoreOp = enum(c.gpu.SDL_GPUStoreOp) {
    /// Keeps them.
    store = c.gpu.SDL_GPU_STOREOP_STORE,
    /// Leaves them undefined.
    dont_care = c.gpu.SDL_GPU_STOREOP_DONT_CARE,
    /// Resolves a multisample target into its resolve texture, leaving
    /// the target undefined.
    resolve = c.gpu.SDL_GPU_STOREOP_RESOLVE,
    /// Resolves, and keeps the multisample target.
    resolve_and_store = c.gpu.SDL_GPU_STOREOP_RESOLVE_AND_STORE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUStoreOp;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_STOREOP_";
};

/// The size of an index, as SDL's `SDL_GPUIndexElementSize`.
pub const IndexElementSize = enum(c.gpu.SDL_GPUIndexElementSize) {
    /// `u16` indices.
    @"16bit" = c.gpu.SDL_GPU_INDEXELEMENTSIZE_16BIT,
    /// `u32` indices.
    @"32bit" = c.gpu.SDL_GPU_INDEXELEMENTSIZE_32BIT,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gpu.SDL_GPUIndexElementSize;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GPU_INDEXELEMENTSIZE_";
};

/// The area of the target a render pass draws to, as SDL's
/// `SDL_GPUViewport`, in pixels from the top left, with its depth range.
pub const Viewport = extern struct {
    /// Its left edge.
    x: f32 = 0,
    /// Its top edge.
    y: f32 = 0,
    /// Its width.
    w: f32,
    /// Its height.
    h: f32,
    /// The depth that 0 maps to.
    min_depth: f32 = 0,
    /// The depth that 1 maps to.
    max_depth: f32 = 1,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUViewport;
};

/// A color target of a render pass, as SDL's `SDL_GPUColorTargetInfo`.
/// The default loads and stores the target's level 0, layer 0.
pub const ColorTargetInfo = extern struct {
    /// The texture drawn to: one made with `TextureUsage.color_target`, or
    /// a swapchain texture.
    texture: *Texture,
    /// Its mip level.
    mip_level: u32 = 0,
    /// Its layer, or the depth plane of a 3D texture.
    layer_or_depth_plane: u32 = 0,
    /// The color `LoadOp.clear` clears to.
    clear_color: FColor = .{ .r = 0, .g = 0, .b = 0, .a = 0 },
    /// What the pass does first.
    load_op: LoadOp = .load,
    /// What the pass does last.
    store_op: StoreOp = .store,
    /// The texture a resolve writes, for `StoreOp.resolve` and
    /// `resolve_and_store`.
    resolve_texture: ?*Texture = null,
    /// The resolve texture's mip level.
    resolve_mip_level: u32 = 0,
    /// The resolve texture's layer.
    resolve_layer: u32 = 0,
    /// Cycles the texture if it is in use, when `load_op` is not `load`:
    /// SDL then writes a fresh copy rather than waiting for the GPU.
    cycle: bool = false,
    /// Cycles the resolve texture likewise.
    cycle_resolve_texture: bool = false,
    /// SDL's padding.
    padding1: u8 = 0,
    /// SDL's padding.
    padding2: u8 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUColorTargetInfo;
};

/// The depth-stencil target of a render pass, as SDL's
/// `SDL_GPUDepthStencilTargetInfo`.
pub const DepthStencilTargetInfo = extern struct {
    /// The texture: one made with `TextureUsage.depth_stencil_target`.
    texture: *Texture,
    /// The depth `load_op = .clear` clears to.
    clear_depth: f32 = 1,
    /// What the pass does first with depth.
    load_op: LoadOp = .load,
    /// What the pass does last with depth.
    store_op: StoreOp = .store,
    /// What the pass does first with stencil.
    stencil_load_op: LoadOp = .load,
    /// What the pass does last with stencil.
    stencil_store_op: StoreOp = .store,
    /// Cycles the texture if it is in use, when no load op is `load`.
    cycle: bool = false,
    /// The stencil value `stencil_load_op = .clear` clears to.
    clear_stencil: u8 = 0,
    /// Its mip level.
    mip_level: u8 = 0,
    /// Its layer.
    layer: u8 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUDepthStencilTargetInfo;
};

/// A buffer bound at an offset, as SDL's `SDL_GPUBufferBinding`: a vertex
/// or index buffer of a render pass.
pub const BufferBinding = extern struct {
    /// The buffer, made with `BufferUsage.vertex` or `index` as bound.
    buffer: *Buffer,
    /// The byte it starts at.
    offset: u32 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUBufferBinding;
};

/// A texture and the sampler that samples it, as SDL's
/// `SDL_GPUTextureSamplerBinding`.
pub const TextureSamplerBinding = extern struct {
    /// The texture, made with `TextureUsage.sampler`.
    texture: *Texture,
    /// The sampler.
    sampler: *Sampler,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUTextureSamplerBinding;
};

/// A storage buffer a compute pass writes, as SDL's
/// `SDL_GPUStorageBufferReadWriteBinding`.
pub const StorageBufferReadWriteBinding = extern struct {
    /// The buffer, made with `BufferUsage.compute_storage_write`.
    buffer: *Buffer,
    /// Cycles it if it is in use.
    cycle: bool = false,
    /// SDL's padding.
    padding1: u8 = 0,
    /// SDL's padding.
    padding2: u8 = 0,
    /// SDL's padding.
    padding3: u8 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUStorageBufferReadWriteBinding;
};

/// A storage texture a compute pass writes, as SDL's
/// `SDL_GPUStorageTextureReadWriteBinding`.
pub const StorageTextureReadWriteBinding = extern struct {
    /// The texture, made with `TextureUsage.compute_storage_write` or
    /// `compute_storage_simultaneous_read_write`.
    texture: *Texture,
    /// Its mip level.
    mip_level: u32 = 0,
    /// Its layer.
    layer: u32 = 0,
    /// Cycles it if it is in use.
    cycle: bool = false,
    /// SDL's padding.
    padding1: u8 = 0,
    /// SDL's padding.
    padding2: u8 = 0,
    /// SDL's padding.
    padding3: u8 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUStorageTextureReadWriteBinding;
};

/// Image data in a transfer buffer, as SDL's `SDL_GPUTextureTransferInfo`.
///
/// For an upload, pack the rows tightly and leave `pixels_per_row` and
/// `rows_per_layer` 0. Metal ignores both, and on Direct3D 12 a row longer
/// than the region's can make SDL write past a buffer of its own; only
/// Vulkan takes padding. For a download, set both or neither: with one of
/// them 0, Metal drops the other.
pub const TextureTransferInfo = extern struct {
    /// The transfer buffer.
    transfer_buffer: *TransferBuffer,
    /// The byte the image starts at.
    offset: u32 = 0,
    /// Pixels from one row to the next, or 0 for the region's width.
    pixels_per_row: u32 = 0,
    /// Rows from one layer to the next, or 0 for the region's height.
    rows_per_layer: u32 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUTextureTransferInfo;
};

/// A place in a transfer buffer, as SDL's `SDL_GPUTransferBufferLocation`.
pub const TransferBufferLocation = extern struct {
    /// The transfer buffer.
    transfer_buffer: *TransferBuffer,
    /// The byte it starts at.
    offset: u32 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUTransferBufferLocation;
};

/// A texel of a texture, as SDL's `SDL_GPUTextureLocation`: where a copy
/// starts.
pub const TextureLocation = extern struct {
    /// The texture.
    texture: *Texture,
    /// Its mip level.
    mip_level: u32 = 0,
    /// Its layer.
    layer: u32 = 0,
    /// From the left.
    x: u32 = 0,
    /// From the top.
    y: u32 = 0,
    /// From the front.
    z: u32 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUTextureLocation;
};

/// A box of a texture, as SDL's `SDL_GPUTextureRegion`: what an upload
/// writes or a download reads.
pub const TextureRegion = extern struct {
    /// The texture.
    texture: *Texture,
    /// Its mip level.
    mip_level: u32 = 0,
    /// Its layer.
    layer: u32 = 0,
    /// From the left.
    x: u32 = 0,
    /// From the top.
    y: u32 = 0,
    /// From the front.
    z: u32 = 0,
    /// Its width.
    w: u32,
    /// Its height.
    h: u32,
    /// Its depth.
    d: u32 = 1,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUTextureRegion;
};

/// A rectangle of a texture for a blit, as SDL's `SDL_GPUBlitRegion`.
pub const BlitRegion = extern struct {
    /// The texture.
    texture: *Texture,
    /// Its mip level.
    mip_level: u32 = 0,
    /// Its layer, or the depth plane of a 3D texture.
    layer_or_depth_plane: u32 = 0,
    /// From the left.
    x: u32 = 0,
    /// From the top.
    y: u32 = 0,
    /// Its width.
    w: u32,
    /// Its height.
    h: u32,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUBlitRegion;
};

/// A place in a buffer, as SDL's `SDL_GPUBufferLocation`.
pub const BufferLocation = extern struct {
    /// The buffer.
    buffer: *Buffer,
    /// The byte it starts at.
    offset: u32 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUBufferLocation;
};

/// A range of a buffer, as SDL's `SDL_GPUBufferRegion`.
pub const BufferRegion = extern struct {
    /// The buffer.
    buffer: *Buffer,
    /// The byte it starts at.
    offset: u32 = 0,
    /// Its size in bytes.
    size: u32,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUBufferRegion;
};

/// A blit, as SDL's `SDL_GPUBlitInfo`: a region scaled into another,
/// flipped and filtered.
pub const BlitInfo = extern struct {
    /// What is read.
    source: BlitRegion,
    /// What is written.
    destination: BlitRegion,
    /// What the blit does first with the destination.
    load_op: LoadOp = .load,
    /// The color `load_op = .clear` clears to.
    clear_color: FColor = .{ .r = 0, .g = 0, .b = 0, .a = 0 },
    /// How the source is flipped.
    flip_mode: FlipMode = .none,
    /// How the source is filtered.
    filter: Filter = .nearest,
    /// Cycles the destination if it is in use.
    cycle: bool = false,
    /// SDL's padding.
    padding1: u8 = 0,
    /// SDL's padding.
    padding2: u8 = 0,
    /// SDL's padding.
    padding3: u8 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUBlitInfo;
};

/// One draw's arguments in a buffer, as SDL's
/// `SDL_GPUIndirectDrawCommand`, for `RenderPass.drawPrimitivesIndirect`.
pub const IndirectDrawCommand = extern struct {
    /// Vertices to draw.
    num_vertices: u32,
    /// Instances to draw.
    num_instances: u32 = 1,
    /// The first vertex.
    first_vertex: u32 = 0,
    /// The first instance's ID.
    first_instance: u32 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUIndirectDrawCommand;
};

/// One indexed draw's arguments in a buffer, as SDL's
/// `SDL_GPUIndexedIndirectDrawCommand`, for
/// `RenderPass.drawIndexedPrimitivesIndirect`.
pub const IndexedIndirectDrawCommand = extern struct {
    /// Indices to draw per instance.
    num_indices: u32,
    /// Instances to draw.
    num_instances: u32 = 1,
    /// The first index.
    first_index: u32 = 0,
    /// Added to each index before the vertex is read.
    vertex_offset: i32 = 0,
    /// The first instance's ID.
    first_instance: u32 = 0,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUIndexedIndirectDrawCommand;
};

/// One dispatch's arguments in a buffer, as SDL's
/// `SDL_GPUIndirectDispatchCommand`, for `ComputePass.dispatchIndirect`.
pub const IndirectDispatchCommand = extern struct {
    /// Workgroups on x.
    groupcount_x: u32,
    /// Workgroups on y.
    groupcount_y: u32 = 1,
    /// Workgroups on z.
    groupcount_z: u32 = 1,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gpu.SDL_GPUIndirectDispatchCommand;
};
