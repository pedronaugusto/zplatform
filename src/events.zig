//! Events (`SDL_events.h`): the queue SDL fills from the platform and the
//! devices, and the app's own events.
//!
//! Each frame, pump the platform once and take what is queued:
//!
//!     var buffer: [64]events.Event = undefined;
//!     for (events.pollEvents(&buffer)) |*event| switch (event.kind()) {
//!         .quit => return,
//!         .key_down => |key| handleKey(key.scancode),
//!         else => {},
//!     };
//!
//! `pollEvents` pumps once and takes up to `buffer.len` events under one
//! lock; `pollEvent` takes one per call, one lock each (docs/frame.md has
//! the measurements). Neither allocates once SDL's queue has warmed up.
//! Text in events lasts until the next pump on the same thread
//! (`payload.zig`'s doc comment).
//!
//! Pumping belongs on the main thread, the thread that set video up:
//! `pumpEvents`, `pollEvent`, `pollEvents`, `waitEvent` and
//! `waitEventTimeout` check it in safe builds. Pushing, peeking and the
//! rest are safe on any thread.
//!
//! An event filter and event watches see each event as it is pushed, on the
//! pushing thread, which is often not the main thread (a device's thread,
//! the audio thread, any thread that calls `pushEvent`). SDL holds its
//! watch-list lock while they run: a watch that waits on a thread that is
//! pushing an event deadlocks.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const thread_class = @import("thread_class.zig");
const timer = @import("timer.zig");
const event = @import("events/event.zig");
const types = @import("events/event_type.zig");
const payload = @import("events/payload.zig");
const device = @import("events/device.zig");

const Error = err.Error;

/// An event: SDL's `SDL_Event`, viewed in place.
pub const Event = event.Event;
/// An event as a tagged union, to switch on.
pub const Kind = event.Kind;
/// An event's type.
pub const EventType = types.EventType;
/// A range of event types.
pub const Range = types.Range;

/// The fields every event has.
pub const CommonEvent = payload.CommonEvent;
/// A display changed.
pub const DisplayEvent = payload.DisplayEvent;
/// A window changed.
pub const WindowEvent = payload.WindowEvent;
/// A keyboard connected or disconnected.
pub const KeyboardDeviceEvent = payload.KeyboardDeviceEvent;
/// A key pressed or released.
pub const KeyboardEvent = payload.KeyboardEvent;
/// An input method's composition.
pub const TextEditingEvent = payload.TextEditingEvent;
/// An input method's candidates.
pub const TextEditingCandidatesEvent = payload.TextEditingCandidatesEvent;
/// Text typed.
pub const TextInputEvent = payload.TextInputEvent;
/// A mouse connected or disconnected.
pub const MouseDeviceEvent = payload.MouseDeviceEvent;
/// The mouse moved.
pub const MouseMotionEvent = payload.MouseMotionEvent;
/// A mouse button pressed or released.
pub const MouseButtonEvent = payload.MouseButtonEvent;
/// A mouse wheel moved.
pub const MouseWheelEvent = payload.MouseWheelEvent;
/// A joystick axis moved.
pub const JoyAxisEvent = payload.JoyAxisEvent;
/// A joystick trackball moved.
pub const JoyBallEvent = payload.JoyBallEvent;
/// A joystick hat moved.
pub const JoyHatEvent = payload.JoyHatEvent;
/// A joystick button pressed or released.
pub const JoyButtonEvent = payload.JoyButtonEvent;
/// A joystick connected, disconnected or updated.
pub const JoyDeviceEvent = payload.JoyDeviceEvent;
/// A joystick's battery changed.
pub const JoyBatteryEvent = payload.JoyBatteryEvent;
/// A gamepad axis moved.
pub const GamepadAxisEvent = payload.GamepadAxisEvent;
/// A gamepad button pressed or released.
pub const GamepadButtonEvent = payload.GamepadButtonEvent;
/// A gamepad connected, disconnected, remapped or updated.
pub const GamepadDeviceEvent = payload.GamepadDeviceEvent;
/// A finger on a gamepad's touchpad.
pub const GamepadTouchpadEvent = payload.GamepadTouchpadEvent;
/// A gamepad's sensor read.
pub const GamepadSensorEvent = payload.GamepadSensorEvent;
/// An audio device connected, removed or changed.
pub const AudioDeviceEvent = payload.AudioDeviceEvent;
/// A camera connected, removed, approved or denied.
pub const CameraDeviceEvent = payload.CameraDeviceEvent;
/// A renderer lost state.
pub const RenderEvent = payload.RenderEvent;
/// A finger on a touch device.
pub const TouchFingerEvent = payload.TouchFingerEvent;
/// A pinch gesture.
pub const PinchFingerEvent = payload.PinchFingerEvent;
/// A pen came into or left reach.
pub const PenProximityEvent = payload.PenProximityEvent;
/// A pen moved.
pub const PenMotionEvent = payload.PenMotionEvent;
/// A pen touched or left the surface.
pub const PenTouchEvent = payload.PenTouchEvent;
/// A pen button pressed or released.
pub const PenButtonEvent = payload.PenButtonEvent;
/// A pen axis changed.
pub const PenAxisEvent = payload.PenAxisEvent;
/// Something dropped on a window.
pub const DropEvent = payload.DropEvent;
/// The clipboard changed.
pub const ClipboardEvent = payload.ClipboardEvent;
/// A sensor read.
pub const SensorEvent = payload.SensorEvent;
/// A request to quit.
pub const QuitEvent = payload.QuitEvent;
/// An event of the app's own.
pub const UserEvent = payload.UserEvent;
/// A selection in an input method's composition, in code points.
pub const Selection = payload.Selection;
/// A range of bytes in an event's text.
pub const TextRange = payload.TextRange;
/// A list of strings an event carries.
pub const Strings = payload.Strings;

