//! The death tests of the caller-buffer contracts: a buffer, rectangle or
//! vertex attribute that does not hold what SDL would read or write, a
//! negative joystick index SDL would read before its array with, a
//! HIDAPI reference the program does not hold, a gamepad open across
//! a mapping reload, and audio samples SDL would read past or at the wrong
//! size, must
//! stop the process, naming the contract, before SDL is called. These
//! checks are `aegis.assert.invariant`, on in every build, so each must
//! fire in Debug, ReleaseSafe and ReleaseFast alike. Each contract also has
//! a case at its bound, which must run through, so a death is the
//! contract's and not a crash nearby. One check is not an invariant:
//! `audio.Stream.putSamples`'s sample type against the stream's format is
//! checked in Debug and ReleaseSafe only, since a wrong type there makes
//! wrong sound but reads nothing it should not; its case must stop the
//! child in those modes and run through in ReleaseFast.
//!
//! One case pins the SDL behaviour a contract guards against, so that an
//! upstream fix shows: `gamepad-reload-raw-reads-freed` reloads through the
//! raw layer with a gamepad open, over a memory seam that fills each block
//! SDL frees with a pattern and never reuses it, and stops when the open
//! gamepad's name reads back as that pattern (UPSTREAM.md).
//!
//! Run with no argument, the program spawns itself once per case and passes
//! only when each child ended as its case requires. Run with a case name, it
//! is that child.

const builtin = @import("builtin");
const std = @import("std");
const zplatform = @import("zplatform");

const surface = zplatform.surface;
const render = zplatform.render;
const Surface = surface.Surface;
const Rect = zplatform.rect.Rect;
const FPoint = zplatform.rect.FPoint;
const FColor = zplatform.pixels.FColor;

const Case = struct {
    name: []const u8,
    /// Text the child's stderr must hold when it stops; null for a case at
    /// the bound, which must exit cleanly.
    message: ?[]const u8,
};

const short_image = "a pixel buffer is shorter than the image it is given for (imageLen)";
const outside_blit = "an unchecked blit was given a rectangle outside its surface";
const short_rows = "a pixel buffer is shorter than the rows SDL reads from it (render.updateLen)";
const outside_lock = "Texture.lock was given an area outside the texture";
const short_attribute = "a vertex attribute holds fewer values than the vertices drawn";
const negative_index = "a negative index; SDL would read before its array";
const empty_string_buffer = "a string buffer must hold at least its terminator";
const partial_sample = "the values are no whole number of samples";
const no_hid_reference = "call hid.init first";
const gamepad_open = "zplatform.gamepad.reloadMappings: a gamepad is open";
const freed_name = "SDL read the open gamepad's name from a block it freed";
const short_mix = "zplatform.audio: mix was given a destination shorter than its source";
const short_channel = "zplatform.audio: putPlanarSamples was given a channel holding fewer than `samples` samples";
const planar_type = "zplatform.audio: putPlanarSamples was given samples of another type than the stream's input format";
const sample_type = "zplatform.audio: putSamples was given i16 samples for a stream whose input format is SDL_AUDIO_F32";

