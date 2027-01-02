# Upstream

What zplatform takes from upstream, at which revision, and how SDL behaves
where it surprises: the pin, the files of the Linux build and their pins, and
each SDL behaviour the package works around or documents.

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
249 on macOS and 265 on Windows. For iOS its configure was run the same way on
2027-01-02 with Xcode's SDKs, arm64 and a deployment target of 14.0. It gives a
device and the simulator one configuration, and the 248 translation units, the
keys and the frameworks `build/sdl.zig` lists for iOS are taken from it. The
header this package generates there has every key as CMake's has it. For Android it
was run on 2027-01-02 with NDK r30's toolchain file, for arm64-v8a at the API levels
21, 29 and 36 and for x86_64 at 29. The header generated for each is identical to
CMake's, and its translation units are CMake's but for
`dialog/unix/SDL_zenitymessagebox.c`, which nothing there calls. The Linux
values were not compared with a CMake run; `docs/linux-config.md` shows where
each comes from.

## The files of the Linux build

SDL's Linux build reads headers, templates and a few C sources of 28 other
projects. They are copied into `third_party/`, unchanged and at their upstream
paths, and `third_party/files.zon` lists each with its SHA-256. They come from
the 45 pins of `tools/linux-headers/build.zig.zon`, which nothing that builds or
depends on zplatform fetches. In `tools/linux-headers`:

- `zig build check` compares each file with its pin's, byte for byte, and finds
  in the pins the lines `build/linux/config.zig` quotes from upstream's build
  files. The nightly runs it.
- `zig build update` copies the listed files from the pins and writes their
  hashes to `third_party/files.zon`.

To take a new version of a project: change its pins and the version in
`build/linux.zig` and `build/linux/config.zig`, run `zig build update`, set its
version in `third_party/README.md`, and build for Linux. A header the new
version needs and the list lacks stops the compile by name: add its path to
`third_party/files.zon`, with any text for its hash, and run the update again.
One that is gone upstream stops the update: take it out of the list and delete
it. The tests then name a version or a count of files that is still the old
one, and `zig build check` a quoted line that upstream changed or moved. Read
the new files' notices too, for a change of licence or a new copyright holder.

`X11/Xdefs.h` of xorgproto is not copied: its notice grants no permission. Only
`X11/extensions/render.h` includes it, and the build writes an empty one, for
the reason `build/linux.zig` gives. Three more headers that a carried one names
are left out because no Linux build reaches the line: `glib/gwin32.h`,
`X11/Xwindows.h` and `X11/extensions/syncproto.h`. Mesa's `GL/glext.h` is left
out as well: SDL's sources use the copy in SDL's own headers.

### The pins

The upstreams hosted on GitLab are pinned at GitLab's archive of a single path
of their tag, `…/-/archive/<tag>/<project>-<tag>.tar.gz?path=<path>`, one pin
per path, which spares fetching whole trees for a few headers. Zig strips the
archive's top directory and hash-pins the unpacked contents, so the files keep
their upstream paths, and the pin stays exact even if GitLab's archive bytes
vary. All were checked on 2026-12-20. For the paths read, the archives are
identical to the release archives they replaced. The one exception is
`include/X11/Xcursor/Xcursor.h`, which only libXcursor's release archive
ships configured. The build configures it from `Xcursor.h.in`.

The last column says what the build reads. "Include path" is the headers under
that path that SDL's sources reach.

| Pin | Project, tag | Archive (`https://gitlab.freedesktop.org` unless shown) | Read from it |
|---|---|---|---|
| `libdrm_drm` | libdrm, `libdrm-2.4.134` | `/mesa/drm/-/archive/libdrm-2.4.134/drm-libdrm-2.4.134.tar.gz?path=include/drm` | include path |
| `libdrm_xf86drm` | libdrm, `libdrm-2.4.134` | `/mesa/drm/-/archive/libdrm-2.4.134/drm-libdrm-2.4.134.tar.gz?path=xf86drm.h` | `xf86drm.h` |
| `libdrm_xf86drmmode` | libdrm, `libdrm-2.4.134` | `/mesa/drm/-/archive/libdrm-2.4.134/drm-libdrm-2.4.134.tar.gz?path=xf86drmMode.h` | `xf86drmMode.h` |
| `wayland_src` | wayland, `1.26.0` | `/wayland/wayland/-/archive/1.26.0/wayland-1.26.0.tar.gz?path=src` | include path; `wayland-version.h.in`; `scanner.c`, `wayland-util.c` |
| `wayland_cursor` | wayland, `1.26.0` | `/wayland/wayland/-/archive/1.26.0/wayland-1.26.0.tar.gz?path=cursor` | include path |
| `wayland_egl` | wayland, `1.26.0` | `/wayland/wayland/-/archive/1.26.0/wayland-1.26.0.tar.gz?path=egl` | include path |
| `wayland_protocol` | wayland, `1.26.0` | `/wayland/wayland/-/archive/1.26.0/wayland-1.26.0.tar.gz?path=protocol` | `wayland.xml`; scanner include path |
| `pipewire_src` | PipeWire, `1.6.12` | `/pipewire/pipewire/-/archive/1.6.12/pipewire-1.6.12.tar.gz?path=src/pipewire` | `*.h`, `version.h.in` |
| `pipewire_spa` | PipeWire, `1.6.12` | `/pipewire/pipewire/-/archive/1.6.12/pipewire-1.6.12.tar.gz?path=spa/include` | include path |
| `pipewire_copying` | PipeWire, `1.6.12` | `/pipewire/pipewire/-/archive/1.6.12/pipewire-1.6.12.tar.gz?path=COPYING` | nothing: the licence |
| `pulseaudio` | PulseAudio, `v17.0` | `/pulseaudio/pulseaudio/-/archive/v17.0/pulseaudio-v17.0.tar.gz?path=src/pulse` | `*.h`, `version.h.in` |
| `pulseaudio_meson` (compared only) | PulseAudio, `v17.0` | `/pulseaudio/pulseaudio/-/archive/v17.0/pulseaudio-v17.0.tar.gz?path=meson.build` | `meson.build` |
| `dbus` | D-Bus, `dbus-1.16.6` | `/dbus/dbus/-/archive/dbus-1.16.6/dbus-dbus-1.16.6.tar.gz?path=dbus` | `*.h`, `dbus-arch-deps.h.in` |
| `dbus_copying` | D-Bus, `dbus-1.16.6` | `/dbus/dbus/-/archive/dbus-1.16.6/dbus-dbus-1.16.6.tar.gz?path=COPYING` | nothing: the licence |
| `dbus_licences` | D-Bus, `dbus-1.16.6` | `/dbus/dbus/-/archive/dbus-1.16.6/dbus-dbus-1.16.6.tar.gz?path=LICENSES` | nothing: the texts of the AFL 2.0, the AFL 2.1 and the GPL 2 |
| `libx11` | libX11, `libX11-1.8.14` | `/xorg/lib/libx11/-/archive/libX11-1.8.14/libx11-libX11-1.8.14.tar.gz?path=include` | include path; `X11/XlibConf.h.in` |
| `xorgproto` | xorgproto, `xorgproto-2026.1` | `/xorg/proto/xorgproto/-/archive/xorgproto-2026.1/xorgproto-xorgproto-2026.1.tar.gz?path=include` | include path |
| `xorgproto_copying` | xorgproto, `xorgproto-2026.1` | `/xorg/proto/xorgproto/-/archive/xorgproto-2026.1/xorgproto-xorgproto-2026.1.tar.gz?path=COPYING-x11proto` | nothing: the licence |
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
hosted elsewhere are pinned at their whole archives: IBus, FriBidi,
libxkbcommon, JACK2, alsa-lib, expat, libthai and sndio.

systemd, libusb and mesa are the exceptions. The archives of the first two
cannot be unpacked on every host (below), so one path of each is pinned from
Debian's GitLab, whose `upstream/` tags hold the upstream trees. The header
read from each is byte for byte the one at the upstream tag, checked on
2026-12-21.

mesa is the third: gitlab.freedesktop.org answers a request for an archive of
mesa with 429 (seen 2026-12-24). Debian's `debian/26.3.2-1` holds the same two
paths, with the same hashes.

| Pin | Project, tag | Archive (`https://salsa.debian.org`) | Read from it |
|---|---|---|---|
| `systemd` | systemd, `v263` | `/systemd-team/systemd/-/archive/upstream/263/systemd-upstream-263.tar.gz?path=src/libudev` | `libudev.h` |
| `libusb` | libusb, `v1.0.30` | `/aurel32/libusb-1.0/-/archive/upstream/1.0.30/libusb-1.0-upstream-1.0.30.tar.gz?path=libusb` | `libusb.h` |
| `mesa_gbm` | mesa, `mesa-26.3.2` | `/xorg-team/lib/mesa/-/archive/debian/26.3.2-1/mesa-debian-26.3.2-1.tar.gz?path=src/gbm/main` | `gbm.h` |
| `mesa_gl` | mesa, `mesa-26.3.2` | `/xorg-team/lib/mesa/-/archive/debian/26.3.2-1/mesa-debian-26.3.2-1.tar.gz?path=include/GL` | `*.h` |
| `mesa_licences` | mesa, `mesa-26.3.2` | `/xorg-team/lib/mesa/-/archive/debian/26.3.2-1/mesa-debian-26.3.2-1.tar.gz?path=licenses/MIT` | nothing: the licence |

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
- **Saving a PNG reports success when only a part was written.**
  `SDL_SavePNG_IO` takes any nonzero count from `SDL_WriteIO` for success
  (`src/video/SDL_stb.c:488`), so a memory stream too small for the image, or
  a disk that fills up, leaves a cut file and returns true. `SDL_SavePNG` ends
  in the same line. `Surface.savePngIo` and `savePng` have SDL encode into a
  memory stream, and write that with `iostream.saveFileIo`, all of it or a
  failure.
- **`SDL_SaveBMP_IO` can return with the stream still open.** When it cannot
  prepare the surface (a 4-bit one, or a conversion that fails) it returns
  before the code that honours `closeio` (`src/video/SDL_bmp.c:917`), and the
  caller cannot tell that failure from one after which the stream is closed.
  `Surface.saveBmpIo` never passes `closeio` on: the stream stays the caller's.
- **There is no P010 surface, and no default for its pixels.**
  `SDL_CalculateYUVSize` has no case for `SDL_PIXELFORMAT_P010`
  (`src/video/SDL_yuv.c:37`), so `SDL_CreateSurface`, `SDL_CreateSurfaceFrom`
  and every conversion of a surface to it fail with "That operation is not
  supported". `SDL_ConvertPixelsAndColorspace` takes the caller's own P010
  pixels, but gives them `SDL_COLORSPACE_HDR10` when no colorspace is named
  (`SDL_GetDefaultColorspaceForFormat`), an RGB one, whose matrix the YUV code
  refuses (`src/video/SDL_yuv.c:216`): name `SDL_COLORSPACE_BT2020_FULL`. A
  test pins both, so that a fix shows.
- **A pixel conversion trusts the size and pitch it is given.**
  `SDL_ConvertPixelsAndColorspace` refuses only a pitch of 0. Between two
  images of one format and pitch it copies `height * src_pitch` bytes, a
  product of two `int`s: a negative pitch, or an image of 2 GiB or more, makes
  a huge length, and a width of 0 still copies every row
  (`src/video/SDL_surface.c:2419`). The YUV loops count to `width - 1` and
  `height - 1` in unsigned numbers, so a width of 0 reads and writes about
  2^32 pixels (`src/video/yuv2rgb/yuv_rgb_std_func.h`). `surface.convertPixels`
  and `premultiplyAlpha` stop for the first and for a pitch shorter than a row,
  fail with `error.TooLong` for the second, and return at once for the last.
  SDL multiplies the same way for its own surfaces of 2 GiB or more, which
  `Surface.convert` does not check.
- **A planar texture's lock can be shorter than the image.** The buffer a
  renderer hands out for a whole YUV image does not always hold its chroma
  planes, and `SDL_UnlockTexture` reads them from it all the same. Vulkan
  allocates the Y plane alone (`src/render/vulkan/SDL_render_vulkan.c:3112`).
  Direct3D 9, 11 and 12 allocate `w * h * 3 / 2` bytes, short for an odd
  width or height, and 11 and 12 the same for P010
  (`src/render/direct3d/SDL_render_d3d.c:760`,
  `src/render/direct3d11/SDL_render_d3d11.c:1771`,
  `src/render/direct3d12/SDL_render_d3d12.c:2165`). Metal and GPU leave each
  chroma row a byte or 2 short for a P010 of an odd width
  (`src/render/metal/SDL_render_metal.m:1053`,
  `src/render/gpu/SDL_render_gpu.c:319`). None refuses a part of the image,
  as the software renderer does. `Texture.lock` and `lockToSurface` take a
  planar texture only whole, and fail where the buffer is short;
  `Texture.update` works everywhere.
- **An MJPG texture is decoded into memory without room for its chroma.** An
  MJPG texture keeps its pixels as NV12 on a renderer that has it, and an update
  of a static one decodes into a block of `h * pitch` bytes, the Y plane alone
  (`src/render/SDL_render.c:2305`), while the decoder writes the chroma plane
  behind it (`src/video/SDL_stb.c:103`). One of a streaming texture decodes into
  a lock of the NV12 one, which can be as short as the bullet above says. The
  decoder's failure is not reported (`SDL_render.c:2298`, `:2311`), and the
  texture has no pixels of its own: a lock gives a NULL and a pitch of 0, plus
  the area's offset (`:2612`). `Texture.update` fails there for a static texture,
  a part of one, and a size whose lock is short; `lock` and `lockToSurface` fail
  for any MJPG texture.
- **A YUV update from an odd pixel writes past the texture.** SDL copies
  whole chroma pairs, `(w + 1) / 2` by `(h + 1) / 2` rows for NV12 and NV21,
  from the odd `x` or `y` itself or the row after it, not from where the
  pair there starts, so the last row or pair can lie past the plane's end
  (`src/render/SDL_yuv_sw.c:208`, `:299`). A packed format's rows run over the
  same way from an odd `x` (`:175`). `Texture.update` and `updateNv` fail for
  an area that starts between the pixels of a pair, on every renderer.
- **Direct3D 9 puts a chroma plane a row too low.** `SDL_UpdateTexture` of a
  YV12 or IYUV area from an odd `y` writes the second chroma plane from row
  `(y + 1) / 2` (`src/render/direct3d/SDL_render_d3d.c:629`), the first from
  `y / 2`, so its last row can lie past the plane's end.
  `SDL_UpdateYUVTexture` places both right (`:733-736`), and `Texture.update`
  calls it for such an area.
- **Direct3D 12 reads the Y plane of an odd area up to an even one.** Its
  renderer rounds the width and height of an NV12, NV21 or P010 update up
  (`src/render/direct3d12/SDL_render_d3d12.c:1921-1924`) and copies that many
  rows from the plane `SDL_UpdateNVTexture` is given. `Texture.updateNv` fails
  there for a plane that ends before. `SDL_UpdateTexture` reads the bytes from
  the UV plane after it.
- **OpenGL takes a pitch below one pixel as no pitch.** It divides the pitch by
  the pixel's bytes (`src/render/opengl/SDL_render_gl.c:804`, `:906`), and a
  row length of 0 reads the rows one after another. `render.updateLen` and
  `Texture.updateNv` count them so.
- **Some renderers read UV rows further apart than the pitch given.** GPU,
  Vulkan and Direct3D 11 and 12 round the pitch of an NV12, NV21 or P010
  image up to a whole UV pair, 2 bytes or 4, for its UV plane
  (`src/render/gpu/SDL_render_gpu.c:523-527`,
  `src/render/vulkan/SDL_render_vulkan.c:3011`,
  `src/render/direct3d12/SDL_render_d3d12.c:2070-2074`), and Direct3D 11
  rounds the UV pitch of `SDL_UpdateNVTexture` too
  (`src/render/direct3d11/SDL_render_d3d11.c:1718-1724`). `render.updateLen`
  and `Texture.updateNv` count the bytes with the pitch rounded.
- **`SDL_LockTextureToSurface` locks an area that misses the texture.** It
  cuts the area and does not look at the answer
  (`src/render/SDL_render.c:2681`), so it locks a size below 0, which
  `SDL_UnlockTexture` then converts for a format the renderer has no texture
  of. A width of 0 is no better: the conversion loops copy pixels before they
  count (`src/video/SDL_blit.h:608`). `Texture.lock` and `lockToSurface` fail
  for an area with no pixels in the texture.
