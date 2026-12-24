//! The bytes SDL reads from a caller's buffer, or hands the caller to
//! write, for the renderer's calls that take or give a pointer without a
//! length (BINDING.md, "Caller buffers"). Each is worked out from SDL's own
//! loops, cited beside it, so that a wrapper can check a slice against it
//! before SDL trusts the pointer.

const std = @import("std");
const aegis = @import("aegis");
const pixels = @import("../pixels.zig");
const surface = @import("../surface.zig");

const PixelFormat = pixels.Format;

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

/// Whether SDL stores `format` as one plane, a chroma sample to each pair
/// of pixels in a row.
fn isPackedYuv(format: PixelFormat) bool {
    return switch (format) {
        .yuy2, .uyvy, .yvyu => true,
        else => false,
    };
}

/// `planeLen` for pixels of `pixel` bytes, on any renderer: OpenGL steps
/// whole pixels, and takes a pitch below one as 0, which is rows with no gap
/// (`SDL_render_gl.c:804`, `:906`).
fn steppedLen(rows: u64, row: u64, pitch: u64, pixel: u64) u64 {
    return planeLen(rows, row, if (pitch != 0 and pitch < pixel) row else pitch);
}

/// The bytes SDL reads from the interleaved UV plane, `pitch` bytes per
/// row, of an `nv12`, `nv21` or `p010` image of `width` by `height` pixels,
/// on any renderer: its rows, at the pitch rounded up to a whole pair, 2
/// bytes or 4 for `p010`, as some renderers step it
/// (`SDL_render_gpu.c:523-527`, `SDL_render_d3d11.c:1718-1724`).
pub fn uvPlaneLen(format: PixelFormat, width: u64, height: u64, pitch: u64) u64 {
    const pair: u64 = if (format == .p010) 4 else 2;
    const rounded = (pitch + pair - 1) / pair * pair;
    const rows = (height + 1) / 2;
    const row = pair * ((width + 1) / 2);
    return @max(planeLen(rows, row, rounded), steppedLen(rows, row, pitch, pair));
}

/// The bytes the Direct3D 12 renderer reads from the Y plane, `pitch` bytes
/// per row, that `SDL_UpdateNVTexture` is given for an area of `width` by
/// `height` pixels: the rows of the next even size, each cut to the pitch
/// (`SDL_render_d3d12.c:1921-1924`, `:1981-1995`).
pub fn evenYPlaneLen(format: PixelFormat, width: u64, height: u64, pitch: u64) u64 {
    const sample: u64 = if (format == .p010) 2 else 1;
    const row = @min(sample * 2 * ((width + 1) / 2), pitch);
    return planeLen(2 * ((height + 1) / 2), row, pitch);
}

/// Whether an update of `format` can start at `x`, `y`: where a chroma
/// sample does, for a format that stores the two in pairs. SDL writes whole
/// pairs from there, and from between two they reach past the end of the
/// row (`SDL_yuv_sw.c:208`, `:299`, and `:175` for the packed formats).
/// `yv12` and `iyuv`, with a plane for each, can start anywhere
/// (`chromaPlanes`).
pub fn startsPair(format: PixelFormat, x: u64, y: u64) bool {
    return switch (format) {
        .nv12, .nv21, .p010 => x % 2 == 0 and y % 2 == 0,
        .yuy2, .uyvy, .yvyu => x % 2 == 0,
        else => true,
    };
}

/// Where the two chroma planes of a `yv12` or `iyuv` image in one block
/// start, after a Y plane of `height` rows at `pitch`, and their own pitch,
/// as `SDL_UpdateTexture` places them (`SDL_yuv_sw.c:141`, `:152`).
pub fn chromaPlanes(height: u64, pitch: u64) struct { first: u64, second: u64, pitch: u64 } {
    const half_pitch = (pitch + 1) / 2;
    const first = height * pitch;
    return .{ .first = first, .second = first + (height + 1) / 2 * half_pitch, .pitch = half_pitch };
}

