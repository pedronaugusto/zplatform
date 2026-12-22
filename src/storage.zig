//! Storage: a tree of files behind one handle, wherever it lives
//! (`SDL_storage.h`).
//!
//! `openTitle` is the program's own files, read only. `openUser` is this
//! user's saves, which a platform may keep on a server. `openFile` is a
//! directory of the disk, for tools. `open` is a tree of the app's own: an
//! archive, a network share. Each returns a `*Storage`, whose methods are
//! the same for all.
//!
//! A path in a storage is relative to its root, which is `""`. `/`
//! separates on every platform; SDL refuses a path with a `\`, or with `.`
//! or `..` as one of its parts. Give no `/` first: whether one is ignored
//! depends on the backend. None of this confines a storage to its root: a
//! symbolic link in it is followed out of it.
//!
//! None of it needs `init`. Any thread may use a storage from SDL's own
//! backends, several at once included; one from `open` is as thread-safe as
//! its context. Every operation runs to its end on the calling thread, so
//! none belongs in a frame. Closing a storage another thread is using is a
//! use after free.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const directory_walk = @import("directory_walk.zig");
const err = @import("error.zig");
const filesystem = @import("filesystem.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const properties = @import("properties.zig");

const Error = err.Error;
const EnumerationResult = filesystem.EnumerationResult;
const PathInfo = filesystem.PathInfo;
const Properties = properties.Properties;

/// What `Storage.readFile` can fail with: SDL's failures, or
/// `error.WrongLength` for a destination that is not the file's size.
pub const ReadError = Error || error{WrongLength};

/// An open storage, as SDL's `SDL_Storage`. Close it with `close`. SDL does
/// not close one that is left open when it quits.
pub const Storage = opaque {
    /// SDL's type, which a `*Storage` is a pointer to.
    pub const Raw = c.storage.SDL_Storage;

    /// The storage SDL's pointer stands for.
    pub fn fromRaw(raw: *c.storage.SDL_Storage) *Storage {
        return mirror.cast(*Storage, raw);
    }

    /// The storage SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.storage.SDL_Storage) ?*Storage {
        return if (raw) |storage| fromRaw(storage) else null;
    }

    /// SDL's pointer for the storage.
    pub fn toRaw(self: *Storage) *c.storage.SDL_Storage {
        return mirror.cast(*c.storage.SDL_Storage, self);
    }

    /// Closes the storage. The handle is gone when this returns, also when
    /// it returns an error: do not use it or close it again.
    ///
    /// An error says that finishing the writes made failed (Steam sends
    /// them when the last storage closes, and an `open` context's `close`
    /// may return false), so a save made through it may be lost. SDL's own
    /// backend never fails here. Do not call it from an enumeration of the
    /// same storage.
    pub fn close(self: *Storage) Error!void {
        return err.ok(c.storage.SDL_CloseStorage(self.toRaw()));
    }

    /// Whether the storage can be used yet. A backend may have to fetch the
    /// user's files first: ask once per frame until it is true, with events
    /// pumped between, and do not wait in a loop. The backends SDL has on
    /// desktops are ready once open. False is no failure, and SDL's message
    /// says nothing about it.
    pub fn ready(self: *Storage) bool {
        return c.storage.SDL_StorageReady(self.toRaw());
    }

    /// The size in bytes of the file at `path`, which `readFile` takes a
    /// buffer of. Fails when nothing is there. 0 for a directory too:
    /// `getPathInfo` tells them apart. On Windows SDL's own backend gives a
    /// symbolic link's own size, 0, and not its file's, so `readFile` cannot
    /// read through one.
    pub fn getFileSize(self: *Storage, path: [:0]const u8) Error!u64 {
        var length: u64 = 0;
        try err.ok(c.storage.SDL_GetStorageFileSize(self.toRaw(), path, &length));
        return length;
    }

    /// Reads the whole file at `path` into `destination`, which must be
    /// exactly its size (`getFileSize`).
    ///
    /// Any other length is `error.WrongLength`, and nothing is read. SDL
    /// asks for the exact size too, but does not check it: its own backend
    /// fills a shorter buffer with the start of the file and calls that a
    /// success. So this asks for the size first, one more look at the disk.
    /// A file that grows between the two is still cut short.
    ///
    /// Fails when the file cannot be read; `destination` then holds nothing
    /// to rely on. Steam reads at most 2 GiB less one byte.
    pub fn readFile(self: *Storage, path: [:0]const u8, destination: []u8) ReadError!void {
        if ((try self.getFileSize(path)) != destination.len) return error.WrongLength;
        return err.ok(c.storage.SDL_ReadStorageFile(self.toRaw(), path, destination.ptr, destination.len));
    }

    /// Writes `source` as the whole file at `path`, replacing one that is
    /// there. Its directory must exist (`createDirectory`), but on Steam,
    /// where directories do not.
    ///
    /// SDL's own backend overwrites in place: a failure, or a crash during
    /// it, leaves neither the old file nor the new one. Write a save under
    /// another name and `renamePath` it over the old. That backend also
    /// does not report a failure of the last flush to disk (a full disk may
    /// show only there), so check `getFileSize` after a write that matters.
    ///
    /// Fails for a title storage, which is read only, and when the file
    /// cannot be written. Steam writes at most 2 GiB less one byte.
    pub fn writeFile(self: *Storage, path: [:0]const u8, source: []const u8) Error!void {
        return err.ok(c.storage.SDL_WriteStorageFile(self.toRaw(), path, source.ptr, source.len));
    }

    /// Creates the directory `path`, with each parent that is missing. One
    /// that is there is a success. Fails for a title storage and on Steam,
    /// which has no directories.
    pub fn createDirectory(self: *Storage, path: [:0]const u8) Error!void {
        return err.ok(c.storage.SDL_CreateStorageDirectory(self.toRaw(), path));
    }

    /// Calls `context.entry(dirname, fname)` for each entry of the
    /// directory `path` (`""` is the root), as
    /// `filesystem.enumerateDirectory` does: the context, the results, an
    /// error `entry` returns and the strings' lifetime are as there.
    ///
    /// `dirname` is the directory's path in the storage, ending with `/`,
    /// or `""` for the root, so the two together are a path the storage
    /// takes. Steam lists only the files right in `path`, no
    /// subdirectories. `entry` may use the storage, but not close it.
    pub fn enumerateDirectory(self: *Storage, path: [:0]const u8, context: anytype) filesystem.EnumerateError(@TypeOf(context))!void {
        var walk: directory_walk.Walk(@TypeOf(context), .storage) = .{ .context = context };
        var entry = callback.once(c.filesystem.SDL_EnumerateDirectoryCallback, "entry", &walk);
        return walk.finish(c.storage.SDL_EnumerateStorageDirectory(self.toRaw(), relative(path), entry.function(), entry.userdata()));
    }

    /// Deletes the file or empty directory at `path`. SDL's own backend
    /// calls it a success when nothing is there. Fails for a title storage,
    /// and when it cannot be deleted.
    pub fn removePath(self: *Storage, path: [:0]const u8) Error!void {
        return err.ok(c.storage.SDL_RemoveStoragePath(self.toRaw(), path));
    }

    /// Renames the file or directory `old` to `new`, replacing a file that
    /// is at `new`. Fails for a title storage and on Steam.
    pub fn renamePath(self: *Storage, old: [:0]const u8, new: [:0]const u8) Error!void {
        return err.ok(c.storage.SDL_RenameStoragePath(self.toRaw(), old, new));
    }

    /// Copies the file `old` to `new`, replacing a file that is there, with
    /// everything `filesystem.copyFile` says: `old` and `new` must not be
    /// one file, and two spellings of one path, which can differ only in
    /// leading, repeated and trailing `/`, are `error.SamePath`. What only
    /// the disk can tell is not detected: a link, and a name in another case
    /// or Unicode form on a filesystem that ignores it. Fails for a title
    /// storage and on Steam.
    pub fn copyFile(self: *Storage, old: [:0]const u8, new: [:0]const u8) filesystem.CopyError!void {
        if (directory_walk.samePath(old, new, .storage)) return error.SamePath;
        return err.ok(c.storage.SDL_CopyStorageFile(self.toRaw(), old, new));
    }

    /// What the storage knows about `path`, as `filesystem.getPathInfo`
    /// does. Fails when nothing is there. Steam knows files only, and of
    /// their times only the last change.
    pub fn getPathInfo(self: *Storage, path: [:0]const u8) Error!PathInfo {
        var info: PathInfo = undefined;
        try err.ok(c.storage.SDL_GetStoragePathInfo(self.toRaw(), path, mirror.cast(*c.filesystem.SDL_PathInfo, &info)));
        return info;
    }

    /// How many more bytes the storage takes, or null when its backend does
    /// not know: SDL's own backend never does, and says so with the largest
    /// `u64`. Steam knows. Fails for a title storage. 0 is a full storage,
    /// not a failure: SDL returns 0 for both and only its message tells
    /// them apart, so this clears the message first.
    pub fn getSpaceRemaining(self: *Storage) Error!?u64 {
        err.clearError();
        const remaining = c.storage.SDL_GetStorageSpaceRemaining(self.toRaw());
        if (remaining == 0 and err.lastError().len > 0) return error.SdlFailed;
        return if (remaining == std.math.maxInt(u64)) null else remaining;
    }

    /// The paths under the directory `path` (`""` is the root) that match
    /// `pattern`, relative to `path`, as `filesystem.globDirectory` finds
    /// them: the pattern, the flags, the one allocation the caller frees
    /// with `deinit`, and the failures are as there, and `/` separates on
    /// every platform. On Steam, which lists no directories, a pattern
    /// matches only in `path` itself.
    pub fn globDirectory(self: *Storage, path: [:0]const u8, pattern: ?[:0]const u8, flags: filesystem.GlobFlags) filesystem.GlobError!ownership.Owned([]const [*:0]u8) {
        const wanted = relative(path);
        if (flags.caseinsensitive) if (pattern) |text| try directory_walk.checkFolded(wanted, text);
        const base = if (wanted.len == 0) try self.globRoot() else wanted;
        var count: c_int = 0;
        const list = try err.nonNull(c.storage.SDL_GlobStorageDirectory(self.toRaw(), base, ownership.cString(pattern), @backingInt(flags), &count));
        return .adopt(ownership.pointerSlice(list, count));
    }

    /// The root as SDL's glob must be given it. The glob skips one byte of
    /// each entry's path for "/" and none for "" (`SDL_filesystem.c:432`),
    /// so it must be the root's name in the backend's own entries: ""
    /// from SDL's, "/" from the Steam one. The first entry tells. With the
    /// other, each result loses its first letter, or keeps a "/" no pattern
    /// matches.
    fn globRoot(self: *Storage) Error![:0]const u8 {
        var probe: RootProbe = .{};
        var entry = callback.once(c.filesystem.SDL_EnumerateDirectoryCallback, "entry", &probe);
        try err.ok(c.storage.SDL_EnumerateStorageDirectory(self.toRaw(), "", entry.function(), entry.userdata()));
        return if (probe.slash) "/" else "";
    }
};

