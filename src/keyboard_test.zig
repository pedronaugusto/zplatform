const std = @import("std");
const c = @import("c.zig");
const events = @import("events.zig");
const init = @import("init.zig");
const keyboard = @import("keyboard.zig");
const properties = @import("properties.zig");
const video = @import("video.zig");
const err = @import("error.zig");
const text_input = @import("keyboard/text_input.zig");
const allocation = @import("testing/allocation.zig");
const creation_properties = @import("testing/creation_properties.zig");
const headless = @import("testing/headless.zig");
const windows = @import("testing/windows.zig");

const Event = events.Event;
const Keycode = keyboard.Keycode;
const Keymod = keyboard.Keymod;
const Scancode = keyboard.Scancode;
const Window = video.Window;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const stop: init.InitFlags = .{ .video = true };

/// Starts video and opens a window; `finish` closes it and stops video.
fn start() !*Window {
    try headless.setUp();
    try init.init(stop);
    errdefer init.quitSubSystem(stop);
    return windows.create("zplatform keyboard test", 160, 120, .{});
}

fn finish(window: *Window) void {
    window.destroy();
    init.quitSubSystem(stop);
}

/// A window no SDL call created; SDL refuses it without reading through it.
fn invalidWindow() *Window {
    // safe: a pointer SDL looks up and never reads through; no window lives there.
    return @ptrFromInt(@alignOf(usize));
}

test "modifier sets are SDL's bits, and the either-side tests read both" {
    try headless.setUp();
    const pairs = [_]struct { Keymod, c.keycode.SDL_Keymod }{
        .{ .{ .lshift = true }, c.keycode.SDL_KMOD_LSHIFT },
        .{ .{ .level5 = true }, c.keycode.SDL_KMOD_LEVEL5 },
        .{ .{ .rctrl = true }, c.keycode.SDL_KMOD_RCTRL },
        .{ .{ .ralt = true }, c.keycode.SDL_KMOD_RALT },
        .{ .{ .lgui = true, .rgui = true }, c.keycode.SDL_KMOD_GUI },
        .{ .{ .scroll = true }, c.keycode.SDL_KMOD_SCROLL },
        .{ .{}, c.keycode.SDL_KMOD_NONE },
    };
    for (pairs) |pair| try expectEqual(pair[1], @backingInt(pair[0]));
    const right: Keymod = .{ .rshift = true, .rctrl = true, .ralt = true, .rgui = true };
    try expect(right.shift() and right.ctrl() and right.alt() and right.gui());
    const none: Keymod = .{ .caps = true, .num = true };
    try expect(!none.shift() and !none.ctrl() and !none.alt() and !none.gui());
}

test "scancodes and keycodes are SDL's values" {
    try headless.setUp();
    try expectEqual(c.scancode.SDL_SCANCODE_A, @backingInt(Scancode.a));
    try expectEqual(c.scancode.SDL_SCANCODE_RETURN, @backingInt(Scancode.@"return"));
    try expectEqual(c.scancode.SDL_SCANCODE_1, @backingInt(Scancode.@"1"));
    try expectEqual(@as(usize, 512), Scancode.count);
    try expectEqual(c.scancode.SDL_SCANCODE_RESERVED, @backingInt(Scancode.reserved));
    try expectEqual(c.keycode.SDLK_A, @backingInt(Keycode.a));
    try expectEqual(@as(u32, 'a'), @backingInt(Keycode.a));
    try expectEqual(c.keycode.SDLK_LEFT_TAB, @backingInt(Keycode.left_tab));
    try expectEqual(c.keycode.SDLK_F1, @backingInt(Keycode.fromScancode(.f1)));
    try expect(@backingInt(Keycode.f1) & Keycode.scancode_mask != 0);
    try expect(@backingInt(Keycode.lmeta) & Keycode.extended_mask != 0);
}

test "keys convert between position and symbol, and back from their names" {
    try headless.setUp();
    try expectEqual(Keycode.a, Scancode.a.getKey(.{}, false));
    try expectEqual(Keycode.@"return", Scancode.@"return".getKey(.{}, true));
    const stroke = Keycode.a.getScancode().?;
    try expectEqual(Scancode.a, stroke.scancode);
    try expectEqual(Keymod{}, stroke.modstate);
    try expectEqual(@as(?keyboard.Keystroke, null), Keycode.unknown.getScancode());

    try expectEqualStrings("Return", Scancode.@"return".getName());
    try expectEqualStrings("", Scancode.unknown.getName());
    try expectEqualStrings("", @as(Scancode, @fromBackingInt(9999)).getName());
    try expectEqual(Scancode.@"return", Scancode.getFromName("return").?);
    try expectEqual(@as(?Scancode, null), Scancode.getFromName("no such key"));
    try expect(std.mem.find(u8, err.lastError(), "name") != null);

    try expectEqualStrings("A", try Keycode.a.getName());
    try expectEqualStrings("Return", try Keycode.@"return".getName());
    try expectEqualStrings("", try Keycode.unknown.getName());
    try expectEqual(Keycode.a, Keycode.getFromName("A").?);
    try expectEqual(Keycode.space, Keycode.getFromName("Space").?);
    try expectEqual(@as(?Keycode, null), Keycode.getFromName("no such key"));
}

