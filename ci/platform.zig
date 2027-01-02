//! The proof behind a ledger entry's `.platform`: SDL has the function on that
//! platform alone, and no implementation of it on the desktop targets this
//! package builds (Linux, macOS and Windows, each for x86_64 and aarch64), read
//! from SDL's own header and sources. So nothing is lost where the wrapper
//! refuses to compile.
//!
//! Two things must hold, on each of the three systems. No condition the proof
//! reads names a processor, so one answer serves both of a system's targets.
//!
//! - The header's declaration is preprocessed out there, and stands for the
//!   platform named and for neither other of Android, iOS and Microsoft's GDK.
//! - A source the build compiles for every target defines the function there
//!   as a stub, under conditions that are certainly true. A program defines a
//!   function once, so a stub that is certainly compiled leaves no room for
//!   real code in another file.
//!
//! A stub only fails, or does nothing. Its body holds no statement but these:
//! `(void)parameter;`, `SDL_Unsupported();`, `return SDL_Unsupported();`, and
//! `return NULL;`, `return false;` or `return 0;` after an `SDL_Unsupported()`,
//! since a value returned with no error set is an answer.
//!
//! A condition is true, false or unknown. A macro `isDefined` does not know,
//! and any syntax but `defined`, `!`, `&&`, `||`, parentheses, 0 and 1, make
//! it unknown, and an unknown proves nothing: the `.platform` is refused.
const std = @import("std");
const Allocator = std.mem.Allocator;

pub const File = struct { path: []const u8, text: []const u8 };

/// What the proof reads of SDL.
pub const Sdl = struct {
    /// The public headers, each by its name alone ("SDL_system.h").
    headers: []const File,
    /// The sources the build compiles for every target.
    sources: []const File,
};

/// The systems a condition is read for. Where SDL tells several apart, each
/// is the plain one: `ios` is not tvOS or visionOS, `gdk` is the GDK on
/// Windows and not on an Xbox.
const System = enum { linux, macos, windows, android, ios, gdk };

/// The desktop systems this package builds for. It builds for iOS too, which
/// is here as a platform with functions of its own (`Only`).
const built = [_]System{ .linux, .macos, .windows };

/// The platforms SDL has functions for alone. `ios` is every system SDL's
/// headers call iOS, tvOS and visionOS among them.
pub const Only = enum {
    android,
    ios,
    gdk,

    fn system(only: Only) System {
        return switch (only) {
            .android => .android,
            .ios => .ios,
            .gdk => .gdk,
        };
    }
};

/// Why SDL may have `name`, which `header` declares, on another system than
/// `only`; null when it is proven to have it there alone.
pub fn refusal(a: Allocator, name: []const u8, header: []const u8, sdl: Sdl, only: Only) Allocator.Error!?[]const u8 {
    const declaring = for (sdl.headers) |file| {
        if (is(file.path, header)) break file;
    } else return try a.print("{s} was not read", .{header});
    for (built) |system| {
        if ((try declared(a, name, declaring, system)) != false)
            return try a.print("no condition the check can read keeps {s} from declaring it on {t}", .{ header, system });
    }
    if ((try declared(a, name, declaring, only.system())) == false)
        return try a.print("{s} does not declare it for {t}", .{ header, only });
    for (std.enums.values(Only)) |other| {
        if (other != only and (try declared(a, name, declaring, other.system())) != false)
            return try a.print("no condition the check can read keeps {s} from declaring it for {t} too", .{ header, other });
    }
    for (built) |system| {
        if (try bodyRefusal(a, name, sdl.sources, system)) |why| return why;
    }
    return null;
}

/// Whether `file` declares `name` on `system`; null when that turns on a
/// condition the check cannot read.
fn declared(a: Allocator, name: []const u8, file: File, system: System) Allocator.Error!?bool {
    var stands: ?bool = false;
    for (try mentions(a, name, file.text, system)) |mention| {
        if (mention.kind == .declaration) stands = either(stands, mention.stands);
    }
    return stands;
}

