//! The death tests of the contracts on what SDL is given: a buffer,
//! rectangle or vertex attribute that does not hold what SDL would read or
//! write, an event buffer that holds no event, a watch removed inside the event
//! filter, a HIDAPI reference the program
//! does not hold, a count from an app's stream
//! that its buffer cannot hold, an async file or an iconv converter used
//! after its close, a tray, menu or entry used after its end, a window
//! destroyed while a file dialog has it as its parent, a native hook removed
//! out of order or twice, a sort whose order contradicts itself, a text buffer
//! with no room for its end, a number's base that does not exist, an app run
//! while it is running, and audio
//! samples SDL would read past or at the wrong size, must stop the process,
//! naming the contract, before SDL does harm with them. These
//! checks are `aegis.assert.invariant`, on in every build, so each must
//! fire in Debug, ReleaseSafe and ReleaseFast alike. Each contract also has
//! a case at its bound, which must run through, so a death is the
//! contract's and not a crash nearby. Two checks are not invariants, and
//! their cases must stop the child in Debug and ReleaseSafe only, and run
//! through in ReleaseFast: `audio.Stream.putSamples`'s sample type against
//! the stream's format, since a wrong type there makes wrong sound but reads
//! nothing it should not, and the memory seam's mark on each block, which
//! finds an aligned block given to `SDL_free`.
//!
//! Two cases are of a gamepad mapping reload, which needs a memory seam
//! installed before SDL starts, and so a process of its own:
//! `gamepad-reload-raw-reads-freed` pins the SDL behaviour
//! `gamepad.reloadMappings` refuses with `error.GamepadsOpen`, so that an
//! upstream fix shows: it reloads through the raw layer with a gamepad
//! open, over a seam that fills each block SDL frees with a pattern and
//! never reuses it, and stops when the open gamepad's name reads back as
//! that pattern (UPSTREAM.md). `gamepad-reload-closed`, over the same
//! seam, runs the remedy (close, reload, reopen) through, reading no freed
//! memory. The refusal itself is an error, tested in `gamepad_test.zig`.
//! Two more are of a mapping replaced after an open gamepad was unplugged:
//! `gamepad-unplugged-raw-reads-freed` pins that SDL's own name reads freed
//! memory then, and `gamepad-unplugged-name` that `Gamepad.getName` does not.
//!
//! Run with no argument, the program spawns itself once per case and passes
//! only when each child ended as its case requires. Run with a case name, it
//! is that child.

const builtin = @import("builtin");
const std = @import("std");
const zplatform = @import("zplatform");
const input_libraries = @import("input_libraries.zig");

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
const bad_shape = "zplatform.surface: an image was given a negative size or pitch, or a pitch shorter than its rows";
const outside_blit = "an unchecked blit was given a rectangle outside its surface";
const short_rows = "a pixel buffer is shorter than the rows SDL reads from it (render.updateLen)";
const outside_lock = "Texture.lock was given an area outside the texture";
const short_attribute = "a vertex attribute holds fewer values than the vertices drawn";
const empty_events = "zplatform.events: drain was given a buffer that holds no event";
const watch_in_filter = "zplatform.events: a watch was removed inside the event filter";
const empty_string_buffer = "a string buffer must hold at least its terminator";
const empty_report = "a feature or input report must hold at least its report ID";
const partial_sample = "the values are no whole number of samples";
const no_hid_reference = "call hid.init first";
const freed_name = "SDL read the open gamepad's name from a block it freed";
const short_mix = "zplatform.audio: mix was given a destination shorter than its source";
const short_channel = "zplatform.audio: putPlanarSamples was given a channel holding fewer than `samples` samples";
const planar_type = "zplatform.audio: putPlanarSamples was given samples of another type than the stream's input format";
const sample_type = "zplatform.audio: putSamples was given i16 samples for a stream whose input format is SDL_AUDIO_F32";
const bad_count = "zplatform.iostream: a context's read or write returned a count of 0, or more bytes than it was given";
const closed_file = "zplatform.asyncio: a File was used after its close";
const dialog_open = "zplatform.video: Window.destroy was given the parent of a file dialog that is not over, or a window above it";
const closed_converter = "zplatform.iconv: a Converter was used after its close";
const irreflexive = "zplatform.sort: qsort's compare did not return .eq for an item and itself";
const left_items = "zplatform.sort: qsort's compare gave an inconsistent order, and SDL left the items";
const no_terminator = "zplatform.text: a buffer was given no room for the terminating 0";
const no_marker = "a buffer for SDL's text holds at least the cut marker and the terminating 0";
const bad_base = "zplatform.text: a number's base is 0, or 2 to 36";
const foreign_block = "zplatform.memory: SDL freed a block the seam did not hand out";
const ended_tray = "zplatform.tray: a Tray was used after it ended";
const ended_menu = "zplatform.tray: a Menu was used after its tray or entry ended";
const ended_entry = "zplatform.tray: an Entry was used after it ended";
const wrong_hook = if (builtin.target.os.tag == .windows)
    "zplatform.system: a Windows message hook was removed twice, or while a later one was still set"
