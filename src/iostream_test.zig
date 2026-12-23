const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const callback = @import("callback.zig");
const err = @import("error.zig");
const iostream = @import("iostream.zig");
const ownership = @import("ownership.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");

const IoStream = iostream.IoStream;
const Mode = iostream.Mode;
const Status = iostream.Status;
const Whence = iostream.Whence;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualSlices = std.testing.expectEqualSlices;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    try expect(std.mem.find(u8, err.lastError(), needle) != null);
}

/// The path of `name` in the test's directory `tmp`, for SDL.
fn pathIn(buffer: []u8, tmp: *const std.testing.TmpDir, comptime name: []const u8) ![:0]const u8 {
    return std.mem.printSentinel(buffer, ".zig-cache/tmp/{s}/" ++ name, .{tmp.sub_path}, 0);
}

/// What a `Source` does next.
const Step = union(enum) {
    /// Hands out these bytes, at most two at a time.
    give: []const u8,
    /// Says it is not ready, once.
    wait,
    /// Fails, once.
    fail,
    /// Fails, and never gets past it.
    broken,
};

/// The calls after which a scripted stream gives up its script, so that a
/// broken check ends in a failed test and not in a loop.
const patience = 1000;

/// A stream that only reads, following a script and then ending. It has no
/// size and cannot seek.
const Source = struct {
    steps: []const Step,
    index: usize = 0,
    given: usize = 0,
    calls: u32 = 0,
    closes: u32 = 0,
    close_result: bool = true,

    pub fn read(self: *Source, buffer: []u8) iostream.ReadResult {
        self.calls += 1;
        if (self.index == self.steps.len or self.calls > patience) return .end;
        switch (self.steps[self.index]) {
            .give => |text| {
                const count = @min(buffer.len, text.len - self.given, 2);
                @memcpy(buffer[0..count], text[self.given..][0..count]);
                self.given += count;
                if (self.given == text.len) {
                    self.given = 0;
                    self.index += 1;
                }
                return .{ .bytes = count };
            },
            .wait => {
                self.index += 1;
                return .not_ready;
            },
            .fail => {
                self.index += 1;
                err.setError("scripted read failure", .{});
                return .failed;
            },
            .broken => {
                err.setError("scripted read failure", .{});
                return .failed;
            },
        }
    }

    pub fn close(self: *Source) bool {
        self.closes += 1;
        if (!self.close_result) err.setError("scripted close failure", .{});
        return self.close_result;
    }
};

/// A stream that only writes: it takes three bytes, then twice says it is
/// not ready, and so on. SDL sees a short write, then one of nothing.
const Sink = struct {
    buffer: [64]u8 = undefined,
    len: usize = 0,
    waits: u32 = 0,
    /// Fail each write once this many bytes are held.
    limit: usize = 64,
    calls: u32 = 0,
    flushed: Status = .ready,
    closes: u32 = 0,
    close_result: bool = true,

    pub fn write(self: *Sink, bytes: []const u8) iostream.WriteResult {
        self.calls += 1;
        if (self.calls > patience) return .{ .bytes = bytes.len };
        if (self.waits > 0) {
            self.waits -= 1;
            return .not_ready;
        }
        if (self.len >= self.limit) {
            err.setError("scripted write failure", .{});
            return .failed;
        }
        const count = @min(bytes.len, 3, self.limit - self.len);
        @memcpy(self.buffer[self.len..][0..count], bytes[0..count]);
        self.len += count;
        self.waits = 2;
        return .{ .bytes = count };
    }

    pub fn flush(self: *Sink) Status {
        return self.flushed;
    }

    pub fn close(self: *Sink) bool {
        self.closes += 1;
        if (!self.close_result) err.setError("scripted close failure", .{});
        return self.close_result;
    }

    fn held(self: *const Sink) []const u8 {
        return self.buffer[0..self.len];
    }
};

/// A stream with every method, over eight bytes.
const Whole = struct {
    bytes: [8]u8 = "01234567".*,
    at: usize = 0,
    flushes: u32 = 0,
    size_known: bool = true,

    pub fn read(self: *Whole, buffer: []u8) iostream.ReadResult {
        const rest = self.bytes[self.at..];
        if (rest.len == 0) return .end;
        const count = @min(rest.len, buffer.len);
        @memcpy(buffer[0..count], rest[0..count]);
        self.at += count;
        return .{ .bytes = count };
    }

    pub fn write(self: *Whole, bytes: []const u8) iostream.WriteResult {
        const rest = self.bytes[self.at..];
        if (rest.len == 0) return .failed;
        const count = @min(rest.len, bytes.len);
        @memcpy(rest[0..count], bytes[0..count]);
        self.at += count;
        return .{ .bytes = count };
    }

    pub fn seek(self: *Whole, offset: i64, whence: Whence) ?u64 {
        const from: i64 = switch (whence) {
            .set => 0,
            .cur => @intCast(self.at),
            .end => self.bytes.len,
        };
        const to = from + offset;
        if (to < 0 or to > self.bytes.len) return null;
        self.at = @intCast(to);
        return self.at;
    }

    pub fn size(self: *Whole) ?u64 {
        return if (self.size_known) self.bytes.len else null;
    }

    pub fn flush(self: *Whole) Status {
        self.flushes += 1;
        return .ready;
    }
};