/// Null when one of `sources` certainly defines `name` as a stub on `system`,
/// else why that is not shown.
fn bodyRefusal(a: Allocator, name: []const u8, sources: []const File, system: System) Allocator.Error!?[]const u8 {
    var why: []const u8 = try a.print("no source compiled for every target has a stub of it on {t}", .{system});
    for (sources) |file| {
        if (std.mem.find(u8, file.text, name) == null) continue;
        for (try mentions(a, name, file.text, system)) |mention| {
            if (mention.kind == .declaration or mention.stands == false) continue;
            const line = 1 + std.mem.countScalar(u8, file.text[0..mention.at], '\n');
            if (mention.stands == null) {
                why = try a.print("{s}:{d} defines it under a condition the check cannot read for {t}", .{ file.path, line, system });
            } else if (mention.kind == .stub) {
                return null;
            } else return try a.print("{s}:{d} defines it on {t}, and the body is not a stub's", .{ file.path, line, system });
        }
    }
    return why;
}

const Kind = enum { declaration, stub, code };

/// A place a file declares or defines a function, or calls it as a whole
/// statement, which reads as a declaration.
const Mention = struct {
    /// The offset of the name.
    at: usize,
    /// Whether the conditions around it hold; null when that is unknown.
    stands: ?bool,
    kind: Kind,
};

/// Every mention of `name` in `text`, with its conditions read for `system`.
fn mentions(a: Allocator, name: []const u8, text: []const u8, system: System) Allocator.Error![]const Mention {
    var reader: Reader = .{ .a = a, .lexer = .{ .text = text }, .system = system };
    var found: std.ArrayList(Mention) = .empty;
    while (try reader.next()) |token| {
        if (!is(token, name)) continue;
        const at = reader.lexer.at - token.len;
        const stands = reader.stands();
        if (!try reader.follows(&.{"("})) continue;
        var depth: u32 = 1;
        while (depth != 0) {
            const inside = try reader.next() orelse break;
            if (is(inside, "(")) depth += 1;
            if (is(inside, ")")) depth -= 1;
        }
        const after = try reader.next() orelse break;
        const kind: Kind = if (is(after, ";"))
            .declaration
        else if (!is(after, "{"))
            continue
        else if (try reader.isStub()) .stub else .code;
        try found.append(a, .{ .at = at, .stands = stands, .kind = kind });
    }
    // Conditions that do not pair up were misread, so none of them counts.
    if (!reader.balanced or reader.open.items.len != 0) {
        for (found.items) |*mention| mention.stands = null;
    }
    return found.items;
}

/// Reads a file's tokens for one system, keeping the conditions around them.
const Reader = struct {
    a: Allocator,
    lexer: Lexer,
    system: System,
    /// The conditional groups open here, the innermost last.
    open: std.ArrayList(Group) = .empty,
    /// False once an `#else`, `#elif` or `#endif` had no `#if`.
    balanced: bool = true,

    const Group = struct {
        /// Whether any branch so far held.
        taken: ?bool,
        /// Whether the branch being read holds.
        now: ?bool,
    };

    /// The next token outside directives.
    fn next(r: *Reader) Allocator.Error!?[]const u8 {
        while (r.lexer.next()) |token| {
            if (is(token, "#")) {
                try r.directive();
            } else if (!is(token, "\n")) return token;
        }
        return null;
    }

    fn stands(r: *const Reader) ?bool {
        var all: ?bool = true;
        for (r.open.items) |group| all = both(all, group.now);
        return all;
    }

    /// Reads a directive to the end of its line, after its `#`.
    fn directive(r: *Reader) Allocator.Error!void {
        var line: std.ArrayList([]const u8) = .empty;
        while (r.lexer.next()) |token| {
            if (is(token, "\n")) break;
            try line.append(r.a, token);
        }
        if (line.items.len == 0) return;
        const rest = line.items[1..];
        const Word = enum { @"if", ifdef, ifndef, elif, elifdef, elifndef, @"else", endif };
        const word = std.meta.stringToEnum(Word, line.items[0]) orelse return;
        const holds: ?bool = switch (word) {
            .@"if", .elif => Condition.read(rest, r.system),
            .ifdef, .elifdef => macroAlone(rest, r.system),
            .ifndef, .elifndef => negated(macroAlone(rest, r.system)),
            .@"else" => true,
            .endif => false,
        };
        switch (word) {
            .@"if", .ifdef, .ifndef => return r.open.append(r.a, .{ .taken = holds, .now = holds }),
            .elif, .elifdef, .elifndef, .@"else", .endif => {},
        }
        if (r.open.items.len == 0) {
            r.balanced = false;
            return;
        }
        if (word == .endif) {
            _ = r.open.pop();
            return;
        }
        const group = &r.open.items[r.open.items.len - 1];
        group.now = both(negated(group.taken), holds);
        group.taken = either(group.taken, holds);
    }

    fn macroAlone(tokens: []const []const u8, system: System) ?bool {
        return if (tokens.len == 1) isDefined(tokens[0], system) else null;
    }

    /// Whether the next tokens are `want`, reading up to the first that is not.
    fn follows(r: *Reader, want: []const []const u8) Allocator.Error!bool {
        for (want) |text| {
            const token = try r.next() orelse return false;
            if (!is(token, text)) return false;
        }
        return true;
    }

    /// Whether the body whose `{` was just read is a stub's, as the file's
    /// doc defines one. Every branch of a condition inside it is read, so all
    /// of them must be.
    fn isStub(r: *Reader) Allocator.Error!bool {
        var failed = false;
        while (try r.next()) |token| {
            if (is(token, "}")) return true;
            if (is(token, "(")) {
                if (!try r.follows(&.{ "void", ")" })) return false;
                const parameter = try r.next() orelse return false;
                if (!isNameStart(parameter[0])) return false;
                if (!try r.follows(&.{";"})) return false;
            } else if (is(token, "SDL_Unsupported")) {
                if (!try r.follows(&.{ "(", ")", ";" })) return false;
                failed = true;
            } else if (is(token, "return")) {
                const value = try r.next() orelse return false;
                if (is(value, "SDL_Unsupported")) {
                    if (!try r.follows(&.{ "(", ")", ";" })) return false;
                } else {
                    const nothing = is(value, "NULL") or is(value, "false") or is(value, "0");
                    if (!failed or !nothing) return false;
                    if (!try r.follows(&.{";"})) return false;
                }
            } else return false;
        }
        return false;
    }
};

