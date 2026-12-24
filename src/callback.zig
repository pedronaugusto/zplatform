//! Callbacks: thunks, made at compile time, that let SDL call a method on a
//! Zig context.
//!
//! SDL takes a callback as a C function pointer plus a `void *userdata`. A
//! thunk is a `callconv(.c)` function made for one context type and one
//! method. It turns `userdata` back into the context and calls the method
//! with SDL's other arguments, in SDL's order. The caller writes no
//! `callconv(.c)` and no `*anyopaque` cast.
//!
//! - A callback SDL calls only during one call (`SDL_qsort_r`,
//!   `SDL_EnumerateDirectory`) takes `context: anytype`. `once` makes the
//!   pair, from a pointer or from a value it keeps for the call.
//! - A callback SDL stores (hint observers, timers, event watches) takes a
//!   pointer to a context that outlives the registration. `stored` makes a
//!   `Token` that holds the pair SDL needs for removal, so the removal
//!   cannot name a different pair.
//!
//! The method is a `pub fn` of the context's type. It takes SDL's arguments
//! and returns SDL's return type, each either as SDL's own type or as a Zig
//! type the thunk converts without loss (`takes` and `gives` list them):
//!
//! - a typed ID, flag word or aegis unit for SDL's integer of the same size;
//! - `?E` for an exhaustive enum `E` of that size, null for a value `E` has
//!   no field for;
//! - `?[:0]const u8` for SDL's C string, which costs one `strlen`;
//! - `?*H` for SDL's pointer to its opaque type `T`, where `H` is the API's
//!   handle for it (an opaque declaring `Raw = T`, as `video.Window`).
//!
//! An error union does not compile: nothing unwinds into C. A thunk
//! allocates nothing.
//!
//! SDL's `userdata` is the first `void *` parameter of the callback type.
//! That holds for every SDL callback type that has one, including those that
//! put it last (`SDL_HitTest`, `SDL_AssertionHandler`).

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");

/// The C function pointer type inside SDL's callback type `Callback`
/// (`?*const fn (...) callconv(.c) R`).
pub fn Function(comptime Callback: type) type {
    return switch (@typeInfo(Callback)) {
        .optional => |optional| Function(optional.child),
        .pointer => |pointer| switch (@typeInfo(pointer.child)) {
            .@"fn" => Callback,
            else => @compileError(@typeName(Callback) ++ " is not an SDL callback type"),
        },
        else => @compileError(@typeName(Callback) ++ " is not an SDL callback type"),
    };
}

fn signature(comptime Callback: type) std.lang.Type.Fn {
    return @typeInfo(@typeInfo(Function(Callback)).pointer.child).@"fn";
}

/// The index of SDL's `userdata` parameter: the first `void *`.
fn userdataIndex(comptime Callback: type) ?usize {
    inline for (signature(Callback).param_types, 0..) |param, index| {
        if (param == ?*anyopaque) return index;
    }
    return null;
}

