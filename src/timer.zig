//! SDL's clock, waiting, and timers (`SDL_timer.h`).
//!
//! Times and spans are aegis units, each the integer SDL uses with its unit
//! and clock in the type: `Ticks` is SDL's `Uint64` of nanoseconds since SDL
//! started, a `Duration(.millisecond, u32)` is SDL's `Uint32` of
//! milliseconds. They cross into SDL as that integer, unchanged.
//!
//! The clock and the waits allocate nothing and take no lock, so they suit
//! a frame loop. A timer's callback runs on SDL's timer thread, which SDL
//! starts with the first timer.

const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const main_thread = @import("main_thread.zig");

/// The clock `Ticks` counts on: SDL's, which starts at 0 when SDL first
/// reads it and never goes back.
pub const clock = .sdl_ticks;

/// A time on SDL's clock, in nanoseconds.
pub const Ticks = aegis.units.Instant(clock, .nanosecond, u64);

/// A time on SDL's clock, in milliseconds.
pub const TicksMs = aegis.units.Instant(clock, .millisecond, u64);

/// A span in milliseconds, as SDL's millisecond timers and `delay` take it.
pub const Milliseconds = aegis.units.Duration(.millisecond, u32);

/// A span in nanoseconds, as SDL's nanosecond timers and waits take it.
pub const Nanoseconds = aegis.units.Duration(.nanosecond, u64);

/// SDL's clock now, in milliseconds.
pub fn getTicks() TicksMs {
    return .fromRaw(c.timer.SDL_GetTicks());
}

/// SDL's clock now, in nanoseconds.
pub fn getTicksNs() Ticks {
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

/// Waits at least `span`. The system may wake the thread later.
pub fn delay(span: Milliseconds) void {
    c.timer.SDL_Delay(span.raw());
}

/// Waits at least `span`. The system may wake the thread later, by its
/// scheduler's granularity: often a millisecond or more.
pub fn delayNs(span: Nanoseconds) void {
    c.timer.SDL_DelayNS(span.raw());
}

/// Waits `span` as closely as SDL can: it sleeps in 1 ms steps short of the
/// end, then waits out the rest in shorter sleeps and yields. It costs more
/// CPU than `delayNs`.
pub fn delayPrecise(span: Nanoseconds) void {
    c.timer.SDL_DelayPrecise(span.raw());
}

/// A timer's ID, as SDL's `SDL_TimerID`. SDL hands them out in increasing
/// order, from 1.
pub const TimerId = enum(c.timer.SDL_TimerID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.timer.SDL_TimerID;
};

/// A millisecond timer, from `add`.
pub const Timer = struct {
    /// SDL's ID for it, which the callback also receives.
    id: TimerId,
    /// The pair SDL holds.
    token: callback.Token(c.timer.SDL_TimerCallback),

    /// Cancels the timer, and returns whether it was still scheduled: false
    /// once its callback has ended it by returning 0. Call it either way,
    /// since SDL keeps a record of each timer until it is removed.
    ///
    /// SDL does not wait for a call already running on the timer thread, so
    /// the context must stay valid until that call has returned too.
    pub fn remove(self: Timer) bool {
        const scheduled = c.timer.SDL_RemoveTimer(@backingInt(self.id));
        self.token.release();
        return scheduled;
    }
};

/// A nanosecond timer, from `addNs`.
pub const TimerNs = struct {
    /// SDL's ID for it, which the callback also receives.
    id: TimerId,
    /// The pair SDL holds.
    token: callback.Token(c.timer.SDL_NSTimerCallback),

    /// Cancels the timer, as `Timer.remove` does, and returns whether it
    /// was still scheduled.
    pub fn remove(self: TimerNs) bool {
        const scheduled = c.timer.SDL_RemoveTimer(@backingInt(self.id));
        self.token.release();
        return scheduled;
    }
};

/// What `add` and `addNs` fail with: SDL's failure, and
/// `error.MainNotReady` before SDL knows its main thread.
pub const AddError = err.Error || err.MainNotReady;

/// Calls `context.fire(id, interval)` on SDL's timer thread once `interval`
/// has passed. `fire` returns the span until its next call, or 0 to end the
/// timer; it may return `interval` to keep it.
///
/// `context` points to a value whose type has
/// `pub fn fire(self, id: TimerId, interval: Milliseconds) Milliseconds`.
/// It must stay valid until the timer is removed and any call already
/// running has returned. The timer thread runs every timer's calls one after
/// another, so a slow `fire` delays the others.
///
/// Call `zplatform.init` on the program's main thread first, or
/// `app.setMainReady` where SDL is not to start: the first timer starts a
/// thread, and until one of them has run this fails with
/// `error.MainNotReady`, on every thread, as `thread.create` does and for
/// its reason.
pub fn add(interval: Milliseconds, context: anytype) AddError!Timer {
    if (!try main_thread.isRecorded()) return error.MainNotReady;
    const pending = callback.stored(c.timer.SDL_TimerCallback, "fire", context);
    const id = try err.nonZero(c.timer.SDL_AddTimer(interval.raw(), pending.function, pending.userdata));
    return .{ .id = @fromBackingInt(id), .token = pending.commit() };
}

/// `add` in nanoseconds: `context` has
/// `pub fn fire(self, id: TimerId, interval: Nanoseconds) Nanoseconds`.
/// It needs SDL's main thread as `add` does.
pub fn addNs(interval: Nanoseconds, context: anytype) AddError!TimerNs {
    if (!try main_thread.isRecorded()) return error.MainNotReady;
    const pending = callback.stored(c.timer.SDL_NSTimerCallback, "fire", context);
    const id = try err.nonZero(c.timer.SDL_AddTimerNS(interval.raw(), pending.function, pending.userdata));
    return .{ .id = @fromBackingInt(id), .token = pending.commit() };
}
