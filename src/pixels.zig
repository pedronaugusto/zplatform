//! Pixel formats, colorspaces, colors and palettes (`SDL_pixels.h`).
//!
//! A `PixelFormat` and a `Colorspace` are SDL's own 32-bit words, read
//! through methods: `format.bytesPerPixel()`, `format.isIndexed()`,
//! `colorspace.isFullRange()`. Each method is SDL's macro of the same name,
//! which the ABI check compares with C's.
//!
//! `getDetails` hands out SDL's table for a format: the masks, shifts and
//! bit counts that `mapRgb` and `getRgb` work from. SDL fills it once per
//! format, on first use, and keeps it until `SDL_Quit`.
//!
//! A `Palette` is SDL's, reference-counted: whoever creates one destroys it,
//! and a surface that uses it holds a reference of its own.
//!
//! Every function here is safe on any thread, as long as no other thread
//! changes or destroys a palette it reads.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const c_enum = @import("c/enum.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");

const Error = err.Error;

/// A pixel format, as SDL's `SDL_PixelFormat`. Non-exhaustive: SDL adds
/// formats in later versions, and the dynamic API can put a newer SDL in
/// place, so a format from SDL may have no field here.
///
/// SDL's eight byte-order aliases (`SDL_PIXELFORMAT_RGBA32` and the rest)
/// name the packed format that has those bytes in memory on this target, so
/// each is the same value as one field. Zig enums hold each value once, so
/// they are declarations: `PixelFormat.rgba32`.
pub const PixelFormat = enum(c.pixels.SDL_PixelFormat) {
    /// No format, or a format SDL could not tell.
    unknown = c.pixels.SDL_PIXELFORMAT_UNKNOWN,
    index1lsb = c.pixels.SDL_PIXELFORMAT_INDEX1LSB,
    index1msb = c.pixels.SDL_PIXELFORMAT_INDEX1MSB,
    index2lsb = c.pixels.SDL_PIXELFORMAT_INDEX2LSB,
    index2msb = c.pixels.SDL_PIXELFORMAT_INDEX2MSB,
    index4lsb = c.pixels.SDL_PIXELFORMAT_INDEX4LSB,
    index4msb = c.pixels.SDL_PIXELFORMAT_INDEX4MSB,
    index8 = c.pixels.SDL_PIXELFORMAT_INDEX8,
    rgb332 = c.pixels.SDL_PIXELFORMAT_RGB332,
    xrgb4444 = c.pixels.SDL_PIXELFORMAT_XRGB4444,
    xbgr4444 = c.pixels.SDL_PIXELFORMAT_XBGR4444,
    xrgb1555 = c.pixels.SDL_PIXELFORMAT_XRGB1555,
    xbgr1555 = c.pixels.SDL_PIXELFORMAT_XBGR1555,
    argb4444 = c.pixels.SDL_PIXELFORMAT_ARGB4444,
    rgba4444 = c.pixels.SDL_PIXELFORMAT_RGBA4444,
    abgr4444 = c.pixels.SDL_PIXELFORMAT_ABGR4444,
    bgra4444 = c.pixels.SDL_PIXELFORMAT_BGRA4444,
    argb1555 = c.pixels.SDL_PIXELFORMAT_ARGB1555,
    rgba5551 = c.pixels.SDL_PIXELFORMAT_RGBA5551,
    abgr1555 = c.pixels.SDL_PIXELFORMAT_ABGR1555,
    bgra5551 = c.pixels.SDL_PIXELFORMAT_BGRA5551,
    rgb565 = c.pixels.SDL_PIXELFORMAT_RGB565,
    bgr565 = c.pixels.SDL_PIXELFORMAT_BGR565,
    rgb24 = c.pixels.SDL_PIXELFORMAT_RGB24,
    bgr24 = c.pixels.SDL_PIXELFORMAT_BGR24,
    xrgb8888 = c.pixels.SDL_PIXELFORMAT_XRGB8888,
    rgbx8888 = c.pixels.SDL_PIXELFORMAT_RGBX8888,
    xbgr8888 = c.pixels.SDL_PIXELFORMAT_XBGR8888,
    bgrx8888 = c.pixels.SDL_PIXELFORMAT_BGRX8888,
    argb8888 = c.pixels.SDL_PIXELFORMAT_ARGB8888,
    rgba8888 = c.pixels.SDL_PIXELFORMAT_RGBA8888,
    abgr8888 = c.pixels.SDL_PIXELFORMAT_ABGR8888,
    bgra8888 = c.pixels.SDL_PIXELFORMAT_BGRA8888,
    xrgb2101010 = c.pixels.SDL_PIXELFORMAT_XRGB2101010,
    xbgr2101010 = c.pixels.SDL_PIXELFORMAT_XBGR2101010,
    argb2101010 = c.pixels.SDL_PIXELFORMAT_ARGB2101010,
    abgr2101010 = c.pixels.SDL_PIXELFORMAT_ABGR2101010,
    rgb48 = c.pixels.SDL_PIXELFORMAT_RGB48,
    bgr48 = c.pixels.SDL_PIXELFORMAT_BGR48,
    rgba64 = c.pixels.SDL_PIXELFORMAT_RGBA64,
    argb64 = c.pixels.SDL_PIXELFORMAT_ARGB64,
    bgra64 = c.pixels.SDL_PIXELFORMAT_BGRA64,
    abgr64 = c.pixels.SDL_PIXELFORMAT_ABGR64,
    rgb48_float = c.pixels.SDL_PIXELFORMAT_RGB48_FLOAT,
    bgr48_float = c.pixels.SDL_PIXELFORMAT_BGR48_FLOAT,
    rgba64_float = c.pixels.SDL_PIXELFORMAT_RGBA64_FLOAT,
    argb64_float = c.pixels.SDL_PIXELFORMAT_ARGB64_FLOAT,
    bgra64_float = c.pixels.SDL_PIXELFORMAT_BGRA64_FLOAT,
    abgr64_float = c.pixels.SDL_PIXELFORMAT_ABGR64_FLOAT,
    rgb96_float = c.pixels.SDL_PIXELFORMAT_RGB96_FLOAT,
    bgr96_float = c.pixels.SDL_PIXELFORMAT_BGR96_FLOAT,
    rgba128_float = c.pixels.SDL_PIXELFORMAT_RGBA128_FLOAT,
    argb128_float = c.pixels.SDL_PIXELFORMAT_ARGB128_FLOAT,
    bgra128_float = c.pixels.SDL_PIXELFORMAT_BGRA128_FLOAT,
    abgr128_float = c.pixels.SDL_PIXELFORMAT_ABGR128_FLOAT,
    /// Planar YUV: Y, then V, then U.
    yv12 = c.pixels.SDL_PIXELFORMAT_YV12,
    /// Planar YUV: Y, then U, then V.
    iyuv = c.pixels.SDL_PIXELFORMAT_IYUV,
    /// Packed YUV: Y0, U0, Y1, V0.
    yuy2 = c.pixels.SDL_PIXELFORMAT_YUY2,
    /// Packed YUV: U0, Y0, V0, Y1.
    uyvy = c.pixels.SDL_PIXELFORMAT_UYVY,
    /// Packed YUV: Y0, V0, Y1, U0.
    yvyu = c.pixels.SDL_PIXELFORMAT_YVYU,
    /// Planar YUV: Y, then interleaved U and V.
    nv12 = c.pixels.SDL_PIXELFORMAT_NV12,
    /// Planar YUV: Y, then interleaved V and U.
    nv21 = c.pixels.SDL_PIXELFORMAT_NV21,
    /// Planar YUV, 10 bits in 16: Y, then interleaved U and V.
    p010 = c.pixels.SDL_PIXELFORMAT_P010,
    /// An Android video texture.
    external_oes = c.pixels.SDL_PIXELFORMAT_EXTERNAL_OES,
    /// Motion JPEG.
    mjpg = c.pixels.SDL_PIXELFORMAT_MJPG,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_PixelFormat;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_PIXELFORMAT_";
    /// SDL's constants with the prefix and no field here: the byte-order
    /// aliases, each the same value as a field. They are the declarations
    /// below.
    pub const raw_omitted = .{
        "SDL_PIXELFORMAT_RGBA32", "SDL_PIXELFORMAT_ARGB32", "SDL_PIXELFORMAT_BGRA32", "SDL_PIXELFORMAT_ABGR32",
        "SDL_PIXELFORMAT_RGBX32", "SDL_PIXELFORMAT_XRGB32", "SDL_PIXELFORMAT_BGRX32", "SDL_PIXELFORMAT_XBGR32",
    };

    /// Red, green, blue and alpha bytes in that order in memory, on any
    /// target: `abgr8888` on a little-endian one.
    pub const rgba32: PixelFormat = @fromBackingInt(c.pixels.SDL_PIXELFORMAT_RGBA32);
    /// Alpha, red, green and blue bytes in that order in memory.
    pub const argb32: PixelFormat = @fromBackingInt(c.pixels.SDL_PIXELFORMAT_ARGB32);
    /// Blue, green, red and alpha bytes in that order in memory.
    pub const bgra32: PixelFormat = @fromBackingInt(c.pixels.SDL_PIXELFORMAT_BGRA32);
    /// Alpha, blue, green and red bytes in that order in memory.
    pub const abgr32: PixelFormat = @fromBackingInt(c.pixels.SDL_PIXELFORMAT_ABGR32);
    /// Red, green, blue and an unused byte in that order in memory.
    pub const rgbx32: PixelFormat = @fromBackingInt(c.pixels.SDL_PIXELFORMAT_RGBX32);
    /// An unused byte, red, green and blue in that order in memory.
    pub const xrgb32: PixelFormat = @fromBackingInt(c.pixels.SDL_PIXELFORMAT_XRGB32);
    /// Blue, green, red and an unused byte in that order in memory.
    pub const bgrx32: PixelFormat = @fromBackingInt(c.pixels.SDL_PIXELFORMAT_BGRX32);
    /// An unused byte, blue, green and red in that order in memory.
    pub const xbgr32: PixelFormat = @fromBackingInt(c.pixels.SDL_PIXELFORMAT_XBGR32);

    /// The format's name, SDL's constant spelt out
    /// (`"SDL_PIXELFORMAT_RGBA8888"`), or `"SDL_PIXELFORMAT_UNKNOWN"` for one
    /// SDL does not name. The string is SDL's, static, valid for the life of
    /// the process.
    pub fn getName(self: PixelFormat) [:0]const u8 {
        const name = c.pixels.SDL_GetPixelFormatName(@backingInt(self)) orelse
            aegis.assert.never("SDL_GetPixelFormatName returns a static string, never NULL");
        return std.mem.span(name);
    }

    /// The bits per pixel and the channel masks of the format. A FOURCC
    /// (YUV) format has no masks, and 32 or 0 bits per pixel. Fails for a
    /// format SDL does not know.
    pub fn getMasks(self: PixelFormat) Error!Masks {
        var masks: Masks = .{ .bits_per_pixel = 0, .r = 0, .g = 0, .b = 0, .a = 0 };
        try err.ok(c.pixels.SDL_GetMasksForPixelFormat(@backingInt(self), &masks.bits_per_pixel, &masks.r, &masks.g, &masks.b, &masks.a));
        return masks;
    }

    /// The format with these bits per pixel and masks, or null when SDL
    /// knows none. Where SDL has two names for one layout, it returns the
    /// one of the native byte order.
    pub fn getForMasks(masks: Masks) ?PixelFormat {
        const format: PixelFormat = @fromBackingInt(c.pixels.SDL_GetPixelFormatForMasks(masks.bits_per_pixel, masks.r, masks.g, masks.b, masks.a));
        return if (format == .unknown) null else format;
    }

    /// SDL's table for the format: its masks, shifts and bit counts, as
    /// `mapRgb` and `getRgb` take it.
    ///
    /// The table is SDL's, borrowed. SDL makes it on the first call for each
    /// format, allocating once, and frees every table at `SDL_Quit`: the
    /// pointer is valid until then, and the same on every call. Fails for a
    /// format SDL does not know, and when SDL cannot allocate the table.
    pub fn getDetails(self: PixelFormat) Error!*const Details {
        return err.nonNull(c.pixels.SDL_GetPixelFormatDetails(@backingInt(self)));
    }

    /// Whether pixels are indices into a palette.
    pub fn isIndexed(self: PixelFormat) bool {
        return c.pixels.SDL_ISPIXELFORMAT_INDEXED(@backingInt(self));
    }

    /// Whether each pixel is one 8, 16 or 32-bit word with the channels
    /// packed in it.
    pub fn isPacked(self: PixelFormat) bool {
        return c.pixels.SDL_ISPIXELFORMAT_PACKED(@backingInt(self));
    }

    /// Whether each pixel is an array of channels, one integer or float
    /// each.
    pub fn isArray(self: PixelFormat) bool {
        return c.pixels.SDL_ISPIXELFORMAT_ARRAY(@backingInt(self));
    }

    /// Whether the format is a packed 32-bit word with 10 bits per color.
    pub fn is10Bit(self: PixelFormat) bool {
        return c.pixels.SDL_ISPIXELFORMAT_10BIT(@backingInt(self));
    }

    /// Whether each channel is a float, 16 or 32 bits.
    pub fn isFloat(self: PixelFormat) bool {
        return c.pixels.SDL_ISPIXELFORMAT_FLOAT(@backingInt(self));
    }

    /// Whether the format has an alpha channel.
    pub fn isAlpha(self: PixelFormat) bool {
        return c.pixels.SDL_ISPIXELFORMAT_ALPHA(@backingInt(self));
    }

    /// Whether the format is a FOURCC code (the YUV formats, `mjpg`,
    /// `external_oes`) rather than a layout SDL describes in bits.
    pub fn isFourcc(self: PixelFormat) bool {
        return c.pixels.SDL_ISPIXELFORMAT_FOURCC(@backingInt(self));
    }

    /// Bits per pixel: 0 for a FOURCC format, and the bits that carry color
    /// for a packed one, which may be fewer than its bytes hold (`xrgb8888`
    /// is 24).
    pub fn bitsPerPixel(self: PixelFormat) u8 {
        // safe: SDL_BITSPERPIXEL masks to 8 bits.
        return @truncate(c.pixels.SDL_BITSPERPIXEL(@backingInt(self)));
    }

    /// Bytes per pixel: 2 for the packed YUV formats and `p010`, 1 for the
    /// other FOURCC formats, 0 for an indexed format of fewer than 8 bits.
    pub fn bytesPerPixel(self: PixelFormat) u8 {
        // safe: SDL_BYTESPERPIXEL masks to 8 bits.
        return @truncate(c.pixels.SDL_BYTESPERPIXEL(@backingInt(self)));
    }

    /// How the format stores pixels, or null for a FOURCC format, whose
    /// code has no such field, and for a type this SDL does not name.
    pub fn pixelType(self: PixelFormat) ?PixelType {
        if (self.isFourcc()) return null;
        return std.enums.fromInt(PixelType, c.pixels.SDL_PIXELTYPE(@backingInt(self)));
    }

    /// The bit order of an indexed format, or null for any other.
    pub fn bitmapOrder(self: PixelFormat) ?BitmapOrder {
        if (!self.isIndexed()) return null;
        return std.enums.fromInt(BitmapOrder, c.pixels.SDL_PIXELORDER(@backingInt(self)));
    }

    /// The channel order of a packed format, or null for any other.
    pub fn packedOrder(self: PixelFormat) ?PackedOrder {
        if (!self.isPacked()) return null;
        return std.enums.fromInt(PackedOrder, c.pixels.SDL_PIXELORDER(@backingInt(self)));
    }

    /// The channel order of an array format, or null for any other.
    pub fn arrayOrder(self: PixelFormat) ?ArrayOrder {
        if (!self.isArray()) return null;
        return std.enums.fromInt(ArrayOrder, c.pixels.SDL_PIXELORDER(@backingInt(self)));
    }

    /// The channel widths of a packed format, or null for any other.
    pub fn packedLayout(self: PixelFormat) ?PackedLayout {
        if (!self.isPacked()) return null;
        return std.enums.fromInt(PackedLayout, c.pixels.SDL_PIXELLAYOUT(@backingInt(self)));
    }
};

