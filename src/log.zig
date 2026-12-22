//! SDL's log: messages by category and priority, and where they go
//! (`SDL_log.h`).
//!
//! The message functions take a Zig format string and arguments. Zig formats
//! the message into a buffer of `max_message_len + 1` bytes on the caller's
//! stack and hands it to SDL as one `%s` argument, so SDL's `va_list`
//! functions are not needed. A longer message is cut short: it keeps the
//! whole UTF-8 sequences that fit with "..." after them, and ends with
//! "...". A message whose priority is below its category's is dropped
//! before it is formatted.
//!
//! Nothing here allocates. SDL formats the `%s` again into a 256-byte
//! buffer of its own, and allocates once per message longer than 255
//! bytes.
//!
//! Every function is safe on any thread. SDL calls the output function on
//! the thread that logged, under SDL's log lock.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const errors = @import("error.zig");
const format = @import("format.zig");
const ownership = @import("ownership.zig");

const Error = errors.Error;

/// The longest message, in bytes, that SDL receives whole.
pub const max_message_len = 1023;

/// What a message is about. SDL's categories are named here, and an app's
/// own start at `custom`: `@fromBackingInt(@backingInt(Category.custom) + n)`.
pub const Category = enum(c.log.SDL_LogCategory) {
    /// The app's own messages. `info` and above show by default.
    application = c.log.SDL_LOG_CATEGORY_APPLICATION,
    /// SDL's errors.
    @"error" = c.log.SDL_LOG_CATEGORY_ERROR,
    /// SDL's assertions. `warn` and above show by default.
    assert = c.log.SDL_LOG_CATEGORY_ASSERT,
    /// SDL's system messages.
    system = c.log.SDL_LOG_CATEGORY_SYSTEM,
    /// SDL's audio messages.
    audio = c.log.SDL_LOG_CATEGORY_AUDIO,
    /// SDL's video messages.
    video = c.log.SDL_LOG_CATEGORY_VIDEO,
    /// SDL's 2D renderer messages.
    render = c.log.SDL_LOG_CATEGORY_RENDER,
    /// SDL's input messages.
    input = c.log.SDL_LOG_CATEGORY_INPUT,
    /// Test messages. `verbose` and above show by default.
    @"test" = c.log.SDL_LOG_CATEGORY_TEST,
    /// SDL's GPU messages.
    gpu = c.log.SDL_LOG_CATEGORY_GPU,
    /// The first of the app's own categories.
    custom = c.log.SDL_LOG_CATEGORY_CUSTOM,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.log.SDL_LogCategory;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_LOG_CATEGORY_";
    /// SDL's constants with the prefix and no field here: categories SDL
    /// reserves for itself and does not use yet. A message in one still has
    /// a value of this type.
    pub const raw_omitted = .{
        "SDL_LOG_CATEGORY_RESERVED2", "SDL_LOG_CATEGORY_RESERVED3", "SDL_LOG_CATEGORY_RESERVED4",
        "SDL_LOG_CATEGORY_RESERVED5", "SDL_LOG_CATEGORY_RESERVED6", "SDL_LOG_CATEGORY_RESERVED7",
        "SDL_LOG_CATEGORY_RESERVED8", "SDL_LOG_CATEGORY_RESERVED9", "SDL_LOG_CATEGORY_RESERVED10",
    };
};

/// How much a message matters, least first. A category shows the messages
/// at its priority and above.
pub const Priority = enum(c.log.SDL_LogPriority) {
    /// The finest detail.
    trace = c.log.SDL_LOG_PRIORITY_TRACE,
    /// Detail.
    verbose = c.log.SDL_LOG_PRIORITY_VERBOSE,
    /// For debugging.
    debug = c.log.SDL_LOG_PRIORITY_DEBUG,
    /// Information.
    info = c.log.SDL_LOG_PRIORITY_INFO,
    /// A warning.
    warn = c.log.SDL_LOG_PRIORITY_WARN,
    /// An error.
    @"error" = c.log.SDL_LOG_PRIORITY_ERROR,
    /// An error the program may not survive.
    critical = c.log.SDL_LOG_PRIORITY_CRITICAL,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.log.SDL_LogPriority;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_LOG_PRIORITY_";
    /// SDL's constants with the prefix and no field here. `INVALID` is no
    /// priority, and `COUNT` the number of priorities, which SDL also stores
    /// to show nothing in a category; `getPriority` returns either as null.
    pub const raw_omitted = .{ "SDL_LOG_PRIORITY_INVALID", "SDL_LOG_PRIORITY_COUNT" };
};

