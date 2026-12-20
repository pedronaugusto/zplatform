//! The raw layer: SDL as its headers declare it, for what the Zig API does
//! not wrap yet, and how its values cross to the API and back.
const zplatform = @import("zplatform");

// --- README:raw ---
const c = zplatform.c;

pub fn main() !void {
    // Not wrapped yet: called as SDL declares it, one namespace per header.
    if (c.cpuinfo.SDL_GetNumLogicalCPUCores() < 1) return error.NoCpu;

    try zplatform.init.init(.{ .video = true });
    defer zplatform.init.quit();

    // A raw call reports failure SDL's way, here as null, and
    // `zplatform.lastError()` reads SDL's message.
    const raw_window = c.video.SDL_CreateWindow("Raw", 320, 240, 0) orelse return error.SdlFailed;
    // A handle is SDL's pointer, so it crosses either way for nothing.
    const window = zplatform.video.Window.fromRaw(raw_window);
    defer window.destroy();
    if (window.toRaw() != raw_window) return error.Unexpected;
}
// --- README:raw ---