//=============================================================================
// Mirrors
//=============================================================================

test "the statuses and seek origins are SDL's values, and each mode is SDL's string" {
    try headless.setUp();
    try expectEqual(c.iostream.SDL_IO_STATUS_NOT_READY, @backingInt(Status.not_ready));
    try expectEqual(c.iostream.SDL_IO_STATUS_WRITEONLY, @backingInt(Status.writeonly));
    try expectEqual(c.iostream.SDL_IO_SEEK_END, @backingInt(Whence.end));
    const strings = [_][]const u8{ "rb", "wb", "wbx", "ab", "r+b", "w+b", "w+bx", "a+b" };
    for (std.enums.values(Mode), strings) |mode, string| try expectEqualStrings(string, mode.string());

    const stream = try IoStream.fromConstMem("x");
    defer stream.close() catch {};
    try expectEqual(stream, IoStream.fromRaw(stream.toRaw()));
    try expectEqual(@as(?*IoStream, null), IoStream.fromRawOptional(null));
}

//=============================================================================
// Memory
//=============================================================================

test "a read is empty only at the end, and the status says why a part was short" {
    try headless.setUp();
    const stream = try IoStream.fromConstMem("hello");
    defer stream.close() catch {};
    try expectEqual(@as(u64, 5), try stream.getSize());
    try expectEqual(Status.ready, stream.getStatus());

    var buffer: [3]u8 = undefined;
    try expectEqualStrings("hel", try stream.read(&buffer));
    try expectEqual(Status.ready, stream.getStatus());
    try expectEqualStrings("lo", try stream.read(&buffer));
    try expectEqual(Status.eof, stream.getStatus());
    try expectEqual(@as(usize, 0), (try stream.read(&buffer)).len);
    try expectEqual(Status.eof, stream.getStatus());

    // A read of nothing is no end, and leaves the status alone.
    try expectEqual(@as(u64, 1), try stream.seek(1, .set));
    try expectEqual(@as(usize, 0), (try stream.read(buffer[0..0])).len);
    try expectEqual(Status.eof, stream.getStatus());
    try expectEqualStrings("ell", try stream.read(&buffer));

    try expectEqual(@as(u64, 4), try stream.tell());
    try expectEqual(@as(u64, 2), try stream.seek(-2, .cur));
    try expectEqual(@as(u64, 4), try stream.seek(-1, .end));
    // Memory stops a seek at its ends.
    try expectEqual(@as(u64, 5), try stream.seek(100, .set));
    try expectEqual(@as(u64, 0), try stream.seek(-100, .cur));
}

test "memory is written in place, a write past its end stops there, and constant memory refuses each write" {
    try headless.setUp();
    var bytes = "....".*;
    const stream = try IoStream.fromMem(&bytes);
    try expectEqual(@as(usize, 2), try stream.write("ab"));
    try expectEqualStrings("ab..", &bytes);
    try expectEqual(@as(usize, 0), try stream.write(""));
    try expectEqual(@as(usize, 2), try stream.write("cdef"));
    try expectEqualStrings("abcd", &bytes);
    try expectError(error.SdlFailed, stream.write("ef"));
    try expectMessage("full");
    try expectEqual(Status.@"error", stream.getStatus());
    try expectError(error.SdlFailed, stream.writeInt(u16, 1, .little));
    try stream.close();

    const constant = try IoStream.fromConstMem("abcd");
    defer constant.close() catch {};
    try expectError(error.SdlFailed, constant.write("x"));
    try expectEqual(Status.readonly, constant.getStatus());
    // A stale refusal does not spoil a load.
    const data = try iostream.loadFileIo(constant);
    defer data.deinit();
    try expectEqualStrings("abcd", data.items);

    const empty = try IoStream.fromMem(&.{});
    defer empty.close() catch {};
    try expectEqual(@as(u64, 0), try empty.getSize());
    try expectError(error.EndOfStream, empty.readInt(u8, .little));
}

/// The address SDL last gave `freeMemory`.
var freed: ?*anyopaque = null;

fn freeMemory(address: ?*anyopaque) callconv(.c) void {
    freed = address;
}

test "SDL frees the caller's memory only through the free function set for it" {
    try headless.setUp();
    var bytes = "abcd".*;
    freed = null;
    const kept = try IoStream.fromMem(&bytes);
    try kept.close();
    try expectEqual(@as(?*anyopaque, null), freed);

    const stream = try IoStream.fromMem(&bytes);
    const props = try stream.getProperties();
    try expectEqual(@as(i64, 4), props.get(.SDL_PROP_IOSTREAM_MEMORY_SIZE_NUMBER, 0));
    try expectEqual(@as(?*anyopaque, &bytes), props.get(.SDL_PROP_IOSTREAM_MEMORY_POINTER, null));
    // safe: SDL keeps a function's address as void *, and calls it with SDL_free_func's type.
    const address: *const anyopaque = @ptrCast(&freeMemory);
    try props.set(.SDL_PROP_IOSTREAM_MEMORY_FREE_FUNC_POINTER, @constCast(address));
    try stream.close();
    try expectEqual(@as(?*anyopaque, &bytes), freed);
}

