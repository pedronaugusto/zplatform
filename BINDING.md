# Binding SDL in zplatform

The contract every part of the binding follows. The reasons are in
`docs/design.md`; this page says what to write.

## Two layers

| Layer | Where | What it is |
|---|---|---|
| raw | `src/c/<header>.zig`, re-exported by `src/c.zig` as `zplatform.c` | SDL exactly, hand-written: no `@cImport`, no translate-c output pasted in |
| API | `src/<subsystem>.zig` | Zig: errors, slices, typed IDs and flags, ownership, thread rules |

## The raw layer

**One file per SDL header**, named after the header without its `SDL_` prefix
or `.h`: `SDL_video.h` → `src/c/video.zig`, `SDL_gpu.h` → `src/c/gpu.zig`.
The one exception is `SDL_main.h` → `src/c/sdl_main.zig` (`zplatform.c.sdl_main`),
because preflight's structure check refuses an import of any `main.zig`. The
ABI check knows it from a one-entry table in `src/testing/abi.zig`
(`renamed_headers`); a new exception goes there and here.
`src/c.zig` lists every file. That list is what the ABI check walks, so a file
missing from it is a file nothing checks.

**SDL's names, unchanged.** Every declaration keeps its C spelling, prefix
included, so that it can be grepped against SDL's documentation and so that
the ABI check can pair it with its C twin by name alone:

```zig
pub const SDL_Window = opaque {};
pub const SDL_WindowID = u32;
pub const SDL_WindowFlags = u64;
pub const SDL_WINDOW_FULLSCREEN: SDL_WindowFlags = 0x0000000000000001;
pub extern fn SDL_CreateWindow(title: ?[*:0]const u8, w: c_int, h: c_int, flags: SDL_WindowFlags) ?*SDL_Window;
```

Rules:

- **Functions.** Every exported function gets a `pub extern fn` with SDL's
  parameter names, in the file of the header that declares it, including the
  platform-specific ones (Android, iOS, GDK, Windows, Linux) and any hidden
  behind an `#ifdef`. SDL exports a stub for each of them on every platform.
  The list of names is `src/dynapi/SDL_dynapi.sym`, less `SDL_DYNAPI_entry`.
  That leaves 1,270 names. One of them, `JNI_OnLoad`, is declared by no
  header (it is the entry point Android's Java loader calls), so it is the
  one exempt name.
- **C types.** Use Zig's C types where C uses them (`c_int`, `c_uint`,
  `c_long`, `usize` for `size_t`, `bool` for `bool`, `f32`/`f64`), and SDL's
  own aliases (`Uint32` → `u32`, `Sint64` → `i64`).
- **Pointers.** Every pointer is optional, as C's are:
  - `?*T` for a pointer to one object;
  - `?[*]T` for an array;
  - `?[*:0]const u8` for a C string;
  - `?*anyopaque` for `void *`.
  The API layer narrows them.
- **Opaque types** are `opaque {}`.
- **Structs and unions** are `extern struct`/`extern union`, with fields in
  C order and named as in C.
- **Function pointer types** are `?*const fn (...) callconv(.c) R`.
- **Enums.** A C `enum` is a plain integer alias of the type clang gives it
  (`c_uint` when no enumerator is negative, else `c_int`), followed by one
  `pub const` per enumerator with its value as a literal.
- **Constants.** Every `#define` SDL documents as API (flags, hint names,
  property names, `SDL_*_VERSION`, pixel formats) is a `pub const` with its
  literal value, typed when SDL's type is known. Function-like macros are
  written as `inline fn` when they are API (`SDL_BUTTON_MASK`,
  `SDL_DEFINE_PIXELFORMAT`). Header guards, `SDL_DECLSPEC`, `SDLCALL` and
  compiler shims are not API, and are left out.
- **Variadic functions** (`SDL_Log`, `SDL_SetError`, `SDL_snprintf`, …) are
  declared with `...`.
- **`va_list` parameters** (seven functions: `SDL_SetErrorV`,
  `SDL_LogMessageV`, `SDL_vsscanf`, `SDL_vsnprintf`, `SDL_vswprintf`,
  `SDL_vasprintf`, `SDL_IOvprintf`) are `?*anyopaque`, with the comment
  `// C's va_list, as passed`. `std.builtin.VaList` is wrong here: on x86_64 it
  is a 24-byte value where C passes a pointer, and on aarch64-linux and
  Windows Zig 0.17 refuses to compile it. At the call boundary C's `va_list`
  is pointer-sized on every target the family builds:
  - x86_64 SysV: an array, which decays to a pointer;
  - AAPCS64: a 32-byte struct, which is passed by reference;
  - Windows and Apple arm64: `char *`.

  From Zig these functions can only forward a `va_list` received from C. The
  API layer formats in Zig instead, so their verdict is `SUPERSEDED`.
- **Header `static inline` functions** (`SDL_size_mul_check_overflow`, the
  byte-swap and bit helpers) are `inline fn`, as macros are. Each `inline fn`
  has a line in `src/testing/abi_macros.c` (see the ABI check).
- **No logic.** No `@import` beyond `std` and the sibling files whose types it
  uses, and no wrapper functions. The one exception is the `inline fn` macros
  above.

## The ABI check

`src/testing/abi.zig` translates SDL's `SDL3/SDL.h`, with `SDL3/SDL_vulkan.h`
and `SDL3/SDL_main.h`, from the pinned `sdl` dependency, a test-only module
built by `build/abi.zig`. It first asserts that it read SDL 3.4.22:
`/opt/homebrew/include` holds another SDL, and a check against that copy
proves nothing. It then walks the `pub` declarations of `zplatform.c` by
reflection and compares each with the C declaration of the same name:

