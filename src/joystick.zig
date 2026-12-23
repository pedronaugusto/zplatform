//! Joysticks (`SDL_joystick.h`): the devices SDL reads as numbered axes,
//! buttons, hats and trackballs, before any mapping names them. A gamepad
//! (`gamepad`) is a joystick SDL has a mapping for.
//!
//! Joysticks start with `zplatform.init(.{ .joystick = true })` (or `.gamepad`,
//! which starts them too). A joystick SDL has found is a `Id`, from
//! when SDL reports it added (`SDL_EVENT_JOYSTICK_ADDED`) until it is
//! removed; `Id.open` gives a `*Joystick`, which `close` ends.
//!
//! Each frame, update and read:
//!
//!     joystick.update(); // or events.pump(), which updates
//!     const x = stick.getAxis(0);
//!     const fire = stick.getButton(0);
//!
//! Reading an axis, a button or a hat of an open joystick allocates nothing
//! (a test pins it). SDL guards every joystick with one lock, which each
//! call here takes: any thread may call any function, and `lock` holds it
//! across several.
//!
//! A joystick unplugged under an open handle is a state an engine recovers
//! from, not a failure: SDL sends `SDL_EVENT_JOYSTICK_REMOVED`
//! (`error.Recoverable.joystick_removed`), `Joystick.connected` turns
//! false, and each call SDL fails on the handle from then on returns
//! `error.Disconnected` in place of `error.SdlFailed`. The handle stays
//! valid until it is closed; its reads return the joystick at rest: buttons
//! up, hats centred, and each axis at the first value SDL read from it.
//!
//! Virtual joysticks (`attachVirtual`) are joysticks the app drives itself,
//! through the `setVirtual*` calls of an open handle: what the tests use,
//! and what a remote or scripted controller looks like to the rest of a
//! program.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const guid = @import("guid.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const power = @import("power.zig");
const properties = @import("properties.zig");
const span = @import("span.zig");
const thread_class = @import("thread/class.zig");
const usb = @import("usb.zig");

const Error = err.Error;
const Guid = guid.Guid;
const Properties = properties.Properties;

/// What a call on an open device handle can return: SDL's failures, or
/// `error.Disconnected` when the device was unplugged under the handle.
pub const DeviceError = Error || err.Disconnected;

const SensorType = @import("sensor.zig").Type;

/// A joystick's ID, as SDL's `SDL_JoystickID`, which gamepads share: a
/// gamepad is a joystick SDL has a mapping for. It names one device from
/// when SDL reports it added until it is removed, and is never reused
/// while the program runs. 0 is no joystick.
///
/// Its queries read what SDL knows of the device before it is opened.
pub const Id = enum(c.joystick.SDL_JoystickID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.joystick.SDL_JoystickID;

    /// Opens the joystick. The caller owns the handle: free it with
    /// `Joystick.close`. Opening a joystick that is open already returns
    /// the same handle and counts one more open. Fails for an ID SDL does
    /// not know. Any thread may call it.
    pub fn open(self: Id) Error!*Joystick {
        return .fromRaw(try err.nonNull(c.joystick.SDL_OpenJoystick(@backingInt(self))));
    }

    /// The joystick's handle if it is open, or null when it is not, or the
    /// ID names no joystick. This is a lookup: whoever opened it closes it.
    /// Any thread may call it.
    pub fn getJoystick(self: Id) ?*Joystick {
        return .fromRawOptional(c.joystick.SDL_GetJoystickFromID(@backingInt(self)));
    }

    /// The joystick's name. The caller owns the string: free it with
    /// `deinit`. Fails for an ID SDL has not known, a joystick with no name,
    /// and without memory for the string. Any thread may call it.
    pub fn getName(self: Id) Error!ownership.OwnedString {
        // SDL's own string is one for every thread, freed when the name
        // changes or joysticks stop, so it is copied under SDL's lock.
        const held = lock();
        defer held.unlock();
        const name = try err.nonNull(c.joystick.SDL_GetJoystickNameForID(@backingInt(self)));
        return ownership.copied(name) orelse error.SdlFailed;
    }

    /// The joystick's path in the platform's terms (a device node, a HID
    /// path). Fails for an ID SDL does not know, or a joystick with no
    /// path, as a virtual one has none. The string is SDL's copy for the
    /// calling thread, kept until the thread ends or SDL quits; its first
    /// read on a thread allocates it. Any thread may call it.
    pub fn getPath(self: Id) Error![:0]const u8 {
        return std.mem.span(try err.nonNull(c.joystick.SDL_GetJoystickPathForID(@backingInt(self))));
    }

    /// The joystick's player index, or null when it has none. Any thread
    /// may call it.
    pub fn getPlayerIndex(self: Id) ?usize {
        return playerIndex(c.joystick.SDL_GetJoystickPlayerIndexForID(@backingInt(self)));
    }

    /// The joystick's GUID, which names its kind of device across runs and
    /// machines (bus, vendor, product, version, name), not this device.
    /// All zero for an ID SDL does not know. Any thread may call it.
    pub fn getGuid(self: Id) Guid {
        return c.joystick.SDL_GetJoystickGUIDForID(@backingInt(self));
    }

    /// The joystick's USB vendor ID, or null when it is unknown or the ID
    /// names no joystick. Any thread may call it.
    pub fn getVendor(self: Id) ?VendorId {
        return knownId(VendorId, c.joystick.SDL_GetJoystickVendorForID(@backingInt(self)));
    }

    /// The joystick's USB product ID, or null when it is unknown or the ID
    /// names no joystick. Any thread may call it.
    pub fn getProduct(self: Id) ?ProductId {
        return knownId(ProductId, c.joystick.SDL_GetJoystickProductForID(@backingInt(self)));
    }

    /// The joystick's product version, or null when it is unknown or the
    /// ID names no joystick. Any thread may call it.
    pub fn getProductVersion(self: Id) ?u16 {
        return known(c.joystick.SDL_GetJoystickProductVersionForID(@backingInt(self)));
    }

    /// The kind of joystick, from its GUID; `unknown` for an ID SDL does
    /// not know. Any thread may call it.
    pub fn getType(self: Id) Type {
        return @fromBackingInt(c.joystick.SDL_GetJoystickTypeForID(@backingInt(self)));
    }

    /// Whether the joystick is a virtual one (`attachVirtual`). False for
    /// an ID SDL does not know. Any thread may call it.
    pub fn isVirtual(self: Id) bool {
        return c.joystick.SDL_IsJoystickVirtual(@backingInt(self));
    }
};

