const std = @import("std");
const bounds = @import("bounds.zig");
const surface = @import("../surface.zig");
const headless = @import("../testing/headless.zig");

const expectEqual = std.testing.expectEqual;
const expect = std.testing.expect;

test "a row is the pixels' bytes, bits rounded up, and whole pairs for packed YUV" {
    try headless.setUp();
    try expectEqual(@as(u64, 12), bounds.rowLen(.argb8888, 3));
    try expectEqual(@as(u64, 9), bounds.rowLen(.rgb24, 3));
    try expectEqual(@as(u64, 3), bounds.rowLen(.index8, 3));
    try expectEqual(@as(u64, 1), bounds.rowLen(.index1msb, 3));
    try expectEqual(@as(u64, 2), bounds.rowLen(.index4msb, 3));
    try expectEqual(@as(u64, 8), bounds.rowLen(.yuy2, 3));
    try expectEqual(@as(u64, 8), bounds.rowLen(.uyvy, 4));
    try expectEqual(@as(u64, 3), bounds.rowLen(.iyuv, 3));
}

test "a plane ends at its last row's own bytes, not at a whole pitch" {
    try headless.setUp();
    try expectEqual(@as(u64, 0), bounds.planeLen(0, 8, 16));
    try expectEqual(@as(u64, 0), bounds.planeLen(4, 0, 16));
    try expectEqual(@as(u64, 8), bounds.planeLen(1, 8, 16));
    try expectEqual(@as(u64, 3 * 16 + 8), bounds.planeLen(4, 8, 16));
    // A pitch of 0 repeats the first row.
    try expectEqual(@as(u64, 8), bounds.planeLen(4, 8, 0));
}

test "an update of a packed format reads its rows" {
    try headless.setUp();
    try expectEqual(@as(u64, 16 + 8), bounds.updateLen(.argb8888, 2, 2, 16));
    try expectEqual(@as(u64, 0), bounds.updateLen(.argb8888, 0, 2, 16));
}

test "an update of planar YUV reads the whole image, as the software reader copies it" {
    try headless.setUp();
    // A whole 4x4 IYUV image at a pitch of 4: 16 + 4 + 4.
    try expectEqual(@as(u64, 24), bounds.updateLen(.iyuv, 4, 4, 4));
    try expect(bounds.updateLen(.iyuv, 4, 4, 4) >= surface.imageLen(.iyuv, 4, 4, 4));
    // Odd sizes round the chroma up.
    try expectEqual(@as(u64, 9 + 2 * 4), bounds.updateLen(.yv12, 3, 3, 3));
    // A part at a wider pitch reaches into the chroma planes past the Y plane.
    // The second plane starts at h * pitch = 16, one row of 1 byte; the
    // third at 16 + 1 * (pitch + 1) / 2 = 20, one row of 1 byte.
    const part = bounds.updateLen(.iyuv, 2, 2, 8);
    try expect(part >= 21);
    try expect(part >= surface.imageLen(.iyuv, 2, 2, 8));
    try expectEqual(@as(u64, 16 + 8), bounds.updateLen(.nv12, 4, 4, 4));
}

test "a lock hands out the rows, or the whole planar image" {
    try headless.setUp();
    try expectEqual(@as(u64, 16 + 8), bounds.lockLen(.argb8888, 2, 2, 16));
    try expectEqual(@as(u64, surface.imageLen(.yv12, 4, 4, 4)), bounds.lockLen(.yv12, 4, 4, 4));
}
