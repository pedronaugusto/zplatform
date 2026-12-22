//! SDL_events.h, SDL 3.4.22.
//!
//! The strings and string lists some events carry (`SDL_TextEditingEvent`,
//! `SDL_TextEditingCandidatesEvent`, `SDL_TextInputEvent`, `SDL_DropEvent`,
//! `SDL_ClipboardEvent`) point into memory SDL owns. SDL_events.h states no
//! lifetime for them; SDL's migration guide (docs/README-migration.md) does:
//! "Event memory is now managed by SDL, so you should not free the data in
//! SDL_EVENT_DROP_FILE, and if you want to hold onto the text in
//! SDL_EVENT_TEXT_EDITING and SDL_EVENT_TEXT_INPUT events, you should make a
//! copy of it." What "hold onto" means is in SDL 3.4.22's source
//! (src/events/SDL_events.c), not its documentation: taking an event off the
//! queue hands its memory to the calling thread, which frees it at its next
//! event pump (`SDL_PumpEvents`, and so `SDL_PollEvent`, `SDL_WaitEvent` and
//! `SDL_WaitEventTimeout`) or when the thread exits.
const SDL_AudioDeviceID = @import("audio.zig").SDL_AudioDeviceID;
const SDL_CameraID = @import("camera.zig").SDL_CameraID;
const SDL_JoystickID = @import("joystick.zig").SDL_JoystickID;
const SDL_KeyboardID = @import("keyboard.zig").SDL_KeyboardID;
const SDL_Keycode = @import("keycode.zig").SDL_Keycode;
const SDL_Keymod = @import("keycode.zig").SDL_Keymod;
const SDL_MouseButtonFlags = @import("mouse.zig").SDL_MouseButtonFlags;
const SDL_MouseID = @import("mouse.zig").SDL_MouseID;
const SDL_MouseWheelDirection = @import("mouse.zig").SDL_MouseWheelDirection;
const SDL_PenAxis = @import("pen.zig").SDL_PenAxis;
const SDL_PenDeviceType = @import("pen.zig").SDL_PenDeviceType;
const SDL_PenID = @import("pen.zig").SDL_PenID;
const SDL_PenInputFlags = @import("pen.zig").SDL_PenInputFlags;
const SDL_PowerState = @import("power.zig").SDL_PowerState;
const SDL_Scancode = @import("scancode.zig").SDL_Scancode;
const SDL_SensorID = @import("sensor.zig").SDL_SensorID;
const SDL_FingerID = @import("touch.zig").SDL_FingerID;
const SDL_TouchID = @import("touch.zig").SDL_TouchID;
const SDL_DisplayID = @import("video.zig").SDL_DisplayID;
const SDL_Window = @import("video.zig").SDL_Window;
const SDL_WindowID = @import("video.zig").SDL_WindowID;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_EventType = CEnum;
pub const SDL_EVENT_FIRST: SDL_EventType = 0x0;

pub const SDL_EVENT_QUIT: SDL_EventType = 0x100;
pub const SDL_EVENT_TERMINATING: SDL_EventType = 0x101;
pub const SDL_EVENT_LOW_MEMORY: SDL_EventType = 0x102;
pub const SDL_EVENT_WILL_ENTER_BACKGROUND: SDL_EventType = 0x103;
pub const SDL_EVENT_DID_ENTER_BACKGROUND: SDL_EventType = 0x104;
pub const SDL_EVENT_WILL_ENTER_FOREGROUND: SDL_EventType = 0x105;
pub const SDL_EVENT_DID_ENTER_FOREGROUND: SDL_EventType = 0x106;
pub const SDL_EVENT_LOCALE_CHANGED: SDL_EventType = 0x107;
pub const SDL_EVENT_SYSTEM_THEME_CHANGED: SDL_EventType = 0x108;

pub const SDL_EVENT_DISPLAY_ORIENTATION: SDL_EventType = 0x151;
pub const SDL_EVENT_DISPLAY_ADDED: SDL_EventType = 0x152;
pub const SDL_EVENT_DISPLAY_REMOVED: SDL_EventType = 0x153;
pub const SDL_EVENT_DISPLAY_MOVED: SDL_EventType = 0x154;
pub const SDL_EVENT_DISPLAY_DESKTOP_MODE_CHANGED: SDL_EventType = 0x155;
pub const SDL_EVENT_DISPLAY_CURRENT_MODE_CHANGED: SDL_EventType = 0x156;
pub const SDL_EVENT_DISPLAY_CONTENT_SCALE_CHANGED: SDL_EventType = 0x157;
pub const SDL_EVENT_DISPLAY_USABLE_BOUNDS_CHANGED: SDL_EventType = 0x158;
pub const SDL_EVENT_DISPLAY_FIRST: SDL_EventType = 0x151;
pub const SDL_EVENT_DISPLAY_LAST: SDL_EventType = 0x158;