/// The bits per pixel and channel masks of a format, as
/// `PixelFormat.getMasks` returns them and `PixelFormat.getForMasks` takes
/// them.
pub const Masks = struct {
    /// Bits per pixel.
    bits_per_pixel: c_int,
    /// The red mask.
    r: u32,
    /// The green mask.
    g: u32,
    /// The blue mask.
    b: u32,
    /// The alpha mask, 0 for a format with no alpha.
    a: u32,
};

/// How a format stores its pixels, as `SDL_PixelType`.
pub const PixelType = enum(c.pixels.SDL_PixelType) {
    unknown = c.pixels.SDL_PIXELTYPE_UNKNOWN,
    index1 = c.pixels.SDL_PIXELTYPE_INDEX1,
    index4 = c.pixels.SDL_PIXELTYPE_INDEX4,
    index8 = c.pixels.SDL_PIXELTYPE_INDEX8,
    packed8 = c.pixels.SDL_PIXELTYPE_PACKED8,
    packed16 = c.pixels.SDL_PIXELTYPE_PACKED16,
    packed32 = c.pixels.SDL_PIXELTYPE_PACKED32,
    arrayu8 = c.pixels.SDL_PIXELTYPE_ARRAYU8,
    arrayu16 = c.pixels.SDL_PIXELTYPE_ARRAYU16,
    arrayu32 = c.pixels.SDL_PIXELTYPE_ARRAYU32,
    arrayf16 = c.pixels.SDL_PIXELTYPE_ARRAYF16,
    arrayf32 = c.pixels.SDL_PIXELTYPE_ARRAYF32,
    index2 = c.pixels.SDL_PIXELTYPE_INDEX2,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_PixelType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_PIXELTYPE_";
};

