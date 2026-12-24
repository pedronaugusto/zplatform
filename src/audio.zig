//! Audio (`SDL_audio.h`): devices that play or record, streams that carry
//! samples to and from them, converting as they go, and the helpers for
//! WAV files, mixing and conversion.
//!
//! Start audio with `zplatform.init(.{ .audio = true })`. A device SDL knows is
//! an `DeviceId`: a physical device from `getPlaybackDevices` or
//! `getRecordingDevices`, or `DeviceId.default_playback` and
//! `default_recording`, which follow the system's default. Opening one
//! (`DeviceId.open`) gives a `Device`, the app's own logical device
//! on it, which `Device.close` ends. Sound reaches a device through a
//! `Stream` bound to it: the app puts samples in one format, the device
//! takes them out in its own, and SDL converts, resamples and mixes:
//!
//!     const device = try audio.DeviceId.default_playback.open(null);
//!     defer device.close();
//!     const stream = try audio.createStream(.{ .format = .@"f32", .channels = 2, .freq = 48000 }, null);
//!     defer stream.destroy();
//!     try device.bindStream(stream);
//!     try stream.putSamples(f32, frame_samples); // each frame
//!
//! `openDeviceStream` does both in one call, with a device that starts
//! paused and closes with its stream: it returns a `DeviceStream`, which
//! has every function of a `Stream` but those that would change its
//! binding.
//!
//! **Threads.** Any thread may call any function here. SDL runs one
//! thread per open device (docs/threading.md), which takes data from the
//! streams bound to a playback device, and puts what a recording device
//! records into its streams. Each stream has its own lock, which every
//! stream call takes, so a stream may be fed from one thread while the
//! device's thread drains it; `Stream.lock` holds it across several
//! calls. A stream's callbacks (`Stream.setGetCallback`,
//! `setPutCallback`) and a device's postmix callback
//! (`Device.setPostmixCallback`) run on SDL's audio thread for a bound
//! stream, with locks held, as each says: they must not call the
//! main-thread functions, which check their thread in safe builds.
//!
//! **Each frame.** Putting a frame's samples, and reading how much is
//! available or queued, take the stream's lock and allocate nothing once
//! SDL's queue has held as much as it ever will (a test pins it). A device
//! thread later than it has ever been leaves more queued, and the put then
//! allocates; docs/frame.md has where else it does.
//!
//! **A device removed** (unplugged, or failed) is a state an engine
//! recovers from, not a failure. SDL sends
//! `SDL_EVENT_AUDIO_DEVICE_REMOVED` (`error.Recoverable.audio_device_removed`)
//! for the physical device and for each `Device` opened on it by its ID. A
//! `Device` stays valid until closed: SDL keeps it as a stand-in that
//! takes a playback stream's data at the device's rate and drops it, and
//! records silence, so its calls go on succeeding and its streams keep
//! moving. A `Device` opened through a default ID gets no event of its
//! own: SDL moves it to the next default device when there is one. The
//! physical device's ID fails each call once the last `Device` on it
//! closes.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const c_enum = @import("c/enum.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const properties = @import("properties.zig");
const thread_class = @import("thread/class.zig");

const Error = err.Error;
const Properties = properties.Properties;
const IoStream = @import("iostream.zig").IoStream;

/// A sample format, as SDL's `SDL_AudioFormat`: its size in bits, whether
/// it is signed, a float, and big-endian, packed in one integer. SDL can
/// name formats its converters do not take, so the enum is open; the
/// fields are the eight SDL converts between.
///
/// SDL's `SDL_AUDIO_S16`, `SDL_AUDIO_S32` and `SDL_AUDIO_F32` are the
/// native byte order's twin of two fields each, so they are the
/// declarations `s16`, `s32` and `f32`, chosen by the target's byte order
/// as SDL's header chooses them. SDL's `SDL_AUDIO_MASK_*` constants are the
/// format's bit fields, not formats: the methods read them.
pub const Format = enum(c.audio.SDL_AudioFormat) {
    /// No format, or one SDL does not know.
    unknown = c.audio.SDL_AUDIO_UNKNOWN,
    /// Unsigned 8-bit samples.
    u8 = c.audio.SDL_AUDIO_U8,
    /// Signed 8-bit samples.
    s8 = c.audio.SDL_AUDIO_S8,
    /// Signed 16-bit samples, little-endian.
    s16le = c.audio.SDL_AUDIO_S16LE,
    /// Signed 16-bit samples, big-endian.
    s16be = c.audio.SDL_AUDIO_S16BE,
    /// Signed 32-bit samples, little-endian.
    s32le = c.audio.SDL_AUDIO_S32LE,
    /// Signed 32-bit samples, big-endian.
    s32be = c.audio.SDL_AUDIO_S32BE,
    /// 32-bit float samples, little-endian, nominally from -1 to 1.
    f32le = c.audio.SDL_AUDIO_F32LE,
    /// 32-bit float samples, big-endian, nominally from -1 to 1.
    f32be = c.audio.SDL_AUDIO_F32BE,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.audio.SDL_AudioFormat;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_AUDIO_";
    /// SDL's constants with the prefix and no field here: the native byte
    /// order's aliases, kept as the declarations below, and the masks of
    /// the format's bit fields, which the methods read.
    pub const raw_omitted = .{
        "SDL_AUDIO_S16",
        "SDL_AUDIO_S32",
        "SDL_AUDIO_F32",
        "SDL_AUDIO_MASK_BITSIZE",
        "SDL_AUDIO_MASK_FLOAT",
        "SDL_AUDIO_MASK_BIG_ENDIAN",
        "SDL_AUDIO_MASK_SIGNED",
    };

    const big_endian = builtin.target.cpu.arch.endian() == .big;
    /// `SDL_AUDIO_S16`: signed 16-bit samples in the target's byte order.
    pub const s16: Format = if (big_endian) .s16be else .s16le;
    /// `SDL_AUDIO_S32`: signed 32-bit samples in the target's byte order.
    pub const s32: Format = if (big_endian) .s32be else .s32le;
    /// `SDL_AUDIO_F32`: 32-bit float samples in the target's byte order.
    pub const @"f32": Format = if (big_endian) .f32be else .f32le;

    /// The format of Zig's sample type `T` in the target's byte order:
    /// `u8`, `i8`, `i16`, `i32` or `f32`. Any other type does not compile.
    pub fn of(comptime T: type) Format {
        return switch (T) {
            u8 => .u8,
            i8 => .s8,
            i16 => s16,
            i32 => s32,
            f32 => @"f32",
            else => @compileError("an audio sample is u8, i8, i16, i32 or f32, not " ++ @typeName(T)),
        };
    }

    /// The format with these properties, as SDL's
    /// `SDL_DEFINE_AUDIO_FORMAT` makes it. `bits` is the size of a sample.
    pub fn define(signed: bool, big_endian_order: bool, float: bool, bits: u8) Format {
        return @fromBackingInt(c_enum.fromUnsigned(c.audio.SDL_DEFINE_AUDIO_FORMAT(@intFromBool(signed), @intFromBool(big_endian_order), @intFromBool(float), bits)));
    }

    /// The size of a sample, in bits.
    pub fn bitSize(self: Format) u8 {
        // safe: SDL_AUDIO_BITSIZE masks the format with 0xFF.
        return @intCast(c.audio.SDL_AUDIO_BITSIZE(@backingInt(self)));
    }

    /// The size of a sample, in bytes.
    pub fn byteSize(self: Format) u8 {
        // safe: SDL_AUDIO_BYTESIZE is the 8-bit bit size over 8.
        return @intCast(c.audio.SDL_AUDIO_BYTESIZE(@backingInt(self)));
    }

    /// Whether the samples are floats.
    pub fn isFloat(self: Format) bool {
        return c.audio.SDL_AUDIO_ISFLOAT(@backingInt(self)) != 0;
    }

    /// Whether the samples are integers.
    pub fn isInt(self: Format) bool {
        return c.audio.SDL_AUDIO_ISINT(@backingInt(self));
    }

    /// Whether the samples are big-endian.
    pub fn isBigEndian(self: Format) bool {
        return c.audio.SDL_AUDIO_ISBIGENDIAN(@backingInt(self)) != 0;
    }

    /// Whether the samples are little-endian.
    pub fn isLittleEndian(self: Format) bool {
        return c.audio.SDL_AUDIO_ISLITTLEENDIAN(@backingInt(self));
    }

    /// Whether the samples are signed.
    pub fn isSigned(self: Format) bool {
        return c.audio.SDL_AUDIO_ISSIGNED(@backingInt(self)) != 0;
    }

    /// Whether the samples are unsigned.
    pub fn isUnsigned(self: Format) bool {
        return c.audio.SDL_AUDIO_ISUNSIGNED(@backingInt(self));
    }

    /// SDL's name for the format (`"SDL_AUDIO_S16LE"`), and
    /// `"SDL_AUDIO_UNKNOWN"` for one it does not know. The string is SDL's,
    /// and lives as long as the program.
    pub fn getName(self: Format) [:0]const u8 {
        return ownership.borrowed(c.audio.SDL_GetAudioFormatName(@backingInt(self))).?;
    }

    /// The byte that fills a buffer of this format with silence: 0x80 for
    /// `u8`, 0 for every other format.
    pub fn getSilenceValue(self: Format) u8 {
        // safe: SDL returns 0x80 or 0.
        return @intCast(c.audio.SDL_GetSilenceValueForFormat(@backingInt(self)));
    }
};

