# Testing

How zplatform's tests run, and what each kind proves. Design section 11 has
the reasons.

## Running them

`bay test` runs preflight's lint and then the `test` step; `bay ci` runs the
whole gate as CI does. The `test` step holds:

- the package's tests, rooted at `src/tests.zig`, linked against the `SDL3`
  library a consumer gets;
- the death tests of the thread checks and of the caller-buffer contracts;
- the README's examples, built and run on SDL's dummy video and audio
  drivers and the software renderer;
- in Debug, the ABI check, as no mode changes what it compares: SDL's
  declarations compared while it compiles, and the macros run beside C's
  (BINDING.md, "The ABI check"). It is for the host and for the host's share
  of the other targets: a Mac checks the other macOS architecture, a Windows
  host the msvc ABI, which no other host builds, and a Linux host the rest. A
  musl target's is checked where the tests are built for it. `zig build abi`
  checks every target the host builds;
- in ReleaseSafe, the C smoke test, a C program over SDL's own API against
  an SDL built with Zig's C sanitizer (`zig build smoke` in any mode), and on
  a Mac SDL built for the other macOS architecture;
- the build's own tests: SDL's configuration on Linux and the Linux headers
  (below), the header harvester's and the ABI drift program's;
- on Linux, the checks whose result no host changes: the probes of that
  configuration built for every Linux target, and the package's tests analysed
  for the msvc ABI, where every C enum is signed. `zig build host-free` runs
  them on any host;
- one run of each benchmark with `--smoke`, which checks it works and
  measures nothing.

On an x86_64 Windows host with the Windows SDK, `-Dsuite-abi=msvc` builds and
runs the same tests for `x86_64-windows-msvc`: SDL compiled against the SDK,
the tests, the death tests and the examples. A CI job of its own does so in
Debug (`ci/workflow.json`); the ABI check for msvc stays with the Windows
host's own run. There `ci/msvc_runtime.zig` also checks that SDL and the program share
one C runtime, the static release one Zig links in every mode: no object of
SDL's asks for another, and the test program imports no C runtime DLL.

Everything in the step is built in the mode it is given, and the hosted tiers
give it all three: Debug on every host, ReleaseSafe on every host, ReleaseFast
on Linux. On a Mac or on Windows, a change is checked as the hosts together
check it by `zig build test abi host-free smoke`, in each mode.

