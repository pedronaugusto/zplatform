//! Shared libraries loaded while the program runs (`SDL_loadso.h`): a
//! Windows DLL, a macOS dynamic library or a Linux shared object, and the
//! functions in it by name.
//!
//!     const Add = *const fn (c_int, c_int) callconv(.c) c_int;
//!
//!     const library = try loadso.load("plugin.dll");
//!     defer library.unload();
//!     const add = try library.loadFunction(Add, "plugin_add");
//!     _ = add(1, 2);
//!
//! **Unloading ends every pointer into the library.** After `unload` the
//! functions found in it, the callbacks it gave out, its strings and its
//! data are unmapped memory, and loading the same library again does not
//! bring them back at the same place. The type cannot say so, since a
//! function pointer carries no lifetime: unload only once nothing holds one,
//! no thread runs the library's code, and nothing it registered (an
//! `atexit` handler, a callback SDL stores) is left. A program that never
//! needs the memory back need not unload.
//!
//! Any thread may call every function here. The system counts loads of one
//! library, so each `load` has its own `unload`, and the library goes with
//! the last.

const c = @import("c.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");

const Error = err.Error;

/// Loads the library at `path`, a name or path in the platform's own form.
/// Its initialisers run before this returns. Release it with
/// `SharedObject.unload`.
///
/// A name with no directory is searched for by the platform's own rules
/// (`dlopen`'s, or `LoadLibraryW`'s, whose list ends with the current
/// directory and `PATH`), so a file of that name put there by another is
/// what loads. Give a full path for a library of the program's own. On
/// Linux and macOS its symbols stay out of the program's (`RTLD_LOCAL`), and
/// one that needs a missing symbol fails to load (`RTLD_NOW`).
pub fn load(path: [:0]const u8) Error!*SharedObject {
    return .fromRaw(try err.nonNull(c.loadso.SDL_LoadObject(path.ptr)));
}

/// A loaded library, as SDL's `SDL_SharedObject`. `unload` ends it.
pub const SharedObject = opaque {
    /// SDL's type, which a `*SharedObject` is a pointer to.
    pub const Raw = c.loadso.SDL_SharedObject;

    /// The library SDL's pointer stands for.
    pub fn fromRaw(raw: *c.loadso.SDL_SharedObject) *SharedObject {
        return mirror.cast(*SharedObject, raw);
    }

    /// The library SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.loadso.SDL_SharedObject) ?*SharedObject {
        return if (raw) |object| fromRaw(object) else null;
    }

    /// SDL's pointer for the library.
    pub fn toRaw(self: *SharedObject) *c.loadso.SDL_SharedObject {
        return mirror.cast(*c.loadso.SDL_SharedObject, self);
    }

    /// The library's function named `name`, as `Function`, a pointer to a
    /// function type that states its calling convention:
    /// `*const fn (c_int) callconv(.c) c_int`. One that does not state it
    /// does not compile.
    ///
    /// `Function` is the caller's word: the library holds no types, so a
    /// wrong one compiles and misbehaves when called. `name` is the symbol's
    /// C name. On Linux and macOS a name that is not found is tried once
    /// more with an underscore before it. The pointer is valid until
    /// `unload`. Fails when the library has no such symbol.
    pub fn loadFunction(self: *SharedObject, comptime Function: type, name: [:0]const u8) Error!Function {
        return ownership.functionPointer(Function, try err.nonNull(c.loadso.SDL_LoadFunction(self.toRaw(), name.ptr)));
    }

    /// Gives back one `load` of the library. The last one runs its
    /// finalisers and unmaps it, and every pointer into it is invalid from
    /// then on (the file's doc comment), this handle too.
    pub fn unload(self: *SharedObject) void {
        c.loadso.SDL_UnloadObject(self.toRaw());
    }
};
