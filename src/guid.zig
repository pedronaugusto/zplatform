//! GUIDs: 16-byte IDs SDL gives joysticks and other devices
//! (`SDL_guid.h`).
//!
//! A `Guid` is SDL's own struct. Its text form is 32 lowercase hex digits,
//! the bytes in order: `std.fmt.bytesToHex(guid.data, .lower)` writes it, as
//! `SDL_GUIDToString` does.

const c = @import("c.zig");

/// A 16-byte ID, as SDL's `SDL_GUID`.
pub const Guid = c.guid.SDL_GUID;

/// The GUID that `text` spells as hex digits, two per byte, either case.
/// SDL reads up to 32 digits and never fails: a character that is no hex
/// digit reads as the digit 0, an odd last digit is ignored, and the bytes
/// past the end of `text` are 0.
pub fn fromString(text: [:0]const u8) Guid {
    return c.guid.SDL_StringToGUID(text);
}