- **A window's end does not free its renderer.** `SDL_DestroyWindow` destroys
  the renderer's textures and backend and marks it destroyed
  (`src/video/SDL_video.c:4535`), and only `SDL_DestroyRenderer`, or the end of
  the video subsystem, frees it (`src/render/SDL_render.c:5708`). A program that
  makes and ends windows without the second call keeps every renderer.
  `Renderer.destroy` and `Window.destroy` say so.
- **An unchecked blit of an empty rectangle draws.** `SDL_BlitSurface`
  returns early for one, but `SDL_BlitSurfaceUnchecked`
  (`src/video/SDL_surface.c:1016`) does not, and the unrolled loops of the
  blitters draw four or eight pixels for a width of 0
  (`src/video/SDL_blit.h:612`, `:645`). The scaled one divides by the
  destination's width and height (`src/video/SDL_blit_slow.c:895`), and
  `SDL_BlitSurfaceTiled` by the source's (`src/video/SDL_surface.c:1419`).
  Converting a surface over the caller's pixels that has no width makes the
  same blit. `SDL_StretchSurface` returns early for an empty destination alone
  (`src/video/SDL_stretch.c:129`), and from an empty source reads the pixel at
  its corner. `Surface.blitUnchecked`, `blitUncheckedScaled`, `blitTiled` and
  `stretch` return before SDL is called, and `createFrom` gives SDL no pixels
  for a surface without width or height.
- **On macOS, text offered alone is the userdata.** `Cocoa_SetClipboardData`
  (`src/video/cocoa/SDL_cocoaclipboard.m:235`) takes an offer of the one type
  `text/plain;charset=utf-8` for one that `SDL_SetClipboardText` made, whose
  userdata is the text, and reads any other caller's userdata as a C string.
  `clipboard.setData` asks the provider for such text at once and gives SDL
  a copy as the userdata.
- **Clipboard text that is not UTF-8 ends the program on macOS.**
  `Cocoa_SetClipboardData` boxes the text into an `NSString`
  (`src/video/cocoa/SDL_cocoaclipboard.m:238`), which is nil then, and AppKit
  answers a nil string with an exception. `clipboard.setText` and
  `setPrimarySelectionText` return `error.InvalidUtf8` on every system, though
  the primary selection stays inside SDL on macOS. `clipboard.setData` does so
  there, for text offered alone.
- **On macOS, the pasteboard outlasts an offer's cleanup.** The data provider
  SDL gives it (`src/video/cocoa/SDL_cocoaclipboard.m:246`) keeps the callback
  and the userdata, and video quit calls the cleanup
  (`src/video/SDL_video.c:4722`) and leaves the provider in place: AppKit may
  ask for the data later, at the latest when the program ends.
  `clipboard.setData` gives SDL a number as the userdata, which names no
  offer once its cleanup has run.
- **On macOS, a `text/uri-list` is read as a C string.**
  `SetURLsFromTextURIs` duplicates what the callback returned up to a zero and
  ignores the size (`src/video/cocoa/SDL_cocoaclipboard.m:103`).
  `clipboard.setData` gives that type with a zero behind it. Each line becomes
  an `NSString` (`:111`), nil where it is not UTF-8, which `NSURL` answers with
  an exception: a list that is not UTF-8 is not given on macOS.
- **A MIME type that is not UTF-8 ends the program on macOS.**
  `Cocoa_SetClipboardData` makes a string of each type and releases it unchecked
  (`src/video/cocoa/SDL_cocoaclipboard.m:253`), and so does the lookup of a type
  to read (`:305`). `clipboard.setData` returns `error.InvalidUtf8` for one, on
  every system; `hasData` and `getData` find nothing under it.
