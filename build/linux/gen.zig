//! The generator for the Linux system headers that upstream makes with a
//! script rather than a template. It is built for the host and run by
//! `build/linux.zig`. Each subcommand reads the upstream script or template
//! from the pinned source and does what that script does, for the inputs
//! SDL's Linux build reaches; tests/linux holds the upstream build's own
//! output for x86_64-linux-gnu, and build/linux/configured_test.zig compares.
//!
//!   glib-versions   <gen-visibility-macros.py> <gversionmacros.h.in> <glib version> <out>
//!   glib-visibility <gen-visibility-macros.py> <NAMESPACE> <glib version> <out>
//!       glib's tools/gen-visibility-macros.py: its C text is read from the
//!       script's own f-strings, so a new glib brings its new text along.
//!   mkenums <out> <template> [--identifier-prefix P] [--meson-files <meson.build> <list,...>]
//!           [--input-dir=<dir>] [file ...]
//!       glib's gobject/glib-mkenums, header productions only (file-header,
//!       file-production, enumeration-production, value-header, value-tail,
//!       file-tail). `--meson-files` takes the input headers from the named
//!       `NAME = files(...)` lists of a meson.build, as meson would pass them.
//!   alsa-asoundlib <configure.ac> <include dir> <out>
//!       alsa-lib's configure.ac, the shell block that writes asoundlib.h, run
//!       for Linux (endian.h, every component built).
//!   alsa-version <include/Makefile.am> <version> <out>
//!       alsa-lib's include/Makefile.am, the stamp-vh rule that echoes version.h.
const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 2) fatal("usage: gen <subcommand> ...", .{});
    const cmd = args[1];
    const rest = args[2..];

    if (std.mem.eql(u8, cmd, "glib-versions")) {
        if (rest.len != 4) fatal("usage: gen glib-versions <script> <in> <version> <out>", .{});
        const script = try readFile(io, arena, rest[0]);
        const input = try readFile(io, arena, rest[1]);
        const out = try glibVersions(arena, script, input, try minorOf(rest[2]));
        try writeFile(io, rest[3], out);
    } else if (std.mem.eql(u8, cmd, "glib-visibility")) {
        if (rest.len != 4) fatal("usage: gen glib-visibility <script> <NS> <version> <out>", .{});
        const script = try readFile(io, arena, rest[0]);
        const out = try glibVisibility(arena, script, rest[1], try minorOf(rest[2]));
        try writeFile(io, rest[3], out);
    } else if (std.mem.eql(u8, cmd, "mkenums")) {
        if (rest.len < 2) fatal("usage: gen mkenums <out> <template> [options] [files]", .{});
        var opts: MkenumsOptions = .{};
        var files: std.ArrayList(InputFile) = .empty;
        var i: usize = 2;
        while (i < rest.len) : (i += 1) {
            const a = rest[i];
            if (std.mem.eql(u8, a, "--identifier-prefix")) {
                i += 1;
                opts.idprefix = rest[i];
            } else if (std.mem.eql(u8, a, "--meson-files")) {
                const meson_path = rest[i + 1];
                const lists = rest[i + 2];
                i += 2;
                const meson = try readFile(io, arena, meson_path);
                const dir = std.fs.path.dirname(meson_path) orelse ".";
                var it = std.mem.splitScalar(u8, lists, ',');
                while (it.next()) |list| {
                    const names = try mesonFilesList(arena, meson, list);
                    if (names.len == 0) fatal("{s}: no `{s} = files(...)` list", .{ meson_path, list });
                    for (names) |n| try files.append(arena, .{
                        .path = try std.fs.path.join(arena, &.{ dir, n }),
                        .name = n,
                    });
                }
            } else if (std.mem.startsWith(u8, a, "--input-dir=")) {
                // Only there so the build system tracks the directory the
                // --meson-files headers are read from.
            } else {
                try files.append(arena, .{ .path = a, .name = std.fs.path.basename(a) });
            }
        }
        const template = try readFile(io, arena, rest[1]);
        for (files.items) |*f| f.contents = try readFile(io, arena, f.path);
        const out = try mkenums(arena, template, files.items, opts);
        try writeFile(io, rest[0], out);
    } else if (std.mem.eql(u8, cmd, "alsa-asoundlib")) {
        if (rest.len != 3) fatal("usage: gen alsa-asoundlib <configure.ac> <include dir> <out>", .{});
        const configure = try readFile(io, arena, rest[0]);
        const head = try readFile(io, arena, try std.fs.path.join(arena, &.{ rest[1], "asoundlib-head.h" }));
        const tail = try readFile(io, arena, try std.fs.path.join(arena, &.{ rest[1], "asoundlib-tail.h" }));
        const out = try alsaAsoundlib(arena, configure, head, tail);
        try writeFile(io, rest[2], out);
    } else if (std.mem.eql(u8, cmd, "alsa-version")) {
        if (rest.len != 3) fatal("usage: gen alsa-version <Makefile.am> <version> <out>", .{});
        const makefile = try readFile(io, arena, rest[0]);
        const out = try alsaVersion(arena, makefile, rest[1]);
        try writeFile(io, rest[2], out);
    } else {
        fatal("unknown subcommand {s}", .{cmd});
    }
}

