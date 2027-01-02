//! Gamepads (`SDL_gamepad.h`): joysticks SDL has a mapping for, read as a
//! console controller's named sticks, triggers and buttons, with their
//! touchpads, sensors, rumble and LEDs.
//!
//! Gamepads start with `zplatform.init(.{ .gamepad = true })`, which starts
//! joysticks too and loads SDL's mappings. A gamepad is named by its
//! joystick's `joystick.Id`: `getGamepads` lists them, `isGamepad`
//! tells one apart, `open` gives a `*Gamepad`, and `close` ends it. The
//! queries by ID are functions here that take the ID, since the ID is the
//! joystick's.
//!
//! Each frame, update and read:
//!
//!     gamepad.update(); // or events.pump(), which updates
//!     const x = pad.getAxis(.leftx);
//!     const jump = pad.getButton(.south);
//!
//! Reading an axis or a button of an open gamepad allocates nothing (a
//! test pins it). Every call takes SDL's joystick lock, so any thread may
//! call any function; `joystick.lock` holds it across several.
//!
//! A gamepad unplugged under an open handle is a state an engine recovers
//! from: SDL sends `SDL_EVENT_GAMEPAD_REMOVED`
//! (`error.Recoverable.gamepad_removed`), `Gamepad.connected` turns false,
//! and each call SDL fails on the handle from then on returns
//! `error.Disconnected` in place of `error.SdlFailed`. The handle stays
//! valid until it is closed; its reads return the gamepad at rest.
//!
//! A mapping is SDL's text that names a joystick's inputs as a gamepad's:
//! `GUID,name,a:b0,b:b1,leftx:a0,...`. SDL starts with its own database;
//! `addMapping` and its siblings add to it, and the environment variable
//! and hint `SDL_HINT_GAMECONTROLLERCONFIG` too. A mapping string is
//! untrusted input SDL parses.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const err = @import("error.zig");
const guid = @import("guid.zig");
const iostream = @import("iostream.zig");
const joystick = @import("joystick.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const properties = @import("properties.zig");
const span = @import("span.zig");
const target = @import("target.zig");

const Error = err.Error;
const DeviceError = joystick.DeviceError;
const Guid = guid.Guid;
const IoError = iostream.IoError;
const IoStream = iostream.IoStream;
const Joystick = joystick.Joystick;
const JoystickId = joystick.Id;
const ProductId = joystick.ProductId;
const VendorId = joystick.VendorId;
const Properties = properties.Properties;
const SensorType = @import("sensor.zig").Type;

/// The kind of a gamepad, as SDL's `SDL_GamepadType`. SDL's
/// `SDL_GAMEPAD_TYPE_COUNT` counts the kinds and names none.
pub const Type = enum(c.gamepad.SDL_GamepadType) {
    /// Not known.
    unknown = c.gamepad.SDL_GAMEPAD_TYPE_UNKNOWN,
    /// A gamepad SDL knows no more of.
    standard = c.gamepad.SDL_GAMEPAD_TYPE_STANDARD,
    /// An Xbox 360 controller.
    xbox360 = c.gamepad.SDL_GAMEPAD_TYPE_XBOX360,
    /// An Xbox One controller.
    xboxone = c.gamepad.SDL_GAMEPAD_TYPE_XBOXONE,
    /// A PlayStation 3 controller.
    ps3 = c.gamepad.SDL_GAMEPAD_TYPE_PS3,
    /// A PlayStation 4 controller.
    ps4 = c.gamepad.SDL_GAMEPAD_TYPE_PS4,
    /// A PlayStation 5 controller.
    ps5 = c.gamepad.SDL_GAMEPAD_TYPE_PS5,
    /// A Nintendo Switch Pro controller.
    nintendo_switch_pro = c.gamepad.SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_PRO,
    /// A Nintendo Switch left Joy-Con, alone.
    nintendo_switch_joycon_left = c.gamepad.SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_JOYCON_LEFT,
    /// A Nintendo Switch right Joy-Con, alone.
    nintendo_switch_joycon_right = c.gamepad.SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_JOYCON_RIGHT,
    /// A pair of Nintendo Switch Joy-Cons, as one gamepad.
    nintendo_switch_joycon_pair = c.gamepad.SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_JOYCON_PAIR,
    /// A Nintendo GameCube controller.
    gamecube = c.gamepad.SDL_GAMEPAD_TYPE_GAMECUBE,
    /// A Steam controller.
    steam = c.gamepad.SDL_GAMEPAD_TYPE_STEAM,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gamepad.SDL_GamepadType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GAMEPAD_TYPE_";
    /// SDL's constants with the prefix and no field here: a count, which
    /// names no kind.
    pub const raw_omitted = .{"SDL_GAMEPAD_TYPE_COUNT"};

    /// The kind `text` names, as a mapping's `type:` field spells it
    /// ("xbox360", "ps5"), in any case; `unknown` for none. Any thread may
    /// call it.
    pub fn fromString(text: [:0]const u8) Type {
        return typeOf(c.gamepad.SDL_GetGamepadTypeFromString(text));
    }

    /// The kind's name, as a mapping spells it, or null for `unknown`. The
    /// string is SDL's and lives as long as the program. Any thread may
    /// call it.
    pub fn getString(self: Type) ?[:0]const u8 {
        return ownership.borrowed(c.gamepad.SDL_GetGamepadStringForType(@backingInt(self)));
    }

    /// The label a gamepad of this kind has on `button`. Any thread may
    /// call it.
    pub fn getButtonLabel(self: Type, button: Button) ButtonLabel {
        return labelOf(c.gamepad.SDL_GetGamepadButtonLabelForType(@backingInt(self), @backingInt(button)));
    }
};

/// A gamepad's button, as SDL's `SDL_GamepadButton`. The face buttons are
/// named by where they sit (`south` is Xbox's A and PlayStation's cross);
/// `getButtonLabel` reads what is printed on one. SDL's
/// `SDL_GAMEPAD_BUTTON_INVALID` is its value for no button, which a
/// wrapper reports as null, and `SDL_GAMEPAD_BUTTON_COUNT` counts the
/// buttons: it is `count` here.
pub const Button = enum(c.gamepad.SDL_GamepadButton) {
    /// The bottom face button (Xbox A, PlayStation cross).
    south = c.gamepad.SDL_GAMEPAD_BUTTON_SOUTH,
    /// The right face button (Xbox B, PlayStation circle).
    east = c.gamepad.SDL_GAMEPAD_BUTTON_EAST,
    /// The left face button (Xbox X, PlayStation square).
    west = c.gamepad.SDL_GAMEPAD_BUTTON_WEST,
    /// The top face button (Xbox Y, PlayStation triangle).
    north = c.gamepad.SDL_GAMEPAD_BUTTON_NORTH,
    /// Back, view or select.
    back = c.gamepad.SDL_GAMEPAD_BUTTON_BACK,
    /// The guide or home button.
    guide = c.gamepad.SDL_GAMEPAD_BUTTON_GUIDE,
    /// Start, menu or options.
    start = c.gamepad.SDL_GAMEPAD_BUTTON_START,
    /// The left stick, pressed.
    left_stick = c.gamepad.SDL_GAMEPAD_BUTTON_LEFT_STICK,
    /// The right stick, pressed.
    right_stick = c.gamepad.SDL_GAMEPAD_BUTTON_RIGHT_STICK,
    /// The left shoulder button.
    left_shoulder = c.gamepad.SDL_GAMEPAD_BUTTON_LEFT_SHOULDER,
    /// The right shoulder button.
    right_shoulder = c.gamepad.SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER,
    /// The pad, up.
    dpad_up = c.gamepad.SDL_GAMEPAD_BUTTON_DPAD_UP,
    /// The pad, down.
    dpad_down = c.gamepad.SDL_GAMEPAD_BUTTON_DPAD_DOWN,
    /// The pad, left.
    dpad_left = c.gamepad.SDL_GAMEPAD_BUTTON_DPAD_LEFT,
    /// The pad, right.
    dpad_right = c.gamepad.SDL_GAMEPAD_BUTTON_DPAD_RIGHT,
    /// An extra button: Xbox Series share, PS5 microphone, Switch Pro
    /// capture, and others.
    misc1 = c.gamepad.SDL_GAMEPAD_BUTTON_MISC1,
    /// The upper or primary right paddle (Xbox Elite P1).
    right_paddle1 = c.gamepad.SDL_GAMEPAD_BUTTON_RIGHT_PADDLE1,
    /// The upper or primary left paddle (Xbox Elite P3).
    left_paddle1 = c.gamepad.SDL_GAMEPAD_BUTTON_LEFT_PADDLE1,
    /// The lower or secondary right paddle (Xbox Elite P2).
    right_paddle2 = c.gamepad.SDL_GAMEPAD_BUTTON_RIGHT_PADDLE2,
    /// The lower or secondary left paddle (Xbox Elite P4).
    left_paddle2 = c.gamepad.SDL_GAMEPAD_BUTTON_LEFT_PADDLE2,
    /// The touchpad, pressed (PS4, PS5).
    touchpad = c.gamepad.SDL_GAMEPAD_BUTTON_TOUCHPAD,
    /// An extra button.
    misc2 = c.gamepad.SDL_GAMEPAD_BUTTON_MISC2,
    /// An extra button.
    misc3 = c.gamepad.SDL_GAMEPAD_BUTTON_MISC3,
    /// An extra button.
    misc4 = c.gamepad.SDL_GAMEPAD_BUTTON_MISC4,
    /// An extra button.
    misc5 = c.gamepad.SDL_GAMEPAD_BUTTON_MISC5,
    /// An extra button.
    misc6 = c.gamepad.SDL_GAMEPAD_BUTTON_MISC6,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gamepad.SDL_GamepadButton;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GAMEPAD_BUTTON_";
    /// SDL's constants with the prefix and no field here: the value for no
    /// button, and a count.
    pub const raw_omitted = .{ "SDL_GAMEPAD_BUTTON_INVALID", "SDL_GAMEPAD_BUTTON_COUNT" };

    /// The number of gamepad buttons.
    pub const count: usize = c.gamepad.SDL_GAMEPAD_BUTTON_COUNT;

    /// The button `text` names, as a mapping spells it ("a", "dpup",
    /// "leftshoulder"), or null for none. Any thread may call it.
    pub fn fromString(text: [:0]const u8) ?Button {
        return std.enums.fromInt(Button, c.gamepad.SDL_GetGamepadButtonFromString(text));
    }

    /// The button's name, as a mapping spells it. The string is SDL's and
    /// lives as long as the program. Any thread may call it.
    pub fn getString(self: Button) ?[:0]const u8 {
        return ownership.borrowed(c.gamepad.SDL_GetGamepadStringForButton(@backingInt(self)));
    }
};

/// What is printed on a gamepad's face button, as SDL's
/// `SDL_GamepadButtonLabel`.
pub const ButtonLabel = enum(c.gamepad.SDL_GamepadButtonLabel) {
    /// Not known, or not a face button.
    unknown = c.gamepad.SDL_GAMEPAD_BUTTON_LABEL_UNKNOWN,
    /// A.
    a = c.gamepad.SDL_GAMEPAD_BUTTON_LABEL_A,
    /// B.
    b = c.gamepad.SDL_GAMEPAD_BUTTON_LABEL_B,
    /// X.
    x = c.gamepad.SDL_GAMEPAD_BUTTON_LABEL_X,
    /// Y.
    y = c.gamepad.SDL_GAMEPAD_BUTTON_LABEL_Y,
    /// A cross.
    cross = c.gamepad.SDL_GAMEPAD_BUTTON_LABEL_CROSS,
    /// A circle.
    circle = c.gamepad.SDL_GAMEPAD_BUTTON_LABEL_CIRCLE,
    /// A square.
    square = c.gamepad.SDL_GAMEPAD_BUTTON_LABEL_SQUARE,
    /// A triangle.
    triangle = c.gamepad.SDL_GAMEPAD_BUTTON_LABEL_TRIANGLE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gamepad.SDL_GamepadButtonLabel;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GAMEPAD_BUTTON_LABEL_";
};

/// A gamepad's axis, as SDL's `SDL_GamepadAxis`. A stick reads from
/// `joystick.axis_min` to `joystick.axis_max`, negative to the left and
/// up; a trigger from 0 (released) to `joystick.axis_max`. SDL's
/// `SDL_GAMEPAD_AXIS_INVALID` is its value for no axis, which a wrapper
/// reports as null, and `SDL_GAMEPAD_AXIS_COUNT` counts the axes: it is
/// `count` here.
pub const Axis = enum(c.gamepad.SDL_GamepadAxis) {
    /// The left stick, across.
    leftx = c.gamepad.SDL_GAMEPAD_AXIS_LEFTX,
    /// The left stick, down.
    lefty = c.gamepad.SDL_GAMEPAD_AXIS_LEFTY,
    /// The right stick, across.
    rightx = c.gamepad.SDL_GAMEPAD_AXIS_RIGHTX,
    /// The right stick, down.
    righty = c.gamepad.SDL_GAMEPAD_AXIS_RIGHTY,
    /// The left trigger.
    left_trigger = c.gamepad.SDL_GAMEPAD_AXIS_LEFT_TRIGGER,
    /// The right trigger.
    right_trigger = c.gamepad.SDL_GAMEPAD_AXIS_RIGHT_TRIGGER,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gamepad.SDL_GamepadAxis;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GAMEPAD_AXIS_";
    /// SDL's constants with the prefix and no field here: the value for no
    /// axis, and a count.
    pub const raw_omitted = .{ "SDL_GAMEPAD_AXIS_INVALID", "SDL_GAMEPAD_AXIS_COUNT" };

    /// The number of gamepad axes.
    pub const count: usize = c.gamepad.SDL_GAMEPAD_AXIS_COUNT;

    /// The axis `text` names, as a mapping spells it ("leftx",
    /// "lefttrigger"), or null for none. Any thread may call it.
    pub fn fromString(text: [:0]const u8) ?Axis {
        return std.enums.fromInt(Axis, c.gamepad.SDL_GetGamepadAxisFromString(text));
    }

    /// The axis's name, as a mapping spells it. The string is SDL's and
    /// lives as long as the program. Any thread may call it.
    pub fn getString(self: Axis) ?[:0]const u8 {
        return ownership.borrowed(c.gamepad.SDL_GetGamepadStringForAxis(@backingInt(self)));
    }
};

/// What a side of a mapping's binding is, as SDL's
/// `SDL_GamepadBindingType`.
pub const BindingType = enum(c.gamepad.SDL_GamepadBindingType) {
    /// Nothing.
    none = c.gamepad.SDL_GAMEPAD_BINDTYPE_NONE,
    /// A button.
    button = c.gamepad.SDL_GAMEPAD_BINDTYPE_BUTTON,
    /// An axis, or a range of one.
    axis = c.gamepad.SDL_GAMEPAD_BINDTYPE_AXIS,
    /// A hat's direction.
    hat = c.gamepad.SDL_GAMEPAD_BINDTYPE_HAT,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.gamepad.SDL_GamepadBindingType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GAMEPAD_BINDTYPE_";
};

/// One binding of a gamepad's mapping, as SDL's `SDL_GamepadBinding`: the
/// joystick input on one side and the gamepad output on the other. Which
/// field of `input` and `output` holds it is what `input_type` and
/// `output_type` say; an output button or axis is a `Button` or
/// `Axis` value.
pub const Binding = extern struct {
    /// What the joystick input is.
    input_type: BindingType,
    /// The joystick input: a button, an axis's range or a hat's direction.
    input: @FieldType(c.gamepad.SDL_GamepadBinding, "input"),
    /// What the gamepad output is: a button or an axis.
    output_type: BindingType,
    /// The gamepad output: a button, or an axis's range.
    output: @FieldType(c.gamepad.SDL_GamepadBinding, "output"),

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.gamepad.SDL_GamepadBinding;
};

/// A finger on a gamepad's touchpad.
pub const Finger = struct {
    /// Whether the finger is down.
    down: bool,
    /// The position across, from 0 at the left to 1 at the right.
    x: f32,
    /// The position down, from 0 at the top to 1 at the bottom.
    y: f32,
    /// How hard it presses, from 0 to 1.
    pressure: f32,
};

/// An open gamepad, as SDL's `SDL_Gamepad`. The caller that opens one owns
/// it: `close` ends it. SDL counts opens, so each open needs its own close.
///
/// Its reads return the state SDL had at the last update (or event pump).
/// Its strings are SDL's copies for the calling thread, kept until the
/// thread ends or SDL quits; the first read of each string on a thread
/// allocates it.
pub const Gamepad = opaque {
    /// SDL's type, which a `*Gamepad` is a pointer to.
    pub const Raw = c.gamepad.SDL_Gamepad;

    /// The gamepad SDL's pointer stands for.
    pub fn fromRaw(raw: *c.gamepad.SDL_Gamepad) *Gamepad {
        return mirror.cast(*Gamepad, raw);
    }

    /// The gamepad SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.gamepad.SDL_Gamepad) ?*Gamepad {
        return if (raw) |pad| fromRaw(pad) else null;
    }

    /// SDL's pointer for the gamepad.
    pub fn toRaw(self: *Gamepad) *c.gamepad.SDL_Gamepad {
        return mirror.cast(*c.gamepad.SDL_Gamepad, self);
    }

    /// Closes the gamepad. Opens are counted: the handle is invalid once
    /// every open of it is closed. Each close gives back one of the opens
    /// `reloadMappings` counts, under the joystick lock with the close
    /// itself. Close a handle opened through the raw layer through the raw
    /// layer too. Any thread may call it.
    pub fn close(self: *Gamepad) void {
        const held = joystick.lock();
        defer held.unlock();
        c.gamepad.SDL_CloseGamepad(self.toRaw());
        _ = giveBackOpen();
    }

    /// The gamepad's joystick ID. Fails for a handle SDL does not know. Any
    /// thread may call it.
    pub fn getId(self: *Gamepad) Error!JoystickId {
        return @fromBackingInt(try err.nonZero(c.gamepad.SDL_GetGamepadID(self.toRaw())));
    }

    /// The gamepad's joystick, for its numbered inputs. It belongs to the
    /// gamepad: it lives as long as the gamepad is open, and is not closed
    /// on its own. Fails for a handle SDL does not know. Any thread may call
    /// it.
    pub fn getJoystick(self: *Gamepad) Error!*Joystick {
        return .fromRaw(try err.nonNull(c.gamepad.SDL_GetGamepadJoystick(self.toRaw())));
    }

    /// Whether the gamepad is still connected. False once it is unplugged
    /// (or detached, for a virtual one): its calls then return
    /// `error.Disconnected` where SDL fails them. Also false for a handle
    /// SDL does not know. Any thread may call it.
    pub fn connected(self: *Gamepad) bool {
        return c.gamepad.SDL_GamepadConnected(self.toRaw());
    }

    /// The gamepad's properties: `SDL_PROP_GAMEPAD_CAP_*_BOOLEAN` say
    /// whether it has an LED in mono, in color or for the player, rumble
    /// and trigger rumble. The group lives as long as the handle. Fails for
    /// a handle SDL does not know. Any thread may call it.
    pub fn getProperties(self: *Gamepad) Error!Properties {
        return @fromBackingInt(try err.nonZero(c.gamepad.SDL_GetGamepadProperties(self.toRaw())));
    }

    /// The gamepad's name, from its mapping or else its joystick, or null
    /// when it has none. Of a gamepad unplugged since, it is the joystick's:
    /// SDL gives a new mapping only to those connected, and frees the name an
    /// unplugged one had from the old (UPSTREAM.md). See the type's doc for
    /// how long it lives. Any thread may call it.
    pub fn getName(self: *Gamepad) ?[:0]const u8 {
        // Held so that no unplugging and no new mapping comes between the
        // question and the name.
        const held = joystick.lock();
        defer held.unlock();
        if (c.gamepad.SDL_GamepadConnected(self.toRaw())) return ownership.borrowed(c.gamepad.SDL_GetGamepadName(self.toRaw()));
        const device = c.gamepad.SDL_GetGamepadJoystick(self.toRaw()) orelse return null;
        return ownership.borrowed(c.joystick.SDL_GetJoystickName(device));
    }

    /// The gamepad's path in the platform's terms, or null when it has
    /// none, as a virtual one has none. See the type's doc for how long it
    /// lives. Any thread may call it.
    pub fn getPath(self: *Gamepad) ?[:0]const u8 {
        return ownership.borrowed(c.gamepad.SDL_GetGamepadPath(self.toRaw()));
    }

    /// The kind of gamepad, as its mapping may override it. Any thread may
    /// call it.
    pub fn getType(self: *Gamepad) Type {
        return typeOf(c.gamepad.SDL_GetGamepadType(self.toRaw()));
    }

    /// The kind of gamepad its device is, whatever its mapping says. Any
    /// thread may call it.
    pub fn getRealType(self: *Gamepad) Type {
        return typeOf(c.gamepad.SDL_GetRealGamepadType(self.toRaw()));
    }

    /// The gamepad's player index, or null when it has none. Any thread may
    /// call it.
    pub fn getPlayerIndex(self: *Gamepad) ?usize {
        return playerIndex(c.gamepad.SDL_GetGamepadPlayerIndex(self.toRaw()));
    }

    /// Sets the gamepad's player index, which may light a player LED; null
    /// clears it. A gamepad that held the index loses it. Fails with
    /// `error.TooLong` as `Joystick.setPlayerIndex` does. Any thread may call
    /// it.
    pub fn setPlayerIndex(self: *Gamepad, index: ?usize) (Error || err.TooLong)!void {
        return err.ok(c.gamepad.SDL_SetGamepadPlayerIndex(self.toRaw(), try rawPlayerIndex(index)));
    }

    /// The gamepad's USB vendor ID, or null when it is unknown. Any thread
    /// may call it.
    pub fn getVendor(self: *Gamepad) ?VendorId {
        return knownId(VendorId, c.gamepad.SDL_GetGamepadVendor(self.toRaw()));
    }

    /// The gamepad's USB product ID, or null when it is unknown. Any thread
    /// may call it.
    pub fn getProduct(self: *Gamepad) ?ProductId {
        return knownId(ProductId, c.gamepad.SDL_GetGamepadProduct(self.toRaw()));
    }

    /// The gamepad's product version, or null when it is unknown. Any
    /// thread may call it.
    pub fn getProductVersion(self: *Gamepad) ?u16 {
        return known(c.gamepad.SDL_GetGamepadProductVersion(self.toRaw()));
    }

    /// The gamepad's firmware version, or null when it is unknown. Any
    /// thread may call it.
    pub fn getFirmwareVersion(self: *Gamepad) ?u16 {
        return known(c.gamepad.SDL_GetGamepadFirmwareVersion(self.toRaw()));
    }

    /// The gamepad's serial number, or null when it is unknown. See the
    /// type's doc for how long it lives. Any thread may call it.
    pub fn getSerial(self: *Gamepad) ?[:0]const u8 {
        return ownership.borrowed(c.gamepad.SDL_GetGamepadSerial(self.toRaw()));
    }

    /// The gamepad's handle in the Steam Input API, an
    /// `InputHandle_t`, or null when Steam does not drive it. Any thread may
    /// call it.
    pub fn getSteamHandle(self: *Gamepad) ?u64 {
        const handle = c.gamepad.SDL_GetGamepadSteamHandle(self.toRaw());
        return if (handle == 0) null else handle;
    }

    /// How the gamepad is connected. Fails for a handle SDL does not know.
    /// Any thread may call it.
    pub fn getConnectionState(self: *Gamepad) Error!joystick.ConnectionState {
        const state = c.gamepad.SDL_GetGamepadConnectionState(self.toRaw());
        return std.enums.fromInt(joystick.ConnectionState, state) orelse error.SdlFailed;
    }

    /// The gamepad's battery, as its driver last reported it. Fails for a
    /// handle SDL does not know. Any thread may call it.
    pub fn getPowerInfo(self: *Gamepad) Error!joystick.PowerInfo {
        var percent: c_int = -1;
        const state = c.gamepad.SDL_GetGamepadPowerInfo(self.toRaw(), &percent);
        if (state == c.power.SDL_POWERSTATE_ERROR) return error.SdlFailed;
        return .{ .state = @fromBackingInt(state), .percent = if (percent < 0) null else percent };
    }

    /// The gamepad's mapping, as `addMapping` takes one, or null when it
    /// has none. The caller owns the string: free it with `deinit`. Any
    /// thread may call it.
    pub fn getMapping(self: *Gamepad) ?ownership.OwnedString {
        return owned(c.gamepad.SDL_GetGamepadMapping(self.toRaw()));
    }

    /// The gamepad's mapping as its bindings, in one allocation the caller
    /// owns: free it with `deinit`, which frees the bindings with the list.
    /// Fails for a handle SDL does not know. Any thread may call it.
    pub fn getBindings(self: *Gamepad) Error!ownership.Owned([]const *const Binding) {
        var count: c_int = 0;
        const array = try err.nonNull(c.gamepad.SDL_GetGamepadBindings(self.toRaw(), &count));
        return .adopt(mirror.cast([]const *const Binding, ownership.pointerSlice(array, count)));
    }

    /// Whether the gamepad's mapping has `axis`. Any thread may call it.
    pub fn hasAxis(self: *Gamepad, axis: Axis) bool {
        return c.gamepad.SDL_GamepadHasAxis(self.toRaw(), @backingInt(axis));
    }

    /// `axis`'s position: from `joystick.axis_min` to `joystick.axis_max`
    /// for a stick, from 0 to `joystick.axis_max` for a trigger; 0 for an
    /// axis the mapping lacks. It allocates nothing. Any thread may call
    /// it.
    pub fn getAxis(self: *Gamepad, axis: Axis) i16 {
        return c.gamepad.SDL_GetGamepadAxis(self.toRaw(), @backingInt(axis));
    }

    /// Whether the gamepad's mapping has `button`. Any thread may call it.
    pub fn hasButton(self: *Gamepad, button: Button) bool {
        return c.gamepad.SDL_GamepadHasButton(self.toRaw(), @backingInt(button));
    }

    /// Whether `button` is down; false for a button the mapping lacks. It
    /// allocates nothing. Any thread may call it.
    pub fn getButton(self: *Gamepad, button: Button) bool {
        return c.gamepad.SDL_GetGamepadButton(self.toRaw(), @backingInt(button));
    }

    /// The label printed on `button`, for a face button. Any thread may
    /// call it.
    pub fn getButtonLabel(self: *Gamepad, button: Button) ButtonLabel {
        return labelOf(c.gamepad.SDL_GetGamepadButtonLabel(self.toRaw(), @backingInt(button)));
    }

    /// The name of the SF Symbols glyph Apple draws `button` with
    /// ("a.circle"), or null where the gamepad has none: on every gamepad
    /// that Apple's GameController framework does not drive, and on every
    /// other platform. See the type's doc for how long it lives. Any thread
    /// may call it.
    pub fn getAppleSfSymbolsNameForButton(self: *Gamepad, button: Button) ?[:0]const u8 {
        return ownership.borrowed(c.gamepad.SDL_GetGamepadAppleSFSymbolsNameForButton(self.toRaw(), @backingInt(button)));
    }

    /// The name of the SF Symbols glyph Apple draws `axis` with, or null,
    /// as `getAppleSfSymbolsNameForButton` says. Any thread may call it.
    pub fn getAppleSfSymbolsNameForAxis(self: *Gamepad, axis: Axis) ?[:0]const u8 {
        return ownership.borrowed(c.gamepad.SDL_GetGamepadAppleSFSymbolsNameForAxis(self.toRaw(), @backingInt(axis)));
    }

    /// The gamepad's number of touchpads. Any thread may call it.
    pub fn getNumTouchpads(self: *Gamepad) usize {
        return ownership.fromCount(c.gamepad.SDL_GetNumGamepadTouchpads(self.toRaw()));
    }

    /// How many fingers touchpad `touchpad` tracks at once; 0 for an index
    /// out of range. Any thread may call it.
    pub fn getNumTouchpadFingers(self: *Gamepad, touchpad: usize) usize {
        return ownership.fromCount(c.gamepad.SDL_GetNumGamepadTouchpadFingers(self.toRaw(), ownership.toIndex(touchpad)));
    }

    /// Finger `finger` of touchpad `touchpad`. Fails for an index out of
    /// range. Any thread may call it.
    pub fn getTouchpadFinger(self: *Gamepad, touchpad: usize, finger: usize) Error!Finger {
        var state: Finger = .{ .down = false, .x = 0, .y = 0, .pressure = 0 };
        try err.ok(c.gamepad.SDL_GetGamepadTouchpadFinger(self.toRaw(), ownership.toIndex(touchpad), ownership.toIndex(finger), &state.down, &state.x, &state.y, &state.pressure));
        return state;
    }

    /// Whether the gamepad has a sensor of kind `sensor`. Any thread may
    /// call it.
    pub fn hasSensor(self: *Gamepad, sensor: SensorType) bool {
        return c.gamepad.SDL_GamepadHasSensor(self.toRaw(), @backingInt(sensor));
    }

    /// Turns the gamepad's sensor of kind `sensor` on or off. A sensor
    /// reports (`SDL_EVENT_GAMEPAD_SENSOR_UPDATE`, `getSensorData`) only
    /// while it is on, and costs the device power. Fails for a kind it
    /// lacks. Any thread may call it.
    pub fn setSensorEnabled(self: *Gamepad, sensor: SensorType, enabled: bool) DeviceError!void {
        return self.result(c.gamepad.SDL_SetGamepadSensorEnabled(self.toRaw(), @backingInt(sensor), enabled));
    }

    /// Whether the gamepad's sensor of kind `sensor` is on. Any thread may
    /// call it.
    pub fn sensorEnabled(self: *Gamepad, sensor: SensorType) bool {
        return c.gamepad.SDL_GamepadSensorEnabled(self.toRaw(), @backingInt(sensor));
    }

    /// How many readings a second the gamepad's sensor of kind `sensor`
    /// gives, or null when it is not known. Any thread may call it.
    pub fn getSensorDataRate(self: *Gamepad, sensor: SensorType) ?f32 {
        const rate = c.gamepad.SDL_GetGamepadSensorDataRate(self.toRaw(), @backingInt(sensor));
        return if (rate == 0) null else rate;
    }

    /// Copies the latest reading of the gamepad's sensor of kind `sensor`
    /// into `data`, up to the three values SDL keeps; the rest of `data` is
    /// left as it is. An accelerometer reads m/s² and a gyroscope radians a
    /// second, on the axes SDL's sensor documentation draws. Fails for a
    /// kind it lacks, and with `error.TooLong` past SDL's `int`. Any thread
    /// may call it.
    pub fn getSensorData(self: *Gamepad, sensor: SensorType, data: []f32) (Error || err.TooLong)!void {
        const count = aegis.int.cast(c_int, data.len) catch return error.TooLong;
        return err.ok(c.gamepad.SDL_GetGamepadSensorData(self.toRaw(), @backingInt(sensor), data.ptr, count));
    }

    /// Starts the gamepad's rumble, as `Joystick.rumble` does: null runs until
    /// the next call, and a duration of zero or less stops it. Fails where the
    /// gamepad has no rumble (`SDL_PROP_GAMEPAD_CAP_RUMBLE_BOOLEAN`), but for
    /// a stop with nothing running. Any thread may call it.
    pub fn rumble(self: *Gamepad, low: u16, high: u16, duration: ?std.Io.Duration) DeviceError!void {
        return self.result(switch (span.rumble(duration)) {
            // SDL's 0 is no end, so a stop is a rumble of no strength.
            .stop => c.gamepad.SDL_RumbleGamepad(self.toRaw(), 0, 0, 0),
            .endless => c.gamepad.SDL_RumbleGamepad(self.toRaw(), low, high, 0),
            .ms => |ms| c.gamepad.SDL_RumbleGamepad(self.toRaw(), low, high, ms),
        });
    }

    /// Starts the rumble in the gamepad's triggers, as
    /// `Joystick.rumbleTriggers` does, for as long as `rumble` says. Fails
    /// where it has none
    /// (`SDL_PROP_GAMEPAD_CAP_TRIGGER_RUMBLE_BOOLEAN`). Any thread may call
    /// it.
    pub fn rumbleTriggers(self: *Gamepad, left: u16, right: u16, duration: ?std.Io.Duration) DeviceError!void {
        return self.result(switch (span.rumble(duration)) {
            .stop => c.gamepad.SDL_RumbleGamepadTriggers(self.toRaw(), 0, 0, 0),
            .endless => c.gamepad.SDL_RumbleGamepadTriggers(self.toRaw(), left, right, 0),
            .ms => |ms| c.gamepad.SDL_RumbleGamepadTriggers(self.toRaw(), left, right, ms),
        });
    }

    /// Sets the gamepad's LED color, as `Joystick.setLed` does. Fails where
    /// it has none. Any thread may call it.
    pub fn setLed(self: *Gamepad, red: u8, green: u8, blue: u8) DeviceError!void {
        return self.result(c.gamepad.SDL_SetGamepadLED(self.toRaw(), red, green, blue));
    }

    /// Sends `data`, a packet in the device's own protocol, to the gamepad,
    /// as `Joystick.sendEffect` does. Fails where the driver takes none,
    /// and with `error.TooLong` past SDL's `int`. Any thread may call it.
    pub fn sendEffect(self: *Gamepad, data: []const u8) (DeviceError || err.TooLong)!void {
        const size = aegis.int.cast(c_int, data.len) catch return error.TooLong;
        return self.result(c.gamepad.SDL_SendGamepadEffect(self.toRaw(), data.ptr, size));
    }

    /// `error.Disconnected` in place of SDL's failure when the gamepad was
    /// unplugged, which SDL's connected check tells without touching the
    /// message of a handle it knows.
    fn result(self: *Gamepad, succeeded: bool) DeviceError!void {
        if (succeeded) return;
        // Neither question changes SDL's message: on a handle SDL knows
        // they set none, and on one it does not they set the
        // invalid-parameter message the failed call set already.
        if (c.gamepad.SDL_GamepadConnected(self.toRaw())) return error.SdlFailed;
        // Not connected: gone, or a handle SDL does not know (ID 0).
        if (c.gamepad.SDL_GetGamepadID(self.toRaw()) == 0) return error.SdlFailed;
        return error.Disconnected;
    }
};