- **A title or a label that is not UTF-8 ends the program on macOS.** Window
  titles (`src/video/cocoa/SDL_cocoawindow.m:2618`), the texts of a message box
  (`src/video/cocoa/SDL_cocoamessagebox.m:88`, `:89`, `:101`) and those of a file
  dialog, its location among them (`src/dialog/cocoa/SDL_cocoadialog.m:116`,
  `:120`, `:166`), become an `NSString` unchecked, and AppKit answers a missing
  one with an exception. `Window.setTitle`, `video.createWindow`,
  `render.createWindowAndRenderer`, `message_box` and `dialog` return
  `error.InvalidUtf8` on every system, for a location on macOS alone: elsewhere it
  is a path, which on Linux is any bytes (but the next bullet's). A title in
  `props` is not looked at.
- **A save dialog's file name that is not UTF-8 ends the program on Linux.** The
  desktop portal's driver, which SDL tries first, passes the location's folder
  as bytes, and what follows its last slash as a D-Bus string
  (`src/dialog/unix/SDL_portaldialog.c:467`, `:474`, `:60`), which libdbus
  checks and by default aborts over. `dialog.showSaveFile` returns
  `error.InvalidUtf8` for such a name on Linux.
- **Windows' clipboard has one text for every text type.**
  `WIN_GetClipboardData` answers any type that begins with `text` with it, and
  with an empty string where there is none
  (`src/video/windows/SDL_windowsclipboard.c:367`). `WIN_SetClipboardData` puts the
  first such type of an offer there, and the first BMP or PNG, and asks for both
  at once (`:285-310`). `clipboard.getData` asks `SDL_HasClipboardData` about an
  empty answer and returns null where nothing is held; its doc and `setData`'s
  say the rest.
- **An offer made in a clipboard cleanup is dropped.** `SDL_CancelClipboardData`
  (`src/video/SDL_clipboard.c:41`) calls the cleanup before it clears the
  fields: a call that sets the clipboard inside it runs the same cleanup again,
  and what it set is then cleared with no cleanup of its own.
  `clipboard.setData` fails there, and a second cleanup of one offer does
  nothing.
- **A message box closed on Linux names no button.** Windows' box answers with
  the button marked `SDL_MESSAGEBOX_BUTTON_ESCAPEKEY_DEFAULT` when its window
  is closed. Zenity's prints nothing, which matches no label
  (`src/dialog/unix/SDL_zenitymessagebox.c:171`), and X11's only ends its loop
  (`src/video/x11/SDL_x11toolkit.c:1630`): both return true and leave
  `buttonid` as the caller set it. `message_box.show` sets it to that button's
  ID beforehand.
- **A message box of no buttons, or of one with no label, faults on macOS.**
  `SDL_ShowMessageBox` takes an empty list. Zenity's box then shows an "OK"
  button (`src/dialog/unix/SDL_zenitymessagebox.c:141`), and so does AppKit's,
  but `src/video/cocoa/SDL_cocoamessagebox.m:121` answers with the ID of the
  first button of the list all the same. A label that is null becomes an
  `NSString` unchecked (`:101`), which AppKit refuses with an exception.
  `message_box.show` gives SDL an "OK" button of its own for an empty list, and
  refuses a button with no label.
- **A blit reads a YUV or MJPG surface as plain pixels.** The blitter for two
  colorspaces is chosen before the formats are looked at
  (`src/video/SDL_blit.c:223`), and takes the format's masks and bits
  (`src/video/SDL_pixels.c:233`): 32 bits a pixel for the packed YUV formats,
  whose rows have 16, and 0 for the planar ones and MJPG, which
  `src/video/SDL_blit.c:76` divides by. Only a blit that scales converts the
  surface first, and `SDL_ConvertSurface` leaves out its color and alpha
  modulation and blend mode (`src/video/SDL_surface.c:1946-1966`). Every blit
  of `Surface` converts it whole and gives the copy the modes.
- **A scaled tiling can end in a tile of no pixels.**
  `SDL_BlitSurfaceTiledWithScale` divides what is left at the right and the
  bottom by the scale and rounds down (`src/video/SDL_surface.c:1539`): 1 at a
  scale of 2 is a source 0 wide. Linear scaling converts each tile that is not
  of 4 bytes a pixel (`:1327`), here to a surface without pixels, which
  `SDL_StretchSurface` then reads. Without the conversion it reads the tile's
  first pixels, which is right. `Surface.blitTiled` converts the whole surface
  first when a tiling ends so.
- **A blit that scales linearly draws the pixels of a color key.** It stretches
  the pixels as they are, first, into a surface without the key
  (`src/video/SDL_surface.c:1340`). A source that is not of 4 bytes a pixel, and
  an ARGB2101010 one, is converted to a format with alpha before that (`:1327`),
  its key to transparent pixels, but is then drawn with its own blend mode, so
  that they are left out only if it blends; one of fewer than 8 bits is converted
  whole, and always blends (`:1291`). Nearest scaling leaves the key to the
  blitter, which heeds it. `SDL_StretchSurface` knows no key, in either mode. A
  scaled blit that the destination's clip rectangle cuts draws from a scaled
  copy (`:1115`), and `SDL_ScaleSurface` marks its copy as having a key and does
  not copy the key (`:2300`): it is 0, so that value 0 is left out and the key's
  pixels are drawn, in every mode. The docs of `Surface.setColorKey`, `scale` and
  the scaled blits say so, and a test pins it, so that a fix shows.
- **Linear scaling reads a pixel beside a source one pixel wide.** Every pixel
  of a row is then a border (`src/video/SDL_stretch.c:271`), interpolated from
  two neighbours with one of them at no weight: the pixel right of the source at
  the left border (`:339`), and the one left of it at the right border (`:370`),
  in the SSE and NEON code as well. At the first pixel of a surface that is 4
  bytes before its memory, and at the last, 4 bytes behind it. A source one pixel
  high reads its one row twice. SDL's own allocation has room on both sides
  (`src/stdlib/SDL_stdlib.c:526`), but not the caller's memory, a locked
  texture's, a window's or a loaded PNG's. The scaled blits, `stretch` and `scale`
  of `Surface` then scale a copy in SDL's memory; nearest scaling would not blend
  its rows. The undocumented hint `SDL_SURFACE_MALLOC` takes that room away.
- **A flip from top to bottom looks at no format.** `SDL_FlipSurfaceVertical`
  (`src/video/SDL_surface.c:1812`) swaps the first and last `h` rows of
  `pitch` bytes: the luma plane alone of a planar YUV surface, and memory far
  behind an MJPG one, whose pitch is the length of its data. Left to right it
  refuses both, but `SDL_FLIP_HORIZONTAL_AND_VERTICAL` runs the second half
  after the first has failed (`:1857`). `Surface.flip` refuses them before SDL
  is called.
- **A surface over a part of a texture is treated as whole rows of the pitch.**
  `SDL_LockTextureToSurface` makes a surface of the area's size with the
  texture's pitch (`src/render/SDL_render.c:2660`), so from an `x` above 0 its
  last row ends before a pitch does, and so does the texture's buffer.
  `SDL_FlipSurfaceVertical` swaps rows of the pitch
  (`src/video/SDL_surface.c:1812`), which reaches pixels beside the area, and
  memory past the buffer at its last row. On memory that is not SDL's,
  `Surface.getPixels` ends with the last row's own pixels, and `Surface.flip`
  swaps rows only that far. `Texture.lockToSurface` fails for a packed YUV area
  whose last pair of pixels the texture's buffer cuts.
- **Some calls change an RLE-encoded surface behind the encoding.** While a
  surface that owns its pixels is encoded it has no pixel pointer
  (`src/video/SDL_RLEaccel.c:1363`): `SDL_FlipSurface` then does nothing and
  returns true (`src/video/SDL_surface.c:1844`), and a fill fails. One over the
  caller's pixels keeps its pointer, and the flips, the fills and
  `SDL_PremultiplySurfaceAlpha` change the pixels, but blits go on drawing the
  encoding made before. A scaled blit that is clipped moves the pixel pointer
  for its time (`src/video/SDL_surface.c:1114`): it draws from the surface's
  first pixel, since scaling undoes the encoding and sets the pointer anew, and
  then puts back the null pointer, after which the surface has no pixels.
  `SDL_SavePNG_IO` reads the pixels of an RGBA32 or INDEX8 surface through the
  null pointer (`src/video/SDL_stb.c:486`).
  `SDL_ConvertSurface` to a YUV format gives the null pointer to a conversion
  that refuses it (`src/video/SDL_surface.c:1958`).
  `SDL_LockSurface` undoes the encoding, which those methods of `Surface`, the
  scaled blits, the PNG savers and `convert` do first.
- **Cursors and window icons are read without a lock.** The cursor drivers read
  an ARGB8888 surface's pixels as they are: X11
  (`src/video/x11/SDL_x11mouse.c:107`, `:185`), KMSDRM, and Wayland, each
  alternate image too (`src/video/wayland/SDL_waylandmouse.c:813`). Windows
  takes a reference to each frame and reads it, or one of its alternate images,
  when the cursor is first shown and at each new display scale
  (`src/video/windows/SDL_windowsmouse.c:164`, `:305`, `:605`), so a blit in
  between can encode it. A frame over the caller's memory is copied there, with
  its RLE on, and its alternate images are not. Any other format is converted
  first (`src/events/SDL_mouse.c:1718`, `:1785`), which reads an encoded surface
  right and shares its alternate images; so is a window icon
  (`src/video/SDL_video.c:2975`), whose ARGB8888 alternate images Wayland then
  reads unlocked (`src/video/wayland/SDL_waylandwindow.c:3145`), again when the
  window is made anew. `mouse.createColorCursor`, `createAnimatedCursor` and
  `Window.setIcon` give SDL a copy, never encoded, in place of a surface with
  RLE on, with such an image, or with an alternate image over the caller's
  memory, which the reference SDL keeps does not keep. The pixels of a color key
  are transparent in the copy, as in a converted surface; the cursor drivers draw
  them where SDL is given the ARGB8888 surface itself.
- **`SDL_CreateAnimatedCursor` reads the first frame of an empty list.** It
  looks at `frames[0].surface` before the count (`src/events/SDL_mouse.c:1667`,
  `:1672`), and a Zig slice of nothing has a pointer to no frame.
  `mouse.createAnimatedCursor` refuses the empty list itself.
- **Starting or stopping video forgets the mouse's transform.**
  `SDL_SetRelativeMouseTransform` takes one with no video running, and
  `SDL_PreInitMouse` and `SDL_QuitMouse` then empty the whole mouse
  (`src/events/SDL_mouse.c:236`, `:1211`). `mouse.setRelativeTransform` fails
  without video, and its doc says what stopping it does.
- **A software renderer draws points and lines without locking its surface.**
  `src/render/software/SDL_drawpoint.c`, `SDL_drawline.c` and their blending
  twins write from the surface's pixel pointer, which is null once a blit from
  the surface has encoded it. `render.createSoftwareRenderer` says to leave RLE
  off.
- **A stretch into a YUV surface checks no rectangle.** `SDL_StretchSurface`
  converts the stretched picture to the address of the destination
  rectangle's corner, before the code that refuses one outside the surface
  (`src/video/SDL_stretch.c:54-81`), and lays the chroma planes of a planar
  format out as if the rectangle were the surface. In a packed format it
  writes two pixels at a time, also for an odd width. `Surface.stretch`
  refuses a rectangle that is outside, that is a part of a planar surface, or
  that splits such a pair.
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
  `SDL_EVENT_RENDER_DEVICE_LOST`. Some calls do not even fail:
  - Metal counts a command buffer in the error state as finished
    (`src/gpu/metal/SDL_gpu_metal.m:3584-3589`), and its waits and submits
    return true (`:3591-3621`, `:4133`, `:4166-4194`).
  - `SDL_QueryGPUFence` stays false. On Vulkan it sets the error
    (`src/gpu/vulkan/SDL_gpu_vulkan.c:9757-9763`), which its result does not
    tell from "not yet". On D3D12 a removed device's fences read as
    `UINT64_MAX` (Microsoft's documentation), and SDL compares with 1
    (`src/gpu/d3d12/SDL_gpu_d3d12.c:1563`); `SDL_WaitForGPUFences` may then
    return true (`:8288-8320`).

  `gpu.Device`'s doc gives the rule per backend.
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
- **The Windows IoRing async I/O backend is not built.**
  `src/io/windows/SDL_asyncio_windows_ioring.c:29` compiles only under
  `HAVE_IORINGAPI_H`. Neither `CMakeLists.txt` nor
  `include/build_config/SDL_build_config.h.cmake` defines it;
  `src/io/SDL_sysasyncio.h:27-31` does when `NTDDI_WIN10_NI` is visible, but
  SDL includes that header before `windows.h`, and none of MinGW's C headers
  included until then defines the name. Windows builds therefore use the
  generic thread-pool async I/O (`src/io/generic/SDL_asyncio_generic.c`).
  zplatform follows CMake: the file is compiled, and it is empty.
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
  paths, so `tools/linux-headers` cannot pin it on those systems. zplatform's
  Linux build therefore leaves out SDL's io_uring async I/O
  (`src/io/io_uring/SDL_asyncio_liburing.c`, `HAVE_LIBURING_H`) and uses the
  generic one, which SDL also falls back to when the kernel refuses io_uring.
- **Two of the Linux upstreams publish release archives Zig cannot unpack.**
  alsa-lib publishes `.tar.bz2` only (`alsa-project.org/files/pub/lib`), and
  libusb `.tar.bz2` and `.7z` (its GitHub release assets). Zig's package
  fetch unpacks `.tar.gz`, `.tar.xz` and `.tar.zst`. alsa-lib is therefore
  pinned at its GitHub tag archive, as are the two that publish no release
  archive, libxkbcommon and JACK2.
- **systemd's tag archive cannot be unpacked on Windows, and libusb's not by
  every account.** `systemd-263` holds three test files with colons in their
  names (`test/test-network-generator-conversion/test-04-mac.expected/70-00:23:24:54:7f:8f.network`
  and two under `test/test-journals/corrupted/`), which Zig's package fetch
  refuses there with `BadPathName`. `libusb-1.0.30` holds a symbolic link
  (`README.md` to `README`), which Windows lets an account make only with
  Developer Mode or the privilege for it. The other pins' archives were listed
  on 2026-12-21: none holds a name Windows refuses, two names that differ only
  by case, or a link.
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
  takes these keys from the target's glibc version (2.31 unless the target names
  one), and libdecor's version from its pin. For libxkbcommon it writes 1.0.0
  (`xkbcommon_floor` in `build/linux/config.zig`) and not the pinned version: from
  1.10 SDL requires `xkb_keymap_mod_get_mask`
  (`src/video/wayland/SDL_waylandsym.h:171`), and its Wayland driver is off on a
  machine with an older library (`src/video/wayland/SDL_waylanddyn.c`,
  `WAYLAND_GetSym`). Told an older version, it finds the modifiers by
  `xkb_keymap_mod_get_index`, which every version has. libwayland-client has to be
  1.20 or newer: the protocol code of the pinned scanner calls
  `wl_proxy_marshal_flags`, which came with it.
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
- **`SDL_Vulkan_GetPresentationSupport` crashes on Windows with no loader
  loaded.** `WIN_Vulkan_GetPresentationSupport` calls `vkGetInstanceProcAddr`
  before it checks the loader
  (`src/video/windows/SDL_windowsvulkan.c:175-185`). A driver with no such
  function, as cocoa, answers true whether or not a loader is loaded
  (`src/video/SDL_video.c:6404-6411`). `vulkan.getPresentationSupport` asks
  for `vkGetInstanceProcAddr` first, and is false without one.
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
- **A GPU bind's slot check wraps.** `SDL_BindGPUVertexBuffers` refuses
  `first_binding + num_bindings > MAX_VERTEX_BUFFERS` in `Uint32`
  (`src/gpu/SDL_gpu.c:2062`), and every other bind does the same against its
  limit. A first slot near `UINT32_MAX` wraps the sum below the limit, and
  the backend writes its slot arrays from the first slot on (Metal:
  `src/gpu/metal/SDL_gpu_metal.m:2466-2486`). zplatform asserts the slot
  range itself, in every build.
- **A GPU uniform push longer than a uniform buffer overflows it.**
  `SDL_PushGPUVertexUniformData` and its siblings check the slot, not the
  length (`src/gpu/SDL_gpu.c:1702-1730`). Metal copies the length rounded up
  to 256 into a 32,768-byte buffer (`src/gpu/metal/SDL_gpu_metal.m:3000-3030`,
  `UNIFORM_BUFFER_SIZE`, `src/gpu/SDL_sysgpu.h:35`); Vulkan copies it into
  its buffer but binds only a 4,096-byte range per draw
  (`MAX_UBO_SECTION_SIZE`, `src/gpu/vulkan/SDL_gpu_vulkan.c:71`, `:5310`,
  `:7826-7876`), so a push between 4 KiB and 32 KiB is silently cut on
  Vulkan. The header names no limit. `SDL_SetGPURenderStateFragmentUniforms`
  checks neither the length nor the slot, and pushes the bytes at each draw
  (`src/render/SDL_render.c:6153`, `src/render/gpu/SDL_render_gpu.c:1055`).
  zplatform's pushes assert 32,768, in every build, and
  `GpuRenderState.setFragmentUniforms` fails past it.
- **A GPU render state reads its renderer, and binds all of a list or none.**
  `SDL_SetGPURenderStateFragmentUniforms` and `SDL_DestroyGPURenderState` read
  the renderer the state was created on (`src/render/SDL_render.c:365`), which
  `SDL_DestroyRenderer` frees without a word to its states: both wrappers ask
  SDL's table of live objects for the renderer first, and stop the program when
  it is not there. `SDL_HINT_INVALID_PARAM_CHECKS` at "0" or "1" turns that
  table off (`src/SDL_utils.c`, `SDL_ObjectValid`). A state takes lists of any
  length, but a draw binds each with one call, which SDL refuses whole past the
  stage's slots (`src/gpu/SDL_gpu.c:2236`), and the draw goes on without it.
  `Renderer.createGpuRenderState` fails for a longer list.
- **SDL's GPU debug checks are release assertions.** With debug mode on,
  a misuse (a missing binding, a pass recorded out of order, a pipeline
  with more vertex buffers, attributes or color targets than SDL's limits)
  calls `SDL_assert_release` (for example `src/gpu/SDL_gpu.c:540-590`,
  `:1037-1120`), which prompts or aborts. With debug mode off those limits
  are not checked at all, and the backends write past their arrays: a
  pipeline's color targets on Vulkan (`src/gpu/vulkan/SDL_gpu_vulkan.c:6262`),
  its color targets and the pitch of each vertex buffer by its slot on D3D12
  (`src/gpu/d3d12/SDL_gpu_d3d12.c:3265`, `:3303`), and a shader's uniform
  buffers there (`:2594`, `:2678`, `:2914`). zplatform asserts the counts and
  the slots when a shader or pipeline is created, in every build.
  `SDL_CalculateGPUTextureFormatSize` and
  `SDL_GPUTextureFormatTexelBlockSize` assert on an unknown format whatever
  the mode (`:913`).
- **D3D12 finds a vertex buffer's rate by its slot, not in its place.** For
  each attribute it reads the description at index `buffer_slot` of the
  pipeline's list (`src/gpu/d3d12/SDL_gpu_d3d12.c:3169`): past the list's end
  when the slots leave gaps, and another buffer's when the list is out of
  order. `Device.createGraphicsPipeline` fails on D3D12 for a slot past the
  list, and for one whose place in it has a buffer of another rate. List the
  buffers by slot, from 0.
- **`SDL_SetGPUAllowedFramesInFlight` clamps.** A value outside 1 to 3
  asserts in debug mode and is otherwise clamped and accepted
  (`src/gpu/SDL_gpu.c:3315-3330`), returning true.
- **SDL's Metal GPU backend needs a video driver that makes Metal views.**
  `METAL_PrepareDriver` refuses a device when the video driver has no
  `Metal_CreateView` (`src/gpu/metal/SDL_gpu_metal.m:4357-4368`), even for
  a device that never touches a window. On macOS the `offscreen` driver has
  none, so headless GPU work on Metal needs the cocoa driver (it can run as
  a background app with no window shown).
- **On Metal a fence outlives its release.** A command buffer holds its
  fence until a later submit, or `SDL_WaitForGPUIdle`, cleans the buffer
  (`src/gpu/metal/SDL_gpu_metal.m:4119-4126`); waiting on the fence does
  not (`:3591-3621`). A loop that submits with a fence, waits and releases
  it each frame therefore keeps two fences, and its second frame allocates
  the second.
- **On Vulkan and D3D12 a fence released before it is signalled is reused
  in flight.** The caller of `SDL_SubmitGPUCommandBufferAndAcquireFence`
  holds the only reference, and the release returns the fence to the pool
  (`src/gpu/vulkan/SDL_gpu_vulkan.c:9785-9793`,
  `src/gpu/d3d12/SDL_gpu_d3d12.c:1545-1555`) while the submitted command
  buffer still points at it. The next submit resets and takes it (Vulkan
  `:10458-10464`, D3D12 `:7382-7384`), so the first submission's signal
  counts for the second, whose uniform buffers, released resources and
  D3D12 command allocator SDL recycles while the GPU uses them (Vulkan
  `:10915-10925`, D3D12 `:8150-8158`). Metal's command buffer holds a
  reference of its own (`src/gpu/metal/SDL_gpu_metal.m:4087`).
  `Device.release` says to release a fence only once it is signalled.
- **On D3D12 a signalled fence does not mean a texture download has
  arrived.** Without unrestricted buffer pitch, a download whose rows are not
  a multiple of 256 bytes, or whose offset is not one of 512, goes through a
  temporary buffer (`src/gpu/d3d12/SDL_gpu_d3d12.c:6380-6433`). The copy to
  the caller's runs when SDL cleans the command buffer (`:7868-7877`), in a
  submit or a wait; `SDL_QueryGPUFence` only reads the fence (`:1558-1564`).
  `CopyPass.downloadFromTexture` says to wait on the fence, which returns at
  once when it is signalled.
- **A 3D texture downloaded through that buffer is misread.** The source
  offset of each depth slice is `sliceIndex * download->height`, rows where
  bytes are meant (`src/gpu/d3d12/SDL_gpu_d3d12.c:7841`).
- **`pixels_per_row` and `rows_per_layer` work on Vulkan only.** The header
  documents both for uploads and downloads. Metal's upload reads neither
  (`src/gpu/metal/SDL_gpu_metal.m:1813-1823`), and its download drops both
  when either is 0 (`:1957-1960`, `include/SDL3/SDL_gpu.h:1397-1400`). D3D12
  without unrestricted pitch sizes its temporary buffer from the region's
  width (`src/gpu/d3d12/SDL_gpu_d3d12.c:6050-6051`, `:6071-6076`) and copies
  the caller's full row into each of its rows (`:6084-6090`): 64 RGBA8
  pixels a row with `pixels_per_row` 128 writes 256 bytes past its end. It
  also steps between depth slices by texel rows where a block-compressed
  image has block rows (`:6043`, `:6088`). No wrapper can tell a wrong pitch
  from a right one: that takes the backend and the texture's format, which
  SDL does not report, and Vulkan does what the header says. So
  `TextureTransferInfo` says to pack uploads tightly.
- **On D3D12 an unaligned texture upload reads the transfer buffer when it
  is recorded** (`src/gpu/d3d12/SDL_gpu_d3d12.c:6070-6091`, `:6116-6131`), and
  makes a GPU buffer each time; the other backends read it when the command
  buffer runs. `CopyPass` says to write the data first.
- **Cancelling a command buffer that acquired a swapchain texture is refused
  only in debug mode** (`src/gpu/SDL_gpu.c:3504-3509`). Otherwise Vulkan drops
  the acquired image and its semaphore
  (`src/gpu/vulkan/SDL_gpu_vulkan.c:10628-10630`, `:10960-10980`), and a later
  acquire, which has no timeout (`:10207-10213`), can wait for ever. D3D12
  keeps its reference to the back buffer
  (`src/gpu/d3d12/SDL_gpu_d3d12.c:7686-7690`, released at `:8138`).
  `CommandBuffer.cancel` shows the frame that avoids it, and `gpu_test.zig`
  runs it.
- **Claiming a window, releasing it and changing its swapchain race other
  threads' work.** On Metal the last two call `METAL_Wait`
  (`src/gpu/metal/SDL_gpu_metal.m:3814`, `:4024`), which walks the submitted
  list with no lock (`:4177-4180`) while a submit may move it (`:4109-4117`).
  Making a swapchain fills the unlocked blit cache (Metal `:3698-3713`,
  `src/gpu/d3d12/SDL_gpu_d3d12.c:7131-7146`). `gpu/device.zig` lists the calls
  that need the device to themselves.
- **A failed D3D12 present sets no error.** `Present`'s result only turns the
  submit's into false (`src/gpu/d3d12/SDL_gpu_d3d12.c:8130-8136`), so
  `SDL_GetError` holds an older message, and
  `SDL_SubmitGPUCommandBufferAndAcquireFence` returns NULL for work that was
  submitted, losing its fence (`:8175-8185`).
- **Some D3D12 failures keep the submit lock.**
  `CHECK_D3D12_ERROR_AND_RETURN` returns without unlocking when closing the
  command list fails (`src/gpu/d3d12/SDL_gpu_d3d12.c:8039`) and when setting a
  fence's event does (`:8235`, `:8283`). Every other thread's submit then
  blocks for ever. `CommandBuffer.submit` says to destroy the device after a
  failure, on the same thread.
- **`SDL_WaitForGPUFences` has limits on D3D12 the header does not name.** The
  list goes whole to `WaitForMultipleObjects`
  (`src/gpu/d3d12/SDL_gpu_d3d12.c:8288-8297`), which takes 1 to 64 distinct
  handles. The submit lock is held for the whole wait (`:8274-8318`).
- **On D3D12 a wait for any of several fences spoils later waits.** Each
  fence has one auto-reset event (`src/gpu/d3d12/SDL_gpu_d3d12.c:7379`). The
  wait arms every fence's (`:8276-8286`) and consumes one; the others stay
  set, and once such a fence is reused, the next wait on it, that of
  `SDL_WaitForGPUIdle` included (`:8228-8237`), returns at once and reports
  success. `Device.waitForFences` says to poll instead.
- **Metal hides a failed buffer.** `METAL_INTERNAL_CreateBuffer` logs and
  returns NULL (`src/gpu/metal/SDL_gpu_metal.m:1594-1598`), the container is
  returned all the same (`:1644-1652`), and the first map reads through it
  (`:1767-1768`). When a cycle cannot make its buffer, Metal stores the NULL
  (`:1744-1751`), and Vulkan and D3D12 go on with the one in use
  (`src/gpu/vulkan/SDL_gpu_vulkan.c:5989-5991`,
  `src/gpu/d3d12/SDL_gpu_d3d12.c:4359-4361`). D3D12 does not check the `Map`
  of a download buffer, and on a failure returns an uninitialised pointer
  (`:5948-5955`).
- **Metal's shader, compute pipeline and texture failures set no error.**
  A library that does not compile, a missing entry point
  (`src/gpu/metal/SDL_gpu_metal.m:884-903`) and a refused texture
  (`:1474-1478`) are only logged. The wrappers' docs say so, and a test pins
  it for a shader.
- **An entry point or a debug label that is not UTF-8 ends the program on
  macOS.** Metal's backend makes an `NSString` of each unchecked
  (`src/gpu/metal/SDL_gpu_metal.m:897`, `:1301`, `:1323`), and gives Metal the
  missing one, which it does not take. `Device.createShader` and
  `createComputePipeline` fail for such a name on every system.
  `CommandBuffer.insertDebugLabel` and `pushDebugGroup`, which return nothing,
  give Metal "not UTF-8" in its place. The names of resources are properties
  Metal lets be missing. A NULL entry point stands for the backend's own name,
  but Vulkan's compute pipeline passes the NULL on
  (`src/gpu/vulkan/SDL_gpu_vulkan.c:6729`), so `createComputePipeline` refuses
  SPIR-V with none.
- **SDL does not fall back to a lower sample count**, though the header says
  it does (`include/SDL3/SDL_gpu.h:2795`): each backend passes the count on
  (`src/gpu/vulkan/SDL_gpu_vulkan.c:5799`,
  `src/gpu/d3d12/SDL_gpu_d3d12.c:3491`,
  `src/gpu/metal/SDL_gpu_metal.m:1452`).
- **Vulkan's `SDL_GenerateMipmapsForGPUTexture` leaves levels of a texture
  that is not square empty.** It shifts each size without a floor of 1
  (`src/gpu/vulkan/SDL_gpu_vulkan.c:9239-9248`), so once the shorter side
  reaches 0 the blit is empty. D3D12 clamps
  (`src/gpu/d3d12/SDL_gpu_d3d12.c:6561-6570`).
- **On Vulkan `SDL_BeginGPURenderPass` hides a failure.** When the render pass
  or the framebuffer cannot be made, the backend returns with only the error
  set (`src/gpu/vulkan/SDL_gpu_vulkan.c:7995-8010`), and SDL still returns the
  pass.
- **D3D12 and Vulkan reallocate the submitted list on most submits.** Its
  growth test is `count + 1 >= capacity` and the new capacity `count + 1`
  (`src/gpu/d3d12/SDL_gpu_d3d12.c:8082-8088`,
  `src/gpu/vulkan/SDL_gpu_vulkan.c:10769-10775`), so with 3 or more command
  buffers in flight on D3D12, and 15 on Vulkan, every submit reallocates.
- **A missing `debug_mode` property means debug mode on.**
  `SDL_CreateGPUDeviceWithProperties` reads
  `SDL_PROP_GPU_DEVICE_CREATE_DEBUGMODE_BOOLEAN` with a default of true
  (`src/gpu/SDL_gpu.c:724`). `gpu.createDevice` writes false unless the
  caller asks for it.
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
  never reset, even by `SDL_Quit`. `events.register` returns null for
  a block that does not fit, and a test pins it.
- **`SDL_PointInRect` and `SDL_GetRectEnclosingPoints` add without a check.**
  The other functions refuse a rectangle whose far edge an `int` may not hold
  (`src/video/SDL_rect.c`, `SDL_RectCanOverflow`). These two add up `x + w`
  (`include/SDL3/SDL_rect.h`, `src/video/SDL_rect_impl.h:218`), and the second
  the size of what it found (`:290`), which C leaves undefined past an `int`. The
  inline in `src/c/rect.zig` adds in 64 bits. `rect.getEnclosingPoints` cuts the
  far edges of the clip to the greatest `int`, and returns `error.TooLong` for
  points further apart than one.
- **`SDL_TimeToDateTime` is wrong about a time with a part of a second.** On
  Windows `utc_offset` is the time the local fields name, cut to milliseconds,
  less the whole time (`src/time/windows/SDL_systime.c:137-141`), so it is one
  second short east of UTC, and before 1970 at times west of it. Elsewhere SDL
  takes a second off a negative time that has such a part
  (`src/time/unix/SDL_systime.c:165-170`), which overflows in the first second of
  the range and gives a date in 2262. `time.toDateTime` gives SDL the whole second
  and adds the nanoseconds itself, and refuses a time before the first whole one.
- **Asking about an unknown touch device ends touch input on X11, and crashes
  without video.** `SDL_GetTouch` (`src/events/SDL_touch.c:129-141`) calls
  `SDL_GetVideoDevice()->ResetTouch` for an ID it does not know, as one of an
  unplugged device. Only X11 has the function, and it calls `SDL_QuitTouch`
  (`src/video/x11/SDL_x11touch.c:40-44`), which forgets every device and
  destroys the lock of the touch state (`src/events/SDL_touch.c:602-620`).
  The devices come back at the next change of the X server's, and the lock when
  video starts again. Without video `SDL_GetVideoDevice()` is NULL, and it is
  not checked. The public functions that reach it are `SDL_GetTouchDeviceName`,
  `SDL_GetTouchDeviceType` and `SDL_GetTouchFingers`. zplatform's `touch.Id`
  methods look the ID up in `SDL_GetTouchDevices` first, and fail for one that
  is not there.
- **The Windows and GDK entry calls fail elsewhere rather than doing
  nothing.** `SDL_RegisterApp`, `SDL_UnregisterApp` and
  `SDL_GDKSuspendComplete` set "That operation is not supported" on every
  other platform (`src/core/SDL_core_unsupported.c:76-94`); their header
  docs do not say so. `SDL_RegisterApp` returns false; the other two
  return nothing, so only the error string changes.
- **A negative joystick index reads before SDL's arrays.**
  `SDL_GetJoystickAxis`, `SDL_GetJoystickAxisInitialState`,
  `SDL_GetJoystickHat`, `SDL_GetJoystickBall` and `SDL_GetJoystickButton`
  (`src/joystick/SDL_joystick.c:1759`, `:1782`, `:1808`, `:1831`, `:1861`)
  check only `index < count`, on a signed `int`. zplatform's wrappers
  take a `usize`, so a negative index cannot be written.
- **A virtual joystick with 256 inputs of a kind never finishes its update.**
  `VIRTUAL_JoystickUpdate` counts axes, buttons, trackballs and hats with a
  `Uint8` up to a `Uint16` count
  (`src/joystick/virtual/SDL_virtualjoystick.c:728-748`), so a count over 255
  loops for ever once one was set, with the joystick lock held.
  `joystick.attachVirtual` refuses one with `error.TooLong`; a test pins the
  refusal, and an update at 255.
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
- **`SDL_SetGamepadMapping` maps every joystick of the GUID.** Its header doc
  says "the current mapping of a joystick", and it uses the instance ID only to
  read the GUID (`src/joystick/SDL_gamepad.c:2918-2940`):
  `SDL_PrivateAddMappingForGUID` replaces that GUID's one entry, and
  `PopMappingChangeTracking` loads it into every connected joystick of the GUID.
  Two gamepads of one model have one GUID (`include/SDL3/SDL_guid.h:51-54`).
  `gamepad.setMapping`'s doc says so, and a test with two pads pins it.
- **An app's mapping never replaces the user's, and SDL reports it as
  replaced.** `SDL_PrivateAddMappingForGUID` keeps an entry of a higher priority,
  which one from `SDL_HINT_GAMECONTROLLERCONFIG` has, frees the new text and
  still says that the mapping existed. `SDL_AddGamepadMapping` then returns 0, as
  it also does for a mapping its `hint:` field turns off, and
  `SDL_SetGamepadMapping` true. The docs of `gamepad.addMapping` and
  `setMapping` say it, and a test pins it.
- **A mapping with nothing after its name makes SDL read before a memory
  block.** For `GUID,name,` `SDL_PrivateAddMappingForGUID` keeps an empty text
  when the GUID has no CRC, and `CreateMappingString` reads
  `mapping[SDL_strlen(mapping) - 1]` of it (`src/joystick/SDL_gamepad.c:2765`,
  `:2780`), from `SDL_GetGamepadMappings`, `SDL_GetGamepadMapping` and
  `SDL_GetGamepadMappingForGUID`. `SDL_SetGamepadMapping` with NULL stores the same
  empty text. `gamepad.addMapping` and `setMapping` refuse such a mapping,
  the readers of streams and files skip its line, and `setMapping` with null gives
  SDL `*,*,` with this platform's `platform:` field.
- **`SDL_ReloadGamepadMappings` frees the mapping an open gamepad reads.**
  It tracks the open gamepads' mappings (`src/joystick/SDL_gamepad.c:2480-2484`),
  then `SDL_QuitGamepadMappings` frees every mapping, its name and its text
  with it (`:4387-4393`), and `SDL_InitGamepadMappings` loads SDL's
  database again (`:2487`). An open gamepad holds pointers into its
  mapping: `gamepad->mapping` and `gamepad->name`, which is the mapping's
  name (`SDL_PrivateLoadButtonMapping`, `:2003-2005`). On the way out,
  `PopMappingChangeTracking` looks each joystick's mapping up again with
  `create_mapping` false (`:673`), so neither a mapping the app added nor
  the automatic one SDL made for a device (a virtual joystick's, `:2310`)
  comes back. With no new mapping and the gamepad's old pointer still set,
  it takes the "removed" branch (`:681-685`): `SDL_PrivateGamepadRemoved`
  recentres the gamepad and queues `SDL_EVENT_GAMEPAD_REMOVED`, and
  nothing repoints `gamepad->mapping` or `gamepad->name` (only the
  remapped branch, `:686-690`, calls `SDL_PrivateLoadButtonMapping`). The
  gamepad stays open and SDL's own reads of it then read freed memory:
  `SDL_GetGamepadName` compares and copies `gamepad->name` (`:3993-3996`),
  and `SDL_GetGamepadMapping` builds its string from the freed mapping
  (`CreateMappingString`, `:2760`, from `:2908`). Its axis and button reads
  are sound: its bindings are its own copy. The next call that adds or
  creates a mapping for the device (`SDL_IsGamepad` creates the automatic
  one, `:3243`) repairs the pointers through the remapped branch, which
  hides the fault from a test that asks first. A gamepad open but
  disconnected is not in the joystick list the tracker walks, so it is
  never repointed at all. A scratch C program over SDL built by this
  package, linked under Apple clang's AddressSanitizer on 2026-12-21,
  reports `heap-use-after-free` in `SDL_strcmp` from `SDL_GetGamepadName`
  and in `SDL_strlen` from `CreateMappingString`, on memory freed by
  `SDL_QuitGamepadMappings` (`:4390`), for both an app-added and an
  automatic mapping. zplatform's `gamepad.reloadMappings` returns
  `error.GamepadsOpen`, without calling SDL, while a gamepad it opened is
  open (the remedy is close, reload, reopen), and a death test pins the
  raw behaviour over a memory seam that poisons what SDL frees
  (`src/testing/buffer_death.zig`, `gamepad-reload-raw-reads-freed`), so
  that an upstream fix shows.
- **Replacing a mapping frees the name an unplugged gamepad reads.**
  `SDL_PrivateAddMappingForGUID` replaces a mapping in place and frees its
  old name (`src/joystick/SDL_gamepad.c`, "Update existing mapping"), which
  an open gamepad's `name` points to. `PopMappingChangeTracking` then loads
  the new mapping into the open gamepads it finds by the list of
  `SDL_GetJoysticks`, which an unplugged one has left, so
  `SDL_GetGamepadName` on that handle reads freed memory.
  `Gamepad.getName` asks first, under SDL's joystick lock, whether the
  gamepad is connected, and otherwise returns its joystick's name, which is
  the joystick's own copy. Two death tests pin both
  (`gamepad-unplugged-raw-reads-freed` and `gamepad-unplugged-name`). The
  same function sends `SDL_EVENT_GAMEPAD_REMAPPED` for each gamepad before it
  loads the next, so an event watch that asks a second open gamepad of the
  same GUID for its name reads the freed one too; `gamepad.addMapping`'s doc
  says not to.
- **A joystick's and a gamepad's name by ID is one string for every
  thread.** `SDL_GetJoystickNameForID` and `SDL_GetGamepadNameForID` return
  the string in a table of names by ID (`SDL_UpdateJoystickNameForID`,
  `src/joystick/SDL_joystick.c:1001`; `SDL_UpdateGamepadNameForID`,
  `src/joystick/SDL_gamepad.c:377`), where the other device strings are
  copies for the calling thread (`SDL_GetPersistentString`). A call that finds
  another name, as after `SDL_SetGamepadMapping`, frees the string an
  earlier call returned, on any thread, and so does the end of the joystick
  or gamepad subsystem. `joystick.Id.getName` and `gamepad.getNameForId`
  copy it under SDL's joystick lock and give the caller the copy; a test of
  each holds it.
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
- **A device stream ends with audio, whatever its property says.**
  `SDL_QuitAudio` destroys a stream from `SDL_OpenAudioDeviceStream` even with
  `SDL_PROP_AUDIOSTREAM_AUTO_CLEANUP_BOOLEAN` set to false
  (`src/audio/SDL_audio.c:1131`, `simplified`), as its header says, so the
  handle is gone then. `getProperties`'s doc says it for each type of stream,
  and a test pins both.
- **Unbinding a device stream half unbinds it.** `SDL_UnbindAudioStreams`
  means to ignore a stream from `SDL_OpenAudioDeviceStream`
  (`src/audio/SDL_audio.c:2190-2191`, "Just ignore them"), but its last
  loop clears every stream's `bound_device` all the same (`:2207-2211`).
  The stream stays in its device's list, so the device's thread goes on
  reading it, while `SDL_GetAudioStreamDevice` reports it unbound; then
  `SDL_DestroyAudioStream`, finding no device, skips the close that would
  take it out of the list (`src/audio/SDL_audiocvt.c:1524-1532`) and frees
  it under the running device. zplatform's `openDeviceStream` returns an
  `audio.DeviceStream`, a type of its own with no `unbind`, which neither
  `Device.bindStream`, `bindStreams` nor `unbindStreams` takes, so the
  misuse does not compile (the build's `device-stream-misuse-*` checks);
  a test pins the half unbind through the raw layer, closing the device
  before destroying the stream.
- **Unbinding a stream listed twice keeps its device locked.**
  `SDL_UnbindAudioStreams` locks the device of each stream listed
  (`src/audio/SDL_audio.c:2173`), and unlocks it through the stream's
  `bound_device`, which the first unlock clears (`:2210-2215`): the second is
  skipped, the calling thread keeps the device's recursive lock, and the
  device's thread and every other caller wait for good. `audio.unbindStreams`
  gives SDL each stream once.
- **Binding a bound stream trips one of SDL's own assertions.**
  `SDL_BindAudioStreams` checks each stream with
  `SDL_assert((stream->bound_device == NULL) == ((stream->prev_binding == NULL) || (stream->next_binding == NULL)))`
  (`src/audio/SDL_audio.c:2091`), which is false for any bound stream at
  either end of its device's list, before it fails the call with "Stream
  #%d is already bound". With `SDL_assert` compiled in (SDL built
  without optimisation) the documented failure first raises the
  assertion prompt. zplatform's `Device.bindStream` and `bindStreams`
  read each stream's device first (`SDL_GetAudioStreamDevice`) and return
  `error.AlreadyBound` without calling SDL.
- **Binding one stream twice in one call links it to itself.**
  `SDL_BindAudioStreams` checks each stream for a device before it chains
  any (`src/audio/SDL_audio.c:2084-2110`), so a stream listed twice passes
  both checks; chaining the second entry then sets its `next_binding` to
  the list's head, which the first entry made the stream itself
  (`:2125-2131`), and the device's thread would walk the list forever.
  Read from the source, not run, since the run would hang. zplatform's
  `bindStreams` returns `error.AlreadyBound` for a stream listed twice.
- **A planar put's length can wrap.** `SDL_PutAudioStreamPlanarData`
  computes `SDL_AUDIO_FRAMESIZE(spec) * num_samples` in an `int`
  (`src/audio/SDL_audiocvt.c:1019`) and interleaves that many bytes into a
  block of that size, so a large `num_samples` wraps the length and
  overflows the block. On a mono stream it reads `channel_buffers[0]`
  whatever `num_channels` is, 0 included (`:1013-1014`). zplatform's
  `putPlanarSamples` refuses a count whose bytes at the widest frame pass
  an `int`, and always passes eight channel pointers, padded with null.
- **An opened device's format has a floor.** `OpenPhysicalAudioDevice`
  raises the format asked for to 16-bit samples, two playback channels or
  one recording channel, and 44,100 Hz (`src/audio/SDL_audio.c:1847-1854`),
  so that one app's low request does not set the hardware for every later
  one. `SDL_OpenAudioDevice`'s doc calls the spec a request but not this.
  `audio.DeviceId.open`'s doc says so, and the disk driver test reads the
  floor back.
- **A no-copy buffer outlives its last read.** SDL releases a
  `SDL_PutAudioStreamDataNoCopy` buffer when a read moves past its track
  (`src/audio/SDL_audioqueue.c`, `ReadFromAudioQueue`) or a flushed track
  is popped (`src/audio/SDL_audiocvt.c:1410`), not when its last byte is
  read: the callback waits for data put after it, a flush, a clear or the
  stream's end. A test pins each.
- **A resampling stream holds input back until flushed.** A stream whose
  rates differ keeps the last frames it was given for the resampler's
  look-ahead, so `SDL_GetAudioStreamQueued` stays above 0 after a device
  has drained everything it could until `SDL_FlushAudioStream`.
- **Smaller audio stream surprises.** `SDL_GetAudioStreamDevice` sets an
  error ("Audio stream not bound to an audio device") for an unbound
  stream, its normal answer (`src/audio/SDL_audio.c:2239`).
  `SDL_SetAudioStreamFormat` quietly ignores the end a bound device sets
  (`src/audio/SDL_audiocvt.c:602-609`). The channel-map setters fail when
  the count is not the stream's channel count even to reset the map with
  NULL (`:642-643`), and treat the identity map as NULL, so it reads back
  as no map. `SDL_GetAudioStreamFormat` copies both specs, then fails if
  either is unset.
- **A camera allocates on its thread for every frame.** SDL's camera
  thread sets each frame's `SDL_PROP_SURFACE_ROTATION_FLOAT`
  (`src/camera/SDL_camera.c:932`), and setting a property allocates the
  property and a copy of its name every time (`src/SDL_properties.c:454`,
  `:343`), freeing the previous pair. The app's thread allocates nothing to
  acquire or release a frame.
- **Audio streams and cameras are not object-checked.** Every
  `SDL_audiocvt.c` stream function and every `SDL_camera.c` function that
  takes an `SDL_Camera *` checks it only for NULL, so a destroyed or closed
  one is a use after free, not an error. The ID-based calls (devices by
  `SDL_AudioDeviceID`, cameras by `SDL_CameraID`) look the ID up and fail.
- **SDL's dummy camera driver has no camera.** It lists none and opens
  none (`src/camera/dummy/SDL_camera_dummy.c`), and no virtual camera
  exists, so no frame can be captured headless.
- **`SDL_SaveFile_IO` can write the wrong bytes and return true.** Its loop
  goes on from the last write's count, not from the total
  (`src/io/SDL_iostream.c:1350`): right after one short write, wrong after a
  second, and back at byte 0 after a wait. It also drops `SDL_CloseIO`'s
  result (`:1369`), where a buffered file's full disk first shows.
  `SDL_SaveFile` inherits both. On Windows, where a write's size is cut to
  32 bits (`:296`), it writes the wrong bytes for data of more than 4 GiB,
  and for a multiple of 4 GiB it writes nothing and never returns.
  `iostream.saveFileIo` does the loop itself and leaves the close to the
  caller, and `saveFile` reports its own; a test pins SDL's behaviour, so that a fix shows.
- **`SDL_LoadFile_IO` returns a part as the whole.** A read that fails midway
  ends its loop, and it returns what it had with no failure; the stream's
  status says so only while the stream is open, which it is not after
  `closeio` or `SDL_LoadFile`. `iostream.loadFileIo` has SDL leave the stream
  open, and checks the status. A test pins it.
  `SDL_AddGamepadMappingsFromIO` loads this way
  (`src/joystick/SDL_gamepad.c:2420`), so it adds the mappings before a failed
  read and reports nothing: So does `SDL_AddGamepadMappingsFromFile`, which
  calls it (`:2467-2470`). `gamepad.addMappingsFromIo` and
  `addMappingsFromFile` load the whole text first, with `iostream.loadFileIo`
  and `loadFile`, and give SDL that.
- **`SDL_LoadFile_IO` can wait for ever.** It waits while the status is
  `SDL_IO_STATUS_NOT_READY` (`src/io/SDL_iostream.c:1300`), and a read of no
  bytes leaves an earlier status in place (`:1452`), so an empty stream
  whose last transfer was not ready never returns. `iostream.loadFileIo`
  refuses it with `error.NotReady`. A file whose size the system reports as
  0 though it has contents loads as empty.
- **Windows cuts a transfer to 32 bits.** `windows_file_read` and
  `windows_file_write` cast the size to a `DWORD`
  (`src/io/SDL_iostream.c:248`, `:296`): a read of a whole multiple of 4 GiB
  reports the end of the file, and an async one completes with no bytes.
  `IoStream.read` and `write` pass at most 1 GiB (`iostream.max_transfer`).
  `loadFileIo` refuses a file there when more is left to read than
  `SDL_LoadFile_IO` gets before it asks for such a multiple, which is any
  whole file of 4 GiB or more. `asyncio.File.read` and `File.write` refuse a
  size past 32 bits there with `error.TooLong`; `asyncio.Queue.loadFile`
  cannot know it beforehand, and its doc says to read such a file in parts.
- **A Windows file gives its last bytes without saying it ended.**
  `windows_file_read` sets the end status only when a read gets nothing
  (`src/io/SDL_iostream.c:239`), where the other backends set a status with
  every short read, so `SDL_ReadU32LE` over the last 2 bytes of a file fails
  with the stream still ready. `IoStream.readInt` then reads one byte more to
  learn the reason. A test pins it over a stream that ends so, and one over a
  file.
- **A failed read on Windows loses SDL's read-ahead.** `windows_file_read`
  copies what it had buffered, and returns 0 when the read after it fails
  (`src/io/SDL_iostream.c:238`, `:262`, both marked FIXME). A process's pipe
  fails so whenever it is empty, and once the process has ended, which reads
  as the end of the stream. `src/windows_pipe.zig` asks Windows first what is
  in the pipe, and reads an empty one a byte at a time, which SDL answers
  either from its buffer or from the pipe, never both. Of a pipe opened to
  block it reads one byte then, since the next might wait. `IoStream.read`,
  `iostream.loadFileIo` and `Process.read` read through it, the last two in
  place of `SDL_LoadFile_IO` and `SDL_ReadProcess`. Tests in
  `process_test.zig` hold it on Windows. What SDL itself reads from a pipe
  after a small `read` (`SDL_LoadBMP_IO`, `SDL_ReadU32LE`) can still lose the
  bytes, and so can a disk file whose read fails, which `IoStream.read`
  reports; its doc says both.
- **Taking a dynamic stream's memory leaves the stream using it.** Clearing
  `SDL_PROP_IOSTREAM_DYNAMIC_MEMORY_POINTER`, as SDL's header says to,
  makes only the close skip the free: a later write still goes to, and
  reallocates, the block (`src/io/SDL_iostream.c:1142`).
  `iostream.DynamicMem.take` detaches and closes in one call. Also, when
  setting the property fails after the reallocation (`:1153`, out of
  memory), it keeps the freed address, which the close frees again; the
  package cannot see that, and `DynamicMem`'s doc says not to use a stream
  whose write failed so.
- **A memory stream's seek adds before it checks.** `mem_seek` clamps
  `base + offset` after computing it (`src/io/SDL_iostream.c:790`), so an
  offset large enough to wrap lands at the wrong end. `IoStream.seek` says
  to check an offset read from a file.
- **An update stream needs a step between a read and a write.** On Linux
  and macOS a file stream is a `FILE`. C requires a seek or a flush before a
  read that follows a write, and a seek, for which a flush does not do,
  before a write that follows a read short of the end. SDL adds neither, and
  skips a seek of 0 from the current position (`src/io/SDL_iostream.c:642`),
  which therefore does not count.
- **Some streams fail to flush with nothing wrong.** For a pipe opened by its
  path, `stdio_flush` reports the EINVAL that a pipe answers a sync with
  (`src/io/SDL_iostream.c:711`), which `fd_flush` forgives (`:513`). On
  Windows a file open only for reading fails too, since `FlushFileBuffers`
  needs write access (`:306-313`): `asyncio.File.close` says to pass `flush`
  only for a file open to writing.
- **Android reads a freed path.** On the "is a directory" failure
  `SDL_IOFromFile` formats the path it freed four lines before
  (`src/io/SDL_iostream.c:921`, `:925`). SDL's message is garbage; no
  wrapper can prevent it.
- **Closing an async file on another queue frees that queue too early.**
  `SDL_CloseAsyncIO` holds the close back while the file has other tasks
  (`src/io/SDL_asyncio.c:176-188`) and does not count it on the queue it was
  given. Destroying that queue then frees it, and collecting the file's last
  outcome from the first queue hands it the close (`:233-236`), a use after
  free. zplatform's `asyncio.File` carries one queue for all its tasks.
- **An async file's size call moves the position its tasks share.**
  `SDL_GetAsyncIOSize` takes no lock on the generic backend
  (`src/io/generic/SDL_asyncio_generic.c:271-275`), and a stream with no size
  function of its own, as on Linux and macOS, is measured by seeking to its
  end and back (`src/io/SDL_iostream.c:1404-1414`). A task running then may
  read or write at the wrong offset and report success. `File.getSize` says
  to call it with no task under way, and from one thread at a time: two
  calls at once move the position for each other.
- **An async file's size is read from a freed stream once it is closing.**
  `SDL_ReadAsyncIO` and `SDL_WriteAsyncIO` refuse a closing file
  (`src/io/SDL_asyncio.c:121-124`), but `SDL_GetAsyncIOSize` does not look.
  Between the worker's `SDL_CloseIO`
  (`src/io/generic/SDL_asyncio_generic.c:83`) and the collection of the
  close's outcome it uses a freed `SDL_IOStream`. `File.close` marks the
  `File`, and any later call on it stops the program; death tests pin it.
- **An async write's failure can land on another task.** Each task starts
  with a seek (`src/io/generic/SDL_asyncio_generic.c:85`), and on Linux and
  macOS that `fseek` is what writes out the C library's buffer
  (`src/io/SDL_iostream.c:644`). When it fails, the next task is the
  `SDL_ASYNCIO_FAILURE`, and the write before it was already
  `SDL_ASYNCIO_COMPLETE`; the close may succeed after. `asyncio`'s doc says
  a file is saved only when all its outcomes are complete.
- **A failed async read marks the file.** `stdio_read` asks `ferror`
  (`src/io/SDL_iostream.c:660-667`), and nothing clears it, so a later read
  that stops at the end of the file is a failure too. `File.read` says so.
- **On Windows an async read across the end of a file fails.**
  `windows_file_read` returns a short count and sets no status
  (`src/io/SDL_iostream.c:199-265`); the generic backend asserts that a
  short read has one, and reports `SDL_ASYNCIO_FAILURE`
  (`src/io/generic/SDL_asyncio_generic.c:92-100`). The header documents such
  a read as complete, and it is on Linux and macOS. `File.read` cuts the
  request to the file's size on Windows.
- **Async outcomes come newest first.** `SDL_GetAsyncIOResult` says
  "in order of completion"; the generic backend starts tasks and hands out
  results from the head of its lists, where it also puts new ones
  (`src/io/generic/SDL_asyncio_generic.c:58`, `:124`, `:190`, `:321`).
- **Async outcomes carry no reason.** A failed task's message is set on the
  worker's thread, where the program cannot read it. `asyncio.Result.failure`
  says so.
- **A loaded file's close reads as "no result".** `SDL_LoadFileAsync` closes
  its file with a task of its own, and `SDL_GetAsyncIOResult` and
  `SDL_WaitAsyncIOResult` return false when they collect it
  (`src/io/SDL_asyncio.c:247-248`), even with other results ready or a wait
  without end. A test pins it.
- **A short async load leaves bytes unset.** `SDL_LoadFileAsync` puts its 0
  after the size it asked for, not after what was read
  (`src/io/SDL_asyncio.c:328-331`). `asyncio.Load.data` ends at what was
  read, with a 0 written there.
- **An async queue destroyed after `SDL_Quit` can wait for ever.**
  `SDL_Quit` ends the generic backend's workers
  (`src/io/generic/SDL_asyncio_generic.c:233-266`). A close still held back
  for its file's outcomes is then queued with nothing to run it, and
  `SDL_DestroyAsyncIOQueue` waits for it (`src/io/SDL_asyncio.c:284-303`).
  Destroy queues before `zplatform.quit`.
- **`SDL_ReadProcess` hides failures in its exit code.** It gives -1 when
  its wait fails, the code of a process ended by signal 1 on POSIX, and a
  read that broke off looks like the end of the output
  (`src/process/SDL_process.c:90-117`, `src/io/SDL_iostream.c:1249-1318`).
  `Process.read` asks `SDL_WaitProcess` for the code instead.
- **A signal ends SDL's wait for a child.** `waitpid` is not tried again on
  `EINTR` (`src/process/posix/SDL_posixprocess.c:485-494`), in
  `SDL_ReadProcess` too, which does not say so. `Process.read` waits again,
  so that the output it read is not lost; `Process.wait` reports it.
- **Processes started at once inherit each other's pipes.** On Windows SDL
  makes both ends of a pipe inheritable and keeps the child's end so until
  the child has started
  (`src/process/windows/SDL_windowsprocess.c:341-354`, `:467`, `:508-516`).
  On POSIX a pipe is inheritable between `pipe` and `fcntl`
  (`src/process/posix/SDL_posixprocess.c:93-99`). Another process started
  in between keeps the pipe open, and `SDL_ReadProcess` waits for it too.
  zplatform starts processes one at a time; it cannot hold back those
  started by other code.
- **Processes outlive `SDL_Quit` badly.** It destroys every properties group
  (`src/SDL.c:747`), and `SDL_DestroyProcess` finds a process's streams
  through its group (`src/process/posix/SDL_posixprocess.c:514-534`), so
  their pipes stay open. Destroy processes before `zplatform.quit`.
- **`SDL_WaitProcess` returns false for "running" and for "failed".** It
  clears the message for a running child but not for a background one
  (`src/process/posix/SDL_posixprocess.c:477-481`, `:497-500`).
  `Process.poll` clears it first and reads it after.
- **Destroying a running process leaves a zombie on POSIX.**
  `SDL_DestroyProcess` tries one wait that does not block
  (`src/process/SDL_process.c:196-199`) and forgets the child.
- **The first process with a pipe, or in the background, ignores `SIGPIPE`
  for the whole program**, when it had the default action
  (`src/process/posix/SDL_posixprocess.c:76-102`, `:345`). It does so before
  the spawn, so that child inherits it as well.
- **A background process that changes user reads as ended.** SDL asks
  `kill(pid, 0)` on POSIX and takes any failure for the end, `EPERM` too
  (`src/process/posix/SDL_posixprocess.c:471-483`).
- **`SDL_KillProcess` without force may signal the caller on Windows.** It
  sends Ctrl+Break to the child's ID as a process group
  (`src/process/windows/SDL_windowsprocess.c:557`), and SDL does not start
  the child as a group (`:285`). `Process.kill` says so.
- **A process's output given to another as its input stays non-blocking on
  POSIX** (`src/process/posix/SDL_posixprocess.c:64`, `:240-247`), so the
  second child's read fails while the pipe is empty. Windows resets the mode
  (`src/process/windows/SDL_windowsprocess.c:77-83`).
- **Windows arguments with runs of backslashes are quoted wrongly.**
  `join_arguments` does not double every backslash of a run before a `"` or
  before the closing quote
  (`src/process/windows/SDL_windowsprocess.c:121-124`, `:170-175`), and does
  not escape `%` for a `.bat` or `.cmd` file. For such a file it also puts
  `^` before spaces and `& | < > ^` inside the quotes it adds (`:157-158`,
  `:176-191`), where `cmd.exe` keeps the `^`. `process.Options.args` says
  what not to pass.
- **An empty command line replaces the arguments on Windows**, and then
  fails (`src/process/windows/SDL_windowsprocess.c:299`).
  `Options.cmdline` treats an empty one as none.
- **Faults in the async backends zplatform does not build.** For a program
  that replaces SDL with its own build: a failed submit leaves the prepared
  ring entry pointing at a freed task
  (`src/io/io_uring/SDL_asyncio_liburing.c:194`,
  `src/io/windows/SDL_asyncio_windows_ioring.c:149-153`,
  `src/io/SDL_asyncio.c:131-137`); after `SDL_Quit` the function table is
  zeroed and still called (`SDL_asyncio_liburing.c:104-111`,
  `SDL_asyncio_windows_ioring.c:86-93`); and IoRing takes
  `INVALID_HANDLE_VALUE` for an open file (`:491-495`).
- **A file copied onto itself is emptied.** `SDL_CopyFile` off Windows opens
  the source for reading and then the target for writing, which truncates it,
  copies nothing and returns true
  (`src/filesystem/posix/SDL_sysfsops.c:241-273`). On Windows SDL leaves it to
  the system's `CopyFileExW` (`src/filesystem/windows/SDL_sysfsops.c:169`). A
  storage's copy goes the same way. zplatform's `copyFile`s return
  `error.SamePath` for two spellings of one path that need no look at the
  disk: other separators, and `.` parts. A link, a `..`, an absolute path
  beside a relative one, and a name in another case or Unicode form are the
  caller's to avoid, and the doc says so. A test pins the raw behaviour.
- **A case-insensitive glob uses one string's length in another.**
  `GlobDirectoryCallback` folds the case of an entry's full path and then
  skips `basedirlen` bytes of it, the length of the path before folding
  (`src/filesystem/SDL_filesystem.c:331`). 129 code points fold to UTF-8 of
  another length (the Kelvin sign takes 3 bytes, its folding 1): in the
  directory's path they make the glob match the wrong part, and, where
  folding shrinks it, read past the end of a buffer cut to size (`:281`).
  Folding also reads up to two bytes past the end of a string that ends
  inside a UTF-8 sequence, since `SDL_StepUTF8` without a length assumes
  four (`src/stdlib/SDL_string.c:224-241`, `:262`). Before SDL is asked,
  `globDirectory` refuses a path whose length changes
  (`error.FoldChangesLength`), and a path that is not UTF-8 or a pattern that
  ends inside a sequence (`error.InvalidUtf8`). A file name on disk that ends
  inside a sequence, possible on Linux, still reaches SDL, and the doc says
  so.
- **Path information on Windows is the link's, not its target's.**
  `GetFileAttributesExW` (`src/filesystem/windows/SDL_sysfsops.c:210`) does
  not follow a symbolic link: one to a file has size 0, and one that leads
  nowhere exists. Elsewhere SDL calls `stat`. A storage's file size comes
  from the same call, so a storage cannot read a file through a link there. A
  file marked offline is `SDL_PATHTYPE_OTHER` (`:219`). The docs of
  `getPathInfo`, `PathType` and `Storage.getFileSize` say so.
- **A glob of a storage's root depends on the backend's word for it.** The
  glob skips one byte of each entry's path when it is given "/", and none
  for "" (`src/filesystem/SDL_filesystem.c:432`). SDL's own backend calls
  the root "" in its entries (`src/storage/generic/SDL_genericstorage.c:65`),
  so "/" costs every result its first letter; the Steam one calls it "/"
  (`src/storage/steam/SDL_steamstorage.c:83-107`, `:118`), so with "" no pattern
  matches anything. `Storage.globDirectory` looks at the root's first entry
  to learn which it is, and `Storage.enumerateDirectory` always reports "".
- **A storage read cut short succeeds.** `SDL_ReadStorageFile` asks for the
  file's exact size, but the generic backend checks only that it read as
  much as it was asked for (`src/storage/generic/SDL_genericstorage.c:130`),
  so a short buffer gets the file's start and true. `Storage.readFile` asks
  for the size first and returns `error.WrongLength`.
- **A storage write does not report its last flush.** The generic backend
  ignores `SDL_CloseIO`'s result
  (`src/storage/generic/SDL_genericstorage.c:157-162`), where buffered bytes
  reach the disk, so a full disk can look like a success. The doc of
  `Storage.writeFile` says so.
- **Closing a storage frees it even when it fails**
  (`src/storage/SDL_storage.c:204-215`). `Storage.close` returns the error and
  says the handle is gone.
- **A storage's space of 0 is full or a failure**, and only the message
  tells (`src/storage/SDL_storage.c:416`); the generic backend's unknown is
  the largest `Uint64` (`src/storage/generic/SDL_genericstorage.c:226-230`).
  `Storage.getSpaceRemaining` clears the message first, and returns null for
  unknown.
- **Opening a title or user storage hides why it failed.** SDL replaces the
  backend's message with "No available ... storage driver"
  (`src/storage/SDL_storage.c:121-129`, `:165-173`).
- **An enumeration ends quietly on a read error.** `readdir` and
  `FindNextFile` failing look like the end
  (`src/filesystem/posix/SDL_sysfsops.c:104`,
  `src/filesystem/windows/SDL_sysfsops.c:99`), and `SDL_ENUM_FAILURE` from
  the callback returns false with no message (`:116`, `:105`). A Zig error
  the callback returns comes back as itself instead.
- **Smaller filesystem surprises.** `SDL_PathInfo.create_time` is `st_ctime`
  off Windows, the last status change
  (`src/filesystem/posix/SDL_sysfsops.c:389`, `:394`). `SDL_GetBasePath`
  returns NULL without a message when `/proc` cannot say
  (`src/filesystem/unix/SDL_sysfilesystem.c:243-246`) or the bundle has no
  path (`src/filesystem/cocoa/SDL_sysfilesystem.m:54-62`). The unix
  `SDL_GetPrefPath` takes an `XDG_DATA_HOME` that is set but empty as a
  path, reads the byte before it, and makes the directory at the root
  (`src/filesystem/unix/SDL_sysfilesystem.c:283-304`); the Cocoa one ignores
  a failure to create it (`src/filesystem/cocoa/SDL_sysfilesystem.m:131-135`).
  `SDL_FOLDER_TEMPLATES`, which SDL's header lists for macOS, fails there
  (`:201-203`).
- **Destroying a file dialog's parent is not refused.** On macOS SDL calls
  `Cocoa_SetWindowHasModalDialog` on the parent once the callback has
  returned (`src/dialog/cocoa/SDL_cocoadialog.m:206`), which writes through
  `window->internal` (`src/video/cocoa/SDL_cocoawindow.m:454-458`) whether or
  not the window still exists: destroying it while the dialog is open, or
  inside the callback, is a use after free. On Windows the dialog's thread
  looks the parent up (`src/dialog/windows/SDL_windowsdialog.c:622`, `:817`,
  `:1086`), which races with a destruction. On Linux both dialogs read it
  only before `SDL_Show*Dialog` returns. Destroying a window destroys its
  children too (`src/video/SDL_video.c:4525`), so a window above the parent
  is the same. `Window.destroy` stops the program instead, in every build.
  `SDL_QuitSubSystem` destroys windows without passing there.
- **An empty dialog filter pattern reads out of bounds.** SDL's check reads
  `list[strlen(list) - 1]` (`src/dialog/SDL_dialog_utils.c:261`), and follows
  a NULL pattern or name. The `show` functions return `error.EmptyFilter`.
- **A dialog's callback may never come.** The Linux portal drops an answer it
  cannot parse (`src/dialog/unix/SDL_portaldialog.c:297`); misses one that
  arrives before it listens, as its own comment says (`:539-543`); and loses
  one still to come when SDL quits, which closes the connection
  (`src/SDL.c:723`, `src/core/linux/SDL_dbus.c:192-222`). It reports some
  failures with no message (`:196`), and waits for the portal's reply with no
  limit before `SDL_Show*Dialog` returns (`:482`). `SDL_Show*Dialog` also
  ignores a failure to create its property group
  (`src/dialog/SDL_dialog.c:76`), and shows a dialog without its options;
  the `dialog` functions return an error.
- **Starting a thread makes the caller SDL's main thread.**
  `SDL_CreateThreadWithPropertiesRuntime` calls `SDL_InitMainThread`
  (`src/thread/SDL_thread.c:377`), which records the calling thread as the
  main one when none is recorded (`src/SDL.c:296-299`), and nothing ever
  resets it. So where another thread than the program's main one starts a
  thread before `SDL_Init`, `SDL_IsMainThread` is false on the real one, and
  with SDL's assertions on, starting video there fails one on macOS
  (`src/SDL.c:405-407`). SDL's own threads do the same: the first timer
  (`src/timer/SDL_timer.c:230`), the asynchronous I/O pool
  (`src/io/generic/SDL_asyncio_generic.c:169`), the file dialogs of Windows
  and Zenity, and on Linux `SDL_hid_init`, for libusb's events
  (`src/hidapi/libusb/hid.c:688`). `thread.create`, `timer.add`,
  `asyncio.Queue.create`, `hid.init` and the `dialog` functions fail with
  `error.MainNotReady` until SDL has its main thread.
- **The lookup of a thread's handle can be turned off.** With
  `SDL_HINT_INVALID_PARAM_CHECKS` at "0" or "1", `SDL_ObjectValid` is true
  for every pointer but NULL (`src/SDL_utils.c:184-199`,
  `src/SDL_utils_c.h:89-91`), and each call on an ended `SDL_Thread` uses
  freed memory. `SDL_SetObjectValid` also reports nothing when it has no
  memory for the record (`src/SDL_utils.c:216-227`), which leaves a running
  thread SDL does not know. `Thread`'s doc says both.
- **Freeing a thread's storage leaves its slots pointing at freed memory.**
  `SDL_CleanupTLS` runs each slot's destructor over the storage and clears
  none of them (`src/thread/SDL_thread.c:130-138`). SDL's error message is
  one of the slots (`:275-317`), so a destructor of a later slot that sets
  or reads the message uses the freed buffer. A destructor that calls
  `SDL_SetTLS` for a slot past the storage's end reallocates it (`:102`)
  under the loop, which then reads the old block and frees it again
  (`:138`); one that calls `SDL_CleanupTLS` runs every destructor again.
  In a `thread.Tls` value's `cleanup`, `cleanupTls` and a `set` on a slot
  the thread has no value in stop the program. SDL does not say whether the
  storage has room for the slot, so a `set` that would have fitted stops it
  too. Reading a slot, and replacing or removing its value, work.
- **`SDL_CleanupTLS` calls a destructor for a NULL value.**
  `src/thread/SDL_thread.c:133-134` tests the destructor alone, where
  pthreads skip a NULL value. `Tls.set(null)` passes no destructor.
- **`SDL_CreateThread` can start a thread with a NULL context.**
  `SDL_CreateThreadRuntime` ignores the result of each property it sets
  (`src/thread/SDL_thread.c:419-424`), so when memory runs out between them
  the thread runs with `userdata` NULL. `thread.create` sets the properties
  itself and checks each.
- **A stack size the system refuses is dropped in silence.**
  `pthread_attr_setstacksize`'s result is ignored
  (`src/thread/pthread/SDL_systhread.c:111`), and Windows cuts the size to
  an `unsigned int` (`src/thread/windows/SDL_systhread.c:77`). The first is
  in `CreateOptions.stack_size`'s doc; the second is `error.TooLong`.
- **A thread that waits for itself frees its own record.** `pthread_join`
  refuses, its result is ignored
  (`src/thread/pthread/SDL_systhread.c:289`), and `SDL_WaitThread` frees the
  thread it runs on (`src/thread/SDL_thread.c:482-484`), whose end then
  writes to it (`:339-345`). On Windows and with musl the wait never ends.
  `Thread.wait` stops the program instead.
- **`SDL_Quit` forgets running threads.** It invalidates every object
  (`src/SDL.c:733`, `src/SDL_utils.c:294`), after which `SDL_WaitThread`
  returns -1 at once for a thread that still runs
  (`src/thread/SDL_thread.c:471-476`). `Thread.wait` stops the program for a
  handle SDL does not know, as long as SDL looks (see above).
- **`SDL_THREAD_DETACHED` is seen only during a detach.**
  `SDL_DetachThread` invalidates the handle first
  (`src/thread/SDL_thread.c:509`), so once it returns the state is
  `SDL_THREAD_UNKNOWN`.
- **`SDL_WaitCondition` hides a wait that did not happen.** On Windows a
  mutex held twice, or not by the caller, returns false at once with the
  mutex still held (`src/thread/windows/SDL_syscond_cv.c:113-116`), and
  `SDL_WaitCondition` drops the result (`src/thread/SDL_thread.c:552`), so
  the loop around it spins. `Condition.wait` makes the same wait with
  `SDL_WaitConditionTimeout(-1)` and stops the program on false. A timed
  wait's false cannot be told from a timeout, and its doc says so.
  `SDL_WaitSemaphore` drops the result in the same way (`:528-531`), and
  Windows can answer false with nothing taken
  (`src/thread/windows/SDL_syssem.c:119-121`, `:254-255`): `Semaphore.wait`
  checks it too.
- **A wait with a mutex that is not held returns at once.** Pthreads that
  report it answer `EPERM`, which SDL turns into true, "not a timeout"
  (`src/thread/pthread/SDL_syscond.c:137-139`); Windows answers false.
- **A semaphore past its most goes wrong in silence.** On macOS its `Uint32`
  wraps to 0 (`src/thread/generic/SDL_syssem.c:179`), and Windows' kernel
  semaphores stop at 32,768 (`src/thread/windows/SDL_syssem.c:212`).
- **A contended spinlock allocates on Windows.** After 32 tries
  `SDL_LockSpinlock` calls `SDL_Delay(0)`
  (`src/atomic/SDL_spinlock.c:155-161`), and a thread's first delay there
  makes a timer and stores it with `SDL_SetTLS`
  (`src/timer/windows/SDL_systimer.c:84-122`). A spinlock that guards SDL's
  own allocator comes back to itself. `SpinLock.lock`'s doc says so.
- **Resetting the log priorities can deadlock with the logging hint.**
  `SDL_ResetLogPriorities` takes the log's lock and then reads the
  `SDL_LOGGING` hint, which takes the hints' (`src/SDL_log.c:380-392`,
  `src/SDL_hints.c:268`). Setting, resetting or first watching that hint takes
  the hints' lock and calls the log's watcher, which resets the priorities
  (`src/SDL_hints.c:123-136`, `src/SDL_log.c:127-130`). One thread in each
  waits for the other for ever. `log.resetPriorities`' doc says so.
- **The program's first call to SDL is not ordered with another thread's.**
  It fills the table every SDL function is called through, under a spinlock
  that only calls still going through the table's first entries take
  (`src/dynapi/SDL_dynapi.c:571-595`). A second thread that calls SDL meanwhile
  reads its entry with nothing between the two, which ThreadSanitizer reports.
  Each entry is one pointer, and either value of it works. One call to SDL
  before the first thread starts avoids it.
- **Asking a HID device for its info again loses the last answer's strings.**
  `CopyHIDDeviceInfo` writes new copies of the path, the serial number and
  the names over those in the device's record (`src/hidapi/SDL_hidapi.c:1103`),
  and `DeleteHIDDeviceWrapper` frees only the last (`:1074`).
  `hid.Device.getDeviceInfo` asks once and keeps the record's address in the
  device's properties, which end with it.
- **HIDAPI's reports are read before their length.** On macOS and through
  libusb, `hid_get_feature_report` and `hid_get_input_report` read the
  report ID at `data[0]`, and for an ID of 0 take 1 from the length, without
  asking whether there is one byte (`src/hidapi/mac/hid.c:1199`,
  `src/hidapi/libusb/hid.c:1970`); libusb's `hid_send_feature_report` does
  the same (`:1939`). For an empty buffer the length wraps. `hid.Device`
  asserts at least the ID in all three, in every build; death tests hold it.
- **HIDAPI's feature report on Linux passes its buffer by a byte.** For a
  Valve controller over Bluetooth `hid_get_feature_report` takes a second copy of
  the report ID out of what it read, or puts a missing one in, by moving the
  report one byte (`src/hidapi/linux/hid.c:1326`, `:1328-1330`). For a report as
  long as the buffer the first reads a byte past it, and the second writes one
  and returns one more than the length. `hid.Device.getFeatureReport` gives SDL
  memory with a byte to spare there, and returns no more than the buffer
  holds. Read from source: no such controller has been tried, and no test
  reaches it.
- **HIDAPI's libusb thread shares plain variables with the others.** On Linux
  `SDL_hid_exit` stops it by setting `shutdown_event_thread`, an `int` the
  thread's loop reads with no lock (`src/hidapi/libusb/hid.c:648`, `:669`,
  `:693`), which ThreadSanitizer reports. It does stop: the loop calls libusb
  each time round, so it reads the variable again, and SDL wakes it after
  setting it. That thread also counts each device that comes or goes in
  `m_unDeviceChangeCounter` (`hid.c:655`, `:658`), which
  `SDL_hid_device_change_count` reads and may write on the caller's
  (`src/hidapi/SDL_hidapi.c:1331-1335`).
- **HIDAPI's iOS read neither waits nor bounds.** On iOS and tvOS
  `hid_read_timeout` logs a timeout other than 0 and returns at once
  (`src/hidapi/ios/hid.m:1116-1136`), and it drops `length`:
  `read_input_report` copies a whole report and its ID to the caller's buffer
  whatever its size (`:589-597`, `:193`). On Android a negative timeout does
  not wait without a limit, it does not wait at all
  (`src/hidapi/android/hid.cpp:1235`), so there `hid.Device.readTimeout`
  passes the longest `int` for `.none`. Read from source: this package builds
  SDL for neither, and nothing here has run on one.
- **Destroying a held lock frees it.** `pthread_mutex_destroy`'s and
  `pthread_rwlock_destroy`'s refusals are ignored
  (`src/thread/pthread/SDL_sysmutex.c:57`,
  `src/thread/pthread/SDL_sysrwlock.c:51`). `Mutex.destroy` and
  `RwLock.destroy` take the lock without waiting first, and stop the program
  when they cannot. A `Mutex` the destroying thread holds itself is not
  seen, since it can take that one again.
- **A reader-writer lock that was refused counts as taken.** Where the
  system reports a deadlock (`EDEADLK`), only `SDL_assert` sees it
  (`src/thread/pthread/SDL_sysrwlock.c:59-60`, `:67-68`), and the caller
  goes on without the lock. On Windows, an unlock by a thread that is not
  the writer releases a write lock as a read lock
  (`src/thread/windows/SDL_sysrwlock_srw.c:125-130`).
- **The first lock of each kind is created unguarded on Windows.** Each
  create function fills a table of function pointers on first use with no
  lock, `Create` first (`src/thread/windows/SDL_sysmutex.c:184-203`,
  `SDL_syscond_cv.c:159-190`, `SDL_sysrwlock_srw.c:159-182`,
  `SDL_syssem.c:302-327`), so a second thread can find `Create` set and the
  rest still NULL. `mutex.zig` says to create one of each before starting
  threads.
- **An `SDL_InitState` left in the middle waits for ever.** Without
  `SDL_SetInitialized`, each later `SDL_ShouldInit` and `SDL_ShouldQuit`
  sleeps in a loop (`src/thread/SDL_thread.c:569-592`), the same thread's
  included. `mutex.InitState` stops the program in that last case.
- **Timed waits read the wall clock on some targets.** A clock set as such a
  wait starts, or as it goes on after a signal handler ran, changes its
  length; musl turns the time into a span as it enters the wait, so a later
  change does not matter there. Condition waits do on macOS, which has no
  `pthread_condattr_setclock` (`src/thread/pthread/SDL_syscond.c:31-35`), and
  semaphore waits do with musl and with glibc before 2.30, which have no
  `sem_clockwait`
  (`src/thread/pthread/SDL_syssem.c:36-40`).
- **SDL's copy of the environment is made with no lock.**
  `SDL_GetEnvironment` tests and sets a global
  (`src/stdlib/SDL_getenv.c:66-72`), so two threads that come first together
  make two copies: one leaks, with any change made through it. The header says the copy is made at application
  start; it is made at first use, `SDL_Init` at the latest. `environment.get`
  says to call it, or `zplatform.init`, before starting threads.
- **`SDL_GetEnvironment`'s result dies with `SDL_Quit`**
  (`src/stdlib/SDL_getenv.c:79-87`), with every change made to it. The next
  use makes a new copy, which a test pins. The quit takes no lock, so an
  `SDL_getenv` on another thread may lock a destroyed mutex. `environment`
  says both, and to keep other threads out.
- **`SDL_setenv_unsafe` and `SDL_unsetenv_unsafe` fail with no message**, and
  have by then changed SDL's own copy, whose failure they ignore
  (`src/stdlib/SDL_getenv.c`). On Windows they, and `SDL_getenv_unsafe`, use
  the ANSI functions, so text that is not ASCII changes, while SDL's copy
  holds UTF-8. The names in SDL's copy are case-sensitive there too, unlike
  the system's.
- **`SDL_setenv_unsafe` does not reach the C runtime on Windows.** It changes
  the system's variables (`src/stdlib/SDL_getenv.c:392`), and the runtime's
  `getenv` reads a table of its own, made at start. `environment` says who
  reads what.
- **`SDL_unsetenv_unsafe` fails on Windows for a name that is not set**
  (`src/stdlib/SDL_getenv.c:508`), where Linux and macOS succeed.
  `environment.unsetenvUnsafe` succeeds on all three, and a test pins it.
- **`SDL_qsort_r` has no bounds in its partition step.** `Partition` steps
  while the comparison is negative (`src/stdlib/SDL_qsort.c:299`). A
  comparison that gives a negative number for two equal items walks out of
  the array and swaps items there, or, stopped by a greater item in the part
  already sorted, repeats one range until its stack of ranges overflows. With
  an answer that never changes and 0 for an item and itself, every walk stops
  inside its range. `sort.qsort` checks the second before it calls SDL, and
  stops the program at a comparison of two items outside the array.
- **`SDL_qsort_r` does not report a failed allocation.** It takes one item's
  memory for its pivot and only asserts that it got it
  (`src/stdlib/SDL_qsort.c:410`, `:442`, `:474`), then writes to it. zplatform
  cannot see this coming; `sort.qsort` says so.
- **`SDL_aligned_alloc` fails with no message when the size overflows**
  (`src/stdlib/SDL_stdlib.c`). `memory.allocator` gives
  `error.OutOfMemory` for it.
- **`SDL_iconv_string` succeeds on bad input.** It skips one byte after an
  invalid sequence (`src/stdlib/SDL_iconv.c:842`), which in UTF-16 or UTF-32
  shifts all the text after it, and treats an incomplete end, and any other
  failure, as the end of the text. That is on Linux; SDL's own converter
  replaces invalid text instead. It returns no length, and does not write
  the sequence that ends a text in an encoding with shift states.
  `iconv.string` says so; `iconv.Converter` reports each problem, and its
  `reset` ends the text.
- **`SDL_iconv_open` and `SDL_iconv_string` fail with no message** for an
  encoding they do not know.
- **SDL's own iconv drops the character after half a UTF-16 pair.** It has
  read both units when it finds that the second is no low surrogate, and
  gives one U+FFFD for the two (`src/stdlib/SDL_iconv.c:461-471`, `:501-510`).
  It also reads U+FFFE and U+FFFF in UTF-8 as invalid (`:429-435`). `iconv`
  says so.
- **SDL's own iconv takes a locale without a `.` as an encoding's name**
  (`src/stdlib/SDL_iconv.c:180-192`), so an empty name fails under
  `LANG=en_US`. `iconv.open` says so.
- **SDL's own iconv loses the byte-order mark.** For a `UTF-16` or `UTF-32`
  target it writes the mark, notes it as written, and then may find no room
  for the first character, in which case it returns without moving the output
  (`src/stdlib/SDL_iconv.c:308-330`), so the next call writes over it.
  `SDL_iconv_string` does this for a short text, since its first buffer is as
  long as the input. It also writes the mark through an integer pointer,
  aligned or not. `iconv` says to name the byte order.
- **An empty encoding name means two things.** `SDL_iconv_open` takes it for
  the locale's, `SDL_iconv_string` for UTF-8
  (`src/stdlib/SDL_iconv.c:790-804`). So the header's `SDL_iconv_utf8_locale`
  converts UTF-8 to UTF-8.
- **`SDL_StepUTF8` returns values that are not Unicode.** Its 4-byte case
  checks the lower bound and not the upper (`src/stdlib/SDL_string.c:247`),
  so F4 90 80 80 is 0x110000, where its header promises
  `SDL_INVALID_UNICODE_CODEPOINT`. `text.step` gives such bytes no code
  point. A test pins it.
- **SDL's UTF-8 functions read past the terminator of cut text.** With no
  length, `SDL_StepUTF8` takes 4 bytes to be readable (`:262`), and reads all
  of a 3- or 4-byte sequence before it checks any of it (`:225`, `:239`): up
  to two bytes past the 0 when the text ends inside one, and one byte past
  it after F0 to F7 and any one byte. `SDL_utf8strlen`, `SDL_strcasecmp`
  (`:1383`), `SDL_strncasecmp` with a limit past the end, and
  `SDL_strcasestr` do it too. `text`'s case functions look at the last 3
  bytes and refuse such a text with `error.CutSequence`, unless a 0 comes
  before the cut sequence, where SDL stops.
- **`SDL_StepBackUTF8` does not undo `SDL_StepUTF8`.** It goes back over
  every continuation byte at once (`src/stdlib/SDL_string.c:283`), so from
  the end of "a", 0x80 it returns "a", and the invalid byte is never
  reported. `text.stepBack` steps forward again from where SDL stopped, and
  reports it. A test pins it.
- **`SDL_utf8strlcpy` splits a first character that does not fit.** Its walk
  back stops before byte 0 (`src/stdlib/SDL_string.c:956`), so "€" into 3
  bytes writes E2 82. `text.copy` writes an empty text, and says it cut. A
  test pins it.
- **`SDL_strcasestr` and `SDL_strncasecmp` miss matches of another length.**
  Both take one byte count for both texts (`src/stdlib/SDL_string.c:1138`,
  `:1390`), though case folding can change a text's length: "strasse" is not
  found in "STRAẞE". `text.findIgnoreCase` and `startsWithIgnoreCase` call
  them, and say so. A test pins each.
- **`SDL_wcsncasecmp` ignores its limit on Windows.** `StepUTF16` does not
  use the length it is given (`src/stdlib/SDL_string.c:291`), so the call
  compares up to the terminators, and reads on where there is none. It is
  not wrapped. A test pins it.
- **SDL's number parsers are the C library's.** `SDL_strtol` and its family
  return 0 for no number and the nearest value for one out of range, and
  `SDL_strtod` and `SDL_atof` read the locale's decimal point
  (`src/stdlib/SDL_string.c:1275`, `:1331`): "1.5" is 1 in a program that
  set a locale with a comma. `text.scanInt` reports both, and
  `text.scanFloat` always reads ".".
- **SDL's number printers differ by platform.** `SDL_itoa` and its family
  write capitals from SDL's own table, but on Windows call `_ltoa` and the
  like (`src/stdlib/SDL_string.c:1173`), which write small letters, and a
  negative number in a base other than 10 as two's complement. None takes
  the buffer's size. `std.fmt.printInt` is the same everywhere.
- **`SDL_vswprintf` leaks and writes to an empty buffer.** It sets the first
  character whatever `maxlen` is (`src/stdlib/SDL_string.c:2358`), and does
  not free its text when the second formatting is longer than the first
  (`:2398`).
- **SDL's process-wide random generator has no lock.** `SDL_rand`,
  `SDL_randf`, `SDL_rand_bits` and `SDL_srand` read and write one static
  `Uint64` (`src/stdlib/SDL_random.c:25`, `:28-62`), so two threads that draw
  at once can get the same number, and a seed no longer gives one sequence. A
  first draw that has found the generator unseeded (`:39`) can also replace
  the seed another thread's `SDL_srand` has just set with the clock's. SDL's
  header asks for a single thread. `random.srand` says so, and `random.State`,
  over the `_r` functions, is the way to draw on several.
- **The first random number follows the seed.** The generator multiplies the
  seed by 0xff1cd035, adds 5 and returns the top 32 bits
  (`src/stdlib/SDL_random.c:85-88`), so the first `SDL_rand(6)` is 0 for every
  seed below 700 million but 0, which `SDL_srand` takes for the clock; a state
  of 0 gives 0 as well. `random` gives an expression that spreads any seed,
  and tests pin both.
- **`SDL_rand` answers 0 for a negative count**, with no error and without
  moving the generator (`src/stdlib/SDL_random.c:97-103`). The wrappers take a
  `u31`.
- **Outside a long's range, `SDL_lround` gives what the C library gives**,
  which C leaves open (`src/stdlib/SDL_stdlib.c:406-422`). On musl that
  library's `lround` is Zig's own `@round`, for which such a value is illegal
  behaviour, so the call may stop the program. Its verdict names `@round`,
  whose range is checked in safe builds, and `std.math.lossyCast`, which
  takes any value.
- **`SDL_OpenURL` checks nothing, and each system takes it differently.** On
  macOS SDL passes what `CFURLCreateWithBytes` returns to `LSOpenCFURLRef`
  and `CFRelease` unchecked (`src/misc/macos/SDL_sysurl.m:32-34`), and a
  NULL stops the program. Measured on macOS 27.2.1 (arm64), it is NULL for
  invalid UTF-8, and for no other text tried: a space, a letter beyond ASCII,
  brackets, a "%" with no digits, a control character, a text with no scheme
  and an empty one all give a URL, encoded where it must be. Windows hands the
  text to `ShellExecuteW`, which runs a program given by its path
  (`src/misc/windows/SDL_sysurl.c:54`), and Linux makes it an argument of
  `xdg-open`, which reads a leading "-" as an option
  (`src/misc/unix/SDL_sysurl.c:72`). `misc.openUrl` fails with
  `error.InvalidUrl`, before SDL is called, for: text that does not start with
  a scheme as RFC 3986 defines one, a scheme of one letter (a Windows drive),
  invalid UTF-8, an ASCII control character, and "%00" in a `file:` URL (next
  entry). It takes everything else, and judges no scheme: a URL opens whatever
  program the system has for it, so a program that opens text from strangers
  needs its own list of schemes. `tool.exe:x` passes, as "tool.exe" is a
  well-formed scheme; SDL gives it to `ShellExecuteW` unchanged, and whether
  Windows takes it for a scheme or for a file's alternate stream has not been
  tried.
- **`SDL_OpenURL` cuts a `file:` URL at "%00" on Linux.** With a session bus
  it decodes the URL to a path (`src/core/linux/SDL_dbus.c:508`), and
  `SDL_URIDecode` writes the NUL (`src/SDL_utils.c:350-353`), so what is
  opened is the path before it (`src/core/linux/SDL_dbus.c:516-525`):
  "run.sh%00.pdf" opens "run.sh". `misc.openUrl` refuses it.
- **`SDL_OpenURL` can wait with no limit under Wayland.** SDL asks the
  compositor for an activation token and dispatches until it answers
  (`src/video/wayland/SDL_waylandutil.c:104-106`). Its D-Bus call waits as
  long as libdbus does by default. `misc.openUrl`'s doc says both.
- **The X11 event hook misses events SDL takes itself.** `SDL_ShowWindow`
  waits for the `MapNotify` and `SDL_HideWindow` for the `UnmapNotify` with
  `XIfEvent` (`src/video/x11/SDL_x11window.c:1568`, `:1651`), which takes them
  from the queue before the dispatcher that calls the hook. So do a change of
  the border (`:1479-1480`), the `ReparentNotify` and `MapNotify` after a
  window manager's `UnmapNotify` (`src/video/x11/SDL_x11events.c:1672-1673`)
  and SDL's message box (`src/video/x11/SDL_x11toolkit.c:1810`). SDL's header
  says the hook runs for every X11 event. `system.setX11EventHook`'s doc lists
  them.
- **A message hook can leave SDL in a modal loop.** In one, a hook that
  returns false ends the window procedure before SDL handles the message
  (`src/video/windows/SDL_windowsevents.c:1199-1203`). Dropping
  `WM_EXITSIZEMOVE` or `WM_EXITMENULOOP` leaves SDL's count raised and its
  timer running (`:1947-1954`), and dropping the `WM_ENTER` one (`:1901-1908`)
  leaves the count short. `system.setWindowsMessageHook`'s doc says to return
  true for all four.
- **`SDL_GetPowerInfo` gives a failed query as "no battery".** Over UPower it
  sets that state before it asks (`src/power/linux/SDL_syspower.c:638`,
  `:649`), returns with it when a battery's properties do not come
  (`:539-551`), and calls the answer final (`:637`); each query is given up
  after 300 ms (`src/core/linux/SDL_dbus.c:356`). `/sys` does the same
  (`src/power/linux/SDL_syspower.c:431`, `:447-448`), and so does macOS for a
  source with no state (`src/power/macos/SDL_syspower.c:53-55`, `:166-167`).
  There is no message, so `power.getInfo` cannot tell, and its doc says that
  one `no_battery` proves nothing.
- **`SDL_SetX11EventHook` without X11 does nothing and says nothing.** The
  stub for builds without the X11 driver is empty
  (`src/core/SDL_core_unsupported.c:27-30`), where the stub of
  `SDL_SetWindowsMessageHook` sets a message. `system.setX11EventHook` fails
  with `error.NotSupported` off Linux.
- **The hooks outlive SDL.** `SDL_SetWindowsMessageHook`
  (`src/video/windows/SDL_windowsevents.c:190`) and `SDL_SetX11EventHook`
  (`src/video/x11/SDL_x11events.c:233`) keep their pair in globals that
  neither video's end nor `SDL_Quit` clears, and there is no function to
  read them. `system` keeps the pair it set, so that removing a hook puts
  back the one before it.
- **`SDL_GetPreferredLocales` counts locales it did not make.** Its count is
  one more than the commas (`src/locale/SDL_locale.c:45-50`), but an empty
  entry takes the comma after it as its first letter (`:73`), so "en,,fr"
  gives two locales, the second named ",fr", and a count of 3 with a NULL in
  it. A comma at the end leaves a last locale whose language is NULL, which
  the header does not mention; macOS's list can end so when it is cut.
  `locale.getPreferred` reads to the NULL, drops a last entry with no
  language, and `Locale.language` leaves the comma out.
- **`SDL_GetPreferredLocales` cuts a long list.** It has 128 bytes for all
  of it (`src/locale/SDL_locale.c:103`), so the last locale can be cut short,
  "en_US" to "e". It returns NULL both when there is nothing to report and
  when memory runs out. `locale.getPreferred`'s doc says both.
- **A locale's country can be something else.** SDL takes what follows the
  last separator (`src/locale/SDL_locale.c:76-78`), so Windows'
  "ca-ES-valencia" (`src/locale/windows/SDL_syslocale.c:84-85`) has the
  country "valencia", and "zh-Hans" has "Hans". `Locale.country`'s doc says
  so.
- **Finding the processor's features is a race.** `SDL_GetCPUFeatures`
  stores 0 features and a pointer's size as the SIMD alignment, and then
  adds to both (`src/cpuinfo/SDL_cpuinfo.c:984-987`), with no lock, though
  the header says any thread may ask. A thread that asks meanwhile reads
  "no" for a feature the machine has, or an alignment too small. Two that
  both begin can store the wrong answer: the one before has marked `cpuid` as
  read before its results are there (`:294-295`), and the hint's mask is
  applied to what is stored (`:1044`). It then stays until `SDL_Quit`, which
  resets the features (`:1049`), so it can happen again after each. The doc
  of `cpu_info` says to ask once before other threads start.
- **The processor's maker is found by a race too, for good.**
  `SDL_GetCPUType` fills a static string with no lock and can store "Unknown"
  (`src/cpuinfo/SDL_cpuinfo.c:683-723`), which nothing resets, and
  `SDL_GetCPUCacheLineSize` goes by it. `cpu_info.getCacheLineSize`'s doc
  says so.
- **A cache line of 0 bytes.** `SDL_GetCPUCacheLineSize` returns what
  `cpuid` reports with no check (`src/cpuinfo/SDL_cpuinfo.c:871-875`), which
  can be 0 on a virtual processor. `cpu_info.getCacheLineSize` is null then.
- **`SDL_GetDirect3D9AdapterIndex` answers 0 when it finds nothing.** Its
  result starts as `D3DADAPTER_DEFAULT` and stays so when no adapter has the
  display's name (`src/video/windows/SDL_windowsvideo.c:784`), with no
  message. It also ignores a failed `GetAdapterIdentifier` (`:795`) and then
  compares an uninitialised name. `system.getDirect3D9AdapterIndex`'s doc
  says that 0 may mean either; it cannot tell.
- **A realtime request changes the process even when it fails.** For
  `SCHED_RR` and `SCHED_FIFO`, `SDL_SetLinuxThreadPriorityAndPolicy` sets
  `RLIMIT_RTTIME` to what RealtimeKit allows, or to 0.2 seconds when it does
  not say (`src/core/linux/SDL_threadprio.c:63`, `:126-129`), hard limit
  included and the soft one at half (`:170-172`), and `SCHED_RESET_ON_FORK` on
  the calling thread, before it asks for the priority
  (`src/core/linux/SDL_threadprio.c:132-189`, `:234`), and undoes neither. A
  process cannot raise the hard limit again, and at the soft one SIGXCPU ends
  a program that does not handle it. SDL marks the thread that calls, not the
  one it was asked about.
- **`SDL_SetLinuxThreadPriorityAndPolicy` sets no policy.** It reads the
  policy only to choose between a nice value and a RealtimeKit request that
  does not name it (`src/core/linux/SDL_threadprio.c:284-343`), so
  `SCHED_FIFO` gives `SCHED_RR`, and `SCHED_BATCH` or `SCHED_IDLE` succeeds
  with only the nice value changed. `system.setLinuxThreadPriorityAndPolicy`
  takes `.nice` or `.realtime` in its place.
- **Two lifecycle calls walk the windows with no lock.**
  `SDL_OnApplicationWillEnterBackground` and
  `SDL_OnApplicationDidEnterForeground` go through the video device's window
  list and move the keyboard focus (`src/video/SDL_video.c:6227-6243`,
  `:6255-6274`), and SDL's header lets any thread call them. The wrappers
  check for the main thread. The second also clears a window's maximized
  flag, as `SDL_EVENT_WINDOW_RESTORED` does.
- **The lifecycle events carry no timestamp.** `SDL_SendAppEvent` sets it to
  0, leaves the rest of the event uninitialised, and calls the event watches
  without queueing it (`src/events/SDL_events.c:2006-2031`).
- **A tray's menus and entries are not object-checked.** `SDL_DestroyTray`
  frees every menu and entry under the tray, and `SDL_RemoveTrayEntry` an
  entry's submenu with it (`DestroySDLMenu`: `src/tray/cocoa/SDL_tray.m:61`,
  `src/tray/windows/SDL_tray.c:155`, `src/tray/unix/SDL_tray.c:214`). Only a
  tray is looked up in SDL's table of live objects, and not under the hint
  `SDL_HINT_INVALID_PARAM_CHECKS` at "0" or "1" (`src/SDL_utils.c:179-201`); a
  menu or an entry that ended is read after it was freed. `zplatform.tray` records
  each one it makes and stops the program, in every build, for a handle that
  ended, unless a new object has its address.
