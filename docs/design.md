# zplatform: design

zplatform is a Zig binding of all of SDL3: windows, events, input, audio, the
GPU API, the 2D renderer, surfaces, camera, files and storage, threads, time,
tray, dialogs and the rest. This page records how the binding is built and
why. The README covers what a caller needs; this page covers the reasons.

Upstream is **SDL 3.4.22** (`release-3.4.22`, commit
`4efb4a0d95e8187a77f2574d197e6843e483c5bf`), the newest stable release on
2026-12-20.

## 1. What there is to bind

SDL exports **1,269 functions**. That is `src/dynapi/SDL_dynapi.sym` less its
own `SDL_DYNAPI_entry` and `JNI_OnLoad` (Android's loader hook, which no header
declares), and it matches the `SDLCALL` declarations in `include/SDL3/*.h` one
for one, apart from two that exist only for documentation
(`SDL_CreateThread`, `SDL_CreateThreadWithProperties`: macros in practice). Every one of them is exported on every
platform. The platform-specific ones (Android, iOS, GDK, Linux thread
priority) have stubs elsewhere that fail with "not supported", so every
target can declare every function.

The headers also define 162 structs, 96 enums, 43 callback types,
267 hint names, 290 property names and 124 event types (the enumerators of `SDL_EventType`, markers included).

Each function's doc comment carries a `\threadsafety` line. Harvested, those
lines give each function a thread class. The doc comments also say who frees
what a function returns. The table counts both by subsystem group, in the
order the groups will be built:

| # | Group | Headers | Functions | Main thread only | Any thread | Conditional | Untagged | Caller frees |
|---|---|---|---:|---:|---:|---:|---:|---:|
| 1 | Core | init, hints, properties, error, log, version, assert, guid, platform | 73 | 3 | 65 | 5 | 0 | 0 |
| 1 | Video | video, messagebox | 116 | 100 | 16 | 0 | 0 | 4 |
| 1 | Events and input | events, keyboard, mouse, touch, pen | 73 | 42 | 20 | 7 | 4 | 4 |
| 1 | Time | timer, time | 19 | 0 | 18 | 1 | 0 | 0 |
| 1 | 2D | render, surface, pixels, rect, blendmode, clipboard | 200 | 97 | 48 | 55 | 0 | 5 |
| 2 | Devices | gamepad, joystick, haptic, sensor, hidapi | 199 | 0 | 130 | 1 | 68 | 9 |
| 3 | Audio and camera | audio, camera | 73 | 0 | 72 | 1 | 0 | 10 |
| 4 | GPU | gpu, vulkan, metal | 107 | 3 | 1 | 8 | 95 | 0 |
| 5 | Files and processes | iostream, asyncio, filesystem, storage, dialog, process, loadso | 103 | 4 | 38 | 45 | 16 | 8 |
| 6 | Threads | thread, mutex, atomic, cpuinfo | 75 | 0 | 73 | 2 | 0 | 0 |
| 6 | System | tray, system, locale, power, misc, main | 65 | 7 | 20 | 29 | 9 | 1 |
| 6 | stdinc | stdinc | 166 | 0 | 156 | 10 | 0 | 9 |
| | **Total** | 52 headers | **1,269** | **256** | **657** | **164** | **192** | **50** |

Notes on the columns:

- "Conditional" is SDL's wording for rules like "on the thread that created
  the renderer" or "not from two threads on one stream".
- "Untagged" functions state their rule in prose. The GPU header states it
  once, near the top (a command buffer belongs to the thread that acquired
  it). Haptic and HIDAPI state none. Section 6 says how each untagged
  function gets a class.
- "Caller frees" counts functions whose result must be passed to `SDL_free`.

Group 1 (481 functions) is what hull calls, plus everything near it. Hull
uses init, hints, app metadata, windows, the renderer (textures, blending,
read-back), surface conversion, events (poll, wait, push, register),
keyboard, text input and delay.

## 2. Upstream and build

### The pin

SDL is a **hash-pinned dependency in `build.zig.zon`** on the
`release-3.4.22` source (commit `4efb4a0…`). That is the family's rule since
2026-10-31: zcgltf and zmeshopt pin their upstreams this way. Zig checks the
hash on every fetch, so there is no `libs/` copy to keep in step and no
separate vendor check. `UPSTREAM.md` records the tag, the commit, the date it
was checked, and every SDL behaviour this package works around.

No patches are planned. If one is ever needed, it goes in `patches/sdl`
through retrofit, and its reason goes in `UPSTREAM.md`.

### What gets compiled: SDL with no options

The family's rule since 2026-11-17 is that a library has no build options a
consumer's build depends on. zplatform therefore compiles one SDL
configuration per target and offers no `-D` options.

- **Every driver is compiled.** Every backend that SDL supports on a target
  is in the build. On Linux every system library is opened at run time with
  `dlopen`, through SDL's `SDL_*_DYNAMIC` sonames. The binary links only libc
  and libm, and it still runs on a machine that has X11 but no Wayland, or
  PipeWire but no PulseAudio. A driver costs code size, but no run-time cost
  until it is selected.
- **Subsystems a caller does not use cost nothing at run time.** SDL starts a
  subsystem only on `SDL_Init` / `SDL_InitSubSystem`. Section 8 has the plan
  for measuring footprint per subsystem (hull found 240 MB before its first
  picture).
- **SDL's dynamic API stays on**, as upstream intends. For a shipped game it
  is a feature: Steam, a distribution or a user can drop in a fixed SDL years
  later. (`SDL_dynapi.h` also refuses a command-line `SDL_DYNAMIC_API=0`.)
  With it on, three things are true, and the README says so:
  - `SDL3_DYNAMIC_API=/path/libSDL3.so` in the environment replaces the
    whole implementation at run time. Upstream keeps this so distributions
    and Steam can ship SDL fixes into old binaries.
  - Every function is reachable through the jump table, so the linker strips
    none of them.
  - Each call through SDL's public name costs one indirect jump.
    `bench/dynapi.zig` measures it against SDL's implementation called
    directly (`SDL_GetVersion_REAL`, which the static library keeps as an
    ordinary symbol): about a quarter of a nanosecond a call on an Apple M3
    Max, when the jump is predicted. `docs/frame.md` has the numbers and
    the method.

The targets are the ones the family builds: Linux x86_64 and aarch64 (glibc;
musl too, see below), macOS aarch64 and x86_64, and Windows x86_64 and aarch64
(gnu ABI, plus MSVC on x86_64). There is no CMake. `build.zig` lists every
translation unit explicitly per target, with no globs. It writes SDL's
`SDL_build_config.h` from a Zig table, one table per OS (Linux's is below).

**Linux system headers.** SDL needs headers, but no libraries, from about
twenty projects: libX11 and its extensions with xorgproto, xcb, xkbcommon,
wayland, libdecor, ALSA, PulseAudio, PipeWire with SPA, JACK, D-Bus, GLib for
the IBus input method, IBus itself, libudev, libusb, liburing, libdrm, gbm,
and EGL/GL. Three kinds of files are involved:

1. **Plain headers** come from each project's tagged source. Each project is
   a lazy, hash-pinned dependency, so only a Linux build fetches it.
2. **Wayland protocol code** is generated during the build. zplatform
   compiles `wayland-scanner` (C, from the pinned wayland source, with expat)
   for the host and runs it over the protocol XML files SDL ships in
   `wayland-protocols/` and over wayland's own `wayland.xml`. Nothing
   generated is checked in.
3. **Configured headers** (`glibconfig.h`, `dbus-arch-deps.h`, liburing's
   `compat.h` and `io_uring_version.h`, and others) are generated per target,
   in `build/linux.zig`. They encode the target's type sizes, so one
   checked-in copy would be wrong for a cross target. The rules:
   - Where the template style fits, `b.addConfigHeader` reads it from the
     hash-pinned source.
   - Where upstream makes the header with a script (glib's, alsa-lib's), a
     small Zig generator (`build/linux/gen.zig`) reads that script or its
     template and writes the header.
   - No generated output is checked in, and nothing needs Python or meson.
   - Tests compare the headers with the upstream files they are made from,
     and with Zig's compiler and libc (docs/testing.md, "The Linux headers").
4. **`SDL_build_config.h`** is written from SDL's template and one table,
   `build/linux/config.zig`. `docs/linux-config.md` shows the table beside the
   commands of SDL's CMake that set each define, and a test fails when an SDL
   update changes them.

**macOS** needs Apple's SDK for its frameworks (Cocoa, Metal, QuartzCore,
GameController, CoreHaptics, AVFoundation, CoreAudio, AudioToolbox, IOKit,
ForceFeedback, UniformTypeIdentifiers, Carbon), and Zig does not ship it. A
macOS target therefore builds on a macOS host, with the SDK found by
`xcrun --show-sdk-path`. This is the same constraint hull's `hostSdk` handles
today. Both macOS architectures build from either Mac. A Linux or Windows
host refuses a macOS target by name and does not fail halfway through.

