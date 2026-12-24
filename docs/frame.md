# Frame-time costs

What each per-frame path costs in locks and allocations, measured against
SDL 3.4.22 as zplatform builds it. Design section 8 sets the bar: zplatform
adds no lock and no allocation of its own, takes the path with the fewest of
SDL's, and writes the rest down here. Each section names how it was measured,
so a later SDL can be measured the same way.

## Events

### Locks

SDL's event queue is guarded by one mutex, `SDL_EventQ.lock`
(`src/events/SDL_events.c`). Pumping also takes `SDL_main_callbacks_lock`
once, to run callbacks queued with `SDL_RunOnMainThread`. Counted with a
breakpoint on `SDL_LockMutex` around each call, on macOS with the event
subsystem alone and again with the offscreen video driver and a window (the
counts are the same):

| Call | Queue | Locks taken |
|---|---|---|
| `events.poll` | empty | 3: the callbacks lock, and the queue lock twice (pump with SDL's poll sentinel, then the take) |
| `events.poll`, until it returns null | 16 events | 19 in all: the callbacks lock once, the queue lock 18 times |
| `events.pollEvents(buffer)` | empty | 2: the callbacks lock and the queue lock |
| `events.pollEvents(buffer)` | 16 events | 2, the same: one pump, then one take of the whole batch |
| `events.push` | any | 1 each: the queue lock, plus the watch list's lock when a filter or watch is set, and for each watch the wrapper's own spinlock |

`poll` pumps on its first call and again after each call that found
the queue empty, so a loop that polls until null takes the queue lock
N + 2 times for N events.

**These numbers were taken with `pollEvents`, not with `drain`.**
`pollEvents(buffer)` is not in the API: it pumped once, took one batch and
left what did not fit. `events.drain(buffer)` is the per-frame path
zplatform recommends, and has not been measured. By reading, it begins with
the same two SDL calls, and adds:

- when the batch does not fill the buffer, which is the normal frame, one
  compare, and no lock: 2 locks, as in the table, whatever N is;
- when the batch fills the buffer, one count of what is still queued, which
  takes the queue lock once, and then the queue lock once more for each
  refill. `Drain.next` never pumps, so the callbacks lock is taken once.

The count walks the queue with its lock held. A buffer longer than a busy
frame's events avoids both: 64 events are 8 KiB.

A filter set with `events.setFilter` and each watch from `events.addWatch`
run under the watch list's lock (`SDL_event_watchers.lock`), on the thread
that queues the event, once per event. Both setters say so. For each watch
the wrapper then finds the context by the watch's number, in a list of all the
watches, under a spinlock of its own that it opens before the context is
called.

### Time

On an Apple M3 Max, with SDL from the Debug test build (unoptimised C, so an
upper bound), 200,000 calls on an empty queue:

| Call | Time per call |
|---|---|
| `SDL_PollEvent` | 137 ns |
| `SDL_PumpEvents` then `SDL_PeepEvents(GETEVENT)` (what `pollEvents` did, and what `drain` begins with) | 68 ns |

With 16 user events pushed each frame, 20,000 frames, the frame with the
pushes included took 1.6 µs with a `poll` loop and 1.1 µs with
`pollEvents`. These are SDL's own costs. The wrappers add, by reading: for
`poll`, a compare on the return value, and once a cycle, when SDL has no
event, a call that reads whether events are running (`SDL_WasInit`, no
lock); for `drain`, what is listed above and a compare or two for each
event. In Debug and ReleaseSafe each `poll` and each `Drain.next` also checks
the main thread (`SDL_IsMainThread`, no lock).

### Allocations

Polling allocates nothing, on an empty queue and on a queue holding pushed
user events: `events_test.zig` pins `poll` and `drain`, with refills and
without, at zero allocations through the counting allocator, after a warm-up
that lets SDL fill its free list of queue entries. Events that carry text
(text input, editing, drops) are different: SDL copies their text into
per-thread temporary memory, freed by the next pump, so a frame with text
input allocates at least twice per such event: the text, and SDL's record of
what to free (`SDL_events.c:332-371`).

The measurement program for the lock counts and times is not kept in the
repository; it called the C functions directly, with a breakpoint command
counting `SDL_LockMutex` calls between two marker functions.

## Joysticks and gamepads

### Locks

SDL guards every joystick and gamepad with one recursive lock,
`SDL_joystick_lock` (`src/joystick/SDL_joystick.c`). Each read of an open
handle (`Joystick.getAxis`, `getButton`, `getHat`, `Gamepad.getAxis`,
`getButton`) takes it once, and `joystick.update` (`SDL_UpdateJoysticks`, which
`gamepad.update` and every event pump call) takes it once around the
drivers' updates. Holding it with `joystick.lock` across a frame's reads
keeps another thread out between them; each read still takes it, as a
nested take on the same thread.

### Allocations

A frame's update and its reads allocate nothing: `joystick_test.zig` pins
`joystick.update` with a virtual joystick's axes, buttons and hat, and
`gamepad_test.zig` pins `gamepad.update` with every axis and button of a
virtual gamepad, both through the counting allocator after a warm-up. This
is measured with SDL's virtual driver; the IOKit, GameController and HIDAPI
drivers' own updates need a device attached and are not measured here.

On Linux this needs libudev or libusb. Where SDL can load neither, as in a
program linked statically (musl's), HIDAPI does not start, and SDL tries to
start it again on every update, and so on every event pump while joysticks run
(`HIDAPI_JoystickDetect`, `src/joystick/hidapi/SDL_hidapijoystick.c:1431`, and
`SDL_hid_device_change_count`, `src/hidapi/SDL_hidapi.c:1325`): it looks for the
libraries again and allocates each time. The same two tests pin that there.

What does allocate, outside the per-frame path:

- The first read on a thread of each distinct name, path, serial or Apple
  symbol name: SDL keeps a per-thread copy of every such string
  (`SDL_GetPersistentString`, `src/SDL_utils.c:482`), freed when the thread
  ends or SDL quits. The same string read again on that thread allocates
  nothing. `joystick.Id.getName` and `gamepad.getNameForId` allocate on every
  call, a copy the caller frees.
- The lists (`joystick.getJoysticks`, `gamepad.getGamepads`,
  `gamepad.getMappings`, `Gamepad.getBindings`) and the mapping strings
  (`getMapping`, `getMappingForId`, `getMappingForGuid`): each is one SDL
  allocation the caller frees through `Owned` or `OwnedString`.
- `Joystick.sendVirtualSensorData` grows its queue by one reading with
  `SDL_realloc` when it is full (`src/joystick/virtual/SDL_virtualjoystick.c:469`),
  so a virtual device that sends more readings between updates than any
  frame before allocates.

## Sensors, haptics and HIDAPI

### Sensors

`Sensor.getData` takes SDL's sensor lock once and copies at most 16
values, the readings SDL keeps, into the caller's slice
(`src/sensor/SDL_sensor.c:480-485`): no allocation. `sensor.update`
(`SDL_UpdateSensors`, which every event pump also calls) takes the same
lock once around the drivers' updates and their device detection;
`sensor_test.zig` pins it as allocating nothing after a warm-up. No sensor
exists headless on macOS or Linux, so that is the update with none open,
and `getData`'s copy is read from SDL's source, not measured.

What does allocate, outside the per-frame path: `sensor.getSensors`, one
SDL allocation the caller frees through `Owned`; a sensor's name, SDL's
per-thread copy on a thread's first read; and `Sensor.getProperties`, whose
group SDL creates on the first call (`SDL_sensor.c:394`).

### Haptics

`Haptic.getEffectStatus`, the haptic call a frame may poll, adds no
allocation of the wrapper's: `haptic_test.zig` pins its refused path, the
only one reachable with no device. Playing, creating and updating effects
go to the platform's force-feedback API and are not measured.

### HIDAPI

`hid.Device.read` and `readTimeout` pass the caller's buffer through;
the wrapper allocates nothing. `Device.getFeatureReport` on Linux allocates and
frees a byte more than the caller's buffer. `Device.getDeviceInfo` allocates on
its first call for a device, where SDL copies the backend's strings into the
device's record (`CopyHIDDeviceInfo`, `src/hidapi/SDL_hidapi.c:1103`, called at
`:1676`), and returns that record on each call after it. `hid.enumerate`
builds a list SDL allocates, freed by `DeviceList.deinit`. HIDAPI reads need a
device attached, so no HIDAPI path is measured here.

## Audio and camera

### Locks

Each audio stream has its own mutex. `Stream.putData`, `getAvailable`,
`getQueued` and `getData` take it once each (`src/audio/SDL_audiocvt.c`),
and the stream's put or get callback runs under it. `putSamples` and
`getSamples` take it once more in Debug and ReleaseSafe, to read the
stream's format for their type check; ReleaseFast compiles that out.
A device's thread takes its physical device's lock, then each bound
stream's, once per buffer it mixes; `Stream.lock` holds the stream's
across a frame's calls, and the device's thread waits for it. A camera's
`acquireFrame` and `Frame.release` take the camera's lock once each
(`src/camera/SDL_camera.c:1274-1362`).

### Allocations

Feeding a stream each frame allocates nothing once SDL's queue has
warmed up, measured through the counting allocator:

- `audio_test.zig` pins a frame of put, available, queued and get on an
  unbound stream at zero allocations, for a stream that passes its data
  as it is and for one that converts the rate, the channels and the
  sample format (its work and history buffers only grow, so they stop
  after the first frames);
- and a frame of put, available and queued on a stream bound to the dummy
  playback device, which SDL's audio thread drains before the next frame,
  also at zero, counted on both threads, so the device thread's mixing is
  included.

What does allocate:

- SDL queues what is put in 8 KiB chunks and keeps four freed chunks for
  reuse (`SDL_CreateAudioQueue`, `src/audio/SDL_audioqueue.c:160-161`). A
  frame whose put needs more chunks than the queue has spare allocates
  the rest, and the queue frees what it cannot keep once it is drained.
  The steady state, then: a put of up to 32 KiB per frame, drained
  between frames, recycles chunks and allocates nothing; more allocates
  about one block per 8 KiB past that, every frame. `audio_test.zig` pins
  0 allocations for a 32 KiB put, 1 for 40 KiB and 4 for 64 KiB less one
  frame.
- The queue starts with no chunk: four is what it keeps, not what it begins
  with. A put allocates a chunk whenever the queue spans one more than ever
  before, so on a bound stream the first time the device's thread is later
  than it has ever been, however long the program has run. To have that
  behind you, queue the most you will let build up once, at the start.
- The device's thread allocates a stream's history buffer once, at its first
  read of data.
- A put of 64 KiB or more is copied whole into a block of its own,
  allocated on every call (`SDL_PutAudioStreamData`,
  `src/audio/SDL_audiocvt.c:878-885`), outside the stream's lock; the test
  pins it at 1 allocation.
- `Stream.putPlanarSamples` interleaves on SDL's stack up to 1,024 bytes
  and allocates a block above that, on every call.
- A stream's properties group (`Stream.getProperties`), on the first call.
- `audio.DeviceId.getName`, SDL's per-thread copy on a thread's first read.
- Each frame a camera captures: SDL's camera thread sets the frame's
  rotation property (`src/camera/SDL_camera.c:932`), which allocates the
  property and a copy of its name on every set (`SDL_SetFloatProperty`,
  `src/SDL_properties.c:454`, and `SDL_PrivateSetProperty`, `:343`), and
  a frame that needs converting or scaling is copied on that thread. None
  of it runs on the caller's thread: `Camera.acquireFrame` and
  `Frame.release` move a surface between SDL's lists and allocate
  nothing. That is read from SDL's source, not measured: SDL has no
  virtual camera, so no frame can be acquired headless.

## GPU

The frame path is: acquire a command buffer, record (passes, binds,
uniform pushes, draws), acquire the swapchain texture, submit. Every
wrapper on it is one call into SDL and nothing else: no lock, no
allocation, and in ReleaseFast no check beyond a bind's or a uniform
push's slot and length when they are not known at compile time (see
"What the wrappers compile to" below). In Debug and ReleaseSafe each command-buffer and
pass method also compares the current thread's ID with the acquiring
thread's (`SDL_GetCurrentThreadID`, no lock), and the swapchain calls
check the main thread (`SDL_IsMainThread`, no lock).

