const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const c_enum = @import("c/enum.zig");
const err = @import("error.zig");
const pixels = @import("pixels.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");

const PixelFormat = pixels.PixelFormat;
const Colorspace = pixels.Colorspace;
const Palette = pixels.Palette;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

/// A packed 32-bit format with a channel order SDL does not define (15),
/// which SDL refuses.
const bogus: PixelFormat = @fromBackingInt(0x16F62004);

fn upper(comptime text: []const u8) []const u8 {
    comptime {
        var out: [text.len]u8 = undefined;
        for (text, 0..) |byte, i| out[i] = std.ascii.toUpper(byte);
        const done = out;
        return &done;
    }
}

test "every named format is SDL's constant, by the name SDL gives it" {
    try headless.setUp();
    @setEvalBranchQuota(20_000);
    inline for (@typeInfo(PixelFormat).@"enum".field_names) |field| {
        const format = @field(PixelFormat, field);
        try expectEqualStrings("SDL_PIXELFORMAT_" ++ comptime upper(field), format.getName());
    }
    const unnamed: PixelFormat = @fromBackingInt(0x7fff_0000);
    try expectEqualStrings("SDL_PIXELFORMAT_UNKNOWN", unnamed.getName());
}

test "the byte-order aliases name the bytes in memory" {
    try headless.setUp();
    const details = try PixelFormat.rgba32.getDetails();
    const pixel = pixels.mapRgba(details, null, 0x11, 0x22, 0x33, 0x44);
    try expectEqual([4]u8{ 0x11, 0x22, 0x33, 0x44 }, std.mem.toBytes(pixel));
    const argb = pixels.mapRgba(try PixelFormat.argb32.getDetails(), null, 0x11, 0x22, 0x33, 0x44);
    try expectEqual([4]u8{ 0x44, 0x11, 0x22, 0x33 }, std.mem.toBytes(argb));
    try expectEqual(if (builtin.target.cpu.arch.endian() == .little) PixelFormat.abgr8888 else PixelFormat.rgba8888, PixelFormat.rgba32);
    try expectEqual(Colorspace.srgb, Colorspace.rgb_default);
    try expectEqual(Colorspace.bt601_limited, Colorspace.yuv_default);
}

test "the predicates and accessors read the format's fields" {
    try headless.setUp();
    try expect(PixelFormat.index8.isIndexed());
    try expectEqual(@as(?pixels.BitmapOrder, .none), PixelFormat.index8.bitmapOrder());
    try expectEqual(@as(?pixels.BitmapOrder, .@"1234"), PixelFormat.index1msb.bitmapOrder());
    try expectEqual(@as(?pixels.BitmapOrder, .@"4321"), PixelFormat.index4lsb.bitmapOrder());
    try expectEqual(@as(?pixels.PixelType, .index1), PixelFormat.index1lsb.pixelType());
    try expectEqual(@as(u8, 1), PixelFormat.index1lsb.bitsPerPixel());
    try expectEqual(@as(u8, 0), PixelFormat.index1lsb.bytesPerPixel());
    try expectEqual(@as(?pixels.PackedOrder, null), PixelFormat.index8.packedOrder());

    const rgba = PixelFormat.rgba8888;
    try expect(rgba.isPacked() and rgba.isAlpha() and !rgba.isIndexed() and !rgba.isArray() and !rgba.isFourcc());
    try expectEqual(@as(?pixels.PixelType, .packed32), rgba.pixelType());
    try expectEqual(@as(?pixels.PackedOrder, .rgba), rgba.packedOrder());
    try expectEqual(@as(?pixels.PackedLayout, .@"8888"), rgba.packedLayout());
    try expectEqual(@as(?pixels.ArrayOrder, null), rgba.arrayOrder());
    try expectEqual(@as(u8, 32), rgba.bitsPerPixel());
    try expectEqual(@as(u8, 4), rgba.bytesPerPixel());
    try expectEqual(@as(u8, 24), PixelFormat.xrgb8888.bitsPerPixel());
    try expect(!PixelFormat.xrgb8888.isAlpha());

    try expect(PixelFormat.argb2101010.is10Bit());
    try expectEqual(@as(?pixels.PackedLayout, .@"2101010"), PixelFormat.argb2101010.packedLayout());
    try expect(PixelFormat.rgb24.isArray());
    try expectEqual(@as(?pixels.ArrayOrder, .rgb), PixelFormat.rgb24.arrayOrder());
    try expect(PixelFormat.rgba128_float.isFloat() and PixelFormat.rgba128_float.isArray());
    try expectEqual(@as(u8, 16), PixelFormat.rgba128_float.bytesPerPixel());

    const yuy2 = PixelFormat.yuy2;
    try expect(yuy2.isFourcc() and !yuy2.isPacked() and !yuy2.isIndexed() and !yuy2.isAlpha());
    try expectEqual(@as(?pixels.PixelType, null), yuy2.pixelType());
    try expectEqual(@as(u8, 0), yuy2.bitsPerPixel());
    try expectEqual(@as(u8, 2), yuy2.bytesPerPixel());
    try expectEqual(@as(u8, 1), PixelFormat.nv12.bytesPerPixel());
    try expect(!PixelFormat.unknown.isFourcc());
}

