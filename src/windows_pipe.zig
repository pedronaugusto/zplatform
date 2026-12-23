//! Reading a Windows pipe through SDL without losing what SDL read ahead,
//! for `iostream` and `process`.
//!
//! SDL reads a Windows handle 1,024 bytes at a time for a smaller request, and
//! keeps the rest for the next one. When that one asks for more than is kept,
//! SDL copies what it kept and reads the handle for the remainder. A pipe with
//! nothing in it, or whose other end is closed, fails that read, and SDL then
//! returns 0 and the bytes it copied are gone (UPSTREAM.md). A request of one
//! byte is either kept bytes or a new read, never both, so it loses nothing.

const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const memory = @import("memory.zig");
const ownership = @import("ownership.zig");
const properties = @import("properties.zig");

const Raw = c.iostream.SDL_IOStream;

/// `SDL_ReadIO` into `buffer`, which is not empty, and the count it returns.
/// A Windows pipe with nothing in it gives what SDL keeps of it first; the
/// read after that says why there is no more. A pipe opened to block gives
/// that one byte a call, since the one after it might wait.
pub fn read(stream: *Raw, buffer: []u8) usize {
    if (buffer.len == 1) return whole(stream, buffer);
    const pipe = query(stream) orelse return whole(stream, buffer);
    if (pipe.available > 0) return whole(stream, buffer);
    const part = if (pipe.waits) buffer[0..1] else buffer;
    for (part, 0..) |*byte, count| {
        if (c.iostream.SDL_ReadIO(stream, byte, 1) == 0) return count;
    }
    return part.len;
}

fn whole(stream: *Raw, buffer: []u8) usize {
    return c.iostream.SDL_ReadIO(stream, buffer.ptr, buffer.len);
}

/// Whether `stream` reads a Windows pipe. False on every other system.
pub fn is(stream: *Raw) bool {
    return query(stream) != null;
}

/// What `SDL_LoadFile_IO` returns for the pipe `stream`, the bytes to its end
/// or to a failed read, which the stream's status tells apart, with what SDL
/// kept of an earlier read in front. Null without memory for them.
pub fn load(stream: *Raw) ?ownership.Owned([:0]u8) {
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(memory.allocator);
    while (true) {
        bytes.ensureUnusedCapacity(memory.allocator, 1024) catch return null;
        const got = read(stream, bytes.unusedCapacitySlice());
        bytes.items.len += got;
        if (got > 0) continue;
        if (c.iostream.SDL_GetIOStatus(stream) != c.iostream.SDL_IO_STATUS_NOT_READY) break;
        c.timer.SDL_Delay(1);
    }
    return .adopt(bytes.toOwnedSliceSentinel(memory.allocator, 0) catch return null);
}

/// What Windows says of a pipe.
const Pipe = struct {
    /// The bytes in it, not counting those SDL keeps.
    available: usize,
    /// Whether a read of the handle now would wait for bytes: it is empty,
    /// its other end is open, and it was opened to block. SDL makes a
    /// process's pipes not to; one opened by its path does.
    waits: bool,
};

/// The Windows pipe `stream` reads, or null when it reads no such pipe.
fn query(stream: *Raw) ?Pipe {
    if (builtin.target.os.tag != .windows) return null;
    const windows = std.os.windows;
    const id = c.iostream.SDL_GetIOProperties(stream);
    if (id == 0) return null;
    const group: properties.Properties = @fromBackingInt(id);
    // Set below, so that a file is asked once and its small reads stay calls to
    // SDL alone.
    const other = "zplatform.iostream.no_pipe";
    if (group.getBoolean(other, false)) return null;
    const handle = group.get(.SDL_PROP_IOSTREAM_WINDOWS_HANDLE_POINTER, null) orelse return null;
    var status: windows.IO_STATUS_BLOCK = undefined;
    var pipe: windows.FILE.PIPE.LOCAL_INFORMATION = undefined;
    return switch (windows.ntdll.NtQueryInformationFile(handle, &status, &pipe, @sizeOf(@TypeOf(pipe)), .PipeLocal)) {
        .SUCCESS => .{
            .available = pipe.ReadDataAvailable,
            .waits = pipe.ReadDataAvailable == 0 and pipe.NamedPipeState == .CONNECTED and blocks(handle),
        },
        // The server end hung up, and took what was in the pipe with it.
        .PIPE_DISCONNECTED => .{ .available = 0, .waits = false },
        // A file or a console.
        else => {
            // glint-ignore: Z026 -- without memory for the note, the next read asks Windows again
            group.setBoolean(other, true) catch {};
            return null;
        },
    };
}

/// Whether a read of the pipe `handle` waits for bytes. True when Windows
/// does not say, which costs only the size of a part.
fn blocks(handle: std.os.windows.HANDLE) bool {
    const windows = std.os.windows;
    var status: windows.IO_STATUS_BLOCK = undefined;
    var mode: windows.FILE.PIPE.INFORMATION = undefined;
    return switch (windows.ntdll.NtQueryInformationFile(handle, &status, &mode, @sizeOf(@TypeOf(mode)), .Pipe)) {
        .SUCCESS => mode.CompletionMode.OPERATION == .QUEUE,
        else => true,
    };
}