/// The kind of a joystick, as SDL's `SDL_JoystickType`. A virtual joystick
/// carries the kind it was attached with, which may be a value SDL does
/// not name, so the enum is open. SDL's `SDL_JOYSTICK_TYPE_COUNT` counts
/// the kinds and names none.
pub const Type = enum(c.joystick.SDL_JoystickType) {
    /// Not known.
    unknown = c.joystick.SDL_JOYSTICK_TYPE_UNKNOWN,
    /// A gamepad.
    gamepad = c.joystick.SDL_JOYSTICK_TYPE_GAMEPAD,
    /// A steering wheel.
    wheel = c.joystick.SDL_JOYSTICK_TYPE_WHEEL,
    /// An arcade stick.
    arcade_stick = c.joystick.SDL_JOYSTICK_TYPE_ARCADE_STICK,
    /// A flight stick.
    flight_stick = c.joystick.SDL_JOYSTICK_TYPE_FLIGHT_STICK,
    /// A dance pad.
    dance_pad = c.joystick.SDL_JOYSTICK_TYPE_DANCE_PAD,
    /// A guitar.
    guitar = c.joystick.SDL_JOYSTICK_TYPE_GUITAR,
    /// A drum kit.
    drum_kit = c.joystick.SDL_JOYSTICK_TYPE_DRUM_KIT,
    /// An arcade button pad.
    arcade_pad = c.joystick.SDL_JOYSTICK_TYPE_ARCADE_PAD,
    /// A throttle.
    throttle = c.joystick.SDL_JOYSTICK_TYPE_THROTTLE,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.joystick.SDL_JoystickType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_JOYSTICK_TYPE_";
    /// SDL's constants with the prefix and no field here: a count, which
    /// names no kind.
    pub const raw_omitted = .{"SDL_JOYSTICK_TYPE_COUNT"};
};

/// How a joystick is connected, as SDL's `SDL_JoystickConnectionState`.
/// SDL's `SDL_JOYSTICK_CONNECTION_INVALID` is its failure value, which a
/// wrapper reports as an error.
pub const ConnectionState = enum(c.joystick.SDL_JoystickConnectionState) {
    /// Not known.
    unknown = c.joystick.SDL_JOYSTICK_CONNECTION_UNKNOWN,
    /// By a cable.
    wired = c.joystick.SDL_JOYSTICK_CONNECTION_WIRED,
    /// Without one.
    wireless = c.joystick.SDL_JOYSTICK_CONNECTION_WIRELESS,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.joystick.SDL_JoystickConnectionState;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_JOYSTICK_CONNECTION_";
    /// SDL's constants with the prefix and no field here: the failure
    /// value, reported as an error.
    pub const raw_omitted = .{"SDL_JOYSTICK_CONNECTION_INVALID"};
};

/// A battery's state, which the system's own battery shares.
pub const PowerState = power.State;

/// A device's battery, as one of the power queries reads it.
pub const PowerInfo = struct {
    /// Its state.
    state: PowerState,
    /// The charge left, from 0 to 100, or null when it is not known.
    percent: ?c_int,
};

/// A hat's position, as SDL's `SDL_HAT_*` bits: the directions it is
/// pushed, none when it is centered, two at a diagonal. SDL's names for no
/// direction and for the diagonals are combinations, not bits: they are
/// the declarations `centered`, `right_up`, `right_down`, `left_up` and
/// `left_down`.
pub const Hat = packed struct(u8) {
    /// Pushed up.
    up: bool = false,
    /// Pushed right.
    right: bool = false,
    /// Pushed down.
    down: bool = false,
    /// Pushed left.
    left: bool = false,
    reserved_4_7: u4 = 0,

    /// The type of SDL's `SDL_HAT_*` constants, which this one mirrors bit
    /// for bit.
    pub const Raw = u8;
    /// The prefix of the SDL constants that name the bits.
    pub const raw_prefix = "SDL_HAT_";
    /// SDL's constants with the prefix and no field here: combinations of
    /// the bits, kept as the declarations below.
    pub const raw_omitted = .{ "SDL_HAT_CENTERED", "SDL_HAT_RIGHTUP", "SDL_HAT_RIGHTDOWN", "SDL_HAT_LEFTUP", "SDL_HAT_LEFTDOWN" };

    /// `SDL_HAT_CENTERED`: no direction.
    pub const centered: Hat = .{};
    /// `SDL_HAT_RIGHTUP`.
    pub const right_up: Hat = .{ .right = true, .up = true };
    /// `SDL_HAT_RIGHTDOWN`.
    pub const right_down: Hat = .{ .right = true, .down = true };
    /// `SDL_HAT_LEFTUP`.
    pub const left_up: Hat = .{ .left = true, .up = true };
    /// `SDL_HAT_LEFTDOWN`.
    pub const left_down: Hat = .{ .left = true, .down = true };
};

