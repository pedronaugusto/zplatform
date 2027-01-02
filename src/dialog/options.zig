//! What a file dialog shows, and how that reaches SDL: the
//! `SDL_PROP_FILE_DIALOG_*` properties, typed. `dialog` re-exports the
//! filter and the three option structs; the rest is not part of the API.

const builtin = @import("builtin");
const std = @import("std");
const aegis = @import("aegis");
const c = @import("../c.zig");
const callback = @import("../callback.zig");
const err = @import("../error.zig");
const mirror = @import("../mirror.zig");
const target = @import("../target.zig");
const Properties = @import("../properties.zig").Properties;
const Window = @import("../video/window.zig").Window;

const Error = err.Error;

/// A kind of file the user can choose, as SDL's `SDL_DialogFileFilter`,
/// field for field. Both strings are required.
pub const FileFilter = extern struct {
    /// What the user reads: "Office document".
    name: ?[*:0]const u8,
    /// The file extensions, without their dot, separated by `;`:
    /// "doc;docx". Letters, digits, `-`, `_` and `.` only; or `*` alone,
    /// for every file. Any other pattern reaches `chosen` as `.failed`.
    pattern: ?[*:0]const u8,

    /// SDL's struct, which this one mirrors field for field.
    pub const Raw = c.dialog.SDL_DialogFileFilter;
};

/// What `dialog.showOpenFile` shows. The defaults are SDL's. SDL copies
/// `location`, `title`, `accept` and `cancel`; `filters`, their strings and
/// `window` must stay valid until the context's `chosen` has returned.
pub const OpenFileOptions = struct {
    /// The window the dialog is modal for, or null.
    window: ?*Window = null,
    /// The kinds of file offered. None offers all.
    filters: []const FileFilter = &.{},
    /// Where the dialog starts: a folder when it ends with a separator, else
    /// the folder before the last one with the rest as the file's name. Null
    /// leaves it to the platform.
    location: ?[:0]const u8 = null,
    /// Whether several may be chosen.
    many: bool = false,
    /// The dialog's title, or null for the platform's.
    title: ?[:0]const u8 = null,
    /// The label of the button that accepts, or null for the platform's.
    accept: ?[:0]const u8 = null,
    /// The label of the button that cancels, or null for the platform's.
    /// macOS and the Linux desktop portal keep their own.
    cancel: ?[:0]const u8 = null,
};

/// What `dialog.showSaveFile` shows. The defaults are SDL's. What SDL copies
/// and what must stay valid is as for `OpenFileOptions`.
pub const SaveFileOptions = struct {
    /// The window the dialog is modal for, or null.
    window: ?*Window = null,
    /// The kinds of file offered. None offers all.
    filters: []const FileFilter = &.{},
    /// Where the dialog starts, as `OpenFileOptions.location`. The file's
    /// name must be UTF-8 on Linux, whose desktop portal takes it as text;
    /// the folder may be any bytes.
    location: ?[:0]const u8 = null,
    /// The dialog's title, or null for the platform's.
    title: ?[:0]const u8 = null,
    /// The label of the button that accepts, or null for the platform's.
    accept: ?[:0]const u8 = null,
    /// The label of the button that cancels, as `OpenFileOptions.cancel`.
    cancel: ?[:0]const u8 = null,
};

/// What `dialog.showOpenFolder` shows. The defaults are SDL's. SDL copies
/// the strings; `window` must stay valid until the context's `chosen` has
/// returned.
pub const OpenFolderOptions = struct {
    /// The window the dialog is modal for, or null.
    window: ?*Window = null,
    /// The folder the dialog starts in, with or without a separator at its
    /// end. Null leaves it to the platform.
    location: ?[:0]const u8 = null,
    /// Whether several may be chosen.
    many: bool = false,
    /// The dialog's title, or null for the platform's.
    title: ?[:0]const u8 = null,
    /// The label of the button that accepts, or null for the platform's.
    accept: ?[:0]const u8 = null,
    /// The label of the button that cancels, as `OpenFileOptions.cancel`.
    cancel: ?[:0]const u8 = null,
};

/// Why `Filters.check` refuses a list.
pub const FilterError = err.TooLong || err.InvalidUtf8 || error{EmptyFilter};

/// The filters as SDL takes them, checked.
pub const Filters = struct {
    items: []const FileFilter.Raw,
    count: c_int,

    /// No filters: a folder's dialog has none.
    pub const none: Filters = .{ .items = &.{}, .count = 0 };

    /// SDL's check of a pattern reads the byte before an empty one
    /// (`SDL_dialog_utils.c:261`), and follows a NULL string, so neither
    /// gets there.
    pub fn check(filters: []const FileFilter) FilterError!Filters {
        const count = aegis.int.cast(c_int, filters.len) catch return error.TooLong;
        for (filters) |filter| {
            try err.utf8(std.mem.span(filter.name orelse return error.EmptyFilter));
            const pattern = filter.pattern orelse return error.EmptyFilter;
            if (std.mem.span(pattern).len == 0) return error.EmptyFilter;
        }
        return .{ .items = mirror.cast([]const FileFilter.Raw, filters), .count = count };
    }
};

/// Fails for a text of `options` that is not UTF-8. macOS makes a string of
/// each and ends the program for a missing one (UPSTREAM.md). A location is a
/// path, which on Linux is any bytes, but for the file name of a save dialog:
/// that reaches the desktop portal as a D-Bus string, and libdbus ends the
/// program for one that is not UTF-8.
pub fn checkTexts(options: anytype) err.InvalidUtf8!void {
    for ([_]?[:0]const u8{ options.title, options.accept, options.cancel }) |given| {
        if (given) |text| try err.utf8(text);
    }
    const location = options.location orelse return;
    switch (builtin.target.os.tag) {
        .macos => try err.utf8(location),
        .linux => if (target.linux and @TypeOf(options) == SaveFileOptions) {
            const name = if (std.mem.findScalarLast(u8, location, '/')) |slash| slash + 1 else 0;
            try err.utf8(location[name..]);
        },
        else => {},
    }
}

/// Writes into `props` the filters, and each of `options` that differs from
/// SDL's default. `options` is one of the three structs above; `filters` are
/// its own, checked.
pub fn write(options: anytype, filters: Filters, props: Properties) Error!void {
    const Options = @TypeOf(options);
    if (filters.items.len > 0) {
        // SDL takes the array as a void * property and only reads it.
        try props.set(.SDL_PROP_FILE_DIALOG_FILTERS_POINTER, callback.view(anyopaque, &filters.items[0]));
        try props.set(.SDL_PROP_FILE_DIALOG_NFILTERS_NUMBER, filters.count);
    }
    if (options.window) |window| try props.set(.SDL_PROP_FILE_DIALOG_WINDOW_POINTER, window.toRaw());
    if (options.location) |location| try props.set(.SDL_PROP_FILE_DIALOG_LOCATION_STRING, location);
    if (@hasField(Options, "many")) {
        if (options.many) try props.set(.SDL_PROP_FILE_DIALOG_MANY_BOOLEAN, true);
    }
    if (options.title) |title| try props.set(.SDL_PROP_FILE_DIALOG_TITLE_STRING, title);
    if (options.accept) |accept| try props.set(.SDL_PROP_FILE_DIALOG_ACCEPT_STRING, accept);
    if (options.cancel) |cancel| try props.set(.SDL_PROP_FILE_DIALOG_CANCEL_STRING, cancel);
}
