//! Text from one encoding to another (`SDL_stdinc.h`'s iconv).
//!
//!     // A whole string, bad input dropped or replaced.
//!     const name = try iconv.string("UTF-8", "ISO-8859-1", bytes);
//!     defer name.deinit();
//!
//!     // Piece by piece, with every problem reported.
//!     var converter = try iconv.open("UTF-8", "UTF-16LE");
//!     defer converter.close();
//!     const progress = try converter.convert(input, &output);
//!
//! **Two implementations.** On Linux this is the C library's iconv, and on
//! macOS and Windows SDL's own. They differ:
//!
//! | | SDL's own (macOS, Windows) | the C library's (Linux) |
//! |---|---|---|
//! | encodings | ASCII, ISO-8859-1, UTF-8, UTF-16, UTF-32, UCS-2 and UCS-4 (with `LE` and `BE`), `WCHAR_T` | the library's: many more. glibc loads all but a few from files on the system, UTF-16 and ISO-8859-1 among them |
//! | bytes that are no text in the source encoding | U+FFFD in their place, or `?` for ASCII and ISO-8859-1; never `Stop.eilseq`. From ASCII, the top bit is dropped | `Stop.eilseq` |
//! | a character the target encoding lacks | U+FFFD or `?` | `Stop.eilseq` with glibc, `*` with musl |
//!
//! SDL's own drops the character after half a UTF-16 pair along with it: the
//! two become one U+FFFD. It reads U+FFFE and U+FFFF in UTF-8 as invalid,
//! though they are not. It does not check UTF-32, UCS-2 or UCS-4 input for
//! surrogates: one there becomes three bytes that are not valid UTF-8.
//!
//! To convert between UTF-8 and UTF-16 the same way everywhere, with invalid
//! text an error, use `std.unicode`.
//!
//! **Name the byte order.** Give `UTF-16LE` or `UTF-16BE`, not `UTF-16`.
//! SDL's own converter writes a byte-order mark for `UTF-16` and `UTF-32`,
//! loses it when the output has no room for the character after it
//! (UPSTREAM.md), and writes it as one integer, so the output must be aligned
//! to it. Reading them, it looks for the mark anywhere in the first
//! input, keeps it in the text, and takes the machine's order without one.
//! The C library's follow rules of their own.
//!
//! SDL sets no message for an encoding it does not know, so `lastError` does
//! not say why; when its own memory runs out it does.
//!
//! Any thread may call `open`, `string` and `wideString`; `open` states an
//! exception for an empty name. A `Converter` holds state: threads may take
//! turns with it, but not use it at once.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const err = @import("error.zig");
const ownership = @import("ownership.zig");

const Error = err.Error;

/// Opens a converter to the encoding `to` from the encoding `from`. Letter
/// case does not count. Free it with `Converter.close`.
///
/// Fails when either name is unknown, without a message, or memory runs out.
///
/// Better not to give an empty name. It is the locale's encoding, which each
/// implementation finds in its own way. SDL's own takes the first of `LC_ALL`,
/// `LC_CTYPE`, `LC_MESSAGES` and `LANG` that is set in its copy of the
/// environment: ASCII when none is, or when it is empty or `C`, else what
/// follows the `.` in it, and without a `.` the whole of it, so `en_US` or
/// `POSIX` is an unknown encoding and this fails. Reading them can also be the
/// first use of SDL's copy, which takes no lock: call `zplatform.init` or
/// `environment.get` before threads that do this. `string` takes an empty
/// name as UTF-8 instead.
pub fn open(to: [:0]const u8, from: [:0]const u8) Error!Converter {
    const handle = c.stdinc.SDL_iconv_open(to.ptr, from.ptr) orelse return error.SdlFailed;
    // SDL's failure is the pointer -1.
    if (@intFromPtr(handle) == c.stdinc.SDL_ICONV_ERROR) return error.SdlFailed;
    return .fromRaw(handle);
}

/// Why a conversion stopped before the end of its input. The names are the
/// C library's error codes, as in SDL's constants.
pub const Stop = enum(usize) {
    /// The output is full. Convert the rest of the input into a new one.
    e2big = c.stdinc.SDL_ICONV_E2BIG,
    /// The input continues with bytes that are no text in the source
    /// encoding or, with glibc, a character the target lacks. To go on, skip
    /// it: one unit of the source encoding, which is 2 bytes for UTF-16.
    /// Linux only.
    eilseq = c.stdinc.SDL_ICONV_EILSEQ,
    /// The input ends inside a character. Convert its last bytes again with
    /// the input that follows them.
    einval = c.stdinc.SDL_ICONV_EINVAL,

    /// SDL's type for the result, of which these are three values.
    pub const Raw = usize;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_ICONV_";
    /// SDL's constant with the prefix and no field here: `convert` returns
    /// it as `error.SdlFailed`.
    pub const raw_omitted = .{"SDL_ICONV_ERROR"};
};

/// How far a conversion got.
pub const Progress = struct {
    /// Bytes of the input converted: go on from there.
    read: usize,
    /// Bytes of the output written.
    written: usize,
    /// Why it stopped, or null when it converted the whole input.
    stop: ?Stop,
};

