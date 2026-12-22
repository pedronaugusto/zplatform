//! SDL_render.h, SDL 3.4.22.
const SDL_BlendMode = @import("blendmode.zig").SDL_BlendMode;
const SDL_Event = @import("events.zig").SDL_Event;
const SDL_GPUBuffer = @import("gpu.zig").SDL_GPUBuffer;
const SDL_GPUDevice = @import("gpu.zig").SDL_GPUDevice;
const SDL_GPUShader = @import("gpu.zig").SDL_GPUShader;
const SDL_GPUTexture = @import("gpu.zig").SDL_GPUTexture;
const SDL_GPUTextureSamplerBinding = @import("gpu.zig").SDL_GPUTextureSamplerBinding;
const SDL_FColor = @import("pixels.zig").SDL_FColor;
const SDL_Palette = @import("pixels.zig").SDL_Palette;
const SDL_PixelFormat = @import("pixels.zig").SDL_PixelFormat;
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;
const SDL_FPoint = @import("rect.zig").SDL_FPoint;
const SDL_FRect = @import("rect.zig").SDL_FRect;
const SDL_Rect = @import("rect.zig").SDL_Rect;
const SDL_FlipMode = @import("surface.zig").SDL_FlipMode;
const SDL_ScaleMode = @import("surface.zig").SDL_ScaleMode;
const SDL_Surface = @import("surface.zig").SDL_Surface;
const SDL_Window = @import("video.zig").SDL_Window;
const SDL_WindowFlags = @import("video.zig").SDL_WindowFlags;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_SOFTWARE_RENDERER = "software";
pub const SDL_GPU_RENDERER = "gpu";

pub const SDL_Vertex = extern struct {
    position: SDL_FPoint,
    color: SDL_FColor,
    tex_coord: SDL_FPoint,
};

pub const SDL_TextureAccess = CEnum;
pub const SDL_TEXTUREACCESS_STATIC: SDL_TextureAccess = 0;
pub const SDL_TEXTUREACCESS_STREAMING: SDL_TextureAccess = 1;
pub const SDL_TEXTUREACCESS_TARGET: SDL_TextureAccess = 2;

pub const SDL_TextureAddressMode = c_int;
pub const SDL_TEXTURE_ADDRESS_INVALID: SDL_TextureAddressMode = -1;
pub const SDL_TEXTURE_ADDRESS_AUTO: SDL_TextureAddressMode = 0;
pub const SDL_TEXTURE_ADDRESS_CLAMP: SDL_TextureAddressMode = 1;
pub const SDL_TEXTURE_ADDRESS_WRAP: SDL_TextureAddressMode = 2;

pub const SDL_RendererLogicalPresentation = CEnum;
pub const SDL_LOGICAL_PRESENTATION_DISABLED: SDL_RendererLogicalPresentation = 0;
pub const SDL_LOGICAL_PRESENTATION_STRETCH: SDL_RendererLogicalPresentation = 1;
pub const SDL_LOGICAL_PRESENTATION_LETTERBOX: SDL_RendererLogicalPresentation = 2;
pub const SDL_LOGICAL_PRESENTATION_OVERSCAN: SDL_RendererLogicalPresentation = 3;
pub const SDL_LOGICAL_PRESENTATION_INTEGER_SCALE: SDL_RendererLogicalPresentation = 4;

pub const SDL_Renderer = opaque {};

pub const SDL_Texture = extern struct {
    format: SDL_PixelFormat,
    w: c_int,
    h: c_int,
    refcount: c_int,
};

pub extern fn SDL_GetNumRenderDrivers() c_int;
pub extern fn SDL_GetRenderDriver(index: c_int) ?[*:0]const u8;
pub extern fn SDL_CreateWindowAndRenderer(title: ?[*:0]const u8, width: c_int, height: c_int, window_flags: SDL_WindowFlags, window: ?*?*SDL_Window, renderer: ?*?*SDL_Renderer) bool;
pub extern fn SDL_CreateRenderer(window: ?*SDL_Window, name: ?[*:0]const u8) ?*SDL_Renderer;
pub extern fn SDL_CreateRendererWithProperties(props: SDL_PropertiesID) ?*SDL_Renderer;

