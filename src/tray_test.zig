//! No test makes a tray: `SDL_CreateTray` puts an icon in the menu bar or
//! the notification area of whoever runs it, on every backend. Instead:
//!
//! - the refusals of `create` are tested where SDL itself would also refuse
//!   before it shows anything, so that no fault in the wrapper can show one;
//! - the records are tested on addresses that stand for SDL's objects;
//! - calls that SDL refuses for such an address, and a click on such an
//!   entry, run on every system;
//! - on macOS and Windows SDL's own menu code runs on a menu that is in no
//!   tray (`Fixture`), and so is on no screen.
//!
//! On Linux every other menu call needs GTK and a display, and none is
//! tested.

const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const hints = @import("hints.zig");
const init = @import("init.zig");
const render = @import("render.zig");
const target = @import("target.zig");
const tray = @import("tray.zig");
const tray_record = @import("tray/record.zig");
const Surface = @import("surface.zig").Surface;
const headless = @import("testing/headless.zig");

const Entry = tray.Entry;
const Menu = tray.Menu;
const Tray = tray.Tray;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const macos = builtin.target.os.tag == .macos;
const windows = builtin.target.os.tag == .windows;

/// Zeros in the place of one of SDL's structs, larger than any of them (a
/// Windows entry holds a 4,096-byte label), which is how SDL's own begin:
/// it allocates each with `SDL_calloc`.
const Blank = [8192]u8;

fn blank() Blank {
    return @splat(0);
}

const Blanks = struct {
    tray: Blank align(16) = blank(),
    menu: Blank align(16) = blank(),
    submenu: Blank align(16) = blank(),
    first: Blank align(16) = blank(),
    second: Blank align(16) = blank(),
    third: Blank align(16) = blank(),
};

fn asTray(memory: *align(16) Blank) *c.tray.SDL_Tray {
    return callback.view(c.tray.SDL_Tray, memory);
}

fn asMenu(memory: *align(16) Blank) *c.tray.SDL_TrayMenu {
    return callback.view(c.tray.SDL_TrayMenu, memory);
}

fn asEntry(memory: *align(16) Blank) *c.tray.SDL_TrayEntry {
    return callback.view(c.tray.SDL_TrayEntry, memory);
}

/// Records a tray at `blanks.tray` whose menu is at `blanks.menu`. SDL knows
/// neither: it ignores every call on the tray, which is not in its table of
/// live objects.
fn recordTray(blanks: *Blanks) !*Tray {
    const raw = asTray(&blanks.tray);
    const record = try tray_record.reserveTray();
    tray_record.addTray(record, raw);
    record.menu = asMenu(&blanks.menu);
    return Tray.fromRaw(raw);
}

fn recordEntry(memory: *align(16) Blank, menu: *c.tray.SDL_TrayMenu, kind: tray_record.Kind, context: ?*Clicks) !*tray_record.EntryRecord {
    const record = try tray_record.reserveEntry();
    tray_record.addEntry(record, asEntry(memory), menu, kind, true);
    if (context) |clicks| record.setClick(callback.stored(c.tray.SDL_TrayCallback, "clicked", clicks));
    return record;
}

/// Notes each call, then ends what it was told to.
const Clicks = struct {
    calls: usize = 0,
    entry: ?*Entry = null,
    /// `getChecked` during the call.
    checked: ?bool = null,
    /// SDL's own answer during the call.
    raw_checked: ?bool = null,
    ends: union(enum) { nothing, entry, holder: *Entry, tray: *Tray } = .nothing,

    pub fn clicked(self: *Clicks, entry: ?*Entry) void {
        self.calls += 1;
        self.entry = entry;
        const chosen = entry orelse return;
        self.checked = chosen.getChecked();
        self.raw_checked = c.tray.SDL_GetTrayEntryChecked(chosen.toRaw());
        switch (self.ends) {
            .nothing => {},
            .entry => chosen.remove(),
            .holder => |holder| holder.remove(),
            .tray => |whole| whole.destroy(),
        }
    }
};

