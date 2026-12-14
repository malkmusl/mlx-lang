# mlx0 parity: progress

Worktree: /home/user/mlx-lang/.claude/worktrees/wf8-bootstrap (detached, base 7089e95b0, local commits only).
Patch: /tmp/claude-0/s/469101752725/scratchpad/wf8/bootstrap.patch (`git diff 7089e95b0`).
Survey by the other agent: /tmp/claude-0/s/469101752725/scratchpad/wf8/survey.md (read its section 0 first).

## How to work here

    export PATH=/tmp/claude-0/s/469101752725/scratchpad/zigenv/lib/python3.13/site-packages/ziglang:$PATH
    S=/tmp/claude-0/s/469101752725/scratchpad/wf8
    $S/run.sh [N]        # rebuilds zig-out/bin/mlx0 and $S/bin/mlx0-many (scratch copy, error limit
                         # raised to 100000, NOT delivered), runs both on compiler/selfhost/main.mlx,
                         # prints the state line and the N most frequent messages. Logs: $S/run.log, $S/many.log
    python3 $S/samples.py $S/many.log 3 [TEXT]   # first 3 sites of each message, with the source line
    $S/cgrep.sh PATTERN  # grep over the 158 modules of the closure ($S/closure.txt)
    cd <worktree> && zig test compiler/bootstrap/main.zig --cache-dir $S/zig-cache --global-cache-dir $S/zig-gcache
    $S/try/              # small programs; compare zig-out/bin/mlx0 X.mlx -o X.0 with
                         # /home/user/mlx-lang/mlx-out/bin/compiler/mlx4 X.mlx -o X.c (exit codes, output)

Baseline facts (measured in round 1):
- Unchanged mlx0 at 7089e95b0: builds, `zig test` 59 passed, step 3 fails in parse (101 errors at the limit; 178 with the limit raised).
- Unchanged mlx0 builds the sources of 8344fcc14 (2026-10-01) and that chain reaches a fixed point
  (mlx1 3,280,768 bytes; mlx2 = mlx3 = mlx4 1,832,856 bytes, `cmp mlx3 mlx4` same; in $S/old/).
  So mlx0 was a working stage 0 then; the gap is the language since.

## State now

See the last entry of "Log" at the end of this file.

## Classes done

### 1. `unsafe { value }` as an expression  (DONE)
- Sources: std/src/diagnostics.mlx:397, 817, 821; std/bootstrap/os/brix.mlx:863, 865; many more behind them.
- mlx0 before: `unsafe` only as a statement; E2007 "Unexpected token in expression".
- Meaning (compiler/selfhost/parser/expression.mlx parseUnsafeExpression): `unsafe {`, statement ends, ONE expression,
  statement ends, `}`; value and type are the expression's.
- Changed: compiler/bootstrap/syntax/parser/expressions/primary.zig (parseUnsafeExpression: an `.unsafe_block` node whose
  lhs is the expression). Sema (control_flow/analyze.zig analyzeUnsafeBlock) and lowering (lower.zig `.unsafe_block`)
  already pass a child's type and value through.
- Tests: parser.zig "parser: unsafe is an expression with one value"; sema.zig "sema: an unsafe expression has the type
  of its value". Program $S/try/a1.mlx: mlx0 36 = canonical 36.

### 2. Constants among an aggregate's members  (DONE for comptime integers and types)
- Sources: std/bootstrap/os/brix.mlx only (120 constants in 10 structs, all `pub const NAME: isize|u32|usize = integer`;
  list in $S/aggconst.txt), used as `Status.would_block`, `brix.Status.x` from other modules, `SystemInfo.WORDS`,
  `[KernelCounters.AT + KernelCounters.WORDS]usize`, `if comptime SystemInfo.WORDS + ... != KernelCounters.AT { @compileError }`.
- mlx0 before: "Expected aggregate member name" + cascades.
- Meaning (compiler/selfhost/sema/declarations.mlx ~300-400): constant of the aggregate's namespace, always public,
  `Type.NAME`, `Self.NAME`, bare name in the aggregate's functions; typed and evaluated in the aggregate's scope.
- Changed: syntax/parser/types/aggregate.zig (members may be `fn` or `const` declarations);
  semantic/sema.zig (AggregateConstant registry: registerAggregateConstant, aggregateConstant);
  semantic/types/aggregate.zig (constants analyzed in the member scope after the layout, registered; duplicate names
  with fields are reported); semantic/expressions/names.zig (`Type.NAME`, also through a module: the constants of a
  type named through a module are registered like its public methods).
