//! OpenGL through SDL (`SDL_video.h`, `SDL_GL_*`): the library, contexts,
//! attributes, the swap interval and swapping.
//!
//! A window for OpenGL is created with `opengl` in its flags, after the
//! attributes that shape its pixel format are set (`setAttribute`). A
//! context is then created for it, which makes it current on the calling
//! thread:
//!
//!     try gl.setAttribute(.context_major_version, 3);
//!     try gl.setAttribute(.context_minor_version, 3);
//!     try gl.setAttribute(.context_profile_mask, c.video.SDL_GL_CONTEXT_PROFILE_CORE);
//!     const window = try video.createWindow(.{ .title = "Game", .width = 1280, .height = 720, .flags = .{ .opengl = true } });
//!     const context = try gl.createContext(window);
//!     defer context.destroy() catch {};
//!     const glClear = gl.getProcAddress("glClear");
//!
//! Loading the library, creating a context and swapping belong on the main
//! thread and check that in safe builds. The rest may run on any thread
//! with its own current context; the context's state is that thread's, as
//! OpenGL defines it.

const c = @import("../c.zig");
const err = @import("../error.zig");
const mirror = @import("../mirror.zig");
const thread_class = @import("../thread/class.zig");

const Error = err.Error;
const Window = @import("window.zig").Window;

/// An OpenGL context, as SDL's `SDL_GLContext`.
pub const Context = opaque {
    /// SDL's type, which a `*Context` is a pointer to.
    pub const Raw = c.video.SDL_GLContextState;

    /// The context SDL's handle stands for.
    pub fn fromRaw(raw: *c.video.SDL_GLContextState) *Context {
        return mirror.cast(*Context, raw);
    }

    /// SDL's handle for the context.
    pub fn toRaw(self: *Context) *c.video.SDL_GLContextState {
        return mirror.cast(*c.video.SDL_GLContextState, self);
    }

    /// Destroys the context, first making no context current if it is the
    /// current one. Any thread may call it.
    pub fn destroy(self: *Context) Error!void {
        return err.ok(c.video.SDL_GL_DestroyContext(self.toRaw()));
    }
};

/// An OpenGL attribute SDL applies when it creates a window or context.
/// Each takes an `int`; the profile, flag and release values are the raw
/// layer's `SDL_GL_CONTEXT_*` constants.
pub const Attribute = enum(c.video.SDL_GLAttr) {
    /// Bits of red in the color buffer; 8 by default.
    red_size = c.video.SDL_GL_RED_SIZE,
    /// Bits of green in the color buffer; 8 by default.
    green_size = c.video.SDL_GL_GREEN_SIZE,
    /// Bits of blue in the color buffer; 8 by default.
    blue_size = c.video.SDL_GL_BLUE_SIZE,
    /// Bits of alpha in the color buffer; 8 by default.
    alpha_size = c.video.SDL_GL_ALPHA_SIZE,
    /// Bits of the whole framebuffer; 0 by default.
    buffer_size = c.video.SDL_GL_BUFFER_SIZE,
    /// Whether the framebuffer is double-buffered; 1 by default.
    doublebuffer = c.video.SDL_GL_DOUBLEBUFFER,
    /// Bits of the depth buffer, at the least; 16 by default.
    depth_size = c.video.SDL_GL_DEPTH_SIZE,
    /// Bits of the stencil buffer; 0 by default.
    stencil_size = c.video.SDL_GL_STENCIL_SIZE,
    /// Bits of red in the accumulation buffer; 0 by default.
    accum_red_size = c.video.SDL_GL_ACCUM_RED_SIZE,
    /// Bits of green in the accumulation buffer; 0 by default.
    accum_green_size = c.video.SDL_GL_ACCUM_GREEN_SIZE,
    /// Bits of blue in the accumulation buffer; 0 by default.
    accum_blue_size = c.video.SDL_GL_ACCUM_BLUE_SIZE,
    /// Bits of alpha in the accumulation buffer; 0 by default.
    accum_alpha_size = c.video.SDL_GL_ACCUM_ALPHA_SIZE,
    /// Whether the output is stereo 3D; 0 by default.
    stereo = c.video.SDL_GL_STEREO,
    /// The number of multisample buffers; 0 by default.
    multisamplebuffers = c.video.SDL_GL_MULTISAMPLEBUFFERS,
    /// Samples per pixel in multisampling; 0 by default.
    multisamplesamples = c.video.SDL_GL_MULTISAMPLESAMPLES,
    /// 1 for hardware acceleration only, 0 for software only; either by
    /// default.
    accelerated_visual = c.video.SDL_GL_ACCELERATED_VISUAL,
    /// Unused.
    retained_backing = c.video.SDL_GL_RETAINED_BACKING,
    /// The OpenGL version's major number.
    context_major_version = c.video.SDL_GL_CONTEXT_MAJOR_VERSION,
    /// The OpenGL version's minor number.
    context_minor_version = c.video.SDL_GL_CONTEXT_MINOR_VERSION,
    /// `SDL_GL_CONTEXT_*_FLAG` bits: debug, forward compatible, robust
    /// access, reset isolation.
    context_flags = c.video.SDL_GL_CONTEXT_FLAGS,
    /// `SDL_GL_CONTEXT_PROFILE_CORE`, `_COMPATIBILITY` or `_ES`; the
    /// platform's default otherwise.
    context_profile_mask = c.video.SDL_GL_CONTEXT_PROFILE_MASK,
    /// Whether a new context shares objects with the current one; 0 by
    /// default.
    share_with_current_context = c.video.SDL_GL_SHARE_WITH_CURRENT_CONTEXT,
    /// Whether the framebuffer is sRGB-capable.
    framebuffer_srgb_capable = c.video.SDL_GL_FRAMEBUFFER_SRGB_CAPABLE,
    /// `SDL_GL_CONTEXT_RELEASE_BEHAVIOR_FLUSH` (the default) or `_NONE`.
    context_release_behavior = c.video.SDL_GL_CONTEXT_RELEASE_BEHAVIOR,
    /// `SDL_GL_CONTEXT_RESET_NO_NOTIFICATION` (the default) or
    /// `_LOSE_CONTEXT`.
    context_reset_notification = c.video.SDL_GL_CONTEXT_RESET_NOTIFICATION,
    /// Whether the context reports no errors, as `KHR_no_error` allows.
    context_no_error = c.video.SDL_GL_CONTEXT_NO_ERROR,
    /// Whether the framebuffer holds floats.
    floatbuffers = c.video.SDL_GL_FLOATBUFFERS,
    /// The EGL platform, an `EGL_PLATFORM_*` value; 0 for SDL's choice.
    egl_platform = c.video.SDL_GL_EGL_PLATFORM,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.video.SDL_GLAttr;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_GL_";
};

