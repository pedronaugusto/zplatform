const std = @import("std");
const audio = @import("audio.zig");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const events = @import("events.zig");
const init = @import("init.zig");
const iostream = @import("iostream.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");

const AudioDeviceId = audio.DeviceId;
const AudioFormat = audio.Format;
const AudioSpec = audio.Spec;
const Stream = audio.Stream;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualSlices = std.testing.expectEqualSlices;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const flags: init.InitFlags = .{ .audio = true };

const stereo: AudioSpec = .{ .format = .f32, .channels = 2, .freq = 48000 };
const mono16: AudioSpec = .{ .format = .s16, .channels = 1, .freq = 8000 };
/// The lowest formats SDL opens a physical device at: what the disk driver
/// then writes and reads.
const floor_playback: AudioSpec = .{ .format = .s16, .channels = 2, .freq = 44100 };
const floor_recording: AudioSpec = .{ .format = .s16, .channels = 1, .freq = 44100 };

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    try expect(std.mem.find(u8, err.lastError(), needle) != null);
}

/// Waits up to five seconds for `done(context)`, which another thread
/// (SDL's audio thread) makes true.
fn waitFor(context: anytype, comptime done: fn (@TypeOf(context)) bool) !void {
    var waited: u32 = 0;
    while (!done(context)) : (waited += 1) {
        if (waited == 5_000) return error.TimedOut;
        c.timer.SDL_Delay(1);
    }
}

fn drained(stream: *Stream) bool {
    return stream.getQueued() == 0;
}

/// An ID no device has: SDL's IDs count up from 2 in steps of 4.
const unknown_device: AudioDeviceId = @fromBackingInt(0x7FFF_FFF3);

//=============================================================================
// Mirrors
//=============================================================================

test "the sample formats are SDL's values, and their accessors are SDL's macros" {
    try headless.setUp();
    try expectEqual(c.audio.SDL_AUDIO_S16, @backingInt(AudioFormat.s16));
    try expectEqual(c.audio.SDL_AUDIO_S32, @backingInt(AudioFormat.s32));
    try expectEqual(c.audio.SDL_AUDIO_F32, @backingInt(AudioFormat.f32));
    try expectEqual(AudioFormat.s16, AudioFormat.of(i16));
    try expectEqual(AudioFormat.f32, AudioFormat.of(f32));
    try expectEqual(AudioFormat.u8, AudioFormat.of(u8));
    try expectEqual(AudioFormat.s8, AudioFormat.of(i8));
    try expectEqual(AudioFormat.s32, AudioFormat.of(i32));
    try expectEqual(AudioFormat.s16be, AudioFormat.define(true, true, false, 16));
    try expectEqual(AudioFormat.f32le, AudioFormat.define(true, false, true, 32));
    try expectEqual(AudioFormat.u8, AudioFormat.define(false, false, false, 8));

    for (std.enums.values(AudioFormat)) |format| {
        const raw = @backingInt(format);
        try expectEqual(@as(u8, @intCast(c.audio.SDL_AUDIO_BITSIZE(raw))), format.bitSize());
        try expectEqual(@as(u8, @intCast(c.audio.SDL_AUDIO_BYTESIZE(raw))), format.byteSize());
        try expectEqual(format.isInt(), !format.isFloat());
        try expectEqual(format.isLittleEndian(), !format.isBigEndian());
        try expectEqual(format.isUnsigned(), !format.isSigned());
    }
    try expect(AudioFormat.f32be.isFloat() and AudioFormat.f32be.isBigEndian() and AudioFormat.f32be.isSigned());
    try expect(AudioFormat.u8.isUnsigned() and AudioFormat.u8.isInt());
    try expectEqual(@as(u8, 4), AudioFormat.s32le.byteSize());

    try expectEqualStrings("SDL_AUDIO_S16LE", AudioFormat.s16le.getName());
    try expectEqualStrings("SDL_AUDIO_F32BE", AudioFormat.f32be.getName());
    const odd: AudioFormat = @fromBackingInt(0x1234);
    try expect(std.enums.tagName(AudioFormat, odd) == null);
    try expectEqualStrings("SDL_AUDIO_UNKNOWN", odd.getName());
    try expectEqual(@as(u8, 0x80), AudioFormat.u8.getSilenceValue());
    try expectEqual(@as(u8, 0), AudioFormat.s16.getSilenceValue());
    try expectEqual(@as(u8, 0), AudioFormat.f32.getSilenceValue());
}

test "a spec's frame size is SDL's, and the device IDs are the event's" {
    try headless.setUp();
    try expectEqual(@as(usize, 8), stereo.frameSize());
    try expectEqual(@as(usize, 2), mono16.frameSize());
    try expect(@FieldType(events.AudioDeviceEvent, "which") == AudioDeviceId);
    try expectEqual(c.audio.SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, @backingInt(AudioDeviceId.default_playback));
    try expectEqual(c.audio.SDL_AUDIO_DEVICE_DEFAULT_RECORDING, @backingInt(AudioDeviceId.default_recording));
    // The bits, read for any value: the default IDs read as physical.
    try expect(AudioDeviceId.default_playback.isPlayback());
    try expect(!AudioDeviceId.default_recording.isPlayback());
    try expect(AudioDeviceId.default_playback.isPhysical());
}

//=============================================================================
// Drivers and devices
//=============================================================================

test "the drivers are listed, and the dummy driver runs headless" {
    try headless.setUp();
    const count = audio.getNumDrivers();
    try expect(count > 0);
    var dummy = false;
    var disk = false;
    for (0..count) |index| {
        const name = audio.getDriver(index).?;
        dummy = dummy or std.mem.eql(u8, name, "dummy");
        disk = disk or std.mem.eql(u8, name, "disk");
    }
    try expect(dummy and disk);
    try expect(audio.getDriver(count) == null);
    try expect(audio.getDriver(std.math.maxInt(usize)) == null);

    try init.init(flags);
    defer init.quitSubSystem(flags);
    try expectEqualStrings("dummy", audio.getCurrentDriver().?);
}

