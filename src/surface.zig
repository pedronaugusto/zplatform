//! Surfaces: images in memory that SDL draws into and blits between, on
//! the CPU (`SDL_surface.h`).
//!
//! A `*Surface` is the pointer SDL hands out. The ownership follows SDL's
//! verbs:
//!
//! - `create`, `createFrom`, the loaders, and every call that returns a new
//!   surface (`duplicate`, `convert`, `scale`, `rotate`) return a surface the
//!   caller owns and frees with `destroy`;
//! - a surface someone else owns (a window's, an alternate image read back
//!   with `getImages`) is borrowed, and each doc comment says until when.
//!
//! SDL counts references: a surface added as another's alternate image, or
//! a palette set on a surface, gains one, so the caller's `destroy` still
//! balances its own `create`.
//!
//! Threads: SDL binds a surface to no thread, but does not lock it either.
//! One thread at a time may use a surface; a blit uses both of its
//! surfaces. Loading, creating and the queries that only read are safe on
//! any thread.
//!
//! The functions that take a stream take an `iostream.IoStream`.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const err = @import("error.zig");
const iostream = @import("iostream.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const properties = @import("properties.zig");
const pixels = @import("pixels.zig");
const rect = @import("rect.zig");
const blend_mode = @import("blend_mode.zig");

const Error = err.Error;
const IoStream = iostream.IoStream;
const PixelFormat = pixels.Format;
const Colorspace = pixels.Colorspace;
const Palette = pixels.Palette;
const Color = pixels.Color;
const FColor = pixels.FColor;
const Rect = rect.Rect;
const BlendMode = blend_mode.BlendMode;
const Properties = properties.Properties;

/// What SDL records about a surface, as `SDL_SurfaceFlags`.
pub const Flags = packed struct(c.surface.SDL_SurfaceFlags) {
    /// The pixels are the caller's (`createFrom`), not SDL's.
    preallocated: bool = false,
    /// The pixels may be read or written only between `lock` and `unlock`.
    lock_needed: bool = false,
    /// The surface is locked.
    locked: bool = false,
    /// SDL allocated the pixels aligned for SIMD.
    simd_aligned: bool = false,
    reserved_4_31: u28 = 0,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.surface.SDL_SurfaceFlags;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_SURFACE_";
};

/// How a scaled blit or a scale samples, as `SDL_ScaleMode`.
pub const ScaleMode = enum(c.surface.SDL_ScaleMode) {
    /// The nearest pixel.
    nearest = c.surface.SDL_SCALEMODE_NEAREST,
    /// Linear filtering.
    linear = c.surface.SDL_SCALEMODE_LINEAR,
    /// Nearest-pixel sampling that keeps pixel art sharp at fractional
    /// scales.
    pixelart = c.surface.SDL_SCALEMODE_PIXELART,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.surface.SDL_ScaleMode;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_SCALEMODE_";
    /// SDL's constants with the prefix and no field here. `INVALID` is the
    /// value SDL's getters leave when they fail, which the wrappers report
    /// as an error, never as a mode.
    pub const raw_omitted = .{"SDL_SCALEMODE_INVALID"};
};

/// Which way `flip` mirrors a surface, as `SDL_FlipMode`.
pub const FlipMode = enum(c.surface.SDL_FlipMode) {
    /// Not at all.
    none = c.surface.SDL_FLIP_NONE,
    /// Left to right.
    horizontal = c.surface.SDL_FLIP_HORIZONTAL,
    /// Top to bottom.
    vertical = c.surface.SDL_FLIP_VERTICAL,
    /// Both ways: a half turn.
    horizontal_and_vertical = c.surface.SDL_FLIP_HORIZONTAL_AND_VERTICAL,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.surface.SDL_FlipMode;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_FLIP_";
};

/// What `Surface.convert` takes beside the format. What is null is as SDL
/// converts without it.
pub const ConvertOptions = struct {
    /// The copy's palette, for an indexed format, which the copy keeps a
    /// reference to. Null is one SDL makes. A palette of white alone fails.
    palette: ?*Palette = null,
    /// The copy's colorspace, which its pixels are converted to. Null is the
    /// format's default, and `.unknown` the source's.
    colorspace: ?Colorspace = null,
    /// The HDR properties (`SDL_PROP_SURFACE_*`) the pixels are converted by,
    /// which SDL only reads. Null is the source's. They count only for the
    /// copy's side of a conversion from a YUV format to an RGB one, in a
    /// linear or PQ colorspace. The copy has the source's properties either
    /// way.
    props: ?Properties = null,
};

/// How `Surface.blitTiled` draws each tile.
pub const TileOptions = struct {
    /// The size of a tile, as a multiple of the source rectangle's.
    scale: f32 = 1,
    /// How a scaled tile samples. A tile of scale 1 samples nothing.
    mode: ScaleMode = .linear,
};

/// The corners of a nine-grid, in the source's pixels, and how
/// `Surface.blit9Grid` draws them.
pub const NineGrid = struct {
    /// The width of the left corners.
    left: c_int,
    /// The width of the right corners.
    right: c_int,
    /// The height of the top corners.
    top: c_int,
    /// The height of the bottom corners.
    bottom: c_int,
    /// The size of a drawn corner, as a multiple of the source's. 0 is 1.
    scale: f32 = 0,
    /// How the scaled parts sample.
    mode: ScaleMode = .linear,
};

/// A surface, as SDL's `SDL_Surface`. It is the pointer SDL hands out, so it
/// costs nothing to pass either way (`toRaw`, `fromRaw`).
pub const Surface = opaque {
    /// SDL's type, which a `*Surface` is a pointer to.
    pub const Raw = c.surface.SDL_Surface;

    /// The surface SDL's pointer stands for.
    pub fn fromRaw(raw: *c.surface.SDL_Surface) *Surface {
        return mirror.cast(*Surface, raw);
    }

    /// The surface SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.surface.SDL_Surface) ?*Surface {
        return if (raw) |surface| fromRaw(surface) else null;
    }

    /// SDL's pointer for the surface.
    pub fn toRaw(self: *Surface) *c.surface.SDL_Surface {
        return mirror.cast(*c.surface.SDL_Surface, self);
    }

    /// A new surface of `width` by `height` pixels in `format`, its pixels
    /// all zero bytes. The caller owns it: free it with `destroy`. Fails for
    /// a negative size, `pixels.Format.unknown`, a size whose bytes overflow,
    /// and `.p010`: SDL makes no surface of that format, and only
    /// `convertPixels` takes it.
    pub fn create(width: c_int, height: c_int, format: PixelFormat) Error!*Surface {
        return fromRaw(try err.nonNull(c.surface.SDL_CreateSurface(width, height, @backingInt(format))));
    }

    /// A new surface over the caller's `bytes`, borrowed: SDL neither copies
    /// nor frees them, so they must outlive the surface and stay in place.
    /// `pitch` is the bytes from one row to the next.
    ///
    /// `bytes` must hold the image, `imageLen(format, width, height, pitch)`
    /// bytes, or the program stops, in every build (SDL would read past
    /// them). The caller owns the surface: free it with `destroy`. Fails as
    /// `create` does, and for a pitch shorter than a row. A surface without
    /// width or height has no pixels, as one from `create`.
    pub fn createFrom(width: c_int, height: c_int, format: PixelFormat, bytes: []u8, pitch: c_int) Error!*Surface {
        expectHolds(bytes.len, format, width, height, pitch);
        // SDL converts a surface that has a pixel pointer, whatever its size (UPSTREAM.md).
        const start: ?*anyopaque = if (width == 0 or height == 0) null else bytes.ptr;
        return fromRaw(try err.nonNull(c.surface.SDL_CreateSurfaceFrom(width, height, @backingInt(format), start, pitch)));
    }

    /// Frees the surface, or lets go of this reference to it while another
    /// holds one (an alternate image, a window icon SDL kept). The pointer
    /// is invalid afterwards. No other thread may use it meanwhile.
    pub fn destroy(self: *Surface) void {
        c.surface.SDL_DestroySurface(self.toRaw());
    }

    /// The surface's width in pixels.
    pub fn getWidth(self: *Surface) c_int {
        return self.toRaw().w;
    }

    /// The surface's height in pixels.
    pub fn getHeight(self: *Surface) c_int {
        return self.toRaw().h;
    }

    /// The bytes from one row of pixels to the next.
    pub fn getPitch(self: *Surface) c_int {
        return self.toRaw().pitch;
    }

    /// The surface's pixel format.
    pub fn getFormat(self: *Surface) PixelFormat {
        return @fromBackingInt(self.toRaw().format);
    }

    /// What SDL records about the surface.
    pub fn getFlags(self: *Surface) Flags {
        return @fromBackingInt(self.toRaw().flags);
    }

    /// Whether the pixels may be read or written only between `lock` and
    /// `unlock`: true while the surface is RLE-encoded (`setRle`).
    pub fn mustLock(self: *Surface) bool {
        return c.surface.SDL_MUSTLOCK(self.toRaw());
    }

    /// The surface's pixels, or null when it has none: a surface of no
    /// pixels, or an RLE-encoded surface that is not locked (`mustLock`).
    ///
    /// The slice is `imageLen` bytes long where SDL allocated the pixels.
    /// Over other memory (`createFrom`, a locked texture, a window, a
    /// camera's frame), it ends with the last row's own pixels: the surface may
    /// show a part of a wider image, whose memory need not go on to the end of
    /// the pitch.
    ///
    /// The bytes are the surface's: valid until it is destroyed, unlocked,
    /// or changed in size or encoding. Writing them is a change to the
    /// surface, and its thread rule applies.
    pub fn getPixels(self: *Surface) ?[]u8 {
        const surface = self.toRaw();
        // SDL leaves an encoded surface over the caller's pixels its pointer (UPSTREAM.md).
        if (self.mustLock() and !self.getFlags().locked) return null;
        const start = surface.pixels orelse return null;
        return ownership.writableBytes(start, self.pixelsLen());
    }

    /// The bytes from the first pixel to the last that are known to be the
    /// image's.
    fn pixelsLen(self: *Surface) usize {
        const surface = self.toRaw();
        const format = self.getFormat();
        const len = imageLen(format, surface.w, surface.h, surface.pitch);
        if (len == 0 or !self.getFlags().preallocated or !isRows(format)) return len;
        const pitch = aegis.int.cast(usize, surface.pitch) catch aegis.assert.never("an image has a positive pitch");
        return len - pitch + self.rowBytes();
    }

    /// The bytes of one row's pixels, without what lies between two rows. For
    /// an image that is rows alone.
    fn rowBytes(self: *Surface) usize {
        const surface = self.toRaw();
        const len = @min(rowLen(self.getFormat(), surface.w), surface.pitch);
        return aegis.int.cast(usize, len) catch aegis.assert.never("a surface has no negative size or pitch");
    }

    /// The surface's properties, which SDL makes on the first call and
    /// destroys with the surface. Its `SDL_PROP_SURFACE_*` names are in
    /// `c.surface`.
    pub fn getProperties(self: *Surface) Error!Properties {
        return @fromBackingInt(try err.nonZero(c.surface.SDL_GetSurfaceProperties(self.toRaw())));
    }

    /// Sets the colorspace SDL reads the pixels in when it converts them.
    /// It changes no pixel.
    pub fn setColorspace(self: *Surface, colorspace: Colorspace) Error!void {
        return err.ok(c.surface.SDL_SetSurfaceColorspace(self.toRaw(), @backingInt(colorspace)));
    }

    /// The colorspace SDL reads the pixels in: the format's default unless
    /// `setColorspace` set another.
    pub fn getColorspace(self: *Surface) Colorspace {
        return @fromBackingInt(c.surface.SDL_GetSurfaceColorspace(self.toRaw()));
    }

    /// A new palette for an indexed surface, set on it: as many colors as
    /// the format's bits address, white, or white then black for 1 bit.
    ///
    /// The palette is the surface's, borrowed: valid until the surface is
    /// destroyed or given another palette. Change its colors with
    /// `Palette.setColors`. Fails for a surface that is not indexed.
    pub fn createPalette(self: *Surface) Error!*Palette {
        return Palette.fromRaw(try err.nonNull(c.surface.SDL_CreateSurfacePalette(self.toRaw())));
    }

    /// Sets the palette of an indexed surface, which takes a reference of
    /// its own: the caller still destroys its palette. Null removes the
    /// palette. Fails for a surface that is not indexed, or a palette with
    /// more colors than the format addresses.
    pub fn setPalette(self: *Surface, palette: ?*Palette) Error!void {
        const raw: ?*c.pixels.SDL_Palette = if (palette) |p| p.toRaw() else null;
        return err.ok(c.surface.SDL_SetSurfacePalette(self.toRaw(), raw));
    }

    /// The surface's palette, borrowed: valid until the surface is
    /// destroyed or given another palette. Null when it has none.
    pub fn getPalette(self: *Surface) ?*Palette {
        return Palette.fromRawOptional(c.surface.SDL_GetSurfacePalette(self.toRaw()));
    }

    /// Adds `image` as an alternate image of this surface: the same picture
    /// at another size, which SDL picks from by display scale (a cursor,
    /// a window icon). The surface takes a reference to `image`, so the
    /// caller still destroys its own.
    pub fn addAlternateImage(self: *Surface, image: *Surface) Error!void {
        return err.ok(c.surface.SDL_AddSurfaceAlternateImage(self.toRaw(), image.toRaw()));
    }

    /// Whether the surface has alternate images.
    pub fn hasAlternateImages(self: *Surface) bool {
        return c.surface.SDL_SurfaceHasAlternateImages(self.toRaw());
    }

    /// The surface itself, then its alternate images in the order they
    /// were added.
    ///
    /// The array is the caller's: free it with `deinit`. The surfaces in it
    /// are borrowed, valid while this surface holds them: until it is
    /// destroyed or `removeAlternateImages` runs.
    pub fn getImages(self: *Surface) Error!ownership.Owned([]const *Surface) {
        var count: c_int = 0;
        const array = try err.nonNull(c.surface.SDL_GetSurfaceImages(self.toRaw(), &count));
        return .adopt(mirror.cast([]const *Surface, ownership.pointerSlice(array, count)));
    }

    /// Lets go of every alternate image. The surface keeps its own pixels.
    pub fn removeAlternateImages(self: *Surface) void {
        c.surface.SDL_RemoveSurfaceAlternateImages(self.toRaw());
    }

    /// Makes the pixels readable and writable through `getPixels`, which an
    /// RLE-encoded surface needs (`mustLock`). Locks nest: each needs its
    /// `unlock`. This is no thread lock. A locked surface cannot be blitted.
    pub fn lock(self: *Surface) Error!void {
        return err.ok(c.surface.SDL_LockSurface(self.toRaw()));
    }

    /// Ends one `lock`. SDL does not make it thread-safe: no other thread
    /// may use the surface meanwhile.
    pub fn unlock(self: *Surface) void {
        c.surface.SDL_UnlockSurface(self.toRaw());
    }

    /// Loads a BMP or PNG image from the file at `path`, as its format
    /// says. The caller owns the surface: free it with `destroy`. Fails for
    /// a file that cannot be read or is neither.
    pub fn load(path: [:0]const u8) Error!*Surface {
        return fromRaw(try err.nonNull(c.surface.SDL_LoadSurface(path)));
    }

    /// Loads a BMP or PNG image from `stream`, as `load` does. The stream
    /// stays open, and the caller closes it. `stream` must be able to seek:
    /// SDL finds the format by reading the first bytes and going back, and
    /// takes one that cannot for an unsupported format.
    pub fn loadIo(stream: *IoStream) Error!*Surface {
        return fromRaw(try err.nonNull(c.surface.SDL_LoadSurface_IO(stream.toRaw(), false)));
    }

    /// Loads a BMP image from the file at `path`. The caller owns the
    /// surface: free it with `destroy`.
    pub fn loadBmp(path: [:0]const u8) Error!*Surface {
        return fromRaw(try err.nonNull(c.surface.SDL_LoadBMP(path)));
    }

    /// Loads a BMP image from `stream`, which must be able to seek. The
    /// stream stays open, and the caller closes it. The caller owns the
    /// surface: free it with `destroy`.
    pub fn loadBmpIo(stream: *IoStream) Error!*Surface {
        return fromRaw(try err.nonNull(c.surface.SDL_LoadBMP_IO(stream.toRaw(), false)));
    }

    /// Loads a PNG image from the file at `path`. The caller owns the
    /// surface: free it with `destroy`.
    pub fn loadPng(path: [:0]const u8) Error!*Surface {
        return fromRaw(try err.nonNull(c.surface.SDL_LoadPNG(path)));
    }

    /// Loads a PNG image from `stream`, which must be able to seek. The
    /// stream stays open, and the caller closes it. The caller owns the
    /// surface: free it with `destroy`.
    pub fn loadPngIo(stream: *IoStream) Error!*Surface {
        return fromRaw(try err.nonNull(c.surface.SDL_LoadPNG_IO(stream.toRaw(), false)));
    }

    /// Writes the surface as a BMP file at `path`, converting it where BMP
    /// cannot hold its format. SDL writes the file directly, with no
    /// atomic replace.
    pub fn saveBmp(self: *Surface, path: [:0]const u8) Error!void {
        return err.ok(c.surface.SDL_SaveBMP(self.toRaw(), path));
    }

    /// Writes the surface as BMP to `stream`, which must be able to seek. The
    /// stream stays open, whether this fails or not, and the caller closes
    /// it.
    pub fn saveBmpIo(self: *Surface, stream: *IoStream) Error!void {
        return err.ok(c.surface.SDL_SaveBMP_IO(self.toRaw(), stream.toRaw(), false));
    }

    /// Writes the surface as a PNG file at `path`, as `saveBmp` does. Fails
    /// when the file could not take the whole image. An image that cannot be
    /// encoded leaves a file already there as it was.
    pub fn savePng(self: *Surface, path: [:0]const u8) Error!void {
        const png = try self.encodePng();
        // glint-ignore: Z026 -- closing memory writes nothing, so nothing can be lost
        defer png.close() catch {};
        return iostream.saveFile(path, try png.getMemory());
    }

    /// Writes the surface as PNG to `stream`. The image is encoded in memory
    /// first and written as `iostream.saveFileIo` does: all of it, in as many
    /// writes as the stream needs and waiting for one that is not ready, or a
    /// failure. The stream stays open, whether this fails or not, and the
    /// caller closes it.
    pub fn savePngIo(self: *Surface, stream: *IoStream) Error!void {
        const png = try self.encodePng();
        // glint-ignore: Z026 -- closing memory writes nothing, so nothing can be lost
        defer png.close() catch {};
        return iostream.saveFileIo(stream, try png.getMemory());
    }

    /// The surface as PNG in a memory stream, which the caller closes. SDL
    /// takes any part of the image written for success (UPSTREAM.md), and a
    /// memory stream that grows takes all of it or nothing.
    fn encodePng(self: *Surface) Error!iostream.DynamicMem {
        // SDL reads the pixels, which an encoded surface has put away (UPSTREAM.md).
        try self.decode();
        const png = try IoStream.fromDynamicMem();
        // glint-ignore: Z026 -- closing memory cannot fail, and leaves SDL's message as it is
        errdefer png.close() catch {};
        try err.ok(c.surface.SDL_SavePNG_IO(self.toRaw(), png.stream.toRaw(), false));
        return png;
    }

    /// Turns RLE encoding on or off. An encoded surface blits faster when it
    /// has a color key or alpha, and must be locked to reach its pixels
    /// (`mustLock`). SDL encodes it at the next blit from it that does not
    /// scale. A scaled blit, `flip`, `premultiplyAlpha`, `clear`, the fills,
    /// saving as PNG and `convert` to a YUV format undo the encoding first. A
    /// cursor and a window icon are made of a copy without RLE. Leave it off the
    /// surface a software renderer draws into (`render.createSoftwareRenderer`).
    pub fn setRle(self: *Surface, enabled: bool) Error!void {
        return err.ok(c.surface.SDL_SetSurfaceRLE(self.toRaw(), enabled));
    }

    /// Whether RLE encoding is on.
    pub fn hasRle(self: *Surface) bool {
        return c.surface.SDL_SurfaceHasRLE(self.toRaw());
    }

    /// Sets the pixel value that a blit leaves out, or clears it for null.
    /// The key is a pixel value of the surface's format (`mapRgb`).
    ///
    /// Not every blit that scales heeds it: with `ScaleMode.linear`, or where
    /// the clip rectangle cuts the picture, the pixels of the key are drawn
    /// (`blitScaled`), and `stretch` draws them always. To scale with a color
    /// left out, `convert` the surface to a format with alpha once, which turns
    /// the key into transparent pixels.
    pub fn setColorKey(self: *Surface, key: ?u32) Error!void {
        return err.ok(c.surface.SDL_SetSurfaceColorKey(self.toRaw(), key != null, key orelse 0));
    }

    /// Whether the surface has a color key.
    pub fn hasColorKey(self: *Surface) bool {
        return c.surface.SDL_SurfaceHasColorKey(self.toRaw());
    }

    /// The color key, or null when the surface has none.
    pub fn getColorKey(self: *Surface) ?u32 {
        var key: u32 = 0;
        return if (c.surface.SDL_GetSurfaceColorKey(self.toRaw(), &key)) key else null;
    }

    /// Sets the color each blit from this surface multiplies its pixels'
    /// color by: `src = src * (mod / 255)`.
    pub fn setColorMod(self: *Surface, r: u8, g: u8, b: u8) Error!void {
        return err.ok(c.surface.SDL_SetSurfaceColorMod(self.toRaw(), r, g, b));
    }

    /// The color blits multiply by, white unless `setColorMod` set another.
    pub fn getColorMod(self: *Surface) Error!pixels.Rgb {
        var rgb: pixels.Rgb = .{ .r = 0, .g = 0, .b = 0 };
        try err.ok(c.surface.SDL_GetSurfaceColorMod(self.toRaw(), &rgb.r, &rgb.g, &rgb.b));
        return rgb;
    }

    /// Sets the alpha each blit from this surface multiplies its pixels'
    /// alpha by: `srcA = srcA * (alpha / 255)`.
    pub fn setAlphaMod(self: *Surface, alpha: u8) Error!void {
        return err.ok(c.surface.SDL_SetSurfaceAlphaMod(self.toRaw(), alpha));
    }

    /// The alpha blits multiply by, 255 unless `setAlphaMod` set another.
    pub fn getAlphaMod(self: *Surface) Error!u8 {
        var alpha: u8 = 0;
        try err.ok(c.surface.SDL_GetSurfaceAlphaMod(self.toRaw(), &alpha));
        return alpha;
    }

    /// Sets how blits from this surface combine with the destination. A
    /// surface takes only SDL's named modes; a custom one fails.
    pub fn setBlendMode(self: *Surface, mode: BlendMode) Error!void {
        return err.ok(c.surface.SDL_SetSurfaceBlendMode(self.toRaw(), @backingInt(mode)));
    }

    /// How blits from this surface combine with the destination: `blend`
    /// for a format with alpha, `none` for one without, unless
    /// `setBlendMode` set another.
    pub fn getBlendMode(self: *Surface) Error!BlendMode {
        var mode: c.blendmode.SDL_BlendMode = c.blendmode.SDL_BLENDMODE_INVALID;
        try err.ok(c.surface.SDL_GetSurfaceBlendMode(self.toRaw(), &mode));
        return @fromBackingInt(mode);
    }

    /// Sets the part of the surface that blits and fills into it may touch:
    /// `clip` cut to the surface, or the whole surface for null. Returns
    /// whether that part holds any pixel; when it holds none, every blit
    /// into the surface draws nothing.
    pub fn setClipRect(self: *Surface, clip: ?Rect) bool {
        const clip_ptr: ?*const Rect = if (clip) |*r| r else null;
        return c.surface.SDL_SetSurfaceClipRect(self.toRaw(), clip_ptr);
    }

    /// The part of the surface that blits and fills into it may touch.
    pub fn getClipRect(self: *Surface) Error!Rect {
        var clip: Rect = undefined;
        try err.ok(c.surface.SDL_GetSurfaceClipRect(self.toRaw(), &clip));
        return clip;
    }

    /// Undoes the surface's RLE encoding, so that a change to its pixels
    /// reaches them, and the next blit encodes what they are then. SDL's own
    /// calls do not ask for it (UPSTREAM.md).
    fn decode(self: *Surface) Error!void {
        if (!self.mustLock()) return;
        try self.lock();
        self.unlock();
    }

    /// Mirrors the surface in place. Left to right, or both ways, it fails
    /// for a format of fewer than 8 bits per pixel, which every YUV format and
    /// MJPG is (`pixels.Format.bitsPerPixel`). Top to bottom, it fails for a
    /// planar YUV format and MJPG, whose data is not rows alone. A flip that
    /// fails so has moved no pixel.
    pub fn flip(self: *Surface, mode: FlipMode) Error!void {
        const format = self.getFormat();
        const flips = switch (mode) {
            .none => return,
            .horizontal, .horizontal_and_vertical => format.bitsPerPixel() >= 8,
            .vertical => isRows(format),
        };
        if (!flips) {
            err.setError("A surface of format {s} cannot be flipped this way", .{format.getName()});
            return error.SdlFailed;
        }
        try self.decode();
        if (mode == .horizontal or !self.getFlags().preallocated) return err.ok(c.surface.SDL_FlipSurface(self.toRaw(), @backingInt(mode)));
        // Top to bottom SDL swaps the whole pitch, past the pixels of a
        // surface that shows a part of an image (UPSTREAM.md).
        if (mode == .horizontal_and_vertical) try err.ok(c.surface.SDL_FlipSurface(self.toRaw(), c.surface.SDL_FLIP_HORIZONTAL));
        self.swapRows();
    }

    /// Swaps the first row with the last and so on, each to the end of its
    /// pixels.
    fn swapRows(self: *Surface) void {
        const bytes = self.getPixels() orelse return;
        if (bytes.len == 0) return;
        const pitch = aegis.int.cast(usize, self.getPitch()) catch aegis.assert.never("an image has a positive pitch");
        const len = self.rowBytes();
        var top: usize = 0;
        var bottom = bytes.len - len;
        while (top < bottom) : ({
            top += pitch;
            bottom -= pitch;
        }) {
            for (bytes[top..][0..len], bytes[bottom..][0..len]) |*upper, *lower| std.mem.swap(u8, upper, lower);
        }
    }

    /// A copy of the surface turned `angle` degrees clockwise, a negative
    /// angle counterclockwise. A multiple of 90 turns the pixels exactly;
    /// any other angle grows the copy to hold the turned image and fills
    /// the corners with transparent black. The caller owns the copy: free it
    /// with `destroy`.
    pub fn rotate(self: *Surface, angle: f32) Error!*Surface {
        return fromRaw(try err.nonNull(c.surface.SDL_RotateSurface(self.toRaw(), angle)));
    }

    /// A copy of the surface, its palette, modes and alternate images
    /// included. The caller owns the copy: free it with `destroy`.
    pub fn duplicate(self: *Surface) Error!*Surface {
        return fromRaw(try err.nonNull(c.surface.SDL_DuplicateSurface(self.toRaw())));
    }

    /// A copy of the surface scaled to `width` by `height`. The caller owns
    /// the copy: free it with `destroy`. Of a surface with a color key it has
    /// every pixel, and 0 for a key, whatever the surface's was (UPSTREAM.md):
    /// set the copy's own.
    pub fn scale(self: *Surface, width: c_int, height: c_int, mode: ScaleMode) Error!*Surface {
        const copy = if (self.scalesPast(self.whole(), mode)) try self.copyToScale() else null;
        defer if (copy) |made| made.destroy();
        const src = copy orelse self;
        return fromRaw(try err.nonNull(c.surface.SDL_ScaleSurface(src.toRaw(), width, height, @backingInt(mode))));
    }

    /// A copy of the surface in `format`, with the source's properties,
    /// alternate images and clip rectangle. The caller owns the copy: free it
    /// with `destroy`. Fails for `pixels.Format.unknown` and a format SDL
    /// cannot convert to.
    pub fn convert(self: *Surface, format: PixelFormat, options: ConvertOptions) Error!*Surface {
        // SDL converts to YUV from the pixels, which an encoded surface has put away (UPSTREAM.md).
        if (format.isFourcc()) try self.decode();
        if (options.palette == null and options.colorspace == null and options.props == null)
            return fromRaw(try err.nonNull(c.surface.SDL_ConvertSurface(self.toRaw(), @backingInt(format))));
        // What is not given is what SDL_ConvertSurface passes in its place
        // (SDL_ConvertSurfaceRect, src/video/SDL_surface.c).
        const raw_palette: ?*c.pixels.SDL_Palette = if (options.palette) |p| p.toRaw() else null;
        const colorspace = options.colorspace orelse defaultColorspace(format);
        const props = options.props orelse try self.getProperties();
        return fromRaw(try err.nonNull(c.surface.SDL_ConvertSurfaceAndColorspace(self.toRaw(), @backingInt(format), raw_palette, @backingInt(colorspace), @backingInt(props))));
    }

    /// Premultiplies the surface's color by its alpha, in place. `linear`
    /// does it in linear light, else in sRGB.
    pub fn premultiplyAlpha(self: *Surface, linear: bool) Error!void {
        try self.decode();
        return err.ok(c.surface.SDL_PremultiplySurfaceAlpha(self.toRaw(), linear));
    }

    /// Fills the surface, its clip rectangle ignored, with a color given in
    /// floats, which keeps their range on a float format.
    pub fn clear(self: *Surface, r: f32, g: f32, b: f32, a: f32) Error!void {
        try self.decode();
        return err.ok(c.surface.SDL_ClearSurface(self.toRaw(), r, g, b, a));
    }

    /// Fills `area`, or the whole surface for null, cut to the clip
    /// rectangle, with the pixel value `color` (`mapRgb`). It does not
    /// blend.
    pub fn fillRect(self: *Surface, area: ?Rect, color: u32) Error!void {
        const area_ptr: ?*const Rect = if (area) |*r| r else null;
        try self.decode();
        return err.ok(c.surface.SDL_FillSurfaceRect(self.toRaw(), area_ptr, color));
    }

    /// Fills each of `areas`, cut to the clip rectangle, with the pixel
    /// value `color`. Fails with `error.TooLong` for more areas than an
    /// `int` counts.
    pub fn fillRects(self: *Surface, areas: []const Rect, color: u32) (Error || err.TooLong)!void {
        const count = aegis.int.cast(c_int, areas.len) catch return error.TooLong;
        try self.decode();
        return err.ok(c.surface.SDL_FillSurfaceRects(self.toRaw(), areas.ptr, count, color));
    }

    /// The rectangle of the whole surface.
    fn whole(self: *Surface) Rect {
        return .{ .x = 0, .y = 0, .w = self.getWidth(), .h = self.getHeight() };
    }

    /// What a blit reads in place of a YUV or MJPG surface, which SDL's
    /// blitters would read as pixels of 32 bits or none (UPSTREAM.md): a copy
    /// the caller destroys. Null for any other surface, which it reads as it is.
    fn blitCopy(self: *Surface) Error!?*Surface {
        return if (self.getFormat().isFourcc()) try self.copyToBlit() else null;
    }

    /// A copy in ARGB8888, the format SDL scales in, that blits by this
    /// surface's modes.
    fn copyToBlit(self: *Surface) Error!*Surface {
        const copy = try self.convert(.argb8888, .{});
        errdefer copy.destroy();
        const mod = try self.getColorMod();
        try copy.setColorMod(mod.r, mod.g, mod.b);
        try copy.setAlphaMod(try self.getAlphaMod());
        try copy.setBlendMode(try self.getBlendMode());
        return copy;
    }

    /// Whether SDL's linear scaler would read outside this surface's pixels for
    /// `part` of it. Beside a part one pixel wide it reads the pixels left and
    /// right as well, and gives them no weight (UPSTREAM.md). A buffer SDL
    /// aligned has room for that on both sides, and formats not of 4 bytes are
    /// converted to one.
    fn scalesPast(self: *Surface, part: Rect, mode: ScaleMode) bool {
        const format = self.getFormat();
        if (mode != .linear or self.getFlags().simd_aligned) return false;
        if (format.bytesPerPixel() != 4 or format == .argb2101010) return false;
        // SDL takes a part without width or height for one of a pixel.
        const wanted: Rect = .{ .x = part.x, .y = part.y, .w = @max(part.w, 1), .h = @max(part.h, 1) };
        const read = rect.getIntersection(wanted, self.whole()) orelse return false;
        if (read.w != 1) return false;
        const row_len = rowLen(format, self.getWidth());
        const before = read.x == 0 and read.y == 0;
        const after = read.x == self.getWidth() - 1 and read.y + read.h == self.getHeight() and self.getPitch() - row_len < 4;
        return before or after;
    }

    /// A copy whose pixels SDL aligned, that scales and blits as this surface
    /// does, its color key included.
    fn copyToScale(self: *Surface) Error!*Surface {
        // With the key set, SDL would make its pixels transparent in the copy.
        const key = if (self.hasColorKey()) self.getColorKey() else null;
        if (key != null) try self.setColorKey(null);
        defer if (key != null) self.setColorKey(key) catch aegis.assert.never("SDL takes back the color key it had");
        const copy = try self.duplicate();
        errdefer copy.destroy();
        try copy.setBlendMode(try self.getBlendMode());
        try copy.setColorKey(key);
        return copy;
    }

    /// Copies `src_rect` of this surface (the whole of it for null) to `dst`
    /// at `dst_rect`'s corner (its size is ignored; null is the corner
    /// 0, 0), blending by this surface's modes, both cut to their clip
    /// rectangles. Neither surface may be locked.
    ///
    /// The blit between two surfaces of fixed formats allocates nothing
    /// once SDL has built its blitter for the pair, on the first blit.
    ///
    /// A YUV or MJPG surface is first converted whole, to ARGB8888, which
    /// allocates: `convert` it once where it is drawn more than once. That is
    /// so for every blit. None draws into such a surface, and each fails for
    /// one as `dst`.
    pub fn blit(self: *Surface, src_rect: ?Rect, dst: *Surface, dst_rect: ?Rect) Error!void {
        const src_ptr: ?*const Rect = if (src_rect) |*r| r else null;
        const dst_ptr: ?*const Rect = if (dst_rect) |*r| r else null;
        const copy = try self.blitCopy();
        defer if (copy) |made| made.destroy();
        const src = copy orelse self;
        return err.ok(c.surface.SDL_BlitSurface(src.toRaw(), src_ptr, dst.toRaw(), dst_ptr));
    }

    /// `blit` without its clipping, for rectangles the caller has clipped:
    /// `src_rect` must lie in this surface and `dst_rect`, of the same size,
    /// in `dst`, or the program stops, in every build (SDL would read and
    /// write past both surfaces). Empty rectangles draw nothing.
    pub fn blitUnchecked(self: *Surface, src_rect: Rect, dst: *Surface, dst_rect: Rect) Error!void {
        expectInside(src_rect, self);
        expectInside(dst_rect, dst);
        aegis.assert.invariant(src_rect.w == dst_rect.w and src_rect.h == dst_rect.h, "zplatform.surface: blitUnchecked takes two rectangles of one size");
        // SDL's loops draw some pixels for a width of 0 (UPSTREAM.md).
        if (rect.empty(dst_rect)) return;
        const copy = try self.blitCopy();
        defer if (copy) |made| made.destroy();
        const src = copy orelse self;
        return err.ok(c.surface.SDL_BlitSurfaceUnchecked(src.toRaw(), &src_rect, dst.toRaw(), &dst_rect));
    }

    /// Copies `src_rect` of this surface (the whole of it for null) to fill
    /// `dst_rect` of `dst` (the whole of it for null), scaling by `mode`
    /// and blending by this surface's modes, both cut to their clip
    /// rectangles. Neither surface may be locked.
    ///
    /// SDL heeds the color key here only in part (UPSTREAM.md). `.nearest` and
    /// `.pixelart` leave its pixels out. `.linear` draws them; from a format that
    /// is not of 4 bytes a pixel, and from `.argb2101010`, it leaves them out if
    /// the blend mode is `.blend`, or the format has fewer than 8 bits. Where the
    /// clip rectangle of `dst` cuts the picture, every mode leaves out the pixel
    /// value 0 (black, or an indexed surface's first color) in place of the key.
    /// A blit that does not scale is `blit`.
    pub fn blitScaled(self: *Surface, src_rect: ?Rect, dst: *Surface, dst_rect: ?Rect, mode: ScaleMode) Error!void {
        const src_ptr: ?*const Rect = if (src_rect) |*r| r else null;
        const dst_ptr: ?*const Rect = if (dst_rect) |*r| r else null;
        const from = src_rect orelse self.whole();
        const to = dst_rect orelse dst.whole();
        // SDL scales from the pixels, which an encoded surface has put away (UPSTREAM.md).
        const scales = from.w != to.w or from.h != to.h;
        if (scales) try self.decode();
        const copy = if (scales and self.scalesPast(from, mode)) try self.copyToScale() else try self.blitCopy();
        defer if (copy) |made| made.destroy();
        const src = copy orelse self;
        return err.ok(c.surface.SDL_BlitSurfaceScaled(src.toRaw(), src_ptr, dst.toRaw(), dst_ptr, @backingInt(mode)));
    }

    /// `blitScaled` without its clipping: `src_rect` must lie in this
    /// surface and `dst_rect` in `dst`, or the program stops, in every
    /// build. Each side is at most 65535 pixels, or SDL fails. Nothing is
    /// drawn when either rectangle is empty. `.linear` treats a color key as
    /// it does there.
    pub fn blitUncheckedScaled(self: *Surface, src_rect: Rect, dst: *Surface, dst_rect: Rect, mode: ScaleMode) Error!void {
        expectInside(src_rect, self);
        expectInside(dst_rect, dst);
        // SDL divides by the destination's size (UPSTREAM.md).
        if (rect.empty(src_rect) or rect.empty(dst_rect)) return;
        const copy = if (self.scalesPast(src_rect, mode)) try self.copyToScale() else try self.blitCopy();
        defer if (copy) |made| made.destroy();
        const src = copy orelse self;
        return err.ok(c.surface.SDL_BlitSurfaceUncheckedScaled(src.toRaw(), &src_rect, dst.toRaw(), &dst_rect, @backingInt(mode)));
    }

    /// Copies `src_rect` of this surface to fill `dst_rect` of `dst` (each
    /// the whole surface for null), scaled by `mode`, with no blending, no
    /// color key and no clip rectangle: a raw pixel copy between surfaces of
    /// one format.
    ///
    /// An empty rectangle draws nothing. Fails for one outside its surface,
    /// and for a `dst_rect` that is not the whole of a planar YUV surface. In a
    /// packed one (`.yuy2`, `.uyvy`, `.yvyu`), where two pixels share their
    /// color, it starts at an even `x` and is an even width or ends at the
    /// right edge, or this fails.
    pub fn stretch(self: *Surface, src_rect: ?Rect, dst: *Surface, dst_rect: ?Rect, mode: ScaleMode) Error!void {
        const src_ptr: ?*const Rect = if (src_rect) |*r| r else null;
        const dst_ptr: ?*const Rect = if (dst_rect) |*r| r else null;
        // SDL reads a pixel of a source that has none (UPSTREAM.md).
        if (rect.empty(src_rect orelse self.whole()) or rect.empty(dst_rect orelse dst.whole())) return;
        if (dst_rect) |r| if (dst.getFormat().isFourcc() and !holdsPicture(r, dst)) {
            err.setError("Invalid destination blit rectangle", .{});
            return error.SdlFailed;
        };
        // Of two formats, SDL scales a converted copy of its own.
        const in_place = self.getFormat() == dst.getFormat();
        const copy = if (in_place and self.scalesPast(src_rect orelse self.whole(), mode)) try self.copyToScale() else null;
        defer if (copy) |made| made.destroy();
        const src = copy orelse self;
        return err.ok(c.surface.SDL_StretchSurface(src.toRaw(), src_ptr, dst.toRaw(), dst_ptr, @backingInt(mode)));
    }

    /// Repeats `src_rect` of this surface (the whole of it for null) across
    /// `dst_rect` of `dst` (the whole of it for null), blending as `blit`
    /// does. A tile keeps its size unless `options` scales it, and a scaled one
    /// is drawn as `blitUncheckedScaled` draws: `.linear`, the default, draws the
    /// pixels of a color key. A surface without width or height draws nothing.
    /// Fails for a negative scale.
    pub fn blitTiled(self: *Surface, src_rect: ?Rect, dst: *Surface, dst_rect: ?Rect, options: TileOptions) Error!void {
        // SDL divides by the size of the tile (UPSTREAM.md).
        if (self.getWidth() == 0 or self.getHeight() == 0) return;
        const src_ptr: ?*const Rect = if (src_rect) |*r| r else null;
        const dst_ptr: ?*const Rect = if (dst_rect) |*r| r else null;
        const copy: ?*Surface = if (try self.tilesWithinPixel(src_rect, dst, dst_rect, options))
            try self.copyToBlit()
        else if (try self.tilesPast(src_rect, dst, dst_rect, options))
            try self.copyToScale()
        else
            try self.blitCopy();
        defer if (copy) |made| made.destroy();
        const src = copy orelse self;
        if (options.scale == 1) return err.ok(c.surface.SDL_BlitSurfaceTiled(src.toRaw(), src_ptr, dst.toRaw(), dst_ptr));
        return err.ok(c.surface.SDL_BlitSurfaceTiledWithScale(src.toRaw(), src_ptr, options.scale, @backingInt(options.mode), dst.toRaw(), dst_ptr));
    }

    /// Whether `blitTiled` ends in a tile cut to less than one pixel of this
    /// surface, in a format that SDL converts tile by tile: it would convert no
    /// pixels, and then read them (UPSTREAM.md).
    fn tilesWithinPixel(self: *Surface, src_rect: ?Rect, dst: *Surface, dst_rect: ?Rect, options: TileOptions) Error!bool {
        const format = self.getFormat();
        // SDL scales a format of 4 bytes as it is, and converts one of fewer than 8 bits whole.
        const by_tile = format.bitsPerPixel() >= 8 and (format.bytesPerPixel() != 4 or format == .argb2101010);
        if (options.scale == 1 or options.mode != .linear or !by_tile) return false;
        const tile = rect.getIntersection(src_rect orelse self.whole(), self.whole()) orelse return false;
        const area = rect.getIntersection(dst_rect orelse dst.whole(), try dst.getClipRect()) orelse return false;
        for ([_]?f32{ restOfTile(area.w, tile.w, options.scale), restOfTile(area.h, tile.h, options.scale) }) |rest| {
            if (rest) |shown| if (shown < 1) return true;
        }
        return false;
    }

    /// `scalesPast` for the tiles `blitTiled` draws, of which the last in a row
    /// may show a single pixel's width.
    fn tilesPast(self: *Surface, src_rect: ?Rect, dst: *Surface, dst_rect: ?Rect, options: TileOptions) Error!bool {
        if (options.scale == 1) return false;
        const tile = rect.getIntersection(src_rect orelse self.whole(), self.whole()) orelse return false;
        if (self.scalesPast(tile, options.mode)) return true;
        if (!self.scalesPast(.{ .x = tile.x, .y = tile.y, .w = 1, .h = tile.h }, options.mode)) return false;
        const area = rect.getIntersection(dst_rect orelse dst.whole(), try dst.getClipRect()) orelse return false;
        const shown = restOfTile(area.w, tile.w, options.scale) orelse return false;
        return shown >= 1 and shown < 2;
    }

    /// `scalesPast` for the columns `blit9Grid` cuts `src_rect` into, in rows
    /// anywhere in the surface.
    fn gridPast(self: *Surface, src_rect: ?Rect, grid: NineGrid) bool {
        const part = src_rect orelse self.whole();
        // SDL adds these up in an `int`, unchecked.
        const columns = [_]struct { c_int, c_int }{
            .{ part.x, grid.left },
            .{ part.x +% grid.left, part.w -% grid.left -% grid.right },
            .{ part.x +% part.w -% grid.right, grid.right },
        };
        for (columns) |column| {
            const x, const w = column;
            if (self.scalesPast(.{ .x = x, .y = 0, .w = w, .h = self.getHeight() }, grid.mode)) return true;
        }
        return false;
    }

    /// Draws `src_rect` of this surface (the whole of it for null) into
    /// `dst_rect` of `dst` (the whole of it for null) as a nine-grid: the
    /// corners `grid` cuts off keep their size, times its scale, the edges
    /// stretch along their length, and the middle stretches both ways. Each
    /// part is drawn as `blitScaled` draws, so the scaled ones draw the pixels
    /// of a color key where `grid.mode` is `.linear`, the default.
    pub fn blit9Grid(self: *Surface, src_rect: ?Rect, dst: *Surface, dst_rect: ?Rect, grid: NineGrid) Error!void {
        const src_ptr: ?*const Rect = if (src_rect) |*r| r else null;
        const dst_ptr: ?*const Rect = if (dst_rect) |*r| r else null;
        const copy = if (self.gridPast(src_rect, grid)) try self.copyToScale() else try self.blitCopy();
        defer if (copy) |made| made.destroy();
        const src = copy orelse self;
        // A corner that is not scaled would encode the surface, and a part that is
        // scaled then find no pixels, as in blitScaled.
        const encodes = src.hasRle();
        // RLE that was turned off leaves the encoding until the next lock.
        try src.decode();
        if (encodes) try src.setRle(false);
        defer if (encodes) src.setRle(true) catch aegis.assert.never("SDL takes back the encoding it had");
        return err.ok(c.surface.SDL_BlitSurface9Grid(src.toRaw(), src_ptr, grid.left, grid.right, grid.top, grid.bottom, grid.scale, @backingInt(grid.mode), dst.toRaw(), dst_ptr));
    }

    /// The pixel value of an opaque color in the surface's format, through
    /// its palette when it has one, as `pixels.mapRgb` finds it.
    pub fn mapRgb(self: *Surface, r: u8, g: u8, b: u8) u32 {
        return c.surface.SDL_MapSurfaceRGB(self.toRaw(), r, g, b);
    }

    /// The pixel value of a color in the surface's format, as
    /// `pixels.mapRgba` finds it.
    pub fn mapRgba(self: *Surface, r: u8, g: u8, b: u8, a: u8) u32 {
        return c.surface.SDL_MapSurfaceRGBA(self.toRaw(), r, g, b, a);
    }

    /// The color of the pixel at `x`, `y`. Slow: for a single pixel, not an
    /// image. Fails for a point outside the surface.
    pub fn readPixel(self: *Surface, x: c_int, y: c_int) Error!Color {
        var color: Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
        try err.ok(c.surface.SDL_ReadSurfacePixel(self.toRaw(), x, y, &color.r, &color.g, &color.b, &color.a));
        return color;
    }

    /// The color of the pixel at `x`, `y` in floats, nominally 0 to 1, as
    /// `readPixel` reads it.
    pub fn readPixelFloat(self: *Surface, x: c_int, y: c_int) Error!FColor {
        var color: FColor = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
        try err.ok(c.surface.SDL_ReadSurfacePixelFloat(self.toRaw(), x, y, &color.r, &color.g, &color.b, &color.a));
        return color;
    }

    /// Sets the pixel at `x`, `y` to `color`. Slow: for a single pixel, not
    /// an image. Fails for a point outside the surface.
    pub fn writePixel(self: *Surface, x: c_int, y: c_int, color: Color) Error!void {
        return err.ok(c.surface.SDL_WriteSurfacePixel(self.toRaw(), x, y, color.r, color.g, color.b, color.a));
    }

    /// Sets the pixel at `x`, `y` to `color` in floats, as `writePixel`
    /// does.
    pub fn writePixelFloat(self: *Surface, x: c_int, y: c_int, color: FColor) Error!void {
        return err.ok(c.surface.SDL_WriteSurfacePixelFloat(self.toRaw(), x, y, color.r, color.g, color.b, color.a));
    }
};

