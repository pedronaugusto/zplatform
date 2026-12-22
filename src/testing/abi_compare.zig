//! Types of the raw layer against translate-c's, as values that cross the
//! boundary: the comparison both checks of declarations make, `abi.zig` for
//! the target's own header and `abi_platform.zig` for the header as Android,
//! iOS and the GDK read it. `abi.zig` says what it compares, and what it does
//! not catch.

const std = @import("std");
const builtin = @import("builtin");
const h = @import("sdl_h");
const lists = @import("sdl_lists");
const shape = @import("abi_shape.zig");

const fail = shape.fail;
const num = shape.num;
const pointerOf = shape.pointerOf;

/// "3 parameters", for a refusal.
pub fn params(comptime n: usize) []const u8 {
    return num(n) ++ (if (n == 1) " parameter" else " parameters");
}

/// A type's own name with its namespace and translate-c's tag prefix removed:
/// `zplatform.c.assert.SDL_AssertData` and `sdl_h.struct_SDL_AssertData` are
/// both `SDL_AssertData`.
pub fn baseName(comptime T: type) []const u8 {
    var name: []const u8 = @typeName(T);
    if (std.mem.findScalarLast(u8, name, '.')) |dot| name = name[dot + 1 ..];
    for ([_][]const u8{ "struct_", "union_", "enum_" }) |tag| {
        if (std.mem.startsWith(u8, name, tag)) return name[tag.len..];
    }
    return name;
}

// ---------------------------------------------------------------------------
// Type comparison

/// `Ours` (the Zig side) against `Theirs` (translate-c's), as a value crosses
/// the boundary.
pub fn sameType(comptime what: []const u8, comptime Ours: type, comptime Theirs: type) void {
    if (std.mem.find(u8, @typeName(Ours), "VaList") != null) {
        fail(what ++ " is `" ++ @typeName(Ours) ++ "`; `std.builtin.VaList` is not C's va_list as passed, and a va_list parameter is `?*anyopaque`");
    }
    if (isDistinctVaList(Theirs)) {
        fail(what ++ " is C's va_list (`" ++ @typeName(Theirs) ++ "`), where SDL's header declares no va_list parameter");
    }
    const ours = pointerOf(Ours);
    const theirs = pointerOf(Theirs);
    if (ours != null or theirs != null) {
        if (ours == null) fail(what ++ " is a pointer in C but `" ++ @typeName(Ours) ++ "` on the Zig side");
        if (theirs == null) fail(what ++ " is `" ++ @typeName(Ours) ++ "` on the Zig side but `" ++ @typeName(Theirs) ++ "` in C");
        const o = ours.?;
        const t = theirs.?;
        if (o.c) fail(what ++ " is a C pointer (`[*c]`) on the Zig side; the raw layer writes the pointer it means");
        if (!o.optional) fail(what ++ " is a non-optional pointer on the Zig side; every pointer in the raw layer is optional, as C's are");
        sameSize(what, Ours, Theirs);
        if (o.is_const != t.is_const) {
            fail(what ++ " points to " ++ (if (o.is_const) "const" else "mutable") ++ " data on the Zig side but " ++
                (if (t.is_const) "const" else "mutable") ++ " data in C");
        }
        samePointee(what, o.child, t.child);
        return;
    }
    sameValueType(what, Ours, Theirs);
}

// ---------------------------------------------------------------------------
// va_list

/// A parameter SDL's header declares `va_list`: `?*anyopaque` on the Zig side,
/// and in C this target's va_list as passed. Which parameters those are comes
/// from the header's text, since on Windows and Apple arm64 C's va_list is a
/// `char *` that no type can tell from any other.
fn sameVaList(comptime what: []const u8, comptime Ours: type, comptime Theirs: type) void {
    if (Ours != ?*anyopaque) {
        fail(what ++ " is a va_list in C but `" ++ @typeName(Ours) ++ "` on the Zig side; a va_list parameter is `?*anyopaque`");
    }
    const Passed = vaListPassed();
    if (Theirs != Passed) {
        fail(what ++ " is declared `va_list` by SDL's header, but translate-c gives it `" ++ @typeName(Theirs) ++
            "`, not this target's va_list as passed, `" ++ @typeName(Passed) ++ "`");
    }
}