test "a dynamic stream grows, reads back, and hands its memory over as it closes" {
    try headless.setUp();
    const mem = try IoStream.fromDynamicMem();
    try expectEqual(@as(usize, 0), (try mem.getMemory()).len);
    // Past several of SDL's 1,024-byte chunks, in pieces that straddle them.
    var expected: [5000]u8 = undefined;
    for (&expected, 0..) |*byte, i| byte.* = @truncate(i *% 31);
    var at: usize = 0;
    while (at < expected.len) : (at += 700) {
        const piece = expected[at..@min(at + 700, expected.len)];
        try expectEqual(piece.len, try mem.stream.write(piece));
    }
    try expectEqualSlices(u8, &expected, try mem.getMemory());

    // The position does not matter to what it holds.
    _ = try mem.stream.seek(10, .set);
    try expectEqual(expected[10], try mem.stream.readInt(u8, .little));
    const taken = try mem.take();
    defer taken.deinit();
    try expectEqualSlices(u8, &expected, taken.items);
    // It is the caller's: writable, and no stream's.
    taken.items[0] = 0xff;

    const empty = try IoStream.fromDynamicMem();
    const nothing = try empty.take();
    defer nothing.deinit();
    try expectEqual(@as(usize, 0), nothing.items.len);
}

test "a dynamic stream whose memory left its properties fails, and is closed all the same" {
    try headless.setUp();
    const mem = try IoStream.fromDynamicMem();
    _ = try mem.stream.write("abc");
    const held = try mem.getMemory();
    const props = try mem.stream.getProperties();
    try props.clear(c.iostream.SDL_PROP_IOSTREAM_DYNAMIC_MEMORY_POINTER);
    try expectError(error.SdlFailed, mem.getMemory());
    try expectMessage("gone from its properties");
    try expectError(error.SdlFailed, mem.take());
    // Nothing frees it now but the test.
    c.stdinc.SDL_free(@constCast(held.ptr));
}

test "every memory stream gives back what SDL allocated for it" {
    try headless.requireSeam();
    const Cycle = struct {
        fn run() !void {
            const mem = try IoStream.fromDynamicMem();
            _ = try mem.stream.write("abc");
            const taken = try mem.take();
            taken.deinit();
            const empty = try IoStream.fromDynamicMem();
            (try empty.take()).deinit();
            const dropped = try IoStream.fromDynamicMem();
            _ = try dropped.stream.write("abc");
            try dropped.close();
            const constant = try IoStream.fromConstMem("abc");
            const data = try iostream.loadFileIo(constant);
            data.deinit();
            try constant.close();
            var source: Source = .{ .steps = &.{ .{ .give = "abc" }, .broken } };
            const broken = try IoStream.open(&source);
            try expectError(error.SdlFailed, iostream.loadFileIo(broken));
            try broken.close();
        }
    };
    // The first run sets up SDL's lazy state (its table of properties).
    try Cycle.run();
    const before = headless.counts().live;
    try Cycle.run();
    try expectEqual(before, headless.counts().live);
}

//=============================================================================
// Integers
//=============================================================================

/// A value of type `T` with each byte different and the sign bit set.
fn pattern(comptime T: type) T {
    const bits: @Int(.unsigned, @bitSizeOf(T)) = @truncate(@as(u64, 0xF1E2_D3C4_B5A6_9788));
    return @bitCast(bits);
}

test "integers of every size are stored in the order asked for" {
    try headless.setUp();
    var bytes: [64]u8 = @splat(0);
    const stream = try IoStream.fromMem(&bytes);
    defer stream.close() catch {};
    var expected: [64]u8 = @splat(0);
    var at: usize = 0;
    inline for (.{ u8, i8, u16, i16, u32, i32, u64, i64 }) |T| {
        inline for (.{ std.lang.Endian.little, std.lang.Endian.big }) |endian| {
            try stream.writeInt(T, pattern(T), endian);
            std.mem.writeInt(T, expected[at..][0..@sizeOf(T)], pattern(T), endian);
            at += @sizeOf(T);
        }
    }
    try expectEqual(@as(usize, 60), at);
    try expectEqualSlices(u8, &expected, &bytes);

    _ = try stream.seek(0, .set);
    inline for (.{ u8, i8, u16, i16, u32, i32, u64, i64 }) |T| {
        inline for (.{ std.lang.Endian.little, std.lang.Endian.big }) |endian| {
            try expectEqual(pattern(T), try stream.readInt(T, endian));
        }
    }
    // Four bytes are left: a 64-bit value ends the stream and loses them.
    try expectError(error.EndOfStream, stream.readInt(u64, .little));
    try expectEqual(@as(u64, 64), try stream.tell());
}

