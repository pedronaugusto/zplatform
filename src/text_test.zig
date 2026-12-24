const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const text = @import("text.zig");
const headless = @import("testing/headless.zig");

const Order = std.math.Order;
const Step = text.Step;
const WideChar = text.WideChar;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualSlices = std.testing.expectEqualSlices;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

/// A step over one byte that is not UTF-8.
const stray: Step = .{ .codepoint = null, .len = 1 };

/// An ASCII string as the target's `wchar_t`s.
fn wideOf(comptime ascii: []const u8) [ascii.len:0]WideChar {
    var wide: [ascii.len:0]WideChar = undefined;
    for (ascii, 0..) |byte, index| wide[index] = byte;
    wide[ascii.len] = 0;
    return wide;
}

//=============================================================================
// UTF-8, one code point at a time
//=============================================================================

test "step tells U+FFFD from a byte that is not UTF-8" {
    try headless.setUp();
    try expectEqual(Step{ .codepoint = 0x20AC, .len = 3 }, text.step("€uro").?);
    try expectEqual(Step{ .codepoint = 0xFFFD, .len = 3 }, text.step("\u{FFFD}").?);
    try expectEqual(stray, text.step("\xFF").?);
    try expectEqual(0xFFFD, text.step("\xFF").?.orReplacement());
    // A slice that ends inside a sequence, whose last byte is after it.
    try expectEqual(stray, text.step("€"[0..2]).?);
}

test "a 0 or the end ends a text in both directions" {
    try headless.setUp();
    try expectEqual(null, text.step(""));
    try expectEqual(null, text.step("\x00a"));
    try expectEqual(null, text.stepBack(""));
    try expectEqual(null, text.stepBack("a\x00"));
    try expectEqual(stray, text.stepBack("\x00\x80").?);
    // Back from the slice's end, which `step` does not reach.
    try expectEqual(Step{ .codepoint = 'c', .len = 1 }, text.stepBack("ab\x00c").?);
    try expectEqual(2, text.count("ab\x00c"));
}

test "a sequence past U+10FFFF has no code point, though SDL returns one" {
    try headless.setUp();
    const past: []const u8 = "\xF4\x90\x80\x80";
    var at: ?[*]const u8 = past.ptr;
    var left = past.len;
    // When this fails, SDL was corrected: see UPSTREAM.md.
    try expectEqual(0x110000, c.stdinc.SDL_StepUTF8(&at, &left));
    const none: Step = .{ .codepoint = null, .len = 4 };
    try expectEqual(none, text.step(past).?);
    try expectEqual(none, text.stepBack(past).?);
    try expectEqual(1, text.count(past));
    try expectEqual(0x10FFFF, text.step("\u{10FFFF}").?.codepoint.?);
}

test "stepBack reports a stray byte that SDL steps over" {
    try headless.setUp();
    const string: []const u8 = "a\x80";
    var at: ?[*]const u8 = string.ptr + string.len;
    // When this fails, SDL was corrected: see UPSTREAM.md.
    try expectEqual('a', c.stdinc.SDL_StepBackUTF8(string.ptr, &at));
    try expectEqual(stray, text.stepBack(string).?);
    try expectEqual(Step{ .codepoint = 'a', .len = 1 }, text.stepBack(string[0..1]).?);
}

test "stepBack reads no further back than a sequence is long" {
    try headless.setUp();
    // Read to its start at every step, this would take minutes.
    const run = try std.testing.allocator.alloc(u8, 1 << 20);
    defer std.testing.allocator.free(run);
    @memset(run, 0x80);
    var left = run.len;
    while (text.stepBack(run[0..left])) |step| {
        try expectEqual(stray, step);
        left -= step.len;
    }
    try expectEqual(0, left);
}

test "a text steps back as it steps forward" {
    try headless.setUp();
    const alphabet = [_]u8{ 'a', 0x80, 0x90, 0xC3, 0xE2, 0xF0, 0xF4, 0xFF };
    for (0..8 * 8 * 8 * 8 * 8) |number| {
        var bytes: [5]u8 = undefined;
        var digits = number;
        for (&bytes) |*byte| {
            byte.* = alphabet[digits % alphabet.len];
            digits /= alphabet.len;
        }
        errdefer std.debug.print("the text is {x}\n", .{&bytes});

        var forward: [5]Step = undefined;
        var steps: usize = 0;
        var start: usize = 0;
        while (text.step(bytes[start..])) |step| : (steps += 1) {
            try expect(step.len >= 1 and steps < forward.len);
            forward[steps] = step;
            start += step.len;
        }
        try expectEqual(bytes.len, start);
        try expectEqual(steps, text.count(&bytes));

        var end: usize = bytes.len;
        while (text.stepBack(bytes[0..end])) |step| {
            try expect(steps > 0);
            steps -= 1;
            try expectEqual(forward[steps], step);
            end -= step.len;
        }
        try expectEqual(0, end);
    }
}