fn fatal(comptime fmt: []const u8, args: anytype) noreturn {
    std.debug.print("gen: " ++ fmt ++ "\n", args);
    std.process.exit(1);
}

fn readFile(io: Io, arena: Allocator, path: []const u8) ![]u8 {
    return Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(64 << 20)) catch |err|
        fatal("cannot read {s}: {t}", .{ path, err });
}

fn writeFile(io: Io, path: []const u8, data: []const u8) !void {
    Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = data }) catch |err|
        fatal("cannot write {s}: {t}", .{ path, err });
}

fn minorOf(version: []const u8) !u32 {
    var it = std.mem.splitScalar(u8, version, '.');
    const major = it.next() orelse fatal("bad glib version {s}", .{version});
    if (!std.mem.eql(u8, major, "2")) fatal("glib major version is not 2: {s}", .{version});
    const minor = it.next() orelse fatal("bad glib version {s}", .{version});
    return std.fmt.parseInt(u32, minor, 10);
}

// ---------------------------------------------------------------------------
// glib: tools/gen-visibility-macros.py

/// The body of the `index`-th f-string (`f"""...""""`) after `def <func>(`,
/// as Python reads the literal: a backslash right after the opening quotes
/// joins the next line.
fn pyFString(script: []const u8, func: []const u8, index: usize) []const u8 {
    var buf: [128]u8 = undefined;
    const def = std.fmt.bufPrint(&buf, "def {s}(", .{func}) catch unreachable;
    var pos = std.mem.find(u8, script, def) orelse fatal("gen-visibility-macros.py: no {s}", .{def});
    var n: usize = 0;
    while (true) {
        const start = std.mem.findPos(u8, script, pos, "f\"\"\"") orelse
            fatal("gen-visibility-macros.py: {s} has no f-string #{d}", .{ func, index });
        var body_start = start + 4;
        if (script[body_start] == '\\' and script[body_start + 1] == '\n') body_start += 2;
        const end = std.mem.findPos(u8, script, body_start, "\"\"\"") orelse
            fatal("gen-visibility-macros.py: unterminated f-string", .{});
        if (n == index) {
            const body = script[body_start..end];
            if (std.mem.findScalar(u8, body, '\\') != null)
                fatal("gen-visibility-macros.py: f-string with an escape; extend gen.zig", .{});
            return body;
        }
        n += 1;
        pos = end + 3;
    }
}

/// Python's textwrap.dedent.
fn dedent(arena: Allocator, text: []const u8) ![]u8 {
    var margin: ?[]const u8 = null;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |line| {
        const content = std.mem.trimStart(u8, line, " \t");
        if (content.len == 0) continue;
        const indent = line[0 .. line.len - content.len];
        if (margin) |m| {
            var k: usize = 0;
            while (k < m.len and k < indent.len and m[k] == indent[k]) k += 1;
            margin = m[0..k];
        } else margin = indent;
    }
    const m = margin orelse "";
    var out: std.ArrayList(u8) = .empty;
    it = std.mem.splitScalar(u8, text, '\n');
    var first = true;
    while (it.next()) |line| {
        if (!first) try out.append(arena, '\n');
        first = false;
        if (std.mem.trimStart(u8, line, " \t").len == 0) continue;
        try out.appendSlice(arena, line[m.len..]);
    }
    return out.items;
}

/// Substitutes the f-string fields this script uses: {ns}, {minor} and
/// {max(minor, 32)}. Any other field is an error, so a changed script fails
/// here and not in a compiler.
fn pyFormat(arena: Allocator, text: []const u8, ns: []const u8, minor: u32) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < text.len) {
        if (text[i] == '{') {
            if (i + 1 < text.len and text[i + 1] == '{') {
                try out.append(arena, '{');
                i += 2;
                continue;
            }
            const close = std.mem.findScalarPos(u8, text, i, '}') orelse fatal("unclosed f-string field", .{});
            const field = text[i + 1 .. close];
            if (std.mem.eql(u8, field, "ns")) {
                try out.appendSlice(arena, ns);
            } else if (std.mem.eql(u8, field, "minor")) {
                try out.print(arena, "{d}", .{minor});
            } else if (std.mem.eql(u8, field, "max(minor, 32)")) {
                try out.print(arena, "{d}", .{@max(minor, 32)});
            } else fatal("gen-visibility-macros.py: unknown f-string field {{{s}}}", .{field});
            i = close + 1;
        } else if (text[i] == '}' and i + 1 < text.len and text[i + 1] == '}') {
            try out.append(arena, '}');
            i += 2;
        } else {
            try out.append(arena, text[i]);
            i += 1;
        }
    }
    return out.items;
}

fn requireLoop(script: []const u8, comptime first: u32) void {
    const expect = std.fmt.comptimePrint("range({d}, current_minor_version + 2, 2)", .{first});
    if (std.mem.find(u8, script, expect) == null)
        fatal("gen-visibility-macros.py: expected `{s}`; extend gen.zig", .{expect});
}

