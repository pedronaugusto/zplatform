const std = @import("std");
const c = @import("c.zig");
const random = @import("random.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

// SDL_rand_bits_r (src/stdlib/SDL_random.c) steps the state to
// state * 0xff1cd035 + 5, modulo 2^64, and returns its top 32 bits. From the
// seed 1, by hand:
//
//   1 * 0xff1cd035 + 5          = 0x00000000_ff1cd03a  bits 0x00000000
//   0xff1cd03a * 0xff1cd035 + 5 = 0xfe3a6a0c_c67e3c07  bits 0xfe3a6a0c
//   and on:                       0x6b5fc985_32ac1d78  bits 0x6b5fc985
//                                 0xc69beded_16b399dd  bits 0xc69beded
//
// rand(n) is bits * n / 2^32, rounded down: 0xfe3a6a0c * 6 / 2^32 = 5.96, so
// 5, and 0x6b5fc985 * 6 / 2^32 = 2.52, so 2. randf is the top 24 bits over
// 2^24: 0x6b5fc9 / 2^24.

test "a state gives SDL's sequence for its seed" {
    try headless.setUp();
    var bits: random.State = .{ .value = 1 };
    try expectEqual(@as(u32, 0), bits.randBits());
    try expectEqual(@as(u64, 0xff1cd03a), bits.value);
    try expectEqual(@as(u32, 0xfe3a6a0c), bits.randBits());
    try expectEqual(@as(u32, 0x6b5fc985), bits.randBits());
    try expectEqual(@as(u32, 0xc69beded), bits.randBits());
    try expectEqual(@as(u64, 0xc69beded16b399dd), bits.value);

    var dice: random.State = .{ .value = 1 };
    try expectEqual(@as(u31, 0), dice.rand(6));
    try expectEqual(@as(u31, 5), dice.rand(6));
    try expectEqual(@as(u31, 2), dice.rand(6));

    var fraction: random.State = .{ .value = 0xfe3a6a0cc67e3c07 };
    try expectEqual(@as(f32, 0x6b5fc9) / (1 << 24), fraction.randf());
    try expectEqual(@as(u64, 0x6b5fc98532ac1d78), fraction.value);
}

test "a state's rand at the ends of its range, and its first number for a small seed" {
    try headless.setUp();
    // 0xfe3a6a0c * (2^31 - 1) / 2^32, rounded down.
    var top: random.State = .{ .value = 0xff1cd03a };
    try expectEqual(@as(u31, 2132620549), top.rand(std.math.maxInt(u31)));
    // n = 0 gives 0 and still takes a number.
    var zero: random.State = .{ .value = 0xff1cd03a };
    try expectEqual(@as(u31, 0), zero.rand(0));
    try expectEqual(@as(u64, 0xfe3a6a0cc67e3c07), zero.value);
    // 700000000 * 0xff1cd035 / 2^32 is 697573384, and a sixth of 2^32 is
    // 715827882: the first roll of a die is 0 for every seed up to there.
    for ([_]u64{ 0, 1, 1000, 700_000_000 }) |seed| {
        var small: random.State = .{ .value = seed };
        try expectEqual(@as(u31, 0), small.rand(6));
    }
}

test "SDL's generator gives the sequence of the state with its seed" {
    try headless.setUp();
    random.srand(1);
    try expectEqual(@as(u32, 0), random.randBits());
    try expectEqual(@as(u31, 5), random.rand(6));
    try expectEqual(@as(f32, 0x6b5fc9) / (1 << 24), random.randf());
    try expectEqual(@as(u32, 0xc69beded), random.randBits());
    // The same seed starts it again.
    random.srand(1);
    try expectEqual(@as(u32, 0), random.randBits());
    try expectEqual(@as(u32, 0xfe3a6a0c), random.randBits());
}

test "the seed 0 is the clock for SDL's generator, not for a state" {
    try headless.setUp();
    // A state of 0 steps to 5, then to 5 * 0xff1cd035 + 5 = 0x4_fb90110e.
    var state: random.State = .{ .value = 0 };
    try expectEqual(@as(u32, 0), state.randBits());
    try expectEqual(@as(u32, 4), state.randBits());
    random.srand(0);
    const first = random.randBits();
    const second = random.randBits();
    try expect(first != 0 or second != 4);
}

/// The seed the module's doc comment advises for any seed.
fn spread(seed: u64) u64 {
    return std.hash.int(seed +% 1) | 1;
}

test "the advised spread works for every seed, 0 included" {
    try headless.setUp();
    // std.hash.int is one-to-one and gives 0 for 0 alone, so without the 1
    // added, the seed 0 would stay 0, the clock.
    try expectEqual(@as(u64, 0), std.hash.int(@as(u64, 0)));
    for ([_]u64{ 0, 1, 1 << 32, std.math.maxInt(u64) }) |seed| {
        try expect(spread(seed) != 0);
        // So SDL's generator repeats, as a state does.
        var state: random.State = .{ .value = spread(seed) };
        random.srand(spread(seed));
        try expectEqual(state.randBits(), random.randBits());
        try expectEqual(state.randBits(), random.randBits());
    }
    // The first roll of a die over the seeds 0 to 599: each side comes up
    // near 100 times, where the seeds as they are give 0 every time.
    var counts: [6]u32 = @splat(0);
    for (0..600) |seed| {
        var state: random.State = .{ .value = spread(seed) };
        counts[state.rand(6)] += 1;
    }
    try expectEqual([6]u32{ 99, 95, 107, 110, 81, 108 }, counts);
}

test "SDL answers 0 for a negative count without taking a number, which u31 rules out" {
    try headless.setUp();
    var value: u64 = 0xff1cd03a;
    try expectEqual(@as(i32, 0), c.stdinc.SDL_rand_r(&value, -6));
    try expectEqual(@as(u64, 0xff1cd03a), value);
}
