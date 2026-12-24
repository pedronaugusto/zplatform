const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const callback = @import("callback.zig");
const dialog = @import("dialog.zig");
const dialog_options = @import("dialog/options.zig");
const dialog_parent = @import("dialog/parent.zig");
const err = @import("error.zig");
const hints = @import("hints.zig");
const init = @import("init.zig");
const properties = @import("properties.zig");
const video = @import("video.zig");
const creation_properties = @import("testing/creation_properties.zig");
const headless = @import("testing/headless.zig");
const windows = @import("testing/windows.zig");

const Selection = dialog.Selection;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

/// Makes SDL refuse every dialog, or skips the test. SDL has no driver that
/// shows none, so each test that calls a `show` function calls this first,
/// and no fault in a wrapper can put a dialog on a screen. It must be undone
/// with `allowDialogs`.
///
/// On macOS and Windows a named driver is refused at every call, after the
/// filters are checked and before anything is shown. On Linux the name stops
/// only the search for a driver, and SDL searches again whenever the hint
/// changes (`SDL_unixdialog.c:65`), so in a process whose hints other tests
/// reset it proves nothing: there `show` runs only in the death tests, each
/// in a process of its own.
fn refuseDialogs() !void {
    switch (builtin.target.os.tag) {
        .macos, .windows => {},
        else => return error.SkipZigTest,
    }
    try hints.set(c.hints.SDL_HINT_FILE_DIALOG_DRIVER, "none", .{ .priority = .override });
    try expectEqualStrings("none", hints.get(c.hints.SDL_HINT_FILE_DIALOG_DRIVER) orelse return error.HintNotSet);
}

fn allowDialogs() void {
    hints.reset(c.hints.SDL_HINT_FILE_DIALOG_DRIVER) catch {};
}

/// Notes each answer.
const Answers = struct {
    calls: usize = 0,
    failures: usize = 0,
    /// The registrations live when the answer came.
    live: ?usize = null,
    message: [256]u8 = undefined,
    message_len: usize = 0,

    pub fn chosen(self: *Answers, selection: Selection) void {
        self.calls += 1;
        if (selection == .failed) self.failures += 1;
        self.live = callback.live();
        self.message_len = err.copyLastError(&self.message).len;
    }

    /// Fails unless there was one answer, a failure whose message contains
    /// `needle`, with the registration already ended.
    fn expectFailed(self: *const Answers, needle: []const u8, live_before: ?usize) !void {
        try expectEqual(@as(usize, 1), self.calls);
        try expectEqual(@as(usize, 1), self.failures);
        try expect(std.mem.find(u8, self.message[0..self.message_len], needle) != null);
        try expectEqual(live_before, self.live);
        try expectEqual(live_before, callback.live());
    }
};

/// Filters SDL refuses, after one it takes.
const refused = [_]dialog.FileFilter{
    .{ .name = "Every file", .pattern = "*" },
    .{ .name = "A glob, not an extension", .pattern = "*.png" },
};

test "an answer is a failure, a cancel or the paths, by SDL's three shapes" {
    try headless.setUp();
    try expect(Selection.fromRaw(null, -1) == .failed);
    try expect(Selection.fromRaw(null, 0) == .failed);

    const none = [_:null]?[*:0]const u8{};
    try expect(Selection.fromRaw(&none, -1) == .cancelled);
    try expect(Selection.fromRaw(&none, 1) == .cancelled);

    const two = [_:null]?[*:0]const u8{ "/a/one.txt", "/b/two.txt" };
    const unknown = Selection.fromRaw(&two, -1).chosen;
    try expectEqual(@as(usize, 2), unknown.paths.len());
    try expectEqualStrings("/a/one.txt", unknown.paths.at(0));
    try expectEqualStrings("/b/two.txt", unknown.paths.at(1));
    try expectEqual(@as(?usize, null), unknown.filter);
    try expectEqual(@as(?usize, 0), Selection.fromRaw(&two, 0).chosen.filter);
    try expectEqual(@as(?usize, 3), Selection.fromRaw(&two, 3).chosen.filter);
}