/// The bytes SDL reads or writes for an image of `width` by `height` pixels
/// in `format`, `pitch` bytes from one row to the next: `height * pitch`,
/// plus the chroma planes of a planar YUV format, laid out as SDL lays
/// them. For `pixels.Format.mjpg`, whose data is compressed, SDL takes the
/// byte count as the pitch. 0 when a size or the pitch is not positive.
pub fn imageLen(format: PixelFormat, width: c_int, height: c_int, pitch: c_int) usize {
    if (width <= 0 or height <= 0 or pitch <= 0) return 0;
    const w = aegis.int.cast(u64, width) catch aegis.assert.never("width is positive");
    const h = aegis.int.cast(u64, height) catch aegis.assert.never("height is positive");
    const p = aegis.int.cast(u64, pitch) catch aegis.assert.never("pitch is positive");
    const rows = h * p;
    const chroma_rows = (h + 1) / 2;
    // SDL_yuv.c GetYUVPlanes: each plane's pitch and rows.
    const total = switch (format) {
        .yv12, .iyuv => rows + 2 * ((p + 1) / 2) * chroma_rows,
        .nv12, .nv21 => rows + 2 * ((p + 1) / 2) * chroma_rows,
        .p010 => rows + @max(((p + 1) / 2) * 2, ((w + 1) / 2) * 2 * 2) * chroma_rows,
        .mjpg => p,
        else => rows,
    };
    return aegis.int.cast(usize, total) catch std.math.maxInt(usize);
}

