#!/usr/bin/env bash
# Captures the configured headers that upstream projects' own build systems
# generate for x86_64-linux-gnu. Provenance only: the Zig build never runs it.
# The captured files are reference data for tests; they are not edited.
#
# Runs INSIDE a debian:trixie (linux/amd64) container. Invoked from the
# repository root as:
#
#   docker run --rm --platform linux/amd64 --cpus=3 -e JOBS=3 \
#     -v "$PWD/tests/linux/capture.sh":/capture.sh:ro \
#     -v "$PWD/zig-pkg/N-V-__8AAMxBNwNkIyYl0t4-nIjGMpwLuYi4IK89F0t5i9bE":/src/glib:ro \
#     -v "$PWD/zig-pkg/N-V-__8AAFaQswAA1rVRUN7tMRnFC1EYTFao1eSAPayEWlrT":/src/ibus:ro \
#     -v "$PWD/zig-pkg/N-V-__8AABeLagC11SSG4iCPGfl0vo80BWls_eBeCMNUWKt5":/src/dbus:ro \
#     -v "$PWD/zig-pkg/N-V-__8AAA46JQABKU7sa-6xGUAN44uFsYSUS_w79UVuu7qo":/src/wayland:ro \
#     -v "$PWD/zig-pkg/N-V-__8AACQ2RADoahGXBHOr7fJYspVVN8sMHwQn2C-kzECe":/src/alsa-lib:ro \
#     -v "$PWD/zig-pkg/N-V-__8AALcU3gBy7E1tyl8utsMNNOJPCMwJBHEjNlodv9eB":/src/pulseaudio:ro \
#     -v "$PWD/zig-pkg/N-V-__8AAFw13wBfy29agQNae4CzAZQdvHrXW_K5mbAzl7Ew":/src/pipewire:ro \
#     -v "$PWD/zig-pkg/N-V-__8AAFKtEAEBv9IW84iy0UIW8JvfIvBvnmRT7Kr81xaM":/src/fribidi:ro \
#     -v "$PWD/zig-pkg/N-V-__8AAAEGxQC3L4518rIZ6B8VrAtYcM8As4gAAoB8pTQ-":/src/libx11:ro \
#     -v "$PWD/zig-pkg/N-V-__8AAKtlAgAAqwksheZkCSajEEPpi2XivNet-_3hZyz2":/src/libxcursor:ro \
#     -v "$PWD/zig-pkg/N-V-__8AAIq1-QLLhsCYdRs17M-rIDjMhn4_QfAlQWDnaLJq":/src/sdl:ro \
#     -v "$PWD/tests/linux/x86_64-linux-gnu":/out \
#     -v "$LOGDIR":/logs \
#     debian:trixie@sha256:a6a49c76a9f57125e5351d1fabd20e68b6ee5a0d4a2346dc95e793f240f081c9 \
#     bash /capture.sh /src /out /logs
#
# Arguments: <source root holding one read-only tree per project> <output dir>
# [<log dir>]. Sources are copied into /work before building. Each project
# runs in its own subshell: a failure is recorded in <log dir>/status.txt and
# the next project still runs. ONLY="glib ibus ..." restricts the run to the
# named stages (debugging aid; the fixtures come from a full run). The SDL backend -dev packages are installed
# only after every other project is done, so they cannot change those results.
set -uo pipefail

SRC=${1:?source root}
OUT=${2:?output dir}
LOGS=${3:-/work/logs}
JOBS=${JOBS:-3}
W=/work
mkdir -p "$W" "$OUT" "$LOGS"
: > "$LOGS/status.txt"
export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8

put() { # put <built file> <fixture path relative to OUT>
	mkdir -p "$(dirname "$OUT/$2")"
	cp "$1" "$OUT/$2"
	echo "captured $2" >> "$LOGS/status.txt"
}

stage() { # stage <name> <function>: run in a subshell with errexit on
	local name=$1 fn=$2 rc t0=$SECONDS
	echo "== $name" | tee -a "$LOGS/status.txt"
	( set -euxo pipefail; "$fn" ) > "$LOGS/$name.log" 2>&1
	rc=$?
	echo "$name rc=$rc ($((SECONDS - t0))s)" | tee -a "$LOGS/status.txt"
	[ $rc -eq 0 ] || tail -n 30 "$LOGS/$name.log" | sed 's/^/    /' >> "$LOGS/status.txt"
}

