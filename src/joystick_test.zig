const std = @import("std");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const events = @import("events.zig");
const init = @import("init.zig");
const joystick = @import("joystick.zig");
const loadso = @import("loadso.zig");
const timer = @import("timer.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");
const input_libraries = @import("testing/input_libraries.zig");

const Event = events.Event;
const Hat = joystick.Hat;
const Joystick = joystick.Joystick;
const JoystickId = joystick.Id;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const stop: init.InitFlags = .{ .joystick = true };

/// Starts joysticks, with events, and empties the queue; `finish` stops
/// them.
fn start() !void {
    try headless.setUp();
    try init.init(stop);
    events.flush(.all);
}

fn finish() void {
    init.quitSubSystem(stop);
}

/// A joystick handle no SDL call made; SDL refuses it by its table of live
/// objects, without reading through it.
fn invalidJoystick() *Joystick {
    // safe: a pointer SDL looks up and never reads through; no joystick lives there.
    return @ptrFromInt(@alignOf(usize));
}

const vendor: joystick.VendorId = @fromBackingInt(0x1234);
const product: joystick.ProductId = @fromBackingInt(0x5678);

/// A flight stick with two axes, four buttons, a hat and a trackball.
const stick: joystick.VirtualDesc = .{
    .type = .flight_stick,
    .vendor_id = vendor,
    .product_id = product,
    .naxes = 2,
    .nbuttons = 4,
    .nballs = 1,
    .nhats = 1,
    .name = "zplatform stick",
};

/// Takes the queued events, after an update has queued them.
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

test "hats are SDL's bits, and its diagonals are their combinations" {
    try headless.setUp();
    try expectEqual(c.joystick.SDL_HAT_UP, @backingInt(Hat{ .up = true }));
    try expectEqual(c.joystick.SDL_HAT_LEFT, @backingInt(Hat{ .left = true }));
    try expectEqual(c.joystick.SDL_HAT_CENTERED, @backingInt(Hat.centered));
    try expectEqual(c.joystick.SDL_HAT_RIGHTUP, @backingInt(Hat.right_up));
    try expectEqual(c.joystick.SDL_HAT_RIGHTDOWN, @backingInt(Hat.right_down));
    try expectEqual(c.joystick.SDL_HAT_LEFTUP, @backingInt(Hat.left_up));
    try expectEqual(c.joystick.SDL_HAT_LEFTDOWN, @backingInt(Hat.left_down));
    try expectEqual(@as(i16, -32768), joystick.axis_min);
    try expectEqual(@as(i16, 32767), joystick.axis_max);
}

test "a virtual joystick reads back through its ID before it is opened" {
    try headless.setUp();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(stick, null);

    const id = virtual.id;
    try expect(joystick.has());
    const list = try joystick.getJoysticks();
    defer list.deinit();
    try expect(std.mem.findScalar(JoystickId, list.items, id) != null);

    try expect(id.isVirtual());
    const name = try id.getName();
    defer name.deinit();
    try expectEqualStrings("zplatform stick", name.items);
    try expectError(error.SdlFailed, id.getPath());
    try expectEqual(@as(?usize, null), id.getPlayerIndex());
    try expectEqual(vendor, id.getVendor());
    try expectEqual(product, id.getProduct());
    try expectEqual(@as(?u16, null), id.getProductVersion());
    try expectEqual(joystick.Type.flight_stick, id.getType());
    const info = joystick.getGuidInfo(id.getGuid());
    try expectEqual(vendor, info.vendor);
    try expectEqual(product, info.product);
    try expectEqual(@as(?*Joystick, null), id.getJoystick());

    // An ID SDL does not know.
    const none: JoystickId = @fromBackingInt(0x7fff_fff0);
    try expect(!none.isVirtual());
    try expectError(error.SdlFailed, none.getName());
    try expectError(error.SdlFailed, none.open());
    try expectEqual(@as(?joystick.VendorId, null), none.getVendor());
    try expectEqual(@as(?joystick.ProductId, null), none.getProduct());
    try expectEqual(joystick.Type.unknown, none.getType());
    try expectEqual(@as([16]u8, @splat(0)), none.getGuid().data);
    const nothing = joystick.getGuidInfo(none.getGuid());
    try expectEqual(@as(?joystick.VendorId, null), nothing.vendor);
    try expectEqual(@as(?joystick.ProductId, null), nothing.product);
    try expectEqual(@as(u16, 0), nothing.version + nothing.crc16);

    try virtual.detach();
    try expect(!id.isVirtual());
    try expectError(error.SdlFailed, virtual.detach());
}

