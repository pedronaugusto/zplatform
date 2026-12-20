//! The harvester: what SDL's own headers say about each function it exports.
//!
//! It reads `src/dynapi/SDL_dynapi.sym` (the export list) and every
//! `include/SDL3/*.h` of an SDL tree, pairs each exported name with the
//! `extern SDL_DECLSPEC` declaration that declares it and the doc comment just
//! above that declaration, and derives, per function:
//!
//! - `header`: the header that declares it (none for `JNI_OnLoad`, which is
//!   Android's loader entry point and declared by no header);
//! - `thread` and `rule`: the class its `\threadsafety` paragraph states (see
//!   `classifyThread`), and that paragraph's text whenever it says more than
//!   the plain sentence of its class;
//! - `frees`: whether the doc tells the caller to pass what the function hands
//!   back (its result or an out-parameter) to `SDL_free` (see `free_phrases`);
//! - `borrowed`: whether the doc says what it hands back is SDL's memory, with a
//!   lifetime SDL decides (see `borrow_phrases`);
//! - `since`: the SDL version of its `\since` paragraph.
//!
//! `ci/coverage.zig` imports this file as the module `harvest` and compares
//! what it derives with `ci/ledger.zon`. Run on its own, it prints the derived
//! table as ledger entries (the derived fields and `.verdict = .open`), or with
//! `--report`, the totals, every phrase it matched and every case it could not
//! decide:
//!
//!     zig run tools/harvest.zig -- <sdl tree> [--report]
const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

/// The thread classes SDL's `\threadsafety` paragraphs state.
pub const Thread = enum {
    /// "This function should only be called on the main thread." and its variants.
    main,
    /// "It is safe to call this function from any thread", with or without a qualifier.
    any,
    /// Any other rule: an object's thread, one thread per object, not thread-safe at all.
    conditional,
    /// No `\threadsafety` paragraph.
    untagged,
};

/// What the headers say about one exported function.
pub const Function = struct {
    name: []const u8,
    /// The header that declares it, such as "SDL_video.h"; null when no header does.
    header: ?[]const u8,
    /// The line of its declaration in `header`, for reports; not part of the ledger.
    line: u32 = 0,
    thread: Thread = .untagged,
    /// The `\threadsafety` text, whitespace-collapsed, unless it is exactly the
    /// plain sentence of a main or any function; empty for untagged functions.
    rule: []const u8 = "",
    frees: bool = false,
    borrowed: bool = false,
    /// "3.2.0"; empty when there is no `\since` paragraph.
    since: []const u8 = "",
};

/// A case the harvester could not decide by its phrase lists. Each one is a
/// reason to read the doc comment and, if needed, extend a list.
pub const Ambiguity = struct {
    name: []const u8,
    what: []const u8,
};

pub const Result = struct {
    /// One per exported name, sorted by name.
    functions: []const Function,
    /// Phrase matches, indexed as `free_phrases` and `borrow_phrases`.
    free_hits: [free_phrases.len]u32,
    borrow_hits: [borrow_phrases.len]u32,
    ambiguities: []const Ambiguity,
    /// Declarations no export names (documentation-only declarations).
    unexported: []const []const u8,
};

/// The phrasings by which a doc tells the caller to free what it got with
/// `SDL_free`, as SDL 3.4's headers spell them. Matched case-insensitively
/// over the doc with its whitespace collapsed, `\sa` lines left out.
pub const free_phrases = [_][]const u8{
    "freed with SDL_free()", // "should be freed with", "must be freed with", "must still be freed with"
    "with SDL_free() when it is no longer needed", // "...should be freed with SDL_free() when..."
    "SDL_free() when it is no longer needed", // "...; call SDL_free() when..."
    "should be passed to SDL_free when no longer needed",
    "pass the returned pointer to SDL_free",
    "should call SDL_free() to dispose of it",
    "use SDL_free() to free",
    "deallocated by calling SDL_free()",
};

/// Phrasings that mention `SDL_free` and mean the caller must not call it.
pub const free_negations = [_][]const u8{
    "do NOT call SDL_free()", // SDL_MapGPUTransferBuffer
    "_not_ SDL_free()", // SDL_aligned_alloc: SDL_aligned_free() instead
};

