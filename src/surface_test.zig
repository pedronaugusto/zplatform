const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const iostream = @import("iostream.zig");
const pixels = @import("pixels.zig");
const properties = @import("properties.zig");
const surface = @import("surface.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");

const IoStream = iostream.IoStream;
const Surface = surface.Surface;
const PixelFormat = pixels.Format;
const Color = pixels.Color;
const Rect = c.rect.SDL_Rect;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualSlices = std.testing.expectEqualSlices;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const red: Color = .{ .r = 255, .g = 0, .b = 0, .a = 255 };
const green: Color = .{ .r = 0, .g = 255, .b = 0, .a = 255 };
const blue: Color = .{ .r = 0, .g = 0, .b = 255, .a = 255 };
const clear: Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };

/// A surface of `w` by `h` in RGBA8888, filled with `color`, blending off.
fn solid(w: c_int, h: c_int, color: Color) !*Surface {
    const s = try Surface.create(w, h, .rgba8888);
    errdefer s.destroy();
    try s.fillRect(null, s.mapRgba(color.r, color.g, color.b, color.a));
    try s.setBlendMode(.none);
    return s;
}

test "a new surface is its size and format, zeroed, and its pixels span the image" {
    try headless.setUp();
    const s = try Surface.create(5, 3, .rgba8888);
    defer s.destroy();
    try expectEqual(@as(c_int, 5), s.getWidth());
    try expectEqual(@as(c_int, 3), s.getHeight());
    try expectEqual(PixelFormat.rgba8888, s.getFormat());
    try expect(s.getPitch() >= 5 * 4);
    try expect(!s.getFlags().preallocated and !s.getFlags().locked);
    const bytes = s.getPixels().?;
    try expectEqual(surface.imageLen(.rgba8888, 5, 3, s.getPitch()), bytes.len);
    for (bytes) |byte| try expectEqual(@as(u8, 0), byte);
    try expectEqual(pixels.Colorspace.srgb, s.getColorspace());
    // A format with alpha blends by default.
    try expectEqual(pixels.Colorspace.srgb, s.getColorspace());
    try expectEqual(@import("blend_mode.zig").BlendMode.blend, try s.getBlendMode());
    try expectEqual(Surface.fromRaw(s.toRaw()), s);

    const empty = try Surface.create(0, 0, .rgba8888);
    defer empty.destroy();
    try expectEqual(@as(?[]u8, null), empty.getPixels());
}

test "creating a surface fails for a negative size or no format" {
    try headless.setUp();
    try expectError(error.SdlFailed, Surface.create(-1, 4, .rgba8888));
    try expect(err.lastError().len > 0);
    try expectError(error.SdlFailed, Surface.create(4, 4, .unknown));
    var bytes: [64]u8 = undefined;
    // A pitch shorter than a row.
    try expectError(error.SdlFailed, Surface.createFrom(4, 4, .rgba8888, &bytes, 2));
}

test "a surface over the caller's bytes writes them in place" {
    try headless.setUp();
    var bytes: [4 * 2 * 4]u8 = @splat(0);
    const s = try Surface.createFrom(4, 2, .rgba8888, &bytes, 16);
    defer s.destroy();
    try expect(s.getFlags().preallocated);
    try expectEqual(@as([*]u8, &bytes), s.getPixels().?.ptr);
    try s.writePixel(1, 1, .{ .r = 0x11, .g = 0x22, .b = 0x33, .a = 0x44 });
    // RGBA8888 is one 32-bit word, red in the high byte.
    try expectEqual(@as(u32, 0x11223344), std.mem.readInt(u32, bytes[16 + 4 ..][0..4], .native));
    try expectEqual(Color{ .r = 0x11, .g = 0x22, .b = 0x33, .a = 0x44 }, try s.readPixel(1, 1));
    try expectError(error.SdlFailed, s.readPixel(4, 0));
    try expectError(error.SdlFailed, s.writePixel(0, 2, red));
}

test "fills obey the clip rectangle, and the clip is cut to the surface" {
    try headless.setUp();
    const s = try solid(4, 4, clear);
    defer s.destroy();
    try expect(s.setClipRect(.{ .x = 2, .y = 2, .w = 10, .h = 10 }));
    try expectEqual(Rect{ .x = 2, .y = 2, .w = 2, .h = 2 }, try s.getClipRect());
    try s.fillRect(null, s.mapRgba(255, 0, 0, 255));
    try expectEqual(clear, try s.readPixel(1, 1));
    try expectEqual(red, try s.readPixel(3, 3));
    // Outside the surface, the clip holds nothing.
    try expect(!s.setClipRect(.{ .x = 9, .y = 9, .w = 1, .h = 1 }));
    try expect(s.setClipRect(null));
    try expectEqual(Rect{ .x = 0, .y = 0, .w = 4, .h = 4 }, try s.getClipRect());

    try s.fillRects(&.{ .{ .x = 0, .y = 0, .w = 1, .h = 1 }, .{ .x = 0, .y = 3, .w = 1, .h = 1 } }, s.mapRgb(0, 255, 0));
    try expectEqual(green, try s.readPixel(0, 0));
    try expectEqual(green, try s.readPixel(0, 3));
    try expectEqual(clear, try s.readPixel(1, 0));

    try s.clear(0, 0, 1, 1);
    try expectEqual(blue, try s.readPixel(2, 1));
    const f = try s.readPixelFloat(2, 1);
    try expectEqual(@as(f32, 1), f.b);
    try s.writePixelFloat(0, 0, .{ .r = 1, .g = 0, .b = 0, .a = 1 });
    try expectEqual(red, try s.readPixel(0, 0));
}

test "a blit copies, scales, stretches, tiles and nine-grids, and refuses a locked surface" {
    try headless.setUp();
    const src = try solid(2, 2, red);
    defer src.destroy();
    try src.writePixel(1, 1, blue);
    const dst = try solid(8, 8, clear);
    defer dst.destroy();

    try src.blit(null, dst, .{ .x = 3, .y = 4, .w = 0, .h = 0 });
    try expectEqual(red, try dst.readPixel(3, 4));
    try expectEqual(blue, try dst.readPixel(4, 5));
    try expectEqual(clear, try dst.readPixel(2, 4));

    try src.blitUnchecked(.{ .x = 1, .y = 1, .w = 1, .h = 1 }, dst, .{ .x = 0, .y = 0, .w = 1, .h = 1 });
    try expectEqual(blue, try dst.readPixel(0, 0));

    try src.blitScaled(null, dst, .{ .x = 0, .y = 0, .w = 8, .h = 8 }, .nearest);
    try expectEqual(red, try dst.readPixel(3, 3));
    try expectEqual(blue, try dst.readPixel(4, 4));
    try expectEqual(blue, try dst.readPixel(7, 7));

    try src.blitUncheckedScaled(.{ .x = 0, .y = 0, .w = 1, .h = 1 }, dst, .{ .x = 4, .y = 4, .w = 4, .h = 4 }, .linear);
    try expectEqual(red, try dst.readPixel(7, 7));

    try src.stretch(.{ .x = 1, .y = 1, .w = 1, .h = 1 }, dst, null, .nearest);
    try expectEqual(blue, try dst.readPixel(0, 7));

    try src.blitTiled(null, dst, null, .{});
    try expectEqual(red, try dst.readPixel(2, 2));
    try expectEqual(blue, try dst.readPixel(7, 7));
    try src.blitTiled(null, dst, null, .{ .scale = 2, .mode = .nearest });
    try expectEqual(red, try dst.readPixel(1, 1));
    try expectEqual(blue, try dst.readPixel(2, 2));
    try expectError(error.SdlFailed, src.blitTiled(null, dst, null, .{ .scale = -1 }));

    // A 2x2 source as a nine-grid of 1-pixel corners: the bottom-right
    // corner stays one pixel, unless it is scaled.
    try dst.fillRect(null, 0);
    try src.blit9Grid(null, dst, null, .{ .left = 1, .right = 1, .top = 1, .bottom = 1, .mode = .nearest });
    try expectEqual(blue, try dst.readPixel(7, 7));
    try expectEqual(red, try dst.readPixel(0, 0));
    try expectEqual(blue, try dst.readPixel(1, 1));
    try src.blit9Grid(null, dst, null, .{ .left = 1, .right = 1, .top = 1, .bottom = 1, .scale = 2, .mode = .nearest });
    try expectEqual(red, try dst.readPixel(1, 1));
    try expectEqual(blue, try dst.readPixel(2, 2));

    try dst.lock();
    try expectError(error.SdlFailed, src.blit(null, dst, null));
    try expect(std.mem.find(u8, err.lastError(), "locked") != null);
    dst.unlock();
    try src.blit(null, dst, null);
}

