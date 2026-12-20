//! SDL_clipboard.h, SDL 3.4.22.

pub extern fn SDL_SetClipboardText(text: ?[*:0]const u8) bool;
pub extern fn SDL_GetClipboardText() ?[*:0]u8;
pub extern fn SDL_HasClipboardText() bool;
pub extern fn SDL_SetPrimarySelectionText(text: ?[*:0]const u8) bool;
pub extern fn SDL_GetPrimarySelectionText() ?[*:0]u8;
pub extern fn SDL_HasPrimarySelectionText() bool;

pub const SDL_ClipboardDataCallback = ?*const fn (userdata: ?*anyopaque, mime_type: ?[*:0]const u8, size: ?*usize) callconv(.c) ?*const anyopaque;
pub const SDL_ClipboardCleanupCallback = ?*const fn (userdata: ?*anyopaque) callconv(.c) void;

pub extern fn SDL_SetClipboardData(callback: SDL_ClipboardDataCallback, cleanup: SDL_ClipboardCleanupCallback, userdata: ?*anyopaque, mime_types: ?[*]const ?[*:0]const u8, num_mime_types: usize) bool;
pub extern fn SDL_ClearClipboardData() bool;
pub extern fn SDL_GetClipboardData(mime_type: ?[*:0]const u8, size: ?*usize) ?*anyopaque;
pub extern fn SDL_HasClipboardData(mime_type: ?[*:0]const u8) bool;
pub extern fn SDL_GetClipboardMimeTypes(num_mime_types: ?*usize) ?[*:null]?[*:0]u8;
