//! What the app says of itself: its name, version and identifier, which the
//! system shows (an About box, a volume mixer). `app.zig` exports what is
//! here.

const c = @import("../c.zig");
const err = @import("../error.zig");
const ownership = @import("../ownership.zig");

const Error = err.Error;

/// The three pieces most apps set.
pub const Metadata = struct {
    /// The app's name, as a user reads it: "My Game 2: Bad Guy's Revenge!".
    name: ?[:0]const u8 = null,
    /// Its version, in any form.
    version: ?[:0]const u8 = null,
    /// Its identifier in reverse-domain form: "com.example.mygame2".
    identifier: ?[:0]const u8 = null,
};

/// Sets the app's name, version and identifier. A null one is removed, as
/// SDL does. Call it before `zplatform.init`: some of it is read only once.
/// SDL copies the strings. `setMetadataProperty` sets the other pieces.
pub fn setMetadata(metadata: Metadata) Error!void {
    return err.ok(c.init.SDL_SetAppMetadata(ownership.cString(metadata.name), ownership.cString(metadata.version), ownership.cString(metadata.identifier)));
}

/// Sets one piece of the app's metadata, named by an
/// `SDL_PROP_APP_METADATA_*` constant of `c.init`. Null removes it. SDL
/// copies the strings. Fails for a name SDL does not list.
pub fn setMetadataProperty(name: [:0]const u8, value: ?[:0]const u8) Error!void {
    return err.ok(c.init.SDL_SetAppMetadataProperty(name, ownership.cString(value)));
}

/// One piece of the app's metadata, or SDL's default for it, or null where
/// there is neither or SDL does not list `name`.
///
/// The string is SDL's. It stays valid until that piece is set again, by
/// this thread or another.
pub fn getMetadataProperty(name: [:0]const u8) ?[:0]const u8 {
    return ownership.borrowed(c.init.SDL_GetAppMetadataProperty(name));
}
