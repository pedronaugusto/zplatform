# Testing

How zplatform's tests run, and what each kind proves. Design section 11 has
the reasons.

## Running them

`bay test` runs preflight's lint and then the `test` step; `bay ci` runs the
whole gate as CI does. The `test` step holds:

- the package's tests, rooted at `src/tests.zig`, linked against the `SDL3`
  library a consumer gets. `src/stdinc_test.zig` among them is for the
  `raw/std` verdicts of `SDL_stdinc.h`'s math, character classes and
  checksums: each SDL function beside the std declaration its verdict names,
  on the same arguments, bit for bit where the result is exact;
- the death tests (below);
- the README's examples, built and run on SDL's dummy video and audio
  drivers and the software renderer;
- in Debug, the ABI check, as no mode changes what it compares: SDL's
  declarations compared while it compiles, and the macros run beside C's
  (BINDING.md, "The ABI check"). It is for the host and for the host's share
  of the other targets: a Mac checks the other macOS architecture and, with
  Xcode, the two iOS targets, a Windows host the msvc ABI, which no other host
  builds, and a Linux host the rest, Android's two where it has an NDK. A musl
  target's is checked where the tests are built for it. `zig build abi` checks every target the host builds;
- in ReleaseSafe, the C smoke test, a C program over SDL's own API against
  an SDL built with Zig's C sanitizer, both in Debug whatever the mode
  (`zig build smoke`), and an example linked for what only an SDK builds: on a
  Linux host with an NDK for Android, as the shared library an app loads; on an
  Intel Mac for the other macOS architecture and, with Xcode, for an iOS device
  and the simulator, in Debug. On Apple silicon those of Apple's are a step of
  their own, `zig build apple-links`, as each compiles all of SDL again. The one
  for an iOS device is checked for whole memory pages, without which no phone
  starts it. `zig build sdks` links in any mode all of them that the host builds;
- the build's own tests, in Debug whatever the mode, as they test nothing that
  ships: SDL's configuration on Linux and on Android, the Linux headers and the
  files of `third_party/` they come from (below), `add` over an SDL from
  elsewhere in both its forms, the header harvester's, the ABI drift program's,
  and the std names the ledger gives as replacements. On a Mac with Xcode, a C file is compiled for each of Apple's
  targets while `SDKROOT` names another system's SDK;
- on Linux, the checks whose result no host changes: the probes of that
  configuration built for every Linux target, `add` over an SDL from elsewhere
  linked for Linux and Windows (`ci/given_sdl.zig`), the misuses that must not
  compile, and the package's tests analysed for the msvc ABI, where every C
  enum is signed. With them, what only Android, iOS or the GDK has: the declarations against SDL's header read
  as each platform reads it (`src/testing/abi_platform.zig`), and every
  wrapper compiled for the platform's own target
  (`src/testing/platform_calls.zig`), neither linked. `zig build host-free`
  runs them all on any host;
- one run of each benchmark with `--smoke`, which checks it works and
  measures nothing.

On an x86_64 Windows host with the Windows SDK, `-Dsuite-abi=msvc` builds and
runs the same tests for `x86_64-windows-msvc`: SDL compiled against the SDK,
the tests, the death tests and the examples. A CI job of its own does so in
Debug (`ci/workflow.json`); the ABI check for msvc stays with the Windows
host's own run. There `ci/msvc_runtime.zig` also checks that SDL and the program share
one C runtime, the static release one Zig links in every mode: no object of
SDL's asks for another, and the test program imports no C runtime DLL.

Two hosted jobs leave out what another job runs from the same sources
(`-Dsuite`, `ci/workflow.json`): the landing tier's Windows gnu suite
(`landing`), whose ten minutes hold no more, and the Intel Mac's (`package`),
the slowest machine. Each program and the suites that run it:

| Program | Landing (Debug) | Release and nightly |
|---|---|---|
| the package's tests, the four death tests | every suite | every suite |
| the examples | every suite | every suite but the Intel Mac's |
| the build's own tests (`zig build tool-tests`: `linux-config`, `linux-configured`, `linux-third_party`, `harvest`, `std-names`, `abi-drift-tests`, `msvc-runtime-tests`, `sysroot`) | Linux, macOS, Windows msvc | every suite but the Intel Mac's |
| the C smoke test | none | every ReleaseSafe suite but the Intel Mac's |
| an example linked for the other macOS architecture and the two iOS targets | none | the job `Apple links`; the Intel Mac's suite |
| the ABI check | Linux, macOS, Windows gnu, each its share | the Debug suites, each its share |
| `host-free` | Linux | every suite on Linux for the runner's own target, but ThreadSanitizer's |

