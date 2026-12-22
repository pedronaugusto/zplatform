const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const err = @import("error.zig");
const haptic = @import("haptic.zig");
const init = @import("init.zig");
const joystick = @import("joystick.zig");
const loadso = @import("loadso.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");
const input_libraries = @import("testing/input_libraries.zig");

const Effect = haptic.Effect;
const Features = haptic.Features;
const Haptic = haptic.Haptic;
const HapticId = haptic.Id;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

/// A device no SDL call opened; SDL refuses it without reading through it.
fn invalidHaptic() Haptic {
    // safe: a pointer SDL looks up in its table of live objects and never reads through; no device lives there.
    return .fromRaw(@ptrFromInt(@alignOf(usize)));
}

/// Starts `flags`, haptics among them. False on a Linux machine with no libudev,
/// once `init` has said so: there is nothing more to test there.
fn start(flags: init.InitFlags) !bool {
    if (input_libraries.udev(loadso)) {
        try init.init(flags);
        return true;
    }
    try expectError(error.SdlFailed, init.init(flags));
    return false;
}

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    try expect(std.mem.find(u8, err.lastError(), needle) != null);
}

test "features hold the effect kinds in their low bits, at SDL's positions" {
    try headless.setUp();
    const kinds: haptic.EffectTypes = .{ .sine = true, .leftright = true, .custom = true };
    try expectEqual(c.haptic.SDL_HAPTIC_SINE | c.haptic.SDL_HAPTIC_LEFTRIGHT | c.haptic.SDL_HAPTIC_CUSTOM, @backingInt(kinds));
    try expect(kinds.has(.sine) and kinds.has(.custom) and !kinds.has(.constant));
    const features: Features = .{ .effects = kinds, .gain = true, .pause = true };
    const raw: u32 = c.haptic.SDL_HAPTIC_SINE | c.haptic.SDL_HAPTIC_LEFTRIGHT | c.haptic.SDL_HAPTIC_CUSTOM |
        c.haptic.SDL_HAPTIC_GAIN | c.haptic.SDL_HAPTIC_PAUSE;
    try expectEqual(raw, @backingInt(features));
    const read: Features = @fromBackingInt(c.haptic.SDL_HAPTIC_STATUS | c.haptic.SDL_HAPTIC_RAMP);
    try expect(read.status and read.effects.ramp and !read.gain);
}

test "each kind of effect is written as a literal and reads back its type in SDL's place" {
    try headless.setUp();
    const effects = [_]Effect{
        .{ .constant = .{ .length = .fromRaw(200), .level = 0x6000 } },
        .{ .periodic = .{ .type = .triangle, .length = haptic.infinite_length, .period = 100, .magnitude = -0x4000 } },
        .{ .condition = .{ .type = .friction, .length = .fromRaw(1000), .right_sat = .{ 0xFFFF, 0, 0 } } },
        .{ .ramp = .{ .length = .fromRaw(300), .start = -0x7FFF, .end = 0x7FFF } },
        .{ .leftright = .{ .length = .fromRaw(250), .large_magnitude = 0x8000, .small_magnitude = 0x4000 } },
        .{ .custom = .{ .length = .fromRaw(50), .period = 10 } },
    };
    const kinds = [_]haptic.EffectType{ .constant, .triangle, .friction, .ramp, .leftright, .custom };
    for (&effects, kinds) |*effect, kind| {
        try expectEqual(kind, effect.type);
        const raw: *const c.haptic.SDL_HapticEffect = @ptrCast(effect);
        try expectEqual(@backingInt(kind), raw.type);
    }
    // The periodic literal reaches SDL's fields as written.
    const wave: *const c.haptic.SDL_HapticEffect = @ptrCast(&effects[1]);
    try expectEqual(c.haptic.SDL_HAPTIC_INFINITY, wave.periodic.length);
    try expectEqual(@as(i16, -0x4000), wave.periodic.magnitude);
    try expectEqual(c.haptic.SDL_HAPTIC_POLAR, wave.periodic.direction.type);
    try expectEqual(@as(u16, 0), wave.periodic.attack_length);
}

test "a custom effect's samples set its data, channels and count together" {
    try headless.setUp();
    var custom: haptic.Custom = .{ .length = .fromRaw(100), .period = 5 };
    var values = [_]u16{ 1, 2, 3, 4, 5, 6 };
    try custom.setData(2, &values);
    try expectEqual(@as(u8, 2), custom.channels);
    try expectEqual(@as(u16, 3), custom.samples);
    try expectEqual(@as(?[*]u16, &values), custom.data);
    try custom.setData(1, values[0..0]);
    try expectEqual(@as(u16, 0), custom.samples);
    var long: [0x10000]u16 = @splat(0);
    try expectError(error.TooLong, custom.setData(1, &long));
}

test "with no device attached, an unknown ID fails each call, and the mouse's answer is the backend's" {
    try headless.setUp();
    const flags: init.InitFlags = .{ .haptic = true };
    if (!try start(flags)) return;
    defer init.quitSubSystem(flags);
    // The machine's own force-feedback devices, if any, read back whole.
    const list = try haptic.getHaptics();
    defer list.deinit();
    for (list.items) |id| _ = try id.getName();

    const unknown: HapticId = @fromBackingInt(0x7fff_fff0);
    try expectError(error.SdlFailed, unknown.getName());
    try expectMessage("not found");
    try expectError(error.SdlFailed, unknown.open());
    try expectMessage("not found");
    try expectEqual(@as(?Haptic, null), unknown.getHaptic());

    if (builtin.target.os.tag == .macos) {
        // SDL 3.4.22's IOKit backend answers the first device, 0, when no
        // haptic mouse is attached, and SDL then opens ID 0, which names no
        // device (haptic.isMouseHaptic's doc comment).
        try expect(haptic.isMouseHaptic());
        try expectError(error.SdlFailed, haptic.openFromMouse());
        try expectMessage("Haptic device 0 not found");
    } else if (!haptic.isMouseHaptic()) {
        try expectError(error.SdlFailed, haptic.openFromMouse());
        try expectMessage("Mouse isn't a haptic device");
    }
}

