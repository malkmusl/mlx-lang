# Canonical self-hosted Mlx compiler

This directory contains the canonical Mlx compiler written entirely in Mlx.
The intended cold bootstrap is for `mlx0` to compile it into `mlx1`, which
then compiles the same sources into `mlx2`. Currently `mlx0` cannot complete
that build; see "Bootstrapping" below. Do not add Zig dependencies here.

The executable entry point is intentionally small, while the compiler and its
runtime foundation remain independent of libc and Zig dependencies:

- `token.mlx` defines the stable token representation.
- `lexer/` implements the complete normative token set, longest-match operator
  algebra, nested comments, literals, newline filtering, and growing token
  storage. `lexer.mlx` remains its compact public facade.
- `ast/` owns the compact indexed syntax-node store.
- `parser/` implements declarations, types, Pratt expressions, statements,
  control flow, and bounded error recovery. `parser.mlx` is its public facade.
- `sema/types/` owns canonical type interning, layouts, coercion checks and
  syntax-type resolution. Struct, enum, union and tuple layouts retain field
  metadata for layout/reflection builtins; `types.mlx` is its public facade.
- `sema/symbols/` owns declaration symbols, nested lexical scopes, duplicate
  detection and move states; `symbols.mlx` is its public facade.
- `sema/declarations.mlx` resolves top-level binding and function signatures
  before body analysis, including native tuple return types.
- `sema/functions.mlx` and `sema/control_flow.mlx` bind parameters and locals,
  validate calls/returns, and analyze `if`, `while`, `for`, `break` and
  `continue` paths without expanding the declaration facade.
- `sema/builtins/` registers the complete normative `@` builtin namespace and
  centralizes arity/result typing; `builtins.mlx` is its public facade.
- `sema/comptime/` evaluates bootstrap integer/boolean constants, branches and
  layout predicates under a bounded evaluation quota; `comptime.mlx` is its
  public facade.
- `modules/` classifies and normalizes every normative import form, recursively
  loads a deduplicated cycle-safe source graph, owns per-file scopes, and binds
  public module namespaces into semantic field lookup; `modules.mlx` is its
  public facade.
- `source.mlx` owns complete source-file loading through an explicit allocator.
- `diagnostic.mlx` provides stable codes, phases, severity, source spans, causes,
  messages, and terminal rendering.
- `driver/` owns command-line options, progress/trace reporting, frontend
  analysis, lowering, backend orchestration and cleanup; `main.mlx` is the thin
  executable entry point.
- `ir/inline.mlx` recognizes safe direct-return inline candidates. Explicit
  `inline` requests are honored when eligible, `noinline` vetoes automatic
  expansion, and `-O2`/`-O3` enable increasingly broad cost-limited automatic
  inlining. Recursive expansion is bounded and falls back to an ordinary call.
- `ir/optimize.mlx` performs mandatory LIR canonicalization, constant and
  branch folding, local load forwarding, stack-slot promotion and dead-code
  elimination.
- `backend/x86_64/codegen/` separates mutable backend state from label,
  memory, arithmetic, value, call and control-flow instruction emission;
  `backend/x86_64/codegen.mlx` is the public `Codegen` facade.
- `object/symbol_table.mlx` adds a symbol table (`.symtab`, `.strtab`) to
  every x86_64 executable and shared object: each function is named where it
  is declared, `path:line:name` (for example
  `projects/desktop/files/main.mlx:1234:drawRow`), and the runtime's routines
  keep theirs (`_start`, `__mlx_*`). `nm`, `gdb` and `perf` show them, and the
  crash handler of every program, the compiler itself among them
  (`std/src/crash.mlx`, installed first thing in `main.mlx`; the driver
  says the phase and the module it is at with `crash.contextAt`) names
  the functions a crash went through with them. The lowering keeps each function's module and name
  offset on its LIR symbol for this. It also adds a line table
  (`.mlx_lines`): the lowering notes on every LIR instruction where in the
  source it comes from (`lir.setSource`), the backend notes where its
  machine code starts, and the table lists where each line's code begins
  ("MLXLINES", entries of code offset, file and line, then the files'
  paths). The crash handler names the exact line with it.
  `tools/check_crash_report.sh` checks both. A program with block literals
  gets `.mlx_tasks` too (`object/task_table.mlx`): where each literal
  stands, what it captures and how, what it gives and what ends it, for
  `mlx-codemap tasks` and Observatory (docs/reference/formats.md).
- `backend/aarch64/` is the AArch64 backend with the same module split, plus
  `codegen/runtime.mlx` (arena, byte mask and the x86_64-to-aarch64 syscall
  translator). `--target=aarch64-linux` writes an executable through
  `object/elf64_aarch64.mlx`; `--target=aarch64-android` writes a shared
  object, or an APK through `object/android/` (manifest, dex, zip, RSA/X.509
  signing, APK Signature Scheme v2/v3). See `docs/reference/android.md`.

