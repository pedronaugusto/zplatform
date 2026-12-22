const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const directory_walk = @import("directory_walk.zig");
const err = @import("error.zig");
const filesystem = @import("filesystem.zig");
const memory = @import("memory.zig");
const ownership = @import("ownership.zig");
const allocation = @import("testing/allocation.zig");
const headless = @import("testing/headless.zig");

const EnumerationResult = filesystem.EnumerationResult;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;
const io = std.testing.io;

const windows = builtin.target.os.tag == .windows;
const separator = if (windows) '\\' else '/';

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    try expect(std.mem.find(u8, err.lastError(), needle) != null);
}

/// A temporary directory, and the paths in it as SDL takes them: relative
/// to the current directory. `cleanup` removes it with all it holds.
const Scratch = struct {
    tmp: std.testing.TmpDir,

    fn init() Scratch {
        return .{ .tmp = std.testing.tmpDir(.{}) };
    }

    fn cleanup(self: *Scratch) void {
        self.tmp.cleanup();
    }

    /// The path of `name` in the directory, written into `buffer`.
    fn path(self: *const Scratch, buffer: []u8, name: []const u8) ![:0]const u8 {
        return try std.mem.printSentinel(buffer, ".zig-cache/tmp/{s}/{s}", .{ self.tmp.sub_path, name }, 0);
    }

    fn write(self: *const Scratch, name: []const u8, data: []const u8) !void {
        try self.tmp.dir.writeFile(io, .{ .sub_path = name, .data = data });
    }

    /// Fails unless the file `name` holds exactly `data`.
    fn expectHolds(self: *const Scratch, name: []const u8, data: []const u8) !void {
        var buffer: [256]u8 = undefined;
        try expectEqualStrings(data, try self.tmp.dir.readFile(io, name, &buffer));
    }
};

//=============================================================================
// Folders
//=============================================================================

test "the base path is SDL's, ends with a separator, and is asked for once" {
    try headless.setUp();
    const first = try filesystem.getBasePath();
    try expectEqual(separator, first[first.len - 1]);
    try expectEqual(filesystem.PathType.directory, (try filesystem.getPathInfo(first)).type);
    // SDL's copy, not one per call.
    try expectEqual(first.ptr, (try filesystem.getBasePath()).ptr);
    try allocation.expectNone(struct {
        pub fn run(_: @This()) !void {
            _ = try filesystem.getBasePath();
        }
    }{});
}

test "the current directory is the caller's copy, ending with a separator" {
    try headless.requireSeam();
    var scratch: Scratch = .init();
    defer scratch.cleanup();
    try scratch.write("here", "x");

    const before = memory.counts().live;
    const current = try filesystem.getCurrentDirectory();
    try expect(memory.counts().live > before);
    try expectEqual(separator, current.items[current.items.len - 1]);
    // A relative path goes straight after it, and names the same file.
    var relative_buffer: [256]u8 = undefined;
    const relative = try scratch.path(&relative_buffer, "here");
    var buffer: [4096]u8 = undefined;
    const absolute = try std.mem.printSentinel(&buffer, "{s}{s}", .{ current.items, relative }, 0);
    try expectEqual(@as(u64, 1), (try filesystem.getPathInfo(absolute)).size);
    current.deinit();

    const again = try filesystem.getCurrentDirectory();
    defer again.deinit();
    try expect(std.mem.startsWith(u8, absolute, again.items));
}

test "a user folder is SDL's, and one the platform lacks is an error" {
    try headless.setUp();
    const home = try filesystem.getUserFolder(.home);
    try expectEqual(separator, home[home.len - 1]);
    try expectEqual(home.ptr, (try filesystem.getUserFolder(.home)).ptr);

    if (windows) {
        try expectError(error.SdlFailed, filesystem.getUserFolder(.publicshare));
        try expectMessage("Public share unavailable");
    } else {
        try expectError(error.SdlFailed, filesystem.getUserFolder(.savedgames));
        try expectMessage("Saved");
        try expectError(error.SdlFailed, filesystem.getUserFolder(.screenshots));
        try expectMessage("Screenshots");
    }
    if (builtin.target.os.tag == .macos) {
        // SDL's header says macOS has it.
        try expectError(error.SdlFailed, filesystem.getUserFolder(.templates));
        try expectMessage("Templates");
    }
}