test "an empty rectangle draws nothing, on whatever edge it lies" {
    try headless.setUp();
    // From ARGB8888 to RGB24, blending, SDL's loop takes four pixels at a time.
    const src = try Surface.create(4, 4, .argb8888);
    defer src.destroy();
    try src.fillRect(null, src.mapRgb(255, 0, 0));
    const image = 4 * 12;
    var bytes: [image + 64]u8 = @splat(0xaa);
    const before = bytes;
    const dst = try Surface.createFrom(4, 4, .rgb24, bytes[0..image], 12);
    defer dst.destroy();
    for ([_]Rect{
        .{ .x = 0, .y = 0, .w = 0, .h = 4 },
        .{ .x = 4, .y = 0, .w = 0, .h = 4 },
        .{ .x = 0, .y = 4, .w = 4, .h = 0 },
        .{ .x = 4, .y = 4, .w = 0, .h = 0 },
    }) |none| {
        try src.blitUnchecked(none, dst, none);
        for ([_]surface.ScaleMode{ .nearest, .linear }) |mode| {
            try src.blitUncheckedScaled(none, dst, none, mode);
            try src.blitUncheckedScaled(.{ .x = 0, .y = 0, .w = 4, .h = 4 }, dst, none, mode);
            try src.blitUncheckedScaled(none, dst, .{ .x = 0, .y = 0, .w = 4, .h = 4 }, mode);
        }
    }
    try expectEqualSlices(u8, &before, &bytes);

    // A float source is scaled by a loop of its own, which divides.
    const deep = try Surface.create(4, 4, .rgba64_float);
    defer deep.destroy();
    try deep.blitUncheckedScaled(.{ .x = 0, .y = 0, .w = 4, .h = 4 }, dst, .{ .x = 0, .y = 0, .w = 0, .h = 4 }, .nearest);
    try expectEqualSlices(u8, &before, &bytes);
}

test "a stretch from or into an empty rectangle draws nothing" {
    try headless.setUp();
    const src = try solid(4, 4, red);
    defer src.destroy();
    const none = try Surface.create(0, 0, .argb8888);
    defer none.destroy();
    for ([_]PixelFormat{ .argb8888, .yuy2, .nv12 }) |format| {
        var bytes: [128]u8 = @splat(0x80);
        const before = bytes;
        const dst = try Surface.createFrom(4, 4, format, &bytes, 16);
        defer dst.destroy();
        for ([_]surface.ScaleMode{ .nearest, .linear }) |mode| {
            try src.stretch(.{ .x = 4, .y = 4, .w = 0, .h = 0 }, dst, null, mode);
            try src.stretch(null, dst, .{ .x = 0, .y = 0, .w = 0, .h = 4 }, mode);
            try none.stretch(null, dst, null, mode);
            try src.stretch(null, none, null, mode);
        }
        try expectEqualSlices(u8, &before, &bytes);
    }
}

test "a surface without width or height has no pixels, tiles nothing and converts to one like it" {
    try headless.setUp();
    const dst = try solid(4, 4, red);
    defer dst.destroy();
    var bytes: [64]u8 = @splat(0xaa);
    for ([_][2]c_int{ .{ 0, 0 }, .{ 0, 4 }, .{ 4, 0 } }) |size| {
        const made = try Surface.create(size[0], size[1], .argb8888);
        defer made.destroy();
        const borrowed = try Surface.createFrom(size[0], size[1], .argb8888, &bytes, 16);
        defer borrowed.destroy();
        for ([_]*Surface{ made, borrowed }) |empty| {
            try expectEqual(@as(?[]u8, null), empty.getPixels());
            try empty.blitTiled(null, dst, null, .{});
            try empty.blitTiled(null, dst, null, .{ .scale = 2 });
            const converted = try empty.convert(.rgb24, .{});
            defer converted.destroy();
            try expectEqual(size[0], converted.getWidth());
            try expectEqual(size[1], converted.getHeight());
        }
    }
    for (0..4) |x| try expectEqual(red, try dst.readPixel(@intCast(x), 3));
}

test "a scaled tile cut to less than one source pixel is drawn" {
    try headless.setUp();
    // Two tiles of 16 fill 17 with a rest of 1, half a pixel of the tile.
    for ([_]PixelFormat{ .rgb24, .rgb565, .argb8888 }) |format| {
        const tile = try Surface.create(8, 8, format);
        defer tile.destroy();
        try tile.fillRect(null, tile.mapRgb(255, 0, 0));
        for ([_][2]c_int{ .{ 17, 16 }, .{ 16, 17 }, .{ 17, 17 } }) |size| {
            for ([_]surface.ScaleMode{ .linear, .nearest }) |mode| {
                const dst = try Surface.create(size[0], size[1], .argb8888);
                defer dst.destroy();
                try tile.blitTiled(null, dst, null, .{ .scale = 2, .mode = mode });
                try expectEqual(red, try dst.readPixel(0, 0));
                try expectEqual(red, try dst.readPixel(size[0] - 1, size[1] - 1));
                // The clip rectangle cuts the area, and so its last tile.
                try dst.clear(0, 0, 0, 0);
                _ = dst.setClipRect(.{ .x = 0, .y = 0, .w = 5, .h = 5 });
                try tile.blitTiled(.{ .x = 0, .y = 0, .w = 2, .h = 2 }, dst, null, .{ .scale = 2, .mode = mode });
                try expectEqual(red, try dst.readPixel(4, 4));
                try expectEqual(clear, try dst.readPixel(5, 5));
            }
        }
    }
}

/// Whether `color` is red, give or take what a trip through YUV loses.
fn reddish(color: Color) bool {
    return color.r > 240 and color.g < 16 and color.b < 16 and color.a == 255;
}

