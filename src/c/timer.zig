//! SDL_timer.h, SDL 3.4.22.

pub const SDL_MS_PER_SECOND: c_int = 1000;
pub const SDL_US_PER_SECOND: c_int = 1000000;
pub const SDL_NS_PER_SECOND: c_longlong = 1000000000;
pub const SDL_NS_PER_MS: c_int = 1000000;
pub const SDL_NS_PER_US: c_int = 1000;

pub inline fn SDL_SECONDS_TO_NS(S: u64) u64 {
    return S *% @as(u64, SDL_NS_PER_SECOND);
}

pub inline fn SDL_NS_TO_SECONDS(NS: u64) u64 {
    return NS / @as(u64, SDL_NS_PER_SECOND);
}

pub inline fn SDL_MS_TO_NS(MS: u64) u64 {
    return MS *% @as(u64, SDL_NS_PER_MS);
}

pub inline fn SDL_NS_TO_MS(NS: u64) u64 {
    return NS / @as(u64, SDL_NS_PER_MS);
}

pub inline fn SDL_US_TO_NS(US: u64) u64 {
    return US *% @as(u64, SDL_NS_PER_US);
}

pub inline fn SDL_NS_TO_US(NS: u64) u64 {
    return NS / @as(u64, SDL_NS_PER_US);
}

pub extern fn SDL_GetTicks() u64;
pub extern fn SDL_GetTicksNS() u64;
pub extern fn SDL_GetPerformanceCounter() u64;
pub extern fn SDL_GetPerformanceFrequency() u64;
pub extern fn SDL_Delay(ms: u32) void;
pub extern fn SDL_DelayNS(ns: u64) void;
pub extern fn SDL_DelayPrecise(ns: u64) void;

pub const SDL_TimerID = u32;

pub const SDL_TimerCallback = ?*const fn (userdata: ?*anyopaque, timerID: SDL_TimerID, interval: u32) callconv(.c) u32;

pub extern fn SDL_AddTimer(interval: u32, callback: SDL_TimerCallback, userdata: ?*anyopaque) SDL_TimerID;

pub const SDL_NSTimerCallback = ?*const fn (userdata: ?*anyopaque, timerID: SDL_TimerID, interval: u64) callconv(.c) u64;

pub extern fn SDL_AddTimerNS(interval: u64, callback: SDL_NSTimerCallback, userdata: ?*anyopaque) SDL_TimerID;
pub extern fn SDL_RemoveTimer(id: SDL_TimerID) bool;
