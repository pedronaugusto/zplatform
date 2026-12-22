//! SDL_audio.h, SDL 3.4.22.
const builtin = @import("builtin");
const SDL_IOStream = @import("iostream.zig").SDL_IOStream;
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;
const CEnum = @import("enum.zig").CEnum;
const unsigned = @import("enum.zig").unsigned;

/// SDL_endian.h's SDL_BYTEORDER, which picks the native aliases of SDL_AudioFormat.
const big_endian = builtin.target.cpu.arch.endian() == .big;

pub const SDL_AUDIO_MASK_BITSIZE: c_uint = 0xFF;
pub const SDL_AUDIO_MASK_FLOAT: c_uint = 1 << 8;
pub const SDL_AUDIO_MASK_BIG_ENDIAN: c_uint = 1 << 12;
pub const SDL_AUDIO_MASK_SIGNED: c_uint = 1 << 15;

pub inline fn SDL_DEFINE_AUDIO_FORMAT(signed: c_int, bigendian: c_int, flt: c_int, size: c_int) c_uint {
    return (@as(c_uint, @as(u16, @truncate(@as(c_uint, @bitCast(signed))))) << 15) |
        (@as(c_uint, @as(u16, @truncate(@as(c_uint, @bitCast(bigendian))))) << 12) |
        (@as(c_uint, @as(u16, @truncate(@as(c_uint, @bitCast(flt))))) << 8) |
        (@as(c_uint, @bitCast(size)) & SDL_AUDIO_MASK_BITSIZE);
}

pub const SDL_AudioFormat = CEnum;
pub const SDL_AUDIO_UNKNOWN: SDL_AudioFormat = 0x0000;
pub const SDL_AUDIO_U8: SDL_AudioFormat = 0x0008;
pub const SDL_AUDIO_S8: SDL_AudioFormat = 0x8008;
pub const SDL_AUDIO_S16LE: SDL_AudioFormat = 0x8010;
pub const SDL_AUDIO_S16BE: SDL_AudioFormat = 0x9010;
pub const SDL_AUDIO_S32LE: SDL_AudioFormat = 0x8020;
pub const SDL_AUDIO_S32BE: SDL_AudioFormat = 0x9020;
pub const SDL_AUDIO_F32LE: SDL_AudioFormat = 0x8120;
pub const SDL_AUDIO_F32BE: SDL_AudioFormat = 0x9120;
pub const SDL_AUDIO_S16: SDL_AudioFormat = if (big_endian) 0x9010 else 0x8010;
pub const SDL_AUDIO_S32: SDL_AudioFormat = if (big_endian) 0x9020 else 0x8020;
pub const SDL_AUDIO_F32: SDL_AudioFormat = if (big_endian) 0x9120 else 0x8120;

pub inline fn SDL_AUDIO_BITSIZE(x: SDL_AudioFormat) c_uint {
    return unsigned(x) & SDL_AUDIO_MASK_BITSIZE;
}

pub inline fn SDL_AUDIO_BYTESIZE(x: SDL_AudioFormat) c_uint {
    return SDL_AUDIO_BITSIZE(x) / 8;
}

pub inline fn SDL_AUDIO_ISFLOAT(x: SDL_AudioFormat) c_uint {
    return unsigned(x) & SDL_AUDIO_MASK_FLOAT;
}

pub inline fn SDL_AUDIO_ISBIGENDIAN(x: SDL_AudioFormat) c_uint {
    return unsigned(x) & SDL_AUDIO_MASK_BIG_ENDIAN;
}

pub inline fn SDL_AUDIO_ISLITTLEENDIAN(x: SDL_AudioFormat) bool {
    return SDL_AUDIO_ISBIGENDIAN(x) == 0;
}

pub inline fn SDL_AUDIO_ISSIGNED(x: SDL_AudioFormat) c_uint {
    return unsigned(x) & SDL_AUDIO_MASK_SIGNED;
}

pub inline fn SDL_AUDIO_ISINT(x: SDL_AudioFormat) bool {
    return SDL_AUDIO_ISFLOAT(x) == 0;
}

pub inline fn SDL_AUDIO_ISUNSIGNED(x: SDL_AudioFormat) bool {
    return SDL_AUDIO_ISSIGNED(x) == 0;
}

pub const SDL_AudioDeviceID = u32;
pub const SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK: SDL_AudioDeviceID = 0xFFFFFFFF;
pub const SDL_AUDIO_DEVICE_DEFAULT_RECORDING: SDL_AudioDeviceID = 0xFFFFFFFE;

pub const SDL_AudioSpec = extern struct {
    format: SDL_AudioFormat,
    channels: c_int,
    freq: c_int,
};