/// Memory of the caller's between two pages that nobody may read.
const Guarded = struct {
    block: []align(std.heap.page_size_min) u8,
    page: usize,

    const open: std.process.MemoryProtection = .{ .read = true, .write = true };

    fn create() !Guarded {
        const page = std.heap.pageSize();
        const block = try std.heap.page_allocator.alignedAlloc(u8, .fromByteUnits(std.heap.page_size_min), 3 * page);
        errdefer std.heap.page_allocator.free(block);
        const self: Guarded = .{ .block = block, .page = page };
        try self.protect(.{});
        return self;
    }

    fn protect(self: Guarded, protection: std.process.MemoryProtection) !void {
        try std.process.protectMemory(self.block[0..self.page], protection);
        // safe: the block starts at a page, and so does each of its pages.
        try std.process.protectMemory(@alignCast(self.block[2 * self.page ..]), protection);
    }

    /// The bytes between the two pages.
    fn bytes(self: Guarded) []u8 {
        return self.block[self.page..][0..self.page];
    }

    fn destroy(self: Guarded) void {
        self.protect(open) catch @panic("the pages cannot be opened again");
        std.heap.page_allocator.free(self.block);
    }
};

/// The ways to scale a part of a surface linearly.
const Scaling = enum { scaled, unchecked, stretched, tiled, tiled_whole, grid, scale };

fn scaleLinearly(way: Scaling, src: *Surface, part: Rect, dst: *Surface) !void {
    const all: Rect = .{ .x = 0, .y = 0, .w = dst.getWidth(), .h = dst.getHeight() };
    switch (way) {
        .scaled => try src.blitScaled(part, dst, null, .linear),
        .unchecked => try src.blitUncheckedScaled(part, dst, all, .linear),
        .stretched => try src.stretch(part, dst, null, .linear),
        .tiled => try src.blitTiled(part, dst, null, .{ .scale = 2 }),
        .tiled_whole => try src.blitTiled(null, dst, null, .{ .scale = 2 }),
        .grid => try src.blit9Grid(part, dst, null, .{ .left = 0, .right = 0, .top = 1, .bottom = 1 }),
        .scale => {
            const scaled = try src.scale(dst.getWidth(), dst.getHeight(), .linear);
            defer scaled.destroy();
            try scaled.blit(null, dst, null);
        },
    }
}

test "scaling a part one pixel wide linearly reads nothing outside the caller's pixels" {
    try headless.setUp();
    const guarded = try Guarded.create();
    defer guarded.destroy();
    const dst = try Surface.create(8, 9, .argb8888);
    defer dst.destroy();
    const expected = try Surface.create(8, 9, .argb8888);
    defer expected.destroy();
    for ([_]c_int{ 1, 3 }) |width| {
        const len = surface.imageLen(.argb8888, width, 4, width * 4);
        for ([_]bool{ false, true }) |at_end| {
            const bytes = if (at_end) guarded.bytes()[guarded.page - len ..] else guarded.bytes()[0..len];
            const src = try Surface.createFrom(width, 4, .argb8888, bytes, width * 4);
            defer src.destroy();
            const own = try Surface.create(width, 4, .argb8888);
            defer own.destroy();
            for ([_]*Surface{ src, own }) |s| {
                try s.setBlendMode(.none);
                for (0..4) |y| {
                    const shade: u8 = @intCast(y * 80);
                    for (0..@intCast(width)) |x| try s.writePixel(@intCast(x), @intCast(y), .{ .r = shade, .g = 255 - shade, .b = 7, .a = 255 });
                }
            }
            const part: Rect = .{ .x = if (at_end) width - 1 else 0, .y = 0, .w = 1, .h = 4 };
            for ([_]?u32{ null, src.mapRgb(0, 255, 7) }) |key| {
                for ([_]*Surface{ src, own }) |s| try s.setColorKey(key);
                for (std.enums.values(Scaling)) |way| {
                    try dst.fillRect(null, 0);
                    try expected.fillRect(null, 0);
                    try scaleLinearly(way, src, part, dst);
                    try scaleLinearly(way, own, part, expected);
                    try expectEqualSlices(u8, expected.getPixels().?, dst.getPixels().?);
                    try expectEqual(key, src.getColorKey());
                }
            }
        }
    }
}

test "every blit draws a YUV surface's picture, by its modes" {
    try headless.setUp();
    const picture = try solid(4, 2, red);
    defer picture.destroy();
    const whole: Rect = .{ .x = 0, .y = 0, .w = 4, .h = 2 };
    for ([_]PixelFormat{ .yuy2, .uyvy, .yvyu, .nv12, .nv21, .iyuv, .yv12 }) |format| {
        const yuv = try picture.convert(format, .{});
        defer yuv.destroy();
        const dst = try Surface.create(4, 2, .argb8888);
        defer dst.destroy();
        const Way = enum { blit, unchecked, scaled, unchecked_scaled, tiled, tiled_scaled, nine_grid };
        for (std.enums.values(Way)) |way| {
            try dst.fillRect(null, 0);
            switch (way) {
                .blit => try yuv.blit(null, dst, null),
                .unchecked => try yuv.blitUnchecked(whole, dst, whole),
                .scaled => try yuv.blitScaled(null, dst, null, .linear),
                .unchecked_scaled => try yuv.blitUncheckedScaled(whole, dst, whole, .nearest),
                .tiled => try yuv.blitTiled(null, dst, null, .{}),
                .tiled_scaled => try yuv.blitTiled(null, dst, null, .{ .scale = 0.5 }),
                .nine_grid => try yuv.blit9Grid(null, dst, null, .{ .left = 1, .right = 1, .top = 1, .bottom = 1 }),
            }
            try expect(reddish(try dst.readPixel(0, 0)));
            try expect(reddish(try dst.readPixel(3, 1)));
        }

        try yuv.setColorMod(0, 255, 255);
        try yuv.blit(null, dst, null);
        try expect((try dst.readPixel(0, 0)).r < 16);
        try yuv.setAlphaMod(0);
        try yuv.setBlendMode(.blend);
        try dst.fillRect(null, dst.mapRgb(0, 0, 255));
        try yuv.blit(null, dst, null);
        try expectEqual(blue, try dst.readPixel(0, 0));

        // No blit draws into one, whatever it draws from.
        try expectError(error.SdlFailed, picture.blit(null, yuv, null));
        try expectError(error.SdlFailed, yuv.blitScaled(whole, yuv, .{ .x = 0, .y = 0, .w = 2, .h = 2 }, .nearest));
    }

    // MJPG that is no JPEG has no picture to draw.
    var bytes: [64]u8 = @splat(0xaa);
    const jpeg = try Surface.createFrom(4, 2, .mjpg, &bytes, bytes.len);
    defer jpeg.destroy();
    try expectError(error.SdlFailed, jpeg.blit(null, picture, null));
    try expectEqual(red, try picture.readPixel(0, 0));
}