/// Whether a gamepad is connected. Any thread may call it.
pub fn has() bool {
    return c.gamepad.SDL_HasGamepad();
}

/// The gamepads connected now, by their joysticks' IDs, empty when there are
/// none or the joystick subsystem, which gamepads start, is not running. Free
/// the list with `deinit`. Fails only without memory for it. Any thread may
/// call it.
pub fn getGamepads() Error!ownership.Owned([]const JoystickId) {
    var count: c_int = 0;
    const array = try err.nonNull(c.gamepad.SDL_GetGamepads(&count));
    return .adopt(ownership.idSlice(JoystickId, array, count));
}

/// Whether joystick `id` is a gamepad: whether SDL has a mapping for it.
/// False for an ID SDL does not know. Any thread may call it.
pub fn isGamepad(id: JoystickId) bool {
    return c.gamepad.SDL_IsGamepad(@backingInt(id));
}

/// Opens joystick `id` as a gamepad. The caller owns the handle: free it
/// with `Gamepad.close`. Opening a gamepad that is open already returns the
/// same handle and counts one more open. The open and its count are made
/// under the joystick lock, which `reloadMappings` checks the count under.
/// Fails for an ID that is no gamepad, and counts nothing then. Any thread
/// may call it.
pub fn open(id: JoystickId) Error!*Gamepad {
    const held = joystick.lock();
    defer held.unlock();
    // The unlock sets no message, so a failure's is still SDL_OpenGamepad's.
    const pad = try err.nonNull(c.gamepad.SDL_OpenGamepad(@backingInt(id)));
    _ = opens.fetchAddWrapping(.fromRaw(1), .acq_rel);
    return .fromRaw(pad);
}

