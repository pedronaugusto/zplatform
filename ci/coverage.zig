//! The coverage check: every function SDL exports is accounted for in
//! `ci/ledger.zon`, and what the ledger says SDL's headers say is what they say.
//!
//! Run from the repository root:
//!
//!     zig run --dep harvest -Mroot=ci/coverage.zig -Mharvest=tools/harvest.zig -- [sdl tree]
//!
//! With no argument, the SDL tree is `zig-pkg/<hash>`, the hash being the `sdl`
//! dependency's in `build.zig.zon`. The check refuses, naming the entry:
//!
//! - an exported name with no entry, or an entry that names no export;
//! - entries out of order or repeated;
//! - a derived field (`header`, `thread`, `rule`, `frees`, `borrowed`,
//!   `since`) that differs from a fresh harvest of the tree, or is missing;
//! - a verdict outside the closed set: `.open`, `.wrapped`,
//!   `.{ .raw = .{ .reason = .std | .superseded | .platform, .text = "..." } }`,
//!   `.{ .exempt = "..." }`, the texts non-empty;
//! - an untagged function without a thread assignment (`.family`, or
//!   `.thread_assigned` with non-empty `.evidence`), and an assignment on a
//!   function SDL tags itself;
//! - a family no function uses, or one without evidence;
//! - a `wrapped` verdict that nothing in the API layer calls: no
//!   `c.<header>.SDL_Name` appears in the API's sources (`src/**/*.zig` but
//!   `src/c/`, `src/c.zig`, `src/testing/`, `src/tests.zig` and the
//!   `*_test.zig` files);
//! - a reference to a main-class function (SDL's `.main`, or assigned
//!   `.main` itself or by its family) in an API source with no call
//!   `thread_class.main()` before it in the innermost function around it.
//!
//! The last two are lexical: they read tokens, not types, so a call through
//! an alias of `c` or of the function escapes them, which BINDING.md's
//! naming rule rules out.
//!
//! On success it prints one line, the tally. A `platform` raw verdict counts as
//! open, not done: those functions are still to be wrapped for the engine's
//! mobile targets.
const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const Ast = std.zig.Ast;
const Zoir = std.zig.Zoir;
const harvest = @import("harvest");

const ledger_path = "ci/ledger.zon";

/// The classes an untagged function can be assigned, from reading SDL's source.
pub const Assigned = enum {
    /// Main thread only.
    main,
    /// Any thread, concurrently.
    any,
    /// Bound to one object: its creating or acquiring thread, or one thread
    /// at a time per object.
    object,
    /// Not safe against any concurrent SDL call touching the same state.
    unsafe,
};

pub const Reason = enum { std, superseded, platform };

pub const Verdict = union(enum) {
    open,
    wrapped,
    raw: struct { reason: Reason, text: []const u8 },
    exempt: []const u8,
};

const Family = struct {
    name: []const u8,
    thread: Assigned,
    evidence: []const u8,
    line: u32,
    used: bool = false,
};

const Entry = struct {
    name: []const u8,
    line: u32,
    header: ?[]const u8 = null,
    thread: ?harvest.Thread = null,
    rule: ?[]const u8 = null,
    frees: ?bool = null,
    borrowed: ?bool = null,
    since: ?[]const u8 = null,
    family: ?[]const u8 = null,
    thread_assigned: ?Assigned = null,
    evidence: ?[]const u8 = null,
    verdict: ?Verdict = null,
    /// Already refused while reading; listed, but not checked further.
    refused: bool = false,
};

/// What a run found.
pub const Report = struct {
    problems: u32 = 0,
    names: u32 = 0,
    wrapped: u32 = 0,
    raw_std: u32 = 0,
    raw_superseded: u32 = 0,
    raw_platform: u32 = 0,
    open: u32 = 0,
    exempt: u32 = 0,
    thread: std.EnumArray(harvest.Thread, u32) = .initFill(0),
    assigned: std.EnumArray(Assigned, u32) = .initFill(0),

    pub fn printTally(r: Report, w: *Io.Writer) !void {
        try w.print("coverage: {d} names: done {d} (wrapped {d}, raw std {d}, raw superseded {d}), open {d} (of which raw platform {d}), exempt {d}; " ++
            "thread: main {d}, any {d}, conditional {d}, untagged {d} (assigned main {d}, any {d}, object {d}, unsafe {d})\n", .{
            r.names,               r.wrapped + r.raw_std + r.raw_superseded, r.wrapped,                  r.raw_std,
            r.raw_superseded,      r.open + r.raw_platform,                  r.raw_platform,             r.exempt,
            r.thread.get(.main),   r.thread.get(.any),                       r.thread.get(.conditional), r.thread.get(.untagged),
            r.assigned.get(.main), r.assigned.get(.any),                     r.assigned.get(.object),    r.assigned.get(.unsafe),
        });
    }
};

/// One source file of the API layer, by its path from the repository root.
pub const Source = struct { path: []const u8, text: [:0]const u8 };

/// One `c.<header>.SDL_Name` in an API source.
const Reference = struct {
    path: []const u8,
    line: u32,
    /// The innermost function around it, or null at container level.
    function: ?[]const u8,
    /// Whether `thread_class.main()` comes before it in that function.
    after_main: bool,
};

const References = std.StringHashMapUnmanaged(std.ArrayList(Reference));

