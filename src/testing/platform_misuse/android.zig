//! A call that must not compile where this is built: `system.android` on a
//! target that is not Android. The build compiles this file and passes only
//! when that fails with the error `build.zig` gives for it
//! (`platform_misuse`).

const zplatform = @import("zplatform");

comptime {
    _ = &misuse;
}

fn misuse() !void {
    _ = try zplatform.system.android.getActivity();
}