The bootstrap std also provides growing byte and record vectors, string symbol
maps, arena/fixed/page allocators, Linux files and process arguments, and direct
ELF64 executable output. This is the foundation needed to implement the full
Mlx1 lexer, parser, AST, semantic pipeline, LIR, and backend. This minimal
compiler std is Stage-1 Core. `std.xml`, `std.json`, broader POSIX support,
Wayland, and other protocols are non-blocking Stage-1 Extensions rather than
dependencies of the compiler or self-hosting path.

Build the self-hosted compiler with:

```sh
./mlx build mlx1                      # zig builds mlx0, mlx0 builds mlx1
zig-out/bin/mlx1 tests/01_basic.mlx
```

The canonical driver accepts `-O0`, `-O1`, `-O2`, and `-O3`. Runtime safety is
enabled by default at every optimization level and can be selected explicitly
with `--safety=on` or `--safety=off`; it is independent of optimization. The current
bootstrap distinction is intentionally narrow: explicit eligible `inline`
functions can expand at every level, O2 automatically expands only very small
eligible functions, and O3 uses a larger cost budget. The remaining global
optimization and register-allocation work is tracked separately.

`--depfile=PATH` writes every module the compiler loaded, one path per line
(as the loader named them, relative to the working directory), once the
module graph is loaded: `mlx build` decides by these files whether an
output is current. `mlx build [ARGS...]` (the first argument `build`) runs
the `build.mlx` of the working directory
([`driver/build_command.mlx`](driver/build_command.mlx),
[`docs/reference/build-system.md`](../../docs/reference/build-system.md)).

Progress reporting is enabled by default and records the duration of every
pipeline step. A rejected compilation marks the active step as `failed`, reports
its duration and semantic error count, and prints stable `MLX-E...` diagnostics
on stderr. `--quiet` disables progress output; `--trace` additionally prints
input paths, module graph details, LIR counts, and unresolved backend symbols.
Lexer/parser failures additionally identify the failing module and first bad
byte instead of collapsing to a generic module-graph error.

## Bootstrapping: what the compiler's sources may use

The compiler is built by an older compiler: `tools/ensure_compiler.sh`
builds the current sources with the previous canonical `mlx4` (kept as
`mlx-out/bin/compiler/mlx4.previous` when a new one is installed), and
falls back to `zig-out/bin/mlx0` (from `compiler/bootstrap`, Zig) when
there is none. So everything `main.mlx` imports, transitively (the
compiler, `std/bootstrap`, and the few `std/src` modules of the crash
report: `crash`, `leaks`, `diagnostics`, `turns`, `heap`, `io`), is
written in the language those compilers already know:

- No new language feature until the previous canonical compiler has it:
  a feature is used in the compiler only after a canonical `mlx4` that
  supports it was installed. The generic aggregate types
  (`fn List(comptime T: type) -> type { return struct { ... } }`) and the
  standard containers built on them (`std.HashMap`, `std.ArrayList`) are
  for programs, not for the compiler or `std/bootstrap`.
- Never the std root. `@import("std")` (`std/src/std.mlx`) brings in every
  std module, the containers among them; the closure imports the modules
  it needs by path instead (`@import("../bootstrap/text.mlx")`,
  `@import("./diagnostics.mlx")`). `codemap.layers` states this for each
  module of the closure, and `mlx-codemap layers` checks it.
- What mlx0 knows: the language the closure is written in, including
  module variables (in static storage, written before `main`), aggregate
  namespaces with their constants and methods, the atomic builtins,
  `@frameAddress`, and casts between integers, pointers and functions. A
  construct new to the closure must be taught to mlx0
  (`compiler/bootstrap`, with a program in `tests/mlx0` that exits 13
  built by mlx0 and by the canonical compiler) before the closure uses
  it. No import cycles: mlx0 does not analyze a module graph with a cycle
  (`std.crash` gives `std.leaks` its `describeReturn` with
  `leaks.describeWith` instead of being imported back).

`tools/check_bootstrap.sh` is the check: the previous canonical compiler
builds `main.mlx` and the compiler it builds compiles and runs a test, the
closure (the build's `--depfile`) does not reach `std/src/std.mlx`, and
`mlx-codemap layers` finds nothing against `codemap.layers`. Where there is
an mlx0 (`./mlx build bootstrap`, with zig), it also compiles and runs the
programs of `tests/mlx0`, builds the compiler (mlx1), and the chain from
it reaches its fixed point: mlx1 compiles and runs the tests, builds
mlx2, mlx2 builds mlx3, mlx3 builds mlx4, and mlx3 and mlx4 are the same
bytes. `MLX0_STRICT=0` relaxes the build and the chain to notes.

mlx1 is a slow compiler (mlx0's code keeps every value in its frame
slot), not a different one: the mlx2 it builds is byte for byte the
compiler the canonical `mlx4` builds from the same sources. The chain by
hand:

```sh
./mlx build bootstrap                       # zig-out/bin/mlx0, mlx-lsp, mlx1
zig-out/bin/mlx1 compiler/selfhost/main.mlx -o /tmp/mlx2
/tmp/mlx2 compiler/selfhost/main.mlx -o /tmp/mlx3
/tmp/mlx3 compiler/selfhost/main.mlx -o /tmp/mlx4
cmp /tmp/mlx3 /tmp/mlx4
```