/// A format of audio data, as SDL's `SDL_AudioSpec`: the sample format,
/// the number of interleaved channels (1 to 8; SDL's order for each count
/// is in `SDL_audio.h`), and the sample frames per second.
pub const Spec = extern struct {
    /// The sample format.
    format: Format,
    /// The number of channels.
    channels: c_int,
    /// The sample frames per second.
    freq: c_int,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.audio.SDL_AudioSpec;

    /// The size of a sample frame, one sample for each channel, in bytes.
    pub fn frameSize(self: Spec) usize {
        return c.audio.SDL_AUDIO_FRAMESIZE(.{ .format = @backingInt(self.format), .channels = self.channels, .freq = self.freq });
    }
};

/// An audio device's ID, as SDL's `SDL_AudioDeviceID`: a physical device,
/// one of the default IDs below, or a device the app opened (a `Device`'s
/// `id`). A physical device's ID names it from when SDL finds it until it
/// is gone, and is not reused while the program runs. 0 is no device.
/// `events.AudioDeviceEvent.which` is one.
pub const DeviceId = enum(c.audio.SDL_AudioDeviceID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.audio.SDL_AudioDeviceID;

    /// The system's default playback device, whichever it is when asked.
    /// A device opened through it follows the default as it changes.
    pub const default_playback: DeviceId = @fromBackingInt(c.audio.SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK);
    /// The system's default recording device, whichever it is when asked.
    /// A device opened through it follows the default as it changes.
    pub const default_recording: DeviceId = @fromBackingInt(c.audio.SDL_AUDIO_DEVICE_DEFAULT_RECORDING);

    /// The device's name, as the system reports it; for an opened device,
    /// its physical device's, and for a default ID, the current default's.
    /// Fails for an ID SDL does not know and when audio is not running.
    ///
    /// The string is SDL's copy for the calling thread, allocated on the
    /// thread's first read of it. It stays valid until the thread exits or
    /// SDL quits on it.
    pub fn getName(self: DeviceId) Error![:0]const u8 {
        return ownership.borrowed(c.audio.SDL_GetAudioDeviceName(@backingInt(self))) orelse error.SdlFailed;
    }

    /// The device's format and buffer size in sample frames; for an opened
    /// device, its physical device's, which SDL picks when it opens it and
    /// may change later (`SDL_EVENT_AUDIO_DEVICE_FORMAT_CHANGED`). A device
    /// not open reports the format SDL would prefer. Fails for an ID SDL
    /// does not know and when audio is not running.
    pub fn getFormat(self: DeviceId) Error!DeviceFormat {
        var raw: c.audio.SDL_AudioSpec = undefined;
        var frames: c_int = 0;
        try err.ok(c.audio.SDL_GetAudioDeviceFormat(@backingInt(self), &raw, &frames));
        return .{ .spec = mirror.cast(*const Spec, &raw).*, .sample_frames = frames };
    }

    /// The device's channel map: for each channel of its format, the
    /// channel of SDL's order it carries. Null for SDL's own order, which
    /// most devices use. Free the list with `deinit`. Fails for an ID SDL
    /// does not know and when audio is not running.
    pub fn getChannelMap(self: DeviceId) Error!?ownership.Owned([]const c_int) {
        var count: c_int = 0;
        const map = c.audio.SDL_GetAudioDeviceChannelMap(@backingInt(self), &count);
        return channelMap(map, count) orelse
            // A device always has a channel, so no count is SDL's failure.
            if (count == 0) error.SdlFailed else null;
    }

    /// Whether the ID is a physical device's, and not a device the app
    /// opened. Read from the ID's bits, for any value: the default IDs
    /// count as physical.
    pub fn isPhysical(self: DeviceId) bool {
        return c.audio.SDL_IsAudioDevicePhysical(@backingInt(self));
    }

    /// Whether the ID is a playback device's, and not a recording one's.
    /// Read from the ID's bits, for any value.
    pub fn isPlayback(self: DeviceId) bool {
        return c.audio.SDL_IsAudioDevicePlayback(@backingInt(self));
    }

    /// Opens the device for the app: a new logical device on it, which the
    /// app pauses, resumes, sets the gain of and binds streams to on its
    /// own, while other logical devices share the hardware. Close it with
    /// `Device.close`. `spec` asks for a format, which SDL takes as a hint
    /// (streams convert to what the device runs at); null takes the
    /// device's own, and a field left 0 takes SDL's default (or the
    /// `SDL_HINT_AUDIO_*` hints). SDL raises a format below its floor to
    /// it, so that a first app asking for little does not set the hardware
    /// for every later one: 16-bit samples, two channels for playback and
    /// one for recording, and 44,100 Hz; the driver may change it further
    /// (`getFormat` reads what it runs at). Opening a `Device`'s own ID opens another
    /// logical device on its physical device. Fails for an ID SDL does not
    /// know, a removed device asked for by ID, and when audio is not
    /// running.
    pub fn open(self: DeviceId, spec: ?Spec) Error!Device {
        const id = try err.nonZero(c.audio.SDL_OpenAudioDevice(@backingInt(self), rawSpec(&spec)));
        return .{ .id = @fromBackingInt(id) };
    }
};

/// A device's format, as `DeviceId.getFormat` reads it.
pub const DeviceFormat = struct {
    /// The format the device runs at.
    spec: Spec,
    /// The size of the device's buffer, in sample frames: the most SDL
    /// takes from or gives a stream at once.
    sample_frames: c_int,
};