- Kept refused, loudly: a constant that is neither a comptime integer nor a type (E5001 "Aggregate constant must be a
  comptime integer or a type") -- stage 0 carries constants in side tables, there is no symbol with storage for one.
  The closure has none.
- Known difference (an error, not silence): the self-hosted compiler evaluates integer constants before the layout so a
  field type may use one (`entries: [MAX]Entry`); mlx0 evaluates after the layout, such a field type is
  "could not be resolved". The closure has no such field.
- Tests: parser.zig "parser: constants and functions among an aggregate's members"; sema.zig "sema: a constant among an
  aggregate's members is in its namespace", "sema: an aggregate constant with storage is refused". Program a1.mlx.

### 3. A tuple part followed by a field: `sum.1.negative`  (DONE)
- Sources: compiler/selfhost/sema/comptime/evaluate.mlx:753.
- mlx0 before: lexed `1.` as the start of a float.
- Meaning (compiler/selfhost/lexer/scanner.mlx): a dot belongs to a number only before a digit (a hex digit in a hex
  literal); `.*` and `.?` can end a statement.
- Changed: syntax/lexer.zig (fractionFollows; canTerminate also for dot_asterisk, dot_question).
- Tests: lexer.zig "lexer: a tuple part's number does not take the following dot", "lexer: a dereference or an unwrap
  ends a statement"; parser.zig "parser: a tuple part is followed by a field".

### 4. One module per file  (DONE)
- Sources: compiler/selfhost/main.mlx:1 `@import("std.crash")` (std root "std/src", relative) while the compiler imports
  `../../std/bootstrap/fs.mlx` (absolute after resolution). std/src/crash.mlx imports ../bootstrap/text.mlx etc.
- mlx0 before: the same file became two modules (relative and absolute path): every type twice, every error twice
  (1757 errors instead of 1592), and would have been two copies of every function.
- Changed: modules/resolver.zig canonicalPath (absolute against the working directory; "builtin" stays),
  modules/loader.zig uses it for every import.
- Test: resolver.zig "a module reached through the standard root and through a relative import is one module".

### 5. mlx0 crashed in the call analysis  (DONE, a bug of mlx0, not a language class)
- semantic/expressions/call.zig held the parameter slice of the type pool across the analysis of an argument; the pool
  grows there (first use of a function declares it) -> use after free, segmentation fault on the compiler's sources.
  Now read again after each analysis. No test of its own (needs a reallocation at the right moment).

## Classes open (from $S/many.log after class 1-5; 1592 errors, all in analysis, steps 2/7 and 3/7)

Counts are error lines, with cascades. `python3 $S/samples.py $S/many.log 3` shows sites.

| # | class | evidence (first sites) | messages it causes |
|---|---|---|---|
| A | slice members `.length`, `.pointer` and slices as two-word values (survey section 0: mlx0 keeps a slice's length in lowering-time side tables keyed by variable NAME; reassigned slice variables silently keep the old length; tests/234) | std/bootstrap/fmt/argument.mlx:38, brix.mlx:238 (1128 `.length`, 263 `.pointer` in the closure) | 519 Unknown field + most of: 174 Comparison operands, 67 Arithmetic, 117 argument type, 105 Assigned expression, 25 Returned expression, 7 Slice bound |
| B | discard `_ = value` (40 lines in the closure) | brix.mlx:246, 263, 1023 | 136 undeclared identifier, 51 Cannot assign to const storage |
| C | atomics: `@atomicLoad(T, p, acquire)`, `@atomicStore`, `@cmpxchgStrong/Weak`, rmw; orderings are bare words | tinypage_allocator.mlx:100-103 | 70 Builtin lowering is not available, part of undeclared identifier |
| D | `&array` is a many-pointer: `const bytes: [*]u8 = &record`; address of a field through a pointer `&events.*.records` | os/linux/event.mlx:96, 122, 157 | 38 Type mismatch, 62 Address-of requires addressable storage |
| E | "Unknown type name" | std/src/demangle.mlx:237 `var tables: Tables = undefined` (Tables declared how? not looked at yet) | 37 |
| F | indexing something mlx0 does not see as indexable | std/src/turns.mlx:89 `residency[0]`, debug_allocator.mlx:183 `state.*.slots[slot]` | 36 Indexing requires..., 5 Index expression, 19 Invalid cast operands (cascade) |
| G | function pointers: `@ptrFromInt(WatchAlloc, on_alloc)(a, b, c)`, `@intFromPtr(function)`, optional function pointer called `state.*.after.?(watcher)`, call through a field `state.*.child.rawAlloc(..)` | page_allocator.mlx:30, 64, 97; debug_allocator.mlx:454, 493 | 13 Called expression is not a function, 11 @intFromPtr requires a pointer, 9 Optional unwrap |
| H | a tuple part as a value: `if fast.0 { return }` | tinypage_allocator.mlx:157, general_purpose_allocator.mlx:161 | 14 if condition must have type bool |
| I | if-expression whose branches are an integer literal and a typed integer | debug_allocator.mlx:202 `if c { 4096 } else { n * 2 }`; os/linux/socket.mlx:249 | 9 if and else branches have incompatible types |
| J | other, not looked at: 13 Compound assignment (`state.*.used += 1`, probably a cascade of E/F), 12 Bitwise operators, 12 Aggregate field initializer, 8 Unknown builtin (survey: `@frameAddress`), 6 Unknown module declaration (survey: `@import("builtin")` has no declarations in mlx0), 5 Logical not, 5 Array element, 3 comptime depends on a runtime value, 3 Logical operators, 1 Aggregate layout |

After analysis come lowering and code generation, which nothing has reached yet at this commit.

## Open questions

(none yet that cannot be taught; see "Kept refused" under class 2)

## Things seen that may change meaning silently (not yet fixed, check each)

- Slice variables (survey section 0, tests/234_slice_var_reassign_bootstrap_bug.mlx must exit 13).
- ir/lower.zig integer literal: `std.fmt.parseInt(u64, text, 0) catch 0` -- a literal mlx0 cannot parse becomes 0 silently.
- mlx0's block comments do not nest (the self-hosted lexer's do); the closure has one line with `/*` (compiler/selfhost/object/android/manifest.mlx, probably inside a string).
- LirBuilder.var_addresses is keyed by the variable's name and cleared per function: two locals of the same name in
  different blocks of one function share the entry of the later one (check whether the language forbids it).

## Log

- Round 1, commit 0a3ba4382 "mlx0: unsafe as an expression, constants among aggregate members, tuple part before a
  field, one module per file": `zig test compiler/bootstrap/main.zig` -> "All 72 tests passed."; mlx0 on
  compiler/selfhost/main.mlx: parse passes for all 158 modules, stops in step 2/7 (analyze imported modules) with 101
  errors (the limit), first error `std/bootstrap/os/linux/event.mlx:96:11: error: MLX-E4001: Type mismatch`; with the
  limit raised in the scratch build: 1592 errors.
