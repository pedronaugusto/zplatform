//! Icons in the system's tray, with their menus (`SDL_tray.h`): the menu
//! bar on macOS, the notification area on Windows, an AppIndicator on Linux.
//!
//!     const icon = try tray.create(image, "Example");
//!     defer icon.destroy();
//!     const menu = try icon.createMenu();
//!     const quit = try menu.insertButtonAt(null, "Quit", .{});
//!     quit.setCallback(&app);
//!
//! **Lifetimes.** `Tray.destroy` ends the tray, its menu and every entry
//! and submenu in it; `Entry.remove` ends the entry and its submenu with
//! everything in that. SDL ends every tray when it quits. A handle of
//! something that ended must not be used, and a call on one stops the
//! program, in every build, before SDL reads freed memory. One mistake gets
//! past that: a new tray, menu or entry is often put at the address of one
//! that ended, and an old handle then means the new one, and acts on it. So
//! drop every handle of what ended. The handles are for what this namespace
//! made: one the raw layer made stops the program too, and what this
//! namespace made must not be ended through the raw layer.
//!
//! An entry's callback may end anything: its own entry, or the whole tray.
//!
//! **Threads and time.** Everything here is for the main thread, and
//! `thread_class.main` stops a call from any other in safe builds. Video
//! must be running to create a tray; destroy the tray before stopping it.
//! Callbacks run on the main thread while events are pumped, or inside
//! `Entry.click`; on Linux inside `update` too, and on Windows inside
//! whatever handles the thread's window messages, which a modal message box
//! does. On macOS and Windows the pump does not return while the user has
//! the menu open. There clicks also need the system's own video driver, not
//! `offscreen` or `dummy`. On macOS they arrive through SDL's application
//! delegate, so none do when the program set a delegate of its own before
//! starting video.
//!
//! **Linux** needs GTK 3 and `libayatana-appindicator3` or
//! `libappindicator3` at run time, and `create` fails without them. It
//! fails too when the hint `SDL_ENABLE_GTK` is "0", and once GTK has failed
//! to start SDL does not try it again. A tray's icon is a file in the user's
//! cache directory, which `Tray.destroy` removes.
//!
//! **Quitting.** Destroying the last tray while no window is shown sends
//! `SDL_EVENT_QUIT`, and closing the last window does not while a tray is
//! alive. The hint `SDL_HINT_QUIT_ON_LAST_WINDOW_CLOSE` set to "0" stops the
//! first.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const thread_class = @import("thread/class.zig");
const tray_record = @import("tray/record.zig");
const PixelFormat = @import("pixels.zig").Format;
const Surface = @import("surface.zig").Surface;

const Error = err.Error;

/// What a call that takes text can fail with.
pub const TextError = Error || error{
    /// The text is not UTF-8, which ends the program inside AppKit on
    /// macOS. SDL was not called.
    InvalidUtf8,
};

/// What inserting an entry with text can fail with: `error.NotSupported` is
/// Windows' alone, for a submenu anywhere but last and for more entries than
/// it can tell apart.
pub const InsertError = TextError || err.NotSupported;

/// How a button or a submenu starts.
pub const Options = struct {
    /// Whether the user can choose it; it is greyed out when not.
    enabled: bool = true,
};

/// How a checkbox starts.
pub const CheckboxOptions = struct {
    /// Whether it is ticked.
    checked: bool = false,
    /// Whether the user can choose it; it is greyed out when not.
    enabled: bool = true,
};

/// Lets the trays handle what the user did. Pumping events does it too, so
/// it is only for a program that has trays and pumps no events, and only on
/// Linux: on macOS and Windows it does nothing, and clicks arrive by pumping
/// alone. On Linux it runs what is ready in SDL's GTK context and in GLib's
/// default one, the program's own sources there included, and it may call
/// callbacks.
pub fn update() void {
    thread_class.main();
    c.tray.SDL_UpdateTrays();
}

