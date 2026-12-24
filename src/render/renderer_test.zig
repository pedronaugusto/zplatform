const std = @import("std");
const c = @import("../c.zig");
const err = @import("../error.zig");
const init = @import("../init.zig");
const IoStream = @import("../iostream.zig").IoStream;
const pixels = @import("../pixels.zig");
const properties = @import("../properties.zig");
const render = @import("../render.zig");
const surface = @import("../surface.zig");
const headless = @import("../testing/headless.zig");
const windows = @import("../testing/windows.zig");

const Renderer = render.Renderer;
const Texture = render.Texture;
const Surface = surface.Surface;
const Color = pixels.Color;
const FColor = pixels.FColor;
const Rect = c.rect.SDL_Rect;
const FRect = c.rect.SDL_FRect;
const FPoint = c.rect.SDL_FPoint;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const black: Color = .{ .r = 0, .g = 0, .b = 0, .a = 255 };
const red: Color = .{ .r = 255, .g = 0, .b = 0, .a = 255 };
const green: Color = .{ .r = 0, .g = 255, .b = 0, .a = 255 };
const blue: Color = .{ .r = 0, .g = 0, .b = 255, .a = 255 };
const white: Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };

/// A software renderer over a 16x16 ARGB8888 surface, cleared to black.
const Fixture = struct {
    target: *Surface,
    renderer: *Renderer,

    fn start() !Fixture {
        try headless.setUp();
        const target = try Surface.create(16, 16, .argb8888);
        errdefer target.destroy();
        const renderer = try render.createSoftwareRenderer(target);
        errdefer renderer.destroy();
        try renderer.setDrawColor(black);
        try renderer.clear();
        return .{ .target = target, .renderer = renderer };
    }

    fn finish(self: Fixture) void {
        self.renderer.destroy();
        self.target.destroy();
    }

    /// The color at `x`, `y` of the current target.
    fn at(self: Fixture, x: c_int, y: c_int) !Color {
        const read = try self.renderer.readPixels(.{ .x = x, .y = y, .w = 1, .h = 1 });
        defer read.destroy();
        return read.readPixel(0, 0);
    }
};

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    const message = err.lastError();
    if (std.mem.find(u8, message, needle) == null) {
        std.debug.print("SDL's message \"{s}\" does not contain \"{s}\"\n", .{ message, needle });
        return error.TestUnexpectedMessage;
    }
}

/// A texture of `w` by `h` filled from `colors`, row by row, sampled
/// nearest.
fn textureOf(renderer: *Renderer, w: c_int, h: c_int, colors: []const Color) !*Texture {
    const image = try Surface.create(w, h, .argb8888);
    defer image.destroy();
    for (colors, 0..) |color, i| {
        const index: c_int = @intCast(i); // safe: the test's images hold a handful of pixels.
        try image.writePixel(@mod(index, w), @divTrunc(index, w), color);
    }
    const texture = try renderer.createTextureFromSurface(image);
    errdefer texture.destroy();
    try texture.setScaleMode(.nearest);
    return texture;
}

test "enums and the vertex reach SDL as SDL's own values and layout" {
    try headless.setUp();
    try expectEqual(c.render.SDL_TEXTUREACCESS_TARGET, @backingInt(render.TextureAccess.target));
    try expectEqual(c.render.SDL_TEXTURE_ADDRESS_WRAP, @backingInt(render.TextureAddressMode.wrap));
    try expectEqual(c.render.SDL_LOGICAL_PRESENTATION_INTEGER_SCALE, @backingInt(render.LogicalPresentation.integer_scale));
    try expectEqual(c.render.SDL_RENDERER_VSYNC_ADAPTIVE, @backingInt(render.VSync.adaptive));
    try expectEqual(@as(c_int, 8), render.debug_text_font_character_size);
    try expectEqual(@as(usize, 32), @sizeOf(render.Vertex));
}

test "the draw state reads back what was set" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const r = f.renderer;
    try r.setDrawColor(.{ .r = 1, .g = 2, .b = 3, .a = 4 });
    try expectEqual(Color{ .r = 1, .g = 2, .b = 3, .a = 4 }, try r.getDrawColor());
    try r.setDrawColorFloat(.{ .r = 0.5, .g = 1.5, .b = 0, .a = 1 });
    try expectEqual(FColor{ .r = 0.5, .g = 1.5, .b = 0, .a = 1 }, try r.getDrawColorFloat());
    try expectEqual(@as(f32, 1), try r.getColorScale());
    try r.setColorScale(2);
    try expectEqual(@as(f32, 2), try r.getColorScale());
    try expectEqual(@import("../blend_mode.zig").BlendMode.none, try r.getDrawBlendMode());
    try r.setDrawBlendMode(.add);
    try expectEqual(@import("../blend_mode.zig").BlendMode.add, try r.getDrawBlendMode());
    try expectEqual(render.AddressModes{ .u = .auto, .v = .auto }, try r.getTextureAddressMode());
    try r.setTextureAddressMode(.{ .u = .wrap, .v = .clamp });
    try expectEqual(render.AddressModes{ .u = .wrap, .v = .clamp }, try r.getTextureAddressMode());
    try expectEqual(surface.ScaleMode.linear, try r.getDefaultTextureScaleMode());
    try r.setDefaultTextureScaleMode(.pixelart);
    try expectEqual(surface.ScaleMode.pixelart, try r.getDefaultTextureScaleMode());
    const texture = try r.createTexture(.{ .format = .argb8888, .width = 2, .height = 2 });
    defer texture.destroy();
    try expectEqual(surface.ScaleMode.pixelart, try texture.getScaleMode());
}

