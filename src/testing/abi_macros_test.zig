//! The ABI check's macro half: every `inline fn` of `zplatform.c` against
//! SDL's own macro, compiled by C in the shim `abi_macros.c`. The
//! declarations are `abi.zig`'s to check, at compile time; this half runs.
//!
//! Every inline fn is called next to its C wrapper over the same arguments, and
//! the two must return the same value (a float bit for bit), leave the same
//! bytes behind in what their pointer parameters point to, and make the same
//! calls to the SDL functions the shim stands in for. The arguments, for each
//! parameter by its type:
//!
//! - an integer: 0, 1, 2 and the powers of two around a byte and a short with
//!   their neighbours, the type's minimum and maximum and their neighbours, the
//!   sign edge, 32 values from a seeded generator, and every integer constant
//!   of the inline fn's own file (every SDL_PIXELFORMAT_* for a pixel-format
//!   predicate);
//! - a float: both zeros, ±1, ½, the type's epsilon, smallest normal, smallest
//!   subnormal and maximum, both infinities, a NaN, and 16 seeded values;
//! - a struct, by value or behind a pointer: 16 values built field by field
//!   from small samples, each twice, so that two pointers can hold equal
//!   values; a NULL pointer only where `probe_rules` says C tests for it;
//! - a C string: "", "a", "zplatform", "%s %d %%" and "été";
//! - an opaque, `void` or function pointer, which SDL never reads here: NULL
//!   and one address.
//!
//! Every combination when there are at most `max_calls` of them; otherwise
//! `max_calls` seeded draws and the diagonal, so that every sample is used.

const std = @import("std");
const c = @import("zplatform").c;
const h = @import("sdl_h");
const lists = @import("sdl_lists");
const shape = @import("abi_shape.zig");

const fileName = shape.fileName;
const pointerOf = shape.pointerOf;
const quota = shape.quota;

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

/// The raw file named `file`, which a wrapper of the shim says declares it.
fn rawFile(comptime file: []const u8) type {
    @setEvalBranchQuota(quota);
    for (c.files) |F| if (std.mem.eql(u8, fileName(F), file)) return F;
    shape.fail("abi_macros.c wraps a macro of `c." ++ file ++ "`, which `c.files` does not list");
}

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
    comptime shape.assertPinned();
    @setEvalBranchQuota(quota);
    var mismatches: usize = 0;
    // The shim's own list of wrappers, which the declaration check holds to
    // the raw layer's inline fns in both directions: a walk over every
    // declaration would bring SDL's functions into this program.
    const wrapped = comptime @typeInfo(lists.macro_wrappers).@"struct".decl_names;
    comptime if (wrapped.len == 0) shape.fail("abi_macros.c wraps no macro");
    inline for (wrapped) |name| mismatches += compareMacro(comptime rawFile(@field(lists.macro_wrappers, name)), name);
    if (mismatches > 0) {
        std.debug.print("zplatform ABI: {d} calls of the {d} inline fns differ from C's own macros\n", .{ mismatches, wrapped.len });
        return error.MacroMismatch;
    }
}
