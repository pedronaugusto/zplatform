//! SDL_locale.h, SDL 3.4.22.

pub const SDL_Locale = extern struct {
    language: ?[*:0]const u8,
    country: ?[*:0]const u8,
};

pub extern fn SDL_GetPreferredLocales(count: ?*c_int) ?[*:null]?*SDL_Locale;