/// Passes when `more` registrations are live than `before`.
fn expectLive(before: ?usize, more: usize) !void {
    const count = before orelse return;
    try expectEqual(@as(?usize, count + more), callback.live());
}

/// A submenu made by SDL, in a menu that stands for a tray's and that no
/// system has: a zeroed `SDL_TrayMenu` is an empty one whose NSMenu is nil
/// or whose HMENU is NULL, which AppKit and Win32 ignore. The submenu's own
/// system menu is real, and never shown.
///
/// Every pointer to an ended entry or menu is freed memory, which only the
/// records may be asked about. SDL does not free the empty list of a menu it
/// did not make, so each test leaves a few bytes behind.
const Fixture = struct {
    whole: *Tray,
    top: *Menu,
    parent: *Entry,
    menu: *Menu,

    fn create(blanks: *Blanks) !Fixture {
        if (!macos and !windows) return error.SkipZigTest;
        const whole = try recordTray(blanks);
        errdefer whole.destroy();
        const top = try whole.createMenu();
        const parent = try top.insertSubmenuAt(null, "More", .{});
        return .{ .whole = whole, .top = top, .parent = parent, .menu = try parent.createSubmenu() };
    }

    fn destroy(self: Fixture) void {
        self.whole.destroy();
    }
};

/// What Windows itself says of a menu.
const user32 = struct {
    extern "user32" fn GetMenuItemCount(*anyopaque) callconv(.winapi) c_int;
    extern "user32" fn GetMenuState(*anyopaque, c_uint, c_uint) callconv(.winapi) c_uint;

    const MF_GRAYED = 0x1;
    const MF_DISABLED = 0x2;
    const MF_BYPOSITION = 0x400;
};

/// Whether the system has the entry at `index` of `menu` enabled. On macOS
/// SDL's getter asks the item. On Windows it does not, so this asks Windows:
/// a menu's `HMENU` is the first field of `SDL_TrayMenu`
/// (`src/tray/windows/SDL_tray.c:39`).
fn systemEnabled(menu: *Menu, index: usize) !bool {
    const entry = menu.getEntryAt(index) orelse return error.NoEntry;
    if (!windows) return c.tray.SDL_GetTrayEntryEnabled(entry.toRaw());
    const handle = callback.contextOf(*const ?*anyopaque, menu.toRaw()).* orelse return error.NoSystemMenu;
    // The handle is the right one: the menu there has the same entries.
    const count = std.math.cast(usize, user32.GetMenuItemCount(handle)) orelse return error.NoSystemMenu;
    try expectEqual(menu.getEntryCount(), count);
    const state = user32.GetMenuState(handle, @intCast(index), user32.MF_BYPOSITION);
    if (state == std.math.maxInt(c_uint)) return error.NoSystemItem;
    return state & (user32.MF_GRAYED | user32.MF_DISABLED) == 0;
}

/// How many entries SDL counts in the menu at `memory`.
fn sdlCount(memory: *align(16) Blank) c_int {
    var count: c_int = -1;
    _ = c.tray.SDL_GetTrayEntries(asMenu(memory), &count);
    return count;
}

//=============================================================================
// Creating a tray
//=============================================================================

/// An image SDL cannot convert: its bytes are no JPEG. On macOS SDL refuses
/// it too, before it makes anything (`src/tray/cocoa/SDL_tray.m:93`).
fn unconvertible(bytes: []u8) !*Surface {
    return Surface.createFrom(2, 2, .mjpg, bytes, 64);
}

