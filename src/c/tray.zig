//! SDL_tray.h, SDL 3.4.22.
const SDL_Surface = @import("surface.zig").SDL_Surface;

pub const SDL_Tray = opaque {};
pub const SDL_TrayMenu = opaque {};
pub const SDL_TrayEntry = opaque {};

pub const SDL_TrayEntryFlags = u32;
pub const SDL_TRAYENTRY_BUTTON: SDL_TrayEntryFlags = 0x00000001;
pub const SDL_TRAYENTRY_CHECKBOX: SDL_TrayEntryFlags = 0x00000002;
pub const SDL_TRAYENTRY_SUBMENU: SDL_TrayEntryFlags = 0x00000004;
pub const SDL_TRAYENTRY_DISABLED: SDL_TrayEntryFlags = 0x80000000;
pub const SDL_TRAYENTRY_CHECKED: SDL_TrayEntryFlags = 0x40000000;

pub const SDL_TrayCallback = ?*const fn (userdata: ?*anyopaque, entry: ?*SDL_TrayEntry) callconv(.c) void;

pub extern fn SDL_CreateTray(icon: ?*SDL_Surface, tooltip: ?[*:0]const u8) ?*SDL_Tray;
pub extern fn SDL_SetTrayIcon(tray: ?*SDL_Tray, icon: ?*SDL_Surface) void;
pub extern fn SDL_SetTrayTooltip(tray: ?*SDL_Tray, tooltip: ?[*:0]const u8) void;
pub extern fn SDL_CreateTrayMenu(tray: ?*SDL_Tray) ?*SDL_TrayMenu;
pub extern fn SDL_CreateTraySubmenu(entry: ?*SDL_TrayEntry) ?*SDL_TrayMenu;
pub extern fn SDL_GetTrayMenu(tray: ?*SDL_Tray) ?*SDL_TrayMenu;
pub extern fn SDL_GetTraySubmenu(entry: ?*SDL_TrayEntry) ?*SDL_TrayMenu;
pub extern fn SDL_GetTrayEntries(menu: ?*SDL_TrayMenu, count: ?*c_int) ?[*:null]?*const SDL_TrayEntry;
pub extern fn SDL_RemoveTrayEntry(entry: ?*SDL_TrayEntry) void;
pub extern fn SDL_InsertTrayEntryAt(menu: ?*SDL_TrayMenu, pos: c_int, label: ?[*:0]const u8, flags: SDL_TrayEntryFlags) ?*SDL_TrayEntry;
pub extern fn SDL_SetTrayEntryLabel(entry: ?*SDL_TrayEntry, label: ?[*:0]const u8) void;
pub extern fn SDL_GetTrayEntryLabel(entry: ?*SDL_TrayEntry) ?[*:0]const u8;
pub extern fn SDL_SetTrayEntryChecked(entry: ?*SDL_TrayEntry, checked: bool) void;
pub extern fn SDL_GetTrayEntryChecked(entry: ?*SDL_TrayEntry) bool;
pub extern fn SDL_SetTrayEntryEnabled(entry: ?*SDL_TrayEntry, enabled: bool) void;
pub extern fn SDL_GetTrayEntryEnabled(entry: ?*SDL_TrayEntry) bool;
pub extern fn SDL_SetTrayEntryCallback(entry: ?*SDL_TrayEntry, callback: SDL_TrayCallback, userdata: ?*anyopaque) void;
pub extern fn SDL_ClickTrayEntry(entry: ?*SDL_TrayEntry) void;
pub extern fn SDL_DestroyTray(tray: ?*SDL_Tray) void;
pub extern fn SDL_GetTrayEntryParent(entry: ?*SDL_TrayEntry) ?*SDL_TrayMenu;
pub extern fn SDL_GetTrayMenuParentEntry(menu: ?*SDL_TrayMenu) ?*SDL_TrayEntry;
pub extern fn SDL_GetTrayMenuParentTray(menu: ?*SDL_TrayMenu) ?*SDL_Tray;
pub extern fn SDL_UpdateTrays() void;