test "the list of joysticks is empty while joysticks are not running" {
    try headless.setUp();
    const list = try joystick.getJoysticks();
    defer list.deinit();
    try expectEqual(@as(usize, 0), list.items.len);
}

test "a joystick's name read through its ID outlives the joystick subsystem" {
    try headless.setUp();
    try start();
    const name = name: {
        defer finish();
        const virtual = try joystick.attachVirtual(stick, null);
        break :name try virtual.id.getName();
    };
    defer name.deinit();
    try expectEqualStrings("zplatform stick", name.items);
}

test "an open virtual joystick answers every query, and opens are counted" {
    try headless.setUp();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(stick, null);

    const js = try virtual.id.open();
    try expectEqual(js, try virtual.id.open());
    js.close();
    try expectEqual(js, virtual.id.getJoystick().?);
    defer js.close();

    try expectEqual(virtual.id, try js.getId());
    try expect(js.connected());
    try expectEqualStrings("zplatform stick", try js.getName());
    try expectError(error.SdlFailed, js.getPath());
    try expectEqual(vendor, js.getVendor());
    try expectEqual(product, js.getProduct());
    try expectEqual(@as(?u16, null), js.getProductVersion());
    try expectEqual(@as(?u16, null), js.getFirmwareVersion());
    try expectEqual(@as(?[:0]const u8, null), js.getSerial());
    try expectEqual(joystick.Type.flight_stick, js.getType());
    try expectEqual(virtual.id.getGuid().data, js.getGuid().data);
    try expectEqual(@as(usize, 2), try js.getNumAxes());
    try expectEqual(@as(usize, 4), try js.getNumButtons());
    try expectEqual(@as(usize, 1), try js.getNumHats());
    // SDL's virtual driver keeps the trackballs a desc declares but never
    // gives them to the joystick (SDL_virtualjoystick.c, VIRTUAL_JoystickOpen
    // sets axes, buttons and hats only): it reports none.
    try expectEqual(@as(usize, 0), try js.getNumBalls());
    try expectEqual(joystick.ConnectionState.unknown, try js.getConnectionState());
    const power = try js.getPowerInfo();
    try expectEqual(joystick.PowerState.unknown, power.state);
    try expectEqual(@as(?c_int, null), power.percent);
    const props = try js.getProperties();
    try expect(!props.get(.SDL_PROP_JOYSTICK_CAP_RUMBLE_BOOLEAN, false));

    try js.setPlayerIndex(2);
    try expectEqual(@as(?usize, 2), js.getPlayerIndex());
    try expectEqual(@as(?usize, 2), virtual.id.getPlayerIndex());
    try expectEqual(js, joystick.getFromPlayerIndex(2).?);
    try js.setPlayerIndex(null);
    try expectEqual(@as(?usize, null), js.getPlayerIndex());
    try expectEqual(@as(?*Joystick, null), joystick.getFromPlayerIndex(2));

    // A device without rumble, LEDs or effects refuses them.
    try expectError(error.SdlFailed, js.rumble(1, 2, .fromMilliseconds(10)));
    try expectError(error.SdlFailed, js.rumbleTriggers(1, 2, .fromMilliseconds(10)));
    try expectError(error.SdlFailed, js.setLed(1, 2, 3));
    try expectError(error.SdlFailed, js.sendEffect("effect"));
    // A stop has nothing to ask it for.
    try js.rumble(1, 2, .zero);
    try js.rumbleTriggers(1, 2, .zero);
}

