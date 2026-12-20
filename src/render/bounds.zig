//! The bytes SDL reads from a caller's buffer, or hands the caller to
//! write, for the renderer's calls that take or give a pointer without a
//! length (BINDING.md, "Caller buffers"). Each is worked out from SDL's own
//! loops, cited beside it, so that a wrapper can check a slice against it
//! before SDL trusts the pointer.

const std = @import("std");
const aegis = @import("aegis");
const pixels = @import("../pixels.zig");
const surface = @import("../surface.zig");

const PixelFormat = pixels.PixelFormat;

/// The bytes one row of `width` pixels of `format` takes: the pixel bytes
/// SDL copies per row, which a pitch must reach at least for the rows not
/// to overlap. For a format of fewer than 8 bits per pixel, the bits
/// rounded up to bytes; for the packed YUV formats, whole pairs of pixels
/// (`SDL_yuv_sw.c`, `SDL_SW_UpdateYUVTexture`: `4 * ((w + 1) / 2)`).
pub fn rowLen(format: PixelFormat, width: u64) u64 {
    return switch (format) {
        .yuy2, .uyvy, .yvyu => 4 * ((width + 1) / 2),
        else => {
            const bytes = format.bytesPerPixel();
            if (bytes != 0) return width * bytes;
            return (width * format.bitsPerPixel() + 7) / 8;
        },
    };
}

/// The bytes a plane of `rows` rows of `row` bytes each takes with `pitch`
/// bytes from one row's start to the next: every row's start, and the last
/// row's own bytes. 0 for no rows.
pub fn planeLen(rows: u64, row: u64, pitch: u64) u64 {
    if (rows == 0 or row == 0) return 0;
    return (rows - 1) * pitch + row;
}

/// Whether SDL stores `format` as a Y plane followed by chroma planes of
/// half the width and height.
pub fn isPlanarYuv(format: PixelFormat) bool {
    return switch (format) {
        .yv12, .iyuv, .nv12, .nv21, .p010 => true,
        else => false,
    };
}

/// The bytes `SDL_UpdateTexture` reads from its `pixels` for a rectangle
/// of `width` by `height` pixels of `format`, `pitch` bytes per row, on
/// any renderer: the largest of what each of SDL's readers takes.
///
/// - Every format: the rows, `planeLen(height, rowLen(width), pitch)`.
/// - Planar YUV, which SDL reads as one block, its planes in a row after
///   the Y plane (`SDL_yuv_sw.c`, `SDL_SW_UpdateYUVTexture`; the GPU
///   renderers alike): `surface.imageLen`, which places each plane where
///   SDL does; the software reader of a whole texture copies
///   `w * h + 2 * ((w + 1) / 2) * ((h + 1) / 2)` bytes at once, whatever
///   the pitch (`SDL_yuv_sw.c:123`); and its reader of a part of one reads
///   each chroma plane's rows from where the pitch puts them
///   (`SDL_yuv_sw.c:141-161`, `:206-214`).
///
/// `pitch` is not negative.
pub fn updateLen(format: PixelFormat, width: u64, height: u64, pitch: u64) u64 {
    var len = planeLen(height, rowLen(format, width), pitch);
    if (!isPlanarYuv(format) or width == 0 or height == 0) return len;
    const image_w = aegis.int.cast(c_int, width) catch return std.math.maxInt(u64);
    const image_h = aegis.int.cast(c_int, height) catch return std.math.maxInt(u64);
    const image_pitch = aegis.int.cast(c_int, pitch) catch return std.math.maxInt(u64);
    len = @max(len, surface.imageLen(format, image_w, image_h, image_pitch));
    const chroma_rows = (height + 1) / 2;
    const chroma_w = (width + 1) / 2;
    const half_pitch = (pitch + 1) / 2;
    switch (format) {
        .yv12, .iyuv => {
            len = @max(len, width * height + 2 * chroma_rows * chroma_w);
            const second = height * pitch + chroma_rows * half_pitch;
            len = @max(len, second + planeLen(chroma_rows, chroma_w, half_pitch));
        },
        .nv12, .nv21 => {
            len = @max(len, width * height + 2 * chroma_rows * chroma_w);
            len = @max(len, height * pitch + planeLen(chroma_rows, 2 * chroma_w, 2 * half_pitch));
        },
        else => {},
    }
    return len;
}

/// The bytes `SDL_LockTexture` hands out for a rectangle of `width` by
/// `height` pixels of `format` at `pitch`: the rows of the rectangle, and
/// for planar YUV, which SDL locks only whole, the whole image with its
/// chroma planes (`surface.imageLen`).
pub fn lockLen(format: PixelFormat, width: u64, height: u64, pitch: u64) u64 {
    const rows = planeLen(height, rowLen(format, width), pitch);
    if (!isPlanarYuv(format)) return rows;
    const image_w = aegis.int.cast(c_int, width) catch return rows;
    const image_h = aegis.int.cast(c_int, height) catch return rows;
    const image_pitch = aegis.int.cast(c_int, pitch) catch return rows;
    return @max(rows, surface.imageLen(format, image_w, image_h, image_pitch));
}
