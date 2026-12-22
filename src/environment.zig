//! Environment variables (`SDL_stdinc.h`): SDL's own copy of the process's,
//! sets of the program's own, and the process's real ones.
//!
//!     const env = try environment.create(true);
//!     defer env.destroy();
//!     try env.setVariable("LANG", "C", true);
//!     // Pass `env` to a process started with it.
//!
//! **Two environments.** SDL reads the process's variables once, into a copy
//! (`get`), when it first needs one: that can be the first hint read or set,
//! and is `zplatform.init` at the latest. From then on the two go their own ways:
//!
//! | | SDL's copy | the process's |
//! |---|---|---|
//! | read by | `getenv`, `get`, SDL itself (its hints, most of its drivers), and a process SDL starts | `getenvUnsafe`, a few places in SDL, and other code as below |
//! | changed by | `Environment.setVariable` on `get`'s, `setenvUnsafe` | `setenvUnsafe`, `setenv` in any library |
//! | threads | locked | not locked |
//!
//! Who else reads the process's variables depends on the system. On Linux and
//! macOS they are the C library's: `getenv` in any library reads them, and C
//! code hands them to the processes it starts. Zig's `std` does not call
//! `getenv`: it keeps the block of variables the program started with, and a
//! variable added later is not in it. On Windows they are the system's, read by
//! `GetEnvironmentVariable` and by Zig's `std`. The C runtime's `getenv`
//! reads a table of its own, made at start, which SDL does not change: a C
//! library that uses `getenv` there does not see `setenvUnsafe`.
//!
//! A change made to the process's variables by other code after SDL's copy
//! was made does not reach SDL. `setenvUnsafe` and `unsetenvUnsafe` change
//! both. `zplatform.quit` frees the copy, with the changes made to it, and the
//! next use reads the process's variables again.
//!
//! **Values.** Each value read from an `Environment` is SDL's copy of it for
//! the calling thread: another thread that sets or unsets the variable does
//! not touch it. It stays valid until the thread that read it ends or calls
//! `thread.cleanupTls`, or calls `zplatform.quit`. A thread SDL did not start
//! keeps its copies for good unless it calls `thread.cleanupTls`. SDL keeps
//! one copy per thread of each distinct value, so a value that keeps changing
//! uses more memory with each read of a new one.
//!
//! **Names** in an `Environment` are case-sensitive on every system. Windows'
//! own are not: a variable Windows lists as `Path` is not found here as
//! `PATH`.
//!
//! Any thread may call the methods of an `Environment`, which lock it, and
//! `getenv`. The exceptions are stated: the first use of SDL's copy,
//! `create(true)`, `destroy`, and the three `Unsafe` functions. No thread may
//! be in `get`, `getenv`, the setters or a method of `get`'s set while another
//! is in `zplatform.quit`, which frees SDL's copy and its lock.

const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");

const Error = err.Error;
const Owned = ownership.Owned;

/// SDL's copy of the process's variables, which SDL itself reads. Every call
/// returns the same one until `zplatform.quit` frees it: do not keep the pointer
/// past that, and let no other thread use it during that call.
///
/// The first use of the copy in SDL reads the process's variables, with no
/// lock on them and none on making the copy (UPSTREAM.md): two threads that
/// come first together can make two, and a change made through the one SDL
/// drops is lost. Call `zplatform.init`, or this once, before starting threads
/// that use SDL.
pub fn get() Error!*Environment {
    return .fromRaw(try err.nonNull(c.stdinc.SDL_GetEnvironment()));
}

/// Makes a set of variables: the process's as they are now when `populated`,
/// or none. Free it with `Environment.destroy`.
///
/// It starts from the process's real variables, so a change made only to
/// `get`'s copy is not in it. With `populated`, no other thread may be
/// changing the process's variables (`setenvUnsafe`, `setenv` in any
/// library): SDL reads them without a lock. A variable that memory runs out
/// for is left out, and the call still succeeds.
pub fn create(populated: bool) Error!*Environment {
    return .fromRaw(try err.nonNull(c.stdinc.SDL_CreateEnvironment(populated)));
}

