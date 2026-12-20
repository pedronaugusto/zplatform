//! The event: SDL's `SDL_Event` union, viewed in place, and its typed form.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("../c.zig");
const err = @import("../error.zig");
const mirror = @import("../mirror.zig");
const video = @import("../video.zig");
const payload = @import("payload.zig");
const EventType = @import("event_type.zig").EventType;

const Recoverable = err.Recoverable;
const Window = video.Window;

const CommonEvent = payload.CommonEvent;
const DisplayEvent = payload.DisplayEvent;
const WindowEvent = payload.WindowEvent;
const KeyboardDeviceEvent = payload.KeyboardDeviceEvent;
const KeyboardEvent = payload.KeyboardEvent;
const TextEditingEvent = payload.TextEditingEvent;
const TextEditingCandidatesEvent = payload.TextEditingCandidatesEvent;
const TextInputEvent = payload.TextInputEvent;
const MouseDeviceEvent = payload.MouseDeviceEvent;
const MouseMotionEvent = payload.MouseMotionEvent;
const MouseButtonEvent = payload.MouseButtonEvent;
const MouseWheelEvent = payload.MouseWheelEvent;
const JoyAxisEvent = payload.JoyAxisEvent;
const JoyBallEvent = payload.JoyBallEvent;
const JoyHatEvent = payload.JoyHatEvent;
const JoyButtonEvent = payload.JoyButtonEvent;
const JoyDeviceEvent = payload.JoyDeviceEvent;
const JoyBatteryEvent = payload.JoyBatteryEvent;
const GamepadAxisEvent = payload.GamepadAxisEvent;
const GamepadButtonEvent = payload.GamepadButtonEvent;
const GamepadDeviceEvent = payload.GamepadDeviceEvent;
const GamepadTouchpadEvent = payload.GamepadTouchpadEvent;
const GamepadSensorEvent = payload.GamepadSensorEvent;
const AudioDeviceEvent = payload.AudioDeviceEvent;
const CameraDeviceEvent = payload.CameraDeviceEvent;
const RenderEvent = payload.RenderEvent;
const TouchFingerEvent = payload.TouchFingerEvent;
const PinchFingerEvent = payload.PinchFingerEvent;
const PenProximityEvent = payload.PenProximityEvent;
const PenMotionEvent = payload.PenMotionEvent;
const PenTouchEvent = payload.PenTouchEvent;
const PenButtonEvent = payload.PenButtonEvent;
const PenAxisEvent = payload.PenAxisEvent;
const DropEvent = payload.DropEvent;
const ClipboardEvent = payload.ClipboardEvent;
const SensorEvent = payload.SensorEvent;
const QuitEvent = payload.QuitEvent;
const UserEvent = payload.UserEvent;

