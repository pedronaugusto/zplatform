const std = @import("std");
const c = @import("c.zig");
const err = @import("error.zig");
const properties = @import("properties.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");

const Properties = properties.Properties;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

/// A group no SDL call created: ID 0, which SDL never hands out.
const invalid: Properties = @fromBackingInt(0);

test "an SDL_PROP_ constant names its string and its type at compile time" {
    try headless.setUp();
    comptime {
        std.debug.assert(std.mem.eql(u8, properties.nameOf(.SDL_PROP_WINDOW_CREATE_TITLE_STRING), c.video.SDL_PROP_WINDOW_CREATE_TITLE_STRING));
        std.debug.assert(properties.typeOf(.SDL_PROP_WINDOW_CREATE_TITLE_STRING) == .string);
        std.debug.assert(properties.typeOf(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER) == .number);
        std.debug.assert(properties.typeOf(.SDL_PROP_GPU_TEXTURE_CREATE_D3D12_CLEAR_R_FLOAT) == .float);
        std.debug.assert(properties.typeOf(.SDL_PROP_WINDOW_CREATE_BORDERLESS_BOOLEAN) == .boolean);
        std.debug.assert(properties.typeOf(.SDL_PROP_WINDOW_CREATE_PARENT_POINTER) == .pointer);
        std.debug.assert(properties.Value(.SDL_PROP_WINDOW_CREATE_TITLE_STRING) == [:0]const u8);
        std.debug.assert(properties.Read(.SDL_PROP_WINDOW_CREATE_PARENT_POINTER) == ?*anyopaque);
    }
}

test "set and get take SDL's constants and the value type each names" {
    try headless.setUp();
    const props = try Properties.create();
    defer props.destroy();
    var target: u32 = 7;

    try props.set(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, "zplatform");
    try props.set(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 1280);
    try props.set(.SDL_PROP_GPU_TEXTURE_CREATE_D3D12_CLEAR_R_FLOAT, 0.5);
    try props.set(.SDL_PROP_WINDOW_CREATE_BORDERLESS_BOOLEAN, true);
    try props.set(.SDL_PROP_WINDOW_CREATE_PARENT_POINTER, &target);

    try expectEqualStrings("zplatform", props.get(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, null).?);
    try expectEqual(@as(i64, 1280), props.get(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 0));
    try expectEqual(@as(f32, 0.5), props.get(.SDL_PROP_GPU_TEXTURE_CREATE_D3D12_CLEAR_R_FLOAT, 0));
    try expect(props.get(.SDL_PROP_WINDOW_CREATE_BORDERLESS_BOOLEAN, false));
    try expectEqual(@as(?*anyopaque, &target), props.get(.SDL_PROP_WINDOW_CREATE_PARENT_POINTER, null));

    // The strings SDL received are the raw layer's.
    try expectEqual(@as(i64, 1280), props.getNumber(c.video.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 0));
    // Unset, each reads its default.
    try expectEqual(@as(i64, -1), props.get(.SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER, -1));
    try expect(!props.get(.SDL_PROP_WINDOW_CREATE_HIDDEN_BOOLEAN, false));
}

test "each type sets and reads back under any name, and the type is reported" {
    try headless.setUp();
    const props = try Properties.create();
    defer props.destroy();
    var target: u8 = 0;

    try props.setString("s", "text");
    try props.setNumber("n", -42);
    try props.setFloat("f", 2.25);
    try props.setBoolean("b", true);
    try props.setPointer("p", &target);

    try expectEqual(@as(?properties.Type, .string), props.getType("s"));
    try expectEqual(@as(?properties.Type, .number), props.getType("n"));
    try expectEqual(@as(?properties.Type, .float), props.getType("f"));
    try expectEqual(@as(?properties.Type, .boolean), props.getType("b"));
    try expectEqual(@as(?properties.Type, .pointer), props.getType("p"));
    try expectEqual(@as(?properties.Type, null), props.getType("missing"));
    try expect(props.has("n"));
    try expect(!props.has("missing"));

    try expectEqualStrings("text", props.getString("s", null).?);
    try expectEqual(@as(i64, -42), props.getNumber("n", 0));
    try expectEqual(@as(f32, 2.25), props.getFloat("f", 0));
    try expect(props.getBoolean("b", false));
    try expectEqual(@as(?*anyopaque, &target), props.getPointer("p", null));

    // Read as another type, SDL converts.
    try expectEqualStrings("true", props.getString("b", null).?);
    try expectEqual(@as(i64, 2), props.getNumber("f", 0));
    for ([_]struct { f32, i64 }{ .{ 2.75, 3 }, .{ -2.75, -3 }, .{ 2.5, 3 }, .{ -2.5, -3 } }) |case| {
        try props.setFloat("rounded", case[0]);
        try expectEqual(case[1], props.getNumber("rounded", 0));
    }
    for ([_][:0]const u8{ "p", "n", "f", "missing" }) |name| {
        try expectEqualStrings("fallback", props.getString(name, "fallback").?);
        try expectEqual(@as(?[:0]const u8, null), props.getString(name, null));
    }
    try expectEqual(@as(i64, 9), props.getNumber("missing", 9));
    try expectEqual(@as(f32, 1.5), props.getFloat("missing", 1.5));
    try expect(props.getBoolean("missing", true));
    try expectEqual(@as(?*anyopaque, null), props.getPointer("missing", null));
}

