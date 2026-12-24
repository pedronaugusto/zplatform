//! Points and rectangles, integer and float (`SDL_rect.h`).
//!
//! The types are SDL's own structs, so they cross into SDL as they are.
//! The functions take and return them by value. A function of SDL's that
//! fails only for a NULL argument cannot fail here, and returns its result
//! plainly; the others say what their failure means.
//!
//! An integer rectangle holds the pixels from `x` up to, not including,
//! `x + w`; a float one holds its far edges too. Every function is safe on
//! any thread, and none allocates.
//!
//! SDL refuses a rectangle "out of range", whose math could overflow: one
//! with `x` or `y` at or past ±2^30 (half of `int`), or `w` or `h` at or
//! past 2^30. The same bound holds for float rectangles. Each function says
//! what a refusal returns; one that says nothing takes any rectangle.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const err = @import("error.zig");

const Error = err.Error;

/// A point, in integers: SDL's `SDL_Point`.
pub const Point = c.rect.SDL_Point;
/// A point, in floats: SDL's `SDL_FPoint`.
pub const FPoint = c.rect.SDL_FPoint;
/// A rectangle, its top-left corner and its size, in integers: SDL's
/// `SDL_Rect`.
pub const Rect = c.rect.SDL_Rect;
/// A rectangle, its top-left corner and its size, in floats: SDL's
/// `SDL_FRect`.
pub const FRect = c.rect.SDL_FRect;

/// `r` in floats.
pub fn toFRect(r: Rect) FRect {
    var f: FRect = undefined;
    c.rect.SDL_RectToFRect(&r, &f);
    return f;
}

/// Whether `p` lies in `r`: on or past its left and top edges, and before
/// its right and bottom ones.
pub fn pointIn(p: Point, r: Rect) bool {
    return c.rect.SDL_PointInRect(&p, &r);
}

/// Whether `r` holds no pixel: its width or height is 0 or less.
pub fn empty(r: Rect) bool {
    return c.rect.SDL_RectEmpty(&r);
}

/// Whether `a` and `b` are the same rectangle, field for field.
pub fn equal(a: Rect, b: Rect) bool {
    return c.rect.SDL_RectsEqual(&a, &b);
}

/// Whether `a` and `b` overlap. False also when SDL refuses a rectangle out
/// of range, and `lastError` says so.
pub fn hasIntersection(a: Rect, b: Rect) bool {
    return c.rect.SDL_HasRectIntersection(&a, &b);
}

/// Where `a` and `b` overlap, or null where they do not. Null also when SDL
/// refuses a rectangle out of range, and `lastError` says so.
pub fn getIntersection(a: Rect, b: Rect) ?Rect {
    var result: Rect = undefined;
    return if (c.rect.SDL_GetRectIntersection(&a, &b, &result)) result else null;
}

/// The smallest rectangle that holds both `a` and `b`. An empty one counts
/// as nothing. Fails for a rectangle out of range.
pub fn getUnion(a: Rect, b: Rect) Error!Rect {
    var result: Rect = undefined;
    try err.ok(c.rect.SDL_GetRectUnion(&a, &b, &result));
    return result;
}

/// The smallest rectangle that holds every point of `points` that lies in
/// `clip`, or every point when `clip` is null. Null when no point does, or
/// `points` is empty (SDL then sets `lastError`). A far edge of `clip` past
/// the greatest `int` counts as that. Fails with `error.TooLong` for more
/// points than an `int` counts, and for points further apart than one.
pub fn getEnclosingPoints(points: []const Point, clip: ?Rect) err.TooLong!?Rect {
    const count = aegis.int.cast(c_int, points.len) catch return error.TooLong;
    var result: Rect = undefined;
    const within: ?Rect = if (clip) |r| inRange(r) else null;
    const clip_ptr: ?*const Rect = if (within) |*r| r else null;
    if (!c.rect.SDL_GetRectEnclosingPoints(points.ptr, count, clip_ptr, &result)) return null;
    // A size past an int's, which SDL lets wrap (UPSTREAM.md).
    if (result.w <= 0 or result.h <= 0) return error.TooLong;
    return result;
}

