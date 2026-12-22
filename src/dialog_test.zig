const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const callback = @import("callback.zig");
const dialog = @import("dialog.zig");
const dialog_parent = @import("dialog/parent.zig");
const err = @import("error.zig");
const hints = @import("hints.zig");
const init = @import("init.zig");
const memory = @import("memory.zig");
const video = @import("video.zig");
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
    try hints.setWithPriority(c.hints.SDL_HINT_FILE_DIALOG_DRIVER, "none", .override);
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
    try expectEqual(@as(usize, 2), unknown.paths.len);
    try expectEqualStrings("/a/one.txt", std.mem.span(unknown.paths[0]));
    try expectEqualStrings("/b/two.txt", std.mem.span(unknown.paths[1]));
    try expectEqual(@as(?usize, null), unknown.filter);
    try expectEqual(@as(?usize, 0), Selection.fromRaw(&two, 0).chosen.filter);
    try expectEqual(@as(?usize, 3), Selection.fromRaw(&two, 3).chosen.filter);
}

test "a filter SDL refuses is a failure the context gets once" {
    try headless.setUp();
    try refuseDialogs();
    defer allowDialogs();
    const live = callback.live();

    var open: Answers = .{};
    try dialog.showOpenFile(&open, null, &refused, null, true);
    try open.expectFailed("Invalid character in pattern", live);

    var save: Answers = .{};
    try dialog.showSaveFile(&save, null, &refused, "untitled.png");
    try save.expectFailed("Invalid character in pattern", live);

    for ([_]dialog.FileDialogType{ .openfile, .savefile, .openfolder }) |kind| {
        var with: Answers = .{};
        try dialog.showFileWithProperties(kind, &with, .{
            .filters = &refused,
            .location = "untitled.png",
            .many = true,
            .title = "A title",
            .accept = "Yes",
            .cancel = "No",
        });
        try with.expectFailed("Invalid character in pattern", live);
    }

    // An extension left out between two.
    var gap: Answers = .{};
    try dialog.showOpenFile(&gap, null, &.{.{ .name = "Images", .pattern = "png;;jpg" }}, null, false);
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
        try expectError(error.EmptyFilter, dialog.showOpenFile(&answers, null, &filters, null, false));
        try expectError(error.EmptyFilter, dialog.showSaveFile(&answers, null, &filters, null));
        try expectError(error.EmptyFilter, dialog.showFileWithProperties(.openfile, &answers, .{ .filters = &filters }));
    }
    try expectEqual(@as(usize, 0), answers.calls);
    try expectEqual(live, callback.live());
}

test "a folder dialog that cannot be shown is a failure the context gets once" {
    try headless.requireSeam();
    try refuseDialogs();
    defer allowDialogs();
    const live = callback.live();
    // The first pays for what SDL sets up once.
    var first: Answers = .{};
    try dialog.showOpenFolder(&first, null, null, true);
    const blocks = memory.counts().live;

    var answers: Answers = .{};
    try dialog.showOpenFolder(&answers, null, null, true);
    try answers.expectFailed("File dialog driver unsupported", live);
    // The record of the dialog is freed.
    try expectEqual(blocks, memory.counts().live);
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
    const parent = try windows.popup(above, 0, 0, 32, 32, .{});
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
    const blocks = memory.counts().live;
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
    try expectEqual(blocks, memory.counts().live);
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
    try dialog.showOpenFile(&open, all[1], &filters, null, false);
    var save: Holds = .{ .windows = all };
    try dialog.showSaveFile(&save, all[1], &filters, null);
    var folder: Holds = .{ .windows = all };
    try dialog.showOpenFolder(&folder, all[1], null, false);
    var with: Holds = .{ .windows = all };
    try dialog.showFileWithProperties(.openfile, &with, .{ .window = all[1] });
    for ([_]*const Holds{ &open, &save, &folder, &with }) |holds| {
        try expectEqual(both, holds.held orelse return error.NotAnswered);
        try expectEqual(none, holds.now());
    }
}