/// Checks `source` (the ledger's text) against `functions` (a harvest) and
/// `sources` (the API layer's files), writing each problem to `out` as
/// `ci/ledger.zon:LINE: NAME: what`.
pub fn check(a: Allocator, source: [:0]const u8, functions: []const harvest.Function, sources: []const Source, out: *Io.Writer) !Report {
    var report: Report = .{};
    var ctx: Context = .{ .a = a, .out = out, .report = &report, .ast = undefined, .zoir = undefined };
    ctx.ast = try Ast.parse(a, source, .{ .mode = .zon });
    if (ctx.ast.errors.len != 0) {
        for (ctx.ast.errors) |e| {
            const loc = ctx.ast.tokenLocation(0, e.token);
            try ctx.problemAt(@intCast(loc.line + 1), "(syntax)", "the ledger does not parse as ZON", .{});
        }
        return report;
    }
    ctx.zoir = try std.zig.ZonGen.generate(a, ctx.ast, .{});
    if (ctx.zoir.hasCompileErrors()) {
        for (ctx.zoir.compile_errors) |e| {
            const line = if (e.token.unwrap()) |t| ctx.ast.tokenLocation(0, t).line + 1 else 0;
            try ctx.problemAt(@intCast(line), "(syntax)", "{s}", .{e.msg.get(&ctx.zoir)});
        }
        return report;
    }

    var families: std.StringArrayHashMapUnmanaged(Family) = .empty;
    var entries: std.ArrayList(Entry) = .empty;
    try ctx.readRoot(&families, &entries);
    if (report.problems != 0 and entries.items.len == 0) return report;

    // Order, and every name once.
    for (entries.items[1..], entries.items[0..entries.items.len -| 1]) |e, prev| {
        switch (std.mem.order(u8, prev.name, e.name)) {
            .lt => {},
            .eq => try ctx.problemAt(e.line, e.name, "listed twice", .{}),
            .gt => try ctx.problemAt(e.line, e.name, "out of order: entries are sorted by name, and this one follows {s}", .{prev.name}),
        }
    }

    var references: References = .empty;
    for (sources) |file| try ctx.scan(file, &references);

    var by_name: std.StringHashMapUnmanaged(*const harvest.Function) = .empty;
    for (functions) |*f| try by_name.put(a, f.name, f);
    var listed: std.StringHashMapUnmanaged(void) = .empty;
    for (entries.items) |*e| {
        try listed.put(a, e.name, {});
        if (e.refused) continue;
        const f = by_name.get(e.name) orelse {
            try ctx.problemAt(e.line, e.name, "no such exported function in SDL_dynapi.sym", .{});
            continue;
        };
        try ctx.checkEntry(e, f, &families);
        try ctx.checkCallers(e, f, &families, references.get(e.name));
    }
    for (functions) |f| {
        if (!listed.contains(f.name)) try ctx.problemAt(0, f.name, "exported by SDL (SDL_dynapi.sym) but has no ledger entry", .{});
    }
    var it = families.iterator();
    while (it.next()) |kv| {
        if (!kv.value_ptr.used) try ctx.problemAt(kv.value_ptr.line, kv.value_ptr.name, "family is used by no function", .{});
    }
    return report;
}

