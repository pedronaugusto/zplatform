//! The windows that file dialogs were given as their parent, so that
//! `Window.destroy` can refuse to end one. Not part of the API.
//!
//! SDL keeps no such record. It uses the parent until the dialog's callback
//! has returned (on macOS after it, `SDL_cocoadialog.m:206`), and
//! `SDL_DestroyWindow` does not look. This file stands apart from `dialog`
//! and `video/window.zig` because both need it, and they cannot import each
//! other.

const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("../c.zig");
const callback = @import("../callback.zig");
const thread_class = @import("../thread/class.zig");

/// Whether SDL uses the parent between `show`'s return and the answer. On
/// Linux both dialogs read it only while `show` runs
/// (`SDL_portaldialog.c:306`, `SDL_zenitydialog.c:62`). An answer may also
/// never come there, and a window nothing uses must not be held for it.
pub const used_while_waiting = switch (builtin.target.os.tag) {
    .macos, .windows => true,
    else => false,
};

/// One dialog, from before SDL is asked for it until its answer has been
/// handled. It is what SDL is given as the callback's userdata.
pub const Record = struct {
    /// The app's context, which `chosen` is called on.
    context: *anyopaque,
    /// The parent, or 0 for none. An ID, since SDL ends every window when
    /// video stops: SDL never reuses one, so an ID cannot name another
    /// window later, as a pointer could.
    window: c.video.SDL_WindowID,
    stage: Stage = .opening,
    next: ?*Record = null,

    const Stage = enum {
        /// `show` has not returned.
        opening,
        /// `show` returned, and no answer came yet.
        waiting,
        /// `chosen` is running.
        answering,
    };
};

const Records = struct { first: ?*Record = null };

/// Shared by the main thread, which opens dialogs and destroys windows, and
/// the threads SDL answers on.
var records: aegis.Guarded(Records) = .init(.{});

/// Records a dialog about to be asked for, with `window` as its parent. Null
/// when SDL has no memory for it, with SDL's message set. `end` frees it.
pub fn open(context: *anyopaque, window: ?*c.video.SDL_Window) ?*Record {
    thread_class.main();
    const id = if (window) |parent| c.video.SDL_GetWindowID(parent) else 0;
    const block = c.stdinc.SDL_malloc(@sizeOf(Record)) orelse return null;
    const record = callback.contextOf(*Record, block);
    record.* = .{ .context = context, .window = id };
    var guard = records.acquire();
    defer guard.deinit();
    record.next = guard.value().first;
    guard.value().first = record;
    return record;
}

/// Notes that `show` returned. The answer may have come before that and
/// `record` be gone, so it is looked for and not followed.
pub fn shown(record: *const Record) void {
    var guard = records.acquire();
    defer guard.deinit();
    var next = guard.value().first;
    while (next) |each| : (next = each.next) {
        if (each != record) continue;
        if (each.stage == .opening) each.stage = .waiting;
        return;
    }
}

/// Notes that the answer came, before `chosen` is called with it.
pub fn answering(record: *Record) void {
    var guard = records.acquire();
    defer guard.deinit();
    record.stage = .answering;
}

/// Ends the record, once `chosen` has returned.
pub fn end(record: *Record) void {
    {
        var guard = records.acquire();
        defer guard.deinit();
        var link = &guard.value().first;
        while (link.*) |each| : (link = &each.next) {
            if (each != record) continue;
            link.* = each.next;
            break;
        }
    }
    c.stdinc.SDL_free(record);
}

/// Whether destroying `window` would take the parent of an open dialog with
/// it: `window` is that parent, or the parent is among the children and
/// popups SDL destroys first (`SDL_video.c:4525`). With no dialog open it
/// costs one uncontended lock.
pub fn holds(window: *c.video.SDL_Window) bool {
    thread_class.main();
    var after: c.video.SDL_WindowID = 0;
    while (nextParent(after)) |id| : (after = id) {
        var above = c.video.SDL_GetWindowFromID(id);
        while (above) |each| : (above = c.video.SDL_GetWindowParent(each)) {
            if (each == window) return true;
        }
    }
    return false;
}

/// The lowest ID above `after` of a parent in use, so that `holds` asks SDL
/// about each with the lock released, and misses none when another ends
/// meanwhile.
fn nextParent(after: c.video.SDL_WindowID) ?c.video.SDL_WindowID {
    var guard = records.acquire();
    defer guard.deinit();
    var lowest: ?c.video.SDL_WindowID = null;
    var next = guard.value().first;
    while (next) |each| : (next = each.next) {
        if (each.stage == .waiting and !used_while_waiting) continue;
        if (each.window <= after) continue;
        if (lowest == null or each.window < lowest.?) lowest = each.window;
    }
    return lowest;
}
