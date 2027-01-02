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
own `SDL_DYNAPI_entry` and `JNI_OnLoad` (Android's loader hook, which no
header declares), and it matches the `SDLCALL` declarations in
`include/SDL3/*.h` one for one, apart from two that exist only for
documentation (`SDL_CreateThread`, `SDL_CreateThreadWithProperties`: macros in
practice). Every one of them is exported on every platform. The
platform-specific ones (Android, iOS, GDK, Linux thread priority) have stubs
elsewhere that fail with "not supported", so every target can declare every
function.

The headers also define 162 structs, 96 enums, 43 callback types, 267 hint
names, 290 property names and 124 event types (the enumerators of
`SDL_EventType`, markers included).

Each function's doc comment carries a `\threadsafety` line. Harvested, those
lines give each function a thread class. The doc comments also say who frees
what a function returns. The table counts both by subsystem group, in the
order the groups were bound:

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

Group 1 (481 functions) is what a program with a window and the 2D renderer
calls, and everything near it.

## 2. Upstream and build

### The pin

SDL is a **hash-pinned dependency in `build.zig.zon`** on the `release-3.4.22`
source (commit `4efb4a0…`). Zig checks the hash on every fetch, so there is no
`libs/` copy to keep in step and no separate vendor check. `UPSTREAM.md`
records the tag, the commit, the date it was checked, and every SDL behaviour
this package works around.

No patches are planned. If one is ever needed, it goes in `patches/sdl`
through retrofit, and its reason goes in `UPSTREAM.md`.

### What gets compiled: SDL with no options

A library has no build options that a consumer's build depends on. zplatform
therefore compiles one SDL configuration per target and offers no
`-D` options. A target that needs a kit only its user has takes its path through
a function in `build.zig`, `add`, never as a `-D` option: an option of a library
would have to be passed down by every package between. (`-Dvulkan-driver` is of one test step alone, docs/testing.md.)
What Zig's target cannot say, that a build is for Microsoft's GDK, is said in
one place, `build/target.zig`, which no option reaches (section 14).

- **Every driver is compiled.** Every backend that SDL supports on a target
  is in the build. On Linux every system library is opened at run time with
  `dlopen`, through SDL's `SDL_*_DYNAMIC` sonames. The binary links only libc
  and libm, and it still runs on a machine that has X11 but no Wayland, or
  PipeWire but no PulseAudio. A driver costs code size, but no run-time cost
  until it is selected.
- **Subsystems a caller does not use cost nothing at run time.** SDL starts a
  subsystem only on `SDL_Init` / `SDL_InitSubSystem`. The memory footprint of
  each is not measured (section 8).
- **SDL's dynamic API stays on, on desktop**, as upstream intends (SDL turns
  it off on phones, the web and consoles). For a shipped game it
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

The targets are Linux x86_64 and aarch64 (glibc; musl too, see below), macOS
aarch64 and x86_64, Windows x86_64 and aarch64 (gnu ABI, plus MSVC on
x86_64), iOS aarch64, for a device and for the simulator, and Android aarch64
and x86_64. tvOS, visionOS, the web and the consoles are not built; `add` takes
an SDL for them from elsewhere. There is no CMake.
`build/sdl.zig`, `build/linux.zig` and `build/android.zig` list every translation
unit explicitly per target, with no globs, and write SDL's `SDL_build_config.h`
from a Zig table per OS.

**Linux system headers.** SDL needs headers, but no libraries, from about
twenty projects: libX11 and its extensions with xorgproto, xcb, xkbcommon,
wayland, libdecor, ALSA, PulseAudio, PipeWire with SPA, JACK, D-Bus, GLib for
the IBus input method, IBus itself, libudev, libusb, liburing, libdrm, gbm,
and EGL/GL. Three kinds of files are involved:

1. **Plain headers** are copies of each project's own, in `third_party/`, so a
   Linux build fetches none of these projects, and no consumer depends on their
   hosts. Only the files a build reads are there, unchanged and under their own
   licences. `third_party/files.zon` lists them with their hashes, which a test
   checks. The pins they come from are in a build of their own,
   `tools/linux-headers`, which copies them and compares them with upstream.
2. **Wayland protocol code** is generated during the build. zplatform
   compiles `wayland-scanner` (C, from wayland's source in `third_party/`, with
   expat)
   for the host and runs it over the protocol XML files SDL ships in
   `wayland-protocols/` and over wayland's own `wayland.xml`. Nothing
   generated is checked in.
3. **Configured headers** (`glibconfig.h`, `dbus-arch-deps.h`, liburing's
   `compat.h` and `io_uring_version.h`, and others) are generated per target,
   in `build/linux.zig`. They encode the target's type sizes, so one
   checked-in copy would be wrong for a cross target. The rules:
   - Where the template style fits, `b.addConfigHeader` reads the template from
     `third_party/`.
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
`xcrun --show-sdk-path`. Both macOS architectures build from either Mac. A
Linux or Windows host refuses a macOS target by name and does not fail halfway
through.

**iOS** shares with macOS the sources, keys and frameworks SDL's CMake gives
both (`apple_*` in `build/sdl.zig`), and has lists of its own for the rest:
UIKit for video and power, CoreMotion for sensors, CoreBluetooth for HIDAPI,
and SDL's dummies for file dialogs, trays and haptic devices. Five things
differ in the build:

- The SDK is `iphoneos`, or `iphonesimulator` where the target's ABI says
  simulator, and both come with Xcode alone. Without one the build is
  configured and SDL's own step fails with the reason, as for macOS.
- Zig ships C headers and a libSystem for macOS and none for iOS, so what
  compiles C or links for iOS takes the SDK's (`addSystem`). That includes
  the SDK's `SubFrameworks` folder, which UIKit's libraries refer to and Zig's
  linker does not search by itself. The SDK's libSystem is linked by the name
  `System.B`, since for libc Zig links its own, in which a device's symbols are
  missing.
- Every C and Objective-C file, macOS's too, is given its SDK with `-isysroot`.
  Else clang takes the one in `SDKROOT`, which Xcode and many a CI machine set
  for everything they run, and which may be another system's.
- libobjc is named, since nothing else links it there.
- iOS starts a program on a device only when each segment but `__LINKEDIT` ends on
  a 16 KB page, in memory and in the file. Zig's linker writes the exact sizes, as
  its master did on 2027-01-02, and the simulator takes them, so only a device
  shows it. `wholePages` in `build.zig` rounds them (`build/ios/pages.zig`), on
  any program, before it is signed. The Macs' suites check what it makes, and fail
  once Zig's own file needs nothing, so that the step goes then.

An example has run in the simulator and on an iPhone 13, with iOS 27.2.

**Android** is Linux to Zig, with an ABI of its own, and shares nothing of the
Linux build: `build/android.zig` has its files and keys, which are those SDL's
CMake configures with the NDK. Six things are its own:

- **The C library is the NDK's.** Zig has none for Android, and takes one from a
  file that names its folders. `build/android/libc_file.zig` writes it as the
  build runs, after it has looked whether the NDK has the target's API level.
  Every program that links there needs the file, and a build script can set it
  only on the program itself, which is why `add` returns something with an
  `addTo`.
- **The NDK is looked for where Google's tools look**, in four variables of the
  environment and nowhere else, or is handed in. In an Android SDK the newest
  release is taken, by its `source.properties`, and a beta where there is no release. Without one the build is
  configured and SDL's own step fails with the reason, as for Apple's SDKs. The
  development steps `abi` and `sdks`, which take in what a host can build, say in
  a line that Android was left out, and fail on GitHub's x86_64 Linux, which has an
  NDK. `zig build android` links for Android alone, and fails without one.
- **The configuration depends on the API level**, since the C library gained
  functions with each. `since` has the level of each, and a test compares the
  newest with the header SDL keeps by hand for Android.
- **HIDAPI's Android half is C++.** Zig's libc++ is linked into the library, so
  that an app ships no `libc++_shared.so`.
- **Segments are aligned to 16 KB**, the largest memory page of a device. Zig's own
  linker does not know that option, so LLVM's links every program for Android, and
  `build/android/pages.zig` looks at each library the checks link.
- **translate-c** reads the NDK's headers for the ABI check. It searches the
  host's own headers last, whatever the target, and the NDK's `limits.h` asks for
  the next one: `build/android/last` holds an empty one to end the search.

Nothing built for it has been run yet.

**An SDL from elsewhere** goes through `add`, as headers with a library or as a
`Source` to compile. `platform` makes the package's own `Source`s from the same
`common` a port starts from, so there is one way to compile an SDL. A program
reads the version in the given headers as the build runs and writes the module
`sdl_target`, which all of zplatform's sources import. None of them therefore
compiles over an SDL older than the one the raw layer states. A newer one serves,
since SDL 3 keeps its ABI. The sources use none of `std.Thread` where std has no
threads, which is so on the consoles.

**Windows** gnu builds use the mingw headers Zig ships (D3D11, D3D12, DXGI,
XInput, WASAPI, HID, setupapi; `UPSTREAM.md` lists the ones they lack). MSVC
builds use the Windows SDK, so they build on a Windows host.

**musl** builds, for x86_64 and aarch64, with the same drivers and a few
`SDL_build_config.h` keys of its own (`docs/linux-config.md`). CI's release tier
compiles both targets in its cross job, and the nightly tier runs the whole
suite on each, Debug, on the Linux runners. Zig links a musl program
statically, and a static musl program cannot `dlopen`, so it runs only the
drivers that need no system library: offscreen and dummy video, dummy and
disk audio, the software renderer. No window system or audio server is
reachable from it, and HIDAPI and haptics do not start, since SDL loads libudev
or libusb for them; a musl build is for headless programs and tests.

## 3. Module layout

There is one module, `zplatform`. The layout:

```
build.zig  build.zig.zon  README.md  CHANGELOG.md  LICENSE  UPSTREAM.md  BINDING.md  glint.json
docs/       design.md (this), frame.md, threading.md, coverage.md, testing.md,
            linux-config.md (written by `bay dev linux-config`)
build/      sdl.zig (SDL's sources and configuration per OS), linux.zig and
            linux/ (SDL's configuration on Linux, the system headers and
            their generators, and the tests of both, section 2),
            android.zig and android/ (Android's sources and configuration, and
            what finds the NDK), ios.zig and ios/ (an iOS program's memory
            pages), abi.zig (the ABI check's build), target.zig (whether a
            build is for the GDK), headers.zig (whether an SDL from
            elsewhere is new enough)
third_party/  other projects' files that SDL's Linux build reads (section 2)
src/
  zplatform.zig   the root: re-exports each subsystem namespace, and not the
                  binding's machinery (thread_class, callback, mirror, ownership)
  c.zig  c/       the raw layer: one file per SDL header (c/video.zig, c/gpu.zig ...)
  error.zig       Error, lastError
  memory.zig      the allocator seam (section 9)
  callback.zig    comptime thunk builders (section 7)
  mirror.zig      pointer casts between an API handle or mirror and its Raw
  ownership.zig   Owned, OwnedString, the lists of strings, and the slices
                  and counts SDL hands out
  property_group.zig  the group an options struct is written into
  windows_pipe.zig windows_pipe/  reads of a Windows pipe that keep SDL's
                  read-ahead, for iostream and process; handle.zig: the two
                  questions they ask Windows of a handle
  span.zig        a timeout or a duration as SDL's number (section 14)
  target.zig      whether the build is for Android, iOS or the GDK (section 14),
                  and whether std has threads there
  format.zig      Zig formatting for SDL's printf-style functions (section 4)
  text.zig        UTF-8, case, fixed buffers, and numbers in text
  random.zig math.zig  SDL's random numbers, and the math std has no equal for
  init.zig hints.zig properties.zig log.zig version.zig assert.zig guid.zig platform.zig
  video.zig video/    Window, Display, GL and EGL glue
  message_box.zig
  events.zig events/  the queue, Event and its payloads, event types; record.zig:
                  the watches added, by the numbers SDL is given for them
  keyboard.zig keyboard/  mouse.zig touch.zig pen.zig
  joystick.zig gamepad.zig  joysticks, virtual joysticks and gamepads
  haptic.zig sensor.zig hid.zig  force feedback, device sensors, HIDAPI
  usb.zig         USB vendor and product IDs, which joystick and hid share
  audio.zig camera.zig  audio devices and streams, cameras
  iostream.zig asyncio.zig  I/O streams, asynchronous file I/O
  filesystem.zig storage.zig  paths, storages
  dialog.zig dialog/  file dialogs; options.zig: what each is asked;
                  parent.zig: the open dialogs' parent windows, for dialog
                  and Window
  directory_walk.zig  the enumeration adapter filesystem and storage share
  gpu.zig gpu/ vulkan.zig metal.zig  the GPU API, Vulkan and Metal surfaces
  process.zig process/ loadso.zig  child processes, shared libraries
  thread.zig thread/  threads; class.zig (thread_class in the code): the
                  main-thread assertion and the owner of a thread-bound object
  mutex.zig atomic.zig  locks, spinlocks and barriers
  main_thread.zig     whether SDL has recorded its main thread
  environment.zig iconv.zig sort.zig  variables, text encodings, SDL's sort
  system.zig cpu_info.zig power.zig locale.zig misc.zig  sandbox and native
                  hooks, processor, battery, languages, opening a URL
  system/         android.zig, ios.zig, gdk.zig: what one of them alone has
  tray.zig tray/  trays, menus and entries; record.zig: what tray knows of
                  each one it made (section 14)
  render.zig render/  Renderer and Texture, the GPU render state, buffer bounds
  surface.zig pixels.zig rect.zig blend_mode.zig
  surface/        unlocked.zig: the copy SDL reads in place of an RLE surface,
                  for mouse and Window
  clipboard.zig clipboard/  the clipboard; offer.zig: the offers SDL holds
  timer.zig time.zig
  app.zig app/    SDL's main callbacks and platform entry (section 7), the
                  app's metadata, calls run on the main thread
  tests.zig       the test entry
  testing/        package-wide suites and support: the ABI check, the headless
                  setup, the allocation check, the death tests
tools/          harvest.zig: the header harvester behind section 1 and the ledger;
                linux-headers/: a build of its own, which copies third_party/
                from upstream and compares it
ci/             preflight.json, workflow.json, layers.zig, ledger.zon, coverage.zig,
                platform.zig, c_enums.zig, std_names_test.zig, test_setup.zig,
                consumer.zig, abi_drift.zig, msvc_runtime.zig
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
  `SDL_Time`, nanoseconds since the Unix epoch on the real clock, and
  a haptic effect's length is a `timer.Milliseconds`. The unit and the clock
  are in the type; the bits are SDL's. A span a caller passes to a function
  is a `std.Io.Duration`, which the wrapper turns into SDL's number.
- Each of those is layout-identical to SDL's type. The ABI check (section 11)
  proves it, from declarations each type carries (BINDING.md, "API
  mirrors").

## 4. Errors

SDL reports failure as `false`, `NULL`, `0` or `-1`, depending on the
function, and leaves a message in a thread-local string (`SDL_GetError`).

- Every fallible wrapper returns `Error!T`, where `Error` is
  `error{SdlFailed}`, defined once in `error.zig`. SDL has no error codes,
  only strings, so that one error carries all of SDL's own failures, and the
  refusal of an argument SDL would mishandle where a caller has nothing to
  tell apart: the wrapper then sets SDL's message itself. A
  wrapper that returns any other error says so in its own signature
  (`(Error || err.TooLong)!T`, `PushError`, `DeviceError`), so a `switch` on
  what it returns has no prong that cannot happen. The compiler refuses an
  error the signature lacks, in the code it compiles for a target; `ci/coverage.zig` refuses a `TooLong` or
  `NotSupported` the body cannot return. The wrapper adds named errors only
  for refusals it detects itself: `error.TooLong` when a slice
  length does not fit SDL's `int` or an array of its own it does not check,
  `error.NotSupported` where the wrapper
  can tell before calling, and a refusal of a state SDL would mishandle
  that the caller can put right and retry: `error.GamepadsOpen` from
  `gamepad.reloadMappings`, `error.AlreadyBound` from the audio binds,
  `error.SamePath` from the file copies, `error.InvalidUtf8` from the texts
  given to the tray, the clipboard, a window, a message box or a dialog (a
  GPU label, whose call returns nothing, is replaced),
  `error.MainNotReady` from the calls that start a thread (section 14).
- The message is read with `zplatform.lastError()`, which returns a slice of
  SDL's thread-local buffer. It is to be read right after the call that set
  it. `lastError` says so, and a wrapper makes no other SDL call between the
  failing call and its return, but where that leaves the message as it was
  (section 14) or its doc comment says that it may not
  (`environment.unsetenvUnsafe`).
- A function whose SDL return value means "nothing" rather than failure (an
  empty list, ID 0, "no window has focus") returns an optional or an empty
  slice, never an error. That is decided per function, from SDL's `\returns`
  text and its source.
- **The recoverable states have types, never `SdlFailed`.** An engine must
  be able to tell these apart without parsing strings:
  - no swapchain texture is free this frame: an optional texture;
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
    from what it kept (power, connection state, name) still answer; a
    gamepad's name is then its joystick's, since the mapping's may be freed
    (UPSTREAM.md).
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
  Each one is listed in this section. Video reports its states only as
  events; its own calls return `SdlFailed` after the fact. Each event above
  has its own variant in `events.Event.Kind`, and `Event.recoverable()` maps
  it to `error.Recoverable`, null for every other event, so a loop can test
  for the whole class at once.

  SDL's GPU API has no such signal: a lost Vulkan or D3D12 device reaches
  the caller only as text in SDL's error string (`VK_ERROR_DEVICE_LOST`,
  `DXGI_ERROR_DEVICE_REMOVED`), and a lost Metal one not at all. zplatform
  does not parse strings, so GPU device loss is `error.SdlFailed` where a
  call fails, until SDL reports it distinctly (UPSTREAM.md).
- A lossy narrowing (Zig's `usize` to SDL's `int`) goes through
  `aegis.int.cast` and fails by name. It never truncates.
- **Formatted text never reaches C's printf.** `error.setError` and the log
  functions take a Zig format string; `format.bounded` formats it into a
  buffer on the caller's stack (1,024 bytes for both), and the wrapper
  passes the result to SDL as one `%s`. Longer text is cut after the last
  whole UTF-8 sequence that fits with `...` after it, and ends with `...`;
  it is never an error, since the caller cannot act on it. A log message
  below its category's priority is dropped before it is formatted. SDL's
  `va_list` functions are `SUPERSEDED` by this, but for `SDL_vasprintf`, whose
  job std does (`STD`).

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
  otherwise. The wrapper's doc comment names the few exceptions and how long
  the string must live.
- **Buffers in.** `SDL_CreateSurfaceFrom`, `SDL_IOFromConstMem` and
  `SDL_PutAudioStreamDataNoCopy` borrow the caller's bytes. Each of those
  wrappers says so in its name or its first doc line.
- **Must-use results.** A GPU command buffer is either submitted or
  cancelled, and a mapped transfer buffer is unmapped. Neither is
  tracked: `gpu.CommandBuffer` and the passes are plain values, copied
  freely, and `Device.mapTransferBuffer` returns a slice (section 10,
  "Pass misuse", says why). Nor does SDL's debug mode report either.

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
first thread to call `SDL_Init` or `SDL_SetMainReady` or to have SDL start
a thread. Before any of these, SDL answers yes on every thread, so the check
cannot fire then.
On macOS that must be the process's real main thread, which AppKit requires
and SDL checks.

The GPU rules are the strictest: a command buffer may be used and submitted
only on the thread that acquired it (`SDL_gpu.h:538-539`; Vulkan keeps a
command pool per thread, `SDL_gpu_vulkan.c:9549-9608`). `gpu.CommandBuffer`
and its three pass types carry that thread's ID in safe builds
(`thread_class.Owner`, zero-sized in ReleaseFast and ReleaseSmall) and
check it in every method, so recording from the wrong thread panics with
both IDs instead of corrupting a Vulkan pool. The swapchain calls and the
window claims are main-thread work, since they reach the window.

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
threads, the asynchronous I/O workers and the dialog threads. SDL has them
by design, and the README says so.

## 7. Callbacks

SDL takes 43 callback types, each a function pointer plus `void *userdata`.
How long the callback lives decides its shape in Zig:

- **A callback used only during one call** (`SDL_qsort_r`'s compare,
  `SDL_EnumerateDirectory`) takes a `context: anytype`. The wrapper builds a
  `callconv(.c)` thunk at comptime that calls the context's method (`compare`,
  `entry`), typed and inlined. Host code writes no `callconv(.c)` and no
  `*anyopaque` casts.
- **A stored callback** (event watches and filters, hint observers, timers,
  audio stream callbacks, the log output function, the assertion handler,
  window hit-testing, tray entries, property cleanup, `SDL_RunOnMainThread`)
  takes a pointer to a context type. Registration returns a token that holds
  the `(thunk, userdata)` pair SDL needs for removal, so the removal call
  cannot name a different pair. An event watch's userdata is a number of its own
  and not the context, since SDL would take one watch of a context for another
  (UPSTREAM.md). Some shapes differ:
  - **One slot SDL replaces** (the log output function, the assertion
    handler): the token also holds the pair it replaced, and `remove` puts
    that back. Tokens nest, and removing one that is not the latest stops
    the program in every build, since SDL would otherwise keep calling a
    dead context. SDL empties the event filter's slot itself when events
    stop; `remove` then finds it empty and puts nothing back.
  - **One slot SDL replaces, with no getter** (a window's hit test, its
    animation callback on iOS, the EGL attribute callbacks): SDL cannot
    say what it held, so the token cannot put it back. `remove` clears the
    slot (SDL's set call with NULL), so these are set and removed one at a
    time; the doc comment says so. Where SDL drops the slot itself
    (`gl.resetAttributes`, the end of video), `remove` is still the call
    that ends the count below, and clearing an empty slot is harmless. A
    native message or event hook is such a slot too, but `system` keeps the
    pair it set there, so these nest (section 14).
  - **A slot that ends with its object** (a tray entry's callback): setting
    another replaces it, and there is no token (section 14).
  - **A call SDL makes once and then forgets** (property cleanup,
    `app.queueOnMainThread`, a file dialog's answer, that of a permission
    request on Android): SDL has no removal call, so there is no token, and
    the doc comment says how long the context must live.
    `app.runOnMainThread`, which waits, is a one-call callback.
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
  handler is `fire(self, id: timer.Id, interval: std.Io.Duration) ?std.Io.Duration`,
  not `(u32, u64) u64`.
- **The context comes last,** after what it is registered on and any options
  (`timer.add(interval, context)`, `dialog.showOpenFile(options, context)`,
  `clipboard.setData(mime_types, context)`), so that a long list of options
  does not separate it from the call's end.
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
  a time, which `run` asserts: from the call until `quit` has returned, since
  SDL may return from the call long before.
- SDL calls `event` for six lifecycle events (`terminating`, `low_memory`, and
  the four of background and foreground) at once, on the thread that sent
  them, after it has given it what was queued. `run`'s doc says what an app
  must do about it. The stashed error is written under an atomic, since
  `event` and `iterate` can then fail at the same time.
- An error from any callback becomes `SDL_APP_FAILURE`. The error itself is
  stashed and returned from `run` once SDL has called `quit`, so the caller
  sees `try zplatform.app.run(...)` fail with the real error.
- The ordinary loop (`init`, then `events.drain` in the caller's own loop) is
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
  `error.MainNotReady` rather than SDL's generic failure. `zplatform.InitError`
  holds `MainNotReady` on every target, so code that handles it compiles
  everywhere; from `init` it never happens on desktop. `thread.create`,
  timers, asynchronous I/O queues, `hid.init` and file dialogs return it on
  every target until SDL has a main thread (section 14). `app.setMainReady` is
  `SDL_SetMainReady` for a program that enters some other way, or that uses
  those without `init`.

## 8. Frame-time behaviour

A game engine's bar: no allocations and no hidden locks on per-frame paths.
zplatform cannot remove SDL's locks, but it can add none of its own (an event
watch alone has one, held while its context is looked up), use the path with the
fewest locks, and measure the rest and write it down.

**The binding's own cost is zero.** A wrapper is one extern call:

- Arguments are SDL's own structs, with no conversion.
- Slices pass as pointer and length, with no copies.
- Flags and enums are layout-identical.
- Errors are a compare on the return value.
- In ReleaseFast nothing else is left on a frame's path: the thread checks
  are compiled out and no wrapper there allocates.

`bench/dynapi.zig` measures it for the clock: `timer.getTicks` against
its raw call, in the same runs, takes the same time (`docs/frame.md`).

**The per-frame paths, and what is known of each:**

- **Events.** `SDL_PollEvent` takes the event-queue mutex once per call, and
  pumps the platform's queue on the first call each frame. zplatform's
  `events.drain(buffer)` calls `SDL_PumpEvents` once and
  `SDL_PeepEvents(GETEVENT)` once, so one lock fetches up to `buffer.len`
  events into the caller's buffer, at 128 bytes each. Its `next` hands them
  out in place. Where the batch filled the buffer, `drain` counts what is
  still queued before any handler runs, and `next` takes that many and no
  more, a buffer at a time: a frame's events are all taken whatever the
  buffer's size, and an event a handler pushes waits for the next `drain`, so
  a handler cannot keep the loop going. It never pumps twice, because a pump
  frees the text of the events already handed out. `events.poll` stays for a
  caller that wants one event. Measured, a `poll` loop takes the queue lock
  N + 2 times for N events and a pump with one batch once, plus SDL's
  main-thread callbacks lock once per pump; `docs/frame.md` has the counts
  and times.
  The queue's entries come from a free list that
  SDL keeps after warm-up. **Text events allocate:** SDL copies their text
  into per-thread temporary memory that is freed on the next poll. A
  steady-state test pins zero allocations for `poll` and `drain`
  on an empty queue and on one holding pushed user events, using the
  counting allocator from section 9.
  `gpu_test.zig` does the same for the GPU frame path (acquire a command
  buffer, record a pass, submit, unfenced and fenced, and a presenting
  frame on a hidden window) on Metal.
- **Keyboard and mouse state.** `SDL_GetKeyboardState` returns a pointer to
  SDL's own array, with no lock. `SDL_GetMouseState` returns floats, with no
  lock. Both pass through as-is.
- **GPU.** Recording a command (bind, draw, dispatch, copy) is one call into
  the backend, which writes into the command buffer with no lock.
  Acquiring a command buffer, a stage's first uniform push, the swapchain
  texture and submit each take SDL's locks: on Metal, measured, 1, 1, 4
  (the window's property lookup) and 3 to 6. `docs/frame.md` lists every
  lock and allocation on each backend's acquire, record, submit and
  present: Metal measured, Vulkan and Direct3D 12 read from source.
- **Audio.** A stream's put and get take the stream's mutex. A device's
  callback runs on SDL's audio thread with that mutex held. The doc comment
  of every callback that runs under a lock says which lock. Feeding a
  stream each frame (put, available, queued) allocates nothing once SDL's
  queue has held as much as it ever will, as long as a frame's put stays
  within the chunks the queue keeps; `docs/frame.md` has the numbers.
  Acquiring and releasing a camera frame allocate nothing on the caller's
  thread; SDL's camera thread allocates for each frame it captures.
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
  The GPU-backed renderers (Metal, Vulkan, D3D, GPU) are not measured; the
  GPU API's own frame is (docs/frame.md, "GPU").
- **The clock.** `timer.getTicks` and the performance counter take no
  lock and allocate nothing after SDL's first read of its clock, which
  registers a hint callback once. A test pins zero allocations.
- **Properties.** A read of a property's own type allocates nothing, which a
  test pins. It takes the group's lock once; a string's takes it three times,
  nested, since `getString` looks at the type first and leaves a number or
  float to `getNumber` and `getFloat` (UPSTREAM.md).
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

**Footprint per subsystem** is not measured. A benchmark for it comes after
0.1.0 (section 13): each subsystem initialised alone and then in combination,
with the resident and footprint memory on each OS, and which hint, if any,
reduces it.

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
  carries a 16-byte header.
- **Replaced functions are noticed.** `installed` and `reset` compare SDL's
  current four functions with the seam's, so other code's
  `SDL_SetMemoryFunctions` after `set` is not taken for the seam, and `reset`
  does not remove it.
- **SDL's allocator is a Zig allocator too.** `memory.allocator` is over
  `SDL_malloc`, and over `SDL_aligned_alloc` for more than the 8 bytes'
  alignment `SDL_malloc` promises on every target. `set` refuses it, since
  each would call the other.
- **SDL allocates on its own threads**, so the allocator must be
  thread-safe. The doc says so, and `set` refuses the one unsafe allocator
  it can recognise, `std.heap.FixedBufferAllocator.allocator()`, with
  `error.NotThreadSafe`.
- **Not covered:** static storage, and whatever the OS allocates for SDL
  (AppKit, D3D, the X server). The footprint numbers in section 8 include
  them; the allocator does not see them.
- **`reset`** restores SDL's original functions. It refuses while SDL still
  holds allocations.

## 10. GPU API shape

SDL's GPU API is 97 functions in `SDL_gpu.h`, plus the Vulkan (7) and Metal
(3) glue. It is the closest thing to a zero-cost wrapper in the package,
because SDL designed it as handles and plain-data create-info structs.

- **The device.** `gpu.createDevice(options)` takes every creation property
  SDL has as a field of `gpu.DeviceOptions`, so there is one way to make a
  device and no property group to fill by hand. `shader_formats` has no
  default, since SDL makes no device without one. `debug_mode` is always
  passed on, off unless asked: SDL's default through properties is on.
  `gpu.supports(options)` asks the same question without making a device.
- **Handles.** Each handle is an opaque pointer type: `*gpu.Device`,
  `*gpu.Buffer`, `*gpu.TransferBuffer`, `*gpu.Texture`, `*gpu.Sampler`,
  `*gpu.Shader`, `*gpu.GraphicsPipeline`, `*gpu.ComputePipeline`,
  `*gpu.Fence`. The resource handles are released through their device:
  `device.release(buffer)`, one generic over the handle types, dispatching
  at comptime to `SDL_ReleaseGPUBuffer` and the rest.
- **Create-info structs** are extern mirrors of SDL's, with Zig defaults
  on every field that has a neutral value, so
  `.{ .usage = .{ .vertex = true }, .size = n }` is a complete buffer
  description; handles in them are the typed handles, lists are
  `?[*]const` of the mirrored element with a `u32` count, and an `init`
  builds the list-carrying ones (`VertexInputState`,
  `GraphicsPipelineTargetInfo`) from slices, failing with `TooLong` past
  the slots SDL has for them. Counts written by hand are asserted at the
  create call, in every build, since SDL checks them only in debug mode. Their `props` field takes a property set. They, and
  every struct parameter (viewport, scissor, blit, transfer locations),
  are passed by pointer straight to SDL: a by-value API would copy each
  into a temporary to take its address. That departs from BINDING.md's
  by-value rule for small value types, for the zero-overhead bar.
- **Recording.** A command buffer is `gpu.CommandBuffer`, a struct holding
  the handle and, in safe builds only, the acquiring thread. Its methods
  hand out the three pass types, which carry the same two fields:

  ```zig
  const cmd = try device.acquireCommandBuffer();
  const pass = try cmd.beginRenderPass(&.{color_target}, null);
  pass.bindGraphicsPipeline(pipeline);
  pass.bindVertexBuffers(0, &.{.{ .buffer = vb, .offset = 0 }});
  pass.drawPrimitives(3, 1, 0, 0);
  pass.end();
  try cmd.submit();
  ```

  `beginRenderPass` takes a slice of `ColorTargetInfo`, and
  `bindVertexBuffers` a slice of `BufferBinding`. Each passes through as
  pointer and count, never copied. Every method is `inline`, and in
  ReleaseFast each compiles to the one call into SDL (`docs/frame.md`,
  "What the wrappers compile to").
- **Slots.** SDL checks a bind's `first_slot + count` against its slot limits
  in `Uint32`, so a wrapped sum passes and the backend writes past its arrays
  (UPSTREAM.md). Each bind asserts
  `first_slot <= limit and len <= limit - first_slot` in every build; a
  uniform push asserts its length is at most SDL's 32,768-byte uniform buffer,
  which SDL copies without a check. Both are aegis invariants with death
  tests; they fold away when the slot and length are known at compile time (a
  literal slice, a pointer to a value), and cost two compares and a branch
  otherwise. The limits are public constants
  (`gpu.vertex_buffer_slots` and the rest, `SDL_sysgpu.h:29-40`).
- **Pass misuse.** SDL forbids recording outside a pass, and having two
  passes open at once. zplatform does not track it: the passes are plain
  values a caller copies and stores, so tracking needs state shared
  through a pointer, which costs on every call in safe builds and changes
  the types between modes. SDL's debug mode (`DeviceOptions.debug_mode`)
  checks pass order, bindings and pipeline limits, and is the tool for it.
- **Uniforms.** `pushVertexUniformData(slot, data: anytype)` takes a
  pointer to one value or a slice and passes its bytes, with no copy on the
  Zig side; a value larger than 32,768 bytes does not compile.
- **The swapchain.** `acquireSwapchainTexture` and
  `waitAndAcquireSwapchainTexture` return an optional texture with its
  size: null when SDL has none for the frame (too many frames in flight, or
  on Vulkan a hidden window), which is not an error. Metal and Direct3D 12
  give a minimised window a texture too. They are main-thread calls. A
  command buffer that acquired a texture is submitted, never cancelled, and
  nothing checks it: tracking needs state shared through a pointer, as for
  passes. `CommandBuffer.cancel`'s doc shows the frame.
- **Transfer buffers.** `mapTransferBuffer(T, buffer, len, cycle)` returns
  `[]T` of the length the caller gives: SDL has no size query, so the
  caller states it. The alignment of `T` is checked in safe builds.
  `unmapTransferBuffer` ends it; the slice is not usable after.
- **Device loss.** SDL reports a lost device only as text, and not on every
  backend: submit, `waitForFences`, `waitForIdle` and the swapchain acquire
  fail with `error.SdlFailed` on Vulkan, a submit on Direct3D 12, and
  nothing on Metal (section 4).
- **Which Macs.** SDL's Metal backend takes GPUs of Apple's Mac2 family
  (`MTLGPUFamilyMac2`), which every Apple silicon Mac's is. On an Intel Mac
  with an older one `createDevice` fails with `error.SdlFailed`, though
  `gpu.supports` is true. SDL has an option for the family before,
  `gpu.DeviceOptions.metal_allow_macfamily1`, for a program that writes no
  sRGB texture. zplatform passes it on and has
  not been tested on such a GPU.
- **Shaders** come in whatever bytecode each backend takes (SPIR-V, DXIL,
  MSL, Metal library). `device.getShaderFormats()` reports which, as a
  packed struct. Cross-compilation is not SDL's job, and it is not
  zplatform's; shader compilers such as Slang emit all of them.
- **Releasing.** `device.release(handle)` and `device.setName(handle,
  name)` are generic over the handle types and dispatch at comptime to
  SDL's function for each, so there is one verb per action, not eight. A
  fence alone has a rule of its own, stated first in `release`'s doc: only
  once it is signalled. A check would cost a call per release and stop the
  program that cleans up after a lost device, whose fences never signal.
- **Other renderers:** a program with its own renderer uses zplatform for
  the window and its native handle and never touches the GPU API. The GPU
  API is bound completely for every caller whose path to the GPU goes
  through SDL.

**GPU tests.** GPU tests need a device:

- Apple silicon runners have a Metal device SDL takes. The Intel Mac's
  virtual GPU is older than SDL takes ("Which Macs", above), so there the
  device tests skip, saying so. SDL's Metal backend needs a video driver that
  makes Metal views, which `offscreen` does not, so the GPU tests start the
  cocoa driver as a background app and open only hidden windows.
- Linux: no hosted runner image installs a Vulkan driver. The `gpu-vulkan`
  step brings SwiftShader, a software one, and runs the GPU and Vulkan tests
  on it, where none may skip (docs/testing.md). They pass there. It is a
  step of its own, for its archive is over 100 MB. In the plain test run the
  Vulkan device test skips where there is no driver, saying so.
- Windows runners have no GPU, so DXGI lists only the "Microsoft Basic
  Render Driver" (WARP). D3D12 must run on it there: a test that only runs
  on a developer's machine is no test. SDL takes adapter 0 through
  `EnumAdapterByGpuPreference` with no `DXGI_ADAPTER_FLAG_SOFTWARE` check
  and a feature-level floor of 11_0 (`SDL_gpu_d3d12.c`, `PrepareDriver` and
  `CreateDevice`), so on a GPU-less runner it picks WARP; the release tier's
  `gpu-warp` job proves it (§11).

The GPU tests draw, compute, copy and blit offscreen, read the result back
and compare it. A missing device skips the test by name and never passes
silently.

## 11. Proof

**The ABI check.** A test-only module translates `SDL3/SDL.h` with
`addTranslateC`, and a comptime walk over `zplatform.c`, compiled and never
linked, compares every declaration by name:

- every function's parameter count, variadic-ness, and parameter and return
  types by size, alignment and scalar identity (signedness, int or float);
- every struct field paired by name with its offset;
- every enumerator's value;
- every `#define` constant the raw layer re-declares, including all 267 hint
  names and 290 property names, compared string for string.

