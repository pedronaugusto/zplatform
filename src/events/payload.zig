//! The events' payloads: one extern struct per SDL event struct, each
//! SDL's layout field for field (the ABI check proves it), with the IDs,
//! enums, flags and timestamps typed.
//!
//! Every payload starts with `type`, `reserved` and `timestamp`. The
//! timestamp is SDL's tick count, in nanoseconds, when the event was made
//! (`timer.Ticks`). SDL sets it when an event is pushed with none.
//!
//! The text some events carry (`TextEditingEvent`,
//! `TextEditingCandidatesEvent`, `TextInputEvent`, `DropEvent`,
//! `ClipboardEvent`) is SDL's: taking the event off the queue hands its
//! memory to the calling thread, which frees it at its next event pump
//! (`events.pumpEvents`, and so `pollEvent`, `pollEvents`, `waitEvent`
//! and `waitEventTimeout`) or when the thread exits. The accessors' slices
//! last that long; copy the text to keep it. An event an event watch or
//! the filter sees has not been taken yet: its text lasts while the call
//! runs. An event the app pushed carries the app's own pointers, which last
//! as long as the app keeps them.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("../c.zig");
const ownership = @import("../ownership.zig");
const timer = @import("../timer.zig");
const video = @import("../video.zig");
const keyboard = @import("../keyboard.zig");
const mouse = @import("../mouse.zig");
const touch = @import("../touch.zig");
const pen = @import("../pen.zig");
const joystick = @import("../joystick.zig");
const gamepad = @import("../gamepad.zig");
const sensor = @import("../sensor.zig");
const device = @import("device.zig");
const EventType = @import("event_type.zig").EventType;

const Ticks = timer.Ticks;
const WindowId = video.WindowId;
const DisplayId = video.DisplayId;

/// The fields every event starts with, as SDL's `SDL_CommonEvent`: the
/// payload of the events that carry nothing more (the app's lifecycle, a
/// keymap or locale change, the screen keyboard).
pub const CommonEvent = extern struct {
    /// The event's type, as SDL's `Uint32`, which holds the app's own types
    /// too; `getType` has it typed.
    type: u32,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_CommonEvent;

    /// The event's type.
    pub fn getType(self: *const CommonEvent) EventType {
        return typeOf(self.type);
    }
};

/// A display changed, as SDL's `SDL_DisplayEvent`.
pub const DisplayEvent = extern struct {
    /// One of the `display_*` types.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The display.
    displayID: DisplayId,
    /// The event's own datum: the new orientation, a
    /// `SDL_DisplayOrientation`, for `display_orientation`.
    data1: i32,
    /// The event's own datum.
    data2: i32,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_DisplayEvent;
};

/// A window changed, as SDL's `SDL_WindowEvent`.
pub const WindowEvent = extern struct {
    /// One of the `window_*` types.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window.
    windowID: WindowId,
    /// The event's own datum: the new x or width, the display's ID, as the
    /// type says.
    data1: i32,
    /// The event's own datum: the new y or height, as the type says.
    data2: i32,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_WindowEvent;
};

/// A keyboard was connected or disconnected, as SDL's
/// `SDL_KeyboardDeviceEvent`.
pub const KeyboardDeviceEvent = extern struct {
    /// `keyboard_added` or `keyboard_removed`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The keyboard.
    which: keyboard.KeyboardId,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_KeyboardDeviceEvent;
};

/// A key was pressed or released, as SDL's `SDL_KeyboardEvent`.
pub const KeyboardEvent = extern struct {
    /// `key_down` or `key_up`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window with the keyboard focus, if any.
    windowID: WindowId,
    /// The keyboard, or 0 when SDL cannot tell.
    which: keyboard.KeyboardId,
    /// The key's position.
    scancode: keyboard.Scancode,
    /// The key's symbol, by the current layout.
    key: keyboard.Keycode,
    /// The modifiers held.
    mod: keyboard.Keymod,
    /// The platform's own code for the key.
    raw: u16,
    /// Whether the key is down.
    down: bool,
    /// Whether this is the key repeating while held.
    repeat: bool,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_KeyboardEvent;
};

/// Where an input method's composition is selected, or its cursor, in
/// code points of the composition text, as SDL reports it.
pub const Selection = struct {
    /// The first code point selected, or the cursor's position.
    start: usize,
    /// How many code points are selected; 0 for a cursor alone.
    length: usize,
};