**Windows** gnu builds use the mingw headers Zig ships (D3D11, D3D12, DXGI,
XInput, WASAPI, HID, setupapi; any missing header is listed in `UPSTREAM.md`
once found). MSVC builds use the Windows SDK, so they build on a Windows host,
as zjolt's do.

**musl** builds, for x86_64 and aarch64, with the same drivers and a few
`SDL_build_config.h` keys of its own (`docs/linux-config.md`). CI's release tier
compiles both targets in its cross job, and the nightly tier runs the whole
suite on each, Debug, on the Linux runners. Zig links a musl program
statically, and a static musl program cannot `dlopen`, so it runs only the
drivers that need no system library: offscreen and dummy video, dummy and
disk audio, the software renderer. No window system or audio server is
reachable from it; a musl build is for headless programs and tests.

## 3. Module layout

There is one module, `zplatform`, because the family uses one module per
package. Its layout follows the Zig sheet. These are the files of 0.1.0;
each later group (section 13) adds its subsystems' files to `src/` the same
way:

```
build.zig  build.zig.zon  README.md  CHANGELOG.md  LICENSE  UPSTREAM.md  BINDING.md  glint.json
docs/       design.md (this), frame.md, threading.md, coverage.md, testing.md,
            linux-config.md (written by `bay dev linux-config`)
build/      sdl.zig (SDL's sources and configuration per OS), linux.zig and
            linux/ (SDL's configuration on Linux, the system headers and
            their generators, and the tests of both, section 2),
            abi.zig (the ABI check's build)
src/
  zplatform.zig   the root: re-exports each subsystem namespace, and not the
                  binding's machinery (thread_class, callback, mirror, ownership)
  c.zig  c/       the raw layer: one file per SDL header (c/video.zig, c/gpu.zig ...)
  error.zig       Error, lastError
  memory.zig      the allocator seam (section 9)
  thread_class.zig  the main-thread assertion and the owner of a thread-bound object
  callback.zig    comptime thunk builders (section 7)
  mirror.zig      pointer casts between an API handle or mirror and its Raw
  ownership.zig   Owned, OwnedString and the slices SDL hands out
  format.zig      Zig formatting for SDL's printf-style functions (section 4)
  init.zig hints.zig properties.zig log.zig version.zig assert.zig guid.zig platform.zig
  video.zig video/    Window, Display, GL and EGL glue
  message_box.zig
  events.zig events/  Event and its payloads, event types, device IDs
  keyboard.zig keyboard/  mouse.zig touch.zig pen.zig
  joystick.zig gamepad.zig  joysticks, virtual joysticks and gamepads
  haptic.zig sensor.zig hid.zig  force feedback, device sensors, HIDAPI
  usb.zig         USB vendor and product IDs, which joystick and hid share
  render.zig render/  Renderer and Texture, the GPU render state, buffer bounds
  surface.zig pixels.zig rect.zig blend_mode.zig clipboard.zig
  timer.zig time.zig
  app.zig         SDL's main callbacks and platform entry (section 7)
  tests.zig       the test entry
  testing/        package-wide suites and support: the ABI check, the headless
                  setup, the allocation check, the death tests
tools/          harvest.zig: the header harvester behind section 1 and the ledger
ci/             preflight.json, workflow.json, layers.zig, ledger.zon, coverage.zig,
                c_enums.zig, test_setup.zig, consumer.zig, abi_drift.zig
tests/          smoke.c (the C smoke test)
bench/          dynapi.zig: the dynamic API's jump (section 2)
examples/       the README's code, compiled and run
```

There are two layers, with one rule between them:

- **`zplatform.c`** is the raw layer: SDL exactly, hand-written. It has one
  `pub extern fn` per exported function, `extern struct`/`extern union` for
  every struct, and each enum and constant at SDL's value. Nothing in `src/`
  uses `@cImport`. This layer is the escape hatch for anything the Zig API
  shapes differently.
- **The Zig API** (`zplatform.video`, `zplatform.gpu`, and so on) is where
  errors, slices, ownership, thread rules and typed IDs apply. It takes
  SDL's own structs wherever their layout already serves Zig, so crossing
  the boundary costs no conversion (section 8).

Types cross as SDL's own, never copied:

- Each SDL ID (`SDL_WindowID`, `SDL_DisplayID`, `SDL_JoystickID`,
  `SDL_AudioDeviceID`, `SDL_CameraID`, `SDL_KeyboardID`, `SDL_MouseID`,
  `SDL_TouchID`, `SDL_PenID`, `SDL_SensorID`, `SDL_PropertiesID`,
  `SDL_TimerID`) becomes its own `enum(u32) { _ }` (or `u64` where SDL's
  is). A joystick ID cannot be passed where a window ID is expected.
- Flag words (`SDL_WindowFlags`, `SDL_InitFlags`, `SDL_GPUTextureUsageFlags`,
  …) become `packed struct(uN)`.
- C enums become Zig enums with SDL's values: non-exhaustive where SDL adds
  values at run time (event types, pixel formats), exhaustive elsewhere.
- A time or a span is an aegis unit over SDL's own integer: `timer.Ticks`
  is SDL's `Uint64` of nanoseconds on SDL's clock, `time.Time` is
  `SDL_Time`, nanoseconds since the Unix epoch on the real clock, and a
  timer's interval is a `Duration(.millisecond, u32)`. The unit and the
  clock are in the type; the bits are SDL's.
