const std = @import("std");
const c = @import("c.zig");
const callback = @import("callback.zig");
const clipboard = @import("clipboard.zig");
const err = @import("error.zig");
const events = @import("events.zig");
const init = @import("init.zig");
const ownership = @import("ownership.zig");
const timer = @import("timer.zig");
const video = @import("video.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");
const windows = @import("testing/windows.zig");

const Event = events.Event;
const EventType = events.EventType;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;
const io = std.testing.io;

const stop: init.InitFlags = .{ .events = true };

/// Starts events with an empty queue; `finish` stops them.
fn start() !void {
    try headless.setUp();
    try init.init(stop);
    events.flush(.all);
}

fn finish() void {
    init.quitSubSystem(stop);
}

/// An event of `event_type` and nothing else, its timestamp set so that
/// SDL keeps it.
fn eventOf(event_type: EventType) Event {
    var event: Event = .zero;
    event.common.type = event_type.toRaw();
    event.common.timestamp = .fromRaw(1);
    return event;
}

/// The app's own event of type `user + offset`, with `code`.
fn userEvent(offset: u32, code: i32) Event {
    var event: Event = .zero;
    event.user.type = EventType.user.toRaw() + offset;
    event.user.code = code;
    event.user.timestamp = .fromRaw(1);
    return event;
}

/// A timeout of `ms` milliseconds.
fn within(ms: i64) std.Io.Timeout {
    return .{ .duration = .{ .raw = .fromMilliseconds(ms), .clock = .awake } };
}

/// Takes the queued events, without pumping.
fn takeAll(buffer: []Event) ![]Event {
    return events.take(buffer, .all);
}

test "an Event is SDL's 128 bytes, and the typed views share its memory" {
    try headless.setUp();
    try expectEqual(@as(usize, 128), @sizeOf(Event));
    var event = eventOf(.key_down);
    event.key.scancode = .a;
    event.key.key = .a;
    event.key.mod = .{ .lshift = true };
    const raw: *const c.events.SDL_Event = event.toRaw();
    try expectEqual(c.events.SDL_EVENT_KEY_DOWN, raw.key.type);
    try expectEqual(c.scancode.SDL_SCANCODE_A, raw.key.scancode);
    try expectEqual(c.keycode.SDLK_A, raw.key.key);
    try expectEqual(c.keycode.SDL_KMOD_LSHIFT, raw.key.mod);
    try expectEqual(&event, Event.fromRaw(raw));
}

test "kind gives each event type SDL names its own variant, pointing at the payload in place" {
    try headless.setUp();
    try start();
    defer finish();
    @setEvalBranchQuota(100_000);
    inline for (@typeInfo(EventType).@"enum".field_names) |name| {
        var pushed = eventOf(@field(EventType, name));
        try events.push(&pushed);
        var buffer: [2]Event = undefined;
        const got = try takeAll(&buffer);
        try expectEqual(@as(usize, 1), got.len);
        const event = &got[0];
        try expectEqual(@field(EventType, name), event.getType());
        const kind = event.kind();
        try expectEqualStrings(name, @tagName(kind));
        switch (kind) {
            inline else => |payload| try expectEqual(@intFromPtr(event), @intFromPtr(payload)),
        }
    }
}

test "the app's own types are user, and types SDL does not name are other" {
    try headless.setUp();
    try start();
    defer finish();
    const cases = [_]struct { u32, []const u8 }{
        .{ c.events.SDL_EVENT_USER, "user" },
        .{ c.events.SDL_EVENT_USER + 77, "user" },
        .{ c.events.SDL_EVENT_LAST, "user" },
        .{ c.events.SDL_EVENT_PRIVATE0, "other" },
        .{ 0x1500, "other" },
    };
    for (cases) |case| {
        var pushed: Event = .zero;
        pushed.common.type = case[0];
        try events.push(&pushed);
        var buffer: [1]Event = undefined;
        const got = try takeAll(&buffer);
        try expectEqual(@as(usize, 1), got.len);
        try expectEqualStrings(case[1], @tagName(got[0].kind()));
        try expectEqual(case[0], got[0].getType().toRaw());
    }
    try expect(EventType.user.isUser());
    try expect(EventType.last.isUser());
    try expect(!EventType.quit.isUser());
}