test "a renderer of a surface takes no VSync but none" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    try expectEqual(render.VSync.disabled, try f.renderer.getVSync());
    try f.renderer.setVSync(.disabled);
    try expectError(error.SdlFailed, f.renderer.setVSync(@fromBackingInt(1)));
    try expectMessage("not supported");
    try expectError(error.SdlFailed, f.renderer.setVSync(.adaptive));
}

test "the viewport, the clip rectangle and the scale move and limit drawing" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const r = f.renderer;
    try expect(!r.viewportSet());
    try expectEqual(Rect{ .x = 0, .y = 0, .w = 16, .h = 16 }, try r.getViewport());
    try expectEqual(Rect{ .x = 0, .y = 0, .w = 16, .h = 16 }, try r.getSafeArea());
    try r.setViewport(.{ .x = 4, .y = 4, .w = 8, .h = 8 });
    try expect(r.viewportSet());
    try expectEqual(Rect{ .x = 4, .y = 4, .w = 8, .h = 8 }, try r.getViewport());
    try r.setDrawColor(red);
    try r.renderPoint(0, 0);
    try r.setViewport(null);
    try expect(!r.viewportSet());
    try expectEqual(red, try f.at(4, 4));
    try expectEqual(black, try f.at(0, 0));

    try expect(!r.clipEnabled());
    try r.setClipRect(.{ .x = 0, .y = 0, .w = 2, .h = 2 });
    try expect(r.clipEnabled());
    try expectEqual(Rect{ .x = 0, .y = 0, .w = 2, .h = 2 }, try r.getClipRect());
    try r.setDrawColor(green);
    try r.renderFillRect(null);
    try r.setClipRect(null);
    try expect(!r.clipEnabled());
    try expectEqual(green, try f.at(1, 1));
    try expectEqual(black, try f.at(2, 2));

    try expectEqual(render.Scale{ .x = 1, .y = 1 }, try r.getScale());
    try r.setScale(2, 2);
    try expectEqual(render.Scale{ .x = 2, .y = 2 }, try r.getScale());
    try r.setDrawColor(blue);
    try r.renderPoint(6, 6);
    try r.setScale(1, 1);
    try expectEqual(blue, try f.at(12, 12));
    try expectEqual(blue, try f.at(13, 13));
    try expectEqual(black, try f.at(14, 14));
}

test "a logical size scales drawing and converts coordinates both ways" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const r = f.renderer;
    try expectEqual(render.Logical{ .w = 0, .h = 0, .mode = .disabled }, try r.getLogicalPresentation());
    try r.setLogicalPresentation(8, 8, .stretch);
    try expectEqual(render.Logical{ .w = 8, .h = 8, .mode = .stretch }, try r.getLogicalPresentation());
    try expectEqual(FRect{ .x = 0, .y = 0, .w = 16, .h = 16 }, try r.getLogicalPresentationRect());
    try expectEqual(FPoint{ .x = 4, .y = 4 }, try r.coordinatesFromWindow(.{ .x = 8, .y = 8 }));
    try expectEqual(FPoint{ .x = 8, .y = 8 }, try r.coordinatesToWindow(.{ .x = 4, .y = 4 }));
    try r.setDrawColor(red);
    try r.renderFillRect(.{ .x = 1, .y = 1, .w = 1, .h = 1 });
    try r.present();
    try expectEqual(red, try f.target.readPixel(2, 2));
    try expectEqual(red, try f.target.readPixel(3, 3));
    try expectEqual(black, try f.target.readPixel(4, 4));
    try r.setLogicalPresentation(0, 0, .disabled);
}

test "points, lines and rectangles draw from slices" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const r = f.renderer;
    try r.setDrawColor(red);
    try r.renderPoints(&.{ .{ .x = 0, .y = 0 }, .{ .x = 15, .y = 15 } });
    try r.setDrawColor(green);
    try r.renderLines(&.{ .{ .x = 2, .y = 2 }, .{ .x = 8, .y = 2 }, .{ .x = 8, .y = 6 } });
    try r.setDrawColor(blue);
    try r.renderRect(.{ .x = 10, .y = 10, .w = 4, .h = 4 });
    try r.renderRects(&.{.{ .x = 0, .y = 10, .w = 3, .h = 3 }});
    try r.setDrawColor(white);
    try r.renderFillRects(&.{ .{ .x = 4, .y = 12, .w = 2, .h = 2 }, .{ .x = 7, .y = 12, .w = 1, .h = 1 } });
    try r.renderPoints(&.{});
    try expectEqual(red, try f.at(0, 0));
    try expectEqual(red, try f.at(15, 15));
    try expectEqual(green, try f.at(5, 2));
    try expectEqual(green, try f.at(8, 5));
    try expectEqual(black, try f.at(5, 3));
    try expectEqual(blue, try f.at(10, 10));
    try expectEqual(blue, try f.at(13, 13));
    try expectEqual(black, try f.at(11, 11));
    try expectEqual(blue, try f.at(2, 12));
    try expectEqual(white, try f.at(5, 13));
    try expectEqual(white, try f.at(7, 12));
    // The outline of the whole target, for null.
    try r.setDrawColor(green);
    try r.renderRect(null);
    try expectEqual(green, try f.at(0, 15));
}

