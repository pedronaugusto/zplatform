//! What the development checks do about Android on a host: an absence that
//! nobody asked for by name is said, and on a machine that has an NDK it fails.
const std = @import("std");

pub const Answer = enum { check, say, fail };

/// `is_github` is whether GitHub runs the build. Its image of Linux on x86_64
/// owns the checks of Android and has an NDK. Its image for ARM has none.
pub fn answer(has_ndk: bool, is_github: bool, os: std.Target.Os.Tag, arch: std.Target.Cpu.Arch) Answer {
    if (has_ndk) return .check;
    return if (is_github and os == .linux and arch == .x86_64) .fail else .say;
}

test "without an NDK the machine that owns the checks fails, and every other says so" {
    try std.testing.expectEqual(.fail, answer(false, true, .linux, .x86_64));
    try std.testing.expectEqual(.say, answer(false, true, .linux, .aarch64));
    try std.testing.expectEqual(.say, answer(false, true, .macos, .aarch64));
    try std.testing.expectEqual(.say, answer(false, false, .linux, .x86_64));
    try std.testing.expectEqual(.check, answer(true, true, .linux, .x86_64));
    try std.testing.expectEqual(.check, answer(true, false, .macos, .aarch64));
}
