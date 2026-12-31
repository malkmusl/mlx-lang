# The self-hosted compiler

**Source:** `compiler/selfhost/README.md` (authoritative architecture
summary, treated as ground truth here), `compiler/selfhost/main.mlx`,
`compiler/selfhost/driver/*.mlx`, `compiler/selfhost/lexer.mlx`,
`compiler/selfhost/parser.mlx`, `compiler/selfhost/ast/*.mlx`,
`compiler/selfhost/sema.mlx`, `compiler/selfhost/sema/**/*.mlx`,
`compiler/selfhost/ir/*.mlx`, `compiler/selfhost/backend/x86_64/**/*.mlx`,
`compiler/selfhost/object/elf64.mlx`, `compiler/selfhost/diagnostic.mlx`

**Source tests:** `tests/140_selfhost_source_runtime.mlx` through
`tests/233_selfhost_comptime_diagnostic_runtime.mlx` (the `*_selfhost_*_runtime.mlx`
family; see [Runtime test fixtures](#runtime-test-fixtures) below)

This page tours the actual architecture of `compiler/selfhost/` — the
canonical Mlx compiler, written entirely in Mlx, that the Zig bootstrap
compiler (`mlx0`) compiles into `mlx1`. It documents an implementation, not
the specification: `compiler/selfhost/` is Mlx's own compiler describing
itself, and where its actual behavior is narrower than what
`spec/02-compiler/` describes normatively (see
[docs/internals/compiler-pipeline.md](compiler-pipeline.md)), this page says
so explicitly rather than asserting spec-perfect conformance. See
[Where the self-hosted implementation is narrower than the spec](#where-the-self-hosted-implementation-is-narrower-than-the-spec)
below for a concrete example found by reading the source.

## The self-hosting story

`mlx0`, the Zig-implemented bootstrap compiler, compiles
`compiler/selfhost/main.mlx` (and everything it transitively imports) into
`mlx1` — a complete Mlx binary that is no longer Zig at all. Because `mlx1`
is a full Mlx compiler, it can compile the very same `compiler/selfhost/`
sources into `mlx2`; `mlx2` can compile them into `mlx3`; and so on. The
self-hosting claim is that this process reaches a fixed point: from `mlx2`
onward, every generation of the compiler should produce a byte-identical
next generation, because nothing about the compiler's own behavior is
changing between runs. The README gives the exact verification recipe:

```sh
zig-out/bin/mlx1 compiler/selfhost/main.mlx -o /tmp/mlx2
/tmp/mlx2 compiler/selfhost/main.mlx -o /tmp/mlx3
/tmp/mlx3 compiler/selfhost/main.mlx -o /tmp/mlx4
cmp /tmp/mlx3 /tmp/mlx4
```

(`compiler/selfhost/README.md`)

Note what is and isn't asserted: `mlx2` need not be identical to `mlx1`
(mlx1 is a Zig-vs-Mlx cross-compilation, so its code generation choices can
differ from what mlx1-compiling-itself produces), but from `mlx2` onward the
output is expected to stabilize — `mlx3` and `mlx4` (both produced by a full
Mlx-compiling-Mlx pass) should be byte-for-byte equal. `cmp` exiting `0` is
the pass/fail signal.

`compiler/selfhost/main.mlx` also runs a tiny internal `selfCheck()` before
doing any real work — a sanity check that the lexer and diagnostic modules
it was just compiled with still behave correctly:

```mlx
fn selfCheck() -> u8 {
    const source = "const answer = 42\n"
    if lexer.count(source) != 5 { return 1 }
    const first = lexer.next(source, 0)
    if first.kind != token.Kind.keyword_const || first.start != 0 || first.length != 5 { return 2 }
    if diagnostic.none().code != diagnostic.Code.none { return 3 }
    return 0
}

pub fn main(arguments: [][*]const u8) -> u8 {
    const check = selfCheck()
    if check != 0 { return check }
    return pipeline.Pipeline.compile(options.Options.parse(arguments))
}
```

(`compiler/selfhost/main.mlx`)

Every generation of the compiler is a normal Linux executable: the
bootstrap one built by `./mlx build mlx1` (zig builds mlx0, mlx0 builds
it), the canonical `mlx-out/bin/compiler/mlx4` by `./mlx` itself, and run
directly: `zig-out/bin/mlx1 tests/01_basic.mlx`.

## Module layout

Per the README, the executable entry point is deliberately small; the
compiler and its runtime foundation stay independent of libc and Zig. The
top-level `.mlx` files (`lexer.mlx`, `parser.mlx`, `types.mlx`,
`symbols.mlx`, `sema.mlx`, `modules.mlx`, `comptime.mlx`, `builtins.mlx`)
are public facades over a same-named subdirectory that holds the real
implementation, split by responsibility:

| Facade | Subdirectory owns |
| --- | --- |
| `token.mlx` | the stable token representation |
| `lexer.mlx` | `lexer/` — full normative token set, longest-match operator algebra, nested comments, literals, newline filtering, growing token storage |
| — | `ast/` — the compact indexed syntax-node store |
| `parser.mlx` | `parser/` — declarations, types, Pratt expressions, statements, control flow, bounded error recovery |
| `types.mlx` | `sema/types/` — canonical type interning, layouts, coercion checks, syntax-type resolution (struct/enum/union/tuple layouts retain field metadata for reflection builtins) |
| `symbols.mlx` | `sema/symbols/` — declaration symbols, nested lexical scopes, duplicate detection, move states |
| `sema.mlx` | `sema/declarations.mlx` (top-level binding/signatures) and `sema/functions.mlx` + `sema/control_flow.mlx` (parameter/local binding, call/return validation, `if`/`while`/`for`/`break`/`continue` analysis) |
| `builtins.mlx` | `sema/builtins/` — the complete normative `@` builtin namespace, arity/result typing |
| `comptime.mlx` | `sema/comptime/` — bounded CTFE for integer/boolean constants, branches, layout predicates |
| `modules.mlx` | `modules/` — import classification/normalization, cycle-safe recursive source-graph loading, per-file scopes, public module namespace binding |
| — | `source.mlx` — source-file loading through an explicit allocator |
| — | `diagnostic.mlx` — stable codes, phases, severity, source spans, causes, messages, terminal rendering |
| — | `driver/` — CLI options, progress/trace reporting, frontend analysis, lowering, backend orchestration, cleanup (`main.mlx` is the thin entry point) |
| — | `ir/inline.mlx`, `ir/optimize.mlx` — the inliner and mandatory LIR canonicalization/optimization passes |
| — | `backend/x86_64/codegen/` — mutable backend state, label/memory/arithmetic/value/call/control-flow instruction emission, faced by `backend/x86_64/codegen.mlx` |
| — | `object/` — the ELF writers (`elf64.mlx`, `elf64_dynamic.mlx`, `elf64_aarch64.mlx`, `symbol_table.mlx`), and for separate compilation the relocatable object model and `ET_REL` reader/writer (`relocatable.mlx`), `ar` archives (`archive.mlx`) and the linker (`link.mlx`) |

(`compiler/selfhost/README.md`)

`ir/inline.mlx` recognizes safe direct-return inline candidates (a body
that is one `return`, possibly inside an `unsafe` block; a type a builtin
is given, as in `@ptrFromInt(*Inst, address)`, costs nothing): explicit
`inline` is honored when eligible, `noinline` vetoes automatic expansion,
and `-O2`/`-O3` progressively widen a cost-limited automatic-inlining
budget, with bounded recursive expansion falling back to an ordinary call
when the bound is hit.

## Driver and orchestration (`driver/`)

`main.mlx` delegates everything to `driver/pipeline.mlx`'s `Pipeline.compile`,
which runs inside one `unsafe` block and drives the whole compilation
through an arena allocator — 8&nbsp;GiB of address space asked for
(`ARENA_REQUEST`), half as much again and again down to 1&nbsp;GiB where
the system does not give it, whose pages are touched only as it fills —
that is freed in one shot at the end. `projects/observatory` takes 252&nbsp;MiB
of it, which was all but the whole of the first 256&nbsp;MiB; ANGLE
translated to one Mlx program (66&nbsp;MiB of source in 341 modules,
`projects/webkit/LATTICE.md`) filled the 1&nbsp;GiB that followed. A request the
arena cannot hold ends the compile with "the compiler's arena is full"
(status 9) instead of a null its caller would unwrap into a trap, or turn
into a symbol never defined (`compilerAlloc` and `compilerRemap` wrap the
arena's functions). The metrics "compiler arena capacity" and "compiler
arena request" name what the arena has and what was asked for;
`tools/ensure_compiler.sh` probes the request. The compile in outline:

```mlx
pub const Pipeline = struct {
    pub fn compile(options: options_module.Options) -> u8 {
        unsafe {
            var reporter = reporter_module.Reporter.init(...)
            ...
            const loader = modules.initLoader(allocator, @ptrCast([*]const u8, "std/src"), 7, null)
            const root = modules.loadRoot(loader, options.inputPointer, options.inputLength)
            if root == modules.NONE || modules.totalErrors(loader) != 0 { ... return 4 }
            ...
            var status = Self.analyze(loader, &type_store, &symbol_store, &reporter)
            if status == 0 && options.hasOutput {
                status = Self.emitExecutable(loader, allocator, &type_store, &symbol_store, options, &reporter)
            }
            ...
            return status
        }
    }
```

(`compiler/selfhost/driver/pipeline.mlx`)

`compile` walks through numbered progress steps that map directly onto the
normative pipeline stages: (1) load and parse module graph, (2) resolve
modules and declarations, (3) analyze declaration types, (4) analyze
function bodies, and — only when an output path was given — (5) lower typed
AST to LIR, (6) optimize LIR, (7) generate x86_64 machine code, (8) resolve
backend symbols, (9) write the ELF64 executable. Each failure path returns a
distinct process exit status (4 through 10) and reports a structured
diagnostic before returning — e.g. a module-graph failure reports
`unexpected_byte`/`Phase.lexer` or `unexpected_token`/`Phase.parser`
depending on `modules.firstSyntaxIsLexer`, and an unsupported LIR-to-machine
lowering reports `unsupported_instruction_lowering`/`Phase.codegen`
(`MLX-E9001` in spec terms).

A symbol the backend cannot resolve is reported by its name.
`tests/support/no_main.mlx` is a module with a function and no `main`:
`tools/ensure_compiler.sh` compiles it and wants a failure that says
`unresolved backend symbol: main`; it is one of the probes by which that
script tells a compiler older than the sources from one that has what they
need.

`driver/options.mlx`'s `Options.parse` hand-rolls argv parsing (no getopt):
`-o <path>`, `--quiet`/`--progress`, `--trace`/`--verbose`, `-O0`..`-O3`, and
`--safety=on`/`--safety=off`, defaulting to `-O2` and `runtimeSafety = true`
— matching the spec's stated default (`spec/02-compiler/pipeline.xml`'s
`RuntimeSafety default="on"`), and `--shared` (an x86_64 shared object, see
[Formats](../reference/formats.md#shared-objects)). Anything unrecognized is
treated as the input path.

`--wide-overflow=trap|report|wrap` says what a checked `+ - *`, its
assignment form, a unary `-` or a signed `/` of an integer of 64 to 128
bits does when it overflows at run time, where runtime safety is on.
`trap` is the default on x86_64 (`options.mlx`, `checksWideOverflow`):
`ir/lower.mlx` marks the operation (`emitArithmeticPolicy`,
`checkNegation`), and the backend emits the operation itself, then `jo`
(signed) or `jc` (unsigned) to a block at the function's end
(`backend/x86_64/codegen`: `arithmetic.mlx`, `state.mlx`
`flushTrapSites`); the block is `ud1` with the reason
(`encoder.mlx` `emitTrapReason`) and its line is the operation's, so
`std.crash`'s report and the kernel's say "integer overflow" with the
function, file and line, as for the narrower integers. Integers of 65
to 128 bits: the lowering works the overflow out of the operands and the
result as a word of 1 or 0 and subtracts it from 0 as a checked 64-bit
subtraction (`ir/lowering/wide.mlx` `overflow`, `lower.mlx`
`emitWideOverflow`); a `u128`'s sum and difference are checked by the
carry out of their top word instead, and the product of two words
widened without a sign is not checked, it always fits. `+% -% *%` never
check, and a many-pointer's index (`p[i]`, `p + i`) is address
arithmetic, not checked in any mode. `ir/proven_checks.mlx` takes out
the checks that cannot fire (known bits of the operands, a value under
its own test, a counter in memory stepped under its test); without
`--quiet` the compiler says how many it made and how many it proved
(`tests/792_wide_overflow_proven_runtime.mlx` has each rule next to a
neighbour that still traps). `report`: the block calls a thunk that
keeps the flags, every register and the floating-point state
(`state.mlx` `emitOverflowThunk`) and calls the program's
`mlxOverflowReport` with the place, then the arithmetic goes on wrapped;
`std.crash` has the programs' (each place once, on stderr),
`projects/brix/kernel/overflow.mlx` the kernel's,
`projects/brix/priv/service.mlx` privd's (the place alone), and a
program without one is refused. `wrap`: no check, the only mode where
the target's code has none (AArch64: the default there, and the other
two are refused; `docs/internals/compiler-spec-mismatches.md`, OPS-6).
An unsigned product with a constant written as a comparison of the other
factor with the largest that fits, before a shift or `lea`, was tried
and cost twice the instructions of the flags' way in the compiler
compiling itself.

`tools/check_overflow_report.sh` holds what a program says of an overflow,
with two fixtures. `tests/support/overflow_report.mlx`, built with `trap`,
does one of three wrong things by its argument: the report has to say
"integer overflow", with the function and the line of the operation, for a
`u64` sum and for an `i32` sum past their types, and must not say it for an
index out of range, which is a failed check of another kind.
`tests/support/overflow_goes_on.mlx`, built with `report`, overflows and goes
on: its results are the wrapped ones (the smallest `i64` divided by -1 among
them), the integers and the float held across an overflowing operation are
unchanged, and each of its six places is said once on the error output, the
one in a loop of a thousand turns too.

`driver/reporter.mlx`'s `Reporter` times every step with
`time.monotonicNanoseconds()`, prints `[name N/total] message` progress
lines to stderr (suppressible with `--quiet`), and separately exposes
`metric`/`metricDuration` (always shown unless quiet) and
`traceValue`/`traceString`/`traceModules` (shown only with `--trace`). The
pipeline calls back into it heavily to report internal counters — module
count, token/AST-node counts, type-intern probe counts, LIR instruction
counts, optimization pass deltas (constants folded, branches simplified,
loads forwarded, locals promoted, dead code eliminated), and backend metrics
(machine-code bytes, backend symbols/fixups, aggregate allocation
sites/bytes) — giving a compile run a fairly detailed self-report even
without `--trace`.

## Lexer (`lexer.mlx`, `lexer/token.mlx`, `lexer/scanner.mlx`)

`lexer/token.mlx` defines `Kind` as a large `u16` enum covering every
keyword, literal kind, and operator (including compound forms like
`shift_left_percent_pipe_equal` for `<<%|=` and `ampersand_shift_left_equal`
for `&<<=`) plus `statement_end`. The public facade `lexer.mlx` re-exports
`scanner.Kind`/`Token`/`Scanner` and offers both a single-token API
(`next(source, start)`) and a whole-buffer API (`scanAll`, growable via
`lexer/buffer.mlx`'s `Buffer`).

Newline-to-`statement_end` filtering — the pipeline's `NewlineFilter` stage
— is implemented directly in the scanner rather than as a separate pass. On
a `\n` byte, `Scanner.nextInto` asks `shouldEmitStatementEnd`, which only
allows a `statement_end` when nesting depth is zero and the previous token
both `canTerminate` a statement and does not `requiresContinuation`
(`lexer/token.mlx`'s two predicate functions, table-driven by `Kind` ranges):

```mlx
fn shouldEmitStatementEnd(scanner: *Self) -> bool {
    if scanner.*.parenthesisDepth > 0 || scanner.*.bracketDepth > 0 || !scanner.*.hasLastKind { return false }
    if token.requiresContinuation(scanner.*.lastKind) { return false }
    return token.canTerminate(scanner.*.lastKind)
}
```

(`compiler/selfhost/lexer/scanner.mlx`)

Comments are skipped in `nextInto` directly: `//` to end of line, and `/*
*/` nested block comments via `skipBlockComment`, which tracks a `depth`
counter so `/* outer /* nested */ end */` correctly closes only at the
outermost `*/`. Parenthesis/bracket depth tracking (used by the
statement-end filter above) is also updated inline in `finishInto` whenever
a `(`/`)`/`[`/`]` token is finished, rather than by the parser.

## Parser (`parser.mlx`, `parser/expression.mlx`)

The parser is a hand-written recursive-descent + Pratt parser writing
directly into the flat `ast/store.mlx` `Store` (see below) rather than
building a boxed tree. `parser/expression.mlx` shows the pattern used
throughout: small `parseX` functions that call `state_module.Parser.add`
to append a `Node` and return its index. For example, `parseList` (used for
call arguments, tuple/array literals, etc.) walks a comma-separated list up
to a closing delimiter, threading a linked list of children through each
node's `next` field and recovering from a stalled parse by calling
`Parser.recoverStatement` — the spec's `STATEMENT_END`/closing-brace
synchronization is implemented as this explicit stall check (`if
parser.*.index == start_index { recordError; advance }`) rather than a
generic exception-based recovery mechanism.

`parseBuiltin` shows how `@name(args)` builtin calls are represented: a
`Tag.builtin_call` node whose `mainToken` is the builtin's identifier token
and whose `extra` field stores the `@` token index (used later, per the
diagnostics spec, as the default primary span for e.g. `@compileError`).

## AST (`ast/node.mlx`, `ast/store.mlx`)

The AST is not a tree of heap-allocated nodes; it is an indexed store. Every
`Node` is a fixed-size record:

```mlx
pub const Node = struct {
    tag: Tag
    mainToken: usize
    endToken: usize
    lhs: usize
    rhs: usize
    next: usize
    extra: usize
}
```

(`compiler/selfhost/ast/node.mlx`)

`lhs`/`rhs`/`extra` are generic slots whose meaning depends on `tag` — the
same three fields mean "condition/then/else" for an `if_statement`,
"callee/first-argument/argument-count" for a `call_expression`, and so on,
decided entirely by convention documented in a comment: "Relationships are
indices into Store; linked child lists use `next`. The semantic phase
interprets lhs/rhs/extra by tag." `Tag` is a flat `u16` enum of ~60
variants covering every declaration, statement, expression, and type form
(`function_declaration`, `match_statement`, `builtin_call`,
`error_union_type`, `nocopy_type`, ...). `NONE` is `usize`'s max value
(`18446744073709551615`), used as a universal null/absent-child sentinel
throughout the whole compiler (AST indices, type IDs, symbol table slots
all reuse this convention).

`ast/store.mlx`'s `Store` is a manually managed growable array of `Node`,
doubling capacity on overflow (`ensureCapacity`) and reading/writing nodes
by raw pointer arithmetic (`pointerAt`) rather than through a slice-indexed
Mlx array — consistent with the compiler being implemented without relying
on a fuller standard library than the bootstrap std provides. `link(store,
left, right)` is how the parser builds the `next` linked lists mentioned
above: it loads node `left`, sets its `next` to `right`, and stores it back.

## Sema (`sema.mlx`, `sema/types/`, `sema/symbols/`, `sema/declarations.mlx`)

`sema.mlx` itself is a two-function facade over the two-pass structure
described in the README and mirrored by the driver's step numbering:

```mlx
pub fn analyzeDeclarations(source: []const u8, tokens: Buffer, nodes: *NodeStore, root_index: usize, types: *TypeStore, symbols: *SymbolStore, scope: *Scope) -> usize {
    return declarations.root(source, tokens, nodes, root_index, types, symbols, scope)
}

pub fn analyzeFunctionBodies(source: []const u8, tokens: Buffer, nodes: *NodeStore, root_index: usize, types: *TypeStore, symbols: *SymbolStore, scope: *Scope) -> usize {
    return functions.root(source, tokens, nodes, root_index, types, symbols, scope) 
}
```

(`compiler/selfhost/sema.mlx`)

`sema/types/type.mlx`'s `Type` record mirrors the AST's indexed-store
design: a fixed-size record (`kind`, `flags`, `bits`, `lhs`/`rhs`/`backing`
IDs, an `extraStart`/`extraLength` range into a separate field-metadata
vector for aggregates, and a `copyability` tag) interned in a `TypeStore`
rather than allocated per-instance. `same(left, right)` is a flat
field-by-field equality check used by the interner to deduplicate
structurally identical types. Small helpers like `isInteger`, `isFloat`,
`isPointer`, `isComptime`, `isCopyable` centralize the kind-classification
logic the rest of sema depends on instead of re-testing `kind` inline
everywhere.

`sema/symbols/symbol.mlx`'s `Symbol` carries a `State` enum
(`declared`/`initializing`/`initialized`/`moved`/`partially_moved`) that is
the concrete representation of the move/ownership tracking described
normatively — `markMoved` transitions `initialized -> moved` and records
the byte span of the move site (`movedAtByte`/`movedAtLength`) specifically
so a later use-after-move diagnostic can point back at "value moved here"
as a related span, matching the JSON diagnostic example in
`spec/02-compiler/diagnostics/json-format.xml`. A bitset of `FLAG_*`
constants (`FLAG_CONSTANT`, `FLAG_FUNCTION`, `FLAG_PUBLIC`, `FLAG_EXPORT`,
`FLAG_EXTERN`, `FLAG_THREADLOCAL`, `FLAG_PARAMETER`, `FLAG_INLINE`,
`FLAG_NOINLINE`) covers declaration modifiers, and `GENERIC_RETURN_*`
constants distinguish how a generic function's return type depends on its
parameters (none / a parameter's own type / a `comptime T: type` parameter
/ a field of one). `ownerTypeId` attaches a method's `Symbol` to the
aggregate type that declares it — the comment notes this is "keeping
ownership on the declaration symbol" rather than pretending methods are
runtime struct fields, i.e. methods are resolved statically through the
symbol table, not stored as function-pointer fields. The symbol store
keeps them in two hash indexes: by owner and name (`methodBuckets`), and
by name alone (`nameBuckets`, `firstNamed`/`nextNamed`) for the lookups
that compare owners by kind and declaration rather than by type id
(`aggregateMethodIndex` in lowering, `aggregateMethodCompatible` in
sema). Both take the lowest matching symbol, as the linear scans over
every symbol they replace did, so the output is the same; compiling the
compositor went from 16 s to 2 s with them.

`sema/declarations.mlx` resolves top-level bindings and function signatures
before any function body is analyzed (so mutually recursive top-level
functions/types can reference each other). It works directly against the
token buffer and AST store, e.g. `tokenPointer` recovers the raw source
bytes behind a token for identifier comparisons, and reports diagnostics
through the same `diagnostic.create`/`diagnostic.render` pair used
everywhere else in the compiler — there is no separate error-collection
object; a sema function renders its own diagnostic immediately and returns
an error count.

Module-level declarations resolve in any order. `root` still walks the
module top to bottom, but a constant or variable of the module that is
needed before the walk reached it (a type declared further down, named in
a field, a signature or another declaration's type) is analyzed then, in
the module's scope (`analyzeAhead`), and `root` skips it later; one that is
being analyzed already is part of a cycle and stays unresolved. Before an
aggregate appends its first field, or a tuple or function type its first
part, the names its member types use are analyzed ahead
(`analyzeTypeAhead`), so a type analyzed in the middle cannot append its
own fields between them (`tests/308_declaration_order_runtime.mlx`). A
struct or union naming a field twice is rejected with `MLX-E3002`
(`tests/313_duplicate_field.mlx`). `&place` is as writable as the place:
`&value.field` of a variable, `&pointer.*.field` through a mutable pointer
and `&array[i]` are `*T`, through a constant `*const T`
(`tests/307_field_address_runtime.mlx`). The slice of an array and a
pointer capture over one ask the same question (`isMutable`), because an
array's type carries no constness: `array[a..b]` is a `[]T` and `for
*item in array` binds a `*T` where the array is a variable, a field or
an element of one or what a mutable pointer points to; a `[]const T` and
a `*const T` where it is a constant, a parameter (taken by value, but the
caller's storage) or no place at all, a call's result or an optional's
payload (`tests/443_constant_slices_runtime.mlx`; the programs this
refuses are in `tests/support/constant_slices_invalid`). `isMutable` types
a place's parts with the function's return type, as the expression
around it is typed, so a `try` among them has its type
(`tests/445_tried_places_runtime.mlx`: without it such a place counted
as not writable), and follows a module's member through any number of
modules (`a.b.table`). The body of a generic function
(an `anytype` or `comptime` parameter) is not analyzed here
(`functions.isGeneric`), so this, like every rule about what may be
written, does not reach into one; the lowering's own `expressionType`
still gives every array's slice the type `[]T`. A slice of a module-level
constant table is a slice of its image, which is in the program's code
(`ir/lower.mlx`, `constantImageFor`;
`tests/523_constant_table_addresses_runtime.mlx`): a generic body that
stores through one faults there, as a store into a string literal's bytes
does, instead of changing the table for every reader.

What these tests read across a module boundary lies beside them.
`tests/modules/442_tables.mlx` holds the tables of numbers and structs that
`tests/442_constant_table_static_runtime.mlx` reads by the module's name (one
of them, `PRIMES`, is sliced by `tests/443_constant_slices_runtime.mlx`), and
a `var` whose initializer names a constant of its own module.
`tests/modules/443_outer.mlx` only passes on `tests/modules/443_inner.mlx`,
whose variable `table` and constant `FIXED` are reached through both
(`outer.inner.table`): a slice of the one is writable, of the other not.
`tests/modules/483_tables.mlx` is a registry as a program would write it, rows
that name the module's functions, its strings and slices of its other table,
for `tests/523_constant_table_addresses_runtime.mlx`.

A constant among a struct's members is a name of the struct's namespace, and
an integer one that is known without the struct's layout is evaluated before
the fields (`evaluateEarlyConstants`), so that a field's type may use it.
`tests/426_aggregate_constant_lengths_runtime.mlx` gives array fields their
lengths by such constants, written `MAX`, `Self.NAME_LENGTH`, `Table.MAX` and,
for one of another module (`tests/support/aggregate_constants.mlx`),
`limits.Limits.COUNT`, and checks the size of the struct that results. It also
declares a local `[MAX]usize` in a function of the struct and fills it: with a
length the lowering did not know, every element lay at one place.

## Comptime evaluation (`sema/comptime/evaluate.mlx`)

Comptime evaluation is a small recursive tree-walking evaluator over a
`Value` type (`sema/comptime/value.mlx`, holding an integer/boolean/type
tag) rather than a bytecode VM. Crucially, it is bounded by an explicit
branch quota threaded through a `State`:

```mlx
pub const State = struct {
    branches: usize
    quota: usize
}
```

with the quota check applied wherever branch-like evaluation happens:

```mlx
if state.*.branches >= state.*.quota { return value_module.quotaExceeded() }
state.*.branches += 1
```

(`compiler/selfhost/sema/comptime/evaluate.mlx`)

This is the concrete mechanism behind `MLX-E5002 ComptimeBranchQuotaExceeded`
— reaching the quota produces a distinct `Reason.quota_exceeded` result,
kept separate from `Reason.unsupported` (a construct the evaluator simply
doesn't know how to fold) so the caller can report the right diagnostic
code for each. `tests/233_selfhost_comptime_diagnostic_runtime.mlx` exercises
exactly this distinction end to end: evaluating `1 + 2 + 3` against a quota
of `1` yields `quota_exceeded`, while evaluating a string literal (which the
evaluator has no integer/boolean folding rule for) against a quota of
`1000000` yields `unsupported` — proving the two failure reasons are
genuinely different code paths, not the same error under two names.

The evaluator also implements the reflection builtins listed in
[docs/guide/08-comptime-and-generics.md](../guide/08-comptime-and-generics.md)
directly against the live `TypeStore` — `evaluateBuiltin` matches on
`builtins.Kind` and calls straight into `types_module.sizeOf`/`alignOf`/
`bitSizeOf`/`fieldAt` etc. to produce the constant. `@languageVersion` is
hard-coded to return the integer `10000` here (a concrete Stage-1 answer to
a builtin the language spec leaves the result format for — see
`SPEC_CONFLICTS.md`'s "Language-version value" entry — though Stage 0's
`MLX-E5005` rejection described in the guide is what a *bootstrap-conforming*
answer looks like; this self-hosted evaluator instead commits to a specific
value).

## LIR (`ir/lir.mlx`, `ir/lower.mlx`, `ir/optimize.mlx`)

`ir/lir.mlx`'s `Opcode` enum is the self-hosted compiler's concrete
instruction set. It maps onto the normative instruction list in
`spec/02-compiler/lir.xml` but is not a 1:1 transcription — it adds
backend-shaped instructions the spec doesn't name directly (`func_sym`,
`label`, `icmp_br` as a fused compare-and-branch, `direct_call` vs `call`,
`syscall`, `byte_mask_64`, `dead` as an explicit tombstone opcode for
eliminated instructions, `aggregate_copy`, `mem_copy` for struct and array
value copies (one instruction per copy, whatever the size; `lower.mlx`'s
`copyAggregate` puts a `const` local's copy in the frame and a `var`'s in
the arena, and a `return` of a struct, union or array copies the value
into storage its caller provides, `lowerSlotReturn`, see
`docs/reference/abi.md`), and separate `udiv`/`urem` next
to signed `div`/`rem`) and folds some of the spec's saturating/wrapping
arithmetic variants down to flag bits on a smaller opcode set rather than
one opcode per variant. Every `Inst` is a fixed-size record — `opcode`,
`flags`, `typeId`, and three generic operand slots `arg0`/`arg1`/`arg2` —
stored in a flat growable vector exactly like AST nodes and types are, with
`NONE` again used as the absent-operand sentinel.

The condition of an `if` or a `while` lowers to jumps (`lowerBranch`):
`&&` and `||` branch on their left side and reach the right one only when
it decides, and `!` swaps the targets, instead of each operator storing a
0 or 1 into a slot that is then loaded and tested (`lowerLogical`, still
used where the result is a value). A chain `x == A || x == B || ...` of
at least three comparisons of one local, field or dereferenced value of
unsigned or enum type with constants below 128 becomes one test of the
value's bit in a mask of the constants (`lowerMembership`, counted by the
metric "equality chains tested as one bit mask"), as a condition and as a
value; the compiler's own LIR shrank by 5 % and its run by 17 % with both
(`tests/330_conditions_runtime.mlx`).

`ir/lower.mlx` is the AST/sema-to-LIR translator. Its `LirBuilder` carries
substantial per-function lowering state, including a `Binding` record per
local (source name, one-to-three backing addresses for multi-part values,
its type, and a `dropFlagAddress` for conditional-drop tracking), a
`Cleanup` stack distinguishing `explicit` (`defer`), `on_error`
(`errdefer`) and `auto_drop` cleanups, and `LoopTarget` records that pair a loop's break/
continue blocks with its optional label — this is the concrete lowering
machinery behind the spec's "Defer/errdefer do not survive into final LIR;
Sema/lowering expands cleanup control flow before backend lowering"
(`spec/02-compiler/lir.xml`). Generic function instantiation is memoized
through a `GenericInstance` table keyed by a `GenericArgument` list,
matching the monomorphization dedup rule in `spec/02-compiler/sema.xml`;
while an instance's signature is resolved the comptime parameters are
bound as comptime bindings, so `[*]T`, `?T` and `Box(T)` resolve in it
(`resolveTypeNode` builds compound types over bindings itself).

### Compile-time values and types where the code is generated

The lowering works types and compile-time values out again for every
function: sema's scopes of a function are gone when it runs, and a generic
function's body is not read by sema at all. `resolveTypeNode` is its type
resolver and `lowerComptimeValue` its evaluator, and both resolve names as
`referencedSymbolIndex` does for values, in this order:

1. a name bound in the function (the `Binding` records: parameters,
   locals, comptime parameters, captures) is that binding and nothing
   else. What it is known to be: a comptime parameter's argument, a type a
   local stands for, a `const` bool decided at its declaration
   (`comptimeTag`), and a `const` local of an integer type whose
   initializer is known at compile time (`constantKnown`,
   `constantInteger`, set by `lowerLocalBinding` as sema's `bindLocal`
   sets the local's symbol). A `var`, a parameter and a constant whose
   initializer runs are not known. A local bound to a module (`const room
   = @import(...)`) gives that module's members, a local that stands for a
   type its constants and enum members;
2. a member of the aggregate whose method is lowered, or of one it is
   declared in (`ownerMemberIndex`), and `Self.NAME`;
3. the module's declaration, through sema's evaluator and `resolveType`
   in the module's scope.

The module's scope is asked only about an expression that names nothing
bound in the function (`namesLocalBinding`). Before, a local without a
compile-time tag fell through to it: `const ROOM: usize = 273` in a body
was not found there, so `[ROOM]usize` came back as no type, the binding
declared with it was one word, a store to an element and `.length`
generated nothing, and what was written through `&block` went over the
frame; and a local that hid a module's constant, import or type was read
as that declaration (a condition on it decided with the module's value, a
field read through it taken from the module). The operators are sema's
(`comptime.unary`, `comptime.binary`), so both phases compute the same
value; the lowering evaluates the operands itself, which is why a comptime
parameter is now known under every operator (`[N / 2]u8`, `if comptime
quick >= QUICK_HARD_LIGHT`, of which every instance used to carry every
branch).

Two fixtures hold what a name bound in a function stands for.
`tests/427_local_shadows_member_runtime.mlx`: a local of a method hides a
method of the struct and a function of the module that have its name, so
`const child = self.child()` and then `child.twice()` calls the method of what
the local holds; taken for the method `child`, it ended as an unresolved
symbol. `tests/432_local_module_alias_runtime.mlx`: a module bound to a local
(`const io = std.io`, `const x = @import("...")`) or imported in the middle
of an expression gives its functions, values and types as a module-level alias
does. The module it imports in a body is `tests/support/body_import.mlx`. A
call through such a name once had no callee, and a value read through it was
garbage.

What has to be known uses all of that: an array's length, a builtin's
type argument, a comptime parameter's argument, a generic type's
argument, a condition marked `comptime`. A condition that is known
decides what is generated, marked or not, whatever makes it known (spec
`comptime.xml`, Pruning): an `if` generates the branch it takes
(`const bits = @bitSizeOf(T)` and `if bits >= 64 { return ... }` leave
nothing after it for a 64-bit T), a `match` the arm its subject selects
(`knownMatchArm`: integers, ranges, an enum's or error set's members,
bools; a pattern not known keeps the run-time test), `&&` and `||` whose
left side decides do not reach their right side (`decidesLogical`, and
the evaluators of both phases stop there too), and a `while` whose
condition is false or a `for` over a range known to be empty has no body.
What is not generated is not checked either, so the checks of generated
code below never reach a branch, an arm or a body the condition removes.
(Until the third round of checks an unmarked `if` over a plain local
stayed a run-time test, and matches and loops were not decided at all: a
cast known out of range, a field the type lacks or a @compileError there
refused valid programs.) The one place that only *may* use what is known
leaves what is known through a plain local alone (`LirBuilder.
plainLocalReads` is compared around the question): the argument of a
run-time parameter of a generic function (its value is no part of what
tells two instances apart).

Nothing that could not be worked out goes on as a default. An array
length that is not an integer known at compile time, a local's written
type that does not resolve and a layout builtin whose argument is no type
are recorded with `recordFailure` (`Failure`), and the driver says the
first at its place with the code that belongs to it (`MLX-E5001`,
`MLX-E4001`, `MLX-E5005`; `MLX-E9001` stays what a construct without a
lowering is). Sema refuses the same in the functions it reads
(`sema/array_lengths.mlx`, `sema/control_flow.mlx` `bindLocal`), so the
lowering's failures are met in generic functions' bodies.
`tests/529_array_length_local_constant_runtime.mlx` and
`tests/support/array_lengths_invalid` (`tests/run_array_lengths.sh`) hold
both sides.

`tests/530_comptime_values_runtime.mlx` holds the values and scopes around
those lengths, each with the value it has at run time:

- an integer keeps its type while it is evaluated (`~N` of a `u8` 1 is 254,
  2^64 - 1 is greater than 5);
- a `defer`'s body names what was in scope where it was written, and a
  generic function's signature its own module's constants, not the caller's
  locals;
- a struct declared in a generic function's body belongs to its instance, and
  a generic method called on a value takes its comptime parameters after
  `self`;
- a type comparison, `@hasField`, `@fieldType`, a character, `@intFromEnum`
  and `@intCast` are known where a condition or a length needs them, and a
  comptime recursion ends where its base case returns.

It also reads a global of another module, `total = N + 10` in
`tests/support/comptime_values_counter.mlx`, beside a local `N` and in a method
of a struct with an `N` of its own: the global is made of its module's `N`. The
same module gives `tests/531_comptime_values_exact_runtime.mlx` a type named by
a path, whose `@sizeOf` is a length.

The values themselves are exact and typed (`sema/comptime/evaluate.mlx`):
a `comptime.Value` integer carries its integer type in `typeId` (0 for a
comptime_int, `value.WIDE` for a comptime_int of 2^63 or more, which
`integer` holds as its bits, as a symbol does with
`FLAG_COMPTIME_WIDE`), so `~N`, the shifts and `+% -% *%` work at the
type's width and the comparisons by value. The arithmetic is done on a
sign and a 64-bit magnitude; a result outside its type's range, a
division by zero, a shift count out of range and a left shift that loses
bits are no value but a reason (`value.Reason`), which sema says
(`sema/comptime_faults.mlx`) and the lowering records as
`Failure.comptime_fault` where a value has to be known. A `const` local of
the lowering whose value is such a fault keeps it (`Binding.constantTag`
`CONSTANT_FAULT`): it is said where the constant has to be known, and
elsewhere its initializer is generated as written. A `const` bool whose
initializer is known (`const has = @hasField(T, "x")`, `const all = ~N ==
254`) is a plain local's value (`constantKnown`) unless it is made of
literals, the type predicates and comptime parameters alone, which sema
knows too and the lowering holds as a comptime parameter's
(`comptimeTag`); an error set's value held by a `const` is kept as an
enum's is.

Where each name is looked up: a `defer`'s body is lowered with the
bindings in scope where it was written (`Cleanup.bindingCount`;
`emitDefersTo` lowers it over a copy of those), a generic function's
signature with the caller's bindings out of sight (`bindingFloor`, as an
inline expansion has it), a global's initializer with no bindings, no
instance scope and no owner. A struct, union or enum declared in a generic
function's body is resolved by sema's resolver in a scope made of the
function's bindings (`resolveBodyAggregate`), with an instance salt, so
each instance has its own aggregate. A method called on a value gives
its receiver for `self` (`ensureGenericInstance` pairs the call's
arguments after it), and a comptime parameter's argument that is not
known is `Failure.comptime_argument_unknown` at the argument, and one
its parameter's type does not hold is `Failure.comptime_fault` there
(`ensureGenericInstance` coerces it to the resolved parameter type; sema's
`instantiateType` does the same for a generic type's parameter). Its kind
and integer type are checked too, as sema checks a call it reads
(`comptime.argumentFits`, `Reason.argument_type`, MLX-E4001 "expected
`u8`, found `u16`"): for a generic type's parameter of a primitive type
before an instance is looked up (`instanceArgumentsFit`, from
`InstanceArgument.valueType`, the evaluator's type of the value, which is
no part of the instance's identity; `Buf(Kind.large)` for `comptime N:
usize` was an array of 40, a u16 constant for a u8 parameter and an
integer for a bool one were taken), and for a generic function's
parameter where the caller is a body sema did not read
(`GenericArgument.comptimeType`; a generic body forwarding its u16
comptime parameter to a u8 one). What
follows the branch an `if` decided at compile time took, when that branch
ends in a `return`, `break` or `continue`, is not generated
(`lastIsTerminator`), so a comptime recursion ends at its base case; what
follows a written `return` is generated (and so checked, in a generic
body) as before. Instances nest at most `GENERIC_DEPTH_LIMIT` (1000)
deep. A lowering failure that names a binding with no compile-time value
gives the driver that name and what it is (`Binding.declarationKind`,
`firstHelp`) for the help line sema would give.

The second round of checks made the values' kinds exact as well. An
enum's or error set's member is a `Kind.integer` value whose `typeId` is
the enum (`typeMember`), its bits in the way of the backing type
(`holderTypeOf`); `isInteger` is false for it, as for a constant of an
optional or float type (`symbolValue` keeps the declared type through
`valueTypeOf`), so it is no length and no operand of arithmetic
(`Reason.not_integer`), equal or not to one of its type, and
`@intFromEnum` (`numberOf`) gives its number typed by the backing type.
Two integer types neither of which coerces to the other are
`Reason.mixed`. A type wider than 64 bits is held in the window of
-2^63 to 2^64 - 1; outside it a result is `Reason.wide`, which is no
error (`isError` is false): the value is computed at run time
(`lowerSymbolValue` widens a wide module constant's value to its type,
`lowerConstantInitializer` lowers integer literals too), and where it must
be known it is said as such (`comptime_faults.reportWide`,
`BINDING_WIDE`). Literals of 2^64 or more are refused before analysis
(`literal_fit.reportWide`, every module's tokens), so nothing past that
reads a wrapped one; `lowerIntLiteral` gives one of 2^63 or more the u64
type so that an i128 holds it zero-extended. `castInteger` makes an
`@intCast` out of range `Reason.cast_range` (MLX-E4002), which the
lowering refuses wherever the cast is generated. The saturating,
count-wrapping and shift-combine operators are worked out (`arithmetic`,
`shift`, `combination`). A module's `var` of a type wider than 64 bits
takes all its words from a value known at compile time, the ones above
the first the sign's (`var a: i128 = -1` held 2^64 - 1, with every
compiler before), and one outside the window, made of literals and
constants alone (`var g: u128 = ALL` with ALL `~ZERO`), is computed when
the program starts, at its width (`isConstantExpression`, a start-up
initializer of `__mlx_init_globals` stored word by word; it was MLX-E9001,
and before the fix a wrong value). A global's initializer whose value is
wrong is said as that (an @intCast out of range is MLX-E4002 there too, not
MLX-E9001).

A body sema did not read (`isUncheckedBody`: a generic function's
instance, a generic type instance's method) is checked where the lowering
meets what sema would have refused: a `@compileError` the code is
generated for (`Failure.compile_error`, its text in `firstDetail`), a
cast, an aggregate or array literal whose type does not resolve and a
value name nothing declares (`Failure.name_unknown` for the name,
`nameDeclared`), a field the struct or union does not have, read or
written (`Failure.field_unknown`). Since the third round also a field of a
value of a type with no fields (an integer, a bool, a float, an enum's
value, an optional) and a slice's or an array's field other than its
`length` (`recordMissingField`; `v.x` of a u8 read a register's leftover,
`v.size` of a slice its length), a member the type a name stands for does
not declare (`Failure.member_unknown`, `typeNamedByBase`,
`typeDeclaresMember`: `T.NOPE`, `T.c` of an enum without c), a module's
member nothing declares (`generic.missing(3)` was an unresolved backend
symbol of no place) and an assignment's target nothing declares (the
store was dropped). Reflection builtins say why they have
no value in every body (`recordReflectionFault`): a field name the type
does not have, an index past its fields, a selector not known, a type
with no fields (`reflection_field`, `reflection_index`,
`reflection_name_unknown`, `builtin_operand`); `@offsetOf` and `@field`
take a constant's name as `@hasField` does. Sema resolves `@fieldType`
and `@Vector` written as a local's type, `@Vector`'s lane count is any
known integer, the evaluator gives the types of builtins and paths
(`typeFromNode`), `.length` of an array or a constant string, and
`aheadNames` analyzes a module's constant a length names before its turn.
A defer's block is a child scope in sema (`control_flow.mlx`), as it is in
the lowering. `@setEvalBranchQuota(N)` needs a known N and raises the
evaluator's quota for the rest of the function (`raiseQuota`).

Open points of this part (found while checking it; each is a change of
its own):

- The methods of a struct declared in a function are not generated:
  calling one at `-O0` and `-O1` ends as `unresolved backend symbol:
  .m0.t7.size` (`MLX-E3004`); at `-O2` and `-O3` a call that is inlined
  works, and there its body reads the module's names, not the enclosing
  function's (a `[ROOM]u8` of the module's ROOM). Sema does not check such
  a method's body either (`const x: bool = 3` in one is not reported).
  The same with both compilers before and after the array-length fix.
- A frame larger than the stack can hold compiles: `var a: [1 << 40]u8`
  in a function (a module's constant or a local one) ends with SIGILL and
  no crash report when the function is entered. A compile-time limit on a
  frame, or a stack probe that reports, is needed.
- `inline for` is lowered and checked like a run-time `for`: its capture
  is no compile-time value, so `inline for i in 0..3 { var a: [i + 1]u8
  ... }` and `if comptime i == 1` in one are refused (`MLX-E5001`), while
  spec `comptime.xml`, InlineFor, has each iteration instantiated on its
  own.
- In a plain function sema reads every arm of a `match` and the body of
  a `while` whatever their subject or condition: a `@compileError` arm of
  a match over a constant is "return value does not match function type"
  (MLX-E4001: a noreturn arm does not fit the match's type), and one in
  the body of `while K > 5` with K 3 is MLX-E5003, while the lowering
  decides both and a generic body accepts them (spec `comptime.xml`,
  ComptimeCondition). Both compilers, before and after the fix. (An `if`
  is settled: sema reads both branches of one whose condition it knows,
  and a @compileError in the branch not selected is not reached,
  `unselected_depth`.)
- A comptime_int is held from -2^63 to 2^64 - 1: one outside (`(1 << K)
  >> 66` with K 64, valid with arbitrary precision) is refused with
  `MLX-E4001` "this integer is outside what the compiler holds at compile
  time" instead of being worked out, and an integer literal of 2^64 or
  more is refused wherever it is written (`var big: u128 =
  18446744073709551629` too). A value of a type wider than 64 bits is
  worked out inside that window only; outside it is computed at run time
  and refused where it must be known (`~A >> 64` of a u128 as a length).
  Exact arithmetic on two words would lift both limits.
- An untyped constant coerced to a narrower integer type is not checked
  against it: `const K = 300; var x: u8 = K` holds 44, as does `return K`
  from a `-> u8` function (sema's `literal_fit` checks only an integer
  written out; the comptime parameter's argument is checked since the
  second round). Both compilers, before and after the fix.
- An enum's explicit tag values are not checked against the tag type or
  each other: `enum(u8) { a = 300, b }` makes b 301 (45 in a u8), and
  `enum(u8) { a = 5, b = 5 }` is accepted, though spec `aggregates.xml`
  Enum forbids duplicate values. A function's constant reaches such tags
  since the fix. Refusing them may refuse enums the tree has; it is a
  change of its own.
- `@bitCast` between types of different sizes (`@bitCast([4]u8, w)` of a
  u64) is accepted.
- A generic type that instantiates itself with a growing argument
  (`next: ?*List(N + 1)` in List's body) runs the compiler out of stack
  (a crash report, exit 139): `GENERIC_DEPTH_LIMIT` covers generic
  functions only. A limit for type instances needs each level's stack use
  to come down first: a limit of 60 still crashed, one of 20 worked but
  repeats four errors per level as it unwinds.
- A shift count known at compile time at a run-time site (`x << 8` of a
  u8 x, a module's or a function's constant count) compiles and traps at
  run time (spec operators.xml: a constant invalid count is MLX-E4012),
  and a run-time left shift that loses bits does not trap. The evaluator
  refuses both where it works a value out.
- The grammar's `[*]align(A) T` and `[*:S]align(A) T` do not parse
  (`MLX-E2001`), and a many-item pointer's node holds one of sentinel and
  alignment only.
- `<<%` is checked for lost bits at compile time (spec operators.xml:
  `%` is a count policy, the result policy of a left shift is checked or
  `|`), while at run time `0x81 <<% 1` of a u8 is 2 and does not trap,
  as `<<` does not (the point above).
- A string literal (or another slice) given for a comptime parameter
  (`fn get(comptime name: []const u8, ...)`, `get("x", p)`) is not carried
  into an instance: its bytes would have to be part of what tells two
  instances apart and be bound as a constant string in the body. It is
  refused with MLX-E9001 "a string or another slice as a comptime
  parameter's argument is not supported by this compiler"
  (`Failure.comptime_slice_argument`); it was MLX-E5001 "not known at
  compile time", and before the fix an unresolved backend symbol or, for
  `@hasField(T, name)`, the value of whichever call was instantiated first
  (probes `gen/g14_comptime_string_param.mlx`, `gen/g06_hasfield_enum.mlx`
  of the third round).
- (Found by the third round, not caused by the fix.) `fmt.print` of an
  enum's value (`try fmt.print(io.stdout(), "v={}\n", .{ Kind.b })`)
  is refused in std with "std/bootstrap/fmt/write.mlx:269:16: error:
  MLX-E5005: this builtin takes a type, and its argument is none that
  could be resolved": the `anytype` parameter given an element of the
  argument tuple that is an enum's value has no type in the instance
  (`@typeOf(value)` resolves to none). The compiler before the fix did
  not finish within 60 s. `size(@tagOf(k))` with `fn size(v: anytype)`
  is "condition type could not be resolved" with both compilers (probes
  `std/f01_fmt_types.mlx`, `refl/r01_tagof_enum_anytype.mlx`). u1, i128,
  u128, bool, an empty struct and u8 print right with both.
- (Found by the third round, not caused by the fix.) Four of nebula's
  tests fail the same way built by either compiler, run as
  projects/nebula/test.sh runs them (each in an empty directory, timeout
  300): 56_filedialog exits 139, 57_chrome 51, 63_tools_transform 235
  (after printing "DEBUG marks after enter 60 / DEBUG marks far 0") and
  67_docker_color 237. Exit and output are the same with both builds, so
  the cause is in nebula or in what the tests find in their environment.
- (Found by the third round, not caused by the fix.)
  `tests/73_prefix_operators_runtime.mlx` has no expect line and traps
  (SIGILL, exit 132) built by either compiler: `return 0 - changed`, with
  changed = ~5 = 250 as a u8, overflows, which the overflow check traps.
  The test itself is wrong (or wants `0 -% changed`).
- (Found by the third round, not caused by the fix.) `mlx-codemap callers
  std/src/wayland/transport/backend.brixos.mlx:handlePointer` lists no
  caller, though std/src/dbus.mlx:782, std/src/ipc.mlx:1327,
  std/src/wayland/client.mlx:942 and std/src/wayland/server.mlx:1053 call
  `transport.handlePointer(...)`: an import chosen per target is probably
  not resolved by the graph.
- (The code map's, tools/codemap, met while listing the places a
  function's constant is a length.) `mlx-codemap refs NAME` lists no use
  of a name written as an array literal's length (`[COUNT]u8{ 1, 2, 3 }`)
  and none inside a method of a struct a generic function returns: `def`
  there says "nothing named". A list of places made from the graph misses
  them; a text pass found them.

Generic *types* (`fn Box(comptime T: type) -> type { return struct {...}
}`, [docs/guide/08-comptime-and-generics.md](../guide/08-comptime-and-generics.md))
are sema's: `declarations.instantiateType` makes one `types.Instance` per
function and argument list, evaluates the body once in a scope of its own
(the parameters, then the body's constants; `types.instanceSalt` tells
the aggregates an instance declares from another's, in their identity),
and records the aggregates it declared (`types.InstanceAggregate`);
`functions.analyzeInstanceBodies` types their methods after every
module's bodies, and `lower.lowerInstanceMethods` generates them in the
instance's scope (`scopeOverride`), with the instance's salt, named
`Box(u32).get` in the symbol table (`lir.setSymbolOwner`). A generic type
named in a generic function's body is instantiated by the lowering
(`instantiateTypeCall`) with the same table. The module registry sema
reads another module's source, nodes and scope from is
`symbols.ModuleContext`, filled by `modules.prepare`.

`ir/optimize.mlx`'s `optimize.run` is the mandatory-canonicalization pass
the README describes ("mandatory LIR canonicalization, constant and branch
folding, local load forwarding, stack-slot promotion and dead-code
elimination"). It runs a fixed sequence — function-level dead-code
elimination (`function_dce.mlx`), constant folding, local-load forwarding,
single-store promotion (`single_store.mlx`: a local one store writes and
nothing else touches is read as the stored value wherever that store
dominates the load, after `dominance.mlx` builds the blocks and their
dominator tree, so a `const` binding in a loop body read in later blocks
of the pass needs no frame slot), copy propagation, region loads
(`region_loads.mlx`: a client's places of the frame, `frame_local`, whose
address nothing but loads, stores, copies and calls' by-value arguments
reaches, have each load replaced by what the last write of its bytes
left there: the stored value, bitcast when its type is not the load's,
a constant composed byte by byte, zero, followed through `mem_copy`
from place to place; a write counts when it reaches the load on every
path and no other write can come between, `dominance.mlx` and the
blocks' reachability decide; places then read by nothing lose their
writes; copy propagation and constant folding run again after it), a second
constant-folding pass (to catch constants
exposed by the first), post-terminator dead-code elimination
(`control_flow_dce.mlx`), comparison-branch fusion, stack-slot promotion,
and generic dead-instruction elimination — and returns a `Result` record
whose fields are exactly the counters the driver reports as metrics
(`constantsFolded`, `branchesSimplified`, `comparisonBranchesFused`,
`loadsForwarded`, `singleStoreLoads`, `copiesPropagated`, `localsPromoted`,
`storesEliminated`, `functionsEliminated`, ...). `optimize.run` is called
unconditionally from the pipeline regardless of `-O` level — the
optimization-level distinction in this compiler lives in the inliner
(`ir/inline.mlx`), not in whether canonicalization runs at all, matching
the README's note that "the current bootstrap distinction is intentionally
narrow."

Three steps are a client's choice and off for mlx4, whose output they do
not change; mlx-cc turns the first two on (`compiler/cc/irgen.mlx`,
`compiler/cc/README.md` has their switches and tests):

- `optimize.coldLast`: `block_order.sinkCold` runs right after
  `mergeFallthroughBlocks` and moves each block that ends in `unreachable`
  (a crash, a call of a function that does not return) behind the
  function's other blocks. It renumbers the function's instructions,
  operands, extra words and source places (`block_order.renumbered`
  mirrors `operands.visit`: a new opcode that reads values belongs in
  both).
- `State.compareLoads` (the x86-64 emitter): a load whose only reader is
  the conditional branch right after it is not loaded but compared in
  memory at its width (`memory.deferCompare`, `encoder.emitCmpAddressImm`
  and `emitCmpAddressReg`).
- `save_points.mark` with `State.saveMarks`: callee-saved registers are
  saved at the labels where the blocks first use them instead of on
  entry, and restored only at the returns behind those (off in mlx-cc too by
  default).

`tests/179_selfhost_lir_optimizer_runtime.mlx` demonstrates the whole
canonicalization pipeline on a hand-built six-instruction LIR sequence: an
`or` of two constants folds to a single `const_i 255`, a condition-true
`condbr` simplifies to an unconditional `br`, and the now-unreachable/unused
instructions are marked `dead` and excluded from the `instructionsAfter`
count.

Two more fixtures build their LIR by hand and look at the instructions the
passes leave:

- `tests/414_selfhost_block_merge_runtime.mlx`: a block entered only by
  falling through from the branch right before its label is joined to the
  block before it (`control_flow_dce.mergeFallthroughBlocks`), so that a value
  computed before the label is read in the same block after it. A block
  branched to from elsewhere as well keeps its label, and one that does
  nothing but branch on is passed over: the branch to it goes to where it
  went.
- `tests/415_selfhost_load_forwarding_runtime.mlx`: a second load of an
  address in a block is a copy of the first, and a load of what a store just
  wrote is the stored value (`forwardLoads`). After a store through another
  pointer the load has to stay, as the two may be the same address.

The others are programs the optimizer got wrong or took far too long over:

- `tests/559_loads_by_class_runtime.mlx` reads the same bytes as a float and
  as an integer, through the members of an extern union. Width and signedness
  agree, so forwarding made one value of the two, and a call passed both
  arguments from the first one's register. The loads are one value only where
  both are floats or neither is (`sameClass`).
- `tests/545_loop_flag_store_runtime.mlx` has loops that run on a flag set to
  a constant right before them. `threadStoredBranches` sends the way in
  straight past the test, and the store before the loop has to stay all the
  same: the loop's end comes back to the test, which reads it. With the store
  dropped, the test read what the stack held and the loop could end after one
  round. The program leaves ones on the stack first so that this shows, and
  `tools/check_bootstrap.sh` runs it with the compiler the previous one
  builds and with `mlx1`.
- `tests/546_unused_imports_compile_runtime.mlx` is about the time to compile.
  It imports std's file chooser for the size of one type, so nearly all that
  is lowered is dropped again. A pass that looks for the next live instruction
  from every instruction walks the dropped stretch each time;
  `fuseComparisonBranches` and `markRetentionHints` did, and this small
  program compiled for minutes. The first now passes over dropped
  instructions from a comparison only, the second walks from the end.

**Fixed: a module-level `const` of a slice, array or struct type.** Such a
constant once lowered as a forward reference to a function nothing defined
and failed with "unresolved backend symbol" and no location, which the
Android experiment's port (`experiments/android-aarch64-bluescreen/mlx/`)
worked around by turning every such constant into a function and by
avoiding arrays of slices. Module-level constants of these types lower to
their data now: `tests/333_module_slices_runtime.mlx` reads a string, an
array of strings and an array of structs holding strings from functions,
copies and indexes them, on x86_64 and aarch64.

**Fixed: `undefined` initializing a memory-typed field inside an aggregate
literal dereferenced address 0 and crashed.** `lowerNode`'s
`undefined_literal` case (line ~1192) lowers `undefined` to a single scalar
`lir.constI(lir.NONE, 0)` for every type uniformly — a reasonable
placeholder for a scalar field, but wrong for a `struct`/`union`/`array`
-typed one. `lowerAggregateLiteral`'s per-field loop always lowered the
initializer and called `storeAggregateValue`, which for a memory type
(`aggregate_copy.isMemoryType`) calls `aggregate_copy.emit(ir, typeStore,
address, value, type_id)` — and `aggregate_copy.emit` treats its `value`
argument as a *source address* to `load` from at each word offset
(`copyWidth`/`addressAt` in `ir/lowering/aggregate_copy.mlx`), not as an
already-materialized value. So `Type.{ .arrayField = undefined, ... }`
computed a GEP off address `0` and unconditionally dereferenced it — a
near-null-pointer read — crashing with `SIGSEGV` on every such literal,
independent of the struct's total size (this is a different, more precise
root cause than an earlier size-threshold guess made while porting the
Android experiment — see `experiments/android-aarch64-bluescreen/mlx/`'s
`StringPool`, whose out-parameter-constructor workaround predates this fix
and is left in place as a harmless, still-valid pattern rather than
unwound). Confirmed independent of return-by-value: a bare local `const b:
T = T.{ .words = undefined, .count = 7 }` crashed identically to returning
the same literal from a function, and a *scalar* field given `undefined` in
the same literal was unaffected either way. Notably, a whole-variable `var
x: T = undefined` was already correct — `lowerBindingInitializer` (line
~3542) special-cases exactly this situation by `alloca`-ing fresh,
intentionally-uninitialized storage instead of attempting a copy — so the
bug was specifically in the per-field path inside an aggregate literal,
which had no equivalent special case. Fixed by adding one: in
`lowerAggregateLiteral`, a field is now skipped entirely (no address
computed, no store emitted, matching `lowerBindingInitializer`'s "leave the
allocated memory as-is" semantics) exactly when its initializer AST node is
`ast.Tag.undefined_literal` *and* its type is a memory type; every other
field — including a scalar field set to `undefined`, and any field given a
real value — is unaffected and still lowers exactly as before.
`tests/236_undefined_memory_field_aggregate_literal_runtime.mlx` is the
regression test: it crashes the pre-fix compiler and exits `0` afterward,
covering both an array field and a nested-struct field, both as a local and
as a function return value, with a sibling field that gets a real value in
the same literal to prove the fix doesn't over-skip.

A `for` capture of a struct, union or array element is a copy in the
frame (the address a `const` local of that type would hold), and one of
a slice or another value of several words is stored a word per component
(`tests/304_for_aggregate_capture_runtime.mlx`). A bare `return` in a
`!void` function returns zero, as falling off its end does
(`tests/305_bare_return_error_union_runtime.mlx`). `@bitCast` and
`@intCast` to an integer of the other signedness and no greater width
extend the register again as the new type does (a mask for unsigned, a
shift pair for signed), so a later widening follows the new type
(`tests/306_cast_signedness_runtime.mlx`). A module-level constant the
comptime evaluator holds no value for (a float, a struct, array or tuple
literal, slices in it) lowers to its initializer where it is used, in its
own module and with bindings of its own, so a local of the using function
does not stand in for a name of the constant's module
(`lowerConstantInitializer`, `tests/310_module_constants_runtime.mlx`
reading `tests/modules/310_constants.mlx`).
`pair.1` has the tuple part's type, so a local made from it takes all its
words (`tests/311_wide_tuple_runtime.mlx`). In a type position `[N]T` never
starts a literal, so `[2][3]u16{ [3]u16{ ... }, ... }` is one literal of
arrays (`tests/309_nested_array_literal_runtime.mlx`).

**Constants made of constants.** The initializer `lowerConstantInitializer`
lowers names things of the constant's own surroundings, and its value has the
constant's declared type. Three fixtures hold that:

- `tests/430_constant_alias_runtime.mlx`: a constant that is only another
  constant's name, in its module or in `tests/support/constant_alias.mlx`, has
  that constant's value, with a written type or without. It lowered to nothing
  (an unresolved backend symbol) or, untyped across modules, to an empty
  slice.
- `tests/551_namespace_constant_siblings_runtime.mlx`: a constant of a struct
  names the struct's other constants, as `UNIT` and `SHIFTED` of `Point` in
  `tests/support/namespace_constant_shapes.mlx` do, wherever it is used. The
  names were looked up in the using function's module and owner. The other way
  round, a module's constant used in a method reads the module's `LIMIT`, not
  the struct's member of that name.
- `tests/552_optional_constants_runtime.mlx`: a constant of an optional type is
  that optional. `const ZERO: ?u32 = 0` is present and holds 0 (it was the bare
  number, without a tag, and read as null), and `const NONE: ?u32 = null` is
  null (it had no value at all). Integers, bools, enums, structs, slices and
  pointers are covered, and the constants of another module and of a
  namespace, in `tests/support/optional_constants.mlx`.

**A loop's value.** `const x = while true { ... break v }` has the type and all
the words of what its `break`s give.
`tests/549_break_value_body_local_runtime.mlx` breaks with a local of the
loop's body, or with one made from a `for`'s capture: sema has to type the
value in the scope the `break` is in (`loopBreakValue` in
`sema/declarations.mlx`). Typed in the scope around the loop, the name was
unknown and the loop void.
`tests/554_loop_value_two_words_runtime.mlx` breaks with values of more than
one word: with only the first kept, a `?u32` of 0 read as null, a slice had no
length and the field of an optional struct was read wrong.
`tests/run_loop_values.sh` runs both, and the programs of
`tests/support/loop_value_invalid`, which are refused.

**`defer` and `errdefer`.** Both are pushed on one `Cleanup` stack, with the
automatic drops, and every way out of a block emits them from the top down to
the depth it leaves (`emitDefersTo`), told how the function is left: through
the end of a block, a `break`, a `continue` or a `return` of a result an
`on_error` cleanup is passed over; through `try` and `return` of an error it is
emitted as a `defer` is; through `return` of an error union, whose tag is known
when the program runs, it is emitted behind a test of the tag, in its place
among the others, so the order holds on both ways. While a body is emitted
`runningCleanup` is its place on the stack, and a `return`, `try`, `break` or
`continue` that would leave it is refused (`leavesDeferred`, MLX-E4001): the
way out would emit the body again, without end. `tests/run_errdefer.sh` runs
`tests/983_errdefer_runtime.mlx` and the refused programs of
`tests/support/deferred_invalid`.

**What `return` and `break` give, and the defers.** The value is the one the
statement reaches; the cleanups run after it and change it no more. A struct,
union or array is held by its address, so it is copied into the frame before a
pending cleanup runs (`copiedBeforeCleanups`).
`tests/550_return_before_defers_runtime.mlx` checks this for a struct, an array
and a field returned in an error union, from nested blocks and for a `defer`
that writes through a pointer, and for the value of a loop's `break`:
`defer p.x = 50` before `return p` gave an `x` of 50.
`tests/555_return_tuple_before_defers_runtime.mlx` checks the same for the
structs and arrays inside a returned tuple, each of which is copied.

**Integers at their own width.** A register holds an integer as its type names
it, zero- or sign-extended, and memory holds the bytes of its `@sizeOf` and no
others:

- `tests/433_narrow_integers_runtime.mlx`: a `u8`, `i8`, `u16`, `i16` or `u32`
  is canonical again after a left shift, `~`, a wrapping `+%` or `*%` and an
  `@intCast` that narrows or changes the sign. A comparison or a widening that
  follows would otherwise see the high bits of the 64-bit operation.
- `tests/548_int_from_enum_signed_runtime.mlx`: `@intFromEnum` is a number of
  the enum's tag type in the lowering as in sema (`expressionType`), for a
  member, a local, a parameter and a field. As a `usize`, the -2 of an
  `enum(i8)` was greater than 0.
- `tests/553_odd_width_integer_memory_runtime.mlx`: an integer of 3, 5, 6 or 7
  bytes (`i24`, `i40`, `i48`, `i56`) is read and written as those bytes, in a
  module's variable, a field, an element, through a pointer and in an optional
  (`storageWidth`). As a whole word, a negative global read as positive and a
  store wrote over the next field.
- `tests/556_wide_odd_size_memory_runtime.mlx`: the same for the top word of an
  integer wider than 64 bits whose size is no whole number of words, an `i72`
  of 9 bytes or a `u96` of 12 (`wideTopWidth`).

`tests/437_atomic_optional_pointer_runtime.mlx` holds that the atomic builtins
take an optional pointer (`?*T`, `?[*]T`) as the pointer's one word with null
as its zero: a load, a store and an exchange. C++'s `std::atomic<T *>` is
translated to that.

## x86_64 backend (`backend/x86_64/codegen.mlx`, `codegen/emitter.mlx`)

`backend/x86_64/codegen.mlx`'s `Codegen` is a thin public facade (matching
the README's description) around a `state_module.State` that
`backend/x86_64/codegen/` splits by concern: `state.mlx` (mutable backend
state), `labels.mlx`, `memory.mlx`, `arithmetic.mlx`, `values.mlx`,
`calls.mlx`, `control.mlx` (instruction-family emitters), all coordinated by
`emitter.mlx`'s `Emitter.generateBinary`:

```mlx
pub fn generateBinary(state: *state_module.State) -> void {
    Self.emitStartStub(state)
    var index: usize = 0
    const count = lir_module.instCount(state.*.lir)
    while index < count {
        Self.emitInstruction(state, index, lir_module.getInst(state.*.lir, index))
        index += 1
    }
    Self.emitStringLiterals(state)
}

fn emitInstruction(state: *state_module.State, index: usize, instruction: lir_module.Inst) -> void {
    if labels.Labels.emit(state, index, instruction) { return }
    if memory.Memory.emit(state, index, instruction) { return }
    if arithmetic.Arithmetic.emit(state, index, instruction) { return }
    if values.Values.emit(state, index, instruction) { return }
    if calls.Calls.emit(state, index, instruction) { return }
    const handled = control.Control.emit(state, index, instruction)
}
```

(`compiler/selfhost/backend/x86_64/codegen/emitter.mlx`)

Each family module gets first refusal on an instruction (a chain-of-
responsibility dispatch by trying each emitter in turn and returning as
soon as one claims the instruction), rather than a single giant switch —
directly matching the README's "separates mutable backend state from
label, memory, arithmetic, value, call and control-flow instruction
emission."

The aarch64 backend (`backend/aarch64/`) also keeps every value in a stack
slot below the frame pointer. Slots within 256 bytes use `ldur`/`stur`; the
rest are addressed from `sp` (`sp = fp - frameSize` after the prologue, lower
by the outgoing stack arguments while a call reserves them, which
`encoder.adjustSpBelow` tracks) with one `ldr`/`str`, and only frames beyond
that reach fall back to `sub x17, x29, #slot` first. A load of the slot just
stored, into the register it was stored from, is left out unless a symbol
(a branch target) was defined between them. Together with `mem_copy` this
made Android libraries about 40% smaller.

Every LIR value (`vreg`) lives at a fixed stack offset assigned once by
`State.allocateOp`, keyed by a per-function `slotEpoch` so vreg-index slots
can be reused across functions without clearing the whole table between
them (bumped once per function in `State.beginFunction`, not per basic
block).

On x86_64 the encoder keeps float values in `xmm8`..`xmm15`, which nothing
else uses, by the slot they were stored to or loaded from
(`Encoder.xmmSlots`): a float result is still stored to its slot, and also
copied into the next of those registers; a load of a slot one of them
holds is a register move, and an arithmetic, comparison or `@sqrt`
instruction takes its right operand straight from that register
(`Arithmetic.floatOperand`). A slot belongs to one value and is written
where that value is made, so an entry holds until a label (another way in:
`defineSymbol`), a call (`emitCallRel`, `emitCallReg`, `emitImportCall`:
the callee may use those registers), a store to an overlapping slot, a
store or atomic through a pointer, or a `mem_copy`. A chain of float
arithmetic then depends on registers instead of a store and a load per
step: a float-only loop ran 1.7 times as fast
(`tests/318_float_registers_runtime.mlx` covers the ways a held value must
be forgotten). A load or a store whose address is a word slot of the frame
(an `alloca` without a byte count: a local the optimizer kept in memory)
addresses the slot itself, `[rbp + offset]` (`State.frameAddress`),
instead of first loading the slot's address from the value that holds it;
the compiler's own machine code shrank by 6 % with it. Such a slot is
written on more than one path, so the encoder's store-to-load forwarding
(`previousStoreRegister`, a load right after a store of the same slot
takes the stored register) stops at a label (`Encoder.forwardBarrier`):
the store before a label need not be what reaches a load after it. A single-word value that is used by exactly the LIR instruction
right after it skips that stack write as a peephole
(`State.storeRaxResult`'s `canRetainNext`/`state.pendingRaxVreg` path):
the value stays in `rax` only, on the assumption that its one consumer is
about to read it immediately. `State.getComponent` is a plain "has this
vreg already been written to memory?" peek that knows nothing about that
pending state; most component-0 readers instead go through `State.loadOp`,
which does. Two call sites didn't: `emitTupleElement` (`@field(value, N)`
codegen, `codegen/values.mlx`) and the call-argument loaders
(`codegen/calls.mlx`). Whenever the retained value's real consumer wasn't
literally the next instruction — one arm of a branch reading the field
while the other called anything, or the value being passed to a call and
then read again — those two silently treated the "not yet written" peek as
"the value is zero" (`emitTupleElement` had a literal `movRegImm64 rax, 0`
fallback) instead of resolving the still-pending value. Fixed by routing
component-0 reads through `State.loadOp` in both places;
`tests/235_component_zero_call_and_branch_runtime.mlx` reproduces all three
shapes directly (and asserts the fix), and `tests/170_standard_fmt_any_struct_runtime.mlx` /
`tests/173_standard_fmt_nested_any_runtime.mlx` (see `## fmt` in
`docs/reference/stdlib.md`) are real pre-existing tests that this same bug
crashed (`SIGSEGV`) before the fix, via `std.io.printFmt`'s single-argument
recursive `anytype`-tuple lookup.

**Fixed (to 128 bits): `uN`/`iN` wider than 64 bits as two words.**
`operators.xml` allows `uN`/`iN` up to 4096 bits (its `ArbitraryWidth`),
and until this fix nothing in the pipeline represented a width above the
64-bit register: `typeWordCount` returned 1 for every integer type and
every arithmetic opcode emitted one native instruction, so a runtime
`u128` value silently lost everything above bit 63 (a `u128` left shift by
64, a product above 2^64, a division: all wrong, while a literal
expression folded at comptime looked right). Now `ir/lower.mlx`'s
`typeWordCount` (and the backends' `wordsOf`) give an integer of N bits
(N + 63) / 64 words, so a `u128` flows through locals, parameters,
results, struct fields, arrays and pointers like a two-word tuple (the low
word first), and `ir/lowering/wide.mlx` expands every operation on one
into word-sized LIR before the backends see it: add and sub with the
carry from an unsigned comparison, mul with the high half of the
low-word product from 32-bit halves, the shifts across the words chosen
by masks (no branches), the comparisons from the high words with the low
ones at a tie, `/` and `%` bit by bit in a loop (signed ones through the
magnitudes, truncated toward zero as C does), `-`, `~` and `!`, and the
conversions: a one-word value widens by the sign of its type (an untyped
literal by the target's), `@intCast` to a narrower integer takes the low
word and makes it canonical, a width under 128 (`u100`) keeps its top
word canonical after every operation. `tests/341_wide_integers_runtime.mlx`
(run by `tests/run_wide_integers.sh`) checks all of it. Still open: widths
above 128 bits (three words and more: they flow as words but every
operator on them is reported as unsupported), the saturating (`+|`) and
the combined shift operators on wide values, `match` on a wide value,
`@floatFromInt`/`@intFromFloat` with one, constants wider than 64 bits
(sema's comptime integers are one word), and overflow traps in
`-O0`-safe builds (wide arithmetic wraps).

`emitStartStub` hand-encodes the process entry point (`_start`) directly as
raw opcode bytes (`encoder.emit1(state.*.enc, 0x48) ...`) — reading argc off
the stack, computing argv, calling `main`, and exiting via the `syscall`
instruction with the return value in `rdi` and syscall number 60 (`exit`) in
`rax`. Before that, `emitAggregateArena` issues an `mmap` syscall (syscall
number 9, `PROT_READ|PROT_WRITE`, `MAP_PRIVATE|MAP_ANONYMOUS|MAP_NORESERVE`)
to reserve a 1&nbsp;GiB (`1073741832`-byte) arena of address space at
program startup for aggregate allocations (pages are only taken as they are
touched; `tests/281_arena_capacity_runtime.mlx`), with two pointers (`r14`, `r15`) tracking the arena's base and
current bump-allocation cursor across the whole program's execution — the
generated executable does its own bump-pointer heap management rather than
depending on any libc allocator. This is a direct, concrete instance of the
x86_64 spec's "Direct machine-code byte emission. No external assembler is
required" (`spec/02-compiler/x86_64.xml`).

**Fixed: aggregate locals made on every pass of a loop.** Every `var x: T =
undefined` and aggregate literal of a struct, union or array type used to
take space from the aggregate arena each time it ran, never given back, so
a loop declaring one (or calling a function that does) exhausted the arena,
then 256&nbsp;MiB, and hit `emitTrap`: `while i < 2000000 { var x:
SomeStruct = undefined; ... }` for a 328-byte struct crashed at about
800,000 passes. The Android experiment's `bignum.mlx` worked around it by
hoisting its loop locals and threading scratch values through
out-parameters (`mulToScratch`/`biMulScratch`), which also capped its RSA
key size. Aggregates whose address stays in their function now live in its
frame (`ir/escape.mlx`, `tests/328_aggregates_in_frame_runtime.mlx`); a
pointer passed to a function that only reads or fills it stays, so the same
loop runs its 2,000,000 passes in about 10&nbsp;MB. What does leave the
function, a value stored into a global or one an older pass's pointer still
reads, keeps going to the arena.

**Returned addresses into the frame** (`ir/frame_returns.mlx`). Right after
the lowering, before the inliner and `ir/escape.mlx` move anything, a walk
follows each returned value back to the storage it leads to: a local's slot,
a parameter's, or a frame region (a `const`'s copy, what a `for` gives). What
the function gives back must not lie there; it is `MLX-E6011`, in every
program (`tests/threads/e6011_frame_returned.mlx`). An address may lead to
several places (a structure an `if` gives is one of two, by its address):
what is read, copied or written there counts for each. A callee's summary
names the words of a parameter and of a result one by one (a tuple, an
optional, an error union), so an address beside a struct is not taken for the
struct's. A function is read again when one it calls hands back more, until
none does, however long the chain of calls is. An offset into a storage is a
number, or, for an element whose number is not known, every so many bytes from
one place to the end of the table that the storage's type has there. The walk reads the
results the lowering made by itself as well, so a copy it forgot to take out
of the frame shows up as the same error instead of as a wrong value.

**Locals in callee-saved registers** (`ir/registers.mlx`). A local's
8-byte slot that is used only as the address of whole-word loads and
stores (never handed on, stored, compared or offset) is a variable the
backend may hold in a register. Each function gives its most used such
slots, a use inside a loop counting eight times per loop around it, one
of three registers each, marked on the slot's `alloca`
(`lir.registerHome`); the x86_64 backend keeps them in rbx, r12 and r13,
saved in four words at the bottom of the frame's budget in the prologue
and restored on return, so a load is `mov rax, rbx` and a store moves the
value into the register. Callees keep these registers as the ABI asks, so
the locals live through calls. The compiler builds itself with 3,602
locals held so (`locals kept in registers`); a nested loop of 300 million
passes runs about 5% faster, the rest of its time still going to the
frame slot every intermediate value takes
(`tests/339_register_locals_runtime.mlx`). The aarch64 backend keeps them
in x19, x20 and x21, which AAPCS64 callees keep as well: the frame grows
by four words, the prologue stores the registers it uses at the bottom of
the frame, every return loads them back before `mov sp, x29`
(`encoder.emitSaveRegisters`, `emitEpilogue`), a load stores the register
into the result's slot and a store loads the value straight into it.

**Values kept out of the frame** (x86_64, `codegen/state.mlx`). An
integer constant that fits in 32 bits is not written to a frame slot
where it is made: a reader takes it as an immediate (`cmp rbx, 1000`,
`add rax, 1`), and a read through the slot writes it there first. A
whole-word load of a local kept in a register is left out as well: its
readers take the register itself (`xor rax, rbx`, `mov [rbp-16], r12`).
That holds while the register keeps the loaded value, so before a store
into the register, and before the load's block ends (a label, a branch or
a return), a load that an instruction further on still reads goes to its
slot (`ir/operands.mlx` finds each value's last reader). `x = x + y`
with x in a register, when the store is the sum's only reader, becomes one
instruction on the register (`add rbx, 1`, `Arithmetic.emitInPlace`).
The compiler keeps 49,875 values out of the frame when it builds itself
and updates 643 locals in place (`backend values kept out of the frame`,
`backend locals updated in place`); it compiles itself with 16% fewer
instructions (4.73 to 3.97 billion) into a binary 15% smaller, and the
nested loop of 300 million passes runs in 0.10 s instead of 0.75 s
(`tests/341_values_out_of_frame_runtime.mlx` covers a local read after it
changed, across blocks and through calls). `tests/342_single_store_runtime.mlx` covers locals stored once (`ir/single_store.mlx`): a load the store dominates reads the stored value directly, a load it does not dominate still reads the local. `tests/420_selfhost_region_loads_runtime.mlx` covers region loads (`ir/region_loads.mlx`): a load through a copy of a place is the stored value, a double's bits read as a word are bitcast, two narrow constant stores read as one word are one constant, a struct zeroed whole and then given its fields is each byte's last write, and the places then read by nothing lose every store and copy. mlx-cc packs the places left after the optimizer (`ir/frame.mlx`, `frame.compact`): the frame of libpas's allocation fast path goes from 25 KiB to 1.2 KiB.

**Field accesses with a displacement** (x86_64, `Memory.emitGep`). A
`gep` whose index is a constant and whose only reader is the load or
store right after it is not computed: that access takes the offset as its
displacement (`mov rax, [rbx + 0x18]`, `mov [rcx + 8], rax`), and a frame
slot narrower than a word is read and written in place (`movzx rax, byte
[rbp - 0x88]`). With single-store promotion this brought the compiler's
own build to 3.08 billion instructions and its binary to 1.45 MB.

**Powers of two without the divide** (x86_64,
`Arithmetic.emitPowerOfTwoDivision`, `emitPowerOfTwoMultiplication`,
`Memory.emitScale`). A division or a remainder whose divisor is a
constant 2^n does not reach the processor's `div` (14 to 46 cycles on a
Zen 1). An unsigned quotient is `shr` by n, its remainder an `and` with
2^n - 1 (`mov r32, r32` for 2^32, a shift left and back for a wider mask,
which is no 32-bit immediate). A signed one adds 2^n - 1 to a negative
dividend first (`mov rcx, x`, `sar rcx, 63`, `shr rcx, 64 - n`, `add x,
rcx`), so that `sar` rounds toward zero as `idiv` does, and takes it off
again after the mask for the remainder, which keeps the dividend's sign.
A product by a constant 2^n, on either side, and an index scaled by an
element of 2^n bytes are `shl`. Each is the word the 64-bit `div`, `idiv`
or `imul` left for every operand, so narrow types and mlx-cc's C and C++
(the same back end) need no case of their own, and a checked product
traps as before: the check compares the product with the type's largest
value (`emitArithmeticPolicy` in `ir/lower.mlx`), no code reads a
multiplication's flags. The constant is read from the operand's `const_i`
(`State.constantPowerOfTwo`), wherever its value is kept. Left as they
were: divisors and factors that are no power of two, the lowest i64 as a
signed divisor (its bits are 2^63's), and the aarch64 back end. brixOS's
kernel went from 222 `div` to 75 and from 643 `imul` by an immediate to
245, kepler built for brixOS from 265 `div` and 190 `idiv` to 119 and 75
and from 1,892 such `imul` to 346 (`backend divisions and products by a
power of two shifted` counts them); a loop with `/ 8` in its condition
takes 0.29 ns a turn instead of 2.4.
`tests/448_power_of_two_division_runtime.mlx` holds every integer type
and divisor against the same divisor read at run time,
`tests/449_power_of_two_multiplication_runtime.mlx` the products, a
checked one that does not fit still trapping, and elements reached by an
index; `compiler/cc/tests/powertwo.c` is the same for C.

Between Mlx functions a value of several words comes back a word per
register: `rax`, `rdx`, `rcx`, `r8`, `r9`, `r10`, `r11`, `rsi`, `rdi`
(`state_module.returnRegister`, nine words; `x0` to `x7` on aarch64), and
the caller stores them right after the call. The component table and the
frame budget size themselves by the widest value of the program, a tuple
built or a call's result (`maximumComponentCount`, `functionFrameSize`);
before, three words came back and a fourth was lost
(`tests/311_wide_tuple_runtime.mlx`).

## ELF64 object writer (`object/elf64.mlx`)

`object/elf64.mlx`'s `buildExecutable` writes a complete `ET_EXEC` ELF64
file by hand: ELF header, one or two `PT_LOAD` program headers (text,
optionally the writable data area), and section headers, all through raw
`elf.writeU16`/`writeU32`/`writeU64` byte-offset writes into a manually
allocated buffer — no object-file library or external linker is invoked
anywhere in this path. `LOAD_VADDR = 4194304` (`0x400000`) and
`TEXT_FILE_OFFSET = 4096` are hard fixed load addresses/alignment, matching
a static, non-PIE executable layout. This is the pipeline's stage 11
(`ObjectWriter`) and stage 12 (`IntegratedLink`) collapsed into one
self-contained function, consistent with the spec's `IntegratedLink` stage
existing at all — there is no separate `ld` invocation.

### Globals that start zero

A program's globals whose initial bytes are all zero take no room in its file:
the writable segment's memory size goes past its file size, and a `.bss`
section names the part that is in memory only
([Formats, Globals](../reference/formats.md#globals)). The static writer and
the dynamic one (`object/elf64_dynamic.mlx`) lay it out each for itself, so one
set of globals and checks, `tests/support/zero_data.mlx`, is built both ways:

- `tests/512_zero_data_runtime.mlx` names a C function and is therefore a
  dynamically linked program;
- `tests/support/zero_data_static.mlx` is the same program as a static one.
  `tools/ensure_compiler.sh` runs it too, to tell a compiler that still writes
  every global's bytes into the file.

The globals are undefined and zero ones of many shapes, a 4 MiB array and
vectors aligned to 16 among them, beside others that have a value (`-0.0`, a
struct partly zero, an optional holding 0). The program reads its own file: it
is smaller than the array, each zero global lies in `.bss` and each other one
in `.data`, and `.bss` starts at the alignment it states. In memory every zero
byte reads zero at the start, and writing over all of them changes none of the
others, so none overlap.

What the host cannot run is judged by its headers.
`tests/support/zero_data_headers.mlx` reads an image and checks its section
names, the place of `.bss` in the segment and the section each data symbol
names. `tests/run_std_modules.sh` gives it the two programs built for brixOS, a
versioned plugin, and `tests/support/zero_data_freestanding.mlx`, a program of
a kernel's shape, which has to have no `.bss` at all: brix-image copies a
kernel's file bytes as they are, so every global of it stays in the file.

## Relocatable objects, archives and the linker (`object/relocatable.mlx`, `object/archive.mlx`, `object/link.mlx`)

For separate compilation (mlx-cc's `-c`, roadmap phase 1 step 3) the
compiler has an object model and a linker of its own, next to the
executable writers. `relocatable.mlx` holds an object as its sections
(code, initialized data, zero data and the init functions: `.text`,
`.data`, `.bss`, `.init_array`), its symbols (a name with a binding,
local, global or weak, and a kind, defined at an offset of a section or
undefined) and its relocations (the x86_64 ABI's `R_X86_64_64`, `PC32`,
`PLT32` and the `GOTPCREL` family), writes the standard ELF64 `ET_REL`
file from them and reads one back, gcc's included (the allocated
sections kept by kind, `.eh_frame` and the notes dropped, a common
symbol given zero data of its own; data without the write flag is
`.rodata`). An object may be divided into parts: every function,
variable, table and literal is one, with a symbol that has its size, and
in `st_other` its alignment and whether an equal one may take its place;
no reference leaves a part but by another part's symbol, and the section
`.mlx_parts` (not loaded) says so and names the parts that stay whoever
refers to them. `archive.mlx` reads and writes `ar`
archives as GNU ar makes them, long names through the `//` member;
`compiler/cc/ar.mlx` is `mlx-ar` on top of it.

`link.mlx` takes objects and archives (a member is included once a
symbol it defines is needed, until nothing more is), resolves the global
symbols (a strong definition over a weak one, two strong ones an
error), finds the parts the program needs (`link_parts.mlx`) and places
them: `_start` first, then every object's code, the data nobody writes
(`.rodata`, literals) in a segment that is only read, the rest in the data
area. What refers to a part and so keeps it begins at `main`, the init
and exit functions, the parts an object says stay and every object that
is not divided, whose sections are a part each; one of several weak
definitions is taken, and what only the others refer to is left out with
them; equal literals are placed once. The parts keep the order of the
objects and of their places in them. A relative reference to a function or variable of the program is patched
to its distance; one to a name no object defines is an import: a call
goes to a stub (`jmp [rip + GOT slot]`) and a `lea` of its address
becomes a `mov` from the slot; a GOT-relative reference to a name of the
program reads a word of the data area. The addresses held by data
(`R_X86_64_64`) and those words are in the file, for the program is at a
fixed address: the pages of its tables stay the file's, shared and given
back like any other. Those of imports are written at start by
`__mlxcc_init` (a table that holds one is in the data for that), which
the linker generates and which then calls the objects' `.init_array`
functions; `_start` calls it before `main(argc, argv,
envp)` and exits with main's result. The program is then
`elf64_dynamic`'s, with the libraries and the interpreter the caller
names.

The linker holds neither its input nor its output in memory (Voyager's:
2.4 GB of objects, a program of 1.6 GB, linked in 260 MB):

- `link_input.mlx` maps the files and reads the objects where they lie.
  What is kept of one is where its sections, symbols and relocations
  are, and a number for each global symbol's name (`names.mlx`: each
  name once, its text in the mapped file). The pages go back to the
  system after each object (`fs.releaseMapped`); a member of an archive
  that nothing needs is looked at once, for the names it defines.
- `link.mlx` goes through the objects once for each thing that must be
  known before the next can be: names, placement, definitions,
  relocations (imports, stubs, GOT words), then the image, an object's
  code and data relocated in the buffer they are written from.
- `link_parts.mlx` looks through a divided object's parts when it is
  their turn, all that wait in one object at once. A part is 16 bytes in
  memory, a symbol of such an object 4 (the number of its part).
- `link_tables.mlx` writes `.symtab`, `.strtab` and `.mlx_lines` from the
  objects' own records, in a pass more. (`.mlx_tasks` is mlx4's own
  executables': an object says nothing of its block literals yet.)
- `link_output.mlx` writes the file, in order through one buffer, to
  `PATH.mlx-new`, renamed over `PATH` when it is whole: a link that fails, is
  killed or finds the disk full leaves the program before it, never part
  of a new one (where the disk has no room for both, the old one goes
  first). It writes rather than maps: a full disk is an error, not a
  SIGBUS. `mlx-ar` and the objects of mlx-cc go the same way. Several
  that write one `PATH` at the same time each have a file of their own,
  which they hold locked (`fs.lock`; `PATH.mlx-new-1` is the second's):
  all of them take the place, one after the other, whole. One that is not
  locked is what a killed link left and goes with the next. A pipe takes
  a map or an archive, no program; a folder that takes no new file has
  `PATH` written over in place, unless it is one of the link's inputs.

A file that changes while it is linked: one that is replaced, as all of
our tools do it, is linked as it was; one written over in place is
refused ("written over while it was linked", whatever else was found
wrong with it by then); one cut short in place ends the link with SIGBUS
and a crash report that names it. None leaves a program. An archive that
was cut short before is refused too: what its lost members defined would
be taken for imports. So is a section aligned to more than 1 GiB.

Whether an object divided into parts is what `relocatable.mlx` says one is,
`parts_check.mlx` tells (`parts_check OBJECT.o...`): every byte, label and
reference in a part, no two parts at one place, no reference by a section or
past the part it names. `tools/check_cc.sh` and `tools/check_cpp.sh` hold the
object of every test program of mlx-cc to it;
`tests/928_object_parts_runtime.mlx` writes a sound object, reads it back with
the sizes, alignments and literals it had, and gives the check one with each
mistake.

`relocatable.read`, the object model's own reader, refuses an object whose
numbers no program has: a size, a place or a distance of more than 2^40 bytes,
an alignment that is no power of two or more than 2^30.
`tests/795_linker_damaged_object_runtime.mlx` writes a small sound object,
which it accepts, and changes one field at a time (a section's or a common
symbol's size or alignment, a symbol's place in its section, the addend of a
32-bit relocation) to values like 2^63 and 2^64 - 1; each is refused. Taken as
it came, an alignment of 2^64 - 1 made a loop that did not end, and other
values gave wrapped offsets. The linker reads its inputs through
`link_input.read` instead, which this test does not call: that one checks that
a section's contents lie within the file and that an alignment is at most
1 GiB.

`mlx-ld --print-gc-sections` says how many parts a program goes without
(copies of a definition it has, what nobody refers to, equal literals),
of how many bytes, and names the largest; `--why-live=NAME` what refers
to a part, what refers to that, back to where it begins;
`--no-gc-sections` links everything, to compare.
`tests/927_linker_parts_runtime.mlx` links two divided objects
made in the test and runs the program: what is there and what is not, the
addresses in the file, the literals, the symbol and line tables, the
reports, the same as a unit, and objects refused whose parts overlap, go
past their section or refer to no part.

The encoder gives the linker `restart` (its own code, half a million
instructions for a large program, comes in pieces) and `appendBytes`
for this. `tools/check_link.sh` checks the round trip of an object and
an archive and links two gcc `-fPIE` objects (one from an archive
`mlx-ar` made) into a program that runs as gcc's link of them does;
absolute 32-bit relocations (objects built without `-fPIE`) and copy
relocations are reported, not linked.

## Diagnostics (`diagnostic.mlx`)

`diagnostic.mlx`'s `Diagnostic` record is explicitly noted in its own
source comment to be a flattened version of the logical model: "Required
diagnostic fields are flattened for mlx0's bootstrap aggregate
representation. The logical model still matches spec/02-compiler." Its
`Code`, `Phase`, and `Severity` enums are the self-hosted compiler's
concrete implementation of the normative diagnostic identity described in
[docs/internals/compiler-pipeline.md](compiler-pipeline.md#diagnostic-model).

## Where the self-hosted implementation is narrower than the spec

Reading `diagnostic.mlx`'s `Code` enum against the full catalog in
`spec/02-compiler/diagnostics/codes.xml` shows a concrete gap: the
self-hosted compiler's `Code` enum currently defines only a subset of the
stable `MLX-E####` codes —

```mlx
pub const Code = enum(u16) {
    none = 0,
    unexpected_byte = 1001,
    unexpected_end_of_file = 1002,
    unexpected_token = 2001,
    unknown_identifier = 3001,
    duplicate_symbol = 3002,
    private_declaration = 3003,
    import_not_found = 3004,
    cyclic_comptime_import = 3005,
    type_mismatch = 4001,
    comptime_runtime_dependency = 5001,
    comptime_branch_quota_exceeded = 5002,
    compile_error_builtin = 5003,
    comptime_cycle = 5004,
    invalid_type_reflection = 5005,
    use_after_move = 6001,
    copy_noncopy = 6002,
    invalid_automatic_deinitializer = 6006,
    unsupported_instruction_lowering = 9001
}
```

(`compiler/selfhost/diagnostic.mlx`)

That is 18 codes against the full catalog's ~54 (all of `MLX-E1003/1004`,
most of `MLX-E2xxx`/`MLX-E4xxx`, `MLX-E6003`-`E6005`, all of
`MLX-E7xxx`/`MLX-E8xxx`, `MLX-E9002`/`E9003`, and every `MLX-Wxxxx` warning
are absent from this enum). This does not mean the self-hosted compiler
accepts programs the bootstrap compiler rejects — most of those conditions
(e.g. a genuine type mismatch inside a function body) are still caught by
sema and reported, just currently funneled through the coarser codes this
enum does define (e.g. `type_mismatch = 4001` used broadly, per
`driver/pipeline.mlx`'s failure calls). It does mean that a caller relying
on the self-hosted compiler's diagnostic *codes* for fine-grained tooling
(as opposed to the human message) should not yet expect the same code
granularity `mlx0`/the spec catalog promises. The `3001` member now uses
the `unknown_identifier` spelling, so its source-level name and numeric
identity align with the spec catalog's `UnknownIdentifier` entry.

## Contrast with the bootstrap compiler (`compiler/bootstrap/`)

`compiler/bootstrap/` is `mlx0`, the Zig implementation that exists solely
to bootstrap the self-hosted compiler above; its own `README.md` says
exactly that ("`mlx0` exists only to bootstrap the canonical Mlx compiler.
Keep dependencies minimal and follow `spec/` exactly"). `mlx0` is the
Stage-0 reference implementation the self-hosted compiler must match
semantically — where the two disagree, `spec/` (and the `SPEC_CONFLICTS.md`
gaps both must handle identically) is the tiebreaker, not either
implementation.

Its top-level layout (`compiler/bootstrap/ARCHITECTURE.md`) is organized by
pipeline concern rather than by self-hosted-style facade-plus-subdirectory:

```text
source/          files, locations and structured diagnostics
syntax/          tokens, lexer, AST and parser
modules/         import classification, package lookup and module graph
semantic/        types, scopes, ownership, comptime, reflection and sema
ir/              target-independent LIR and lowering
backend/x86_64/  ABI, register allocation, encoding and code generation
object/          ELF objects, linking and executable layout
platform/linux/  raw syscalls and host abstractions used by mlx0
driver/          command dispatch and compilation pipeline
```

Its own dependency rule ("Syntax never imports semantic code; semantic code
may import syntax and modules; IR may import semantic code; the backend may
import IR; object emission may import the backend encoder") mirrors the
strict top-to-bottom pipeline ordering the self-hosted compiler also
follows (`driver/pipeline.mlx`'s load → resolve → analyze declarations →
analyze bodies → lower → optimize → codegen → link sequence above), even
though the two are unrelated codebases in different languages. `mlx0` also
ships an LSP (`compiler/bootstrap/lsp.zig`, `mlx-lsp`) with no self-hosted
counterpart in `compiler/selfhost/` at this time. This repository's own
architecture doc for `mlx0` is a good place to go for Zig-level detail; this
page does not duplicate it.

The compiler's own sources must stay within what `mlx0` compiles.
`tools/check_bootstrap.sh` builds the chain from it and, before that, compiles
and runs small programs with `mlx0` alone, `tests/mlx0/*.mlx` and these:

- `tests/support/bootstrap_slice_runtime.mlx`: a slice variable takes the
  length of what is assigned to it, in a branch, in a loop and through a
  pointer to it;
- `tests/support/bootstrap_constants_runtime.mlx`: the constants of a struct in
  another module (`tests/support/bootstrap_constants_defs.mlx`) are read by
  the type's name, one computed from another and both inside the struct's own
  function;
- `tests/support/bootstrap_pointer_runtime.mlx`: arithmetic on a many-item
  pointer steps by whole elements, `p + n`, `p - n`, `p += n` and `p -= n`,
  with a negative offset too.

## Runtime test fixtures

The tests below are not unit tests of isolated functions — each one drives
real source text through the self-hosted compiler's lexer/parser/sema/IR/
backend modules end to end and checks the concrete result, proving each
pipeline stage actually works rather than merely type-checking. A
representative few, read in full above or below:

- **`tests/145_selfhost_lexer_runtime.mlx`** — round-trips keyword,
  numeric-literal, string/byte-string/char-literal, long compound-operator
  (`<<%|=`, `+%<<=`, `->>=`, ...), nested-block-comment, and
  newline-to-`statement_end` filtering behavior directly against
  `lexer.next`/`lexer.scanNext`/`lexer.scanAll`.
- **`tests/151_selfhost_declaration_sema_runtime.mlx`** — parses a struct,
  two constants (one explicitly typed `u8`, one inferred as
  `comptime_int_type`), a multi-return function (`-> (u8, u16)`), and a
  function referencing a prior constant, then asserts on the resulting
  `Symbol`/`Type` records — including that a struct's implicit `Self`
  symbol is registered alongside its declared members.
- **`tests/155_selfhost_comptime_runtime.mlx`** — evaluates a small program
  mixing arithmetic, an `if`-expression, `@sizeOf`, and `@isInteger`, and
  checks the folded `comptimeInteger`/`comptimeTag` values sema attaches to
  each constant's `Symbol`, then re-checks a local inside a function body
  after `analyzeFunctionBodies` runs.
- **`tests/179_selfhost_lir_optimizer_runtime.mlx`** — builds a small LIR
  program by hand (`lir.addInst`/`lir.constI`/`lir.binary`/`lir.condBranch`)
  and asserts `optimize.run`'s exact fold/simplify/eliminate counts and the
  resulting opcodes (a `bit_or` of two constants becomes `const_i 255`; a
  `condbr` on a true constant becomes an unconditional `br`; unused
  instructions become `dead`).
- **`tests/233_selfhost_comptime_diagnostic_runtime.mlx`** — the
  quota-vs-unsupported distinction discussed above, plus a case (`enum(u16)
  { one = 1 / 0 ... }`) proving an enum whose explicit discriminant can't be
  evaluated at compile time is now rejected by `sema.analyzeDeclarations`
  rather than silently dropped.

`tests/234_slice_var_reassign_bootstrap_bug.mlx` is different: it is a
regression test for a code-generation bug of the bootstrap compiler. A
slice-typed `var` initialized from `""` and then reassigned to a non-empty
pointer-derived slice kept a stale zero length, and the program exited `1`.
`tools/check_bootstrap.sh` requires `mlx0` to compile it to a program that
exits `13`.

One fixture is about the runtime foundation the compiler is built on
(`std/bootstrap/`) rather than the compiler:

- **`tests/450_mem_block_moves_runtime.mlx`** — `copy` and `set` of
  `std/bootstrap/mem.mlx`, which move blocks and words where they can, give
  exactly what a loop over the bytes gives: at the lengths where one of their
  loops hands over to the next, at sixteen alignments, with nothing written
  outside the range, and for copies whose ends overlap in either direction.

The rest of the family, by name and what they exercise (inferred from their
imports and test number, following the same low-numbered/single-feature
convention the guide's `tests/` citations use):

| Fixture | Exercises |
| --- | --- |
| `140_selfhost_source_runtime.mlx` | `source.mlx` source-file loading |
| `141_selfhost_diagnostic_runtime.mlx` | `diagnostic.mlx` code/phase/severity/span construction |
| `146_selfhost_parser_runtime.mlx` | `parser.mlx` end-to-end parsing into the `ast/store.mlx` node store |
| `148_selfhost_types_runtime.mlx` | `types.mlx` type interning/layout |
| `149_selfhost_type_resolution_runtime.mlx` | resolving syntax type expressions to interned `Type`s |
| `150_selfhost_symbols_runtime.mlx` | `symbols.mlx` scope/symbol table construction; a symbol keeps its address while more are made |
| `152_selfhost_function_flow_sema_runtime.mlx` | `sema/functions.mlx` + `sema/control_flow.mlx` body analysis |
| `153_selfhost_builtins_runtime.mlx` | `sema/builtins/` registry arity/result typing |
| `154_selfhost_move_sema_runtime.mlx` | move/ownership state transitions in `sema/symbols/symbol.mlx` |
| `156_selfhost_aggregate_layout_runtime.mlx` | struct/enum/union layout computation in `sema/types/` |
| `157_selfhost_modules_runtime.mlx` | `modules.mlx` multi-file module graph loading |
| `158_selfhost_module_errors_runtime.mlx` | module-graph error paths (import cycles, missing imports) |
| `275_import_cycle_order_runtime.mlx` | declaration analysis across an import cycle (`tests/support/import_cycle/lib.mlx`, `part.mlx`, `user.mlx`): the cycle is broken at the module its others import, cycles that wait for no other cycle first; a module only waiting for a cycle is never where it is broken |
| `281_arena_capacity_runtime.mlx` | the aggregate arena holds more than 256 MiB of values (1 GiB of address space, `MAP_NORESERVE`): 320 MiB of 4 KiB locals fit; the compiler needs this for the largest programs |
| `282_match_result_width_runtime.mlx` | a match's arms store its value at the match's width (as `if` expressions do): a u32 arm next to literal arms used to fill half the slot the result is loaded from |
| `293_signed_result_runtime.mlx` | a narrow signed value an `if` or `match` made (or a `for` took from an array) is loaded sign-extended like any other: the result slot was loaded as an unsigned word, so a function returning a negative i32 from an `if` gave its caller a large positive number |
| `980_optional_struct_values_runtime.mlx` | an optional of a struct, a union or an array passed on by value from memory stays null where it is null: the address read there was taken for a payload that is there, so `has(holder.axis)` was true of a null; and a value becomes an optional inside a tuple, an error union and a branch |
| `981_tuple_and_error_union_places_runtime.mlx` | a tuple and an error union in memory have one layout, the type store's (`elementOffset`, `errorPayloadOffset`): the size of a tuple of narrow elements was counted from their bits and its words were written eight bytes apart, over the field after it; an error union as a field had the size of a word. A place of such a type is written through `storeComponent` and read through `loadComponent`, each word at its `wordPlace` |
| `982_assignment_keeps_the_place_runtime.mlx` | `v = other` of a local struct, array, union or optional whose storage may have been pointed into (`pointedInto`) copies into that storage: the local was given the new value's storage, and `const p = &v` before it went on seeing the old one. `undefined` handed on as an argument is a place, no address 0 |
| `983_errdefer_runtime.mlx` | an `errdefer` runs when an error leaves its block for the caller, through `try`, `return` of an error and `return` of a union that holds one, in its turn among the `defer`s and automatic drops, in functions, block literals and tasks (it was parsed, checked and never lowered) |
| `985_returned_addresses_runtime.mlx` | a struct a `for` gives is a copy in the loop's frame region; a tuple or an error union that took it back from the function held the region's address, and the caller read a frame that was gone. The capture counts as frame storage now (`Binding.frameStorage`), as a `const`'s copy does, so `returnedValue` copies it out |
| `986_returned_parts_of_locals_runtime.mlx` | a tuple or an error union whose address the module takes (`Binding.inMemory`) has its structs in its own block of the frame, a parameter's and a `var`'s too: it counts as frame storage, as does what an address of the function leads to while something points into the frame (`frameIsPointedInto`); a returned `pair.1[1..]` is rebased onto a copy of the array, where the tuple's words were copied as if they were it; an address of the caller's read out of a table by a number that is not known, in a structure that holds the frame's too (`tables`), was refused |
| `987_error_unions_in_tuples_runtime.mlx` | a value or an error given for an element of a tuple that is an error union gets its tag there (`sameWords`, `asErrorUnion`): `f((5, 3))` for an `(E!u8, u8)` had two words for three, so the 5 was the error, the 3 the payload, and the second element whatever followed |
| `988_loop_values_of_words_runtime.mlx` | a loop's value of three words or more: the words after the second lay in a place that the first `break` made, so another `break` stored them through an address nobody had worked out (`ResultPlace.apart`) |
| `989_replaced_through_addresses_runtime.mlx` | what is read of a variable that was replaced as a whole while something points at it (`v = other`, `p.* = other`): forwarding took the `mem_copy` for the first write of its storage and gave a field the value it had before (`copiesIntoFreshStorage`) |
| `182_selfhost_atomic_encoder_runtime.mlx` | `backend/x86_64/encoder.mlx` atomic instruction encoding |
| `194_selfhost_lir_copy_propagation_runtime.mlx` | `ir/optimize.mlx`'s copy-propagation pass specifically |
| `195_selfhost_encoder_rax_cache_runtime.mlx` | the backend's `rax`-caching optimization (see `cachedRaxLoads` metric in `driver/pipeline.mlx`) |
| `196_selfhost_scope_index_runtime.mlx` | `symbols.mlx` scope indexing |
| `197_selfhost_encoder_immediate_runtime.mlx` | encoder immediate-operand handling |
| `199_selfhost_branch_fusion_runtime.mlx` | `ir/optimize.mlx`'s comparison-branch fusion pass |
| `200_selfhost_compact_encoding_runtime.mlx` | compact x86_64 instruction encoding forms |
| `201_selfhost_function_dce_runtime.mlx` | `ir/function_dce.mlx` unreachable-function elimination |
| `202_selfhost_post_terminator_dce_runtime.mlx` | `ir/control_flow_dce.mlx` post-terminator dead-code elimination |

Each of these imports directly from `compiler/selfhost/...` (rather than
compiling a `.mlx` file as a black box), so they test the self-hosted
compiler's internal module API surface — the same API this page describes
— not just its command-line behavior.

`157_selfhost_modules_runtime.mlx` in particular drives `modules.mlx`'s
`loadRoot`/`putPackage` functions directly against small fixture files under
`tests/modules/`: `157_root.mlx` exercises every normative import form in one
file (`@import("./157_values.mlx")`, a `././`-prefixed relative path,
`@import("builtin")`, a registered package name `@import("example")`
resolved through `putPackage` to `157_package.mlx`, a `@import("std.testing")`
dotted stdlib-style path, and a cyclic import), and `157_missing_root.mlx` /
`157_private_root.mlx` drive the missing-import and private-declaration
error paths that `158_selfhost_module_errors_runtime.mlx` asserts against.
