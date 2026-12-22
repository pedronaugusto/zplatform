//! The integer of a C enum. Internal: the raw layer's enum types are this.

const builtin = @import("builtin");

/// The type a C compiler gives an enum none of whose values is negative:
/// `unsigned int`, but `int` on the msvc ABI, where every enum is one. An enum
/// with a negative value is an `int` everywhere, and the raw layer says
/// `c_int` for it.
pub const CEnum = if (builtin.target.abi == .msvc) c_int else c_uint;

/// `value`'s bits as the `unsigned int` C's macros compute with. Lossless.
pub inline fn unsigned(value: CEnum) c_uint {
    return @bitCast(value);
}

/// The enum value with `bits`, the other way.
pub inline fn fromUnsigned(bits: c_uint) CEnum {
    return @bitCast(bits);
}
