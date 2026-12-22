//! SDL_surface.h, SDL 3.4.22.
const SDL_BlendMode = @import("blendmode.zig").SDL_BlendMode;
const SDL_IOStream = @import("iostream.zig").SDL_IOStream;
const SDL_Colorspace = @import("pixels.zig").SDL_Colorspace;
const SDL_Palette = @import("pixels.zig").SDL_Palette;
const SDL_PixelFormat = @import("pixels.zig").SDL_PixelFormat;
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;
const SDL_Rect = @import("rect.zig").SDL_Rect;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_SurfaceFlags = u32;
pub const SDL_SURFACE_PREALLOCATED: SDL_SurfaceFlags = 0x00000001;
pub const SDL_SURFACE_LOCK_NEEDED: SDL_SurfaceFlags = 0x00000002;
pub const SDL_SURFACE_LOCKED: SDL_SurfaceFlags = 0x00000004;
pub const SDL_SURFACE_SIMD_ALIGNED: SDL_SurfaceFlags = 0x00000008;

pub inline fn SDL_MUSTLOCK(S: ?*const SDL_Surface) bool {
    return (S.?.flags & SDL_SURFACE_LOCK_NEEDED) == SDL_SURFACE_LOCK_NEEDED;
}

pub const SDL_ScaleMode = c_int;
pub const SDL_SCALEMODE_INVALID: SDL_ScaleMode = -1;
pub const SDL_SCALEMODE_NEAREST: SDL_ScaleMode = 0;
pub const SDL_SCALEMODE_LINEAR: SDL_ScaleMode = 1;
pub const SDL_SCALEMODE_PIXELART: SDL_ScaleMode = 2;

pub const SDL_FlipMode = CEnum;
pub const SDL_FLIP_NONE: SDL_FlipMode = 0;
pub const SDL_FLIP_HORIZONTAL: SDL_FlipMode = 1;
pub const SDL_FLIP_VERTICAL: SDL_FlipMode = 2;
pub const SDL_FLIP_HORIZONTAL_AND_VERTICAL: SDL_FlipMode = 3;

pub const SDL_Surface = extern struct {
    flags: SDL_SurfaceFlags,
    format: SDL_PixelFormat,
    w: c_int,
    h: c_int,
    pitch: c_int,
    pixels: ?*anyopaque,
    refcount: c_int,
    reserved: ?*anyopaque,
};

pub extern fn SDL_CreateSurface(width: c_int, height: c_int, format: SDL_PixelFormat) ?*SDL_Surface;
pub extern fn SDL_CreateSurfaceFrom(width: c_int, height: c_int, format: SDL_PixelFormat, pixels: ?*anyopaque, pitch: c_int) ?*SDL_Surface;
pub extern fn SDL_DestroySurface(surface: ?*SDL_Surface) void;
pub extern fn SDL_GetSurfaceProperties(surface: ?*SDL_Surface) SDL_PropertiesID;

pub const SDL_PROP_SURFACE_SDR_WHITE_POINT_FLOAT = "SDL.surface.SDR_white_point";
pub const SDL_PROP_SURFACE_HDR_HEADROOM_FLOAT = "SDL.surface.HDR_headroom";
pub const SDL_PROP_SURFACE_TONEMAP_OPERATOR_STRING = "SDL.surface.tonemap";
pub const SDL_PROP_SURFACE_HOTSPOT_X_NUMBER = "SDL.surface.hotspot.x";
pub const SDL_PROP_SURFACE_HOTSPOT_Y_NUMBER = "SDL.surface.hotspot.y";
pub const SDL_PROP_SURFACE_ROTATION_FLOAT = "SDL.surface.rotation";