test "encode writes each length, and U+FFFD for what is no scalar value" {
    try headless.setUp();
    var buffer: [4]u8 = undefined;
    try expectEqualSlices(u8, &.{0}, text.encode(0, &buffer));
    try expectEqualStrings("é", text.encode(0xE9, &buffer));
    try expectEqualStrings("€", text.encode(0x20AC, &buffer));
    try expectEqualStrings("\u{10FFFF}", text.encode(0x10FFFF, &buffer));
    for ([_]u32{ 0xD800, 0xDFFF, 0x110000, std.math.maxInt(u32) }) |bad| {
        try expectEqualStrings("\u{FFFD}", text.encode(bad, &buffer));
    }
}

//=============================================================================
// Without regard to case
//=============================================================================

test "case folds as Unicode's does, where ASCII's does not" {
    try headless.setUp();
    try expect(try text.eqlIgnoreCase("Straße", "STRASSE"));
    try expect(try text.eqlIgnoreCase("ΣΑΣ", "σας"));
    try expect(!std.ascii.eqlIgnoreCase("ΣΑΣ", "σας"));
    try expect(!try text.eqlIgnoreCase("I", "ı"));
    try expectEqual(Order.lt, try text.orderIgnoreCase("a", "B"));
    try expectEqual(Order.gt, try text.orderIgnoreCase("É", "e"));
    try expectEqual(Order.gt, try text.orderIgnoreCase("ab", "A"));
    // A 0 ends a text, also inside its slice.
    try expectEqual(Order.eq, try text.orderIgnoreCase("a\x00b", "A\x00c"));
}

test "a text whose end SDL would read past is refused" {
    try headless.setUp();
    // The fourth does not end inside a sequence, but SDL reads 4 bytes at
    // its F0, and it has 3 with the 0.
    for ([_][:0]const u8{ "a\xC3", "a\xE2", "a\xE2\x82", "a\xF0b", "a\xF0", "a\xF0\x9F", "a\xF0\x9F\x98" }) |cut| {
        errdefer std.debug.print("the text is {x}\n", .{cut});
        try expectError(error.CutSequence, text.orderIgnoreCase(cut, "b"));
        try expectError(error.CutSequence, text.orderIgnoreCase("b", cut));
        try expectError(error.CutSequence, text.eqlIgnoreCase("b", cut));
        try expectError(error.CutSequence, text.startsWithIgnoreCase(cut, "abcdefgh"));
        // SDL reads one byte for this one.
        try expect(try text.startsWithIgnoreCase(cut, "A"));
        try expectError(error.CutSequence, text.findIgnoreCase(cut, "a"));
    }
    // Bytes that are not UTF-8, but start nothing that the end cuts.
    for ([_][:0]const u8{ "\xFF", "\x80\x80\x80", "\xE2\x82b", "\xF8" }) |invalid| {
        errdefer std.debug.print("the text is {x}\n", .{invalid});
        try expect(try text.eqlIgnoreCase(invalid, invalid));
    }
    try expect(try text.eqlIgnoreCase("\xFF", "\u{FFFD}"));
}

test "SDL's bounded searches give a place in a text that may have no 0" {
    try headless.setUp();
    // The result is in the haystack, whose type does not promise a 0 either.
    comptime std.debug.assert(@TypeOf(c.stdinc.SDL_strnstr("", "", 0)) == ?[*]u8);
    comptime std.debug.assert(@TypeOf(c.stdinc.SDL_wcsnstr(null, null, 0)) == ?[*]std.c.wchar_t);
    const haystack = [_]u8{ 'h', 'e', 'l', 'l', 'o' };
    const found = c.stdinc.SDL_strnstr(&haystack, "lo", haystack.len).?;
    try expectEqualStrings("lo", found[0..2]);
}

test "a text that a 0 ends is not refused for what follows" {
    try headless.setUp();
    // As a buffer that held a longer text before.
    for ([_][:0]const u8{ "abc\x00\xC3", "abc\x00\xE2", "abc\x00\xF0\x9F\x98", "abc\x00\xF0b" }) |stale| {
        errdefer std.debug.print("the text is {x}\n", .{stale});
        try expectEqual(Order.eq, try text.orderIgnoreCase(stale, "ABC"));
        try expectEqual(Order.eq, try text.orderIgnoreCase("ABC", stale));
        try expect(try text.eqlIgnoreCase(stale, "ABC"));
        try expect(!try text.startsWithIgnoreCase(stale, "ABCDEFGHI"));
        try expectEqual(2, (try text.findIgnoreCase(stale, "C")).?);
        try expectEqual(null, try text.findIgnoreCase(stale, "x"));
    }
    // The 0 cuts a sequence itself, but SDL's read stays inside the slice.
    try expect(try text.eqlIgnoreCase("a\xE2\x00bcd", "a\u{FFFD}"));
}