/// The phrasings by which a doc says what it hands back belongs to SDL (or to
/// an object, a driver, the implementation) and stays valid only as long as SDL
/// says. Matched like `free_phrases`, but only in the body and `\returns`, not
/// in `\param` (where a borrowed input is described, not a result).
pub const borrow_phrases = [_][]const u8{
    "it is owned by SDL",
    "owned by the library",
    "pointer returned is owned by the",
    "pointer to an internal SDL array",
    "should not be freed by the caller",
    "The caller should not free it",
    "Do not free this surface",
    "should not be modified or freed by the application",
    "is managed by the implementation and must not be freed",
    "is managed by the implementation and should not be freed",
    "memory is owned by the graphics driver",
    "will remain valid until",
    "remains valid until",
    "This struct is valid until",
    "freed internally after calling",
    "This surface will be freed when the window is destroyed",
    "should make a copy if the value is needed after",
    "it will be freed when the reference count reaches 0",
    "The pointer becomes invalid when",
    "may come from a shared global cache",
    "is not protected and could potentially be freed",
};

/// The plain sentences of the main and any classes; any other text keeps its rule.
const main_plain = "This function should only be called on the main thread.";
const any_plain = "It is safe to call this function from any thread.";

/// Classifies a `\threadsafety` text (whitespace collapsed, command stripped).
pub fn classifyThread(text: []const u8) Thread {
    const main_marks = [_][]const u8{
        "should only be called on the main thread",
        "may only call this function from the main thread",
        "should be called only from the main thread",
    };
    for (main_marks) |m| if (containsIgnoreCase(text, m)) return .main;
    // An any-thread function: the sentence opens the paragraph, whatever
    // qualifier follows ("as long as...", "but...", "(as long as...)").
    const any_openers = [_][]const u8{
        "It is safe to call this function from any thread",
        "Obviously this function is safe to use from any thread",
        "This function is thread-safe, as long as",
    };
    for (any_openers) |o| if (std.ascii.startsWithIgnoreCase(text, o)) return .any;
    return .conditional;
}

/// The rule text a function's ledger entry keeps for its class.
pub fn ruleText(thread: Thread, text: []const u8) []const u8 {
    return switch (thread) {
        .main => if (std.mem.eql(u8, text, main_plain)) "" else text,
        .any => if (std.mem.eql(u8, text, any_plain)) "" else text,
        .conditional => text,
        .untagged => "",
    };
}

/// A parsed doc comment: its paragraphs, each with whitespace collapsed. A
/// paragraph starts at a blank line or a line that starts with a command.
const Doc = struct {
    paragraphs: []const []const u8,

    fn command(doc: Doc, name: []const u8) ?[]const u8 {
        for (doc.paragraphs) |p| {
            if (p.len > name.len and std.mem.startsWith(u8, p, name) and p[name.len] == ' ')
                return p[name.len + 1 ..];
        }
        return null;
    }
};

const Decl = struct {
    name: []const u8,
    line: u32,
    doc: ?Doc,
};