test "the pref path is created under XDG_DATA_HOME" {
    try headless.setUp();
    // macOS and Windows ask the system for the place, which no test may
    // write to.
    if (builtin.target.os.tag != .linux) return error.SkipZigTest;
    var scratch: Scratch = .init();
    defer scratch.cleanup();

    const environment = c.stdinc.SDL_GetEnvironment();
    var old_buffer: [4096]u8 = undefined;
    const old: ?[:0]const u8 = if (c.stdinc.SDL_getenv("XDG_DATA_HOME")) |value|
        try std.mem.printSentinel(&old_buffer, "{s}", .{std.mem.span(value)}, 0)
    else
        null;
    defer {
        if (old) |value| {
            _ = c.stdinc.SDL_SetEnvironmentVariable(environment, "XDG_DATA_HOME", value, true);
        } else {
            _ = c.stdinc.SDL_UnsetEnvironmentVariable(environment, "XDG_DATA_HOME");
        }
    }
    var root_buffer: [256]u8 = undefined;
    const root = try scratch.path(&root_buffer, "data");
    try expect(c.stdinc.SDL_SetEnvironmentVariable(environment, "XDG_DATA_HOME", root, true));

    var expected_buffer: [256]u8 = undefined;
    const with_org = try filesystem.getPrefPath("An Org", "An App");
    defer with_org.deinit();
    try expectEqualStrings(try scratch.path(&expected_buffer, "data/An Org/An App/"), with_org.items);
    try expectEqual(filesystem.PathType.directory, (try filesystem.getPathInfo(with_org.items)).type);

    // No organization, and an empty one, leave its directory out.
    for ([_]?[:0]const u8{ null, "" }) |org| {
        const without = try filesystem.getPrefPath(org, "An App");
        defer without.deinit();
        try expectEqualStrings(try scratch.path(&expected_buffer, "data/An App/"), without.items);
    }
}

//=============================================================================
// Files and directories
//=============================================================================

test "path info tells a file from a directory, and nothing there is an error" {
    try headless.setUp();
    var scratch: Scratch = .init();
    defer scratch.cleanup();
    var buffer: [256]u8 = undefined;

    try scratch.write("seven", "1234567");
    const file = try filesystem.getPathInfo(try scratch.path(&buffer, "seven"));
    try expectEqual(filesystem.PathType.file, file.type);
    try expectEqual(@as(u64, 7), file.size);
    // Written just now: 2020-01-01 is long past, and none is unset.
    const past: i64 = 1_577_836_800 * std.time.ns_per_s;
    try expect(file.modify_time.raw() > past);
    try expect(file.create_time.raw() > past);

    const directory = try filesystem.getPathInfo(try scratch.path(&buffer, ""));
    try expectEqual(filesystem.PathType.directory, directory.type);
    try expectEqual(@as(u64, 0), directory.size);

    err.clearError();
    try expectError(error.SdlFailed, filesystem.getPathInfo(try scratch.path(&buffer, "missing")));
    try expect(err.lastError().len > 0);
}

test "a directory is created with its parents, and twice is no failure" {
    try headless.setUp();
    var scratch: Scratch = .init();
    defer scratch.cleanup();
    var buffer: [256]u8 = undefined;

    const deep = try scratch.path(&buffer, "a/b/c");
    try filesystem.createDirectory(deep);
    try expectEqual(filesystem.PathType.directory, (try filesystem.getPathInfo(deep)).type);
    try filesystem.createDirectory(deep);

    // A file in the way of a parent.
    try scratch.write("file", "x");
    try expectError(error.SdlFailed, filesystem.createDirectory(try scratch.path(&buffer, "file/under")));
    try scratch.expectHolds("file", "x");
}

