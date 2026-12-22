const std = @import("std");
const c = @import("c.zig");
const init = @import("init.zig");
const vulkan = @import("vulkan.zig");
const gpu_video = @import("testing/gpu_video.zig");
const headless = @import("testing/headless.zig");
const vulkan_proof = @import("testing/vulkan_proof.zig");
const windows = @import("testing/windows.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const video: init.Flags = .{ .video = true };

test "the Vulkan handles are SDL's declared types, each one pointer wide" {
    try headless.setUp();
    try expect(c.vulkan.VkInstance == ?*vulkan.Instance);
    try expect(c.vulkan.VkPhysicalDevice == ?*vulkan.PhysicalDevice);
    try expect(c.vulkan.VkSurfaceKHR == ?*vulkan.Surface);
    inline for (.{ *vulkan.Instance, *vulkan.PhysicalDevice, *vulkan.Surface, ?*vulkan.Surface }) |Handle| {
        try expectEqual(@sizeOf(usize), @sizeOf(Handle));
    }
    // VkSurfaceKHR is a uint64_t non-dispatchable handle in C, a pointer
    // on the 64-bit targets: the same 8 bytes.
    try expectEqual(@sizeOf(u64), @sizeOf(?*vulkan.Surface));
}

test "the loader, where the host has one, gives vkGetInstanceProcAddr and the instance extensions; with none, each call fails" {
    try headless.setUp();
    try init.initSubSystem(video);
    defer init.quitSubSystem(video);
    // With no loader loaded the question is answered before SDL, which
    // would call through a null pointer on Windows, sees these pointers.
    // safe: never read; the wrapper returns before SDL takes them.
    const instance: *vulkan.Instance = @ptrFromInt(@alignOf(usize));
    // safe: as above.
    const physical_device: *vulkan.PhysicalDevice = @ptrFromInt(@alignOf(usize));
    try expect(!vulkan.getPresentationSupport(instance, physical_device, 0));

    vulkan.loadLibrary(null) catch {
        // No Vulkan loader on this host: SDL has nothing to hand out.
        try expectError(error.SdlFailed, vulkan.getVkGetInstanceProcAddr());
        try expectError(error.SdlFailed, vulkan.getInstanceExtensions());
        try expectError(error.SdlFailed, vulkan.loadLibrary("no-such-vulkan-loader"));
        if (vulkan_proof.running()) return error.NoVulkanLoader;
        std.debug.print("zplatform vulkan tests: no Vulkan loader on this host; only the refusals are exercised\n", .{});
        return;
    };
    defer vulkan.unloadLibrary();
    _ = try vulkan.getVkGetInstanceProcAddr();
    const extensions = try vulkan.getInstanceExtensions();
    try expect(extensions.len >= 1);
    var surface = false;
    for (extensions) |name| surface = surface or std.mem.eql(u8, std.mem.span(name.?), "VK_KHR_surface");
    try expect(surface);
}

/// The Vulkan functions the surface test calls, by hand: the package
/// has no Vulkan binding of its own.
const vk = struct {
    const InstanceCreateInfo = extern struct {
        s_type: u32 = 1, // VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO
        next: ?*const anyopaque = null,
        flags: u32 = 0,
        application_info: ?*const anyopaque = null,
        layer_count: u32 = 0,
        layers: ?[*]const ?[*:0]const u8 = null,
        extension_count: u32,
        extensions: ?[*]const ?[*:0]const u8,
    };
    const GetInstanceProcAddr = *const fn (?*vulkan.Instance, [*:0]const u8) callconv(.c) ?*const anyopaque;
    const CreateInstance = *const fn (*const InstanceCreateInfo, ?*const vulkan.AllocationCallbacks, *?*vulkan.Instance) callconv(.c) i32;
    const DestroyInstance = *const fn (*vulkan.Instance, ?*const vulkan.AllocationCallbacks) callconv(.c) void;
    const EnumeratePhysicalDevices = *const fn (*vulkan.Instance, *u32, ?[*]?*vulkan.PhysicalDevice) callconv(.c) i32;
    const GetPhysicalDeviceSurfaceSupport = *const fn (*vulkan.PhysicalDevice, u32, *vulkan.Surface, *u32) callconv(.c) i32;

    fn load(comptime Function: type, get: GetInstanceProcAddr, instance: ?*vulkan.Instance, name: [*:0]const u8) !Function {
        const function = get(instance, name) orelse return error.NoVulkanFunction;
        // safe: Vulkan gives the function of that name, whose type this is.
        return @ptrCast(@alignCast(function));
    }
};

test "a surface for a window, made with the program's own instance, which its driver can present to" {
    try headless.setUp();
    // It needs a driver known to make this platform's surfaces.
    if (!vulkan_proof.running()) return error.SkipZigTest;
    try gpu_video.start();
    defer init.quitSubSystem(video);
    try vulkan.loadLibrary(null);
    defer vulkan.unloadLibrary();

    // safe: SDL gives the driver's vkGetInstanceProcAddr, whose type this is.
    const get: vk.GetInstanceProcAddr = @ptrCast(@alignCast(try vulkan.getVkGetInstanceProcAddr()));
    const extensions = try vulkan.getInstanceExtensions();
    var made: ?*vulkan.Instance = null;
    const create = try vk.load(vk.CreateInstance, get, null, "vkCreateInstance");
    try expectEqual(0, create(&.{ .extension_count = @intCast(extensions.len), .extensions = extensions.ptr }, null, &made));
    const instance = made.?;
    const destroy = try vk.load(vk.DestroyInstance, get, instance, "vkDestroyInstance");
    defer destroy(instance, null);

    var devices: [1]?*vulkan.PhysicalDevice = .{null};
    var count: u32 = devices.len;
    const enumerate = try vk.load(vk.EnumeratePhysicalDevices, get, instance, "vkEnumeratePhysicalDevices");
    // VK_SUCCESS, or VK_INCOMPLETE on a host with more than one.
    const enumerated = enumerate(instance, &count, &devices);
    try expect(enumerated == 0 or enumerated == 5);
    const device = devices[0].?;
    try expect(vulkan.getPresentationSupport(instance, device, 0));

    const window = try windows.create("zplatform vulkan test", 64, 64, .{ .hidden = true, .vulkan = true });
    defer window.destroy();
    const surface = try vulkan.createSurface(window, instance, null);
    defer vulkan.destroySurface(instance, surface, null);
    var supported: u32 = 0;
    const support = try vk.load(vk.GetPhysicalDeviceSurfaceSupport, get, instance, "vkGetPhysicalDeviceSurfaceSupportKHR");
    try expectEqual(0, support(device, 0, surface, &supported));
    try expectEqual(1, supported);
}
