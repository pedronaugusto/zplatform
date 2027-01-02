//! What a program over an SDL of its own gets from `add` in `build.zig`. This
//! one's SDL is `commonSdl`'s with one of SDL's files and one of a port's
//! (`given_sdl.c`), handed in as the owner of a port hands in a whole one. It
//! exits 0 when both answer through zplatform, and fails naming the one that
//! did not.
const std = @import("std");
const c = @import("zplatform").c;

pub fn main() !void {
    // SDL's own file: the check value of CRC-32.
    const text = "123456789";
    if (c.stdinc.SDL_crc32(0, text, text.len) != 0xcbf43926) return error.SdlFileNotCompiled;
    // The port's: what its build script gave as the tree's revision.
    const revision = c.version.SDL_GetRevision() orelse return error.NoRevision;
    if (!std.mem.eql(u8, std.mem.span(revision), "a port's")) return error.RevisionNotGiven;
    if (c.version.SDL_GetVersion() != c.version.SDL_VERSION) return error.UnexpectedSdlVersion;
}