/// An image in memory, as `convertPixels` and `premultiplyAlpha` take one:
/// its bytes, its format and its pitch. `Bytes` is `[]const u8` for the one
/// read and `[]u8` for the one written.
pub fn Image(comptime Bytes: type) type {
    return struct {
        /// The pixels.
        bytes: Bytes,
        /// Their format.
        format: PixelFormat,
        /// The bytes from one row to the next.
        pitch: c_int,
    };
}

/// What `convertPixels` takes beside the two images.
pub const ConvertPixelsOptions = struct {
    /// The source's colorspace. `.unknown` is its format's default.
    src_colorspace: Colorspace = .unknown,
    /// The destination's colorspace. `.unknown` is its format's default,
    /// which SDL refuses for `.p010`: it is `.hdr10`, an RGB one. Name
    /// `.bt2020_full`.
    dst_colorspace: Colorspace = .unknown,
    /// The source's HDR properties (`SDL_PROP_SURFACE_*`), or null.
    src_props: ?Properties = null,
    /// The destination's HDR properties, or null.
    dst_props: ?Properties = null,
};

/// Converts an image of `width` by `height` pixels from `src` to `dst`, each
/// in its own format. SDL reads `src` and writes `dst` in place, allocating
/// only for the conversions it cannot do in one pass.
///
/// `src` and `dst` must each hold the image, `imageLen` bytes of it, or the
/// program stops, in every build. So it does for a negative size or pitch,
/// and for a pitch shorter than a row. An image without width or height is
/// converted at once: SDL is not called. Fails for a format SDL cannot convert
/// between, and a pitch of 0, and with `error.TooLong` for an image of 2 GiB
/// or more, whose bytes SDL counts in an `int`.
pub fn convertPixels(width: c_int, height: c_int, src: Image([]const u8), dst: Image([]u8), options: ConvertPixelsOptions) (Error || err.TooLong)!void {
    try expectImage(src.bytes.len, src.format, width, height, src.pitch);
    try expectImage(dst.bytes.len, dst.format, width, height, dst.pitch);
    // SDL's loops over YUV rows take a size of 0 as 2^32.
    if (width == 0 or height == 0) return;
    return err.ok(c.surface.SDL_ConvertPixelsAndColorspace(
        width,
        height,
        @backingInt(src.format),
        @backingInt(options.src_colorspace),
        rawProps(options.src_props),
        src.bytes.ptr,
        src.pitch,
        @backingInt(dst.format),
        @backingInt(options.dst_colorspace),
        rawProps(options.dst_props),
        dst.bytes.ptr,
        dst.pitch,
    ));
}

