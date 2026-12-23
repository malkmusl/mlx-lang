# Where mlx4 and the language specification disagree

The places where `mlx-out/bin/compiler/mlx4` (compiler/selfhost) does not
do what spec/00-language says, found by compiling the smallest program
each rule accepts and refuses and running it. Each section names the
rule, a program that shows the difference, what mlx4 does with it, and
the place in compiler/selfhost where the change belongs. Where the spec
was the side that was wrong or silent, its text was changed instead and
the section says so.

A section is removed when the compiler is fixed, together with the
test that then holds the rule.

Build and run a program the way the tests are built:

    mlx-out/bin/compiler/mlx4 --quiet p.mlx -o p && ./p; echo $?

The programs below exit 13 when the compiler follows the rule.

## CF-1: `match` is never checked for exhaustiveness

Rule (control-flow.xml, Match: `exhaustiveEnums="true"
exhaustiveTaggedUnions="true" integerRequiresElseUnlessProvenComplete="true"`;
aggregates.xml: "Match on a non-exhaustive enum requires else";
control-flow.xml ValueRequired: every reachable path of a function with a
result returns).

    const C = enum(u8) { a b c }
    fn pick(e: C) -> u8 {
        return match e {
            .a => 1
            .b => 13
        }
    }
    fn main() -> u8 { return pick(C.c) }

mlx4: compiles, and `pick(C.c)` returns 0: no arm matched and the
result slot was never written. Also accepted: a `u8` match over `0..5`
and `5..8` with no `else`; a statement match on a tagged union that
misses a variant (the match is skipped); a `-> u8` function that ends
in a statement match whose arms all return but that misses `.c` (it
returns 0, so the missing-return rule is not enforced through such a
match); and tests/84_match_non_exhaustive.mlx and
tests/98_nonexhaustive_enum_requires_else.mlx, which must be refused
with MLX-E4005 (docs/guide/11-diagnostics.md) and which mlx0 does refuse.

Where: there is no exhaustiveness check in compiler/selfhost.
sema/control_flow.mlx, the `ast.Tag.match_statement` branch, checks each
arm's pattern (`declarations.matchPattern`) and sets `all_return` from
the arms alone; sema/declarations.mlx types the match expression the
same way. diagnostic.mlx's `Code` has no 4005. ir/lower.mlx `lowerMatch`
then ends with `if !has_else { lir.addInst(builder.*.lir,
lir.branch(end_block)) }` and loads the result slot that no arm wrote.
mlx0 has the check to follow:
compiler/bootstrap/semantic/control_flow/match.zig (`match is not
exhaustive; add an else arm`, MLX-E4005, with the members named or
matched by value).

Change: add `non_exhaustive_match = 4005` to `diagnostic.Code`; in both
sema places refuse a match without `else` whose subject is an
exhaustive enum or tagged union and whose arms miss a member, any
match on a nonexhaustive enum without `else`, and an integer or bool
match without `else` unless its ranges cover the type. Count a
statement match as returning only when it is also exhaustive. Then
make `lowerMatch`'s fall-through a trap instead of the load, so a
value forged with `@enumFromInt` (UNS-1) traps instead of reading the
unwritten slot.

## OPS-2: checked `+ - *` and unary `-` of 64-bit integers never trap

Rule (operators.xml, Arithmetic): checked `+ - *` and unary `-` overflow
"at every width" and "A runtime overflow traps in safe modes";
memory-model.xml Overflow `safe="trap"`.

    fn id(x: u64) -> u64 { return x }
    fn main() -> u8 {
        const a = id(0xffffffffffffffff) + id(1)
        if a == 0 { return 7 }
        return 13
    }

