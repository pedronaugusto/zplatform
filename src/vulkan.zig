//! Vulkan through SDL (`SDL_vulkan.h`): loading the Vulkan loader, the
//! instance extensions a window needs, and window surfaces. The program
//! makes its own instance and device with any Vulkan binding; SDL gives it
//! `vkGetInstanceProcAddr` and a surface for a window.
//!
//! The Vulkan handles are SDL's declarations, which match Vulkan's own: a
//! dispatchable handle (`*Instance`, `*PhysicalDevice`) is a pointer to an
//! opaque type, and so is the non-dispatchable `*Surface` on the 64-bit
//! targets this package builds (C's `uint64_t` elsewhere). A Vulkan
//! binding's handles convert to these with a pointer cast of the same
//! size. The GPU API (`gpu`) needs none of this: its Vulkan backend loads
//! Vulkan itself.
//!
//! Each call needs video started, with a driver that has Vulkan.

const c = @import("c.zig");
const err = @import("error.zig");
const ownership = @import("ownership.zig");
const thread_class = @import("thread/class.zig");
const Window = @import("video/window.zig").Window;

const Error = err.Error;

/// Vulkan's `VkInstance_T`: a `*Instance` is a `VkInstance`.
pub const Instance = c.vulkan.VkInstance_T;
/// Vulkan's `VkPhysicalDevice_T`: a `*PhysicalDevice` is a
/// `VkPhysicalDevice`.
pub const PhysicalDevice = c.vulkan.VkPhysicalDevice_T;
/// Vulkan's `VkSurfaceKHR_T`: a `*Surface` is a `VkSurfaceKHR`.
pub const Surface = c.vulkan.VkSurfaceKHR_T;
/// Vulkan's `VkAllocationCallbacks`, which SDL declares and never defines:
/// a pointer to the program's own, passed through to Vulkan.
pub const AllocationCallbacks = c.vulkan.VkAllocationCallbacks;

/// Loads the Vulkan loader at `path`, or the platform's for null (on
/// macOS, the first of `vulkan.framework`, `libvulkan.1.dylib`,
/// `MoltenVK.framework` and `libMoltenVK.dylib` found). SDL loads it with
/// the first Vulkan window otherwise. Each load needs an `unloadLibrary`.
/// Fails when video is not started, its driver has no Vulkan, or no loader
/// is found. Not thread-safe: no other `vulkan` library call, window
/// creation or GPU device creation may overlap it.
pub fn loadLibrary(path: ?[:0]const u8) Error!void {
    return err.ok(c.vulkan.SDL_Vulkan_LoadLibrary(ownership.cString(path)));
}

/// Unloads the loader `loadLibrary` loaded, once every load is matched.
/// Every instance made through it must be gone by then. Not thread-safe,
/// as `loadLibrary`.
pub fn unloadLibrary() void {
    c.vulkan.SDL_Vulkan_UnloadLibrary();
}

/// The loader's `vkGetInstanceProcAddr`, to cast to
/// `PFN_vkGetInstanceProcAddr`. Fails when no loader is loaded. Safe on
/// any thread.
pub fn getVkGetInstanceProcAddr() Error!*const anyopaque {
    const function = try err.nonNull(c.vulkan.SDL_Vulkan_GetVkGetInstanceProcAddr());
    // safe: a C function pointer as an opaque pointer, for the caller to cast to its type.
    return @ptrCast(function);
}

/// The instance extensions `createSurface` needs, for
/// `VkInstanceCreateInfo.ppEnabledExtensionNames`: SDL's array, as that
/// field takes it. It lives as long as the loader stays loaded. Fails when
/// no loader is loaded. Safe on any thread.
///
/// SDL's function checks neither that video is started nor that its
/// driver has Vulkan, and calls through a null pointer when either is
/// missing (`SDL_video.c:6331-6334`). The wrapper first asks SDL for
/// `vkGetInstanceProcAddr`, which checks both and fails cleanly, so the
/// call is two of SDL's.
pub fn getInstanceExtensions() Error![]const ?[*:0]const u8 {
    _ = try err.nonNull(c.vulkan.SDL_Vulkan_GetVkGetInstanceProcAddr());
    var count: u32 = 0;
    const names = try err.nonNull(c.vulkan.SDL_Vulkan_GetInstanceExtensions(&count));
    return ownership.counted(?[*:0]const u8, names, count);
}

/// A surface for `window`, made with `instance`, which enabled
/// `getInstanceExtensions`; the window needs `WindowFlags.vulkan`.
/// `allocator` goes to Vulkan. Destroy it with `destroySurface` before the
/// window. Call it on the main thread.
pub fn createSurface(window: *Window, instance: *Instance, allocator: ?*const AllocationCallbacks) Error!*Surface {
    thread_class.main();
    var surface: c.vulkan.VkSurfaceKHR = null;
    try err.ok(c.vulkan.SDL_Vulkan_CreateSurface(window.toRaw(), instance, allocator, &surface));
    return surface orelse error.SdlFailed;
}

/// Destroys `surface`, which `createSurface` made with `instance` and the
/// same `allocator`. Safe on any thread.
pub fn destroySurface(instance: *Instance, surface: *Surface, allocator: ?*const AllocationCallbacks) void {
    c.vulkan.SDL_Vulkan_DestroySurface(instance, surface, allocator);
}

/// Whether queue family `queue_family_index` of `physical_device` can
/// present to this platform's windows. False also when it cannot tell, as
/// with no loader loaded. Safe on any thread.
///
/// SDL's function does not check the loader: with none, it calls through a
/// null pointer on Windows (`SDL_windowsvulkan.c:175-185`) and says true on
/// macOS. The wrapper asks for `vkGetInstanceProcAddr` first, as
/// `getInstanceExtensions` does.
pub fn getPresentationSupport(instance: *Instance, physical_device: *PhysicalDevice, queue_family_index: u32) bool {
    if (c.vulkan.SDL_Vulkan_GetVkGetInstanceProcAddr() == null) return false;
    return c.vulkan.SDL_Vulkan_GetPresentationSupport(instance, physical_device, queue_family_index);
}
