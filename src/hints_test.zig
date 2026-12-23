const std = @import("std");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const hints = @import("hints.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const none: ?[:0]const u8 = null;

test "a hint reads back as set, and null unsets it" {
    try headless.setUp();
    const name = "ZPLATFORM_TEST_HINTS_SET";
    try hints.set(name, "one", .{});
    try expectEqualStrings("one", hints.get(name).?);
    try hints.set(name, null, .{});
    try expectEqual(none, hints.get(name));
    try expectEqual(none, hints.get("ZPLATFORM_TEST_HINTS_NEVER_SET"));
}

test "a value of higher priority refuses a lower one, and keeps its value" {
    try headless.setUp();
    const name = "ZPLATFORM_TEST_HINTS_PRIORITY";
    try hints.set(name, "kept", .{ .priority = .override });
    try expectError(error.SdlFailed, hints.set(name, "refused", .{}));
    try expectError(error.SdlFailed, hints.set(name, "refused", .{ .priority = .default }));
    try expectEqualStrings("kept", hints.get(name).?);
    try hints.set(name, "replaced", .{ .priority = .override });
    try expectEqualStrings("replaced", hints.get(name).?);
    try hints.reset(name);
    try hints.set(name, "low", .{ .priority = .default });
    try hints.set(name, "normal", .{});
    try expectEqualStrings("normal", hints.get(name).?);
}

test "a hint reads as a boolean by SDL's rule, with the default when unset" {
    try headless.setUp();
    const name = "ZPLATFORM_TEST_HINTS_BOOLEAN";
    try hints.set(name, null, .{});
    try expect(hints.getBoolean(name, true));
    try expect(!hints.getBoolean(name, false));
    try hints.set(name, "", .{});
    try expect(hints.getBoolean(name, true));
    try expect(!hints.getBoolean(name, false));
    for ([_][:0]const u8{ "0", "01", "0.5", "false", "FALSE" }) |value| {
        try hints.set(name, value, .{});
        try expect(!hints.getBoolean(name, true));
    }
    for ([_][:0]const u8{ "1", "true", "yes", "falsehood" }) |value| {
        try hints.set(name, value, .{});
        try expect(hints.getBoolean(name, false));
    }
}

test "reset returns a hint to unset, and leaves one that was never set as it is" {
    try headless.setUp();
    const name = "ZPLATFORM_TEST_HINTS_RESET";
    try hints.set(name, "set", .{ .priority = .override });
    try hints.reset(name);
    try expectEqual(none, hints.get(name));
    try hints.set(name, "normal again", .{});
    try hints.reset("ZPLATFORM_TEST_HINTS_NEVER_HELD");
    try expectEqual(none, hints.get("ZPLATFORM_TEST_HINTS_NEVER_HELD"));
}

test "an empty name is refused with SDL's message" {
    try headless.setUp();
    try expectError(error.SdlFailed, hints.set("", "x", .{}));
    try expect(std.mem.find(u8, err.lastError(), "name") != null);
    try expectError(error.SdlFailed, hints.set("", "x", .{ .priority = .override }));
    err.clearError();
    try expectError(error.SdlFailed, hints.reset(""));
    try expect(std.mem.find(u8, err.lastError(), "name") != null);
}

test "resetAll unsets every hint" {
    try headless.setUp();
    const name = "ZPLATFORM_TEST_HINTS_RESET_ALL";
    try hints.set(name, "set", .{ .priority = .override });
    hints.resetAll();
    // It dropped the headless drivers' hints too.
    try headless.applyHints();
    try expectEqual(none, hints.get(name));
    try expectEqualStrings("offscreen", hints.get(c.hints.SDL_HINT_VIDEO_DRIVER).?);
}

const Observer = struct {
    calls: usize = 0,
    last: [32]u8 = undefined,
    last_len: ?usize = null,
    thread: std.Thread.Id = 0,

    pub fn changed(self: *Observer, name: ?[:0]const u8, old: ?[:0]const u8, new: ?[:0]const u8) void {
        _ = old;
        std.debug.assert(std.mem.eql(u8, name.?, watched));
        self.calls += 1;
        self.thread = std.Thread.getCurrentId();
        const text = new orelse {
            self.last_len = null;
            return;
        };
        const len = @min(text.len, self.last.len);
        @memcpy(self.last[0..len], text[0..len]);
        self.last_len = len;
    }

    fn value(self: *const Observer) ?[]const u8 {
        return self.last[0 .. self.last_len orelse return null];
    }
};

const watched = "ZPLATFORM_TEST_HINTS_WATCHED";

fn setFrom(value: [:0]const u8) void {
    hints.set(watched, value, .{}) catch |failure| std.debug.panic("set: {t}", .{failure});
}

test "a watch sees the current value at once and each change after, on the changing thread, until removed" {
    try headless.setUp();
    const baseline = callback.live();
    try hints.set(watched, "first", .{});

    var observer: Observer = .{};
    const watch = try hints.addCallback(watched, &observer);
    if (baseline) |count| try expectEqual(count + 1, callback.live().?);
    try expectEqual(@as(usize, 1), observer.calls);
    try expectEqualStrings("first", observer.value().?);

    try hints.set(watched, "second", .{});
    try expectEqual(@as(usize, 2), observer.calls);
    try expectEqualStrings("second", observer.value().?);
    try expectEqual(std.Thread.getCurrentId(), observer.thread);

    const thread = try std.Thread.spawn(.{}, setFrom, .{"third"});
    thread.join();
    try expectEqual(@as(usize, 3), observer.calls);
    try expect(observer.thread != std.Thread.getCurrentId());

    try hints.reset(watched);
    try expectEqual(@as(usize, 4), observer.calls);
    try expectEqual(@as(?[]const u8, null), observer.value());

    watch.remove();
    try expectEqual(baseline, callback.live());
    try hints.set(watched, "unseen", .{});
    try expectEqual(@as(usize, 4), observer.calls);
}

test "a watch on an empty name is refused, and nothing stays registered" {
    try headless.setUp();
    const baseline = callback.live();
    var observer: Observer = .{};
    try expectError(error.SdlFailed, hints.addCallback("", &observer));
    try expectEqual(baseline, callback.live());
    try expectEqual(@as(usize, 0), observer.calls);
}