For a target the host cannot run, each program is compiled and linked, and
not run. Zig links a program only when something asks for its file, so
`build.zig` asks (`dependOnLinked`).
Steps of their own: `check-coverage` (docs/coverage.md), `check-test-setup`
(below), `check-consumer` (a project that depends on zplatform through
`b.dependency`, built with nothing fetched and run: a window on the dummy
driver, a frame drawn and read back, an event pushed and polled),
`linux-probes` (below), `linux-config` (writes `docs/linux-config.md`),
`abi-drift` (the ABI check's mutations), `gpu-warp` (below) and `bench`.

## Headless setup

Every test reaches SDL through one process, whose memory seam must be
installed before SDL's first allocation, and whose drivers must be the
headless ones whatever the machine has. Zig runs the tests in no promised
order, so every test in `src/**/*_test.zig`, but the raw layer's and the
ABI check's, begins with

```zig
try headless.setUp();
```

or `try headless.requireSeam();` for a test that counts allocations, as its
first statement. The first call installs the memory seam over a thread-safe
allocator and sets SDL's `offscreen` video, `dummy` audio and `dummy`
camera drivers as override hints, above the environment; later calls return at once. A test
that quits SDL or resets its hints calls `headless.applyHints` before it
returns. `zig build check-test-setup` (`ci/test_setup.zig`, one of
preflight's extra checks) reads every test's first statement and refuses
any other, naming the test; a helper that calls `setUp` does not count.

The steady-state allocation tests run a path twice through
`allocation.expectNone` and fail when SDL asked the seam for memory during
the second run; the first warms SDL's lazy state up.

## Death tests

A check that stops the process cannot be tested in it.
`src/testing/thread_death.zig` and `src/testing/buffer_death.zig` are
programs that run each case in a child of their own, by name, and judge how
the child ended: stopped with the check's message, or exited cleanly.

- The thread checks must stop a main-thread call made off the main thread,
  and a bound object used off its thread, in Debug and ReleaseSafe, and let
  both run in ReleaseFast, where they are compiled out. The joystick lock
  and an audio stream's lock released off their thread are cases only
  where the check is on: without it, SDL's own assertion fires and its
  prompt waits on the main thread, which is joining the caller, so the
  child never ends.
- The caller-buffer contracts are aegis invariants, on in every build, so
  each must stop its short-buffer case in all three modes, and its case at
  the bound must run through. HIDAPI's reference rules (an `exit` with no
  `init` of the program's own, an `enumerate` or `open` before any `init`)
  and a custom haptic effect's samples are cases of the same program, and
  so is `gamepad.reloadMappings` with a gamepad open (once open, and once
  opened twice and closed once), beside a reload with every gamepad closed
  that must run through. So are the audio contracts: `audio.mix` with a
  destination shorter than its source, and `Stream.putPlanarSamples` with
  a channel short of `samples` or samples of another type than the
  stream's input, each beside a case at the bound. `Stream.putSamples`
  with samples of another type is the one check that is not an
  invariant: its case must stop the child in Debug and ReleaseSafe and
  run through in ReleaseFast.
- One case pins the SDL behaviour a contract guards against, so that an
  upstream fix shows: `gamepad-reload-raw-reads-freed` installs a memory
  seam whose allocator fills each block SDL frees with `0xdd` (ending in
  one 0) and never reuses it, reloads through the raw layer with a gamepad
  open, and stops when the gamepad's name reads back as the pattern. The
  same seam, in the closed-reload case, shows the sanctioned path reads no
  freed memory.

## D3D12 on WARP

Hosted Windows runners have no GPU: DXGI lists only the "Microsoft Basic
Render Driver" (WARP). `zig build gpu-warp` builds
`src/testing/gpu_warp.zig` for the target and runs it on a Windows host; on
any other host it compiles it. The program uses `zplatform.c` alone and:

- forces SDL's `direct3d12` GPU driver by name, with debug mode off and
  DXIL shaders, on the `offscreen` video driver;
- prints the driver, the adapter (`SDL_PROP_GPU_DEVICE_NAME_STRING`), its
  driver version and the shader formats, and SDL's GPU log at verbose;
- clears a 4x4 `R8G8B8A8_UNORM` colour target in a render pass (load op
  clear, no shaders), downloads it to a transfer buffer in a copy pass,
  submits and waits on the fence;
- checks that each of the 16 pixels is the clear colour, whose channels are
  different multiples of 1/255, so the bytes are exact and a swapped channel
  order fails.

It exits 2 when SDL refuses the driver (`SDL_GPUSupportsProperties` fails;
`D3D12_PrepareDriver`'s reasons are in the log above), 1 on any other
failure with `SDL_GetError`, and 0 when every pixel is right. The release
tier runs it as the declared job "D3D12 on WARP" on `windows-latest`
(`ci/workflow.json`; a release job also runs nightly). It is awaiting its
first run: until a hosted run passes, nothing has shown that SDL's D3D12
backend renders on WARP.

## The Linux headers

SDL's Linux build needs 20 headers that upstream projects write when they
are configured or built (glib's `glibconfig.h`, D-Bus's `dbus-arch-deps.h`,
PipeWire's `version.h` and the like). zplatform's build writes them from the
pinned sources, with the target's values. In this release neither they nor
`SDL_build_config.h` are compared with upstream's own configure output. What
stands behind them:

- SDL's C sources compile with them for each Linux target, x86_64 and
  aarch64, glibc and musl, in the cross job;
- the whole test suite runs, on the SDL built with them, on hosted Linux
  runners: x86_64 in every tier, aarch64 in the nightly;
- `build/linux/configured_test.zig` checks, on any host, that the build
  configures exactly the 20 that `build/linux/headers.zig` lists, and compares
  them with the upstream files they are made from;
- `build/linux/config_test.zig` compares `SDL_build_config.h`'s table with SDL's
  template and with the commands of SDL's CMake;
- the `linux-probes` step compiles and links, for each Linux target, a program
  that uses what the table says the target has, and compares what the headers
  say of the compiler and the libc with Zig's.

A wrong value that still compiles, in a driver no headless test starts (X11,
Wayland, the audio servers), could pass all of these. `docs/linux-config.md`
says what each test compares, and what none does.

## Seeds

preflight's test runner shuffles the tests and prints its seed when a run
fails: `PREFLIGHT_TEST_SEED=<seed>` repeats that order. The ABI check's
macro comparisons draw their arguments from a fixed seed in
`src/testing/abi_macros_test.zig`, so every run calls each macro with the same
arguments.

## What is not tested

There are no fuzz targets yet: SDL's parsers (BMP, PNG, WAV, gamepad
mappings) get theirs with the API that takes their input. The memory seam
counts SDL's allocations but does not fail them, so SDL's handling of an
allocation failure is not exercised yet. An open camera has no test:
SDL has no virtual camera, and its dummy camera driver lists none and opens
none, so the camera tests cover the mirrors, the drivers and each call's
refusal with no camera; opening one, its permission, its format and its
frames need hardware. Audio runs on SDL's `dummy` driver (playback that
discards, recording that gives silence) and its `disk` driver (playback
written to a file and read back, recording read from one); a device
removed while open, and a device's format changing, have no headless
trigger and are not tested. Joysticks and gamepads are tested through
SDL's virtual driver alone: the IOKit, GameController and HIDAPI drivers,
rumble on a real device, Apple's symbol names and Steam handles need
hardware. Haptics, sensors and HIDAPI have no virtual driver: headless,
there is no haptic device (a virtual joystick's rumble is the joystick's,
and it has no haptic), no sensor on macOS or Linux (SDL builds only its
dummy sensor driver there), and HIDAPI lists only what is attached. Their
tests cover each call's refusal on an unknown ID or a handle SDL does not
know, the mirrors, `hid.wideToUtf8`, and HIDAPI's init, enumeration
(empty or not) and exit; creating and playing an effect, reading a
sensor's data and a HID device's reads and writes need hardware.
