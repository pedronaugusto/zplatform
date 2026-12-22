//! Sensors (`SDL_sensor.h`): accelerometers and gyroscopes of the device
//! the program runs on, such as a phone or a handheld.
//!
//! A sensor in a game controller is the gamepad's, read through the gamepad
//! API, not here. Start the sensor subsystem (`zplatform.InitFlags.sensor`), list
//! the sensors with `getSensors`, open one by its ID, and read it each frame
//! with `Sensor.getData`; SDL also sends `events.SensorEvent` as it reads
//! them. Which platforms have sensors: Android, iOS, Windows (its sensor
//! API) and the web. SDL 3.4.22's desktop Linux and macOS have none, so
//! there `getSensors` is empty.
//!
//! Any thread may call any function here: SDL guards its sensor list and
//! each open sensor with one lock, which every call takes for itself
//! (`ci/ledger.zon`'s `sensor` family has the lines). Reading a sensor's
//! values takes that lock and copies them, and allocates nothing.

const c = @import("c.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const properties = @import("properties.zig");

const Error = err.Error;
const Properties = properties.Properties;

/// A sensor's ID, as SDL's `SDL_SensorID`. It names one sensor from when
/// SDL finds it until it is removed, and is never reused while the program
/// runs. 0 is no sensor. `events.SensorEvent.which` is one.
pub const SensorId = enum(c.sensor.SDL_SensorID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.sensor.SDL_SensorID;

    /// The sensor's name. Fails for an ID that names no sensor, and for a
    /// sensor whose driver reports no name, which SDL does not tell apart.
    ///
    /// The string is SDL's copy for the calling thread, allocated once per
    /// distinct name. It stays valid until the thread exits or SDL quits on
    /// it.
    pub fn getName(self: SensorId) Error![:0]const u8 {
        return ownership.borrowed(c.sensor.SDL_GetSensorNameForID(@backingInt(self))) orelse error.SdlFailed;
    }

    /// The kind of sensor. Fails for an ID that names no sensor.
    pub fn getType(self: SensorId) Error!SensorType {
        return typeOf(c.sensor.SDL_GetSensorTypeForID(@backingInt(self)));
    }

    /// The platform's own number for the kind of sensor (Android's
    /// `Sensor.getType()`, a Windows sensor type's index). Fails for an ID
    /// that names no sensor, which SDL reports as -1.
    pub fn getNonPortableType(self: SensorId) Error!c_int {
        return err.nonNegative(c.sensor.SDL_GetSensorNonPortableTypeForID(@backingInt(self)));
    }

    /// Opens the sensor. Fails for an ID that names no sensor. SDL counts
    /// opens: a sensor opened again is the same `*Sensor`, and it stays
    /// open until each open has its `close`.
    pub fn open(self: SensorId) Error!*Sensor {
        return .fromRaw(try err.nonNull(c.sensor.SDL_OpenSensor(@backingInt(self))));
    }

    /// The open sensor with this ID, or null when it is not open. This is a
    /// lookup: it does not open the sensor or count an open, so it is not
    /// the caller's to close.
    pub fn getSensor(self: SensorId) ?*Sensor {
        return .fromRawOptional(c.sensor.SDL_GetSensorFromID(@backingInt(self)));
    }
};

/// The kinds of sensor, as SDL's `SDL_SensorType`. A later SDL may add
/// kinds, so the enum is open.
///
/// SDL's `SDL_SENSOR_INVALID` is the failure the type getters return as an
/// error, and `SDL_SENSOR_COUNT` counts the kinds; neither names a sensor,
/// so neither is a field.
///
/// Accelerometers read three values, in m/s², with gravity
/// (`standard_gravity`) included: x to the right, y up and z out of the
/// screen, for a device held upright in its natural orientation.
/// Gyroscopes read three values, in radians per second: the rotation about
/// x (pitch), y (yaw) and z (roll), positive counter-clockwise looking down
/// the axis. The `_l` and `_r` kinds are a split controller's left and
/// right halves (Joy-Cons).
pub const SensorType = enum(c.sensor.SDL_SensorType) {
    /// A sensor SDL does not classify; `getNonPortableType` says what it is.
    unknown = c.sensor.SDL_SENSOR_UNKNOWN,
    /// An accelerometer.
    accel = c.sensor.SDL_SENSOR_ACCEL,
    /// A gyroscope.
    gyro = c.sensor.SDL_SENSOR_GYRO,
    /// The left half's accelerometer.
    accel_l = c.sensor.SDL_SENSOR_ACCEL_L,
    /// The left half's gyroscope.
    gyro_l = c.sensor.SDL_SENSOR_GYRO_L,
    /// The right half's accelerometer.
    accel_r = c.sensor.SDL_SENSOR_ACCEL_R,
    /// The right half's gyroscope.
    gyro_r = c.sensor.SDL_SENSOR_GYRO_R,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.sensor.SDL_SensorType;
    /// The `Sint32` a gamepad's sensor event holds the kind in, the same
    /// integer as `Raw` on every target (the ABI check proves it).
    pub const raw_also = .{@FieldType(c.events.SDL_GamepadSensorEvent, "sensor")};
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_SENSOR_";
    /// SDL's constants with the prefix and no field here: the failure
    /// value and the count of kinds.
    pub const raw_omitted = .{ "SDL_SENSOR_INVALID", "SDL_SENSOR_COUNT" };
};

/// Earth's standard gravity, in m/s²: what an accelerometer at rest reads
/// along the axis that points up.
pub const standard_gravity: f32 = c.sensor.SDL_STANDARD_GRAVITY;

/// An open sensor, as SDL's `SDL_Sensor`. The caller that opens one closes
/// it with `close`. Quitting the sensor subsystem closes every sensor, after
/// which none may be used.
pub const Sensor = opaque {
    /// SDL's type, which a `*Sensor` is a pointer to.
    pub const Raw = c.sensor.SDL_Sensor;

    /// The sensor SDL's pointer stands for.
    pub fn fromRaw(raw: *c.sensor.SDL_Sensor) *Sensor {
        return mirror.cast(*Sensor, raw);
    }

    /// The sensor SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.sensor.SDL_Sensor) ?*Sensor {
        return if (raw) |sensor| fromRaw(sensor) else null;
    }

    /// SDL's pointer for the sensor.
    pub fn toRaw(self: *Sensor) *c.sensor.SDL_Sensor {
        return mirror.cast(*c.sensor.SDL_Sensor, self);
    }

    /// The sensor's properties. SDL sets none of its own in 3.4.22; the
    /// group is the app's, made on the first call (which allocates) and
    /// destroyed when the sensor closes. Fails for a sensor that is not
    /// open.
    pub fn getProperties(self: *Sensor) Error!Properties {
        return @fromBackingInt(try err.nonZero(c.sensor.SDL_GetSensorProperties(self.toRaw())));
    }

    /// The sensor's name. Fails for a sensor that is not open, and for one
    /// whose driver reports no name, which SDL does not tell apart.
    ///
    /// The string is SDL's copy for the calling thread, allocated once per
    /// distinct name. It stays valid until the thread exits or SDL quits on
    /// it.
    pub fn getName(self: *Sensor) Error![:0]const u8 {
        return ownership.borrowed(c.sensor.SDL_GetSensorName(self.toRaw())) orelse error.SdlFailed;
    }

    /// The kind of sensor. Fails for a sensor that is not open.
    pub fn getType(self: *Sensor) Error!SensorType {
        return typeOf(c.sensor.SDL_GetSensorType(self.toRaw()));
    }

    /// The platform's own number for the kind of sensor. Fails for a sensor
    /// that is not open, which SDL reports as -1.
    pub fn getNonPortableType(self: *Sensor) Error!c_int {
        return err.nonNegative(c.sensor.SDL_GetSensorNonPortableType(self.toRaw()));
    }

    /// The sensor's ID. Fails for a sensor that is not open.
    pub fn getId(self: *Sensor) Error!SensorId {
        return @fromBackingInt(try err.nonZero(c.sensor.SDL_GetSensorID(self.toRaw())));
    }

    /// Copies the sensor's latest values into `values`, as SDL last read
    /// them: an accelerometer and a gyroscope have three, in the units
    /// `SensorType` gives. SDL keeps 16 values a sensor and fills no more
    /// than that, or than `values` holds; a value the sensor does not have
    /// is 0. SDL reads the device as events are pumped (unless
    /// `SDL_HINT_AUTO_UPDATE_SENSORS` is off), or on `update`. The call
    /// takes SDL's sensor lock and copies, and allocates nothing. Fails for
    /// a sensor that is not open.
    pub fn getData(self: *Sensor, values: []f32) Error!void {
        return err.ok(c.sensor.SDL_GetSensorData(self.toRaw(), values.ptr, @min(values.len, kept_values)));
    }

    /// Closes the sensor: one open fewer, and the sensor goes when none is
    /// left. A sensor that is not open is ignored.
    pub fn close(self: *Sensor) void {
        c.sensor.SDL_CloseSensor(self.toRaw());
    }
};