/// Makes SDL refuse every tray, or skips the test. On Linux SDL makes none
/// without GTK, which the hint forbids; no other test starts GTK. On macOS
/// the caller passes an `unconvertible` icon. On Windows nothing makes SDL
/// refuse one.
fn refuseTrays() !void {
    switch (builtin.target.os.tag) {
        .macos => {},
        .linux => {
            try hints.set("SDL_ENABLE_GTK", "0", .{ .priority = .override });
            try expectEqualStrings("0", hints.get("SDL_ENABLE_GTK") orelse return error.HintNotSet);
        },
        else => return error.SkipZigTest,
    }
}

fn allowTrays() void {
    if (target.linux) hints.reset("SDL_ENABLE_GTK") catch {};
}

test "a tray needs video" {
    try headless.setUp();
    try refuseTrays();
    defer allowTrays();
    try expect(!init.wasInit(.{ .video = true }).video);
    var bytes: [64]u8 = @splat(0);
    const icon = try unconvertible(&bytes);
    defer icon.destroy();

    try expectError(error.SdlFailed, tray.create(icon, "tip"));
    try expectEqualStrings("Video subsystem has not been initialized", err.lastError());
}

test "a tray whose tooltip is not UTF-8, or whose icon cannot be converted, is refused" {
    try headless.setUp();
    try refuseTrays();
    defer allowTrays();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(.{ .video = true });
    var bytes: [64]u8 = @splat(0);
    const icon = try unconvertible(&bytes);
    defer icon.destroy();

    try expectError(error.InvalidUtf8, tray.create(icon, "cut \xe2\x82"));
    try expectError(error.SdlFailed, tray.create(icon, "tip"));
    // The refusal is the icon's, not GTK's.
    try expect(std.mem.find(u8, err.lastError(), "GTK") == null);
    try expect(std.mem.find(u8, err.lastError(), "AppIndicator") == null);
}

test "on Linux a tray without GTK is refused, with a reason" {
    try headless.setUp();
    if (!target.linux) return error.SkipZigTest;
    try refuseTrays();
    defer allowTrays();
    try init.init(.{ .video = true });
    defer init.quitSubSystem(.{ .video = true });

    err.setError("an older message", .{});
    try expectError(error.SdlFailed, tray.create(null, "tip"));
    // SDL's own reason without the indicator library, else the wrapper's.
    const message = err.lastError();
    try expect(std.mem.find(u8, message, "AppIndicator") != null or std.mem.find(u8, message, "GTK is disabled") != null);
}

//=============================================================================
// A tray that SDL ignores
//=============================================================================

test "a tray's icon and tooltip are checked before SDL gets them" {
    try headless.setUp();
    var blanks: Blanks = .{};
    const whole = try recordTray(&blanks);
    defer whole.destroy();
    const plain = try Surface.create(2, 2, .argb8888);
    defer plain.destroy();
    // SDL has a table of live objects, which does not hold this tray, once
    // it has made one object. Without the table each lookup leaves a message.
    const object = try render.createSoftwareRenderer(plain);
    defer object.destroy();

    try expectError(error.InvalidUtf8, whole.setTooltip("cut \xe2\x82"));
    try whole.setTooltip("tip");
    try whole.setTooltip(null);

    var bytes: [64]u8 = @splat(0);
    const broken = try unconvertible(&bytes);
    defer broken.destroy();
    try expectError(error.SdlFailed, whole.setIcon(broken));
    // SDL says nothing when it is done, and an older message is no failure.
    err.setError("an older message", .{});
    try whole.setIcon(plain);
    try whole.setIcon(null);
}

test "getMenu asks SDL, which refuses a tray it does not know" {
    try headless.setUp();
    var blanks: Blanks = .{};
    const whole = try recordTray(&blanks);
    defer whole.destroy();
    err.clearError();
    try expectEqual(@as(?*Menu, null), whole.getMenu());
    try expectEqualStrings("Parameter 'tray' is invalid", err.lastError());
}