/// The smallest value an axis reports.
pub const axis_min: i16 = c.joystick.SDL_JOYSTICK_AXIS_MIN;
/// The largest value an axis reports.
pub const axis_max: i16 = c.joystick.SDL_JOYSTICK_AXIS_MAX;

/// A trackball's motion since it was last read.
pub const Ball = struct {
    /// The motion on x.
    dx: c_int,
    /// The motion on y.
    dy: c_int,
};

/// A USB vendor's ID (VID): `usb.VendorId`, which `hid` shares. SDL
/// reports 0 for a vendor it does not know, which the API gives as null.
pub const VendorId = usb.VendorId;

/// A product's USB ID (PID) within its vendor: `usb.ProductId`, which `hid`
/// shares. SDL reports 0 for a product it does not know, which the API
/// gives as null.
pub const ProductId = usb.ProductId;

/// What a joystick's GUID says of its device, as SDL's
/// `SDL_GetJoystickGUIDInfo` reads it. Each field is null (the numbers 0)
/// when the GUID holds no such information.
pub const GuidInfo = struct {
    /// The USB vendor ID.
    vendor: ?VendorId,
    /// The USB product ID.
    product: ?ProductId,
    /// The product version.
    version: u16,
    /// The CRC-16 of the device's name, which tells apart devices that
    /// share the rest.
    crc16: u16,
};

/// What a GUID from `Id.getGuid` or `Joystick.getGuid` says of its
/// device. Any thread may call it.
pub fn getGuidInfo(id: Guid) GuidInfo {
    var vendor: u16 = 0;
    var product: u16 = 0;
    var info: GuidInfo = .{ .vendor = null, .product = null, .version = 0, .crc16 = 0 };
    c.joystick.SDL_GetJoystickGUIDInfo(id, &vendor, &product, &info.version, &info.crc16);
    info.vendor = knownId(VendorId, vendor);
    info.product = knownId(ProductId, product);
    return info;
}