/// A conversion between two encodings, with the state it keeps from one
/// piece of the input to the next: the byte order it learned, whether it
/// wrote a byte-order mark, and the shift state of encodings that have one.
///
/// `close` takes the converter by pointer to mark it closed: every use of it
/// after that stops the program, in every build. The mark is this value's: a
/// copy made before `close` does not have it, so keep one `Converter` and
/// pass a pointer to it.
pub const Converter = struct {
    /// SDL's converter, or null once `close` has run.
    handle: ?*c.stdinc.SDL_iconv_data_t,

    /// The converter SDL's pointer stands for. It must not be SDL's failure,
    /// which is the pointer -1.
    pub fn fromRaw(raw: *c.stdinc.SDL_iconv_data_t) Converter {
        return .{ .handle = raw };
    }

    /// SDL's pointer for the converter.
    pub fn toRaw(self: Converter) *c.stdinc.SDL_iconv_data_t {
        return self.handle orelse aegis.assert.never("zplatform.iconv: a Converter was used after its close");
    }

    /// Converts `input` into `output` until the input ends, the output is
    /// full or the input has a problem, and says how far it got. A character
    /// is written whole or not at all. An empty input converts nothing and
    /// is no stop, whatever the output's length.
    ///
    /// Fails for a reason other than the three of `Stop`, which neither
    /// implementation gives for an open converter; how far it got is then
    /// unknown.
    ///
    /// SDL allocates nothing here. The C library's may.
    pub fn convert(self: *Converter, input: []const u8, output: []u8) Error!Progress {
        const handle = self.toRaw();
        // SDL's own reports a full output for an empty one, even with no
        // input to convert.
        if (input.len == 0) return .{ .read = 0, .written = 0, .stop = null };
        var in: ?[*]const u8 = input.ptr;
        var in_left: usize = input.len;
        var out: ?[*]u8 = output.ptr;
        var out_left: usize = output.len;
        const result = c.stdinc.SDL_iconv(handle, &in, &in_left, &out, &out_left);
        if (result == c.stdinc.SDL_ICONV_ERROR) return error.SdlFailed;
        return .{
            .read = input.len - in_left,
            .written = output.len - out_left,
            .stop = std.enums.fromInt(Stop, result),
        };
    }

    /// Ends the text: writes what the target encoding needs to return to its
    /// first state (ISO-2022-JP's last escape sequence), and puts the
    /// converter in its first state for another text. Call it after the last
    /// piece when the target has such a state. `Stop.e2big` when `output`
    /// has no room for it: call it again with more.
    ///
    /// SDL's own has no such encoding, and there this does nothing: the
    /// converter keeps the byte order it learned. Open a new one for a text
    /// in `UTF-16` or `UTF-32` that may have another.
    pub fn reset(self: *Converter, output: []u8) Error!Progress {
        const handle = self.toRaw();
        var out: ?[*]u8 = output.ptr;
        var out_left: usize = output.len;
        const result = c.stdinc.SDL_iconv(handle, null, null, &out, &out_left);
        if (result == c.stdinc.SDL_ICONV_ERROR) return error.SdlFailed;
        return .{
            .read = 0,
            .written = output.len - out_left,
            .stop = std.enums.fromInt(Stop, result),
        };
    }

    /// Frees the converter, and makes `handle` null.
    pub fn close(self: *Converter) void {
        // SDL's result is a failure only for a converter that is not open.
        _ = c.stdinc.SDL_iconv_close(self.toRaw());
        self.handle = null;
    }
};

/// `input`, text in the encoding `from`, as text in the encoding `to`, in
/// memory that is the caller's: free it with `deinit`. An empty name is
/// UTF-8.
///
/// `to` must be an encoding whose text has no zero byte, as UTF-8 and
/// ISO-8859-1. For UTF-16 and UTF-32 use `wideString`. SDL does not say how
/// long the text is, so it ends at its first zero byte, and a zero in
/// `input` cuts it short.
///
/// **It succeeds on bad input.** Text SDL cannot convert is dropped or
/// replaced (the file's table), and an incomplete character at the end is
/// dropped. On Linux SDL goes on one byte after a problem, so in UTF-16 or
/// UTF-32 input everything after one is misread (UPSTREAM.md). To know of a
/// problem, use a `Converter`.
///
/// **It does not end a text in a stateful encoding.** SDL never writes what
/// returns the encoding to its first state, so with glibc a text in
/// ISO-2022-JP that ends in Japanese lacks its last escape sequence, and
/// ASCII put after it is read as Japanese. For such an encoding use a
/// `Converter`, and `reset` at the end.
///
/// Fails when either name is unknown, without a message, or memory runs out.
pub fn string(to: [:0]const u8, from: [:0]const u8, input: []const u8) Error!ownership.OwnedString {
    const data = try err.nonNull(c.stdinc.SDL_iconv_string(to.ptr, from.ptr, input.ptr, input.len));
    return .adopt(ownership.terminatedText(u8, data));
}

/// `input`, text in the encoding `from`, as UTF-16 (`Unit` is `u16`) or
/// UTF-32 (`u32`) in the machine's byte order, without a byte-order mark of
/// its own. An empty name is UTF-8. Otherwise as `string`: the caller's to
/// free, ended by the first zero, and a success on bad input.
pub fn wideString(comptime Unit: type, from: [:0]const u8, input: []const u8) Error!ownership.Owned([:0]const Unit) {
    const little = builtin.target.cpu.arch.endian() == .little;
    const to = switch (Unit) {
        u16 => if (little) "UTF-16LE" else "UTF-16BE",
        u32 => if (little) "UTF-32LE" else "UTF-32BE",
        else => @compileError("wideString makes UTF-16 (u16) or UTF-32 (u32), not " ++ @typeName(Unit)),
    };
    const data = try err.nonNull(c.stdinc.SDL_iconv_string(to, from.ptr, input.ptr, input.len));
    return .adopt(ownership.terminatedText(Unit, data));
}