/// Puts an icon in the system's tray. The caller owns it: end it with
/// `Tray.destroy`. SDL copies `icon` and `tooltip`.
///
/// Without an `icon`, macOS and Linux show an empty place, and Windows its
/// generic icon for a program, or the resource that the hint
/// `SDL_HINT_WINDOWS_INTRESOURCE_ICON_SMALL` or
/// `SDL_HINT_WINDOWS_INTRESOURCE_ICON` names. macOS draws an icon at 22 by
/// 22 points. `tooltip` appears when the mouse rests on the icon, not on
/// Linux, and Windows cuts it to 127 UTF-16 units. On macOS this call also
/// makes the program the active one.
///
/// Fails when video is not running, when `icon` cannot be converted to
/// `rgba32`, and on Linux without the libraries it needs. Two failures
/// cannot be seen: on Windows the system may refuse the tray, which SDL
/// offers again only when the taskbar restarts; on Linux the icon's file may
/// not be written, which `Tray.setIcon` does report.
pub fn create(icon: ?*Surface, tooltip: ?[:0]const u8) TextError!*Tray {
    thread_class.main();
    if (c.init.SDL_WasInit(c.init.SDL_INIT_VIDEO) == 0) {
        err.setError("Video subsystem has not been initialized", .{});
        return error.SdlFailed;
    }
    if (tooltip) |text| try checkText(text);
    const image = try convertIcon(icon);
    defer if (image) |copy| copy.destroy();
    try tray_record.watchQuit();
    const record = try tray_record.reserveTray();
    errdefer tray_record.discard(record);
    // A tray's own identifier may repeat an entry's: only its count matters.
    _ = tray_record.takeId();
    // SDL gives no reason when GTK may not be used, or failed before.
    err.clearError();
    const raw = c.tray.SDL_CreateTray(rawIcon(image), cTooltip(tooltip)) orelse {
        if (err.lastError().len == 0) err.setError("SDL gave no reason for refusing the tray; on Linux, GTK is disabled or did not start", .{});
        return error.SdlFailed;
    };
    tray_record.addTray(record, raw);
    return Tray.fromRaw(raw);
}