test "a texture copy rotates, flips, maps affinely, tiles and draws as a nine-grid" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const r = f.renderer;
    const quad = try textureOf(r, 2, 2, &.{ red, green, blue, white });
    defer quad.destroy();

    // Mirrored left to right: green, red on top.
    try r.renderTextureRotated(quad, null, .{ .x = 0, .y = 0, .w = 2, .h = 2 }, 0, null, .horizontal);
    try expectEqual(green, try f.at(0, 0));
    try expectEqual(red, try f.at(1, 0));
    // A half turn: white top left.
    try r.renderTextureRotated(quad, null, .{ .x = 4, .y = 0, .w = 2, .h = 2 }, 180, null, .none);
    try expectEqual(white, try f.at(4, 0));
    try expectEqual(red, try f.at(5, 1));
    // The affine map of its own corners is a plain copy.
    try r.renderTextureAffine(quad, null, .{ .x = 8, .y = 0 }, .{ .x = 10, .y = 0 }, .{ .x = 8, .y = 2 });
    try expectEqual(red, try f.at(8, 0));
    try expectEqual(white, try f.at(9, 1));
    // Tiled twice each way.
    try r.renderTextureTiled(quad, null, 1, .{ .x = 0, .y = 4, .w = 4, .h = 4 });
    try expectEqual(red, try f.at(0, 4));
    try expectEqual(red, try f.at(2, 4));
    try expectEqual(white, try f.at(3, 7));

    // A 3x3 grid: the corners keep their texel, the rest stretch or tile.
    const grid = try textureOf(r, 3, 3, &.{ red, white, green, white, white, white, blue, white, red });
    defer grid.destroy();
    try r.renderTexture9Grid(grid, null, .{ .x = 8, .y = 8, .w = 6, .h = 6 }, .{ .left = 1, .right = 1, .top = 1, .bottom = 1 });
    try expectEqual(red, try f.at(8, 8));
    try expectEqual(green, try f.at(13, 8));
    try expectEqual(blue, try f.at(8, 13));
    try expectEqual(red, try f.at(13, 13));
    try expectEqual(white, try f.at(10, 10));
    try r.renderTexture9Grid(grid, null, .{ .x = 0, .y = 10, .w = 5, .h = 5 }, .{ .left = 1, .right = 1, .top = 1, .bottom = 1, .tile_scale = 1 });
    try expectEqual(red, try f.at(0, 10));
    try expectEqual(green, try f.at(4, 10));
    try expectEqual(white, try f.at(2, 12));
    // Only a tiled grid has a tile's scale, which SDL refuses at 0.
    try expectError(error.SdlFailed, r.renderTexture9Grid(grid, null, null, .{ .left = 1, .right = 1, .top = 1, .bottom = 1, .tile_scale = 0 }));
    try expectMessage("scale");
}

test "geometry draws triangles from vertices, with indices and a texture" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const r = f.renderer;
    const solid: FColor = .{ .r = 1, .g = 0, .b = 0, .a = 1 };
    const quad = [_]render.Vertex{
        .{ .position = .{ .x = 0, .y = 0 }, .color = solid, .tex_coord = .{ .x = 0, .y = 0 } },
        .{ .position = .{ .x = 8, .y = 0 }, .color = solid, .tex_coord = .{ .x = 1, .y = 0 } },
        .{ .position = .{ .x = 8, .y = 8 }, .color = solid, .tex_coord = .{ .x = 1, .y = 1 } },
        .{ .position = .{ .x = 0, .y = 8 }, .color = solid, .tex_coord = .{ .x = 0, .y = 1 } },
    };
    try r.renderGeometry(null, &quad, &.{ 0, 1, 2, 0, 2, 3 });
    try expectEqual(red, try f.at(1, 1));
    try expectEqual(red, try f.at(6, 6));
    try expectEqual(black, try f.at(9, 9));

    // Textured: white vertices leave the texels as they are.
    const lit: FColor = .{ .r = 1, .g = 1, .b = 1, .a = 1 };
    var textured = quad;
    for (&textured) |*v| {
        v.color = lit;
        v.position.x += 8;
        v.position.y += 8;
    }
    const texture = try textureOf(r, 2, 2, &.{ green, blue, white, red });
    defer texture.destroy();
    try r.renderGeometry(texture, &textured, &.{ 0, 1, 2, 0, 2, 3 });
    try expectEqual(green, try f.at(9, 9));
    try expectEqual(red, try f.at(14, 14));

    // Without indices, three vertices to a triangle.
    try r.setDrawColor(black);
    try r.clear();
    try r.renderGeometry(null, quad[0..3], null);
    try expectEqual(red, try f.at(6, 1));
    try expectEqual(black, try f.at(1, 6));
}

test "geometry refuses a count that is not a multiple of 3 and an index past the vertices" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const v: render.Vertex = .{ .position = .{ .x = 0, .y = 0 }, .color = .{ .r = 1, .g = 1, .b = 1, .a = 1 }, .tex_coord = .{ .x = 0, .y = 0 } };
    const four = [_]render.Vertex{ v, v, v, v };
    try expectError(error.SdlFailed, f.renderer.renderGeometry(null, &four, null));
    try expectMessage("num_vertices");
    try expectError(error.SdlFailed, f.renderer.renderGeometry(null, four[0..3], &.{ 0, 1, 3 }));
    try expectMessage("out of bounds");
    try expectError(error.SdlFailed, f.renderer.renderGeometryRaw(
        null,
        .fields(render.Vertex, &four, "position"),
        .fields(render.Vertex, &four, "color"),
        null,
        3,
        .{ .u8 = &.{ 0, 1, 7 } },
    ));
    try expectMessage("out of bounds");
}

