const std = @import("std");
const c = @import("c.zig");
const mirror = @import("mirror.zig");
const headless = @import("testing/headless.zig");

const expectEqual = std.testing.expectEqual;

const Handle = opaque {
    pub const Raw = c.video.SDL_Window;
};

const Mode = extern struct {
    value: c_int,

    pub const Raw = Twin;
};

const Twin = extern struct {
    value: c_int,
};

test "a handle and SDL's pointer are one address, both ways" {
    try headless.setUp();
    const raw: *c.video.SDL_Window = @ptrFromInt(64);
    const handle = mirror.cast(*Handle, raw);
    try expectEqual(@intFromPtr(raw), @intFromPtr(handle));
    try expectEqual(raw, mirror.cast(*c.video.SDL_Window, handle));
    const none: ?*c.video.SDL_Window = null;
    try expectEqual(@as(?*Handle, null), mirror.cast(?*Handle, none));
}

test "a list of SDL's pointers reads as a list of handles, gaining const" {
    try headless.setUp();
    var storage = [_]*c.video.SDL_Window{ @ptrFromInt(64), @ptrFromInt(128) };
    const raw: []const *c.video.SDL_Window = &storage;
    const handles = mirror.cast([]const *const Handle, raw);
    try expectEqual(@as(usize, 2), handles.len);
    try expectEqual(@as(usize, 128), @intFromPtr(handles[1]));
}

test "a mirror struct reads SDL's struct in place, singly and as many" {
    try headless.setUp();
    var twins = [_]Twin{ .{ .value = 3 }, .{ .value = 4 } };
    const one = mirror.cast(*const Mode, &twins[0]);
    try expectEqual(@as(c_int, 3), one.value);
    const many = mirror.cast([*]Mode, @as([*]Twin, &twins));
    many[1].value = 9;
    try expectEqual(@as(c_int, 9), twins[1].value);
    try expectEqual(&twins[0], mirror.cast(*const Twin, one));
}
