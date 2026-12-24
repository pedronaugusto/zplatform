//! Touch devices and their fingers (`SDL_touch.h`).
//!
//! Touch input arrives as `events.TouchFingerEvent` and
//! `events.PinchFingerEvent`; this file lists the devices and reads which
//! fingers are down now. SDL also makes pointer events from touches, from
//! the mouse ID `touch_mouse_id`, and touch events from the mouse, from
//! the touch ID `mouse_touch_id`, as SDL's hints set.
//!
//! The video driver adds and removes the devices, so these functions report
//! none without video. Any thread may call them; SDL locks its touch state
//! for each call. Those that take a device's ID look it up in the list of
//! devices first and fail for one that is not there: given it, SDL has the
//! video driver reset every touch device (UPSTREAM.md).

const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const mouse = @import("mouse.zig");

const Error = err.Error;

/// A touch device's ID, as SDL's `SDL_TouchID`.
pub const Id = enum(c.touch.SDL_TouchID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.touch.SDL_TouchID;

    /// The device's name, or "" when it has none. Fails for an ID that
    /// names no device.
    ///
    /// The string is SDL's copy for the calling thread, allocated once per
    /// distinct name. It stays valid until the thread exits or SDL quits on
    /// it.
    pub fn getName(self: Id) Error![:0]const u8 {
        try self.expectDevice();
        return std.mem.span(try err.nonNull(c.touch.SDL_GetTouchDeviceName(@backingInt(self))));
    }

    /// The kind of device. Fails for an ID that names no device.
    pub fn getType(self: Id) Error!DeviceType {
        try self.expectDevice();
        const kind = c.touch.SDL_GetTouchDeviceType(@backingInt(self));
        if (kind == c.touch.SDL_TOUCH_DEVICE_INVALID) return error.SdlFailed;
        return @fromBackingInt(kind);
    }

    /// The fingers down on the device now: a copy SDL makes for the call,
    /// one block holding the list and the fingers both. The caller owns it:
    /// free it with `deinit`, after which the fingers are gone too. Fails
    /// for an ID that names no device.
    pub fn getFingers(self: Id) Error!ownership.Owned([]const *const Finger) {
        try self.expectDevice();
        var count: c_int = 0;
        const array = try err.nonNull(c.touch.SDL_GetTouchFingers(@backingInt(self), &count));
        return .adopt(mirror.cast([]const *const Finger, ownership.pointerSlice(array, count)));
    }

    /// Fails for an ID that names no device, which SDL must not be given.
    fn expectDevice(self: Id) Error!void {
        const devices = try getDevices();
        defer devices.deinit();
        if (std.mem.findScalar(Id, devices.items, self) != null) return;
        err.setError("ID {d} names no touch device", .{@backingInt(self)});
        return error.SdlFailed;
    }
};

/// A finger's ID on its touch device, as SDL's `SDL_FingerID`. It names
/// one touch from the finger's down event to its up event.
pub const FingerId = enum(c.touch.SDL_FingerID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.touch.SDL_FingerID;
};

/// The kind of a touch device, as SDL's `SDL_TouchDeviceType`. SDL's
/// `SDL_TOUCH_DEVICE_INVALID` is the failure `Id.getType` returns as
/// an error, not a kind, so it is no field.
pub const DeviceType = enum(c.touch.SDL_TouchDeviceType) {
    /// A touch screen: touches have window positions.
    direct = c.touch.SDL_TOUCH_DEVICE_DIRECT,
    /// A trackpad whose touches have absolute positions on the pad.
    indirect_absolute = c.touch.SDL_TOUCH_DEVICE_INDIRECT_ABSOLUTE,
    /// A trackpad whose touches move relative to the cursor.
    indirect_relative = c.touch.SDL_TOUCH_DEVICE_INDIRECT_RELATIVE,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.touch.SDL_TouchDeviceType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_TOUCH_DEVICE_";
    /// SDL's constants with the prefix and no field here: the failure
    /// value, which names no kind.
    pub const raw_omitted = .{"SDL_TOUCH_DEVICE_INVALID"};
};

/// A finger on a touch device, as SDL's `SDL_Finger`.
pub const Finger = extern struct {
    /// The finger's ID.
    id: FingerId,
    /// Its position on x, from 0 to 1 across the device or window.
    x: f32,
    /// Its position on y, from 0 to 1 down the device or window.
    y: f32,
    /// How hard it presses, from 0 to 1.
    pressure: f32,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.touch.SDL_Finger;
};

/// The mouse ID of the pointer events SDL makes from touches.
pub const touch_mouse_id: mouse.Id = @fromBackingInt(c.touch.SDL_TOUCH_MOUSEID);
/// The touch ID of the touch events SDL makes from the mouse.
pub const mouse_touch_id: Id = @fromBackingInt(c.touch.SDL_MOUSE_TOUCHID);

/// The touch devices SDL knows now. Free the list with `deinit`.
pub fn getDevices() Error!ownership.Owned([]const Id) {
    var count: c_int = 0;
    const array = try err.nonNull(c.touch.SDL_GetTouchDevices(&count));
    return .adopt(ownership.idSlice(Id, array, count));
}