test "raw geometry reads interleaved vertices at their stride, one color for all, an array of its own, and 16-bit indices" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    // The caller's own layout: a tag and a position, 12 bytes a vertex.
    const Point = struct { tag: u32, at: FPoint };
    const points = [_]Point{
        .{ .tag = 0, .at = .{ .x = 0, .y = 0 } }, .{ .tag = 1, .at = .{ .x = 8, .y = 0 } },
        .{ .tag = 2, .at = .{ .x = 8, .y = 8 } }, .{ .tag = 3, .at = .{ .x = 0, .y = 8 } },
    };
    const one_color: FColor = .{ .r = 0, .g = 0, .b = 1, .a = 1 };
    const xy: render.Points = .fields(Point, &points, "at");
    try expectEqual(@as(c_int, @sizeOf(Point)), xy.stride);
    try f.renderer.renderGeometryRaw(
        null,
        xy,
        .repeated(&one_color),
        null,
        points.len,
        .{ .u16 = &.{ 0, 1, 2, 0, 2, 3 } },
    );
    try expectEqual(blue, try f.at(1, 1));
    try expectEqual(blue, try f.at(6, 6));
    try expectEqual(black, try f.at(9, 9));

    // Textured, with the coordinates in an array of their own.
    const texture = try textureOf(f.renderer, 1, 1, &.{green});
    defer texture.destroy();
    const white_color: FColor = .{ .r = 1, .g = 1, .b = 1, .a = 1 };
    const uv = [_]FPoint{ .{ .x = 0, .y = 0 }, .{ .x = 1, .y = 0 }, .{ .x = 1, .y = 1 } };
    try f.renderer.renderGeometryRaw(texture, xy, .repeated(&white_color), .items(&uv), 3, .none);
    try expectEqual(green, try f.at(6, 1));
    // No vertices draw nothing, through attributes of nothing.
    try f.renderer.renderGeometryRaw(null, .items(&.{}), .items(&.{}), null, 0, .none);
    try expectEqual(green, try f.at(6, 1));
}

test "debug text draws glyphs in the draw color, formatted by Zig" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const r = f.renderer;
    try r.setDrawColor(white);
    try r.renderDebugText(0, 0, "#");
    var lit: usize = 0;
    for (0..8) |y| for (0..8) |x| {
        // safe: x and y are below 8.
        if (std.meta.eql(white, try f.at(@intCast(x), @intCast(y)))) lit += 1;
    };
    try expect(lit > 0);
    try r.setDrawColor(black);
    try r.clear();
    try r.setDrawColor(red);
    try r.renderDebugTextFormat(8, 8, "{d}", .{8});
    var any = false;
    for (8..16) |y| for (8..16) |x| {
        // safe: x and y are below 16.
        any = any or std.meta.eql(red, try f.at(@intCast(x), @intCast(y)));
    };
    try expect(any);
}

test "a target texture takes drawing, reads back, and copies to the output" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const r = f.renderer;
    try expectEqual(@as(?*Texture, null), r.getTarget());
    const target = try r.createTexture(.{ .format = .argb8888, .access = .target, .width = 4, .height = 4 });
    defer target.destroy();
    try r.setTarget(target);
    try expectEqual(@as(?*Texture, target), r.getTarget());
    try expectEqual(@import("../video.zig").Size{ .w = 4, .h = 4 }, try r.getCurrentOutputSize());
    // The software renderer reads its output size from the surface it
    // draws to, the target's while one is set; other renderers give the
    // output's.
    try expectEqual(@import("../video.zig").Size{ .w = 4, .h = 4 }, try r.getOutputSize());
    try r.setDrawColor(green);
    try r.clear();
    try expectEqual(green, try f.at(3, 3));
    try r.setTarget(null);
    try expectEqual(@as(?*Texture, null), r.getTarget());
    try expectEqual(@import("../video.zig").Size{ .w = 16, .h = 16 }, try r.getOutputSize());
    try r.renderTexture(target, null, .{ .x = 0, .y = 0, .w = 4, .h = 4 });
    try expectEqual(green, try f.at(2, 2));
    try expectEqual(black, try f.at(4, 4));

    const static = try r.createTexture(.{ .format = .argb8888, .width = 4, .height = 4 });
    defer static.destroy();
    try expectError(error.SdlFailed, r.setTarget(static));
}

test "a texture's format, size, access and modulation read back" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const texture = try f.renderer.createTexture(.{ .format = .argb8888, .access = .streaming, .width = 5, .height = 3 });
    defer texture.destroy();
    try expectEqual(pixels.Format.argb8888, texture.getFormat());
    try expectEqual(@as(c_int, 5), texture.getWidth());
    try expectEqual(@as(c_int, 3), texture.getHeight());
    try expectEqual(render.FSize{ .w = 5, .h = 3 }, try texture.getSize());
    try expectEqual(f.renderer, try texture.getRenderer());
    try expectEqual(Texture.fromRaw(texture.toRaw()), texture);
    const props = try texture.getProperties();
    try expectEqual(@as(i64, c.render.SDL_TEXTUREACCESS_STREAMING), props.get(.SDL_PROP_TEXTURE_ACCESS_NUMBER, -1));
    try expectEqual(@as(i64, 5), props.get(.SDL_PROP_TEXTURE_WIDTH_NUMBER, -1));

    try expectEqual(pixels.Rgb{ .r = 255, .g = 255, .b = 255 }, try texture.getColorMod());
    try texture.setColorMod(10, 20, 30);
    try expectEqual(pixels.Rgb{ .r = 10, .g = 20, .b = 30 }, try texture.getColorMod());
    try texture.setColorModFloat(0.5, 0.25, 2);
    try expectEqual(render.FRgb{ .r = 0.5, .g = 0.25, .b = 2 }, try texture.getColorModFloat());
    try expectEqual(@as(u8, 255), try texture.getAlphaMod());
    try texture.setAlphaMod(128);
    try expectEqual(@as(u8, 128), try texture.getAlphaMod());
    try texture.setAlphaModFloat(0.25);
    try expectEqual(@as(f32, 0.25), try texture.getAlphaModFloat());
    try expectEqual(@import("../blend_mode.zig").BlendMode.blend, try texture.getBlendMode());
    try texture.setBlendMode(.mod);
    try expectEqual(@import("../blend_mode.zig").BlendMode.mod, try texture.getBlendMode());
    try texture.setScaleMode(.nearest);
    try expectEqual(surface.ScaleMode.nearest, try texture.getScaleMode());
}

