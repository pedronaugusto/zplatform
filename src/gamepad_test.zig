const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const events = @import("events.zig");
const gamepad = @import("gamepad.zig");
const hints = @import("hints.zig");
const init = @import("init.zig");
const iostream = @import("iostream.zig");
const joystick = @import("joystick.zig");
const loadso = @import("loadso.zig");
const target = @import("target.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");
const input_libraries = @import("testing/input_libraries.zig");

const Event = events.Event;
const Gamepad = gamepad.Gamepad;
const GamepadAxis = gamepad.Axis;
const GamepadButton = gamepad.Button;
const GamepadType = gamepad.Type;
const JoystickId = joystick.Id;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const stop: init.InitFlags = .{ .gamepad = true };

/// Starts gamepads, with joysticks and events, and empties the queue;
/// `finish` stops them, which drops every virtual joystick.
fn start() !void {
    try headless.setUp();
    try init.init(stop);
    events.flush(.all);
}

fn finish() void {
    init.quitSubSystem(stop);
}

/// A gamepad handle no SDL call made; SDL refuses it by its table of live
/// objects, without reading through it.
fn invalidGamepad() *Gamepad {
    // safe: a pointer SDL looks up and never reads through; no gamepad lives there.
    return @ptrFromInt(@alignOf(usize));
}

const vendor: joystick.VendorId = @fromBackingInt(0x1234);
const product: joystick.ProductId = @fromBackingInt(0x9abc);

/// A gamepad with both sticks and triggers, the first 15 buttons (south to
/// dpad_right), a touchpad of two fingers, an accelerometer and a
/// gyroscope.
const pad: joystick.VirtualDesc = .{
    .type = .gamepad,
    .vendor_id = vendor,
    .product_id = product,
    .naxes = 6,
    .nbuttons = 15,
    .touchpads = &.{.{ .nfingers = 2 }},
    .sensors = &.{
        .{ .type = .accel, .rate = 100 },
        .{ .type = .gyro, .rate = 200 },
    },
    .name = "zplatform pad",
};

/// Takes the queued events.
fn drain(buffer: []Event) ![]Event {
    return events.take(buffer, .all);
}

/// The first queued event of `event_type` in `list`, or null.
fn find(list: []Event, event_type: events.EventType) ?*Event {
    for (list) |*event| {
        if (event.common.type == @backingInt(event_type)) return event;
    }
    return null;
}

/// A mapping for `guid` named `name` with `bindings`, as SDL's text.
fn mappingFor(buffer: []u8, guid: c.guid.SDL_GUID, name: []const u8, bindings: []const u8) ![:0]const u8 {
    return std.mem.printSentinel(buffer, "{s},{s},{s}", .{ &std.fmt.bytesToHex(guid.data, .lower), name, bindings }, 0);
}

test "a virtual gamepad gets a mapping, and its ID answers before it is opened" {
    try headless.setUp();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(pad, null);
    const id = virtual.id;

    try expect(gamepad.isGamepad(id));
    try expect(gamepad.has());
    const list = try gamepad.getGamepads();
    defer list.deinit();
    try expect(std.mem.findScalar(JoystickId, list.items, id) != null);
    const name = try gamepad.getNameForId(id);
    defer name.deinit();
    try expectEqualStrings("zplatform pad", name.items);
    try expectError(error.SdlFailed, gamepad.getPathForId(id));
    try expectEqual(vendor, gamepad.getVendorForId(id));
    try expectEqual(product, gamepad.getProductForId(id));
    try expectEqual(@as(?u16, null), gamepad.getProductVersionForId(id));
    try expectEqual(id.getGuid().data, gamepad.getGuidForId(id).data);
    try expectEqual(gamepad.getRealTypeForId(id), gamepad.getTypeForId(id));
    const mapping = gamepad.getMappingForId(id).?;
    defer mapping.deinit();
    try expect(std.mem.find(u8, mapping.items, "zplatform pad") != null);
    try expect(std.mem.find(u8, mapping.items, "a:b0") != null);
    const by_guid = try gamepad.getMappingForGuid(id.getGuid());
    by_guid.deinit();
    try expectEqual(@as(?*Gamepad, null), gamepad.getFromId(id));
    const index = gamepad.getPlayerIndexForId(id);
    try expectEqual(id.getPlayerIndex(), index);

    // A joystick with no mapping is no gamepad.
    const plain = try joystick.attachVirtual(.{ .type = .wheel, .naxes = 1 }, null);
    try expect(!gamepad.isGamepad(plain.id));
    try expectError(error.SdlFailed, gamepad.open(plain.id));
}

test "the list of gamepads is empty while joysticks are not running" {
    try headless.setUp();
    const list = try gamepad.getGamepads();
    defer list.deinit();
    try expectEqual(@as(usize, 0), list.items.len);
}

