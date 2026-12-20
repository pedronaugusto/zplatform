/*
 * The C side of the ABI check's macro comparison: for every `inline fn` of
 * zplatform.c, a wrapper `zp_<name>` that calls SDL's own macro or header
 * `static inline` function, compiled by C against the pinned headers.
 *
 * Each wrapper is one ZP_WRAP line, `ZP_WRAP(file, return type, name,
 * (parameters), (arguments))`, where `file` is the raw file that declares
 * `name` (`pixels` for SDL_pixels.h). ZP_WRAP_VOID is the same for a macro
 * with no value. `abi_lists.zig` reads these lines to pair each wrapper with
 * its file; translate-c reads this file with ZP_ABI_PROTOTYPES defined, so
 * the check sees each wrapper's C signature.
 *
 * The parameter types are those C code passes the macro (an SDL_PixelFormat
 * to SDL_BITSPERPIXEL); the return type is the type of C's own expression
 * (`int` for a comparison).
 *
 * Below the wrappers: the SDL functions the macros call. The check does not
 * link SDL, so these stand in for them, both for the C macros and for the
 * Zig inline fns, and log each call with its arguments. The two sides are
 * equal when they return the same value, leave the same memory behind, and
 * log the same calls.
 */
#include <SDL3/SDL.h>
/* SDL_vulkan.h and SDL_main.h, which SDL.h leaves out; SDL_MAIN_HANDLED
   makes SDL_main.h declare without defining `main`. */
#include <SDL3/SDL_vulkan.h>
#define SDL_MAIN_HANDLED
#include <SDL3/SDL_main.h>

#ifdef ZP_ABI_PROTOTYPES
#define ZP_WRAP(file, R, name, params, args) R zp_##name params;
#define ZP_WRAP_VOID(file, name, params, args) void zp_##name params;
#else
#define ZP_WRAP(file, R, name, params, args) \
    R zp_##name params { return name args; }
#define ZP_WRAP_VOID(file, name, params, args) \
    void zp_##name params { name args; }
#endif

/* SDL_atomic.h */
ZP_WRAP_VOID(atomic, SDL_CompilerBarrier, (void), ())
ZP_WRAP_VOID(atomic, SDL_MemoryBarrierRelease, (void), ())
ZP_WRAP_VOID(atomic, SDL_MemoryBarrierAcquire, (void), ())
ZP_WRAP_VOID(atomic, SDL_CPUPauseInstruction, (void), ())
ZP_WRAP(atomic, int, SDL_AtomicIncRef, (SDL_AtomicInt *a), (a))
ZP_WRAP(atomic, int, SDL_AtomicDecRef, (SDL_AtomicInt *a), (a))

/* SDL_audio.h */
ZP_WRAP(audio, unsigned int, SDL_DEFINE_AUDIO_FORMAT, (int is_signed, int bigendian, int flt, int size), (is_signed, bigendian, flt, size))
ZP_WRAP(audio, unsigned int, SDL_AUDIO_BITSIZE, (SDL_AudioFormat x), (x))
ZP_WRAP(audio, unsigned int, SDL_AUDIO_BYTESIZE, (SDL_AudioFormat x), (x))
ZP_WRAP(audio, unsigned int, SDL_AUDIO_ISFLOAT, (SDL_AudioFormat x), (x))
ZP_WRAP(audio, unsigned int, SDL_AUDIO_ISBIGENDIAN, (SDL_AudioFormat x), (x))
ZP_WRAP(audio, int, SDL_AUDIO_ISLITTLEENDIAN, (SDL_AudioFormat x), (x))
ZP_WRAP(audio, unsigned int, SDL_AUDIO_ISSIGNED, (SDL_AudioFormat x), (x))
ZP_WRAP(audio, int, SDL_AUDIO_ISINT, (SDL_AudioFormat x), (x))
ZP_WRAP(audio, int, SDL_AUDIO_ISUNSIGNED, (SDL_AudioFormat x), (x))
ZP_WRAP(audio, unsigned int, SDL_AUDIO_FRAMESIZE, (SDL_AudioSpec x), (x))

/* SDL_bits.h */
ZP_WRAP(bits, int, SDL_MostSignificantBitIndex32, (Uint32 x), (x))
ZP_WRAP(bits, bool, SDL_HasExactlyOneBitSet32, (Uint32 x), (x))

