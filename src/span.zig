//! Spans and timeouts as SDL's integers. Internal: the API takes
//! `std.Io.Duration` and `std.Io.Timeout`, and these turn them into the
//! milliseconds and nanoseconds SDL counts.
//!
//! Every conversion holds what does not fit to the nearest value that does,
//! so none fails: a negative span is none at all, a part of a millisecond
//! is a whole one (a wait never ends early for it), and a span longer than
//! SDL's integer holds is the longest it does.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");

/// `timeout` as SDL's waits take it, in milliseconds: -1, which waits
/// without a limit, for `.none` and for nothing else. A deadline is what is
/// left of it by its own clock, read through `io`; a deadline that has
/// passed is 0. The longest wait is 2^31 - 1 ms, 24.8 days.
pub fn waitMs(io: std.Io, timeout: std.Io.Timeout) i32 {
    const left = timeout.toDurationFromNow(io) orelse return -1;
    return held(i32, wholeMs(left.raw));
}

/// `span` in whole nanoseconds, as SDL's delays and timers take it. The
/// longest is 2^63 - 1, 292 years: SDL adds a span to its clock and does not
/// check the sum (`SDL_AddTimerInternal`, `SDL_DelayPrecise`, SDL's
/// src/timer/SDL_timer.c), so its largest integer would wrap to a time that
/// has passed.
pub fn nanoseconds(span: std.Io.Duration) u64 {
    return aegis.int.cast(u64, held(i64, wholeNs(span))) catch
        aegis.assert.never("a span held to 0 or more is negative");
}

/// How long a rumble runs.
pub const Rumble = union(enum) {
    /// Until the next call.
    endless,
    /// Not at all: it stops the one running.
    stop,
    /// This many milliseconds, from 1 to 2^32 - 2.
    ms: u32,
};

/// `duration` as SDL's rumbles take it, null being without end. SDL's
/// integers for "without end" (0 for a joystick, `SDL_HAPTIC_INFINITY` for a
/// haptic device) are never a finite span's: one of zero or less is `.stop`,
/// and the longest is one below `SDL_HAPTIC_INFINITY`.
pub fn rumble(duration: ?std.Io.Duration) Rumble {
    const given = duration orelse return .endless;
    const ms = wholeMs(given);
    if (ms == 0) return .stop;
    return .{ .ms = @min(held(u32, ms), c.haptic.SDL_HAPTIC_INFINITY - 1) };
}

/// `span` in milliseconds, a part of one counted whole; 0 for a negative
/// one.
fn wholeMs(span: std.Io.Duration) i96 {
    return @max(0, aegis.units.Duration(.millisecond, i96).fromIoDuration(span, .up).raw());
}

/// `span` in nanoseconds; 0 for a negative one.
fn wholeNs(span: std.Io.Duration) i96 {
    return @max(0, aegis.units.Duration(.nanosecond, i96).fromIoDuration(span, .exact).raw());
}

/// `value`, which is not negative, or the largest `T` when it is larger.
fn held(comptime T: type, value: i96) T {
    return aegis.int.cast(T, value) catch std.math.maxInt(T);
}