/// Parses one header's text into its `extern SDL_DECLSPEC` declarations, each
/// with the doc comment that ends on the line just before it (if any).
pub fn parseHeader(a: Allocator, text: []const u8, out: *std.ArrayList(Decl)) !void {
    var lines = std.mem.splitScalar(u8, text, '\n');
    var number: u32 = 0;
    var in_doc = false;
    var doc_lines: std.ArrayList([]const u8) = .empty;
    var pending: ?Doc = null;
    var decl: ?std.ArrayList(u8) = null;
    var decl_line: u32 = 0;
    while (lines.next()) |raw| {
        number += 1;
        const line = std.mem.trimEnd(u8, raw, " \t\r");
        if (decl) |*d| {
            try d.append(a, ' ');
            try d.appendSlice(a, line);
            if (std.mem.findScalar(u8, line, ';') != null) {
                try finishDecl(a, d.items, decl_line, pending, out);
                decl = null;
                pending = null;
            }
            continue;
        }
        const trimmed = std.mem.trimStart(u8, line, " \t");
        if (in_doc) {
            const end = std.mem.find(u8, trimmed, "*/");
            var body = if (end) |e| trimmed[0..e] else trimmed;
            if (std.mem.startsWith(u8, body, "*")) body = body[1..];
            if (std.mem.startsWith(u8, body, " ")) body = body[1..];
            try doc_lines.append(a, std.mem.trimEnd(u8, body, " \t"));
            if (end != null) {
                in_doc = false;
                pending = try buildDoc(a, doc_lines.items);
                doc_lines = .empty;
            }
            continue;
        }
        if (std.mem.startsWith(u8, trimmed, "/**")) {
            const rest = trimmed[3..];
            if (std.mem.find(u8, rest, "*/")) |e| {
                // A one-line doc comment: `/**< ... */` or `/** ... */`.
                _ = e;
                pending = null;
                continue;
            }
            in_doc = true;
            doc_lines = .empty;
            if (std.mem.trim(u8, rest, " ").len != 0) try doc_lines.append(a, std.mem.trim(u8, rest, " "));
            continue;
        }
        if (std.mem.startsWith(u8, trimmed, "extern SDL_DECLSPEC")) {
            if (std.mem.findScalar(u8, line, ';') != null) {
                try finishDecl(a, trimmed, number, pending, out);
                pending = null;
            } else {
                decl = .empty;
                try decl.?.appendSlice(a, trimmed);
                decl_line = number;
            }
            continue;
        }
        // Anything else between a doc comment and a declaration detaches the doc.
        if (trimmed.len != 0) pending = null;
    }
}

fn finishDecl(a: Allocator, text: []const u8, line: u32, doc: ?Doc, out: *std.ArrayList(Decl)) !void {
    const call = std.mem.find(u8, text, "SDLCALL") orelse return error.DeclarationWithoutSdlcall;
    const after = std.mem.trimStart(u8, text[call + "SDLCALL".len ..], " ");
    var end: usize = 0;
    while (end < after.len and (std.ascii.isAlphanumeric(after[end]) or after[end] == '_')) end += 1;
    if (end == 0) return error.DeclarationWithoutName;
    try out.append(a, .{ .name = try a.dupe(u8, after[0..end]), .line = line, .doc = doc });
}

fn buildDoc(a: Allocator, lines: []const []const u8) !Doc {
    var paragraphs: std.ArrayList([]const u8) = .empty;
    var current: std.ArrayList(u8) = .empty;
    for (lines) |line| {
        const t = std.mem.trim(u8, line, " \t");
        if (t.len == 0 or t[0] == '\\' or t[0] == '@') {
            if (current.items.len != 0) try paragraphs.append(a, try current.toOwnedSlice(a));
            current = .empty;
            if (t.len == 0) continue;
        }
        if (current.items.len != 0) try current.append(a, ' ');
        try appendCollapsed(a, &current, t);
    }
    if (current.items.len != 0) try paragraphs.append(a, try current.toOwnedSlice(a));
    return .{ .paragraphs = try paragraphs.toOwnedSlice(a) };
}

fn appendCollapsed(a: Allocator, out: *std.ArrayList(u8), text: []const u8) !void {
    var space = false;
    for (text) |c| {
        if (c == ' ' or c == '\t') {
            space = true;
            continue;
        }
        if (space and out.items.len != 0 and out.items[out.items.len - 1] != ' ') try out.append(a, ' ');
        space = false;
        try out.append(a, c);
    }
}

/// The doc's text for phrase matching: every paragraph but `\sa` (and, when
/// `with_params` is false, but `\param`), joined by single spaces.
fn docText(a: Allocator, doc: Doc, with_params: bool) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (doc.paragraphs) |p| {
        if (std.mem.startsWith(u8, p, "\\sa ")) continue;
        if (!with_params and std.mem.startsWith(u8, p, "\\param ")) continue;
        if (out.items.len != 0) try out.append(a, ' ');
        try out.appendSlice(a, p);
    }
    return out.toOwnedSlice(a);
}

pub fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    return std.ascii.findIgnoreCase(haystack, needle) != null;
}