/// Why `method` on the context `Context` cannot serve as the callback
/// `Callback`, or null when it can. `Context` is the single-item pointer SDL
/// carries as `userdata`. `thunk` refuses to compile with this message.
pub fn problem(comptime Callback: type, comptime Context: type, comptime method: []const u8) ?[]const u8 {
    const sdl = signature(Callback);
    if (userdataIndex(Callback) == null) return @typeName(Callback) ++ " has no void * userdata parameter";
    const pointer = switch (@typeInfo(Context)) {
        .pointer => |pointer| pointer,
        else => return "a context reaches SDL as a pointer, not " ++ @typeName(Context),
    };
    if (pointer.size != .one) return "a context reaches SDL as a single-item pointer, not " ++ @typeName(Context);
    const Child = pointer.child;
    switch (@typeInfo(Child)) {
        .@"struct", .@"union", .@"enum", .@"opaque" => {},
        else => return @typeName(Child) ++ " has no methods; a context is a struct, union, enum or opaque",
    }
    if (!@hasDecl(Child, method)) return @typeName(Child) ++ " has no public method " ++ method;
    const Method = @TypeOf(@field(Child, method));
    const zig = switch (@typeInfo(Method)) {
        .@"fn" => |f| f,
        else => return @typeName(Child) ++ "." ++ method ++ " is not a function",
    };
    if (zig.param_types.len != sdl.param_types.len) return @typeName(Child) ++ "." ++ method ++
        " must take the context and every SDL argument but userdata, in SDL's order";
    const Self = zig.param_types[0] orelse return @typeName(Child) ++ "." ++ method ++ " must not be generic";
    if (Self != Child and Self != *const Child and Self != *Child)
        return @typeName(Child) ++ "." ++ method ++ " must take the context first";
    if (Self == *Child and pointer.attrs.@"const")
        return @typeName(Child) ++ "." ++ method ++ " takes *" ++ @typeName(Child) ++ ", but the context is const";
    const index = userdataIndex(Callback).?;
    for (sdl.param_types, 0..) |param, i| {
        if (i == index) continue;
        const at = if (i < index) i + 1 else i;
        const Param = zig.param_types[at] orelse return @typeName(Child) ++ "." ++ method ++ " must not be generic";
        if (!takes(param.?, Param)) return @typeName(Child) ++ "." ++ method ++ " takes " ++ @typeName(Param) ++
            " where SDL passes " ++ @typeName(param.?) ++ "; " ++ conversions;
    }
    const Returned = zig.return_type orelse return @typeName(Child) ++ "." ++ method ++ " must not be generic";
    const Expected = sdl.return_type.?;
    if (@typeInfo(Returned) == .error_union) return @typeName(Child) ++ "." ++ method ++
        " returns an error union; a callback cannot return an error into SDL, so it handles it and returns " ++
        @typeName(Expected);
    if (!gives(Returned, Expected)) return @typeName(Child) ++ "." ++ method ++ " returns " ++ @typeName(Returned) ++
        " where SDL takes " ++ @typeName(Expected) ++ "; " ++ conversions;
    return null;
}

const conversions = "a handler uses SDL's own type, a non-exhaustive enum or packed struct of the integer's size, " ++
    "?E for an exhaustive enum E of that size, ?[:0]const u8 for a C string, or ?*H for SDL's pointer to an opaque type " ++
    "whose API handle H declares it as Raw";

/// Whether a handler may take SDL's argument of type `C` as `Zig`: the same
/// type, or one the thunk converts without loss (`fromC`).
pub fn takes(comptime C: type, comptime Zig: type) bool {
    if (Zig == C) return true;
    if (C == ?[*:0]const u8) return Zig == ?[:0]const u8;
    if (isHandle(C, Zig)) return true;
    if (@typeInfo(C) != .int) return false;
    return switch (@typeInfo(Zig)) {
        .@"enum" => |e| e.mode == .nonexhaustive and @bitSizeOf(e.tag_type) == @bitSizeOf(C),
        .@"struct" => |s| s.layout == .@"packed" and @bitSizeOf(Zig) == @bitSizeOf(C),
        .optional => |o| switch (@typeInfo(o.child)) {
            .@"enum" => |e| e.mode == .exhaustive and @bitSizeOf(e.tag_type) == @bitSizeOf(C),
            else => false,
        },
        else => false,
    };
}

/// Whether a handler may return `Zig` where SDL takes `C`: the same type, or
/// an enum or packed struct of the integer's size, whose every value SDL can
/// take.
pub fn gives(comptime Zig: type, comptime C: type) bool {
    if (Zig == C) return true;
    if (@typeInfo(C) != .int) return false;
    return switch (@typeInfo(Zig)) {
        .@"enum" => |e| @bitSizeOf(e.tag_type) == @bitSizeOf(C),
        .@"struct" => |s| s.layout == .@"packed" and @bitSizeOf(Zig) == @bitSizeOf(C),
        else => false,
    };
}