test "a gamepad's name read through its ID stays as it was when a mapping names it anew" {
    try headless.setUp();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(pad, null);
    const before = try gamepad.getNameForId(virtual.id);
    defer before.deinit();
    var text: [256]u8 = undefined;
    try gamepad.setMapping(virtual.id, try mappingFor(&text, virtual.id.getGuid(), "zplatform renamed", "a:b0,b:b1"));
    // SDL frees the name it kept for the gamepad as it reads the new one.
    const after = try gamepad.getNameForId(virtual.id);
    defer after.deinit();
    try expectEqualStrings("zplatform renamed", after.items);
    try expectEqualStrings("zplatform pad", before.items);
}

test "an open virtual gamepad answers every query" {
    try headless.setUp();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(pad, null);
    const id = virtual.id;
    const gp = try gamepad.open(id);
    try expectEqual(gp, try gamepad.open(id));
    gp.close();
    defer gp.close();

    try expectEqual(gp, gamepad.getFromId(id).?);
    try expectEqual(id, try gp.getId());
    const js = try gp.getJoystick();
    try expectEqual(js, id.getJoystick().?);
    try expect(gp.connected());
    try expectEqualStrings("zplatform pad", gp.getName().?);
    try expectEqual(@as(?[:0]const u8, null), gp.getPath());
    try expectEqual(gp.getRealType(), gp.getType());
    try expectEqual(gamepad.getTypeForId(id), gp.getType());
    try expectEqual(vendor, gp.getVendor());
    try expectEqual(product, gp.getProduct());
    try expectEqual(@as(?u16, null), gp.getProductVersion());
    try expectEqual(@as(?u16, null), gp.getFirmwareVersion());
    try expectEqual(@as(?[:0]const u8, null), gp.getSerial());
    try expectEqual(@as(?u64, null), gp.getSteamHandle());
    try expectEqual(joystick.ConnectionState.unknown, try gp.getConnectionState());
    const power = try gp.getPowerInfo();
    try expectEqual(joystick.PowerState.unknown, power.state);
    try expectEqual(@as(?c_int, null), power.percent);
    const props = try gp.getProperties();
    try expect(!props.get(.SDL_PROP_GAMEPAD_CAP_RUMBLE_BOOLEAN, false));
    try expectEqual(@as(?[:0]const u8, null), gp.getAppleSfSymbolsNameForButton(.south));
    try expectEqual(@as(?[:0]const u8, null), gp.getAppleSfSymbolsNameForAxis(.leftx));

    try gp.setPlayerIndex(3);
    try expectEqual(@as(?usize, 3), gp.getPlayerIndex());
    try expectEqual(@as(?usize, 3), gamepad.getPlayerIndexForId(id));
    try expectEqual(gp, gamepad.getFromPlayerIndex(3).?);
    try gp.setPlayerIndex(null);
    try expectEqual(@as(?usize, null), gp.getPlayerIndex());
    try expectEqual(@as(?*Gamepad, null), gamepad.getFromPlayerIndex(3));
    try expectEqual(@as(?*Gamepad, null), gamepad.getFromPlayerIndex(std.math.maxInt(usize)));
    try expectError(error.TooLong, gp.setPlayerIndex(std.math.maxInt(usize)));

    for (std.enums.values(GamepadAxis)) |axis| try expect(gp.hasAxis(axis));
    try expect(gp.hasButton(.south));
    try expect(gp.hasButton(.dpad_right));
    try expect(!gp.hasButton(.misc1));
    try expectEqual(gp.getType().getButtonLabel(.south), gp.getButtonLabel(.south));

    const mapping = gp.getMapping().?;
    defer mapping.deinit();
    try expect(std.mem.find(u8, mapping.items, "zplatform pad") != null);

    const bindings = try gp.getBindings();
    defer bindings.deinit();
    var axes: usize = 0;
    var buttons: usize = 0;
    for (bindings.items) |binding| switch (binding.output_type) {
        .axis => {
            axes += 1;
            try expect(std.enums.fromInt(GamepadAxis, binding.output.axis.axis) != null);
        },
        .button => {
            buttons += 1;
            try expect(std.enums.fromInt(GamepadButton, binding.output.button) != null);
        },
        else => return error.UnexpectedBinding,
    };
    try expectEqual(@as(usize, 6), axes);
    try expectEqual(@as(usize, 15), buttons);

    // Without rumble, LEDs or effects in the device, SDL refuses them.
    try expectError(error.SdlFailed, gp.rumble(1, 2, .fromMilliseconds(10)));
    try expectError(error.SdlFailed, gp.rumbleTriggers(1, 2, .fromMilliseconds(10)));
    try expectError(error.SdlFailed, gp.setLed(1, 2, 3));
    try expectError(error.SdlFailed, gp.sendEffect("effect"));
}

