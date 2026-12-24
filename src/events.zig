//! Events (`SDL_events.h`): the queue SDL fills from the platform and the
//! devices, and the app's own events.
//!
//! Each frame, pump the platform once and take what is queued:
//!
//!     var buffer: [64]events.Event = undefined;
//!     var batch = try events.drain(&buffer);
//!     while (batch.next()) |event| switch (event.kind()) {
//!         .quit => return,
//!         .key_down => |key| handleKey(key.scancode),
//!         else => {},
//!     };
//!
//! `drain` pumps once and takes up to `buffer.len` events under one lock,
//! and refills the buffer until every event queued at the pump has come;
//! `poll` takes one per call, one lock each (docs/frame.md has the
//! measurements). Neither allocates once SDL's queue has warmed up. Text in
//! events lasts until the next pump on the same thread (`payload.zig`'s doc
//! comment).
//!
//! Pumping belongs on the main thread, the thread that set video up:
//! `pump`, `drain`, `poll`, `wait` and `waitTimeout` check it in safe
//! builds. Pushing, peeking and the rest are safe on any thread.
//!
//! An event filter and event watches see each event as it is pushed, on the
//! pushing thread, which is often not the main thread (a device's thread,
//! the audio thread, any thread that calls `push`). SDL holds its
//! watch-list lock while they run: a watch that waits on a thread that is
//! pushing an event deadlocks.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const span = @import("span.zig");
const thread_class = @import("thread/class.zig");
const event = @import("events/event.zig");
const types = @import("events/types.zig");
const payload = @import("events/payload.zig");
const record = @import("events/record.zig");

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

/// Reads the platform's input and the devices' state into the queue: the
/// window system's messages, joysticks, sensors, audio and camera devices.
/// It also frees the text of the events this thread took before, and runs
/// the callbacks other threads queued for the main thread. `drain`, `poll`
/// and the waits pump on their own. Call it on the main thread.
pub fn pump() void {
    thread_class.main();
    c.events.SDL_PumpEvents();
}

/// Pumps once, and returns the events then queued, to go through with
/// `Drain.next`:
///
///     var batch = try events.drain(&buffer);
///     while (batch.next()) |event| switch (event.kind()) { ... };
///
/// It takes up to `buffer.len` events into `buffer` under one lock, and the
/// rest a buffer at a time as `next` asks for them, so a buffer of any
/// length gives every event. An event pushed while the events are handled
/// goes behind them and waits for the next `drain`, unless a handler also
/// takes or flushes events queued before it. A loop that ends early leaves
/// queued what `buffer` has not held, and drops what it holds.
///
/// Do not pump while going through the events: a pump frees the text of
/// those taken, and so of those still in `buffer`. Beside the functions here
/// that pump, on macOS `video.Window.sync` does, and a window change that
/// waits.
///
/// `buffer` must hold at least one event: an empty one stops the program, in
/// every build. It is the drain's until the last `next`. Fails when events
/// are not running. Call it on the main thread.
pub fn drain(buffer: []Event) Error!Drain {
    thread_class.main();
    aegis.assert.invariant(buffer.len > 0, "zplatform.events: drain was given a buffer that holds no event");
    c.events.SDL_PumpEvents();
    const batch = take(buffer, .all) catch |failure| {
        try requireRunning();
        return failure;
    };
    // A batch short of the buffer emptied the queue. The count comes before
    // any event is handled, so that what a handler pushes is not in it. It
    // fails only when events have just stopped, and then nothing is queued.
    const queued: usize = if (batch.len < buffer.len) 0 else count(.all) catch 0;
    return .{ .buffer = buffer, .batch = batch, .queued = queued };
}