/// An icon in the system's tray, as SDL's `SDL_Tray`. It is the pointer SDL
/// hands out, so it costs nothing to pass either way (`toRaw`, `fromRaw`).
///
/// It ends with `destroy`, or when SDL quits. A use after that stops the
/// program, in every build, unless a new tray has its address: then the old
/// handle means the new tray.
pub const Tray = opaque {
    /// SDL's type, which a `*Tray` is a pointer to.
    pub const Raw = c.tray.SDL_Tray;

    /// The tray SDL's pointer stands for, which `create` made.
    pub fn fromRaw(raw: *c.tray.SDL_Tray) *Tray {
        return mirror.cast(*Tray, raw);
    }

    /// The tray SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.tray.SDL_Tray) ?*Tray {
        return if (raw) |tray| fromRaw(tray) else null;
    }

    /// SDL's pointer for the tray.
    pub fn toRaw(self: *Tray) *c.tray.SDL_Tray {
        return mirror.cast(*c.tray.SDL_Tray, self);
    }

    /// Ends the tray, its menu, and every entry and submenu in it. No
    /// callback of theirs is called afterwards. It may be called from one of
    /// them.
    ///
    /// Call it before `zplatform.quit`, which ends every tray itself: afterwards
    /// it stops the program, as any call on a tray that ended does.
    ///
    /// The last tray's end may send `SDL_EVENT_QUIT` (this file's doc). An
    /// event watch that gets it runs inside this call, when the handles have
    /// already ended.
    pub fn destroy(self: *Tray) void {
        thread_class.main();
        const record = self.live();
        const raw = self.toRaw();
        if (record.menu) |menu| removeEntriesOf(menu);
        tray_record.dropTray(raw);
        c.tray.SDL_DestroyTray(raw);
    }

    /// Changes the icon, or takes it away for null, which shows what `create`
    /// shows without one. SDL copies it. Fails when `icon` cannot be
    /// converted to `rgba32`, which leaves the old one. On Linux it also
    /// fails when the icon's file cannot be written, which leaves none, and
    /// when the old file cannot be deleted, though the new icon is then set.
    /// Windows shows its generic icon, and SDL reports nothing, when the
    /// system cannot make one of `icon`.
    pub fn setIcon(self: *Tray, icon: ?*Surface) Error!void {
        thread_class.main();
        _ = self.live();
        const image = try convertIcon(icon);
        defer if (image) |copy| copy.destroy();
        err.clearError();
        c.tray.SDL_SetTrayIcon(self.toRaw(), rawIcon(image));
        return reported();
    }

    /// Changes the text that appears when the mouse rests on the icon, or
    /// takes it away for null. SDL copies it. Linux shows none, and Windows
    /// cuts it to 127 UTF-16 units.
    pub fn setTooltip(self: *Tray, tooltip: ?[:0]const u8) TextError!void {
        thread_class.main();
        _ = self.live();
        if (tooltip) |text| try checkText(text);
        c.tray.SDL_SetTrayTooltip(self.toRaw(), ownership.cString(tooltip));
    }

    /// The tray's menu, made empty if it has none yet. A tray has one, and
    /// it ends with the tray. On Windows SDL does not say when the system
    /// refuses to make a menu, and the user then sees none.
    pub fn createMenu(self: *Tray) Error!*Menu {
        thread_class.main();
        const record = self.live();
        // SDL would make another and lose the first with its entries.
        if (record.menu) |menu| return Menu.fromRaw(menu);
        const menu = try err.nonNull(c.tray.SDL_CreateTrayMenu(self.toRaw()));
        record.menu = menu;
        return Menu.fromRaw(menu);
    }

    /// The tray's menu, or null before `createMenu`.
    pub fn getMenu(self: *Tray) ?*Menu {
        thread_class.main();
        _ = self.live();
        return Menu.fromRawOptional(c.tray.SDL_GetTrayMenu(self.toRaw()));
    }

    fn live(self: *Tray) *tray_record.TrayRecord {
        return tray_record.findTray(self.toRaw()) orelse
            aegis.assert.never("zplatform.tray: a Tray was used after it ended, or was not made by tray.create");
    }
};

