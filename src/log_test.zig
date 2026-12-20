const std = @import("std");
const c = @import("c.zig");
const log = @import("log.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// Keeps the last message SDL output, and counts them.
const Capture = struct {
    count: usize = 0,
    category: ?log.Category = null,
    priority: ?log.Priority = null,
    text: [log.max_message_len + 1]u8 = undefined,
    len: usize = 0,
    thread: std.Thread.Id = 0,

    pub fn output(self: *Capture, category: log.Category, priority: ?log.Priority, text: ?[:0]const u8) void {
        self.count += 1;
        self.category = category;
        self.priority = priority;
        self.thread = std.Thread.getCurrentId();
        const message = text.?;
        @memcpy(self.text[0..message.len], message);
        self.len = message.len;
    }

    fn last(self: *const Capture) []const u8 {
        return self.text[0..self.len];
    }
};

test "each level reaches the output function formatted, with its category and priority" {
    try headless.setUp();
    log.setPriorities(.trace);
    defer log.resetPriorities();
    var capture: Capture = .{};
    const output = log.setOutputFunction(&capture);
    defer output.remove();

    log.trace(.application, "trace {d}", .{1});
    try expectEqual(@as(?log.Priority, .trace), capture.priority);
    try expectEqualStrings("trace 1", capture.last());
    log.verbose(.video, "verbose {s}", .{"x"});
    try expectEqual(@as(?log.Priority, .verbose), capture.priority);
    try expectEqual(@as(?log.Category, .video), capture.category);
    log.debug(.audio, "debug", .{});
    try expectEqual(@as(?log.Priority, .debug), capture.priority);
    log.info(.application, "info {d:.1}", .{1.5});
    try expectEqual(@as(?log.Priority, .info), capture.priority);
    try expectEqualStrings("info 1.5", capture.last());
    log.warn(.input, "warn", .{});
    try expectEqual(@as(?log.Priority, .warn), capture.priority);
    log.err(.@"error", "error", .{});
    try expectEqual(@as(?log.Priority, .@"error"), capture.priority);
    log.critical(.system, "critical", .{});
    try expectEqual(@as(?log.Priority, .critical), capture.priority);
    log.message(.gpu, .info, "message {s}", .{"text"});
    try expectEqual(@as(?log.Category, .gpu), capture.category);
    try expectEqualStrings("message text", capture.last());
    try expectEqual(@as(usize, 8), capture.count);
    try expectEqual(std.Thread.getCurrentId(), capture.thread);

    // A '%' in the message reaches SDL as text, not as a format.
    log.info(.application, "100% %s %n", .{});
    try expectEqualStrings("100% %s %n", capture.last());

    // An app's own category passes through.
    const mine: log.Category = @fromBackingInt(@backingInt(log.Category.custom) + 3);
    log.critical(mine, "mine", .{});
    try expectEqual(@as(?log.Category, mine), capture.category);
}

test "a message below its category's priority is dropped, and priorities read back" {
    try headless.setUp();
    defer log.resetPriorities();
    var capture: Capture = .{};
    const output = log.setOutputFunction(&capture);
    defer output.remove();

    log.setPriority(.render, .warn);
    try expectEqual(@as(?log.Priority, .warn), log.getPriority(.render));
    log.info(.render, "dropped", .{});
    log.message(.render, .debug, "dropped", .{});
    try expectEqual(@as(usize, 0), capture.count);
    log.warn(.render, "shown", .{});
    try expectEqual(@as(usize, 1), capture.count);

    const mine: log.Category = @fromBackingInt(@backingInt(log.Category.custom) + 7);
    log.setPriority(mine, .critical);
    try expectEqual(@as(?log.Priority, .critical), log.getPriority(mine));

    log.setPriorities(.@"error");
    try expectEqual(@as(?log.Priority, .@"error"), log.getPriority(.application));
    try expectEqual(@as(?log.Priority, .@"error"), log.getPriority(mine));
    log.resetPriorities();
    try expectEqual(@as(?log.Priority, .info), log.getPriority(.application));
    try expectEqual(@as(?log.Priority, .warn), log.getPriority(.assert));
}

test "a category set to quiet by the SDL_LOGGING hint reads as no priority, and shows nothing" {
    try headless.setUp();
    defer log.resetPriorities();
    if (!c.hints.SDL_SetHint(c.hints.SDL_HINT_LOGGING, "app=quiet")) return error.SdlFailed;
    defer _ = c.hints.SDL_ResetHint(c.hints.SDL_HINT_LOGGING);
    log.resetPriorities();
    try expectEqual(@as(?log.Priority, null), log.getPriority(.application));

    var capture: Capture = .{};
    const output = log.setOutputFunction(&capture);
    defer output.remove();
    log.critical(.application, "dropped", .{});
    try expectEqual(@as(usize, 0), capture.count);
}

test "a message longer than the buffer is cut short with a marker, on a UTF-8 boundary" {
    try headless.setUp();
    var capture: Capture = .{};
    const output = log.setOutputFunction(&capture);
    defer output.remove();

    // 1200 bytes, two to a sequence.
    const long: [600][2]u8 = @splat("é".*);
    log.critical(.application, "a{s}", .{std.mem.asBytes(&long)});
    const text = capture.last();
    try expect(text.len <= log.max_message_len);
    try expect(std.mem.endsWith(u8, text, "..."));
    try expect(std.unicode.utf8ValidateSlice(text));
    try expectEqual(@as(usize, log.max_message_len - 1), text.len);

    const exact: [log.max_message_len]u8 = @splat('x');
    log.critical(.application, "{s}", .{&exact});
    try expectEqualStrings(&exact, capture.last());
}

test "output functions nest, and removing one puts back the one before" {
    try headless.setUp();
    var outer: Capture = .{};
    var inner: Capture = .{};
    const first = log.setOutputFunction(&outer);
    const second = log.setOutputFunction(&inner);
    log.critical(.application, "inner", .{});
    try expectEqual(@as(usize, 1), inner.count);
    try expectEqual(@as(usize, 0), outer.count);
    second.remove();
    log.critical(.application, "outer", .{});
    try expectEqual(@as(usize, 1), inner.count);
    try expectEqual(@as(usize, 1), outer.count);
    first.remove();
}

test "a priority prefix is accepted and cleared, and defaultOutput writes through SDL's own function" {
    try headless.setUp();
    try log.setPriorityPrefix(.critical, "zplatform test: ");
    defer log.setPriorityPrefix(.critical, "CRITICAL: ") catch {};
    try log.setPriorityPrefix(.critical, null);
    try log.setPriorityPrefix(.critical, "");
    // SDL's own function writes to standard error whatever is set.
    var capture: Capture = .{};
    const output = log.setOutputFunction(&capture);
    defer output.remove();
    log.defaultOutput(.@"test", .trace, "zplatform test: SDL's default log output writes this line on purpose");
    try expectEqual(@as(usize, 0), capture.count);
}

const Quiet = struct {
    pub fn output(_: *Quiet, _: log.Category, _: ?log.Priority, _: ?[:0]const u8) void {}
};

test "a message dropped by priority is not formatted" {
    try headless.setUp();
    defer log.resetPriorities();
    log.setPriority(.application, .critical);
    const Bomb = struct {
        pub fn format(_: @This(), _: *std.Io.Writer) std.Io.Writer.Error!void {
            @panic("a dropped message was formatted");
        }
    };
    var quiet: Quiet = .{};
    const output = log.setOutputFunction(&quiet);
    defer output.remove();
    log.info(.application, "{f}", .{Bomb{}});
}