/// A range of bytes in an event's text: `text[start..end]`.
pub const TextRange = struct {
    /// The first byte.
    start: usize,
    /// One past the last byte.
    end: usize,
};

/// An input method's composition changed, as SDL's
/// `SDL_TextEditingEvent`. The composition replaces the one before it:
/// show it at the text cursor, and the selection in it, until a
/// `TextInputEvent` commits text or an empty composition clears it.
pub const TextEditingEvent = extern struct {
    /// `text_editing`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window with the keyboard focus, if any.
    windowID: WindowId,
    /// The composition, UTF-8; `getText` reads it.
    text: ?[*:0]const u8,
    /// The selection's first code point, or -1 for none; `getSelection`
    /// reads it.
    start: i32,
    /// The selection's length in code points, or -1 for none.
    length: i32,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_TextEditingEvent;

    /// The composition, UTF-8, empty when there is none. It lasts as the
    /// file's doc comment says.
    pub fn getText(self: *const TextEditingEvent) [:0]const u8 {
        return ownership.borrowed(self.text) orelse "";
    }

    /// The selection in the composition, or the cursor's position, in code
    /// points; null when the input method reports neither.
    pub fn getSelection(self: *const TextEditingEvent) ?Selection {
        const start = aegis.int.cast(usize, self.start) catch return null;
        const length = aegis.int.cast(usize, self.length) catch 0;
        return .{ .start = start, .length = length };
    }

    /// `getSelection` as bytes of `getText`, the range to highlight; empty
    /// at the cursor when nothing is selected. A position past the text, or
    /// inside text that is not UTF-8, ends at the text's end.
    pub fn getSelectionBytes(self: *const TextEditingEvent) ?TextRange {
        const selection = self.getSelection() orelse return null;
        const text = self.getText();
        const start = byteOffset(text, 0, selection.start);
        return .{ .start = start, .end = byteOffset(text, start, selection.length) };
    }
};

/// The byte offset `count` code points after byte `from` of `text`, at most
/// its end.
fn byteOffset(text: []const u8, from: usize, count: usize) usize {
    var at = from;
    var left = count;
    while (left > 0 and at < text.len) : (left -= 1) {
        const step = std.unicode.utf8ByteSequenceLength(text[at]) catch 1;
        at = @min(text.len, at + step);
    }
    return at;
}

/// A list of strings an event carries, read in place.
pub const Strings = struct {
    /// SDL's array.
    items: []const ?[*:0]const u8,

    /// How many strings there are.
    pub fn len(self: Strings) usize {
        return self.items.len;
    }

    /// String `index`, which must be below `len`. An entry SDL left null
    /// reads as "".
    pub fn at(self: Strings, index: usize) [:0]const u8 {
        return ownership.borrowed(self.items[index]) orelse "";
    }
};

/// The strings at `array`, `count` of them, as `Strings`.
fn strings(array: ?[*]const ?[*:0]const u8, count: i32) Strings {
    const list = array orelse return .{ .items = &.{} };
    const n = aegis.int.cast(usize, count) catch 0;
    return .{ .items = ownership.counted(?[*:0]const u8, list, n) };
}

/// An input method's candidates changed, as SDL's
/// `SDL_TextEditingCandidatesEvent`: the words it offers for the current
/// composition, for an app that draws the list itself (with
/// `SDL_HINT_IME_IMPLEMENTED_UI` naming "candidates"). An empty list hides
/// it.
pub const TextEditingCandidatesEvent = extern struct {
    /// `text_editing_candidates`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window with the keyboard focus, if any.
    windowID: WindowId,
    /// The candidates, `num_candidates` of them; `getCandidates` reads
    /// them.
    candidates: ?[*]const ?[*:0]const u8,
    /// How many candidates there are.
    num_candidates: i32,
    /// The index of the candidate selected, or -1 for none;
    /// `getSelected` reads it.
    selected_candidate: i32,
    /// Whether to lay the list out across rather than down.
    horizontal: bool,
    padding1: u8,
    padding2: u8,
    padding3: u8,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_TextEditingCandidatesEvent;

    /// The candidates, UTF-8, in SDL's order. They last as the file's doc
    /// comment says.
    pub fn getCandidates(self: *const TextEditingCandidatesEvent) Strings {
        return strings(self.candidates, self.num_candidates);
    }

    /// The index of the selected candidate, or null for none.
    pub fn getSelected(self: *const TextEditingCandidatesEvent) ?usize {
        const index = aegis.int.cast(usize, self.selected_candidate) catch return null;
        return if (index < self.getCandidates().len()) index else null;
    }
};

