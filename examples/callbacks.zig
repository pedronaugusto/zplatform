//! An app made of SDL's callbacks, the shape a phone needs, and a desktop
//! takes too: a square that follows a finger or the mouse. The build runs it
//! on SDL's dummy video driver and the software renderer, where it ends after
//! its frames; on a phone it runs until the system ends it.
const builtin = @import("builtin");
const zplatform = @import("zplatform");

// --- README:callbacks ---
const app = zplatform.app;
const events = zplatform.events;
const render = zplatform.render;
const video = zplatform.video;

const Square = struct {
    window: *video.Window,
    renderer: *render.Renderer,
    x: f32 = 160,
    y: f32 = 240,
    frames: u32 = 0,

    pub fn init(_: void) !Square {
        try zplatform.init(.{ .video = true });
        const made = try render.createWindowAndRenderer(.{
            .title = "zplatform",
            .width = 640,
            .height = 480,
            .flags = .{ .resizable = true, .high_pixel_density = true },
        }, .{});
        return .{ .window = made.window, .renderer = made.renderer };
    }

    pub fn event(self: *Square, got: *const events.Event) !app.Flow {
        switch (got.kind()) {
            .quit => return .success,
            // SDL gives a finger's touches as the mouse's too.
            .mouse_motion => |mouse| self.moveTo(mouse.x, mouse.y),
            .mouse_button_down => |mouse| self.moveTo(mouse.x, mouse.y),
            .render_device_lost => return error.RendererLost,
            else => {},
        }
        return .@"continue";
    }

    pub fn iterate(self: *Square) !app.Flow {
        const renderer = self.renderer;
        // The mouse is in the window's units, and a phone has two or three
        // pixels to each.
        const density = try self.window.getPixelDensity();
        try renderer.setScale(density, density);
        try renderer.setDrawColor(.{ .r = 16, .g = 16, .b = 24, .a = 255 });
        try renderer.clear();
        try renderer.setDrawColor(.{ .r = 240, .g = 200, .b = 80, .a = 255 });
        try renderer.renderFillRect(.{ .x = self.x - 40, .y = self.y - 40, .w = 80, .h = 80 });
        try renderer.present();
        // An app runs until `.quit`; on a desktop this one also stops after
        // 120 frames.
        self.frames += 1;
        return if (!app.main_needed and self.frames == 120) .success else .@"continue";
    }

    pub fn quit(self: *Square, _: app.Outcome) void {
        self.renderer.destroy();
        self.window.destroy();
    }

    fn moveTo(self: *Square, x: f32, y: f32) void {
        self.x = x;
        self.y = y;
    }
};

pub fn main() !void {
    try app.runMain(start);
}

fn start() !void {
    try app.run(Square, {});
}

// Android has no `main`: SDL's Java calls the library's `SDL_main`.
comptime {
    if (builtin.target.abi.isAndroid()) app.exportMain(start, .{});
}
// --- README:callbacks ---