copy_src() { rm -rf "$W/$1"; cp -a "$SRC/$1" "$W/$1"; cd "$W/$1"; }

base_packages() {
	apt-get update
	apt-get install -y --no-install-recommends \
		build-essential pkgconf python3 git ca-certificates \
		meson ninja-build cmake autoconf automake libtool gettext \
		libpcre2-dev libffi-dev zlib1g-dev libmount-dev \
		valac libglib2.0-dev libdbus-1-dev iso-codes \
		gobject-introspection libgirepository1.0-dev python-gi-dev python3-gi \
		libexpat1-dev libxml2-dev libsndfile1-dev \
		xutils-dev xtrans-dev libxcb1-dev x11proto-dev \
		libx11-dev libxrender-dev libxfixes-dev
}

glib() {
	copy_src glib
	meson setup build -Dtests=false -Dintrospection=disabled \
		-Dman-pages=disabled -Ddocumentation=false
	ninja -C build -j"$JOBS" \
		glib/gversionmacros.h glib/glib-visibility.h \
		gobject/gobject-visibility.h gio/gio-visibility.h \
		gmodule/gmodule-visibility.h gobject/glib-enumtypes.h \
		gio/gioenumtypes.h
	for f in glib/glibconfig.h glib/gversionmacros.h glib/glib-visibility.h \
		gobject/gobject-visibility.h gio/gio-visibility.h \
		gmodule/gmodule-visibility.h gobject/glib-enumtypes.h \
		gio/gioenumtypes.h; do
		put "build/$f" "glib/$f"
	done
	python3 build/gobject/glib-mkenums --version
}

ibus() {
	copy_src ibus
	# ibus's meson build references the generated VAPI unconditionally
	# (tools/meson.build), so introspection and vapi must stay on; only
	# src/ibusenumtypes.h is built, so neither actually runs. Its summary()
	# reads pyoverridesdir unconditionally, which is only set when
	# pygobject-3.0 is found, hence python-gi-dev in the base packages.
	# Point meson's gnome module at the pinned glib's glib-mkenums (the
	# configured script in the glib build tree), not Debian's.
	local mk=$W/glib/build/gobject/glib-mkenums
	test -f "$mk"
	printf "[binaries]\nglib-mkenums = '%s'\n" "$mk" > "$W/ibus-native.ini"
	meson setup build --native-file "$W/ibus-native.ini" \
		-Dtests=false -Dxim=disabled -Dwayland=disabled \
		-Dappindicator=false -Dengine=false -Dui=false -Dsetup=false \
		-Dsystemd-services=disabled -Dlibnotify=false -Ddconf=disabled \
		-Dgtk2=disabled -Dgtk3=false -Dgtk4=false -Demoji-dict=false \
		-Dunicode-dict=false -Dintrospection=true -Dvapi=enabled \
		-Dgtk-doc=false
	ninja -C build -j"$JOBS" src/ibusenumtypes.h
	grep -A2 '^build src/ibusenumtypes.h' build/build.ninja
	grep -A2 '^build src/ibusenumtypes.h' build/build.ninja | grep -q -- "$mk"
	put build/src/ibusversion.h ibus/src/ibusversion.h
	put build/src/ibusenumtypes.h ibus/src/ibusenumtypes.h
}

dbus() {
	copy_src dbus
	meson setup build -Dmodular_tests=disabled -Ddoxygen_docs=disabled \
		-Dxml_docs=disabled -Dducktype_docs=disabled -Dqt_help=disabled
	put build/dbus/dbus-arch-deps.h dbus/dbus/dbus-arch-deps.h
}

wayland() {
	copy_src wayland
	meson setup build -Ddocumentation=false -Dtests=false -Ddtd_validation=false
	put build/src/wayland-version.h wayland/src/wayland-version.h
}

alsa_lib() {
	copy_src alsa-lib
	autoreconf -fi
	./configure
	make -C include version.h
	put include/asoundlib.h alsa-lib/include/asoundlib.h
	put include/version.h alsa-lib/include/version.h
}