fn glibVersions(arena: Allocator, script: []const u8, input: []const u8, current_minor: u32) ![]u8 {
    requireLoop(script, 2);
    const tmpl = try dedent(arena, pyFString(script, "gen_versions_macros", 0));
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, input, '\n');
    while (it.next()) |line| {
        const last = it.index == null;
        if (std.mem.find(u8, line, "@GLIB_VERSIONS@") != null) {
            var minor: u32 = 2;
            while (minor < current_minor + 2) : (minor += 2) {
                try out.appendSlice(arena, try pyFormat(arena, tmpl, "", minor));
            }
        } else {
            try out.appendSlice(arena, line);
            if (!last) try out.append(arena, '\n');
        }
    }
    return out.items;
}

fn glibVisibility(arena: Allocator, script: []const u8, ns: []const u8, current_minor: u32) ![]u8 {
    requireLoop(script, 26);
    const head = try dedent(arena, pyFString(script, "gen_visibility_macros", 0));
    const per_minor = try dedent(arena, pyFString(script, "gen_visibility_macros", 1));
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, try pyFormat(arena, head, ns, 0));
    var minor: u32 = 26;
    while (minor < current_minor + 2) : (minor += 2) {
        try out.appendSlice(arena, try pyFormat(arena, per_minor, ns, minor));
    }
    return out.items;
}

// ---------------------------------------------------------------------------
// glib: gobject/glib-mkenums

const InputFile = struct {
    path: []const u8,
    /// The name sorting and @basename@ use.
    name: []const u8,
    contents: []const u8 = "",
};

const MkenumsOptions = struct {
    idprefix: []const u8 = "",
};

const Template = struct {
    fhead: []const u8 = "",
    fprod: []const u8 = "",
    ftail: []const u8 = "",
    eprod: []const u8 = "",
    vhead: []const u8 = "",
    vprod: []const u8 = "",
    vtail: []const u8 = "",
    comment: []const u8 = "",
};

fn readTemplate(arena: Allocator, text: []const u8) !Template {
    var parts: [8]std.ArrayList(u8) = @splat(.empty);
    const names = [_][]const u8{ "file-header", "file-production", "file-tail", "enumeration-production", "value-header", "value-production", "value-tail", "comment" };
    var in: ?usize = null;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        const last = it.index == null;
        if (last and raw.len == 0) break;
        // re.match(r'\/\*\*\*\s+(BEGIN|END)\s+([\w-]+)\s+\*\*\*\/', line)
        if (std.mem.startsWith(u8, raw, "/***")) {
            var t = std.mem.tokenizeAny(u8, raw[4..], " \t");
            const kind = t.next() orelse "";
            const name = t.next() orelse "";
            const close = t.next() orelse "";
            if ((std.mem.eql(u8, kind, "BEGIN") or std.mem.eql(u8, kind, "END")) and std.mem.startsWith(u8, close, "***/")) {
                const idx = for (names, 0..) |n, k| {
                    if (std.mem.eql(u8, n, name)) break k;
                } else null;
                if (in == null and std.mem.eql(u8, kind, "BEGIN") and idx != null) {
                    in = idx;
                    continue;
                } else if (in != null and idx == in and std.mem.eql(u8, kind, "END")) {
                    in = null;
                    continue;
                } else fatal("malformed mkenums template", .{});
            }
        }
        if (in) |k| {
            try parts[k].appendSlice(arena, raw);
            if (!last) try parts[k].append(arena, '\n');
        }
    }
    if (in != null) fatal("malformed mkenums template", .{});
    return .{
        .fhead = parts[0].items,
        .fprod = parts[1].items,
        .ftail = parts[2].items,
        .eprod = parts[3].items,
        .vhead = parts[4].items,
        .vprod = parts[5].items,
        .vtail = parts[6].items,
        .comment = parts[7].items,
    };
}

/// glib-mkenums' replace_specials: `\\n` and friends become `\n`, then rstrip.
fn replaceSpecials(arena: Allocator, prod: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < prod.len) {
        if (prod[i] == '\\' and i + 2 < prod.len and prod[i + 1] == '\\' and
            std.mem.findScalar(u8, "abtnfr", prod[i + 2]) != null)
        {
            try out.append(arena, '\\');
            try out.append(arena, prod[i + 2]);
            i += 3;
        } else {
            try out.append(arena, prod[i]);
            i += 1;
        }
    }
    return std.mem.trimEnd(u8, out.items, " \t\r\n\x0b\x0c");
}

fn replaceAll(arena: Allocator, s: []const u8, needle: []const u8, with: []const u8) ![]const u8 {
    return std.mem.replaceOwned(u8, arena, s, needle, with);
}

/// Python's file.readline(): one line with its newline, or "" at the end.
const Reader = struct {
    data: []const u8,
    pos: usize = 0,

    fn readline(r: *Reader) []const u8 {
        if (r.pos >= r.data.len) return "";
        const nl = std.mem.findScalarPos(u8, r.data, r.pos, '\n');
        const end = if (nl) |n| n + 1 else r.data.len;
        const line = r.data[r.pos..end];
        r.pos = end;
        return line;
    }
};

const py_ws = " \t\n\r\x0b\x0c";

/// re.search(r'/\*([^*]|\*(?!/))*$', line): a comment opened and not closed.
fn openComment(line: []const u8) bool {
    const start = std.mem.findLast(u8, line, "/*") orelse return false;
    return std.mem.findPos(u8, line, start + 2, "*/") == null;
}