A declaration the walk cannot classify is a compile error. `ci/abi_drift.zig`
proves the walk refuses what it promises to. In a scratch copy of the sources
it makes one edit of one raw file at a time (a field's type changed in
signedness alone, a field dropped, a constant's value, a parameter's type, a
return type, a function dropped, an enumerator's value, a `va_list` declared
as C's own `[*c]u8`, a macro's body off by one), compiles the declarations and
runs the macros for each, and counts a mutation refused only when the check
fails with a line that names the declaration. The unmutated check must pass
first, or no refusal would prove anything. It builds the check once per
mutation, so it is a step of its own (`zig build abi-drift`), run by the
nightly tier. What translate-c's `[*c]` leaves open (a pointer's pointee type
is compared only by size) is covered by a C smoke test that drives the same
scenarios through SDL's header.

What the header declares on Android, iOS or the GDK alone is compared too,
though no desktop target shows it: a small root, `abi_platform.zig`,
over the header translated with each one's define set on a target Zig has C
headers for. Beside it, `platform_calls.zig` compiles every wrapper of those
functions for the platform's own target. Both are analysed and not linked, so
neither needs an SDK, and any host builds them. Where the host has Apple's SDK,
the check for the two iOS targets compares iOS's with the header as iOS itself
reads it.

**Coverage.** `tools/` harvests the 1,269 functions from `SDL_dynapi.sym`.
`ci/coverage.zig` fails unless each one is accounted for:

- **wrapped**: a Zig API function calls it. The ledger says `.wrapped`,
  and the check refuses the verdict unless `c.<header>.SDL_X` appears in an
  API source: `src/**/*.zig` but `src/c/`, `src/c.zig`, `src/testing/`,
  `src/tests.zig` and the `*_test.zig` files. An entry whose function only
  Android, iOS or the GDK has says so in `.platform`, which the check proves
  from SDL's own header and sources (docs/coverage.md).
- **raw**: declared in `zplatform.c` but deliberately not wrapped, with a
  verdict from a closed list:
  - `STD`: Zig's std, or a builtin, does the same job (`SDL_strlen`,
    `SDL_sinf`, `SDL_memcmp`). This covers most of stdinc's 166.
  - `SUPERSEDED`: another wrapped function does the same thing strictly
    better (`SDL_SavePNG`, which can report success for a cut file, by
    `Surface.savePng`).
- **exempt**: not declared at all, with its reason. There is one:
  `JNI_OnLoad`, Android's loader hook, which SDL exports and no header
  declares. The `va_list` functions are declared (BINDING.md says how) and
  are `SUPERSEDED` by the formatting Zig does itself, but for
  `SDL_vasprintf`, which is `STD`.

Every `STD` and `SUPERSEDED` verdict names its replacement in a structured
`.by` field beside its prose `.text`, and the coverage check reads it:

- `STD`: `.by` is a dotted path that starts `std.` (`std.fmt.bytesToHex`),
  or one of Zig's builtins, as `@memmove` is for `SDL_memmove`. The check
  reads its form, and `ci/std_names_test.zig` has the compiler look each path
  up in std.
- `SUPERSEDED`: `.by` is `zplatform.` and a path that must resolve in the
  API sources, read lexically as a reader would: from `src/zplatform.zig`,
  through `@import("x.zig")`, aliases (`pub const Error = @"error".Error;`)
  and container declarations, to a `pub` declaration or field. A name that
  no longer exists, or that is not `pub`, fails the check; so does a path
  through anything the check cannot follow (a function's result), rather
  than pass on a guess.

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

The memory seam can be installed only while SDL holds no blocks, which is once
per process, so the test binary installs it at start over a thread-safe
allocator, and the allocation tests read its counts. It counts and does not
fail: a fault-injecting schedule, under which an allocation failure inside SDL
must reach the wrapper as `error.SdlFailed` and never as a crash, is not built
yet. The SDL parsers a caller can feed untrusted bytes, BMP
(`SDL_LoadBMP_IO`), PNG (`SDL_LoadPNG_IO`), WAV (`SDL_LoadWAV_IO`) and gamepad
mapping strings, have no fuzz target in 0.1.0. `docs/testing.md` says how the
tests run.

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
`src/testing/gpu_warp.zig`, over the Zig GPU API, and a step of its own,
`zig build gpu-warp`: run on a Windows host, compiled for any other target. It
forces the `direct3d12` driver (debug mode off, DXIL), prints the driver and
the adapter SDL reports, clears a 4x4 `R8G8B8A8_UNORM` colour target in a
render pass (load op clear, no shaders), downloads it in a copy pass, waits on
the submission's fence and checks all 16 pixels against the clear colour, each
channel a different multiple of 1/255. SDL's GPU log is printed at verbose, so
a refusal's reasons (`D3D12_PrepareDriver` logs them as warnings: the DLLs,
adapter 0, feature level 11_0, resource binding tier 2, shader model 6.0)
reach the log. It exits 2 when SDL refuses the driver, 1 on any other failure
with `SDL_GetError`, and 0 when every pixel is right. The release tier runs it
on `windows-latest`, which has no GPU, so the adapter there is WARP; a release
job also runs nightly. It passes there. It draws nothing: shaders on Direct3D
12 are unproven.

**CI** is preflight's generated caller, in three tiers:

- landing: the source checks (coverage, test setup and the consumer check
  among them), the README's snippets, and the Debug suite on native Linux,
  macOS and Windows. Compiling is nearly all of a suite's time, so the hosts
  share what does not depend on them (docs/testing.md): each target's ABI is
  checked on one host, and the tests are analysed for the msvc ABI on Linux;
- release: the ReleaseSafe suite on every host, with the C smoke test over a
  sanitized SDL and on macOS the other macOS architecture (in Debug on an
  Intel Mac), and ReleaseFast on Linux, the hardened run, and the cross job,
  which compiles every target of
  `ci/workflow.json`: Linux x86_64 and aarch64 with glibc and with musl, and
  Windows x86_64 and aarch64 (gnu), linked against the Windows SDK on the
  Windows runner; the D3D12-on-WARP proof (`gpu-warp`) on `windows-latest`;
  and the Vulkan proof (`gpu-vulkan`) on Linux and Windows;
- nightly: the ARM runners' suites, the Debug suite of each musl target on
  its Linux runner, ReleaseFast on an Apple silicon Mac (the package's tests
  and death tests), ThreadSanitizer, the Vulkan proof, and the ABI-drift
  mutations.

`x86_64-windows-msvc` needs a Windows host with the Windows SDK. A landing job
of its own runs the Debug suite for it (docs/testing.md). The caps are
preflight's.

## 12. The tools zplatform uses

| Tool | Use |
|---|---|
| bay | pins, development, release |
| preflight | the gate and the generated CI |
| glint | lint, with the aegis pack gated |
| gantry | `ci/layers.zig`: raw layer < API < root |
| aegis | `int.cast` at every `usize`→`int` narrowing; `units` for SDL's clock, wall time and timer intervals; `assert.invariant` for the contracts that hold in every build |
| shakedown | the benchmark harness (`bench/`); failing allocators and fuzz targets, once built (section 11) |
| retrofit | only if SDL ever needs a patch |

Not used: airlock, since zplatform publishes no files (the files the API saves
are written by SDL's I/O), and reactor, since SDL has its own threads (section
6).

## 13. Order of work

The order SDL was bound in, which numbers the groups of section 1.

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
1. **The first set** (481 functions): core, video, events and input, time, and
   2D (render, surface, pixels, rect, clipboard). IME composing text lands
   here: `SDL_StartTextInputWithProperties` and `SDL_EVENT_TEXT_EDITING`
   with candidates.
2. **Devices** (199): gamepad, joystick, haptic, sensor, HIDAPI, on virtual
   joysticks.
3. **Audio and camera** (73).
4. **GPU** (107), with offscreen draws read back, and `docs/frame.md`'s GPU
   section.
5. **Files and processes** (103).
6. **Threads, system, stdinc** (306).

All six are in the first release, 0.1.0. The footprint benchmark, the fuzz
targets and a review of the ledger for 1.0 follow it.

## 14. Decisions

- SDL is a hash-pinned `build.zig.zon` dependency, with retrofit for any
  patch, and no copy in the repo.
- SDL's dynamic API stays on, on desktop. Its cost is measured and stated.
- Configured headers are generated per target in `build/linux.zig`, with no
  Python, no meson and no checked-in output.
- D3D12 is proven on a hosted Windows runner through WARP before it counts
  as tested.
- Recoverable states are types or events. What one platform alone has is
  proven to be so. The zero-allocation proof extends to the GPU frame path.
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
  pixels past its buffer, and refuses a planar texture where the
  renderer's buffer does not hold all its planes, which depends only on the
  renderer's name, the format and the size
  (`bounds.holdsPlanarLock`), and an `mjpg` one always, which has no pixels
  to hand out; `updateYuv` and `updateNv` call nothing for an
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
- **The GPU render state uses the GPU API's types** (`*gpu.Shader`,
  `gpu.TextureSamplerBinding`, `*gpu.Texture`, `*gpu.Buffer`), and a
  renderer's device goes in and comes out as `*gpu.Device`
  (`render.GpuRendererOptions`, `Renderer.getGpuDevice`).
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
  of `joystick.Id` (`id.getName()`), but `gamepad.getNameForId(id)`
  and the rest of `SDL_Get*ForID` in `SDL_gamepad.h` take the ID as their
  argument: a `joystick.Id` method returning a `*Gamepad` would make
  `joystick.zig` and `gamepad.zig` import each other, which preflight
  refuses, and SDL names the gamepad's set separately anyway. `Gamepad`
  names `Joystick` (`getJoystick`), never the reverse.
- **`error.Disconnected` is told by asking SDL, after the failure.** A call on
  a device handle that fails asks `SDL_JoystickConnected` (or
  `SDL_GamepadConnected`) and, when that says no, the handle's ID, which SDL
  keeps after the device goes and gives as 0 for a handle it does not know.
  Disconnected is gone with a known ID; everything else is `SdlFailed`. A
  wrapper that calls SDL between a failure and its return may not change the
  message (section 4), and this does not: for a handle SDL knows neither
  question sets a message, and for one it does not they set the
  invalid-parameter message the failed call set already (a test reads it
  back). Only the calls SDL fails for a gone device map; a read SDL answers at
  rest (an axis, a button) has no failure to map.
- **An index is a `usize`, so a negative one cannot be written.** SDL's
  per-index joystick reads (`SDL_GetJoystickAxis`, `AxisInitialState`,
  `Hat`, `Ball`, `Button`) check only the upper bound and read before their
  array with a negative one (`SDL_joystick.c:1759`, `:1782`, `:1808`,
  `:1831`, `:1861`; UPSTREAM.md). An index past `int` is passed as the
  largest `int`, which SDL refuses as it refuses any index past the end.
  `setPlayerIndex` is apart: SDL grows a table to the index it is given, so
  there it is `error.TooLong`.
- **A creation's options are one struct, and its property group is ours.**
  SDL's short creation functions make a property group and call their
  `WithProperties` twin, ignoring a property that could not be set
  (`SDL_video.c:2616`, `SDL_render.c:1281`, `:1680`, `SDL_gpu.c:695`). The
  wrapper makes the group itself, reports a failure to, and has no twin.
  Where SDL has properties the struct does not type (native windows, Vulkan
  objects to share), `props` takes them: the wrapper copies that group into
  its own, then writes each field that differs from SDL's default, so a field
  that is set wins and one left alone hides nothing. The caller's group is
  only read: SDL writes the vsync hint into the group it is given
  (`SDL_render.c:1092`), and a second creation from it would inherit that.
- **`createWindowAndRenderer` is written over the other two**, in SDL's order
  (`SDL_render.c:955-987`): the window hidden, the renderer, then the window
  shown unless it was asked for hidden. SDL's function takes no options for
  the renderer. When the renderer fails the window is destroyed, and
  `lastError` keeps the renderer's message.
