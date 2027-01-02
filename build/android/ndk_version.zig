//! Which NDK an NDK's `source.properties` says it is.
const std = @import("std");

pub const Revision = struct {
    version: [3]u32,
    /// Whether Google calls it a beta or a candidate, as `31.0.1-beta2`.
    is_early: bool,

    /// A release goes before any that is early, and then the newer one.
    pub fn isBetterThan(revision: Revision, other: Revision) bool {
        if (revision.is_early != other.is_early) return other.is_early;
        return std.mem.order(u32, &revision.version, &other.version) == .gt;
    }
};

/// The revision in the text of `source.properties`, null where it has none.
pub fn read(properties: []const u8) ?Revision {
    var lines = std.mem.tokenizeAny(u8, properties, "\r\n");
    while (lines.next()) |line| {
        const equals = std.mem.findScalar(u8, line, '=') orelse continue;
        if (!std.mem.eql(u8, std.mem.trim(u8, line[0..equals], " \t"), "Pkg.Revision")) continue;
        const text = std.mem.trim(u8, line[equals + 1 ..], " \t");
        const end = std.mem.findScalar(u8, text, '-') orelse text.len;
        return .{ .version = parse(text[0..end]) orelse return null, .is_early = end != text.len };
    }
    return null;
}

fn parse(text: []const u8) ?[3]u32 {
    var version: [3]u32 = undefined;
    var parts = std.mem.splitScalar(u8, text, '.');
    for (&version) |*part| part.* = std.fmt.parseInt(u32, parts.next() orelse return null, 10) catch return null;
    return if (parts.next() == null) version else null;
}

test read {
    const released = read("Pkg.Desc = Android NDK\nPkg.Revision = 30.0.16248370\nPkg.BaseRevision = 30.0.16248370\n").?;
    try std.testing.expectEqual(Revision{ .version = .{ 30, 0, 16248370 }, .is_early = false }, released);
    try std.testing.expectEqual(Revision{ .version = .{ 31, 0, 1 }, .is_early = true }, read("Pkg.Revision=31.0.1-beta2\r\n").?);
    for ([_][]const u8{ "", "Pkg.BaseRevision = 30.0.1\n", "Pkg.Revision = 30.0\n", "Pkg.Revision = r30\n", "Pkg.Revision = 30.0.1.2\n", "Pkg.Revision =\n" }) |text|
        try std.testing.expectEqual(null, read(text));
}

test "a release goes before a newer beta, and a newer release before an older" {
    const older: Revision = .{ .version = .{ 29, 1, 5 }, .is_early = false };
    const newer: Revision = .{ .version = .{ 30, 0, 1 }, .is_early = false };
    const beta: Revision = .{ .version = .{ 31, 0, 1 }, .is_early = true };
    try std.testing.expect(newer.isBetterThan(older) and !older.isBetterThan(newer));
    try std.testing.expect(older.isBetterThan(beta) and !beta.isBetterThan(newer));
    try std.testing.expect(!newer.isBetterThan(newer));
}