else
    "zplatform.system: an X11 event hook was removed twice, or while a later one was still set";

/// Whether the target has a native hook to set: Windows and Linux do.
const has_hook = builtin.target.os.tag == .windows or
    (builtin.target.os.tag == .linux and !builtin.target.abi.isAndroid());

const cases = [_]Case{
    .{ .name = "create-from-short", .message = short_image },
    .{ .name = "create-from-exact", .message = null },
    .{ .name = "convert-pixels-short-source", .message = short_image },
    .{ .name = "convert-pixels-short-destination", .message = short_image },
    .{ .name = "convert-pixels-negative-pitch", .message = bad_shape },
    .{ .name = "convert-pixels-negative-height", .message = bad_shape },
    .{ .name = "convert-pixels-pitch-below-row", .message = bad_shape },
    .{ .name = "premultiply-alpha-pitch-below-row", .message = bad_shape },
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
    .{ .name = "events-drain-empty-buffer", .message = empty_events },
    .{ .name = "events-drain-buffer-of-one", .message = null },
    .{ .name = "events-watch-removed-in-filter", .message = watch_in_filter },
    .{ .name = "events-watch-removed-after-filter", .message = null },
    .{ .name = "events-watch-removed-in-watch", .message = null },
    .{ .name = "hid-string-empty", .message = empty_string_buffer },
    .{ .name = "hid-string-terminator-only", .message = null },
    .{ .name = "hid-feature-report-sent-empty", .message = empty_report },
    .{ .name = "hid-feature-report-empty", .message = empty_report },
    .{ .name = "hid-input-report-empty", .message = empty_report },
    .{ .name = "hid-reports-id-only", .message = null },
    .{ .name = "haptic-custom-partial-sample", .message = partial_sample },
    .{ .name = "haptic-custom-no-channels", .message = partial_sample },
    .{ .name = "haptic-custom-whole-samples", .message = null },
    .{ .name = "hid-exit-without-init", .message = "no hid.init of the program's own is held" },
    .{ .name = "hid-enumerate-without-init", .message = no_hid_reference },
    .{ .name = "hid-open-without-init", .message = no_hid_reference },
    .{ .name = "hid-enumerate-after-init", .message = null },
    .{ .name = "gamepad-reload-closed", .message = null },
    .{ .name = "gamepad-reload-raw-reads-freed", .message = freed_name },
    .{ .name = "gamepad-unplugged-name", .message = null },
    .{ .name = "gamepad-unplugged-raw-reads-freed", .message = freed_name },
    .{ .name = "audio-mix-short-destination", .message = short_mix },
    .{ .name = "audio-mix-exact", .message = null },
    .{ .name = "audio-planar-short-channel", .message = short_channel },
    .{ .name = "audio-planar-other-type", .message = planar_type },
    .{ .name = "audio-planar-exact", .message = null },
    .{ .name = "audio-samples-other-type", .message = if (builtin.optimize.runtimeSafety()) sample_type else null },
    .{ .name = "audio-samples-same-type", .message = null },
    .{ .name = "iostream-read-count-over", .message = bad_count },
    .{ .name = "iostream-read-count-zero", .message = bad_count },
    .{ .name = "iostream-read-count-exact", .message = null },
    .{ .name = "asyncio-read-after-close", .message = closed_file },
    .{ .name = "asyncio-write-after-close", .message = closed_file },
    .{ .name = "asyncio-size-after-close", .message = closed_file },
    .{ .name = "asyncio-close-twice", .message = closed_file },
    .{ .name = "asyncio-read-before-close", .message = null },
    .{ .name = "window-destroy-dialog-parent", .message = dialog_open },
    .{ .name = "window-destroy-above-dialog-parent", .message = dialog_open },
    .{ .name = "window-destroy-after-dialog", .message = null },
    .{ .name = "iconv-convert-after-close", .message = closed_converter },
    .{ .name = "iconv-convert-nothing-after-close", .message = closed_converter },
    .{ .name = "iconv-reset-after-close", .message = closed_converter },
    .{ .name = "iconv-close-twice", .message = closed_converter },
    .{ .name = "iconv-convert-before-close", .message = null },
    .{ .name = "sort-less-or-equal", .message = irreflexive },
    .{ .name = "sort-changing-order", .message = left_items },
    .{ .name = "sort-consistent-order", .message = null },
    .{ .name = "text-copy-empty-buffer", .message = no_terminator },
    .{ .name = "text-print-short-buffer", .message = no_marker },
    .{ .name = "text-print-marker-only", .message = null },
    .{ .name = "text-to-wide-empty-buffer", .message = no_terminator },
    .{ .name = "text-copy-wide-empty-buffer", .message = no_terminator },
    .{ .name = "text-terminator-only", .message = null },
    .{ .name = "text-scan-base-one", .message = bad_base },
    .{ .name = "text-scan-base-37", .message = bad_base },
    .{ .name = "text-scan-base-36", .message = null },
    .{ .name = "app-run-while-running", .message = "run(App) was called while a run of the same App was under way" },
    // The seam looks for its mark in Debug and ReleaseSafe only.
    .{ .name = "memory-free-aligned", .message = if (builtin.optimize.runtimeSafety()) foreign_block else null },
    .{ .name = "memory-aligned-free-aligned", .message = null },
    .{ .name = "tray-ended-destroy", .message = ended_tray },
    .{ .name = "tray-ended-create-menu", .message = ended_tray },
    .{ .name = "tray-ended-menu-count", .message = ended_menu },
    .{ .name = "tray-ended-menu-insert", .message = ended_menu },
    .{ .name = "tray-ended-entry-remove", .message = ended_entry },
    .{ .name = "tray-ended-entry-label", .message = ended_entry },
    .{ .name = "tray-ended-entry-callback", .message = ended_entry },
} ++ (if (has_hook) [_]Case{
    .{ .name = "hook-remove-under-later", .message = wrong_hook },
    .{ .name = "hook-remove-under-later-same-context", .message = wrong_hook },
    .{ .name = "hook-remove-twice", .message = wrong_hook },
    .{ .name = "hook-remove-old-after-set-again", .message = wrong_hook },
    .{ .name = "hook-remove-in-order", .message = null },
} else [_]Case{});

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
        try surface.convertPixels(side, side, .{ .bytes = src[0 .. image_len - 1], .format = .argb8888, .pitch = pitch }, .{ .bytes = &dst, .format = .abgr8888, .pitch = pitch }, .{});
    }

    pub fn @"convert-pixels-short-destination"() !void {
        const src: [image_len]u8 = @splat(0);
        var dst: [image_len]u8 = undefined;
        try surface.convertPixels(side, side, .{ .bytes = &src, .format = .argb8888, .pitch = pitch }, .{ .bytes = dst[0 .. image_len - 1], .format = .abgr8888, .pitch = pitch }, .{});
    }

    /// Converts between one format, which SDL copies.
    fn copyPixels(height: c_int, row: c_int) !void {
        const src: [image_len]u8 = @splat(0);
        var dst: [image_len]u8 = undefined;
        try surface.convertPixels(side, height, .{ .bytes = &src, .format = .argb8888, .pitch = row }, .{ .bytes = &dst, .format = .argb8888, .pitch = row }, .{});
    }

    pub fn @"convert-pixels-negative-pitch"() !void {
        try copyPixels(side, -pitch);
    }

    pub fn @"convert-pixels-negative-height"() !void {
        try copyPixels(-side, pitch);
    }

    pub fn @"convert-pixels-pitch-below-row"() !void {
        try copyPixels(side, pitch - 1);
    }

    pub fn @"premultiply-alpha-pitch-below-row"() !void {
        const src: [image_len]u8 = @splat(0);
        var dst: [image_len]u8 = undefined;
        try surface.premultiplyAlpha(side, side, .{ .bytes = &src, .format = .argb8888, .pitch = pitch }, .{ .bytes = &dst, .format = .argb8888, .pitch = pitch - 1 }, false);
    }

    pub fn @"convert-pixels-exact"() !void {
        const src: [image_len]u8 = @splat(0);
        var dst: [image_len]u8 = undefined;
        try surface.convertPixels(side, side, .{ .bytes = &src, .format = .argb8888, .pitch = pitch }, .{ .bytes = &dst, .format = .abgr8888, .pitch = pitch }, .{});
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
        try stopAtFreedName(pad);
    }

    /// A mapping replaced after its gamepad was unplugged: the handle still
    /// has a name, its joystick's, from memory SDL holds.
    pub fn @"gamepad-unplugged-name"() !void {
        try zplatform.memory.set(poisoning);
        const pad = try openMappedGamepad();
        defer pad.close();
        try remapUnplugged(pad);
        if (!std.mem.eql(u8, pad_name, pad.getName().?)) return error.WrongName;
    }

    /// The same through the raw layer: SDL renames only the gamepads in its
    /// list of joysticks, and frees the name this one still points to.
    pub fn @"gamepad-unplugged-raw-reads-freed"() !void {
        try zplatform.memory.set(poisoning);
        const pad = try openMappedGamepad();
        defer pad.close();
        try remapUnplugged(pad);
        try stopAtFreedName(pad);
    }

    pub fn @"hid-string-empty"() !void {
        try hidString(0);
    }

    pub fn @"hid-string-terminator-only"() !void {
        try hidString(1);
    }

    pub fn @"hid-feature-report-sent-empty"() !void {
        try refused(hidDevice().sendFeatureReport(&.{}));
    }

    pub fn @"hid-feature-report-empty"() !void {
        try refused(hidDevice().getFeatureReport(&.{}));
    }

    pub fn @"hid-input-report-empty"() !void {
        try refused(hidDevice().getInputReport(&.{}));
    }

    pub fn @"hid-reports-id-only"() !void {
        var report: [1]u8 = .{0};
        try refused(hidDevice().sendFeatureReport(&report));
        try refused(hidDevice().getFeatureReport(&report));
        try refused(hidDevice().getInputReport(&report));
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
        };
    }

    pub fn @"hid-enumerate-after-init"() !void {
        zplatform.app.setMainReady();
        zplatform.hid.init() catch |failure| {
            // On Linux with no library SDL starts HIDAPI with, there is none to
            // enumerate with, and `init` says so.
            if (!input_libraries.hidBackend(zplatform.loadso)) return;
            return failure;
        };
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

    pub fn @"iostream-read-count-over"() !void {
        try streamCount(5);
    }

    pub fn @"iostream-read-count-zero"() !void {
        try streamCount(0);
    }

    pub fn @"iostream-read-count-exact"() !void {
        try streamCount(4);
    }

    pub fn @"asyncio-read-after-close"() !void {
        var file = try closedFile();
        var buffer: [4]u8 = undefined;
        try file.read(&buffer, 0, null);
    }

    pub fn @"asyncio-write-after-close"() !void {
        var file = try closedFile();
        try file.write("late", 0, null);
    }

    pub fn @"asyncio-size-after-close"() !void {
        var file = try closedFile();
        _ = try file.getSize();
    }

    pub fn @"events-drain-empty-buffer"() !void {
        try zplatform.init(.{ .events = true });
        defer zplatform.quit();
        _ = try zplatform.events.drain(&.{});
    }

    pub fn @"events-drain-buffer-of-one"() !void {
        try zplatform.init(.{ .events = true });
        defer zplatform.quit();
        zplatform.events.flush(.all);
        const own = zplatform.events.register(1) orelse return error.NoEventType;
        for (0..3) |_| {
            var pushed: zplatform.events.Event = .zero;
            pushed.user.type = own.first.toRaw();
            try zplatform.events.push(&pushed);
        }
        var buffer: [1]zplatform.events.Event = undefined;
        var batch = try zplatform.events.drain(&buffer);
        var ours: usize = 0;
        while (batch.next()) |event| {
            if (event.getType() == own.first) ours += 1;
        }
        if (ours != 3) return error.WrongCount;
    }

    /// Removes `target` from inside the filter or the watch it is set as, and
    /// counts the calls it had as a watch.
    const WatchRemover = struct {
        target: ?zplatform.events.Watch = null,
        calls: usize = 0,

        pub fn filter(self: *WatchRemover, _: *zplatform.events.Event) bool {
            self.end();
            return true;
        }

        pub fn watch(self: *WatchRemover, _: *const zplatform.events.Event) void {
            self.calls += 1;
            self.end();
        }

        fn end(self: *WatchRemover) void {
            const target = self.target orelse return;
            self.target = null;
            target.remove();
        }
    };

    fn pushQuit() !void {
        var pushed: zplatform.events.Event = .zero;
        pushed.common.type = zplatform.events.EventType.quit.toRaw();
        try zplatform.events.push(&pushed);
    }

    pub fn @"events-watch-removed-in-filter"() !void {
        try zplatform.init(.{ .events = true });
        defer zplatform.quit();
        var watched: WatchRemover = .{};
        var remover: WatchRemover = .{ .target = try zplatform.events.addWatch(&watched) };
        const filter = zplatform.events.setFilter(&remover);
        defer filter.remove();
        try pushQuit();
    }

    pub fn @"events-watch-removed-after-filter"() !void {
        try zplatform.init(.{ .events = true });
        defer zplatform.quit();
        var watched: WatchRemover = .{};
        const watch = try zplatform.events.addWatch(&watched);
        var passing: WatchRemover = .{};
        const filter = zplatform.events.setFilter(&passing);
        defer filter.remove();
        try pushQuit();
        watch.remove();
        try pushQuit();
        if (watched.calls != 1) return error.WrongCount;
    }

    pub fn @"events-watch-removed-in-watch"() !void {
        try zplatform.init(.{ .events = true });
        defer zplatform.quit();
        var remover: WatchRemover = .{};
        const first = try zplatform.events.addWatch(&remover);
        defer first.remove();
        var watched: WatchRemover = .{};
        remover.target = try zplatform.events.addWatch(&watched);
        try pushQuit();
        try pushQuit();
        if (remover.calls != 2 or watched.calls != 0) return error.WrongCount;
    }

    pub fn @"asyncio-close-twice"() !void {
        var file = try closedFile();
        try file.close(false, null);
    }

    pub fn @"asyncio-read-before-close"() !void {
        zplatform.app.setMainReady();
        const queue = try zplatform.asyncio.Queue.create();
        defer queue.destroy();
        var file = try queue.open(existingFile(), .read);
        var buffer: [4]u8 = undefined;
        if (try file.getSize() < buffer.len) return error.ShortFile;
        try file.read(&buffer, 0, null);
        const outcome = queue.waitResult(std.Io.Threaded.global_single_threaded.io(), .none) orelse return error.NoOutcome;
        if (outcome.result != .complete or outcome.task.read.data().len != buffer.len) return error.WrongRead;
        try file.close(false, null);
    }

    pub fn @"window-destroy-dialog-parent"() !void {
        const all = try DialogWindows.open();
        try destroyInChosen(all.parent, all.parent);
    }

    pub fn @"window-destroy-above-dialog-parent"() !void {
        const all = try DialogWindows.open();
        try destroyInChosen(all.parent, all.above);
    }

    /// Inside `chosen` a window that is not the parent's, and a child of the
    /// parent, may go; after it the parent may.
    pub fn @"window-destroy-after-dialog"() !void {
        const all = try DialogWindows.open();
        try destroyInChosen(all.parent, all.other);
        try destroyInChosen(all.parent, all.below);
        all.parent.destroy();
        all.above.destroy();
    }

    pub fn @"iconv-convert-after-close"() !void {
        var converter = try closedConverter();
        var output: [8]u8 = undefined;
        _ = try converter.convert("a", &output);
    }

    pub fn @"iconv-convert-nothing-after-close"() !void {
        var converter = try closedConverter();
        _ = try converter.convert("", &.{});
    }

    pub fn @"iconv-reset-after-close"() !void {
        var converter = try closedConverter();
        var output: [8]u8 = undefined;
        _ = try converter.reset(&output);
    }

    pub fn @"iconv-close-twice"() !void {
        var converter = try closedConverter();
        converter.close();
    }

    pub fn @"iconv-convert-before-close"() !void {
        var converter = try zplatform.iconv.open("UTF-16LE", "UTF-8");
        var output: [2]u8 = undefined;
        const progress = try converter.convert("a", &output);
        _ = try converter.reset(&output);
        converter.close();
        if (progress.read != 1 or progress.written != 2) return error.WrongProgress;
    }

    pub fn @"sort-less-or-equal"() !void {
        sortEqual(LessOrEqual{});
    }

    pub fn @"sort-changing-order"() !void {
        var changing: Changing = .{ .honest = equal_items };
        sortEqual(&changing);
    }

    pub fn @"sort-consistent-order"() !void {
        sortEqual(Consistent{});
    }

    pub fn @"text-copy-empty-buffer"() !void {
        var buffer: [1]u8 = undefined;
        _ = zplatform.text.copy(buffer[0..0], "");
    }

    pub fn @"text-print-short-buffer"() !void {
        var buffer: [3]u8 = undefined;
        _ = zplatform.text.print(&buffer, "", .{});
    }

    pub fn @"text-print-marker-only"() !void {
        var buffer: [4]u8 = undefined;
        if (!zplatform.text.print(&buffer, "{s}", .{"long"}).cut) return error.NotCut;
    }

    pub fn @"text-to-wide-empty-buffer"() !void {
        var buffer: [1]zplatform.text.WideChar = undefined;
        _ = zplatform.text.toWide(buffer[0..0], "");
    }

    pub fn @"text-copy-wide-empty-buffer"() !void {
        var buffer: [1]zplatform.text.WideChar = undefined;
        _ = zplatform.text.copyWide(buffer[0..0], &.{});
    }

    pub fn @"text-terminator-only"() !void {
        var bytes: [1]u8 = undefined;
        var wide: [1]zplatform.text.WideChar = undefined;
        if (!zplatform.text.copy(&bytes, "a").cut) return error.NotCut;
        if (!zplatform.text.toWide(&wide, "a").cut) return error.NotCut;
        if (!zplatform.text.copyWide(&wide, &.{'a'}).cut) return error.NotCut;
    }

    pub fn @"text-scan-base-one"() !void {
        _ = try zplatform.text.scanInt(i32, "0", 1);
    }

    pub fn @"text-scan-base-37"() !void {
        _ = try zplatform.text.scanInt(i32, "0", 37);
    }

    pub fn @"text-scan-base-36"() !void {
        if ((try zplatform.text.scanInt(i32, "z", 36)).value != 35) return error.WrongValue;
    }

    const Nested = struct {
        pub fn init(_: void) Nested {
            return .{};
        }
        pub fn iterate(_: *Nested) error{NestedRunFailed}!zplatform.app.Flow {
            zplatform.app.run(Nested, {}) catch return error.NestedRunFailed;
            return .success;
        }
        pub fn event(_: *Nested, _: *const zplatform.events.Event) zplatform.app.Flow {
            return .@"continue";
        }
        pub fn quit(_: *Nested, _: zplatform.app.Outcome) void {}
    };

    pub fn @"app-run-while-running"() !void {
        try zplatform.app.run(Nested, {});
    }

    pub fn @"memory-free-aligned"() !void {
        if (!builtin.optimize.runtimeSafety()) return;
        try zplatform.memory.set(std.heap.smp_allocator);
        const block = try zplatform.memory.allocator.alignedAlloc(u8, .@"64", 100);
        zplatform.c.stdinc.SDL_free(block.ptr);
    }

    pub fn @"memory-aligned-free-aligned"() !void {
        try zplatform.memory.set(std.heap.smp_allocator);
        const block = try zplatform.memory.allocator.alignedAlloc(u8, .@"64", 100);
        zplatform.memory.allocator.free(block);
        if (zplatform.memory.counts().live != 0) return error.StillAllocated;
    }

    pub fn @"tray-ended-destroy"() !void {
        endedTray().destroy();
    }

    pub fn @"tray-ended-create-menu"() !void {
        _ = try endedTray().createMenu();
    }

    pub fn @"tray-ended-menu-count"() !void {
        _ = endedMenu().getEntryCount();
    }

    pub fn @"tray-ended-menu-insert"() !void {
        _ = try endedMenu().insertButtonAt(null, "late", .{});
    }

    pub fn @"tray-ended-entry-remove"() !void {
        endedEntry().remove();
    }

    pub fn @"tray-ended-entry-label"() !void {
        try endedEntry().setLabel("late");
    }

    pub fn @"tray-ended-entry-callback"() !void {
        const Context = struct {
            pub fn clicked(_: *const @This(), _: ?*zplatform.tray.Entry) void {}
        };
        const context: Context = .{};
        endedEntry().setCallback(&context);
    }

    pub fn @"hook-remove-under-later"() !void {
        var first: HookContext = .{};
        var second: HookContext = .{};
        const lower = try setHook(&first);
        _ = try setHook(&second);
        lower.remove();
    }

    // The two registrations hand SDL one pair, so only their serials differ.
    pub fn @"hook-remove-under-later-same-context"() !void {
        var context: HookContext = .{};
        const lower = try setHook(&context);
        _ = try setHook(&context);
        lower.remove();
    }

    pub fn @"hook-remove-twice"() !void {
        var context: HookContext = .{};
        const hook = try setHook(&context);
        hook.remove();
        hook.remove();
    }

    pub fn @"hook-remove-old-after-set-again"() !void {
        var context: HookContext = .{};
        const old = try setHook(&context);
        old.remove();
        _ = try setHook(&context);
        old.remove();
    }

    pub fn @"hook-remove-in-order"() !void {
        var first: HookContext = .{};
        var second: HookContext = .{};
        const lower = try setHook(&first);
        const middle = try setHook(&second);
        const upper = try setHook(&second);
        upper.remove();
        middle.remove();
        lower.remove();
    }
};