const Context = struct {
    a: Allocator,
    out: *Io.Writer,
    report: *Report,
    ast: Ast,
    zoir: Zoir,

    fn problemAt(ctx: *Context, line: u32, name: []const u8, comptime fmt: []const u8, args: anytype) !void {
        ctx.report.problems += 1;
        if (line != 0) try ctx.out.print("{s}:{d}: ", .{ ledger_path, line }) else try ctx.out.print("{s}: ", .{ledger_path});
        try ctx.out.print("{s}: " ++ fmt ++ "\n", .{name} ++ args);
    }

    fn lineOf(ctx: *Context, node: Zoir.Node.Index) u32 {
        const ast_node = node.getAstNode(&ctx.zoir);
        return @intCast(ctx.ast.tokenLocation(0, ctx.ast.firstToken(ast_node)).line + 1);
    }

    fn readRoot(ctx: *Context, families: *std.StringArrayHashMapUnmanaged(Family), entries: *std.ArrayList(Entry)) !void {
        const root = Zoir.Node.Index.root;
        const s = switch (root.get(&ctx.zoir)) {
            .struct_literal => |s| s,
            else => return ctx.problemAt(1, "(root)", "expected .{{ .families = .{{...}}, .functions = .{{...}} }}", .{}),
        };
        var saw_functions = false;
        for (s.names, 0..) |n, i| {
            const field = n.get(&ctx.zoir);
            const val = s.vals.at(@intCast(i));
            if (std.mem.eql(u8, field, "families")) {
                for (try ctx.elements(val, "(families)")) |el| try ctx.readFamily(el, families);
            } else if (std.mem.eql(u8, field, "functions")) {
                saw_functions = true;
                for (try ctx.elements(val, "(functions)")) |el| {
                    if (try ctx.readEntry(el)) |e| try entries.append(ctx.a, e);
                }
            } else try ctx.problemAt(ctx.lineOf(val), "(root)", "unknown field .{s}", .{field});
        }
        if (!saw_functions) try ctx.problemAt(1, "(root)", "missing .functions", .{});
    }

    fn elements(ctx: *Context, node: Zoir.Node.Index, what: []const u8) ![]const Zoir.Node.Index {
        const range: Zoir.Node.Index.Range = switch (node.get(&ctx.zoir)) {
            .array_literal => |r| r,
            .empty_literal => return &.{},
            else => {
                try ctx.problemAt(ctx.lineOf(node), what, "expected a list .{{ ... }}", .{});
                return &.{};
            },
        };
        const list = try ctx.a.alloc(Zoir.Node.Index, range.len);
        for (list, 0..) |*el, i| el.* = range.at(@intCast(i));
        return list;
    }

    fn string(ctx: *Context, node: Zoir.Node.Index) ?[]const u8 {
        return switch (node.get(&ctx.zoir)) {
            .string_literal => |s| s,
            else => null,
        };
    }

    fn enumLiteral(ctx: *Context, node: Zoir.Node.Index) ?[]const u8 {
        return switch (node.get(&ctx.zoir)) {
            .enum_literal => |e| e.get(&ctx.zoir),
            else => null,
        };
    }

    fn boolean(ctx: *Context, node: Zoir.Node.Index) ?bool {
        return switch (node.get(&ctx.zoir)) {
            .true => true,
            .false => false,
            else => null,
        };
    }

    fn nameOf(ctx: *Context, node: Zoir.Node.Index) []const u8 {
        switch (node.get(&ctx.zoir)) {
            .struct_literal => |s| for (s.names, 0..) |n, i| {
                if (std.mem.eql(u8, n.get(&ctx.zoir), "name")) {
                    if (ctx.string(s.vals.at(@intCast(i)))) |name| return name;
                }
            },
            else => {},
        }
        return "(unnamed entry)";
    }

    fn readFamily(ctx: *Context, node: Zoir.Node.Index, families: *std.StringArrayHashMapUnmanaged(Family)) !void {
        const line = ctx.lineOf(node);
        const name = ctx.nameOf(node);
        const s = switch (node.get(&ctx.zoir)) {
            .struct_literal => |s| s,
            else => return ctx.problemAt(line, name, "a family is .{{ .name, .thread, .evidence }}", .{}),
        };
        var fam: Family = .{ .name = name, .thread = .any, .evidence = "", .line = line };
        var have_thread = false;
        for (s.names, 0..) |n, i| {
            const field = n.get(&ctx.zoir);
            const val = s.vals.at(@intCast(i));
            if (std.mem.eql(u8, field, "name")) {
                if (ctx.string(val) == null) try ctx.problemAt(line, name, "family .name must be a string", .{});
            } else if (std.mem.eql(u8, field, "thread")) {
                if (ctx.enumLiteral(val)) |t| {
                    if (std.meta.stringToEnum(Assigned, t)) |c| {
                        fam.thread = c;
                        have_thread = true;
                    } else try ctx.problemAt(line, name, "family .thread .{s} is not one of .main, .any, .object, .unsafe", .{t});
                } else try ctx.problemAt(line, name, "family .thread must be an enum literal", .{});
            } else if (std.mem.eql(u8, field, "evidence")) {
                fam.evidence = ctx.string(val) orelse "";
            } else try ctx.problemAt(line, name, "unknown family field .{s}", .{field});
        }
        if (!have_thread) try ctx.problemAt(line, name, "family has no .thread", .{});
        if (isBlank(fam.evidence)) try ctx.problemAt(line, name, "family has no .evidence (the SDL source lines that justify its class)", .{});
        const gop = try families.getOrPut(ctx.a, name);
        if (gop.found_existing) return ctx.problemAt(line, name, "family defined twice", .{});
        gop.value_ptr.* = fam;
    }

    fn readEntry(ctx: *Context, node: Zoir.Node.Index) !?Entry {
        const line = ctx.lineOf(node);
        const name = ctx.nameOf(node);
        const s = switch (node.get(&ctx.zoir)) {
            .struct_literal => |s| s,
            else => {
                try ctx.problemAt(line, name, "an entry is a struct .{{ .name = ..., ... }}", .{});
                return null;
            },
        };
        if (std.mem.eql(u8, name, "(unnamed entry)")) {
            try ctx.problemAt(line, name, "entry has no .name string", .{});
            return null;
        }
        var e: Entry = .{ .name = name, .line = line };
        for (s.names, 0..) |n, i| {
            const field = n.get(&ctx.zoir);
            const val = s.vals.at(@intCast(i));
            const fline = ctx.lineOf(val);
            if (std.mem.eql(u8, field, "name")) {
                continue;
            } else if (std.mem.eql(u8, field, "header")) {
                e.header = ctx.string(val) orelse return ctx.typeProblem(fline, name, field, "a string");
            } else if (std.mem.eql(u8, field, "rule")) {
                e.rule = ctx.string(val) orelse return ctx.typeProblem(fline, name, field, "a string");
            } else if (std.mem.eql(u8, field, "since")) {
                e.since = ctx.string(val) orelse return ctx.typeProblem(fline, name, field, "a string");
            } else if (std.mem.eql(u8, field, "family")) {
                e.family = ctx.string(val) orelse return ctx.typeProblem(fline, name, field, "a string");
            } else if (std.mem.eql(u8, field, "evidence")) {
                e.evidence = ctx.string(val) orelse return ctx.typeProblem(fline, name, field, "a string");
            } else if (std.mem.eql(u8, field, "frees")) {
                e.frees = ctx.boolean(val) orelse return ctx.typeProblem(fline, name, field, "true or false");
            } else if (std.mem.eql(u8, field, "borrowed")) {
                e.borrowed = ctx.boolean(val) orelse return ctx.typeProblem(fline, name, field, "true or false");
            } else if (std.mem.eql(u8, field, "thread")) {
                const t = ctx.enumLiteral(val) orelse return ctx.typeProblem(fline, name, field, "an enum literal");
                e.thread = std.meta.stringToEnum(harvest.Thread, t) orelse
                    return ctx.typeProblem(fline, name, field, "one of .main, .any, .conditional, .untagged");
            } else if (std.mem.eql(u8, field, "thread_assigned")) {
                const t = ctx.enumLiteral(val) orelse return ctx.typeProblem(fline, name, field, "an enum literal");
                e.thread_assigned = std.meta.stringToEnum(Assigned, t) orelse
                    return ctx.typeProblem(fline, name, field, "one of .main, .any, .object, .unsafe");
            } else if (std.mem.eql(u8, field, "verdict")) {
                e.verdict = (try ctx.readVerdict(val, name)) orelse return .{ .name = name, .line = line, .refused = true };
            } else {
                try ctx.problemAt(fline, name, "unknown field .{s}", .{field});
                return .{ .name = name, .line = line, .refused = true };
            }
        }
        return e;
    }

    fn typeProblem(ctx: *Context, line: u32, name: []const u8, field: []const u8, expected: []const u8) !?Entry {
        try ctx.problemAt(line, name, ".{s} must be {s}", .{ field, expected });
        return .{ .name = name, .line = line, .refused = true };
    }

    const verdict_forms = ".open, .wrapped, .{ .raw = .{ .reason = .std|.superseded|.platform, .text = \"...\" } } or .{ .exempt = \"...\" }";

    fn readVerdict(ctx: *Context, node: Zoir.Node.Index, name: []const u8) !?Verdict {
        const line = ctx.lineOf(node);
        switch (node.get(&ctx.zoir)) {
            .enum_literal => |lit| {
                const t = lit.get(&ctx.zoir);
                if (std.mem.eql(u8, t, "open")) return .open;
                if (std.mem.eql(u8, t, "wrapped")) return .wrapped;
                if (std.mem.eql(u8, t, "raw") or std.mem.eql(u8, t, "exempt")) {
                    try ctx.problemAt(line, name, "verdict .{s} needs its reason: {s}", .{ t, verdict_forms });
                    return null;
                }
                try ctx.problemAt(line, name, "unknown verdict .{s}; a verdict is {s}", .{ t, verdict_forms });
                return null;
            },
            .struct_literal => |s| {
                if (s.names.len != 1) {
                    try ctx.problemAt(line, name, "a verdict is {s}", .{verdict_forms});
                    return null;
                }
                const tag = s.names[0].get(&ctx.zoir);
                const val = s.vals.at(0);
                if (std.mem.eql(u8, tag, "exempt")) {
                    const text = ctx.string(val) orelse "";
                    if (isBlank(text)) {
                        try ctx.problemAt(line, name, "verdict .exempt needs its reason as non-empty text", .{});
                        return null;
                    }
                    return .{ .exempt = text };
                }
                if (std.mem.eql(u8, tag, "raw")) return ctx.readRaw(val, name, line);
                try ctx.problemAt(line, name, "unknown verdict .{s}; a verdict is {s}", .{ tag, verdict_forms });
                return null;
            },
            else => {
                try ctx.problemAt(line, name, "a verdict is {s}", .{verdict_forms});
                return null;
            },
        }
    }

    fn readRaw(ctx: *Context, node: Zoir.Node.Index, name: []const u8, line: u32) !?Verdict {
        const s = switch (node.get(&ctx.zoir)) {
            .struct_literal => |s| s,
            else => {
                try ctx.problemAt(line, name, "verdict .raw is .{{ .reason = .std|.superseded|.platform, .text = \"...\" }}", .{});
                return null;
            },
        };
        var reason: ?Reason = null;
        var text: []const u8 = "";
        for (s.names, 0..) |n, i| {
            const field = n.get(&ctx.zoir);
            const val = s.vals.at(@intCast(i));
            if (std.mem.eql(u8, field, "reason")) {
                const r = ctx.enumLiteral(val) orelse "";
                reason = std.meta.stringToEnum(Reason, r) orelse {
                    try ctx.problemAt(line, name, "raw reason .{s} is not one of .std, .superseded, .platform", .{r});
                    return null;
                };
            } else if (std.mem.eql(u8, field, "text")) {
                text = ctx.string(val) orelse "";
            } else {
                try ctx.problemAt(line, name, "unknown raw field .{s}", .{field});
                return null;
            }
        }
        if (reason == null) {
            try ctx.problemAt(line, name, "verdict .raw has no .reason", .{});
            return null;
        }
        if (isBlank(text)) {
            try ctx.problemAt(line, name, "verdict .raw needs non-empty .text", .{});
            return null;
        }
        return .{ .raw = .{ .reason = reason.?, .text = text } };
    }

    fn checkEntry(ctx: *Context, e: *const Entry, f: *const harvest.Function, families: *std.StringArrayHashMapUnmanaged(Family)) !void {
        const r = ctx.report;
        r.names += 1;
        const verdict = e.verdict orelse return ctx.problemAt(e.line, e.name, "no .verdict", .{});
        switch (verdict) {
            .open => r.open += 1,
            .wrapped => r.wrapped += 1,
            .raw => |raw| switch (raw.reason) {
                .std => r.raw_std += 1,
                .superseded => r.raw_superseded += 1,
                .platform => r.raw_platform += 1,
            },
            .exempt => r.exempt += 1,
        }

        const header = f.header orelse {
            // Declared by no header: nothing to derive, nothing to declare.
            if (e.header != null or e.thread != null or e.rule != null or e.frees != null or e.borrowed != null or e.since != null)
                try ctx.problemAt(e.line, e.name, "no SDL header declares it, so it carries no derived fields", .{});
            if (verdict != .exempt)
                try ctx.problemAt(e.line, e.name, "no SDL header declares it: its verdict must be .exempt, with the reason", .{});
            if (e.family != null or e.thread_assigned != null or e.evidence != null)
                try ctx.problemAt(e.line, e.name, "no SDL header declares it: it carries no thread assignment", .{});
            return;
        };
        r.thread.getPtr(f.thread).* += 1;

        try ctx.compareString(e, "header", e.header, header);
        if (e.thread) |t| {
            if (t != f.thread) try ctx.problemAt(e.line, e.name, "field thread: ledger says .{t}, SDL's \\threadsafety says .{t}", .{ t, f.thread });
        } else try ctx.problemAt(e.line, e.name, "field thread missing; SDL's \\threadsafety says .{t}", .{f.thread});
        // An empty rule is written by leaving the field out.
        const rule = e.rule orelse "";
        if (!std.mem.eql(u8, rule, f.rule)) {
            try ctx.problemAt(e.line, e.name, "field rule: ledger says \"{s}\", SDL's \\threadsafety says \"{s}\"", .{ rule, f.rule });
        }
        try ctx.compareBool(e, "frees", e.frees, f.frees);
        try ctx.compareBool(e, "borrowed", e.borrowed, f.borrowed);
        try ctx.compareString(e, "since", e.since, f.since);

        const assigned = e.family != null or e.thread_assigned != null or e.evidence != null;
        if (f.thread != .untagged) {
            if (assigned) try ctx.problemAt(e.line, e.name, "SDL tags its thread (.{t}); only untagged functions carry .family, .thread_assigned or .evidence", .{f.thread});
            return;
        }
        if (e.family) |name| {
            if (e.thread_assigned != null or e.evidence != null)
                return ctx.problemAt(e.line, e.name, "has both .family and its own .thread_assigned/.evidence; give one", .{});
            const fam = families.getPtr(name) orelse return ctx.problemAt(e.line, e.name, "names family \"{s}\", which is not defined", .{name});
            fam.used = true;
            r.assigned.getPtr(fam.thread).* += 1;
            return;
        }
        const t = e.thread_assigned orelse
            return ctx.problemAt(e.line, e.name, "untagged by SDL: needs .family, or .thread_assigned with .evidence", .{});
        if (isBlank(e.evidence orelse ""))
            return ctx.problemAt(e.line, e.name, "untagged by SDL: .thread_assigned needs non-empty .evidence (the SDL source lines that justify it)", .{});
        r.assigned.getPtr(t).* += 1;
    }

    /// Records every `c.<header>.SDL_Name` in `file`, with the function
    /// around it and whether `thread_class.main()` precedes it there.
    fn scan(ctx: *Context, file: Source, references: *References) !void {
        var tree = try Ast.parse(ctx.a, file.text, .{ .mode = .zig });
        if (tree.errors.len != 0) return ctx.problemAt(0, file.path, "the source does not parse, so its calls cannot be read", .{});

        const Body = struct { first: Ast.TokenIndex, last: Ast.TokenIndex, name: []const u8 };
        var bodies: std.ArrayList(Body) = .empty;
        for (0..tree.nodes.len) |i| {
            const node: Ast.Node.Index = @fromBackingInt(@as(u32, @intCast(i)));
            if (tree.nodeTag(node) != .fn_decl) continue;
            const body = tree.nodeData(node).node_and_node[1];
            const name_token = tree.nodeMainToken(node) + 1;
            const name = if (tree.tokenTag(name_token) == .identifier) tree.tokenSlice(name_token) else "(anonymous)";
            try bodies.append(ctx.a, .{ .first = tree.firstToken(body), .last = tree.lastToken(body), .name = name });
        }

        const tags = tree.tokens.items(.tag);
        var t: Ast.TokenIndex = 0;
        while (t + 4 < tags.len) : (t += 1) {
            if (!isToken(&tree, t, .identifier, "c")) continue;
            if (t > 0 and tags[t - 1] == .period) continue;
            if (tags[t + 1] != .period or tags[t + 2] != .identifier or tags[t + 3] != .period or tags[t + 4] != .identifier) continue;
            const name = tree.tokenSlice(t + 4);
            if (!std.mem.startsWith(u8, name, "SDL_")) continue;

            var around: ?Body = null;
            for (bodies.items) |body| {
                if (body.first > t or body.last < t) continue;
                if (around == null or body.last - body.first < around.?.last - around.?.first) around = body;
            }
            const after_main = if (around) |body| callsMainBetween(&tree, body.first, t) else false;
            const entry = try references.getOrPut(ctx.a, name);
            if (!entry.found_existing) entry.value_ptr.* = .empty;
            try entry.value_ptr.append(ctx.a, .{
                .path = file.path,
                .line = @intCast(tree.tokenLocation(0, t).line + 1),
                .function = if (around) |body| body.name else null,
                .after_main = after_main,
            });
        }
    }

    /// The two caller checks for one entry: a `wrapped` verdict has a
    /// caller, and every caller of a main-class function asserts the main
    /// thread first.
    fn checkCallers(ctx: *Context, e: *const Entry, f: *const harvest.Function, families: *std.StringArrayHashMapUnmanaged(Family), found: ?std.ArrayList(Reference)) !void {
        const callers = if (found) |list| list.items else &.{};
        if (e.verdict) |verdict| {
            if (verdict == .wrapped and callers.len == 0)
                try ctx.problemAt(e.line, e.name, "verdict .wrapped, but no API source calls it (no c.<header>.{s} in src/ outside src/c/ and the tests)", .{e.name});
        }
        if (!isMainClass(e, f, families)) return;
        for (callers) |caller| {
            if (caller.after_main) continue;
            if (caller.function) |function| {
                try ctx.problemAt(e.line, e.name, "a main-thread function, but {s}:{d} (fn {s}) calls it with no thread_class.main() before it in that function", .{ caller.path, caller.line, function });
            } else {
                try ctx.problemAt(e.line, e.name, "a main-thread function, but {s}:{d} names it outside any function, where no thread_class.main() can precede it", .{ caller.path, caller.line });
            }
        }
    }

    fn compareString(ctx: *Context, e: *const Entry, field: []const u8, have: ?[]const u8, want: []const u8) !void {
        if (have) |h| {
            if (!std.mem.eql(u8, h, want)) try ctx.problemAt(e.line, e.name, "field {s}: ledger says \"{s}\", SDL says \"{s}\"", .{ field, h, want });
        } else try ctx.problemAt(e.line, e.name, "field {s} missing; SDL says \"{s}\"", .{ field, want });
    }

    fn compareBool(ctx: *Context, e: *const Entry, field: []const u8, have: ?bool, want: bool) !void {
        if (have) |h| {
            if (h != want) try ctx.problemAt(e.line, e.name, "field {s}: ledger says {}, SDL's doc says {}", .{ field, h, want });
        } else try ctx.problemAt(e.line, e.name, "field {s} missing; SDL's doc says {}", .{ field, want });
    }
};

