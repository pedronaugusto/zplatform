//! What a build of zplatform tells its sources beyond Zig's target: whether
//! it is for Microsoft's GDK, which nothing in the target tells from plain
//! Windows. `src/target.zig` reads it.
const std = @import("std");

/// The module `sdl_target`, which every module rooted at zplatform's sources
/// imports. This is the one place that says a build is for the GDK. The
/// package itself always passes false, since it does not configure SDL for
/// the GDK; the ABI check passes true to compile the GDK's wrappers.
pub fn module(b: *std.Build, gdk: bool) *std.Build.Module {
    const options = b.addOptions();
    options.addOption(bool, "gdk", gdk);
    return options.createModule();
}
