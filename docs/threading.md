# Threads

Which thread may call each SDL function, how zplatform holds callers to it,
and the threads SDL runs on its own. Design section 6 has the reasons.

## The classes

Every function SDL exports has one thread class. The table of them is
`ci/ledger.zon`: each entry's `.thread` is the class SDL's own doc comment
gives it, harvested from its `\threadsafety` paragraph (`tools/harvest.zig`):

| `.thread` | SDL's rule |
|---|---|
| `.main` | the main thread only |
| `.any` | any thread |
| `.conditional` | anything narrower, in SDL's words in the entry's `.rule`: the thread that created an object, one thread per object at a time, or not thread-safe at all |
| `.untagged` | no `\threadsafety` paragraph |

An untagged function gets a class from reading SDL's source, with the lines
that justify it: either `.thread_assigned` and `.evidence` on the entry, or
`.family`, naming one of the ledger's `families`, which carries the class
and the evidence for every function that shares one argument (the GPU
command buffer's recording calls, say). An assigned class is one of

| Assigned | Rule |
|---|---|
| `.main` | the main thread only |
| `.any` | any thread, concurrently |
| `.object` | bound to one object: its creating or acquiring thread, or one thread at a time per object |
| `.unsafe` | not safe against any concurrent SDL call that touches the same state |

"Main thread" is SDL's definition: the thread that initialised video, else
the one that initialised events, else the first to call `SDL_Init` or
`SDL_SetMainReady`. Until one of those has run, SDL counts every thread as
main. On macOS it must be the process's first thread, which AppKit requires.

## How the classes are enforced

- **The ledger stays SDL's.** `zig build check-coverage` (`ci/coverage.zig`)
  harvests the pinned SDL's headers afresh and refuses an entry whose
  `.thread` or `.rule` differs from them, an untagged function with no
  assignment, an assignment on a function SDL tags itself, and a family
  without evidence or without a function. An SDL upgrade that changes a
  function's rule fails the check until the entry is reviewed.
- **Main-thread functions check their thread.** A wrapper of a function
  whose class is `.main` (SDL's tag, its own assignment or its family's)
  calls `thread_class.main()` first: in Debug and ReleaseSafe it asks
  `SDL_IsMainThread` and stops the program, naming the thread, when the
  answer is no; in ReleaseFast and ReleaseSmall it is empty. The coverage
  check holds every wrapper to it lexically: each `c.<header>.SDL_X` of a
  main-class function in an API source must follow `thread_class.main(` in
  the innermost function around it, and a reference outside any function
  is refused.
- **Thread-bound objects carry their thread.** An object SDL binds to the
  thread that created it holds a `thread_class.Owner`, the creating
  thread's ID in safe builds and nothing in ReleaseFast and ReleaseSmall, and
  checks it on every call. The 2D renderer's GPU render state is one
  (`render.GpuRenderState`), and the joystick lock another: `joystick.lock`
  returns a `joystick.Lock` that holds the locking thread, since SDL has
  `SDL_UnlockJoysticks` called on the thread that called
  `SDL_LockJoysticks`, and `Lock.unlock` checks it. An audio stream's lock
  is the same: `audio.Stream.lock` returns an `audio.StreamLock` whose
  `unlock` checks the locking thread, the one `.conditional` rule of
  `SDL_audio.h`. The stream itself is any-thread, each call under its
  lock. An open haptic device
  (`haptic.Haptic`) and an open HID device (`hid.Device`) are two more:
  SDL keeps no lock on either, so each holds the opening thread, and
  `Device.takeOver` hands a HID device to the calling thread for a
  blocking read. The GPU command buffer follows with the GPU API.
- **The rest is stated.** A `.conditional` or `.unsafe` rule that no type
  can carry is in the wrapper's doc comment, in SDL's words where they
  serve.
- **Death tests prove the checks fire.** `src/testing/thread_death.zig`
  runs a main-thread call on another thread and a bound object off its
  thread (an owner, a HID device, a haptic device, the joystick lock and
  an audio stream's lock, and a HID device a thread took over and a lock
  released on its own thread, which must run), each in a child process, in Debug, ReleaseSafe and ReleaseFast:
  the child must stop with the check's message in the first two and run
  through in the third.

## The threads SDL starts

SDL runs threads of its own, by design. Each starts only when the subsystem
that needs it does:

| Thread | Started by |
|---|---|
| one per open audio device, playback or recording | opening the device |
| the hotplug threads of ALSA and PulseAudio | the audio subsystem, on those drivers |
| `SDLTimer` | the first timer added |
| one per open camera | opening a camera |
| `HIDAPI Rumble`, and the Logitech force-feedback thread | the HIDAPI joystick and haptic drivers |
| `SDL_joystick` and `DeviceHotplugThread` | the joystick subsystem on Windows, and its video driver for the second |
| the asynchronous I/O workers | `SDL_AsyncIO`, on the generic backend |
| a dialog thread | a file dialog on Windows, or through zenity |
| the Wayland cursor thread, and libdecor's first window | the Wayland video driver |
| `Sensors` | the sensor subsystem on Android |

A callback says in its doc comment which thread it runs on: an event filter
or watch on the thread that pushes the event, under SDL's lock on its watch
list; a timer on `SDLTimer`; an audio stream's get or put callback on the
thread that takes or puts its data, which for a bound stream is its
device's thread, with the stream's and the device's locks held; a
device's postmix callback on its thread, with the device's lock held; a
no-copy put's release on the thread that drains, clears or destroys the
stream. Nothing of the app's runs on a camera's thread.