/// Whether the backend calls the root "/": reads the first entry's
/// directory, and stops.
const RootProbe = struct {
    slash: bool = false,

    /// SDL's `SDL_EnumerateDirectoryCallback`.
    pub fn entry(self: *RootProbe, dirname: ?[:0]const u8, _: ?[:0]const u8) EnumerationResult {
        self.slash = std.mem.eql(u8, dirname orelse "", "/");
        return .success;
    }
};

/// `path` without the separators it starts with. The backends differ on
/// them, and a path of nothing else is the root.
fn relative(path: [:0]const u8) [:0]const u8 {
    var start: usize = 0;
    while (start < path.len and path[start] == '/') start += 1;
    return path[start..];
}

fn rawProps(props: ?Properties) c.properties.SDL_PropertiesID {
    return if (props) |group| @backingInt(group) else 0;
}

//=============================================================================
// Opening SDL's storages
//=============================================================================

/// Opens the program's own files, read only. The root is `override`, or for
/// null `filesystem.getBasePath`. Close it with `Storage.close`.
///
/// A relative `override` is taken from the current directory at each
/// operation, not once here; none is checked to exist. `""` is that
/// directory too, but its root cannot be listed: that fails on Linux and
/// macOS, and gives the drives' letters on Windows. `props` are options of
/// the platform's backend; the ones SDL has on desktops read none.
///
/// Fails when no backend opens. SDL replaces the backend's reason with "No
/// available title storage driver", or, with
/// `SDL_HINT_STORAGE_TITLE_DRIVER` set, "... not available".
pub fn openTitle(override: ?[:0]const u8, props: ?Properties) Error!*Storage {
    return .fromRaw(try err.nonNull(c.storage.SDL_OpenTitleStorage(ownership.cString(override), rawProps(props))));
}