test "a string property reads as a boolean by SDL's rule, with the default when empty" {
    try headless.setUp();
    const props = try Properties.create();
    defer props.destroy();
    try props.setString("s", "");
    try expect(props.getBoolean("s", true));
    try expect(!props.getBoolean("s", false));
    for ([_][:0]const u8{ "0", "01", "0.5", "false", "FALSE" }) |value| {
        try props.setString("s", value);
        try expect(!props.getBoolean("s", true));
    }
    for ([_][:0]const u8{ "1", "true", "falsehood" }) |value| {
        try props.setString("s", value);
        try expect(props.getBoolean("s", false));
    }
}

test "clear and null remove a property" {
    try headless.setUp();
    const props = try Properties.create();
    defer props.destroy();
    var target: u8 = 0;
    try props.setNumber("n", 1);
    try props.clear("n");
    try expect(!props.has("n"));
    try props.setString("s", "x");
    try props.setString("s", null);
    try expect(!props.has("s"));
    try props.setPointer("p", &target);
    try props.setPointer("p", null);
    try expect(!props.has("p"));
}

test "copy copies into another group, and global is SDL's own" {
    try headless.setUp();
    const src = try Properties.create();
    defer src.destroy();
    const dst = try Properties.create();
    defer dst.destroy();
    try src.setNumber("n", 5);
    try dst.setNumber("n", 1);
    try dst.setString("kept", "yes");
    try src.copy(dst);
    try expectEqual(@as(i64, 5), dst.getNumber("n", 0));
    try expectEqualStrings("yes", dst.getString("kept", null).?);

    const global = try Properties.global();
    try expectEqual(global, try Properties.global());
    try expect(global != src);
}

test "a group and its copy end apart, whatever was read from it before" {
    try headless.setUp();
    const none: ?[:0]const u8 = null;
    const src = try Properties.create();
    defer src.destroy();
    try src.setNumber("n", 3);
    try src.setFloat("f", 0.5);
    try src.setString("s", "text");
    try expectEqual(none, src.getString("n", null));
    try expectEqual(none, src.getString("f", null));

    const dst = try Properties.create();
    {
        defer dst.destroy();
        try src.copy(dst);
        try expectEqual(@as(i64, 3), dst.getNumber("n", 0));
        try expectEqualStrings("text", dst.getString("s", null).?);
    }
    try expectEqual(@as(i64, 3), src.getNumber("n", 0));
    try expectEqual(@as(f32, 0.5), src.getFloat("f", 0));
    try expectEqual(none, src.getString("n", null));
    try expectEqualStrings("text", src.getString("s", null).?);
}

test "lock holds the group across calls, and is recursive" {
    try headless.setUp();
    const props = try Properties.create();
    defer props.destroy();
    try props.lock();
    try props.lock();
    try props.setNumber("n", 3);
    try expectEqual(@as(i64, 3), props.getNumber("n", 0));
    props.unlock();
    props.unlock();
}

const Names = struct {
    seen: [4][8]u8 = undefined,
    lens: [4]usize = undefined,
    count: usize = 0,
    group: ?Properties = null,

    pub fn property(self: *Names, group: Properties, name: ?[:0]const u8) void {
        self.group = group;
        const text = name.?;
        @memcpy(self.seen[self.count][0..text.len], text);
        self.lens[self.count] = text.len;
        self.count += 1;
    }

    fn has(self: *const Names, name: []const u8) bool {
        for (self.seen[0..self.count], self.lens[0..self.count]) |*seen, len| {
            if (std.mem.eql(u8, seen[0..len], name)) return true;
        }
        return false;
    }
};

const Counter = struct {
    count: *usize,
    pub fn property(self: Counter, _: Properties, _: ?[:0]const u8) void {
        self.count.* += 1;
    }
};

