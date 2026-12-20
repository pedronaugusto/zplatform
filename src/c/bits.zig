//! SDL_bits.h, SDL 3.4.22.

pub inline fn SDL_MostSignificantBitIndex32(x: u32) c_int {
    if (x == 0) return -1;
    return 31 - @as(c_int, @clz(x));
}

pub inline fn SDL_HasExactlyOneBitSet32(x: u32) bool {
    return x != 0 and (x & (x - 1)) == 0;
}