/// The bit order of an indexed format, as `SDL_BitmapOrder`.
pub const BitmapOrder = enum(c.pixels.SDL_BitmapOrder) {
    none = c.pixels.SDL_BITMAPORDER_NONE,
    /// The first pixel in the low bits of a byte (`index1lsb`).
    @"4321" = c.pixels.SDL_BITMAPORDER_4321,
    /// The first pixel in the high bits of a byte (`index1msb`).
    @"1234" = c.pixels.SDL_BITMAPORDER_1234,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_BitmapOrder;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_BITMAPORDER_";
};

/// The channel order of a packed format, high bits first, as
/// `SDL_PackedOrder`.
pub const PackedOrder = enum(c.pixels.SDL_PackedOrder) {
    none = c.pixels.SDL_PACKEDORDER_NONE,
    xrgb = c.pixels.SDL_PACKEDORDER_XRGB,
    rgbx = c.pixels.SDL_PACKEDORDER_RGBX,
    argb = c.pixels.SDL_PACKEDORDER_ARGB,
    rgba = c.pixels.SDL_PACKEDORDER_RGBA,
    xbgr = c.pixels.SDL_PACKEDORDER_XBGR,
    bgrx = c.pixels.SDL_PACKEDORDER_BGRX,
    abgr = c.pixels.SDL_PACKEDORDER_ABGR,
    bgra = c.pixels.SDL_PACKEDORDER_BGRA,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_PackedOrder;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_PACKEDORDER_";
};