/// `r` with its far edges no further than the greatest `int`. SDL adds them up
/// unchecked in `SDL_GetRectEnclosingPoints` alone (UPSTREAM.md).
fn inRange(r: Rect) Rect {
    const greatest = std.math.maxInt(c_int);
    var cut = r;
    if (r.x > 0) cut.w = @min(r.w, greatest - r.x);
    if (r.y > 0) cut.h = @min(r.h, greatest - r.y);
    return cut;
}

/// The part of the line from `start` to `end` that lies in `r`, its ends
/// in the line's order, or null when none does. Null also when SDL refuses
/// a rectangle out of range, and `lastError` says so.
pub fn getLineIntersection(r: Rect, start: Point, end: Point) ?[2]Point {
    var line: [2]Point = .{ start, end };
    const hit = c.rect.SDL_GetRectAndLineIntersection(&r, &line[0].x, &line[0].y, &line[1].x, &line[1].y);
    return if (hit) line else null;
}

/// Whether `p` lies in `r`, edges included.
pub fn pointInFloat(p: FPoint, r: FRect) bool {
    return c.rect.SDL_PointInRectFloat(&p, &r);
}

/// Whether `r` has a negative width or height. A float rectangle of width
/// or height 0 is a line or a point, which is not empty.
pub fn emptyFloat(r: FRect) bool {
    return c.rect.SDL_RectEmptyFloat(&r);
}

/// Whether every field of `a` is within `epsilon` of `b`'s.
pub fn equalEpsilon(a: FRect, b: FRect, epsilon: f32) bool {
    return c.rect.SDL_RectsEqualEpsilon(&a, &b, epsilon);
}

/// Whether every field of `a` is within `SDL_FLT_EPSILON` of `b`'s.
pub fn equalFloat(a: FRect, b: FRect) bool {
    return c.rect.SDL_RectsEqualFloat(&a, &b);
}

/// Whether `a` and `b` overlap, edges included. False also when SDL refuses
/// a rectangle out of range, and `lastError` says so.
pub fn hasIntersectionFloat(a: FRect, b: FRect) bool {
    return c.rect.SDL_HasRectIntersectionFloat(&a, &b);
}

/// Where `a` and `b` overlap, edges included, or null where they do not, as
/// `getIntersection` finds it.
pub fn getIntersectionFloat(a: FRect, b: FRect) ?FRect {
    var result: FRect = undefined;
    return if (c.rect.SDL_GetRectIntersectionFloat(&a, &b, &result)) result else null;
}

/// The smallest rectangle that holds both `a` and `b`, as `getUnion` finds
/// it.
pub fn getUnionFloat(a: FRect, b: FRect) Error!FRect {
    var result: FRect = undefined;
    try err.ok(c.rect.SDL_GetRectUnionFloat(&a, &b, &result));
    return result;
}

/// The smallest rectangle that holds every point of `points` in `clip`, as
/// `getEnclosingPoints` finds it.
pub fn getEnclosingPointsFloat(points: []const FPoint, clip: ?FRect) err.TooLong!?FRect {
    const count = aegis.int.cast(c_int, points.len) catch return error.TooLong;
    var result: FRect = undefined;
    const clip_ptr: ?*const FRect = if (clip) |*r| r else null;
    return if (c.rect.SDL_GetRectEnclosingPointsFloat(points.ptr, count, clip_ptr, &result)) result else null;
}

/// The part of the line from `start` to `end` that lies in `r`, as
/// `getLineIntersection` finds it.
pub fn getLineIntersectionFloat(r: FRect, start: FPoint, end: FPoint) ?[2]FPoint {
    var line: [2]FPoint = .{ start, end };
    const hit = c.rect.SDL_GetRectAndLineIntersectionFloat(&r, &line[0].x, &line[0].y, &line[1].x, &line[1].y);
    return if (hit) line else null;
}
