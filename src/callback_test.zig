const std = @import("std");
const c = @import("c.zig");
const callback = @import("callback.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualSlices = std.testing.expectEqualSlices;
const expectEqualStrings = std.testing.expectEqualStrings;

//=============================================================================
// One-call callbacks: SDL_qsort_r calls its compare only during the call.
//=============================================================================

fn sort(values: []i32, context: anytype) void {
    var pair = callback.once(c.stdinc.SDL_CompareCallback_r, "compare", context);
    c.stdinc.SDL_qsort_r(values.ptr, values.len, @sizeOf(i32), pair.function(), pair.userdata());
}

fn read(element: ?*const anyopaque) i32 {
    // safe: SDL_qsort_r hands back pointers into the i32 array it sorts.
    const value: *const i32 = @ptrCast(@alignCast(element.?));
    return value.*;
}

const Descending = struct {
    pub fn compare(_: Descending, a: ?*const anyopaque, b: ?*const anyopaque) c_int {
        return @as(c_int, @intFromBool(read(b) > read(a))) - @intFromBool(read(b) < read(a));
    }
};

const Counting = struct {
    calls: usize = 0,
    pub fn compare(self: *Counting, a: ?*const anyopaque, b: ?*const anyopaque) c_int {
        self.calls += 1;
        return @as(c_int, @intFromBool(read(a) > read(b))) - @intFromBool(read(a) < read(b));
    }
};

test "a one-call callback takes a value context, kept for the call" {
    try headless.setUp();
    var values = [_]i32{ 3, 9, 1, 7 };
    sort(&values, Descending{});
    try expectEqualSlices(i32, &.{ 9, 7, 3, 1 }, &values);
}

test "a one-call callback takes a pointer context and mutates it" {
    try headless.setUp();
    var values = [_]i32{ 4, 2, 8, 6, 0 };
    var counting: Counting = .{};
    sort(&values, &counting);
    try expectEqualSlices(i32, &.{ 0, 2, 4, 6, 8 }, &values);
    try expect(counting.calls > 0);
}

//=============================================================================
// Stored callbacks: a hint observer, called on the thread that sets the hint.
//=============================================================================

const hint_name = "ZPLATFORM_TEST_HINT";

const Observer = struct {
    calls: usize = 0,
    last: [32]u8 = undefined,
    last_len: usize = 0,
    thread: std.Thread.Id = 0,

    pub fn changed(self: *Observer, name: ?[*:0]const u8, old: ?[*:0]const u8, new: ?[*:0]const u8) void {
        _ = old;
        std.debug.assert(std.mem.eql(u8, std.mem.span(name.?), hint_name));
        self.calls += 1;
        self.thread = std.Thread.getCurrentId();
        const text = if (new) |v| std.mem.span(v) else "";
        self.last_len = @min(text.len, self.last.len);
        @memcpy(self.last[0..self.last_len], text[0..self.last_len]);
    }

    pub fn value(self: *const Observer) []const u8 {
        return self.last[0..self.last_len];
    }
};

test "a stored callback runs until its token removes it, on the thread that sets the hint" {
    try headless.setUp();
    const baseline = callback.live();
    if (!c.hints.SDL_SetHint(hint_name, "first")) return error.SdlFailed;

    var observer: Observer = .{};
    const pending = callback.stored(c.hints.SDL_HintCallback, "changed", &observer);
    if (!c.hints.SDL_AddHintCallback(hint_name, pending.function, pending.userdata)) return error.SdlFailed;
    const token = pending.commit();
    if (baseline) |count| try expectEqual(count + 1, callback.live().?);

    // SDL calls a new observer at once with the current value.
    try expectEqual(@as(usize, 1), observer.calls);
    try expectEqualStrings("first", observer.value());

    if (!c.hints.SDL_SetHint(hint_name, "second")) return error.SdlFailed;
    try expectEqual(@as(usize, 2), observer.calls);
    try expectEqualStrings("second", observer.value());
    try expectEqual(std.Thread.getCurrentId(), observer.thread);

    c.hints.SDL_RemoveHintCallback(hint_name, token.function, token.userdata);
    token.release();
    try expectEqual(baseline, callback.live());

    if (!c.hints.SDL_SetHint(hint_name, "third")) return error.SdlFailed;
    try expectEqual(@as(usize, 2), observer.calls);
}

//=============================================================================
// Stored callbacks on SDL's own thread: a timer.
//=============================================================================

const Alarm = struct {
    fired: std.atomic.Value(bool) = .init(false),
    thread: std.atomic.Value(std.Thread.Id) = .init(0),

    pub fn ring(self: *Alarm, id: c.timer.SDL_TimerID, interval: u32) u32 {
        _ = id;
        _ = interval;
        self.thread.store(std.Thread.getCurrentId(), .monotonic);
        self.fired.store(true, .release);
        return 0; // once: SDL removes the timer
    }
};

test "a stored timer callback runs on SDL's timer thread" {
    try headless.setUp();
    var alarm: Alarm = .{};
    const pending = callback.stored(c.timer.SDL_TimerCallback, "ring", &alarm);
    const id = c.timer.SDL_AddTimer(1, pending.function, pending.userdata);
    if (id == 0) return error.SdlFailed;
    const token = pending.commit();
    defer token.release();

    var waited: u32 = 0;
    while (!alarm.fired.load(.acquire)) : (waited += 1) {
        if (waited == 5_000) return error.TimerNeverFired;
        c.timer.SDL_Delay(1);
    }
    try expect(alarm.thread.load(.monotonic) != std.Thread.getCurrentId());
    // The callback returned 0, so SDL removed the timer itself.
    _ = c.timer.SDL_RemoveTimer(id);
}

//=============================================================================
// The thunk's routing, without SDL: userdata last, and the refusals.
//=============================================================================

const HitTest = struct {
    draggable_above: c_int,
    pub fn hit(self: HitTest, window: ?*c.video.SDL_Window, area: ?*const c.rect.SDL_Point) c.video.SDL_HitTestResult {
        std.debug.assert(window == null);
        return if (area.?.y < self.draggable_above) c.video.SDL_HITTEST_DRAGGABLE else c.video.SDL_HITTEST_NORMAL;
    }
};

test "a thunk finds userdata where SDL puts it, last included" {
    try headless.setUp();
    var context: HitTest = .{ .draggable_above = 20 };
    const function = callback.thunk(c.video.SDL_HitTest, *HitTest, "hit");
    const top: c.rect.SDL_Point = .{ .x = 5, .y = 10 };
    const middle: c.rect.SDL_Point = .{ .x = 5, .y = 50 };
    try expectEqual(c.video.SDL_HITTEST_DRAGGABLE, function(null, &top, &context));
    try expectEqual(c.video.SDL_HITTEST_NORMAL, function(null, &middle, &context));
}

const Refused = struct {
    pub fn failing(_: *Refused, _: ?*const anyopaque, _: ?*const anyopaque) error{Nope}!c_int {
        return error.Nope;
    }
    pub fn short(_: *Refused, _: ?*const anyopaque) c_int {
        return 0;
    }
    pub fn wide(_: *Refused, _: ?*const anyopaque, _: ?*const anyopaque) i64 {
        return 0;
    }
    pub fn mutating(_: *Refused, _: ?*const anyopaque, _: ?*const anyopaque) c_int {
        return 0;
    }
    pub fn fine(_: *const Refused, _: ?*const anyopaque, _: ?*const anyopaque) c_int {
        return 0;
    }
};

test "a handler that could unwind into SDL, or does not match SDL's signature, does not compile" {
    try headless.setUp();
    const Compare = c.stdinc.SDL_CompareCallback_r;
    comptime {
        std.debug.assert(callback.problem(Compare, *Refused, "failing") != null);
        std.debug.assert(callback.problem(Compare, *Refused, "short") != null);
        std.debug.assert(callback.problem(Compare, *Refused, "wide") != null);
        std.debug.assert(callback.problem(Compare, *Refused, "missing") != null);
        std.debug.assert(callback.problem(Compare, *const Refused, "mutating") != null);
        std.debug.assert(callback.problem(Compare, Refused, "fine") != null);
        std.debug.assert(callback.problem(c.stdinc.SDL_CompareCallback, *Refused, "fine") != null);
        std.debug.assert(callback.problem(Compare, *const Refused, "fine") == null);
        std.debug.assert(callback.problem(Compare, *Refused, "fine") == null);
    }
}

test "a thunk finds userdata that SDL puts second" {
    try headless.setUp();
    const Assertion = c.assert.SDL_AssertionHandler;
    comptime std.debug.assert(@typeInfo(@typeInfo(callback.Function(Assertion)).pointer.child).@"fn".param_types[1] == ?*anyopaque);
    const Probe = struct {
        pub fn handle(_: *const @This(), data: ?*const c.assert.SDL_AssertData) c.assert.SDL_AssertState {
            std.debug.assert(data == null);
            return c.assert.SDL_ASSERTION_IGNORE;
        }
    };
    const probe: Probe = .{};
    const function = callback.thunk(Assertion, *const Probe, "handle");
    // safe: the thunk casts the userdata back to *const Probe.
    try expectEqual(c.assert.SDL_ASSERTION_IGNORE, function(null, @ptrCast(@constCast(&probe))));
}

//=============================================================================
// The conversions a thunk makes between SDL's types and a handler's.
//=============================================================================

const Shade = enum(c_int) { dark = 1, light = 2 };
const Code = enum(u32) { zero = 0, _ };
const Bits = packed struct(u32) { low: bool, rest: u31 = 0 };

const Converted = struct {
    shade: ?Shade = null,
    code: ?Code = null,
    text: ?[]const u8 = null,

    pub fn exhaustive(self: *Converted, shade: ?Shade, _: c_int) Code {
        self.shade = shade;
        return @fromBackingInt(7);
    }
    pub fn open(self: *Converted, code: Code, bits: Bits) Bits {
        self.code = code;
        return .{ .low = !bits.low, .rest = bits.rest };
    }
    pub fn string(self: *Converted, text: ?[:0]const u8) void {
        self.text = text;
    }
};

test "a thunk converts SDL's integers and strings to the handler's types and back" {
    try headless.setUp();
    var converted: Converted = .{};

    const Exhaustive = ?*const fn (?*anyopaque, c_int, c_int) callconv(.c) u32;
    const exhaustive = callback.thunk(Exhaustive, *Converted, "exhaustive");
    try expectEqual(@as(u32, 7), exhaustive(&converted, 2, 0));
    try expectEqual(@as(?Shade, .light), converted.shade);
    // A value the enum does not name reaches the handler as null.
    _ = exhaustive(&converted, 9, 0);
    try expectEqual(@as(?Shade, null), converted.shade);

    const Open = ?*const fn (?*anyopaque, u32, u32) callconv(.c) u32;
    const open = callback.thunk(Open, *Converted, "open");
    try expectEqual(@as(u32, 0b10), open(&converted, 99, 0b11));
    try expectEqual(@as(?Code, @fromBackingInt(99)), converted.code);

    const Text = ?*const fn (?*anyopaque, ?[*:0]const u8) callconv(.c) void;
    const text = callback.thunk(Text, *Converted, "string");
    text(&converted, "hello");
    try expectEqualStrings("hello", converted.text.?);
    text(&converted, null);
    try expectEqual(@as(?[]const u8, null), converted.text);
}

const Lossy = struct {
    pub fn exhaustiveTaken(_: *Lossy, _: Shade, _: c_int) c_int {
        return 0;
    }
    pub fn narrow(_: *Lossy, _: enum(u8) { a, _ }, _: c_int) c_int {
        return 0;
    }
    pub fn borrowed(_: *Lossy, _: [:0]const u8, _: c_int) c_int {
        return 0;
    }
};

test "a numbered userdata is its number, and each number another" {
    try headless.setUp();
    const View = opaque {};
    const first = callback.numbered(View, 1);
    try expectEqual(@as(usize, 1), @intFromPtr(first));
    try expect(callback.numbered(View, 2) != first);
    try expectEqual(first, callback.numbered(View, 1));
}

test "a conversion that could lose a value does not compile" {
    try headless.setUp();
    const Function = ?*const fn (?*anyopaque, c_int, c_int) callconv(.c) c_int;
    const Named = ?*const fn (?*anyopaque, ?[*:0]const u8, c_int) callconv(.c) c_int;
    comptime {
        // An exhaustive enum must be optional: SDL may pass a value it lacks.
        std.debug.assert(callback.problem(Function, *Lossy, "exhaustiveTaken") != null);
        std.debug.assert(callback.problem(Function, *Lossy, "narrow") != null);
        // A C string may be null.
        std.debug.assert(callback.problem(Named, *Lossy, "borrowed") != null);
    }
}
