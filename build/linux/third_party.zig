//! What third_party/files.zon says: the upstream files SDL's Linux build reads,
//! by project and by the pin each comes from. build/linux.zig compiles the list
//! in, for the files its generators find by directory. The programs that check
//! and update the files read it at run time: build/linux/third_party_test.zig,
//! which holds third_party/ to it, and tools/linux-headers, which compares the
//! files with upstream's and copies them.
const std = @import("std");

/// The files of one project, in third_party/<dir>.
pub const Project = struct {
    dir: []const u8,
    pins: []const Pin,
};

/// The files taken from one pin of tools/linux-headers/build.zig.zon.
pub const Pin = struct {
    name: []const u8,
    files: []const File,
};

pub const File = struct {
    /// In the upstream tree, and the same under the project's directory.
    path: []const u8,
    /// The SHA-256 of its bytes, in lower-case hex.
    sha256: []const u8,
};

pub const Digest = [64]u8;

/// The SHA-256 of `bytes`, as `File.sha256` has it.
pub fn digest(bytes: []const u8) Digest {
    var hash: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &hash, .{});
    return std.fmt.bytesToHex(hash, .lower);
}

/// The list in `source`, the text of files.zon. One that is no list says where
/// on standard error.
pub fn parse(arena: std.mem.Allocator, source: [:0]const u8) ![]const Project {
    var diagnostics: std.zon.parse.Diagnostics = undefined;
    return std.zon.parse.fromSlice([]const Project, .{
        .gpa = arena,
        .arena = arena,
        .source = source,
        .diagnostics = &diagnostics,
    }) catch |err| {
        if (err == error.ParseZon) std.debug.print("{f}\n", .{diagnostics.fmt("third_party/files.zon")});
        return err;
    };
}

/// Writes `projects` as files.zon has them, `zig fmt`'s layout.
pub fn render(projects: []const Project, w: *std.Io.Writer) std.Io.Writer.Error!void {
    try w.writeAll(
        \\// The upstream files this folder carries: each project's directory, the pins of
        \\// tools/linux-headers/build.zig.zon its files come from, and for each file its
        \\// path in the upstream tree and its SHA-256. build/linux/third_party.zig says who
        \\// reads this list. `zig build update` in tools/linux-headers writes the hashes.
        \\.{
        \\
    );
    for (projects) |project| {
        try w.print("    .{{\n        .dir = \"{s}\",\n        .pins = .{{\n", .{project.dir});
        for (project.pins) |pin| {
            try w.print("            .{{\n                .name = \"{s}\",\n                .files = .{{\n", .{pin.name});
            for (pin.files) |file| {
                try w.print("                    .{{ .path = \"{s}\", .sha256 = \"{s}\" }},\n", .{ file.path, file.sha256 });
            }
            try w.writeAll("                },\n            },\n");
        }
        try w.writeAll("        },\n    },\n");
    }
    try w.writeAll("}\n");
}