/// Whether `Zig` is `?*H` for SDL's `?*T`, where `H` is an API handle: an
/// opaque type that declares `Raw = T`, SDL's opaque type, so that a `*H`
/// is SDL's pointer (`*video.Window` for `SDL_Window *`).
fn isHandle(comptime C: type, comptime Zig: type) bool {
    const c_child = switch (@typeInfo(C)) {
        .optional => |o| switch (@typeInfo(o.child)) {
            .pointer => |p| if (p.size == .one and !p.attrs.@"const") p.child else return false,
            else => return false,
        },
        else => return false,
    };
    const zig_child = switch (@typeInfo(Zig)) {
        .optional => |o| switch (@typeInfo(o.child)) {
            .pointer => |p| if (p.size == .one and !p.attrs.@"const") p.child else return false,
            else => return false,
        },
        else => return false,
    };
    if (@typeInfo(c_child) != .@"opaque" or @typeInfo(zig_child) != .@"opaque") return false;
    return @hasDecl(zig_child, "Raw") and zig_child.Raw == c_child;
}

/// SDL's argument `value` as the handler's type `Zig`, which `takes` allows.
inline fn fromC(comptime Zig: type, value: anytype) Zig {
    const C = @TypeOf(value);
    if (Zig == C) return value;
    if (C == ?[*:0]const u8) return if (value) |string| std.mem.span(string) else null;
    // safe: isHandle allows only the API's name for SDL's own opaque type, so the pointer is SDL's, unchanged.
    if (comptime isHandle(C, Zig)) return @ptrCast(value);
    return switch (@typeInfo(Zig)) {
        // safe: takes() allows only an enum whose every bit pattern is a value, of C's size.
        .@"enum" => |e| if (comptime isScalar(Zig))
            Zig.fromRaw(@as(e.tag_type, @bitCast(value)))
        else
            @fromBackingInt(@as(e.tag_type, @bitCast(value))),
        // safe: takes() allows only a packed struct of C's size, read bit for bit.
        .@"struct" => @bitCast(value),
        // safe: the enum's tag has C's size; a value with no field is null.
        .optional => |o| std.enums.fromInt(o.child, @as(@typeInfo(o.child).@"enum".tag_type, @bitCast(value))),
        else => comptime unreachable, // unreachable: takes() allows no other type
    };
}

/// The handler's result `value` as SDL's type `C`, which `gives` allows.
inline fn toC(comptime C: type, value: anytype) C {
    if (@TypeOf(value) == C) return value;
    // An aegis scalar gives up its value only through its own API.
    const bitsOf = comptime if (isScalar(@TypeOf(value))) scalarBits else backingBits;
    // safe: gives() allows only an enum or packed struct of C's size, passed bit for bit.
    return @bitCast(bitsOf(value));
}

/// An aegis scalar's value, through its API.
inline fn scalarBits(value: anytype) @TypeOf(value).Representation {
    return value.raw();
}

/// An enum's or packed struct's bits.
inline fn backingBits(value: anytype) @TypeOf(@backingInt(value)) {
    return @backingInt(value);
}

/// Whether `T` is an aegis scalar (a unit, a count), whose value goes in and
/// out through `fromRaw` and `raw`.
fn isScalar(comptime T: type) bool {
    return @typeInfo(T) == .@"enum" and @hasDecl(T, "aegis_scalar");
}

