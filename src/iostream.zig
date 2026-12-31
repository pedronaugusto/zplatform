//! I/O streams (`SDL_iostream.h`): files, memory and the app's own sources
//! behind one handle, `*IoStream`, which SDL's loaders take too
//! (`surface.Surface.loadIo`, `audio.loadWavIo`,
//! `gamepad.addMappingsFromIo`).
//!
//!     const stream = try iostream.IoStream.fromFile("level.dat", .read);
//!     defer stream.close() catch {}; // read only: nothing is lost
//!     const magic = try stream.readInt(u32, .little);
//!     var buffer: [4096]u8 = undefined;
//!     while (true) {
//!         const part = try stream.read(&buffer);
//!         if (part.len == 0) break; // the end of the file
//!         use(part);
//!     }
//!
//! `loadFile` and `saveFile` move a whole file in one call.
//!
//! **Why a transfer stopped.** SDL returns a count and keeps the reason in
//! the stream's status, where an end, a pipe with nothing in it yet and a
//! failure all look like 0. Here they differ in type: `IoStream.read`
//! returns an empty slice only at the end, `error.NotReady` for a
//! non-blocking stream with nothing to give, and `error.SdlFailed` for a
//! failure. A transfer that moved some bytes returns them, and the next one
//! starts after them and gives the reason. Nothing is skipped, but for what
//! SDL had read ahead of a Windows file whose next read fails
//! (`IoStream.read`).
//!
//! **Closing.** `IoStream.close` ends the stream whether it succeeds or
//! not. A file SDL wrote through a buffer reaches the system only then, so
//! a full disk may first show as a failed `close`: a writer checks it.
//!
//! **Threads.** Any thread may open a stream, and any one thread at a time
//! may use it: a stream has no lock, and SDL checks nothing. Move it
//! between threads only with a synchronisation of the app's own. The
//! methods of a context given to `IoStream.open` run on the thread that
//! makes the call.
//!
//! **Quitting.** `SDL_Quit` destroys every properties group, the ones that
//! belong to streams included. A file or an app's stream still open works
//! on. A `DynamicMem` can no longer grow, so a write that needs room fails,
//! nor hand over its memory, which leaks. The free function set on a
//! `fromMem` stream is not called. Close streams before SDL quits.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const format = @import("format.zig");
const log = @import("log.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const properties = @import("properties.zig");
const windows_pipe = @import("windows_pipe.zig");

const Error = err.Error;
const Owned = ownership.Owned;
const Properties = properties.Properties;

/// The errors of a transfer.
pub const IoError = Error || error{
    /// A non-blocking stream (a process's pipe, an app's own) can move
    /// nothing now. Nothing is wrong with it: try again later.
    NotReady,
};

/// The errors of a read of one value.
pub const ReadIntError = IoError || error{
    /// The stream ended before the value's last byte.
    EndOfStream,
};

/// How `IoStream.fromFile` opens a file, always as binary: SDL's mode
/// strings, less the ones it takes and cannot use.
///
/// A stream that both reads and writes (`read_update`, `write_update`,
/// `write_new_update`, `append_update`) is C's `FILE` on Linux and macOS,
/// and C wants a step between the two, which SDL does not add:
///
/// - before a read that follows a write, a seek or `IoStream.flush`;
/// - before a write that follows a read, a seek, unless the read met the
///   end of the file. **A flush does not do here**: the write may land
///   after what C read ahead, not after what was returned.
///
/// `seek(0, .cur)` is no such seek: SDL takes it for `tell` and skips it. To
/// stay in place, seek `.set` to what `tell` returns.
pub const Mode = enum {
    /// Reads a file that exists.
    read,
    /// Writes a new file, emptying one that exists.
    write,
    /// Writes a new file, and fails when one exists.
    write_new,
    /// Writes at the end of a file, creating it when there is none.
    append,
    /// Reads and writes a file that exists.
    read_update,
    /// Reads and writes a new file, emptying one that exists.
    write_update,
    /// Reads and writes a new file, and fails when one exists.
    write_new_update,
    /// Reads anywhere in a file and writes at its end, creating it when
    /// there is none.
    append_update,

    /// SDL's mode string.
    pub fn string(self: Mode) [:0]const u8 {
        return switch (self) {
            .read => "rb",
            .write => "wb",
            .write_new => "wbx",
            .append => "ab",
            .read_update => "r+b",
            .write_update => "w+b",
            .write_new_update => "w+bx",
            .append_update => "a+b",
        };
    }
};

/// Where a seek counts from, as SDL's `SDL_IOWhence`.
pub const Whence = enum(c.iostream.SDL_IOWhence) {
    /// The start.
    set = c.iostream.SDL_IO_SEEK_SET,
    /// The current position.
    cur = c.iostream.SDL_IO_SEEK_CUR,
    /// The end; an offset back from it is negative.
    end = c.iostream.SDL_IO_SEEK_END,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.iostream.SDL_IOWhence;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_IO_SEEK_";
};

/// What the last transfer left a stream in, as SDL's `SDL_IOStatus`. A
/// stream implemented in C may set a value SDL does not name, so the enum
/// is open.
pub const Status = enum(c.iostream.SDL_IOStatus) {
    /// The last transfer was whole, or stopped short with no reason given.
    ready = c.iostream.SDL_IO_STATUS_READY,
    /// It failed.
    @"error" = c.iostream.SDL_IO_STATUS_ERROR,
    /// It reached the end.
    eof = c.iostream.SDL_IO_STATUS_EOF,
    /// The stream is non-blocking and could move no more.
    not_ready = c.iostream.SDL_IO_STATUS_NOT_READY,
    /// It was a write to a stream that only reads.
    readonly = c.iostream.SDL_IO_STATUS_READONLY,
    /// It was a read of a stream that only writes.
    writeonly = c.iostream.SDL_IO_STATUS_WRITEONLY,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.iostream.SDL_IOStatus;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_IO_STATUS_";
};

/// The most bytes one `read` or `write` hands SDL, 1 GiB. SDL cuts a
/// transfer's size to 32 bits on Windows, where a whole multiple of 4 GiB
/// would read as the end of the file (SDL_iostream.c:248, :296), and macOS
/// refuses more than an `int` holds on a descriptor.
pub const max_transfer = 1 << 30;

/// The longest text, in bytes, that `IoStream.print` takes.
pub const max_print_len = 1023;

/// An I/O stream. Make one with `fromFile`, `fromMem`, `fromConstMem`,
/// `fromDynamicMem` or `open`, and end it with `close`.
///
/// SDL checks a stream for NULL alone: a call on one already closed is a
/// use after free.
pub const IoStream = opaque {
    /// SDL's type, which a `*IoStream` is a pointer to.
    pub const Raw = c.iostream.SDL_IOStream;

    /// The stream SDL's pointer stands for.
    pub fn fromRaw(raw: *Raw) *IoStream {
        return mirror.cast(*IoStream, raw);
    }

    /// The stream SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*Raw) ?*IoStream {
        return if (raw) |stream| fromRaw(stream) else null;
    }

    /// SDL's pointer for the stream.
    pub fn toRaw(self: *IoStream) *Raw {
        return mirror.cast(*Raw, self);
    }

    /// Opens the file at `path`, UTF-8 on every platform. Fails for a
    /// directory, and as `mode` says. On Windows a file open for writing
    /// is open to nobody else, and one open for reading to readers only.
    ///
    /// Its properties hold the system's own handle for the file
    /// (`SDL_PROP_IOSTREAM_FILE_DESCRIPTOR_NUMBER`,
    /// `SDL_PROP_IOSTREAM_STDIO_FILE_POINTER`,
    /// `SDL_PROP_IOSTREAM_WINDOWS_HANDLE_POINTER`), which the stream
    /// closes.
    pub fn fromFile(path: [:0]const u8, mode: Mode) Error!*IoStream {
        return fromRaw(try err.nonNull(c.iostream.SDL_IOFromFile(path, mode.string())));
    }

    /// A stream that reads and writes `memory` in place, and cannot grow
    /// it: a write past the end moves what fits and then fails. The bytes
    /// stay the caller's, and must stay valid until the stream closes.
    ///
    /// SDL frees them only when the stream's property
    /// `SDL_PROP_IOSTREAM_MEMORY_FREE_FUNC_POINTER` is set to a C function
    /// (`SDL_free_func`), which `close` then calls with their address.
    pub fn fromMem(memory: []u8) Error!*IoStream {
        return fromRaw(try err.nonNull(c.iostream.SDL_IOFromMem(memory.ptr, memory.len)));
    }

    /// A stream that reads `memory` in place, as `fromMem` does, and
    /// refuses each write. The bytes stay the caller's, and must stay valid
    /// until the stream closes.
    pub fn fromConstMem(memory: []const u8) Error!*IoStream {
        return fromRaw(try err.nonNull(c.iostream.SDL_IOFromConstMem(memory.ptr, memory.len)));
    }

    /// A stream over memory of SDL's own, empty at first, which grows as it
    /// is written. It has a type of its own, whose `take` hands the memory
    /// over.
    pub fn fromDynamicMem() Error!DynamicMem {
        return .{ .stream = fromRaw(try err.nonNull(c.iostream.SDL_IOFromDynamicMem())) };
    }

    /// A stream the app implements. `context` points to a value whose type
    /// has `read`, `write` or both, and any of the others:
    ///
    /// - `pub fn read(self, buffer: []u8) ReadResult`, which fills some or
    ///   all of `buffer`, never empty. After a part, it is called again for
    ///   the rest, until the buffer is full or it says why not, so SDL
    ///   always learns the reason for a short read. The next read starts
    ///   where that part ended, and a lasting failure must fail again;
    /// - `pub fn write(self, bytes: []const u8) WriteResult`, the same for
    ///   writing;
    /// - `pub fn seek(self, offset: i64, whence: Whence) ?u64`, which
    ///   returns the new position from the start, or null when it cannot
    ///   move. `tell` is a seek of 0 from `.cur`;
    /// - `pub fn size(self) ?u64`, the whole size, or null when it is not
    ///   known. Without it SDL seeks to the end and back;
    /// - `pub fn flush(self) Status`, `.ready` once everything written is
    ///   where it belongs, else why not. Without it a flush succeeds;
    /// - `pub fn close(self) bool`, called once, last, by whatever closes
    ///   the stream; false when something written was lost. The stream ends
    ///   either way, so the context may free itself here.
    ///
    /// A method that fails sets SDL's message with `error.setError`. A
    /// missing `read`, `write` or `seek` is a stream that cannot, and SDL
    /// fails the call. Each runs on the thread using the stream, with no
    /// lock held, and must not use the stream itself.
    ///
    /// SDL copies what it needs of the interface; `context` must stay
    /// valid until the stream closes. When `open` fails, which only a lack
    /// of memory causes, no method has run and none will, `close` included.
    pub fn open(context: anytype) Error!*IoStream {
        const Child = @typeInfo(@TypeOf(context)).pointer.child;
        if (!@hasDecl(Child, "read") and !@hasDecl(Child, "write"))
            @compileError(@typeName(Child) ++ " has no public read or write method, so nothing could use its stream");
        const adapter = callback.view(Adapter(@TypeOf(context)), context);
        const closing = callback.stored(InterfaceCallback("close"), "close", adapter);
        var interface = std.mem.zeroes(c.iostream.SDL_IOStreamInterface);
        interface.version = @sizeOf(c.iostream.SDL_IOStreamInterface);
        interface.close = closing.function;
        if (@hasDecl(Child, "size")) interface.size = callback.stored(InterfaceCallback("size"), "size", adapter).function;
        if (@hasDecl(Child, "seek")) interface.seek = callback.stored(InterfaceCallback("seek"), "seek", adapter).function;
        if (@hasDecl(Child, "read")) interface.read = callback.stored(InterfaceCallback("read"), "read", adapter).function;
        if (@hasDecl(Child, "write")) interface.write = callback.stored(InterfaceCallback("write"), "write", adapter).function;
        if (@hasDecl(Child, "flush")) interface.flush = callback.stored(InterfaceCallback("flush"), "flush", adapter).function;
        const raw = try err.nonNull(c.iostream.SDL_OpenIO(&interface, closing.userdata));
        // SDL calls nothing before it returns, so the count starts now.
        _ = closing.commit();
        return fromRaw(raw);
    }

    /// Closes the stream, writing out what is buffered, and frees it with
    /// its properties. Fails when that write fails, which is where a full
    /// disk may first show. **The stream is gone either way**: do not close
    /// it again. This does not wait for the disk; `flush` does.
    pub fn close(self: *IoStream) Error!void {
        return err.ok(c.iostream.SDL_CloseIO(self.toRaw()));
    }

    /// The stream's properties, which end with it. The group is made on the
    /// first call, for a stream whose maker did not need it.
    pub fn getProperties(self: *IoStream) Error!Properties {
        return @fromBackingInt(try err.nonZero(c.iostream.SDL_GetIOProperties(self.toRaw())));
    }

    /// What the last transfer or flush left the stream in. Only those
    /// change it, and one of no bytes does not. The errors of `read` and
    /// `write` carry it already; ask here why a part came back short.
    pub fn getStatus(self: *IoStream) Status {
        return @fromBackingInt(c.iostream.SDL_GetIOStatus(self.toRaw()));
    }

    /// The size of the whole stream, in bytes. Fails for one that has none
    /// (a pipe). For a file on Linux and macOS, and an app's stream with no
    /// `size`, SDL seeks to the end and back to find it.
    pub fn getSize(self: *IoStream) Error!u64 {
        return position(c.iostream.SDL_GetIOSize(self.toRaw()));
    }

    /// Moves to `offset` from `whence`, and returns the new position from
    /// the start. Fails for a stream that cannot seek. A stream over memory
    /// stops at its start or its end, without failing, where a file may
    /// move past its end. Check an offset read from a file first: over
    /// memory SDL adds it to an address, and one large enough to wrap lands
    /// at the wrong end.
    pub fn seek(self: *IoStream, offset: i64, whence: Whence) Error!u64 {
        return position(c.iostream.SDL_SeekIO(self.toRaw(), offset, @backingInt(whence)));
    }

    /// The position from the start. Fails for a stream that cannot seek.
    pub fn tell(self: *IoStream) Error!u64 {
        return position(c.iostream.SDL_TellIO(self.toRaw()));
    }

    /// Reads into `buffer` and returns the part filled, which is empty only
    /// at the end of the stream (or for an empty `buffer`, which reads
    /// nothing). A part shorter than `buffer` is no failure and no end: the
    /// next read says which it was. One call reads at most `max_transfer`.
    ///
    /// Fails with `error.NotReady` when a non-blocking stream has nothing
    /// now, and with `error.SdlFailed` for a failed read, a stream that
    /// only writes, and one that gave nothing and no reason, which only a
    /// stream made in C can do.
    ///
    /// SDL reads a Windows file up to 1,024 bytes ahead. A disk that fails
    /// the read after that loses them, and this fails. A pipe there loses
    /// nothing, and an empty one that blocks (SDL's of a process do not) may
    /// give a byte at a time. SDL's own readers of a stream (`Surface.loadIo`
    /// and the like) have no such care: give them a Windows pipe that neither
    /// `read` nor `readInt` has begun, or load it with `loadFileIo`
    /// (UPSTREAM.md).
    pub fn read(self: *IoStream, buffer: []u8) IoError![]u8 {
        if (buffer.len == 0) return buffer;
        const part = buffer[0..@min(buffer.len, max_transfer)];
        const got = windows_pipe.read(self.toRaw(), part);
        if (got == 0 and self.getStatus() != .eof) return self.failure();
        return part[0..got];
    }

    /// Writes `bytes` and returns how many it wrote, at least one (or none
    /// for an empty `bytes`, which writes nothing). Fewer than `bytes.len`
    /// is no failure: write the rest, and that write says why. One call
    /// writes at most `max_transfer`. `saveFileIo` writes all of them.
    ///
    /// Fails with `error.NotReady` when a non-blocking stream takes nothing
    /// now, and with `error.SdlFailed` for a failed write and a stream that
    /// only reads. A file's writes are buffered, so a success here is not
    /// yet on the disk: `close` and `flush` report the rest.
    pub fn write(self: *IoStream, bytes: []const u8) IoError!usize {
        if (bytes.len == 0) return 0;
        const part = bytes[0..@min(bytes.len, max_transfer)];
        const written = c.iostream.SDL_WriteIO(self.toRaw(), part.ptr, part.len);
        return if (written == 0) self.failure() else written;
    }

    /// Writes `args` formatted by `fmt`, as `std.fmt` does. Zig formats the
    /// text into `max_print_len + 1` bytes on the stack, and a longer text
    /// is `error.TooLong`, with nothing written: it is never cut. `writer`
    /// takes text of any length.
    ///
    /// Fails as `write` does, and when only part of the text was written,
    /// which leaves that part in the stream. SDL takes the text as a C
    /// string, so one holding a 0 byte fails after what is before it. SDL
    /// copies the text through a block it allocates on each call. Without
    /// memory for it nothing is written, and the error is `NotReady` when
    /// that is how the transfer before ended.
    pub fn print(self: *IoStream, comptime fmt: []const u8, args: anytype) (IoError || err.TooLong)!void {
        // format.bounded marks a text it cut, which a file must not hold.
        if (std.fmt.count(fmt, args) > max_print_len) return error.TooLong;
        var buffer: [max_print_len + 1]u8 = undefined;
        const text = format.bounded(&buffer, fmt, args);
        const written = c.iostream.SDL_IOprintf(self.toRaw(), "%s", text.ptr);
        if (written != text.len) return self.failure();
    }

    /// Writes out what is buffered, and for a file waits until the system
    /// has it on the disk, which is slow (`F_FULLFSYNC` on macOS,
    /// `fdatasync` on Linux, `FlushFileBuffers` on Windows): a call for a
    /// save that must survive a power cut, not for every write. Fails with
    /// `error.NotReady` when a non-blocking stream could not take it all.
    ///
    /// Fails too where there is no disk to wait for: a file system without
    /// the call (`F_FULLFSYNC` on some network volumes), and on Linux and
    /// macOS a path that names a pipe or a terminal, though what was
    /// buffered is then written out. On Windows a file opened with `.read`
    /// has no right to it, and fails.
    pub fn flush(self: *IoStream) IoError!void {
        if (!c.iostream.SDL_FlushIO(self.toRaw())) return self.failure();
    }

    /// Reads one integer of type `T`, stored in `endian` order: `u8`, `i8`
    /// and the signed and unsigned 16, 32 and 64-bit integers. Any other
    /// type does not compile.
    ///
    /// **A failure loses its place**: bytes of a value cut short, by the end
    /// of the stream (`error.EndOfStream`), a non-blocking stream
    /// (`error.NotReady`) or a failure, are taken and gone, and the byte after
    /// them may be too. For a non-blocking stream collect the bytes with
    /// `read` and use `std.mem.readInt`.
    pub fn readInt(self: *IoStream, comptime T: type, endian: std.lang.Endian) ReadIntError!T {
        const raw = self.toRaw();
        const little = endian == .little;
        var value: T = 0;
        const whole = switch (T) {
            u8 => c.iostream.SDL_ReadU8(raw, &value),
            i8 => c.iostream.SDL_ReadS8(raw, &value),
            u16 => if (little) c.iostream.SDL_ReadU16LE(raw, &value) else c.iostream.SDL_ReadU16BE(raw, &value),
            i16 => if (little) c.iostream.SDL_ReadS16LE(raw, &value) else c.iostream.SDL_ReadS16BE(raw, &value),
            u32 => if (little) c.iostream.SDL_ReadU32LE(raw, &value) else c.iostream.SDL_ReadU32BE(raw, &value),
            i32 => if (little) c.iostream.SDL_ReadS32LE(raw, &value) else c.iostream.SDL_ReadS32BE(raw, &value),
            u64 => if (little) c.iostream.SDL_ReadU64LE(raw, &value) else c.iostream.SDL_ReadU64BE(raw, &value),
            i64 => if (little) c.iostream.SDL_ReadS64LE(raw, &value) else c.iostream.SDL_ReadS64BE(raw, &value),
            else => @compileError("a stream's integer is 8, 16, 32 or 64 bits, not " ++ @typeName(T)),
        };
        if (whole) return value;
        // A Windows file gives its last bytes, and a pipe those that have come,
        // with the reason left to the next read.
        var next: [1]u8 = undefined;
        if (self.getStatus() == .ready and c.iostream.SDL_ReadIO(raw, &next, 1) > 0) return error.NotReady;
        return if (self.getStatus() == .eof) error.EndOfStream else self.failure();
    }

    /// Writes `value`, one of `readInt`'s types, in `endian` order. A
    /// failure may leave the value's first bytes written, `error.NotReady`
    /// included: for a non-blocking stream use `std.mem.writeInt` and
    /// `write`.
    pub fn writeInt(self: *IoStream, comptime T: type, value: T, endian: std.lang.Endian) IoError!void {
        const raw = self.toRaw();
        const little = endian == .little;
        const whole = switch (T) {
            u8 => c.iostream.SDL_WriteU8(raw, value),
            i8 => c.iostream.SDL_WriteS8(raw, value),
            u16 => if (little) c.iostream.SDL_WriteU16LE(raw, value) else c.iostream.SDL_WriteU16BE(raw, value),
            i16 => if (little) c.iostream.SDL_WriteS16LE(raw, value) else c.iostream.SDL_WriteS16BE(raw, value),
            u32 => if (little) c.iostream.SDL_WriteU32LE(raw, value) else c.iostream.SDL_WriteU32BE(raw, value),
            i32 => if (little) c.iostream.SDL_WriteS32LE(raw, value) else c.iostream.SDL_WriteS32BE(raw, value),
            u64 => if (little) c.iostream.SDL_WriteU64LE(raw, value) else c.iostream.SDL_WriteU64BE(raw, value),
            i64 => if (little) c.iostream.SDL_WriteS64LE(raw, value) else c.iostream.SDL_WriteS64BE(raw, value),
            else => @compileError("a stream's integer is 8, 16, 32 or 64 bits, not " ++ @typeName(T)),
        };
        if (!whole) return self.failure();
    }

    /// A `std.Io.Reader` over the stream, through `buffer` (`Reader`).
    pub fn reader(self: *IoStream, buffer: []u8) Reader {
        return .init(self, buffer);
    }

    /// A `std.Io.Writer` over the stream, through `buffer` (`Writer`).
    pub fn writer(self: *IoStream, buffer: []u8) Writer {
        return .init(self, buffer);
    }

    /// Why a transfer that moved nothing, or not all of a value, stopped.
    /// SDL clears its message before each transfer, and a short one may
    /// leave none, so that `error.SdlFailed` would have nothing to say.
    fn failure(self: *IoStream) IoError {
        if (self.getStatus() == .not_ready) return error.NotReady;
        if (err.lastError().len == 0) err.setError("the stream stopped short and gave no reason", .{});
        return error.SdlFailed;
    }
};

