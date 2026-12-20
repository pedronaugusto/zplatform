# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html); before
1.0 the minor is the breaking one.

## [Unreleased]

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