The job `Apple links` is ReleaseSafe alone: what it can find is a symbol or a
framework that the target lacks, which no mode adds, and a Debug build of the
same links is the Intel Mac's.

Without `-Dsuite`, only the mode, the host and the target decide what the step
holds, as said above.

Everything else in the step is built in the mode it is given, and the hosted tiers
give it all three: Debug on every host, ReleaseSafe on every host, ReleaseFast
on Linux. The nightly also runs the package's tests and the four death tests in
ReleaseFast on an Apple silicon Mac, in the job of its ReleaseSafe suite and
after it: the one hosted run of the GPU tests on Metal in that mode. The hosted
Intel Mac's virtual GPU is older than SDL's Metal backend takes, so the tests
that need a GPU device skip there, saying so; on Apple silicon a refused device
fails them. No hosted job runs ReleaseFast on Windows. On a Mac or on Windows, a
change is checked as the hosts together check it by
`zig build test abi host-free smoke`, in each mode.

`zig build hardened-tsan` runs the tests, the death tests and the examples
under ThreadSanitizer, on Linux and on a Mac. `build.zig` instruments SDL's C
for it too: the checker would otherwise see none of SDL's atomics, and report
what they order as races. It leaves out the test programs that are only
compiled for other targets, which preflight refuses there: the ABI check's
macros (`abi-macros`) for them, and the tests analysed for the msvc ABI
(`msvc-analysis`), with the rest of `host-free`. The plain runs have them all.
A report that is not zplatform's to fix is left out by name, with the
reason, in `src/testing/thread_sanitizer.c`, which `build.zig` gives to every
program that runs on the instrumented SDL (`instrument`). ThreadSanitizer does not model a
barrier that stands alone, so there the test of `atomic.memoryBarrierRelease`
and `memoryBarrierAcquire` shows only that they are called.