/// The channel order of an array format, lowest address first, as
/// `SDL_ArrayOrder`.
pub const ArrayOrder = enum(c.pixels.SDL_ArrayOrder) {
    none = c.pixels.SDL_ARRAYORDER_NONE,
    rgb = c.pixels.SDL_ARRAYORDER_RGB,
    rgba = c.pixels.SDL_ARRAYORDER_RGBA,
    argb = c.pixels.SDL_ARRAYORDER_ARGB,
    bgr = c.pixels.SDL_ARRAYORDER_BGR,
    bgra = c.pixels.SDL_ARRAYORDER_BGRA,
    abgr = c.pixels.SDL_ARRAYORDER_ABGR,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_ArrayOrder;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_ARRAYORDER_";
};

/// The channel widths of a packed format, as `SDL_PackedLayout`.
pub const PackedLayout = enum(c.pixels.SDL_PackedLayout) {
    none = c.pixels.SDL_PACKEDLAYOUT_NONE,
    @"332" = c.pixels.SDL_PACKEDLAYOUT_332,
    @"4444" = c.pixels.SDL_PACKEDLAYOUT_4444,
    @"1555" = c.pixels.SDL_PACKEDLAYOUT_1555,
    @"5551" = c.pixels.SDL_PACKEDLAYOUT_5551,
    @"565" = c.pixels.SDL_PACKEDLAYOUT_565,
    @"8888" = c.pixels.SDL_PACKEDLAYOUT_8888,
    @"2101010" = c.pixels.SDL_PACKEDLAYOUT_2101010,
    @"1010102" = c.pixels.SDL_PACKEDLAYOUT_1010102,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_PackedLayout;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_PACKEDLAYOUT_";
};

