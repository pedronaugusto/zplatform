//! A misuse of a device stream that must not compile: it is bound to a device
//! in a list of streams.
//! SDL leaves a stream from `audio.openDeviceStream` in its device's list
//! when asked to unbind it (UPSTREAM.md), so `audio.DeviceStream` offers no
//! way to. The build compiles this file and passes only when that fails with
//! the error `build.zig` gives for it (`device_stream_misuse`).

const zplatform = @import("zplatform");

const audio = zplatform.audio;

comptime {
    _ = &misuse;
}

fn misuse(device: audio.Device, stream: *audio.DeviceStream) !void {
    try device.bindStreams(&.{stream});
}
