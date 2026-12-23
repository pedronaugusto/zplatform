//! Properties: SDL's named values, grouped under an ID (`SDL_properties.h`).
//!
//! SDL hands some objects' details out as properties, and takes options for
//! its "create with properties" functions as properties. A group is a
//! `Properties`, and every function here is one of its methods.
//!
//! SDL names each of its own properties with an `SDL_PROP_*` constant of the
//! raw layer, and the constant's last word says the value's type: `_STRING`,
//! `_NUMBER`, `_FLOAT`, `_BOOLEAN` or `_POINTER`. `set` and `get` take that
//! constant's name as an enum literal, find its string in the raw layer and
//! read its type from the last word, all at compile time, so a misspelt name
//! or a value of the wrong type does not compile:
//!
//!     const props = try zplatform.Properties.create();
//!     defer props.destroy();
//!     try props.set(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, "Game");
//!     try props.set(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 1280);
//!
//! What reaches SDL is the raw layer's string, which the ABI check compares
//! with SDL's header: nothing is copied or allocated on the Zig side, and
//! nothing is looked up at run time. A name that is no `SDL_PROP_*` constant
//! (an app's own) goes through the method of its type, `setString`,
//! `getNumber` and the rest, which take any name at run time.
//!
//! SDL copies names and strings it is given. Every function is safe on any
//! thread: each takes the group's lock for its own call. `lock` holds it
//! across several.

const std = @import("std");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const ownership = @import("ownership.zig");

const Error = err.Error;

/// The type of a property's value.
pub const Type = enum(c.properties.SDL_PropertyType) {
    /// A pointer the app or SDL owns.
    pointer = c.properties.SDL_PROPERTY_TYPE_POINTER,
    /// A UTF-8 string SDL keeps a copy of.
    string = c.properties.SDL_PROPERTY_TYPE_STRING,
    /// A signed 64-bit integer.
    number = c.properties.SDL_PROPERTY_TYPE_NUMBER,
    /// A 32-bit float.
    float = c.properties.SDL_PROPERTY_TYPE_FLOAT,
    /// A boolean.
    boolean = c.properties.SDL_PROPERTY_TYPE_BOOLEAN,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.properties.SDL_PropertyType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_PROPERTY_TYPE_";
    /// SDL's constants with the prefix and no field here. `INVALID` means
    /// "no such property", which `getType` returns as null.
    pub const raw_omitted = .{"SDL_PROPERTY_TYPE_INVALID"};
};

/// An `SDL_PROP_*` constant's name, written as an enum literal:
/// `.SDL_PROP_WINDOW_CREATE_TITLE_STRING`.
pub const Constant = @TypeOf(.enum_literal);

/// The string of the raw layer's `SDL_PROP_*` constant named `constant`.
/// A name the raw layer does not declare does not compile.
pub fn nameOf(comptime constant: Constant) [:0]const u8 {
    return comptime find: {
        const text = @tagName(constant);
        if (!std.mem.startsWith(u8, text, "SDL_PROP_")) @compileError(text ++ " is not an SDL_PROP_* constant");
        for (c.files) |File| {
            if (@hasDecl(File, text)) break :find @field(File, text);
        }
        @compileError("the raw layer declares no property constant " ++ text);
    };
}

/// The type of the property `constant` names, by the constant's last word.
pub fn typeOf(comptime constant: Constant) Type {
    return comptime find: {
        const text = @tagName(constant);
        const words = .{ .{ "_POINTER", Type.pointer }, .{ "_STRING", Type.string }, .{ "_NUMBER", Type.number }, .{ "_FLOAT", Type.float }, .{ "_BOOLEAN", Type.boolean } };
        for (words) |word| {
            if (std.mem.endsWith(u8, text, word[0])) break :find word[1];
        }
        @compileError(text ++ " does not end in _POINTER, _STRING, _NUMBER, _FLOAT or _BOOLEAN");
    };
}

/// The type `set` takes for the property `constant` names. A pointer or
/// string property is removed with `clear`.
pub fn Value(comptime constant: Constant) type {
    return switch (typeOf(constant)) {
        .pointer => *anyopaque,
        .string => [:0]const u8,
        .number => i64,
        .float => f32,
        .boolean => bool,
    };
}

/// The type `get` takes as its default and returns for the property
/// `constant` names. A pointer or string is null when the property is unset
/// and the default is null.
pub fn Read(comptime constant: Constant) type {
    return switch (typeOf(constant)) {
        .pointer => ?*anyopaque,
        .string => ?[:0]const u8,
        .number => i64,
        .float => f32,
        .boolean => bool,
    };
}