/// A logical device the app opened with `DeviceId.open`: its own
/// pause state, gain and streams on a physical device. Close it with
/// `close`. Its `id` is what SDL's events name it by.
///
/// A device opened this way starts playing (or recording) at once: what
/// its bound streams hold is heard from then on. When its physical device
/// is removed it goes on as a stand-in, as the module's doc says.
pub const Device = struct {
    /// The device's ID, which SDL's events carry.
    id: DeviceId,

    /// Closes the device, unbinding its streams, which stay valid. SDL
    /// closes the physical device when its last logical device closes,
    /// after waiting (up to 100 ms) for a playback device to play what it
    /// handed the hardware. An ID SDL does not know is ignored.
    pub fn close(self: Device) void {
        c.audio.SDL_CloseAudioDevice(@backingInt(self.id));
    }

    /// Pauses the device: SDL stops taking data from its streams (or
    /// recording into them), and plays silence in place of its share. The
    /// other logical devices on the hardware go on. Fails for a device that
    /// is not open.
    pub fn pause(self: Device) Error!void {
        return err.ok(c.audio.SDL_PauseAudioDevice(@backingInt(self.id)));
    }

    /// Resumes a paused device, as SDL's `SDL_ResumeAudioDevice` does
    /// (`resume` is a Zig keyword). Fails for a device that is not open.
    pub fn unpause(self: Device) Error!void {
        return err.ok(c.audio.SDL_ResumeAudioDevice(@backingInt(self.id)));
    }

    /// Whether the device is paused. False also for a device that is not
    /// open.
    pub fn paused(self: Device) bool {
        return c.audio.SDL_AudioDevicePaused(@backingInt(self.id));
    }

    /// The device's gain: 1 is as the streams give it, 0 silence. Fails for
    /// a device that is not open.
    pub fn getGain(self: Device) Error!f32 {
        const gain = c.audio.SDL_GetAudioDeviceGain(@backingInt(self.id));
        return if (gain < 0) error.SdlFailed else gain;
    }

    /// Sets the device's gain, a multiplier SDL applies after the streams'
    /// own: 0 is silence, 1 leaves the samples as they are, and above 1
    /// may clip. It changes what this logical device adds to the mix, not
    /// the system's volume. Fails for a negative gain and for a device that
    /// is not open.
    pub fn setGain(self: Device, gain: f32) Error!void {
        return err.ok(c.audio.SDL_SetAudioDeviceGain(@backingInt(self.id), gain));
    }

    /// Binds `stream` to the device: a playback device takes data from it,
    /// converted to the device's format; a recording device puts what it
    /// records into it. The device sets the stream's format at its own end
    /// (`Stream.setFormat`), and the stream's other end takes the device's
    /// format when it has none. A `DeviceStream` is bound for life, and
    /// passing one does not compile.
    ///
    /// Returns `error.AlreadyBound` for a stream bound already, to this
    /// device or another, before SDL is called: SDL's own check trips a
    /// wrong assertion of its own first in its Debug build (UPSTREAM.md).
    /// The check reads the stream's device (`getDevice`), which takes the
    /// stream's lock once and sets SDL's "not bound" message on the
    /// calling thread; a call that binds is not a per-frame one. A stream
    /// bound by another thread between the check and the bind is not
    /// covered: binding one stream from two threads at once is the
    /// caller's race, which SDL then refuses itself. Fails for a device
    /// that is not open or came from `openDeviceStream`.
    pub fn bindStream(self: Device, stream: *Stream) BindError!void {
        try checkUnbound(&.{stream});
        return err.ok(c.audio.SDL_BindAudioStream(@backingInt(self.id), stream.toRaw()));
    }

    /// Binds every stream of `streams` to the device, as `bindStream`
    /// does, or none of them: one that cannot be bound fails the call.
    /// Several streams on one device are mixed. Returns
    /// `error.AlreadyBound`, binding none, when a stream is bound already
    /// or listed twice, which SDL would link to itself in the device's
    /// list; the check takes each stream's lock once and compares each
    /// stream with those before it, quadratic in the count. Fails as
    /// `bindStream` does, and with `error.TooLong` past SDL's `int`.
    pub fn bindStreams(self: Device, streams: []const *Stream) (BindError || err.TooLong)!void {
        const count = aegis.int.cast(c_int, streams.len) catch return error.TooLong;
        try checkUnbound(streams);
        const raw = mirror.cast([]const *c.audio.SDL_AudioStream, streams);
        return err.ok(c.audio.SDL_BindAudioStreams(@backingInt(self.id), ownership.nullablePointers(c.audio.SDL_AudioStream, raw), count));
    }

    /// Hands the device's mix to `context.postmix(spec, buffer)` each time
    /// SDL has made one, before it goes to the hardware: `buffer` is the
    /// mix of the device's streams, gain applied, as floats in `spec`'s
    /// channel layout, which the callback may change in place. Until the
    /// returned `Postmix` is removed.
    ///
    /// `context` points to a value whose type has
    /// `pub fn postmix(self, spec: audio.Spec, buffer: []f32) void`.
    /// It runs on SDL's audio thread for the device, with the physical
    /// device's lock held, so every call on any logical device of the same
    /// hardware waits for it: it must be quick, and must not call the
    /// main-thread functions. `context` must stay valid until the postmix
    /// is removed, which must happen before the device is closed. A device
    /// has one postmix callback: setting another replaces it, and `remove`
    /// clears whichever is set, so set and remove them one at a time. Fails
    /// for a device that is not open, or when SDL cannot allocate the mix
    /// buffer.
    pub fn setPostmixCallback(self: Device, context: anytype) Error!Postmix {
        const adapter = callback.view(PostmixAdapter(@TypeOf(context)), context);
        const pending = callback.stored(c.audio.SDL_AudioPostmixCallback, "postmix", adapter);
        try err.ok(c.audio.SDL_SetAudioPostmixCallback(@backingInt(self.id), pending.function, pending.userdata));
        return .{ .device = self, .token = pending.commit() };
    }
};

/// What `Device.bindStream` and `bindStreams` return: SDL's failures, or
/// `error.AlreadyBound` for a stream bound already or listed twice.
pub const BindError = Error || err.AlreadyBound;

/// `error.AlreadyBound` when a stream of `streams` is bound to a device,
/// or is listed twice. SDL checks the first only after an assertion that
/// fails for a bound stream at either end of its device's list
/// (`src/audio/SDL_audio.c:2091`), and the second not at all: chaining
/// the second entry sets the stream's `next_binding` to the list's head,
/// which the first entry made the stream itself (`:2125-2131`), so the
/// device's thread would walk it forever.
fn checkUnbound(streams: []const *Stream) err.AlreadyBound!void {
    for (streams, 0..) |stream, index| {
        if (c.audio.SDL_GetAudioStreamDevice(stream.toRaw()) != 0) return error.AlreadyBound;
        for (streams[0..index]) |earlier| {
            if (earlier == stream) return error.AlreadyBound;
        }
    }
}

/// A postmix callback set with `Device.setPostmixCallback`. `remove`
/// clears it.
pub const Postmix = struct {
    /// The device it is set on.
    device: Device,
    /// The pair SDL holds.
    token: callback.Token(c.audio.SDL_AudioPostmixCallback),

    /// Clears the device's postmix callback. Once it returns SDL makes no
    /// further call to the context: SDL changes the slot under the device's
    /// lock, which its calls hold. Remove it before closing the device.
    pub fn remove(self: Postmix) void {
        // A failure leaves nothing to undo: a device that is not open holds
        // no callback.
        _ = c.audio.SDL_SetAudioPostmixCallback(@backingInt(self.device.id), null, null);
        self.token.release();
    }
};

