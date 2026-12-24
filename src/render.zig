//! The 2D renderer (`SDL_render.h`): textures and shapes drawn on the GPU
//! where there is one, in software where there is not.
//!
//! A renderer draws to a window (`createRenderer`, `createWindowAndRenderer`),
//! to a surface in memory (`createSoftwareRenderer`), or over the caller's
//! own GPU device (`createGpuRenderer`). It is a `*Renderer`, and its
//! textures are `*Texture`s, the pointers SDL hands out:
//!
//!     const renderer = try render.createRenderer(window, .{});
//!     defer renderer.destroy();
//!     try renderer.setDrawColor(.{ .r = 0, .g = 0, .b = 0, .a = 255 });
//!     try renderer.clear();
//!     try renderer.renderTexture(sprite, null, .{ .x = 10, .y = 10, .w = 32, .h = 32 });
//!     try renderer.present();
//!
//! Ownership follows SDL's verbs: `destroy` ends a renderer and every
//! texture it made; `Texture.destroy` ends one texture; destroying a window
//! ends its renderer's textures, and leaves the renderer to be destroyed
//! still. `readPixels` returns a new surface the caller
//! destroys. A locked texture's pixels last until `Lock.unlock`.
//!
//! Threads: SDL allows the renderer's calls only on the main thread, and
//! zplatform checks that in Debug and ReleaseSafe; the few queries SDL
//! allows anywhere say so, `createSoftwareRenderer` among them. A GPU
//! render state is bound to the thread that created its renderer, and
//! records and checks that thread itself (`GpuRenderState`).
//!
//! Recoverable states arrive as events, never as an error of a call here:
//!
//! - `SDL_EVENT_RENDER_TARGETS_RESET`: the contents of every texture with
//!   `.target` access are lost (the Direct3D 9 renderer sends it after
//!   resetting its device). The textures stay valid: draw into them again.
//! - `SDL_EVENT_RENDER_DEVICE_RESET`: the device was lost and SDL made a
//!   new one (Direct3D 11 and 12, Vulkan, Android), and every texture's
//!   contents are gone: create each texture again from its source, and
//!   draw the render targets again. The renderer stays.
//! - `SDL_EVENT_RENDER_DEVICE_LOST`: the device was lost and SDL could not
//!   make a new one. The renderer cannot draw again: destroy its GPU render
//!   states, then the renderer, with its textures, and create a new one.
//!
//! The events API reports them (`error.Recoverable` names them too).
//!
//! The binding allocates nothing. SDL queues drawing and runs it at
//! `present`, `readPixels`, a target change or a texture update, from
//! buffers it keeps and grows by doubling. Once a frame like the last has
//! run, a frame of `clear`, fills of up to 7 rectangles a call, texture
//! copies, unblended geometry and `present` allocates nothing on the
//! software renderer over a surface. What allocates on every frame:
//!
//! - `renderFillRects` with 8 or more rectangles, and from 4 on the
//!   renderers that fill with triangles (`Renderer.renderFillRects` says
//!   where);
//! - blended `renderGeometry` on the software renderer: a surface per
//!   triangle;
//! - `present` on a window whose video driver has no pixel size of its own
//!   (X11, KMSDRM, offscreen): two small blocks, freed again, as
//!   `video.Window.getSizeInPixels` allocates there;
//! - `GpuRenderState.setFragmentUniforms`, each call.
//!
//! `docs/design.md` §8 has the measurements and SDL's lines.

const c = @import("c.zig");
const err = @import("error.zig");
const ownership = @import("ownership.zig");
const PropertyGroup = @import("property_group.zig").PropertyGroup;
const surface = @import("surface.zig");
const thread_class = @import("thread/class.zig");
const video = @import("video.zig");
const video_creation = @import("video/options.zig");
const bounds = @import("render/bounds.zig");
const creation = @import("render/options.zig");
const gpu_state = @import("render/gpu_state.zig");
const renderer = @import("render/renderer.zig");

const Error = err.Error;
const Surface = surface.Surface;
const Window = video.Window;