/// Text was typed, as SDL's `SDL_TextInputEvent`: the committed result of
/// key presses and of an input method's composition. SDL sends it only
/// while text input is on (`keyboard.startTextInput`).
pub const TextInputEvent = extern struct {
    /// `text_input`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window with the keyboard focus, if any.
    windowID: WindowId,
    /// The text, UTF-8; `getText` reads it.
    text: ?[*:0]const u8,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_TextInputEvent;

    /// The text, UTF-8. It lasts as the file's doc comment says.
    pub fn getText(self: *const TextInputEvent) [:0]const u8 {
        return ownership.borrowed(self.text) orelse "";
    }
};

/// A mouse was connected or disconnected, as SDL's
/// `SDL_MouseDeviceEvent`.
pub const MouseDeviceEvent = extern struct {
    /// `mouse_added` or `mouse_removed`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The mouse.
    which: mouse.MouseId,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_MouseDeviceEvent;
};

/// The mouse moved, as SDL's `SDL_MouseMotionEvent`.
pub const MouseMotionEvent = extern struct {
    /// `mouse_motion`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window with the mouse focus, if any.
    windowID: WindowId,
    /// The mouse, `touch.touch_mouse_id` or `pen.pen_mouse_id` for one
    /// SDL made from touch or pen input, or 0 when SDL cannot tell.
    which: mouse.MouseId,
    /// The buttons held.
    state: mouse.MouseButtonFlags,
    /// The position on x, in the window.
    x: f32,
    /// The position on y, in the window.
    y: f32,
    /// The motion on x.
    xrel: f32,
    /// The motion on y.
    yrel: f32,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_MouseMotionEvent;
};

/// A mouse button was pressed or released, as SDL's
/// `SDL_MouseButtonEvent`.
pub const MouseButtonEvent = extern struct {
    /// `mouse_button_down` or `mouse_button_up`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window with the mouse focus, if any.
    windowID: WindowId,
    /// The mouse, as `MouseMotionEvent.which` says.
    which: mouse.MouseId,
    /// The button's number; `getButton` has it typed.
    button: u8,
    /// Whether the button is down.
    down: bool,
    /// 1 for a single click, 2 for a double click, and so on.
    clicks: u8,
    padding: u8,
    /// The position on x, in the window.
    x: f32,
    /// The position on y, in the window.
    y: f32,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_MouseButtonEvent;

    /// The button.
    pub fn getButton(self: *const MouseButtonEvent) mouse.MouseButton {
        return @fromBackingInt(self.button);
    }
};

/// A mouse wheel moved, as SDL's `SDL_MouseWheelEvent`.
pub const MouseWheelEvent = extern struct {
    /// `mouse_wheel`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window with the mouse focus, if any.
    windowID: WindowId,
    /// The mouse, as `MouseMotionEvent.which` says.
    which: mouse.MouseId,
    /// The scroll across, positive to the right.
    x: f32,
    /// The scroll along, positive away from the user.
    y: f32,
    /// Whether the platform flips the amounts.
    direction: mouse.MouseWheelDirection,
    /// The pointer's position on x, in the window.
    mouse_x: f32,
    /// The pointer's position on y, in the window.
    mouse_y: f32,
    /// The scroll across in whole ticks, SDL's sum of the parts before.
    integer_x: i32,
    /// The scroll along in whole ticks, SDL's sum of the parts before.
    integer_y: i32,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_MouseWheelEvent;
};

/// A joystick axis moved, as SDL's `SDL_JoyAxisEvent`.
pub const JoyAxisEvent = extern struct {
    /// `joystick_axis_motion`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The joystick.
    which: joystick.JoystickId,
    /// The axis's index.
    axis: u8,
    padding1: u8,
    padding2: u8,
    padding3: u8,
    /// The axis's value, from -32768 to 32767.
    value: i16,
    padding4: u16,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_JoyAxisEvent;
};

/// A joystick trackball moved, as SDL's `SDL_JoyBallEvent`.
pub const JoyBallEvent = extern struct {
    /// `joystick_ball_motion`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The joystick.
    which: joystick.JoystickId,
    /// The trackball's index.
    ball: u8,
    padding1: u8,
    padding2: u8,
    padding3: u8,
    /// The motion on x.
    xrel: i16,
    /// The motion on y.
    yrel: i16,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_JoyBallEvent;
};