/// Reads one logical line as glib-mkenums does: stripped, with any comment
/// left open joined to the lines that close it.
fn logicalLine(arena: Allocator, r: *Reader) !?[]const u8 {
    const first = r.readline();
    if (first.len == 0) return null;
    var line: []const u8 = std.mem.trim(u8, first, py_ws);
    while (openComment(line)) {
        const next = r.readline();
        if (next.len == 0) break;
        line = try std.mem.concat(arena, u8, &.{ line, next });
    }
    return line;
}

/// re.sub(r'/\*(?!<)([^*]|\*(?!/))*\*/', '', line, flags=re.X): comments
/// without options removed.
fn stripComments(arena: Allocator, line: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < line.len) {
        if (i + 1 < line.len and line[i] == '/' and line[i + 1] == '*' and
            !(i + 2 < line.len and line[i + 2] == '<'))
        {
            if (std.mem.findPos(u8, line, i + 2, "*/")) |end| {
                i = end + 2;
                continue;
            }
        }
        try out.append(arena, line[i]);
        i += 1;
    }
    return out.items;
}

fn isWord(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}

fn skipWs(s: []const u8, i: usize) usize {
    var k = i;
    while (k < s.len and std.mem.findScalar(u8, py_ws, s[k]) != null) k += 1;
    return k;
}

/// A G_GNUC_FLAG_ENUM-style flag attribute at `i`, as the regex in
/// glib-mkenums accepts it; returns the index after it.
fn flagAttr(s: []const u8, i: usize) ?usize {
    const tail = s[i..];
    if (std.mem.startsWith(u8, tail, "G_GNUC_FLAG_ENUM")) return i + "G_GNUC_FLAG_ENUM".len;
    if (std.mem.startsWith(u8, tail, "[[")) {
        const end = std.mem.find(u8, tail, "]]") orelse return null;
        if (std.mem.find(u8, tail[0..end], "flag_enum") == null) return null;
        return i + end + 2;
    }
    if (std.mem.startsWith(u8, tail, "__attribute__((")) {
        const end = std.mem.find(u8, tail, "))") orelse return null;
        if (std.mem.find(u8, tail[0..end], "flag_enum") == null) return null;
        return i + end + 2;
    }
    return null;
}

const EnumStart = struct {
    brace: bool,
    flag_attr: bool,
    options: ?[]const u8,
};

/// The typedef-enum regex of process_file, matched at the start of `line`.
fn enumStart(line: []const u8) ?EnumStart {
    var i = skipWs(line, 0);
    if (!std.mem.startsWith(u8, line[i..], "typedef")) return null;
    i += "typedef".len;
    const j = skipWs(line, i);
    if (j == i) return null;
    i = j;
    if (!std.mem.startsWith(u8, line[i..], "enum")) return null;
    i = skipWs(line, i + 4);
    var result: EnumStart = .{ .brace = false, .flag_attr = false, .options = null };
    if (flagAttr(line, i)) |e| {
        result.flag_attr = true;
        i = skipWs(line, e);
    }
    while (i < line.len and isWord(line[i])) i += 1;
    i = skipWs(line, i);
    if (i < line.len and line[i] == '{') {
        result.brace = true;
        i = skipWs(line, i + 1);
    }
    if (std.mem.startsWith(u8, line[i..], "/*<")) {
        if (std.mem.findPos(u8, line, i + 3, "*/")) |end| {
            const inner = std.mem.trimEnd(u8, line[i + 3 .. end], py_ws);
            if (inner.len > 0 and inner[inner.len - 1] == '>' and std.mem.find(u8, inner, "*/") == null) {
                result.options = inner[0 .. inner.len - 1];
                i = skipWs(line, end + 2);
            }
        }
    }
    if (i < line.len and line[i] == '{') result.brace = true;
    return result;
}

const Option = struct { key: []const u8, val: ?[]const u8 };

/// parse_trigraph: `key[=value]` items separated by spaces or commas.
fn parseOptions(arena: Allocator, opts: []const u8) ![]Option {
    var list: std.ArrayList(Option) = .empty;
    var i: usize = 0;
    while (i < opts.len) {
        while (i < opts.len and (std.mem.findScalar(u8, py_ws, opts[i]) != null or opts[i] == ',')) i += 1;
        if (i >= opts.len) break;
        const start = i;
        while (i < opts.len and std.mem.findScalar(u8, py_ws, opts[i]) == null and opts[i] != ',') {
            if (opts[i] == '"') {
                i += 1;
                while (i < opts.len and opts[i] != '"') : (i += 1) {
                    if (opts[i] == '\\') i += 1;
                }
            }
            i += 1;
        }
        const tok = opts[start..@min(i, opts.len)];
        var k: usize = 0;
        while (k < tok.len and isWord(tok[k])) k += 1;
        const key = tok[0..k];
        var val: ?[]const u8 = null;
        if (k < tok.len and tok[k] == '=' and k + 1 < tok.len) {
            val = std.mem.trim(u8, tok[k + 1 ..], "\"");
        }
        try list.append(arena, .{ .key = key, .val = val });
    }
    return list.items;
}

