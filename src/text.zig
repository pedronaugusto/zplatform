//! Text: UTF-8 read a code point at a time, comparison and search without
//! regard to case, copies into fixed buffers, and numbers read from the
//! start of a text (`SDL_stdinc.h`'s string functions).
//!
//! Only what Zig's std does not do is here. For the rest use std: `std.mem`
//! for length, search, order and tokens, `std.fmt.printInt` for an integer
//! in any base,
//! `std.mem.Allocator.dupeSentinel` and `printSentinel` for a new string.
//! The ledger (`ci/ledger.zon`) names the replacement of each SDL function.
//!
//! **A 0 byte ends a text**, as in C, also inside a slice: what follows it
//! is not read. The exceptions are `stepBack`, which starts at the slice's
//! end and stops at the last 0, and `copy`, `copyWide`, `print` and the
//! scanners, to which a 0 is a character like any other.
//!
//! **Invalid UTF-8.** A byte that is not UTF-8 reads as U+FFFD. The case
//! functions make one exception: SDL compares a sequence that encodes a
//! value above U+10FFFF by that value. They also refuse, with
//! `error.CutSequence`, a text that SDL could read past the end of: one of
//! its last 3 bytes starts a longer sequence than is left, and no 0 comes
//! before it.
//!
//! **Threads and memory.** Any thread may call any function here, and none
//! allocates. `print` also runs the `format` methods of its arguments.
//!
//!     var rest: []const u8 = line;
//!     while (text.step(rest)) |read| : (rest = rest[read.len..]) {
//!         draw(read.orReplacement());
//!     }

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const format = @import("format.zig");
const hid = @import("hid.zig");

/// C's `wchar_t` on the target: `u16` (UTF-16) on Windows, and elsewhere 32
/// bits (UTF-32), `u32` on ARM and `i32` on x86. `hid.WideChar` is the same
/// type.
pub const WideChar = hid.WideChar;

//=============================================================================
// UTF-8, one code point at a time
//=============================================================================

/// One step through a UTF-8 text.
pub const Step = struct {
    /// The code point, or null where the bytes are not UTF-8.
    codepoint: ?u21,
    /// The bytes it takes. Without a code point that is 1, or 4 for a
    /// sequence that encodes a value above U+10FFFF.
    len: usize,

    /// The code point, or U+FFFD, the replacement character, for none.
    pub fn orReplacement(self: Step) u21 {
        return self.codepoint orelse std.unicode.replacement_character;
    }
};

/// The first code point of `text`, or null when `text` is empty or starts
/// with a 0.
///
/// `SDL_StepUTF8` returns U+FFFD both for that character and for a byte
/// that is not UTF-8, and returns values above U+10FFFF, which its header
/// rules out. Here all but the character itself are null.
pub fn step(text: []const u8) ?Step {
    var at: ?[*]const u8 = text.ptr;
    var left = text.len;
    const read = c.stdinc.SDL_StepUTF8(&at, &left);
    if (read == 0) return null;
    const len = text.len - left;
    // U+FFFD itself takes 3 bytes, and a byte that is not UTF-8 takes 1.
    const valid = read <= 0x10FFFF and (read != std.unicode.replacement_character or len == 3);
    return .{ .codepoint = if (valid) @intCast(read) else null, .len = len };
}

/// The last code point of `text`, or null when `text` is empty or ends with
/// a 0: in a text without a 0, the step `step` would take last. To go on,
/// drop `len` bytes from the end. A 0 further back is not seen until the
/// steps reach it.
///
/// `SDL_StepBackUTF8` goes back over a sequence and every stray
/// continuation byte after it at once, and does not report them. Here each
/// is a step.
pub fn stepBack(text: []const u8) ?Step {
    // No sequence is longer than 4 bytes. SDL would go back over every stray
    // byte there is, at each step.
    const end = text[text.len -| 4..];
    var at: ?[*]const u8 = end[end.len..].ptr;
    _ = c.stdinc.SDL_StepBackUTF8(end.ptr, &at);
    const rest = end[@intFromPtr(at) - @intFromPtr(end.ptr) ..];
    // SDL stopped at the last byte that does not continue a sequence. The
    // sequence there reaches the end, or the last byte belongs to none.
    const stray: Step = .{ .codepoint = null, .len = 1 };
    const last = step(rest) orelse return if (rest.len > 1) stray else null;
    return if (last.len == rest.len) last else stray;
}

