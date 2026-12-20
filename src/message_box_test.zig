const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const init = @import("init.zig");
const message_box = @import("message_box.zig");
const headless = @import("testing/headless.zig");
const windows = @import("testing/windows.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

// The tests pick the offscreen driver, which has no dialogs, so no box is
// ever shown: each call fails at the point where SDL would show one, after
// every check that comes before.

fn expectNoDialog() !void {
    try expect(std.mem.find(u8, err.lastError(), "No message system available") != null);
}

const buttons = [_]message_box.Button{
    .{ .flags = .{ .returnkey_default = true }, .buttonID = 1, .text = "OK" },
    .{ .flags = .{ .escapekey_default = true }, .buttonID = 2, .text = "Cancel" },
};

test "before init, a box is refused where the video driver has none" {
    try headless.setUp();
    try expectError(error.SdlFailed, message_box.show(.{
        .flags = .{ .warning = true },
        .title = "zplatform",
        .message = "a message box test",
        .buttons = &buttons,
    }));
    try expectNoDialog();
    try expectError(error.SdlFailed, message_box.showSimple(.{ .information = true }, "zplatform", "a message box test", null));
    try expectNoDialog();
}

test "with a parent window and a colour scheme, a box is still refused on the offscreen driver" {
    try headless.setUp();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(.{ .video = true });
    const window = try windows.create("parent", 64, 64, .{});
    defer window.destroy();
    var scheme: message_box.ColorScheme = undefined;
    for (&scheme.colors) |*color| color.* = .{ .r = 10, .g = 20, .b = 30 };
    try expectError(error.SdlFailed, message_box.show(.{
        .flags = .{ .@"error" = true, .buttons_right_to_left = true },
        .window = window,
        .title = "zplatform",
        .message = "a message box test",
        .buttons = &buttons,
        .color_scheme = &scheme,
    }));
    try expectNoDialog();
    try expectError(error.SdlFailed, message_box.showSimple(.{}, "zplatform", "a message box test", window));
}

test "the flags reach SDL as SDL's bits" {
    try headless.setUp();
    try expectEqual(c.messagebox.SDL_MESSAGEBOX_ERROR, @backingInt(message_box.Flags{ .@"error" = true }));
    try expectEqual(c.messagebox.SDL_MESSAGEBOX_BUTTONS_RIGHT_TO_LEFT, @backingInt(message_box.Flags{ .buttons_right_to_left = true }));
    try expectEqual(c.messagebox.SDL_MESSAGEBOX_BUTTON_ESCAPEKEY_DEFAULT, @backingInt(message_box.ButtonFlags{ .escapekey_default = true }));
    try expectEqual(@as(usize, c.messagebox.SDL_MESSAGEBOX_COLOR_COUNT), @typeInfo(@FieldType(message_box.ColorScheme, "colors")).array.len);
}