- **Destroying a tray, or an entry with a submenu, leaves items in the
  system's menu.** SDL frees the entries of the tray's menu, or of the
  submenu, and takes none of their items out (`DestroySDLMenu`, above). On
  macOS the menu object and its items live on, and an item still leads to its
  freed entry (`src/tray/cocoa/SDL_tray.m:382` through
  `src/video/cocoa/SDL_cocoaevents.m:378`), so a click in a menu that is still
  open reads it. On Linux an item is wired to its entry the same way
  (`src/tray/unix/SDL_tray.c:569`). Windows finds a click by its identifier
  among the entries alive (`src/tray/windows/SDL_tray.c:132`). `Tray.destroy`
  and `Entry.remove` first remove every entry below, deepest first, each with
  `SDL_RemoveTrayEntry`, which takes its item out. `SDL_Quit`, which destroys
  every tray left (`src/SDL.c:720`), does not.
- **`SDL_GetTrayEntryEnabled` is false for every entry on Windows.** It tests
  `fState & MFS_ENABLED`, and `MFS_ENABLED` is 0
  (`src/tray/windows/SDL_tray.c:664`). A test pins it. `Entry.getEnabled`
  answers from the record, so the function is `superseded`.
- **On macOS only a checkbox can be enabled or disabled.**
  `SDL_SetTrayEntryEnabled` does nothing for any other entry, and its getter
  says false (`src/tray/cocoa/SDL_tray.m:436`, `:445`). zplatform inserts
  buttons and submenus there with `SDL_TRAYENTRY_CHECKBOX` beside their own
  flag, though the header asks for exactly one, and clears the tick that a
  click then puts on them (`:468`) before the app's callback runs. The flag is
  read nowhere else in that file. Check this again with each new SDL.
