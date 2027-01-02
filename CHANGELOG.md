# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html); before
1.0 the minor is the breaking one.

## [Unreleased]

### Added

- SDL is built for iOS, iPhone and iPad: `aarch64-ios` for a device and
  `aarch64-ios-simulator`, on a Mac with Xcode. The README's "iOS" section says
  what an app needs, such as the Bluetooth text in its `Info.plist` when it
  turns on SDL's hint for Steam Controllers. An example has run in the simulator
  and on an iPhone. tvOS, visionOS and the consoles are not built.
- `wholePages` in `build.zig` gives the file to sign of any program for an iOS
  device: iOS starts none as Zig's linker leaves it.
- The example `callbacks`, an app made of SDL's callbacks: the shape a phone needs.
- SDL is built for Android, `aarch64-linux-android` and `x86_64-linux-android`,
  with Google's NDK from API level 21 on. The README's "Android" section says what
  an app needs. Nothing built for Android has been run yet.
- `add` in `build.zig` makes zplatform for a build script that hands something
  in: an NDK, or an SDL from elsewhere, built already or as sources.

### Changed

- A macOS target on a Mac without Apple's SDK is configured, and refused by name
  as SDL is built.

## [0.4.0] - 2026-12-31

### Breaking

- zplatform is on aegis 0.7.0. A program that uses both needs that aegis.
- `system.LinuxScheduling` is an `enum(c_int)` of the kernel's own numbers:
  `realtime` is 2, where it was 1.

### Changed

- `iostream.loadFile` tells SDL's log when a file it had read whole could not be
  closed.
- `atomic.SpinLock.unlock` asks SDL whether the lock is held.
- A build for macOS on another host, or for msvc on one that is not Windows, is
  configured there; it is refused by name as SDL is built. A tool that reads a
  package's build for each target reads one that uses zplatform on any host.
- Developed on preflight 0.28.0.

## [0.3.1] - 2026-12-25

### Changed

- A build for Linux fetches none of the 39 archives of other projects whose
  headers SDL reads there, so it no longer fails when one of their hosts refuses
  it. The files it reads are in the package, in `third_party/`, each under its
  own project's licence, which `third_party/README.md` names. The package is
  about 1.4 MB larger packed.

## [0.3.0] - 2026-12-24

### Breaking

- `surface.Surface.getPixels` of a surface over memory that is not SDL's, from
  `createFrom`, `render.Texture.lockToSurface`, a window or a camera's frame,
  ends with the last row's own pixels, not a whole pitch after its start.
- `render.Texture.lockToSurface` fails for an area of a packed YUV texture that
  ends within its last pair of pixels.
- `render.GpuRenderState` has a field `renderer`, the one it was created on.
- `render.GpuRenderState.destroy` and `setFragmentUniforms` stop the program
  once the state's renderer was destroyed, which SDL would read: in every build,
  where SDL looks its objects up (`SDL_HINT_INVALID_PARAM_CHECKS` at its default).
- `events.Watch.token` holds a number of the watch's own as its userdata, not
  the context's address, and a second `events.Watch.remove` of one watch stops
  the program, in every build.
- `zplatform.c.stdinc.SDL_strnstr` and `zplatform.c.stdinc.SDL_wcsnstr` return
  `?[*]u8` and `?[*]std.c.wchar_t`: the text they search need not end with a 0,
  so what they return in it need not either.

### Fixed

- The pixels of a surface over a part of a locked texture end inside the
  texture's buffer, and `surface.Surface.flip` from top to bottom moves no pixel
  beside the surface's own.
- `render.Texture.update` of an MJPG texture asks for one image of `pitch`
  bytes, as SDL reads it, not for rows, which no image was long enough for. It
  fails where SDL would decode into memory too short for the image: on a
  renderer with NV12 textures, for one without streaming access, a part of one,
  and a size whose NV12 texture cannot be locked whole.
- `render.Texture.lock` and `lockToSurface` of an MJPG texture fail: it has no
  pixels to lock.
- `surface.Surface.blit9Grid` past the edge of its target leaves a surface its
  pixels also when its RLE was turned off after a blit had encoded it.
- `render.Renderer.createGpuRenderState` fails with `error.TooLong` for a list
  longer than a fragment shader has slots, of which SDL bound nothing at any
  draw, and says so of the slot a draw's own texture takes.
- `audio.unbindStreams` given one stream twice no longer leaves its device
  locked, which stopped the device's thread and every other caller.
- `audio.Stream.putDataNoCopy` runs the context's `release` also when it fails
  with `error.TooLong`, as it says of every call.
- `audio.loadWav` and `loadWavIo` load a WAV file of no samples, as its format
  and an empty `data`, where they failed with no message.