/// The number of code points in `text` up to its end or a 0: how many steps
/// `step` takes. It is not the number of characters a reader sees, since
/// one may be made of several code points.
pub fn count(text: []const u8) usize {
    return c.stdinc.SDL_utf8strnlen(text.ptr, text.len);
}

/// Writes `codepoint` as UTF-8 into `buffer` and returns the 1 to 4 bytes
/// written, with no terminating 0. A value that is no Unicode scalar value
/// (a surrogate, or above U+10FFFF) is written as U+FFFD, where
/// `std.unicode.utf8Encode` fails.
pub fn encode(codepoint: u32, buffer: *[4]u8) []u8 {
    _ = c.stdinc.SDL_UCS4ToUTF8(codepoint, buffer);
    const len = std.unicode.utf8ByteSequenceLength(buffer[0]) catch
        aegis.assert.never("SDL_UCS4ToUTF8 writes one valid UTF-8 sequence");
    return buffer[0..len];
}

/// The length of `text` without a sequence that its end cuts short: up to
/// the first of the last 3 bytes that starts a longer sequence than is left.
fn wholeLen(text: []const u8) usize {
    for (text.len -| 3..text.len) |start| {
        // glint-ignore: Z026 -- a byte that starts no sequence is not cut short; the next one may start one
        const len = std.unicode.utf8ByteSequenceLength(text[start]) catch continue;
        if (start + len > text.len) return start;
    }
    return text.len;
}

//=============================================================================
// Without regard to case
//=============================================================================

/// Orders two UTF-8 texts without regard to case, by their code points
/// after Unicode's full case folding (`SDL_strcasecmp`): "Straße" equals
/// "STRASSE". The locale has no part in it, so the Turkish dotless "ı" does
/// not equal "I". A letter with an accent does not equal the letter and a
/// combining accent.
///
/// `error.CutSequence` when the end of either cuts a sequence, as the top of
/// this file says. `std.ascii.orderIgnoreCase` folds ASCII letters alone.
pub fn orderIgnoreCase(a: [:0]const u8, b: [:0]const u8) error{CutSequence}!std.math.Order {
    try refuseCut(a);
    try refuseCut(b);
    return std.math.order(c.stdinc.SDL_strcasecmp(a.ptr, b.ptr), 0);
}

/// Whether two UTF-8 texts are equal without regard to case, as
/// `orderIgnoreCase` compares them.
pub fn eqlIgnoreCase(a: [:0]const u8, b: [:0]const u8) error{CutSequence}!bool {
    return (try orderIgnoreCase(a, b)) == .eq;
}

/// Whether the UTF-8 `text` starts with `prefix` without regard to case
/// (`SDL_strncasecmp`).
///
/// SDL compares the same number of bytes of both, so it misses a prefix
/// that case makes shorter or longer: "STRAẞE" does not start with
/// "strasse", since "ẞ" is a byte longer than "ss".
///
/// A character of `text` that this number of bytes cuts reads as U+FFFD, so
/// a prefix that is not UTF-8 may match part of one: "€" starts with "\xFF".
///
/// `error.CutSequence` when the end of `text` cuts a sequence and `prefix`
/// is long enough to reach past it.
pub fn startsWithIgnoreCase(text: [:0]const u8, prefix: []const u8) error{CutSequence}!bool {
    const wanted = std.mem.sliceTo(prefix, 0);
    // SDL reads no more of `text` than `wanted` is long.
    if (wanted.len > text.len + 1) try refuseCut(text);
    return c.stdinc.SDL_strncasecmp(text.ptr, wanted.ptr, wanted.len) == 0;
}