/// The program's opens of gamepads through `open`, less its
/// `Gamepad.close`s, each changed under the joystick lock with the SDL call
/// it counts: while it is above 0 a gamepad is open, and `reloadMappings`
/// refuses.
var opens: aegis.Atomic(Opens) = .init(.fromRaw(0));
const Opens = aegis.units.Count(struct {}, usize);

/// Takes one open off `opens`, and says whether it did. At 0 it changes
/// nothing and is false: that close had no open of `open`'s to give back
/// (a handle opened through the raw layer), and the count stays exact.
fn giveBackOpen() bool {
    _ = opens.fetchSub(.fromRaw(1), .acq_rel) catch return false;
    return true;
}

/// Gamepad `id`'s handle if it is open, or null when it is not. This is a
/// lookup: whoever opened it closes it. Any thread may call it.
pub fn getFromId(id: JoystickId) ?*Gamepad {
    return .fromRawOptional(c.gamepad.SDL_GetGamepadFromID(@backingInt(id)));
}

/// The open gamepad with player index `index`, or null when no open
/// gamepad has it. This is a lookup: whoever opened it closes it. Any
/// thread may call it.
pub fn getFromPlayerIndex(index: usize) ?*Gamepad {
    return .fromRawOptional(c.gamepad.SDL_GetGamepadFromPlayerIndex(ownership.toIndex(index)));
}