- `dialog.showSaveFile` returns `error.InvalidUtf8` on Linux for a location
  whose file name is not UTF-8, over which libdbus ended the program.
- `events.Watch.remove` ends its own watch and no other: the old one after a
  restart no longer takes out the new watch of the same context, and two of one
  context removed inside a watch are both gone. A context is not called again
  after `remove` returns, also where a watch or the filter pushed an event.
- `events.add`, `peek`, `count` and `take` say that events are not running when
  they fail for that; the first three left the message of an earlier call.
- SDL's Wayland driver starts on Linux with libxkbcommon from 1.0 on. The build
  had SDL require a function of 1.10, so on an older one, as in Ubuntu 24.04 and
  Debian 13, SDL took X11 or no video driver.
- `gamepad.setMapping`'s doc says what SDL does: every connected joystick of the
  GUID takes the mapping, not the one joystick alone. The docs of `setMapping`
  and `gamepad.addMapping` say that a mapping of the user's stays.
- `gamepad.addMapping` and `gamepad.setMapping` refuse a mapping with nothing
  after its name, which made SDL read a byte before a memory block.
- `mouse.createAnimatedCursor` fails for no frames, as its doc says. SDL read a
  first frame through the empty list's pointer.
- `mouse.setRelativeTransform` fails while video is not running. SDL took the
  transform and forgot it as video started, so it was never called.
- `message_box.show` with no buttons shows one "OK" button and returns -1. On
  macOS SDL read the ID of a button that was not there.
- `message_box.show` fails for a button whose label is null, which ended the
  program on macOS.
- `touch.Id`'s methods never give SDL an ID that names no device. On X11 that
  ended touch input, until the devices changed, and destroyed the lock of SDL's
  touch state. Without video the methods fail, where they stopped the program.
- `time.toDateTime`'s `utc_offset` is exact on Windows. It was a second short
  east of UTC for nearly every time, so that `fromDateTime` gave another time
  back.
- `time.toDateTime` converts every time from the first whole second of `Time`'s
  range on, and refuses one before that. On Linux and macOS a time in the first
  second gave a date in 2262.
- `rect.pointIn` and `rect.getEnclosingPoints` take a rectangle that reaches
  past the greatest `int`. The first stopped a safe build, and the second found
  no point in it. `getEnclosingPoints` returns `error.TooLong` for points
  further apart than an `int` counts.
- `text.stepBack` reads the last 4 bytes of the text at most. It read a whole
  run of stray continuation bytes at each step.
- `clipboard.getData` returns null on Windows for a text type when the
  clipboard holds no text, as elsewhere. Its doc and `clipboard.setData`'s say
  that Windows holds one text and one image.
- `hid.Device.getFeatureReport` stays in the caller's buffer on Linux, for a
  Valve controller over Bluetooth too. SDL read or wrote a byte past a buffer
  the report fills.
- `gpu.Device.createShader` and `createComputePipeline` fail for an entry point
  whose name is not UTF-8, and a debug label or group that is not shows as "not
  UTF-8" on macOS. Each ended the program there.
- `gpu.Device.createComputePipeline` fails for SPIR-V code with no entry point.
- `gpu.Device.createGraphicsPipeline` fails on Direct3D 12 for vertex buffers
  listed out of order where that gives an attribute the wrong input rate. SDL
  drew with that rate.

## [0.2.1] - 2026-12-24

### Fixed

- A first build for Linux fetches mesa's headers from Debian's copy of the same
  version: gitlab.freedesktop.org refuses requests for archives of mesa, so the
  build stopped there. The files and their hashes are the same.

## [0.2.0] - 2026-12-24

### Breaking

- `Texture.lock` and `lockToSurface` hand out a planar YUV image only when the
  renderer's buffer holds all its planes, and fail otherwise: on Vulkan
  always, on Direct3D for `p010` and odd sizes, and for a `p010` of an odd
  width. A row of a locked packed YUV texture ends at its last pixel.
- `Texture.lock` fails for an area with no pixels, and `Texture.lockToSurface`
  for one that misses the texture.
- `Texture.update` and `updateNv` fail for an area that starts at an odd `x` or
  `y` of an `nv12`, `nv21` or `p010` texture, and `update` at an odd `x` of a
  `yuy2`, `uyvy` or `yvyu` one, between the pixels of a chroma pair.
- `render.updateLen` for `p010`, and the length `Texture.updateNv` asks of the
  UV plane, count the UV rows at the pitch rounded up to a whole pair, as some
  renderers read them.
- `render.updateLen` counts rows with no gap between them for a pitch below a
  pixel, as OpenGL reads them.
- `Texture.updateNv` fails on the Direct3D 12 renderer for an area of an odd
  width or height whose Y plane ends before the next even one.
