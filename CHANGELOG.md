# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html); before
1.0 the minor is the breaking one.

## [Unreleased]

### Added

- Joysticks and gamepads, over `SDL_joystick.h` and `SDL_gamepad.h`:
  `zplatform.joystick` (`JoystickId`, `*Joystick`, virtual joysticks with
  their callbacks as a context's methods, the joystick lock) and
  `zplatform.gamepad` (`*Gamepad`, its buttons, axes, touchpads, sensors
  and mappings). A device unplugged under an open handle makes its calls
  return `error.Disconnected`. USB vendor and product IDs are typed
  (`joystick.VendorId`, `joystick.ProductId`). A frame's update and its reads of axes,
  buttons and hats allocate nothing, as tests pin. A negative joystick
  index stops the program in every build, and so does
  `gamepad.reloadMappings` with a gamepad open: SDL would free the
  mapping the open gamepad reads its name and mapping from (UPSTREAM.md).
- Haptics, over `SDL_haptic.h`: `zplatform.haptic` (`HapticId`, `Haptic`,
  bound to the thread that opened it; `Features` and `EffectTypes` as
  flag words; each effect kind as a typed literal of `Effect`; gain,
  autocenter, pause and `unpause`, and rumble). A haptic device removed
  under an open handle has no event of its own: its calls fail with
  `SdlFailed`.
- Sensors, over `SDL_sensor.h`: `zplatform.sensor` (`SensorId`,
  `SensorType`, `*Sensor`, `getData` into a caller's slice, which
  allocates nothing).
- HIDAPI, over `SDL_hidapi.h`: `zplatform.hid` (`init` and `exit`,
  `enumerate` returning a `DeviceList` freed by `SDL_hid_free_enumeration`,
  `Device` with its reads, writes, reports and strings, `wideToUtf8` for
  HIDAPI's `wchar_t` strings). `exit` without an `init` of the program's
  own, and enumerating or opening before any `init`, stop the program in
  every build.
- Audio, over `SDL_audio.h`: `zplatform.audio` (`AudioDeviceId` with the
  default devices and the per-device queries, `Device` opened from one,
  with pause, `unpause`, gain, binding and a postmix callback; `*Stream`
  with its formats, frequency ratio, gain, channel maps, data put and got
  as bytes or typed samples, planar puts, no-copy puts with a release
  callback, its lock, and get and put callbacks run on SDL's audio thread;
  `openDeviceStream`; `AudioFormat` and `AudioSpec` mirrors; WAV loading,
  mixing and conversion into `Owned` buffers). Feeding a stream each frame
  allocates nothing once warmed up, bound to a device or not, as tests
  pin; the puts that allocate are in docs/frame.md. Typed samples of
  another type than the stream's format stop the program in safe builds
  (in every build for a planar put, and for a mix whose destination is
  short of its source).
- Cameras, over `SDL_camera.h`: `zplatform.camera` (`CameraId`, its
  supported formats as one `Owned` list, `*Camera` with its permission
  state and format, `acquireFrame` returning a `Frame` released with
  `release`, `CameraSpec`, `Position` and `PermissionState` mirrors).
- `ownership.nullablePointers` and `ownership.writableCounted`.

### Changed

- `events.JoystickId` is `joystick.JoystickId`, which `events` re-exports.
- `events.SensorId` is `sensor.SensorId`, which `events` re-exports.
- `events.AudioDeviceId` is `audio.AudioDeviceId`, and `events.CameraId`
  `camera.CameraId`, which `events` re-exports; the audio and camera
  device events' `which` hold them.
- The test setup selects SDL's `dummy` camera driver beside `offscreen`
  video and `dummy` audio.
- The ABI check accepts a flag word nested at bit 0 of another
  (`haptic.Features.effects`).
- `ownership.bytes` takes a `*const anyopaque`.
- One pair of USB ID types, `usb.VendorId` and `usb.ProductId` over SDL's
  `Uint16`, which `joystick` and `hid` both re-export; `hid`'s own pair
  over `c_ushort` is gone. A mirror may name further raw types it crosses
  SDL as in `raw_also`, and the ABI check proves each is its `Raw` bit for
  bit on every target it compiles for (`unsigned short` and `Uint16`;
  `int` and `Sint32` for `sensor.SensorType`).
- The joystick and gamepad events hold the API's types: a hat event's
  `value` is a `joystick.Hat`, a battery event's `state` a
  `joystick.PowerState`, a gamepad sensor event's `sensor` a
  `sensor.SensorType`; a gamepad axis or button event reads its `Uint8` as
  a `gamepad.GamepadAxis` or `GamepadButton` through `getAxis` and
  `getButton`.
- `joystick.PowerState` is open (non-exhaustive), since a battery event
  may hold a state SDL does not name.

## [0.1.0] - 2026-12-20

### Added

- SDL 3.4.22 built from source for Linux (x86_64 and aarch64), macOS (aarch64
  and x86_64) and Windows (x86_64 and aarch64, gnu; x86_64 msvc on a Windows
  host), with every driver SDL supports on each and no build options.
- `zplatform.c`, every function, type and constant SDL exports, declared by
  hand and checked against SDL's own header at compile time.
- The first API subsystems, over `SDL_init.h`, `SDL_hints.h`,
  `SDL_properties.h`, `SDL_error.h`, `SDL_log.h`, `SDL_version.h`,
  `SDL_assert.h`, `SDL_guid.h`, `SDL_platform.h`, `SDL_timer.h` and
  `SDL_time.h`: `zplatform.init`, `hints`, `properties`, `log`, `version`,
  `assert`, `guid`, `platform`, `timer` and `time`, with `setError`,
  `clearError` and `outOfMemory` in `zplatform.error`.
- The ABI check proves each typed ID, flag word, enum and time unit of the
  API against its raw twin, value for value and bit for bit.
- The coverage check refuses a `wrapped` verdict that no API source calls,
  and a call to a main-thread function with no main-thread assertion before
  it.
- Pixels, rectangles, blend modes, surfaces and the clipboard, over
  `SDL_pixels.h`, `SDL_rect.h`, `SDL_blendmode.h`, `SDL_surface.h` and
  `SDL_clipboard.h`: `zplatform.pixels`, `rect`, `blend_mode`, `surface`
  and `clipboard`. Surfaces are a handle type, `*surface.Surface`; a blit
  between two existing surfaces, a fill and pixel mapping allocate nothing.
  A clipboard provider's `cleanup` runs exactly once per `setData`, also
  when SDL refuses the offer.
- `callback.view` and `callback.contextOf`, for a wrapper's adapter type
  over a caller's context; `ownership.writableBytes`, `ownership.counted`
  and `ownership.cStrings`.
- Raw verdicts name their replacement in a `.by` field: a `std.` path for
  `std`, and for `superseded` a `zplatform.` path the coverage check
  resolves in the API sources, refusing a name that does not exist or is
  not `pub`.
- Video and message boxes, over `SDL_video.h` and `SDL_messagebox.h`:
  `zplatform.video` (windows as `*video.Window`, displays as
  `video.DisplayId`, display modes, the screen saver, the drivers, the
  system theme) with `video.gl` and `video.egl`, and
  `zplatform.message_box`. A window's size, display scale and flags
  allocate nothing; its size in pixels and pixel density allocate on
  drivers that do not report the pixel size themselves, as a test pins.
- The ABI check proves struct mirrors: an extern struct that declares its
  raw twin as `Raw` and matches it field for field, with typed fields
  (`video.DisplayMode`, `message_box.Button`).
- A callback handler may take an API handle (`?*video.Window`) where SDL
  passes its pointer.
- Events and input, over `SDL_events.h`, `SDL_keyboard.h`,
  `SDL_scancode.h`, `SDL_keycode.h`, `SDL_mouse.h`, `SDL_touch.h` and
  `SDL_pen.h`: `zplatform.events`, `keyboard`, `mouse`, `touch` and `pen`.
  An `events.Event` is SDL's `SDL_Event` read in place, its payloads typed
  (window, display, keyboard, mouse, pen, touch and device IDs, scancodes,
  keycodes, modifiers, button flags, timestamps); `Event.kind` switches on
  every type SDL names, with the app's own types as `user` and unknown ones
  as `other`. `events.pollEvents` pumps once and takes a batch under one
  queue lock; polling allocates nothing, as tests pin. Input method
  composition and candidates read as text, a selection in code points and
  bytes, and a candidate list. Event filters, watches and the mouse motion
  transform are stored callbacks with tokens. `events.pushEvent` returns
  `error.Filtered` when a filter or watch drops the event, apart from a
  push SDL could not queue.
- `zplatform.app`, over `SDL_main.h`: `app.run(App, args)` runs an app as
  SDL's main callbacks and returns a callback's error after `quit`;
  `app.runMain` and `app.exportMain` are the platform entry points for iOS,
  tvOS and Android, where `init.init` now returns `error.MainNotReady`
  until one has run.
- `error.Recoverable` names display removal, display mode changes, a
  window's pixel size change (its surface is invalid) and a window's
  destruction, beside the device and renderer states.
- The ABI check proves union mirrors (`events.Event` against `SDL_Event`),
  and struct mirror fields that are aegis scalars or API handles.
- The 2D renderer, over `SDL_render.h`: `zplatform.render`, with
  `*render.Renderer` and `*render.Texture` handles. Renderers on a window,
  on a surface (software), over a GPU device, or with a window in one call;
  points, lines and rectangles as slices; every texture copy; geometry from
  `render.Vertex` slices, and from attributes in the caller's own vertex
  layout (`renderGeometryRaw`); debug text formatted by Zig; textures created,
  updated (also YUV and NV planes), locked as a pixel slice or a surface,
  modulated and scaled; read-back as an owned surface. Every caller buffer
  is bounded before SDL reads it. A GPU render state carries the thread
  that created it and checks it. A steady frame on the software renderer
  allocates nothing; the calls SDL allocates in on every frame are named
  and pinned by tests.
- `zig build check-test-setup`, run as one of preflight's extra checks:
  every test begins with `try headless.setUp();` or
  `try headless.requireSeam();`.
- The README, whose Zig blocks are regions of the programs in `examples/`
  (a window with its renderer and event loop, text input with an input
  method, properties, the raw layer, the memory seam), each built and run on
  SDL's dummy drivers; preflight's snippets check holds the two the same.
- `zig build coverage-table` prints the coverage tally by group of headers,
  the README's table, which the snippets check compares; the coverage check
  refuses a header that declares functions and is in no group.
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

### Changed

- `zplatform` no longer re-exports `thread_class`, `callback`, `ownership`
  or `mirror`, the binding's own machinery; `Owned` and `OwnedString` stay.
- `init.init` and `init.initSubSystem` return `init.InitError`, SDL's
  failure or `error.MainNotReady`, the same set on every target.

### Fixed

- `Owned` of a slice of pointers (`Owned([]const *T)`) did not compile:
  its `deinit` passed SDL_free a pointer to pointers.

[Unreleased]: https://github.com/pedronaugusto/zplatform/commits/main
