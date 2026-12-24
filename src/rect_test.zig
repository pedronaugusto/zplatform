const std = @import("std");
const err = @import("error.zig");
const rect = @import("rect.zig");
const headless = @import("testing/headless.zig");

const Point = rect.Point;
const FPoint = rect.FPoint;
const Rect = rect.Rect;
const FRect = rect.FRect;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const max = std.math.maxInt(c_int);

test "an integer rectangle holds its near edges, not its far ones" {
    try headless.setUp();
    const r: Rect = .{ .x = 1, .y = 2, .w = 3, .h = 4 };
    try expect(rect.pointIn(.{ .x = 1, .y = 2 }, r));
    try expect(rect.pointIn(.{ .x = 3, .y = 5 }, r));
    try expect(!rect.pointIn(.{ .x = 4, .y = 2 }, r));
    try expect(!rect.pointIn(.{ .x = 1, .y = 6 }, r));
    try expect(!rect.empty(r));
    try expect(rect.empty(.{ .x = 0, .y = 0, .w = 0, .h = 4 }));
    try expect(rect.empty(.{ .x = 0, .y = 0, .w = 4, .h = -1 }));
    try expect(rect.equal(r, r));
    try expect(!rect.equal(r, .{ .x = 1, .y = 2, .w = 3, .h = 5 }));
    try expectEqual(FRect{ .x = 1, .y = 2, .w = 3, .h = 4 }, rect.toFRect(r));
}

test "a rectangle that reaches past the greatest int holds what lies in it" {
    try headless.setUp();
    const rest: Rect = .{ .x = 10, .y = 10, .w = max, .h = max };
    try expect(rect.pointIn(.{ .x = 20, .y = 20 }, rest));
    try expect(rect.pointIn(.{ .x = max, .y = max }, rest));
    try expect(!rect.pointIn(.{ .x = 9, .y = 20 }, rest));
    const points = [_]Point{ .{ .x = 20, .y = 20 }, .{ .x = 9, .y = 30 }, .{ .x = 22, .y = 25 } };
    try expectEqual(@as(?Rect, .{ .x = 20, .y = 20, .w = 3, .h = 6 }), try rect.getEnclosingPoints(&points, rest));
    // A rectangle around these two is wider than an int.
    const apart = [_]Point{ .{ .x = -max, .y = 0 }, .{ .x = max, .y = 0 } };
    try expectError(error.TooLong, rect.getEnclosingPoints(&apart, null));
}

test "intersections and unions, and SDL's refusal on overflow" {
    try headless.setUp();
    const a: Rect = .{ .x = 0, .y = 0, .w = 4, .h = 4 };
    const b: Rect = .{ .x = 2, .y = 3, .w = 4, .h = 4 };
    try expect(rect.hasIntersection(a, b));
    try expectEqual(@as(?Rect, .{ .x = 2, .y = 3, .w = 2, .h = 1 }), rect.getIntersection(a, b));
    const far: Rect = .{ .x = 10, .y = 10, .w = 1, .h = 1 };
    try expect(!rect.hasIntersection(a, far));
    try expectEqual(@as(?Rect, null), rect.getIntersection(a, far));
    try expectEqual(Rect{ .x = 0, .y = 0, .w = 11, .h = 11 }, try rect.getUnion(a, far));
    // An empty rectangle counts as nothing in a union.
    try expectEqual(a, try rect.getUnion(a, .{ .x = 50, .y = 50, .w = 0, .h = 0 }));

    const huge: Rect = .{ .x = max, .y = 0, .w = 10, .h = 10 };
    err.clearError();
    try expect(!rect.hasIntersection(huge, a));
    try expect(err.lastError().len > 0);
    try expectEqual(@as(?Rect, null), rect.getIntersection(huge, a));
    try expectError(error.SdlFailed, rect.getUnion(huge, a));
    try expect(std.mem.find(u8, err.lastError(), "overflow") != null);
    try expectEqual(@as(?[2]Point, null), rect.getLineIntersection(huge, .{ .x = 0, .y = 0 }, .{ .x = 1, .y = 1 }));
}

