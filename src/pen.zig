//! Pens (`SDL_pen.h`): styluses on tablets and touch screens.
//!
//! Pen input arrives as events (`events.PenProximityEvent`,
//! `events.PenTouchEvent`, `events.PenMotionEvent`,
//! `events.PenButtonEvent`, `events.PenAxisEvent`), each naming its pen by
//! a `PenId`. SDL also makes pointer and touch events from pens, from the
//! IDs `pen_mouse_id` and `pen_touch_id`, as SDL's hints set.

const c = @import("c.zig");
const err = @import("error.zig");
const mouse = @import("mouse.zig");
const touch = @import("touch.zig");

const Error = err.Error;

/// A pen's ID, as SDL's `SDL_PenID`. It names one pen while SDL knows it;
/// SDL may give the same pen a new ID after it leaves proximity.
pub const PenId = enum(c.pen.SDL_PenID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.pen.SDL_PenID;

    /// The kind of pen: on the screen it draws on, or on a separate
    /// tablet. Fails for an ID SDL does not know. Any thread may call it.
    pub fn getDeviceType(self: PenId) Error!PenDeviceType {
        const kind = c.pen.SDL_GetPenDeviceType(@backingInt(self));
        if (kind == c.pen.SDL_PEN_DEVICE_TYPE_INVALID) return error.SdlFailed;
        return @fromBackingInt(kind);
    }
};

/// The mouse ID of the pointer events SDL makes from pens.
pub const pen_mouse_id: mouse.MouseId = @fromBackingInt(c.pen.SDL_PEN_MOUSEID);
/// The touch ID of the touch events SDL makes from pens.
pub const pen_touch_id: touch.TouchId = @fromBackingInt(c.pen.SDL_PEN_TOUCHID);

/// A pen's state, as SDL's `SDL_PenInputFlags`.
pub const PenInputFlags = packed struct(c.pen.SDL_PenInputFlags) {
    /// The pen touches the surface.
    down: bool = false,
    /// Button 1 is held.
    button_1: bool = false,
    /// Button 2 is held.
    button_2: bool = false,
    /// Button 3 is held.
    button_3: bool = false,
    /// Button 4 is held.
    button_4: bool = false,
    /// Button 5 is held.
    button_5: bool = false,
    reserved_6_29: u24 = 0,
    /// The eraser end is the one in use.
    eraser_tip: bool = false,
    /// The pen is near enough for the device to read it.
    in_proximity: bool = false,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.pen.SDL_PenInputFlags;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_PEN_INPUT_";
};

/// A pen's axes, as SDL's `SDL_PenAxis`: what an `events.PenAxisEvent`
/// reports changed. A newer SDL may report more, so the enum is open.
/// SDL's `SDL_PEN_AXIS_COUNT` counts them and names none: it is `count`
/// here, not a field.
pub const PenAxis = enum(c.pen.SDL_PenAxis) {
    /// How hard the pen presses, from 0 to 1.
    pressure = c.pen.SDL_PEN_AXIS_PRESSURE,
    /// The tilt left or right, from -90 to 90 degrees, positive to the
    /// right.
    xtilt = c.pen.SDL_PEN_AXIS_XTILT,
    /// The tilt up or down, from -90 to 90 degrees, positive towards the
    /// user.
    ytilt = c.pen.SDL_PEN_AXIS_YTILT,
    /// The distance to the surface, from 0 to 1.
    distance = c.pen.SDL_PEN_AXIS_DISTANCE,
    /// The rotation around the pen's own axis, from -180 to 180 degrees,
    /// clockwise.
    rotation = c.pen.SDL_PEN_AXIS_ROTATION,
    /// The position of a slider on the pen, from 0 to 1.
    slider = c.pen.SDL_PEN_AXIS_SLIDER,
    /// The pressure of a finger on the pen, from -1 to 1.
    tangential_pressure = c.pen.SDL_PEN_AXIS_TANGENTIAL_PRESSURE,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pen.SDL_PenAxis;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_PEN_AXIS_";
    /// SDL's constants with the prefix and no field here: a count, which
    /// names no axis.
    pub const raw_omitted = .{"SDL_PEN_AXIS_COUNT"};

    /// The number of axes SDL 3.4.22 names.
    pub const count: usize = c.pen.SDL_PEN_AXIS_COUNT;
};

/// The kind of a pen, as SDL's `SDL_PenDeviceType`. SDL's
/// `SDL_PEN_DEVICE_TYPE_INVALID` is the failure `PenId.getDeviceType`
/// returns as an error, not a kind, so it is no field.
pub const PenDeviceType = enum(c.pen.SDL_PenDeviceType) {
    /// The platform does not say.
    unknown = c.pen.SDL_PEN_DEVICE_TYPE_UNKNOWN,
    /// The pen draws on the screen it touches.
    direct = c.pen.SDL_PEN_DEVICE_TYPE_DIRECT,
    /// The pen draws on a separate tablet.
    indirect = c.pen.SDL_PEN_DEVICE_TYPE_INDIRECT,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.pen.SDL_PenDeviceType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_PEN_DEVICE_TYPE_";
    /// SDL's constants with the prefix and no field here: the failure
    /// value, which names no kind.
    pub const raw_omitted = .{"SDL_PEN_DEVICE_TYPE_INVALID"};
};