/// Opens this user's files of the app `app` by `org`, for reading and
/// writing. Close it with `Storage.close`, soon: a backend may send what was
/// written only then, and the result says whether that worked.
///
/// SDL tries Steam's cloud first, which opens only in a program that has
/// started Steam's API, then a directory of the disk: the one
/// `filesystem.getPrefPath` returns for the same names, which it creates.
/// Everything said of the names there holds here. `props` are options of
/// the platform's backend; the ones SDL has on desktops read none.
///
/// Fails when no backend opens. SDL replaces the backend's reason with "No
/// available user storage driver", or, with `SDL_HINT_STORAGE_USER_DRIVER`
/// set, "... not available".
pub fn openUser(org: ?[:0]const u8, app: [:0]const u8, props: ?Properties) Error!*Storage {
    return .fromRaw(try err.nonNull(c.storage.SDL_OpenUserStorage(ownership.cString(org), app, rawProps(props))));
}

/// Opens the directory `path` of the disk as a storage, for reading and
/// writing: for tools and development. A relative path is taken from the
/// current directory, once, here. Null, and `""`, are the root of the disk
/// (`C:/` on Windows). It is not checked to exist. Close it with
/// `Storage.close`. Fails when the current directory cannot be read, or out
/// of memory.
pub fn openFile(path: ?[:0]const u8) Error!*Storage {
    return .fromRaw(try err.nonNull(c.storage.SDL_OpenFileStorage(ownership.cString(path))));
}