- **`SDL_CreateTray` reads through a NULL tooltip on Windows**, which its
  header allows: `WIN_UTF8ToStringW(NULL)` takes its length
  (`src/tray/windows/SDL_tray.c:300`). `tray.create` passes "".
- **A submenu on Windows is inserted by command, not by position.** `MF_POPUP`
  replaces `MF_BYPOSITION` in the flags (`src/tray/windows/SDL_tray.c:562`),
  so Win32 reads the position as the identifier of an entry, and the submenu
  shows somewhere other than where SDL's list has it. `Menu.insertSubmenuAt`
  allows only the last place there.
- **A click on Windows names its entry by 16 bits.** SDL counts identifiers up
  for the life of the process (`src/tray/windows/SDL_tray.c:67-71`) and looks
  a click up by `LOWORD(wParam)` (`:132`), so from the 65,536th on it runs
  another entry's callback, or none. `zplatform.tray` counts them and refuses
  the insertion.
- **A separator's label is not NULL.** The header says it is; it is "" on
  Windows (`src/tray/windows/SDL_tray.c:515`, `:616`) and whatever title
  AppKit gives a separator on macOS (`src/tray/cocoa/SDL_tray.m:413`).
  `Entry.getLabel` returns null from the record. The header also says that a
  label cannot be set on a separator, and every backend sets it;
  `Entry.setLabel` stops the program.