For a target the host cannot run, each program is compiled and linked, and
not run. Zig links a program only when something asks for its file, so
`build.zig` asks (`dependOnLinked`).
Steps of their own: `check-coverage` (docs/coverage.md), `check-test-setup`
(below), `check-consumer` (a project that depends on zplatform through
`b.dependency`, built with nothing fetched and run: a window on the dummy
driver, a frame drawn and read back, an event pushed and polled),
`linux-probes` (below), `linux-config` (writes `docs/linux-config.md`),
`abi-drift` (the ABI check's mutations), `gpu-warp` and `gpu-vulkan` (below)
and `bench`.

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
allocator, sets SDL's `offscreen` video, `dummy` audio and `dummy`
camera drivers as override hints, above the environment, and calls
`app.setMainReady`, since a timer, a thread, an asynchronous I/O queue and a
file dialog need SDL's main thread; later calls return at once. A test that
quits SDL or resets its hints calls `headless.applyHints` before it returns.
`zig build check-test-setup` (`ci/test_setup.zig`, one of
preflight's extra checks) reads every test's first statement and refuses
any other, naming the test; a helper that calls `setUp` does not count.

The steady-state allocation tests run a path twice through
`allocation.expectNone` and fail when the calling thread had SDL ask the seam
for memory during the second run; the first warms SDL's lazy state up. An SDL
thread that another test left running does not count; the test that feeds an
audio device reads the device thread's own count as well, on that thread. Tests
that compare exact counts use `headless.counts()`, the calling thread's, for the
same reason.

A test that waits for other threads runs its body through
`src/testing/bounded.zig`: a wake-up that never comes fails the test with
`error.Stuck` after 30 seconds and does not hang the suite.

## Death tests

A check that stops the process cannot be tested in it.
`src/testing/thread_death.zig`, `src/testing/buffer_death.zig`,
`src/testing/lock_death.zig` and `src/testing/gpu_death.zig` are programs
that run each case in a child of their own, by name, and judge how the child
ended: stopped with the check's message, or exited cleanly.

- The thread checks must stop a main-thread call made off the main thread,
  and a bound object used off its thread, in Debug and ReleaseSafe, and let
  both run in ReleaseFast, where they are compiled out. The joystick lock
  and an audio stream's lock released off their thread are cases only
  where the check is on: without it, SDL's own assertion fires and its
  prompt waits on the main thread, which is joining the caller, so the
  child never ends. A child process waited for off its thread is a case,
  beside one taken over first, which must run.
- The caller-buffer contracts are aegis invariants, on in every build, so
  each must stop its short-buffer case in all three modes, and its case at
  the bound must run through. HIDAPI's reference rules (an `exit` with no
  `init` of the program's own, an `enumerate` or `open` before any `init`),
  an empty feature or input report, and a custom haptic effect's samples are
  cases of the same program. So
  are the audio contracts: `audio.mix` with a
  destination shorter than its source, and `Stream.putPlanarSamples` with
  a channel short of `samples` or samples of another type than the
  stream's input, each beside a case at the bound. `Stream.putSamples`
  with samples of another type is no invariant: its case must stop the
  child in Debug and ReleaseSafe and run through in ReleaseFast.
- The other contracts are cases of that program too. An app's stream that
  reports a count of 0, or more bytes than it was given. An async `File`
  read, written, measured or closed after its close, which must stop while
  SDL has not freed the file yet, beside one read and then closed, which must
  run through. And `Window.destroy` of a file dialog's parent, and of a
  window above it, inside `chosen`, beside a case that destroys another
  window and a child of the parent there, and the parent after it. Each
  dialog case names a dialog driver SDL does not have before anything else,
  so the dialog is refused on every platform and none opens.
- An iconv converter used after its close must stop. So must a sort whose
  order gives `.lt` for equal items, and one whose order changes its answers
  until SDL leaves the array, beside a consistent one, which must run
  through. The tray cases call a method on the address of zeros, where no
  tray, menu or entry is alive, and must stop with the handle's message.
- `surface.convertPixels` and `premultiplyAlpha` given a negative height or
  pitch, or a pitch shorter than a row, must stop: SDL copies by those numbers
  as they are.
- `events.drain` given a buffer that holds no event must stop, beside a buffer
  of one, which must give three queued events.
- A `text` buffer with no room for the terminating 0, or for `text.print`'s
  "...", and a base of 1 or 37 for `text.scanInt` must stop, beside a buffer
  with just that room and base 36, which must run through.
- The order native hooks are removed in has its cases on Windows and Linux,
  which have a hook to set: one removed under a later one, also where both
  have the same context, one removed twice, and an old one removed after its
  context was set again must stop, and three removed in order must run
  through.
- An aligned block given to `SDL_free` must stop where the memory seam checks
  its blocks (Debug and ReleaseSafe), beside one freed the right way.
- The contracts of threads and locks (`lock_death.zig`) are invariants, but
  for a lock released off its thread, a case only where the check is on. The
  program also holds the one test of the calls that need SDL's main thread
  before SDL has one (`thread.create`, a timer, an asynchronous I/O queue,
  `hid.init`, a file dialog), which needs a process of its own. A child that
  does not end stops itself after 30 seconds and fails.
- One case pins the SDL behaviour `gamepad.reloadMappings` refuses with
  `error.GamepadsOpen` (an error, tested in `gamepad_test.zig`), so that
  an upstream fix shows: `gamepad-reload-raw-reads-freed` installs a
  memory seam whose allocator fills each block SDL frees with `0xdd`
  (ending in one 0) and never reuses it, reloads through the raw layer
  with a gamepad open, and stops when the gamepad's name reads back as
  the pattern. The same seam, in `gamepad-reload-closed`, shows the
  remedy (close, reload, reopen) reads no freed memory. It also shows that
  `Gamepad.getName` reads none after the gamepad was unplugged and its mapping
  replaced (`gamepad-unplugged-name`), where SDL's own does
  (`gamepad-unplugged-raw-reads-freed`).
- The GPU slot and uniform contracts (`gpu_death.zig`) are invariants too:
  each bind past its stage's slots, with a first slot past the limit and with
  one near `UINT32_MAX` that would wrap SDL's sum, and each uniform push one
  byte past 32,768, must stop the child in all three modes, before SDL is
  reached (the handles are fakes where no device is needed), and a bind and a
  push at the bound must run through on a real device. A shader or pipeline to
  create that counts one resource, vertex buffer, attribute or color target
  past SDL's limit, or names a vertex buffer slot past the last, stops the
  child the same way. A command buffer recorded off its acquiring thread, and
  a Metal view created off the main thread, are the thread cases: they stop in
  Debug and ReleaseSafe; in ReleaseFast the command buffer's case, on a real
  device, runs through. On macOS the program uses the cocoa video driver as a
  background app, which SDL's Metal backend needs.

## Compile-fail checks

What must not compile cannot be tested by a test that compiles.
`src/testing/device_stream_misuse/` holds each misuse of a stream from
`audio.openDeviceStream` (`unbind`, `Device.bindStream`, `bindStreams`,
`unbindStreams`), one file per case; `build.zig` compiles each, and the step
passes only when that compile fails with the case's error
(`expect_errors`). So a change that lets a `DeviceStream` reach a binding
function fails the gate.

`src/testing/platform_misuse/` does the same for `system.android`, `ios` and
`gdk`: a call to each, compiled for the target under test, must fail with the
error that says where the function exists.

## D3D12 on WARP

Hosted Windows runners have no GPU: DXGI lists only the "Microsoft Basic
Render Driver" (WARP). `zig build gpu-warp` builds
`src/testing/gpu_warp.zig` for the target and runs it on a Windows host; on
any other host it compiles it. The program uses the Zig GPU API and:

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
(`ci/workflow.json`; a release job also runs nightly). There SDL makes its
device on the "Microsoft Basic Render Driver", and every pixel comes back
right. That proves the device, a clear, a copy and a fence. No test draws or
dispatches with a shader on Direct3D 12.

## Vulkan on SwiftShader

No hosted runner has a Vulkan driver, and there the plain test run skips its
Vulkan device test, saying so. The `gpu-vulkan` step brings a driver: with
`-Dvulkan-driver=swiftshader` it fetches SwiftShader, Google's software Vulkan
driver, out of a Chrome for Testing archive pinned by hash, and with
`-Dvulkan-driver=<path>` it uses one already on the machine. It then runs the
GPU and Vulkan tests once more on SDL's `vulkan` GPU backend, and a test that
would skip fails (`src/testing/vulkan_proof.zig`). For a target with no pinned
archive, such as macOS, the first form compiles the tests and runs none. The
release and nightly tiers run it on hosted Linux, x86_64 and aarch64, and on
Windows (`ci/workflow.json`), where all of them pass. That shows the GPU API
works on SDL's Vulkan backend over this one driver; no GPU maker's driver has
been tested.

## The Linux headers

SDL's Linux build needs 20 headers that upstream projects write when they
are configured or built (glib's `glibconfig.h`, D-Bus's `dbus-arch-deps.h`,
PipeWire's `version.h` and the like). zplatform's build writes them from the
templates and scripts in `third_party/`, with the target's values. In this
release neither they nor
`SDL_build_config.h` are compared with upstream's own configure output. What
stands behind them:

- `build/linux/third_party_test.zig` checks, with no network, that each file of
  `third_party/` has the SHA-256 `third_party/files.zon` records for it, that
  none is missing and none is unlisted, and that `third_party/README.md` names
  each project's version and count of files;
- the nightly compares each of those files with upstream's, byte for byte, in
  its ABI drift job. The same check, `zig build check` in `tools/linux-headers`,
  finds in upstream's build files the lines the sonames and numbers of
  `build/linux/config.zig` are quoted from, and compares the `ibusenumtypes.h`
  our generator writes with IBus's own. It fetches every pin, so it fails while
  one of their hosts refuses it;
- SDL's C sources compile with them for each Linux target, x86_64 and
  aarch64, glibc and musl, in the cross job;
- the whole test suite runs, on the SDL built with them, on hosted Linux
  runners: x86_64 in every tier, aarch64 in the nightly;
- `build/linux/configured_test.zig` checks, on any host, that the build
  configures exactly the 20 that `build/linux/headers.zig` lists, compares them
  with the upstream files they are made from, and finds no carriage return in
  them or in the Wayland protocol files, so a Windows host writes what every
  other one does;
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

The functions only Android, iOS or the GDK have (`system.android`, `ios` and
`gdk`) have never run. Of those systems SDL is built for Android and iOS. On iOS an
example has run by hand, in the simulator and on a phone, and no test has; for
Android one is built and linked, and nothing has run. That their wrappers
compile there and that their declarations match SDL's header is checked. What
they do is read from SDL's source: which error comes back, on which thread an
answer comes, who releases a handle. Nor is a link against a real SDL checked,
nor `system.ios` on tvOS and visionOS.

There are no fuzz targets: SDL's parsers (BMP, PNG, WAV, gamepad mappings) are
tested only with the input the tests write. The memory seam counts SDL's
allocations but does not fail them, so SDL's handling of an allocation failure
is not exercised. An open camera has no test: SDL has no virtual camera, and
its dummy camera driver lists none and opens none, so the camera tests cover
the mirrors, the drivers and each call's refusal with no camera; opening one,
its permission, its format and its frames need hardware. Audio runs on SDL's
`dummy` driver (playback that discards, recording that gives silence) and its
`disk` driver (playback written to a file and read back, recording read from
one); a device removed while open, and a device's format changing, have no
headless trigger and are not tested. Joysticks and gamepads are tested through
SDL's virtual driver alone: the IOKit, GameController and HIDAPI drivers,
rumble on a real device, Apple's symbol names and Steam handles need hardware.
Haptics, sensors and HIDAPI have no virtual driver: headless, there is no
haptic device (a virtual joystick's rumble is the joystick's, and it has no
haptic), no sensor on macOS or Linux (SDL builds only its dummy sensor driver
there), and HIDAPI lists only what is attached. Their tests cover each call's
refusal on an unknown ID or a handle SDL does not know, the mirrors,
`hid.wideToUtf8`, and HIDAPI's init, enumeration (empty or not) and exit;
creating and playing an effect, reading a sensor's data and a HID device's
reads and writes need hardware.

I/O streams run headless over memory, files and streams the tests implement.
Not reached: the Windows limits (transfers of 4 GiB, the refusal of a file SDL
would cut short, a disk that fails after a read ahead), a file opened to read
whose close fails, which `loadFile` ignores, a write after a read in an update
stream without the seek C wants, Android's assets, a disk that fills up as a file
closes (a stream whose `close` fails stands in for it), a stream still open at
`SDL_Quit` (a dynamic stream with its property cleared stands in), and each
path that needs an allocation to fail. Whether `flush` reaches the disk is not
checked, only that it succeeds.

The async I/O tests run on SDL's thread pool, the one backend zplatform
builds. A `.canceled` outcome needs `SDL_Quit` with tasks waiting, which would
end SDL for the tests after it; a close that fails needs a full disk; a size
asked during a task is a race with no fixed result; and nothing shows that a
load dropped by `destroy` has its data freed. Process tests start only what
each system ships: `/bin/sh` with its own commands, and `cmd.exe` and
`sort.exe` on Windows. Not tested there: `kill(false)` on Windows, whose
Ctrl+Break may reach the console the tests share; an exit SDL cannot read
because the program ignores `SIGCHLD`; a child left a zombie; and arguments
with backslashes or for a batch file. On Linux the background test makes
itself the reaper of its orphan, so it needs no init. The test of processes
started on two threads shows a missing lock on Windows, where the window is
the whole call, and hardly ever elsewhere. A pointer into an unloaded library
is a use after unmap, and has no test.

No test opens a file dialog, and none could if a wrapper were broken: SDL has
no dialog driver that shows none, so each test that calls a `show` function
first names a driver SDL does not have (`SDL_HINT_FILE_DIALOG_DRIVER`), which
macOS and Windows refuse at every call. On Linux the name stops only the
search for a driver, which any later change of the hint starts again, so there
those tests are skipped, and a `show` function that gets as far as SDL runs
only in the death tests' processes, for a folder. So on Linux no test covers
the refusal of a filter by the `show` functions, or the other two past their
first check. What each options struct writes for SDL is tested everywhere,
with every field set. The tests pin the answer's three shapes, the one call to the context, the registration's end, and which windows a
dialog holds. The thread `chosen` runs on, the paths and filter a real choice
gives, the options' effect, and the portal's silence need a person at a
desktop. SDL's own use of the parent window after its callback is read from
its source.

`filesystem.getPrefPath` and `storage.openUser` write where the system says,
which a test can move only on Linux (`XDG_DATA_HOME`), so on macOS and Windows
both are skipped. Steam's storage needs Steam: a raw interface that names the
root as Steam does stands in for its enumeration, and its close, quota and
limits are read from SDL's source. A storage write that fails at its last
flush, a directory read error in the middle of an enumeration, and two first
calls of `getBasePath` at once have no headless trigger. Links are not tested,
nor Windows's word for one.

Of threads and locks, these are not tested: raising a priority (it needs a
privilege), that `Condition.signal` wakes one waiter and not all (any wait may
end early, so no count of them is certain), the name as the system shows it,
SDL's lookup turned off with `SDL_HINT_INVALID_PARAM_CHECKS` (an ended handle
is then a use after free), a mutex held twice in `Condition.wait` anywhere but
on Windows (nothing ends it), a spinlock's wait that allocates on Windows,
that the system gave the stack size asked for, the signals blocked on a new
thread, a memory failure inside `thread.create`, the race in Windows' first
creation of a lock, and a wall clock that is set during a timed wait. The
barriers' test can fail only on a processor that reorders what they forbid
(arm64, not x86-64).

No test makes two threads take SDL's copy of the environment first at once, or
changes the process's variables under a reader: both are races with no fixed
result. Nor does one read or set a variable that is not ASCII through the
unsafe functions on Windows. A value that cannot be copied for want of memory,
a set made with some variables left out, and `sort.qsort` without memory for
its item need an allocator that fails. An order that changes its answers and
stays inside the array can still break SDL's sort, and has no test. SDL's own
iconv is tested on macOS and Windows and the C library's on Linux, each for
what it does with bad input; encodings beyond Unicode and ISO-8859-1 are
tested through one, ISO-2022-JP, where the system has it. Only that test, and
only with glibc, shows that `Converter.reset` writes anything: SDL's own has
no encoding with a state to end, and musl ends each character's itself. The
byte-order mark SDL's own loses has no test.

Of `zplatform.text`, not reached: SDL's reads past a terminator (the tests
check that such texts are refused), a locale whose decimal point is a comma,
and `SDL_vswprintf`'s leak. `wchar_t` as UTF-16, with its surrogate pairs and
the limit `SDL_wcsncasecmp` ignores, is tested on Windows alone. Two threads
drawing from SDL's own random generator at once is a data race that
`random.srand` rules out in words, and no test runs it. `math.pow`'s last bits
are the C library's and are compared with a tolerance.

The Windows message hook and the X11 event hook are set, nested, removed and
called as SDL calls them, but no test has SDL call one: the offscreen driver
takes no native message. Which messages reach a hook is read from SDL's
source. The adapter lookups are tested for their refusal of a display that is
not the `windows` driver's; an index needs a real one. `misc.openUrl` is
tested only with text it refuses, since anything else would open something. So
an `openUrl` that refused every URL would pass, and no safe test can close
that; `misc.isUrl`, which decides, is tested apart. What `ShellExecuteW` makes
of a scheme such as "tool.exe" is not known. A realtime priority is not asked
for, since that lowers a limit of the test process for good, and neither is a
nice value that needs a privilege. `power.getInfo` is checked for a state SDL
names and numbers in range, whatever battery the host has; the step from SDL's
three numbers to `power.Info` is tested with fixed ones. That a
`cpu_info.has*` function asks for its own feature is proven only for the
features the machine has: any other reads false whichever one it asks for. No
test provokes the race in SDL's first look at the processor.

Trays: no test makes one, since that would put an icon in the menu bar or the
notification area of whoever runs the tests. On every system the tests cover
the refusals of `Tray.setTooltip` and `Tray.setIcon`, and a click's way to its
callback, on an address that stands for a tray or entry. On macOS and Windows
SDL's own menu code runs on a menu that belongs to no tray: insertion, order,
labels, ticks, enabling (on Windows as the system's menu has it), submenus,
callbacks, removal at every depth, and removal and destruction from inside a
callback. This rests on a zeroed `SDL_TrayMenu` being an empty menu, and on
its `HMENU` being its first field, as in SDL 3.4.22. Not tested:

- on any system: creating a tray that works; its icon and tooltip on the
  screen; `setIcon`, `setTooltip` and `getMenu` on a real tray; a user's
  click; `tray.update`; the quit event after the last tray; what
  `Tray.destroy` does to a real tray; a click in a menu that is open while
  its entries are removed; the order in which nested entries are removed; a
  record that cannot be allocated; a handle whose address a new object has;
- `Entry.setChecked` on an entry that is not a checkbox, and a label, state
  or callback for a separator. Each stops the program, and the child that
  must stop sees only the public API, which makes no entry without a tray;
- on Linux, everything else a menu does, and `create` past its refusals:
  those need GTK and a display;
- on Windows, every refusal of `tray.create`, since nothing would stop SDL if
  the wrapper's own check failed; the limit of 65,535 entries; an entry that
  the system refuses.