const cases = [_]Case{
    .{ .name = "create-from-short", .message = short_image },
    .{ .name = "create-from-exact", .message = null },
    .{ .name = "convert-pixels-short-source", .message = short_image },
    .{ .name = "convert-pixels-short-destination", .message = short_image },
    .{ .name = "convert-pixels-exact", .message = null },
    .{ .name = "blit-unchecked-outside-source", .message = outside_blit },
    .{ .name = "blit-unchecked-outside-destination", .message = outside_blit },
    .{ .name = "blit-unchecked-sizes-differ", .message = "blitUnchecked takes two rectangles of one size" },
    .{ .name = "blit-unchecked-scaled-outside", .message = outside_blit },
    .{ .name = "blit-unchecked-inside", .message = null },
    .{ .name = "texture-update-short", .message = short_rows },
    .{ .name = "texture-update-short-area", .message = short_rows },
    .{ .name = "texture-update-yuv-short-plane", .message = short_rows },
    .{ .name = "texture-update-exact", .message = null },
    .{ .name = "texture-lock-outside", .message = outside_lock },
    .{ .name = "texture-lock-negative", .message = outside_lock },
    .{ .name = "texture-lock-inside", .message = null },
    .{ .name = "geometry-raw-short-positions", .message = short_attribute },
    .{ .name = "geometry-raw-short-colors", .message = short_attribute },
    .{ .name = "geometry-raw-texture-without-uv", .message = "renderGeometryRaw with a texture takes texture coordinates (uv)" },
    .{ .name = "geometry-raw-exact", .message = null },
    .{ .name = "joystick-axis-negative", .message = negative_index },
    .{ .name = "joystick-button-negative", .message = negative_index },
    .{ .name = "joystick-axis-first", .message = null },
    .{ .name = "hid-string-empty", .message = empty_string_buffer },
    .{ .name = "hid-string-terminator-only", .message = null },
    .{ .name = "haptic-custom-partial-sample", .message = partial_sample },
    .{ .name = "haptic-custom-no-channels", .message = partial_sample },
    .{ .name = "haptic-custom-whole-samples", .message = null },
    .{ .name = "hid-exit-without-init", .message = "no hid.init of the program's own is held" },
    .{ .name = "hid-enumerate-without-init", .message = no_hid_reference },
    .{ .name = "hid-open-without-init", .message = no_hid_reference },
    .{ .name = "hid-enumerate-after-init", .message = null },
    .{ .name = "gamepad-reload-open", .message = gamepad_open },
    .{ .name = "gamepad-reload-open-twice-closed-once", .message = gamepad_open },
    .{ .name = "gamepad-reload-closed", .message = null },
    .{ .name = "gamepad-reload-raw-reads-freed", .message = freed_name },
    .{ .name = "audio-mix-short-destination", .message = short_mix },
    .{ .name = "audio-mix-exact", .message = null },
    .{ .name = "audio-planar-short-channel", .message = short_channel },
    .{ .name = "audio-planar-other-type", .message = planar_type },
    .{ .name = "audio-planar-exact", .message = null },
    .{ .name = "audio-samples-other-type", .message = if (builtin.optimize.runtimeSafety()) sample_type else null },
    .{ .name = "audio-samples-same-type", .message = null },
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len == 2) return child(args[1]);
    if (args.len != 1) return error.Usage;
    const self = try std.process.executablePathAlloc(init.io, arena);
    for (cases) |case| {
        const run = try std.process.run(arena, init.io, .{ .argv = &.{ self, case.name } });
        const exited_cleanly = run.term == .exited and run.term.exited == 0;
        const ended = if (case.message) |message|
            !exited_cleanly and std.mem.find(u8, run.stderr, message) != null
        else
            exited_cleanly;
        if (!ended) {
            std.debug.print("{s} ({t}): the child {f}, where it had to {s}; it wrote:\n{s}\n", .{
                case.name, builtin.optimize, run.term, if (case.message != null) "stop, naming the contract" else "run through", run.stderr,
            });
            return error.WrongEnd;
        }
    }
}

fn child(name: []const u8) !void {
    inline for (cases) |case| {
        if (std.mem.eql(u8, name, case.name)) return @field(Cases, case.name)();
    }
    return error.UnknownCase;
}

/// 4 by 4 pixels of ARGB8888: 16 bytes a row, 64 in all.
const side = 4;
const pitch = side * 4;
const image_len = side * pitch;

