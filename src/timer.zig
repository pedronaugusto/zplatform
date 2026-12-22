//! SDL's clock, waiting, and timers (`SDL_timer.h`).
//!
//! A time is a `Ticks`, SDL's `Uint64` of nanoseconds since SDL started with
//! its unit and clock in the type. A span the caller gives is a
//! `std.Io.Duration`: a negative one is 0, and one past 292 years is that.
//!
//! The clock and the waits allocate nothing and take no lock, so they suit
//! a frame loop. A timer's callback runs on SDL's timer thread, which SDL
//! starts with the first timer.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const main_thread = @import("main_thread.zig");
const span = @import("span.zig");

/// The clock `Ticks` counts on: SDL's, which starts at 0 when SDL first
/// reads it and never goes back.
pub const clock = .sdl_ticks;

/// A time on SDL's clock, in nanoseconds.
pub const Ticks = aegis.units.Instant(clock, .nanosecond, u64);

/// A span in milliseconds as SDL's structs hold one, SDL's own `Uint32`: a
/// haptic effect's `length`, a cursor frame's `duration`.
pub const Milliseconds = aegis.units.Duration(.millisecond, u32);

/// SDL's clock now.
pub fn getTicks() Ticks {
    return .fromRaw(c.timer.SDL_GetTicksNS());
}

/// The platform's highest-resolution counter, in its own steps, which
/// `getPerformanceFrequency` counts per second. Only the difference of two
/// readings means anything.
pub fn getPerformanceCounter() u64 {
    return c.timer.SDL_GetPerformanceCounter();
}

/// The steps per second of `getPerformanceCounter`. It does not change
/// while the program runs.
pub fn getPerformanceFrequency() u64 {
    return c.timer.SDL_GetPerformanceFrequency();
}

/// Waits at least `length`. The system may wake the thread later, by its
/// scheduler's granularity: often a millisecond or more.
pub fn delay(length: std.Io.Duration) void {
    c.timer.SDL_DelayNS(span.nanoseconds(length));
}

/// Waits `length` as closely as SDL can: it sleeps in 1 ms steps short of
/// the end, then waits out the rest in shorter sleeps and yields. It costs
/// more CPU than `delay`.
pub fn delayPrecise(length: std.Io.Duration) void {
    c.timer.SDL_DelayPrecise(span.nanoseconds(length));
}

/// A timer's ID, as SDL's `SDL_TimerID`. SDL hands them out in increasing
/// order, from 1.
pub const Id = enum(c.timer.SDL_TimerID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.timer.SDL_TimerID;
};

/// A timer, from `add`.
pub const Timer = struct {
    /// SDL's ID for it, which the callback also receives.
    id: Id,
    /// The pair SDL holds.
    token: callback.Token(c.timer.SDL_NSTimerCallback),

    /// Cancels the timer, and returns whether it was still scheduled: false
    /// once its callback has ended it by returning null. Call it either way,
    /// since SDL keeps a record of each timer until it is removed.
    ///
    /// SDL does not wait for a call already running on the timer thread, so
    /// the context must stay valid until that call has returned too.
    pub fn remove(self: Timer) bool {
        const was_scheduled = c.timer.SDL_RemoveTimer(@backingInt(self.id));
        self.token.release();
        return was_scheduled;
    }
};

/// What `add` fails with: SDL's failure, and `error.MainNotReady` before SDL
/// knows its main thread.
pub const AddError = err.Error || err.MainNotReady;

/// Calls `context.fire(id, interval)` on SDL's timer thread once `interval`
/// has passed. `fire` returns the span until its next call, or null to end
/// the timer; it may return `interval` to keep it. An interval of zero or
/// less is 1 ns, since SDL takes 0 for the end.
///
/// `context` points to a value whose type has
/// `pub fn fire(self, id: timer.Id, interval: std.Io.Duration) ?std.Io.Duration`.
/// It must stay valid until the timer is removed and any call already
/// running has returned. The timer thread runs every timer's calls one after
/// another, so a slow `fire` delays the others.
///
/// Call `zplatform.init` on the program's main thread first, or
/// `app.setMainReady` where SDL is not to start: the first timer starts a
/// thread, and until one of them has run this fails with
/// `error.MainNotReady`, on every thread, as `thread.create` does and for
/// its reason.
pub fn add(interval: std.Io.Duration, context: anytype) AddError!Timer {
    if (!try main_thread.isRecorded()) return error.MainNotReady;
    const adapter = callback.view(Adapter(@TypeOf(context)), context);
    const pending = callback.stored(c.timer.SDL_NSTimerCallback, "fire", adapter);
    const id = try err.nonZero(c.timer.SDL_AddTimerNS(scheduled(interval), pending.function, pending.userdata));
    return .{ .id = @fromBackingInt(id), .token = pending.commit() };
}

/// `interval` as SDL schedules one: never 0, which ends a timer.
fn scheduled(interval: std.Io.Duration) u64 {
    return @max(1, span.nanoseconds(interval));
}

/// SDL's view of a timer's context, which `fire` answers in SDL's integer.
fn Adapter(comptime Context: type) type {
    return opaque {
        const Self = @This();

        /// SDL's timer callback.
        pub fn fire(self: *Self, id: Id, interval: u64) u64 {
            const context = callback.contextOf(Context, self);
            const next: std.Io.Duration = context.fire(id, aegis.units.Duration(.nanosecond, u64).fromRaw(interval).toIoDuration()) orelse return 0;
            return scheduled(next);
        }
    };
}
