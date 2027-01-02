//! What both halves of the ABI check share: the pinned version, how a refusal
//! reads, a raw file's name, and a pointer type taken apart. The declaration
//! check (`abi.zig`) and the macro comparison (`abi_macros_test.zig`) are two
//! compilations, and neither is a part of the other.

const std = @import("std");
const h = @import("sdl_h");
const lists = @import("sdl_lists");

const pin = .{ 3, 4, 22 };

/// The branches a walk over every declaration may take.
pub const quota = 50_000_000;

/// Refuses: a compile error under the check's name.
pub fn fail(comptime msg: []const u8) noreturn {
    @compileError("zplatform ABI: " ++ msg);
}

/// `n` in decimal.
pub fn num(comptime n: anytype) []const u8 {
    return std.fmt.comptimePrint("{d}", .{n});
}

/// The SDL this check reads, before anything is compared: /opt/homebrew/include
/// holds another SDL, and a check against that copy proves nothing. An SDL that
/// was handed in as another one may have any version.
pub fn assertPinned() void {
    if (!lists.pinned) return;
    comptime {
        const read = .{ h.SDL_MAJOR_VERSION, h.SDL_MINOR_VERSION, h.SDL_MICRO_VERSION };
        if (read[0] != pin[0] or read[1] != pin[1] or read[2] != pin[2]) {
            fail("the translated header is SDL " ++ num(read[0]) ++ "." ++ num(read[1]) ++ "." ++
                num(read[2]) ++ ", not the pinned " ++ num(pin[0]) ++ "." ++ num(pin[1]) ++ "." ++ num(pin[2]));
        }
    }
}

/// A raw file's name, `init` for `c/init.zig`, from its type name.
pub fn fileName(comptime F: type) []const u8 {
    const full = @typeName(F);
    const dot = std.mem.findScalarLast(u8, full, '.') orelse return full;
    return full[dot + 1 ..];
}

/// A pointer type taken apart, an optional one included.
pub const Pointer = struct { child: type, is_const: bool, optional: bool, c: bool };

/// `T` as a pointer, null when it is none.
pub fn pointerOf(comptime T: type) ?Pointer {
    return switch (@typeInfo(T)) {
        .pointer => |p| .{ .child = p.child, .is_const = p.attrs.@"const", .optional = false, .c = p.size == .c },
        .optional => |o| switch (@typeInfo(o.child)) {
            .pointer => |p| .{ .child = p.child, .is_const = p.attrs.@"const", .optional = true, .c = false },
            else => null,
        },
        else => null,
    };
}
