//! What SDL is given in place of a surface whose pixels it reads without
//! locking it. Not part of the API.
//!
//! An RLE-encoded surface has put its pixels away, and SDL's cursors and window
//! icons read them all the same (UPSTREAM.md). SDL may also keep the surface
//! and read it again later, when another blit has encoded it anew, so that
//! decoding it first is not enough: SDL gets a copy that is never encoded.

const err = @import("../error.zig");
const Surface = @import("../surface.zig").Surface;

const Error = err.Error;

/// A copy of `surface` and its alternate images, none of them with RLE on, or
/// null when none of them has it on: SDL may then read them as they are. The
/// caller destroys the copy, and SDL keeps a reference of its own to what it
/// goes on reading. `surface` keeps its pixels, its RLE and its images.
///
/// The copy has the properties of `surface`, a cursor's hot spot among them, and
/// an alternate image without RLE is shared. Nothing is allocated for a surface
/// without RLE or alternate images; listing the images takes one allocation.
pub fn copyOf(surface: *Surface) Error!?*Surface {
    if (!surface.hasAlternateImages()) return if (encodes(surface)) try plain(surface) else null;
    const images = try surface.getImages();
    defer images.deinit();
    for (images.items) |image| {
        if (encodes(image)) break;
    } else return null;

    const copy = try plain(surface);
    errdefer copy.destroy();
    copy.removeAlternateImages();
    for (images.items[1..]) |image| {
        if (encodes(image)) {
            const decoded = try plain(image);
            defer decoded.destroy();
            try copy.addAlternateImage(decoded);
        } else try copy.addAlternateImage(image);
    }
    return copy;
}

/// Whether `surface` is encoded, or the next blit from it may encode it. RLE
/// that was turned off leaves the encoding until then.
fn encodes(surface: *Surface) bool {
    return surface.hasRle() or (surface.mustLock() and !surface.getFlags().locked);
}

/// A copy with RLE off, in ARGB8888: the format SDL reads without locking, and
/// converts any other to.
fn plain(surface: *Surface) Error!*Surface {
    const copy = if (surface.getFormat() == .argb8888) try surface.duplicate() else try surface.convert(.argb8888, .{});
    errdefer copy.destroy();
    try copy.setRle(false);
    return copy;
}
