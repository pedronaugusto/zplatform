//! SDL_metal.h, SDL 3.4.22.
const SDL_Window = @import("video.zig").SDL_Window;

pub const SDL_MetalView = ?*anyopaque;

pub extern fn SDL_Metal_CreateView(window: ?*SDL_Window) SDL_MetalView;
pub extern fn SDL_Metal_DestroyView(view: SDL_MetalView) void;
pub extern fn SDL_Metal_GetLayer(view: SDL_MetalView) ?*anyopaque;