- **A label that is not UTF-8 ends the program on macOS**: the `NSString` is
  nil, which AppKit refuses with an exception
  (`src/tray/cocoa/SDL_tray.m:379`, `:403`). `error.InvalidUtf8` on every
  system.
- **A second menu loses the first.** `SDL_CreateTrayMenu` replaces the tray's
  menu without freeing it or its entries (`src/tray/cocoa/SDL_tray.m:221`,
  `src/tray/windows/SDL_tray.c:377`, `src/tray/unix/SDL_tray.c:371`). A second
  `SDL_CreateTraySubmenu` fails, but on Windows returns the submenu that the
  insertion made. `createMenu` and `createSubmenu` return the one there is,
  and `getSubmenu` is null until `createSubmenu` on every system.
- **On Windows an entry can be missing from its menu.** SDL ignores the result
  of `InsertMenuW` (`src/tray/windows/SDL_tray.c:558`, `:573`) and of
  `CreatePopupMenu` (`:383`, `:525`), and returns the entry or menu as if it
  had worked. The docs say so. `SDL_SetTrayEntryLabel` stores the new label
  before Windows takes it (`:587`, `:602`), so after a failure
  `SDL_GetTrayEntryLabel` gives a label the menu does not show.
- **A failed icon is silent.** `SDL_SetTrayIcon` returns nothing: it drops the
  icon when the conversion fails (`src/tray/cocoa/SDL_tray.m:161`), shows
  Windows' generic one (`src/tray/windows/SDL_tray.c:340`), or names a file it
  could not write (`src/tray/unix/SDL_tray.c:345`); `SDL_CreateTray` ignores
  that too (`src/tray/unix/SDL_tray.c:293`). zplatform converts the icon
  first, and `Tray.setIcon` reads SDL's message after the call.
