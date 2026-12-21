//! The ABI check: every declaration of `zplatform.c` against its C twin in
//! SDL's own `SDL3/SDL.h`, as translate-c reads it from the pinned `sdl`
//! dependency (`sdl_h`). Declarations pair by name, so nothing here lists
//! what to check: the walk finds every declaration of every file in
//! `c.files`, and one it cannot classify is a compile error, never a pass.
//!
//! - functions: parameter count, variadic-ness, calling convention, and
//!   every parameter and the return by size, alignment, signedness and
//!   int-versus-float;
//! - pointers: optional on the Zig side, the same constness, `void *` as
//!   `anyopaque`, and the pointee by size, alignment and int-versus-float, or
//!   by name for a struct, union or opaque type; callbacks signature-deep;
//! - `va_list` parameters, which SDL's header names (`va_list_params`): the
//!   Zig side exactly `?*anyopaque`, and C's the target's `va_list` as
//!   passed, which BINDING.md's ABI facts make pointer-sized; a target with
//!   no stated fact is refused;
//! - structs and unions: size, alignment, and every field by name, in C's
//!   order, with its offset, size and type as above;
//! - type aliases and enums: the type as above;
//! - constants: the value, and a string byte for byte;
//! - `inline fn` macros: the signature where C's twin has one, else the
//!   parameter count and, over integers, the value at a few arguments.
//!
//! The walk also proves the file list complete, and each file complete
//! against its header: every function SDL exports from `SDL_<file>.h` is
//! declared in `c/<file>.zig`, and nothing else is. The one file named
//! otherwise is `c/sdl_main.zig`, for `SDL_main.h` (`renamed_headers`). A second test proves
//! that every function SDL exports (`SDL_dynapi.sym`) is declared somewhere.
//!
//! A function the host's headers hide (Android, iOS, GDK) has no twin here;
//! it is checked for presence in the export list only, and compared on a
//! target whose headers show it. A twin translate-c could not render (a
//! `@compileError` in its output) cannot be touched, so it too is checked for
//! presence only. Which names those are, and which functions each header
//! exports, `abi_lists.zig` reads from the text at build time (`sdl_lists`).
//!
//! What it does not catch: translate-c renders a C pointer as `[*c]T`, so
//! single-versus-many, the sentinel, and a pointee's signedness are the Zig
//! side's word alone; and type info carries no parameter names.
//!
//! A third test walks the API layer and proves that each of its types that
//! stands for an SDL type matches its raw twin (BINDING.md, "API mirrors"):
//! an enum each value, a flag word each bit, a typed ID its integer, an
//! aegis scalar the integer it crosses SDL as, all by size and alignment
//! too; an extern struct must be the raw layer's own, or mirror it field
//! for field.

const std = @import("std");
const builtin = @import("builtin");
const zplatform = @import("zplatform");
const c = zplatform.c;
const h = @import("sdl_h");
const lists = @import("sdl_lists");

const pin = .{ 3, 4, 22 };

const quota = 50_000_000;

fn fail(comptime msg: []const u8) noreturn {
    @compileError("zplatform ABI: " ++ msg);
}

fn num(comptime n: anytype) []const u8 {
    return std.fmt.comptimePrint("{d}", .{n});
}

fn params(comptime n: usize) []const u8 {
    return num(n) ++ (if (n == 1) " parameter" else " parameters");
}

/// The SDL this check reads, before anything is compared: /opt/homebrew/include
/// holds another SDL, and a check against that copy proves nothing.
fn assertPinned() void {
    comptime {
        const read = .{ h.SDL_MAJOR_VERSION, h.SDL_MINOR_VERSION, h.SDL_MICRO_VERSION };
        if (read[0] != pin[0] or read[1] != pin[1] or read[2] != pin[2]) {
            fail("the translated header is SDL " ++ num(read[0]) ++ "." ++ num(read[1]) ++ "." ++
                num(read[2]) ++ ", not the pinned " ++ num(pin[0]) ++ "." ++ num(pin[1]) ++ "." ++ num(pin[2]));
        }
    }
}

// ---------------------------------------------------------------------------
// Names

/// A raw file's name, `init` for `c/init.zig`, from its type name.
fn fileName(comptime F: type) []const u8 {
    const full = @typeName(F);
    const dot = std.mem.findScalarLast(u8, full, '.') orelse return full;
    return full[dot + 1 ..];
}

/// The raw files not named after their header. `SDL_main.h` would be
/// `c/main.zig`, an import preflight's structure check refuses, so it is
/// `c/sdl_main.zig`. Every other file is its header's name without `SDL_`
/// and `.h`, and an entry here is an exception to that rule, not a second
/// rule.
const renamed_headers = [_]struct { file: []const u8, header: []const u8 }{
    .{ .file = "sdl_main", .header = "SDL_main.h" },
};

/// The SDL header a raw file binds: `SDL_init.h` for `init`.
fn headerName(comptime file: []const u8) []const u8 {
    for (renamed_headers) |renamed| {
        if (std.mem.eql(u8, renamed.file, file)) return renamed.header;
    }
    return "SDL_" ++ file ++ ".h";
}

/// A type's own name with its namespace and translate-c's tag prefix removed:
/// `zplatform.c.assert.SDL_AssertData` and `sdl_h.struct_SDL_AssertData` are
/// both `SDL_AssertData`.
fn baseName(comptime T: type) []const u8 {
    var name: []const u8 = @typeName(T);
    if (std.mem.findScalarLast(u8, name, '.')) |dot| name = name[dot + 1 ..];
    for ([_][]const u8{ "struct_", "union_", "enum_" }) |tag| {
        if (std.mem.startsWith(u8, name, tag)) return name[tag.len..];
    }
    return name;
}

/// The C type named `name`, under its typedef or its tag.
fn cType(comptime what: []const u8, comptime name: []const u8) type {
    for ([_][]const u8{ "", "struct_", "union_" }) |tag| {
        if (@hasDecl(h, tag ++ name)) {
            const T = @field(h, tag ++ name);
            if (@TypeOf(T) != type) fail(what ++ " is a type, but SDL's `" ++ name ++ "` is not");
            return T;
        }
    }
    fail(what ++ " has no C declaration named `" ++ name ++ "`");
}

// ---------------------------------------------------------------------------
// SDL's own lists

/// The one exported name no header declares: the entry point Android's Java
/// loader calls (BINDING.md, "Functions"). `assertExempt` refuses the
/// exemption once its reason is gone.
const exempt = "JNI_OnLoad";

/// Every line of `SDL_dynapi.sym` that names a symbol.
const sym_names: []const []const u8 = blk: {
    @setEvalBranchQuota(quota);
    var names: []const []const u8 = &.{};
    var lines = std.mem.tokenizeAny(u8, @embedFile("sdl_dynapi_sym"), "\r\n");
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (line.len < 2 or line[line.len - 1] != ';') continue;
        const name = line[0 .. line.len - 1];
        if (isIdentifier(name)) names = names ++ .{name};
    }
    break :blk names;
};

/// Every function SDL exports: `SDL_dynapi.sym`, less `SDL_DYNAPI_entry` and
/// the exempt `JNI_OnLoad`.
const exported: []const []const u8 = blk: {
    @setEvalBranchQuota(quota);
    var names: []const []const u8 = &.{};
    for (sym_names) |name| {
        if (std.mem.eql(u8, name, "SDL_DYNAPI_entry") or std.mem.eql(u8, name, exempt)) continue;
        names = names ++ .{name};
    }
    break :blk names;
};

