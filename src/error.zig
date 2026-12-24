//! Errors: SDL's failure convention as Zig errors, and SDL's message read
//! without allocating.
//!
//! SDL reports a failure as `false`, `NULL`, `0` or `-1`, depending on the
//! function, and leaves a message in a string that belongs to the calling
//! thread. `ok`, `nonNull`, `nonZero` and `nonNegative` turn each of those
//! return shapes into `Error`. `lastError` and `copyLastError` read the
//! message. After a wrapper that failed it is still the failed call's: the
//! wrapper makes no other SDL call before it returns, or only one that leaves
//! the message as it was, unless its doc comment says otherwise. `setError`,
//! `outOfMemory` and `clearError` write it, for Zig code that SDL calls and
//! that reports a failure the way SDL's own functions do.
//!
//! Some failures are states an engine recovers from. They never arrive as
//! `error.SdlFailed`:
//!
//! - no swapchain texture is free this frame: the call returns
//!   an optional, and null is not an error;
//! - a device handle's device was unplugged: the call returns
//!   `error.Disconnected` (`Disconnected`), decided by SDL's own
//!   `SDL_*Connected` check;
//! - SDL reports the rest as events: `Recoverable` names them.

const std = @import("std");
const c = @import("c.zig");
const format = @import("format.zig");

/// The error a wrapper returns where SDL reports a failure. SDL has no error
/// codes, only messages, so there is one. Any other error is in the
/// signature of the function that returns it, from the sets below or one
/// beside the function.
pub const Error = error{
    /// SDL reported a failure. `lastError` has its message.
    SdlFailed,
};

/// A length, count or span that does not fit the integer type SDL takes, or
/// SDL's own array for it, where SDL does not check. SDL was not called. A
/// function that can return it has it in its signature:
/// `(Error || TooLong)!T`.
pub const TooLong = error{TooLong};

/// What the wrapper knew before calling that this target cannot do. SDL was
/// not called. A function that can return it has it in its signature:
/// `(Error || NotSupported)!T`.
pub const NotSupported = error{NotSupported};

/// Text for the system, which takes UTF-8. A function that can return it has
/// it in its signature: `(Error || InvalidUtf8)!T`.
pub const InvalidUtf8 = error{
    /// The text is not UTF-8. SDL was not called. On macOS SDL makes no string
    /// of it, and the system ends the program for the missing one
    /// (UPSTREAM.md), so `utf8` refuses it on every system.
    InvalidUtf8,
};

/// A call on a device handle (a gamepad, a joystick) whose device was
/// unplugged. A wrapper returns it in place of `error.SdlFailed` when SDL's
/// `SDL_*Connected` check on the same handle says the device is gone. That
/// check sets no message for a valid handle, so `lastError` is unchanged.
/// The handle stays valid until it is closed.
pub const Disconnected = error{Disconnected};

/// `zplatform.init` on a target that must enter through SDL first (iOS, tvOS,
/// Android: `app.main_needed`), before `app.runMain`, an exported main
/// (`app.exportMain`) or `app.setMainReady` has run. SDL was not called.
///
/// `thread.create`, `timer.add`, `asyncio.Queue.create`,
/// `hid.init` and the functions of `dialog` return it on every target until
/// `zplatform.init` or `app.setMainReady` has run.
pub const MainNotReady = error{MainNotReady};

/// `gamepad.reloadMappings` while a gamepad the program opened through
/// `gamepad.open` is still open: SDL's reload would free the mapping the
/// open gamepad reads its name and mapping from. Close every gamepad,
/// reload, and open them again. SDL was not called.
pub const GamepadsOpen = error{GamepadsOpen};

/// `audio.Device.bindStream` or `bindStreams` given a stream that is bound
/// already, to this device or another, or listed twice in one call.
/// Unbind it first. SDL was not called.
pub const AlreadyBound = error{AlreadyBound};

/// A recoverable state that SDL reports as an event. Each tag's value is
/// the SDL event type that reports it; `events.Event.recoverable` reads it
/// from an event.
pub const Recoverable = enum(c.events.SDL_EventType) {
    /// An audio device was removed. Streams bound to it stop receiving and
    /// producing data. `SDL_EVENT_AUDIO_DEVICE_REMOVED`.
    audio_device_removed = c.events.SDL_EVENT_AUDIO_DEVICE_REMOVED,
    /// A camera was removed. An open camera on it stops producing frames.
    /// `SDL_EVENT_CAMERA_DEVICE_REMOVED`.
    camera_removed = c.events.SDL_EVENT_CAMERA_DEVICE_REMOVED,
    /// An opened joystick was unplugged. Calls on its handle return
    /// `error.Disconnected`. `SDL_EVENT_JOYSTICK_REMOVED`.
    joystick_removed = c.events.SDL_EVENT_JOYSTICK_REMOVED,
    /// A gamepad was unplugged. Calls on its handle return
    /// `error.Disconnected`. `SDL_EVENT_GAMEPAD_REMOVED`.
    gamepad_removed = c.events.SDL_EVENT_GAMEPAD_REMOVED,
    /// The renderer's render targets lost their contents and must be drawn
    /// again. `SDL_EVENT_RENDER_TARGETS_RESET`.
    render_targets_reset = c.events.SDL_EVENT_RENDER_TARGETS_RESET,
    /// The renderer's device was reset. Every texture must be created
    /// again. `SDL_EVENT_RENDER_DEVICE_RESET`.
    render_device_reset = c.events.SDL_EVENT_RENDER_DEVICE_RESET,
    /// The renderer's device was lost for good. The renderer must be
    /// destroyed and created again. `SDL_EVENT_RENDER_DEVICE_LOST`.
    render_device_lost = c.events.SDL_EVENT_RENDER_DEVICE_LOST,
    /// A display was removed. Its ID fails every call from now on, and the
    /// display modes SDL handed out for it are invalid.
    /// `SDL_EVENT_DISPLAY_REMOVED`.
    display_removed = c.events.SDL_EVENT_DISPLAY_REMOVED,
    /// A display's desktop mode changed: modes read before are stale.
    /// `SDL_EVENT_DISPLAY_DESKTOP_MODE_CHANGED`.
    display_desktop_mode_changed = c.events.SDL_EVENT_DISPLAY_DESKTOP_MODE_CHANGED,
    /// A display's current mode changed: modes read before are stale.
    /// `SDL_EVENT_DISPLAY_CURRENT_MODE_CHANGED`.
    display_current_mode_changed = c.events.SDL_EVENT_DISPLAY_CURRENT_MODE_CHANGED,
    /// A window's size in pixels changed, and with it SDL marked the
    /// window's surface invalid: `Window.updateSurface` fails until
    /// `Window.getSurface` makes a new one. A resize that changes the size
    /// in pixels sends this after `SDL_EVENT_WINDOW_RESIZED`.
    /// `SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED`.
    window_pixel_size_changed = c.events.SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED,
    /// A window is being or was destroyed, as SDL does to a window's
    /// children with their parent. A handle to it is invalid once the call
    /// that destroys it returns. `SDL_EVENT_WINDOW_DESTROYED`.
    window_destroyed = c.events.SDL_EVENT_WINDOW_DESTROYED,

    /// The recoverable state an SDL event type reports, or null when it
    /// reports none.
    pub fn fromEventType(event_type: c.events.SDL_EventType) ?Recoverable {
        return std.enums.fromInt(Recoverable, event_type);
    }

    /// The SDL event type that reports this state.
    pub fn eventType(self: Recoverable) c.events.SDL_EventType {
        return @backingInt(self);
    }
};