/// A virtual joystick's rumble, counted.
const Rumbles = struct {
    calls: u32 = 0,

    fn rumble(userdata: ?*anyopaque, low: u16, high: u16) callconv(.c) bool {
        // safe: the userdata is the `Rumbles` the descriptor names.
        const self: *Rumbles = @ptrCast(@alignCast(userdata.?));
        self.calls += 1;
        _ = low;
        _ = high;
        return true;
    }
};

test "a virtual joystick with rumble has no haptic device: its rumble is the joystick's" {
    try headless.setUp();
    const flags: init.InitFlags = .{ .joystick = true, .haptic = true };
    if (!try start(flags)) return;
    defer init.quitSubSystem(flags);
    var rumbles: Rumbles = .{};
    var desc = std.mem.zeroes(c.joystick.SDL_VirtualJoystickDesc);
    desc.version = @sizeOf(c.joystick.SDL_VirtualJoystickDesc);
    desc.type = c.joystick.SDL_JOYSTICK_TYPE_GAMEPAD;
    desc.naxes = 2;
    desc.nbuttons = 4;
    desc.name = "zplatform haptic test";
    desc.userdata = &rumbles;
    desc.Rumble = Rumbles.rumble;
    const id = c.joystick.SDL_AttachVirtualJoystick(&desc);
    try expect(id != 0);
    defer _ = c.joystick.SDL_DetachVirtualJoystick(id);
    const opened = joystick.Joystick.fromRaw(c.joystick.SDL_OpenJoystick(id) orelse return error.SdlFailed);
    defer opened.close();

    try expect(!haptic.isJoystickHaptic(opened));
    try expectError(error.SdlFailed, haptic.openFromJoystick(opened));
    try expectMessage("isn't a haptic device");
    // The joystick's own rumble reaches the virtual device.
    try expect(c.joystick.SDL_RumbleJoystick(opened.toRaw(), 0x4000, 0x8000, 100));
    try expectEqual(@as(u32, 1), rumbles.calls);
}

test "a device that is not open fails each call, and closing it does nothing" {
    try headless.setUp();
    const flags: init.InitFlags = .{ .haptic = true };
    if (!try start(flags)) return;
    defer init.quitSubSystem(flags);
    const closed = invalidHaptic();
    try expect(closed.owner.isCurrent());
    const effect: Effect = .{ .leftright = .{ .length = .fromRaw(100), .large_magnitude = 1, .small_magnitude = 1 } };
    const id: haptic.EffectId = @fromBackingInt(0);

    try expectError(error.SdlFailed, closed.getId());
    try expectMessage("haptic");
    try expectError(error.SdlFailed, closed.getName());
    try expectError(error.SdlFailed, closed.getMaxEffects());
    try expectError(error.SdlFailed, closed.getMaxEffectsPlaying());
    try expectEqual(@as(u32, 0), @backingInt(closed.getFeatures()));
    try expectError(error.SdlFailed, closed.getNumAxes());
    try expect(!closed.effectSupported(&effect));
    try expect(!closed.rumbleSupported());
    try expectError(error.SdlFailed, closed.createEffect(&effect));
    try expectError(error.SdlFailed, closed.updateEffect(id, &effect));
    try expectError(error.SdlFailed, closed.runEffect(id, haptic.infinity));
    try expectError(error.SdlFailed, closed.stopEffect(id));
    closed.destroyEffect(id);
    try expectError(error.SdlFailed, closed.getEffectStatus(id));
    try expectMessage("haptic");
    try expectError(error.SdlFailed, closed.setGain(50));
    try expectError(error.SdlFailed, closed.setAutocenter(0));
    try expectError(error.SdlFailed, closed.pause());
    try expectError(error.SdlFailed, closed.unpause());
    try expectError(error.SdlFailed, closed.stopEffects());
    try expectError(error.SdlFailed, closed.initRumble());
    try expectError(error.SdlFailed, closed.playRumble(0.5, .fromMilliseconds(100)));
    try expectError(error.SdlFailed, closed.playRumble(0.5, null));
    try expectError(error.SdlFailed, closed.playRumble(0.5, .zero));
    try expectError(error.SdlFailed, closed.stopRumble());
    closed.close();
}

const Status = struct {
    device: Haptic,

    pub fn run(self: Status) !void {
        try expectError(error.SdlFailed, self.device.getEffectStatus(@fromBackingInt(0)));
    }
};

test "asking an effect's status adds no allocation to SDL's" {
    try headless.requireSeam();
    const flags: init.InitFlags = .{ .haptic = true };
    if (!try start(flags)) return;
    defer init.quitSubSystem(flags);
    // No device exists headless, so this is the refused call: the
    // wrapper's clearing and reading of SDL's message, around SDL's own
    // check, allocates nothing once the thread's message buffer exists.
    try allocation.expectNone(Status{ .device = invalidHaptic() });
}
