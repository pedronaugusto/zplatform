const std = @import("std");
const builtin = @import("builtin");
const allocation = @import("testing/allocation.zig");
const asyncio = @import("asyncio.zig");
const c = @import("c.zig");
const err = @import("error.zig");
const headless = @import("testing/headless.zig");
const ownership = @import("ownership.zig");
const timer = @import("timer.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualSlices = std.testing.expectEqualSlices;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

const Queue = asyncio.Queue;
const Outcome = asyncio.Outcome;

/// How long a test waits for an outcome before it fails: far past any disk.
const patience_ms = 20_000;

/// The next outcome of `queue`. A null from `waitResult` is no outcome, so
/// it waits again, until the test's patience ends.
fn next(queue: *Queue) !Outcome {
    const start = c.timer.SDL_GetTicks();
    while (c.timer.SDL_GetTicks() - start < patience_ms) {
        if (try queue.waitResult(.fromRaw(100))) |outcome| return outcome;
    }
    return error.NoOutcome;
}

/// A file in a directory of the test's own.
const Place = struct {
    tmp: std.testing.TmpDir,
    buffer: [128]u8 = undefined,

    fn init() Place {
        return .{ .tmp = std.testing.tmpDir(.{}) };
    }

    fn path(self: *Place, name: []const u8) ![:0]const u8 {
        return std.mem.printSentinel(&self.buffer, ".zig-cache/tmp/{s}/{s}", .{ self.tmp.sub_path, name }, 0);
    }

    fn deinit(self: *Place) void {
        self.tmp.cleanup();
    }
};

/// Writes `bytes` to the file at `path` with SDL's synchronous call.
fn save(path: [:0]const u8, bytes: []const u8) !void {
    if (!c.iostream.SDL_SaveFile(path.ptr, bytes.ptr, bytes.len)) return error.SdlFailed;
}

/// Passes when the file at `path` holds exactly `expected`.
fn expectFile(expected: []const u8, path: [:0]const u8) !void {
    var size: usize = 0;
    const data = c.iostream.SDL_LoadFile(path.ptr, &size) orelse return error.SdlFailed;
    defer c.stdinc.SDL_free(data);
    try expectEqualSlices(u8, expected, ownership.bytes(data, size));
}

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    try expect(std.mem.find(u8, err.lastError(), needle) != null);
}

test "a file is written, read back and closed, and each outcome says which" {
    try headless.setUp();
    var place: Place = .init();
    defer place.deinit();
    const queue = try Queue.create();
    defer queue.destroy();
    var file = try queue.open(try place.path("file"), .create);

    const Tag = struct { value: u8 };
    var written: Tag = .{ .value = 1 };
    var read: Tag = .{ .value = 2 };
    var closed: Tag = .{ .value = 3 };

    const text = "zplatform, asynchronously";
    try file.write(text, 0, &written);
    {
        const outcome = try next(queue);
        try expectEqual(asyncio.Result.complete, outcome.result);
        try expectEqual(&written, outcome.context(*Tag).?);
        const write = outcome.task.write;
        try expectEqual(file.handle, @as(?*c.asyncio.SDL_AsyncIO, write.handle));
        try expectEqualStrings(text, write.data);
        try expectEqual(@as(u64, 0), write.offset);
        try expectEqual(text.len, write.transferred);
    }
    // Nothing is under way, so the size may be asked.
    try expectEqual(@as(u64, text.len), try file.getSize());

    var buffer: [12]u8 = undefined;
    try file.read(&buffer, 11, &read);
    {
        const outcome = try next(queue);
        try expectEqual(asyncio.Result.complete, outcome.result);
        try expectEqual(@as(u8, 2), outcome.context(*Tag).?.value);
        const got = outcome.task.read;
        try expectEqualStrings(text[11..][0..12], got.data());
        try expectEqual(@as([*]u8, &buffer), got.buffer.ptr);
        try expectEqual(@as(u64, 11), got.offset);
        try expectEqual(buffer.len, got.transferred);
    }

    try file.close(true, &closed);
    const outcome = try next(queue);
    try expectEqual(asyncio.Result.complete, outcome.result);
    try expectEqual(@as(u8, 3), outcome.context(*Tag).?.value);
    try expect(outcome.task == .close);
    try expectFile(text, try place.path("file"));
}