/// Where `needle` first is in the UTF-8 `haystack` without regard to case
/// (`SDL_strcasestr`), or null. The match is as many bytes long as
/// `needle`, or goes to the end of `haystack`, or to a 0 in it, when fewer
/// are left. An empty `needle` is found at 0.
///
/// It misses what `startsWithIgnoreCase` misses: "strasse" is not found in
/// "Die STRAẞE". A `needle` that is not UTF-8 may match part of a character
/// here too, so do not cut `haystack` at such a match's end.
///
/// `error.CutSequence` when the end of `haystack` cuts a sequence.
pub fn findIgnoreCase(haystack: [:0]const u8, needle: [:0]const u8) error{CutSequence}!?usize {
    try refuseCut(haystack);
    const found = c.stdinc.SDL_strcasestr(haystack.ptr, needle.ptr) orelse return null;
    return @intFromPtr(found) - @intFromPtr(haystack.ptr);
}

/// `orderIgnoreCase` for C's wide characters (`SDL_wcscasecmp`). SDL reads
/// none of these past its end, so none is refused.
pub fn orderIgnoreCaseWide(a: [:0]const WideChar, b: [:0]const WideChar) std.math.Order {
    return std.math.order(c.stdinc.SDL_wcscasecmp(a.ptr, b.ptr), 0);
}

/// SDL reads 3 bytes at an E0 to EF and 4 at an F0 to F7 before it looks at
/// any of them for the terminating 0. It stops at a 0 before the sequence
/// the end cuts, and what follows does not matter: from a byte before that
/// 0, 4 bytes reach the terminating 0 at most. Only a text whose end fails
/// is searched for one.
fn refuseCut(text: [:0]const u8) error{CutSequence}!void {
    const whole = wholeLen(text);
    if (whole == text.len) return;
    if (std.mem.findScalar(u8, text[0..whole], 0) == null) return error.CutSequence;
}

//=============================================================================
// Fixed buffers
//=============================================================================

/// What `copy`, `copyWide`, `print` and `toWide` wrote.
pub fn Copied(comptime Unit: type) type {
    return struct {
        /// The text, at the start of the buffer, with a terminating 0 after it.
        text: [:0]Unit,
        /// Whether the text was too long, and is only the start of it.
        cut: bool,
    };
}

/// Copies `source` into `buffer` and ends it with a 0. A `source` longer
/// than `buffer.len - 1` bytes is cut, never inside a UTF-8 sequence, and
/// `cut` says so.
///
/// `buffer` holds at least the terminating 0: an empty one stops the
/// program, in every build. The two must not overlap. To append, copy into
/// what is left after the first text:
///
///     const name = text.copy(&buffer, first).text;
///     const both = text.copy(buffer[name.len..], second);
pub fn copy(buffer: []u8, source: []const u8) Copied(u8) {
    const room = roomIn(buffer.len);
    const cut = source.len > room;
    const len = if (cut) wholeLen(source[0..room]) else source.len;
    @memcpy(buffer[0..len], source[0..len]);
    buffer[len] = 0;
    return .{ .text = buffer[0..len :0], .cut = cut };
}

/// Formats `args` by `fmt` into `buffer`, as `std.fmt` does, and ends the
/// text with a 0: in place of `SDL_snprintf`. A text longer than
/// `buffer.len - 1` bytes is cut, never inside a UTF-8 sequence, and ends
/// with "..." for whoever reads it. `cut` says so to the program, since a
/// whole text may end with "..." too.
///
/// `buffer` has room for the "..." and the terminating 0: one of fewer than
/// 4 bytes stops the program, in every build. `args` must not point into
/// it. `std.fmt.count` gives the length of the whole text, and
/// `std.mem.printSentinel` fails instead of cutting. A text that ends with
/// "..." is formatted a second time, to tell whether it was cut.
pub fn print(buffer: []u8, comptime fmt: []const u8, args: anytype) Copied(u8) {
    const len = format.bounded(buffer, fmt, args).len;
    const text = buffer[0..len :0];
    const cut = std.mem.endsWith(u8, text, format.cut_marker) and std.fmt.count(fmt, args) >= buffer.len;
    return .{ .text = text, .cut = cut };
}