/// A renderer.
pub const Renderer = renderer.Renderer;
/// A texture of a renderer.
pub const Texture = renderer.Texture;
/// What `createWindowAndRenderer` makes.
pub const WindowAndRenderer = renderer.WindowAndRenderer;
/// What `createRenderer` makes.
pub const RendererOptions = creation.RendererOptions;
/// What `createGpuRenderer` makes.
pub const GpuRendererOptions = creation.GpuRendererOptions;
/// What `Renderer.createTexture` makes.
pub const TextureOptions = creation.TextureOptions;
/// How `Renderer.renderTexture9Grid` cuts a texture.
pub const NineGrid = renderer.NineGrid;
/// A vertex of `Renderer.renderGeometry`: SDL's `SDL_Vertex`.
pub const Vertex = renderer.Vertex;
/// One attribute of `Renderer.renderGeometryRaw`'s vertices.
pub const Attribute = renderer.Attribute;
/// Positions or texture coordinates of `Renderer.renderGeometryRaw`.
pub const Points = renderer.Points;
/// Colors of `Renderer.renderGeometryRaw`.
pub const Colors = renderer.Colors;
/// The indices of `Renderer.renderGeometryRaw`.
pub const Indices = renderer.Indices;
/// How a texture is written.
pub const TextureAccess = creation.TextureAccess;
/// How geometry reads texture coordinates outside 0 to 1.
pub const TextureAddressMode = renderer.TextureAddressMode;
/// The address mode on each axis.
pub const AddressModes = renderer.AddressModes;
/// How a logical size is fitted to the output.
pub const LogicalPresentation = renderer.LogicalPresentation;
/// A logical size and its fit.
pub const Logical = renderer.Logical;
/// How `present` waits for the display.
pub const VSync = creation.VSync;
/// A size in floats.
pub const FSize = renderer.FSize;
/// A color with no alpha, in floats.
pub const FRgb = renderer.FRgb;
/// A scale on each axis.
pub const Scale = renderer.Scale;
/// The largest text `Renderer.renderDebugTextFormat` draws whole.
pub const max_debug_text_len = renderer.max_debug_text_len;
/// A GPU renderer's custom fragment shader state.
pub const GpuRenderState = gpu_state.GpuRenderState;
/// What a GPU render state holds.
pub const GpuRenderStateCreateInfo = gpu_state.CreateInfo;

/// The software renderer's name, for `RendererOptions.name`.
pub const software_renderer: [:0]const u8 = c.render.SDL_SOFTWARE_RENDERER;
/// The GPU renderer's name, for `RendererOptions.name`.
pub const gpu_renderer: [:0]const u8 = c.render.SDL_GPU_RENDERER;
/// The width and height in pixels of a glyph of the debug font.
pub const debug_text_font_character_size: c_int = c.render.SDL_DEBUG_TEXT_FONT_CHARACTER_SIZE;

/// The bytes `Texture.update` reads for a rectangle of `width` by `height`
/// pixels of `format` at `pitch` bytes per row (see `bounds.zig`).
pub const updateLen = bounds.updateLen;

/// The number of render drivers this build of SDL has. Safe on any thread.
pub fn getNumDrivers() usize {
    return ownership.fromCount(c.render.SDL_GetNumRenderDrivers());
}

/// The name of render driver `index`, from 0 to `getNumDrivers() - 1`, in
/// the order `createRenderer` tries them ("metal", "opengl", "gpu",
/// "software", ...), or null past the end. Safe on any thread.
///
/// The string is SDL's, and lives as long as the program.
pub fn getDriver(index: usize) ?[:0]const u8 {
    return ownership.borrowed(c.render.SDL_GetRenderDriver(ownership.toIndex(index)));
}

/// A renderer for `window`:
///
///     const renderer = try render.createRenderer(window, .{ .vsync = @fromBackingInt(1) });
///
/// A window has one renderer, and no surface beside it: a second fails.
/// Destroy it with `Renderer.destroy`, before the window or after it.
/// SDL reads `options` during the call only. Fails for a driver that does
/// not exist or cannot draw to the window; a driver may recreate the window
/// for its graphics API.
pub fn createRenderer(window: *Window, options: RendererOptions) Error!*Renderer {
    thread_class.main();
    const group: PropertyGroup = try .init(options.props);
    defer group.deinit();
    try creation.writeRenderer(group.props, window, options);
    return Renderer.fromRaw(try err.nonNull(c.render.SDL_CreateRendererWithProperties(@backingInt(group.props))));
}

