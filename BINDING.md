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
  A type SDL declares for one platform alone is not `pub`; a constant is.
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
- **Enums.** A C `enum` is a plain integer alias of the type clang gives it:
  `c_int` when an enumerator is negative, else `CEnum` (`src/c/enum.zig`),
  which is `c_uint`, and `c_int` on the msvc ABI. One `pub const` per
  enumerator follows, with its value as a literal. `zig build check-c-enums`
  refuses `c_uint`, which only a Windows host's ABI check would find wrong.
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
  is pointer-sized on every target zplatform builds for:
  - x86_64 SysV: an array, which decays to a pointer;
  - AAPCS64: a 32-byte struct, which is passed by reference;
  - Windows and Apple arm64: `char *`.

  From Zig these functions can only forward a `va_list` received from C. The
  API layer formats in Zig instead, so their verdict is `SUPERSEDED`, but for
  `SDL_vasprintf`, whose job std does in one call
  (`std.mem.Allocator.printSentinel`): `STD`.
- **Header `static inline` functions** (`SDL_size_mul_check_overflow`, the
  byte-swap and bit helpers) are `inline fn`, as macros are. Each `inline fn`
  has a line in `src/testing/abi_macros.c` (see the ABI check).
- **No logic.** No `@import` beyond `std` and the sibling files whose types it
  uses, and no wrapper functions. The one exception is the `inline fn` macros
  above.

## The ABI check

`src/testing/abi.zig` translates SDL's `SDL3/SDL.h`, with `SDL3/SDL_vulkan.h`
and `SDL3/SDL_main.h`, from the pinned `sdl` dependency, a test-only module
built by `build/abi.zig`. It is compiled and never linked: it names every
function SDL exports, and all it proves is decided at compile time. It first
asserts that it read SDL 3.4.22:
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

It also checks the API layer's types against their raw twins: "API
mirrors", below.

