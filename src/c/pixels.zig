//! SDL_pixels.h, SDL 3.4.22.
const builtin = @import("builtin");
const stdinc = @import("stdinc.zig");
const CEnum = @import("enum.zig").CEnum;
const unsigned = @import("enum.zig").unsigned;
const fromUnsigned = @import("enum.zig").fromUnsigned;

/// SDL_endian.h's SDL_BYTEORDER, which picks the `*32` aliases of SDL_PixelFormat.
const big_endian = builtin.target.cpu.arch.endian() == .big;

pub const SDL_ALPHA_OPAQUE: u8 = 255;
pub const SDL_ALPHA_OPAQUE_FLOAT: f32 = 1.0;
pub const SDL_ALPHA_TRANSPARENT: u8 = 0;
pub const SDL_ALPHA_TRANSPARENT_FLOAT: f32 = 0.0;

pub const SDL_PixelType = CEnum;
pub const SDL_PIXELTYPE_UNKNOWN: SDL_PixelType = 0;
pub const SDL_PIXELTYPE_INDEX1: SDL_PixelType = 1;
pub const SDL_PIXELTYPE_INDEX4: SDL_PixelType = 2;
pub const SDL_PIXELTYPE_INDEX8: SDL_PixelType = 3;
pub const SDL_PIXELTYPE_PACKED8: SDL_PixelType = 4;
pub const SDL_PIXELTYPE_PACKED16: SDL_PixelType = 5;
pub const SDL_PIXELTYPE_PACKED32: SDL_PixelType = 6;
pub const SDL_PIXELTYPE_ARRAYU8: SDL_PixelType = 7;
pub const SDL_PIXELTYPE_ARRAYU16: SDL_PixelType = 8;
pub const SDL_PIXELTYPE_ARRAYU32: SDL_PixelType = 9;
pub const SDL_PIXELTYPE_ARRAYF16: SDL_PixelType = 10;
pub const SDL_PIXELTYPE_ARRAYF32: SDL_PixelType = 11;
pub const SDL_PIXELTYPE_INDEX2: SDL_PixelType = 12;

pub const SDL_BitmapOrder = CEnum;
pub const SDL_BITMAPORDER_NONE: SDL_BitmapOrder = 0;
pub const SDL_BITMAPORDER_4321: SDL_BitmapOrder = 1;
pub const SDL_BITMAPORDER_1234: SDL_BitmapOrder = 2;

pub const SDL_PackedOrder = CEnum;
pub const SDL_PACKEDORDER_NONE: SDL_PackedOrder = 0;
pub const SDL_PACKEDORDER_XRGB: SDL_PackedOrder = 1;
pub const SDL_PACKEDORDER_RGBX: SDL_PackedOrder = 2;
pub const SDL_PACKEDORDER_ARGB: SDL_PackedOrder = 3;
pub const SDL_PACKEDORDER_RGBA: SDL_PackedOrder = 4;
pub const SDL_PACKEDORDER_XBGR: SDL_PackedOrder = 5;
pub const SDL_PACKEDORDER_BGRX: SDL_PackedOrder = 6;
pub const SDL_PACKEDORDER_ABGR: SDL_PackedOrder = 7;
pub const SDL_PACKEDORDER_BGRA: SDL_PackedOrder = 8;

pub const SDL_ArrayOrder = CEnum;
pub const SDL_ARRAYORDER_NONE: SDL_ArrayOrder = 0;
pub const SDL_ARRAYORDER_RGB: SDL_ArrayOrder = 1;
pub const SDL_ARRAYORDER_RGBA: SDL_ArrayOrder = 2;
pub const SDL_ARRAYORDER_ARGB: SDL_ArrayOrder = 3;
pub const SDL_ARRAYORDER_BGR: SDL_ArrayOrder = 4;
pub const SDL_ARRAYORDER_BGRA: SDL_ArrayOrder = 5;
pub const SDL_ARRAYORDER_ABGR: SDL_ArrayOrder = 6;

