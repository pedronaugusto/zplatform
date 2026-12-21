# Upstream

What zplatform takes from upstream, at which revision, and how SDL behaves
where it surprises: the pin, the Linux headers' pins, and each SDL behaviour
the package works around or documents.

## Pin

| | |
|---|---|
| Project | SDL (libsdl-org/SDL), zlib licence |
| Tag | `release-3.4.22` |
| Commit | `4efb4a0d95e8187a77f2574d197e6843e483c5bf` |
| Pinned in | `build.zig.zon`, dependency `sdl` (hash-checked by Zig) |
| Checked | 2026-12-20 |
| Patches | none |

`build/sdl.zig` takes its source lists and its `SDL_build_config.h` values
from SDL's own CMake build. On 2026-12-20, SDL 3.4.22's CMake configure was
run with its defaults (and `SDL_HIDAPI_LIBUSB=OFF`) for aarch64-macos (Xcode
SDK), x86_64-windows-gnu and aarch64-windows-gnu (Zig 0.17.1's mingw-w64
headers). The `#define`s that `build/sdl.zig` generates for those targets are
identical to CMake's, and its translation units are the ones CMake compiles:
249 on macOS and 265 on Windows.

## Linux pins from GitLab path archives

The Linux upstreams hosted on GitLab are pinned at GitLab's archive of a
single path of their tag, `…/-/archive/<tag>/<project>-<tag>.tar.gz?path=<path>`,
one lazy pin per path (`build/linux.zig` explains why). Zig strips the
archive's top directory and hash-pins the unpacked contents, so the files keep
their upstream paths, and the pin stays exact even if GitLab's archive bytes
vary. All were checked on 2026-12-20. For the paths read, the archives are
identical to the release archives they replaced. The one exception is
`include/X11/Xcursor/Xcursor.h`, which only libXcursor's release archive
ships configured. The build configures it from `Xcursor.h.in`.