/// SDL's view of a `setPostmixCallback` context: SDL's spec pointer and
/// buffer handed on as a value and a slice.
fn PostmixAdapter(comptime Context: type) type {
    return opaque {
        const Self = @This();

        /// SDL's postmix callback. `buflen` is in bytes.
        pub fn postmix(self: *Self, spec: ?*const c.audio.SDL_AudioSpec, buffer: ?[*]f32, buflen: c_int) void {
            const context = callback.contextOf(Context, self);
            // SDL passes its device buffer's size, never 0 or negative.
            if (buflen <= 0) return;
            // safe: buflen is positive here.
            const bytes: usize = @intCast(buflen);
            const samples = ownership.writableCounted(f32, buffer orelse return, bytes / @sizeOf(f32));
            context.postmix(mirror.cast(*const Spec, spec orelse return).*, samples);
        }
    };
}

/// An audio stream, as SDL's `SDL_AudioStream`: a queue that takes samples
/// in one format (its input) and gives them out in another (its output),
/// converting the sample format, the channel count and the rate as data
/// passes. Bound to a device, the device drains or fills it; unbound, the
/// app puts and gets both ends itself. Destroy it with `destroy`.
///
/// The app binds one to a `Device` (`Device.bindStream`) and unbinds it
/// (`unbind`, `unbindStreams`). `openDeviceStream` gives a `DeviceStream`
/// instead, the same functions over the same SDL type, but none that
/// changes its binding.
///
/// Any thread may call its functions, each under the stream's own lock.
/// Byte counts are of the end they are read at: `getAvailable` counts
/// output bytes, `getQueued` input bytes.
pub const Stream = StreamOf(.app);

/// A stream from `openDeviceStream`, bound to its device for life: every
/// function of `Stream` but `unbind`, and no `Device.bindStream` or
/// `bindStreams` takes it, nor `unbindStreams`. Each of those does not
/// compile, with no check at run time: SDL leaves such a stream in its
/// device's list when asked to unbind it, and the device goes on reading
/// it after it is destroyed (UPSTREAM.md). Destroying it closes its
/// device. Quitting audio always destroys it: do not use or destroy it after.
/// Its callbacks receive it as a `*DeviceStream`.
pub const DeviceStream = StreamOf(.device);

/// Which of the two stream types `StreamOf` makes: one the app binds, or
/// one `openDeviceStream` bound for life.
const StreamKind = enum { app, device };

/// What calling `unbind` on a `DeviceStream` says.
const device_stream_unbind = "zplatform.audio: a DeviceStream stays bound to its device for life, so it has no unbind " ++
    "(SDL would half unbind it, UPSTREAM.md); destroy it, which closes its device";

