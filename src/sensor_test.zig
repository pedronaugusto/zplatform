const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const events = @import("events.zig");
const init = @import("init.zig");
const sensor = @import("sensor.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");

const Sensor = sensor.Sensor;
const SensorId = sensor.SensorId;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const flags: init.InitFlags = .{ .sensor = true };

/// A sensor no SDL call opened; SDL refuses it without reading through it.
fn invalidSensor() *Sensor {
    // safe: a pointer SDL looks up in its table of live objects and never reads through; no sensor lives there.
    return @ptrFromInt(@alignOf(usize));
}

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    try expect(std.mem.find(u8, err.lastError(), needle) != null);
}

test "the sensor kinds are SDL's values, and the event's ID is the sensor's" {
    try headless.setUp();
    try expectEqual(c.sensor.SDL_SENSOR_ACCEL, @backingInt(sensor.SensorType.accel));
    try expectEqual(c.sensor.SDL_SENSOR_GYRO_R, @backingInt(sensor.SensorType.gyro_r));
    const later: sensor.SensorType = @fromBackingInt(c.sensor.SDL_SENSOR_COUNT);
    try expect(std.enums.tagName(sensor.SensorType, later) == null);
    try expectEqual(@as(f32, 9.80665), sensor.standard_gravity);
    try expect(events.SensorId == SensorId);
    try expect(@FieldType(events.SensorEvent, "which") == SensorId);
}

test "with no sensor attached, the list is empty and an unknown ID fails each call" {
    try headless.setUp();
    try init.init(flags);
    defer init.quitSubSystem(flags);
    // SDL 3.4.22 builds only its dummy sensor driver on Linux and macOS,
    // so these hosts list none; a Windows host lists what its sensor API
    // reports, which must read back whole.
    const list = try sensor.getSensors();
    defer list.deinit();
    for (list.items) |id| {
        _ = try id.getName();
        _ = try id.getType();
        const opened = try id.open();
        defer opened.close();
        try expectEqual(id, try opened.getId());
        try expect(id.getSensor() != null);
        var values: [3]f32 = undefined;
        try opened.getData(&values);
    }

    const unknown: SensorId = @fromBackingInt(0x7fff_fff0);
    try expectError(error.SdlFailed, unknown.getName());
    try expectMessage("not found");
    try expectError(error.SdlFailed, unknown.getType());
    try expectError(error.SdlFailed, unknown.getNonPortableType());
    try expectError(error.SdlFailed, unknown.open());
    try expectMessage("not found");
    try expectEqual(@as(?*Sensor, null), unknown.getSensor());
    sensor.update();
}

test "a sensor that is not open fails each call, and closing it does nothing" {
    try headless.setUp();
    try init.init(flags);
    defer init.quitSubSystem(flags);
    const closed = invalidSensor();
    try expectError(error.SdlFailed, closed.getProperties());
    try expectMessage("sensor");
    try expectError(error.SdlFailed, closed.getName());
    try expectError(error.SdlFailed, closed.getType());
    try expectError(error.SdlFailed, closed.getNonPortableType());
    try expectError(error.SdlFailed, closed.getId());
    var values: [6]f32 = @splat(1);
    try expectError(error.SdlFailed, closed.getData(&values));
    try expectEqual(@as(f32, 1), values[0]);
    // A buffer longer than SDL keeps is no longer than SDL reads.
    var many: [64]f32 = undefined;
    try expectError(error.SdlFailed, closed.getData(&many));
    closed.close();
}

test "the sensor list and an update read nothing that is not there" {
    try headless.setUp();
    // Without the subsystem, SDL lists no sensor and updates nothing.
    const list = try sensor.getSensors();
    defer list.deinit();
    try expectEqual(@as(usize, 0), list.items.len);
    sensor.update();
}

const Update = struct {
    pub fn run(_: Update) void {
        sensor.update();
    }
};

test "updating the sensors, as each pump does, allocates nothing" {
    try headless.requireSeam();
    try init.init(flags);
    defer init.quitSubSystem(flags);
    try allocation.expectNone(Update{});
}
