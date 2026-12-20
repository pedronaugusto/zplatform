//! SDL_stdinc.h, SDL 3.4.22.
const std = @import("std");

pub inline fn SDL_FOURCC(A: u8, B: u8, C: u8, D: u8) u32 {
    return (@as(u32, A) << 0) | (@as(u32, B) << 8) | (@as(u32, C) << 16) | (@as(u32, D) << 24);
}

pub const Sint8 = i8;
pub const SDL_MAX_SINT8: Sint8 = 0x7F;
pub const SDL_MIN_SINT8: Sint8 = -0x80;
pub const Uint8 = u8;
pub const SDL_MAX_UINT8: Uint8 = 0xFF;
pub const SDL_MIN_UINT8: Uint8 = 0x00;
pub const Sint16 = i16;
pub const SDL_MAX_SINT16: Sint16 = 0x7FFF;
pub const SDL_MIN_SINT16: Sint16 = -0x8000;
pub const Uint16 = u16;
pub const SDL_MAX_UINT16: Uint16 = 0xFFFF;
pub const SDL_MIN_UINT16: Uint16 = 0x0000;
pub const Sint32 = i32;
pub const SDL_MAX_SINT32: Sint32 = 0x7FFFFFFF;
pub const SDL_MIN_SINT32: Sint32 = -0x80000000;
pub const Uint32 = u32;
pub const SDL_MAX_UINT32: Uint32 = 0xFFFFFFFF;
pub const SDL_MIN_UINT32: Uint32 = 0x00000000;
pub const Sint64 = i64;
pub const SDL_MAX_SINT64: Sint64 = 0x7FFFFFFFFFFFFFFF;
pub const SDL_MIN_SINT64: Sint64 = -0x8000000000000000;
pub const Uint64 = u64;
pub const SDL_MAX_UINT64: Uint64 = 0xFFFFFFFFFFFFFFFF;
pub const SDL_MIN_UINT64: Uint64 = 0x0000000000000000;

pub const SDL_Time = i64;
pub const SDL_MAX_TIME: SDL_Time = 0x7FFFFFFFFFFFFFFF;
pub const SDL_MIN_TIME: SDL_Time = -0x8000000000000000;

pub const SDL_SIZE_MAX: usize = std.math.maxInt(usize);
pub const SDL_FLT_EPSILON: f32 = 1.1920928955078125e-07;

pub extern fn SDL_malloc(size: usize) ?*anyopaque;
pub extern fn SDL_calloc(nmemb: usize, size: usize) ?*anyopaque;
pub extern fn SDL_realloc(mem: ?*anyopaque, size: usize) ?*anyopaque;
pub extern fn SDL_free(mem: ?*anyopaque) void;

pub const SDL_malloc_func = ?*const fn (size: usize) callconv(.c) ?*anyopaque;
pub const SDL_calloc_func = ?*const fn (nmemb: usize, size: usize) callconv(.c) ?*anyopaque;
pub const SDL_realloc_func = ?*const fn (mem: ?*anyopaque, size: usize) callconv(.c) ?*anyopaque;
pub const SDL_free_func = ?*const fn (mem: ?*anyopaque) callconv(.c) void;

pub extern fn SDL_GetOriginalMemoryFunctions(malloc_func: ?*SDL_malloc_func, calloc_func: ?*SDL_calloc_func, realloc_func: ?*SDL_realloc_func, free_func: ?*SDL_free_func) void;
pub extern fn SDL_GetMemoryFunctions(malloc_func: ?*SDL_malloc_func, calloc_func: ?*SDL_calloc_func, realloc_func: ?*SDL_realloc_func, free_func: ?*SDL_free_func) void;
pub extern fn SDL_SetMemoryFunctions(malloc_func: SDL_malloc_func, calloc_func: SDL_calloc_func, realloc_func: SDL_realloc_func, free_func: SDL_free_func) bool;
pub extern fn SDL_aligned_alloc(alignment: usize, size: usize) ?*anyopaque;
pub extern fn SDL_aligned_free(mem: ?*anyopaque) void;
pub extern fn SDL_GetNumAllocations() c_int;

pub const SDL_Environment = opaque {};