test "recoverable names the states error.Recoverable lists, and nothing else" {
    try headless.setUp();
    inline for (@typeInfo(err.Recoverable).@"enum".field_names) |name| {
        const state = @field(err.Recoverable, name);
        const event = eventOf(@fromBackingInt(state.eventType()));
        try expectEqual(state, event.recoverable().?);
    }
    try expectEqual(@as(?err.Recoverable, null), eventOf(.quit).recoverable());
    try expectEqual(@as(?err.Recoverable, null), eventOf(.window_resized).recoverable());
    try expectEqual(err.Recoverable.window_pixel_size_changed, eventOf(.window_pixel_size_changed).recoverable().?);
}

test "poll hands back pushed events in order, then null to end the cycle" {
    try headless.setUp();
    try start();
    defer finish();
    for (0..3) |i| {
        var pushed = userEvent(0, @intCast(i));
        try events.push(&pushed);
    }
    for (0..3) |i| {
        const event = try events.poll() orelse return error.TestUnexpectedResult;
        try expectEqual(@as(i32, @intCast(i)), event.user.code);
    }
    try expect(try events.poll() == null);
}

test "drain takes every event queued at the pump, through a buffer of one" {
    try headless.setUp();
    try start();
    defer finish();
    var buffer: [7]Event = undefined;
    // One event at a time, batches with a rest, the queue's own length, and
    // a buffer with room to spare.
    for ([_]usize{ 1, 2, 5, 7 }) |len| {
        for (0..5) |i| {
            var pushed = userEvent(1, @intCast(i));
            try events.push(&pushed);
        }
        var batch = try events.drain(buffer[0..len]);
        for (0..5) |i| {
            const event = batch.next() orelse return error.TestUnexpectedResult;
            try expectEqual(@as(i32, @intCast(i)), event.user.code);
        }
        try expect(batch.next() == null);
        try expect(batch.next() == null);
        try expectEqual(@as(usize, 0), try events.count(.all));
    }
    var empty = try events.drain(&buffer);
    try expect(empty.next() == null);
}

test "an event pushed while draining waits for the next drain" {
    try headless.setUp();
    try start();
    defer finish();
    var buffer: [4]Event = undefined;
    for (1..buffer.len + 1) |len| {
        for (0..3) |i| {
            var pushed = userEvent(1, @intCast(i));
            try events.push(&pushed);
        }
        // Each event handled pushes one more, 10 past it.
        var seen: i32 = 0;
        var batch = try events.drain(buffer[0..len]);
        while (batch.next()) |event| : (seen += 1) {
            try expectEqual(seen, event.user.code);
            var answer = userEvent(1, seen + 10);
            try events.push(&answer);
        }
        try expectEqual(@as(i32, 3), seen);
        try expectEqual(@as(usize, 3), try events.count(.all));

        var later: i32 = 10;
        batch = try events.drain(buffer[0..len]);
        while (batch.next()) |event| : (later += 1) try expectEqual(later, event.user.code);
        try expectEqual(@as(i32, 13), later);
    }
}

test "a drain ends when a handler empties the queue, and one left early leaves the rest queued" {
    try headless.setUp();
    try start();
    defer finish();
    var buffer: [2]Event = undefined;
    for (0..5) |i| {
        var pushed = userEvent(1, @intCast(i));
        try events.push(&pushed);
    }
    var left = try events.drain(&buffer);
    try expect(left.next() != null);
    try expectEqual(@as(usize, 3), try events.count(.all));

    var emptied = try events.drain(&buffer);
    try expectEqual(@as(i32, 2), emptied.next().?.user.code);
    events.flush(.all);
    // The batch in the buffer is still handed out.
    try expectEqual(@as(i32, 3), emptied.next().?.user.code);
    try expect(emptied.next() == null);
}

test "text stays readable across a refill" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(.{ .video = true });
    events.flush(.all);
    // Each sends an event whose list of mime types is SDL's own memory,
    // which the next pump after it is taken frees.
    for ([_][:0]const u8{ "one", "two", "three" }) |text| try clipboard.setText(text);

    var lists: [3]ownership.Strings = undefined;
    var seen: usize = 0;
    var buffer: [1]Event = undefined;
    var batch = try events.drain(&buffer);
    while (batch.next()) |event| switch (event.kind()) {
        .clipboard_update => |update| {
            if (seen == lists.len) return error.TestUnexpectedResult;
            lists[seen] = update.getMimeTypes();
            seen += 1;
        },
        else => {},
    };
    try expectEqual(lists.len, seen);
    for (lists) |list| {
        try expect(list.len() > 0);
        try expect(std.mem.startsWith(u8, list.at(0), "text/plain"));
    }
}

