//! The clipboard and the primary selection (`SDL_clipboard.h`).
//!
//! Text goes through `setText` and `getText`. Any other data is offered by
//! a provider, `setData`, that SDL asks for each mime type when someone
//! reads it; SDL copies what the provider returns.
//!
//! Every function needs the video subsystem: without it, the setters fail
//! and the getters find nothing, and `lastError` says why. Where the
//! platform has no clipboard (the offscreen and dummy video drivers), SDL
//! keeps one inside the process, which works the same way.
//!
//! Threads: SDL allows every function here only on the main thread, and
//! `thread_class.main` stops a call from any other in safe builds. SDL
//! calls a provider's methods on the main thread too.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const offer = @import("clipboard/offer.zig");
const err = @import("error.zig");
const ownership = @import("ownership.zig");
const thread_class = @import("thread/class.zig");

const Error = err.Error;
const OwnedString = ownership.OwnedString;

/// What a call that puts text on the clipboard can fail with.
pub const TextError = Error || err.InvalidUtf8;

/// Puts a copy of `text` on the clipboard, in place of what was there. An
/// empty string clears the clipboard. A provider set with `setData` is
/// replaced, and SDL calls its `cleanup`. Text that is not UTF-8 is
/// `error.InvalidUtf8` on every system, and leaves the clipboard as it was.
pub fn setText(text: [:0]const u8) TextError!void {
    thread_class.main();
    try err.utf8(text);
    return err.ok(c.clipboard.SDL_SetClipboardText(text));
}

/// The clipboard's text, the caller's: free it with `deinit`. Empty when
/// the clipboard holds no text, and when video is not running (SDL then
/// sets `lastError`). Fails only when SDL cannot allocate the copy.
pub fn getText() Error!OwnedString {
    thread_class.main();
    const text = try err.nonNull(c.clipboard.SDL_GetClipboardText());
    return .adopt(ownership.borrowed(text).?);
}

/// Whether the clipboard holds text that is not empty. False also when
/// video is not running.
pub fn hasText() bool {
    thread_class.main();
    return c.clipboard.SDL_HasClipboardText();
}

/// Puts a copy of `text` in the primary selection: the text that, on X11
/// and Wayland, a middle click pastes. Where the platform has none, SDL
/// keeps it inside the process. An empty string clears it. Text that is not
/// UTF-8 is `error.InvalidUtf8`, as in `setText`.
pub fn setPrimarySelectionText(text: [:0]const u8) TextError!void {
    thread_class.main();
    try err.utf8(text);
    return err.ok(c.clipboard.SDL_SetPrimarySelectionText(text));
}

/// The primary selection's text, the caller's: free it with `deinit`.
/// Empty when there is none, and when video is not running (SDL then sets
/// `lastError`). Fails only when SDL cannot allocate the copy.
pub fn getPrimarySelectionText() Error!OwnedString {
    thread_class.main();
    const text = try err.nonNull(c.clipboard.SDL_GetPrimarySelectionText());
    return .adopt(ownership.borrowed(text).?);
}

/// Whether the primary selection holds text that is not empty. False also
/// when video is not running.
pub fn hasPrimarySelectionText() bool {
    thread_class.main();
    return c.clipboard.SDL_HasPrimarySelectionText();
}