/// Sets every category, SDL's and the app's, to show `priority` and above.
pub fn setPriorities(priority: Priority) void {
    c.log.SDL_SetLogPriorities(@backingInt(priority));
}

/// Sets `category` to show `priority` and above. SDL allocates a record
/// the first time an app's own category is set.
pub fn setPriority(category: Category, priority: Priority) void {
    c.log.SDL_SetLogPriority(raw(category), @backingInt(priority));
}

/// The priority `category` shows and above, or null when SDL holds a value
/// that is no priority: the `SDL_LOGGING` hint set the category to "quiet"
/// (nothing shows), or a raw call stored another.
pub fn getPriority(category: Category) ?Priority {
    return std.enums.fromInt(Priority, c.log.SDL_GetLogPriority(raw(category)));
}

/// Resets every category's priority to SDL's defaults and the `SDL_LOGGING`
/// hint.
///
/// Do not call it while another thread may set or reset that hint: SDL takes
/// the log's lock and the hints' in one order here and in the other there, and
/// the two threads can wait for each other for ever (UPSTREAM.md).
pub fn resetPriorities() void {
    c.log.SDL_ResetLogPriorities();
}

/// Sets the text SDL's default output writes before each message of
/// `priority`. Null or empty writes none. SDL copies it.
pub fn setPriorityPrefix(priority: Priority, prefix: ?[:0]const u8) Error!void {
    return errors.ok(c.log.SDL_SetLogPriorityPrefix(@backingInt(priority), ownership.cString(prefix)));
}

/// Logs a `trace` message in `category`, formatted as `std.fmt` does.
pub fn trace(category: Category, comptime fmt: []const u8, args: anytype) void {
    if (!shows(category, .trace)) return;
    var buffer: [max_message_len + 1]u8 = undefined;
    c.log.SDL_LogTrace(raw(category), "%s", format.bounded(&buffer, fmt, args).ptr);
}

/// Logs a `verbose` message in `category`, formatted as `std.fmt` does.
pub fn verbose(category: Category, comptime fmt: []const u8, args: anytype) void {
    if (!shows(category, .verbose)) return;
    var buffer: [max_message_len + 1]u8 = undefined;
    c.log.SDL_LogVerbose(raw(category), "%s", format.bounded(&buffer, fmt, args).ptr);
}

/// Logs a `debug` message in `category`, formatted as `std.fmt` does.
pub fn debug(category: Category, comptime fmt: []const u8, args: anytype) void {
    if (!shows(category, .debug)) return;
    var buffer: [max_message_len + 1]u8 = undefined;
    c.log.SDL_LogDebug(raw(category), "%s", format.bounded(&buffer, fmt, args).ptr);
}

/// Logs an `info` message in `category`, formatted as `std.fmt` does.
/// `SDL_Log` is this in `.application`.
pub fn info(category: Category, comptime fmt: []const u8, args: anytype) void {
    if (!shows(category, .info)) return;
    var buffer: [max_message_len + 1]u8 = undefined;
    c.log.SDL_LogInfo(raw(category), "%s", format.bounded(&buffer, fmt, args).ptr);
}

/// Logs a `warn` message in `category`, formatted as `std.fmt` does.
pub fn warn(category: Category, comptime fmt: []const u8, args: anytype) void {
    if (!shows(category, .warn)) return;
    var buffer: [max_message_len + 1]u8 = undefined;
    c.log.SDL_LogWarn(raw(category), "%s", format.bounded(&buffer, fmt, args).ptr);
}

/// Logs an `error` message in `category`, formatted as `std.fmt` does.
pub fn err(category: Category, comptime fmt: []const u8, args: anytype) void {
    if (!shows(category, .@"error")) return;
    var buffer: [max_message_len + 1]u8 = undefined;
    c.log.SDL_LogError(raw(category), "%s", format.bounded(&buffer, fmt, args).ptr);
}

