//! SDL_version.h, SDL 3.4.22.

pub const SDL_MAJOR_VERSION: c_int = 3;
pub const SDL_MINOR_VERSION: c_int = 4;
pub const SDL_MICRO_VERSION: c_int = 22;

pub inline fn SDL_VERSIONNUM(major: c_int, minor: c_int, patch: c_int) c_int {
    return major * 1000000 + minor * 1000 + patch;
}

pub inline fn SDL_VERSIONNUM_MAJOR(version: c_int) c_int {
    return @divTrunc(version, 1000000);
}

pub inline fn SDL_VERSIONNUM_MINOR(version: c_int) c_int {
    return @rem(@divTrunc(version, 1000), 1000);
}

pub inline fn SDL_VERSIONNUM_MICRO(version: c_int) c_int {
    return @rem(version, 1000);
}

pub const SDL_VERSION: c_int = 3004022;

pub inline fn SDL_VERSION_ATLEAST(X: c_int, Y: c_int, Z: c_int) bool {
    return SDL_VERSION >= SDL_VERSIONNUM(X, Y, Z);
}

pub extern fn SDL_GetVersion() c_int;
pub extern fn SDL_GetRevision() ?[*:0]const u8;
