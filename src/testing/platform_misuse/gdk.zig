//! A call that must not compile where this is built: `system.gdk` in a build
//! that is not for Microsoft's GDK, on Windows as anywhere else. The build
//! compiles this file and passes only when that fails with the error
//! `build.zig` gives for it (`platform_misuse`).

const zplatform = @import("zplatform");

comptime {
    _ = &misuse;
}

fn misuse() !void {
    _ = try zplatform.system.gdk.getTaskQueue();
}