test "a handle SDL does not know fails each call that can fail" {
    try headless.setUp();
    try start();
    defer finish();
    const bad = invalidJoystick();
    try expectError(error.SdlFailed, bad.getId());
    try expect(!bad.connected());
    try expectError(error.SdlFailed, bad.getProperties());
    try expectError(error.SdlFailed, bad.getName());
    try expectError(error.SdlFailed, bad.getNumAxes());
    try expectError(error.SdlFailed, bad.getNumBalls());
    try expectError(error.SdlFailed, bad.getNumHats());
    try expectError(error.SdlFailed, bad.getNumButtons());
    try expectError(error.SdlFailed, bad.getConnectionState());
    try expectError(error.SdlFailed, bad.getPowerInfo());
    try expectError(error.SdlFailed, bad.getBall(0));
    try expectError(error.SdlFailed, bad.setPlayerIndex(1));
    // Not connected, but no device of SDL's: a failure, not a disconnection,
    // and SDL's message is still the failed call's.
    try expectError(error.SdlFailed, bad.rumble(1, 2, .fromMilliseconds(10)));
    try expectEqualStrings("Parameter 'joystick' is invalid", err.lastError());
    try expectError(error.SdlFailed, bad.setVirtualAxis(0, 1));
    try expectEqual(@as(i16, 0), bad.getAxis(0));
    try expectEqual(Hat.centered, bad.getHat(0));
    try expect(!bad.getButton(0));
    try expectEqual(@as([16]u8, @splat(0)), bad.getGuid().data);
}

test "the virtual setters reach the reads and the events at the next update" {
    try headless.setUp();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(stick, null);
    const js = try virtual.id.open();
    defer js.close();
    var buffer: [64]Event = undefined;
    const added = try drain(&buffer);
    try expectEqual(virtual.id, find(added, .joystick_added).?.jdevice.which);

    // SDL takes the first value it sees of an axis as its rest, so the
    // device first reports its axes at rest.
    try js.setVirtualAxis(0, 0);
    joystick.update();
    _ = try drain(&buffer);

    try js.setVirtualAxis(0, 20000);
    try js.setVirtualButton(1, true);
    try js.setVirtualHat(0, Hat.right_up);
    try js.setVirtualBall(0, 3, -4);
    try expectEqual(@as(i16, 0), js.getAxis(0));
    joystick.update();

    try expectEqual(@as(i16, 20000), js.getAxis(0));
    try expectEqual(@as(i16, 0), js.getAxis(1));
    try expect(js.getButton(1));
    try expect(!js.getButton(0));
    try expectEqual(Hat.right_up, js.getHat(0));
    // The trackball SDL took but never gave the joystick (see above).
    try expectError(error.SdlFailed, js.getBall(0));
    try expectEqual(@as(?i16, 0), js.getAxisInitialState(0));

    const queued = try drain(&buffer);
    var moved = false;
    for (queued) |*event| switch (event.kind()) {
        .joystick_axis_motion => |motion| {
            try expectEqual(virtual.id, motion.which);
            moved = moved or (motion.axis == 0 and motion.value == 20000);
        },
        else => {},
    };
    try expect(moved);
    const button = find(queued, .joystick_button_down).?.jbutton;
    try expectEqual(@as(u8, 1), button.button);
    try expect(button.down);
    const hat = find(queued, .joystick_hat_motion).?.jhat;
    try expectEqual(Hat.right_up, hat.value);
    try expectEqual(@as(?*Event, null), find(queued, .joystick_ball_motion));

    // Past the last input: SDL refuses the setters and reads at rest.
    try expectError(error.SdlFailed, js.setVirtualAxis(2, 1));
    try expectError(error.SdlFailed, js.setVirtualButton(4, true));
    try expectError(error.SdlFailed, js.setVirtualHat(1, .{ .up = true }));
    try expectError(error.SdlFailed, js.setVirtualBall(1, 1, 1));
    try expectError(error.SdlFailed, js.setVirtualTouchpad(0, 0, true, 0, 0, 0));
    try expectError(error.SdlFailed, js.getBall(1));
    try expectEqual(@as(i16, 0), js.getAxis(2));
    try expect(!js.getButton(4));
    try expectEqual(Hat.centered, js.getHat(1));
    try expectEqual(@as(?i16, null), js.getAxisInitialState(2));
}

