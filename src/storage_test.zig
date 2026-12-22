const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const callback = @import("callback.zig");
const directory_walk = @import("directory_walk.zig");
const err = @import("error.zig");
const filesystem = @import("filesystem.zig");
const hints = @import("hints.zig");
const memory = @import("memory.zig");
const ownership = @import("ownership.zig");
const storage = @import("storage.zig");
const headless = @import("testing/headless.zig");

const EnumerationResult = filesystem.EnumerationResult;
const Storage = storage.Storage;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;
const io = std.testing.io;

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    try expect(std.mem.find(u8, err.lastError(), needle) != null);
}

/// The path of `tmp`'s directory as SDL takes it, relative to the current
/// directory.
fn rootOf(tmp: *const std.testing.TmpDir, buffer: []u8) ![:0]const u8 {
    return try std.mem.printSentinel(buffer, ".zig-cache/tmp/{s}", .{tmp.sub_path}, 0);
}

/// Fails unless `list` holds `names`, in some order.
fn expectNames(names: []const []const u8, list: []const [*:0]u8) !void {
    try expectEqual(names.len, list.len);
    for (names) |name| {
        for (list) |found| {
            if (std.mem.eql(u8, name, std.mem.span(found))) break;
        } else return error.NameMissing;
    }
}

/// Counts the entries of one directory, and notes one whose `dirname` is
/// not `dirname`.
const Count = struct {
    dirname: []const u8,
    calls: usize = 0,
    wrong_dirname: bool = false,

    pub fn entry(self: *Count, dirname: [:0]const u8, _: [:0]const u8) EnumerationResult {
        self.calls += 1;
        if (!std.mem.eql(u8, dirname, self.dirname)) self.wrong_dirname = true;
        return .@"continue";
    }
};

//=============================================================================
// SDL's storages
//=============================================================================

test "a title storage reads exactly a file's size, and writes nothing" {
    try headless.setUp();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "data", .data = "12345" });
    try tmp.dir.writeFile(io, .{ .sub_path = "empty", .data = "" });
    var buffer: [128]u8 = undefined;
    const title = try storage.openTitle(try rootOf(&tmp, &buffer), null);
    defer title.close() catch {};
    try expect(title.ready());

    try expectEqual(@as(u64, 5), try title.getFileSize("data"));
    var exact: [5]u8 = undefined;
    try title.readFile("data", &exact);
    try expectEqualStrings("12345", &exact);
    try title.readFile("empty", &.{});

    // Any other length is refused, and nothing is read.
    var short: [3]u8 = @splat('-');
    try expectError(error.WrongLength, title.readFile("data", &short));
    try expectEqualStrings("---", &short);
    var long: [6]u8 = @splat('-');
    try expectError(error.WrongLength, title.readFile("data", &long));
    try expectEqualStrings("------", &long);
    try expectError(error.SdlFailed, title.readFile("missing", &short));
    try expectError(error.SdlFailed, title.getFileSize("missing"));

    // Why: SDL calls a file cut short a success (UPSTREAM.md).
    try expect(c.storage.SDL_ReadStorageFile(title.toRaw(), "data", &short, short.len));
    try expectEqualStrings("123", &short);

    const unsupported = "not supported";
    try expectError(error.SdlFailed, title.writeFile("data", "x"));
    try expectMessage(unsupported);
    try expectError(error.SdlFailed, title.createDirectory("sub"));
    try expectMessage(unsupported);
    try expectError(error.SdlFailed, title.removePath("data"));
    try expectMessage(unsupported);
    try expectError(error.SdlFailed, title.renamePath("data", "other"));
    try expectMessage(unsupported);
    try expectError(error.SdlFailed, title.copyFile("data", "other"));
    try expectMessage(unsupported);
    try expectError(error.SdlFailed, title.getSpaceRemaining());
    try expectMessage(unsupported);
    try title.readFile("data", &exact);
    try expectEqualStrings("12345", &exact);
}