test "push stamps an event that has no timestamp" {
    try headless.setUp();
    try start();
    defer finish();
    var pushed = userEvent(0, 0);
    pushed.common.timestamp = .fromRaw(0);
    const before = timer.getTicks();
    try events.push(&pushed);
    try expect(pushed.common.timestamp.raw() >= before.raw());
    const event = try events.poll() orelse return error.TestUnexpectedResult;
    try expectEqual(pushed.common.timestamp, event.common.timestamp);
}

test "peek, take, count, has and flush see only the range they are given" {
    try headless.setUp();
    try start();
    defer finish();
    var list = [_]Event{ eventOf(.quit), userEvent(2, 1), eventOf(.key_down), userEvent(2, 2) };
    try expectEqual(@as(usize, 4), try events.add(&list));
    try expectEqual(@as(usize, 4), try events.count(.all));
    try expectEqual(@as(usize, 2), try events.count(.user));
    try expect(events.has(.only(.quit)));
    try expect(events.has(.only(.key_down)));
    try expect(!events.has(.only(.key_up)));

    var buffer: [4]Event = undefined;
    const peeked = try events.peek(&buffer, .user);
    try expectEqual(@as(usize, 2), peeked.len);
    try expectEqual(@as(i32, 2), peeked[1].user.code);
    try expectEqual(@as(usize, 4), try events.count(.all));

    const taken = try events.take(buffer[0..1], .user);
    try expectEqual(@as(i32, 1), taken[0].user.code);
    try expectEqual(@as(usize, 3), try events.count(.all));

    events.flush(.only(.quit));
    try expect(!events.has(.only(.quit)));
    events.flush(.user);
    try expect(!events.has(.user));
    try expectEqual(@as(usize, 1), try events.count(.all));
    events.flush(.all);
    try expectEqual(@as(usize, 0), try events.count(.all));
}

test "the queue calls fail once events have stopped" {
    try headless.setUp();
    try start();
    var buffer: [1]Event = undefined;
    for (0..2) |i| {
        var queued = userEvent(0, @intCast(i));
        try events.push(&queued);
    }
    var batch = try events.drain(&buffer);
    try expect(batch.next() != null);
    finish();
    // A refill finds no queue: the drain is over.
    try expect(batch.next() == null);
    // SDL has a message of its own only for the first of these.
    err.setError("left by an earlier call", .{});
    try expectError(error.SdlFailed, events.take(&buffer, .all));
    try expect(std.mem.find(u8, err.lastError(), "not running") != null);
    err.setError("left by an earlier call", .{});
    try expectError(error.SdlFailed, events.peek(&buffer, .all));
    try expect(std.mem.find(u8, err.lastError(), "not running") != null);
    err.setError("left by an earlier call", .{});
    try expectError(error.SdlFailed, events.count(.all));
    try expect(std.mem.find(u8, err.lastError(), "not running") != null);
    err.setError("left by an earlier call", .{});
    try expectError(error.SdlFailed, events.add(&buffer));
    try expect(std.mem.find(u8, err.lastError(), "not running") != null);
    var pushed = userEvent(0, 0);
    // SDL sets no error for a push while events are not running: the
    // wrapper must neither call it a filter drop nor leave an older message.
    err.setError("left by an earlier call", .{});
    try expectError(error.SdlFailed, events.push(&pushed));
    try expect(std.mem.find(u8, err.lastError(), "not running") != null);
    // Each way to take events says so.
    err.clearError();
    try expectError(error.SdlFailed, events.drain(&buffer));
    try expect(std.mem.find(u8, err.lastError(), "not running") != null);
    err.clearError();
    try expectError(error.SdlFailed, events.poll());
    try expect(std.mem.find(u8, err.lastError(), "not running") != null);
    err.clearError();
    try expectError(error.SdlFailed, events.wait());
    try expect(std.mem.find(u8, err.lastError(), "not running") != null);
    for ([_]std.Io.Timeout{ .none, within(0), within(1) }) |timeout| {
        err.clearError();
        try expectError(error.SdlFailed, events.waitTimeout(io, timeout));
        try expect(std.mem.find(u8, err.lastError(), "not running") != null);
    }
}