pub const SDL_PackedLayout = CEnum;
pub const SDL_PACKEDLAYOUT_NONE: SDL_PackedLayout = 0;
pub const SDL_PACKEDLAYOUT_332: SDL_PackedLayout = 1;
pub const SDL_PACKEDLAYOUT_4444: SDL_PackedLayout = 2;
pub const SDL_PACKEDLAYOUT_1555: SDL_PackedLayout = 3;
pub const SDL_PACKEDLAYOUT_5551: SDL_PackedLayout = 4;
pub const SDL_PACKEDLAYOUT_565: SDL_PackedLayout = 5;
pub const SDL_PACKEDLAYOUT_8888: SDL_PackedLayout = 6;
pub const SDL_PACKEDLAYOUT_2101010: SDL_PackedLayout = 7;
pub const SDL_PACKEDLAYOUT_1010102: SDL_PackedLayout = 8;

pub inline fn SDL_DEFINE_PIXELFOURCC(A: u8, B: u8, C: u8, D: u8) u32 {
    return stdinc.SDL_FOURCC(A, B, C, D);
}

pub inline fn SDL_DEFINE_PIXELFORMAT(@"type": c_int, order: c_int, layout: c_int, bits: c_int, bytes: c_int) c_int {
    return (1 << 28) | (@"type" << 24) | (order << 20) | (layout << 16) | (bits << 8) | (bytes << 0);
}

pub inline fn SDL_PIXELFLAG(format: SDL_PixelFormat) c_uint {
    return (unsigned(format) >> 28) & 0x0F;
}

pub inline fn SDL_PIXELTYPE(format: SDL_PixelFormat) c_uint {
    return (unsigned(format) >> 24) & 0x0F;
}

pub inline fn SDL_PIXELORDER(format: SDL_PixelFormat) c_uint {
    return (unsigned(format) >> 20) & 0x0F;
}

pub inline fn SDL_PIXELLAYOUT(format: SDL_PixelFormat) c_uint {
    return (unsigned(format) >> 16) & 0x0F;
}

pub inline fn SDL_BITSPERPIXEL(format: SDL_PixelFormat) c_uint {
    return if (SDL_ISPIXELFORMAT_FOURCC(format)) 0 else (unsigned(format) >> 8) & 0xFF;
}

pub inline fn SDL_BYTESPERPIXEL(format: SDL_PixelFormat) c_uint {
    if (SDL_ISPIXELFORMAT_FOURCC(format)) {
        return if (format == SDL_PIXELFORMAT_YUY2 or
            format == SDL_PIXELFORMAT_UYVY or
            format == SDL_PIXELFORMAT_YVYU or
            format == SDL_PIXELFORMAT_P010) 2 else 1;
    }
    return (unsigned(format) >> 0) & 0xFF;
}

pub inline fn SDL_ISPIXELFORMAT_INDEXED(format: SDL_PixelFormat) bool {
    return !SDL_ISPIXELFORMAT_FOURCC(format) and
        (SDL_PIXELTYPE(format) == SDL_PIXELTYPE_INDEX1 or
            SDL_PIXELTYPE(format) == SDL_PIXELTYPE_INDEX2 or
            SDL_PIXELTYPE(format) == SDL_PIXELTYPE_INDEX4 or
            SDL_PIXELTYPE(format) == SDL_PIXELTYPE_INDEX8);
}

pub inline fn SDL_ISPIXELFORMAT_PACKED(format: SDL_PixelFormat) bool {
    return !SDL_ISPIXELFORMAT_FOURCC(format) and
        (SDL_PIXELTYPE(format) == SDL_PIXELTYPE_PACKED8 or
            SDL_PIXELTYPE(format) == SDL_PIXELTYPE_PACKED16 or
            SDL_PIXELTYPE(format) == SDL_PIXELTYPE_PACKED32);
}

pub inline fn SDL_ISPIXELFORMAT_ARRAY(format: SDL_PixelFormat) bool {
    return !SDL_ISPIXELFORMAT_FOURCC(format) and
        (SDL_PIXELTYPE(format) == SDL_PIXELTYPE_ARRAYU8 or
            SDL_PIXELTYPE(format) == SDL_PIXELTYPE_ARRAYU16 or
            SDL_PIXELTYPE(format) == SDL_PIXELTYPE_ARRAYU32 or
            SDL_PIXELTYPE(format) == SDL_PIXELTYPE_ARRAYF16 or
            SDL_PIXELTYPE(format) == SDL_PIXELTYPE_ARRAYF32);
}

