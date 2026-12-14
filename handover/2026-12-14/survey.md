# mlx0 parity survey (survey agent) — VERSION 1 (early, being extended)

State of this file: first pass. Sections marked (open) are still being measured.
Work files: /tmp/claude-0/s/469101752725/scratchpad/wf8/survey-work/ (closure.d, history scan logs in hist/, mlx0-nolimit = unmodified mlx0 with max_errors raised).

## 0. The one finding to read first: mlx0's slices are not values

mlx0 does not hold a slice as (pointer, length). In LIR a slice expression is the POINTER
instruction; its length lives in two lowering-time side tables in `ir/lower.zig`:
`slice_lengths: Inst -> Inst` and `var_slice_lengths: name(string) -> Inst`
(`ir/lowering/bindings.zig` lowerConst/lowerVar/lowerIdentifier, `postfix.zig` lowerSlice,
`calls.zig`, `returns.zig` ret_slice, `aggregate.zig`). A slice variable's length is whatever
instruction computed the length at the lexically last assignment the lowering saw, keyed by
the variable's NAME. So

    var s: []const u8 = ""
    if c { s = other[0..n] }      // or in a loop, or in unsafe { }
    use(s.length)                  // mlx0: not the run-time length

compiles without an error and means something else. The repository already pins this:
`tests/234_slice_var_reassign_bootstrap_bug.mlx` ("Currently fails (observed count 0, not 11)").
The compiler's sources were written around it until October; since 92859b331 (2026-10-12,
"slice lengths read, not counted") and with the canonical compiler as the only builder they no
longer are (1128 `.length`, 263 `.pointer` in the closure, most of them on slices).
Accepting `.length` in sema is therefore NOT enough: the slice model has to become a real
two-word value (the way mlx0 already treats structs/tuples: an address of 16 bytes, pointer at
0, length at 8) before mlx1 can be trusted. This is the largest single item. (open: count of
slice variables reassigned in the closure; a differential test list.)

## 1. Parse classes at 7089e95b0 (mlx0 with the limit raised: 178 errors, all in step 1)