test "a texture's color modulation multiplies what it draws" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const texture = try textureOf(f.renderer, 1, 1, &.{white});
    defer texture.destroy();
    try texture.setColorMod(255, 0, 0);
    try f.renderer.renderTexture(texture, null, .{ .x = 0, .y = 0, .w = 1, .h = 1 });
    try expectEqual(red, try f.at(0, 0));
}

test "creating a texture fails for no size and for too large a size" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const r = f.renderer;
    try expectError(error.SdlFailed, r.createTexture(.{ .format = .argb8888, .width = 0, .height = 4 }));
    try expectMessage("dimensions");
    const props = try r.getProperties();
    const max: c_int = @intCast(props.get(.SDL_PROP_RENDERER_MAX_TEXTURE_SIZE_NUMBER, 0)); // safe: SDL's largest texture side is an int.
    if (max > 0) try expectError(error.SdlFailed, r.createTexture(.{ .format = .argb8888, .width = max + 1, .height = 1 }));
}

test "a set field wins over props, an unset one leaves it" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const r = f.renderer;
    const props = try properties.Properties.create();
    defer props.destroy();
    try props.set(.SDL_PROP_TEXTURE_CREATE_FORMAT_NUMBER, c.pixels.SDL_PIXELFORMAT_ABGR8888);
    try props.set(.SDL_PROP_TEXTURE_CREATE_ACCESS_NUMBER, c.render.SDL_TEXTUREACCESS_TARGET);
    try props.set(.SDL_PROP_TEXTURE_CREATE_WIDTH_NUMBER, 60);

    const left = try r.createTexture(.{ .width = 6, .height = 2, .props = props });
    defer left.destroy();
    try expectEqual(pixels.Format.abgr8888, left.getFormat());
    try expectEqual(@as(c_int, 6), left.getWidth());
    try expectEqual(@as(c_int, 2), left.getHeight());
    // Only a texture with target access can be one.
    try r.setTarget(left);
    try r.setTarget(null);

    const set = try r.createTexture(.{ .format = .argb8888, .access = .streaming, .width = 6, .height = 2, .props = props });
    defer set.destroy();
    try expectEqual(pixels.Format.argb8888, set.getFormat());
    const details = try set.getProperties();
    try expectEqual(@as(i64, c.render.SDL_TEXTUREACCESS_STREAMING), details.get(.SDL_PROP_TEXTURE_ACCESS_NUMBER, -1));

    // The caller's group is as it was.
    try expectEqual(@as(i64, 60), props.get(.SDL_PROP_TEXTURE_CREATE_WIDTH_NUMBER, 0));
    try expect(!props.has(c.render.SDL_PROP_TEXTURE_CREATE_HEIGHT_NUMBER));
}

test "a texture's options reach it: the palette, the colorspace and the HDR levels" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const palette = try pixels.Palette.create(2);
    defer palette.destroy();
    const indexed = try f.renderer.createTexture(.{ .format = .index8, .width = 2, .height = 1, .palette = palette });
    defer indexed.destroy();
    try expectEqual(@as(?*pixels.Palette, palette), indexed.getPalette());

    const linear = try f.renderer.createTexture(.{ .format = .argb8888, .width = 2, .height = 1, .colorspace = .srgb_linear, .sdr_white_point = 2, .hdr_headroom = 4 });
    defer linear.destroy();
    const details = try linear.getProperties();
    try expectEqual(@as(i64, c.pixels.SDL_COLORSPACE_SRGB_LINEAR), details.get(.SDL_PROP_TEXTURE_COLORSPACE_NUMBER, 0));
    try expectEqual(@as(f32, 2), details.get(.SDL_PROP_TEXTURE_SDR_WHITE_POINT_FLOAT, 0));
    try expectEqual(@as(f32, 4), details.get(.SDL_PROP_TEXTURE_HDR_HEADROOM_FLOAT, 0));
}

test "a palette sets on an indexed texture and colors what it draws, and is refused elsewhere" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const texture = try f.renderer.createTexture(.{ .format = .index8, .width = 2, .height = 1 });
    defer texture.destroy();
    try expectEqual(@as(?*pixels.Palette, null), texture.getPalette());
    const palette = try pixels.Palette.create(2);
    defer palette.destroy();
    palette.setColors(&.{ red, blue }, 0);
    try texture.setPalette(palette);
    try expectEqual(@as(?*pixels.Palette, palette), texture.getPalette());
    try texture.update(null, &.{ 1, 0 }, 2);
    try f.renderer.renderTexture(texture, null, .{ .x = 0, .y = 0, .w = 2, .h = 1 });
    try expectEqual(blue, try f.at(0, 0));
    try expectEqual(red, try f.at(1, 0));
    try texture.setPalette(null);
    try expectEqual(@as(?*pixels.Palette, null), texture.getPalette());

    const rgba = try f.renderer.createTexture(.{ .format = .argb8888, .width = 2, .height = 1 });
    defer rgba.destroy();
    try expectError(error.SdlFailed, rgba.setPalette(palette));
    try expectMessage("palettized");
}