| Pin | Project, tag | Archive (`https://gitlab.freedesktop.org` unless shown) | Read from it |
|---|---|---|---|
| `mesa_gbm` | mesa, `mesa-26.3.2` | `/mesa/mesa/-/archive/mesa-26.3.2/mesa-mesa-26.3.2.tar.gz?path=src/gbm/main` | `gbm.h` |
| `mesa_gl` | mesa, `mesa-26.3.2` | `/mesa/mesa/-/archive/mesa-26.3.2/mesa-mesa-26.3.2.tar.gz?path=include/GL` | `*.h` |
| `libdrm_drm` | libdrm, `libdrm-2.4.134` | `/mesa/drm/-/archive/libdrm-2.4.134/drm-libdrm-2.4.134.tar.gz?path=include/drm` | include path |
| `libdrm_xf86drm` | libdrm, `libdrm-2.4.134` | `/mesa/drm/-/archive/libdrm-2.4.134/drm-libdrm-2.4.134.tar.gz?path=xf86drm.h` | `xf86drm.h` |
| `libdrm_xf86drmmode` | libdrm, `libdrm-2.4.134` | `/mesa/drm/-/archive/libdrm-2.4.134/drm-libdrm-2.4.134.tar.gz?path=xf86drmMode.h` | `xf86drmMode.h` |
| `wayland_src` | wayland, `1.26.0` | `/wayland/wayland/-/archive/1.26.0/wayland-1.26.0.tar.gz?path=src` | include path; `wayland-version.h.in`; `scanner.c`, `wayland-util.c` |
| `wayland_cursor` | wayland, `1.26.0` | `/wayland/wayland/-/archive/1.26.0/wayland-1.26.0.tar.gz?path=cursor` | include path |
| `wayland_egl` | wayland, `1.26.0` | `/wayland/wayland/-/archive/1.26.0/wayland-1.26.0.tar.gz?path=egl` | include path |
| `wayland_protocol` | wayland, `1.26.0` | `/wayland/wayland/-/archive/1.26.0/wayland-1.26.0.tar.gz?path=protocol` | `wayland.xml`; scanner include path |
| `pipewire_src` | PipeWire, `1.6.12` | `/pipewire/pipewire/-/archive/1.6.12/pipewire-1.6.12.tar.gz?path=src/pipewire` | `*.h`, `version.h.in` |
| `pipewire_spa` | PipeWire, `1.6.12` | `/pipewire/pipewire/-/archive/1.6.12/pipewire-1.6.12.tar.gz?path=spa/include` | include path |
| `pulseaudio` | PulseAudio, `v17.0` | `/pulseaudio/pulseaudio/-/archive/v17.0/pulseaudio-v17.0.tar.gz?path=src/pulse` | `*.h`, `version.h.in` |
| `dbus` | D-Bus, `dbus-1.16.6` | `/dbus/dbus/-/archive/dbus-1.16.6/dbus-dbus-1.16.6.tar.gz?path=dbus` | `*.h`, `dbus-arch-deps.h.in` |
| `libx11` | libX11, `libX11-1.8.14` | `/xorg/lib/libx11/-/archive/libX11-1.8.14/libx11-libX11-1.8.14.tar.gz?path=include` | include path; `X11/XlibConf.h.in` |
| `xorgproto` | xorgproto, `xorgproto-2026.1` | `/xorg/proto/xorgproto/-/archive/xorgproto-2026.1/xorgproto-xorgproto-2026.1.tar.gz?path=include` | include path |
| `libxext` | libXext, `libXext-1.3.7` | `/xorg/lib/libxext/-/archive/libXext-1.3.7/libxext-libXext-1.3.7.tar.gz?path=include` | include path |
| `libxrandr` | libXrandr, `libXrandr-1.5.5` | `/xorg/lib/libxrandr/-/archive/libXrandr-1.5.5/libxrandr-libXrandr-1.5.5.tar.gz?path=include` | include path |
| `libxrender` | libXrender, `libXrender-0.9.13` | `/xorg/lib/libxrender/-/archive/libXrender-0.9.13/libxrender-libXrender-0.9.13.tar.gz?path=include` | include path |
| `libxi` | libXi, `libXi-1.8.4` | `/xorg/lib/libxi/-/archive/libXi-1.8.4/libxi-libXi-1.8.4.tar.gz?path=include` | include path |
| `libxfixes` | libXfixes, `libXfixes-6.0.2` | `/xorg/lib/libxfixes/-/archive/libXfixes-6.0.2/libxfixes-libXfixes-6.0.2.tar.gz?path=include` | include path |
| `libxcursor` | libXcursor, `libXcursor-1.2.3` | `/xorg/lib/libxcursor/-/archive/libXcursor-1.2.3/libxcursor-libXcursor-1.2.3.tar.gz?path=include` | include path; `X11/Xcursor/Xcursor.h.in` |
| `libxscrnsaver` | libXScrnSaver, `libXScrnSaver-1.2.5` | `/xorg/lib/libxscrnsaver/-/archive/libXScrnSaver-1.2.5/libxscrnsaver-libXScrnSaver-1.2.5.tar.gz?path=include` | include path |
| `libxtst` | libXtst, `libXtst-1.2.6` | `/xorg/lib/libxtst/-/archive/libXtst-1.2.6/libxtst-libXtst-1.2.6.tar.gz?path=include` | include path |
| `glib_glib` | GLib, `2.90.3` | `https://gitlab.gnome.org/GNOME/glib/-/archive/2.90.3/glib-2.90.3.tar.gz?path=glib` | include path; `glibconfig.h.in`, `gversionmacros.h.in`, `gunicode.h` |
| `glib_gobject` | GLib, `2.90.3` | `https://gitlab.gnome.org/GNOME/glib/-/archive/2.90.3/glib-2.90.3.tar.gz?path=gobject` | include path; `glib-enumtypes.h.template` |
| `glib_gio` | GLib, `2.90.3` | `https://gitlab.gnome.org/GNOME/glib/-/archive/2.90.3/glib-2.90.3.tar.gz?path=gio` | include path; `gioenumtypes.h.template`, `meson.build` and the headers it lists |
| `glib_gmodule` | GLib, `2.90.3` | `https://gitlab.gnome.org/GNOME/glib/-/archive/2.90.3/glib-2.90.3.tar.gz?path=gmodule/gmodule.h` | `gmodule.h` |
| `glib_tools` | GLib, `2.90.3` | `https://gitlab.gnome.org/GNOME/glib/-/archive/2.90.3/glib-2.90.3.tar.gz?path=tools/gen-visibility-macros.py` | `gen-visibility-macros.py` |

libdecor (`0.2.5`) is also on GitLab, but it stays at its 384 KB release
archive, because a path archive would save less than 1 MB. The upstreams
hosted elsewhere are pinned at their whole archives: systemd, IBus, FriBidi,
libxkbcommon, JACK2, alsa-lib, expat, libthai, libusb and sndio.

