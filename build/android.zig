//! The Android half of `sdl.zig`: SDL 3.4.22 with every driver it has there,
//! compiled against the C library and the system libraries of Google's NDK,
//! which the developer has under Google's licence. Nothing of the NDK is here.
//!
//! The sources and the keys are what SDL's own CMake configures with the NDK's
//! toolchain file, on the API levels 21, 29 and 36, for arm64-v8a and x86_64.
//! One file of CMake's is left out: dialog/unix/SDL_zenitymessagebox.c, which
//! runs a Linux desktop's `zenity` and which nothing of Android's calls.
//!
//! The Java half of SDL, which an app compiles into its package, is in the
//! `sdl` dependency: `java` is its folder.
const std = @import("std");
const ndk_version = @import("android/ndk_version.zig");
const absence = @import("android/absence.zig");
const c_flags = @import("sdl.zig").c_flags;

/// Why nothing is built for Android where `findNdk` finds none: every place it
/// looks at.
pub const no_ndk = "an Android target needs Google's NDK, and none was found: " ++
    "set ANDROID_NDK_HOME or ANDROID_NDK_ROOT to the NDK, or ANDROID_HOME or ANDROID_SDK_ROOT to the Android SDK " ++
    "whose `ndk` folder holds one, or give `add` in zplatform's build.zig its folder as `android_ndk`";

/// The NDK's folder, the one that holds `source.properties`, by the variables
/// Google's own tools read: `ANDROID_NDK_HOME`, `ANDROID_NDK_ROOT`, or the
/// newest version under `ndk` in `ANDROID_HOME` or `ANDROID_SDK_ROOT`, a beta
/// only where no release is. Null where none of them leads to one.
pub fn findNdk(b: *std.Build) ?std.Build.LazyPath {
    // Neither the environment nor that folder is among what Zig watches.
    b.graph.poisonCache();
    const environ = &b.graph.environ_map;
    for ([_][]const u8{ "ANDROID_NDK_HOME", "ANDROID_NDK_ROOT" }) |name| {
        const folder = environ.get(name) orelse continue;
        if (folder.len != 0) return b.graph.cwdRelativePath(folder);
    }
    for ([_][]const u8{ "ANDROID_HOME", "ANDROID_SDK_ROOT" }) |name| {
        const sdk = environ.get(name) orelse continue;
        if (sdk.len == 0) continue;
        const ndks = b.pathJoin(&.{ sdk, "ndk" });
        const newest = newestIn(b, ndks) orelse continue;
        return b.graph.cwdRelativePath(b.pathJoin(&.{ ndks, newest }));
    }
    return null;
}

/// What the development checks do about Android on this host.
pub fn onThisHost(b: *std.Build) absence.Answer {
    const host = b.graph.host.result;
    return absence.answer(findNdk(b) != null, b.graph.environ_map.contains("GITHUB_ACTIONS"), host.os.tag, host.cpu.arch);
}

/// The name of the folder in `path` that holds the best NDK. One without a
/// `source.properties` is none, such as what a broken installation leaves.
fn newestIn(b: *std.Build, path: []const u8) ?[]const u8 {
    const io = b.graph.io;
    var dir = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return null;
    defer dir.close(io);
    var newest: ?struct { revision: ndk_version.Revision, name: []const u8 } = null;
    var buffer: [4096]u8 = undefined;
    var entries = dir.iterate();
    while (entries.next(io) catch return null) |entry| {
        const file = b.pathJoin(&.{ entry.name, "source.properties" });
        // What cannot be read says nothing, and is passed over as what has none.
        const properties = dir.readFile(io, file, &buffer) catch "";
        const revision = ndk_version.read(properties) orelse continue;
        if (newest) |best| if (!revision.isBetterThan(best.revision)) continue;
        newest = .{ .revision = revision, .name = b.graph.dupeString(entry.name) };
    }
    return if (newest) |best| best.name else null;
}

/// The NDK's headers and libraries, which it keeps in the folder of the system
/// its tools run on.
fn sysroot(b: *std.Build, ndk: std.Build.LazyPath) std.Build.LazyPath {
    return ndk.path(b, b.fmt("toolchains/llvm/prebuilt/{s}-x86_64/sysroot", .{switch (b.graph.host.result.os.tag) {
        .macos => "darwin",
        .windows => "windows",
        else => "linux",
    }}));
}