/// Whether SDL, the entry or its family puts the function on the main thread.
fn isMainClass(e: *const Entry, f: *const harvest.Function, families: *std.StringArrayHashMapUnmanaged(Family)) bool {
    if (f.thread == .main) return true;
    if (e.thread_assigned) |t| return t == .main;
    if (e.family) |name| {
        if (families.get(name)) |fam| return fam.thread == .main;
    }
    return false;
}

fn isToken(tree: *const Ast, t: Ast.TokenIndex, tag: std.zig.Token.Tag, text: []const u8) bool {
    return tree.tokenTag(t) == tag and std.mem.eql(u8, tree.tokenSlice(t), text);
}

/// Whether `thread_class.main(` appears in the tokens from `first` up to,
/// not including, `end`.
fn callsMainBetween(tree: *const Ast, first: Ast.TokenIndex, end: Ast.TokenIndex) bool {
    var t = first;
    while (t + 3 < end) : (t += 1) {
        if (isToken(tree, t, .identifier, "thread_class") and tree.tokenTag(t + 1) == .period and
            isToken(tree, t + 2, .identifier, "main") and tree.tokenTag(t + 3) == .l_paren) return true;
    }
    return false;
}

/// Whether the file at `path`, from the repository root, is part of the API
/// layer: a Zig file under `src/` that is not the raw layer, the test entry,
/// a test, or test support.
pub fn isApiSource(path: []const u8) bool {
    if (!std.mem.startsWith(u8, path, "src/") or !std.mem.endsWith(u8, path, ".zig")) return false;
    if (std.mem.startsWith(u8, path, "src/c/") or std.mem.startsWith(u8, path, "src/testing/")) return false;
    if (std.mem.eql(u8, path, "src/c.zig") or std.mem.eql(u8, path, "src/tests.zig")) return false;
    return !std.mem.endsWith(u8, path, "_test.zig");
}