/// A joystick's ID, which gamepads share.
pub const JoystickId = device.JoystickId;
/// An audio device's ID.
pub const AudioDeviceId = device.AudioDeviceId;
/// A camera's ID.
pub const CameraId = device.CameraId;
/// A sensor's ID.
pub const SensorId = device.SensorId;

/// Reads the platform's input and the devices' state into the queue: the
/// window system's messages, joysticks, sensors, audio and camera devices.
/// It also frees the text of the events this thread took before, and runs
/// the callbacks other threads queued for the main thread. `pollEvent`,
/// `pollEvents` and the waits pump on their own. Call it on the main
/// thread.
pub fn pumpEvents() void {
    thread_class.main();
    c.events.SDL_PumpEvents();
}

/// Takes the next event off the queue, or returns null once the queue has
/// none left this cycle. A cycle's first call pumps (`pumpEvents`); calls
/// after it take what that pump queued, one per call, each taking SDL's
/// queue lock, until SDL's end-of-cycle marker comes off and the call
/// returns null. The next call starts a new cycle. `pollEvents` takes a
/// cycle's events in one call. Call it on the main thread.
pub fn pollEvent() ?Event {
    thread_class.main();
    var next: Event = undefined;
    if (!c.events.SDL_PollEvent(mirror.cast(*c.events.SDL_Event, &next))) return null;
    return next;
}

/// Pumps once, then takes up to `buffer.len` events off the queue into
/// `buffer` under one lock, and returns the part filled. The events left
/// over stay queued for the next call. Empty when events are not running.
/// Call it on the main thread.
pub fn pollEvents(buffer: []Event) []Event {
    thread_class.main();
    c.events.SDL_PumpEvents();
    return getEvents(buffer, .all) catch buffer[0..0];
}

/// Waits for an event and takes it off the queue, pumping as it waits.
/// Fails when events are not running. Call it on the main thread.
pub fn waitEvent() Error!Event {
    thread_class.main();
    var next: Event = undefined;
    try err.ok(c.events.SDL_WaitEvent(mirror.cast(*c.events.SDL_Event, &next)));
    return next;
}

/// Waits up to `timeout` for an event and takes it off the queue, pumping
/// as it waits; null when none came in time, or events are not running
/// (SDL reports both alike). A timeout past SDL's `int` milliseconds
/// fails with `error.TooLong`. Call it on the main thread.
pub fn waitEventTimeout(timeout: timer.Milliseconds) Error!?Event {
    thread_class.main();
    const ms = aegis.int.cast(i32, timeout.raw()) catch return error.TooLong;
    var next: Event = undefined;
    if (!c.events.SDL_WaitEventTimeout(mirror.cast(*c.events.SDL_Event, &next), ms)) return null;
    return next;
}