- `gpu.VertexInputState.init` fails with `error.TooLong` past 16 buffers or 16
  attributes, and `gpu.GraphicsPipelineTargetInfo.init` past 8 color targets.
- `gpu.Device.createShader`, `createComputePipeline` and
  `createGraphicsPipeline` stop the program, in every build, for a count or a
  vertex buffer slot past SDL's limits. On Direct3D 12 `createGraphicsPipeline`
  fails for an attribute whose `buffer_slot` is no index into the list of
  vertex buffers.
- No blit draws into a YUV or MJPG surface: `Surface.blitScaled` and
  `blitUncheckedScaled` fail as the others do, also from one of the same
  format. `stretch` draws into one, and fails for a `dst_rect` that is not in
  it, that is a part of a planar surface, or that takes one of the two pixels
  of a packed one that share their color.
- `Surface.flip(.vertical)` fails for a planar YUV surface and for MJPG.
- `joystick.Id.getName` and `gamepad.getNameForId` return an `OwnedString`,
  which the caller frees with `deinit`. SDL keeps one string for all threads
  and frees it when the name changes.
- `Properties.getString`, and `get` with a `_STRING` name, give the default for
  a property that holds a number or a float. `getNumber` and `getFloat` read
  those.
- `video.Window.setTitle`, `video.createWindow`,
  `render.createWindowAndRenderer`, `message_box.show` and
  `message_box.showSimple`, and `dialog.showOpenFile`, `dialog.showSaveFile` and
  `dialog.showOpenFolder` fail with `error.InvalidUtf8` for a title, a message
  or a label that is not UTF-8, on every system, and the dialogs on macOS for
  such a location. `dialog.ShowError` and `dialog.FolderError` hold it. AppKit
  ended the program for such text.
- `clipboard.setText` and `clipboard.setPrimarySelectionText` fail with
  `error.InvalidUtf8` for text that is not UTF-8, on every system, and
  `clipboard.setData` on macOS for such text offered alone, and on every system
  for a MIME type that is not UTF-8. Their errors are `clipboard.TextError`. A
  `text/uri-list` that is not UTF-8 is not given on macOS, and `hasData` and
  `getData` find nothing under a type that is not. macOS ended the program for
  each.

### Fixed

- `GpuRenderState.setFragmentUniforms` fails with `error.TooLong` for more than
  `gpu.uniform_buffer_size` bytes, and for a slot a fragment shader does not
  have.
- `Texture.update` of a `yv12` or `iyuv` area that starts at an odd `y` puts
  both chroma planes in their rows on Direct3D 9.
- The documentation of `Renderer.destroy` and `Window.destroy` says that a
  renderer is still to be destroyed after its window.
- `clipboard.setData` puts the provider's text on the clipboard of macOS when
  text is all it offers. The provider is asked for it before `setData`
  returns, and the text stays there after the program has ended.
- A `clipboard.setData` context is not used once its `cleanup` has run, also
  when macOS asks for the data after video quit. A `text/uri-list` needs no
  zero byte behind it, and an offer made in a `cleanup` fails.
- `message_box.show` returns the ID of the button Escape presses when the box
  is closed on Linux too.
- `Surface.flip(.horizontal_and_vertical)` moves no pixel where it fails, and
  `flip(.none)` succeeds.
- `Surface.flip`, `fillRect`, `fillRects`, `clear` and `premultiplyAlpha`
  change an RLE-encoded surface, and the next blit from it draws the change.
  `getPixels` is null for one, also where the pixels are the caller's.
- `Surface.blitScaled` and `blit9Grid` draw from an RLE-encoded surface where
  the clip rectangle cuts them, and leave it its pixels.
- `Surface.savePng` and `savePngIo` save an RLE-encoded surface, and
  `Surface.convert` takes one to a YUV format.
- `Surface.blitScaled`, `blitUncheckedScaled`, `blitTiled`, `blit9Grid`,
  `stretch` and `scale` read nothing outside the caller's pixels where they
  scale a part one pixel wide linearly.
- The documentation of `Surface.setColorKey`, `scale` and the scaled blits says
  which of them draw the pixels of a color key.
- `mouse.createColorCursor`, `createAnimatedCursor` and `Window.setIcon` give
  SDL a copy of a surface with RLE on, and of an alternate image with it, whose
  pixels Windows, X11 and Wayland could not read once a blit had encoded it.
  An alternate image over the caller's memory is copied too: SDL reads it
  again after the call.
- The documentation of `mouse.createColorCursor` says that Windows keeps the
  surface and reads it again, and that of `render.createSoftwareRenderer` that
  its surface must have RLE off.
- `Surface.blitTiled` draws a scaled tile of which less than one source pixel
  is left at the right or the bottom.