fn getOption(opts: []const Option, key: []const u8) ?Option {
    for (opts) |o| if (std.mem.eql(u8, o.key, key)) return o;
    return null;
}

/// re.sub(r'([^A-Z])([A-Z])', r'\1_\2', s)
fn splitLowerUpper(arena: Allocator, s: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < s.len) {
        if (i + 1 < s.len and !std.ascii.isUpper(s[i]) and std.ascii.isUpper(s[i + 1])) {
            try out.appendSlice(arena, &.{ s[i], '_', s[i + 1] });
            i += 2;
        } else {
            try out.append(arena, s[i]);
            i += 1;
        }
    }
    return out.items;
}

/// re.sub(r'([A-Z][A-Z])([A-Z][0-9a-z])', r'\1_\2', s)
fn splitAcronym(arena: Allocator, s: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < s.len) {
        if (i + 3 < s.len and std.ascii.isUpper(s[i]) and std.ascii.isUpper(s[i + 1]) and
            std.ascii.isUpper(s[i + 2]) and (std.ascii.isDigit(s[i + 3]) or std.ascii.isLower(s[i + 3])))
        {
            try out.appendSlice(arena, &.{ s[i], s[i + 1], '_', s[i + 2], s[i + 3] });
            i += 4;
        } else {
            try out.append(arena, s[i]);
            i += 1;
        }
    }
    return out.items;
}

fn upper(arena: Allocator, s: []const u8) ![]const u8 {
    return std.ascii.allocUpperString(arena, s);
}

fn lower(arena: Allocator, s: []const u8) ![]const u8 {
    return std.ascii.allocLowerString(arena, s);
}

/// The leading `[A-Z][a-z]*` of `s`, or null if `s` does not start with an
/// upper-case letter.
fn leadingWord(s: []const u8) ?[]const u8 {
    if (s.len == 0 or !std.ascii.isUpper(s[0])) return null;
    var k: usize = 1;
    while (k < s.len and std.ascii.isLower(s[k])) k += 1;
    return s[0..k];
}

const Names = struct {
    sym: []const u8,
    long: []const u8,
    short: []const u8,
    prefix: []const u8,
};

fn enumNames(arena: Allocator, enumname: []const u8, underscore_name: ?[]const u8, lowercase_name: ?[]const u8, idprefix: []const u8) !Names {
    if (underscore_name) |un| {
        const long = try upper(arena, un);
        var short: []const u8 = long;
        // re.sub(r'^[A-Z][A-Z0-9]*_', '', enumlong)
        if (long.len > 0 and std.ascii.isUpper(long[0])) {
            var k: usize = 1;
            while (k < long.len and (std.ascii.isUpper(long[k]) or std.ascii.isDigit(long[k]))) k += 1;
            if (k < long.len and long[k] == '_') short = long[k + 1 ..];
        }
        const suffix = try std.mem.concat(arena, u8, &.{ "_", short });
        const prefix = if (std.mem.endsWith(u8, long, suffix)) long[0 .. long.len - suffix.len] else long;
        return .{ .sym = try lower(arena, un), .long = long, .short = short, .prefix = prefix };
    }
    if (idprefix.len == 0) {
        const space = leadingWord(enumname) orelse enumname;
        const rest = if (leadingWord(enumname)) |w| enumname[w.len..] else enumname;
        const short = try upper(arena, try splitAcronym(arena, try splitLowerUpper(arena, rest)));
        const space_up = try upper(arena, space);
        var sym = try std.mem.concat(arena, u8, &.{ try lower(arena, space), "_", try lower(arena, short) });
        if (lowercase_name) |l| sym = @constCast(l);
        return .{
            .sym = sym,
            .long = try std.mem.concat(arena, u8, &.{ space_up, "_", short }),
            .short = short,
            .prefix = space_up,
        };
    }
    const rest = if (std.mem.startsWith(u8, enumname, idprefix)) enumname[idprefix.len..] else enumname;
    const short = try upper(arena, try splitAcronym(arena, try splitLowerUpper(arena, rest)));
    const prefix = try upper(arena, idprefix);
    const long = try std.mem.concat(arena, u8, &.{ prefix, "_", short });
    return .{ .sym = try lower(arena, long), .long = long, .short = short, .prefix = prefix };
}

fn substEnum(arena: Allocator, prod: []const u8, n: Names, enumname: []const u8, since: []const u8, flags: bool) ![]const u8 {
    var p = prod;
    p = try replaceAll(arena, p, "@enum_name@", n.sym);
    p = try replaceAll(arena, p, "@EnumName@", enumname);
    p = try replaceAll(arena, p, "@ENUMSHORT@", n.short);
    p = try replaceAll(arena, p, "@ENUMNAME@", n.long);
    p = try replaceAll(arena, p, "@ENUMPREFIX@", n.prefix);
    p = try replaceAll(arena, p, "@enumsince@", since);
    p = try replaceAll(arena, p, "@type@", if (flags) "flags" else "enum");
    p = try replaceAll(arena, p, "@Type@", if (flags) "Flags" else "Enum");
    p = try replaceAll(arena, p, "@TYPE@", if (flags) "FLAGS" else "ENUM");
    return replaceSpecials(arena, p);
}

const EnumBody = struct {
    name: []const u8,
    flag_attr: bool,
    bitshift: bool,
};