/// A colorspace, as SDL's `SDL_Colorspace`: a color type, range,
/// primaries, transfer, matrix and chroma location packed in one word,
/// which the methods read. Non-exhaustive: `define` makes any combination,
/// and SDL takes it.
pub const Colorspace = enum(c.pixels.SDL_Colorspace) {
    /// No colorspace: SDL picks the format's default where it takes one.
    unknown = c.pixels.SDL_COLORSPACE_UNKNOWN,
    /// sRGB, the default for RGB formats.
    srgb = c.pixels.SDL_COLORSPACE_SRGB,
    /// sRGB primaries with a linear transfer.
    srgb_linear = c.pixels.SDL_COLORSPACE_SRGB_LINEAR,
    /// BT.2020 primaries with the PQ transfer.
    hdr10 = c.pixels.SDL_COLORSPACE_HDR10,
    /// Full-range BT.601, as JPEG uses it.
    jpeg = c.pixels.SDL_COLORSPACE_JPEG,
    /// Limited-range BT.601, the default for YUV formats.
    bt601_limited = c.pixels.SDL_COLORSPACE_BT601_LIMITED,
    /// Full-range BT.601.
    bt601_full = c.pixels.SDL_COLORSPACE_BT601_FULL,
    /// Limited-range BT.709.
    bt709_limited = c.pixels.SDL_COLORSPACE_BT709_LIMITED,
    /// Full-range BT.709.
    bt709_full = c.pixels.SDL_COLORSPACE_BT709_FULL,
    /// Limited-range BT.2020.
    bt2020_limited = c.pixels.SDL_COLORSPACE_BT2020_LIMITED,
    /// Full-range BT.2020.
    bt2020_full = c.pixels.SDL_COLORSPACE_BT2020_FULL,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_Colorspace;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_COLORSPACE_";
    /// SDL's constants with the prefix and no field here: the two defaults,
    /// each the same value as a field. They are the declarations below.
    pub const raw_omitted = .{ "SDL_COLORSPACE_RGB_DEFAULT", "SDL_COLORSPACE_YUV_DEFAULT" };

    /// The default for RGB formats: `srgb`.
    pub const rgb_default: Colorspace = @fromBackingInt(c.pixels.SDL_COLORSPACE_RGB_DEFAULT);
    /// The default for YUV formats: `bt601_limited`.
    pub const yuv_default: Colorspace = @fromBackingInt(c.pixels.SDL_COLORSPACE_YUV_DEFAULT);

    /// The colorspace of these parts, as `SDL_DEFINE_COLORSPACE` packs it.
    pub fn define(
        color_type: ColorType,
        color_range: ColorRange,
        color_primaries: ColorPrimaries,
        transfer_characteristics: TransferCharacteristics,
        matrix_coefficients: MatrixCoefficients,
        chroma_location: ChromaLocation,
    ) Colorspace {
        return @fromBackingInt(c_enum.fromUnsigned(c.pixels.SDL_DEFINE_COLORSPACE(
            @backingInt(color_type),
            @backingInt(color_range),
            @backingInt(color_primaries),
            @backingInt(transfer_characteristics),
            @backingInt(matrix_coefficients),
            @backingInt(chroma_location),
        )));
    }

    /// The color type, or null for one this SDL does not name.
    pub fn colorType(self: Colorspace) ?ColorType {
        return std.enums.fromInt(ColorType, c.pixels.SDL_COLORSPACETYPE(@backingInt(self)));
    }

    /// The range, or null for one this SDL does not name.
    pub fn range(self: Colorspace) ?ColorRange {
        return std.enums.fromInt(ColorRange, c.pixels.SDL_COLORSPACERANGE(@backingInt(self)));
    }

    /// The chroma sample location, or null for one this SDL does not name.
    pub fn chroma(self: Colorspace) ?ChromaLocation {
        return std.enums.fromInt(ChromaLocation, c.pixels.SDL_COLORSPACECHROMA(@backingInt(self)));
    }

    /// The primaries, or null for a value this SDL does not name.
    pub fn primaries(self: Colorspace) ?ColorPrimaries {
        return std.enums.fromInt(ColorPrimaries, c.pixels.SDL_COLORSPACEPRIMARIES(@backingInt(self)));
    }

    /// The transfer characteristics, or null for a value this SDL does not
    /// name.
    pub fn transfer(self: Colorspace) ?TransferCharacteristics {
        return std.enums.fromInt(TransferCharacteristics, c.pixels.SDL_COLORSPACETRANSFER(@backingInt(self)));
    }

    /// The matrix coefficients, or null for a value this SDL does not name.
    pub fn matrix(self: Colorspace) ?MatrixCoefficients {
        return std.enums.fromInt(MatrixCoefficients, c.pixels.SDL_COLORSPACEMATRIX(@backingInt(self)));
    }

    /// Whether the matrix is BT.601 (or BT.470BG, the same).
    pub fn isMatrixBt601(self: Colorspace) bool {
        return c.pixels.SDL_ISCOLORSPACE_MATRIX_BT601(@backingInt(self));
    }

    /// Whether the matrix is BT.709.
    pub fn isMatrixBt709(self: Colorspace) bool {
        return c.pixels.SDL_ISCOLORSPACE_MATRIX_BT709(@backingInt(self));
    }

    /// Whether the matrix is BT.2020 non-constant luminance.
    pub fn isMatrixBt2020Ncl(self: Colorspace) bool {
        return c.pixels.SDL_ISCOLORSPACE_MATRIX_BT2020_NCL(@backingInt(self));
    }

    /// Whether the range is anything but full, as SDL reads it: an unknown
    /// range counts as limited.
    pub fn isLimitedRange(self: Colorspace) bool {
        return c.pixels.SDL_ISCOLORSPACE_LIMITED_RANGE(@backingInt(self));
    }

    /// Whether the range is full.
    pub fn isFullRange(self: Colorspace) bool {
        return c.pixels.SDL_ISCOLORSPACE_FULL_RANGE(@backingInt(self));
    }
};

