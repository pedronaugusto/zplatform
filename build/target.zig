//! What a build of zplatform tells its sources beyond Zig's target: whether
//! it is for Microsoft's GDK, which nothing in the target tells from plain
//! Windows. `src/target.zig` reads it.
const std = @import("std");
const sdl_build = @import("sdl.zig");

/// The module `sdl_target`, which every module rooted at zplatform's sources
/// imports. This is the one place that says a build is for the GDK. The
/// package itself always passes false, since it does not configure SDL for
/// the GDK; the ABI check passes true to compile the GDK's wrappers.
pub fn module(b: *std.Build, gdk: bool) *std.Build.Module {
    return told(b, gdk).createModule();
}

fn told(b: *std.Build, gdk: bool) *std.Build.Step.Options {
    const options = b.addOptions();
    options.addOption(bool, "gdk", gdk);
    return options;
}

/// `module` for a zplatform over an SDL this package did not pin, whose headers
/// are in `headers`. The module exists only once their version is found to
/// serve (build/headers.zig), so nothing of zplatform's compiles over one that
/// does not. Nor where `refused` says why nothing can be built here.
pub fn over(b: *std.Build, headers: std.Build.LazyPath, gdk: bool, refused: ?[]const u8) *std.Build.Module {
    const program = b.addExecutable(.{
        .name = "sdl-headers",
        .root_module = b.createModule(.{
            .root_source_file = b.path("build/headers.zig"),
            .target = b.graph.host,
            .optimize = .debug,
        }),
    });
    const run = b.addRunArtifact(program);
    run.addDirectoryArg2(headers, .{});
    run.addArg(b.fmt("{d}.{d}", .{ sdl_build.version.major, sdl_build.version.minor }));
    run.expectExitCode(0);
    run.has_side_effects = true; // the headers may change where their folder does not
    const options = told(b, gdk);
    if (refused) |why| options.step.dependOn(&b.addFail(b.fmt("zplatform: {s}", .{why})).step);
    options.step.dependOn(&run.step);
    return options.createModule();
}
