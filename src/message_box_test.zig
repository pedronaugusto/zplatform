const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const environment = @import("environment.zig");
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
// every check that comes before. One test asks for Wayland's dialog, which is
// a program, and puts a script in that program's place.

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

test "a text that is not UTF-8 is refused, whichever it is" {
    try headless.setUp();
    const cut = "cut \xe2\x9c";
    const box: message_box.MessageBox = .{ .title = "zplatform", .message = "a message box test", .buttons = &buttons };
    var titled = box;
    titled.title = cut;
    try expectError(error.InvalidUtf8, message_box.show(titled));
    var told = box;
    told.message = cut;
    try expectError(error.InvalidUtf8, message_box.show(told));
    var labelled = box;
    labelled.buttons = &.{ buttons[0], .{ .buttonID = 3, .text = cut } };
    try expectError(error.InvalidUtf8, message_box.show(labelled));
    // No label is a string AppKit makes of null, which ends the program.
    labelled.buttons = &.{ buttons[0], .{ .buttonID = 4, .text = null } };
    try expectError(error.SdlFailed, message_box.show(labelled));
    try expect(std.mem.find(u8, err.lastError(), "button 4 has no label") != null);
    try expectError(error.InvalidUtf8, message_box.showSimple(.{ .information = true }, cut, "message", null));
    try expectError(error.InvalidUtf8, message_box.showSimple(.{ .information = true }, "title", cut, null));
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

/// A variable of the process, set for a test and put back by `restore`.
const Variable = struct {
    name: [:0]const u8,
    before: ?[:0]u8,

    fn set(name: [:0]const u8, value: [:0]const u8) !Variable {
        const now = environment.getenvUnsafe(name);
        const before = if (now) |text| try std.testing.allocator.dupeSentinel(u8, text, 0) else null;
        errdefer if (before) |text| std.testing.allocator.free(text);
        try environment.setenvUnsafe(name, value, true);
        return .{ .name = name, .before = before };
    }

    fn restore(self: Variable) void {
        if (self.before) |text| {
            environment.setenvUnsafe(self.name, text, true) catch @panic("a variable was not put back");
            std.testing.allocator.free(text);
        } else environment.unsetenvUnsafe(self.name) catch @panic("a variable was not put back");
    }
};

test "a box closed without a button answers with the Escape button, or -1" {
    try headless.setUp();
    if (builtin.target.os.tag != .linux or builtin.target.abi.isAndroid()) return error.SkipZigTest;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    // On Wayland SDL shows a box through zenity, which prints the button's
    // label, or nothing when its window is closed. SDL names an "OK" button of
    // its own in one argument, and one it is given in two.
    try tmp.dir.writeFile(std.testing.io, .{
        .sub_path = "zenity",
        .data =
        \\#!/bin/sh
        \\if [ "$1" = --version ]; then echo 4.0.1; exit 0; fi
        \\for argument in "$@"; do
        \\  if [ "$argument" = --extra-button=OK ]; then exit 255; fi
        \\done
        \\exit 1
        \\
        ,
        .flags = .{ .permissions = .executable_file },
    });
    var buffer: [128]u8 = undefined;
    const path = try Variable.set("PATH", try std.mem.printSentinel(&buffer, ".zig-cache/tmp/{s}", .{tmp.sub_path}, 0));
    defer path.restore();
    const display = try Variable.set("WAYLAND_DISPLAY", "zplatform-none");
    defer display.restore();
    if (!c.hints.SDL_SetHintWithPriority(c.hints.SDL_HINT_VIDEO_DRIVER, "wayland", c.hints.SDL_HINT_OVERRIDE)) return error.SdlFailed;
    defer headless.applyHints() catch @panic("the headless drivers were not selected again");

    var box: message_box.MessageBox = .{ .title = "zplatform", .message = "a message box test", .buttons = &buttons };
    try expectEqual(2, try message_box.show(box));
    box.buttons = buttons[0..1];
    try expectEqual(-1, try message_box.show(box));
    // SDL is given the "OK" button of a box of none.
    box.buttons = &.{};
    try expectEqual(-1, try message_box.show(box));
}

test "the flags reach SDL as SDL's bits" {
    try headless.setUp();
    try expectEqual(c.messagebox.SDL_MESSAGEBOX_ERROR, @backingInt(message_box.Flags{ .@"error" = true }));
    try expectEqual(c.messagebox.SDL_MESSAGEBOX_BUTTONS_RIGHT_TO_LEFT, @backingInt(message_box.Flags{ .buttons_right_to_left = true }));
    try expectEqual(c.messagebox.SDL_MESSAGEBOX_BUTTON_ESCAPEKEY_DEFAULT, @backingInt(message_box.ButtonFlags{ .escapekey_default = true }));
    try expectEqual(@as(usize, c.messagebox.SDL_MESSAGEBOX_COLOR_COUNT), @typeInfo(@FieldType(message_box.ColorScheme, "colors")).array.len);
}
