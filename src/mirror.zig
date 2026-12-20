//! Pointers between an API type and the SDL type it stands for.
//!
//! An API type that declares `pub const Raw = <SDL's type>` is a handle
//! (an opaque type whose pointer is SDL's pointer, as `video.Window` is
//! `SDL_Window`) or a mirror (a type with SDL's layout and typed fields, as
//! `video.DisplayMode` is `SDL_DisplayMode`), which the ABI check proves
//! layout for layout. Either way a pointer to one is a pointer to the
//! other, and `cast` converts between them, checked at compile time to
//! change nothing but that.

const std = @import("std");

/// `value`, a pointer to API types or to the SDL types they declare as
/// `Raw`, as `To`, the same pointer to the other. The pointer's shape
/// (single, many or slice, optional or not) stays as it is, and so does
/// its constness, which it may add but never remove.
/// An element may also be a pointer itself, as in a list of handles
/// (`[]const *SDL_Window` to `[]const *Window`).
pub inline fn cast(comptime To: type, value: anytype) To {
    comptime check(@TypeOf(value), To);
    // safe: check() allows only one pointer shape over an API type and the SDL type it declares as Raw, which the ABI check proves share a layout; a handle is SDL's own pointer.
    return @ptrCast(@alignCast(value));
}

fn check(comptime From: type, comptime To: type) void {
    const what = @typeName(From) ++ " to " ++ @typeName(To);
    const from_optional = @typeInfo(From) == .optional;
    if (from_optional != (@typeInfo(To) == .optional)) @compileError("mirror.cast changes optionality: " ++ what);
    const from = pointer(if (from_optional) @typeInfo(From).optional.child else From, what);
    const to = pointer(if (from_optional) @typeInfo(To).optional.child else To, what);
    if (from.size != to.size or from.size == .c) @compileError("mirror.cast changes the pointer's size, or takes a C pointer: " ++ what);
    if (from.attrs.@"const" and !to.attrs.@"const") @compileError("mirror.cast removes constness: " ++ what);
    if (from.sentinel_ptr != null or to.sentinel_ptr != null) @compileError("mirror.cast takes no sentinel: " ++ what);
    if (mirrored(from.child, to.child)) return;
    // A list of handles: each element a pointer, to an API type and its Raw.
    if (@typeInfo(from.child) == .pointer and @typeInfo(to.child) == .pointer) {
        const inner_from = @typeInfo(from.child).pointer;
        const inner_to = @typeInfo(to.child).pointer;
        if (inner_from.size == .one and inner_to.size == .one and (!inner_from.attrs.@"const" or inner_to.attrs.@"const") and
            mirrored(inner_from.child, inner_to.child)) return;
    }
    @compileError("mirror.cast converts only between an API type and the SDL type it declares as Raw: " ++ what);
}

fn pointer(comptime P: type, comptime what: []const u8) std.lang.Type.Pointer {
    return switch (@typeInfo(P)) {
        .pointer => |info| info,
        else => @compileError("mirror.cast converts pointers: " ++ what),
    };
}

/// Whether one of `A` and `B` declares the other as its `Raw`.
fn mirrored(comptime A: type, comptime B: type) bool {
    return (declaresRaw(A) and A.Raw == B) or (declaresRaw(B) and B.Raw == A);
}

fn declaresRaw(comptime T: type) bool {
    return switch (@typeInfo(T)) {
        .@"struct", .@"opaque", .@"enum", .@"union" => @hasDecl(T, "Raw") and @TypeOf(T.Raw) == type,
        else => false,
    };
}