pub const SDL_PROP_RENDERER_CREATE_NAME_STRING = "SDL.renderer.create.name";
pub const SDL_PROP_RENDERER_CREATE_WINDOW_POINTER = "SDL.renderer.create.window";
pub const SDL_PROP_RENDERER_CREATE_SURFACE_POINTER = "SDL.renderer.create.surface";
pub const SDL_PROP_RENDERER_CREATE_OUTPUT_COLORSPACE_NUMBER = "SDL.renderer.create.output_colorspace";
pub const SDL_PROP_RENDERER_CREATE_PRESENT_VSYNC_NUMBER = "SDL.renderer.create.present_vsync";
pub const SDL_PROP_RENDERER_CREATE_GPU_DEVICE_POINTER = "SDL.renderer.create.gpu.device";
pub const SDL_PROP_RENDERER_CREATE_GPU_SHADERS_SPIRV_BOOLEAN = "SDL.renderer.create.gpu.shaders_spirv";
pub const SDL_PROP_RENDERER_CREATE_GPU_SHADERS_DXIL_BOOLEAN = "SDL.renderer.create.gpu.shaders_dxil";
pub const SDL_PROP_RENDERER_CREATE_GPU_SHADERS_MSL_BOOLEAN = "SDL.renderer.create.gpu.shaders_msl";
pub const SDL_PROP_RENDERER_CREATE_VULKAN_INSTANCE_POINTER = "SDL.renderer.create.vulkan.instance";
pub const SDL_PROP_RENDERER_CREATE_VULKAN_SURFACE_NUMBER = "SDL.renderer.create.vulkan.surface";
pub const SDL_PROP_RENDERER_CREATE_VULKAN_PHYSICAL_DEVICE_POINTER = "SDL.renderer.create.vulkan.physical_device";
pub const SDL_PROP_RENDERER_CREATE_VULKAN_DEVICE_POINTER = "SDL.renderer.create.vulkan.device";
pub const SDL_PROP_RENDERER_CREATE_VULKAN_GRAPHICS_QUEUE_FAMILY_INDEX_NUMBER = "SDL.renderer.create.vulkan.graphics_queue_family_index";
pub const SDL_PROP_RENDERER_CREATE_VULKAN_PRESENT_QUEUE_FAMILY_INDEX_NUMBER = "SDL.renderer.create.vulkan.present_queue_family_index";

pub extern fn SDL_CreateGPURenderer(device: ?*SDL_GPUDevice, window: ?*SDL_Window) ?*SDL_Renderer;
pub extern fn SDL_GetGPURendererDevice(renderer: ?*SDL_Renderer) ?*SDL_GPUDevice;
pub extern fn SDL_CreateSoftwareRenderer(surface: ?*SDL_Surface) ?*SDL_Renderer;
pub extern fn SDL_GetRenderer(window: ?*SDL_Window) ?*SDL_Renderer;
pub extern fn SDL_GetRenderWindow(renderer: ?*SDL_Renderer) ?*SDL_Window;
pub extern fn SDL_GetRendererName(renderer: ?*SDL_Renderer) ?[*:0]const u8;
pub extern fn SDL_GetRendererProperties(renderer: ?*SDL_Renderer) SDL_PropertiesID;

