//! EGL through SDL (`SDL_video.h`, `SDL_EGL_*`): the EGL display, config
//! and window surfaces SDL made, EGL's functions, and callbacks that add
//! attributes to SDL's EGL calls.
//!
//! SDL uses EGL for OpenGL on Wayland, on X11 where asked
//! (`SDL_HINT_VIDEO_FORCE_EGL`), on Android, under the offscreen driver,
//! and for OpenGL ES elsewhere. Each handle is EGL's own (`EGLDisplay`,
//! `EGLConfig`, `EGLSurface`), as an opaque pointer to pass to an EGL
//! binding.
//!
//! Every function is safe on any thread. The callbacks run on the thread
//! that creates the window or context that needs them.

const c = @import("../c.zig");
const callback = @import("../callback.zig");
const err = @import("../error.zig");
const ownership = @import("../ownership.zig");
const Window = @import("window.zig").Window;

const Error = err.Error;

/// EGL's `EGL_NONE`, which ends every EGL attribute list.
pub const none = 0x3038;

/// The EGL function named `name` ("eglQueryString"), as a C function
/// pointer to cast to its type, or null when EGL is not loaded or has no
/// such function.
pub fn getProcAddress(name: [:0]const u8) ?*const anyopaque {
    // safe: a C function pointer as an opaque pointer, for the caller to cast to its type.
    return @ptrCast(c.video.SDL_EGL_GetProcAddress(name));
}

/// The `EGLDisplay` SDL uses. Fails when SDL has not loaded EGL.
pub fn getCurrentDisplay() Error!*anyopaque {
    return err.nonNull(c.video.SDL_EGL_GetCurrentDisplay());
}

/// The `EGLConfig` SDL chose. Fails when SDL has not loaded EGL.
pub fn getCurrentConfig() Error!*anyopaque {
    return err.nonNull(c.video.SDL_EGL_GetCurrentConfig());
}

/// The `EGLSurface` of `window`, which lives as long as the window's
/// OpenGL use does. Fails when SDL has not loaded EGL, and for a window
/// without one.
pub fn getWindowSurface(window: *Window) Error!*anyopaque {
    return err.nonNull(c.video.SDL_EGL_GetWindowSurface(window.toRaw()));
}

/// Copies `items` into memory from SDL's allocator, with `none` after
/// them: the list an attribute callback returns, which SDL frees. `T` is
/// `c.video.SDL_EGLAttrib` for the platform's attributes and
/// `c.video.SDL_EGLint` for a surface's or a context's. Null when the
/// memory cannot be had, which makes SDL's call fail.
pub fn attributeList(comptime T: type, items: []const T) ?[*]T {
    comptime if (T != c.video.SDL_EGLAttrib and T != c.video.SDL_EGLint)
        @compileError("an EGL attribute list holds SDL_EGLAttrib or SDL_EGLint, not " ++ @typeName(T));
    return ownership.handOver(T, items, none);
}

/// Attribute callbacks set with `setAttributeCallbacks`. SDL holds one set
/// at a time: setting another replaces it, and `remove` clears whichever
/// is set, as do `gl.resetAttributes` and the end of video.
pub const AttributeCallbacks = struct {
    /// The pair SDL holds for the platform's attributes, if the context
    /// has that method.
    platform: ?callback.Token(c.video.SDL_EGLAttribArrayCallback),
    /// The pair SDL holds for a surface's attributes, if the context has
    /// that method.
    surface: ?callback.Token(c.video.SDL_EGLIntArrayCallback),
    /// The pair SDL holds for a context's attributes, if the context has
    /// that method.
    context: ?callback.Token(c.video.SDL_EGLIntArrayCallback),

    /// Clears the callbacks. SDL makes no further call to the context once
    /// it returns.
    pub fn remove(self: AttributeCallbacks) void {
        c.video.SDL_EGL_SetAttributeCallbacks(null, null, null, null);
        if (self.platform) |token| token.release();
        if (self.surface) |token| token.release();
        if (self.context) |token| token.release();
    }
};

/// Lets `context` add attributes to SDL's EGL calls: SDL calls
/// `context.platformAttributes()` before `eglGetPlatformDisplay`,
/// `context.surfaceAttributes(display, config)` before
/// `eglCreateWindowSurface` and `context.contextAttributes(display,
/// config)` before `eglCreateContext`. Each returns a list made with
/// `attributeList`, which SDL appends to its own and frees; returning null
/// makes SDL's call fail.
///
/// `context` points to a value whose type has one or more of
/// `pub fn platformAttributes(self) ?[*]c.video.SDL_EGLAttrib`,
/// `pub fn surfaceAttributes(self, display: ?*anyopaque, config: ?*anyopaque) ?[*]c.video.SDL_EGLint` and
/// `pub fn contextAttributes(self, display: ?*anyopaque, config: ?*anyopaque) ?[*]c.video.SDL_EGLint`;
/// SDL skips the ones it lacks. It must stay valid until the callbacks are
/// removed or dropped. Video must be started, or SDL keeps nothing.
pub fn setAttributeCallbacks(context: anytype) AttributeCallbacks {
    const Child = @typeInfo(@TypeOf(context)).pointer.child;
    comptime if (!@hasDecl(Child, "platformAttributes") and !@hasDecl(Child, "surfaceAttributes") and !@hasDecl(Child, "contextAttributes"))
        @compileError(@typeName(Child) ++ " has none of platformAttributes, surfaceAttributes and contextAttributes");
    const platform = slot(c.video.SDL_EGLAttribArrayCallback, "platformAttributes", context);
    const surface = slot(c.video.SDL_EGLIntArrayCallback, "surfaceAttributes", context);
    const for_context = slot(c.video.SDL_EGLIntArrayCallback, "contextAttributes", context);
    // Each pair carries the same userdata, the context as callback.stored
    // made it, and at least one pair exists.
    var userdata: ?*anyopaque = null;
    if (platform) |token| userdata = token.userdata;
    if (surface) |token| userdata = token.userdata;
    if (for_context) |token| userdata = token.userdata;
    c.video.SDL_EGL_SetAttributeCallbacks(
        if (platform) |token| token.function else null,
        if (surface) |token| token.function else null,
        if (for_context) |token| token.function else null,
        userdata,
    );
    return .{
        .platform = if (platform) |token| token.commit() else null,
        .surface = if (surface) |token| token.commit() else null,
        .context = if (for_context) |token| token.commit() else null,
    };
}

/// The pair for `method` of `context`, or null when its type has no such
/// method.
fn slot(comptime Callback: type, comptime method: []const u8, context: anytype) ?callback.Token(Callback) {
    const Child = @typeInfo(@TypeOf(context)).pointer.child;
    if (comptime !@hasDecl(Child, method)) return null;
    return callback.stored(Callback, method, context);
}