pub const SDL_EVENT_WINDOW_SHOWN: SDL_EventType = 0x202;
pub const SDL_EVENT_WINDOW_HIDDEN: SDL_EventType = 0x203;
pub const SDL_EVENT_WINDOW_EXPOSED: SDL_EventType = 0x204;
pub const SDL_EVENT_WINDOW_MOVED: SDL_EventType = 0x205;
pub const SDL_EVENT_WINDOW_RESIZED: SDL_EventType = 0x206;
pub const SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED: SDL_EventType = 0x207;
pub const SDL_EVENT_WINDOW_METAL_VIEW_RESIZED: SDL_EventType = 0x208;
pub const SDL_EVENT_WINDOW_MINIMIZED: SDL_EventType = 0x209;
pub const SDL_EVENT_WINDOW_MAXIMIZED: SDL_EventType = 0x20A;
pub const SDL_EVENT_WINDOW_RESTORED: SDL_EventType = 0x20B;
pub const SDL_EVENT_WINDOW_MOUSE_ENTER: SDL_EventType = 0x20C;
pub const SDL_EVENT_WINDOW_MOUSE_LEAVE: SDL_EventType = 0x20D;
pub const SDL_EVENT_WINDOW_FOCUS_GAINED: SDL_EventType = 0x20E;
pub const SDL_EVENT_WINDOW_FOCUS_LOST: SDL_EventType = 0x20F;
pub const SDL_EVENT_WINDOW_CLOSE_REQUESTED: SDL_EventType = 0x210;
pub const SDL_EVENT_WINDOW_HIT_TEST: SDL_EventType = 0x211;
pub const SDL_EVENT_WINDOW_ICCPROF_CHANGED: SDL_EventType = 0x212;
pub const SDL_EVENT_WINDOW_DISPLAY_CHANGED: SDL_EventType = 0x213;
pub const SDL_EVENT_WINDOW_DISPLAY_SCALE_CHANGED: SDL_EventType = 0x214;
pub const SDL_EVENT_WINDOW_SAFE_AREA_CHANGED: SDL_EventType = 0x215;
pub const SDL_EVENT_WINDOW_OCCLUDED: SDL_EventType = 0x216;
pub const SDL_EVENT_WINDOW_ENTER_FULLSCREEN: SDL_EventType = 0x217;
pub const SDL_EVENT_WINDOW_LEAVE_FULLSCREEN: SDL_EventType = 0x218;
pub const SDL_EVENT_WINDOW_DESTROYED: SDL_EventType = 0x219;
pub const SDL_EVENT_WINDOW_HDR_STATE_CHANGED: SDL_EventType = 0x21A;
pub const SDL_EVENT_WINDOW_FIRST: SDL_EventType = 0x202;
pub const SDL_EVENT_WINDOW_LAST: SDL_EventType = 0x21A;

pub const SDL_EVENT_KEY_DOWN: SDL_EventType = 0x300;
pub const SDL_EVENT_KEY_UP: SDL_EventType = 0x301;
pub const SDL_EVENT_TEXT_EDITING: SDL_EventType = 0x302;
pub const SDL_EVENT_TEXT_INPUT: SDL_EventType = 0x303;
pub const SDL_EVENT_KEYMAP_CHANGED: SDL_EventType = 0x304;
pub const SDL_EVENT_KEYBOARD_ADDED: SDL_EventType = 0x305;
pub const SDL_EVENT_KEYBOARD_REMOVED: SDL_EventType = 0x306;
pub const SDL_EVENT_TEXT_EDITING_CANDIDATES: SDL_EventType = 0x307;
pub const SDL_EVENT_SCREEN_KEYBOARD_SHOWN: SDL_EventType = 0x308;
pub const SDL_EVENT_SCREEN_KEYBOARD_HIDDEN: SDL_EventType = 0x309;

