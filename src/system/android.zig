//! What only Android has (`SDL_system.h`): Java's side of the program, the
//! app's directories, permissions, toasts and messages to SDL's activity.
//!
//! These functions exist only on Android: a call compiled for another target
//! is a compile error.
//!
//! Every one but `getSdkVersion` calls Java, and most call SDL's activity,
//! so call them from the program's main (`app.exportMain`) onward: SDL checks
//! for neither. SDL attaches the calling thread to Java's virtual machine
//! where it is not, and detaches it as it ends. A thread that cannot be
//! attached is answered with an error here, where SDL would read through a
//! null pointer (UPSTREAM.md).

const c = @import("../c.zig");
const callback = @import("../callback.zig");
const err = @import("../error.zig");
const mirror = @import("../mirror.zig");
const ownership = @import("../ownership.zig");
const target = @import("../target.zig");

const Error = err.Error;

/// Refuses a call of `name` compiled for a target that is not Android.
inline fn exists(comptime name: []const u8) void {
    if (comptime !target.android) @compileError("zplatform.system: android." ++ name ++ " exists only on Android");
}

/// The calling thread's JNI environment, with a message where there is none:
/// SDL logs that and sets no error, and its other functions here use the
/// environment without looking.
fn attached() Error!*anyopaque {
    return c.system.SDL_GetAndroidJNIEnv() orelse failed("this thread could not be attached to Java's virtual machine");
}

/// `error.SdlFailed` with a message of its own, for a failure SDL reports
/// without one.
fn failed(comptime message: []const u8) Error {
    err.setError(message, .{});
    return error.SdlFailed;
}

/// A thread's JNI environment, C's `JNIEnv`. It is that thread's alone: hand
/// it to no other.
pub const JniEnv = opaque {
    /// SDL's type for it: its header names no JNI type.
    pub const Raw = anyopaque;

    /// The `JNIEnv *`, for the caller to cast to its own declaration of it:
    /// `const env: *JNIEnv = @ptrCast(@alignCast(jni.ptr()));`
    pub fn ptr(self: *JniEnv) *anyopaque {
        return self;
    }
};

/// The calling thread's JNI environment, valid until the thread ends. Ask on
/// each thread that uses one. Any thread may call it.
pub inline fn getJniEnv() Error!*JniEnv {
    exists("getJniEnv");
    return mirror.cast(*JniEnv, try attached());
}

/// The app's activity, C's `jobject`: a local reference of the thread that
/// asked for it.
pub const Activity = opaque {
    /// SDL's type for it: its header names no JNI type.
    pub const Raw = anyopaque;

    /// The `jobject`, for JNI calls on the same thread's `JniEnv`.
    pub fn ptr(self: *Activity) *anyopaque {
        return self;
    }
};

/// The app's activity, SDL's `SDLActivity` unless the app gave SDL another.
///
/// Each call makes a new local reference, valid on this thread alone, which
/// the caller releases with JNI's `DeleteLocalRef`. Java releases it by
/// itself only when the native code it called returns, or the thread ends,
/// and a program's main returns when the app ends: a reference left behind
/// each frame fills the thread's table, and Android ends the app. To keep
/// the activity or hand it to another thread, make a global reference. Any
/// thread may call it.
pub inline fn getActivity() Error!*Activity {
    exists("getActivity");
    _ = try attached();
    const activity = c.system.SDL_GetAndroidActivity() orelse return failed("SDL has no Android activity");
    return mirror.cast(*Activity, activity);
}

/// The version of Android's API the device runs ("API level"), such as 34,
/// or 0 when Android does not say. SDL reads it once. Any thread may call
/// it.
pub inline fn getSdkVersion() c_int {
    exists("getSdkVersion");
    return c.system.SDL_GetAndroidSDKVersion();
}

/// Whether the app runs on a Chromebook. Any thread may call it.
pub inline fn isChromebook() Error!bool {
    exists("isChromebook");
    _ = try attached();
    return c.system.SDL_IsChromebook();
}