//=============================================================================
// A storage of the app's own
//=============================================================================

/// Opens a storage whose files `context` provides. Close it with
/// `Storage.close`.
///
/// `context` points to a value whose type has any of these methods. SDL is
/// told only of those it has; an operation with no method fails as
/// unsupported.
///
/// - `pub fn close(self) bool`: the storage is closed, and SDL calls
///   nothing more. Without it closing succeeds.
/// - `pub fn ready(self) bool`: without it the storage is always ready.
/// - `pub fn enumerate(self, path: [:0]const u8, entries: *Entries) bool`:
///   give `entries.add` the name of each entry of the directory `path`,
///   which has no `/` at its end and is `""` for the root. Return when it
///   does not answer `.@"continue"`; what is returned then does not matter.
/// - `pub fn info(self, path: [:0]const u8) ?filesystem.PathInfo`: what is
///   at `path`, or null for nothing. Null may say why with `setError`;
///   without it the message is that nothing is there.
/// - `pub fn readFile(self, path: [:0]const u8, destination: []u8) bool`:
///   fill `destination`, which is the size `info` gave. A type with it must
///   have `info`: without a file's size no one can read it.
/// - `pub fn writeFile(self, path: [:0]const u8, source: []const u8) bool`:
///   replace the whole file.
/// - `pub fn mkdir(self, path: [:0]const u8) bool`
/// - `pub fn remove(self, path: [:0]const u8) bool`
/// - `pub fn rename(self, old: [:0]const u8, new: [:0]const u8) bool`
/// - `pub fn copy(self, old: [:0]const u8, new: [:0]const u8) bool`: `old`
///   and `new` differ when it is called through `Storage.copyFile`.
/// - `pub fn spaceRemaining(self) u64`: 0 for full, the largest `u64` for
///   not known. To fail, `setError` and return 0.
///
/// A method that returns false says why with `setError` first. The paths
/// have been checked to hold no `\`, `.` or `..`; they and the slices are
/// valid only during the call. Each method runs on the thread that made the
/// call, with no lock held.
///
/// The context must stay valid and in place until `Storage.close` returns;
/// its `close` may free it. When this fails SDL kept nothing and calls
/// nothing. It fails only out of memory.
pub fn open(context: anytype) Error!*Storage {
    const Context = @TypeOf(context);
    const by_pointer = switch (@typeInfo(Context)) {
        .pointer => |pointer| pointer.size == .one,
        else => false,
    };
    if (!by_pointer) @compileError("storage.open takes a pointer to its context, which outlives the storage, not " ++ @typeName(Context));
    const Child = @typeInfo(Context).pointer.child;
    if (@hasDecl(Child, "readFile") and !@hasDecl(Child, "info")) @compileError(@typeName(Child) ++
        " has readFile but no info, which a reader learns a file's size from");
    const adapter = callback.view(Backend(Context), context);
    const token = callback.stored(InterfaceCallback("close"), "close", adapter);

    var raw = std.mem.zeroes(c.storage.SDL_StorageInterface);
    raw.version = @sizeOf(c.storage.SDL_StorageInterface);
    raw.close = token.function;
    if (@hasDecl(Child, "ready")) raw.ready = callback.stored(InterfaceCallback("ready"), "ready", adapter).function;
    if (@hasDecl(Child, "enumerate")) raw.enumerate = callback.stored(InterfaceCallback("enumerate"), "enumerate", adapter).function;
    if (@hasDecl(Child, "info")) raw.info = callback.stored(InterfaceCallback("info"), "info", adapter).function;
    if (@hasDecl(Child, "readFile")) raw.read_file = callback.stored(InterfaceCallback("read_file"), "readFile", adapter).function;
    if (@hasDecl(Child, "writeFile")) raw.write_file = callback.stored(InterfaceCallback("write_file"), "writeFile", adapter).function;
    if (@hasDecl(Child, "mkdir")) raw.mkdir = callback.stored(InterfaceCallback("mkdir"), "mkdir", adapter).function;
    if (@hasDecl(Child, "remove")) raw.remove = callback.stored(InterfaceCallback("remove"), "remove", adapter).function;
    if (@hasDecl(Child, "rename")) raw.rename = callback.stored(InterfaceCallback("rename"), "rename", adapter).function;
    if (@hasDecl(Child, "copy")) raw.copy = callback.stored(InterfaceCallback("copy"), "copy", adapter).function;
    if (@hasDecl(Child, "spaceRemaining")) raw.space_remaining = callback.stored(InterfaceCallback("space_remaining"), "spaceRemaining", adapter).function;

    // SDL copies the interface, and calls nothing before it returns.
    const storage = try err.nonNull(c.storage.SDL_OpenStorage(&raw, token.userdata));
    _ = token.commit();
    return .fromRaw(storage);
}

