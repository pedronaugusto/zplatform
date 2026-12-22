//! SDL_assert.h, SDL 3.4.22.

const CEnum = @import("enum.zig").CEnum;

pub const SDL_AssertState = CEnum;
pub const SDL_ASSERTION_RETRY: SDL_AssertState = 0;
pub const SDL_ASSERTION_BREAK: SDL_AssertState = 1;
pub const SDL_ASSERTION_ABORT: SDL_AssertState = 2;
pub const SDL_ASSERTION_IGNORE: SDL_AssertState = 3;
pub const SDL_ASSERTION_ALWAYS_IGNORE: SDL_AssertState = 4;

pub const SDL_AssertData = extern struct {
    always_ignore: bool,
    trigger_count: c_uint,
    condition: ?[*:0]const u8,
    filename: ?[*:0]const u8,
    linenum: c_int,
    function: ?[*:0]const u8,
    next: ?*const SDL_AssertData,
};

pub extern fn SDL_ReportAssertion(data: ?*SDL_AssertData, func: ?[*:0]const u8, file: ?[*:0]const u8, line: c_int) SDL_AssertState;

pub const SDL_AssertionHandler = ?*const fn (data: ?*const SDL_AssertData, userdata: ?*anyopaque) callconv(.c) SDL_AssertState;

pub extern fn SDL_SetAssertionHandler(handler: SDL_AssertionHandler, userdata: ?*anyopaque) void;
pub extern fn SDL_GetDefaultAssertionHandler() SDL_AssertionHandler;
pub extern fn SDL_GetAssertionHandler(puserdata: ?*?*anyopaque) SDL_AssertionHandler;
pub extern fn SDL_GetAssertionReport() ?*const SDL_AssertData;
pub extern fn SDL_ResetAssertionReport() void;
