//! Hints: named strings that change how SDL behaves (`SDL_hints.h`).
//!
//! Every function takes the hint's name as a string, and every value is a
//! string, as SDL keeps them. The names SDL defines are the 267
//! `SDL_HINT_*` constants of `c.hints`, which the ABI check compares with
//! SDL's header byte for byte:
//!
//!     try zplatform.hints.set(zplatform.c.hints.SDL_HINT_VIDEO_DRIVER, "offscreen", .{});
//!
//! There is no typed accessor per hint. SDL parses each value where it is
//! used, by rules that differ per hint (a boolean, a number, a list, one of
//! a set of words), and accepts any name, including an app's own hints and
//! the hints of a newer SDL put in place through the dynamic API. Typed
//! accessors would restate 267 doc comments as types that SDL does not
//! enforce, and would drift from SDL on every upgrade. The one typed read is
//! `getBoolean`, which applies SDL's own rule.
//!
//! An environment variable of the hint's name takes priority over a hint
//! set at `Priority.default` or `.normal`. Every function is safe on any
//! thread.

const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const ownership = @import("ownership.zig");

const Error = err.Error;

/// How strongly a value is set: a value replaces one of its own priority or
/// lower. An environment variable counts as `override`.
pub const Priority = enum(c.hints.SDL_HintPriority) {
    /// The lowest: what an app sets as its own default.
    default = c.hints.SDL_HINT_DEFAULT,
    /// The priority `set` uses unless it is told another.
    normal = c.hints.SDL_HINT_NORMAL,
    /// The highest, which also replaces an environment variable's value.
    override = c.hints.SDL_HINT_OVERRIDE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.hints.SDL_HintPriority;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_HINT_";
};

/// How `set` sets a value.
pub const SetOptions = struct {
    /// How strongly: a value already set at a higher priority stays, and the
    /// call fails.
    priority: Priority = .normal,
};

/// Sets hint `name` to `value`. Null unsets the value. SDL copies both
/// strings.
///
/// Fails when a value of higher priority is set, or an environment variable
/// of that name is (unless the priority is `.override`), and when `name` is
/// empty.
pub fn set(name: [:0]const u8, value: ?[:0]const u8, options: SetOptions) Error!void {
    return err.ok(c.hints.SDL_SetHintWithPriority(name, ownership.cString(value), @backingInt(options.priority)));
}

/// Resets hint `name` to its environment variable's value, or to unset.
/// Watches see the change. A hint that was never set is so already. Fails
/// only when `name` is empty.
pub fn reset(name: [:0]const u8) Error!void {
    if (c.hints.SDL_ResetHint(name)) return;
    // SDL answers false, with no message, for a hint it holds nothing for
    // (UPSTREAM.md). It sets one for an empty name, whose first byte is its end.
    if (name[0] == 0) return error.SdlFailed;
}

/// Resets every hint to its environment variable's value, or to unset.
/// Watches see each change.
pub fn resetAll() void {
    c.hints.SDL_ResetHints();
}

/// The value of hint `name`, or null when it is unset.
///
/// The string is SDL's copy for the calling thread. It stays valid until
/// the thread exits or SDL quits, whatever later happens to the hint. SDL
/// allocates that copy once per thread for each distinct value read.
pub fn get(name: [:0]const u8) ?[:0]const u8 {
    return ownership.borrowed(c.hints.SDL_GetHint(name));
}

/// The value of hint `name` read as a boolean, by SDL's rule: false when it
/// starts with "0" ("0.5" and "01" too) or is "false" (any case), `default`
/// when the hint is unset or empty, and true otherwise.
pub fn getBoolean(name: [:0]const u8, default: bool) bool {
    return c.hints.SDL_GetHintBoolean(name, default);
}

/// A watch on one hint, from `addCallback`. Remove it with `remove` before
/// its context goes away.
pub const Watch = struct {
    /// The hint watched. `addCallback`'s caller keeps it valid until
    /// `remove`.
    name: [:0]const u8,
    /// The pair SDL holds.
    token: callback.Token(c.hints.SDL_HintCallback),

    /// Stops the watch. SDL makes no call to the context after it returns,
    /// unless another thread is setting the hint at that moment: SDL calls
    /// watches with the hint locked, and `remove` waits for that lock.
    pub fn remove(self: Watch) void {
        c.hints.SDL_RemoveHintCallback(self.name, self.token.function, self.token.userdata);
        self.token.release();
    }
};

/// Watches hint `name`: SDL calls `context.changed(name, old, new)` once
/// during this call with the current value as both `old` and `new`, and
/// again each time the value changes.
///
/// `context` points to a value whose type has
/// `pub fn changed(self, name: ?[:0]const u8, old: ?[:0]const u8, new: ?[:0]const u8) void`.
/// The strings are valid only during the call. It runs on the thread that
/// changed the hint, with SDL's hint table locked, so it must not wait for
/// another thread that sets hints.
///
/// `context` and `name` must stay valid until the watch is removed. Adding
/// the same context to the same hint again replaces the first watch, and
/// removing either watch then removes it.
pub fn addCallback(name: [:0]const u8, context: anytype) Error!Watch {
    const pending = callback.stored(c.hints.SDL_HintCallback, "changed", context);
    try err.ok(c.hints.SDL_AddHintCallback(name, pending.function, pending.userdata));
    return .{ .name = name, .token = pending.commit() };
}