/// One function per case, named as the case.
const Cases = struct {
    pub fn @"create-from-short"() !void {
        var bytes: [image_len]u8 = @splat(0);
        const s = try Surface.createFrom(side, side, .argb8888, bytes[0 .. image_len - 1], pitch);
        s.destroy();
    }

    pub fn @"create-from-exact"() !void {
        var bytes: [image_len]u8 = @splat(0);
        const s = try Surface.createFrom(side, side, .argb8888, &bytes, pitch);
        s.destroy();
    }

    pub fn @"convert-pixels-short-source"() !void {
        const src: [image_len]u8 = @splat(0);
        var dst: [image_len]u8 = undefined;
        try surface.convertPixels(side, side, .argb8888, src[0 .. image_len - 1], pitch, .abgr8888, &dst, pitch);
    }

    pub fn @"convert-pixels-short-destination"() !void {
        const src: [image_len]u8 = @splat(0);
        var dst: [image_len]u8 = undefined;
        try surface.convertPixels(side, side, .argb8888, &src, pitch, .abgr8888, dst[0 .. image_len - 1], pitch);
    }

    pub fn @"convert-pixels-exact"() !void {
        const src: [image_len]u8 = @splat(0);
        var dst: [image_len]u8 = undefined;
        try surface.convertPixels(side, side, .argb8888, &src, pitch, .abgr8888, &dst, pitch);
    }

    pub fn @"blit-unchecked-outside-source"() !void {
        try blitUnchecked(.{ .x = 1, .y = 0, .w = side, .h = side }, .{ .x = 0, .y = 0, .w = side, .h = side });
    }

    pub fn @"blit-unchecked-outside-destination"() !void {
        try blitUnchecked(.{ .x = 0, .y = 0, .w = side, .h = side }, .{ .x = 0, .y = 1, .w = side, .h = side });
    }

    pub fn @"blit-unchecked-sizes-differ"() !void {
        try blitUnchecked(.{ .x = 0, .y = 0, .w = 2, .h = 2 }, .{ .x = 0, .y = 0, .w = 3, .h = 2 });
    }

    pub fn @"blit-unchecked-scaled-outside"() !void {
        const src = try Surface.create(side, side, .argb8888);
        defer src.destroy();
        const dst = try Surface.create(side, side, .argb8888);
        defer dst.destroy();
        try src.blitUncheckedScaled(.{ .x = 0, .y = 0, .w = side, .h = side }, dst, .{ .x = -1, .y = 0, .w = side, .h = side }, .nearest);
    }

    pub fn @"blit-unchecked-inside"() !void {
        try blitUnchecked(.{ .x = 0, .y = 0, .w = side, .h = side }, .{ .x = 0, .y = 0, .w = side, .h = side });
    }

    pub fn @"texture-update-short"() !void {
        const fixture = try Fixture.create(.argb8888, .static);
        defer fixture.destroy();
        const bytes: [image_len]u8 = @splat(0);
        try fixture.texture.update(null, bytes[0 .. image_len - 1], pitch);
    }

    pub fn @"texture-update-short-area"() !void {
        // A 2 by 2 area at the larger image's pitch: SDL reads one row of
        // `pitch` and then 8 bytes, 24 in all.
        const fixture = try Fixture.create(.argb8888, .static);
        defer fixture.destroy();
        const bytes: [image_len]u8 = @splat(0);
        try fixture.texture.update(.{ .x = 1, .y = 1, .w = 2, .h = 2 }, bytes[0 .. pitch + 2 * 4 - 1], pitch);
    }

    pub fn @"texture-update-yuv-short-plane"() !void {
        const fixture = try Fixture.create(.yv12, .static);
        defer fixture.destroy();
        const y: [side * side]u8 = @splat(0);
        const chroma: [(side / 2) * (side / 2)]u8 = @splat(0);
        try fixture.texture.updateYuv(null, .{ .bytes = &y, .pitch = side }, .{ .bytes = &chroma, .pitch = side / 2 }, .{ .bytes = chroma[0 .. chroma.len - 1], .pitch = side / 2 });
    }

    pub fn @"texture-update-exact"() !void {
        const fixture = try Fixture.create(.argb8888, .static);
        defer fixture.destroy();
        const bytes: [image_len]u8 = @splat(0);
        try fixture.texture.update(null, &bytes, pitch);
        try fixture.texture.update(.{ .x = 1, .y = 1, .w = 2, .h = 2 }, bytes[0 .. pitch + 2 * 4], pitch);
    }

    pub fn @"texture-lock-outside"() !void {
        const fixture = try Fixture.create(.argb8888, .streaming);
        defer fixture.destroy();
        const lock = try fixture.texture.lock(.{ .x = 2, .y = 2, .w = side, .h = side });
        lock.unlock();
    }

    pub fn @"texture-lock-negative"() !void {
        const fixture = try Fixture.create(.argb8888, .streaming);
        defer fixture.destroy();
        const lock = try fixture.texture.lock(.{ .x = -1, .y = 0, .w = 2, .h = 2 });
        lock.unlock();
    }

    pub fn @"texture-lock-inside"() !void {
        const fixture = try Fixture.create(.argb8888, .streaming);
        defer fixture.destroy();
        const lock = try fixture.texture.lock(.{ .x = 2, .y = 2, .w = 2, .h = 2 });
        defer lock.unlock();
        @memset(lock.pixels, 0xff);
    }

    pub fn @"geometry-raw-short-positions"() !void {
        try geometryRaw(triangle[0..2], &.{ white, white, white }, false, false);
    }

    pub fn @"geometry-raw-short-colors"() !void {
        try geometryRaw(&triangle, &.{ white, white }, false, false);
    }

    pub fn @"geometry-raw-texture-without-uv"() !void {
        try geometryRaw(&triangle, &.{ white, white, white }, true, false);
    }

    pub fn @"geometry-raw-exact"() !void {
        try geometryRaw(&triangle, &.{ white, white, white }, true, true);
    }

    pub fn @"gamepad-reload-open"() !void {
        try zplatform.memory.set(poisoning);
        const pad = try openMappedGamepad();
        defer pad.close();
        try zplatform.gamepad.reloadMappings();
    }

    pub fn @"gamepad-reload-open-twice-closed-once"() !void {
        try zplatform.memory.set(poisoning);
        const pad = try openMappedGamepad();
        defer pad.close();
        const id = try pad.getId();
        (try zplatform.gamepad.open(id)).close();
        try zplatform.gamepad.reloadMappings();
    }

    /// Every open closed, the reload runs, and the gamepad opened again
    /// reads its name from memory SDL holds.
    pub fn @"gamepad-reload-closed"() !void {
        try zplatform.memory.set(poisoning);
        const pad = try openMappedGamepad();
        const id = try pad.getId();
        if (!std.mem.eql(u8, "zplatform mapped pad", pad.getName().?)) return error.WrongName;
        pad.close();
        try zplatform.gamepad.reloadMappings();
        // The app's mapping is gone; the virtual joystick's own takes its
        // place, named as the joystick.
        const again = try zplatform.gamepad.open(id);
        defer again.close();
        if (!std.mem.eql(u8, pad_name, again.getName().?)) return error.WrongName;
        const mapping = again.getMapping().?;
        defer mapping.deinit();
        if (std.mem.find(u8, mapping.items, pad_name) == null) return error.WrongMapping;
    }

    /// SDL's own reload with a gamepad open: the gamepad keeps pointers
    /// into the mapping SDL freed, and its name reads back as the poison
    /// the seam wrote over the freed block.
    pub fn @"gamepad-reload-raw-reads-freed"() !void {
        try zplatform.memory.set(poisoning);
        const pad = try openMappedGamepad();
        defer pad.close();
        if (!zplatform.c.gamepad.SDL_ReloadGamepadMappings()) return error.SdlFailed;
        // The gamepad's bindings are its own copy: its reads stay sound.
        _ = pad.getAxis(.leftx);
        _ = pad.getButton(.south);
        // SDL_GetGamepadName compares and copies `gamepad->name`, which
        // pointed into the freed mapping (SDL_gamepad.c:2003, :3993).
        const name = std.mem.span(zplatform.c.gamepad.SDL_GetGamepadName(pad.toRaw()) orelse return error.NoName);
        if (name.len > 0 and std.mem.allEqual(u8, name, freed_byte)) {
            std.debug.print("{s}: {d} bytes of the seam's 0x{x} pattern\n", .{ freed_name, name.len, freed_byte });
            std.process.exit(1);
        }
    }

    pub fn @"joystick-axis-negative"() !void {
        try readJoystick(-1, 0);
    }

    pub fn @"joystick-button-negative"() !void {
        try readJoystick(0, -1);
    }

    pub fn @"joystick-axis-first"() !void {
        try readJoystick(0, 0);
    }

    pub fn @"hid-string-empty"() !void {
        try hidString(0);
    }

    pub fn @"hid-string-terminator-only"() !void {
        try hidString(1);
    }

    pub fn @"haptic-custom-partial-sample"() !void {
        try customSamples(2, 3);
    }

    pub fn @"haptic-custom-no-channels"() !void {
        try customSamples(0, 0);
    }

    pub fn @"haptic-custom-whole-samples"() !void {
        try customSamples(2, 4);
    }

    pub fn @"hid-exit-without-init"() !void {
        try zplatform.hid.exit();
    }

    pub fn @"hid-enumerate-without-init"() !void {
        zplatform.hid.enumerate(.any, .any).deinit();
    }

    pub fn @"hid-open-without-init"() !void {
        _ = zplatform.hid.openPath("zplatform: no such HID device") catch |failure| switch (failure) {
            error.SdlFailed => {},
            else => return failure,
        };
    }

    pub fn @"hid-enumerate-after-init"() !void {
        try zplatform.hid.init();
        zplatform.hid.enumerate(.any, .any).deinit();
        try zplatform.hid.exit();
    }

    pub fn @"audio-mix-short-destination"() !void {
        try mix(3);
    }

    pub fn @"audio-mix-exact"() !void {
        try mix(4);
    }

    pub fn @"audio-planar-short-channel"() !void {
        try planar(i16, 3);
    }

    pub fn @"audio-planar-other-type"() !void {
        try planar(f32, 4);
    }

    pub fn @"audio-planar-exact"() !void {
        try planar(i16, 4);
    }

    pub fn @"audio-samples-other-type"() !void {
        const stream = try zplatform.audio.createStream(float_stereo, float_stereo);
        defer stream.destroy();
        try stream.putSamples(i16, &.{ 1, 2, 3, 4 });
    }

    pub fn @"audio-samples-same-type"() !void {
        const stream = try zplatform.audio.createStream(float_stereo, float_stereo);
        defer stream.destroy();
        try stream.putSamples(f32, &.{ 0.25, 0.5 });
    }
};

