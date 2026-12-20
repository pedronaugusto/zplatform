const std = @import("std");
const c = @import("c.zig");
const version = @import("version.zig");
const headless = @import("testing/headless.zig");

const expectEqual = std.testing.expectEqual;

test "zplatform declares SDL 3.4.22, and runs it" {
    try headless.setUp();
    try expectEqual(std.SemanticVersion{ .major = 3, .minor = 4, .patch = 22 }, version.compiled);
    try expectEqual(version.compiled, version.get());
}

test "a version number decodes into its parts" {
    try headless.setUp();
    try expectEqual(std.SemanticVersion{ .major = 3, .minor = 4, .patch = 22 }, version.decode(c.version.SDL_VERSION));
    try expectEqual(std.SemanticVersion{ .major = 12, .minor = 345, .patch = 678 }, version.decode(12_345_678));
}

test "the revision is a string SDL keeps" {
    try headless.setUp();
    const revision = version.getRevision();
    try expectEqual(revision.ptr, version.getRevision().ptr);
}