## Known upstream behaviour

- **Asking which display a window is on allocates, every time.**
  `SDL_GetDisplayForWindow` (`src/video/SDL_video.c:1779`) sets or clears
  the window property `sdl2-compat.window.preferred_fullscreen_display` on
  each call, for sdl2-compat's sake. `SDL_GetWindowSizeInPixels` and
  `SDL_GetWindowPixelDensity` reach it on drivers that do not report a pixel
  size themselves (offscreen, X11, KMSDRM, Android), so each call makes two
  allocations. A frame loop should take these values from
  `SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED` instead; a test pins the
  allocation so that an upstream fix shows.
- **SDL counts its allocations only when built to.**
  `src/stdlib/SDL_malloc.c:6369` leaves `SDL_TRACK_ALLOCATION_COUNT`
  commented out, and without it `SDL_GetNumAllocations` returns -1
  (`:6442-6449`). SDL's own doc for `SDL_SetMemoryFunctions` says replacing
  the functions after any allocation is unsafe, but a default build gives no
  way to know whether any has happened. zplatform's build defines it.
- **The GPU API cannot report a lost device.** `include/SDL3/SDL_gpu.h` has
  no event, return value or property for it. The Vulkan and D3D12 backends
  put `VK_ERROR_DEVICE_LOST` (`src/gpu/vulkan/SDL_gpu_vulkan.c:1262`) and
  `DXGI_ERROR_DEVICE_REMOVED` (`src/gpu/d3d12/SDL_gpu_d3d12.c:1272`) into
  the error string only. The 2D renderer, by contrast, sends
  `SDL_EVENT_RENDER_DEVICE_LOST`.
- **On macOS, a window that asks for no graphics API gets OpenGL, on every
  video driver.** `SDL_DefaultGraphicsBackends` (`src/video/SDL_video.c:287`)
  returns `SDL_WINDOW_OPENGL` whenever the video driver has a
  `GL_CreateContext`, and `SDL_CreateWindowWithProperties`
  (`src/video/SDL_video.c:2500`) applies it. The offscreen driver provides
  OpenGL ES through EGL (`src/video/offscreen/SDL_offscreenvideo.c:87`), and
  SDL's CMake turns `SDL_VIDEO_OPENGL_EGL` on for macOS. macOS ships no EGL,
  so `SDL_CreateWindow(title, w, h, 0)` on the offscreen driver fails with
  "Could not initialize OpenGL / GLES library" (`src/video/SDL_egl.c:425`).
  The documented way around it is
  `SDL_PROP_WINDOW_CREATE_EXTERNAL_GRAPHICS_CONTEXT_BOOLEAN = true`, which
  skips the default. `tests/smoke.c` uses it.
- **The Windows IoRing async I/O backend is never built.**
  `src/io/windows/SDL_asyncio_windows_ioring.c:29` compiles only under
  `HAVE_IORINGAPI_H`, and neither `CMakeLists.txt` nor
  `include/build_config/SDL_build_config.h.cmake` ever defines it. Windows
  builds therefore use the generic thread-pool async I/O
  (`src/io/generic/SDL_asyncio_generic.c`). zplatform follows CMake: the file
  is compiled, and it is empty.
- **`-fobjc-weak` for the MFi joystick is a no-op.** `CMakeLists.txt:2574`
  appends it to the sources in `${MFI_JOYSTICK_SOURCES}`, a variable that is
  never set. The MFi joystick (`src/joystick/apple/SDL_mfijoystick.m`) is
  compiled with `-fobjc-arc` only, as in CMake.
- **`CheckPTHREAD` has a Darwin branch that never runs.**
  `cmake/sdlchecks.cmake:973` tests `DARWIN`, which neither SDL nor CMake
  defines. On macOS the macro takes its default branch, `-D_REENTRANT`.
  zplatform defines `_REENTRANT` on macOS, matching what CMake actually does.
- **`SDL_GPU_D3D11` has no backend behind it.** The key is in
  `include/build_config/SDL_build_config.h.cmake:489`, and the hand-written
  `include/build_config/SDL_build_config_windows.h:288` defines it. But
  `src/gpu/` has only `d3d12`, `metal` and `vulkan`, and CMake never sets the
  key. zplatform leaves it off.
