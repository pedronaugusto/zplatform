//! SDL_log.h, SDL 3.4.22.

const CEnum = @import("enum.zig").CEnum;

pub const SDL_LogCategory = CEnum;
pub const SDL_LOG_CATEGORY_APPLICATION: SDL_LogCategory = 0;
pub const SDL_LOG_CATEGORY_ERROR: SDL_LogCategory = 1;
pub const SDL_LOG_CATEGORY_ASSERT: SDL_LogCategory = 2;
pub const SDL_LOG_CATEGORY_SYSTEM: SDL_LogCategory = 3;
pub const SDL_LOG_CATEGORY_AUDIO: SDL_LogCategory = 4;
pub const SDL_LOG_CATEGORY_VIDEO: SDL_LogCategory = 5;
pub const SDL_LOG_CATEGORY_RENDER: SDL_LogCategory = 6;
pub const SDL_LOG_CATEGORY_INPUT: SDL_LogCategory = 7;
pub const SDL_LOG_CATEGORY_TEST: SDL_LogCategory = 8;
pub const SDL_LOG_CATEGORY_GPU: SDL_LogCategory = 9;
pub const SDL_LOG_CATEGORY_RESERVED2: SDL_LogCategory = 10;
pub const SDL_LOG_CATEGORY_RESERVED3: SDL_LogCategory = 11;
pub const SDL_LOG_CATEGORY_RESERVED4: SDL_LogCategory = 12;
pub const SDL_LOG_CATEGORY_RESERVED5: SDL_LogCategory = 13;
pub const SDL_LOG_CATEGORY_RESERVED6: SDL_LogCategory = 14;
pub const SDL_LOG_CATEGORY_RESERVED7: SDL_LogCategory = 15;
pub const SDL_LOG_CATEGORY_RESERVED8: SDL_LogCategory = 16;
pub const SDL_LOG_CATEGORY_RESERVED9: SDL_LogCategory = 17;
pub const SDL_LOG_CATEGORY_RESERVED10: SDL_LogCategory = 18;
pub const SDL_LOG_CATEGORY_CUSTOM: SDL_LogCategory = 19;

pub const SDL_LogPriority = CEnum;
pub const SDL_LOG_PRIORITY_INVALID: SDL_LogPriority = 0;
pub const SDL_LOG_PRIORITY_TRACE: SDL_LogPriority = 1;
pub const SDL_LOG_PRIORITY_VERBOSE: SDL_LogPriority = 2;
pub const SDL_LOG_PRIORITY_DEBUG: SDL_LogPriority = 3;
pub const SDL_LOG_PRIORITY_INFO: SDL_LogPriority = 4;
pub const SDL_LOG_PRIORITY_WARN: SDL_LogPriority = 5;
pub const SDL_LOG_PRIORITY_ERROR: SDL_LogPriority = 6;
pub const SDL_LOG_PRIORITY_CRITICAL: SDL_LogPriority = 7;
pub const SDL_LOG_PRIORITY_COUNT: SDL_LogPriority = 8;

pub extern fn SDL_SetLogPriorities(priority: SDL_LogPriority) void;
pub extern fn SDL_SetLogPriority(category: c_int, priority: SDL_LogPriority) void;
pub extern fn SDL_GetLogPriority(category: c_int) SDL_LogPriority;
pub extern fn SDL_ResetLogPriorities() void;
pub extern fn SDL_SetLogPriorityPrefix(priority: SDL_LogPriority, prefix: ?[*:0]const u8) bool;
pub extern fn SDL_Log(fmt: ?[*:0]const u8, ...) void;
pub extern fn SDL_LogTrace(category: c_int, fmt: ?[*:0]const u8, ...) void;
pub extern fn SDL_LogVerbose(category: c_int, fmt: ?[*:0]const u8, ...) void;
pub extern fn SDL_LogDebug(category: c_int, fmt: ?[*:0]const u8, ...) void;
pub extern fn SDL_LogInfo(category: c_int, fmt: ?[*:0]const u8, ...) void;
pub extern fn SDL_LogWarn(category: c_int, fmt: ?[*:0]const u8, ...) void;
pub extern fn SDL_LogError(category: c_int, fmt: ?[*:0]const u8, ...) void;
pub extern fn SDL_LogCritical(category: c_int, fmt: ?[*:0]const u8, ...) void;
pub extern fn SDL_LogMessage(category: c_int, priority: SDL_LogPriority, fmt: ?[*:0]const u8, ...) void;
pub extern fn SDL_LogMessageV(category: c_int, priority: SDL_LogPriority, fmt: ?[*:0]const u8, ap: ?*anyopaque) void; // C's va_list, as passed

pub const SDL_LogOutputFunction = ?*const fn (userdata: ?*anyopaque, category: c_int, priority: SDL_LogPriority, message: ?[*:0]const u8) callconv(.c) void;

pub extern fn SDL_GetDefaultLogOutputFunction() SDL_LogOutputFunction;
pub extern fn SDL_GetLogOutputFunction(callback: ?*SDL_LogOutputFunction, userdata: ?*?*anyopaque) void;
pub extern fn SDL_SetLogOutputFunction(callback: SDL_LogOutputFunction, userdata: ?*anyopaque) void;