test "removing takes a file or an empty directory, and nothing there is a success" {
    try headless.setUp();
    var scratch: Scratch = .init();
    defer scratch.cleanup();
    var buffer: [256]u8 = undefined;
    var inner_buffer: [256]u8 = undefined;

    const directory = try scratch.path(&buffer, "full");
    try filesystem.createDirectory(directory);
    try scratch.write("full/file", "x");
    try expectError(error.SdlFailed, filesystem.removePath(directory));
    try scratch.expectHolds("full/file", "x");

    const file = try scratch.path(&inner_buffer, "full/file");
    try filesystem.removePath(file);
    try expectError(error.SdlFailed, filesystem.getPathInfo(file));
    // Already gone.
    try filesystem.removePath(file);
    try filesystem.removePath(directory);
    try expectError(error.SdlFailed, filesystem.getPathInfo(directory));
}

test "renaming replaces a file, and fails for one that is missing" {
    try headless.setUp();
    var scratch: Scratch = .init();
    defer scratch.cleanup();
    var old_buffer: [256]u8 = undefined;
    var new_buffer: [256]u8 = undefined;

    try scratch.write("old", "old contents");
    try scratch.write("new", "new");
    const old = try scratch.path(&old_buffer, "old");
    try filesystem.renamePath(old, try scratch.path(&new_buffer, "new"));
    try scratch.expectHolds("new", "old contents");
    try expectError(error.SdlFailed, filesystem.getPathInfo(old));
    try expectError(error.SdlFailed, filesystem.renamePath(old, try scratch.path(&new_buffer, "new")));
    try scratch.expectHolds("new", "old contents");
}

test "a copy replaces its target, and a file is not copied onto itself" {
    try headless.setUp();
    var scratch: Scratch = .init();
    defer scratch.cleanup();
    var old_buffer: [256]u8 = undefined;
    var new_buffer: [256]u8 = undefined;

    try scratch.write("old", "contents");
    try scratch.write("new", "something longer than that");
    const old = try scratch.path(&old_buffer, "old");
    try filesystem.copyFile(old, try scratch.path(&new_buffer, "new"));
    try scratch.expectHolds("new", "contents");
    try scratch.expectHolds("old", "contents");

    try expectError(error.SamePath, filesystem.copyFile(old, try scratch.path(&new_buffer, "old")));
    try expectError(error.SamePath, filesystem.copyFile(old, try scratch.path(&new_buffer, ".//old")));
    try scratch.expectHolds("old", "contents");
    try expectError(error.SdlFailed, filesystem.copyFile(try scratch.path(&new_buffer, "missing"), old));
    try scratch.expectHolds("old", "contents");
}

test "SDL empties a file copied onto itself, and calls it a success (UPSTREAM.md)" {
    try headless.setUp();
    if (windows) return error.SkipZigTest;
    var scratch: Scratch = .init();
    defer scratch.cleanup();
    var buffer: [256]u8 = undefined;

    try scratch.write("file", "contents");
    const path = try scratch.path(&buffer, "file");
    try expect(c.filesystem.SDL_CopyFile(path, path));
    try scratch.expectHolds("file", "");
}

//=============================================================================
// Enumeration
//=============================================================================

/// Notes which of the names "0" to "7" it was given, and answers by its
/// fields.
const Names = struct {
    /// The names seen, one bit each.
    seen: u8 = 0,
    calls: usize = 0,
    /// Fails the test's expectation when an entry's directory is another.
    dirname: []const u8,
    wrong_dirname: bool = false,
    unknown_name: bool = false,
    /// What to answer the entry of this number, counted from 1.
    stop_at: usize = 0,
    answer: Answer = .{ .result = .@"continue" },

    const Answer = union(enum) { result: EnumerationResult, fail };

    pub fn entry(self: *Names, dirname: [:0]const u8, fname: [:0]const u8) error{EntryRefused}!EnumerationResult {
        self.calls += 1;
        if (!std.mem.eql(u8, dirname, self.dirname)) self.wrong_dirname = true;
        if (fname.len == 1 and fname[0] >= '0' and fname[0] <= '7') {
            self.seen |= @as(u8, 1) << @intCast(fname[0] - '0');
        } else self.unknown_name = true;
        if (self.calls != self.stop_at) return .@"continue";
        return switch (self.answer) {
            .result => |result| result,
            .fail => error.EntryRefused,
        };
    }
};

