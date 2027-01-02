const std = @import("std");
const builtin = @import("builtin");
const platform = @import("platform.zig");
const target = @import("target.zig");
const headless = @import("testing/headless.zig");

test "the platform's name is SDL's for the target" {
    try headless.setUp();
    const expected = switch (builtin.target.os.tag) {
        .macos => "macOS",
        .ios => "iOS",
        .linux => if (target.android) "Android" else "Linux",
        .windows => "Windows",
        .freebsd => "FreeBSD",
        else => return error.SkipZigTest,
    };
    try std.testing.expectEqualStrings(expected, platform.get());
}