- **On Linux a tray without an icon deletes a file named " ".** SDL keeps " "
  as the icon's path and hands it to `SDL_RemovePath` with the next icon, or
  at the end (`src/tray/unix/SDL_tray.c:296`, `:337`, `:743`): a file, or an
  empty directory, of that name in the working directory is gone. zplatform
  gives it a transparent icon instead.
- **`SDL_CreateTray` can fail with no message on Linux**: the hint
  `SDL_ENABLE_GTK` at "0", a set-user-ID program, or GTK having failed before
  (`src/core/unix/SDL_gtk.c:151`, `:241`). `tray.create` then sets one. It
  checks nowhere that video runs, which its header requires; `tray.create`
  does.
- **Destroying the last tray sends `SDL_EVENT_QUIT`** when no window without a
  parent is shown, unless `SDL_HINT_QUIT_ON_LAST_WINDOW_CLOSE` is "0"
  (`src/tray/SDL_tray_utils.c:35-63`), and while a tray is alive closing the
  last window does not (`src/events/SDL_windowevents.c:307`). The header says
  neither.
- **Smaller tray leaks.** On macOS SDL frees the C struct that holds an item,
  a menu or the status item, without releasing them, so each entry, menu and
  tray leaks its object (`src/tray/cocoa/SDL_tray.m:67`, `:78`, `:335`,
  `:521`; the file is compiled with ARC). On Windows a tray leaks when its
  window class cannot be registered (`src/tray/windows/SDL_tray.c:284-287`),
  and a failed list allocation reads the entry it just freed (`:538-542`).
