/* What the headers build/linux.zig configures say of the compiler and the C
 * library, compared with the compiler and the C library. build/linux/probes.zig
 * compiles this file for each Linux target, with the include directories of
 * SDL's Linux build and -Werror=format. */
#include <alloca.h>
#include <poll.h>
#include <pthread.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/socket.h>
#include <sys/types.h>

#include <X11/Xlib.h>
#include <X11/XlibConf.h>
#include <X11/Xcursor/Xcursor.h>
#include <alsa/asoundlib.h>
#include <dbus/dbus.h>
#include <fribidi.h>
#include <gio/gio.h>
#include <glib-object.h>
#include <glib.h>
#include <gmodule.h>
#include <ibus.h>
#include <pipewire/version.h>
#include <pulse/version.h>
#include <wayland-version.h>

#define SAME(A, B) __builtin_types_compatible_p(A, B)
/* The comma operator turns an array into a pointer and leaves any other type
 * as it is. */
#define IS_ARRAY(T) (!SAME(T, __typeof__((void)0, *(T *)0)))

/* -- glib: glibconfig.h -------------------------------------------------- */

_Static_assert(sizeof(gint16) == 2 && (gint16)-1 < 0, "gint16");
_Static_assert(sizeof(guint16) == 2 && (guint16)-1 > 0, "guint16");
_Static_assert(sizeof(gint32) == 4 && (gint32)-1 < 0, "gint32");
_Static_assert(sizeof(guint32) == 4 && (guint32)-1 > 0, "guint32");
_Static_assert(sizeof(gint64) == 8 && (gint64)-1 < 0, "gint64");
_Static_assert(sizeof(guint64) == 8 && (guint64)-1 > 0, "guint64");
_Static_assert(SAME(__typeof__(G_GINT64_CONSTANT(1)), gint64), "G_GINT64_CONSTANT");
_Static_assert(SAME(__typeof__(G_GUINT64_CONSTANT(1)), guint64), "G_GUINT64_CONSTANT");
_Static_assert(GLIB_SIZEOF_VOID_P == sizeof(void *), "GLIB_SIZEOF_VOID_P");
_Static_assert(GLIB_SIZEOF_LONG == sizeof(long), "GLIB_SIZEOF_LONG");
_Static_assert(GLIB_SIZEOF_SIZE_T == sizeof(size_t), "GLIB_SIZEOF_SIZE_T");
_Static_assert(GLIB_SIZEOF_SSIZE_T == sizeof(ssize_t), "GLIB_SIZEOF_SSIZE_T");
_Static_assert(SAME(gsize, size_t), "gsize");
_Static_assert(SAME(gssize, ssize_t), "gssize");
_Static_assert(G_MAXSIZE == SIZE_MAX, "G_MAXSIZE");
_Static_assert(G_MAXSSIZE == PTRDIFF_MAX, "G_MAXSSIZE");
_Static_assert(G_MINSSIZE == PTRDIFF_MIN, "G_MINSSIZE");
_Static_assert(sizeof(gintptr) == sizeof(void *) && (gintptr)-1 < 0, "gintptr");
_Static_assert(sizeof(guintptr) == sizeof(void *) && (guintptr)-1 > 0, "guintptr");
_Static_assert(sizeof(glong) == sizeof(void *), "GPOINTER_TO_INT goes through glong");

#if __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
_Static_assert(G_BYTE_ORDER == G_LITTLE_ENDIAN, "G_BYTE_ORDER");
#define LITTLE_ONE(T) 1
#define BIG_ONE(T) ((guint64)1 << (8 * sizeof(T) - 8))
#else
_Static_assert(G_BYTE_ORDER == G_BIG_ENDIAN, "G_BYTE_ORDER");
#define LITTLE_ONE(T) ((guint64)1 << (8 * sizeof(T) - 8))
#define BIG_ONE(T) 1
#endif
/* Each conversion of 1, which is itself or has its one bit in the top byte.
 * They are constant without optimization only: GLib then uses no assembly. */
#define ORDER(NAME, T) _Static_assert(NAME##_TO_LE(1) == LITTLE_ONE(T) && NAME##_TO_BE(1) == BIG_ONE(T), #NAME)
ORDER(GINT16, gint16);
ORDER(GUINT16, guint16);
ORDER(GINT32, gint32);
ORDER(GUINT32, guint32);
ORDER(GINT64, gint64);
ORDER(GUINT64, guint64);
ORDER(GLONG, glong);
ORDER(GULONG, gulong);
ORDER(GINT, gint);
ORDER(GUINT, guint);
ORDER(GSSIZE, gssize);
ORDER(GSIZE, gsize);

#ifdef G_VA_COPY_AS_ARRAY
_Static_assert(IS_ARRAY(va_list), "G_VA_COPY_AS_ARRAY is set, and va_list is no array");
#else
_Static_assert(!IS_ARRAY(va_list), "G_VA_COPY_AS_ARRAY is not set, and va_list is an array");
#endif

