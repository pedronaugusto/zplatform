//! SDL's event types, typed.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("../c.zig");
const c_enum = @import("../c/enum.zig");

/// An event's type, as SDL's `SDL_EventType`. The fields are the types
/// SDL 3.4.22 names. The app's own types, from `events.registerEvents`,
/// are values from `user` to `last` that no field names, and a newer SDL
/// may send types this one does not name, so the enum is open.
///
/// SDL's constants that mark a range rather than name a type are
/// declarations here, not fields: `first`, `last`, `display_first`,
/// `display_last`, `window_first` and `window_last`. SDL's
/// `SDL_EVENT_PRIVATE0` to `SDL_EVENT_PRIVATE3` are reserved for platform
/// code SDL does not ship, and `SDL_EVENT_POLL_SENTINEL` never leaves SDL
/// (`SDL_PollEvent` takes it off the queue itself); neither is a field.
/// `SDL_EVENT_ENUM_PADDING` only sizes SDL's C enum.
pub const EventType = enum(c.events.SDL_EventType) {
    /// The user or the platform asked the app to quit: the last window closed,
    /// or a signal such as SIGINT.
    quit = c.events.SDL_EVENT_QUIT,
    /// The platform is ending the app (iOS, Android). SDL sends it only to
    /// event watches, never to the queue.
    terminating = c.events.SDL_EVENT_TERMINATING,
    /// The platform is low on memory: free what can be freed. Sent only to
    /// event watches.
    low_memory = c.events.SDL_EVENT_LOW_MEMORY,
    /// The app is about to go to the background. Sent only to event watches.
    will_enter_background = c.events.SDL_EVENT_WILL_ENTER_BACKGROUND,
    /// The app went to the background, and may get no CPU time for a while.
    /// Sent only to event watches.
    did_enter_background = c.events.SDL_EVENT_DID_ENTER_BACKGROUND,
    /// The app is about to come to the foreground. Sent only to event watches.
    will_enter_foreground = c.events.SDL_EVENT_WILL_ENTER_FOREGROUND,
    /// The app came to the foreground and is interactive. Sent only to event
    /// watches.
    did_enter_foreground = c.events.SDL_EVENT_DID_ENTER_FOREGROUND,
    /// The user's locale preferences changed.
    locale_changed = c.events.SDL_EVENT_LOCALE_CHANGED,
    /// The system's theme (light or dark) changed.
    system_theme_changed = c.events.SDL_EVENT_SYSTEM_THEME_CHANGED,
    /// A display's orientation changed, to `data1`, a `SDL_DisplayOrientation`.
    display_orientation = c.events.SDL_EVENT_DISPLAY_ORIENTATION,
    /// A display was added.
    display_added = c.events.SDL_EVENT_DISPLAY_ADDED,
    /// A display was removed: its ID fails every call from now on, and the
    /// modes SDL handed out for it are invalid. Recoverable.
    display_removed = c.events.SDL_EVENT_DISPLAY_REMOVED,
    /// A display changed position.
    display_moved = c.events.SDL_EVENT_DISPLAY_MOVED,
    /// A display's desktop mode changed: modes read before are stale.
    /// Recoverable.
    display_desktop_mode_changed = c.events.SDL_EVENT_DISPLAY_DESKTOP_MODE_CHANGED,
    /// A display's current mode changed: modes read before are stale.
    /// Recoverable.
    display_current_mode_changed = c.events.SDL_EVENT_DISPLAY_CURRENT_MODE_CHANGED,
    /// A display's content scale changed.
    display_content_scale_changed = c.events.SDL_EVENT_DISPLAY_CONTENT_SCALE_CHANGED,
    /// A display's usable bounds changed.
    display_usable_bounds_changed = c.events.SDL_EVENT_DISPLAY_USABLE_BOUNDS_CHANGED,
    /// A window was shown.
    window_shown = c.events.SDL_EVENT_WINDOW_SHOWN,
    /// A window was hidden.
    window_hidden = c.events.SDL_EVENT_WINDOW_HIDDEN,
    /// A window was exposed and should be drawn again; an event watch may draw
    /// it then and there. `data1` is 1 during a live resize.
    window_exposed = c.events.SDL_EVENT_WINDOW_EXPOSED,
    /// A window moved, to (`data1`, `data2`).
    window_moved = c.events.SDL_EVENT_WINDOW_MOVED,
    /// A window was resized, to `data1` by `data2`.
    window_resized = c.events.SDL_EVENT_WINDOW_RESIZED,
    /// A window's size in pixels changed, to `data1` by `data2`. Its surface,
    /// if it had one, is invalid: `Window.updateSurface` fails until
    /// `Window.getSurface` makes a new one. Recoverable.
    window_pixel_size_changed = c.events.SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED,
    /// The pixel size of a Metal view on a window changed.
    window_metal_view_resized = c.events.SDL_EVENT_WINDOW_METAL_VIEW_RESIZED,
    /// A window was minimized.
    window_minimized = c.events.SDL_EVENT_WINDOW_MINIMIZED,
    /// A window was maximized.
    window_maximized = c.events.SDL_EVENT_WINDOW_MAXIMIZED,
    /// A window was restored to its normal size and position.
    window_restored = c.events.SDL_EVENT_WINDOW_RESTORED,
    /// A window gained the mouse focus.
    window_mouse_enter = c.events.SDL_EVENT_WINDOW_MOUSE_ENTER,
    /// A window lost the mouse focus.
    window_mouse_leave = c.events.SDL_EVENT_WINDOW_MOUSE_LEAVE,
    /// A window gained the keyboard focus.
    window_focus_gained = c.events.SDL_EVENT_WINDOW_FOCUS_GAINED,
    /// A window lost the keyboard focus.
    window_focus_lost = c.events.SDL_EVENT_WINDOW_FOCUS_LOST,
    /// The window manager asked for a window to close.
    window_close_requested = c.events.SDL_EVENT_WINDOW_CLOSE_REQUESTED,
    /// A window's hit test returned something other than normal.
    window_hit_test = c.events.SDL_EVENT_WINDOW_HIT_TEST,
    /// The ICC profile of a window's display changed.
    window_iccprof_changed = c.events.SDL_EVENT_WINDOW_ICCPROF_CHANGED,
    /// A window moved to display `data1`.
    window_display_changed = c.events.SDL_EVENT_WINDOW_DISPLAY_CHANGED,
    /// A window's display scale changed.
    window_display_scale_changed = c.events.SDL_EVENT_WINDOW_DISPLAY_SCALE_CHANGED,
    /// A window's safe area changed.
    window_safe_area_changed = c.events.SDL_EVENT_WINDOW_SAFE_AREA_CHANGED,
    /// A window is covered by others.
    window_occluded = c.events.SDL_EVENT_WINDOW_OCCLUDED,
    /// A window entered fullscreen.
    window_enter_fullscreen = c.events.SDL_EVENT_WINDOW_ENTER_FULLSCREEN,
    /// A window left fullscreen.
    window_leave_fullscreen = c.events.SDL_EVENT_WINDOW_LEAVE_FULLSCREEN,
    /// A window is being or was destroyed, which SDL does to a window's
    /// children with their parent: a handle to it is invalid from now on.
    /// Recoverable.
    window_destroyed = c.events.SDL_EVENT_WINDOW_DESTROYED,
    /// A window's HDR properties changed.
    window_hdr_state_changed = c.events.SDL_EVENT_WINDOW_HDR_STATE_CHANGED,
    /// A key was pressed.
    key_down = c.events.SDL_EVENT_KEY_DOWN,
    /// A key was released.
    key_up = c.events.SDL_EVENT_KEY_UP,
    /// An input method's composition changed.
    text_editing = c.events.SDL_EVENT_TEXT_EDITING,
    /// Text was typed.
    text_input = c.events.SDL_EVENT_TEXT_INPUT,
    /// The keyboard layout changed, as when the user switches language; key
    /// names may differ now.
    keymap_changed = c.events.SDL_EVENT_KEYMAP_CHANGED,
    /// A keyboard was connected.
    keyboard_added = c.events.SDL_EVENT_KEYBOARD_ADDED,
    /// A keyboard was disconnected.
    keyboard_removed = c.events.SDL_EVENT_KEYBOARD_REMOVED,
    /// An input method's list of candidates changed.
    text_editing_candidates = c.events.SDL_EVENT_TEXT_EDITING_CANDIDATES,
    /// The screen keyboard was shown.
    screen_keyboard_shown = c.events.SDL_EVENT_SCREEN_KEYBOARD_SHOWN,
    /// The screen keyboard was hidden.
    screen_keyboard_hidden = c.events.SDL_EVENT_SCREEN_KEYBOARD_HIDDEN,
    /// The mouse moved.
    mouse_motion = c.events.SDL_EVENT_MOUSE_MOTION,
    /// A mouse button was pressed.
    mouse_button_down = c.events.SDL_EVENT_MOUSE_BUTTON_DOWN,
    /// A mouse button was released.
    mouse_button_up = c.events.SDL_EVENT_MOUSE_BUTTON_UP,
    /// A mouse wheel moved.
    mouse_wheel = c.events.SDL_EVENT_MOUSE_WHEEL,
    /// A mouse was connected.
    mouse_added = c.events.SDL_EVENT_MOUSE_ADDED,
    /// A mouse was disconnected.
    mouse_removed = c.events.SDL_EVENT_MOUSE_REMOVED,
    /// A joystick axis moved.
    joystick_axis_motion = c.events.SDL_EVENT_JOYSTICK_AXIS_MOTION,
    /// A joystick trackball moved.
    joystick_ball_motion = c.events.SDL_EVENT_JOYSTICK_BALL_MOTION,
    /// A joystick hat changed position.
    joystick_hat_motion = c.events.SDL_EVENT_JOYSTICK_HAT_MOTION,
    /// A joystick button was pressed.
    joystick_button_down = c.events.SDL_EVENT_JOYSTICK_BUTTON_DOWN,
    /// A joystick button was released.
    joystick_button_up = c.events.SDL_EVENT_JOYSTICK_BUTTON_UP,
    /// A joystick was connected.
    joystick_added = c.events.SDL_EVENT_JOYSTICK_ADDED,
    /// An open joystick was disconnected: calls on its handle return
    /// `error.Disconnected`. Recoverable.
    joystick_removed = c.events.SDL_EVENT_JOYSTICK_REMOVED,
    /// A joystick's battery level changed.
    joystick_battery_updated = c.events.SDL_EVENT_JOYSTICK_BATTERY_UPDATED,
    /// A joystick's update is complete.
    joystick_update_complete = c.events.SDL_EVENT_JOYSTICK_UPDATE_COMPLETE,
    /// A gamepad axis moved.
    gamepad_axis_motion = c.events.SDL_EVENT_GAMEPAD_AXIS_MOTION,
    /// A gamepad button was pressed.
    gamepad_button_down = c.events.SDL_EVENT_GAMEPAD_BUTTON_DOWN,
    /// A gamepad button was released.
    gamepad_button_up = c.events.SDL_EVENT_GAMEPAD_BUTTON_UP,
    /// A gamepad was connected.
    gamepad_added = c.events.SDL_EVENT_GAMEPAD_ADDED,
    /// A gamepad was disconnected: calls on its handle return
    /// `error.Disconnected`. Recoverable.
    gamepad_removed = c.events.SDL_EVENT_GAMEPAD_REMOVED,
    /// A gamepad's mapping changed.
    gamepad_remapped = c.events.SDL_EVENT_GAMEPAD_REMAPPED,
    /// A gamepad's touchpad was touched.
    gamepad_touchpad_down = c.events.SDL_EVENT_GAMEPAD_TOUCHPAD_DOWN,
    /// A finger moved on a gamepad's touchpad.
    gamepad_touchpad_motion = c.events.SDL_EVENT_GAMEPAD_TOUCHPAD_MOTION,
    /// A finger left a gamepad's touchpad.
    gamepad_touchpad_up = c.events.SDL_EVENT_GAMEPAD_TOUCHPAD_UP,
    /// A gamepad's sensor was read.
    gamepad_sensor_update = c.events.SDL_EVENT_GAMEPAD_SENSOR_UPDATE,
    /// A gamepad's update is complete.
    gamepad_update_complete = c.events.SDL_EVENT_GAMEPAD_UPDATE_COMPLETE,
    /// A gamepad's Steam handle changed.
    gamepad_steam_handle_updated = c.events.SDL_EVENT_GAMEPAD_STEAM_HANDLE_UPDATED,
    /// A finger touched a touch device.
    finger_down = c.events.SDL_EVENT_FINGER_DOWN,
    /// A finger left a touch device.
    finger_up = c.events.SDL_EVENT_FINGER_UP,
    /// A finger moved on a touch device.
    finger_motion = c.events.SDL_EVENT_FINGER_MOTION,
    /// A touch was canceled, as when the platform takes it for a gesture of its
    /// own.
    finger_canceled = c.events.SDL_EVENT_FINGER_CANCELED,
    /// A pinch gesture started.
    pinch_begin = c.events.SDL_EVENT_PINCH_BEGIN,
    /// A pinch gesture changed.
    pinch_update = c.events.SDL_EVENT_PINCH_UPDATE,
    /// A pinch gesture ended.
    pinch_end = c.events.SDL_EVENT_PINCH_END,
    /// The clipboard changed.
    clipboard_update = c.events.SDL_EVENT_CLIPBOARD_UPDATE,
    /// A file was dropped, or the platform asks the app to open one.
    drop_file = c.events.SDL_EVENT_DROP_FILE,
    /// Text was dropped.
    drop_text = c.events.SDL_EVENT_DROP_TEXT,
    /// A set of drops begins.
    drop_begin = c.events.SDL_EVENT_DROP_BEGIN,
    /// A set of drops is complete.
    drop_complete = c.events.SDL_EVENT_DROP_COMPLETE,
    /// Something being dragged moved over a window.
    drop_position = c.events.SDL_EVENT_DROP_POSITION,
    /// An audio device was connected.
    audio_device_added = c.events.SDL_EVENT_AUDIO_DEVICE_ADDED,
    /// An audio device was removed: streams bound to it stop. Recoverable.
    audio_device_removed = c.events.SDL_EVENT_AUDIO_DEVICE_REMOVED,
    /// The system changed an audio device's format.
    audio_device_format_changed = c.events.SDL_EVENT_AUDIO_DEVICE_FORMAT_CHANGED,
    /// A sensor was read.
    sensor_update = c.events.SDL_EVENT_SENSOR_UPDATE,
    /// A pen came near enough for the device to read it.
    pen_proximity_in = c.events.SDL_EVENT_PEN_PROXIMITY_IN,
    /// A pen went out of the device's reach.
    pen_proximity_out = c.events.SDL_EVENT_PEN_PROXIMITY_OUT,
    /// A pen touched the surface.
    pen_down = c.events.SDL_EVENT_PEN_DOWN,
    /// A pen left the surface.
    pen_up = c.events.SDL_EVENT_PEN_UP,
    /// A pen button was pressed.
    pen_button_down = c.events.SDL_EVENT_PEN_BUTTON_DOWN,
    /// A pen button was released.
    pen_button_up = c.events.SDL_EVENT_PEN_BUTTON_UP,
    /// A pen moved.
    pen_motion = c.events.SDL_EVENT_PEN_MOTION,
    /// A pen axis (pressure, tilt, ...) changed.
    pen_axis = c.events.SDL_EVENT_PEN_AXIS,
    /// A camera was connected.
    camera_device_added = c.events.SDL_EVENT_CAMERA_DEVICE_ADDED,
    /// A camera was removed: an open camera on it stops producing frames.
    /// Recoverable.
    camera_device_removed = c.events.SDL_EVENT_CAMERA_DEVICE_REMOVED,
    /// The user allowed the app to use a camera.
    camera_device_approved = c.events.SDL_EVENT_CAMERA_DEVICE_APPROVED,
    /// The user refused the app a camera.
    camera_device_denied = c.events.SDL_EVENT_CAMERA_DEVICE_DENIED,
    /// A renderer's render targets lost their contents and must be drawn again.
    /// Recoverable.
    render_targets_reset = c.events.SDL_EVENT_RENDER_TARGETS_RESET,
    /// A renderer's device was reset: every texture must be created again.
    /// Recoverable.
    render_device_reset = c.events.SDL_EVENT_RENDER_DEVICE_RESET,
    /// A renderer's device was lost for good: the renderer must be destroyed
    /// and created again. Recoverable.
    render_device_lost = c.events.SDL_EVENT_RENDER_DEVICE_LOST,
    /// The first of the app's own event types. `Kind.user` covers every type
    /// from it to `last`, the ranges `events.registerEvents` hands out.
    user = c.events.SDL_EVENT_USER,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.events.SDL_EventType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_EVENT_";
    /// SDL's constants with the prefix and no field here: range markers,
    /// types reserved for SDL's own use, and the C enum's padding, as the
    /// type's doc comment says.
    pub const raw_omitted = .{
        "SDL_EVENT_FIRST",         "SDL_EVENT_DISPLAY_FIRST", "SDL_EVENT_DISPLAY_LAST",
        "SDL_EVENT_WINDOW_FIRST",  "SDL_EVENT_WINDOW_LAST",   "SDL_EVENT_PRIVATE0",
        "SDL_EVENT_PRIVATE1",      "SDL_EVENT_PRIVATE2",      "SDL_EVENT_PRIVATE3",
        "SDL_EVENT_POLL_SENTINEL", "SDL_EVENT_LAST",          "SDL_EVENT_ENUM_PADDING",
    };

    /// The lowest event type: no event has it.
    pub const first: EventType = @fromBackingInt(c.events.SDL_EVENT_FIRST);
    /// The highest event type, the last the app may register.
    pub const last: EventType = @fromBackingInt(c.events.SDL_EVENT_LAST);
    /// The first display event type.
    pub const display_first: EventType = @fromBackingInt(c.events.SDL_EVENT_DISPLAY_FIRST);
    /// The last display event type.
    pub const display_last: EventType = @fromBackingInt(c.events.SDL_EVENT_DISPLAY_LAST);
    /// The first window event type.
    pub const window_first: EventType = @fromBackingInt(c.events.SDL_EVENT_WINDOW_FIRST);
    /// The last window event type.
    pub const window_last: EventType = @fromBackingInt(c.events.SDL_EVENT_WINDOW_LAST);

    /// The type as the `Uint32` an event's `type` field and SDL's queue
    /// functions hold: `event.common.type = kind.toRaw()`. `Event.getType`
    /// goes the other way.
    pub fn toRaw(self: EventType) u32 {
        return c_enum.unsigned(@backingInt(self));
    }

    /// Whether this is one of the app's own types, from `user` to `last`.
    pub fn isUser(self: EventType) bool {
        const raw = @backingInt(self);
        return raw >= c.events.SDL_EVENT_USER and raw <= c.events.SDL_EVENT_LAST;
    }
};

