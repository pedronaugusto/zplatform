//! SDL_guid.h, SDL 3.4.22.

pub const SDL_GUID = extern struct {
    data: [16]u8,
};

pub extern fn SDL_GUIDToString(guid: SDL_GUID, pszGUID: ?[*]u8, cbGUID: c_int) void;
pub extern fn SDL_StringToGUID(pchGUID: ?[*:0]const u8) SDL_GUID;