test "a handle SDL does not know fails each call that can fail" {
    try headless.setUp();
    try start();
    defer finish();
    const bad = invalidGamepad();
    try expectError(error.SdlFailed, bad.getId());
    try expectError(error.SdlFailed, bad.getJoystick());
    try expect(!bad.connected());
    try expectError(error.SdlFailed, bad.getProperties());
    try expectError(error.SdlFailed, bad.getConnectionState());
    try expectError(error.SdlFailed, bad.getPowerInfo());
    try expectError(error.SdlFailed, bad.getBindings());
    try expectError(error.SdlFailed, bad.getTouchpadFinger(0, 0));
    try expectError(error.SdlFailed, bad.setPlayerIndex(1));
    // Not connected, but no device of SDL's: a failure, not a disconnection,
    // and SDL's message is still the failed call's.
    try expectError(error.SdlFailed, bad.rumble(1, 2, .fromMilliseconds(10)));
    try expectEqualStrings("Parameter 'gamepad' is invalid", err.lastError());
    try expectError(error.SdlFailed, bad.setSensorEnabled(.accel, true));
    var data: [3]f32 = undefined;
    try expectError(error.SdlFailed, bad.getSensorData(.accel, &data));
    try expectEqual(@as(?[:0]const u8, null), bad.getName());
    try expectEqual(@as(i16, 0), bad.getAxis(.leftx));
    try expect(!bad.getButton(.south));
    try expectEqual(GamepadType.unknown, bad.getType());
}

test "a virtual gamepad's inputs read back through the gamepad and its joystick, with their events" {
    try headless.setUp();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(pad, null);
    const gp = try gamepad.open(virtual.id);
    defer gp.close();
    const js = try gp.getJoystick();
    var buffer: [64]Event = undefined;
    const added = try drain(&buffer);
    try expectEqual(virtual.id, find(added, .gamepad_added).?.gdevice.which);
    try expectEqual(virtual.id, find(added, .joystick_added).?.jdevice.which);

    // At rest a trigger reads 0 through the gamepad, and its joystick axis
    // the bottom of its range.
    gamepad.update();
    try expectEqual(@as(i16, 0), gp.getAxis(.left_trigger));
    try expectEqual(joystick.axis_min, js.getAxis(4));
    _ = try drain(&buffer);

    try js.setVirtualAxis(0, -20000);
    try js.setVirtualAxis(5, joystick.axis_max);
    try js.setVirtualButton(0, true);
    try js.setVirtualButton(12, true);
    gamepad.update();

    try expectEqual(@as(i16, -20000), gp.getAxis(.leftx));
    try expectEqual(@as(i16, -20000), js.getAxis(0));
    try expectEqual(joystick.axis_max, gp.getAxis(.right_trigger));
    try expect(gp.getButton(.south));
    try expect(gp.getButton(.dpad_down));
    try expect(!gp.getButton(.east));
    try expect(js.getButton(0));

    const queued = try drain(&buffer);
    var axis_seen = false;
    var trigger_seen = false;
    for (queued) |*event| switch (event.kind()) {
        .gamepad_axis_motion => |motion| {
            try expectEqual(virtual.id, motion.which);
            if (motion.getAxis() == .leftx) {
                try expectEqual(@as(i16, -20000), motion.value);
                axis_seen = true;
            }
            if (motion.getAxis() == .right_trigger) {
                try expectEqual(joystick.axis_max, motion.value);
                trigger_seen = true;
            }
        },
        else => {},
    };
    try expect(axis_seen and trigger_seen);
    const button = find(queued, .gamepad_button_down).?.gbutton;
    try expectEqual(virtual.id, button.which);
    try expectEqual(@as(?GamepadButton, .south), button.getButton());
    try expect(button.down);
    try expect(find(queued, .joystick_axis_motion) != null);
}