/// The folder of the NDK's libraries for `target` and its API level.
pub fn libraries(b: *std.Build, ndk: std.Build.LazyPath, target: std.Target) std.Build.LazyPath {
    return sysroot(b, ndk).path(b, b.fmt("usr/lib/{t}-linux-android/{d}", .{ target.cpu.arch, apiLevel(target) }));
}

/// The folders of the NDK's C headers for `target`.
pub fn headers(b: *std.Build, ndk: std.Build.LazyPath, target: std.Target) [2]std.Build.LazyPath {
    const include = sysroot(b, ndk).path(b, "usr/include");
    return .{ include.path(b, b.fmt("{t}-linux-android", .{target.cpu.arch})), include };
}

/// The NDK's C library for `target`, as the file `zig libc` prints. Zig has no
/// C library for Android, so whatever links one there needs this file. A
/// program writes it as the build runs, after another run of it has looked
/// whether the NDK has that API level (build/android/libc_file.zig). `b` is this package's
/// builder.
pub fn libcFile(b: *std.Build, ndk: std.Build.LazyPath, target: std.Target) std.Build.LazyPath {
    const program = b.addExecutable(.{
        .name = "android-libc-file",
        .root_module = b.createModule(.{
            .root_source_file = b.path("build/android/libc_file.zig"),
            .target = b.graph.host,
            .optimize = .debug,
        }),
    });
    const look = b.addRunArtifact(program);
    const write = b.addRunArtifact(program);
    for ([_]*std.Build.Step.Run{ look, write }) |run| {
        run.addDirectoryArg2(ndk, .{ .make_absolute = true });
        run.addDirectoryArg2(sysroot(b, ndk), .{ .make_absolute = true });
        run.addArg(b.fmt("{t}-linux-android", .{target.cpu.arch}));
        run.addArg(b.fmt("{d}", .{apiLevel(target)}));
    }
    look.expectExitCode(0);
    look.has_side_effects = true; // the NDK may change where its path does not
    write.step.dependOn(&look.step);
    return write.addOutputFileArg2("android-libc.txt", .{});
}

/// The Android API level `target` is for, the lowest a device may have:
/// `-Dtarget=aarch64-linux-android.35`, or 29 where the target names none.
pub fn apiLevel(target: std.Target) u32 {
    return target.os.version_range.linux.android;
}

/// The folder of SDL's Java sources, `org/libsdl/app/SDLActivity.java` and the
/// rest, which an app's package is compiled with.
pub fn java(sdl: *std.Build.Dependency) std.Build.LazyPath {
    return sdl.path("android-project/app/src/main/java");
}

/// Adds to `module` (SDL's C module) what Android needs, and sets its keys.
/// Called by `sdl.zig` only where the target's ABI is Android's.
pub fn configure(
    b: *std.Build,
    src: std.Build.LazyPath,
    module: *std.Build.Module,
    config_h: *std.Build.Step.ConfigHeader,
    target: std.Target,
    ndk: std.Build.LazyPath,
) void {
    setKeys(config_h, apiLevel(target));

    // An app's native code is a shared library, which Android's Java loads.
    module.pic = true;
    // HIDAPI's Android half is C++. Zig's libc++ is linked into the library, so
    // an app's package needs no libc++_shared.so of the NDK's.
    module.link_libcpp = true;
    // The NDK's toolchain file defines it, and SDL_assert.h asks for it.
    module.addCMacro("ANDROID", "1");
    module.addCMacro("GL_GLEXT_PROTOTYPES", "1");
    module.addCSourceFiles(.{ .root = src, .files = &sources, .flags = &c_flags });
    module.addLibraryPath(libraries(b, ndk, target));
    // They are the NDK's, whatever a pkg-config of this host knows by the name.
    for (system_libraries) |name| module.linkSystemLibrary(name, .{ .use_pkg_config = .no });
}

