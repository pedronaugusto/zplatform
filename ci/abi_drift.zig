//! The ABI check's own proof: each kind of drift it promises to refuse is
//! made, one at a time, in a scratch copy of the sources, and the check must
//! refuse it with a message that names the declaration drifted
//! (docs/design.md §11). A check that quietly stopped looking (a filter that
//! matches nothing, a walk that skips a kind of declaration) passes every
//! build; only a mutation shows it.
//!
//! The build runs it (`zig build abi-drift`) with what the ABI check is built
//! from for the host:
//!
//!     abi_drift <zig> <package root> <sdl root> <sdl_h.zig> <sdl_lists.zig> <aegis root> <sdl_target.zig>
//!
//! It copies the package's `src/` under its working directory, builds and
//! runs the check there once unmutated, which must pass (otherwise a refusal
//! would prove nothing), then once per mutation, each a single edit of one
//! raw file whose text must occur in it exactly once. A mutation counts as
//! refused only when the check fails and a line of its output carries both
//! `zplatform ABI` and the declaration's name: a failure for any other
//! reason (a typo in the mutation, a broken command line) is reported as a
//! wrong failure, never counted. The check is built as the build builds it
//! (`build/abi.zig`), with Zig's command line, so each mutation is one
//! compile of the declarations, which decides everything but the macros, and
//! where that passes one build and run of the macro comparisons.
//!
//! It prints one line per mutation, on stderr, which the build shows, and exits
//! 1 unless every one was refused for its own reason.
const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

/// One drift: in raw file `file` (`src/c/<file>.zig`), `before` becomes
/// `after`, and the check must name `declaration`.
const Mutation = struct {
    what: []const u8,
    file: []const u8,
    before: []const u8,
    after: []const u8,
    declaration: []const u8,
};

const mutations = [_]Mutation{
    .{
        .what = "a field's type (u32 to i32: same size, other signedness)",
        .file = "pixels",
        .before = "    Rmask: u32,\n",
        .after = "    Rmask: i32,\n",
        .declaration = "Rmask",
    },
    .{
        .what = "a missing field",
        .file = "pixels",
        .before = "    Ashift: u8,\n",
        .after = "",
        .declaration = "SDL_PixelFormatDetails",
    },
    .{
        .what = "a constant's value",
        .file = "pixels",
        .before = "pub const SDL_ALPHA_OPAQUE: u8 = 255;",
        .after = "pub const SDL_ALPHA_OPAQUE: u8 = 254;",
        .declaration = "SDL_ALPHA_OPAQUE",
    },
    .{
        .what = "a parameter's type (c_int to c_uint)",
        .file = "pixels",
        .before = "pub extern fn SDL_CreatePalette(ncolors: c_int)",
        .after = "pub extern fn SDL_CreatePalette(ncolors: c_uint)",
        .declaration = "SDL_CreatePalette",
    },
    .{
        .what = "a return type (u32 to i32)",
        .file = "pixels",
        .before = "r: u8, g: u8, b: u8) u32;",
        .after = "r: u8, g: u8, b: u8) i32;",
        .declaration = "SDL_MapRGB",
    },
    .{
        .what = "a missing function",
        .file = "pixels",
        .before = "pub extern fn SDL_DestroyPalette(palette: ?*SDL_Palette) void;\n",
        .after = "",
        .declaration = "SDL_DestroyPalette",
    },
    .{
        .what = "an enumerator's value",
        .file = "pixels",
        .before = "pub const SDL_PIXELFORMAT_RGBA8888: SDL_PixelFormat = 0x16462004;",
        .after = "pub const SDL_PIXELFORMAT_RGBA8888: SDL_PixelFormat = 0x16462005;",
        .declaration = "SDL_PIXELFORMAT_RGBA8888",
    },
    .{
        // `[*c]u8` is what translate-c gives C's va_list on Apple arm64, so
        // a comparison of types alone would pass it there.
        .what = "a va_list typed as anything but ?*anyopaque",
        .file = "log",
        .before = "fmt: ?[*:0]const u8, ap: ?*anyopaque) void;",
        .after = "fmt: ?[*:0]const u8, ap: [*c]u8) void;",
        .declaration = "SDL_LogMessageV",
    },
    .{
        .what = "a macro's body off by one",
        .file = "pixels",
        .before = "return if (SDL_ISPIXELFORMAT_FOURCC(format)) 0 else (unsigned(format) >> 8) & 0xFF;",
        .after = "return if (SDL_ISPIXELFORMAT_FOURCC(format)) 0 else ((unsigned(format) >> 8) & 0xFF) + 1;",
        .declaration = "SDL_BITSPERPIXEL",
    },
};

/// What the check is built from, as absolute paths.
const Inputs = struct {
    zig: []const u8,
    root: []const u8,
    sdl: []const u8,
    header: []const u8,
    lists: []const u8,
    aegis: []const u8,
    target: []const u8,
    /// The scratch copy of the package's sources.
    scratch: []const u8,
};