test "a virtual gamepad's touchpad and sensors read back, with their events" {
    try headless.setUp();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(pad, null);
    const gp = try gamepad.open(virtual.id);
    defer gp.close();
    const js = try gp.getJoystick();
    var buffer: [64]Event = undefined;
    _ = try drain(&buffer);

    try expectEqual(@as(usize, 1), gp.getNumTouchpads());
    try expectEqual(@as(usize, 2), gp.getNumTouchpadFingers(0));
    try expectEqual(@as(usize, 0), gp.getNumTouchpadFingers(1));
    try expectEqual(@as(usize, 0), gp.getNumTouchpadFingers(std.math.maxInt(usize)));
    try js.setVirtualTouchpad(0, 1, true, 0.25, 0.75, 0.5);
    try expectError(error.SdlFailed, js.setVirtualTouchpad(0, 2, true, 0, 0, 0));
    try expectError(error.SdlFailed, js.setVirtualTouchpad(1, 0, true, 0, 0, 0));

    try expect(gp.hasSensor(.accel));
    try expect(gp.hasSensor(.gyro));
    try expect(!gp.hasSensor(.gyro_l));
    try expectEqual(@as(?f32, 100), gp.getSensorDataRate(.accel));
    try expectEqual(@as(?f32, 200), gp.getSensorDataRate(.gyro));
    try expectEqual(@as(?f32, null), gp.getSensorDataRate(.gyro_l));
    try expect(!gp.sensorEnabled(.accel));
    try gp.setSensorEnabled(.accel, true);
    try expect(gp.sensorEnabled(.accel));
    try expectError(error.SdlFailed, gp.setSensorEnabled(.gyro_l, true));
    try js.sendVirtualSensorData(.accel, 1234, &.{ 1, 2, 3 });
    gamepad.update();

    const finger = try gp.getTouchpadFinger(0, 1);
    try expectEqual(gamepad.Finger{ .down = true, .x = 0.25, .y = 0.75, .pressure = 0.5 }, finger);
    try expect(!(try gp.getTouchpadFinger(0, 0)).down);
    try expectError(error.SdlFailed, gp.getTouchpadFinger(0, 2));
    try expectError(error.SdlFailed, gp.getTouchpadFinger(1, 0));
    try expectError(error.SdlFailed, gp.getTouchpadFinger(0, std.math.maxInt(usize)));
    try expectError(error.SdlFailed, gp.getTouchpadFinger(std.math.maxInt(usize), 0));

    var data: [4]f32 = @splat(-1);
    try gp.getSensorData(.accel, &data);
    try expectEqual([4]f32{ 1, 2, 3, -1 }, data);
    var two: [2]f32 = @splat(0);
    try gp.getSensorData(.accel, &two);
    try expectEqual([2]f32{ 1, 2 }, two);
    try expectError(error.SdlFailed, gp.getSensorData(.gyro_l, &data));

    const queued = try drain(&buffer);
    const touch = find(queued, .gamepad_touchpad_down).?.gtouchpad;
    try expectEqual(virtual.id, touch.which);
    try expectEqual(@as(i32, 0), touch.touchpad);
    try expectEqual(@as(i32, 1), touch.finger);
    try expectEqual(@as(f32, 0.25), touch.x);
    try expectEqual(@as(f32, 0.75), touch.y);
    const reading = find(queued, .gamepad_sensor_update).?.gsensor;
    try expectEqual(@import("sensor.zig").Type.accel, reading.sensor);
    try expectEqual([3]f32{ 1, 2, 3 }, reading.data);
    try expectEqual(@as(u64, 1234), reading.sensor_timestamp);

    try gp.setSensorEnabled(.accel, false);
    try expect(!gp.sensorEnabled(.accel));
}

/// A stream that gives its text and then fails.
const Broken = struct {
    text: []const u8,
    at: usize = 0,
    calls: u32 = 0,
    closes: u32 = 0,

    pub fn read(self: *Broken, buffer: []u8) iostream.ReadResult {
        self.calls += 1;
        const count = @min(buffer.len, self.text.len - self.at);
        // The bound on the calls ends a load that took the failure for a wait.
        if (count == 0) return if (self.calls > 1000) .end else .failed;
        @memcpy(buffer[0..count], self.text[self.at..][0..count]);
        self.at += count;
        return .{ .bytes = count };
    }

    pub fn close(self: *Broken) bool {
        self.closes += 1;
        return true;
    }
};