/// Offers data on the clipboard in each of `mime_types`, in place of what
/// was there. SDL copies the list. Nothing is produced now: when someone
/// reads the clipboard in one of the types, SDL calls `context.data` and
/// copies what it returns.
///
/// On macOS, text offered alone (one type, `text/plain;charset=utf-8`) is
/// asked for before `setData` returns, once, and ends at a zero byte: like
/// that of `setText`, it stays on the clipboard after the program has ended,
/// and must be UTF-8, or this fails with `error.InvalidUtf8`. Elsewhere, and
/// among other types, text is handed on as the provider gives it.
/// Any other data is there only until the offer ends.
///
/// Windows' clipboard holds one text and one image, and SDL asks for both
/// before `setData` returns: the first type of `mime_types` that begins with
/// `text`, whatever text it is, which other programs read as plain text, and
/// the first of `image/bmp` and `image/png`. It asks for no other type later,
/// and only this program can read one.
///
/// `context` points to a value whose type has
///
/// - `pub fn data(self, mime_type: [:0]const u8) ?[]const u8`, the bytes
///   for one of the offered types, or null for none. They must stay valid
///   until `data` or `cleanup` is next called. Text is given without a
///   terminator. On macOS a `text/uri-list` that is not UTF-8 counts as none:
///   a file's name is percent-encoded in one.
/// - `pub fn cleanup(self) void`, called once when the offer ends: when
///   the clipboard is set or cleared again, or video quits. It must not
///   itself set the clipboard: `setData` fails there.
///
/// `cleanup` runs exactly once for each call of `setData`, so the context
/// may free itself there. When SDL refuses the offer outright (video is not
/// running, `mime_types` is empty), `setData` calls `cleanup` before it
/// returns the error, as when a text offered alone is not UTF-8 or there is no
/// memory for it, and with `error.InvalidUtf8` for a MIME type that is not
/// UTF-8. What the clipboard held then stays there.
/// When SDL fails after taking the offer (the platform refused it), SDL keeps
/// it and calls `cleanup` when it ends, as for a success. `context` must stay
/// valid until `cleanup` has run, and is not used after.
pub fn setData(mime_types: []const [*:0]const u8, context: anytype) TextError!void {
    thread_class.main();
    const provider: offer.Provider = .of(context);
    if (offer.isEnding()) {
        offer.end(provider);
        err.setError("The clipboard takes no offer while another is cleaned up", .{});
        return error.SdlFailed;
    }
    for (mime_types) |mime_type| err.utf8(std.mem.span(mime_type)) catch |failure| {
        offer.end(provider);
        return failure;
    };
    // SDL takes the offer, and will call cleanup, once video runs and the list is not empty.
    const taken = mime_types.len != 0 and c.init.SDL_WasInit(c.init.SDL_INIT_VIDEO) != 0;
    const name = if (taken and isTextAlone(mime_types))
        offer.Name.beginText(provider, std.mem.span(mime_types[0])) catch |failure| {
            offer.end(provider);
            return failure;
        }
    else
        offer.Name.begin(provider);
    const pending = callback.stored(c.clipboard.SDL_ClipboardDataCallback, "data", name);
    const cleanup = callback.stored(c.clipboard.SDL_ClipboardCleanupCallback, "cleanup", name);
    if (taken) _ = pending.commit();
    const types = ownership.cStrings(mime_types);
    const result = err.ok(c.clipboard.SDL_SetClipboardData(pending.function, cleanup.function, pending.userdata, types, mime_types.len));
    if (!taken) {
        aegis.assert.invariant(result == error.SdlFailed, "zplatform.clipboard: SDL took a clipboard offer setData counted as refused");
        name.withdraw();
    }
    return result;
}

/// Whether macOS is given the text of an offer at once, not on demand: SDL
/// then takes the userdata for the text (UPSTREAM.md).
fn isTextAlone(mime_types: []const [*:0]const u8) bool {
    if (builtin.target.os.tag != .macos or mime_types.len != 1) return false;
    return std.mem.startsWith(u8, std.mem.span(mime_types[0]), "text/plain;charset=utf-8");
}

/// Clears the clipboard, ending any offer from `setData`, whose `cleanup`
/// SDL calls.
pub fn clearData() Error!void {
    thread_class.main();
    return err.ok(c.clipboard.SDL_ClearClipboardData());
}

/// A copy of the clipboard's data in `mime_type`, the caller's: free it with
/// `deinit`. Null when the clipboard holds nothing in that type, and when
/// video is not running (SDL then sets `lastError`). Text comes without its
/// terminator. On Windows every type that begins with `text` is the
/// clipboard's one text.
pub fn getData(mime_type: [:0]const u8) ?ownership.Owned([]const u8) {
    thread_class.main();
    // Nothing has such a type, and macOS ends the program for the question (UPSTREAM.md).
    err.utf8(mime_type) catch return null;
    var size: usize = 0;
    const data = c.clipboard.SDL_GetClipboardData(mime_type, &size) orelse return null;
    const held: ownership.Owned([]const u8) = .adopt(ownership.bytes(data, size));
    // On Windows SDL makes an empty text where there is none (UPSTREAM.md).
    if (size == 0 and !c.clipboard.SDL_HasClipboardData(mime_type)) {
        held.deinit();
        return null;
    }
    return held;
}

/// Whether the clipboard holds data in `mime_type`. False also when video
/// is not running.
pub fn hasData(mime_type: [:0]const u8) bool {
    thread_class.main();
    // As in `getData`.
    err.utf8(mime_type) catch return false;
    return c.clipboard.SDL_HasClipboardData(mime_type);
}

/// The mime types the clipboard offers, the caller's list: free it and its
/// strings with `deinit`. Empty when the clipboard is empty or holds what
/// another program put there (SDL lists only its own offers on most
/// platforms). Fails when video is not running.
pub fn getMimeTypes() Error!ownership.OwnedStrings {
    thread_class.main();
    const array = try err.nonNull(c.clipboard.SDL_GetClipboardMimeTypes(null));
    return .adopt(array, null);
}