pub inline fn SDL_ISPIXELFORMAT_10BIT(format: SDL_PixelFormat) bool {
    return !SDL_ISPIXELFORMAT_FOURCC(format) and
        (SDL_PIXELTYPE(format) == SDL_PIXELTYPE_PACKED32 and
            SDL_PIXELLAYOUT(format) == SDL_PACKEDLAYOUT_2101010);
}

pub inline fn SDL_ISPIXELFORMAT_FLOAT(format: SDL_PixelFormat) bool {
    return !SDL_ISPIXELFORMAT_FOURCC(format) and
        (SDL_PIXELTYPE(format) == SDL_PIXELTYPE_ARRAYF16 or
            SDL_PIXELTYPE(format) == SDL_PIXELTYPE_ARRAYF32);
}

pub inline fn SDL_ISPIXELFORMAT_ALPHA(format: SDL_PixelFormat) bool {
    return (SDL_ISPIXELFORMAT_PACKED(format) and
        (SDL_PIXELORDER(format) == SDL_PACKEDORDER_ARGB or
            SDL_PIXELORDER(format) == SDL_PACKEDORDER_RGBA or
            SDL_PIXELORDER(format) == SDL_PACKEDORDER_ABGR or
            SDL_PIXELORDER(format) == SDL_PACKEDORDER_BGRA)) or
        (SDL_ISPIXELFORMAT_ARRAY(format) and
            (SDL_PIXELORDER(format) == SDL_ARRAYORDER_ARGB or
                SDL_PIXELORDER(format) == SDL_ARRAYORDER_RGBA or
                SDL_PIXELORDER(format) == SDL_ARRAYORDER_ABGR or
                SDL_PIXELORDER(format) == SDL_ARRAYORDER_BGRA));
}

pub inline fn SDL_ISPIXELFORMAT_FOURCC(format: SDL_PixelFormat) bool {
    return format != 0 and SDL_PIXELFLAG(format) != 1;
}

