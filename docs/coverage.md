# Coverage

How zplatform accounts for every function SDL exports, and what checks the
account. Design section 11 has the reasons.

## The ledger

`ci/ledger.zon` has one entry per name in SDL's export list
(`src/dynapi/SDL_dynapi.sym` of the pinned SDL), sorted by name. An
entry holds:

- what SDL's headers say of the function, harvested by `tools/harvest.zig`:
  the header that declares it (`.header`), its thread class and rule
  (`.thread`, `.rule`), whether the caller frees what it returns (`.frees`)
  or SDL keeps it (`.borrowed`), and the release that added it (`.since`);
- for a function SDL does not tag with a thread rule, the class read from
  SDL's source and its evidence (docs/threading.md);
- its verdict.

## Verdicts

The set is closed:

- **`.wrapped`**: a function of the Zig API calls it. Where the entry also has
  `.platform` (`.android`, `.ios` or `.gdk`), SDL has the function on that
  platform alone, and so does the API: a call compiled for another target is a
  compile error. `.ios` stands for tvOS and visionOS too, as in SDL's header.
- **`.open`**: declared in `zplatform.c`, with no other verdict. The harvester
  writes it for each function, and it stays until a verdict is given. None of
  SDL 3.4.22's is open.
- **`.raw`**: declared in `zplatform.c` and deliberately not wrapped, with a
  reason and a prose `.text`:
  - `.std`: Zig itself does the same job; `.by` is the `std.` path that does
    it, or the language's builtin, with its `@` (`@memmove`);
  - `.superseded`: another wrapper does it strictly better; `.by` is the
    `zplatform.` path of that wrapper.

  A part of a `.by` path that is no identifier is quoted, as in Zig source:
  `std.hash.crc.@"CRC-16/ARC"`.
- **`.exempt`**: not declared at all, with the reason. `JNI_OnLoad`, which
  SDL exports for Android's Java loader and no header declares, is the one.

## The check

`zig build check-coverage` runs `ci/coverage.zig` over the ledger and a
fresh harvest of the pinned SDL. It is one of preflight's extra checks, so
every lint runs it. It refuses, naming the entry:

- an exported name with no entry, an entry that names no export, and
  entries out of order or repeated;
- a harvested field that differs from the harvest, or is missing, so an
  SDL upgrade that changes a header fails until the entry is reviewed;
- a verdict outside the set, or with an empty text;
- a `.std` verdict whose `.by` is neither a dotted path starting `std.` nor a
  name in `std.zig.BuiltinFn.list`. That the path exists is the compiler's to
  say: `ci/std_names_test.zig`, one of the tests, looks each up in std;
- a `.superseded` verdict whose `.by` does not resolve: read from
  `src/zplatform.zig` through its imports, aliases and containers, as a
  reader would, to a `pub` declaration or field;
- a `.platform` on a verdict that is not `.wrapped`, or that SDL's source does
  not prove (below);
- an untagged function without an assigned class, an assignment on a
  function SDL tags, and a family without evidence or without a function;
- a `.wrapped` verdict that no API source calls: no `c.<header>.SDL_Name`
  in `src/**/*.zig` outside `src/c/`, `src/c.zig`, `src/testing/`,
  `src/tests.zig` and the `*_test.zig` files;
- a call to a main-thread function in an API source that does not follow
  `thread_class.main(` in the function around it;
- a header that declares functions and belongs to no group of design
  section 1.

The source checks are lexical: they read tokens, not types. A call through
an alias of `c` or of a function would escape them, and BINDING.md's naming
rule forbids such aliases.

### The proof of a `.platform`

A compile error in place of a function must take nothing from a program. So
`ci/platform.zig` reads SDL for each entry with a `.platform`. The header must
declare the function for that platform, and for neither other of Android, iOS
and GDK. On Linux, macOS and Windows alike, both of these must hold:

- The header's declaration is preprocessed out there.
- A source `build/sdl.zig` compiles for every target (`common_sources`)
  defines the function as a stub, under conditions that are certainly true.
  SDL exports every name on every system, so it has such stubs, and a program
  defines a function once: where the stub is compiled, no other body is.

A stub is a body with no statement but `(void)parameter;`,
`SDL_Unsupported();`, `return SDL_Unsupported();` and, after an
`SDL_Unsupported()`, `return NULL;`, `return false;` or `return 0;`. An empty
body is one. A value returned with no error set is an answer, not a stub.

Conditions are evaluated, not matched as text: `#if`, `#ifdef`, `#ifndef`,
`#elif` and `#else`, nested, with `defined`, `!`, `&&`, `||` and parentheses.
Each is true, false or unknown. A macro the check does not know and syntax it
does not read are unknown, and an unknown where the proof needs an answer
refuses the entry. The macros the check knows name platforms, not
processors, so an answer holds for x86_64 and aarch64.

Declaration is the ABI check's to prove, not the ledger's: it refuses an
exported function that `zplatform.c` does not declare, and a raw file that
declares a function its header does not export.

## The tally

`zig build coverage-table` prints the verdicts by group, and the README's
table is that output: preflight's snippets check runs the step and refuses
a README whose copy differs. The README states no other count of the
ledger's.