test "an integer cut short says whether the stream ended, waits or failed" {
    try headless.setUp();
    var source: Source = .{ .steps = &.{
        .{ .give = "\x09\x09" }, .wait, .{ .give = "\x01\x02\x03\x04" }, .fail, .{ .give = "\x05" },
    } };
    const stream = try IoStream.open(&source);
    defer stream.close() catch {};
    // Two bytes came and are lost, as the doc says.
    try expectError(error.NotReady, stream.readInt(u32, .little));
    try expectEqual(@as(u32, 0x04030201), try stream.readInt(u32, .little));
    try expectError(error.SdlFailed, stream.readInt(u32, .little));
    try expectEqualStrings("scripted read failure", err.lastError());
    try expectError(error.EndOfStream, stream.readInt(u32, .little));

    var sink: Sink = .{};
    const output = try IoStream.open(&sink);
    defer output.close() catch {};
    // Three bytes went before the wait, as the doc says.
    try expectError(error.NotReady, output.writeInt(u32, 0x04030201, .little));
    try expectEqualStrings("\x01\x02\x03", sink.held());
}

//=============================================================================
// Streams the app implements
//=============================================================================

test "an app's stream fills each read, and each reason to stop is its own" {
    try headless.setUp();
    const live = callback.live();
    var source: Source = .{ .steps = &.{ .{ .give = "abcdefg" }, .wait, .wait, .fail, .{ .give = "h" } } };
    const stream = try IoStream.open(&source);
    if (live) |count| try expectEqual(count + 1, callback.live().?);

    var buffer: [4]u8 = undefined;
    // Two bytes a call, and SDL still sees the buffer full.
    try expectEqualStrings("abcd", try stream.read(&buffer));
    try expectEqual(Status.ready, stream.getStatus());
    try expectEqualStrings("efg", try stream.read(&buffer));
    try expectEqual(Status.not_ready, stream.getStatus());
    try expectError(error.NotReady, stream.read(&buffer));
    try expectError(error.SdlFailed, stream.read(&buffer));
    try expectEqualStrings("scripted read failure", err.lastError());
    try expectEqualStrings("h", try stream.read(&buffer));
    try expectEqual(@as(usize, 0), (try stream.read(&buffer)).len);

    // It has no write, seek or size.
    try expectError(error.SdlFailed, stream.write("x"));
    try expectEqual(Status.readonly, stream.getStatus());
    try expectError(error.SdlFailed, stream.tell());
    try expectError(error.SdlFailed, stream.getSize());
    // A stream with no flush has nothing to write out.
    try stream.flush();

    try expectEqual(@as(u32, 0), source.closes);
    try stream.close();
    try expectEqual(@as(u32, 1), source.closes);
    try expectEqual(live, callback.live());
}

test "an app's stream seeks, sizes, writes and flushes through its methods" {
    try headless.setUp();
    var whole: Whole = .{};
    const stream = try IoStream.open(&whole);
    try expectEqual(@as(u64, 8), try stream.getSize());
    try expectEqual(@as(u64, 6), try stream.seek(-2, .end));
    var buffer: [8]u8 = undefined;
    try expectEqualStrings("67", try stream.read(&buffer));
    try expectError(error.SdlFailed, stream.seek(-1, .set));
    try expectEqual(@as(u64, 8), try stream.tell());
    try expectEqual(@as(u64, 1), try stream.seek(1, .set));
    try expectEqual(@as(usize, 2), try stream.write("AB"));
    try expectEqualStrings("0AB34567", &whole.bytes);
    try stream.flush();
    try expectEqual(@as(u32, 1), whole.flushes);
    whole.size_known = false;
    try expectError(error.SdlFailed, stream.getSize());
    // An origin SDL does not name is refused before the context sees it.
    try expectEqual(@as(i64, -1), c.iostream.SDL_SeekIO(stream.toRaw(), 0, 77));
    try expectMessage("whence");
    // It has no close of its own.
    try stream.close();
}

test "a stream that only writes refuses reads, and a flush carries its status" {
    try headless.setUp();
    var sink: Sink = .{};
    const stream = try IoStream.open(&sink);
    var buffer: [4]u8 = undefined;
    try expectError(error.SdlFailed, stream.read(&buffer));
    try expectEqual(Status.writeonly, stream.getStatus());
    try expectError(error.SdlFailed, iostream.loadFileIo(stream));

    try expectEqual(@as(usize, 3), try stream.write("abcd"));
    try expectEqual(Status.not_ready, stream.getStatus());
    try stream.flush();
    sink.flushed = .not_ready;
    try expectError(error.NotReady, stream.flush());
    sink.flushed = .@"error";
    try expectError(error.SdlFailed, stream.flush());
    try stream.close();
}

test "a stream is gone when its close fails" {
    try headless.setUp();
    const live = callback.live();
    var sink: Sink = .{ .close_result = false };
    const stream = try IoStream.open(&sink);
    try expectError(error.SdlFailed, stream.close());
    try expectEqualStrings("scripted close failure", err.lastError());
    try expectEqual(@as(u32, 1), sink.closes);
    try expectEqual(live, callback.live());
}

