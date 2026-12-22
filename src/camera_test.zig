//! SDL has no virtual camera: its dummy driver lists none and opens none,
//! so these tests cover the mirrors, the drivers and every path with no
//! camera. An open camera's calls, frames included, are not tested here
//! (docs/testing.md).

const std = @import("std");
const c = @import("c.zig");
const camera = @import("camera.zig");
const err = @import("error.zig");
const events = @import("events.zig");
const init = @import("init.zig");
const mirror = @import("mirror.zig");
const headless = @import("testing/headless.zig");

const CameraId = camera.CameraId;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const flags: init.InitFlags = .{ .camera = true };

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    try expect(std.mem.find(u8, err.lastError(), needle) != null);
}

test "the camera mirrors are SDL's values, and the event's ID is the camera's" {
    try headless.setUp();
    try expectEqual(c.camera.SDL_CAMERA_POSITION_BACK_FACING, @backingInt(camera.Position.back_facing));
    try expectEqual(c.camera.SDL_CAMERA_PERMISSION_STATE_DENIED, @backingInt(camera.PermissionState.denied));
    try expectEqual(c.camera.SDL_CAMERA_PERMISSION_STATE_APPROVED, @backingInt(camera.PermissionState.approved));
    try expect(events.CameraId == CameraId);
    try expect(@FieldType(events.CameraDeviceEvent, "which") == CameraId);
    const spec: camera.CameraSpec = .{
        .format = .rgba32,
        .colorspace = .srgb,
        .width = 640,
        .height = 480,
        .framerate_numerator = 30,
        .framerate_denominator = 1,
    };
    const raw = mirror.cast(*const c.camera.SDL_CameraSpec, &spec);
    try expectEqual(@as(c_int, 480), raw.height);
    try expectEqual(@backingInt(spec.format), raw.format);
}

test "the drivers are listed, and the dummy driver runs headless with no camera" {
    try headless.setUp();
    const count = camera.getNumDrivers();
    try expect(count > 0);
    var dummy = false;
    for (0..@intCast(count)) |index| {
        dummy = dummy or std.mem.eql(u8, camera.getDriver(@intCast(index)).?, "dummy");
    }
    try expect(dummy);
    try expect(camera.getDriver(count) == null);
    try expect(camera.getDriver(-1) == null);

    try init.init(flags);
    defer init.quitSubSystem(flags);
    try expectEqualStrings("dummy", camera.getCurrentDriver().?);
    const cameras = try camera.getCameras();
    defer cameras.deinit();
    try expectEqual(@as(usize, 0), cameras.items.len);
}

test "an unknown camera fails each call, and nothing works with cameras stopped" {
    try headless.setUp();
    try expect(camera.getCurrentDriver() == null);
    try expectError(error.SdlFailed, camera.getCameras());
    try expectMessage("not initialized");

    try init.init(flags);
    defer init.quitSubSystem(flags);
    const unknown: CameraId = @fromBackingInt(0x7FFF_FFF0);
    try expectError(error.SdlFailed, unknown.getName());
    try expectEqual(camera.Position.unknown, unknown.getPosition());
    try expectError(error.SdlFailed, unknown.getSupportedFormats());
    try expectError(error.SdlFailed, unknown.open(null));
    try expectError(error.SdlFailed, unknown.open(.{
        .format = .rgba32,
        .colorspace = .srgb,
        .width = 64,
        .height = 64,
        .framerate_numerator = 30,
        .framerate_denominator = 1,
    }));
}