/// The bytes `SDL_UpdateTexture` reads from its `pixels` for a rectangle
/// of `width` by `height` pixels of `format`, `pitch` bytes per row, on
/// any renderer: the largest of what each of SDL's readers takes.
///
/// - Every format: the rows, `planeLen(height, rowLen(width), pitch)`, and
///   with no gap between them for a pitch below a pixel, as OpenGL reads
///   them.
/// - Planar YUV, which SDL reads as one block, its planes in a row after
///   the Y plane (`SDL_yuv_sw.c`, `SDL_SW_UpdateYUVTexture`; the GPU
///   renderers alike): `surface.imageLen`, which places each plane where
///   SDL does; the software reader of a whole texture copies
///   `w * h + 2 * ((w + 1) / 2) * ((h + 1) / 2)` bytes at once, whatever
///   the pitch (`SDL_yuv_sw.c:123`); and its reader of a part of one reads
///   each chroma plane's rows from where the pitch puts them
///   (`SDL_yuv_sw.c:141-161`, `:206-214`), an interleaved one's as
///   `uvPlaneLen` counts them.
/// - `mjpg`, whose data has no rows: `pitch`, which SDL takes as the length
///   of the whole image (`SDL_stb.c:90`, `:155`).
///
/// `pitch` is not negative.
pub fn updateLen(format: PixelFormat, width: u64, height: u64, pitch: u64) u64 {
    if (format == .mjpg) return if (width == 0 or height == 0) 0 else pitch;
    var len = steppedLen(height, rowLen(format, width), pitch, format.bytesPerPixel());
    if (!isPlanarYuv(format) or width == 0 or height == 0) return len;
    const image_w = aegis.int.cast(c_int, width) catch return std.math.maxInt(u64);
    const image_h = aegis.int.cast(c_int, height) catch return std.math.maxInt(u64);
    const image_pitch = aegis.int.cast(c_int, pitch) catch return std.math.maxInt(u64);
    len = @max(len, surface.imageLen(format, image_w, image_h, image_pitch));
    const chroma_rows = (height + 1) / 2;
    const chroma_w = (width + 1) / 2;
    switch (format) {
        .yv12, .iyuv => {
            len = @max(len, width * height + 2 * chroma_rows * chroma_w);
            const planes = chromaPlanes(height, pitch);
            len = @max(len, planes.second + planeLen(chroma_rows, chroma_w, planes.pitch));
        },
        .nv12, .nv21 => {
            len = @max(len, width * height + 2 * chroma_rows * chroma_w);
            len = @max(len, height * pitch + uvPlaneLen(format, width, height, pitch));
        },
        .p010 => len = @max(len, height * pitch + uvPlaneLen(format, width, height, pitch)),
        else => {},
    }
    return len;
}

/// The bytes `SDL_LockTexture` hands out for a rectangle of `width` by
/// `height` pixels of `format` at `pitch`: the rows of the rectangle, and
/// for planar YUV, which SDL locks only whole, the whole image with its
/// chroma planes (`surface.imageLen`). A packed YUV row is 2 bytes a pixel
/// and no more: a renderer that locks one keeps `2 * w` bytes a row, for an
/// odd width too (`SDL_render_gl.c:589-590`).
pub fn lockLen(format: PixelFormat, width: u64, height: u64, pitch: u64) u64 {
    const row = if (isPackedYuv(format)) 2 * width else rowLen(format, width);
    const rows = planeLen(height, row, pitch);
    if (!isPlanarYuv(format)) return rows;
    const image_w = aegis.int.cast(c_int, width) catch return rows;
    const image_h = aegis.int.cast(c_int, height) catch return rows;
    const image_pitch = aegis.int.cast(c_int, pitch) catch return rows;
    return @max(rows, surface.imageLen(format, image_w, image_h, image_pitch));
}

/// Whether a surface over the pixels `x` to `x + width` of a locked texture's
/// row, `texture_width` pixels long, reads and writes only that row. One of a
/// packed YUV format has whole pairs of pixels in a row, and the buffer of a
/// texture 2 bytes a pixel, for an odd width too (`SDL_render_gl.c:589-590`).
/// No texture has fewer than 8 bits a pixel (`SDL_render.c:1510`).
pub fn holdsSurfaceRow(format: PixelFormat, texture_width: u64, x: u64, width: u64) bool {
    return !isPackedYuv(format) or rowLen(format, width) <= 2 * (texture_width - x);
}

/// Whether the buffer the renderer SDL calls `renderer` hands out for a
/// lock of a whole planar YUV texture holds the image, all its planes: what
/// SDL reads back from it on unlock.
///
/// - Vulkan allocates the Y plane alone (`SDL_render_vulkan.c:3112`).
/// - Direct3D 9, 11 and 12 allocate `w * h * 3 / 2` bytes, which is short of
///   the chroma of an odd width or height, and 11 and 12 the same for P010,
///   of 2 bytes a sample (`SDL_render_d3d.c:760`,
///   `SDL_render_d3d11.c:1771`, `SDL_render_d3d12.c:2165`). Direct3D 9 has
///   no NV12 or NV21 texture: SDL keeps the image itself.
/// - Metal, GPU and the OpenGL ones round the chroma up to a byte where a
///   P010 row of an odd width needs 2 more (`SDL_render_metal.m:1053`,
///   `SDL_render_gpu.c:319`).
/// - The software renderer locks SDL's own copy of the image, whole.
pub fn holdsPlanarLock(renderer: []const u8, format: PixelFormat, width: u64, height: u64) bool {
    const even_width = width % 2 == 0;
    const even = even_width and height % 2 == 0;
    if (std.mem.eql(u8, renderer, "vulkan")) return false;
    if (std.mem.eql(u8, renderer, "direct3d")) return even or format == .nv12 or format == .nv21;
    if (std.mem.eql(u8, renderer, "direct3d11") or std.mem.eql(u8, renderer, "direct3d12")) return even and format != .p010;
    return even_width or format != .p010;
}