test "a prefix is found, unless case changes its length" {
    try headless.setUp();
    try expect(try text.startsWithIgnoreCase("Éclair", "éC"));
    try expect(!try text.startsWithIgnoreCase("Éclair", "éd"));
    try expect(try text.startsWithIgnoreCase("a", ""));
    try expect(!try text.startsWithIgnoreCase("", "a"));
    try expect(!try text.startsWithIgnoreCase("ab", "ABC"));
    // The prefix ends with its slice, or at a 0 in it.
    try expect(try text.startsWithIgnoreCase("abc", "ABX"[0..2]));
    try expect(try text.startsWithIgnoreCase("axyz", "A\x00\x00"));
    try expect(!try text.startsWithIgnoreCase("a\x00xyz", "AX"));
    // One byte of "€" is as invalid as the prefix.
    try expect(try text.startsWithIgnoreCase("€", "\xFF"));
    // When this fails, SDL finds it now: the doc comment changes.
    try expect(try text.eqlIgnoreCase("STRAẞE", "strasse"));
    try expect(!try text.startsWithIgnoreCase("STRAẞE", "strasse"));
}

test "a search gives the match's index, unless case changes its length" {
    try headless.setUp();
    try expectEqual(3, (try text.findIgnoreCase("aéÉ!É", "é!")).?);
    try expectEqual(0, (try text.findIgnoreCase("abc", "")).?);
    try expectEqual(2, (try text.findIgnoreCase("xyZ", "z")).?);
    try expectEqual(null, try text.findIgnoreCase("abc", "abcd"));
    try expectEqual(null, try text.findIgnoreCase("", "a"));
    // The match goes to the end, and is shorter than U+212A, the Kelvin sign.
    try expectEqual(1, (try text.findIgnoreCase("5k", "\u{212A}")).?);
    // A 0 ends either text.
    try expectEqual(1, (try text.findIgnoreCase("5k\x00zz", "\u{212A}")).?);
    try expectEqual(null, try text.findIgnoreCase("ab\x00c", "c"));
    try expectEqual(1, (try text.findIgnoreCase("ab", "B\x00x")).?);
    // When this fails, SDL finds it now: the doc comment changes.
    try expectEqual(null, try text.findIgnoreCase("Die STRAẞE", "strasse"));
}

test "wide texts compare folded, and SDL's limit does nothing on Windows" {
    try headless.setUp();
    const small = wideOf("pad one");
    const other = wideOf("PAD TWO");
    try expectEqual(Order.eq, text.orderIgnoreCaseWide(&small, &wideOf("PAD ONE")));
    try expectEqual(Order.lt, text.orderIgnoreCaseWide(&small, &other));
    const sharp: [:0]const WideChar = &.{0xDF};
    try expectEqual(Order.eq, text.orderIgnoreCaseWide(sharp, &wideOf("SS")));

    // When this fails on Windows, SDL was corrected: see UPSTREAM.md.
    const limited = c.stdinc.SDL_wcsncasecmp(&small, &other, 4);
    try expectEqual(builtin.target.os.tag != .windows, limited == 0);
}

//=============================================================================
// Fixed buffers
//=============================================================================

test "copy cuts before a sequence that does not fit, and says so" {
    try headless.setUp();
    var buffer: [6]u8 = @splat(0xAA);
    const whole = text.copy(&buffer, "a€b");
    try expectEqualStrings("a€b", whole.text);
    try expect(!whole.cut);
    try expectEqual(0, buffer[5]);

    const cut = text.copy(&buffer, "abc€");
    try expectEqualStrings("abc", cut.text);
    try expect(cut.cut);
    try expectEqual(0, buffer[3]);

    // Cut between two sequences.
    try expectEqualStrings("ab€", text.copy(&buffer, "ab€é").text);
    try expect(text.copy(buffer[0..1], "a").cut);
    try expect(!text.copy(buffer[0..1], "").cut);
    // One that fits is copied as it is.
    try expectEqualSlices(u8, "a\x00\xE2\x82", text.copy(&buffer, "a\x00\xE2\x82").text);
}