/// A software renderer that draws into `target`, which stays the caller's
/// and must outlive the renderer. Safe on any thread, as the creation;
/// the renderer's calls belong on the main thread, as every renderer's.
/// Destroy it with `Renderer.destroy`. `present` flushes the drawing into
/// the surface.
///
/// Leave RLE (`Surface.setRle`) off `target` while the renderer lives. A blit
/// from it would encode it, and SDL draws points and lines without locking it,
/// through a pointer that is then null (UPSTREAM.md).
pub fn createSoftwareRenderer(target: *Surface) Error!*Renderer {
    return Renderer.fromRaw(try err.nonNull(c.render.SDL_CreateSoftwareRenderer(target.toRaw())));
}

/// A renderer over the GPU API, on the caller's device or one SDL makes, for
/// a window or for textures alone:
///
///     const renderer = try render.createGpuRenderer(.{ .device = device, .window = window });
///
/// Call it on the main thread, with a device created there. SDL demands that
/// for a window alone, and only that is checked, in safe builds. But the
/// renderer acquires a command buffer as it is made, which belongs to the
/// thread that made it, and every call that draws with the renderer or
/// destroys it belongs on the main thread. A call on another thread must not
/// overlap the creation or the end of any renderer or device.
///
/// Destroy it with `Renderer.destroy`, which leaves the caller's device
/// alone. SDL reads `options` during the call only. Fails where no GPU
/// backend works.
pub fn createGpuRenderer(options: GpuRendererOptions) Error!*Renderer {
    const group: PropertyGroup = try .init(options.props);
    defer group.deinit();
    try creation.writeGpuRenderer(group.props, options);
    // SDL tags the properties call for the main thread, and its own
    // SDL_CreateGPURenderer, which makes the same call, only with a window.
    if (group.props.has(c.render.SDL_PROP_RENDERER_CREATE_WINDOW_POINTER)) thread_class.main();
    return Renderer.fromRaw(try err.nonNull(c.render.SDL_CreateRendererWithProperties(@backingInt(group.props))));
}

/// A window, as `video.createWindow` makes one, and its renderer, as
/// `createRenderer` does:
///
///     const made = try render.createWindowAndRenderer(.{ .title = "Game", .width = 1280, .height = 720 }, .{});
///     defer made.window.destroy();
///     defer made.renderer.destroy();
///
/// The window is hidden until its renderer exists, so that a driver that
/// recreates it does not make it flash, and then shown unless
/// `window_options` asked for a hidden one. That shows a native window that
/// `props` wraps too, which `video.createWindow` leaves as it was. Destroy the renderer, then the
/// window. On failure neither is left, and for `error.SdlFailed` `lastError` has
/// the message of the call that failed.
pub fn createWindowAndRenderer(window_options: video.WindowOptions, renderer_options: RendererOptions) (Error || err.InvalidUtf8)!WindowAndRenderer {
    thread_class.main();
    // Hidden by its property, which SDL adds to the flags, so that the flags
    // the caller gave, in the field or in `props`, stay as they are.
    const group: PropertyGroup = try .init(window_options.props);
    defer group.deinit();
    try group.props.set(.SDL_PROP_WINDOW_CREATE_HIDDEN_BOOLEAN, true);
    var hidden_options = window_options;
    hidden_options.props = group.props;

    const window = try video.createWindow(hidden_options);
    const made = createRenderer(window, renderer_options) catch |failure| {
        abandon(window, null);
        return failure;
    };
    if (!video_creation.opensHidden(window_options)) window.show() catch |failure| {
        abandon(window, made);
        return failure;
    };
    return .{ .window = window, .renderer = made };
}

/// Destroys what `createWindowAndRenderer` made before it failed. SDL may
/// set its message on the way, so the failed call's is put back.
fn abandon(window: *Window, made: ?*Renderer) void {
    var buffer: [err.max_error_len]u8 = undefined;
    const message = err.copyLastError(&buffer);
    if (made) |existing| existing.destroy();
    window.destroy();
    err.setError("{s}", .{message});
}

/// The renderer of `window`, or null when it has none. Safe on any thread.
///
/// This is a lookup, not a creation: whoever created the renderer
/// destroys it.
pub fn getRenderer(window: *Window) ?*Renderer {
    return Renderer.fromRawOptional(c.render.SDL_GetRenderer(window.toRaw()));
}