test "update writes an area from the caller's bytes, and a sub-image of a larger one at its pitch" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const texture = try f.renderer.createTexture(.{ .format = .argb8888, .width = 4, .height = 4 });
    defer texture.destroy();
    try texture.setScaleMode(.nearest);
    // ARGB8888 is a 32-bit word: in memory, little-endian, B, G, R, A.
    const argb = struct {
        fn of(color: Color) u32 {
            return (@as(u32, color.a) << 24) | (@as(u32, color.r) << 16) | (@as(u32, color.g) << 8) | color.b;
        }
    }.of;
    var image: [16]u32 = @splat(argb(red));
    try texture.update(null, std.mem.sliceAsBytes(&image), 16);
    // A 2x2 corner of a 4-wide image, from its pixel at 2, 2: the slice
    // ends at the image's end, shorter than two whole rows of pitch.
    image[2 * 4 + 2] = argb(green);
    image[3 * 4 + 3] = argb(blue);
    const bytes = std.mem.sliceAsBytes(&image);
    try texture.update(.{ .x = 2, .y = 2, .w = 2, .h = 2 }, bytes[(2 * 4 + 2) * 4 ..], 16);
    try f.renderer.renderTexture(texture, null, .{ .x = 0, .y = 0, .w = 4, .h = 4 });
    try expectEqual(red, try f.at(0, 0));
    try expectEqual(green, try f.at(2, 2));
    try expectEqual(blue, try f.at(3, 3));
    // An area that misses the texture reads nothing.
    try texture.update(.{ .x = 10, .y = 10, .w = 2, .h = 2 }, &.{}, 8);
    // A pitch of 0 is SDL's to refuse.
    try expectError(error.SdlFailed, texture.update(null, std.mem.sliceAsBytes(&image), 0));
    try expectMessage("pitch");
}

test "YUV planes update a planar texture and an NV texture, and another format refuses them" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const iyuv = try f.renderer.createTexture(.{ .format = .iyuv, .width = 4, .height = 4 });
    defer iyuv.destroy();
    // Mid gray: Y 128, chroma neutral.
    const y_plane: [16]u8 = @splat(128);
    const chroma: [4]u8 = @splat(128);
    try iyuv.updateYuv(null, .{ .bytes = &y_plane, .pitch = 4 }, .{ .bytes = &chroma, .pitch = 2 }, .{ .bytes = &chroma, .pitch = 2 });
    try iyuv.updateYuv(.{ .x = 0, .y = 0, .w = 2, .h = 2 }, .{ .bytes = y_plane[0..6], .pitch = 4 }, .{ .bytes = chroma[0..1], .pitch = 2 }, .{ .bytes = chroma[0..1], .pitch = 2 });
    try f.renderer.renderTexture(iyuv, null, .{ .x = 0, .y = 0, .w = 4, .h = 4 });
    const gray = try f.at(1, 1);
    try expect(gray.r > 100 and gray.r < 160 and gray.r == gray.g and gray.g == gray.b);

    const nv12 = try f.renderer.createTexture(.{ .format = .nv12, .width = 4, .height = 4 });
    defer nv12.destroy();
    const uv: [8]u8 = @splat(128);
    try nv12.updateNv(null, .{ .bytes = &y_plane, .pitch = 4 }, .{ .bytes = &uv, .pitch = 4 });
    try f.renderer.renderTexture(nv12, null, .{ .x = 4, .y = 0, .w = 4, .h = 4 });
    try expectEqual(gray, try f.at(5, 1));

    // The whole planar image in one block, through update.
    var block: [16 + 4 + 4]u8 = @splat(128);
    try iyuv.update(null, &block, 4);

    const rgba = try f.renderer.createTexture(.{ .format = .argb8888, .width = 4, .height = 4 });
    defer rgba.destroy();
    try expectError(error.SdlFailed, rgba.updateYuv(null, .{ .bytes = &y_plane, .pitch = 4 }, .{ .bytes = &chroma, .pitch = 2 }, .{ .bytes = &chroma, .pitch = 2 }));
    try expectMessage("YV12 or IYUV");
    try expectError(error.SdlFailed, rgba.updateNv(null, .{ .bytes = &y_plane, .pitch = 4 }, .{ .bytes = &uv, .pitch = 4 }));
    try expectMessage("NV12");
}

test "an update between the pixels of a chroma pair is refused" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const bytes: [32]u8 = @splat(128);
    const nv12 = try f.renderer.createTexture(.{ .format = .nv12, .width = 4, .height = 4 });
    defer nv12.destroy();
    const y: Texture.Plane = .{ .bytes = &bytes, .pitch = 4 };
    const uv: Texture.Plane = .{ .bytes = &bytes, .pitch = 4 };
    try expectError(error.SdlFailed, nv12.updateNv(.{ .x = 0, .y = 1, .w = 4, .h = 3 }, y, uv));
    try expectMessage("chroma pair");
    try expectError(error.SdlFailed, nv12.updateNv(.{ .x = 1, .y = 0, .w = 3, .h = 4 }, y, uv));
    try expectError(error.SdlFailed, nv12.update(.{ .x = 3, .y = 3, .w = 1, .h = 1 }, &bytes, 4));
    try expectMessage("chroma pair");
    // An odd size, from an even start, is a pair cut by the area.
    try nv12.updateNv(.{ .x = 2, .y = 2, .w = 1, .h = 1 }, y, uv);
    try nv12.update(.{ .x = 2, .y = 2, .w = 1, .h = 1 }, &bytes, 4);
    // The start is the cut area's.
    try nv12.updateNv(.{ .x = -1, .y = -1, .w = 3, .h = 3 }, y, uv);

    const yuy2 = try f.renderer.createTexture(.{ .format = .yuy2, .width = 4, .height = 4 });
    defer yuy2.destroy();
    try expectError(error.SdlFailed, yuy2.update(.{ .x = 3, .y = 3, .w = 1, .h = 1 }, &bytes, 8));
    try expectMessage("chroma pair");
    try yuy2.update(.{ .x = 2, .y = 3, .w = 2, .h = 1 }, &bytes, 8);

    // A plane for each of U and V: an update starts anywhere.
    const iyuv = try f.renderer.createTexture(.{ .format = .iyuv, .width = 4, .height = 4 });
    defer iyuv.destroy();
    try iyuv.update(.{ .x = 3, .y = 3, .w = 1, .h = 1 }, &bytes, 4);
}

