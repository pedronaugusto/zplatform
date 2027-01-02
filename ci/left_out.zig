//! Writes its argument to the terminal as a line: what a check has left out on
//! this host, and why. The build runs it each time, so that no check is smaller
//! than it seems without a word.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const line = try init.arena.allocator().print("{s}\n", .{args[1]});
    try std.Io.File.stderr().writeStreamingAll(init.io, line);
}