/// A stream type over SDL's `SDL_AudioStream`: `Stream` or `DeviceStream`.
/// One implementation serves both; only `unbind` differs, and it is a
/// compile error on a `DeviceStream`, analysed only where it is named.
fn StreamOf(comptime kind: StreamKind) type {
    return opaque {
        const Self = @This();

        /// SDL's type, which a pointer to this one is a pointer to.
        pub const Raw = c.audio.SDL_AudioStream;

        /// The stream SDL's pointer stands for.
        pub fn fromRaw(raw: *c.audio.SDL_AudioStream) *Self {
            return mirror.cast(*Self, raw);
        }

        /// The stream SDL's pointer stands for, or null for SDL's NULL.
        pub fn fromRawOptional(raw: ?*c.audio.SDL_AudioStream) ?*Self {
            return if (raw) |stream| fromRaw(stream) else null;
        }

        /// SDL's pointer for the stream.
        pub fn toRaw(self: *Self) *c.audio.SDL_AudioStream {
            return mirror.cast(*c.audio.SDL_AudioStream, self);
        }

        /// Destroys the stream, unbinding it first, and releasing what it holds
        /// (each `putDataNoCopy`'s `release` runs). A `DeviceStream` closes
        /// its device too. Remove the stream's
        /// callbacks first. No thread may use the stream once this is called.
        /// Quitting audio destroys every stream left, which must not be used
        /// or destroyed again, but for a `Stream` told to stay
        /// (`getProperties`).
        pub fn destroy(self: *Self) void {
            c.audio.SDL_DestroyAudioStream(self.toRaw());
        }

        /// The stream's properties. SDL reads one:
        /// `SDL_PROP_AUDIOSTREAM_AUTO_CLEANUP_BOOLEAN` (true by default), which
        /// set to false keeps a `Stream` alive when audio quits, unbound from
        /// its device, for the app to destroy. On a `DeviceStream` it does
        /// nothing: audio destroys that one whatever it says. The group is
        /// made on the first call (which allocates) and destroyed with the
        /// stream. Fails when SDL cannot make it.
        pub fn getProperties(self: *Self) Error!Properties {
            return @fromBackingInt(try err.nonZero(c.audio.SDL_GetAudioStreamProperties(self.toRaw())));
        }

        /// The stream's input and output formats; either is null until set,
        /// at creation, by `setFormat` or by binding to a device.
        pub fn getFormat(self: *Self) StreamFormat {
            var input = std.mem.zeroes(c.audio.SDL_AudioSpec);
            var output = std.mem.zeroes(c.audio.SDL_AudioSpec);
            // The result says only whether both are set; SDL copies each
            // either way, and a format of 0 is one not set.
            _ = c.audio.SDL_GetAudioStreamFormat(self.toRaw(), &input, &output);
            return .{ .input = setSpec(&input), .output = setSpec(&output) };
        }

        /// Sets the stream's input format, its output format, or both; null
        /// leaves that end as it is. Data put before keeps the format it was
        /// put in. SDL ignores, without failing, the end a bound device sets:
        /// the output of a playback stream, the input of a recording one. Fails
        /// for a format SDL does not convert (`Format`'s fields), a
        /// channel count outside 1 to 8, and a rate that is not positive.
        pub fn setFormat(self: *Self, input: ?Spec, output: ?Spec) Error!void {
            return err.ok(c.audio.SDL_SetAudioStreamFormat(self.toRaw(), rawSpec(&input), rawSpec(&output)));
        }

        /// The stream's frequency ratio (`setFrequencyRatio`).
        pub fn getFrequencyRatio(self: *Self) f32 {
            return c.audio.SDL_GetAudioStreamFrequencyRatio(self.toRaw());
        }

        /// Plays the input faster or slower than its rate says, by `ratio`:
        /// 2 is twice as fast (and an octave higher), 0.5 half as fast. 1 is
        /// none. It applies to data already queued too. Fails outside 0.01 to
        /// 100.
        pub fn setFrequencyRatio(self: *Self, ratio: f32) Error!void {
            return err.ok(c.audio.SDL_SetAudioStreamFrequencyRatio(self.toRaw(), ratio));
        }

        /// The stream's gain (`setGain`).
        pub fn getGain(self: *Self) f32 {
            return c.audio.SDL_GetAudioStreamGain(self.toRaw());
        }

        /// Sets the stream's gain: a multiplier on its samples as they come
        /// out, 0 silence and 1 as they are. It applies to data already
        /// queued too. Fails for a negative gain.
        pub fn setGain(self: *Self, gain: f32) Error!void {
            return err.ok(c.audio.SDL_SetAudioStreamGain(self.toRaw(), gain));
        }

        /// The stream's input channel map (`setInputChannelMap`), or null for
        /// none. Free the list with `deinit`. Null also when the input has no
        /// format.
        pub fn getInputChannelMap(self: *Self) ?ownership.Owned([]const c_int) {
            var count: c_int = 0;
            return channelMap(c.audio.SDL_GetAudioStreamInputChannelMap(self.toRaw(), &count), count);
        }

        /// The stream's output channel map (`setOutputChannelMap`), or null
        /// for none. Free the list with `deinit`. Null also when the output has
        /// no format.
        pub fn getOutputChannelMap(self: *Self) ?ownership.Owned([]const c_int) {
            var count: c_int = 0;
            return channelMap(c.audio.SDL_GetAudioStreamOutputChannelMap(self.toRaw(), &count), count);
        }

        /// Reorders the input's channels: input channel `i` is taken as
        /// channel `map[i]`, and -1 mutes it. `{ 1, 0 }` swaps a stereo pair.
        /// `map` has one entry per input channel. The identity map
        /// (`{ 0, 1, ... }`) turns reordering off, as SDL's NULL does. Data put
        /// before keeps its map. SDL copies the map. Fails when `map.len` is
        /// not the input's channel count (SDL's guard against a format changed
        /// on another thread), and for an entry past the last channel.
        pub fn setInputChannelMap(self: *Self, map: []const c_int) (Error || err.TooLong)!void {
            const count = aegis.int.cast(c_int, map.len) catch return error.TooLong;
            return err.ok(c.audio.SDL_SetAudioStreamInputChannelMap(self.toRaw(), map.ptr, count));
        }

        /// Reorders the output's channels, as `setInputChannelMap` does the
        /// input's. A playback device bound to the stream reorders its own way
        /// too. Fails as `setInputChannelMap` does.
        pub fn setOutputChannelMap(self: *Self, map: []const c_int) (Error || err.TooLong)!void {
            const count = aegis.int.cast(c_int, map.len) catch return error.TooLong;
            return err.ok(c.audio.SDL_SetAudioStreamOutputChannelMap(self.toRaw(), map.ptr, count));
        }

        /// Queues `data`, interleaved samples in the input format, at the end
        /// of the stream. SDL copies it. Its put callback runs during the call.
        /// Fails for data that is not a whole number of sample frames, a
        /// stream with no input or output format, and with `error.TooLong`
        /// past SDL's `int`.
        ///
        /// Under 64 KiB, SDL copies into its queue's 8 KiB chunks, of which it
        /// keeps four spare, so a frame loop that puts up to 32 KiB a frame
        /// and drains it allocates nothing once warmed up, and one that puts
        /// more allocates the chunks past four. The queue starts with no
        /// chunk, so a put allocates one whenever more is queued than ever
        /// before: on a bound stream, the first time the device's thread falls
        /// that far behind. 64 KiB or more is copied into a block of its own,
        /// allocated on every call (docs/frame.md).
        pub fn putData(self: *Self, data: []const u8) (Error || err.TooLong)!void {
            const len = aegis.int.cast(c_int, data.len) catch return error.TooLong;
            return err.ok(c.audio.SDL_PutAudioStreamData(self.toRaw(), data.ptr, len));
        }

        /// Queues `samples`, interleaved, as `putData` does, typed: `T` is the
        /// sample type of the input format (`Format.of`). In Debug and
        /// ReleaseSafe a stream whose input format is another stops the
        /// program, naming both; the check takes the stream's lock once more,
        /// and is compiled out of ReleaseFast and ReleaseSmall. Fails as
        /// `putData` does.
        pub fn putSamples(self: *Self, comptime T: type, samples: []const T) (Error || err.TooLong)!void {
            if (format_checks) self.checkFormat(.input, T, "putSamples");
            try self.putData(std.mem.sliceAsBytes(samples));
        }

        /// Queues `data` as `putData` does, without copying it: SDL reads the
        /// caller's bytes when the stream is drained, so they must stay valid
        /// and unchanged until SDL releases them.
        ///
        /// `context` is null when the bytes outlive the stream (a sound kept
        /// for the program's life), or points to a value whose type has
        /// `pub fn release(self, data: []const u8) void`, which SDL calls once
        /// it is done with them: when a read of the stream moves on past their
        /// end, to data put after them or, after a `flush`, to nothing (the
        /// read that takes their last byte does not release them; a later one
        /// does), and when the stream is cleared or destroyed. It runs on the
        /// thread that drains, clears or
        /// destroys the stream (SDL's audio thread for a bound stream), with
        /// the stream's lock held. `release` runs exactly once for each call,
        /// so the context may free itself there: when the call fails, whatever
        /// the error, it runs `release` before it returns, and an empty `data`
        /// is released at once. `context` must stay valid until `release` has run.
        /// Fails as `putData` does.
        pub fn putDataNoCopy(self: *Self, data: []const u8, context: anytype) (Error || err.TooLong)!void {
            const kept = @TypeOf(context) == @TypeOf(null);
            const len = aegis.int.cast(c_int, data.len) catch {
                if (!kept) context.release(data);
                return error.TooLong;
            };
            if (kept) return err.ok(c.audio.SDL_PutAudioStreamDataNoCopy(self.toRaw(), data.ptr, len, null, null));
            const adapter = callback.view(ReleaseAdapter(@TypeOf(context)), context);
            // SDL may release the data before it returns (an empty buffer, or
            // a device draining it at once), so the count starts first.
            const pending = callback.stored(c.audio.SDL_AudioStreamDataCompleteCallback, "release", adapter).commit();
            const result = err.ok(c.audio.SDL_PutAudioStreamDataNoCopy(self.toRaw(), data.ptr, len, pending.function, pending.userdata));
            // SDL calls the callback only for data it took.
            if (result) |_| {} else |_| adapter.release(data.ptr, len);
            return result;
        }

        /// Queues one buffer of samples per channel, which SDL interleaves
        /// into the input format: `channels[i]` is channel `i`'s, and null is
        /// silence for it. Each buffer holds `samples` samples or more; a
        /// shorter one stops the program, in every build, since SDL would read
        /// past it. Channels past the input's count are ignored, and missing
        /// ones are silent. SDL copies the samples.
        ///
        /// `T` must be the input format's sample type (`Format.of`): SDL
        /// reads each buffer at the size of the input's samples, so another
        /// type would have it read past the caller's buffers. The call reads
        /// the stream's input format first, under its lock, and stops the
        /// program, in every build, on another. Do not change the format on
        /// another thread meanwhile.
        ///
        /// Fails for a stream with no input or output format, a mono stream
        /// whose one channel is null (SDL's quirk: UPSTREAM.md), and with
        /// `error.TooLong` for more samples than SDL's `int` byte count holds
        /// at the widest format. Up to 1,024 bytes of interleaved data, SDL
        /// interleaves on its stack; above that it allocates a block on every
        /// call.
        pub fn putPlanarSamples(self: *Self, comptime T: type, channels: []const ?[]const T, samples: usize) (Error || err.TooLong)!void {
            const bytes = std.math.mul(usize, samples, max_frame_size) catch return error.TooLong;
            _ = aegis.int.cast(c_int, bytes) catch return error.TooLong;
            const count = aegis.int.cast(c_int, samples) catch return error.TooLong;
            self.checkFormatAlways(T);
            // SDL reads one pointer per channel of its input, and the first
            // even on a mono stream given none: give it every one it may read.
            var buffers: [max_channels]?*const anyopaque = @splat(null);
            const given = @min(channels.len, max_channels);
            for (channels[0..given], buffers[0..given]) |channel, *buffer| {
                const samples_of = channel orelse continue;
                aegis.assert.invariant(samples_of.len >= samples, "zplatform.audio: putPlanarSamples was given a channel holding fewer than `samples` samples");
                buffer.* = samples_of.ptr;
            }
            // safe: given is at most max_channels, 8.
            const channel_count: c_int = @intCast(given);
            return err.ok(c.audio.SDL_PutAudioStreamPlanarData(self.toRaw(), &buffers, channel_count, count));
        }

        /// Takes converted data from the front of the stream into `buffer`,
        /// and returns the part filled: as much as is available, in whole
        /// sample frames of the output format, up to `buffer.len`. Empty when
        /// none is available. The stream's get callback runs first, during the
        /// call. Fails for a stream with no input or output format, and with
        /// `error.TooLong` past SDL's `int`.
        pub fn getData(self: *Self, buffer: []u8) (Error || err.TooLong)![]u8 {
            const len = aegis.int.cast(c_int, buffer.len) catch return error.TooLong;
            const got = try err.nonNegative(c.audio.SDL_GetAudioStreamData(self.toRaw(), buffer.ptr, len));
            // safe: SDL returns at most len, which is buffer.len, and is not negative here.
            return buffer[0..@intCast(got)];
        }

        /// Takes converted samples as `getData` does, typed: `T` is the sample
        /// type of the output format, and the result is the samples filled. In
        /// Debug and ReleaseSafe a stream whose output format is another stops
        /// the program, naming both; the check is compiled out of ReleaseFast
        /// and ReleaseSmall. Fails as `getData` does.
        pub fn getSamples(self: *Self, comptime T: type, buffer: []T) (Error || err.TooLong)![]T {
            if (format_checks) self.checkFormat(.output, T, "getSamples");
            const got = try self.getData(std.mem.sliceAsBytes(buffer));
            // SDL returns whole sample frames, so whole samples of T.
            return buffer[0 .. got.len / @sizeOf(T)];
        }

        /// The bytes of output `getData` can take now, without the get
        /// callback adding more. 0 for a stream with no input or output
        /// format. The count is cut to SDL's `int`.
        pub fn getAvailable(self: *Self) usize {
            // A stream SDL was given never fails, and its count is not negative.
            return aegis.int.cast(usize, c.audio.SDL_GetAudioStreamAvailable(self.toRaw())) catch 0;
        }

        /// The bytes of input queued and not yet converted, in the formats they
        /// were put in: what a playback stream has left to play. A stream that
        /// resamples holds back the last few input frames for the next put, so
        /// the count reaches 0 only after `flush`. The count is cut to SDL's
        /// `int`.
        pub fn getQueued(self: *Self) usize {
            // A stream SDL was given never fails, and its count is not negative.
            return aegis.int.cast(usize, c.audio.SDL_GetAudioStreamQueued(self.toRaw())) catch 0;
        }

        /// Marks the end of what was put so far, so that SDL converts all of
        /// it, with no samples held back for resampling: call it once the last
        /// of a sound is put. Data put after it starts afresh.
        pub fn flush(self: *Self) Error!void {
            return err.ok(c.audio.SDL_FlushAudioStream(self.toRaw()));
        }

        /// Drops everything queued, unconverted and converted, releasing each
        /// `putDataNoCopy` buffer.
        pub fn clear(self: *Self) Error!void {
            return err.ok(c.audio.SDL_ClearAudioStream(self.toRaw()));
        }

        /// Pauses the device the stream is bound to, as `Device.pause` does,
        /// with every stream bound to it. Fails for a stream that is not bound.
        pub fn pauseDevice(self: *Self) Error!void {
            return err.ok(c.audio.SDL_PauseAudioStreamDevice(self.toRaw()));
        }

        /// Resumes the device the stream is bound to, as `Device.unpause`
        /// does: what starts a stream from `openDeviceStream`. Fails for a
        /// stream that is not bound.
        pub fn resumeDevice(self: *Self) Error!void {
            return err.ok(c.audio.SDL_ResumeAudioStreamDevice(self.toRaw()));
        }

        /// Whether the device the stream is bound to is paused. False also for
        /// a stream that is not bound.
        pub fn devicePaused(self: *Self) bool {
            return c.audio.SDL_AudioStreamDevicePaused(self.toRaw());
        }

        /// The device the stream is bound to, or null when it is not bound.
        pub fn getDevice(self: *Self) ?DeviceId {
            const id = c.audio.SDL_GetAudioStreamDevice(self.toRaw());
            return if (id == 0) null else @fromBackingInt(id);
        }

        /// Unbinds the stream from its device, which stops taking data from
        /// it (or putting data in). A stream that is not bound is left as it
        /// is. A `DeviceStream` has no `unbind`: calling it does not compile,
        /// since SDL would half unbind it, leaving its device reading it, and
        /// reading freed memory once it is destroyed (UPSTREAM.md).
        pub const unbind = switch (kind) {
            .app => unbindApp,
            .device => @compileError(device_stream_unbind),
        };

        fn unbindApp(self: *Self) void {
            c.audio.SDL_UnbindAudioStream(self.toRaw());
        }

        /// Takes the stream's lock, which every stream call takes on its own,
        /// so that several calls see one state: no device thread reads the
        /// stream between them, and no callback runs. It nests on one thread.
        /// Hold it briefly: the device's thread waits on it. The callbacks run
        /// with it held, so they need not take it.
        pub fn lock(self: *Self) LockOf(Self) {
            // SDL fails only for a NULL stream, which a handle is not.
            _ = c.audio.SDL_LockAudioStream(self.toRaw());
            return .{ .stream = self, .owner = .current() };
        }

        /// Has SDL call `context.get(stream, additional, total)` each time
        /// data is taken from the stream, before SDL converts it: `additional`
        /// is the bytes of input SDL needs beyond what is queued, and `total`
        /// the bytes of input the whole request takes. Putting `additional`
        /// bytes (`putData`) during the call keeps the device fed; putting
        /// nothing is allowed, and the device plays silence where it runs out.
        /// Until the returned callback is removed.
        ///
        /// `context` points to a value whose type has
        /// `pub fn get(self, stream: *S, additional: usize, total: usize) void`,
        /// where `S` is this stream's type (`audio.Stream` or `audio.DeviceStream`).
        /// It runs on the thread taking the data: SDL's audio thread for a
        /// stream bound to a playback device, with the stream's and the
        /// device's locks held, so it must be quick and must not call the
        /// main-thread functions. `context` must stay valid until the callback
        /// is removed. A stream has one get callback: setting another replaces
        /// it, and `remove` clears whichever is set, so set and remove them one
        /// at a time, and remove it before destroying the stream.
        pub fn setGetCallback(self: *Self, context: anytype) CallbackOf(Self) {
            const adapter = callback.view(StreamAdapter(@TypeOf(context), Self), context);
            const pending = callback.stored(c.audio.SDL_AudioStreamCallback, "get", adapter);
            // SDL fails only for a NULL stream, which a handle is not.
            _ = c.audio.SDL_SetAudioStreamGetCallback(self.toRaw(), pending.function, pending.userdata);
            return .{ .stream = self, .side = .get, .token = pending.commit() };
        }

        /// Has SDL call `context.put(stream, additional, total)` each time data
        /// is put in the stream, after SDL queued it: `additional` and `total`
        /// are both the bytes of output the put made available. Getting them
        /// (`getData`) during the call takes what a recording device recorded
        /// as it arrives. Until the returned callback is removed.
        ///
        /// `context` points to a value whose type has
        /// `pub fn put(self, stream: *S, additional: usize, total: usize) void`,
        /// with `S` as for `setGetCallback`.
        /// It runs on the thread putting the data: SDL's audio thread for a
        /// stream bound to a recording device, with the stream's and the
        /// device's locks held, so it must be quick and must not call the
        /// main-thread functions. `context` must stay valid until the callback
        /// is removed. A stream has one put callback, as it has one get
        /// callback (`setGetCallback`).
        pub fn setPutCallback(self: *Self, context: anytype) CallbackOf(Self) {
            const adapter = callback.view(StreamAdapter(@TypeOf(context), Self), context);
            const pending = callback.stored(c.audio.SDL_AudioStreamCallback, "put", adapter);
            // SDL fails only for a NULL stream, which a handle is not.
            _ = c.audio.SDL_SetAudioStreamPutCallback(self.toRaw(), pending.function, pending.userdata);
            return .{ .stream = self, .side = .put, .token = pending.commit() };
        }

        /// Stops the program when the stream's `side` format is set and is not
        /// `T`'s, naming both. Called only where `format_checks` holds.
        fn checkFormat(self: *Self, comptime side: Side, comptime T: type, comptime function: []const u8) void {
            const formats = self.getFormat();
            const spec = @field(formats, @tagName(side)) orelse return;
            if (spec.format == Format.of(T)) return;
            wrongFormat(function, @typeName(T), @tagName(side), spec.format);
        }

        /// Stops the program, in every build, when the stream's input format
        /// is set and is not `T`'s: SDL reads the caller's buffers at the
        /// size of the format's samples.
        fn checkFormatAlways(self: *Self, comptime T: type) void {
            const input = self.getFormat().input orelse return;
            aegis.assert.invariant(
                input.format == Format.of(T),
                "zplatform.audio: putPlanarSamples was given samples of another type than the stream's input format",
            );
        }
    };
}

