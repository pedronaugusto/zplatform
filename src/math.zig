//! The functions of `SDL_stdinc.h`'s math that Zig's std has no equal for:
//! powers, scaling by a power of two, and splitting a float into its whole
//! and fractional parts. The rest are Zig's builtins and `std.math`.
//!
//! SDL calls the C library for each of them on every platform. Any thread may
//! call them, and they do not fail.

const std = @import("std");
const c = @import("c.zig");

/// `x` raised to the power `y`. A negative finite `x` to a finite power that
/// is not whole is NaN.
///
/// `std.math.pow` multiplies `x` by itself, so its error grows with `y`: for
/// `f32`, 1.0001 to the power 100,000 is 0.2% off. A C library computes it to
/// about the last bit. That bit can differ between platforms, so do not
/// compare results from two machines for equality.
pub fn pow(x: f64, y: f64) f64 {
    return c.stdinc.SDL_pow(x, y);
}

/// `pow` for `f32`.
pub fn powf(x: f32, y: f32) f32 {
    return c.stdinc.SDL_powf(x, y);
}

/// `x` times 2 to the power `n`. The result is exact, unless it is too large
/// for an `f64`, which gives an infinity, or smaller than the smallest normal
/// one, where it is rounded. A zero, an infinity and NaN stay what they are.
///
/// `std.math.scalbn` and `std.math.ldexp` turn 0 into another number for a
/// large `n`: from 0 and 100 they give 2^-976.
pub fn scalbn(x: f64, n: i32) f64 {
    return c.stdinc.SDL_scalbn(x, n);
}

/// `scalbn` for `f32`.
pub fn scalbnf(x: f32, n: i32) f32 {
    return c.stdinc.SDL_scalbnf(x, n);
}

/// `x` split into its whole part, rounded toward zero (`ipart`), and the rest
/// (`fpart`), both with the sign of `x`. An infinity's `fpart` is a zero,
/// and NaN gives NaN for both.
///
/// `std.math.modf` returns the same type, but NaN as an infinity's `fpart`,
/// and 0 where this gives -0 (-2.0 has the `fpart` -0).
pub fn modf(x: f64) std.math.Modf(f64) {
    var ipart: f64 = undefined;
    const fpart = c.stdinc.SDL_modf(x, &ipart);
    return .{ .fpart = fpart, .ipart = ipart };
}

/// `modf` for `f32`.
pub fn modff(x: f32) std.math.Modf(f32) {
    var ipart: f32 = undefined;
    const fpart = c.stdinc.SDL_modff(x, &ipart);
    return .{ .fpart = fpart, .ipart = ipart };
}