/// Gamepad `id`'s name, from its mapping or else its joystick. The caller
/// owns the string: free it with `deinit`. Fails for an ID that is no
/// gamepad, and without memory for the string. Any thread may call it.
pub fn getNameForId(id: JoystickId) Error!ownership.OwnedString {
    // SDL's own string is one for every thread, freed when the gamepad's
    // mapping names it anew or gamepads stop, so it is copied under SDL's lock.
    const held = joystick.lock();
    defer held.unlock();
    const name = try err.nonNull(c.gamepad.SDL_GetGamepadNameForID(@backingInt(id)));
    return ownership.copied(name) orelse error.SdlFailed;
}

/// Gamepad `id`'s path in the platform's terms. Fails for an ID that is no
/// gamepad, and a gamepad with no path, as a virtual one has none. The
/// string lives as `joystick.Id.getPath`'s does. Any thread may call it.
pub fn getPathForId(id: JoystickId) Error![:0]const u8 {
    return std.mem.span(try err.nonNull(c.gamepad.SDL_GetGamepadPathForID(@backingInt(id))));
}

/// Gamepad `id`'s player index, or null when it has none. Any thread may
/// call it.
pub fn getPlayerIndexForId(id: JoystickId) ?usize {
    return playerIndex(c.gamepad.SDL_GetGamepadPlayerIndexForID(@backingInt(id)));
}

