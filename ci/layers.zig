//! Production source layers, lowest first. Every production source has one
//! place; test code (src/tests.zig, src/testing/) is in no layer.
const gantry = @import("gantry");

pub const layers: []const gantry.rules.Layer = &.{
    // SDL exactly: one file per header, and the namespace that lists them.
    .{ .name = "raw layer", .patterns = &.{ "src/c/**", "src/c.zig" } },
    // The Zig API over it: every other source under src/ but the root.
    .{ .name = "API", .patterns = &.{
        "src/[a-bd-yA-Z]*.zig",
        "src/c?*.zig",
        "src/[a-bd-yA-Z]*/**",
        "src/c?*/**",
    } },
    .{ .name = "root", .patterns = &.{"src/zplatform.zig"} },
};

pub const entries: []const []const u8 = &.{"src/zplatform.zig"};

pub const modules: []const gantry.NamedModule = &.{};

pub const references: []const gantry.rules.ReferenceRule = &.{
    .{ .name = "named dependencies", .unresolved_only = true, .except_targets = &.{
        "aegis",
        "builtin",
        "sdl_h",
        "sdl_lists",
        "sdl_target",
        "shakedown",
        "std",
        "zplatform",
    } },
    .{ .name = "source siblings", .suffix = ".zig", .relative = true, .except_targets = &.{"src/**"} },
};

pub const required = [_][]const u8{
    "src/c.zig",
    "src/zplatform.zig",
    "src/tests.zig",
};