- **CMake compiles every renderer's files on every platform.** The glob
  `src/render/*/*.c` (`CMakeLists.txt`, general sources) includes the PS2,
  PSP, Vita and N-Gage renderers in macOS and Windows builds. Each one is
  wrapped in its `SDL_VIDEO_RENDER_*` key and compiles to an empty object.
  The same is true of `src/joystick/windows/SDL_windows_gaming_input.c` and
  the GameInput C++ files on a Windows toolchain without their headers.
  zplatform compiles the same files.
- **`SDL_HIDAPI_LIBUSB` depends on what is installed on the build machine.**
  It defaults on for macOS and Windows (`CMakeLists.txt`,
  `SDL_HIDAPI_LIBUSB_AVAILABLE`), and `find_package(LibUSB)` picks up
  whatever libusb the machine has. When it finds one, it writes that
  library's path into `SDL_LIBUSB_DYNAMIC`. zplatform builds without it:
  `libusb.h` is not in Apple's SDK or in mingw-w64.
- **liburing cannot be fetched on a case-insensitive file system.** Its tree
  holds `man/IO_URING_CHECK_VERSION.3` (a symlink) next to
  `man/io_uring_check_version.3`, in every tag up to `liburing-2.15`. Its
  GitHub releases carry no archive, and the `liburing-2.15.tar.gz` in its
  maintainer's snapshot directory (`brick.kernel.dk/snaps`) holds the same two
  paths. Zig's package fetch fails on macOS and Windows with
  `PathAlreadyExists`, and only a package's own `build.zig.zon` can exclude
  paths. zplatform's Linux build therefore leaves out SDL's io_uring async I/O
  (`src/io/io_uring/SDL_asyncio_liburing.c`, `HAVE_LIBURING_H`) and uses the
  generic one, which SDL also falls back to when the kernel refuses io_uring.
- **Two of the Linux upstreams publish release archives Zig cannot unpack.**
  alsa-lib publishes `.tar.bz2` only (`alsa-project.org/files/pub/lib`), and
  libusb `.tar.bz2` and `.7z` (its GitHub release assets). Zig's package
  fetch unpacks `.tar.gz`, `.tar.xz` and `.tar.zst`, so both are pinned at
  their GitHub tag archives, as are the three that publish no release archive:
  libxkbcommon, JACK2 and systemd.
- **FriBidi 1.0.18's release archive ships a stale generated header.**
  `lib/fribidi-unicode-version.h` in `fribidi-1.0.18.tar.xz` says Unicode
  14.0.0 and "generated by gen-unicode-version (GNU FriBidi 1.0.12)", while
  the archive's own `gen.tab/unidata` is Unicode 18.0.0, which is what
  FriBidi's meson build generates from it. zplatform leaves the shipped copy
  out and generates the header.
- **IBus 1.5.35's meson build has two unconditional references.**
  `tools/meson.build:11` lists `ibus_vapi` (and `:13-14` `config_vapi` and
  `dbus_vapi`), which only `bindings/vala/meson.build` defines (`:1`, `:10`,
  `:17`); `bindings/meson.build:1-3` includes that file only when
  `enable_vapi`, and `meson.build:450` includes `tools` always, so
  `-Dvapi=disabled` fails to configure. And the configure summary reads
  `pyoverridesdir` (`meson.build:488`), which is set only inside
  `if enable_pygobject` (`meson.build:240-247`), so configuring without
  pygobject fails too. Both are in the 1.5.35 tag's tree; the release archive
  (made by `make dist`) has no meson.build. zplatform does not run IBus's
  build: the archive ships `src/ibusversion.h` and `src/ibusenumtypes.h`, and
  the build uses those.
- **SDL's Linux build config records the build machine's libraries.** The
  `SDL_XKBCOMMON_VERSION_*` and `SDL_LIBDECOR_VERSION_*` keys come from the
  versions pkg-config finds (`cmake/sdlchecks.cmake:711-714`, `:728-731`). The
  `HAVE_STRLCPY`, `HAVE_STRLCAT`, `HAVE_WCSLCPY` and `HAVE_WCSLCAT` keys come
  from the build machine's glibc, and those functions arrived in glibc 2.38. A
  CMake build on Debian 13 therefore needs glibc 2.38 at run time. zplatform
  takes the versions from its pins and these keys from the target's glibc
  version (2.31 unless the target names one).