/// Gamepad `id`'s GUID, all zero for an ID SDL does not know. Any thread
/// may call it.
pub fn getGuidForId(id: JoystickId) Guid {
    return c.gamepad.SDL_GetGamepadGUIDForID(@backingInt(id));
}

/// Gamepad `id`'s USB vendor ID, or null when it is unknown. Any thread may
/// call it.
pub fn getVendorForId(id: JoystickId) ?VendorId {
    return knownId(VendorId, c.gamepad.SDL_GetGamepadVendorForID(@backingInt(id)));
}

/// Gamepad `id`'s USB product ID, or null when it is unknown. Any thread
/// may call it.
pub fn getProductForId(id: JoystickId) ?ProductId {
    return knownId(ProductId, c.gamepad.SDL_GetGamepadProductForID(@backingInt(id)));
}

/// Gamepad `id`'s product version, or null when it is unknown. Any thread
/// may call it.
pub fn getProductVersionForId(id: JoystickId) ?u16 {
    return known(c.gamepad.SDL_GetGamepadProductVersionForID(@backingInt(id)));
}

/// The kind of gamepad `id` is, as its mapping may override it; `unknown`
/// for an ID that is no gamepad. Any thread may call it.
pub fn getTypeForId(id: JoystickId) Type {
    return typeOf(c.gamepad.SDL_GetGamepadTypeForID(@backingInt(id)));
}