/// Premultiplies the color of an image of `width` by `height` pixels by its
/// alpha, from `src` to `dst`, as `Surface.premultiplyAlpha` does. `src` and
/// `dst` may be the same bytes. Each must hold the image as `convertPixels`
/// says, or the program stops, in every build, and it fails as that does.
/// `linear` does it in linear
/// light, else in sRGB.
pub fn premultiplyAlpha(width: c_int, height: c_int, src: Image([]const u8), dst: Image([]u8), linear: bool) (Error || err.TooLong)!void {
    try expectImage(src.bytes.len, src.format, width, height, src.pitch);
    try expectImage(dst.bytes.len, dst.format, width, height, dst.pitch);
    // SDL's loops over YUV rows take a size of 0 as 2^32.
    if (width == 0 or height == 0) return;
    return err.ok(c.surface.SDL_PremultiplyAlpha(width, height, @backingInt(src.format), src.bytes.ptr, src.pitch, @backingInt(dst.format), dst.bytes.ptr, dst.pitch, linear));
}

/// The colorspace SDL gives an image of `format` that names none. SDL keeps
/// it to itself (SDL_GetDefaultColorspaceForFormat, src/video/SDL_pixels.c).
fn defaultColorspace(format: PixelFormat) Colorspace {
    if (format.isFourcc()) return switch (format) {
        .mjpg => .srgb,
        .p010 => .hdr10,
        else => .yuv_default,
    };
    if (format.isFloat()) return .srgb_linear;
    if (format.is10Bit()) return .hdr10;
    return .rgb_default;
}

