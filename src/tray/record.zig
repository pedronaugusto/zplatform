//! What `tray` knows of each tray and entry it made. Not part of the API.
//!
//! SDL frees a tray's menus and entries with it, and an entry's submenu
//! with the entry, and looks up none of them: a call on one that ended reads
//! freed memory. It also cannot say what kind an entry is, and says wrongly
//! whether it is enabled (UPSTREAM.md). So each tray and each entry has a
//! record here, from the call that makes it to the one that ends it, and
//! `tray` looks its handle up before it calls SDL.
//!
//! The records are lists, walked on every call: a tray holds tens of
//! entries, and no call on one is a per-frame call. They are the main
//! thread's, as every tray is, and have no lock. SDL's allocator holds them.

const std = @import("std");
const builtin = @import("builtin");
const c = @import("../c.zig");
const callback = @import("../callback.zig");
const err = @import("../error.zig");
const properties = @import("../properties.zig");
const thread_class = @import("../thread/class.zig");

const Error = err.Error;
const Properties = properties.Properties;

/// What an entry is, as it was inserted.
pub const Kind = enum { button, checkbox, submenu, separator };

/// Whether SDL enables and disables only the entries inserted with
/// `SDL_TRAYENTRY_CHECKBOX` (`src/tray/cocoa/SDL_tray.m:436`). `tray` then
/// gives buttons and submenus that flag too, and `EntryRecord.clicked` takes
/// back the tick that a click puts on them (`:468`).
pub const enabling_needs_checkbox = builtin.target.os.tag == .macos;

/// The app's callback for an entry, as SDL's pair.
pub const Click = callback.Token(c.tray.SDL_TrayCallback);

/// A tray SDL holds.
pub const TrayRecord = struct {
    raw: *c.tray.SDL_Tray,
    menu: ?*c.tray.SDL_TrayMenu = null,
    next: ?*TrayRecord = null,
};

/// An entry SDL holds.
pub const EntryRecord = struct {
    raw: *c.tray.SDL_TrayEntry,
    /// The menu it is in.
    menu: *c.tray.SDL_TrayMenu,
    kind: Kind,
    enabled: bool,
    submenu: ?*c.tray.SDL_TrayMenu = null,
    /// The app's callback, counted while it is here.
    click: ?Click = null,
    next: ?*EntryRecord = null,

    /// SDL's callback for every entry but a separator, with this record as
    /// its context. The app's callback may end the entry, and this record
    /// with it, so nothing here is read once it is called.
    pub fn clicked(self: *EntryRecord, entry: ?*c.tray.SDL_TrayEntry) void {
        thread_class.main();
        if (enabling_needs_checkbox and self.kind != .checkbox) c.tray.SDL_SetTrayEntryChecked(entry, false);
        const click = self.click orelse return;
        click.function(click.userdata, entry);
    }

    /// Replaces the app's callback, or drops it for null.
    pub fn setClick(self: *EntryRecord, click: ?Click) void {
        if (self.click) |old| old.release();
        self.click = if (click) |new| new.commit() else null;
    }
};

const Records = struct {
    trays: ?*TrayRecord = null,
    entries: ?*EntryRecord = null,
    /// Whether `SDL_Quit` will end the records.
    watching: bool = false,

    /// The end of the global property `watchQuit` set: SDL is quitting, and
    /// has destroyed every tray (`src/SDL.c:720`, before `:747`).
    pub fn cleanup(self: *Records, _: ?*anyopaque) void {
        self.watching = false;
        while (self.trays) |record| dropTray(record.raw);
        while (self.entries) |record| dropEntry(record.raw);
    }
};

var records: Records = .{};

const quit_property = "zplatform.tray.records";

/// Has `SDL_Quit` end every record, since it destroys every tray itself.
/// SDL ends its global properties once the trays are gone.
pub fn watchQuit() Error!void {
    if (records.watching) return;
    const global = try Properties.global();
    try global.setPointerWithCleanup(quit_property, &records, &records);
    records.watching = true;
}

/// Memory for a tray's record, taken before SDL makes the tray, so that a
/// tray never goes unrecorded. `addTray` or `discard` takes it back.
pub fn reserveTray() Error!*TrayRecord {
    return reserve(TrayRecord);
}

/// Memory for an entry's record, as `reserveTray`. `addEntry` or `discard`
/// takes it back.
pub fn reserveEntry() Error!*EntryRecord {
    return reserve(EntryRecord);
}