/// `copy` for C's wide characters, never cut inside a surrogate pair.
pub fn copyWide(buffer: []WideChar, source: []const WideChar) Copied(WideChar) {
    const room = roomIn(buffer.len);
    const cut = source.len > room;
    var len = @min(source.len, room);
    if (WideChar == u16 and cut and len > 0 and std.unicode.utf16IsHighSurrogate(source[len - 1])) len -= 1;
    @memcpy(buffer[0..len], source[0..len]);
    buffer[len] = 0;
    return .{ .text = buffer[0..len :0], .cut = cut };
}

/// Converts the UTF-8 `text` to C's wide characters in `buffer` and ends it
/// with a 0, for a function that takes a `wchar_t` string, such as
/// `hid.open`. Bytes that are not UTF-8 become U+FFFD. A 0 in `text` ends
/// it, which is not a cut. A text that needs
/// more than `buffer.len - 1` units is cut between two code points, and
/// `cut` says so. An empty `buffer` stops the program, in every build.
/// `hid.wideToUtf8` converts the other way.
pub fn toWide(buffer: []WideChar, text: []const u8) Copied(WideChar) {
    const room = roomIn(buffer.len);
    var len: usize = 0;
    var rest = text;
    const cut = while (step(rest)) |read| : (rest = rest[read.len..]) {
        const codepoint = read.orReplacement();
        if (WideChar == u16 and codepoint > 0xFFFF) {
            if (room - len < 2) break true;
            const offset = codepoint - 0x10000;
            buffer[len] = @intCast(0xD800 + (offset >> 10));
            buffer[len + 1] = @intCast(0xDC00 + (offset & 0x3FF));
            len += 2;
        } else {
            if (len == room) break true;
            buffer[len] = @intCast(codepoint);
            len += 1;
        }
    } else false;
    buffer[len] = 0;
    return .{ .text = buffer[0..len :0], .cut = cut };
}

/// The units a buffer of `len` has beside its terminating 0.
fn roomIn(len: usize) usize {
    aegis.assert.invariant(len > 0, "zplatform.text: a buffer was given no room for the terminating 0");
    return len - 1;
}

//=============================================================================
// Numbers at the start of a text
//=============================================================================

/// A number read from the start of a text, and where it ended.
pub fn Scanned(comptime T: type) type {
    return struct {
        /// The number.
        value: T,
        /// How much of the text was read, the white space before the number
        /// included: the rest is `text[len..]`.
        len: usize,
    };
}

/// Why an integer could not be read.
pub const ScanError = error{
    /// The text does not start with a number.
    NoNumber,
    /// It starts with one that the type asked for cannot hold: too large,
    /// too small, or negative for an unsigned type.
    Overflow,
};

/// Reads an integer from the start of `text`, as `strtol` does: white space
/// is skipped, a "+" or "-" may follow, and the first character that is no
/// digit ends it. `base` is 2 to 36, and 16 also takes a "0x" before the
/// digits. `base` 0 is 16 after "0x", 8 after another leading "0", and else
/// 10. Any other base stops the program, in every build.
///
///     const width = try text.scanInt(u32, "1280x720", 10);
///     // width.value is 1280, and width.len is 4: "x720" is left
///
/// `strtol` returns 0 for no number, and the nearest value for one out of
/// range; this fails. It then does not say where a number out of range ends,
/// which `strtol` does: to go on after one, skip its digits. For a text that is one number and nothing else, use
/// `std.fmt.parseInt`.
pub fn scanInt(comptime T: type, text: []const u8, base: u8) ScanError!Scanned(T) {
    aegis.assert.invariant(base == 0 or (base >= 2 and base <= 36), "zplatform.text: a number's base is 0, or 2 to 36");
    var index = spaceLen(text);
    const negative = std.mem.startsWith(u8, text[index..], "-");
    index += @intFromBool(negative or std.mem.startsWith(u8, text[index..], "+"));

    const rest = text[index..];
    // Without a digit after "0x" the number is the "0".
    const hex = (base == 0 or base == 16) and rest.len > 2 and
        std.ascii.startsWithIgnoreCase(rest, "0x") and std.ascii.isHex(rest[2]);
    const radix: u8 = if (base != 0) base else if (hex) 16 else if (std.mem.startsWith(u8, rest, "0")) 8 else 10;
    if (hex) index += 2;

    const first = index;
    while (index < text.len) : (index += 1) {
        // glint-ignore: Z026 -- the first byte that is no digit ends the number
        _ = std.fmt.charToDigit(text[index], radix) catch break;
    }
    if (index == first) return error.NoNumber;

    const Magnitude = @Int(.unsigned, @bitSizeOf(T));
    const magnitude = std.fmt.parseUnsigned(Magnitude, text[first..index], radix) catch |failure| switch (failure) {
        error.Overflow => return error.Overflow,
        error.InvalidCharacter => aegis.assert.never("zplatform.text: every character was a digit"),
    };
    const value = if (negative) std.math.cast(T, try std.math.negateCast(magnitude)) else std.math.cast(T, magnitude);
    return .{ .value = value orelse return error.Overflow, .len = index };
}