- **SDL's Android functions use the JNI environment without looking.**
  `Android_JNI_GetEnv` returns NULL for a thread it cannot attach, and logs
  that without setting an error (`src/core/android/SDL_android.c:481-510`).
  Every function `SDL_system.h` has for Android but
  `SDL_GetAndroidJNIEnv`, `SDL_GetAndroidActivity` and
  `SDL_GetAndroidSDKVersion` then reads through it. `system.android` asks for
  the environment first and sets the message.
- **Two of the three Android paths do not look for the activity.**
  `SDL_GetAndroidInternalStoragePath` fails when SDL has none
  (`src/core/android/SDL_android.c:2939-2943`);
  `SDL_GetAndroidExternalStoragePath` and `SDL_GetAndroidCachePath` pass the
  null to JNI (`:3032`, `:3078`), which ends the app. `system.android` gets
  the internal path before either.
- **An Android message or toast fails without a message.**
  `SDL_SendAndroidMessage` and `SDL_ShowAndroidToast` return what Java
  returned (`src/core/android/SDL_android.c:2684-2697`, `:3242-3250`), and
  Java's false sets no error. `SDL_GetAndroidActivity` returns NULL without
  one too (`:2827-2838`). `system.android` sets one for each. The header does
  not say that the activity is a local reference either, which the caller
  deletes; `android.getActivity`'s doc does.
- **A permission request can be answered by another.** SDL finds a request by
  its number, counted up from 0 (`src/core/android/SDL_android.c:3222-3223`),
  and `SDLActivity.onRequestPermissionsResult` hands it every answer the
  activity gets. One the app's Java code asked for under the same number ends
  SDL's request with that answer. Nothing ends a request whose answer never
  comes. `android.requestPermission`'s doc says both.
- **`SDL_SetiOSAnimationCallback` trusts the window.** It reads any window's
  driver data as UIKit's (`src/video/uikit/SDL_uikitwindow.m:535-549`), and
  the `offscreen` and `dummy` drivers exist on iOS too.
  `ios.setAnimationCallback` fails unless the driver is `uikit`.
- **`SDL_OnApplicationDidChangeStatusBarOrientation` is no call for any
  thread**, nor for any platform, though its header says both
  (`include/SDL3/SDL_system.h:774-791`). It is declared for iOS alone, asks
  UIKit for the interface's orientation, and changes the primary display's
  modes with no lock (`src/video/uikit/SDL_uikitmodes.m:488`). On tvOS and
  visionOS the header declares it and SDL has a stub. `system.ios` has it on
  iOS, and checks the main thread.
- **The first GDK task queue handle is SDL's own.** `SDL_GetGDKTaskQueue`
  gives its first caller the handle it keeps in `GDK_GlobalTaskQueue`, and
  every later one a duplicate (`src/core/gdk/SDL_gdk.cpp:38-61`), with no lock
  around the first. The header tells every caller to close what it got. Closed
  by the first, the handle stays in SDL's variable, which the event pump
  dispatches (`:64-74`) and later calls duplicate. `gdk.getTaskQueue` takes
  one handle to keep before it gives any out, one thread at a time.
- **`SDL_GetGDKDefaultUser` waits in a busy loop** with no limit, through the
  sign-in dialog when there is one (`src/core/gdk/SDL_gdk.cpp:142-159`).
  `gdk.getDefaultUser`'s doc says so.
- **A copied property shares its text with the original.** Read as a string, a
  number or float keeps its text in the property
  (`src/SDL_properties.c:566-583`). `SDL_CopyProperties` copies the property
  whole, that pointer included (`:232`), and each of the two frees it (`:73`):
  the second to end frees a freed block, and reading the text between the two
  reads one. SDL copies a group itself too, a surface's when it is converted
  (`src/video/SDL_surface.c:2155`). `Properties.getString` gives the default
  for a number or float, so it leaves no text behind. A read through the raw
  layer keeps one, and so does SDL's own read of a property it takes for a
  string.
- **A property's cleanup runs inside the change that ends it.** The header says
  that the callback "may fire without any locks held"
  (`include/SDL3/SDL_properties.h:209`). Replacing or clearing a property calls
  it with the group's lock held (`src/SDL_properties.c:339-351`), from inside
  the removal from the group's table, which goes on with the pointers it read
  before (`src/SDL_hashtable.c:218-245`). A cleanup that waits for a thread
  using the group never ends, and one that sets a property there can have the
  table move under SDL. `Properties.setOwnedPointer`'s doc says so.
- **Resetting a hint that was never set fails without a message.**
  `SDL_ResetHint` returns false when it holds nothing for the name
  (`src/SDL_hints.c:174-197`), as it does for an empty name, and sets an error
  for the second only. `hints.reset` succeeds for the first: the hint is unset
  already.
- **Stopping events drops the filter and the watches.** The last
  `SDL_QuitSubSystem` that ends events, or `SDL_Quit`, zeroes the event filter
  and frees the list of watches (`src/events/SDL_events.c:990`,
  `src/events/SDL_eventwatch.c:37-49`), and a restart brings neither back. The
  header does not say so. `events.Filter.remove` takes an empty slot for a
  filter SDL has dropped, and the docs of `setFilter` and `addWatch` say to
  set them again.
- **An event watch can be called after its removal.**
  `SDL_DispatchEventWatchList` counts the watches, then calls the filter, and
  only then marks itself as dispatching
  (`src/events/SDL_eventwatch.c:62-69`). A watch removed inside the filter is
  taken out of the array at once (`:129-136`), and the loop still runs to the
  old count, over what the last slot held (`:70-74`). An event pushed inside a
  watch clears the mark when its own round ends (`:75`), so a later removal in
  the outer round does the same. Inside the filter `events.Watch.remove` puts a
  watch that does nothing in the free place, which takes itself out when it is
  called. A context is not called for its removed watch, since SDL holds a number
  for it (the next bullet); the docs say what a push inside a watch or the
  filter does to the others.
- **SDL cannot tell two watches of one context apart.** A removal takes out the
  first watch with the function and userdata it is given
  (`src/events/SDL_eventwatch.c:127-138`): after a restart that is the new watch
  in place of the old, and while the watches run it only marks one, and marks the
  same one for the second removal, whose watch stays. `events.addWatch` gives
  SDL a number of the watch's own as its userdata (`src/events/record.zig`).

## Headers the toolchains lack

| Target | Missing header | SDL feature left out |
|---|---|---|
| Windows, gnu (Zig's mingw-w64) | `gameinput.h` | GameInput joystick, keyboard and mouse (`SDL_JOYSTICK_GAMEINPUT`) |
| Windows, gnu (Zig's mingw-w64) | `windows.gaming.input.h` | Windows.Gaming.Input joystick (`SDL_JOYSTICK_WGI`) |
| macOS, Windows | `libusb.h` | libusb backend of HIDAPI (`SDL_HIDAPI_LIBUSB`) |

## C sanitizer

`zig build smoke` runs `tests/smoke.c` against an SDL compiled with
`sanitize_c = .full`, both in Debug. On 2026-12-20, in Debug and in
ReleaseSafe, it found no undefined behaviour on the paths it covers: init, the
offscreen video driver, the software renderer and read-back, the dummy audio
driver, and user events.