/// Succeeds when SDL returned `true`. Fails with `error.SdlFailed` when it
/// returned `false`.
pub inline fn ok(result: bool) Error!void {
    if (!result) return error.SdlFailed;
}

/// The pointer SDL returned. Fails with `error.SdlFailed` when it is null.
pub inline fn nonNull(pointer: anytype) Error!NonNull(@TypeOf(pointer)) {
    return pointer orelse error.SdlFailed;
}

/// The value SDL returned. Fails with `error.SdlFailed` when it is 0, which
/// is how SDL reports failure for an ID (`SDL_WindowID`, `SDL_TimerID`).
pub inline fn nonZero(value: anytype) Error!@TypeOf(value) {
    if (value == 0) return error.SdlFailed;
    return value;
}

/// The value SDL returned. Fails with `error.SdlFailed` when it is negative,
/// which is how SDL reports failure for a count or a size (`-1`).
pub inline fn nonNegative(value: anytype) Error!@TypeOf(value) {
    if (value < 0) return error.SdlFailed;
    return value;
}

/// Fails with `error.InvalidUtf8` for `text` that is not UTF-8: the check
/// before a call that hands it to the system.
pub fn utf8(text: []const u8) InvalidUtf8!void {
    if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
}

/// The pointer type inside the optional pointer `Optional`.
fn NonNull(comptime Optional: type) type {
    return switch (@typeInfo(Optional)) {
        .optional => |optional| switch (@typeInfo(optional.child)) {
            .pointer => optional.child,
            else => @compileError("nonNull takes an optional pointer, not " ++ @typeName(Optional)),
        },
        else => @compileError("nonNull takes an optional pointer, not " ++ @typeName(Optional)),
    };
}

/// SDL's message for the last failure on the calling thread, borrowed from
/// SDL. Empty when SDL has no message.
///
/// The slice points into SDL's buffer for this thread. Read it right after
/// the call that failed: the next SDL call on this thread may replace it,
/// and SDL frees it when the thread exits. Copy it with `copyLastError` to
/// keep it longer. Reading it allocates nothing.
pub fn lastError() [:0]const u8 {
    const message = c.@"error".SDL_GetError() orelse return "";
    return std.mem.span(message);
}

/// Copies SDL's message for the last failure on the calling thread into
/// `buffer`, and returns the part written. A message longer than `buffer` is
/// cut before the first UTF-8 sequence that does not fit whole. Copying
/// allocates nothing.
pub fn copyLastError(buffer: []u8) []u8 {
    const message = lastError();
    var len = @min(message.len, buffer.len);
    if (len < message.len) {
        // message[len] is the first byte left out. While it continues a
        // sequence, that sequence began inside the copy: leave it out whole.
        while (len > 0 and message[len] & 0xC0 == 0x80) len -= 1;
    }
    @memcpy(buffer[0..len], message[0..len]);
    return buffer[0..len];
}

/// The longest message, in bytes, that `setError` sets whole.
pub const max_error_len = 1023;

/// Sets SDL's message for the calling thread to `args` formatted by `fmt`,
/// as `std.fmt` does, as a failing SDL call would. Zig formats it into a
/// buffer of `max_error_len + 1` bytes on the stack, and a longer message is
/// cut short as `log`'s are. SDL copies it into its buffer for the thread,
/// which it grows as needed.
pub fn setError(comptime fmt: []const u8, args: anytype) void {
    var buffer: [max_error_len + 1]u8 = undefined;
    _ = c.@"error".SDL_SetError("%s", format.bounded(&buffer, fmt, args).ptr);
}

/// Sets SDL's message for the calling thread to SDL's own "Out of memory",
/// without formatting or copying a message.
pub fn outOfMemory() void {
    _ = c.@"error".SDL_OutOfMemory();
}

/// Empties SDL's message for the calling thread.
pub fn clearError() void {
    _ = c.@"error".SDL_ClearError();
}
