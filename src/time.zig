//! Wall-clock time and the calendar (`SDL_time.h`).
//!
//! A `Time` is SDL's `SDL_Time`: nanoseconds since 1970-01-01 00:00:00 UTC,
//! as a signed 64-bit integer, here an aegis instant on std's real clock. A
//! `DateTime` is SDL's own struct of calendar fields. Every function is safe
//! on any thread except `getDateTimeLocalePreferences`.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const err = @import("error.zig");

const Error = err.Error;

/// A wall-clock time, as SDL's `SDL_Time`: nanoseconds since the Unix
/// epoch, negative before it.
pub const Time = aegis.units.Instant(std.Io.Clock.real, .nanosecond, i64);

/// A time as calendar fields, SDL's own struct: `year`, `month` (1 to 12),
/// `day` (1 to 31), `hour`, `minute`, `second`, `nanosecond`,
/// `day_of_week` (0 to 6, Sunday first) and `utc_offset` in seconds.
pub const DateTime = c.time.SDL_DateTime;

/// The order the user's locale writes a date in.
pub const DateFormat = enum(c.time.SDL_DateFormat) {
    /// Year, month, day: ISO 8601.
    yyyymmdd = c.time.SDL_DATE_FORMAT_YYYYMMDD,
    /// Day, month, year.
    ddmmyyyy = c.time.SDL_DATE_FORMAT_DDMMYYYY,
    /// Month, day, year.
    mmddyyyy = c.time.SDL_DATE_FORMAT_MMDDYYYY,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.time.SDL_DateFormat;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_DATE_FORMAT_";
};

/// The clock the user's locale writes a time in.
pub const TimeFormat = enum(c.time.SDL_TimeFormat) {
    /// 0 to 23 hours.
    @"24hr" = c.time.SDL_TIME_FORMAT_24HR,
    /// 1 to 12 hours, with AM and PM.
    @"12hr" = c.time.SDL_TIME_FORMAT_12HR,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.time.SDL_TimeFormat;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_TIME_FORMAT_";
};

/// How the user's locale writes dates and times.
pub const LocalePreferences = struct {
    /// The order of a date's fields.
    date: DateFormat,
    /// The clock of a time.
    time: TimeFormat,
};

/// How the user's locale writes dates and times, read from the system.
/// Read it again when SDL reports `SDL_EVENT_LOCALE_CHANGED`.
///
/// SDL does not make it thread-safe: call it from one thread at a time.
pub fn getDateTimeLocalePreferences() Error!LocalePreferences {
    var date: c.time.SDL_DateFormat = c.time.SDL_DATE_FORMAT_YYYYMMDD;
    var time: c.time.SDL_TimeFormat = c.time.SDL_TIME_FORMAT_24HR;
    try err.ok(c.time.SDL_GetDateTimeLocalePreferences(&date, &time));
    return .{
        .date = std.enums.fromInt(DateFormat, date) orelse
            aegis.assert.never("SDL_GetDateTimeLocalePreferences writes one of SDL_DateFormat's values"),
        .time = std.enums.fromInt(TimeFormat, time) orelse
            aegis.assert.never("SDL_GetDateTimeLocalePreferences writes one of SDL_TimeFormat's values"),
    };
}

/// The wall-clock time now.
pub fn getCurrent() Error!Time {
    var ticks: c.stdinc.SDL_Time = 0;
    try err.ok(c.time.SDL_GetCurrentTime(&ticks));
    return .fromRaw(ticks);
}

/// `time` as calendar fields: in UTC, or in the system's time zone when
/// `local` is true. Fails for a time the system cannot convert, and for one in
/// the part of a second at the start of `Time`'s range, before its first whole
/// second. The least time, to which `fromWindows` clamps, is one.
pub fn toDateTime(time: Time, local: bool) Error!DateTime {
    // SDL is given a whole second: a part of one makes its offset on Windows a
    // second short, and overflows its integer near the least time (UPSTREAM.md).
    const second = time.floor(.literal("1s"));
    // The least time, where a second that starts before it ends up, is none.
    if (second.eql(.fromRaw(std.math.minInt(i64)))) {
        err.setError("the time {d} is before the first whole second of SDL's range", .{time.raw()});
        return error.SdlFailed;
    }
    var date_time: DateTime = undefined;
    try err.ok(c.time.SDL_TimeToDateTime(second.raw(), &date_time, local));
    // safe: less than a second.
    date_time.nanosecond = @intCast(second.saturatingDurationTo(time).raw());
    return date_time;
}

/// The time `date_time` names. `day_of_week` is ignored, and `utc_offset`
/// says its zone. Fails when a field is out of its range, or the date is
/// past `Time`'s range of about 292 years either side of 1970.
pub fn fromDateTime(date_time: *const DateTime) Error!Time {
    var ticks: c.stdinc.SDL_Time = 0;
    try err.ok(c.time.SDL_DateTimeToTime(date_time, &ticks));
    return .fromRaw(ticks);
}

/// `time` as a Windows `FILETIME`: 100-nanosecond intervals since
/// 1601-01-01 00:00:00 UTC, its high and low halves as one integer. Every
/// `Time` fits; the nanoseconds below 100 are dropped. It works on every
/// platform.
pub fn toWindows(time: Time) u64 {
    var low: u32 = 0;
    var high: u32 = 0;
    c.time.SDL_TimeToWindows(time.raw(), &low, &high);
    return (@as(u64, high) << 32) | low;
}

/// The time a Windows `FILETIME` names, its high and low halves as one
/// integer, as `toWindows` gives it. One past `Time`'s range is clamped to
/// it. It works on every platform.
pub fn fromWindows(file_time: u64) Time {
    // safe: the low and high 32 bits, which SDL takes as two words.
    return .fromRaw(c.time.SDL_TimeFromWindows(@truncate(file_time), @truncate(file_time >> 32)));
}

/// The days in `month` (1 to 12) of `year`. Fails for a month out of range.
pub fn getDaysInMonth(year: c_int, month: c_int) Error!c_int {
    return err.nonNegative(c.time.SDL_GetDaysInMonth(year, month));
}

/// The day of the year of a date, 0 to 365. Fails for a date out of range.
pub fn getDayOfYear(year: c_int, month: c_int, day: c_int) Error!c_int {
    return err.nonNegative(c.time.SDL_GetDayOfYear(year, month, day));
}

/// The day of the week of a date, 0 to 6, Sunday first. Fails for a date
/// out of range.
pub fn getDayOfWeek(year: c_int, month: c_int, day: c_int) Error!c_int {
    return err.nonNegative(c.time.SDL_GetDayOfWeek(year, month, day));
}