- **Vulkan's `vulkan.h` includes `<xcb/xcb.h>` in SDL's X11 build.**
  `src/video/SDL_vulkan_internal.h:47-48` defines `VK_USE_PLATFORM_XCB_KHR`
  whenever X11 is enabled, and `src/video/khronos/vulkan/vulkan.h:51-53` then
  includes `<xcb/xcb.h>`. SDL itself never calls xcb: the include in
  `src/video/x11/SDL_x11vulkan.c:31` is commented out. `vulkan_xcb.h` needs
  only `xcb_connection_t`, `xcb_window_t` and `xcb_visualid_t`, and zplatform
  provides those three types in place of libxcb's headers.
- **SDL carries its own copy of the core Wayland protocol.**
  `wayland-protocols/wayland.xml` is byte-identical to wayland 1.26.0's
  `protocol/wayland.xml`. CMake globs it with the others
  (`cmake/sdlchecks.cmake:686`), and the `wayland-client-protocol.h` it
  generates shadows the installed one (`:684`). zplatform generates the
  header and code from wayland's own file instead.
- **Other projects' headers fail SDL's `-Wdocumentation`.** For example,
  xorgproto's `include/X11/keysymdef.h:283` has `/*<U+0020 SPACE>*/`, which
  clang reads as a misplaced Doxygen comment. SDL's CMake adds every
  dependency's directory with `sdl_include_directories(PRIVATE SYSTEM ...)`,
  and on a distribution they are in `/usr/include` anyway, so the warnings
  never show. zplatform adds them as system include directories too.
- **OSS is off on Linux, and OpenVR links libEGL.** `CMakeLists.txt:208-212`
  turns `SDL_OSS` off by default on Linux, NetBSD and OpenBSD. CheckOpenVR
  links EGL directly (`cmake/sdlchecks.cmake:825`), unlike every other Linux
  backend, which SDL loads with `dlopen()`. zplatform builds neither: the
  first follows CMake's default, and the second would add a load-time
  dependency.

- **`SDL_vasprintf`'s doc never says to free its result.** `SDL_asprintf`'s
  doc says the string "should be passed to SDL_free when no longer needed"
  (`include/SDL3/SDL_stdinc.h:4250-4251`). `SDL_vasprintf`'s doc
  (`include/SDL3/SDL_stdinc.h:4265-4281`) leaves that out, but it allocates
  the same way (`src/stdlib/SDL_string.c:2434-2443`, `SDL_malloc`). The
  harvester reads docs, so `ci/ledger.zon` records `frees = false` for it.
  The binding never wraps it (`va_list`, BINDING.md).
- **`SDL_Vulkan_GetInstanceExtensions` can crash where its doc promises
  NULL.** The doc says it returns "NULL on failure"
  (`include/SDL3/SDL_vulkan.h:193-194`). But `src/video/SDL_video.c:6331-6334`
  calls `_this->Vulkan_GetInstanceExtensions` without checking that video is
  initialised or that the driver sets that pointer. Its siblings check
  `_this` (`:6302-6313`, `:6385-6411`). Several drivers never set the
  pointer, `dummy` among them (it is set only in `android`, `cocoa`,
  `kmsdrm`, `offscreen`, `openvr`, `uikit`, `vivante`, `wayland`, `windows`
  and `x11`). The call crashes before `SDL_Init(SDL_INIT_VIDEO)`, and on the
  dummy video driver.
- **"The thread that created the window" means the main thread.**
  `include/SDL3/SDL_gpu.h:4128`, `:4141`, `:4276`, `:4305` and `:4351` bind
  swapchain functions to the window's creating thread. Windows can only be
  created on the main thread (`include/SDL3/SDL_video.h:1183`). Five sibling
  window functions carry no `\threadsafety` at all (`SDL_ReleaseWindowFromGPUDevice`,
  `SDL_SetGPUSwapchainParameters`, `SDL_GetGPUSwapchainTextureFormat` and the
  two `SDL_WindowSupportsGPU*` queries, `include/SDL3/SDL_gpu.h:4100-4238`).
  The backends look up window data through `SDL_GetWindowProperties`, which
  is main-thread-only (`include/SDL3/SDL_video.h:1632`; for example
  `src/gpu/vulkan/SDL_gpu_vulkan.c:9799`). The ledger assigns these five
  `main`.