test "an index past int reads as past the end" {
    try headless.setUp();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(stick, null);
    const js = try virtual.id.open();
    defer js.close();
    const last_int: usize = std.math.maxInt(c_int);
    for ([_]usize{ last_int, last_int + 1, std.math.maxInt(usize) }) |index| {
        try expectEqual(@as(i16, 0), js.getAxis(index));
        try expect(!js.getButton(index));
        try expectEqual(Hat.centered, js.getHat(index));
        try expectEqual(@as(?i16, null), js.getAxisInitialState(index));
        try expectError(error.SdlFailed, js.getBall(index));
        try expectError(error.SdlFailed, js.setVirtualAxis(index, 1));
        try expectError(error.SdlFailed, js.setVirtualButton(index, true));
        try expectError(error.SdlFailed, js.setVirtualHat(index, .{ .up = true }));
        try expectError(error.SdlFailed, js.setVirtualBall(index, 1, 1));
        try expectError(error.SdlFailed, js.setVirtualTouchpad(index, index, true, 0, 0, 0));
        try expectEqual(@as(?*Joystick, null), joystick.getFromPlayerIndex(index));
        // A player index is stored, not looked up, so it is refused.
        try expectError(error.TooLong, js.setPlayerIndex(index));
    }
    try expectEqual(@as(?usize, null), js.getPlayerIndex());
}

/// A virtual joystick's device: it records what SDL asks of it.
const Device = struct {
    updates: u32 = 0,
    player_index: ?usize = null,
    low: u16 = 0,
    high: u16 = 0,
    left: u16 = 0,
    right: u16 = 0,
    led: [3]u8 = .{ 0, 0, 0 },
    effect: [8]u8 = @splat(0),
    effect_len: usize = 0,
    sensors_enabled: ?bool = null,
    cleanups: u32 = 0,
    /// What the device answers SDL.
    accepts: bool = true,

    /// The rumble it runs at: low, high, left trigger, right trigger.
    fn strengths(self: *const Device) [4]u16 {
        return .{ self.low, self.high, self.left, self.right };
    }

    pub fn update(self: *Device) void {
        self.updates += 1;
    }
    pub fn setPlayerIndex(self: *Device, index: ?usize) void {
        self.player_index = index;
    }
    pub fn rumble(self: *Device, low: u16, high: u16) bool {
        self.low = low;
        self.high = high;
        return self.accepts;
    }
    pub fn rumbleTriggers(self: *Device, left: u16, right: u16) bool {
        self.left = left;
        self.right = right;
        return self.accepts;
    }
    pub fn setLed(self: *Device, red: u8, green: u8, blue: u8) bool {
        self.led = .{ red, green, blue };
        return self.accepts;
    }
    pub fn sendEffect(self: *Device, data: []const u8) bool {
        self.effect_len = @min(data.len, self.effect.len);
        @memcpy(self.effect[0..self.effect_len], data[0..self.effect_len]);
        return self.accepts;
    }
    pub fn setSensorsEnabled(self: *Device, enabled: bool) bool {
        self.sensors_enabled = enabled;
        return self.accepts;
    }
    pub fn cleanup(self: *Device) void {
        self.cleanups += 1;
    }
};