fn reserve(comptime Record: type) Error!*Record {
    const block = try err.nonNull(c.stdinc.SDL_malloc(@sizeOf(Record)));
    return callback.contextOf(*Record, block);
}

/// Frees a reserved record that nothing was added with. SDL's message stays.
pub fn discard(record: anytype) void {
    c.stdinc.SDL_free(record);
}

/// Records a tray SDL made.
pub fn addTray(record: *TrayRecord, raw: *c.tray.SDL_Tray) void {
    // SDL reuses an address only once it freed it, so an older record of
    // this one is of a tray that was ended through the raw layer.
    if (findTray(raw) != null) dropTray(raw);
    record.* = .{ .raw = raw, .next = records.trays };
    records.trays = record;
}

/// Records an entry SDL made.
pub fn addEntry(record: *EntryRecord, raw: *c.tray.SDL_TrayEntry, menu: *c.tray.SDL_TrayMenu, kind: Kind, enabled: bool) void {
    if (findEntry(raw) != null) dropEntry(raw);
    record.* = .{ .raw = raw, .menu = menu, .kind = kind, .enabled = enabled, .next = records.entries };
    records.entries = record;
}

/// The record of the tray at `raw`, or null when none is alive there.
pub fn findTray(raw: *const c.tray.SDL_Tray) ?*TrayRecord {
    var next = records.trays;
    while (next) |each| : (next = each.next) {
        if (each.raw == raw) return each;
    }
    return null;
}

/// The record of the entry at `raw`, or null when none is alive there.
pub fn findEntry(raw: *const c.tray.SDL_TrayEntry) ?*EntryRecord {
    var next = records.entries;
    while (next) |each| : (next = each.next) {
        if (each.raw == raw) return each;
    }
    return null;
}

/// Whether `menu` is the menu of a tray or the submenu of an entry that is
/// alive.
pub fn holdsMenu(menu: *const c.tray.SDL_TrayMenu) bool {
    var tray = records.trays;
    while (tray) |each| : (tray = each.next) {
        if (each.menu) |own| if (own == menu) return true;
    }
    var entry = records.entries;
    while (entry) |each| : (entry = each.next) {
        if (each.submenu) |own| if (own == menu) return true;
    }
    return false;
}

/// An entry of `menu`, or null when it has none left.
pub fn anyEntryOf(menu: *const c.tray.SDL_TrayMenu) ?*c.tray.SDL_TrayEntry {
    var next = records.entries;
    while (next) |each| : (next = each.next) {
        if (each.menu == menu) return each.raw;
    }
    return null;
}

/// Ends the record of the tray at `raw` and of everything in its menu.
pub fn dropTray(raw: *const c.tray.SDL_Tray) void {
    var link = &records.trays;
    while (link.*) |each| : (link = &each.next) {
        if (each.raw != raw) continue;
        link.* = each.next;
        if (each.menu) |menu| dropEntriesOf(menu);
        c.stdinc.SDL_free(each);
        return;
    }
}

/// Ends the record of the entry at `raw` and of everything in its submenu,
/// and the count of its callback.
pub fn dropEntry(raw: *const c.tray.SDL_TrayEntry) void {
    var link = &records.entries;
    while (link.*) |each| : (link = &each.next) {
        if (each.raw != raw) continue;
        link.* = each.next;
        if (each.submenu) |menu| dropEntriesOf(menu);
        each.setClick(null);
        c.stdinc.SDL_free(each);
        return;
    }
}

/// As deep as the menus are nested, which is as deep as SDL recurses to
/// free them (`DestroySDLMenu`, on each backend).
fn dropEntriesOf(menu: *const c.tray.SDL_TrayMenu) void {
    while (anyEntryOf(menu)) |entry| dropEntry(entry);
}

/// The most identifiers a process can hand out before one repeats. Windows
/// reports a click by the low 16 bits of the entry's
/// (`src/tray/windows/SDL_tray.c:132`), which SDL counts up from 1 for the
/// life of the process (`:67-71`), across `SDL_Quit`.
const id_limit: ?u32 = if (builtin.target.os.tag == .windows) std.math.maxInt(u16) else null;

var ids: u32 = 0;

/// Counts an identifier SDL is about to use. False when it could not be
/// told from an earlier one.
pub fn takeId() bool {
    const limit = id_limit orelse return true;
    if (ids >= limit) return false;
    ids += 1;
    return true;
}