pub const SDL_PixelFormat = CEnum;
pub const SDL_PIXELFORMAT_UNKNOWN: SDL_PixelFormat = 0;
pub const SDL_PIXELFORMAT_INDEX1LSB: SDL_PixelFormat = 0x11100100;
pub const SDL_PIXELFORMAT_INDEX1MSB: SDL_PixelFormat = 0x11200100;
pub const SDL_PIXELFORMAT_INDEX2LSB: SDL_PixelFormat = 0x1C100200;
pub const SDL_PIXELFORMAT_INDEX2MSB: SDL_PixelFormat = 0x1C200200;
pub const SDL_PIXELFORMAT_INDEX4LSB: SDL_PixelFormat = 0x12100400;
pub const SDL_PIXELFORMAT_INDEX4MSB: SDL_PixelFormat = 0x12200400;
pub const SDL_PIXELFORMAT_INDEX8: SDL_PixelFormat = 0x13000801;
pub const SDL_PIXELFORMAT_RGB332: SDL_PixelFormat = 0x14110801;
pub const SDL_PIXELFORMAT_XRGB4444: SDL_PixelFormat = 0x15120C02;
pub const SDL_PIXELFORMAT_XBGR4444: SDL_PixelFormat = 0x15520C02;
pub const SDL_PIXELFORMAT_XRGB1555: SDL_PixelFormat = 0x15130F02;
pub const SDL_PIXELFORMAT_XBGR1555: SDL_PixelFormat = 0x15530F02;
pub const SDL_PIXELFORMAT_ARGB4444: SDL_PixelFormat = 0x15321002;
pub const SDL_PIXELFORMAT_RGBA4444: SDL_PixelFormat = 0x15421002;
pub const SDL_PIXELFORMAT_ABGR4444: SDL_PixelFormat = 0x15721002;
pub const SDL_PIXELFORMAT_BGRA4444: SDL_PixelFormat = 0x15821002;
pub const SDL_PIXELFORMAT_ARGB1555: SDL_PixelFormat = 0x15331002;
pub const SDL_PIXELFORMAT_RGBA5551: SDL_PixelFormat = 0x15441002;
pub const SDL_PIXELFORMAT_ABGR1555: SDL_PixelFormat = 0x15731002;
pub const SDL_PIXELFORMAT_BGRA5551: SDL_PixelFormat = 0x15841002;
pub const SDL_PIXELFORMAT_RGB565: SDL_PixelFormat = 0x15151002;
pub const SDL_PIXELFORMAT_BGR565: SDL_PixelFormat = 0x15551002;
pub const SDL_PIXELFORMAT_RGB24: SDL_PixelFormat = 0x17101803;
pub const SDL_PIXELFORMAT_BGR24: SDL_PixelFormat = 0x17401803;
pub const SDL_PIXELFORMAT_XRGB8888: SDL_PixelFormat = 0x16161804;
pub const SDL_PIXELFORMAT_RGBX8888: SDL_PixelFormat = 0x16261804;
pub const SDL_PIXELFORMAT_XBGR8888: SDL_PixelFormat = 0x16561804;
pub const SDL_PIXELFORMAT_BGRX8888: SDL_PixelFormat = 0x16661804;
pub const SDL_PIXELFORMAT_ARGB8888: SDL_PixelFormat = 0x16362004;
pub const SDL_PIXELFORMAT_RGBA8888: SDL_PixelFormat = 0x16462004;
pub const SDL_PIXELFORMAT_ABGR8888: SDL_PixelFormat = 0x16762004;
pub const SDL_PIXELFORMAT_BGRA8888: SDL_PixelFormat = 0x16862004;
pub const SDL_PIXELFORMAT_XRGB2101010: SDL_PixelFormat = 0x16172004;
pub const SDL_PIXELFORMAT_XBGR2101010: SDL_PixelFormat = 0x16572004;
pub const SDL_PIXELFORMAT_ARGB2101010: SDL_PixelFormat = 0x16372004;
pub const SDL_PIXELFORMAT_ABGR2101010: SDL_PixelFormat = 0x16772004;
pub const SDL_PIXELFORMAT_RGB48: SDL_PixelFormat = 0x18103006;
pub const SDL_PIXELFORMAT_BGR48: SDL_PixelFormat = 0x18403006;
pub const SDL_PIXELFORMAT_RGBA64: SDL_PixelFormat = 0x18204008;
pub const SDL_PIXELFORMAT_ARGB64: SDL_PixelFormat = 0x18304008;
pub const SDL_PIXELFORMAT_BGRA64: SDL_PixelFormat = 0x18504008;
pub const SDL_PIXELFORMAT_ABGR64: SDL_PixelFormat = 0x18604008;
pub const SDL_PIXELFORMAT_RGB48_FLOAT: SDL_PixelFormat = 0x1A103006;
pub const SDL_PIXELFORMAT_BGR48_FLOAT: SDL_PixelFormat = 0x1A403006;
pub const SDL_PIXELFORMAT_RGBA64_FLOAT: SDL_PixelFormat = 0x1A204008;
pub const SDL_PIXELFORMAT_ARGB64_FLOAT: SDL_PixelFormat = 0x1A304008;
pub const SDL_PIXELFORMAT_BGRA64_FLOAT: SDL_PixelFormat = 0x1A504008;
pub const SDL_PIXELFORMAT_ABGR64_FLOAT: SDL_PixelFormat = 0x1A604008;
pub const SDL_PIXELFORMAT_RGB96_FLOAT: SDL_PixelFormat = 0x1B10600C;
pub const SDL_PIXELFORMAT_BGR96_FLOAT: SDL_PixelFormat = 0x1B40600C;
pub const SDL_PIXELFORMAT_RGBA128_FLOAT: SDL_PixelFormat = 0x1B208010;
pub const SDL_PIXELFORMAT_ARGB128_FLOAT: SDL_PixelFormat = 0x1B308010;
pub const SDL_PIXELFORMAT_BGRA128_FLOAT: SDL_PixelFormat = 0x1B508010;
pub const SDL_PIXELFORMAT_ABGR128_FLOAT: SDL_PixelFormat = 0x1B608010;
pub const SDL_PIXELFORMAT_YV12: SDL_PixelFormat = 0x32315659;
pub const SDL_PIXELFORMAT_IYUV: SDL_PixelFormat = 0x56555949;
pub const SDL_PIXELFORMAT_YUY2: SDL_PixelFormat = 0x32595559;
pub const SDL_PIXELFORMAT_UYVY: SDL_PixelFormat = 0x59565955;
pub const SDL_PIXELFORMAT_YVYU: SDL_PixelFormat = 0x55595659;
pub const SDL_PIXELFORMAT_NV12: SDL_PixelFormat = 0x3231564E;
pub const SDL_PIXELFORMAT_NV21: SDL_PixelFormat = 0x3132564E;
pub const SDL_PIXELFORMAT_P010: SDL_PixelFormat = 0x30313050;
pub const SDL_PIXELFORMAT_EXTERNAL_OES: SDL_PixelFormat = 0x2053454F;
pub const SDL_PIXELFORMAT_MJPG: SDL_PixelFormat = 0x47504A4D;
pub const SDL_PIXELFORMAT_RGBA32: SDL_PixelFormat = if (big_endian) 0x16462004 else 0x16762004;
pub const SDL_PIXELFORMAT_ARGB32: SDL_PixelFormat = if (big_endian) 0x16362004 else 0x16862004;
pub const SDL_PIXELFORMAT_BGRA32: SDL_PixelFormat = if (big_endian) 0x16862004 else 0x16362004;
pub const SDL_PIXELFORMAT_ABGR32: SDL_PixelFormat = if (big_endian) 0x16762004 else 0x16462004;
pub const SDL_PIXELFORMAT_RGBX32: SDL_PixelFormat = if (big_endian) 0x16261804 else 0x16561804;
pub const SDL_PIXELFORMAT_XRGB32: SDL_PixelFormat = if (big_endian) 0x16161804 else 0x16661804;
pub const SDL_PIXELFORMAT_BGRX32: SDL_PixelFormat = if (big_endian) 0x16661804 else 0x16161804;
pub const SDL_PIXELFORMAT_XBGR32: SDL_PixelFormat = if (big_endian) 0x16561804 else 0x16261804;

