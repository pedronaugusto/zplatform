//! The last step of a program for an iOS device, between Zig's linker and the
//! signature. It knows nothing of SDL.
const std = @import("std");

/// The file of `program` with segments of whole memory pages, which is what to
/// sign for an iOS device: iOS starts no other, and Zig's linker leaves them
/// short (`ios/pages.zig`). So do Zig 0.17.1 and its master of 2027-01-02. For
/// any other target, the simulator and macOS too, it is the file as linked.
/// `package` is zplatform's own builder.
pub fn wholePages(package: *std.Build, program: *std.Build.Step.Compile) std.Build.LazyPath {
    if (!isDevice(program.rootModuleTarget())) return program.getEmittedBin();
    const b = program.step.owner;
    const run = b.addRunArtifact(tool(package));
    run.addArtifactArg2(program, .{});
    return run.addOutputFileArg2(program.name, .{});
}

/// Two checks of `program`, linked for an iOS device: what `wholePages` makes of
/// it ends every segment on a page, and what the linker made does not. The
/// second fails once a Zig links whole pages, and says that the step can go.
pub fn checkPages(package: *std.Build, program: *std.Build.Step.Compile, step: *std.Build.Step) void {
    const b = program.step.owner;
    const made = b.addRunArtifact(tool(package));
    made.addArg("--check");
    made.addFileArg2(wholePages(package, program), .{});
    const needed = b.addRunArtifact(tool(package));
    needed.addArg("--needed");
    needed.addArtifactArg2(program, .{});
    for ([_]*std.Build.Step.Run{ made, needed }) |run| {
        run.expectExitCode(0);
        step.dependOn(&run.step);
    }
}

/// Whether `target` is an iPhone's or an iPad's own, and not the simulator's.
pub fn isDevice(target: std.Target) bool {
    return target.os.tag == .ios and target.abi != .simulator;
}

/// The tests of the program behind both.
pub fn pagesTests(package: *std.Build) *std.Build.Step.Compile {
    return package.addTest(.{ .name = "ios-pages-tests", .root_module = tool(package).root_module });
}

fn tool(package: *std.Build) *std.Build.Step.Compile {
    return package.addExecutable(.{
        .name = "ios-pages",
        .root_module = package.createModule(.{
            .root_source_file = package.path("build/ios/pages.zig"),
            .target = package.graph.host,
            .optimize = .safe,
        }),
    });
}