/// A tray's menu or an entry's submenu, as SDL's `SDL_TrayMenu`: an ordered
/// list of entries, which it counts from 0. Inserting and removing one moves
/// those after it.
///
/// It ends with its tray or entry. A use after that stops the program, in
/// every build, unless a new menu has its address: then the old handle means
/// the new menu.
pub const Menu = opaque {
    /// SDL's type, which a `*Menu` is a pointer to.
    pub const Raw = c.tray.SDL_TrayMenu;

    /// The menu SDL's pointer stands for, which this namespace made.
    pub fn fromRaw(raw: *c.tray.SDL_TrayMenu) *Menu {
        return mirror.cast(*Menu, raw);
    }

    /// The menu SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.tray.SDL_TrayMenu) ?*Menu {
        return if (raw) |menu| fromRaw(menu) else null;
    }

    /// SDL's pointer for the menu.
    pub fn toRaw(self: *Menu) *c.tray.SDL_TrayMenu {
        return mirror.cast(*c.tray.SDL_TrayMenu, self);
    }

    /// How many entries the menu has, separators included.
    pub fn getEntryCount(self: *Menu) usize {
        return self.entries().len;
    }

    /// The entry at `index`, or null past the last. To end every entry:
    ///
    ///     while (menu.getEntryAt(0)) |entry| entry.remove();
    ///
    /// SDL's own list of entries is not handed out, since every insertion
    /// and removal frees or moves it.
    pub fn getEntryAt(self: *Menu, index: usize) ?*Entry {
        const list = self.entries();
        if (index >= list.len) return null;
        const raw = list[index] orelse aegis.assert.never("SDL's list of a menu's entries holds no NULL before its end");
        const record = tray_record.findEntry(raw) orelse
            aegis.assert.never("zplatform.tray: a menu holds an entry that the raw layer inserted");
        return Entry.fromRaw(record.raw);
    }

    /// Inserts a button at `position`, moving the entries from there on, or
    /// after the last entry for null. SDL copies `label`.
    ///
    /// Fails for a position past the end. On Windows a process can make
    /// 65,535 entries and trays in all, submenus not counted, and the next
    /// is `error.NotSupported`: the system reports a click by a number of 16
    /// bits, and another entry's callback would run. So change a label
    /// rather than build the menu again; on macOS SDL also leaks a little
    /// for each entry it removes. SDL does not say when Windows refuses the
    /// entry: the call succeeds, and the user does not see it.
    pub fn insertButtonAt(self: *Menu, position: ?usize, label: [:0]const u8, options: Options) InsertError!*Entry {
        return self.insert(position, .{ .kind = .button, .label = label, .enabled = options.enabled });
    }

    /// Inserts a checkbox, as `insertButtonAt` does a button. A click ticks
    /// or unticks it before its callback runs.
    pub fn insertCheckboxAt(self: *Menu, position: ?usize, label: [:0]const u8, options: CheckboxOptions) InsertError!*Entry {
        return self.insert(position, .{ .kind = .checkbox, .label = label, .enabled = options.enabled, .checked = options.checked });
    }

    /// Inserts an entry for a submenu, as `insertButtonAt` does a button.
    /// `Entry.createSubmenu` then makes the submenu.
    ///
    /// On Windows it can only go last, and any other place is
    /// `error.NotSupported`: SDL would show it elsewhere than it says.
    pub fn insertSubmenuAt(self: *Menu, position: ?usize, label: [:0]const u8, options: Options) InsertError!*Entry {
        return self.insert(position, .{ .kind = .submenu, .label = label, .enabled = options.enabled });
    }

    /// Inserts a line between entries, as `insertButtonAt` does a button. It
    /// can be removed and asked for its parent; it has no label, state or
    /// callback.
    pub fn insertSeparatorAt(self: *Menu, position: ?usize) (Error || err.NotSupported)!*Entry {
        return self.insert(position, .{ .kind = .separator, .enabled = false }) catch |failure| switch (failure) {
            error.InvalidUtf8 => aegis.assert.never("a separator has no label to refuse"),
            error.SdlFailed, error.NotSupported => |other| return other,
        };
    }

    /// The entry this is the submenu of, or null for a tray's own menu.
    pub fn getParentEntry(self: *Menu) ?*Entry {
        thread_class.main();
        self.live();
        return Entry.fromRawOptional(c.tray.SDL_GetTrayMenuParentEntry(self.toRaw()));
    }

    /// The tray this is the menu of, or null for a submenu.
    pub fn getParentTray(self: *Menu) ?*Tray {
        thread_class.main();
        self.live();
        return Tray.fromRawOptional(c.tray.SDL_GetTrayMenuParentTray(self.toRaw()));
    }

    const Item = struct {
        kind: tray_record.Kind,
        /// Null for a separator, as SDL has it.
        label: ?[:0]const u8 = null,
        enabled: bool,
        checked: bool = false,

        fn flags(self: Item) c.tray.SDL_TrayEntryFlags {
            var bits: c.tray.SDL_TrayEntryFlags = switch (self.kind) {
                .button, .separator => c.tray.SDL_TRAYENTRY_BUTTON,
                .checkbox => c.tray.SDL_TRAYENTRY_CHECKBOX,
                .submenu => c.tray.SDL_TRAYENTRY_SUBMENU,
            };
            if (tray_record.enabling_needs_checkbox and self.kind != .separator) bits |= c.tray.SDL_TRAYENTRY_CHECKBOX;
            if (self.checked) bits |= c.tray.SDL_TRAYENTRY_CHECKED;
            if (!self.enabled and self.kind != .separator) bits |= c.tray.SDL_TRAYENTRY_DISABLED;
            return bits;
        }
    };

    fn insert(self: *Menu, position: ?usize, item: Item) InsertError!*Entry {
        const count = self.entries().len;
        if (item.label) |text| try checkText(text);
        if (builtin.target.os.tag == .windows) {
            // SDL inserts it by command, not by position (SDL_tray.c:562).
            if (item.kind == .submenu and position != null and position.? < count) return error.NotSupported;
            if (item.kind != .submenu and !tray_record.takeId()) return error.NotSupported;
        }
        // A position past SDL's int is past the end, which SDL refuses.
        const at: c_int = if (position) |index| aegis.int.cast(c_int, index) catch std.math.maxInt(c_int) else -1;
        const record = try tray_record.reserveEntry();
        errdefer tray_record.discard(record);
        const raw = try err.nonNull(c.tray.SDL_InsertTrayEntryAt(self.toRaw(), at, ownership.cString(item.label), item.flags()));
        tray_record.addEntry(record, raw, self.toRaw(), item.kind, item.enabled);
        if (item.kind != .separator) {
            const click = callback.stored(c.tray.SDL_TrayCallback, "clicked", record);
            c.tray.SDL_SetTrayEntryCallback(raw, click.function, click.userdata);
        }
        return Entry.fromRaw(raw);
    }

    /// SDL's list, NULL for a menu that never had an entry. Its terminator
    /// is not relied on: SDL leaves it out when it cannot shrink the list.
    fn entries(self: *Menu) []const ?*const c.tray.SDL_TrayEntry {
        thread_class.main();
        self.live();
        var count: c_int = 0;
        const list = c.tray.SDL_GetTrayEntries(self.toRaw(), &count) orelse return &.{};
        const len = aegis.int.cast(usize, count) catch
            aegis.assert.never("SDL counts a menu's entries from 0");
        return ownership.counted(?*const c.tray.SDL_TrayEntry, list, len);
    }

    fn live(self: *Menu) void {
        aegis.assert.invariant(
            tray_record.holdsMenu(self.toRaw()),
            "zplatform.tray: a Menu was used after its tray or entry ended, or was not made by zplatform.tray",
        );
    }
};

