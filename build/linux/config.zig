//! Every key of SDL_build_config.h on Linux: its value, how SDL's own CMake
//! decides it, and why this build sets it so. build/linux.zig writes the
//! header from this table, and docs/linux-config.md is the table printed.
//!
//! build/linux/config_test.zig holds the table to the pinned SDL: its keys, and
//! the lines of SDL's CMake files the page quotes for each. build/linux/probes.c
//! holds the functions, headers and intrinsics it says are there to the
//! compiler and the C library.
const std = @import("std");

/// The value of a key where its `When` holds; elsewhere the key is off.
pub const Value = union(enum) {
    on,
    off,
    /// A plain `#define` of the template whose variable CMake leaves unset.
    empty,
    int: i64,
    /// Written with its quotes.
    string: []const u8,
};

/// The Linux targets a key is on for.
pub const When = union(enum) {
    always,
    /// glibc from 2.x, whatever musl has.
    glibc: u32,
    /// glibc from 2.x, and musl.
    glibc_or_musl: u32,
    /// musl, and glibc before 2.x.
    musl_or_glibc_before: u32,
    /// glibc of any version.
    gnu,
    /// CPUs other than x86.
    not_x86,
    /// CPUs other than Arm.
    not_arm,

    pub fn holds(when: When, t: std.Target) bool {
        const musl = t.abi.isMusl();
        return switch (when) {
            .always => true,
            .gnu => !musl,
            .glibc => |minor| !musl and glibcFrom(t, minor),
            .glibc_or_musl => |minor| musl or glibcFrom(t, minor),
            .musl_or_glibc_before => |minor| musl or !glibcFrom(t, minor),
            .not_x86 => !t.cpu.arch.isX86(),
            .not_arm => !t.cpu.arch.isAarch64(),
        };
    }

    fn glibcFrom(t: std.Target, minor: u32) bool {
        const version = t.os.versionRange().gnuLibCVersion() orelse return false;
        return version.order(.{ .major = 2, .minor = minor, .patch = 0 }) != .lt;
    }
};

/// How SDL's CMake decides a key. docs/linux-config.md has the commands.
pub const How = union(enum) {
    /// A check_* command compiles something. These are the variables the key
    /// is set from, where that is not the key itself.
    probe: []const []const u8,
    /// pkg-config, a CMake module or a search for a header or a library finds
    /// these `packages`.
    package: []const []const u8,
    /// Set for Linux whatever is installed, or by an option whose default on
    /// Linux decides it.
    platform,
    /// Set only in branches Linux does not take.
    other_platform,
    /// No CMake file sets it.
    never,
    /// Off here, though SDL's CMake may turn it on.
    departure,
};

pub const Group = struct {
    keys: []const []const u8,
    value: Value = .on,
    when: When = .always,
    how: How,
    why: []const u8,
};

/// The row of `key`.
pub fn find(key: []const u8) ?Group {
    for (groups) |group| {
        for (group.keys) |k| if (std.mem.eql(u8, k, key)) return group;
    }
    return null;
}

pub fn valueFor(group: Group, target: std.Target) Value {
    return if (group.when.holds(target)) group.value else .off;
}

/// Sets every key of SDL_build_config.h.cmake on `config_h`.
pub fn apply(config_h: *std.Build.Step.ConfigHeader, target: std.Target) void {
    for (groups) |group| {
        const value = valueFor(group, target);
        for (group.keys) |key| switch (value) {
            .on => config_h.addValue(key, bool, true),
            .off => config_h.addValue(key, bool, false),
            .empty => config_h.addValue(key, ?[]const u8, null),
            .int => |int| config_h.addValue(key, i64, int),
            .string => |text| config_h.addValue(key, []const u8, text),
        };
    }
}

// ---------------------------------------------------------------------------
// The upstreams SDL's CMake finds as packages

pub const Package = struct {
    name: []const u8,
    /// The version tools/linux-headers/build.zig.zon pins.
    version: []const u8,
    /// Its pins there.
    pins: []const []const u8,
    libraries: []const Library = &.{},
    /// Lines of the upstream's own build files, at the pinned tag, that give a
    /// number a configured header has.
    numbers: []const Quote = &.{},
};

/// A library SDL opens at run time, and where its own build names it.
pub const Library = struct {
    name: []const u8,
    soname: []const u8,
    /// Lines of the upstream's own build files, at the pinned tag.
    source: []const Quote,
};

/// A line of an upstream's build files, which tools/linux-headers finds there.
/// `pinned` is false where the pin holds only the headers' directory, and the
/// line was read at the same tag.
pub const Quote = struct { file: []const u8, line: u32, text: []const u8, pinned: bool = true };

fn library(name: []const u8, file: []const u8, source: []const Quote) Library {
    return .{ .name = name, .soname = file, .source = source };
}

fn quote(file: []const u8, line: u32, text: []const u8) Quote {
    return .{ .file = file, .line = line, .text = text };
}

fn atTag(file: []const u8, line: u32, text: []const u8) Quote {
    return .{ .file = file, .line = line, .text = text, .pinned = false };
}

pub const xkbcommon_version = .{ 1, 13, 3 };
pub const libdecor_version = .{ 0, 2, 5 };

/// The oldest libxkbcommon a program runs with, which SDL is told in place of
/// the pinned version. SDL makes the functions of the version it is told
/// required, and one missing at run time turns its Wayland driver off: from
/// 1.10 on, `xkb_keymap_mod_get_mask`. Below it SDL compiles code that older
/// and newer libraries have the functions for. libdecor's own version makes
/// nothing required that 0.1 lacks: SDL looks those up as optional.
pub const xkbcommon_floor = .{ 1, 0, 0 };

/// The numbers build/linux.zig writes into PulseAudio's version.h.
pub const pulseaudio_api_version = 12;
pub const pulseaudio_protocol_version = 35;
/// The number build/linux.zig writes into FriBidi's fribidi-config.h.
pub const fribidi_interface_version = 4;
/// SND_LIB_EXTRAVER of a release that is no pre-release, whose third part would
/// have a letter. build/linux/gen.zig writes it into alsa-lib's version.h.
pub const alsa_extraver = 1000000;

fn numbered(comptime file: []const u8, line: u32, comptime text: []const u8, comptime number: comptime_int) Quote {
    return quote(file, line, std.fmt.comptimePrint(text, .{number}));
}

fn dotted(comptime version: anytype) []const u8 {
    return std.fmt.comptimePrint("{d}.{d}.{d}", version);
}

