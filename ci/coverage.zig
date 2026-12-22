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
//!   `.{ .raw = .{ .reason = .std | .superseded, .by = "...", .text = "..." } }`,
//!   `.{ .exempt = "..." }`, the texts non-empty;
//! - a raw verdict whose `.by` does not name what replaces the function: a
//!   `std` verdict's must be a dotted path that starts `std.`, or one of the
//!   language's builtins with its `@` (`@memmove`); a `superseded` verdict's
//!   must be `zplatform.` and a path that resolves, reading the API sources,
//!   from `src/zplatform.zig` through its `@import`s, aliases and container
//!   declarations to a `pub` declaration or field. A part of a path that is
//!   no identifier is quoted, as in source: `std.hash.crc.@"CRC-16/ARC"`;
//! - a `.platform` (`.android`, `.ios` or `.gdk`), which says that the
//!   wrapper exists on that platform alone, on a verdict that is not
//!   `wrapped`, on a function SDL's header does not declare for that platform
//!   alone, or on one SDL may implement on a target this package builds:
//!   `ci/platform.zig` says how that is proven;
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
//!   `thread_class.main()` before it in the innermost function around it;
//! - a `pub fn` of an API source whose result names `TooLong` or
//!   `NotSupported` (`(Error || err.TooLong)!T`), and whose body neither
//!   returns that error by name nor has a `try` through which it could come.
//!   The compiler refuses the opposite, an error the result lacks, in the
//!   code it compiles for a target.
//!
//! The last three are lexical: they read tokens, not types, so a call through
//! an alias of `c` or of the function escapes them, which BINDING.md's
//! naming rule rules out, and so does an error set with a name of its own
//! (`CreateError`). The `.by` resolution is lexical too: it follows
//! what a reader of the source can follow, and refuses a path through
//! anything else (a function's result, a `usingnamespace`-style merge) as
//! unresolved rather than guess.
//!
//! It also refuses a header that declares functions and is in no group of
//! `groups` (docs/design.md section 1's groups).
//!
//! On success it prints one line, the tally; with `--readme`, the tally by
//! group as the README's table, which preflight's snippets check compares
//! with the README (`zig build coverage-table`).
const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const Ast = std.zig.Ast;
const Zoir = std.zig.Zoir;
const harvest = @import("harvest");
const platform = @import("platform.zig");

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

pub const Reason = enum { std, superseded };

pub const Verdict = union(enum) {
    open,
    wrapped,
    raw: struct { reason: Reason, by: []const u8, text: []const u8 },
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
    /// The one platform the wrapper exists on, null for every target.
    platform: ?platform.Only = null,
    /// Already refused while reading; listed, but not checked further.
    refused: bool = false,
};

/// What a run found.
pub const Report = struct {
    problems: u32 = 0,
    names: u32 = 0,
    wrapped: u32 = 0,
    /// Those of `wrapped` that exist on one platform alone.
    one_platform: u32 = 0,
    raw_std: u32 = 0,
    raw_superseded: u32 = 0,
    open: u32 = 0,
    exempt: u32 = 0,
    thread: std.EnumArray(harvest.Thread, u32) = .initFill(0),
    assigned: std.EnumArray(Assigned, u32) = .initFill(0),
    /// The verdicts by the header that declares each function, "" for none.
    by_header: std.array_hash_map.String(Verdicts) = .empty,

    pub fn printTally(r: Report, w: *Io.Writer) !void {
        try w.print("coverage: {d} names: done {d} (wrapped {d}, {d} of them on one platform alone, raw std {d}, raw superseded {d}), open {d}, exempt {d}; ", .{
            r.names, r.wrapped + r.raw_std + r.raw_superseded, r.wrapped, r.one_platform, r.raw_std, r.raw_superseded, r.open, r.exempt,
        });
        try w.print("thread: main {d}, any {d}, conditional {d}, untagged {d} (assigned main {d}, any {d}, object {d}, unsafe {d})\n", .{
            r.thread.get(.main),   r.thread.get(.any),   r.thread.get(.conditional), r.thread.get(.untagged),
            r.assigned.get(.main), r.assigned.get(.any), r.assigned.get(.object),    r.assigned.get(.unsafe),
        });
    }
};

/// The verdicts of a set of functions.
pub const Verdicts = struct {
    names: u32 = 0,
    wrapped: u32 = 0,
    raw_std: u32 = 0,
    raw_superseded: u32 = 0,
    open: u32 = 0,
    exempt: u32 = 0,

    fn count(self: *Verdicts, verdict: Verdict) void {
        self.names += 1;
        switch (verdict) {
            .open => self.open += 1,
            .wrapped => self.wrapped += 1,
            .raw => |raw| switch (raw.reason) {
                .std => self.raw_std += 1,
                .superseded => self.raw_superseded += 1,
            },
            .exempt => self.exempt += 1,
        }
    }

    fn add(self: *Verdicts, other: Verdicts) void {
        self.names += other.names;
        self.wrapped += other.wrapped;
        self.raw_std += other.raw_std;
        self.raw_superseded += other.raw_superseded;
        self.open += other.open;
        self.exempt += other.exempt;
    }
};

/// A group of SDL's headers, as `docs/design.md` section 1 orders the work.
pub const Group = struct { name: []const u8, headers: []const []const u8 };