/// The exemption holds only while `JNI_OnLoad` is in the export list and no
/// header declares it.
fn assertExempt() void {
    comptime {
        @setEvalBranchQuota(quota);
        var listed = false;
        for (sym_names) |name| listed = listed or std.mem.eql(u8, name, exempt);
        if (!listed) fail("`" ++ exempt ++ "` is exempt from completeness as an export no header declares, but SDL_dynapi.sym no longer lists it; drop the exemption here and in BINDING.md");
        for (@typeInfo(lists.header_functions).@"struct".decl_names) |header| {
            for (@field(lists.header_functions, header)) |name| {
                if (std.mem.eql(u8, name, exempt)) fail("`" ++ exempt ++ "` is exempt from completeness as an export no header declares, but " ++ header ++ " declares it; drop the exemption here and in BINDING.md");
            }
        }
    }
}

const exported_set = blk: {
    @setEvalBranchQuota(quota);
    var pairs: [exported.len]struct { []const u8 } = undefined;
    for (exported, &pairs) |name, *pair| pair.* = .{name};
    break :blk std.StaticStringMap(void).initComptime(pairs);
};

fn isIdentifier(comptime s: []const u8) bool {
    if (s.len == 0 or std.ascii.isDigit(s[0])) return false;
    for (s) |ch| if (!std.ascii.isAlphanumeric(ch) and ch != '_') return false;
    return true;
}

fn isExported(comptime name: []const u8) bool {
    return exported_set.has(name);
}

/// The functions `file`'s header declares `extern SDL_DECLSPEC`.
fn headerFunctions(comptime file: []const u8) []const []const u8 {
    const header = headerName(file);
    if (!@hasDecl(lists.header_functions, header)) fail("`c." ++ file ++ "` names no SDL header: there is no " ++ header);
    return &@field(lists.header_functions, header);
}

/// A name translate-c could not render. Touching one is a compile error, so a
/// declaration whose twin is one is checked for presence only.
fn isUntranslated(comptime name: []const u8) bool {
    return @hasDecl(lists.untranslated, name);
}

// ---------------------------------------------------------------------------
// Type comparison

const Pointer = struct { child: type, is_const: bool, optional: bool, c: bool };

fn pointerOf(comptime T: type) ?Pointer {
    return switch (@typeInfo(T)) {
        .pointer => |p| .{ .child = p.child, .is_const = p.attrs.@"const", .optional = false, .c = p.size == .c },
        .optional => |o| switch (@typeInfo(o.child)) {
            .pointer => |p| .{ .child = p.child, .is_const = p.attrs.@"const", .optional = true, .c = false },
            else => null,
        },
        else => null,
    };
}