/// One line of a menu, as SDL's `SDL_TrayEntry`: a button, a checkbox, a
/// submenu or a separator.
///
/// It ends with `remove`, or with its menu. A use after that stops the
/// program, in every build, unless a new entry has its address: then the old
/// handle means the new entry.
///
/// A separator has no label, state or callback, and a call that gives it one
/// stops the program, in every build. `getLabel` tells it from the others.
pub const Entry = opaque {
    /// SDL's type, which an `*Entry` is a pointer to.
    pub const Raw = c.tray.SDL_TrayEntry;

    /// The entry SDL's pointer stands for, which this namespace made.
    pub fn fromRaw(raw: *c.tray.SDL_TrayEntry) *Entry {
        return mirror.cast(*Entry, raw);
    }

    /// The entry SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.tray.SDL_TrayEntry) ?*Entry {
        return if (raw) |entry| fromRaw(entry) else null;
    }

    /// SDL's pointer for the entry.
    pub fn toRaw(self: *Entry) *c.tray.SDL_TrayEntry {
        return mirror.cast(*c.tray.SDL_TrayEntry, self);
    }

    /// Takes the entry out of its menu and ends it, with its submenu and
    /// everything in that. No callback of theirs is called afterwards. It
    /// may be called from one of them.
    ///
    /// Drop every handle of what ended: the next entry inserted often gets
    /// this one's address, and an old handle then acts on that entry.
    pub fn remove(self: *Entry) void {
        thread_class.main();
        _ = self.live();
        removeEntry(self.toRaw());
    }

    /// The entry's label, or null for a separator.
    ///
    /// It is SDL's or the system's: copy it to keep it past the next change
    /// to this entry, its end, or the next pumping of events. On Windows SDL
    /// keeps the first 4,095 bytes of a label, cutting a character that falls
    /// there, though the menu shows it all.
    pub fn getLabel(self: *Entry) ?[:0]const u8 {
        thread_class.main();
        // SDL says NULL for a separator, but returns "" or a label it makes.
        if (self.live().kind == .separator) return null;
        return ownership.borrowed(c.tray.SDL_GetTrayEntryLabel(self.toRaw()));
    }

    /// Changes the label. SDL copies it; it must not be a part of what
    /// `getLabel` returned, which SDL writes over on Windows. After a failure
    /// there, `getLabel` gives the new label and the menu shows the old one.
    pub fn setLabel(self: *Entry, label: [:0]const u8) TextError!void {
        thread_class.main();
        _ = self.item();
        try checkText(label);
        err.clearError();
        c.tray.SDL_SetTrayEntryLabel(self.toRaw(), label.ptr);
        return reported();
    }

    /// Whether the entry is a checkbox with its tick.
    pub fn getChecked(self: *Entry) bool {
        thread_class.main();
        // On macOS SDL answers for any entry.
        if (self.live().kind != .checkbox) return false;
        return c.tray.SDL_GetTrayEntryChecked(self.toRaw());
    }

    /// Ticks or unticks the entry, which must be a checkbox, or the program
    /// stops, in every build. It does not call the callback.
    pub fn setChecked(self: *Entry, checked: bool) void {
        thread_class.main();
        aegis.assert.invariant(self.live().kind == .checkbox, "zplatform.tray: setChecked was called on an Entry that is not a checkbox");
        c.tray.SDL_SetTrayEntryChecked(self.toRaw(), checked);
    }

    /// Whether the user can choose the entry. False for a separator.
    pub fn getEnabled(self: *Entry) bool {
        thread_class.main();
        return self.live().enabled;
    }

    /// Lets the user choose the entry, or greys it out.
    pub fn setEnabled(self: *Entry, enabled: bool) void {
        thread_class.main();
        const record = self.item();
        c.tray.SDL_SetTrayEntryEnabled(self.toRaw(), enabled);
        record.enabled = enabled;
    }

    /// Calls `context.clicked(entry)` when the user chooses the entry, and
    /// from `click`. It replaces the callback set before.
    ///
    /// `context` points to a value whose type has
    /// `pub fn clicked(self, entry: ?*tray.Entry) void`. It runs on the main
    /// thread (this file's doc says when), with none of SDL's locks held,
    /// and may end the entry or its tray; `entry` is never null. `context`
    /// must stay valid until the callback is replaced or cleared, or the
    /// entry ends, whatever ends it. SDL does not say when that is, so there
    /// is no token.
    ///
    /// It is for buttons and checkboxes. When the user opens a submenu, its
    /// entry's callback does not run on macOS or Windows, and may on Linux.
    pub fn setCallback(self: *Entry, context: anytype) void {
        thread_class.main();
        self.item().setClick(callback.stored(c.tray.SDL_TrayCallback, "clicked", context));
    }

    /// Drops the callback. SDL makes no further call to its context.
    pub fn clearCallback(self: *Entry) void {
        thread_class.main();
        self.item().setClick(null);
    }

    /// Does what a click by the user does: ticks or unticks a checkbox, then
    /// runs the callback before returning. It does so for an entry that is
    /// not enabled too.
    pub fn click(self: *Entry) void {
        thread_class.main();
        _ = self.item();
        c.tray.SDL_ClickTrayEntry(self.toRaw());
    }

    /// The entry's submenu, made empty if it has none yet. Fails for an entry
    /// that `Menu.insertSubmenuAt` did not make. It ends with the entry.
    pub fn createSubmenu(self: *Entry) Error!*Menu {
        thread_class.main();
        const record = self.live();
        // SDL refuses a second call on macOS and Linux, not on Windows.
        if (record.submenu) |menu| return Menu.fromRaw(menu);
        const menu = try err.nonNull(c.tray.SDL_CreateTraySubmenu(self.toRaw()));
        record.submenu = menu;
        return Menu.fromRaw(menu);
    }

    /// The entry's submenu, or null before `createSubmenu`.
    pub fn getSubmenu(self: *Entry) ?*Menu {
        thread_class.main();
        // On Windows SDL makes the submenu with the entry.
        if (self.live().submenu == null) return null;
        return Menu.fromRawOptional(c.tray.SDL_GetTraySubmenu(self.toRaw()));
    }

    /// The menu the entry is in.
    pub fn getParent(self: *Entry) *Menu {
        thread_class.main();
        _ = self.live();
        return Menu.fromRaw(c.tray.SDL_GetTrayEntryParent(self.toRaw()) orelse
            aegis.assert.never("SDL keeps an entry's menu for as long as the entry"));
    }

    fn live(self: *Entry) *tray_record.EntryRecord {
        return tray_record.findEntry(self.toRaw()) orelse
            aegis.assert.never("zplatform.tray: an Entry was used after it ended, or was not made by zplatform.tray");
    }

    /// The record of an entry that is not a separator.
    fn item(self: *Entry) *tray_record.EntryRecord {
        const record = self.live();
        aegis.assert.invariant(record.kind != .separator, "zplatform.tray: a separator has no label, state or callback");
        return record;
    }
};