/// The type translate-c gives a parameter declared `va_list` on this target,
/// once this target's va_list is asserted to be what BINDING.md's ABI facts
/// say, and so passed pointer-sized. A target with no stated fact is refused.
fn vaListPassed() type {
    const target = builtin.target;
    const V = h.va_list;
    const where = "C's va_list on " ++ @tagName(target.cpu.arch) ++ "-" ++ @tagName(target.os.tag) ++ " is `" ++ @typeName(V) ++ "`, ";
    if (target.os.tag == .windows or (target.cpu.arch == .aarch64 and target.os.tag.isDarwin())) {
        // Windows and Apple arm64: `char *`.
        if (V != [*c]u8) fail(where ++ "not the `char *` of Windows and Apple arm64");
        if (@sizeOf(V) != @sizeOf(?*anyopaque)) fail(where ++ "which is not pointer-sized");
        return V;
    }
    switch (target.cpu.arch) {
        .x86_64 => {
            // SysV: an array of one `__va_list_tag`. A parameter of array type
            // is a pointer to its first element.
            const ok = switch (@typeInfo(V)) {
                .array => |a| a.len == 1 and @typeInfo(a.child) == .@"struct",
                else => false,
            };
            if (!ok) fail(where ++ "not the one-element array of x86_64 SysV");
            const Passed = [*c]@typeInfo(V).array.child;
            if (@sizeOf(Passed) != @sizeOf(?*anyopaque)) fail(where ++ "which does not decay to a pointer-sized value");
            return Passed;
        },
        .aarch64 => {
            // AAPCS64: a 32-byte struct. A composite larger than 16 bytes is
            // passed as a pointer to a copy (AAPCS64 B.4).
            if (@typeInfo(V) != .@"struct" or @sizeOf(V) != 32) fail(where ++ "not the 32-byte struct of AAPCS64");
            return V;
        },
        else => fail(where ++ "and BINDING.md states no fact for how C passes it there; state one before checking this target"),
    }
}

/// Whether `T` is a type only C's va_list has: the decayed array of x86_64
/// SysV, or AAPCS64's struct. Windows' and Apple arm64's `char *` is not.
fn isDistinctVaList(comptime T: type) bool {
    return switch (@typeInfo(h.va_list)) {
        .array => |a| T == [*c]a.child,
        .@"struct" => T == h.va_list,
        else => false,
    };
}

/// The indices of `name`'s parameters that SDL's header declares `va_list`.
pub fn vaListParams(comptime name: []const u8) []const usize {
    return if (@hasDecl(lists.va_list_params, name)) &@field(lists.va_list_params, name) else &.{};
}

/// Whether parameter `i` is one of `va_params`.
fn isVaListParam(comptime va_params: []const usize, comptime i: usize) bool {
    for (va_params) |v| if (v == i) return true;
    return false;
}

fn sameSize(comptime what: []const u8, comptime Ours: type, comptime Theirs: type) void {
    if (@sizeOf(Ours) != @sizeOf(Theirs)) {
        fail(what ++ " is " ++ num(@sizeOf(Ours)) ++ " bytes on the Zig side but " ++ num(@sizeOf(Theirs)) ++ " in C");
    }
    if (@alignOf(Ours) != @alignOf(Theirs)) {
        fail(what ++ " is aligned to " ++ num(@alignOf(Ours)) ++ " on the Zig side but " ++ num(@alignOf(Theirs)) ++ " in C");
    }
}

/// What a pointer points to. A pointee is compared shallowly: a struct by its
/// name and size, since its own declaration is compared field by field.
fn samePointee(comptime what: []const u8, comptime Ours: type, comptime Theirs: type) void {
    const pointee = what ++ " (pointee)";
    if (Ours == anyopaque or Theirs == anyopaque) {
        if (Ours != Theirs) fail(pointee ++ " is `" ++ @typeName(Ours) ++ "` on the Zig side but `" ++ @typeName(Theirs) ++ "` in C; `void *` is `anyopaque`, and only it");
        return;
    }
    switch (@typeInfo(Ours)) {
        .@"fn" => {
            if (@typeInfo(Theirs) != .@"fn") fail(pointee ++ " is a function on the Zig side but not in C");
            sameFn(what ++ " (callback)", Ours, Theirs, true, &.{});
        },
        .@"opaque" => {
            if (@typeInfo(Theirs) != .@"opaque") fail(pointee ++ " is opaque on the Zig side but not in C");
            sameName(pointee, Ours, Theirs);
        },
        .@"struct", .@"union" => {
            if (std.meta.activeTag(@typeInfo(Theirs)) != std.meta.activeTag(@typeInfo(Ours))) fail(pointee ++ " is a " ++ @tagName(@typeInfo(Ours)) ++ " on the Zig side but not in C");
            sameSize(pointee, Ours, Theirs);
            if (isNamed(Theirs)) sameName(pointee, Ours, Theirs) else sameLayout(pointee, Ours, Theirs);
        },
        .optional, .pointer => sameType(pointee, Ours, Theirs),
        .int, .float, .bool => {
            sameSize(pointee, Ours, Theirs);
            sameKind(pointee, Ours, Theirs);
        },
        .array => sameValueType(pointee, Ours, Theirs),
        else => fail(pointee ++ " is `" ++ @typeName(Ours) ++ "`, which the check cannot classify"),
    }
}