test "without audio running, the device calls fail" {
    try headless.setUp();
    try expect(!init.wasInit(.{}).audio);
    try expect(audio.getCurrentDriver() == null);
    try expectError(error.SdlFailed, audio.getPlaybackDevices());
    try expectError(error.SdlFailed, audio.getRecordingDevices());
    try expectError(error.SdlFailed, AudioDeviceId.default_playback.getName());
    try expectError(error.SdlFailed, AudioDeviceId.default_playback.open(null));
}

test "the dummy driver lists one device each way, whose queries read back" {
    try headless.setUp();
    try init.init(flags);
    defer init.quitSubSystem(flags);

    const playback = try audio.getPlaybackDevices();
    defer playback.deinit();
    try expectEqual(@as(usize, 1), playback.items.len);
    const recording = try audio.getRecordingDevices();
    defer recording.deinit();
    try expectEqual(@as(usize, 1), recording.items.len);

    for ([_]AudioDeviceId{ playback.items[0], recording.items[0] }, [_]bool{ true, false }) |id, plays| {
        try expect(id.isPhysical());
        try expectEqual(plays, id.isPlayback());
        try expect((try id.getName()).len > 0);
        const format = try id.getFormat();
        try expect(format.spec.channels > 0 and format.spec.freq > 0 and format.sample_frames > 0);
        // The dummy devices keep SDL's own channel order.
        try expect((try id.getChannelMap()) == null);
    }
    // The default IDs answer for the current default.
    try expect((try AudioDeviceId.default_playback.getName()).len > 0);
    _ = try AudioDeviceId.default_recording.getFormat();

    try expectError(error.SdlFailed, unknown_device.getName());
    try expectError(error.SdlFailed, unknown_device.getFormat());
    try expectError(error.SdlFailed, unknown_device.getChannelMap());
    try expectError(error.SdlFailed, unknown_device.open(null));
}

test "an opened device pauses, resumes and sets its gain, and fails once closed" {
    try headless.setUp();
    try init.init(flags);
    defer init.quitSubSystem(flags);

    const device = try AudioDeviceId.default_playback.open(null);
    try expect(!device.id.isPhysical());
    try expect(device.id.isPlayback());
    try expect(!device.paused());
    try device.pause();
    try expect(device.paused());
    try device.unpause();
    try expect(!device.paused());
    try expectEqual(@as(f32, 1), try device.getGain());
    try device.setGain(0.25);
    try expectEqual(@as(f32, 0.25), try device.getGain());
    try expectError(error.SdlFailed, device.setGain(-1));
    // The opened device's name and format are its physical device's.
    try expect((try device.id.getName()).len > 0);
    // Opening an opened device's ID opens another on the same hardware.
    const second = try device.id.open(null);
    try expect(second.id != device.id);
    second.close();

    device.close();
    try expectError(error.SdlFailed, device.pause());
    try expectError(error.SdlFailed, device.unpause());
    try expect(!device.paused());
    try expectError(error.SdlFailed, device.getGain());
    try expectError(error.SdlFailed, device.setGain(1));
    // A physical device is no logical one.
    const playback = try audio.getPlaybackDevices();
    defer playback.deinit();
    const physical: audio.Device = .{ .id = playback.items[0] };
    try expectError(error.SdlFailed, physical.pause());
}

//=============================================================================
// Streams on devices
//=============================================================================

test "a stream bound to the dummy device drains, and binding follows SDL's rules" {
    try headless.setUp();
    try init.init(flags);
    defer init.quitSubSystem(flags);

    const device = try AudioDeviceId.default_playback.open(null);
    defer device.close();
    const stream = try audio.createStream(stereo, null);
    defer stream.destroy();
    try expect(stream.getDevice() == null);
    try expectMessage("not bound");
    try expectError(error.SdlFailed, stream.pauseDevice());
    try expectError(error.SdlFailed, stream.resumeDevice());
    try expect(!stream.devicePaused());

    try device.bindStream(stream);
    try expectEqual(device.id, stream.getDevice().?);
    // The device set the stream's output to its own format.
    const formats = stream.getFormat();
    try expectEqual(stereo, formats.input.?);
    try expectEqual((try device.id.getFormat()).spec, formats.output.?);

    var samples: [4800 * 2]f32 = undefined;
    for (&samples, 0..) |*sample, i| sample.* = @sin(@as(f32, @floatFromInt(i)) * 0.01) * 0.5;
    try stream.putSamples(f32, &samples);
    try expect(stream.getQueued() > 0);
    // The device may run at another rate, and a resampling stream keeps
    // its last frames until flushed.
    try stream.flush();
    try waitFor(stream, drained);

    try stream.pauseDevice();
    try expect(stream.devicePaused());
    try expect(device.paused());
    try stream.resumeDevice();
    try expect(!device.paused());

    // A stream binds once: the wrapper refuses a bound one before SDL,
    // whose own check trips a wrong assertion first (UPSTREAM.md), to this
    // device and to another alike.
    const other = try audio.createStream(stereo, null);
    defer other.destroy();
    try expectError(error.AlreadyBound, device.bindStream(stream));
    const second = try AudioDeviceId.default_playback.open(null);
    defer second.close();
    try expectError(error.AlreadyBound, second.bindStream(stream));
    try expectEqual(device.id, stream.getDevice().?);
    // Binding several is all or nothing, and a stream listed twice, which
    // SDL would link to itself, is refused as bound.
    try expectError(error.AlreadyBound, device.bindStreams(&.{ other, stream }));
    try expect(other.getDevice() == null);
    try expectError(error.AlreadyBound, device.bindStreams(&.{ other, other }));
    try expect(other.getDevice() == null);
    try device.bindStreams(&.{other});
    try expectEqual(device.id, other.getDevice().?);
    audio.unbindStreams(&.{ stream, other });
    try expect(stream.getDevice() == null and other.getDevice() == null);
    try device.bindStreams(&.{});
    try device.bindStream(stream);
    stream.unbind();
    try expect(stream.getDevice() == null);
    stream.unbind();

    // Streams bind to opened devices, not physical ones.
    const playback = try audio.getPlaybackDevices();
    defer playback.deinit();
    const physical: audio.Device = .{ .id = playback.items[0] };
    try expectError(error.SdlFailed, physical.bindStream(stream));
    try expectMessage("not raw physical devices");
}