- **No span becomes "for ever" by its number.** SDL's timed waits take
  milliseconds as an `int`, where a negative one has no limit, and its
  rumbles take 0 as "until the next call" (`SDL_joystick.c:2077`). So a wait
  takes a `std.Io.Timeout` and only `.none` waits without a limit: a deadline
  passed or a negative span is 0, a part of a millisecond rounds up, and a
  span longer than an `int` holds is held to it, which returns early, as a
  timeout. A rumble takes a `?std.Io.Duration`: null lasts, and zero or less
  stops it. A timer's or a delay's nanoseconds are held to 2^63 - 1, 292
  years, and not to SDL's `Uint64`: SDL adds the interval to its clock
  unchecked (`SDL_timer.c`), so its largest number would wrap and fire at
  once.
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
  `usb.ProductId` wrap SDL's `Uint16`, so the two cannot be swapped (glint's
  P008); `joystick` and `hid` re-export them. A 0 a joystick query reports for
  "unknown" is null there, and the same 0 is `any` in HIDAPI's filters. SDL
  spells the number `Uint16` in the joystick calls and `unsigned short` in
  HIDAPI's, two Zig types, so each ID declares the second in `raw_also` and
  the ABI check proves the two are one integer on every target it compiles
  for; a test of Zig's C type sizes covers the targets a host does not build.
  Two pairs of types for one idea made a caller convert between them for
  nothing.
- **`power.State` is one type for every battery.** It is SDL's
  `SDL_PowerState`, from `SDL_power.h`, so `power.zig` owns it, and
  `joystick.PowerState` is the same type under the name joysticks, gamepads
  and the battery event use. It is open (non-exhaustive), as every enum an
  event payload holds is: an event is memory a driver or the app filled, which
  may hold a value SDL does not name.
- **Event payloads hold the API's types where SDL's field is the type.**
  A hat event's `value` is `joystick.Hat`, a battery event's `state`
  `joystick.PowerState`, a gamepad sensor event's `sensor`
  `sensor.Type` (its `Sint32` is listed in `raw_also`). A gamepad
  axis or button event holds SDL's `Uint8`, not the enum, so the field
  stays a `u8` and `getAxis` and `getButton` read it as an optional
  `gamepad.Axis` or `gamepad.Button`, as `MouseButtonEvent.getButton`
  does.
- **`gamepad.reloadMappings` refuses an open gamepad with an error.**
  SDL's reload frees every mapping, including the one an open gamepad's
  `name` and `mapping` point at, and leaves the gamepad pointing at it
  when the reloaded database has no mapping for it (UPSTREAM.md). Reloading
  from a settings screen with pads open is an engine's ordinary call, so
  the refusal is `error.GamepadsOpen` (`gamepad.ReloadError`), whose
  remedy is close, reload, reopen; SDL is not called, and every handle
  stays as it was. Making the reload safe inside the wrapper was the
  other choice, and cannot keep handles honest: `SDL_OpenGamepad` on an
  open gamepad returns the same object and counts one more reference
  (`src/joystick/SDL_gamepad.c:3340-3345`), so no handle can be swapped
  under the caller; a mapping the app added does not survive the reload,
  since `SDL_QuitGamepadMappings` frees every mapping (`:4387-4393`) and
  `SDL_InitGamepadMappings` loads only SDL's database, the hint and the
  environment; and `PopMappingChangeTracking` repoints `gamepad->mapping`
  (`SDL_PrivateLoadButtonMapping`, `:2003-2005`) only in its remapped
  branch, when the joystick's mapping is found again (`:686-690`). With
  none found, it takes the removed branch (`:681-685`) and the pointers
  stay on freed memory, and a gamepad open but disconnected is not in the
  joystick list the tracker walks (`:603`, `:669-672`) at all. The wrapper
  counts the opens `open` made less the `Gamepad.close`s, each made under
  SDL's joystick lock with the call it counts, and `reloadMappings` holds
  that lock from its check through SDL's reload, so no open on another
  thread comes between them. A failed open counts nothing, and a close
  with nothing counted (a handle opened through the raw layer) leaves the
  count at 0. The count is the wrapper's, not SDL's, since SDL has no
  query for its open gamepads (a disconnected one is open but not
  listed): a gamepad opened through the raw layer is not counted, and one
  left open when gamepads stop counts until it is closed.
- **Names, paths and serials are SDL's per-thread copies.** SDL hands the
  device strings out through `SDL_GetPersistentString`: a copy per thread,
  kept until that thread ends or SDL quits. The wrappers return them as
  `[:0]const u8` and say so; the first read of a string on a thread
  allocates (docs/frame.md). The names `joystick.Id.getName` and
  `gamepad.getNameForId` read are the exception: SDL keeps one for all
  threads and frees it when it changes, so they are the caller's copies,
  made under the joystick lock (UPSTREAM.md). A keyboard's and a mouse's
  are SDL's own too, but on the main thread alone, and last until the device
  is removed.
- **An ID lives with what it names.** `sensor.Id` is in `sensor.zig` and
  `joystick.Id` in `joystick.zig`, since the ID's methods are the per-ID
  queries of its subsystem. `events` uses them and has no second name for
  them.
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
- **`audio.DeviceId` and `camera.Id` live with their subsystems** too. The
  default device constants are `audio.DeviceId.default_playback` and `default_recording`.
- **`audio.Device` is a value.** SDL names a logical device by its ID
  alone, with no pointer, so `audio.DeviceId.open` returns a struct
  holding the ID, and `Device.close` is SDL's verb. `Device.unpause` is
  `SDL_ResumeAudioDevice`, as `Haptic.unpause` is (`resume` is a
  keyword); a stream's `pauseDevice`, `resumeDevice` and `devicePaused`
  keep SDL's names, which have no keyword in them.
- **`audio.Format` is open.** SDL builds a format from bit fields
  (`SDL_DEFINE_AUDIO_FORMAT`), so a value may name a format its
  converters do not take. The native byte order's aliases (`SDL_AUDIO_S16`
  and the like) are declarations chosen by the target's byte order, as
  SDL's header chooses them; the `SDL_AUDIO_MASK_*` constants are the
  format's bit fields, which the methods read, and are listed in
  `raw_omitted`. `audio.Format.of(T)` maps a Zig sample type to its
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
- **A device stream is a type of its own.** SDL means
  `SDL_UnbindAudioStream` to ignore a stream from
  `SDL_OpenAudioDeviceStream`, and instead clears the stream's binding
  while its device keeps reading it; destroying it then leaves the device
  reading freed memory (UPSTREAM.md). `openDeviceStream` returns an
  `audio.DeviceStream`, and the binding functions take only `audio.Stream`
  (`Device.bindStream`, `bindStreams`, `unbindStreams`), so the misuse
  does not compile, at no cost at run time. Both types are one
  implementation, `StreamOf(kind)`, an opaque over `SDL_AudioStream`
  whose `unbind` is the method for `Stream` and a `@compileError` for
  `DeviceStream`, which Zig analyses only where a caller names it, so
  the error says why. Their locks and callback tokens are made the same
  way (`StreamLock` and `DeviceStreamLock`, `StreamCallback` and
  `DeviceStreamCallback`), and a device stream's callbacks receive it as
  a `*DeviceStream`. The build compiles each misuse once and passes only
  when it fails with its error (`src/testing/device_stream_misuse/`).