/// The events of one `drain`.
pub const Drain = struct {
    /// The caller's buffer.
    buffer: []Event,
    /// The part of it that holds the events taken last.
    batch: []Event,
    /// How many of `batch` `next` has returned.
    returned: usize = 0,
    /// How many events are still to come from the queue, at most.
    queued: usize,

    /// The next event, or null when each event queued at the pump has come.
    /// The event is in the drain's buffer, valid until the next `next`. Its
    /// text is valid until the next pump on this thread, as is the text of
    /// those before it: `next` never pumps, and a handler must not. When `buffer` is used up it takes
    /// the next batch, under one lock. It ends early when the queue is
    /// emptied or events stop while the events are handled. Call it on the
    /// main thread.
    pub fn next(self: *Drain) ?*Event {
        thread_class.main();
        if (self.returned == self.batch.len) {
            if (self.queued == 0) return null;
            self.refill();
            if (self.batch.len == 0) return null;
        }
        defer self.returned += 1;
        return &self.batch[self.returned];
    }

    /// Takes the next batch from the front of the queue, never past the
    /// events counted at the pump. An empty one ends the drain, and so does
    /// a failure, which means that events have stopped.
    fn refill(self: *Drain) void {
        const room = self.buffer[0..@min(self.buffer.len, self.queued)];
        self.batch = take(room, .all) catch self.buffer[0..0];
        self.returned = 0;
        self.queued = if (self.batch.len == 0) 0 else self.queued - self.batch.len;
    }
};

/// Takes the next event off the queue, or returns null once the queue has
/// none left this cycle. A cycle's first call pumps (`pump`); calls after it
/// take what that pump queued, one per call, each taking SDL's queue lock,
/// until SDL's end-of-cycle marker comes off and the call returns null. The
/// next call starts a new cycle. `drain` takes a cycle's events under fewer
/// locks. Fails when events are not running. Call it on the main thread.
pub fn poll() Error!?Event {
    thread_class.main();
    var taken: Event = undefined;
    if (c.events.SDL_PollEvent(mirror.cast(*c.events.SDL_Event, &taken))) return taken;
    try requireRunning();
    return null;
}

/// Waits for an event and takes it off the queue, pumping as it waits.
/// Fails when events are not running, or the system could not wait. Call it
/// on the main thread.
pub fn wait() Error!Event {
    thread_class.main();
    var taken: Event = undefined;
    if (c.events.SDL_WaitEvent(mirror.cast(*c.events.SDL_Event, &taken))) return taken;
    try requireRunning();
    return error.SdlFailed;
}

/// Waits up to `timeout` for an event and takes it off the queue, pumping
/// as it waits; null when none came in time. With `.none` it waits without
/// a limit, and a timeout of zero or less is `poll`. Fails when events are
/// not running, and with `.none` when the system could not wait. Call it on
/// the main thread.
///
/// `io` is read for a deadline only. The wait is not a cancellation point:
/// cancelling the task does not end it. A wait longer than 24.8 days, the
/// most SDL's `int` of milliseconds holds, returns early, as a timeout.
pub fn waitTimeout(io: std.Io, timeout: std.Io.Timeout) Error!?Event {
    thread_class.main();
    var taken: Event = undefined;
    if (c.events.SDL_WaitEventTimeout(mirror.cast(*c.events.SDL_Event, &taken), span.waitMs(io, timeout))) return taken;
    try requireRunning();
    if (timeout == .none) return error.SdlFailed;
    return null;
}

/// Fails, with a message, when events are not running. For the calls whose
/// answer from SDL is the same for that as for an event that did not come:
/// ask after SDL has given it.
fn requireRunning() Error!void {
    if (c.init.SDL_WasInit(c.init.SDL_INIT_EVENTS) != 0) return;
    err.setError("events are not running", .{});
    return error.SdlFailed;
}

/// SDL's count for one of the queue calls: as many events as `len` asks,
/// at most what an `int` counts.
fn countOf(len: usize) c_int {
    return aegis.int.cast(c_int, len) catch std.math.maxInt(c_int);
}

