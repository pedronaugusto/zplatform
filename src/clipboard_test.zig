const std = @import("std");
const builtin = @import("builtin");
const callback = @import("callback.zig");
const clipboard = @import("clipboard.zig");
const err = @import("error.zig");
const init = @import("init.zig");
const ownership = @import("ownership.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const video: init.InitFlags = .{ .video = true };
const text_mime = "text/plain;charset=utf-8";

/// Starts video on the offscreen driver, whose clipboard SDL keeps in the
/// process; `init.quitSubSystem(video)` stops it.
fn startVideo() !void {
    try headless.setUp();
    try init.init(video);
}

/// A provider that offers two images and counts its calls.
const Offer = struct {
    png: []const u8 = "\x89PNG pretend",
    asked: usize = 0,
    cleaned: usize = 0,

    pub fn data(self: *Offer, mime_type: [:0]const u8) ?[]const u8 {
        self.asked += 1;
        if (std.mem.eql(u8, mime_type, "image/png")) return self.png;
        if (std.mem.eql(u8, mime_type, "text/x-empty")) return "";
        return null;
    }

    pub fn cleanup(self: *Offer) void {
        self.cleaned += 1;
    }
};

fn liveBaseline() ?usize {
    return callback.live();
}

test "text round-trips through the clipboard, and an empty string clears it" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(video);
    try clipboard.setText("hello, clipboard");
    try expect(clipboard.hasText());
    const text = try clipboard.getText();
    defer text.deinit();
    try expectEqualStrings("hello, clipboard", text.items);
    try expect(clipboard.hasData(text_mime));
    const mimes = try clipboard.getMimeTypes();
    defer mimes.deinit();
    try expectEqual(@as(usize, 1), mimes.len());
    try expectEqualStrings(text_mime, mimes.at(0));

    try clipboard.setText("");
    try expect(!clipboard.hasText());
    const none = try clipboard.getText();
    defer none.deinit();
    try expectEqualStrings("", none.items);
}

test "the primary selection is kept apart from the clipboard" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(video);
    try clipboard.setText("clip");
    try clipboard.setPrimarySelectionText("selected");
    try expect(clipboard.hasPrimarySelectionText());
    const selected = try clipboard.getPrimarySelectionText();
    defer selected.deinit();
    try expectEqualStrings("selected", selected.items);
    const clip = try clipboard.getText();
    defer clip.deinit();
    try expectEqualStrings("clip", clip.items);
    try clipboard.setPrimarySelectionText("");
    try expect(!clipboard.hasPrimarySelectionText());
    try clipboard.clearData();
}

test "a provider is asked per read, and cleaned up once when replaced" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(video);
    const before = liveBaseline();
    var offer: Offer = .{};
    try clipboard.setData(&.{ "image/png", "text/x-empty", "text/x-nothing" }, &offer);
    if (before) |count| try expectEqual(count + 1, callback.live().?);
    try expect(clipboard.hasData("image/png"));
    try expect(!clipboard.hasData("image/jpeg"));
    try expect(!clipboard.hasText());

    const png = clipboard.getData("image/png").?;
    defer png.deinit();
    try expectEqualStrings(offer.png, png.items);
    const empty = clipboard.getData("text/x-empty").?;
    defer empty.deinit();
    try expectEqual(@as(usize, 0), empty.items.len);
    // Offered, but the provider has nothing for it.
    try expectEqual(@as(?ownership.Owned([]const u8), null), clipboard.getData("text/x-nothing"));
    // Not offered: the provider is not asked.
    const asked = offer.asked;
    try expectEqual(@as(?ownership.Owned([]const u8), null), clipboard.getData("image/jpeg"));
    try expectEqual(asked, offer.asked);

    const mimes = try clipboard.getMimeTypes();
    defer mimes.deinit();
    try expectEqual(@as(usize, 3), mimes.len());
    try expectEqualStrings("text/x-nothing", mimes.at(2));

    try expectEqual(@as(usize, 0), offer.cleaned);
    try clipboard.setText("replaced");
    try expectEqual(@as(usize, 1), offer.cleaned);
    if (before) |count| try expectEqual(count, callback.live().?);
    try clipboard.clearData();
    try expectEqual(@as(usize, 1), offer.cleaned);
}