test "a file storage writes, copies, renames and removes" {
    try headless.setUp();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [128]u8 = undefined;
    const files = try storage.openFile(try rootOf(&tmp, &buffer));
    defer files.close() catch {};

    // A file's directory is not made for it.
    try expectError(error.SdlFailed, files.writeFile("saves/one", "first"));
    try files.createDirectory("saves/deep");
    try expectEqual(filesystem.PathType.directory, (try files.getPathInfo("saves/deep")).type);
    try files.writeFile("saves/one", "a longer first");
    try files.writeFile("saves/one", "first");
    try expectEqual(@as(u64, 5), (try files.getPathInfo("saves/one")).size);
    try files.writeFile("empty", "");
    try expectEqual(@as(u64, 0), try files.getFileSize("empty"));

    try files.copyFile("saves/one", "saves/two");
    // One file in any spelling a storage takes. SDL would empty it.
    for ([_][:0]const u8{ "saves/one", "/saves/one", "saves//one", "saves/one/", "//saves///one//" }) |same| {
        try expectError(error.SamePath, files.copyFile("saves/one", same));
        try expectError(error.SamePath, files.copyFile(same, "saves/one"));
    }
    try expectEqual(@as(u64, 5), try files.getFileSize("saves/one"));
    try files.renamePath("saves/one", "saves/three");
    try expectError(error.SdlFailed, files.getPathInfo("saves/one"));
    var contents: [5]u8 = undefined;
    for ([_][:0]const u8{ "saves/two", "saves/three" }) |path| {
        contents = @splat('-');
        try files.readFile(path, &contents);
        try expectEqualStrings("first", &contents);
    }

    try expectError(error.SdlFailed, files.removePath("saves"));
    try files.removePath("saves/two");
    try expectError(error.SdlFailed, files.getPathInfo("saves/two"));
    try files.removePath("saves/two");

    // SDL does not know how much room a disk has.
    try expectEqual(@as(?u64, null), try files.getSpaceRemaining());
}

test "a storage path has one spelling of a separator and no relative parts" {
    try headless.setUp();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [128]u8 = undefined;
    const files = try storage.openFile(try rootOf(&tmp, &buffer));
    defer files.close() catch {};

    try expectError(error.SdlFailed, files.writeFile("a\\b", "x"));
    try expectMessage("not permitted");
    for ([_][:0]const u8{ "..", ".", "../up", "a/../b", "a/./b", "a/.." }) |path| {
        err.clearError();
        try expectError(error.SdlFailed, files.getPathInfo(path));
        try expectMessage("Relative paths not permitted");
    }
    // Dots in a name are only dots.
    try files.writeFile("a..b", "x");
    try expectEqual(@as(u64, 1), try files.getFileSize("a..b"));
}

test "enumerations and globs name the root and its entries the same way" {
    try headless.setUp();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [128]u8 = undefined;
    const files = try storage.openFile(try rootOf(&tmp, &buffer));
    defer files.close() catch {};
    try files.createDirectory("sub");
    try files.writeFile("readme.txt", "x");
    try files.writeFile("sub/notes.txt", "x");

    for ([_][:0]const u8{ "", "/", "//" }) |root| {
        var count: Count = .{ .dirname = "" };
        try files.enumerateDirectory(root, &count);
        try expectEqual(@as(usize, 2), count.calls);
        try expect(!count.wrong_dirname);

        const all = try files.globDirectory(root, null, .{});
        defer all.deinit();
        try expectNames(&.{ "readme.txt", "sub", "sub/notes.txt" }, all.items);
        const top = try files.globDirectory(root, "README.*", .{ .caseinsensitive = true });
        defer top.deinit();
        try expectNames(&.{"readme.txt"}, top.items);
    }
    for ([_][:0]const u8{ "sub", "sub/", "/sub" }) |path| {
        var count: Count = .{ .dirname = "sub/" };
        try files.enumerateDirectory(path, &count);
        try expectEqual(@as(usize, 1), count.calls);
        try expect(!count.wrong_dirname);
        const notes = try files.globDirectory(path, "*.txt", .{});
        defer notes.deinit();
        try expectNames(&.{"notes.txt"}, notes.items);
    }

    const Refuse = struct {
        pub fn entry(_: @This(), _: [:0]const u8, _: [:0]const u8) error{EntryRefused}!EnumerationResult {
            return error.EntryRefused;
        }
    };
    try expectError(error.EntryRefused, files.enumerateDirectory("", Refuse{}));
    var none: Count = .{ .dirname = "" };
    try expectError(error.SdlFailed, files.enumerateDirectory("missing", &none));
    try expectEqual(@as(usize, 0), none.calls);
    try expectError(error.SdlFailed, files.globDirectory("missing", null, .{}));

    // Why a root is never passed as "/": SDL's glob drops each name's first
    // letter (UPSTREAM.md).
    var count: c_int = 0;
    const raw = c.storage.SDL_GlobStorageDirectory(files.toRaw(), "/", "*.txt", 0, &count) orelse return error.SdlFailed;
    const cut: ownership.Owned([]const [*:0]u8) = .adopt(ownership.pointerSlice(raw, count));
    defer cut.deinit();
    try expectNames(&.{"eadme.txt"}, cut.items);
}