pub inline fn SDL_AUDIO_FRAMESIZE(x: SDL_AudioSpec) c_uint {
    return SDL_AUDIO_BYTESIZE(x.format) *% @as(c_uint, @bitCast(x.channels));
}

pub const SDL_AudioStream = opaque {};

pub extern fn SDL_GetNumAudioDrivers() c_int;
pub extern fn SDL_GetAudioDriver(index: c_int) ?[*:0]const u8;
pub extern fn SDL_GetCurrentAudioDriver() ?[*:0]const u8;
pub extern fn SDL_GetAudioPlaybackDevices(count: ?*c_int) ?[*:0]SDL_AudioDeviceID;
pub extern fn SDL_GetAudioRecordingDevices(count: ?*c_int) ?[*:0]SDL_AudioDeviceID;
pub extern fn SDL_GetAudioDeviceName(devid: SDL_AudioDeviceID) ?[*:0]const u8;
pub extern fn SDL_GetAudioDeviceFormat(devid: SDL_AudioDeviceID, spec: ?*SDL_AudioSpec, sample_frames: ?*c_int) bool;
pub extern fn SDL_GetAudioDeviceChannelMap(devid: SDL_AudioDeviceID, count: ?*c_int) ?[*]c_int;
pub extern fn SDL_OpenAudioDevice(devid: SDL_AudioDeviceID, spec: ?*const SDL_AudioSpec) SDL_AudioDeviceID;
pub extern fn SDL_IsAudioDevicePhysical(devid: SDL_AudioDeviceID) bool;
pub extern fn SDL_IsAudioDevicePlayback(devid: SDL_AudioDeviceID) bool;
pub extern fn SDL_PauseAudioDevice(devid: SDL_AudioDeviceID) bool;
pub extern fn SDL_ResumeAudioDevice(devid: SDL_AudioDeviceID) bool;
pub extern fn SDL_AudioDevicePaused(devid: SDL_AudioDeviceID) bool;
pub extern fn SDL_GetAudioDeviceGain(devid: SDL_AudioDeviceID) f32;
pub extern fn SDL_SetAudioDeviceGain(devid: SDL_AudioDeviceID, gain: f32) bool;
pub extern fn SDL_CloseAudioDevice(devid: SDL_AudioDeviceID) void;
pub extern fn SDL_BindAudioStreams(devid: SDL_AudioDeviceID, streams: ?[*]const ?*SDL_AudioStream, num_streams: c_int) bool;
pub extern fn SDL_BindAudioStream(devid: SDL_AudioDeviceID, stream: ?*SDL_AudioStream) bool;
pub extern fn SDL_UnbindAudioStreams(streams: ?[*]const ?*SDL_AudioStream, num_streams: c_int) void;
pub extern fn SDL_UnbindAudioStream(stream: ?*SDL_AudioStream) void;
pub extern fn SDL_GetAudioStreamDevice(stream: ?*SDL_AudioStream) SDL_AudioDeviceID;
pub extern fn SDL_CreateAudioStream(src_spec: ?*const SDL_AudioSpec, dst_spec: ?*const SDL_AudioSpec) ?*SDL_AudioStream;
pub extern fn SDL_GetAudioStreamProperties(stream: ?*SDL_AudioStream) SDL_PropertiesID;

pub const SDL_PROP_AUDIOSTREAM_AUTO_CLEANUP_BOOLEAN = "SDL.audiostream.auto_cleanup";

pub extern fn SDL_GetAudioStreamFormat(stream: ?*SDL_AudioStream, src_spec: ?*SDL_AudioSpec, dst_spec: ?*SDL_AudioSpec) bool;
pub extern fn SDL_SetAudioStreamFormat(stream: ?*SDL_AudioStream, src_spec: ?*const SDL_AudioSpec, dst_spec: ?*const SDL_AudioSpec) bool;
pub extern fn SDL_GetAudioStreamFrequencyRatio(stream: ?*SDL_AudioStream) f32;
pub extern fn SDL_SetAudioStreamFrequencyRatio(stream: ?*SDL_AudioStream, ratio: f32) bool;
pub extern fn SDL_GetAudioStreamGain(stream: ?*SDL_AudioStream) f32;
pub extern fn SDL_SetAudioStreamGain(stream: ?*SDL_AudioStream, gain: f32) bool;
pub extern fn SDL_GetAudioStreamInputChannelMap(stream: ?*SDL_AudioStream, count: ?*c_int) ?[*]c_int;
pub extern fn SDL_GetAudioStreamOutputChannelMap(stream: ?*SDL_AudioStream, count: ?*c_int) ?[*]c_int;
pub extern fn SDL_SetAudioStreamInputChannelMap(stream: ?*SDL_AudioStream, chmap: ?[*]const c_int, count: c_int) bool;
pub extern fn SDL_SetAudioStreamOutputChannelMap(stream: ?*SDL_AudioStream, chmap: ?[*]const c_int, count: c_int) bool;
pub extern fn SDL_PutAudioStreamData(stream: ?*SDL_AudioStream, buf: ?*const anyopaque, len: c_int) bool;