pub const SDL_ColorType = CEnum;
pub const SDL_COLOR_TYPE_UNKNOWN: SDL_ColorType = 0;
pub const SDL_COLOR_TYPE_RGB: SDL_ColorType = 1;
pub const SDL_COLOR_TYPE_YCBCR: SDL_ColorType = 2;

pub const SDL_ColorRange = CEnum;
pub const SDL_COLOR_RANGE_UNKNOWN: SDL_ColorRange = 0;
pub const SDL_COLOR_RANGE_LIMITED: SDL_ColorRange = 1;
pub const SDL_COLOR_RANGE_FULL: SDL_ColorRange = 2;

pub const SDL_ColorPrimaries = CEnum;
pub const SDL_COLOR_PRIMARIES_UNKNOWN: SDL_ColorPrimaries = 0;
pub const SDL_COLOR_PRIMARIES_BT709: SDL_ColorPrimaries = 1;
pub const SDL_COLOR_PRIMARIES_UNSPECIFIED: SDL_ColorPrimaries = 2;
pub const SDL_COLOR_PRIMARIES_BT470M: SDL_ColorPrimaries = 4;
pub const SDL_COLOR_PRIMARIES_BT470BG: SDL_ColorPrimaries = 5;
pub const SDL_COLOR_PRIMARIES_BT601: SDL_ColorPrimaries = 6;
pub const SDL_COLOR_PRIMARIES_SMPTE240: SDL_ColorPrimaries = 7;
pub const SDL_COLOR_PRIMARIES_GENERIC_FILM: SDL_ColorPrimaries = 8;
pub const SDL_COLOR_PRIMARIES_BT2020: SDL_ColorPrimaries = 9;
pub const SDL_COLOR_PRIMARIES_XYZ: SDL_ColorPrimaries = 10;
pub const SDL_COLOR_PRIMARIES_SMPTE431: SDL_ColorPrimaries = 11;
pub const SDL_COLOR_PRIMARIES_SMPTE432: SDL_ColorPrimaries = 12;
pub const SDL_COLOR_PRIMARIES_EBU3213: SDL_ColorPrimaries = 22;
pub const SDL_COLOR_PRIMARIES_CUSTOM: SDL_ColorPrimaries = 31;

