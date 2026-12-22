//! Metal views (`SDL_metal.h`): an `NSView` (macOS) or `UIView` (iOS)
//! backed by a `CAMetalLayer` in a window, for a program that drives
//! Metal itself. The GPU API (`gpu`) needs none of this: its Metal backend
//! makes its own view when it claims a window.
//!
//! Every call belongs on the main thread, and checks that in safe builds.

const c = @import("c.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const thread_class = @import("thread/class.zig");
const Window = @import("video/window.zig").Window;

const Error = err.Error;

/// A Metal view, as SDL's `SDL_MetalView`: the view's own pointer
/// (`NSView *` or `UIView *`), so it costs nothing to pass either way.
pub const View = opaque {
    /// What SDL's `SDL_MetalView` (`void *`) points to.
    pub const Raw = anyopaque;

    /// The view SDL's pointer is.
    pub inline fn fromRaw(raw: *anyopaque) *View {
        return mirror.cast(*View, raw);
    }

    /// SDL's pointer.
    pub inline fn toRaw(self: *View) *anyopaque {
        return mirror.cast(*anyopaque, self);
    }

    /// Removes the view from its window and destroys it, before the
    /// window ends. Call it on the main thread.
    pub fn destroy(self: *View) void {
        thread_class.main();
        c.metal.SDL_Metal_DestroyView(self.toRaw());
    }

    /// The view's `CAMetalLayer *`, which lives as long as the view. SDL
    /// does not check the view: a destroyed one, or a pointer that is no
    /// Metal view, is undefined behaviour. Call it on the main thread.
    pub fn getLayer(self: *View) Error!*anyopaque {
        thread_class.main();
        return err.nonNull(c.metal.SDL_Metal_GetLayer(self.toRaw()));
    }
};

/// A Metal view in `window`, filling it and tracking its size and pixel
/// density. A window that is not `WindowFlags.metal` may need to be made
/// so for some drivers. Destroy it with `View.destroy` before the window.
/// Fails on a video driver with no Metal views, as `offscreen`. Call it on
/// the main thread.
pub fn createView(window: *Window) Error!*View {
    thread_class.main();
    return .fromRaw(try err.nonNull(c.metal.SDL_Metal_CreateView(window.toRaw())));
}
