//! SDL_system.h, SDL 3.4.22.
//!
//! Every function here is declared on every target, as SDL exports a stub
//! for each on every platform. The types SDL's header declares only for
//! Windows, iOS, Android or GDK are not `pub`: on a target whose header hides
//! them they have no C twin, and the ABI check refuses a public type it cannot
//! pair. The functions that use them are compared, callback included, where
//! the header shows them, and so are Android's two constants: on Windows by
//! the ABI check of that target, and for iOS, Android and GDK by
//! `src/testing/abi_platform.zig`, which reads the header as each of them
//! does.
const SDL_DisplayID = @import("video.zig").SDL_DisplayID;
const SDL_Window = @import("video.zig").SDL_Window;
const CEnum = @import("enum.zig").CEnum;

// Windows (SDL_PLATFORM_WINDOWS).
const tagMSG = opaque {};
const MSG = tagMSG;
const SDL_WindowsMessageHook = ?*const fn (userdata: ?*anyopaque, msg: ?*MSG) callconv(.c) bool;

pub extern fn SDL_SetWindowsMessageHook(callback: SDL_WindowsMessageHook, userdata: ?*anyopaque) void;
pub extern fn SDL_GetDirect3D9AdapterIndex(displayID: SDL_DisplayID) c_int;
pub extern fn SDL_GetDXGIOutputInfo(displayID: SDL_DisplayID, adapterIndex: ?*c_int, outputIndex: ?*c_int) bool;

pub const _XEvent = opaque {};
pub const XEvent = _XEvent;
pub const SDL_X11EventHook = ?*const fn (userdata: ?*anyopaque, xevent: ?*XEvent) callconv(.c) bool;

pub extern fn SDL_SetX11EventHook(callback: SDL_X11EventHook, userdata: ?*anyopaque) void;
pub extern fn SDL_SetLinuxThreadPriority(threadID: i64, priority: c_int) bool;
pub extern fn SDL_SetLinuxThreadPriorityAndPolicy(threadID: i64, sdlPriority: c_int, schedPolicy: c_int) bool;

// iOS (SDL_PLATFORM_IOS).
const SDL_iOSAnimationCallback = ?*const fn (userdata: ?*anyopaque) callconv(.c) void;

pub extern fn SDL_SetiOSAnimationCallback(window: ?*SDL_Window, interval: c_int, callback: SDL_iOSAnimationCallback, callbackParam: ?*anyopaque) bool;
pub extern fn SDL_SetiOSEventPump(enabled: bool) void;

pub extern fn SDL_GetAndroidJNIEnv() ?*anyopaque;
pub extern fn SDL_GetAndroidActivity() ?*anyopaque;
pub extern fn SDL_GetAndroidSDKVersion() c_int;
pub extern fn SDL_IsChromebook() bool;
pub extern fn SDL_IsDeXMode() bool;
pub extern fn SDL_SendAndroidBackButton() void;

// Android (SDL_PLATFORM_ANDROID): the bits of
// `SDL_GetAndroidExternalStorageState`.
pub const SDL_ANDROID_EXTERNAL_STORAGE_READ: u32 = 0x01;
pub const SDL_ANDROID_EXTERNAL_STORAGE_WRITE: u32 = 0x02;

pub extern fn SDL_GetAndroidInternalStoragePath() ?[*:0]const u8;
pub extern fn SDL_GetAndroidExternalStorageState() u32;
pub extern fn SDL_GetAndroidExternalStoragePath() ?[*:0]const u8;
pub extern fn SDL_GetAndroidCachePath() ?[*:0]const u8;

// Android (SDL_PLATFORM_ANDROID).
const SDL_RequestAndroidPermissionCallback = ?*const fn (userdata: ?*anyopaque, permission: ?[*:0]const u8, granted: bool) callconv(.c) void;

pub extern fn SDL_RequestAndroidPermission(permission: ?[*:0]const u8, cb: SDL_RequestAndroidPermissionCallback, userdata: ?*anyopaque) bool;
pub extern fn SDL_ShowAndroidToast(message: ?[*:0]const u8, duration: c_int, gravity: c_int, xoffset: c_int, yoffset: c_int) bool;
pub extern fn SDL_SendAndroidMessage(command: u32, param: c_int) bool;

pub extern fn SDL_IsTablet() bool;
pub extern fn SDL_IsTV() bool;

pub const SDL_Sandbox = CEnum;
pub const SDL_SANDBOX_NONE: SDL_Sandbox = 0;
pub const SDL_SANDBOX_UNKNOWN_CONTAINER: SDL_Sandbox = 1;
pub const SDL_SANDBOX_FLATPAK: SDL_Sandbox = 2;
pub const SDL_SANDBOX_SNAP: SDL_Sandbox = 3;
pub const SDL_SANDBOX_MACOS: SDL_Sandbox = 4;

pub extern fn SDL_GetSandbox() SDL_Sandbox;
pub extern fn SDL_OnApplicationWillTerminate() void;
pub extern fn SDL_OnApplicationDidReceiveMemoryWarning() void;
pub extern fn SDL_OnApplicationWillEnterBackground() void;
pub extern fn SDL_OnApplicationDidEnterBackground() void;
pub extern fn SDL_OnApplicationWillEnterForeground() void;
pub extern fn SDL_OnApplicationDidEnterForeground() void;

// iOS (SDL_PLATFORM_IOS).
pub extern fn SDL_OnApplicationDidChangeStatusBarOrientation() void;

// GDK (SDL_PLATFORM_GDK).
const XTaskQueueObject = opaque {};
const XTaskQueueHandle = ?*XTaskQueueObject;
const XUser = opaque {};
const XUserHandle = ?*XUser;

pub extern fn SDL_GetGDKTaskQueue(outTaskQueue: ?*XTaskQueueHandle) bool;
pub extern fn SDL_GetGDKDefaultUser(outUserHandle: ?*XUserHandle) bool;
