//! SDL's CMake files as a list of commands, each with the blocks it is in, and
//! the commands that set a key of SDL_build_config.h. Nothing is run:
//! build/linux/page.zig writes what is found into docs/linux-config.md, and a
//! change of SDL's files changes that page.
//!
//! Development only: a consumer's build does not run this file.
const std = @import("std");
const Allocator = std.mem.Allocator;

/// The files that decide a key on Linux. The rest of cmake/ is for other
/// platforms, for tests or for packaging.
pub const files = [_][]const u8{
    "CMakeLists.txt",           "cmake/macros.cmake", "cmake/sdlchecks.cmake",
    "cmake/sdlcompilers.cmake", "cmake/sdlcpu.cmake", "cmake/sdlplatform.cmake",
};

pub const Arg = struct {
    /// As written, with its quotes.
    text: []const u8,

    /// Without its quotes.
    pub fn plain(a: Arg) []const u8 {
        return if (a.text[0] == '"') a.text[1 .. a.text.len - 1] else a.text;
    }
};

pub const Command = struct {
    file: []const u8,
    /// In lower case.
    name: []const u8,
    args: []const Arg,
    /// The blocks it is in, the outermost first.
    within: []const *const Command,
    /// Of an elseif() or else(), the if() it belongs to.
    opening: ?*const Command,

    fn is(c: *const Command, any: []const []const u8) bool {
        for (any) |name| if (std.mem.eql(u8, c.name, name)) return true;
        return false;
    }

    /// It opens, divides or closes a block, and sets nothing.
    fn isFlow(c: *const Command) bool {
        return c.is(&.{ "if", "elseif", "else", "while", "foreach", "macro", "function" }) or std.mem.startsWith(u8, c.name, "end");
    }

    fn names(c: *const Command, text: []const u8) bool {
        for (c.args) |a| if (std.mem.eql(u8, a.plain(), text)) return true;
        return false;
    }
};

pub const Commands = []const *const Command;

pub fn read(arena: Allocator, io: std.Io, sdl: std.Io.Dir) !Commands {
    var out: std.ArrayList(*const Command) = .empty;
    for (files) |file| {
        var s: Scanner = .{ .text = try sdl.readFileAlloc(io, file, arena, .limited(1 << 22)) };
        errdefer std.log.err("{s}: cannot read the command that ends at byte {d}", .{ file, s.at });
        var open: std.ArrayList(*const Command) = .empty;
        while (try s.command(arena)) |read_command| {
            const c = try arena.create(Command);
            c.* = read_command;
            c.file = file;
            const divides = c.is(&.{ "elseif", "else" });
            if (divides or c.is(&.{ "endif", "endwhile", "endforeach", "endmacro", "endfunction" })) {
                const last = open.pop() orelse return error.UnreadableCMake;
                if (divides) c.opening = last.opening orelse last;
            }
            c.within = try arena.dupe(*const Command, open.items);
            if (divides or c.is(&.{ "if", "while", "foreach", "macro", "function" })) try open.append(arena, c);
            try out.append(arena, c);
        }
        if (open.items.len != 0) return error.UnreadableCMake;
    }
    return out.items;
}

const Scanner = struct {
    text: []const u8,
    at: usize = 0,

    fn next(s: Scanner) u8 {
        return if (s.at < s.text.len) s.text[s.at] else 0;
    }

    fn command(s: *Scanner, arena: Allocator) !?Command {
        s.space();
        if (s.at == s.text.len) return null;
        const start = s.at;
        while (std.ascii.isAlphanumeric(s.next()) or s.next() == '_') s.at += 1;
        const name = try std.ascii.allocLowerString(arena, s.text[start..s.at]);
        s.space();
        if (name.len == 0 or s.next() != '(') return error.UnreadableCMake;
        s.at += 1;
        var args: std.ArrayList(Arg) = .empty;
        var depth: usize = 1;
        while (true) {
            s.space();
            const from = s.at;
            switch (s.next()) {
                0 => return error.UnreadableCMake,
                '(', ')' => |c| {
                    s.at += 1;
                    if (c == '(') depth += 1 else depth -= 1;
                    if (depth == 0) break;
                },
                '"' => try s.quoted(),
                else => if (!s.bracket()) while (true) switch (s.next()) {
                    0, ' ', '\t', '\r', '\n', '(', ')', '#' => break,
                    '\\' => s.at += 2,
                    '"' => try s.quoted(),
                    else => s.at += 1,
                },
            }
            try args.append(arena, .{ .text = s.text[from..s.at] });
        }
        return .{ .file = "", .name = name, .args = args.items, .within = &.{}, .opening = null };
    }

    /// Skips white space and comments.
    fn space(s: *Scanner) void {
        while (true) switch (s.next()) {
            ' ', '\t', '\r', '\n' => s.at += 1,
            '#' => {
                s.at += 1;
                if (!s.bracket()) s.at = std.mem.findScalarPos(u8, s.text, s.at, '\n') orelse s.text.len;
            },
            else => return,
        };
    }

    /// Skips from a quote to the one that closes it.
    fn quoted(s: *Scanner) !void {
        s.at += 1;
        while (s.next() != '"') {
            if (s.at >= s.text.len) return error.UnreadableCMake;
            s.at += if (s.next() == '\\') 2 else 1;
        }
        s.at += 1;
    }

    /// Skips [[ ]], with any number of = between the brackets.
    fn bracket(s: *Scanner) bool {
        const rest = s.text[s.at..];
        if (rest.len == 0 or rest[0] != '[') return false;
        const equals = std.mem.findNonePos(u8, rest, 1, "=") orelse return false;
        if (rest[equals] != '[') return false;
        var end = equals;
        while (std.mem.findScalarPos(u8, rest, end + 1, ']')) |close| {
            end = close;
            const after = rest[close + 1 ..];
            if (after.len >= equals and std.mem.eql(u8, after[0 .. equals - 1], rest[1..equals]) and after[equals - 1] == ']') {
                s.at += close + equals + 1;
                return true;
            }
        }
        return false;
    }
};

