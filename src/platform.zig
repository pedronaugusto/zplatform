//! The platform SDL runs on (`SDL_platform.h`).

const c = @import("c.zig");
const ownership = @import("ownership.zig");

/// The name SDL gives the platform: "Windows", "macOS", "Linux", "iOS",
/// "Android" and so on, or "Unknown (see SDL_platform.h)". The string is
/// SDL's and lives as long as the program.
pub fn get() [:0]const u8 {
    return ownership.borrowed(c.platform.SDL_GetPlatform()) orelse "";
}