test "a position takes a name of the app's own, and refuses one past the count" {
    try headless.setUp();
    const name: [:0]const u8 = "zplatform key";
    const position: Scancode = .international9;
    const before = position.getName();
    try position.setName(name);
    try expectEqualStrings(name, position.getName());
    try expectEqual(position, Scancode.getFromName(name).?);
    try position.setName(if (before.len == 0) "" else before);
    try expectError(error.SdlFailed, @as(Scancode, @fromBackingInt(Scancode.count)).setName(name));
}

test "the keyboard state is SDL's array of every scancode, and modifiers read back as set" {
    try headless.setUp();
    const state = keyboard.getState();
    try expectEqual(Scancode.count, state.keys.len);
    try expectEqual(state.keys.ptr, keyboard.getState().keys.ptr);
    try expect(!state.isPressed(.a));
    try expect(!state.isPressed(@fromBackingInt(Scancode.count + 3)));

    const saved = keyboard.getModState();
    defer keyboard.setModState(saved);
    keyboard.setModState(.{ .lctrl = true, .caps = true });
    try expectEqual(Keymod{ .lctrl = true, .caps = true }, keyboard.getModState());
}

test "keyboards list, report focus, and name only the keyboards SDL knows" {
    try headless.setUp();
    const window = try start();
    defer finish(window);
    _ = keyboard.has();
    const list = try keyboard.getKeyboards();
    defer list.deinit();
    for (list.items) |id| _ = try id.getName();
    try expectError(error.SdlFailed, @as(keyboard.Id, @fromBackingInt(0xdead)).getName());
    try expect(std.mem.find(u8, err.lastError(), "not found") != null or err.lastError().len > 0);
    _ = keyboard.getFocus();
    keyboard.reset();
}

test "text input starts and stops per window, with its options, and keeps its area" {
    try headless.setUp();
    const window = try start();
    defer finish(window);
    try expect(!keyboard.textInputActive(window));
    try keyboard.startTextInput(window, .{});
    try expect(keyboard.textInputActive(window));
    try keyboard.stopTextInput(window);
    try expect(!keyboard.textInputActive(window));

    try keyboard.startTextInput(window, .{
        .input_type = .number,
        .capitalization = .none,
        .autocorrect = false,
        .multiline = false,
        .android_input_type = 2,
    });
    try expect(keyboard.textInputActive(window));
    try keyboard.clearComposition(window);
    try keyboard.stopTextInput(window);

    try keyboard.setTextInputArea(window, .{ .x = 10, .y = 20, .w = 100, .h = 16 }, 7);
    const area = try keyboard.getTextInputArea(window);
    try expectEqual(@as(c_int, 10), area.rect.x);
    try expectEqual(@as(c_int, 16), area.rect.h);
    try expectEqual(@as(c_int, 7), area.cursor);
    try keyboard.setTextInputArea(window, null, 3);
    const cleared = try keyboard.getTextInputArea(window);
    try expectEqual(@as(c_int, 0), cleared.rect.w);
    try expectEqual(@as(c_int, 0), cleared.cursor);

    try expect(!keyboard.hasScreenKeyboardSupport());
    try expect(!keyboard.screenKeyboardShown(window));
}