pub const SDL_PROP_RENDERER_NAME_STRING = "SDL.renderer.name";
pub const SDL_PROP_RENDERER_WINDOW_POINTER = "SDL.renderer.window";
pub const SDL_PROP_RENDERER_SURFACE_POINTER = "SDL.renderer.surface";
pub const SDL_PROP_RENDERER_VSYNC_NUMBER = "SDL.renderer.vsync";
pub const SDL_PROP_RENDERER_MAX_TEXTURE_SIZE_NUMBER = "SDL.renderer.max_texture_size";
pub const SDL_PROP_RENDERER_TEXTURE_FORMATS_POINTER = "SDL.renderer.texture_formats";
pub const SDL_PROP_RENDERER_TEXTURE_WRAPPING_BOOLEAN = "SDL.renderer.texture_wrapping";
pub const SDL_PROP_RENDERER_OUTPUT_COLORSPACE_NUMBER = "SDL.renderer.output_colorspace";
pub const SDL_PROP_RENDERER_HDR_ENABLED_BOOLEAN = "SDL.renderer.HDR_enabled";
pub const SDL_PROP_RENDERER_SDR_WHITE_POINT_FLOAT = "SDL.renderer.SDR_white_point";
pub const SDL_PROP_RENDERER_HDR_HEADROOM_FLOAT = "SDL.renderer.HDR_headroom";
pub const SDL_PROP_RENDERER_D3D9_DEVICE_POINTER = "SDL.renderer.d3d9.device";
pub const SDL_PROP_RENDERER_D3D11_DEVICE_POINTER = "SDL.renderer.d3d11.device";
pub const SDL_PROP_RENDERER_D3D11_SWAPCHAIN_POINTER = "SDL.renderer.d3d11.swap_chain";
pub const SDL_PROP_RENDERER_D3D12_DEVICE_POINTER = "SDL.renderer.d3d12.device";
pub const SDL_PROP_RENDERER_D3D12_SWAPCHAIN_POINTER = "SDL.renderer.d3d12.swap_chain";
pub const SDL_PROP_RENDERER_D3D12_COMMAND_QUEUE_POINTER = "SDL.renderer.d3d12.command_queue";
pub const SDL_PROP_RENDERER_VULKAN_INSTANCE_POINTER = "SDL.renderer.vulkan.instance";
pub const SDL_PROP_RENDERER_VULKAN_SURFACE_NUMBER = "SDL.renderer.vulkan.surface";
pub const SDL_PROP_RENDERER_VULKAN_PHYSICAL_DEVICE_POINTER = "SDL.renderer.vulkan.physical_device";
pub const SDL_PROP_RENDERER_VULKAN_DEVICE_POINTER = "SDL.renderer.vulkan.device";
pub const SDL_PROP_RENDERER_VULKAN_GRAPHICS_QUEUE_FAMILY_INDEX_NUMBER = "SDL.renderer.vulkan.graphics_queue_family_index";
pub const SDL_PROP_RENDERER_VULKAN_PRESENT_QUEUE_FAMILY_INDEX_NUMBER = "SDL.renderer.vulkan.present_queue_family_index";
pub const SDL_PROP_RENDERER_VULKAN_SWAPCHAIN_IMAGE_COUNT_NUMBER = "SDL.renderer.vulkan.swapchain_image_count";
pub const SDL_PROP_RENDERER_GPU_DEVICE_POINTER = "SDL.renderer.gpu.device";

pub extern fn SDL_GetRenderOutputSize(renderer: ?*SDL_Renderer, w: ?*c_int, h: ?*c_int) bool;
pub extern fn SDL_GetCurrentRenderOutputSize(renderer: ?*SDL_Renderer, w: ?*c_int, h: ?*c_int) bool;
pub extern fn SDL_CreateTexture(renderer: ?*SDL_Renderer, format: SDL_PixelFormat, access: SDL_TextureAccess, w: c_int, h: c_int) ?*SDL_Texture;
pub extern fn SDL_CreateTextureFromSurface(renderer: ?*SDL_Renderer, surface: ?*SDL_Surface) ?*SDL_Texture;
pub extern fn SDL_CreateTextureWithProperties(renderer: ?*SDL_Renderer, props: SDL_PropertiesID) ?*SDL_Texture;