/// Whether the device is in Samsung's DeX mode, which shows its apps on a
/// desktop. It can change while the app runs. Any thread may call it.
pub inline fn isDeXMode() Error!bool {
    exists("isDeXMode");
    _ = try attached();
    return c.system.SDL_IsDeXMode();
}

/// Has Android do what its back button does, which usually leaves the app.
/// It happens later, on Android's UI thread, and not at all once the
/// activity is finishing. Any thread may call it.
///
/// It is for an app that takes the back button for itself
/// (`SDL_HINT_ANDROID_TRAP_BACK_BUTTON`) and then wants to leave.
pub inline fn sendBackButton() Error!void {
    exists("sendBackButton");
    _ = try attached();
    c.system.SDL_SendAndroidBackButton();
}

/// The directory of the app's own files, which no other app can read, such
/// as `/data/data/org.example.app/files`.
///
/// The text is SDL's, kept for the life of the process. Any thread may call
/// it, as may the two functions after it.
pub inline fn getInternalStoragePath() Error![:0]const u8 {
    exists("getInternalStoragePath");
    _ = try attached();
    return ownership.borrowed(c.system.SDL_GetAndroidInternalStoragePath()) orelse error.SdlFailed;
}

/// The app's directory on external storage, which the user, and on older
/// versions of Android other apps, can read and write, such as
/// `/storage/emulated/0/Android/data/org.example.app/files`. It fails while
/// there is no external storage (`getExternalStorageState`).
///
/// The text is SDL's, kept for the life of the process: after the first
/// success the path is the same even with the storage gone.
pub inline fn getExternalStoragePath() Error![:0]const u8 {
    exists("getExternalStoragePath");
    // SDL looks for a missing activity only in this one of the three paths.
    _ = try getInternalStoragePath();
    return ownership.borrowed(c.system.SDL_GetAndroidExternalStoragePath()) orelse error.SdlFailed;
}

/// The app's directory for files it can make again, such as
/// `/data/data/org.example.app/cache`. Android deletes them when it needs
/// the room.
///
/// The text is SDL's, kept for the life of the process.
pub inline fn getCachePath() Error![:0]const u8 {
    exists("getCachePath");
    // As in getExternalStoragePath.
    _ = try getInternalStoragePath();
    return ownership.borrowed(c.system.SDL_GetAndroidCachePath()) orelse error.SdlFailed;
}

/// What can be done with external storage now.
pub const ExternalStorage = enum {
    /// Nothing: it is absent, or in use by another system.
    unavailable,
    /// It can be read.
    read_only,
    /// It can be read and written.
    read_write,
};

/// What can be done with external storage now. SDL asks Android on each
/// call, and writes the answer to Android's log. Any thread may call it.
pub inline fn getExternalStorageState() Error!ExternalStorage {
    exists("getExternalStorageState");
    _ = try attached();
    const state = c.system.SDL_GetAndroidExternalStorageState();
    if (state & c.system.SDL_ANDROID_EXTERNAL_STORAGE_WRITE != 0) return .read_write;
    if (state & c.system.SDL_ANDROID_EXTERNAL_STORAGE_READ != 0) return .read_only;
    return .unavailable;
}

/// The lowest command `sendMessage` takes; those below are SDL's own.
pub const first_user_command = 0x8000;

/// Sends `command` and `param` to SDL's activity, for a program whose
/// activity extends `SDLActivity` and overrides `onUnhandledMessage(int
/// command, Object param)`, which Android's UI thread calls later. Without
/// the override Android logs an error.
///
/// Fails for a `command` below `first_user_command`, and when there is no
/// activity to take the message. Any thread may call it.
pub inline fn sendMessage(command: u32, param: c_int) Error!void {
    exists("sendMessage");
    _ = try attached();
    if (c.system.SDL_SendAndroidMessage(command, param)) return;
    // SDL sets a message for the command, and none for the activity.
    if (command < first_user_command) return error.SdlFailed;
    return failed("SDL's activity did not take the message");
}

