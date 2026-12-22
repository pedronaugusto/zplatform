//! Sorting and searching a slice with SDL's `SDL_qsort_r` and
//! `SDL_bsearch_r` (`SDL_stdinc.h`).
//!
//!     const ByAge = struct {
//!         pub fn compare(_: @This(), a: Person, b: Person) std.math.Order {
//!             return std.math.order(a.age, b.age);
//!         }
//!     };
//!     sort.qsort(Person, people, ByAge{});
//!
//! **Prefer `std.sort`**: `std.sort.pdq` and `std.sort.block` allocate nothing
//! and stay inside the slice, and `std.sort.binarySearch` searches. SDL's sort
//! is here for a program that needs the same final order as C code that sorts
//! the same items with it. It takes memory from SDL's allocator for every sort
//! of two items or more, and cannot report that there is none.
//!
//! The order comes from a method of a context, called on the calling thread
//! during the call only. No lock is held.
//!
//! Any thread may call either function, with items no other thread changes.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const ownership = @import("ownership.zig");

/// Sorts `items` in place, in the order `context.compare` gives. Items that
/// compare equal end in no particular order: the sort is not stable.
///
/// `context` is a value or a pointer whose type has
///
///     pub fn compare(self, a: T, b: T) std.math.Order
///
/// where `self` is the value or a pointer to it. The items are passed as
/// copies. It must not change `items`.
///
/// **The order must be consistent**: the same answer for the same two items
/// for the whole sort, and `.eq` for an item and itself. SDL checks no
/// bounds while it compares, so an order that breaks this makes it read and
/// write outside `items`. The usual mistake is a `.lt` for equal items,
/// which this function catches: it first compares every item with itself,
/// and stops the program, in every build, when one is not `.eq`. It also
/// stops the program before a comparison outside `items`. An order that
/// changes its answers during the sort is still not caught in every case. One
/// that is consistent but no order (a NaN equal to everything) leaves the
/// items in some order, all of them there.
///
/// `std.math.order` does not take a NaN: it is a panic in a safe build and
/// undefined behaviour in a fast one, before this function sees an answer.
/// Floats that may hold one need a comparison that gives it a place.
///
/// SDL allocates room for one item, and frees it. **When that memory cannot
/// be had SDL does not report it: it writes through a null pointer**
/// (UPSTREAM.md). Do not sort per frame with it.
pub fn qsort(comptime T: type, items: []T, context: anytype) void {
    comptime checkContext(T, @TypeOf(context));
    var sorter: Sorter(T, @TypeOf(context)) = .{
        .context = context,
        .start = @intFromPtr(items.ptr),
        .end = @intFromPtr(items.ptr) + items.len * @sizeOf(T),
    };
    for (items) |item| aegis.assert.invariant(
        sorter.context.compare(item, item) == .eq,
        "zplatform.sort: qsort's compare did not return .eq for an item and itself",
    );
    var compare = callback.once(c.stdinc.SDL_CompareCallback_r, "compare", &sorter);
    c.stdinc.SDL_qsort_r(ownership.itemsPointer(T, items), items.len, @sizeOf(T), compare.function(), compare.userdata());
}

/// The index of an item in `items` that `context.compare` finds equal to
/// `key`, or null when there is none. Which one, of several, is not said.
///
/// `context` is a value or a pointer whose type has
///
///     pub fn compare(self, key: Key, item: T) std.math.Order
///
/// which says where the key stands against the item: `.lt` when the key
/// comes before it. `items` must be in that order. When they are not, or the
/// answers contradict each other, the search may miss an item, and never
/// reads outside `items`. It allocates nothing.
pub fn bsearch(comptime Key: type, comptime T: type, key: Key, items: []const T, context: anytype) ?usize {
    comptime checkContext(T, @TypeOf(context));
    var searcher: Searcher(Key, T, @TypeOf(context)) = .{ .context = context, .key = key };
    var compare = callback.once(c.stdinc.SDL_CompareCallback_r, "compare", &searcher);
    // SDL only hands its key back to the comparison, which has its own.
    const found = c.stdinc.SDL_bsearch_r(&searcher, ownership.constItemsPointer(T, items), items.len, @sizeOf(T), compare.function(), compare.userdata()) orelse
        return null;
    return @divExact(@intFromPtr(found) - @intFromPtr(items.ptr), @sizeOf(T));
}

fn checkContext(comptime T: type, comptime Context: type) void {
    if (@sizeOf(T) == 0) @compileError("SDL divides by the size of an item, which is 0 for " ++ @typeName(T));
    const Child = switch (@typeInfo(Context)) {
        .pointer => |pointer| if (pointer.size == .one) pointer.child else Context,
        else => Context,
    };
    switch (@typeInfo(Child)) {
        .@"struct", .@"union", .@"enum", .@"opaque" => if (@hasDecl(Child, "compare")) return,
        else => {},
    }
    @compileError(@typeName(Context) ++ " has no public method compare, which gives the order as a std.math.Order");
}

/// What SDL calls during a sort: the caller's order, and where the items
/// are.
fn Sorter(comptime T: type, comptime Context: type) type {
    return struct {
        const Self = @This();

        context: Context,
        /// The address of the first item, and of the end after the last.
        start: usize,
        end: usize,

        pub fn compare(self: *Self, a: ?*const anyopaque, b: ?*const anyopaque) c_int {
            // SDL compares two items, or an item with its copy of one. When
            // neither is in the slice, it has walked out of it.
            aegis.assert.invariant(
                self.holds(a.?) or self.holds(b.?),
                "zplatform.sort: qsort's compare gave an inconsistent order, and SDL left the items",
            );
            // SDL's copy of an item has SDL_malloc's alignment, not T's.
            return sign(self.context.compare(ownership.load(T, a.?), ownership.load(T, b.?)));
        }

        fn holds(self: *const Self, item: *const anyopaque) bool {
            const address = @intFromPtr(item);
            return address >= self.start and address < self.end;
        }
    };
}

/// What SDL calls during a search: the caller's order, and the key.
fn Searcher(comptime Key: type, comptime T: type, comptime Context: type) type {
    return struct {
        const Self = @This();

        context: Context,
        key: Key,

        pub fn compare(self: *Self, _: ?*const anyopaque, item: ?*const anyopaque) c_int {
            return sign(self.context.compare(self.key, ownership.load(T, item.?)));
        }
    };
}

/// An order as C's comparisons give it.
fn sign(order: std.math.Order) c_int {
    return switch (order) {
        .lt => -1,
        .eq => 0,
        .gt => 1,
    };
}