/// The formats of a stream's two ends, as `Stream.getFormat` reads them.
pub const StreamFormat = struct {
    /// The format data is put in, or null when not set.
    input: ?Spec,
    /// The format data comes out in, or null when not set.
    output: ?Spec,
};

/// A stream's lock, held from `Stream.lock` until `unlock`, which must be
/// called on the thread that locked.
pub const StreamLock = LockOf(Stream);

/// A `DeviceStream`'s lock, as `StreamLock` is a `Stream`'s.
pub const DeviceStreamLock = LockOf(DeviceStream);

/// The lock of a stream of type `S`, `Stream` or `DeviceStream`.
fn LockOf(comptime S: type) type {
    return struct {
        const Self = @This();

        /// The stream locked.
        stream: *S,
        /// The thread that holds the lock.
        owner: thread_class.Owner,

        /// Releases the lock. Called off the thread that locked, it stops
        /// the program in safe builds, naming both threads: SDL requires
        /// the locking thread, and the OS would refuse another's unlock.
        pub fn unlock(self: Self) void {
            self.owner.check();
            // SDL fails only for a NULL stream, which a handle is not.
            _ = c.audio.SDL_UnlockAudioStream(self.stream.toRaw());
        }
    };
}

/// Which end of a stream a callback watches.
const Side = enum { input, output, get, put };

