const builtin = @import("builtin");
const std = @import("std");
const c = @import("../c.zig");
const callback = @import("../callback.zig");
const offer = @import("offer.zig");
const headless = @import("../testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

/// Offers one list of files, and counts its calls. The list ends where the
/// next byte is no zero.
const Files = struct {
    const memory = "file:///a\r\nfile:///b and more";
    const list = memory[0..20];

    asked: usize = 0,
    cleaned: usize = 0,

    pub fn data(self: *Files, mime_type: [:0]const u8) ?[]const u8 {
        self.asked += 1;
        return if (std.mem.startsWith(u8, mime_type, "text/")) list else null;
    }

    pub fn cleanup(self: *Files) void {
        self.cleaned += 1;
    }
};

test "an offer asked after its cleanup gives nothing, and does not reach the provider" {
    try headless.setUp();
    var files: Files = .{};
    const name = offer.Name.begin(.of(&files));
    const pair = callback.stored(c.clipboard.SDL_ClipboardDataCallback, "data", name).commit();
    var size: usize = 1;
    const given = pair.function(pair.userdata, "text/plain", &size);
    try expect(given != null);
    try expectEqual(Files.list.len, size);

    name.cleanup();
    try expectEqual(1, files.asked);
    try expectEqual(1, files.cleaned);
    size = 1;
    try expect(pair.function(pair.userdata, "text/plain", &size) == null);
    try expectEqual(0, size);
    name.cleanup();
    try expectEqual(1, files.asked);
    try expectEqual(1, files.cleaned);
}

test "a list of URIs is given with a zero behind it" {
    try headless.setUp();
    const before = headless.counts().live;
    var files: Files = .{};
    const name = offer.Name.begin(.of(&files));
    for (0..2) |_| {
        var size: usize = 0;
        const given = name.data("text/uri-list", &size) orelse return error.NothingGiven;
        try expectEqual(Files.list.len, size);
        // safe: what this test checks, the bytes end with a zero.
        const text: [*:0]const u8 = @ptrCast(given);
        try expectEqualStrings(Files.list, std.mem.span(text));
    }
    name.withdraw();
    try expectEqual(1, files.cleaned);
    try expectEqual(before, headless.counts().live);
}

test "text offered alone is its own name" {
    try headless.setUp();
    const before = headless.counts().live;
    var files: Files = .{};
    const name = try offer.Name.beginText(.of(&files), "text/plain;charset=utf-8");
    try expectEqual(1, files.asked);
    // safe: what this test checks, the name is a string.
    const text: [*:0]const u8 = @ptrCast(name);
    try expectEqualStrings(Files.list, std.mem.span(text));
    var size: usize = 0;
    try expectEqual(@as(?*const anyopaque, text), name.data("text/plain;charset=utf-8", &size));
    try expectEqual(Files.list.len, size);
    try expectEqual(1, files.asked);
    name.withdraw();
    try expectEqual(1, files.cleaned);
    try expectEqual(before, headless.counts().live);
}

/// Offers one text.
const Text = struct {
    bytes: []const u8,
    cleaned: usize = 0,

    pub fn data(self: *Text, _: [:0]const u8) ?[]const u8 {
        return self.bytes;
    }

    pub fn cleanup(self: *Text) void {
        self.cleaned += 1;
    }
};

test "text offered alone that is not UTF-8 is refused, up to its first zero" {
    try headless.setUp();
    const before = headless.counts().live;
    var cut: Text = .{ .bytes = "cut \xe2\x82" };
    try expectError(error.InvalidUtf8, offer.Name.beginText(.of(&cut), "text/plain;charset=utf-8"));
    try expectEqual(0, cut.cleaned);
    try expectEqual(before, headless.counts().live);

    var ended: Text = .{ .bytes = "whole\x00\xe2\x82" };
    const name = try offer.Name.beginText(.of(&ended), "text/plain;charset=utf-8");
    name.withdraw();
    try expectEqual(1, ended.cleaned);
}

test "a list of URIs that is not UTF-8 is not given on macOS" {
    try headless.setUp();
    const before = headless.counts().live;
    var cut: Text = .{ .bytes = "file:///\xe2\x82" };
    const name = offer.Name.begin(.of(&cut));
    var size: usize = 1;
    const given = name.data("text/uri-list", &size);
    const macos = builtin.target.os.tag == .macos;
    try expectEqual(macos, given == null);
    try expectEqual(if (macos) 0 else cut.bytes.len, size);
    name.withdraw();
    try expectEqual(1, cut.cleaned);
    try expectEqual(before, headless.counts().live);
}
