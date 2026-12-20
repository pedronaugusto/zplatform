//! SDL's version: the one zplatform was built against and the one running
//! (`SDL_version.h`).
//!
//! They can differ: SDL's dynamic API lets `SDL3_DYNAMIC_API` put another
//! SDL in place at run time.

const std = @import("std");
const c = @import("c.zig");
const ownership = @import("ownership.zig");

/// The SDL version zplatform's raw layer declares: 3.4.22.
pub const compiled: std.SemanticVersion = .{
    .major = c.version.SDL_MAJOR_VERSION,
    .minor = c.version.SDL_MINOR_VERSION,
    .patch = c.version.SDL_MICRO_VERSION,
};

/// The version of the SDL running, which may be a newer SDL put in place
/// through the dynamic API.
pub fn get() std.SemanticVersion {
    return decode(c.version.SDL_GetVersion());
}

/// The source revision of the SDL running, such as a git hash, or an empty
/// string when it has none. The string is SDL's and lives as long as the
/// program.
pub fn getRevision() [:0]const u8 {
    return ownership.borrowed(c.version.SDL_GetRevision()) orelse "";
}

/// SDL's version number (`SDL_VERSIONNUM`) as major, minor and patch.
pub fn decode(number: c_int) std.SemanticVersion {
    return .{
        .major = digits(c.version.SDL_VERSIONNUM_MAJOR(number)),
        .minor = digits(c.version.SDL_VERSIONNUM_MINOR(number)),
        .patch = digits(c.version.SDL_VERSIONNUM_MICRO(number)),
    };
}

/// One part of a version number. SDL's are never negative.
fn digits(part: c_int) usize {
    return std.math.cast(usize, part) orelse 0;
}