test "a virtual joystick's callbacks see each call, and cleanup ends the registration" {
    try headless.setUp();
    try start();
    defer finish();
    const live = callback.live();
    var device: Device = .{};
    const virtual = try joystick.attachVirtual(stick, &device);
    if (live) |before| try expectEqual(before + 1, callback.live().?);

    const js = try virtual.id.open();
    const props = try js.getProperties();
    try expect(props.get(.SDL_PROP_JOYSTICK_CAP_RUMBLE_BOOLEAN, false));
    try expect(props.get(.SDL_PROP_JOYSTICK_CAP_TRIGGER_RUMBLE_BOOLEAN, false));
    try expect(props.get(.SDL_PROP_JOYSTICK_CAP_RGB_LED_BOOLEAN, false));

    const updates = device.updates;
    joystick.update();
    try expect(device.updates > updates);
    try js.rumble(100, 200, .fromMilliseconds(50));
    try expectEqual(@as(u16, 100), device.low);
    try expectEqual(@as(u16, 200), device.high);
    try js.rumbleTriggers(300, 400, .fromMilliseconds(50));
    try expectEqual(@as(u16, 300), device.left);
    try expectEqual(@as(u16, 400), device.right);
    try js.setLed(1, 2, 3);
    try expectEqual([3]u8{ 1, 2, 3 }, device.led);
    try js.sendEffect("abc");
    try expectEqualStrings("abc", device.effect[0..device.effect_len]);
    try js.sendEffect("");
    try expectEqual(@as(usize, 0), device.effect_len);
    try js.setPlayerIndex(1);
    try expectEqual(@as(?usize, 1), device.player_index);
    try js.setPlayerIndex(null);
    try expectEqual(@as(?usize, null), device.player_index);

    // The device's refusal is the call's failure.
    device.accepts = false;
    try expectError(error.SdlFailed, js.rumble(5, 6, .fromMilliseconds(50)));
    try expectError(error.SdlFailed, js.setLed(4, 5, 6));
    try expectError(error.SdlFailed, js.sendEffect("x"));
    device.accepts = true;

    js.close();
    try expectEqual(@as(u32, 0), device.cleanups);
    try virtual.detach();
    try expectEqual(@as(u32, 1), device.cleanups);
    try expectEqual(live, callback.live());
}

test "a rumble of zero or less stops, and half a millisecond is one" {
    try headless.setUp();
    try start();
    defer finish();
    var device: Device = .{};
    const virtual = try joystick.attachVirtual(stick, &device);
    const js = try virtual.id.open();
    defer js.close();

    // Null has no end.
    try js.rumble(100, 200, null);
    try js.rumbleTriggers(300, 400, null);
    timer.delay(.fromMilliseconds(5));
    joystick.update();
    try expectEqual([4]u16{ 100, 200, 300, 400 }, device.strengths());

    // SDL reads 0 as no end, which a duration never is.
    for ([_]std.Io.Duration{ .zero, .fromMilliseconds(-1) }) |none| {
        try js.rumble(100, 200, null);
        try js.rumbleTriggers(300, 400, null);
        try js.rumble(1, 2, none);
        try expectEqual([4]u16{ 0, 0, 300, 400 }, device.strengths());
        try js.rumbleTriggers(3, 4, none);
        try expectEqual([4]u16{ 0, 0, 0, 0 }, device.strengths());
    }

    // A part of a millisecond runs, and ends.
    try js.rumble(5, 6, .fromMicroseconds(500));
    try js.rumbleTriggers(7, 8, .fromMicroseconds(500));
    try expectEqual([4]u16{ 5, 6, 7, 8 }, device.strengths());
    timer.delay(.fromMilliseconds(5));
    joystick.update();
    try expectEqual([4]u16{ 0, 0, 0, 0 }, device.strengths());
}

test "joysticks quitting drop a virtual joystick, which cleanup reports, and detach then fails" {
    try headless.setUp();
    try start();
    const live = callback.live();
    var device: Device = .{};
    const virtual = try joystick.attachVirtual(stick, &device);
    finish();
    try expectEqual(@as(u32, 1), device.cleanups);
    try expectEqual(live, callback.live());
    try expectError(error.SdlFailed, virtual.detach());
}

test "a joystick detached under an open handle is disconnected, and its calls say so" {
    try headless.setUp();
    try start();
    defer finish();
    var device: Device = .{};
    const virtual = try joystick.attachVirtual(stick, &device);
    const js = try virtual.id.open();
    defer js.close();
    try js.setVirtualAxis(0, 0);
    joystick.update();
    try js.setVirtualAxis(0, 20000);
    joystick.update();
    try expectEqual(@as(i16, 20000), js.getAxis(0));
    var buffer: [64]Event = undefined;
    _ = try drain(&buffer);

    try virtual.detach();
    try expect(!js.connected());
    try expectEqual(@as(?bool, null), device.sensors_enabled);
    try expectError(error.Disconnected, js.rumble(1, 2, .fromMilliseconds(10)));
    try expectError(error.Disconnected, js.rumbleTriggers(1, 2, .fromMilliseconds(10)));
    try expectError(error.Disconnected, js.setLed(9, 9, 9));
    try expectError(error.Disconnected, js.sendEffect("x"));
    try expectError(error.Disconnected, js.setVirtualAxis(0, 1));
    try expectError(error.Disconnected, js.setVirtualButton(0, true));
    try expectError(error.Disconnected, js.setVirtualHat(0, .{ .up = true }));
    try expectError(error.Disconnected, js.setVirtualBall(0, 1, 1));
    try expectError(error.Disconnected, js.setVirtualTouchpad(0, 0, true, 0, 0, 0));
    try expectError(error.Disconnected, js.sendVirtualSensorData(.accel, 0, &.{ 1, 2, 3 }));
    // The handle stays valid, at rest.
    try expectEqual(@as(i16, 0), js.getAxis(0));
    try expectEqual(virtual.id, try js.getId());
    try expectEqual(js, virtual.id.getJoystick().?);

    const queued = try drain(&buffer);
    const removed = find(queued, .joystick_removed).?;
    try expectEqual(virtual.id, removed.jdevice.which);
    try expectEqual(err.Recoverable.joystick_removed, removed.recoverable().?);
}

