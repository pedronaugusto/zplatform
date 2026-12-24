//! Memory SDL hands back. `Owned` holds what SDL documents as the caller's
//! to free, `OwnedStrings` a list of strings that is, and `Strings` one that
//! SDL keeps. `idSlice` and `pointerSlice` view SDL's terminated arrays as
//! slices, whether the caller owns the array or SDL keeps it, and `bytes`
//! a buffer SDL sized. `handOver` goes the other way: memory SDL frees.
//!
//! SDL ends every array of IDs with a 0 and every array of pointers with a
//! NULL, and most functions also report the count. With a count the view
//! costs nothing; safe builds also check that the terminator sits at the
//! count.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");

/// Memory SDL allocated and documents as the caller's to free. `Slice` is
/// the slice type the caller reads, such as `[]const JoystickID` or
/// `[:0]const u8`.
///
/// Free it with `deinit`, which calls `SDL_free`. It is not a slice, so
/// handing it to a `std.mem.Allocator` does not compile.
pub fn Owned(comptime Slice: type) type {
    switch (@typeInfo(Slice)) {
        .pointer => |pointer| if (pointer.size != .slice) @compileError("Owned takes a slice type, not " ++ @typeName(Slice)),
        else => @compileError("Owned takes a slice type, not " ++ @typeName(Slice)),
    }
    return struct {
        const Self = @This();

        /// The memory. SDL's allocator owns it until `deinit`.
        items: Slice,

        /// Takes ownership of `items`, which SDL allocated and documents as
        /// the caller's to free. `items.ptr` must be the pointer SDL
        /// returned, even when `items` is empty.
        pub fn adopt(items: Slice) Self {
            return .{ .items = items };
        }

        /// Frees the memory with `SDL_free`. `items` is invalid afterwards.
        /// Any thread may call it.
        pub fn deinit(self: Self) void {
            // safe: SDL_free takes the pointer SDL returned, as void *; constness is the reader's view only, and an array of pointers is memory like any other.
            c.stdinc.SDL_free(@ptrCast(@constCast(self.items.ptr)));
        }
    };
}

/// A UTF-8 string SDL allocated and documents as the caller's to free.
pub const OwnedString = Owned([:0]const u8);

/// A list of strings that SDL keeps, read in place: an event's candidates,
/// the paths a dialog hands its callback. What hands one out says how long
/// it lasts.
pub const Strings = struct {
    /// SDL's array.
    items: []const ?[*:0]const u8,

    /// How many strings there are.
    pub fn len(self: Strings) usize {
        return self.items.len;
    }

    /// String `index`, which must be below `len`. An entry SDL left null
    /// reads as "".
    pub fn at(self: Strings, index: usize) [:0]const u8 {
        return borrowed(self.items[index]) orelse "";
    }
};

/// A list of strings that SDL allocated, list and strings in one block, and
/// documents as the caller's to free. Free it with `deinit`; the strings end
/// with it.
pub const OwnedStrings = struct {
    /// The strings. SDL's allocator owns them until `deinit`.
    list: Strings,

    /// Takes ownership of `array`, SDL's NULL-terminated list of `count`
    /// strings, or of as many as come before the NULL where SDL reported no
    /// count. `array` must be the pointer SDL returned.
    pub fn adopt(array: [*:null]?[*:0]u8, count: ?c_int) OwnedStrings {
        const strings = terminated(array, count);
        // safe: a pointer to bytes that may be written has the layout of one to bytes that may not.
        return .{ .list = .{ .items = @ptrCast(strings) } };
    }

    /// How many strings there are.
    pub fn len(self: OwnedStrings) usize {
        return self.list.len();
    }

    /// String `index`, which must be below `len`.
    pub fn at(self: OwnedStrings, index: usize) [:0]const u8 {
        return self.list.at(index);
    }

    /// Frees the list and its strings with `SDL_free`. Any thread may call
    /// it.
    pub fn deinit(self: OwnedStrings) void {
        // safe: SDL_free takes the pointer SDL returned, as void *; constness is the reader's view only.
        c.stdinc.SDL_free(@ptrCast(@constCast(self.list.items.ptr)));
    }
};