pub extern fn SDL_GetEnvironment() ?*SDL_Environment;
pub extern fn SDL_CreateEnvironment(populated: bool) ?*SDL_Environment;
pub extern fn SDL_GetEnvironmentVariable(env: ?*SDL_Environment, name: ?[*:0]const u8) ?[*:0]const u8;
pub extern fn SDL_GetEnvironmentVariables(env: ?*SDL_Environment) ?[*:null]?[*:0]u8;
pub extern fn SDL_SetEnvironmentVariable(env: ?*SDL_Environment, name: ?[*:0]const u8, value: ?[*:0]const u8, overwrite: bool) bool;
pub extern fn SDL_UnsetEnvironmentVariable(env: ?*SDL_Environment, name: ?[*:0]const u8) bool;
pub extern fn SDL_DestroyEnvironment(env: ?*SDL_Environment) void;
pub extern fn SDL_getenv(name: ?[*:0]const u8) ?[*:0]const u8;
pub extern fn SDL_getenv_unsafe(name: ?[*:0]const u8) ?[*:0]const u8;
pub extern fn SDL_setenv_unsafe(name: ?[*:0]const u8, value: ?[*:0]const u8, overwrite: c_int) c_int;
pub extern fn SDL_unsetenv_unsafe(name: ?[*:0]const u8) c_int;

pub const SDL_CompareCallback = ?*const fn (a: ?*const anyopaque, b: ?*const anyopaque) callconv(.c) c_int;

pub extern fn SDL_qsort(base: ?*anyopaque, nmemb: usize, size: usize, compare: SDL_CompareCallback) void;
pub extern fn SDL_bsearch(key: ?*const anyopaque, base: ?*const anyopaque, nmemb: usize, size: usize, compare: SDL_CompareCallback) ?*anyopaque;

pub const SDL_CompareCallback_r = ?*const fn (userdata: ?*anyopaque, a: ?*const anyopaque, b: ?*const anyopaque) callconv(.c) c_int;

