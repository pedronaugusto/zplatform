//! Windows for tests on the offscreen driver.
//!
//! On macOS SDL gives every window OpenGL unless it asks for another
//! graphics API or says its context is external. The offscreen driver's
//! OpenGL is EGL, which macOS does not have, so there creating one
//! fails with "Could not initialize OpenGL / GLES library". These windows
//! say their context is external, which changes nothing else off Android,
//! and so open everywhere the offscreen driver runs.

const video = @import("../video.zig");

/// A window of `w` by `h` with `flags`, as `video.createWindow` makes one,
/// with no graphics API forced on it.
pub fn create(title: [:0]const u8, w: c_int, h: c_int, flags: video.WindowFlags) !*video.Window {
    return video.createWindow(.{ .title = title, .width = w, .height = h, .flags = flags, .external_graphics_context = true });
}

/// An ordinary window of `w` by `h` that is a child of `parent`, with no
/// graphics API forced on it. The offscreen driver has no popups.
pub fn child(parent: *video.Window, w: c_int, h: c_int) !*video.Window {
    return video.createWindow(.{ .width = w, .height = h, .parent = parent, .external_graphics_context = true });
}