mlx4: exits 7 (wrapped, no trap), in a build where the same overflow
of an i32 traps. Likewise i64 `max + 1`, u64 `2^32 * 2^32`, u64 `1 - 2`
and `-(i64 min)`; u128 `0 - 1` does not trap either. This was left on
purpose (commit 380864f5a: "64-bit arithmetic is unchanged: it is not
checked at all and wraps"; docs/reference/memory-and-concurrency.md).

Spec: the spec now says so, as an exception to be removed
(operators.xml Arithmetic, rule `WideRuntimeUnchecked`, and
memory-model.xml Overflow `wideRuntime`). tests/684_wide_checked_wraps_runtime.mlx
holds the wrapping until then.

Status: the check exists behind an option, and the default is unchanged
until its cost is accepted.

    mlx4 --wide-overflow=wrap     (the default: as above)
    mlx4 --wide-overflow=trap     64-bit + - *, their assignment forms and
                                  unary - trap as the narrower ones do,
                                  under the same safety rules; signed / of
                                  the smallest value by -1 traps too
                                  instead of the processor's divide fault
                                  (its % still faults: OPS-4)
    mlx4 --wide-overflow=report   an overflow calls the program's
                                  mlxOverflowReport with its place and the
                                  arithmetic goes on wrapped

x86_64 only (the option is refused for other targets). Integers of 65 to
128 bits are checked in the same two modes: the lowering works the
overflow out of the operands and the result as a word of 1 or 0
(compiler/selfhost/ir/lowering/wide.mlx `overflow`) and subtracts it from
0 as a checked 64-bit subtraction, so the trap, the report and the place
are the 64-bit ones' (lower.mlx `emitWideOverflow`). A u128's sum and
difference are checked by the carry out of their top word instead: the
two operations on the top word are the checked 64-bit ones (`carried`).
The product of two words widened without a sign into 128 bits is not
checked, it always fits; a `const` bound to such a word reads as one.
Their signed / of the smallest value by -1 is checked in report mode too
(their division is the compiler's own loop and does not fault).
`+% -% *%` never check. Indexing a many-pointer
(`p[i]`, `p + i`) is address arithmetic and is not checked in any mode.

The code: the operation itself, then `jo` (signed) or `jc` (unsigned) to
a block at the function's end (compiler/selfhost/backend/x86_64/codegen:
arithmetic.mlx, state.mlx `flushTrapSites`); the block is `ud1` with the
reason (encoder.mlx `emitTrapReason`), and its line is the operation's,
so std.crash's report and the kernel's say "integer overflow" with the
function, file and line (the narrower integers' traps carry the reason
too). (An unsigned product with a constant written as a comparison of
the other factor with the largest that fits, before a shift or lea, was
tried and cost twice the instructions of the flags' way in the compiler
compiling itself: the branch in the middle of the block costs more than
the one-operand mul.) In report mode
the block calls a thunk that keeps the flags, every register and the
floating-point state (state.mlx `emitOverflowThunk`); std.crash has the
programs' mlxOverflowReport, projects/brix/kernel/overflow.mlx the
kernel's: each place once, no lock, no memory, one report at a time.

Checks that cannot fire are taken out (compiler/selfhost/ir/
proven_checks.mlx: known bits of the operands, a value under its own
test, a counter in memory stepped under its test); without --quiet the
compiler says how many it made and how many it proved.

Tests: tests/791_wide_overflow_runtime.mlx,
tests/793_wider_overflow_runtime.mlx (u128, i128, u100, i72) and
tests/792_wide_overflow_proven_runtime.mlx with tests/run_wide_overflow.sh
(every case traps in trap mode at -O0 to -O3 and goes on in the default;
each proof next to a neighbour that still traps), tools/check_overflow_report.sh
(the report's text; report mode says each place once and goes on).
tests/684_wide_checked_wraps_runtime.mlx holds the default.

To make trap the default: write `+%` and `*%` where code relies on
wrapping (the tree's own tests name the places when built with
--wide-overflow=report), then remove the spec's exception and turn
tests/684 into a test of the traps.

## OPS-3: a run-time left shift that loses bits is not checked

Rule (operators.xml, Shifts, ResultPolicy, Checked): "Left shift is
checked for value loss in comptime and safe modes", and ComptimeAndSafety:
identical at comptime and run time.

    fn id(x: u8) -> u8 { return x }
    fn main() -> u8 {
        const a = id(0x81) << id(1)
        if a == 2 { return 7 }
        return 13
    }

mlx4: exits 7: 0x102 is cut to 2, no trap. The same for i8 `64 << 1`
(-128) and u64 `0x8000000000000001 << 1` (2). With a constant operand
(`const K: u8 = 0x81`, `K << 1`) the shift is refused with "MLX-E4013:
this left shift loses bits of its type at compile time". The tree itself
counts a lost bit as a failed check (object/elf64_dynamic.mlx: "a shift
that loses bits is a failed check"; object/android/hash.mlx: mlx0 "traps
when a left shift drops set bits"), so the compiler is the side that is
wrong.

Where: compiler/selfhost/ir/lower.mlx, `lowerShiftOperator`. Its only
safety check is on the count (`const invalid = emitComparison(builder,
lir.CmpPredicate.uge, count, width_value)`); then
`if !shifts_right && width < 64 { shifted = wrapInteger(builder, shifted, type_id) }`
cuts the result, and at 64 bits nothing is done.

Change: for the plain `<<` only (not `<<%`, `<<|`, `<<%|` or the
combined forms) and under `runtimeSafety`: below 64 bits,
`emitTrapIf(shifted != extendedAs(shifted, type_id))` before
`wrapInteger`; at 64 bits, `emitTrapIf(shiftedOut(builder, lhs, count,
shifted, type_id))`, shifting back arithmetically for a signed type (which
also catches a change of sign). Make sure `<<=` reaches the same path. Run
the tree's tests first: code written for mlx4 may rely on `<<` dropping
bits and needs `<<%` or a mask.

## AGG-1: enum member values are not checked against the backing type or for repeats

Rule (aggregates.xml, Enum `duplicateValues="forbidden"`, and the
representation equals the explicit backing integer's; comptime.xml: a
constant that does not fit its declared type is MLX-E4001, "Nothing
wraps around").

    const C = enum(u8) { a = 1 b = 1 }
    fn pick(e: C) -> u8 {
        return match e {
            .a => 7
            .b => 13
        }
    }
    fn main() -> u8 { return pick(C.b) }

mlx4: compiles and exits 7: `C.b` takes the `.a` arm. Also accepted:
`enum(u8) { a = 255 b }`, where `@intFromEnum(C.b)` is 0 (256 cut to
the u8 backing), and `enum(u8) { a = 300 }`. All three must be refused.

Where: the member loop of an enum or error set, in
compiler/selfhost/sema/declarations.mlx (`var next_value: usize = ...`,
`member_value = @bitCast(usize, explicit.integer)`,
`next_value = member_value + 1`) and the same loop in
compiler/selfhost/sema/types/resolve.mlx (`member_value =
parseUnsigned(...)`, `next_value = member_value + 1`). Neither compares
the value with the backing type's range or with the members before it.

Change: in both loops, for enums and error sets alike, check each value,
explicit or implicit (the previous one plus 1), against the backing
type's range, as a signed value for a signed backing type (not the
`@bitCast` usize); refuse one outside it with MLX-E4001, including the
implicit successor of the maximum. Compare it with the members already
stored (the fields from `fields_start`, their `.offset`) and refuse a
repeat with MLX-E4007, the DuplicateEnumValue code spec/02-compiler's
codes.xml already has (a `Code` entry `duplicate_enum_value = 4007`).
tests/99_enum_duplicate_value.mlx already holds the duplicate rule (mlx0
refuses it with MLX-E4007; mlx4 compiles it).

## UNS-1: `@enumFromInt` is not checked

Rule (types.xml, Conversions, `EnumFromIntChecked`, written down with
this finding; before it the spec only said that unchecked enum
construction needs unsafe, unsafe.xml RequiredFor, and that ordinary
enums "remain closed and exhaustively validated", aggregates.xml).

    const C = enum(u8) { a b }
    fn id(x: u8) -> u8 { return x }
    fn main() -> u8 {
        const c = @enumFromInt(C, id(7))
        return match c {
            .a => 1
            .b => 13
        }
    }

mlx4: compiles and exits 0: no arm matches (with CF-1, the result slot
is never written). `@enumFromInt(C, 7)` with a constant 7 compiles too,
outside unsafe.

Where: the builtin's typing among the casts in
compiler/selfhost/sema/builtins/analyze.mlx (`Kind.enumFromInt`) and
its lowering in ir/lower.mlx, neither of which looks at the members.
sema/unsafe_boundary.mlx `report` refuses only `ptrCast` and
`ptrFromInt` outside unsafe, and should stay so: the tree has some 32
uses of `@enumFromInt` outside tests/, nearly all outside unsafe.

Change: for an exhaustive enum, refuse a compile-time operand that names
no member with MLX-E4006 (InvalidEnumValue in codes.xml; a `Code`
entry `invalid_enum_value = 4006`), as `@intCast` refuses its own with
MLX-E4002, and for a run-time one
emit a membership check under `runtimeSafety` (a range compare when the
member values are contiguous, else a compare with each) that traps.
Leave nonexhaustive enums unchecked.

## SPEC-1: `catch`, `orelse` and the if and match captures

The spec described them as part of the language (errors.xml ErrorUnion
and Catch, types.xml Optionals `fallback="orelse"`, control-flow.xml If
`optionalCapture`/`errorCapture`, grammar.ebnf `capture`,
`error_capture` and the `.IDENT(capture_item...)` pattern); mlx4 has
none of them: `h() catch 9` and `get() orelse 13` are "MLX-E3001:
unknown name" (lexer/keywords.mlx `classify` knows neither word),
`if get(true) |v| {` is MLX-E2001 (the condition's expression parser
takes `|` as bitwise or), `else |e|` is not parsed, and `.data(x) =>`
is "unknown name `x`". docs/guide/07-errors.md teaches only `try` and
return propagation.

Spec: the spec was the side ahead of the language. errors.xml, types.xml,
control-flow.xml (If, Captures) and grammar.ebnf now mark these as
planned and not part of the language yet.

Left in the compiler: compiler/selfhost/parser/syntax.mlx `parseIf`
still has a capture skip that can never run and would throw the name
away if it did:

    if state_module.Parser.accept(parser, Kind.pipe) {
        while !state_module.Parser.check(parser, Kind.pipe) && !state_module.Parser.isAtEnd(parser) { state_module.Parser.advance(parser) }
        state_module.Parser.expect(parser, Kind.pipe)

Change: delete it, or make it an MLX-E2001 "captures are not supported
yet", so that a binding is never silently dropped if the expression
parser ever stops at `|`.

## LEX-1: `\u{...}` escapes are not checked to be Unicode scalars; malformed character and number literals

Rule (lexical.xml): `\u{H..H}` is "a Unicode scalar", character literals
are "Unicode scalar values only", underscores in numbers are "allowed
between digits"; comptime.xml: the length of a literal counts the bytes
its escapes produce.

    const S = "\u{110000}"
    fn main() -> u8 {
        var buf: [S.length]u8 = undefined
        var n: usize = buf.length
        var s: []const u8 = S
        if n != s.length { return @intCast(u8, n * 10 + s.length) }
        return 13
    }

mlx4: exits 43: the compile-time length of `S` is 4 while its bytes are 3
(U+FFFD). Also accepted: `"\u{D800}"` (emitted as ED A0 80, a surrogate,
not UTF-8), `'\u{110000}'` (the value 0x110000), `''` (0), `'ab'` (equal
to `'a'`), and the numbers `1__0`, `10_` and `0x_10`.

Where: compiler/selfhost/lexer/scanner.mlx `skipEscape` takes any one
to six hex digits; the character-literal scan takes any length;
`scanNumberInto` takes `_` anywhere. Downstream,
sema/comptime/evaluate.mlx `stringLength` counts 4 bytes above 0xFFFF
(`else { count += 4 }`) while ir/lir.mlx `appendUtf8` writes U+FFFD
past 0x10FFFF (`const scalar = if given > 1114111 { 65533 } else { given }`),
and `characterValue` makes a short literal 0 (`if length < 3 { return 0 }`).

Change: in `skipEscape`, decode the hex and refuse (MLX-E1001) a value
above 0x10FFFF or in D800..DFFF, so string literals, character literals
and the evaluator all inherit it; require exactly one scalar or escape
in a character literal; in `scanNumberInto` refuse `_` without a digit
on both sides. `appendUtf8`'s U+FFFD can then go, so that it and
`stringLength` cannot drift apart again.

## OPS-4: i64 minimum `%` -1 faults at run time; at compile time it is 0

Rule (operators.xml): `%` is checked, and its overflow rule names only
`+ - *`, unary `-` and `/`; the exact result of `MIN % -1` is 0, in
range. ComptimeAndSafety: identical at comptime and run time.

    fn id(x: i64) -> i64 { return x }
    fn main() -> u8 {
        const r = id(-9223372036854775807 - 1) % id(-1)
        if r == 0 { return 13 }
        return 1
    }

mlx4 on x86_64: dies with SIGFPE (status 136). The same expression with
constants is 0 (exits 13); i32 is correct, its value being in a 64-bit
register.

Where: compiler/selfhost/backend/x86_64/codegen/arithmetic.mlx
`emitDivision`: `cqo` and a signed `idiv`, which faults on
INT64_MIN / -1 even when only the remainder is wanted. AArch64's
SDIV/MSUB gives 0 and needs nothing.

Change: for a signed 64-bit remainder (`%` and `%=`) whose divisor is
not a constant other than -1, compare the divisor with -1 and use 1 in
its place (x % 1 == 0 == x % -1), or give 0 without the `idiv`. Signed
`/` of MIN by -1 at 64 bits faults the same way: a trap, but not the
uniform one; it belongs with OPS-2's check.

## ERR-1: an unhandled error union is MLX-E4001, not MLX-E4008 or MLX-E4009

Rule (errors.xml): "A complete expression statement whose value has
error-union type is compile error MLX-E4008", and "`_ =
error_union_expression` is compile error MLX-E4009"
(spec/02-compiler/diagnostics/codes.xml: UnhandledErrorUnion,
InvalidDiscardedError).

    fn f() -> !u8 { return 1 }
    fn main() -> u8 {
        f()
        return 13
    }

mlx4: refused, but as "MLX-E4001: error union value must be handled";
`_ = f()` gets the same. `@discardError(f())` is accepted, as it must
be. Only the code differs.

Where: compiler/selfhost/diagnostic.mlx `Code` has no 4008 or 4009;
sema/control_flow.mlx reports both forms with `reportAt(source, path,
tokens, node, "error union value must be handled")`, which uses
`type_mismatch`.

Change: add `unhandled_error_union = 4008` and
`discarded_error_union = 4009` to `diagnostic.Code`, and report the
statement form and the `_ =` form with `reportCodeAt` under each. mlx0
uses MLX-E4008 for these and also for `try` outside an error-capable
function (compiler/bootstrap/semantic/expressions/prefix.zig), which
docs/guide/07-errors.md and the guide/11 table follow
(tests/36_try_requires_error_function.mlx); mlx4 reports that case as
MLX-E4001 "return value does not match function type". Which code the
`try` case gets is the compiler owner's choice; the guide follows mlx0
until then.

## OWN-1: assigning over an initialized value that has deinit loses it

Rule (ownership.xml, LocalStateMachine, `NoOverwriteOfInitialized`,
written down with this finding; before it the spec said how a Moved
local is reinitialized and that an initialized local is "deinitialized
exactly once", but nothing about assigning to an Initialized one):
assigning to an Initialized local, owned parameter or field of one whose
type has automatic deinitialization is MLX-E6010
(OverwriteOfInitializedValue in spec/02-compiler's codes.xml; the rule
was written down as MLX-E6007, which mlx4 gives a borrow that escapes,
and MLX-E6009 is the thread plan's).

    var trace: u64 = 0
    fn note(d: u64) -> void { trace = trace * 10 + d }
    const R = @noncopy(struct) {
        id: u64
        fn deinit(self: *Self) -> void { note(self.*.id) }
    }
    fn make(id: u64) -> R { return R.{ .id = id } }
    fn main() -> u8 {
        {
            var a = make(4)
            a = make(5)
        }
        if trace != 45 { return @intCast(u8, trace % 256) }
        return 13
    }

mlx4: compiles and exits 5: only `deinit(5)` ran; resource 4 was dropped
without its deinit. Under the rule, `a = make(5)` is refused (and
`var old = @move(a)` before it makes it valid, with both deinits run).

Where: the ownership checks of compiler/selfhost/sema (the Moved-state
tracking that reports use after move, MLX-E6001) do not look at an
assignment's target state.

Change: where an assignment to a local, parameter or field path is
checked, refuse it with MLX-E6010 when the target
is Initialized and its type has a `deinit` (or contains a field that
does). Places reached through a pointer stay unchecked.

## TYPE-1: a run-time `@intCast` that does not fit truncates silently

Rule (types.xml, Conversions, `IntCastChecked`, written down with this
finding; before it only the compile-time case was normative, comptime.xml:
"@intCast(T, x) of an x known at compile time that T does not hold is
MLX-E4002", while docs/guide/08-comptime-and-generics.md calls @intCast
a "range-checked integer conversion" and unsafe.xml counts "checked
casts" as safe): a run-time value that T does not hold traps in safe
modes.

    fn id(x: u32) -> u32 { return x }
    fn main() -> u8 {
        const a = @intCast(u8, id(300))
        if a == 44 { return 7 }
        return 13
    }

mlx4: exits 7: 300 is cut to 44 without a trap. `@intCast(u32, id(-1))`
(an i32) gives 0xffffffff. With a constant operand both are refused with
MLX-E4002, as the rule says.

Where: compiler/selfhost/ir/lower.mlx, the builtin lowering: the
compile-time check is there (`if kind == builtins.Kind.intCast &&
node.rhs == 2 { const known = lowerComptimeValue(builder, node_index)`),
and the run-time value goes through the group of casts
(`kind == builtins.Kind.ptrCast || kind == builtins.Kind.ptrFromInt ||
kind == builtins.Kind.intCast || ...`) without a check.

Change: under `runtimeSafety`, for a narrowing compare the value with
`extendedAs(value, T)` and `emitTrapIf` when they differ; from signed to
unsigned also trap on a negative value, and from unsigned to a signed T
of the same or smaller width on a value above T's maximum. Run the
tree's tests first: callers may rely on the truncation and need a mask
before the cast.

## CF-2: arms after `else` and duplicate arms are accepted and ignored

Rule (control-flow.xml, Match, `NoUnreachableArm`, written down with
this finding; the spec was silent): `else` is the last arm and there is
one; an arm wholly covered by the arms before it is MLX-E4005, as are an
arm after `else` and a second `else`.

    fn id(x: u8) -> u8 { return x }
    fn main() -> u8 {
        return match id(3) {
            1 => 1
            else => 13
            3 => 7
        }
    }

mlx4: compiles and exits 13: the `3 => 7` arm after `else` is dropped
without a word. `match id(3) { 3 => 13  3 => 7  else => 1 }` compiles
too, its second `3` arm never reachable. Under the rule both are
refused. (Exits 13 either way: the program shows the dropped arm, not a
wrong result.)

Where: compiler/selfhost/ir/lower.mlx `lowerMatch` stops at the `else`
arm (`has_else = true`, then `break`), so later arms are never lowered;
sema (sema/control_flow.mlx, the `ast.Tag.match_statement` branch, and
the match expression in sema/declarations.mlx) checks each arm's pattern
on its own and never against the arms before it. mlx0 refuses a second
`else` (compiler/bootstrap/semantic/control_flow/match.zig).

Change: in the same sema pass as the CF-1 exhaustiveness check, refuse
an arm after `else`, a second `else`, and an arm whose value, member or
range the earlier arms already cover, with MLX-E4005.

## OPS-5: the 64-bit signed multiply check must not divide MIN by -1

Not a mismatch today, a trap for the OPS-1 and OPS-2 changes:
compiler/selfhost/ir/lower.mlx `wrappedProduct` finds a lost product by
dividing it by `lhs` (`const quotient = lir.addInst(builder.*.lir,
lir.binary(if signed { lir.Opcode.div } else { lir.Opcode.udiv }, ...))`,
with 1 in place of a zero `lhs`). It runs only for widths 33 to 63 now,
where `-1 * min` fits the register. Extended to 64 bits as OPS-1 and
OPS-2 propose, `lhs = -1` and `rhs = i64 min` give `raw = MIN`, and
`MIN / -1` faults on x86_64 (OPS-4's `idiv`).

    fn id(x: i64) -> i64 { return x }
    fn main() -> u8 {
        const r = id(-1) * id(-9223372036854775807 - 1)
        if r < 0 { return 7 }
        return 13
    }

mlx4 today: exits 7 (the product wraps to MIN; tests/684 holds the
wrapping of checked 64-bit `*`, OPS-2). With the 64-bit check it must
overflow (trap for `*`, saturate to the maximum for `*|`), not fault.

Change, when extending to 64 bits: for signed, divide by 1 where `lhs`
is -1 as well as where it is 0, and OR `(lhs == -1 && rhs == MIN)` into
the overflow flag.
