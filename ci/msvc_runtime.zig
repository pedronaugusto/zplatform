//! Proof that a program built for the msvc ABI and the SDL in it share one C
//! runtime: the static release one, which Zig links on that ABI in every mode.
//!
//!     msvc_runtime <SDL3.lib> <program.exe>...
//!
//! Two runtimes in one program are two heaps, two `errno`s and two sets of open
//! files. Two things would bring a second one in: SDL's objects asking for it,
//! by a library named in an object (`/DEFAULTLIB:`) or a function only the DLL
//! runtime (`__imp_malloc`) or a debug one (`_malloc_dbg`) has; and the program
//! importing a C runtime DLL. Either fails the check. It prints every DLL each
//! program imports.
const std = @import("std");
const Io = std.Io;

/// How the C runtime's DLLs begin, in lower case.
const runtime_dlls = [_][]const u8{ "ucrtbase", "vcruntime", "msvcp", "msvcr", "api-ms-win-crt-" };

/// The names, in lower case, of every C runtime but the static release one.
const other_runtimes = [_][]const u8{ "msvcrt", "msvcrtd", "libcmtd", "ucrt", "ucrtd", "libucrtd", "vcruntime", "vcruntimed", "libvcruntimed", "msvcprt", "msvcprtd", "libcpmtd" };

/// Symbols only an object compiled for another runtime refers to.
const other_symbols = [_][]const u8{ "__imp_malloc", "__imp_free", "__imp__errno", "__imp__beginthreadex", "_malloc_dbg", "_free_dbg", "_CrtDbgReport" };

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    var buffer: [4096]u8 = undefined;
    var stderr = Io.File.stderr().writerStreaming(init.io, &buffer);
    const out = &stderr.interface;
    if (args.len < 3) {
        try out.writeAll("usage: msvc_runtime <SDL3.lib> <program.exe>...\n");
        try out.flush();
        std.process.exit(2);
    }
    const cwd = Io.Dir.cwd();
    var wrong: usize = 0;

    const library = try cwd.readFileAlloc(init.io, args[1], a, .unlimited);
    for (other_symbols) |symbol| if (std.mem.find(u8, library, symbol) != null) {
        wrong += 1;
        try out.print("msvc_runtime: SDL's objects refer to {s}, of another C runtime\n", .{symbol});
    };
    var named: DefaultLibraries = .{ .rest = library };
    while (named.next()) |name| if (otherRuntime(name)) {
        wrong += 1;
        try out.print("msvc_runtime: an object of SDL's asks for {s}, another C runtime\n", .{name});
    };

    for (args[2..]) |path| {
        const program = try cwd.readFileAlloc(init.io, path, a, .unlimited);
        const dlls = try imports(a, program);
        try out.print("msvc_runtime: {s} imports", .{std.Io.Dir.path.basename(path)});
        for (dlls) |dll| try out.print(" {s}", .{dll});
        try out.writeAll("\n");
        for (dlls) |dll| if (runtimeDll(dll)) {
            wrong += 1;
            try out.print("msvc_runtime: {s} is a C runtime of its own\n", .{dll});
        };
    }
    if (wrong == 0) try out.writeAll("msvc_runtime: one C runtime, linked statically\n");
    try out.flush();
    if (wrong != 0) std.process.exit(1);
}

/// The libraries the objects of an archive ask the linker for.
const DefaultLibraries = struct {
    rest: []const u8,

    const directive = "/DEFAULTLIB:";

    fn next(self: *DefaultLibraries) ?[]const u8 {
        const at = std.ascii.findIgnoreCase(self.rest, directive) orelse return null;
        const text = self.rest[at + directive.len ..];
        const start: usize = if (text.len > 0 and text[0] == '"') 1 else 0;
        const end = std.mem.findAnyPos(u8, text, start, "\" \x00") orelse text.len;
        self.rest = text[end..];
        return text[start..end];
    }
};

fn otherRuntime(library: []const u8) bool {
    const name = if (std.ascii.endsWithIgnoreCase(library, ".lib")) library[0 .. library.len - ".lib".len] else library;
    for (other_runtimes) |other| if (std.ascii.eqlIgnoreCase(name, other)) return true;
    return false;
}

fn runtimeDll(dll: []const u8) bool {
    for (runtime_dlls) |prefix| if (std.ascii.startsWithIgnoreCase(dll, prefix)) return true;
    return false;
}

/// The DLLs the Windows program `file` imports, by name.
fn imports(a: std.mem.Allocator, file: []const u8) ![]const []const u8 {
    const program: std.coff.Coff = try .init(file, false);
    if (!program.is_image) return error.NotAProgram;
    const directories = program.getDataDirectories();
    const import = @backingInt(std.coff.IMAGE.DIRECTORY_ENTRY.IMPORT);
    if (directories.len <= import) return error.NoImportDirectory;
    var names: std.ArrayList([]const u8) = .empty;
    var rva = directories[import].virtual_address;
    while (true) : (rva += @sizeOf(std.coff.ImportDirectoryEntry)) {
        const bytes = try loaded(program, rva);
        if (bytes.len < @sizeOf(std.coff.ImportDirectoryEntry)) return error.TruncatedImports;
        const entry = std.mem.bytesToValue(std.coff.ImportDirectoryEntry, bytes[0..@sizeOf(std.coff.ImportDirectoryEntry)]);
        if (entry.name_rva == 0) return names.items;
        const name = try loaded(program, entry.name_rva);
        try names.append(a, name[0 .. std.mem.findScalar(u8, name, 0) orelse return error.TruncatedImports]);
    }
}

/// What `program`'s file holds from the address `rva` to its section's end.
fn loaded(program: std.coff.Coff, rva: u32) ![]const u8 {
    for (program.getSectionHeaders()) |section| {
        if (rva < section.virtual_address or rva - section.virtual_address >= section.size_of_raw_data) continue;
        return program.data[section.pointer_to_raw_data..][0..section.size_of_raw_data][rva - section.virtual_address ..];
    }
    return error.OutsideEverySection;
}

test "a library an object asks for is read quoted or bare, and only another runtime is refused" {
    var libraries: DefaultLibraries = .{ .rest = "\x00 /DEFAULTLIB:\"libcmt.lib\" /defaultlib:MSVCRTD\x00/DEFAULTLIB:uuid.lib" };
    const expected = [_]struct { []const u8, bool }{ .{ "libcmt.lib", false }, .{ "MSVCRTD", true }, .{ "uuid.lib", false } };
    for (expected) |each| {
        const name = libraries.next().?;
        try std.testing.expectEqualStrings(each[0], name);
        try std.testing.expectEqual(each[1], otherRuntime(name));
    }
    try std.testing.expectEqual(null, libraries.next());
}

test "a C runtime DLL is known by its name in any case, and no system DLL is one" {
    for ([_][]const u8{ "VCRUNTIME140.dll", "ucrtbased.dll", "msvcrt.dll", "MSVCP140.dll", "api-ms-win-crt-heap-l1-1-0.dll" }) |dll| try std.testing.expect(runtimeDll(dll));
    for ([_][]const u8{ "KERNEL32.dll", "ntdll.dll", "USER32.dll", "api-ms-win-core-synch-l1-2-0.dll" }) |dll| try std.testing.expect(!runtimeDll(dll));
}