- **`SDL_BlitGPUTexture` and `SDL_GenerateMipmapsForGPUTexture` share an
  unlocked device-wide cache on D3D12 and Metal.** The header invites
  recording command buffers on several threads
  (`include/SDL3/SDL_gpu.h:52-55`). But `SDL_GPU_FetchBlitPipeline` reads and
  grows the device's blit-pipeline array with no lock
  (`src/gpu/SDL_gpu.c:333-414`, growth at `:403-414`), and the D3D12 and
  Metal blit and mipmap paths go through it. Two command buffers blitting on
  two threads race on it. The ledger assigns both functions `unsafe`.
- **`SDL_WaitForGPUIdle` is locked on Vulkan and D3D12, not on Metal.**
  Vulkan and D3D12 run the whole function under `submitLock`. Metal walks
  `renderer->submittedCommandBuffers` (`src/gpu/metal/SDL_gpu_metal.m:4177-4180`)
  before taking `submitLock` (`:4182`). A submit on another thread can
  reallocate that array at the same time (`:4106-4122`). The ledger assigns
  it `unsafe`.
- **`SDL_SetGPUAllowedFramesInFlight` does not always "stall and flush".**
  The doc says it stalls and flushes the command queue
  (`include/SDL3/SDL_gpu.h:4210-4211`). Vulkan writes the new value with no
  lock and waits only inside each claimed window's swapchain recreation
  (`src/gpu/vulkan/SDL_gpu_vulkan.c:10403-10422`). With no claimed window it
  flushes nothing.
- **`SDL_GDKSuspendGPU` and `SDL_GDKResumeGPU` use the device before their
  NULL check.** `src/gpu/d3d12/SDL_gpu_d3d12.c:9685` reads
  `device->driverData` before `:9687` checks `device`, and Resume does the
  same at `:9704`.
- **Most haptic functions take no lock.** `SDL_haptic.h` states no thread
  rule. In `src/haptic/SDL_haptic.c`, only `SDL_IsJoystickHaptic` holds the
  joystick lock throughout (`:303-322`). `SDL_OpenHapticFromJoystick` links
  the new haptic into the global `SDL_haptics` list after releasing that lock
  (`:385`, then `:400-404`). `SDL_OpenHaptic`, `SDL_CloseHaptic` and
  `SDL_GetHapticFromID` walk and relink that list with no lock at all. The
  backends' device lists are rewritten on the thread that pumps events. The
  ledger assigns enumeration, open and close `main`, and the effect
  functions `object`.
- **Sensors and touch are locked but untagged.** Every public function in
  `src/sensor/SDL_sensor.c` takes `SDL_sensor_lock`, and the four touch
  queries take `SDL_touch_lock` (`src/events/SDL_touch.c:41-42`). Neither
  header says so. The ledger assigns them `any`.
- **Two declarations exist only for documentation.** `SDL_CreateThread` and
  `SDL_CreateThreadWithProperties` are declared under
  `SDL_WIKI_DOCUMENTATION_SECTION` in `include/SDL3/SDL_thread.h`. They are
  macros over the `...Runtime` exports, and no export has either name. So
  the headers hold 1,271 `extern SDL_DECLSPEC` declarations for 1,269
  exported functions.
- **`SDL_RegisterEvents` can hand out a block that runs past
  `SDL_EVENT_LAST`.** `src/events/SDL_events.c:1998-2000` checks only the
  block's first type against the last user type, so a request for more
  types than remain returns a base whose block ends past `SDL_EVENT_LAST`
  (`0xFFFF`). The counter also grows on every call, refused or not, and is
  never reset, even by `SDL_Quit`. `events.registerEvents` returns null for
  a block that does not fit, and a test pins it.
- **Asking about an unknown touch device without video crashes.**
  `SDL_GetTouch` (`src/events/SDL_touch.c:129-141`) calls
  `SDL_GetVideoDevice()->ResetTouch` for an ID it does not know, with no
  NULL check, and `SDL_GetVideoDevice()` is NULL until video starts. The
  public functions that reach it are `SDL_GetTouchDeviceName`,
  `SDL_GetTouchDeviceType` and `SDL_GetTouchFingers`. zplatform's
  `TouchId` methods assert that video is running.