test "a storage no driver opens fails, naming the driver asked for" {
    try headless.setUp();
    try hints.setWithPriority(c.hints.SDL_HINT_STORAGE_TITLE_DRIVER, "nonesuch", .override);
    defer hints.reset(c.hints.SDL_HINT_STORAGE_TITLE_DRIVER) catch {};
    try hints.setWithPriority(c.hints.SDL_HINT_STORAGE_USER_DRIVER, "nonesuch", .override);
    defer hints.reset(c.hints.SDL_HINT_STORAGE_USER_DRIVER) catch {};

    try expectError(error.SdlFailed, storage.openTitle(null, null));
    try expectMessage("nonesuch not available");
    err.clearError();
    try expectError(error.SdlFailed, storage.openUser("An Org", "An App", null));
    try expectMessage("nonesuch not available");
}

test "a user storage is the pref path's directory" {
    try headless.setUp();
    // macOS and Windows ask the system for the place, which no test may
    // write to.
    if (builtin.target.os.tag != .linux) return error.SkipZigTest;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [128]u8 = undefined;
    const root = try rootOf(&tmp, &buffer);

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
    try expect(c.stdinc.SDL_SetEnvironmentVariable(environment, "XDG_DATA_HOME", root, true));
    // Not Steam's, whatever this machine has.
    try hints.setWithPriority(c.hints.SDL_HINT_STORAGE_USER_DRIVER, "generic", .override);
    defer hints.reset(c.hints.SDL_HINT_STORAGE_USER_DRIVER) catch {};

    const user = try storage.openUser("An Org", "An App", null);
    try user.writeFile("save", "progress");
    try user.close();
    var contents: [16]u8 = undefined;
    try expectEqualStrings("progress", try tmp.dir.readFile(io, "An Org/An App/save", &contents));
}

//=============================================================================
// A storage of the app's own
//=============================================================================

/// A storage of two fixed files, "a" and "sub/b", and room for one written.
const Tree = struct {
    closed: usize = 0,
    close_result: bool = true,
    is_ready: bool = false,
    space: u64 = 10,
    space_message: bool = false,
    written: [16]u8 = undefined,
    written_len: usize = 0,
    /// The last operation that only records its paths.
    last: Operation = .none,
    /// Entries still given after the receiver said to stop.
    past_stop: bool = false,

    const Operation = enum { none, mkdir, remove, rename, copy };

    pub fn close(self: *Tree) bool {
        self.closed += 1;
        if (!self.close_result) err.setError("the tree was not saved", .{});
        return self.close_result;
    }

    pub fn ready(self: *Tree) bool {
        return self.is_ready;
    }

    pub fn enumerate(self: *Tree, path: [:0]const u8, entries: *storage.Entries) bool {
        if (path.len == 0) {
            if (entries.add("a") != .@"continue") {
                // Told to stop, but goes on.
                self.past_stop = true;
                _ = entries.add("sub");
                return true;
            }
            _ = entries.add("sub");
            return true;
        }
        if (std.mem.eql(u8, path, "sub")) {
            _ = entries.add("b");
            return true;
        }
        err.setError("no directory", .{});
        return false;
    }

    pub fn info(_: *Tree, path: [:0]const u8) ?filesystem.PathInfo {
        if (std.mem.eql(u8, path, "locked")) err.setError("the tree is locked", .{});
        if (std.mem.eql(u8, path, "a")) return .{ .type = .file, .size = 3 };
        if (std.mem.eql(u8, path, "sub/b")) return .{ .type = .file };
        if (std.mem.eql(u8, path, "sub")) return .{ .type = .directory };
        return null;
    }

    pub fn readFile(_: *Tree, path: [:0]const u8, destination: []u8) bool {
        if (std.mem.eql(u8, path, "a")) @memcpy(destination, "abc");
        return true;
    }

    pub fn writeFile(self: *Tree, _: [:0]const u8, source: []const u8) bool {
        if (source.len > self.written.len) {
            err.setError("{d} bytes do not fit", .{source.len});
            return false;
        }
        @memcpy(self.written[0..source.len], source);
        self.written_len = source.len;
        return true;
    }

    pub fn mkdir(self: *Tree, path: [:0]const u8) bool {
        self.last = .mkdir;
        return std.mem.eql(u8, path, "new");
    }

    pub fn remove(self: *Tree, path: [:0]const u8) bool {
        self.last = .remove;
        return std.mem.eql(u8, path, "gone");
    }

    pub fn rename(self: *Tree, old: [:0]const u8, new: [:0]const u8) bool {
        self.last = .rename;
        return std.mem.eql(u8, old, "from") and std.mem.eql(u8, new, "to");
    }

    pub fn copy(self: *Tree, old: [:0]const u8, new: [:0]const u8) bool {
        self.last = .copy;
        return std.mem.eql(u8, old, "from") and std.mem.eql(u8, new, "to");
    }

    pub fn spaceRemaining(self: *Tree) u64 {
        if (self.space_message) err.setError("the quota is not known", .{});
        return self.space;
    }
};