test "attaching refuses more touchpads than SDL counts" {
    try headless.setUp();
    try start();
    defer finish();
    const many = try std.testing.allocator.alloc(joystick.VirtualTouchpadDesc, 1 << 16);
    defer std.testing.allocator.free(many);
    var desc = stick;
    desc.touchpads = many;
    var device: Device = .{};
    const live = callback.live();
    try expectError(error.TooLong, joystick.attachVirtual(desc, &device));
    try expectEqual(live, callback.live());
}

test "a virtual joystick has at most 255 inputs of a kind, and updates with that many" {
    try headless.setUp();
    try start();
    defer finish();
    inline for (.{ "naxes", "nbuttons", "nballs", "nhats" }) |field| {
        var desc = stick;
        @field(desc, field) = 256;
        try expectError(error.TooLong, joystick.attachVirtual(desc, null));
    }
    var desc = stick;
    desc.naxes = 255;
    desc.nbuttons = 255;
    desc.nballs = 255;
    desc.nhats = 255;
    const virtual = try joystick.attachVirtual(desc, null);
    const js = try virtual.id.open();
    defer js.close();
    try js.setVirtualButton(254, true);
    joystick.update();
    try expect(js.getButton(254));
}

test "the joystick lock nests on its thread, and the calls inside it run" {
    try headless.setUp();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(stick, null);
    const outer = joystick.lock();
    const inner = joystick.lock();
    const js = try virtual.id.open();
    try js.setVirtualButton(0, true);
    joystick.update();
    try expect(js.getButton(0));
    js.close();
    inner.unlock();
    outer.unlock();
}

test "joystick events turn off and on" {
    try headless.setUp();
    try start();
    defer finish();
    try expect(joystick.eventsEnabled());
    joystick.setEventsEnabled(false);
    try expect(!joystick.eventsEnabled());
    try expect(!events.enabled(.joystick_axis_motion));
    joystick.setEventsEnabled(true);
    try expect(joystick.eventsEnabled());
}

/// One frame of a joystick: update, then read every input.
const Frame = struct {
    js: *Joystick,
    sum: i32 = 0,

    pub fn run(self: *Frame) void {
        joystick.update();
        self.sum +%= self.js.getAxis(0);
        self.sum +%= self.js.getAxis(1);
        self.sum +%= @intFromBool(self.js.getButton(0));
        self.sum +%= @intFromBool(self.js.getButton(3));
        self.sum +%= @backingInt(self.js.getHat(0));
    }
};

test "a frame's update and reads of an open joystick allocate nothing" {
    try headless.requireSeam();
    try start();
    defer finish();
    const virtual = try joystick.attachVirtual(stick, null);
    const js = try virtual.id.open();
    defer js.close();
    try js.setVirtualAxis(0, 20000);
    try js.setVirtualButton(0, true);
    var frame: Frame = .{ .js = js };
    if (input_libraries.hidBackend(loadso)) {
        try allocation.expectNone(&frame);
    } else {
        // SDL tries to start HIDAPI again on every update (docs/frame.md).
        try expectError(error.Allocated, allocation.expectNone(&frame));
    }
    try expectEqual(@as(i16, 20000), js.getAxis(0));
}