pub const SDL_EVENT_MOUSE_MOTION: SDL_EventType = 0x400;
pub const SDL_EVENT_MOUSE_BUTTON_DOWN: SDL_EventType = 0x401;
pub const SDL_EVENT_MOUSE_BUTTON_UP: SDL_EventType = 0x402;
pub const SDL_EVENT_MOUSE_WHEEL: SDL_EventType = 0x403;
pub const SDL_EVENT_MOUSE_ADDED: SDL_EventType = 0x404;
pub const SDL_EVENT_MOUSE_REMOVED: SDL_EventType = 0x405;

pub const SDL_EVENT_JOYSTICK_AXIS_MOTION: SDL_EventType = 0x600;
pub const SDL_EVENT_JOYSTICK_BALL_MOTION: SDL_EventType = 0x601;
pub const SDL_EVENT_JOYSTICK_HAT_MOTION: SDL_EventType = 0x602;
pub const SDL_EVENT_JOYSTICK_BUTTON_DOWN: SDL_EventType = 0x603;
pub const SDL_EVENT_JOYSTICK_BUTTON_UP: SDL_EventType = 0x604;
pub const SDL_EVENT_JOYSTICK_ADDED: SDL_EventType = 0x605;
pub const SDL_EVENT_JOYSTICK_REMOVED: SDL_EventType = 0x606;
pub const SDL_EVENT_JOYSTICK_BATTERY_UPDATED: SDL_EventType = 0x607;
pub const SDL_EVENT_JOYSTICK_UPDATE_COMPLETE: SDL_EventType = 0x608;
pub const SDL_EVENT_GAMEPAD_AXIS_MOTION: SDL_EventType = 0x650;
pub const SDL_EVENT_GAMEPAD_BUTTON_DOWN: SDL_EventType = 0x651;
pub const SDL_EVENT_GAMEPAD_BUTTON_UP: SDL_EventType = 0x652;
pub const SDL_EVENT_GAMEPAD_ADDED: SDL_EventType = 0x653;
pub const SDL_EVENT_GAMEPAD_REMOVED: SDL_EventType = 0x654;
pub const SDL_EVENT_GAMEPAD_REMAPPED: SDL_EventType = 0x655;
pub const SDL_EVENT_GAMEPAD_TOUCHPAD_DOWN: SDL_EventType = 0x656;
pub const SDL_EVENT_GAMEPAD_TOUCHPAD_MOTION: SDL_EventType = 0x657;
pub const SDL_EVENT_GAMEPAD_TOUCHPAD_UP: SDL_EventType = 0x658;
pub const SDL_EVENT_GAMEPAD_SENSOR_UPDATE: SDL_EventType = 0x659;
pub const SDL_EVENT_GAMEPAD_UPDATE_COMPLETE: SDL_EventType = 0x65A;
pub const SDL_EVENT_GAMEPAD_STEAM_HANDLE_UPDATED: SDL_EventType = 0x65B;

pub const SDL_EVENT_FINGER_DOWN: SDL_EventType = 0x700;
pub const SDL_EVENT_FINGER_UP: SDL_EventType = 0x701;
pub const SDL_EVENT_FINGER_MOTION: SDL_EventType = 0x702;
pub const SDL_EVENT_FINGER_CANCELED: SDL_EventType = 0x703;
pub const SDL_EVENT_PINCH_BEGIN: SDL_EventType = 0x710;
pub const SDL_EVENT_PINCH_UPDATE: SDL_EventType = 0x711;
pub const SDL_EVENT_PINCH_END: SDL_EventType = 0x712;

pub const SDL_EVENT_CLIPBOARD_UPDATE: SDL_EventType = 0x900;

pub const SDL_EVENT_DROP_FILE: SDL_EventType = 0x1000;
pub const SDL_EVENT_DROP_TEXT: SDL_EventType = 0x1001;
pub const SDL_EVENT_DROP_BEGIN: SDL_EventType = 0x1002;
pub const SDL_EVENT_DROP_COMPLETE: SDL_EventType = 0x1003;
pub const SDL_EVENT_DROP_POSITION: SDL_EventType = 0x1004;

pub const SDL_EVENT_AUDIO_DEVICE_ADDED: SDL_EventType = 0x1100;
pub const SDL_EVENT_AUDIO_DEVICE_REMOVED: SDL_EventType = 0x1101;
pub const SDL_EVENT_AUDIO_DEVICE_FORMAT_CHANGED: SDL_EventType = 0x1102;

pub const SDL_EVENT_SENSOR_UPDATE: SDL_EventType = 0x1200;