/// SDL's count for one of the queue calls: as many events as `len` asks,
/// at most what an `int` counts.
fn countOf(len: usize) c_int {
    return aegis.int.cast(c_int, len) catch std.math.maxInt(c_int);
}

/// The first `count` events of `buffer`, `count` from SDL.
fn filled(buffer: []Event, count: c_int) Error![]Event {
    const n = aegis.int.cast(usize, try err.nonNegative(count)) catch
        aegis.assert.never("a count nonNegative passed is negative");
    return buffer[0..n];
}

/// Adds `list` to the back of the queue, as SDL's `SDL_PeepEvents` with
/// `SDL_ADDEVENT`: without the filter and the watches, which `pushEvent`
/// runs. Returns how many were added, fewer than `list.len` when the queue
/// filled up (SDL then sets `lastError`). Fails when events are not running.
/// SDL's parameter is not const; it reads the list. Any thread may call it.
pub fn addEvents(list: []Event) Error!usize {
    const count = c.events.SDL_PeepEvents(mirror.cast([*]c.events.SDL_Event, list.ptr), countOf(list.len), c.events.SDL_ADDEVENT, 0, 0);
    return (try filled(list, count)).len;
}

/// Copies the queued events whose types are in `range` into `buffer`, from
/// the front, leaving them queued, as SDL's `SDL_PeepEvents` with
/// `SDL_PEEKEVENT`. Returns the part filled. It does not pump. Fails when
/// events are not running. Any thread may call it.
pub fn peepEvents(buffer: []Event, range: Range) Error![]Event {
    const count = c.events.SDL_PeepEvents(mirror.cast([*]c.events.SDL_Event, buffer.ptr), countOf(buffer.len), c.events.SDL_PEEKEVENT, @backingInt(range.first), @backingInt(range.last));
    return filled(buffer, count);
}

/// Takes the queued events whose types are in `range` off the queue into
/// `buffer`, from the front, as SDL's `SDL_PeepEvents` with
/// `SDL_GETEVENT`. Returns the part filled. It does not pump. Their text is
/// this thread's from now on (`payload.zig`). Fails when events are not
/// running. Any thread may call it.
pub fn getEvents(buffer: []Event, range: Range) Error![]Event {
    const count = c.events.SDL_PeepEvents(mirror.cast([*]c.events.SDL_Event, buffer.ptr), countOf(buffer.len), c.events.SDL_GETEVENT, @backingInt(range.first), @backingInt(range.last));
    return filled(buffer, count);
}

/// How many queued events have types in `range`, as SDL's `SDL_PeepEvents`
/// with no buffer. It does not pump. Fails when events are not running.
/// Any thread may call it.
pub fn countEvents(range: Range) Error!usize {
    const count = try err.nonNegative(c.events.SDL_PeepEvents(null, 0, c.events.SDL_PEEKEVENT, @backingInt(range.first), @backingInt(range.last)));
    return aegis.int.cast(usize, count) catch aegis.assert.never("a count nonNegative passed is negative");
}

/// Whether an event of `event_type` is queued. It does not pump. Any thread
/// may call it.
pub fn hasEvent(event_type: EventType) bool {
    return c.events.SDL_HasEvent(@backingInt(event_type));
}

/// Whether an event with a type in `range` is queued. It does not pump.
/// Any thread may call it.
pub fn hasEvents(range: Range) bool {
    return c.events.SDL_HasEvents(@backingInt(range.first), @backingInt(range.last));
}

/// Drops the queued events of `event_type`. It does not pump: events the
/// platform has not handed SDL yet arrive later. Any thread may call it.
pub fn flushEvent(event_type: EventType) void {
    c.events.SDL_FlushEvent(@backingInt(event_type));
}

/// Drops the queued events whose types are in `range`, as `flushEvent`
/// does. Any thread may call it.
pub fn flushEvents(range: Range) void {
    c.events.SDL_FlushEvents(@backingInt(range.first), @backingInt(range.last));
}

