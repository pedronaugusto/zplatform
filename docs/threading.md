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
`SDL_SetMainReady`. On macOS it must be the process's first thread, which
AppKit requires.

SDL also records the thread that has it start a thread, its own included,
when it has no main thread yet, and keeps that record for the life of the
process. So start SDL, or call `app.setMainReady`, on the main thread first.
Until then `thread.create`, `timer.add` and `addNs`, `asyncio.Queue.create`,
`hid.init` and `dialog`'s functions fail with `error.MainNotReady`; the raw
layer has no such check. Until SDL has a main thread, it counts every thread
as main.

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
  is refused. `system.onApplicationWillEnterBackground` and
  `onApplicationDidEnterForeground` check it too, though SDL tags them for
  any thread: they walk SDL's windows with no lock. So does
  `system.ios.onApplicationDidChangeStatusBarOrientation`, which changes
  SDL's displays with none.
- **Thread-bound objects carry their thread.** An object SDL binds to the
  thread that created it holds a `thread_class.Owner`, the creating
  thread's ID in safe builds and nothing in ReleaseFast and ReleaseSmall, and
  checks it on every call. The 2D renderer's GPU render state is one
  (`render.GpuRenderState`), and the joystick lock another: `joystick.lock`
  returns a `joystick.Lock` that holds the locking thread, since SDL has
  `SDL_UnlockJoysticks` called on the thread that called
  `SDL_LockJoysticks`, and `Lock.unlock` checks it. An audio stream's lock
  is the same: `audio.Stream.lock` returns an `audio.StreamLock` (a
  `DeviceStream`'s, an `audio.DeviceStreamLock`) whose
  `unlock` checks the locking thread, the one `.conditional` rule of
  `SDL_audio.h`. The stream itself is any-thread, each call under its
  lock. An open haptic device
  (`haptic.Haptic`) and an open HID device (`hid.Device`) are two more:
  SDL keeps no lock on either, so each holds the opening thread, and
  `Device.takeOver` hands a HID device to the calling thread for a
  blocking read. The GPU command buffer is one more: `gpu.CommandBuffer`
  and the render, compute and copy passes it begins hold the acquiring
  thread and check it in every method, since SDL has a command buffer
  used and submitted only there (`SDL_gpu.h:538-539`).

  SDL's own mutexes and reader-writer locks are like the joystick's:
  `mutex.Mutex.lock` returns a `mutex.MutexLock` and the `RwLock` calls a
  `mutex.RwLockHeld`, whose `unlock` checks the locking thread, the two
  `.conditional` rules of `SDL_mutex.h`. `Condition.wait` takes the
  `MutexLock`, so a wait must name a lock that was taken; that it is still
  held nothing checks but the system. `mutex.InitChange.setInitialized`
  checks its thread in every build.

  A child process (`process.Process`) is another: SDL has no lock on it, and
  documents reading, waiting, stopping and freeing as not thread safe, so
  those calls check the thread that started it, and `Process.takeOver` hands
  it to a thread that blocks in `wait`. Its streams and properties are
  any-thread. Starting one is any-thread too, but one at a time: the
  wrapper holds a lock of its own around SDL's call, since processes started
  at once inherit each other's pipes (UPSTREAM.md).

  A tray belongs to the thread that created it, which SDL requires to be the
  main thread, so `tray` asserts the main thread in every call, and its
  handles hold no owner.
- **The rest is stated.** A `.conditional` or `.unsafe` rule that no type can
  carry is in the wrapper's doc comment, in SDL's words where they serve. A
  stream (`iostream.IoStream`) may move between threads, one at a time, so it
  holds no owner; it has no lock, and SDL detects no breach. A storage is
  any-thread as far as its backend is, and closing one another thread is using
  is a use after free. Six calls on a GPU device need it to themselves, with
  no submit or blit on another thread: `gpu/device.zig`'s comment names them.
  An `iconv.Converter` is used by one thread at a time.
  `environment.setenvUnsafe`, `unsetenvUnsafe` and `getenvUnsafe` touch the
  process's own variables, which no lock guards and any library may read; SDL
  changes a few itself, as a GPU device starts and under Wayland. SDL's own
  random generator has a rule of this kind too: `random.srand`, `rand`,
  `randf` and `randBits` are for a single thread, any one, and SDL has no
  check that a wrapper could ask. A `random.State` belongs to the caller, on
  any thread, one at a time. `zplatform.text` has no state: any thread may
  call any of it.
- **Death tests prove the checks fire.** `src/testing/thread_death.zig`
  runs a main-thread call on another thread and a bound object off its
  thread (an owner, a HID device, a haptic device, a child process, the
  joystick lock and an audio stream's lock), beside a HID device and a
  process a thread took over and a lock released on its own thread, which
  must run, each in a child process, in Debug, ReleaseSafe and
  ReleaseFast: the child must stop with the check's message in the first
  two and run through in the third. `src/testing/lock_death.zig` does the
  same for SDL's mutexes and reader-writer locks.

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
| a reader per open HID device | opening one, on macOS |
| `libusb`, one for its events and one per device open through it | on Linux, starting HIDAPI (`hid.init` or its joystick driver), and opening the device |
| `SDL_joystick` and `DeviceHotplugThread` | the joystick subsystem on Windows, and its video driver for the second |
| `SDLasyncio` and a number, up to 8 | the first asynchronous I/O queue or file; more start when a task finds none idle. One idle for 30 seconds ends while another is idle too; the last stays until `SDL_Quit` |
| a dialog thread | a file dialog on Windows, or through zenity |
| the Wayland cursor thread, and libdecor's first window | the Wayland video driver |
| `Sensors` | the sensor subsystem on Android |

zplatform starts one itself, once and for a moment: the first call that needs
SDL's main thread, made on it, asks from a second thread whether SDL has
recorded one (`src/main_thread.zig`).

A callback says in its doc comment which thread it runs on: an event filter
or watch on the thread that pushes the event, under SDL's lock on its watch
list; a timer on `SDLTimer`; an audio stream's get or put callback on the
thread that takes or puts its data, which for a bound stream is its
device's thread, with the stream's and the device's locks held; a
device's postmix callback on its thread, with the device's lock held; a
no-copy put's release on the thread that drains, clears or destroys the
stream. Nothing of the app's runs on a camera's thread. The methods of an
`IoStream.open` context run on whatever thread uses the stream, and an
enumeration's `entry` and those of a `storage.open` context on the thread
that made the call, as the comparison of `sort.qsort` and `sort.bsearch` does,
all with no lock held. A tray entry's callback runs on the main thread, inside
the pump or `Entry.click`, with no lock held, and a Windows message hook or an
X11 event hook on the main thread, inside the pump and the calls that pump for
themselves.

A dialog's `chosen` runs on the main thread on macOS (inside `show` with no
parent window, else while events are pumped), on the thread that pumps events
with the Linux portal, and on SDL's dialog thread on Windows and with zenity.
A dialog that fails early may call it on the main thread before `show`
returns; one that fails later, once SDL's thread runs or the portal has
replied, calls it where an answer would come. The record of open dialogs
(`src/dialog/parent.zig`) is shared by the main thread and the threads SDL
answers on, behind one lock that is never held across a call of SDL's or the
app's.

On Android the answer to `system.android.requestPermission` comes on the
calling thread, before the call returns, where the permission is given already,
and else on Android's UI thread, which is neither the program's main thread nor
SDL's, with no lock held. A `JniEnv`, and the reference to the activity, are the
calling thread's alone. On iOS an animation callback (`system.ios`) runs on the
main thread, from the system's run loop.

Asynchronous I/O calls nothing back: its workers use the program's buffers
until the task's outcome is collected (`asyncio`).

## Threads and SDL's per-thread memory

SDL keeps memory for each thread that calls it: the error message, the names
and paths it hands out, the text of events, and `thread.Tls` values. A
thread from `thread.create` frees its own when `run` returns, and the thread
that calls `zplatform.quit` during the quit. A thread from `std.Thread.spawn`
frees nothing: call `thread.cleanupTls()` last on it, or it leaks.

A `Tls` value's `cleanup` runs on the thread that set it, with no lock held
and that memory half freed. It may read the slots, and replace or remove a
value in one; `Tls` lists what else it may call. A type's `cleanup` is
called only for a slot made with `.cleanup = true`, which does not compile
unless the method is `pub`.

Wait for each thread before `zplatform.quit`. SDL forgets its threads there, and
they can no longer be waited for.