/// A properties ID as SDL takes it: 0 for none.
fn rawProps(props: ?Properties) c.properties.SDL_PropertiesID {
    return if (props) |p| @backingInt(p) else 0;
}

/// Stops the program, in every build, unless `len` bytes hold the image.
fn expectHolds(len: usize, format: PixelFormat, width: c_int, height: c_int, pitch: c_int) void {
    aegis.assert.invariant(len >= imageLen(format, width, height, pitch), "zplatform.surface: a pixel buffer is shorter than the image it is given for (imageLen)");
}

/// Checks an image of the caller's that SDL converts by hand: stops the
/// program, in every build, unless `len` bytes hold it and its shape is one
/// SDL reads right, and fails for one whose bytes SDL's `int` cannot count.
/// SDL multiplies height and pitch in one, and rounds the pitch up first
/// (SDL_surface.c:2419, SDL_yuv.c:243, :1314), and gives a copy of a YUV
/// image's pixels, 4 bytes each, a pitch in one (SDL_yuv.c:653, :1199).
fn expectImage(len: usize, format: PixelFormat, width: c_int, height: c_int, pitch: c_int) err.TooLong!void {
    expectShape(format, width, height, pitch);
    expectHolds(len, format, width, height, pitch);
    const max = std.math.maxInt(c_int);
    if (format.isFourcc() and width > max / 4) return error.TooLong;
    // Compressed data has its length for a pitch, and no rows.
    if (format == .mjpg) return;
    if (@as(i64, height) * pitch >= max) return error.TooLong;
}