/// `Ours` (the Zig side) against `Theirs` (translate-c's), as a value crosses
/// the boundary.
fn sameType(comptime what: []const u8, comptime Ours: type, comptime Theirs: type) void {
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
fn vaListParams(comptime name: []const u8) []const usize {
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
fn sameLayout(comptime what: []const u8, comptime Ours: type, comptime Theirs: type) void {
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
fn sameFn(comptime what: []const u8, comptime Ours: type, comptime Theirs: type, comptime check_callconv: bool, comptime va_params: []const usize) void {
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

// ---------------------------------------------------------------------------
// The declarations

const Tally = struct {
    functions: usize = 0,
    hidden: usize = 0,
    macros: usize = 0,
    untranslated: []const []const u8 = &.{},
    types: usize = 0,
    layouts: usize = 0,
    constants: usize = 0,
};

fn checkFile(comptime F: type, comptime tally: *Tally) void {
    const file = fileName(F);
    for (@typeInfo(F).@"struct".decl_names) |name| {
        const what = "`c." ++ file ++ "." ++ name ++ "`";
        const V = @TypeOf(@field(F, name));
        if (V == type) {
            checkTypeDecl(what, name, @field(F, name), tally);
        } else if (@typeInfo(V) == .@"fn") {
            checkFnDecl(what, file, name, V, F, tally);
        } else {
            checkConstant(what, name, @field(F, name), tally);
        }
    }

    // The other way round: every function SDL exports from this file's header
    // is declared here.
    for (headerFunctions(file)) |name| {
        if (!isExported(name)) continue;
        if (!@hasDecl(F, name) or @typeInfo(@TypeOf(@field(F, name))) != .@"fn") {
            fail(headerName(file) ++ " declares `" ++ name ++ "`, which SDL exports, but `c." ++ file ++ "` does not declare it");
        }
    }
}

fn checkTypeDecl(comptime what: []const u8, comptime name: []const u8, comptime T: type, comptime tally: *Tally) void {
    const C = cType(what, name);
    switch (@typeInfo(T)) {
        .@"struct" => |s| {
            if (s.layout != .@"extern") fail(what ++ " is a Zig struct, which the check cannot classify: the raw layer holds extern structs only");
            sameLayout(what, T, C);
            tally.layouts += 1;
        },
        .@"union" => |u| {
            if (u.layout != .@"extern") fail(what ++ " is a Zig union, which the check cannot classify: the raw layer holds extern unions only");
            sameLayout(what, T, C);
            tally.layouts += 1;
        },
        .@"opaque" => {
            if (@typeInfo(C) != .@"opaque") fail(what ++ " is opaque on the Zig side but `" ++ @typeName(C) ++ "` in C");
            tally.types += 1;
        },
        .int, .float, .bool, .optional, .pointer => {
            sameType(what, T, C);
            tally.types += 1;
        },
        else => fail(what ++ " is `" ++ @typeName(T) ++ "`, which the check cannot classify"),
    }
}

fn checkFnDecl(
    comptime what: []const u8,
    comptime file: []const u8,
    comptime name: []const u8,
    comptime V: type,
    comptime F: type,
    comptime tally: *Tally,
) void {
    const info = @typeInfo(V).@"fn";
    switch (info.attrs.@"callconv") {
        .@"inline" => {
            checkMacro(what, file, F, name, tally);
            return;
        },
        .auto => fail(what ++ " is a Zig function, which the raw layer does not hold: it pairs with nothing in SDL"),
        else => {},
    }
    if (!isExported(name)) fail(what ++ " is declared extern, but SDL does not export `" ++ name ++ "`");
    if (!inHeader(file, name)) {
        fail(what ++ " is not declared by " ++ headerName(file) ++ "; each function lives in the file of its header");
    }
    if (!@hasDecl(h, name)) {
        // Hidden on this host (Android, iOS, GDK): exported, so present.
        tally.hidden += 1;
        return;
    }
    if (isUntranslated(name)) return untranslatable(name, tally);
    const C = @TypeOf(@field(h, name));
    if (@typeInfo(C) != .@"fn") fail(what ++ " is a function on the Zig side but `" ++ @typeName(C) ++ "` in C");
    sameFn(what, V, C, true, vaListParams(name));
    tally.functions += 1;
}

fn inHeader(comptime file: []const u8, comptime name: []const u8) bool {
    for (headerFunctions(file)) |n| if (std.mem.eql(u8, n, name)) return true;
    return false;
}

/// An `inline fn`: an API macro or a header `static inline` function. Its C
/// wrapper in `abi_macros.c` must exist, for the same header, with the same
/// signature, and where translate-c gave C's own twin a signature (a
/// `static inline` function) that is compared too. Its values are compared
/// with C's at run time, by "abi: every inline fn computes what C does".
fn checkMacro(
    comptime what: []const u8,
    comptime file: []const u8,
    comptime F: type,
    comptime name: []const u8,
    comptime tally: *Tally,
) void {
    if (!@hasDecl(lists.macro_wrappers, name)) {
        fail(what ++ " has no C wrapper: every inline fn is compared with SDL's own macro through a line `ZP_WRAP(" ++
            file ++ ", <C type>, " ++ name ++ ", (<parameters>), (<arguments>))` in src/testing/abi_macros.c");
    }
    const wrapped_in: []const u8 = @field(lists.macro_wrappers, name);
    if (!std.mem.eql(u8, wrapped_in, file)) {
        fail(what ++ " is wrapped in abi_macros.c as a macro of " ++ headerName(wrapped_in) ++ ", but `c." ++ file ++ "` declares it");
    }
    const V = @TypeOf(@field(F, name));
    sameWrapper(what, V, @TypeOf(@field(h, "zp_" ++ name)));
    if (@hasDecl(h, name) and !isUntranslated(name)) {
        const C = @TypeOf(@field(h, name));
        if (@typeInfo(C) == .@"fn" and !@typeInfo(C).@"fn".is_generic) sameFn(what, V, C, false, &.{});
    }
    tally.macros += 1;
}

/// An inline fn against its C wrapper: every parameter as `sameType`, and the
/// return too, except that a `bool` may stand for the `int` of a C comparison,
/// whose every value the run-time test then requires to be 0 or 1.
fn sameWrapper(comptime what: []const u8, comptime Ours: type, comptime Wrapper: type) void {
    const o = @typeInfo(Ours).@"fn";
    const w = @typeInfo(Wrapper).@"fn";
    const against = what ++ " (against its C wrapper)";
    if (o.param_types.len != w.param_types.len) {
        fail(against ++ " takes " ++ params(o.param_types.len) ++ " on the Zig side but " ++ num(w.param_types.len) ++ " in C");
    }
    for (o.param_types, w.param_types, 0..) |P, Q, i| sameType(against ++ " parameter " ++ num(i + 1), P.?, Q.?);
    const R = o.return_type.?;
    const S = w.return_type.?;
    if (R == bool and @typeInfo(S) == .int) return;
    sameType(against ++ " return", R, S);
}

/// The other way round: every wrapper of `abi_macros.c` whose header's file is
/// in `c.files` is an inline fn of that file. A wrapper for a header no file
/// binds yet waits for that file.
fn checkWrappers() void {
    for (@typeInfo(lists.macro_wrappers).@"struct".decl_names) |name| {
        const file: []const u8 = @field(lists.macro_wrappers, name);
        for (c.files) |F| {
            if (!std.mem.eql(u8, fileName(F), file)) continue;
            const ok = @hasDecl(F, name) and switch (@typeInfo(@TypeOf(@field(F, name)))) {
                .@"fn" => |f| f.attrs.@"callconv" == .@"inline",
                else => false,
            };
            if (!ok) fail("abi_macros.c wraps `" ++ name ++ "` of " ++ headerName(file) ++ ", but `c." ++ file ++ "` declares no pub inline fn of that name");
        }
    }
}

fn untranslatable(comptime name: []const u8, comptime tally: *Tally) void {
    tally.untranslated = tally.untranslated ++ .{name};
}

fn checkConstant(comptime what: []const u8, comptime name: []const u8, comptime value: anytype, comptime tally: *Tally) void {
    if (!@hasDecl(h, name)) fail(what ++ " has no C declaration named `" ++ name ++ "`");
    if (isUntranslated(name)) return untranslatable(name, tally);
    tally.constants += 1;
    const theirs = @field(h, name);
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

// ---------------------------------------------------------------------------
// The API's mirrors

/// API enums that stand for no one SDL type, each with the reason. Every
/// other enum of the API declares `Raw`.
const unpaired = .{
    .{ zplatform.@"error".Recoverable, "a subset of SDL_EventType, which error_test.zig checks value by value" },
};

/// The aegis scalars of the API, each with the raw type it crosses SDL as,
/// read from the raw function that takes or returns it.
const scalar_twins = .{
    .{ zplatform.timer.Ticks, ReturnOf(c.timer.SDL_GetTicksNS) },
    .{ zplatform.timer.TicksMs, ReturnOf(c.timer.SDL_GetTicks) },
    .{ zplatform.timer.Milliseconds, ParamOf(c.timer.SDL_Delay, 0) },
    .{ zplatform.timer.Nanoseconds, ParamOf(c.timer.SDL_DelayNS, 0) },
    .{ zplatform.time.Time, ReturnOf(c.time.SDL_TimeFromWindows) },
};

fn ReturnOf(comptime function: anytype) type {
    return @typeInfo(@TypeOf(function)).@"fn".return_type.?;
}

fn ParamOf(comptime function: anytype, comptime index: usize) type {
    return @typeInfo(@TypeOf(function)).@"fn".param_types[index].?;
}

const Mirrors = struct {
    enums: usize = 0,
    flags: usize = 0,
    ids: usize = 0,
    scalars: usize = 0,
    sdl_types: usize = 0,
    struct_mirrors: usize = 0,
    union_mirrors: usize = 0,
    unpaired: usize = 0,
    /// Raw types paired through `raw_also`.
    also: usize = 0,
};

fn upper(comptime text: []const u8) []const u8 {
    var out: [text.len]u8 = undefined;
    for (text, 0..) |byte, i| out[i] = std.ascii.toUpper(byte);
    const done = out;
    return &done;
}

fn sameSizeAlign(comptime what: []const u8, comptime Ours: type, comptime Raw: type) void {
    if (@sizeOf(Ours) != @sizeOf(Raw)) fail(what ++ " is " ++ num(@sizeOf(Ours)) ++ " bytes, its raw twin " ++ num(@sizeOf(Raw)));
    if (@alignOf(Ours) != @alignOf(Raw)) fail(what ++ " aligns to " ++ num(@alignOf(Ours)) ++ ", its raw twin to " ++ num(@alignOf(Raw)));
}

/// The value of the raw constant `name`, which must have type `Raw`.
fn rawConstant(comptime what: []const u8, comptime name: []const u8, comptime Raw: type) Raw {
    for (c.files) |File| {
        if (@hasDecl(File, name)) {
            const value = @field(File, name);
            if (@TypeOf(value) != Raw) fail(what ++ ": " ++ name ++ " is not a " ++ @typeName(Raw));
            return value;
        }
    }
    fail(what ++ ": the raw layer declares no " ++ name);
}

fn isOmitted(comptime T: type, comptime name: []const u8) bool {
    if (!@hasDecl(T, "raw_omitted")) return false;
    for (T.raw_omitted) |omitted| {
        if (std.mem.eql(u8, omitted, name)) return true;
    }
    return false;
}

/// Every raw constant of type `T.Raw` named with `T.raw_prefix` is one of
/// `names` or listed in `T.raw_omitted`, and every omitted name is such a
/// constant that `names` does not hold.
fn checkComplete(comptime what: []const u8, comptime T: type, comptime names: []const []const u8) void {
    const prefix = T.raw_prefix;
    for (c.files) |File| {
        for (@typeInfo(File).@"struct".decl_names) |decl| {
            if (!std.mem.startsWith(u8, decl, prefix)) continue;
            if (@TypeOf(@field(File, decl)) != T.Raw) continue;
            var named = false;
            for (names) |name| named = named or std.mem.eql(u8, prefix ++ upper(name), decl);
            if (!named and !isOmitted(T, decl)) fail(what ++ " has no value for " ++ decl ++ "; add one, or list it in `raw_omitted` with the reason");
        }
    }
    if (@hasDecl(T, "raw_omitted")) {
        for (T.raw_omitted) |omitted| {
            _ = rawConstant(what ++ ".raw_omitted", omitted, T.Raw);
            for (names) |name| {
                if (std.mem.eql(u8, prefix ++ upper(name), omitted)) fail(what ++ " both names and omits " ++ omitted);
            }
        }
    }
}

fn checkEnumMirror(comptime what: []const u8, comptime T: type, comptime tally: *Mirrors) void {
    if (@hasDecl(T, "aegis_scalar")) return checkScalar(what, T, tally);
    for (unpaired) |entry| {
        if (entry[0] == T) {
            if (@hasDecl(T, "Raw")) fail(what ++ " declares `Raw`; drop it from `unpaired`");
            tally.unpaired += 1;
            return;
        }
    }
    if (!@hasDecl(T, "Raw")) fail(what ++ " is an API enum: declare `Raw`, its raw twin, or list it in `unpaired` with the reason");
    const info = @typeInfo(T).@"enum";
    if (info.tag_type != T.Raw) fail(what ++ "'s tag type is " ++ @typeName(info.tag_type) ++ ", not its `Raw`, " ++ @typeName(T.Raw));
    sameSizeAlign(what, T, T.Raw);
    checkRawAlso(what, T, tally);
    if (info.field_names.len == 0) {
        if (info.mode != .nonexhaustive) fail(what ++ " has no values, so it is a typed ID, which is non-exhaustive");
        if (@hasDecl(T, "raw_prefix")) fail(what ++ " is a typed ID, whose values SDL does not name: drop `raw_prefix`");
        tally.ids += 1;
        return;
    }
    if (!@hasDecl(T, "raw_prefix")) fail(what ++ " names values: declare `raw_prefix`, the prefix of SDL's constants for them");
    for (info.field_names, info.field_values) |field, value| {
        const name = T.raw_prefix ++ upper(field);
        const constant = rawConstant(what ++ "." ++ field, name, T.Raw);
        if (constant != value) fail(what ++ "." ++ field ++ " is " ++ num(value) ++ ", but " ++ name ++ " is " ++ num(constant));
    }
    checkComplete(what, T, info.field_names);
    tally.enums += 1;
}

fn checkFlags(comptime what: []const u8, comptime T: type, comptime tally: *Mirrors) void {
    if (!@hasDecl(T, "Raw") or !@hasDecl(T, "raw_prefix")) fail(what ++ " is an API flag word: declare `Raw` and `raw_prefix`");
    const info = @typeInfo(T).@"struct";
    if (info.backing_integer.? != T.Raw) fail(what ++ "'s backing integer is not its `Raw`, " ++ @typeName(T.Raw));
    sameSizeAlign(what, T, T.Raw);
    checkRawAlso(what, T, tally);
    var flags: []const []const u8 = &.{};
    for (info.field_names, info.field_types) |field, Field| {
        if (Field == bool) {
            const name = T.raw_prefix ++ upper(field);
            const bit = rawConstant(what ++ "." ++ field, name, T.Raw);
            if (@popCount(bit) != 1) fail(what ++ "." ++ field ++ ": " ++ name ++ " is not a single bit");
            if (@bitOffsetOf(T, field) != @ctz(bit)) fail(what ++ "." ++ field ++ " is bit " ++ num(@bitOffsetOf(T, field)) ++ ", but " ++ name ++ " is bit " ++ num(@ctz(bit)));
            flags = flags ++ .{field};
        } else if (isFlagWord(Field)) {
            // A narrower flag word nested in this one (a haptic device's
            // effect kinds in its features): its constants are of its own
            // `Raw`, the same bits in the low part of this word, so it sits
            // at bit 0, and it is checked as a flag word of its own.
            if (@bitOffsetOf(T, field) != 0) fail(what ++ "." ++ field ++ " is a flag word nested at bit " ++ num(@bitOffsetOf(T, field)) ++ "; its constants' bits are this word's only at bit 0");
            checkFlags(what ++ "." ++ field, Field, tally);
        } else if (!std.mem.startsWith(u8, field, "reserved_")) {
            fail(what ++ "." ++ field ++ " is no flag: a flag is a bool, a nested flag word, or padding named reserved_<first bit>_<last bit>");
        }
    }
    // Every field has a default, and the defaults are all zero bits.
    const empty: T = .{};
    if (@backingInt(empty) != 0) fail(what ++ "'s defaults are not all zero bits");
    checkComplete(what, T, flags);
    tally.flags += 1;
}

/// Whether `T` is an API flag word: a packed struct that declares `Raw`.
fn isFlagWord(comptime T: type) bool {
    return switch (@typeInfo(T)) {
        .@"struct" => |info| info.layout == .@"packed" and @hasDecl(T, "Raw"),
        else => false,
    };
}

/// The further raw types a mirror lists in `raw_also`: each is an integer
/// that is `T.Raw` bit for bit on this target (the same size, alignment and
/// signedness), and none is `Raw` itself. A C type and SDL's fixed-width
/// alias of it are distinct Zig types (`c_ushort` and `u16`, `c_int` and
/// `i32`), so a mirror that crosses SDL as both names the second here, and
/// the check, compiled for each target, proves the two are one integer
/// there (`usb.VendorId`: SDL's `Uint16` and HIDAPI's `unsigned short`).
fn checkRawAlso(comptime what: []const u8, comptime T: type, comptime tally: *Mirrors) void {
    if (!@hasDecl(T, "raw_also")) return;
    if (T.raw_also.len == 0) fail(what ++ ".raw_also is empty; drop it");
    for (T.raw_also) |Also| {
        if (@TypeOf(Also) != type) fail(what ++ ".raw_also holds a value, not a type");
        if (Also == T.Raw) fail(what ++ ".raw_also repeats its `Raw`, " ++ @typeName(T.Raw));
        sameInteger(what ++ ".raw_also " ++ @typeName(Also), Also, T.Raw);
        tally.also += 1;
    }
}

/// `A` and `B` are integers of the same bits and signedness, and so of the
/// same size and alignment.
fn sameInteger(comptime what: []const u8, comptime A: type, comptime B: type) void {
    const a = switch (@typeInfo(A)) {
        .int => |info| info,
        else => fail(what ++ " is no integer"),
    };
    const b = switch (@typeInfo(B)) {
        .int => |info| info,
        else => fail(what ++ ": its `Raw`, " ++ @typeName(B) ++ ", is no integer"),
    };
    if (a.bits != b.bits) fail(what ++ " is " ++ num(a.bits) ++ " bits on this target, its `Raw`, " ++ @typeName(B) ++ ", " ++ num(b.bits));
    if (a.signedness != b.signedness) fail(what ++ " and its `Raw`, " ++ @typeName(B) ++ ", differ in signedness on this target");
    sameSizeAlign(what, A, B);
}

/// Whether the mirror `T` lists `Raw` in `raw_also`.
fn isRawAlso(comptime T: type, comptime Raw: type) bool {
    if (!@hasDecl(T, "raw_also")) return false;
    for (T.raw_also) |Also| {
        if (Also == Raw) return true;
    }
    return false;
}

fn checkScalar(comptime what: []const u8, comptime T: type, comptime tally: *Mirrors) void {
    for (scalar_twins) |twin| {
        if (twin[0] == T) {
            if (T.Representation != twin[1]) fail(what ++ " is a " ++ @typeName(T.Representation) ++ ", but SDL takes it as " ++ @typeName(twin[1]));
            sameSizeAlign(what, T, twin[1]);
            if (@typeInfo(T).@"enum".mode != .nonexhaustive) fail(what ++ " must hold every value of its raw twin");
            tally.scalars += 1;
            return;
        }
    }
    fail(what ++ " is an aegis scalar: list it in `scalar_twins` with the raw type it crosses SDL as");
}

/// An extern struct in the API is the raw layer's own, by the same name, or
/// a mirror of one that declares it as `Raw`.
fn checkSdlOwn(comptime what: []const u8, comptime T: type, comptime tally: *Mirrors) void {
    if (@hasDecl(T, "Raw")) return checkStructMirror(what, T, tally);
    const base = baseName(T);
    for (c.files) |File| {
        if (@hasDecl(File, base) and @TypeOf(@field(File, base)) == type and @field(File, base) == T) {
            tally.sdl_types += 1;
            return;
        }
    }
    fail(what ++ " is an extern struct, which the API takes from the raw layer, not its own");
}

/// An extern struct that mirrors its `Raw`, the raw layer's own struct:
/// the same size and alignment, and the same fields in the same order, by
/// name and offset, each of the raw field's type or a mirror whose `Raw` it
/// is (a typed ID, an enum, a flag word, a struct mirror).
fn checkStructMirror(comptime what: []const u8, comptime T: type, comptime tally: *Mirrors) void {
    const Raw = T.Raw;
    if (@TypeOf(Raw) != type or @typeInfo(Raw) != .@"struct" or @typeInfo(Raw).@"struct".layout != .@"extern")
        fail(what ++ ".Raw is not an extern struct");
    var own = false;
    for (c.files) |File| {
        const base = baseName(Raw);
        own = own or (@hasDecl(File, base) and @TypeOf(@field(File, base)) == type and @field(File, base) == Raw);
    }
    if (!own) fail(what ++ ".Raw is not a struct of the raw layer");
    sameSizeAlign(what, T, Raw);
    const ours = @typeInfo(T).@"struct";
    const theirs = @typeInfo(Raw).@"struct";
    if (ours.field_names.len != theirs.field_names.len)
        fail(what ++ " has " ++ num(ours.field_names.len) ++ " fields, its raw twin " ++ num(theirs.field_names.len));
    for (ours.field_names, ours.field_types, theirs.field_names, theirs.field_types) |name, Ours, raw_name, Theirs| {
        const field = what ++ "." ++ name;
        if (!std.mem.eql(u8, name, raw_name)) fail(field ++ " stands where its raw twin has " ++ raw_name ++ "; mirror the fields in C's order, by C's names");
        if (@offsetOf(T, name) != @offsetOf(Raw, raw_name)) fail(field ++ " is at offset " ++ num(@offsetOf(T, name)) ++ ", its raw twin's at " ++ num(@offsetOf(Raw, raw_name)));
        checkMirrorField(field, Ours, Theirs);
    }
    tally.struct_mirrors += 1;
}

/// A field of a struct or union mirror is of its raw twin's type, or one
/// that stands for it bit for bit:
///
/// - a mirror whose `Raw` it is (a typed ID, an enum, a flag word, a
///   struct mirror), or that lists it in `raw_also` (`sensor.SensorType`
///   for a gamepad sensor event's `Sint32`);
/// - an aegis scalar listed in `scalar_twins` with that raw type (an event's
///   `timestamp`, `timer.Ticks`, for SDL's `Uint64`);
/// - `*H` or `?*H` for SDL's `T *`, where `H` is the API's handle for the
///   opaque `T` (an opaque declaring `Raw = T`). `*H` is for a struct the
///   caller fills and SDL only reads (a cursor frame's surface), where SDL
///   refuses NULL. `T` is SDL's opaque type, or a struct SDL hands out
///   only by pointer (`SDL_Surface`).
fn checkMirrorField(comptime field: []const u8, comptime Ours: type, comptime Theirs: type) void {
    if (Ours == Theirs) return;
    const mirrored = switch (@typeInfo(Ours)) {
        .@"enum" => if (@hasDecl(Ours, "aegis_scalar")) scalarTwin(Ours, Theirs) else @hasDecl(Ours, "Raw") and (Ours.Raw == Theirs or isRawAlso(Ours, Theirs)),
        .@"struct" => @hasDecl(Ours, "Raw") and (Ours.Raw == Theirs or isRawAlso(Ours, Theirs)),
        .pointer, .optional => handleOf(Ours, Theirs),
        else => false,
    };
    if (!mirrored) fail(field ++ " is a " ++ @typeName(Ours) ++ ", which is neither its raw twin's " ++ @typeName(Theirs) ++ " nor a mirror of it");
    sameSizeAlign(field, Ours, Theirs);
}

/// Whether the aegis scalar `T` is listed in `scalar_twins` with `Raw`.
fn scalarTwin(comptime T: type, comptime Raw: type) bool {
    for (scalar_twins) |twin| {
        if (twin[0] == T) return twin[1] == Raw;
    }
    return false;
}

/// Whether `Ours` is `*H` or `?*H` for SDL's `?*T`, `H` an API handle
/// declaring `Raw = T` (opaque, or a struct SDL hands out by pointer).
fn handleOf(comptime Ours: type, comptime Theirs: type) bool {
    const theirs = switch (@typeInfo(Theirs)) {
        .optional => |o| switch (@typeInfo(o.child)) {
            .pointer => |p| p,
            else => return false,
        },
        else => return false,
    };
    const ours = switch (@typeInfo(Ours)) {
        .optional => |o| switch (@typeInfo(o.child)) {
            .pointer => |p| p,
            else => return false,
        },
        .pointer => |p| p,
        else => return false,
    };
    if (ours.size != .one or theirs.size != .one or ours.attrs.@"const" != theirs.attrs.@"const") return false;
    if (@typeInfo(ours.child) != .@"opaque") return false;
    return @hasDecl(ours.child, "Raw") and ours.child.Raw == theirs.child;
}

/// An extern union that mirrors its `Raw`, the raw layer's own union: the
/// same size and alignment, and the same fields in the same order, by
/// name, each of the raw field's type or a mirror of it, as a struct
/// mirror's fields are (`checkMirrorField`).
fn checkUnionMirror(comptime what: []const u8, comptime T: type, comptime tally: *Mirrors) void {
    if (!@hasDecl(T, "Raw")) fail(what ++ " is an extern union, which the API mirrors from the raw layer: declare `Raw`");
    const Raw = T.Raw;
    if (@TypeOf(Raw) != type or @typeInfo(Raw) != .@"union" or @typeInfo(Raw).@"union".layout != .@"extern")
        fail(what ++ ".Raw is not an extern union");
    var own = false;
    for (c.files) |File| {
        const base = baseName(Raw);
        own = own or (@hasDecl(File, base) and @TypeOf(@field(File, base)) == type and @field(File, base) == Raw);
    }
    if (!own) fail(what ++ ".Raw is not a union of the raw layer");
    sameSizeAlign(what, T, Raw);
    const ours = @typeInfo(T).@"union";
    const theirs = @typeInfo(Raw).@"union";
    if (ours.field_names.len != theirs.field_names.len)
        fail(what ++ " has " ++ num(ours.field_names.len) ++ " fields, its raw twin " ++ num(theirs.field_names.len));
    for (ours.field_names, ours.field_types, theirs.field_names, theirs.field_types) |name, Ours, raw_name, Theirs| {
        const field = what ++ "." ++ name;
        if (!std.mem.eql(u8, name, raw_name)) fail(field ++ " stands where its raw twin has " ++ raw_name ++ "; mirror the fields in C's order, by C's names");
        checkMirrorField(field, Ours, Theirs);
    }
    tally.union_mirrors += 1;
}

/// Walks every public type of the API reachable from `zplatform`, past the
/// raw layer, and checks each that stands for an SDL type.
fn checkMirrors() Mirrors {
    var tally: Mirrors = .{};
    var seen: []const type = &.{zplatform};
    var pending: []const struct { []const u8, type } = &.{.{ "zplatform", zplatform }};
    while (pending.len > 0) {
        const what, const Namespace = pending[0];
        pending = pending[1..];
        for (@typeInfo(Namespace).@"struct".decl_names) |name| {
            if (Namespace == zplatform and std.mem.eql(u8, name, "c")) continue;
            const value = @field(Namespace, name);
            if (@TypeOf(value) != type) continue;
            const T = value;
            var known = false;
            for (seen) |S| known = known or S == T;
            if (known) continue;
            seen = seen ++ .{T};
            const path = what ++ "." ++ name;
            switch (@typeInfo(T)) {
                .@"enum" => checkEnumMirror(path, T, &tally),
                .@"struct" => |info| switch (info.layout) {
                    .@"packed" => checkFlags(path, T, &tally),
                    .@"extern" => checkSdlOwn(path, T, &tally),
                    .auto => pending = pending ++ .{.{ path, T }},
                },
                .@"union" => |info| if (info.layout == .@"extern") checkUnionMirror(path, T, &tally),
                else => {},
            }
        }
    }
    return tally;
}

// ---------------------------------------------------------------------------
// The tests

test "abi: every declaration matches SDL's header" {
    comptime {
        @setEvalBranchQuota(quota);
        assertPinned();

        // The file list is complete: a namespace of `c` missing from `files`
        // would be a file nothing checks.
        const decls = @typeInfo(c).@"struct".decl_names;
        var listed = 0;
        for (decls) |name| {
            if (std.mem.eql(u8, name, "files")) continue;
            const F = @field(c, name);
            if (@TypeOf(F) != type) fail("`c." ++ name ++ "` is not a raw file");
            var found = false;
            for (c.files) |G| found = found or G == F;
            if (!found) fail("`c." ++ name ++ "` is missing from `c.files`, so nothing checks it");
            listed += 1;
        }
        if (listed != c.files.len) fail("`c.files` lists a file that `c` does not export");
        for (renamed_headers) |renamed| {
            var named = false;
            for (c.files) |F| named = named or std.mem.eql(u8, fileName(F), renamed.file);
            if (!named) fail("`renamed_headers` names `c." ++ renamed.file ++ "`, which `c.files` does not list; drop the entry here and in BINDING.md");
        }

        var tally: Tally = .{};
        for (c.files) |F| checkFile(F, &tally);
        checkWrappers();
    }
}

test "abi: every exported function is declared" {
    const missing = comptime blk: {
        @setEvalBranchQuota(quota);
        assertPinned();
        assertExempt();
        var names: []const []const u8 = &.{};
        for (exported) |name| {
            var found = false;
            for (c.files) |F| {
                if (@hasDecl(F, name) and @typeInfo(@TypeOf(@field(F, name))) == .@"fn") found = true;
            }
            if (!found) names = names ++ .{name};
        }
        break :blk names;
    };
    if (missing.len == 0) return;
    // Grouped by the header that declares each, with a count per header.
    const groups = comptime blk: {
        @setEvalBranchQuota(quota);
        var out: []const struct { []const u8, []const []const u8 } = &.{};
        var placed: []const []const u8 = &.{};
        for (@typeInfo(lists.header_functions).@"struct".decl_names) |header| {
            var names: []const []const u8 = &.{};
            for (@field(lists.header_functions, header)) |name| {
                for (missing) |m| if (std.mem.eql(u8, m, name)) {
                    names = names ++ .{name};
                };
            }
            if (names.len > 0) out = out ++ .{.{ header, names }};
            placed = placed ++ names;
        }
        var rest: []const []const u8 = &.{};
        for (missing) |m| {
            var found = false;
            for (placed) |p| found = found or std.mem.eql(u8, m, p);
            if (!found) rest = rest ++ .{m};
        }
        if (rest.len > 0) out = out ++ .{.{ "(no header)", rest }};
        break :blk out;
    };
    std.debug.print("{d} of the {d} functions SDL exports are not declared in zplatform.c:\n", .{ missing.len, exported.len });
    inline for (groups) |g| {
        std.debug.print("  {s}: {d}\n", .{ g[0], g[1].len });
        inline for (g[1]) |name| std.debug.print("    {s}\n", .{name});
    }
    return error.UndeclaredFunctions;
}

// ---------------------------------------------------------------------------
// Macros against C itself
//
// Every inline fn is called next to its C wrapper over the same arguments, and
// the two must return the same value (a float bit for bit), leave the same
// bytes behind in what their pointer parameters point to, and make the same
// calls to the SDL functions the shim stands in for. The arguments, for each
// parameter by its type:
//
// - an integer: 0, 1, 2 and the powers of two around a byte and a short with
//   their neighbours, the type's minimum and maximum and their neighbours, the
//   sign edge, 32 values from a seeded generator, and every integer constant
//   of the inline fn's own file (every SDL_PIXELFORMAT_* for a pixel-format
//   predicate);
// - a float: both zeros, ±1, ½, the type's epsilon, smallest normal, smallest
//   subnormal and maximum, both infinities, a NaN, and 16 seeded values;
// - a struct, by value or behind a pointer: 16 values built field by field
//   from small samples, each twice, so that two pointers can hold equal
//   values; a NULL pointer only where `probe_rules` says C tests for it;
// - a C string: "", "a", "zplatform", "%s %d %%" and "été";
// - an opaque, `void` or function pointer, which SDL never reads here: NULL
//   and one address.
//
// Every combination when there are at most `max_calls` of them; otherwise
// `max_calls` seeded draws and the diagonal, so that every sample is used.

const max_calls = 4096;
const seed = 0x5D1_0322;

const Range = struct { comptime_int, comptime_int };

/// Where the probes differ from the default for a name.
const Rule = struct {
    /// Per parameter, the integers to probe, inclusive: C's own expression is
    /// undefined outside them (a signed shift or product past `int`).
    ranges: []const ?Range = &.{},
    /// Whether NULL is part of the function's contract (C tests for it).
    null_ok: bool = false,
};

const probe_rules = struct {
    // `(type) << 24` and the other signed shifts overflow `int` past each
    // field's width: type, order and layout are 4 bits, bits and bytes 8.
    pub const SDL_DEFINE_PIXELFORMAT: Rule = .{ .ranges = &.{ .{ 0, 15 }, .{ 0, 15 }, .{ 0, 15 }, .{ 0, 255 }, .{ 0, 255 } } };
    // `major * 1000000 + minor * 1000 + patch` overflows `int` past these.
    pub const SDL_VERSIONNUM: Rule = .{ .ranges = &.{ .{ -2146, 2146 }, .{ -999, 999 }, .{ -999, 999 } } };
    // Through SDL_VERSIONNUM, as above.
    pub const SDL_VERSION_ATLEAST: Rule = .{ .ranges = &.{ .{ -2146, 2146 }, .{ -999, 999 }, .{ -999, 999 } } };
    // `1u << ((X)-1)` shifts by -1 at 0: SDL defines it for the buttons
    // SDL_BUTTON_LEFT (1) to SDL_BUTTON_X2 (5).
    pub const SDL_BUTTON_MASK: Rule = .{ .ranges = &.{.{ 1, 5 }} };
    // The rect helpers test their pointers for NULL in C, so NULL is a probe.
    pub const SDL_PointInRect: Rule = .{ .null_ok = true };
    pub const SDL_RectEmpty: Rule = .{ .null_ok = true };
    pub const SDL_RectsEqual: Rule = .{ .null_ok = true };
    pub const SDL_PointInRectFloat: Rule = .{ .null_ok = true };
    pub const SDL_RectEmptyFloat: Rule = .{ .null_ok = true };
    pub const SDL_RectsEqualEpsilon: Rule = .{ .null_ok = true };
    pub const SDL_RectsEqualFloat: Rule = .{ .null_ok = true };
};

fn ruleOf(comptime name: []const u8) Rule {
    return if (@hasDecl(probe_rules, name)) @field(probe_rules, name) else .{};
}

fn rangeOf(comptime rule: Rule, comptime i: usize) ?Range {
    return if (i < rule.ranges.len) rule.ranges[i] else null;
}

const Prng = std.Random.DefaultPrng;

fn intSamples(comptime T: type, comptime F: type, comptime range: ?Range, comptime salt: u64) []const T {
    comptime {
        @setEvalBranchQuota(quota);
        const min = std.math.minInt(T);
        const max = std.math.maxInt(T);
        const bits = @typeInfo(T).int.bits;
        var wanted: []const comptime_int = &.{
            0,       1,      2,       3,               7,                     8,    15,   16,
            31,      32,     33,      63,              64,                    127,  128,  255,
            256,     0xFFFF, 0x10000, -1,              -2,                    -128, -129, min,
            min + 1, max,    max - 1, 1 << (bits - 1), (1 << (bits - 1)) - 1,
        };
        if (range) |r| wanted = wanted ++ .{ r[0], r[0] + 1, @divTrunc(r[0] + r[1], 2), r[1] - 1, r[1] };
        // Every integer constant of the file.
        for (@typeInfo(F).@"struct".decl_names) |name| {
            const V = @TypeOf(@field(F, name));
            if (V == type or @typeInfo(V) == .@"fn") continue;
            if (@typeInfo(V) == .int or @typeInfo(V) == .comptime_int) wanted = wanted ++ .{@as(comptime_int, @field(F, name))};
        }
        const lo = if (range) |r| @max(r[0], min) else min;
        const hi = if (range) |r| @min(r[1], max) else max;
        var out: []const T = &.{};
        for (wanted) |v| if (v >= lo and v <= hi) {
            out = out ++ .{@as(T, v)};
        };
        var prng = Prng.init(seed ^ salt);
        for (0..32) |_| out = out ++ .{prng.random().intRangeAtMost(T, lo, hi)};
        return out;
    }
}

fn floatSamples(comptime T: type) []const T {
    comptime {
        @setEvalBranchQuota(quota);
        var out: []const T = &.{
            0.0,                   -0.0,                  1.0,                  -1.0,                     0.5,
            std.math.floatEps(T),  -std.math.floatEps(T), std.math.floatMin(T), std.math.floatTrueMin(T), std.math.floatMax(T),
            -std.math.floatMax(T), std.math.inf(T),       -std.math.inf(T),     std.math.nan(T),
        };
        var prng = Prng.init(seed);
        for (0..16) |_| out = out ++ .{(prng.random().float(T) - 0.5) * 2000.0};
        return out;
    }
}

/// Small field values: C's sums of two of them stay defined.
fn fieldSamples(comptime T: type) []const T {
    return switch (@typeInfo(T)) {
        .int => |i| if (i.signedness == .signed)
            &[_]T{ 0, 1, -1, 2, -2, 3, 5, 10, -10, 100, -100, 1000, 32767, -32768 }
        else
            &[_]T{ 0, 1, 2, 3, 4, 8, 0x10, 0x8010, 0x9120, 0xFFFF, std.math.maxInt(T) },
        .float => &[_]T{ 0.0, -0.0, 1.0, -1.0, 0.5, 2.25, 100.0, -100.5, 1e-7, std.math.inf(T), -std.math.inf(T), std.math.nan(T) },
        .bool => &[_]T{ false, true },
        else => &[_]T{},
    };
}

fn StructPool(comptime T: type) type {
    return struct {
        const items: []const T = blk: {
            @setEvalBranchQuota(quota);
            const info = @typeInfo(T).@"struct";
            var out: []const T = &.{};
            for (0..16) |j| {
                var v: T = std.mem.zeroes(T);
                for (info.field_names, info.field_types, 0..) |fname, FT, i| {
                    const s = fieldSamples(FT);
                    if (s.len > 0) @field(v, fname) = s[(j * 7 + i * 5) % s.len];
                }
                out = out ++ .{ v, v };
            }
            break :blk out;
        };
    };
}

fn valueSamples(comptime T: type, comptime F: type, comptime range: ?Range, comptime salt: u64) []const T {
    return switch (@typeInfo(T)) {
        .bool => &[_]bool{ false, true },
        .int => intSamples(T, F, range, salt),
        .float => floatSamples(T),
        .@"struct" => StructPool(T).items,
        else => @compileError("zplatform ABI: the macro probes have no samples for `" ++ @typeName(T) ++ "`"),
    };
}

fn StringPool(comptime C: type) type {
    return struct {
        const texts = [_][]const u21{ &.{}, &.{'a'}, &.{ 'z', 'p', 'l', 'a', 't', 'f', 'o', 'r', 'm' }, &.{ '%', 's', ' ', '%', 'd', ' ', '%', '%' }, &.{ 0xE9, 't', 0xE9 } };
        const items = blk: {
            var out: [texts.len][:0]const C = undefined;
            for (texts, 0..) |t, i| {
                var units: []const C = &.{};
                for (t) |cp| {
                    if (C == u8) {
                        var buf: [4]u8 = undefined;
                        const n = std.unicode.utf8Encode(cp, &buf) catch unreachable;
                        units = units ++ buf[0..n];
                    } else units = units ++ .{@as(C, cp)};
                }
                const z = units ++ .{0};
                out[i] = z[0..units.len :0];
            }
            break :blk out;
        };
    };
}

/// How a parameter is probed: by value, or as a pointer to shared constant
/// samples, or as a pointer to a copy of its own for each side (mutable).
const Kind = enum { value, shared, own };

fn kindOf(comptime P: type) Kind {
    const p = pointerOf(P) orelse return .value;
    if (p.child == anyopaque or @typeInfo(p.child) == .@"opaque" or @typeInfo(p.child) == .@"fn") return .shared;
    return if (p.is_const) .shared else .own;
}

/// The samples of parameter `i` of `name`: for `.value` and `.shared` the
/// arguments themselves, for `.own` the values the pointee starts from.
fn paramSamples(comptime P: type, comptime F: type, comptime name: []const u8, comptime i: usize) []const SampleOf(P) {
    const rule = ruleOf(name);
    const range = rangeOf(rule, i);
    const salt = i + 1;
    const p = pointerOf(P) orelse return valueSamples(P, F, range, salt);
    const T = p.child;
    if (T == anyopaque or @typeInfo(T) == .@"opaque" or @typeInfo(T) == .@"fn") {
        return &[_]P{ null, @ptrFromInt(0x10000) };
    }
    const info = @typeInfo(@typeInfo(P).optional.child).pointer;
    if (info.size == .many and info.sentinel() != null) {
        const pool = StringPool(T).items;
        var out: []const P = if (rule.null_ok) &.{null} else &.{};
        for (&pool) |*s| out = out ++ .{@as(P, s.ptr)};
        return out;
    }
    if (!p.is_const) return valueSamples(T, F, range, salt);
    const pool = valueSamples(T, F, range, salt);
    var out: []const P = if (rule.null_ok) &.{null} else &.{};
    for (pool) |*v| out = out ++ .{@as(P, v)};
    return out;
}

fn SampleOf(comptime P: type) type {
    return if (kindOf(P) == .own) pointerOf(P).?.child else P;
}

fn paramTypes(comptime V: type) []const type {
    var out: []const type = &.{};
    for (@typeInfo(V).@"fn".param_types) |P| out = out ++ .{P.?};
    return out;
}

/// The wrapper `zp_<name>` as an extern of the Zig side's own parameter types,
/// which `sameWrapper` proved the same as C's, and C's return type.
fn wrapperOf(comptime V: type, comptime name: []const u8) *const WrapperFn(V, name) {
    return @extern(*const WrapperFn(V, name), .{ .name = "zp_" ++ name });
}

fn WrapperFn(comptime V: type, comptime name: []const u8) type {
    const Ps = paramTypes(V);
    const attrs: [Ps.len]std.lang.Type.Fn.ParamAttributes = @splat(.{});
    const R = @typeInfo(@TypeOf(@field(h, "zp_" ++ name))).@"fn".return_type.?;
    return @Fn(Ps, &attrs, R, .{ .@"callconv" = .c });
}

fn inlineFns(comptime F: type) []const []const u8 {
    @setEvalBranchQuota(quota);
    var out: []const []const u8 = &.{};
    for (@typeInfo(F).@"struct".decl_names) |name| {
        const V = @TypeOf(@field(F, name));
        if (@typeInfo(V) == .@"fn" and @typeInfo(V).@"fn".attrs.@"callconv" == .@"inline") out = out ++ .{name};
    }
    return out;
}

/// Whether two results are the same, C's `int` comparison standing for a bool.
fn sameResult(ours: anytype, theirs: anytype) bool {
    const O = @TypeOf(ours);
    const T = @TypeOf(theirs);
    if (O == void) return true;
    if (O == bool and T != bool) return (theirs == 0 or theirs == 1) and @intFromBool(ours) == theirs;
    return switch (@typeInfo(O)) {
        .bool, .int => ours == theirs,
        .float => @as(@Int(.unsigned, @bitSizeOf(O)), @bitCast(ours)) == @as(@Int(.unsigned, @bitSizeOf(T)), @bitCast(theirs)),
        .optional, .pointer => address(ours) == address(theirs),
        else => @compileError("zplatform ABI: the macro probes cannot compare a `" ++ @typeName(O) ++ "`"),
    };
}

fn address(p: anytype) usize {
    return switch (@typeInfo(@TypeOf(p))) {
        .optional => if (p) |q| @intFromPtr(q) else 0,
        else => @intFromPtr(p),
    };
}

extern fn zp_log_reset() void;
extern fn zp_log_text() [*:0]const u8;

/// One inline fn against its wrapper over every probe. Returns the number of
/// calls whose two sides differ, and prints the first few.
fn compareMacro(comptime F: type, comptime name: []const u8) usize {
    const ours_fn = @field(F, name);
    const V = @TypeOf(ours_fn);
    const theirs_fn = wrapperOf(V, name);
    const Ps = comptime paramTypes(V);
    const n = Ps.len;

    // The sample lists, one per parameter, and their lengths.
    const Lists = comptime blk: {
        var types: [n]type = undefined;
        for (Ps, 0..) |P, i| types[i] = []const SampleOf(P);
        break :blk @Tuple(&types);
    };
    const lists_: Lists = comptime blk: {
        var l: Lists = undefined;
        for (Ps, 0..) |P, i| l[i] = paramSamples(P, F, name, i);
        break :blk l;
    };
    const lens = comptime blk: {
        var l: [n]usize = undefined;
        for (0..n) |i| l[i] = lists_[i].len;
        break :blk l;
    };
    const total = comptime blk: {
        var t: usize = 1;
        for (lens) |len| t = std.math.mul(usize, t, len) catch std.math.maxInt(usize);
        break :blk t;
    };
    const exhaustive = total <= max_calls;
    var longest: usize = 0;
    for (lens) |len| longest = @max(longest, len);
    const calls: usize = if (exhaustive) total else max_calls + longest;

    var prng = Prng.init(seed ^ std.hash.Wyhash.hash(0, name));
    var mismatches: usize = 0;
    var log_ours: [4096]u8 = undefined;
    for (0..calls) |call| {
        // Which sample each parameter takes.
        var pick: [n]usize = undefined;
        if (exhaustive) {
            var rest = call;
            inline for (0..n) |i| {
                pick[i] = rest % lens[i];
                rest /= lens[i];
            }
        } else if (call < max_calls) {
            inline for (0..n) |i| pick[i] = prng.random().uintLessThan(usize, lens[i]);
        } else {
            inline for (0..n) |i| pick[i] = (call - max_calls) % lens[i];
        }

        var own_ours: Owned(Ps) = undefined;
        var own_theirs: Owned(Ps) = undefined;
        var args_ours: @Tuple(Ps) = undefined;
        var args_theirs: @Tuple(Ps) = undefined;
        _ = .{ &pick, &own_ours, &own_theirs, &args_ours, &args_theirs };
        inline for (Ps, 0..) |P, i| {
            const sample = lists_[i][pick[i]];
            if (comptime kindOf(P) == .own) {
                own_ours[i] = sample;
                own_theirs[i] = sample;
                args_ours[i] = &own_ours[i];
                args_theirs[i] = &own_theirs[i];
            } else {
                args_ours[i] = sample;
                args_theirs[i] = sample;
            }
        }

        zp_log_reset();
        const ours = @call(.auto, ours_fn, args_ours);
        const ours_log = std.mem.span(zp_log_text());
        @memcpy(log_ours[0..ours_log.len], ours_log);
        zp_log_reset();
        const theirs = @call(.auto, theirs_fn, args_theirs);
        const theirs_log = std.mem.span(zp_log_text());

        var same = sameResult(ours, theirs) and std.mem.eql(u8, log_ours[0..ours_log.len], theirs_log);
        inline for (Ps, 0..) |P, i| {
            if (comptime kindOf(P) == .own) same = same and std.mem.eql(u8, std.mem.asBytes(&own_ours[i]), std.mem.asBytes(&own_theirs[i]));
        }
        if (!same) {
            mismatches += 1;
            if (mismatches <= 3) {
                std.debug.print("zplatform ABI: `c.{s}.{s}` of {any} is {any} on the Zig side but {any} in C\n", .{ fileName(F), name, args_ours, ours, theirs });
                inline for (Ps, 0..) |P, i| {
                    if (comptime kindOf(P) == .own) std.debug.print("  parameter {d} points to {any} on the Zig side but {any} in C\n", .{ i + 1, own_ours[i], own_theirs[i] });
                }
                if (!std.mem.eql(u8, log_ours[0..ours_log.len], theirs_log)) {
                    std.debug.print("  calls on the Zig side:\n{s}  calls in C:\n{s}", .{ log_ours[0..ours_log.len], theirs_log });
                }
            }
        }
    }
    if (mismatches > 3) std.debug.print("zplatform ABI: `c.{s}.{s}`: {d} more calls differ\n", .{ fileName(F), name, mismatches - 3 });
    return mismatches;
}

/// For each parameter, the pointee a side owns when the parameter is `.own`.
fn Owned(comptime Ps: []const type) type {
    var types: [Ps.len]type = undefined;
    for (Ps, 0..) |P, i| types[i] = if (kindOf(P) == .own) pointerOf(P).?.child else void;
    return @Tuple(&types);
}

test "abi: every inline fn computes what C does" {
    comptime assertPinned();
    var mismatches: usize = 0;
    var compared: usize = 0;
    inline for (c.files) |F| {
        inline for (comptime inlineFns(F)) |name| {
            mismatches += compareMacro(F, name);
            compared += 1;
        }
    }
    if (mismatches > 0) {
        std.debug.print("zplatform ABI: {d} calls of the {d} inline fns differ from C's own macros\n", .{ mismatches, compared });
        return error.MacroMismatch;
    }
}

test "abi: every API type that stands for an SDL type matches its raw twin" {
    const tally = comptime blk: {
        @setEvalBranchQuota(quota);
        break :blk checkMirrors();
    };
    // The walk reached the API: each kind it checks is there.
    try std.testing.expect(tally.enums > 0 and tally.flags > 0 and tally.ids > 0 and tally.scalars == scalar_twins.len and tally.sdl_types > 0 and tally.struct_mirrors > 0 and tally.union_mirrors > 0 and tally.also > 0);
    try std.testing.expectEqual(@as(usize, unpaired.len), tally.unpaired);
}

/// The family's targets (build.zig's `family_targets`, docs/design.md §2),
/// as triples.
const family_targets = [_]struct { std.Target.Cpu.Arch, std.Target.Os.Tag, std.Target.Abi }{
    .{ .x86_64, .linux, .gnu },
    .{ .aarch64, .linux, .gnu },
    .{ .aarch64, .macos, .none },
    .{ .x86_64, .macos, .none },
    .{ .x86_64, .windows, .gnu },
    .{ .aarch64, .windows, .gnu },
    .{ .x86_64, .windows, .msvc },
};

test "abi: the C integers a raw_also pairs are their fixed-width twins on every family target" {
    // The mirror check proves each `raw_also` pairing on the target it is
    // compiled for, and the check is compiled only for the targets this
    // host builds (no msvc but on Windows). Zig's own C type sizes, read
    // here for every family target, cover the rest: `unsigned short` is
    // 16 bits (`usb.VendorId`, `usb.ProductId`) and `int` 32
    // (`sensor.SensorType`) on each.
    comptime {
        for (family_targets) |triple| {
            const arch, const tag, const abi = triple;
            const os: std.Target.Os = .{ .tag = tag, .version_range = .{ .none = {} } };
            const target: std.Target = .{ .cpu = .baseline(arch, os), .os = os, .abi = abi, .ofmt = .elf, .dynamic_linker = .none };
            const name = @tagName(arch) ++ "-" ++ @tagName(tag) ++ "-" ++ @tagName(abi);
            if (target.cTypeBitSize(.ushort) != 16) fail("unsigned short is not 16 bits on " ++ name);
            if (target.cTypeBitSize(.int) != 32) fail("int is not 32 bits on " ++ name);
        }
    }
}
