//! The offers that `clipboard.setData` made and that have not ended. Not part
//! of the API.
//!
//! SDL is given a name for an offer in place of a pointer to the app's context,
//! since on macOS it uses what it was given in ways its other callbacks do
//! not (UPSTREAM.md). The system's pasteboard keeps the name after SDL has
//! cleaned the offer up, and asks by it again: `Name.data` finds nothing then.
//! And SDL reads the name of text offered alone as the text itself, which is
//! what `beginText` makes of it.
//!
//! The offers are the main thread's, as every call on the clipboard is.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("../c.zig");
const callback = @import("../callback.zig");
const err = @import("../error.zig");
const ownership = @import("../ownership.zig");

/// The app's context, and its two methods.
pub const Provider = struct {
    context: *anyopaque,
    data_fn: *const fn (context: *anyopaque, mime_type: [:0]const u8) ?[]const u8,
    cleanup_fn: *const fn (context: *anyopaque) void,

    /// The provider that `context` points to.
    pub fn of(context: anytype) Provider {
        const Context = @TypeOf(context);
        const by_pointer = switch (@typeInfo(Context)) {
            .pointer => |pointer| pointer.size == .one,
            else => false,
        };
        if (!by_pointer) @compileError("the clipboard takes a pointer to its provider, which outlives the offer, not " ++ @typeName(Context));
        const methods = struct {
            fn data(erased: *anyopaque, mime_type: [:0]const u8) ?[]const u8 {
                return callback.contextOf(Context, erased).data(mime_type);
            }
            fn cleanup(erased: *anyopaque) void {
                callback.contextOf(Context, erased).cleanup();
            }
        };
        return .{ .context = callback.view(anyopaque, context), .data_fn = methods.data, .cleanup_fn = methods.cleanup };
    }

    /// The bytes for `mime_type`, or null for none.
    pub fn data(self: Provider, mime_type: [:0]const u8) ?[]const u8 {
        return self.data_fn(self.context, mime_type);
    }

    /// Tells the context that its offer ended.
    pub fn cleanup(self: Provider) void {
        self.cleanup_fn(self.context);
    }
};

/// One offer, from before SDL is given it until it is cleaned up.
const Offer = struct {
    name: *Name,
    provider: Provider,
    /// The bytes SDL was last given where they are a copy, in SDL's memory
    /// and with a zero behind them.
    copy: ?[:0]u8 = null,
    /// Whether `copy` is all the offer holds, the provider having been asked.
    is_text: bool = false,
};

/// SDL holds one offer, and while it takes the next, both.
var offers: [2]?Offer = .{ null, null };

/// The last number given as a name.
var numbers: usize = 0;

/// Whether a provider's `cleanup` is running.
var ending = false;

/// Whether a provider's `cleanup` is running. SDL drops an offer made then,
/// without cleaning it up (UPSTREAM.md).
pub fn isEnding() bool {
    return ending;
}

/// What SDL is given for an offer: the callbacks' userdata.
pub const Name = opaque {
    /// Records an offer of `provider`'s data, which is asked for when it is
    /// read.
    pub fn begin(provider: Provider) *Name {
        numbers += 1;
        // safe: a name is only compared with others, and nothing reads through it.
        const name: *Name = @ptrFromInt(numbers);
        add(.{ .name = name, .provider = provider });
        return name;
    }

    /// Records an offer of text alone, which `provider` is asked for now. The
    /// name is a copy of the text with a zero behind it. Fails for text that is
    /// not UTF-8 up to its first zero, which is where the system reads to, and
    /// with SDL's message set when there is no memory for the copy. `provider`
    /// is then not recorded, and still to be told of its end.
    pub fn beginText(provider: Provider, mime_type: [:0]const u8) (err.Error || err.InvalidUtf8)!*Name {
        const bytes = provider.data(mime_type) orelse "";
        try err.utf8(std.mem.sliceTo(bytes, 0));
        const text = terminated(bytes) orelse return error.SdlFailed;
        const name = callback.view(Name, text.ptr);
        add(.{ .name = name, .provider = provider, .copy = text, .is_text = true });
        return name;
    }

    /// SDL's data callback. SDL 3.4 never passes a null mime type, which its
    /// header allows; the answer to one is no data, as it is once the offer has
    /// ended.
    pub fn data(self: *Name, mime_type: ?[:0]const u8, size: ?*usize) ?*const anyopaque {
        const out = size orelse return null;
        out.* = 0;
        const offer = find(self) orelse return null;
        if (offer.is_text) {
            const text = offer.copy.?;
            out.* = text.len;
            return text.ptr;
        }
        const wanted = mime_type orelse return null;
        const bytes = offer.provider.data(wanted) orelse return null;
        // SDL reads this one type up to a zero on macOS, whatever the size (UPSTREAM.md).
        if (!std.mem.eql(u8, wanted, "text/uri-list")) {
            out.* = bytes.len;
            return bytes.ptr;
        }
        const list = terminated(bytes) orelse return null;
        // The provider may have ended the offer meanwhile.
        const asked = find(self) orelse {
            c.stdinc.SDL_free(list.ptr);
            return null;
        };
        if (asked.copy) |last| c.stdinc.SDL_free(last.ptr);
        asked.copy = list;
        out.* = list.len;
        return list.ptr;
    }

    /// SDL's cleanup callback: the end of a committed offer. SDL calls it
    /// again when a provider's `cleanup` clears the clipboard, and that call
    /// does nothing.
    pub fn cleanup(self: *Name) void {
        const provider = take(self) orelse return;
        callback.stored(c.clipboard.SDL_ClipboardDataCallback, "data", self).release();
        end(provider);
    }

    /// The end of an offer that SDL refused, and whose registration was not
    /// committed.
    pub fn withdraw(self: *Name) void {
        end(take(self) orelse return);
    }
};

/// Tells `provider`, whose offer is no longer recorded, that it ended.
pub fn end(provider: Provider) void {
    const outer = ending;
    ending = true;
    defer ending = outer;
    provider.cleanup();
}

fn add(offer: Offer) void {
    for (&offers) |*slot| {
        if (slot.* != null) continue;
        slot.* = offer;
        return;
    }
    aegis.assert.never("zplatform.clipboard: SDL cleans up an offer before it takes another");
}

fn find(name: *const Name) ?*Offer {
    for (&offers) |*slot| {
        if (slot.*) |*offer| if (offer.name == name) return offer;
    }
    return null;
}

/// Ends the record of `name`'s offer and gives back its provider.
fn take(name: *const Name) ?Provider {
    for (&offers) |*slot| {
        const offer = slot.* orelse continue;
        if (offer.name != name) continue;
        slot.* = null;
        if (offer.copy) |copy| c.stdinc.SDL_free(copy.ptr);
        return offer.provider;
    }
    return null;
}

/// A copy of `bytes` with a zero behind it, in SDL's memory, or null when
/// there is none.
fn terminated(bytes: []const u8) ?[:0]u8 {
    const copy = ownership.handOver(u8, bytes, 0) orelse return null;
    return copy[0..bytes.len :0];
}