/// Derives a function's fields from its doc. `hits` count phrase matches; an
/// ambiguity is appended when a doc mentions `SDL_free` in a way no list covers.
fn derive(a: Allocator, f: *Function, doc: Doc, free_hits: []u32, borrow_hits: []u32, ambiguities: *std.ArrayList(Ambiguity)) !void {
    if (doc.command("\\threadsafety")) |text| {
        f.thread = classifyThread(text);
        f.rule = ruleText(f.thread, text);
    }
    if (doc.command("\\since")) |text| {
        const marker = "since SDL ";
        if (std.mem.find(u8, text, marker)) |i| {
            f.since = std.mem.trimEnd(u8, text[i + marker.len ..], ".");
        } else {
            f.since = text;
            try ambiguities.append(a, .{ .name = f.name, .what = try std.fmt.allocPrint(a, "\\since without a version: \"{s}\"", .{text}) });
        }
    } else try ambiguities.append(a, .{ .name = f.name, .what = "no \\since paragraph" });

    const all = try docText(a, doc, true);
    // Frees: every mention of SDL_free must lie inside a phrase of one list or
    // the other; a mention outside them all is reported, never guessed at.
    var positive = false;
    var negative = false;
    var mentions: std.ArrayList(usize) = .empty;
    var at: usize = 0;
    while (std.mem.findPos(u8, all, at, "SDL_free")) |i| {
        at = i + "SDL_free".len;
        if (at < all.len and (std.ascii.isAlphanumeric(all[at]) or all[at] == '_')) continue;
        try mentions.append(a, i);
    }
    const covered = try a.alloc(bool, mentions.items.len);
    @memset(covered, false);
    for (free_phrases ++ free_negations, 0..) |p, k| {
        var from: usize = 0;
        var matched = false;
        while (std.ascii.findIgnoreCasePos(all, from, p)) |i| {
            from = i + p.len;
            matched = true;
            for (mentions.items, covered) |m, *c| {
                if (m >= i and m < i + p.len) c.* = true;
            }
        }
        if (!matched) continue;
        if (k < free_phrases.len) {
            free_hits[k] += 1;
            positive = true;
        } else negative = true;
    }
    if (positive and negative) {
        try ambiguities.append(a, .{ .name = f.name, .what = "doc both tells the caller to SDL_free and not to" });
    }
    for (covered) |c| if (!c) {
        try ambiguities.append(a, .{ .name = f.name, .what = "mentions SDL_free in a phrasing no list covers" });
        break;
    };
    f.frees = positive and !negative;

    const body = try docText(a, doc, false);
    var borrowed = false;
    for (borrow_phrases, 0..) |p, i| {
        if (containsIgnoreCase(body, p)) {
            borrow_hits[i] += 1;
            borrowed = true;
        }
    }
    f.borrowed = borrowed;
    if (f.frees and f.borrowed) {
        try ambiguities.append(a, .{ .name = f.name, .what = "doc says both caller-frees and SDL-owned" });
    }
}

/// The `JNI_OnLoad`-like names: exported, declared by no header.
pub const headerless = [_][]const u8{"JNI_OnLoad"};