pub const SDL_EVENT_PEN_PROXIMITY_IN: SDL_EventType = 0x1300;
pub const SDL_EVENT_PEN_PROXIMITY_OUT: SDL_EventType = 0x1301;
pub const SDL_EVENT_PEN_DOWN: SDL_EventType = 0x1302;
pub const SDL_EVENT_PEN_UP: SDL_EventType = 0x1303;
pub const SDL_EVENT_PEN_BUTTON_DOWN: SDL_EventType = 0x1304;
pub const SDL_EVENT_PEN_BUTTON_UP: SDL_EventType = 0x1305;
pub const SDL_EVENT_PEN_MOTION: SDL_EventType = 0x1306;
pub const SDL_EVENT_PEN_AXIS: SDL_EventType = 0x1307;

pub const SDL_EVENT_CAMERA_DEVICE_ADDED: SDL_EventType = 0x1400;
pub const SDL_EVENT_CAMERA_DEVICE_REMOVED: SDL_EventType = 0x1401;
pub const SDL_EVENT_CAMERA_DEVICE_APPROVED: SDL_EventType = 0x1402;
pub const SDL_EVENT_CAMERA_DEVICE_DENIED: SDL_EventType = 0x1403;

pub const SDL_EVENT_RENDER_TARGETS_RESET: SDL_EventType = 0x2000;
pub const SDL_EVENT_RENDER_DEVICE_RESET: SDL_EventType = 0x2001;
pub const SDL_EVENT_RENDER_DEVICE_LOST: SDL_EventType = 0x2002;

pub const SDL_EVENT_PRIVATE0: SDL_EventType = 0x4000;
pub const SDL_EVENT_PRIVATE1: SDL_EventType = 0x4001;
pub const SDL_EVENT_PRIVATE2: SDL_EventType = 0x4002;
pub const SDL_EVENT_PRIVATE3: SDL_EventType = 0x4003;

pub const SDL_EVENT_POLL_SENTINEL: SDL_EventType = 0x7F00;

pub const SDL_EVENT_USER: SDL_EventType = 0x8000;
pub const SDL_EVENT_LAST: SDL_EventType = 0xFFFF;

pub const SDL_EVENT_ENUM_PADDING: SDL_EventType = 0x7FFFFFFF;

pub const SDL_CommonEvent = extern struct {
    type: u32,
    reserved: u32,
    timestamp: u64,
};

pub const SDL_DisplayEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    displayID: SDL_DisplayID,
    data1: i32,
    data2: i32,
};

pub const SDL_WindowEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    data1: i32,
    data2: i32,
};

pub const SDL_KeyboardDeviceEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_KeyboardID,
};

pub const SDL_KeyboardEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    which: SDL_KeyboardID,
    scancode: SDL_Scancode,
    key: SDL_Keycode,
    mod: SDL_Keymod,
    raw: u16,
    down: bool,
    repeat: bool,
};

pub const SDL_TextEditingEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    /// SDL's memory: copy it to keep it. It is freed at the next event pump
    /// on the thread that took the event (see this file's doc comment).
    text: ?[*:0]const u8,
    start: i32,
    length: i32,
};

pub const SDL_TextEditingCandidatesEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    /// `num_candidates` strings, or NULL if there are none. SDL's memory,
    /// the array and its strings alike: copy them to keep them. They are
    /// freed at the next event pump on the thread that took the event (see
    /// this file's doc comment).
    candidates: ?[*]const ?[*:0]const u8,
    num_candidates: i32,
    selected_candidate: i32,
    horizontal: bool,
    padding1: u8,
    padding2: u8,
    padding3: u8,
};

pub const SDL_TextInputEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    /// UTF-8. SDL's memory: copy it to keep it. It is freed at the next
    /// event pump on the thread that took the event (see this file's doc
    /// comment).
    text: ?[*:0]const u8,
};

pub const SDL_MouseDeviceEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_MouseID,
};

pub const SDL_MouseMotionEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    which: SDL_MouseID,
    state: SDL_MouseButtonFlags,
    x: f32,
    y: f32,
    xrel: f32,
    yrel: f32,
};

pub const SDL_MouseButtonEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    which: SDL_MouseID,
    button: u8,
    down: bool,
    clicks: u8,
    padding: u8,
    x: f32,
    y: f32,
};

pub const SDL_MouseWheelEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    which: SDL_MouseID,
    x: f32,
    y: f32,
    direction: SDL_MouseWheelDirection,
    mouse_x: f32,
    mouse_y: f32,
    integer_x: i32,
    integer_y: i32,
};

pub const SDL_JoyAxisEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_JoystickID,
    axis: u8,
    padding1: u8,
    padding2: u8,
    padding3: u8,
    value: i16,
    padding4: u16,
};

