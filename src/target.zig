//! Which of the systems that have functions of their own this build is for:
//! Android, Apple's UIKit systems, and Microsoft's GDK. Internal: the API's
//! files ask here, so that each question has one answer.
//!
//! Zig's target answers for Android and Apple's systems. Nothing in it tells
//! the GDK from plain Windows, so the build says that one, in the module
//! `sdl_target`, which `build/target.zig` makes.

const builtin = @import("builtin");
const sdl_target = @import("sdl_target");

/// Android, where SDL's headers define `SDL_PLATFORM_ANDROID`.
pub const android = builtin.target.abi.isAndroid();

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
