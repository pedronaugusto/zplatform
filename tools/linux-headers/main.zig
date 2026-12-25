//! Compares third_party/ with the upstreams it is copied from, or copies it anew.
//!
//!   linux-headers check  <repository> <pin>=<directory>...
//!   linux-headers update <repository> <pin>=<directory>...
//!
//! Each pin is a dependency of build.zig.zon, and its directory the unpacked
//! archive. third_party/files.zon says which files are taken from which.
//!
//! `check` also holds to the pinned upstreams what the build takes from files
//! third_party/ does not have: each line of an upstream's build files that
//! build/linux/config.zig quotes, and the glib-mkenums of build/linux/gen.zig,
//! which must write IBus's ibusenumtypes.h as upstream's did.
const std = @import("std");
const config = @import("config");
const gen = @import("gen");
const third_party = @import("third_party");
const Io = std.Io;
const Allocator = std.mem.Allocator;

const list_path = "third_party/files.zon";

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    var buffer: [4096]u8 = undefined;
    var stderr = Io.File.stderr().writerStreaming(io, &buffer);
    const out = &stderr.interface;
    const Command = enum { check, update };
    const command = if (args.len < 3) null else std.meta.stringToEnum(Command, args[1]);
    if (command == null) {
        try out.writeAll("usage: linux-headers check|update <repository> <pin>=<directory>...\n");
        try out.flush();
        std.process.exit(2);
    }

    var repository = try Io.Dir.cwd().openDir(io, args[2], .{});
    defer repository.close(io);
    var upstream: Upstream = .{ .arena = arena, .io = io, .out = out };
    for (args[3..]) |arg| {
        const name, const directory = std.mem.cutScalar(u8, arg, '=') orelse return error.NoPinName;
        try upstream.directories.put(arena, name, directory);
    }
    const source = try repository.readFileAllocOptions(io, list_path, arena, .limited(1 << 20), .of(u8), 0);
    var diagnostics: std.zon.parse.Diagnostics = undefined;
    const projects = third_party.parse(arena, source, &diagnostics) catch |err| {
        if (err == error.ParseZon) {
            try out.print("{f}\n", .{diagnostics.fmt(list_path)});
            try out.flush();
        }
        return err;
    };

    switch (command.?) {
        .check => {
            try compareFiles(&upstream, repository, projects);
            try compareQuotes(&upstream);
            try compareEnumTypes(&upstream);
        },
        .update => try update(&upstream, repository, projects),
    }
    try out.flush();
    if (upstream.wrong != 0) std.process.exit(1);
}

/// The unpacked pins, and what was found wrong.
const Upstream = struct {
    arena: Allocator,
    io: Io,
    out: *Io.Writer,
    /// By pin.
    directories: std.array_hash_map.String([]const u8) = .empty,
    wrong: usize = 0,

    /// The bytes of `path` in `pin`, or null where it has no such file.
    fn read(u: *Upstream, pin: []const u8, path: []const u8) !?[]const u8 {
        const directory = u.directories.get(pin) orelse {
            try u.report("build.zig.zon has no pin {s}", .{pin});
            return null;
        };
        const full = try Io.Dir.path.join(u.arena, &.{ directory, path });
        return Io.Dir.cwd().readFileAlloc(u.io, full, u.arena, .limited(16 << 20)) catch |err| switch (err) {
            error.FileNotFound => null,
            else => return err,
        };
    }

    fn report(u: *Upstream, comptime format: []const u8, args: anytype) !void {
        u.wrong += 1;
        try u.out.print("linux-headers: " ++ format ++ "\n", args);
    }
};

/// Each listed file is the pin's, byte for byte.
fn compareFiles(u: *Upstream, repository: Io.Dir, projects: []const third_party.Project) !void {
    var count: usize = 0;
    for (projects) |project| for (project.pins) |pin| for (pin.files) |file| {
        const theirs = try u.read(pin.name, file.path) orelse {
            try u.report("{s} has no {s}", .{ pin.name, file.path });
            continue;
        };
        const path = try u.arena.print("third_party/{s}/{s}", .{ project.dir, file.path });
        const ours = repository.readFileAlloc(u.io, path, u.arena, .limited(16 << 20)) catch |err| {
            try u.report("{s}: {t}", .{ path, err });
            continue;
        };
        if (!std.mem.eql(u8, ours, theirs)) {
            try u.report("{s} is not the {s} of {s}", .{ path, file.path, pin.name });
            continue;
        }
        count += 1;
    };
    try u.out.print("linux-headers: {d} files are upstream's\n", .{count});
}

/// Each line build/linux/config.zig quotes from an upstream's build files is
/// there, and one it says no pin holds is in none.
fn compareQuotes(u: *Upstream) !void {
    var count: usize = 0;
    for (config.packages) |package| {
        for (package.numbers) |quote| count += try compareQuote(u, package, quote);
        for (package.libraries) |library| for (library.source) |quote| {
            count += try compareQuote(u, package, quote);
        };
    }
    try u.out.print("linux-headers: {d} quoted lines are upstream's\n", .{count});
}

