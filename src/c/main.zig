//! SDL_main.h, SDL 3.4.22.
//!
//! The declarations only. SDL_main.h also decides, per platform, whether a C
//! program's `main` is renamed `SDL_main` and wrapped by an entry point from
//! SDL_main_impl.h; that is header-only C, exports nothing, and is not bound
//! here. `SDL_main` itself is the program's function, not SDL's, and the
//! `SDL_AppInit`/`SDL_AppIterate`/`SDL_AppEvent`/`SDL_AppQuit` prototypes are
//! the program's too: their types are init.zig's `SDL_App*_func`.
//!
//! Every function here is declared on every target, as SDL exports a stub
//! for each on every platform. `SDL_RegisterApp` and `SDL_UnregisterApp` are
//! declared by SDL's header only for Windows, so they are compared on a
//! Windows target and checked for presence elsewhere.
const SDL_AppEvent_func = @import("init.zig").SDL_AppEvent_func;
const SDL_AppInit_func = @import("init.zig").SDL_AppInit_func;
const SDL_AppIterate_func = @import("init.zig").SDL_AppIterate_func;
const SDL_AppQuit_func = @import("init.zig").SDL_AppQuit_func;

pub const SDL_main_func = ?*const fn (argc: c_int, argv: ?[*]?[*:0]u8) callconv(.c) c_int;

pub extern fn SDL_SetMainReady() void;
pub extern fn SDL_RunApp(argc: c_int, argv: ?[*]?[*:0]u8, mainFunction: SDL_main_func, reserved: ?*anyopaque) c_int;
pub extern fn SDL_EnterAppMainCallbacks(argc: c_int, argv: ?[*]?[*:0]u8, appinit: SDL_AppInit_func, appiter: SDL_AppIterate_func, appevent: SDL_AppEvent_func, appquit: SDL_AppQuit_func) c_int;

// Windows (SDL_PLATFORM_WINDOWS).
pub extern fn SDL_RegisterApp(name: ?[*:0]const u8, style: u32, hInst: ?*anyopaque) bool;
pub extern fn SDL_UnregisterApp() void;

pub extern fn SDL_GDKSuspendComplete() void;
