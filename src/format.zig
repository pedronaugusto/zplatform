//! Text for SDL's printf-style functions, formatted by Zig into a buffer on
//! the caller's stack. SDL then takes it as one `%s` argument, so no Zig
//! format string reaches C's printf.

const std = @import("std");
const aegis = @import("aegis");

/// What ends a text cut short: three ASCII dots.
pub const cut_marker = "...";

/// `args` formatted by `fmt` into `buffer`, with a terminating 0. Nothing is
/// allocated.
///
/// Text longer than `buffer.len - 1` bytes is cut short: it keeps as many
/// whole UTF-8 sequences as fit with `cut_marker` after them, and ends with
/// the marker. A 0 byte inside the text ends it early for SDL.
pub fn bounded(buffer: []u8, comptime fmt: []const u8, args: anytype) [:0]const u8 {
    aegis.assert.invariant(buffer.len > cut_marker.len, "a buffer for SDL's text holds at least the cut marker and the terminating 0");
    const room = buffer.len - 1;
    var writer: std.Io.Writer = .fixed(buffer[0..room]);
    writer.print(fmt, args) catch |failure| switch (failure) {
        // The fixed writer fails only when the text does not fit.
        error.WriteFailed => return cut(buffer, writer.end),
    };
    buffer[writer.end] = 0;
    return buffer[0..writer.end :0];
}

/// `buffer`, whose first `written` bytes hold the start of a text too long
/// for it, cut short and marked.
fn cut(buffer: []u8, written: usize) [:0]const u8 {
    var len = @min(written, buffer.len - 1 - cut_marker.len);
    // Drop a last UTF-8 sequence the cut left incomplete: find where it
    // starts, and keep it only when all its bytes are inside the text.
    var start = len;
    while (start > 0 and buffer[start - 1] & 0xC0 == 0x80) start -= 1;
    if (start > 0) {
        const lead = start - 1;
        const sequence = std.unicode.utf8ByteSequenceLength(buffer[lead]) catch 1;
        if (lead + sequence > len) len = lead;
    }
    @memcpy(buffer[len..][0..cut_marker.len], cut_marker);
    len += cut_marker.len;
    buffer[len] = 0;
    return buffer[0..len :0];
}