test "copy does not split a first character, which SDL does" {
    try headless.setUp();
    var buffer: [4]u8 = @splat(0xAA);
    // When this fails, SDL was corrected: see UPSTREAM.md.
    try expectEqual(2, c.stdinc.SDL_utf8strlcpy(&buffer, "€", 3));
    try expectEqualSlices(u8, "\xE2\x82\x00", buffer[0..3]);

    const cut = text.copy(buffer[0..3], "€");
    try expectEqualStrings("", cut.text);
    try expect(cut.cut);
}

test "copy appends into what is left" {
    try headless.setUp();
    var buffer: [8]u8 = undefined;
    const name = text.copy(&buffer, "pad").text;
    try expect(text.copy(buffer[name.len..], " één").cut);
    try expectEqualStrings("pad é", std.mem.sliceTo(&buffer, 0));
}

test "print cuts and marks a text too long, and says so" {
    try headless.setUp();
    var buffer: [8]u8 = @splat(0xAA);
    const whole = text.print(&buffer, "{d}:{s}", .{ 42, "abcd" });
    try expectEqualStrings("42:abcd", whole.text);
    try expect(!whole.cut);
    try expectEqual(0, buffer[7]);

    const cut = text.print(&buffer, "{d}{s}", .{ 42, "a€€" });
    try expectEqualStrings("42a...", cut.text);
    try expect(cut.cut);
    try expectEqual(0, buffer[6]);

    // The same bytes in the buffer, cut and whole.
    const long = text.print(&buffer, "{s}", .{"abcdefgh"});
    try expectEqualStrings("abcd...", long.text);
    try expect(long.cut);
    const dots = text.print(&buffer, "{s}", .{"abcd..."});
    try expectEqualStrings("abcd...", dots.text);
    try expect(!dots.cut);
}

test "toWide converts, and cuts between code points" {
    try headless.setUp();
    var buffer: [8]WideChar = undefined;
    const pairs = WideChar == u16;
    const converted = text.toWide(&buffer, "é😀\xFF");
    const want: []const WideChar = if (pairs) &.{ 0xE9, 0xD83D, 0xDE00, 0xFFFD } else &.{ 0xE9, 0x1F600, 0xFFFD };
    try expectEqualSlices(WideChar, want, converted.text);
    try expect(!converted.cut);
    try expectEqual(want.len, c.stdinc.SDL_wcslen(converted.text.ptr));

    const full = text.toWide(buffer[0..3], "abc");
    try expectEqualSlices(WideChar, &.{ 'a', 'b' }, full.text);
    try expect(full.cut);
    try expect(!text.toWide(buffer[0..3], "ab").cut);
    // A 0 ends the text, which is then whole.
    const short = text.toWide(&buffer, "ab\x00c");
    try expectEqualSlices(WideChar, &.{ 'a', 'b' }, short.text);
    try expect(!short.cut);
    // Room for two units, and on Windows "😀" is two of its own.
    try expectEqual(if (pairs) 1 else 2, text.toWide(buffer[0..3], "a😀b").text.len);
}

test "copyWide ends the text, and does not split a pair" {
    try headless.setUp();
    var buffer: [4]WideChar = undefined;
    const source = wideOf("pads");
    const cut = text.copyWide(&buffer, &source);
    try expectEqualSlices(WideChar, source[0..3], cut.text);
    try expect(cut.cut);
    try expectEqual(0, buffer[3]);
    try expect(!text.copyWide(&buffer, source[0..3]).cut);
    if (WideChar == u16) {
        const pair: []const WideChar = &.{ 'a', 'b', 0xD83D, 0xDE00 };
        try expectEqualSlices(WideChar, &.{ 'a', 'b' }, text.copyWide(&buffer, pair).text);
    }
}

//=============================================================================
// Numbers at the start of a text
//=============================================================================