### Locks

Counted with a breakpoint on each of SDL's lock functions
(`SDL_LockMutex`, `SDL_TryLockMutex`, both read-write lock modes and
spinlocks, at their `_REAL` names, since SDL's own code calls those)
between two marker functions around each call, on macOS (Metal), with the
cocoa video driver, a 64x64 offscreen target and a hidden window for the
swapchain, from the third frame on:

| Step | Metal: locks | Which (`src/gpu/metal/SDL_gpu_metal.m`) |
|---|---:|---|
| `Device.acquireCommandBuffer` | 1 | the command-buffer pool (`:2145`) |
| recording: a render pass, pipeline, vertex buffer, sampler, a vertex and a fragment uniform push, a draw | 2 | the uniform-buffer pool, once per stage's first push in the command buffer (`:2171`); begin, bind and draw take none |
| `CommandBuffer.acquireSwapchainTexture`, `waitAndAcquireSwapchainTexture` | 4 | not the backend's: SDL finds the window's swapchain data through the window's properties, a read lock on SDL's object table (the window check, `src/video/SDL_video.c:2917`), one on the properties table and one on the group's own table, and the group's mutex (`src/SDL_properties.c:520-531`); waiting on a frame in flight adds the disposal lock and the fence pool's (`:3548`, `:3380`) |
| `CommandBuffer.submit` | 3 to 6 | the submit lock (`:4077`), the fence pool for the submission's fence (`:2115`), the disposal lock (`:3548`); and for each earlier command buffer the GPU has finished, its uniform buffers (`:3434`) and itself (`:3517`) back to their pools and, when its fence is no longer held, the fence (`:3380`) |
| `CommandBuffer.submitAndAcquireFence` | 3 to 6 | the same |
| `Device.waitForFences` | 1 | the disposal lock (`:3548`) |
| `Device.release(fence)` | 0 or 1 | the fence pool, when nothing else holds the fence (`:3380`); a fence is held by its command buffer until a later submit cleans that buffer |
| `Device.waitForIdle` | 6 | the submit lock (`:4182`), and the cleaning above for every command buffer in flight |

So a steady Metal frame with one command buffer takes 6 of SDL's locks
on acquire and record and 5 or 6 on submit, all uncontended on one
thread, plus 4 lookups when it draws to a window.

The other backends, read from SDL's source and not measured:

- **Vulkan** (`src/gpu/vulkan/SDL_gpu_vulkan.c`). Acquire takes the
  command-buffer lock (`:9646`); the command pool is per thread, looked up
  in a hash table with no lock of its own, and made (allocated) on a
  thread's first acquire (`:9549-9608`). Beginning a render pass takes the
  render-pass cache's lock and the framebuffer cache's (`:7294`, `:7392`)
  every time. A stage's first uniform push takes the uniform-buffer pool's
  (`:7758`). Submit takes the submit lock (`:10798`), the fence pool's
  (`:10456`), and for each finished command buffer the uniform-buffer and
  command-buffer pools' (`:10573`, `:10641`) and the disposal lock
  (`:10476`); when SDL has marked an allocation empty, also the
  allocator's (`:10929`). Cleaning runs only on a submit that acquired a
  swapchain texture, or on any submit when no window is claimed
  (`:10794-10796`).
- **Direct3D 12** (`src/gpu/d3d12/SDL_gpu_d3d12.c`). Acquire takes the
  command-buffer lock (`:7540`); the first draw in a command buffer the
  two GPU descriptor-heap pools' (`:5088-5090`, `:2416`); a stage's first
  uniform push the uniform-buffer pool's (`:4615`);
  submit the submit lock (`:7991`), the fence pool's (`:1530`) and,
  cleaning, the uniform-buffer, command-buffer and disposal locks
  (`:7904`, `:7955`, `:7757`). These are read from the source: no test
  counts them.

### Allocations

Measured through the counting allocator (`gpu_test.zig`):

- a frame of acquire, a render pass with pipeline, vertex buffer, sampler
  and both uniform pushes, a draw, and submit, waited on with
  `waitForIdle`: **0** after one frame of warm-up;
- the same frame submitted with a fence, waited on and released, and then
  `waitForIdle`: **0** after one frame of warm-up;
- frames that wait on their fence alone: at most 4 in 64 frames on Metal,
  all of them once, at whichever frame first finds the one before it not yet
  cleaned. A fence's wait puts nothing back in SDL's pools; the next submit
  does (`SDL_gpu_metal.m:4119-4126`), so there are two command buffers and
  two fences in turn, and the GPU's speed decides when the second are made;
- a presenting frame on a hidden window (wait for and acquire the
  swapchain texture, clear it, submit), finished by the GPU before the
  next: **0** after four frames, once SDL's fences and the command buffer's
  window list (`:3940-3944`) have grown. A program that does not wait
  allocates again the first time more frames are in flight than ever before.

What does allocate, on every backend: SDL's pools grow to the largest frame
seen (command buffers, uniform buffers, fences, the per-command buffer lists
of used resources), so a frame bigger than any before it allocates once; and
creating any resource, pipeline or shader allocates. Vulkan makes a command
pool on each thread's first acquire. The list of submitted command buffers is
reallocated on every submit with 3 or more in flight on Direct3D 12
(`SDL_gpu_d3d12.c:8082-8088`) and 15 on Vulkan
(`SDL_gpu_vulkan.c:10769-10775`). Direct3D 12 without unrestricted buffer
pitch makes a GPU buffer for each texture upload or download whose rows are
not a multiple of 256 bytes or whose offset is not one of 512 (`:6070-6131`,
`:6380-6433`). The tests that pin these zeros pass on Metal, and on Vulkan over
a software driver in the `gpu-vulkan` step ([docs/testing.md](testing.md)). Direct3D 12 has not been measured: the
hosted `gpu-warp` job clears and copies, and counts nothing.

### What the wrappers compile to

Disassembled from a ReleaseFast object of exported functions, each making
one wrapper call (arm64, Zig 0.17.1). `drawIndexedPrimitives` is the
argument moves and a tail call to `SDL_DrawGPUIndexedPrimitives`.
`pushVertexUniformData(0, &value)` with a 16-byte struct is three moves
(slot 0, the pointer, length 16) and a tail call to
`SDL_PushGPUVertexUniformData`: the length check folds away because the
size is known. `bindVertexBuffers(0, &.{ a, b })` with a literal is the
caller's own array on the stack and the call, with no check.
`bindVertexBuffers(first, slice)` with both at run time keeps the slot
invariant, two compares and a branch to the panic, then the tail call:

```
cmp   w1, #0x10          ; first_slot <= 16
b.hi  panic
mov   w8, #0x10
sub   w8, w8, w1
cmp   x3, x8             ; len <= 16 - first_slot
b.hi  panic
b     _SDL_BindGPUVertexBuffers
```

A runtime-length uniform slice keeps its one compare against 32,768.
Nothing else is added: no thread check, no copy, no second call.

The measurement program for the lock counts is not kept in the
repository; it called the Zig API with an lldb breakpoint command
counting SDL's lock functions between two marker functions.

## I/O streams

A stream has no lock. `iostream.IoStream`'s `read`, `write`, `seek`,
`tell`, `getSize`, `getStatus`, `readInt` and `writeInt` allocate nothing
over memory, and neither do the `std.Io` reader and writer, whose buffer is
the caller's (`iostream_test.zig` pins both). The writer passes std's padding
on in runs of its buffer's length, not a byte at a time. A file's stream may
allocate its C library's buffer on the first transfer, outside SDL's
allocator.

`IoStream.print` allocates and frees one block in SDL per call
(`SDL_vasprintf`), and more for a text over 100 bytes: print through
`IoStream.writer` where that matters. A stream over dynamic memory
reallocates and sets a property each time it outgrows its chunk, 1,024
bytes unless `SDL_PROP_IOSTREAM_DYNAMIC_CHUNKSIZE_NUMBER` says otherwise.

Opening, closing, loading and saving allocate and wait for the disk, and
`flush` waits until the disk has the data: none belongs in a frame.

## Asynchronous I/O and processes

`asyncio.Queue.getResult` allocates nothing when no outcome is ready, and a
test pins that on an idle queue. Collecting an outcome frees the task's
record. Collecting the last one before a file's close, as each `loadFile`'s
read is, queues the close (`src/io/SDL_asyncio.c:231-241`). `waitResult` is
the same, and blocks. `File.read`, `File.write` and `File.close` each
allocate one record in SDL (`src/io/SDL_asyncio.c:107`, `:168`), and
`Queue.loadFile` one for its read, one for its close, the file's buffer and
what opening the file takes.

Queueing any task, a close from `getResult` among them, starts another
worker when none is idle and there are fewer than the pool's limit, up to 8
(`src/io/generic/SDL_asyncio_generic.c:163-178`), and SDL allocates for a
thread. An idle worker leaves after 30 seconds, all but one, so this can come
back later in a run.

`File.getSize`, `Queue.open`, `Queue.loadFile`, and on Windows `File.read`,
ask the file system on the calling thread: open files outside the frame. The
other calls take only mutexes held for a few instructions. A program that
takes one outcome a frame falls behind: take them until null, and the rest
next frame, since null is also what a loaded file's close reads as.

`process.Process.poll` makes one system call and allocates nothing.
Starting a process, `read` and `wait` block, and are not for a frame.
Starting one also waits for any other being started on another thread.

## Files, storage and dialogs

`filesystem` and `storage` go to the disk on the calling thread, so none of
their calls belongs in a frame, with three exceptions:

- `filesystem.getBasePath` and `getUserFolder` ask the system on their first
  call (each folder's own first) and return SDL's cached string after that:
  no allocation and no system call. `filesystem_test.zig` pins the base
  path's.
- `Storage.ready`, which a loading screen asks every frame, is one call
  through the storage's interface; the backends SDL has on desktops answer
  true without looking at anything.

What allocates, all through SDL: each `getPrefPath` and `getCurrentDirectory`
(the caller's string); each generic storage operation, which builds the full
path (`GENERIC_INTERNAL_CreateFullPath`,
`src/storage/generic/SDL_genericstorage.c:27`), a rename and a copy two, and
`getSpaceRemaining` none; each enumeration, for its path; each glob, one full
path per entry looked at, two when it ignores case, and one block for the
result. `Storage.readFile` asks for the file's size first, one path and one
`stat` more than SDL's read. The wrappers allocate nothing of their own but
two blocks: for a storage from `storage.open`, a directory's name while it is
enumerated, unless it is the root; and for each dialog a small record, from
`show` until `chosen` has returned.

`Window.destroy` looks for a dialog the window belongs to: one uncontended
lock when none is open.

A dialog without a parent window blocks the main thread on macOS until the
user closes it (`src/dialog/cocoa/SDL_cocoadialog.m:210`): give it one.

## Threads and locks

Read from SDL's source, and the first row pinned by tests with nobody else
at the locks (`mutex_test.zig`, `thread_test.zig`, `atomic_test.zig`):

| Call | Allocates |
|---|---|
| locking, unlocking, waiting on and signalling a mutex, a reader-writer lock, a semaphore or a condition; `SpinLock` where it does not wait long; the barriers; `Tls.get`, and `Tls.set` once the thread has room for the slot | nothing |
| on Windows, a thread's first wait of more than 32 tries in `SpinLock.lock`, and its first wait in `InitState` | a timer SDL keeps with the thread, in the thread's storage |
| `mutex.create` and the other three | one block each; a semaphore on macOS three, being a mutex, a condition and its own |
| a thread's first `Tls.set`, and one past the room SDL made (four slots at a time) | the thread's storage, grown |
| `Thread.getName`, the first read of a name on a thread | a copy, and the thread's table of them |
| `thread.create` | the thread's record and name, and a properties group freed before it returns |

The first `thread.create`, timer, asynchronous I/O queue or file dialog also
starts and ends one thread when it comes from SDL's main thread, to ask SDL
whether it has a main thread at all (docs/threading.md).

`Mutex.destroy` and `RwLock.destroy` take and release the lock once more
than SDL does. `InitState.shouldInit` on an initialised state reads two
atomics and the thread's ID, with no lock.

## Memory, sorting and the environment

`memory.allocator` adds nothing to `SDL_malloc` for an alignment of 8 or
less. More than that takes up to twice the alignment and 8 bytes on top, and
growing such a block always moves it.

`sort.bsearch` allocates nothing, and a test pins it. `sort.qsort` allocates
one item's memory and frees it in every call with two items or more
(`src/stdlib/SDL_qsort.c:410`), and compares each item with itself first.
`std.sort.pdq` and `std.sort.block` allocate nothing.

`environment.getenv` and `Environment.getVariable` take the set's mutex, look
the name up, and find the value among the thread's own strings. The first
time a thread reads a value SDL allocates a copy, which it keeps until the
thread ends, so a value that changes every frame grows that memory every
frame. Read variables once, at start.

`iconv.Converter.convert` allocates nothing in SDL, and a test pins it; on
Linux the C library's iconv does the work, and its memory is its own.
`iconv.string` opens a converter, allocates the text and grows it by doubling.

## Text

Nothing in `zplatform.text` allocates or takes a lock, by reading SDL's
source, but for what a `format` method that `text.print` calls does itself.
`text.print` formats a text that ends with "..." twice, to tell whether it
was cut. `text.findIgnoreCase` tries every position in turn: its time grows
with the product of the two lengths at worst. `text.stepBack` reads the last
4 bytes of the text at most.

## Random numbers and math

Every function of `random` and `math` is one call into SDL and allocates
nothing: the random functions are a multiply and an add on the state
(`src/stdlib/SDL_random.c`), and the math functions are the C library's
(`src/stdlib/SDL_stdlib.c`). This is read from the source, not measured.
A draw from a `random.State` takes no lock, and neither does one from SDL's
own generator, which is why that one is for a single thread. SDL's seed from
the clock, taken by `srand(0)` or the first draw of an unseeded generator,
reads the performance counter once.

## System queries

None of these is for a frame's loop, except the processor's features once
known:

| Call | What it costs |
|---|---|
| `cpu_info.has*`, `getSimdAlignment`, `getNumLogicalCores`, `getSystemRam`, `getSystemPageSize` | the first call finds out, and the features' first may allocate to read its hint; later ones read a static |
| `cpu_info.getCacheLineSize` | asks the processor or the system each time, and on Linux may open a file under `/sys` |
| `power.getInfo` | on Linux, D-Bus calls it waits for, up to 0.3 seconds each, and files; it allocates |
| `locale.getPreferred` | one block for the caller, and SDL's copy of the hint when it is set |
| `misc.openUrl` | starts a program; on Linux it first waits for D-Bus, as long as that does by default, and under Wayland for the compositor, with no limit |
| `system.getSandbox` | the first call reads the environment, which allocates; later ones read a static |
| `system.setLinuxThreadPriority` and `setLinuxThreadPriorityAndPolicy` | a system call; when the kernel refuses, or for `.realtime`, D-Bus calls it waits for |

A Windows message hook runs once per message and an X11 event hook once per
event, inside the pump. The wrapper adds a call and no allocation.

## Trays

Nothing in `zplatform.tray` is for every frame: change an entry when what it
shows changes. Each call finds its handle by walking a list of the entries
alive.

- While a user has a tray's menu open, macOS and Windows run it in a loop of
  their own inside the pump: `pump`, `drain`, `poll` and the rest do not
  return until it closes (on Windows `TrackPopupMenu`,
  `src/tray/windows/SDL_tray.c:126`).
- On Linux each pump also runs one step of SDL's GTK context and one of
  GLib's default context while a tray is alive (`src/core/unix/SDL_gtk.c`,
  `SDL_UpdateGtk`), and `events.wait` wakes every 50 ms to do it
  (`src/events/SDL_events.c:63`, `:1582-1584`).
- `getEntryCount`, `getEntryAt`, `getChecked`, `getEnabled`, `setChecked` and
  `setEnabled` ask SDL's allocator for nothing. Inserting an entry takes a
  record, SDL's entry and its list; `setLabel` at least two blocks on Windows;
  `setIcon` at least two copies of the image. What AppKit, Win32 and GTK
  allocate is their own.

## The dynamic API's jump

SDL is built with its dynamic API on (design section 2). Each public
function is then a stub that loads its entry from SDL's jump table and jumps
there: on arm64, `adrp`, `ldr` and `br`, three instructions before the
implementation runs. The implementation keeps SDL's internal name,
`SDL_GetVersion_REAL` for `SDL_GetVersion`, as an ordinary symbol of the
static library, so `bench/dynapi.zig` calls both from the same loop: the
public name, as `zplatform.c` and every wrapper call it, and the
implementation directly, as a build without the dynamic API would.

On an Apple M3 Max (macOS 27.2.1, Zig 0.17.1, ReleaseFast for the benchmark
and for SDL), each row the median of shakedown's 31 samples, and the table
the median of five runs of the program:

| Function | Public name | Implementation | The jump |
|---|---:|---:|---:|
| `SDL_GetVersion` (returns a constant) | 1.116 ns | 0.835 ns | 0.28 ns |
| `SDL_GetTicksNS` (reads the clock) | 11.755 ns | 11.527 ns | 0.23 ns |

The jump costs about a quarter of a nanosecond, roughly one cycle, and
2% of the cheapest call that does work. `timer.getTicks`, the Zig API's
wrapper, measured 11.731 ns in the same runs: the same as the raw call, as
section 8 of the design requires.

The loop calls one function from one call site, so the jump's target is
always predicted: this is its floor. A program whose calls into SDL are
scattered over many sites can also pay an occasional mispredicted indirect
branch. To measure again, `zig build bench` runs the program, and
`zig-out/bench/dynapi` runs it alone.