test "a storage of the app's own answers every operation" {
    try headless.setUp();
    var tree: Tree = .{};
    const own = try storage.open(&tree);
    defer own.close() catch {};

    try expect(!own.ready());
    tree.is_ready = true;
    try expect(own.ready());

    try expectEqual(@as(u64, 3), try own.getFileSize("a"));
    var contents: [3]u8 = undefined;
    try own.readFile("a", &contents);
    try expectEqualStrings("abc", &contents);
    try own.readFile("sub/b", &.{});
    const directory = try own.getPathInfo("sub");
    try expectEqual(filesystem.PathType.directory, directory.type);
    try expectEqual(@as(i64, 0), directory.modify_time.raw());
    try expectError(error.SdlFailed, own.getPathInfo("missing"));
    try expectMessage("nothing at 'missing'");
    // The context's own reason stands, and one from before does not.
    try expectError(error.SdlFailed, own.getPathInfo("locked"));
    try expectMessage("the tree is locked");
    try expectError(error.SdlFailed, own.getPathInfo("missing"));
    try expectMessage("nothing at 'missing'");

    try own.writeFile("x", "hello");
    try expectEqualStrings("hello", tree.written[0..tree.written_len]);
    try own.writeFile("x", "");
    try expectEqual(@as(usize, 0), tree.written_len);
    try expectError(error.SdlFailed, own.writeFile("x", "seventeen letters"));
    try expectMessage("17 bytes do not fit");

    try own.createDirectory("new");
    try expectEqual(Tree.Operation.mkdir, tree.last);
    try own.removePath("gone");
    try expectEqual(Tree.Operation.remove, tree.last);
    try own.renamePath("from", "to");
    try expectEqual(Tree.Operation.rename, tree.last);
    try own.copyFile("from", "to");
    try expectEqual(Tree.Operation.copy, tree.last);
    try expectError(error.SdlFailed, own.createDirectory("other"));
}

test "a storage of the app's own is enumerated and globbed as SDL's are" {
    try headless.setUp();
    var tree: Tree = .{};
    const own = try storage.open(&tree);
    defer own.close() catch {};

    var root: Count = .{ .dirname = "" };
    try own.enumerateDirectory("", &root);
    try expectEqual(@as(usize, 2), root.calls);
    var sub: Count = .{ .dirname = "sub/" };
    try own.enumerateDirectory("sub//", &sub);
    try expectEqual(@as(usize, 1), sub.calls);
    try expect(!root.wrong_dirname and !sub.wrong_dirname);

    const all = try own.globDirectory("", null, .{});
    defer all.deinit();
    try expectNames(&.{ "a", "sub", "sub/b" }, all.items);
    const deep = try own.globDirectory("sub", "?", .{});
    defer deep.deinit();
    try expectNames(&.{"b"}, deep.items);

    // A receiver that stopped gets no more entries, and its failure is the
    // enumeration's though the context returned true.
    const Stop = struct {
        calls: usize = 0,
        result: EnumerationResult,

        pub fn entry(self: *@This(), _: [:0]const u8, _: [:0]const u8) EnumerationResult {
            self.calls += 1;
            return self.result;
        }
    };
    tree.past_stop = false;
    var success: Stop = .{ .result = .success };
    try own.enumerateDirectory("", &success);
    try expectEqual(@as(usize, 1), success.calls);
    try expect(tree.past_stop);
    var failure: Stop = .{ .result = .failure };
    try expectError(error.SdlFailed, own.enumerateDirectory("", &failure));
    try expectEqual(@as(usize, 1), failure.calls);
    try expectError(error.SdlFailed, own.enumerateDirectory("missing", &success));
    try expectMessage("no directory");
}

