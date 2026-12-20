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