pub extern fn SDL_SetSurfaceColorspace(surface: ?*SDL_Surface, colorspace: SDL_Colorspace) bool;
pub extern fn SDL_GetSurfaceColorspace(surface: ?*SDL_Surface) SDL_Colorspace;
pub extern fn SDL_CreateSurfacePalette(surface: ?*SDL_Surface) ?*SDL_Palette;
pub extern fn SDL_SetSurfacePalette(surface: ?*SDL_Surface, palette: ?*SDL_Palette) bool;
pub extern fn SDL_GetSurfacePalette(surface: ?*SDL_Surface) ?*SDL_Palette;
pub extern fn SDL_AddSurfaceAlternateImage(surface: ?*SDL_Surface, image: ?*SDL_Surface) bool;
pub extern fn SDL_SurfaceHasAlternateImages(surface: ?*SDL_Surface) bool;
pub extern fn SDL_GetSurfaceImages(surface: ?*SDL_Surface, count: ?*c_int) ?[*:null]?*SDL_Surface;
pub extern fn SDL_RemoveSurfaceAlternateImages(surface: ?*SDL_Surface) void;
pub extern fn SDL_LockSurface(surface: ?*SDL_Surface) bool;
pub extern fn SDL_UnlockSurface(surface: ?*SDL_Surface) void;
pub extern fn SDL_LoadSurface_IO(src: ?*SDL_IOStream, closeio: bool) ?*SDL_Surface;
pub extern fn SDL_LoadSurface(file: ?[*:0]const u8) ?*SDL_Surface;
pub extern fn SDL_LoadBMP_IO(src: ?*SDL_IOStream, closeio: bool) ?*SDL_Surface;
pub extern fn SDL_LoadBMP(file: ?[*:0]const u8) ?*SDL_Surface;
pub extern fn SDL_SaveBMP_IO(surface: ?*SDL_Surface, dst: ?*SDL_IOStream, closeio: bool) bool;
pub extern fn SDL_SaveBMP(surface: ?*SDL_Surface, file: ?[*:0]const u8) bool;
pub extern fn SDL_LoadPNG_IO(src: ?*SDL_IOStream, closeio: bool) ?*SDL_Surface;
pub extern fn SDL_LoadPNG(file: ?[*:0]const u8) ?*SDL_Surface;
pub extern fn SDL_SavePNG_IO(surface: ?*SDL_Surface, dst: ?*SDL_IOStream, closeio: bool) bool;
pub extern fn SDL_SavePNG(surface: ?*SDL_Surface, file: ?[*:0]const u8) bool;
pub extern fn SDL_SetSurfaceRLE(surface: ?*SDL_Surface, enabled: bool) bool;
pub extern fn SDL_SurfaceHasRLE(surface: ?*SDL_Surface) bool;
pub extern fn SDL_SetSurfaceColorKey(surface: ?*SDL_Surface, enabled: bool, key: u32) bool;
pub extern fn SDL_SurfaceHasColorKey(surface: ?*SDL_Surface) bool;
pub extern fn SDL_GetSurfaceColorKey(surface: ?*SDL_Surface, key: ?*u32) bool;
pub extern fn SDL_SetSurfaceColorMod(surface: ?*SDL_Surface, r: u8, g: u8, b: u8) bool;
pub extern fn SDL_GetSurfaceColorMod(surface: ?*SDL_Surface, r: ?*u8, g: ?*u8, b: ?*u8) bool;
pub extern fn SDL_SetSurfaceAlphaMod(surface: ?*SDL_Surface, alpha: u8) bool;
pub extern fn SDL_GetSurfaceAlphaMod(surface: ?*SDL_Surface, alpha: ?*u8) bool;
pub extern fn SDL_SetSurfaceBlendMode(surface: ?*SDL_Surface, blendMode: SDL_BlendMode) bool;
pub extern fn SDL_GetSurfaceBlendMode(surface: ?*SDL_Surface, blendMode: ?*SDL_BlendMode) bool;
pub extern fn SDL_SetSurfaceClipRect(surface: ?*SDL_Surface, rect: ?*const SDL_Rect) bool;
pub extern fn SDL_GetSurfaceClipRect(surface: ?*SDL_Surface, rect: ?*SDL_Rect) bool;
pub extern fn SDL_FlipSurface(surface: ?*SDL_Surface, flip: SDL_FlipMode) bool;
pub extern fn SDL_RotateSurface(surface: ?*SDL_Surface, angle: f32) ?*SDL_Surface;
pub extern fn SDL_DuplicateSurface(surface: ?*SDL_Surface) ?*SDL_Surface;
pub extern fn SDL_ScaleSurface(surface: ?*SDL_Surface, width: c_int, height: c_int, scaleMode: SDL_ScaleMode) ?*SDL_Surface;
pub extern fn SDL_ConvertSurface(surface: ?*SDL_Surface, format: SDL_PixelFormat) ?*SDL_Surface;
pub extern fn SDL_ConvertSurfaceAndColorspace(surface: ?*SDL_Surface, format: SDL_PixelFormat, palette: ?*SDL_Palette, colorspace: SDL_Colorspace, props: SDL_PropertiesID) ?*SDL_Surface;
pub extern fn SDL_ConvertPixels(width: c_int, height: c_int, src_format: SDL_PixelFormat, src: ?*const anyopaque, src_pitch: c_int, dst_format: SDL_PixelFormat, dst: ?*anyopaque, dst_pitch: c_int) bool;
pub extern fn SDL_ConvertPixelsAndColorspace(width: c_int, height: c_int, src_format: SDL_PixelFormat, src_colorspace: SDL_Colorspace, src_properties: SDL_PropertiesID, src: ?*const anyopaque, src_pitch: c_int, dst_format: SDL_PixelFormat, dst_colorspace: SDL_Colorspace, dst_properties: SDL_PropertiesID, dst: ?*anyopaque, dst_pitch: c_int) bool;
pub extern fn SDL_PremultiplyAlpha(width: c_int, height: c_int, src_format: SDL_PixelFormat, src: ?*const anyopaque, src_pitch: c_int, dst_format: SDL_PixelFormat, dst: ?*anyopaque, dst_pitch: c_int, linear: bool) bool;
pub extern fn SDL_PremultiplySurfaceAlpha(surface: ?*SDL_Surface, linear: bool) bool;
pub extern fn SDL_ClearSurface(surface: ?*SDL_Surface, r: f32, g: f32, b: f32, a: f32) bool;
pub extern fn SDL_FillSurfaceRect(dst: ?*SDL_Surface, rect: ?*const SDL_Rect, color: u32) bool;
pub extern fn SDL_FillSurfaceRects(dst: ?*SDL_Surface, rects: ?[*]const SDL_Rect, count: c_int, color: u32) bool;
pub extern fn SDL_BlitSurface(src: ?*SDL_Surface, srcrect: ?*const SDL_Rect, dst: ?*SDL_Surface, dstrect: ?*const SDL_Rect) bool;
pub extern fn SDL_BlitSurfaceUnchecked(src: ?*SDL_Surface, srcrect: ?*const SDL_Rect, dst: ?*SDL_Surface, dstrect: ?*const SDL_Rect) bool;
pub extern fn SDL_BlitSurfaceScaled(src: ?*SDL_Surface, srcrect: ?*const SDL_Rect, dst: ?*SDL_Surface, dstrect: ?*const SDL_Rect, scaleMode: SDL_ScaleMode) bool;
pub extern fn SDL_BlitSurfaceUncheckedScaled(src: ?*SDL_Surface, srcrect: ?*const SDL_Rect, dst: ?*SDL_Surface, dstrect: ?*const SDL_Rect, scaleMode: SDL_ScaleMode) bool;
pub extern fn SDL_StretchSurface(src: ?*SDL_Surface, srcrect: ?*const SDL_Rect, dst: ?*SDL_Surface, dstrect: ?*const SDL_Rect, scaleMode: SDL_ScaleMode) bool;
pub extern fn SDL_BlitSurfaceTiled(src: ?*SDL_Surface, srcrect: ?*const SDL_Rect, dst: ?*SDL_Surface, dstrect: ?*const SDL_Rect) bool;
pub extern fn SDL_BlitSurfaceTiledWithScale(src: ?*SDL_Surface, srcrect: ?*const SDL_Rect, scale: f32, scaleMode: SDL_ScaleMode, dst: ?*SDL_Surface, dstrect: ?*const SDL_Rect) bool;
pub extern fn SDL_BlitSurface9Grid(src: ?*SDL_Surface, srcrect: ?*const SDL_Rect, left_width: c_int, right_width: c_int, top_height: c_int, bottom_height: c_int, scale: f32, scaleMode: SDL_ScaleMode, dst: ?*SDL_Surface, dstrect: ?*const SDL_Rect) bool;
pub extern fn SDL_MapSurfaceRGB(surface: ?*SDL_Surface, r: u8, g: u8, b: u8) u32;
pub extern fn SDL_MapSurfaceRGBA(surface: ?*SDL_Surface, r: u8, g: u8, b: u8, a: u8) u32;
pub extern fn SDL_ReadSurfacePixel(surface: ?*SDL_Surface, x: c_int, y: c_int, r: ?*u8, g: ?*u8, b: ?*u8, a: ?*u8) bool;
pub extern fn SDL_ReadSurfacePixelFloat(surface: ?*SDL_Surface, x: c_int, y: c_int, r: ?*f32, g: ?*f32, b: ?*f32, a: ?*f32) bool;
pub extern fn SDL_WriteSurfacePixel(surface: ?*SDL_Surface, x: c_int, y: c_int, r: u8, g: u8, b: u8, a: u8) bool;
pub extern fn SDL_WriteSurfacePixelFloat(surface: ?*SDL_Surface, x: c_int, y: c_int, r: f32, g: f32, b: f32, a: f32) bool;