/// The API layer's sources, read from `src/`.
fn readSources(io: Io, a: Allocator) ![]const Source {
    var src = try Io.Dir.cwd().openDir(io, "src", .{ .iterate = true });
    defer src.close(io);
    var walker = try src.walk(a);
    defer walker.deinit();
    var sources: std.ArrayList(Source) = .empty;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        const path = try std.mem.concat(a, u8, &.{ "src/", entry.path });
        std.mem.replaceScalar(u8, path, '\\', '/');
        if (!isApiSource(path)) continue;
        const text = try src.readFileAllocOptions(io, entry.path, a, .limited(16 << 20), .of(u8), 0);
        try sources.append(a, .{ .path = path, .text = text });
    }
    return sources.items;
}

fn isBlank(s: []const u8) bool {
    return std.mem.trim(u8, s, " \t\r\n").len == 0;
}

/// The SDL tree `zig build` fetched: `zig-pkg/<hash>`, from `build.zig.zon`.
fn defaultSdlTree(io: Io, a: Allocator) ![]const u8 {
    const zon = try Io.Dir.cwd().readFileAllocOptions(io, "build.zig.zon", a, .limited(1 << 20), .of(u8), 0);
    const ast = try Ast.parse(a, zon, .{ .mode = .zon });
    if (ast.errors.len != 0) return error.BuildZonDoesNotParse;
    const zoir = try std.zig.ZonGen.generate(a, ast, .{});
    if (zoir.hasCompileErrors()) return error.BuildZonDoesNotParse;
    const deps = zonField(&zoir, .root, "dependencies") orelse return error.NoSdlDependency;
    const sdl = zonField(&zoir, deps, "sdl") orelse return error.NoSdlDependency;
    const hash = zonField(&zoir, sdl, "hash") orelse return error.NoSdlDependency;
    return switch (hash.get(&zoir)) {
        .string_literal => |s| try a.print("zig-pkg/{s}", .{s}),
        else => error.NoSdlDependency,
    };
}

