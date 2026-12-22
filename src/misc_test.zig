const std = @import("std");
const err = @import("error.zig");
const misc = @import("misc.zig");
const headless = @import("testing/headless.zig");

const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

// No test here gives openUrl a URL it takes: that would open one. Each text
// openUrl is given names nothing that exists, so that a broken check would
// open nothing either.

test "isUrl takes the links people use, well-formed by RFC 3986 or not" {
    try headless.setUp();
    for ([_][]const u8{
        "https://example.com",
        "https://example.com/a/b;c=1,2?q=a%20b&r=/?#top/?",
        "HTTP://EXAMPLE.COM:80/%C3%A9",
        "https://user:pass@example.com:8080/x",
        "http://[2001:db8::7:1]:8080/x?y#z",
        "file:///home/user/a%20file.txt",
        "mailto:user@example.com?subject=hi",
        "steam://run/480",
        "x-app.test+1:anything",
        "tel:+1-201-555-0123",
        // What RFC 3986 has only encoded, or not at all.
        "https://example.com/list?tag[]=a",
        "https://de.wikipedia.org/wiki/K\xc3\xb6ln",
        "https://example.com/a b",
        "file:///home/user/a file.txt",
        "http://[fe80::1%25en0]/",
        "http://[fe80::1%en0]/",
        "https://example.com/{x}|\\^`\"<y>",
        "https://example.com/100%",
        "https://example.com/#a#b",
        // The last code points before and after the surrogates, and an emoji.
        "https://example.com/\xed\x9f\xbf\xee\x80\x80\xf0\x9f\x98\x80",
        // A NUL's encoding cuts a path, and only a file has one.
        "https://example.com/?q=%00",
        "file:///home/user/%0a",
        // A scheme is enough.
        "ab:",
        "about:blank",
    }) |url| {
        errdefer std.debug.print("refused: {s}\n", .{url});
        try expectEqual(true, misc.isUrl(url));
    }
}

test "isUrl refuses what is not safe to hand on" {
    try headless.setUp();
    for ([_][]const u8{
        // No scheme, or none that is one.
        "",
        ":",
        "example.com",
        "/usr/bin/true",
        "tool.exe",
        "-option",
        "--help:x",
        "://example.com",
        " http://example.com",
        "1http://example.com",
        "ht tp://example.com",
        "ht_tp://example.com",
        "h\xc3\xb6://example.com",
        // A Windows path.
        "C:/Windows/x.exe",
        "C:\\Windows\\x.exe",
        "c:x",
        "\\\\server\\share\\x.exe",
        // Control characters.
        "http://example.com/\x00",
        "http://example.com/\x01",
        "http://example.com/\n",
        "http://example.com/\x1f",
        "http://example.com/\x7f",
        // Invalid UTF-8: a byte that is none, a sequence cut short, one too
        // long for what it says, and a surrogate.
        "http://example.com/\xff",
        "http://example.com/\xc3",
        "http://example.com/\xc0\xaf",
        "http://example.com/\xed\xa0\x80",
        // A path that would end early.
        "file:///home/user/run.sh%00.pdf",
        "FILE:///home/user/run.sh%00",
        "file:x%00",
    }) |text| {
        errdefer std.debug.print("taken: {x}\n", .{text});
        try expectEqual(false, misc.isUrl(text));
    }
}

test "openUrl refuses what isUrl does before SDL sees it" {
    try headless.setUp();
    err.clearError();
    for ([_][:0]const u8{ "\x01", "zplatform-no-such-scheme:\x01", "zplatform-no-such-scheme:\xff" }) |text| {
        try expectError(error.InvalidUrl, misc.openUrl(text));
    }
    try std.testing.expectEqualStrings("", err.lastError());
}