/// Ends the entry at `raw`, after everything in its submenu, deepest first.
///
/// SDL would free the submenu's entries itself, but leave their items in the
/// system's menu, where a click on macOS reads the freed entry (UPSTREAM.md).
/// Removed on its own, each entry takes its item out. It leaves the records
/// first, so none is removed twice, and SDL then finds the submenu empty.
/// This goes as deep as the menus are nested, as SDL's own code does.
fn removeEntry(raw: *c.tray.SDL_TrayEntry) void {
    if (tray_record.findEntry(raw)) |record| {
        if (record.submenu) |menu| removeEntriesOf(menu);
    }
    tray_record.dropEntry(raw);
    c.tray.SDL_RemoveTrayEntry(raw);
}

/// Ends every entry of `menu`, as `removeEntry`.
fn removeEntriesOf(menu: *c.tray.SDL_TrayMenu) void {
    while (tray_record.anyEntryOf(menu)) |entry| removeEntry(entry);
}

/// AppKit throws for a label that is not UTF-8, since the string SDL makes
/// of it is nil (`src/tray/cocoa/SDL_tray.m:379`, `:403`).
fn checkText(text: [:0]const u8) error{InvalidUtf8}!void {
    if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
}

/// `icon` in the format SDL's backends convert it to, so that a surface they
/// could not convert fails here: they would drop the icon and say nothing.
/// For no icon it is null, or a transparent one where SDL needs a file.
fn convertIcon(icon: ?*Surface) Error!?*Surface {
    if (icon) |surface| return try surface.convert(.rgba32, .{});
    return if (icon_is_a_file) try Surface.create(1, 1, PixelFormat.rgba32) else null;
}

/// Whether SDL gives the system the icon as the name of a file. For no icon
/// it then uses the name " ", and the next `SDL_SetTrayIcon` deletes what is
/// called that in the working directory
/// (`src/tray/unix/SDL_tray.c:296`, `:337`).
const icon_is_a_file = switch (builtin.target.os.tag) {
    .macos, .windows => false,
    else => true,
};

fn rawIcon(icon: ?*Surface) ?*c.surface.SDL_Surface {
    return if (icon) |surface| surface.toRaw() else null;
}

/// `tooltip` for `SDL_CreateTray`, which reads through NULL on Windows
/// (`src/tray/windows/SDL_tray.c:300`), though its header allows it.
fn cTooltip(tooltip: ?[:0]const u8) ?[*:0]const u8 {
    if (builtin.target.os.tag == .windows and tooltip == null) return "";
    return ownership.cString(tooltip);
}

/// The outcome of a call that returns nothing and leaves only a message when
/// it fails. The message was cleared before it.
fn reported() Error!void {
    if (err.lastError().len != 0) return error.SdlFailed;
}