pub const SDL_PROP_TEXTURE_CREATE_COLORSPACE_NUMBER = "SDL.texture.create.colorspace";
pub const SDL_PROP_TEXTURE_CREATE_FORMAT_NUMBER = "SDL.texture.create.format";
pub const SDL_PROP_TEXTURE_CREATE_ACCESS_NUMBER = "SDL.texture.create.access";
pub const SDL_PROP_TEXTURE_CREATE_WIDTH_NUMBER = "SDL.texture.create.width";
pub const SDL_PROP_TEXTURE_CREATE_HEIGHT_NUMBER = "SDL.texture.create.height";
pub const SDL_PROP_TEXTURE_CREATE_PALETTE_POINTER = "SDL.texture.create.palette";
pub const SDL_PROP_TEXTURE_CREATE_SDR_WHITE_POINT_FLOAT = "SDL.texture.create.SDR_white_point";
pub const SDL_PROP_TEXTURE_CREATE_HDR_HEADROOM_FLOAT = "SDL.texture.create.HDR_headroom";
pub const SDL_PROP_TEXTURE_CREATE_D3D11_TEXTURE_POINTER = "SDL.texture.create.d3d11.texture";
pub const SDL_PROP_TEXTURE_CREATE_D3D11_TEXTURE_U_POINTER = "SDL.texture.create.d3d11.texture_u";
pub const SDL_PROP_TEXTURE_CREATE_D3D11_TEXTURE_V_POINTER = "SDL.texture.create.d3d11.texture_v";
pub const SDL_PROP_TEXTURE_CREATE_D3D12_TEXTURE_POINTER = "SDL.texture.create.d3d12.texture";
pub const SDL_PROP_TEXTURE_CREATE_D3D12_TEXTURE_U_POINTER = "SDL.texture.create.d3d12.texture_u";
pub const SDL_PROP_TEXTURE_CREATE_D3D12_TEXTURE_V_POINTER = "SDL.texture.create.d3d12.texture_v";
pub const SDL_PROP_TEXTURE_CREATE_METAL_PIXELBUFFER_POINTER = "SDL.texture.create.metal.pixelbuffer";
pub const SDL_PROP_TEXTURE_CREATE_OPENGL_TEXTURE_NUMBER = "SDL.texture.create.opengl.texture";
pub const SDL_PROP_TEXTURE_CREATE_OPENGL_TEXTURE_UV_NUMBER = "SDL.texture.create.opengl.texture_uv";
pub const SDL_PROP_TEXTURE_CREATE_OPENGL_TEXTURE_U_NUMBER = "SDL.texture.create.opengl.texture_u";
pub const SDL_PROP_TEXTURE_CREATE_OPENGL_TEXTURE_V_NUMBER = "SDL.texture.create.opengl.texture_v";
pub const SDL_PROP_TEXTURE_CREATE_OPENGLES2_TEXTURE_NUMBER = "SDL.texture.create.opengles2.texture";
pub const SDL_PROP_TEXTURE_CREATE_OPENGLES2_TEXTURE_UV_NUMBER = "SDL.texture.create.opengles2.texture_uv";
pub const SDL_PROP_TEXTURE_CREATE_OPENGLES2_TEXTURE_U_NUMBER = "SDL.texture.create.opengles2.texture_u";
pub const SDL_PROP_TEXTURE_CREATE_OPENGLES2_TEXTURE_V_NUMBER = "SDL.texture.create.opengles2.texture_v";
pub const SDL_PROP_TEXTURE_CREATE_VULKAN_TEXTURE_NUMBER = "SDL.texture.create.vulkan.texture";
pub const SDL_PROP_TEXTURE_CREATE_VULKAN_LAYOUT_NUMBER = "SDL.texture.create.vulkan.layout";
pub const SDL_PROP_TEXTURE_CREATE_GPU_TEXTURE_POINTER = "SDL.texture.create.gpu.texture";
pub const SDL_PROP_TEXTURE_CREATE_GPU_TEXTURE_UV_POINTER = "SDL.texture.create.gpu.texture_uv";
pub const SDL_PROP_TEXTURE_CREATE_GPU_TEXTURE_U_POINTER = "SDL.texture.create.gpu.texture_u";
pub const SDL_PROP_TEXTURE_CREATE_GPU_TEXTURE_V_POINTER = "SDL.texture.create.gpu.texture_v";

pub extern fn SDL_GetTextureProperties(texture: ?*SDL_Texture) SDL_PropertiesID;