test "enumerate calls the context once per property, with the group" {
    try headless.setUp();
    const props = try Properties.create();
    defer props.destroy();
    try props.setNumber("one", 1);
    try props.setString("two", "2");
    try props.setBoolean("three", true);

    var names: Names = .{};
    try props.enumerate(&names);
    try expectEqual(@as(usize, 3), names.count);
    try expect(names.has("one") and names.has("two") and names.has("three"));
    try expectEqual(@as(?Properties, props), names.group);

    var count: usize = 0;
    try props.enumerate(Counter{ .count = &count });
    try expectEqual(@as(usize, 3), count);
}

const Cleanup = struct {
    calls: usize = 0,
    last: ?*anyopaque = null,

    pub fn cleanup(self: *Cleanup, value: ?*anyopaque) void {
        self.calls += 1;
        self.last = value;
    }
};

test "a pointer's cleanup runs once when it is replaced, cleared or destroyed, and at once on failure" {
    try headless.setUp();
    var first: u8 = 1;
    var second: u8 = 2;
    var cleanup: Cleanup = .{};

    const props = try Properties.create();
    try props.setOwnedPointer("p", &first, &cleanup);
    try expectEqual(@as(usize, 0), cleanup.calls);
    try props.setPointer("p", &second);
    try expectEqual(@as(usize, 1), cleanup.calls);
    try expectEqual(@as(?*anyopaque, &first), cleanup.last);

    try props.setOwnedPointer("p", &second, &cleanup);
    try props.clear("p");
    try expectEqual(@as(usize, 2), cleanup.calls);

    try props.setOwnedPointer("p", &first, &cleanup);
    props.destroy();
    try expectEqual(@as(usize, 3), cleanup.calls);
    try expectEqual(@as(?*anyopaque, &first), cleanup.last);

    try expectError(error.SdlFailed, invalid.setOwnedPointer("p", &second, &cleanup));
    try expectEqual(@as(usize, 4), cleanup.calls);
    try expectEqual(@as(?*anyopaque, &second), cleanup.last);
}

test "a group SDL does not hold, or an empty name, is refused" {
    try headless.setUp();
    const props = try Properties.create();
    defer props.destroy();

    try expectError(error.SdlFailed, invalid.lock());
    try expectError(error.SdlFailed, invalid.copy(props));
    try expectError(error.SdlFailed, props.copy(invalid));
    try expectError(error.SdlFailed, invalid.setNumber("n", 1));
    try expectError(error.SdlFailed, invalid.clear("n"));
    try expectError(error.SdlFailed, invalid.enumerate(Counter{ .count = undefined }));
    try expect(std.mem.find(u8, err.lastError(), "props") != null);

    try expectError(error.SdlFailed, props.setString("", "x"));
    try expectError(error.SdlFailed, props.setFloat("", 1));
    try expectError(error.SdlFailed, props.setBoolean("", true));
    try expectError(error.SdlFailed, props.setPointer("", null));
    try expectError(error.SdlFailed, invalid.set(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 1));
}

const Reads = struct {
    props: Properties,
    sink: i64 = 0,

    pub fn run(self: *Reads) void {
        const p = self.props;
        self.sink +%= p.get(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 0);
        self.sink +%= @intFromFloat(p.get(.SDL_PROP_GPU_TEXTURE_CREATE_D3D12_CLEAR_R_FLOAT, 0));
        self.sink +%= @intFromBool(p.get(.SDL_PROP_WINDOW_CREATE_BORDERLESS_BOOLEAN, false));
        const title: [:0]const u8 = p.get(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, null) orelse "";
        self.sink +%= @intCast(title.len);
        self.sink +%= @intFromBool(p.get(.SDL_PROP_WINDOW_CREATE_PARENT_POINTER, null) != null);
        self.sink +%= @intFromBool(p.has("missing"));
        self.sink +%= @intFromBool(p.getType(c.video.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER) == .number);
    }
};

test "reading properties of their own type allocates nothing" {
    try headless.setUp();
    const props = try Properties.create();
    defer props.destroy();
    var target: u8 = 0;
    try props.set(.SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 640);
    try props.set(.SDL_PROP_GPU_TEXTURE_CREATE_D3D12_CLEAR_R_FLOAT, 1);
    try props.set(.SDL_PROP_WINDOW_CREATE_BORDERLESS_BOOLEAN, true);
    try props.set(.SDL_PROP_WINDOW_CREATE_TITLE_STRING, "title");
    try props.set(.SDL_PROP_WINDOW_CREATE_PARENT_POINTER, &target);

    var reads: Reads = .{ .props = props };
    try allocation.expectNone(&reads);
    try expectEqual(@as(i64, 2 * (640 + 1 + 1 + 5 + 1 + 0 + 1)), reads.sink);
}