/// Logs a `critical` message in `category`, formatted as `std.fmt` does.
pub fn critical(category: Category, comptime fmt: []const u8, args: anytype) void {
    if (!shows(category, .critical)) return;
    var buffer: [max_message_len + 1]u8 = undefined;
    c.log.SDL_LogCritical(raw(category), "%s", format.bounded(&buffer, fmt, args).ptr);
}

/// Logs a message of `priority` in `category`, formatted as `std.fmt` does.
pub fn message(category: Category, priority: Priority, comptime fmt: []const u8, args: anytype) void {
    if (!shows(category, priority)) return;
    var buffer: [max_message_len + 1]u8 = undefined;
    c.log.SDL_LogMessage(raw(category), @backingInt(priority), "%s", format.bounded(&buffer, fmt, args).ptr);
}

/// Writes `text` as SDL's default output function does (standard error, or
/// the system log where the platform has one), whatever output function is
/// set. An output function can call it to keep SDL's output beside its own.
pub fn defaultOutput(category: Category, priority: Priority, text: [:0]const u8) void {
    const function = c.log.SDL_GetDefaultLogOutputFunction() orelse
        aegis.assert.never("SDL_GetDefaultLogOutputFunction returns SDL's own function, never NULL");
    function(null, raw(category), @backingInt(priority), text.ptr);
}

/// An output function set with `setOutputFunction`. `remove` puts back the
/// one it replaced.
pub const Output = struct {
    /// The pair SDL holds.
    token: callback.Token(c.log.SDL_LogOutputFunction),
    /// The output function this one replaced, and its userdata.
    previous: Pair,

    /// SDL's function and userdata for an output function.
    pub const Pair = struct {
        /// The C function.
        function: c.log.SDL_LogOutputFunction,
        /// Its userdata.
        userdata: ?*anyopaque,
    };

    /// Puts back the output function this one replaced. Output functions
    /// are removed in the reverse order they were set; another order stops
    /// the program, in every build. Once it returns SDL makes no call to the
    /// context: it swaps the function under the lock its calls hold.
    pub fn remove(self: Output) void {
        const current = currentOutput();
        aegis.assert.invariant(
            current.function == self.token.function and current.userdata == self.token.userdata,
            "zplatform.log: an output function was removed while a later one was still set; remove them in reverse order",
        );
        c.log.SDL_SetLogOutputFunction(self.previous.function, self.previous.userdata);
        self.token.release();
    }
};

/// Sends every message SDL logs to `context.output(category, priority,
/// text)` until the returned `Output` is removed. It replaces the output
/// function set before it, which `remove` puts back.
///
/// `context` points to a value whose type has
/// `pub fn output(self, category: Category, priority: ?Priority, text: ?[:0]const u8) void`.
/// `priority` is null for a value no `Priority` names, which only a raw
/// call can log. `text` is valid only during the call. It runs on the
/// thread that logged, holding SDL's log lock, so one message is output at a
/// time. `context` must stay valid until the output is removed.
///
/// Set and remove output functions from one thread at a time.
pub fn setOutputFunction(context: anytype) Output {
    const previous = currentOutput();
    const pending = callback.stored(c.log.SDL_LogOutputFunction, "output", context);
    c.log.SDL_SetLogOutputFunction(pending.function, pending.userdata);
    return .{ .token = pending.commit(), .previous = previous };
}

/// The output function SDL calls now, and its userdata.
fn currentOutput() Output.Pair {
    var pair: Output.Pair = .{ .function = null, .userdata = null };
    c.log.SDL_GetLogOutputFunction(&pair.function, &pair.userdata);
    return pair;
}

/// Whether `category` shows a message of `priority`: SDL's own test, made
/// before formatting. It takes no lock for SDL's categories.
fn shows(category: Category, priority: Priority) bool {
    return @backingInt(priority) >= c.log.SDL_GetLogPriority(raw(category));
}

/// `category` as the `int` SDL's functions take. An app's category past
/// `INT_MAX` reaches SDL as the negative `int` of the same bits.
fn raw(category: Category) c_int {
    // safe: c_uint and c_int have the same size; SDL keeps the category's bits.
    return @bitCast(@backingInt(category));
}