pub const SDL_PROP_TEXTURE_COLORSPACE_NUMBER = "SDL.texture.colorspace";
pub const SDL_PROP_TEXTURE_FORMAT_NUMBER = "SDL.texture.format";
pub const SDL_PROP_TEXTURE_ACCESS_NUMBER = "SDL.texture.access";
pub const SDL_PROP_TEXTURE_WIDTH_NUMBER = "SDL.texture.width";
pub const SDL_PROP_TEXTURE_HEIGHT_NUMBER = "SDL.texture.height";
pub const SDL_PROP_TEXTURE_SDR_WHITE_POINT_FLOAT = "SDL.texture.SDR_white_point";
pub const SDL_PROP_TEXTURE_HDR_HEADROOM_FLOAT = "SDL.texture.HDR_headroom";
pub const SDL_PROP_TEXTURE_D3D11_TEXTURE_POINTER = "SDL.texture.d3d11.texture";
pub const SDL_PROP_TEXTURE_D3D11_TEXTURE_U_POINTER = "SDL.texture.d3d11.texture_u";
pub const SDL_PROP_TEXTURE_D3D11_TEXTURE_V_POINTER = "SDL.texture.d3d11.texture_v";
pub const SDL_PROP_TEXTURE_D3D12_TEXTURE_POINTER = "SDL.texture.d3d12.texture";
pub const SDL_PROP_TEXTURE_D3D12_TEXTURE_U_POINTER = "SDL.texture.d3d12.texture_u";
pub const SDL_PROP_TEXTURE_D3D12_TEXTURE_V_POINTER = "SDL.texture.d3d12.texture_v";
pub const SDL_PROP_TEXTURE_OPENGL_TEXTURE_NUMBER = "SDL.texture.opengl.texture";
pub const SDL_PROP_TEXTURE_OPENGL_TEXTURE_UV_NUMBER = "SDL.texture.opengl.texture_uv";
pub const SDL_PROP_TEXTURE_OPENGL_TEXTURE_U_NUMBER = "SDL.texture.opengl.texture_u";
pub const SDL_PROP_TEXTURE_OPENGL_TEXTURE_V_NUMBER = "SDL.texture.opengl.texture_v";
pub const SDL_PROP_TEXTURE_OPENGL_TEXTURE_TARGET_NUMBER = "SDL.texture.opengl.target";
pub const SDL_PROP_TEXTURE_OPENGL_TEX_W_FLOAT = "SDL.texture.opengl.tex_w";
pub const SDL_PROP_TEXTURE_OPENGL_TEX_H_FLOAT = "SDL.texture.opengl.tex_h";
pub const SDL_PROP_TEXTURE_OPENGLES2_TEXTURE_NUMBER = "SDL.texture.opengles2.texture";
pub const SDL_PROP_TEXTURE_OPENGLES2_TEXTURE_UV_NUMBER = "SDL.texture.opengles2.texture_uv";
pub const SDL_PROP_TEXTURE_OPENGLES2_TEXTURE_U_NUMBER = "SDL.texture.opengles2.texture_u";
pub const SDL_PROP_TEXTURE_OPENGLES2_TEXTURE_V_NUMBER = "SDL.texture.opengles2.texture_v";
pub const SDL_PROP_TEXTURE_OPENGLES2_TEXTURE_TARGET_NUMBER = "SDL.texture.opengles2.target";
pub const SDL_PROP_TEXTURE_VULKAN_TEXTURE_NUMBER = "SDL.texture.vulkan.texture";
pub const SDL_PROP_TEXTURE_GPU_TEXTURE_POINTER = "SDL.texture.gpu.texture";
pub const SDL_PROP_TEXTURE_GPU_TEXTURE_UV_POINTER = "SDL.texture.gpu.texture_uv";
pub const SDL_PROP_TEXTURE_GPU_TEXTURE_U_POINTER = "SDL.texture.gpu.texture_u";
pub const SDL_PROP_TEXTURE_GPU_TEXTURE_V_POINTER = "SDL.texture.gpu.texture_v";