/// Reads a number from the start of `text` as `T`, a float type, as
/// `strtod` does: white space is skipped, and the first character that
/// cannot belong to the number ends it, so "1e" is 1 with the "e" left. It
/// takes a decimal ("-1.5e3", ".5"), a hexadecimal float ("0x1.8p1"),
/// "inf", "infinity" and "nan" in either case. Of C's "nan(...)" it takes
/// the "nan" and leaves the rest. A number too large for `T` is infinity,
/// and one too small is 0.
///
/// The point is always ".", where `strtod` takes the locale's and reads
/// "1.5" as 1 in a program that set a locale with a comma. For a text that
/// is one number and nothing else, use `std.fmt.parseFloat`.
pub fn scanFloat(comptime T: type, text: []const u8) error{NoNumber}!Scanned(T) {
    const start = spaceLen(text);
    const end = start + floatLen(text[start..]);
    if (end == start) return error.NoNumber;
    const value = std.fmt.parseFloat(T, text[start..end]) catch
        aegis.assert.never("zplatform.text: floatLen measured what std.fmt.parseFloat does not take");
    return .{ .value = value, .len = end };
}

/// The bytes at the start of `text` that are a float, with its sign.
fn floatLen(text: []const u8) usize {
    const sign = @intFromBool(std.mem.startsWith(u8, text, "-") or std.mem.startsWith(u8, text, "+"));
    const unsigned = text[sign..];
    for ([_][]const u8{ "infinity", "inf", "nan" }) |word| {
        if (std.ascii.startsWithIgnoreCase(unsigned, word)) return sign + word.len;
    }
    const decimal = "0123456789";
    const hex = std.ascii.startsWithIgnoreCase(unsigned, "0x");
    const digits: []const u8 = if (hex) decimal ++ "abcdefABCDEF" else decimal;
    const first: usize = if (hex) sign + @as(usize, 2) else sign;

    var end = skip(text, first, digits);
    const whole = end - first;
    if (end < text.len and text[end] == '.') end = skip(text, end + 1, digits);
    // No digit, before a point or after it. After "0x" the number is the "0".
    if (whole == 0 and end - first < 2) return if (hex) first - 1 else 0;

    if (end + 1 < text.len and std.ascii.toLower(text[end]) == @as(u8, if (hex) 'p' else 'e')) {
        const exponent = end + 1 + @intFromBool(text[end + 1] == '-' or text[end + 1] == '+');
        const stop = skip(text, exponent, decimal);
        if (stop > exponent) end = stop;
    }
    return end;
}

/// The first index from `start` whose character is not in `set`, or the end.
fn skip(text: []const u8, start: usize, set: []const u8) usize {
    return std.mem.findNonePos(u8, text, start, set) orelse text.len;
}

/// The bytes of C's white space at the start of `text`.
fn spaceLen(text: []const u8) usize {
    return skip(text, 0, &std.ascii.whitespace);
}