test "mappings: added, replaced, refused, listed, read from a stream and a file, set per device and reloaded" {
    try headless.setUp();
    try start();
    defer finish();
    var text: [256]u8 = undefined;
    const guid: c.guid.SDL_GUID = .{ .data = .{ 0x03, 0, 0, 0, 0x5e, 0x04, 0, 0, 0x77, 0x77, 0, 0, 0, 0, 0, 0 } };
    const first = try mappingFor(&text, guid, "zplatform mapped", "a:b0,b:b1,leftx:a0,lefty:a1");
    try expect(try gamepad.addMapping(first));
    try expect(!try gamepad.addMapping(first));
    const read = try gamepad.getMappingForGuid(guid);
    try expect(std.mem.find(u8, read.items, "zplatform mapped") != null);
    read.deinit();
    try expectError(error.SdlFailed, gamepad.addMapping("not a mapping"));
    try expectError(error.SdlFailed, gamepad.getMappingForGuid(.{ .data = @splat(0xee) }));

    const all = try gamepad.getMappings();
    var found = false;
    for (0..all.len()) |index| found = found or std.mem.find(u8, all.at(index), "zplatform mapped") != null;
    all.deinit();
    try expect(found);

    // A line counts only with a platform field naming this platform
    // (SDL_gamepad.c:2398); macOS also takes SDL 2's name for it.
    const lines =
        \\03000000aaaa0000bbbb000000000000,zplatform io one,a:b0,platform:macOS,
        \\03000000aaaa0000cccc000000000000,zplatform io two,a:b0,platform:Mac OS X,
        \\03000000aaaa0000dddd000000000000,zplatform io three,a:b0,platform:Linux,
        \\03000000aaaa0000eeee000000000000,zplatform io four,a:b0,platform:Windows,
        \\03000000aaaa0000ffff000000000000,zplatform io five,a:b0,
        \\03000000aaaa0000abcd000000000000,zplatform io six,a:b0,platform:iOS,
        \\
    ;
    // A stream that fails after whole lines adds none of them; one it added
    // would lower the count below.
    var broken: Broken = .{ .text = lines };
    const broken_io = try iostream.IoStream.open(&broken);
    try expectError(error.SdlFailed, gamepad.addMappingsFromIo(broken_io));
    try expectEqual(@as(u32, 0), broken.closes);
    try broken_io.close();
    const io = try iostream.IoStream.fromConstMem(lines);
    defer io.close() catch {};
    const counted: usize = switch (builtin.target.os.tag) {
        .macos => 2,
        .ios, .linux, .windows => 1,
        else => @compileError("count the lines above that name this platform"),
    };
    try expectEqual(counted, try gamepad.addMappingsFromIo(io));
    try expectError(error.SdlFailed, gamepad.addMappingsFromFile("zplatform-no-such-mappings.txt"));
    const path = ".zig-cache/zplatform-gamepad-mappings.txt";
    try iostream.saveFile(path, lines);
    defer _ = c.filesystem.SDL_RemovePath(path);
    // Known already, they are replaced, which SDL does not count.
    try expectEqual(@as(usize, 0), try gamepad.addMappingsFromFile(path));

    // A device's own mapping, which an open gamepad takes at once.
    const virtual = try joystick.attachVirtual(pad, null);
    const gp = try gamepad.open(virtual.id);
    const js = try gp.getJoystick();
    var buffer: [64]Event = undefined;
    _ = try drain(&buffer);
    const swapped = try mappingFor(&text, virtual.id.getGuid(), "zplatform swapped", "a:b1,b:b0,leftx:a0,lefty:a1");
    try gamepad.setMapping(virtual.id, swapped);
    const queued = try drain(&buffer);
    try expectEqual(virtual.id, find(queued, .gamepad_remapped).?.gdevice.which);
    try expectEqualStrings("zplatform swapped", gp.getName().?);
    const now = gp.getMapping().?;
    try expect(std.mem.find(u8, now.items, "zplatform swapped") != null);
    now.deinit();
    try js.setVirtualButton(1, true);
    gamepad.update();
    try expect(gp.getButton(.south));
    try expect(!gp.getButton(.east));
    try expect(!gp.hasButton(.north));
    try expectError(error.SdlFailed, gamepad.setMapping(@fromBackingInt(0x7fff_fff0), swapped));

    // Reloading drops what the app added. It needs every gamepad closed:
    // SDL frees the mapping an open one reads (UPSTREAM.md), so the
    // wrapper refuses while one is open (the next test).
    gp.close();
    try gamepad.reloadMappings();
    try expectError(error.SdlFailed, gamepad.getMappingForGuid(guid));
    const again = try gamepad.open(virtual.id);
    again.close();

    // Null is SDL's empty mapping: still a gamepad, named as its joystick,
    // with nothing mapped.
    try gamepad.setMapping(virtual.id, null);
    try expect(gamepad.isGamepad(virtual.id));
    const empty = try gamepad.open(virtual.id);
    defer empty.close();
    try expectEqualStrings("zplatform pad", empty.getName().?);
    const none = try empty.getBindings();
    defer none.deinit();
    try expectEqual(@as(usize, 0), none.items.len);
    try expect(!empty.hasButton(.south));
}