/* SDL_endian.h */
ZP_WRAP(endian, Uint16, SDL_Swap16, (Uint16 x), (x))
ZP_WRAP(endian, Uint32, SDL_Swap32, (Uint32 x), (x))
ZP_WRAP(endian, Uint64, SDL_Swap64, (Uint64 x), (x))
ZP_WRAP(endian, float, SDL_SwapFloat, (float x), (x))
ZP_WRAP(endian, Uint16, SDL_Swap16LE, (Uint16 x), (x))
ZP_WRAP(endian, Uint32, SDL_Swap32LE, (Uint32 x), (x))
ZP_WRAP(endian, Uint64, SDL_Swap64LE, (Uint64 x), (x))
ZP_WRAP(endian, float, SDL_SwapFloatLE, (float x), (x))
ZP_WRAP(endian, Uint16, SDL_Swap16BE, (Uint16 x), (x))
ZP_WRAP(endian, Uint32, SDL_Swap32BE, (Uint32 x), (x))
ZP_WRAP(endian, Uint64, SDL_Swap64BE, (Uint64 x), (x))
ZP_WRAP(endian, float, SDL_SwapFloatBE, (float x), (x))

/* SDL_error.h */
ZP_WRAP(error, bool, SDL_Unsupported, (void), ())
ZP_WRAP(error, bool, SDL_InvalidParamError, (const char *param), (param))

/* SDL_keycode.h */
ZP_WRAP(keycode, SDL_Keycode, SDL_SCANCODE_TO_KEYCODE, (SDL_Scancode X), (X))

/* SDL_mouse.h */
ZP_WRAP(mouse, unsigned int, SDL_BUTTON_MASK, (int X), (X))

/* SDL_pixels.h */
ZP_WRAP(pixels, Uint32, SDL_DEFINE_PIXELFOURCC, (Uint8 A, Uint8 B, Uint8 C, Uint8 D), (A, B, C, D))
ZP_WRAP(pixels, int, SDL_DEFINE_PIXELFORMAT, (int type, int order, int layout, int bits, int bytes), (type, order, layout, bits, bytes))
ZP_WRAP(pixels, unsigned int, SDL_PIXELFLAG, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, unsigned int, SDL_PIXELTYPE, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, unsigned int, SDL_PIXELORDER, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, unsigned int, SDL_PIXELLAYOUT, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, unsigned int, SDL_BITSPERPIXEL, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, unsigned int, SDL_BYTESPERPIXEL, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, int, SDL_ISPIXELFORMAT_INDEXED, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, int, SDL_ISPIXELFORMAT_PACKED, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, int, SDL_ISPIXELFORMAT_ARRAY, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, int, SDL_ISPIXELFORMAT_10BIT, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, int, SDL_ISPIXELFORMAT_FLOAT, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, int, SDL_ISPIXELFORMAT_ALPHA, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, int, SDL_ISPIXELFORMAT_FOURCC, (SDL_PixelFormat format), (format))
ZP_WRAP(pixels, Uint32, SDL_DEFINE_COLORSPACE, (SDL_ColorType type, SDL_ColorRange range, SDL_ColorPrimaries primaries, SDL_TransferCharacteristics transfer, SDL_MatrixCoefficients matrix, SDL_ChromaLocation chroma), (type, range, primaries, transfer, matrix, chroma))
ZP_WRAP(pixels, SDL_ColorType, SDL_COLORSPACETYPE, (SDL_Colorspace cspace), (cspace))
ZP_WRAP(pixels, SDL_ColorRange, SDL_COLORSPACERANGE, (SDL_Colorspace cspace), (cspace))
ZP_WRAP(pixels, SDL_ChromaLocation, SDL_COLORSPACECHROMA, (SDL_Colorspace cspace), (cspace))
ZP_WRAP(pixels, SDL_ColorPrimaries, SDL_COLORSPACEPRIMARIES, (SDL_Colorspace cspace), (cspace))
ZP_WRAP(pixels, SDL_TransferCharacteristics, SDL_COLORSPACETRANSFER, (SDL_Colorspace cspace), (cspace))
ZP_WRAP(pixels, SDL_MatrixCoefficients, SDL_COLORSPACEMATRIX, (SDL_Colorspace cspace), (cspace))
ZP_WRAP(pixels, int, SDL_ISCOLORSPACE_MATRIX_BT601, (SDL_Colorspace cspace), (cspace))
ZP_WRAP(pixels, int, SDL_ISCOLORSPACE_MATRIX_BT709, (SDL_Colorspace cspace), (cspace))
ZP_WRAP(pixels, int, SDL_ISCOLORSPACE_MATRIX_BT2020_NCL, (SDL_Colorspace cspace), (cspace))
ZP_WRAP(pixels, int, SDL_ISCOLORSPACE_LIMITED_RANGE, (SDL_Colorspace cspace), (cspace))
ZP_WRAP(pixels, int, SDL_ISCOLORSPACE_FULL_RANGE, (SDL_Colorspace cspace), (cspace))