test "a click reaches the app's callback through the record" {
    try headless.setUp();
    const before = callback.live();
    var blanks: Blanks = .{};
    var clicks: Clicks = .{};
    // SDL's part of a click on zeros: no checkbox, and the callback set here
    // as an insertion sets it.
    const raw = asEntry(&blanks.first);
    const record = try recordEntry(&blanks.first, asMenu(&blanks.menu), .button, null);
    const click = callback.stored(c.tray.SDL_TrayCallback, "clicked", record);
    c.tray.SDL_SetTrayEntryCallback(raw, click.function, click.userdata);
    const entry = Entry.fromRaw(raw);

    entry.click();
    try expectEqual(@as(usize, 0), clicks.calls);
    entry.setCallback(&clicks);
    entry.click();
    try expectEqual(@as(usize, 1), clicks.calls);
    try expectEqual(@as(?*Entry, entry), clicks.entry);
    try expectLive(before, 1);
    tray_record.dropEntry(raw);
    try expectLive(before, 0);
}

//=============================================================================
// The records
//=============================================================================

test "a record ends with its entry, its submenu's entry or its tray" {
    try headless.setUp();
    const before = callback.live();
    var blanks: Blanks = .{};
    var clicks: Clicks = .{};
    const whole = try recordTray(&blanks);
    const menu = asMenu(&blanks.menu);
    const submenu = asMenu(&blanks.submenu);

    const holder = try recordEntry(&blanks.first, menu, .submenu, null);
    try expect(!tray_record.holdsMenu(submenu));
    holder.submenu = submenu;
    _ = try recordEntry(&blanks.second, submenu, .button, &clicks);
    _ = try recordEntry(&blanks.third, menu, .button, &clicks);
    try expect(tray_record.holdsMenu(menu) and tray_record.holdsMenu(submenu));
    try expectLive(before, 2);

    // The holder takes what is in its submenu, and nothing else.
    tray_record.dropEntry(asEntry(&blanks.first));
    try expect(tray_record.findEntry(asEntry(&blanks.first)) == null);
    try expect(tray_record.findEntry(asEntry(&blanks.second)) == null);
    try expect(tray_record.findEntry(asEntry(&blanks.third)) != null);
    try expect(tray_record.holdsMenu(menu) and !tray_record.holdsMenu(submenu));
    try expectLive(before, 1);

    tray_record.dropTray(whole.toRaw());
    try expect(tray_record.findTray(whole.toRaw()) == null);
    try expect(tray_record.findEntry(asEntry(&blanks.third)) == null);
    try expect(!tray_record.holdsMenu(menu));
    try expectLive(before, 0);
}

test "a new object at an old address has a record of its own" {
    try headless.setUp();
    const before = callback.live();
    var blanks: Blanks = .{};
    var clicks: Clicks = .{};
    const menu = asMenu(&blanks.menu);
    const raw = asEntry(&blanks.first);

    _ = try recordEntry(&blanks.first, menu, .checkbox, &clicks);
    try expectLive(before, 1);
    _ = try recordEntry(&blanks.first, menu, .button, null);
    try expectLive(before, 0);
    const record = tray_record.findEntry(raw) orelse return error.NotRecorded;
    try expectEqual(tray_record.Kind.button, record.kind);
    tray_record.dropEntry(raw);
    // The older record is gone too, not uncovered.
    try expect(tray_record.findEntry(raw) == null);

    _ = try recordTray(&blanks);
    const whole = try recordTray(&blanks);
    tray_record.dropTray(whole.toRaw());
    try expect(tray_record.findTray(whole.toRaw()) == null);
}

test "quitting SDL ends every record, each time" {
    try headless.setUp();
    defer headless.applyHints() catch {};
    const before = callback.live();
    var blanks: Blanks = .{};
    var clicks: Clicks = .{};
    for (0..2) |_| {
        try tray_record.watchQuit();
        const whole = try recordTray(&blanks);
        _ = try recordEntry(&blanks.first, asMenu(&blanks.menu), .button, &clicks);
        try expectLive(before, 1);

        init.quit();
        try expect(tray_record.findTray(whole.toRaw()) == null);
        try expect(tray_record.findEntry(asEntry(&blanks.first)) == null);
        try expectLive(before, 0);
    }
    try headless.applyHints();
}

