const std = @import("std");
const c = @import("c.zig");
const span = @import("span.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const io = std.testing.io;

/// A timeout of `ns` nanoseconds.
fn after(ns: i96) std.Io.Timeout {
    return .{ .duration = .{ .raw = .fromNanoseconds(ns), .clock = .awake } };
}

test "span: negative is 0, a part rounds up, too long is the longest, only none is -1" {
    try headless.setUp();
    try expectEqual(@as(i32, -1), span.waitMs(io, .none));
    const pairs = [_]struct { i96, i32 }{
        .{ std.math.minInt(i96), 0 },
        .{ -1, 0 },
        .{ 0, 0 },
        .{ 1, 1 },
        .{ std.time.ns_per_ms - 1, 1 },
        .{ std.time.ns_per_ms, 1 },
        .{ std.time.ns_per_ms + 1, 2 },
        .{ @as(i96, std.math.maxInt(i32)) * std.time.ns_per_ms, std.math.maxInt(i32) },
        .{ @as(i96, std.math.maxInt(i32)) * std.time.ns_per_ms + 1, std.math.maxInt(i32) },
        .{ std.math.maxInt(i96), std.math.maxInt(i32) },
    };
    for (pairs) |pair| try expectEqual(pair[1], span.waitMs(io, after(pair[0])));
}

test "span: a deadline is what is left of it, and one that has passed is 0" {
    try headless.setUp();
    const now: std.Io.Clock.Timestamp = .now(io, .awake);
    const hour: std.Io.Clock.Duration = .{ .raw = .fromSeconds(3600), .clock = .awake };
    const left = span.waitMs(io, .{ .deadline = now.addDuration(hour) });
    try expect(left > 0 and left <= 3600 * std.time.ms_per_s);
    try expectEqual(@as(i32, 0), span.waitMs(io, .{ .deadline = now.subDuration(hour) }));
}

test "span: nanoseconds are never negative, and too many are the most SDL can add to its clock" {
    try headless.setUp();
    try expectEqual(@as(u64, 0), span.nanoseconds(.fromNanoseconds(-5)));
    try expectEqual(@as(u64, 7), span.nanoseconds(.fromNanoseconds(7)));
    try expectEqual(@as(u64, std.math.maxInt(i64)), span.nanoseconds(.max));
}

test "span: only null is a rumble without end" {
    try headless.setUp();
    try expectEqual(span.Rumble.endless, span.rumble(null));
    try expectEqual(span.Rumble.stop, span.rumble(.zero));
    try expectEqual(span.Rumble.stop, span.rumble(.fromMilliseconds(-1)));
    try expectEqual(span.Rumble{ .ms = 1 }, span.rumble(.fromMicroseconds(500)));
    try expectEqual(span.Rumble{ .ms = 250 }, span.rumble(.fromMilliseconds(250)));
    try expectEqual(span.Rumble{ .ms = c.haptic.SDL_HAPTIC_INFINITY - 1 }, span.rumble(.fromMilliseconds(c.haptic.SDL_HAPTIC_INFINITY)));
    try expectEqual(span.Rumble{ .ms = c.haptic.SDL_HAPTIC_INFINITY - 1 }, span.rumble(.max));
}