/// A joystick hat changed position, as SDL's `SDL_JoyHatEvent`.
pub const JoyHatEvent = extern struct {
    /// `joystick_hat_motion`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The joystick.
    which: joystick.JoystickId,
    /// The hat's index.
    hat: u8,
    /// The hat's position.
    value: joystick.Hat,
    padding1: u8,
    padding2: u8,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_JoyHatEvent;
};

/// A joystick button was pressed or released, as SDL's
/// `SDL_JoyButtonEvent`.
pub const JoyButtonEvent = extern struct {
    /// `joystick_button_down` or `joystick_button_up`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The joystick.
    which: joystick.JoystickId,
    /// The button's index.
    button: u8,
    /// Whether the button is down.
    down: bool,
    padding1: u8,
    padding2: u8,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_JoyButtonEvent;
};

/// A joystick was connected, disconnected or updated, as SDL's
/// `SDL_JoyDeviceEvent`.
pub const JoyDeviceEvent = extern struct {
    /// `joystick_added`, `joystick_removed` or `joystick_update_complete`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The joystick.
    which: joystick.JoystickId,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_JoyDeviceEvent;
};

/// A joystick's battery changed, as SDL's `SDL_JoyBatteryEvent`.
pub const JoyBatteryEvent = extern struct {
    /// `joystick_battery_updated`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The joystick.
    which: joystick.JoystickId,
    /// The battery's state.
    state: joystick.PowerState,
    /// The charge left, from 0 to 100, or -1 when unknown.
    percent: c_int,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_JoyBatteryEvent;
};

/// A gamepad axis moved, as SDL's `SDL_GamepadAxisEvent`.
pub const GamepadAxisEvent = extern struct {
    /// `gamepad_axis_motion`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The gamepad's joystick.
    which: joystick.JoystickId,
    /// The axis, as SDL's `Uint8`; `getAxis` has it typed.
    axis: u8,
    padding1: u8,
    padding2: u8,
    padding3: u8,
    /// The axis's value, from -32768 to 32767 (0 to 32767 for a trigger).
    value: i16,
    padding4: u16,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_GamepadAxisEvent;

    /// The axis, or null for a value `gamepad.GamepadAxis` does not name
    /// (an event the app pushed may hold one).
    pub fn getAxis(self: *const GamepadAxisEvent) ?gamepad.GamepadAxis {
        return std.enums.fromInt(gamepad.GamepadAxis, self.axis);
    }
};

/// A gamepad button was pressed or released, as SDL's
/// `SDL_GamepadButtonEvent`.
pub const GamepadButtonEvent = extern struct {
    /// `gamepad_button_down` or `gamepad_button_up`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The gamepad's joystick.
    which: joystick.JoystickId,
    /// The button, as SDL's `Uint8`; `getButton` has it typed.
    button: u8,
    /// Whether the button is down.
    down: bool,
    padding1: u8,
    padding2: u8,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_GamepadButtonEvent;

    /// The button, or null for a value `gamepad.GamepadButton` does not
    /// name (an event the app pushed may hold one).
    pub fn getButton(self: *const GamepadButtonEvent) ?gamepad.GamepadButton {
        return std.enums.fromInt(gamepad.GamepadButton, self.button);
    }
};

/// A gamepad was connected, disconnected, remapped or updated, as SDL's
/// `SDL_GamepadDeviceEvent`.
pub const GamepadDeviceEvent = extern struct {
    /// `gamepad_added`, `gamepad_removed`, `gamepad_remapped`,
    /// `gamepad_update_complete` or `gamepad_steam_handle_updated`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The gamepad's joystick.
    which: joystick.JoystickId,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_GamepadDeviceEvent;
};

/// A finger on a gamepad's touchpad, as SDL's `SDL_GamepadTouchpadEvent`.
pub const GamepadTouchpadEvent = extern struct {
    /// `gamepad_touchpad_down`, `gamepad_touchpad_motion` or
    /// `gamepad_touchpad_up`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The gamepad's joystick.
    which: joystick.JoystickId,
    /// The touchpad's index.
    touchpad: i32,
    /// The finger's index.
    finger: i32,
    /// The position on x, from 0 at the left to 1 at the right.
    x: f32,
    /// The position on y, from 0 at the top to 1 at the bottom.
    y: f32,
    /// How hard the finger presses, from 0 to 1.
    pressure: f32,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_GamepadTouchpadEvent;
};