fn isNamed(comptime T: type) bool {
    return std.mem.find(u8, @typeName(T), "unnamed") == null and std.mem.find(u8, @typeName(T), "anon") == null;
}

fn sameName(comptime what: []const u8, comptime Ours: type, comptime Theirs: type) void {
    if (!std.mem.eql(u8, baseName(Ours), baseName(Theirs))) {
        fail(what ++ " is `" ++ baseName(Ours) ++ "` on the Zig side but `" ++ baseName(Theirs) ++ "` in C");
    }
}

fn sameKind(comptime what: []const u8, comptime Ours: type, comptime Theirs: type) void {
    const o = @typeInfo(Ours);
    const t = @typeInfo(Theirs);
    if (std.meta.activeTag(o) != std.meta.activeTag(t)) {
        fail(what ++ " is " ++ @tagName(o) ++ " `" ++ @typeName(Ours) ++ "` on the Zig side but " ++ @tagName(t) ++ " `" ++ @typeName(Theirs) ++ "` in C");
    }
}

/// A value that is not a pointer: a scalar, an array, or a struct or union
/// passed by value.
fn sameValueType(comptime what: []const u8, comptime Ours: type, comptime Theirs: type) void {
    switch (@typeInfo(Ours)) {
        .void => if (Theirs != void) fail(what ++ " is void on the Zig side but `" ++ @typeName(Theirs) ++ "` in C"),
        .bool, .float => {
            sameKind(what, Ours, Theirs);
            sameSize(what, Ours, Theirs);
        },
        .int => |o| {
            sameKind(what, Ours, Theirs);
            sameSize(what, Ours, Theirs);
            const t = @typeInfo(Theirs).int;
            if (o.signedness != t.signedness) {
                fail(what ++ " is " ++ @tagName(o.signedness) ++ " `" ++ @typeName(Ours) ++ "` on the Zig side but " ++
                    @tagName(t.signedness) ++ " `" ++ @typeName(Theirs) ++ "` in C");
            }
        },
        .array => |o| {
            if (@typeInfo(Theirs) != .array) fail(what ++ " is an array on the Zig side but not in C");
            const t = @typeInfo(Theirs).array;
            if (o.len != t.len) fail(what ++ " has " ++ num(o.len) ++ " elements on the Zig side but " ++ num(t.len) ++ " in C");
            sameValueType(what ++ " (element)", o.child, t.child);
        },
        .@"struct", .@"union" => {
            if (std.meta.activeTag(@typeInfo(Theirs)) != std.meta.activeTag(@typeInfo(Ours))) {
                fail(what ++ " is a " ++ @tagName(@typeInfo(Ours)) ++ " on the Zig side but `" ++ @typeName(Theirs) ++ "` in C");
            }
            sameSize(what, Ours, Theirs);
            if (isNamed(Theirs)) sameName(what, Ours, Theirs) else sameLayout(what, Ours, Theirs);
        },
        else => fail(what ++ " is `" ++ @typeName(Ours) ++ "`, which the check cannot classify"),
    }
}

/// A struct or union field by field, by name and in C's order.
pub fn sameLayout(comptime what: []const u8, comptime Ours: type, comptime Theirs: type) void {
    const ours = fieldsOf(what, Ours);
    if (ours.layout != .@"extern") fail(what ++ " is not an extern " ++ @tagName(@typeInfo(Ours)) ++ "; the raw layer lays out as C does");
    if (std.meta.activeTag(@typeInfo(Theirs)) != std.meta.activeTag(@typeInfo(Ours))) {
        fail(what ++ " is a " ++ @tagName(@typeInfo(Ours)) ++ " on the Zig side but not in C");
    }
    const theirs = fieldsOf(what, Theirs);
    sameSize(what, Ours, Theirs);
    for (ours.names, ours.types, 0..) |name, F, i| {
        const field = what ++ "." ++ name;
        if (i >= theirs.names.len) fail(field ++ " has no C twin: the C type has only " ++ num(theirs.names.len) ++ " fields");
        if (!std.mem.eql(u8, name, theirs.names[i])) {
            if (@hasField(Theirs, name)) fail(field ++ " is field #" ++ num(i + 1) ++ " on the Zig side, but C's field #" ++ num(i + 1) ++ " is `" ++ theirs.names[i] ++ "`");
            fail(field ++ " has no C twin: C's field #" ++ num(i + 1) ++ " is `" ++ theirs.names[i] ++ "`");
        }
        if (@typeInfo(Ours) == .@"struct" and @offsetOf(Ours, name) != @offsetOf(Theirs, name)) {
            fail(field ++ " is at offset " ++ num(@offsetOf(Ours, name)) ++ " on the Zig side but " ++ num(@offsetOf(Theirs, name)) ++ " in C");
        }
        sameType(field, F, theirs.types[i]);
    }
    if (ours.names.len != theirs.names.len) {
        fail(what ++ " has " ++ num(ours.names.len) ++ " fields on the Zig side but " ++ num(theirs.names.len) ++
            " in C; the first missing is `" ++ theirs.names[ours.names.len] ++ "`");
    }
}