//=============================================================================
// Text
//=============================================================================

test "print writes text whole or not at all" {
    try headless.setUp();
    const mem = try IoStream.fromDynamicMem();
    defer mem.close() catch {};
    try mem.stream.print("{d}% of {s}\n", .{ 40, "%s" });
    try mem.stream.print("", .{});
    try expectEqualStrings("40% of %s\n", try mem.getMemory());

    const longest: [iostream.max_print_len]u8 = @splat('a');
    try mem.stream.print("{s}", .{&longest});
    try expectEqual(10 + longest.len, (try mem.getMemory()).len);
    try expectError(error.TooLong, mem.stream.print("{s}b", .{&longest}));
    try expectEqual(10 + longest.len, (try mem.getMemory()).len);

    // SDL takes a C string: a 0 byte ends it, and is reported.
    try expectError(error.SdlFailed, mem.stream.print("{s}", .{"xy\x00z"}));
    try expectEqualStrings("xy", (try mem.getMemory())[10 + longest.len ..]);

    var sink: Sink = .{};
    const stream = try IoStream.open(&sink);
    defer stream.close() catch {};
    try expectError(error.NotReady, stream.print("abcdef", .{}));
    try expectEqualStrings("abc", sink.held());
}

//=============================================================================
// Std's reader and writer
//=============================================================================

test "std's reader reads a stream, ends with it, and resumes after a wait" {
    try headless.setUp();
    const lines = try IoStream.fromConstMem("one\ntwo\n\nlast");
    defer lines.close() catch {};
    var buffer: [6]u8 = undefined;
    var reader = lines.reader(&buffer);
    for ([_][]const u8{ "one", "two", "", "last" }) |line| {
        try expectEqualStrings(line, (try reader.interface.takeDelimiter('\n')).?);
    }
    try expect((try reader.interface.takeDelimiter('\n')) == null);
    try expect(reader.failure == null);

    // The first wait only ends the read that brought two bytes.
    var source: Source = .{ .steps = &.{ .{ .give = "\x01\x02" }, .wait, .wait, .{ .give = "\x03\x04" }, .broken } };
    const stream = try IoStream.open(&source);
    defer stream.close() catch {};
    var waiting = stream.reader(&buffer);
    try expectError(error.ReadFailed, waiting.interface.takeInt(u32, .little));
    try expectEqual(@as(?iostream.IoError, error.NotReady), waiting.failure);
    // The two bytes that came are still in the buffer.
    try expectEqual(@as(u32, 0x04030201), try waiting.interface.takeInt(u32, .little));
    try expectError(error.ReadFailed, waiting.interface.takeByte());
    try expectEqual(@as(?iostream.IoError, error.SdlFailed), waiting.failure);
}

test "std's writer prints past any limit, and keeps what a stream did not take" {
    try headless.setUp();
    const mem = try IoStream.fromDynamicMem();
    defer mem.close() catch {};
    var buffer: [16]u8 = undefined;
    var writer = mem.stream.writer(&buffer);
    const long: [3000]u8 = @splat('x');
    const dashes: [40]u8 = @splat('-');
    try writer.interface.print("<{s}>{d}\x00", .{ &long, 7 });
    try writer.interface.splatByteAll('-', 40);
    try writer.interface.flush();
    const text = try mem.getMemory();
    try expectEqualStrings("<" ++ &long ++ ">7\x00" ++ &dashes, text);

    var sink: Sink = .{ .limit = 9 };
    const stream = try IoStream.open(&sink);
    defer stream.close() catch {};
    // The sink takes three bytes at a time, and each flush meets a wait.
    var slow = stream.writer(&buffer);
    try slow.interface.writeAll("abcdefghijkl");
    try expectEqual(@as(usize, 0), sink.len);
    var flushes: u32 = 0;
    while (sink.len < sink.limit) : (flushes += 1) {
        if (flushes == 10) return error.TooManyFlushes;
        try expectError(error.WriteFailed, slow.interface.flush());
        try expectEqual(@as(?iostream.IoError, error.NotReady), slow.failure);
    }
    // Every wait over, the sink is full.
    try expectError(error.WriteFailed, slow.interface.flush());
    try expectEqualStrings("abcdefghi", sink.held());
    try expectEqualStrings("jkl", slow.interface.buffered());
    try expectEqual(@as(?iostream.IoError, error.SdlFailed), slow.failure);
}