/// A gamepad's sensor was read, as SDL's `SDL_GamepadSensorEvent`.
pub const GamepadSensorEvent = extern struct {
    /// `gamepad_sensor_update`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The gamepad's joystick.
    which: joystick.JoystickId,
    /// The kind of sensor.
    sensor: sensor.SensorType,
    /// The reading, up to three values.
    data: [3]f32,
    /// When the sensor took the reading, in nanoseconds on its own clock,
    /// or 0.
    sensor_timestamp: u64,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_GamepadSensorEvent;
};

/// An audio device was connected, removed or changed, as SDL's
/// `SDL_AudioDeviceEvent`.
pub const AudioDeviceEvent = extern struct {
    /// `audio_device_added`, `audio_device_removed` or
    /// `audio_device_format_changed`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The device.
    which: device.AudioDeviceId,
    /// Whether it records rather than plays.
    recording: bool,
    padding1: u8,
    padding2: u8,
    padding3: u8,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_AudioDeviceEvent;
};

/// A camera was connected, removed, approved or denied, as SDL's
/// `SDL_CameraDeviceEvent`.
pub const CameraDeviceEvent = extern struct {
    /// One of the `camera_device_*` types.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The camera.
    which: device.CameraId,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_CameraDeviceEvent;
};

/// A renderer lost state, as SDL's `SDL_RenderEvent`.
pub const RenderEvent = extern struct {
    /// One of the `render_*` types.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The renderer's window.
    windowID: WindowId,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_RenderEvent;
};

/// A finger on a touch device, as SDL's `SDL_TouchFingerEvent`.
pub const TouchFingerEvent = extern struct {
    /// One of the `finger_*` types.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The touch device.
    touchID: touch.TouchId,
    /// The finger, for as long as it touches.
    fingerID: touch.FingerId,
    /// The position on x, from 0 to 1 across the window (a touch screen)
    /// or the device (a trackpad).
    x: f32,
    /// The position on y, from 0 to 1 down the window or the device.
    y: f32,
    /// The motion on x, from -1 to 1.
    dx: f32,
    /// The motion on y, from -1 to 1.
    dy: f32,
    /// How hard the finger presses, from 0 to 1.
    pressure: f32,
    /// The window under the finger, if any.
    windowID: WindowId,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_TouchFingerEvent;
};

/// A pinch gesture, as SDL's `SDL_PinchFingerEvent`.
pub const PinchFingerEvent = extern struct {
    /// `pinch_begin`, `pinch_update` or `pinch_end`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The scale since the last event: below 1 pinches in, above 1 spreads
    /// out.
    scale: f32,
    /// The window under the gesture, if any.
    windowID: WindowId,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_PinchFingerEvent;
};

/// A pen came into or left the device's reach, as SDL's
/// `SDL_PenProximityEvent`.
pub const PenProximityEvent = extern struct {
    /// `pen_proximity_in` or `pen_proximity_out`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window with the pen focus, if any.
    windowID: WindowId,
    /// The pen.
    which: pen.PenId,
    /// The pen's state.
    pen_state: pen.PenInputFlags,
    /// The kind of pen.
    device_type: pen.PenDeviceType,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_PenProximityEvent;
};

/// A pen moved, as SDL's `SDL_PenMotionEvent`.
pub const PenMotionEvent = extern struct {
    /// `pen_motion`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window with the pen focus, if any.
    windowID: WindowId,
    /// The pen.
    which: pen.PenId,
    /// The pen's state.
    pen_state: pen.PenInputFlags,
    /// The position on x, in the window.
    x: f32,
    /// The position on y, in the window.
    y: f32,
    /// The kind of pen.
    device_type: pen.PenDeviceType,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_PenMotionEvent;
};

/// A pen touched or left the surface, as SDL's `SDL_PenTouchEvent`.
pub const PenTouchEvent = extern struct {
    /// `pen_down` or `pen_up`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window with the pen focus, if any.
    windowID: WindowId,
    /// The pen.
    which: pen.PenId,
    /// The pen's state.
    pen_state: pen.PenInputFlags,
    /// The position on x, in the window.
    x: f32,
    /// The position on y, in the window.
    y: f32,
    /// Whether the eraser end touched.
    eraser: bool,
    /// Whether the pen is down.
    down: bool,
    /// The kind of pen.
    device_type: pen.PenDeviceType,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_PenTouchEvent;
};