/// parse_entries: the enum's values up to its closing `} Name;`. Only what
/// a header production needs is kept: the name and whether it is a bitmask.
fn parseEntries(arena: Allocator, r: *Reader) !?EnumBody {
    var looking_for_name = false;
    var bitshift = false;
    while (true) {
        const joined = try logicalLine(arena, r) orelse return null;
        const line = std.mem.trimEnd(u8, try stripComments(arena, joined), py_ws);
        if (std.mem.trim(u8, line, py_ws).len == 0) continue;
        if (looking_for_name) {
            const s = skipWs(line, 0);
            var e = s;
            while (e < line.len and isWord(line[e])) e += 1;
            if (e > s) return .{ .name = line[s..e], .flag_attr = false, .bitshift = bitshift };
        }
        var i = skipWs(line, 0);
        if (i < line.len and line[i] == '}') {
            i = skipWs(line, i + 1);
            var flag = false;
            if (flagAttr(line, i)) |e| {
                flag = true;
                i = skipWs(line, e);
            }
            var e = i;
            while (e < line.len and isWord(line[e])) e += 1;
            if (e > i) return .{ .name = line[i..e], .flag_attr = flag, .bitshift = bitshift };
            looking_for_name = true;
            continue;
        }
        // An enumerator: `NAME [= value][,] [/*< options >*/]`.
        if (i < line.len and isWord(line[i])) {
            if (std.mem.findScalar(u8, line, '=')) |eq| {
                const value_end = std.mem.findPos(u8, line, eq, "/*<") orelse line.len;
                if (std.mem.find(u8, line[eq..value_end], "<<") != null) bitshift = true;
            }
        }
    }
}

fn mkenums(arena: Allocator, template_text: []const u8, files_in: []InputFile, opts: MkenumsOptions) ![]u8 {
    const t = try readTemplate(arena, template_text);
    const comment_tmpl = if (t.comment.len > 0) t.comment else "/* @comment@ */";
    var out: std.ArrayList(u8) = .empty;

    const head_comment = try replaceAll(arena, comment_tmpl, "@comment@", "This file is generated by glib-mkenums, do " ++
        "not modify it. This code is licensed under the same license as the containing project. " ++
        "Note that it links to GLib, so must comply with the LGPL linking clauses.");
    try out.print(arena, "\n{s}\n\n", .{head_comment});
    if (t.fhead.len > 0) try out.print(arena, "{s}\n", .{try replaceSpecials(arena, t.fhead)});

    const files = try arena.dupe(InputFile, files_in);
    std.mem.sort(InputFile, files, {}, struct {
        fn lessThan(_: void, a: InputFile, b: InputFile) bool {
            return std.mem.order(u8, a.name, b.name) == .lt;
        }
    }.lessThan);

    for (files) |f| {
        var r: Reader = .{ .data = f.contents };
        var first_enum = true;
        while (try logicalLine(arena, &r)) |line| {
            // process_file strips comments with a pattern written for
            // re.X but compiled without it, so in practice it strips none.
            if (isForwardDecl(line)) continue;
            const start = enumStart(line) orelse continue;
            // glib-mkenums sets flags for a G_GNUC_FLAG_ENUM on the typedef
            // line and then, in both branches below, overwrites it; only the
            // attribute on the closing brace counts.
            var flags: ?bool = null;
            var underscore_name: ?[]const u8 = null;
            var lowercase_name: ?[]const u8 = null;
            var since: []const u8 = "";
            if (start.options) |o| {
                const options = try parseOptions(arena, o);
                if (getOption(options, "skip") != null) continue;
                if (getOption(options, "flags")) |fl| {
                    flags = if (fl.val) |v| (try std.fmt.parseInt(i32, v, 10)) != 0 else true;
                } else flags = null;
                if (getOption(options, "underscore_name")) |u| underscore_name = u.val;
                if (getOption(options, "lowercase_name")) |l| lowercase_name = l.val;
                if (getOption(options, "since")) |s| since = s.val orelse "";
                if (lowercase_name != null and underscore_name != null) lowercase_name = null;
            }
            if (!start.brace) {
                while (true) {
                    const next = r.readline();
                    if (next.len == 0) fatal("{s}: no opening {{ in enum", .{f.path});
                    if (std.mem.trimStart(u8, next, py_ws).len > 0 and std.mem.trimStart(u8, next, py_ws)[0] == '{') break;
                }
            }
            const body = try parseEntries(arena, &r) orelse break;
            if (body.flag_attr) flags = true;
            const is_flags = flags orelse body.bitshift;
            const names = try enumNames(arena, body.name, underscore_name, lowercase_name, opts.idprefix);

            if (first_enum) {
                first_enum = false;
                if (t.fprod.len > 0) {
                    var p = try replaceAll(arena, t.fprod, "@filename@", f.path);
                    p = try replaceAll(arena, p, "@basename@", f.name);
                    try out.print(arena, "{s}\n", .{try replaceSpecials(arena, p)});
                }
            }
            if (t.eprod.len > 0) try out.print(arena, "{s}\n", .{try substEnum(arena, t.eprod, names, body.name, since, is_flags)});
            if (t.vhead.len > 0) try out.print(arena, "{s}\n", .{try substEnum(arena, t.vhead, names, body.name, since, is_flags)});
            if (t.vprod.len > 0) fatal("mkenums: value-production is not implemented (header templates have none)", .{});
            if (t.vtail.len > 0) try out.print(arena, "{s}\n", .{try substEnum(arena, t.vtail, names, body.name, since, is_flags)});
        }
    }

    if (t.ftail.len > 0) try out.print(arena, "{s}\n", .{try replaceSpecials(arena, t.ftail)});
    const tail_comment = try replaceAll(arena, comment_tmpl, "@comment@", "Generated data ends here");
    try out.print(arena, "\n{s}\n\n", .{tail_comment});
    return out.items;
}