/// An event, as SDL's `SDL_Event`: a union of every payload, 128 bytes,
/// SDL's layout exactly (the ABI check proves it). `type` says which
/// payload holds; `kind` reads it as a tagged union to switch on.
///
/// An event is plain data: copy it freely. Text it carries points into
/// memory SDL frees at the receiving thread's next event pump (the
/// payloads' doc comment says when).
pub const Event = extern union {
    /// The event's type, as SDL's `Uint32`; `getType` has it typed.
    type: u32,
    /// The fields every event has.
    common: CommonEvent,
    /// A display event.
    display: DisplayEvent,
    /// A window event.
    window: WindowEvent,
    /// A keyboard connected or disconnected.
    kdevice: KeyboardDeviceEvent,
    /// A key event.
    key: KeyboardEvent,
    /// An input method's composition.
    edit: TextEditingEvent,
    /// An input method's candidates.
    edit_candidates: TextEditingCandidatesEvent,
    /// Text typed.
    text: TextInputEvent,
    /// A mouse connected or disconnected.
    mdevice: MouseDeviceEvent,
    /// Mouse motion.
    motion: MouseMotionEvent,
    /// A mouse button.
    button: MouseButtonEvent,
    /// A mouse wheel.
    wheel: MouseWheelEvent,
    /// A joystick connected, disconnected or updated.
    jdevice: JoyDeviceEvent,
    /// A joystick axis.
    jaxis: JoyAxisEvent,
    /// A joystick trackball.
    jball: JoyBallEvent,
    /// A joystick hat.
    jhat: JoyHatEvent,
    /// A joystick button.
    jbutton: JoyButtonEvent,
    /// A joystick battery.
    jbattery: JoyBatteryEvent,
    /// A gamepad connected, disconnected, remapped or updated.
    gdevice: GamepadDeviceEvent,
    /// A gamepad axis.
    gaxis: GamepadAxisEvent,
    /// A gamepad button.
    gbutton: GamepadButtonEvent,
    /// A gamepad touchpad.
    gtouchpad: GamepadTouchpadEvent,
    /// A gamepad sensor.
    gsensor: GamepadSensorEvent,
    /// An audio device.
    adevice: AudioDeviceEvent,
    /// A camera.
    cdevice: CameraDeviceEvent,
    /// A sensor.
    sensor: SensorEvent,
    /// A request to quit.
    quit: QuitEvent,
    /// An event of the app's own.
    user: UserEvent,
    /// A finger on a touch device.
    tfinger: TouchFingerEvent,
    /// A pinch gesture.
    pinch: PinchFingerEvent,
    /// A pen's proximity.
    pproximity: PenProximityEvent,
    /// A pen touching the surface.
    ptouch: PenTouchEvent,
    /// A pen moving.
    pmotion: PenMotionEvent,
    /// A pen button.
    pbutton: PenButtonEvent,
    /// A pen axis.
    paxis: PenAxisEvent,
    /// A renderer event.
    render: RenderEvent,
    /// A drop.
    drop: DropEvent,
    /// A clipboard change.
    clipboard: ClipboardEvent,
    /// SDL's padding, which makes the union 128 bytes on every target.
    padding: [128]u8,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_Event;

    /// An event of all zero bytes, to fill in before pushing it.
    pub const zero: Event = .{ .padding = @splat(0) };

    /// The event SDL's pointer points at.
    pub fn fromRaw(raw: *const c.events.SDL_Event) *const Event {
        return mirror.cast(*const Event, raw);
    }

    /// SDL's pointer to the event.
    pub fn toRaw(self: *const Event) *const c.events.SDL_Event {
        return mirror.cast(*const c.events.SDL_Event, self);
    }

    /// The event's type.
    pub fn getType(self: *const Event) EventType {
        return payload.typeOf(self.type);
    }

    /// The event as a tagged union: a variant per type, holding a pointer
    /// to the payload in this event. Switch on it:
    ///
    ///     switch (event.kind()) {
    ///         .quit => return,
    ///         .key_down => |key| handleKey(key.scancode),
    ///         .user => |user| handleUser(user),
    ///         else => {},
    ///     }
    ///
    /// The app's own types are all `user`. A type this SDL does not name is
    /// `other`, with the fields every event has. It allocates nothing and
    /// calls nothing.
    pub fn kind(self: *const Event) Kind {
        const event_type = self.getType();
        return switch (event_type) {
            .user => .{ .user = &self.user },
            inline else => |known| @unionInit(Kind, @tagName(known), &@field(self, fieldFor(known))),
            _ => if (event_type.isUser()) .{ .user = &self.user } else .{ .other = &self.common },
        };
    }

    /// The recoverable state the event reports (`error.Recoverable`), or
    /// null for none.
    pub fn recoverable(self: *const Event) ?Recoverable {
        return Recoverable.fromEventType(@backingInt(self.getType()));
    }

    /// The window the event names, or null when it names none or the window
    /// is gone. This is a lookup: whoever created the window destroys it.
    /// Any thread may call it.
    pub fn getWindow(self: *const Event) ?*Window {
        return Window.fromRawOptional(c.events.SDL_GetWindowFromEvent(self.toRaw()));
    }

    /// A line describing the event, SDL's own wording for its log, in
    /// `buffer`, cut short to fit; empty for an empty buffer. Any thread
    /// may call it.
    pub fn describe(self: *const Event, buffer: []u8) [:0]const u8 {
        if (buffer.len == 0) return "";
        const len = aegis.int.cast(c_int, buffer.len) catch std.math.maxInt(c_int);
        const wanted = c.events.SDL_GetEventDescription(self.toRaw(), buffer.ptr, len);
        const written = aegis.int.cast(usize, wanted) catch 0;
        const end = @min(written, buffer.len - 1);
        buffer[end] = 0;
        return buffer[0..end :0];
    }
};

