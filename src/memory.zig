//! The memory seam: SDL's allocations through a Zig allocator.
//!
//! `set` installs a `std.mem.Allocator` with `SDL_SetMemoryFunctions`. SDL
//! keeps its allocator as four process-wide function pointers, so the seam
//! is process-wide too, and so are its counts.
//!
//! SDL frees a block with whatever function is installed when it frees it.
//! A block SDL allocated before `set` would be freed by the Zig allocator,
//! which corrupts it. `set` therefore refuses unless SDL reports no live
//! allocation. SDL counts its live allocations only when it is compiled with
//! `SDL_TRACK_ALLOCATION_COUNT`. Without that, `SDL_GetNumAllocations`
//! returns -1, nothing can prove SDL has not allocated, and `set` refuses
//! with `error.CountingDisabled`.
//!
//! Each block carries a 16-byte header before the memory SDL sees, because
//! SDL's `free` and `realloc` pass no size, and a Zig allocator needs one.
//! Blocks are aligned to 16 bytes, as `malloc`'s are on every target SDL
//! builds for here.
//!
//! The seam counts every request SDL makes of it. `counts` reads the counts,
//! so a test can prove a path makes no allocation.
//!
//! Not covered: SDL's static storage; SDL's per-thread error message, which
//! SDL allocates with the C library's functions so that it survives
//! `SDL_SetMemoryFunctions`; and what the OS allocates for SDL.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");

/// Why `set` refused.
pub const SetError = error{
    /// SDL holds live allocations, which the Zig allocator would be asked to
    /// free. Call `set` before any other SDL call.
    AlreadyAllocated,
    /// SDL does not count its allocations (`SDL_GetNumAllocations` returns
    /// -1), so the seam cannot prove that SDL has not allocated yet.
    CountingDisabled,
    /// The allocator is one known not to be thread-safe. SDL allocates on
    /// its own threads.
    NotThreadSafe,
    /// SDL refused the functions.
    SdlFailed,
};

/// Why `reset` refused.
pub const ResetError = error{
    /// The seam is not installed.
    NotInstalled,
    /// Blocks the seam handed SDL are still live, and SDL's own functions
    /// would be asked to free them.
    StillAllocated,
    /// SDL refused the functions.
    SdlFailed,
};

/// Installs `allocator` as SDL's allocator. Call it before any other SDL
/// call, from one thread.
///
/// It refuses with `error.AlreadyAllocated` while SDL holds a live
/// allocation, and with `error.CountingDisabled` when SDL cannot say.
/// `allocator` must be thread-safe, since SDL allocates on its own threads.
/// The one non-thread-safe allocator that is detected is
/// `std.heap.FixedBufferAllocator.allocator()`. `allocator` must stay valid
/// until `reset` succeeds, or for the rest of the process.
pub fn set(allocator: std.mem.Allocator) SetError!void {
    if (allocator.vtable.alloc == &std.heap.FixedBufferAllocator.alloc) return error.NotThreadSafe;
    const outstanding = c.stdinc.SDL_GetNumAllocations();
    if (outstanding < 0) return error.CountingDisabled;
    if (outstanding > 0) return error.AlreadyAllocated;
    if (!live.load(.acquire).eql(.fromRaw(0))) return error.AlreadyAllocated;
    backing = allocator;
    if (!c.stdinc.SDL_SetMemoryFunctions(sdlMalloc, sdlCalloc, sdlRealloc, sdlFree)) return error.SdlFailed;
    state.store(.installed, .release);
}

/// Restores SDL's own allocator. It refuses with `error.StillAllocated`
/// while any block the seam handed SDL is live, which is the case while SDL
/// is initialised and after most SDL calls (hints, properties, per-thread
/// storage). Call it from one thread with no SDL thread running.
pub fn reset() ResetError!void {
    if (state.load(.acquire) != .installed) return error.NotInstalled;
    if (!live.load(.acquire).eql(.fromRaw(0))) return error.StillAllocated;
    var malloc_func: c.stdinc.SDL_malloc_func = null;
    var calloc_func: c.stdinc.SDL_calloc_func = null;
    var realloc_func: c.stdinc.SDL_realloc_func = null;
    var free_func: c.stdinc.SDL_free_func = null;
    c.stdinc.SDL_GetOriginalMemoryFunctions(&malloc_func, &calloc_func, &realloc_func, &free_func);
    if (!c.stdinc.SDL_SetMemoryFunctions(malloc_func, calloc_func, realloc_func, free_func)) return error.SdlFailed;
    state.store(.removed, .release);
}

/// Whether the seam is SDL's allocator now.
pub fn installed() bool {
    return state.load(.acquire) == .installed;
}

/// What SDL has asked of the seam since the process started.
pub const Counts = struct {
    /// Requests for memory: each `malloc`, `calloc` and `realloc`, whether
    /// it succeeded or not.
    allocations: u64,
    /// Blocks freed with `free`.
    frees: u64,
    /// Blocks handed to SDL and not yet freed.
    live: usize,
};