/// Stops the program, in every build, unless the image has a size and a
/// pitch that `imageLen` measures: SDL trusts both for the caller's own
/// pixels. It copies `height * pitch` bytes, negative or not, and reads a
/// whole row of the last one, however short the pitch (SDL_surface.c,
/// SDL_ConvertPixelsAndColorspace). A pitch of 0 is SDL's to refuse.
fn expectShape(format: PixelFormat, width: c_int, height: c_int, pitch: c_int) void {
    const whole = width >= 0 and height >= 0 and pitch >= 0;
    const rows_fit = whole and (pitch == 0 or width == 0 or height == 0 or pitch >= rowLen(format, width));
    aegis.assert.invariant(rows_fit, "zplatform.surface: an image was given a negative size or pitch, or a pitch shorter than its rows");
}

/// The bytes of one row of `width` pixels, of the first plane for a planar
/// format. 0 for a format whose rows have no fixed length.
fn rowLen(format: PixelFormat, width: c_int) i64 {
    const w: i64 = width;
    return switch (format) {
        .yv12, .iyuv, .nv12, .nv21 => w,
        .p010 => 2 * w,
        .yuy2, .uyvy, .yvyu => @divFloor(w + 1, 2) * 4,
        else => if (format.isFourcc())
            0
        else if (format.bytesPerPixel() != 0)
            w * format.bytesPerPixel()
        else
            @divFloor(w * format.bitsPerPixel() + 7, 8),
    };
}

