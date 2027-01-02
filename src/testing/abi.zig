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
//! - `inline fn` macros: the signature, against the macro's C wrapper and
//!   C's twin where it has one. What they compute is the other half's to
//!   prove (`abi_macros_test.zig`).
//!
//! All of it is decided while this file compiles, so it is built as an object
//! no file is asked of (`build/abi.zig`): nothing is linked, since a link
//! would have to find every function SDL exports, and nothing runs.
//!
//! The walk also proves the file list complete, and each file complete
//! against its header: every function SDL exports from `SDL_<file>.h` is
//! declared in `c/<file>.zig`, and nothing else is. The one file named
//! otherwise is `c/sdl_main.zig`, for `SDL_main.h` (`renamed_headers`). A second block proves
//! that every function SDL exports (`SDL_dynapi.sym`) is declared somewhere.
//!
//! Against another SDL than the pinned one (`checkAbi` in build.zig) its version
//! and the functions only it has are no difference: SDL 3 adds functions and
//! keeps what it had.
//!
//! What the target's headers hide (Android, iOS, GDK) has no twin here: a
//! function is checked for presence in the export list, a constant for being
//! theirs, and `abi_platform.zig` compares both with the header as each of
//! those systems reads it. A twin translate-c could not render (a
//! `@compileError` in its output) cannot be touched, so it too is checked for
//! presence only. Which names those are, and which functions each header
//! exports, `abi_lists.zig` reads from the text at build time (`sdl_lists`).
//!
//! What it does not catch: translate-c renders a C pointer as `[*c]T`, so
//! single-versus-many, the sentinel, and a pointee's signedness are the Zig
//! side's word alone; and type info carries no parameter names.
//!
//! A third block walks the API layer and proves that each of its types that
//! stands for an SDL type matches its raw twin (BINDING.md, "API mirrors"):
//! an enum each value, a flag word each bit, a typed ID its integer, an
//! aegis scalar the integer it crosses SDL as, all by size and alignment
//! too; an extern struct must be the raw layer's own, or mirror it field
//! for field.

const std = @import("std");
const zplatform = @import("zplatform");
const c = zplatform.c;
const h = @import("sdl_h");
const lists = @import("sdl_lists");
const compare = @import("abi_compare.zig");
const shape = @import("abi_shape.zig");

const assertPinned = shape.assertPinned;
const fail = shape.fail;
const fileName = shape.fileName;
const num = shape.num;
const quota = shape.quota;
const baseName = compare.baseName;
const params = compare.params;
const sameConstant = compare.sameConstant;
const sameFn = compare.sameFn;
const sameLayout = compare.sameLayout;
const sameType = compare.sameType;
const vaListParams = compare.vaListParams;

// ---------------------------------------------------------------------------
// Names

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
        } else if (lists.pinned or F != c.version) {
            checkConstant(what, name, @field(F, name), tally);
        }
    }
    if (!lists.pinned) return;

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
        // Hidden on this target (Android, iOS, GDK): exported, so present,
        // and compared where the header shows it, by `abi_platform.zig`.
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
    if (!@hasDecl(h, name)) {
        // Hidden on this target (Android's storage bits): compared where the
        // header shows it, by `abi_platform.zig`.
        if (isPlatformConstant(name)) {
            tally.hidden += 1;
            return;
        }
        fail(what ++ " has no C declaration named `" ++ name ++ "`");
    }
    if (isUntranslated(name)) return untranslatable(name, tally);
    tally.constants += 1;
    sameConstant(what, value, @field(h, name));
}

/// Whether SDL's headers define the constant `name` only for Android, iOS or
/// the GDK.
fn isPlatformConstant(comptime name: []const u8) bool {
    for (@typeInfo(lists.platform_only).@"struct".decl_names) |platform| {
        for (@field(lists.platform_only, platform).constants) |constant| if (std.mem.eql(u8, constant, name)) return true;
    }
    return false;
}

// ---------------------------------------------------------------------------
// The API's mirrors

