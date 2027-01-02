//! Whether SDL can load, on this machine, the shared libraries its Linux input
//! code starts with.
//!
//! SDL starts HIDAPI there only with libudev or libusb, and haptics only with
//! libudev (`SDL_hid_init`, src/hidapi/SDL_hidapi.c:1205; `SDL_SYS_HapticInit`,
//! src/haptic/linux/SDL_syshaptic.c:143). A program linked statically, as Zig
//! links musl's, can load neither, whatever the machine has. The tests of both
//! ask here which answer SDL owes them, and check that one.
//!
//! `loadso` is `zplatform.loadso`: the suite and buffer_death.zig each have
//! their own.
const builtin = @import("builtin");

/// Whether haptics can start.
pub fn udev(comptime loadso: type) bool {
    if (builtin.target.os.tag != .linux or builtin.target.abi.isAndroid()) return true;
    // SDL's names for it (src/core/linux/SDL_udev.c:39).
    return loads(loadso, "libudev.so.1") or loads(loadso, "libudev.so.0");
}

/// Whether HIDAPI can start.
pub fn hidBackend(comptime loadso: type) bool {
    // docs/linux-config.md, `SDL_LIBUSB_DYNAMIC`.
    return udev(loadso) or loads(loadso, "libusb-1.0.so.0");
}

fn loads(comptime loadso: type, name: [:0]const u8) bool {
    const library = loadso.load(name) catch return false;
    library.unload();
    return true;
}
