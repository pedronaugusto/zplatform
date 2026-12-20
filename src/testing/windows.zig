//! Windows for tests on the offscreen driver.
//!
//! On macOS SDL gives every window OpenGL unless it asks for another
//! graphics API or says its context is external. The offscreen driver's
//! OpenGL is EGL, which macOS does not have, so there `SDL_CreateWindow`
//! fails with "Could not initialize OpenGL / GLES library". These windows
//! say their context is external, which changes nothing else off Android,
//! and so open everywhere the offscreen driver runs.

const properties = @import("../properties.zig");
const video = @import("../video.zig");

/// A window of `w` by `h` with `flags`, as `video.createWindow` makes one,
/// with no graphics API forced on it.
pub fn create(title: [:0]const u8, w: i64, h: i64, flags: video.WindowFlags) !*video.Window {
    return createIn(null, 0, 0, title, w, h, flags);
}

/// A popup of `parent`, as `video.createPopupWindow` makes one, with no
/// graphics API forced on it.
pub fn popup(parent: *video.Window, x: i64, y: i64, w: i64, h: i64, flags: video.WindowFlags) !*video.Window {
    return createIn(parent, x, y, "", w, h, flags);
}

fn createIn(parent: ?*video.Window, x: i64, y: i64, title: [:0]const u8, w: i64, h: i64, flags: video.WindowFlags) !*video.Window {
    const props = try properties.Properties.create();
    defer props.destroy();
    try props.set(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, title);
    try props.set(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, w);
    try props.set(.SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER, h);
    // safe: SDL reads the number back as SDL_WindowFlags, the same 64 bits.
    try props.set(.SDL_PROP_WINDOW_CREATE_FLAGS_NUMBER, @as(i64, @bitCast(@backingInt(flags))));
    try props.set(.SDL_PROP_WINDOW_CREATE_EXTERNAL_GRAPHICS_CONTEXT_BOOLEAN, true);
    if (parent) |window| {
        try props.set(.SDL_PROP_WINDOW_CREATE_PARENT_POINTER, window.toRaw());
        try props.set(.SDL_PROP_WINDOW_CREATE_X_NUMBER, x);
        try props.set(.SDL_PROP_WINDOW_CREATE_Y_NUMBER, y);
    }
    return video.createWindowWithProperties(props);
}