/// Every header that declares a function, in its group. A header SDL adds
/// is in none, and the check refuses it until it is placed here.
pub const groups = [_]Group{
    .{ .name = "Core", .headers = &.{ "SDL_init.h", "SDL_hints.h", "SDL_properties.h", "SDL_error.h", "SDL_log.h", "SDL_version.h", "SDL_assert.h", "SDL_guid.h", "SDL_platform.h" } },
    .{ .name = "Video", .headers = &.{ "SDL_video.h", "SDL_messagebox.h" } },
    .{ .name = "Events and input", .headers = &.{ "SDL_events.h", "SDL_keyboard.h", "SDL_mouse.h", "SDL_touch.h", "SDL_pen.h" } },
    .{ .name = "Time", .headers = &.{ "SDL_timer.h", "SDL_time.h" } },
    .{ .name = "2D", .headers = &.{ "SDL_render.h", "SDL_surface.h", "SDL_pixels.h", "SDL_rect.h", "SDL_blendmode.h", "SDL_clipboard.h" } },
    .{ .name = "Devices", .headers = &.{ "SDL_gamepad.h", "SDL_joystick.h", "SDL_haptic.h", "SDL_sensor.h", "SDL_hidapi.h" } },
    .{ .name = "Audio and camera", .headers = &.{ "SDL_audio.h", "SDL_camera.h" } },
    .{ .name = "GPU", .headers = &.{ "SDL_gpu.h", "SDL_vulkan.h", "SDL_metal.h" } },
    .{ .name = "Files and processes", .headers = &.{ "SDL_iostream.h", "SDL_asyncio.h", "SDL_filesystem.h", "SDL_storage.h", "SDL_dialog.h", "SDL_process.h", "SDL_loadso.h" } },
    .{ .name = "Threads", .headers = &.{ "SDL_thread.h", "SDL_mutex.h", "SDL_atomic.h", "SDL_cpuinfo.h" } },
    .{ .name = "System", .headers = &.{ "SDL_tray.h", "SDL_system.h", "SDL_locale.h", "SDL_power.h", "SDL_misc.h", "SDL_main.h" } },
    .{ .name = "stdinc", .headers = &.{"SDL_stdinc.h"} },
};

/// The row of the names no header declares.
const no_header_row = "Declared by no header";

/// `report`'s verdicts by group, in `groups`' order, then the names no
/// header declares. Fails with `error.UngroupedHeader`, naming the header
/// in `out`, for a header no group lists.
pub fn byGroup(report: Report, out: *Io.Writer) !struct { [groups.len]Verdicts, Verdicts } {
    var rows: [groups.len]Verdicts = @splat(.{});
    var none: Verdicts = .{};
    var ungrouped = false;
    var it = report.by_header.iterator();
    next: while (it.next()) |kv| {
        if (kv.key_ptr.len == 0) {
            none.add(kv.value_ptr.*);
            continue;
        }
        for (groups, &rows) |group, *row| for (group.headers) |header| {
            if (std.mem.eql(u8, header, kv.key_ptr.*)) {
                row.add(kv.value_ptr.*);
                continue :next;
            }
        };
        try out.print("coverage: {s} declares functions and is in no group of ci/coverage.zig's `groups`\n", .{kv.key_ptr.*});
        ungrouped = true;
    }
    if (ungrouped) return error.UngroupedHeader;
    return .{ rows, none };
}

/// The tally by group as the README shows it: a Markdown table, a row per
/// group with its functions' verdicts, and the totals.
pub fn printTable(report: Report, out: *Io.Writer, problems: *Io.Writer) !void {
    const rows, const none = try byGroup(report, problems);
    try out.writeAll("| Group | Functions | Wrapped | Raw: std | Raw: superseded | Open | Exempt |\n");
    try out.writeAll("|---|---:|---:|---:|---:|---:|---:|\n");
    var total: Verdicts = .{};
    for (groups, rows) |group, row| {
        try printRow(out, group.name, row);
        total.add(row);
    }
    if (none.names != 0) try printRow(out, no_header_row, none);
    total.add(none);
    try out.print("| **Total** | **{d}** | **{d}** | **{d}** | **{d}** | **{d}** | **{d}** |\n", .{
        total.names, total.wrapped, total.raw_std, total.raw_superseded, total.open, total.exempt,
    });
}

fn printRow(out: *Io.Writer, name: []const u8, row: Verdicts) !void {
    try out.print("| {s} | {d} | {d} | {d} | {d} | {d} | {d} |\n", .{
        name, row.names, row.wrapped, row.raw_std, row.raw_superseded, row.open, row.exempt,
    });
}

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

