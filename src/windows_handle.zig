//! What Windows says of a pipe's handle, for `windows_pipe.zig`, which draws
//! the conclusions. Not part of the API, and called on Windows alone.
//!
//! std has no question for what is in a pipe, nor for how it was opened, so
//! this file, a declared glint seam, asks ntdll.

const std = @import("std");

const windows = std.os.windows;

/// What is in a pipe, and whether more may come.
pub const Contents = struct {
    /// The bytes in it.
    available: usize,
    /// Whether its other end is open.
    connected: bool,
};

/// What the pipe `handle` reads holds, or null when it is no pipe, as a file
/// or a console is not. `handle` must be open.
pub fn contents(handle: *anyopaque) ?Contents {
    var status: windows.IO_STATUS_BLOCK = undefined;
    var pipe: windows.FILE.PIPE.LOCAL_INFORMATION = undefined;
    // safe: Windows writes no more than the size it is given, that of the struct this question fills.
    return switch (windows.ntdll.NtQueryInformationFile(handle, &status, &pipe, @sizeOf(@TypeOf(pipe)), .PipeLocal)) {
        .SUCCESS => .{ .available = pipe.ReadDataAvailable, .connected = pipe.NamedPipeState == .CONNECTED },
        // The server end hung up, and took what was in the pipe with it.
        .PIPE_DISCONNECTED => .{ .available = 0, .connected = false },
        else => null,
    };
}

/// Whether a read of the pipe `handle` waits for bytes when it is empty, or
/// null when Windows does not say. `handle` must be open.
pub fn blocks(handle: *anyopaque) ?bool {
    var status: windows.IO_STATUS_BLOCK = undefined;
    var mode: windows.FILE.PIPE.INFORMATION = undefined;
    // safe: Windows writes no more than the size it is given, that of the struct this question fills.
    return switch (windows.ntdll.NtQueryInformationFile(handle, &status, &mode, @sizeOf(@TypeOf(mode)), .Pipe)) {
        .SUCCESS => mode.CompletionMode.OPERATION == .QUEUE,
        else => null,
    };
}