- Every blit from a YUV or MJPG surface draws its picture, by the surface's
  color and alpha modulation and its blend mode.
- `Surface.blitUnchecked`, `blitUncheckedScaled` and `stretch` draw nothing
  for an empty rectangle, and `blitTiled` nothing from a surface without width
  or height. `Surface.createFrom` gives a surface of no pixels none, as
  `create` does.
- On Windows, `IoStream.read` with a buffer under 1,024 bytes returns all of
  a pipe's bytes, a process's output among them, where the last ones could be
  dropped before `error.NotReady` or the end. `iostream.loadFileIo` and
  `Process.read` after such a read return all that is left.
- On Windows, `IoStream.readInt` past the last bytes of a file is
  `error.EndOfStream`, not `error.SdlFailed`.
- `hid.Device.sendFeatureReport`, `getFeatureReport` and `getInputReport` stop
  the program for an empty buffer, which has no room for the report ID.
- `hid.Device.getDeviceInfo` returns the same info on every call for a device,
  valid until it closes, and no longer leaks its strings on a second call.
- `joystick.attachVirtual` refuses more than 255 axes, buttons, trackballs or
  hats with `error.TooLong`: SDL's update of such a joystick would not end.
- The docs of `joystick.getJoysticks` and `gamepad.getGamepads` say that the
  list is empty while joysticks are not running, which is no failure.
- The doc of a stream's `getProperties` says that
  `SDL_PROP_AUDIOSTREAM_AUTO_CLEANUP_BOOLEAN` keeps only a `Stream` when
  audio quits, never a `DeviceStream`.
- `Gamepad.getName` of a gamepad unplugged under its handle returns its
  joystick's name. It no longer reads the name of a mapping that `addMapping`,
  `setMapping` or a mapping file has replaced since.
- A group of properties and a copy of it share no memory, whatever was read
  from either: each ends on its own, and so does the caller's `props` after a
  creation function has read it.
- `assert.report` keeps one record for each place it is called from, also where
  two places have the same condition.
- `Properties.setOwnedPointer`'s doc says when the cleanup runs with the
  group's lock held, and what it must not do then.
- `Properties.getNumber`'s doc says that a float is rounded to the nearest
  whole number.
- The docs of `hints.getBoolean` and `Properties.getBoolean` give SDL's whole
  rule for text: false when it starts with "0" or is "false", the default when
  it is empty, true otherwise.
- `hints.reset` succeeds for a hint that was never set, and fails only for an
  empty name.
- `events.Filter.remove` may come after events have stopped, as with a `defer`
  written before `init`'s.
- `events.Watch.remove` inside the event filter ends the watch at once: it is
  not called for the event the filter passes, and the others see that event
  once. The doc says how long a context must live when a watch or the filter
  pushes an event.

## [0.1.0] - 2026-12-23

### Added

- SDL 3.4.22 built from source for Linux (x86_64 and aarch64), macOS (aarch64
  and x86_64) and Windows (x86_64 and aarch64, gnu; x86_64 msvc on a Windows
  host), with every driver SDL supports on each and no options for them.
- `docs/linux-config.md`, each define of SDL's configuration on Linux with its
  value and the commands of SDL's CMake that set it. For a glibc older than
  Zig's default of 2.31, SDL is configured without the functions it lacks.
- `zplatform.c`, every function, type and constant SDL exports, declared by
  hand and checked against SDL's own header at compile time.
- The first API subsystems, over `SDL_init.h`, `SDL_hints.h`,
  `SDL_properties.h`, `SDL_error.h`, `SDL_log.h`, `SDL_version.h`,
  `SDL_assert.h`, `SDL_guid.h`, `SDL_platform.h`, `SDL_timer.h` and
  `SDL_time.h`: `zplatform.init`, `hints`, `properties`, `log`, `version`,
  `assert`, `guid`, `platform`, `timer` and `time`, with `setError`,
  `clearError` and `outOfMemory` in `zplatform.errors`. `timer.add`
  fails with `error.MainNotReady` before `zplatform.init` or `app.setMainReady`.
- One shape for each kind of call. An object with options is created by one
  function with one options struct (`video.createWindow(.{ .title = "a", .width = 640,
  .height = 480 })`), whose `props` takes the SDL properties it does not type
  and is never written. `Error` is `error.SdlFailed` alone, and any other error
  is in the signature of the function that returns it. Waits take a
  `std.Io.Timeout`, spans are `std.Io.Duration`, counts and indices are
  `usize`, a callback's context is the last parameter, and a stream is closed
  only by who opened it.
- A test holds each options struct to every creation property SDL has, so a
  property a later SDL adds is typed or listed, never missed.
- The ABI check proves each typed ID, flag word, enum and time unit of the
  API against its raw twin, value for value and bit for bit.