test "a provider is cleaned up by clearData and by video quitting" {
    try headless.setUp();
    try startVideo();
    const before = liveBaseline();
    var first: Offer = .{};
    try clipboard.setData(&.{"image/png"}, &first);
    try clipboard.clearData();
    try expectEqual(@as(usize, 1), first.cleaned);
    const empty = try clipboard.getMimeTypes();
    defer empty.deinit();
    try expectEqual(@as(usize, 0), empty.len());

    var second: Offer = .{};
    try clipboard.setData(&.{"image/png"}, &second);
    var third: Offer = .{};
    try clipboard.setData(&.{"image/png"}, &third);
    try expectEqual(@as(usize, 1), second.cleaned);
    try expectEqual(@as(usize, 0), third.cleaned);
    init.quitSubSystem(video);
    try expectEqual(@as(usize, 1), third.cleaned);
    if (before) |count| try expectEqual(count, callback.live().?);
}

/// A provider of one text, which it writes over when it is cleaned up.
const TextOffer = struct {
    text: [5]u8 = "hello".*,
    asked: usize = 0,
    cleaned: usize = 0,

    pub fn data(self: *TextOffer, _: [:0]const u8) ?[]const u8 {
        self.asked += 1;
        return &self.text;
    }

    pub fn cleanup(self: *TextOffer) void {
        self.cleaned += 1;
        self.text = @splat('x');
    }
};

test "text offered alone is read as text, and on macOS asked for at once" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(video);
    const before = liveBaseline();
    var offer: TextOffer = .{};
    try clipboard.setData(&.{text_mime}, &offer);
    const at_once = builtin.target.os.tag == .macos;
    try expectEqual(@as(usize, if (at_once) 1 else 0), offer.asked);
    for (0..2) |_| {
        const text = try clipboard.getText();
        defer text.deinit();
        try expectEqualStrings("hello", text.items);
    }
    if (at_once) try expectEqual(@as(usize, 1), offer.asked);
    try expectEqual(@as(usize, 0), offer.cleaned);

    var next: TextOffer = .{ .text = "other".* };
    try clipboard.setData(&.{text_mime}, &next);
    try expectEqual(@as(usize, 1), offer.cleaned);
    const text = try clipboard.getText();
    defer text.deinit();
    try expectEqualStrings("other", text.items);
    try clipboard.clearData();
    try expectEqual(@as(usize, 1), next.cleaned);
    if (before) |count| try expectEqual(count, callback.live().?);
}

test "text that is not UTF-8 is refused, and the clipboard stays as it was" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(video);
    try clipboard.setText("kept");
    try clipboard.setPrimarySelectionText("selected");
    try expectError(error.InvalidUtf8, clipboard.setText("cut \xe2\x82"));
    try expectError(error.InvalidUtf8, clipboard.setPrimarySelectionText("\xff"));

    // Offered alone it is the provider's bytes, which macOS is given at once.
    const before = liveBaseline();
    var offer: TextOffer = .{ .text = "he\xfflo".* };
    if (builtin.target.os.tag == .macos) {
        try expectError(error.InvalidUtf8, clipboard.setData(&.{text_mime}, &offer));
        try expectEqual(@as(usize, 1), offer.cleaned);
        if (before) |count| try expectEqual(count, callback.live().?);
    }
    const kept = try clipboard.getText();
    defer kept.deinit();
    try expectEqualStrings("kept", kept.items);
    const selected = try clipboard.getPrimarySelectionText();
    defer selected.deinit();
    try expectEqualStrings("selected", selected.items);

    if (builtin.target.os.tag != .macos) {
        try clipboard.setData(&.{text_mime}, &offer);
        const given = try clipboard.getText();
        defer given.deinit();
        try expectEqualStrings("he\xfflo", given.items);
        try clipboard.clearData();
        try expectEqual(@as(usize, 1), offer.cleaned);
    }
}

