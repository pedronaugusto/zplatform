//! What `render.createRenderer`, `render.createGpuRenderer` and
//! `Renderer.createTexture` take, and how it becomes the
//! `SDL_PROP_RENDERER_CREATE_*` and `SDL_PROP_TEXTURE_CREATE_*` properties
//! SDL reads. `render` re-exports the types; the functions here are its own.
//!
//! A field is written only where it differs from its default, which is what
//! SDL does for a property that is not there. So a field that is set wins
//! over the caller's property of the same name, and one that is left alone
//! does not hide it.

const c = @import("../c.zig");
const err = @import("../error.zig");
const gpu = @import("../gpu.zig");
const pixels = @import("../pixels.zig");
const properties = @import("../properties.zig");
const video = @import("../video.zig");

const Error = err.Error;
const Properties = properties.Properties;
const Colorspace = pixels.Colorspace;
const Window = video.Window;

/// How a texture is written, as `SDL_TextureAccess`.
pub const TextureAccess = enum(c.render.SDL_TextureAccess) {
    /// Rarely: by `Texture.update`.
    static = c.render.SDL_TEXTUREACCESS_STATIC,
    /// Often: by `Texture.lock` as well, which SDL keeps a copy in memory
    /// for.
    streaming = c.render.SDL_TEXTUREACCESS_STREAMING,
    /// By drawing into it, as a render target (`Renderer.setTarget`).
    target = c.render.SDL_TEXTUREACCESS_TARGET,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.render.SDL_TextureAccess;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_TEXTUREACCESS_";
};

/// How `present` waits for the display: `disabled`, `adaptive`, or every
/// Nth refresh for a positive N (`@fromBackingInt(n)`; 1 is every refresh).
pub const VSync = enum(c_int) {
    /// Present at once.
    disabled = c.render.SDL_RENDERER_VSYNC_DISABLED,
    /// Wait for a refresh unless late for it.
    adaptive = c.render.SDL_RENDERER_VSYNC_ADAPTIVE,
    _,

    /// SDL's type, which this one mirrors: the `int` SDL takes, whose named
    /// values are `SDL_RENDERER_VSYNC_*`.
    pub const Raw = c_int;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_RENDERER_VSYNC_";
};

/// What `createRenderer` makes for a window.
pub const RendererOptions = struct {
    /// The driver's name, or a list of names separated by commas to try in
    /// order. Null tries those `SDL_HINT_RENDER_DRIVER` lists, or each
    /// driver in SDL's order when the hint is unset.
    name: ?[:0]const u8 = null,
    /// How `present` waits for the display. The hint `SDL_HINT_RENDER_VSYNC`
    /// overrides it. Creation does not fail for a mode the renderer cannot
    /// do: `Renderer.getVSync` says which it has, but for the software
    /// renderer on a window, which may wait and say `disabled`.
    vsync: VSync = .disabled,
    /// The colorspace of the output. `srgb_linear` draws in linear space and
    /// can show HDR. Creation fails where the driver does not support it.
    output_colorspace: Colorspace = .srgb,
    /// Further `SDL_PROP_RENDERER_CREATE_*` properties, for what has no
    /// field: the Vulkan instance, device and surface to share. They are
    /// read during the call only and never written. A field that is set wins
    /// over the property of its name. A pointer with a cleanup is left out.
    props: ?Properties = null,
};

/// What `createGpuRenderer` makes.
pub const GpuRendererOptions = struct {
    /// The device to draw with, which stays the caller's and must outlive
    /// the renderer. Null has SDL make one, which ends with the renderer.
    device: ?*gpu.Device = null,
    /// The window to draw to, or null to draw only to textures.
    window: ?*Window = null,
    /// The formats the program's own fragment shaders come in
    /// (`Renderer.createGpuRenderState`): SDL makes a device that takes one
    /// of them. SDL knows `spirv`, `dxil` and `msl` here, and the other flags
    /// do nothing. With none of the three it takes any device its own shaders
    /// run on. It does nothing with `device`, which has its formats already.
    shader_formats: gpu.ShaderFormat = .{},
    /// How `present` waits for the display, as `RendererOptions.vsync`.
    vsync: VSync = .disabled,
    /// The colorspace of the output: `srgb` or `srgb_linear`. Creation fails
    /// for any other.
    output_colorspace: Colorspace = .srgb,
    /// Further properties, as `RendererOptions.props` takes them. The
    /// `SDL_PROP_GPU_DEVICE_CREATE_*` ones shape the device SDL makes.
    props: ?Properties = null,
};

