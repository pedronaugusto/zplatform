//! SDL_vulkan.h, SDL 3.4.22.
const SDL_FunctionPointer = @import("stdinc.zig").SDL_FunctionPointer;
const SDL_Window = @import("video.zig").SDL_Window;

// The Vulkan handles as SDL's header declares them when `vulkan.h` is not
// included first. Each matches Vulkan's own definition, so a Zig Vulkan
// binding's handles convert to these with a pointer cast.
pub const VkInstance_T = opaque {};
pub const VkInstance = ?*VkInstance_T;
pub const VkPhysicalDevice_T = opaque {};
pub const VkPhysicalDevice = ?*VkPhysicalDevice_T;
/// A non-dispatchable handle: a pointer on every 64-bit target, which is
/// every target this package builds (on a 32-bit one C declares it `uint64_t`).
pub const VkSurfaceKHR_T = opaque {};
pub const VkSurfaceKHR = ?*VkSurfaceKHR_T;
/// Declared, never defined, by SDL's header.
pub const VkAllocationCallbacks = opaque {};

pub extern fn SDL_Vulkan_LoadLibrary(path: ?[*:0]const u8) bool;
pub extern fn SDL_Vulkan_GetVkGetInstanceProcAddr() SDL_FunctionPointer;
pub extern fn SDL_Vulkan_UnloadLibrary() void;
pub extern fn SDL_Vulkan_GetInstanceExtensions(count: ?*u32) ?[*]const ?[*:0]const u8;
pub extern fn SDL_Vulkan_CreateSurface(window: ?*SDL_Window, instance: VkInstance, allocator: ?*const VkAllocationCallbacks, surface: ?*VkSurfaceKHR) bool;
pub extern fn SDL_Vulkan_DestroySurface(instance: VkInstance, surface: VkSurfaceKHR, allocator: ?*const VkAllocationCallbacks) void;
pub extern fn SDL_Vulkan_GetPresentationSupport(instance: VkInstance, physicalDevice: VkPhysicalDevice, queueFamilyIndex: u32) bool;
