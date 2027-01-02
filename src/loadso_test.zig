const std = @import("std");
const builtin = @import("builtin");
const err = @import("error.zig");
const loadso = @import("loadso.zig");
const target = @import("target.zig");
const headless = @import("testing/headless.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

const SharedObject = loadso.SharedObject;

/// C's `abs`, which every system library below exports.
const Abs = *const fn (c_int) callconv(.c) c_int;

/// The C library each system ships, which every program has loaded already.
const c_library: [:0]const u8 = switch (builtin.target.os.tag) {
    .windows => "msvcrt.dll",
    .macos, .ios => "/usr/lib/libSystem.B.dylib",
    else => if (target.android) "libc.so" else "libc.so.6",
};

/// A program linked statically against musl has no loader to load with.
const has_loader = !target.linux or builtin.target.abi.isGnu();

test "a system library loads, and a function in it runs" {
    try headless.setUp();
    if (!has_loader) return error.SkipZigTest;
    const library = try loadso.load(c_library);
    defer library.unload();
    const abs = try library.loadFunction(Abs, "abs");
    try expectEqual(@as(c_int, 41), abs(-41));
    // The same symbol is the same address.
    try expectEqual(abs, try library.loadFunction(Abs, "abs"));
}

test "a symbol that is not there fails, and names it" {
    try headless.setUp();
    if (!has_loader) return error.SkipZigTest;
    const library = try loadso.load(c_library);
    defer library.unload();
    try expectError(error.SdlFailed, library.loadFunction(Abs, "zplatform_no_such_symbol"));
    try expect(std.mem.find(u8, err.lastError(), "zplatform_no_such_symbol") != null);
}

test "a library that is not there fails, and names it" {
    try headless.setUp();
    try expectError(error.SdlFailed, loadso.load("zplatform-no-such-library"));
    try expect(std.mem.find(u8, err.lastError(), "zplatform-no-such-library") != null);
}

test "a second load is the same library, and works after the first unload" {
    try headless.setUp();
    // The C library stays loaded whatever happens, so this does not show
    // that the last unload unmaps one.
    if (!has_loader) return error.SkipZigTest;
    const first = try loadso.load(c_library);
    const second = try loadso.load(c_library);
    try expectEqual(first, second);
    first.unload();
    defer second.unload();
    const abs = try second.loadFunction(Abs, "abs");
    try expectEqual(@as(c_int, 7), abs(-7));
}

test "a library's handle is SDL's pointer" {
    try headless.setUp();
    try expectEqual(@as(?*SharedObject, null), SharedObject.fromRawOptional(null));
    if (!has_loader) return error.SkipZigTest;
    const library = try loadso.load(c_library);
    defer library.unload();
    try expectEqual(library, SharedObject.fromRaw(library.toRaw()));
    try expectEqual(@as(?*SharedObject, library), SharedObject.fromRawOptional(library.toRaw()));
}
