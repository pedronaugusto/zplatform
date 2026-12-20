//! What a project that depends on zplatform writes: SDL through `zplatform.c`.
const zplatform = @import("zplatform");

pub fn main() !void {
    const version = zplatform.c.version;
    if (version.SDL_GetVersion() != version.SDL_VERSION) return error.UnexpectedSdlVersion;
}
