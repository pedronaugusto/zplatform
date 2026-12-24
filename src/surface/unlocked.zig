//! What SDL is given in place of a surface whose pixels it reads without
//! locking it. Not part of the API.
//!
//! An RLE-encoded surface has put its pixels away, and SDL's cursors and window
//! icons read them all the same (UPSTREAM.md). SDL may also keep the surface
//! and read it again later, when another blit has encoded it anew, so that
//! decoding it first is not enough: SDL gets a copy that is never encoded. An
//! alternate image over the caller's memory is kept in the same way, past the
//! life of that memory, and is copied too.

const err = @import("../error.zig");
const Surface = @import("../surface.zig").Surface;

const Error = err.Error;

/// A copy of `surface` and its alternate images, none of them with RLE on and
/// no such image over the caller's memory, or null when that is so of them
/// already: SDL may then read them as they are. The caller destroys the copy,
/// and SDL keeps a reference of its own to what it goes on reading. `surface` keeps its pixels, its RLE and its images.
///
/// The copy has the properties of `surface`, a cursor's hot spot among them, and
/// any other alternate image is shared. Nothing is allocated for a surface
/// without RLE or alternate images; listing the images takes one allocation.
pub fn copyOf(surface: *Surface) Error!?*Surface {
    if (!surface.hasAlternateImages()) return if (encodes(surface)) try plain(surface) else null;
    const images = try surface.getImages();
    defer images.deinit();
    const shared = for (images.items[1..]) |image| {
        if (!outlives(image)) break false;
    } else true;
    if (shared and !encodes(surface)) return null;

    const copy = try plain(surface);
    errdefer copy.destroy();
    copy.removeAlternateImages();
    for (images.items[1..]) |image| {
        if (outlives(image)) {
            try copy.addAlternateImage(image);
        } else {
            const own = try plain(image);
            defer own.destroy();
            try copy.addAlternateImage(own);
        }
    }
    return copy;
}

/// Whether SDL may go on reading the alternate image `image` as it is, by the
/// reference it keeps: no blit encodes it, and its pixels are its own.
fn outlives(image: *Surface) bool {
    return !encodes(image) and !image.getFlags().preallocated;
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