/// Harvests the SDL tree at `sdl`. Everything is allocated in `a`, an arena.
pub fn harvest(io: Io, a: Allocator, sdl: Io.Dir) !Result {
    const sym = try sdl.readFileAlloc(io, "src/dynapi/SDL_dynapi.sym", a, .limited(1 << 20));
    var names: std.ArrayList([]const u8) = .empty;
    var sym_lines = std.mem.splitScalar(u8, sym, '\n');
    while (sym_lines.next()) |raw| {
        const t = std.mem.trim(u8, raw, " \t\r");
        if (t.len < 2 or t[t.len - 1] != ';') continue;
        const name = t[0 .. t.len - 1];
        if (!isIdentifier(name) or std.mem.eql(u8, name, "SDL_DYNAPI_entry")) continue;
        try names.append(a, name);
    }

    var include = try sdl.openDir(io, "include/SDL3", .{ .iterate = true });
    defer include.close(io);
    var headers: std.ArrayList([]const u8) = .empty;
    var it = include.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".h")) continue;
        try headers.append(a, try a.dupe(u8, entry.name));
    }
    std.mem.sort([]const u8, headers.items, {}, lessThan);

    const Found = struct { header: []const u8, decl: Decl };
    var by_name: std.StringHashMapUnmanaged(Found) = .empty;
    var all_decls: std.ArrayList([]const u8) = .empty;
    for (headers.items) |header| {
        const text = try include.readFileAlloc(io, header, a, .limited(8 << 20));
        var decls: std.ArrayList(Decl) = .empty;
        try parseHeader(a, text, &decls);
        for (decls.items) |d| {
            const gop = try by_name.getOrPut(a, d.name);
            if (gop.found_existing) return error.DeclaredTwice;
            gop.value_ptr.* = .{ .header = header, .decl = d };
            try all_decls.append(a, d.name);
        }
    }

    var exported: std.StringHashMapUnmanaged(void) = .empty;
    for (names.items) |n| try exported.put(a, n, {});
    var unexported: std.ArrayList([]const u8) = .empty;
    for (all_decls.items) |n| if (!exported.contains(n)) try unexported.append(a, n);
    std.mem.sort([]const u8, unexported.items, {}, lessThan);

    var result: Result = .{
        .functions = &.{},
        .free_hits = @splat(0),
        .borrow_hits = @splat(0),
        .ambiguities = &.{},
        .unexported = unexported.items,
    };
    var functions: std.ArrayList(Function) = .empty;
    var ambiguities: std.ArrayList(Ambiguity) = .empty;
    for (names.items) |name| {
        var f: Function = .{ .name = name, .header = null };
        if (by_name.get(name)) |found| {
            f.header = found.header;
            f.line = found.decl.line;
            if (found.decl.doc) |doc| {
                try derive(a, &f, doc, &result.free_hits, &result.borrow_hits, &ambiguities);
            } else try ambiguities.append(a, .{ .name = name, .what = "declared with no doc comment" });
        } else {
            var known = false;
            for (headerless) |h| known = known or std.mem.eql(u8, h, name);
            if (!known) return error.ExportedButUndeclared;
        }
        try functions.append(a, f);
    }
    std.mem.sort(Function, functions.items, {}, functionLessThan);
    for (functions.items[1..], functions.items[0 .. functions.items.len - 1]) |f, prev| {
        if (std.mem.eql(u8, f.name, prev.name)) return error.ExportedTwice;
    }
    result.functions = functions.items;
    result.ambiguities = ambiguities.items;
    return result;
}

fn isIdentifier(s: []const u8) bool {
    if (s.len == 0 or std.ascii.isDigit(s[0])) return false;
    for (s) |c| if (!std.ascii.isAlphanumeric(c) and c != '_') return false;
    return true;
}

fn lessThan(_: void, l: []const u8, r: []const u8) bool {
    return std.mem.lessThan(u8, l, r);
}

fn functionLessThan(_: void, l: Function, r: Function) bool {
    return std.mem.lessThan(u8, l.name, r.name);
}

/// Per-class totals of a harvest.
pub const Tally = struct {
    thread: std.EnumArray(Thread, u32) = .initFill(0),
    frees: u32 = 0,
    borrowed: u32 = 0,
    headerless: u32 = 0,
};

pub fn tally(functions: []const Function) Tally {
    var t: Tally = .{};
    for (functions) |f| {
        if (f.header == null) {
            t.headerless += 1;
            continue;
        }
        t.thread.getPtr(f.thread).* += 1;
        if (f.frees) t.frees += 1;
        if (f.borrowed) t.borrowed += 1;
    }
    return t;
}

/// Writes `s` as a Zig string literal.
pub fn writeString(w: *Io.Writer, s: []const u8) !void {
    try w.writeByte('"');
    for (s) |c| switch (c) {
        '"' => try w.writeAll("\\\""),
        '\\' => try w.writeAll("\\\\"),
        '\n' => try w.writeAll("\\n"),
        else => if (c < 0x20 or c == 0x7f) try w.print("\\x{x:0>2}", .{c}) else try w.writeByte(c),
    };
    try w.writeByte('"');
}

/// Prints the derived table in `ci/ledger.zon`'s shape: no families, each
/// function with its derived fields and `.verdict = .open`. The human fields
/// (verdicts, thread assignments, families) are then written by hand.
fn printLedger(w: *Io.Writer, result: Result) !void {
    try w.writeAll(".{\n    .families = .{},\n    .functions = .{\n");
    for (result.functions) |f| {
        try w.writeAll("        .{\n            .name = ");
        try writeString(w, f.name);
        try w.writeAll(",\n");
        if (f.header) |h| {
            try w.writeAll("            .header = ");
            try writeString(w, h);
            try w.print(",\n            .thread = .{f},\n", .{std.zig.fmtId(@tagName(f.thread))});
            if (f.rule.len != 0) {
                try w.writeAll("            .rule = ");
                try writeString(w, f.rule);
                try w.writeAll(",\n");
            }
            try w.print("            .frees = {},\n            .borrowed = {},\n            .since = ", .{ f.frees, f.borrowed });
            try writeString(w, f.since);
            try w.writeAll(",\n");
        }
        try w.writeAll("            .verdict = .open,\n        },\n");
    }
    try w.writeAll("    },\n}\n");
}