/// Writes the files "0", "1" and "2" and the directory "3", which holds a
/// file "4".
fn populate(scratch: *const Scratch) !void {
    var buffer: [256]u8 = undefined;
    for ([_][]const u8{ "0", "1", "2" }) |name| try scratch.write(name, name);
    try filesystem.createDirectory(try scratch.path(&buffer, "3"));
    try scratch.write("3/4", "deep");
}

/// `path` as SDL hands it to `entry`: with the platform's separator last.
fn dirnameOf(buffer: []u8, path: []const u8) ![:0]const u8 {
    return try std.mem.printSentinel(buffer, "{s}{c}", .{ path, separator }, 0);
}

test "an enumeration gives each entry once, and stops as told" {
    try headless.setUp();
    var scratch: Scratch = .init();
    defer scratch.cleanup();
    try populate(&scratch);
    var buffer: [256]u8 = undefined;
    const path = try scratch.path(&buffer, "");
    var dirname_buffer: [256]u8 = undefined;
    // The path ends in a separator already; `dirname` still has only one.
    const dirname = try dirnameOf(&dirname_buffer, path[0 .. path.len - 1]);

    var all: Names = .{ .dirname = dirname };
    try filesystem.enumerateDirectory(path, &all);
    try expectEqual(@as(u8, 0b1111), all.seen);
    try expectEqual(@as(usize, 4), all.calls);
    try expect(!all.wrong_dirname and !all.unknown_name);

    var early: Names = .{ .dirname = dirname, .stop_at = 2, .answer = .{ .result = .success } };
    try filesystem.enumerateDirectory(path, &early);
    try expectEqual(@as(usize, 2), early.calls);

    var failed: Names = .{ .dirname = dirname, .stop_at = 3, .answer = .{ .result = .failure } };
    try expectError(error.SdlFailed, filesystem.enumerateDirectory(path, &failed));
    try expectEqual(@as(usize, 3), failed.calls);

    // An error of the callback's own comes back as itself.
    var refused: Names = .{ .dirname = dirname, .stop_at = 1, .answer = .fail };
    try expectError(error.EntryRefused, filesystem.enumerateDirectory(path, &refused));
    try expectEqual(@as(usize, 1), refused.calls);

    // Nothing to enumerate.
    var none: Names = .{ .dirname = "" };
    try expectError(error.SdlFailed, filesystem.enumerateDirectory(try scratch.path(&buffer, "missing"), &none));
    try expectError(error.SdlFailed, filesystem.enumerateDirectory(try scratch.path(&buffer, "0"), &none));
    try expectEqual(@as(usize, 0), none.calls);
}

test "a failure's message is the callback's, and a context may be a value that cannot fail" {
    try headless.setUp();
    var scratch: Scratch = .init();
    defer scratch.cleanup();
    try populate(&scratch);
    var buffer: [256]u8 = undefined;

    const Quiet = struct {
        calls: *usize,

        pub fn entry(self: @This(), _: [:0]const u8, _: [:0]const u8) EnumerationResult {
            self.calls.* += 1;
            err.setError("entry {d} refused", .{self.calls.*});
            return .failure;
        }
    };
    var calls: usize = 0;
    const result = filesystem.enumerateDirectory(try scratch.path(&buffer, ""), Quiet{ .calls = &calls });
    // The errors are SDL's alone when `entry` returns none.
    comptime std.debug.assert(@TypeOf(result) == err.Error!void);
    try expectError(error.SdlFailed, result);
    try expectEqualStrings("entry 1 refused", err.lastError());
}