- Each of those is layout-identical to SDL's type. The ABI check (section 11)
  proves it, from declarations each type carries (BINDING.md, "API
  mirrors").

## 4. Errors

SDL reports failure as `false`, `NULL`, `0` or `-1`, depending on the
function, and leaves a message in a thread-local string (`SDL_GetError`).

- Every fallible wrapper returns `Error!T`, where `Error` is a named set
  defined once in `error.zig`. SDL has no error codes, only strings, so
  `error.SdlFailed` carries all of SDL's own failures. The wrapper adds named
  errors only for refusals it detects itself: `error.TooLong` when a slice
  length does not fit SDL's `int`, and `error.NotSupported` where the wrapper
  can tell before calling.
- The message is read with `zplatform.lastError()`, which returns a slice of
  SDL's thread-local buffer. The family rule is that a thread-local is read
  right after the call that set it. `lastError` says so, and a wrapper never
  makes another SDL call between the failing call and its return.
- A function whose SDL return value means "nothing" rather than failure (an
  empty list, ID 0, "no window has focus") returns an optional or an empty
  slice, never an error. That classification is made per function from SDL's
  `\returns` text and recorded in the ledger.
- **The recoverable states have types, never `SdlFailed`.** An engine must
  be able to tell these apart without parsing strings:
  - the swapchain is unavailable (a minimised window): an optional texture;
  - the 2D renderer's device is reset or lost, each with what the caller
    does next (`render.zig`'s doc says the same):
    - `SDL_EVENT_RENDER_TARGETS_RESET`: every `.target` texture's contents
      are gone (Direct3D 9 after its device resets); the textures stay
      valid, and the caller draws them again;
    - `SDL_EVENT_RENDER_DEVICE_RESET`: SDL made a new device (Direct3D 11
      and 12, Vulkan, Android) and every texture's contents are gone; the
      renderer stays, and the caller fills each texture again from its
      source and redraws the targets;
    - `SDL_EVENT_RENDER_DEVICE_LOST`: SDL could not make a new device; the
      caller destroys the renderer, with its textures, and creates
      another;
  - an audio device is lost: `SDL_EVENT_AUDIO_DEVICE_REMOVED`
    (`audio_device_removed`), for the physical device and for each
    `audio.Device` opened on it by its ID. An open `Device` stays valid
    until closed, and its calls go on succeeding: SDL keeps it as a
    stand-in that drains a playback stream at the device's rate and drops
    the data, and records silence. One opened through a default ID gets no
    event and moves to the next default. Nothing fails, so there is no
    error to type;
  - a camera is unplugged: `SDL_EVENT_CAMERA_DEVICE_REMOVED`
    (`camera_removed`). The open `camera.Camera` stays valid until closed
    and hands out black frames, so its calls go on succeeding too;
  - a gamepad or joystick is unplugged: `SDL_EVENT_JOYSTICK_REMOVED` and,
    for a gamepad, `SDL_EVENT_GAMEPAD_REMOVED` (`joystick_removed`,
    `gamepad_removed`). A handle open on it stays valid until closed:
    `connected()` turns false, its reads return the device at rest, and
    each call SDL then fails because the device is gone (rumble, trigger
    rumble, LED, effect, sensor enabling, the virtual setters) returns
    `error.Disconnected` (`joystick.DeviceError`). Queries SDL answers
    from what it kept (power, connection state, name) still answer.
  - a haptic device is unplugged: SDL reports nothing of its own. No
    event exists for it (each backend's removal path carries "!!! TODO:
    Send a haptic remove event?"), and the open `haptic.Haptic` stays
    valid until closed while its calls fail with `SdlFailed`. A joystick's
    haptic goes with the joystick, so `SDL_EVENT_JOYSTICK_REMOVED` is the
    signal; `haptic.getHaptics` drops the ID. Nothing is distinct enough to
    type, so it stays `SdlFailed` (UPSTREAM.md).

  - a display is removed: `SDL_EVENT_DISPLAY_REMOVED`, after which its ID
    fails every call and the modes SDL handed out for it are invalid; its
    modes changing is `SDL_EVENT_DISPLAY_DESKTOP_MODE_CHANGED` and
    `SDL_EVENT_DISPLAY_CURRENT_MODE_CHANGED`;
  - a window's surface is invalid after its size in pixels changes:
    `SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED`, which SDL sends after every
    resize that changes it, and `Window.updateSurface` then fails until
    `getSurface` makes a new one. `SDL_EVENT_WINDOW_RESIZED` alone does not
    invalidate the surface (`SDL_OnWindowPixelSizeChanged` does), so it is
    not one of these states;
  - a window is destroyed by SDL with its parent:
    `SDL_EVENT_WINDOW_DESTROYED`.

  Wherever SDL reports one of these distinctly (an event, a return shape, a
  property), the wrapper surfaces it as an event variant or a named error.
  Each one is listed in this section as its subsystem lands. Video reports
  its states only as events; its own calls return `SdlFailed` after the
  fact. Each event above has its own variant in `events.Event.Kind`, and
  `Event.recoverable()` maps it to `error.Recoverable`, null for every
  other event, so a loop can test for the whole class at once.

  SDL's GPU API has no such signal: a lost Vulkan or D3D12 device reaches
  the caller only as text in SDL's error string (`VK_ERROR_DEVICE_LOST`,
  `DXGI_ERROR_DEVICE_REMOVED`). zplatform does not parse strings, so GPU
  device loss is `error.SdlFailed` until SDL reports it distinctly
  (UPSTREAM.md).
- A lossy narrowing (Zig's `usize` to SDL's `int`) goes through
  `aegis.int.cast` and fails by name. It never truncates.
- **Formatted text never reaches C's printf.** `error.setError` and the log
  functions take a Zig format string; `format.bounded` formats it into a
  buffer on the caller's stack (1,024 bytes for both), and the wrapper
  passes the result to SDL as one `%s`. Longer text is cut after the last
  whole UTF-8 sequence that fits with `...` after it, and ends with `...`;
  it is never an error, since the caller cannot act on it. A log message
  below its category's priority is dropped before it is formatted. SDL's
  `va_list` functions are `SUPERSEDED` by this.

## 5. Ownership and lifetimes

SDL's ownership rules are consistent but scattered across 1,269 doc comments.
The wrapper gives each rule a type, so that misusing it fails to compile:

| What SDL hands back | Zig type | Released by |
|---|---|---|
| An object you create (`SDL_CreateWindow`, `SDL_CreateGPUBuffer`, `SDL_OpenAudioDevice`) | a handle type: `*Window`, `*gpu.Buffer`, `audio.Device` | its own verb (`destroy`, `release`, `close`), named after SDL's (`SDL_DestroyWindow`, `SDL_ReleaseGPUBuffer`, `SDL_CloseAudioDevice`) |
| Memory you must `SDL_free` (50 functions) | `Owned([]T)` / `OwnedString` | `.deinit()`, which calls `SDL_free`. Passing it to a `std.mem.Allocator` is a type error |
| Memory SDL keeps (`SDL_GetKeyboardState`, `SDL_GetWindowTitle`, `SDL_GetError`) | `[]const T` / `[:0]const u8` | nothing; each doc comment says how long it stays valid |
| Temporary memory (event text) | `[:0]const u8` | nothing; valid until the next event poll on that thread, as SDL defines it |

Rules:

- **SDL's verb is the documentation.** `destroy` means one owner and
  immediate freeing. `release` means a GPU resource that may outlive the call
  until the GPU is done with it. `close` means a device. The Zig names follow
  SDL's verbs exactly, and none of these types gets a `deinit` alias.
- **Lookups do not transfer ownership.** `windowId.getWindow()` returns the
  same `*Window` as creation, because SDL has one window and anyone may
  destroy it. The doc comment says the caller did not create it.
- **Pointers into SDL's state say what ends them.** A display's desktop
  mode and current mode (`DisplayId.getDesktopMode`, `getCurrentMode`) are
  `*const DisplayMode` into SDL's display record: SDL rewrites them in place
  when the mode changes, and they end when the display is removed or video
  quits. The doc comment names each event that ends or changes one.
- **Strings in.** SDL copies every string it is given unless its doc says
  otherwise. The few exceptions are recorded in the ledger and get a
  lifetime parameter in the doc comment.
- **Buffers in.** `SDL_CreateSurfaceFrom`, `SDL_IOFromConstMem` and
  `SDL_PutAudioStreamDataNoCopy` borrow the caller's bytes. Each of those
  wrappers says so in its name or its first doc line.
- **Must-use results.** A GPU command buffer is either submitted or
  cancelled, and a mapped transfer buffer is unmapped. Each is a distinct
  type whose only exits are those calls (aegis `MustUse` where it fits), so
  forgetting one is caught at compile time or in safe builds.

## 6. Threading: stated and enforced

Every function gets exactly one class, recorded in `ci/ledger.zon` beside
its coverage verdict. The harvester (`tools/harvest.zig`) reads it from
SDL's `\threadsafety` lines. `ci/coverage.zig` harvests the pinned headers
again on every run and refuses an entry whose class or rule differs, so an
SDL upgrade that changes a function's rule fails the check until the new
rule is reviewed. `docs/threading.md` describes the classes and how each is
enforced; the ledger is the table.

| Class | Count | Rule | How the wrapper enforces it |
|---|---:|---|---|
| main | 256 | main thread only | asserts `SDL_IsMainThread()` in Debug and ReleaseSafe |
| any | 657 | any thread | nothing to check |
| conditional | 164 | the thread that created the object, one thread per object at a time (renderer, command buffer, IO stream, surface), or not thread-safe at all (`SDL_SetMemoryFunctions`, some setters) | object-bound: the handle records its creating thread in safe builds (zero-sized in ReleaseFast/Small) and checks it; the rest: the doc comment, and a check wherever one is possible |
| untagged → assigned | 192 | prose-only rules | each gets a class by reading SDL's source, recorded in the ledger with the line that justifies it |

The main-thread check costs one call to `SDL_IsMainThread` in safe builds
(through the dynamic API: a current-thread query and up to three compares)
and is compiled out of ReleaseFast and ReleaseSmall. "Main thread" means
SDL's definition: the thread that initialised video, else events, else the
first thread to call `SDL_Init` or `SDL_SetMainReady`. Before either has
run, SDL answers yes on every thread, so the check cannot fire then.
On macOS that must be the process's real main thread, which AppKit requires
and SDL checks.

The GPU rules are the strictest: a command buffer may be used and submitted
only on the thread that acquired it. `gpu.CommandBuffer` carries that
thread's ID in safe builds and checks it in every method, so recording from
the wrong thread panics with both IDs instead of corrupting a Vulkan pool.

The 2D renderer is main-thread work in SDL's tags: 86 of `SDL_render.h`'s
102 functions are `main`, and each wrapper checks it. Ten are `any` (the
driver list, the software renderer's creation, and the lookups and
property groups of a renderer or texture). Six are `conditional`: the GPU
renderer's creation, the Vulkan semaphores, and the GPU render state's four
calls, which SDL binds to the thread that created the renderer. That one
is `object`-shaped, so `render.GpuRenderState` carries a
`thread_class.Owner` and checks it on each of its calls and on
`Renderer.setGpuRenderState`. None of the ledger's `object` entries is in
`SDL_render.h`.

`docs/threading.md` lists every thread SDL creates on its own: the audio
device threads, the timer thread, HIDAPI and joystick threads, the camera
threads, the asynchronous I/O workers and the dialog threads. The family
rule is "no hidden threads". SDL has them by design, and the README says
so, just as zjolt says Jolt's allocator is process-wide.

## 7. Callbacks

SDL takes 43 callback types, each a function pointer plus `void *userdata`.
The family rule on callbacks decides the shape by how long the callback
lives:

- **A callback used only during one call** (`SDL_qsort`'s compare,
  `SDL_EnumerateDirectory`, `SDL_ShowOpenFileDialog`'s file filter) takes a
  `context: anytype`. The wrapper builds a `callconv(.c)` thunk at comptime
  that calls `context.onX(...)`, typed and inlined. Host code writes no
  `callconv(.c)` and no `*anyopaque` casts.
- **A stored callback** (event watches and filters, hint observers, timers,
  audio stream callbacks, the log output function, the assertion handler,
  window hit-testing, tray entries, property cleanup, `SDL_RunOnMainThread`)
  takes a pointer to a context type. Registration returns a token that holds
  the `(thunk, userdata)` pair SDL needs for removal, so the removal call
  cannot name a different pair. Two shapes differ:
  - **One slot SDL replaces** (the log output function, the assertion
    handler): the token also holds the pair it replaced, and `remove` puts
    that back. Tokens nest, and removing one that is not the latest stops
    the program in every build, since SDL would otherwise keep calling a
    dead context.
  - **One slot SDL replaces, with no getter** (a window's hit test, the
    EGL attribute callbacks): SDL cannot say what it held, so the token
    cannot put it back. `remove` clears the slot (SDL's set call with
    NULL), so these are set and removed one at a time; the doc comment
    says so. Where SDL drops the slot itself (`gl.resetAttributes`, the
    end of video), `remove` is still the call that ends the count below,
    and clearing an empty slot is harmless.
  - **A call SDL makes once and then forgets** (property cleanup,
    `init.queueOnMainThread`): SDL has no removal call, so there is no
    token, and the doc comment says how long the context must live.
    `init.runOnMainThread`, which waits, is a one-call callback.
  - **A registration SDL ends itself, with a cleanup** (the clipboard
    provider, `clipboard.setData`): SDL calls `cleanup` when the next
    `set` or `clear` replaces it, or video quits, so there is no token
    either. The wrapper guarantees that `cleanup` runs exactly once for
    each registration call: where SDL refuses before taking the pair
    (video not running, no mime type) and would never call it, the
    wrapper calls it before returning the error. A context can then free
    itself in `cleanup` on every path. The cleanup thunk ends the count
    below.

  Safe builds count live registrations, and
  `callback.live()` lets a test assert that every one was removed, so a
  leaked registration fails the test instead of leaving SDL to call a
  dangling pointer. (aegis `MustUse` checks only in its own `deinit`, so a
  token that is simply dropped would pass it.)
- **Each stored callback's doc comment names the thread it runs on.** Event
  watches run on the pushing thread, audio callbacks on SDL's audio thread
  with the stream locked (a bound stream's get or put callback with the
  device's lock held too, and a postmix callback with the device's lock),
  timers on the timer thread.
- **Nothing unwinds into SDL.** A Zig callback cannot return an error into
  C. The thunk's signature only accepts a handler that returns SDL's own
  decision type (`bool`, `SDL_HitTestResult`, `SDL_AppResult`), or its Zig
  mirror, so an error union is a compile error. The exceptions are the main
  callbacks, below.
- **Handlers take the API's types.** The thunk converts where nothing can
  be lost (BINDING.md, "Callback conversions"): SDL's integer to a typed ID,
  an aegis unit or a flag word bit for bit, to `?E` for an exhaustive enum
  (null for a value `E` lacks), and a C string to `?[:0]const u8`. A timer's
  handler is `fire(self, id: TimerId, interval: Milliseconds) Milliseconds`,
  not `(u32, u32) u32`.
- **Callbacks do not allocate.** No thunk allocates, so a context can be
  stack- or arena-owned by the caller.

### The main callbacks

`SDL_EnterAppMainCallbacks` runs an app as four callbacks: init, iterate,
event and quit. On some platforms (iOS, the web) that is the only model that
works. On desktop it is how SDL drives a loop that keeps running while a
window is being resized on Windows and macOS. zplatform offers it as
`zplatform.app.run(App, args)`, where `App` is a type with
`init(args) !App`, `iterate(*App) !Flow`, `event(*App, *const Event) !Flow`
and `quit(*App, Outcome)`.

- The thunks are generated at comptime. The `App` value lives in static
  storage generated for each `App` type, and SDL's `appstate` points to it.
  It cannot live in `run`'s frame: on iOS and the web
  `SDL_EnterAppMainCallbacks` returns at once and the callbacks run later.
  The same storage holds the stashed error, so one `App` type runs once at
  a time, which `run` asserts.
- An error from any callback becomes `SDL_APP_FAILURE`. The error itself is
  stashed and returned from `run` once SDL has called `quit`, so the caller
  sees `try zplatform.app.run(...)` fail with the real error.
- The ordinary loop (`init`, then `pollEvents` in the caller's own loop) is
  equally first-class. An engine owns its loop, and nothing pushes it onto
  the callbacks.
- `SDL_main`/`SDL_RunApp` platform entry (WinMain, UIApplicationMain) is
  bound as `app.runMain`. Desktop targets do not need it: SDL starts there
  with "main ready" set, so `init` works directly, and Zig already gives
  Windows programs a UTF-8 argv. iOS, tvOS and GDK must enter through
  `SDL_RunApp` (UIApplicationMain, the game runtime), and `init` fails there
  unless it ran. Android finds the program by an exported C symbol
  (`SDL_main`, or what the activity's `getMainFunction()` names), so
  `app.exportMain(main_fn)` exports one at comptime. Nothing here replaces
  `SDL_main_impl.h` silently: a program targeting those platforms calls
  `runMain` or `exportMain`, and `init` on them without it returns
  `error.MainNotReady` rather than SDL's generic failure. `init.InitError`
  holds `MainNotReady` on every target, so code that handles it compiles
  everywhere; on desktop it never happens. `app.setMainReady` is
  `SDL_SetMainReady` for a program that enters some other way.

## 8. Frame-time behaviour

A game engine's bar: no allocations and no hidden locks on per-frame paths.
zplatform cannot remove SDL's locks, but it can add none of its own, use the
path with the fewest locks, and measure the rest and write it down.

**The binding's own cost is zero.** A wrapper is one extern call:

- Arguments are SDL's own structs, with no conversion.
- Slices pass as pointer and length, with no copies.
- Flags and enums are layout-identical.
- Errors are a compare on the return value.
- In ReleaseFast nothing else is left: the thread checks are compiled out
  and no wrapper allocates.

`bench/dynapi.zig` measures it for the clock: `timer.getTicksNs` against
its raw call, in the same runs, takes the same time (`docs/frame.md`).

**The per-frame paths, with napkin math and the plan to measure them:**

- **Events.** `SDL_PollEvent` takes the event-queue mutex once per call, and
  pumps the platform's queue on the first call each frame. zplatform's
  `pollEvents(buffer: []Event) []Event` calls `SDL_PumpEvents` once and
  `SDL_PeepEvents(GETEVENT)` once, so one lock fetches up to `buffer.len`
  events into the caller's buffer, at 128 bytes each. One `pollEvent` stays
  for callers that want it. Measured, `pollEvent` takes the queue lock
  N + 2 times for N events and `pollEvents` once, plus SDL's main-thread
  callbacks lock once per pump; `docs/frame.md` has the counts and times.
  The queue's entries come from a free list that
  SDL keeps after warm-up. **Text events allocate:** SDL copies their text
  into per-thread temporary memory that is freed on the next poll. A
  steady-state test pins zero allocations for `pollEvent` and `pollEvents`
  on an empty queue and on one holding pushed user events, using the
  counting allocator from section 9.
  The same test covers the GPU frame path (acquire a command buffer, record
  a pass, submit) on lavapipe and on Metal.
- **Keyboard and mouse state.** `SDL_GetKeyboardState` returns a pointer to
  SDL's own array, with no lock. `SDL_GetMouseState` returns floats, with no
  lock. Both pass through as-is.
- **GPU.** Recording a command (bind, draw, dispatch, copy) is one call into
  the backend, which writes into the command buffer with no lock.
  `SDL_AcquireGPUCommandBuffer` takes a backend mutex (Vulkan: one acquire
  lock, plus a pool lookup that allocates only when a thread first acquires
  a buffer), and so does submit. That is two locks per command buffer per
  frame, from SDL. `docs/frame.md` will list every lock and allocation on
  each backend's acquire, record, submit and present, measured with the
  counting allocator and a per-frame trace.
- **Audio.** A stream's put and get take the stream's mutex. A device's
  callback runs on SDL's audio thread with that mutex held. The doc comment
  of every callback that runs under a lock says which lock. Feeding a
  stream each frame (put, available, queued) allocates nothing once SDL's
  queue has warmed up, as long as a frame's put stays within the chunks
  the queue keeps; `docs/frame.md` has the numbers. Acquiring and
  releasing a camera frame allocate nothing on the caller's thread; SDL's
  camera thread allocates for each frame it captures.
- **The 2D renderer** queues commands and runs them at `present`,
  `readPixels`, a target change or a texture update, from a vertex buffer
  that grows by doubling and a command pool SDL keeps
  (`SDL_render.c:400`, `:427`). Measured on the software renderer over a
  surface, a frame of `clear`, a fill of up to 7 rectangles, a texture
  copy, unblended geometry and `present` allocates nothing once a frame
  like it has run, which a test pins. Two paths allocate on every call,
  each pinned by a test so that a fix upstream shows:
  - `renderFillRects` with 8 rectangles or more: SDL scales them into a
    buffer from `SDL_small_alloc`, on the stack below 128 bytes and from
    its allocator above (`SDL_render.c:3997`, `SDL_internal.h:54`), so one
    allocation and one free per call. `renderPoints` with a scale,
    `renderLines` in a logical presentation or with the geometry line
    method, and the lines of more than one rectangle, take the same path
    (`SDL_render.c:3549`, `:3713`, `:3793`). The renderers that draw fills
    as triangles (every desktop GPU backend: Metal, Vulkan, Direct3D,
    OpenGL, GPU; read from source, not yet measured) allocate again when
    queueing them, from 4 rectangles a call (`QueueCmdFillRects`,
    `SDL_render.c:654`). A frame loop that fills many rectangles draws them
    as one `renderGeometry` call, whose vertices SDL copies into its own
    buffer;
  - blended geometry on the software renderer: each triangle with a blend
    mode other than `none` blends through a temporary surface
    (`SDL_triangle.c:302`).

  On a window, `present` asks the window its size in pixels
  (`SDL_UpdateWindowSurface`), which allocates twice and frees twice on
  every driver without its own pixel size (the window queries below); a
  test pins it on the offscreen driver. `GpuRenderState.setFragmentUniforms`
  reallocates SDL's copy of the bytes on every call (`SDL_render.c:6166`).
  The GPU-backed renderers (Metal, Vulkan, D3D, GPU) are not measured
  headlessly yet: their frame path waits for the GPU section's runs.
- **The clock.** `timer.getTicksNs` and the performance counter take no
  lock and allocate nothing after SDL's first read of its clock, which
  registers a hint callback once. A test pins zero allocations.
- **Properties.** A read of a property's own type takes the group's lock
  once and allocates nothing, which a test pins. Reading a number or float
  as a string allocates its text once per value.
- **Window queries.** A window's size, display scale and flags are read
  from SDL's window record with no allocation, which a test pins on the
  offscreen driver. Every call on a window first looks the pointer up in
  SDL's table of live objects under that table's read lock, unless
  `SDL_HINT_INVALID_PARAM_CHECKS` turns the lookup off. The size in pixels and the pixel density
  allocate twice per call on every driver that does not report the pixel
  size itself (X11, KMSDRM, Android, offscreen; Cocoa, Windows and Wayland
  do): SDL finds the window's display to work it out, and
  `SDL_GetDisplayForWindow` writes a window property on every call. A test
  pins that too, so a fix upstream shows. A frame loop keeps the pixel size
  from `SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED`. `gl.swapWindow` is pinned
  allocation-free where the offscreen driver can make a context (EGL); on
  macOS, which has no EGL, the test skips.
- **Logging.** A message below its category's priority costs one
  `SDL_GetLogPriority`, with no lock for SDL's own categories, and is not
  formatted. One that shows is formatted on the stack, then SDL formats it
  again into a 256-byte stack buffer and allocates for a longer one.

**Footprint per subsystem.** Hull measured 240 MB of footprint before its
first picture. Not measured yet: step 6 (section 13) adds a benchmark that
initialises each subsystem alone and then in combination, recording
resident and footprint memory on each OS, and lists what each subsystem
costs and which hint, if any, reduces it.

## 9. Memory

`zplatform.memory.set(allocator)` installs a `std.mem.Allocator` through
`SDL_SetMemoryFunctions`:

- **It is process-wide** because SDL's is: four global function pointers.
  It must be the first SDL call. SDL's own doc says replacing them after
  any allocation corrupts later frees. `set` refuses with
  `error.AlreadyAllocated` once `SDL_GetNumAllocations` is non-zero, so the
  refusal is checked, not just documented. SDL counts only when built with
  `SDL_TRACK_ALLOCATION_COUNT`, which zplatform's build defines (one atomic
  increment or decrement per SDL allocation or free). An SDL substituted
  through the dynamic API without it returns -1, and `set` refuses with
  `error.CountingDisabled`.
- **Blocks carry a header.** SDL's `free(ptr)` and `realloc(ptr, n)` pass no
  size or alignment, while Zig's allocator needs both. Each block therefore
  carries a 16-byte header, as in zjolt's seam.
- **SDL allocates on its own threads**, so the allocator must be
  thread-safe. The doc says so, and a Debug build checks
  `allocator.vtable` against a known non-thread-safe set where it can.
- **Not covered:** static storage, and whatever the OS allocates for SDL
  (AppKit, D3D, the X server). The footprint numbers in section 8 include
  them; the allocator does not see them.
- **`reset`** restores SDL's original functions. It refuses while SDL still
  holds allocations.

## 10. GPU API shape

SDL's GPU API is 97 functions in `SDL_gpu.h`, plus the Vulkan (7) and Metal
(3) glue. It is the closest thing to a zero-cost wrapper in the package,
because SDL designed it as handles and plain-data create-info structs.

- **Handles.** Each handle is an opaque pointer type: `*gpu.Device`,
  `*gpu.Buffer`, `*gpu.TransferBuffer`, `*gpu.Texture`, `*gpu.Sampler`,
  `*gpu.Shader`, `*gpu.GraphicsPipeline`, `*gpu.ComputePipeline`,
  `*gpu.Fence`. The resource handles are released through their device:
  `device.release(buffer)`, one generic over the handle types, dispatching
  at comptime to `SDL_ReleaseGPUBuffer` and the rest.
- **Create-info structs** are SDL's own `extern struct`s with Zig defaults
  on every field, so `.{ .usage = .{ .vertex = true }, .size = n }` is a
  complete buffer description. Their `props` field takes a typed property
  set.
- **Recording.** A command buffer is `gpu.CommandBuffer`, a struct holding
  the handle and, in safe builds only, the acquiring thread. Its methods
  hand out the three pass types:

  ```zig
  const cmd = try device.acquireCommandBuffer();
  const pass = cmd.beginRenderPass(&.{color_target}, null);
  pass.bindGraphicsPipeline(pipeline);
  pass.bindVertexBuffers(0, &.{.{ .buffer = vb, .offset = 0 }});
  pass.drawPrimitives(3, 1, 0, 0);
  pass.end();
  try cmd.submit();
  ```

  `beginRenderPass` takes a slice of `ColorTargetInfo`, and
  `bindVertexBuffers` a slice of `BufferBinding`. Each passes through as
  pointer and count, never copied.
- **Pass misuse.** SDL forbids recording outside a pass, and having two
  passes open at once. A safe build tracks the open pass in the command
  buffer and panics on misuse. A release build is SDL's raw path and costs
  nothing.
- **Uniforms.** `pushVertexUniformData(slot, data: anytype)` takes any value
  and passes its bytes, with no copy on the Zig side.
- **The swapchain.** `waitAndAcquireSwapchainTexture` returns an optional
  texture with its size (null when minimised, which is not an error) and
  must be called on the window's thread.
- **Transfer buffers.** `map` returns `[]u8` of the buffer's size, and a
  must-use mapping that `unmap` consumes.
- **Shaders** come in whatever bytecode each backend takes (SPIR-V, DXIL,
  MSL, Metal library). `device.shaderFormats()` reports which, as a packed
  struct. Cross-compilation is not SDL's job, and it is not zplatform's;
  shader compilers such as Slang emit all of them.
- **Other renderers:** a program with its own renderer uses zplatform for
  the window and its native handle and never touches the GPU API. The GPU
  API is bound completely for every caller whose path to the GPU goes
  through SDL.

**GPU tests.** GPU tests need a device:

- Linux CI installs Mesa's lavapipe (software Vulkan).
- macOS runners have a Metal device.
- Windows runners have no GPU, so DXGI lists only the "Microsoft Basic
  Render Driver" (WARP). D3D12 must run on it there: a test that only runs
  on a developer's machine is no test. SDL takes adapter 0 through
  `EnumAdapterByGpuPreference` with no `DXGI_ADAPTER_FLAG_SOFTWARE` check
  and a feature-level floor of 11_0 (`SDL_gpu_d3d12.c`, `PrepareDriver` and
  `CreateDevice`), so on a GPU-less runner it should pick WARP; the
  release tier's `gpu-warp` job is the hosted run that proves it (§11). If
  it does not, the fix is an SDL property or hint, or a reasoned retrofit
  patch, recorded in UPSTREAM.md.

Each GPU test renders a triangle offscreen, reads it back and compares
pixels. A missing device skips the test by name and never passes silently.

## 11. Proof

**The ABI check.** This follows zjolt's mechanism (`docs/abi.md` there),
pointed at SDL's headers instead of our own. A test-only module translates
`SDL3/SDL.h` with `addTranslateC`, and a comptime walk over `zplatform.c`,
compiled and never linked, compares every declaration by name:

- every function's parameter count, variadic-ness, and parameter and return
  types by size, alignment and scalar identity (signedness, int or float);
- every struct field paired by name with its offset;
- every enumerator's value;
- every `#define` constant the raw layer re-declares, including all 267 hint
  names and 290 property names, compared string for string.

A declaration the walk cannot classify is a compile error.
`ci/abi_drift.zig` proves the walk refuses what it promises to. In a
scratch copy of the sources it makes one edit of one raw file at a time (a
field's type changed in signedness alone, a field dropped, a constant's
value, a parameter's type, a return type, a function dropped, an
enumerator's value, a `va_list` declared as C's own `[*c]u8`, a macro's
body off by one), compiles the declarations and runs the macros for each,
and counts a
mutation refused only when the check fails with a line that names the
declaration. The unmutated check must pass first, or no refusal would
prove anything. It builds the check once per mutation, so it is a step of
its own (`zig build abi-drift`), run by the nightly tier. Translate-c's `[*c]` residue (a pointer's pointee
type is compared only by size) is covered the zjolt way, by a C smoke test
that drives the same scenarios through SDL's header.

**Coverage.** `tools/` harvests the 1,269 functions from `SDL_dynapi.sym`.
`ci/coverage.zig` fails unless each one is accounted for:

- **wrapped**: a Zig API function calls it. The ledger says `.wrapped`,
  and the check refuses the verdict unless `c.<header>.SDL_X` appears in an
  API source: `src/**/*.zig` but `src/c/`, `src/c.zig`, `src/testing/`,
  `src/tests.zig` and the `*_test.zig` files.
- **raw**: declared in `zplatform.c` but deliberately not wrapped, with a
  verdict from a closed list:
  - `STD`: Zig's std does the same job (`SDL_strlen`, `SDL_sinf`,
    `SDL_qsort`). This covers most of stdinc's 166.
  - `SUPERSEDED`: another wrapped function does the same thing strictly
    better (`SDL_PollEvent` beside `pollEvents`, which is wrapped anyway).
  - `PLATFORM`: a platform outside the family's targets (Android, iOS,
    GDK). Still declared, and still reachable raw. The ledger lists these as
    **open**, not closed: mobile targets need them wrapped, and the tally
    counts them separately from what is done.
- **exempt**: not declared at all, with its reason. There is one:
  `JNI_OnLoad`, Android's loader hook, which SDL exports and no header
  declares. The `va_list` functions are declared (BINDING.md says how) and
  are `SUPERSEDED` by the formatting Zig does itself.

Every `STD` and `SUPERSEDED` verdict names its replacement in a structured
`.by` field beside its prose `.text`, and the coverage check reads it:

- `STD`: `.by` is a dotted path that starts `std.` (`std.fmt.bytesToHex`).
  The check does not resolve it, since std is not among the sources it
  reads; the path's form is checked, and a reviewer reads the rest.
- `SUPERSEDED`: `.by` is `zplatform.` and a path that must resolve in the
  API sources, read lexically as a reader would: from `src/zplatform.zig`,
  through `@import("x.zig")`, aliases (`pub const Error = @"error".Error;`)
  and container declarations, to a `pub` declaration or field. A name that
  no longer exists, or that is not `pub`, fails the check; so does a path
  through anything the check cannot follow (a function's result), rather
  than pass on a guess.
- `PLATFORM` names no replacement and has no `.by`.

The prose stays, for the reason; `.by` is what the check holds to the
source. The README shows the tally, which is the check's own output
(`zig build coverage-table`): preflight's snippets check runs it and
refuses a README whose copy differs. The README's prose states no count of
the ledger's, so no number there can drift from it. `docs/coverage.md`
describes the verdicts and the check.

**Thread classes.** Section 6. A second lexical check, in
`ci/coverage.zig`, verifies that each wrapper of a main-class function
calls the assertion: every `c.<header>.SDL_X` of a function SDL tags
`main`, or that the ledger assigns `main` itself or through its family,
must follow `thread_class.main(` in the innermost function around it. A
reference outside any function is refused.

**API mirrors.** The ABI check also walks the API's public types and
proves each typed ID, flag word, enum and aegis scalar against its raw twin
(BINDING.md, "API mirrors").

**Tests.** There is one characteristic test per subsystem, not one per
function, with each fixture built in code. They run headless where SDL
allows:

- video and events on the `offscreen` driver (real windows, rendered to
  memory) and the `dummy` driver;
- audio on `dummy` and `disk` (what was played written to a file and read
  back, and recording read from one);
- the renderer on `software`, plus each GPU-backed renderer where a device
  exists;
- joysticks through SDL's virtual joystick API (`SDL_AttachVirtualJoystick`),
  which gives gamepad, rumble and sensors a real code path with no hardware;
- the camera on SDL's `dummy` camera driver, which lists and opens no
  camera: the tests cover each call with no camera, and an open camera
  stays untested, since SDL has no virtual camera. The README says so.

The memory seam can be installed only while SDL holds no blocks, which is
once per process, so the test binary installs it at start over a
thread-safe allocator, and the allocation tests read its counts. It counts
and does not fail: a fault-injecting schedule, under which an allocation
failure inside SDL must reach the wrapper as `error.SdlFailed` and never
as a crash, is not built yet. Each SDL parser a caller can feed untrusted
bytes gets a fuzz target with the API that takes its input: BMP
(`SDL_LoadBMP_IO`), PNG (`SDL_LoadPNG_IO`), WAV (`SDL_LoadWAV_IO`) and
gamepad mapping strings. None exists in 0.1.0. Crashes found there go in
`UPSTREAM.md`. `docs/testing.md` says how the tests run.

**Test setup comes first.** Every test reaches SDL through a process
whose memory seam must be installed before SDL's first allocation, and
whose drivers must be the headless ones, and the tests run in a random
order. So every `test` block in `src/**/*_test.zig` (but the raw layer's
and the ABI check's) begins with `try headless.setUp();` or
`try headless.requireSeam();`, written so, as its first statement.
`ci/test_setup.zig` (`zig build check-test-setup`, one of preflight's
extra checks) reads the tokens and refuses any other first statement,
naming the test; a helper that calls `setUp` itself does not count, since
the check cannot see into it.

**The consumer test** is preflight's consumer check over `ci/consumer.zig`:
a project that depends on zplatform through `b.dependency`, built with
nothing fetched, which the check then runs. It opens a window on the dummy
driver, draws a frame with the software renderer and reads it back, pushes
an event of its own and polls it, and exits 0. The README's examples are
quoted from files that are compiled and run.

**D3D12 on WARP** (section 10, "GPU tests") is a program of its own,
`src/testing/gpu_warp.zig`, over `zplatform.c` alone until the Zig GPU API
exists, and a step of its own, `zig build gpu-warp`: run on a Windows host,
compiled for any other target. It forces the `direct3d12` driver (debug
mode off, DXIL), prints the driver and the adapter SDL reports, clears a
4x4 `R8G8B8A8_UNORM` colour target in a render pass (load op clear, no
shaders), downloads it in a copy pass, waits on the submission's fence and
checks all 16 pixels against the clear colour, each channel a different
multiple of 1/255. SDL's GPU log is printed at verbose, so a refusal's
reasons (`D3D12_PrepareDriver` logs them as warnings: the DLLs, adapter 0,
feature level 11_0, resource binding tier 2, shader model 6.0) reach the
log. It exits 2 when SDL refuses the driver, 1 on any other failure with
`SDL_GetError`, and 0 when every pixel is right. The release tier runs it
on `windows-latest`, which has no GPU, so the adapter there is WARP; a
release job also runs nightly. It is awaiting its first run: until a
hosted run passes, D3D12 on WARP is unproven.

**CI** is preflight's generated caller, in the family's tiers:

- landing: the source checks (coverage, test setup and the consumer check
  among them), the README's snippets, and the Debug suite on native Linux,
  macOS and Windows. Compiling is nearly all of a suite's time, so the hosts
  share what does not depend on them (docs/testing.md): each target's ABI is
  checked on one host, and the tests are analysed for the msvc ABI on Linux;
- release: the ReleaseSafe suite on every host, with the C smoke test over a
  sanitized SDL and on macOS the other macOS architecture, and ReleaseFast on
  Linux, the hardened run, and the cross job, which compiles every target of
  `ci/workflow.json`: Linux x86_64 and aarch64 with glibc and with musl,
  and Windows x86_64 and aarch64 (gnu), linked against the Windows SDK on
  the Windows runner; and the D3D12-on-WARP proof (`gpu-warp`) on
  `windows-latest`;
- nightly: the ARM runners' suites, the Debug suite of each musl target on
  its Linux runner, ThreadSanitizer, and the ABI-drift mutations.

`x86_64-windows-msvc` needs a Windows host with the Windows SDK and is not in
CI yet. The caps are preflight's.

## 12. The family rows zplatform uses

| Row | Use |
|---|---|
| bay | pins, development, release |
| preflight | the gate and the generated CI |
| glint | lint, with the aegis pack gated |
| gantry | `ci/layers.zig`: raw layer < seams (error, memory, thread_class, callback) < subsystems < root |
| aegis | `int.cast` at every `usize`→`int` narrowing; `units` for SDL's clock, wall time and timer intervals; `MustUse` for command buffers and mappings; `assert.invariant` where a path must not run; `input.Untrusted` at the four parsers that fuzz targets cover |
| shakedown | the benchmark harness (`bench/`); failing allocators and fuzz targets, once built (section 11) |
| retrofit | only if SDL ever needs a patch |

Not used: airlock, since zplatform publishes no files (SDL's own
`SDL_SaveBMP` and storage writes are SDL's I/O, which the README states),
and reactor, since SDL has its own threads (section 6).

## 13. Order of work

Each step is bound, wrapped, tested and counted before the next one starts.

0. **Foundation.**
   - The repo with the generated CI caller.
   - `build.zig` compiling SDL for every target, with the Linux header
     dependencies and the wayland-scanner step.
   - The harvester, the coverage ledger with each function's thread class,
     the ABI check with its drift mutations, the memory seam, `error.zig` and
     `callback.zig`.
   - Every one of the 1,269 functions declared raw in `src/c/` from the
     start, so coverage is a count of wrapped functions and never of missing
     declarations.
1. **Hull's set** (481 functions): core, video, events and input, time, and
   2D (render, surface, pixels, rect, clipboard). IME composing text lands
   here: `SDL_StartTextInputWithProperties` and `SDL_EVENT_TEXT_EDITING`
   with candidates. Hull switches once this step's tag exists. **First
   release, 0.1.0.**
2. **Devices** (199): gamepad, joystick, haptic, sensor, HIDAPI, on virtual
   joysticks.
3. **Audio and camera** (73).
4. **GPU** (107), with the triangle read-back on each backend, and
   `docs/frame.md`'s GPU section.
5. **Files and processes** (103).
6. **Threads, system, stdinc** (306), then the footprint bench and the 1.0
   review of the ledger.

## 14. Decisions

- SDL is a hash-pinned `build.zig.zon` dependency, with retrofit for any
  patch, and no copy in the repo.
- SDL's dynamic API stays on. Its cost is measured and stated.
- Configured headers are generated per target in `build/linux.zig`, with no
  Python, no meson and no checked-in output.
- D3D12 is proven on a hosted Windows runner through WARP before it counts
  as tested.
- Recoverable states are types or events. `PLATFORM` verdicts stay open. The
  zero-allocation proof extends to the GPU frame path.
- **Hints have one generic accessor**, `hints.set(name, value)` and
  `hints.get(name)`, over the raw layer's 267 `SDL_HINT_*` names, not one
  typed accessor each. SDL documents each hint's values in prose ("0",
  "1", a driver list, a number, a comma-separated mapping), not in a form a
  generator can turn into types, and new SDL versions add hints. 267
  hand-written accessors would be guesses that drift from SDL; the raw
  constant is checked against SDL's header byte for byte, and
  `hints.getBoolean` reads SDL's own boolean rule.
- **The binding's machinery is internal.** `thread_class`, `callback`,
  `mirror` and `ownership` are imported by the API's files and not
  re-exported by `zplatform`. A user needs none of them by name: `Owned`
  and `OwnedString` are re-exported, a handle's `fromRaw` and `toRaw` are
  its own, and a thread-bound object carries its owner. Exporting them
  made their helpers public API, which every change would then have to
  keep.
- **The renderer and its textures share a file.** `Renderer` and `Texture`
  name each other (a texture's renderer, a renderer's target and the
  textures it draws), and preflight refuses an import cycle between files,
  so both live in `src/render/renderer.zig`; `render.zig` is the
  namespace and the creation functions.
- **The renderer's caller buffers are bounded from SDL's readers.**
  `render.updateLen` is the largest of what each reader of
  `SDL_UpdateTexture` takes, including the software YUV reader that copies
  a whole planar image at once whatever the pitch
  (`SDL_yuv_sw.c:123`). `Texture.lock` asserts its area lies inside the
  texture, since `SDL_LockTexture` does not cut it and would hand out
  pixels past its buffer; `updateYuv` and `updateNv` call nothing for an
  area that misses the texture, since SDL ignores its own intersection
  result there and would read with a negative width.
- **`renderGeometryRaw` reads the caller's own layout without a cast.**
  SDL takes each attribute as a typed pointer and a stride in bytes. An
  attribute (`render.Points`, `render.Colors`) is that pointer, the stride
  and the count of values, made by a constructor from the caller's types:
  a field of the caller's vertex struct (stride: the struct's size), an
  array of the values (stride: the value's size), or one value repeated
  (stride 0). The pointer comes from the field's own address, so neither
  the binding nor the caller reinterprets bytes, and the bound is the
  count. A byte-slice design was tried first: it needed a pointer
  reinterpretation in the API, which glint's P007 bans outside the
  declared seams. Indices are a tagged union of `u8`, `u16` and `u32`
  slices, so the index size cannot disagree with the slice.
- **The GPU render state uses SDL's raw GPU types** (`zplatform.c.gpu`)
  until the GPU API lands; its doc says so. `Renderer.getGpuDevice` and
  `render.createGpuRenderer` likewise.
- **SDL's quirks are documented where they surprise, not hidden.** The
  software renderer's output size is its render target's while one is set;
  `getOutputSize` says so and a test pins it.
- **Properties are typed by their SDL name.** `props.set(.SDL_PROP_X_NUMBER,
  640)` takes the raw constant's name as an enum literal; the last word of
  that name (`_STRING`, `_NUMBER`, `_FLOAT`, `_BOOLEAN`, `_POINTER`) gives
  the value's type at compile time, and the raw layer gives the string. A
  misspelt name or a wrong value type does not compile, and nothing is
  looked up or allocated at run time. Names of the app's own go through
  `setNumber`, `getString` and the rest.
- **Gamepads' per-ID queries are free functions.** A joystick's are methods
  of `joystick.JoystickId` (`id.getName()`), but `gamepad.getNameForId(id)`
  and the rest of `SDL_Get*ForID` in `SDL_gamepad.h` take the ID as their
  argument: a `JoystickId` method returning a `*Gamepad` would make
  `joystick.zig` and `gamepad.zig` import each other, which preflight
  refuses, and SDL names the gamepad's set separately anyway. `Gamepad`
  names `Joystick` (`getJoystick`), never the reverse.
- **`error.Disconnected` is told by asking SDL, after the failure.** A
  call on a device handle that fails asks `SDL_JoystickConnected` (or
  `SDL_GamepadConnected`) and, when that says no, the handle's ID, which
  SDL keeps after the device goes and gives as 0 for a handle it does not
  know. Disconnected is gone with a known ID; everything else is
  `SdlFailed`. This is the one place a wrapper calls SDL between a failure
  and its return, and it keeps section 4's rule in effect: for a handle SDL
  knows neither question sets a message, and for one it does not they set
  the invalid-parameter message the failed call set already (a test reads
  it back). Only the calls SDL fails for a gone device map; a read SDL
  answers at rest (an axis, a button) has no failure to map.
- **A negative joystick index stops the program.** SDL's per-index reads
  (`SDL_GetJoystickAxis`, `AxisInitialState`, `Ball`, `Hat`, `Button`)
  check only the upper bound and read before their array with a negative
  one (`SDL_joystick.c:1759`, `:1782`, `:1808`, `:1831`, `:1861`), so the
  wrappers assert `index >= 0` with `aegis.assert.invariant`, on in every
  build, as the caller-buffer contracts are (`buffer_death.zig`).
  UPSTREAM.md.
- **A virtual joystick's callbacks are one context's methods.**
  `joystick.attachVirtual(desc, context)` takes a description in Zig types
  (slices for its touchpads and sensors, a name) and a pointer whose type
  declares any of `update`, `setPlayerIndex`, `rumble`, `rumbleTriggers`,
  `setLed`, `sendEffect`, `setSensorsEnabled` and `cleanup`; SDL is given
  only the ones declared, so a missing `rumble` is SDL's own "unsupported"
  and the device's capability properties say what it has. The registration
  is a stored callback (section 7), released by SDL's `Cleanup`, which it
  calls once when the joystick is detached, when joysticks quit, or when
  attaching fails after SDL took the description. If SDL cannot allocate
  its first record it calls nothing, and the registration's count in safe
  builds stays one high; the wrapper cannot tell that failure from a later
  one.
- **USB vendor and product IDs are typed, once.** `usb.VendorId` and
  `usb.ProductId` wrap SDL's `Uint16`, so the two cannot be swapped
  (glint's P008); `joystick` and `hid` re-export them. A 0 a joystick
  query reports for "unknown" is null there, and the same 0 is `any` in
  HIDAPI's filters. SDL spells the number `Uint16` in the joystick calls
  and `unsigned short` in HIDAPI's, two Zig types, so each ID declares the
  second in `raw_also` and the ABI check proves the two are one integer
  on every target it compiles for; a test of Zig's C type sizes covers
  the family targets a host does not build. Two pairs of types for one
  idea made a caller convert between them for nothing.
- **`joystick.PowerState` lives with joysticks.** It is SDL's
  `SDL_PowerState` from `SDL_power.h`, which joysticks report per device;
  the system's power information will take the same type when that header
  is wrapped. It is open (non-exhaustive), as every enum an event payload
  holds is: an event is memory a driver or the app filled, which may hold
  a value SDL does not name.
- **Event payloads hold the API's types where SDL's field is the type.**
  A hat event's `value` is `joystick.Hat`, a battery event's `state`
  `joystick.PowerState`, a gamepad sensor event's `sensor`
  `sensor.SensorType` (its `Sint32` is listed in `raw_also`). A gamepad
  axis or button event holds SDL's `Uint8`, not the enum, so the field
  stays a `u8` and `getAxis` and `getButton` read it as an optional
  `gamepad.GamepadAxis` or `GamepadButton`, as `MouseButtonEvent.getButton`
  does.
- **`gamepad.reloadMappings` refuses an open gamepad.** SDL's reload frees
  every mapping, including the one an open gamepad's `name` and `mapping`
  point at, and leaves the gamepad pointing at it when the reloaded
  database has no mapping for it (UPSTREAM.md). The wrapper counts the
  opens `open` made less the `Gamepad.close`s, and `reloadMappings` with
  any left stops the program with `aegis.assert.invariant`, in every
  build, as the HIDAPI reference rules do. An error was the other choice;
  it is not taken because the state is the caller's own (it opened the
  gamepads), there is nothing to retry, and a caller that ignored the
  error would gain nothing a stop does not tell it sooner. The count is
  the wrapper's, not SDL's, since SDL has no query for its open gamepads
  (a disconnected one is open but not listed): a gamepad opened through
  the raw layer is not counted, and one left open when gamepads stop
  counts until it is closed.
- **Names, paths and serials are SDL's per-thread copies.** SDL hands every
  device string out through `SDL_GetPersistentString`: a copy per thread,
  kept until that thread ends or SDL quits. The wrappers return them as
  `[:0]const u8` and say so; the first read of a string on a thread
  allocates (docs/frame.md).
- **`sensor.SensorId` lives with sensors.** It moved from `events` to
  `sensor.zig`, which `events` re-exports, as `JoystickId` moved to
  `joystick.zig`: the ID's methods are the sensor's per-ID queries.
- **A haptic device's features nest the effect kinds.** `haptic.Features`
  is a `packed struct(u32)` whose low 16 bits are `haptic.EffectTypes`,
  the flag word `Haptic.getFeatures` and an effect's kind share, so a
  caller tests `features.effects.sine` and the same type names an
  effect's kind. The ABI check now walks a nested flag word at bit 0
  (`checkFlags`), and BINDING.md allows one.
- **Each effect kind has its own type enum.** SDL's effect structs share
  one `Uint16 type` across sixteen constants; each kind's mirror
  (`haptic.Periodic`, `Condition`, ...) types its field with only the
  constants that kind takes (`PeriodicType` has the five waves), and the
  kinds with one constant default it. An effect is written as a literal
  of SDL's union, `.{ .periodic = .{ .type = .sine, ... } }`: a typed,
  zero-cost construction with no constructor functions, and a kind's
  `type` cannot name another kind's constant.
- **`Haptic.unpause` for `SDL_ResumeHaptic`.** `resume` is a Zig keyword.
- **`Haptic.getEffectStatus` clears the message first.** SDL returns
  false both for an effect that is not playing and for a failure, and
  clears its message only after its own checks, just before it asks the
  device (`SDL_haptic.c:694`). The wrapper clears it before the call too,
  and reads a false return with a message as `SdlFailed` and one without
  as not playing, so a stale message from an earlier call cannot turn
  "not playing" into a failure.
- **A haptic device carries its thread.** SDL's haptic calls have no lock
  and touch the device's state, so a `Haptic` is a struct of the handle
  and a `thread_class.Owner`, as `render.GpuRenderState` is, and each
  call that changes the device checks it; its fixed values (name,
  features, effect counts) are any-thread, as the ledger has them.
- **HIDAPI's reference count is the program's to keep honest.** SDL
  counts `SDL_hid_init`s with no lock, its HIDAPI joystick driver holds
  references in the same count, and `SDL_hid_enumerate`, `open`,
  `open_path` and `device_change_count` take a reference of their own
  when none is held, which nothing releases. `hid` counts the program's
  own `init`s and asserts, in every build, that `exit` has one to give
  back and that those four calls run after an `init` (death tests). This
  is stricter than SDL's documented lazy init.
- **A HID device carries its thread and can be handed over.**
  `hid.Device` holds a `thread_class.Owner`; `Device.takeOver` makes the
  calling thread its owner, so a blocking `read` can run off the main
  thread without the device being shared.
- **HIDAPI's device records are read in place.** `hid.DeviceList` views
  SDL's linked list and its `deinit` calls `SDL_hid_free_enumeration`,
  not `SDL_free`; `hid.DeviceInfo` is SDL's record behind getters, and
  its strings are `[:0]const hid.WideChar` with no copy. `hid.wideToUtf8`
  converts one into a caller's buffer. `VendorId` and `ProductId` are
  typed, so the two `u16`s cannot be swapped.
- **`audio.AudioDeviceId` and `camera.CameraId` live with their
  subsystems.** They moved from `events` to `audio.zig` and `camera.zig`,
  which `events` re-exports, as `JoystickId` and `SensorId` moved: each
  ID's methods are the subsystem's per-ID queries. The default device
  constants are `AudioDeviceId.default_playback` and `default_recording`.
- **`audio.Device` is a value.** SDL names a logical device by its ID
  alone, with no pointer, so `AudioDeviceId.open` returns a struct
  holding the ID, and `Device.close` is SDL's verb. `Device.unpause` is
  `SDL_ResumeAudioDevice`, as `Haptic.unpause` is (`resume` is a
  keyword); a stream's `pauseDevice`, `resumeDevice` and `devicePaused`
  keep SDL's names, which have no keyword in them.
- **`audio.AudioFormat` is open.** SDL builds a format from bit fields
  (`SDL_DEFINE_AUDIO_FORMAT`), so a value may name a format its
  converters do not take. The native byte order's aliases (`SDL_AUDIO_S16`
  and the like) are declarations chosen by the target's byte order, as
  SDL's header chooses them; the `SDL_AUDIO_MASK_*` constants are the
  format's bit fields, which the methods read, and are listed in
  `raw_omitted`. `AudioFormat.of(T)` maps a Zig sample type to its
  format.
- **Typed samples check the stream's format.** `Stream.putSamples` and
  `getSamples` take a Zig sample type and, in Debug and ReleaseSafe, read
  the stream's format (one more take of its lock) and stop the program on
  another type, naming both; ReleaseFast compiles the check out, since a
  wrong type there makes wrong sound but reads nothing it should not.
  `putPlanarSamples` checks in every build, as a caller-buffer contract:
  SDL reads each channel's buffer at the size of the stream's samples, so
  another type would have it read past the caller's buffers. It also
  bounds `samples` by the widest frame, since SDL's own length
  (`frame size × samples`) wraps an `int` and then overflows its
  interleave buffer (UPSTREAM.md), and it passes SDL eight channel
  pointers padded with null, since SDL reads the first even when given
  none.
- **A stream's two formats are one optional pair.** `Stream.getFormat`
  returns `StreamFormat{ input, output }`, each null until set: SDL fills
  both and fails when either is unset, which would hide the one that is.
- **A stream's and a device's callbacks are slots.** The get, put and
  postmix callbacks each have one slot SDL replaces, so each setter
  returns a token whose `remove` sets the slot to null under the lock
  SDL's calls hold, as the window hit test does. Removing before
  destroying the stream (or closing the device) is the caller's.
- **`openDeviceStream` takes no callback.** The device starts paused, so
  the caller sets a get or put callback through `Stream.setGetCallback`
  or `setPutCallback` (one registration path, with its token) before
  `resumeDevice`.
- **`Stream.unbind` leaves a device stream alone, by a mark.** SDL means
  `SDL_UnbindAudioStream` to ignore a stream from
  `SDL_OpenAudioDeviceStream`, and instead clears the stream's binding
  while its device keeps reading it; destroying it then leaves the device
  reading freed memory (UPSTREAM.md). `openDeviceStream` sets the
  property `zplatform.audio.device_stream` on its stream, and `unbind`
  and `unbindStreams` skip a stream that carries it. Reading the mark
  makes a properties group on a stream that has none, one allocation
  per stream, on a call that is not per-frame.
- **A no-copy put releases exactly once.** `Stream.putDataNoCopy` takes
  the bytes with a context whose `release` SDL calls when it is done with
  them, or null for bytes that outlive the stream. The registration is
  counted before the call, since SDL may release during it, and when SDL
  refuses the data, which it then never releases, the wrapper calls
  `release` itself, so the context may free itself there on every path.
- **A stream's lock carries its thread.** `Stream.lock` returns a
  `StreamLock` whose `unlock` checks the locking thread, as
  `joystick.Lock` does: SDL requires it, and another thread's unlock of a
  pthread mutex fails into SDL's own assertion.
- **WAV loading returns the samples with their format.** `audio.loadWav`
  and `loadWavIo` return `audio.Wav{ spec, data }`, the data an
  `Owned([]u8)`. `loadWavIo` takes SDL's raw `SDL_IOStream`, as
  `gamepad.addMappingsFromIo` does, until `SDL_iostream.h` is wrapped.
- **`Camera.acquireFrame` clears the message first.** SDL returns NULL
  both for no frame yet and for a failure, and sets a message only for
  the failure, so the wrapper clears it before the call and reads a NULL
  with a message as `SdlFailed`, as `Haptic.getEffectStatus` does. The
  frame is a `camera.Frame` value whose `release` gives it back; its
  surface is borrowed until then.
- **A camera's formats are one allocation.** `CameraId.getSupportedFormats`
  returns `Owned([]const *const camera.CameraSpec)`: SDL puts the
  pointer array and the specs in one block, which `deinit` frees.
- **The tests select the dummy camera driver.** `headless.setUp` sets
  `SDL_HINT_CAMERA_DRIVER` to `dummy`, as it does video and audio, so no
  test reaches the platform's camera, or its permission prompt.