- The coverage check refuses a `wrapped` verdict that no API source calls,
  a call to a main-thread function with no main-thread assertion before it,
  and a signature that names `TooLong` or `NotSupported` where the body can
  return neither.
- Pixels, rectangles, blend modes, surfaces and the clipboard, over
  `SDL_pixels.h`, `SDL_rect.h`, `SDL_blendmode.h`, `SDL_surface.h` and
  `SDL_clipboard.h`: `zplatform.pixels`, `rect`, `blend_mode`, `surface` and
  `clipboard`. Surfaces are a handle type, `*surface.Surface`; a blit between
  two existing surfaces, a fill and pixel mapping allocate nothing. A
  clipboard provider's `cleanup` runs exactly once per `setData`, also when
  SDL refuses the offer. BMP and PNG images load from and save to a file or an
  `*iostream.IoStream`, and a PNG save fails unless all of it was written.
- Raw verdicts name their replacement in a `.by` field: a `std.` path or one
  of Zig's builtins for `std`, and for `superseded` a `zplatform.` path the
  coverage check resolves in the API sources, refusing a name that does not
  exist or is not `pub`.
- Video and message boxes, over `SDL_video.h` and `SDL_messagebox.h`:
  `zplatform.video` (windows as `*video.Window`, displays as
  `video.DisplayId`, display modes, the screen saver, the drivers, the
  system theme) with `video.gl` and `video.egl`, and
  `zplatform.message_box`. A window's size, display scale and flags
  allocate nothing; its size in pixels and pixel density allocate on
  drivers that do not report the pixel size themselves, as a test pins.
- The ABI check proves struct mirrors: an extern struct that declares its raw
  twin as `Raw` and matches it field for field, with typed fields
  (`video.DisplayMode`, `message_box.Button`), a flag word nested at bit 0 of
  another (`haptic.Features.effects`), and the second integer type SDL spells
  a value with (`usb.VendorId` is SDL's `Uint16` and HIDAPI's
  `unsigned short`).
- A callback handler may take an API handle (`?*video.Window`) where SDL
  passes its pointer.
- Events and input, over `SDL_events.h`, `SDL_keyboard.h`,
  `SDL_scancode.h`, `SDL_keycode.h`, `SDL_mouse.h`, `SDL_touch.h` and
  `SDL_pen.h`: `zplatform.events`, `keyboard`, `mouse`, `touch` and `pen`.
  An `events.Event` is SDL's `SDL_Event` read in place, its payloads typed
  (window, display, keyboard, mouse, pen, touch and device IDs, scancodes,
  keycodes, modifiers, button flags, timestamps); `Event.kind` switches on
  every type SDL names, with the app's own types as `user` and unknown ones
  as `other`. `events.drain` pumps once and takes every event queued by
  then, a buffer at a time under one queue lock each, and leaves what a
  handler pushes for the next frame; it allocates nothing, as tests pin. Input method
  composition and candidates read as text, a selection in code points and
  bytes, and a candidate list. Event filters, watches and the mouse motion
  transform are stored callbacks with tokens. `events.push` returns
  `error.Filtered` when a filter or watch drops the event, apart from a
  push SDL could not queue.
- `zplatform.app`, over `SDL_main.h`: `app.run(App, args)` runs an app as
  SDL's main callbacks and returns a callback's error after `quit`;
  `app.runMain` and `app.exportMain` are the platform entry points for iOS,
  tvOS and Android, where `zplatform.init` returns `error.MainNotReady` until one
  has run. `app.setMainReady` is for a program that enters some other way, or
  that uses threads, timers, asynchronous I/O, HIDAPI or file dialogs without
  starting SDL.
- `error.Recoverable` names display removal, display mode changes, a
  window's pixel size change (its surface is invalid) and a window's
  destruction, beside the device and renderer states.
- The ABI check proves union mirrors (`events.Event` against `SDL_Event`),
  and struct mirror fields that are aegis scalars or API handles.
- The 2D renderer, over `SDL_render.h`: `zplatform.render`, with
  `*render.Renderer` and `*render.Texture` handles. Renderers on a window, on
  a surface (software), over a GPU device (`*gpu.Device`), or with a window in
  one call; points, lines and rectangles as slices; every texture copy;
  geometry from `render.Vertex` slices, and from attributes in the caller's
  own vertex layout (`renderGeometryRaw`); debug text formatted by Zig;
  textures created, updated (also YUV and NV planes), locked as a pixel slice
  or a surface, modulated and scaled; read-back as an owned surface. Every
  caller buffer is bounded before SDL reads it. A GPU render state takes the
  GPU API's shaders, textures and buffers, and carries the thread that created
  it and checks it. A steady frame on the software renderer allocates nothing;
  the calls SDL allocates in on every frame are named and pinned by tests.