test "std's padding goes to the stream in runs, not a byte at a time" {
    try headless.setUp();
    const Counter = struct {
        calls: usize = 0,
        dashes: usize = 0,

        pub fn write(self: *@This(), bytes: []const u8) iostream.WriteResult {
            self.calls += 1;
            self.dashes += std.mem.countScalar(u8, bytes, '-');
            return .{ .bytes = bytes.len };
        }
    };
    var counter: Counter = .{};
    const stream = try IoStream.open(&counter);
    defer stream.close() catch {};
    var buffer: [16]u8 = undefined;
    var writer = stream.writer(&buffer);
    try writer.interface.writeAll("ab");
    try writer.interface.splatByteAll('-', 1000);
    try writer.interface.flush();
    try expectEqual(@as(usize, 1000), counter.dashes);
    // The two bytes held, then at most 16 at a time.
    try expect(counter.calls <= 1 + 1000 / 16 + 1);
}

//=============================================================================
// Whole files
//=============================================================================

test "a file is saved, loaded with a 0 after it, and refused when it is not there" {
    try headless.setUp();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buffer: [128]u8 = undefined;
    const path = try pathIn(&path_buffer, &tmp, "saved.bin");
    try expectError(error.SdlFailed, iostream.loadFile(path));

    try iostream.saveFile(path, "first\x00contents");
    const first = try iostream.loadFile(path);
    defer first.deinit();
    try expectEqualStrings("first\x00contents", first.items);
    try expectEqual(@as(u8, 0), first.items[first.items.len]);

    // A save replaces the file, and an empty one is a file too.
    try iostream.saveFile(path, "");
    const empty = try iostream.loadFile(path);
    defer empty.deinit();
    try expectEqual(@as(usize, 0), empty.items.len);

    // From where the stream is, and left open.
    const stream = try IoStream.fromConstMem("0123456789");
    _ = try stream.seek(4, .set);
    const rest = try iostream.loadFileIo(stream);
    defer rest.deinit();
    try expectEqualStrings("456789", rest.items);
    try expectEqual(@as(u64, 10), try stream.tell());
    try stream.close();
}

test "a load that fails midway fails, where SDL's own returns the part" {
    try headless.setUp();
    var source: Source = .{ .steps = &.{ .{ .give = "abc" }, .broken } };
    const stream = try IoStream.open(&source);
    try expectError(error.SdlFailed, iostream.loadFileIo(stream));
    try expectEqualStrings("scripted read failure", err.lastError());
    // Left open, also after a failure.
    try expectEqual(@as(u32, 0), source.closes);
    try stream.close();
    try expectEqual(@as(u32, 1), source.closes);

    // A close that fails is the caller's to see, and what was loaded stays.
    var unclosed: Source = .{ .steps = &.{.{ .give = "abc" }}, .close_result = false };
    const unclosed_stream = try IoStream.open(&unclosed);
    const kept = try iostream.loadFileIo(unclosed_stream);
    defer kept.deinit();
    try expectError(error.SdlFailed, unclosed_stream.close());
    try expectEqualStrings("scripted close failure", err.lastError());
    try expectEqual(@as(u32, 1), unclosed.closes);
    try expectEqualStrings("abc", kept.items);

    // A wait is waited out.
    var slow: Source = .{ .steps = &.{ .wait, .{ .give = "abc" }, .wait, .wait, .{ .give = "def" } } };
    const slow_stream = try IoStream.open(&slow);
    defer slow_stream.close() catch {};
    const data = try iostream.loadFileIo(slow_stream);
    defer data.deinit();
    try expectEqualStrings("abcdef", data.items);

    // The SDL behaviour the wrapper guards against (UPSTREAM.md): when this
    // fails, SDL has changed, and loadFileIo's check may go.
    var raw: Source = .{ .steps = &.{ .{ .give = "abc" }, .broken } };
    var len: usize = 0;
    const part = c.iostream.SDL_LoadFile_IO((try IoStream.open(&raw)).toRaw(), &len, true) orelse return error.SdlFixed;
    defer c.stdinc.SDL_free(part);
    try expectEqual(@as(usize, 3), len);
}

/// A stream made in C that gives what it has in parts of two bytes, as ready
/// after each, and then its end, as a Windows file does.
const Parts = struct {
    left: usize,

    fn open(self: *Parts) !*IoStream {
        var interface = std.mem.zeroes(c.iostream.SDL_IOStreamInterface);
        interface.version = @sizeOf(c.iostream.SDL_IOStreamInterface);
        interface.read = read;
        return IoStream.fromRaw(c.iostream.SDL_OpenIO(&interface, self) orelse return error.SdlFailed);
    }

    fn read(userdata: ?*anyopaque, _: ?*anyopaque, size: usize, status: ?*c.iostream.SDL_IOStatus) callconv(.c) usize {
        // safe: userdata is the *Parts that open() registered.
        const self: *Parts = @ptrCast(@alignCast(userdata.?));
        const count = @min(size, self.left, 2);
        self.left -= count;
        if (count == 0) status.?.* = c.iostream.SDL_IO_STATUS_EOF;
        return count;
    }
};

test "an integer cut short by an end the stream gives late is the end" {
    try headless.setUp();
    var ending: Parts = .{ .left = 2 };
    const stream = try ending.open();
    defer stream.close() catch {};
    try expectError(error.EndOfStream, stream.readInt(u32, .little));

    // More follows, so the value had only begun to come.
    var coming: Parts = .{ .left = 8 };
    const slow = try coming.open();
    defer slow.close() catch {};
    try expectError(error.NotReady, slow.readInt(u32, .little));
}

