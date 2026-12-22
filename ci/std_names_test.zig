//! Every name of Zig's std that the ledger gives as a raw function's
//! replacement exists. The compiler looks each one up, so a misspelt name,
//! or one a new Zig drops, fails to compile here.

const std = @import("std");
const ledger = @import("ledger.zon");

test "every std name the ledger gives exists" {
    comptime {
        @setEvalBranchQuota(4_000_000);
        for (@typeInfo(@TypeOf(ledger.functions)).@"struct".field_names) |index| {
            const function = @field(ledger.functions, index);
            const Verdict = @TypeOf(function.verdict);
            if (@typeInfo(Verdict) != .@"struct" or !@hasField(Verdict, "raw")) continue;
            if (function.verdict.raw.reason != .std) continue;
            const by = function.verdict.raw.by;
            if (by[0] == '@') continue;
            find(std, by["std.".len..], function.name ++ ": there is no " ++ by);
        }
    }
}

fn find(comptime Namespace: type, comptime path: []const u8, comptime missing: []const u8) void {
    const quoted = std.mem.startsWith(u8, path, "@\"");
    const start = if (quoted) 2 else 0;
    const end = std.mem.findPos(u8, path, start, if (quoted) "\"" else ".") orelse path.len;
    const name = path[start..end];
    if (!@hasDecl(Namespace, name)) @compileError(missing);
    const after = end + @intFromBool(quoted);
    if (after < path.len) find(@field(Namespace, name), path[after + 1 ..], missing);
}