pub const packages = [_]Package{
    .{
        .name = "libX11",
        .version = "1.8.14",
        .pins = &.{"libx11"},
        .libraries = &.{library("X11", "libX11.so.6", &.{
            atTag("src/Makefile.am", 356, "libX11_la_LDFLAGS = -version-number 6:4:0 -no-undefined"),
        })},
    },
    .{
        .name = "libXext",
        .version = "1.3.7",
        .pins = &.{"libxext"},
        .libraries = &.{library("Xext", "libXext.so.6", &.{
            atTag("configure.ac", 39, "*)              XEXT_SOREV=6:4:0"),
            atTag("src/Makefile.am", 10, "libXext_la_LDFLAGS = -version-number $(XEXT_SOREV) -no-undefined"),
        })},
    },
    .{
        .name = "libXcursor",
        .version = "1.2.3",
        .pins = &.{"libxcursor"},
        .libraries = &.{library("Xcursor", "libXcursor.so.1", &.{
            atTag("src/Makefile.am", 20, "libXcursor_la_LDFLAGS = -version-number 1:0:2 -no-undefined"),
        })},
    },
    .{
        .name = "libXi",
        .version = "1.8.4",
        .pins = &.{"libxi"},
        .libraries = &.{library("Xi", "libXi.so.6", &.{
            atTag("src/Makefile.am", 78, "libXi_la_LDFLAGS = -version-number 6:1:0 -no-undefined"),
        })},
    },
    .{
        .name = "libXfixes",
        .version = "6.0.2",
        .pins = &.{"libxfixes"},
        .libraries = &.{library("Xfixes", "libXfixes.so.3", &.{
            atTag("src/Makefile.am", 16, "libXfixes_la_LDFLAGS = -version-number 3:1:0 -no-undefined"),
        })},
    },
    .{
        .name = "libXrandr",
        .version = "1.5.5",
        .pins = &.{"libxrandr"},
        .libraries = &.{library("Xrandr", "libXrandr.so.2", &.{
            atTag("src/Makefile.am", 25, "libXrandr_la_LDFLAGS = -version-number 2:2:0 -no-undefined"),
        })},
    },
    .{
        .name = "libXrender",
        .version = "0.9.13",
        .pins = &.{"libxrender"},
    },
    .{
        .name = "libXScrnSaver",
        .version = "1.2.5",
        .pins = &.{"libxscrnsaver"},
        .libraries = &.{library("Xss", "libXss.so.1", &.{
            atTag("src/Makefile.am", 15, "libXss_la_LDFLAGS = -version-info 1:0:0 -no-undefined"),
        })},
    },
    .{
        .name = "libXtst",
        .version = "1.2.6",
        .pins = &.{"libxtst"},
        .libraries = &.{library("Xtst", "libXtst.so.6", &.{
            atTag("src/Makefile.am", 17, "libXtst_la_LDFLAGS = -version-number 6:1:0 -no-undefined"),
        })},
    },
    .{
        .name = "Wayland",
        .version = "1.26.0",
        .pins = &.{ "wayland_src", "wayland_cursor", "wayland_egl", "wayland_protocol" },
        .libraries = &.{
            library("wayland-client", "libwayland-client.so.0", &.{
                quote("src/meson.build", 235, "version: '.'.join(['0', wayland_version[1], wayland_version[2]]),"),
            }),
            library("wayland-cursor", "libwayland-cursor.so.0", &.{
                quote("cursor/meson.build", 24, "version: '.'.join(['0', wayland_version[1], wayland_version[2]]),"),
            }),
            library("wayland-egl", "libwayland-egl.so.1", &.{
                quote("egl/meson.build", 8, "version: meson.project_version(),"),
                atTag("meson.build", 3, "version: '1.26.0',"),
            }),
        },
    },
    .{
        .name = "libxkbcommon",
        .version = dotted(xkbcommon_version),
        .pins = &.{"libxkbcommon"},
        .libraries = &.{library("xkbcommon", "libxkbcommon.so.0", &.{
            quote("meson.build", 23, "['0', xkbcommon_project_version[1], xkbcommon_project_version[2]]"),
        })},
    },
    .{
        .name = "libdecor",
        .version = dotted(libdecor_version),
        .pins = &.{"libdecor"},
        .libraries = &.{library("decor-0", "libdecor-0.so.0", &.{
            quote("meson.build", 21, "libdecor_soversion = 0"),
        })},
    },
    .{
        .name = "Mesa",
        .version = "26.3.2",
        .pins = &.{ "mesa_gbm", "mesa_gl" },
        .libraries = &.{library("gbm", "libgbm.so.1", &.{
            atTag("src/gbm/meson.build", 33, "version : '1.0.0',"),
        })},
    },
    .{
        .name = "libdrm",
        .version = "2.4.134",
        .pins = &.{ "libdrm_drm", "libdrm_xf86drm", "libdrm_xf86drmmode" },
        .libraries = &.{library("drm", "libdrm.so.2", &.{
            atTag("meson.build", 271, "libdrm_kw = { 'version' : '2.@0@.0'.format(patch_ver) }"),
        })},
    },
    .{
        .name = "alsa-lib",
        .version = "1.2.16.1",
        .pins = &.{"alsa_lib"},
        .libraries = &.{library("asound", "libasound.so.2", &.{
            quote("configure.ac", 17, "eval LIBTOOL_VERSION_INFO=\"2:0:0\""),
        })},
        .numbers = &.{numbered("acinclude.m4", 20, "  *)     SND_LIB_EXTRAVER={d} ;;", alsa_extraver)},
    },
    .{
        .name = "PipeWire",
        .version = "1.6.12",
        .pins = &.{ "pipewire_src", "pipewire_spa" },
        .libraries = &.{library("pipewire-0.3", "libpipewire-0.3.so.0", &.{
            atTag("meson.build", 25, "soversion = 0"),
        })},
    },
    .{
        .name = "PulseAudio",
        .version = "17.0",
        .pins = &.{ "pulseaudio", "pulseaudio_meson" },
        // The major is the first number less the third.
        .libraries = &.{library("pulse", "libpulse.so.0", &.{
            quote("meson.build", 30, "libpulse_version_info = [24, 3, 24]"),
        })},
        .numbers = &.{
            numbered("meson.build", 25, "pa_api_version = {d}", pulseaudio_api_version),
            numbered("meson.build", 26, "pa_protocol_version = {d}", pulseaudio_protocol_version),
        },
    },
    .{
        .name = "JACK2",
        .version = "1.9.22",
        .pins = &.{"jack2"},
        .libraries = &.{library("jack", "libjack.so.0", &.{
            quote("wscript", 15, "JACK_API_VERSION = '0.1.0'"),
            quote("common/wscript", 230, "clientlib.vnum = bld.env['JACK_API_VERSION']"),
        })},
    },
    .{
        .name = "sndio",
        .version = "1.10.0",
        .pins = &.{"sndio"},
        .libraries = &.{library("sndio", "libsndio.so.7", &.{
            quote("libsndio/Makefile.in", 49, "MAJ = 7"),
            quote("configure", 75, "so_ldflags=\"-Wl,-soname=libsndio.so.\\${MAJ}\""),
        })},
    },
    .{
        .name = "D-Bus",
        .version = "1.16.6",
        .pins = &.{"dbus"},
    },
    .{
        .name = "IBus",
        .version = "1.5.35",
        .pins = &.{"ibus"},
    },
    .{
        .name = "FriBidi",
        .version = "1.0.18",
        .pins = &.{"fribidi"},
        .libraries = &.{library("fribidi", "libfribidi.so.0", &.{
            quote("meson.build", 18, "soversion = 0"),
        })},
        .numbers = &.{numbered("meson.build", 16, "interface_version = {d}", fribidi_interface_version)},
    },
    .{
        .name = "libthai",
        .version = "0.1.30",
        .pins = &.{"libthai"},
        // libtool: the major is the current interface less its age.
        .libraries = &.{library("thai", "libthai.so.0", &.{
            quote("configure.ac", 18, "LT_CURRENT=3"),
            quote("configure.ac", 20, "LT_AGE=3"),
        })},
    },
    .{
        .name = "libudev (systemd)",
        .version = "263",
        .pins = &.{"systemd"},
        .libraries = &.{library("udev", "libudev.so.1", &.{
            atTag("meson.build", 32, "libudev_version = '1.7.16'"),
        })},
    },
    .{
        .name = "libusb",
        .version = "1.0.30",
        .pins = &.{"libusb"},
        // libtool: the major is the current interface less its age.
        .libraries = &.{library("usb-1.0", "libusb-1.0.so.0", &.{
            atTag("configure.ac", 34, "lt_current=6"),
            atTag("configure.ac", 36, "lt_age=6"),
        })},
    },
};