test "a stream listed twice is unbound once, and its device goes on" {
    try headless.setUp();
    try init.init(flags);
    defer init.quitSubSystem(flags);
    const device = try AudioDeviceId.default_playback.open(null);
    defer device.close();
    const stream = try audio.createStream(stereo, null);
    defer stream.destroy();
    const other = try audio.createStream(stereo, null);
    defer other.destroy();
    try device.bindStreams(&.{ stream, other });
    audio.unbindStreams(&.{ stream, other, stream, stream });
    try expect(stream.getDevice() == null and other.getDevice() == null);

    // The device's thread takes its lock for every buffer: had this thread
    // kept one, nothing would drain the stream.
    try device.bindStream(stream);
    const samples: [480 * 2]f32 = @splat(0);
    try stream.putSamples(f32, &samples);
    try stream.flush();
    try waitFor(stream, drained);
}

/// A get callback that feeds `additional` bytes of silence, counting its
/// calls and noting its thread.
const Feeder = struct {
    calls: std.atomic.Value(u32) = .init(0),
    thread: std.atomic.Value(std.Thread.Id) = .init(0),
    lock_held: std.atomic.Value(bool) = .init(true),

    /// `stream` is a `*Stream` or a `*DeviceStream`, as the stream fed is.
    pub fn get(self: *Feeder, stream: anytype, additional: usize, total: usize) void {
        self.thread.store(std.Thread.getCurrentId(), .monotonic);
        if (additional > total) self.lock_held.store(false, .monotonic);
        const silence: [4096]u8 = @splat(0);
        var left = additional;
        while (left > 0) {
            const part = @min(left, silence.len);
            stream.putData(silence[0..part]) catch return;
            left -= part;
        }
        _ = self.calls.fetchAdd(1, .release);
    }
};

fn fedThrice(feeder: *Feeder) bool {
    return feeder.calls.load(.acquire) >= 3;
}

test "a get callback runs on SDL's audio thread and feeds the device" {
    try headless.setUp();
    try init.init(flags);
    defer init.quitSubSystem(flags);
    const live = callback.live();

    const device = try AudioDeviceId.default_playback.open(null);
    defer device.close();
    const stream = try audio.createStream(stereo, null);
    defer stream.destroy();
    var feeder: Feeder = .{};
    const fed = stream.setGetCallback(&feeder);
    if (live) |before| try expectEqual(before + 1, callback.live().?);
    try device.bindStream(stream);
    try waitFor(&feeder, fedThrice);
    try expect(feeder.thread.load(.monotonic) != std.Thread.getCurrentId());
    try expect(feeder.lock_held.load(.monotonic));
    fed.remove();
    if (live) |before| try expectEqual(before, callback.live().?);
    // Removed under the stream's lock: no call comes after.
    const calls = feeder.calls.load(.acquire);
    c.timer.SDL_Delay(50);
    try expectEqual(calls, feeder.calls.load(.acquire));
}

/// A postmix callback that counts its calls and checks what SDL hands it.
const Tap = struct {
    calls: std.atomic.Value(u32) = .init(0),
    float: std.atomic.Value(bool) = .init(true),
    whole: std.atomic.Value(bool) = .init(true),

    pub fn postmix(self: *Tap, spec: AudioSpec, buffer: []f32) void {
        if (spec.format != AudioFormat.f32) self.float.store(false, .monotonic);
        if (buffer.len == 0 or buffer.len % @as(usize, @intCast(spec.channels)) != 0) self.whole.store(false, .monotonic);
        // The callback may change the mix in place.
        @memset(buffer, 0);
        _ = self.calls.fetchAdd(1, .release);
    }
};

fn tapped(tap: *Tap) bool {
    return tap.calls.load(.acquire) >= 3;
}

test "a postmix callback sees the device's mix as floats" {
    try headless.setUp();
    try init.init(flags);
    defer init.quitSubSystem(flags);

    const device = try AudioDeviceId.default_playback.open(null);
    defer device.close();
    var tap: Tap = .{};
    const postmix = try device.setPostmixCallback(&tap);
    try waitFor(&tap, tapped);
    try expect(tap.float.load(.monotonic));
    try expect(tap.whole.load(.monotonic));
    postmix.remove();

    const closed = try AudioDeviceId.default_playback.open(null);
    closed.close();
    var unused: Tap = .{};
    const live = callback.live();
    try expectError(error.SdlFailed, closed.setPostmixCallback(&unused));
    if (live) |before| try expectEqual(before, callback.live().?);
}

fn recorded(stream: *Stream) bool {
    return stream.getAvailable() >= 512;
}

test "recording on the dummy device gives silence" {
    try headless.setUp();
    try init.init(flags);
    defer init.quitSubSystem(flags);

    const device = try AudioDeviceId.default_recording.open(null);
    defer device.close();
    try expect(!device.id.isPlayback());
    const stream = try audio.createStream(null, mono16);
    defer stream.destroy();
    try device.bindStream(stream);
    // The device set the input to its own format.
    try expectEqual((try device.id.getFormat()).spec, stream.getFormat().input.?);
    try waitFor(stream, recorded);
    var samples: [256]i16 = undefined;
    const got = try stream.getSamples(i16, &samples);
    try expectEqual(samples.len, got.len);
    for (got) |sample| try expectEqual(@as(i16, 0), sample);
}

/// Counts put callbacks, made on the putting thread.
const Watcher = struct {
    calls: u32 = 0,
    bytes: usize = 0,

    pub fn put(self: *Watcher, stream: *Stream, additional: usize, total: usize) void {
        _ = stream;
        std.debug.assert(additional == total);
        self.calls += 1;
        self.bytes += additional;
    }
};

test "a put callback runs during the put, on the putting thread" {
    try headless.setUp();
    const stream = try audio.createStream(mono16, mono16);
    defer stream.destroy();
    var watcher: Watcher = .{};
    const watch = stream.setPutCallback(&watcher);
    const samples = [_]i16{ 1, 2, 3, 4 };
    try stream.putSamples(i16, &samples);
    try expectEqual(@as(u32, 1), watcher.calls);
    try expectEqual(@as(usize, 8), watcher.bytes);
    watch.remove();
    try stream.putSamples(i16, &samples);
    try expectEqual(@as(u32, 1), watcher.calls);
}