test "the waits return a queued event, and a short wait on an empty queue times out" {
    try headless.setUp();
    try start();
    defer finish();
    var pushed = userEvent(3, 9);
    try events.push(&pushed);
    try expectEqual(@as(i32, 9), (try events.wait()).user.code);
    try events.push(&pushed);
    // Queued already, so each returns at once, however long it may wait.
    for ([_]std.Io.Timeout{ within(1000), .none, .{ .duration = .{ .raw = .max, .clock = .awake } } }) |timeout| {
        const got = (try events.waitTimeout(io, timeout)) orelse return error.TestUnexpectedResult;
        try expectEqual(@as(i32, 9), got.user.code);
        try events.push(&pushed);
    }
    events.flush(.all);
    try expect(try events.waitTimeout(io, within(1)) == null);
    try expect(try events.waitTimeout(io, within(-1)) == null);
}

test "an event type turned off is dropped from the queue, and SDL still queues a pushed one" {
    try headless.setUp();
    try start();
    defer finish();
    const own: EventType = @fromBackingInt(c.events.SDL_EVENT_USER + 4);
    var pushed = eventOf(own);
    try events.push(&pushed);
    try expect(events.enabled(own));
    events.setEnabled(own, false);
    defer events.setEnabled(own, true);
    try expect(!events.enabled(own));
    try expect(!events.has(.only(own)));
    try events.push(&pushed);
    try expect(events.has(.only(own)));
    events.setEnabled(own, true);
    try expect(events.enabled(own));
}

test "register hands out consecutive blocks, refuses 0, and never a block past the last type" {
    // SDL never gives types back, so this is the only test that registers:
    // once the space is used up it stays used up for the process.
    try headless.setUp();
    try expectEqual(@as(?events.Range, null), events.register(0));
    if (events.register(3)) |first| {
        try expect(first.first.isUser());
        try expectEqual(@backingInt(first.first) + 2, @backingInt(first.last));
        try expectEqual(first.last, first.at(2));
        try expect(first.contains(first.at(1)));
        try expect(!first.contains(.quit));
        const second = events.register(1) orelse return error.TestUnexpectedResult;
        try expectEqual(@backingInt(first.last) + 1, @backingInt(second.first));
        try expectEqual(second.first, second.last);
    }
    // A block of 65535 starts in the space and runs past its end: SDL hands
    // out its first type, and the wrapper refuses it.
    try expectEqual(@as(?events.Range, null), events.register(std.math.maxInt(u16)));
    try expectEqual(@as(?events.Range, null), events.register(1));
}

const Dropper = struct {
    dropped: EventType,
    seen: usize = 0,

    pub fn filter(self: *Dropper, event: *Event) bool {
        self.seen += 1;
        return event.getType() != self.dropped;
    }
};

test "a filter drops what it refuses, queued or pushed, and remove puts back the one before" {
    try headless.setUp();
    try start();
    defer finish();
    const baseline = callback.live();
    var early = eventOf(.key_up);
    try events.push(&early);

    var outer: Dropper = .{ .dropped = .key_up };
    const outer_filter = events.setFilter(&outer);
    try expect(!events.has(.only(.key_up)));
    try expectEqual(@as(usize, 1), outer.seen);

    var refused = eventOf(.key_up);
    err.setError("zplatform test: not cleared", .{});
    try expectError(error.Filtered, events.push(&refused));
    try expectEqualStrings("", err.lastError());

    var inner: Dropper = .{ .dropped = .key_down };
    const inner_filter = events.setFilter(&inner);
    var allowed = eventOf(.key_up);
    try events.push(&allowed);
    var blocked = eventOf(.key_down);
    try expectError(error.Filtered, events.push(&blocked));
    if (baseline) |count| try expectEqual(count + 2, callback.live().?);

    inner_filter.remove();
    try expect(!events.has(.only(.key_up)));
    outer_filter.remove();
    try events.push(&refused);
    try expect(events.has(.only(.key_up)));
    try expectEqual(baseline, callback.live());
}