test "an entry may enumerate again, and remove what it was given" {
    try headless.setUp();
    var scratch: Scratch = .init();
    defer scratch.cleanup();
    try populate(&scratch);

    // Deletes a directory's contents, each subdirectory's first.
    const Remove = struct {
        removed: usize = 0,

        pub fn entry(self: *@This(), dirname: [:0]const u8, fname: [:0]const u8) !EnumerationResult {
            var buffer: [512]u8 = undefined;
            const path = try std.mem.printSentinel(&buffer, "{s}{s}", .{ dirname, fname }, 0);
            if ((try filesystem.getPathInfo(path)).type == .directory) {
                var inner: Once = .{};
                try filesystem.enumerateDirectory(path, &inner);
                self.removed += inner.removed;
            }
            try filesystem.removePath(path);
            self.removed += 1;
            return .@"continue";
        }

        const Once = struct {
            removed: usize = 0,

            pub fn entry(self: *@This(), dirname: [:0]const u8, fname: [:0]const u8) !EnumerationResult {
                var buffer: [512]u8 = undefined;
                try filesystem.removePath(try std.mem.printSentinel(&buffer, "{s}{s}", .{ dirname, fname }, 0));
                self.removed += 1;
                return .@"continue";
            }
        };
    };
    var buffer: [256]u8 = undefined;
    const path = try scratch.path(&buffer, "");
    var remove: Remove = .{};
    try filesystem.enumerateDirectory(path, &remove);
    try expectEqual(@as(usize, 5), remove.removed);

    var left: Names = .{ .dirname = "" };
    try filesystem.enumerateDirectory(path, &left);
    try expectEqual(@as(usize, 0), left.calls);
}

//=============================================================================
// Globs
//=============================================================================

/// Fails unless `list` holds `names` in some order. `/` in a name stands
/// for the platform's separator.
fn expectNames(names: []const []const u8, list: []const [*:0]u8) !void {
    try expectEqual(names.len, list.len);
    for (names) |name| {
        for (list) |found| {
            if (samePath(name, std.mem.span(found))) break;
        } else return error.NameMissing;
    }
}

fn samePath(name: []const u8, found: []const u8) bool {
    if (name.len != found.len) return false;
    for (name, found) |a, b| {
        if (a != b and !(a == '/' and b == separator)) return false;
    }
    return true;
}

test "a glob matches in one directory per separator, and null matches the whole tree" {
    try headless.requireSeam();
    var scratch: Scratch = .init();
    defer scratch.cleanup();
    var buffer: [256]u8 = undefined;
    try filesystem.createDirectory(try scratch.path(&buffer, "levels/old"));
    for ([_][]const u8{ "One.map", "notes.txt", "levels/two.map", "levels/old/three.map" }) |name| try scratch.write(name, "x");
    const path = try scratch.path(&buffer, "");

    const Case = struct { pattern: ?[:0]const u8, flags: filesystem.GlobFlags = .{}, names: []const []const u8 };
    const cases = [_]Case{
        .{ .pattern = "*.map", .names = &.{"One.map"} },
        .{ .pattern = "*/*.map", .names = &.{"levels/two.map"} },
        .{ .pattern = "*/*/*.map", .names = &.{"levels/old/three.map"} },
        .{ .pattern = "one.map", .names = &.{} },
        .{ .pattern = "oNE.m?p", .flags = .{ .caseinsensitive = true }, .names = &.{"One.map"} },
        .{ .pattern = null, .names = &.{ "One.map", "notes.txt", "levels", "levels/two.map", "levels/old", "levels/old/three.map" } },
    };
    // The first glob pays for what SDL sets up once.
    (try filesystem.globDirectory(path, "*", .{})).deinit();
    for (cases) |case| {
        const live = memory.counts().live;
        const list = try filesystem.globDirectory(path, case.pattern, case.flags);
        try expectNames(case.names, list.items);
        // One block holds the pointers, their NULL and the strings.
        try expectEqual(live + 1, memory.counts().live);
        if (list.items.len > 0) {
            const strings = @intFromPtr(list.items.ptr) + (list.items.len + 1) * @sizeOf(usize);
            try expectEqual(strings, @intFromPtr(list.items[0]));
        }
        list.deinit();
        try expectEqual(live, memory.counts().live);
    }

    try expectError(error.SdlFailed, filesystem.globDirectory(try scratch.path(&buffer, "missing"), null, .{}));
}