const float_stereo: zplatform.audio.Spec = .{ .format = .f32, .channels = 2, .freq = 48000 };

/// Mixes 4 bytes of signed 16-bit samples into a destination of `len`.
fn mix(comptime len: usize) !void {
    const src: [4]u8 = .{ 1, 0, 2, 0 };
    var dst: [len]u8 = @splat(0);
    try zplatform.audio.mix(&dst, &src, .s16le, 1);
}

/// Reads 4 bytes from an app's stream whose `read` says it gave `count`.
fn streamCount(count: usize) !void {
    const Source = struct {
        count: usize,

        pub fn read(self: *const @This(), buffer: []u8) zplatform.iostream.ReadResult {
            @memset(buffer, 0);
            return .{ .bytes = self.count };
        }
    };
    const source: Source = .{ .count = count };
    const stream = try zplatform.iostream.IoStream.open(&source);
    defer stream.close() catch {};
    var buffer: [4]u8 = undefined;
    const part = try stream.read(&buffer);
    if (part.len != 4) return error.ShortRead;
}

/// A file closed on its queue, with the close's outcome not collected: SDL
/// still holds its record of the file, and one of its threads has had time
/// to free the stream under it. That is the state in which SDL would read
/// freed memory for the file's size.
fn closedFile() !zplatform.asyncio.File {
    zplatform.app.setMainReady();
    const queue = try zplatform.asyncio.Queue.create();
    var file = try queue.open(existingFile(), .read);
    try file.close(false, null);
    zplatform.c.timer.SDL_Delay(50);
    return file;
}

