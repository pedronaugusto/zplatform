//! A call that must not compile where this is built: `system.ios` on a
//! target that is not iOS, tvOS or visionOS. The build compiles this file
//! and passes only when that fails with the error `build.zig` gives for it
//! (`platform_misuse`).

const zplatform = @import("zplatform");

comptime {
    _ = &misuse;
}

fn misuse() void {
    zplatform.system.ios.setEventPump(true);
}