- **functions:** parameter count, variadic-ness, calling convention, and
  every parameter and return type by size, alignment, signedness and
  int-versus-float;
- **`va_list` parameters:** which ones they are is read from the header text,
  since where C's `va_list` is `char *` its type says nothing. The Zig side
  must be `?*anyopaque`, and C's must be the target's `va_list` as passed,
  per the facts above; a target with no stated fact is refused;
- **structs and unions:** size, alignment, and every field by name, with its
  offset, size and scalar identity;
- **constants:** value, and for a string, the bytes.

A third test checks the API layer's types against their raw twins: "API
mirrors", below.

A declaration the walk cannot classify is a compile error, never a pass. A
declaration that is not `pub` (`thread.zig`'s `_beginthreadex`) is not walked.

**Macros and `static inline` functions** are compared with C itself.
`src/testing/abi_macros.c` has one line per `inline fn`,
`ZP_WRAP(file, type, name, (parameters), (arguments))`, which C compiles into
a function `zp_<name>` that calls SDL's own macro or inline function. An
`inline fn` without its line is a compile error, and so is a line for a file
in `c.files` that lacks the `inline fn`. The wrapper's signature must match
the `inline fn`'s. A test then calls both with the same arguments and
requires the same result, the same bytes behind each pointer, and the same
calls to the SDL functions the shim stands in for (the check links no SDL).
The arguments are every integer constant of the file plus edge and seeded
values for an integer, the IEEE edges for a float, and small field values
for a struct. The comparison runs on the host; for other targets it is only
compiled.

**Completeness.** `c.files` must list every file of `c`. Each file must
declare every function SDL exports from its header, and no function of
another header. Every function in `SDL_dynapi.sym` must be declared
somewhere. A C declaration that this host's headers hide (Android, iOS) is
compared on a host or target that sees it, and is otherwise checked for
presence only.

## The API layer

Each subsystem is a Zig file over the raw layer. Its rules are in
`docs/design.md` §3–§7:

- `Error!T` from `error.zig`, or an optional where SDL's failure value
  means "nothing";
- typed IDs (`enum(u32) { _ }`), flags as `packed struct`, and enums as Zig
  enums whose every field equals a raw constant;
- slices in place of pointer and length;
- `Owned` for memory SDL tells the caller to free, `[:0]const u8` for a
  string SDL keeps, with its lifetime in the doc comment;
- `thread_class.main()` at the top of every main-thread-only function;
- callbacks through `callback.zig`'s thunks.

**Names.** A wrapper is SDL's name without `SDL_`, in lower camel case,
with the namespace's own noun dropped where it would repeat:
`SDL_SetHint` is `hints.set`, `SDL_AddTimer` is `timer.add`,
`SDL_GetLogPriority` is `log.getPriority`. A function on a typed ID is a
method of that ID: `SDL_SetNumberProperty(props, …)` is
`props.setNumber(…)`. Every wrapper calls its raw function as
`c.<file>.SDL_Name`, never through an alias, because the coverage check
finds callers by that text.

**API mirrors.** A Zig enum, flag word or typed ID that stands for an SDL
type says which, in declarations the ABI check reads:

| Declaration | Meaning |
|---|---|
| `pub const Raw = c.<file>.SDL_Type;` | its raw twin: an enum's tag type, a flag word's backing integer, an ID's integer |
| `pub const raw_prefix = "SDL_X_";` | the prefix of SDL's constants for its values: field `foo_bar` is `SDL_X_FOO_BAR` |
| `pub const raw_omitted = .{ "SDL_X_…" };` | constants with the prefix that have no field, each named in the doc comment with its reason |

`src/testing/abi.zig`'s third test walks every public type reachable from
`zplatform`, past `c`, and refuses:

- an enum or packed struct without `Raw`, unless `unpaired` in `abi.zig`
  lists it with its reason (`error.Recoverable`, a subset of
  `SDL_EventType`);
- a size, alignment, tag type or backing integer that differs from `Raw`;
- an enum field whose raw constant is missing, has another type or another
  value;
- a flag that is not a single bit of its raw constant at the same position,
  a non-`bool` field not named `reserved_<first>_<last>`, or defaults that
  are not all zero bits;
- a raw constant of type `Raw` with the prefix that is neither a field nor
  omitted, and an omitted name that is no such constant;
- a typed ID (an enum with no fields) that is exhaustive or names a prefix;
- an aegis scalar (`timer.Ticks`, `time.Time`, …) not listed in
  `scalar_twins` with the raw function type it crosses SDL as, or whose
  representation differs from it;
- an extern struct that is not the raw layer's own type.

Raw constants are found in every file of `c.files` by prefix and type
together, which tells `SDL_HINT_DEFAULT` (an `SDL_HintPriority`) from the
hint names (strings) under the same prefix.

**Callback conversions.** A handler may take or return the Zig type of an
SDL integer where the conversion loses nothing (`callback.takes` and
`callback.gives`):

- a non-exhaustive enum or a packed struct of the integer's size, read bit
  for bit (an aegis unit through its own `fromRaw` and `raw`);
- `?E` for an exhaustive enum `E` of the integer's size, null for a value
  `E` does not name;
- `?[:0]const u8` for a C string.

A handler returns any enum or packed struct of the integer's size, since
SDL takes each of its values. Anything else is a compile error that names
the method.

**Formatting.** SDL's printf-style functions (`SDL_SetError`, the log
functions) are called with Zig's formatting, not C's: `format.bounded`
formats into a buffer on the caller's stack and the wrapper passes the
result as one `%s`. Text longer than the buffer is cut after the last whole
UTF-8 sequence that fits with `...` after it. The `va_list` twins are
`superseded`.