/// A file every system has: its shell.
fn existingFile() [:0]const u8 {
    if (builtin.target.os.tag != .windows) return "/bin/sh";
    return std.mem.span(zplatform.c.stdinc.SDL_getenv("ComSpec") orelse "C:\\Windows\\System32\\cmd.exe");
}

/// The windows of the dialog cases: `above` has the child `parent`, which has
/// the child `below`; `other` is apart.
const DialogWindows = struct {
    above: *zplatform.video.Window,
    parent: *zplatform.video.Window,
    below: *zplatform.video.Window,
    other: *zplatform.video.Window,

    /// Makes every dialog impossible first, then opens the windows on the
    /// offscreen driver.
    fn open() !DialogWindows {
        const driver = zplatform.c.hints.SDL_HINT_FILE_DIALOG_DRIVER;
        try zplatform.hints.set(driver, "none", .{ .priority = .override });
        if (!std.mem.eql(u8, "none", zplatform.hints.get(driver) orelse "")) return error.HintNotSet;
        try zplatform.hints.set(zplatform.c.hints.SDL_HINT_VIDEO_DRIVER, "offscreen", .{ .priority = .override });
        try zplatform.init(.{ .video = true });
        const above = try create(null);
        const parent = try create(above);
        return .{ .above = above, .parent = parent, .below = try create(parent), .other = try create(null) };
    }

    /// An ordinary window, a child of `parent` if there is one. Its graphics
    /// are said to be external, or macOS would ask the driver for OpenGL.
    fn create(parent: ?*zplatform.video.Window) !*zplatform.video.Window {
        return zplatform.video.createWindow(.{ .width = 64, .height = 64, .parent = parent, .external_graphics_context = true });
    }
};

