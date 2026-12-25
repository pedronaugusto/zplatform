# Third-party files

The files of other projects that SDL's Linux build reads: their headers, the
templates the build configures some headers from, and the C sources of the two
programs it runs, `wayland-scanner` and FriBidi's `gen-unicode-version`. They
are here so that a build for Linux downloads none of them.

These files are not zplatform's and not under its licence. Each is under its
own project's, which its own notice or the table below names. Every file is
byte for byte upstream's at the version given, at its path in that project's
tree. What the build configures or generates from them goes to the build
cache, and none of it is kept here.

`files.zon` lists each file with its SHA-256, and a test holds the folder to it.
[UPSTREAM.md](../UPSTREAM.md#the-files-of-the-linux-build) says where each
project's files are taken from, and how they are updated and compared with
upstream.

## The projects

The files counted include the project's licence text, where it stands here.
The copyright holders are those the notices in these files give.

| Project | Version | Files | Licence | Copyright holders |
|---|---|---|---|---|
| [alsa-lib](https://github.com/alsa-project/alsa-lib) | 1.2.16.1 | 23 | LGPL-2.1-or-later | none stated; the authors named are Jaroslav Kysela, Abramo Bagnara and Takashi Iwai |
| [dbus](https://gitlab.freedesktop.org/dbus/dbus) | 1.16.6 | 22 | AFL-2.1 OR GPL-2.0-or-later; `dbus-arch-deps.h.in`: AFL-2.0 OR GPL-2.0-or-later | Red Hat Inc.; CodeFactory AB; Nokia Corporation |
| [expat](https://github.com/libexpat/libexpat) | 2.11.0 | 30 | MIT; `lib/siphash.h`: CC0-1.0 | Sebastian Pipping; Clark Cooper; Thai Open Source Software Center Ltd; Fred L. Drake, Jr.; Karl Waclawek; Greg Stein; Rhodri James; David Loffredo; Matthew Fernandez; Braian Plaku; Nick Begg; Alfonso Gregory; Hanno Böck; Sony Corporation (Snild Dolkow); Steven Solie; Donghee Na; Kartik Kenchi; Cristian Rodríguez; Thomas Beutlich; Taichi Haradaguchi; Yury Gribov; Ben Wagner; Vadim Zeitlin; Pascal Cuoq; Anton Maklakov; Benjamin Peterson; Sean McBride; Martin Ettl; Thijs Schreijer; Xisco Fauli; Matthew Wozniczka; Florian Schmaus; Brooks Davis; Orgad Shaneh; Eric Rahm; Gaurav; Gustavo Grieco; Ed Schouten; Václav Slavík; Viktor Szakats; Chanho Park; Rolf Eike Beer; Hans Wennborg; Marco Maggi; Mariusz Zaborski; Samanta Navarro; Jeffrey Walton; Jann Horn; Owain Davies; Berkay Eren Ürün; Atrem Borovik; Rosen Penev; Francesco Bertolaccini; Christian Ng; Haris Hussain; Evgeny Kotkov; Darren Carreras; Alberto Maschietto; Zeyou Liu; Stan Ulbrych; Filippo Tedeschi; Junki Lee; Shani Yosef; Pu Cheng; Don Lewis; Alexander Bluhm; Benbuck Nason; José Gutiérrez de la Concha; Afonso Januário; Boris Kolpackov |
| [fribidi](https://github.com/fribidi/fribidi) | 1.0.18 | 28 | LGPL-2.1-or-later; `lib/fribidi-config.h.in`: public domain; `gen.tab/unidata/`: Unicode-3.0 | Sharif FarsiWeb, Inc.; Behdad Esfahbod; Dov Grobgeld; Unicode®, Inc. |
| [glib](https://gitlab.gnome.org/GNOME/glib) | 2.90.3 | 266 | LGPL-2.1-or-later | Red Hat, Inc.; Peter Mattis, Spencer Kimball and Josh MacDonald; Codethink Limited; Collabora, Ltd; Canonical Limited; Christian Kellner, Samuel Cormier-Iijima; Tim Janik and Red Hat, Inc.; Ryan Lortie; Emmanuele Bassi; Lars Uebernickel; Christian Hergert; Endless OS Foundation, LLC; Igalia S.L.; Colin Walters; Matthias Clasen; Tim Janik; Imendio AB; Garrett Regier; Clemens N. Buss; NICE s.r.l.; Alexander Larsson; Hans Breuer; Stef Walter; Iain Lane, Xavier Claessens; Anders Carlsson; Peter Mattis, Red Hat, Inc.; Scott Wimer; Marco Barisione; Alexandros Theodotou; Tom Tromey; Intel Corp.; Collabora Inc. |
| [ibus](https://github.com/ibus/ibus) | 1.5.35 | 43 | LGPL-2.1-or-later; `src/ibusaccelgroup.h`: LGPL-2.0-or-later | Red Hat, Inc.; Peng Huang; Takao Fujiwara; Tim Janik; Google, Inc. |
| [jack2](https://github.com/jackaudio/jack2) | 1.9.22 | 5 | LGPL-2.1-or-later, as each of these files says; the project's own COPYING is the GPL 2, for the rest of it | Paul Davis; Jack O'Quin; Grame |
| [libdecor](https://gitlab.freedesktop.org/libdecor/libdecor) | 0.2.5 | 2 | MIT | Red Hat Inc.; Jonas Ådahl; Christian Rauch |
| [libdrm](https://gitlab.freedesktop.org/mesa/drm) | 2.4.134 | 4 | MIT | Precision Insight, Inc., Cedar Park, Texas; VA Linux Systems, Inc., Sunnyvale, California; Dave Airlie; Jakob Bornecrantz; Red Hat Inc.; Tungsten Graphics, Inc., Cedar Park, TX., USA; Intel Corporation; Tungsten Graphics, Inc., Cedar Park, Texas |
| [libthai](https://github.com/tlwg/libthai) | 0.1.30 | 3 | LGPL-2.1-or-later | Theppitak Karoonboonyanan |
| [libusb](https://github.com/libusb/libusb) | 1.0.30 | 1 | LGPL-2.1-or-later | Johannes Erdfelt; Daniel Drake; Pete Batard; Nathan Hjelm; Chris Dickens |
| [libx11](https://gitlab.freedesktop.org/xorg/lib/libx11) | 1.8.14 | 7 | MIT and its X11 variants | The Open Group; Digital Equipment Corporation, Maynard, Massachusetts; Silicon Graphics Computer Systems, Inc.; Keith Packard |
| [libxcursor](https://gitlab.freedesktop.org/xorg/lib/libxcursor) | 1.2.3 | 1 | MIT and its X11 variants | Thomas E. Dickey; Keith Packard |
| [libxext](https://gitlab.freedesktop.org/xorg/lib/libxext) | 1.3.7 | 6 | MIT and its X11 variants | The Open Group; Hewlett-Packard Company; Peter Hutterer; Digital Equipment Corporation, Maynard, Massachusetts |
| [libxfixes](https://gitlab.freedesktop.org/xorg/lib/libxfixes) | 6.0.2 | 1 | MIT and its X11 variants | Oracle and/or its affiliates; Red Hat, Inc.; Keith Packard, member of The XFree86 Project, Inc. |
| [libxi](https://gitlab.freedesktop.org/xorg/lib/libxi) | 1.8.4 | 2 | MIT and its X11 variants | The Open Group; Hewlett-Packard Company, Palo Alto, California; Red Hat, Inc. |
| [libxkbcommon](https://github.com/xkbcommon/libxkbcommon) | 1.13.3 | 6 | MIT and its variants; `xkbcommon.h`: HPND | The Open Group; Digital Equipment Corporation, Maynard, Massachusetts; Daniel Stone; Ran Benita; Intel Corporation; Oracle and/or its affiliates; Dan Nicholson; Silicon Graphics Computer Systems, Inc. |
| [libxrandr](https://gitlab.freedesktop.org/xorg/lib/libxrandr) | 1.5.5 | 1 | MIT and its X11 variants | Compaq Computer Corporation, Inc.; Hewlett-Packard Company, Inc.; Intel Corporation; Red Hat, Inc. |
| [libxrender](https://gitlab.freedesktop.org/xorg/lib/libxrender) | 0.9.13 | 1 | MIT and its X11 variants | SuSE, Inc. |
| [libxscrnsaver](https://gitlab.freedesktop.org/xorg/lib/libxscrnsaver) | 1.2.5 | 1 | MIT and its X11 variants | X Consortium |
| [libxtst](https://gitlab.freedesktop.org/xorg/lib/libxtst) | 1.2.6 | 1 | MIT and its X11 variants | The Open Group |
| [mesa](https://gitlab.freedesktop.org/mesa/mesa) | 26.3.2 | 5 | MIT | Brian Paul; Intel Corporation; VMware, Inc.; The Khronos Group Inc. |
| [pipewire](https://gitlab.freedesktop.org/pipewire/pipewire) | 1.6.12 | 119 | MIT | Wim Taymans; Carlos Rafael Giani; PipeWire authors; Red Hat, Inc. |
| [pulseaudio](https://gitlab.freedesktop.org/pulseaudio/pulseaudio) | 17.0 | 27 | LGPL-2.1-or-later; `src/pulse/version.h.in`: LGPL-2.0-or-later | Lennart Poettering; Pierre Ossman for Cendio AB; Intel Corporation; Collabora Multimedia; Arun Raghavan |
| [sndio](https://sndio.org) | 1.10.0 | 2 | ISC | Alexandre Ratchov |
| [systemd](https://github.com/systemd/systemd) | 263 | 1 | LGPL-2.1-or-later | none stated |
| [wayland](https://gitlab.freedesktop.org/wayland/wayland) | 1.26.0 | 11 | MIT | Kristian Høgsberg; Intel Corporation; Benjamin Franzke; Collabora, Ltd; Red Hat, Inc.; Jason Ekstrand |
| [xorgproto](https://gitlab.freedesktop.org/xorg/proto/xorgproto) | 2026.1 | 25 | MIT and its X11 variants | The Open Group; Digital Equipment Corporation, Maynard, Massachusetts; Red Hat, Inc.; Silicon Graphics Computer Systems, Inc.; Hewlett-Packard Company, Palo Alto, California; Hewlett-Packard Company; Compaq Computer Corporation; Hewlett Packard Company; Intel Corporation; SuSE, Inc.; X Consortium; Oracle and/or its affiliates; Keith Packard, member of The XFree86 Project, Inc. |

## The licence texts

`COPYING` or `LICENSE` in a project's folder is that project's own, and so are
dbus's `LICENSES`, mesa's `licenses/MIT` and xorgproto's `COPYING-x11proto`. The
text of the LGPL 2.1, which the files of alsa-lib, fribidi, glib, ibus, jack2, libthai,
libusb, pulseaudio and systemd are under, is
[fribidi/COPYING](fribidi/COPYING). The other files carry their terms in their
own notices, or name them there by SPDX identifier.

These files have no notice of their own, and are under their project's licence:

- alsa-lib: `configure.ac`, `include/Makefile.am`
- expat: `expat_config.h.cmake`
- fribidi: `lib/fribidi-begindecls.h`, `lib/fribidi-enddecls.h`
- glib: `gio/meson.build`, `glib/glibconfig.h.in`,
  `gobject/glib-enumtypes.h.template`
- xorgproto: `include/X11/Xatom.h`

fribidi's `gen.tab/unidata/BidiMirroring.txt` and `ReadMe.txt` are parts of the
Unicode Character Database, under this licence of Unicode's, from
<https://www.unicode.org/license.txt>:

```text
UNICODE LICENSE V3

COPYRIGHT AND PERMISSION NOTICE

Copyright © 1991-2026 Unicode, Inc.

NOTICE TO USER: Carefully read the following legal agreement. BY
DOWNLOADING, INSTALLING, COPYING OR OTHERWISE USING DATA FILES, AND/OR
SOFTWARE, YOU UNEQUIVOCALLY ACCEPT, AND AGREE TO BE BOUND BY, ALL OF THE
TERMS AND CONDITIONS OF THIS AGREEMENT. IF YOU DO NOT AGREE, DO NOT
DOWNLOAD, INSTALL, COPY, DISTRIBUTE OR USE THE DATA FILES OR SOFTWARE.

Permission is hereby granted, free of charge, to any person obtaining a
copy of data files and any associated documentation (the "Data Files") or
software and any associated documentation (the "Software") to deal in the
Data Files or Software without restriction, including without limitation
the rights to use, copy, modify, merge, publish, distribute, and/or sell
copies of the Data Files or Software, and to permit persons to whom the
Data Files or Software are furnished to do so, provided that either (a)
this copyright and permission notice appear with all copies of the Data
Files or Software, or (b) this copyright and permission notice appear in
associated Documentation.

THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
THIRD PARTY RIGHTS.

IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED IN THIS NOTICE
BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR CONSEQUENTIAL DAMAGES,
OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THE DATA
FILES OR SOFTWARE.

Except as contained in this notice, the name of a copyright holder shall
not be used in advertising or otherwise to promote the sale, use or other
dealings in these Data Files or Software without prior written
authorization of the copyright holder.
```

## Left out

`X11/Xdefs.h` of xorgproto, whose notice grants no permission. Only
`X11/extensions/render.h` includes it, and only after `X11/X.h`, which declares
the types of it that `render.h` uses; no file here and no source of SDL uses the
others. The build writes an empty one.