/// The sensors SDL knows now, empty when there are none or the sensor
/// subsystem is not running. Free the list with `deinit`.
pub fn getSensors() Error!ownership.Owned([]const SensorId) {
    var count: c_int = 0;
    const array = try err.nonNull(c.sensor.SDL_GetSensors(&count));
    return .adopt(ownership.idSlice(SensorId, array, count));
}

/// Reads every open sensor and looks for sensors added or removed. SDL does
/// it itself as it pumps events, unless `SDL_HINT_AUTO_UPDATE_SENSORS` is
/// off; a program that reads sensors without pumping events calls this
/// first. It does nothing while the sensor subsystem is not running.
pub fn update() void {
    c.sensor.SDL_UpdateSensors();
}

/// The `SensorType` SDL returned, or a failure for its `SDL_SENSOR_INVALID`.
fn typeOf(raw: c.sensor.SDL_SensorType) Error!SensorType {
    if (raw == c.sensor.SDL_SENSOR_INVALID) return error.SdlFailed;
    return @fromBackingInt(raw);
}

/// The values SDL keeps for one sensor (`float data[16]`,
/// src/sensor/SDL_syssensor.h:40), so the most `getData` asks for: a
/// longer count changes nothing, and this one fits SDL's `int`.
const kept_values = 16;
