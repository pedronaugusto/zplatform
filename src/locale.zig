//! The languages the user prefers (`SDL_locale.h`).
//!
//!     if (locale.getPreferred()) |preferred| {
//!         defer preferred.deinit();
//!         for (preferred.items) |wanted| {
//!             if (translationFor(wanted.language(), wanted.country())) |found| return found;
//!         }
//!     }
//!
//! `events.EventType.locale_changed` says the user changed them.

const c = @import("c.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");

/// A language, and perhaps where it is spoken. It is part of the list it
/// came in, and lives as long as that.
pub const Locale = opaque {
    /// SDL's struct, which a `*Locale` points to.
    pub const Raw = c.locale.SDL_Locale;

    /// SDL's struct.
    pub fn toRaw(self: *const Locale) *const Raw {
        return mirror.cast(*const Raw, self);
    }

    /// The language: an ISO 639 code such as "en", or "POSIX" in a Linux
    /// environment that says so. On macOS a second part SDL does not take
    /// for the country stays in it ("zh-Hant"). It is empty only for an empty
    /// entry of the app's own `SDL_HINT_PREFERRED_LOCALES`.
    pub fn language(self: *const Locale) [:0]const u8 {
        // SDL starts an entry at the comma of an empty one before it.
        var text = ownership.borrowed(self.toRaw().language) orelse return "";
        while (text.len > 0 and text[0] == ',') text = text[1..];
        return text;
    }

    /// The country: an ISO 3166 code such as "US", or null when there is
    /// none. It is whatever follows the last separator in the system's name
    /// for the locale, so it can also be a region's number ("419", Latin
    /// America), a script ("Hans" of "zh-Hans") or a variant ("valencia" of
    /// Windows' "ca-ES-valencia"). Compare it with the countries you know.
    pub fn country(self: *const Locale) ?[:0]const u8 {
        const text = ownership.borrowed(self.toRaw().country) orelse return null;
        return if (text.len == 0) null else text;
    }
};

/// The locales the user prefers, the most wanted first, in memory the caller
/// frees with `deinit`: one allocation of SDL's, which holds the strings too.
/// Null when there are none to report (a Linux environment that
/// names none, or only "C"), or no memory, which SDL does not tell apart.
///
/// They are the operating system's, or `SDL_HINT_PREFERRED_LOCALES`'s when
/// that is set. SDL keeps the first 127 bytes of the list, about 20 locales:
/// the last of a longer one is missing or cut short. On Linux SDL reads
/// `LANG` and then `LANGUAGE`, and not the `LC_` variables.
///
/// SDL's header does not call it thread-safe: call it from one thread at a
/// time.
pub fn getPreferred() ?ownership.Owned([]const *Locale) {
    // SDL's count takes in entries it never made (UPSTREAM.md), so the list
    // is read to its NULL.
    const array = c.locale.SDL_GetPreferredLocales(null) orelse return null;
    var list = ownership.pointerSlice(array, null);
    // A comma at the end of the list leaves an entry with no language.
    if (list.len > 0 and list[list.len - 1].language == null) list = list[0 .. list.len - 1];
    return .adopt(mirror.cast([]const *Locale, list));
}