/// SDL's position or size, its -1 as a failure.
fn position(result: i64) Error!u64 {
    return aegis.int.cast(u64, result) catch error.SdlFailed;
}

//=============================================================================
// Memory that grows
//=============================================================================

/// A stream over memory SDL allocates and grows, from
/// `IoStream.fromDynamicMem`. Write through `stream`, then end it once:
/// with `take`, which hands the memory over, or `close`, which frees it.
///
/// After a write that failed for want of memory, do not use this again, not
/// even to end it: SDL may have moved the memory and still name the old
/// block, which `getMemory` and `take` would return and `close` free a
/// second time (UPSTREAM.md). Leaking the stream is the safe end.
///
/// It grows by whole chunks of 1,024 bytes, one reallocation at a time, or
/// of what the stream's property `SDL_PROP_IOSTREAM_DYNAMIC_CHUNKSIZE_NUMBER`
/// is set to: set a large one before writing much in small pieces.
pub const DynamicMem = struct {
    /// The stream, to read, write and seek like any other.
    stream: *IoStream,

    /// What the stream holds, read in place: from its start, whatever the
    /// position. Valid until the next write, `take` or `close`.
    pub fn getMemory(self: DynamicMem) Error![]const u8 {
        return try self.contents();
    }

    /// Closes the stream and returns what it holds, the caller's to free
    /// with `deinit`. The stream is gone also when this fails.
    ///
    /// SDL would have the caller take the memory out of the stream and
    /// then do nothing but close it, since a write in between would go
    /// into, and may free, memory the stream no longer owns. This is both
    /// in one.
    pub fn take(self: DynamicMem) Error!Owned([]u8) {
        const detached = self.detach();
        const closed = self.stream.close();
        const memory = try detached;
        closed catch |failure| {
            memory.deinit();
            return failure;
        };
        return memory;
    }

    /// Closes the stream and frees its memory.
    pub fn close(self: DynamicMem) Error!void {
        return self.stream.close();
    }

    fn contents(self: DynamicMem) Error![]u8 {
        const len = aegis.int.cast(usize, try self.stream.getSize()) catch
            aegis.assert.never("a memory stream holds more than memory does");
        if (len == 0) return &.{};
        const group = try self.stream.getProperties();
        const memory = group.get(.SDL_PROP_IOSTREAM_DYNAMIC_MEMORY_POINTER, null) orelse {
            err.setError("the stream's memory is gone from its properties: SDL has quit, or it was taken already", .{});
            return error.SdlFailed;
        };
        return ownership.writableBytes(memory, len);
    }

    /// The memory, out of the stream's hands: closing it no longer frees
    /// it.
    fn detach(self: DynamicMem) Error!Owned([]u8) {
        const memory = try self.contents();
        if (memory.len == 0) {
            // Nothing was written, so SDL has no block to give; an owned
            // empty slice needs one that SDL_free takes.
            const block = ownership.handOver(u8, &.{}, 0) orelse return error.SdlFailed;
            return .adopt(ownership.writableCounted(u8, block, 0));
        }
        const group = try self.stream.getProperties();
        try group.clear(properties.nameOf(.SDL_PROP_IOSTREAM_DYNAMIC_MEMORY_POINTER));
        return .adopt(memory);
    }
};

