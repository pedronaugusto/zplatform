# Provenance: x86_64-linux-gnu reference headers

Every file under `x86_64-linux-gnu/` was produced by the upstream project's own
build system and copied byte for byte. None was edited. `capture.sh` is the
exact script that produced them; its header gives the `docker run` command.

## Environment (all files)

- Date: 2026-12-20
- Image: `debian:trixie@sha256:a6a49c76a9f57125e5351d1fabd20e68b6ee5a0d4a2346dc95e793f240f081c9`,
  platform `linux/amd64` (emulated), `/etc/debian_version` 13.8, glibc 2.41
- gcc 14.2.0 (Debian 14.2.0-19), Python 3.13.5, meson 1.7.0 (Debian),
  ninja 1.12.1, cmake 3.31.6, autoconf 2.72, automake 1.17, libtool 2.5.4,
  pkgconf 1.8.1, Vala 0.56.18
- Sources: the pinned tag trees in `zig-pkg/` (no `.git`), mounted read-only
  and copied before building. Default options unless listed.

## Files

| Fixture | Project, tag | Produced by |
|---|---|---|
| `glib/glib/glibconfig.h` | glib 2.90.3 | `meson setup build -Dtests=false -Dintrospection=disabled -Dman-pages=disabled -Ddocumentation=false` (configure_file) |
| `glib/glib/gversionmacros.h`, `glib/glib/glib-visibility.h`, `glib/gobject/gobject-visibility.h`, `glib/gio/gio-visibility.h`, `glib/gmodule/gmodule-visibility.h` | glib 2.90.3 | same setup; `ninja -C build <target>` (`tools/gen-visibility-macros.py`) |
| `glib/gobject/glib-enumtypes.h`, `glib/gio/gioenumtypes.h` | glib 2.90.3 | same setup; `ninja -C build gobject/glib-enumtypes.h gio/gioenumtypes.h` (glib-mkenums 2.90.3 from the same build tree) |
| `ibus/src/ibusversion.h` | ibus 1.5.35 | meson (configure_file); options below |
| `ibus/src/ibusenumtypes.h` | ibus 1.5.35 | meson `gnome.mkenums`; `ninja -C build src/ibusenumtypes.h`, run with glib-mkenums 2.90.3 (see below) |
| `dbus/dbus/dbus-arch-deps.h` | dbus 1.16.6 | `meson setup build -Dmodular_tests=disabled -Ddoxygen_docs=disabled -Dxml_docs=disabled -Dducktype_docs=disabled -Dqt_help=disabled` (configure_file) |
| `wayland/src/wayland-version.h` | wayland 1.26.0 | `meson setup build -Ddocumentation=false -Dtests=false -Ddtd_validation=false` (configure_file) |
| `alsa-lib/include/asoundlib.h` | alsa-lib v1.2.16.1 | `autoreconf -fi; ./configure` (written by configure) |
| `alsa-lib/include/version.h` | alsa-lib v1.2.16.1 | same; `make -C include version.h` (stamp-vh rule) |
| `pulseaudio/src/pulse/version.h` | pulseaudio v17.0 | `.tarball-version` = `17.0`; `meson setup build -Dauto_features=disabled -Ddaemon=false -Ddoxygen=false -Dman=false -Dtests=false` (configure_file) |
| `pipewire/src/pipewire/version.h` | pipewire 1.6.12 | `meson setup build -Dauto_features=disabled -Dsession-managers=[] -Dexamples=disabled -Dtests=disabled -Dman=disabled -Ddocs=disabled` (configure_file) |
| `fribidi/lib/fribidi-config.h` | fribidi v1.0.18 | `meson setup build -Ddocs=false -Dtests=false` (configure_file) |
| `fribidi/gen.tab/fribidi-unicode-version.h` | fribidi v1.0.18 | same; `ninja -C build gen.tab/fribidi-unicode-version.h` (gen-unicode-version) |
| `libx11/include/X11/XlibConf.h` | libX11 1.8.14 | `autoreconf -fi; ./configure` (AC_CONFIG_HEADERS); xorg-macros from xutils-dev 1:7.7+7 |
| `libxcursor/include/X11/Xcursor/Xcursor.h` | libXcursor 1.2.3 | `autoreconf -fi; ./configure` (AC_CONFIG_HEADERS) |
| `sdl/SDL_build_config.h` | SDL 3.4.22 | `cmake -S . -B build` (Unix Makefiles, defaults); `build/include-config-relwithdebinfo/build_config/SDL_build_config.h` (SDL defaults `CMAKE_BUILD_TYPE` to RelWithDebInfo) |
| `sdl/cmake-summary.txt` | SDL 3.4.22 | the "SDL3 was configured with the following options" block of that cmake run |

