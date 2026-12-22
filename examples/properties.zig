//! Properties: creation options that have no field, an object's own
//! details, and the app's own values. The build runs it on SDL's dummy
//! video driver.
const zplatform = @import("zplatform");

// --- README:properties ---
pub fn main() !void {
    try zplatform.init(.{ .video = true });
    defer zplatform.quit();

    // SDL's own names, as enum literals: the type comes from the name's last
    // word, so a misspelt name or a wrong value does not compile.
    const props = try zplatform.Properties.create();
    defer props.destroy();
    // An option the window's fields do not have: on Wayland, a surface for
    // EGL without SDL's OpenGL. Other systems ignore it.
    try props.set(.SDL_PROP_WINDOW_CREATE_WAYLAND_CREATE_EGL_WINDOW_BOOLEAN, true);
    const window = try zplatform.video.createWindow(.{
        .title = "Properties",
        .width = 800,
        .height = 600,
        .flags = .{ .resizable = true },
        .props = props,
    });
    defer window.destroy();

    // An object's details are read the same way: here how far above SDR
    // white the window can draw, 1.0 on a display without HDR.
    const details = try window.getProperties();
    const headroom = details.get(.SDL_PROP_WINDOW_HDR_HEADROOM_FLOAT, 1.0);
    if (headroom < 1.0) return error.Unexpected;

    // The app's own names are strings, typed by the method.
    try props.setNumber("app.level", 3);
    if (props.getNumber("app.level", 0) != 3) return error.Unexpected;
}
// --- README:properties ---