test "a dialog's options are SDL's properties" {
    try headless.setUp();
    // safe: only the pointer is stored; no window lives there, and nothing reads through it.
    const window: *video.Window = @ptrFromInt(@alignOf(usize));
    const filters = [_]dialog.FileFilter{ refused[0], .{ .name = "Images", .pattern = "png" } };
    const checked: dialog_options.Filters = try .check(&filters);

    const props = try properties.Properties.create();
    defer props.destroy();
    const open: dialog.OpenFileOptions = .{
        .window = window,
        .filters = &filters,
        .location = "untitled.png",
        .many = true,
        .title = "A title",
        .accept = "Yes",
        .cancel = "No",
    };
    try dialog_options.write(open, checked, props);
    try expect(props.get(.SDL_PROP_FILE_DIALOG_FILTERS_POINTER, null) == @as(?*anyopaque, @constCast(&filters)));
    try expectEqual(@as(i64, 2), props.get(.SDL_PROP_FILE_DIALOG_NFILTERS_NUMBER, 0));
    try expect(props.get(.SDL_PROP_FILE_DIALOG_WINDOW_POINTER, null) == @as(?*anyopaque, window.toRaw()));
    try expectEqualStrings("untitled.png", props.get(.SDL_PROP_FILE_DIALOG_LOCATION_STRING, null).?);
    try expect(props.get(.SDL_PROP_FILE_DIALOG_MANY_BOOLEAN, false));
    try expectEqualStrings("A title", props.get(.SDL_PROP_FILE_DIALOG_TITLE_STRING, null).?);
    try expectEqualStrings("Yes", props.get(.SDL_PROP_FILE_DIALOG_ACCEPT_STRING, null).?);
    try expectEqualStrings("No", props.get(.SDL_PROP_FILE_DIALOG_CANCEL_STRING, null).?);

    // The other two write the fields they share the same way.
    inline for (.{
        dialog.SaveFileOptions{ .window = window, .filters = &filters, .location = "there", .title = "A title", .accept = "Yes", .cancel = "No" },
        dialog.OpenFolderOptions{ .window = window, .location = "there", .many = true, .title = "A title", .accept = "Yes", .cancel = "No" },
    }) |options| {
        const group = try properties.Properties.create();
        defer group.destroy();
        const is_save = @TypeOf(options) == dialog.SaveFileOptions;
        try dialog_options.write(options, if (is_save) checked else .none, group);
        try expectEqual(@as(i64, if (is_save) 2 else 0), group.get(.SDL_PROP_FILE_DIALOG_NFILTERS_NUMBER, 0));
        try expectEqual(!is_save, group.get(.SDL_PROP_FILE_DIALOG_MANY_BOOLEAN, false));
        try expect(group.get(.SDL_PROP_FILE_DIALOG_WINDOW_POINTER, null) == @as(?*anyopaque, window.toRaw()));
        try expectEqualStrings("there", group.get(.SDL_PROP_FILE_DIALOG_LOCATION_STRING, null).?);
        try expectEqualStrings("A title", group.get(.SDL_PROP_FILE_DIALOG_TITLE_STRING, null).?);
        try expectEqualStrings("Yes", group.get(.SDL_PROP_FILE_DIALOG_ACCEPT_STRING, null).?);
        try expectEqualStrings("No", group.get(.SDL_PROP_FILE_DIALOG_CANCEL_STRING, null).?);
    }

    // A dialog left as it is asks for nothing.
    const empty = try properties.Properties.create();
    defer empty.destroy();
    try dialog_options.write(dialog.OpenFileOptions{}, .none, empty);
    try dialog_options.write(dialog.SaveFileOptions{}, .none, empty);
    try dialog_options.write(dialog.OpenFolderOptions{}, .none, empty);
    try creation_properties.expectOnly(empty, &.{});
}