/// Asks for a folder dialog on `parent`, which SDL refuses, and destroys
/// `window` inside the `chosen` that says so.
fn destroyInChosen(parent: *zplatform.video.Window, window: *zplatform.video.Window) !void {
    const Destroys = struct {
        window: *zplatform.video.Window,
        failures: usize = 0,

        pub fn chosen(self: *@This(), selection: zplatform.dialog.Selection) void {
            if (selection == .failed) self.failures += 1;
            self.window.destroy();
        }
    };
    var destroys: Destroys = .{ .window = window };
    try zplatform.dialog.showOpenFolder(.{ .window = parent }, &destroys);
    if (destroys.failures != 1) return error.NotRefused;
}

fn closedConverter() !zplatform.iconv.Converter {
    var converter = try zplatform.iconv.open("UTF-16LE", "UTF-8");
    converter.close();
    return converter;
}

/// Enough items for SDL to divide them, all equal: an order that says `.lt`
/// for two equal items then never stops SDL's walk through them.
const equal_items = 100;

fn sortEqual(context: anytype) void {
    var items: [equal_items]u32 = @splat(7);
    zplatform.sort.qsort(u32, &items, context);
}

const Consistent = struct {
    pub fn compare(_: @This(), a: u32, b: u32) std.math.Order {
        return std.math.order(a, b);
    }
};