/// The expression of an `#if` or `#elif`.
const Condition = struct {
    tokens: []const []const u8,
    system: System,

    /// Null when the value turns on a macro the check does not know, or the
    /// expression is not wholly the syntax the check reads.
    fn read(tokens: []const []const u8, system: System) ?bool {
        var condition: Condition = .{ .tokens = tokens, .system = system };
        const value = condition.any() catch |e| switch (e) {
            error.Unreadable => return null,
        };
        return if (condition.tokens.len == 0) value else null;
    }

    fn any(c: *Condition) error{Unreadable}!?bool {
        var value = try c.all();
        while (c.take("||")) value = either(value, try c.all());
        return value;
    }

    fn all(c: *Condition) error{Unreadable}!?bool {
        var value = try c.one();
        while (c.take("&&")) value = both(value, try c.one());
        return value;
    }

    fn one(c: *Condition) error{Unreadable}!?bool {
        if (c.take("!")) return negated(try c.one());
        if (c.take("(")) {
            const value = try c.any();
            if (!c.take(")")) return error.Unreadable;
            return value;
        }
        if (c.take("defined")) {
            const parenthesis = c.take("(");
            const macro = try c.name();
            if (parenthesis and !c.take(")")) return error.Unreadable;
            return isDefined(macro, c.system);
        }
        if (c.take("0")) return false;
        if (c.take("1")) return true;
        // SDL defines each macro the check knows as 1, and one not defined is 0.
        return isDefined(try c.name(), c.system);
    }

    fn take(c: *Condition, text: []const u8) bool {
        if (c.tokens.len == 0 or !is(c.tokens[0], text)) return false;
        c.tokens = c.tokens[1..];
        return true;
    }

    fn name(c: *Condition) error{Unreadable}![]const u8 {
        if (c.tokens.len == 0 or !isNameStart(c.tokens[0][0])) return error.Unreadable;
        defer c.tokens = c.tokens[1..];
        return c.tokens[0];
    }
};