/// re.match(r'\s*typedef\s+enum.*;', line)
fn isForwardDecl(line: []const u8) bool {
    var i = skipWs(line, 0);
    if (!std.mem.startsWith(u8, line[i..], "typedef")) return false;
    i += "typedef".len;
    const j = skipWs(line, i);
    if (j == i) return false;
    if (!std.mem.startsWith(u8, line[j..], "enum")) return false;
    const nl = std.mem.findScalarPos(u8, line, j, '\n') orelse line.len;
    return std.mem.findScalarPos(u8, line[0..nl], j, ';') != null;
}

/// The quoted names of `<list> = files(...)` in a meson.build.
fn mesonFilesList(arena: Allocator, meson: []const u8, list: []const u8) ![]const []const u8 {
    var names: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, meson, '\n');
    var inside = false;
    while (it.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (!inside) {
            if (std.mem.startsWith(u8, line, list)) {
                const after = std.mem.trimStart(u8, line[list.len..], " \t");
                if (std.mem.startsWith(u8, after, "= files(")) inside = true;
            }
            continue;
        }
        if (std.mem.startsWith(u8, line, ")")) break;
        if (line.len == 0 or line[0] == '#') continue;
        if (line[0] != '\'') fatal("meson list {s}: unexpected line `{s}`", .{ list, line });
        const end = std.mem.findScalarPos(u8, line, 1, '\'') orelse fatal("meson list {s}: bad line", .{list});
        try names.append(arena, line[1..end]);
    }
    return names.items;
}

// ---------------------------------------------------------------------------
// alsa-lib: configure.ac (asoundlib.h) and include/Makefile.am (version.h)

/// The shell variables configure.ac tests while writing asoundlib.h, as a
/// Linux configure sets them: <endian.h> exists, <sys/endian.h> does not,
/// and every component is built (all default to yes).
fn alsaVar(name: []const u8) []const u8 {
    if (std.mem.eql(u8, name, "ac_cv_header_sys_endian_h")) return "no";
    if (std.mem.eql(u8, name, "ac_cv_header_endian_h")) return "yes";
    if (std.mem.startsWith(u8, name, "build_")) return "yes";
    fatal("alsa configure.ac: unknown variable ${s}; extend gen.zig", .{name});
}

/// `test "$var" = "yes"` or `test "$var" != "yes"`.
fn alsaTest(expr: []const u8) bool {
    var t = std.mem.tokenizeScalar(u8, expr, ' ');
    if (!std.mem.eql(u8, t.next() orelse "", "test")) fatal("alsa configure.ac: unknown condition `{s}`", .{expr});
    const lhs = std.mem.trim(u8, t.next() orelse "", "\"");
    const op = t.next() orelse "";
    const rhs = std.mem.trim(u8, t.next() orelse "", "\"");
    if (lhs.len == 0 or lhs[0] != '$') fatal("alsa configure.ac: unknown condition `{s}`", .{expr});
    const v = alsaVar(lhs[1..]);
    if (std.mem.eql(u8, op, "=")) return std.mem.eql(u8, v, rhs);
    if (std.mem.eql(u8, op, "!=")) return !std.mem.eql(u8, v, rhs);
    fatal("alsa configure.ac: unknown operator in `{s}`", .{expr});
}

/// The text of `echo "..."` with the shell's double-quote escapes undone.
fn shellEcho(arena: Allocator, cmd: []const u8) ![]const u8 {
    const q0 = std.mem.findScalar(u8, cmd, '"') orelse fatal("alsa: bad echo `{s}`", .{cmd});
    var out: std.ArrayList(u8) = .empty;
    var i = q0 + 1;
    while (i < cmd.len and cmd[i] != '"') : (i += 1) {
        if (cmd[i] == '\\' and i + 1 < cmd.len and std.mem.findScalar(u8, "\"\\$`", cmd[i + 1]) != null) i += 1;
        try out.append(arena, cmd[i]);
    }
    return out.items;
}

