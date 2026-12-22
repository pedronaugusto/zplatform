//! The check that an options struct answers for every creation property SDL
//! has: each `SDL_PROP_<family>_CREATE_*` constant of the raw layer, which
//! the ABI check compares with SDL's headers, is one the options write or
//! one the test names as left to `props`. So a property a newer SDL adds
//! fails a test until someone decides.

const std = @import("std");
const c = @import("../c.zig");
const Properties = @import("../properties.zig").Properties;
const headless = @import("headless.zig");

/// The families SDL has. One with an options struct is checked by the test
/// file named; the others by none, for the reason given.
const families = [_]struct { []const u8, []const u8 }{
    .{ "SDL_PROP_WINDOW_CREATE_", "video_test.zig" },
    .{ "SDL_PROP_RENDERER_CREATE_", "render_test.zig" },
    .{ "SDL_PROP_TEXTURE_CREATE_", "render_test.zig" },
    .{ "SDL_PROP_GPU_DEVICE_CREATE_", "gpu_test.zig" },
    .{ "SDL_PROP_PROCESS_CREATE_", "process_test.zig" },
    .{ "SDL_PROP_THREAD_CREATE_", "thread.create writes all four" },
    .{ "SDL_PROP_GPU_BUFFER_CREATE_", "in the create-info's own props" },
    .{ "SDL_PROP_GPU_COMPUTEPIPELINE_CREATE_", "in the create-info's own props" },
    .{ "SDL_PROP_GPU_GRAPHICSPIPELINE_CREATE_", "in the create-info's own props" },
    .{ "SDL_PROP_GPU_SAMPLER_CREATE_", "in the create-info's own props" },
    .{ "SDL_PROP_GPU_SHADER_CREATE_", "in the create-info's own props" },
    .{ "SDL_PROP_GPU_TEXTURE_CREATE_", "in the create-info's own props" },
    .{ "SDL_PROP_GPU_TRANSFERBUFFER_CREATE_", "in the create-info's own props" },
};

/// The names of the raw layer's creation properties that start with
/// `prefix`.
fn constantsOf(comptime prefix: []const u8) []const []const u8 {
    @setEvalBranchQuota(2_000_000);
    comptime {
        var found: []const []const u8 = &.{};
        for (c.files) |File| {
            for (@typeInfo(File).@"struct".decl_names) |name| {
                if (std.mem.startsWith(u8, name, prefix) and std.mem.find(u8, name, "_CREATE_") != null) found = found ++ .{name};
            }
        }
        return found;
    }
}

/// The string of the raw layer's constant `name`.
fn valueOf(comptime name: []const u8) [:0]const u8 {
    @setEvalBranchQuota(200_000);
    comptime {
        for (c.files) |File| {
            if (@hasDecl(File, name)) return @field(File, name);
        }
        @compileError("the raw layer declares no " ++ name);
    }
}

/// Fails, naming it, for a creation property of the family `prefix`
/// (`"SDL_PROP_WINDOW_CREATE_"`) that is neither set in `group`, which holds
/// what an options struct with every field given a value of its own writes,
/// nor in `untyped`, the names left to `props`. A name in `untyped` that
/// `group` has, or that SDL does not, fails too.
pub fn expectCovered(comptime prefix: []const u8, group: Properties, comptime untyped: []const []const u8) !void {
    try headless.setUp();
    var wrong: usize = 0;
    const names = comptime constantsOf(prefix);
    comptime if (names.len == 0) @compileError("SDL has no creation property of the family " ++ prefix);
    inline for (names) |name| {
        const listed = comptime for (untyped) |other| {
            if (std.mem.eql(u8, name, other)) break true;
        } else false;
        if (group.has(comptime valueOf(name)) == listed) {
            wrong += 1;
            std.debug.print("{s} is {s}\n", .{ name, if (listed) "written by the options, and listed as left to props" else "neither written by the options nor listed as left to props" });
        }
    }
    // A listed name must be one of SDL's: valueOf refuses any other.
    inline for (untyped) |name| _ = comptime valueOf(name);
    if (wrong != 0) return error.PropertiesNotCovered;
}

/// Fails, naming each, when `group` holds a property that is not in
/// `allowed`: what an options struct writes when only its required fields
/// are set.
pub fn expectOnly(group: Properties, allowed: []const [:0]const u8) !void {
    try headless.setUp();
    var visitor: Visitor = .{ .allowed = allowed };
    try group.enumerate(&visitor);
    if (visitor.others != 0) return error.DefaultsWritten;
}

const Visitor = struct {
    allowed: []const [:0]const u8,
    others: usize = 0,

    pub fn property(self: *Visitor, _: Properties, name: ?[:0]const u8) void {
        const text = name orelse return;
        for (self.allowed) |other| if (std.mem.eql(u8, text, other)) return;
        self.others += 1;
        std.debug.print("{s} is written though its option has its default\n", .{text});
    }
};

test "every creation property SDL has is in a family some test answers for" {
    try headless.setUp();
    var unknown: usize = 0;
    inline for (comptime constantsOf("SDL_PROP_")) |name| {
        const known = comptime for (families) |family| {
            if (std.mem.startsWith(u8, name, family[0])) break true;
        } else false;
        if (!known) {
            unknown += 1;
            std.debug.print("{s} belongs to no family here\n", .{name});
        }
    }
    try std.testing.expectEqual(@as(usize, 0), unknown);
}
