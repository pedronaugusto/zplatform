const std = @import("std");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const events = @import("events.zig");
const init = @import("init.zig");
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

const stop: init.Flags = .{ .events = true };

/// Starts events with an empty queue; `finish` stops them.
fn start() !void {
    try headless.setUp();
    try init.init(stop);
    events.flushEvents(.all);
}

fn finish() void {
    init.quitSubSystem(stop);
}

/// An event of `event_type` and nothing else, its timestamp set so that
/// SDL keeps it.
fn eventOf(event_type: EventType) Event {
    var event: Event = .zero;
    event.common.type = @backingInt(event_type);
    event.common.timestamp = .fromRaw(1);
    return event;
}

/// The app's own event of type `user + offset`, with `code`.
fn userEvent(offset: u32, code: i32) Event {
    var event: Event = .zero;
    event.user.type = c.events.SDL_EVENT_USER + offset;
    event.user.code = code;
    event.user.timestamp = .fromRaw(1);
    return event;
}

/// Takes the queued events, without pumping.
fn drain(buffer: []Event) ![]Event {
    return events.getEvents(buffer, .all);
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
        try events.pushEvent(&pushed);
        var buffer: [2]Event = undefined;
        const got = try drain(&buffer);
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
        try events.pushEvent(&pushed);
        var buffer: [1]Event = undefined;
        const got = try drain(&buffer);
        try expectEqual(@as(usize, 1), got.len);
        try expectEqualStrings(case[1], @tagName(got[0].kind()));
        try expectEqual(case[0], @backingInt(got[0].getType()));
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

test "pollEvent hands back pushed events in order, then null to end the cycle" {
    try headless.setUp();
    try start();
    defer finish();
    for (0..3) |i| {
        var pushed = userEvent(0, @intCast(i));
        try events.pushEvent(&pushed);
    }
    for (0..3) |i| {
        const event = events.pollEvent() orelse return error.TestUnexpectedResult;
        try expectEqual(@as(i32, @intCast(i)), event.user.code);
    }
    try expect(events.pollEvent() == null);
}

test "pollEvents takes what fits and leaves the rest queued" {
    try headless.setUp();
    try start();
    defer finish();
    for (0..5) |i| {
        var pushed = userEvent(1, @intCast(i));
        try events.pushEvent(&pushed);
    }
    var buffer: [3]Event = undefined;
    const first = events.pollEvents(&buffer);
    try expectEqual(@as(usize, 3), first.len);
    try expectEqual(@as(i32, 0), first[0].user.code);
    try expectEqual(@as(i32, 2), first[2].user.code);
    const rest = events.pollEvents(&buffer);
    try expectEqual(@as(usize, 2), rest.len);
    try expectEqual(@as(i32, 4), rest[1].user.code);
    try expectEqual(@as(usize, 0), events.pollEvents(&buffer).len);
    try expectEqual(@as(usize, 0), events.pollEvents(buffer[0..0]).len);
}

test "pushEvent stamps an event that has no timestamp" {
    try headless.setUp();
    try start();
    defer finish();
    var pushed = userEvent(0, 0);
    pushed.common.timestamp = .fromRaw(0);
    const before = timer.getTicksNs();
    try events.pushEvent(&pushed);
    try expect(pushed.common.timestamp.raw() >= before.raw());
    const event = events.pollEvent() orelse return error.TestUnexpectedResult;
    try expectEqual(pushed.common.timestamp, event.common.timestamp);
}

test "peep, get, count, has and flush see only the range they are given" {
    try headless.setUp();
    try start();
    defer finish();
    var list = [_]Event{ eventOf(.quit), userEvent(2, 1), eventOf(.key_down), userEvent(2, 2) };
    try expectEqual(@as(usize, 4), try events.addEvents(&list));
    try expectEqual(@as(usize, 4), try events.countEvents(.all));
    try expectEqual(@as(usize, 2), try events.countEvents(.user));
    try expect(events.hasEvent(.quit));
    try expect(events.hasEvents(.only(.key_down)));
    try expect(!events.hasEvent(.key_up));

    var buffer: [4]Event = undefined;
    const peeked = try events.peepEvents(&buffer, .user);
    try expectEqual(@as(usize, 2), peeked.len);
    try expectEqual(@as(i32, 2), peeked[1].user.code);
    try expectEqual(@as(usize, 4), try events.countEvents(.all));

    const taken = try events.getEvents(buffer[0..1], .user);
    try expectEqual(@as(i32, 1), taken[0].user.code);
    try expectEqual(@as(usize, 3), try events.countEvents(.all));

    events.flushEvent(.quit);
    try expect(!events.hasEvent(.quit));
    events.flushEvents(.user);
    try expect(!events.hasEvents(.user));
    try expectEqual(@as(usize, 1), try events.countEvents(.all));
    events.flushEvents(.all);
    try expectEqual(@as(usize, 0), try events.countEvents(.all));
}

test "the queue calls fail once events have stopped" {
    try headless.setUp();
    try start();
    finish();
    var buffer: [1]Event = undefined;
    try expectError(error.SdlFailed, events.getEvents(&buffer, .all));
    try expect(std.mem.find(u8, err.lastError(), "shut down") != null);
    try expectError(error.SdlFailed, events.peepEvents(&buffer, .all));
    try expectError(error.SdlFailed, events.countEvents(.all));
    try expectError(error.SdlFailed, events.addEvents(&buffer));
    var pushed = userEvent(0, 0);
    // SDL sets no error for a push while events are not running: the
    // wrapper must still not call it a filter drop.
    err.clearError();
    try expectError(error.SdlFailed, events.pushEvent(&pushed));
    try expect(std.mem.find(u8, err.lastError(), "not running") != null);
    try expectEqual(@as(usize, 0), events.pollEvents(&buffer).len);
    try expectError(error.SdlFailed, events.waitEvent());
    try expect(try events.waitEventTimeout(.fromRaw(1)) == null);
}

test "the waits return a queued event, and a short wait on an empty queue times out" {
    try headless.setUp();
    try start();
    defer finish();
    var pushed = userEvent(3, 9);
    try events.pushEvent(&pushed);
    try expectEqual(@as(i32, 9), (try events.waitEvent()).user.code);
    try events.pushEvent(&pushed);
    const got = (try events.waitEventTimeout(.fromRaw(1000))) orelse return error.TestUnexpectedResult;
    try expectEqual(@as(i32, 9), got.user.code);
    try expect(try events.waitEventTimeout(.fromRaw(1)) == null);
    try expectError(error.TooLong, events.waitEventTimeout(.fromRaw(std.math.maxInt(u32))));
}

test "an event type turned off is dropped from the queue, and SDL still queues a pushed one" {
    try headless.setUp();
    try start();
    defer finish();
    const own: EventType = @fromBackingInt(c.events.SDL_EVENT_USER + 4);
    var pushed = eventOf(own);
    try events.pushEvent(&pushed);
    try expect(events.eventEnabled(own));
    events.setEventEnabled(own, false);
    defer events.setEventEnabled(own, true);
    try expect(!events.eventEnabled(own));
    try expect(!events.hasEvent(own));
    try events.pushEvent(&pushed);
    try expect(events.hasEvent(own));
    events.setEventEnabled(own, true);
    try expect(events.eventEnabled(own));
}

test "registerEvents hands out consecutive blocks, refuses 0, and never a block past the last type" {
    // SDL never gives types back, so this is the only test that registers:
    // once the space is used up it stays used up for the process.
    try headless.setUp();
    try expectEqual(@as(?events.Range, null), events.registerEvents(0));
    if (events.registerEvents(3)) |first| {
        try expect(first.first.isUser());
        try expectEqual(@backingInt(first.first) + 2, @backingInt(first.last));
        try expectEqual(first.last, first.at(2));
        try expect(first.contains(first.at(1)));
        try expect(!first.contains(.quit));
        const second = events.registerEvents(1) orelse return error.TestUnexpectedResult;
        try expectEqual(@backingInt(first.last) + 1, @backingInt(second.first));
        try expectEqual(second.first, second.last);
    }
    // A block of 65535 starts in the space and runs past its end: SDL hands
    // out its first type, and the wrapper refuses it.
    try expectEqual(@as(?events.Range, null), events.registerEvents(std.math.maxInt(u16)));
    try expectEqual(@as(?events.Range, null), events.registerEvents(1));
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
    try events.pushEvent(&early);

    var outer: Dropper = .{ .dropped = .key_up };
    const outer_filter = events.setFilter(&outer);
    try expect(!events.hasEvent(.key_up));
    try expectEqual(@as(usize, 1), outer.seen);

    var refused = eventOf(.key_up);
    err.setError("zplatform test: not cleared", .{});
    try expectError(error.Filtered, events.pushEvent(&refused));
    try expectEqualStrings("", err.lastError());

    var inner: Dropper = .{ .dropped = .key_down };
    const inner_filter = events.setFilter(&inner);
    var allowed = eventOf(.key_up);
    try events.pushEvent(&allowed);
    var blocked = eventOf(.key_down);
    try expectError(error.Filtered, events.pushEvent(&blocked));
    if (baseline) |count| try expectEqual(count + 2, callback.live().?);

    inner_filter.remove();
    try expect(!events.hasEvent(.key_up));
    outer_filter.remove();
    try events.pushEvent(&refused);
    try expect(events.hasEvent(.key_up));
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
    try events.pushEvent(&first);
    var dropped = eventOf(.key_up);
    try expectError(error.Filtered, events.pushEvent(&dropped));
    filter.remove();
    watch.remove();
    var after = eventOf(.quit);
    try events.pushEvent(&after);
    try expectEqual(@as(usize, 1), counter.count);
    try expectEqual(EventType.quit, counter.types[0]);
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

test "filterEvents runs over the queue once, by value or by pointer, and drops what it refuses" {
    try headless.setUp();
    try start();
    defer finish();
    for (0..4) |i| {
        var pushed = userEvent(5, @intCast(i));
        try events.pushEvent(&pushed);
    }
    events.filterEvents(OddCodes{});
    var seen: Seen = .{};
    events.filterEvents(&seen);
    try expectEqual(@as(usize, 2), seen.count);
    var buffer: [4]Event = undefined;
    const kept = try drain(&buffer);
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
    try expectEqual(@import("mouse.zig").MouseButton.right, button.kind().mouse_button_down.getButton());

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
    try expectEqual(@as(?@import("gamepad.zig").GamepadAxis, .right_trigger), axis.kind().gamepad_axis_motion.getAxis());
    axis.gaxis.axis = 200;
    try expectEqual(null, axis.gaxis.getAxis());

    var button = eventOf(.gamepad_button_down);
    button.gbutton.button = c.gamepad.SDL_GAMEPAD_BUTTON_START;
    try expectEqual(@as(?@import("gamepad.zig").GamepadButton, .start), button.kind().gamepad_button_down.getButton());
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
    pub fn run(_: EmptyPoll) void {
        while (events.pollEvent()) |_| {}
    }
};

const PushedPoll = struct {
    pub fn run(_: PushedPoll) !void {
        for (0..16) |i| {
            var pushed = userEvent(7, @intCast(i));
            try events.pushEvent(&pushed);
        }
        var n: usize = 0;
        while (events.pollEvent()) |_| n += 1;
        if (n != 16) return error.TestUnexpectedResult;
    }
};

const PushedPollMany = struct {
    pub fn run(_: PushedPollMany) !void {
        for (0..16) |i| {
            var pushed = userEvent(7, @intCast(i));
            try events.pushEvent(&pushed);
        }
        var buffer: [32]Event = undefined;
        if (events.pollEvents(&buffer).len != 16) return error.TestUnexpectedResult;
        if (events.pollEvents(&buffer).len != 0) return error.TestUnexpectedResult;
    }
};

test "polling allocates nothing, on an empty queue and on one holding pushed events" {
    try headless.setUp();
    try start();
    defer finish();
    try allocation.expectNone(EmptyPoll{});
    try allocation.expectNone(PushedPoll{});
    try allocation.expectNone(PushedPollMany{});
}