test "a device stream opens paused, and destroying it closes its device" {
    try headless.setUp();
    try init.init(flags);
    defer init.quitSubSystem(flags);

    const stream = try audio.openDeviceStream(.default_playback, stereo);
    const id = stream.getDevice().?;
    const device: audio.Device = .{ .id = id };
    try expect(stream.devicePaused());
    try expectEqual(stereo, stream.getFormat().input.?);
    var feeder: Feeder = .{};
    const fed = stream.setGetCallback(&feeder);
    try stream.resumeDevice();
    try waitFor(&feeder, fedThrice);
    fed.remove();
    // Its binding cannot change: unbinding it or binding it elsewhere does
    // not compile (the build's device-stream-misuse checks), and its
    // device takes no other stream.
    const other = try audio.createStream(stereo, null);
    defer other.destroy();
    try expectError(error.SdlFailed, device.bindStream(other));
    try expectMessage("SDL_OpenAudioDeviceStream");
    try expectEqual(id, stream.getDevice().?);
    stream.destroy();
    try expectError(error.SdlFailed, device.getGain());

    try expectError(error.SdlFailed, audio.openDeviceStream(unknown_device, null));
}

test "a device stream is its own type, which the binding functions do not take" {
    try headless.setUp();
    // The misuse itself fails to compile, each case in a build of its own
    // (src/testing/device_stream_misuse/); this pins the types it rests on.
    try expect(*audio.DeviceStream != *Stream);
    try expect(@typeInfo(@TypeOf(audio.openDeviceStream)).@"fn".return_type.? == err.Error!*audio.DeviceStream);
    try expect(@typeInfo(@TypeOf(audio.Device.bindStream)).@"fn".param_types[1].? == *Stream);
    try expect(@typeInfo(@TypeOf(audio.Device.bindStreams)).@"fn".param_types[1].? == []const *Stream);
    try expect(@typeInfo(@TypeOf(audio.unbindStreams)).@"fn".param_types[0].? == []const *Stream);
    // One SDL type under both, and no state of their own.
    try expect(audio.DeviceStream.Raw == Stream.Raw);
    try expect(@sizeOf(*audio.DeviceStream) == @sizeOf(*Stream));
}

test "SDL's unbind of a device stream leaves the device reading it" {
    try headless.setUp();
    try init.init(flags);
    defer init.quitSubSystem(flags);
    // This pins the SDL behaviour `DeviceStream` rules out by having no
    // unbind (UPSTREAM.md), so that an upstream fix shows. The raw
    // stream's device is closed before the stream is destroyed, which is
    // safe.
    const raw = c.audio.SDL_OpenAudioDeviceStream(c.audio.SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, null, null, null) orelse
        return error.SdlFailed;
    const stream: *audio.DeviceStream = .fromRaw(raw);
    const id = stream.getDevice().?;
    var feeder: Feeder = .{};
    const fed = stream.setGetCallback(&feeder);
    try stream.resumeDevice();
    c.audio.SDL_UnbindAudioStream(raw);
    // The stream says it is unbound...
    try expect(stream.getDevice() == null);
    // ...and the device goes on reading it.
    try waitFor(&feeder, fedThrice);
    const before = feeder.calls.load(.acquire);
    const AfterUnbind = struct {
        before: u32,
        feeder: *Feeder,
        fn done(self: @This()) bool {
            return self.feeder.calls.load(.acquire) > self.before + 2;
        }
    };
    try waitFor(AfterUnbind{ .before = before, .feeder = &feeder }, AfterUnbind.done);
    fed.remove();
    // Closing the device lets go of the stream; destroying the stream
    // first would leave the device reading freed memory.
    c.audio.SDL_CloseAudioDevice(@backingInt(id));
    c.audio.SDL_DestroyAudioStream(raw);
}

//=============================================================================
// The disk driver: what is played is written to a file, and read back
//=============================================================================

/// Selects the disk driver, writing to `out_path` and reading from
/// `in_path`, and returns the audio log priority it replaced.
fn useDisk(out_path: [:0]const u8, in_path: [:0]const u8) !c.log.SDL_LogPriority {
    const override = c.hints.SDL_HINT_OVERRIDE;
    if (!c.hints.SDL_SetHintWithPriority(c.hints.SDL_HINT_AUDIO_DRIVER, "disk", override)) return error.SdlFailed;
    if (!c.hints.SDL_SetHintWithPriority(c.hints.SDL_HINT_AUDIO_DISK_OUTPUT_FILE, out_path, override)) return error.SdlFailed;
    if (!c.hints.SDL_SetHintWithPriority(c.hints.SDL_HINT_AUDIO_DISK_INPUT_FILE, in_path, override)) return error.SdlFailed;
    // The disk driver announces itself at SDL's critical priority, which
    // only a priority past every level silences.
    const priority = c.log.SDL_GetLogPriority(c.log.SDL_LOG_CATEGORY_AUDIO);
    c.log.SDL_SetLogPriority(c.log.SDL_LOG_CATEGORY_AUDIO, c.log.SDL_LOG_PRIORITY_COUNT);
    return priority;
}

fn leaveDisk(priority: c.log.SDL_LogPriority) void {
    _ = c.hints.SDL_ResetHint(c.hints.SDL_HINT_AUDIO_DISK_OUTPUT_FILE);
    _ = c.hints.SDL_ResetHint(c.hints.SDL_HINT_AUDIO_DISK_INPUT_FILE);
    c.log.SDL_SetLogPriority(c.log.SDL_LOG_CATEGORY_AUDIO, priority);
    headless.applyHints() catch {};
}