fn printReport(w: *Io.Writer, result: Result) !void {
    const t = tally(result.functions);
    try w.print("{d} exported names; {d} declared by no header\n", .{ result.functions.len, t.headerless });
    try w.print("thread: main {d}, any {d}, conditional {d}, untagged {d}\n", .{
        t.thread.get(.main), t.thread.get(.any), t.thread.get(.conditional), t.thread.get(.untagged),
    });
    try w.print("caller frees {d}, borrowed {d}\n", .{ t.frees, t.borrowed });
    try w.writeAll("free phrases:\n");
    for (free_phrases, result.free_hits) |p, n| try w.print("  {d:>4}  {s}\n", .{ n, p });
    try w.writeAll("borrow phrases (functions matching):\n");
    for (borrow_phrases, result.borrow_hits) |p, n| try w.print("  {d:>4}  {s}\n", .{ n, p });
    try w.writeAll("frees:\n");
    for (result.functions) |f| if (f.frees) try w.print("  {s}\n", .{f.name});
    try w.writeAll("borrowed:\n");
    for (result.functions) |f| if (f.borrowed) try w.print("  {s}\n", .{f.name});
    try w.writeAll("rules:\n");
    for (result.functions) |f| if (f.rule.len != 0) try w.print("  {t} {s}: {s}\n", .{ f.thread, f.name, f.rule });
    try w.writeAll("untagged:\n");
    for (result.functions) |f| if (f.header != null and f.thread == .untagged) try w.print("  {s} {s}:{d}\n", .{ f.name, f.header.?, f.line });
    try w.print("declared but not exported: {d}\n", .{result.unexported.len});
    for (result.unexported) |n| try w.print("  {s}\n", .{n});
    try w.print("ambiguities: {d}\n", .{result.ambiguities.len});
    for (result.ambiguities) |x| try w.print("  {s}: {s}\n", .{ x.name, x.what });
}

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(a);
    var buffer: [64 * 1024]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(io, &buffer);
    const out = &stdout.interface;
    if (args.len < 2 or args.len > 3 or (args.len == 3 and !std.mem.eql(u8, args[2], "--report"))) {
        var err = Io.File.stderr().writerStreaming(io, &.{});
        try err.interface.writeAll("usage: harvest <sdl tree> [--report]\n");
        std.process.exit(2);
    }
    var sdl = try Io.Dir.cwd().openDir(io, args[1], .{});
    defer sdl.close(io);
    const result = try harvest(io, a, sdl);
    if (args.len == 3) try printReport(out, result) else try printLedger(out, result);
    try out.flush();
}

test "classifyThread: the stated classes" {
    try std.testing.expectEqual(Thread.main, classifyThread(main_plain));
    try std.testing.expectEqual(Thread.main, classifyThread("You may only call this function from the main thread."));
    try std.testing.expectEqual(Thread.main, classifyThread("This function should be called only from the main thread. The callback may be invoked from the same thread or from a different one, depending on the OS's constraints."));
    try std.testing.expectEqual(Thread.any, classifyThread(any_plain));
    try std.testing.expectEqual(Thread.any, classifyThread("It is safe to call this function from any thread, as long as the palette is not modified."));
    try std.testing.expectEqual(Thread.any, classifyThread("It is safe to call this function from any thread (as long as a unique GL context was made current for that thread)."));
    try std.testing.expectEqual(Thread.any, classifyThread("This function is thread-safe, as long as the state pointer isn't shared between threads."));
    try std.testing.expectEqual(Thread.conditional, classifyThread("This function should be called on the thread that created the renderer."));
    try std.testing.expectEqual(Thread.conditional, classifyThread("If `populated` is false, it is safe to call this function from any thread, otherwise it is safe if no other threads are calling setenv() or unsetenv()"));
    try std.testing.expectEqual(Thread.conditional, classifyThread("This function is not thread safe."));
}