/// Loads the OpenGL library at `path`, or the platform's own with null.
/// SDL loads it on the first OpenGL window otherwise; loading it first
/// lets `getProcAddress` run before then. Each load needs an
/// `unloadLibrary`. Fails when video is not started, when the library
/// cannot be loaded, and for another path while one is loaded.
pub fn loadLibrary(path: ?[:0]const u8) Error!void {
    thread_class.main();
    return err.ok(c.video.SDL_GL_LoadLibrary(if (path) |p| p.ptr else null));
}

/// Unloads the library `loadLibrary` loaded, once every load is matched.
pub fn unloadLibrary() void {
    thread_class.main();
    c.video.SDL_GL_UnloadLibrary();
}

/// The OpenGL function named `name` ("glClear"), as a C function pointer
/// to cast to its type, or null when the library is not loaded or has no
/// such function. A non-null pointer is no proof the current context
/// supports the function: check the version or `extensionSupported`. On
/// Windows a pointer may differ between contexts, so get it with the
/// context current that will call it.
pub fn getProcAddress(name: [:0]const u8) ?*const anyopaque {
    // safe: a C function pointer as an opaque pointer, for the caller to cast to its type.
    return @ptrCast(c.video.SDL_GL_GetProcAddress(name));
}

/// Whether the current context has the extension `name`
/// ("GL_ARB_debug_output"): false with no current context.
/// `SDL_HINT_OPENGL_ES_DRIVER` and others can hide one.
pub fn extensionSupported(name: [:0]const u8) bool {
    return c.video.SDL_GL_ExtensionSupported(name);
}

/// Resets every attribute to its default, and drops the EGL attribute
/// callbacks.
pub fn resetAttributes() void {
    c.video.SDL_GL_ResetAttributes();
}

/// Sets `attribute` for the windows and contexts created after it. Fails
/// when video is not started.
pub fn setAttribute(attribute: Attribute, value: c_int) Error!void {
    return err.ok(c.video.SDL_GL_SetAttribute(@backingInt(attribute), value));
}

/// The value of `attribute`. The ones that describe a framebuffer (the
/// sizes, `doublebuffer`, the multisampling) are read from the current
/// context, and fail without one; the others are what was set.
pub fn getAttribute(attribute: Attribute) Error!c_int {
    var value: c_int = 0;
    try err.ok(c.video.SDL_GL_GetAttribute(@backingInt(attribute), &value));
    return value;
}

/// Creates a context for `window`, which needs `opengl` in its flags, and
/// makes it current on the calling thread. Destroy it with
/// `Context.destroy`.
pub fn createContext(window: *Window) Error!*Context {
    thread_class.main();
    return Context.fromRaw(try err.nonNull(c.video.SDL_GL_CreateContext(window.toRaw())));
}

/// Makes `context` current on the calling thread, drawing to
/// `window`, or makes none current with null. A context may be current
/// on one thread at a time. A window may be null only where the platform
/// allows OpenGL without one.
pub fn makeCurrent(window: ?*Window, context: ?*Context) Error!void {
    return err.ok(c.video.SDL_GL_MakeCurrent(
        if (window) |w| w.toRaw() else null,
        if (context) |ctx| ctx.toRaw() else null,
    ));
}

/// The window the calling thread's current context draws to, or null.
pub fn getCurrentWindow() ?*Window {
    return Window.fromRawOptional(c.video.SDL_GL_GetCurrentWindow());
}

/// The calling thread's current context, or null.
pub fn getCurrentContext() ?*Context {
    const context = c.video.SDL_GL_GetCurrentContext() orelse return null;
    return Context.fromRaw(context);
}

/// Sets how the current context's swaps wait for the display: 0 not at
/// all, 1 for each refresh, -1 for adaptive (wait unless late; fails
/// where unsupported, after which 1 is the usual fallback). Fails with no
/// current context.
pub fn setSwapInterval(interval: c_int) Error!void {
    return err.ok(c.video.SDL_GL_SetSwapInterval(interval));
}

/// How the current context's swaps wait for the display, as
/// `setSwapInterval` takes it. Fails with no current context.
pub fn getSwapInterval() Error!c_int {
    var interval: c_int = 0;
    try err.ok(c.video.SDL_GL_GetSwapInterval(&interval));
    return interval;
}

/// Shows what was drawn to `window`'s back buffer. Its context must be
/// current on the calling thread, which must be the main thread. With a
/// swap interval, it waits for the display.
pub fn swapWindow(window: *Window) Error!void {
    thread_class.main();
    return err.ok(c.video.SDL_GL_SwapWindow(window.toRaw()));
}
