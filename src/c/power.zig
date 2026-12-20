//! SDL_power.h, SDL 3.4.22.

pub const SDL_PowerState = c_int;
pub const SDL_POWERSTATE_ERROR: SDL_PowerState = -1;
pub const SDL_POWERSTATE_UNKNOWN: SDL_PowerState = 0;
pub const SDL_POWERSTATE_ON_BATTERY: SDL_PowerState = 1;
pub const SDL_POWERSTATE_NO_BATTERY: SDL_PowerState = 2;
pub const SDL_POWERSTATE_CHARGING: SDL_PowerState = 3;
pub const SDL_POWERSTATE_CHARGED: SDL_PowerState = 4;

pub extern fn SDL_GetPowerInfo(seconds: ?*c_int, percent: ?*c_int) SDL_PowerState;
