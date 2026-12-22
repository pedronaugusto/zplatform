//! Opening a URL in the program the user has for it (`SDL_misc.h`).

const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const thread_class = @import("thread/class.zig");

const Error = err.Error;

/// What `openUrl` fails with: SDL's failure, and `error.InvalidUrl` for text
/// `isUrl` refuses, for which SDL was not called.
pub const OpenUrlError = Error || error{InvalidUrl};

/// Opens `url` in the program the user has for it: a web page in the
/// browser, a folder's `file:///` URL in the file manager.
///
/// Success means that a program was asked to, not that the page is there or
/// that anything opened: on Linux SDL may start `xdg-open` and not wait for
/// it. The program may cover the app's window or take its focus.
///
/// The call allocates, and can take a while. On Linux, where SDL has a
/// connection to the desktop's session bus, it asks there first and waits as
/// long as D-Bus does by default. Under Wayland it also waits for the
/// compositor to answer, with no limit.
///
/// `url` must be one by `isUrl`, or it fails with `error.InvalidUrl`. That
/// is not a check that the URL is harmless: whatever its scheme, it opens the
/// program the system has for it, and a `file:` one may run what it names.
/// For text from strangers, keep a list of the schemes the program means to
/// open ("https", "mailto"), and look there first.
///
/// Main thread only.
pub fn openUrl(url: [:0]const u8) OpenUrlError!void {
    thread_class.main();
    if (!isUrl(url)) return error.InvalidUrl;
    return err.ok(c.misc.SDL_OpenURL(url));
}

/// Whether `openUrl` takes `text`. It refuses only what is not safe to hand
/// to a system, since SDL looks at nothing (UPSTREAM.md), and is the same on
/// each:
///
/// - text that does not start with a scheme as RFC 3986 has it: a letter,
///   then letters, digits, "+", "-" and ".", then a colon. Windows would run
///   a program given by its path, and `xdg-open` would take a leading "-" for
///   an option;
/// - a scheme of one letter, which is a drive on Windows ("C:");
/// - invalid UTF-8, which stops the program on macOS;
/// - an ASCII control character, a NUL among them, where C would end the
///   text;
/// - "%00" in a `file:` URL. On Linux SDL can decode it, and open the path
///   before it: "run.sh%00.pdf" opens "run.sh".
///
/// Everything else passes as it is, whether or not it keeps to RFC 3986: a
/// space, a letter beyond ASCII, brackets, an IPv6 zone. macOS encodes what
/// it must itself. A scheme with a dot passes too, so "tool.exe:x" does. SDL
/// gives it to Windows' `ShellExecuteW` unchanged, and whether that looks for
/// a program for the scheme or for a file of that name is not known here.
///
/// It allocates nothing and does not call SDL. Any thread may call it.
pub fn isUrl(text: []const u8) bool {
    const colon = std.mem.findScalar(u8, text, ':') orelse return false;
    const scheme = text[0..colon];
    if (scheme.len < 2 or !std.ascii.isAlphabetic(scheme[0])) return false;
    for (scheme) |byte| switch (byte) {
        'a'...'z', 'A'...'Z', '0'...'9', '+', '-', '.' => {},
        else => return false,
    };
    for (text) |byte| if (byte < 0x20 or byte == 0x7f) return false;
    if (!std.unicode.utf8ValidateSlice(text)) return false;
    return !(std.ascii.eqlIgnoreCase(scheme, "file") and std.mem.find(u8, text, "%00") != null);
}