/// The count `n` from one of SDL's queue calls, which is negative when events
/// are not running, for most of them without a message.
fn queueCount(n: c_int) Error!usize {
    return aegis.int.cast(usize, n) catch {
        try requireRunning();
        return error.SdlFailed;
    };
}

/// The first `n` events of `buffer`, `n` from SDL.
fn filled(buffer: []Event, n: c_int) Error![]Event {
    return buffer[0..try queueCount(n)];
}

/// Adds `list` to the back of the queue, as SDL's `SDL_PeepEvents` with
/// `SDL_ADDEVENT`: without the filter and the watches, which `push` runs.
/// Returns how many were added, fewer than `list.len` when the queue filled
/// up (SDL then sets `lastError`). Fails when events are not running. SDL's
/// parameter is not const; it reads the list. Any thread may call it.
pub fn add(list: []Event) Error!usize {
    const n = c.events.SDL_PeepEvents(mirror.cast([*]c.events.SDL_Event, list.ptr), countOf(list.len), c.events.SDL_ADDEVENT, 0, 0);
    return (try filled(list, n)).len;
}

/// Copies the queued events whose types are in `range` into `buffer`, from
/// the front, leaving them queued, as SDL's `SDL_PeepEvents` with
/// `SDL_PEEKEVENT`. Returns the part filled. It does not pump. Fails when
/// events are not running. Any thread may call it.
pub fn peek(buffer: []Event, range: Range) Error![]Event {
    const n = c.events.SDL_PeepEvents(mirror.cast([*]c.events.SDL_Event, buffer.ptr), countOf(buffer.len), c.events.SDL_PEEKEVENT, range.first.toRaw(), range.last.toRaw());
    return filled(buffer, n);
}

/// Takes the queued events whose types are in `range` off the queue into
/// `buffer`, from the front, as SDL's `SDL_PeepEvents` with
/// `SDL_GETEVENT`. Returns the part filled. It does not pump. Their text is
/// this thread's from now on (`payload.zig`). Fails when events are not
/// running. Any thread may call it.
pub fn take(buffer: []Event, range: Range) Error![]Event {
    const n = c.events.SDL_PeepEvents(mirror.cast([*]c.events.SDL_Event, buffer.ptr), countOf(buffer.len), c.events.SDL_GETEVENT, range.first.toRaw(), range.last.toRaw());
    return filled(buffer, n);
}

/// How many queued events have types in `range`, as SDL's `SDL_PeepEvents`
/// with no buffer. It does not pump. Fails when events are not running.
/// Any thread may call it.
pub fn count(range: Range) Error!usize {
    return queueCount(c.events.SDL_PeepEvents(null, 0, c.events.SDL_PEEKEVENT, range.first.toRaw(), range.last.toRaw()));
}

/// Whether an event with a type in `range` is queued, `.only(event_type)`
/// for one type. It does not pump. SDL's own end-of-cycle marker (`poll`)
/// counts for a range that holds its type, as `.all` does; `count` leaves
/// it out. Any thread may call it.
pub fn has(range: Range) bool {
    return c.events.SDL_HasEvents(range.first.toRaw(), range.last.toRaw());
}

/// Drops the queued events whose types are in `range`, `.only(event_type)`
/// for one type. It does not pump: events the platform has not handed SDL
/// yet arrive later. Any thread may call it.
pub fn flush(range: Range) void {
    c.events.SDL_FlushEvents(range.first.toRaw(), range.last.toRaw());
}

/// Adds `pushed` to the back of the queue, after the filter and the
/// watches have seen it. SDL sets its timestamp when it has none. Any
/// thread may call it; SDL wakes a thread waiting for events.
///
/// Returns `error.Filtered` when the event filter or a watch dropped the
/// event, and `error.SdlFailed` when SDL could not queue it (the queue is
/// full, or events are not running). Text pointers in the event are queued
/// as they are: they must stay valid until the event is taken and handled.
pub fn push(pushed: *Event) PushError!void {
    if (c.events.SDL_PushEvent(mirror.cast(*c.events.SDL_Event, pushed))) return;
    // SDL answers false for both. When events are not running it leaves the
    // error as it was, so that comes first. Then it has cleared its error for
    // a drop (SDL_events.c, SDL_PushEvent) and set one for a full queue.
    try requireRunning();
    if (err.lastError().len != 0) return error.SdlFailed;
    return error.Filtered;
}

