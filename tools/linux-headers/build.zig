//! The upstreams of third_party/, the files of other projects that zplatform's
//! Linux build reads. They are pinned here and not in zplatform's own manifest,
//! so nothing that builds or depends on zplatform fetches one.
//!
//!   zig build check    compares third_party/ with upstream, byte for byte
//!   zig build update   copies the files third_party/files.zon lists from upstream
//!
//! Each fetches every pin.
const std = @import("std");

pub fn build(b: *std.Build) void {
    const module = b.createModule(.{
        .root_source_file = b.path("main.zig"),
        .target = b.graph.host,
        .optimize = .debug,
    });
    for ([_][]const u8{ "config", "gen", "third_party" }) |name| {
        module.addAnonymousImport(name, .{ .root_source_file = b.path(b.fmt("../../build/linux/{s}.zig", .{name})) });
    }
    const program = b.addExecutable(.{ .name = "linux-headers", .root_module = module });

    for ([_][2][]const u8{
        .{ "check", "Compare third_party/ with upstream, byte for byte, and what build/linux/config.zig quotes from upstream's build files" },
        .{ "update", "Copy the files third_party/files.zon lists from upstream, and write their hashes there" },
    }) |command| {
        const run = b.addRunArtifact(program);
        run.addArg(command[0]);
        // The repository, whose files the build does not see.
        run.addDirectoryArg2(b.path("../.."), .{});
        run.has_side_effects = true;
        for (b.available_deps) |pin| {
            run.addDirectoryArg2(b.dependency(pin[0], .{}).path("."), .{ .prefix = b.fmt("{s}=", .{pin[0]}) });
        }
        b.step(command[0], command[1]).dependOn(&run.step);
    }
}