pub const SDL_TransferCharacteristics = CEnum;
pub const SDL_TRANSFER_CHARACTERISTICS_UNKNOWN: SDL_TransferCharacteristics = 0;
pub const SDL_TRANSFER_CHARACTERISTICS_BT709: SDL_TransferCharacteristics = 1;
pub const SDL_TRANSFER_CHARACTERISTICS_UNSPECIFIED: SDL_TransferCharacteristics = 2;
pub const SDL_TRANSFER_CHARACTERISTICS_GAMMA22: SDL_TransferCharacteristics = 4;
pub const SDL_TRANSFER_CHARACTERISTICS_GAMMA28: SDL_TransferCharacteristics = 5;
pub const SDL_TRANSFER_CHARACTERISTICS_BT601: SDL_TransferCharacteristics = 6;
pub const SDL_TRANSFER_CHARACTERISTICS_SMPTE240: SDL_TransferCharacteristics = 7;
pub const SDL_TRANSFER_CHARACTERISTICS_LINEAR: SDL_TransferCharacteristics = 8;
pub const SDL_TRANSFER_CHARACTERISTICS_LOG100: SDL_TransferCharacteristics = 9;
pub const SDL_TRANSFER_CHARACTERISTICS_LOG100_SQRT10: SDL_TransferCharacteristics = 10;
pub const SDL_TRANSFER_CHARACTERISTICS_IEC61966: SDL_TransferCharacteristics = 11;
pub const SDL_TRANSFER_CHARACTERISTICS_BT1361: SDL_TransferCharacteristics = 12;
pub const SDL_TRANSFER_CHARACTERISTICS_SRGB: SDL_TransferCharacteristics = 13;
pub const SDL_TRANSFER_CHARACTERISTICS_BT2020_10BIT: SDL_TransferCharacteristics = 14;
pub const SDL_TRANSFER_CHARACTERISTICS_BT2020_12BIT: SDL_TransferCharacteristics = 15;
pub const SDL_TRANSFER_CHARACTERISTICS_PQ: SDL_TransferCharacteristics = 16;
pub const SDL_TRANSFER_CHARACTERISTICS_SMPTE428: SDL_TransferCharacteristics = 17;
pub const SDL_TRANSFER_CHARACTERISTICS_HLG: SDL_TransferCharacteristics = 18;
pub const SDL_TRANSFER_CHARACTERISTICS_CUSTOM: SDL_TransferCharacteristics = 31;

pub const SDL_MatrixCoefficients = CEnum;
pub const SDL_MATRIX_COEFFICIENTS_IDENTITY: SDL_MatrixCoefficients = 0;
pub const SDL_MATRIX_COEFFICIENTS_BT709: SDL_MatrixCoefficients = 1;
pub const SDL_MATRIX_COEFFICIENTS_UNSPECIFIED: SDL_MatrixCoefficients = 2;
pub const SDL_MATRIX_COEFFICIENTS_FCC: SDL_MatrixCoefficients = 4;
pub const SDL_MATRIX_COEFFICIENTS_BT470BG: SDL_MatrixCoefficients = 5;
pub const SDL_MATRIX_COEFFICIENTS_BT601: SDL_MatrixCoefficients = 6;
pub const SDL_MATRIX_COEFFICIENTS_SMPTE240: SDL_MatrixCoefficients = 7;
pub const SDL_MATRIX_COEFFICIENTS_YCGCO: SDL_MatrixCoefficients = 8;
pub const SDL_MATRIX_COEFFICIENTS_BT2020_NCL: SDL_MatrixCoefficients = 9;
pub const SDL_MATRIX_COEFFICIENTS_BT2020_CL: SDL_MatrixCoefficients = 10;
pub const SDL_MATRIX_COEFFICIENTS_SMPTE2085: SDL_MatrixCoefficients = 11;
pub const SDL_MATRIX_COEFFICIENTS_CHROMA_DERIVED_NCL: SDL_MatrixCoefficients = 12;
pub const SDL_MATRIX_COEFFICIENTS_CHROMA_DERIVED_CL: SDL_MatrixCoefficients = 13;
pub const SDL_MATRIX_COEFFICIENTS_ICTCP: SDL_MatrixCoefficients = 14;
pub const SDL_MATRIX_COEFFICIENTS_CUSTOM: SDL_MatrixCoefficients = 31;