/// A range of event types, from `first` to `last`, both included: what the
/// queue functions of `events` match.
pub const Range = struct {
    /// The lowest type in the range.
    first: EventType,
    /// The highest type in the range.
    last: EventType,

    /// Every event type.
    pub const all: Range = .{ .first = .first, .last = .last };
    /// The display events.
    pub const display: Range = .{ .first = .display_first, .last = .display_last };
    /// The window events.
    pub const window: Range = .{ .first = .window_first, .last = .window_last };
    /// The app's own events, registered or not.
    pub const user: Range = .{ .first = .user, .last = .last };

    /// The range of `event_type` alone.
    pub fn only(event_type: EventType) Range {
        return .{ .first = event_type, .last = event_type };
    }

    /// The type `index` places after `first`, which must be in the range:
    /// a type of a block `events.registerEvents` handed out.
    pub fn at(self: Range, index: u32) EventType {
        const raw = std.math.add(u32, self.first.toRaw(), index) catch std.math.maxInt(u32);
        aegis.assert.invariant(raw <= self.last.toRaw(), "zplatform.events: an event type past the end of its range");
        return @fromBackingInt(c_enum.fromUnsigned(raw));
    }

    /// Whether `event_type` is in the range.
    pub fn contains(self: Range, event_type: EventType) bool {
        const raw = @backingInt(event_type);
        return raw >= @backingInt(self.first) and raw <= @backingInt(self.last);
    }
};