- `zig build check-test-setup`, run as one of preflight's extra checks:
  every test begins with `try headless.setUp();` or
  `try headless.requireSeam();`.
- CI runs the test suite for `x86_64-windows-msvc` on a Windows host, and
  checks there that SDL and the program share one C runtime.
- `zig build check-c-enums`, another of them: the raw layer's C enums have
  the integer the target's C compiler gives them, `int` on the msvc ABI and
  `unsigned int` elsewhere for an enum with no negative value.
- The README, whose Zig blocks are regions of the programs in `examples/`
  (a window with its renderer and event loop, text input with an input
  method, properties, the raw layer, the memory seam), each built and run on
  SDL's dummy drivers; preflight's snippets check holds the two the same.
- `zig build coverage-table` prints the coverage tally by group of headers,
  the README's table, which the snippets check compares; the coverage check
  refuses a header that declares functions and is in no group. All of the 1,270
  names SDL exports have a verdict: 1,105 are wrapped, 107 are left to Zig
  itself and 57 to another wrapper, and `JNI_OnLoad` is exempt. Of those
  wrapped, 18 exist only on Android, iOS or GDK, which the check proves from
  SDL's source.
- Death tests of the caller-buffer contracts (`surface.Surface.createFrom`,
  `surface.convertPixels`, the unchecked blits, `Texture.update` and
  `updateYuv`, `Texture.lock`, `renderGeometryRaw`): each stops the process
  with its message in Debug, ReleaseSafe and ReleaseFast, and a call at its
  bound runs through.
- `zig build bench`: `bench/dynapi.zig` measures what SDL's dynamic API
  costs a call, its public name against its implementation called
  directly; `docs/frame.md` states the result.
- `zig build abi-drift` (`ci/abi_drift.zig`), run nightly: nine kinds of
  drift, each made in a scratch copy of one raw file, must each be refused
  by the ABI check with a message naming the declaration.
- The consumer check runs the consumer it builds: a window on the dummy
  driver, a frame drawn with the software renderer and read back, and an
  event pushed and polled.
- CI compiles `x86_64-linux-musl` and `aarch64-linux-musl` in the release
  tier and runs the test suite on both in the nightly tier.