//=============================================================================
// Streams the app implements
//=============================================================================

/// What a read of an app's stream did (`IoStream.open`).
pub const ReadResult = union(enum) {
    /// It filled this many bytes, at least one and at most the buffer's.
    bytes: usize,
    /// The stream has ended.
    end,
    /// Nothing is there now, and more may come.
    not_ready,
    /// It failed, and set SDL's message with `error.setError`.
    failed,
};

/// What a write to an app's stream did (`IoStream.open`).
pub const WriteResult = union(enum) {
    /// It took this many bytes, at least one and at most those given.
    bytes: usize,
    /// It can take nothing now, and may later.
    not_ready,
    /// It failed, and set SDL's message with `error.setError`.
    failed,
};

/// The type of the callback `name` of SDL's `SDL_IOStreamInterface`.
fn InterfaceCallback(comptime name: []const u8) type {
    return @FieldType(c.iostream.SDL_IOStreamInterface, name);
}

/// SDL's view of an `IoStream.open` context: SDL's callbacks, each handed
/// on to the context's method of the same name.
fn Adapter(comptime Context: type) type {
    return opaque {
        const Self = @This();
        const Child = @typeInfo(Context).pointer.child;

        fn context(self: *Self) Context {
            return callback.contextOf(Context, self);
        }

        /// SDL's `size`.
        pub fn size(self: *Self) i64 {
            return rawPosition(self.context().size());
        }

        /// SDL's `seek`. SDL hands on any `whence` a C caller gives it.
        pub fn seek(self: *Self, offset: i64, whence: ?Whence) i64 {
            const from = whence orelse {
                err.setError("Unknown value for 'whence'", .{});
                return -1;
            };
            return rawPosition(self.context().seek(offset, from));
        }

        /// SDL's `read`.
        pub fn read(self: *Self, ptr: ?*anyopaque, len: usize, status: ?*c.iostream.SDL_IOStatus) usize {
            const buffer = ownership.writableBytes(ptr orelse return 0, len);
            const reason = status orelse return 0;
            var filled: usize = 0;
            while (filled < len) switch (self.context().read(buffer[filled..])) {
                .bytes => |count| filled += checked(count, len - filled),
                .end => return stopped(reason, .eof, filled),
                .not_ready => return stopped(reason, .not_ready, filled),
                .failed => return stopped(reason, .@"error", filled),
            };
            return filled;
        }

        /// SDL's `write`.
        pub fn write(self: *Self, ptr: ?*const anyopaque, len: usize, status: ?*c.iostream.SDL_IOStatus) usize {
            const bytes = ownership.bytes(ptr orelse return 0, len);
            const reason = status orelse return 0;
            var taken: usize = 0;
            while (taken < len) switch (self.context().write(bytes[taken..])) {
                .bytes => |count| taken += checked(count, len - taken),
                .not_ready => return stopped(reason, .not_ready, taken),
                .failed => return stopped(reason, .@"error", taken),
            };
            return taken;
        }

        /// SDL's `flush`.
        pub fn flush(self: *Self, status: ?*c.iostream.SDL_IOStatus) bool {
            const result: Status = self.context().flush();
            if (result == .ready) return true;
            if (status) |reason| reason.* = @backingInt(result);
            return false;
        }

        /// SDL's `close`: the end of the registration.
        pub fn close(self: *Self) bool {
            callback.stored(InterfaceCallback("close"), "close", self).release();
            return if (@hasDecl(Child, "close")) self.context().close() else true;
        }
    };
}