/// The IDs of a 0-terminated ID array that SDL returned, as `Id`. `Id` is
/// SDL's integer type for the ID, or an `enum` backed by it. `count` is the
/// count SDL reported, or null to find the terminating 0.
///
/// The slice views SDL's array and copies nothing. It lives as long as the
/// array does.
pub fn idSlice(comptime Id: type, array: anytype, count: ?c_int) []const Id {
    const Element = @typeInfo(@TypeOf(array)).pointer.child;
    comptime {
        const sentinel = @typeInfo(@TypeOf(array)).pointer.sentinel() orelse
            @compileError("idSlice takes SDL's 0-terminated array, [*:0]T");
        if (sentinel != 0) @compileError("idSlice takes SDL's 0-terminated array, [*:0]T");
        const Backing = switch (@typeInfo(Id)) {
            .@"enum" => |info| info.tag_type,
            .int => Id,
            else => @compileError("an ID is SDL's integer type or an enum backed by it, not " ++ @typeName(Id)),
        };
        if (Backing != Element) @compileError(@typeName(Id) ++ " is not backed by " ++ @typeName(Element));
    }
    // safe: Id has Element's size and bits (checked above), so the slice keeps its length.
    return @ptrCast(terminated(array, count));
}

/// The pointers of a NULL-terminated pointer array that SDL returned, each
/// one non-null. `count` is the count SDL reported, or null to find the
/// terminating NULL.
///
/// The slice views SDL's array and copies nothing. It lives as long as the
/// array does.
pub fn pointerSlice(array: anytype, count: ?c_int) []const Pointee(@TypeOf(array)) {
    // safe: ?*T and *T have one layout, and every element before the terminator is non-null.
    return @ptrCast(terminated(array, count));
}

/// `*T` for SDL's NULL-terminated array type `[*:null]?*T`.
fn Pointee(comptime Array: type) type {
    const info = @typeInfo(Array).pointer;
    const sentinel = info.sentinel() orelse
        @compileError("pointerSlice takes SDL's NULL-terminated array, [*:null]?*T");
    if (sentinel != null) @compileError("pointerSlice takes SDL's NULL-terminated array, [*:null]?*T");
    return @typeInfo(info.child).optional.child;
}

/// A terminated array as a slice up to its terminator: SDL's count, or the
/// terminator found by scanning when there is none. This is the C boundary:
/// SDL's array is a many-item pointer, and its count is SDL's word. The
/// sentinel slice checks in safe builds that the terminator sits at the
/// count.
fn terminated(array: anytype, count: ?c_int) Terminated(@TypeOf(array)) {
    const reported = count orelse return std.mem.span(array);
    const len = aegis.int.cast(usize, reported) catch
        aegis.assert.never("SDL reported a negative count beside an array");
    const terminator = comptime @typeInfo(@TypeOf(array)).pointer.sentinel().?;
    return array[0..len :terminator];
}

/// The sentinel slice of SDL's terminated array type `Array` (`[*:s]const T`).
fn Terminated(comptime Array: type) type {
    const info = @typeInfo(Array).pointer;
    return [:info.sentinel().?]const info.child;
}

/// The `size` bytes at `data`, a buffer SDL returned or passed as `void *`
/// beside its size in bytes (an ICC profile, clipboard data, a virtual
/// joystick's effect). The slice views SDL's buffer and copies nothing.
pub fn bytes(data: *const anyopaque, size: usize) []const u8 {
    // safe: SDL reports the buffer's size in bytes, and bytes need no alignment.
    const many: [*]const u8 = @ptrCast(data);
    return many[0..size];
}

/// The `size` bytes at `data`, writable: a buffer SDL keeps as `void *` for
/// the caller to write in place (a surface's pixels), at the size the
/// caller computed from SDL's own fields. The slice views SDL's buffer and
/// copies nothing.
pub fn writableBytes(data: *anyopaque, size: usize) []u8 {
    // safe: the size is the buffer's in bytes, from SDL's fields, and bytes need no alignment.
    const many: [*]u8 = @ptrCast(data);
    return many[0..size];
}

/// The first `len` items of type `T` in memory SDL mapped for the caller
/// (a GPU transfer buffer), writable, at the length the caller gives: SDL
/// reports no size beside the mapping. The address's alignment for `T` is
/// checked in safe builds. The slice views SDL's mapping and copies
/// nothing.
pub fn mapped(comptime T: type, data: *anyopaque, len: usize) []T {
    // safe: the caller sizes the mapping, SDL's mappings start at the buffer's base (64-byte-aligned at least on Vulkan and Direct3D 12; Metal documents no alignment), and @alignCast checks it in safe builds.
    const many: [*]T = @ptrCast(@alignCast(data));
    return many[0..len];
}