pub extern fn SDL_qsort_r(base: ?*anyopaque, nmemb: usize, size: usize, compare: SDL_CompareCallback_r, userdata: ?*anyopaque) void;
pub extern fn SDL_bsearch_r(key: ?*const anyopaque, base: ?*const anyopaque, nmemb: usize, size: usize, compare: SDL_CompareCallback_r, userdata: ?*anyopaque) ?*anyopaque;
pub extern fn SDL_abs(x: c_int) c_int;
pub extern fn SDL_isalpha(x: c_int) c_int;
pub extern fn SDL_isalnum(x: c_int) c_int;
pub extern fn SDL_isblank(x: c_int) c_int;
pub extern fn SDL_iscntrl(x: c_int) c_int;
pub extern fn SDL_isdigit(x: c_int) c_int;
pub extern fn SDL_isxdigit(x: c_int) c_int;
pub extern fn SDL_ispunct(x: c_int) c_int;
pub extern fn SDL_isspace(x: c_int) c_int;
pub extern fn SDL_isupper(x: c_int) c_int;
pub extern fn SDL_islower(x: c_int) c_int;
pub extern fn SDL_isprint(x: c_int) c_int;
pub extern fn SDL_isgraph(x: c_int) c_int;
pub extern fn SDL_toupper(x: c_int) c_int;
pub extern fn SDL_tolower(x: c_int) c_int;
pub extern fn SDL_crc16(crc: u16, data: ?*const anyopaque, len: usize) u16;
pub extern fn SDL_crc32(crc: u32, data: ?*const anyopaque, len: usize) u32;
pub extern fn SDL_murmur3_32(data: ?*const anyopaque, len: usize, seed: u32) u32;
pub extern fn SDL_memcpy(dst: ?*anyopaque, src: ?*const anyopaque, len: usize) ?*anyopaque;
pub extern fn SDL_memmove(dst: ?*anyopaque, src: ?*const anyopaque, len: usize) ?*anyopaque;
pub extern fn SDL_memset(dst: ?*anyopaque, c: c_int, len: usize) ?*anyopaque;
pub extern fn SDL_memset4(dst: ?*anyopaque, val: u32, dwords: usize) ?*anyopaque;
pub extern fn SDL_memcmp(s1: ?*const anyopaque, s2: ?*const anyopaque, len: usize) c_int;
pub extern fn SDL_wcslen(wstr: ?[*:0]const std.c.wchar_t) usize;
pub extern fn SDL_wcsnlen(wstr: ?[*]const std.c.wchar_t, maxlen: usize) usize;
pub extern fn SDL_wcslcpy(dst: ?[*]std.c.wchar_t, src: ?[*:0]const std.c.wchar_t, maxlen: usize) usize;
pub extern fn SDL_wcslcat(dst: ?[*]std.c.wchar_t, src: ?[*:0]const std.c.wchar_t, maxlen: usize) usize;
pub extern fn SDL_wcsdup(wstr: ?[*:0]const std.c.wchar_t) ?[*:0]std.c.wchar_t;
pub extern fn SDL_wcsstr(haystack: ?[*:0]const std.c.wchar_t, needle: ?[*:0]const std.c.wchar_t) ?[*:0]std.c.wchar_t;
pub extern fn SDL_wcsnstr(haystack: ?[*]const std.c.wchar_t, needle: ?[*:0]const std.c.wchar_t, maxlen: usize) ?[*:0]std.c.wchar_t;
pub extern fn SDL_wcscmp(str1: ?[*:0]const std.c.wchar_t, str2: ?[*:0]const std.c.wchar_t) c_int;
pub extern fn SDL_wcsncmp(str1: ?[*]const std.c.wchar_t, str2: ?[*]const std.c.wchar_t, maxlen: usize) c_int;
pub extern fn SDL_wcscasecmp(str1: ?[*:0]const std.c.wchar_t, str2: ?[*:0]const std.c.wchar_t) c_int;
pub extern fn SDL_wcsncasecmp(str1: ?[*]const std.c.wchar_t, str2: ?[*]const std.c.wchar_t, maxlen: usize) c_int;
pub extern fn SDL_wcstol(str: ?[*:0]const std.c.wchar_t, endp: ?*?[*:0]std.c.wchar_t, base: c_int) c_long;
pub extern fn SDL_strlen(str: ?[*:0]const u8) usize;
pub extern fn SDL_strnlen(str: ?[*]const u8, maxlen: usize) usize;
pub extern fn SDL_strlcpy(dst: ?[*]u8, src: ?[*:0]const u8, maxlen: usize) usize;
pub extern fn SDL_utf8strlcpy(dst: ?[*]u8, src: ?[*:0]const u8, dst_bytes: usize) usize;
pub extern fn SDL_strlcat(dst: ?[*]u8, src: ?[*:0]const u8, maxlen: usize) usize;
pub extern fn SDL_strdup(str: ?[*:0]const u8) ?[*:0]u8;
pub extern fn SDL_strndup(str: ?[*]const u8, maxlen: usize) ?[*:0]u8;
pub extern fn SDL_strrev(str: ?[*:0]u8) ?[*:0]u8;
pub extern fn SDL_strupr(str: ?[*:0]u8) ?[*:0]u8;
pub extern fn SDL_strlwr(str: ?[*:0]u8) ?[*:0]u8;
pub extern fn SDL_strchr(str: ?[*:0]const u8, c: c_int) ?[*:0]u8;
pub extern fn SDL_strrchr(str: ?[*:0]const u8, c: c_int) ?[*:0]u8;
pub extern fn SDL_strstr(haystack: ?[*:0]const u8, needle: ?[*:0]const u8) ?[*:0]u8;
pub extern fn SDL_strnstr(haystack: ?[*]const u8, needle: ?[*:0]const u8, maxlen: usize) ?[*:0]u8;
pub extern fn SDL_strcasestr(haystack: ?[*:0]const u8, needle: ?[*:0]const u8) ?[*:0]u8;
pub extern fn SDL_strtok_r(str: ?[*:0]u8, delim: ?[*:0]const u8, saveptr: ?*?[*:0]u8) ?[*:0]u8;
pub extern fn SDL_utf8strlen(str: ?[*:0]const u8) usize;
pub extern fn SDL_utf8strnlen(str: ?[*]const u8, bytes: usize) usize;
pub extern fn SDL_itoa(value: c_int, str: ?[*]u8, radix: c_int) ?[*:0]u8;
pub extern fn SDL_uitoa(value: c_uint, str: ?[*]u8, radix: c_int) ?[*:0]u8;
pub extern fn SDL_ltoa(value: c_long, str: ?[*]u8, radix: c_int) ?[*:0]u8;
pub extern fn SDL_ultoa(value: c_ulong, str: ?[*]u8, radix: c_int) ?[*:0]u8;
pub extern fn SDL_lltoa(value: c_longlong, str: ?[*]u8, radix: c_int) ?[*:0]u8;
pub extern fn SDL_ulltoa(value: c_ulonglong, str: ?[*]u8, radix: c_int) ?[*:0]u8;
pub extern fn SDL_atoi(str: ?[*:0]const u8) c_int;
pub extern fn SDL_atof(str: ?[*:0]const u8) f64;
pub extern fn SDL_strtol(str: ?[*:0]const u8, endp: ?*?[*:0]u8, base: c_int) c_long;
pub extern fn SDL_strtoul(str: ?[*:0]const u8, endp: ?*?[*:0]u8, base: c_int) c_ulong;
pub extern fn SDL_strtoll(str: ?[*:0]const u8, endp: ?*?[*:0]u8, base: c_int) c_longlong;
pub extern fn SDL_strtoull(str: ?[*:0]const u8, endp: ?*?[*:0]u8, base: c_int) c_ulonglong;
pub extern fn SDL_strtod(str: ?[*:0]const u8, endp: ?*?[*:0]u8) f64;
pub extern fn SDL_strcmp(str1: ?[*:0]const u8, str2: ?[*:0]const u8) c_int;
pub extern fn SDL_strncmp(str1: ?[*]const u8, str2: ?[*]const u8, maxlen: usize) c_int;
pub extern fn SDL_strcasecmp(str1: ?[*:0]const u8, str2: ?[*:0]const u8) c_int;
pub extern fn SDL_strncasecmp(str1: ?[*]const u8, str2: ?[*]const u8, maxlen: usize) c_int;
pub extern fn SDL_strpbrk(str: ?[*:0]const u8, breakset: ?[*:0]const u8) ?[*:0]u8;

