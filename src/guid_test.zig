const std = @import("std");
const guid = @import("guid.zig");
const headless = @import("testing/headless.zig");

const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "a GUID reads from hex in either case, and writes back through std" {
    try headless.setUp();
    const text = "0123456789abcdefFEDCBA9876543210";
    const id = guid.fromString(text);
    try expectEqual([16]u8{ 0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef, 0xfe, 0xdc, 0xba, 0x98, 0x76, 0x54, 0x32, 0x10 }, id.data);
    const written = std.fmt.bytesToHex(id.data, .lower);
    try expectEqualStrings("0123456789abcdeffedcba9876543210", &written);
}

test "a short or malformed string reads as SDL documents" {
    try headless.setUp();
    // Missing bytes are 0, and an odd last digit is ignored.
    try expectEqual([16]u8{ 0xab, 0xcd, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, guid.fromString("abcde").data);
    // A character that is no hex digit reads as 0.
    try expectEqual([16]u8{ 0x0a, 0xb0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, guid.fromString("zaby").data);
    try expectEqual(@as([16]u8, @splat(0)), guid.fromString("").data);
}