/// A pen button was pressed or released, as SDL's `SDL_PenButtonEvent`.
pub const PenButtonEvent = extern struct {
    /// `pen_button_down` or `pen_button_up`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window with the pen focus, if any.
    windowID: WindowId,
    /// The pen.
    which: pen.PenId,
    /// The pen's state.
    pen_state: pen.PenInputFlags,
    /// The position on x, in the window.
    x: f32,
    /// The position on y, in the window.
    y: f32,
    /// The button's number, from 1.
    button: u8,
    /// Whether the button is down.
    down: bool,
    /// The kind of pen.
    device_type: pen.PenDeviceType,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_PenButtonEvent;
};

/// A pen axis changed, as SDL's `SDL_PenAxisEvent`.
pub const PenAxisEvent = extern struct {
    /// `pen_axis`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window with the pen focus, if any.
    windowID: WindowId,
    /// The pen.
    which: pen.PenId,
    /// The pen's state.
    pen_state: pen.PenInputFlags,
    /// The position on x, in the window.
    x: f32,
    /// The position on y, in the window.
    y: f32,
    /// The axis that changed.
    axis: pen.PenAxis,
    /// Its new value, in the axis's range (`pen.PenAxis` says it).
    value: f32,
    /// The kind of pen.
    device_type: pen.PenDeviceType,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_PenAxisEvent;
};

/// Something was dropped on a window, or is being dragged over it, as
/// SDL's `SDL_DropEvent`.
pub const DropEvent = extern struct {
    /// One of the `drop_*` types.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The window, or 0 for a drop on no window.
    windowID: WindowId,
    /// The position on x, in the window.
    x: f32,
    /// The position on y, in the window.
    y: f32,
    /// The app the drop came from, or null; `getSource` reads it.
    source: ?[*:0]const u8,
    /// The file name or the text; `getData` reads it.
    data: ?[*:0]const u8,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_DropEvent;

    /// The file's name for `drop_file`, the text for `drop_text`, null for
    /// the rest. It lasts as the file's doc comment says.
    pub fn getData(self: *const DropEvent) ?[:0]const u8 {
        return ownership.borrowed(self.data);
    }

    /// The app the drop came from, where the platform says. It lasts as
    /// `getData`'s result does.
    pub fn getSource(self: *const DropEvent) ?[:0]const u8 {
        return ownership.borrowed(self.source);
    }
};

/// The clipboard changed, as SDL's `SDL_ClipboardEvent`.
pub const ClipboardEvent = extern struct {
    /// `clipboard_update`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// Whether the app itself set the clipboard.
    owner: bool,
    /// How many mime types the clipboard offers.
    num_mime_types: i32,
    /// The mime types; `getMimeTypes` reads them.
    mime_types: ?[*]?[*:0]const u8,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_ClipboardEvent;

    /// The mime types the clipboard offers now. They last as the file's
    /// doc comment says.
    pub fn getMimeTypes(self: *const ClipboardEvent) Strings {
        return strings(self.mime_types, self.num_mime_types);
    }
};

/// A sensor was read, as SDL's `SDL_SensorEvent`.
pub const SensorEvent = extern struct {
    /// `sensor_update`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// The sensor.
    which: sensor.SensorId,
    /// The reading, up to six values, as the sensor's type says.
    data: [6]f32,
    /// When the sensor took the reading, in nanoseconds on its own clock,
    /// or 0.
    sensor_timestamp: u64,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_SensorEvent;
};

/// The app was asked to quit, as SDL's `SDL_QuitEvent`.
pub const QuitEvent = extern struct {
    /// `quit`.
    type: EventType,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_QuitEvent;
};

/// An event of the app's own, as SDL's `SDL_UserEvent`. SDL reads none of
/// its fields but the type and the timestamp: the meaning of the rest is
/// the app's.
pub const UserEvent = extern struct {
    /// A type from `events.registerEvents`, as SDL's `Uint32`; `getType`
    /// has it typed.
    type: u32,
    reserved: u32,
    /// When the event was made.
    timestamp: Ticks,
    /// A window, or 0.
    windowID: WindowId,
    /// The app's own code.
    code: i32,
    /// The app's own pointer.
    data1: ?*anyopaque,
    /// The app's own pointer.
    data2: ?*anyopaque,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.events.SDL_UserEvent;

    /// The event's type.
    pub fn getType(self: *const UserEvent) EventType {
        return typeOf(self.type);
    }
};

/// SDL's `Uint32` event type as an `EventType`. Every target zplatform
/// builds for has a 32-bit `unsigned int`, which the coercion requires.
pub fn typeOf(raw: u32) EventType {
    return @fromBackingInt(@as(c.events.SDL_EventType, raw));
}
