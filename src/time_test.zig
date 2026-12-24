const std = @import("std");
const time = @import("time.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const ns_per_s = 1_000_000_000;

/// 2024-02-29 12:34:56.789 UTC, a Thursday.
const leap_day: time.DateTime = .{
    .year = 2024,
    .month = 2,
    .day = 29,
    .hour = 12,
    .minute = 34,
    .second = 56,
    .nanosecond = 789,
    .day_of_week = 4,
    .utc_offset = 0,
};
const leap_day_ns: i64 = 1_709_210_096 * ns_per_s + 789;

test "the current time is after 2024" {
    try headless.setUp();
    const now = try time.getCurrent();
    try expect(now.raw() > leap_day_ns);
}

test "a time and its UTC calendar fields convert both ways" {
    try headless.setUp();
    const fields = try time.toDateTime(.fromRaw(leap_day_ns), false);
    try expectEqual(leap_day, fields);
    try expectEqual(leap_day_ns, (try time.fromDateTime(&leap_day)).raw());

    // A UTC offset moves the time: 12:34:56 at UTC+2 is 10:34:56 UTC.
    var east = leap_day;
    east.utc_offset = 2 * 3600;
    try expectEqual(leap_day_ns - 2 * 3600 * ns_per_s, (try time.fromDateTime(&east)).raw());

    // Before 1970 is negative.
    const before = try time.toDateTime(.fromRaw(-ns_per_s), false);
    try expectEqual(@as(c_int, 1969), before.year);
    try expectEqual(@as(c_int, 59), before.second);
}

test "local fields name the same time" {
    try headless.setUp();
    // SDL's offset on Windows was a second short for a part of a second, east of
    // UTC, and before 1970 west of it.
    for ([_]i64{ leap_day_ns, leap_day_ns + 999_999_000, -1_000_050, -50, 0 }) |raw| {
        const local = try time.toDateTime(.fromRaw(raw), true);
        try expectEqual(raw, (try time.fromDateTime(&local)).raw());
    }
}

test "every time from the first whole second on converts, and one before it is refused" {
    try headless.setUp();
    const whole: i64 = @divTrunc(std.math.minInt(i64), ns_per_s) * ns_per_s;
    for ([_]i64{ 0, 1, ns_per_s - 1 }) |past| {
        const fields = try time.toDateTime(.fromRaw(whole + past), false);
        try expectEqual(1677, fields.year);
        try expectEqual(44, fields.second);
        try expectEqual(past, fields.nanosecond);
    }
    try expectEqual(2262, (try time.toDateTime(.fromRaw(std.math.maxInt(i64)), false)).year);
    for ([_]time.Time{ .fromRaw(whole - 1), .fromRaw(std.math.minInt(i64)), time.fromWindows(0) }) |early| {
        try expectError(error.SdlFailed, time.toDateTime(early, false));
        try expectError(error.SdlFailed, time.toDateTime(early, true));
    }
}

test "fields out of range are refused with SDL's message" {
    try headless.setUp();
    var bad = leap_day;
    bad.month = 13;
    try expectError(error.SdlFailed, time.fromDateTime(&bad));
    bad = leap_day;
    bad.day = 30;
    try expectError(error.SdlFailed, time.fromDateTime(&bad));
    bad = leap_day;
    bad.hour = 24;
    try expectError(error.SdlFailed, time.fromDateTime(&bad));
    // A year past what SDL_Time holds is clamped, and reported.
    bad = leap_day;
    bad.year = 9999;
    try expectError(error.SdlFailed, time.fromDateTime(&bad));
}

test "Windows file times convert both ways" {
    try headless.setUp();
    // 1970-01-01 is 11644473600 seconds after 1601-01-01.
    const epoch: u64 = 11_644_473_600 * 10_000_000;
    try expectEqual(epoch, time.toWindows(.fromRaw(0)));
    try expectEqual(@as(i64, 0), time.fromWindows(epoch).raw());
    const leap = time.toWindows(.fromRaw(leap_day_ns));
    // Below 100 ns is dropped.
    try expectEqual(leap_day_ns - 89, time.fromWindows(leap).raw());
    // Out of range clamps.
    try expectEqual(std.math.maxInt(i64) / 100 * 100, time.fromWindows(std.math.maxInt(u64)).raw());
}

test "the calendar's month lengths and days" {
    try headless.setUp();
    try expectEqual(@as(c_int, 29), try time.getDaysInMonth(2024, 2));
    try expectEqual(@as(c_int, 28), try time.getDaysInMonth(2023, 2));
    try expectEqual(@as(c_int, 28), try time.getDaysInMonth(1900, 2));
    try expectEqual(@as(c_int, 29), try time.getDaysInMonth(2000, 2));
    try expectEqual(@as(c_int, 31), try time.getDaysInMonth(2024, 12));
    try expectEqual(@as(c_int, 59), try time.getDayOfYear(2024, 2, 29));
    try expectEqual(@as(c_int, 0), try time.getDayOfYear(2024, 1, 1));
    try expectEqual(@as(c_int, 365), try time.getDayOfYear(2024, 12, 31));
    try expectEqual(@as(c_int, 4), try time.getDayOfWeek(2024, 2, 29));
    try expectEqual(@as(c_int, 0), try time.getDayOfWeek(2024, 3, 3));
}

test "a month or day out of range is refused" {
    try headless.setUp();
    try expectError(error.SdlFailed, time.getDaysInMonth(2024, 13));
    try expectError(error.SdlFailed, time.getDaysInMonth(2024, 0));
    try expectError(error.SdlFailed, time.getDayOfYear(2024, 2, 30));
    try expectError(error.SdlFailed, time.getDayOfWeek(2023, 2, 29));
    try expectError(error.SdlFailed, time.getDayOfWeek(2024, 13, 1));
}

test "the locale's preferences are formats SDL names" {
    try headless.setUp();
    const preferences = try time.getDateTimeLocalePreferences();
    _ = std.enums.tagName(time.DateFormat, preferences.date).?;
    _ = std.enums.tagName(time.TimeFormat, preferences.time).?;
}
