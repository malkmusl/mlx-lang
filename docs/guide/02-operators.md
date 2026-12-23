# Operators

**Source tests:** `68_div_rem_runtime.mlx`, `69_bit_shift_runtime.mlx`,
`70_compound_assignment_runtime.mlx`, `71_shift_combine_runtime.mlx`,
`72_logical_short_circuit_runtime.mlx`, `73_prefix_operators_runtime.mlx`,
`89_checked_overflow_comptime.mlx`, `91_wrapping_saturating_runtime.mlx`,
`92_saturating_shift_runtime.mlx`, `93_checked_overflow_runtime.mlx`,
`94_wrapping_shift_count_runtime.mlx`, `113_signed_integer_runtime.mlx`,
`359_signed_wrapping_runtime.mlx`, `524_narrow_overflow_runtime.mlx`,
`684_wide_checked_traps_runtime.mlx`, `791_wide_overflow_runtime.mlx`,
`114_unsigned_comparison_runtime.mlx`, `183_float_exponent_runtime.mlx`,
`184_signed_right_shift_runtime.mlx`, `203_immediate_alu_gep_runtime.mlx`,
`207_popcount_runtime.mlx`, `322_float_literal_arithmetic_runtime.mlx`,
`324_float_rounding_runtime.mlx`

## Arithmetic, division and remainder

```mlx
// Tests integer division and remainder by evaluating 48 / 5 + 48 % 5 = 12.
pub fn main() u8 {
    return 48 / 5 + 48 % 5
}
```

(`tests/68_div_rem_runtime.mlx` → 12)

## Bitwise and shift

```mlx
// Tests left shift and bitwise OR by evaluating (5 << 2) | 3 = 23.
pub fn main() u8 {
    return 5 << 2 | 3
}
```

(`tests/69_bit_shift_runtime.mlx` → 23)

Prefix `~` (bitwise not), unary `-`, and `!` (logical not) are also
available:

```mlx
fn main() u8 {
    var value: u8 = 5
    const pointer = &value
    const changed: u8 = ~pointer.*
    if !false {
        return 0 - changed
    }
    return 1
}
```

(`tests/73_prefix_operators_runtime.mlx`)

## Compound assignment

Every binary operator has a compound-assignment form (`<<=`, `|=`, `+=`, …):

```mlx
// Tests compound shift and OR assignments by transforming 3 into 13.
pub fn main() u8 {
    var value: u8 = 3
    value <<= 2
    value |= 1
    return value
}
```

(`tests/70_compound_assignment_runtime.mlx` → 13)

## Shift-combine operators

Mlx composes a shift with a following bitwise operator into a single
operator, e.g. `|<<` (shift left, then OR into the result) and `<<|`
(saturating shift left):

```mlx
// Tests the combined shift operator |<< by evaluating 3 |<< 2 and returning 15.
pub fn main() u8 {
    return 3 |<< 2
}
```

(`tests/71_shift_combine_runtime.mlx` → 15, i.e. `(3 << 2) | 3`)

## Shift counts and signed shifts

`<<%` is a *wrapping-shift-count* left shift: unlike plain `<<`, a shift
amount that would exceed the type's bit width doesn't trap — the amount
itself wraps modulo the bit width first:

```mlx
fn main() u8 {
    const value: u7 = 1
    return @intCast(u8, value <<% 8)   // shift amount 8 wraps to 8 % 7 = 1
}
```

(`tests/94_wrapping_shift_count_runtime.mlx`)

`>>` on a signed integer is an arithmetic (sign-extending) shift — the
vacated high bits are filled with copies of the sign bit rather than
zeros, so shifting a negative number right keeps it negative:

```mlx
fn shifted(value: i64, amount: u8) -> i64 {
    return value >> amount
}

pub fn main() -> u8 {
    if shifted(-8, 2) != -2 { return 1 }   // -8 >> 2 == -2, not a huge positive number
    return 13
}
```

(`tests/184_signed_right_shift_runtime.mlx`)

## Signed vs. unsigned semantics

Division, remainder, and comparison all respect signedness. Signed division
truncates toward zero, and the sign of a negative dividend's remainder
follows the dividend:

```mlx
fn main() u8 {
    var lhs: i8 = -7
    var rhs: i8 = 2
    const quotient = lhs / rhs     // -3 (truncated toward zero, not -4)
    const remainder = lhs % rhs    // -1
    if quotient == -3 && remainder == -1 && lhs < rhs {
        return 13
    }
    return 1
}
```

(`tests/113_signed_integer_runtime.mlx`)