## Notes

- glib: the `gvdb` subproject is fetched by meson from its wrap
  (`https://gitlab.gnome.org/GNOME/gvdb.git`, revision
  `2b42fc75f09dbe1cd1057580b5782b08f2dcb400`). It does not feed these headers.
- ibus: built with its meson build. Options: `-Dtests=false -Dxim=disabled
  -Dwayland=disabled -Dappindicator=false -Dengine=false -Dui=false
  -Dsetup=false -Dsystemd-services=disabled -Dlibnotify=false -Ddconf=disabled
  -Dgtk2=disabled -Dgtk3=false -Dgtk4=false -Demoji-dict=false
  -Dunicode-dict=false -Dintrospection=true -Dvapi=enabled -Dgtk-doc=false`.
  Introspection and vapi stay on because `tools/meson.build` uses the generated
  VAPI unconditionally, and pygobject (python-gi-dev) must be present because
  the configure summary reads `pyoverridesdir` unconditionally; neither the GIR
  nor the VAPI is built. ibus configures against Debian's glib 2.84.4 for its
  dependencies, but a native file sets `glib-mkenums` to the pinned glib
  2.90.3 build tree's configured script (`build/gobject/glib-mkenums`); the
  generated `build.ninja` command for `src/ibusenumtypes.h` was checked to name
  that script. The tree's `meson.config` has `IBUS_RELEASED=0`, so meson's
  project version is `1.5.35-rc1`; the header carries 1, 5, 35 only.
- pulseaudio: `.tarball-version` is needed because the tree has no `.git`;
  meson reports version `17.0` and the header gives `"17.0.0"`.
- alsa-lib: `SND_LIB_EXTRAVER` is `1000000` because the fourth version
  component of `1.2.16.1` falls through to the default branch of
  `acinclude.m4`.
- SDL: every Linux backend -dev package was installed (X11 and its extensions,
  wayland, wayland-protocols, libxkbcommon, libdecor-0, EGL/GL/GLES, libdrm,
  libgbm, ALSA, PulseAudio, PipeWire, JACK, sndio, D-Bus, IBus, libudev,
  libusb-1.0, liburing, fribidi, libthai, Vulkan). They were installed after
  every other capture, so they did not affect the other files. Dynamic-load
  sonames in `SDL_build_config.h` are those of Debian 13's packages. The
  summary's `Platform:` line is the Docker VM kernel (`Linux-7.0.14-linuxkit`), not a Debian kernel, and
  `Compiler:` is `/usr/bin/cc`.
- Pins: the fixtures were captured from the tag trees that `build.zig.zon`
  pinned on that date (git URLs at the tags above), and `capture.sh`'s mounts
  name those trees' package hashes. The pins have since moved (see the top of
  `build/linux.zig`). Upstreams on GitLab (glib, D-Bus, wayland, PulseAudio,
  PipeWire, libX11, libXcursor) are pinned at GitLab's archives of only the
  paths of the same tags that the build reads. IBus and FriBidi are pinned at
  their release archives. Of the mounted trees, only alsa-lib's and SDL's are
  still pins. Re-running `capture.sh` means fetching the other tag trees again
  (IBus's release archive has no meson build at all). The sources the
  fixtures were made from are unchanged. libXcursor's `Xcursor.h` is now
  configured by the build from the tag's `Xcursor.h.in`, the same input
  `configure` read here. `build/linux/configured_test.zig` passing against
  the current pins shows the headers did not change.