/* SDL_rect.h */
ZP_WRAP_VOID(rect, SDL_RectToFRect, (const SDL_Rect *rect, SDL_FRect *frect), (rect, frect))
ZP_WRAP(rect, bool, SDL_PointInRect, (const SDL_Point *p, const SDL_Rect *r), (p, r))
ZP_WRAP(rect, bool, SDL_RectEmpty, (const SDL_Rect *r), (r))
ZP_WRAP(rect, bool, SDL_RectsEqual, (const SDL_Rect *a, const SDL_Rect *b), (a, b))
ZP_WRAP(rect, bool, SDL_PointInRectFloat, (const SDL_FPoint *p, const SDL_FRect *r), (p, r))
ZP_WRAP(rect, bool, SDL_RectEmptyFloat, (const SDL_FRect *r), (r))
ZP_WRAP(rect, bool, SDL_RectsEqualEpsilon, (const SDL_FRect *a, const SDL_FRect *b, float epsilon), (a, b, epsilon))
ZP_WRAP(rect, bool, SDL_RectsEqualFloat, (const SDL_FRect *a, const SDL_FRect *b), (a, b))

/* SDL_stdinc.h */
ZP_WRAP(stdinc, Uint32, SDL_FOURCC, (Uint8 A, Uint8 B, Uint8 C, Uint8 D), (A, B, C, D))
ZP_WRAP(stdinc, char *, SDL_iconv_utf8_locale, (const char *S), (S))
ZP_WRAP(stdinc, Uint16 *, SDL_iconv_utf8_ucs2, (const char *S), (S))
ZP_WRAP(stdinc, Uint32 *, SDL_iconv_utf8_ucs4, (const char *S), (S))
ZP_WRAP(stdinc, char *, SDL_iconv_wchar_utf8, (const wchar_t *S), (S))
ZP_WRAP(stdinc, bool, SDL_size_mul_check_overflow, (size_t a, size_t b, size_t *ret), (a, b, ret))
ZP_WRAP(stdinc, bool, SDL_size_add_check_overflow, (size_t a, size_t b, size_t *ret), (a, b, ret))

/* SDL_surface.h */
ZP_WRAP(surface, int, SDL_MUSTLOCK, (const SDL_Surface *S), (S))

/* SDL_thread.h */
ZP_WRAP(thread, SDL_Thread *, SDL_CreateThread, (SDL_ThreadFunction fn, const char *name, void *data), (fn, name, data))
ZP_WRAP(thread, SDL_Thread *, SDL_CreateThreadWithProperties, (SDL_PropertiesID props), (props))

/* SDL_timer.h */
ZP_WRAP(timer, Uint64, SDL_SECONDS_TO_NS, (Uint64 S), (S))
ZP_WRAP(timer, Uint64, SDL_NS_TO_SECONDS, (Uint64 NS), (NS))
ZP_WRAP(timer, Uint64, SDL_MS_TO_NS, (Uint64 MS), (MS))
ZP_WRAP(timer, Uint64, SDL_NS_TO_MS, (Uint64 NS), (NS))
ZP_WRAP(timer, Uint64, SDL_US_TO_NS, (Uint64 US), (US))
ZP_WRAP(timer, Uint64, SDL_NS_TO_US, (Uint64 NS), (NS))