/// The kind of gamepad `id`'s device is, whatever its mapping says. Any
/// thread may call it.
pub fn getRealTypeForId(id: JoystickId) Type {
    return typeOf(c.gamepad.SDL_GetRealGamepadTypeForID(@backingInt(id)));
}

/// Gamepad `id`'s mapping, or null when it has none. The caller owns the
/// string: free it with `deinit`. Any thread may call it.
pub fn getMappingForId(id: JoystickId) ?ownership.OwnedString {
    return owned(c.gamepad.SDL_GetGamepadMappingForID(@backingInt(id)));
}

/// Adds `mapping` to SDL's mappings, or replaces the one for the same
/// GUID: true when it is new. A gamepad open on that GUID takes it at once
/// (`SDL_EVENT_GAMEPAD_REMAPPED`), and a joystick connected on it becomes a
/// gamepad (`SDL_EVENT_GAMEPAD_ADDED`). SDL copies it. Fails for a mapping
/// SDL cannot parse, and for one with nothing after its name. Any thread
/// may call it.
///
/// False is that the GUID has no new mapping, not that `mapping` is in use:
/// it replaced the one there was, or SDL dropped it. SDL drops it when the
/// user has a mapping for the GUID in `SDL_HINT_GAMECONTROLLERCONFIG` or its
/// environment variable, which comes before the app's, and when its own
/// `hint:` field turns it off. `getMappingForGuid` tells which it was.
///
/// Gamepads of one GUID take the mapping one after the other, each sending
/// its event as it does. An event watch called for one of them must not ask
/// another for its name, which may still be the old mapping's (UPSTREAM.md).
/// The same holds for `addMappingsFromIo`, `addMappingsFromFile` and
/// `setMapping`.
pub fn addMapping(mapping: [:0]const u8) Error!bool {
    try expectFields(mapping);
    return try err.nonNegative(c.gamepad.SDL_AddGamepadMapping(mapping)) == 1;
}