test "a stretch into a YUV surface stays in the rectangle it is given, or fails" {
    try headless.setUp();
    const src = try solid(2, 2, red);
    defer src.destroy();
    const image = 4 * 8;
    var bytes: [image + 64]u8 = @splat(0x80);
    const packed_yuv = try Surface.createFrom(4, 4, .yuy2, bytes[0..image], 8);
    defer packed_yuv.destroy();
    const before = bytes;
    for ([_]Rect{
        .{ .x = 0, .y = 4, .w = 4, .h = 4 },
        .{ .x = 2, .y = 0, .w = 4, .h = 2 },
        .{ .x = -2, .y = 0, .w = 2, .h = 2 },
        .{ .x = 1, .y = 0, .w = 2, .h = 2 },
        .{ .x = 0, .y = 0, .w = 1, .h = 2 },
    }) |bad| {
        try expectError(error.SdlFailed, src.stretch(null, packed_yuv, bad, .nearest));
    }
    try expectEqualSlices(u8, &before, &bytes);
    try src.stretch(null, packed_yuv, .{ .x = 2, .y = 1, .w = 2, .h = 2 }, .nearest);
    try expect(reddish(try packed_yuv.readPixel(2, 1)));
    try expect(!reddish(try packed_yuv.readPixel(0, 1)));
    try expectEqualSlices(u8, before[image..], bytes[image..]);

    const planar = try Surface.create(4, 4, .nv12);
    defer planar.destroy();
    try expectError(error.SdlFailed, src.stretch(null, planar, .{ .x = 0, .y = 0, .w = 2, .h = 2 }, .nearest));
    try src.stretch(null, planar, .{ .x = 0, .y = 0, .w = 4, .h = 4 }, .nearest);
    try expect(reddish(try planar.readPixel(3, 3)));
}

test "a color key, modulation and blend mode change what a blit draws" {
    try headless.setUp();
    const src = try solid(2, 1, red);
    defer src.destroy();
    try src.writePixel(1, 0, green);
    const dst = try solid(2, 1, blue);
    defer dst.destroy();

    try expectEqual(@as(?u32, null), src.getColorKey());
    try expect(!src.hasColorKey());
    try expectError(error.SdlFailed, src.setBlendMode(@fromBackingInt(0x1234)));
    try src.setColorKey(src.mapRgb(0, 255, 0));
    try expect(src.hasColorKey());
    try expectEqual(@as(?u32, src.mapRgb(0, 255, 0)), src.getColorKey());
    try src.blit(null, dst, null);
    try expectEqual(red, try dst.readPixel(0, 0));
    try expectEqual(blue, try dst.readPixel(1, 0));
    try src.setColorKey(null);
    try expect(!src.hasColorKey());

    try src.setColorMod(0, 255, 255);
    try expectEqual(pixels.Rgb{ .r = 0, .g = 255, .b = 255 }, try src.getColorMod());
    try src.blit(null, dst, null);
    try expectEqual(Color{ .r = 0, .g = 0, .b = 0, .a = 255 }, try dst.readPixel(0, 0));
    try src.setColorMod(255, 255, 255);

    try src.setAlphaMod(0);
    try expectEqual(@as(u8, 0), try src.getAlphaMod());
    try src.setBlendMode(.blend);
    try expectEqual(@import("blend_mode.zig").BlendMode.blend, try src.getBlendMode());
    try dst.fillRect(null, dst.mapRgba(0, 0, 255, 255));
    try src.blit(null, dst, null);
    try expectEqual(blue, try dst.readPixel(0, 0));
}

// SDL's behaviour, which the doc of `blitScaled` gives (UPSTREAM.md).
test "a linear or a clipped scaled blit draws the pixels of a color key, as every stretch does" {
    try headless.setUp();
    const src = try Surface.create(3, 3, .xrgb8888);
    defer src.destroy();
    try src.fillRect(null, src.mapRgb(255, 0, 0));
    try src.setColorKey(src.mapRgb(255, 0, 0));
    const dst = try Surface.create(6, 6, .xrgb8888);
    defer dst.destroy();
    const under = dst.mapRgb(0, 255, 0);
    const scaled = [_]struct { surface.ScaleMode, Color }{ .{ .nearest, green }, .{ .pixelart, green }, .{ .linear, red } };
    for (scaled) |case| {
        const mode, const drawn = case;
        try dst.fillRect(null, under);
        try src.blitScaled(null, dst, null, mode);
        try expectEqual(drawn, try dst.readPixel(3, 3));

        try dst.fillRect(null, under);
        try src.blitUncheckedScaled(.{ .x = 0, .y = 0, .w = 3, .h = 3 }, dst, .{ .x = 0, .y = 0, .w = 6, .h = 6 }, mode);
        try expectEqual(drawn, try dst.readPixel(3, 3));

        try dst.fillRect(null, under);
        try src.blitTiled(null, dst, null, .{ .scale = 2, .mode = mode });
        try expectEqual(drawn, try dst.readPixel(3, 3));

        // The corners are not scaled.
        try dst.fillRect(null, under);
        try src.blit9Grid(null, dst, null, .{ .left = 1, .right = 1, .top = 1, .bottom = 1, .mode = mode });
        try expectEqual(green, try dst.readPixel(0, 0));
        try expectEqual(drawn, try dst.readPixel(3, 3));

        try dst.fillRect(null, under);
        try src.stretch(null, dst, null, mode);
        try expectEqual(red, try dst.readPixel(3, 3));

        // Cut by the edge, the key is 0.
        try dst.fillRect(null, under);
        try src.blitScaled(null, dst, .{ .x = -2, .y = -2, .w = 10, .h = 10 }, mode);
        try expectEqual(red, try dst.readPixel(3, 3));
        const larger = try src.scale(6, 6, mode);
        defer larger.destroy();
        try expectEqual(@as(?u32, 0), larger.getColorKey());
    }

    // A format not of 4 bytes is converted first, its key to alpha, which only blending heeds.
    const narrow = try Surface.create(3, 3, .rgb24);
    defer narrow.destroy();
    try narrow.fillRect(null, narrow.mapRgb(255, 0, 0));
    try narrow.setColorKey(narrow.mapRgb(255, 0, 0));
    try dst.fillRect(null, under);
    try narrow.blitScaled(null, dst, null, .linear);
    try expectEqual(red, try dst.readPixel(3, 3));
    try narrow.setBlendMode(.blend);
    try dst.fillRect(null, under);
    try narrow.blitScaled(null, dst, null, .linear);
    try expectEqual(green, try dst.readPixel(3, 3));
}

test "convert, duplicate, scale and rotate return new surfaces the caller owns" {
    try headless.setUp();
    const src = try solid(4, 2, red);
    defer src.destroy();
    try src.writePixel(3, 0, blue);

    const converted = try src.convert(.xrgb8888, .{});
    defer converted.destroy();
    try expectEqual(PixelFormat.xrgb8888, converted.getFormat());
    try expectEqual(blue, try converted.readPixel(3, 0));
    try expectError(error.SdlFailed, src.convert(.unknown, .{}));

    const copy = try src.duplicate();
    defer copy.destroy();
    try expect(copy != src);
    try expectEqual(blue, try copy.readPixel(3, 0));

    const big = try src.scale(8, 4, .nearest);
    defer big.destroy();
    try expectEqual(@as(c_int, 8), big.getWidth());
    try expectEqual(blue, try big.readPixel(7, 1));

    const turned = try src.rotate(90);
    defer turned.destroy();
    try expectEqual(@as(c_int, 2), turned.getWidth());
    try expectEqual(@as(c_int, 4), turned.getHeight());

    const yuv = try src.convert(.yuy2, .{ .colorspace = .bt709_limited });
    defer yuv.destroy();
    try expectEqual(PixelFormat.yuy2, yuv.getFormat());
    try expectEqual(pixels.Colorspace.bt709_limited, yuv.getColorspace());
    try expectEqual(surface.imageLen(.yuy2, 4, 2, yuv.getPitch()), yuv.getPixels().?.len);

    try src.flip(.horizontal);
    try expectEqual(blue, try src.readPixel(0, 0));
    try src.flip(.horizontal_and_vertical);
    try expectEqual(blue, try src.readPixel(3, 1));
    const bits = try Surface.create(8, 1, .index1msb);
    defer bits.destroy();
    try expectError(error.SdlFailed, bits.flip(.horizontal));
}

