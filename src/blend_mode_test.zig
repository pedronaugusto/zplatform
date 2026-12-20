const std = @import("std");
const blend_mode = @import("blend_mode.zig");
const headless = @import("testing/headless.zig");

const BlendMode = blend_mode.BlendMode;
const expectEqual = std.testing.expectEqual;
const expect = std.testing.expect;

test "composing a named mode's factors gives that mode" {
    try headless.setUp();
    // SDL's blend: color src*srcA + dst*(1-srcA), alpha src + dst*(1-srcA).
    try expectEqual(BlendMode.blend, blend_mode.composeCustom(.src_alpha, .one_minus_src_alpha, .add, .one, .one_minus_src_alpha, .add));
    try expectEqual(BlendMode.none, blend_mode.composeCustom(.one, .zero, .add, .one, .zero, .add));
    try expectEqual(BlendMode.add, blend_mode.composeCustom(.src_alpha, .one, .add, .zero, .one, .add));
}

test "a custom mode is a value no named mode has" {
    try headless.setUp();
    const custom = blend_mode.composeCustom(.one, .one, .maximum, .one, .one, .minimum);
    inline for (@typeInfo(BlendMode).@"enum".field_names) |name| {
        try expect(custom != @field(BlendMode, name));
    }
    try expect(@backingInt(custom) != @backingInt(@as(BlendMode, @fromBackingInt(0x7FFFFFFF))));
}
