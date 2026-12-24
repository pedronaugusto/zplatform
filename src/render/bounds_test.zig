const std = @import("std");
const bounds = @import("bounds.zig");
const pixels = @import("../pixels.zig");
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

test "an update starts where a chroma pair does" {
    try headless.setUp();
    for ([_]pixels.Format{ .nv12, .nv21, .p010 }) |format| {
        try expect(bounds.startsPair(format, 2, 4));
        try expect(!bounds.startsPair(format, 1, 4));
        try expect(!bounds.startsPair(format, 2, 3));
    }
    for ([_]pixels.Format{ .yuy2, .uyvy, .yvyu }) |format| {
        try expect(bounds.startsPair(format, 2, 3));
        try expect(!bounds.startsPair(format, 3, 2));
    }
    for ([_]pixels.Format{ .yv12, .iyuv, .argb8888 }) |format| {
        try expect(bounds.startsPair(format, 3, 3));
    }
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

test "an MJPG update is one image, as long as its pitch says" {
    try headless.setUp();
    try expectEqual(@as(u64, 1000), bounds.updateLen(.mjpg, 64, 64, 1000));
    try expectEqual(@as(u64, 0), bounds.updateLen(.mjpg, 0, 64, 1000));
}

test "a UV plane is read at its pitch rounded up to a whole pair" {
    try headless.setUp();
    try expectEqual(@as(u64, 2 * 8 + 8), bounds.uvPlaneLen(.p010, 4, 6, 8));
    try expectEqual(@as(u64, 2 * 12 + 8), bounds.uvPlaneLen(.p010, 4, 6, 10));
    try expectEqual(@as(u64, 2 * 6 + 4), bounds.uvPlaneLen(.nv12, 4, 6, 5));
    // An update of the image in one block: 6 rows of Y at 10, then 3 of UV at 12.
    try expectEqual(@as(u64, 60 + 2 * 12 + 8), bounds.updateLen(.p010, 4, 6, 10));
    try expectEqual(@as(u64, 48 + 24), bounds.updateLen(.p010, 4, 6, 8));
}

test "the Y plane of an odd area is read up to the next even size, each row cut to its pitch" {
    try headless.setUp();
    try expectEqual(@as(u64, 4 * 4), bounds.evenYPlaneLen(.nv12, 4, 4, 4));
    try expectEqual(@as(u64, 4 * 4), bounds.evenYPlaneLen(.nv12, 4, 3, 4));
    try expectEqual(@as(u64, 3 * 5 + 5), bounds.evenYPlaneLen(.nv12, 5, 3, 5));
    try expectEqual(@as(u64, 3 * 8 + 6), bounds.evenYPlaneLen(.nv12, 5, 3, 8));
    try expectEqual(@as(u64, 16 + 12), bounds.evenYPlaneLen(.p010, 5, 2, 16));
}

test "rows at a pitch below a pixel are read with no gap" {
    try headless.setUp();
    try expectEqual(@as(u64, 4 * 16), bounds.updateLen(.argb8888, 4, 4, 2));
    try expectEqual(@as(u64, 3 * 4 + 16), bounds.updateLen(.argb8888, 4, 4, 4));
    try expectEqual(@as(u64, 2 * 4), bounds.uvPlaneLen(.nv12, 4, 4, 1));
}

test "the chroma planes of one block follow its Y plane" {
    try headless.setUp();
    const planes = bounds.chromaPlanes(3, 5);
    try expectEqual(@as(u64, 15), planes.first);
    try expectEqual(@as(u64, 15 + 2 * 3), planes.second);
    try expectEqual(@as(u64, 3), planes.pitch);
}

test "a lock hands out the rows, or the whole planar image" {
    try headless.setUp();
    try expectEqual(@as(u64, 16 + 8), bounds.lockLen(.argb8888, 2, 2, 16));
    try expectEqual(@as(u64, surface.imageLen(.yv12, 4, 4, 4)), bounds.lockLen(.yv12, 4, 4, 4));
    // A packed YUV row of an odd width: 2 bytes a pixel, as the pitch.
    try expectEqual(@as(u64, 2 * 6), bounds.lockLen(.uyvy, 3, 2, 6));
}

test "a surface over a part of a texture has only that part's rows" {
    try headless.setUp();
    try expect(bounds.holdsSurfaceRow(.argb8888, 4, 2, 2));
    try expect(bounds.holdsSurfaceRow(.rgb24, 5, 4, 1));
    // The last pair of an odd width is 2 bytes past the buffer.
    try expect(!bounds.holdsSurfaceRow(.uyvy, 5, 0, 5));
    try expect(!bounds.holdsSurfaceRow(.uyvy, 5, 2, 3));
    try expect(bounds.holdsSurfaceRow(.uyvy, 5, 0, 3));
    try expect(bounds.holdsSurfaceRow(.uyvy, 4, 2, 2));
}

test "a planar lock is taken only from a renderer whose buffer holds the whole image" {
    try headless.setUp();
    const planar = [_]pixels.Format{ .yv12, .iyuv, .nv12, .nv21, .p010 };
    const sizes = [_][2]u31{ .{ 4, 4 }, .{ 3, 4 }, .{ 4, 3 }, .{ 3, 3 }, .{ 1, 1 }, .{ 640, 480 } };
    for (planar) |format| {
        for (sizes) |size| {
            const width: u64, const height: u64 = size;
            const row: u31 = if (format == .p010) 2 * size[0] else size[0];
            const y_plane = row * height;
            const chroma_rows = (height + 1) / 2;
            const need = surface.imageLen(format, size[0], size[1], row);
            // What each allocates for the lock, from SDL's source.
            const direct3d = width * height * 3 / 2;
            const metal = y_plane + (@as(u64, row) + 1) * chroma_rows;
            const gpu = y_plane + 2 * chroma_rows * ((@as(u64, row) + 1) / 2);
            try expect(!bounds.holdsPlanarLock("vulkan", format, width, height));
            try expectEqual(direct3d >= need, bounds.holdsPlanarLock("direct3d11", format, width, height));
            try expectEqual(direct3d >= need, bounds.holdsPlanarLock("direct3d12", format, width, height));
            try expectEqual(metal >= need, bounds.holdsPlanarLock("metal", format, width, height));
            try expectEqual(gpu >= need, bounds.holdsPlanarLock("gpu", format, width, height));
        }
    }
    try expect(!bounds.holdsPlanarLock("direct3d", .yv12, 3, 4));
    try expect(!bounds.holdsPlanarLock("direct3d", .iyuv, 4, 3));
    try expect(bounds.holdsPlanarLock("direct3d", .iyuv, 4, 4));
    try expect(bounds.holdsPlanarLock("direct3d", .nv12, 3, 3));
    try expect(bounds.holdsPlanarLock("software", .nv12, 3, 3));
}