test "a case-insensitive glob refuses a path whose folding changes its length" {
    try headless.setUp();
    var scratch: Scratch = .init();
    defer scratch.cleanup();
    var buffer: [256]u8 = undefined;
    // U+01F0, a j with a caron, folds to a j and a combining caron: 2 bytes
    // to 3.
    const path = try scratch.path(&buffer, "\u{1F0}");
    try filesystem.createDirectory(path);
    try scratch.write("\u{1F0}/readme", "x");

    const insensitive: filesystem.GlobFlags = .{ .caseinsensitive = true };
    try expectError(error.FoldChangesLength, filesystem.globDirectory(path, "readme", insensitive));
    try expectError(error.InvalidUtf8, filesystem.globDirectory(path, "readme\xF0", insensitive));
    // Without folding there is nothing to refuse, and SDL folds nothing
    // for a null pattern.
    const sensitive = try filesystem.globDirectory(path, "readme", .{});
    defer sensitive.deinit();
    try expectNames(&.{"readme"}, sensitive.items);
    const everything = try filesystem.globDirectory(path, null, insensitive);
    defer everything.deinit();
    try expectNames(&.{"readme"}, everything.items);

    // Why: SDL misses the file that is there (UPSTREAM.md). This folding
    // grows, so SDL looks too early in the string, not past its end.
    var count: c_int = -1;
    const missed = c.filesystem.SDL_GlobDirectory(path, "readme", c.filesystem.SDL_GLOB_CASEINSENSITIVE, &count) orelse return error.SdlFailed;
    defer ownership.Owned([]const [*:0]u8).adopt(ownership.pointerSlice(missed, count)).deinit();
    try expectEqual(@as(c_int, 0), count);
}

test "a glob refuses a string only when SDL would misread it" {
    try headless.setUp();
    const check = directory_walk.checkFolded;
    try check("levels", "*.map");
    // A path that is not UTF-8 folds to replacement characters.
    try expectError(error.InvalidUtf8, check("levels\xFF", "*"));
    // A pattern is folded on its own, so only its end matters: SDL reads
    // two bytes past a lead of three, and three past one of four.
    for ([_][]const u8{ "a\xE2", "a\xEF", "a\xF0", "a\xF0\x9F" }) |cut| try expectError(error.InvalidUtf8, check("levels", cut));
    for ([_][]const u8{ "", "a\xFF", "a\xC3", "a\xE2\x82", "a\xF0\x9F\x98", "\xE2a\u{20AC}" }) |whole| try check("levels", whole);
    // U+01F0 grows by a byte and U+017F shrinks by one.
    try expectError(error.FoldChangesLength, check("\u{1F0}", "*"));
    try expectError(error.FoldChangesLength, check("\u{17F}", "*"));
    try check("\u{1F0}/\u{17F}", "*");
    try check("a", "\u{1F0}");
}

test "two paths are one when they differ in separators or dots alone" {
    try headless.setUp();
    const same = directory_walk.samePath;
    const Case = struct { a: []const u8, b: []const u8, filesystem: bool, storage: bool };
    const cases = [_]Case{
        .{ .a = "a/b", .b = "a/b", .filesystem = true, .storage = true },
        .{ .a = "a/b", .b = "a//b/", .filesystem = true, .storage = true },
        .{ .a = "a/b", .b = "./a/./b", .filesystem = true, .storage = true },
        .{ .a = "/a/b", .b = "/a//b", .filesystem = true, .storage = true },
        // On the disk a leading separator names another place.
        .{ .a = "a/b", .b = "/a/b", .filesystem = false, .storage = true },
        .{ .a = "a/b", .b = "a/bc", .filesystem = false, .storage = false },
        .{ .a = "a/b", .b = "a", .filesystem = false, .storage = false },
        .{ .a = "a", .b = "a/b", .filesystem = false, .storage = false },
        .{ .a = "a/b", .b = "ab", .filesystem = false, .storage = false },
        .{ .a = "a/b", .b = "A/b", .filesystem = false, .storage = false },
        // Only the disk knows where a `..` leads.
        .{ .a = "b", .b = "a/../b", .filesystem = false, .storage = false },
        .{ .a = "a\\b", .b = "a/b", .filesystem = windows, .storage = false },
    };
    for (cases) |case| {
        try expectEqual(case.filesystem, same(case.a, case.b, .filesystem));
        try expectEqual(case.filesystem, same(case.b, case.a, .filesystem));
        try expectEqual(case.storage, same(case.a, case.b, .storage));
        try expectEqual(case.storage, same(case.b, case.a, .storage));
    }
}