test "an update of a planar texture from an odd row puts each plane where updateYuv does" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const gray: [24]u8 = @splat(128);
    // 3 rows of Y at a pitch of 4, then 2 rows of each chroma plane at 2.
    const block: [20]u8 = @as([12]u8, @splat(160)) ++ [_]u8{ 90, 100, 110, 120 } ++ [_]u8{ 200, 190, 180, 170 };
    const y: Texture.Plane = .{ .bytes = block[0..12], .pitch = 4 };
    const first: Texture.Plane = .{ .bytes = block[12..16], .pitch = 2 };
    const second: Texture.Plane = .{ .bytes = block[16..20], .pitch = 2 };
    for ([_]pixels.Format{ .iyuv, .yv12 }) |format| {
        const whole = try f.renderer.createTexture(.{ .format = format, .width = 4, .height = 4 });
        defer whole.destroy();
        const planes = try f.renderer.createTexture(.{ .format = format, .width = 4, .height = 4 });
        defer planes.destroy();
        try whole.update(null, &gray, 4);
        try planes.update(null, &gray, 4);
        const area: Rect = .{ .x = 1, .y = 1, .w = 3, .h = 3 };
        try whole.update(area, &block, 4);
        // YV12 keeps V before U.
        const v_first = format == .yv12;
        try planes.updateYuv(area, y, if (v_first) second else first, if (v_first) first else second);
        try f.renderer.renderTexture(whole, null, .{ .x = 0, .y = 0, .w = 4, .h = 4 });
        try f.renderer.renderTexture(planes, null, .{ .x = 8, .y = 0, .w = 4, .h = 4 });
        for (0..16) |i| {
            const x: c_int = @intCast(i % 4); // safe: below 4.
            const row: c_int = @intCast(i / 4); // safe: below 4.
            try expectEqual(try f.at(x + 8, row), try f.at(x, row));
        }
    }
}

test "a lock hands out the area's pixels, and unlock uploads them" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const texture = try f.renderer.createTexture(.{ .format = .argb8888, .access = .streaming, .width = 4, .height = 4 });
    defer texture.destroy();
    try texture.setScaleMode(.nearest);
    const whole = try texture.lock(null);
    try expect(whole.pitch >= 16);
    // safe: pitch is at least a row, which the line above checks.
    try expectEqual(@as(usize, @intCast(3 * whole.pitch + 16)), whole.pixels.len);
    for (0..4) |row| {
        // safe: the pitch is positive and small.
        const start = row * @as(usize, @intCast(whole.pitch));
        @memcpy(whole.pixels[start..][0..16], std.mem.sliceAsBytes(&[4]u32{ 0xFFFF0000, 0xFFFF0000, 0xFFFF0000, 0xFFFF0000 }));
    }
    whole.unlock();

    const part = try texture.lock(.{ .x = 1, .y = 1, .w = 2, .h = 1 });
    try expectEqual(@as(usize, 8), part.pixels.len);
    @memcpy(part.pixels, std.mem.sliceAsBytes(&[2]u32{ 0xFF0000FF, 0xFF0000FF }));
    part.unlock();

    try f.renderer.renderTexture(texture, null, .{ .x = 0, .y = 0, .w = 4, .h = 4 });
    try expectEqual(red, try f.at(0, 0));
    try expectEqual(blue, try f.at(1, 1));
    try expectEqual(blue, try f.at(2, 1));
    try expectEqual(red, try f.at(3, 1));

    const as_surface = try texture.lockToSurface(.{ .x = 0, .y = 0, .w = 2, .h = 2 });
    try expectEqual(@as(c_int, 2), as_surface.surface.getWidth());
    try as_surface.surface.fillRect(null, as_surface.surface.mapRgba(0, 255, 0, 255));
    as_surface.unlock();
    try f.renderer.renderTexture(texture, null, .{ .x = 0, .y = 0, .w = 4, .h = 4 });
    try expectEqual(green, try f.at(1, 1));
    try expectEqual(red, try f.at(3, 3));
}

test "a surface over a part of a texture reads and writes only that part" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const texture = try f.renderer.createTexture(.{ .format = .argb8888, .access = .streaming, .width = 4, .height = 4 });
    defer texture.destroy();
    try texture.setScaleMode(.nearest);
    const whole = try texture.lockToSurface(null);
    try whole.surface.fillRect(null, whole.surface.mapRgb(255, 0, 0));
    whole.unlock();

    // The part ends with the texture's last pixel: a slice of 4 whole rows
    // from its first would go on past the buffer.
    const part = try texture.lockToSurface(.{ .x = 2, .y = 0, .w = 2, .h = 4 });
    const pitch: usize = @intCast(part.surface.getPitch()); // safe: a small pitch.
    try expectEqual(@as(usize, 3 * pitch + 2 * 4), part.surface.getPixels().?.len);
    try part.surface.fillRect(null, part.surface.mapRgb(0, 0, 255));
    try part.surface.fillRect(.{ .x = 0, .y = 0, .w = 2, .h = 1 }, part.surface.mapRgb(0, 255, 0));
    try part.surface.flip(.vertical);
    part.unlock();

    try f.renderer.renderTexture(texture, null, .{ .x = 0, .y = 0, .w = 4, .h = 4 });
    for (0..4) |row| {
        const y: c_int = @intCast(row); // safe: a row of 4.
        try expectEqual(red, try f.at(0, y));
        try expectEqual(red, try f.at(1, y));
        const right = if (y == 3) green else blue;
        try expectEqual(right, try f.at(2, y));
        try expectEqual(right, try f.at(3, y));
    }
}