| class | sites in the closure | mlx0 today | where it belongs |
|---|---|---|---|
| `unsafe { expr }` as an expression (argument, initializer, `return unsafe {..}`) | std/src/diagnostics.mlx:397, 817, 821 (2 each on 397/817/821); std/bootstrap/os/brix.mlx:863, 865 | `parseStatement` only (`statements.zig` parseUnsafe); `expressions/primary.zig` has no `.keyword_unsafe` arm -> E2007 | primary.zig + sema `control_flow/analyze.zig` (unsafe_block gets the type/value of its block's last expression) + `ir/lower.zig` |
| `pub const NAME: T = value` / `const` inside a struct used as a namespace | std/bootstrap/os/brix.mlx only: Status, State, and 8 more structs (153 cascading errors) + `SystemInfo.WORDS`-style constants used in array lengths and `if comptime` | `types/aggregate.zig` parseBody: only fields and fn members -> "Expected aggregate member name" | aggregate.zig (member kind), sema `types/aggregate.zig` + `expressions/names.zig` (type_values path: constant member lookup `Type.NAME`, also through a module: `brix.Status.would_block`) |
| tuple index followed by a field: `sum.1.negative` | compiler/selfhost/sema/comptime/evaluate.mlx:753 (17 cascading errors) | lexer takes `1.` as a float start | `syntax/lexer.zig` (after `.`, an integer token ends at the digits) |

## 2. Sema classes seen from history (unmodified mlx0, limit raised, run on every commit of the closure's inputs)

Until 2026-10-21 (ba8b10870, first `unsafe` expression in std/src/crash.mlx) mlx0 reached step 3
and reported sema errors; after that it stops at parse. First appearance of each message:

| first commit | message | what the source does |
|---|---|---|
| 9048c365a 10-07 | E3001 Unknown field or declaration (std/bootstrap/fs.mlx:581) + cascades E4014/E4001 | `name.length` on a slice. mlx0 has NO slice member at all in `semantic/expressions/names.zig` analyzeFieldAccess (not `.len` either) |
| 3b9a8c3f0 10-12 | E9001 Builtin lowering is not available (tinypage_allocator.mlx:100), E3001 Use of undeclared identifier (:134) | atomics: `@atomicLoad(T, p, acquire)`; the ordering is a bare word (`acquire`, `release`, `seq_cst`, ...) |
| fc6d3871d 10-12 | E4014 Slice bound must be an integer, E4001 argument type | follow-ups of `.length`/`.pointer` |
| 7088df93b 10-14 | E7001 Address-of requires addressable storage (ir/lower.mlx:2417) | (open) |
| 4f86939eb 10-18 | E4003 Invalid cast operands; E4014 compound assignment | (open) |
| b97316677 10-18 | E4001 Type mismatch (os/linux/socket.mlx:129, event.mlx) | (open) |
| ba8b10870 10-21 | parse: `unsafe { }` as expression | see 1 |

The counts cascade from `.length`, so the real class list needs a build that has `.length`; (open) a scratch build in the survey worktree is being made for that.

## 3. Known feature list the closure uses that mlx0 lacks (from reading the sources; being completed)

- `@import("builtin")` + `if comptime builtin.os == builtin.Os.brixos { ... }` (std/src/turns.mlx:50, :67; compiler/selfhost/driver/options.mlx:17; std/bootstrap/os/brix.mlx:652 `if comptime A + B != C { @compileError(..) }`). mlx0: `modules/loader.zig` loads "builtin" as a module with no AST (no declarations). The text the self-hosted compiler generates is in compiler/selfhost/driver/builtin.mlx (HEAD + os/arch/optimization_level/runtime_safety).
- `@frameAddress()` (8 uses: std/src/turns.mlx, crash) — not in `semantic/builtin.zig`.
- atomics with their spec call shapes (15 load, 19 store, 21 rmw, 9+6 cmpxchg) — names known to `semantic/builtin.zig`, arity "unconstrained", lowering E9001.
- slice `.length` / `.pointer`.
- `@import("std.crash")` in compiler/selfhost/main.mlx (resolver: std_root std/src -> std/src/crash.mlx, fine).

## 4. Dangerous (accepted, compiled differently) — MEASURED with a differential harness

Harness (use it; it is the fastest way to see a semantic gap):
  /tmp/claude-0/s/469101752725/scratchpad/wf8/survey-work/diff/run.sh NAME...   (MLX0=/path/to/mlx0 to test another build)
  compiles diff/NAME.mlx with the canonical mlx4 and with mlx0, runs both, prints same/DIFF and the two exit codes.
  All names: diff/names1.txt, diff/names2.txt (generated by gen1.py, gen2.py). 132 = trap (SIGILL), 139 = SIGSEGV, CE = compile error.

Two thirds of the closure is new since mlx0 last built it (git diff 8344fcc14..7089e95b0 over the closure:
124 files, +30,931 lines of 47,500; 39 modules are new), all of it written with the canonical compiler as
the only judge. So every row below is live in the sources, not hypothetical.

| # | what | canonical | mlx0 (unmodified) | test (diff/NAME) | in the closure |
|---|---|---|---|---|---|
| D1 | `var b = a`, `const b = a`, `b = a` for a struct or array; `var i = o.field`; `var c = p.*` | copies | ALIASES: a struct/array variable's slot holds the ADDRESS of its storage (`ir/lowering/bindings.zig` lowerVar/lowerConst store the address `lowerNode` returned; `postfix.zig` isAggregate returns addresses) | struct_copy_assign 15/55, array_copy_assign 19/99, copy_const_init, copy_assign_stmt, copy_field_read 17/77, copy_deref 19/99, copy_struct_loop 43/44, copy_array_elem 179/SIGILL, struct_in_struct_copy 177/SIGILL, struct_return_copy 15/240 | everywhere (struct values are copied all over lower.mlx, sema, the backends) |
| D2 | by-value aggregate PARAMETER while the caller's object changes through a pointer | callee sees the change (passed by address, no copy: 99) | callee has a copy (19) | copy_param_caller, copy_small_param_caller, copy_array_param | only matters where an alias exists; lower priority, but it is the reverse of D1 |
| D3 | slice variable reassigned (if / loop / through `*[]T` / shadowed / array of slices / `if` expression) | run-time (pointer, length) | length = lowering-time side table by NAME (`var_slice_lengths`) | t234 13/1, slice_reassign_if 35/33, slice_reassign_loop 15/18, slice_if_expr 53/184, slice_shadow 53/55, slice_ptr_param 5/3, slice_array_of 35/0 | 1128 `.length` + 263 `.pointer` sites |
| D4 | optional with a non-pointer payload: `?usize`, `?bool`, `?Struct` | tagged (0 / false is a value; @sizeOf(?usize) = 9, ?bool = 2) | zero IS null (`opt_usize_zero` 10/11, `opt_bool` 19/18, `opt_var_reassign` 21/11); as a struct field or in @sizeOf: E5005 | opt_* | `?String` x3 (std/bootstrap/process.mlx:34,74,81), `?bool` x2 (fs.mlx:538,552), `?Pipe` (fs.mlx:161), `?ArrayList` (fs.mlx:905), `?Describe`/`?After` fields (debug_allocator.mlx:99,100), `?debug.Describe` global (leaks.mlx:101) |
| D5 | a local redeclared in an inner block (shadowing), outer used after the block | outer | INNER (lowering's `var_addresses` is a flat name map, never popped at block end; sema's scopes are right) | shadow_block 16/66 | few: std/src/crash.mlx `own` (357/390/527), compiler/selfhost/object/elf64_dynamic.mlx `entry` (381/435..474), ir/region_loads.mlx `region` (script: survey-work/shadow.py) |
| D6 | `~x` on u8/u16/u32 | result has the type's width | 64-bit NOT, upper bits set: `~a == 0xFFFFFFFF` false | not_u32 7/0, not_u8 3/0 | 34 `~`, most on usize; narrow: sema/comptime/evaluate.mlx:66 (flags), object/elf64_dynamic.mlx:324, object/android/hash.mlx:104,263, std/src/crash.mlx:192 |
| D7 | `<<` on u8/u16/u32 that shifts bits out | truncates to the width | TRAPS (SIGILL) | shift_u8 3/132, shift_u32_out 3/132 | loud, not silent; encoders and hashes shift narrow types (object/android/hash.mlx rotations) |
| D8 | string escapes `\xHH`, `\u{..}`; unknown escape | byte / UTF-8; unknown escape is E1001 | the letter itself, silently (`ir/lir.zig` addStringLiteral knows n r t 0 \\ ") | esc_x 192/172, esc_u 65/117, esc_r | NOT used in the closure today (only inside a message, doubled) — make mlx0 refuse unknown escapes |
| D9 | `+` overflow on i32 | traps | wraps | ovf_i32_add 132/3 | only a bug would notice |
| D10 | module-level `var` (mutable global) | data/.bss | no such thing in mlx0: reads are wrong, writes fault (`global_var` 4/SIGSEGV, `global_struct` 44/8, `const_table` 60/SIGILL); typed uses fail sema ("Assigned expression does not match target type") | global_var, global_struct, const_table | 125 module-level `var` in 18 modules (0 at 8344fcc14): std/src/crash.mlx 39, ir/region_loads.mlx 22, std/src/leaks.mlx 14, std/src/diagnostics.mlx 10, diagnostic.mlx 6, backend/x86_64/encoder.mlx 6, ... |

Same in both (measured, no action): evaluation order of arguments, binary operands, `a[i()] = j()`, `a[i()] += j()`, struct
literal fields in source order, `&&`/`||` short circuit (order_*); operator precedence (same table: compiler/selfhost/parser/expression.mlx
bindingPower vs syntax/parser/operators.zig); match ranges half-open, match as expression; for ranges/arrays/pointer capture;
signed division and remainder (truncating); unsigned compare; u8/u32/usize `+ - *` overflow traps at the type's width; `@intCast`
narrowing (no trap in either: 300 -> 44); `@bitCast`; sign extension of narrow signed loads; struct layout (sizes, sizes2);
index out of bounds traps; multi-return tuples of 2 and 3; function pointers; anytype functions; many arguments (9).
Rejected by both: implicit widening (`const w: u64 = some_u32`), `p.x` through a pointer without `.*`, `catch`, struct field defaults.