pub const SDL_ChromaLocation = CEnum;
pub const SDL_CHROMA_LOCATION_NONE: SDL_ChromaLocation = 0;
pub const SDL_CHROMA_LOCATION_LEFT: SDL_ChromaLocation = 1;
pub const SDL_CHROMA_LOCATION_CENTER: SDL_ChromaLocation = 2;
pub const SDL_CHROMA_LOCATION_TOPLEFT: SDL_ChromaLocation = 3;

pub inline fn SDL_DEFINE_COLORSPACE(@"type": SDL_ColorType, range: SDL_ColorRange, primaries: SDL_ColorPrimaries, transfer: SDL_TransferCharacteristics, matrix: SDL_MatrixCoefficients, chroma: SDL_ChromaLocation) u32 {
    return (@as(u32, unsigned(@"type")) << 28) | (@as(u32, unsigned(range)) << 24) | (@as(u32, unsigned(chroma)) << 20) |
        (@as(u32, unsigned(primaries)) << 10) | (@as(u32, unsigned(transfer)) << 5) | (@as(u32, unsigned(matrix)) << 0);
}

pub inline fn SDL_COLORSPACETYPE(cspace: SDL_Colorspace) SDL_ColorType {
    return fromUnsigned((unsigned(cspace) >> 28) & 0x0F);
}

pub inline fn SDL_COLORSPACERANGE(cspace: SDL_Colorspace) SDL_ColorRange {
    return fromUnsigned((unsigned(cspace) >> 24) & 0x0F);
}

pub inline fn SDL_COLORSPACECHROMA(cspace: SDL_Colorspace) SDL_ChromaLocation {
    return fromUnsigned((unsigned(cspace) >> 20) & 0x0F);
}

pub inline fn SDL_COLORSPACEPRIMARIES(cspace: SDL_Colorspace) SDL_ColorPrimaries {
    return fromUnsigned((unsigned(cspace) >> 10) & 0x1F);
}

pub inline fn SDL_COLORSPACETRANSFER(cspace: SDL_Colorspace) SDL_TransferCharacteristics {
    return fromUnsigned((unsigned(cspace) >> 5) & 0x1F);
}

pub inline fn SDL_COLORSPACEMATRIX(cspace: SDL_Colorspace) SDL_MatrixCoefficients {
    return fromUnsigned(unsigned(cspace) & 0x1F);
}

pub inline fn SDL_ISCOLORSPACE_MATRIX_BT601(cspace: SDL_Colorspace) bool {
    return SDL_COLORSPACEMATRIX(cspace) == SDL_MATRIX_COEFFICIENTS_BT601 or SDL_COLORSPACEMATRIX(cspace) == SDL_MATRIX_COEFFICIENTS_BT470BG;
}

pub inline fn SDL_ISCOLORSPACE_MATRIX_BT709(cspace: SDL_Colorspace) bool {
    return SDL_COLORSPACEMATRIX(cspace) == SDL_MATRIX_COEFFICIENTS_BT709;
}

pub inline fn SDL_ISCOLORSPACE_MATRIX_BT2020_NCL(cspace: SDL_Colorspace) bool {
    return SDL_COLORSPACEMATRIX(cspace) == SDL_MATRIX_COEFFICIENTS_BT2020_NCL;
}

pub inline fn SDL_ISCOLORSPACE_LIMITED_RANGE(cspace: SDL_Colorspace) bool {
    return SDL_COLORSPACERANGE(cspace) != SDL_COLOR_RANGE_FULL;
}

pub inline fn SDL_ISCOLORSPACE_FULL_RANGE(cspace: SDL_Colorspace) bool {
    return SDL_COLORSPACERANGE(cspace) == SDL_COLOR_RANGE_FULL;
}

