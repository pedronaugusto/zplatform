//! What `filesystem` and `storage` share to walk a directory: the adapter
//! that carries a Zig error out of SDL's enumeration callback, the check
//! SDL's case-insensitive glob needs, and the comparison a copy needs.
//!
//! Not in the API by this name: `filesystem` re-exports `EnumerationResult`,
//! `FoldError` and `EnumerateError`, which are defined here so that the two
//! files do not import each other.

const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const err = @import("error.zig");

/// What an enumeration's `entry` tells SDL to do next, as SDL's
/// `SDL_EnumerationResult`.
pub const EnumerationResult = enum(c.filesystem.SDL_EnumerationResult) {
    /// Go on to the next entry.
    @"continue" = c.filesystem.SDL_ENUM_CONTINUE,
    /// Stop: the enumeration succeeds.
    success = c.filesystem.SDL_ENUM_SUCCESS,
    /// Stop: the enumeration fails, with `error.SdlFailed`. SDL sets no
    /// message; `setError` may, before it is returned. Returning a Zig
    /// error says more.
    failure = c.filesystem.SDL_ENUM_FAILURE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.filesystem.SDL_EnumerationResult;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_ENUM_";
};

/// Why a case-insensitive glob is refused before SDL is asked: SDL would
/// match the wrong part of each path, or read past a string's end
/// (UPSTREAM.md).
pub const FoldError = error{
    /// Folding the case of the path changes its length in UTF-8, as it does
    /// for the Kelvin sign, a capital sharp s or a ligature.
    FoldChangesLength,
    /// The path is not valid UTF-8, or the pattern ends inside a UTF-8
    /// sequence.
    InvalidUtf8,
};

/// The type whose `entry` a context `Context` (a value, or a pointer to
/// one) is called through.
fn Child(comptime Context: type) type {
    return switch (@typeInfo(Context)) {
        .pointer => |pointer| pointer.child,
        else => Context,
    };
}

/// What `entry` of the context `Context` returns.
fn Returned(comptime Context: type) type {
    const name = @typeName(Child(Context));
    switch (@typeInfo(Child(Context))) {
        .@"struct", .@"union", .@"enum", .@"opaque" => {},
        else => @compileError(name ++ " has no methods; an enumeration's context is a value or pointer whose type has `pub fn entry`"),
    }
    if (!@hasDecl(Child(Context), "entry")) @compileError(name ++ " has no public method entry");
    return @typeInfo(@TypeOf(Child(Context).entry)).@"fn".return_type orelse
        @compileError(name ++ ".entry must not be generic");
}

/// The errors a walk with the context `Context` returns: SDL's, and those
/// `entry` returns.
pub fn EnumerateError(comptime Context: type) type {
    return switch (@typeInfo(Returned(Context))) {
        .error_union => |u| err.Error || u.error_set,
        else => err.Error,
    };
}

/// Whose directories a walk reads.
pub const Tree = enum {
    /// The system's: a `dirname` of "/" is the root of the disk.
    filesystem,
    /// A storage's. The root's `dirname` is "" from SDL's own backend and
    /// "/" from its Steam one (`SDL_steamstorage.c:118`); `entry` is always
    /// given "".
    storage,
};

/// One walk: the context, and the error its `entry` returned, which cannot
/// unwind through SDL's frames and so waits here until SDL returns. SDL
/// makes no further call after the `failure` it is given for it.
pub fn Walk(comptime Context: type, comptime tree: Tree) type {
    return struct {
        const Self = @This();

        context: Context,
        failure: ?EnumerateError(Context) = null,

        /// SDL's `SDL_EnumerateDirectoryCallback`. SDL passes both strings
        /// in every walk of its own.
        pub fn entry(self: *Self, dirname: ?[:0]const u8, fname: ?[:0]const u8) EnumerationResult {
            const given = dirname orelse "";
            const directory = if (tree == .storage and std.mem.eql(u8, given, "/")) "" else given;
            const result = self.context.entry(directory, fname orelse "");
            if (@typeInfo(@TypeOf(result)) == .error_union) {
                return result catch |e| {
                    self.failure = e;
                    return .failure;
                };
            } else return result;
        }

        /// The walk's outcome, from SDL's `returned`: the error `entry`
        /// returned, before SDL's own word for it.
        pub fn finish(self: *const Self, returned: bool) EnumerateError(Context)!void {
            if (self.failure) |failure| return failure;
            return err.ok(returned);
        }
    };
}

/// Refuses a `path` and `pattern` SDL's case-insensitive glob would misread.
///
/// SDL folds the case of each entry's full path, then skips the unfolded
/// path's length in it to reach the part the pattern is matched with
/// (`SDL_filesystem.c:331`): when folding `path` changes its length, that is
/// the wrong place, and when it shrinks it, possibly past the end. Changes
/// that cancel out do no harm, and pass.
///
/// Folding also steps over a string as if four bytes could always be read
/// (`SDL_string.c:262`), so one that ends inside a UTF-8 sequence is read up
/// to two bytes past its end. The names of the entries themselves are folded
/// too, and nothing before the walk can check those.
pub fn checkFolded(path: []const u8, pattern: []const u8) FoldError!void {
    if (endsInsideSequence(pattern)) return error.InvalidUtf8;
    const view = std.unicode.Utf8View.init(path) catch return error.InvalidUtf8;
    var it = view.iterator();
    var growth: isize = 0;
    while (it.nextCodepoint()) |codepoint| growth += foldGrowth(codepoint);
    if (growth != 0) return error.FoldChangesLength;
}