- **Binding a bound stream is `error.AlreadyBound`.** SDL's own check of a
  bound stream comes after an assertion that is wrong for a stream at
  either end of its device's list, and SDL does not check a stream listed
  twice at all, which it links to itself (UPSTREAM.md). Types cannot rule
  either out, since a `*Stream` is copied freely, so `Device.bindStream`
  and `bindStreams` read each stream's device first
  (`SDL_GetAudioStreamDevice`: the stream's lock, once) and compare the
  list against itself, and return `error.AlreadyBound` (`audio.BindError`)
  before calling SDL. Binding is not a per-frame call, so the cost is not
  in docs/frame.md.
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
  `Owned([]u8)`.
- **`Camera.acquireFrame` clears the message first.** SDL returns NULL
  both for no frame yet and for a failure, and sets a message only for
  the failure, so the wrapper clears it before the call and reads a NULL
  with a message as `SdlFailed`, as `Haptic.getEffectStatus` does. The
  frame is a `camera.Frame` value whose `release` gives it back; its
  surface is borrowed until then.
- **A camera's formats are one allocation.** `camera.Id.getSupportedFormats`
  returns `Owned([]const *const camera.Spec)`: SDL puts the
  pointer array and the specs in one block, which `deinit` frees.
- **The tests select the dummy camera driver.** `headless.setUp` sets
  `SDL_HINT_CAMERA_DRIVER` to `dummy`, as it does video and audio, so no
  test reaches the platform's camera, or its permission prompt.
- **A read's three ways to give nothing differ in type.** SDL returns 0 for
  the end, for a stream that is not ready and for a failure, and keeps
  which in a status a caller may forget. `IoStream.read` returns an empty
  slice only at the end, `error.NotReady` and `error.SdlFailed`. A part is
  returned as it is, and the next call gives the reason: SDL's streams keep
  their place, and an error that dropped bytes already read would lose
  them.
- **A file's mode is an enum.** SDL takes `fopen`'s string, whose bad
  combinations fail, on Windows without a message. `iostream.Mode` names
  the eight that mean something, all binary.
- **Three of SDL's four whole-file functions stay raw.** `SDL_SaveFile_IO`,
  `SDL_SaveFile` and `SDL_LoadFile` can report success for wrong or missing
  bytes (UPSTREAM.md), so they are raw, `superseded`. `saveFileIo` loops over
  `IoStream.write`, and `loadFileIo` wraps `SDL_LoadFile_IO` with the stream
  left open, to read its status. Neither closes the stream, as no function
  that takes one does: who opened it closes it, and sees a last write that
  failed in the close. `saveFile` opens and closes the file itself and reports
  the close. `loadFile` alone ignores a failed close: it
  opened the file only to read, so nothing can be lost, and the data is whole.
- **A stream that gives nothing and no reason has failed.** A stream made in
  C may return 0 and leave its status ready. `read` and `loadFileIo` take
  that for a failure, not the end, and set a message, as SDL has cleared
  its own.
- **A dynamic stream has its own type.** `IoStream.fromDynamicMem` returns
  `iostream.DynamicMem`, whose `take` detaches the memory and closes the
  stream together, so no write can follow into memory the stream lost.
- **One generic for 28 functions.** `readInt(T, endian)` and
  `writeInt(T, value, endian)` choose SDL's function at compile time, and
  refuse any other type there. A value cut short is `error.EndOfStream`,
  and its bytes are gone, as in SDL. Where the stream gave no reason, one
  more byte is read to learn it, since a Windows file reports its end only
  to the read that gets nothing.
- **`print` refuses a text it cannot hold.** Elsewhere a long message is
  cut and marked, which in a file would be damage, so past 1,023 bytes it
  is `error.TooLong`, with nothing written.
- **The app's stream says why it stopped.** A context's `read` returns
  `.bytes`, `.end`, `.not_ready` or `.failed`, never a bare 0, and the
  adapter asks again after a part until the buffer is full or there is a
  reason, so a loader sees no short read without one. A count over the
  buffer stops the process in every build, since a loader would index with
  it. When `open` fails, no method runs, `close` included: SDL never took
  the context.
- **`std.Io.Reader` and `std.Io.Writer` over a stream are the package's.** Std
  reaches files itself, but not what only SDL opens: Android's assets, a
  process's pipes, an app's stream. The adapters are one vtable function each,
  allocate nothing, and keep the stream's own error in `failure`, since std's
  interfaces pass only `error.ReadFailed` and `error.WriteFailed`.
- **An async file belongs to one queue.** SDL takes a queue with every task.
  `asyncio.File` is opened on one and keeps it, since a close on a second
  queue is a use after free in SDL (UPSTREAM.md). What is lost is one file's
  tasks collected in two places; open the file twice for that.
- **An async file's close marks the `File`.** `File.close` takes a pointer
  and clears the handle, and a call after that is an invariant, on in every
  build. A read or write outcome gives SDL's pointer and no `File`, so
  collecting one after the close makes no unmarked copy. A copy the program
  made itself stays unmarked; a table of open files with a lock could catch
  that, at a cost on every task.
- **An async outcome is a union by task.** `asyncio.Task` gives a read its
  buffer, a write its bytes, a load memory the caller frees, and a close
  nothing: SDL's outcome names the file it has just freed. `Queue.getResult`
  returns null both for nothing ready and for SDL's own close of a loaded
  file, since a loop inside the wrapper would break `waitResult`'s timeout.
- **An async file's mode is a value, not a string.** SDL takes four strings
  and refuses "rb"; `asyncio.Mode` names the four.
- **A process's exit is a union.** SDL folds a code, a signal and "unknown"
  into one `int`, with a background process always 0. `process.Exit` keeps
  them apart, so a background process never reads as a success.
- **`Process.poll` clears the message first**, as `Camera.acquireFrame`
  does, because SDL returns false for running and for failed.
- **A process's argument list carries its null in its type**,
  `[:null]const ?[*:0]const u8`: SDL's own shape, with no copy, which a
  literal of string literals coerces to.
- **Processes start one at a time.** A lock of the wrapper's, an atomic flag
  that sleeps while it waits, is held around SDL's call, so that no process
  inherits another's pipes. An SDL mutex would have to be made and freed
  around SDL's own life.
- **`Process.read` returns the output it read, always.** It waits again when
  a signal ends the wait.
- **A loaded function's type must name its calling convention.**
  `SharedObject.loadFunction` refuses a Zig function type at compile time.
  The rest of the type is the caller's word.
- **A returned path's type says who frees it.** `getBasePath` and
  `getUserFolder` return SDL's cached string as a slice, `getPrefPath` and
  `getCurrentDirectory` an `OwnedString`. All four end with a separator, and
  the docs say so once, at the top.
- **An enumeration returns the callback's own error.** `entry` returns an
  `EnumerationResult`, or an error union of one. Nothing unwinds through
  SDL: an adapter on the wrapper's stack keeps the error, tells SDL
  `SDL_ENUM_FAILURE`, and the wrapper returns the error once SDL is back, as
  `app.run` does. The function's error set is SDL's and `entry`'s, computed
  from the context's type (`filesystem.EnumerateError`). `filesystem` and
  `storage` share the adapter in `src/directory_walk.zig`, which is not part
  of the API. `EnumerationResult` and `FoldError` are defined there and
  re-exported by `filesystem`, since the two files cannot import each other.
- **A case-insensitive glob is refused where SDL would misread it**, by a
  table of the code points whose folding changes length, and by how much,
  made from SDL's own folding table. A test compares it with what SDL's glob
  does with every code point, through a storage whose directories have any
  name. The other choice, folding in Zig, would replace SDL's glob.
- **`Storage.readFile` takes the exact size.** A length that differs is
  `error.WrongLength`. An assertion was the other choice; it is not taken
  because the file's size is the disk's, and may change between the caller's
  look and the read.
- **`Storage.getSpaceRemaining` is `?u64`.** Null is SDL's "unknown", which
  its generic backend spells as the largest integer, on every desktop.
- **`storage.open` takes a context, not an interface.** SDL's struct of
  eleven function pointers is built from the methods the context's type
  declares, as `joystick.attachVirtual` builds its own, so a missing one is
  SDL's "not supported". `readFile` without `info` does not compile. The
  methods return `bool`, as SDL's do, with `setError` for the reason.
  `enumerate` is given a `storage.Entries` to add names to: it makes the
  directory's name, which SDL's glob indexes by length, and stops asking
  after the receiver stops.
- **A dialog's answer is a union.** `Selection` is `.chosen`, `.cancelled`
  or `.failed`, for SDL's list, empty list and NULL, and a filter that is
  not known is null. An error from a `show` function means SDL was not asked
  and `chosen` will not run; everything after that reaches `chosen`, so a
  caller frees its context in exactly one place.
- **`Window.destroy` refuses a dialog's parent, in every build.** The use
  after free is SDL's, after the app's callback has returned, where nothing
  points back to the app. `src/dialog/parent.zig` records each dialog's
  parent by ID, and stands apart because `dialog` and `video/window.zig` both
  need it. On Linux SDL no longer reads the parent once `show` has returned,
  and an answer may never come, so there the window is held only inside
  `show` and `chosen`: a lost answer must not stop a program that closes its
  window.
- **Each dialog has an options struct of its own**, with a field for each
  property SDL reads for it, and the wrapper makes and destroys the property
  group: the filters and their count cannot disagree, and the group cannot be
  destroyed too early. One struct for the three would have fields that do
  nothing: a folder dialog takes no filters, and a save dialog gives one file.
- **SDL's atomics are std's.** `SDL_atomic.h`'s integers and pointers are
  raw, by `std.atomic.Value`: every one of SDL's operations is sequentially
  consistent, which `.seq_cst` names, and a test compares the results.
  `atomic` holds what std has no match for: a spinlock that waits
  (`std.atomic.Mutex` only tries) and the barriers (Zig has no fence).
- **SDL's locks are wrapped, not left to std.** `std.Io.Mutex`,
  `Condition`, `RwLock` and `Semaphore` take an `Io` in each blocking call,
  and the mutex is not recursive, so none does SDL's job for code that
  shares a lock with C or has no `Io`. The timed waits here take one too,
  but only to read the clock of a deadline: SDL blocks the thread, and
  cancelling the task does not end the wait.
- **A lock's result is what releases it.** `lock` returns a value whose
  `unlock` is the only way out, as `audio.StreamLock` is, and
  `Condition.wait` takes it. SDL's second rule, that the mutex be held
  exactly once, no type carries: `wait` checks what SDL reports of it.
- **What starts a thread needs SDL's main thread first.** SDL would record the
  caller of `thread.create` as that thread, for good, and the caller of the
  first timer, asynchronous I/O queue or, on some platforms, file dialog. The
  wrapper cannot tell it which thread is the right one, and asking for a call
  on the main thread changes no program that starts SDL first, so each fails
  with `error.MainNotReady`, before SDL is called. A dialog and `hid.init`,
  which starts a thread for libusb on Linux, do on every platform, so that a
  program behaves the same on each. The check asks SDL and does not rely on a
  flag of the wrapper's own alone, so that SDL started through the raw layer
  counts: SDL answers "main" to two threads at once only while it has none
  (`src/main_thread.zig`).
- **`thread.create` goes through properties always.** One function takes
  the name and the stack size, and each property's failure is an error,
  which `SDL_CreateThread` ignores.
- **`thread.create` hands SDL the C runtime's functions on Windows alone.**
  It calls the raw macro there, which passes `_beginthreadex` and
  `_endthreadex`, and the runtime function with NULLs elsewhere, as C does.
- **A handle SDL does not know stops the program.** `Thread.wait` and
  `Thread.detach` ask SDL first: it would return -1 for an ended handle,
  which is also a result a thread may have. The check is SDL's lookup, which
  `SDL_HINT_INVALID_PARAM_CHECKS` can turn off. To hold without it, a handle
  would be a record of the wrapper's own, allocated for each thread and never
  freed safely while a stale copy of the handle can exist.
- **`mutex.InitState` records who is changing it.** SDL's own record is
  written with no lock and never cleared, so it cannot tell a thread that it
  is about to wait for itself. The wrapper's field can: a thread writes its
  own ID there and clears it before the change ends.
- **A `Tls` value cleans itself up, when the slot says so.** A slot made with
  `.cleanup = true` calls `T.cleanup`, in place of SDL's destructor argument,
  so a slot has one cleanup and not one per `set`. The option has no default:
  Zig shows a private method of another file as absent, so a slot that looked
  for `cleanup` by itself would leak in silence where `pub` is missing.
- **The process's variables and SDL's copy are two things in the API.**
  `environment.getenv` and `Environment` read SDL's copy, under a lock. The
  three functions on the process's own keep SDL's `Unsafe` in their names.
- **An alignment decides how a block is freed.** `memory.allocator` sends 8
  and less to `SDL_malloc`, although it gives 16 on most targets: the split is
  SDL's promise, the same everywhere, and Zig passes the same alignment to
  free a block as to allocate it.
- **`sort.qsort` compares each item with itself first.** SDL's sort writes
  outside the array when equal items compare as `.lt`, the usual mistake. One
  comparison an item finds it, in every build, where checking each answer both
  ways would double the cost. A second check stops SDL at the first comparison
  outside the array.
- **Unsetting a name that is not set succeeds everywhere.**
  `environment.unsetenvUnsafe` reads the variable after SDL fails: null, with
  no message from the read, means that there is nothing left to unset. A name
  that is empty or holds a `=` still fails.
- **`iconv.string` does not end a stateful text.** Adding the last escape
  sequence would mean converting the whole text a second time, since SDL
  closes the converter that knows the state. The doc sends such an encoding to
  a `Converter`.
- **A comparison gets copies.** SDL compares with its own copy of an item,
  which has `SDL_malloc`'s alignment and not the item's, so a pointer to it
  could be misaligned.
- **A conversion's stop is a value, not an error.** A full output and a
  character cut in two are ordinary in a loop over pieces, and the progress
  made is needed with them. `Converter.convert` returns both.
- **`iconv.string` is for encodings with no zero byte.** SDL does not say how
  long the text is. UTF-16 and UTF-32 have `iconv.wideString`, which chooses
  the encoding from the unit, so a text is never read in units of another
  size.
- **`iconv.Converter.close` marks the converter**, as `asyncio.File.close`
  does the file, and a use after it is an invariant, on in every build.
- **A function of one system compiles on every one.** `system`'s Windows and
  Linux functions fail with `error.NotSupported` elsewhere, by a check at
  compile time after the main-thread check, so a program needs no `switch` on
  the target to compile, and a handler of the wrong shape is a compile error
  on every target. A program built for two of this package's targets meets
  both answers, and handles the one it did not expect.
- **What only Android, iOS or the GDK has does not compile elsewhere.** No
  desktop target has those functions, so an `error.NotSupported` from
  one could only ever be that there, on every run, and the mistake would show as
  the program runs and not as it is built. A program for those platforms chooses
  its code by target anyway, for the Java, UIKit or GDK calls around these.
  Naming them compiles everywhere (BINDING.md, "One platform's functions").
  Two more that SDL's header shows to the GDK alone, `SDL_GDKSuspendGPU` and
  `SDL_GDKResumeGPU`, act on a GPU device every target has:
  `gpu.Device.gdkSuspend` and `gdkResume` stay callable on each.
- **The GDK is told apart in one place.** It compiles as plain Windows does,
  and nothing in Zig's target says which it is. `build/target.zig` makes a
  module, `sdl_target`, that holds the one flag, and `src/target.zig` is its one
  reader. A plain dependency's says false, since the package builds no SDL for the
  GDK, and `add` takes the flag beside an SDL that is built for it. A
  declaration read from the program's own root would be the program's word,
  not the build's.
- **A handle of Android's or the GDK's is an opaque type of its own.** SDL
  gives a `void *` for the JNI environment and for the activity, which would
  pass for each other. `android.JniEnv`, `android.Activity`, `gdk.TaskQueue`
  and `gdk.User` do not, and give the pointer to the program's own
  declarations, as `system.WindowsMessage` does. None has a `close`: what
  releases each is a function of JNI or the GDK, which this package does not
  declare, and each doc comment names it.
- **One GDK task queue handle is never closed.** SDL gives its own handle to
  the first caller, who is told to close it (UPSTREAM.md). `gdk.getTaskQueue`
  takes one on its first call and keeps it, so that every handle it gives out
  is safe to close. Where SDL's own entry point ran first, that is one handle
  more than was needed.
- **Native messages are opaque.** `system.WindowsMessage` and
  `system.X11Event` give the pointer and no fields. SDL's headers declare
  neither struct, so the ABI check could not prove a mirror, and a program
  that reads one has its own Win32 or Xlib declarations. The raw layer keeps
  `SDL_WindowsMessageHook` private, since SDL declares it for Windows alone:
  `system.zig` reads the type from the function's parameter.
- **Hooks nest.** SDL has one place for each hook and no function to read it,
  so `system` records the pair it set there, and `remove` puts back the one
  before, in reverse order, as `log.Output` does. Each hook also has a number
  of its own: one context set twice gives SDL the same pair twice, and the
  pair alone would let the wrong one go. A hook set through the raw layer is
  not in the record.
- **`misc.openUrl` refuses what is unsafe to hand on, and nothing more.** SDL
  passes any text on, which can stop the program on macOS and run programs on
  Windows. The rule is the same on every system, and `isUrl` tells it
  beforehand. It is not RFC 3986's whole grammar: links people use break that
  ("?tag[]=a", a letter beyond ASCII, an IPv6 zone), and no harm in handing
  them on was found. It does not judge schemes either, since only the program
  knows which it means to open. `std.Uri.parse` does not serve: it leaves the
  characters unchecked.
- **The processor's features stay SDL's.** `builtin.cpu` is what the program
  was compiled for, not what the machine has, and std has no such question to
  ask at run time. The cores, the memory and the page size have a relative in
  std, but not one that does the same job: `getCpuCount` heeds the affinity,
  `totalSystemMemory` answers in bytes and can fail, and `std.heap.pageSize`
  may be a constant.
- **A tray's handles are looked up.** `*Tray`, `*Menu` and `*Entry` are SDL's
  pointers, and one tray's end ends many of them, which SDL does not detect.
  `tray/record.zig` keeps a record of each tray and entry `zplatform.tray`
  makes, and every method finds its handle there first, or stops the program
  in every build. An owner type was the alternative: it would guard the tray
  and not the entries, whose copies outlive it. A generation in the handle
  would make it more than SDL's pointer. What is left open is an old handle
  whose address SDL gave to a new tray, menu or entry, which is common after a
  removal and an insertion: it acts on the new one, and reads no freed memory.
  `Tray`, `Menu` and `Entry` each say so. A cleanup on a global property ends
  the records when `SDL_Quit` destroys the trays, so `init` knows nothing of
  them.
- **The record also answers for SDL.** It holds an entry's kind, which SDL has
  no getter for, its enabled state, which SDL's getter has wrong, and the
  app's callback. SDL's one callback for an entry is the record's, which
  clears the tick that macOS puts on a button (UPSTREAM.md) and calls the
  app's.
- **Four insertions in place of flags.** `insertButtonAt`, `insertCheckboxAt`,
  `insertSubmenuAt` and `insertSeparatorAt` take the place of
  `SDL_TrayEntryFlags`, of which exactly one of three must be set and one
  belongs to checkboxes only, and of a NULL label for a separator. The flag
  word therefore has no mirror.
- **`Menu.getEntryAt` in place of SDL's list.** SDL moves or frees the list
  with every insertion and removal, so a slice of it would be a trap in the
  one loop people write, which removes entries. `getEntryCount` and
  `getEntryAt` read it anew.
- **An entry's callback has no token.** SDL drops it with the entry, however
  that ends, so a token could outlive what it names. `Entry.setCallback`
  replaces and `clearCallback` drops; the record ends the count of live
  registrations with the entry.
- **Unicode's case folding is SDL's.** Std folds ASCII alone. `text`'s case
  functions call SDL, limits included: they take texts that end with a 0,
  and a match whose length case changes is missed, which each doc comment
  says. The one thing they add is `error.CutSequence`, from a look at the
  last 3 bytes, where SDL could read past the end. A text is searched for a
  0 before those only when they fail, so a good text costs nothing more.
- **Bytes that are not UTF-8 are a step without a code point.** SDL answers
  U+FFFD both for them and for U+FFFD itself. `text.Step.codepoint` is null
  for them, and `orReplacement` gives SDL's answer.
- **A number that does not fit is an error, not the nearest.** `scanInt`
  returns `error.NoNumber` and `error.Overflow`, each of which `strtol`
  turns into a value. It finds the number's end, and std parses it.
- **A cut text says so.** `text.copy`, `copyWide`, `print` and `toWide`
  return the text and `cut`. `print` is `format.bounded` for the caller's
  buffer, and keeps its "..." after a cut text: what is formatted is mostly
  read by a person, and `cut` tells the program. `copy` adds nothing, since
  its text may be a name or a path. `std.mem.printSentinel` does not take
  its place: it fails when the text does not fit, and leaves the buffer full
  with no terminating 0.
- **`random` has a state type and SDL's own generator.** `random.State`
  holds the `u64` the `_r` functions step, so a null state cannot be
  written, and its seed 0 is a seed. `srand(0)` is SDL's clock seed. Counts
  are `u31`: SDL answers a negative one with 0 and no error.
- **`random` does not check its thread.** SDL asks for one thread, not the
  main one, and a program may hand the generator over in order. A check
  would stop that correct program, so the doc comment says the rule.
- **Three functions of SDL's math are wrapped: `pow`, `scalbn` and `modf`,
  with their `f32` twins.** std's versions in Zig 0.17.1 differ in the
  result, not in the last bit: `std.math.pow` multiplies repeatedly, so its
  error grows with the exponent (0.2% for `f32` 1.0001 to the power
  100,000); `std.math.scalbn` turns 0 into another number once the exponent
  passes 53 (24 for `f32`); `std.math.modf` gives NaN as an infinity's
  fraction and loses the sign of a zero one. `math_test.zig` pins these four,
  so a fix in std shows, and the verdict can change.
- **`modf` returns `std.math.Modf`**, both parts in one value, in place of
  SDL's out-pointer.
- **The rest of the math is a builtin or `std.math`, by a test.** SDL's
  source calls the C library for all of it on every target this build has;
  a builtin or Zig's own `std.math` function gives the same value where the
  result is exact, and can differ in the last bits where it is an
  approximation, as two C libraries do. `src/stdinc_test.zig` runs each
  function beside the replacement its verdict names.