test "the disk driver writes what a stream played, and records what a file holds" {
    try headless.setUp();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var out_buffer: [128]u8 = undefined;
    const out_path = try std.mem.printSentinel(&out_buffer, ".zig-cache/tmp/{s}/played.raw", .{tmp.sub_path}, 0);
    var in_buffer: [128]u8 = undefined;
    const in_path = try std.mem.printSentinel(&in_buffer, ".zig-cache/tmp/{s}/recorded.raw", .{tmp.sub_path}, 0);

    // 1,600 samples of a ramp none of which is silence: 800 frames of
    // stereo to play, 1,600 of mono to record.
    var ramp: [1600]i16 = undefined;
    for (&ramp, 1..) |*sample, i| sample.* = @intCast(i * 17);
    try iostream.saveFile(in_path, std.mem.sliceAsBytes(&ramp));

    const priority = try useDisk(out_path, in_path);
    defer leaveDisk(priority);
    try init.init(flags);
    defer init.quitSubSystem(flags);
    try expectEqualStrings("disk", audio.getCurrentDriver().?);

    {
        // SDL raises the format asked for to its floor, and the disk
        // driver runs at that, so a stream in the floor's format reaches
        // the file as it was put.
        const device = try AudioDeviceId.default_playback.open(mono16);
        try expectEqual(floor_playback, (try device.id.getFormat()).spec);
        const stream = try audio.createStream(floor_playback, null);
        defer stream.destroy();
        try device.bindStream(stream);
        try stream.putSamples(i16, &ramp);
        try stream.flush();
        try waitFor(stream, drained);
        // The device writes the last buffer it took after the stream ran dry.
        c.timer.SDL_Delay(250);
        device.close();
    }
    const written = try iostream.loadFile(out_path);
    defer written.deinit();
    const bytes = written.items;
    const start = std.mem.find(u8, bytes, std.mem.sliceAsBytes(ramp[0..1])) orelse return error.NotPlayed;
    try expect(bytes.len - start >= @sizeOf(@TypeOf(ramp)));
    try expectEqualSlices(u8, std.mem.sliceAsBytes(&ramp), bytes[start..][0..@sizeOf(@TypeOf(ramp))]);
    for (bytes[0..start]) |byte| try expectEqual(@as(u8, 0), byte);

    {
        const device = try AudioDeviceId.default_recording.open(mono16);
        defer device.close();
        try expectEqual(floor_recording, (try device.id.getFormat()).spec);
        const stream = try audio.createStream(null, floor_recording);
        defer stream.destroy();
        try device.bindStream(stream);
        const RampRead = struct {
            fn done(s: *Stream) bool {
                return s.getAvailable() >= @sizeOf([1600]i16);
            }
        };
        try waitFor(stream, RampRead.done);
        var got: [1600]i16 = undefined;
        try expectEqualSlices(i16, &ramp, try stream.getSamples(i16, &got));
    }
}

//=============================================================================
// Streams on their own
//=============================================================================

test "a stream converts what is put in it, and its settings read back" {
    try headless.setUp();
    const stream = try audio.createStream(mono16, stereo);
    defer stream.destroy();
    try expectEqual(mono16, stream.getFormat().input.?);
    try expectEqual(stereo, stream.getFormat().output.?);
    const props = try stream.getProperties();
    try expectEqual(props, try stream.getProperties());

    var samples: [400]i16 = undefined;
    for (&samples, 0..) |*sample, i| sample.* = ([_]i16{ 0, 16384, -16384, 32767 })[i % 4];
    try stream.putSamples(i16, &samples);
    try expectEqual(@as(usize, samples.len * 2), stream.getQueued());
    try stream.flush();
    try expect(stream.getAvailable() > 0);
    var out: [8192]f32 = undefined;
    const got = try stream.getSamples(f32, &out);
    try expect(got.len > 0 and got.len % 2 == 0);
    try expectEqual(@as(usize, 0), stream.getAvailable());
    try expectEqual(@as(usize, 0), (try stream.getData(std.mem.sliceAsBytes(&out))).len);

    try expectEqual(@as(f32, 1), stream.getFrequencyRatio());
    try stream.setFrequencyRatio(2);
    try expectEqual(@as(f32, 2), stream.getFrequencyRatio());
    try expectError(error.SdlFailed, stream.setFrequencyRatio(0.001));
    try expectError(error.SdlFailed, stream.setFrequencyRatio(101));
    try expectEqual(@as(f32, 1), stream.getGain());
    try stream.setGain(0.5);
    try expectEqual(@as(f32, 0.5), stream.getGain());
    try expectError(error.SdlFailed, stream.setGain(-0.5));

    try stream.setFormat(null, mono16);
    try expectEqual(mono16, stream.getFormat().output.?);
    try expectError(error.SdlFailed, stream.setFormat(.{ .format = @fromBackingInt(0x1234), .channels = 1, .freq = 8000 }, null));
    try expectError(error.SdlFailed, stream.setFormat(.{ .format = .s16, .channels = 9, .freq = 8000 }, null));
    try expectError(error.SdlFailed, stream.setFormat(.{ .format = .s16, .channels = 1, .freq = 0 }, null));

    try stream.putSamples(i16, &samples);
    try stream.clear();
    try expectEqual(@as(usize, 0), stream.getQueued());
    try expectEqual(@as(usize, 0), stream.getAvailable());

    // Locks nest on one thread.
    const outer = stream.lock();
    const inner = stream.lock();
    try stream.putSamples(i16, samples[0..2]);
    inner.unlock();
    outer.unlock();
}

test "a stream's channel maps set, read back and reset" {
    try headless.setUp();
    const stream = try audio.createStream(stereo, stereo);
    defer stream.destroy();
    try expect(stream.getInputChannelMap() == null);
    try expect(stream.getOutputChannelMap() == null);
    try stream.setInputChannelMap(&.{ 1, 0 });
    {
        const map = stream.getInputChannelMap().?;
        defer map.deinit();
        try expectEqualSlices(c_int, &.{ 1, 0 }, map.items);
    }
    try stream.setOutputChannelMap(&.{ -1, 0 });
    {
        const map = stream.getOutputChannelMap().?;
        defer map.deinit();
        try expectEqualSlices(c_int, &.{ -1, 0 }, map.items);
    }
    // The swap takes effect: left comes out right.
    try stream.setOutputChannelMap(&.{ 0, 1 });
    try expect(stream.getOutputChannelMap() == null);
    try stream.putSamples(f32, &.{ 0.25, 0.75 });
    try stream.flush();
    var out: [2]f32 = undefined;
    try expectEqualSlices(f32, &.{ 0.75, 0.25 }, try stream.getSamples(f32, &out));
    // The identity map resets.
    try stream.setInputChannelMap(&.{ 0, 1 });
    try expect(stream.getInputChannelMap() == null);
    // The count must be the channel count.
    try expectError(error.SdlFailed, stream.setInputChannelMap(&.{0}));
    try expectError(error.SdlFailed, stream.setInputChannelMap(&.{ 0, 1, 2 }));
    try expectError(error.SdlFailed, stream.setOutputChannelMap(&.{ 0, 5 }));
}