/// How many of their pixels the rest shows that tiles of `tile` pixels, drawn
/// at `scale` along `length`, leave, counted as SDL counts it
/// (SDL_BlitSurfaceTiledWithScale, src/video/SDL_surface.c). Null for no rest.
fn restOfTile(length: c_int, tile: c_int, scale: f32) ?f32 {
    const pixels_wide: f32 = @floatFromInt(tile);
    const drawn = std.math.lossyCast(c_int, @round(pixels_wide * scale));
    if (drawn <= 0) return null;
    const rest: f32 = @floatFromInt(@rem(length, drawn));
    return if (rest > 0) rest / scale else null;
}

/// Whether `r` lies in `surface`.
fn inside(r: Rect, surface: *Surface) bool {
    return r.x >= 0 and r.y >= 0 and r.w >= 0 and r.h >= 0 and
        r.w <= surface.getWidth() - r.x and r.h <= surface.getHeight() - r.y;
}

/// Whether a picture of `r`'s size, converted to the YUV format of `surface`
/// and written from `r`'s corner on, is what `r` shows. SDL checks no
/// rectangle there (UPSTREAM.md).
fn holdsPicture(r: Rect, surface: *Surface) bool {
    if (!inside(r, surface)) return false;
    if (r.w == surface.getWidth() and r.h == surface.getHeight()) return true;
    // A packed row is written two pixels at a time.
    const pairs = @rem(r.x, 2) == 0 and (@rem(r.w, 2) == 0 or r.x + r.w == surface.getWidth());
    return isRows(surface.getFormat()) and pairs;
}

/// Whether an image in `format` is rows of pixels alone, one pitch after the
/// other, and not planes or compressed data.
fn isRows(format: PixelFormat) bool {
    return switch (format) {
        .yuy2, .uyvy, .yvyu => true,
        else => !format.isFourcc(),
    };
}

/// Stops the program, in every build, unless `r` lies in `surface`.
fn expectInside(r: Rect, surface: *Surface) void {
    aegis.assert.invariant(inside(r, surface), "zplatform.surface: an unchecked blit was given a rectangle outside its surface");
}