/// A group of properties, as SDL's `SDL_PropertiesID`. SDL destroys every
/// group at `SDL_Quit`.
pub const Properties = enum(c.properties.SDL_PropertiesID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.properties.SDL_PropertiesID;

    /// A new, empty group. Destroy it with `destroy`, or let `SDL_Quit` do
    /// it.
    pub fn create() Error!Properties {
        return @fromBackingInt(try err.nonZero(c.properties.SDL_CreateProperties()));
    }

    /// SDL's global group, which lives until `SDL_Quit`. It holds the app's
    /// metadata, among others.
    pub fn global() Error!Properties {
        return @fromBackingInt(try err.nonZero(c.properties.SDL_GetGlobalProperties()));
    }

    /// Destroys the group and every property in it, calling the cleanup of
    /// each pointer that has one.
    ///
    /// No other thread may use the group during or after the call, and the
    /// calling thread must not hold its lock.
    pub fn destroy(self: Properties) void {
        c.properties.SDL_DestroyProperties(@backingInt(self));
    }

    /// Copies every property of this group into `dst`, replacing those of
    /// the same name there. A pointer with a cleanup is not copied. It
    /// holds both groups' locks at once.
    pub fn copy(self: Properties, dst: Properties) Error!void {
        return err.ok(c.properties.SDL_CopyProperties(@backingInt(self), @backingInt(dst)));
    }

    /// Takes the group's lock, so that several calls on this thread are one
    /// change to other threads, and so that a pointer or string read stays
    /// valid. Other threads wait until `unlock`. The lock is recursive.
    pub fn lock(self: Properties) Error!void {
        return err.ok(c.properties.SDL_LockProperties(@backingInt(self)));
    }

    /// Releases the lock `lock` took.
    pub fn unlock(self: Properties) void {
        c.properties.SDL_UnlockProperties(@backingInt(self));
    }

    /// Sets the property `constant` names, an `SDL_PROP_*` constant written
    /// as `.SDL_PROP_...`, to `value`, of the type its last word says
    /// (`Value`). SDL copies a string.
    pub fn set(self: Properties, comptime constant: Constant, value: Value(constant)) Error!void {
        const name = comptime nameOf(constant);
        return switch (comptime typeOf(constant)) {
            .pointer => self.setPointer(name, value),
            .string => self.setString(name, value),
            .number => self.setNumber(name, value),
            .float => self.setFloat(name, value),
            .boolean => self.setBoolean(name, value),
        };
    }

    /// The property `constant` names, an `SDL_PROP_*` constant written as
    /// `.SDL_PROP_...`, of the type its last word says (`Read`), or `default`
    /// when it is unset. A string or pointer lives as `getString` and
    /// `getPointer` say.
    pub fn get(self: Properties, comptime constant: Constant, default: Read(constant)) Read(constant) {
        const name = comptime nameOf(constant);
        return switch (comptime typeOf(constant)) {
            .pointer => self.getPointer(name, default),
            .string => self.getString(name, default),
            .number => self.getNumber(name, default),
            .float => self.getFloat(name, default),
            .boolean => self.getBoolean(name, default),
        };
    }

    /// Sets property `name` to a pointer, or removes it for null. SDL does
    /// not own what it points to.
    pub fn setPointer(self: Properties, name: [:0]const u8, value: ?*anyopaque) Error!void {
        return err.ok(c.properties.SDL_SetPointerProperty(@backingInt(self), name, value));
    }

    /// Sets property `name` to a pointer that SDL hands back to
    /// `context.cleanup(value)` when the property is replaced, cleared or
    /// destroyed with its group, including at `SDL_Quit`. A null `value`
    /// removes the property, and SDL calls `cleanup(null)` at once.
    ///
    /// `context` points to a value whose type has
    /// `pub fn cleanup(self, value: ?*anyopaque) void`. SDL calls it exactly
    /// once, on whichever thread ends the property. When this call fails SDL
    /// calls it at once, before returning. `context` must stay valid until
    /// then. SDL offers no way to remove the cleanup short of ending the
    /// property, so there is no token.
    ///
    /// `cleanup` must call no method of this group, not even one that reads,
    /// and must not wait for a thread that may. SDL calls it in the middle of
    /// changing or ending the group, and holds the group's lock when the
    /// property is replaced or cleared, or could not be added.
    pub fn setOwnedPointer(self: Properties, name: [:0]const u8, value: ?*anyopaque, context: anytype) Error!void {
        const pair = callback.stored(c.properties.SDL_CleanupPropertyCallback, "cleanup", context);
        return err.ok(c.properties.SDL_SetPointerPropertyWithCleanup(@backingInt(self), name, value, pair.function, pair.userdata));
    }

    /// Sets property `name` to a copy of `value`, or removes it for null.
    pub fn setString(self: Properties, name: [:0]const u8, value: ?[:0]const u8) Error!void {
        return err.ok(c.properties.SDL_SetStringProperty(@backingInt(self), name, ownership.cString(value)));
    }

    /// Sets property `name` to a signed 64-bit integer.
    pub fn setNumber(self: Properties, name: [:0]const u8, value: i64) Error!void {
        return err.ok(c.properties.SDL_SetNumberProperty(@backingInt(self), name, value));
    }

    /// Sets property `name` to a float.
    pub fn setFloat(self: Properties, name: [:0]const u8, value: f32) Error!void {
        return err.ok(c.properties.SDL_SetFloatProperty(@backingInt(self), name, value));
    }

    /// Sets property `name` to a boolean.
    pub fn setBoolean(self: Properties, name: [:0]const u8, value: bool) Error!void {
        return err.ok(c.properties.SDL_SetBooleanProperty(@backingInt(self), name, value));
    }

    /// Whether property `name` is set.
    pub fn has(self: Properties, name: [:0]const u8) bool {
        return c.properties.SDL_HasProperty(@backingInt(self), name);
    }

    /// The type of property `name`, or null when it is unset.
    pub fn getType(self: Properties, name: [:0]const u8) ?Type {
        return std.enums.fromInt(Type, c.properties.SDL_GetPropertyType(@backingInt(self), name));
    }

    /// Property `name` as a pointer, or `default` when it is unset or not a
    /// pointer. Another thread may free what it points to by replacing or
    /// clearing the property, unless the caller holds the lock.
    pub fn getPointer(self: Properties, name: [:0]const u8, default: ?*anyopaque) ?*anyopaque {
        return c.properties.SDL_GetPointerProperty(@backingInt(self), name, default);
    }

    /// Property `name` as a string, or `default` when it is unset, a
    /// pointer, a number or a float. A boolean reads as "true" or "false".
    /// `getNumber` and `getFloat` read the other two: SDL would keep their
    /// text in the property, and a copy of the group would share it
    /// (UPSTREAM.md).
    ///
    /// The string is SDL's. It stays valid until the property is replaced or
    /// cleared, or the group destroyed, by any thread: hold the lock to keep
    /// other threads from doing that while it is read.
    pub fn getString(self: Properties, name: [:0]const u8, default: ?[:0]const u8) ?[:0]const u8 {
        // Held from the look at the type to the read, so that no other
        // thread puts a number in the string's place between them.
        self.lock() catch return default;
        defer self.unlock();
        return switch (self.getType(name) orelse return default) {
            .string, .boolean => ownership.borrowed(c.properties.SDL_GetStringProperty(@backingInt(self), name, ownership.cString(default))),
            .pointer, .number, .float => default,
        };
    }

    /// Property `name` as a signed 64-bit integer, or `default` when it is
    /// unset or a pointer. A string is parsed, a float rounded to the nearest
    /// whole number (a half away from 0), a boolean is 0 or 1.
    pub fn getNumber(self: Properties, name: [:0]const u8, default: i64) i64 {
        return c.properties.SDL_GetNumberProperty(@backingInt(self), name, default);
    }

    /// Property `name` as a float, or `default` when it is unset or a
    /// pointer. A string is parsed, a number converted, a boolean is 0 or 1.
    pub fn getFloat(self: Properties, name: [:0]const u8, default: f32) f32 {
        return c.properties.SDL_GetFloatProperty(@backingInt(self), name, default);
    }

    /// Property `name` as a boolean, or `default` when it is unset or a
    /// pointer. A string is read by SDL's rule: false when it starts with
    /// "0" or is "false" (any case), `default` when it is empty, and true
    /// otherwise. A number or float is true when it is not zero.
    pub fn getBoolean(self: Properties, name: [:0]const u8, default: bool) bool {
        return c.properties.SDL_GetBooleanProperty(@backingInt(self), name, default);
    }

    /// Removes property `name`, calling its cleanup if it has one.
    pub fn clear(self: Properties, name: [:0]const u8) Error!void {
        return err.ok(c.properties.SDL_ClearProperty(@backingInt(self), name));
    }

    /// Calls `context.property(group, name)` for each property of the group,
    /// on the calling thread, with the group's lock held.
    ///
    /// `context` is a value or a pointer whose type has
    /// `pub fn property(self, group: Properties, name: ?[:0]const u8) void`.
    /// It is used only during this call, and `name` only during its own.
    pub fn enumerate(self: Properties, context: anytype) Error!void {
        var pair = callback.once(c.properties.SDL_EnumeratePropertiesCallback, "property", context);
        return err.ok(c.properties.SDL_EnumerateProperties(@backingInt(self), pair.function(), pair.userdata()));
    }
};