pub const SDL_INVALID_UNICODE_CODEPOINT: u32 = 0xFFFD;

pub extern fn SDL_StepUTF8(pstr: ?*?[*]const u8, pslen: ?*usize) u32;
pub extern fn SDL_StepBackUTF8(start: ?[*]const u8, pstr: ?*?[*]const u8) u32;
pub extern fn SDL_UCS4ToUTF8(codepoint: u32, dst: ?[*]u8) ?[*]u8;
pub extern fn SDL_sscanf(text: ?[*:0]const u8, fmt: ?[*:0]const u8, ...) c_int;
pub extern fn SDL_vsscanf(text: ?[*:0]const u8, fmt: ?[*:0]const u8, ap: ?*anyopaque) c_int; // C's va_list, as passed
pub extern fn SDL_snprintf(text: ?[*]u8, maxlen: usize, fmt: ?[*:0]const u8, ...) c_int;
pub extern fn SDL_swprintf(text: ?[*]std.c.wchar_t, maxlen: usize, fmt: ?[*:0]const std.c.wchar_t, ...) c_int;
pub extern fn SDL_vsnprintf(text: ?[*]u8, maxlen: usize, fmt: ?[*:0]const u8, ap: ?*anyopaque) c_int; // C's va_list, as passed
pub extern fn SDL_vswprintf(text: ?[*]std.c.wchar_t, maxlen: usize, fmt: ?[*:0]const std.c.wchar_t, ap: ?*anyopaque) c_int; // C's va_list, as passed
pub extern fn SDL_asprintf(strp: ?*?[*:0]u8, fmt: ?[*:0]const u8, ...) c_int;
pub extern fn SDL_vasprintf(strp: ?*?[*:0]u8, fmt: ?[*:0]const u8, ap: ?*anyopaque) c_int; // C's va_list, as passed
pub extern fn SDL_srand(seed: u64) void;
pub extern fn SDL_rand(n: i32) i32;
pub extern fn SDL_randf() f32;
pub extern fn SDL_rand_bits() u32;
pub extern fn SDL_rand_r(state: ?*u64, n: i32) i32;
pub extern fn SDL_randf_r(state: ?*u64) f32;
pub extern fn SDL_rand_bits_r(state: ?*u64) u32;

pub const SDL_PI_D: f64 = 3.141592653589793238462643383279502884;
pub const SDL_PI_F: f32 = 3.141592653589793238462643383279502884;

