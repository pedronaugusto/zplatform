const std = @import("std");
const c = @import("c.zig");
const hints = @import("hints.zig");
const locale = @import("locale.zig");
const memory = @import("memory.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const hint = c.hints.SDL_HINT_PREFERRED_LOCALES;

const Wanted = struct { []const u8, ?[]const u8 };

/// The hint set to `text` gives `wanted`, in order, and nothing after it.
fn expectLocales(text: [:0]const u8, wanted: []const Wanted) !void {
    try hints.setWithPriority(hint, text, .override);
    const preferred = locale.getPreferred() orelse {
        std.debug.print("\"{s}\" gave no locale\n", .{text});
        return error.TestUnexpectedResult;
    };
    defer preferred.deinit();
    errdefer std.debug.print("for \"{s}\"\n", .{text});
    try expectEqual(wanted.len, preferred.items.len);
    for (wanted, preferred.items) |want, got| {
        try expectEqualStrings(want[0], got.language());
        if (want[1]) |country| {
            try expectEqualStrings(country, got.country() orelse return error.TestUnexpectedResult);
        } else try expectEqual(@as(?[:0]const u8, null), got.country());
    }
}

test "the locales come in order, each a language and perhaps a country" {
    try headless.setUp();
    defer hints.reset(hint) catch {};
    try expectLocales("en_US,fr", &.{ .{ "en", "US" }, .{ "fr", null } });
    try expectLocales(" de , en_GB ", &.{ .{ "de", null }, .{ "en", "GB" } });
    try expectLocales("es_419", &.{.{ "es", "419" }});
    // The country is the last part, whatever it is; one between is dropped.
    try expectLocales("zh_Hant_TW", &.{.{ "zh", "TW" }});
    try expectLocales("zh_Hans", &.{.{ "zh", "Hans" }});
    try expectLocales("ca_ES_valencia", &.{.{ "ca", "valencia" }});
}

test "a malformed list gives no null, no stray comma and no empty country" {
    try headless.setUp();
    defer hints.reset(hint) catch {};
    try expectLocales("en,", &.{.{ "en", null }});
    try expectLocales("en, ", &.{.{ "en", null }});
    try expectLocales("en_", &.{.{ "en", null }});
    // SDL counts three entries here, makes two, and begins the second with
    // a comma.
    try expectLocales("en,,fr", &.{ .{ "en", null }, .{ "fr", null } });
    try expectLocales(",en_US", &.{.{ "en", "US" }});
}

test "a list SDL cuts at 127 bytes ends in a locale cut short" {
    try headless.setUp();
    defer hints.reset(hint) catch {};
    const long = comptime text: {
        var list: [:0]const u8 = "";
        for (0..40) |_| list = list ++ "en_US,";
        break :text list;
    };
    try hints.setWithPriority(hint, long, .override);
    const preferred = locale.getPreferred() orelse return error.TestUnexpectedResult;
    defer preferred.deinit();
    // 21 entries of six bytes, and the first byte of the next.
    try expectEqual(@as(usize, 22), preferred.items.len);
    try expectEqualStrings("US", preferred.items[20].country().?);
    try expectEqualStrings("e", preferred.items[21].language());
    try expectEqual(@as(?[:0]const u8, null), preferred.items[21].country());
}

test "nothing to report is null" {
    try headless.setUp();
    defer hints.reset(hint) catch {};
    try hints.setWithPriority(hint, "", .override);
    try expect(locale.getPreferred() == null);
    try hints.setWithPriority(hint, "  ", .override);
    try expect(locale.getPreferred() == null);
}

test "the system's own locales each name a language" {
    try headless.setUp();
    // It fails when nothing ever set the hint.
    hints.reset(hint) catch {};
    const preferred = locale.getPreferred() orelse return;
    defer preferred.deinit();
    try expect(preferred.items.len > 0);
    for (preferred.items) |wanted| {
        try expect(wanted.language().len > 0);
        try expectEqual(wanted.toRaw().language.?, wanted.language().ptr);
    }
}

test "a list is one allocation, which deinit frees" {
    try headless.requireSeam();
    defer hints.reset(hint) catch {};
    // The first read of the hint makes SDL's copy of it for this thread.
    try expectLocales("en_US,fr,de_AT", &.{ .{ "en", "US" }, .{ "fr", null }, .{ "de", "AT" } });
    const before = memory.counts();
    const preferred = locale.getPreferred() orelse return error.TestUnexpectedResult;
    const during = memory.counts();
    try expectEqual(before.allocations + 1, during.allocations);
    try expectEqual(before.live + 1, during.live);
    preferred.deinit();
    try expectEqual(before.live, memory.counts().live);
}