/// The keys of SDL_build_config.h.cmake, in its order.
pub fn keys(arena: Allocator, template: []const u8) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, template, '\n');
    while (lines.next()) |line| {
        var words = std.mem.tokenizeAny(u8, line, " \t\r");
        const directive = words.next() orelse continue;
        const key = words.next() orelse continue;
        const placeholder = std.mem.startsWith(u8, words.next() orelse "", "@");
        if (std.mem.eql(u8, directive, "#cmakedefine") or (std.mem.eql(u8, directive, "#define") and placeholder)) {
            try out.append(arena, key);
        }
    }
    return out.items;
}

pub const Site = struct {
    command: *const Command,
    /// Where a foreach() makes the key's name from a word of a list, the
    /// command that puts the word there.
    word: ?*const Command = null,
};

/// The commands that name `key`, or make its name in a foreach(): what sets it.
pub fn sites(arena: Allocator, commands: Commands, key: []const u8) ![]const Site {
    var out: std.ArrayList(Site) = .empty;
    for (commands) |c| {
        if (c.isFlow()) continue;
        if (c.names(key)) {
            try out.append(arena, .{ .command = c });
            continue;
        }
        for (c.args) |a| {
            // HAVE_${NAME}_SUFFIX
            const prefix, const rest = std.mem.cut(u8, a.plain(), "${") orelse continue;
            const variable, const suffix = std.mem.cutScalar(u8, rest, '}') orelse continue;
            if (prefix.len == 0 or !isName(prefix) or !isName(variable) or !isName(suffix)) continue;
            const end = std.mem.cutPrefix(u8, key, prefix) orelse continue;
            const word = std.mem.cutSuffix(u8, end, suffix) orelse continue;
            for (c.within) |loop| {
                if (std.mem.eql(u8, loop.name, "foreach")) try lists(arena, &out, commands, c, loop, word);
            }
        }
    }
    return out.items;
}

/// Adds a site for each command that gives `loop` the word `word`: the loop
/// itself, one that names its list, or a call of a macro that does.
fn lists(arena: Allocator, out: *std.ArrayList(Site), commands: Commands, command: *const Command, loop: *const Command, word: []const u8) !void {
    for (commands) |c| {
        const has = for (c.args) |a| {
            if (isWord(a.plain(), word)) break true;
        } else false;
        if (!has) continue;
        const fills = c == loop or (!c.isFlow() and (namesList(c, loop) or for (commands) |inner| {
            if (inner.isFlow() or !namesList(inner, loop)) continue;
            const outer = for (inner.within) |w| {
                if (std.mem.eql(u8, w.name, "macro")) break w;
            } else continue;
            if (std.ascii.eqlIgnoreCase(outer.args[0].text, c.name)) break true;
        } else false));
        if (fills) try out.append(arena, .{ .command = command, .word = if (c == loop) null else c });
    }
}

fn namesList(c: *const Command, loop: *const Command) bool {
    for (loop.args[1..]) |a| {
        if (c.names(std.mem.trim(u8, a.plain(), "${}"))) return true;
    }
    return false;
}

fn isName(text: []const u8) bool {
    for (text) |c| if (!std.ascii.isAlphanumeric(c) and c != '_') return false;
    return true;
}

/// SDL's CMake makes SYS_TYPES_H of sys/types.h.
fn isWord(text: []const u8, word: []const u8) bool {
    if (text.len != word.len) return false;
    for (text, word) |a, b| {
        const upper = if (a == '.' or a == '/') '_' else std.ascii.toUpper(a);
        if (upper != b) return false;
    }
    return true;
}

/// One number for every command of `file`: it changes with any of them, and not
/// with comments or layout. project() is left out, since it has SDL's version.
pub fn digest(commands: Commands, file: []const u8) u32 {
    var hash: std.hash.Crc32 = .init();
    for (commands) |c| {
        if (!std.mem.eql(u8, c.file, file) or std.mem.eql(u8, c.name, "project")) continue;
        hash.update(c.name);
        for (c.args) |a| {
            hash.update(" ");
            hash.update(a.text);
        }
        hash.update("\n");
    }
    return hash.final();
}

test "a command, its arguments and its blocks" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    var s: Scanner = .{ .text =
        \\# a comment )
        \\Check([==[ ) ]=] ]==] "a \" b" NOT(${X} STREQUAL a"b c") #[[ ) ]] last)
    };
    const c = (try s.command(arena_state.allocator())).?;
    try std.testing.expectEqualStrings("check", c.name);
    const expected = [_][]const u8{ "[==[ ) ]=] ]==]", "\"a \\\" b\"", "NOT", "(", "${X}", "STREQUAL", "a\"b c\"", ")", "last" };
    try std.testing.expectEqual(expected.len, c.args.len);
    for (expected, c.args) |text, arg| try std.testing.expectEqualStrings(text, arg.text);
    try std.testing.expect(try s.command(arena_state.allocator()) == null);
}