/// What `push` can return.
pub const PushError = Error || error{
    /// The event filter or a watch dropped the event.
    Filtered,
};

/// Turns events of `event_type` on or off. Turning a type off drops those
/// queued and stops SDL sending new ones; `push` still queues it, since
/// SDL checks the switch in its senders and not in the queue. Turning a
/// gamepad type on turns its joystick types on too. Turning off a type
/// takes one small allocation the first time a block of 256 types is
/// touched. Any thread may call it.
pub fn setEnabled(event_type: EventType, on: bool) void {
    c.events.SDL_SetEventEnabled(event_type.toRaw(), on);
}

/// Whether events of `event_type` are on. Any thread may call it.
pub fn enabled(event_type: EventType) bool {
    return c.events.SDL_EventEnabled(event_type.toRaw());
}

/// Reserves `n` event types of the app's own, consecutive, and returns
/// their range; null when `n` is 0 or the types from `EventType.user`
/// to `EventType.last` are used up. Types are never given back, and a
/// call that finds too few left still uses them up. Any thread may call
/// it.
///
/// SDL 3.4.22 checks only that the block starts before `EventType.last`,
/// so it can hand out a block that runs past it, whose types no queue call
/// reaches (UPSTREAM.md). This wrapper returns null for such a block.
pub fn register(n: u16) ?Range {
    if (n == 0) return null;
    const base = c.events.SDL_RegisterEvents(n);
    if (base == 0) return null;
    const last = std.math.add(u32, base, n - 1) catch return null;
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
    ///
    /// When events have stopped since, SDL dropped the filter then, with the
    /// one it replaced: nothing is put back, and `remove` only ends the
    /// registration.
    pub fn remove(self: Filter) void {
        const current = currentFilter();
        if (current.function == null) {
            self.token.release();
            return;
        }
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
///
/// SDL drops the filter when events stop, at `quit` or the last
/// `quitSubSystem` of what uses them. The filter is still removed, before the
/// stop or after it. To have it again after a restart, remove it first and
/// then set it, so that filters are removed in the reverse order.
pub fn setFilter(context: anytype) Filter {
    const previous = currentFilter();
    const adapter = callback.view(SetFilterAdapter(@TypeOf(context)), context);
    const pending = callback.stored(c.events.SDL_EventFilter, "filter", adapter);
    c.events.SDL_SetEventFilter(pending.function, pending.userdata);
    return .{ .token = pending.commit(), .previous = previous };
}

/// An event watch from `addWatch`. Remove it with `remove`, once, before its
/// context goes away.
pub const Watch = struct {
    /// The pair SDL holds. Its userdata is the watch's own number, not the
    /// context.
    token: callback.Token(c.events.SDL_EventFilter),

    /// Stops the watch, and no other of the same context. Once it returns
    /// there is no further call to the context. Any thread may call it, and
    /// so may a watch or the filter, for any watch. A second call for one
    /// watch stops the program, in every build.
    ///
    /// An event pushed from inside a watch or the filter makes SDL lose count
    /// of its watches (UPSTREAM.md): when a watch is removed inside either
    /// after that, and before the outermost push returns, another watch may
    /// miss the event or see it twice.
    pub fn remove(self: Watch) void {
        c.events.SDL_RemoveEventWatch(self.token.function, self.token.userdata);
        if (filtering != 0) keepCount();
        callback.view(record.Name, self.token.userdata.?).end();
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
/// While a person drags or resizes a window on Windows, the system keeps the
/// thread inside the call that takes the events, and a loop gets none until
/// the mouse is let go. A watch still runs, on that thread, for each of the
/// window's events (`window_moved`, `window_resized`,
/// `window_pixel_size_changed`) and for the `window_exposed` that SDL sends on
/// a timer (`SDL_windowsevents.c:1901-1934`), where a program that owns its
/// loop can draw. `app.run` keeps iterating by itself.
///
/// `context` points to a value whose type has
/// `pub fn watch(self, event: *const events.Event) void`.
/// It runs on the thread that pushes the event, with SDL's watch-list lock
/// held: often not the main thread. `context` must stay valid until the
/// watch is removed. One context may have several watches, each with its own
/// call. Fails only when SDL has no memory for the watch. Any thread may call
/// it.
///
/// SDL drops the watch when events stop, as it does a filter (`setFilter`):
/// add it again after a restart, and remove the old one all the same, in
/// either order.
pub fn addWatch(context: anytype) Error!Watch {
    const Context = @TypeOf(context);
    const by_pointer = switch (@typeInfo(Context)) {
        .pointer => |pointer| pointer.size == .one,
        else => false,
    };
    if (!by_pointer) @compileError("an event watch takes a pointer to its context, which outlives the watch, not " ++ @typeName(Context));
    const method = struct {
        fn watch(erased: *anyopaque, raw: *c.events.SDL_Event) void {
            callback.contextOf(Context, erased).watch(mirror.cast(*const Event, raw));
        }
    };
    const name = try record.Name.begin(.{ .context = callback.view(anyopaque, context), .call = method.watch });
    const pending = callback.stored(c.events.SDL_EventFilter, "watch", name);
    err.ok(c.events.SDL_AddEventWatch(pending.function, pending.userdata)) catch |failure| {
        name.end();
        return failure;
    };
    return .{ .token = pending.commit() };
}

/// Runs `context.filter(event)` over the queued events now, front to back,
/// and drops each it returns false for. It does not pump.
///
/// `context` is a pointer to a value, or a value kept for the call, whose
/// type has `pub fn filter(self, event: *events.Event) bool`. It runs on
/// the calling thread, before this returns, with SDL's queue lock held: it
/// must not push, peek or take events. Any thread may call it.
pub fn filter(context: anytype) void {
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

/// SDL's view of the context of one `filter` call: SDL's event pointer, never
/// null, handed on as an `*Event`.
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

/// How many calls of a filter from `setFilter` the calling thread is inside:
/// more than one when a filter pushes.
threadlocal var filtering: usize = 0;

/// Puts a watch that does nothing in the place of one the filter removed. SDL
/// counted its watches before it called the filter, and then calls that many
/// places of its list, whatever is left in them (UPSTREAM.md). The filter runs
/// with the list's lock held, so no other thread comes between.
fn keepCount() void {
    const kept = c.events.SDL_AddEventWatch(&placeholder, null);
    // SDL has just had room for as many. Without the place it would call the
    // last watch twice.
    aegis.assert.invariant(kept, "zplatform.events: SDL found no memory for its list of watches");
}

/// The watch `keepCount` adds. It takes itself out at the first event it sees.
fn placeholder(_: ?*anyopaque, _: ?*c.events.SDL_Event) callconv(.c) bool {
    c.events.SDL_RemoveEventWatch(&placeholder, null);
    return true;
}

/// `FilterAdapter` for the filter SDL stores, which counts the calls under
/// way for `Watch.remove`.
fn SetFilterAdapter(comptime Context: type) type {
    return opaque {
        const Self = @This();

        /// SDL's filter callback.
        pub fn filter(self: *Self, raw: ?*c.events.SDL_Event) bool {
            const context = callback.contextOf(Context, self);
            const pushed = mirror.cast(*Event, raw orelse return true);
            filtering += 1;
            defer filtering -= 1;
            return context.filter(pushed);
        }
    };
}