pub extern fn SDL_acos(x: f64) f64;
pub extern fn SDL_acosf(x: f32) f32;
pub extern fn SDL_asin(x: f64) f64;
pub extern fn SDL_asinf(x: f32) f32;
pub extern fn SDL_atan(x: f64) f64;
pub extern fn SDL_atanf(x: f32) f32;
pub extern fn SDL_atan2(y: f64, x: f64) f64;
pub extern fn SDL_atan2f(y: f32, x: f32) f32;
pub extern fn SDL_ceil(x: f64) f64;
pub extern fn SDL_ceilf(x: f32) f32;
pub extern fn SDL_copysign(x: f64, y: f64) f64;
pub extern fn SDL_copysignf(x: f32, y: f32) f32;
pub extern fn SDL_cos(x: f64) f64;
pub extern fn SDL_cosf(x: f32) f32;
pub extern fn SDL_exp(x: f64) f64;
pub extern fn SDL_expf(x: f32) f32;
pub extern fn SDL_fabs(x: f64) f64;
pub extern fn SDL_fabsf(x: f32) f32;
pub extern fn SDL_floor(x: f64) f64;
pub extern fn SDL_floorf(x: f32) f32;
pub extern fn SDL_trunc(x: f64) f64;
pub extern fn SDL_truncf(x: f32) f32;
pub extern fn SDL_fmod(x: f64, y: f64) f64;
pub extern fn SDL_fmodf(x: f32, y: f32) f32;
pub extern fn SDL_isinf(x: f64) c_int;
pub extern fn SDL_isinff(x: f32) c_int;
pub extern fn SDL_isnan(x: f64) c_int;
pub extern fn SDL_isnanf(x: f32) c_int;
pub extern fn SDL_log(x: f64) f64;
pub extern fn SDL_logf(x: f32) f32;
pub extern fn SDL_log10(x: f64) f64;
pub extern fn SDL_log10f(x: f32) f32;
pub extern fn SDL_modf(x: f64, y: ?*f64) f64;
pub extern fn SDL_modff(x: f32, y: ?*f32) f32;
pub extern fn SDL_pow(x: f64, y: f64) f64;
pub extern fn SDL_powf(x: f32, y: f32) f32;
pub extern fn SDL_round(x: f64) f64;
pub extern fn SDL_roundf(x: f32) f32;
pub extern fn SDL_lround(x: f64) c_long;
pub extern fn SDL_lroundf(x: f32) c_long;
pub extern fn SDL_scalbn(x: f64, n: c_int) f64;
pub extern fn SDL_scalbnf(x: f32, n: c_int) f32;
pub extern fn SDL_sin(x: f64) f64;
pub extern fn SDL_sinf(x: f32) f32;
pub extern fn SDL_sqrt(x: f64) f64;
pub extern fn SDL_sqrtf(x: f32) f32;
pub extern fn SDL_tan(x: f64) f64;
pub extern fn SDL_tanf(x: f32) f32;

pub const SDL_iconv_data_t = opaque {};
pub const SDL_iconv_t = ?*SDL_iconv_data_t;

pub extern fn SDL_iconv_open(tocode: ?[*:0]const u8, fromcode: ?[*:0]const u8) SDL_iconv_t;
pub extern fn SDL_iconv_close(cd: SDL_iconv_t) c_int;
pub extern fn SDL_iconv(cd: SDL_iconv_t, inbuf: ?*?[*]const u8, inbytesleft: ?*usize, outbuf: ?*?[*]u8, outbytesleft: ?*usize) usize;

pub const SDL_ICONV_ERROR: usize = std.math.maxInt(usize);
pub const SDL_ICONV_E2BIG: usize = std.math.maxInt(usize) - 1;
pub const SDL_ICONV_EILSEQ: usize = std.math.maxInt(usize) - 2;
pub const SDL_ICONV_EINVAL: usize = std.math.maxInt(usize) - 3;

pub extern fn SDL_iconv_string(tocode: ?[*:0]const u8, fromcode: ?[*:0]const u8, inbuf: ?[*]const u8, inbytesleft: usize) ?[*]u8;

pub inline fn SDL_iconv_utf8_locale(S: ?[*:0]const u8) ?[*]u8 {
    return SDL_iconv_string("", "UTF-8", S, SDL_strlen(S) + 1);
}

pub inline fn SDL_iconv_utf8_ucs2(S: ?[*:0]const u8) ?[*]u16 {
    return @ptrCast(@alignCast(SDL_iconv_string("UCS-2", "UTF-8", S, SDL_strlen(S) + 1)));
}

pub inline fn SDL_iconv_utf8_ucs4(S: ?[*:0]const u8) ?[*]u32 {
    return @ptrCast(@alignCast(SDL_iconv_string("UCS-4", "UTF-8", S, SDL_strlen(S) + 1)));
}

pub inline fn SDL_iconv_wchar_utf8(S: ?[*:0]const std.c.wchar_t) ?[*]u8 {
    return SDL_iconv_string("UTF-8", "WCHAR_T", @ptrCast(S), (SDL_wcslen(S) + 1) * @sizeOf(std.c.wchar_t));
}

/// As C compiles it with clang or GCC: `__builtin_mul_overflow`, which
/// stores the wrapped product even when it overflows.
pub inline fn SDL_size_mul_check_overflow(a: usize, b: usize, ret: ?*usize) bool {
    const r = @mulWithOverflow(a, b);
    ret.?.* = r[0];
    return r[1] == 0;
}

/// As C compiles it with clang or GCC: `__builtin_add_overflow`, which
/// stores the wrapped sum even when it overflows.
pub inline fn SDL_size_add_check_overflow(a: usize, b: usize, ret: ?*usize) bool {
    const r = @addWithOverflow(a, b);
    ret.?.* = r[0];
    return r[1] == 0;
}

pub const SDL_FunctionPointer = ?*const fn () callconv(.c) void;