test "a conversion fills what its options leave out as SDL does without any" {
    try headless.setUp();
    const src = try solid(4, 2, red);
    defer src.destroy();
    const props = try src.getProperties();

    // One option given leaves the colorspace to be the format's default.
    for ([_]PixelFormat{ .argb8888, .rgba128_float, .xrgb2101010, .yuy2, .nv12 }) |format| {
        const plain = try src.convert(format, .{});
        defer plain.destroy();
        const filled = try src.convert(format, .{ .props = props });
        defer filled.destroy();
        try expectEqual(plain.getColorspace(), filled.getColorspace());
        try expectEqualSlices(u8, plain.getPixels().?, filled.getPixels().?);
    }

    // A colorspace alone leaves the source's HDR properties to convert by,
    // which count from a YUV format to a linear one, and no others would do.
    const yuv = try src.convert(.yuy2, .{});
    defer yuv.destroy();
    const yuv_props = try yuv.getProperties();
    try yuv_props.set(.SDL_PROP_SURFACE_SDR_WHITE_POINT_FLOAT, 2);
    const none = try properties.Properties.create();
    defer none.destroy();
    const from_sdl = try yuv.convert(.rgba128_float, .{});
    defer from_sdl.destroy();
    const filled_in = try yuv.convert(.rgba128_float, .{ .colorspace = .srgb_linear });
    defer filled_in.destroy();
    const from_none = try yuv.convert(.rgba128_float, .{ .props = none });
    defer from_none.destroy();
    try expectEqualSlices(u8, from_sdl.getPixels().?, filled_in.getPixels().?);
    try expect(!std.mem.eql(u8, from_sdl.getPixels().?, from_none.getPixels().?));

    // A palette alone is the copy's.
    const palette = try pixels.Palette.create(2);
    defer palette.destroy();
    palette.setColors(&.{ blue, red }, 0);
    const indexed = try src.convert(.index8, .{ .palette = palette });
    defer indexed.destroy();
    try expectEqual(palette, indexed.getPalette().?);
    try expectEqual(@as(u8, 1), indexed.getPixels().?[0]);

    // The source's own colorspace is asked for by `.unknown`.
    try src.setColorspace(.srgb_linear);
    const kept = try src.convert(.argb8888, .{ .colorspace = .unknown });
    defer kept.destroy();
    try expectEqual(pixels.Colorspace.srgb_linear, kept.getColorspace());
    const default = try src.convert(.argb8888, .{});
    defer default.destroy();
    try expectEqual(pixels.Colorspace.srgb, default.getColorspace());
}

test "an indexed surface takes a palette, which it shares by reference" {
    try headless.setUp();
    const indexed = try Surface.create(4, 1, .index8);
    defer indexed.destroy();
    const made = try indexed.createPalette();
    try expectEqual(@as(usize, 256), made.colors().len);
    try expectEqual(@as(?*pixels.Palette, made), indexed.getPalette());

    const palette = try pixels.Palette.create(2);
    palette.setColors(&.{ red, blue }, 0);
    try indexed.setPalette(palette);
    // The surface holds its own reference.
    palette.destroy();
    const held = indexed.getPalette().?;
    try expectEqual(blue, held.colors()[1]);
    try expectEqual(@as(u32, 1), indexed.mapRgb(0, 0, 250));
    try indexed.writePixel(2, 0, blue);
    try expectEqual(blue, try indexed.readPixel(2, 0));
    try indexed.setPalette(null);
    try expectEqual(@as(?*pixels.Palette, null), indexed.getPalette());

    const rgba = try Surface.create(1, 1, .rgba8888);
    defer rgba.destroy();
    try expectError(error.SdlFailed, rgba.createPalette());
    const other = try pixels.Palette.create(2);
    defer other.destroy();
    try expectError(error.SdlFailed, rgba.setPalette(other));
    const four = try Surface.create(1, 1, .index1lsb);
    defer four.destroy();
    const too_many = try pixels.Palette.create(4);
    defer too_many.destroy();
    try expectError(error.SdlFailed, four.setPalette(too_many));
}

test "alternate images are held by reference and listed after the surface" {
    try headless.setUp();
    const base = try solid(2, 2, red);
    defer base.destroy();
    try expect(!base.hasAlternateImages());
    const large = try solid(4, 4, red);
    try base.addAlternateImage(large);
    large.destroy();
    try expect(base.hasAlternateImages());

    const images = try base.getImages();
    defer images.deinit();
    try expectEqual(@as(usize, 2), images.items.len);
    try expectEqual(base, images.items[0]);
    try expectEqual(@as(c_int, 4), images.items[1].getWidth());

    base.removeAlternateImages();
    try expect(!base.hasAlternateImages());
    const alone = try base.getImages();
    defer alone.deinit();
    try expectEqual(@as(usize, 1), alone.items.len);
}

test "an RLE surface must be locked to reach its pixels" {
    try headless.setUp();
    const src = try Surface.create(4, 4, .xrgb8888);
    defer src.destroy();
    const dst = try Surface.create(4, 4, .xrgb8888);
    defer dst.destroy();
    try src.setColorKey(0);
    try src.setRle(true);
    try expect(src.hasRle());
    // SDL encodes at the first blit.
    try src.blit(null, dst, null);
    try expect(src.mustLock());
    try expectEqual(@as(?[]u8, null), src.getPixels());
    try src.lock();
    try expect(src.getFlags().locked);
    try expect(src.getPixels() != null);
    src.unlock();
    try src.setRle(false);
    try expect(!src.hasRle());
}

test "a change to an RLE surface is what the next blit draws" {
    try headless.setUp();
    const dst = try Surface.create(4, 1, .xrgb8888);
    defer dst.destroy();
    var bytes: [16]u8 = @splat(0);
    const Change = enum { flip, fill, fill_two, clear, premultiply };
    for ([_]bool{ false, true }) |borrowed| {
        for (std.enums.values(Change)) |change| {
            const src = if (borrowed)
                try Surface.createFrom(4, 1, .xrgb8888, &bytes, 16)
            else
                try Surface.create(4, 1, .xrgb8888);
            defer src.destroy();
            try src.fillRect(null, 0);
            try src.writePixel(0, 0, red);
            try src.setColorKey(0);
            try src.setRle(true);
            try src.blit(null, dst, null);
            try expect(src.mustLock());
            try expectEqual(@as(?[]u8, null), src.getPixels());

            switch (change) {
                .flip => try src.flip(.horizontal),
                .fill => try src.fillRect(null, src.mapRgb(0, 0, 255)),
                .fill_two => try src.fillRects(&.{ .{ .x = 0, .y = 0, .w = 1, .h = 1 }, .{ .x = 3, .y = 0, .w = 1, .h = 1 } }, src.mapRgb(0, 0, 255)),
                .clear => try src.clear(0, 0, 1, 1),
                .premultiply => try src.premultiplyAlpha(false),
            }
            try dst.fillRect(null, dst.mapRgb(0, 255, 0));
            try src.blit(null, dst, null);
            try expect(src.mustLock());
            const ends: [2]?Color = switch (change) {
                .flip => .{ green, red },
                .fill, .fill_two, .clear => .{ blue, blue },
                .premultiply => .{ red, null },
            };
            for (ends, [_]c_int{ 0, 3 }) |end, x| if (end) |color| try expectEqual(color, try dst.readPixel(x, 0));
        }
    }
}