test "a context that returns false once told to stop has not failed" {
    try headless.setUp();
    const Unwinds = struct {
        stops: usize = 0,

        pub fn enumerate(self: *@This(), _: [:0]const u8, entries: *storage.Entries) bool {
            for ([_][:0]const u8{ "one", "two" }) |name| {
                if (entries.add(name) != .@"continue") {
                    self.stops += 1;
                    return false;
                }
            }
            return true;
        }
    };
    var unwinds: Unwinds = .{};
    const own = try storage.open(&unwinds);
    defer own.close() catch {};

    const First = struct {
        calls: usize = 0,

        pub fn entry(self: *@This(), _: [:0]const u8, _: [:0]const u8) EnumerationResult {
            self.calls += 1;
            return .success;
        }
    };
    var first: First = .{};
    try own.enumerateDirectory("", &first);
    try expectEqual(@as(usize, 1), first.calls);
    try expectEqual(@as(usize, 1), unwinds.stops);
    // A glob of the root stops at the first entry to learn the root's name.
    const all = try own.globDirectory("", "*", .{});
    defer all.deinit();
    try expectEqual(@as(usize, 2), unwinds.stops);
    try expectNames(&.{ "one", "two" }, all.items);
}

/// A storage with the file "readme" in every directory asked for.
const Everywhere = struct {
    unread: u8 = 0,

    pub fn enumerate(_: *Everywhere, _: [:0]const u8, entries: *storage.Entries) bool {
        return entries.add("readme") != .failure;
    }
};

/// Whether SDL's case-insensitive glob finds "readme" in `directory`. It
/// skips `directory`'s length in the folded path, so it does exactly when
/// folding keeps that length. The path has 7 bytes after `directory`, so a
/// name that shrinks by fewer is still read inside the string.
fn foldKeepsLength(everywhere: *Storage, directory: [:0]const u8) !bool {
    var count: c_int = 0;
    const found = c.storage.SDL_GlobStorageDirectory(everywhere.toRaw(), directory, "readme", c.filesystem.SDL_GLOB_CASEINSENSITIVE, &count) orelse return error.SdlFailed;
    ownership.Owned([]const [*:0]u8).adopt(ownership.pointerSlice(found, count)).deinit();
    return count == 1;
}

test "the code points a glob refuses are those SDL folds to another length" {
    try headless.setUp();
    var everywhere: Everywhere = .{};
    const own = try storage.open(&everywhere);
    defer own.close() catch {};

    // Those the table has no growth for, many to a directory's name, since
    // there are over a million. Two mistakes in one name that cancel out
    // would pass.
    var name: [256:0]u8 = undefined;
    var len: usize = 0;
    var changing: usize = 0;
    var codepoint: u21 = 1;
    while (codepoint <= 0x10FFFF) : (codepoint += 1) {
        // Surrogates have no UTF-8.
        if (codepoint == 0xD800) codepoint = 0xE000;
        // A storage's path has no `\`, and `/` ends a part.
        if (codepoint == '/' or codepoint == '\\') continue;
        const growth = directory_walk.foldGrowth(codepoint);
        if (growth == 0) {
            len += try std.unicode.utf8Encode(codepoint, name[len..]);
            if (len + 4 <= name.len and codepoint != 0x10FFFF) continue;
            name[len] = 0;
            try expect(try foldKeepsLength(own, name[0..len :0]));
            len = 0;
            continue;
        }
        changing += 1;

        // One the table has: alone it is missed, and beside characters that
        // change by as much the other way it is found, so the growth is
        // exact. U+01F0 grows by 1, and U+017F shrinks by 1.
        var one: [16:0]u8 = undefined;
        var end: usize = try std.unicode.utf8Encode(codepoint, &one);
        one[end] = 0;
        try expect(!try foldKeepsLength(own, one[0..end :0]));
        try expectError(error.FoldChangesLength, own.globDirectory(one[0..end :0], "readme", .{ .caseinsensitive = true }));
        for (0..@abs(growth)) |_| end += try std.unicode.utf8Encode(if (growth > 0) 0x17F else 0x1F0, one[end..]);
        one[end] = 0;
        try expect(try foldKeepsLength(own, one[0..end :0]));
        const found = try own.globDirectory(one[0..end :0], "readme", .{ .caseinsensitive = true });
        defer found.deinit();
        try expectNames(&.{"readme"}, found.items);
    }
    try expectEqual(@as(usize, 0), len);
    try expectEqual(@as(usize, 129), changing);
}