fn alsaAsoundlib(arena: Allocator, configure: []const u8, head: []const u8, tail: []const u8) ![]u8 {
    const begin_marker = "echo \"Creating asoundlib.h...\"";
    const begin = std.mem.find(u8, configure, begin_marker) orelse fatal("configure.ac: no `{s}`", .{begin_marker});
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, configure[begin + begin_marker.len ..], '\n');
    // Branch state for one level of if/else/fi.
    var in_if = false;
    var taking = true;
    var done = false;
    while (it.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, " \t\r");
        if (line.len == 0) continue;
        if (std.mem.startsWith(u8, line, "if ")) {
            if (in_if) fatal("alsa configure.ac: nested if", .{});
            const cond_end = std.mem.find(u8, line, "; then") orelse fatal("alsa configure.ac: `{s}`", .{line});
            in_if = true;
            taking = alsaTest(line[3..cond_end]);
            continue;
        }
        if (std.mem.eql(u8, line, "else")) {
            taking = !taking;
            continue;
        }
        if (std.mem.eql(u8, line, "fi")) {
            in_if = false;
            taking = true;
            continue;
        }
        if (std.mem.startsWith(u8, line, "cat >> include/asoundlib.h <<EOF")) {
            while (it.next()) |doc| {
                if (std.mem.eql(u8, std.mem.trimEnd(u8, doc, "\r"), "EOF")) break;
                if (taking) {
                    try out.appendSlice(arena, doc);
                    try out.append(arena, '\n');
                }
            }
            continue;
        }
        if (!taking) continue;
        if (std.mem.startsWith(u8, line, "cp ") and std.mem.endsWith(u8, line, "asoundlib-head.h include/asoundlib.h")) {
            try out.appendSlice(arena, head);
            continue;
        }
        if (std.mem.startsWith(u8, line, "cat ") and std.mem.endsWith(u8, line, "asoundlib-tail.h >> include/asoundlib.h")) {
            try out.appendSlice(arena, tail);
            done = true;
            break;
        }
        var cmd = line;
        if (std.mem.startsWith(u8, line, "test ")) {
            const amp = std.mem.find(u8, line, " && ") orelse fatal("alsa configure.ac: `{s}`", .{line});
            if (!alsaTest(line[0..amp])) continue;
            cmd = line[amp + 4 ..];
        }
        if (std.mem.startsWith(u8, cmd, "echo ") and std.mem.endsWith(u8, cmd, ">> include/asoundlib.h")) {
            try out.appendSlice(arena, try shellEcho(arena, cmd));
            try out.append(arena, '\n');
            continue;
        }
        fatal("alsa configure.ac: cannot run `{s}`; extend gen.zig", .{line});
    }
    if (!done) fatal("alsa configure.ac: asoundlib-tail.h never appended", .{});
    return out.items;
}

fn alsaVersion(arena: Allocator, makefile: []const u8, version: []const u8) ![]u8 {
    // acinclude.m4 SAVE_LIBRARY_VERSION: major, minor, and the leading
    // non-letters of the third field; a release has no letters there, so
    // EXTRAVER is 1000000.
    var parts = std.mem.splitScalar(u8, version, '.');
    const major = parts.next() orelse fatal("bad alsa version", .{});
    const minor = parts.next() orelse fatal("bad alsa version", .{});
    const third = parts.next() orelse fatal("bad alsa version", .{});
    var k: usize = 0;
    while (k < third.len and !std.ascii.isAlphabetic(third[k])) k += 1;
    if (k != third.len) fatal("alsa version {s} has a pre-release suffix; extend gen.zig", .{version});

    const rule = std.mem.find(u8, makefile, "\nstamp-vh:") orelse fatal("Makefile.am: no stamp-vh rule", .{});
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, makefile[rule + 1 ..], '\n');
    _ = it.next(); // the rule line
    while (it.next()) |raw| {
        if (raw.len == 0 or raw[0] != '\t') break;
        const line = std.mem.trim(u8, raw, " \t\r");
        if (!std.mem.startsWith(u8, line, "@echo")) continue;
        if (!std.mem.endsWith(u8, line, "ver.tmp") or std.mem.find(u8, line, "> ver.tmp") == null) continue;
        const text: []const u8 = if (std.mem.findScalar(u8, line, '"') == null) "" else try shellEcho(arena, line);
        var s = text;
        s = try replaceAll(arena, s, "$(SND_LIB_MAJOR)", major);
        s = try replaceAll(arena, s, "$(SND_LIB_MINOR)", minor);
        s = try replaceAll(arena, s, "$(SND_LIB_SUBMINOR)", third);
        s = try replaceAll(arena, s, "$(SND_LIB_EXTRAVER)", "1000000");
        s = try replaceAll(arena, s, "$(SND_LIB_VERSION)", version);
        if (std.mem.find(u8, s, "$(") != null) fatal("alsa Makefile.am: unknown variable in `{s}`", .{s});
        try out.appendSlice(arena, s);
        try out.append(arena, '\n');
    }
    return out.items;
}

test "mkenums names" {
    const a = std.testing.allocator;
    var arena_state = std.heap.ArenaAllocator.init(a);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const n = try enumNames(arena, "GIOErrorEnum", null, null, "");
    try std.testing.expectEqualStrings("g_io_error_enum", n.sym);
    try std.testing.expectEqualStrings("IO_ERROR_ENUM", n.short);
    try std.testing.expectEqualStrings("G", n.prefix);
    const m = try enumNames(arena, "IBusBusNameFlag", null, null, "IBus");
    try std.testing.expectEqualStrings("ibus_bus_name_flag", m.sym);
    try std.testing.expectEqualStrings("BUS_NAME_FLAG", m.short);
    try std.testing.expectEqualStrings("IBUS", m.prefix);
}