test "a scaled blit past the edge leaves an RLE surface its pixels" {
    try headless.setUp();
    const dst = try Surface.create(6, 6, .xrgb8888);
    defer dst.destroy();
    for ([_]bool{ false, true }) |nine_grid| {
        const src = try Surface.create(4, 4, .xrgb8888);
        defer src.destroy();
        try src.fillRect(null, src.mapRgb(255, 0, 0));
        try src.setColorKey(0);
        try src.setRle(true);
        try src.blit(null, dst, null);
        try expect(src.mustLock());

        try dst.fillRect(null, 0);
        const past: Rect = .{ .x = -2, .y = -2, .w = 10, .h = 10 };
        if (nine_grid)
            try src.blit9Grid(null, dst, past, .{ .left = 1, .right = 1, .top = 1, .bottom = 1, .mode = .nearest })
        else
            try src.blitScaled(null, dst, past, .nearest);
        try expectEqual(red, try dst.readPixel(0, 0));
        try expectEqual(red, try dst.readPixel(5, 5));
        try expect(src.hasRle());
        try expect(!src.mustLock());
        try expectEqual(red, try src.readPixel(3, 3));

        try dst.fillRect(null, 0);
        try src.blit(null, dst, null);
        try expectEqual(red, try dst.readPixel(3, 3));
    }
}

test "a scaled blit reads a surface whose RLE was turned off since it was encoded" {
    try headless.setUp();
    const dst = try Surface.create(6, 6, .xrgb8888);
    defer dst.destroy();
    for ([_]bool{ false, true }) |nine_grid| {
        const src = try Surface.create(4, 4, .xrgb8888);
        defer src.destroy();
        try src.fillRect(null, src.mapRgb(255, 0, 0));
        try src.setColorKey(0);
        try src.setRle(true);
        try src.blit(null, dst, null);
        // The encoding stays until something reads the pixels.
        try src.setRle(false);
        try expect(!src.hasRle());
        try expect(src.mustLock());

        try dst.fillRect(null, 0);
        // The corners and edges miss dst, so the scaled middle comes first.
        const past: Rect = .{ .x = -2, .y = -2, .w = 10, .h = 10 };
        if (nine_grid)
            try src.blit9Grid(null, dst, past, .{ .left = 1, .right = 1, .top = 1, .bottom = 1, .mode = .nearest })
        else
            try src.blitScaled(null, dst, past, .nearest);
        try expectEqual(red, try dst.readPixel(3, 3));
        try expect(src.getPixels() != null);
        try expectEqual(red, try src.readPixel(3, 3));
        try src.blit(null, dst, null);
    }
}

test "an RLE surface is saved as PNG with its pixels" {
    try headless.setUp();
    // RGBA32 is the format SDL writes from the surface itself.
    const src = try Surface.create(4, 4, .rgba32);
    defer src.destroy();
    const dst = try Surface.create(4, 4, .rgba32);
    defer dst.destroy();
    try src.fillRect(null, src.mapRgb(255, 0, 0));
    try src.setBlendMode(.none);
    try src.setColorKey(0);
    try src.setRle(true);
    try src.blit(null, dst, null);
    try expect(src.mustLock());

    const memory = try IoStream.fromDynamicMem();
    defer memory.close() catch {};
    try src.savePngIo(memory.stream);
    _ = try memory.stream.seek(0, .set);
    const png = try Surface.loadPngIo(memory.stream);
    defer png.destroy();
    try expectEqual(red, try png.readPixel(0, 0));
    try expectEqual(red, try png.readPixel(3, 3));
    try expect(src.hasRle());
}

test "an RLE surface converts to a YUV format" {
    try headless.setUp();
    const src = try Surface.create(4, 4, .xrgb8888);
    defer src.destroy();
    const dst = try Surface.create(4, 4, .xrgb8888);
    defer dst.destroy();
    try src.fillRect(null, src.mapRgb(255, 255, 255));
    try src.setColorKey(0);
    try src.setRle(true);
    try src.blit(null, dst, null);
    try expect(src.mustLock());

    const yuv = try src.convert(.yuy2, .{});
    defer yuv.destroy();
    const back = try yuv.convert(.xrgb8888, .{});
    defer back.destroy();
    try expect((try back.readPixel(3, 3)).g > 250);
    try expect(src.hasRle());
}

test "a flip moves every row of a surface that is rows alone, or no pixel" {
    try headless.setUp();
    // The surface's data, at the start of a buffer that must stay as it is.
    var bytes: [256]u8 = undefined;
    for (&bytes, 0..) |*byte, i| byte.* = @truncate(i);
    const before = bytes;
    const Refused = struct { PixelFormat, c_int, surface.FlipMode };
    for ([_]Refused{
        .{ .mjpg, 32, .vertical },
        .{ .nv12, 4, .vertical },
        .{ .nv21, 4, .vertical },
        .{ .iyuv, 4, .vertical },
        .{ .yv12, 4, .vertical },
        .{ .mjpg, 32, .horizontal_and_vertical },
        .{ .iyuv, 4, .horizontal_and_vertical },
        .{ .yuy2, 8, .horizontal_and_vertical },
        .{ .index1msb, 1, .horizontal_and_vertical },
        .{ .yuy2, 8, .horizontal },
    }) |refused| {
        const format, const pitch, const mode = refused;
        const s = try Surface.createFrom(4, 4, format, bytes[0..surface.imageLen(format, 4, 4, pitch)], pitch);
        defer s.destroy();
        try s.flip(.none);
        try expectError(error.SdlFailed, s.flip(mode));
        try expect(std.mem.find(u8, err.lastError(), "cannot be flipped") != null);
        try expectEqualSlices(u8, &before, &bytes);
    }

    const packed_yuv = try Surface.createFrom(4, 4, .yuy2, bytes[0..32], 8);
    defer packed_yuv.destroy();
    try packed_yuv.flip(.vertical);
    for (0..4) |row| try expectEqualSlices(u8, before[(3 - row) * 8 ..][0..8], bytes[row * 8 ..][0..8]);
    try expectEqualSlices(u8, before[32..], bytes[32..]);
}

test "a flip of a surface over a part of an image leaves the rest of its rows" {
    try headless.setUp();
    // 3 rows of 4 bytes, of which the surface shows the first 2.
    var bytes: [12]u8 = .{ 1, 2, 91, 92, 3, 4, 93, 94, 5, 6, 95, 96 };
    const s = try Surface.createFrom(2, 3, .index8, &bytes, 4);
    defer s.destroy();
    try expectEqual(@as(usize, 2 * 4 + 2), s.getPixels().?.len);
    try s.flip(.vertical);
    try expectEqualSlices(u8, &.{ 5, 6, 91, 92, 3, 4, 93, 94, 1, 2, 95, 96 }, &bytes);
    try s.flip(.horizontal_and_vertical);
    try expectEqualSlices(u8, &.{ 2, 1, 91, 92, 4, 3, 93, 94, 6, 5, 95, 96 }, &bytes);
}

