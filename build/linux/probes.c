/* What build/linux/config.zig says a check of SDL's CMake finds on a target,
 * used as the check uses it. build/linux/probes.zig compiles and links this
 * file for each Linux target, with the target's SDL_build_config.h.
 *
 * HAVE and IS_SET do not compile while the key is off. A key that is on for
 * some targets only stands in an #ifdef. */
#include "SDL_build_config.h"

#include <alloca.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <float.h>
#include <iconv.h>
#include <inttypes.h>
#include <langinfo.h>
#include <limits.h>
#include <linux/input.h>
#include <linux/kd.h>
#include <linux/keyboard.h>
#include <linux/videodev2.h>
#include <malloc.h>
#include <math.h>
#include <memory.h>
#include <poll.h>
#include <pthread.h>
#include <semaphore.h>
#include <setjmp.h>
#include <signal.h>
#include <spawn.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/auxv.h>
#include <sys/inotify.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>
#include <wchar.h>

/* The headers of third_party/. */
#include <libudev.h>
#include <X11/Xlib.h>
#include <X11/Xproto.h>
#include <X11/XKBlib.h>
#include <X11/extensions/XInput2.h>

#ifndef SDL_DISABLE_NEON
#include <arm_neon.h>
#endif
#ifndef SDL_DISABLE_SSE
#include <immintrin.h>
#endif

/* Written to, so that every function named below has to link. */
void *volatile keep;

#define IS_SET(KEY) _Static_assert(KEY, #KEY)
#define HAVE(KEY, NAME) IS_SET(KEY); keep = (void *)(NAME)

/* -- The compiler. SDL turns an instruction set on for one function at a time,
 * as here. --------------------------------------------------------------- */

#ifndef SDL_DISABLE_MMX
__attribute__((target("mmx"))) void mmx(__m64 *a) { *a = _mm_add_pi32(*a, *a); }
#endif
#ifndef SDL_DISABLE_SSE
__attribute__((target("sse"))) void sse(float *a) { _mm_storeu_ps(a, _mm_add_ps(_mm_loadu_ps(a), _mm_loadu_ps(a))); }
#endif
#ifndef SDL_DISABLE_SSE2
__attribute__((target("sse2"))) void sse2(double *a) { _mm_storeu_pd(a, _mm_add_pd(_mm_loadu_pd(a), _mm_loadu_pd(a))); }
#endif
#ifndef SDL_DISABLE_SSE3
__attribute__((target("sse3"))) void sse3(__m128i *a) { _mm_storeu_si128(a, _mm_lddqu_si128(a)); }
#endif
#ifndef SDL_DISABLE_SSE4_1
__attribute__((target("sse4.1"))) void sse4_1(__m128i *a) { *a = _mm_mullo_epi32(*a, *a); }
#endif
#ifndef SDL_DISABLE_SSE4_2
__attribute__((target("sse4.2"))) void sse4_2(__m128i *a) { *a = _mm_cmpgt_epi64(*a, *a); }
#endif
#ifndef SDL_DISABLE_AVX
__attribute__((target("avx"))) void avx(float *a) { _mm256_storeu_ps(a, _mm256_add_ps(_mm256_loadu_ps(a), _mm256_loadu_ps(a))); }
#endif
#ifndef SDL_DISABLE_AVX2
__attribute__((target("avx2"))) void avx2(__m256i *a) { *a = _mm256_add_epi32(*a, *a); }
#endif
#ifndef SDL_DISABLE_AVX512F
__attribute__((target("avx512f"))) void avx512f(float *a) { _mm512_storeu_ps(a, _mm512_add_ps(_mm512_loadu_ps(a), _mm512_loadu_ps(a))); }
#endif
#ifndef SDL_DISABLE_NEON
void neon(float *a) { vst1q_f32(a, vaddq_f32(vld1q_f32(a), vld1q_f32(a))); }
#endif

