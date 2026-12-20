//! SDL_endian.h, SDL 3.4.22.
const builtin = @import("builtin");

pub const SDL_LIL_ENDIAN: c_int = 1234;
pub const SDL_BIG_ENDIAN: c_int = 4321;

/// The target's byte order, as SDL's header reads it from the compiler.
pub const SDL_BYTEORDER: c_int = switch (builtin.target.cpu.arch.endian()) {
    .little => SDL_LIL_ENDIAN,
    .big => SDL_BIG_ENDIAN,
};

/// The target's float word order. SDL's header gives it as the byte order on
/// every target it names but old ARM FPA, which Zig does not target.
pub const SDL_FLOATWORDORDER: c_int = SDL_BYTEORDER;

pub inline fn SDL_Swap16(x: u16) u16 {
    return @byteSwap(x);
}

pub inline fn SDL_Swap32(x: u32) u32 {
    return @byteSwap(x);
}

pub inline fn SDL_Swap64(x: u64) u64 {
    return @byteSwap(x);
}

pub inline fn SDL_SwapFloat(x: f32) f32 {
    return @bitCast(SDL_Swap32(@bitCast(x)));
}

const little = SDL_BYTEORDER == SDL_LIL_ENDIAN;

pub inline fn SDL_Swap16LE(x: u16) u16 {
    return if (little) x else SDL_Swap16(x);
}

pub inline fn SDL_Swap32LE(x: u32) u32 {
    return if (little) x else SDL_Swap32(x);
}

pub inline fn SDL_Swap64LE(x: u64) u64 {
    return if (little) x else SDL_Swap64(x);
}

pub inline fn SDL_SwapFloatLE(x: f32) f32 {
    return if (little) x else SDL_SwapFloat(x);
}

pub inline fn SDL_Swap16BE(x: u16) u16 {
    return if (little) SDL_Swap16(x) else x;
}

pub inline fn SDL_Swap32BE(x: u32) u32 {
    return if (little) SDL_Swap32(x) else x;
}

pub inline fn SDL_Swap64BE(x: u64) u64 {
    return if (little) SDL_Swap64(x) else x;
}

pub inline fn SDL_SwapFloatBE(x: f32) f32 {
    return if (little) SDL_SwapFloat(x) else x;
}