/// An open joystick, as SDL's `SDL_Joystick`. The caller that opens one
/// owns it: `close` ends it. SDL counts opens, so each open needs its own
/// close.
///
/// Its reads (`getAxis`, `getButton`, `getHat`, `getBall`) return the
/// state SDL had at the last `update` (or event pump); a call made between
/// two updates reads the same state.
///
/// Its strings are SDL's copies for the calling thread, kept until the
/// thread ends or SDL quits; the first read of each string on a thread
/// allocates it.
///
/// An index (an axis, a button, a hat, a trackball) runs from 0 to the
/// joystick's count of them less one. SDL refuses one past the end, however
/// large.
pub const Joystick = opaque {
    /// SDL's type, which a `*Joystick` is a pointer to.
    pub const Raw = c.joystick.SDL_Joystick;

    /// The joystick SDL's pointer stands for.
    pub fn fromRaw(raw: *c.joystick.SDL_Joystick) *Joystick {
        return mirror.cast(*Joystick, raw);
    }

    /// The joystick SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.joystick.SDL_Joystick) ?*Joystick {
        return if (raw) |joystick| fromRaw(joystick) else null;
    }

    /// SDL's pointer for the joystick.
    pub fn toRaw(self: *Joystick) *c.joystick.SDL_Joystick {
        return mirror.cast(*c.joystick.SDL_Joystick, self);
    }

    /// Closes the joystick. Opens are counted: the handle is invalid once
    /// every open of it is closed. Any thread may call it.
    pub fn close(self: *Joystick) void {
        c.joystick.SDL_CloseJoystick(self.toRaw());
    }

    /// The joystick's ID. Fails for a handle SDL does not know. Any thread
    /// may call it.
    pub fn getId(self: *Joystick) Error!Id {
        return @fromBackingInt(try err.nonZero(c.joystick.SDL_GetJoystickID(self.toRaw())));
    }

    /// Whether the joystick is still connected. False once it is unplugged
    /// (or detached, for a virtual one): its calls then return
    /// `error.Disconnected` where SDL fails them. Also false for a handle
    /// SDL does not know. Any thread may call it.
    pub fn connected(self: *Joystick) bool {
        return c.joystick.SDL_JoystickConnected(self.toRaw());
    }

    /// The joystick's properties: `SDL_PROP_JOYSTICK_CAP_*_BOOLEAN` say
    /// whether it has an LED in mono, in color or for the player, rumble
    /// and trigger rumble. The group lives as long as the handle. Fails for
    /// a handle SDL does not know. Any thread may call it.
    pub fn getProperties(self: *Joystick) Error!Properties {
        return @fromBackingInt(try err.nonZero(c.joystick.SDL_GetJoystickProperties(self.toRaw())));
    }

    /// The joystick's name. Fails when it has none. See the type's doc for
    /// how long it lives. Any thread may call it.
    pub fn getName(self: *Joystick) Error![:0]const u8 {
        return std.mem.span(try err.nonNull(c.joystick.SDL_GetJoystickName(self.toRaw())));
    }

    /// The joystick's path in the platform's terms. Fails when it has none,
    /// as a virtual joystick has none. See the type's doc for how long it
    /// lives. Any thread may call it.
    pub fn getPath(self: *Joystick) Error![:0]const u8 {
        return std.mem.span(try err.nonNull(c.joystick.SDL_GetJoystickPath(self.toRaw())));
    }

    /// The joystick's player index, or null when it has none. Any thread
    /// may call it.
    pub fn getPlayerIndex(self: *Joystick) ?usize {
        return playerIndex(c.joystick.SDL_GetJoystickPlayerIndex(self.toRaw()));
    }

    /// Sets the joystick's player index, which may light a player LED;
    /// null clears it. A joystick that held the index loses it. SDL keeps a
    /// table as long as the largest index set. Fails with `error.TooLong`
    /// for an index whose table SDL's `int` cannot count. Any thread may
    /// call it.
    pub fn setPlayerIndex(self: *Joystick, index: ?usize) (Error || err.TooLong)!void {
        return err.ok(c.joystick.SDL_SetJoystickPlayerIndex(self.toRaw(), try rawPlayerIndex(index)));
    }

    /// The joystick's GUID (`Id.getGuid`); all zero for a handle
    /// SDL does not know. Any thread may call it.
    pub fn getGuid(self: *Joystick) Guid {
        return c.joystick.SDL_GetJoystickGUID(self.toRaw());
    }

    /// The joystick's USB vendor ID, or null when it is unknown. Any thread
    /// may call it.
    pub fn getVendor(self: *Joystick) ?VendorId {
        return knownId(VendorId, c.joystick.SDL_GetJoystickVendor(self.toRaw()));
    }

    /// The joystick's USB product ID, or null when it is unknown. Any
    /// thread may call it.
    pub fn getProduct(self: *Joystick) ?ProductId {
        return knownId(ProductId, c.joystick.SDL_GetJoystickProduct(self.toRaw()));
    }

    /// The joystick's product version, or null when it is unknown. Any
    /// thread may call it.
    pub fn getProductVersion(self: *Joystick) ?u16 {
        return known(c.joystick.SDL_GetJoystickProductVersion(self.toRaw()));
    }

    /// The joystick's firmware version, or null when it is unknown. Any
    /// thread may call it.
    pub fn getFirmwareVersion(self: *Joystick) ?u16 {
        return known(c.joystick.SDL_GetJoystickFirmwareVersion(self.toRaw()));
    }

    /// The joystick's serial number, or null when it is unknown. See the
    /// type's doc for how long it lives. Any thread may call it.
    pub fn getSerial(self: *Joystick) ?[:0]const u8 {
        return ownership.borrowed(c.joystick.SDL_GetJoystickSerial(self.toRaw()));
    }

    /// The kind of joystick. Any thread may call it.
    pub fn getType(self: *Joystick) Type {
        return @fromBackingInt(c.joystick.SDL_GetJoystickType(self.toRaw()));
    }

    /// How the joystick is connected. Fails for a handle SDL does not know.
    /// Any thread may call it.
    pub fn getConnectionState(self: *Joystick) Error!ConnectionState {
        return connectionState(c.joystick.SDL_GetJoystickConnectionState(self.toRaw()));
    }

    /// The joystick's battery, as its driver last reported it
    /// (`SDL_EVENT_JOYSTICK_BATTERY_UPDATED` reports changes). Fails for a
    /// handle SDL does not know. Any thread may call it.
    pub fn getPowerInfo(self: *Joystick) Error!PowerInfo {
        var percent: c_int = -1;
        return powerInfo(c.joystick.SDL_GetJoystickPowerInfo(self.toRaw(), &percent), percent);
    }

    /// The joystick's number of axes. Fails for a handle SDL does not
    /// know. Any thread may call it.
    pub fn getNumAxes(self: *Joystick) Error!usize {
        return ownership.fromCount(try err.nonNegative(c.joystick.SDL_GetNumJoystickAxes(self.toRaw())));
    }

    /// The joystick's number of trackballs. Fails for a handle SDL does not
    /// know. Any thread may call it.
    pub fn getNumBalls(self: *Joystick) Error!usize {
        return ownership.fromCount(try err.nonNegative(c.joystick.SDL_GetNumJoystickBalls(self.toRaw())));
    }

    /// The joystick's number of hats. Fails for a handle SDL does not know.
    /// Any thread may call it.
    pub fn getNumHats(self: *Joystick) Error!usize {
        return ownership.fromCount(try err.nonNegative(c.joystick.SDL_GetNumJoystickHats(self.toRaw())));
    }

    /// The joystick's number of buttons. Fails for a handle SDL does not
    /// know. Any thread may call it.
    pub fn getNumButtons(self: *Joystick) Error!usize {
        return ownership.fromCount(try err.nonNegative(c.joystick.SDL_GetNumJoystickButtons(self.toRaw())));
    }

    /// Axis `axis`'s position, from `axis_min` to `axis_max`; 0 past the
    /// last axis (SDL then sets `lastError`). Some axes rest at one end (a
    /// trigger) rather than at 0: `getAxisInitialState` reads where. It
    /// allocates nothing. Any thread may call it.
    pub fn getAxis(self: *Joystick, axis: usize) i16 {
        return c.joystick.SDL_GetJoystickAxis(self.toRaw(), ownership.toIndex(axis));
    }

    /// Where axis `axis` rested when the joystick was opened, or null when
    /// SDL has not seen it move yet, or past the last axis. Any thread may
    /// call it.
    pub fn getAxisInitialState(self: *Joystick, axis: usize) ?i16 {
        var state: i16 = 0;
        if (!c.joystick.SDL_GetJoystickAxisInitialState(self.toRaw(), ownership.toIndex(axis), &state)) return null;
        return state;
    }

    /// Trackball `ball`'s motion since the last call, which it clears.
    /// Fails past the last trackball. Any thread may call it.
    pub fn getBall(self: *Joystick, ball: usize) Error!Ball {
        var motion: Ball = .{ .dx = 0, .dy = 0 };
        try err.ok(c.joystick.SDL_GetJoystickBall(self.toRaw(), ownership.toIndex(ball), &motion.dx, &motion.dy));
        return motion;
    }

    /// Hat `hat`'s position; centered past the last hat (SDL then sets
    /// `lastError`). It allocates nothing. Any thread may call it.
    pub fn getHat(self: *Joystick, hat: usize) Hat {
        return @fromBackingInt(c.joystick.SDL_GetJoystickHat(self.toRaw(), ownership.toIndex(hat)));
    }

    /// Whether button `button` is down; false past the last button (SDL
    /// then sets `lastError`). It allocates nothing. Any thread may call it.
    pub fn getButton(self: *Joystick, button: usize) bool {
        return c.joystick.SDL_GetJoystickButton(self.toRaw(), ownership.toIndex(button));
    }

    /// Starts the joystick's rumble: `low` drives the low-frequency
    /// (left) motor and `high` the high-frequency (right) one, from 0 (off)
    /// to 65535, for `duration`, or until the next call for null. A call
    /// replaces the rumble before it, and a duration of zero or less stops
    /// it. SDL counts whole milliseconds, a part of one as a whole, and stops
    /// a timed rumble at the first `update` after its end, or after 65,535 ms
    /// if that is sooner. On Linux the system ends one for null after 65
    /// seconds too. Fails where the joystick has no rumble
    /// (`SDL_PROP_JOYSTICK_CAP_RUMBLE_BOOLEAN`), but a stop with nothing
    /// running succeeds on any. Any thread may call it.
    pub fn rumble(self: *Joystick, low: u16, high: u16, duration: ?std.Io.Duration) DeviceError!void {
        return self.result(switch (span.rumble(duration)) {
            // SDL's 0 is no end, so a stop is a rumble of no strength.
            .stop => c.joystick.SDL_RumbleJoystick(self.toRaw(), 0, 0, 0),
            .endless => c.joystick.SDL_RumbleJoystick(self.toRaw(), low, high, 0),
            .ms => |ms| c.joystick.SDL_RumbleJoystick(self.toRaw(), low, high, ms),
        });
    }

    /// Starts the rumble in the joystick's triggers, as `rumble` does for
    /// its motors (an Xbox One controller's): null runs until the next call,
    /// and a duration of zero or less stops it. Fails where the joystick has
    /// none (`SDL_PROP_JOYSTICK_CAP_TRIGGER_RUMBLE_BOOLEAN`), but for a stop,
    /// as `rumble` does. Any thread may call it.
    pub fn rumbleTriggers(self: *Joystick, left: u16, right: u16, duration: ?std.Io.Duration) DeviceError!void {
        return self.result(switch (span.rumble(duration)) {
            .stop => c.joystick.SDL_RumbleJoystickTriggers(self.toRaw(), 0, 0, 0),
            .endless => c.joystick.SDL_RumbleJoystickTriggers(self.toRaw(), left, right, 0),
            .ms => |ms| c.joystick.SDL_RumbleJoystickTriggers(self.toRaw(), left, right, ms),
        });
    }

    /// Sets the joystick's LED color. A mono LED takes the brightest
    /// channel as its brightness. SDL sends a color it sent last at most
    /// every few seconds again. Fails where the joystick has no LED. Any
    /// thread may call it.
    pub fn setLed(self: *Joystick, red: u8, green: u8, blue: u8) DeviceError!void {
        return self.result(c.joystick.SDL_SetJoystickLED(self.toRaw(), red, green, blue));
    }

    /// Sends `data`, a packet in the device's own protocol, to the
    /// joystick. SDL copies nothing: the driver sends it during the call.
    /// Fails where the driver takes none, and with `error.TooLong` past
    /// SDL's `int`. Any thread may call it.
    pub fn sendEffect(self: *Joystick, data: []const u8) (DeviceError || err.TooLong)!void {
        const size = aegis.int.cast(c_int, data.len) catch return error.TooLong;
        return self.result(c.joystick.SDL_SendJoystickEffect(self.toRaw(), data.ptr, size));
    }

    /// Sets axis `axis` of a virtual joystick, which SDL reports at the
    /// next update. Fails for a joystick that is not virtual, and for an
    /// index out of range. Any thread may call it.
    pub fn setVirtualAxis(self: *Joystick, axis: usize, value: i16) DeviceError!void {
        return self.result(c.joystick.SDL_SetJoystickVirtualAxis(self.toRaw(), ownership.toIndex(axis), value));
    }

    /// Adds motion to trackball `ball` of a virtual joystick. Fails for a
    /// joystick that is not virtual, and for an index out of range. SDL
    /// 3.4.22 never reports it: the joystick has no trackballs
    /// (`VirtualDesc.nballs`). Any thread may call it.
    pub fn setVirtualBall(self: *Joystick, ball: usize, xrel: i16, yrel: i16) DeviceError!void {
        return self.result(c.joystick.SDL_SetJoystickVirtualBall(self.toRaw(), ownership.toIndex(ball), xrel, yrel));
    }

    /// Sets button `button` of a virtual joystick, which SDL reports at the
    /// next update. Fails for a joystick that is not virtual, and for an
    /// index out of range. Any thread may call it.
    pub fn setVirtualButton(self: *Joystick, button: usize, down: bool) DeviceError!void {
        return self.result(c.joystick.SDL_SetJoystickVirtualButton(self.toRaw(), ownership.toIndex(button), down));
    }

    /// Sets hat `hat` of a virtual joystick, which SDL reports at the next
    /// update. Fails for a joystick that is not virtual, and for an index
    /// out of range. Any thread may call it.
    pub fn setVirtualHat(self: *Joystick, hat: usize, value: Hat) DeviceError!void {
        return self.result(c.joystick.SDL_SetJoystickVirtualHat(self.toRaw(), ownership.toIndex(hat), @backingInt(value)));
    }

    /// Sets finger `finger` of touchpad `touchpad` of a virtual joystick:
    /// down or up, at (`x`, `y`) from 0 to 1 across and down the pad, with
    /// `pressure` from 0 to 1. SDL reports it at the next update. Fails for
    /// a joystick that is not virtual, and for an index out of range. Any
    /// thread may call it.
    pub fn setVirtualTouchpad(self: *Joystick, touchpad: usize, finger: usize, down: bool, x: f32, y: f32, pressure: f32) DeviceError!void {
        return self.result(c.joystick.SDL_SetJoystickVirtualTouchpad(self.toRaw(), ownership.toIndex(touchpad), ownership.toIndex(finger), down, x, y, pressure));
    }

    /// Queues a reading of a virtual joystick's sensor of kind `sensor`,
    /// taken at `sensor_timestamp` (nanoseconds on the sensor's own
    /// clock), which SDL reports at the next update if the sensor is
    /// enabled. SDL keeps up to three values; it copies them. Fails for a
    /// joystick that is not virtual, and with `error.TooLong` past SDL's
    /// `int`. Any thread may call it.
    pub fn sendVirtualSensorData(self: *Joystick, sensor: SensorType, sensor_timestamp: u64, data: []const f32) (DeviceError || err.TooLong)!void {
        const count = aegis.int.cast(c_int, data.len) catch return error.TooLong;
        return self.result(c.joystick.SDL_SendJoystickVirtualSensorData(self.toRaw(), @backingInt(sensor), sensor_timestamp, data.ptr, count));
    }

    /// `error.Disconnected` in place of SDL's failure when the joystick was
    /// unplugged, which SDL's connected check tells without touching the
    /// message of a handle it knows.
    fn result(self: *Joystick, succeeded: bool) DeviceError!void {
        if (succeeded) return;
        // Neither question changes SDL's message: on a handle SDL knows
        // they set none, and on one it does not they set the
        // invalid-parameter message the failed call set already.
        if (c.joystick.SDL_JoystickConnected(self.toRaw())) return error.SdlFailed;
        // Not connected: gone, or a handle SDL does not know (ID 0).
        if (c.joystick.SDL_GetJoystickID(self.toRaw()) == 0) return error.SdlFailed;
        return error.Disconnected;
    }
};

