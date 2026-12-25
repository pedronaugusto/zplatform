//! `bay dev linux-config`: writes docs/linux-config.md, which is
//! build/linux/config.zig beside the commands of SDL's CMake that set each key.
//! build/linux/config_test.zig fails while the page is not what this writes, so
//! an SDL update that sets a key otherwise shows as a difference to read.
//!
//!   page <SDL's source> <output>
//!
//! Development only: a consumer's build does not run this file.
const std = @import("std");
const config = @import("config.zig");
const headers = @import("headers.zig");
const scan = @import("scan.zig");
const Writer = std.Io.Writer;

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    var sdl = try std.Io.Dir.cwd().openDir(init.io, args[1], .{});
    defer sdl.close(init.io);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[2], .data = try render(arena, init.io, sdl) });
}

pub fn template(arena: std.mem.Allocator, io: std.Io, sdl: std.Io.Dir) ![]const u8 {
    return sdl.readFileAlloc(io, "include/build_config/SDL_build_config.h.cmake", arena, .limited(1 << 20));
}

pub fn render(arena: std.mem.Allocator, io: std.Io, sdl: std.Io.Dir) ![]const u8 {
    const commands = try scan.read(arena, io, sdl);
    var out: Writer.Allocating = .init(arena);
    const w = &out.writer;
    try w.writeAll(@embedFile("linux-config.md.in"));
    for (try scan.keys(arena, try template(arena, io, sdl))) |key| {
        const g = config.find(key) orelse return error.KeyWithoutRow;
        try w.print("| `{s}` | {f} | {f} | ", .{ key, Cell{ .group = g, .musl = false }, Cell{ .group = g, .musl = true } });
        switch (g.how) {
            .package => |names| {
                try w.writeAll("package ");
                for (names, 0..) |name, i| try w.print("{s}{s}", .{ if (i == 0) "" else ", ", name });
            },
            .other_platform => try w.writeAll("other platform"),
            else => try w.writeAll(@tagName(g.how)),
        }
        try w.writeAll(" | ");
        var first = true;
        try writeSites(w, &first, try scan.sites(arena, commands, key));
        if (g.how == .probe) for (g.how.probe) |name| try writeSites(w, &first, try scan.sites(arena, commands, name));
        try w.print(" | {s} |\n", .{g.why});
    }

    try w.writeAll(
        \\
        \\## SDL's CMake files
        \\
        \\The CRC-32 of each file's commands, without comments and layout. It changes
        \\when an option's default or a variable between two rows does, though no row
        \\shows it. The files' own changes then say whether a row must follow.
        \\
        \\| File | CRC-32 |
        \\|---|---|
        \\
    );
    for (scan.files) |file| try w.print("| `{s}` | `{x:0>8}` |\n", .{ file, scan.digest(commands, file) });

    try w.writeAll(
        \\
        \\## The packages
        \\
        \\The release `tools/linux-headers/build.zig.zon` pins, and the lines of its build
        \\files that give each soname, which the comparison with upstream finds there
        \\([testing.md](testing.md#the-linux-headers)). A line marked * is not in the pin,
        \\which holds only a part of the release: it was read at the same tag, and nothing
        \\reads it again.
        \\
        \\| Package | Release | Soname | From |
        \\|---|---|---|---|
        \\
    );
    for (config.packages) |p| {
        if (p.libraries.len == 0) try w.print("| {s} | {s} | - | - |\n", .{ p.name, p.version });
        for (p.libraries) |l| {
            try w.print("| {s} | {s} | `{s}` | ", .{ p.name, p.version, l.soname });
            for (l.source, 0..) |q, i| {
                try w.print("{s}{s}:{d}{s} `{s}`", .{ if (i == 0) "" else "; ", q.file, q.line, if (q.pinned) "" else "*", q.text });
            }
            try w.writeAll(" |\n");
        }
    }
    try headers.render(w);
    return out.written();
}

fn writeSites(w: *Writer, first: *bool, sites: []const scan.Site) !void {
    for (sites) |site| {
        if (!first.*) try w.writeAll("; ");
        first.* = false;
        try writeCommand(w, site.command, std.math.maxInt(usize));
        const word = site.word orelse continue;
        try w.writeAll(", with a word from ");
        // The list's name, and not its hundred words.
        try writeCommand(w, word, 2);
    }
}

fn writeCommand(w: *Writer, c: *const scan.Command, most: usize) !void {
    try w.print("`{s}({f})`", .{ c.name, Args{ .command = c, .most = most } });
    for (c.within, 0..) |block, i| {
        try w.writeAll(if (i == 0) " in " else ", ");
        if (std.mem.eql(u8, block.name, "else")) {
            try w.print("else of `if({f})`", .{Args{ .command = block.opening.? }});
        } else if (std.mem.eql(u8, block.name, "macro") or std.mem.eql(u8, block.name, "function")) {
            try w.print("`{s}({s})`", .{ block.name, block.args[0].text });
        } else {
            try w.print("`{s}({f})`", .{ block.name, Args{ .command = block } });
        }
    }
}

/// A command's arguments on one line, with `...` for a long one, such as a C
/// program, and for those after the first `most`.
const Args = struct {
    command: *const scan.Command,
    most: usize = std.math.maxInt(usize),

    pub fn format(a: Args, w: *Writer) !void {
        var after_open = true;
        for (a.command.args, 0..) |arg, i| {
            const text = if (arg.text.len > 80 or std.mem.findScalar(u8, arg.text, '\n') != null) "..." else arg.text;
            if (!after_open and !std.mem.eql(u8, text, ")")) try w.writeByte(' ');
            if (i == a.most) return w.writeAll("...");
            for (text) |c| {
                // It would end the table's cell.
                if (c == '|') try w.writeByte('\\');
                try w.writeByte(c);
            }
            after_open = std.mem.eql(u8, text, "(");
        }
    }
};

/// The value on glibc or musl, and where it depends on more than that.
const Cell = struct {
    group: config.Group,
    musl: bool,

    pub fn format(c: Cell, w: *Writer) !void {
        const g = c.group;
        const here = switch (g.when) {
            .gnu, .glibc => !c.musl,
            else => true,
        };
        if (!here or g.value == .off or g.value == .empty) return w.writeAll("-");
        switch (g.value) {
            .on => try w.writeAll("1"),
            .int => |int| try w.print("{d}", .{int}),
            .string => |text| try w.print("`{s}`", .{text}),
            .off, .empty => unreachable,
        }
        switch (g.when) {
            .always, .gnu => {},
            .glibc, .glibc_or_musl => |minor| if (!c.musl) try w.print(" from 2.{d}", .{minor}),
            .musl_or_glibc_before => |minor| if (!c.musl) try w.print(" before 2.{d}", .{minor}),
            .not_x86 => try w.writeAll(" on aarch64"),
            .not_arm => try w.writeAll(" on x86_64"),
        }
    }
};
