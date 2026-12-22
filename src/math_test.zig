const std = @import("std");
const math = @import("math.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const inf = std.math.inf(f64);

/// Refuses a value more than `tolerance` from `want`, as a fraction of it.
fn expectNear(comptime T: type, want: T, got: T, tolerance: T) !void {
    if (std.math.approxEqRel(T, want, got, tolerance)) return;
    std.debug.print("expected {d}, found {d}\n", .{ want, got });
    return error.TestUnexpectedResult;
}

/// Compares bit for bit, since 0 and -0 are equal as numbers.
fn expectParts(comptime T: type, fpart: T, ipart: T, got: std.math.Modf(T)) !void {
    const Bits = @Int(.unsigned, @bitSizeOf(T));
    try expectEqual(@as(Bits, @bitCast(fpart)), @as(Bits, @bitCast(got.fpart)));
    try expectEqual(@as(Bits, @bitCast(ipart)), @as(Bits, @bitCast(got.ipart)));
}

test "pow takes the base first, and keeps C's special cases" {
    try headless.setUp();
    try expectEqual(@as(f64, 1024), math.pow(2, 10));
    try expectEqual(@as(f64, 100), math.pow(10, 2));
    try expectEqual(@as(f64, -8), math.pow(-2, 3));
    try expectEqual(@as(f64, 1), math.pow(std.math.nan(f64), 0));
    try expectEqual(inf, math.pow(0, -1));
    try expect(std.math.isNan(math.pow(-8, 1.5)));
    try expectEqual(@as(f32, 1024), math.powf(2, 10));
    try expectEqual(@as(f32, 100), math.powf(10, 2));
    try expect(std.math.isNan(math.powf(-8, 1.5)));
}

test "pow stays accurate for a large exponent, where std's error grows" {
    try headless.setUp();
    // The f32 nearest 1.0001 is 1.000100016593933; its power 100000, worked
    // out to 60 decimal digits, is 22052.015017313518. std's repeated f32
    // squaring gives about 22005.5.
    const exact: f32 = 22052.015017313518;
    try expectNear(f32, exact, math.powf(1.0001, 100_000), 1e-6);
    try expect(!std.math.approxEqRel(f32, exact, std.math.pow(f32, 1.0001, 100_000), 1e-4));
    // The f64 nearest 1.0000001, to the power 10^8, the same way.
    try expectNear(f64, 22026.454910182533840, math.pow(1.0000001, 100_000_000), 1e-12);
}

test "scalbn multiplies by a power of two, and leaves a zero a zero" {
    try headless.setUp();
    try expectEqual(@as(f64, 24), math.scalbn(1.5, 4));
    try expectEqual(@as(f64, -0.375), math.scalbn(-1.5, -2));
    try expectEqual(std.math.floatTrueMin(f64), math.scalbn(1, -1074));
    try expectEqual(inf, math.scalbn(1, 1024));
    try expectEqual(-inf, math.scalbn(-inf, -5000));
    try expect(std.math.isNan(math.scalbn(std.math.nan(f64), 3)));
    try expect(std.math.isPositiveZero(math.scalbn(0, 100)));
    try expect(std.math.isNegativeZero(math.scalbn(-0.0, 2000)));
    try expectEqual(@as(f32, 24), math.scalbnf(1.5, 4));
    try expectEqual(@as(f32, -0.375), math.scalbnf(-1.5, -2));
    try expectEqual(std.math.inf(f32), math.scalbnf(1, 128));
    try expect(std.math.isPositiveZero(math.scalbnf(0, 100)));
    // Why this is not std's: it gives a zero the exponent -53, or -24 for
    // f32, and adds n to it. A failure here means std has changed.
    try expect(std.math.scalbn(@as(f64, 0), 100) != 0);
    try expect(std.math.scalbn(@as(f32, 0), 100) != 0);
}

test "modf splits toward zero, and both parts keep the sign" {
    try headless.setUp();
    try expectParts(f64, 0.75, 3, math.modf(3.75));
    try expectParts(f64, -0.5, -2, math.modf(-2.5));
    try expectParts(f64, -0.25, -0.0, math.modf(-0.25));
    try expectParts(f64, -0.0, -2, math.modf(-2));
    try expectParts(f32, 0.75, 3, math.modff(3.75));
    try expectParts(f32, -0.5, -2, math.modff(-2.5));
    try expectParts(f32, -0.0, -2, math.modff(-2));
}

test "modf of an infinity has a zero fraction, where std's is NaN" {
    try headless.setUp();
    try expectParts(f64, 0, inf, math.modf(inf));
    try expectParts(f64, -0.0, -inf, math.modf(-inf));
    try expectParts(f32, 0, std.math.inf(f32), math.modff(std.math.inf(f32)));
    // Why this is not std's, with the test below. Each fails if std changes.
    try expect(std.math.isNan(std.math.modf(inf).fpart));
    const nan = math.modf(std.math.nan(f64));
    try expect(std.math.isNan(nan.fpart) and std.math.isNan(nan.ipart));
}

test "std's modf loses the sign of a zero fraction, which SDL's keeps" {
    try headless.setUp();
    try expect(std.math.isNegativeZero(math.modf(-3).fpart));
    try expect(std.math.isNegativeZero(math.modff(-3).fpart));
    try expect(std.math.isPositiveZero(std.math.modf(@as(f64, -3)).fpart));
    try expect(std.math.isPositiveZero(std.math.modf(@as(f32, -3)).fpart));
}