test "a separator has no label, and is neither enabled nor checked" {
    try headless.setUp();
    var blanks: Blanks = .{};
    const raw = asEntry(&blanks.first);
    const record = try recordEntry(&blanks.first, asMenu(&blanks.menu), .separator, null);
    defer tray_record.dropEntry(raw);
    record.enabled = false;
    const line = Entry.fromRaw(raw);
    try expectEqual(@as(?[:0]const u8, null), line.getLabel());
    try expect(!line.getEnabled());
    try expect(!line.getChecked());
    try expectEqual(@as(?*Menu, null), line.getSubmenu());
}

//=============================================================================
// SDL's menus, on macOS and Windows
//=============================================================================

test "entries go where they are put, and are found and removed by index" {
    try headless.setUp();
    var blanks: Blanks = .{};
    const fixture = try Fixture.create(&blanks);
    defer fixture.destroy();
    const menu = fixture.menu;
    try expectEqual(@as(usize, 0), menu.getEntryCount());
    try expectEqual(@as(?*Entry, null), menu.getEntryAt(0));

    const last = try menu.insertButtonAt(null, "last", .{});
    const first = try menu.insertCheckboxAt(0, "first", .{});
    const line = try menu.insertSeparatorAt(1);
    try expectEqual(@as(usize, 3), menu.getEntryCount());
    for ([_]?*Entry{ first, line, last, null }, 0..) |entry, index| {
        try expectEqual(entry, menu.getEntryAt(index));
    }
    for ([_]*Entry{ first, line, last }) |entry| try expectEqual(menu, entry.getParent());

    // Past the end, and past what SDL's int holds.
    for ([_]usize{ 4, std.math.maxInt(usize) }) |position| {
        try expectError(error.SdlFailed, menu.insertButtonAt(position, "nowhere", .{}));
        try expectEqualStrings("Parameter 'pos' is invalid", err.lastError());
    }
    try expectEqual(@as(usize, 3), menu.getEntryCount());

    line.remove();
    try expectEqual(@as(usize, 2), menu.getEntryCount());
    try expectEqual(@as(?*Entry, last), menu.getEntryAt(1));
    while (menu.getEntryAt(0)) |entry| entry.remove();
    try expectEqual(@as(usize, 0), menu.getEntryCount());
    try expectEqual(@as(?*Entry, null), menu.getEntryAt(0));
}

test "labels read back, change, and must be UTF-8" {
    try headless.setUp();
    var blanks: Blanks = .{};
    const fixture = try Fixture.create(&blanks);
    defer fixture.destroy();
    const entry = try fixture.menu.insertButtonAt(null, "Caf\u{e9} & bar", .{});
    try expectEqualStrings("Caf\u{e9} & bar", entry.getLabel() orelse return error.NoLabel);
    try entry.setLabel("Closed");
    try expectEqualStrings("Closed", entry.getLabel() orelse return error.NoLabel);

    try expectError(error.InvalidUtf8, entry.setLabel("cut \xc3"));
    try expectEqualStrings("Closed", entry.getLabel() orelse return error.NoLabel);
    try expectError(error.InvalidUtf8, fixture.menu.insertButtonAt(null, "\xff", .{}));
    try expectEqual(@as(usize, 1), fixture.menu.getEntryCount());

    // Whatever the system calls a separator, it has no label here.
    const line = try fixture.menu.insertSeparatorAt(null);
    try expectEqual(@as(?[:0]const u8, null), line.getLabel());
}