/// Whether `macro` is defined on `system`; null for one not listed here. The
/// platforms are SDL_platform_defines.h's. SDL_VIDEO_DRIVER_UIKIT is SDL's
/// build configuration's, which sets it for iOS and its relatives alone.
fn isDefined(macro: []const u8, system: System) ?bool {
    const macros = [_]struct { []const u8, []const System }{
        .{ "SDL_PLATFORM_LINUX", &.{.linux} },
        .{ "SDL_PLATFORM_APPLE", &.{ .macos, .ios } },
        .{ "SDL_PLATFORM_MACOS", &.{.macos} },
        .{ "SDL_PLATFORM_IOS", &.{.ios} },
        .{ "SDL_PLATFORM_TVOS", &.{} },
        .{ "SDL_PLATFORM_VISIONOS", &.{} },
        .{ "SDL_PLATFORM_ANDROID", &.{.android} },
        .{ "SDL_PLATFORM_WINDOWS", &.{ .windows, .gdk } },
        .{ "SDL_PLATFORM_WIN32", &.{.windows} },
        .{ "SDL_PLATFORM_GDK", &.{.gdk} },
        .{ "SDL_PLATFORM_WINGDK", &.{.gdk} },
        .{ "SDL_PLATFORM_XBOXONE", &.{} },
        .{ "SDL_PLATFORM_XBOXSERIES", &.{} },
        .{ "SDL_VIDEO_DRIVER_UIKIT", &.{.ios} },
    };
    for (macros) |entry| {
        if (is(entry[0], macro)) return std.mem.findScalar(System, entry[1], system) != null;
    }
    return null;
}

// Three-valued logic: a known operand decides where it can.

fn negated(value: ?bool) ?bool {
    return if (value) |known| !known else null;
}

fn both(left: ?bool, right: ?bool) ?bool {
    if (left == false or right == false) return false;
    if (left == null or right == null) return null;
    return true;
}

fn either(left: ?bool, right: ?bool) ?bool {
    return negated(both(negated(left), negated(right)));
}

/// C's tokens, as far as the proof needs them: a name or number, a literal,
/// `&&`, `||`, the end of a line, or any other single byte. Comments and
/// joined lines are skipped.
const Lexer = struct {
    text: []const u8,
    at: usize = 0,

    fn next(l: *Lexer) ?[]const u8 {
        while (l.at < l.text.len) {
            const rest = l.text[l.at..];
            if (std.mem.startsWith(u8, rest, "/*")) {
                l.at = if (std.mem.findPos(u8, l.text, l.at + 2, "*/")) |end| end + 2 else l.text.len;
            } else if (std.mem.startsWith(u8, rest, "//")) {
                l.at = std.mem.findScalarPos(u8, l.text, l.at, '\n') orelse l.text.len;
            } else if (std.mem.startsWith(u8, rest, "\\\n")) {
                l.at += 2;
            } else if (rest[0] != '\n' and std.ascii.isWhitespace(rest[0])) {
                l.at += 1;
            } else break;
        } else return null;

        const start = l.at;
        const first = l.text[start];
        l.at += 1;
        if (isNamePart(first)) {
            while (l.at < l.text.len and isNamePart(l.text[l.at])) l.at += 1;
        } else if (first == '"' or first == '\'') {
            // An unpaired quote, as in an #error's text, ends with its line.
            while (l.at < l.text.len and l.text[l.at] != '\n') {
                const byte = l.text[l.at];
                l.at = @min(l.at + @as(usize, if (byte == '\\') 2 else 1), l.text.len);
                if (byte == first) break;
            }
        } else if ((first == '&' or first == '|') and l.at < l.text.len and l.text[l.at] == first) {
            l.at += 1;
        }
        return l.text[start..l.at];
    }
};

fn isNamePart(byte: u8) bool {
    return std.ascii.isAlphanumeric(byte) or byte == '_';
}

fn isNameStart(byte: u8) bool {
    return isNamePart(byte) and !std.ascii.isDigit(byte);
}

fn is(token: []const u8, text: []const u8) bool {
    return std.mem.eql(u8, token, text);
}

// ---- tests ----

const test_header =
    \\#ifndef SDL_a_h_
    \\#define SDL_a_h_
    \\#ifdef SDL_PLATFORM_ANDROID
    \\/** Prose that names SDL_A(); is no declaration. */
    \\extern SDL_DECLSPEC void * SDLCALL SDL_A(int a, SDL_Callback (*b)(void));
    \\#endif /* SDL_PLATFORM_ANDROID */
    \\#endif
    \\
;

const test_stub =
    \\#ifndef SDL_PLATFORM_ANDROID
    \\void *SDL_A(int a, SDL_Callback (*b)(void))
    \\{
    \\    (void)a;
    \\    SDL_Unsupported(); // it's a stub
    \\    return NULL;
    \\}
    \\#endif
    \\
