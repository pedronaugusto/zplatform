//! SDL_error.h, SDL 3.4.22.

pub extern fn SDL_SetError(fmt: ?[*:0]const u8, ...) bool;
pub extern fn SDL_SetErrorV(fmt: ?[*:0]const u8, ap: ?*anyopaque) bool; // C's va_list, as passed
pub extern fn SDL_OutOfMemory() bool;
pub extern fn SDL_GetError() ?[*:0]const u8;
pub extern fn SDL_ClearError() bool;

pub inline fn SDL_Unsupported() bool {
    return SDL_SetError("That operation is not supported");
}

pub inline fn SDL_InvalidParamError(param: ?[*:0]const u8) bool {
    return SDL_SetError("Parameter '%s' is invalid", param);
}
