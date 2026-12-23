//! SDL's assertions: reporting a failed one, the handler that decides what
//! happens, and the report of every one that failed (`SDL_assert.h`).
//!
//! SDL's `SDL_assert` macros are C; `report` is what they call, for a Zig
//! condition. The handler is SDL's own until `setHandler` replaces it. SDL's
//! default handler logs the failure, then follows the `SDL_ASSERT` hint
//! ("abort", "break", "retry", "ignore", "always_ignore") or, without it,
//! asks the user in a message box or on standard input.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");

/// What happens after a failed assertion, as the handler decides it.
pub const State = enum(c.assert.SDL_AssertState) {
    /// Test the condition again.
    retry = c.assert.SDL_ASSERTION_RETRY,
    /// Stop in the debugger.
    @"break" = c.assert.SDL_ASSERTION_BREAK,
    /// End the program. SDL does it before `report` returns.
    abort = c.assert.SDL_ASSERTION_ABORT,
    /// Go on, this time.
    ignore = c.assert.SDL_ASSERTION_IGNORE,
    /// Go on, and never report this assertion again until `resetReport`.
    always_ignore = c.assert.SDL_ASSERTION_ALWAYS_IGNORE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.assert.SDL_AssertState;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_ASSERTION_";
};

/// One assertion as SDL records it: its condition, where it is, how often
/// it failed. SDL's own struct.
pub const Data = c.assert.SDL_AssertData;

/// Reports that `condition`, the text of a condition that failed at `src`,
/// is false, and returns what the handler decided. Pass `@src()`:
///
///     while (!ok) switch (zplatform.assert.report("ok", @src())) {
///         .retry => continue,
///         .@"break" => @breakpoint(),
///         else => break,
///     };
///
/// SDL keeps one `Data` per call site, in static memory, and links it into
/// its report. It returns `ignore` for `always_ignore`, and never returns
/// after `abort`. A value no `State` names, which only a raw handler can
/// return, reads as `ignore`, as SDL's macro treats it. Any thread may call
/// it; SDL reports one assertion at a time.
pub fn report(comptime condition: [:0]const u8, comptime src: std.lang.SourceLocation) State {
    const line = comptime std.math.cast(c_int, src.line) orelse @compileError("an assertion's line does not fit SDL's int");
    // The struct names `src`, which makes it, and its `data`, another for
    // each place: Zig tells such types apart by the values they refer to.
    const Site = struct {
        var data: Data = .{
            .always_ignore = false,
            .trigger_count = 0,
            .condition = condition,
            .filename = src.file,
            .linenum = line,
            .function = src.fn_name,
            .next = null,
        };
    };
    const decided = c.assert.SDL_ReportAssertion(&Site.data, src.fn_name, src.file, line);
    return std.enums.fromInt(State, decided) orelse .ignore;
}

/// What SDL's default handler decides for `data`: it logs the failure, then
/// follows the `SDL_ASSERT` hint or asks the user. A handler can call it to
/// keep SDL's behaviour for some assertions.
pub fn defaultHandler(data: *const Data) State {
    const handler = c.assert.SDL_GetDefaultAssertionHandler() orelse
        aegis.assert.never("SDL_GetDefaultAssertionHandler returns SDL's own handler, never NULL");
    return std.enums.fromInt(State, handler(data, null)) orelse
        aegis.assert.never("SDL's default assertion handler returns one of SDL_AssertState's values");
}

/// A handler set with `setHandler`. `remove` puts back the one it replaced.
pub const Handler = struct {
    /// The pair SDL holds.
    token: callback.Token(c.assert.SDL_AssertionHandler),
    /// The handler this one replaced, and its userdata.
    previous: Pair,

    /// SDL's function and userdata for a handler.
    pub const Pair = struct {
        /// The C function.
        function: c.assert.SDL_AssertionHandler,
        /// Its userdata.
        userdata: ?*anyopaque,
    };

    /// Puts back the handler this one replaced. Handlers are removed in the
    /// reverse order they were set; another order stops the program, in
    /// every build.
    ///
    /// SDL swaps the handler with no lock, so a thread reporting an
    /// assertion at that moment may still be in the context. Remove it while
    /// no other thread can report one.
    pub fn remove(self: Handler) void {
        const current = currentHandler();
        aegis.assert.invariant(
            current.function == self.token.function and current.userdata == self.token.userdata,
            "zplatform.assert: a handler was removed while a later one was still set; remove them in reverse order",
        );
        c.assert.SDL_SetAssertionHandler(self.previous.function, self.previous.userdata);
        self.token.release();
    }
};

/// Sends every failed assertion SDL reports, its own and `report`'s, to
/// `context.handle(data)` until the returned `Handler` is removed. It
/// replaces the handler set before it, which `remove` puts back.
///
/// `context` points to a value whose type has
/// `pub fn handle(self, data: ?*const Data) State`. It runs on the thread
/// whose assertion failed, holding SDL's assertion lock, so one assertion is
/// handled at a time. An assertion that fails inside it aborts the program.
/// `context` must stay valid until the handler is removed.
///
/// SDL swaps the handler and its userdata with no lock: set it while no
/// other thread can report an assertion.
pub fn setHandler(context: anytype) Handler {
    const previous = currentHandler();
    const pending = callback.stored(c.assert.SDL_AssertionHandler, "handle", context);
    c.assert.SDL_SetAssertionHandler(pending.function, pending.userdata);
    return .{ .token = pending.commit(), .previous = previous };
}

/// The handler SDL calls now, and its userdata.
fn currentHandler() Handler.Pair {
    var pair: Handler.Pair = .{ .function = null, .userdata = null };
    pair.function = c.assert.SDL_GetAssertionHandler(&pair.userdata);
    return pair;
}

/// The assertions that failed since the start or the last `resetReport`,
/// latest first. It walks SDL's list in place.
pub const Report = struct {
    /// The assertion `next` returns.
    following: ?*const Data,

    /// The next assertion in the report, or null after the last.
    pub fn next(self: *Report) ?*const Data {
        const data = self.following orelse return null;
        self.following = data.next;
        return data;
    }
};

/// The report of the assertions that failed since the start or the last
/// `resetReport`. Each `Data` lives as long as the program.
///
/// SDL does not make it thread-safe: walk it while no other thread can
/// report an assertion or reset the report.
pub fn getReport() Report {
    return .{ .following = c.assert.SDL_GetAssertionReport() };
}

/// Empties the report and clears each assertion's count and its
/// `always_ignore`.
///
/// SDL does not make it thread-safe: call it while no other thread can
/// report an assertion or walk the report.
pub fn resetReport() void {
    c.assert.SDL_ResetAssertionReport();
}