test "a mapping set for one of two joysticks of a GUID is the other's too" {
    try headless.setUp();
    try start();
    defer finish();
    const first = try joystick.attachVirtual(pad, null);
    const second = try joystick.attachVirtual(pad, null);
    try expectEqual(first.id.getGuid(), second.id.getGuid());
    const other = try gamepad.open(second.id);
    defer other.close();
    var buffer: [64]Event = undefined;
    _ = try drain(&buffer);
    var text: [256]u8 = undefined;
    try gamepad.setMapping(first.id, try mappingFor(&text, first.id.getGuid(), "zplatform both", "a:b1,b:b0"));
    const queued = try drain(&buffer);
    var remapped: usize = 0;
    for (queued) |event| {
        if (event.common.type == @backingInt(events.EventType.gamepad_remapped) and event.gdevice.which == second.id) remapped += 1;
    }
    try expectEqual(@as(usize, 1), remapped);
    try expectEqualStrings("zplatform both", other.getName().?);
    try gamepad.setMapping(first.id, null);
    try expect(!other.hasButton(.south));
}

test "the user's mapping comes before the app's, and a mapping its hint field turns off is not added" {
    try headless.setUp();
    const guid: c.guid.SDL_GUID = .{ .data = .{ 0x03, 0, 0, 0, 0x5e, 0x04, 0, 0, 0x78, 0x78, 0, 0, 0, 0, 0, 0 } };
    const off: c.guid.SDL_GUID = .{ .data = .{ 0x03, 0, 0, 0, 0x5e, 0x04, 0, 0, 0x79, 0x79, 0, 0, 0, 0, 0, 0 } };
    var text: [256]u8 = undefined;
    try hints.set(c.hints.SDL_HINT_GAMECONTROLLERCONFIG, try mappingFor(&text, guid, "zplatform user", "a:b0"), .{ .priority = .override });
    defer _ = c.hints.SDL_ResetHint(c.hints.SDL_HINT_GAMECONTROLLERCONFIG);
    try start();
    defer finish();
    try expect(!try gamepad.addMapping(try mappingFor(&text, guid, "zplatform app", "a:b1")));
    const kept = try gamepad.getMappingForGuid(guid);
    defer kept.deinit();
    try expect(std.mem.find(u8, kept.items, "zplatform user") != null);
    try expect(!try gamepad.addMapping(try mappingFor(&text, off, "zplatform off", "a:b0,hint:ZPLATFORM_NO_SUCH_HINT:=0,")));
    try expectError(error.SdlFailed, gamepad.getMappingForGuid(off));
}

test "a mapping with nothing after its name is refused, and a file's line of one is skipped" {
    try headless.setUp();
    try start();
    defer finish();
    const guid: c.guid.SDL_GUID = .{ .data = .{ 0x03, 0, 0, 0, 0xaa, 0xaa, 0, 0, 0xab, 0xab, 0, 0, 0, 0, 0, 0 } };
    const virtual = try joystick.attachVirtual(pad, null);
    var text: [256]u8 = undefined;
    for ([_][]const u8{ "", " \r\n" }) |fields| {
        const mapping = try mappingFor(&text, guid, "zplatform bare", fields);
        try expectError(error.SdlFailed, gamepad.addMapping(mapping));
        try expect(std.mem.find(u8, err.lastError(), "has nothing after its name") != null);
        try expectError(error.SdlFailed, gamepad.setMapping(virtual.id, mapping));
    }
    // SDL finds the platform field anywhere in a line, in the name too.
    const line = try mappingFor(&text, guid, "platform:" ++ switch (builtin.target.os.tag) {
        .macos => "macOS",
        .ios => "iOS",
        .linux => if (target.android) "Android" else "Linux",
        .windows => "Windows",
        else => @compileError("name this platform as SDL_GetPlatform does"),
    }, "\n");
    const io = try iostream.IoStream.fromConstMem(line);
    defer io.close() catch {};
    try expectEqual(@as(usize, 0), try gamepad.addMappingsFromIo(io));
    try expectError(error.SdlFailed, gamepad.getMappingForGuid(guid));
}

test "reloadMappings refuses while a gamepad is open, and every handle stays as it was" {
    try headless.setUp();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(pad, null);

    // An open that fails counts nothing, and neither does a close of a
    // handle opened through the raw layer: the count stays at 0.
    try expectError(error.SdlFailed, gamepad.open(@fromBackingInt(0x7fff_fff0)));
    Gamepad.fromRaw(try err.nonNull(c.gamepad.SDL_OpenGamepad(@backingInt(virtual.id)))).close();
    try gamepad.reloadMappings();

    var text: [256]u8 = undefined;
    const guid = virtual.id.getGuid();
    _ = try gamepad.addMapping(try mappingFor(&text, guid, "zplatform kept", "a:b0,b:b1,leftx:a0,lefty:a1"));
    const gp = try gamepad.open(virtual.id);
    try expectError(error.GamepadsOpen, gamepad.reloadMappings());
    // SDL was not called: the app's mapping, and the name the gamepad
    // reads from it, are as they were.
    try expectEqualStrings("zplatform kept", gp.getName().?);
    (try gamepad.getMappingForGuid(guid)).deinit();

    // Opened twice and closed once, it is still open.
    const same = try gamepad.open(virtual.id);
    try expect(same == gp);
    same.close();
    try expectError(error.GamepadsOpen, gamepad.reloadMappings());
    try expectEqualStrings("zplatform kept", gp.getName().?);
    const mapping = gp.getMapping().?;
    try expect(std.mem.find(u8, mapping.items, "zplatform kept") != null);
    mapping.deinit();

    // The remedy: close, reload, open again. The app's mapping is gone, and
    // the virtual joystick's own takes its place, named as the joystick.
    gp.close();
    try gamepad.reloadMappings();
    const reopened = try gamepad.open(virtual.id);
    defer reopened.close();
    try expectEqualStrings("zplatform pad", reopened.getName().?);
}

