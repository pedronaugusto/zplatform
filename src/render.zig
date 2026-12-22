//! The 2D renderer (`SDL_render.h`): textures and shapes drawn on the GPU
//! where there is one, in software where there is not.
//!
//! A renderer draws to a window (`createRenderer`, `createWindowAndRenderer`),
//! to a surface in memory (`createSoftwareRenderer`), or over the caller's
//! own GPU device (`createGpuRenderer`). It is a `*Renderer`, and its
//! textures are `*Texture`s, the pointers SDL hands out:
//!
//!     const renderer = try render.createRenderer(window, null);
//!     defer renderer.destroy();
//!     try renderer.setDrawColor(.{ .r = 0, .g = 0, .b = 0, .a = 255 });
//!     try renderer.clear();
//!     try renderer.renderTexture(sprite, null, .{ .x = 10, .y = 10, .w = 32, .h = 32 });
//!     try renderer.present();
//!
//! Ownership follows SDL's verbs: `destroy` ends a renderer and every
//! texture it made; `Texture.destroy` ends one texture; destroying a window
//! destroys its renderer. `readPixels` returns a new surface the caller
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
//!   make a new one. The renderer cannot draw again: destroy it, with its
//!   textures, and create a new one.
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
const gpu = @import("gpu.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const properties = @import("properties.zig");
const surface = @import("surface.zig");
const thread_class = @import("thread/class.zig");
const video = @import("video.zig");
const bounds = @import("render/bounds.zig");
const gpu_state = @import("render/gpu_state.zig");
const renderer = @import("render/renderer.zig");

const Error = err.Error;
const Properties = properties.Properties;
const Surface = surface.Surface;
const Window = video.Window;

/// A renderer.
pub const Renderer = renderer.Renderer;
/// A texture of a renderer.
pub const Texture = renderer.Texture;
/// What `createWindowAndRenderer` makes.
pub const WindowAndRenderer = renderer.WindowAndRenderer;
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
pub const TextureAccess = renderer.TextureAccess;
/// How geometry reads texture coordinates outside 0 to 1.
pub const TextureAddressMode = renderer.TextureAddressMode;
/// The address mode on each axis.
pub const AddressModes = renderer.AddressModes;
/// How a logical size is fitted to the output.
pub const LogicalPresentation = renderer.LogicalPresentation;
/// A logical size and its fit.
pub const Logical = renderer.Logical;
/// How `present` waits for the display.
pub const VSync = renderer.VSync;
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

/// The software renderer's name, for `createRenderer`.
pub const software_renderer: [:0]const u8 = c.render.SDL_SOFTWARE_RENDERER;
/// The GPU renderer's name, for `createRenderer`.
pub const gpu_renderer: [:0]const u8 = c.render.SDL_GPU_RENDERER;
/// The width and height in pixels of a glyph of the debug font.
pub const debug_text_font_character_size: c_int = c.render.SDL_DEBUG_TEXT_FONT_CHARACTER_SIZE;

/// The bytes `Texture.update` reads for a rectangle of `width` by `height`
/// pixels of `format` at `pitch` bytes per row (see `bounds.zig`).
pub const updateLen = bounds.updateLen;

/// The number of render drivers this build of SDL has. Safe on any thread.
pub fn getNumDrivers() c_int {
    return c.render.SDL_GetNumRenderDrivers();
}

/// The name of render driver `index`, from 0 to `getNumDrivers() - 1`, in
/// the order `createRenderer` tries them ("metal", "opengl", "gpu",
/// "software", ...), or null past the end. Safe on any thread.
///
/// The string is SDL's, and lives as long as the program.
pub fn getDriver(index: c_int) ?[:0]const u8 {
    return ownership.borrowed(c.render.SDL_GetRenderDriver(index));
}

/// A renderer for `window`, of the driver `name` names, or of the first
/// that works for null (`SDL_HINT_RENDER_DRIVER` can name a list). A
/// window has one renderer, and no surface beside it: a second fails.
/// Destroy it with `Renderer.destroy`, or let the window's end destroy it.
/// Fails for a driver that does not exist or cannot draw to the window; a
/// driver may recreate the window for its graphics API.
pub fn createRenderer(window: *Window, name: ?[:0]const u8) Error!*Renderer {
    thread_class.main();
    return Renderer.fromRaw(try err.nonNull(c.render.SDL_CreateRenderer(window.toRaw(), ownership.cString(name))));
}

/// A renderer from the `SDL_PROP_RENDERER_CREATE_*` properties of `props`,
/// set by name and typed at compile time: the window or surface, the
/// driver's name, the output colorspace, VSync, and an existing GPU or
/// Vulkan device to draw with. SDL reads `props` during the call only.
pub fn createRendererWithProperties(props: Properties) Error!*Renderer {
    thread_class.main();
    return Renderer.fromRaw(try err.nonNull(c.render.SDL_CreateRendererWithProperties(@backingInt(props))));
}

/// A software renderer that draws into `target`, which stays the caller's
/// and must outlive the renderer. Safe on any thread, as the creation;
/// the renderer's calls belong on the main thread, as every renderer's.
/// Destroy it with `Renderer.destroy`. `present` flushes the drawing into
/// the surface.
pub fn createSoftwareRenderer(target: *Surface) Error!*Renderer {
    return Renderer.fromRaw(try err.nonNull(c.render.SDL_CreateSoftwareRenderer(target.toRaw())));
}

/// A renderer over the GPU API: on `device`, or a device of SDL's own for
/// null; drawing
/// to `window`, or only to textures for null. With a device, call it on
/// the device's thread; with a window, on the main thread, which a window
/// belongs to (checked in safe builds). Destroy it with
/// `Renderer.destroy`; it does not destroy `device`. Fails where no GPU
/// backend works.
pub fn createGpuRenderer(device: ?*gpu.Device, window: ?*Window) Error!*Renderer {
    if (window != null) thread_class.main();
    return Renderer.fromRaw(try err.nonNull(c.render.SDL_CreateGPURenderer(mirror.cast(?*c.gpu.SDL_GPUDevice, device), if (window) |w| w.toRaw() else null)));
}

/// A window of `w` by `h` with `title` and `flags`, as `video.createWindow`
/// makes one, and its renderer, of the first driver that works. The window
/// is shown once its renderer exists, unless `flags` has `hidden`. Destroy
/// the renderer, then the window. On failure neither is left.
pub fn createWindowAndRenderer(title: [:0]const u8, w: c_int, h: c_int, flags: video.WindowFlags) Error!WindowAndRenderer {
    thread_class.main();
    var window: ?*c.video.SDL_Window = null;
    var created: ?*c.render.SDL_Renderer = null;
    try err.ok(c.render.SDL_CreateWindowAndRenderer(title, w, h, @backingInt(flags), &window, &created));
    return .{
        .window = Window.fromRaw(try err.nonNull(window)),
        .renderer = Renderer.fromRaw(try err.nonNull(created)),
    };
}

/// The renderer of `window`, or null when it has none. Safe on any thread.
///
/// This is a lookup, not a creation: whoever created the renderer
/// destroys it.
pub fn getRenderer(window: *Window) ?*Renderer {
    return Renderer.fromRawOptional(c.render.SDL_GetRenderer(window.toRaw()));
}