/// How a build and run of the check ended.
const Outcome = struct {
    passed: bool,
    output: []const u8,
};

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(a);
    var buffer: [4096]u8 = undefined;
    var stderr = Io.File.stderr().writerStreaming(io, &buffer);
    const out = &stderr.interface;
    if (args.len != 8) {
        try out.writeAll("usage: abi_drift <zig> <package root> <sdl root> <sdl_h.zig> <sdl_lists.zig> <aegis root> <sdl_target.zig>\n");
        try out.flush();
        std.process.exit(2);
    }
    const cwd = Io.Dir.cwd();
    const work = "abi-drift";
    try cwd.deleteTree(io, work);
    try cwd.createDirPath(io, work);
    // glint-ignore: Z026 -- the scratch copy is in the step's own temporary directory, which the build discards anyway
    defer cwd.deleteTree(io, work) catch {};
    const inputs: Inputs = .{
        .zig = args[1],
        .root = try cwd.realPathFileAlloc(io, args[2], a),
        .sdl = try cwd.realPathFileAlloc(io, args[3], a),
        .header = try cwd.realPathFileAlloc(io, args[4], a),
        .lists = try cwd.realPathFileAlloc(io, args[5], a),
        .aegis = try cwd.realPathFileAlloc(io, args[6], a),
        .target = try cwd.realPathFileAlloc(io, args[7], a),
        .scratch = try cwd.realPathFileAlloc(io, work, a),
    };
    try copyTree(a, io, inputs.root, "src", inputs.scratch);

    const control = try runCheck(a, io, inputs);
    if (!control.passed) {
        try out.print("abi_drift: the unmutated check fails, so no refusal below could be told from it:\n{s}\n", .{control.output});
        try out.flush();
        std.process.exit(1);
    }
    try out.writeAll("abi_drift: the unmutated check passes\n");
    try out.flush();

    var refused: usize = 0;
    for (mutations) |mutation| {
        if (try apply(a, io, inputs, mutation)) |outcome| {
            if (outcome.passed) {
                try out.print("NOT CAUGHT     {s} ({s}.{s})\n", .{ mutation.what, mutation.file, mutation.declaration });
            } else if (naming(outcome.output, mutation.declaration)) |line| {
                refused += 1;
                try out.print("refused        {s}\n               {s}\n", .{ mutation.what, line });
            } else {
                try out.print("WRONG FAILURE  {s}: no line names `{s}` beside `zplatform ABI`; the output ends:\n{s}\n", .{ mutation.what, mutation.declaration, tail(outcome.output, 1500) });
            }
        } else {
            try out.print("STALE          {s}: c/{s}.zig does not hold its text exactly once\n", .{ mutation.what, mutation.file });
        }
        try out.flush();
    }
    try out.print("abi_drift: {d} of {d} mutations refused, each naming its declaration\n", .{ refused, mutations.len });
    try out.flush();
    if (refused != mutations.len) std.process.exit(1);
}

/// Makes `mutation` in the scratch copy, builds and runs the check, and puts
/// the file back. Null when the mutation's text is not in the file exactly
/// once, and nothing was run.
fn apply(a: Allocator, io: Io, inputs: Inputs, mutation: Mutation) !?Outcome {
    const path = try a.print("{s}/src/c/{s}.zig", .{ inputs.scratch, mutation.file });
    const original = try Io.Dir.cwd().readFileAlloc(io, path, a, .unlimited);
    const at = std.mem.find(u8, original, mutation.before) orelse return null;
    if (std.mem.find(u8, original[at + 1 ..], mutation.before) != null) return null;
    const mutated = try std.mem.concat(a, u8, &.{ original[0..at], mutation.after, original[at + mutation.before.len ..] });
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = mutated });
    defer Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = original }) catch |err| std.process.fatal("abi_drift: could not put {s} back: {t}", .{ path, err });
    return try runCheck(a, io, inputs);
}

/// The two halves of the ABI check, as `build/abi.zig` builds them.
const Half = enum {
    /// `src/testing/abi.zig`: compiled, neither linked nor run.
    declarations,
    /// `src/testing/abi_macros_test.zig`, with the macro shim: built and run.
    macros,
};

/// Runs the ABI check over the scratch sources: the declarations, then,
/// where they pass, the macros.
fn runCheck(a: Allocator, io: Io, inputs: Inputs) !Outcome {
    const declarations = try runHalf(a, io, inputs, .declarations);
    if (!declarations.passed) return declarations;
    return runHalf(a, io, inputs, .macros);
}