test "a filter SDL refuses is a failure the context gets once" {
    try headless.setUp();
    try refuseDialogs();
    defer allowDialogs();
    const live = callback.live();

    var open: Answers = .{};
    try dialog.showOpenFile(.{ .filters = &refused, .many = true }, &open);
    try open.expectFailed("Invalid character in pattern", live);

    var save: Answers = .{};
    try dialog.showSaveFile(.{ .filters = &refused, .location = "untitled.png" }, &save);
    try save.expectFailed("Invalid character in pattern", live);

    // An extension left out between two.
    var gap: Answers = .{};
    try dialog.showOpenFile(.{ .filters = &.{.{ .name = "Images", .pattern = "png;;jpg" }} }, &gap);
    try gap.expectFailed("Empty pattern not allowed", live);
}

test "a filter with no name or pattern never reaches SDL" {
    try headless.setUp();
    try refuseDialogs();
    defer allowDialogs();
    const live = callback.live();
    var answers: Answers = .{};
    const cases = [_]dialog.FileFilter{
        .{ .name = "Nothing", .pattern = "" },
        .{ .name = "Nothing", .pattern = null },
        .{ .name = null, .pattern = "png" },
    };
    for (cases) |case| {
        // After one SDL takes, which must not hide it.
        const filters = [_]dialog.FileFilter{ refused[0], case };
        try expectError(error.EmptyFilter, dialog.showOpenFile(.{ .filters = &filters }, &answers));
        try expectError(error.EmptyFilter, dialog.showSaveFile(.{ .filters = &filters }, &answers));
    }
    try expectEqual(@as(usize, 0), answers.calls);
    try expectEqual(live, callback.live());
}

test "a save dialog's file name that is not UTF-8 never reaches the desktop portal" {
    try headless.setUp();
    if (builtin.target.os.tag != .linux) return error.SkipZigTest;
    try refuseDialogs();
    defer allowDialogs();
    var answers: Answers = .{};
    try expectError(error.InvalidUtf8, dialog.showSaveFile(.{ .location = "/tmp/caf\xe9.txt" }, &answers));
    try expectError(error.InvalidUtf8, dialog.showSaveFile(.{ .location = "caf\xe9.txt" }, &answers));
    try expectEqual(@as(usize, 0), answers.calls);
    // A folder of any bytes is passed as bytes, and so is a file to open.
    try dialog.showSaveFile(.{ .location = "/tmp/caf\xe9/a.txt" }, &answers);
    try dialog.showOpenFile(.{ .location = "/tmp/caf\xe9.txt" }, &answers);
    try expectEqual(@as(usize, 2), answers.failures);
}

test "a text that is not UTF-8 never reaches SDL, a folder's location on macOS alone" {
    try headless.setUp();
    try refuseDialogs();
    defer allowDialogs();
    const live = callback.live();
    const cut = "cut \xe2\x9c";
    var answers: Answers = .{};
    try expectError(error.InvalidUtf8, dialog.showOpenFile(.{ .title = cut }, &answers));
    try expectError(error.InvalidUtf8, dialog.showSaveFile(.{ .accept = cut }, &answers));
    try expectError(error.InvalidUtf8, dialog.showOpenFolder(.{ .cancel = cut }, &answers));
    const filters = [_]dialog.FileFilter{.{ .name = cut, .pattern = "png" }};
    try expectError(error.InvalidUtf8, dialog.showOpenFile(.{ .filters = &filters }, &answers));
    try expectEqual(@as(usize, 0), answers.calls);
    try expectEqual(live, callback.live());

    const here: dialog.OpenFolderOptions = .{ .location = cut };
    if (builtin.target.os.tag == .macos) {
        try expectError(error.InvalidUtf8, dialog.showOpenFolder(here, &answers));
        try expectEqual(@as(usize, 0), answers.calls);
    } else {
        try dialog.showOpenFolder(here, &answers);
        try expectEqual(@as(usize, 1), answers.failures);
    }
}

