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
const dialog_options = @import("dialog/options.zig");
const dialog_parent = @import("dialog/parent.zig");
const err = @import("error.zig");
const main_thread = @import("main_thread.zig");
const ownership = @import("ownership.zig");
const PropertyGroup = @import("property_group.zig").PropertyGroup;
const thread_class = @import("thread/class.zig");

const Error = err.Error;
const Filters = dialog_options.Filters;
const Window = @import("video/window.zig").Window;

/// What a `show` function can fail with. An error means SDL was not asked:
/// no dialog is shown and `chosen` is never called. What fails later, in
/// SDL or the system, reaches `chosen` as `.failed`.
///
/// `error.EmptyFilter` is a filter whose name is null, or whose pattern is
/// null or empty, which SDL would read out of bounds. `error.TooLong` is more
/// filters than an `int` counts. `error.InvalidUtf8` is a filter's name that is
/// not UTF-8, the file name in a save dialog's location on Linux when it is
/// not, or what `FolderError` says.
pub const ShowError = FolderError || dialog_options.FilterError;

/// What `showOpenFolder`, which takes no filters, can fail with, before SDL
/// is asked for a dialog: `error.MainNotReady` before SDL knows its main
/// thread, `error.InvalidUtf8` for a title or a button's label that is not
/// UTF-8, and on macOS for such a location, and `error.SdlFailed` when the
/// system starts no thread to find the main one, or SDL has no memory for the
/// options.
pub const FolderError = Error || err.MainNotReady || err.InvalidUtf8;

/// A kind of file the user can choose.
pub const FileFilter = dialog_options.FileFilter;
/// What `showOpenFile` shows.
pub const OpenFileOptions = dialog_options.OpenFileOptions;
/// What `showSaveFile` shows.
pub const SaveFileOptions = dialog_options.SaveFileOptions;
/// What `showOpenFolder` shows.
pub const OpenFolderOptions = dialog_options.OpenFolderOptions;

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
        paths: ownership.Strings,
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
        const paths: ownership.Strings = .{ .items = std.mem.span(filelist orelse return .failed) };
        if (paths.len() == 0) return .cancelled;
        return .{ .chosen = .{
            .paths = paths,
            .filter = aegis.int.cast(usize, filter) catch null,
        } };
    }
};

/// Asks the user for a file to open, or for several with `options.many`.
///
/// `context` points to a value whose type has
/// `pub fn chosen(self, selection: Selection) void`, which SDL calls once
/// with the answer. When and on which thread, and what must stay valid
/// until then (`context`, `options.filters` and their strings,
/// `options.window`), is in this file's doc.
///
/// A platform may ignore any option, and the user any filter: check what
/// comes back.
pub fn showOpenFile(options: OpenFileOptions, context: anytype) ShowError!void {
    thread_class.main();
    if (!try main_thread.isRecorded()) return error.MainNotReady;
    const filters: Filters = try .check(options.filters);
    return show(c.dialog.SDL_FILEDIALOG_OPENFILE, options, filters, context);
}

/// Asks the user for a file to save to, new or existing. The platform asks
/// before one that exists is chosen, where it does that. `context` and the
/// rest are as for `showOpenFile`.
pub fn showSaveFile(options: SaveFileOptions, context: anytype) ShowError!void {
    thread_class.main();
    if (!try main_thread.isRecorded()) return error.MainNotReady;
    const filters: Filters = try .check(options.filters);
    return show(c.dialog.SDL_FILEDIALOG_SAVEFILE, options, filters, context);
}

/// Asks the user for a folder, or for several with `options.many`.
/// `context` and the rest are as for `showOpenFile`.
pub fn showOpenFolder(options: OpenFolderOptions, context: anytype) FolderError!void {
    thread_class.main();
    if (!try main_thread.isRecorded()) return error.MainNotReady;
    return show(c.dialog.SDL_FILEDIALOG_OPENFOLDER, options, .none, context);
}

/// Shows the dialog `kind` with `options`, which are one of the three
/// structs, and their `filters`, checked.
fn show(kind: c.dialog.SDL_FileDialogType, options: anytype, filters: Filters, context: anytype) FolderError!void {
    thread_class.main();
    try dialog_options.checkTexts(options);
    // SDL's backends copy what they keep of the group before they return.
    const group: PropertyGroup = try .init(null);
    defer group.deinit();
    try dialog_options.write(options, filters, group.props);

    const pending = register(context, options.window) orelse return;
    defer pending.shown();
    c.dialog.SDL_ShowFileDialogWithProperties(kind, pending.function, pending.userdata, @backingInt(group.props));
}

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