/// The numbers at `list` up to its first zero one: a list an SDL property
/// holds as `void *` and SDL documents as ended by a 0 (a renderer's texture
/// formats). The slice views SDL's list and copies nothing.
pub fn zeroEnded(comptime T: type, list: *anyopaque) [:0]const T {
    if (@typeInfo(T) != .int) @compileError("zeroEnded takes SDL's integer type, not " ++ @typeName(T));
    // safe: SDL documents the property as an array of T with a 0 behind it, which has T's alignment.
    const items: [*:0]const T = @ptrCast(@alignCast(list));
    return std.mem.span(items);
}

/// The `count` items at `array`, an array SDL keeps beside its own count of
/// them (a palette's colors). The slice views SDL's array and copies
/// nothing.
pub fn counted(comptime T: type, array: [*]const T, count: usize) []const T {
    return array[0..count];
}

/// The `count` items at `array`, writable: a buffer SDL passes beside its
/// own count of them for the caller to change in place (an audio device's
/// mix, handed to its postmix callback). The slice views SDL's buffer and
/// copies nothing.
pub fn writableCounted(comptime T: type, array: [*]T, count: usize) []T {
    return array[0..count];
}

/// `strings` as SDL takes a list of C strings (`const char *const *`): the
/// same array, whose type rules out NULL, as SDL's nullable pointers.
pub fn cStrings(strings: []const [*:0]const u8) [*]const ?[*:0]const u8 {
    // safe: ?[*:0]const u8 has [*:0]const u8's layout, NULL being no valid string pointer.
    return @ptrCast(strings.ptr);
}

/// `pointers` as SDL takes a list of object pointers (`T * const *`, as
/// `SDL_BindAudioStreams` takes its streams): the same array, whose type
/// rules out NULL, as SDL's nullable pointers.
pub fn nullablePointers(comptime T: type, pointers: []const *T) [*]const ?*T {
    // safe: ?*T has *T's layout, NULL being no valid object pointer.
    return @ptrCast(pointers.ptr);
}

/// The text at `data`, which SDL returned as a `char *` for text of any
/// encoding, as `Unit`s up to its first zero one. The slice views SDL's
/// buffer and copies nothing. `data` must be an SDL_malloc block that holds
/// whole units and a zero unit after them (`SDL_iconv_string` ends its text
/// with four zero bytes).
pub fn terminatedText(comptime Unit: type, data: [*]u8) [:0]const Unit {
    switch (Unit) {
        u8, u16, u32 => {},
        else => @compileError("a text's unit is u8, u16 or u32, not " ++ @typeName(Unit)),
    }
    // safe: an SDL_malloc block is aligned for any of the three, and the caller says a zero unit ends the text.
    const units: [*:0]const Unit = @ptrCast(@alignCast(data));
    return std.mem.span(units);
}

/// `items` as SDL takes an array it changes in place through a `void *`
/// (`SDL_qsort_r`), beside their count and size.
pub fn itemsPointer(comptime T: type, items: []T) *anyopaque {
    // safe: SDL moves the items as bytes, by the size it is given beside them.
    return @ptrCast(items.ptr);
}

/// `items` as SDL takes an array it reads through a `const void *`
/// (`SDL_bsearch_r`), beside their count and size.
pub fn constItemsPointer(comptime T: type, items: []const T) *const anyopaque {
    // safe: SDL only finds an item's address in them, by the size it is given beside them.
    return @ptrCast(items.ptr);
}

/// A copy of the `T` at `pointer`, which SDL passes as a `const void *` with
/// no promise of its alignment (a comparison's argument).
pub fn load(comptime T: type, pointer: *const anyopaque) T {
    // safe: SDL passes the address of a T, or of a byte copy of one, and align(1) asks nothing of it.
    const unaligned: *align(1) const T = @ptrCast(pointer);
    return unaligned.*;
}

/// `data` as SDL takes a buffer it only reads through a non-const
/// `void *` (an asynchronous write's bytes). SDL writes nothing to it.
pub fn readOnly(data: []const u8) *anyopaque {
    // safe: the wrapper that calls this says SDL only reads the buffer, so removing its constness changes nothing.
    return @ptrCast(@constCast(data.ptr));
}

/// `list`, a NULL-terminated list of C strings (`const char *const *`), as
/// the pointer an SDL property holds. SDL reads it as the list it is.
pub fn listPointer(list: [:null]const ?[*:0]const u8) *anyopaque {
    // safe: SDL casts the property's pointer back to const char *const * and only reads through it.
    return @ptrCast(@constCast(list.ptr));
}

/// The SDL object of opaque type `T` at `pointer`, which an SDL property
/// holds as `void *` and SDL documents as a `T *` (a process's error
/// stream).
pub fn objectPointer(comptime T: type, pointer: *anyopaque) *T {
    if (@typeInfo(T) != .@"opaque") @compileError("objectPointer takes SDL's opaque type, not " ++ @typeName(T));
    // safe: SDL documents the property as a T *, and an opaque type has no alignment to keep.
    return @ptrCast(pointer);
}