/// A stream's get or put callback, set with `Stream.setGetCallback` or
/// `setPutCallback`. `remove` clears it.
pub const StreamCallback = CallbackOf(Stream);

/// A `DeviceStream`'s get or put callback, as `StreamCallback` is a
/// `Stream`'s.
pub const DeviceStreamCallback = CallbackOf(DeviceStream);

/// The get or put callback of a stream of type `S`, `Stream` or
/// `DeviceStream`.
fn CallbackOf(comptime S: type) type {
    return struct {
        const Self = @This();

        /// The stream it is set on.
        stream: *S,
        /// Which of the stream's callbacks it is.
        side: enum { get, put },
        /// The pair SDL holds.
        token: callback.Token(c.audio.SDL_AudioStreamCallback),

        /// Clears the callback. Once it returns SDL makes no further call
        /// to the context: SDL changes it under the stream's lock, which
        /// its calls hold. Remove it before destroying the stream.
        pub fn remove(self: Self) void {
            const raw = self.stream.toRaw();
            // SDL fails only for a NULL stream, which a handle is not.
            _ = switch (self.side) {
                .get => c.audio.SDL_SetAudioStreamGetCallback(raw, null, null),
                .put => c.audio.SDL_SetAudioStreamPutCallback(raw, null, null),
            };
            self.token.release();
        }
    };
}

/// SDL's view of a stream callback's context: SDL's amounts, which SDL
/// never passes negative, as sizes, and its stream as a handle of type `S`.
fn StreamAdapter(comptime Context: type, comptime S: type) type {
    return opaque {
        const Self = @This();

        /// SDL's get callback.
        pub fn get(self: *Self, stream: ?*S, additional: c_int, total: c_int) void {
            callback.contextOf(Context, self).get(stream orelse return, amount(additional), amount(total));
        }

        /// SDL's put callback.
        pub fn put(self: *Self, stream: ?*S, additional: c_int, total: c_int) void {
            callback.contextOf(Context, self).put(stream orelse return, amount(additional), amount(total));
        }

        fn amount(value: c_int) usize {
            return aegis.int.cast(usize, value) catch 0;
        }
    };
}

/// SDL's view of a `putDataNoCopy` context: SDL's pointer and length as
/// the bytes, and the end of the registration.
fn ReleaseAdapter(comptime Context: type) type {
    return opaque {
        const Self = @This();

        /// SDL's data-complete callback: SDL is done with the bytes.
        pub fn release(self: *Self, data: ?*const anyopaque, len: c_int) void {
            callback.stored(c.audio.SDL_AudioStreamDataCompleteCallback, "release", self).release();
            const size = aegis.int.cast(usize, len) catch 0;
            const bytes: []const u8 = if (size == 0) &.{} else ownership.bytes(data orelse return, size);
            callback.contextOf(Context, self).release(bytes);
        }
    };
}

/// The number of audio drivers this build of SDL has. Any thread may call
/// it.
pub fn getNumDrivers() usize {
    return ownership.fromCount(c.audio.SDL_GetNumAudioDrivers());
}

/// The name of audio driver `index`, from 0 to `getNumDrivers() - 1`, in
/// the order SDL tries them, or null past the end. A name is a short ASCII
/// word ("coreaudio", "pipewire", "dummy", "disk") that
/// `SDL_HINT_AUDIO_DRIVER` takes. The string is SDL's, and lives as long
/// as the program.
pub fn getDriver(index: usize) ?[:0]const u8 {
    return ownership.borrowed(c.audio.SDL_GetAudioDriver(ownership.toIndex(index)));
}

/// The name of the audio driver in use, or null when audio is not
/// started. The string is SDL's, and lives as long as the program.
pub fn getCurrentDriver() ?[:0]const u8 {
    return ownership.borrowed(c.audio.SDL_GetCurrentAudioDriver());
}

/// The playback devices connected now, removed ones left out. Free the
/// list with `deinit`. Fails when audio is not running.
pub fn getPlaybackDevices() Error!ownership.Owned([]const DeviceId) {
    var count: c_int = 0;
    const array = try err.nonNull(c.audio.SDL_GetAudioPlaybackDevices(&count));
    return .adopt(ownership.idSlice(DeviceId, array, count));
}

/// The recording devices connected now, removed ones left out. Free the
/// list with `deinit`. Fails when audio is not running.
pub fn getRecordingDevices() Error!ownership.Owned([]const DeviceId) {
    var count: c_int = 0;
    const array = try err.nonNull(c.audio.SDL_GetAudioRecordingDevices(&count));
    return .adopt(ownership.idSlice(DeviceId, array, count));
}

/// A new stream converting `input` to `output`; either may be null and
/// set later (`Stream.setFormat`, or by binding it to a device). Destroy it
/// with `destroy`. Audio need not be running. Fails for a format SDL does
/// not convert, as `Stream.setFormat` does.
pub fn createStream(input: ?Spec, output: ?Spec) Error!*Stream {
    return .fromRaw(try err.nonNull(c.audio.SDL_CreateAudioStream(rawSpec(&input), rawSpec(&output))));
}