const Counter = struct {
    types: [8]EventType = undefined,
    count: usize = 0,

    pub fn watch(self: *Counter, event: *const Event) void {
        if (self.count < self.types.len) self.types[self.count] = event.getType();
        self.count += 1;
    }
};

test "filters and a watch set before events stop are gone after it, and are still removed" {
    try headless.setUp();
    const baseline = callback.live();
    var counter: Counter = .{};
    var outer: Dropper = .{ .dropped = .key_up };
    var inner: Dropper = .{ .dropped = .key_up };
    try start();
    const watch = events.addWatch(&counter) catch |failure| {
        finish();
        return failure;
    };
    const outer_filter = events.setFilter(&outer);
    const inner_filter = events.setFilter(&inner);
    finish();
    inner_filter.remove();

    try start();
    defer finish();
    const seen = outer.seen + inner.seen + counter.count;
    var pushed = eventOf(.key_up);
    try events.push(&pushed);
    try expect(events.has(.only(.key_up)));
    try expectEqual(seen, outer.seen + inner.seen + counter.count);
    outer_filter.remove();
    watch.remove();
    try expectEqual(baseline, callback.live());
}

test "a watch sees each event pushed after the filter passed it, until it is removed" {
    try headless.setUp();
    try start();
    defer finish();
    const baseline = callback.live();
    var counter: Counter = .{};
    const watch = try events.addWatch(&counter);
    var dropper: Dropper = .{ .dropped = .key_up };
    const filter = events.setFilter(&dropper);
    var first = eventOf(.quit);
    try events.push(&first);
    var dropped = eventOf(.key_up);
    try expectError(error.Filtered, events.push(&dropped));
    filter.remove();
    watch.remove();
    var after = eventOf(.quit);
    try events.push(&after);
    try expectEqual(@as(usize, 1), counter.count);
    try expectEqual(EventType.quit, counter.types[0]);
    try expectEqual(baseline, callback.live());
}

/// Removes the watch `target` the first time it runs, as a filter or a watch.
const WatchEnder = struct {
    target: ?events.Watch = null,

    pub fn filter(self: *WatchEnder, _: *Event) bool {
        self.end();
        return true;
    }

    pub fn watch(self: *WatchEnder, _: *const Event) void {
        self.end();
    }

    fn end(self: *WatchEnder) void {
        const target = self.target orelse return;
        self.target = null;
        target.remove();
    }
};

test "a watch removed inside the filter is not called again, and another sees each event once" {
    try headless.setUp();
    try start();
    defer finish();
    const baseline = callback.live();
    for ([_]bool{ true, false }) |first_ends| {
        var ended: Counter = .{};
        var kept: Counter = .{};
        const first = try events.addWatch(if (first_ends) &ended else &kept);
        const last = try events.addWatch(if (first_ends) &kept else &ended);
        var ender: WatchEnder = .{};
        const filter = events.setFilter(&ender);
        ender.target = if (first_ends) first else last;
        for (1..4) |pushes| {
            var pushed = eventOf(.quit);
            try events.push(&pushed);
            try expectEqual(@as(usize, 0), ended.count);
            try expectEqual(pushes, kept.count);
        }
        filter.remove();
        (if (first_ends) last else first).remove();
        try expectEqual(baseline, callback.live());
    }
}

test "a watch removed inside another watch is not called again" {
    try headless.setUp();
    try start();
    defer finish();
    const baseline = callback.live();
    var ender: WatchEnder = .{};
    var ended: Counter = .{};
    const ending = try events.addWatch(&ender);
    ender.target = try events.addWatch(&ended);
    for (0..2) |_| {
        var pushed = eventOf(.quit);
        try events.push(&pushed);
    }
    try expectEqual(@as(usize, 0), ended.count);
    ending.remove();
    try expectEqual(baseline, callback.live());
}

test "a watch removed after a restart leaves the new watch of the same context" {
    try headless.setUp();
    const baseline = callback.live();
    var counter: Counter = .{};
    try start();
    const old = events.addWatch(&counter) catch |failure| {
        finish();
        return failure;
    };
    finish();

    try start();
    defer finish();
    const new = try events.addWatch(&counter);
    old.remove();
    counter.count = 0;
    var pushed = eventOf(.quit);
    try events.push(&pushed);
    try expectEqual(@as(usize, 1), counter.count);
    new.remove();
    try events.push(&pushed);
    try expectEqual(@as(usize, 1), counter.count);
    try expectEqual(baseline, callback.live());
}