test "masks read back to their format, and SDL's failures are reported" {
    try headless.setUp();
    const masks = try PixelFormat.argb8888.getMasks();
    try expectEqual(pixels.Masks{ .bits_per_pixel = 32, .r = 0x00ff0000, .g = 0x0000ff00, .b = 0x000000ff, .a = 0xff000000 }, masks);
    try expectEqual(@as(?PixelFormat, .argb8888), PixelFormat.getForMasks(masks));
    const rgb565 = try PixelFormat.rgb565.getMasks();
    try expectEqual(@as(c_int, 16), rgb565.bits_per_pixel);
    try expectEqual(@as(?PixelFormat, .rgb565), PixelFormat.getForMasks(rgb565));
    // A FOURCC format has no masks; the packed YUV ones have 32 bits.
    try expectEqual(pixels.Masks{ .bits_per_pixel = 32, .r = 0, .g = 0, .b = 0, .a = 0 }, try PixelFormat.yuy2.getMasks());

    try expectEqual(@as(?PixelFormat, null), PixelFormat.getForMasks(.{ .bits_per_pixel = 13, .r = 1, .g = 2, .b = 4, .a = 0 }));
    try expectError(error.SdlFailed, bogus.getMasks());
    try expect(err.lastError().len > 0);
}

test "details are SDL's, the same each time, and match the masks" {
    try headless.setUp();
    const details = try PixelFormat.rgb565.getDetails();
    try expectEqual(details, try PixelFormat.rgb565.getDetails());
    try expectEqual(@as(c.pixels.SDL_PixelFormat, @backingInt(PixelFormat.rgb565)), details.format);
    try expectEqual(@as(u8, 16), details.bits_per_pixel);
    try expectEqual(@as(u8, 2), details.bytes_per_pixel);
    try expectEqual(@as(u32, 0xf800), details.Rmask);
    try expectEqual(@as(u8, 11), details.Rshift);
    try expectEqual(@as(u8, 6), details.Gbits);

    try expectError(error.SdlFailed, bogus.getDetails());
    try expect(err.lastError().len > 0);
}

test "a color maps to a pixel and reads back, widened from the format's bits" {
    try headless.setUp();
    const rgba = try PixelFormat.rgba8888.getDetails();
    try expectEqual(@as(u32, 0x11223344), pixels.mapRgba(rgba, null, 0x11, 0x22, 0x33, 0x44));
    try expectEqual(@as(u32, 0x112233ff), pixels.mapRgb(rgba, null, 0x11, 0x22, 0x33));
    try expectEqual(pixels.Color{ .r = 0x11, .g = 0x22, .b = 0x33, .a = 0x44 }, pixels.getRgba(0x11223344, rgba, null));
    try expectEqual(pixels.Rgb{ .r = 0x11, .g = 0x22, .b = 0x33 }, pixels.getRgb(0x11223344, rgba, null));

    const rgb565 = try PixelFormat.rgb565.getDetails();
    const white = pixels.mapRgba(rgb565, null, 0xff, 0xff, 0xff, 0x10);
    try expectEqual(@as(u32, 0xffff), white);
    // No alpha channel: alpha reads as full, and 5 bits widen to 8.
    try expectEqual(pixels.Color{ .r = 0xff, .g = 0xff, .b = 0xff, .a = 0xff }, pixels.getRgba(white, rgb565, null));
    try expectEqual(pixels.Rgb{ .r = 0x84, .g = 0, .b = 0 }, pixels.getRgb(0x8000, rgb565, null));
}