test "an integer cut short by the end of a file is the end" {
    try headless.setUp();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [128]u8 = undefined;
    const path = try std.mem.printSentinel(&buffer, ".zig-cache/tmp/{s}/short", .{tmp.sub_path}, 0);
    try iostream.saveFile(path, "ab");
    const stream = try IoStream.fromFile(path, .read);
    defer stream.close() catch {};
    try expectError(error.EndOfStream, stream.readInt(u32, .little));
}

/// A stream made in C that gives three bytes, then nothing and no reason.
const Mute = struct {
    left: usize = 3,

    fn open(self: *Mute) !*IoStream {
        var interface = std.mem.zeroes(c.iostream.SDL_IOStreamInterface);
        interface.version = @sizeOf(c.iostream.SDL_IOStreamInterface);
        interface.read = read;
        return IoStream.fromRaw(c.iostream.SDL_OpenIO(&interface, self) orelse return error.SdlFailed);
    }

    fn read(userdata: ?*anyopaque, _: ?*anyopaque, size: usize, _: ?*c.iostream.SDL_IOStatus) callconv(.c) usize {
        // safe: userdata is the *Mute that open() registered.
        const self: *Mute = @ptrCast(@alignCast(userdata.?));
        const count = @min(size, self.left);
        self.left -= count;
        return count;
    }
};

test "a stream that stops with no reason is a failure with a message, not the end" {
    try headless.setUp();
    var read_from: Mute = .{ .left = 0 };
    const stream = try read_from.open();
    defer stream.close() catch {};
    var buffer: [4]u8 = undefined;
    err.clearError();
    try expectError(error.SdlFailed, stream.read(&buffer));
    try expectMessage("no reason");

    var loaded_from: Mute = .{};
    err.clearError();
    const loaded_stream = try loaded_from.open();
    defer loaded_stream.close() catch {};
    try expectError(error.SdlFailed, iostream.loadFileIo(loaded_stream));
    try expectMessage("no reason");
    try expectEqual(@as(usize, 0), loaded_from.left);
}

/// An empty stream that is not ready. It gives its size once, and ends after
/// one wait, so a load that asks SDL all the same comes back.
const Empty = struct {
    sized: bool = false,
    waited: bool = false,

    pub fn read(self: *Empty, _: []u8) iostream.ReadResult {
        if (self.waited) return .end;
        self.waited = true;
        return .not_ready;
    }

    pub fn size(self: *Empty) ?u64 {
        if (self.sized) return null;
        self.sized = true;
        return 0;
    }
};

test "an empty stream loads as empty, and left not ready is refused, where SDL would wait for ever" {
    try headless.setUp();
    const empty = try IoStream.fromConstMem("");
    defer empty.close() catch {};
    const nothing = try iostream.loadFileIo(empty);
    defer nothing.deinit();
    try expectEqual(@as(usize, 0), nothing.items.len);

    var context: Empty = .{};
    const stream = try IoStream.open(&context);
    defer stream.close() catch {};
    var buffer: [1]u8 = undefined;
    try expectError(error.NotReady, stream.read(&buffer));
    try expectError(error.NotReady, iostream.loadFileIo(stream));
}

test "a save survives short writes and reports a failed close, where SDL's own does neither" {
    try headless.setUp();
    const data = "abcdefghijk";
    var sink: Sink = .{};
    const stream = try IoStream.open(&sink);
    try iostream.saveFileIo(stream, data);
    try expectEqualStrings(data, sink.held());
    try expectEqual(@as(u32, 0), sink.closes);
    try stream.close();

    // Left open, also after a failure.
    var full: Sink = .{ .limit = 5 };
    const full_stream = try IoStream.open(&full);
    try expectError(error.SdlFailed, iostream.saveFileIo(full_stream, data));
    try expectEqualStrings("scripted write failure", err.lastError());
    try expectEqual(@as(u32, 0), full.closes);
    try full_stream.close();

    var unclosed: Sink = .{ .close_result = false };
    const unclosed_stream = try IoStream.open(&unclosed);
    // As saveFile does with the stream it opens.
    try expectError(error.SdlFailed, ownership.closeAfter(unclosed_stream, iostream.saveFileIo(unclosed_stream, data)));
    try expectEqualStrings("scripted close failure", err.lastError());
    try expectEqual(@as(u32, 1), unclosed.closes);
    // A failed write is closed after too, and is what comes back.
    var both: Sink = .{ .limit = 5 };
    const both_stream = try IoStream.open(&both);
    try expectError(error.SdlFailed, ownership.closeAfter(both_stream, iostream.saveFileIo(both_stream, data)));
    try expectEqual(@as(u32, 1), both.closes);

    // The SDL behaviour these take the place of (UPSTREAM.md): when either
    // fails, SDL has changed, and SDL_SaveFile_IO may be wrapped.
    var raw: Sink = .{};
    try expect(c.iostream.SDL_SaveFile_IO((try IoStream.open(&raw)).toRaw(), data, data.len, true));
    try expect(!std.mem.eql(u8, data, raw.held()));
    var raw_unclosed: Sink = .{ .close_result = false };
    try expect(c.iostream.SDL_SaveFile_IO((try IoStream.open(&raw_unclosed)).toRaw(), "abc", 3, true));
    try expectEqual(@as(u32, 1), raw_unclosed.closes);
}