/// The type of SDL's callback field `name` of `SDL_StorageInterface`.
fn InterfaceCallback(comptime name: []const u8) type {
    return @FieldType(c.storage.SDL_StorageInterface, name);
}

/// Where an `open` context's `enumerate` puts the entries it has. SDL's
/// glob cuts each path at the length its directory's name should have, so
/// the name is made here, not by the context.
pub const Entries = struct {
    /// Who is enumerating: SDL's callback and its userdata.
    receiver: c.filesystem.SDL_EnumerateDirectoryCallback,
    /// The receiver's userdata.
    userdata: ?*anyopaque,
    /// The directory's path, ending with `/`, or `""` for the root.
    dirname: [:0]const u8,
    /// The receiver's last answer.
    answer: EnumerationResult = .@"continue",

    /// Reports the entry `fname`, a name with no `/` in it, and returns what
    /// to do next: go on for `.@"continue"`, and return for the others.
    /// Once it was told to stop, the receiver is not called again. SDL
    /// reads `fname` only during the call.
    pub fn add(self: *Entries, fname: [:0]const u8) EnumerationResult {
        if (self.answer != .@"continue") return self.answer;
        const receive = self.receiver orelse return .failure;
        self.answer = std.enums.fromInt(EnumerationResult, receive(self.userdata, self.dirname, fname)) orelse .failure;
        return self.answer;
    }
};

