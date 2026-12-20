//! Displays (`SDL_video.h`): a display's ID, what SDL knows of it, and its
//! display modes.
//!
//! The list of displays is `video.getDisplays`. A display's ID stays valid
//! until the display is removed, which SDL reports as
//! `SDL_EVENT_DISPLAY_REMOVED`; a call with a removed display's ID fails.
//! Every function belongs on the main thread and checks that in safe
//! builds.

const std = @import("std");
const c = @import("../c.zig");
const err = @import("../error.zig");
const mirror = @import("../mirror.zig");
const ownership = @import("../ownership.zig");
const pixels = @import("../pixels.zig");
const properties = @import("../properties.zig");
const thread_class = @import("../thread_class.zig");

const Error = err.Error;
const Properties = properties.Properties;
const Rect = c.rect.SDL_Rect;

/// Which way a display is turned.
pub const Orientation = enum(c.video.SDL_DisplayOrientation) {
    /// SDL cannot tell.
    unknown = c.video.SDL_ORIENTATION_UNKNOWN,
    /// Wider than tall, right side up.
    landscape = c.video.SDL_ORIENTATION_LANDSCAPE,
    /// Wider than tall, upside down.
    landscape_flipped = c.video.SDL_ORIENTATION_LANDSCAPE_FLIPPED,
    /// Taller than wide, right side up.
    portrait = c.video.SDL_ORIENTATION_PORTRAIT,
    /// Taller than wide, upside down.
    portrait_flipped = c.video.SDL_ORIENTATION_PORTRAIT_FLIPPED,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.video.SDL_DisplayOrientation;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_ORIENTATION_";
};

/// A display mode, as SDL's `SDL_DisplayMode`, field for field, with the
/// display and the pixel format typed. A pointer to one is a pointer to
/// SDL's, so the modes SDL hands out are read in place.
pub const DisplayMode = extern struct {
    /// The display the mode belongs to.
    displayID: DisplayId,
    /// The pixel format.
    format: pixels.PixelFormat,
    /// The width, in screen coordinates.
    w: c_int,
    /// The height, in screen coordinates.
    h: c_int,
    /// Pixels per screen coordinate: 2 for a mode of 1920x1080 coordinates
    /// in 3840x2160 pixels.
    pixel_density: f32,
    /// The refresh rate in Hz, or 0 when SDL does not know it, rounded to
    /// two decimals.
    refresh_rate: f32,
    /// The refresh rate as a fraction: this over `refresh_rate_denominator`.
    refresh_rate_numerator: c_int,
    /// The refresh rate's denominator.
    refresh_rate_denominator: c_int,
    /// SDL's own data for the mode.
    internal: ?*c.video.SDL_DisplayModeData,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.video.SDL_DisplayMode;

    /// SDL's mode as this type.
    pub fn fromRaw(raw: *const c.video.SDL_DisplayMode) *const DisplayMode {
        return mirror.cast(*const DisplayMode, raw);
    }

    /// SDL's mode as this type, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*const c.video.SDL_DisplayMode) ?*const DisplayMode {
        return if (raw) |mode| fromRaw(mode) else null;
    }

    /// The mode as SDL's type.
    pub fn toRaw(self: *const DisplayMode) *const c.video.SDL_DisplayMode {
        return mirror.cast(*const c.video.SDL_DisplayMode, self);
    }
};