/// Adds the mappings in `src`, a text of one mapping a line, and returns
/// how many were new. SDL takes only a line whose `platform:` field names
/// this platform (on macOS, `macOS` or SDL 2's `Mac OS X`): a line with no
/// platform field is skipped, unlike `addMapping`. A mapping that replaces
/// one SDL had is not counted.
///
/// `src` is read to its end first, as `iostream.loadFileIo` does, which
/// also says when it waits and when it fails. When that fails no mapping is
/// added, where SDL itself would add those before a failed read and report
/// nothing (UPSTREAM.md). `src` stays open, and the caller closes it. Any
/// thread may call it.
pub fn addMappingsFromIo(src: *IoStream) (IoError || err.TooLong)!usize {
    return addMappingsFromText(try iostream.loadFileIo(src));
}

/// Adds the mappings in the file at `path`, as `addMappingsFromIo` does,
/// and returns how many were new. Fails, with no mapping added, when the
/// file cannot be opened or read to its end. Any thread may call it.
pub fn addMappingsFromFile(path: [:0]const u8) (IoError || err.TooLong)!usize {
    return addMappingsFromText(try iostream.loadFile(path));
}

/// Adds the mappings in `text`, a whole file in memory, and frees it. SDL
/// takes several mappings only from a stream, and cannot fail to read this
/// one part way.
fn addMappingsFromText(text: ownership.Owned([:0]u8)) Error!usize {
    defer text.deinit();
    // SDL skips a line of spaces, as one with no platform field.
    var start: usize = 0;
    while (start < text.items.len) {
        const end = std.mem.findScalarPos(u8, text.items, start, '\n') orelse text.items.len;
        const line = text.items[start..end];
        if (hasNoFields(line)) @memset(line, ' ');
        start = end + 1;
    }
    const memory = try IoStream.fromConstMem(text.items);
    return ownership.fromCount(try err.nonNegative(c.gamepad.SDL_AddGamepadMappingsFromIO(memory.toRaw(), true)));
}

/// Fails for a mapping with nothing after its name. SDL takes it, keeps an
/// empty text, and reads the byte before that text each time it writes the
/// mapping out (UPSTREAM.md).
fn expectFields(mapping: []const u8) Error!void {
    if (!hasNoFields(mapping)) return;
    err.setError("the gamepad mapping {s} has nothing after its name", .{mapping});
    return error.SdlFailed;
}

/// Whether `mapping` has a GUID and a name, and only white space after them.
/// One with less SDL refuses itself.
fn hasNoFields(mapping: []const u8) bool {
    const name = std.mem.findScalar(u8, mapping, ',') orelse return false;
    const fields = std.mem.findScalarPos(u8, mapping, name + 1, ',') orelse return false;
    for (mapping[fields + 1 ..]) |byte| if (!std.ascii.isWhitespace(byte)) return false;
    return true;
}