fn zonField(zoir: *const Zoir, node: Zoir.Node.Index, name: []const u8) ?Zoir.Node.Index {
    return switch (node.get(zoir)) {
        .struct_literal => |s| for (s.names, 0..) |n, i| {
            if (std.mem.eql(u8, n.get(zoir), name)) break s.vals.at(@intCast(i));
        } else null,
        else => null,
    };
}

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(a);
    var err_buffer: [4096]u8 = undefined;
    var stderr = Io.File.stderr().writerStreaming(io, &err_buffer);
    const err = &stderr.interface;
    if (args.len > 2) {
        try err.writeAll("usage: coverage [sdl tree]   (run from the repository root)\n");
        try err.flush();
        std.process.exit(2);
    }
    const tree_path = if (args.len == 2) args[1] else try defaultSdlTree(io, a);
    var sdl = Io.Dir.cwd().openDir(io, tree_path, .{}) catch |e| {
        try err.print("coverage: cannot open the SDL tree {s}: {t}\n", .{ tree_path, e });
        try err.flush();
        std.process.exit(2);
    };
    defer sdl.close(io);
    const harvested = try harvest.harvest(io, a, sdl);
    const source = try Io.Dir.cwd().readFileAllocOptions(io, ledger_path, a, .limited(16 << 20), .of(u8), 0);
    const sources = try readSources(io, a);
    const report = try check(a, source, harvested.functions, sources, err);
    if (report.problems != 0) {
        try err.print("coverage: {d} problem(s) in {s}\n", .{ report.problems, ledger_path });
        try err.flush();
        std.process.exit(1);
    }
    try err.flush();
    var out_buffer: [512]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(io, &out_buffer);
    try report.printTally(&stdout.interface);
    try stdout.interface.flush();
}

// ---- tests ----

const test_functions = [_]harvest.Function{
    .{ .name = "JNI_OnLoad", .header = null },
    .{ .name = "SDL_A", .header = "SDL_a.h", .thread = .main, .since = "3.2.0" },
    .{ .name = "SDL_B", .header = "SDL_a.h", .thread = .any, .rule = "It is safe to call this function from any thread, as long as it is.", .frees = true, .since = "3.2.0" },
    .{ .name = "SDL_C", .header = "SDL_c.h", .thread = .untagged, .borrowed = true, .since = "3.4.0" },
    .{ .name = "SDL_D", .header = "SDL_c.h", .thread = .untagged, .since = "3.4.0" },
};

const good_ledger =
    \\.{
    \\    .families = .{
    \\        .{ .name = "cee", .thread = .object, .evidence = "src/c.c:10-20 per-object state, no lock" },
    \\    },
    \\    .functions = .{
    \\        .{ .name = "JNI_OnLoad", .verdict = .{ .exempt = "Android's loader entry point; declared by no header" } },
    \\        .{ .name = "SDL_A", .header = "SDL_a.h", .thread = .main, .frees = false, .borrowed = false, .since = "3.2.0", .verdict = .wrapped },
    \\        .{ .name = "SDL_B", .header = "SDL_a.h", .thread = .any, .rule = "It is safe to call this function from any thread, as long as it is.", .frees = true, .borrowed = false, .since = "3.2.0", .verdict = .{ .raw = .{ .reason = .platform, .text = "Android only" } } },
    \\        .{ .name = "SDL_C", .header = "SDL_c.h", .thread = .untagged, .frees = false, .borrowed = true, .since = "3.4.0", .family = "cee", .verdict = .open },
    \\        .{ .name = "SDL_D", .header = "SDL_c.h", .thread = .untagged, .frees = false, .borrowed = false, .since = "3.4.0", .thread_assigned = .any, .evidence = "src/d.c:5 pure", .verdict = .{ .raw = .{ .reason = .std, .text = "std.mem does it" } } },
    \\    },
    \\}
;

/// The API source `good_ledger` needs: SDL_A, the one `wrapped` verdict and
/// a main-thread function, called after the main-thread assertion.
const good_source =
    \\const c = @import("c.zig");
    \\const thread_class = @import("thread_class.zig");
    \\
    \\/// Calls SDL_A.
    \\pub fn a() void {
    \\    thread_class.main();
    \\    c.a.SDL_A();
    \\}
    \\
;

/// Runs `check` on `ledger`, returning the report and what it wrote.
fn run(a: Allocator, ledger: []const u8) !struct { Report, []const u8 } {
    return runWith(a, ledger, &.{.{ .path = "src/a.zig", .text = good_source }});
}

/// Runs `check` on `ledger` and the API sources `sources`.
fn runWith(a: Allocator, ledger: []const u8, sources: []const Source) !struct { Report, []const u8 } {
    var out: Io.Writer.Allocating = .init(a);
    const source = try a.dupeSentinel(u8, ledger, 0);
    const report = try check(a, source, &test_functions, sources, &out.writer);
    return .{ report, out.written() };
}