- `docs/threading.md`, `docs/coverage.md` and `docs/testing.md`.
- Joysticks and gamepads, over `SDL_joystick.h` and `SDL_gamepad.h`:
  `zplatform.joystick` (`Id`, `*Joystick`, virtual joysticks with
  their callbacks as a context's methods, the joystick lock) and
  `zplatform.gamepad` (`*Gamepad`, its buttons, axes, touchpads, sensors and
  mappings). A device unplugged under an open handle makes its calls return
  `error.Disconnected`. USB vendor and product IDs are typed
  (`joystick.VendorId`, `joystick.ProductId`), the same types as `hid`'s. A
  frame's update and its reads of axes, buttons and hats allocate nothing, as
  tests pin. An axis, button or hat is named by a `usize`, so SDL never
  gets a negative index, which it would read before its arrays for.
  `gamepad.reloadMappings` with a gamepad open returns `error.GamepadsOpen`
  without calling SDL, which would free the mapping the open gamepad reads its
  name and mapping from (UPSTREAM.md); the remedy is close, reload, reopen.
  `gamepad.addMappingsFromIo` and `addMappingsFromFile` read the whole text
  first and add no mapping when it cannot be read to its end.
- Haptics, over `SDL_haptic.h`: `zplatform.haptic` (`Id`, `Haptic`,
  bound to the thread that opened it; `Features` and `EffectTypes` as
  flag words; each effect kind as a typed literal of `Effect`; gain,
  autocenter, pause and `unpause`, and rumble). A haptic device removed
  under an open handle has no event of its own: its calls fail with
  `SdlFailed`.
- Sensors, over `SDL_sensor.h`: `zplatform.sensor` (`Id`,
  `Type`, `*Sensor`, `getData` into a caller's slice, which
  allocates nothing).
- HIDAPI, over `SDL_hidapi.h`: `zplatform.hid` (`init` and `exit`,
  `enumerate` returning a `DeviceList` freed by `SDL_hid_free_enumeration`,
  `Device` with its reads, writes, reports and strings, `wideToUtf8` for
  HIDAPI's `wchar_t` strings). `exit` without an `init` of the program's
  own, and enumerating or opening before any `init`, stop the program in
  every build. `hid.init` fails with `error.MainNotReady` before `zplatform.init`
  or `app.setMainReady`.
- Audio, over `SDL_audio.h`: `zplatform.audio` (`DeviceId` with the
  default devices and the per-device queries, `Device` opened from one, with
  pause, `unpause`, gain, binding and a postmix callback; `*Stream` with its
  formats, frequency ratio, gain, channel maps, data put and got as bytes or
  typed samples, planar puts, no-copy puts with a release callback, its lock,
  and get and put callbacks run on SDL's audio thread; `openDeviceStream`,
  which returns a `*DeviceStream`: the same functions, but no `unbind`, and
  the binding functions do not take it, so unbinding it or binding it
  elsewhere, which SDL gets wrong (UPSTREAM.md), does not compile; binding a
  stream that is bound already, or listing one twice, returns
  `error.AlreadyBound` before SDL is called; `Format` and `Spec`
  mirrors; WAV loading from a file or an `*iostream.IoStream`, mixing and
  conversion into `Owned` buffers). Feeding a stream each frame allocates
  nothing once warmed up, bound to a device or not, as tests pin; the puts
  that allocate are in docs/frame.md. Typed samples of another type than the
  stream's format stop the program in safe builds (in every build for a planar
  put, and for a mix whose destination is short of its source).
- Cameras, over `SDL_camera.h`: `zplatform.camera` (`Id`, its
  supported formats as one `Owned` list, `*Camera` with its permission
  state and format, `acquireFrame` returning a `Frame` released with
  `release`, `Spec`, `Position` and `PermissionState` mirrors).
- Event payloads hold the API's types: a hat event's `value` is a
  `joystick.Hat`, a battery event's `state` a `joystick.PowerState`, a gamepad
  sensor event's `sensor` a `sensor.Type`, and the device events'
  `which` the typed IDs. A gamepad axis or button
  event reads its byte as a `gamepad.Axis` or `gamepad.Button` through
  `getAxis` and `getButton`. `joystick.PowerState`, the same type as
  `power.State`, is open (non-exhaustive), since a battery event may hold
  a state SDL does not name.
- The GPU API, over `SDL_gpu.h`: `zplatform.gpu` (driver queries,
  `supports`, `createDevice` with every option typed in
  `DeviceOptions`; `*Device` with its queries, the six `create*`
  calls over extern mirrors of SDL's create-info structs, generic `release`
  and `setName`, `mapTransferBuffer` as a typed slice, window claims,
  swapchain parameters, fences and `waitForIdle`; `CommandBuffer` with uniform
  pushes, debug groups and labels, the swapchain acquire returning an optional
  `SwapchainTexture`, submit with or without a fence, cancel, blit and
  mipmaps; `RenderPass`, `ComputePass` and `CopyPass` with every bind, draw,
  dispatch, upload, download and copy; the texture format helpers). Every
  struct passes by pointer straight to SDL, and every recording call compiles
  to the one call into SDL in ReleaseFast (docs/frame.md). A bind past its
  stage's slots, including a first slot that would wrap SDL's own check, and a
  uniform push longer than 32,768 bytes stop the program in every build; SDL
  would write past its arrays or its uniform buffer (UPSTREAM.md). A command
  buffer and its passes are bound to the acquiring thread. A lost device is
  `error.SdlFailed` where the backend reports it; no swapchain texture this
  frame is null. `DeviceOptions` leaves debug mode off unless asked, where
  SDL's own default is on. The steady frame, unfenced, fenced and presenting,
  allocates nothing on Metal, as tests pin; its locks are in docs/frame.md.
- Vulkan, over `SDL_vulkan.h`: `zplatform.vulkan` (loader, the instance
  extensions as SDL's array, `vkGetInstanceProcAddr`, surfaces and
  presentation support, false with no loader loaded, with SDL's own Vulkan
  types).
- Metal, over `SDL_metal.h`: `zplatform.metal` (`createView`, `View.getLayer`,
  `View.destroy`).
- `zig build gpu-warp`: a program over the GPU API that clears and reads back
  a texture on SDL's Direct3D 12 backend, on WARP, run on a Windows host.
- `zig build gpu-vulkan`: the GPU and Vulkan tests on SDL's Vulkan backend over
  SwiftShader, a software driver fetched only for this step
  (`-Dvulkan-driver=swiftshader`), or over a driver of the machine's
  (`-Dvulkan-driver=<path>`).
- I/O streams, over `SDL_iostream.h`: `zplatform.iostream`, with
  `*iostream.IoStream` over files, memory, growing memory and the app's own
  sources, typed reads and writes in either byte order, whole files loaded
  and saved, and a `std.Io.Reader` and `std.Io.Writer` over any stream. A
  read tells the end, a stream that is not ready and a failure apart, and a
  save reports every short write and failed close, which SDL's own
  `SDL_SaveFile` can report as success.
- Asynchronous file I/O, child processes and shared libraries, over
  `SDL_asyncio.h`, `SDL_process.h` and `SDL_loadso.h`: `zplatform.asyncio`,
  `process` and `loadso`. An async file's tasks all go to the queue it was
  opened on, a use after its close stops the program, and each outcome is a
  union by task. Processes start one at a time, so that none inherits
  another's pipes. `asyncio.Queue.create` fails with `error.MainNotReady`
  before `zplatform.init` or `app.setMainReady`. A process's exit tells a code from
  a signal and from one SDL cannot read, and its reading, waiting, stopping
  and freeing check their thread in safe builds.
- Files, storage and dialogs, over `SDL_filesystem.h`, `SDL_storage.h` and
  `SDL_dialog.h`: `zplatform.filesystem`, `storage` and `dialog`. The
  program's and the user's folders, with who frees each path in its type;
  paths' information, creation, removal, renaming and copying; enumeration
  that returns the callback's own error; globs as one owned list. Storages as
  `*storage.Storage`, for the program's files, the user's saves, a directory,
  or a context of the app's own (`storage.open`). File dialogs whose answer is
  a `dialog.Selection`, and which fail with `error.MainNotReady` before
  `zplatform.init` or `app.setMainReady`. SDL's quiet failures are errors: a file
  copied onto itself, a read of the wrong length, a case-insensitive glob SDL
  would read out of bounds for, and an empty dialog filter. `Window.destroy`
  stops the program for a window a file dialog still has as its parent.
- Threads and locks, over `SDL_thread.h`, `SDL_mutex.h` and `SDL_atomic.h`:
  `zplatform.thread` (threads SDL tracks, priorities, and `Tls` slots whose
  values clean themselves up), `zplatform.mutex` (recursive mutexes,
  reader-writer locks, semaphores, condition variables and `InitState`) and
  `zplatform.atomic` (a spinlock and the memory barriers). Destroying a lock
  another thread holds, waiting on a thread SDL finds ended and re-entering an
  unfinished `InitState` stop the program in every build. `thread.create`
  fails with `error.MainNotReady` before `zplatform.init` or `app.setMainReady`.
  SDL's atomic integers and pointers stay raw: `std.atomic.Value` does their
  job.
- Environment variables, text encodings, sorting and SDL's allocator, over the
  allocation, environment, iconv and sort functions of `SDL_stdinc.h`:
  `zplatform.environment`, `iconv` and `sort`, and `memory.allocator`,
  `calloc` and `getNumAllocations`. A sort whose order would send SDL outside
  the array stops the program, and so does an iconv converter used after its
  close. `memory.set` refuses `memory.allocator` with `error.UsesSdl`;
  `memory.installed` is false, and `memory.reset` refuses, when other code has
  replaced SDL's memory functions since `set`.
- Text, over `SDL_stdinc.h`'s string functions: `zplatform.text` steps through
  UTF-8 in both directions, orders and searches without regard to case by
  Unicode's full folding, copies and formats into fixed buffers without
  cutting a character, converts to C's wide characters, and reads numbers from
  the start of a text, with an error for none and for an integer out of range.
- Random numbers and math, over part of `SDL_stdinc.h`: `zplatform.random`
  (`random.State`, a generator of the caller's own in SDL's sequence, and
  SDL's own through `srand`, `rand`, `randf` and `randBits`) and
  `zplatform.math` (`pow`, `scalbn`, `modf` and their `f32` twins, where std's
  results differ). The other 60 functions of its math, character classes and
  checksums have a `std` verdict, and a test runs each beside its replacement.
- The system, the processor, power, locales and URLs, over `SDL_system.h`,
  `SDL_cpuinfo.h`, `SDL_power.h`, `SDL_locale.h` and `SDL_misc.h`:
  `zplatform.system` (the sandbox, hooks on Windows messages and X11 events,
  the Direct3D 9 and DXGI adapter of a display, Linux thread priorities and
  the calls of an iOS app delegate), `cpu_info`, `power`, `locale` and `misc`.
  What one system has fails with `error.NotSupported` on the others.
  `misc.openUrl` refuses text that is not safe to hand to the system, such as
  a path.
- What only Android, iOS or Microsoft's GDK has, over the rest of
  `SDL_system.h`: `zplatform.system.android`, `ios` and `gdk`. A call compiled
  for another target is a compile error that says where the function exists.
  They are compiled for each platform and compared with SDL's header, and have
  never run: the package builds SDL for none of the three.
- Trays, over `SDL_tray.h`: `zplatform.tray` (`Tray`, `Menu`, `Entry`), with
  buttons, checkboxes, submenus and separators. A handle used after its tray
  or entry ended stops the program in every build. A button can be disabled on
  macOS, and `Entry.getEnabled` is right on Windows, where SDL's own functions
  are not.

[Unreleased]: https://github.com/pedronaugusto/zplatform/commits/main