/// Removes both `targets` the first time it runs.
const PairEnder = struct {
    targets: ?[2]events.Watch = null,

    pub fn watch(self: *PairEnder, _: *const Event) void {
        const targets = self.targets orelse return;
        self.targets = null;
        for (targets) |target| target.remove();
    }
};

test "one context's two watches are each removed inside another watch" {
    try headless.setUp();
    try start();
    defer finish();
    const baseline = callback.live();
    var counter: Counter = .{};
    var ender: PairEnder = .{};
    const first = try events.addWatch(&counter);
    const second = try events.addWatch(&counter);
    const ending = try events.addWatch(&ender);
    var pushed = eventOf(.quit);
    try events.push(&pushed);
    try expectEqual(@as(usize, 2), counter.count);
    ender.targets = .{ first, second };
    try events.push(&pushed);
    try expectEqual(@as(usize, 4), counter.count);
    try events.push(&pushed);
    try expectEqual(@as(usize, 4), counter.count);
    ending.remove();
    try expectEqual(baseline, callback.live());
}

/// Pushes an event and then removes `target`, the first time it runs.
const PushEnder = struct {
    target: ?events.Watch = null,

    pub fn watch(self: *PushEnder, _: *const Event) void {
        const target = self.target orelse return;
        self.target = null;
        var pushed = eventOf(.key_up);
        events.push(&pushed) catch {};
        target.remove();
    }
};

test "a watch removed after a push inside another watch is not called again" {
    try headless.setUp();
    try start();
    defer finish();
    const baseline = callback.live();
    var ender: PushEnder = .{};
    var counter: Counter = .{};
    const ending = try events.addWatch(&ender);
    ender.target = try events.addWatch(&counter);
    var pushed = eventOf(.quit);
    try events.push(&pushed);
    // The event pushed inside, and not the one around it.
    try expectEqual(@as(usize, 1), counter.count);
    try expectEqual(EventType.key_up, counter.types[0]);
    ending.remove();
    try expectEqual(baseline, callback.live());
}

const OddCodes = struct {
    pub fn filter(_: OddCodes, event: *Event) bool {
        return @rem(event.user.code, 2) == 0;
    }
};

const Seen = struct {
    count: usize = 0,

    pub fn filter(self: *Seen, _: *Event) bool {
        self.count += 1;
        return true;
    }
};

test "filter runs over the queue once, by value or by pointer, and drops what it refuses" {
    try headless.setUp();
    try start();
    defer finish();
    for (0..4) |i| {
        var pushed = userEvent(5, @intCast(i));
        try events.push(&pushed);
    }
    events.filter(OddCodes{});
    var seen: Seen = .{};
    events.filter(&seen);
    try expectEqual(@as(usize, 2), seen.count);
    var buffer: [4]Event = undefined;
    const kept = try takeAll(&buffer);
    try expectEqual(@as(usize, 2), kept.len);
    try expectEqual(@as(i32, 0), kept[0].user.code);
    try expectEqual(@as(i32, 2), kept[1].user.code);
}

test "getWindow finds the window an event names, and describe gives SDL's line" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(.{ .video = true });
    const window = try windows.create("zplatform events test", 64, 64, .{});
    defer window.destroy();
    var event = eventOf(.window_exposed);
    event.window.windowID = try window.getId();
    try expectEqual(window, event.getWindow().?);
    try expectEqual(@as(?*video.Window, null), eventOf(.quit).getWindow());

    var buffer: [256]u8 = undefined;
    const line = event.describe(&buffer);
    try expect(std.mem.find(u8, line, "SDL_EVENT_WINDOW_EXPOSED") != null);
    var short: [8]u8 = undefined;
    try expectEqual(@as(usize, 7), event.describe(&short).len);
    try expectEqualStrings("", event.describe(&.{}));
}