/// A context's count, which SDL and its loaders trust to index the caller's
/// buffer.
fn checked(count: usize, room: usize) usize {
    aegis.assert.invariant(count > 0 and count <= room, "zplatform.iostream: a context's read or write returned a count of 0, or more bytes than it was given");
    return count;
}

/// Leaves the reason a transfer stopped where SDL keeps it, and returns the
/// count moved before.
fn stopped(reason: *c.iostream.SDL_IOStatus, status: Status, moved: usize) usize {
    reason.* = @backingInt(status);
    return moved;
}

/// A context's position or size as SDL takes it, -1 for none.
fn rawPosition(value: ?u64) i64 {
    return aegis.int.cast(i64, value orelse return -1) catch -1;
}

//=============================================================================
// Std's reader and writer
//=============================================================================

/// A `std.Io.Reader` over a stream, from `IoStream.reader`: std's own
/// parsers and `take` functions over what only SDL opens (an Android asset,
/// a process's pipe, an app's stream).
///
///     var buffer: [1024]u8 = undefined;
///     var reader = stream.reader(&buffer);
///     while (try reader.interface.takeDelimiter('\n')) |line| use(line);
///
/// Pass on `&reader.interface`, and never a copy of it. It reads ahead into
/// `buffer`, so the stream's own position is past what was taken; drop the
/// reader before using the stream directly. `buffer` holds at least one byte,
/// and as many as the longest thing taken whole: std asserts both.
pub const Reader = struct {
    /// The stream read.
    stream: *IoStream,
    /// Std's reader.
    interface: std.Io.Reader,
    /// Why `interface` last failed with `error.ReadFailed`. After
    /// `error.NotReady` nothing is lost, and the same call may be made
    /// again.
    failure: ?IoError = null,

    /// A reader of `stream` through `buffer`.
    pub fn init(stream: *IoStream, buffer: []u8) Reader {
        return .{
            .stream = stream,
            .interface = .{ .vtable = &.{ .stream = streamTo }, .buffer = buffer, .seek = 0, .end = 0 },
        };
    }

    fn streamTo(interface: *std.Io.Reader, w: *std.Io.Writer, limit: std.Io.Limit) std.Io.Reader.StreamError!usize {
        const self: *Reader = @alignCast(@fieldParentPtr("interface", interface));
        const room = limit.slice(try w.writableSliceGreedy(1));
        // An empty read is no end of the stream.
        if (room.len == 0) return 0;
        const part = self.stream.read(room) catch |reason| {
            self.failure = reason;
            return error.ReadFailed;
        };
        if (part.len == 0) return error.EndOfStream;
        w.advance(part.len);
        return part.len;
    }
};

