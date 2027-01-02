//! Which of the systems that have functions of their own this build is for:
//! Android, Apple's UIKit systems, Microsoft's GDK and the consoles. Internal: the API's
//! files ask here, so that each question has one answer.
//!
//! Zig's target answers for Android and Apple's systems. Nothing in it tells
//! the GDK from plain Windows, so the build says that one, in the module
//! `sdl_target`, which `build/target.zig` makes.

const builtin = @import("builtin");
const sdl_target = @import("sdl_target");

/// Android, where SDL's headers define `SDL_PLATFORM_ANDROID`.
pub const android = builtin.target.abi.isAndroid();

/// Linux with its desktop's libraries, which Android, a Linux to Zig, has none
/// of.
pub const linux = builtin.target.os.tag == .linux and !android;

/// iOS itself, iPadOS included, where SDL's headers define
/// `SDL_PLATFORM_IOS` and neither `SDL_PLATFORM_TVOS` nor
/// `SDL_PLATFORM_VISIONOS`.
pub const ios = builtin.target.os.tag == .ios;

/// iOS, tvOS and visionOS: SDL's headers define `SDL_PLATFORM_IOS` on all
/// three, and one UIKit video driver serves them.
pub const uikit = switch (builtin.target.os.tag) {
    .ios, .tvos, .visionos => true,
    else => false,
};

/// Windows with Microsoft's GDK, on the desktop or on Xbox, where SDL's
/// headers define `SDL_PLATFORM_GDK`.
pub const gdk = builtin.target.os.tag == .windows and sdl_target.gdk;

/// Whether the package may use `std.Thread` here. It may not on a console:
/// `std` has no threads for one, or has Windows's where an Xbox has not all
/// of Windows. SDL's threads are there on each.
pub const std_threads = switch (builtin.target.os.tag) {
    .windows => !gdk,
    .ps3, .ps4, .ps5, .psp, .vita, .@"3ds", .@"switch" => false,
    else => true,
};