/// The struct `T` at `pointer`: one the package put in an SDL property as
/// `void *` from a `*T`, or a block of `@sizeOf(T)` bytes from `SDL_malloc`,
/// not yet written.
pub fn structPointer(comptime T: type, pointer: *anyopaque) *T {
    if (@typeInfo(T) != .@"struct") @compileError("structPointer takes a struct, not " ++ @typeName(T));
    // safe: the property holds the address of a T, and SDL_malloc aligns a block for any type.
    return @ptrCast(@alignCast(pointer));
}

/// `function`, which SDL found by name in a shared library, as the function
/// pointer type `Function` the caller says it has. `Function` must name its
/// calling convention, since a library's functions never have Zig's own.
pub fn functionPointer(comptime Function: type, function: *const fn () callconv(.c) void) Function {
    comptime {
        const wanted = "a library's function is a *const fn (...) callconv(.c) R (or the convention it was built with), not ";
        const info = switch (@typeInfo(Function)) {
            .pointer => |pointer| if (pointer.size == .one and pointer.attrs.@"const") @typeInfo(pointer.child) else @compileError(wanted ++ @typeName(Function)),
            else => @compileError(wanted ++ @typeName(Function)),
        };
        const convention = switch (info) {
            .@"fn" => |f| f.attrs.@"callconv",
            else => @compileError(wanted ++ @typeName(Function)),
        };
        switch (convention) {
            .auto, .@"inline", .async, .naked => @compileError(wanted ++ @typeName(Function)),
            else => {},
        }
    }
    // safe: the library's function has the type the caller names; nothing at run time can check it.
    return @ptrCast(function);
}

/// A copy of `items` with `terminator` after them, in memory from SDL's
/// allocator, which SDL frees: what a callback returns where SDL takes
/// ownership of a list (EGL's attribute lists). Null when the memory cannot
/// be had, or its size overflows.
pub fn handOver(comptime T: type, items: []const T, terminator: T) ?[*]T {
    const len = std.math.add(usize, items.len, 1) catch return null;
    const size = std.math.mul(usize, len, @sizeOf(T)) catch return null;
    const block = c.stdinc.SDL_malloc(size) orelse return null;
    // safe: SDL_malloc's blocks are aligned for any type, and this one holds len items.
    const list: [*]T = @ptrCast(@alignCast(block));
    @memcpy(list[0..items.len], items);
    list[items.len] = terminator;
    return list;
}

/// `handOver` for a text: a copy of `text` with a zero behind it, as the slice
/// that ends there. Null when the memory cannot be had.
pub fn handOverText(text: []const u8) ?[:0]u8 {
    const copy = handOver(u8, text, 0) orelse return null;
    return copy[0..text.len :0];
}

/// A copy of `string` for the caller to free, from SDL's allocator, or null
/// when the memory cannot be had: for a string of SDL's that another call may
/// free.
pub fn copied(string: [*:0]const u8) ?OwnedString {
    return .adopt(std.mem.span(c.stdinc.SDL_strdup(string) orelse return null));
}

/// A string SDL keeps, as a slice, or null for SDL's NULL. It copies
/// nothing; the caller's doc comment says how long SDL keeps the string.
pub fn borrowed(string: ?[*:0]const u8) ?[:0]const u8 {
    return if (string) |s| std.mem.span(s) else null;
}

/// A string for SDL, or SDL's NULL for null. SDL copies what it keeps.
pub fn cString(string: ?[:0]const u8) ?[*:0]const u8 {
    return if (string) |s| s.ptr else null;
}

/// `index` as SDL takes one, an `int`. One past the largest `int` is the
/// largest, which SDL refuses as it refuses any index past the end.
pub fn toIndex(index: usize) c_int {
    return aegis.int.cast(c_int, index) catch std.math.maxInt(c_int);
}

/// A count SDL returned as an `int`, from a function that has no failure to
/// report by a negative one.
pub fn fromCount(count: c_int) usize {
    return aegis.int.cast(usize, count) catch aegis.assert.never("SDL returned a negative count");
}

/// Closes `stream`, which `transfer` was done with, and returns the first of
/// the two that failed: a write a file has buffered reaches the system only
/// in the close. For a function that opens a stream of its own to write.
pub fn closeAfter(stream: anytype, transfer: anytype) @TypeOf(transfer) {
    const closed = stream.close();
    try transfer;
    return closed;
}
