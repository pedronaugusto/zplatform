//! What a project that depends on zplatform writes, built through
//! `b.dependency` with nothing fetched (preflight's consumer check), and run:
//! a window on SDL's dummy video driver, one frame drawn with the software
//! renderer and read back, and an event of the app's own pushed and polled.
//! It exits 0 when each of them did what SDL says, and fails naming the one
//! that did not.
const zplatform = @import("zplatform");

const c = zplatform.c;
const events = zplatform.events;
const render = zplatform.render;

const color: zplatform.pixels.Color = .{ .r = 240, .g = 200, .b = 80, .a = 255 };

pub fn main() !void {
    // The SDL this program links is the one zplatform built: the version
    // its header states.
    if (c.version.SDL_GetVersion() != c.version.SDL_VERSION) return error.UnexpectedSdlVersion;

    // Headless on every host: the dummy video driver and the software
    // renderer, chosen before SDL starts, over whatever the environment says.
    try zplatform.hints.set(c.hints.SDL_HINT_VIDEO_DRIVER, "dummy", .{ .priority = .override });
    try zplatform.hints.set(c.hints.SDL_HINT_RENDER_DRIVER, "software", .{ .priority = .override });
    try zplatform.init(.{ .video = true });
    defer zplatform.quit();

    // A window and its renderer, and a frame: cleared, a rectangle filled,
    // read back before `present`, then presented.
    const made = try render.createWindowAndRenderer(.{ .title = "consumer", .width = 64, .height = 48 }, .{});
    defer made.window.destroy();
    defer made.renderer.destroy();
    const renderer = made.renderer;
    try renderer.setDrawColor(.{ .r = 0, .g = 0, .b = 0, .a = 255 });
    try renderer.clear();
    try renderer.setDrawColor(color);
    try renderer.renderFillRect(.{ .x = 8, .y = 8, .w = 16, .h = 16 });
    const frame = try renderer.readPixels(null);
    defer frame.destroy();
    const inside = try frame.readPixel(12, 12);
    const outside = try frame.readPixel(40, 40);
    if (inside.r != color.r or inside.g != color.g or inside.b != color.b) return error.FrameNotDrawn;
    if (outside.r != 0 or outside.g != 0 or outside.b != 0) return error.FrameNotCleared;
    try renderer.present();

    // An event of the app's own, pushed and polled back.
    const range = events.register(1) orelse return error.NoEventType;
    var pushed: events.Event = .zero;
    pushed.user.type = @backingInt(range.first);
    pushed.user.code = 42;
    try events.push(&pushed);
    var buffer: [64]events.Event = undefined;
    var batch = try events.drain(&buffer);
    const polled = while (batch.next()) |event| switch (event.kind()) {
        .user => |user| if (user.type == pushed.user.type and user.code == 42) break true,
        else => {},
    } else false;
    if (!polled) return error.EventNotPolled;
}