const LessOrEqual = struct {
    pub fn compare(_: @This(), a: u32, b: u32) std.math.Order {
        return if (a <= b) .lt else .gt;
    }
};

/// An order that is consistent for its first `honest` answers, which are
/// `qsort`'s own check of each item, and says `.lt` to everything after.
const Changing = struct {
    honest: usize,

    pub fn compare(self: *Changing, a: u32, b: u32) std.math.Order {
        if (self.honest == 0) return .lt;
        self.honest -= 1;
        return std.math.order(a, b);
    }
};

/// Zeros where one of SDL's tray structs was.
var tray_zeros: [8192]u8 align(16) = @splat(0);

fn endedTray() *zplatform.tray.Tray {
    // safe: an address zplatform.tray looks up and refuses; it is never read through.
    return zplatform.tray.Tray.fromRaw(@ptrCast(&tray_zeros));
}

fn endedMenu() *zplatform.tray.Menu {
    // safe: as endedTray's.
    return zplatform.tray.Menu.fromRaw(@ptrCast(&tray_zeros));
}

fn endedEntry() *zplatform.tray.Entry {
    // safe: as endedTray's.
    return zplatform.tray.Entry.fromRaw(@ptrCast(&tray_zeros));
}

/// A context for the target's native hook. No case has SDL call it.
const HookContext = struct {
    calls: usize = 0,

    pub fn message(self: *HookContext, native: *zplatform.system.WindowsMessage) bool {
        _ = native;
        self.calls += 1;
        return true;
    }

    pub fn event(self: *HookContext, native: *zplatform.system.X11Event) bool {
        _ = native;
        self.calls += 1;
        return true;
    }
};