/// A display's ID, as SDL's `SDL_DisplayID`. SDL never reuses an ID while
/// it runs.
pub const DisplayId = enum(c.video.SDL_DisplayID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.video.SDL_DisplayID;

    /// The display's properties: `SDL_PROP_DISPLAY_HDR_ENABLED_BOOLEAN`
    /// everywhere, and the window system's own handle for it on some
    /// (`SDL_PROP_DISPLAY_WINDOWS_HMONITOR_POINTER`,
    /// `SDL_PROP_DISPLAY_WAYLAND_WL_OUTPUT_POINTER`). The group lives as
    /// long as the display.
    pub fn getProperties(self: DisplayId) Error!Properties {
        thread_class.main();
        return @fromBackingInt(try err.nonZero(c.video.SDL_GetDisplayProperties(@backingInt(self))));
    }

    /// The display's name, in UTF-8.
    ///
    /// The string is SDL's. It stays valid until the display is removed or
    /// video quits.
    pub fn getName(self: DisplayId) Error![:0]const u8 {
        thread_class.main();
        return std.mem.span(try err.nonNull(c.video.SDL_GetDisplayName(@backingInt(self))));
    }

    /// The desktop area the display covers, in screen coordinates. The
    /// primary display is often at 0, 0, but need not be.
    pub fn getBounds(self: DisplayId) Error!Rect {
        thread_class.main();
        var rect: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        try err.ok(c.video.SDL_GetDisplayBounds(@backingInt(self), &rect));
        return rect;
    }

    /// The part of `getBounds` a window can use: less the menu bar, dock or
    /// taskbar the system keeps there.
    pub fn getUsableBounds(self: DisplayId) Error!Rect {
        thread_class.main();
        var rect: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        try err.ok(c.video.SDL_GetDisplayUsableBounds(@backingInt(self), &rect));
        return rect;
    }

    /// The display's orientation when it is not rotated: `unknown` when SDL
    /// cannot tell, which includes an ID that names no display.
    pub fn getNaturalOrientation(self: DisplayId) Orientation {
        thread_class.main();
        return std.enums.fromInt(Orientation, c.video.SDL_GetNaturalDisplayOrientation(@backingInt(self))) orelse .unknown;
    }

    /// The display's orientation now: `unknown` when SDL cannot tell, which
    /// includes an ID that names no display.
    pub fn getCurrentOrientation(self: DisplayId) Orientation {
        thread_class.main();
        return std.enums.fromInt(Orientation, c.video.SDL_GetCurrentDisplayOrientation(@backingInt(self))) orelse .unknown;
    }

    /// The scale the user expects content on the display drawn at, from
    /// the system's DPI setting: 2 for 200%. A window's own is
    /// `Window.getDisplayScale`, which the system may set apart.
    pub fn getContentScale(self: DisplayId) Error!f32 {
        thread_class.main();
        const scale = c.video.SDL_GetDisplayContentScale(@backingInt(self));
        if (scale == 0) return error.SdlFailed;
        return scale;
    }

    /// The modes a fullscreen window can use on the display, largest
    /// first: by width, height, bits per pixel, pixel layout, refresh rate
    /// (highest first), then pixel density (lowest first). Empty where the
    /// display offers no mode change.
    ///
    /// The modes are a copy, in the one allocation `deinit` frees.
    pub fn getFullscreenModes(self: DisplayId) Error!ownership.Owned([]const *const DisplayMode) {
        thread_class.main();
        var count: c_int = 0;
        const array = try err.nonNull(c.video.SDL_GetFullscreenDisplayModes(@backingInt(self), &count));
        return .adopt(mirror.cast([]const *const DisplayMode, ownership.pointerSlice(array, count)));
    }

    /// The fullscreen mode of the display closest to `w` by `h` pixels at
    /// `refresh_rate` (0 for the desktop's): the smallest at least that
    /// large, of the nearest aspect ratio, then refresh rate, then the
    /// most bits per pixel. Modes of pixel density above 1 count only
    /// with `include_high_density_modes`. Fails when every mode is
    /// smaller.
    pub fn getClosestFullscreenMode(self: DisplayId, w: c_int, h: c_int, refresh_rate: f32, include_high_density_modes: bool) Error!DisplayMode {
        thread_class.main();
        var closest: c.video.SDL_DisplayMode = undefined;
        try err.ok(c.video.SDL_GetClosestFullscreenDisplayMode(@backingInt(self), w, h, refresh_rate, include_high_density_modes, &closest));
        return DisplayMode.fromRaw(&closest).*;
    }

    /// The display's mode on the desktop: the one it returns to when a
    /// fullscreen window that changed it leaves.
    ///
    /// The mode is SDL's own. It stays valid until the display is removed
    /// or video quits; SDL rewrites it in place when the desktop's mode
    /// changes (`SDL_EVENT_DISPLAY_DESKTOP_MODE_CHANGED`).
    pub fn getDesktopMode(self: DisplayId) Error!*const DisplayMode {
        thread_class.main();
        return DisplayMode.fromRaw(try err.nonNull(c.video.SDL_GetDesktopDisplayMode(@backingInt(self))));
    }

    /// The display's mode now, which a fullscreen window may have changed.
    ///
    /// The mode is SDL's own: its entry in the display's list. It stays
    /// valid until the display's mode or its list of modes changes
    /// (`SDL_EVENT_DISPLAY_CURRENT_MODE_CHANGED`, or the window system
    /// rebuilding the list as SDL pumps events), the display is removed or
    /// video quits; copy it to keep it.
    pub fn getCurrentMode(self: DisplayId) Error!*const DisplayMode {
        thread_class.main();
        return DisplayMode.fromRaw(try err.nonNull(c.video.SDL_GetCurrentDisplayMode(@backingInt(self))));
    }
};
