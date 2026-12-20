//! SDL_sensor.h, SDL 3.4.22.
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;

pub const SDL_Sensor = opaque {};
pub const SDL_SensorID = u32;

pub const SDL_STANDARD_GRAVITY: f32 = 9.80665;

pub const SDL_SensorType = c_int;
pub const SDL_SENSOR_INVALID: SDL_SensorType = -1;
pub const SDL_SENSOR_UNKNOWN: SDL_SensorType = 0;
pub const SDL_SENSOR_ACCEL: SDL_SensorType = 1;
pub const SDL_SENSOR_GYRO: SDL_SensorType = 2;
pub const SDL_SENSOR_ACCEL_L: SDL_SensorType = 3;
pub const SDL_SENSOR_GYRO_L: SDL_SensorType = 4;
pub const SDL_SENSOR_ACCEL_R: SDL_SensorType = 5;
pub const SDL_SENSOR_GYRO_R: SDL_SensorType = 6;
pub const SDL_SENSOR_COUNT: SDL_SensorType = 7;

pub extern fn SDL_GetSensors(count: ?*c_int) ?[*:0]SDL_SensorID;
pub extern fn SDL_GetSensorNameForID(instance_id: SDL_SensorID) ?[*:0]const u8;
pub extern fn SDL_GetSensorTypeForID(instance_id: SDL_SensorID) SDL_SensorType;
pub extern fn SDL_GetSensorNonPortableTypeForID(instance_id: SDL_SensorID) c_int;
pub extern fn SDL_OpenSensor(instance_id: SDL_SensorID) ?*SDL_Sensor;
pub extern fn SDL_GetSensorFromID(instance_id: SDL_SensorID) ?*SDL_Sensor;
pub extern fn SDL_GetSensorProperties(sensor: ?*SDL_Sensor) SDL_PropertiesID;
pub extern fn SDL_GetSensorName(sensor: ?*SDL_Sensor) ?[*:0]const u8;
pub extern fn SDL_GetSensorType(sensor: ?*SDL_Sensor) SDL_SensorType;
pub extern fn SDL_GetSensorNonPortableType(sensor: ?*SDL_Sensor) c_int;
pub extern fn SDL_GetSensorID(sensor: ?*SDL_Sensor) SDL_SensorID;
pub extern fn SDL_GetSensorData(sensor: ?*SDL_Sensor, data: ?[*]f32, num_values: c_int) bool;
pub extern fn SDL_CloseSensor(sensor: ?*SDL_Sensor) void;
pub extern fn SDL_UpdateSensors() void;
