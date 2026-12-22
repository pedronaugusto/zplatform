//! Environment variables. The tests that change the process's own variables
//! use names of their own, and no SDL thread reads the environment meanwhile.

const std = @import("std");
const environment = @import("environment.zig");
const init = @import("init.zig");
const memory = @import("memory.zig");
const headless = @import("testing/headless.zig");

const Environment = environment.Environment;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

fn expectValue(expected: []const u8, found: ?[:0]const u8) !void {
    try expectEqualStrings(expected, found orelse return error.NotSet);
}

test "a set starts empty, and holds what is set until it is unset" {
    try headless.setUp();
    const env = try environment.create(false);
    defer env.destroy();
    try expect(env.getVariable("PATH") == null);
    try env.setVariable("ONE", "1", true);
    try expectValue("1", env.getVariable("ONE"));
    try env.setVariable("ONE", "", true);
    try expectValue("", env.getVariable("ONE"));
    try env.unsetVariable("ONE");
    try expect(env.getVariable("ONE") == null);
    // Unsetting it again succeeds.
    try env.unsetVariable("ONE");
}

test "overwrite false keeps the value there is, and sets one where there is none" {
    try headless.setUp();
    const env = try environment.create(false);
    defer env.destroy();
    try env.setVariable("KEPT", "first", false);
    try env.setVariable("KEPT", "second", false);
    try expectValue("first", env.getVariable("KEPT"));
    try env.setVariable("KEPT", "third", true);
    try expectValue("third", env.getVariable("KEPT"));
}

test "a name is case-sensitive, and one that is empty or holds a = is refused" {
    try headless.setUp();
    const env = try environment.create(false);
    defer env.destroy();
    try env.setVariable("Name", "mixed", true);
    try expect(env.getVariable("NAME") == null);
    try expectError(error.SdlFailed, env.setVariable("", "1", true));
    try expectError(error.SdlFailed, env.setVariable("A=B", "1", true));
    try expectError(error.SdlFailed, env.unsetVariable(""));
    try expectError(error.SdlFailed, env.unsetVariable("A=B"));
    try expect(env.getVariable("") == null);
    const variables = try env.getVariables();
    defer variables.deinit();
    try expectEqual(@as(usize, 1), variables.items.len);
}

test "getVariables lists every variable as name=value, and an empty set as none" {
    try headless.setUp();
    const env = try environment.create(false);
    defer env.destroy();
    const none = try env.getVariables();
    defer none.deinit();
    try expectEqual(@as(usize, 0), none.items.len);

    try env.setVariable("ONE", "1", true);
    try env.setVariable("EMPTY", "", true);
    try env.setVariable("EQUALS", "a=b", true);
    const variables = try env.getVariables();
    defer variables.deinit();
    try expectEqual(@as(usize, 3), variables.items.len);
    // SDL promises no order, so each is looked for.
    for ([_][]const u8{ "ONE=1", "EMPTY=", "EQUALS=a=b" }) |expected| {
        var found: usize = 0;
        for (variables.items) |variable| {
            if (std.mem.eql(u8, std.mem.span(variable), expected)) found += 1;
        }
        try expectEqual(@as(usize, 1), found);
    }
}

test "the list is a copy, which outlives a change to the set and the set itself" {
    try headless.setUp();
    const env = try environment.create(false);
    const variables = list: {
        defer env.destroy();
        try env.setVariable("ONE", "1", true);
        const copy = try env.getVariables();
        errdefer copy.deinit();
        try env.setVariable("ONE", "2", true);
        break :list copy;
    };
    defer variables.deinit();
    try expectEqual(@as(usize, 1), variables.items.len);
    try expectEqualStrings("ONE=1", std.mem.span(variables.items[0]));
}

test "destroy and deinit free everything a set and its list took" {
    try headless.requireSeam();
    const before = memory.counts().live;
    {
        const env = try environment.create(false);
        defer env.destroy();
        try env.setVariable("ONE", "1", true);
        try env.setVariable("TWO", "2", true);
        const variables = try env.getVariables();
        defer variables.deinit();
        try expect(memory.counts().live > before);
    }
    try expectEqual(before, memory.counts().live);
}

test "SDL's pointer for a set makes the set again" {
    try headless.setUp();
    const env = try environment.create(false);
    defer env.destroy();
    try env.setVariable("ONE", "1", true);
    try expectValue("1", Environment.fromRaw(env.toRaw()).getVariable("ONE"));
    try expectEqual(@as(?*Environment, env), Environment.fromRawOptional(env.toRaw()));
    try expect(Environment.fromRawOptional(null) == null);
}