test "a folder dialog that cannot be shown is a failure the context gets once" {
    try headless.requireSeam();
    try refuseDialogs();
    defer allowDialogs();
    const live = callback.live();
    // The first pays for what SDL sets up once.
    var first: Answers = .{};
    try dialog.showOpenFolder(.{ .many = true }, &first);
    const blocks = headless.counts().live;

    var answers: Answers = .{};
    try dialog.showOpenFolder(.{ .many = true, .title = "A title", .accept = "Yes", .cancel = "No" }, &answers);
    try answers.expectFailed("File dialog driver unsupported", live);
    // The record of the dialog is freed, and so are its options.
    try expectEqual(blocks, headless.counts().live);
}

/// Notes, inside `chosen`, whether each window may be destroyed.
const Holds = struct {
    windows: [3]*video.Window,
    held: ?[3]bool = null,

    pub fn chosen(self: *Holds, _: Selection) void {
        self.held = self.now();
    }

    fn now(self: *const Holds) [3]bool {
        var held: [3]bool = undefined;
        for (self.windows, &held) |window, *slot| slot.* = dialog_parent.holds(window.toRaw());
        return held;
    }
};

/// A window, a child of it, and one of neither: what `Holds` asks about.
fn openWindows() ![3]*video.Window {
    const above = try windows.create("above", 64, 64, .{});
    errdefer above.destroy();
    // An ordinary window with a parent. The offscreen driver has no popups.
    const parent = try windows.child(above, 32, 32);
    try expectEqual(@as(?*video.Window, above), parent.getParent());
    return .{ above, parent, try windows.create("other", 64, 64, .{}) };
}

test "a dialog holds its parent window and the ones above it until it is answered" {
    try headless.requireSeam();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(.{ .video = true });
    const all = try openWindows();
    defer {
        all[2].destroy();
        all[0].destroy();
    }
    const holds: Holds = .{ .windows = all };
    const none: [3]bool = @splat(false);
    const both = [3]bool{ true, true, false };
    try expectEqual(none, holds.now());

    // The record alone, step by step: no dialog is asked for.
    var context: u8 = 0;
    const blocks = headless.counts().live;
    const first = dialog_parent.open(&context, all[1].toRaw()) orelse return error.OutOfMemory;
    try expectEqual(both, holds.now());
    dialog_parent.shown(first);
    try expectEqual(if (dialog_parent.used_while_waiting) both else none, holds.now());

    // Two at once: either holds the window, and each ends alone.
    const second = dialog_parent.open(&context, all[1].toRaw()) orelse return error.OutOfMemory;
    const orphan = dialog_parent.open(&context, null) orelse return error.OutOfMemory;
    dialog_parent.answering(first);
    dialog_parent.end(second);
    // Gone already, as when the answer comes before `show` returns.
    dialog_parent.shown(second);
    try expectEqual(both, holds.now());
    // `show` returning after the answer began does not let go.
    dialog_parent.shown(first);
    try expectEqual(both, holds.now());
    dialog_parent.end(first);
    try expectEqual(none, holds.now());
    dialog_parent.end(orphan);
    try expectEqual(blocks, headless.counts().live);
}

test "the parent of a dialog is held inside chosen, and let go after it" {
    try headless.setUp();
    try refuseDialogs();
    defer allowDialogs();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(.{ .video = true });
    const all = try openWindows();
    defer {
        all[2].destroy();
        all[0].destroy();
    }
    const both = [3]bool{ true, true, false };
    const none: [3]bool = @splat(false);
    const filters = [_]dialog.FileFilter{.{ .name = "Images", .pattern = "png" }};

    var open: Holds = .{ .windows = all };
    try dialog.showOpenFile(.{ .window = all[1], .filters = &filters }, &open);
    var save: Holds = .{ .windows = all };
    try dialog.showSaveFile(.{ .window = all[1], .filters = &filters }, &save);
    var folder: Holds = .{ .windows = all };
    try dialog.showOpenFolder(.{ .window = all[1] }, &folder);
    for ([_]*const Holds{ &open, &save, &folder }) |holds| {
        try expectEqual(both, holds.held orelse return error.NotAnswered);
        try expectEqual(none, holds.now());
    }
}
