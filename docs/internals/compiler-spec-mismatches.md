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

## OPS-1: saturating `+| -| *| <<|` on 64-bit integers wrap at run time

Rule (operators.xml, Arithmetic and ComptimeAndSafety): "saturating gives
the type's bound on the side of the exact result", and "All operator
semantics are identical at comptime and runtime".

    fn id(x: u64) -> u64 { return x }
    fn main() -> u8 {
        const a = id(0xffffffffffffffff) +| id(1)
        if a == 0 { return 1 }
        if a == 0xffffffffffffffff { return 13 }
        return 2
    }

mlx4: exits 1, the wrapped value. The same holds for u64 `1 -| 2`
(0xffffffffffffffff), u64 `2^32 *| 2^32` (0), usize `2^63 <<| 1` (0) and
i64 `max +| 1` (negative). With operands known at compile time
(`const a: u64 = 0xffffffffffffffff; a +| 1`) the result saturates, so
compile time and run time differ.

Where: compiler/selfhost/ir/lower.mlx, `emitArithmeticPolicy`. It returns
before it looks at the policy for every type of 64 bits or more:

    if !isIntegerKind(builder, type_id) || bits >= 64 { return raw }

`lowerShiftOperator` sends `<<|` and `<<%|` through the same function
(`shifted = emitArithmeticPolicy(builder, lexer.Kind.plus_pipe,
lir.Opcode.shl, lhs, count, type_id)`), so they wrap too.

Change: let 64-bit integers go on to an overflow flag (keep the early
return for non-integers and for the wide types above 64 bits, lowered
elsewhere). Unsigned: add when `raw < lhs`, sub when `lhs < rhs` (the
existing compare), mul with `wrappedProduct(..., false)`, shl with the
existing `shiftedOut`. Signed: add when `((lhs ^ raw) & (rhs ^ raw)) < 0`,
sub when `((lhs ^ rhs) & (lhs ^ raw)) < 0`, shl with `shiftedOut` using an
arithmetic shift back, mul as in OPS-5 below. The bound: unsigned the
maximum (0 for sub); signed `max ^ (side >> 63)`, as `checkSignedResult`
already computes it. `selectInteger` is unchanged.