pub const SDL_AudioStreamDataCompleteCallback = ?*const fn (userdata: ?*anyopaque, buf: ?*const anyopaque, buflen: c_int) callconv(.c) void;

pub extern fn SDL_PutAudioStreamDataNoCopy(stream: ?*SDL_AudioStream, buf: ?*const anyopaque, len: c_int, callback: SDL_AudioStreamDataCompleteCallback, userdata: ?*anyopaque) bool;
pub extern fn SDL_PutAudioStreamPlanarData(stream: ?*SDL_AudioStream, channel_buffers: ?[*]const ?*const anyopaque, num_channels: c_int, num_samples: c_int) bool;
pub extern fn SDL_GetAudioStreamData(stream: ?*SDL_AudioStream, buf: ?*anyopaque, len: c_int) c_int;
pub extern fn SDL_GetAudioStreamAvailable(stream: ?*SDL_AudioStream) c_int;
pub extern fn SDL_GetAudioStreamQueued(stream: ?*SDL_AudioStream) c_int;
pub extern fn SDL_FlushAudioStream(stream: ?*SDL_AudioStream) bool;
pub extern fn SDL_ClearAudioStream(stream: ?*SDL_AudioStream) bool;
pub extern fn SDL_PauseAudioStreamDevice(stream: ?*SDL_AudioStream) bool;
pub extern fn SDL_ResumeAudioStreamDevice(stream: ?*SDL_AudioStream) bool;
pub extern fn SDL_AudioStreamDevicePaused(stream: ?*SDL_AudioStream) bool;
pub extern fn SDL_LockAudioStream(stream: ?*SDL_AudioStream) bool;
pub extern fn SDL_UnlockAudioStream(stream: ?*SDL_AudioStream) bool;

pub const SDL_AudioStreamCallback = ?*const fn (userdata: ?*anyopaque, stream: ?*SDL_AudioStream, additional_amount: c_int, total_amount: c_int) callconv(.c) void;

pub extern fn SDL_SetAudioStreamGetCallback(stream: ?*SDL_AudioStream, callback: SDL_AudioStreamCallback, userdata: ?*anyopaque) bool;
pub extern fn SDL_SetAudioStreamPutCallback(stream: ?*SDL_AudioStream, callback: SDL_AudioStreamCallback, userdata: ?*anyopaque) bool;
pub extern fn SDL_DestroyAudioStream(stream: ?*SDL_AudioStream) void;
pub extern fn SDL_OpenAudioDeviceStream(devid: SDL_AudioDeviceID, spec: ?*const SDL_AudioSpec, callback: SDL_AudioStreamCallback, userdata: ?*anyopaque) ?*SDL_AudioStream;

pub const SDL_AudioPostmixCallback = ?*const fn (userdata: ?*anyopaque, spec: ?*const SDL_AudioSpec, buffer: ?[*]f32, buflen: c_int) callconv(.c) void;

pub extern fn SDL_SetAudioPostmixCallback(devid: SDL_AudioDeviceID, callback: SDL_AudioPostmixCallback, userdata: ?*anyopaque) bool;
pub extern fn SDL_LoadWAV_IO(src: ?*SDL_IOStream, closeio: bool, spec: ?*SDL_AudioSpec, audio_buf: ?*?[*]u8, audio_len: ?*u32) bool;
pub extern fn SDL_LoadWAV(path: ?[*:0]const u8, spec: ?*SDL_AudioSpec, audio_buf: ?*?[*]u8, audio_len: ?*u32) bool;
pub extern fn SDL_MixAudio(dst: ?[*]u8, src: ?[*]const u8, format: SDL_AudioFormat, len: u32, volume: f32) bool;
pub extern fn SDL_ConvertAudioSamples(src_spec: ?*const SDL_AudioSpec, src_data: ?[*]const u8, src_len: c_int, dst_spec: ?*const SDL_AudioSpec, dst_data: ?*?[*]u8, dst_len: ?*c_int) bool;
pub extern fn SDL_GetAudioFormatName(format: SDL_AudioFormat) ?[*:0]const u8;
pub extern fn SDL_GetSilenceValueForFormat(format: SDL_AudioFormat) c_int;