/// A colorspace's color type, as `SDL_ColorType`.
pub const ColorType = enum(c.pixels.SDL_ColorType) {
    unknown = c.pixels.SDL_COLOR_TYPE_UNKNOWN,
    rgb = c.pixels.SDL_COLOR_TYPE_RGB,
    ycbcr = c.pixels.SDL_COLOR_TYPE_YCBCR,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_ColorType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_COLOR_TYPE_";
};

/// A colorspace's range, as `SDL_ColorRange`.
pub const ColorRange = enum(c.pixels.SDL_ColorRange) {
    unknown = c.pixels.SDL_COLOR_RANGE_UNKNOWN,
    /// Narrow range: Y in 16 to 235, Cb and Cr in 16 to 240, for 8 bits.
    limited = c.pixels.SDL_COLOR_RANGE_LIMITED,
    /// Full range: 0 to 255 for 8 bits.
    full = c.pixels.SDL_COLOR_RANGE_FULL,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_ColorRange;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_COLOR_RANGE_";
};

/// A colorspace's primaries, as `SDL_ColorPrimaries` (ITU-T H.273).
pub const ColorPrimaries = enum(c.pixels.SDL_ColorPrimaries) {
    unknown = c.pixels.SDL_COLOR_PRIMARIES_UNKNOWN,
    bt709 = c.pixels.SDL_COLOR_PRIMARIES_BT709,
    unspecified = c.pixels.SDL_COLOR_PRIMARIES_UNSPECIFIED,
    bt470m = c.pixels.SDL_COLOR_PRIMARIES_BT470M,
    bt470bg = c.pixels.SDL_COLOR_PRIMARIES_BT470BG,
    bt601 = c.pixels.SDL_COLOR_PRIMARIES_BT601,
    smpte240 = c.pixels.SDL_COLOR_PRIMARIES_SMPTE240,
    generic_film = c.pixels.SDL_COLOR_PRIMARIES_GENERIC_FILM,
    bt2020 = c.pixels.SDL_COLOR_PRIMARIES_BT2020,
    xyz = c.pixels.SDL_COLOR_PRIMARIES_XYZ,
    smpte431 = c.pixels.SDL_COLOR_PRIMARIES_SMPTE431,
    smpte432 = c.pixels.SDL_COLOR_PRIMARIES_SMPTE432,
    ebu3213 = c.pixels.SDL_COLOR_PRIMARIES_EBU3213,
    custom = c.pixels.SDL_COLOR_PRIMARIES_CUSTOM,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_ColorPrimaries;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_COLOR_PRIMARIES_";
};