pub const SDL_Colorspace = CEnum;
pub const SDL_COLORSPACE_UNKNOWN: SDL_Colorspace = 0;
pub const SDL_COLORSPACE_SRGB: SDL_Colorspace = 0x120005A0;
pub const SDL_COLORSPACE_SRGB_LINEAR: SDL_Colorspace = 0x12000500;
pub const SDL_COLORSPACE_HDR10: SDL_Colorspace = 0x12002600;
pub const SDL_COLORSPACE_JPEG: SDL_Colorspace = 0x220004C6;
pub const SDL_COLORSPACE_BT601_LIMITED: SDL_Colorspace = 0x211018C6;
pub const SDL_COLORSPACE_BT601_FULL: SDL_Colorspace = 0x221018C6;
pub const SDL_COLORSPACE_BT709_LIMITED: SDL_Colorspace = 0x21100421;
pub const SDL_COLORSPACE_BT709_FULL: SDL_Colorspace = 0x22100421;
pub const SDL_COLORSPACE_BT2020_LIMITED: SDL_Colorspace = 0x21102609;
pub const SDL_COLORSPACE_BT2020_FULL: SDL_Colorspace = 0x22102609;
pub const SDL_COLORSPACE_RGB_DEFAULT: SDL_Colorspace = 0x120005A0;
pub const SDL_COLORSPACE_YUV_DEFAULT: SDL_Colorspace = 0x211018C6;

pub const SDL_Color = extern struct {
    r: u8,
    g: u8,
    b: u8,
    a: u8,
};

pub const SDL_FColor = extern struct {
    r: f32,
    g: f32,
    b: f32,
    a: f32,
};

pub const SDL_Palette = extern struct {
    ncolors: c_int,
    colors: ?[*]SDL_Color,
    version: u32,
    refcount: c_int,
};

pub const SDL_PixelFormatDetails = extern struct {
    format: SDL_PixelFormat,
    bits_per_pixel: u8,
    bytes_per_pixel: u8,
    padding: [2]u8,
    Rmask: u32,
    Gmask: u32,
    Bmask: u32,
    Amask: u32,
    Rbits: u8,
    Gbits: u8,
    Bbits: u8,
    Abits: u8,
    Rshift: u8,
    Gshift: u8,
    Bshift: u8,
    Ashift: u8,
};

pub extern fn SDL_GetPixelFormatName(format: SDL_PixelFormat) ?[*:0]const u8;
pub extern fn SDL_GetMasksForPixelFormat(format: SDL_PixelFormat, bpp: ?*c_int, Rmask: ?*u32, Gmask: ?*u32, Bmask: ?*u32, Amask: ?*u32) bool;
pub extern fn SDL_GetPixelFormatForMasks(bpp: c_int, Rmask: u32, Gmask: u32, Bmask: u32, Amask: u32) SDL_PixelFormat;
pub extern fn SDL_GetPixelFormatDetails(format: SDL_PixelFormat) ?*const SDL_PixelFormatDetails;
pub extern fn SDL_CreatePalette(ncolors: c_int) ?*SDL_Palette;
pub extern fn SDL_SetPaletteColors(palette: ?*SDL_Palette, colors: ?[*]const SDL_Color, firstcolor: c_int, ncolors: c_int) bool;
pub extern fn SDL_DestroyPalette(palette: ?*SDL_Palette) void;
pub extern fn SDL_MapRGB(format: ?*const SDL_PixelFormatDetails, palette: ?*const SDL_Palette, r: u8, g: u8, b: u8) u32;
pub extern fn SDL_MapRGBA(format: ?*const SDL_PixelFormatDetails, palette: ?*const SDL_Palette, r: u8, g: u8, b: u8, a: u8) u32;
pub extern fn SDL_GetRGB(pixelvalue: u32, format: ?*const SDL_PixelFormatDetails, palette: ?*const SDL_Palette, r: ?*u8, g: ?*u8, b: ?*u8) void;
pub extern fn SDL_GetRGBA(pixelvalue: u32, format: ?*const SDL_PixelFormatDetails, palette: ?*const SDL_Palette, r: ?*u8, g: ?*u8, b: ?*u8, a: ?*u8) void;
