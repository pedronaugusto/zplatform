const std = @import("std");
const builtin = @import("builtin");
const platform = @import("platform.zig");
const headless = @import("testing/headless.zig");

test "the platform's name is SDL's for the target" {
    try headless.setUp();
    const expected = switch (builtin.target.os.tag) {
        .macos => "macOS",
        .ios => "iOS",
        .linux => "Linux",
        .windows => "Windows",
        .freebsd => "FreeBSD",
        else => return error.SkipZigTest,
    };
    try std.testing.expectEqualStrings(expected, platform.get());
}
