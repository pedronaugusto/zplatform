const std = @import("std");
const c = @import("../c.zig");
const pixels = @import("../pixels.zig");
const unlocked = @import("unlocked.zig");
const headless = @import("../testing/headless.zig");
const Surface = @import("../surface.zig").Surface;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

const red: pixels.Color = .{ .r = 255, .g = 0, .b = 0, .a = 255 };

/// A red surface of `side` by `side` that a blit has encoded.
fn encoded(side: c_int, format: pixels.Format) !*Surface {
    const s = try Surface.create(side, side, format);
    errdefer s.destroy();
    try s.fillRect(null, s.mapRgb(255, 0, 0));
    try s.setColorKey(s.mapRgb(0, 0, 0));
    try s.setRle(true);
    const dst = try Surface.create(side, side, format);
    defer dst.destroy();
    try s.setBlendMode(.none);
    try s.blit(null, dst, null);
    try expect(s.mustLock());
    return s;
}

test "an RLE surface is copied with its pixels and properties, and stays as it is" {
    try headless.setUp();
    for ([_]pixels.Format{ .argb8888, .xrgb8888 }) |format| {
        const image = try encoded(8, format);
        defer image.destroy();
        const hot_x = c.surface.SDL_PROP_SURFACE_HOTSPOT_X_NUMBER;
        try (try image.getProperties()).setNumber(hot_x, 5);

        const copy = (try unlocked.copyOf(image)).?;
        defer copy.destroy();
        try expectEqual(pixels.Format.argb8888, copy.getFormat());
        try expect(!copy.hasRle());
        try expectEqual(red, try copy.readPixel(7, 7));
        try expectEqual(@as(i64, 5), (try copy.getProperties()).getNumber(hot_x, 0));

        // A blit from either encodes the caller's alone.
        const dst = try Surface.create(8, 8, format);
        defer dst.destroy();
        try image.blit(null, dst, null);
        try copy.blit(null, dst, null);
        try expect(image.hasRle());
        try expect(image.mustLock());
        try expect(!copy.mustLock());
    }
}

test "an alternate image with RLE is copied, and one without is shared" {
    try headless.setUp();
    const base = try Surface.create(8, 8, .argb8888);
    defer base.destroy();
    const large = try encoded(16, .argb8888);
    defer large.destroy();
    const larger = try Surface.create(32, 32, .argb8888);
    defer larger.destroy();
    try base.addAlternateImage(large);
    try base.addAlternateImage(larger);

    const copy = (try unlocked.copyOf(base)).?;
    defer copy.destroy();
    const images = try copy.getImages();
    defer images.deinit();
    try expectEqual(@as(usize, 3), images.items.len);
    try expect(images.items[1] != large);
    try expect(!images.items[1].hasRle());
    try expectEqual(@as(c_int, 16), images.items[1].getWidth());
    try expectEqual(red, try images.items[1].readPixel(15, 15));
    try expectEqual(larger, images.items[2]);

    const own = try base.getImages();
    defer own.deinit();
    try expectEqual(large, own.items[1]);
    try expect(large.hasRle());
}

test "an alternate image over the caller's memory is copied, and may lose it" {
    try headless.setUp();
    const base = try Surface.create(8, 8, .argb8888);
    defer base.destroy();
    var bytes: [16 * 16 * 4]u8 = undefined;
    const large = try Surface.createFrom(16, 16, .argb8888, &bytes, 16 * 4);
    defer large.destroy();
    try large.fillRect(null, large.mapRgb(255, 0, 0));
    try base.addAlternateImage(large);

    const copy = (try unlocked.copyOf(base)).?;
    defer copy.destroy();
    @memset(&bytes, 0);
    const images = try copy.getImages();
    defer images.deinit();
    try expectEqual(@as(usize, 2), images.items.len);
    try expect(!images.items[1].getFlags().preallocated);
    try expectEqual(red, try images.items[1].readPixel(15, 15));
}

test "a surface without RLE is not copied" {
    try headless.requireSeam();
    const image = try Surface.create(8, 8, .argb8888);
    defer image.destroy();
    const before = headless.counts().allocations;
    try expectEqual(@as(?*Surface, null), try unlocked.copyOf(image));
    try expectEqual(before, headless.counts().allocations);

    const large = try Surface.create(16, 16, .argb8888);
    defer large.destroy();
    try image.addAlternateImage(large);
    try expectEqual(@as(?*Surface, null), try unlocked.copyOf(image));
}
