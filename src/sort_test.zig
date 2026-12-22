//! Sorting and searching. The orders that must stop the program are in
//! testing/buffer_death.zig.

const std = @import("std");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");
const memory = @import("memory.zig");
const sort = @import("sort.zig");

const Order = std.math.Order;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualSlices = std.testing.expectEqualSlices;

fn Ascending(comptime T: type) type {
    return struct {
        pub fn compare(_: @This(), a: T, b: T) Order {
            return std.math.order(a, b);
        }
    };
}

/// Sorts `count` pseudo-random items, few of them distinct when `range` is
/// small, and compares the result with std's sort of the same items.
fn expectSorted(comptime T: type, comptime count: usize, range: T) !void {
    var prng: std.Random.DefaultPrng = .init(count);
    const random = prng.random();
    var items: [count]T = undefined;
    for (&items) |*item| item.* = random.uintLessThan(T, range);
    var expected = items;
    std.sort.pdq(T, &expected, {}, std.sort.asc(T));
    sort.qsort(T, &items, Ascending(T){});
    try expectEqualSlices(T, &expected, &items);
}

test "qsort orders items of each size SDL sorts its own way, few and many, equal and not" {
    try headless.setUp();
    // SDL has a sort for 4-byte items, one for multiples of 4 and one for
    // the rest, and each changes its method past 12 and past 40 items.
    inline for (.{ u8, u16, u32, u64 }) |T| {
        inline for (.{ 0, 1, 2, 12, 13, 41, 1000 }) |count| {
            try expectSorted(T, count, 3);
            try expectSorted(T, count, 251);
        }
    }
}

const Person = struct { name: []const u8, age: u16, tag: u8 };

const Oldest = struct {
    calls: usize = 0,

    pub fn compare(self: *Oldest, a: Person, b: Person) Order {
        self.calls += 1;
        return std.math.order(b.age, a.age);
    }
};

test "qsort moves whole items, and reaches a context through its pointer" {
    try headless.setUp();
    var people = [_]Person{
        .{ .name = "ann", .age = 30, .tag = 1 },
        .{ .name = "ben", .age = 71, .tag = 2 },
        .{ .name = "cat", .age = 44, .tag = 3 },
    };
    var oldest: Oldest = .{};
    sort.qsort(Person, &people, &oldest);
    try expect(oldest.calls > people.len);
    for (&[_][]const u8{ "ben", "cat", "ann" }, &[_]u8{ 2, 3, 1 }, people) |name, tag, person| {
        try std.testing.expectEqualStrings(name, person.name);
        try expectEqual(tag, person.tag);
    }
}

test "qsort sorts pointers" {
    try headless.setUp();
    const values = [_]u32{ 3, 1, 2 };
    var items = [_]*const u32{ &values[0], &values[1], &values[2] };
    const ByValue = struct {
        pub fn compare(_: @This(), a: *const u32, b: *const u32) Order {
            return std.math.order(a.*, b.*);
        }
    };
    sort.qsort(*const u32, &items, ByValue{});
    try expectEqual(@as(u32, 1), items[0].*);
    try expectEqual(@as(u32, 2), items[1].*);
    try expectEqual(@as(u32, 3), items[2].*);
}

test "qsort leaves items it does not touch: the ones beside the slice" {
    try headless.setUp();
    var items: [66]u32 = undefined;
    for (&items, 0..) |*item, i| item.* = @intCast(items.len - i); // safe: at most 66
    const first = items[0];
    const last = items[items.len - 1];
    sort.qsort(u32, items[1 .. items.len - 1], Ascending(u32){});
    try expectEqual(first, items[0]);
    try expectEqual(last, items[items.len - 1]);
    try expect(std.sort.isSorted(u32, items[1 .. items.len - 1], {}, std.sort.asc(u32)));
}

/// An order that is consistent but no order: a NaN equals everything.
const NaiveFloat = struct {
    pub fn compare(_: @This(), a: f32, b: f32) Order {
        if (a < b) return .lt;
        if (a > b) return .gt;
        return .eq;
    }
};

test "qsort keeps every item when a NaN compares equal to everything" {
    try headless.setUp();
    var items: [200]f32 = undefined;
    for (&items, 0..) |*item, i| item.* = if (i % 7 == 0) std.math.nan(f32) else @floatFromInt((i * 37) % 200);
    var sum: f64 = 0;
    var nans: usize = 0;
    for (items) |item| if (std.math.isNan(item)) {
        nans += 1;
    } else {
        sum += item;
    };
    sort.qsort(f32, &items, NaiveFloat{});
    for (items) |item| if (std.math.isNan(item)) {
        nans -= 1;
    } else {
        sum -= item;
    };
    try expectEqual(@as(usize, 0), nans);
    try expectEqual(@as(f64, 0), sum);
}

test "qsort takes one block from SDL's allocator and frees it, and none for one item" {
    try headless.requireSeam();
    var items = [_]u32{ 2, 1 };
    const before = memory.counts();
    sort.qsort(u32, &items, Ascending(u32){});
    try expectEqual(before.allocations + 1, memory.counts().allocations);
    try expectEqual(before.live, memory.counts().live);
    sort.qsort(u32, items[0..1], Ascending(u32){});
    try expectEqual(before.allocations + 1, memory.counts().allocations);
}

const ByAge = struct {
    pub fn compare(_: @This(), age: u16, person: Person) Order {
        return std.math.order(age, person.age);
    }
};

test "bsearch finds each item by its key, and null for a key between, before and after" {
    try headless.setUp();
    var people: [9]Person = undefined;
    // safe: at most 9 people, so an age of at most 28.
    for (&people, 0..) |*person, i| person.* = .{ .name = "", .age = @intCast(10 + 2 * i), .tag = 0 };
    // Every length, since SDL halves odd and even ones apart.
    for (0..people.len + 1) |len| {
        for (0..32) |age| {
            // safe: below 32.
            const found = sort.bsearch(u16, Person, @intCast(age), people[0..len], ByAge{});
            const here = age >= 10 and age % 2 == 0 and (age - 10) / 2 < len;
            try expectEqual(if (here) @as(?usize, (age - 10) / 2) else null, found);
        }
    }
}

test "bsearch passes the key first, with a key of another type than the items" {
    try headless.setUp();
    const words = [_][]const u8{ "apple", "fig", "pear" };
    const ByWord = struct {
        pub fn compare(_: @This(), key: []const u8, word: []const u8) Order {
            return std.mem.order(u8, key, word);
        }
    };
    try expectEqual(@as(?usize, 2), sort.bsearch([]const u8, []const u8, "pear", &words, ByWord{}));
    try expectEqual(@as(?usize, 0), sort.bsearch([]const u8, []const u8, "apple", &words, ByWord{}));
    try expectEqual(@as(?usize, null), sort.bsearch([]const u8, []const u8, "kiwi", &words, ByWord{}));
}

const Search = struct {
    pub fn run(_: @This()) !void {
        const items = [_]u32{ 1, 2, 3, 5, 8 };
        try expectEqual(@as(?usize, 3), sort.bsearch(u32, u32, 5, &items, Ascending(u32){}));
    }
};

test "bsearch asks SDL for no memory" {
    try headless.requireSeam();
    try allocation.expectNone(Search{});
}
