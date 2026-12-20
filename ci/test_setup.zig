//! The test-setup check: every test of the package makes the process-wide
//! test setup its first statement, so that no test can reach SDL before the
//! memory seam is installed and the headless drivers are chosen, whatever
//! order the tests run in.
//!
//! Run from the repository root:
//!
//!     zig run ci/test_setup.zig
//!
//! It reads every `*_test.zig` under `src/` but those of the raw layer
//! (`src/c/`) and the ABI check's (`src/testing/abi*`), which call no SDL
//! function. Each `test` block in them must begin with one of
//!
//!     try headless.setUp();
//!     try headless.requireSeam();
//!
//! as its first statement, written so: the check reads tokens, not types, so
//! a helper that calls `setUp` itself does not count, and an alias of
//! `headless` does not either. A file that does not parse is refused too.
//!
//! On success it prints one line: the files and tests read.
const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const Ast = std.zig.Ast;

/// A source file, its repository path and its text.
const Source = struct {
    path: []const u8,
    text: [:0]const u8,
};

/// What `check` found.
const Report = struct {
    files: usize = 0,
    tests: usize = 0,
    problems: usize = 0,
};

/// The calls a test may begin with.
const setups = [_][]const u8{ "setUp", "requireSeam" };

/// Whether the check reads `path`, a repository path with `/` separators.
fn isCheckedTest(path: []const u8) bool {
    if (!std.mem.startsWith(u8, path, "src/")) return false;
    if (!std.mem.endsWith(u8, path, "_test.zig")) return false;
    if (std.mem.startsWith(u8, path, "src/c/")) return false;
    if (std.mem.startsWith(u8, path, "src/testing/abi")) return false;
    return true;
}

/// Checks every test in `sources`, writing each problem to `out`.
fn check(a: Allocator, sources: []const Source, out: *Io.Writer) !Report {
    var report: Report = .{};
    for (sources) |file| {
        report.files += 1;
        var tree = try Ast.parse(a, file.text, .{ .mode = .zig });
        defer tree.deinit(a);
        if (tree.errors.len != 0) {
            try out.print("{s}: the file does not parse, so its tests cannot be read\n", .{file.path});
            report.problems += 1;
            continue;
        }
        for (0..tree.nodes.len) |i| {
            const node: Ast.Node.Index = @fromBackingInt(@intCast(i));
            if (tree.nodeTag(node) != .test_decl) continue;
            report.tests += 1;
            const body = tree.nodeData(node).opt_token_and_node[1];
            const brace = tree.nodeMainToken(body);
            if (beginsWithSetup(&tree, brace)) continue;
            const line = tree.tokenLocation(0, tree.nodeMainToken(node)).line + 1;
            const name = if (tree.nodeData(node).opt_token_and_node[0].unwrap()) |t| tree.tokenSlice(t) else "(unnamed)";
            try out.print("{s}:{d}: test {s} does not begin with `try headless.setUp();` or `try headless.requireSeam();`\n", .{ file.path, line, name });
            report.problems += 1;
        }
    }
    return report;
}

/// Whether the tokens after the test body's `{` are `try headless.X();`
/// with X one of `setups`.
fn beginsWithSetup(tree: *const Ast, brace: Ast.TokenIndex) bool {
    if (tree.tokenTag(brace) != .l_brace) return false;
    const t = brace + 1;
    if (t + 6 >= tree.tokens.len) return false;
    if (tree.tokenTag(t) != .keyword_try) return false;
    if (!isIdentifier(tree, t + 1, "headless")) return false;
    if (tree.tokenTag(t + 2) != .period) return false;
    const call = tree.tokenSlice(t + 3);
    if (tree.tokenTag(t + 3) != .identifier) return false;
    for (setups) |setup| {
        if (std.mem.eql(u8, call, setup)) break;
    } else return false;
    return tree.tokenTag(t + 4) == .l_paren and tree.tokenTag(t + 5) == .r_paren and tree.tokenTag(t + 6) == .semicolon;
}

fn isIdentifier(tree: *const Ast, t: Ast.TokenIndex, text: []const u8) bool {
    return tree.tokenTag(t) == .identifier and std.mem.eql(u8, tree.tokenSlice(t), text);
}

