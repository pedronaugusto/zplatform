const std = @import("std");
const format = @import("format.zig");
const headless = @import("testing/headless.zig");

const expectEqualStrings = std.testing.expectEqualStrings;

test "text that fits is formatted whole and terminated" {
    try headless.setUp();
    var buffer: [8]u8 = undefined;
    const text = format.bounded(&buffer, "{d}-{s}", .{ 42, "ab" });
    try expectEqualStrings("42-ab", text);
    try std.testing.expectEqual(@as(u8, 0), text.ptr[text.len]);
    try expectEqualStrings("1234567", format.bounded(&buffer, "{s}", .{"1234567"}));
    try expectEqualStrings("", format.bounded(&buffer, "", .{}));
}

test "text one byte too long is cut with the marker" {
    try headless.setUp();
    var buffer: [8]u8 = undefined;
    try expectEqualStrings("1234...", format.bounded(&buffer, "{s}", .{"12345678"}));
    try expectEqualStrings("a mu...", format.bounded(&buffer, "{s}", .{"a much longer text"}));
}

test "a cut never splits a UTF-8 sequence" {
    try headless.setUp();
    var buffer: [8]u8 = undefined;
    // Room for four bytes before the marker: "a" and one whole "é" fit, the
    // next "é" would be split.
    try expectEqualStrings("aé...", format.bounded(&buffer, "a{s}", .{"éééé"}));
    // A four-byte sequence that does not fit is dropped whole.
    try expectEqualStrings("ab...", format.bounded(&buffer, "ab{s}", .{"😀😀"}));
    // A sequence that ends exactly at the cut is kept.
    try expectEqualStrings("😀...", format.bounded(&buffer, "{s}", .{"😀😀"}));
}

test "the smallest buffer holds only the marker" {
    try headless.setUp();
    var buffer: [4]u8 = undefined;
    try expectEqualStrings("...", format.bounded(&buffer, "{s}", .{"anything"}));
    try expectEqualStrings("abc", format.bounded(&buffer, "abc", .{}));
}