test "a read past the end of a file is complete, with what there was" {
    try headless.setUp();
    var place: Place = .init();
    defer place.deinit();
    const path = try place.path("short");
    try save(path, "0123456789");
    const queue = try Queue.create();
    defer queue.destroy();
    var file = try queue.open(path, .read);

    var buffer: [64]u8 = @splat('.');
    try file.read(&buffer, 4, null);
    const crossing = try next(queue);
    try expectEqual(asyncio.Result.complete, crossing.result);
    try expectEqual(@as(?*anyopaque, null), crossing.userdata);
    try expectEqual(@as(?*u8, null), crossing.context(*u8));
    try expectEqualStrings("456789", crossing.task.read.data());
    try expectEqual(@as(u8, '.'), buffer[6]);
    // Windows cuts the request at the file's end; the others report it whole.
    const asked: usize = if (builtin.target.os.tag == .windows) 6 else buffer.len;
    try expectEqual(asked, crossing.task.read.buffer.len);

    try file.read(&buffer, 100, null);
    const beyond = try next(queue);
    try expectEqual(asyncio.Result.complete, beyond.result);
    try expectEqual(@as(usize, 0), beyond.task.read.data().len);

    try file.close(false, null);
    try expect((try next(queue)).task == .close);
}

test "many writes at once each give one outcome, and the close comes last" {
    try headless.setUp();
    var place: Place = .init();
    defer place.deinit();
    const queue = try Queue.create();
    defer queue.destroy();
    const path = try place.path("many");
    var file = try queue.open(path, .write);

    const Block = struct { bytes: [1000]u8, outcomes: u32 = 0 };
    var blocks: [16]Block = undefined;
    var expected: [16 * 1000]u8 = undefined;
    for (&blocks, 0..) |*block, i| {
        const letter: u8 = @intCast('a' + i);
        block.* = .{ .bytes = @splat(letter) };
        @memset(expected[i * 1000 ..][0..1000], letter);
    }
    for (&blocks, 0..) |*block, i| try file.write(&block.bytes, i * 1000, block);
    // Closed at once: SDL runs it after the writes.
    try file.close(false, null);

    for (0..blocks.len) |_| {
        const outcome = try next(queue);
        try expectEqual(asyncio.Result.complete, outcome.result);
        const block = outcome.context(*Block).?;
        try expectEqual(@as([*]const u8, &block.bytes), outcome.task.write.data.ptr);
        block.outcomes += 1;
    }
    for (&blocks) |*block| try expectEqual(@as(u32, 1), block.outcomes);
    const last = try next(queue);
    try expect(last.task == .close);
    try expectEqual(asyncio.Result.complete, last.result);
    try expectFile(&expected, path);
}

test "a closed file is marked, and the close waits for its other outcomes" {
    try headless.setUp();
    var place: Place = .init();
    defer place.deinit();
    const queue = try Queue.create();
    defer queue.destroy();
    var file = try queue.open(try place.path("closing"), .create);
    const handle = file.handle.?;
    try file.write("x", 0, null);
    try file.close(false, null);
    // A later call on the File stops the program: buffer_death.zig has it.
    try expectEqual(@as(?*c.asyncio.SDL_AsyncIO, null), file.handle);
    // SDL's own answer, while the write not collected holds the file.
    var buffer: [1]u8 = undefined;
    try expect(!c.asyncio.SDL_ReadAsyncIO(handle, &buffer, 0, buffer.len, queue.toRaw(), null));
    try expectMessage("closing");
    const written = try next(queue);
    try expectEqual(handle, written.task.write.handle);
    try expect((try next(queue)).task == .close);
}

test "a loaded file is the caller's, ended by a 0" {
    try headless.setUp();
    var place: Place = .init();
    defer place.deinit();
    const path = try place.path("load");
    const text = "a whole file";
    try save(path, text);
    const queue = try Queue.create();
    defer queue.destroy();

    var tag: u32 = 7;
    try queue.loadFile(path, &tag);
    {
        const outcome = try next(queue);
        const loaded = outcome.task.load;
        defer loaded.data.deinit();
        try expectEqual(asyncio.Result.complete, outcome.result);
        try expectEqual(&tag, outcome.context(*u32).?);
        try expectEqualStrings(text, loaded.data.items);
        try expectEqual(@as(u8, 0), loaded.data.items[text.len]);
        try expectEqual(@as(u64, text.len), loaded.size);
    }

    // SDL's own close of the file ends the next wait with null, long before
    // its timeout: null is not "nothing left".
    const start = c.timer.SDL_GetTicks();
    try expectEqual(@as(?Outcome, null), try queue.waitResult(.fromRaw(patience_ms)));
    try expect(c.timer.SDL_GetTicks() - start < patience_ms);
}

test "an empty file loads as an empty slice" {
    try headless.setUp();
    var place: Place = .init();
    defer place.deinit();
    const path = try place.path("empty");
    try save(path, "");
    const queue = try Queue.create();
    defer queue.destroy();
    try queue.loadFile(path, null);
    const outcome = try next(queue);
    const loaded = outcome.task.load;
    defer loaded.data.deinit();
    try expectEqual(asyncio.Result.complete, outcome.result);
    try expectEqualStrings("", loaded.data.items);
    try expectEqual(@as(u64, 0), loaded.size);
}