test "a click ticks a checkbox before its callback, and setChecked calls none" {
    try headless.setUp();
    var blanks: Blanks = .{};
    const fixture = try Fixture.create(&blanks);
    defer fixture.destroy();
    var clicks: Clicks = .{};
    const on = try fixture.menu.insertCheckboxAt(null, "on", .{ .checked = true });
    const off = try fixture.menu.insertCheckboxAt(null, "off", .{});
    try expect(on.getChecked() and !off.getChecked());

    off.setCallback(&clicks);
    off.click();
    try expectEqual(@as(usize, 1), clicks.calls);
    try expectEqual(@as(?*Entry, off), clicks.entry);
    try expectEqual(@as(?bool, true), clicks.checked);
    try expect(off.getChecked());
    off.click();
    try expectEqual(@as(?bool, false), clicks.checked);

    off.setChecked(true);
    try expect(off.getChecked());
    off.setChecked(false);
    try expect(!off.getChecked());
    try expectEqual(@as(usize, 2), clicks.calls);
    try expect(on.getChecked());
}

test "a button and a submenu are never ticked by a click" {
    try headless.setUp();
    var blanks: Blanks = .{};
    const fixture = try Fixture.create(&blanks);
    defer fixture.destroy();
    var clicks: Clicks = .{};
    const button = try fixture.menu.insertButtonAt(null, "button", .{});
    const submenu = try fixture.menu.insertSubmenuAt(null, "submenu", .{});
    for ([_]*Entry{ button, submenu }, 1..) |entry, calls| {
        // With no callback of the app's, then with one.
        entry.click();
        try expect(!c.tray.SDL_GetTrayEntryChecked(entry.toRaw()));
        entry.setCallback(&clicks);
        entry.click();
        try expectEqual(calls, clicks.calls);
        try expectEqual(@as(?bool, false), clicks.raw_checked);
        try expect(!c.tray.SDL_GetTrayEntryChecked(entry.toRaw()));
        try expect(!entry.getChecked());
    }
}

test "every kind of entry can be disabled and enabled" {
    try headless.setUp();
    var blanks: Blanks = .{};
    const fixture = try Fixture.create(&blanks);
    defer fixture.destroy();
    const menu = fixture.menu;
    const greyed = [_]*Entry{
        try menu.insertButtonAt(null, "button", .{ .enabled = false }),
        try menu.insertCheckboxAt(null, "checkbox", .{ .enabled = false }),
        try menu.insertSubmenuAt(null, "submenu", .{ .enabled = false }),
    };
    for (greyed, 0..) |entry, index| {
        try expect(!entry.getEnabled());
        try expect(!try systemEnabled(menu, index));
        entry.setEnabled(true);
        try expect(entry.getEnabled());
        try expect(try systemEnabled(menu, index));
        // SDL's getter is always false on Windows: when this fails there, SDL
        // was fixed (UPSTREAM.md).
        try expectEqual(macos, c.tray.SDL_GetTrayEntryEnabled(entry.toRaw()));
        entry.setEnabled(false);
        try expect(!entry.getEnabled());
        try expect(!try systemEnabled(menu, index));
    }
    const ready = try menu.insertButtonAt(null, "ready", .{});
    try expect(ready.getEnabled());
    try expect(try systemEnabled(menu, greyed.len));
}

test "a submenu is made once, belongs to its entry, and ends with it" {
    try headless.setUp();
    const before = callback.live();
    var blanks: Blanks = .{};
    const fixture = try Fixture.create(&blanks);
    defer fixture.destroy();
    var clicks: Clicks = .{};

    try expectEqual(@as(?*Entry, null), fixture.top.getParentEntry());
    try expectEqual(@as(?*Entry, fixture.parent), fixture.menu.getParentEntry());
    try expectEqual(@as(?*Tray, null), fixture.menu.getParentTray());

    const holder = try fixture.menu.insertSubmenuAt(null, "holder", .{});
    try expectEqual(@as(?*Menu, null), holder.getSubmenu());
    const submenu = try holder.createSubmenu();
    try expectEqual(@as(?*Menu, submenu), holder.getSubmenu());
    try expectEqual(submenu, try holder.createSubmenu());

    const inner = try submenu.insertButtonAt(null, "inner", .{});
    inner.setCallback(&clicks);
    try expectLive(before, 1);
    try expectError(error.SdlFailed, inner.createSubmenu());
    try expectEqual(@as(?*Menu, null), inner.getSubmenu());

    holder.remove();
    try expect(tray_record.findEntry(inner.toRaw()) == null);
    try expect(!tray_record.holdsMenu(submenu.toRaw()));
    try expectLive(before, 0);
    try expectEqual(@as(usize, 0), fixture.menu.getEntryCount());
}