/// Opens device `id` and a stream bound to it in one call: a new logical
/// device, paused, whose one stream takes `spec` at the app's end (null
/// for the device's own format) and the device's format at the other.
/// `DeviceStream.resumeDevice` starts it; set the stream's callback
/// (`setGetCallback` for playback, `setPutCallback` for recording) before
/// that. Destroying the stream closes the device. The stream is a
/// `DeviceStream`, whose binding cannot change: it has no `unbind`, and
/// `Device.bindStream`, `bindStreams` and `unbindStreams` do not take it
/// (`DeviceStream` has why). Fails as `DeviceId.open` does.
pub fn openDeviceStream(id: DeviceId, spec: ?Spec) Error!*DeviceStream {
    return .fromRaw(try err.nonNull(c.audio.SDL_OpenAudioDeviceStream(@backingInt(id), rawSpec(&spec), null, null)));
}

/// Unbinds every stream of `streams` from its device, as `Stream.unbind`
/// does each, in one step for the devices that play them. A stream listed
/// twice is unbound once; each is compared with those before it, quadratic
/// in the count. A `DeviceStream` does not compile here.
pub fn unbindStreams(streams: []const *Stream) void {
    var rest = streams;
    while (rest.len > 0) {
        // SDL locks a stream's device once for each time it is listed, and
        // unlocks it once (UPSTREAM.md).
        const part = rest[0..@min(untilRepeat(rest), max_streams)];
        const raw = mirror.cast([]const *c.audio.SDL_AudioStream, part);
        // safe: part.len is at most max_streams, SDL's int.
        c.audio.SDL_UnbindAudioStreams(ownership.nullablePointers(c.audio.SDL_AudioStream, raw), @intCast(part.len));
        rest = rest[part.len..];
    }
}

/// How many of `streams`, from the first, come before one already among them.
fn untilRepeat(streams: []const *Stream) usize {
    for (streams, 0..) |stream, i| {
        if (std.mem.findScalar(*Stream, streams[0..i], stream) != null) return i;
    }
    return streams.len;
}

/// The most streams one SDL call takes: its count is an `int`.
const max_streams = std.math.maxInt(c_int);

/// Audio data loaded from a WAV file, with its format. Free it with
/// `deinit`.
pub const Wav = struct {
    /// The format of `data`.
    spec: Spec,
    /// The samples, interleaved, as SDL decoded them: PCM as it is, and
    /// ADPCM, A-law and mu-law decoded to 16-bit samples.
    data: ownership.Owned([]u8),

    /// Frees the samples.
    pub fn deinit(self: Wav) void {
        self.data.deinit();
    }
};

/// Loads the WAV file at `path`. SDL reads PCM (8, 16, 24 and 32-bit
/// integers, 32-bit floats), IMA and MS ADPCM, A-law and mu-law;
/// `SDL_HINT_WAVE_*` hints say how it treats damaged files. A file of no
/// samples loads as its format and no data. Fails for a file that cannot be
/// read or is no WAV SDL takes.
pub fn loadWav(path: [:0]const u8) Error!Wav {
    var wav: RawWav = .{};
    try err.ok(c.audio.SDL_LoadWAV(path, &wav.spec, &wav.data, &wav.len));
    return wav.adopt();
}

/// Loads a WAV file from `stream`, as `loadWav` does. The stream stays open,
/// whether this fails or not, and the caller closes it.
pub fn loadWavIo(stream: *IoStream) Error!Wav {
    var wav: RawWav = .{};
    try err.ok(c.audio.SDL_LoadWAV_IO(stream.toRaw(), false, &wav.spec, &wav.data, &wav.len));
    return wav.adopt();
}

/// What SDL's WAV loaders fill.
const RawWav = struct {
    spec: c.audio.SDL_AudioSpec = std.mem.zeroes(c.audio.SDL_AudioSpec),
    data: ?[*]u8 = null,
    len: u32 = 0,

    fn adopt(self: *const RawWav) Error!Wav {
        // A file of no samples is a success with a NULL for them: an empty
        // block stands for it, for `deinit` to free.
        const data = self.data orelse ownership.handOver(u8, &.{}, 0) orelse return error.SdlFailed;
        return .{ .spec = mirror.cast(*const Spec, &self.spec).*, .data = .adopt(ownership.writableBytes(data, self.len)) };
    }
};

/// Mixes `src` into `dst`, sample by sample, both of `format`: each
/// sample of `src`, scaled by `volume` (0 to 1 keeps it at or under its
/// level; above amplifies), is added to `dst`'s, clipped to the format's
/// range. A tool for mixing by hand; streams on one device are mixed by
/// SDL. `dst` holds `src.len` bytes or more; a shorter one stops the
/// program, in every build. Fails for a format SDL does not mix, and with
/// `error.TooLong` past SDL's `Uint32`.
pub fn mix(dst: []u8, src: []const u8, format: Format, volume: f32) (Error || err.TooLong)!void {
    aegis.assert.invariant(dst.len >= src.len, "zplatform.audio: mix was given a destination shorter than its source");
    const len = aegis.int.cast(u32, src.len) catch return error.TooLong;
    return err.ok(c.audio.SDL_MixAudio(dst.ptr, src.ptr, @backingInt(format), len, volume));
}

/// `data`, in `input`'s format, converted to `output`'s, in a new buffer
/// the caller frees with `deinit`. One stream's work in one call: for a
/// sound converted once on loading. Fails for a format SDL does not
/// convert, data that is not a whole number of sample frames, and with
/// `error.TooLong` past SDL's `int`.
pub fn convertSamples(input: Spec, data: []const u8, output: Spec) (Error || err.TooLong)!ownership.Owned([]u8) {
    const len = aegis.int.cast(c_int, data.len) catch return error.TooLong;
    var converted: ?[*]u8 = null;
    var converted_len: c_int = 0;
    try err.ok(c.audio.SDL_ConvertAudioSamples(rawSpec(&@as(?Spec, input)), data.ptr, len, rawSpec(&@as(?Spec, output)), &converted, &converted_len));
    // safe: SDL fills a length no less than 0 on success.
    return .adopt(ownership.writableBytes(try err.nonNull(converted), @intCast(converted_len)));
}

/// The most channels SDL takes, and with them the most channel buffers it
/// reads from a planar put (`SDL_IsSupportedChannelCount`,
/// src/audio/SDL_audiocvt.c:122-125).
const max_channels = 8;
/// The widest sample frame SDL's formats make: 8 channels of 4 bytes.
const max_frame_size = max_channels * 4;

/// Whether `putSamples` and `getSamples` check the sample type against the
/// stream's format: in zplatform's safe builds.
const format_checks = builtin.optimize.runtimeSafety();

/// `spec`, as SDL takes an optional spec.
fn rawSpec(spec: *const ?Spec) ?*const c.audio.SDL_AudioSpec {
    return if (spec.*) |*set| mirror.cast(*const c.audio.SDL_AudioSpec, set) else null;
}

/// A spec SDL filled, or null for its format of 0, a spec not set.
fn setSpec(raw: *const c.audio.SDL_AudioSpec) ?Spec {
    if (raw.format == c.audio.SDL_AUDIO_UNKNOWN) return null;
    return mirror.cast(*const Spec, raw).*;
}

/// A channel map SDL returned, or null for its NULL.
fn channelMap(map: ?[*]c_int, count: c_int) ?ownership.Owned([]const c_int) {
    const entries = map orelse return null;
    // A map SDL returns has its count, which is not negative.
    const len = aegis.int.cast(usize, count) catch 0;
    return .adopt(ownership.counted(c_int, entries, len));
}

fn wrongFormat(comptime function: []const u8, sample: []const u8, side: []const u8, format: Format) noreturn {
    @branchHint(.cold);
    std.debug.panic("zplatform.audio: {s} was given {s} samples for a stream whose {s} format is {s}", .{
        function, sample, side, format.getName(),
    });
}