const NativeHook = if (builtin.target.os.tag == .windows)
    zplatform.system.WindowsMessageHook
else
    zplatform.system.X11EventHook;

fn setHook(context: *HookContext) !NativeHook {
    if (comptime builtin.target.os.tag == .windows) {
        return zplatform.system.setWindowsMessageHook(context);
    } else {
        return zplatform.system.setX11EventHook(context);
    }
}

/// Puts 4 samples on each channel of a 16-bit stereo stream from buffers
/// of `T` of `len` samples, the second channel's short when `len` is.
fn planar(comptime T: type, comptime len: usize) !void {
    const spec: zplatform.audio.Spec = .{ .format = .s16, .channels = 2, .freq = 8000 };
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
    var buffer: [len]zplatform.hid.WideChar = undefined;
    try refused(hidDevice().getManufacturerString(&buffer));
}

/// A device SDL does not know, so it refuses each call that reaches it.
fn hidDevice() zplatform.hid.Device {
    // safe: a pointer SDL looks up in its table of live objects and never reads through; no device lives there.
    return .fromRaw(@ptrFromInt(@alignOf(usize)));
}

/// Passes when `result` is SDL's refusal.
fn refused(result: anytype) !void {
    if (result) |_| return error.NotRefused else |failure| switch (failure) {
        error.SdlFailed => {},
    }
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
    try zplatform.init(.{ .gamepad = true });
    const virtual = try zplatform.joystick.attachVirtual(.{ .type = .gamepad, .naxes = 6, .nbuttons = 15, .name = pad_name }, null);
    try map(virtual.id.getGuid(), "zplatform mapped pad");
    return zplatform.gamepad.open(virtual.id);
}