/// Puts an entry with a submenu at the end of `top`, and in the submenu a
/// button and an entry with a submenu that holds one button. The submenus are
/// at `blanks.submenu` and `blanks.second`, known to the records and not to
/// SDL, so that they can be read after their entries ended.
fn nest(blanks: *Blanks, top: *Menu, clicks: *Clicks) !*Entry {
    const outer = try top.insertSubmenuAt(null, "outer", .{});
    const middle = try hang(outer, &blanks.submenu);
    const button = try middle.insertButtonAt(null, "button", .{});
    button.setCallback(clicks);
    const inner = try middle.insertSubmenuAt(null, "inner", .{});
    const deepest = try hang(inner, &blanks.second);
    const last = try deepest.insertButtonAt(null, "last", .{});
    last.setCallback(clicks);
    try expectEqual(@as(c_int, 2), sdlCount(&blanks.submenu));
    try expectEqual(@as(c_int, 1), sdlCount(&blanks.second));
    return outer;
}

fn hang(entry: *Entry, memory: *align(16) Blank) !*Menu {
    const record = tray_record.findEntry(entry.toRaw()) orelse return error.NotRecorded;
    record.submenu = asMenu(memory);
    return Menu.fromRaw(asMenu(memory));
}

test "what is in a submenu is removed from it, at every depth, when its entry or tray ends" {
    try headless.setUp();
    const before = callback.live();
    for ([_]bool{ false, true }) |whole| {
        var blanks: Blanks = .{};
        var clicks: Clicks = .{};
        const fixture = try Fixture.create(&blanks);
        const outer = try nest(&blanks, fixture.top, &clicks);
        try expectLive(before, 2);
        if (whole) {
            fixture.destroy();
            try expectEqual(@as(c_int, 0), sdlCount(&blanks.menu));
        } else {
            outer.remove();
            // The entry beside it stays.
            try expectEqual(@as(c_int, 1), sdlCount(&blanks.menu));
            try expect(tray_record.findEntry(fixture.parent.toRaw()) != null);
        }
        // SDL took each entry out itself, which is what takes its item out of
        // the system's menu.
        try expectEqual(@as(c_int, 0), sdlCount(&blanks.submenu));
        try expectEqual(@as(c_int, 0), sdlCount(&blanks.second));
        try expect(!tray_record.holdsMenu(asMenu(&blanks.submenu)));
        try expect(!tray_record.holdsMenu(asMenu(&blanks.second)));
        try expectLive(before, 0);
        try expectEqual(@as(usize, 0), clicks.calls);
        if (!whole) fixture.destroy();
    }
}

test "a callback may remove the entry whose submenu it is in" {
    try headless.setUp();
    const before = callback.live();
    var blanks: Blanks = .{};
    const fixture = try Fixture.create(&blanks);
    defer fixture.destroy();
    var clicks: Clicks = .{ .ends = .{ .holder = fixture.parent } };
    const entry = try fixture.menu.insertButtonAt(null, "Clear", .{});
    _ = try fixture.menu.insertButtonAt(null, "beside", .{});
    entry.setCallback(&clicks);
    entry.click();
    try expectEqual(@as(usize, 1), clicks.calls);
    try expect(tray_record.findEntry(entry.toRaw()) == null);
    try expect(!tray_record.holdsMenu(fixture.menu.toRaw()));
    try expectEqual(@as(usize, 0), fixture.top.getEntryCount());
    try expectLive(before, 0);
}