test "each mode opens a file as it says" {
    try headless.setUp();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buffer: [128]u8 = undefined;
    const path = try pathIn(&path_buffer, &tmp, "modes.txt");
    var buffer: [16]u8 = undefined;

    try expectError(error.SdlFailed, IoStream.fromFile(path, .read));
    try expectError(error.SdlFailed, IoStream.fromFile(path, .read_update));
    const created = try IoStream.fromFile(path, .write_new);
    try expectEqual(@as(usize, 3), try created.write("abc"));
    try created.flush();
    // It only writes.
    try expectError(error.SdlFailed, created.read(&buffer));
    try created.close();
    try expectError(error.SdlFailed, IoStream.fromFile(path, .write_new));
    try expectError(error.SdlFailed, IoStream.fromFile(path, .write_new_update));

    const appended = try IoStream.fromFile(path, .append);
    _ = try appended.write("de");
    try appended.close();
    const both = try IoStream.fromFile(path, .append_update);
    _ = try both.seek(1, .set);
    try expectEqualStrings("bc", try both.read(buffer[0..2]));
    _ = try both.seek(0, .set);
    // Written at the end, wherever the position was.
    _ = try both.write("f");
    _ = try both.seek(0, .set);
    try expectEqualStrings("abcdef", try both.read(&buffer));
    try both.close();

    const updated = try IoStream.fromFile(path, .read_update);
    _ = try updated.write("A");
    _ = try updated.seek(0, .set);
    try expectEqualStrings("Abcdef", try updated.read(&buffer));
    try expectEqual(@as(u64, 6), try updated.getSize());
    // Asking the size kept the position.
    try expectEqual(@as(u64, 6), try updated.tell());
    if (builtin.target.os.tag != .windows) {
        const props = try updated.getProperties();
        try expect(props.get(.SDL_PROP_IOSTREAM_FILE_DESCRIPTOR_NUMBER, -1) >= 0);
    }
    try updated.close();

    const reading = try IoStream.fromFile(path, .read);
    try expectError(error.SdlFailed, reading.write("x"));
    try reading.close();
    const emptied = try IoStream.fromFile(path, .write_update);
    try expectEqual(@as(u64, 0), try emptied.getSize());
    try emptied.close();
    var fresh_buffer: [128]u8 = undefined;
    const fresh = try IoStream.fromFile(try pathIn(&fresh_buffer, &tmp, "fresh.txt"), .write_new_update);
    _ = try fresh.write("xyz");
    _ = try fresh.seek(0, .set);
    try expectEqualStrings("xyz", try fresh.read(&buffer));
    try fresh.close();

    // A directory is no file.
    var directory_buffer: [128]u8 = undefined;
    const directory = try std.mem.printSentinel(&directory_buffer, ".zig-cache/tmp/{s}", .{tmp.sub_path}, 0);
    try expectError(error.SdlFailed, IoStream.fromFile(directory, .read));
}

//=============================================================================
// Allocations
//=============================================================================

/// The calls a parser makes for each value, on a stream over memory.
const Steady = struct {
    stream: *IoStream,

    pub fn run(self: Steady) !void {
        _ = try self.stream.seek(0, .set);
        try self.stream.writeInt(u32, 0x01020304, .big);
        _ = try self.stream.write("text");
        _ = try self.stream.seek(0, .set);
        try expectEqual(@as(u32, 0x01020304), try self.stream.readInt(u32, .big));
        var buffer: [8]u8 = undefined;
        try expectEqualStrings("text", try self.stream.read(&buffer));
        try expectEqual(@as(usize, 0), (try self.stream.read(&buffer)).len);
        try expectEqual(@as(u64, 8), try self.stream.getSize());
        var writing: [16]u8 = undefined;
        _ = try self.stream.seek(0, .set);
        var writer = self.stream.writer(&writing);
        try writer.interface.print("{d}", .{12345678});
        try writer.interface.flush();
        _ = try self.stream.seek(0, .set);
        var reader = self.stream.reader(&writing);
        try expectEqualStrings("12345678", (try reader.interface.takeDelimiter('\n')).?);
    }
};

test "reading, writing and seeking allocate nothing, and print one block" {
    try headless.requireSeam();
    var bytes: [8]u8 = undefined;
    const stream = try IoStream.fromMem(&bytes);
    defer stream.close() catch {};
    try allocation.expectNone(Steady{ .stream = stream });

    _ = try stream.seek(0, .set);
    const before = headless.counts().allocations;
    try stream.print("{d}", .{1});
    try expectEqual(before + 1, headless.counts().allocations);
}