/// Adds `pushed` to the back of the queue, after the filter and the
/// watches have seen it. SDL sets its timestamp when it has none. Any
/// thread may call it; SDL wakes a thread waiting for events.
///
/// Returns `error.Filtered` when the event filter or a watch dropped the
/// event, and `error.SdlFailed` when SDL could not queue it (the queue is
/// full, or events are not running). Text pointers in the event are queued
/// as they are: they must stay valid until the event is taken and handled.
pub fn pushEvent(pushed: *Event) PushError!void {
    if (c.events.SDL_PushEvent(mirror.cast(*c.events.SDL_Event, pushed))) return;
    // SDL answers false for both. It clears its error for a drop
    // (SDL_events.c, SDL_PushEvent), sets one when the queue is full, and
    // sets none when events are not running, so that case is told apart by
    // asking whether they are.
    if (err.lastError().len != 0) return error.SdlFailed;
    if (c.init.SDL_WasInit(c.init.SDL_INIT_EVENTS) == 0) {
        err.setError("events are not running", .{});
        return error.SdlFailed;
    }
    return error.Filtered;
}

/// What `pushEvent` can return.
pub const PushError = Error || error{
    /// The event filter or a watch dropped the event.
    Filtered,
};

/// Turns events of `event_type` on or off. Turning a type off drops those
/// queued and stops SDL sending new ones; `pushEvent` still queues it, since
/// SDL checks the switch in its senders and not in the queue. Turning a
/// gamepad type on turns its joystick types on too. Turning off a type
/// takes one small allocation the first time a block of 256 types is
/// touched. Any thread may call it.
pub fn setEventEnabled(event_type: EventType, enabled: bool) void {
    c.events.SDL_SetEventEnabled(@backingInt(event_type), enabled);
}

/// Whether events of `event_type` are on. Any thread may call it.
pub fn eventEnabled(event_type: EventType) bool {
    return c.events.SDL_EventEnabled(@backingInt(event_type));
}

/// Reserves `count` event types of the app's own, consecutive, and returns
/// their range; null when `count` is 0 or the types from `EventType.user`
/// to `EventType.last` are used up. Types are never given back, and a
/// call that finds too few left still uses them up. Any thread may call
/// it.
///
/// SDL 3.4.22 checks only that the block starts before `EventType.last`,
/// so it can hand out a block that runs past it, whose types no queue call
/// reaches (UPSTREAM.md). This wrapper returns null for such a block.
pub fn registerEvents(count: u16) ?Range {
    if (count == 0) return null;
    const base = c.events.SDL_RegisterEvents(count);
    if (base == 0) return null;
    const last = std.math.add(u32, base, count - 1) catch return null;
    if (last > c.events.SDL_EVENT_LAST) return null;
    return .{ .first = payload.typeOf(base), .last = payload.typeOf(last) };
}

/// The function and userdata SDL holds for the event filter.
pub const FilterPair = struct {
    /// The C function.
    function: c.events.SDL_EventFilter,
    /// Its userdata.
    userdata: ?*anyopaque,
};

/// The event filter SDL calls now, and its userdata; both null for none.
fn currentFilter() FilterPair {
    var pair: FilterPair = .{ .function = null, .userdata = null };
    _ = c.events.SDL_GetEventFilter(&pair.function, &pair.userdata);
    return pair;
}

/// An event filter set with `setFilter`. `remove` puts back the one it
/// replaced.
pub const Filter = struct {
    /// The pair SDL holds.
    token: callback.Token(c.events.SDL_EventFilter),
    /// The filter this one replaced.
    previous: FilterPair,

    /// Puts back the filter this one replaced, which SDL runs over the
    /// queued events as it does on `setFilter`. Filters are removed in the
    /// reverse order they were set; another order stops the program, in
    /// every build. Once it returns SDL makes no further call to the
    /// context: SDL swaps the filter under the lock its calls hold. Any
    /// thread may call it.
    pub fn remove(self: Filter) void {
        const current = currentFilter();
        aegis.assert.invariant(
            current.function == self.token.function and current.userdata == self.token.userdata,
            "zplatform.events: a filter was removed while a later one was still set; remove them in reverse order",
        );
        c.events.SDL_SetEventFilter(self.previous.function, self.previous.userdata);
        self.token.release();
    }
};