test "names convert to and from the strings mappings use" {
    try headless.setUp();
    try expectEqual(GamepadType.ps5, GamepadType.fromString("ps5"));
    try expectEqual(GamepadType.xbox360, GamepadType.fromString("XBOX360"));
    try expectEqual(GamepadType.unknown, GamepadType.fromString("no such pad"));
    try expectEqualStrings("ps5", GamepadType.ps5.getString().?);
    try expectEqual(@as(?[:0]const u8, null), GamepadType.unknown.getString());
    for (std.enums.values(GamepadType)) |kind| {
        if (kind.getString()) |name| try expectEqual(kind, GamepadType.fromString(name));
    }

    try expectEqual(GamepadButton.south, GamepadButton.fromString("a").?);
    try expectEqual(GamepadButton.dpad_up, GamepadButton.fromString("dpup").?);
    try expectEqual(@as(?GamepadButton, null), GamepadButton.fromString("no such button"));
    try expectEqualStrings("a", GamepadButton.south.getString().?);
    for (std.enums.values(GamepadButton)) |button| {
        try expectEqual(button, GamepadButton.fromString(button.getString().?).?);
    }

    try expectEqual(GamepadAxis.left_trigger, GamepadAxis.fromString("lefttrigger").?);
    try expectEqual(@as(?GamepadAxis, null), GamepadAxis.fromString("no such axis"));
    try expectEqualStrings("leftx", GamepadAxis.leftx.getString().?);
    for (std.enums.values(GamepadAxis)) |axis| {
        try expectEqual(axis, GamepadAxis.fromString(axis.getString().?).?);
    }

    try expectEqual(gamepad.ButtonLabel.a, GamepadType.xbox360.getButtonLabel(.south));
    try expectEqual(gamepad.ButtonLabel.cross, GamepadType.ps5.getButtonLabel(.south));
    try expectEqual(gamepad.ButtonLabel.triangle, GamepadType.ps4.getButtonLabel(.north));
    try expectEqual(gamepad.ButtonLabel.unknown, GamepadType.ps5.getButtonLabel(.back));
    try expectEqual(@as(usize, 26), GamepadButton.count);
    try expectEqual(@as(usize, 6), GamepadAxis.count);
}

/// A virtual gamepad's device, with rumble, an LED and sensors.
const Device = struct {
    low: u16 = 0,
    led: [3]u8 = .{ 0, 0, 0 },
    sensors_enabled: ?bool = null,
    cleanups: u32 = 0,

    pub fn rumble(self: *Device, low: u16, high: u16) bool {
        _ = high;
        self.low = low;
        return true;
    }
    pub fn rumbleTriggers(_: *Device, _: u16, _: u16) bool {
        return true;
    }
    pub fn setLed(self: *Device, red: u8, green: u8, blue: u8) bool {
        self.led = .{ red, green, blue };
        return true;
    }
    pub fn sendEffect(_: *Device, data: []const u8) bool {
        return data.len != 0;
    }
    pub fn setSensorsEnabled(self: *Device, enabled: bool) bool {
        self.sensors_enabled = enabled;
        return true;
    }
    pub fn cleanup(self: *Device) void {
        self.cleanups += 1;
    }
};

test "a gamepad's rumble, LED, effects and sensors reach the device" {
    try headless.setUp();
    try start();
    defer finish();
    var device: Device = .{};
    const virtual = try joystick.attachVirtual(pad, &device);
    const gp = try gamepad.open(virtual.id);
    defer gp.close();
    const props = try gp.getProperties();
    try expect(props.get(.SDL_PROP_GAMEPAD_CAP_RUMBLE_BOOLEAN, false));
    try expect(props.get(.SDL_PROP_GAMEPAD_CAP_RGB_LED_BOOLEAN, false));
    try gp.rumble(1000, 2000, .fromMilliseconds(100));
    try expectEqual(@as(u16, 1000), device.low);
    try gp.rumbleTriggers(1, 2, .fromMilliseconds(100));
    try gp.rumble(3000, 4000, null);
    try expectEqual(@as(u16, 3000), device.low);
    try gp.rumble(1, 2, .zero);
    try expectEqual(@as(u16, 0), device.low);
    try gp.rumbleTriggers(1, 2, null);
    try gp.rumbleTriggers(1, 2, .zero);
    try gp.setLed(7, 8, 9);
    try expectEqual([3]u8{ 7, 8, 9 }, device.led);
    try gp.sendEffect("go");
    try expectError(error.SdlFailed, gp.sendEffect(""));
    try gp.setSensorEnabled(.gyro, true);
    try expectEqual(@as(?bool, true), device.sensors_enabled);
    try gp.setSensorEnabled(.gyro, false);
    try expectEqual(@as(?bool, false), device.sensors_enabled);
}