test "a MIME type that is not UTF-8 is refused, and the clipboard stays as it was" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(video);
    try clipboard.setText("kept");
    const before = liveBaseline();
    var offer: TextOffer = .{};
    try expectError(error.InvalidUtf8, clipboard.setData(&.{ text_mime, "text/\xff" }, &offer));
    try expectEqual(@as(usize, 1), offer.cleaned);
    try expectEqual(@as(usize, 0), offer.asked);
    if (before) |count| try expectEqual(count, callback.live().?);
    try expect(!clipboard.hasData("text/\xff"));
    try expectEqual(@as(?ownership.Owned([]const u8), null), clipboard.getData("text/\xff"));
    const kept = try clipboard.getText();
    defer kept.deinit();
    try expectEqualStrings("kept", kept.items);
}

/// A provider whose `cleanup` offers another, and clears the clipboard.
const Chain = struct {
    next: *Offer,
    refused: bool = false,
    cleaned: usize = 0,

    pub fn data(_: *Chain, _: [:0]const u8) ?[]const u8 {
        return null;
    }

    pub fn cleanup(self: *Chain) void {
        self.cleaned += 1;
        if (clipboard.setData(&.{"image/png"}, self.next)) |_| {} else |_| self.refused = true;
        clipboard.clearData() catch {};
    }
};

test "an offer made while another is cleaned up is refused" {
    try headless.setUp();
    try startVideo();
    defer init.quitSubSystem(video);
    const before = liveBaseline();
    var next: Offer = .{};
    var chain: Chain = .{ .next = &next };
    try clipboard.setData(&.{"image/png"}, &chain);
    try clipboard.clearData();
    try expect(chain.refused);
    try expectEqual(@as(usize, 1), chain.cleaned);
    try expectEqual(@as(usize, 1), next.cleaned);
    if (before) |count| try expectEqual(count, callback.live().?);

    // The clipboard takes offers again.
    var after: Offer = .{};
    try clipboard.setData(&.{"image/png"}, &after);
    try expect(clipboard.hasData("image/png"));
    try clipboard.clearData();
    try expectEqual(@as(usize, 1), after.cleaned);
}

test "a refused offer is cleaned up before setData returns" {
    try headless.setUp();
    try expect(!init.wasInit(video).video);
    const before = liveBaseline();
    var offer: Offer = .{};
    try expectError(error.SdlFailed, clipboard.setData(&.{"image/png"}, &offer));
    try expectEqual(@as(usize, 1), offer.cleaned);
    if (before) |count| try expectEqual(count, callback.live().?);

    try startVideo();
    defer init.quitSubSystem(video);
    // No mime type to offer.
    var nothing: Offer = .{};
    try expectError(error.SdlFailed, clipboard.setData(&.{}, &nothing));
    try expectEqual(@as(usize, 1), nothing.cleaned);
    if (before) |count| try expectEqual(count, callback.live().?);
}

test "without video, the setters fail and the getters find nothing" {
    try headless.setUp();
    // Each test that starts video stops it.
    try expect(!init.wasInit(video).video);
    try expectError(error.SdlFailed, clipboard.setText("x"));
    try expect(std.mem.find(u8, err.lastError(), "initialized") != null);
    try expectError(error.SdlFailed, clipboard.setPrimarySelectionText("x"));
    try expectError(error.SdlFailed, clipboard.clearData());
    try expectError(error.SdlFailed, clipboard.getMimeTypes());
    try expect(!clipboard.hasText());
    try expect(!clipboard.hasPrimarySelectionText());
    try expect(!clipboard.hasData("image/png"));
    try expectEqual(@as(?ownership.Owned([]const u8), null), clipboard.getData("image/png"));
    const text = try clipboard.getText();
    defer text.deinit();
    try expectEqualStrings("", text.items);
    const selected = try clipboard.getPrimarySelectionText();
    defer selected.deinit();
    try expectEqualStrings("", selected.items);
}