/// A `std.Io.Writer` over a stream, from `IoStream.writer`: `print` with no
/// limit on its length and no allocation, and std's encoders.
///
/// Pass on `&writer.interface`, and never a copy of it. What is in `buffer`
/// reaches the stream only through `interface.flush`, which must come
/// before the stream is closed or used directly, and is not
/// `IoStream.flush`.
pub const Writer = struct {
    /// The stream written.
    stream: *IoStream,
    /// Std's writer.
    interface: std.Io.Writer,
    /// Why `interface` last failed with `error.WriteFailed`. After
    /// `error.NotReady` from `interface.flush`, what was not written is
    /// still in the buffer, and the flush may be made again.
    failure: ?IoError = null,

    /// A writer to `stream` through `buffer`.
    pub fn init(stream: *IoStream, buffer: []u8) Writer {
        return .{
            .stream = stream,
            .interface = .{ .vtable = &.{ .drain = drain }, .buffer = buffer },
        };
    }

    fn drain(interface: *std.Io.Writer, data: []const []const u8, splat: usize) std.Io.Writer.Error!usize {
        const self: *Writer = @alignCast(@fieldParentPtr("interface", interface));
        if (interface.end > 0) return interface.consume(try self.put(interface.buffered()));
        for (data[0 .. data.len - 1]) |bytes| {
            if (bytes.len > 0) return self.put(bytes);
        }
        if (splat == 0) return 0;
        const pattern = data[data.len - 1];
        // Std pads with one byte many times over. The buffer is empty here,
        // so a run of them goes through it, not a call to SDL for each.
        const run = interface.buffer[0..@min(splat, interface.buffer.len)];
        if (pattern.len != 1 or run.len < 2) return self.put(pattern);
        @memset(run, pattern[0]);
        return self.put(run);
    }

    fn put(self: *Writer, bytes: []const u8) std.Io.Writer.Error!usize {
        return self.stream.write(bytes) catch |reason| {
            self.failure = reason;
            return error.WriteFailed;
        };
    }
};

