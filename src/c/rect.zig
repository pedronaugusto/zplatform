//! SDL_rect.h, SDL 3.4.22.
const stdinc = @import("stdinc.zig");

pub const SDL_Point = extern struct {
    x: c_int,
    y: c_int,
};

pub const SDL_FPoint = extern struct {
    x: f32,
    y: f32,
};

pub const SDL_Rect = extern struct {
    x: c_int,
    y: c_int,
    w: c_int,
    h: c_int,
};

pub const SDL_FRect = extern struct {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
};

pub inline fn SDL_RectToFRect(rect: ?*const SDL_Rect, frect: ?*SDL_FRect) void {
    frect.?.x = @floatFromInt(rect.?.x);
    frect.?.y = @floatFromInt(rect.?.y);
    frect.?.w = @floatFromInt(rect.?.w);
    frect.?.h = @floatFromInt(rect.?.h);
}

pub inline fn SDL_PointInRect(p: ?*const SDL_Point, r: ?*const SDL_Rect) bool {
    const pt = p orelse return false;
    const rc = r orelse return false;
    // In 64 bits: C leaves a far edge past what an int holds undefined.
    return pt.x >= rc.x and pt.x < @as(i64, rc.x) + rc.w and pt.y >= rc.y and pt.y < @as(i64, rc.y) + rc.h;
}

pub inline fn SDL_RectEmpty(r: ?*const SDL_Rect) bool {
    const rc = r orelse return true;
    return rc.w <= 0 or rc.h <= 0;
}

pub inline fn SDL_RectsEqual(a: ?*const SDL_Rect, b: ?*const SDL_Rect) bool {
    const ra = a orelse return false;
    const rb = b orelse return false;
    return ra.x == rb.x and ra.y == rb.y and ra.w == rb.w and ra.h == rb.h;
}

pub extern fn SDL_HasRectIntersection(A: ?*const SDL_Rect, B: ?*const SDL_Rect) bool;
pub extern fn SDL_GetRectIntersection(A: ?*const SDL_Rect, B: ?*const SDL_Rect, result: ?*SDL_Rect) bool;
pub extern fn SDL_GetRectUnion(A: ?*const SDL_Rect, B: ?*const SDL_Rect, result: ?*SDL_Rect) bool;
pub extern fn SDL_GetRectEnclosingPoints(points: ?[*]const SDL_Point, count: c_int, clip: ?*const SDL_Rect, result: ?*SDL_Rect) bool;
pub extern fn SDL_GetRectAndLineIntersection(rect: ?*const SDL_Rect, X1: ?*c_int, Y1: ?*c_int, X2: ?*c_int, Y2: ?*c_int) bool;

pub inline fn SDL_PointInRectFloat(p: ?*const SDL_FPoint, r: ?*const SDL_FRect) bool {
    const pt = p orelse return false;
    const rc = r orelse return false;
    return pt.x >= rc.x and pt.x <= rc.x + rc.w and pt.y >= rc.y and pt.y <= rc.y + rc.h;
}

pub inline fn SDL_RectEmptyFloat(r: ?*const SDL_FRect) bool {
    const rc = r orelse return true;
    return rc.w < 0.0 or rc.h < 0.0;
}

pub inline fn SDL_RectsEqualEpsilon(a: ?*const SDL_FRect, b: ?*const SDL_FRect, epsilon: f32) bool {
    const ra = a orelse return false;
    const rb = b orelse return false;
    return ra == rb or
        (@abs(ra.x - rb.x) <= epsilon and
            @abs(ra.y - rb.y) <= epsilon and
            @abs(ra.w - rb.w) <= epsilon and
            @abs(ra.h - rb.h) <= epsilon);
}

pub inline fn SDL_RectsEqualFloat(a: ?*const SDL_FRect, b: ?*const SDL_FRect) bool {
    return SDL_RectsEqualEpsilon(a, b, stdinc.SDL_FLT_EPSILON);
}

pub extern fn SDL_HasRectIntersectionFloat(A: ?*const SDL_FRect, B: ?*const SDL_FRect) bool;
pub extern fn SDL_GetRectIntersectionFloat(A: ?*const SDL_FRect, B: ?*const SDL_FRect, result: ?*SDL_FRect) bool;
pub extern fn SDL_GetRectUnionFloat(A: ?*const SDL_FRect, B: ?*const SDL_FRect, result: ?*SDL_FRect) bool;
pub extern fn SDL_GetRectEnclosingPointsFloat(points: ?[*]const SDL_FPoint, count: c_int, clip: ?*const SDL_FRect, result: ?*SDL_FRect) bool;
pub extern fn SDL_GetRectAndLineIntersectionFloat(rect: ?*const SDL_FRect, X1: ?*f32, Y1: ?*f32, X2: ?*f32, Y2: ?*f32) bool;