test "text editing reads its composition, and its selection in code points and in bytes" {
    try headless.setUp();
    var event = eventOf(.text_editing);
    // "añ日x": a, ñ (2 bytes), 日 (3 bytes), x.
    event.edit.text = "a\xc3\xb1\xe6\x97\xa5x";
    event.edit.start = 1;
    event.edit.length = 2;
    const edit = switch (event.kind()) {
        .text_editing => |edit| edit,
        else => return error.TestUnexpectedResult,
    };
    try expectEqualStrings("a\xc3\xb1\xe6\x97\xa5x", edit.getText());
    try expectEqual(events.Selection{ .start = 1, .length = 2 }, edit.getSelection().?);
    const bytes = edit.getSelectionBytes().?;
    try expectEqual(events.TextRange{ .start = 1, .end = 6 }, bytes);
    try expectEqualStrings("\xc3\xb1\xe6\x97\xa5", edit.getText()[bytes.start..bytes.end]);

    // A cursor alone: no length.
    event.edit.start = 3;
    event.edit.length = -1;
    try expectEqual(events.Selection{ .start = 3, .length = 0 }, edit.getSelection().?);
    try expectEqual(events.TextRange{ .start = 6, .end = 6 }, edit.getSelectionBytes().?);

    // Past the end: clamped to it.
    event.edit.start = 9;
    try expectEqual(events.TextRange{ .start = 7, .end = 7 }, edit.getSelectionBytes().?);

    // Neither reported.
    event.edit.start = -1;
    try expectEqual(@as(?events.Selection, null), edit.getSelection());
    try expectEqual(@as(?events.TextRange, null), edit.getSelectionBytes());
    event.edit.text = null;
    try expectEqualStrings("", edit.getText());
}

test "text editing candidates read as a list, with the selected one and the layout" {
    try headless.setUp();
    var event = eventOf(.text_editing_candidates);
    const list = [_]?[*:0]const u8{ "\xe6\x97\xa5", "\xe6\x9c\xac", null };
    event.edit_candidates.candidates = &list;
    event.edit_candidates.num_candidates = 3;
    event.edit_candidates.selected_candidate = 1;
    event.edit_candidates.horizontal = true;
    const edit = switch (event.kind()) {
        .text_editing_candidates => |edit| edit,
        else => return error.TestUnexpectedResult,
    };
    const candidates = edit.getCandidates();
    try expectEqual(@as(usize, 3), candidates.len());
    try expectEqualStrings("\xe6\x97\xa5", candidates.at(0));
    try expectEqualStrings("\xe6\x9c\xac", candidates.at(1));
    try expectEqualStrings("", candidates.at(2));
    try expectEqual(@as(?usize, 1), edit.getSelected());
    try expect(edit.horizontal);

    event.edit_candidates.selected_candidate = -1;
    try expectEqual(@as(?usize, null), edit.getSelected());
    event.edit_candidates.selected_candidate = 3;
    try expectEqual(@as(?usize, null), edit.getSelected());
    event.edit_candidates.candidates = null;
    try expectEqual(@as(usize, 0), edit.getCandidates().len());
}

test "text input, drops, the clipboard and mouse buttons read through their accessors" {
    try headless.setUp();
    var text = eventOf(.text_input);
    text.text.text = "typed";
    try expectEqualStrings("typed", text.kind().text_input.getText());
    text.text.text = null;
    try expectEqualStrings("", text.text.getText());

    var drop = eventOf(.drop_file);
    drop.drop.data = "/tmp/a file";
    drop.drop.source = "Finder";
    try expectEqualStrings("/tmp/a file", drop.kind().drop_file.getData().?);
    try expectEqualStrings("Finder", drop.drop.getSource().?);
    drop.drop.data = null;
    try expectEqual(@as(?[:0]const u8, null), drop.drop.getData());

    var clip = eventOf(.clipboard_update);
    var types = [_]?[*:0]const u8{ "text/plain", "image/png" };
    clip.clipboard.mime_types = &types;
    clip.clipboard.num_mime_types = 2;
    const mime = clip.kind().clipboard_update.getMimeTypes();
    try expectEqual(@as(usize, 2), mime.len());
    try expectEqualStrings("image/png", mime.at(1));
    clip.clipboard.num_mime_types = -1;
    try expectEqual(@as(usize, 0), clip.clipboard.getMimeTypes().len());

    var button = eventOf(.mouse_button_down);
    button.button.button = c.mouse.SDL_BUTTON_RIGHT;
    try expectEqual(@import("mouse.zig").Button.right, button.kind().mouse_button_down.getButton());

    var common = eventOf(.locale_changed);
    try expectEqual(EventType.locale_changed, common.kind().locale_changed.getType());
    var user = userEvent(6, 0);
    try expectEqual(@as(c.events.SDL_EventType, c.events.SDL_EVENT_USER + 6), @backingInt(user.kind().user.getType()));
    _ = &common;
}

