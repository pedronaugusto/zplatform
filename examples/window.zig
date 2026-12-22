//! A window, its renderer and an event loop. The build runs it on SDL's
//! dummy video driver and the software renderer, where it draws its frames
//! and exits.
const zplatform = @import("zplatform");

// --- README:window ---
const events = zplatform.events;
const render = zplatform.render;

pub fn main() !void {
    try zplatform.init(.{ .video = true });
    defer zplatform.quit();

    const made = try render.createWindowAndRenderer(.{
        .title = "zplatform",
        .width = 640,
        .height = 480,
        .flags = .{ .resizable = true },
    }, .{});
    defer made.window.destroy();
    defer made.renderer.destroy();
    const renderer = made.renderer;

    var buffer: [64]events.Event = undefined;
    var x: f32 = 0;
    // A real loop runs until `.quit`; this one also stops after 120 frames.
    for (0..120) |_| {
        var batch = try events.drain(&buffer);
        while (batch.next()) |event| switch (event.kind()) {
            .quit => return,
            .key_down => |key| if (key.scancode == .escape) return,
            .render_device_lost => return error.RendererLost,
            else => {},
        };
        try renderer.setDrawColor(.{ .r = 16, .g = 16, .b = 24, .a = 255 });
        try renderer.clear();
        try renderer.setDrawColor(.{ .r = 240, .g = 200, .b = 80, .a = 255 });
        try renderer.renderFillRect(.{ .x = x, .y = 200, .w = 80, .h = 80 });
        try renderer.renderDebugText(8, 8, "zplatform");
        try renderer.present();
        x = @mod(x + 4, 640);
    }
}
// --- README:window ---