/// SDL's view of an `open` context: SDL's interface callbacks, each handed
/// on to the context's method.
fn Backend(comptime Context: type) type {
    return opaque {
        const Self = @This();
        const Child = @typeInfo(Context).pointer.child;

        fn context(self: *Self) Context {
            return callback.contextOf(Context, self);
        }

        /// SDL's `close`, which it calls once: the end of the registration.
        pub fn close(self: *Self) bool {
            callback.stored(InterfaceCallback("close"), "close", self).release();
            return if (@hasDecl(Child, "close")) self.context().close() else true;
        }

        /// SDL's `ready`.
        pub fn ready(self: *Self) bool {
            return self.context().ready();
        }

        /// SDL's `enumerate`. The context is given the path with no `/` at
        /// its end, and the receiver the same path with one.
        pub fn enumerate(self: *Self, path: ?[:0]const u8, receiver: c.filesystem.SDL_EnumerateDirectoryCallback, userdata: ?*anyopaque) bool {
            const trimmed = std.mem.trimEnd(u8, path orelse "", "/");
            if (trimmed.len == 0) return self.list("", .{ .receiver = receiver, .userdata = userdata, .dirname = "" });
            // Both strings, each with its terminator.
            const size = 2 * trimmed.len + 3;
            const block = c.stdinc.SDL_malloc(size) orelse return false;
            defer c.stdinc.SDL_free(block);
            const text = ownership.writableBytes(block, size);
            const name = text[0 .. trimmed.len + 1];
            const dirname = text[trimmed.len + 1 ..];
            @memcpy(name[0..trimmed.len], trimmed);
            name[trimmed.len] = 0;
            @memcpy(dirname[0..trimmed.len], trimmed);
            dirname[trimmed.len] = '/';
            dirname[trimmed.len + 1] = 0;
            return self.list(name[0..trimmed.len :0], .{ .receiver = receiver, .userdata = userdata, .dirname = dirname[0 .. trimmed.len + 1 :0] });
        }

        /// Once the receiver has said to stop, its answer is the outcome,
        /// and not what the context returns after it.
        fn list(self: *Self, path: [:0]const u8, start: Entries) bool {
            var entries = start;
            const listed = self.context().enumerate(path, &entries);
            return switch (entries.answer) {
                .@"continue" => listed,
                .success => true,
                .failure => false,
            };
        }

        /// SDL's `info`, which must say why it fails: that nothing is at the
        /// path, unless the context said more.
        pub fn info(self: *Self, path: ?[:0]const u8, out: ?*c.filesystem.SDL_PathInfo) bool {
            const given = path orelse return false;
            err.clearError();
            const found = self.context().info(given) orelse {
                if (err.lastError().len == 0) err.setError("The storage has nothing at '{s}'", .{given});
                return false;
            };
            if (out) |slot| mirror.cast(*PathInfo, slot).* = found;
            return true;
        }

        /// SDL's `read_file`. SDL refuses a NULL destination of any length.
        pub fn readFile(self: *Self, path: ?[:0]const u8, destination: ?*anyopaque, length: u64) bool {
            const given = path orelse return false;
            const len = aegis.int.cast(usize, length) catch return false;
            if (len == 0) return self.context().readFile(given, &.{});
            return self.context().readFile(given, ownership.writableBytes(destination orelse return false, len));
        }

        /// SDL's `write_file`. SDL refuses a NULL source of any length.
        pub fn writeFile(self: *Self, path: ?[:0]const u8, source: ?*const anyopaque, length: u64) bool {
            const given = path orelse return false;
            const len = aegis.int.cast(usize, length) catch return false;
            if (len == 0) return self.context().writeFile(given, &.{});
            return self.context().writeFile(given, ownership.bytes(source orelse return false, len));
        }

        /// SDL's `mkdir`.
        pub fn mkdir(self: *Self, path: ?[:0]const u8) bool {
            return self.context().mkdir(path orelse return false);
        }

        /// SDL's `remove`.
        pub fn remove(self: *Self, path: ?[:0]const u8) bool {
            return self.context().remove(path orelse return false);
        }

        /// SDL's `rename`.
        pub fn rename(self: *Self, old: ?[:0]const u8, new: ?[:0]const u8) bool {
            return self.context().rename(old orelse return false, new orelse return false);
        }

        /// SDL's `copy`.
        pub fn copy(self: *Self, old: ?[:0]const u8, new: ?[:0]const u8) bool {
            return self.context().copy(old orelse return false, new orelse return false);
        }

        /// SDL's `space_remaining`.
        pub fn spaceRemaining(self: *Self) u64 {
            return self.context().spaceRemaining();
        }
    };
}