/// The seam's counts now. They change only while the seam is installed.
/// Other threads' SDL calls (the audio and timer threads) count too.
pub fn counts() Counts {
    return .{
        .allocations = requested.load(.monotonic).raw(),
        .frees = freed.load(.monotonic).raw(),
        .live = live.load(.monotonic).raw(),
    };
}

//=============================================================================
// The four functions SDL calls
//=============================================================================

/// Every block is aligned like `malloc`'s on the 64-bit targets SDL builds
/// for here, and its header keeps that alignment for the memory after it.
const alignment: std.mem.Alignment = .@"16";
const header_size = alignment.toByteUnits();

const Header = extern struct {
    /// Bytes taken from the backing allocator, header included.
    total: usize,
    /// `magic`, checked on free in safe builds: a block without it was not
    /// handed out by the seam.
    magic: usize,
};

comptime {
    std.debug.assert(@sizeOf(Header) <= header_size);
}

const magic: usize = 0x7a70_6d65; // "zpme"

const State = enum(u8) { never, installed, removed };

const Requests = aegis.units.Count(struct {}, u64);
const Frees = aegis.units.Count(struct {}, u64);
const Blocks = aegis.units.Count(struct {}, usize);

var backing: std.mem.Allocator = undefined;
var state: aegis.Atomic(State) = .init(.never);
var requested: aegis.Atomic(Requests) = .init(.fromRaw(0));
var freed: aegis.Atomic(Frees) = .init(.fromRaw(0));
var live: aegis.Atomic(Blocks) = .init(.fromRaw(0));

/// A block as the backing allocator handed it out: the header, then the
/// memory SDL sees.
const Block = []align(header_size) u8;

fn headerOf(block: Block) *Header {
    return std.mem.bytesAsValue(Header, block[0..@sizeOf(Header)]);
}

/// A new block of `size` bytes for SDL, as the memory SDL sees, or null.
fn allocate(size: usize) ?[]u8 {
    const total = std.math.add(usize, header_size, size) catch return null;
    const block = backing.alignedAlloc(u8, alignment, total) catch return null;
    headerOf(block).* = .{ .total = total, .magic = magic };
    _ = live.fetchAddWrapping(.fromRaw(1), .monotonic);
    return block[header_size..];
}

/// The block whose memory SDL holds at `payload`. This is the C boundary:
/// SDL hands back only the address it was given, so the block is found
/// `header_size` bytes before it, and its length in its header.
fn blockOf(payload: *anyopaque) Block {
    // safe: every pointer SDL holds from the seam is header_size bytes into a block aligned to header_size.
    const memory: [*]align(header_size) u8 = @ptrCast(@alignCast(payload));
    const base = memory - header_size;
    const header = std.mem.bytesAsValue(Header, base[0..@sizeOf(Header)]);
    if (builtin.optimize.runtimeSafety()) aegis.assert.invariant(
        header.magic == magic,
        "zplatform.memory: SDL freed a block the seam did not hand out; memory.set ran after SDL had allocated",
    );
    return base[0..header.total];
}

fn release(block: Block) void {
    backing.free(block);
    _ = live.fetchSubWrapping(.fromRaw(1), .monotonic);
}

fn sdlMalloc(size: usize) callconv(.c) ?*anyopaque {
    _ = requested.fetchAddWrapping(.fromRaw(1), .monotonic);
    const memory = allocate(size) orelse return null;
    return memory.ptr;
}

fn sdlCalloc(count: usize, size: usize) callconv(.c) ?*anyopaque {
    _ = requested.fetchAddWrapping(.fromRaw(1), .monotonic);
    const len = std.math.mul(usize, count, size) catch return null;
    const memory = allocate(len) orelse return null;
    @memset(memory, 0);
    return memory.ptr;
}

fn sdlRealloc(memory: ?*anyopaque, size: usize) callconv(.c) ?*anyopaque {
    _ = requested.fetchAddWrapping(.fromRaw(1), .monotonic);
    const payload = memory orelse {
        const fresh = allocate(size) orelse return null;
        return fresh.ptr;
    };
    const block = blockOf(payload);
    const total = std.math.add(usize, header_size, size) catch return null;
    // Grow or shrink in place where the backing allocator can. The header
    // moves with the bytes.
    if (backing.remap(block, total)) |moved| {
        headerOf(moved).total = total;
        return moved[header_size..].ptr;
    }
    const fresh = allocate(size) orelse return null;
    const kept = @min(block.len - header_size, size);
    @memcpy(fresh[0..kept], block[header_size..][0..kept]);
    release(block);
    return fresh.ptr;
}

fn sdlFree(memory: ?*anyopaque) callconv(.c) void {
    const payload = memory orelse return;
    _ = freed.fetchAddWrapping(.fromRaw(1), .monotonic);
    release(blockOf(payload));
}