const Fields = struct {
    layout: std.lang.Type.ContainerLayout,
    names: []const [:0]const u8,
    types: []const type,
};

fn fieldsOf(comptime what: []const u8, comptime T: type) Fields {
    return switch (@typeInfo(T)) {
        .@"struct" => |s| .{ .layout = s.layout, .names = s.field_names, .types = s.field_types },
        .@"union" => |u| .{ .layout = u.layout, .names = u.field_names, .types = u.field_types },
        else => fail(what ++ " is `" ++ @typeName(T) ++ "`, not a struct or union"),
    };
}

/// Two function types: count, variadic-ness, calling convention, then each
/// parameter and the return. `va_params` are the parameters SDL's header
/// declares `va_list`.
pub fn sameFn(comptime what: []const u8, comptime Ours: type, comptime Theirs: type, comptime check_callconv: bool, comptime va_params: []const usize) void {
    const o = @typeInfo(Ours).@"fn";
    const t = @typeInfo(Theirs).@"fn";
    if (o.param_types.len != t.param_types.len) {
        fail(what ++ " takes " ++ params(o.param_types.len) ++ " on the Zig side but " ++ num(t.param_types.len) ++ " in C");
    }
    if (o.attrs.varargs != t.attrs.varargs) {
        fail(what ++ " is " ++ (if (o.attrs.varargs) "variadic" else "not variadic") ++ " on the Zig side but " ++
            (if (t.attrs.varargs) "variadic" else "not variadic") ++ " in C");
    }
    if (check_callconv and !o.attrs.@"callconv".eql(t.attrs.@"callconv")) {
        fail(what ++ " has calling convention ." ++ @tagName(o.attrs.@"callconv") ++ " on the Zig side but ." ++ @tagName(t.attrs.@"callconv") ++ " in C");
    }
    for (o.param_types, t.param_types, 0..) |P, Q, i| {
        const param = what ++ " parameter " ++ num(i + 1);
        if (P == null or Q == null) fail(param ++ " is generic");
        if (isVaListParam(va_params, i)) sameVaList(param, P.?, Q.?) else sameType(param, P.?, Q.?);
    }
    sameType(what ++ " return", o.return_type orelse fail(what ++ " has a generic return"), t.return_type orelse fail(what ++ " has a generic return in C"));
}

/// A constant's value `value` against translate-c's `theirs`.
pub fn sameConstant(comptime what: []const u8, comptime value: anytype, comptime theirs: anytype) void {
    const O = @TypeOf(value);
    const T = @TypeOf(theirs);
    if (T == type or @typeInfo(T) == .@"fn") fail(what ++ " is a value on the Zig side but a " ++ (if (T == type) "type" else "function") ++ " in C");
    if (isString(O)) {
        if (!isString(T)) fail(what ++ " is a string on the Zig side but `" ++ @typeName(T) ++ "` in C");
        if (!std.mem.eql(u8, value, theirs)) fail(what ++ " is \"" ++ value ++ "\" on the Zig side but \"" ++ theirs ++ "\" in C");
        return;
    }
    switch (@typeInfo(O)) {
        .int, .comptime_int => switch (@typeInfo(T)) {
            .int, .comptime_int => if (value != theirs) fail(what ++ " is " ++ num(value) ++ " on the Zig side but " ++ num(theirs) ++ " in C"),
            else => fail(what ++ " is an integer on the Zig side but `" ++ @typeName(T) ++ "` in C"),
        },
        .float, .comptime_float => switch (@typeInfo(T)) {
            .float, .comptime_float => if (value != theirs) fail(what ++ " is " ++ std.fmt.comptimePrint("{e}", .{value}) ++ " on the Zig side but " ++ std.fmt.comptimePrint("{e}", .{theirs}) ++ " in C"),
            else => fail(what ++ " is a float on the Zig side but `" ++ @typeName(T) ++ "` in C"),
        },
        .bool => if (T != bool or value != theirs) fail(what ++ " differs from C"),
        else => fail(what ++ " is a `" ++ @typeName(O) ++ "`, which the check cannot classify"),
    }
}

fn isString(comptime T: type) bool {
    const p = switch (@typeInfo(T)) {
        .pointer => |p| p,
        else => return false,
    };
    if (p.size != .one) return false;
    const a = switch (@typeInfo(p.child)) {
        .array => |a| a,
        else => return false,
    };
    return a.child == u8;
}