pub extern fn SDL_GetRendererFromTexture(texture: ?*SDL_Texture) ?*SDL_Renderer;
pub extern fn SDL_GetTextureSize(texture: ?*SDL_Texture, w: ?*f32, h: ?*f32) bool;
pub extern fn SDL_SetTexturePalette(texture: ?*SDL_Texture, palette: ?*SDL_Palette) bool;
pub extern fn SDL_GetTexturePalette(texture: ?*SDL_Texture) ?*SDL_Palette;
pub extern fn SDL_SetTextureColorMod(texture: ?*SDL_Texture, r: u8, g: u8, b: u8) bool;
pub extern fn SDL_SetTextureColorModFloat(texture: ?*SDL_Texture, r: f32, g: f32, b: f32) bool;
pub extern fn SDL_GetTextureColorMod(texture: ?*SDL_Texture, r: ?*u8, g: ?*u8, b: ?*u8) bool;
pub extern fn SDL_GetTextureColorModFloat(texture: ?*SDL_Texture, r: ?*f32, g: ?*f32, b: ?*f32) bool;
pub extern fn SDL_SetTextureAlphaMod(texture: ?*SDL_Texture, alpha: u8) bool;
pub extern fn SDL_SetTextureAlphaModFloat(texture: ?*SDL_Texture, alpha: f32) bool;
pub extern fn SDL_GetTextureAlphaMod(texture: ?*SDL_Texture, alpha: ?*u8) bool;
pub extern fn SDL_GetTextureAlphaModFloat(texture: ?*SDL_Texture, alpha: ?*f32) bool;
pub extern fn SDL_SetTextureBlendMode(texture: ?*SDL_Texture, blendMode: SDL_BlendMode) bool;
pub extern fn SDL_GetTextureBlendMode(texture: ?*SDL_Texture, blendMode: ?*SDL_BlendMode) bool;
pub extern fn SDL_SetTextureScaleMode(texture: ?*SDL_Texture, scaleMode: SDL_ScaleMode) bool;
pub extern fn SDL_GetTextureScaleMode(texture: ?*SDL_Texture, scaleMode: ?*SDL_ScaleMode) bool;
pub extern fn SDL_UpdateTexture(texture: ?*SDL_Texture, rect: ?*const SDL_Rect, pixels: ?*const anyopaque, pitch: c_int) bool;
pub extern fn SDL_UpdateYUVTexture(texture: ?*SDL_Texture, rect: ?*const SDL_Rect, Yplane: ?[*]const u8, Ypitch: c_int, Uplane: ?[*]const u8, Upitch: c_int, Vplane: ?[*]const u8, Vpitch: c_int) bool;
pub extern fn SDL_UpdateNVTexture(texture: ?*SDL_Texture, rect: ?*const SDL_Rect, Yplane: ?[*]const u8, Ypitch: c_int, UVplane: ?[*]const u8, UVpitch: c_int) bool;
pub extern fn SDL_LockTexture(texture: ?*SDL_Texture, rect: ?*const SDL_Rect, pixels: ?*?*anyopaque, pitch: ?*c_int) bool;
pub extern fn SDL_LockTextureToSurface(texture: ?*SDL_Texture, rect: ?*const SDL_Rect, surface: ?*?*SDL_Surface) bool;
pub extern fn SDL_UnlockTexture(texture: ?*SDL_Texture) void;
pub extern fn SDL_SetRenderTarget(renderer: ?*SDL_Renderer, texture: ?*SDL_Texture) bool;
pub extern fn SDL_GetRenderTarget(renderer: ?*SDL_Renderer) ?*SDL_Texture;
pub extern fn SDL_SetRenderLogicalPresentation(renderer: ?*SDL_Renderer, w: c_int, h: c_int, mode: SDL_RendererLogicalPresentation) bool;
pub extern fn SDL_GetRenderLogicalPresentation(renderer: ?*SDL_Renderer, w: ?*c_int, h: ?*c_int, mode: ?*SDL_RendererLogicalPresentation) bool;
pub extern fn SDL_GetRenderLogicalPresentationRect(renderer: ?*SDL_Renderer, rect: ?*SDL_FRect) bool;
pub extern fn SDL_RenderCoordinatesFromWindow(renderer: ?*SDL_Renderer, window_x: f32, window_y: f32, x: ?*f32, y: ?*f32) bool;
pub extern fn SDL_RenderCoordinatesToWindow(renderer: ?*SDL_Renderer, x: f32, y: f32, window_x: ?*f32, window_y: ?*f32) bool;
pub extern fn SDL_ConvertEventToRenderCoordinates(renderer: ?*SDL_Renderer, event: ?*SDL_Event) bool;
pub extern fn SDL_SetRenderViewport(renderer: ?*SDL_Renderer, rect: ?*const SDL_Rect) bool;
pub extern fn SDL_GetRenderViewport(renderer: ?*SDL_Renderer, rect: ?*SDL_Rect) bool;
pub extern fn SDL_RenderViewportSet(renderer: ?*SDL_Renderer) bool;
pub extern fn SDL_GetRenderSafeArea(renderer: ?*SDL_Renderer, rect: ?*SDL_Rect) bool;
pub extern fn SDL_SetRenderClipRect(renderer: ?*SDL_Renderer, rect: ?*const SDL_Rect) bool;
pub extern fn SDL_GetRenderClipRect(renderer: ?*SDL_Renderer, rect: ?*SDL_Rect) bool;
pub extern fn SDL_RenderClipEnabled(renderer: ?*SDL_Renderer) bool;
pub extern fn SDL_SetRenderScale(renderer: ?*SDL_Renderer, scaleX: f32, scaleY: f32) bool;
pub extern fn SDL_GetRenderScale(renderer: ?*SDL_Renderer, scaleX: ?*f32, scaleY: ?*f32) bool;
pub extern fn SDL_SetRenderDrawColor(renderer: ?*SDL_Renderer, r: u8, g: u8, b: u8, a: u8) bool;
pub extern fn SDL_SetRenderDrawColorFloat(renderer: ?*SDL_Renderer, r: f32, g: f32, b: f32, a: f32) bool;
pub extern fn SDL_GetRenderDrawColor(renderer: ?*SDL_Renderer, r: ?*u8, g: ?*u8, b: ?*u8, a: ?*u8) bool;
pub extern fn SDL_GetRenderDrawColorFloat(renderer: ?*SDL_Renderer, r: ?*f32, g: ?*f32, b: ?*f32, a: ?*f32) bool;
pub extern fn SDL_SetRenderColorScale(renderer: ?*SDL_Renderer, scale: f32) bool;
pub extern fn SDL_GetRenderColorScale(renderer: ?*SDL_Renderer, scale: ?*f32) bool;
pub extern fn SDL_SetRenderDrawBlendMode(renderer: ?*SDL_Renderer, blendMode: SDL_BlendMode) bool;
pub extern fn SDL_GetRenderDrawBlendMode(renderer: ?*SDL_Renderer, blendMode: ?*SDL_BlendMode) bool;
pub extern fn SDL_RenderClear(renderer: ?*SDL_Renderer) bool;
pub extern fn SDL_RenderPoint(renderer: ?*SDL_Renderer, x: f32, y: f32) bool;
pub extern fn SDL_RenderPoints(renderer: ?*SDL_Renderer, points: ?[*]const SDL_FPoint, count: c_int) bool;
pub extern fn SDL_RenderLine(renderer: ?*SDL_Renderer, x1: f32, y1: f32, x2: f32, y2: f32) bool;
pub extern fn SDL_RenderLines(renderer: ?*SDL_Renderer, points: ?[*]const SDL_FPoint, count: c_int) bool;
pub extern fn SDL_RenderRect(renderer: ?*SDL_Renderer, rect: ?*const SDL_FRect) bool;
pub extern fn SDL_RenderRects(renderer: ?*SDL_Renderer, rects: ?[*]const SDL_FRect, count: c_int) bool;
pub extern fn SDL_RenderFillRect(renderer: ?*SDL_Renderer, rect: ?*const SDL_FRect) bool;
pub extern fn SDL_RenderFillRects(renderer: ?*SDL_Renderer, rects: ?[*]const SDL_FRect, count: c_int) bool;
pub extern fn SDL_RenderTexture(renderer: ?*SDL_Renderer, texture: ?*SDL_Texture, srcrect: ?*const SDL_FRect, dstrect: ?*const SDL_FRect) bool;
pub extern fn SDL_RenderTextureRotated(renderer: ?*SDL_Renderer, texture: ?*SDL_Texture, srcrect: ?*const SDL_FRect, dstrect: ?*const SDL_FRect, angle: f64, center: ?*const SDL_FPoint, flip: SDL_FlipMode) bool;
pub extern fn SDL_RenderTextureAffine(renderer: ?*SDL_Renderer, texture: ?*SDL_Texture, srcrect: ?*const SDL_FRect, origin: ?*const SDL_FPoint, right: ?*const SDL_FPoint, down: ?*const SDL_FPoint) bool;
pub extern fn SDL_RenderTextureTiled(renderer: ?*SDL_Renderer, texture: ?*SDL_Texture, srcrect: ?*const SDL_FRect, scale: f32, dstrect: ?*const SDL_FRect) bool;
pub extern fn SDL_RenderTexture9Grid(renderer: ?*SDL_Renderer, texture: ?*SDL_Texture, srcrect: ?*const SDL_FRect, left_width: f32, right_width: f32, top_height: f32, bottom_height: f32, scale: f32, dstrect: ?*const SDL_FRect) bool;
pub extern fn SDL_RenderTexture9GridTiled(renderer: ?*SDL_Renderer, texture: ?*SDL_Texture, srcrect: ?*const SDL_FRect, left_width: f32, right_width: f32, top_height: f32, bottom_height: f32, scale: f32, dstrect: ?*const SDL_FRect, tileScale: f32) bool;
pub extern fn SDL_RenderGeometry(renderer: ?*SDL_Renderer, texture: ?*SDL_Texture, vertices: ?[*]const SDL_Vertex, num_vertices: c_int, indices: ?[*]const c_int, num_indices: c_int) bool;
/// `xy`, `color` and `uv` are strided: each stride is in bytes, not elements,
/// so vertex `i` starts `i * stride` bytes past its pointer. `indices` holds
/// `num_indices` indices of `size_indices` bytes each (1, 2 or 4).
pub extern fn SDL_RenderGeometryRaw(renderer: ?*SDL_Renderer, texture: ?*SDL_Texture, xy: ?[*]const f32, xy_stride: c_int, color: ?[*]const SDL_FColor, color_stride: c_int, uv: ?[*]const f32, uv_stride: c_int, num_vertices: c_int, indices: ?*const anyopaque, num_indices: c_int, size_indices: c_int) bool;
pub extern fn SDL_SetRenderTextureAddressMode(renderer: ?*SDL_Renderer, u_mode: SDL_TextureAddressMode, v_mode: SDL_TextureAddressMode) bool;
pub extern fn SDL_GetRenderTextureAddressMode(renderer: ?*SDL_Renderer, u_mode: ?*SDL_TextureAddressMode, v_mode: ?*SDL_TextureAddressMode) bool;
pub extern fn SDL_RenderReadPixels(renderer: ?*SDL_Renderer, rect: ?*const SDL_Rect) ?*SDL_Surface;
pub extern fn SDL_RenderPresent(renderer: ?*SDL_Renderer) bool;
pub extern fn SDL_DestroyTexture(texture: ?*SDL_Texture) void;
pub extern fn SDL_DestroyRenderer(renderer: ?*SDL_Renderer) void;
pub extern fn SDL_FlushRenderer(renderer: ?*SDL_Renderer) bool;
pub extern fn SDL_GetRenderMetalLayer(renderer: ?*SDL_Renderer) ?*anyopaque;
pub extern fn SDL_GetRenderMetalCommandEncoder(renderer: ?*SDL_Renderer) ?*anyopaque;
pub extern fn SDL_AddVulkanRenderSemaphores(renderer: ?*SDL_Renderer, wait_stage_mask: u32, wait_semaphore: i64, signal_semaphore: i64) bool;
pub extern fn SDL_SetRenderVSync(renderer: ?*SDL_Renderer, vsync: c_int) bool;