/// Sets the keys of SDL_build_config.h for Android from API level `level` on.
pub fn setKeys(config_h: *std.Build.Step.ConfigHeader, level: u32) void {
    config_h.addValues(config);
    for (since) |s| for (s.keys) |key| config_h.addValue(key, bool, level >= s.level);
    config_h.addValue("HAVE_SEM_TIMEDWAIT", bool, level < 30);
}

/// SDL's files for Android beyond the ones every system compiles.
pub const sources = [_][]const u8{
    "audio/aaudio/SDL_aaudio.c",
    "audio/openslES/SDL_openslES.c",
    "camera/android/SDL_camera_android.c",
    "core/android/SDL_android.c",
    "dialog/android/SDL_androiddialog.c",
    "filesystem/android/SDL_sysfilesystem.c",
    "filesystem/posix/SDL_sysfsops.c",
    "haptic/android/SDL_syshaptic.c",
    "hidapi/android/hid.cpp",
    "joystick/android/SDL_sysjoystick.c",
    "loadso/dlopen/SDL_sysloadso.c",
    "locale/android/SDL_syslocale.c",
    "main/generic/SDL_sysmain_callbacks.c",
    "misc/android/SDL_sysurl.c",
    "power/android/SDL_syspower.c",
    "process/dummy/SDL_dummyprocess.c",
    "sensor/android/SDL_androidsensor.c",
    "thread/pthread/SDL_syscond.c",
    "thread/pthread/SDL_sysmutex.c",
    "thread/pthread/SDL_sysrwlock.c",
    "thread/pthread/SDL_syssem.c",
    "thread/pthread/SDL_systhread.c",
    "thread/pthread/SDL_systls.c",
    "time/unix/SDL_systime.c",
    "timer/unix/SDL_systimer.c",
    "tray/dummy/SDL_tray.c",
    "video/android/SDL_androidclipboard.c",
    "video/android/SDL_androidevents.c",
    "video/android/SDL_androidgl.c",
    "video/android/SDL_androidkeyboard.c",
    "video/android/SDL_androidmessagebox.c",
    "video/android/SDL_androidmouse.c",
    "video/android/SDL_androidpen.c",
    "video/android/SDL_androidtouch.c",
    "video/android/SDL_androidvideo.c",
    "video/android/SDL_androidvulkan.c",
    "video/android/SDL_androidwindow.c",
};

/// The largest memory page of an Android device, which a library's segments must
/// be aligned to. Devices have pages of 4 KB or 16 KB.
pub const page_size = 16384;

/// Makes `program` one that Android loads: at any address, with its C library
/// as the system's shared one, and with segments of whole pages. Zig's own linker,
/// which links x86_64 in Debug, does not know that last option and says nothing.
/// So LLVM's links every program for Android, and one that asks for the other is
/// refused.
pub fn fit(program: *std.Build.Step.Compile) void {
    if (program.kind == .exe or program.kind == .@"test") {
        program.linkage = .dynamic;
        program.pie = true;
    }
    program.link_z_max_page_size = page_size;
    if (program.use_lld == false) {
        program.step.dependOn(&program.step.owner.addFail("zplatform: a program for Android is linked by LLVM's linker, as Zig's own " ++
            "does not align it to memory pages of 16 KB: leave `use_lld` out").step);
        return;
    }
    program.use_lld = true;
    // LLVM's linker comes with LLVM's code, unless the program says otherwise.
    if (program.use_llvm == null) program.use_llvm = true;
}

/// Makes `step` link `program` and look whether a device with the largest page
/// loads it (`android/pages.zig`). `package` is zplatform's own builder.
pub fn checkPages(package: *std.Build, program: *std.Build.Step.Compile, step: *std.Build.Step) void {
    const run = program.step.owner.addRunArtifact(package.addExecutable(.{
        .name = "android-pages",
        .root_module = package.createModule(.{
            .root_source_file = package.path("build/android/pages.zig"),
            .target = package.graph.host,
            .optimize = .safe,
        }),
    }));
    run.addArtifactArg2(program, .{});
    run.expectExitCode(0);
    step.dependOn(&run.step);
}