/// Whether a joystick is connected. Any thread may call it.
pub fn has() bool {
    return c.joystick.SDL_HasJoystick();
}

/// The joysticks connected now, gamepads among them, empty when there are
/// none or the joystick subsystem is not running. Free the list with
/// `deinit`. Fails only without memory for it. Any thread may call it.
pub fn getJoysticks() Error!ownership.Owned([]const Id) {
    var count: c_int = 0;
    const array = try err.nonNull(c.joystick.SDL_GetJoysticks(&count));
    return .adopt(ownership.idSlice(Id, array, count));
}

/// The open joystick with player index `index`, or null when no open
/// joystick has it. This is a lookup: whoever opened it closes it. Any
/// thread may call it.
pub fn getFromPlayerIndex(index: usize) ?*Joystick {
    return .fromRawOptional(c.joystick.SDL_GetJoystickFromPlayerIndex(ownership.toIndex(index)));
}

/// Reads every open joystick's state and queues its events, as an event
/// pump does when joystick events are on. Call it each frame when events
/// are not pumped, or joystick events are off. Any thread may call it;
/// SDL's drivers expect one thread to do it, the thread that pumps events.
/// On Linux with neither libudev nor libusb it allocates on every call
/// (docs/frame.md).
pub fn update() void {
    c.joystick.SDL_UpdateJoysticks();
}