test "a file that is not there fails before a task starts" {
    try headless.setUp();
    const queue = try Queue.create();
    defer queue.destroy();
    const missing = ".zig-cache/tmp/zplatform-no-such-file";
    try expectError(error.SdlFailed, queue.open(missing, .read));
    try expectMessage("zplatform-no-such-file");
    try expectError(error.SdlFailed, queue.open(missing, .update));
    try expectError(error.SdlFailed, queue.loadFile(missing, null));
    try expectMessage("zplatform-no-such-file");
    try expectEqual(@as(?Outcome, null), queue.getResult());
}

test "a read SDL cannot do is a failure in its outcome" {
    try headless.setUp();
    var place: Place = .init();
    defer place.deinit();
    const queue = try Queue.create();
    defer queue.destroy();
    var file = try queue.open(try place.path("write-only"), .write);
    try file.write("0123456789", 0, null);
    try expect((try next(queue)).task == .write);
    var buffer: [4]u8 = undefined;
    try file.read(&buffer, 0, null);
    const outcome = try next(queue);
    try expectEqual(asyncio.Result.failure, outcome.result);
    try expectEqual(@as(usize, 0), outcome.task.read.data().len);
    try file.close(false, null);
}

test "destroying a queue does its tasks first" {
    try headless.setUp();
    var place: Place = .init();
    defer place.deinit();
    const path = try place.path("destroyed");
    const bytes: [4096]u8 = @splat('q');
    {
        const queue = try Queue.create();
        defer queue.destroy();
        var file = try queue.open(path, .write);
        try file.write(&bytes, 0, null);
        try file.write(&bytes, bytes.len, null);
        try file.close(false, null);
        // No outcome is collected: destroy drops them, a load's too.
        try save(try place.path("dropped"), "dropped");
        try queue.loadFile(try place.path("dropped"), null);
    }
    const twice = bytes ++ bytes;
    try expectFile(&twice, try place.path("destroyed"));
}

const Waiter = struct {
    queue: *Queue,
    woken: std.atomic.Value(bool) = .init(false),
    result: std.atomic.Value(u8) = .init(0),

    fn run(self: *Waiter) void {
        const outcome = self.queue.waitResult(.fromRaw(patience_ms)) catch {
            self.woken.store(true, .release);
            return;
        };
        self.result.store(if (outcome == null) 1 else 2, .monotonic);
        self.woken.store(true, .release);
    }
};

test "a signal wakes a waiting thread with no outcome" {
    try headless.setUp();
    const queue = try Queue.create();
    defer queue.destroy();
    var waiter: Waiter = .{ .queue = queue };
    const start = c.timer.SDL_GetTicks();
    const thread = try std.Thread.spawn(.{}, Waiter.run, .{&waiter});
    // A signal before the thread waits is lost, so signal until it has gone.
    while (!waiter.woken.load(.acquire)) {
        queue.signal();
        timer.delay(.fromMilliseconds(1));
    }
    thread.join();
    try expectEqual(@as(u8, 1), waiter.result.load(.monotonic));
    try expect(c.timer.SDL_GetTicks() - start < patience_ms);
}

test "a wait ends at its timeout, and refuses one SDL cannot hold" {
    try headless.setUp();
    const queue = try Queue.create();
    defer queue.destroy();
    try expectEqual(@as(?Outcome, null), try queue.waitResult(.fromRaw(0)));
    const start = c.timer.SDL_GetTicks();
    try expectEqual(@as(?Outcome, null), try queue.waitResult(.fromRaw(100)));
    // Half of it, since a system's timer may fire a little early.
    try expect(c.timer.SDL_GetTicks() - start >= 50);
    try expectError(error.TooLong, queue.waitResult(.fromRaw(std.math.maxInt(u32))));
}

const Poll = struct {
    queue: *Queue,

    pub fn run(self: Poll) !void {
        try expectEqual(@as(?Outcome, null), self.queue.getResult());
    }
};

test "polling a queue with nothing ready allocates nothing" {
    try headless.requireSeam();
    const queue = try Queue.create();
    defer queue.destroy();
    try allocation.expectNone(Poll{ .queue = queue });
}

test "a queue's handle is SDL's pointer" {
    try headless.setUp();
    const queue = try Queue.create();
    defer queue.destroy();
    try expectEqual(queue, Queue.fromRaw(queue.toRaw()));
    try expectEqual(@as(?*Queue, null), Queue.fromRawOptional(null));
}
