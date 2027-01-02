# zplatform

A Zig binding of all of [SDL 3](https://github.com/libsdl-org/SDL), at 3.4.22.
It has two layers. `zplatform.c` is SDL exactly: every function its headers
declare, with their types and constants, written by hand and checked against
SDL's own headers at compile time, for every target the build compiles. Over
it is a Zig API, with errors, slices, typed IDs and flags, ownership and
thread checks, over all of SDL's groups. What it leaves out, because Zig or
another function of it does the job, is reachable through `zplatform.c`.

Status: **v0.4.0.** Pre-1.0, so names and shapes can change between minor
versions. The Zig API covers core, video, events and input with input methods,
time, 2D (pixels, rectangles, surfaces, the clipboard, the renderer), devices
(joysticks, gamepads, haptics, sensors, HIDAPI), audio and cameras, the GPU
API with Vulkan and Metal, I/O streams, asynchronous I/O, files, storage and
dialogs, child processes and shared libraries, threads and locks, the system
(sandbox, processor, battery, languages, native message hooks), trays, the
environment, text and its encodings, sorting, random numbers, and SDL's main
callbacks (`app.run`). Of `SDL_stdinc.h` it has what Zig's `std` does not do
as well, and names the replacement of the rest ([Coverage](#coverage) has the
count per group).

## Install

Requires Zig 0.17.1.

```sh
zig fetch --save git+https://github.com/pedronaugusto/zplatform#v0.4.0
```

Add the dependency's module, `zplatform`, to your executable:
`b.dependency("zplatform", .{ .target = target, .optimize = optimize }).module("zplatform")`,
imported as `@import("zplatform")`. The module links SDL. A C or C++ host can
link the static library alone, `.artifact("SDL3")`, which carries SDL's
public headers.

SDL is built from its own source by Zig: there is no system SDL to find and no
CMake, and no target takes a build option of this package's.
`build.zig.zon` pins SDL's `release-3.4.22` commit by hash, and
[UPSTREAM.md](UPSTREAM.md) records the pin and every SDL behaviour this
package works around. The first build compiles SDL's C, a few hundred
translation units per target, and caches it. The headers SDL needs on Linux are
in the package, in [third_party](third_party/README.md), so a Linux build
fetches nothing more.

The build compiles every driver SDL supports on the target, since a library
here takes no options. A driver costs code size, and nothing at run time until
it is selected. On desktop SDL's dynamic API stays on, as upstream intends,
which has three consequences: `SDL3_DYNAMIC_API=/path/to/libSDL3` in the
environment replaces the whole implementation at run time, the linker strips
no SDL function, and each call through SDL's public name is one indirect jump,
which costs a fraction of a nanosecond on an Apple M3 Max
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
    try zplatform.init(.{ .video = true });
    defer zplatform.quit();

    const made = try render.createWindowAndRenderer(.{
        .title = "zplatform",
        .width = 640,
        .height = 480,
        .flags = .{ .resizable = true },
    }, .{});
    defer made.window.destroy();
    defer made.renderer.destroy();
    const renderer = made.renderer;

    var buffer: [64]events.Event = undefined;
    var x: f32 = 0;
    // A real loop runs until `.quit`; this one also stops after 120 frames.
    for (0..120) |_| {
        var batch = try events.drain(&buffer);
        while (batch.next()) |event| switch (event.kind()) {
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

`drain` pumps the platform once and takes every event queued by then, up to
`buffer.len` under one lock, which is the per-frame path to use; an event a
handler pushes waits for the next frame's `drain`. `poll` takes one event per
call. `event.kind()` is a tagged union with a variant for every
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
/// composing. Event text lasts until the next drain, so the field copies it.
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
    try zplatform.hints.set(zplatform.c.hints.SDL_HINT_IME_IMPLEMENTED_UI, "composition,candidates", .{});
    try zplatform.init(.{ .video = true });
    defer zplatform.quit();

    const window = try zplatform.video.createWindow(.{ .title = "Text", .width = 640, .height = 480 });
    defer window.destroy();

    try keyboard.startTextInput(window, .{ .input_type = .text, .multiline = false });
    // The field's place in the window, so the input method's own window
    // sits beside it; the cursor is 0 pixels into it.
    try keyboard.setTextInputArea(window, .{ .x = 40, .y = 200, .w = 560, .h = 32 }, 0);

    var field: Field = .{};
    var buffer: [64]events.Event = undefined;
    for (0..60) |_| {
        var batch = try events.drain(&buffer);
        while (batch.next()) |event| field.handle(event);
    }
    try keyboard.stopTextInput(window);
}
```
<!-- END GENERATED -->

### An app made of callbacks

SDL can call the app and not the app SDL: `app.run` starts it with `init`, gives
it each event as it arrives and asks it for each frame, until one of them says
that it ends. A phone needs this shape, since its system keeps the loop, and a
desktop takes it too. `app.runMain` enters the program as the system wants it:
on iOS it starts the application object, and on a desktop it calls `start`. On
Android SDL's Java calls the function that `app.exportMain` exports.

<!-- BEGIN GENERATED zig build docs -- callbacks -->
```zig
const builtin = @import("builtin");
const zplatform = @import("zplatform");

const app = zplatform.app;
const events = zplatform.events;
const render = zplatform.render;
const video = zplatform.video;

const Square = struct {
    window: *video.Window,
    renderer: *render.Renderer,
    x: f32 = 160,
    y: f32 = 240,
    frames: u32 = 0,

    pub fn init(_: void) !Square {
        try zplatform.init(.{ .video = true });
        const made = try render.createWindowAndRenderer(.{
            .title = "zplatform",
            .width = 640,
            .height = 480,
            .flags = .{ .resizable = true, .high_pixel_density = true },
        }, .{});
        return .{ .window = made.window, .renderer = made.renderer };
    }

    pub fn event(self: *Square, got: *const events.Event) !app.Flow {
        switch (got.kind()) {
            .quit => return .success,
            // SDL gives a finger's touches as the mouse's too.
            .mouse_motion => |mouse| self.moveTo(mouse.x, mouse.y),
            .mouse_button_down => |mouse| self.moveTo(mouse.x, mouse.y),
            .render_device_lost => return error.RendererLost,
            else => {},
        }
        return .@"continue";
    }

    pub fn iterate(self: *Square) !app.Flow {
        const renderer = self.renderer;
        // The mouse is in the window's units, and a phone has two or three
        // pixels to each.
        const density = try self.window.getPixelDensity();
        try renderer.setScale(density, density);
        try renderer.setDrawColor(.{ .r = 16, .g = 16, .b = 24, .a = 255 });
        try renderer.clear();
        try renderer.setDrawColor(.{ .r = 240, .g = 200, .b = 80, .a = 255 });
        try renderer.renderFillRect(.{ .x = self.x - 40, .y = self.y - 40, .w = 80, .h = 80 });
        try renderer.present();
        // An app runs until `.quit`; on a desktop this one also stops after
        // 120 frames.
        self.frames += 1;
        return if (!app.main_needed and self.frames == 120) .success else .@"continue";
    }

    pub fn quit(self: *Square, _: app.Outcome) void {
        self.renderer.destroy();
        self.window.destroy();
    }

    fn moveTo(self: *Square, x: f32, y: f32) void {
        self.x = x;
        self.y = y;
    }
};

pub fn main() !void {
    try app.runMain(start);
}

fn start() !void {
    try app.run(Square, {});
}

// Android has no `main`: SDL's Java calls the library's `SDL_main`.
comptime {
    if (builtin.target.abi.isAndroid()) app.exportMain(start, .{});
}
```
<!-- END GENERATED -->

### Properties

An options struct has a field for what SDL can be asked for on every system.
The rest, a native window to wrap or one window system's own setting, goes in
its `props`, a group of SDL's properties, and SDL hands out objects' details
as such a group too. `set` and `get` take SDL's own
`SDL_PROP_*` name as an enum literal, and the name's last word (`_STRING`,
`_NUMBER`, `_FLOAT`, `_BOOLEAN`, `_POINTER`) gives the value's type at
compile time.

<!-- BEGIN GENERATED zig build docs -- properties -->
```zig
const zplatform = @import("zplatform");

pub fn main() !void {
    try zplatform.init(.{ .video = true });
    defer zplatform.quit();

    // SDL's own names, as enum literals: the type comes from the name's last
    // word, so a misspelt name or a wrong value does not compile.
    const props = try zplatform.Properties.create();
    defer props.destroy();
    // An option the window's fields do not have: on Wayland, a surface for
    // EGL without SDL's OpenGL. Other systems ignore it.
    try props.set(.SDL_PROP_WINDOW_CREATE_WAYLAND_CREATE_EGL_WINDOW_BOOLEAN, true);
    const window = try zplatform.video.createWindow(.{
        .title = "Properties",
        .width = 800,
        .height = 600,
        .flags = .{ .resizable = true },
        .props = props,
    });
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
check, no error set, no bound on a buffer. It is for a program that calls SDL
so already, and for what the Zig API leaves out; a handle crosses between the
two, so both can use one window.

<!-- BEGIN GENERATED zig build docs -- raw -->
```zig
const zplatform = @import("zplatform");

const c = zplatform.c;

pub fn main() !void {
    try zplatform.init(.{ .video = true });
    defer zplatform.quit();

    // SDL as its headers declare it, one namespace per header. A raw call
    // reports failure SDL's way, here as null, and `zplatform.lastError()`
    // reads SDL's message.
    const raw_window = c.video.SDL_CreateWindow("Raw", 320, 240, 0) orelse return error.SdlFailed;

    // A handle is SDL's pointer, so it crosses either way for nothing, and
    // both layers can use the one window.
    const window = zplatform.video.Window.fromRaw(raw_window);
    defer window.destroy();
    try window.setTitle("From the API");
    if (!c.video.SDL_SetWindowSize(window.toRaw(), 640, 480)) return error.SdlFailed;
}
```
<!-- END GENERATED -->

## Coverage

`ci/ledger.zon` gives every name SDL 3.4.22 exports a verdict, and
`bay check-coverage` refuses the ledger unless every name has one and
each verdict holds against the source:

- **wrapped**: a function of the Zig API calls it, which the check finds in
  the API's sources. The few that exist on one platform alone say which, and
  the check proves that from SDL's source (below);
- **raw**: declared in `zplatform.c` and deliberately not wrapped, because
  Zig does the same job, in `std` or by a builtin such as `@memmove`
  (`std`), or another wrapper does it better (`superseded`). Each names the
  replacement, and the check resolves a `superseded` one in the API's
  sources;
- **open**: declared in `zplatform.c`, with no other verdict. None is: the
  column is for what a later SDL adds;
- **exempt**: not declared, with the reason: `JNI_OnLoad`, the entry point
  Android's Java loader calls, which no SDL header declares.

The table is the check's own output (`bay coverage-table`), and the README's
copy is checked against it. [docs/coverage.md](docs/coverage.md) has the
verdicts and what the check refuses.

<!-- BEGIN GENERATED zig build docs -- tally -->
| Group | Functions | Wrapped | Raw: std | Raw: superseded | Open | Exempt |
|---|---:|---:|---:|---:|---:|---:|
| Core | 73 | 67 | 1 | 5 | 0 | 0 |
| Video | 116 | 114 | 0 | 2 | 0 | 0 |
| Events and input | 73 | 70 | 0 | 3 | 0 | 0 |
| Time | 19 | 16 | 0 | 3 | 0 | 0 |
| 2D | 200 | 194 | 0 | 6 | 0 | 0 |
| Devices | 199 | 198 | 0 | 1 | 0 | 0 |
| Audio and camera | 73 | 73 | 0 | 0 | 0 | 0 |
| GPU | 107 | 105 | 0 | 2 | 0 | 0 |
| Files and processes | 103 | 95 | 0 | 8 | 0 | 0 |
| Threads | 75 | 61 | 11 | 3 | 0 | 0 |
| System | 65 | 64 | 0 | 1 | 0 | 0 |
| stdinc | 166 | 48 | 95 | 23 | 0 | 0 |
| Declared by no header | 1 | 0 | 0 | 0 | 0 | 1 |
| **Total** | **1270** | **1105** | **107** | **57** | **0** | **1** |
<!-- END GENERATED -->

### Only on Android, iOS or GDK

SDL has some functions for one platform alone, and the API has them in a
namespace of that platform:

- `zplatform.system.android`: the JNI environment and the activity, the app's
  directories and external storage, permissions, toasts, messages to the
  activity, the back button, the API level, and whether the device is a
  Chromebook or in DeX mode;
- `zplatform.system.ios`, on iOS, tvOS and visionOS: the animation callback
  and the event pump, and on iOS the status bar orientation call of an app's
  own delegate;
- `zplatform.system.gdk`, with GDK, Microsoft's game development kit: SDL's
  task queue and the default user.

A call to one of them compiled for another target is a compile error that says
where the function exists. On Linux, macOS and Windows SDL has only a stub of
each, which the coverage check proves from SDL's source.

**No test has ever run one of them, and no example calls one.** The compiler
alone checks these wrappers, for Android, iOS and Windows with the GDK turned on,
and their declarations against SDL's header.
They are written from SDL's source for each platform.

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
else the one that started events, else the first to call `SDL_Init` or to
have SDL start a thread. So call `zplatform.init`, or `app.setMainReady` where SDL
is not to start, on the main thread first: until then `thread.create`,
`timer.add`, `asyncio.Queue.create`, `hid.init` and the file
dialogs fail with `error.MainNotReady`. On macOS the main thread must be the
process's first.

An object SDL binds to the thread that created it carries that thread in safe
builds and checks it on every call: the 2D renderer's GPU render state, a GPU
command buffer with its passes, an open haptic device, and an open HID device
and a child process, which `takeOver` hands to another thread. In ReleaseFast
it is zero-sized.

SDL runs threads of its own, by design: the audio devices' threads, the timer
thread, HIDAPI and joystick threads, the camera's threads, the asynchronous
I/O workers and a file dialog's thread. A callback says which thread it runs
on: an event filter or watch runs on the thread that pushes the event, under
SDL's lock on its watch list, and an audio stream's get or put callback, or a
device's postmix, on SDL's audio thread for the device, under the stream's and
the device's locks. An audio stream may be used from any thread, each call
under the stream's own lock; `audio.Stream.lock` holds it across several, and
its `unlock` is checked to run on the thread that locked, as the joystick
lock's and a `mutex.Mutex`'s are.

A tray entry's callback, and a native message or event hook, run on the main
thread, inside the event pump. SDL's copy of the environment
(`environment.get`, `getenv`) is locked; the `Unsafe` functions change the
process's own variables, which no lock guards. SDL's own random generator
(`random.rand`) is for a single thread, and a `random.State` for any.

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
- A tray's menus and entries end with it. A handle used after that stops the
  program, in every build, unless a new tray, menu or entry has its address.

A handle's `fromRaw` and `toRaw` cross between the two layers for nothing.

### Errors and recoverable states

A wrapper that can fail returns `zplatform.Error!T`, and `Error` is
`error.SdlFailed` alone: SDL reports failure only as a message, so it stands
for all of SDL's failures. A function that can return another error has it in
its signature. `zplatform.lastError()` reads SDL's message for the calling
thread, borrowed. Read it before the next SDL call on that thread. Where SDL
fails to check an argument, the wrapper does, and fails as SDL does, with a
message of its own. A refusal that a program may handle apart has a name:
`error.TooLong`, for a slice longer than SDL's `int` counts, or than an array of
SDL's it does not check; `error.InvalidUtf8`, for a text the system would not
take; `error.NotSupported`, which is also what a function of another system
returns (`system`'s Windows and Linux functions compile everywhere); and errors
of single functions, such as `error.GamepadsOpen`, which their doc comments
explain. A lookup that finds
nothing returns null or an empty slice, not an error. `zplatform.init` adds
`error.MainNotReady` on every target, so code that handles it compiles
everywhere; from `init` it happens only on iOS, tvOS and Android, before the
program has entered through `app.runMain` or `app.exportMain`. Of these only
`runMain` has run, on iOS. On every target, the calls under
"Threads" that need SDL's main thread return it too.

Some failures are states an app recovers from, and none arrives as
`SdlFailed`. SDL reports them as events: a render target's or the render
device's contents lost, the render device lost, a display removed or its
modes changed, a window's pixel size changed (its surface is invalid) and a
window destroyed with its parent. Each has its own variant of
`events.Event.Kind`, and `event.recoverable()` names any of them as a
`zplatform.errors.Recoverable`, null for every other event. `render.zig`'s
doc comment says what to do after each renderer state.

A buffer, rectangle or vertex attribute the caller hands SDL is checked
against what SDL will read or write before SDL is called: a surface over the
caller's pixels, `surface.convertPixels`, the unchecked blits' rectangles,
`Texture.update` (its bound is `render.updateLen`), `Texture.lock`'s area,
`renderGeometryRaw`'s attributes, a GPU bind's slots, a uniform push's length
and a `text` function's room for the terminating 0. A short one is a bug in
the caller, not a failure, so it stops the program with the contract's name,
in every build, ReleaseFast included. SDL would read or write past it.

### Allocation on frame paths

On these paths the binding allocates nothing of its own and adds no lock, but
for a short one for each event watch an event is given to: a wrapper passes
SDL's own structs and a slice's pointer and length, and its thread checks are
compiled out of ReleaseFast. What SDL itself does on the paths a frame takes is
measured, and the steady states are pinned by tests through the memory seam's
counts.
[docs/frame.md](docs/frame.md) has the lock counts and times for events, the
GPU frame's locks per backend and what its wrappers compile to, and
docs/design.md section 8 the rest, with SDL's source lines.

Once a frame like it has run, these allocate nothing: `events.drain`
and `poll`, on an empty queue or one of pushed events; a window's size,
display scale and flags; `timer.getTicks` and the performance counter; a
property read as its own type; a GPU frame of acquire, a render pass with
binds, uniforms and a draw, and submit, fenced or not, and one presenting to
a window, on Metal, while no more frames are in flight than before; and on
the software renderer over a surface, a frame of `clear`, fills of up to 7 rectangles a call, texture copies,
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
- on the GPU API, a frame bigger than any before it (SDL's pools of
  command buffers, uniform buffers and fences grow to the largest frame),
  on Vulkan a thread's first command buffer, and on Direct3D 12 most
  texture uploads and downloads whose rows are not a multiple of 256 bytes;
- `hid.Device.getDeviceInfo`, the first call for a device: SDL copies its
  strings;
- `sort.qsort` with two items or more: one item's memory, freed again. It
  cannot report that there is none. `std.sort` allocates nothing;
- a log message that is shown and longer than 256 bytes.

Read an environment variable once, not per frame: SDL keeps a copy of each
distinct value a thread reads until the thread ends.

The frame paths of the 2D renderers that draw on a GPU are not measured.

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
    try zplatform.init(.{ .video = true });
    defer zplatform.quit();

    var buffer: [64]events.Event = undefined;
    _ = try events.drain(&buffer); // the first drain sets SDL's queue up
    const before = zplatform.memory.counts();
    for (0..100) |_| _ = try events.drain(&buffer);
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

`memory.allocator` is the other direction: SDL's allocator as a Zig
allocator, for memory SDL is to free. `memory.set` refuses it with
`error.UsesSdl`. `memory.installed` is false, and `memory.reset` refuses,
when other code has replaced SDL's memory functions since `set`.

## Platforms

The targets, each with every SDL driver for its system:

| Target | Built on | What it needs |
|---|---|---|
| x86_64-linux-gnu, aarch64-linux-gnu | any host | Nothing installed to build: the headers of the twenty-odd system projects SDL compiles against (X11, Wayland, ALSA, PulseAudio, PipeWire, D-Bus, IBus and others) are in the package, and Wayland's protocol code is generated by a `wayland-scanner` built from source. At run time each system library is opened with `dlopen`, so the program links only libc and libm and runs on a machine without Wayland or without PulseAudio. The Wayland driver needs libwayland 1.20 and libxkbcommon 1.0 or newer, and without them SDL takes X11. For a glibc older than Zig's default of 2.31, SDL is configured without the functions it lacks. |
| aarch64-macos, x86_64-macos | a Mac | Apple's macOS SDK, found with `xcrun --show-sdk-path` (Xcode or its Command Line Tools). Either Mac builds both architectures. Another host refuses a macOS target by name. |
| aarch64-ios, aarch64-ios-simulator (iPhone and iPad) | a Mac | Apple's iOS SDKs, which come with Xcode and not with its Command Line Tools, found with `xcrun --sdk iphoneos --show-sdk-path` and `xcrun --sdk iphonesimulator --show-sdk-path`. What an app needs beside them is [below](#ios). An example has run in the simulator and on an iPhone, both with iOS 27.2. |
| aarch64-linux-android, x86_64-linux-android | any host | Google's Android NDK, from `ANDROID_NDK_HOME`, `ANDROID_NDK_ROOT` or the newest version under `ndk` in `ANDROID_HOME`, or handed in by the build script. Android 5.0 (API level 21) or newer. What an app needs beside it is [below](#android). Built with NDK r30. Nothing built for Android has been run yet, on a device or in an emulator. |
| x86_64-windows-gnu, aarch64-windows-gnu | any host | Nothing: the MinGW-w64 headers Zig ships. |

On Linux, SDL starts HIDAPI (`zplatform.hid`) only where it can load libudev or
libusb, and haptics only with libudev. Joysticks and gamepads work without
either: SDL finds them in `/dev/input`, watches it for new ones and reads them
through evdev, where the user may open the device. With neither library, though,
SDL tries to start HIDAPI again on every joystick update, and so on every event
pump while joysticks run, which allocates each time
([docs/frame.md](docs/frame.md)).

`x86_64-windows-msvc` also builds, on a Windows host, since it needs the
Windows SDK with its WinRT headers (`Include\<version>\winrt`).
There SDL is compiled for the static release C runtime
(`libcmt`, what `/MT` selects), the one Zig links by default in every mode.
The package has no option for another, so C or C++ of your own that goes into
the same program must be built with `/MT` too: `/MD` or `/MDd` would mix two
runtimes.

`x86_64-linux-musl` and `aarch64-linux-musl` build on any host, and CI runs
the test suite on them nightly. Zig links a musl program statically, and a
static program cannot `dlopen`, so a musl build has only the drivers that need
no system library: offscreen and dummy video, dummy and disk audio, the
software renderer. HIDAPI and haptics do not start in it, as on any Linux
machine without the libraries above. It suits headless programs and tests.

tvOS, visionOS, the web, the consoles and Windows with the GDK are not built.
An SDL you have for one of them goes [under zplatform](#an-sdl-of-your-own). The
functions SDL has only for Android, iOS or the GDK are wrapped and have never
run ([above](#only-on-android-ios-or-gdk)).

### iOS

The package builds SDL and links your program: the module `zplatform` brings
the SDK's frameworks and its libSystem, and your build script names none of them.
The app bundle, its `Info.plist` and its signing are yours. For the system's
oldest version, name it in the target (`aarch64-ios.16.0`): Zig's own default is
iOS 18.

iOS starts a program on a device only when its segments are whole memory pages,
and Zig's linker leaves them short: such an app opens and closes at once, with no
crash report. Sign the file `wholePages` gives, a function of this package's build
script that takes any program:

```zig
const file = @import("zplatform").wholePages(app);
b.getInstallStep().dependOn(&b.addInstallBinFile(file, "app").step);
```

The simulator runs a bundle signed by nobody (`codesign -s -`). A phone runs only
one signed with its owner's certificate and a profile that names the phone, which
Xcode makes for an Apple Account. With a free account an app runs for seven days
and is then signed and installed again.

- `main` calls `app.runMain`, which starts the application object iOS needs
  and calls your own main function from it. Before that `zplatform.init`
  returns `error.MainNotReady`. An app made of callbacks calls `app.run` from
  that function.
- iOS gives an app no time after it says that the app goes to the background
  or must end. Handle those events as they arrive: in the app's `event`
  callback under `app.run`, or in a filter (`events.setFilter`) otherwise.
- In `Info.plist`:
  - `UILaunchScreen` (an empty dictionary will do). Without one iOS runs the
    app in a compatibility mode, at a limited resolution.
  - `NSBluetoothPeripheralUsageDescription`, the text iOS shows as it asks the
    user for Bluetooth, if the app sets SDL's hint
    `SDL_JOYSTICK_HIDAPI_STEAM`. With the hint on, SDL looks for Steam
    Controllers over Bluetooth; without it, it does not start Bluetooth. Other
    gamepads come through Apple's GameController and need no text.
  - `UIApplicationSupportsIndirectInputEvents`, true, for an iPad's mouse to
    give mouse events and not touches. From iOS 17 on that is the default.
  - `CADisableMinimumFrameDurationOnPhone`, true, for an iPhone to draw at more
    than 60 frames a second.
- SDL has no file dialogs, tray icons, haptic devices or Steam storage on iOS,
  and no desktop OpenGL: it draws with Metal, or OpenGL ES.
- A C or C++ host that links `.artifact("SDL3")` alone adds the SDK's search
  paths to its own module: `usr/include`, `usr/lib`,
  `System/Library/Frameworks` and `System/Library/SubFrameworks`. It also links
  `System.B`, the SDK's libSystem, since the one Zig links for libc is macOS's.
  The module `zplatform` brings all of it.

### Android

An Android app's native code is a shared library, which its Java loads. The
build script makes one and takes zplatform through `add`, which also gives the
library the NDK's C library and the alignment of devices with 16 KB memory
pages:

```zig
const zplatform = @import("zplatform").add(b, .{ .target = target, .optimize = optimize });
const app = b.addLibrary(.{ .name = "main", .linkage = .dynamic, .root_module = module });
zplatform.addTo(app);
b.installArtifact(app);
b.installDirectory(.{ .source_dir = zplatform.java.?, .install_dir = .prefix, .install_subdir = "java" });
```

The package (APK or AAB), its manifest and its signing are yours.

- The target names the lowest API level the app runs on, as
  `-Dtarget=aarch64-linux-android.24`. Zig's own default is 29, and SDL needs 21.
- `addTo` has LLVM's linker link the library in every mode. Zig's own, its default
  for x86_64 in Debug, ignores the alignment without a word: a library made without
  `addTo` sets `use_lld = true` and `link_z_max_page_size = 16384` itself.
- `zplatform.java` is the folder of SDL's own Java, `org.libsdl.app`. Compile it
  into the app's package, and let the app's activity extend its `SDLActivity`.
  The library goes to `lib/arm64-v8a` or `lib/x86_64` there. SDL's activity loads
  two libraries, `SDL3` and `main`, and here SDL is inside `main`: override
  `getLibraries` to return `"main"` alone.
- `SDLActivity` calls the library's `SDL_main`, and no `main`. Export it from the
  program's root file with `app.exportMain`, in a `comptime` block. Before it is
  called `zplatform.init` returns `error.MainNotReady`.
- SDL's own manifest and resources, a start for the app's, are in
  `android-project/app/src/main` of SDL's source.
- SDL has no tray icons and no child processes on Android, and no desktop
  OpenGL: it draws with Vulkan or OpenGL ES.

### An SDL of your own

zplatform also stands on an SDL it did not build: a console port, one for the
GDK, or a newer SDL 3. The build script hands it to `add`, as a library that is
built already or as sources to compile:

```zig
const zplatform = @import("zplatform").add(b, .{
    .target = target,
    .optimize = optimize,
    .sdl = .{ .library = .{ .headers = kit.path("include"), .file = kit.path("lib/libSDL3.a") } },
});
zplatform.addTo(app);
```

`.sdl = .{ .source = ... }` takes what `commonSdl` returns, SDL's portable files
and a configuration without any system's drivers, to which the port adds its
own. zplatform links the C library with one that is built already. A static one
does not say what else it needs of the system: link those libraries to the
program as well. `.gdk = true` says that a Windows program is for the GDK.

zplatform has no code of any kit's, and no such build has been tried: it supports
no console. What is checked is the seam, with an SDL of each form on the
desktop, and that zplatform compiles for the consoles Zig has a target for. The
headers must be SDL 3.4's or a newer SDL 3's, or zplatform does not compile.
`checkAbi` makes a step that compares every declaration with them. On a
system Zig's standard library has no threads for, `std.Io.Threaded` and the
default panic handler do not compile either, and the program's root file brings a
`panic` of its own.

Every package of a program that uses zplatform must take the same module, the
one `add` returned. A package between should let its caller hand it in.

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
  is compiled for every target, and the macros run on each host. What only
  Android, iOS or GDK has is compared with the header as each reads it, and
  its wrappers are compiled for each.
- A C smoke test over SDL's own API, against an SDL built with Zig's C
  sanitizer.
- Death tests: a main-thread call made on another thread, and an object used
  off its thread, stop the process in Debug and ReleaseSafe and run through
  in ReleaseFast; each caller-buffer contract above, a use of a closed or ended
  handle and a sort order that contradicts itself stop the process in all
  three modes, and a call at the bound runs through.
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

The GPU API's tests run on Metal, on macOS. On Direct3D 12 one program runs in
CI, `gpu-warp`: on WARP, Windows' software adapter, it clears a texture and
reads it back; no test draws with a shader there. `gpu-vulkan`, the same tests
as on Metal on SDL's Vulkan backend over SwiftShader, a software driver
fetched for that step alone, passes in CI on Linux (x86_64 and aarch64) and
Windows; no GPU maker's Vulkan driver has been tested.
Without a Vulkan driver the Vulkan device test skips, saying so.

There is no fuzz target for SDL's parsers (BMP, PNG, WAV, gamepad mappings).
An open camera has no test, since SDL has no virtual camera: the camera tests
cover every call with no camera. No test makes a tray, opens a file dialog or
opens a URL, since each would show something on the screen of whoever runs
the tests; docs/testing.md says what is tested in their place.

## Licence

MIT, see [LICENSE](LICENSE), which covers this package's own code. SDL is
under the zlib licence, copyright Sam Lantinga; its text is in LICENSE too.
SDL's source is fetched by hash and not copied into this repository.

The files in `third_party/` belong to other projects, whose headers SDL's Linux
build reads. Each is under its own project's licence, and none under this
package's: [third_party/README.md](third_party/README.md) names each project,
its version, its licence and its copyright holders.
