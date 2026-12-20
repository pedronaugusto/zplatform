//! How a drawing combines with what is under it (`SDL_blendmode.h`).
//!
//! A `BlendMode` is SDL's 32-bit word: one of SDL's named modes, or a mode
//! `composeCustom` packs from factors and operations. Surfaces, textures
//! and the renderer's drawing each take one.

const c = @import("c.zig");

/// A blend mode, as SDL's `SDL_BlendMode`. Non-exhaustive: a mode from
/// `composeCustom` is any combination of factors and operations, which no
/// field names.
pub const BlendMode = enum(c.blendmode.SDL_BlendMode) {
    /// No blending: the source replaces the destination.
    none = c.blendmode.SDL_BLENDMODE_NONE,
    /// Alpha blending: `dstRGB = srcRGB * srcA + dstRGB * (1 - srcA)`,
    /// `dstA = srcA + dstA * (1 - srcA)`.
    blend = c.blendmode.SDL_BLENDMODE_BLEND,
    /// Alpha blending of a source whose color is premultiplied by its
    /// alpha: `dstRGB = srcRGB + dstRGB * (1 - srcA)`.
    blend_premultiplied = c.blendmode.SDL_BLENDMODE_BLEND_PREMULTIPLIED,
    /// Additive: `dstRGB = srcRGB * srcA + dstRGB`, `dstA = dstA`.
    add = c.blendmode.SDL_BLENDMODE_ADD,
    /// Additive with premultiplied alpha: `dstRGB = srcRGB + dstRGB`.
    add_premultiplied = c.blendmode.SDL_BLENDMODE_ADD_PREMULTIPLIED,
    /// Color modulation: `dstRGB = srcRGB * dstRGB`, `dstA = dstA`.
    mod = c.blendmode.SDL_BLENDMODE_MOD,
    /// Color multiplication:
    /// `dstRGB = (srcRGB * dstRGB) + (dstRGB * (1 - srcA))`, `dstA = dstA`.
    mul = c.blendmode.SDL_BLENDMODE_MUL,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.blendmode.SDL_BlendMode;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_BLENDMODE_";
    /// SDL's constants with the prefix and no field here. `INVALID` is the
    /// value SDL's getters leave when they fail, which the wrappers report
    /// as an error, never as a mode.
    pub const raw_omitted = .{"SDL_BLENDMODE_INVALID"};
};

/// How a custom mode combines the weighted source and destination, as
/// `SDL_BlendOperation`. Not every renderer supports every operation.
pub const BlendOperation = enum(c.blendmode.SDL_BlendOperation) {
    /// `dst + src`: every renderer.
    add = c.blendmode.SDL_BLENDOPERATION_ADD,
    /// `src - dst`.
    subtract = c.blendmode.SDL_BLENDOPERATION_SUBTRACT,
    /// `dst - src`.
    rev_subtract = c.blendmode.SDL_BLENDOPERATION_REV_SUBTRACT,
    /// `min(dst, src)`.
    minimum = c.blendmode.SDL_BLENDOPERATION_MINIMUM,
    /// `max(dst, src)`.
    maximum = c.blendmode.SDL_BLENDOPERATION_MAXIMUM,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.blendmode.SDL_BlendOperation;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_BLENDOPERATION_";
};

/// What a custom mode weights a color or alpha by, as `SDL_BlendFactor`.
pub const BlendFactor = enum(c.blendmode.SDL_BlendFactor) {
    /// 0, 0, 0, 0.
    zero = c.blendmode.SDL_BLENDFACTOR_ZERO,
    /// 1, 1, 1, 1.
    one = c.blendmode.SDL_BLENDFACTOR_ONE,
    /// srcR, srcG, srcB, srcA.
    src_color = c.blendmode.SDL_BLENDFACTOR_SRC_COLOR,
    /// 1 - srcR, 1 - srcG, 1 - srcB, 1 - srcA.
    one_minus_src_color = c.blendmode.SDL_BLENDFACTOR_ONE_MINUS_SRC_COLOR,
    /// srcA, srcA, srcA, srcA.
    src_alpha = c.blendmode.SDL_BLENDFACTOR_SRC_ALPHA,
    /// 1 - srcA for every channel.
    one_minus_src_alpha = c.blendmode.SDL_BLENDFACTOR_ONE_MINUS_SRC_ALPHA,
    /// dstR, dstG, dstB, dstA.
    dst_color = c.blendmode.SDL_BLENDFACTOR_DST_COLOR,
    /// 1 - dstR, 1 - dstG, 1 - dstB, 1 - dstA.
    one_minus_dst_color = c.blendmode.SDL_BLENDFACTOR_ONE_MINUS_DST_COLOR,
    /// dstA, dstA, dstA, dstA.
    dst_alpha = c.blendmode.SDL_BLENDFACTOR_DST_ALPHA,
    /// 1 - dstA for every channel.
    one_minus_dst_alpha = c.blendmode.SDL_BLENDFACTOR_ONE_MINUS_DST_ALPHA,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.blendmode.SDL_BlendFactor;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_BLENDFACTOR_";
};

/// The mode that computes `dstRGB = colorOperation(srcRGB * src_color,
/// dstRGB * dst_color)` and `dstA = alphaOperation(srcA * src_alpha,
/// dstA * dst_alpha)`. Where the result is one of SDL's named modes, it is
/// that mode's value.
///
/// Only the renderer takes a custom mode, and each renderer supports its
/// own set: setting one fails where the renderer cannot draw it. A surface
/// takes only the named modes. Every combination packs; nothing here fails.
pub fn composeCustom(
    src_color: BlendFactor,
    dst_color: BlendFactor,
    color_operation: BlendOperation,
    src_alpha: BlendFactor,
    dst_alpha: BlendFactor,
    alpha_operation: BlendOperation,
) BlendMode {
    return @fromBackingInt(c.blendmode.SDL_ComposeCustomBlendMode(
        @backingInt(src_color),
        @backingInt(dst_color),
        @backingInt(color_operation),
        @backingInt(src_alpha),
        @backingInt(dst_alpha),
        @backingInt(alpha_operation),
    ));
}