;

/// Checks SDL_A, declared by `header` and defined by `source`, as Android's
/// alone: proven when `needle` is null, else refused with `needle` in the message.
fn expectProof(header: []const u8, source: []const u8, needle: ?[]const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const why = try refusal(arena.allocator(), "SDL_A", "SDL_a.h", .{
        .headers = &.{.{ .path = "SDL_a.h", .text = header }},
        .sources = &.{.{ .path = "src/a.c", .text = source }},
    }, .android);
    const wanted = needle orelse {
        if (why) |text| {
            std.log.err("expected a proof, got: {s}", .{text});
            return error.TestUnexpectedRefusal;
        }
        return;
    };
    const text = why orelse {
        std.log.err("expected a refusal with \"{s}\", got none", .{wanted});
        return error.TestExpectedRefusal;
    };
    if (std.mem.find(u8, text, wanted) == null) {
        std.log.err("expected \"{s}\" in: {s}", .{ wanted, text });
        return error.TestMissingMessage;
    }
}

/// A definition of SDL_A with `body` between its braces.
fn withBody(comptime body: []const u8) []const u8 {
    return "void *SDL_A(int a)\n{\n" ++ body ++ "\n}\n";
}

test "a function declared for Android alone, and a stub on every target built, is proven" {
    try expectProof(test_header, test_stub, null);
}

test "a declaration that a target or another platform may see is refused, and one the platform does not" {
    const declaration = "extern SDL_DECLSPEC void * SDLCALL SDL_A(void);\n";
    try expectProof(declaration, test_stub, "from declaring it on linux");
    try expectProof("#ifndef SDL_PLATFORM_LINUX\n" ++ declaration ++ "#endif\n", test_stub, "from declaring it on macos");
    try expectProof("#if defined(SDL_PLATFORM_ANDROID) || defined(SDL_PLATFORM_WINDOWS)\n" ++ declaration ++ "#endif\n", test_stub, "from declaring it on windows");
    try expectProof("#ifdef SDL_NEW_MACRO\n" ++ declaration ++ "#endif\n", test_stub, "from declaring it on linux");
    try expectProof("#if 0\n" ++ declaration ++ "#endif\n", test_stub, "does not declare it for android");
    try expectProof("#ifdef SDL_PLATFORM_IOS\n" ++ declaration ++ "#endif\n", test_stub, "does not declare it for android");
    try expectProof("", test_stub, "does not declare it for android");
    try expectProof("#if defined(SDL_PLATFORM_ANDROID) || defined(SDL_PLATFORM_GDK)\n" ++ declaration ++ "#endif\n", test_stub, "from declaring it for gdk too");
    // An #endif too many: the conditions were misread, so none counts.
    try expectProof(test_header ++ "#endif\n", test_stub, "from declaring it on linux");
}

test "a stub fails or does nothing, and anything more is not a stub" {
    inline for (.{
        "",
        "SDL_Unsupported();",
        "(void)a; return SDL_Unsupported();",
        "SDL_Unsupported(); return NULL;",
        "SDL_Unsupported(); return false;",
        "SDL_Unsupported(); return 0; /* Work(); */",
    }) |body| try expectProof(test_header, withBody(body), null);
    inline for (.{
        "Work();",
        "SDL_Unsupported(); Work();",
        "(void)Work();",
        "(void)a++;",
        "return false;",
        "return true;",
        "SDL_Unsupported(); return true;",
        "SDL_Unsupported(); return 0x10;",
        "return SDL_Unsupported() || Work();",
        "return SDL_SetError(\"no\");",
        "if (a) { SDL_Unsupported(); }",
        "SDL_Unsupported();\n#ifdef SDL_PLATFORM_LINUX\nWork();\n#endif",
    }) |body| try expectProof(test_header, withBody(body), "src/a.c:1 defines it on linux, and the body is not a stub's");
}