test "a stream refuses partial frames and data before it has a format" {
    try headless.setUp();
    const unset = try audio.createStream(null, null);
    defer unset.destroy();
    try expect(unset.getFormat().input == null and unset.getFormat().output == null);
    try expectError(error.SdlFailed, unset.putData(&.{ 0, 0 }));
    var buffer: [4]u8 = undefined;
    try expectError(error.SdlFailed, unset.getData(&buffer));
    try expectEqual(@as(usize, 0), unset.getAvailable());
    try expect(unset.getInputChannelMap() == null);

    const stream = try audio.createStream(mono16, mono16);
    defer stream.destroy();
    try expectError(error.SdlFailed, stream.putData(&.{1}));
    try expectMessage("partial sample frames");
    // Nothing put is no failure.
    try stream.putData(&.{});

    try expectError(error.SdlFailed, audio.createStream(.{ .format = @fromBackingInt(0x1234), .channels = 1, .freq = 8000 }, null));
}

/// Counts the buffers SDL released from a no-copy put.
const Releases = struct {
    count: u32 = 0,
    bytes: usize = 0,

    pub fn release(self: *Releases, data: []const u8) void {
        self.count += 1;
        self.bytes += data.len;
    }
};

test "a no-copy put reads the caller's bytes and releases them once" {
    try headless.setUp();
    const live = callback.live();
    const stream = try audio.createStream(mono16, mono16);
    defer stream.destroy();
    const samples = [_]i16{ 5, 6, 7, 8 };
    const bytes = std.mem.sliceAsBytes(&samples);
    var releases: Releases = .{};

    // Released when a read moves on past its end: not by the read that
    // takes its last byte, but by one that goes on to data put after it.
    try stream.putDataNoCopy(bytes, &releases);
    try expectEqual(@as(u32, 0), releases.count);
    if (live) |before| try expectEqual(before + 1, callback.live().?);
    var out: [4]i16 = undefined;
    try expectEqualSlices(i16, &samples, try stream.getSamples(i16, &out));
    try expectEqual(@as(u32, 0), releases.count);
    try stream.putSamples(i16, samples[0..1]);
    _ = try stream.getSamples(i16, &out);
    try expectEqual(@as(u32, 1), releases.count);
    try expectEqual(bytes.len, releases.bytes);
    if (live) |before| try expectEqual(before, callback.live().?);

    // Released when cleared.
    try stream.putDataNoCopy(bytes, &releases);
    try stream.clear();
    try expectEqual(@as(u32, 2), releases.count);
    // Released after a flush, by the read after its last byte.
    try stream.putDataNoCopy(bytes, &releases);
    try stream.flush();
    _ = try stream.getSamples(i16, &out);
    try expectEqual(@as(u32, 2), releases.count);
    _ = try stream.getSamples(i16, &out);
    try expectEqual(@as(u32, 3), releases.count);
    // Released at once when empty.
    try stream.putDataNoCopy(&.{}, &releases);
    try expectEqual(@as(u32, 4), releases.count);
    // Released by the wrapper when SDL refuses it.
    try expectError(error.SdlFailed, stream.putDataNoCopy(bytes[0..3], &releases));
    try expectEqual(@as(u32, 5), releases.count);
    if (live) |before| try expectEqual(before, callback.live().?);
    // And when there are more bytes than SDL counts, which nothing reads.
    const past_int = @as([*]const u8, bytes.ptr)[0 .. @as(usize, std.math.maxInt(c_int)) + 1];
    try expectError(error.TooLong, stream.putDataNoCopy(past_int, &releases));
    try expectEqual(@as(u32, 6), releases.count);
    // Released when the stream is destroyed.
    const doomed = try audio.createStream(mono16, mono16);
    try doomed.putDataNoCopy(bytes, &releases);
    doomed.destroy();
    try expectEqual(@as(u32, 7), releases.count);
    if (live) |before| try expectEqual(before, callback.live().?);

    // With no context, the bytes outlive the stream.
    const static = struct {
        const kept = [_]i16{ 9, 10 };
    };
    try stream.putDataNoCopy(std.mem.sliceAsBytes(&static.kept), null);
    try expectEqualSlices(i16, &static.kept, try stream.getSamples(i16, &out));
}

test "quitting audio leaves a stream told to stay, and destroys a device stream all the same" {
    try headless.setUp();
    const samples: [16]u8 = @splat(0);
    var kept: Releases = .{};
    var ended: Releases = .{};
    const stream = stream: {
        try init.init(flags);
        defer init.quitSubSystem(flags);
        const stream = try audio.createStream(mono16, mono16);
        try (try stream.getProperties()).set(.SDL_PROP_AUDIOSTREAM_AUTO_CLEANUP_BOOLEAN, false);
        try stream.putDataNoCopy(&samples, &kept);
        // Opened paused, so nothing drains it.
        const device_stream = try audio.openDeviceStream(.default_playback, stereo);
        try (try device_stream.getProperties()).set(.SDL_PROP_AUDIOSTREAM_AUTO_CLEANUP_BOOLEAN, false);
        try device_stream.putDataNoCopy(&samples, &ended);
        break :stream stream;
    };
    // A stream releases what it holds when it is destroyed.
    try expectEqual(@as(u32, 1), ended.count);
    try expectEqual(@as(u32, 0), kept.count);
    stream.destroy();
    try expectEqual(@as(u32, 1), kept.count);
}