/* SDL_version.h */
ZP_WRAP(version, int, SDL_VERSIONNUM, (int major, int minor, int patch), (major, minor, patch))
ZP_WRAP(version, int, SDL_VERSIONNUM_MAJOR, (int version), (version))
ZP_WRAP(version, int, SDL_VERSIONNUM_MINOR, (int version), (version))
ZP_WRAP(version, int, SDL_VERSIONNUM_MICRO, (int version), (version))
ZP_WRAP(version, int, SDL_VERSION_ATLEAST, (int X, int Y, int Z), (X, Y, Z))

/* SDL_video.h */
ZP_WRAP(video, unsigned int, SDL_WINDOWPOS_UNDEFINED_DISPLAY, (unsigned int X), (X))
ZP_WRAP(video, int, SDL_WINDOWPOS_ISUNDEFINED, (unsigned int X), (X))
ZP_WRAP(video, unsigned int, SDL_WINDOWPOS_CENTERED_DISPLAY, (unsigned int X), (X))
ZP_WRAP(video, int, SDL_WINDOWPOS_ISCENTERED, (unsigned int X), (X))

/* The call log the stand-ins write. */
void zp_log_reset(void);
const char *zp_log_text(void);

#ifndef ZP_ABI_PROTOTYPES
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <wchar.h>

static char zp_log[4096];
static size_t zp_log_len;

void zp_log_reset(void)
{
    zp_log_len = 0;
    zp_log[0] = '\0';
}

const char *zp_log_text(void)
{
    return zp_log;
}

static void zp_logf(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(zp_log + zp_log_len, sizeof(zp_log) - zp_log_len, fmt, ap);
    va_end(ap);
    if (n > 0) zp_log_len += (size_t)n;
    if (zp_log_len >= sizeof(zp_log)) zp_log_len = sizeof(zp_log) - 1;
}

/* Logged: each changes state SDL owns, so the call itself is the behaviour. */

int SDL_AddAtomicInt(SDL_AtomicInt *a, int v)
{
    int old = a->value;
    zp_logf("SDL_AddAtomicInt(value %d, %d)\n", old, v);
    a->value = (int)((unsigned int)old + (unsigned int)v);
    return old;
}

bool SDL_SetError(const char *fmt, ...)
{
    char text[256];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(text, sizeof(text), fmt, ap);
    va_end(ap);
    zp_logf("SDL_SetError(\"%s\")\n", text);
    return false;
}

static _Alignas(16) char zp_iconv_out[16];

char *SDL_iconv_string(const char *tocode, const char *fromcode, const char *inbuf, size_t inbytesleft)
{
    zp_logf("SDL_iconv_string(\"%s\", \"%s\", %p, %u)\n", tocode, fromcode, (const void *)inbuf, (unsigned int)inbytesleft);
    return zp_iconv_out;
}

static int zp_thread;

SDL_Thread *SDL_CreateThreadRuntime(SDL_ThreadFunction fn, const char *name, void *data, SDL_FunctionPointer pfnBeginThread, SDL_FunctionPointer pfnEndThread)
{
    zp_logf("SDL_CreateThreadRuntime(%p, %p, %p, %p, %p)\n", (void *)fn, (const void *)name, data, (void *)pfnBeginThread, (void *)pfnEndThread);
    return (SDL_Thread *)&zp_thread;
}

SDL_Thread *SDL_CreateThreadWithPropertiesRuntime(SDL_PropertiesID props, SDL_FunctionPointer pfnBeginThread, SDL_FunctionPointer pfnEndThread)
{
    zp_logf("SDL_CreateThreadWithPropertiesRuntime(%u, %p, %p)\n", (unsigned int)props, (void *)pfnBeginThread, (void *)pfnEndThread);
    return (SDL_Thread *)&zp_thread;
}

/* Not logged: pure functions, which a macro may call or compute inline. */

size_t SDL_strlen(const char *str)
{
    return strlen(str);
}

size_t SDL_wcslen(const wchar_t *wstr)
{
    return wcslen(wstr);
}

float SDL_fabsf(float x)
{
    return fabsf(x);
}

void SDL_MemoryBarrierReleaseFunction(void)
{
    __atomic_thread_fence(__ATOMIC_RELEASE);
}

void SDL_MemoryBarrierAcquireFunction(void)
{
    __atomic_thread_fence(__ATOMIC_ACQUIRE);
}
#endif