An unsigned comparison never reinterprets its operands as signed — a `u64`
value whose top bit is set still compares correctly as a large positive
number, not as a negative one:

```mlx
fn main() u8 {
    var large: u64 = 9223372036854775808   // 2^63: negative if compared as i64
    var small: u64 = 1
    if large > small {
        return 13
    }
    return 1
}
```

(`tests/114_unsigned_comparison_runtime.mlx`)

## Integer literals beside typed values

An integer literal, and an integer worked out of literals, has no type of
its own: beside a typed value, as an argument, in a branch or as a pattern
of a `match` it is a value of the type found there. One that type does not
hold is MLX-E4001 at its place: `k + (-5)` and `k == -5` with a `u32` k
(`k - 5` is what is meant), `level == 300` with a `u8`, `if on { 300 }
else { 1 }` given to a `u8`. A negative mask is the case to know: `~7` is
-8, so `address & ~7` with a `usize` does not compile, and `address &
~@intCast(usize, 7)` is the mask
(`tests/896_integer_literal_typed_runtime.mlx`,
`tests/support/literal_values_invalid`).

In a `@bitCast` a literal is an integer of the result's width, so
`@bitCast(u32, -1)` is `0xffffffff` and `@bitCast(i8, 255)` is -1. A float
literal is an `f64` there: `@bitCast(u32, 0.1)` does not compile, and
`@bitCast(u32, @floatCast(f32, 0.1))` says whose bits are meant.

## Float negation

`-x` on an `f32` or `f64` flips the sign bit, as IEEE 754 negation does:
`-(0.0)` is `-0.0` (equal to `0.0`, its bit pattern `0x80000000`), and
`-(-0.0)` is `+0.0`; it is not `0.0 - x`, which would turn both zeros
into `+0.0` (`tests/435_float_negative_zero_runtime.mlx`).

## Float literals

Float literals accept a decimal exponent suffix (`e`/`E`, with an optional
sign), and convert correctly between `f32`/`f64`:

```mlx
pub fn main() -> u8 {
    if 1.25e2 != 125.0 { return 1 }
    if 125e-2 != 1.25 { return 2 }
    if 2E+3 != 2000.0 { return 3 }
    if 5e-1 != 0.5 { return 4 }
    if @bitCast(u64, @floatCast(f64, 1e0)) != 4607182418800017408 { return 5 }
    if @floatCast(f32, 1.25e0) != @floatCast(f32, 1.25) { return 6 }
    return 13
}
```

(`tests/183_float_exponent_runtime.mlx`; `@bitCast` reinterprets a value's
bits as another same-size type, `@floatCast` converts between float widths)

Unary minus negates floats as floats, including literals whose type comes
from their context (`@intFromFloat(i64, -2.25)` is `-2`)
(`tests/261_float_negation_context_runtime.mlx`).

A float literal that meets an `f32` becomes an `f32` value, with no
`@floatCast` needed: a typed binding (`const rate: f32 = 120.0`), an
assignment, an argument for an `f32` parameter (also through a function
pointer), a returned value, a structure field, and the other operand of
arithmetic or a comparison with an `f32`
(`tests/267_f32_literal_runtime.mlx`); also a branch of an `if` or an arm
of a `match` whose other branch is an `f32` (`if on { 1.0 } else { level
}`), and an element of a tuple given where a tuple with an `f32` there is
wanted (`tests/788_float_literal_branch_runtime.mlx`, on x86_64 and
AArch64).

An integer literal may stand where a float is wanted, in all of those
places, and is that float: `const x: f32 = 3` is 3.0, `r + 1` with an `f32`
r adds 1.0, `d == 0` compares with 0.0. So is an integer worked out of
literals (`2 * N + 1` with `const N = 3`). It has to be exact: 16777217 is
no `f32` (one has 24 bits of precision), 9007199254740993 no `f64`, and
giving either to one is MLX-E4001; `16777217.0` and `@floatFromInt(f32,
n)` round. An integer that is no literal, `var i = 3` or a `u32`, never
becomes a float by itself
(`tests/895_integer_literal_float_runtime.mlx`,
`tests/support/literal_values_invalid`).

A float literal is the `f64` nearest to its decimal value, a tie going to
the even one, as `strtod` reads it: `1.7976931348623157e308` is the
largest `f64`, `5e-324` the smallest above zero, and digits past the
seventeenth still decide where the value rounds. The compiler works the
value out exactly: one rounded multiplication or division when the digits
and the power of ten are both exact in an `f64`, else with big integers.
`@floatFromInt` and `@intFromFloat` take a `u64` (or `usize`) as one from
2^63 on too: the largest `u64` becomes `18446744073709551616.0`, and
`@intFromFloat(u64, x)` of an `x` from 2^63 on keeps its value
(`tests/317_float_large_runtime.mlx`, on x86_64 and AArch64).