/// What SDL links there. Vulkan, AAudio and the camera it opens as it runs.
pub const system_libraries = [_][]const u8{ "dl", "log", "android", "OpenSLES", "GLESv1_CM", "GLESv2", "m" };

/// The keys of SDL_build_config.h that differ from `sdl.zig`'s base on every
/// API level.
const config = .{
    .HAVE_ALLOCA_H = true,
    .HAVE_ICONV_H = true,
    .HAVE_MALLOC_H = true,
    .HAVE_DLOPEN = true,
    .HAVE_FDATASYNC = true,
    .HAVE_GETHOSTNAME = true,
    .HAVE_SETENV = true,
    .HAVE_UNSETENV = true,
    .HAVE_BCOPY = true,
    .HAVE_WCSLCPY = true,
    .HAVE_WCSLCAT = true,
    .HAVE_STRLCPY = true,
    .HAVE_STRLCAT = true,
    .HAVE_ISINFF = true,
    .HAVE_ISNANF = true,
    .HAVE_POSIX_FALLOCATE = true,
    .HAVE_SIGACTION = true,
    .HAVE_SA_SIGACTION = true,
    .HAVE_ST_MTIM = true,
    .HAVE_SETJMP = true,
    .HAVE_NANOSLEEP = true,
    .HAVE_GMTIME_R = true,
    .HAVE_LOCALTIME_R = true,
    .HAVE_SYSCONF = true,
    .HAVE_CLOCK_GETTIME = true,
    .HAVE_GETPAGESIZE = true,
    .HAVE_PTHREAD_CONDATTR_SETCLOCK = true,
    .HAVE_PTHREAD_SETNAME_NP = true,
    .HAVE_GETAUXVAL = true,
    .HAVE_PPOLL = true,
    .HAVE_GETRESUID = true,
    .HAVE_GETRESGID = true,
    .HAVE_O_CLOEXEC = true,
    .SDL_AUDIO_DRIVER_OPENSLES = true,
    .SDL_AUDIO_DRIVER_AAUDIO = true,
    .SDL_JOYSTICK_ANDROID = true,
    .SDL_HAPTIC_ANDROID = true,
    .SDL_PROCESS_DUMMY = true,
    .SDL_SENSOR_ANDROID = true,
    .SDL_LOADSO_DLOPEN = true,
    .SDL_THREAD_PTHREAD = true,
    .SDL_THREAD_PTHREAD_RECURSIVE_MUTEX = true,
    .SDL_TIME_UNIX = true,
    .SDL_TIMER_UNIX = true,
    .SDL_VIDEO_DRIVER_ANDROID = true,
    .SDL_VIDEO_OPENGL_ES = true,
    .SDL_POWER_ANDROID = true,
    .SDL_FILESYSTEM_ANDROID = true,
    .SDL_FSOPS_POSIX = true,
    .SDL_CAMERA_DRIVER_ANDROID = true,
    .SDL_TRAY_DUMMY = true,
    .DYNAPI_NEEDS_DLOPEN = true,
    .SDL_VIDEO_RENDER_OGL = false,
    .SDL_VIDEO_OPENGL = false,
    .SDL_STORAGE_STEAM = false,
};

/// The keys of functions Android's C library has from an API level on, which
/// is the one its header names (`__INTRODUCED_IN`). SDL takes `sem_timedwait`
/// only where there is no `sem_clockwait`.
const since = [_]struct { level: u32, keys: []const []const u8 }{
    .{ .level = 23, .keys = &.{"HAVE_SIGTIMEDWAIT"} },
    .{ .level = 24, .keys = &.{ "HAVE_FOPEN64", "HAVE_FSEEKO64" } },
    .{ .level = 26, .keys = &.{"HAVE_NL_LANGINFO"} },
    .{ .level = 28, .keys = &.{"HAVE_ICONV"} },
    .{ .level = 30, .keys = &.{ "HAVE_MEMFD_CREATE", "HAVE_SEM_CLOCKWAIT" } },
    .{ .level = 34, .keys = &.{ "HAVE_POSIX_SPAWN_FILE_ACTIONS_ADDCHDIR", "HAVE_POSIX_SPAWN_FILE_ACTIONS_ADDCHDIR_NP" } },
};
