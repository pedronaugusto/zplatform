//! The ABI check of what SDL's headers declare for one platform alone, which
//! no target of this package shows: Android's functions and constants, iOS's
//! and the GDK's, against the raw layer. `build/abi.zig` builds it once for
//! each, over SDL's headers translated with that platform's define set on a
//! target Zig has headers for, since the declarations need nothing of the
//! platform's SDK. `sdl_lists` names what the headers put behind the define,
//! so nothing here lists what to check.
//!
//! Decided while it compiles, as `abi.zig` is: an object, never linked.

const zplatform = @import("zplatform");
const c = zplatform.c;
const h = @import("sdl_h");
const lists = @import("sdl_lists");
const compare = @import("abi_compare.zig");
const shape = @import("abi_shape.zig");

const assertPinned = shape.assertPinned;
const fail = shape.fail;
const fileName = shape.fileName;

/// What the platform has: the names behind its define.
const only = @field(lists.platform_only, lists.platform);

comptime {
    @setEvalBranchQuota(shape.quota);
    assertPinned();
    if (only.functions.len == 0) fail("SDL's headers declare no function behind `#ifdef " ++ lists.platform ++ "`");
    for (only.functions) |name| {
        const F = fileOf(name);
        const what = "`c." ++ fileName(F) ++ "." ++ name ++ "` (" ++ lists.platform ++ ")";
        const Ours = @TypeOf(@field(F, name));
        if (@typeInfo(Ours) != .@"fn") fail(what ++ " is no function");
        compare.sameFn(what, Ours, @TypeOf(@field(h, name)), true, compare.vaListParams(name));
    }
    for (only.constants) |name| {
        const F = fileOf(name);
        const what = "`c." ++ fileName(F) ++ "." ++ name ++ "` (" ++ lists.platform ++ ")";
        compare.sameConstant(what, @field(F, name), @field(h, name));
    }
}

/// The raw file that declares `name`, which the translated header must show:
/// a define that does not work would leave nothing to compare.
fn fileOf(comptime name: []const u8) type {
    if (!@hasDecl(h, name)) fail("the header translated with " ++ lists.platform ++ " does not declare `" ++ name ++ "`");
    if (@hasDecl(lists.untranslated, name)) fail("translate-c could not render `" ++ name ++ "`, so nothing compares it");
    for (c.files) |F| if (@hasDecl(F, name)) return F;
    fail("zplatform.c does not declare `" ++ name ++ "`, which SDL's headers declare for " ++ lists.platform);
}