fn expectRefused(ledger: []const u8, needles: []const []const u8) !void {
    return expectRefusedWith(ledger, &.{.{ .path = "src/a.zig", .text = good_source }}, needles);
}

fn expectRefusedWith(ledger: []const u8, sources: []const Source, needles: []const []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const report, const text = try runWith(arena.allocator(), ledger, sources);
    if (report.problems == 0) {
        std.debug.print("expected a refusal, got none\n", .{});
        return error.TestExpectedRefusal;
    }
    for (needles) |n| {
        if (std.mem.find(u8, text, n) == null) {
            std.debug.print("expected \"{s}\" in:\n{s}\n", .{ n, text });
            return error.TestMissingMessage;
        }
    }
}

fn replaceOnce(a: Allocator, s: []const u8, from: []const u8, to: []const u8) ![]const u8 {
    const i = std.mem.find(u8, s, from) orelse return error.TestPatternMissing;
    return std.mem.concat(a, u8, &.{ s[0..i], to, s[i + from.len ..] });
}

test "a ledger that matches the harvest passes, and the tally counts platform as open" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const report, const text = try run(arena.allocator(), good_ledger);
    try std.testing.expectEqualStrings("", text);
    try std.testing.expectEqual(0, report.problems);
    try std.testing.expectEqual(5, report.names);
    try std.testing.expectEqual(1, report.wrapped);
    try std.testing.expectEqual(1, report.raw_std);
    try std.testing.expectEqual(1, report.raw_platform);
    try std.testing.expectEqual(1, report.open);
    try std.testing.expectEqual(1, report.exempt);
    try std.testing.expectEqual(2, report.thread.get(.untagged));
    try std.testing.expectEqual(1, report.assigned.get(.object));
    try std.testing.expectEqual(1, report.assigned.get(.any));
    var line: Io.Writer.Allocating = .init(arena.allocator());
    try report.printTally(&line.writer);
    try std.testing.expect(std.mem.find(u8, line.written(), "done 2 (wrapped 1, raw std 1, raw superseded 0), open 2 (of which raw platform 1)") != null);
}

test "a changed derived field is refused, naming the entry and the field" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectRefused(try replaceOnce(a, good_ledger, ".thread = .main", ".thread = .any"), &.{"SDL_A: field thread: ledger says .any, SDL's \\threadsafety says .main"});
    try expectRefused(try replaceOnce(a, good_ledger, ".frees = true", ".frees = false"), &.{"SDL_B: field frees"});
    try expectRefused(try replaceOnce(a, good_ledger, "as long as it is.", "always."), &.{"SDL_B: field rule"});
    try expectRefused(try replaceOnce(a, good_ledger, ".since = \"3.4.0\", .family", ".since = \"3.2.0\", .family"), &.{"SDL_C: field since"});
    try expectRefused(try replaceOnce(a, good_ledger, ".header = \"SDL_a.h\", .thread = .main", ".thread = .main"), &.{"SDL_A: field header missing"});
}

test "a missing entry and an entry naming no export are refused" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const without_a = try replaceOnce(a, good_ledger, "        .{ .name = \"SDL_A\", .header = \"SDL_a.h\", .thread = .main, .frees = false, .borrowed = false, .since = \"3.2.0\", .verdict = .wrapped },\n", "");
    try expectRefused(without_a, &.{"SDL_A: exported by SDL (SDL_dynapi.sym) but has no ledger entry"});
    const extra = try replaceOnce(a, good_ledger, "    },\n}", "        .{ .name = \"SDL_Zzz\", .verdict = .open },\n    },\n}");
    try expectRefused(extra, &.{"SDL_Zzz: no such exported function"});
}

test "verdicts outside the closed set are refused" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectRefused(try replaceOnce(a, good_ledger, ".verdict = .wrapped", ".verdict = .bogus"), &.{"SDL_A: unknown verdict .bogus"});
    try expectRefused(try replaceOnce(a, good_ledger, ".reason = .platform", ".reason = .mobile"), &.{"SDL_B: raw reason .mobile"});
    try expectRefused(try replaceOnce(a, good_ledger, ".text = \"Android only\"", ".text = \"\""), &.{"SDL_B: verdict .raw needs non-empty .text"});
    try expectRefused(try replaceOnce(a, good_ledger, "Android's loader entry point; declared by no header", " "), &.{"JNI_OnLoad: verdict .exempt needs its reason"});
    try expectRefused(try replaceOnce(a, good_ledger, ".verdict = .wrapped", ".verdict = .raw"), &.{"SDL_A: verdict .raw needs its reason"});
    try expectRefused(try replaceOnce(a, good_ledger, ".verdict = .{ .exempt", ".verdict = .{ .wrapped"), &.{"JNI_OnLoad: unknown verdict .wrapped"});
}

test "untagged functions need an assignment with evidence; tagged ones may not carry one" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectRefused(try replaceOnce(a, good_ledger, ".evidence = \"src/d.c:5 pure\"", ".evidence = \"\""), &.{"SDL_D: untagged by SDL: .thread_assigned needs non-empty .evidence"});
    try expectRefused(try replaceOnce(a, good_ledger, ", .thread_assigned = .any, .evidence = \"src/d.c:5 pure\"", ""), &.{"SDL_D: untagged by SDL: needs .family"});
    try expectRefused(try replaceOnce(a, good_ledger, ".thread_assigned = .any", ".thread_assigned = .sometimes"), &.{"SDL_D: .thread_assigned must be one of"});
    try expectRefused(try replaceOnce(a, good_ledger, ".family = \"cee\"", ".family = \"dee\""), &.{ "SDL_C: names family \"dee\", which is not defined", "cee: family is used by no function" });
    try expectRefused(try replaceOnce(a, good_ledger, ".since = \"3.2.0\", .verdict = .wrapped", ".since = \"3.2.0\", .family = \"cee\", .verdict = .wrapped"), &.{"SDL_A: SDL tags its thread (.main)"});
    try expectRefused(try replaceOnce(a, good_ledger, "src/c.c:10-20 per-object state, no lock", "  "), &.{"cee: family has no .evidence"});
}