/// Gives `guid` a mapping named `name`, in place of the one it has.
fn map(guid: zplatform.guid.Guid, name: []const u8) !void {
    var text: [128]u8 = undefined;
    const mapping = try std.mem.printSentinel(&text, "{s},{s},a:b0,b:b1,leftx:a0,lefty:a1", .{ &std.fmt.bytesToHex(guid.data, .lower), name }, 0);
    _ = try zplatform.gamepad.addMapping(mapping);
}

/// Detaches `pad`'s virtual joystick, and then gives its GUID a mapping of
/// another name.
fn remapUnplugged(pad: *zplatform.gamepad.Gamepad) !void {
    const virtual: zplatform.joystick.Virtual = .{ .id = try pad.getId() };
    const guid = virtual.id.getGuid();
    try virtual.detach();
    try map(guid, "zplatform later pad");
}

/// Stops the program, naming why, when SDL reads `pad`'s name from a block
/// it freed: SDL_GetGamepadName compares and copies `gamepad->name`, which
/// points into the mapping (SDL_gamepad.c:2003, :3993).
fn stopAtFreedName(pad: *zplatform.gamepad.Gamepad) !void {
    const name = std.mem.span(zplatform.c.gamepad.SDL_GetGamepadName(pad.toRaw()) orelse return error.NoName);
    if (name.len > 0 and std.mem.allEqual(u8, name, freed_byte)) {
        std.debug.print("{s}: {d} bytes of the seam's 0x{x} pattern\n", .{ freed_name, name.len, freed_byte });
        std.process.exit(1);
    }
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

    fn create(format: zplatform.pixels.Format, access: render.TextureAccess) !Fixture {
        const target = try Surface.create(side, side, .argb8888);
        errdefer target.destroy();
        const renderer = try render.createSoftwareRenderer(target);
        errdefer renderer.destroy();
        return .{ .target = target, .renderer = renderer, .texture = try renderer.createTexture(.{ .format = format, .access = access, .width = side, .height = side }) };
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
