//! The system's file dialogs (`SDL_dialog.h`): choosing files to open, a
//! file to save, or a folder.
//!
//! A `show` function asks for a dialog, and SDL hands the user's answer to
//! the context's `chosen`, once. Everything in between is the platform's:
//!
//! | | `show` returns | `chosen` runs on |
//! |---|---|---|
//! | macOS, no parent window | when the dialog closes | the main thread, before `show` returns |
//! | macOS, a parent window | at once | the main thread, while events are pumped |
//! | Windows | at once | a thread of SDL's |
//! | Linux, the desktop portal | when the portal has replied, with no limit on the wait | the thread that pumps events, while they are pumped |
//! | Linux, `zenity` | at once | a thread of SDL's |
//!
//! A dialog that fails early may call `chosen` with `.failed` before `show`
//! returns; one that fails later calls it where the table says. So `chosen`
//! must be ready to run on any thread, before or after `show` returns: hand
//! the paths to the main thread (copy them; an event of the app's own is
//! one way) and do the work there. Keep pumping events until it has run.
//!
//! **What must outlive the dialog.** The context, the filters with their
//! strings, and the parent window must all stay valid until `chosen` has
//! returned, which may be long after `show` did; nothing can call a dialog
//! off. SDL copies the other strings it is given.
//!
//! `Window.destroy` stops the program, in every build, for a window that is
//! the parent of such a dialog or above it (UPSTREAM.md): while the dialog
//! is open on macOS and Windows, and inside `chosen` everywhere. Stopping
//! video destroys windows without that check.
//!
//! In three cases `chosen` never runs: the program ends first; SDL quits
//! while a portal dialog is open, which closes the connection its answer
//! would come by; or the portal's answer comes before SDL listens for it,
//! or is one SDL cannot read. `zplatform.quit` closes no dialog, and a thread of
//! SDL's may still call `chosen` after it. On every platform, wait for
//! `chosen` before quitting.
//!
//! Every function here is for the main thread, and `thread_class.main`
//! stops a call from any other in safe builds. Call `zplatform.init` first, or
//! `app.setMainReady` where SDL is not to start: until one of them has run
//! each fails with `error.MainNotReady`, on every platform, since a dialog
//! may start a thread (`thread.create` says what that does to SDL).

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const dialog_parent = @import("dialog/parent.zig");
const err = @import("error.zig");
const main_thread = @import("main_thread.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const properties = @import("properties.zig");
const thread_class = @import("thread/class.zig");

const Error = err.Error;
const Properties = properties.Properties;
const Window = @import("video/window.zig").Window;

/// What a `show` function can fail with. An error means SDL was not asked:
/// no dialog is shown and `chosen` is never called. What fails later, in
/// SDL or the system, reaches `chosen` as `.failed`.
pub const ShowError = FolderError || error{
    /// A filter's name is null, or its pattern is null or empty, which SDL
    /// would read out of bounds.
    EmptyFilter,
};

/// What `showOpenFolder`, which takes no filters, can fail with, before SDL
/// is asked for a dialog: `error.MainNotReady` before SDL knows its main
/// thread, and `error.SdlFailed` when the system starts no thread to find
/// that out.
pub const FolderError = Error || err.MainNotReady;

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

/// The user's answer, as `chosen` is given it.
pub const Selection = union(enum) {
    /// The user chose.
    chosen: Chosen,
    /// The user closed the dialog, or chose nothing.
    cancelled,
    /// There was no dialog, or it failed. `lastError`, read inside
    /// `chosen`, says why; the Linux portal reports some failures without
    /// a message, and an older one may then be there.
    failed,

    /// What the user chose.
    pub const Chosen = struct {
        /// The paths, one or more, in UTF-8. SDL frees them when `chosen`
        /// returns: copy what is kept. For an open dialog a path may name
        /// nothing, on platforms that let the user type one.
        paths: []const [*:0]const u8,
        /// The index of the filter that was selected, or null when the
        /// platform does not say. Only Windows does, for files; check it
        /// against the filters given, since Windows may report one where
        /// there were none.
        filter: ?usize,
    };

    /// The answer SDL's callback arguments stand for: a NULL list for a
    /// failure, an empty one for a dialog that was cancelled, and a
    /// negative filter for one that is not known.
    pub fn fromRaw(filelist: ?[*:null]const ?[*:0]const u8, filter: c_int) Selection {
        const paths = ownership.pointerSlice(filelist orelse return .failed, null);
        if (paths.len == 0) return .cancelled;
        return .{ .chosen = .{
            .paths = paths,
            .filter = aegis.int.cast(usize, filter) catch null,
        } };
    }
};

/// Asks the user for a file to open, or for several with `allow_many`.
///
/// `context` points to a value whose type has
/// `pub fn chosen(self, selection: Selection) void`, which SDL calls once
/// with the answer. When and on which thread, and what must stay valid
/// until then (`context`, `filters` and their strings, `window`), is in
/// this file's doc.
///
/// `window` is the parent the dialog is modal for, or null. `filters` are
/// the kinds of file offered; none offers all. `default_location` is where
/// the dialog starts: a folder when it ends with a separator, else the
/// folder before the last one with the rest as the file's name; null leaves
/// it to the platform. A platform may ignore any of them, and the user any
/// filter: check what comes back.
pub fn showOpenFile(context: anytype, window: ?*Window, filters: []const FileFilter, default_location: ?[:0]const u8, allow_many: bool) ShowError!void {
    thread_class.main();
    if (!try main_thread.isRecorded()) return error.MainNotReady;
    const list = try Filters.check(filters);
    const pending = register(context, window) orelse return;
    defer pending.shown();
    c.dialog.SDL_ShowOpenFileDialog(pending.function, pending.userdata, rawWindow(window), list.pointer(), list.count, ownership.cString(default_location), allow_many);
}

/// Asks the user for a file to save to, new or existing. The platform asks
/// before one that exists is chosen, where it does that. Everything else is
/// as for `showOpenFile`.
pub fn showSaveFile(context: anytype, window: ?*Window, filters: []const FileFilter, default_location: ?[:0]const u8) ShowError!void {
    thread_class.main();
    if (!try main_thread.isRecorded()) return error.MainNotReady;
    const list = try Filters.check(filters);
    const pending = register(context, window) orelse return;
    defer pending.shown();
    c.dialog.SDL_ShowSaveFileDialog(pending.function, pending.userdata, rawWindow(window), list.pointer(), list.count, ownership.cString(default_location));
}

/// Asks the user for a folder, or for several with `allow_many`. Everything
/// else is as for `showOpenFile`.
pub fn showOpenFolder(context: anytype, window: ?*Window, default_location: ?[:0]const u8, allow_many: bool) FolderError!void {
    thread_class.main();
    if (!try main_thread.isRecorded()) return error.MainNotReady;
    const pending = register(context, window) orelse return;
    defer pending.shown();
    c.dialog.SDL_ShowOpenFolderDialog(pending.function, pending.userdata, rawWindow(window), ownership.cString(default_location), allow_many);
}

/// Which dialog `showFileWithProperties` shows, as SDL's
/// `SDL_FileDialogType`.
pub const FileDialogType = enum(c.dialog.SDL_FileDialogType) {
    /// As `showOpenFile`.
    openfile = c.dialog.SDL_FILEDIALOG_OPENFILE,
    /// As `showSaveFile`.
    savefile = c.dialog.SDL_FILEDIALOG_SAVEFILE,
    /// As `showOpenFolder`.
    openfolder = c.dialog.SDL_FILEDIALOG_OPENFOLDER,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.dialog.SDL_FileDialogType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_FILEDIALOG_";
};

/// The options of `showFileWithProperties`: every `SDL_PROP_FILE_DIALOG_*`
/// property. SDL copies the strings; `filters` and `window` must outlive
/// the dialog.
pub const Options = struct {
    /// The parent window, or null.
    window: ?*Window = null,
    /// The kinds of file offered. Not for a folder.
    filters: []const FileFilter = &.{},
    /// Where the dialog starts, as `showOpenFile`'s `default_location`.
    location: ?[:0]const u8 = null,
    /// Whether several may be chosen. Not for saving.
    many: bool = false,
    /// The dialog's title, or null for the platform's.
    title: ?[:0]const u8 = null,
    /// The label of the button that accepts, or null for the platform's.
    accept: ?[:0]const u8 = null,
    /// The label of the button that cancels, or null for the platform's.
    cancel: ?[:0]const u8 = null,
};

/// Shows the dialog `kind` with `options`: what the other three show, with
/// a title and button labels of the app's own where the platform takes
/// them. `context` is as for `showOpenFile`.
///
/// SDL takes the options as a group of properties. This makes the group and
/// destroys it, and sets the filters' count beside them, so it fails also
/// when SDL cannot allocate the group.
pub fn showFileWithProperties(kind: FileDialogType, context: anytype, options: Options) ShowError!void {
    thread_class.main();
    if (!try main_thread.isRecorded()) return error.MainNotReady;
    const list = try Filters.check(options.filters);
    // SDL's backends copy what they keep of the group before they return.
    const props = try Properties.create();
    defer props.destroy();
    if (list.items.len > 0) {
        // SDL takes the array as a void * property and only reads it.
        try props.set(.SDL_PROP_FILE_DIALOG_FILTERS_POINTER, callback.view(anyopaque, &list.items[0]));
        try props.set(.SDL_PROP_FILE_DIALOG_NFILTERS_NUMBER, list.count);
    }
    if (options.window) |window| try props.set(.SDL_PROP_FILE_DIALOG_WINDOW_POINTER, window.toRaw());
    if (options.location) |location| try props.set(.SDL_PROP_FILE_DIALOG_LOCATION_STRING, location);
    try props.set(.SDL_PROP_FILE_DIALOG_MANY_BOOLEAN, options.many);
    if (options.title) |title| try props.set(.SDL_PROP_FILE_DIALOG_TITLE_STRING, title);
    if (options.accept) |accept| try props.set(.SDL_PROP_FILE_DIALOG_ACCEPT_STRING, accept);
    if (options.cancel) |cancel| try props.set(.SDL_PROP_FILE_DIALOG_CANCEL_STRING, cancel);

    const pending = register(context, options.window) orelse return;
    defer pending.shown();
    c.dialog.SDL_ShowFileDialogWithProperties(@backingInt(kind), pending.function, pending.userdata, @backingInt(props));
}

/// The filters as SDL takes them, checked.
const Filters = struct {
    items: []const c.dialog.SDL_DialogFileFilter,
    count: c_int,

    /// Null for no filters, which SDL tells from an empty list.
    fn pointer(self: Filters) ?[*]const c.dialog.SDL_DialogFileFilter {
        return if (self.items.len == 0) null else self.items.ptr;
    }

    /// SDL's check of a pattern reads the byte before an empty one
    /// (`SDL_dialog_utils.c:261`), and follows a NULL string, so neither
    /// gets there.
    fn check(filters: []const FileFilter) ShowError!Filters {
        const count = aegis.int.cast(c_int, filters.len) catch return error.TooLong;
        for (filters) |filter| {
            if (filter.name == null) return error.EmptyFilter;
            const pattern = filter.pattern orelse return error.EmptyFilter;
            if (std.mem.span(pattern).len == 0) return error.EmptyFilter;
        }
        return .{ .items = mirror.cast([]const c.dialog.SDL_DialogFileFilter, filters), .count = count };
    }
};

fn rawWindow(window: ?*Window) ?*c.video.SDL_Window {
    return if (window) |parent| parent.toRaw() else null;
}

/// What SDL is given for one dialog.
const Pending = struct {
    function: callback.Function(c.dialog.SDL_DialogFileCallback),
    userdata: ?*anyopaque,
    record: *const dialog_parent.Record,

    /// SDL's `show` returned.
    fn shown(self: Pending) void {
        dialog_parent.shown(self.record);
    }
};

/// The registration of `context` and the record of its parent `window`, made
/// before SDL is given them, since SDL may answer before it returns.
/// `Answer.chosen` ends both. Null when there is no memory for the record:
/// the context has then been told `.failed`, as SDL tells it.
fn register(context: anytype, window: ?*Window) ?Pending {
    const Context = @TypeOf(context);
    const by_pointer = switch (@typeInfo(Context)) {
        .pointer => |pointer| pointer.size == .one,
        else => false,
    };
    if (!by_pointer) @compileError("a dialog takes a pointer to its context, which outlives the dialog, not " ++ @typeName(Context));
    const record = dialog_parent.open(callback.view(anyopaque, context), rawWindow(window)) orelse {
        context.chosen(.failed);
        return null;
    };
    const token = callback.stored(c.dialog.SDL_DialogFileCallback, "chosen", callback.view(Answer(Context), record)).commit();
    return .{ .function = token.function, .userdata = token.userdata, .record = record };
}

/// SDL's view of a dialog's record.
fn Answer(comptime Context: type) type {
    return opaque {
        const Self = @This();

        /// SDL's callback, which it calls once. The registration ends first,
        /// since the context may free itself; the record last, since the
        /// parent must outlast the context's `chosen`.
        pub fn chosen(self: *Self, filelist: ?[*:null]const ?[*:0]const u8, filter: c_int) void {
            callback.stored(c.dialog.SDL_DialogFileCallback, "chosen", self).release();
            const record = callback.contextOf(*dialog_parent.Record, self);
            dialog_parent.answering(record);
            const context = callback.contextOf(Context, record.context);
            context.chosen(.fromRaw(filelist, filter));
            dialog_parent.end(record);
        }
    };
}