const float_stereo: zplatform.audio.AudioSpec = .{ .format = .f32, .channels = 2, .freq = 48000 };

/// Mixes 4 bytes of signed 16-bit samples into a destination of `len`.
fn mix(comptime len: usize) !void {
    const src: [4]u8 = .{ 1, 0, 2, 0 };
    var dst: [len]u8 = @splat(0);
    try zplatform.audio.mix(&dst, &src, .s16le, 1);
}

/// Puts 4 samples on each channel of a 16-bit stereo stream from buffers
/// of `T` of `len` samples, the second channel's short when `len` is.
fn planar(comptime T: type, comptime len: usize) !void {
    const spec: zplatform.audio.AudioSpec = .{ .format = .s16, .channels = 2, .freq = 8000 };
    const stream = try zplatform.audio.createStream(spec, spec);
    defer stream.destroy();
    const left: [4]T = @splat(1);
    const right: [len]T = @splat(2);
    try stream.putPlanarSamples(T, &.{ &left, &right }, 4);
}

/// Asks a HID device for its manufacturer's name into a buffer of `len`
/// units. The device was never opened, so SDL refuses it once the wrapper
/// lets the call through.
fn hidString(comptime len: usize) !void {
    // safe: a pointer SDL looks up in its table of live objects and never reads through; no device lives there.
    const device: zplatform.hid.Device = .fromRaw(@ptrFromInt(@alignOf(usize)));
    var buffer: [len]zplatform.hid.WideChar = undefined;
    _ = device.getManufacturerString(&buffer) catch |failure| switch (failure) {
        error.SdlFailed => {},
        else => return failure,
    };
}

