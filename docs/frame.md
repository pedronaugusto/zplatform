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
| `events.pollEvent` | empty | 3: the callbacks lock, and the queue lock twice (pump with SDL's poll sentinel, then the take) |
| `events.pollEvent`, until it returns null | 16 events | 19 in all: the callbacks lock once, the queue lock 18 times |
| `events.pollEvents(buffer)` | empty | 2: the callbacks lock and the queue lock |
| `events.pollEvents(buffer)` | 16 events | 2, the same: one pump, then one take of the whole batch |
| `events.pushEvent` | any | 1 each: the queue lock, plus the watch list's lock when a filter or watch is set |

`pollEvent` pumps on its first call and again after each call that found
the queue empty, so a loop that polls until null takes the queue lock
N + 2 times for N events.
`pollEvents` takes it once per frame whatever N is, up to `buffer.len`
events, and is the per-frame path zplatform recommends.

A filter set with `events.setFilter` and each watch from `events.addWatch`
run under the watch list's lock (`SDL_event_watchers.lock`), on the thread
that queues the event, once per event. Both setters say so.

### Time

On an Apple M3 Max, with SDL from the Debug test build (unoptimised C, so an
upper bound), 200,000 calls on an empty queue:

| Call | Time per call |
|---|---|
| `SDL_PollEvent` | 137 ns |
| `SDL_PumpEvents` then `SDL_PeepEvents(GETEVENT)` (what `pollEvents` does) | 68 ns |

With 16 user events pushed each frame, 20,000 frames, the frame with the
pushes included took 1.6 µs with a `pollEvent` loop and 1.1 µs with
`pollEvents`. These are SDL's own costs: the wrappers add a compare on the
return value and nothing else.

### Allocations

Polling allocates nothing, on an empty queue and on a queue holding pushed
user events: `events_test.zig` pins `pollEvent` and `pollEvents` at zero
allocations through the counting allocator, after a warm-up that lets SDL
fill its free list of queue entries. Events that carry text (text input,
editing, drops) are different: SDL copies their text into per-thread
temporary memory, freed by the next poll, so a frame with text input
allocates once per such event.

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

What does allocate, outside the per-frame path:

- The first read on a thread of each distinct name, path, serial or Apple
  symbol name: SDL keeps a per-thread copy of every such string
  (`SDL_GetPersistentString`, `src/SDL_utils.c:482`), freed when the thread
  ends or SDL quits. The same string read again on that thread allocates
  nothing.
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
the wrapper allocates nothing. `Device.getDeviceInfo` allocates on every
call: SDL copies the backend's strings into the device's record again each
time (`CopyHIDDeviceInfo`, `src/hidapi/SDL_hidapi.c:1103`, called at
`:1676`), so it is not for a frame's loop. `hid.enumerate` builds a list
SDL allocates, freed by `DeviceList.deinit`. HIDAPI reads need a device
attached, so no HIDAPI path is measured here.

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
  playback device, with SDL's audio thread draining it at the same time,
  also at zero: the count is process-wide, so the device thread's
  mixing is included.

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
- A put of 64 KiB or more is copied whole into a block of its own,
  allocated on every call (`SDL_PutAudioStreamData`,
  `src/audio/SDL_audiocvt.c:878-885`), outside the stream's lock; the test
  pins it at 1 allocation.
- `Stream.putPlanarSamples` interleaves on SDL's stack up to 1,024 bytes
  and allocates a block above that, on every call.
- A stream's properties group (`Stream.getProperties`), on the first call;
  `Stream.unbind` reads it, so the first unbind of a stream makes it.
- `AudioDeviceId.getName`, SDL's per-thread copy on a thread's first read.
- Each frame a camera captures: SDL's camera thread sets the frame's
  rotation property (`src/camera/SDL_camera.c:932`), which allocates the
  property and a copy of its name on every set (`SDL_SetFloatProperty`,
  `src/SDL_properties.c:454`, and `SDL_PrivateSetProperty`, `:343`), and
  a frame that needs converting or scaling is copied on that thread. None
  of it runs on the caller's thread: `Camera.acquireFrame` and
  `Frame.release` move a surface between SDL's lists and allocate
  nothing. That is read from SDL's source, not measured: SDL has no
  virtual camera, so no frame can be acquired headless.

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
2% of the cheapest call that does work. `timer.getTicksNs`, the Zig API's
wrapper, measured 11.731 ns in the same runs: the same as the raw call, as
section 8 of the design requires.

The loop calls one function from one call site, so the jump's target is
always predicted: this is its floor. A program whose calls into SDL are
scattered over many sites can also pay an occasional mispredicted indirect
branch. To measure again, `zig build bench` runs the program, and
`zig-out/bench/dynapi` runs it alone.
