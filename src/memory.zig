//! Memory between SDL and Zig, both ways: the memory seam, which is SDL's
//! allocations through a Zig allocator (`set`), and SDL's allocator for Zig
//! (`allocator`, `calloc`). What SDL returns as the caller's to free comes as
//! an `Owned` with its own `deinit`, and needs neither.
//!
//! **The seam.**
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
//!
//! **SDL's allocator for Zig.** `allocator` takes its memory from
//! `SDL_malloc`, or from the seam's Zig allocator once `set` has run. Its use
//! is memory SDL is to free, or a program that wants one heap. A slice of
//! length 0 is no block at all, and SDL must never be given one to free. A
//! block must be freed the way it was allocated: SDL's aligned blocks need
//! `SDL_aligned_free`, and `SDL_free` on one corrupts the heap (in a safe
//! build the seam, when installed, stops the program there). `allocator`
//! keeps the two apart by the alignment asked for.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const err = @import("error.zig");
const ownership = @import("ownership.zig");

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
    /// The allocator is `memory.allocator`, which asks SDL for its memory:
    /// each would call the other without end.
    UsesSdl,
    /// SDL refused the functions.
    SdlFailed,
};

/// Why `reset` refused.
pub const ResetError = error{
    /// The seam is not installed, or other code has put its own functions in
    /// its place, which `reset` would remove.
    NotInstalled,
    /// Blocks the seam handed SDL are still live, and SDL's own functions
    /// would be asked to free them.
    StillAllocated,
    /// SDL refused the functions.
    SdlFailed,
};

/// Installs `gpa` as SDL's allocator. Call it before any other SDL
/// call, from one thread.
///
/// It refuses with `error.AlreadyAllocated` while SDL holds a live
/// allocation, and with `error.CountingDisabled` when SDL cannot say.
/// `gpa` must be thread-safe, since SDL allocates on its own threads. The
/// one non-thread-safe allocator that is detected is
/// `std.heap.FixedBufferAllocator.allocator()`. `gpa` must stay valid until
/// `reset` succeeds, or for the rest of the process.
///
/// `gpa` must not get its memory from SDL. `memory.allocator` is refused
/// with `error.UsesSdl`; another allocator over it is not detected, and
/// recurses until the stack ends.
pub fn set(gpa: std.mem.Allocator) SetError!void {
    if (gpa.vtable.alloc == &std.heap.FixedBufferAllocator.alloc) return error.NotThreadSafe;
    if (gpa.vtable == allocator.vtable) return error.UsesSdl;
    const outstanding = c.stdinc.SDL_GetNumAllocations();
    if (outstanding < 0) return error.CountingDisabled;
    if (outstanding > 0) return error.AlreadyAllocated;
    if (!live.load(.acquire).eql(.fromRaw(0))) return error.AlreadyAllocated;
    backing = gpa;
    if (!c.stdinc.SDL_SetMemoryFunctions(sdlMalloc, sdlCalloc, sdlRealloc, sdlFree)) return error.SdlFailed;
    state.store(.installed, .release);
}

/// Restores SDL's own allocator. It refuses with `error.StillAllocated`
/// while any block the seam handed SDL is live, which is the case while SDL
/// is initialised and after most SDL calls (hints, properties, per-thread
/// storage). Call it from one thread with no SDL thread running.
pub fn reset() ResetError!void {
    if (!installed()) return error.NotInstalled;
    if (!live.load(.acquire).eql(.fromRaw(0))) return error.StillAllocated;
    var malloc_func: c.stdinc.SDL_malloc_func = null;
    var calloc_func: c.stdinc.SDL_calloc_func = null;
    var realloc_func: c.stdinc.SDL_realloc_func = null;
    var free_func: c.stdinc.SDL_free_func = null;
    c.stdinc.SDL_GetOriginalMemoryFunctions(&malloc_func, &calloc_func, &realloc_func, &free_func);
    if (!c.stdinc.SDL_SetMemoryFunctions(malloc_func, calloc_func, realloc_func, free_func)) return error.SdlFailed;
    state.store(.removed, .release);
}