- **The Windows and GDK entry calls fail elsewhere rather than doing
  nothing.** `SDL_RegisterApp`, `SDL_UnregisterApp` and
  `SDL_GDKSuspendComplete` set "That operation is not supported" on every
  other platform (`src/core/SDL_core_unsupported.c:76-94`); their header
  docs do not say so. `SDL_RegisterApp` returns false; the other two
  return nothing, so only the error string changes.
- **A negative joystick index reads before SDL's arrays.**
  `SDL_GetJoystickAxis`, `SDL_GetJoystickAxisInitialState`,
  `SDL_GetJoystickBall`, `SDL_GetJoystickHat` and `SDL_GetJoystickButton`
  (`src/joystick/SDL_joystick.c:1759`, `:1782`, `:1808`, `:1831`, `:1861`)
  check only `index < count`, on a signed `int`. zplatform's wrappers
  assert the index is not negative, in every build, and a death test pins
  it.
- **A virtual joystick's trackballs never reach the joystick.**
  `VIRTUAL_JoystickOpen` (`src/joystick/virtual/SDL_virtualjoystick.c:578-580`)
  copies the description's axis, button and hat counts to the opened
  joystick but not `nballs`, so it reports no trackballs:
  `SDL_SetJoystickVirtualBall` succeeds, `SDL_GetJoystickBall` fails, and
  `SDL_SendJoystickBall` drops the motion. A test pins it, so that an
  upstream fix shows.
- **`SDL_AddGamepadMappingsFromIO` skips a line with no platform field.**
  It counts and adds only lines with `platform:` naming this platform
  (`src/joystick/SDL_gamepad.c`, the loop of `SDL_AddGamepadMappingsFromIO`),
  where `SDL_AddGamepadMapping` takes the same line without one; its header
  doc does not say so. It also counts only new mappings, not replaced ones.
  The wrapper's doc says both, and a test pins them.
- **The haptic mouse is a device index where an ID is wanted, and on macOS
  always there.** `SDL_OpenHapticFromMouse` (`src/haptic/SDL_haptic.c:289-300`)
  passes the backend's device index to `SDL_OpenHaptic`, which takes an
  instance ID; every backend's `SDL_SYS_HapticMouse` returns an index. On
  macOS that function also returns 0, not -1, when no haptic mouse exists
  (`src/haptic/darwin/SDL_syshaptic.c:582`), so `SDL_IsMouseHaptic` is
  always true there and the open fails with "Haptic device 0 not found".
  zplatform's doc comments say so, and a test pins the macOS answer.
- **No event reports a haptic device removed.** Each backend's removal
  path carries "!!! TODO: Send a haptic remove event?"
  (`src/haptic/darwin/SDL_syshaptic.c:317`, `linux/SDL_syshaptic.c:329`,
  `windows/SDL_windowshaptic.c:96`, `android/SDL_syshaptic.c:296`). An
  open handle's calls fail with a message, and nothing distinct; design
  section 4 records it.
- **HIDAPI's calls take a reference nothing releases.**
  `SDL_hid_enumerate`, `SDL_hid_open`, `SDL_hid_open_path` and
  `SDL_hid_device_change_count` call `SDL_hid_init` when the count is 0
  (`src/hidapi/SDL_hidapi.c:1325`, `:1408`, `:1494`, `:1535`), and
  nothing calls the matching `SDL_hid_exit`; `SDL_Quit` does not. The
  count has no lock and the HIDAPI joystick driver shares it
  (`src/joystick/hidapi/SDL_hidapijoystick.c:579`, `:1748`). zplatform's
  `hid` asserts its own `init` comes first and that `exit` has one to
  release.

## Headers the toolchains lack

| Target | Missing header | SDL feature left out |
|---|---|---|
| Windows, gnu (Zig's mingw-w64) | `gameinput.h` | GameInput joystick, keyboard and mouse (`SDL_JOYSTICK_GAMEINPUT`) |
| Windows, gnu (Zig's mingw-w64) | `windows.gaming.input.h` | Windows.Gaming.Input joystick (`SDL_JOYSTICK_WGI`) |
| macOS, Windows | `libusb.h` | libusb backend of HIDAPI (`SDL_HIDAPI_LIBUSB`) |

## C sanitizer

`zig build smoke` runs `tests/smoke.c` against an SDL compiled with
`sanitize_c = .full`, in Debug and in ReleaseSafe. On 2026-12-20 it found no
undefined behaviour on the paths it covers: init, the offscreen video driver,
the software renderer and read-back, the dummy audio driver, and user events.
