//! SDL_loadso.h, SDL 3.4.22.
const SDL_FunctionPointer = @import("stdinc.zig").SDL_FunctionPointer;

pub const SDL_SharedObject = opaque {};

pub extern fn SDL_LoadObject(sofile: ?[*:0]const u8) ?*SDL_SharedObject;
pub extern fn SDL_LoadFunction(handle: ?*SDL_SharedObject, name: ?[*:0]const u8) SDL_FunctionPointer;
pub extern fn SDL_UnloadObject(handle: ?*SDL_SharedObject) void;