test "an integer ends at the first other character, as SDL's does" {
    try headless.setUp();
    const cases = [_]struct { [:0]const u8, u8, i64, usize }{
        .{ "1280x720", 10, 1280, 4 },
        .{ " \t\n\x0B\x0C\r-42 ", 10, -42, 9 },
        .{ "+7", 10, 7, 2 },
        .{ "1_000", 10, 1, 1 },
        .{ "0x1Fg", 16, 31, 4 },
        .{ "1Fg", 16, 31, 2 },
        .{ "-0X10", 0, -16, 5 },
        .{ "017", 0, 15, 3 },
        .{ "08", 0, 0, 1 },
        .{ "19", 0, 19, 2 },
        .{ "zZ!", 36, 35 * 36 + 35, 2 },
        .{ "102", 2, 2, 2 },
        .{ "-9223372036854775808", 10, std.math.minInt(i64), 20 },
        .{ "9223372036854775807", 10, std.math.maxInt(i64), 19 },
    };
    for (cases) |case| {
        const string, const base, const value, const len = case;
        errdefer std.debug.print("\"{s}\" in base {d}\n", .{ string, base });
        const scanned = try text.scanInt(i64, string, base);
        try expectEqual(value, scanned.value);
        try expectEqual(len, scanned.len);

        var end: ?[*:0]u8 = null;
        try expectEqual(value, @as(i64, c.stdinc.SDL_strtoll(string.ptr, &end, base)));
        try expectEqualStrings(string[len..], std.mem.span(end.?));
    }
    // "0x" with no digit after it, or with the digit past the end.
    for ([_][]const u8{ "0xg", "0x1"[0..2] }) |zero| {
        try expectEqual(1, (try text.scanInt(i32, zero, 16)).len);
        try expectEqual(1, (try text.scanInt(i32, zero, 0)).len);
    }
}

test "an integer that is none, or does not fit, is an error" {
    try headless.setUp();
    for ([_][]const u8{ "", " ", "-", "x1", "- 1", "+-1", "_1" }) |none| {
        try expectError(error.NoNumber, text.scanInt(i32, none, 10));
    }
    try expectError(error.NoNumber, text.scanInt(i32, "2", 2));

    try expectError(error.Overflow, text.scanInt(i64, "9223372036854775808", 10));
    // SDL gives the nearest value, and no sign of it.
    try expectEqual(std.math.maxInt(i64), c.stdinc.SDL_strtoll("9223372036854775808", null, 10));
    try expectError(error.Overflow, text.scanInt(u32, "-1", 10));
    try expectEqual(0, (try text.scanInt(u32, "-0", 10)).value);
    try expectEqual(255, (try text.scanInt(u8, "255", 10)).value);
    try expectError(error.Overflow, text.scanInt(u8, "256", 10));
    try expectEqual(-128, (try text.scanInt(i8, "-128", 10)).value);
    try expectError(error.Overflow, text.scanInt(i8, "128", 10));
    try expectError(error.Overflow, text.scanInt(i8, "-129", 10));
    try expectEqual(std.math.maxInt(u64), (try text.scanInt(u64, "0xFFFFFFFFFFFFFFFF", 0)).value);
}

test "a float ends at the first character that cannot belong to it" {
    try headless.setUp();
    const cases = [_]struct { []const u8, f64, usize }{
        .{ "1.5e3x", 1500, 5 },
        .{ "  -2.25;", -2.25, 7 },
        .{ "+.5", 0.5, 3 },
        .{ "3.", 3, 2 },
        .{ "1e", 1, 1 },
        .{ "1e+", 1, 1 },
        .{ "1e-2", 0.01, 4 },
        .{ "1.2.3", 1.2, 3 },
        .{ "1_0", 1, 1 },
        .{ "0x1.8p1", 3, 7 },
        .{ "0x.8", 0.5, 4 },
        .{ "0x1p", 1, 3 },
        .{ "-0xg", 0, 2 },
        .{ "Infinite", std.math.inf(f64), 3 },
        .{ "-INFINITY", -std.math.inf(f64), 9 },
        .{ "1e999", std.math.inf(f64), 5 },
        .{ "1.25"[0..1], 1, 1 },
    };
    for (cases) |case| {
        const string, const value, const len = case;
        errdefer std.debug.print("\"{s}\"\n", .{string});
        const scanned = try text.scanFloat(f64, string);
        try expectEqual(value, scanned.value);
        try expectEqual(len, scanned.len);
    }
    const nan = try text.scanFloat(f32, "nan(1)");
    try expect(std.math.isNan(nan.value));
    try expectEqual(3, nan.len);

    for ([_][]const u8{ "", ".", "-", "e5", "-.e1", "x", "in" }) |none| {
        try expectError(error.NoNumber, text.scanFloat(f64, none));
    }
}

test "a float reads as SDL reads it" {
    try headless.setUp();
    // The tests set no locale, so SDL's point is "." here.
    for ([_][:0]const u8{ "1.5e3x", "  -2.25;", ".5", "3.", "1e+", "1.2.3", "123456789.125e-3 " }) |string| {
        errdefer std.debug.print("\"{s}\"\n", .{string});
        const scanned = try text.scanFloat(f64, string);
        var end: ?[*:0]u8 = null;
        try expectEqual(c.stdinc.SDL_strtod(string.ptr, &end), scanned.value);
        try expectEqualStrings(std.mem.span(end.?), string[scanned.len..]);
    }
}