/// The manifest of the pins, from the repository's root.
pub const manifest_path = "tools/linux-headers/build.zig.zon";

/// Whether `manifest`, the text of `manifest_path`, pins `pin` at an archive
/// named for `version`.
pub fn pinnedAt(manifest: []const u8, pin: []const u8, version: []const u8) bool {
    var lines = std.mem.splitScalar(u8, manifest, '\n');
    var inside = false;
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (std.mem.endsWith(u8, line, " = .{")) {
            inside = line.len == pin.len + 6 and line[0] == '.' and std.mem.startsWith(u8, line[1..], pin);
        }
        if (!inside or !std.mem.startsWith(u8, line, ".url = ")) continue;
        var at: usize = 0;
        while (std.mem.findPos(u8, line, at, version)) |start| : (at = start + 1) {
            // Not part of a longer version: 1.2.16 is not in 1.2.16.1, and
            // 6.12 is not in 1.6.12 or 16.12.
            const before = line[0..start];
            const after = line[start + version.len ..];
            const longer = std.ascii.isDigit(before[before.len - 1]) or
                (before[before.len - 1] == '.' and std.ascii.isDigit(before[before.len - 2])) or
                std.ascii.isDigit(after[0]) or (after[0] == '.' and std.ascii.isDigit(after[1]));
            if (!longer) return true;
        }
    }
    return false;
}

fn soname(comptime name: []const u8) Value {
    comptime {
        for (packages) |p| for (p.libraries) |l| {
            if (std.mem.eql(u8, l.name, name)) return .{ .string = "\"" ++ l.soname ++ "\"" };
        };
        @compileError("no package has the library " ++ name);
    }
}

// ---------------------------------------------------------------------------
// The table

const opened = "SDL opens the library by this name at run time, so the program loads without it.";