/// A colorspace's transfer characteristics, as
/// `SDL_TransferCharacteristics` (ITU-T H.273).
pub const TransferCharacteristics = enum(c.pixels.SDL_TransferCharacteristics) {
    unknown = c.pixels.SDL_TRANSFER_CHARACTERISTICS_UNKNOWN,
    bt709 = c.pixels.SDL_TRANSFER_CHARACTERISTICS_BT709,
    unspecified = c.pixels.SDL_TRANSFER_CHARACTERISTICS_UNSPECIFIED,
    gamma22 = c.pixels.SDL_TRANSFER_CHARACTERISTICS_GAMMA22,
    gamma28 = c.pixels.SDL_TRANSFER_CHARACTERISTICS_GAMMA28,
    bt601 = c.pixels.SDL_TRANSFER_CHARACTERISTICS_BT601,
    smpte240 = c.pixels.SDL_TRANSFER_CHARACTERISTICS_SMPTE240,
    linear = c.pixels.SDL_TRANSFER_CHARACTERISTICS_LINEAR,
    log100 = c.pixels.SDL_TRANSFER_CHARACTERISTICS_LOG100,
    log100_sqrt10 = c.pixels.SDL_TRANSFER_CHARACTERISTICS_LOG100_SQRT10,
    iec61966 = c.pixels.SDL_TRANSFER_CHARACTERISTICS_IEC61966,
    bt1361 = c.pixels.SDL_TRANSFER_CHARACTERISTICS_BT1361,
    srgb = c.pixels.SDL_TRANSFER_CHARACTERISTICS_SRGB,
    bt2020_10bit = c.pixels.SDL_TRANSFER_CHARACTERISTICS_BT2020_10BIT,
    bt2020_12bit = c.pixels.SDL_TRANSFER_CHARACTERISTICS_BT2020_12BIT,
    /// High dynamic range, perceptual quantization (HDR10).
    pq = c.pixels.SDL_TRANSFER_CHARACTERISTICS_PQ,
    smpte428 = c.pixels.SDL_TRANSFER_CHARACTERISTICS_SMPTE428,
    /// High dynamic range, hybrid log-gamma.
    hlg = c.pixels.SDL_TRANSFER_CHARACTERISTICS_HLG,
    custom = c.pixels.SDL_TRANSFER_CHARACTERISTICS_CUSTOM,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_TransferCharacteristics;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_TRANSFER_CHARACTERISTICS_";
};

/// A colorspace's matrix coefficients, as `SDL_MatrixCoefficients`
/// (ITU-T H.273).
pub const MatrixCoefficients = enum(c.pixels.SDL_MatrixCoefficients) {
    identity = c.pixels.SDL_MATRIX_COEFFICIENTS_IDENTITY,
    bt709 = c.pixels.SDL_MATRIX_COEFFICIENTS_BT709,
    unspecified = c.pixels.SDL_MATRIX_COEFFICIENTS_UNSPECIFIED,
    fcc = c.pixels.SDL_MATRIX_COEFFICIENTS_FCC,
    bt470bg = c.pixels.SDL_MATRIX_COEFFICIENTS_BT470BG,
    bt601 = c.pixels.SDL_MATRIX_COEFFICIENTS_BT601,
    smpte240 = c.pixels.SDL_MATRIX_COEFFICIENTS_SMPTE240,
    ycgco = c.pixels.SDL_MATRIX_COEFFICIENTS_YCGCO,
    bt2020_ncl = c.pixels.SDL_MATRIX_COEFFICIENTS_BT2020_NCL,
    bt2020_cl = c.pixels.SDL_MATRIX_COEFFICIENTS_BT2020_CL,
    smpte2085 = c.pixels.SDL_MATRIX_COEFFICIENTS_SMPTE2085,
    chroma_derived_ncl = c.pixels.SDL_MATRIX_COEFFICIENTS_CHROMA_DERIVED_NCL,
    chroma_derived_cl = c.pixels.SDL_MATRIX_COEFFICIENTS_CHROMA_DERIVED_CL,
    ictcp = c.pixels.SDL_MATRIX_COEFFICIENTS_ICTCP,
    custom = c.pixels.SDL_MATRIX_COEFFICIENTS_CUSTOM,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_MatrixCoefficients;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_MATRIX_COEFFICIENTS_";
};

/// Where chroma samples sit for 4:2:0 YUV, as `SDL_ChromaLocation`.
pub const ChromaLocation = enum(c.pixels.SDL_ChromaLocation) {
    /// RGB, which has no chroma samples.
    none = c.pixels.SDL_CHROMA_LOCATION_NONE,
    /// Between the two left luma samples (MPEG-2, MPEG-4, AVC).
    left = c.pixels.SDL_CHROMA_LOCATION_LEFT,
    /// At the center of four luma samples (JPEG, MPEG-1).
    center = c.pixels.SDL_CHROMA_LOCATION_CENTER,
    /// On the top-left luma sample (BT.2020).
    topleft = c.pixels.SDL_CHROMA_LOCATION_TOPLEFT,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pixels.SDL_ChromaLocation;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_CHROMA_LOCATION_";
};

/// A color, 8 bits per channel: SDL's `SDL_Color`.
pub const Color = c.pixels.SDL_Color;

/// A color, a float per channel, nominally 0 to 1: SDL's `SDL_FColor`.
pub const FColor = c.pixels.SDL_FColor;

/// A color with no alpha, 8 bits per channel, as `getRgb` reads one.
pub const Rgb = struct {
    /// Red.
    r: u8,
    /// Green.
    g: u8,
    /// Blue.
    b: u8,
};

/// SDL's table for one pixel format: SDL's `SDL_PixelFormatDetails`, from
/// `PixelFormat.getDetails`, which SDL owns.
pub const Details = c.pixels.SDL_PixelFormatDetails;