pub const SDL_JoyBallEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_JoystickID,
    ball: u8,
    padding1: u8,
    padding2: u8,
    padding3: u8,
    xrel: i16,
    yrel: i16,
};

pub const SDL_JoyHatEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_JoystickID,
    hat: u8,
    value: u8,
    padding1: u8,
    padding2: u8,
};

pub const SDL_JoyButtonEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_JoystickID,
    button: u8,
    down: bool,
    padding1: u8,
    padding2: u8,
};

pub const SDL_JoyDeviceEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_JoystickID,
};

pub const SDL_JoyBatteryEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_JoystickID,
    state: SDL_PowerState,
    percent: c_int,
};

pub const SDL_GamepadAxisEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_JoystickID,
    axis: u8,
    padding1: u8,
    padding2: u8,
    padding3: u8,
    value: i16,
    padding4: u16,
};

pub const SDL_GamepadButtonEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_JoystickID,
    button: u8,
    down: bool,
    padding1: u8,
    padding2: u8,
};

pub const SDL_GamepadDeviceEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_JoystickID,
};

pub const SDL_GamepadTouchpadEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_JoystickID,
    touchpad: i32,
    finger: i32,
    x: f32,
    y: f32,
    pressure: f32,
};

pub const SDL_GamepadSensorEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_JoystickID,
    sensor: i32,
    data: [3]f32,
    sensor_timestamp: u64,
};

pub const SDL_AudioDeviceEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_AudioDeviceID,
    recording: bool,
    padding1: u8,
    padding2: u8,
    padding3: u8,
};

pub const SDL_CameraDeviceEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_CameraID,
};

pub const SDL_RenderEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
};

pub const SDL_TouchFingerEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    touchID: SDL_TouchID,
    fingerID: SDL_FingerID,
    x: f32,
    y: f32,
    dx: f32,
    dy: f32,
    pressure: f32,
    windowID: SDL_WindowID,
};

pub const SDL_PinchFingerEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    scale: f32,
    windowID: SDL_WindowID,
};

pub const SDL_PenProximityEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    which: SDL_PenID,
    pen_state: SDL_PenInputFlags,
    device_type: SDL_PenDeviceType,
};

pub const SDL_PenMotionEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    which: SDL_PenID,
    pen_state: SDL_PenInputFlags,
    x: f32,
    y: f32,
    device_type: SDL_PenDeviceType,
};

pub const SDL_PenTouchEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    which: SDL_PenID,
    pen_state: SDL_PenInputFlags,
    x: f32,
    y: f32,
    eraser: bool,
    down: bool,
    device_type: SDL_PenDeviceType,
};

pub const SDL_PenButtonEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    which: SDL_PenID,
    pen_state: SDL_PenInputFlags,
    x: f32,
    y: f32,
    button: u8,
    down: bool,
    device_type: SDL_PenDeviceType,
};

pub const SDL_PenAxisEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    which: SDL_PenID,
    pen_state: SDL_PenInputFlags,
    x: f32,
    y: f32,
    axis: SDL_PenAxis,
    value: f32,
    device_type: SDL_PenDeviceType,
};

pub const SDL_DropEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    x: f32,
    y: f32,
    /// The app that sent the drop, or NULL. SDL's memory, as `data` is.
    source: ?[*:0]const u8,
    /// The text of SDL_EVENT_DROP_TEXT, the file name of SDL_EVENT_DROP_FILE,
    /// NULL otherwise. SDL's memory: do not free it, and copy it to keep it.
    /// It is freed at the next event pump on the thread that took the event
    /// (see this file's doc comment).
    data: ?[*:0]const u8,
};

pub const SDL_ClipboardEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    owner: bool,
    num_mime_types: i32,
    /// `num_mime_types` strings. SDL's memory, the array and its strings
    /// alike: copy them to keep them. They are freed at the next event pump
    /// on the thread that took the event (see this file's doc comment).
    mime_types: ?[*]?[*:0]const u8,
};

pub const SDL_SensorEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
    which: SDL_SensorID,
    data: [6]f32,
    sensor_timestamp: u64,
};

pub const SDL_QuitEvent = extern struct {
    type: SDL_EventType,
    reserved: u32,
    timestamp: u64,
};

pub const SDL_UserEvent = extern struct {
    type: u32,
    reserved: u32,
    timestamp: u64,
    windowID: SDL_WindowID,
    code: i32,
    data1: ?*anyopaque,
    data2: ?*anyopaque,
};