test "an image round-trips through BMP and PNG, in memory and on disk" {
    try headless.setUp();
    const src = try solid(3, 2, red);
    defer src.destroy();
    try src.writePixel(2, 1, blue);

    const memory = try IoStream.fromDynamicMem();
    defer memory.close() catch {};
    const stream = memory.stream;
    try src.saveBmpIo(stream);
    _ = try stream.seek(0, .set);
    const bmp = try Surface.loadBmpIo(stream);
    defer bmp.destroy();
    try expectEqual(blue, try bmp.readPixel(2, 1));
    _ = try stream.seek(0, .set);
    const any = try Surface.loadIo(stream);
    any.destroy();
    // BMP data is no PNG.
    _ = try stream.seek(0, .set);
    try expectError(error.SdlFailed, Surface.loadPngIo(stream));

    const png_memory = try IoStream.fromDynamicMem();
    defer png_memory.close() catch {};
    try src.savePngIo(png_memory.stream);
    _ = try png_memory.stream.seek(0, .set);
    const png = try Surface.loadPngIo(png_memory.stream);
    defer png.destroy();
    try expectEqual(red, try png.readPixel(0, 0));

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buffer: [128]u8 = undefined;
    const bmp_path = try std.mem.printSentinel(&path_buffer, ".zig-cache/tmp/{s}/image.bmp", .{tmp.sub_path}, 0);
    try src.saveBmp(bmp_path);
    const from_bmp = try Surface.loadBmp(bmp_path);
    defer from_bmp.destroy();
    try expectEqual(blue, try from_bmp.readPixel(2, 1));
    var png_buffer: [128]u8 = undefined;
    const png_path = try std.mem.printSentinel(&png_buffer, ".zig-cache/tmp/{s}/image.png", .{tmp.sub_path}, 0);
    try src.savePng(png_path);
    const from_png = try Surface.loadPng(png_path);
    defer from_png.destroy();
    const from_any = try Surface.load(png_path);
    defer from_any.destroy();
    try expectEqual(blue, try from_any.readPixel(2, 1));

    try expectError(error.SdlFailed, Surface.load(".zig-cache/tmp/zplatform-no-such-image.png"));
    try expectError(error.SdlFailed, Surface.loadBmp(".zig-cache/tmp/zplatform-no-such-image.bmp"));
    try expectError(error.SdlFailed, Surface.loadPng(bmp_path));
    const garbage_stream = try IoStream.fromConstMem("not an image at all");
    defer garbage_stream.close() catch {};
    try expectError(error.SdlFailed, Surface.loadBmpIo(garbage_stream));
}

/// A stream that takes `room` bytes and no more, at most `step` at a time,
/// and counts its closing. It gives no reason for a short write, which only
/// a stream made in C can do.
const Sink = struct {
    room: usize,
    step: usize = std.math.maxInt(usize),
    closed: u32 = 0,

    fn open(self: *Sink) !*IoStream {
        const iface: c.iostream.SDL_IOStreamInterface = .{
            .version = @sizeOf(c.iostream.SDL_IOStreamInterface),
            .size = null,
            .seek = seek,
            .read = null,
            .write = write,
            .flush = null,
            .close = close,
        };
        return IoStream.fromRaw(c.iostream.SDL_OpenIO(&iface, self) orelse return error.SdlFailed);
    }

    fn seek(_: ?*anyopaque, offset: i64, _: c.iostream.SDL_IOWhence) callconv(.c) i64 {
        return offset;
    }

    fn write(userdata: ?*anyopaque, _: ?*const anyopaque, size: usize, _: ?*c.iostream.SDL_IOStatus) callconv(.c) usize {
        const self: *Sink = @ptrCast(@alignCast(userdata.?));
        const taken = @min(size, self.room, self.step);
        self.room -= taken;
        return taken;
    }

    fn close(userdata: ?*anyopaque) callconv(.c) bool {
        const self: *Sink = @ptrCast(@alignCast(userdata.?));
        self.closed += 1;
        return true;
    }
};

test "a stream that takes a part of an image is a failure, and is left open on every path" {
    try headless.setUp();
    const src = try solid(8, 8, red);
    defer src.destroy();

    // SDL itself calls the cut PNG a success, which is why savePngIo does not
    // hand it the caller's stream.
    var cut: Sink = .{ .room = 10 };
    try expect(c.surface.SDL_SavePNG_IO(src.toRaw(), (try cut.open()).toRaw(), true));
    try expectEqual(@as(u32, 1), cut.closed);
    cut = .{ .room = 10 };
    const cut_stream = try cut.open();
    try expectError(error.SdlFailed, src.savePngIo(cut_stream));
    try expect(err.lastError().len > 0);
    try expectEqual(@as(u32, 0), cut.closed);
    try cut_stream.close();
    try expectEqual(@as(u32, 1), cut.closed);

    var whole: Sink = .{ .room = 1 << 20 };
    const whole_stream = try whole.open();
    try src.savePngIo(whole_stream);
    try expect(whole.room < 1 << 20);
    try expectEqual(@as(u32, 0), whole.closed);
    try whole_stream.close();

    // Seven bytes at a time, the same image as in one piece.
    var slow: Sink = .{ .room = 1 << 20, .step = 7 };
    const slow_stream = try slow.open();
    try src.savePngIo(slow_stream);
    try expectEqual(whole.room, slow.room);
    try expectEqual(@as(u32, 0), slow.closed);
    try slow_stream.close();

    // SDL has no BMP of 4 bits a pixel.
    const four_bits = try Surface.create(4, 4, .index4msb);
    defer four_bits.destroy();
    _ = try four_bits.createPalette();
    var unprepared: Sink = .{ .room = 1 << 20 };
    const unprepared_stream = try unprepared.open();
    try expectError(error.SdlFailed, four_bits.saveBmpIo(unprepared_stream));
    try expectEqual(@as(u32, 0), unprepared.closed);
    try unprepared_stream.close();
    var saved: Sink = .{ .room = 1 << 20 };
    const saved_stream = try saved.open();
    try src.saveBmpIo(saved_stream);
    try expectEqual(@as(u32, 0), saved.closed);
    try saved_stream.close();

    try expectError(error.SdlFailed, src.savePng(".zig-cache/tmp/zplatform-no-such-directory/image.png"));
}