const Setter = struct {
    env: *Environment,
    failed: bool = false,

    fn run(self: *Setter) void {
        self.env.setVariable("SHARED", "second", true) catch {
            self.failed = true;
        };
    }
};

test "a value read here survives another thread setting the variable" {
    try headless.setUp();
    const env = try environment.create(false);
    defer env.destroy();
    try env.setVariable("SHARED", "first", true);
    const read = env.getVariable("SHARED") orelse return error.NotSet;
    var setter: Setter = .{ .env = env };
    const thread = try std.Thread.spawn(.{}, Setter.run, .{&setter});
    thread.join();
    try expect(!setter.failed);
    try expectEqualStrings("first", read);
    try expectValue("second", env.getVariable("SHARED"));
}

test "get is one set, which getenv reads and the process's variables do not show" {
    try headless.setUp();
    const name = "ZPLATFORM_TEST_COPY_ONLY";
    const env = try environment.get();
    try expectEqual(env, try environment.get());
    try env.setVariable(name, "copy", true);
    try expectValue("copy", environment.getenv(name));
    try expect(environment.getenvUnsafe(name) == null);
    // A new set starts from the process's variables, not from SDL's copy.
    const fresh = try environment.create(true);
    defer fresh.destroy();
    try expect(fresh.getVariable(name) == null);
    // Destroying SDL's own copy does nothing.
    env.destroy();
    try expectValue("copy", environment.getenv(name));
    try env.unsetVariable(name);
    try expect(environment.getenv(name) == null);
}

test "setenvUnsafe and unsetenvUnsafe change the process's variables and SDL's copy" {
    try headless.setUp();
    const name = "ZPLATFORM_TEST_BOTH";
    const env = try environment.get();
    try environment.setenvUnsafe(name, "both", true);
    try expectValue("both", environment.getenvUnsafe(name));
    try expectValue("both", env.getVariable(name));
    const fresh = try environment.create(true);
    defer fresh.destroy();
    try expectValue("both", fresh.getVariable(name));
    try environment.unsetenvUnsafe(name);
    try expect(environment.getenvUnsafe(name) == null);
    try expect(env.getVariable(name) == null);
    // `fresh` is a copy of its own.
    try expectValue("both", fresh.getVariable(name));
}

test "setenvUnsafe without overwrite decides for the process and for SDL's copy apart" {
    try headless.setUp();
    const name = "ZPLATFORM_TEST_APART";
    const env = try environment.get();
    try env.setVariable(name, "copy", true);
    try environment.setenvUnsafe(name, "process", false);
    try expectValue("copy", env.getVariable(name));
    try expectValue("process", environment.getenvUnsafe(name));
    try environment.setenvUnsafe(name, "kept out", false);
    try expectValue("process", environment.getenvUnsafe(name));
    try environment.unsetenvUnsafe(name);
}

test "unsetenvUnsafe succeeds for a name that is not set, and unsets it in SDL's copy" {
    try headless.setUp();
    const name = "ZPLATFORM_TEST_NEVER_SET";
    try environment.unsetenvUnsafe(name);
    const env = try environment.get();
    try env.setVariable(name, "copy", true);
    try environment.unsetenvUnsafe(name);
    try expect(env.getVariable(name) == null);
    // An empty value is a value: this unsets it.
    try environment.setenvUnsafe(name, "", true);
    try environment.unsetenvUnsafe(name);
    try expect(environment.getenvUnsafe(name) == null);
}

test "the unsafe setters refuse a name that is empty or holds a =" {
    try headless.setUp();
    try expectError(error.SdlFailed, environment.setenvUnsafe("", "1", true));
    try expectError(error.SdlFailed, environment.setenvUnsafe("A=B", "1", true));
    try expectError(error.SdlFailed, environment.unsetenvUnsafe(""));
    try expectError(error.SdlFailed, environment.unsetenvUnsafe("A=B"));
    try expect(environment.getenvUnsafe("") == null);
}

test "quit drops SDL's copy with its changes, and the next use reads the process's variables again" {
    try headless.setUp();
    const name = "ZPLATFORM_TEST_LOST";
    const later = "ZPLATFORM_TEST_LATER";
    try (try environment.get()).setVariable(name, "lost", true);
    try expectValue("lost", environment.getenv(name));
    init.quit();
    // SDL has no copy now, so this changes the process's variables alone.
    const set = environment.setenvUnsafe(later, "seen", true);
    // SDL_Quit dropped every hint, the headless drivers' included.
    try headless.applyHints();
    try set;
    try expect(environment.getenv(name) == null);
    try expectValue("seen", environment.getenv(later));
    try environment.unsetenvUnsafe(later);
}