test "ruleText keeps only what says more than the plain sentence" {
    try std.testing.expectEqualStrings("", ruleText(.main, main_plain));
    try std.testing.expectEqualStrings("", ruleText(.any, any_plain));
    const q = "It is safe to call this function from any thread, as long as the palette is not modified.";
    try std.testing.expectEqualStrings(q, ruleText(.any, q));
}

test "parseHeader pairs each declaration with the doc just above it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text =
        \\/**
        \\ * Gets a thing.
        \\ *
        \\ * \returns a thing; call SDL_free() when it is no longer
        \\ *          needed.
        \\ *
        \\ * \threadsafety It is safe to call this function from any thread, as long
        \\ *               as nobody minds.
        \\ *
        \\ * \since This function is available since SDL 3.4.0.
        \\ */
        \\extern SDL_DECLSPEC char * SDLCALL SDL_GetThing(int a,
        \\                                                int b);
        \\
        \\int unrelated;
        \\extern SDL_DECLSPEC void SDLCALL SDL_Undocumented(void);
    ;
    var decls: std.ArrayList(Decl) = .empty;
    try parseHeader(a, text, &decls);
    try std.testing.expectEqual(2, decls.items.len);
    try std.testing.expectEqualStrings("SDL_GetThing", decls.items[0].name);
    try std.testing.expectEqual(12, decls.items[0].line);
    try std.testing.expect(decls.items[1].doc == null);

    var f: Function = .{ .name = "SDL_GetThing", .header = "SDL_thing.h" };
    var fh: [free_phrases.len]u32 = @splat(0);
    var bh: [borrow_phrases.len]u32 = @splat(0);
    var amb: std.ArrayList(Ambiguity) = .empty;
    try derive(a, &f, decls.items[0].doc.?, &fh, &bh, &amb);
    try std.testing.expectEqual(Thread.any, f.thread);
    try std.testing.expectEqualStrings("It is safe to call this function from any thread, as long as nobody minds.", f.rule);
    try std.testing.expect(f.frees);
    try std.testing.expect(!f.borrowed);
    try std.testing.expectEqualStrings("3.4.0", f.since);
    try std.testing.expectEqual(0, amb.items.len);
}

test "derive: a negated SDL_free is not a free, an unknown phrasing is reported" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var fh: [free_phrases.len]u32 = @splat(0);
    var bh: [borrow_phrases.len]u32 = @splat(0);
    var amb: std.ArrayList(Ambiguity) = .empty;

    const negated = try buildDoc(a, &.{ "The memory is owned by the graphics driver - do NOT call SDL_free() on the", "returned pointer.", "", "\\since This function is available since SDL 3.4.0." });
    var f: Function = .{ .name = "SDL_A", .header = "SDL_a.h" };
    try derive(a, &f, negated, &fh, &bh, &amb);
    try std.testing.expect(!f.frees);
    try std.testing.expect(f.borrowed);
    try std.testing.expectEqual(0, amb.items.len);

    const odd = try buildDoc(a, &.{ "Hand the result to SDL_free eventually.", "", "\\since This function is available since SDL 3.4.0." });
    var g: Function = .{ .name = "SDL_B", .header = "SDL_b.h" };
    try derive(a, &g, odd, &fh, &bh, &amb);
    try std.testing.expect(!g.frees);
    try std.testing.expectEqual(1, amb.items.len);
    try std.testing.expectEqualStrings("SDL_B", amb.items[0].name);
}

test "a borrowed input is not a borrowed result" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var fh: [free_phrases.len]u32 = @splat(0);
    var bh: [borrow_phrases.len]u32 = @splat(0);
    var amb: std.ArrayList(Ambiguity) = .empty;
    const doc = try buildDoc(a, &.{ "Use this function to prepare a read-only memory buffer for use with", "SDL_IOStream; the pointer you provide must remain valid until you close the stream.", "", "\\since This function is available since SDL 3.2.0." });
    var f: Function = .{ .name = "SDL_IOFromConstMem", .header = "SDL_iostream.h" };
    try derive(a, &f, doc, &fh, &bh, &amb);
    try std.testing.expect(!f.borrowed);
}