/// A set of environment variables, as SDL's `SDL_Environment`: SDL's copy of
/// the process's (`get`), or one of the program's own (`create`), to give to
/// a process it starts.
pub const Environment = opaque {
    /// SDL's type, which a `*Environment` is a pointer to.
    pub const Raw = c.stdinc.SDL_Environment;

    /// The set SDL's pointer stands for.
    pub fn fromRaw(raw: *c.stdinc.SDL_Environment) *Environment {
        return mirror.cast(*Environment, raw);
    }

    /// The set SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.stdinc.SDL_Environment) ?*Environment {
        return if (raw) |env| fromRaw(env) else null;
    }

    /// SDL's pointer for the set.
    pub fn toRaw(self: *Environment) *c.stdinc.SDL_Environment {
        return mirror.cast(*c.stdinc.SDL_Environment, self);
    }

    /// The value of `name`, or null when it is not set. An empty value is
    /// "", not null. The string is the calling thread's copy (the file's doc
    /// comment), which SDL allocates the first time the thread reads that
    /// value. Null too when that memory runs out.
    pub fn getVariable(self: *Environment, name: [:0]const u8) ?[:0]const u8 {
        return ownership.borrowed(c.stdinc.SDL_GetEnvironmentVariable(self.toRaw(), name.ptr));
    }

    /// Every variable, as `name=value`, in no order. The value may hold a
    /// `=` too: the first one ends the name. The list and its strings are a
    /// copy, taken under one lock, in one block: `deinit` frees them all.
    pub fn getVariables(self: *Environment) Error!Owned([]const [*:0]const u8) {
        const array = try err.nonNull(c.stdinc.SDL_GetEnvironmentVariables(self.toRaw()));
        return .adopt(ownership.pointerSlice(array, null));
    }

    /// Sets `name` to `value`, both of which SDL copies. With `overwrite`
    /// false, a variable that is already set keeps its value, and the call
    /// succeeds. Fails when `name` is empty or holds a `=`, or memory runs
    /// out.
    ///
    /// On `get`'s copy it changes what SDL reads, its hints among them, and
    /// the variables of a process SDL starts, not the process's own.
    pub fn setVariable(self: *Environment, name: [:0]const u8, value: [:0]const u8, overwrite: bool) Error!void {
        return err.ok(c.stdinc.SDL_SetEnvironmentVariable(self.toRaw(), name.ptr, value.ptr, overwrite));
    }

    /// Unsets `name`. Succeeds when it was not set. Fails when `name` is
    /// empty or holds a `=`.
    pub fn unsetVariable(self: *Environment, name: [:0]const u8) Error!void {
        return err.ok(c.stdinc.SDL_UnsetEnvironmentVariable(self.toRaw(), name.ptr));
    }

    /// Frees a set from `create`. No thread may be using it, and nothing may
    /// use it after. Values read from it stay valid, being the threads'
    /// copies. On `get`'s copy it does nothing: `zplatform.quit` frees that one.
    pub fn destroy(self: *Environment) void {
        c.stdinc.SDL_DestroyEnvironment(self.toRaw());
    }
};

/// The value of `name` in SDL's copy of the process's variables, or null
/// when it is not set: `get` and `Environment.getVariable` in one call, with
/// what both say, and not during another thread's `zplatform.quit`. Null too when
/// SDL's copy cannot be made.
pub fn getenv(name: [:0]const u8) ?[:0]const u8 {
    return ownership.borrowed(c.stdinc.SDL_getenv(name.ptr));
}

/// The value of `name` in the process's own variables, or null when it is
/// not set. On Linux and macOS it sees a change made by any library, and on
/// Windows one made through the system, not through the C runtime alone.
///
/// Not thread safe: no thread, in SDL or in any library, may change the
/// process's variables during the call. On Linux and macOS the string is the
/// process's own memory, valid only until something sets or unsets that
/// variable. On Windows it is SDL's copy for the calling thread (the file's
/// doc comment), which SDL allocates, and is in the system's ANSI code page,
/// not UTF-8; names there match in any case.
pub fn getenvUnsafe(name: [:0]const u8) ?[:0]const u8 {
    return ownership.borrowed(c.stdinc.SDL_getenv_unsafe(name.ptr));
}

/// Sets `name` to `value` in the process's own variables and, when SDL has
/// made its copy, there too. The file's doc comment says who reads them: not
/// Zig's `std` on Linux and macOS, nor `getenv` in a C library on Windows.
/// With `overwrite` false, each of the two keeps the value it already has, and
/// the call succeeds.
///
/// Not thread safe: no thread, in SDL or in any library, may read or change
/// the process's variables during the call, and a string `getenvUnsafe` gave
/// for `name` is invalid after it. The system copies both strings.
///
/// Fails when `name` is empty or holds a `=`, or when the system refuses; SDL
/// sets no message for either, so `lastError` does not say why, and its copy
/// may have changed. On Windows the process's variables get the bytes read in
/// the system's ANSI code page: text that is not ASCII arrives changed unless
/// that page is UTF-8.
pub fn setenvUnsafe(name: [:0]const u8, value: [:0]const u8, overwrite: bool) Error!void {
    _ = try err.nonNegative(c.stdinc.SDL_setenv_unsafe(name.ptr, value.ptr, @intFromBool(overwrite)));
}

/// Unsets `name` in the process's own variables and, when SDL has made its
/// copy, there too. Succeeds when it was not set, on every system. The rules
/// of `setenvUnsafe` hold: not thread safe, and no message when the name or
/// the system is why it fails. It may clear `lastError`, even when it succeeds.
pub fn unsetenvUnsafe(name: [:0]const u8) Error!void {
    if (c.stdinc.SDL_unsetenv_unsafe(name.ptr) == 0) return;
    // Windows refuses to unset a variable that is not set. A name no variable
    // can have reads as not set too, and is a failure.
    const seen = std.mem.sliceTo(name, 0);
    if (seen.len == 0 or std.mem.findScalar(u8, seen, '=') != null) return error.SdlFailed;
    // SDL reads a variable as null for want of memory too, and then sets a
    // message, which nothing before this has.
    err.clearError();
    if (c.stdinc.SDL_getenv_unsafe(name.ptr) != null or err.lastError().len != 0) return error.SdlFailed;
}