test "a gamepad detached under an open handle is disconnected, and its calls say so" {
    try headless.setUp();
    try start();
    defer finish();
    var device: Device = .{};
    const live = callback.live();
    const virtual = try joystick.attachVirtual(pad, &device);
    const gp = try gamepad.open(virtual.id);
    defer gp.close();
    const js = try gp.getJoystick();
    // SDL takes the first value it sees of an axis as its rest, and
    // recentres to it when the device goes.
    try js.setVirtualAxis(0, 0);
    gamepad.update();
    try js.setVirtualAxis(0, 20000);
    try js.setVirtualButton(0, true);
    gamepad.update();
    try expectEqual(@as(i16, 20000), gp.getAxis(.leftx));
    var buffer: [64]Event = undefined;
    _ = try drain(&buffer);

    try virtual.detach();
    try expectEqual(@as(u32, 1), device.cleanups);
    try expectEqual(live, callback.live());
    try expect(!gp.connected());
    try expect(!js.connected());
    try expectError(error.Disconnected, gp.rumble(1, 2, .fromMilliseconds(10)));
    try expectError(error.Disconnected, gp.rumbleTriggers(1, 2, .fromMilliseconds(10)));
    try expectError(error.Disconnected, gp.setLed(9, 9, 9));
    try expectError(error.Disconnected, gp.sendEffect("x"));
    try expectError(error.Disconnected, gp.setSensorEnabled(.accel, true));
    try expectError(error.Disconnected, js.setVirtualButton(0, false));
    // The handle stays valid, at rest.
    try expectEqual(@as(i16, 0), gp.getAxis(.leftx));
    try expect(!gp.getButton(.south));
    try expectEqual(virtual.id, try gp.getId());
    try expectEqual(gp, gamepad.getFromId(virtual.id).?);

    const queued = try drain(&buffer);
    const removed = find(queued, .gamepad_removed).?;
    try expectEqual(virtual.id, removed.gdevice.which);
    try expectEqual(err.Recoverable.gamepad_removed, removed.recoverable().?);
    try expectEqual(err.Recoverable.joystick_removed, find(queued, .joystick_removed).?.recoverable().?);
}

test "gamepad events turn off and on" {
    try headless.setUp();
    try start();
    defer finish();
    try expect(gamepad.eventsEnabled());
    gamepad.setEventsEnabled(false);
    try expect(!gamepad.eventsEnabled());
    try expect(!events.enabled(.gamepad_axis_motion));
    gamepad.setEventsEnabled(true);
    try expect(gamepad.eventsEnabled());
}

/// One frame of a gamepad: update, then read the sticks, the triggers and
/// the buttons through the gamepad and its joystick.
const Frame = struct {
    gp: *Gamepad,
    js: *joystick.Joystick,
    sum: i32 = 0,

    pub fn run(self: *Frame) void {
        gamepad.update();
        for (std.enums.values(GamepadAxis)) |axis| self.sum +%= self.gp.getAxis(axis);
        for (std.enums.values(GamepadButton)) |button| self.sum +%= @intFromBool(self.gp.getButton(button));
        self.sum +%= self.js.getAxis(0);
        self.sum +%= @intFromBool(self.js.getButton(0));
    }
};

test "a frame's update and reads of an open gamepad allocate nothing" {
    try headless.requireSeam();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(pad, null);
    const gp = try gamepad.open(virtual.id);
    defer gp.close();
    const js = try gp.getJoystick();
    try js.setVirtualAxis(0, 20000);
    try js.setVirtualButton(0, true);
    var frame: Frame = .{ .gp = gp, .js = js };
    if (input_libraries.hidBackend(loadso)) {
        try allocation.expectNone(&frame);
    } else {
        // SDL tries to start HIDAPI again on every update (docs/frame.md).
        try expectError(error.Allocated, allocation.expectNone(&frame));
    }
    try expectEqual(@as(i16, 20000), gp.getAxis(.leftx));
}