test "the rectangle enclosing points, clipped or not" {
    try headless.setUp();
    const points = [_]Point{ .{ .x = 1, .y = 1 }, .{ .x = 5, .y = 2 }, .{ .x = 3, .y = 9 } };
    try expectEqual(@as(?Rect, .{ .x = 1, .y = 1, .w = 5, .h = 9 }), try rect.getEnclosingPoints(&points, null));
    try expectEqual(@as(?Rect, .{ .x = 1, .y = 1, .w = 5, .h = 2 }), try rect.getEnclosingPoints(&points, .{ .x = 0, .y = 0, .w = 6, .h = 3 }));
    try expectEqual(@as(?Rect, null), try rect.getEnclosingPoints(&points, .{ .x = 20, .y = 20, .w = 1, .h = 1 }));
    err.clearError();
    try expectEqual(@as(?Rect, null), try rect.getEnclosingPoints(&.{}, null));
    try expect(err.lastError().len > 0);
    const too_many: []const Point = @as([*]const Point, &points)[0 .. @as(usize, max) + 1];
    try expectError(error.TooLong, rect.getEnclosingPoints(too_many, null));
}

test "a line is cut to a rectangle" {
    try headless.setUp();
    const r: Rect = .{ .x = 0, .y = 0, .w = 10, .h = 10 };
    const cut = rect.getLineIntersection(r, .{ .x = -5, .y = 5 }, .{ .x = 20, .y = 5 }).?;
    try expectEqual(Point{ .x = 0, .y = 5 }, cut[0]);
    try expectEqual(Point{ .x = 9, .y = 5 }, cut[1]);
    try expectEqual(@as(?[2]Point, null), rect.getLineIntersection(r, .{ .x = -5, .y = -5 }, .{ .x = -1, .y = 20 }));
}

test "a float rectangle holds its far edges, and only a negative size is empty" {
    try headless.setUp();
    const r: FRect = .{ .x = 0, .y = 0, .w = 2, .h = 2 };
    try expect(rect.pointInFloat(.{ .x = 2, .y = 2 }, r));
    try expect(!rect.pointInFloat(.{ .x = 2.5, .y = 2 }, r));
    try expect(!rect.emptyFloat(.{ .x = 0, .y = 0, .w = 0, .h = 0 }));
    try expect(rect.emptyFloat(.{ .x = 0, .y = 0, .w = -1, .h = 0 }));
    try expect(rect.equalFloat(r, r));
    try expect(!rect.equalFloat(r, .{ .x = 0, .y = 0, .w = 2.01, .h = 2 }));
    try expect(rect.equalEpsilon(r, .{ .x = 0, .y = 0, .w = 2.01, .h = 2 }, 0.1));

    const b: FRect = .{ .x = 1, .y = 1, .w = 4, .h = 4 };
    try expect(rect.hasIntersectionFloat(r, b));
    try expectEqual(@as(?FRect, .{ .x = 1, .y = 1, .w = 1, .h = 1 }), rect.getIntersectionFloat(r, b));
    try expectEqual(@as(?FRect, null), rect.getIntersectionFloat(r, .{ .x = 9, .y = 9, .w = 1, .h = 1 }));
    try expect(!rect.hasIntersectionFloat(r, .{ .x = 9, .y = 9, .w = 1, .h = 1 }));
    try expectEqual(FRect{ .x = 0, .y = 0, .w = 5, .h = 5 }, try rect.getUnionFloat(r, b));
    try expectError(error.SdlFailed, rect.getUnionFloat(.{ .x = std.math.floatMax(f32), .y = 0, .w = std.math.floatMax(f32), .h = 1 }, r));

    const points = [_]FPoint{ .{ .x = 0.5, .y = 0.5 }, .{ .x = 3, .y = 1.5 } };
    try expectEqual(@as(?FRect, .{ .x = 0.5, .y = 0.5, .w = 2.5, .h = 1 }), try rect.getEnclosingPointsFloat(&points, null));
    try expectEqual(@as(?FRect, null), try rect.getEnclosingPointsFloat(&points, .{ .x = 9, .y = 9, .w = 1, .h = 1 }));
    try expectEqual(@as(?FRect, null), try rect.getEnclosingPointsFloat(&.{}, null));
    const too_many: []const FPoint = @as([*]const FPoint, &points)[0 .. @as(usize, max) + 1];
    try expectError(error.TooLong, rect.getEnclosingPointsFloat(too_many, null));

    const cut = rect.getLineIntersectionFloat(r, .{ .x = -1, .y = 1 }, .{ .x = 3, .y = 1 }).?;
    try expectEqual(FPoint{ .x = 0, .y = 1 }, cut[0]);
    try expectEqual(FPoint{ .x = 2, .y = 1 }, cut[1]);
    try expectEqual(@as(?[2]FPoint, null), rect.getLineIntersectionFloat(r, .{ .x = -1, .y = -1 }, .{ .x = -1, .y = 3 }));
}