/// API enums that stand for no one SDL type, each with the reason. Every
/// other enum of the API declares `Raw`.
const unpaired = .{
    .{ zplatform.errors.Recoverable, "a subset of SDL_EventType, which error_test.zig checks value by value" },
    .{ zplatform.iostream.Mode, "SDL takes the mode as fopen's string and names no constant for it; iostream_test.zig opens a file in each" },
    .{ zplatform.system.LinuxScheduling, "the two things SDL_SetLinuxThreadPriorityAndPolicy does with a scheduling policy, for which SDL has no constant; system_test.zig sets a thread by nice value" },
    .{ zplatform.system.android.ExternalStorage, "the three states SDL_GetAndroidExternalStorageState makes of its two bits, which the wrapper reads by SDL's constants" },
    .{ zplatform.system.android.ToastDuration, "Android's Toast.LENGTH_SHORT and LENGTH_LONG, which SDL passes on and names no constant for" },
};

/// The aegis scalars of the API, each with the raw type it crosses SDL as,
/// read from the raw function that takes or returns it.
const scalar_twins = .{
    .{ zplatform.timer.Ticks, ReturnOf(c.timer.SDL_GetTicksNS) },
    .{ zplatform.timer.Milliseconds, ParamOf(c.timer.SDL_Delay, 0) },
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
    return comptime blk: {
        var out: [text.len]u8 = undefined;
        for (text, 0..) |byte, i| out[i] = std.ascii.toUpper(byte);
        const done = out;
        break :blk &done;
    };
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

/// The name of the raw constant for value `field`: `prefix` and the field
/// in upper case, or, where SDL keeps a lower-case letter in a constant's
/// name (`SDL_GPU_TEXTUREFORMAT_ASTC_4x4_UNORM`), the constant whose name
/// is that ignoring case.
fn rawName(comptime what: []const u8, comptime prefix: []const u8, comptime field: []const u8) []const u8 {
    const name = prefix ++ upper(field);
    for (c.files) |File| {
        if (@hasDecl(File, name)) return name;
    }
    for (c.files) |File| {
        for (@typeInfo(File).@"struct".decl_names) |decl| {
            if (std.ascii.eqlIgnoreCase(decl, name)) return decl;
        }
    }
    fail(what ++ ": the raw layer declares no " ++ name ++ ", in any case");
}

fn isOmitted(comptime T: type, comptime name: []const u8) bool {
    if (!@hasDecl(T, "raw_omitted")) return false;
    for (T.raw_omitted) |omitted| {
        if (std.mem.eql(u8, omitted, name)) return true;
    }
    return false;
}

/// The prefixes of SDL's enumerators that begin with another enum's prefix, of
/// another integer type on every ABI but msvc, where both enums are `int`.
const longer_prefixes = [_][]const u8{"SDL_GAMEPAD_BUTTON_LABEL_"};

/// Whether `name` is of an enum whose prefix only begins with `prefix`.
fn isOfLongerPrefix(comptime name: []const u8, comptime prefix: []const u8) bool {
    for (longer_prefixes) |longer| {
        if (longer.len > prefix.len and std.mem.startsWith(u8, name, longer)) return true;
    }
    return false;
}

/// `name` is a raw constant of `Raw`, or of the other sign: one that C writes as
/// an unsigned literal has the type of an enum on every ABI but msvc.
fn checkOmitted(comptime what: []const u8, comptime name: []const u8, comptime Raw: type) void {
    for (c.files) |File| {
        if (!@hasDecl(File, name)) continue;
        const Constant = @TypeOf(@field(File, name));
        if (@typeInfo(Constant) != .int or @sizeOf(Constant) != @sizeOf(Raw)) fail(what ++ ": " ++ name ++ " is not a " ++ @typeName(Raw));
        return;
    }
    fail(what ++ ": the raw layer declares no " ++ name);
}

/// Every raw constant of type `T.Raw` named with `T.raw_prefix` is one of
/// `names` or listed in `T.raw_omitted`, and every omitted name is such a
/// constant that `names` does not hold.
fn checkComplete(comptime what: []const u8, comptime T: type, comptime names: []const []const u8) void {
    const prefix = T.raw_prefix;
    for (c.files) |File| {
        for (@typeInfo(File).@"struct".decl_names) |decl| {
            if (!std.mem.startsWith(u8, decl, prefix)) continue;
            if (@TypeOf(@field(File, decl)) != T.Raw or isOfLongerPrefix(decl, prefix)) continue;
            var named = false;
            for (names) |name| named = named or std.ascii.eqlIgnoreCase(prefix ++ name, decl);
            if (!named and !isOmitted(T, decl)) fail(what ++ " has no value for " ++ decl ++ "; add one, or list it in `raw_omitted` with the reason");
        }
    }
    if (@hasDecl(T, "raw_omitted")) {
        for (T.raw_omitted) |omitted| {
            checkOmitted(what ++ ".raw_omitted", omitted, T.Raw);
            for (names) |name| {
                if (std.ascii.eqlIgnoreCase(prefix ++ name, omitted)) fail(what ++ " both names and omits " ++ omitted);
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
        const name = rawName(what ++ "." ++ field, T.raw_prefix, field);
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
///   struct mirror), or that lists it in `raw_also` (`sensor.Type`
///   for a gamepad sensor event's `Sint32`);
/// - an aegis scalar listed in `scalar_twins` with that raw type (an event's
///   `timestamp`, `timer.Ticks`, for SDL's `Uint64`);
/// - `*H` or `?*H` for SDL's `T *`, where `H` is the API's handle for the
///   opaque `T` (an opaque declaring `Raw = T`). `*H` is for a struct the
///   caller fills and SDL only reads (a cursor frame's surface), where SDL
///   refuses NULL. `T` is SDL's opaque type, or a struct SDL hands out
///   only by pointer (`SDL_Surface`);
/// - `?[*]const M` for SDL's `?[*]const T`, where `M` is a struct mirror of
///   `T`: a list the struct points at, beside its count.
fn checkMirrorField(comptime field: []const u8, comptime Ours: type, comptime Theirs: type) void {
    if (Ours == Theirs) return;
    const mirrored = switch (@typeInfo(Ours)) {
        .@"enum" => if (@hasDecl(Ours, "aegis_scalar")) scalarTwin(Ours, Theirs) else @hasDecl(Ours, "Raw") and (Ours.Raw == Theirs or isRawAlso(Ours, Theirs)),
        .@"struct" => @hasDecl(Ours, "Raw") and (Ours.Raw == Theirs or isRawAlso(Ours, Theirs)),
        .pointer, .optional => handleOf(Ours, Theirs) or arrayOf(Ours, Theirs),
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

/// Whether `Ours` is `?[*]const M` for SDL's `?[*]const T`, `M` a struct
/// mirror declaring `Raw = T`: a list in a struct, as a pipeline's vertex
/// buffer descriptions, which SDL reads `count` of.
fn arrayOf(comptime Ours: type, comptime Theirs: type) bool {
    const ours = manyPointer(Ours) orelse return false;
    const theirs = manyPointer(Theirs) orelse return false;
    if (ours.attrs.@"const" != theirs.attrs.@"const" or ours.sentinel_ptr != null or theirs.sentinel_ptr != null) return false;
    if (@typeInfo(ours.child) != .@"struct" or @typeInfo(ours.child).@"struct".layout != .@"extern") return false;
    return @hasDecl(ours.child, "Raw") and ours.child.Raw == theirs.child;
}

/// The pointer type of `?[*]T`, or null for any other type.
fn manyPointer(comptime T: type) ?std.lang.Type.Pointer {
    return switch (@typeInfo(T)) {
        .optional => |o| switch (@typeInfo(o.child)) {
            .pointer => |p| if (p.size == .many) p else null,
            else => null,
        },
        else => null,
    };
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

// Every declaration matches SDL's header.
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

// Every exported function is declared: SDL's own export list, name by name.
comptime {
    @setEvalBranchQuota(quota);
    assertPinned();
    assertExempt();
    var missing: []const []const u8 = &.{};
    for (exported) |name| {
        var found = false;
        for (c.files) |F| {
            if (@hasDecl(F, name) and @typeInfo(@TypeOf(@field(F, name))) == .@"fn") found = true;
        }
        if (!found) missing = missing ++ .{name};
    }
    if (lists.pinned and missing.len > 0) {
        var text: []const u8 = num(missing.len) ++ " of the " ++ num(exported.len) ++ " functions SDL exports are not declared in zplatform.c:";
        for (missing) |name| text = text ++ " " ++ name ++ " (" ++ declaredIn(name) ++ ")";
        fail(text);
    }
}

/// The header that declares `name`, for the message above.
fn declaredIn(comptime name: []const u8) []const u8 {
    for (@typeInfo(lists.header_functions).@"struct".decl_names) |header| {
        for (@field(lists.header_functions, header)) |declared| if (std.mem.eql(u8, declared, name)) return header;
    }
    return "no header";
}

// Every API type that stands for an SDL type matches its raw twin.
comptime {
    @setEvalBranchQuota(quota);
    const tally = checkMirrors();
    // The walk reached the API: each kind it checks is there.
    if (tally.enums == 0 or tally.flags == 0 or tally.ids == 0 or tally.sdl_types == 0 or tally.struct_mirrors == 0 or tally.union_mirrors == 0 or tally.also == 0) {
        fail("the walk over the API found no type of a kind it checks (enum, flag word, typed ID, SDL's own type, struct or union mirror, raw_also)");
    }
    if (tally.scalars != scalar_twins.len) fail("the walk over the API reached " ++ num(tally.scalars) ++ " of the " ++ num(scalar_twins.len) ++ " aegis scalars");
    if (tally.unpaired != unpaired.len) fail("the walk over the API reached " ++ num(tally.unpaired) ++ " of the " ++ num(unpaired.len) ++ " types `unpaired` names");
}

/// The package's targets (build.zig's `package_targets`, docs/design.md §2),
/// as triples.
const package_targets = [_]struct { std.Target.Cpu.Arch, std.Target.Os.Tag, std.Target.Abi }{
    .{ .x86_64, .linux, .gnu },
    .{ .aarch64, .linux, .gnu },
    .{ .aarch64, .macos, .none },
    .{ .x86_64, .macos, .none },
    .{ .aarch64, .ios, .none },
    .{ .aarch64, .ios, .simulator },
    .{ .aarch64, .linux, .android },
    .{ .x86_64, .linux, .android },
    .{ .x86_64, .windows, .gnu },
    .{ .aarch64, .windows, .gnu },
    .{ .x86_64, .windows, .msvc },
};

// The C integers a raw_also pairs are their fixed-width twins on every such
// target.
comptime {
    // The mirror check proves each `raw_also` pairing on the target it is
    // compiled for, and the check is compiled only for the targets this
    // host builds (no msvc but on Windows, no iOS but on a Mac). Zig's own C
    // type sizes, read here for every target, cover the rest: `unsigned
    // short` is 16 bits (`usb.VendorId`, `usb.ProductId`) and `int` 32
    // (`sensor.Type`) on each.
    for (package_targets) |triple| {
        const arch, const tag, const abi = triple;
        const os: std.Target.Os = .{ .tag = tag, .version_range = .{ .none = {} } };
        const target: std.Target = .{ .cpu = .baseline(arch, os), .os = os, .abi = abi, .ofmt = .elf, .dynamic_linker = .none };
        const name = @tagName(arch) ++ "-" ++ @tagName(tag) ++ "-" ++ @tagName(abi);
        if (target.cTypeBitSize(.ushort) != 16) fail("unsigned short is not 16 bits on " ++ name);
        if (target.cTypeBitSize(.int) != 32) fail("int is not 32 bits on " ++ name);
    }
}
