# Testing

How zplatform's tests run, and what each kind proves. Design section 11 has
the reasons.

## Running them

`bay test` runs preflight's lint and then the `test` step; `bay ci` runs the
whole gate as CI does. The `test` step holds:

- the package's tests, rooted at `src/tests.zig`, linked against the `SDL3`
  library a consumer gets;
- the death tests of the thread checks and of the caller-buffer contracts,
  each built in Debug, ReleaseSafe and ReleaseFast;
- the README's examples, built and run on SDL's dummy video and audio
  drivers and the software renderer;
- the ABI check, run for the target and compiled for every other target
  the host builds (BINDING.md, "The ABI check");
- the C smoke test, a C program over SDL's own API against an SDL built
  with Zig's C sanitizer;
- the build's own tests: the Linux configured headers against the captures
  in `tests/linux/` (their provenance is in `tests/linux/PROVENANCE.md`),
  the header harvester, and the ABI drift program's;
- one run of each benchmark with `--smoke`, which checks it works and
  measures nothing.

For a target the host cannot run, each program is compiled and not run.
Steps of their own: `check-coverage` (docs/coverage.md), `check-test-setup`
(below), `check-consumer` (a project that depends on zplatform through
`b.dependency`, built with nothing fetched and run: a window on the dummy
driver, a frame drawn and read back, an event pushed and polled),
`abi-drift` (the ABI check's mutations) and `bench`.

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
allocator and sets SDL's `offscreen` video and `dummy` audio drivers as
override hints, above the environment; later calls return at once. A test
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
  both run in ReleaseFast, where they are compiled out.
- The caller-buffer contracts are aegis invariants, on in every build, so
  each must stop its short-buffer case in all three modes, and its case at
  the bound must run through.

## Seeds

preflight's test runner shuffles the tests and prints its seed when a run
fails: `PREFLIGHT_TEST_SEED=<seed>` repeats that order. The ABI check's
macro comparisons draw their arguments from a fixed seed in
`src/testing/abi.zig`, so every run calls each macro with the same
arguments.

## What is not tested

There are no fuzz targets yet: SDL's parsers (BMP, PNG, WAV, gamepad
mappings) get theirs with the API that takes their input. The memory seam
counts SDL's allocations but does not fail them, so SDL's handling of an
allocation failure is not exercised yet. The camera has no test on CI,
since SDL has no virtual camera.