test "an indexed format maps through its palette, and reads black past it or without one" {
    try headless.setUp();
    const palette = try Palette.create(3);
    defer palette.destroy();
    palette.setColors(&.{
        .{ .r = 0, .g = 0, .b = 0, .a = 255 },
        .{ .r = 250, .g = 10, .b = 10, .a = 255 },
        .{ .r = 10, .g = 10, .b = 250, .a = 255 },
    }, 0);
    const index8 = try PixelFormat.index8.getDetails();
    try expectEqual(@as(u32, 1), pixels.mapRgb(index8, palette, 255, 0, 0));
    try expectEqual(@as(u32, 2), pixels.mapRgba(index8, palette, 0, 0, 200, 255));
    try expectEqual(pixels.Rgb{ .r = 10, .g = 10, .b = 250 }, pixels.getRgb(2, index8, palette));
    try expectEqual(pixels.Color{ .r = 250, .g = 10, .b = 10, .a = 255 }, pixels.getRgba(1, index8, palette));
    try expectEqual(pixels.Color{ .r = 0, .g = 0, .b = 0, .a = 0 }, pixels.getRgba(3, index8, palette));
    try expectEqual(pixels.Rgb{ .r = 0, .g = 0, .b = 0 }, pixels.getRgb(1, index8, null));
    // Without a palette SDL cannot map, and says why.
    try expectEqual(@as(u32, 0), pixels.mapRgb(index8, null, 255, 0, 0));
    try expect(std.mem.find(u8, err.lastError(), "palette") != null);
}

test "a palette starts white, takes colors at an offset, and refuses no colors or too many" {
    try headless.setUp();
    const palette = try Palette.create(4);
    defer palette.destroy();
    for (palette.colors()) |color| try expectEqual(pixels.Color{ .r = 255, .g = 255, .b = 255, .a = 255 }, color);
    const red: pixels.Color = .{ .r = 255, .g = 0, .b = 0, .a = 255 };
    palette.setColors(&.{ red, red }, 2);
    try expectEqual(@as(usize, 4), palette.colors().len);
    try expectEqual(red, palette.colors()[3]);
    try expectEqual(@as(u8, 255), palette.colors()[1].g);
    palette.setColors(&.{}, 4);
    try expectEqual(palette, Palette.fromRaw(palette.toRaw()));

    try expectError(error.SdlFailed, Palette.create(0));
    try expect(err.lastError().len > 0);
    if (@bitSizeOf(usize) > @bitSizeOf(c_int)) {
        try expectError(error.TooLong, Palette.create(@as(usize, std.math.maxInt(c_int)) + 1));
    }
}

test "a colorspace is its parts, and define packs them back" {
    try headless.setUp();
    const srgb = Colorspace.srgb;
    try expectEqual(@as(?pixels.ColorType, .rgb), srgb.colorType());
    try expectEqual(@as(?pixels.ColorRange, .full), srgb.range());
    try expectEqual(@as(?pixels.ColorPrimaries, .bt709), srgb.primaries());
    try expectEqual(@as(?pixels.TransferCharacteristics, .srgb), srgb.transfer());
    try expectEqual(@as(?pixels.MatrixCoefficients, .identity), srgb.matrix());
    try expectEqual(@as(?pixels.ChromaLocation, .none), srgb.chroma());
    try expectEqual(srgb, Colorspace.define(.rgb, .full, .bt709, .srgb, .identity, .none));
    try expect(srgb.isFullRange() and !srgb.isLimitedRange());

    const bt601 = Colorspace.bt601_limited;
    try expect(bt601.isMatrixBt601() and !bt601.isMatrixBt709() and bt601.isLimitedRange());
    try expectEqual(@as(?pixels.ChromaLocation, .left), bt601.chroma());
    try expect(Colorspace.bt709_full.isMatrixBt709() and Colorspace.bt709_full.isFullRange());
    try expect(Colorspace.bt2020_limited.isMatrixBt2020Ncl());
    try expectEqual(Colorspace.hdr10, Colorspace.define(.rgb, .full, .bt2020, .pq, .identity, .none));

    // A combination SDL does not name is still a colorspace.
    const custom = Colorspace.define(.ycbcr, .limited, .custom, .custom, .custom, .topleft);
    try expectEqual(@as(?pixels.TransferCharacteristics, .custom), custom.transfer());
    try expectEqual(@as(?pixels.ChromaLocation, .topleft), custom.chroma());
    // A part this SDL does not name reads as null.
    const odd: Colorspace = @fromBackingInt(c_enum.fromUnsigned(0xf000_0000));
    try expectEqual(@as(?pixels.ColorType, null), odd.colorType());
}

const Mapping = struct {
    format: PixelFormat,
    sink: u32 = 0,

    pub fn run(self: *Mapping) !void {
        const details = try self.format.getDetails();
        const pixel = pixels.mapRgba(details, null, 1, 2, 3, 4);
        const color = pixels.getRgba(pixel, details, null);
        const rgb = pixels.getRgb(pixels.mapRgb(details, null, 5, 6, 7), details, null);
        self.sink +%= pixel +% color.a +% rgb.b;
    }
};

test "mapping a color, reading it back and looking up the format allocate nothing" {
    try headless.setUp();
    var mapping: Mapping = .{ .format = .argb8888 };
    try allocation.expectNone(&mapping);
    try expect(mapping.sink != 0);
}