test "a submenu goes before another entry, but not on Windows" {
    try headless.setUp();
    var blanks: Blanks = .{};
    const fixture = try Fixture.create(&blanks);
    defer fixture.destroy();
    const menu = fixture.menu;
    // The end by its number is the end.
    const first = try menu.insertSubmenuAt(0, "first", .{});
    if (windows) {
        try expectError(error.NotSupported, menu.insertSubmenuAt(0, "before", .{}));
        try expectEqual(@as(usize, 1), menu.getEntryCount());
    } else {
        const before = try menu.insertSubmenuAt(0, "before", .{});
        try expectEqual(@as(?*Entry, before), menu.getEntryAt(0));
    }
    try expectEqual(@as(?*Entry, first), menu.getEntryAt(menu.getEntryCount() - 1));
}

test "a callback is replaced and cleared, and counted once" {
    try headless.setUp();
    const before = callback.live();
    var blanks: Blanks = .{};
    const fixture = try Fixture.create(&blanks);
    defer fixture.destroy();
    var first: Clicks = .{};
    var second: Clicks = .{};
    const entry = try fixture.menu.insertButtonAt(null, "entry", .{});
    try expectLive(before, 0);
    entry.setCallback(&first);
    entry.setCallback(&second);
    try expectLive(before, 1);
    entry.click();
    try expectEqual(@as(usize, 0), first.calls);
    try expectEqual(@as(usize, 1), second.calls);
    entry.clearCallback();
    try expectLive(before, 0);
    entry.click();
    try expectEqual(@as(usize, 1), second.calls);
}

test "a callback may remove its own entry" {
    try headless.setUp();
    const before = callback.live();
    var blanks: Blanks = .{};
    const fixture = try Fixture.create(&blanks);
    defer fixture.destroy();
    var clicks: Clicks = .{ .ends = .entry };
    const entry = try fixture.menu.insertCheckboxAt(null, "once", .{});
    const after = try fixture.menu.insertButtonAt(null, "stays", .{});
    entry.setCallback(&clicks);
    entry.click();
    try expectEqual(@as(usize, 1), clicks.calls);
    try expect(tray_record.findEntry(entry.toRaw()) == null);
    try expectEqual(@as(usize, 1), fixture.menu.getEntryCount());
    try expectEqual(@as(?*Entry, after), fixture.menu.getEntryAt(0));
    try expectLive(before, 0);
}

test "a callback may destroy its tray, which ends every handle" {
    try headless.setUp();
    const before = callback.live();
    var blanks: Blanks = .{};
    const fixture = try Fixture.create(&blanks);
    var clicks: Clicks = .{ .ends = .{ .tray = fixture.whole } };
    var other: Clicks = .{};
    const entry = try fixture.menu.insertButtonAt(null, "Close", .{});
    const beside = try fixture.top.insertButtonAt(null, "beside", .{});
    entry.setCallback(&clicks);
    beside.setCallback(&other);
    entry.click();

    try expectEqual(@as(usize, 1), clicks.calls);
    try expectEqual(@as(usize, 0), other.calls);
    try expect(tray_record.findTray(fixture.whole.toRaw()) == null);
    for ([_]*Entry{ fixture.parent, entry, beside }) |ended| {
        try expect(tray_record.findEntry(ended.toRaw()) == null);
    }
    try expect(!tray_record.holdsMenu(fixture.top.toRaw()) and !tray_record.holdsMenu(fixture.menu.toRaw()));
    try expectLive(before, 0);

    // SDL's list went empty with the records: the entries were removed, not
    // only forgotten.
    try expectEqual(@as(c_int, 0), sdlCount(&blanks.menu));
}