/// A `callconv(.c)` function of SDL's callback type `Callback` that calls
/// `method` on the context `userdata` points at. `Context` is that pointer's
/// type. The method takes the context (by value or pointer) and then SDL's
/// other arguments in SDL's order, and returns SDL's return type, each as
/// SDL's type or one `takes` and `gives` allow.
pub fn thunk(comptime Callback: type, comptime Context: type, comptime method: []const u8) Function(Callback) {
    if (comptime problem(Callback, Context, method)) |why| @compileError(why);
    const sdl = signature(Callback);
    const index = comptime userdataIndex(Callback).?;
    const R = sdl.return_type.?;
    const P = comptime params: {
        var types: [sdl.param_types.len]type = undefined;
        for (sdl.param_types, 0..) |param, i| types[i] = param.?;
        break :params types;
    };
    const Child = @typeInfo(Context).pointer.child;
    const Method = @TypeOf(@field(Child, method));
    const by_value = @typeInfo(Method).@"fn".param_types[0].? == Child;

    const Call = struct {
        inline fn call(args: @Tuple(&P)) R {
            // safe: userdata is the context pointer this thunk was registered with.
            const context: Context = @ptrCast(@alignCast(args[index].?));
            var forwarded: std.meta.ArgsTuple(Method) = undefined;
            forwarded[0] = if (by_value) context.* else context;
            inline for (0..P.len) |i| {
                if (i == index) continue;
                const at = if (i < index) i + 1 else i;
                forwarded[at] = fromC(@TypeOf(forwarded[at]), args[i]);
            }
            return toC(R, @call(.always_inline, @field(Child, method), forwarded));
        }
    };
    return switch (P.len) {
        1 => struct {
            fn f(a0: P[0]) callconv(.c) R {
                return Call.call(.{a0});
            }
        }.f,
        2 => struct {
            fn f(a0: P[0], a1: P[1]) callconv(.c) R {
                return Call.call(.{ a0, a1 });
            }
        }.f,
        3 => struct {
            fn f(a0: P[0], a1: P[1], a2: P[2]) callconv(.c) R {
                return Call.call(.{ a0, a1, a2 });
            }
        }.f,
        4 => struct {
            fn f(a0: P[0], a1: P[1], a2: P[2], a3: P[3]) callconv(.c) R {
                return Call.call(.{ a0, a1, a2, a3 });
            }
        }.f,
        5 => struct {
            fn f(a0: P[0], a1: P[1], a2: P[2], a3: P[3], a4: P[4]) callconv(.c) R {
                return Call.call(.{ a0, a1, a2, a3, a4 });
            }
        }.f,
        6 => struct {
            fn f(a0: P[0], a1: P[1], a2: P[2], a3: P[3], a4: P[4], a5: P[5]) callconv(.c) R {
                return Call.call(.{ a0, a1, a2, a3, a4, a5 });
            }
        }.f,
        else => @compileError(@typeName(Callback) ++ " has more parameters than any SDL callback type"),
    };
}

/// The function and userdata for a callback SDL calls only during one call.
/// A pointer context is passed as it is. A value context is kept here, so
/// the pair must stay in the caller's frame until SDL returns.
pub fn Once(comptime Callback: type, comptime method: []const u8, comptime Context: type) type {
    const by_pointer = switch (@typeInfo(Context)) {
        .pointer => |pointer| pointer.size == .one,
        else => false,
    };
    const Pointer = if (by_pointer) Context else *Context;
    return struct {
        const Self = @This();

        /// The context, as `once` was given it.
        context: Context,

        /// The C function to hand SDL.
        pub fn function(_: *const Self) Function(Callback) {
            return comptime thunk(Callback, Pointer, method);
        }

        /// The userdata to hand SDL beside `function`.
        pub fn userdata(self: *Self) ?*anyopaque {
            // safe: the thunk casts back to Pointer, restoring the constness removed here.
            return if (by_pointer) @constCast(self.context) else &self.context;
        }
    };
}

/// The pair for a callback SDL calls only during one call: `method` on
/// `context`, which is a pointer or a value. Keep the result in a `var` and
/// pass `function()` and `userdata()` to SDL.
pub fn once(comptime Callback: type, comptime method: []const u8, context: anytype) Once(Callback, method, @TypeOf(context)) {
    return .{ .context = context };
}