/// Whether the seam is SDL's allocator now. False too when other code has
/// replaced any of SDL's four memory functions since `set`, even with one that
/// calls the seam's.
pub fn installed() bool {
    if (state.load(.acquire) != .installed) return false;
    var malloc_func: c.stdinc.SDL_malloc_func = null;
    var calloc_func: c.stdinc.SDL_calloc_func = null;
    var realloc_func: c.stdinc.SDL_realloc_func = null;
    var free_func: c.stdinc.SDL_free_func = null;
    c.stdinc.SDL_GetMemoryFunctions(&malloc_func, &calloc_func, &realloc_func, &free_func);
    return malloc_func == @as(c.stdinc.SDL_malloc_func, sdlMalloc) and
        calloc_func == @as(c.stdinc.SDL_calloc_func, sdlCalloc) and
        realloc_func == @as(c.stdinc.SDL_realloc_func, sdlRealloc) and
        free_func == @as(c.stdinc.SDL_free_func, sdlFree);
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

/// Blocks SDL has allocated and not freed, by any caller of its allocator,
/// `memory.allocator` among them. Null when SDL does not count them (it was
/// built without `SDL_TRACK_ALLOCATION_COUNT`). SDL counts with or without
/// the seam, so a program without one can look for leaks.
pub fn getNumAllocations() ?usize {
    return aegis.int.cast(usize, c.stdinc.SDL_GetNumAllocations()) catch null;
}

//=============================================================================
// SDL's allocator for Zig
//=============================================================================

/// SDL's allocator as a Zig allocator, for any alignment. Any thread may use
/// it, as long as the functions under it allow that, as the C library's and
/// the seam's do.
///
/// A block asked for with an alignment of 8 or less comes from `SDL_malloc`,
/// so SDL may be given it to free. That is the most `SDL_malloc` promises on
/// every target. One with more comes from `SDL_aligned_alloc`, which takes up
/// to twice the alignment and 8 bytes on top, and must be freed here or with
/// `SDL_aligned_free`, never `SDL_free`. The alignment asked for decides, not
/// the address: freeing a slice cast to another alignment frees it the wrong
/// way.
///
/// **A slice of length 0 is no block of SDL's: never give SDL its pointer to
/// free.** Zig does not ask an allocator for no bytes, and makes up an
/// address, as it does for a type of size 0. SDL would free that address. For
/// a list that may be empty, `calloc` gives a real block for a `count` of 0.
///
/// `set` refuses while a block from here is live, and `reset` while one from
/// here is live that was allocated after `set`.
///
/// An allocation that fails is `error.OutOfMemory`, and usually leaves SDL's
/// message in `lastError` too.
pub const allocator: std.mem.Allocator = .{ .ptr = undefined, .vtable = &SdlAllocator.vtable };

const SdlAllocator = struct {
    const vtable: std.mem.Allocator.VTable = .{ .alloc = alloc, .resize = resize, .remap = remap, .free = free };

    /// Whether `SDL_malloc` promises `wanted`: it promises the smaller of
    /// `alignof(max_align_t)` and two pointers, which is 8 or 16.
    fn plain(wanted: std.mem.Alignment) bool {
        return wanted.compare(.lte, .@"8");
    }

    fn alloc(_: *anyopaque, len: usize, wanted: std.mem.Alignment, _: usize) ?[*]u8 {
        const block = if (plain(wanted))
            c.stdinc.SDL_malloc(len)
        else
            c.stdinc.SDL_aligned_alloc(wanted.toByteUnits(), len);
        // safe: SDL's block holds len bytes, and bytes need no alignment.
        return @ptrCast(block orelse return null);
    }

    /// In place only to shrink: SDL frees a block by its address alone, and
    /// says nothing of the room after it.
    fn resize(_: *anyopaque, block: []u8, _: std.mem.Alignment, new_len: usize, _: usize) bool {
        return new_len <= block.len;
    }

    fn remap(_: *anyopaque, block: []u8, wanted: std.mem.Alignment, new_len: usize, _: usize) ?[*]u8 {
        // SDL cannot resize an aligned block.
        if (!plain(wanted)) return if (new_len <= block.len) block.ptr else null;
        const moved = c.stdinc.SDL_realloc(block.ptr, new_len) orelse return null;
        // safe: SDL's block holds new_len bytes, and bytes need no alignment.
        return @ptrCast(moved);
    }

    fn free(_: *anyopaque, block: []u8, wanted: std.mem.Alignment, _: usize) void {
        if (plain(wanted)) c.stdinc.SDL_free(block.ptr) else c.stdinc.SDL_aligned_free(block.ptr);
    }
};

/// `count` items of `T` from SDL's allocator, every byte zero, the caller's
/// to free with `deinit`. SDL may be given `items.ptr` to free instead.
///
/// `T` must be a type that zero bytes are a value of (numbers, and arrays
/// and structs of them, optional pointers), aligned to 8 or less. Fails when
/// the memory, or its size, is too much. A `count` of 0 still allocates.
pub fn calloc(comptime T: type, count: usize) err.Error!ownership.Owned([]T) {
    comptime {
        if (@sizeOf(T) == 0) @compileError(@typeName(T) ++ " takes no memory");
        if (@alignOf(T) > 8) @compileError("SDL_calloc aligns to 8 on every target, less than " ++ @typeName(T) ++ " needs");
        if (!zeroIsValue(T)) @compileError("zero bytes are not known to be a " ++ @typeName(T));
    }
    const block = try err.nonNull(c.stdinc.SDL_calloc(count, @sizeOf(T)));
    // safe: SDL's block is aligned to 8, holds count items, and is zero, which T has as a value (checked above).
    const items: [*]T = @ptrCast(@alignCast(block));
    return .adopt(items[0..count]);
}

/// Whether zero bytes are known to be a value of `T`.
fn zeroIsValue(comptime T: type) bool {
    return switch (@typeInfo(T)) {
        .int, .float, .bool, .void => true,
        .optional => |optional| switch (@typeInfo(optional.child)) {
            .pointer => |pointer| pointer.size == .one or pointer.size == .many,
            else => false,
        },
        .array => |array| zeroIsValue(array.child) and
            // An array's sentinel is part of its bytes.
            if (array.sentinel()) |sentinel| std.meta.eql(sentinel, std.mem.zeroes(array.child)) else true,
        .@"struct" => |info| for (info.field_types) |Field| {
            if (!zeroIsValue(Field)) break false;
        } else true,
        else => false,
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
        "zplatform.memory: SDL freed a block the seam did not hand out; memory.set ran after SDL had allocated, or SDL_free was given a block that is not SDL_malloc's",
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