pub const SDL_RENDERER_VSYNC_DISABLED: c_int = 0;
pub const SDL_RENDERER_VSYNC_ADAPTIVE: c_int = -1;

pub extern fn SDL_GetRenderVSync(renderer: ?*SDL_Renderer, vsync: ?*c_int) bool;

pub const SDL_DEBUG_TEXT_FONT_CHARACTER_SIZE: c_int = 8;

pub extern fn SDL_RenderDebugText(renderer: ?*SDL_Renderer, x: f32, y: f32, str: ?[*:0]const u8) bool;
pub extern fn SDL_RenderDebugTextFormat(renderer: ?*SDL_Renderer, x: f32, y: f32, fmt: ?[*:0]const u8, ...) bool;
pub extern fn SDL_SetDefaultTextureScaleMode(renderer: ?*SDL_Renderer, scale_mode: SDL_ScaleMode) bool;
pub extern fn SDL_GetDefaultTextureScaleMode(renderer: ?*SDL_Renderer, scale_mode: ?*SDL_ScaleMode) bool;

pub const SDL_GPURenderStateCreateInfo = extern struct {
    fragment_shader: ?*SDL_GPUShader,
    num_sampler_bindings: i32,
    sampler_bindings: ?[*]const SDL_GPUTextureSamplerBinding,
    num_storage_textures: i32,
    storage_textures: ?[*]const ?*SDL_GPUTexture,
    num_storage_buffers: i32,
    storage_buffers: ?[*]const ?*SDL_GPUBuffer,
    props: SDL_PropertiesID,
};

pub const SDL_GPURenderState = opaque {};

pub extern fn SDL_CreateGPURenderState(renderer: ?*SDL_Renderer, createinfo: ?*const SDL_GPURenderStateCreateInfo) ?*SDL_GPURenderState;
pub extern fn SDL_SetGPURenderStateFragmentUniforms(state: ?*SDL_GPURenderState, slot_index: u32, data: ?*const anyopaque, length: u32) bool;
pub extern fn SDL_SetGPURenderState(renderer: ?*SDL_Renderer, state: ?*SDL_GPURenderState) bool;
pub extern fn SDL_DestroyGPURenderState(state: ?*SDL_GPURenderState) void;