/// Drops the mappings added since gamepads started and loads SDL's own
/// again, with the hint's and the environment's. A joystick that has a
/// mapping only now becomes a gamepad, and one that lost its mapping stops
/// being one (`SDL_EVENT_GAMEPAD_ADDED`, `SDL_EVENT_GAMEPAD_REMOVED`, and
/// `SDL_EVENT_GAMEPAD_REMAPPED` for one whose mapping changed).
///
/// Returns `error.GamepadsOpen`, and changes nothing, while any gamepad
/// opened through `open` is open: SDL's reload frees the mapping an open
/// gamepad reads its name and mapping from, and repoints the gamepad only
/// when the reloaded database maps it again (UPSTREAM.md, "Known upstream
/// behaviour"). The remedy is to close every gamepad, reload, and open
/// them again; a mapping the app added is gone after the reload, so add it
/// again before reopening when it is still wanted. Every handle stays
/// valid and unchanged across the refusal.
///
/// The count is of opens through `open` less closes through
/// `Gamepad.close`, kept under the joystick lock, which this call holds
/// from the check through the reload, so no open on another thread comes
/// between them. A gamepad opened through the raw layer is not counted,
/// and one left open when gamepads stop still counts until it is closed.
/// Fails as SDL does otherwise, which in 3.4.22 is never. Any thread may
/// call it.
pub fn reloadMappings() ReloadError!void {
    const held = joystick.lock();
    defer held.unlock();
    if (!opens.load(.acquire).eql(.fromRaw(0))) return error.GamepadsOpen;
    return err.ok(c.gamepad.SDL_ReloadGamepadMappings());
}

/// What `reloadMappings` returns: SDL's failures, or `error.GamepadsOpen`
/// while a gamepad opened through `open` is open.
pub const ReloadError = Error || err.GamepadsOpen;

/// Every mapping SDL has, the caller's list: free it and its strings with
/// `deinit`. Any thread may call it.
pub fn getMappings() Error!ownership.OwnedStrings {
    var count: c_int = 0;
    const array = try err.nonNull(c.gamepad.SDL_GetGamepadMappings(&count));
    return .adopt(array, count);
}

/// The mapping for joystick GUID `id`. The caller owns the string: free it
/// with `deinit`. Fails when SDL has none for it. Any thread may call it.
pub fn getMappingForGuid(id: Guid) Error!ownership.OwnedString {
    return owned(c.gamepad.SDL_GetGamepadMappingForGUID(id)) orelse error.SdlFailed;
}

/// Replaces the mapping for the GUID of joystick `id`, whatever GUID
/// `mapping` names. SDL has no mapping for one device: every connected
/// joystick of that GUID takes it, as two gamepads of one model do, and an
/// app that maps players' buttons differently does so itself, on what it
/// reads. Null is SDL's empty mapping (`*,*,`): the joystick stays a
/// gamepad, named as its joystick, with no input mapped.
///
/// A gamepad open on the GUID takes it at once. SDL copies it. A mapping the
/// user has for the GUID in `SDL_HINT_GAMECONTROLLERCONFIG` stays, and the
/// call succeeds. Fails for an ID SDL does not know, for a mapping SDL
/// cannot parse, and for one with nothing after its name. Any thread may
/// call it.
pub fn setMapping(id: JoystickId, mapping: ?[:0]const u8) Error!void {
    if (mapping) |text| try expectFields(text);
    return err.ok(c.gamepad.SDL_SetGamepadMapping(@backingInt(id), mapping orelse nothing_mapped));
}

/// SDL's empty mapping, with the platform field SDL adds when it writes one
/// out, so that there is text after the name (`expectFields`).
const nothing_mapped = "*,*,platform:" ++ switch (builtin.target.os.tag) {
    .macos => "macOS",
    .ios => "iOS",
    .windows => "Windows",
    else => if (target.android) "Android" else "Linux",
} ++ ",";

/// Reads every open gamepad's state and queues its events, as an event
/// pump does when gamepad events are on. It updates the joysticks too.
/// Call it each frame when events are not pumped, or gamepad events are
/// off. Any thread may call it; SDL's drivers expect one thread to do it,
/// the thread that pumps events. On Linux with neither libudev nor libusb it
/// allocates on every call (docs/frame.md).
pub fn update() void {
    c.gamepad.SDL_UpdateGamepads();
}

/// Turns gamepad events on or off. While they are on, an event pump also
/// updates the gamepads. Any thread may call it.
pub fn setEventsEnabled(enabled: bool) void {
    c.gamepad.SDL_SetGamepadEventsEnabled(enabled);
}

/// Whether gamepad events are on. Any thread may call it.
pub fn eventsEnabled() bool {
    return c.gamepad.SDL_GamepadEventsEnabled();
}

/// SDL's gamepad type, `unknown` for a value the enum lacks.
fn typeOf(raw: c.gamepad.SDL_GamepadType) Type {
    return std.enums.fromInt(Type, raw) orelse .unknown;
}

/// SDL's button label, `unknown` for a value the enum lacks.
fn labelOf(raw: c.gamepad.SDL_GamepadButtonLabel) ButtonLabel {
    return std.enums.fromInt(ButtonLabel, raw) orelse .unknown;
}

/// The player index SDL reports, null for its -1.
fn playerIndex(index: c_int) ?usize {
    return aegis.int.narrow(usize, index);
}

/// A player index as SDL takes one, -1 for null. SDL counts the indices up
/// to it in an `int` (SDL_SetJoystickIDForPlayerIndex, SDL_joystick.c), which
/// the largest one would overflow.
fn rawPlayerIndex(index: ?usize) err.TooLong!c_int {
    const given = index orelse return -1;
    const count = aegis.int.cast(c_int, given +| 1) catch return error.TooLong;
    return count - 1;
}

/// A USB ID or version SDL reports, null for its 0.
fn known(value: u16) ?u16 {
    return if (value == 0) null else value;
}

/// A USB ID SDL reports, null for its 0.
fn knownId(comptime Id: type, value: u16) ?Id {
    return if (value == 0) null else @fromBackingInt(value);
}

/// A string SDL allocated for the caller, or null for SDL's NULL.
fn owned(string: ?[*:0]u8) ?ownership.OwnedString {
    return .adopt(ownership.borrowed(string orelse return null).?);
}