test "space remaining tells full, unknown and failed apart" {
    try headless.setUp();
    var tree: Tree = .{};
    const own = try storage.open(&tree);
    defer own.close() catch {};

    try expectEqual(@as(?u64, 10), try own.getSpaceRemaining());
    // Full, with a message left by something before.
    tree.space = 0;
    err.setError("an older failure", .{});
    try expectEqual(@as(?u64, 0), try own.getSpaceRemaining());
    tree.space = std.math.maxInt(u64);
    try expectEqual(@as(?u64, null), try own.getSpaceRemaining());
    tree.space = 0;
    tree.space_message = true;
    try expectError(error.SdlFailed, own.getSpaceRemaining());
    try expectMessage("the quota is not known");
}

test "closing calls the context once and frees the handle, also when it fails" {
    try headless.requireSeam();
    const registered = callback.live();
    var tree: Tree = .{ .close_result = false };
    // The message SDL keeps for the thread is allocated on its first use.
    err.setError("the tree was not saved", .{});
    const live = memory.counts().live;

    const own = try storage.open(&tree);
    try expectEqual(live + 1, memory.counts().live);
    if (registered) |count| try expectEqual(count + 1, callback.live().?);
    try expectEqual(@as(usize, 0), tree.closed);
    try expectError(error.SdlFailed, own.close());
    try expectMessage("the tree was not saved");
    try expectEqual(@as(usize, 1), tree.closed);
    try expectEqual(live, memory.counts().live);
    if (registered) |count| try expectEqual(count, callback.live().?);
}

test "an operation with no method is unsupported, and no close is a success" {
    try headless.setUp();
    const registered = callback.live();
    const Nothing = struct { unread: u8 = 0 };
    const nothing: Nothing = .{};
    const own = try storage.open(&nothing);
    try expect(own.ready());
    err.clearError();
    try expectError(error.SdlFailed, own.getFileSize("a"));
    try expectMessage("not supported");
    var none: Count = .{ .dirname = "" };
    try expectError(error.SdlFailed, own.enumerateDirectory("", &none));
    try expectError(error.SdlFailed, own.globDirectory("", null, .{}));
    try expectError(error.SdlFailed, own.getSpaceRemaining());
    try own.close();
    try expectEqual(registered, callback.live());
}

/// An enumeration that calls the root "/", as SDL's Steam backend does.
fn enumerateAsSteam(_: ?*anyopaque, _: ?[*:0]const u8, receiver: c.filesystem.SDL_EnumerateDirectoryCallback, userdata: ?*anyopaque) callconv(.c) bool {
    for ([_][:0]const u8{ "one.sav", "two.sav" }) |name| {
        switch (receiver.?(userdata, "/", name)) {
            c.filesystem.SDL_ENUM_SUCCESS => return true,
            c.filesystem.SDL_ENUM_FAILURE => return false,
            else => {},
        }
    }
    return true;
}

test "a backend that calls the root a slash is read as the others are" {
    try headless.setUp();
    var interface = std.mem.zeroes(c.storage.SDL_StorageInterface);
    interface.version = @sizeOf(c.storage.SDL_StorageInterface);
    interface.enumerate = enumerateAsSteam;
    const steam: *Storage = .fromRaw(c.storage.SDL_OpenStorage(&interface, null) orelse return error.SdlFailed);
    defer steam.close() catch {};

    var count: Count = .{ .dirname = "" };
    try steam.enumerateDirectory("", &count);
    try expectEqual(@as(usize, 2), count.calls);
    try expect(!count.wrong_dirname);
    const saves = try steam.globDirectory("", "*.sav", .{});
    defer saves.deinit();
    try expectNames(&.{ "one.sav", "two.sav" }, saves.items);

    // Why the backend is asked first: "" matches nothing there.
    var raw_count: c_int = -1;
    const raw = c.storage.SDL_GlobStorageDirectory(steam.toRaw(), "", "*.sav", 0, &raw_count) orelse return error.SdlFailed;
    const missed: ownership.Owned([]const [*:0]u8) = .adopt(ownership.pointerSlice(raw, raw_count));
    defer missed.deinit();
    try expectEqual(@as(usize, 0), missed.items.len);
}