Arithmetic on float literals alone is float arithmetic, worked out in
`f64` and narrowed when the result is an `f32`: `const SCALE: f64 = 1.0 /
255.0` is the `f64` nearest to 1/255, `const HALF: f32 = 1.0 / 2.0` is
0.5, `0.1 + 0.2` is `0.30000000000000004` as in any IEEE double
arithmetic. So a constant can be written as the fraction it is instead of
its digits (`tests/322_float_literal_arithmetic_runtime.mlx`, on x86_64
and AArch64).

## Bit-counting

`@popCount(value)` counts the set bits in an integer, signed or unsigned:

```mlx
pub fn main() -> usize {
    const empty: u64 = 0
    const sparse: u64 = 9223372036854775809
    const alternating: u64 = 12297829382473034410
    const signed: i8 = -1
    if @popCount(empty) != 0 { return 1 }
    if @popCount(sparse) != 2 { return 2 }
    if @popCount(alternating) != 32 { return 3 }
    if @popCount(signed) != 8 { return 4 }   // -1 is all-ones in two's complement
    return 13
}
```

(`tests/207_popcount_runtime.mlx`)

## Square root

`@sqrt(value)` is the square root of an `f64` or `f32`, correctly rounded,
as one machine instruction (`sqrtsd`/`sqrtss` on x86_64, `FSQRT` on
AArch64). The result has the operand's type; a float literal gives an
`f64`. A negative operand gives NaN, and an integer operand is rejected
(`MLX-E4001`):

```mlx
const Point = struct { x: f64, y: f64 }

fn length(point: Point) -> f64 { return @sqrt(point.x * point.x + point.y * point.y) }

pub fn main() -> usize {
    const two: f64 = 2.0
    if @bitCast(u64, @sqrt(two)) != 4609047870845172685 { return 1 }   // the double nearest to the root
    if @sqrt(9.0) != 3.0 { return 3 }
    const small: f32 = 2.0
    const root: f32 = @sqrt(small)                                     // sqrtss
    if @bitCast(u32, root) != 1068827891 { return 4 }
    const side = Point.{ .x = 3.0, .y = 4.0 }
    if length(side) != 5.0 { return 7 }
    return 13
}
```

(`tests/316_sqrt_runtime.mlx`, which also runs under the AArch64 emulator:
`python3 tools/aarch64_linux_emulator.py` on a `--target=aarch64-linux`
build.)

A chain of arithmetic and bitwise operators combined with array indexing —
the kind of expression that exercises the backend's immediate-operand and
address-calculation paths — evaluates with ordinary operator precedence:

```mlx
fn calculate(value: i64) -> i64 {
    const added = value + 7
    const multiplied = added * -3
    const subtracted = multiplied - 5
    const masked = subtracted & 255
    return (masked | 256) ^ 17
}

pub fn main() -> u8 {
    if calculate(11) != 468 { return 1 }
    const bytes = [_]u8{ 3, 5, 8, 13 }
    if bytes[3] != 13 { return 2 }
    return 13
}
```

(`tests/203_immediate_alu_gep_runtime.mlx`; see
[docs/internals/selfhost-compiler.md](../internals/selfhost-compiler.md) for
how the self-hosted x86_64 backend generates code for expressions like this)

## Rounding to whole numbers

`@floor(value)`, `@ceil(value)` and `@trunc(value)` round an `f64` or `f32`
down, up or toward zero, exactly, in one instruction each (`roundsd` and
`roundss` on x86_64, which takes SSE4.1 as `@popCount` takes POPCNT;
`FRINTM`, `FRINTP` and `FRINTZ` on AArch64). The result has the
operand's type, a float literal gives an `f64`, and an integer operand is
rejected. Values past 2^52 are whole already and come back unchanged, as
do the infinities and NaN; a zero result keeps the operand's sign:

```mlx
pub fn main() -> u8 {
    const x: f64 = -2.5
    if @floor(x) != -3.0 || @ceil(x) != -2.0 || @trunc(x) != -2.0 { return 1 }
    if @bitCast(u64, @ceil(-0.25)) != 9223372036854775808 { return 2 }   // -0.0
    const half: f32 = 1.5
    const down: f32 = @floor(half)                                      // roundss
    if down != 1.0 { return 3 }
    return 13
}
```