A declaration the walk cannot classify is a compile error, never a pass. A
declaration that is not `pub` (`thread.zig`'s `_beginthreadex`) is not walked.

What the header shows on Android, iOS or the GDK alone has no C twin on a
target of this package. `src/testing/abi_platform.zig` compares it, by the same
rules (`src/testing/abi_compare.zig`), with the header translated once for each
of the three, with that platform's define set on a target Zig has C headers
for. The names are read from the header's `#ifdef` blocks.

**Macros and `static inline` functions** are compared with C itself.
`src/testing/abi_macros.c` has one line per `inline fn`,
`ZP_WRAP(file, type, name, (parameters), (arguments))`, which C compiles into
a function `zp_<name>` that calls SDL's own macro or inline function. An
`inline fn` without its line is a compile error, and so is a line for a file
in `c.files` that lacks the `inline fn`. The wrapper's signature must match
the `inline fn`'s. `src/testing/abi_macros_test.zig`, a program of its own,
then calls both with the same arguments and
requires the same result, the same bytes behind each pointer, and the same
calls to the SDL functions the shim stands in for (the check links no SDL).
The arguments are every integer constant of the file plus edge and seeded
values for an integer, the IEEE edges for a float, and small field values
for a struct. The comparison runs on the host; for other targets it is
compiled and linked.

**Completeness.** `c.files` must list every file of `c`. Each file must
declare every function SDL exports from its header, and no function of
another header. Every function in `SDL_dynapi.sym` must be declared
somewhere. A C declaration that this host's headers hide (Android, iOS) is
compared on a host or target that sees it, and is otherwise checked for
presence only.

## The API layer

Each subsystem is a Zig file over the raw layer. Its rules are in
`docs/design.md` §3–§7:

- `Error!T` from `error.zig`, which is `error.SdlFailed` alone, or an optional
  where SDL's failure value means "nothing". Any other error is in the
  signature of the function that returns it: `(Error || err.TooLong)!T`;
- typed IDs (`enum(u32) { _ }`), flags as `packed struct`, and enums as Zig
  enums whose every field equals a raw constant;
- slices in place of pointer and length;
- `Owned` for memory SDL tells the caller to free, `[:0]const u8` for a
  string SDL keeps, with its lifetime in the doc comment; a `void *`
  buffer SDL sizes in bytes is read through `ownership.bytes`, and a list a
  callback hands SDL to free is made by `ownership.handOver`;
- `thread_class.main()` at the top of every main-thread-only function;
- callbacks through `callback.zig`'s thunks.

`ownership.zig`, `thread/class.zig`, `callback.zig` and `mirror.zig` are the
binding's own machinery: API files import them, and `src/zplatform.zig`
does not re-export them. A user gets `zplatform.Owned` and
`zplatform.OwnedString`, and each subsystem's own types, which carry what
the machinery gives them (a handle's `fromRaw`, a thread-bound object's
owner check). A test reaches the machinery by importing the file, as the
API does.

**One shape for each thing.** A caller who knows one part of the API can
guess the next:

| Thing | The rule |
|---|---|
| Creating | One function per job, never a twin with `WithProperties` or `WithOptions`. The object acted on is positional. What describes the new thing is one options struct, by value, before a callback's context. What every call must give, as a surface's size and format or a cursor's bits, may stay plain parameters |
| Options | A required field has no default. A default is SDL's value where SDL has a constant one, else `null` with the reason in the doc comment |
| Property groups | An options struct has `props: ?Properties = null` only where SDL has creation properties the struct does not type. The caller's group is never written, and a field that is set wins over it |
| Things SDL describes by a large C struct | `*const` of its mirror, as in the GPU API |
| Errors | `Error` is `error{SdlFailed}`. Any other error is in the signature of the function that returns it |
| Callbacks | A pointer to a context, the last parameter, whose method has a documented name. What can be removed returns a token with `remove()` |
| Text and lists SDL gives away | `OwnedString`, `Owned([]const T)`, and `OwnedStrings` for a list of strings; `deinit` frees |
| Text SDL keeps | `[:0]const u8`, or `Strings` for a list, with its end of life in the doc comment |
| Text passed to SDL | `[:0]const u8`. SDL needs the terminator, and a hidden copy would need an allocator |
| Waits | `wait()` without a limit, and a second function that ends in `Timeout` or takes more, with `io` first and `timeout: std.Io.Timeout` last |
| Spans | `std.Io.Duration`. A number of milliseconds or nanoseconds stays only in structs that are SDL's bytes, and in `timer.Ticks` |
| Counts and indices | `usize`. Sizes and coordinates stay `c_int` or `f32`, as SDL's `Rect` has them, a GPU draw's counts and slots `u32`, as in its indirect buffers, and a USB string's index `c_int` |
| Streams | A function that reads or writes an `IoStream` never closes it: who opened it does |
| Per-frame calls | A direct call, plus a thread check in safe builds. No allocation, no property group |

The machinery behind the rows: `property_group.zig` makes the group an options
struct is written into, copies `props` first and destroys it on every path;
`span.zig` turns a timeout or a duration into SDL's number, so that no span
becomes "for ever" by its value; `ownership.toIndex` and `fromCount` cross
between `usize` and SDL's `int`, an index too large for it becoming the
largest `int`, which SDL refuses as it refuses any index past the end.

`src/testing/creation_properties.zig` holds each options struct to SDL: every
`SDL_PROP_*_CREATE_*` name of its family is written when all fields are set,
or is in the test's list of names left to `props`. So a creation property a
later SDL adds fails the test until someone decides. An options struct left
at its defaults writes no property, with three exceptions: the GPU's debug
mode and a popup's offset, whose defaults differ from SDL's, and what the
function itself stands for (a popup's parent and kind, the GPU renderer's
name).

**Names.** A type does not repeat its namespace: `joystick.Id`,
`pixels.Format`, `audio.Spec`. A namespace's main object keeps its name
(`surface.Surface`, `joystick.Joystick`), and an event's payload keeps the
words that say which event it is (`events.PenAxisEvent`).

A wrapper is SDL's name without `SDL_`, in lower camel case,
with the namespace's own noun dropped where it would repeat:
`SDL_SetHint` is `hints.set`, `SDL_AddTimer` is `timer.add`,
`SDL_GetLogPriority` is `log.getPriority`. A function on a typed ID is a
method of that ID: `SDL_SetNumberProperty(props, …)` is
`props.setNumber(…)`, unless the method would make two files import each
other: the gamepad's `SDL_Get*ForID` functions take a `joystick.Id`, which
`joystick.zig` defines, so they are `gamepad.getNameForId(id)` and the like
(design §14). Every wrapper calls its raw function as
`c.<file>.SDL_Name`, never through an alias, because the coverage check
finds callers by that text.

Where dropping the noun mechanically reads badly, the name keeps what the
call means: `SDL_PointInRect` is `rect.pointIn`,
`SDL_GetRectAndLineIntersection` is `rect.getLineIntersection`, and
`SDL_BlitSurface` is `surface.blit`. A function over a value type SDL passes
by pointer (a rectangle, a color) takes it by value: the wrapper passes
SDL a pointer to its own copy. A float twin keeps SDL's `Float` suffix
(`rect.getUnionFloat`). The GPU API is the exception: its create-info,
state and region structs, and the viewport, scissor and blit parameters,
are passed by pointer, the caller's struct straight to SDL, because a copy
per call is a cost on the frame path (design §10).

`Render` is the namespace's noun where it names the renderer and the verb
where it names drawing. It is dropped in the first case
(`SDL_RenderClear` is `renderer.clear`, `SDL_RenderPresent` is
`renderer.present`, `SDL_SetRenderViewport` is `renderer.setViewport`)
and kept before what is drawn (`SDL_RenderFillRects` is
`renderer.renderFillRects`, `SDL_RenderTexture` is
`renderer.renderTexture`, `SDL_RenderGeometry` is
`renderer.renderGeometry`), where `renderer.fillRects` would lose the
verb and `renderer.texture` would read as a getter.

**Handles.** An object SDL hands out by pointer is an opaque type over
SDL's, with SDL's verbs as its methods:

```zig
pub const Surface = opaque {
    pub const Raw = c.surface.SDL_Surface;
    pub fn fromRaw(raw: *Raw) *Surface { … }
    pub fn fromRawOptional(raw: ?*Raw) ?*Surface { … }
    pub fn toRaw(self: *Surface) *Raw { … }
    pub fn destroy(self: *Surface) void { … }
};
```

`*Surface` is SDL's pointer, so it crosses either way for nothing, and a
callback may take it in place of SDL's (`callback.takes`). `fromRaw` and
`toRaw` are `mirror.cast`, which checks at compile time that the cast only
trades a type for the one it declares as `Raw` (the pointer's shape kept,
const never removed); a list of SDL's pointers becomes a list of handles
the same way (`video.getWindows`). `mirror.zig` is the one file that casts
between them, a declared glint seam.

An SDL object that comes in two roles with different rules, where a call
right for one is wrong for the other, is two handle types over the one
SDL type, so the wrong call does not compile. One generic makes both,
`fn XOf(comptime kind) type` returning the opaque, so each method is
written once; a method only one role has is, for the other, a declaration
whose value is a `@compileError` saying why, which Zig analyses only
where a caller names it. `audio.Stream` and `audio.DeviceStream` are
`StreamOf(.app)` and `StreamOf(.device)`: a device stream has no `unbind`,
and the binding functions take only `*Stream`. A build step compiles each
misuse and passes only when it fails with its error (docs/testing.md,
"Compile-fail checks"). A handle that is
also read in place (`palette.colors()`, `surface.getWidth()`) reads SDL's
struct through `toRaw`, field by field, never by copying it.

**Caller buffers.** A wrapper that hands SDL the caller's bytes to read or
write (`Surface.createFrom`, `surface.convertPixels`, an unchecked blit's
rectangles) checks the bound SDL would trust, with
`aegis.assert.invariant`, in every build: a buffer shorter than the image is
a bug in the caller, not a failure SDL reports, and SDL would read or write
past it. The doc comment states the bound and that a short buffer stops the
program. A slice that is too long for SDL's `int` count is
`error.TooLong`, as everywhere, which the signature then names.

**Unpluggable devices.** A call on the handle of a device that can go
away under it (a joystick, a gamepad) that SDL fails for a gone device
returns `error.Disconnected` in place of `SdlFailed`: its return type is
the subsystem's `DeviceError`, and a private `result` helper asks SDL
whether the device is still connected after the failure (design §4, §14).
An audio device and a camera are not such devices: SDL keeps a removed one
working as a stand-in until it is closed, so their calls keep `SdlFailed`
and their doc comments say what a removed device does.

**API mirrors.** A Zig enum, flag word or typed ID that stands for an SDL
type says which, in declarations the ABI check reads:

| Declaration | Meaning |
|---|---|
| `pub const Raw = c.<file>.SDL_Type;` | its raw twin: an enum's tag type, a flag word's backing integer, an ID's integer |
| `pub const raw_prefix = "SDL_X_";` | the prefix of SDL's constants for its values: field `foo_bar` is `SDL_X_FOO_BAR` |
| `pub const raw_omitted = .{ "SDL_X_…" };` | constants with the prefix that have no field, each named in the doc comment with its reason |
| `pub const raw_also = .{ T, … };` | further raw types it crosses SDL as, each the same integer as `Raw` |

`raw_also` is for one number SDL spells two ways. A C type and SDL's
fixed-width alias of it are distinct Zig types, so a mirror whose values
cross SDL as both names the second here, read from the raw layer
(`@FieldType` of the struct that holds it). `usb.VendorId` and
`usb.ProductId` are SDL's `Uint16` in the joystick and gamepad calls and
HIDAPI's `unsigned short` in `SDL_hidapi.h`, so one pair of types serves
both, and `joystick` and `hid` re-export it. `sensor.Type` is
SDL's `SDL_SensorType`, an `int`, and the `Sint32` a gamepad sensor event
holds.

An SDL alias, a second name for a value that already has one
(`SDL_PIXELFORMAT_RGBA32`, which is `ABGR8888` or `RGBA8888` by byte
order; `SDL_COLORSPACE_RGB_DEFAULT`), cannot be a field, since a Zig enum
holds each value once. It is omitted, and kept as a declaration of the
enum, `pub const rgba32: Format = .abgr8888;` chosen by the same
condition SDL's header uses. A sentinel SDL's getters return on failure
(`SDL_BLENDMODE_INVALID`, `SDL_SCALEMODE_INVALID`) is omitted too, and the
wrapper reports it as an error.

`src/testing/abi.zig` also walks every public type reachable from
`zplatform`, past `c`, and refuses:

- an enum or packed struct without `Raw`, unless `unpaired` in `abi.zig`
  lists it with its reason (`error.Recoverable`, a subset of
  `SDL_EventType`);
- a size, alignment, tag type or backing integer that differs from `Raw`;
- a `raw_also` type that is not an integer of `Raw`'s bits and signedness on
  the target, or that is `Raw` itself. The check is compiled for each target,
  so each pairing is proved for each; another block reads Zig's C type sizes
  for every target zplatform builds for, the ones this host does not build
  included (`unsigned short` is 16 bits and `int` 32 on each);
- an enum field whose raw constant is missing, has another type or another
  value. The constant is `raw_prefix` with the field's name in upper
  case, or failing that the one constant with the prefix whose name
  matches case-insensitively, for SDL's mixed-case names
  (`SDL_GPU_TEXTUREFORMAT_ASTC_4x4_UNORM` is `astc_4x4_unorm`); the
  completeness and omission checks compare the same way;
- a flag that is not a single bit of its raw constant at the same position,
  a non-`bool` field not named `reserved_<first>_<last>`, or defaults that
  are not all zero bits. One exception: a field that is itself a flag word
  with its own `Raw` and `raw_prefix` may sit at bit 0, and is checked as
  one (`haptic.Features.effects` is `haptic.EffectTypes`, the low 16 bits
  SDL's effect kinds take);
- a raw constant of type `Raw` with the prefix that is neither a field nor
  omitted, and an omitted name that is no such constant;
- a typed ID (an enum with no fields) that is exhaustive or names a prefix;
- an aegis scalar (`timer.Ticks`, `time.Time`, …) not listed in
  `scalar_twins` with the raw function type it crosses SDL as, or whose
  representation differs from it;
- an extern struct that is not the raw layer's own type, unless it is a
  struct mirror: it declares `Raw`, an extern struct of the raw layer, and
  has its size, alignment and fields, the same names in the same order at
  the same offsets, each field of the raw field's type or a mirror of it
  (a typed ID, an enum, a flag word), or one that lists the raw field's
  type in `raw_also`. `video.DisplayMode` mirrors
  `SDL_DisplayMode` with its display typed as `DisplayId` and its format as
  `pixels.Format`; `message_box.Button` mirrors
  `SDL_MessageBoxButtonData` with typed flags. A struct mirror keeps C's
  field names, since the check pairs them by name. SDL's pointer to its
  struct becomes a pointer to the mirror through `mirror.cast`, so a mode
  SDL keeps is read in place. A field may also be an aegis scalar listed in
  `scalar_twins` with the raw field's type (every event's `timestamp` is
  `timer.Ticks` for SDL's `Uint64`), or `*H` / `?*H` for SDL's `T *`, where
  `H` is the API handle declaring `Raw = T` (`mouse.CursorFrameInfo` holds
  a `*Surface`). The non-optional form is only for a struct the caller
  fills and SDL reads, where SDL refuses NULL. A list SDL takes as a
  pointer and a count may be `?[*]const M` for SDL's `const T *`, where
  `M` is a struct mirror of `T` (`gpu.VertexInputState`'s vertex buffer
  descriptions), or `?[*]const *H` for SDL's `T *const *` of handles;
- an extern union that is not a union mirror: it declares `Raw`, an
  extern union of the raw layer, and has its size, alignment and fields,
  the same names in the same order, each of the raw field's type or a
  mirror of it by the struct-mirror rules. `events.Event` mirrors
  `SDL_Event` with every payload a struct mirror, so an event SDL fills is
  read in place with typed IDs, enums and flags.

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
- `?[:0]const u8` for a C string;
- `?*H` for SDL's pointer to an opaque type `T`, where `H` is the API's
  handle for it (an opaque declaring `Raw = T`): a hit test takes
  `?*video.Window`.

A handler returns any enum or packed struct of the integer's size, since
SDL takes each of its values. Anything else is a compile error that names
the method.

**Adapters.** Where SDL's callback has a shape no conversion reaches (an
out-parameter, a `void *` result), the wrapper registers an opaque adapter
type of its own in place of the caller's context: `callback.view(Adapter,
context)` is the same pointer under the adapter's name, the adapter's
methods take SDL's arguments, and `callback.contextOf` turns the pointer
back to call the caller's method in Zig's shape. An event filter is one:
the caller's method takes a `*Event` where SDL passes its own. Where SDL
uses a context after its cleanup, as the clipboard does, the wrapper gives
it a name of its own and looks the context up
(`src/clipboard/offer.zig`).

**Formatting.** SDL's printf-style functions (`SDL_SetError`, the log
functions) are called with Zig's formatting, not C's: `format.bounded`
formats into a buffer on the caller's stack and the wrapper passes the
result as one `%s`. Text longer than the buffer is cut after the last whole
UTF-8 sequence that fits with `...` after it. The `va_list` twins are
`superseded`, but for `SDL_vasprintf`, which is `std`. `text.print` is
`format.bounded` for a program's own buffer, in place of `SDL_snprintf`.

**Verdicts.** A function no wrapper calls has a verdict in `ci/ledger.zon`
that names what replaces it: a `std.` path or a builtin (`@memmove`) for
`std`, a `zplatform.` path for `superseded`. [docs/coverage.md](docs/coverage.md)
has the rules.

**One platform's functions.** A function SDL has on one of the targets this
package builds, and only there, compiles on every target and fails with
`error.NotSupported` on the others. One SDL has only on Android, iOS or the
GDK, for which this package builds no SDL, goes in that platform's namespace,
`system.android`, `system.ios` or `system.gdk`, and its ledger entry says
`.platform`. Its wrapper is a `pub inline fn` that begins by refusing any other
target with `@compileError`, in the words "zplatform.system: android.name
exists only on Android". It is `inline` because the body of an inline function
is compiled only where it is called: a walk may then take the address of every
declaration on every target. `src/target.zig` says which platform a build is
for. `src/testing/platform_calls.zig` compiles every such wrapper for its own
platform, and `src/testing/platform_misuse/` proves the refusal.