test "a real body on one target is refused, naming it" {
    const real = "void *SDL_A(int a)\n{\n    return Work(a);\n}\n";
    try expectProof(test_header, "#ifdef SDL_PLATFORM_WINDOWS\n" ++ real ++ "#else\n" ++ test_stub ++ "#endif\n", "src/a.c:2 defines it on windows, and the body is not a stub's");
    try expectProof(test_header, "#if defined(SDL_PLATFORM_LINUX)\n" ++ test_stub ++ "#elif defined(SDL_PLATFORM_APPLE)\n" ++ real ++ "#else\n" ++ test_stub ++ "#endif\n", "defines it on macos");
    // Real code for Android alone changes nothing.
    try expectProof(test_header, "#ifdef SDL_PLATFORM_ANDROID\n" ++ real ++ "#endif\n" ++ test_stub, null);
    // Real code in a file only one target compiles shows as a missing stub.
    try expectProof(test_header, "#ifndef SDL_PLATFORM_LINUX\n" ++ test_stub ++ "#endif\n", "no source compiled for every target has a stub of it on linux");
    // A call is not a definition.
    try expectProof(test_header, "void b(void)\n{\n    SDL_A(1);\n    if (SDL_A(1)) {\n    }\n}\n", "has a stub of it on linux");
}

test "a stub under a condition the check cannot read is refused" {
    inline for (.{
        "#ifndef SDL_NEW_MACRO\n",
        "#if SDL_VERSION_ATLEAST(3, 4, 0)\n",
        "#if SDL_PLATFORM_ANDROID == 0\n",
        "#if !defined(SDL_PLATFORM_ANDROID\n",
    }) |condition| try expectProof(test_header, condition ++ test_stub ++ "#endif\n", "src/a.c:3 defines it under a condition the check cannot read for linux");
}

test "conditions are evaluated with C's nesting and precedence, and an unknown stays one" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // Each condition's value on Linux.
    const cases = [_]struct { []const u8, ?bool }{
        .{ "defined(SDL_PLATFORM_LINUX)", true },
        .{ "defined SDL_PLATFORM_LINUX", true },
        .{ "!defined(SDL_PLATFORM_LINUX)", false },
        .{ "SDL_PLATFORM_LINUX", true },
        .{ "SDL_PLATFORM_GDK", false },
        .{ "1 || 0 && 0", true },
        .{ "(1 || 0) && 0", false },
        .{ "!(0 || 0)", true },
        .{ "!0 && 1", true },
        .{ "defined(SDL_PLATFORM_LINUX) && \\\n !defined(SDL_PLATFORM_ANDROID) // both", true },
        .{ "defined(UNKNOWN)", null },
        .{ "!defined(UNKNOWN)", null },
        // A known operand decides whatever the unknown one is.
        .{ "defined(UNKNOWN) && defined(SDL_PLATFORM_GDK)", false },
        .{ "defined(UNKNOWN) || defined(SDL_PLATFORM_LINUX)", true },
        .{ "defined(UNKNOWN) || defined(SDL_PLATFORM_GDK)", null },
        // Syntax the evaluator does not read, even where one side is known.
        .{ "1 + 1", null },
        .{ "0 && F(1)", null },
        .{ "1 || UNKNOWN > 2", null },
        .{ "1 & 1", null },
        .{ "2", null },
        .{ "(1", null },
        .{ "1 ||", null },
        .{ "", null },
    };
    for (cases) |case| {
        const text = try a.print("#if {s}\nvoid SDL_A(void);\n#endif\n", .{case[0]});
        const found = try mentions(a, "SDL_A", text, .linux);
        try std.testing.expectEqual(1, found.len);
        std.testing.expectEqual(case[1], found[0].stands) catch |e| {
            std.debug.print("#if {s}\n", .{case[0]});
            return e;
        };
    }

    const chain =
        \\#if defined(SDL_PLATFORM_GDK)
        \\void SDL_A(int gdk);
        \\#elif defined(SDL_PLATFORM_LINUX)
        \\#  if defined(SDL_PLATFORM_ANDROID)
        \\void SDL_A(int nested);
        \\#  else
        \\void SDL_A(int linux);
        \\#  endif
        \\#elif 1
        \\void SDL_A(int late);
        \\#else
        \\void SDL_A(int never);
        \\#endif
        \\void SDL_A(int outside);
    ;
    const found = try mentions(a, "SDL_A", chain, .linux);
    try std.testing.expectEqual(6, found.len);
    for (found, [_]?bool{ false, false, true, false, false, true }) |mention, stands|
        try std.testing.expectEqual(stands, mention.stands);
}