/// Sets a custom effect's data to `len` values of `channels` channels.
fn customSamples(channels: u8, comptime len: usize) !void {
    var custom: zplatform.haptic.Custom = .{ .length = .fromRaw(100), .period = 10 };
    var values: [len]u16 = @splat(0);
    try custom.setData(channels, &values);
}

/// The name of the virtual gamepad `openMappedGamepad` attaches.
const pad_name = "zplatform death pad";

/// Starts gamepads, attaches a virtual gamepad, gives its GUID a mapping of
/// the app's own (named "zplatform mapped pad"), and opens it.
fn openMappedGamepad() !*zplatform.gamepad.Gamepad {
    try zplatform.init.init(.{ .gamepad = true });
    const virtual = try zplatform.joystick.attachVirtual(.{ .type = .gamepad, .naxes = 6, .nbuttons = 15, .name = pad_name }, null);
    var text: [128]u8 = undefined;
    const guid = std.fmt.bytesToHex(virtual.id.getGuid().data, .lower);
    const mapping = try std.mem.printSentinel(&text, "{s},zplatform mapped pad,a:b0,b:b1,leftx:a0,lefty:a1", .{&guid}, 0);
    _ = try zplatform.gamepad.addMapping(mapping);
    return zplatform.gamepad.open(virtual.id);
}

