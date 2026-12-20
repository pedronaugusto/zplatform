//! The raw layer: SDL 3.4.22 exactly, one namespace per header, each named
//! after its header (`SDL_init.h` is `c.init`). The one exception is
//! `SDL_main.h`, which is `c.sdl_main`: preflight's structure check refuses
//! an import of any `main.zig`. `files` lists every one of them; it is what
//! the ABI check walks.

pub const assert = @import("c/assert.zig");
pub const asyncio = @import("c/asyncio.zig");
pub const atomic = @import("c/atomic.zig");
pub const audio = @import("c/audio.zig");
pub const bits = @import("c/bits.zig");
pub const blendmode = @import("c/blendmode.zig");
pub const camera = @import("c/camera.zig");
pub const clipboard = @import("c/clipboard.zig");
pub const cpuinfo = @import("c/cpuinfo.zig");
pub const dialog = @import("c/dialog.zig");
pub const endian = @import("c/endian.zig");
pub const @"error" = @import("c/error.zig");
pub const events = @import("c/events.zig");
pub const filesystem = @import("c/filesystem.zig");
pub const gamepad = @import("c/gamepad.zig");
pub const gpu = @import("c/gpu.zig");
pub const guid = @import("c/guid.zig");
pub const haptic = @import("c/haptic.zig");
pub const hidapi = @import("c/hidapi.zig");
pub const hints = @import("c/hints.zig");
pub const init = @import("c/init.zig");
pub const iostream = @import("c/iostream.zig");
pub const joystick = @import("c/joystick.zig");
pub const keyboard = @import("c/keyboard.zig");
pub const keycode = @import("c/keycode.zig");
pub const loadso = @import("c/loadso.zig");
pub const locale = @import("c/locale.zig");
pub const log = @import("c/log.zig");
pub const messagebox = @import("c/messagebox.zig");
pub const metal = @import("c/metal.zig");
pub const misc = @import("c/misc.zig");
pub const mouse = @import("c/mouse.zig");
pub const mutex = @import("c/mutex.zig");
pub const pen = @import("c/pen.zig");
pub const pixels = @import("c/pixels.zig");
pub const platform = @import("c/platform.zig");
pub const power = @import("c/power.zig");
pub const process = @import("c/process.zig");
pub const properties = @import("c/properties.zig");
pub const rect = @import("c/rect.zig");
pub const render = @import("c/render.zig");
pub const scancode = @import("c/scancode.zig");
pub const sdl_main = @import("c/sdl_main.zig");
pub const sensor = @import("c/sensor.zig");
pub const stdinc = @import("c/stdinc.zig");
pub const storage = @import("c/storage.zig");
pub const surface = @import("c/surface.zig");
pub const system = @import("c/system.zig");
pub const thread = @import("c/thread.zig");
pub const time = @import("c/time.zig");
pub const timer = @import("c/timer.zig");
pub const touch = @import("c/touch.zig");
pub const tray = @import("c/tray.zig");
pub const version = @import("c/version.zig");
pub const video = @import("c/video.zig");
pub const vulkan = @import("c/vulkan.zig");

pub const files = .{
    assert,
    asyncio,
    atomic,
    audio,
    bits,
    blendmode,
    camera,
    clipboard,
    cpuinfo,
    dialog,
    endian,
    @"error",
    events,
    filesystem,
    gamepad,
    gpu,
    guid,
    haptic,
    hidapi,
    hints,
    init,
    iostream,
    joystick,
    keyboard,
    keycode,
    loadso,
    locale,
    log,
    messagebox,
    metal,
    misc,
    mouse,
    mutex,
    pen,
    pixels,
    platform,
    power,
    process,
    properties,
    rect,
    render,
    scancode,
    sdl_main,
    sensor,
    stdinc,
    storage,
    surface,
    system,
    thread,
    time,
    timer,
    touch,
    tray,
    version,
    video,
    vulkan,
};