test "order, duplicates and unknown fields are refused" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const swapped = try replaceOnce(a, good_ledger, "\"SDL_A\", .header = \"SDL_a.h\", .thread = .main", "\"SDL_Q\", .header = \"SDL_a.h\", .thread = .main");
    try expectRefused(swapped, &.{"SDL_B: out of order"});
    const twice = try replaceOnce(a, good_ledger, "        .{ .name = \"SDL_B\"", "        .{ .name = \"SDL_A\", .header = \"SDL_a.h\", .thread = .main, .frees = false, .borrowed = false, .since = \"3.2.0\", .verdict = .wrapped },\n        .{ .name = \"SDL_B\"");
    try expectRefused(twice, &.{"SDL_A: listed twice"});
    try expectRefused(try replaceOnce(a, good_ledger, ".verdict = .wrapped", ".verdict = .wrapped, .colour = .red"), &.{"SDL_A: unknown field .colour"});
    try expectRefused(try replaceOnce(a, good_ledger, ".{ .name = \"JNI_OnLoad\", .verdict = .{ .exempt = \"Android's loader entry point; declared by no header\" } },", ".{ .name = \"JNI_OnLoad\", .header = \"SDL_main.h\", .verdict = .open },"), &.{ "JNI_OnLoad: no SDL header declares it, so it carries no derived fields", "JNI_OnLoad: no SDL header declares it: its verdict must be .exempt" });
}

test "a refused entry still counts as listed, so it is reported once" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const report, const text = try run(a, try replaceOnce(a, good_ledger, ".verdict = .wrapped", ".verdict = .bogus"));
    try std.testing.expectEqual(1, report.problems);
    try std.testing.expect(std.mem.find(u8, text, "no ledger entry") == null);
}

/// `good_source` with `from` replaced by `to`, as one API source.
fn sourceWith(a: Allocator, from: []const u8, to: []const u8) ![]const Source {
    const text = try a.dupeSentinel(u8, try replaceOnce(a, good_source, from, to), 0);
    const sources = try a.alloc(Source, 1);
    sources[0] = .{ .path = "src/a.zig", .text = text };
    return sources;
}

test "a wrapped verdict that no API source calls is refused, naming the function" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const wanted = "SDL_A: verdict .wrapped, but no API source calls it";
    try expectRefusedWith(good_ledger, &.{}, &.{wanted});
    try expectRefusedWith(good_ledger, try sourceWith(a, "    c.a.SDL_A();\n", ""), &.{wanted});
    // Another name, a comment or a string is no call.
    try expectRefusedWith(good_ledger, try sourceWith(a, "    c.a.SDL_A();\n", "    c.a.SDL_AB();\n    // c.a.SDL_A();\n    _ = \"c.a.SDL_A\";\n"), &.{wanted});
}

test "a main-thread function called with no thread_class.main() before it is refused, naming the function and the wrapper" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const wanted = "SDL_A: a main-thread function, but src/a.zig:6 (fn a) calls it with no thread_class.main() before it";
    try expectRefusedWith(good_ledger, try sourceWith(a, "    thread_class.main();\n", ""), &.{wanted});
    // After the call is too late.
    try expectRefusedWith(good_ledger, try sourceWith(a, "    thread_class.main();\n    c.a.SDL_A();\n", "    c.a.SDL_A();\n    thread_class.main();\n"), &.{"SDL_A: a main-thread function, but src/a.zig:6 (fn a)"});
    // An assertion in another function does not count, nor a mere mention.
    try expectRefusedWith(good_ledger, try sourceWith(a, "    thread_class.main();\n    c.a.SDL_A();\n}\n", "    thread_class.main();\n}\n\nfn b() void {\n    _ = thread_class.main;\n    c.a.SDL_A();\n}\n"), &.{"(fn b) calls it with no thread_class.main()"});
    // A reference outside any function has no assertion to follow.
    try expectRefusedWith(good_ledger, try sourceWith(a, "const c = @import(\"c.zig\");\n", "const c = @import(\"c.zig\");\nconst alias = c.a.SDL_A;\n"), &.{"SDL_A: a main-thread function, but src/a.zig:2 names it outside any function"});
}

test "the innermost function is the one that must assert, and a family or an assignment makes a function main-class" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // The assertion in the outer function does not cover a nested one.
    const nested = try sourceWith(a, "    c.a.SDL_A();\n", "    const Inner = struct {\n        fn call() void {\n            c.a.SDL_A();\n        }\n    };\n    Inner.call();\n");
    try expectRefusedWith(good_ledger, nested, &.{"(fn call) calls it with no thread_class.main()"});

    // SDL_C is untagged; its family puts it on the main thread.
    const main_family = try replaceOnce(a, good_ledger, ".thread = .object", ".thread = .main");
    const calls_c = try sourceWith(a, "}\n", "}\n\nfn c2() void {\n    c.c.SDL_C();\n}\n");
    try expectRefusedWith(main_family, calls_c, &.{"SDL_C: a main-thread function, but src/a.zig:11 (fn c2)"});
    // An object-class family asks for nothing.
    const report, const text = try runWith(a, good_ledger, calls_c);
    try std.testing.expectEqualStrings("", text);
    try std.testing.expectEqual(0, report.problems);
    // SDL_D is assigned .any; assigned .main, it needs the assertion too.
    const main_assigned = try replaceOnce(a, good_ledger, ".thread_assigned = .any", ".thread_assigned = .main");
    const calls_d = try sourceWith(a, "}\n", "}\n\nfn d() void {\n    c.c.SDL_D();\n}\n");
    try expectRefusedWith(main_assigned, calls_d, &.{"SDL_D: a main-thread function, but src/a.zig:11 (fn d)"});
}

test "only the API layer's files are read for callers" {
    try std.testing.expect(isApiSource("src/init.zig"));
    try std.testing.expect(isApiSource("src/nested/thing.zig"));
    try std.testing.expect(!isApiSource("src/c/init.zig"));
    try std.testing.expect(!isApiSource("src/c.zig"));
    try std.testing.expect(!isApiSource("src/tests.zig"));
    try std.testing.expect(!isApiSource("src/init_test.zig"));
    try std.testing.expect(!isApiSource("src/testing/headless.zig"));
    try std.testing.expect(!isApiSource("src/notes.md"));
    try std.testing.expect(!isApiSource("ci/coverage.zig"));
}