/// Whether SDL reads past the end of `text` as it steps over its last code
/// point: a lead byte of three bytes in the last place, or of four in the
/// last two (`SDL_string.c:224-241`). A lead byte is never the rest of
/// another sequence, so SDL steps on each one.
fn endsInsideSequence(text: []const u8) bool {
    if (text.len >= 1 and text[text.len - 1] >= 0xE0 and text[text.len - 1] <= 0xF7) return true;
    return text.len >= 2 and text[text.len - 2] >= 0xF0 and text[text.len - 2] <= 0xF7;
}

/// How many bytes longer the UTF-8 of what SDL folds `codepoint` to is than
/// its own; negative when it is shorter.
pub fn foldGrowth(codepoint: u21) i8 {
    if (codepoint < 0x80) return 0;
    for (length_changing) |range| {
        const first, const last, const growth = range;
        if (codepoint < first) return 0;
        if (codepoint <= last) return growth;
    }
    return 0;
}

/// Whether `a` and `b` are two spellings of one path that need no look at
/// the disk: equal part by part, whatever number of separators stands
/// between two parts or at the end, and any part `.` left out. A `..` is
/// compared as it stands, since what it names depends on links.
pub fn samePath(a: []const u8, b: []const u8, comptime tree: Tree) bool {
    const windows = tree == .filesystem and builtin.target.os.tag == .windows;
    const separators = if (windows) "/\\" else "/";
    // A storage's paths all start at its root. On the disk a separator in
    // front makes a path absolute, and on Windows two name a server.
    if (tree == .filesystem) {
        const most = if (windows) 2 else 1;
        if (@min(leading(a, separators), most) != @min(leading(b, separators), most)) return false;
    }
    var left = std.mem.tokenizeAny(u8, a, separators);
    var right = std.mem.tokenizeAny(u8, b, separators);
    while (nextPart(&left)) |part| {
        if (!std.mem.eql(u8, part, nextPart(&right) orelse return false)) return false;
    }
    return nextPart(&right) == null;
}

/// How many separators `path` starts with.
fn leading(path: []const u8, separators: []const u8) usize {
    return path.len - std.mem.trimStart(u8, path, separators).len;
}

/// The next part that is not `.`.
fn nextPart(parts: *std.mem.TokenIterator(u8, .any)) ?[]const u8 {
    while (parts.next()) |part| {
        if (!std.mem.eql(u8, part, ".")) return part;
    }
    return null;
}

/// Where `foldGrowth` is not 0, as ascending ranges of a first and last code
/// point and their growth: every mapping of SDL's table
/// (`src/stdlib/SDL_casefolding.h`) whose two sides differ in UTF-8 length,
/// 129 of its 1,504. A test compares it with what SDL's glob does with every
/// code point.
const length_changing = [_]struct { u21, u21, i8 }{
    .{ 0x0130, 0x0130, 1 },  .{ 0x0149, 0x0149, 1 },  .{ 0x017F, 0x017F, -1 }, .{ 0x01F0, 0x01F0, 1 },  .{ 0x023A, 0x023A, 1 },
    .{ 0x023E, 0x023E, 1 },  .{ 0x0390, 0x0390, 4 },  .{ 0x03B0, 0x03B0, 4 },  .{ 0x0587, 0x0587, 2 },  .{ 0x1C80, 0x1C87, -1 },
    .{ 0x1E9E, 0x1E9E, -1 }, .{ 0x1F50, 0x1F50, 1 },  .{ 0x1F52, 0x1F52, 3 },  .{ 0x1F54, 0x1F54, 3 },  .{ 0x1F56, 0x1F56, 3 },
    .{ 0x1F80, 0x1FAF, 2 },  .{ 0x1FB2, 0x1FB2, 2 },  .{ 0x1FB3, 0x1FB4, 1 },  .{ 0x1FB6, 0x1FB6, 1 },  .{ 0x1FB7, 0x1FB7, 3 },
    .{ 0x1FBC, 0x1FBC, 1 },  .{ 0x1FBE, 0x1FBE, -1 }, .{ 0x1FC2, 0x1FC2, 2 },  .{ 0x1FC3, 0x1FC4, 1 },  .{ 0x1FC6, 0x1FC6, 1 },
    .{ 0x1FC7, 0x1FC7, 3 },  .{ 0x1FCC, 0x1FCC, 1 },  .{ 0x1FD2, 0x1FD3, 3 },  .{ 0x1FD6, 0x1FD6, 1 },  .{ 0x1FD7, 0x1FD7, 3 },
    .{ 0x1FE2, 0x1FE3, 3 },  .{ 0x1FE4, 0x1FE4, 1 },  .{ 0x1FE6, 0x1FE6, 1 },  .{ 0x1FE7, 0x1FE7, 3 },  .{ 0x1FF2, 0x1FF2, 2 },
    .{ 0x1FF3, 0x1FF4, 1 },  .{ 0x1FF6, 0x1FF6, 1 },  .{ 0x1FF7, 0x1FF7, 3 },  .{ 0x1FFC, 0x1FFC, 1 },  .{ 0x2126, 0x2126, -1 },
    .{ 0x212A, 0x212A, -2 }, .{ 0x212B, 0x212B, -1 }, .{ 0x2C62, 0x2C62, -1 }, .{ 0x2C64, 0x2C64, -1 }, .{ 0x2C6D, 0x2C70, -1 },
    .{ 0x2C7E, 0x2C7F, -1 }, .{ 0xA78D, 0xA78D, -1 }, .{ 0xA7AA, 0xA7AE, -1 }, .{ 0xA7B0, 0xA7B2, -1 }, .{ 0xA7C5, 0xA7C5, -1 },
    .{ 0xFB00, 0xFB02, -1 }, .{ 0xFB05, 0xFB06, -1 }, .{ 0xFB13, 0xFB17, 1 },
};
