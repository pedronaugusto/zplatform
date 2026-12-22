//! SDL_time.h, SDL 3.4.22.
const SDL_Time = @import("stdinc.zig").SDL_Time;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_DateTime = extern struct {
    year: c_int,
    month: c_int,
    day: c_int,
    hour: c_int,
    minute: c_int,
    second: c_int,
    nanosecond: c_int,
    day_of_week: c_int,
    utc_offset: c_int,
};

pub const SDL_DateFormat = CEnum;
pub const SDL_DATE_FORMAT_YYYYMMDD: SDL_DateFormat = 0;
pub const SDL_DATE_FORMAT_DDMMYYYY: SDL_DateFormat = 1;
pub const SDL_DATE_FORMAT_MMDDYYYY: SDL_DateFormat = 2;

pub const SDL_TimeFormat = CEnum;
pub const SDL_TIME_FORMAT_24HR: SDL_TimeFormat = 0;
pub const SDL_TIME_FORMAT_12HR: SDL_TimeFormat = 1;

pub extern fn SDL_GetDateTimeLocalePreferences(dateFormat: ?*SDL_DateFormat, timeFormat: ?*SDL_TimeFormat) bool;
pub extern fn SDL_GetCurrentTime(ticks: ?*SDL_Time) bool;
pub extern fn SDL_TimeToDateTime(ticks: SDL_Time, dt: ?*SDL_DateTime, localTime: bool) bool;
pub extern fn SDL_DateTimeToTime(dt: ?*const SDL_DateTime, ticks: ?*SDL_Time) bool;
pub extern fn SDL_TimeToWindows(ticks: SDL_Time, dwLowDateTime: ?*u32, dwHighDateTime: ?*u32) void;
pub extern fn SDL_TimeFromWindows(dwLowDateTime: u32, dwHighDateTime: u32) SDL_Time;
pub extern fn SDL_GetDaysInMonth(year: c_int, month: c_int) c_int;
pub extern fn SDL_GetDayOfYear(year: c_int, month: c_int, day: c_int) c_int;
pub extern fn SDL_GetDayOfWeek(year: c_int, month: c_int, day: c_int) c_int;