/// What `Renderer.createTexture` makes. The width and height have no
/// default.
pub const TextureOptions = struct {
    /// The pixel format. Null is the renderer's first texture format.
    format: ?pixels.Format = null,
    /// How it is written.
    access: TextureAccess = .static,
    /// The width in pixels, 1 or more.
    width: c_int,
    /// The height in pixels, 1 or more.
    height: c_int,
    /// The colorspace of its pixels. Null is the format's own: `srgb_linear`
    /// for floats, `hdr10` for 10 bits a channel, a YUV colorspace for YUV,
    /// `srgb` for the rest.
    colorspace: ?Colorspace = null,
    /// The palette of an indexed format, of which the texture takes a
    /// reference of its own: the caller still destroys its palette. Another
    /// format ignores it.
    palette: ?*pixels.Palette = null,
    /// The value of diffuse white in an HDR10 or floating point texture.
    /// Null is the colorspace's own.
    sdr_white_point: ?f32 = null,
    /// The largest value in an HDR10 or floating point texture, as a multiple
    /// of `sdr_white_point`. With one, SDL scales what is brighter than the
    /// display can show; null is the colorspace's own.
    hdr_headroom: ?f32 = null,
    /// Further `SDL_PROP_TEXTURE_CREATE_*` properties, for what has no field:
    /// a texture the backend already holds to wrap (a Metal pixel buffer, a
    /// Direct3D, OpenGL, Vulkan or GPU texture). They are read during the
    /// call only and never written. A field that is set wins over the
    /// property of its name. A pointer with a cleanup is left out.
    props: ?Properties = null,
};

/// Writes `options`, but for its `props`, and `window` into `props`.
pub fn writeRenderer(props: Properties, window: *Window, options: RendererOptions) Error!void {
    try props.set(.SDL_PROP_RENDERER_CREATE_WINDOW_POINTER, window.toRaw());
    if (options.name) |name| try props.set(.SDL_PROP_RENDERER_CREATE_NAME_STRING, name);
    try writeOutput(props, options.vsync, options.output_colorspace);
}

/// Writes `options`, but for its `props`, and the GPU renderer's name into
/// `props`.
pub fn writeGpuRenderer(props: Properties, options: GpuRendererOptions) Error!void {
    try props.set(.SDL_PROP_RENDERER_CREATE_NAME_STRING, c.render.SDL_GPU_RENDERER);
    // With a surface SDL makes a software renderer, whatever the name says.
    try props.clear(c.render.SDL_PROP_RENDERER_CREATE_SURFACE_POINTER);
    if (options.device) |device| try props.set(.SDL_PROP_RENDERER_CREATE_GPU_DEVICE_POINTER, device.toRaw());
    if (options.window) |window| try props.set(.SDL_PROP_RENDERER_CREATE_WINDOW_POINTER, window.toRaw());
    if (options.shader_formats.spirv) try props.set(.SDL_PROP_RENDERER_CREATE_GPU_SHADERS_SPIRV_BOOLEAN, true);
    if (options.shader_formats.dxil) try props.set(.SDL_PROP_RENDERER_CREATE_GPU_SHADERS_DXIL_BOOLEAN, true);
    if (options.shader_formats.msl) try props.set(.SDL_PROP_RENDERER_CREATE_GPU_SHADERS_MSL_BOOLEAN, true);
    try writeOutput(props, options.vsync, options.output_colorspace);
}

fn writeOutput(props: Properties, vsync: VSync, output_colorspace: Colorspace) Error!void {
    if (vsync != .disabled) try props.set(.SDL_PROP_RENDERER_CREATE_PRESENT_VSYNC_NUMBER, @backingInt(vsync));
    if (output_colorspace != .srgb) try props.set(.SDL_PROP_RENDERER_CREATE_OUTPUT_COLORSPACE_NUMBER, @backingInt(output_colorspace));
}

/// Writes `options`, but for its `props`, into `props`.
pub fn writeTexture(props: Properties, options: TextureOptions) Error!void {
    if (options.format) |format| try props.set(.SDL_PROP_TEXTURE_CREATE_FORMAT_NUMBER, @backingInt(format));
    if (options.access != .static) try props.set(.SDL_PROP_TEXTURE_CREATE_ACCESS_NUMBER, @backingInt(options.access));
    try props.set(.SDL_PROP_TEXTURE_CREATE_WIDTH_NUMBER, options.width);
    try props.set(.SDL_PROP_TEXTURE_CREATE_HEIGHT_NUMBER, options.height);
    if (options.colorspace) |colorspace| try props.set(.SDL_PROP_TEXTURE_CREATE_COLORSPACE_NUMBER, @backingInt(colorspace));
    if (options.palette) |palette| try props.set(.SDL_PROP_TEXTURE_CREATE_PALETTE_POINTER, palette.toRaw());
    if (options.sdr_white_point) |white| try props.set(.SDL_PROP_TEXTURE_CREATE_SDR_WHITE_POINT_FLOAT, white);
    if (options.hdr_headroom) |headroom| try props.set(.SDL_PROP_TEXTURE_CREATE_HDR_HEADROOM_FLOAT, headroom);
}