//=============================================================================
// Whole files
//=============================================================================

/// The whole file at `path`, as `loadFileIo` reads it. The caller frees it
/// with `deinit`. Any thread may call it.
///
/// It is `SDL_LoadFile`, which returns what it had read as if it were the
/// whole file when a read fails midway; this fails. A file that was read
/// whole is returned even if closing it fails, as nothing was written that
/// could be lost; SDL's log is told (`log.Category.system`).
pub fn loadFile(path: [:0]const u8) (IoError || err.TooLong)!Owned([:0]u8) {
    const stream = try IoStream.fromFile(path, .read);
    defer stream.close() catch
        log.warn(.system, "{s} was read, and closing it failed: {s}", .{ path, err.lastError() });
    return loadFileIo(stream);
}

/// Everything from `stream`'s position to its end, with a 0 byte after it
/// that its length does not count. The caller frees it with `deinit`. The
/// stream stays open, whether this fails or not, and the caller closes it.
///
/// A non-blocking stream is waited for, a millisecond at a time and without
/// limit. A file whose size the system gives as 0 though it has contents
/// (some of Linux's `/proc`) loads as empty: use `read`.
///
/// Fails when a read fails or stops with no reason given, for a stream that
/// only writes (a file opened so and still empty loads as empty), and with
/// `error.NotReady` for an empty stream whose last transfer was not ready,
/// on which SDL would wait for ever.
///
/// On Windows, a file with more left to read than SDL's 32-bit sizes reach,
/// as any whole one of 4 GiB or more has, is `error.TooLong`, with nothing
/// read: SDL would return a part of it as the whole. Read it with
/// `IoStream.read`, which has no such limit.
pub fn loadFileIo(stream: *IoStream) (IoError || err.TooLong)!Owned([:0]u8) {
    if (windows_pipe.is(stream.toRaw())) {
        const data = windows_pipe.load(stream.toRaw()) orelse return error.SdlFailed;
        if (stream.getStatus() == .eof) return data;
        data.deinit();
        return stream.failure();
    }
    const size = c.iostream.SDL_GetIOSize(stream.toRaw());
    if (cutByWindows(stream, size)) return error.TooLong;
    // SDL reads nothing of an empty stream, so the status it judges is an
    // earlier transfer's.
    if (size == 0 and stream.getStatus() == .not_ready) return error.NotReady;
    var len: usize = 0;
    const memory = try err.nonNull(c.iostream.SDL_LoadFile_IO(stream.toRaw(), &len, false));
    const data: Owned([:0]u8) = .adopt(ownership.writableBytes(memory, len + 1)[0..len :0]);
    const whole = switch (stream.getStatus()) {
        .eof => true,
        // SDL stops once it has the size it was told. Short of that, or with
        // no size, the stream gave nothing and no reason.
        .ready => if (aegis.int.narrow(usize, size)) |all| len == all else false,
        .writeonly => false,
        // Nothing was read, so the status is an earlier transfer's.
        else => size == 0,
    };
    if (whole) return data;
    data.deinit();
    return stream.failure();
}