/// Turns joystick events on or off. While they are on, an event pump
/// also updates the joysticks. Any thread may call it.
pub fn setEventsEnabled(enabled: bool) void {
    c.joystick.SDL_SetJoystickEventsEnabled(enabled);
}

/// Whether joystick events are on. Any thread may call it.
pub fn eventsEnabled() bool {
    return c.joystick.SDL_JoystickEventsEnabled();
}

/// SDL's joystick lock, held from `lock` until `unlock`, which must be
/// called on the thread that locked.
pub const Lock = struct {
    /// The thread that holds the lock.
    owner: thread_class.Owner,

    /// Releases the lock. Called off the thread that locked, it stops the
    /// program in safe builds, naming both threads: the OS would refuse
    /// the unlock, and SDL's own assertion would fire.
    pub fn unlock(self: Lock) void {
        self.owner.check();
        c.joystick.SDL_UnlockJoysticks();
    }
};

/// Takes SDL's joystick lock, which every joystick and gamepad call takes
/// on its own, so that several calls see one state: no update and no
/// other thread's call comes between them. It nests on one thread. Hold it
/// briefly: the thread that pumps events waits on it. Any thread may call
/// it.
pub fn lock() Lock {
    c.joystick.SDL_LockJoysticks();
    return .{ .owner = .current() };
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
fn knownId(comptime UsbId: type, value: u16) ?UsbId {
    return if (value == 0) null else @fromBackingInt(value);
}

/// SDL's connection state, its failure value as an error.
fn connectionState(state: c.joystick.SDL_JoystickConnectionState) Error!ConnectionState {
    return std.enums.fromInt(ConnectionState, state) orelse error.SdlFailed;
}

/// SDL's battery state and percent, its failure value as an error.
fn powerInfo(state: c.power.SDL_PowerState, percent: c_int) Error!PowerInfo {
    if (state == c.power.SDL_POWERSTATE_ERROR) return error.SdlFailed;
    return .{ .state = @fromBackingInt(state), .percent = if (percent < 0) null else percent };
}

/// A virtual joystick's touchpad, as SDL's
/// `SDL_VirtualJoystickTouchpadDesc`.
pub const VirtualTouchpadDesc = extern struct {
    /// How many fingers it tracks at once.
    nfingers: u16,
    padding: [3]u16 = .{ 0, 0, 0 },

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.joystick.SDL_VirtualJoystickTouchpadDesc;
};

/// A virtual joystick's sensor, as SDL's `SDL_VirtualJoystickSensorDesc`.
pub const VirtualSensorDesc = extern struct {
    /// Its kind.
    type: SensorType,
    /// How many readings it gives a second.
    rate: f32,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.joystick.SDL_VirtualJoystickSensorDesc;
};

/// What a virtual joystick has, for `attachVirtual`. SDL copies all of it,
/// the name and the lists included. It has at most 255 each of axes,
/// buttons, trackballs and hats, the most SDL's events can number.
pub const VirtualDesc = struct {
    /// Its kind. A `gamepad` gets a gamepad mapping from SDL, built from
    /// `button_mask` and `axis_mask`.
    type: Type = .unknown,
    /// Its USB vendor ID, or null for none.
    vendor_id: ?VendorId = null,
    /// Its USB product ID, or null for none.
    product_id: ?ProductId = null,
    /// How many axes it has.
    naxes: u16 = 0,
    /// How many buttons it has.
    nbuttons: u16 = 0,
    /// How many trackballs it has. SDL 3.4.22 keeps them but never gives
    /// them to the opened joystick (`VIRTUAL_JoystickOpen` sets its axes,
    /// buttons and hats only), so it reports no trackballs and their motion
    /// is never read; UPSTREAM.md.
    nballs: u16 = 0,
    /// How many hats it has.
    nhats: u16 = 0,
    /// Its touchpads.
    touchpads: []const VirtualTouchpadDesc = &.{},
    /// Its sensors.
    sensors: []const VirtualSensorDesc = &.{},
    /// For a gamepad, which gamepad buttons its buttons are: bit `n` for
    /// `gamepad.Button` value `n`, its buttons taking the set bits in
    /// order. 0 takes the first `nbuttons` gamepad buttons.
    button_mask: u32 = 0,
    /// For a gamepad, which gamepad axes its axes are, as `button_mask`
    /// does for buttons with `gamepad.Axis`. 0 takes the sticks and then
    /// the triggers, as many as `naxes` covers.
    axis_mask: u32 = 0,
    /// Its name, or null for SDL's name for its kind ("Virtual
    /// Controller" for a gamepad).
    name: ?[:0]const u8 = null,
};

/// A virtual joystick from `attachVirtual`. `detach` removes it.
pub const Virtual = struct {
    /// Its ID, as SDL reported it added.
    id: Id,

    /// Removes the virtual joystick, as unplugging a device does: SDL sends
    /// the removed events, and an open handle to it turns disconnected.
    /// SDL calls the context's `cleanup` before this returns, after which
    /// it makes no further call to the context. Fails when SDL has dropped
    /// it already (joysticks quit). Any thread may call it.
    pub fn detach(self: Virtual) Error!void {
        return err.ok(c.joystick.SDL_DetachVirtualJoystick(@backingInt(self.id)));
    }
};

/// The type of SDL's callback field `name` of `SDL_VirtualJoystickDesc`.
fn DescCallback(comptime name: []const u8) type {
    return @FieldType(c.joystick.SDL_VirtualJoystickDesc, name);
}

/// Attaches a virtual joystick with what `desc` describes, and returns it.
/// SDL reports it added, as a device plugged in; open it with
/// `Id.open` (or `gamepad.open`) and drive it with the
/// `Joystick.setVirtual*` calls.
///
/// `context` is null, or points to a value whose type has any of these
/// methods, each called by SDL with its joystick lock held:
///
/// - `pub fn update(self) void`, at each update of the open joystick,
///   before SDL reads its state, on the thread that updates;
/// - `pub fn setPlayerIndex(self, index: ?usize) void`, when its player
///   index is set, or cleared (null);
/// - `pub fn rumble(self, low: u16, high: u16) bool` and
///   `pub fn rumbleTriggers(self, left: u16, right: u16) bool`, when a
///   rumble starts or stops (0 for both);
/// - `pub fn setLed(self, red: u8, green: u8, blue: u8) bool`;
/// - `pub fn sendEffect(self, data: []const u8) bool`, with bytes valid
///   only during the call;
/// - `pub fn setSensorsEnabled(self, enabled: bool) bool`, when its first
///   sensor is enabled or its last disabled;
/// - `pub fn cleanup(self) void`, once, when SDL drops the joystick:
///   on `Virtual.detach`, when joysticks quit, or when the attach fails
///   after SDL copied `desc`.
///
/// Each runs on the thread making the call that leads to it. A method the
/// type lacks is a capability the joystick lacks: SDL fails the call, as
/// it does for a device without rumble, except a missing
/// `setSensorsEnabled`, which SDL takes as success. A bool result is the
/// device's answer: false fails the caller's call. `context` must stay
/// valid until SDL drops the joystick, which `cleanup` marks.
///
/// Fails with `error.TooLong` for more than 255 axes, buttons, trackballs or
/// hats, on which SDL's update would never end (UPSTREAM.md), and for more
/// touchpads or sensors than a `u16` counts. Fails too when SDL cannot
/// allocate the joystick: after copying `desc`, SDL calls `cleanup` then; on
/// its first allocation, it does not (SDL_virtualjoystick.c:151), and the
/// registration's count in safe builds stays (`callback.live`). Any thread
/// may call it.
pub fn attachVirtual(desc: VirtualDesc, context: anytype) (Error || err.TooLong)!Virtual {
    var raw = std.mem.zeroes(c.joystick.SDL_VirtualJoystickDesc);
    raw.version = @sizeOf(c.joystick.SDL_VirtualJoystickDesc);
    raw.type = aegis.int.cast(u16, @backingInt(desc.type)) catch return error.TooLong;
    raw.vendor_id = if (desc.vendor_id) |id| @backingInt(id) else 0;
    raw.product_id = if (desc.product_id) |id| @backingInt(id) else 0;
    raw.naxes = aegis.int.cast(u8, desc.naxes) catch return error.TooLong;
    raw.nbuttons = aegis.int.cast(u8, desc.nbuttons) catch return error.TooLong;
    raw.nballs = aegis.int.cast(u8, desc.nballs) catch return error.TooLong;
    raw.nhats = aegis.int.cast(u8, desc.nhats) catch return error.TooLong;
    raw.ntouchpads = aegis.int.cast(u16, desc.touchpads.len) catch return error.TooLong;
    raw.nsensors = aegis.int.cast(u16, desc.sensors.len) catch return error.TooLong;
    raw.button_mask = desc.button_mask;
    raw.axis_mask = desc.axis_mask;
    raw.name = ownership.cString(desc.name);
    raw.touchpads = mirror.cast([]const c.joystick.SDL_VirtualJoystickTouchpadDesc, desc.touchpads).ptr;
    raw.sensors = mirror.cast([]const c.joystick.SDL_VirtualJoystickSensorDesc, desc.sensors).ptr;
    if (@TypeOf(context) != @TypeOf(null)) {
        const Child = @typeInfo(@TypeOf(context)).pointer.child;
        const adapter = callback.view(VirtualAdapter(@TypeOf(context)), context);
        const cleanup = callback.stored(DescCallback("Cleanup"), "cleanup", adapter);
        raw.userdata = cleanup.userdata;
        raw.Cleanup = cleanup.function;
        if (@hasDecl(Child, "update")) raw.Update = callback.stored(DescCallback("Update"), "update", adapter).function;
        if (@hasDecl(Child, "setPlayerIndex")) raw.SetPlayerIndex = callback.stored(DescCallback("SetPlayerIndex"), "setPlayerIndex", adapter).function;
        if (@hasDecl(Child, "rumble")) raw.Rumble = callback.stored(DescCallback("Rumble"), "rumble", adapter).function;
        if (@hasDecl(Child, "rumbleTriggers")) raw.RumbleTriggers = callback.stored(DescCallback("RumbleTriggers"), "rumbleTriggers", adapter).function;
        if (@hasDecl(Child, "setLed")) raw.SetLED = callback.stored(DescCallback("SetLED"), "setLed", adapter).function;
        if (@hasDecl(Child, "sendEffect")) raw.SendEffect = callback.stored(DescCallback("SendEffect"), "sendEffect", adapter).function;
        if (@hasDecl(Child, "setSensorsEnabled")) raw.SetSensorsEnabled = callback.stored(DescCallback("SetSensorsEnabled"), "setSensorsEnabled", adapter).function;
        // SDL may call Cleanup before it returns, so the count starts first.
        _ = cleanup.commit();
    }
    const id = try err.nonZero(c.joystick.SDL_AttachVirtualJoystick(&raw));
    return .{ .id = @fromBackingInt(id) };
}

/// SDL's view of an `attachVirtual` context: SDL's callbacks, each handed
/// on to the context's method of the same name.
fn VirtualAdapter(comptime Context: type) type {
    return opaque {
        const Self = @This();
        const Child = @typeInfo(Context).pointer.child;

        fn context(self: *Self) Context {
            return callback.contextOf(Context, self);
        }

        /// SDL's `Update`.
        pub fn update(self: *Self) void {
            self.context().update();
        }

        /// SDL's `SetPlayerIndex`.
        pub fn setPlayerIndex(self: *Self, index: c_int) void {
            self.context().setPlayerIndex(playerIndex(index));
        }

        /// SDL's `Rumble`.
        pub fn rumble(self: *Self, low: u16, high: u16) bool {
            return self.context().rumble(low, high);
        }

        /// SDL's `RumbleTriggers`.
        pub fn rumbleTriggers(self: *Self, left: u16, right: u16) bool {
            return self.context().rumbleTriggers(left, right);
        }

        /// SDL's `SetLED`.
        pub fn setLed(self: *Self, red: u8, green: u8, blue: u8) bool {
            return self.context().setLed(red, green, blue);
        }

        /// SDL's `SendEffect`: SDL's pointer and size as the bytes, which
        /// SDL passes on from `sendEffect` unchecked; a negative size is
        /// refused.
        pub fn sendEffect(self: *Self, data: ?*const anyopaque, size: c_int) bool {
            const len = aegis.int.cast(usize, size) catch return false;
            if (len == 0) return self.context().sendEffect(&.{});
            return self.context().sendEffect(ownership.bytes(data orelse return false, len));
        }

        /// SDL's `SetSensorsEnabled`.
        pub fn setSensorsEnabled(self: *Self, enabled: bool) bool {
            return self.context().setSensorsEnabled(enabled);
        }

        /// SDL's `Cleanup`: the end of the registration.
        pub fn cleanup(self: *Self) void {
            callback.stored(DescCallback("Cleanup"), "cleanup", self).release();
            if (@hasDecl(Child, "cleanup")) self.context().cleanup();
        }
    };
}