/// Checks `source` (the ledger's text) against `functions` (a harvest),
/// `sources` (the API layer's files) and `sdl` (what a `.platform` is
/// proven from), writing each problem to `out` as
/// `ci/ledger.zon:LINE: NAME: what`.
pub fn check(a: Allocator, source: [:0]const u8, functions: []const harvest.Function, sources: []const Source, sdl: platform.Sdl, out: *Io.Writer) !Report {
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

    var families: std.array_hash_map.String(Family) = .empty;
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
    var resolver: Resolver = .{ .a = a, .sources = sources };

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
        try ctx.checkBy(e, &resolver);
        try ctx.checkPlatform(e, f, sdl);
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

    fn readRoot(ctx: *Context, families: *std.array_hash_map.String(Family), entries: *std.ArrayList(Entry)) !void {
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

    fn readFamily(ctx: *Context, node: Zoir.Node.Index, families: *std.array_hash_map.String(Family)) !void {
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
            } else if (std.mem.eql(u8, field, "platform")) {
                const t = ctx.enumLiteral(val) orelse return ctx.typeProblem(fline, name, field, "an enum literal");
                e.platform = std.meta.stringToEnum(platform.Only, t) orelse
                    return ctx.typeProblem(fline, name, field, "one of .android, .ios, .gdk");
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

    const verdict_forms = ".open, .wrapped, .{ .raw = .{ .reason = .std|.superseded, .by = \"...\", .text = \"...\" } } or .{ .exempt = \"...\" }";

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
                try ctx.problemAt(line, name, "verdict .raw is .{{ .reason = .std|.superseded, .by = \"...\", .text = \"...\" }}", .{});
                return null;
            },
        };
        var reason: ?Reason = null;
        var by: []const u8 = "";
        var text: []const u8 = "";
        for (s.names, 0..) |n, i| {
            const field = n.get(&ctx.zoir);
            const val = s.vals.at(@intCast(i));
            if (std.mem.eql(u8, field, "reason")) {
                const r = ctx.enumLiteral(val) orelse "";
                reason = std.meta.stringToEnum(Reason, r) orelse {
                    try ctx.problemAt(line, name, "raw reason .{s} is not one of .std, .superseded", .{r});
                    return null;
                };
            } else if (std.mem.eql(u8, field, "by")) {
                by = ctx.string(val) orelse "";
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
        if (isBlank(by)) {
            try ctx.problemAt(line, name, "verdict .raw .{t} needs .by, the declaration that replaces the function", .{reason.?});
            return null;
        }
        return .{ .raw = .{ .reason = reason.?, .by = by, .text = text } };
    }

    fn checkEntry(ctx: *Context, e: *const Entry, f: *const harvest.Function, families: *std.array_hash_map.String(Family)) !void {
        const r = ctx.report;
        r.names += 1;
        const verdict = e.verdict orelse return ctx.problemAt(e.line, e.name, "no .verdict", .{});
        const by_header = try r.by_header.getOrPut(ctx.a, f.header orelse "");
        if (!by_header.found_existing) by_header.value_ptr.* = .{};
        by_header.value_ptr.count(verdict);
        switch (verdict) {
            .open => r.open += 1,
            .wrapped => r.wrapped += 1,
            .raw => |raw| switch (raw.reason) {
                .std => r.raw_std += 1,
                .superseded => r.raw_superseded += 1,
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
            try ctx.checkErrorSet(file.path, &tree, node, body, name);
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

    /// Refuses the public function `node` when its result names an error of
    /// `sparse_errors` that its body cannot return.
    fn checkErrorSet(ctx: *Context, path: []const u8, tree: *const Ast, node: Ast.Node.Index, body: Ast.Node.Index, name: []const u8) !void {
        var buffer: [1]Ast.Node.Index = undefined;
        const proto = tree.fullFnProto(&buffer, node) orelse return;
        const visibility = proto.visib_token orelse return;
        if (tree.tokenTag(visibility) != .keyword_pub) return;
        const result = proto.ast.return_type.unwrap() orelse return;
        const first = tree.firstToken(result);
        const body_first = tree.firstToken(body);
        const body_end = tree.lastToken(body) + 1;
        for (sparse_errors) |sparse| {
            if (!namesField(tree, first, body_first, sparse)) continue;
            if (namesField(tree, body_first, body_end, sparse)) continue;
            const tries = for (tree.tokens.items(.tag)[body_first..body_end]) |tag| {
                if (tag == .keyword_try) break true;
            } else false;
            if (tries) continue;
            try ctx.problemAt(0, path, "line {d}: pub fn {s} says it can return error.{s}, but its body has neither that error nor a try", .{ tree.tokenLocation(0, first).line + 1, name, sparse });
        }
    }

    /// The two caller checks for one entry: a `wrapped` verdict has a
    /// caller, and every caller of a main-class function asserts the main
    /// thread first.
    fn checkCallers(ctx: *Context, e: *const Entry, f: *const harvest.Function, families: *std.array_hash_map.String(Family), found: ?std.ArrayList(Reference)) !void {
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

    /// A raw verdict's `.by` names its replacement: `std.` and a dotted
    /// path, a builtin, or a `zplatform.` path that resolves in the API
    /// sources.
    fn checkBy(ctx: *Context, e: *const Entry, resolver: *Resolver) !void {
        const raw = switch (e.verdict orelse return) {
            .raw => |raw| raw,
            else => return,
        };
        const by = raw.by;
        const start = switch (raw.reason) {
            .std => "std.",
            .superseded => "zplatform.",
        };
        if (raw.reason == .std and std.mem.startsWith(u8, by, "@")) {
            if (std.zig.BuiltinFn.list.has(by)) return;
            return ctx.problemAt(e.line, e.name, "verdict .raw .std names .by \"{s}\", which is not a builtin of the language", .{by});
        }
        const path = std.mem.cutPrefix(u8, by, start) orelse
            return ctx.problemAt(e.line, e.name, "verdict .raw .{t} names .by \"{s}\", which is not a path starting {s}{s}", .{
                raw.reason, by, start, if (raw.reason == .std) " or a builtin with its @" else "",
            });
        const names = try pathNames(ctx.a, path) orelse
            return ctx.problemAt(e.line, e.name, "verdict .raw .{t} names .by \"{s}\", which is not a dotted path of identifiers and quoted names (@\"...\")", .{ raw.reason, by });
        if (raw.reason != .superseded) return;
        if (try resolver.resolve(names)) |why|
            try ctx.problemAt(e.line, e.name, "verdict .raw .superseded names .by \"{s}\", which does not resolve: {s}", .{ by, why });
    }

    /// A `.platform` is a wrapper's, and holds only where SDL is proven to
    /// declare the function for that platform alone and to have no
    /// implementation on the targets this package builds.
    fn checkPlatform(ctx: *Context, e: *const Entry, f: *const harvest.Function, sdl: platform.Sdl) !void {
        const only = e.platform orelse return;
        const verdict = e.verdict orelse return;
        if (verdict != .wrapped)
            return ctx.problemAt(e.line, e.name, "has .platform, which says where a wrapper exists, but its verdict is not .wrapped", .{});
        ctx.report.one_platform += 1;
        const header = f.header orelse return;
        if (try platform.refusal(ctx.a, e.name, header, sdl, only)) |why|
            try ctx.problemAt(e.line, e.name, "has .platform = .{t}, but SDL is not shown to have it there alone: {s}", .{ only, why });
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
fn isMainClass(e: *const Entry, f: *const harvest.Function, families: *std.array_hash_map.String(Family)) bool {
    if (f.thread == .main) return true;
    if (e.thread_assigned) |t| return t == .main;
    if (e.family) |name| {
        if (families.get(name)) |fam| return fam.thread == .main;
    }
    return false;
}

/// The errors only some functions return, each in the signature of those that
/// do. `error.SdlFailed` is every other's.
const sparse_errors = [_][]const u8{ "TooLong", "NotSupported" };

/// Whether `.name` is written between the tokens `first` and `end`: as a
/// member of a namespace (`err.TooLong`) or an error (`error.TooLong`).
fn namesField(tree: *const Ast, first: Ast.TokenIndex, end: Ast.TokenIndex, name: []const u8) bool {
    var t = first;
    while (t + 1 < end) : (t += 1) {
        if (tree.tokenTag(t) == .period and isToken(tree, t + 1, .identifier, name)) return true;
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

/// What a `.platform` is proven from: the headers that declare
/// `functions`, and the sources every target compiles.
fn readSdl(io: Io, a: Allocator, tree: Io.Dir, functions: []const harvest.Function) !platform.Sdl {
    var headers: std.ArrayList(platform.File) = .empty;
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    for (functions) |f| {
        const header = f.header orelse continue;
        if ((try seen.getOrPut(a, header)).found_existing) continue;
        const path = try a.print("include/SDL3/{s}", .{header});
        try headers.append(a, .{ .path = header, .text = try tree.readFileAlloc(io, path, a, .limited(8 << 20)) });
    }
    const build = try Io.Dir.cwd().readFileAlloc(io, "build/sdl.zig", a, .limited(1 << 20));
    var sources: std.ArrayList(platform.File) = .empty;
    for (try commonSources(a, build)) |name| {
        const path = try a.print("src/{s}", .{name});
        try sources.append(a, .{ .path = path, .text = try tree.readFileAlloc(io, path, a, .limited(8 << 20)) });
    }
    return .{ .headers = headers.items, .sources = sources.items };
}

/// The strings of `common_sources` in `build/sdl.zig`'s text, the SDL sources
/// it compiles for every target.
fn commonSources(a: Allocator, build: []const u8) ![]const []const u8 {
    const opening = "const common_sources = [_][]const u8{";
    const start = std.mem.find(u8, build, opening) orelse return error.NoCommonSources;
    const end = std.mem.findPos(u8, build, start, "};") orelse return error.NoCommonSources;
    var names: std.ArrayList([]const u8) = .empty;
    var pieces = std.mem.splitScalar(u8, build[start..end], '"');
    _ = pieces.next();
    while (pieces.next()) |name| {
        try names.append(a, name);
        _ = pieces.next();
    }
    return names.items;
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

/// Resolves a path below `zplatform` the way a reader of the API sources
/// would: from `src/zplatform.zig`, each segment a declaration in the file or
/// container the previous one reached, through `@import("file.zig")`,
/// aliases (`const x = y.z;`) and container declarations
/// (`struct`, `enum`, `union`, `opaque`). Every segment the path crosses into
/// from outside must be `pub`.
const Resolver = struct {
    a: Allocator,
    sources: []const Source,
    trees: std.StringHashMapUnmanaged(Ast) = .empty,

    /// The most aliases and imports one path may cross, against cycles.
    const max_hops = 32;

    /// Null when the path of `names` (those after `zplatform.`) resolves,
    /// else why not.
    fn resolve(r: *Resolver, names: []const []const u8) Allocator.Error!?[]const u8 {
        return r.inFile("src/zplatform.zig", names, 0);
    }

    fn tree(r: *Resolver, path: []const u8) Allocator.Error!?*const Ast {
        const entry = try r.trees.getOrPut(r.a, path);
        if (entry.found_existing) return entry.value_ptr;
        for (r.sources) |file| {
            if (!std.mem.eql(u8, file.path, path)) continue;
            entry.value_ptr.* = try Ast.parse(r.a, file.text, .{ .mode = .zig });
            if (entry.value_ptr.errors.len != 0) break;
            return entry.value_ptr;
        }
        _ = r.trees.remove(path);
        return null;
    }

    fn inFile(r: *Resolver, path: []const u8, segments: []const []const u8, hops: u32) Allocator.Error!?[]const u8 {
        const t = try r.tree(path) orelse return try r.a.print("{s} is not an API source that parses", .{path});
        return r.inMembers(t, path, t.rootDecls(), segments, true, hops);
    }

    /// Finds `segments[0]` among `members` of the file `path`, then the rest
    /// inside what it names. `need_pub` is false only for an alias's first
    /// segment, which names a declaration of the same file.
    fn inMembers(r: *Resolver, t: *const Ast, path: []const u8, members: []const Ast.Node.Index, segments: []const []const u8, need_pub: bool, hops: u32) Allocator.Error!?[]const u8 {
        const want = segments[0];
        for (members) |member| {
            if (t.fullVarDecl(member)) |decl| {
                if (!std.mem.eql(u8, identifierText(t.tokenSlice(decl.ast.mut_token + 1)), want)) continue;
                if (need_pub and decl.visib_token == null) return try r.a.print("{s} declares {s}, but not pub", .{ path, want });
                if (segments.len == 1) return null;
                const init = decl.ast.init_node.unwrap() orelse return try r.a.print("{s} in {s} has no value to look inside", .{ want, path });
                return r.inExpression(t, path, init, segments[1..], hops);
            }
            var buffer: [1]Ast.Node.Index = undefined;
            if (t.fullFnProto(&buffer, member)) |proto| {
                const name_token = proto.name_token orelse continue;
                if (!std.mem.eql(u8, identifierText(t.tokenSlice(name_token)), want)) continue;
                if (need_pub and proto.visib_token == null) return try r.a.print("{s} declares fn {s}, but not pub", .{ path, want });
                if (segments.len == 1) return null;
                return try r.a.print("{s} in {s} is a function, which declares nothing inside", .{ want, path });
            }
            if (t.fullContainerField(member)) |field| {
                if (!std.mem.eql(u8, identifierText(t.tokenSlice(field.ast.main_token)), want)) continue;
                if (segments.len == 1) return null;
                return try r.a.print("{s} in {s} is a field, which declares nothing inside", .{ want, path });
            }
        }
        return try r.a.print("{s} declares no {s} where the path looks for it", .{ path, want });
    }

    /// Follows the value of a declaration: an import, a container, or an
    /// alias of another declaration.
    fn inExpression(r: *Resolver, t: *const Ast, path: []const u8, node: Ast.Node.Index, segments: []const []const u8, hops: u32) Allocator.Error!?[]const u8 {
        if (hops >= max_hops) return try r.a.print("more than {d} aliases and imports on the way, a cycle", .{max_hops});
        var buffer: [2]Ast.Node.Index = undefined;
        if (t.builtinCallParams(&buffer, node)) |params| {
            if (!std.mem.eql(u8, t.tokenSlice(t.nodeMainToken(node)), "@import") or params.len != 1 or t.nodeTag(params[0]) != .string_literal)
                return try r.a.print("a builtin call in {s} the check cannot follow", .{path});
            const literal = t.tokenSlice(t.nodeMainToken(params[0]));
            const imported = literal[1 .. literal.len - 1];
            if (!std.mem.endsWith(u8, imported, ".zig"))
                return try r.a.print("{s} imports the module {s}, outside the API sources", .{ path, imported });
            const target = try joinRelative(r.a, path, imported);
            return r.inFile(target, segments, hops + 1);
        }
        if (t.fullContainerDecl(&buffer, node)) |container|
            return r.inMembers(t, path, container.ast.members, segments, true, hops);
        // An alias, `a.b.c`: the chain then the rest, from the same file.
        var chain: std.ArrayList([]const u8) = .empty;
        var at = node;
        while (t.nodeTag(at) == .field_access) {
            const data = t.nodeData(at).node_and_token;
            try chain.insert(r.a, 0, identifierText(t.tokenSlice(data[1])));
            at = data[0];
        }
        if (t.nodeTag(at) != .identifier)
            return try r.a.print("a value in {s} the check cannot follow (only imports, containers and aliases)", .{path});
        try chain.insert(r.a, 0, identifierText(t.tokenSlice(t.nodeMainToken(at))));
        try chain.appendSlice(r.a, segments);
        return r.inMembers(t, path, t.rootDecls(), chain.items, false, hops + 1);
    }
};

/// `name` without the `@"..."` quoting an identifier may carry.
fn identifierText(name: []const u8) []const u8 {
    if (std.mem.startsWith(u8, name, "@\"") and name.len >= 3) return name[2 .. name.len - 1];
    return name;
}

/// The names along a dotted path, a quoted one (`@"CRC-16/ARC"`, which may
/// hold a dot) without its quotes; null when `path` is not such a path.
fn pathNames(a: Allocator, path: []const u8) Allocator.Error!?[]const []const u8 {
    var names: std.ArrayList([]const u8) = .empty;
    var rest = path;
    while (true) {
        const quoted = std.mem.cutPrefix(u8, rest, "@\"");
        const name = if (quoted) |text|
            text[0 .. std.mem.findScalar(u8, text, '"') orelse return null]
        else
            rest[0 .. std.mem.findScalar(u8, rest, '.') orelse rest.len];
        if (if (quoted != null) name.len == 0 else !isIdentifier(name)) return null;
        try names.append(a, name);
        rest = if (quoted) |text| text[name.len + 1 ..] else rest[name.len..];
        if (rest.len == 0) return names.items;
        rest = std.mem.cutPrefix(u8, rest, ".") orelse return null;
    }
}

/// Whether `s` is a plain identifier (a keyword counts: `error` is written
/// `@"error"` in source, `error` in a `.by` path).
fn isIdentifier(s: []const u8) bool {
    if (s.len == 0 or std.ascii.isDigit(s[0])) return false;
    for (s) |ch| if (!std.ascii.isAlphanumeric(ch) and ch != '_') return false;
    return true;
}

/// The path, from the repository root, of `imported` as the file `from`
/// imports it.
fn joinRelative(a: Allocator, from: []const u8, imported: []const u8) Allocator.Error![]const u8 {
    var parts: std.ArrayList([]const u8) = .empty;
    var dir = std.mem.splitScalar(u8, std.Io.Dir.path.dirnamePosix(from) orelse "", '/');
    while (dir.next()) |part| if (part.len != 0) try parts.append(a, part);
    var rest = std.mem.splitScalar(u8, imported, '/');
    while (rest.next()) |part| {
        if (part.len == 0 or std.mem.eql(u8, part, ".")) continue;
        if (std.mem.eql(u8, part, "..")) {
            _ = parts.pop();
        } else try parts.append(a, part);
    }
    return std.mem.join(a, "/", parts.items);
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
    const all_args = try init.minimal.args.toSlice(a);
    var err_buffer: [4096]u8 = undefined;
    var stderr = Io.File.stderr().writerStreaming(io, &err_buffer);
    const err = &stderr.interface;
    const readme = all_args.len > 1 and std.mem.eql(u8, all_args[1], "--readme");
    const args = if (readme) all_args[1..] else all_args;
    if (args.len > 2) {
        try err.writeAll("usage: coverage [--readme] [sdl tree]   (run from the repository root)\n");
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
    const report = try check(a, source, harvested.functions, sources, try readSdl(io, a, sdl, harvested.functions), err);
    if (report.problems != 0) {
        try err.print("coverage: {d} problem(s) in {s}\n", .{ report.problems, ledger_path });
        try err.flush();
        std.process.exit(1);
    }
    var out_buffer: [4096]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(io, &out_buffer);
    if (readme) printTable(report, &stdout.interface, err) catch |e| switch (e) {
        error.UngroupedHeader => {
            try err.flush();
            std.process.exit(1);
        },
        else => return e,
    } else {
        // The groups must hold every header in this mode as well, so that a
        // header SDL adds fails the check, not only the README's table.
        _ = byGroup(report, err) catch |e| switch (e) {
            error.UngroupedHeader => {
                try err.flush();
                std.process.exit(1);
            },
            else => return e,
        };
        try report.printTally(&stdout.interface);
    }
    try err.flush();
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
    \\        .{ .name = "SDL_B", .header = "SDL_a.h", .thread = .any, .rule = "It is safe to call this function from any thread, as long as it is.", .frees = true, .borrowed = false, .since = "3.2.0", .verdict = .wrapped, .platform = .android },
    \\        .{ .name = "SDL_C", .header = "SDL_c.h", .thread = .untagged, .frees = false, .borrowed = true, .since = "3.4.0", .family = "cee", .verdict = .open },
    \\        .{ .name = "SDL_D", .header = "SDL_c.h", .thread = .untagged, .frees = false, .borrowed = false, .since = "3.4.0", .thread_assigned = .any, .evidence = "src/d.c:5 pure", .verdict = .{ .raw = .{ .reason = .std, .by = "std.mem.eql", .text = "std.mem does it" } } },
    \\    },
    \\}
;

/// The API source `good_ledger` needs: its two `wrapped` functions called,
/// SDL_A, a main-thread function, after the main-thread assertion.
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
    \\/// Calls SDL_B.
    \\pub fn b() void {
    \\    c.a.SDL_B();
    \\}
    \\
;

/// The SDL `good_ledger`'s `.platform` needs: SDL_B is declared for
/// Android alone, and a stub elsewhere.
const good_sdl: platform.Sdl = .{
    .headers = &.{.{ .path = "SDL_a.h", .text = "#ifdef SDL_PLATFORM_ANDROID\nextern SDL_DECLSPEC char * SDLCALL SDL_B(void);\n#endif\n" }},
    .sources = &.{.{ .path = "src/b.c", .text = "#ifndef SDL_PLATFORM_ANDROID\nchar *SDL_B(void)\n{\n    SDL_Unsupported();\n    return NULL;\n}\n#endif\n" }},
};

/// Runs `check` on `ledger`, returning the report and what it wrote.
fn run(a: Allocator, ledger: []const u8) !struct { Report, []const u8 } {
    return runWith(a, ledger, &.{.{ .path = "src/a.zig", .text = good_source }});
}

/// Runs `check` on `ledger` and the API sources `sources`.
fn runWith(a: Allocator, ledger: []const u8, sources: []const Source) !struct { Report, []const u8 } {
    var out: Io.Writer.Allocating = .init(a);
    const source = try a.dupeSentinel(u8, ledger, 0);
    const report = try check(a, source, &test_functions, sources, good_sdl, &out.writer);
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

test "a ledger that matches the harvest passes, and the tally counts what one platform alone has" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const report, const text = try run(arena.allocator(), good_ledger);
    try std.testing.expectEqualStrings("", text);
    try std.testing.expectEqual(0, report.problems);
    try std.testing.expectEqual(5, report.names);
    try std.testing.expectEqual(2, report.wrapped);
    try std.testing.expectEqual(1, report.one_platform);
    try std.testing.expectEqual(1, report.raw_std);
    try std.testing.expectEqual(1, report.open);
    try std.testing.expectEqual(1, report.exempt);
    try std.testing.expectEqual(2, report.thread.get(.untagged));
    try std.testing.expectEqual(1, report.assigned.get(.object));
    try std.testing.expectEqual(1, report.assigned.get(.any));
    var line: Io.Writer.Allocating = .init(arena.allocator());
    try report.printTally(&line.writer);
    try std.testing.expect(std.mem.find(u8, line.written(), "done 3 (wrapped 2, 1 of them on one platform alone, raw std 1, raw superseded 0), open 1, exempt 1") != null);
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
    try expectRefused(try replaceOnce(a, good_ledger, ".reason = .std", ".reason = .platform"), &.{"SDL_D: raw reason .platform"});
    try expectRefused(try replaceOnce(a, good_ledger, ".text = \"std.mem does it\"", ".text = \"\""), &.{"SDL_D: verdict .raw needs non-empty .text"});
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

test "a public function that names an error it cannot return is refused" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const accepted = [_][]const u8{
        "pub fn f(n: usize) (Error || err.TooLong)!void {\n    if (n > 9) return error.TooLong;\n}\n",
        "pub fn f(n: usize) (Error || err.TooLong)!void {\n    try other(n);\n}\n",
        "pub fn f() Error!void {\n    return other();\n}\n",
        // Not public, or by a name of its own: neither is read.
        "fn f() err.TooLong!void {}\n",
        "pub fn f() CreateError!void {}\n",
    };
    for (accepted) |function| {
        const report, const text = try runWith(a, good_ledger, &.{ .{ .path = "src/a.zig", .text = good_source }, .{ .path = "src/b.zig", .text = try a.dupeSentinel(u8, function, 0) } });
        try std.testing.expectEqualStrings("", text);
        try std.testing.expectEqual(0, report.problems);
    }
    const refused = [_]struct { [:0]const u8, []const u8 }{
        .{ "pub fn f(n: usize) (Error || err.TooLong)!void {\n    return other(n);\n}\n", "src/b.zig: line 1: pub fn f says it can return error.TooLong" },
        .{ "\npub fn g() err.NotSupported!void {\n    // error.NotSupported\n    return error.TooLong;\n}\n", "src/b.zig: line 2: pub fn g says it can return error.NotSupported" },
    };
    for (refused) |case| {
        try expectRefusedWith(good_ledger, &.{ .{ .path = "src/a.zig", .text = good_source }, .{ .path = "src/b.zig", .text = case[0] } }, &.{case[1]});
    }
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

/// API sources for the `.by` tests: a root that imports, aliases and hides,
/// `good_source` with a container, and a nested file that imports back up.
const by_sources = [_]Source{
    .{ .path = "src/zplatform.zig", .text =
    \\pub const a = @import("a.zig");
    \\pub const @"error" = @import("nested/error.zig");
    \\pub const Thing = a.Inner;
    \\pub const Loop = Loop;
    \\const hidden = @import("a.zig");
    \\pub const io = @import("std");
    \\
    },
    .{ .path = "src/a.zig", .text = good_source ++
        \\
        \\pub const Inner = struct {
        \\    field: u8,
        \\    pub fn deep() void {}
        \\    fn private() void {}
        \\};
        \\const secret = 1;
        \\
    },
    .{ .path = "src/nested/error.zig", .text =
    \\pub fn setError() void {}
    \\pub const up = @import("../a.zig");
    \\
    },
};

/// `good_ledger` with SDL_D superseded by `by`.
fn supersededBy(a: Allocator, by: []const u8) ![]const u8 {
    return replaceOnce(a, good_ledger, ".reason = .std, .by = \"std.mem.eql\"", try a.print(".reason = .superseded, .by = \"{s}\"", .{by}));
}

test "a raw verdict names its replacement in .by" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectRefused(try replaceOnce(a, good_ledger, ".by = \"std.mem.eql\", ", ""), &.{"SDL_D: verdict .raw .std needs .by"});
    try expectRefused(try replaceOnce(a, good_ledger, ".by = \"std.mem.eql\"", ".by = \" \""), &.{"SDL_D: verdict .raw .std needs .by"});
    try expectRefused(try replaceOnce(a, good_ledger, "std.mem.eql", "mem.eql"), &.{"SDL_D: verdict .raw .std names .by \"mem.eql\", which is not a path starting std."});
    try expectRefused(try replaceOnce(a, good_ledger, "std.mem.eql", "std"), &.{"which is not a path starting std."});
    try expectRefused(try replaceOnce(a, good_ledger, "std.mem.eql", "std.mem.eql(x)"), &.{"which is not a dotted path of identifiers"});
    try expectRefused(try replaceOnce(a, good_ledger, "std.mem.eql", "std..eql"), &.{"which is not a dotted path of identifiers"});
}

test "a std verdict may name a builtin, with its @ and spelled as the language has it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const report, const text = try run(a, try replaceOnce(a, good_ledger, "std.mem.eql", "@memmove"));
    try std.testing.expectEqualStrings("", text);
    try std.testing.expectEqual(1, report.raw_std);
    for ([_][]const u8{ "@memmoves", "@", "@memmove.x" }) |by|
        try expectRefused(try replaceOnce(a, good_ledger, "std.mem.eql", by), &.{ by, "which is not a builtin of the language" });
    try expectRefused(try replaceOnce(a, good_ledger, "std.mem.eql", "memcpy"), &.{"\"memcpy\", which is not a path starting std. or a builtin with its @"});
    // A builtin replaces nothing for a superseded verdict.
    try expectRefused(try supersededBy(a, "@memmove"), &.{"\"@memmove\", which is not a path starting zplatform."});
}

test "a path may quote a name, anywhere in it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // As the ledger writes them, a quote inside a ZON string escaped.
    for ([_][]const u8{ "std.hash.crc.@\\\"CRC-16/ARC\\\"", "std.@\\\"a.b\\\".c" }) |by| {
        const report, const text = try run(a, try replaceOnce(a, good_ledger, "std.mem.eql", by));
        try std.testing.expectEqualStrings("", text);
        try std.testing.expectEqual(1, report.raw_std);
    }
    for ([_][]const u8{
        "std.hash.crc.@\\\"CRC-16/ARC", // not closed
        "std.hash.crc.@\\\"\\\"", // no name
        "std.hash.crc.@\\\"CRC-16/ARC\\\"x", // more after it
        "std.hash.crc.CRC-16/ARC", // not quoted
    }) |by| try expectRefused(try replaceOnce(a, good_ledger, "std.mem.eql", by), &.{"which is not a dotted path of identifiers and quoted names"});

    // The names are those inside the quotes.
    const names = (try pathNames(a, "crc.@\"CRC-16/ARC\".@\"a.b\".c")).?;
    try std.testing.expectEqual(4, names.len);
    for ([_][]const u8{ "crc", "CRC-16/ARC", "a.b", "c" }, names) |want, name| try std.testing.expectEqualStrings(want, name);
    // A path the check resolves finds a quoted name, or refuses it.
    const report, const text = try runWith(a, try supersededBy(a, "zplatform.@\\\"error\\\".setError"), &by_sources);
    try std.testing.expectEqualStrings("", text);
    try std.testing.expectEqual(1, report.raw_superseded);
    try expectRefusedWith(try supersededBy(a, "zplatform.@\\\"no-such\\\""), &by_sources, &.{"src/zplatform.zig declares no no-such"});
}

test "a .platform is a wrapper's, and names one of the three" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectRefused(try replaceOnce(a, good_ledger, ".platform = .android", ".platform = .haiku"), &.{"SDL_B: .platform must be one of .android, .ios, .gdk"});
    try expectRefused(try replaceOnce(a, good_ledger, ".verdict = .wrapped, .platform", ".verdict = .open, .platform"), &.{"SDL_B: has .platform, which says where a wrapper exists, but its verdict is not .wrapped"});
}

test "a .platform is refused where SDL has the function elsewhere" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var out: Io.Writer.Allocating = .init(a);
    var sdl = good_sdl;
    sdl.sources = &.{.{ .path = "src/b.c", .text = "char *SDL_B(void)\n{\n    return Work();\n}\n" }};
    const report = try check(a, good_ledger, &test_functions, &.{.{ .path = "src/a.zig", .text = good_source }}, sdl, &out.writer);
    try std.testing.expectEqual(1, report.problems);
    try std.testing.expect(std.mem.find(u8, out.written(), "SDL_B: has .platform = .android, but SDL is not shown to have it there alone: src/b.c:1 defines it on linux") != null);
    // Another platform than the one the header declares it for.
    try expectRefused(try replaceOnce(a, good_ledger, ".platform = .android", ".platform = .ios"), &.{"SDL_B: has .platform = .ios, but SDL is not shown to have it there alone: SDL_a.h does not declare it for ios"});
}

test "the sources every target compiles are read from the build's list" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const names = try commonSources(arena.allocator(), "const x = \"x.c\";\npub const common_sources = [_][]const u8{\n    \"SDL.c\",\n    \"core/a.c\",\n};\nconst y = [_][]const u8{\"y.c\"};\n");
    try std.testing.expectEqual(2, names.len);
    try std.testing.expectEqualStrings("SDL.c", names[0]);
    try std.testing.expectEqualStrings("core/a.c", names[1]);
    try std.testing.expectError(error.NoCommonSources, commonSources(arena.allocator(), "const x = 1;\n"));
}

test {
    _ = platform;
}

test "a superseded verdict's .by resolves through the API sources" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{
        "zplatform.a",
        "zplatform.a.a",
        "zplatform.a.Inner.deep",
        "zplatform.a.Inner.field",
        "zplatform.Thing.deep",
        "zplatform.error.setError",
        "zplatform.error.up.Inner.deep",
    }) |by| {
        const report, const text = try runWith(a, try supersededBy(a, by), &by_sources);
        if (report.problems != 0) std.debug.print("{s}:\n{s}\n", .{ by, text });
        try std.testing.expectEqual(0, report.problems);
        try std.testing.expectEqual(1, report.raw_superseded);
    }
}

test "a superseded verdict whose .by names no zplatform declaration is refused" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const cases = [_]struct { []const u8, []const u8 }{
        .{ "zplatform.a.bogus", "\"zplatform.a.bogus\", which does not resolve: src/a.zig declares no bogus" },
        .{ "zplatform.bogus.a", "src/zplatform.zig declares no bogus" },
        .{ "zplatform.a.secret", "src/a.zig declares secret, but not pub" },
        .{ "zplatform.a.Inner.private", "src/a.zig declares fn private, but not pub" },
        .{ "zplatform.hidden.a", "src/zplatform.zig declares hidden, but not pub" },
        .{ "zplatform.a.a.inside", "a in src/a.zig is a function" },
        .{ "zplatform.a.Inner.field.x", "field in src/a.zig is a field" },
        .{ "zplatform.io.mem", "imports the module std, outside the API sources" },
        .{ "zplatform.Loop.x", "a cycle" },
        .{ "std.mem.eql", "names .by \"std.mem.eql\", which is not a path starting zplatform." },
        .{ "zplatform", "which is not a path starting zplatform." },
    };
    for (cases) |case| try expectRefusedWith(try supersededBy(a, case[0]), &by_sources, &.{ "SDL_D: verdict .raw .superseded", case[1] });
    // With no src/zplatform.zig among the sources, nothing resolves.
    try expectRefused(try supersededBy(a, "zplatform.a.a"), &.{"src/zplatform.zig is not an API source that parses"});
}

test "an import is found relative to the importing file" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("src/a.zig", try joinRelative(a, "src/zplatform.zig", "a.zig"));
    try std.testing.expectEqualStrings("src/video/window.zig", try joinRelative(a, "src/video.zig", "video/window.zig"));
    try std.testing.expectEqualStrings("src/surface.zig", try joinRelative(a, "src/video/window.zig", "../surface.zig"));
    try std.testing.expectEqualStrings("src/x.zig", try joinRelative(a, "src/zplatform.zig", "./x.zig"));
}

test "the README's table counts each header in its group, and refuses a header in no group" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var report: Report = .{};
    try report.by_header.put(a, "SDL_video.h", .{ .names = 3, .wrapped = 2, .open = 1 });
    try report.by_header.put(a, "SDL_messagebox.h", .{ .names = 1, .raw_superseded = 1 });
    try report.by_header.put(a, "SDL_system.h", .{ .names = 2, .raw_std = 1, .open = 1 });
    try report.by_header.put(a, "", .{ .names = 1, .exempt = 1 });
    var table: Io.Writer.Allocating = .init(a);
    var problems: Io.Writer.Allocating = .init(a);
    try printTable(report, &table.writer, &problems.writer);
    const text = table.written();
    try std.testing.expect(std.mem.find(u8, text, "| Video | 4 | 2 | 0 | 1 | 1 | 0 |\n") != null);
    try std.testing.expect(std.mem.find(u8, text, "| System | 2 | 0 | 1 | 0 | 1 | 0 |\n") != null);
    try std.testing.expect(std.mem.find(u8, text, "| " ++ no_header_row ++ " | 1 | 0 | 0 | 0 | 0 | 1 |\n") != null);
    try std.testing.expect(std.mem.find(u8, text, "| **Total** | **7** | **2** | **1** | **1** | **2** | **1** |\n") != null);
    try std.testing.expectEqualStrings("", problems.written());

    try report.by_header.put(a, "SDL_new.h", .{ .names = 1, .open = 1 });
    try std.testing.expectError(error.UngroupedHeader, printTable(report, &table.writer, &problems.writer));
    try std.testing.expect(std.mem.find(u8, problems.written(), "SDL_new.h declares functions and is in no group") != null);
}

test "a ledger's verdicts are counted by the header that declares each function" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const report, _ = try run(arena.allocator(), good_ledger);
    const a_h = report.by_header.get("SDL_a.h").?;
    try std.testing.expectEqual(2, a_h.names);
    try std.testing.expectEqual(2, a_h.wrapped);
    try std.testing.expectEqual(1, report.by_header.get("").?.exempt);
}