/// Has `context.filter(event)` decide, for each event pushed from now on,
/// whether it is queued: true queues it, false drops it. SDL also runs it
/// over the events already queued, during this call, and drops those it
/// refuses. It replaces the filter set before it, which `remove` puts back.
///
/// `context` points to a value whose type has
/// `pub fn filter(self, event: *events.Event) bool`.
/// It runs on the thread that pushes the event, with SDL's watch-list lock
/// held (and the queue's lock too during `setFilter` and `remove`), before
/// the watches see the event. It may change the event. `context` must stay
/// valid until the filter is removed. Any thread may call it.
pub fn setFilter(context: anytype) Filter {
    const previous = currentFilter();
    const adapter = callback.view(FilterAdapter(@TypeOf(context)), context);
    const pending = callback.stored(c.events.SDL_EventFilter, "filter", adapter);
    c.events.SDL_SetEventFilter(pending.function, pending.userdata);
    return .{ .token = pending.commit(), .previous = previous };
}

/// An event watch from `addWatch`. Remove it with `remove` before its
/// context goes away.
pub const Watch = struct {
    /// The pair SDL holds.
    token: callback.Token(c.events.SDL_EventFilter),

    /// Stops the watch. Once it returns SDL makes no further call to the
    /// context, unless the call is made from inside a watch: SDL then marks
    /// it removed and skips it from the next event on. Any thread may call
    /// it.
    pub fn remove(self: Watch) void {
        c.events.SDL_RemoveEventWatch(self.token.function, self.token.userdata);
        self.token.release();
    }
};

/// Calls `context.watch(event)` with each event pushed from now on, after
/// the filter has passed it and before it is queued, until the watch is
/// removed. A watch also sees the events SDL never queues: the app's
/// lifecycle events (`terminating`, `low_memory`, the `*_background` and
/// `*_foreground` events), which on iOS and Android must be handled before
/// the call that sends them returns.
///
/// `context` points to a value whose type has
/// `pub fn watch(self, event: *const events.Event) void`.
/// It runs on the thread that pushes the event, with SDL's watch-list lock
/// held: often not the main thread. `context` must stay valid until the
/// watch is removed. Fails only when SDL cannot grow its list. Any thread
/// may call it.
pub fn addWatch(context: anytype) Error!Watch {
    const adapter = callback.view(WatchAdapter(@TypeOf(context)), context);
    const pending = callback.stored(c.events.SDL_EventFilter, "watch", adapter);
    try err.ok(c.events.SDL_AddEventWatch(pending.function, pending.userdata));
    return .{ .token = pending.commit() };
}

/// Runs `context.filter(event)` over the queued events now, front to back,
/// and drops each it returns false for. It does not pump.
///
/// `context` is a pointer to a value, or a value kept for the call, whose
/// type has `pub fn filter(self, event: *events.Event) bool`. It runs on
/// the calling thread, before `filterEvents` returns, with SDL's queue
/// lock held: it must not push, peek or take events. Any thread may call
/// it.
pub fn filterEvents(context: anytype) void {
    const Context = @TypeOf(context);
    const by_pointer = switch (@typeInfo(Context)) {
        .pointer => |pointer| pointer.size == .one,
        else => false,
    };
    var kept = context;
    const pointer = if (by_pointer) kept else &kept;
    const adapter = callback.view(FilterAdapter(@TypeOf(pointer)), pointer);
    var pair = callback.once(c.events.SDL_EventFilter, "filter", adapter);
    c.events.SDL_FilterEvents(pair.function(), pair.userdata());
}

/// SDL's view of a filter's context: SDL's event pointer, never null,
/// handed on as an `*Event`.
fn FilterAdapter(comptime Context: type) type {
    return opaque {
        const Self = @This();

        /// SDL's filter callback.
        pub fn filter(self: *Self, raw: ?*c.events.SDL_Event) bool {
            const context = callback.contextOf(Context, self);
            return context.filter(mirror.cast(*Event, raw orelse return true));
        }
    };
}

/// SDL's view of a watch's context. SDL ignores a watch's result.
fn WatchAdapter(comptime Context: type) type {
    return opaque {
        const Self = @This();

        /// SDL's watch callback.
        pub fn watch(self: *Self, raw: ?*c.events.SDL_Event) bool {
            const context = callback.contextOf(Context, self);
            context.watch(mirror.cast(*const Event, raw orelse return true));
            return true;
        }
    };
}