test "joystick and gamepad events hold the API's hat, power state, sensor kind, axis and button" {
    try headless.setUp();
    var hat = eventOf(.joystick_hat_motion);
    hat.jhat.value = .left_down;
    try expectEqual(c.joystick.SDL_HAT_LEFTDOWN, hat.toRaw().jhat.value);

    var battery = eventOf(.joystick_battery_updated);
    battery.jbattery.state = .charging;
    try expectEqual(c.power.SDL_POWERSTATE_CHARGING, battery.toRaw().jbattery.state);
    // A state SDL does not name (its failure value, from an app's own
    // event) reads as itself: the enum is open.
    battery.jbattery.state = @fromBackingInt(c.power.SDL_POWERSTATE_ERROR);
    try expectEqual(c.power.SDL_POWERSTATE_ERROR, battery.toRaw().jbattery.state);

    var reading = eventOf(.gamepad_sensor_update);
    reading.gsensor.sensor = .gyro;
    try expectEqual(@as(i32, c.sensor.SDL_SENSOR_GYRO), reading.toRaw().gsensor.sensor);

    var axis = eventOf(.gamepad_axis_motion);
    axis.gaxis.axis = c.gamepad.SDL_GAMEPAD_AXIS_RIGHT_TRIGGER;
    try expectEqual(@as(?@import("gamepad.zig").Axis, .right_trigger), axis.kind().gamepad_axis_motion.getAxis());
    axis.gaxis.axis = 200;
    try expectEqual(null, axis.gaxis.getAxis());

    var button = eventOf(.gamepad_button_down);
    button.gbutton.button = c.gamepad.SDL_GAMEPAD_BUTTON_START;
    try expectEqual(@as(?@import("gamepad.zig").Button, .start), button.kind().gamepad_button_down.getButton());
    button.gbutton.button = 200;
    try expectEqual(null, button.gbutton.getButton());
}

test "a range covers its ends, and only a type names one" {
    try headless.setUp();
    try expect(events.Range.all.contains(.quit));
    try expect(events.Range.window.contains(.window_shown));
    try expect(events.Range.window.contains(.window_hdr_state_changed));
    try expect(!events.Range.window.contains(.key_down));
    try expect(events.Range.display.contains(.display_orientation));
    try expect(events.Range.only(.quit).contains(.quit));
    try expect(!events.Range.only(.quit).contains(.terminating));
    try expectEqual(EventType.window_hidden, events.Range.window.at(1));
}

const EmptyPoll = struct {
    pub fn run(_: EmptyPoll) !void {
        while (try events.poll()) |_| {}
    }
};

const PushedPoll = struct {
    pub fn run(_: PushedPoll) !void {
        for (0..16) |i| {
            var pushed = userEvent(7, @intCast(i));
            try events.push(&pushed);
        }
        var n: usize = 0;
        while (try events.poll()) |_| n += 1;
        if (n != 16) return error.TestUnexpectedResult;
    }
};

const EmptyDrain = struct {
    pub fn run(_: EmptyDrain) !void {
        var buffer: [32]Event = undefined;
        var batch = try events.drain(&buffer);
        while (batch.next()) |_| {}
    }
};

/// Pushes 16 events and drains them, through a buffer of `len`.
const PushedDrain = struct {
    len: usize,

    pub fn run(self: PushedDrain) !void {
        for (0..16) |i| {
            var pushed = userEvent(7, @intCast(i));
            try events.push(&pushed);
        }
        var buffer: [32]Event = undefined;
        var batch = try events.drain(buffer[0..self.len]);
        var n: usize = 0;
        while (batch.next()) |_| n += 1;
        if (n != 16) return error.TestUnexpectedResult;
    }
};

test "polling allocates nothing, on an empty queue and on one holding pushed events" {
    try headless.setUp();
    try start();
    defer finish();
    try allocation.expectNone(EmptyPoll{});
    try allocation.expectNone(PushedPoll{});
    try allocation.expectNone(EmptyDrain{});
    try allocation.expectNone(PushedDrain{ .len = 32 });
    // Three refills.
    try allocation.expectNone(PushedDrain{ .len = 5 });
}
