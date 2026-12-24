const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

/// Sets SDL's message for this thread, as a failing SDL call would.
fn setError(message: [*:0]const u8) void {
    _ = c.@"error".SDL_SetError("%s", message);
}

test "each return shape turns SDL's failure value into SdlFailed and passes the rest through" {
    try headless.setUp();
    try err.ok(true);
    try expectError(error.SdlFailed, err.ok(false));

    var value: u32 = 7;
    try expectEqual(&value, try err.nonNull(@as(?*u32, &value)));
    try expectError(error.SdlFailed, err.nonNull(@as(?*u32, null)));

    try expectEqual(@as(u32, 3), try err.nonZero(@as(u32, 3)));
    try expectError(error.SdlFailed, err.nonZero(@as(u32, 0)));

    try expectEqual(@as(c_int, 0), try err.nonNegative(@as(c_int, 0)));
    try expectError(error.SdlFailed, err.nonNegative(@as(c_int, -1)));
}

test "text is refused unless it is whole UTF-8" {
    try headless.setUp();
    try err.utf8("");
    try err.utf8("na\xc3\xafve");
    try expectError(error.InvalidUtf8, err.utf8("cut \xe2\x82"));
    try expectError(error.InvalidUtf8, err.utf8("\xff"));
}

test "lastError reads the message SDL set, without allocating" {
    try headless.setUp();
    setError("zplatform: a test message");
    try expectEqualStrings("zplatform: a test message", err.lastError());
}

test "a real SDL failure reaches the caller as SdlFailed with SDL's message" {
    try headless.setUp();
    _ = c.@"error".SDL_ClearError();
    try expectError(error.SdlFailed, err.ok(c.hints.SDL_SetHint(null, "1")));
    try expect(std.mem.find(u8, err.lastError(), "name") != null);
}

test "copyLastError copies into the caller's buffer and cuts only between UTF-8 sequences" {
    try headless.setUp();
    setError("abc\xc3\xa9");

    var whole: [16]u8 = undefined;
    try expectEqualStrings("abc\xc3\xa9", err.copyLastError(&whole));

    // Four bytes would split the two-byte "é": the copy stops before it.
    var short: [4]u8 = undefined;
    try expectEqualStrings("abc", err.copyLastError(&short));

    var empty: [0]u8 = .{};
    try expectEqualStrings("", err.copyLastError(&empty));
}

test "the message belongs to the thread that failed" {
    try headless.setUp();
    setError("set on the test's thread");

    const Probe = struct {
        fn run(seen: *[64]u8, len: *usize) void {
            const copy = err.copyLastError(seen);
            len.* = copy.len;
        }
    };
    var seen: [64]u8 = undefined;
    var len: usize = undefined;
    const thread = try std.Thread.spawn(.{}, Probe.run, .{ &seen, &len });
    thread.join();

    try expectEqual(@as(usize, 0), len);
    try expectEqualStrings("set on the test's thread", err.lastError());
}

test "each recoverable state is the SDL event type that reports it, and nothing else maps to one" {
    try headless.setUp();
    const pairs = [_]struct { err.Recoverable, c.events.SDL_EventType }{
        .{ .audio_device_removed, c.events.SDL_EVENT_AUDIO_DEVICE_REMOVED },
        .{ .camera_removed, c.events.SDL_EVENT_CAMERA_DEVICE_REMOVED },
        .{ .joystick_removed, c.events.SDL_EVENT_JOYSTICK_REMOVED },
        .{ .gamepad_removed, c.events.SDL_EVENT_GAMEPAD_REMOVED },
        .{ .render_targets_reset, c.events.SDL_EVENT_RENDER_TARGETS_RESET },
        .{ .render_device_reset, c.events.SDL_EVENT_RENDER_DEVICE_RESET },
        .{ .render_device_lost, c.events.SDL_EVENT_RENDER_DEVICE_LOST },
        .{ .display_removed, c.events.SDL_EVENT_DISPLAY_REMOVED },
        .{ .display_desktop_mode_changed, c.events.SDL_EVENT_DISPLAY_DESKTOP_MODE_CHANGED },
        .{ .display_current_mode_changed, c.events.SDL_EVENT_DISPLAY_CURRENT_MODE_CHANGED },
        .{ .window_pixel_size_changed, c.events.SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED },
        .{ .window_destroyed, c.events.SDL_EVENT_WINDOW_DESTROYED },
    };
    try expectEqual(pairs.len, @typeInfo(err.Recoverable).@"enum".field_names.len);
    for (pairs) |pair| {
        try expectEqual(pair[1], pair[0].eventType());
        try expectEqual(pair[0], err.Recoverable.fromEventType(pair[1]).?);
    }
    try expectEqual(@as(?err.Recoverable, null), err.Recoverable.fromEventType(c.events.SDL_EVENT_QUIT));
    try expectEqual(@as(?err.Recoverable, null), err.Recoverable.fromEventType(c.events.SDL_EVENT_AUDIO_DEVICE_ADDED));
}

test "setError sets SDL's message from a Zig format, and clearError empties it" {
    try headless.setUp();
    err.setError("zplatform: {s} {d}", .{ "code", 7 });
    try expectEqualStrings("zplatform: code 7", err.lastError());
    err.setError("100% %s", .{});
    try expectEqualStrings("100% %s", err.lastError());
    err.clearError();
    try expectEqualStrings("", err.lastError());
}

test "setError cuts a long message short with a marker" {
    try headless.setUp();
    const long: [err.max_error_len + 10]u8 = @splat('x');
    err.setError("{s}", .{&long});
    const message = err.lastError();
    try expectEqual(@as(usize, err.max_error_len), message.len);
    try expect(std.mem.endsWith(u8, message, "..."));
}

test "outOfMemory sets SDL's own message" {
    try headless.setUp();
    err.clearError();
    err.outOfMemory();
    try expectEqualStrings("Out of memory", err.lastError());
}