/// Builds one half as `build/abi.zig` builds it for the host: its root
/// importing the API (`zplatform`, stripped, with what it imports), the
/// translated header (`sdl_h`, stripped) and its lists, the declarations with
/// SDL's export list, the macros with the shim compiled in.
fn runHalf(a: Allocator, io: Io, inputs: Inputs, half: Half) !Outcome {
    const src = inputs.scratch;
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.append(a, inputs.zig);
    try argv.appendSlice(a, switch (half) {
        .declarations => &.{ "build-obj", "-fno-emit-bin" },
        // LLVM as in `build/abi.zig`, which says why.
        .macros => &.{ "test", "-fllvm" },
    });
    try argv.appendSlice(a, &.{ "--cache-dir", try a.print("{s}/cache", .{src}), "-lc" });
    if (half == .macros) {
        try argv.append(a, try a.print("-I{s}/include", .{inputs.sdl}));
        try argv.appendSlice(a, &.{ "-cflags", "-std=c11", "-Wall", "-Wextra", "-Werror", "--" });
        try argv.append(a, try a.print("{s}/src/testing/abi_macros.c", .{src}));
    }
    for ([_][]const u8{ "zplatform", "sdl_h", "sdl_lists" }) |name| try argv.appendSlice(a, &.{ "--dep", name });
    if (half == .declarations) try argv.appendSlice(a, &.{ "--dep", "sdl_dynapi_sym" });
    try argv.append(a, try a.print("-Mroot={s}/src/testing/{s}", .{ src, switch (half) {
        .declarations => "abi.zig",
        .macros => "abi_macros_test.zig",
    } }));
    // The modules it imports, the two that declare externs stripped.
    try argv.appendSlice(a, &.{ "-fstrip", "--dep", "aegis", "--dep", "sdl_target", try a.print("-Mzplatform={s}/src/zplatform.zig", .{src}) });
    try argv.append(a, try a.print("-Maegis={s}", .{inputs.aegis}));
    try argv.append(a, try a.print("-Msdl_target={s}", .{inputs.target}));
    try argv.appendSlice(a, &.{ "-fstrip", try a.print("-Msdl_h={s}", .{inputs.header}) });
    try argv.append(a, try a.print("-Msdl_lists={s}", .{inputs.lists}));
    if (half == .declarations) try argv.append(a, try a.print("-Msdl_dynapi_sym={s}/src/dynapi/SDL_dynapi.sym", .{inputs.sdl}));
    const result = try std.process.run(a, io, .{ .argv = argv.items, .cwd = .{ .path = src } });
    return .{
        .passed = result.term == .exited and result.term.exited == 0,
        .output = try std.mem.concat(a, u8, &.{ result.stdout, result.stderr }),
    };
}

/// The first line of `output` that carries `zplatform ABI` and `name` as a
/// whole word: `SDL_MapRGB` is not named by a line about `SDL_MapRGBA`.
fn naming(output: []const u8, name: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, output, '\n');
    while (lines.next()) |line| {
        if (std.mem.find(u8, line, "zplatform ABI") != null and names(line, name)) return std.mem.trim(u8, line, " \r");
    }
    return null;
}

/// Whether `name` stands in `line` as a whole identifier.
fn names(line: []const u8, name: []const u8) bool {
    var from: usize = 0;
    while (std.mem.findPos(u8, line, from, name)) |at| : (from = at + 1) {
        const before_ok = at == 0 or !isWord(line[at - 1]);
        const end = at + name.len;
        const after_ok = end == line.len or !isWord(line[end]);
        if (before_ok and after_ok) return true;
    }
    return false;
}

fn isWord(byte: u8) bool {
    return std.ascii.isAlphanumeric(byte) or byte == '_';
}

fn tail(text: []const u8, length: usize) []const u8 {
    return if (text.len > length) text[text.len - length ..] else text;
}

/// Copies directory `name` of `from` into `to`, files and directories alike.
fn copyTree(a: Allocator, io: Io, from: []const u8, name: []const u8, to: []const u8) !void {
    var source_root = try Io.Dir.cwd().openDir(io, from, .{});
    defer source_root.close(io);
    var source = try source_root.openDir(io, name, .{ .iterate = true });
    defer source.close(io);
    var target_root = try Io.Dir.cwd().openDir(io, to, .{});
    defer target_root.close(io);
    var target = try target_root.createDirPathOpen(io, name, .{});
    defer target.close(io);
    var walker = try source.walk(a);
    defer walker.deinit();
    while (try walker.next(io)) |entry| switch (entry.kind) {
        .directory => try target.createDirPath(io, entry.path),
        .file => try source.copyFile(entry.path, target, entry.path, io, .{}),
        else => {},
    };
}

test "each mutation names a raw file and changes its text" {
    for (mutations) |mutation| {
        try std.testing.expect(mutation.before.len > 0);
        try std.testing.expect(!std.mem.eql(u8, mutation.before, mutation.after));
        try std.testing.expect(mutation.declaration.len > 0);
    }
}

test "a refusal is a line naming both the check and the declaration" {
    const output = "src/testing/abi.zig:1:1: error: zplatform ABI: `c.pixels.SDL_MapRGB` returns i32\nother\n";
    try std.testing.expectEqualStrings("src/testing/abi.zig:1:1: error: zplatform ABI: `c.pixels.SDL_MapRGB` returns i32", naming(output, "SDL_MapRGB").?);
    try std.testing.expectEqual(null, naming(output, "SDL_MapRGBA"));
    try std.testing.expectEqual(null, naming("zplatform ABI: `c.pixels.SDL_MapRGBA` returns i32\n", "SDL_MapRGB"));
    try std.testing.expectEqual(null, naming("error: SDL_MapRGB\n", "SDL_MapRGB"));
}