_Static_assert(G_IO_IN == POLLIN && G_IO_OUT == POLLOUT && G_IO_PRI == POLLPRI, "GLIB_SYSDEF_POLL*");
_Static_assert(G_IO_HUP == POLLHUP && G_IO_ERR == POLLERR && G_IO_NVAL == POLLNVAL, "GLIB_SYSDEF_POLL*");
_Static_assert(SAME(__typeof__(((struct pollfd *)0)->fd), int), "G_POLLFD_FORMAT");
_Static_assert(GLIB_SYSDEF_AF_UNIX == AF_UNIX, "GLIB_SYSDEF_AF_UNIX");
_Static_assert(GLIB_SYSDEF_AF_INET == AF_INET, "GLIB_SYSDEF_AF_INET");
_Static_assert(GLIB_SYSDEF_AF_INET6 == AF_INET6, "GLIB_SYSDEF_AF_INET6");
_Static_assert(GLIB_SYSDEF_MSG_OOB == MSG_OOB, "GLIB_SYSDEF_MSG_OOB");
_Static_assert(GLIB_SYSDEF_MSG_PEEK == MSG_PEEK, "GLIB_SYSDEF_MSG_PEEK");
_Static_assert(GLIB_SYSDEF_MSG_DONTROUTE == MSG_DONTROUTE, "GLIB_SYSDEF_MSG_DONTROUTE");
_Static_assert(SAME(GPid, pid_t), "GPid");

_Static_assert(G_DIR_SEPARATOR == '/' && G_SEARCHPATH_SEPARATOR == ':', "path separators");

/* glib's meson.build: the builtin exists and is lock free. */
#if !defined G_ATOMIC_LOCK_FREE || !defined __GCC_HAVE_SYNC_COMPARE_AND_SWAP_4
#error "G_ATOMIC_LOCK_FREE"
#endif
#if !defined G_THREADS_IMPL_POSIX || !defined G_OS_UNIX || !defined GLIB_HAVE_ALLOCA_H
#error "glibconfig.h: threads, system or alloca.h"
#endif

/* -- dbus: dbus-arch-deps.h ---------------------------------------------- */

_Static_assert(sizeof(dbus_int64_t) == 8 && (dbus_int64_t)-1 < 0, "dbus_int64_t");
_Static_assert(sizeof(dbus_uint64_t) == 8 && (dbus_uint64_t)-1 > 0, "dbus_uint64_t");
_Static_assert(sizeof(dbus_int32_t) == 4 && (dbus_int32_t)-1 < 0, "dbus_int32_t");
_Static_assert(sizeof(dbus_uint32_t) == 4 && (dbus_uint32_t)-1 > 0, "dbus_uint32_t");
_Static_assert(sizeof(dbus_int16_t) == 2 && (dbus_int16_t)-1 < 0, "dbus_int16_t");
_Static_assert(sizeof(dbus_uint16_t) == 2 && (dbus_uint16_t)-1 > 0, "dbus_uint16_t");
_Static_assert(SAME(__typeof__(DBUS_INT64_CONSTANT(1)), dbus_int64_t), "DBUS_INT64_CONSTANT");
_Static_assert(SAME(__typeof__(DBUS_UINT64_CONSTANT(1)), dbus_uint64_t), "DBUS_UINT64_CONSTANT");
_Static_assert(DBUS_SIZEOF_VOID_P == sizeof(void *), "DBUS_SIZEOF_VOID_P");

/* -- fribidi: fribidi-config.h -------------------------------------------- */

_Static_assert(FRIBIDI_SIZEOF_INT == sizeof(int), "FRIBIDI_SIZEOF_INT");
#ifdef FRIBIDI_BUILT_WITH_MSVC
#error "FRIBIDI_BUILT_WITH_MSVC"
#endif

/* -- libX11: XlibConf.h ---------------------------------------------------- */

/* Set with threads, which <pthread.h> above gives. */
#if !defined XTHREADS || !defined XUSE_MTSAFE_API
#error "XlibConf.h: threads"
#endif

/* -- The printf formats: the compiler checks each against its argument. --- */

void formats(void);
void formats(void) {
  printf("%" G_GINT16_FORMAT "%" G_GUINT16_FORMAT "%" G_GINT16_MODIFIER "x", (gint16)0, (guint16)0, (guint16)0);
  printf("%" G_GINT32_FORMAT "%" G_GUINT32_FORMAT "%" G_GINT32_MODIFIER "x", (gint32)0, (guint32)0, (guint32)0);
  printf("%" G_GINT64_FORMAT "%" G_GUINT64_FORMAT "%" G_GINT64_MODIFIER "x", (gint64)0, (guint64)0, (guint64)0);
  printf("%" G_GSSIZE_FORMAT "%" G_GSIZE_FORMAT "%" G_GSIZE_MODIFIER "x", (gssize)0, (gsize)0, (gsize)0);
  printf("%" G_GINTPTR_FORMAT "%" G_GUINTPTR_FORMAT "%" G_GINTPTR_MODIFIER "x", (gintptr)0, (guintptr)0, (guintptr)0);
  printf("%" G_GSSIZE_MODIFIER "d", (gssize)0);
  printf(G_POLLFD_FORMAT "%" G_PID_FORMAT, 0, (GPid)0);
  printf("%" DBUS_INT64_MODIFIER "d%" DBUS_INT64_MODIFIER "u", (dbus_int64_t)0, (dbus_uint64_t)0);
}
