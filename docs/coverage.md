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

- **`.wrapped`**: a function of the Zig API calls it.
- **`.open`**: declared in `zplatform.c`, not wrapped yet.
- **`.raw`**: declared in `zplatform.c` and deliberately not wrapped, with a
  reason and a prose `.text`:
  - `.std`: Zig's std does the same job; `.by` is the `std.` path that does
    it;
  - `.superseded`: another wrapper does it strictly better; `.by` is the
    `zplatform.` path of that wrapper;
  - `.platform`: a platform outside this build's targets (Android, iOS,
    GDK); no `.by`. Still declared and reachable raw, and counted as open,
    since a mobile target needs it wrapped.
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
- a `.std` verdict whose `.by` is not a dotted path starting `std.`, and a
  `.superseded` one whose `.by` does not resolve: read from
  `src/zplatform.zig` through its imports, aliases and containers, as a
  reader would, to a `pub` declaration or field;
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

Declaration is the ABI check's to prove, not the ledger's: its second test
refuses an exported function that `zplatform.c` does not declare, and its
first a raw file that declares a function its header does not export.

## The tally

`zig build coverage-table` prints the verdicts by group, and the README's
table is that output: preflight's snippets check runs the step and refuses
a README whose copy differs. The README states no other count of the
ledger's.