test "planar samples are interleaved, a null channel being silence" {
    try headless.setUp();
    const spec: AudioSpec = .{ .format = .s16, .channels = 2, .freq = 8000 };
    const stream = try audio.createStream(spec, spec);
    defer stream.destroy();
    const left = [_]i16{ 1, 2, 3 };
    const right = [_]i16{ 4, 5, 6, 99 };
    try stream.putPlanarSamples(i16, &.{ &left, &right }, 3);
    var out: [8]i16 = undefined;
    try expectEqualSlices(i16, &.{ 1, 4, 2, 5, 3, 6 }, try stream.getSamples(i16, &out));
    try stream.putPlanarSamples(i16, &.{ null, &right }, 2);
    try expectEqualSlices(i16, &.{ 0, 4, 0, 5 }, try stream.getSamples(i16, &out));
    // Missing channels are silent; extra ones are ignored.
    try stream.putPlanarSamples(i16, &.{&left}, 1);
    try stream.putPlanarSamples(i16, &.{ &left, &right, &left }, 1);
    try expectEqualSlices(i16, &.{ 1, 0, 1, 4 }, try stream.getSamples(i16, &out));

    try expectError(error.TooLong, stream.putPlanarSamples(i16, &.{}, std.math.maxInt(c_int)));

    const mono = try audio.createStream(mono16, mono16);
    defer mono.destroy();
    try expectError(error.SdlFailed, mono.putPlanarSamples(i16, &.{null}, 1));
    try expectError(error.SdlFailed, mono.putPlanarSamples(i16, &.{}, 1));
    try mono.putPlanarSamples(i16, &.{&left}, 3);
    try expectEqualSlices(i16, &left, try mono.getSamples(i16, &out));
}

//=============================================================================
// WAV, mixing and conversion
//=============================================================================

/// A WAV file of 16-bit mono PCM at 8,000 Hz holding `samples`.
fn wavFile(comptime samples: []const i16) [44 + samples.len * 2]u8 {
    var file: [44 + samples.len * 2]u8 = undefined;
    const data_len: u32 = samples.len * 2;
    @memcpy(file[0..4], "RIFF");
    std.mem.writeInt(u32, file[4..8], 36 + data_len, .little);
    @memcpy(file[8..16], "WAVEfmt ");
    std.mem.writeInt(u32, file[16..20], 16, .little);
    std.mem.writeInt(u16, file[20..22], 1, .little); // PCM
    std.mem.writeInt(u16, file[22..24], 1, .little); // channels
    std.mem.writeInt(u32, file[24..28], 8000, .little);
    std.mem.writeInt(u32, file[28..32], 16000, .little);
    std.mem.writeInt(u16, file[32..34], 2, .little);
    std.mem.writeInt(u16, file[34..36], 16, .little);
    @memcpy(file[36..40], "data");
    std.mem.writeInt(u32, file[40..44], data_len, .little);
    for (samples, 0..) |sample, i| std.mem.writeInt(i16, file[44 + i * 2 ..][0..2], sample, .little);
    return file;
}

test "a WAV file loads from memory and from a path, and a damaged one fails" {
    try headless.setUp();
    const samples = [_]i16{ 0, 1000, -1000, 32767, -32768, 7 };
    const file = wavFile(&samples);
    const io = try iostream.IoStream.fromConstMem(&file);
    defer io.close() catch {};
    const wav = try audio.loadWavIo(io);
    defer wav.deinit();
    try expectEqual(AudioSpec{ .format = .s16le, .channels = 1, .freq = 8000 }, wav.spec);
    var expected: [samples.len * 2]u8 = undefined;
    for (samples, 0..) |sample, i| std.mem.writeInt(i16, expected[i * 2 ..][0..2], sample, .little);
    try expectEqualSlices(u8, &expected, wav.data.items);

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buffer: [128]u8 = undefined;
    const path = try std.mem.printSentinel(&path_buffer, ".zig-cache/tmp/{s}/sound.wav", .{tmp.sub_path}, 0);
    try iostream.saveFile(path, &file);
    const from_path = try audio.loadWav(path);
    defer from_path.deinit();
    try expectEqualSlices(u8, wav.data.items, from_path.data.items);

    try expectError(error.SdlFailed, audio.loadWav(".zig-cache/tmp/zplatform-no-such-sound.wav"));
    const garbage_io = try iostream.IoStream.fromConstMem("RIFF but not a wave at all");
    defer garbage_io.close() catch {};
    try expectError(error.SdlFailed, audio.loadWavIo(garbage_io));
    // Cut short in its data: SDL's default is to keep what is there.
    const cut = try iostream.IoStream.fromConstMem(file[0 .. file.len - 3]);
    defer cut.close() catch {};
    const truncated = try audio.loadWavIo(cut);
    defer truncated.deinit();
    try expect(truncated.data.items.len < wav.data.items.len);
}

test "a WAV file of no samples loads as its format and no data" {
    try headless.setUp();
    const file = wavFile(&.{});
    const io = try iostream.IoStream.fromConstMem(&file);
    defer io.close() catch {};
    const wav = try audio.loadWavIo(io);
    defer wav.deinit();
    try expectEqual(AudioSpec{ .format = .s16le, .channels = 1, .freq = 8000 }, wav.spec);
    try expectEqual(@as(usize, 0), wav.data.items.len);
}

test "mixing adds and clips, and conversion makes a new buffer" {
    try headless.setUp();
    var dst = [_]i16{ 100, 32000, -32000, 0 };
    const src = [_]i16{ 50, 32000, -32000, 0 };
    try audio.mix(std.mem.sliceAsBytes(&dst), std.mem.sliceAsBytes(&src), .s16, 1);
    try expectEqualSlices(i16, &.{ 150, 32767, -32768, 0 }, &dst);
    try audio.mix(std.mem.sliceAsBytes(&dst), std.mem.sliceAsBytes(&src), .s16, 0);
    try expectEqualSlices(i16, &.{ 150, 32767, -32768, 0 }, &dst);
    try expectError(error.SdlFailed, audio.mix(std.mem.sliceAsBytes(&dst), std.mem.sliceAsBytes(&src), @fromBackingInt(0x1234), 1));

    const in = [_]i16{ 0, 16384, -16384, -32768 };
    const converted = try audio.convertSamples(mono16, std.mem.sliceAsBytes(&in), .{ .format = .f32, .channels = 1, .freq = 8000 });
    defer converted.deinit();
    try expectEqual(@as(usize, in.len * 4), converted.items.len);
    const floats: []align(1) const f32 = std.mem.bytesAsSlice(f32, converted.items);
    try expectEqualSlices(f32, &.{ 0, 0.5, -0.5, -1 }, &.{ floats[0], floats[1], floats[2], floats[3] });
    try expectError(error.SdlFailed, audio.convertSamples(mono16, std.mem.sliceAsBytes(&in)[0..3], stereo));
    try expectError(error.SdlFailed, audio.convertSamples(.{ .format = @fromBackingInt(0x1234), .channels = 1, .freq = 8000 }, &.{}, stereo));
}