/// A stored callback's registration: the function and userdata SDL was
/// given, kept for the call that removes it.
///
/// A wrapper calls `commit` once SDL accepts the pair and `release` once SDL
/// has dropped it. Safe builds count committed tokens not yet released, and
/// `live` reports the count, so a test fails on a registration that was
/// never removed.
pub fn Token(comptime Callback: type) type {
    return struct {
        const Self = @This();

        /// The C function SDL was given.
        function: Function(Callback),
        /// The userdata SDL was given: the context pointer.
        userdata: ?*anyopaque,

        /// Counts this registration as live in safe builds, and returns it.
        pub fn commit(self: Self) Self {
            if (counted) _ = registrations.fetchAddWrapping(.fromRaw(1), .monotonic);
            return self;
        }

        /// Ends this registration's count in safe builds.
        pub fn release(self: Self) void {
            _ = self;
            if (counted) _ = registrations.fetchSubWrapping(.fromRaw(1), .monotonic);
        }
    };
}

/// The registration for a callback SDL stores: `method` on the context that
/// `context` points at. The context must stay valid and in place until the
/// registration is removed.
pub fn stored(comptime Callback: type, comptime method: []const u8, context: anytype) Token(Callback) {
    const Context = @TypeOf(context);
    const by_pointer = switch (@typeInfo(Context)) {
        .pointer => |pointer| pointer.size == .one,
        else => false,
    };
    if (!by_pointer) @compileError("a stored callback takes a pointer to its context, which outlives the registration, not " ++
        @typeName(Context));
    return .{
        .function = comptime thunk(Callback, Context, method),
        // safe: the thunk casts back to Context, restoring the constness removed here.
        .userdata = @constCast(context),
    };
}

/// `context`, a pointer to the caller's context, seen as a `*View`: the
/// same pointer under an adapter type of the wrapper's, whose methods take
/// SDL's arguments in SDL's shape and call the context's own (an audio
/// stream's `get` turns SDL's `int` counts into `usize`). `contextOf` turns the
/// view back. Constness is removed here, as SDL's userdata removes it.
pub fn view(comptime View: type, context: anytype) *View {
    if (@typeInfo(View) != .@"opaque") @compileError("a view is an opaque adapter type, not " ++ @typeName(View));
    // safe: View is opaque, so nothing reads through the pointer but contextOf, which restores the context's type and constness.
    return @ptrCast(@constCast(context));
}

/// The context a `view` was made from, as its own pointer type `Context`.
pub fn contextOf(comptime Context: type, adapter: anytype) Context {
    // safe: the adapter pointer was made by view() from a Context, and SDL hands it back unchanged.
    return @ptrCast(@alignCast(adapter));
}

/// A userdata that is a number and no address, seen as a `*View`: for a callback
/// that the system may still call after its registration has ended. A freed
/// address could come back as another context by then, and one kept for good
/// would be memory lost with each registration; the caller counts `number` up
/// and gives none twice, so an old one finds nothing. It must not be 0.
pub fn numbered(comptime View: type, number: usize) *View {
    if (@typeInfo(View) != .@"opaque") @compileError("a number stands for an opaque type, which nothing reads through, not " ++ @typeName(View));
    aegis.assert.invariant(number != 0, "zplatform.callback: a userdata's number starts at 1");
    // safe: View is opaque, so nothing reads through the pointer, and the number is not null.
    return @ptrFromInt(number);
}

/// Committed registrations not yet released, across the process. Null in
/// ReleaseFast and ReleaseSmall, where nothing is counted.
pub fn live() ?usize {
    if (!counted) return null;
    return registrations.load(.monotonic).raw();
}

/// Whether registrations are counted: in zplatform's safe builds.
const counted = builtin.optimize.runtimeSafety();

const Registrations = aegis.units.Count(struct {}, usize);

var registrations: aegis.Atomic(Registrations) = .init(.fromRaw(0));