/// 128 bytes on every target, as `padding` makes it in C; the ABI check
/// compares the size on each target it compiles for.
pub const SDL_Event = extern union {
    type: u32,
    common: SDL_CommonEvent,
    display: SDL_DisplayEvent,
    window: SDL_WindowEvent,
    kdevice: SDL_KeyboardDeviceEvent,
    key: SDL_KeyboardEvent,
    edit: SDL_TextEditingEvent,
    edit_candidates: SDL_TextEditingCandidatesEvent,
    text: SDL_TextInputEvent,
    mdevice: SDL_MouseDeviceEvent,
    motion: SDL_MouseMotionEvent,
    button: SDL_MouseButtonEvent,
    wheel: SDL_MouseWheelEvent,
    jdevice: SDL_JoyDeviceEvent,
    jaxis: SDL_JoyAxisEvent,
    jball: SDL_JoyBallEvent,
    jhat: SDL_JoyHatEvent,
    jbutton: SDL_JoyButtonEvent,
    jbattery: SDL_JoyBatteryEvent,
    gdevice: SDL_GamepadDeviceEvent,
    gaxis: SDL_GamepadAxisEvent,
    gbutton: SDL_GamepadButtonEvent,
    gtouchpad: SDL_GamepadTouchpadEvent,
    gsensor: SDL_GamepadSensorEvent,
    adevice: SDL_AudioDeviceEvent,
    cdevice: SDL_CameraDeviceEvent,
    sensor: SDL_SensorEvent,
    quit: SDL_QuitEvent,
    user: SDL_UserEvent,
    tfinger: SDL_TouchFingerEvent,
    pinch: SDL_PinchFingerEvent,
    pproximity: SDL_PenProximityEvent,
    ptouch: SDL_PenTouchEvent,
    pmotion: SDL_PenMotionEvent,
    pbutton: SDL_PenButtonEvent,
    paxis: SDL_PenAxisEvent,
    render: SDL_RenderEvent,
    drop: SDL_DropEvent,
    clipboard: SDL_ClipboardEvent,
    padding: [128]u8,
};

pub extern fn SDL_PumpEvents() void;

pub const SDL_EventAction = CEnum;
pub const SDL_ADDEVENT: SDL_EventAction = 0;
pub const SDL_PEEKEVENT: SDL_EventAction = 1;
pub const SDL_GETEVENT: SDL_EventAction = 2;

pub extern fn SDL_PeepEvents(events: ?[*]SDL_Event, numevents: c_int, action: SDL_EventAction, minType: u32, maxType: u32) c_int;
pub extern fn SDL_HasEvent(@"type": u32) bool;
pub extern fn SDL_HasEvents(minType: u32, maxType: u32) bool;
pub extern fn SDL_FlushEvent(@"type": u32) void;
pub extern fn SDL_FlushEvents(minType: u32, maxType: u32) void;
pub extern fn SDL_PollEvent(event: ?*SDL_Event) bool;
pub extern fn SDL_WaitEvent(event: ?*SDL_Event) bool;
pub extern fn SDL_WaitEventTimeout(event: ?*SDL_Event, timeoutMS: i32) bool;
pub extern fn SDL_PushEvent(event: ?*SDL_Event) bool;

pub const SDL_EventFilter = ?*const fn (userdata: ?*anyopaque, event: ?*SDL_Event) callconv(.c) bool;

pub extern fn SDL_SetEventFilter(filter: SDL_EventFilter, userdata: ?*anyopaque) void;
pub extern fn SDL_GetEventFilter(filter: ?*SDL_EventFilter, userdata: ?*?*anyopaque) bool;
pub extern fn SDL_AddEventWatch(filter: SDL_EventFilter, userdata: ?*anyopaque) bool;
pub extern fn SDL_RemoveEventWatch(filter: SDL_EventFilter, userdata: ?*anyopaque) void;
pub extern fn SDL_FilterEvents(filter: SDL_EventFilter, userdata: ?*anyopaque) void;
pub extern fn SDL_SetEventEnabled(@"type": u32, enabled: bool) void;
pub extern fn SDL_EventEnabled(@"type": u32) bool;
pub extern fn SDL_RegisterEvents(numevents: c_int) u32;
pub extern fn SDL_GetWindowFromEvent(event: ?*const SDL_Event) ?*SDL_Window;
pub extern fn SDL_GetEventDescription(event: ?*const SDL_Event, buf: ?[*]u8, buflen: c_int) c_int;
