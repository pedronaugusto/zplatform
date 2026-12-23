const std = @import("std");
const err = @import("error.zig");
const headless = @import("testing/headless.zig");
const Properties = @import("properties.zig").Properties;
const PropertyGroup = @import("property_group.zig").PropertyGroup;

const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

test "a group starts with the caller's properties, and writes none of them back" {
    try headless.setUp();
    const given = try Properties.create();
    defer given.destroy();
    try given.setNumber("kept", 1);
    try given.setNumber("replaced", 2);

    const group: PropertyGroup = try .init(given);
    defer group.deinit();
    try group.props.setNumber("replaced", 3);
    try group.props.setNumber("added", 4);

    try expectEqual(@as(i64, 1), group.props.getNumber("kept", 0));
    try expectEqual(@as(i64, 3), group.props.getNumber("replaced", 0));
    try expectEqual(@as(i64, 2), given.getNumber("replaced", 0));
    try expectEqual(false, given.has("added"));
}

test "ending a group leaves the caller's properties as they were" {
    try headless.setUp();
    const given = try Properties.create();
    defer given.destroy();
    try given.setNumber("number", 3);
    try given.setString("text", "value");
    try expectEqual(@as(?[:0]const u8, null), given.getString("number", null));

    const group: PropertyGroup = try .init(given);
    group.deinit();
    try expectEqual(@as(i64, 3), given.getNumber("number", 0));
    try expectEqual(@as(?[:0]const u8, null), given.getString("number", null));
    try expectEqualStrings("value", given.getString("text", null).?);
}

test "a group without the caller's properties is empty, and goes back to SDL's allocator" {
    try headless.requireSeam();
    // SDL makes its table of groups with the first one.
    const warm: PropertyGroup = try .init(null);
    warm.deinit();
    const before = headless.counts();
    const group: PropertyGroup = try .init(null);
    var counter: Counter = .{};
    try group.props.enumerate(&counter);
    try expectEqual(@as(usize, 0), counter.count);
    group.deinit();
    try expectEqual(before.live, headless.counts().live);
}

const Counter = struct {
    count: usize = 0,

    pub fn property(self: *Counter, _: Properties, _: ?[:0]const u8) void {
        self.count += 1;
    }
};

test "ending a group keeps SDL's message" {
    try headless.setUp();
    const group: PropertyGroup = try .init(null);
    try group.props.setString("text", "value");
    err.setError("the call between them failed", .{});
    group.deinit();
    try expectEqualStrings("the call between them failed", err.lastError());
}

test "a group of a caller's that is gone fails with SDL's message" {
    try headless.setUp();
    const gone = try Properties.create();
    gone.destroy();
    err.clearError();
    try expectError(error.SdlFailed, PropertyGroup.init(gone));
    try expectEqual(true, err.lastError().len > 0);
}