pub const groups = [_]Group{
    // Never set, or set for other platforms only.
    .{
        .keys = &.{
            "SDL_PLATFORM_PRIVATE", "SDL_AUDIO_DRIVER_PRIVATE", "SDL_JOYSTICK_PRIVATE",
            "SDL_HAPTIC_PRIVATE",   "SDL_PROCESS_PRIVATE",      "SDL_SENSOR_PRIVATE",
            "SDL_LOADSO_PRIVATE",   "SDL_THREAD_PRIVATE",       "SDL_TIME_PRIVATE",
            "SDL_TIMER_PRIVATE",    "SDL_VIDEO_DRIVER_PRIVATE", "SDL_VIDEO_RENDER_PRIVATE",
            "SDL_GPU_PRIVATE",      "SDL_POWER_PRIVATE",        "SDL_FILESYSTEM_PRIVATE",
            "SDL_STORAGE_PRIVATE",  "SDL_FSOPS_PRIVATE",        "SDL_CAMERA_DRIVER_PRIVATE",
        },
        .value = .off,
        .how = .never,
        .why = "For platforms whose sources are not public.",
    },
    .{
        .keys = &.{ "SDL_VIDEO_STATIC_ANGLE", "SDL_GPU_D3D11", "SDL_POWER_HARDWIRED", "SDL_DISABLE_WINDOWS_IME", "SDL_GDK_TEXTINPUT" },
        .value = .off,
        .how = .never,
        .why = "Left to configurations written by hand for other platforms.",
    },
    .{
        .keys = &.{
            "HAVE__STRREV",                     "HAVE__ULTOA",                       "HAVE__UI64TOA",
            "HAVE__COPYSIGN",                   "HAVE__FSEEKI64",                    "HAVE_DDRAW_H",
            "HAVE_DSOUND_H",                    "HAVE_DINPUT_H",                     "HAVE_XINPUT_H",
            "HAVE_WINDOWS_GAMING_INPUT_H",      "HAVE_GAMEINPUT_H",                  "HAVE_DXGI_H",
            "HAVE_DXGI1_5_H",                   "HAVE_DXGI1_6_H",                    "HAVE_MMDEVICEAPI_H",
            "HAVE_TPCSHRD_H",                   "HAVE_ROAPI_H",                      "HAVE_SHELLSCALINGAPI_H",
            "SDL_AUDIO_DRIVER_DSOUND",          "SDL_AUDIO_DRIVER_WASAPI",           "SDL_JOYSTICK_DINPUT",
            "SDL_JOYSTICK_GAMEINPUT",           "SDL_JOYSTICK_RAWINPUT",             "SDL_JOYSTICK_WGI",
            "SDL_JOYSTICK_XINPUT",              "SDL_HAPTIC_DINPUT",                 "SDL_PROCESS_WINDOWS",
            "SDL_SENSOR_WINDOWS",               "SDL_LOADSO_WINDOWS",                "SDL_THREAD_GENERIC_COND_SUFFIX",
            "SDL_THREAD_GENERIC_RWLOCK_SUFFIX", "SDL_THREAD_WINDOWS",                "SDL_TIME_WINDOWS",
            "SDL_TIMER_WINDOWS",                "SDL_VIDEO_DRIVER_WINDOWS",          "SDL_VIDEO_RENDER_D3D",
            "SDL_VIDEO_RENDER_D3D11",           "SDL_VIDEO_RENDER_D3D12",            "SDL_VIDEO_OPENGL_WGL",
            "SDL_GPU_D3D12",                    "SDL_POWER_WINDOWS",                 "SDL_FILESYSTEM_WINDOWS",
            "SDL_FSOPS_WINDOWS",                "SDL_CAMERA_DRIVER_MEDIAFOUNDATION",
        },
        .value = .off,
        .how = .other_platform,
        .why = "Windows only.",
    },
    .{
        .keys = &.{
            "SDL_AUDIO_DRIVER_COREAUDIO", "SDL_JOYSTICK_IOKIT",     "SDL_JOYSTICK_MFI",            "SDL_HAPTIC_IOKIT",
            "SDL_SENSOR_COREMOTION",      "SDL_VIDEO_DRIVER_COCOA", "SDL_VIDEO_DRIVER_UIKIT",      "SDL_VIDEO_RENDER_METAL",
            "SDL_VIDEO_OPENGL_CGL",       "SDL_VIDEO_METAL",        "SDL_GPU_METAL",               "SDL_POWER_MACOSX",
            "SDL_POWER_UIKIT",            "SDL_FILESYSTEM_COCOA",   "SDL_CAMERA_DRIVER_COREMEDIA", "SDL_IPHONE_KEYBOARD",
            "SDL_IPHONE_LAUNCHSCREEN",
        },
        .value = .off,
        .how = .other_platform,
        .why = "Apple platforms only.",
    },
    .{
        .keys = &.{
            "SDL_AUDIO_DRIVER_OPENSLES", "SDL_AUDIO_DRIVER_AAUDIO", "SDL_JOYSTICK_ANDROID",
            "SDL_HAPTIC_ANDROID",        "SDL_SENSOR_ANDROID",      "SDL_VIDEO_DRIVER_ANDROID",
            "SDL_POWER_ANDROID",         "SDL_FILESYSTEM_ANDROID",  "SDL_CAMERA_DRIVER_ANDROID",
        },
        .value = .off,
        .how = .other_platform,
        .why = "Android only.",
    },
    .{
        .keys = &.{
            "SDL_AUDIO_DRIVER_EMSCRIPTEN",  "SDL_JOYSTICK_EMSCRIPTEN",               "SDL_SENSOR_EMSCRIPTEN",
            "SDL_VIDEO_DRIVER_EMSCRIPTEN",  "SDL_POWER_EMSCRIPTEN",                  "SDL_FILESYSTEM_EMSCRIPTEN",
            "SDL_CAMERA_DRIVER_EMSCRIPTEN", "SDL_EMSCRIPTEN_PERSISTENT_PATH_STRING",
        },
        .value = .off,
        .how = .other_platform,
        .why = "Emscripten only.",
    },
    .{
        .keys = &.{
            "SDL_AUDIO_DRIVER_HAIKU", "SDL_JOYSTICK_HAIKU", "SDL_TIMER_HAIKU",
            "SDL_VIDEO_DRIVER_HAIKU", "SDL_POWER_HAIKU",    "SDL_FILESYSTEM_HAIKU",
        },
        .value = .off,
        .how = .other_platform,
        .why = "Haiku only.",
    },
    .{
        .keys = &.{
            "SDL_AUDIO_DRIVER_VITA", "SDL_JOYSTICK_VITA",      "SDL_SENSOR_VITA",        "SDL_THREAD_VITA",
            "SDL_TIME_VITA",         "SDL_TIMER_VITA",         "SDL_VIDEO_DRIVER_VITA",  "SDL_VIDEO_RENDER_VITA_GXM",
            "SDL_POWER_VITA",        "SDL_FILESYSTEM_VITA",    "SDL_CAMERA_DRIVER_VITA", "SDL_VIDEO_VITA_PIB",
            "SDL_VIDEO_VITA_PVR",    "SDL_VIDEO_VITA_PVR_OGL",
        },
        .value = .off,
        .how = .other_platform,
        .why = "PlayStation Vita only.",
    },
    .{
        .keys = &.{
            "SDL_AUDIO_DRIVER_PSP", "SDL_JOYSTICK_PSP", "SDL_THREAD_PSP",
            "SDL_TIME_PSP",         "SDL_TIMER_PSP",    "SDL_VIDEO_DRIVER_PSP",
            "SDL_VIDEO_RENDER_PSP", "SDL_POWER_PSP",    "SDL_FILESYSTEM_PSP",
        },
        .value = .off,
        .how = .other_platform,
        .why = "PlayStation Portable only.",
    },
    .{
        .keys = &.{
            "SDL_AUDIO_DRIVER_PS2", "SDL_JOYSTICK_PS2",     "SDL_THREAD_PS2",       "SDL_TIME_PS2",
            "SDL_TIMER_PS2",        "SDL_VIDEO_DRIVER_PS2", "SDL_VIDEO_RENDER_PS2", "SDL_FILESYSTEM_PS2",
        },
        .value = .off,
        .how = .other_platform,
        .why = "PlayStation 2 only.",
    },
    .{
        .keys = &.{
            "SDL_AUDIO_DRIVER_N3DS", "SDL_JOYSTICK_N3DS", "SDL_SENSOR_N3DS",
            "SDL_THREAD_N3DS",       "SDL_TIME_N3DS",     "SDL_TIMER_N3DS",
            "SDL_VIDEO_DRIVER_N3DS", "SDL_POWER_N3DS",    "SDL_FILESYSTEM_N3DS",
        },
        .value = .off,
        .how = .other_platform,
        .why = "Nintendo 3DS only.",
    },
    .{
        .keys = &.{ "SDL_AUDIO_DRIVER_NGAGE", "SDL_TIME_NGAGE", "SDL_VIDEO_DRIVER_NGAGE", "SDL_VIDEO_RENDER_NGAGE" },
        .value = .off,
        .how = .other_platform,
        .why = "Nokia N-Gage only.",
    },
    .{
        .keys = &.{ "SDL_VIDEO_DRIVER_RISCOS", "SDL_FILESYSTEM_RISCOS" },
        .value = .off,
        .how = .other_platform,
        .why = "RISC OS only.",
    },
    .{
        .keys = &.{ "SDL_AUDIO_DRIVER_QNX", "SDL_VIDEO_DRIVER_QNX", "USE_POSIX_SPAWN" },
        .value = .off,
        .how = .other_platform,
        .why = "QNX only.",
    },
    .{
        .keys = &.{ "SDL_AUDIO_DRIVER_NETBSD", "SDL_INPUT_FBSDKBIO", "SDL_INPUT_WSCONS", "SDL_HAVE_MACHINE_JOYSTICK_H", "SDL_JOYSTICK_USBHID" },
        .value = .off,
        .how = .other_platform,
        .why = "BSD systems only.",
    },
    .{
        .keys = &.{ "SDL_VIDEO_DRIVER_VIVANTE", "SDL_VIDEO_DRIVER_VIVANTE_VDK" },
        .value = .off,
        .how = .other_platform,
        .why = "32-bit Arm i.MX boards only.",
    },
    .{
        .keys = &.{"SDL_ALTIVEC_BLITTERS"},
        .value = .off,
        .how = .other_platform,
        .why = "PowerPC only.",
    },

    // The compiler.
    .{
        .keys = &.{"HAVE_GCC_ATOMICS"},
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_GCC_ATOMICS"} },
        .why = "Clang has the __atomic and __sync builtins.",
    },
    .{
        .keys = &.{"HAVE_GCC_SYNC_LOCK_TEST_AND_SET"},
        .value = .off,
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_GCC_ATOMICS"} },
        .why = "Checked only when HAVE_GCC_ATOMICS is off.",
    },
    .{
        .keys = &.{"SDL_DISABLE_MMX"},
        .when = .not_x86,
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_MMX"} },
        .why = x86_why,
    },
    .{
        .keys = &.{"SDL_DISABLE_SSE"},
        .when = .not_x86,
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_SSE"} },
        .why = x86_why,
    },
    .{
        .keys = &.{"SDL_DISABLE_SSE2"},
        .when = .not_x86,
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_SSE2"} },
        .why = x86_why,
    },
    .{
        .keys = &.{"SDL_DISABLE_SSE3"},
        .when = .not_x86,
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_SSE3"} },
        .why = x86_why,
    },
    .{
        .keys = &.{"SDL_DISABLE_SSE4_1"},
        .when = .not_x86,
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_SSE4_1"} },
        .why = x86_why,
    },
    .{
        .keys = &.{"SDL_DISABLE_SSE4_2"},
        .when = .not_x86,
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_SSE4_2"} },
        .why = x86_why,
    },
    .{
        .keys = &.{"SDL_DISABLE_AVX"},
        .when = .not_x86,
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_AVX"} },
        .why = x86_why,
    },
    .{
        .keys = &.{"SDL_DISABLE_AVX2"},
        .when = .not_x86,
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_AVX2"} },
        .why = x86_why,
    },
    .{
        .keys = &.{"SDL_DISABLE_AVX512F"},
        .when = .not_x86,
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_AVX512F"} },
        .why = x86_why,
    },
    .{
        .keys = &.{"SDL_DISABLE_NEON"},
        .when = .not_arm,
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_ARMNEON"} },
        .why = "Clang has the intrinsics on Arm, the only CPUs SDL checks.",
    },
    .{
        .keys = &.{ "SDL_DISABLE_LSX", "SDL_DISABLE_LASX" },
        .how = .platform,
        .why = "LoongArch only, and this build has no LoongArch target.",
    },
    .{
        .keys = &.{"SDL_DISABLE_DLOPEN_NOTES"},
        .value = .off,
        .how = .{ .probe = &.{"COMPILER_SUPPORTS_ELFNOTES"} },
        .why = "Clang writes the ELF note, which tells packagers what SDL opens at run time.",
    },

    // The C library.
    .{
        .keys = &.{"HAVE_LIBC"},
        .how = .platform,
        .why = "SDL is built on the C library.",
    },
    .{
        .keys = &.{"SDL_STORAGE_STEAM"},
        .how = .platform,
        .why = "SDL opens Steam's library at run time, when a program asks for its cloud storage.",
    },
    .{
        .keys = &.{"SDL_DISABLE_ALLOCA"},
        .value = .off,
        .how = .platform,
        .why = "Only MSVC changes the 0 SDL sets.",
    },
    .{
        .keys = &.{"HAVE_ALLOCA_H"},
        .how = .{ .probe = &.{} },
        .why = everywhere,
    },
    .{
        .keys = &.{
            "HAVE_FLOAT_H",     "HAVE_STDARG_H", "HAVE_STDDEF_H", "HAVE_STDINT_H",  "HAVE_ICONV_H",
            "HAVE_INTTYPES_H",  "HAVE_LIMITS_H", "HAVE_MALLOC_H", "HAVE_MATH_H",    "HAVE_MEMORY_H",
            "HAVE_SIGNAL_H",    "HAVE_STDIO_H",  "HAVE_STDLIB_H", "HAVE_STRINGS_H", "HAVE_STRING_H",
            "HAVE_SYS_TYPES_H", "HAVE_WCHAR_H",
        },
        .how = .{ .probe = &.{} },
        .why = everywhere,
    },
    .{
        .keys = &.{
            "HAVE_MALLOC",    "HAVE_GETENV",   "HAVE_SETENV",  "HAVE_PUTENV",  "HAVE_UNSETENV", "HAVE_ABS",
            "HAVE_BCOPY",     "HAVE_MEMSET",   "HAVE_MEMCPY",  "HAVE_MEMMOVE", "HAVE_MEMCMP",   "HAVE_WCSLEN",
            "HAVE_WCSNLEN",   "HAVE_WCSSTR",   "HAVE_WCSCMP",  "HAVE_WCSNCMP", "HAVE_WCSTOL",   "HAVE_STRLEN",
            "HAVE_STRNLEN",   "HAVE_STRPBRK",  "HAVE_INDEX",   "HAVE_RINDEX",  "HAVE_STRCHR",   "HAVE_STRRCHR",
            "HAVE_STRSTR",    "HAVE_STRTOK_R", "HAVE_STRTOL",  "HAVE_STRTOUL", "HAVE_STRTOLL",  "HAVE_STRTOULL",
            "HAVE_STRTOD",    "HAVE_ATOI",     "HAVE_ATOF",    "HAVE_STRCMP",  "HAVE_STRNCMP",  "HAVE_VSSCANF",
            "HAVE_VSNPRINTF", "HAVE_ACOS",     "HAVE_ACOSF",   "HAVE_ASIN",    "HAVE_ASINF",    "HAVE_ATAN",
            "HAVE_ATANF",     "HAVE_ATAN2",    "HAVE_ATAN2F",  "HAVE_CEIL",    "HAVE_CEILF",    "HAVE_COPYSIGN",
            "HAVE_COPYSIGNF", "HAVE_COS",      "HAVE_COSF",    "HAVE_EXP",     "HAVE_EXPF",     "HAVE_FABS",
            "HAVE_FABSF",     "HAVE_FLOOR",    "HAVE_FLOORF",  "HAVE_FMOD",    "HAVE_FMODF",    "HAVE_ISINF",
            "HAVE_ISNAN",     "HAVE_LOG",      "HAVE_LOGF",    "HAVE_LOG10",   "HAVE_LOG10F",   "HAVE_LROUND",
            "HAVE_LROUNDF",   "HAVE_MODF",     "HAVE_MODFF",   "HAVE_POW",     "HAVE_POWF",     "HAVE_ROUND",
            "HAVE_ROUNDF",    "HAVE_SCALBN",   "HAVE_SCALBNF", "HAVE_SIN",     "HAVE_SINF",     "HAVE_SQRT",
            "HAVE_SQRTF",     "HAVE_TAN",      "HAVE_TANF",    "HAVE_TRUNC",   "HAVE_TRUNCF",   "HAVE_FSEEKO",
            "HAVE__EXIT",
        },
        .how = .{ .probe = &.{} },
        .why = everywhere,
    },
    .{
        .keys = &.{ "HAVE_ISINFF", "HAVE_ISNANF", "HAVE_FOPEN64", "HAVE_FSEEKO64" },
        .when = .gnu,
        .how = .{ .probe = &.{} },
        .why = "musl has no isinff or isnanf, and declares the other two only with _LARGEFILE64_SOURCE, which SDL does not define.",
    },
    .{
        .keys = &.{"HAVE_ISINF_FLOAT_MACRO"},
        .how = .{ .probe = &.{"LIBC_ISINF_HANDLES_FLOAT"} },
        .why = float_macro,
    },
    .{
        .keys = &.{"HAVE_ISNAN_FLOAT_MACRO"},
        .how = .{ .probe = &.{"LIBC_ISNAN_HANDLES_FLOAT"} },
        .why = float_macro,
    },
    .{
        .keys = &.{ "HAVE_STRLCPY", "HAVE_STRLCAT" },
        .when = .{ .glibc_or_musl = 38 },
        .how = .{ .probe = &.{} },
        .why = "In musl, and in glibc from 2.38.",
    },
    .{
        .keys = &.{ "HAVE_WCSLCPY", "HAVE_WCSLCAT" },
        .when = .{ .glibc = 38 },
        .how = .{ .probe = &.{} },
        .why = "In glibc from 2.38, not in musl.",
    },
    .{
        .keys = &.{ "HAVE_STRNSTR", "HAVE_ITOA", "HAVE__LTOA", "HAVE__I64TOA" },
        .value = .off,
        .how = .{ .probe = &.{} },
        .why = nowhere,
    },
    .{
        .keys = &.{
            "HAVE_FDATASYNC",                 "HAVE_GETHOSTNAME",        "HAVE_POSIX_FALLOCATE", "HAVE_SIGACTION",   "HAVE_SIGTIMEDWAIT",
            "HAVE_SA_SIGACTION",              "HAVE_ST_MTIM",            "HAVE_SETJMP",          "HAVE_NANOSLEEP",   "HAVE_GMTIME_R",
            "HAVE_LOCALTIME_R",               "HAVE_NL_LANGINFO",        "HAVE_SYSCONF",         "HAVE_GETPAGESIZE", "HAVE_GETAUXVAL",
            "HAVE_PPOLL",                     "HAVE_GETRESUID",          "HAVE_GETRESGID",       "HAVE_O_CLOEXEC",   "HAVE_INOTIFY_INIT1",
            "HAVE_PTHREAD_CONDATTR_SETCLOCK", "HAVE_PTHREAD_SETNAME_NP",
        },
        .how = .{ .probe = &.{} },
        .why = everywhere,
    },
    .{
        .keys = &.{ "HAVE_SYSCTLBYNAME", "HAVE_ELF_AUX_INFO", "HAVE_PTHREAD_NP_H" },
        .value = .off,
        .how = .{ .probe = &.{} },
        .why = "BSD systems have it, and no Linux libc does.",
    },
    .{
        .keys = &.{"HAVE_MEMFD_CREATE"},
        .when = .{ .glibc_or_musl = 27 },
        .how = .{ .probe = &.{} },
        .why = "In musl, and in glibc from 2.27.",
    },
    .{
        .keys = &.{"HAVE_POSIX_SPAWN_FILE_ACTIONS_ADDCHDIR"},
        .value = .off,
        .how = .departure,
        .why = "Zig's own glibc headers declare it, and those of the machine, which a native build reads, may not. SDL then uses the _np function, which does the same.",
    },
    .{
        .keys = &.{"HAVE_POSIX_SPAWN_FILE_ACTIONS_ADDCHDIR_NP"},
        .when = .{ .glibc_or_musl = 29 },
        .how = .{ .probe = &.{} },
        .why = "In musl, and in glibc from 2.29.",
    },
    .{
        .keys = &.{"HAVE_CLOCK_GETTIME"},
        .how = .{ .probe = &.{ "FOUND_CLOCK_GETTIME_LIBC", "FOUND_CLOCK_GETTIME_LIBRT" } },
        .why = everywhere,
    },
    .{
        .keys = &.{"HAVE_ICONV"},
        .how = .{ .probe = &.{"ICONV_IN_LIBC"} },
        .why = everywhere,
    },
    .{
        .keys = &.{"SDL_USE_LIBICONV"},
        .value = .off,
        .how = .{ .probe = &.{ "ICONV_IN_LIBC", "ICONV_IN_LIBICONV" } },
        .why = "The iconv of the C library is used.",
    },
    .{
        .keys = &.{"HAVE_INOTIFY"},
        .how = .{ .probe = &.{ "HAVE_SYS_INOTIFY_H", "HAVE_INOTIFY_INIT" } },
        .why = everywhere,
    },
    .{
        .keys = &.{ "HAVE_DLOPEN", "SDL_LOADSO_DLOPEN" },
        .how = .{ .probe = &.{ "HAVE_DLOPEN_IN_LIBC", "HAVE_DLOPEN_IN_LIBDL" } },
        .why = "Every Linux libc has dlopen. A static musl program links it too, though there it always fails.",
    },
    .{
        .keys = &.{"DYNAPI_NEEDS_DLOPEN"},
        .how = .platform,
        .why = "SDL opens another SDL library, when SDL3_DYNAMIC_API names one, with dlopen.",
    },
    .{
        .keys = &.{"SDL_LOADSO_DUMMY"},
        .value = .off,
        .how = .{ .probe = &.{ "HAVE_DLOPEN_IN_LIBC", "HAVE_DLOPEN_IN_LIBDL" } },
        .why = "Used only without dlopen.",
    },
    .{
        .keys = &.{"SDL_THREAD_PTHREAD"},
        .how = .{ .probe = &.{"HAVE_PTHREADS"} },
        .why = everywhere,
    },
    .{
        .keys = &.{"SDL_THREADS_DISABLED"},
        .value = .off,
        .how = .platform,
        .why = "SDL's CMake stops on Linux without threads.",
    },
    .{
        .keys = &.{"SDL_THREAD_PTHREAD_RECURSIVE_MUTEX"},
        .how = .{ .probe = &.{"HAVE_RECURSIVE_MUTEXES"} },
        .why = everywhere,
    },
    .{
        .keys = &.{"SDL_THREAD_PTHREAD_RECURSIVE_MUTEX_NP"},
        .value = .off,
        .how = .{ .probe = &.{"HAVE_RECURSIVE_MUTEXES"} },
        .why = "Checked only without the POSIX name.",
    },
    .{
        .keys = &.{"HAVE_PTHREAD_SET_NAME_NP"},
        .value = .off,
        .how = .{ .probe = &.{"HAVE_PTHREAD_NP_H"} },
        .why = "Checked only with pthread_np.h, which BSD systems have.",
    },
    .{
        .keys = &.{"HAVE_SEM_CLOCKWAIT"},
        .when = .{ .glibc = 30 },
        .how = .{ .probe = &.{"COMPILER_HAS_SEM_CLOCKWAIT"} },
        .why = "In glibc from 2.30, not in musl.",
    },
    .{
        .keys = &.{"HAVE_SEM_CLOCKWAIT_NP"},
        .value = .off,
        .how = .{ .probe = &.{"COMPILER_HAS_SEM_CLOCKWAIT_NP"} },
        .why = "BSD systems have it, and no Linux libc does.",
    },
    .{
        .keys = &.{"HAVE_SEM_TIMEDWAIT"},
        .when = .{ .musl_or_glibc_before = 30 },
        .how = .{ .probe = &.{"COMPILER_HAS_SEM_TIMEDWAIT"} },
        .why = "Checked only without sem_clockwait, which SDL prefers.",
    },
    .{
        .keys = &.{"SDL_PROCESS_POSIX"},
        .how = .{ .probe = &.{ "HAVE_POSIX_SPAWN", "LIBC_HAS_VFORK" } },
        .why = everywhere,
    },
    .{
        .keys = &.{"SDL_PROCESS_DUMMY"},
        .value = .off,
        .how = .{ .probe = &.{ "HAVE_POSIX_SPAWN", "LIBC_HAS_VFORK" } },
        .why = "Used only without posix_spawn.",
    },

    // The kernel's headers, which Zig ships with both libcs.
    .{
        .keys = &.{"HAVE_LINUX_INPUT_H"},
        .how = .{ .probe = &.{} },
        .why = kernel,
    },
    .{
        .keys = &.{ "SDL_INPUT_LINUXEV", "SDL_HAPTIC_LINUX", "SDL_JOYSTICK_LINUX" },
        .how = .{ .probe = &.{"HAVE_LINUX_INPUT_H"} },
        .why = kernel,
    },
    .{
        .keys = &.{"SDL_HAPTIC_DUMMY"},
        .value = .off,
        .how = .{ .probe = &.{"HAVE_LINUX_INPUT_H"} },
        .why = "Used only without another haptic driver.",
    },
    .{
        .keys = &.{"SDL_INPUT_LINUXKD"},
        .how = .{ .probe = &.{"HAVE_INPUT_KD"} },
        .why = kernel,
    },
    .{
        .keys = &.{"SDL_CAMERA_DRIVER_V4L2"},
        .how = .{ .probe = &.{"HAVE_LINUX_VIDEODEV2_H"} },
        .why = kernel,
    },

    // What Linux always gets.
    .{
        .keys = &.{ "SDL_TIME_UNIX", "SDL_TIMER_UNIX", "SDL_FILESYSTEM_UNIX", "SDL_FSOPS_POSIX", "SDL_POWER_LINUX" },
        .how = .platform,
        .why = "SDL's Linux code for it, which needs no library.",
    },
    .{
        .keys = &.{ "SDL_JOYSTICK_HIDAPI", "SDL_JOYSTICK_VIRTUAL" },
        .how = .platform,
        .why = "SDL's HIDAPI driver reads hidraw devices, and the virtual one is for the program's own devices.",
    },
    .{
        .keys = &.{ "SDL_AUDIO_DRIVER_DISK", "SDL_AUDIO_DRIVER_DUMMY", "SDL_VIDEO_DRIVER_DUMMY", "SDL_VIDEO_DRIVER_OFFSCREEN", "SDL_CAMERA_DRIVER_DUMMY" },
        .how = .platform,
        .why = "SDL's drivers without a device, on by default.",
    },
    .{
        .keys = &.{"SDL_SENSOR_DUMMY"},
        .how = .platform,
        .why = "SDL has no sensor driver for Linux; a gamepad's sensors come with the gamepad.",
    },
    .{
        .keys = &.{ "SDL_VIDEO_VULKAN", "SDL_VIDEO_RENDER_VULKAN", "SDL_GPU_VULKAN", "SDL_VIDEO_RENDER_GPU" },
        .how = .platform,
        .why = "SDL carries the Vulkan headers and opens the loader at run time.",
    },
    .{
        .keys = &.{
            "SDL_AUDIO_DISABLED",  "SDL_VIDEO_DISABLED",    "SDL_GPU_DISABLED",    "SDL_RENDER_DISABLED",
            "SDL_CAMERA_DISABLED", "SDL_JOYSTICK_DISABLED", "SDL_HAPTIC_DISABLED", "SDL_HIDAPI_DISABLED",
            "SDL_POWER_DISABLED",  "SDL_SENSOR_DISABLED",   "SDL_DIALOG_DISABLED",
        },
        .value = .off,
        .how = .platform,
        .why = "Every subsystem is built.",
    },
    .{
        .keys = &.{ "SDL_JOYSTICK_DUMMY", "SDL_FILESYSTEM_DUMMY", "SDL_FSOPS_DUMMY", "SDL_DIALOG_DUMMY", "SDL_TRAY_DUMMY" },
        .value = .off,
        .how = .platform,
        .why = "Used only where SDL has no other driver.",
    },
    .{
        .keys = &.{"SDL_DEFAULT_ASSERT_LEVEL_CONFIGURED"},
        .value = .off,
        .how = .platform,
        .why = "SDL_ASSERTIONS is auto by default: SDL_assert.h picks the level from the optimization mode.",
    },
    .{
        .keys = &.{"SDL_DEFAULT_ASSERT_LEVEL"},
        .value = .empty,
        .how = .platform,
        .why = "Read only with SDL_DEFAULT_ASSERT_LEVEL_CONFIGURED.",
    },

    // Left out: the reasons are at the top of build/linux.zig.
    .{
        .keys = &.{"SDL_AUDIO_DRIVER_OSS"},
        .value = .off,
        .how = .platform,
        .why = "The option SDL_OSS is off by default on Linux.",
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_OPENVR"},
        .value = .off,
        .how = .platform,
        .why = "The option SDL_OPENVR is off by default.",
    },
    .{
        .keys = &.{"HAVE_LIBURING_H"},
        .value = .off,
        .how = .departure,
        .why = "liburing cannot be pinned: its archives hold two paths that differ only in case. SDL uses its generic asynchronous I/O.",
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_RPI"},
        .value = .off,
        .how = .departure,
        .why = "Needs Broadcom's VideoCore libraries, from the board's vendor.",
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_ROCKCHIP"},
        .value = .off,
        .how = .departure,
        .why = "Needs Arm's Mali driver, from the board's vendor.",
    },

    // Desktop services.
    .{
        .keys = &.{ "HAVE_DBUS_DBUS_H", "HAVE_FCITX" },
        .how = .{ .package = &.{"D-Bus"} },
        .why = "The headers are in `third_party/`. SDL opens libdbus-1 at run time, and Fcitx needs only D-Bus.",
    },
    .{
        .keys = &.{"HAVE_IBUS_IBUS_H"},
        .how = .{ .package = &.{"IBus"} },
        .why = "The headers are in `third_party/`. SDL speaks to IBus over D-Bus.",
    },
    .{
        .keys = &.{"SDL_USE_IME"},
        .how = .{ .package = &.{ "D-Bus", "IBus" } },
        .why = "Either input method, IBus or Fcitx, turns it on.",
    },
    .{
        .keys = &.{"HAVE_LIBUDEV_H"},
        .how = .{ .probe = &.{"HAVE_LIBUDEV_HEADER"} },
        .why = "The header is in `third_party/`.",
    },
    .{
        .keys = &.{"SDL_UDEV_DYNAMIC"},
        .value = soname("udev"),
        .how = .{ .package = &.{"libudev (systemd)"} },
        .why = opened,
    },
    .{
        .keys = &.{"HAVE_LIBUSB"},
        .how = .{ .package = &.{"libusb"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_LIBUSB_DYNAMIC"},
        .value = soname("usb-1.0"),
        .how = .{ .package = &.{"libusb"} },
        .why = opened,
    },
    .{
        .keys = &.{"HAVE_FRIBIDI_H"},
        .how = .{ .package = &.{"FriBidi"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_FRIBIDI_DYNAMIC"},
        .value = soname("fribidi"),
        .how = .{ .package = &.{"FriBidi"} },
        .why = opened,
    },
    .{
        .keys = &.{"HAVE_LIBTHAI_H"},
        .how = .{ .package = &.{"libthai"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_LIBTHAI_DYNAMIC"},
        .value = soname("thai"),
        .how = .{ .package = &.{"libthai"} },
        .why = opened,
    },

    // Audio, and PipeWire's camera.
    .{
        .keys = &.{"SDL_AUDIO_DRIVER_ALSA"},
        .how = .{ .package = &.{"alsa-lib"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_AUDIO_DRIVER_ALSA_DYNAMIC"},
        .value = soname("asound"),
        .how = .{ .package = &.{"alsa-lib"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_AUDIO_DRIVER_JACK"},
        .how = .{ .package = &.{"JACK2"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_AUDIO_DRIVER_JACK_DYNAMIC"},
        .value = soname("jack"),
        .how = .{ .package = &.{"JACK2"} },
        .why = opened,
    },
    .{
        .keys = &.{ "SDL_AUDIO_DRIVER_PIPEWIRE", "SDL_CAMERA_DRIVER_PIPEWIRE" },
        .how = .{ .package = &.{"PipeWire"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{ "SDL_AUDIO_DRIVER_PIPEWIRE_DYNAMIC", "SDL_CAMERA_DRIVER_PIPEWIRE_DYNAMIC" },
        .value = soname("pipewire-0.3"),
        .how = .{ .package = &.{"PipeWire"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_AUDIO_DRIVER_PULSEAUDIO"},
        .how = .{ .package = &.{"PulseAudio"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_AUDIO_DRIVER_PULSEAUDIO_DYNAMIC"},
        .value = soname("pulse"),
        .how = .{ .package = &.{"PulseAudio"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_AUDIO_DRIVER_SNDIO"},
        .how = .{ .package = &.{"sndio"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_AUDIO_DRIVER_SNDIO_DYNAMIC"},
        .value = soname("sndio"),
        .how = .{ .package = &.{"sndio"} },
        .why = opened,
    },

    // KMS/DRM.
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_KMSDRM"},
        .how = .{ .package = &.{ "libdrm", "Mesa" } },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_KMSDRM_DYNAMIC"},
        .value = soname("drm"),
        .how = .{ .package = &.{"libdrm"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_KMSDRM_DYNAMIC_GBM"},
        .value = soname("gbm"),
        .how = .{ .package = &.{"Mesa"} },
        .why = opened,
    },

    // Wayland.
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_WAYLAND"},
        .how = .{ .package = &.{ "Wayland", "libxkbcommon", "Mesa" } },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC"},
        .value = soname("wayland-client"),
        .how = .{ .package = &.{"Wayland"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_CURSOR"},
        .value = soname("wayland-cursor"),
        .how = .{ .package = &.{"Wayland"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_EGL"},
        .value = soname("wayland-egl"),
        .how = .{ .package = &.{"Wayland"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_XKBCOMMON"},
        .value = soname("xkbcommon"),
        .how = .{ .package = &.{"libxkbcommon"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_XKBCOMMON_VERSION_MAJOR"},
        .value = .{ .int = xkbcommon_floor[0] },
        .how = .{ .package = &.{"libxkbcommon"} },
        .why = the_floor,
    },
    .{
        .keys = &.{"SDL_XKBCOMMON_VERSION_MINOR"},
        .value = .{ .int = xkbcommon_floor[1] },
        .how = .{ .package = &.{"libxkbcommon"} },
        .why = the_floor,
    },
    .{
        .keys = &.{"SDL_XKBCOMMON_VERSION_PATCH"},
        .value = .{ .int = xkbcommon_floor[2] },
        .how = .{ .package = &.{"libxkbcommon"} },
        .why = the_floor,
    },
    .{
        .keys = &.{"HAVE_LIBDECOR_H"},
        .how = .{ .package = &.{"libdecor"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_WAYLAND_DYNAMIC_LIBDECOR"},
        .value = soname("decor-0"),
        .how = .{ .package = &.{"libdecor"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_LIBDECOR_VERSION_MAJOR"},
        .value = .{ .int = libdecor_version[0] },
        .how = .{ .package = &.{"libdecor"} },
        .why = the_version,
    },
    .{
        .keys = &.{"SDL_LIBDECOR_VERSION_MINOR"},
        .value = .{ .int = libdecor_version[1] },
        .how = .{ .package = &.{"libdecor"} },
        .why = the_version,
    },
    .{
        .keys = &.{"SDL_LIBDECOR_VERSION_PATCH"},
        .value = .{ .int = libdecor_version[2] },
        .how = .{ .package = &.{"libdecor"} },
        .why = the_version,
    },

    // X11.
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11"},
        .how = .{ .package = &.{ "libX11", "libXext" } },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_DYNAMIC"},
        .value = soname("X11"),
        .how = .{ .package = &.{"libX11"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_DYNAMIC_XEXT"},
        .value = soname("Xext"),
        .how = .{ .package = &.{"libXext"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_HAS_XKBLIB"},
        .how = .{ .probe = &.{} },
        .why = "libX11's own headers have it.",
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_SUPPORTS_GENERIC_EVENTS"},
        .how = .{ .probe = &.{"HAVE_XGENERICEVENT"} },
        .why = "libX11's own headers have it.",
    },
    .{
        .keys = &.{ "SDL_VIDEO_DRIVER_X11_XDBE", "SDL_VIDEO_DRIVER_X11_XSHAPE", "SDL_VIDEO_DRIVER_X11_XSYNC" },
        .how = .{ .package = &.{"libXext"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_XCURSOR"},
        .how = .{ .package = &.{"libXcursor"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_DYNAMIC_XCURSOR"},
        .value = soname("Xcursor"),
        .how = .{ .package = &.{"libXcursor"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_XINPUT2"},
        .how = .{ .package = &.{"libXi"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_DYNAMIC_XINPUT2"},
        .value = soname("Xi"),
        .how = .{ .package = &.{"libXi"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_MULTITOUCH"},
        .how = .{ .probe = &.{"HAVE_XINPUT2_MULTITOUCH"} },
        .why = xinput,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_SCROLLINFO"},
        .how = .{ .probe = &.{"HAVE_XINPUT2_SCROLLINFO"} },
        .why = xinput,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_GESTURE"},
        .how = .{ .probe = &.{"HAVE_XINPUT2_GESTURE"} },
        .why = xinput,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_XFIXES"},
        .how = .{ .package = &.{"libXfixes"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_DYNAMIC_XFIXES"},
        .value = soname("Xfixes"),
        .how = .{ .package = &.{"libXfixes"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_XRANDR"},
        .how = .{ .package = &.{"libXrandr"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_DYNAMIC_XRANDR"},
        .value = soname("Xrandr"),
        .how = .{ .package = &.{"libXrandr"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_XSCRNSAVER"},
        .how = .{ .package = &.{"libXScrnSaver"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_DYNAMIC_XSS"},
        .value = soname("Xss"),
        .how = .{ .package = &.{"libXScrnSaver"} },
        .why = opened,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_XTEST"},
        .how = .{ .package = &.{"libXtst"} },
        .why = in_third_party,
    },
    .{
        .keys = &.{"SDL_VIDEO_DRIVER_X11_DYNAMIC_XTEST"},
        .value = soname("Xtst"),
        .how = .{ .package = &.{"libXtst"} },
        .why = opened,
    },

    // OpenGL.
    .{
        .keys = &.{ "SDL_VIDEO_OPENGL", "SDL_VIDEO_RENDER_OGL" },
        .how = .{ .probe = &.{"HAVE_OPENGL"} },
        .why = opengl,
    },
    .{
        .keys = &.{"SDL_VIDEO_OPENGL_GLX"},
        .how = .{ .probe = &.{"HAVE_OPENGL_GLX"} },
        .why = opengl,
    },
    .{
        .keys = &.{"SDL_VIDEO_OPENGL_EGL"},
        .how = .{ .probe = &.{"HAVE_OPENGL_EGL"} },
        .why = khronos,
    },
    .{
        .keys = &.{"SDL_VIDEO_OPENGL_ES"},
        .how = .{ .probe = &.{"HAVE_OPENGLES_V1"} },
        .why = "SDL includes the header only without desktop OpenGL, and opens the library at run time.",
    },
    .{
        .keys = &.{ "SDL_VIDEO_OPENGL_ES2", "SDL_VIDEO_RENDER_OGL_ES2" },
        .how = .{ .probe = &.{"HAVE_OPENGLES_V2"} },
        .why = khronos,
    },
};

const everywhere = "Every Linux libc has it.";
const nowhere = "No Linux libc has it.";
const kernel = "Zig ships the kernel's headers with both libcs.";
const in_third_party = "The headers are in `third_party/`.";
const the_version = "The pinned version. SDL compares it with the features it uses.";
const the_floor = "The oldest version a program runs with, not the pinned one: SDL's Wayland driver requires at run time every function of the version it is told.";
const xinput = "libXi's header in `third_party/` has it.";
const khronos = "SDL carries the Khronos headers, and opens the library at run time.";
const opengl = "Mesa's headers are in `third_party/`. SDL opens the library at run time.";
const x86_why = "Clang has the intrinsics on x86, the only CPUs SDL checks.";
const float_macro = "The macro of <math.h> takes a float on every Linux libc.";
