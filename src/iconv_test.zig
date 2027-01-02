//! Conversions between encodings. Linux uses the C library's iconv and the
//! other hosts SDL's own, so a test says which of the two it expects where
//! they differ.

const std = @import("std");
const builtin = @import("builtin");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");
const iconv = @import("iconv.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualSlices = std.testing.expectEqualSlices;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

/// Whether SDL converts with the C library's iconv here. Android has one from
/// API level 28 on.
const system = builtin.target.os.tag == .linux and
    (!builtin.target.abi.isAndroid() or builtin.target.os.version_range.linux.android >= 28);

const Progress = iconv.Progress;

test "string converts a whole text, and frees its converter" {
    try headless.requireSeam();
    const before = headless.counts().live;
    {
        const text = try iconv.string("UTF-8", "ISO-8859-1", "caf\xe9 \xa3");
        defer text.deinit();
        try expectEqualStrings("caf\u{e9} \u{a3}", text.items);
        try expectEqual(before + 1, headless.counts().live);
    }
    try expectEqual(before, headless.counts().live);
}

test "string grows its memory for a text longer than its input" {
    try headless.setUp();
    const input: [300]u8 = @splat(0xe9);
    const text = try iconv.string("UTF-8", "ISO-8859-1", &input);
    defer text.deinit();
    try expectEqual(2 * input.len, text.items.len);
    for (0..input.len) |i| try expectEqualStrings("\u{e9}", text.items[2 * i ..][0..2]);
}

test "string takes an empty name as UTF-8, and an empty input as an empty text" {
    try headless.setUp();
    const same = try iconv.string("", "", "\u{20ac}");
    defer same.deinit();
    try expectEqualStrings("\u{20ac}", same.items);
    const none = try iconv.string("UTF-8", "UTF-8", "");
    defer none.deinit();
    try expectEqual(@as(usize, 0), none.items.len);
}

test "string drops an incomplete character at the end, and ends at a zero" {
    try headless.setUp();
    const cut = try iconv.string("UTF-8", "UTF-8", "ab\xe2\x82");
    defer cut.deinit();
    try expectEqualStrings("ab", cut.items);
    const zero = try iconv.string("UTF-8", "UTF-8", "ab\x00cd");
    defer zero.deinit();
    try expectEqualStrings("ab", zero.items);
}

test "wideString makes UTF-16 and UTF-32 in the machine's byte order" {
    try headless.setUp();
    const utf16 = try iconv.wideString(u16, "UTF-8", "a\u{20ac}\u{1f600}");
    defer utf16.deinit();
    try expectEqualSlices(u16, &.{ 'a', 0x20ac, 0xd83d, 0xde00 }, utf16.items);
    try expectEqual(@as(u16, 0), utf16.items[utf16.items.len]);
    const utf32 = try iconv.wideString(u32, "UTF-8", "a\u{20ac}\u{1f600}");
    defer utf32.deinit();
    try expectEqualSlices(u32, &.{ 'a', 0x20ac, 0x1f600 }, utf32.items);
    try expectEqual(@as(u32, 0), utf32.items[utf32.items.len]);
}

test "an unknown encoding is refused by name, on either side" {
    try headless.setUp();
    const unknown = "zplatform-no-such-encoding";
    try expectError(error.SdlFailed, iconv.open(unknown, "UTF-8"));
    try expectError(error.SdlFailed, iconv.open("UTF-8", unknown));
    try expectError(error.SdlFailed, iconv.string(unknown, "UTF-8", "a"));
    try expectError(error.SdlFailed, iconv.wideString(u16, unknown, "a"));
}

test "a full output stops at a whole character, and the rest converts into another" {
    try headless.setUp();
    var converter = try iconv.open("UTF-16LE", "UTF-8");
    defer converter.close();
    const input = "\u{20ac}a";
    var output: [3]u8 = undefined;
    const first = try converter.convert(input, &output);
    try expectEqual(Progress{ .read = 3, .written = 2, .stop = .e2big }, first);
    try expectEqualSlices(u8, "\xac\x20", output[0..first.written]);
    const second = try converter.convert(input[first.read..], &output);
    try expectEqual(Progress{ .read = 1, .written = 2, .stop = null }, second);
    try expectEqualSlices(u8, "a\x00", output[0..second.written]);
}

test "an input that ends inside a character stops before it, and goes on with the rest" {
    try headless.setUp();
    var converter = try iconv.open("UTF-16LE", "UTF-8");
    defer converter.close();
    const input = "a\u{20ac}";
    var output: [8]u8 = undefined;
    const first = try converter.convert(input[0 .. input.len - 1], &output);
    try expectEqual(Progress{ .read = 1, .written = 2, .stop = .einval }, first);
    const second = try converter.convert(input[first.read..], &output);
    try expectEqual(Progress{ .read = 3, .written = 2, .stop = null }, second);
    try expectEqualSlices(u8, "\xac\x20", output[0..second.written]);
}

test "bytes that are no text stop the C library's iconv, and SDL's own replaces them" {
    try headless.setUp();
    var converter = try iconv.open("UTF-16LE", "UTF-8");
    defer converter.close();
    var output: [8]u8 = undefined;
    const progress = try converter.convert("a\xffb", &output);
    if (system) {
        try expectEqual(Progress{ .read = 1, .written = 2, .stop = .eilseq }, progress);
        try expectEqualSlices(u8, "a\x00", output[0..progress.written]);
    } else {
        try expectEqual(Progress{ .read = 3, .written = 6, .stop = null }, progress);
        try expectEqualSlices(u8, "a\x00\xfd\xffb\x00", output[0..progress.written]);
    }
}

test "an empty input is no stop, even into an empty output, and an empty output is" {
    try headless.setUp();
    var converter = try iconv.open("UTF-8", "ISO-8859-1");
    defer converter.close();
    try expectEqual(Progress{ .read = 0, .written = 0, .stop = null }, try converter.convert("", &.{}));
    try expectEqual(Progress{ .read = 0, .written = 0, .stop = .e2big }, try converter.convert("a", &.{}));
}

test "reset ends a text, and the converter takes another" {
    try headless.setUp();
    var converter = try iconv.open("UTF-8", "ISO-8859-1");
    defer converter.close();
    var output: [8]u8 = undefined;
    // UTF-8 has no state to end, so nothing is written.
    try expectEqual(Progress{ .read = 0, .written = 0, .stop = null }, try converter.reset(&output));
    const progress = try converter.convert("\xe9", &output);
    try expectEqualStrings("\u{e9}", output[0..progress.written]);
}

test "reset writes the escape sequence that ends an ISO-2022-JP text" {
    try headless.setUp();
    // SDL's own does not have the encoding.
    if (!system) return error.SkipZigTest;
    var converter = iconv.open("ISO-2022-JP", "UTF-8") catch return error.SkipZigTest;
    defer converter.close();
    var output: [16]u8 = undefined;
    const text = try converter.convert("\u{3042}", &output);
    // musl ends each converted piece itself, glibc at the reset.
    const end = try converter.reset(output[text.written..]);
    try expectEqual(@as(?iconv.Stop, null), end.stop);
    try expectEqualSlices(u8, "\x1b$B$\"\x1b(B", output[0 .. text.written + end.written]);
}

test "close frees the converter and marks it" {
    try headless.requireSeam();
    const before = headless.counts().live;
    var converter = try iconv.open("UTF-8", "UTF-16LE");
    // The C library's comes from its own malloc, SDL's own from SDL's.
    try expectEqual(before + @intFromBool(!system), headless.counts().live);
    converter.close();
    try expectEqual(before, headless.counts().live);
    try expect(converter.handle == null);
}

const Loop = struct {
    converter: iconv.Converter,
    output: [64]u8 = undefined,

    pub fn run(self: *Loop) !void {
        const progress = try self.converter.convert("caf\xe9", &self.output);
        try expectEqualStrings("caf\u{e9}", self.output[0..progress.written]);
    }
};

test "convert asks SDL for no memory" {
    try headless.requireSeam();
    var loop: Loop = .{ .converter = try iconv.open("UTF-8", "ISO-8859-1") };
    defer loop.converter.close();
    try allocation.expectNone(&loop);
}