pulseaudio() {
	copy_src pulseaudio
	echo 17.0 > .tarball-version
	meson setup build -Dauto_features=disabled -Ddaemon=false \
		-Ddoxygen=false -Dman=false -Dtests=false
	put build/src/pulse/version.h pulseaudio/src/pulse/version.h
}

pipewire() {
	copy_src pipewire
	meson setup build -Dauto_features=disabled -Dsession-managers=[] \
		-Dexamples=disabled -Dtests=disabled -Dman=disabled -Ddocs=disabled
	put build/src/pipewire/version.h pipewire/src/pipewire/version.h
}

fribidi() {
	copy_src fribidi
	meson setup build -Ddocs=false -Dtests=false
	ninja -C build -j"$JOBS" gen.tab/fribidi-unicode-version.h
	put build/lib/fribidi-config.h fribidi/lib/fribidi-config.h
	put build/gen.tab/fribidi-unicode-version.h fribidi/gen.tab/fribidi-unicode-version.h
}

libx11() {
	copy_src libx11
	autoreconf -fi
	./configure
	put include/X11/XlibConf.h libx11/include/X11/XlibConf.h
}

libxcursor() {
	copy_src libxcursor
	autoreconf -fi
	./configure
	put include/X11/Xcursor/Xcursor.h libxcursor/include/X11/Xcursor/Xcursor.h
}

sdl_packages() {
	apt-get install -y --no-install-recommends \
		libx11-dev libxext-dev libxrandr-dev libxi-dev libxfixes-dev \
		libxcursor-dev libxss-dev libxtst-dev \
		libwayland-dev wayland-protocols libxkbcommon-dev libdecor-0-dev \
		libegl-dev libgl-dev libgles-dev libdrm-dev libgbm-dev \
		libasound2-dev libpulse-dev libpipewire-0.3-dev libjack-jackd2-dev \
		libsndio-dev libdbus-1-dev libibus-1.0-dev libudev-dev \
		libusb-1.0-0-dev liburing-dev libfribidi-dev libthai-dev \
		libvulkan-dev
}

sdl() {
	copy_src sdl
	cmake -S . -B build 2>&1 | tee "$W/sdl-cmake.txt"
	local cfg
	cfg=$(find build -path '*/include-config-*/build_config/SDL_build_config.h')
	echo "$cfg"
	test "$(echo "$cfg" | wc -l)" -eq 1
	put "$cfg" sdl/SDL_build_config.h
	awk '/SDL3 was configured with the following options:/ {p=1}
	     /^-- Configuring done/ {p=0} p' "$W/sdl-cmake.txt" > "$W/cmake-summary.txt"
	test -s "$W/cmake-summary.txt"
	put "$W/cmake-summary.txt" sdl/cmake-summary.txt
}

versions() {
	cat /etc/debian_version
	uname -m
	meson --version
	ninja --version
	gcc --version | head -n 1
	python3 --version
	cmake --version | head -n 1
	autoconf --version | head -n 1
	automake --version | head -n 1
	libtoolize --version | head -n 1
	pkgconf --version
	valac --version
	[ ! -f "$W/glib/build/gobject/glib-mkenums" ] ||
		python3 "$W/glib/build/gobject/glib-mkenums" --version
	dpkg-query -W -f '${Package} ${Version}\n' \
		libc6 libglib2.0-dev xutils-dev libx11-dev libibus-1.0-dev \
		libpipewire-0.3-dev libpulse-dev libwayland-dev libdecor-0-dev \
		libasound2-dev wayland-protocols libxkbcommon-dev 2>/dev/null || true
}

want() { [ -z "${ONLY:-}" ] || [[ " $ONLY " == *" $1 "* ]]; }
T0=$SECONDS
stage packages base_packages
want glib && stage glib glib
want ibus && stage ibus ibus
want dbus && stage dbus dbus
want wayland && stage wayland wayland
want alsa-lib && stage alsa-lib alsa_lib
want pulseaudio && stage pulseaudio pulseaudio
want pipewire && stage pipewire pipewire
want fribidi && stage fribidi fribidi
want libx11 && stage libx11 libx11
want libxcursor && stage libxcursor libxcursor
want sdl-packages && stage sdl-packages sdl_packages
want sdl && stage sdl sdl
want versions && stage versions versions
echo "total ${SECONDS}s since start ($((SECONDS - T0))s)" | tee -a "$LOGS/status.txt"