/// The `Event` field holding the payload of the type `known`.
fn fieldFor(comptime known: EventType) []const u8 {
    @setEvalBranchQuota(10_000);
    const Payload = @typeInfo(@FieldType(Kind, @tagName(known))).pointer.child;
    var found: ?[]const u8 = null;
    for (@typeInfo(Event).@"union".field_names, @typeInfo(Event).@"union".field_types) |name, Field| {
        if (Field == Payload) {
            if (found != null) @compileError("two fields of Event hold " ++ @typeName(Payload));
            found = name;
        }
    }
    return found orelse @compileError("no field of Event holds " ++ @typeName(Payload));
}

comptime {
    // Kind has a variant per type EventType names, of the same name, and
    // one more, `other`.
    const kinds = @typeInfo(Kind).@"union".field_names;
    const types = @typeInfo(EventType).@"enum".field_names;
    if (kinds.len != types.len + 1) @compileError("Kind needs one variant per EventType field, and other");
    for (types, kinds[0..types.len]) |t, k| {
        if (!std.mem.eql(u8, t, k)) @compileError("Kind." ++ k ++ " stands where EventType has " ++ t);
    }
}

/// An event as a tagged union, from `Event.kind`: one variant per type
/// SDL names, each a pointer to the payload SDL documents for it, in the
/// `Event` it came from.
pub const Kind = union(enum) {
    /// The user or the platform asked the app to quit: the last window closed,
    /// or a signal such as SIGINT.
    quit: *const QuitEvent,
    /// The platform is ending the app (iOS, Android). SDL sends it only to
    /// event watches, never to the queue.
    terminating: *const CommonEvent,
    /// The platform is low on memory: free what can be freed. Sent only to
    /// event watches.
    low_memory: *const CommonEvent,
    /// The app is about to go to the background. Sent only to event watches.
    will_enter_background: *const CommonEvent,
    /// The app went to the background, and may get no CPU time for a while.
    /// Sent only to event watches.
    did_enter_background: *const CommonEvent,
    /// The app is about to come to the foreground. Sent only to event watches.
    will_enter_foreground: *const CommonEvent,
    /// The app came to the foreground and is interactive. Sent only to event
    /// watches.
    did_enter_foreground: *const CommonEvent,
    /// The user's locale preferences changed.
    locale_changed: *const CommonEvent,
    /// The system's theme (light or dark) changed.
    system_theme_changed: *const CommonEvent,
    /// A display's orientation changed, to `data1`, a `SDL_DisplayOrientation`.
    display_orientation: *const DisplayEvent,
    /// A display was added.
    display_added: *const DisplayEvent,
    /// A display was removed: its ID fails every call from now on, and the
    /// modes SDL handed out for it are invalid. Recoverable.
    display_removed: *const DisplayEvent,
    /// A display changed position.
    display_moved: *const DisplayEvent,
    /// A display's desktop mode changed: modes read before are stale.
    /// Recoverable.
    display_desktop_mode_changed: *const DisplayEvent,
    /// A display's current mode changed: modes read before are stale.
    /// Recoverable.
    display_current_mode_changed: *const DisplayEvent,
    /// A display's content scale changed.
    display_content_scale_changed: *const DisplayEvent,
    /// A display's usable bounds changed.
    display_usable_bounds_changed: *const DisplayEvent,
    /// A window was shown.
    window_shown: *const WindowEvent,
    /// A window was hidden.
    window_hidden: *const WindowEvent,
    /// A window was exposed and should be drawn again; an event watch may draw
    /// it then and there. `data1` is 1 during a live resize.
    window_exposed: *const WindowEvent,
    /// A window moved, to (`data1`, `data2`).
    window_moved: *const WindowEvent,
    /// A window was resized, to `data1` by `data2`.
    window_resized: *const WindowEvent,
    /// A window's size in pixels changed, to `data1` by `data2`. Its surface,
    /// if it had one, is invalid: `Window.updateSurface` fails until
    /// `Window.getSurface` makes a new one. Recoverable.
    window_pixel_size_changed: *const WindowEvent,
    /// The pixel size of a Metal view on a window changed.
    window_metal_view_resized: *const WindowEvent,
    /// A window was minimized.
    window_minimized: *const WindowEvent,
    /// A window was maximized.
    window_maximized: *const WindowEvent,
    /// A window was restored to its normal size and position.
    window_restored: *const WindowEvent,
    /// A window gained the mouse focus.
    window_mouse_enter: *const WindowEvent,
    /// A window lost the mouse focus.
    window_mouse_leave: *const WindowEvent,
    /// A window gained the keyboard focus.
    window_focus_gained: *const WindowEvent,
    /// A window lost the keyboard focus.
    window_focus_lost: *const WindowEvent,
    /// The window manager asked for a window to close.
    window_close_requested: *const WindowEvent,
    /// A window's hit test returned something other than normal.
    window_hit_test: *const WindowEvent,
    /// The ICC profile of a window's display changed.
    window_iccprof_changed: *const WindowEvent,
    /// A window moved to display `data1`.
    window_display_changed: *const WindowEvent,
    /// A window's display scale changed.
    window_display_scale_changed: *const WindowEvent,
    /// A window's safe area changed.
    window_safe_area_changed: *const WindowEvent,
    /// A window is covered by others.
    window_occluded: *const WindowEvent,
    /// A window entered fullscreen.
    window_enter_fullscreen: *const WindowEvent,
    /// A window left fullscreen.
    window_leave_fullscreen: *const WindowEvent,
    /// A window is being or was destroyed, which SDL does to a window's
    /// children with their parent: a handle to it is invalid from now on.
    /// Recoverable.
    window_destroyed: *const WindowEvent,
    /// A window's HDR properties changed.
    window_hdr_state_changed: *const WindowEvent,
    /// A key was pressed.
    key_down: *const KeyboardEvent,
    /// A key was released.
    key_up: *const KeyboardEvent,
    /// An input method's composition changed.
    text_editing: *const TextEditingEvent,
    /// Text was typed.
    text_input: *const TextInputEvent,
    /// The keyboard layout changed, as when the user switches language; key
    /// names may differ now.
    keymap_changed: *const CommonEvent,
    /// A keyboard was connected.
    keyboard_added: *const KeyboardDeviceEvent,
    /// A keyboard was disconnected.
    keyboard_removed: *const KeyboardDeviceEvent,
    /// An input method's list of candidates changed.
    text_editing_candidates: *const TextEditingCandidatesEvent,
    /// The screen keyboard was shown.
    screen_keyboard_shown: *const CommonEvent,
    /// The screen keyboard was hidden.
    screen_keyboard_hidden: *const CommonEvent,
    /// The mouse moved.
    mouse_motion: *const MouseMotionEvent,
    /// A mouse button was pressed.
    mouse_button_down: *const MouseButtonEvent,
    /// A mouse button was released.
    mouse_button_up: *const MouseButtonEvent,
    /// A mouse wheel moved.
    mouse_wheel: *const MouseWheelEvent,
    /// A mouse was connected.
    mouse_added: *const MouseDeviceEvent,
    /// A mouse was disconnected.
    mouse_removed: *const MouseDeviceEvent,
    /// A joystick axis moved.
    joystick_axis_motion: *const JoyAxisEvent,
    /// A joystick trackball moved.
    joystick_ball_motion: *const JoyBallEvent,
    /// A joystick hat changed position.
    joystick_hat_motion: *const JoyHatEvent,
    /// A joystick button was pressed.
    joystick_button_down: *const JoyButtonEvent,
    /// A joystick button was released.
    joystick_button_up: *const JoyButtonEvent,
    /// A joystick was connected.
    joystick_added: *const JoyDeviceEvent,
    /// An open joystick was disconnected: calls on its handle return
    /// `error.Disconnected`. Recoverable.
    joystick_removed: *const JoyDeviceEvent,
    /// A joystick's battery level changed.
    joystick_battery_updated: *const JoyBatteryEvent,
    /// A joystick's update is complete.
    joystick_update_complete: *const JoyDeviceEvent,
    /// A gamepad axis moved.
    gamepad_axis_motion: *const GamepadAxisEvent,
    /// A gamepad button was pressed.
    gamepad_button_down: *const GamepadButtonEvent,
    /// A gamepad button was released.
    gamepad_button_up: *const GamepadButtonEvent,
    /// A gamepad was connected.
    gamepad_added: *const GamepadDeviceEvent,
    /// A gamepad was disconnected: calls on its handle return
    /// `error.Disconnected`. Recoverable.
    gamepad_removed: *const GamepadDeviceEvent,
    /// A gamepad's mapping changed.
    gamepad_remapped: *const GamepadDeviceEvent,
    /// A gamepad's touchpad was touched.
    gamepad_touchpad_down: *const GamepadTouchpadEvent,
    /// A finger moved on a gamepad's touchpad.
    gamepad_touchpad_motion: *const GamepadTouchpadEvent,
    /// A finger left a gamepad's touchpad.
    gamepad_touchpad_up: *const GamepadTouchpadEvent,
    /// A gamepad's sensor was read.
    gamepad_sensor_update: *const GamepadSensorEvent,
    /// A gamepad's update is complete.
    gamepad_update_complete: *const GamepadDeviceEvent,
    /// A gamepad's Steam handle changed.
    gamepad_steam_handle_updated: *const GamepadDeviceEvent,
    /// A finger touched a touch device.
    finger_down: *const TouchFingerEvent,
    /// A finger left a touch device.
    finger_up: *const TouchFingerEvent,
    /// A finger moved on a touch device.
    finger_motion: *const TouchFingerEvent,
    /// A touch was canceled, as when the platform takes it for a gesture of its
    /// own.
    finger_canceled: *const TouchFingerEvent,
    /// A pinch gesture started.
    pinch_begin: *const PinchFingerEvent,
    /// A pinch gesture changed.
    pinch_update: *const PinchFingerEvent,
    /// A pinch gesture ended.
    pinch_end: *const PinchFingerEvent,
    /// The clipboard changed.
    clipboard_update: *const ClipboardEvent,
    /// A file was dropped, or the platform asks the app to open one.
    drop_file: *const DropEvent,
    /// Text was dropped.
    drop_text: *const DropEvent,
    /// A set of drops begins.
    drop_begin: *const DropEvent,
    /// A set of drops is complete.
    drop_complete: *const DropEvent,
    /// Something being dragged moved over a window.
    drop_position: *const DropEvent,
    /// An audio device was connected.
    audio_device_added: *const AudioDeviceEvent,
    /// An audio device was removed: streams bound to it stop. Recoverable.
    audio_device_removed: *const AudioDeviceEvent,
    /// The system changed an audio device's format.
    audio_device_format_changed: *const AudioDeviceEvent,
    /// A sensor was read.
    sensor_update: *const SensorEvent,
    /// A pen came near enough for the device to read it.
    pen_proximity_in: *const PenProximityEvent,
    /// A pen went out of the device's reach.
    pen_proximity_out: *const PenProximityEvent,
    /// A pen touched the surface.
    pen_down: *const PenTouchEvent,
    /// A pen left the surface.
    pen_up: *const PenTouchEvent,
    /// A pen button was pressed.
    pen_button_down: *const PenButtonEvent,
    /// A pen button was released.
    pen_button_up: *const PenButtonEvent,
    /// A pen moved.
    pen_motion: *const PenMotionEvent,
    /// A pen axis (pressure, tilt, ...) changed.
    pen_axis: *const PenAxisEvent,
    /// A camera was connected.
    camera_device_added: *const CameraDeviceEvent,
    /// A camera was removed: an open camera on it stops producing frames.
    /// Recoverable.
    camera_device_removed: *const CameraDeviceEvent,
    /// The user allowed the app to use a camera.
    camera_device_approved: *const CameraDeviceEvent,
    /// The user refused the app a camera.
    camera_device_denied: *const CameraDeviceEvent,
    /// A renderer's render targets lost their contents and must be drawn again.
    /// Recoverable.
    render_targets_reset: *const RenderEvent,
    /// A renderer's device was reset: every texture must be created again.
    /// Recoverable.
    render_device_reset: *const RenderEvent,
    /// A renderer's device was lost for good: the renderer must be destroyed
    /// and created again. Recoverable.
    render_device_lost: *const RenderEvent,
    /// An event of the app's own: any type from `EventType.user` to
    /// `EventType.last`, registered or not.
    user: *const UserEvent,
    /// A type this SDL does not name: one a newer SDL sends, or one of
    /// SDL's private types. Only the fields every event has are known.
    other: *const CommonEvent,
};
