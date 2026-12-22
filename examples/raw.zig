//! The raw layer: SDL as its headers declare it, for a program that already
//! calls SDL so, and how a handle crosses to the Zig API and back.
const zplatform = @import("zplatform");

// --- README:raw ---
const c = zplatform.c;

pub fn main() !void {
    try zplatform.init.init(.{ .video = true });
    defer zplatform.init.quit();

    // SDL as its headers declare it, one namespace per header. A raw call
    // reports failure SDL's way, here as null, and `zplatform.lastError()`
    // reads SDL's message.
    const raw_window = c.video.SDL_CreateWindow("Raw", 320, 240, 0) orelse return error.SdlFailed;

    // A handle is SDL's pointer, so it crosses either way for nothing, and
    // both layers can use the one window.
    const window = zplatform.video.Window.fromRaw(raw_window);
    defer window.destroy();
    try window.setTitle("From the API");
    if (!c.video.SDL_SetWindowSize(window.toRaw(), 640, 480)) return error.SdlFailed;
}
// --- README:raw ---