/// The byte the poisoning seam writes over a block SDL frees.
const freed_byte = 0xdd;

/// An allocator for the memory seam that never reuses a block SDL frees:
/// it fills the block with `freed_byte`, ending in one 0 so that a C string
/// read from it ends inside it, and keeps it. A read through a pointer SDL
/// kept past its `SDL_free` then reads the pattern, in every build mode.
const poisoning: std.mem.Allocator = .{ .ptr = undefined, .vtable = &.{
    .alloc = Poisoning.alloc,
    .resize = Poisoning.resize,
    .remap = Poisoning.remap,
    .free = Poisoning.free,
} };

const Poisoning = struct {
    fn alloc(_: *anyopaque, len: usize, alignment: std.mem.Alignment, ra: usize) ?[*]u8 {
        return std.heap.smp_allocator.rawAlloc(len, alignment, ra);
    }

    /// Never in place: a block that moves is freed, and poisoned.
    fn resize(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) bool {
        return false;
    }

    fn remap(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) ?[*]u8 {
        return null;
    }

    fn free(_: *anyopaque, memory: []u8, _: std.mem.Alignment, _: usize) void {
        @memset(memory, freed_byte);
        memory[memory.len - 1] = 0;
    }
};

/// Reads axis `axis` and button `button` of an open virtual joystick with
/// one of each.
fn readJoystick(axis: c_int, button: c_int) !void {
    const joystick = zplatform.joystick;
    try zplatform.init.init(.{ .joystick = true });
    defer zplatform.init.quit();
    const virtual = try joystick.attachVirtual(.{ .naxes = 1, .nbuttons = 1 }, null);
    const js = try virtual.id.open();
    defer js.close();
    _ = js.getAxis(axis);
    _ = js.getButton(button);
}

fn blitUnchecked(src_rect: Rect, dst_rect: Rect) !void {
    const src = try Surface.create(side, side, .argb8888);
    defer src.destroy();
    const dst = try Surface.create(side, side, .argb8888);
    defer dst.destroy();
    try src.blitUnchecked(src_rect, dst, dst_rect);
}

/// A software renderer over a surface, and one texture of it.
const Fixture = struct {
    target: *Surface,
    renderer: *render.Renderer,
    texture: *render.Texture,

    fn create(format: zplatform.pixels.PixelFormat, access: render.TextureAccess) !Fixture {
        const target = try Surface.create(side, side, .argb8888);
        errdefer target.destroy();
        const renderer = try render.createSoftwareRenderer(target);
        errdefer renderer.destroy();
        return .{ .target = target, .renderer = renderer, .texture = try renderer.createTexture(format, access, side, side) };
    }

    fn destroy(self: Fixture) void {
        self.renderer.destroy();
        self.target.destroy();
    }
};

const triangle = [_]FPoint{ .{ .x = 0, .y = 0 }, .{ .x = 4, .y = 0 }, .{ .x = 0, .y = 4 } };
const white: FColor = .{ .r = 1, .g = 1, .b = 1, .a = 1 };

/// Three vertices drawn from `positions` and `colors`, with a texture and
/// texture coordinates as asked.
fn geometryRaw(positions: []const FPoint, colors: []const FColor, textured: bool, with_uv: bool) !void {
    const fixture = try Fixture.create(.argb8888, .static);
    defer fixture.destroy();
    const uv: ?render.Points = if (with_uv) .items(&triangle) else null;
    try fixture.renderer.renderGeometryRaw(if (textured) fixture.texture else null, .items(positions), .items(colors), uv, triangle.len, .none);
}