/// A palette: SDL's `SDL_Palette`, reference-counted. Destroy one you
/// create; a surface that uses it holds its own reference, so the palette
/// lives until both have let go.
///
/// It is the pointer SDL hands out, so it costs nothing to pass either way
/// (`toRaw`, `fromRaw`).
pub const Palette = opaque {
    /// A palette of `color_count` colors, each white and opaque. Destroy it
    /// with `destroy`. Fails for no colors, and with `error.TooLong` for
    /// more than an `int` holds.
    pub fn create(color_count: usize) Error!*Palette {
        const count = aegis.int.cast(c_int, color_count) catch return error.TooLong;
        return .fromRaw(try err.nonNull(c.pixels.SDL_CreatePalette(count)));
    }

    /// Lets go of this reference: SDL frees the palette when no surface
    /// holds one either. No other thread may use it meanwhile.
    pub fn destroy(self: *Palette) void {
        c.pixels.SDL_DestroyPalette(self.toRaw());
    }

    /// Copies `new` into the palette, from color `first` on. The colors
    /// must fit: `first + new.len` is at most `colors().len`, or the program
    /// stops, in every build (SDL would write past the palette). No other
    /// thread may use the palette meanwhile.
    pub fn setColors(self: *Palette, new: []const Color, first: usize) void {
        const count = self.colors().len;
        aegis.assert.invariant(first <= count and new.len <= count - first, "zplatform.pixels: Palette.setColors was given colors past the palette's end");
        const at = aegis.int.cast(c_int, first) catch aegis.assert.never("first is within the palette's int count");
        const len = aegis.int.cast(c_int, new.len) catch aegis.assert.never("new fits the palette's int count");
        const ok = c.pixels.SDL_SetPaletteColors(self.toRaw(), new.ptr, at, len);
        aegis.assert.invariant(ok, "SDL_SetPaletteColors fails only for a NULL palette or colors past its end");
    }

    /// The palette's colors, SDL's own array, read-only: change them with
    /// `setColors`, which tells SDL they changed. Valid until the palette
    /// is freed.
    pub fn colors(self: *const Palette) []const Color {
        const palette = self.toRawConst();
        const count = aegis.int.cast(usize, palette.ncolors) catch
            aegis.assert.never("SDL keeps a palette's color count positive");
        const array = palette.colors orelse aegis.assert.never("SDL allocates a palette's colors with it");
        return ownership.counted(Color, array, count);
    }

    /// SDL's type, which a `*Palette` is a pointer to.
    pub const Raw = c.pixels.SDL_Palette;

    /// The palette SDL's pointer stands for.
    pub fn fromRaw(raw: *c.pixels.SDL_Palette) *Palette {
        return mirror.cast(*Palette, raw);
    }

    /// The palette SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.pixels.SDL_Palette) ?*Palette {
        return if (raw) |palette| fromRaw(palette) else null;
    }

    /// SDL's pointer for the palette.
    pub fn toRaw(self: *Palette) *c.pixels.SDL_Palette {
        return mirror.cast(*c.pixels.SDL_Palette, self);
    }

    /// SDL's pointer for the palette, read-only.
    pub fn toRawConst(self: *const Palette) *const c.pixels.SDL_Palette {
        return mirror.cast(*const c.pixels.SDL_Palette, self);
    }
};

/// The palette as SDL takes it: SDL's pointer or NULL.
fn rawPalette(palette: ?*const Palette) ?*const c.pixels.SDL_Palette {
    return if (palette) |p| p.toRawConst() else null;
}

/// The pixel value of an opaque color in the format `details` describes.
/// An indexed format takes the palette, and gives the index of its closest
/// color; without one it gives 0. Other formats ignore `palette`; one with
/// an alpha channel gets full alpha.
pub fn mapRgb(details: *const Details, palette: ?*const Palette, r: u8, g: u8, b: u8) u32 {
    return c.pixels.SDL_MapRGB(details, rawPalette(palette), r, g, b);
}

/// The pixel value of a color in the format `details` describes, as
/// `mapRgb` finds it. A format with no alpha channel drops `a`.
pub fn mapRgba(details: *const Details, palette: ?*const Palette, r: u8, g: u8, b: u8, a: u8) u32 {
    return c.pixels.SDL_MapRGBA(details, rawPalette(palette), r, g, b, a);
}

/// The color of `pixel` in the format `details` describes, each channel
/// widened to 8 bits. An indexed format reads the palette's color at that
/// index, and gives black past its end or without one.
pub fn getRgb(pixel: u32, details: *const Details, palette: ?*const Palette) Rgb {
    var rgb: Rgb = .{ .r = 0, .g = 0, .b = 0 };
    c.pixels.SDL_GetRGB(pixel, details, rawPalette(palette), &rgb.r, &rgb.g, &rgb.b);
    return rgb;
}

/// The color of `pixel` in the format `details` describes, as `getRgb`
/// reads it. A format with no alpha channel gives full alpha.
pub fn getRgba(pixel: u32, details: *const Details, palette: ?*const Palette) Color {
    var color: Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
    c.pixels.SDL_GetRGBA(pixel, details, rawPalette(palette), &color.r, &color.g, &color.b, &color.a);
    return color;
}