test "P010 is for the caller's own pixels, in a colorspace that is named" {
    try headless.setUp();
    // What SDL refuses here (UPSTREAM.md): when either passes, SDL has changed.
    try expectError(error.SdlFailed, Surface.create(4, 2, .p010));
    try expectEqualStrings("That operation is not supported", err.lastError());
    const src: [4 * 4 * 2]u8 = @splat(0xff);
    var dst: [8 * 2 + 8]u8 = @splat(0);
    const from: surface.Image([]const u8) = .{ .bytes = &src, .format = .rgba32, .pitch = 16 };
    const to: surface.Image([]u8) = .{ .bytes = &dst, .format = .p010, .pitch = 8 };
    try expectError(error.SdlFailed, surface.convertPixels(4, 2, from, to, .{}));
    try expectEqualStrings("Unsupported YUV colorspace", err.lastError());

    try surface.convertPixels(4, 2, from, to, .{ .dst_colorspace = .bt2020_full });
    const plain = dst;
    // The destination's properties say how bright its white is.
    const props = try properties.Properties.create();
    defer props.destroy();
    try props.set(.SDL_PROP_SURFACE_SDR_WHITE_POINT_FLOAT, 1000);
    try surface.convertPixels(4, 2, from, to, .{ .dst_colorspace = .bt2020_full, .dst_props = props });
    try expect(std.mem.readInt(u16, dst[0..2], .native) > std.mem.readInt(u16, plain[0..2], .native));
}

test "pixels convert and premultiply between caller buffers" {
    try headless.setUp();
    // RGBA32 is the bytes R, G, B, A in memory, whatever the byte order.
    const src = [_]u8{ 0x80, 0x40, 0x20, 0x80, 0x80, 0x40, 0x20, 0x80, 0x80, 0x40, 0x20, 0x80, 0x80, 0x40, 0x20, 0x80 };
    var dst: [4 * 4]u8 = undefined;
    try surface.convertPixels(2, 2, .{ .bytes = &src, .format = .rgba32, .pitch = 8 }, .{ .bytes = &dst, .format = .bgra32, .pitch = 8 }, .{});
    try expectEqualSlices(u8, &[_]u8{ 0x20, 0x40, 0x80, 0x80 }, dst[0..4]);

    var premultiplied: [4 * 4]u8 = undefined;
    try surface.premultiplyAlpha(2, 2, .{ .bytes = &src, .format = .rgba32, .pitch = 8 }, .{ .bytes = &premultiplied, .format = .rgba32, .pitch = 8 }, false);
    try expectEqual(@as(u8, 0x80), premultiplied[3]);
    try expect(premultiplied[0] < 0x80 and premultiplied[0] >= 0x3f);

    var again: [4 * 4]u8 = undefined;
    try surface.convertPixels(
        2,
        2,
        .{ .bytes = &src, .format = .rgba32, .pitch = 8 },
        .{ .bytes = &again, .format = .rgba32, .pitch = 8 },
        .{ .dst_colorspace = .srgb },
    );
    try expectEqualSlices(u8, &src, &again);
    try expectError(error.SdlFailed, surface.convertPixels(2, 2, .{ .bytes = &src, .format = .rgba8888, .pitch = 0 }, .{ .bytes = &dst, .format = .rgba8888, .pitch = 8 }, .{}));
}

test "an image without pixels converts without SDL, and one SDL cannot count is refused" {
    try headless.setUp();
    // SDL would copy 100 rows, or take a width of 0 as 2^32.
    const none: []u8 = &.{};
    for ([_][2]c_int{ .{ 0, 100 }, .{ 100, 0 }, .{ 0, 0 } }) |size| {
        for ([_]PixelFormat{ .argb8888, .yuy2, .iyuv, .p010, .mjpg }) |format| {
            const src: surface.Image([]const u8) = .{ .bytes = none, .format = format, .pitch = 400 };
            const dst: surface.Image([]u8) = .{ .bytes = none, .format = .argb8888, .pitch = 400 };
            try surface.convertPixels(size[0], size[1], src, dst, .{});
            try surface.premultiplyAlpha(size[0], size[1], src, dst, false);
        }
    }

    // safe: only the lengths are read; the call fails before the bytes are.
    var byte: [1]u8 = undefined;
    const long = @as([*]u8, &byte)[0 .. 1 << 32];
    const rows: surface.Image([]u8) = .{ .bytes = long, .format = .argb8888, .pitch = 1 << 16 };
    const rows_read: surface.Image([]const u8) = .{ .bytes = long, .format = .argb8888, .pitch = 1 << 16 };
    try expectError(error.TooLong, surface.convertPixels(4, 1 << 15, rows_read, rows, .{}));
    try expectError(error.TooLong, surface.premultiplyAlpha(4, 1 << 15, rows_read, rows, false));
    // One row, whose copy of 4 bytes a pixel would have a pitch of 0.
    try expectError(error.TooLong, surface.convertPixels(1 << 30, 1, .{ .bytes = long, .format = .nv12, .pitch = 1 << 30 }, .{ .bytes = long, .format = .rgb332, .pitch = 1 << 30 }, .{}));
}

test "imageLen counts the planes SDL reads" {
    try headless.setUp();
    try expectEqual(@as(usize, 3 * 16), surface.imageLen(.rgba8888, 4, 3, 16));
    // Y plane, then two chroma planes of half the pitch and half the rows.
    try expectEqual(@as(usize, 4 * 3 + 2 * 2 * 2), surface.imageLen(.iyuv, 4, 3, 4));
    try expectEqual(@as(usize, 4 * 3 + 4 * 2), surface.imageLen(.nv12, 4, 3, 4));
    try expectEqual(@as(usize, 8 * 3 + 8 * 2), surface.imageLen(.p010, 4, 3, 8));
    // SDL rounds an odd chroma pitch up: 40 bytes of Y, then 4 rows of 6.
    try expectEqual(@as(usize, 5 * 8 + 6 * 4), surface.imageLen(.p010, 2, 8, 5));
    try expectEqual(@as(usize, 1000), surface.imageLen(.mjpg, 64, 64, 1000));
    try expectEqual(@as(usize, 0), surface.imageLen(.rgba8888, 4, -1, 16));
    try expectEqual(@as(usize, 0), surface.imageLen(.rgba8888, 4, 3, 0));
}

test "a surface's properties are its own, and the format's colorspace can change" {
    try headless.setUp();
    const s = try solid(1, 1, red);
    defer s.destroy();
    const props = try s.getProperties();
    try props.set(.SDL_PROP_SURFACE_HOTSPOT_X_NUMBER, 3);
    try expectEqual(@as(i64, 3), (try s.getProperties()).get(.SDL_PROP_SURFACE_HOTSPOT_X_NUMBER, 0));
    try s.setColorspace(.srgb_linear);
    try expectEqual(pixels.Colorspace.srgb_linear, s.getColorspace());
    try s.premultiplyAlpha(true);
    try expectEqual(red, try s.readPixel(0, 0));
}

const Frame = struct {
    src: *Surface,
    dst: *Surface,
    color: u32 = 0,

    pub fn run(self: *Frame) !void {
        try self.dst.fillRect(null, self.color);
        try self.dst.fillRect(.{ .x = 1, .y = 1, .w = 2, .h = 2 }, self.dst.mapRgba(1, 2, 3, 4));
        try self.src.blit(null, self.dst, .{ .x = 2, .y = 2, .w = 0, .h = 0 });
        try self.src.blitScaled(null, self.dst, null, .nearest);
        self.color = self.dst.mapRgb(9, 9, 9);
    }
};

test "a blit between two existing surfaces, a fill and pixel mapping allocate nothing" {
    try headless.setUp();
    const src = try solid(4, 4, red);
    defer src.destroy();
    try src.setBlendMode(.blend);
    const dst = try Surface.create(16, 16, .xrgb8888);
    defer dst.destroy();
    var frame: Frame = .{ .src = src, .dst = dst };
    try allocation.expectNone(&frame);
}
