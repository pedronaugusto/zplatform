//! Pseudo-random numbers in SDL's sequence (`SDL_stdinc.h`).
//!
//! A `State` is a generator of the caller's own: a seed gives one sequence,
//! the same on every platform with this version of SDL. SDL does not promise
//! to keep it, so an upgrade may change what a stored seed gives.
//!
//! `srand`, `rand`, `randf` and `randBits` use one generator SDL keeps for
//! the whole process, which anything else in the process that calls
//! `SDL_rand` draws from too.
//!
//! The numbers can be predicted, so they are not fit for security or for
//! money: use `std.Io.randomSecure` for that, or `std.Random.DefaultCsprng`
//! seeded from it. Nothing here fails or allocates.
//!
//! The first number after a seed follows the seed closely. For every seed
//! below 700 million, 0 included in a `State`, the first `rand(6)` is 0. For
//! small or consecutive seeds, spread them first. This works for any `u64`,
//! and never gives `srand` the 0 that means the clock:
//!
//!     random.srand(std.hash.int(seed +% 1) | 1);

const c = @import("c.zig");

/// A generator of the caller's own. Any thread may use it, one at a time.
/// Copying it copies its place in the sequence.
pub const State = struct {
    /// Where the generator is in the sequence. Set it to the seed. Here 0 is
    /// a seed like any other, not the clock as it is for `srand`.
    value: u64,

    /// The next number, from 0 to `n - 1`. `n = 0` gives 0. Each call moves
    /// the generator on by one number, whatever `n` is. The numbers are
    /// nearly even for a small `n`, and less so as `n` grows.
    pub fn rand(self: *State, n: u31) u31 {
        return @intCast(c.stdinc.SDL_rand_r(&self.value, n));
    }

    /// The next number, at least 0 and less than 1, a multiple of 2^-24.
    pub fn randf(self: *State) f32 {
        return c.stdinc.SDL_randf_r(&self.value);
    }

    /// The next 32 bits.
    pub fn randBits(self: *State) u32 {
        return c.stdinc.SDL_rand_bits_r(&self.value);
    }
};

/// Seeds SDL's own generator. After a seed other than 0, `rand`, `randf` and
/// `randBits` give what a `State` of that value gives. 0 takes the seed from
/// `SDL_GetPerformanceCounter`, as the first draw does when nothing has
/// seeded the generator.
///
/// SDL guards the generator with no lock: call this, `rand`, `randf` and
/// `randBits` from a single thread, and give any other thread a `State`.
/// Two threads that draw at once can get the same number, and a first draw
/// on one can replace the seed another has just set with the clock's.
pub fn srand(seed: u64) void {
    c.stdinc.SDL_srand(seed);
}

/// The next number of SDL's own generator, as `State.rand`. A single thread
/// only, as `srand` says.
pub fn rand(n: u31) u31 {
    return @intCast(c.stdinc.SDL_rand(n));
}

/// The next number of SDL's own generator, as `State.randf`. A single thread
/// only, as `srand` says.
pub fn randf() f32 {
    return c.stdinc.SDL_randf();
}

/// The next 32 bits of SDL's own generator. A single thread only, as `srand`
/// says.
pub fn randBits() u32 {
    return c.stdinc.SDL_rand_bits();
}