/// Whether `SDL_LoadFile_IO` would stop short of the end of `stream`, of
/// `size` bytes. SDL's Windows files alone cut a read's size to 32 bits
/// (SDL_iostream.c:248). SDL asks for the whole size, gets at most its
/// remainder by 4 GiB, and then asks for a multiple of 4 GiB, which is cut
/// to 0 and reads as the end.
fn cutByWindows(stream: *IoStream, size: i64) bool {
    if (builtin.target.os.tag != .windows or size <= std.math.maxInt(u32)) return false;
    const group = stream.getProperties() catch return true;
    if (!group.has(properties.nameOf(.SDL_PROP_IOSTREAM_WINDOWS_HANDLE_POINTER))) return false;
    const all = position(size) catch return false;
    // Asking for the position also drops SDL's read-ahead, which would
    // otherwise change the sum.
    const at = stream.tell() catch 0;
    return all -| at > all % (1 << 32);
}

/// Writes `data` as the file at `path`, replacing one that exists, in
/// place: a failure leaves part of it. Any thread may call it.
///
/// Fails when a write fails and when closing the file does: a success is data
/// the system has. When both fail, `lastError` may be the closing's.
///
/// It does what `SDL_SaveFile` does, and right where that is not
/// (`saveFileIo`).
pub fn saveFile(path: [:0]const u8, data: []const u8) Error!void {
    const stream = try IoStream.fromFile(path, .write);
    return ownership.closeAfter(stream, saveFileIo(stream, data));
}

/// Writes all of `data` to `stream`. A non-blocking stream is waited for, a
/// millisecond at a time and without limit. The stream stays open, whether
/// this fails or not, and the caller closes it: what a file has buffered
/// reaches the system only then, so the close is checked too.
///
/// Fails when a write fails, and for a stream that only reads.
///
/// It takes the place of `SDL_SaveFile_IO`, which goes on from the wrong
/// byte after a wait or a second short write and reports success, and drops
/// a failed close (UPSTREAM.md).
pub fn saveFileIo(stream: *IoStream, data: []const u8) Error!void {
    var rest = data;
    while (rest.len > 0) {
        const written = stream.write(rest) catch |failure| switch (failure) {
            error.NotReady => {
                c.timer.SDL_Delay(1);
                continue;
            },
            else => |reason| return reason,
        };
        rest = rest[written..];
    }
}