test "a lock is refused on a texture that is not streaming" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const texture = try f.renderer.createTexture(.{ .format = .argb8888, .width = 4, .height = 4 });
    defer texture.destroy();
    try expectError(error.SdlFailed, texture.lock(null));
    try expectMessage("streaming");
    try expectError(error.SdlFailed, texture.lockToSurface(null));
}

test "a planar YUV texture locks whole, its chroma planes after the Y plane" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const texture = try f.renderer.createTexture(.{ .format = .yv12, .access = .streaming, .width = 4, .height = 4 });
    defer texture.destroy();
    const locked = try texture.lock(null);
    // safe: the pitch SDL gives is small and positive.
    try expectEqual(surface.imageLen(.yv12, 4, 4, locked.pitch), locked.pixels.len);
    @memset(locked.pixels, 128);
    locked.unlock();
    try expectError(error.SdlFailed, texture.lock(.{ .x = 0, .y = 0, .w = 2, .h = 2 }));
    try expectMessage("only whole");
    try expectError(error.SdlFailed, texture.lockToSurface(.{ .x = 0, .y = 0, .w = 2, .h = 2 }));
    try expectMessage("only whole");
    // An area that reaches past the texture is cut to all of it.
    const as_surface = try texture.lockToSurface(.{ .x = 0, .y = 0, .w = 9, .h = 9 });
    try expectEqual(@as(c_int, 4), as_surface.surface.getHeight());
    as_surface.unlock();
}

test "an MJPG texture takes an image as long as its pitch, and has no pixels to lock" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    const image = try Surface.create(4, 4, .rgba32);
    defer image.destroy();
    try image.fillRect(null, image.mapRgb(255, 0, 0));
    // Where the renderer has no NV12 textures, SDL's decoder takes PNG too,
    // which SDL also writes.
    const memory = try IoStream.fromDynamicMem();
    defer memory.close() catch {};
    try image.savePngIo(memory.stream);
    const bytes = try memory.getMemory();

    for ([_]render.TextureAccess{ .static, .streaming }) |access| {
        const texture = try f.renderer.createTexture(.{ .format = .mjpg, .access = access, .width = 4, .height = 4 });
        defer texture.destroy();
        const pitch: c_int = @intCast(bytes.len); // safe: an image of 4 by 4.
        try texture.update(null, bytes, pitch);
        try f.renderer.clear();
        try f.renderer.renderTexture(texture, null, .{ .x = 0, .y = 0, .w = 4, .h = 4 });
        try expectEqual(red, try f.at(3, 3));

        for ([_]?Rect{ null, .{ .x = 2, .y = 0, .w = 2, .h = 1 } }) |area| {
            try expectError(error.SdlFailed, texture.lock(area));
            try expectMessage("no pixels to lock");
            try expectError(error.SdlFailed, texture.lockToSurface(area));
            try expectMessage("no pixels to lock");
        }
    }
}

test "a lock of no pixels is refused, and a surface over an area that misses the texture" {
    try headless.setUp();
    const f = try Fixture.start();
    defer f.finish();
    // A format the renderer has no texture of, which SDL converts on unlock.
    const texture = try f.renderer.createTexture(.{ .format = .rgb24, .access = .streaming, .width = 64, .height = 64 });
    defer texture.destroy();
    try expectError(error.SdlFailed, texture.lockToSurface(.{ .x = 0, .y = 100, .w = 4, .h = 4 }));
    try expectMessage("an area with pixels");
    try expectError(error.SdlFailed, texture.lockToSurface(.{ .x = 8, .y = 8, .w = 0, .h = 4 }));
    try expectError(error.SdlFailed, texture.lock(.{ .x = 8, .y = 8, .w = 0, .h = 4 }));
    try expectMessage("an area with pixels");
    try expectError(error.SdlFailed, texture.lock(.{ .x = 64, .y = 64, .w = 0, .h = 0 }));
    // The texture is not left locked.
    const locked = try texture.lock(.{ .x = 60, .y = 60, .w = 4, .h = 4 });
    try expectEqual(@as(usize, 12), locked.pixels.len - 3 * @as(usize, @intCast(locked.pitch))); // safe: a small pitch.
    @memset(locked.pixels, 0);
    locked.unlock();
}

test "a window renderer converts a mouse event to render coordinates" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(.{ .video = true });
    const window = try windows.create("zplatform render test", 16, 16, .{});
    defer window.destroy();
    const renderer = try render.createRenderer(window, .{ .name = render.software_renderer });
    defer renderer.destroy();
    try renderer.setLogicalPresentation(8, 8, .stretch);
    var event: c.events.SDL_Event = .{ .motion = .{
        .type = c.events.SDL_EVENT_MOUSE_MOTION,
        .reserved = 0,
        .timestamp = 0,
        .windowID = @backingInt(try window.getId()),
        .which = 0,
        .state = 0,
        .x = 8,
        .y = 4,
        .xrel = 2,
        .yrel = 2,
    } };
    try renderer.convertEventToCoordinates(&event);
    try expectEqual(@as(f32, 4), event.motion.x);
    try expectEqual(@as(f32, 2), event.motion.y);
    try expectEqual(@as(f32, 1), event.motion.xrel);
}
