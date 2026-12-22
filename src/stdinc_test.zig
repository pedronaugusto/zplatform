//! Proves the `raw/std` verdicts of `ci/ledger.zon`, which no other check
//! reads against std: each function of `SDL_stdinc.h`'s math, character
//! classes and checksums, run beside the std declaration its verdict names on
//! the same arguments. There is no `stdinc.zig`, since these functions have
//! no wrapper.

const std = @import("std");
const c = @import("c.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

const Crc16 = std.hash.crc.@"CRC-16/ARC";
const Crc32 = std.hash.Crc32;

fn Bits(comptime T: type) type {
    return @Int(.unsigned, @bitSizeOf(T));
}

/// Both NaN, or the same bits, so that 0 and -0 differ.
fn same(comptime T: type, sdl: T, zig: T) !void {
    if (std.math.isNan(sdl) or std.math.isNan(zig)) {
        return expect(std.math.isNan(sdl) and std.math.isNan(zig));
    }
    try expectEqual(@as(Bits(T), @bitCast(sdl)), @as(Bits(T), @bitCast(zig)));
}

/// `same` for a NaN, a zero or an infinity, else within a few last places:
/// SDL's result is the C library's approximation, std's is another.
fn close(comptime T: type, sdl: T, zig: T) !void {
    if (!std.math.isFinite(sdl) or sdl == 0 or zig == 0) return same(T, sdl, zig);
    const tolerance: T = if (T == f64) 1e-14 else 1e-6;
    try expect(std.math.approxEqRel(T, sdl, zig, tolerance));
}

/// Values for the functions whose results are exact.
fn exactValues(comptime T: type) [20]T {
    const nan = std.math.nan(T);
    const inf = std.math.inf(T);
    return .{ 0.0, -0.0, 0.25, -0.25, 0.5, -0.5, 1, -1, 1.5, -1.5, 2.5, -2.5, 1234.56, -1234.56, 1e30, -1e30, std.math.floatMin(T), inf, -inf, nan };
}

/// Values for the functions that approximate.
fn curveValues(comptime T: type) [14]T {
    const nan = std.math.nan(T);
    const inf = std.math.inf(T);
    return .{ 0.0, -0.0, 0.3, -0.3, 0.75, -0.75, 1, -1, 1.5, -2.5, 20, inf, -inf, nan };
}

test "rounding, magnitude, sign and square roots are std's bit for bit" {
    try headless.setUp();
    for (exactValues(f64)) |x| {
        try same(f64, c.stdinc.SDL_ceil(x), @ceil(x));
        try same(f64, c.stdinc.SDL_floor(x), @floor(x));
        try same(f64, c.stdinc.SDL_trunc(x), @trunc(x));
        try same(f64, c.stdinc.SDL_round(x), @round(x));
        try same(f64, c.stdinc.SDL_fabs(x), @abs(x));
        try same(f64, c.stdinc.SDL_sqrt(x), @sqrt(x));
        try same(f64, c.stdinc.SDL_copysign(x, -0.0), std.math.copysign(x, -0.0));
        try same(f64, c.stdinc.SDL_copysign(3, x), std.math.copysign(@as(f64, 3), x));
        try expectEqual(c.stdinc.SDL_isinf(x) != 0, std.math.isInf(x));
        try expectEqual(c.stdinc.SDL_isnan(x) != 0, std.math.isNan(x));
    }
    for (exactValues(f32)) |x| {
        try same(f32, c.stdinc.SDL_ceilf(x), @ceil(x));
        try same(f32, c.stdinc.SDL_floorf(x), @floor(x));
        try same(f32, c.stdinc.SDL_truncf(x), @trunc(x));
        try same(f32, c.stdinc.SDL_roundf(x), @round(x));
        try same(f32, c.stdinc.SDL_fabsf(x), @abs(x));
        try same(f32, c.stdinc.SDL_sqrtf(x), @sqrt(x));
        try same(f32, c.stdinc.SDL_copysignf(x, -0.0), std.math.copysign(x, -0.0));
        try same(f32, c.stdinc.SDL_copysignf(3, x), std.math.copysign(@as(f32, 3), x));
        try expectEqual(c.stdinc.SDL_isinff(x) != 0, std.math.isInf(x));
        try expectEqual(c.stdinc.SDL_isnanf(x) != 0, std.math.isNan(x));
    }
}

test "a remainder is @rem's bit for bit, for every denominator but 0" {
    try headless.setUp();
    for (exactValues(f64)) |x| {
        for (exactValues(f64)) |y| {
            if (y != 0) try same(f64, c.stdinc.SDL_fmod(x, y), @rem(x, y));
        }
    }
    for (exactValues(f32)) |x| {
        for (exactValues(f32)) |y| {
            if (y != 0) try same(f32, c.stdinc.SDL_fmodf(x, y), @rem(x, y));
        }
    }
}

test "the curves are std's to the last places, and its special cases C's" {
    try headless.setUp();
    for (curveValues(f64)) |x| {
        try close(f64, c.stdinc.SDL_sin(x), @sin(x));
        try close(f64, c.stdinc.SDL_cos(x), @cos(x));
        try close(f64, c.stdinc.SDL_tan(x), @tan(x));
        try close(f64, c.stdinc.SDL_exp(x), @exp(x));
        try close(f64, c.stdinc.SDL_log(x), @log(x));
        try close(f64, c.stdinc.SDL_log10(x), @log10(x));
        try close(f64, c.stdinc.SDL_asin(x), std.math.asin(x));
        try close(f64, c.stdinc.SDL_acos(x), std.math.acos(x));
        try close(f64, c.stdinc.SDL_atan(x), std.math.atan(x));
        for (curveValues(f64)) |y| try close(f64, c.stdinc.SDL_atan2(y, x), std.math.atan2(y, x));
    }
    for (curveValues(f32)) |x| {
        try close(f32, c.stdinc.SDL_sinf(x), @sin(x));
        try close(f32, c.stdinc.SDL_cosf(x), @cos(x));
        try close(f32, c.stdinc.SDL_tanf(x), @tan(x));
        try close(f32, c.stdinc.SDL_expf(x), @exp(x));
        try close(f32, c.stdinc.SDL_logf(x), @log(x));
        try close(f32, c.stdinc.SDL_log10f(x), @log10(x));
        try close(f32, c.stdinc.SDL_asinf(x), std.math.asin(x));
        try close(f32, c.stdinc.SDL_acosf(x), std.math.acos(x));
        try close(f32, c.stdinc.SDL_atanf(x), std.math.atan(x));
        for (curveValues(f32)) |y| try close(f32, c.stdinc.SDL_atan2f(y, x), std.math.atan2(y, x));
    }
}

test "integers: @round to a c_long, and @abs" {
    try headless.setUp();
    // Each fits the 32-bit long of Windows.
    for ([_]f64{ 0, -0.4, 0.5, -0.5, 1.5, 2.5, -2.5, 2147483646.5, -2147483647.5 }) |x| {
        try expectEqual(c.stdinc.SDL_lround(x), @as(c_long, @round(x)));
        try expectEqual(c.stdinc.SDL_lround(x), std.math.lossyCast(c_long, @round(x)));
    }
    for ([_]f32{ 0, -0.4, 0.5, -0.5, 1.5, 2.5, -2.5, 8388607.5 }) |x| {
        try expectEqual(c.stdinc.SDL_lroundf(x), @as(c_long, @round(x)));
    }
    // Out of range, where C leaves SDL_lround's result open.
    try expectEqual(@as(c_long, std.math.maxInt(c_long)), std.math.lossyCast(c_long, @round(@as(f64, 1e300))));
    try expectEqual(@as(c_long, 0), std.math.lossyCast(c_long, @round(std.math.nan(f64))));

    for ([_]i32{ 0, 5, -5, std.math.maxInt(i32), -std.math.maxInt(i32) }) |x| {
        try expectEqual(@as(u32, @intCast(c.stdinc.SDL_abs(x))), @abs(x));
    }
    try expectEqual(@as(u32, 1 << 31), @abs(@as(i32, std.math.minInt(i32))));
}

test "the character classes are std.ascii's, for every byte" {
    try headless.setUp();
    for (0..256) |i| {
        const byte: u8 = @intCast(i);
        try expectEqual(c.stdinc.SDL_isalnum(byte) != 0, std.ascii.isAlphanumeric(byte));
        try expectEqual(c.stdinc.SDL_isalpha(byte) != 0, std.ascii.isAlphabetic(byte));
        try expectEqual(c.stdinc.SDL_isblank(byte) != 0, std.mem.findScalar(u8, " \t", byte) != null);
        try expectEqual(c.stdinc.SDL_iscntrl(byte) != 0, std.ascii.isControl(byte));
        try expectEqual(c.stdinc.SDL_isdigit(byte) != 0, std.ascii.isDigit(byte));
        try expectEqual(c.stdinc.SDL_isgraph(byte) != 0, std.ascii.isGraphical(byte));
        try expectEqual(c.stdinc.SDL_islower(byte) != 0, std.ascii.isLower(byte));
        try expectEqual(c.stdinc.SDL_isprint(byte) != 0, std.ascii.isPrint(byte));
        try expectEqual(c.stdinc.SDL_ispunct(byte) != 0, std.ascii.isPunctuation(byte));
        try expectEqual(c.stdinc.SDL_isspace(byte) != 0, std.ascii.isWhitespace(byte));
        try expectEqual(c.stdinc.SDL_isupper(byte) != 0, std.ascii.isUpper(byte));
        try expectEqual(c.stdinc.SDL_isxdigit(byte) != 0, std.ascii.isHex(byte));
        try expectEqual(c.stdinc.SDL_tolower(byte), @as(c_int, std.ascii.toLower(byte)));
        try expectEqual(c.stdinc.SDL_toupper(byte), @as(c_int, std.ascii.toUpper(byte)));
    }
}

test "SDL's CRCs are CRC-16/ARC and CRC-32/ISO-HDLC, and continue in std" {
    try headless.setUp();
    const text = "123456789";
    // The catalogue's check values.
    try expectEqual(@as(u16, 0xbb3d), c.stdinc.SDL_crc16(0, text, text.len));
    try expectEqual(@as(u16, 0xbb3d), Crc16.hash(text));
    try expectEqual(@as(u32, 0xcbf43926), c.stdinc.SDL_crc32(0, text, text.len));
    try expectEqual(@as(u32, 0xcbf43926), Crc32.hash(text));

    // SDL takes the last call's result to go on from. std holds the same
    // register, inverted for CRC-32.
    for (0..text.len + 1) |split| {
        const rest = text[split..];
        const crc16 = c.stdinc.SDL_crc16(0, text, split);
        var at16: Crc16 = .{ .crc = crc16 };
        at16.update(rest);
        try expectEqual(@as(u16, 0xbb3d), at16.final());
        const crc32 = c.stdinc.SDL_crc32(0, text, split);
        var at32: Crc32 = .{ .crc = ~crc32 };
        at32.update(rest);
        try expectEqual(@as(u32, 0xcbf43926), at32.final());
    }
    // Any other start, which is a value SDL accepts too.
    var other: Crc16 = .{ .crc = 0xffff };
    other.update(text);
    try expectEqual(c.stdinc.SDL_crc16(0xffff, text, text.len), other.final());
}

test "SDL's murmur3 is std's with the same seed, at any length and alignment" {
    try headless.setUp();
    const greeting = "Hello, world!";
    try expectEqual(@as(u32, 0x24884cba), c.stdinc.SDL_murmur3_32(greeting, greeting.len, 0x9747b28c));
    var bytes: [40]u8 align(4) = undefined;
    for (&bytes, 0..) |*byte, i| byte.* = @intCast(255 - i * 6);
    for (0..4) |offset| {
        for (0..33) |len| {
            const part = bytes[offset..][0..len];
            for ([_]u32{ 0, 1, 0x9747b28c }) |seed| {
                try expectEqual(c.stdinc.SDL_murmur3_32(part.ptr, len, seed), std.hash.Murmur3_32.hashWithSeed(part, seed));
            }
        }
    }
}