(`tests/324_float_rounding_runtime.mlx`; `std.math.round` rounds halves
away from zero on top of `@trunc`.)

## Logical operators and short-circuit evaluation

`&&` and `||` short-circuit and bind with the usual precedence (`&&` tighter
than `||`):

```mlx
// Tests logical precedence and short-circuit evaluation; true || (...) selects the branch returning 1.
pub fn main() u8 {
    if true || false && false {
        return 1
    } else {
        return 2
    }
}
```

(`tests/72_logical_short_circuit_runtime.mlx` → 1)

## Overflow behavior

Plain arithmetic operators (`+`, `-`, `*`) are **checked**: overflow is a
compile-time error for constant expressions and a runtime trap for values
only known at runtime.

```mlx
fn main() u8 {
    const value: u8 = 255 + 1   // rejected at compile time: constant overflow
    return value
}
```

(`tests/89_checked_overflow_comptime.mlx`)

```mlx
fn add(left: u8, right: u8) u8 {
    return left + right
}

fn main() u8 {
    return add(250, 10)   // traps at runtime: 250 + 10 overflows u8
}
```

(`tests/93_checked_overflow_runtime.mlx`)

The bounds are the type's own at every width and sign: an `i8`, `i16`,
`i32`, `u8`, `u16` or `u32` traps where its range ends, not where the
64-bit register holding it would, and an `i64`, `u64`, `isize`, `usize`
or a wider integer where its own range ends. The same holds for the compound forms
(`+=`, `-=`, `*=`), for unary `-` (the smallest value of a signed type,
and anything but 0 of an unsigned one: `0 -% x` is the wrapping
negation) and for `/` of a signed type (its smallest value divided by
-1). So every integer result is a value of its type, whatever compares,
widens, stores or passes it next.

```mlx
fn add(a: i32, b: i32) i32 {
    return a + b
}

fn main() u8 {
    const sum = add(2147483647, 201)   // traps: the sum is past the i32 maximum
    if sum > 2147483647 { return 1 }   // (it used to come back as 2147483848)
    return 13
}
```

(`tests/524_narrow_overflow_runtime.mlx`, every type and operator on both
backends with `tests/run_narrow_overflow.sh`: the overflowing cases end
the process with SIGILL, the values in range and the wrapping and
saturating forms of each type exit 13.)

A 64-bit sum, difference or product traps the same way:

```mlx
fn next(seed: u64) u64 {
    return seed * 6364136223846793005 + 1442695040888963407   // traps for most seeds
}

fn nextWrapping(seed: u64) u64 {
    return seed *% 6364136223846793005 +% 1442695040888963407 // a generator: modulo 2^64 by design
}
```

(`tests/684_wide_checked_traps_runtime.mlx`,
`tests/791_wide_overflow_runtime.mlx` with `tests/run_wide_overflow.sh`.)
Write `+%`, `-%` and `*%` where the arithmetic is modulo 2^64 by what it
is: a hash, a random generator, several small numbers side by side in
one word, a difference of two counters that may have wrapped. In a loop
that does little but arithmetic the checks cost time (a pixel loop that
works out `row * stride + column` for every pixel ran about a fifth
slower): work out what does not change once outside the loop, or index a
many-pointer, whose step is address arithmetic and not checked. The
compiler's `--wide-overflow=report` says each overflowing place once and
goes on, and `--wide-overflow=wrap` builds without these checks, as
every build was before the compiler had them; on AArch64, which has no
such check yet, that is still the default.

For explicit wraparound or clamping semantics, use the `%`- and `|`-prefixed
compound operators: `+%=`/`-%=`/`*%=` wrap, and `+|=`/`-|=`/`*|=` saturate at
the type's bounds. `<<|` saturates a left shift instead of trapping/wrapping.
Both keep to the type's width: `i8` `127 +% 1` is -128, `100 +| 100` is
127 and `-100 -| 100` is -128 (`tests/524_narrow_overflow_runtime.mlx`).

```mlx
fn main() u8 {
    var wrapping: u8 = 250
    wrapping +%= 10          // wraps to 4

    var saturating: u8 = 250
    saturating +|= 10        // saturates at 255

    var underflow: u8 = 3
    underflow -|= 9          // saturates at 0

    if wrapping != 4 {
        return 1
    }
    if underflow != 0 {
        return 2
    }
    return saturating
}
```

(`tests/91_wrapping_saturating_runtime.mlx` → 255)

```mlx
fn main() u8 {
    const value: u8 = 200
    return value <<| 2   // saturates instead of overflowing
}
```

(`tests/92_saturating_shift_runtime.mlx`)
