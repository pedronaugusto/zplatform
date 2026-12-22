//! Every wrapper of what only Android, only iOS or only the GDK has,
//! compiled for that platform's own target. No SDL is built for them, so
//! nothing here runs: the build compiles this file once for each and links
//! nothing (`build/abi.zig`), which proves that the wrappers compile where
//! they exist.
//!
//! The functions are found by walking the platform's namespace, so a wrapper
//! added there is compiled here. One that takes a context is generic and
//! needs a call written out, and the walk refuses one that has none.

const std = @import("std");
const builtin = @import("builtin");
const zplatform = @import("zplatform");

const system = zplatform.system;

/// A panic traps: std's default handler prints, which needs more of the
/// platform than its target.
pub const panic = std.debug.no_panic;

comptime {
    if (builtin.target.abi.isAndroid()) {
        compileCalls(system.android, .{.{ "requestPermission", &requestPermission }});
    } else switch (builtin.target.os.tag) {
        .ios => compileCalls(system.ios, .{.{ "setAnimationCallback", &setAnimationCallback }}),
        .windows => compileCalls(system.gdk, .{}),
        else => @compileError("no namespace of zplatform.system is this target's own"),
    }
}

/// Compiles a call of every public function of `Namespace`. `written` pairs
/// the name of each generic one with a pointer to a function that calls it,
/// which taking the pointer compiles.
fn compileCalls(comptime Namespace: type, comptime written: anytype) void {
    for (@typeInfo(Namespace).@"struct".decl_names) |name| {
        const F = @TypeOf(@field(Namespace, name));
        if (@typeInfo(F) != .@"fn") continue;
        if (!@typeInfo(F).@"fn".is_generic) {
            _ = &Caller(@field(Namespace, name)).call;
            continue;
        }
        inline for (written) |pair| {
            if (std.mem.eql(u8, pair[0], name)) break;
        } else @compileError(name ++ " is generic: write its call in src/testing/platform_calls.zig");
    }
}

/// A call of `function` with arguments known only as it runs, so that both
/// sides of each of its branches compile.
fn Caller(comptime function: anytype) type {
    return struct {
        fn call(args: std.meta.ArgsTuple(@TypeOf(function))) void {
            const result = @call(.auto, function, args);
            _ = &result;
        }
    };
}

const Permission = struct {
    granted: bool = false,

    pub fn answered(self: *Permission, permission: [:0]const u8, granted: bool) void {
        _ = permission;
        self.granted = granted;
    }
};

fn requestPermission(context: *Permission) !void {
    try system.android.requestPermission("android.permission.CAMERA", context);
}

const Animation = struct {
    frames: u32 = 0,

    pub fn frame(self: *Animation) void {
        self.frames += 1;
    }
};

fn setAnimationCallback(window: *zplatform.video.Window, interval: u31, context: *Animation) !void {
    const animation = try system.ios.setAnimationCallback(window, interval, context);
    animation.remove();
}