fn readSources(io: Io, a: Allocator) ![]const Source {
    var src = try Io.Dir.cwd().openDir(io, "src", .{ .iterate = true });
    defer src.close(io);
    var walker = try src.walk(a);
    defer walker.deinit();
    var sources: std.ArrayList(Source) = .empty;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        const path = try std.mem.concat(a, u8, &.{ "src/", entry.path });
        std.mem.replaceScalar(u8, path, '\\', '/');
        if (!isCheckedTest(path)) continue;
        const text = try src.readFileAllocOptions(io, entry.path, a, .limited(16 << 20), .of(u8), 0);
        try sources.append(a, .{ .path = path, .text = text });
    }
    // The walk's order is the file system's: sort for a stable report.
    std.mem.sort(Source, sources.items, {}, struct {
        fn lessThan(_: void, x: Source, y: Source) bool {
            return std.mem.lessThan(u8, x.path, y.path);
        }
    }.lessThan);
    return sources.items;
}

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    var err_buffer: [4096]u8 = undefined;
    var stderr = Io.File.stderr().writerStreaming(io, &err_buffer);
    const err = &stderr.interface;
    const sources = try readSources(io, a);
    const report = try check(a, sources, err);
    if (report.problems != 0) {
        try err.print("test-setup: {d} test(s) do not begin with the test setup\n", .{report.problems});
        try err.flush();
        std.process.exit(1);
    }
    try err.flush();
    var out_buffer: [256]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(io, &out_buffer);
    try stdout.interface.print("test-setup: {d} tests in {d} files begin with the test setup\n", .{ report.tests, report.files });
    try stdout.interface.flush();
}

// ---- tests ----

const testing = std.testing;

/// The problems `check` reports for one file of `text`.
fn problemsIn(text: [:0]const u8) !struct { report: Report, output: []const u8 } {
    const a = testing.allocator;
    var output: Io.Writer.Allocating = .init(a);
    errdefer output.deinit();
    const report = try check(a, &.{.{ .path = "src/x_test.zig", .text = text }}, &output.writer);
    return .{ .report = report, .output = try output.toOwnedSlice() };
}

test "a test that begins with either setup passes" {
    const found = try problemsIn(
        \\test "a" {
        \\    try headless.setUp();
        \\    try other();
        \\}
        \\test "b" {
        \\    try headless.requireSeam();
        \\}
        \\test {
        \\    try headless.setUp();
        \\    _ = @import("y_test.zig");
        \\}
        \\
    );
    defer testing.allocator.free(found.output);
    try testing.expectEqual(@as(usize, 3), found.report.tests);
    try testing.expectEqual(@as(usize, 0), found.report.problems);
}

test "a test with the setup late, missing, behind a helper or misspelled is refused, naming it" {
    const found = try problemsIn(
        \\test "late" {
        \\    const x = 1;
        \\    try headless.setUp();
        \\    _ = x;
        \\}
        \\test "missing" {}
        \\test "helper" {
        \\    const f = try Fixture.start();
        \\    _ = f;
        \\}
        \\test "no try" {
        \\    headless.setUp() catch {};
        \\}
        \\test "other call" {
        \\    try headless.applyHints();
        \\}
        \\test {
        \\    _ = @import("y_test.zig");
        \\}
        \\
    );
    defer testing.allocator.free(found.output);
    try testing.expectEqual(@as(usize, 6), found.report.problems);
    for ([_][]const u8{ "src/x_test.zig:1: test \"late\"", "src/x_test.zig:6: test \"missing\"", "test \"helper\"", "test \"no try\"", "test \"other call\"", "test (unnamed)" }) |wanted| {
        if (std.mem.find(u8, found.output, wanted) == null) {
            std.debug.print("missing \"{s}\" in:\n{s}\n", .{ wanted, found.output });
            return error.TestExpectedProblem;
        }
    }
}

test "a test nested in a container is read too" {
    const found = try problemsIn(
        \\const S = struct {
        \\    test "inner" {}
        \\};
        \\
    );
    defer testing.allocator.free(found.output);
    try testing.expectEqual(@as(usize, 1), found.report.problems);
}

test "a file that does not parse is refused" {
    const found = try problemsIn("test \"a\" {\n");
    defer testing.allocator.free(found.output);
    try testing.expectEqual(@as(usize, 1), found.report.problems);
}

test "the raw layer and the ABI check's tests are not read; every other test file is" {
    try testing.expect(isCheckedTest("src/render_test.zig"));
    try testing.expect(isCheckedTest("src/render/renderer_test.zig"));
    try testing.expect(isCheckedTest("src/testing/allocation_test.zig"));
    try testing.expect(!isCheckedTest("src/c/render_test.zig"));
    try testing.expect(!isCheckedTest("src/testing/abi_test.zig"));
    try testing.expect(!isCheckedTest("src/render.zig"));
    try testing.expect(!isCheckedTest("src/tests.zig"));
    try testing.expect(!isCheckedTest("ci/coverage_test.zig"));
}