//=============================================================================
// Each frame
//=============================================================================

/// One frame of feeding an unbound stream and draining it: put, read the
/// counts, get.
const StreamFrame = struct {
    stream: *Stream,
    in: []const u8,
    out: []u8,
    sum: usize = 0,

    pub fn run(self: *StreamFrame) !void {
        try self.stream.putData(self.in);
        self.sum +%= self.stream.getAvailable() + self.stream.getQueued();
        while (self.stream.getAvailable() > 0) _ = try self.stream.getData(self.out);
    }
};

test "a frame's put, counts and get on a stream allocate nothing once warmed up" {
    try headless.requireSeam();
    // As it comes, and converted (rate, channels and format).
    for ([_]AudioSpec{ stereo, mono16 }) |input| {
        const stream = try audio.createStream(input, stereo);
        defer stream.destroy();
        var in: [4096]u8 = @splat(0);
        var out: [16384]u8 = undefined;
        var frame: StreamFrame = .{ .stream = stream, .in = &in, .out = &out };
        // A few frames first, so the queue's pools and SDL's work buffers
        // reach their steady size.
        for (0..8) |_| try frame.run();
        try allocation.expectNone(&frame);
    }
}

/// What SDL's audio thread has asked of the seam, noted on that thread each time
/// it reads the stream.
const DeviceThread = struct {
    reads: std.atomic.Value(u32) = .init(0),
    allocations: std.atomic.Value(u64) = .init(0),

    pub fn get(self: *DeviceThread, _: *Stream, _: usize, _: usize) void {
        self.allocations.store(headless.counts().allocations, .monotonic);
        _ = self.reads.fetchAdd(1, .release);
    }
};

/// Frames of feeding a bound stream: each puts its samples and reads the
/// counts, then waits until SDL's audio thread has drained them and come back
/// for more, having noted what the draining allocated.
///
/// SDL's queue makes a chunk the first time it spans one more than ever before,
/// and keeps up to four (src/audio/SDL_audioqueue.c:74-101, :160). Fed by the
/// clock, the queue grows whenever the audio thread is late, and the count is
/// then the scheduler's. Drained each time, it never spans more than two.
const FeedFrames = struct {
    stream: *Stream,
    in: []const f32,
    device: *DeviceThread,
    reads: u32 = 0,
    sum: usize = 0,

    /// Enough to go from one 8 KiB chunk to the next at least once.
    const frames = 4;

    pub fn run(self: *FeedFrames) !void {
        for (0..frames) |_| {
            try self.stream.putSamples(f32, self.in);
            self.sum +%= self.stream.getAvailable() + self.stream.getQueued();
            waitFor(self.stream, drained) catch return error.AudioThreadNeverDrainedTheStream;
            self.reads = self.device.reads.load(.acquire);
            waitFor(self, readAgain) catch return error.AudioThreadStoppedReading;
        }
    }

    fn readAgain(self: *FeedFrames) bool {
        return self.device.reads.load(.acquire) != self.reads;
    }
};

test "feeding a stream bound to a device allocates nothing once warmed up, the audio thread included" {
    try headless.requireSeam();
    try init.init(flags);
    defer init.quitSubSystem(flags);
    const device = try AudioDeviceId.default_playback.open(stereo);
    defer device.close();
    const stream = try audio.createStream(stereo, null);
    defer stream.destroy();
    var device_thread: DeviceThread = .{};
    const noted = stream.setGetCallback(&device_thread);
    defer noted.remove();
    try device.bindStream(stream);
    // 10 ms of stereo at 48 kHz each frame.
    var in: [480 * 2]f32 = @splat(0);
    var feed: FeedFrames = .{ .stream = stream, .in = &in, .device = &device_thread };
    // The first read of data makes the stream's history buffer.
    try feed.run();
    const before = device_thread.allocations.load(.monotonic);
    try allocation.expectNone(&feed);
    try expectEqual(before, device_thread.allocations.load(.monotonic));
}

/// One put of `in`, then a clear, which hands the queue's chunks back.
const PutClear = struct {
    stream: *Stream,
    in: []const u8,

    pub fn run(self: *PutClear) !void {
        try self.stream.putData(self.in);
        try self.stream.clear();
    }

    /// The allocations SDL makes in a second run, after one to warm up.
    fn allocations(self: *PutClear) !usize {
        try self.run();
        const before = headless.counts().allocations;
        try self.run();
        return headless.counts().allocations - before;
    }
};

test "a frame's put allocates past four spare chunks, and a put of 64 KiB or more once" {
    try headless.requireSeam();
    // SDL's queue (src/audio/SDL_audioqueue.c) copies a put under 64 KiB
    // into 8 KiB chunks and keeps four freed chunks for reuse
    // (SDL_CreateAudioQueue, :161); a put of 64 KiB or more is copied into
    // one block of its own, allocated each time (SDL_PutAudioStreamData,
    // src/audio/SDL_audiocvt.c:878-885). This pins both, so that a change
    // upstream shows.
    const stream = try audio.createStream(stereo, stereo);
    defer stream.destroy();
    const in = try std.testing.allocator.alloc(u8, 64 * 1024);
    defer std.testing.allocator.free(in);
    @memset(in, 0);
    var put: PutClear = .{ .stream = stream, .in = in[0 .. 32 * 1024] };
    try expectEqual(@as(usize, 0), try put.allocations());
    put.in = in[0 .. 40 * 1024];
    try expectEqual(@as(usize, 1), try put.allocations());
    put.in = in[0 .. in.len - stereo.frameSize()];
    try expectEqual(@as(usize, 4), try put.allocations());
    put.in = in;
    try expectEqual(@as(usize, 1), try put.allocations());
}