test "text input options are SDL's properties, each written only when it is set" {
    try headless.setUp();
    const props = try properties.Properties.create();
    defer props.destroy();
    try expect(text_input.isUnset(.{}));
    try text_input.write(.{}, props);
    try creation_properties.expectOnly(props, &.{});

    const all: keyboard.TextInputOptions = .{
        .input_type = .text_email,
        .capitalization = .letters,
        .autocorrect = false,
        .multiline = false,
        .android_input_type = 2,
    };
    try expect(!text_input.isUnset(all));
    try text_input.write(all, props);
    try expectEqual(@as(i64, c.keyboard.SDL_TEXTINPUT_TYPE_TEXT_EMAIL), props.get(.SDL_PROP_TEXTINPUT_TYPE_NUMBER, -1));
    try expectEqual(@as(i64, c.keyboard.SDL_CAPITALIZE_LETTERS), props.get(.SDL_PROP_TEXTINPUT_CAPITALIZATION_NUMBER, -1));
    try expect(!props.get(.SDL_PROP_TEXTINPUT_AUTOCORRECT_BOOLEAN, true));
    try expect(!props.get(.SDL_PROP_TEXTINPUT_MULTILINE_BOOLEAN, true));
    try expectEqual(@as(i64, 2), props.get(.SDL_PROP_TEXTINPUT_ANDROID_INPUTTYPE_NUMBER, 0));

    // One set to what SDL does anyway is still set.
    try expect(!text_input.isUnset(.{ .input_type = .text }));
}

/// Starts and stops text input with no options.
const PlainTextInput = struct {
    window: *Window,

    pub fn run(self: PlainTextInput) !void {
        try keyboard.startTextInput(self.window, .{});
        try keyboard.stopTextInput(self.window);
    }
};

test "text input without options makes no group of properties" {
    try headless.requireSeam();
    const window = try start();
    defer finish(window);
    try allocation.expectNone(PlainTextInput{ .window = window });
}

test "the text input calls fail on a window SDL does not know" {
    try headless.setUp();
    const window = try start();
    defer finish(window);
    const bad = invalidWindow();
    try expectError(error.SdlFailed, keyboard.startTextInput(bad, .{}));
    try expectError(error.SdlFailed, keyboard.startTextInput(bad, .{ .autocorrect = false }));
    try expectError(error.SdlFailed, keyboard.stopTextInput(bad));
    try expectError(error.SdlFailed, keyboard.clearComposition(bad));
    try expectError(error.SdlFailed, keyboard.setTextInputArea(bad, null, 0));
    try expectError(error.SdlFailed, keyboard.getTextInputArea(bad));
    try expect(!keyboard.textInputActive(bad));
    try expect(!keyboard.screenKeyboardShown(bad));
}

test "an input method's composition and candidates, pushed, read back whole" {
    try headless.setUp();
    try init.init(.{ .events = true });
    defer init.quitSubSystem(.{ .events = true });
    events.flush(.all);

    var editing: Event = .zero;
    editing.edit = .{
        .type = .text_editing,
        .reserved = 0,
        .timestamp = .fromRaw(1),
        .windowID = @fromBackingInt(7),
        .text = "\xe3\x81\x8b\xe3\x82\x93\xe3\x81\x98",
        .start = 1,
        .length = 1,
    };
    try events.push(&editing);

    const words = [_]?[*:0]const u8{ "\xe6\xbc\xa2\xe5\xad\x97", "\xe6\x84\x9f\xe3\x81\x98", "\xe5\xb9\xb9\xe4\xba\x8b" };
    var candidates: Event = .zero;
    candidates.edit_candidates = .{
        .type = .text_editing_candidates,
        .reserved = 0,
        .timestamp = .fromRaw(1),
        .windowID = @fromBackingInt(7),
        .candidates = &words,
        .num_candidates = words.len,
        .selected_candidate = 2,
        .horizontal = false,
        .padding1 = 0,
        .padding2 = 0,
        .padding3 = 0,
    };
    try events.push(&candidates);

    var buffer: [4]Event = undefined;
    events.pump();
    const got = try events.take(&buffer, .all);
    try expectEqual(@as(usize, 2), got.len);
    switch (got[0].kind()) {
        .text_editing => |edit| {
            try expectEqual(@as(video.WindowId, @fromBackingInt(7)), edit.windowID);
            try expectEqualStrings("\xe3\x81\x8b\xe3\x82\x93\xe3\x81\x98", edit.getText());
            try expectEqual(events.Selection{ .start = 1, .length = 1 }, edit.getSelection().?);
            const bytes = edit.getSelectionBytes().?;
            try expectEqualStrings("\xe3\x82\x93", edit.getText()[bytes.start..bytes.end]);
        },
        else => return error.TestUnexpectedResult,
    }
    switch (got[1].kind()) {
        .text_editing_candidates => |edit| {
            const list = edit.getCandidates();
            try expectEqual(@as(usize, 3), list.len());
            for (words, 0..) |word, i| try expectEqualStrings(std.mem.span(word.?), list.at(i));
            try expectEqual(@as(?usize, 2), edit.getSelected());
            try expect(!edit.horizontal);
        },
        else => return error.TestUnexpectedResult,
    }
}