/// The number of lines found as quoted: 1, or 0.
fn compareQuote(u: *Upstream, package: config.Package, quote: config.Quote) !usize {
    const text = for (package.pins) |pin| {
        if (try u.read(pin, quote.file)) |text| break text;
    } else {
        if (quote.pinned) try u.report("no pin of {s} has {s}", .{ package.name, quote.file });
        return 0;
    };
    if (!quote.pinned) {
        try u.report("a pin of {s} has {s}, which build/linux/config.zig says none does", .{ package.name, quote.file });
        return 0;
    }
    var lines = std.mem.splitScalar(u8, text, '\n');
    for (1..quote.line) |_| _ = lines.next();
    if (std.mem.find(u8, lines.next() orelse "", quote.text) == null) {
        try u.report("line {d} of {s}'s {s} is not `{s}`", .{ quote.line, package.name, quote.file, quote.text });
        return 0;
    }
    return 1;
}

/// The IBus release archive holds ibusenumtypes.h as glib-mkenums wrote it,
/// with the template and the headers it was run on (src/Makefile.am).
fn compareEnumTypes(u: *Upstream) !void {
    const makefile = try u.read("ibus", "src/Makefile.am") orelse return u.report("ibus has no src/Makefile.am", .{});
    const template = try u.read("ibus", "src/ibusenumtypes.h.template") orelse return u.report("ibus has no src/ibusenumtypes.h.template", .{});
    const theirs = try u.read("ibus", "src/ibusenumtypes.h") orelse return u.report("ibus has no src/ibusenumtypes.h", .{});
    _, const list = std.mem.cut(u8, makefile, "\nibus_headers =") orelse return u.report("ibus's src/Makefile.am has no ibus_headers", .{});
    const names, _ = std.mem.cut(u8, list, "$(NULL)") orelse return u.report("ibus_headers has no end", .{});
    var files: std.ArrayList(gen.InputFile) = .empty;
    var words = std.mem.tokenizeAny(u8, names, " \t\\\n");
    while (words.next()) |name| {
        const path = try u.arena.print("src/{s}", .{name});
        const contents = try u.read("ibus", path) orelse return u.report("ibus has no {s}", .{path});
        try files.append(u.arena, .{ .path = path, .name = name, .contents = contents });
    }
    if (files.items.len < 30) return u.report("ibus_headers has {d} headers", .{files.items.len});
    const written = try gen.mkenums(u.arena, template, files.items, .{});
    // The rule's two sed commands.
    const functions = try std.mem.replaceOwned(u8, u.arena, written, "i_bus_", "ibus_");
    const ours = try std.mem.replaceOwned(u8, u.arena, functions, "I_TYPE_BUS_", "IBUS_TYPE_");
    if (!std.mem.eql(u8, ours, theirs)) return u.report("build/linux/gen.zig writes ibusenumtypes.h otherwise than upstream", .{});
    try u.out.writeAll("linux-headers: our glib-mkenums writes ibusenumtypes.h as upstream's did\n");
}

/// Copies each listed file from its pin and writes the list with their hashes.
/// It writes nothing when a pin lacks one.
fn update(u: *Upstream, repository: Io.Dir, projects: []const third_party.Project) !void {
    const Copy = struct { path: []const u8, bytes: []const u8 };
    var copies: std.ArrayList(Copy) = .empty;
    const listed = try u.arena.alloc(third_party.Project, projects.len);
    for (listed, projects) |*new_project, project| {
        const pins = try u.arena.alloc(third_party.Pin, project.pins.len);
        for (pins, project.pins) |*new_pin, pin| {
            var files: std.ArrayList(third_party.File) = .empty;
            for (pin.files) |file| {
                const bytes = try u.read(pin.name, file.path) orelse {
                    try u.report("{s} has no {s}: take it out of {s}, or name where it went", .{ pin.name, file.path, list_path });
                    continue;
                };
                const hash = third_party.digest(bytes);
                try files.append(u.arena, .{ .path = file.path, .sha256 = try u.arena.dupe(u8, &hash) });
                try copies.append(u.arena, .{ .path = try u.arena.print("third_party/{s}/{s}", .{ project.dir, file.path }), .bytes = bytes });
            }
            new_pin.* = .{ .name = pin.name, .files = files.items };
        }
        new_project.* = .{ .dir = project.dir, .pins = pins };
    }
    if (u.wrong != 0) return;

    for (copies.items) |copy| {
        try repository.createDirPath(u.io, Io.Dir.path.dirname(copy.path).?);
        try repository.writeFile(u.io, .{ .sub_path = copy.path, .data = copy.bytes });
    }
    var list: Io.Writer.Allocating = .init(u.arena);
    try third_party.render(listed, &list.writer);
    try repository.writeFile(u.io, .{ .sub_path = list_path, .data = list.written() });
    try u.out.print("linux-headers: {d} files copied\n", .{copies.items.len});
}
