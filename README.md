# zplatform

A Zig binding of all of [SDL 3](https://github.com/libsdl-org/SDL), at 3.4.22.
It has two layers. `zplatform.c` is SDL exactly: every function its headers
declare, with their types and constants, written by hand and checked against
SDL's own headers at compile time, for every target the build compiles. Over
it is a Zig API, with errors, slices, typed IDs and flags, ownership and
thread checks, which grows one group of SDL's headers at a time. What the Zig
API does not cover yet is reachable through `zplatform.c` today.

Status: **v0.1.0.** Pre-1.0, so names and shapes can change between minor
versions. The Zig API covers core, video, events and input with input methods,
time, 2D (pixels, rectangles, surfaces, the clipboard, the renderer), devices
(joysticks, gamepads, haptics, sensors, HIDAPI), audio and cameras, and SDL's
main callbacks (`app.run`). It does not cover these groups yet: the GPU API
with Vulkan and Metal, files and processes, threads, most of the system
calls, and `SDL_stdinc.h`. They are declared raw, in `zplatform.c`
([Coverage](#coverage) has the count per group).

## Install

Requires Zig 0.17.1.

```sh
zig fetch --save git+https://github.com/pedronaugusto/zplatform#v0.1.0
```

Add the dependency's module, `zplatform`, to your executable:
`b.dependency("zplatform", .{ .target = target, .optimize = optimize }).module("zplatform")`,
imported as `@import("zplatform")`. The module links SDL. A C or C++ host can
link the static library alone, `.artifact("SDL3")`, which carries SDL's
public headers.

SDL is built from its own source by Zig: there is no system SDL to find, no
CMake and no build option. `build.zig.zon` pins SDL's `release-3.4.22`
commit by hash, and [UPSTREAM.md](UPSTREAM.md) records the pin and every SDL
behaviour this package works around. The first build compiles SDL's C, a few
hundred translation units per target, and caches it.

The build compiles every driver SDL supports on the target, since a library
here takes no options. A driver costs code size, and nothing at run time
until it is selected. SDL's dynamic API stays on, as upstream intends, which
has three consequences: `SDL3_DYNAMIC_API=/path/to/libSDL3` in the
environment replaces the whole implementation at run time, the linker strips
no SDL function, and each call through SDL's public name is one indirect
jump, which costs a fraction of a nanosecond on an Apple M3 Max
([docs/frame.md](docs/frame.md) has the measurement).

## Usage

A window, its renderer and an event loop. `examples/window.zig` is this
code; the build compiles it, and runs it on SDL's dummy video driver, where it
exits after its frames.

<!-- BEGIN GENERATED zig build docs -- window -->
```zig
const zplatform = @import("zplatform");

const events = zplatform.events;
const render = zplatform.render;

pub fn main() !void {
    try zplatform.init.init(.{ .video = true });
    defer zplatform.init.quit();

    const made = try render.createWindowAndRenderer("zplatform", 640, 480, .{ .resizable = true });
    defer made.window.destroy();
    defer made.renderer.destroy();
    const renderer = made.renderer;

    var buffer: [64]events.Event = undefined;
    var x: f32 = 0;
    // A real loop runs until `.quit`; this one also stops after 120 frames.
    for (0..120) |_| {
        for (events.pollEvents(&buffer)) |*event| switch (event.kind()) {
            .quit => return,
            .key_down => |key| if (key.scancode == .escape) return,
            .render_device_lost => return error.RendererLost,
            else => {},
        };
        try renderer.setDrawColor(.{ .r = 16, .g = 16, .b = 24, .a = 255 });
        try renderer.clear();
        try renderer.setDrawColor(.{ .r = 240, .g = 200, .b = 80, .a = 255 });
        try renderer.renderFillRect(.{ .x = x, .y = 200, .w = 80, .h = 80 });
        try renderer.renderDebugText(8, 8, "zplatform");
        try renderer.present();
        x = @mod(x + 4, 640);
    }
}
```
<!-- END GENERATED -->

`pollEvents` pumps the platform once and takes up to `buffer.len` events
under one lock, which is the per-frame path to use; `pollEvent` takes one
event per call. `event.kind()` is a tagged union with a variant for every
event type SDL names, read in place from SDL's `SDL_Event` with typed IDs,
keys and flags.

### Text input and input methods

Text arrives as events once `startTextInput` has turned it on for a window.
An input method (IME) reports what it is composing, with its selection, and
the candidates it offers; the app shows them at the text cursor, and
`setTextInputArea` places the input method's own window beside the text.

<!-- BEGIN GENERATED zig build docs -- text_input -->
```zig
const zplatform = @import("zplatform");

const events = zplatform.events;
const keyboard = zplatform.keyboard;

/// A one-line text field: what was typed, and what the input method is
/// composing. Event text lasts until the next poll, so the field copies it.
const Field = struct {
    typed: [256]u8 = undefined,
    typed_len: usize = 0,
    composition: [256]u8 = undefined,
    composition_len: usize = 0,
    /// The bytes of the composition to highlight.
    selection: ?events.TextRange = null,
    /// How many candidates the input method offers, and which is selected.
    candidates: usize = 0,
    selected: ?usize = null,

    fn handle(field: *Field, event: *const events.Event) void {
        switch (event.kind()) {
            // Committed text: from key presses, or a composition the input
            // method finished. Text that does not fit is dropped whole.
            .text_input => |input| {
                const text = input.getText();
                if (text.len > field.typed.len - field.typed_len) return;
                @memcpy(field.typed[field.typed_len..][0..text.len], text);
                field.typed_len += text.len;
            },
            // The composition so far. It replaces the last one; empty ends it.
            .text_editing => |editing| {
                const text = editing.getText();
                if (text.len > field.composition.len) return;
                @memcpy(field.composition[0..text.len], text);
                field.composition_len = text.len;
                field.selection = editing.getSelectionBytes();
            },
            // The words offered for the composition, `list.getCandidates().at(i)`.
            .text_editing_candidates => |list| {
                field.candidates = list.getCandidates().len();
                field.selected = list.getSelected();
            },
            else => {},
        }
    }
};

pub fn main() !void {
    // The app draws the composition and the candidates itself.
    try zplatform.hints.set(zplatform.c.hints.SDL_HINT_IME_IMPLEMENTED_UI, "composition,candidates");
    try zplatform.init.init(.{ .video = true });
    defer zplatform.init.quit();

    const window = try zplatform.video.createWindow("Text", 640, 480, .{});
    defer window.destroy();

    try keyboard.startTextInputWithOptions(window, .{ .input_type = .text, .multiline = false });
    // The field's place in the window, so the input method's own window
    // sits beside it; the cursor is 0 pixels into it.
    try keyboard.setTextInputArea(window, .{ .x = 40, .y = 200, .w = 560, .h = 32 }, 0);

    var field: Field = .{};
    var buffer: [64]events.Event = undefined;
    for (0..60) |_| {
        for (events.pollEvents(&buffer)) |*event| field.handle(event);
    }
    try keyboard.stopTextInput(window);
}
```
<!-- END GENERATED -->

### Properties

SDL takes options for its "create with properties" calls as properties, and
hands out objects' details the same way. `set` and `get` take SDL's own
`SDL_PROP_*` name as an enum literal, and the name's last word (`_STRING`,
`_NUMBER`, `_FLOAT`, `_BOOLEAN`, `_POINTER`) gives the value's type at
compile time.

<!-- BEGIN GENERATED zig build docs -- properties -->
```zig
const zplatform = @import("zplatform");

pub fn main() !void {
    try zplatform.init.init(.{ .video = true });
    defer zplatform.init.quit();

    // SDL's own names, as enum literals: the type comes from the name's last
    // word, so a misspelt name or a wrong value does not compile.
    const props = try zplatform.Properties.create();
    defer props.destroy();
    try props.set(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, "Properties");
    try props.set(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 800);
    try props.set(.SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER, 600);
    try props.set(.SDL_PROP_WINDOW_CREATE_RESIZABLE_BOOLEAN, true);
    const window = try zplatform.video.createWindowWithProperties(props);
    defer window.destroy();

    // An object's details are read the same way: here how far above SDR
    // white the window can draw, 1.0 on a display without HDR.
    const details = try window.getProperties();
    const headroom = details.get(.SDL_PROP_WINDOW_HDR_HEADROOM_FLOAT, 1.0);
    if (headroom < 1.0) return error.Unexpected;

    // The app's own names are strings, typed by the method.
    try props.setNumber("app.level", 3);
    if (props.getNumber("app.level", 0) != 3) return error.Unexpected;
}
```
<!-- END GENERATED -->

### The raw layer

`zplatform.c` has one namespace per SDL header (`c.video`, `c.render`,
`c.gpu`, ...). Every name is SDL's, prefix included, so SDL's documentation
applies as written. A raw call has none of the Zig API's checks: no thread
check, no error set, no bound on a buffer.

<!-- BEGIN GENERATED zig build docs -- raw -->
```zig
const zplatform = @import("zplatform");

const c = zplatform.c;

pub fn main() !void {
    // Not wrapped yet: called as SDL declares it, one namespace per header.
    if (c.cpuinfo.SDL_GetNumLogicalCPUCores() < 1) return error.NoCpu;

    try zplatform.init.init(.{ .video = true });
    defer zplatform.init.quit();

    // A raw call reports failure SDL's way, here as null, and
    // `zplatform.lastError()` reads SDL's message.
    const raw_window = c.video.SDL_CreateWindow("Raw", 320, 240, 0) orelse return error.SdlFailed;
    // A handle is SDL's pointer, so it crosses either way for nothing.
    const window = zplatform.video.Window.fromRaw(raw_window);
    defer window.destroy();
    if (window.toRaw() != raw_window) return error.Unexpected;
}
```
<!-- END GENERATED -->

## Coverage

`ci/ledger.zon` gives every name SDL 3.4.22 exports a verdict, and
`bay check-coverage` refuses the ledger unless every name has one and
each verdict holds against the source:

- **wrapped**: a function of the Zig API calls it, which the check finds in
  the API's sources;
- **raw**: declared in `zplatform.c` and deliberately not wrapped, because
  Zig's `std` does the same job (`std`) or another wrapper does it better
  (`superseded`); each names its replacement, and the check resolves a
  `superseded` one in the API's sources;
- **open**: declared in `zplatform.c`, not wrapped yet;
- **exempt**: not declared, with the reason: `JNI_OnLoad`, the entry point
  Android's Java loader calls, which no SDL header declares.

The table is the check's own output (`bay coverage-table`), and the README's
copy is checked against it. [docs/coverage.md](docs/coverage.md) has the
verdicts and what the check refuses.

<!-- BEGIN GENERATED zig build docs -- tally -->
| Group | Functions | Wrapped | Raw: std | Raw: superseded | Open | Exempt |
|---|---:|---:|---:|---:|---:|---:|
| Core | 73 | 69 | 1 | 3 | 0 | 0 |
| Video | 116 | 116 | 0 | 0 | 0 | 0 |
| Events and input | 73 | 73 | 0 | 0 | 0 | 0 |
| Time | 19 | 19 | 0 | 0 | 0 | 0 |
| 2D | 200 | 199 | 0 | 1 | 0 | 0 |
| Devices | 199 | 199 | 0 | 0 | 0 | 0 |
| Audio and camera | 73 | 73 | 0 | 0 | 0 | 0 |
| GPU | 107 | 0 | 0 | 0 | 107 | 0 |
| Files and processes | 103 | 0 | 0 | 0 | 103 | 0 |
| Threads | 75 | 0 | 0 | 0 | 75 | 0 |
| System | 65 | 6 | 0 | 0 | 59 | 0 |
| stdinc | 166 | 0 | 0 | 0 | 166 | 0 |
| Declared by no header | 1 | 0 | 0 | 0 | 0 | 1 |
| **Total** | **1270** | **754** | **1** | **4** | **510** | **1** |
<!-- END GENERATED -->

### Not wrapped yet

Everything outside the groups the table shows wrapped is open, apart from
`SDL_main.h`'s functions (`zplatform.app`): the GPU API with its Vulkan and
Metal glue; I/O streams, asynchronous I/O, the file system, storage, dialogs,
processes and shared objects; threads, locks, atomics and CPU information; the tray, the
system calls, the locale, power and the `SDL_stdinc.h` utilities, most of
which Zig's `std` already does. They follow in that order. All of them can be
called through `zplatform.c` now. Until the GPU API is wrapped, the 2D
renderer's GPU functions (`render.createGpuRenderer`, `Renderer.getGpuDevice`,
`GpuRenderState`) take SDL's raw GPU types.

## Design

[docs/design.md](docs/design.md) has the reasons, and
[BINDING.md](BINDING.md) the rules each wrapper follows.

### Threads

SDL tags each function with the threads it may run on, and the coverage check
holds every wrapper to its tag. A function SDL allows only on the main thread
checks that it is on it, in Debug and ReleaseSafe, and otherwise stops the
program, naming the thread. The check is one call to `SDL_IsMainThread`,
and it is compiled out of ReleaseFast and ReleaseSmall, where it costs
nothing. "Main thread" is SDL's definition: the thread that started video,
else the one that started events, else the first to call `SDL_Init`. On
macOS it must be the process's first thread.

An object SDL binds to the thread that created it carries that thread in safe
builds and checks it on every call: the 2D renderer's GPU render state, an
open haptic device and an open HID device (which `hid.Device.takeOver`
hands to another thread). In ReleaseFast it is zero-sized.

SDL runs threads of its own, by design: the audio devices' threads, the
timer thread, HIDAPI and joystick threads, the camera's threads and the
process I/O threads. A callback says which thread it runs on: an event filter
or watch runs on the thread that pushes the event, under SDL's lock on its
watch list, and an audio stream's get or put callback, or a device's
postmix, on SDL's audio thread for the device, under the stream's and the
device's locks. An audio stream may be used from any thread, each call
under the stream's own lock; `audio.Stream.lock` holds it across several,
and its `unlock` is checked to run on the thread that locked, as the
joystick lock's is.

### Ownership

Each of SDL's ownership rules is a type:

- An object you create is a handle, SDL's pointer under a Zig name
  (`*video.Window`, `*render.Renderer`, `*surface.Surface`), released by
  SDL's own verb: `destroy`, and `release` and `close` where SDL says so.
  None of them has a `deinit` alias. A lookup (`events.Event.getWindow`,
  `render.getRenderer`) returns the same handle and does not transfer it.
- Memory SDL tells you to free is `zplatform.Owned([]T)` or
  `zplatform.OwnedString`, and `deinit` passes it to `SDL_free`. It is not an
  allocator's memory, so passing it to one does not compile.
- Memory SDL keeps is a plain slice, `[]const T` or `[:0]const u8`, and its
  doc comment says how long it stays valid. Text in an event lasts until the
  next poll on the same thread.
- A buffer SDL borrows says so in its first doc line
  (`surface.Surface.createFrom` reads the caller's pixels in place).

A handle's `fromRaw` and `toRaw` cross between the two layers for nothing.

### Errors and recoverable states

A wrapper that can fail returns `zplatform.Error!T`. SDL reports failure only
as a message, so `error.SdlFailed` stands for all of SDL's failures, and
`zplatform.lastError()` reads SDL's message for the calling thread,
borrowed. Read it before the next SDL call on that thread. Two refusals are
the wrapper's own, decided before SDL is called: `error.TooLong`, for a slice
longer than SDL's `int` counts, and `error.NotSupported`. A lookup that finds
nothing returns null or an empty slice, not an error. `init.init` adds
`error.MainNotReady` on every target, so code that handles it compiles
everywhere; it happens only on iOS, tvOS and Android, before the program has
entered through `app.runMain` or `app.exportMain`.

Some failures are states an app recovers from, and none arrives as
`SdlFailed`. SDL reports them as events: a render target's or the render
device's contents lost, the render device lost, a display removed or its
modes changed, a window's pixel size changed (its surface is invalid) and a
window destroyed with its parent. Each has its own variant of
`events.Event.Kind`, and `event.recoverable()` names any of them as a
`zplatform.@"error".Recoverable`, null for every other event. `render.zig`'s
doc comment says what to do after each renderer state.

A buffer, rectangle or vertex attribute the caller hands SDL is checked
against what SDL will read or write before SDL is called: a surface over the
caller's pixels, `surface.convertPixels`, the unchecked blits' rectangles,
`Texture.update` (its bound is `render.updateLen`), `Texture.lock`'s area and
`renderGeometryRaw`'s attributes. A short one is a bug in the caller, not a
failure, so it stops the program with the contract's name, in every build,
ReleaseFast included. SDL would read or write past it.

### Allocation on frame paths

The binding allocates nothing of its own and adds no lock: a wrapper passes
SDL's own structs and a slice's pointer and length, and its thread checks
are compiled out of ReleaseFast. What SDL itself
does on the paths a frame takes is measured, and the steady states are
pinned by tests through the memory seam's counts.
[docs/frame.md](docs/frame.md) has the lock counts and times for events, and
docs/design.md section 8 the rest, with SDL's source lines.

Once a frame like it has run, these allocate nothing: `events.pollEvents`
and `pollEvent`, on an empty queue or one of pushed events; a window's size,
display scale and flags; `timer.getTicksNs` and the performance counter; a
property read as its own type; and on the software renderer over a surface,
a frame of `clear`, fills of up to 7 rectangles a call, texture copies,
unblended geometry and `present`.

These allocate on every call, in SDL:

- an event that carries text (text input, composition, a drop): SDL copies
  the text into per-thread memory, freed by the next poll;
- `Renderer.renderFillRects` with 8 rectangles or more, and from 4 on the
  renderers that fill with triangles (Metal, Vulkan, Direct3D, OpenGL, GPU,
  read from SDL's source); `renderPoints` with a scale, `renderLines` in a
  logical presentation or with the geometry line method, and `renderRects`
  with more than one rectangle take the same path. Many rectangles are
  cheaper as one `renderGeometry` call;
- blended `renderGeometry` on the software renderer: a surface per triangle;
- `present` on a window, and `Window.getSizeInPixels` and
  `getPixelDensity`, on a video driver with no pixel size of its own (X11,
  KMSDRM, Android, offscreen): two blocks, freed again, because SDL writes a
  window property each time it looks for the window's display. Take the
  pixel size from `SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED` instead;
- `GpuRenderState.setFragmentUniforms`, each call;
- `hid.Device.getDeviceInfo`: SDL copies the device's strings again;
- a log message that is shown and longer than 256 bytes.

A number or float property read as a string allocates its text once per
value.

The GPU-backed renderers' frame paths are not measured headlessly yet.

### The memory seam

`memory.set` makes a Zig allocator SDL's allocator. SDL keeps its allocator
as four process-wide function pointers, so the seam is process-wide too, and
it must come before any other SDL call: it refuses with
`error.AlreadyAllocated` once SDL holds a block, since a block from SDL's
own `malloc` freed by the Zig allocator would corrupt it. It counts what SDL
asks of it, which is how the tests above prove a path allocates nothing.

<!-- BEGIN GENERATED zig build docs -- memory -->
```zig
const std = @import("std");
const zplatform = @import("zplatform");

const events = zplatform.events;

pub fn main() !void {
    // First, before any other SDL call. It must be thread-safe: SDL
    // allocates on its own threads too.
    try zplatform.memory.set(std.heap.smp_allocator);
    try zplatform.init.init(.{ .video = true });
    defer zplatform.init.quit();

    var buffer: [64]events.Event = undefined;
    _ = events.pollEvents(&buffer); // the first poll sets SDL's queue up
    const before = zplatform.memory.counts();
    for (0..100) |_| _ = events.pollEvents(&buffer);
    if (zplatform.memory.counts().allocations != before.allocations) return error.FrameAllocated;
}
```
<!-- END GENERATED -->

The allocator must be thread-safe, because SDL allocates on its own threads;
`set` refuses `FixedBufferAllocator`, the one unsafe allocator it can
recognise. Each block carries a 16-byte header, since SDL's `free` and
`realloc` pass no size. `memory.reset` restores SDL's functions, and refuses
while SDL still holds a block from the seam, which is the case while SDL is
initialised and after most SDL calls. The seam does not see SDL's static
storage, SDL's per-thread error message (allocated with the C library's
functions, so it survives a change of allocator), or what the OS allocates for
SDL.

The seam needs SDL to count its allocations, which zplatform's build turns on
(`SDL_TRACK_ALLOCATION_COUNT`, one atomic add per allocation). An SDL put in
place through `SDL3_DYNAMIC_API` may not count, and then `set` refuses with
`error.CountingDisabled`.

## Platforms

The targets, each with every SDL driver for its system:

| Target | Built on | What it needs |
|---|---|---|
| x86_64-linux-gnu, aarch64-linux-gnu | any host | Nothing installed to build: the headers of the twenty-odd system projects SDL compiles against (X11, Wayland, ALSA, PulseAudio, PipeWire, D-Bus, IBus and others) are pinned by hash and fetched on the first Linux build, which needs gitlab.freedesktop.org, gitlab.gnome.org, salsa.debian.org, sndio.org and github.com to answer, and Wayland's protocol code is generated by a `wayland-scanner` built from source. At run time each system library is opened with `dlopen`, so the program links only libc and libm and runs on a machine without Wayland or without PulseAudio. For a glibc older than Zig's default of 2.31, SDL is configured without the functions it lacks. |
| aarch64-macos, x86_64-macos | a Mac | Apple's macOS SDK, found with `xcrun --show-sdk-path` (Xcode or its Command Line Tools). Either Mac builds both architectures. Another host refuses a macOS target by name. |
| x86_64-windows-gnu, aarch64-windows-gnu | any host | Nothing: the MinGW-w64 headers Zig ships. |

`x86_64-windows-msvc` also builds, on a Windows host, since it needs the
Windows SDK with its WinRT headers (`Include\<version>\winrt`).
There SDL is compiled for the static release C runtime
(`libcmt`, what `/MT` selects), the one Zig links by default in every mode.
The package has no option for another, so C or C++ of your own that goes into
the same program must be built with `/MT` too: `/MD` or `/MDd` would mix two
runtimes.

`x86_64-linux-musl` and `aarch64-linux-musl` build on any host and pass the
test suite, which CI runs on them nightly. Zig links a musl program statically, and a static
program cannot `dlopen`, so a musl build has only the drivers that need no
system library: offscreen and dummy video, dummy and disk audio, the
software renderer. It suits headless programs and tests. Android, iOS and
the web are not targets of this build; their functions are declared and
reachable raw.

## Built with

[aegis](https://github.com/pedronaugusto/aegis) for checked integer casts,
units and contracts, the one dependency besides SDL a consumer fetches.
[preflight](https://github.com/pedronaugusto/preflight) and
[shakedown](https://github.com/pedronaugusto/shakedown) for the gate and the
tests, development dependencies only.

## Testing

```sh
bay test   # the lint and the checks below, then the tests, on this host
bay ci     # the whole gate, as CI runs it
```

- One characteristic test per subsystem, not one per function, run headless
  on SDL's offscreen and dummy drivers with the memory seam installed. Every
  fixture is built in code.
- The ABI check: every declaration of `zplatform.c` against SDL's header,
  translated by Zig: each function's parameters and return type by size,
  alignment and signedness, each struct's fields by offset, each constant's
  value, each macro and inline function against SDL's own in C. The API's
  typed IDs, flags, enums and struct mirrors against their raw twins. It
  is compiled for every target, and the macros run on each host.
- A C smoke test over SDL's own API, against an SDL built with Zig's C
  sanitizer.
- Death tests: a main-thread call made on another thread, and an object used
  off its thread, stop the process in Debug and ReleaseSafe and run through
  in ReleaseFast; each caller-buffer contract above stops the process in all
  three modes, and a call at its bound runs through.
- The ABI check's own proof (`bay abi-drift`, nightly in CI): a field's
  type, a missing field, a constant, a parameter, a return type, a missing
  function, an enumerator, a `va_list` and a macro body, each changed in a
  scratch copy, must each be refused with the declaration's name.
- The coverage check above, and a check that every test sets the memory seam
  and the headless drivers up before it reaches SDL.
- The examples, built and run, and a check that each Zig block in this README
  is the example it quotes.
- A consumer's build: the package as a dependency, fetching nothing, then
  run: a window on the dummy driver, a frame drawn and read back, an event
  pushed and polled.
- `bay bench`: the dynamic API's cost per call ([docs/frame.md](docs/frame.md)).

[docs/testing.md](docs/testing.md) says how the tests run,
[docs/threading.md](docs/threading.md) how the thread rules are held, and
[docs/linux-config.md](docs/linux-config.md) where each value of SDL's Linux
configuration comes from.

No fuzz target exists yet: the parsers (BMP, PNG, WAV, gamepad mappings)
get theirs with the API that takes their input. An open camera has no
test, since SDL has no virtual camera: the camera tests cover every call
with no camera.

## Licence

MIT, see [LICENSE](LICENSE), which covers this package's own code. SDL is
under the zlib licence, copyright Sam Lantinga; its text is in LICENSE too.
SDL's source is fetched by hash and not copied into this repository.
