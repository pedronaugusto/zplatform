const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const cpu_info = @import("cpu_info.zig");
const hints = @import("hints.zig");
const init = @import("init.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

/// Each feature, by the name `SDL_HINT_CPU_FEATURE_MASK` has for it.
const features = .{
    .{ "altivec", cpu_info.hasAltiVec },
    .{ "mmx", cpu_info.hasMmx },
    .{ "sse", cpu_info.hasSse },
    .{ "sse2", cpu_info.hasSse2 },
    .{ "sse3", cpu_info.hasSse3 },
    .{ "sse41", cpu_info.hasSse41 },
    .{ "sse42", cpu_info.hasSse42 },
    .{ "avx", cpu_info.hasAvx },
    .{ "avx2", cpu_info.hasAvx2 },
    .{ "avx512f", cpu_info.hasAvx512F },
    .{ "arm-simd", cpu_info.hasArmSimd },
    .{ "neon", cpu_info.hasNeon },
    .{ "lsx", cpu_info.hasLsx },
    .{ "lasx", cpu_info.hasLasx },
};

/// What each function in `features` answers.
fn answers() [features.len]bool {
    var found: [features.len]bool = undefined;
    inline for (features, 0..) |feature, index| found[index] = feature[1]();
    return found;
}

/// Has SDL find the features again, with the hint at `mask`. It quits SDL,
/// which drops every hint.
fn findAgain(mask: ?[:0]const u8) !void {
    init.quit();
    try headless.applyHints();
    if (mask) |text| try hints.set(c.hints.SDL_HINT_CPU_FEATURE_MASK, text, .{ .priority = .override });
}

// A feature the machine lacks reads false whatever its function asks for, so
// this proves only the functions of those it has.
test "each feature the machine has answers to its own name, and the hint turns none on" {
    try headless.setUp();
    try findAgain(null);
    defer findAgain(null) catch {};
    const native = answers();
    inline for (features, 0..) |feature, only| {
        try findAgain("-all,+" ++ feature[0]);
        for (answers(), native, 0..) |has, machine_has, index| {
            errdefer std.debug.print("feature {d} with only {s} left on\n", .{ index, feature[0] });
            try expectEqual(index == only and machine_has, has);
        }
    }
    try findAgain(null);
    try expectEqual(native, answers());
}

test "the machine has the features this test was compiled for, and none of another architecture" {
    try headless.setUp();
    switch (comptime builtin.target.cpu.arch.family()) {
        .x86 => {
            inline for (.{
                .{ .mmx, cpu_info.hasMmx },
                .{ .sse, cpu_info.hasSse },
                .{ .sse2, cpu_info.hasSse2 },
                .{ .sse3, cpu_info.hasSse3 },
                .{ .sse4_1, cpu_info.hasSse41 },
                .{ .sse4_2, cpu_info.hasSse42 },
                .{ .avx, cpu_info.hasAvx },
                .{ .avx2, cpu_info.hasAvx2 },
                .{ .avx512f, cpu_info.hasAvx512F },
            }) |feature| {
                if (comptime builtin.target.cpu.has(.x86, feature[0])) try expect(feature[1]());
            }
            try expect(!cpu_info.hasNeon() and !cpu_info.hasArmSimd());
        },
        .aarch64 => {
            try expect(cpu_info.hasNeon() and cpu_info.hasArmSimd());
            try expect(!cpu_info.hasMmx() and !cpu_info.hasSse2() and !cpu_info.hasAvx2());
        },
        else => {},
    }
    try expect(!cpu_info.hasAltiVec() and !cpu_info.hasLsx() and !cpu_info.hasLasx());
}

test "the SIMD alignment is that of the widest feature the machine has" {
    try headless.setUp();
    try findAgain(null);
    const widest: usize = if (cpu_info.hasAvx512F()) 64 else if (cpu_info.hasAvx()) 32 else 16;
    try expectEqual(widest, cpu_info.getSimdAlignment());
    // The hint turns features off, and leaves the alignment as it is.
    try findAgain("-all");
    defer findAgain(null) catch {};
    try expect(!cpu_info.hasSse2() and !cpu_info.hasNeon());
    try expectEqual(widest, cpu_info.getSimdAlignment());
}

test "the cores, the memory and the page size agree with std's" {
    try headless.setUp();
    const cores = cpu_info.getNumLogicalCores();
    try expect(cores >= 1);
    // std leaves out, on Linux, the cores this process may not use.
    const usable = try std.Thread.getCpuCount();
    try expect(@as(usize, @intCast(cores)) >= usable);

    const mib = 1024 * 1024;
    const std_ram: i64 = @intCast((try std.process.totalSystemMemory()) / mib);
    const ram: i64 = cpu_info.getSystemRam() orelse return error.TestUnexpectedResult;
    // Each asks the system its own way: they may differ by what it reserves.
    try expect(@abs(ram - std_ram) <= 64);

    try expectEqual(std.heap.pageSize(), @as(usize, @intCast(cpu_info.getSystemPageSize().?)));
}

test "the cache line is a power of two, or unknown" {
    try headless.setUp();
    try expectEqual(@as(c_int, 128), cpu_info.cache_line_size);
    const line = cpu_info.getCacheLineSize() orelse return;
    try expect(line >= 16 and std.math.isPowerOfTwo(line));
    // SDL has no way to ask these machines, and answers its constant.
    if (comptime builtin.target.cpu.arch == .aarch64 and builtin.target.os.tag != .linux) {
        try expectEqual(cpu_info.cache_line_size, line);
    }
}