#ifndef SDL_DISABLE_DLOPEN_NOTES
__attribute__((used, aligned(4), section(".note.dlopen"))) static const struct {
  struct { int a; int b; int c; } hdr;
  char name[4];
  __attribute__((aligned(4))) char json[24];
} note = {{4, 0x407c0c0aU, 16}, "FDO", "[\"a\":{\"a\":\"1\",\"b\":\"2\"}]"};
#endif

/* The macros of math.h on a float, which must not become a double. */
#pragma clang diagnostic push
#pragma clang diagnostic error "-Wfloat-conversion"
int float_macros(float f, double d) {
  IS_SET(HAVE_ISINF); IS_SET(HAVE_ISINF_FLOAT_MACRO);
  IS_SET(HAVE_ISNAN); IS_SET(HAVE_ISNAN_FLOAT_MACRO);
  return isinf(d) + isinf(f) + isnan(d) + isnan(f);
}
#pragma clang diagnostic pop

int main(void) {
  int number = 0;
  IS_SET(HAVE_GCC_ATOMICS);
  __sync_lock_test_and_set(&number, 4);
  __sync_fetch_and_add(&number, 1);
  __sync_bool_compare_and_swap(&number, 5, 10);

  /* -- The C library's headers, included above ---------------------------- */
  IS_SET(HAVE_ALLOCA_H); IS_SET(HAVE_FLOAT_H); IS_SET(HAVE_ICONV_H);
  IS_SET(HAVE_INTTYPES_H); IS_SET(HAVE_LIMITS_H); IS_SET(HAVE_MALLOC_H);
  IS_SET(HAVE_MATH_H); IS_SET(HAVE_MEMORY_H); IS_SET(HAVE_SIGNAL_H);
  IS_SET(HAVE_STDARG_H); IS_SET(HAVE_STDDEF_H); IS_SET(HAVE_STDINT_H);
  IS_SET(HAVE_STDIO_H); IS_SET(HAVE_STDLIB_H); IS_SET(HAVE_STRING_H);
  IS_SET(HAVE_STRINGS_H); IS_SET(HAVE_SYS_TYPES_H); IS_SET(HAVE_WCHAR_H);

  /* -- Its functions ------------------------------------------------------- */
  HAVE(HAVE_MALLOC, malloc); HAVE(HAVE_ABS, abs); HAVE(HAVE__EXIT, _Exit);
  HAVE(HAVE_GETENV, getenv); HAVE(HAVE_SETENV, setenv);
  HAVE(HAVE_PUTENV, putenv); HAVE(HAVE_UNSETENV, unsetenv);
  HAVE(HAVE_BCOPY, bcopy); HAVE(HAVE_MEMSET, memset);
  HAVE(HAVE_MEMCPY, memcpy); HAVE(HAVE_MEMMOVE, memmove);
  HAVE(HAVE_MEMCMP, memcmp); HAVE(HAVE_INDEX, index);
  HAVE(HAVE_RINDEX, rindex); HAVE(HAVE_STRLEN, strlen);
  HAVE(HAVE_STRNLEN, strnlen); HAVE(HAVE_STRPBRK, strpbrk);
  HAVE(HAVE_STRCHR, strchr); HAVE(HAVE_STRRCHR, strrchr);
  HAVE(HAVE_STRSTR, strstr); HAVE(HAVE_STRTOK_R, strtok_r);
  HAVE(HAVE_STRCMP, strcmp); HAVE(HAVE_STRNCMP, strncmp);
  HAVE(HAVE_STRTOL, strtol); HAVE(HAVE_STRTOUL, strtoul);
  HAVE(HAVE_STRTOLL, strtoll); HAVE(HAVE_STRTOULL, strtoull);
  HAVE(HAVE_STRTOD, strtod); HAVE(HAVE_ATOI, atoi); HAVE(HAVE_ATOF, atof);
  HAVE(HAVE_WCSLEN, wcslen); HAVE(HAVE_WCSNLEN, wcsnlen);
  HAVE(HAVE_WCSSTR, wcsstr); HAVE(HAVE_WCSCMP, wcscmp);
  HAVE(HAVE_WCSNCMP, wcsncmp); HAVE(HAVE_WCSTOL, wcstol);
  HAVE(HAVE_VSSCANF, vsscanf); HAVE(HAVE_VSNPRINTF, vsnprintf);
  HAVE(HAVE_FSEEKO, fseeko);
#ifdef HAVE_FOPEN64
  HAVE(HAVE_FOPEN64, fopen64);
#endif
#ifdef HAVE_FSEEKO64
  HAVE(HAVE_FSEEKO64, fseeko64);
#endif
#ifdef HAVE_STRLCPY
  HAVE(HAVE_STRLCPY, strlcpy);
#endif
#ifdef HAVE_STRLCAT
  HAVE(HAVE_STRLCAT, strlcat);
#endif
#ifdef HAVE_WCSLCPY
  HAVE(HAVE_WCSLCPY, wcslcpy);
#endif
#ifdef HAVE_WCSLCAT
  HAVE(HAVE_WCSLCAT, wcslcat);
#endif

  HAVE(HAVE_ACOS, acos); HAVE(HAVE_ACOSF, acosf);
  HAVE(HAVE_ASIN, asin); HAVE(HAVE_ASINF, asinf);
  HAVE(HAVE_ATAN, atan); HAVE(HAVE_ATANF, atanf);
  HAVE(HAVE_ATAN2, atan2); HAVE(HAVE_ATAN2F, atan2f);
  HAVE(HAVE_CEIL, ceil); HAVE(HAVE_CEILF, ceilf);
  HAVE(HAVE_COPYSIGN, copysign); HAVE(HAVE_COPYSIGNF, copysignf);
  HAVE(HAVE_COS, cos); HAVE(HAVE_COSF, cosf);
  HAVE(HAVE_EXP, exp); HAVE(HAVE_EXPF, expf);
  HAVE(HAVE_FABS, fabs); HAVE(HAVE_FABSF, fabsf);
  HAVE(HAVE_FLOOR, floor); HAVE(HAVE_FLOORF, floorf);
  HAVE(HAVE_FMOD, fmod); HAVE(HAVE_FMODF, fmodf);
  HAVE(HAVE_LOG, log); HAVE(HAVE_LOGF, logf);
  HAVE(HAVE_LOG10, log10); HAVE(HAVE_LOG10F, log10f);
  HAVE(HAVE_LROUND, lround); HAVE(HAVE_LROUNDF, lroundf);
  HAVE(HAVE_MODF, modf); HAVE(HAVE_MODFF, modff);
  HAVE(HAVE_POW, pow); HAVE(HAVE_POWF, powf);
  HAVE(HAVE_ROUND, round); HAVE(HAVE_ROUNDF, roundf);
  HAVE(HAVE_SCALBN, scalbn); HAVE(HAVE_SCALBNF, scalbnf);
  HAVE(HAVE_SIN, sin); HAVE(HAVE_SINF, sinf);
  HAVE(HAVE_SQRT, sqrt); HAVE(HAVE_SQRTF, sqrtf);
  HAVE(HAVE_TAN, tan); HAVE(HAVE_TANF, tanf);
  HAVE(HAVE_TRUNC, trunc); HAVE(HAVE_TRUNCF, truncf);
#ifdef HAVE_ISINFF
  HAVE(HAVE_ISINFF, isinff);
#endif
#ifdef HAVE_ISNANF
  HAVE(HAVE_ISNANF, isnanf);
#endif

  /* -- The system's functions ---------------------------------------------- */
  HAVE(HAVE_FDATASYNC, fdatasync); HAVE(HAVE_GETHOSTNAME, gethostname);
  HAVE(HAVE_GETPAGESIZE, getpagesize); HAVE(HAVE_SYSCONF, sysconf);
  HAVE(HAVE_GETRESUID, getresuid); HAVE(HAVE_GETRESGID, getresgid);
  HAVE(HAVE_POSIX_FALLOCATE, posix_fallocate); HAVE(HAVE_PPOLL, ppoll);
  HAVE(HAVE_SIGACTION, sigaction); HAVE(HAVE_SIGTIMEDWAIT, sigtimedwait);
  HAVE(HAVE_SETJMP, setjmp); HAVE(HAVE_NANOSLEEP, nanosleep);
  HAVE(HAVE_CLOCK_GETTIME, clock_gettime); HAVE(HAVE_GMTIME_R, gmtime_r);
  HAVE(HAVE_LOCALTIME_R, localtime_r); HAVE(HAVE_NL_LANGINFO, nl_langinfo);
  HAVE(HAVE_GETAUXVAL, getauxval); HAVE(HAVE_ICONV, iconv_open);
  HAVE(HAVE_INOTIFY, inotify_init); HAVE(HAVE_INOTIFY_INIT1, inotify_init1);
  HAVE(HAVE_DLOPEN, dlopen); HAVE(SDL_LOADSO_DLOPEN, dlsym);
  IS_SET(HAVE_SA_SIGACTION); IS_SET(HAVE_ST_MTIM); IS_SET(HAVE_O_CLOEXEC);
  number += sizeof(((struct sigaction *)0)->sa_sigaction);
  number += sizeof(((struct stat *)0)->st_mtim) + O_CLOEXEC;
#ifdef HAVE_MEMFD_CREATE
  HAVE(HAVE_MEMFD_CREATE, memfd_create);
#endif

  HAVE(SDL_PROCESS_POSIX, posix_spawn); keep = (void *)posix_spawnp;
  keep = (void *)posix_spawn_file_actions_adddup2; keep = (void *)vfork;
#ifdef HAVE_POSIX_SPAWN_FILE_ACTIONS_ADDCHDIR_NP
  HAVE(HAVE_POSIX_SPAWN_FILE_ACTIONS_ADDCHDIR_NP, posix_spawn_file_actions_addchdir_np);
#endif

  HAVE(SDL_THREAD_PTHREAD, pthread_attr_init);
  HAVE(SDL_THREAD_PTHREAD_RECURSIVE_MUTEX, pthread_mutexattr_settype);
  HAVE(HAVE_PTHREAD_CONDATTR_SETCLOCK, pthread_condattr_setclock);
  HAVE(HAVE_PTHREAD_SETNAME_NP, pthread_setname_np);
  number += PTHREAD_MUTEX_RECURSIVE;
#ifdef HAVE_SEM_CLOCKWAIT
  HAVE(HAVE_SEM_CLOCKWAIT, sem_clockwait);
#endif
#ifdef HAVE_SEM_TIMEDWAIT
  HAVE(HAVE_SEM_TIMEDWAIT, sem_timedwait);
#endif

  /* -- The kernel's headers ------------------------------------------------- */
  IS_SET(HAVE_LINUX_INPUT_H); IS_SET(SDL_INPUT_LINUXEV);
  IS_SET(SDL_HAPTIC_LINUX); IS_SET(SDL_JOYSTICK_LINUX);
  IS_SET(SDL_INPUT_LINUXKD); IS_SET(SDL_CAMERA_DRIVER_V4L2);
  number += EVIOCGNAME(1) + KDGKBENT + KG_CTRL + VIDIOC_QUERYCAP;
  number += sizeof(struct kbentry);

  /* -- The headers of third_party/. Their libraries are not linked. --------- */
  IS_SET(HAVE_LIBUDEV_H); IS_SET(SDL_VIDEO_DRIVER_X11_HAS_XKBLIB);
  IS_SET(SDL_VIDEO_DRIVER_X11_SUPPORTS_GENERIC_EVENTS);
  IS_SET(SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_SCROLLINFO);
  IS_SET(SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_MULTITOUCH);
  IS_SET(SDL_VIDEO_DRIVER_X11_XINPUT2_SUPPORTS_GESTURE);
  number += sizeof(XGetEventData((Display *)0, (XGenericEventCookie *)0));
  number += sizeof(XIScrollClassInfo) + sizeof(XITouchClassInfo) + XI_TouchBegin;
  number += sizeof(XIGesturePinchEvent) + XI_GesturePinchBegin;
  return number == 0;
}