/// How long a toast stays.
pub const ToastDuration = enum(c_int) {
    /// About two seconds.
    short = 0,
    /// About three and a half.
    long = 1,
};

/// Where a toast appears.
pub const ToastPlacement = struct {
    /// A value of Android's `Gravity`, such as 0x30 for the top.
    gravity: u31,
    /// How far from there, across, in pixels.
    x_offset: c_int = 0,
    /// How far from there, down or up, in pixels.
    y_offset: c_int = 0,
};

/// Shows a toast, a short note over whatever is on the screen, at
/// `placement`, or where Android puts toasts with null. Those of an app that
/// targets Android 11 or later always appear there.
///
/// `message` must be valid UTF-8: Android may end the app over other text.
/// Success means Android's UI thread was asked to show it. Any thread may
/// call it.
pub inline fn showToast(message: [:0]const u8, duration: ToastDuration, placement: ?ToastPlacement) Error!void {
    exists("showToast");
    _ = try attached();
    const gravity: c_int = if (placement) |at| at.gravity else -1;
    const x_offset: c_int = if (placement) |at| at.x_offset else 0;
    const y_offset: c_int = if (placement) |at| at.y_offset else 0;
    if (!c.system.SDL_ShowAndroidToast(message.ptr, @backingInt(duration), gravity, x_offset, y_offset))
        return failed("SDL's activity did not show the toast");
}

/// SDL's `SDL_RequestAndroidPermissionCallback`, which is private in the raw
/// layer, since SDL's header declares it for Android alone.
const PermissionCallback = @typeInfo(@TypeOf(c.system.SDL_RequestAndroidPermission)).@"fn".param_types[1].?;

/// Asks the user for a permission of Android's, such as
/// "android.permission.CAMERA", which the app's manifest must name too. It
/// does not wait for the answer. SDL asks for the microphone and the camera
/// itself when either is opened.
///
/// `context` points to a value whose type has
/// `pub fn answered(self, permission: [:0]const u8, granted: bool) void`.
/// SDL calls it at most once:
///
/// - on the calling thread, before this returns, when the app has the
///   permission already, or Android is older than 6.0 (API level 23) and
///   gives them all at install;
/// - on Android's UI thread otherwise, once the user has answered, with no
///   lock held. That is neither the program's main thread nor SDL's.
///
/// `granted` is also false when Android calls the request off.
///
/// So `answered` must be ready to run on any thread, before or after this
/// returns: hand the answer to the main thread and do the work there. The
/// permission's name is valid until it returns.
///
/// It may never run: the app can be ended first, or Android can destroy the
/// activity that asked. Nothing takes a request back, so `context` must stay
/// valid until `answered` has run, and for the life of the process if it
/// never does. An app whose own Java code requests permissions through SDL's
/// activity must number them apart from SDL's, which count up from 0
/// (UPSTREAM.md).
///
/// An error means nothing was asked, and `answered` does not run. Any thread
/// may call it.
pub inline fn requestPermission(permission: [:0]const u8, context: anytype) Error!void {
    exists("requestPermission");
    _ = try attached();
    const adapter = callback.view(PermissionAnswer(@TypeOf(context)), context);
    // Committed first: the answer may come, and release it, inside the call.
    const token = callback.stored(PermissionCallback, "answered", adapter).commit();
    errdefer token.release();
    return err.ok(c.system.SDL_RequestAndroidPermission(permission.ptr, token.function, token.userdata));
}

/// SDL's view of a permission request's context: the end of the request,
/// and SDL's text, never null, handed on as a slice.
fn PermissionAnswer(comptime Context: type) type {
    return opaque {
        const Self = @This();

        /// SDL's permission callback. SDL forgets the request before it
        /// calls this, so it comes once.
        pub fn answered(self: *Self, permission: ?[:0]const u8, granted: bool) void {
            callback.stored(PermissionCallback, "answered", self).release();
            const context = callback.contextOf(Context, self);
            context.answered(permission orelse return, granted);
        }
    };
}
