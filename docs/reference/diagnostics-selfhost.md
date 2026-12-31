# Diagnostics: self-hosted and module-error fixtures

**Companion to:** [docs/guide/11-diagnostics.md](../guide/11-diagnostics.md)

**Normative source:** `spec/02-compiler/diagnostics.xml` (diagnostic model)
and `spec/02-compiler/diagnostics/codes.xml` (the stable code catalog) — same
sources as the guide chapter this page extends.

`docs/guide/11-diagnostics.md` scoped itself to `tests/` fixtures in the
`01`–`232` range, excluding anything named `*_selfhost_*` or `*_bootstrap_*`
(see that guide's [README](../guide/README.md) for the full scope
statement). This page picks up where it left off: it documents the
diagnostic-shaped fixtures that scoping rule left out, plus a couple of
fixtures in-range that the guide's code table lists with no example (`—`)
or cites without a worked example. It does not repeat any table row the
guide already has a fixture for — `tests/100_union_explicit_tag_mismatch.mlx`
(`MLX-E4006`-adjacent, covered under Types and aggregates),
`tests/102_error_set_mismatch.mlx` and `tests/103_error_set_duplicate.mlx`
(covered under Errors) are skipped here for that reason.

## `MLX-E3001` (`UnknownIdentifier`): names nothing declares

Typing an expression stays quiet about a name it cannot find, because
generic call inference probes names that need not exist. So the statement
that fails (a local declaration, a `return`, an expression statement)
looks through its expression for names no scope declares and reports each
one at its use before its own `MLX-E4001`, with the closest name in scope
as help; an unknown builtin is reported the same way. A name whose own
declaration failed is not reported again where it is used.
`tests/326_unknown_name.mlx`:

```mlx
fn half(value: f64) -> f64 { return halve(value) }

pub fn main() -> u8 {
    const total: u32 = 3
    const more = totl + 1
    return @intCast(u8, more)
}
```

```text
tests/326_unknown_name.mlx:6:37: error: MLX-E3001: unknown name `halve`
tests/326_unknown_name.mlx:6:30: error: MLX-E4001: return value does not match function type
...
tests/326_unknown_name.mlx:10:18: error: MLX-E3001: unknown name `totl`
tests/326_unknown_name.mlx:10:18: help: did you mean `total`?
tests/326_unknown_name.mlx:10:11: error: MLX-E4001: invalid local declaration
```

`tests/12_unknown_builtin.mlx` gets ``unknown builtin `print` ``, the code the
bootstrap compiler gives it too.

## `MLX-E4001` (`TypeMismatch`): calls that do not fit, conditions that do not type

Typing a call stays just as quiet when its arguments do not fit the
function, so a failing statement also looks through its calls
(`sema/call_errors.mlx`) and says, before its own message, which one takes
another number of arguments (counting what a method call passes besides
its receiver), which method changes a receiver that is a constant, and
which takes its receiver by value while the call gives it a pointer. The
condition of an `if` or a `while`, what a `for` goes over and the value a
`match` looks at are reported the same way at their own place, where the
statement used to fail with no message of its own.
`tests/331_call_mistakes.mlx`:

```mlx
pub fn main() -> u8 {
    const doubled = scale(2)
    const fixed = Counter.{ .total = 1 }
    fixed.add(1)
    var counter = Counter.{ .total = 2 }
    const pointer = &counter
    const seen = pointer.value()
    if scale(1, 2, 3) != 6 { return 1 }
    while counter.add(1, 2) { return 2 }
    return 0
}
```

```text
tests/331_call_mistakes.mlx:23:21: error: MLX-E4001: `scale` takes 2 arguments, 1 given
tests/331_call_mistakes.mlx:23:11: error: MLX-E4001: invalid local declaration
tests/331_call_mistakes.mlx:25:11: error: MLX-E4001: `add` changes its receiver, which is a constant here
tests/331_call_mistakes.mlx:25:14: error: MLX-E4001: expression type could not be resolved
tests/331_call_mistakes.mlx:28:26: error: MLX-E4001: `value` takes its receiver by value: call it on what the pointer points to (`.*`)
tests/331_call_mistakes.mlx:28:11: error: MLX-E4001: invalid local declaration
tests/331_call_mistakes.mlx:29:8: error: MLX-E4001: `scale` takes 2 arguments, 3 given
tests/331_call_mistakes.mlx:29:23: error: MLX-E4001: condition type could not be resolved
tests/331_call_mistakes.mlx:30:19: error: MLX-E4001: `add` takes 1 argument, 2 given
tests/331_call_mistakes.mlx:30:22: error: MLX-E4001: condition type could not be resolved
```

## `MLX-E4001` (`TypeMismatch`): values that do not fit their place

A comptime integer coerces only where its type holds it exactly
(`spec/00-language/types.xml`, Conversions), and typing now asks so
(`sema/literal_fit.mlx`): an integer written out (or a negated one) that
does not fit an integer type, or the integer an optional or an error union
holds, fails at a declaration, an assignment, an argument, a return and the
fields and elements of literals, with its range. `var small: u8 = 300` used
to compile, keep the low bits and trap on the next overflow check.

A value of another type says what was expected and what was found
(`sema/mismatch.mlx`, with the type written as source writes it by
`sema/type_names.mlx`), and operands of types neither of which takes the
other say they do not mix. An offset on a single-item pointer (`p + n`
steps only a `[*]T`) and an array literal with another number of elements
than its type name themselves. A declaration that writes its type out now
fails when its initializer does not type at all: it used to pass, and the
program ended at the backend with "unresolved backend symbol" and no
place, or compiled with the stray bytes of an over-long array literal
(`projects/coreutils/sha224sum` zeroed its 28-byte digests with 32
elements; `std.xkb` and `projects/desktop/shared` stepped `*T` pointers by
bytes, which lowering happened to do; both now @ptrCast to `[*]u8` first).
`tests/335_type_mismatches.mlx`:

```mlx
pub fn main() -> u8 {
    var index: usize = 2
    var small: u8 = 300
    const below: u32 = -1
    small = index
    const passed = take(index)
    const point = Point.{ .x = 40000, .y = 0 }
    const row = [3]u8{ 1, 2, 777 }
    const flag: bool = 1
    const sum = small + index
    const digest: [4]u8 = [4]u8{ 0, 0, 0, 0, 0 }
    const bytes: [*]const u8 = &index + 4
    const later: u8 = undeclared
    return small
}
```

```text
tests/335_type_mismatches.mlx:17:27: error: MLX-E4001: `256` does not fit in `u8` (0 to 255)
tests/335_type_mismatches.mlx:17:20: error: MLX-E4001: return value does not match function type
tests/335_type_mismatches.mlx:19:59: error: MLX-E4001: expected `?*const Point`, found `usize`
tests/335_type_mismatches.mlx:19:52: error: MLX-E4001: return value does not match function type
tests/335_type_mismatches.mlx:23:21: error: MLX-E4001: `300` does not fit in `u8` (0 to 255)
tests/335_type_mismatches.mlx:23:9: error: MLX-E4001: invalid local declaration
tests/335_type_mismatches.mlx:24:24: error: MLX-E4001: `-1` does not fit in `u32` (0 to 4294967295)
tests/335_type_mismatches.mlx:24:11: error: MLX-E4001: invalid local declaration
tests/335_type_mismatches.mlx:25:13: error: MLX-E4001: expected `u8`, found `usize`
tests/335_type_mismatches.mlx:25:11: error: MLX-E4001: expression type could not be resolved
tests/335_type_mismatches.mlx:26:25: error: MLX-E4001: expected `u64`, found `usize`
tests/335_type_mismatches.mlx:26:11: error: MLX-E4001: invalid local declaration
tests/335_type_mismatches.mlx:27:32: error: MLX-E4001: `40000` does not fit in `i16` (-32768 to 32767)
tests/335_type_mismatches.mlx:27:11: error: MLX-E4001: invalid local declaration
tests/335_type_mismatches.mlx:28:30: error: MLX-E4001: `777` does not fit in `u8` (0 to 255)
tests/335_type_mismatches.mlx:28:11: error: MLX-E4001: invalid local declaration
tests/335_type_mismatches.mlx:29:24: error: MLX-E4001: expected `bool`, found `comptime_int`
tests/335_type_mismatches.mlx:29:11: error: MLX-E4001: invalid local declaration
tests/335_type_mismatches.mlx:30:23: error: MLX-E4001: `u8` and `usize` do not mix
tests/335_type_mismatches.mlx:30:11: error: MLX-E4001: invalid local declaration
tests/335_type_mismatches.mlx:31:27: error: MLX-E4001: `[4]u8` takes 4 elements, 5 given
tests/335_type_mismatches.mlx:31:11: error: MLX-E4001: invalid local declaration
tests/335_type_mismatches.mlx:32:39: error: MLX-E4001: `+` and `-` step only a `[*]T`, not `*usize` (@ptrCast it to `[*]u8` to step by bytes)
tests/335_type_mismatches.mlx:32:11: error: MLX-E4001: invalid local declaration
tests/335_type_mismatches.mlx:33:23: error: MLX-E3001: unknown name `undeclared`
tests/335_type_mismatches.mlx:33:11: error: MLX-E4001: invalid local declaration
```

`tests/336_literal_edges_runtime.mlx` keeps the values at the edges of
their types compiling: each type's least and greatest value through the
same places, on x86_64 and aarch64.

An assignment to what cannot be written says so at the place it writes
(`sema/mismatch.mlx`, `unwritable`; it said only "expression type could
not be resolved"): a constant, a parameter, a field or an element of one,
what a `*const` pointer points to, an element of a `[]const` slice. The
slice of an array that cannot be written is such a slice, a `[]const T`,
and a pointer capture over the array a `*const T`
(`sema/declarations.mlx`, `sema/control_flow.mlx`: the array is asked
`isMutable`, as `&array[i]` asks it), so a write through either is
refused, and the slice where a `[]T` is taken. Older compilers typed
every array's slice `[]T`: `poke` below changed its caller's array (an
array parameter is the caller's storage), and a write through a
constant's slice went into a copy. `tests/support/constant_slices_invalid`
holds the programs (`tests/run_constant_slices.sh` expects each one's
message, and runs `tests/443_constant_slices_runtime.mlx` for the slices
that stay writable); `parameter_written.mlx` and `parameter_to_callee.mlx`
of them:

```mlx
fn poke(taken: [8]u8) -> void {
    const part = taken[0..4]
    part[1] = 9
}
```

```mlx
fn clear(taken: [8]u8) -> void { fill(taken[0..]) }
```

```text
tests/support/constant_slices_invalid/parameter_written.mlx:6:5: error: MLX-E4001: this place cannot be written: it is a constant, a parameter, a call's result or an optional's payload, or is reached through a `*const` pointer or a `[]const` slice
tests/support/constant_slices_invalid/parameter_written.mlx:6:13: error: MLX-E4001: expression type could not be resolved
...
tests/support/constant_slices_invalid/parameter_to_callee.mlx:11:39: error: MLX-E4001: expected `[]u8`, found `[]const u8`
tests/support/constant_slices_invalid/parameter_to_callee.mlx:11:38: error: MLX-E4001: expression type could not be resolved
```

What is no place at all has no address and is not assigned: a slice's
`length` and `pointer`, an array's `length`, a field of a packed struct
(its address; it is assigned through the struct), a computed value. The
lowering says it where the address or the store would be made
(`ir/lower.mlx`, `NO_PLACE`; `&part.length` was a register's leftover, the
store of `part.length = 2` was dropped):

```text
tests/support/constant_slices_invalid/length_address.mlx:7:30: error: MLX-E4001: this is a value and no place: it has no address and nothing is stored there (a computed value; the `length` and the `pointer` of a slice, which are written with the whole slice; an array's `length`; a field of a packed struct, whose address is not one)
```

## `MLX-E5001` (`ComptimeRuntimeDependency`): array lengths that are not known at compile time

An array's length is an integer known at compile time
(`spec/00-language/types.xml`, Arrays). One that is not stops the build at
the length, with what each name in it is (`sema/array_lengths.mlx`: a
declaration or a statement that fails asks it which of its lengths are at
fault, as it asks `sema/unknown_names.mlx` for its unknown names):

```mlx
pub fn main() -> u8 {
    var count: usize = 4
    var block: [count]u8 = undefined
    block[0] = 1
    return @intCast(u8, block.length)
}
```

```text
tests/support/array_lengths_invalid/variable.mlx:5:17: error: MLX-E5001: the length of an array must be a compile-time-known integer
tests/support/array_lengths_invalid/variable.mlx:5:17: help: `count` is a `var`: its value is not known at compile time
tests/support/array_lengths_invalid/variable.mlx:5:9: error: MLX-E4001: invalid local declaration
```

The compiler used to answer such a declaration with no error at all. A
length it could not work out left the array with no type: the checker took
the initializer's type in its place (for `undefined`, none to speak of),
and where the code is generated a binding of no type is one word, a store
to one of its elements generates nothing, `block.length` is whatever the
register held and `&block` is the address of that one word, so that what a
callee writes through it goes over the frame. That happened for every
length naming a constant declared inside the function
(`const ROOM: usize = 273` and `var block: [ROOM]usize`): the checker knew
the constant, the code generator looked the name up in the module's scope
and found nothing, or the module's constant of that name.
`tests/529_array_length_local_constant_runtime.mlx` holds the lengths that
are known and must be taken (a function's own constants in every place a
length is written, comptime parameters, the constants of a struct and of
the struct around it); `tests/support/array_lengths_invalid` holds what is
refused, and `tests/run_array_lengths.sh` expects each program's message:

| Program | The length | Message |
| --- | --- | --- |
| `variable.mlx` | a `var` of the function | `MLX-E5001`, "`count` is a `var`" |
| `parameter.mlx` | a parameter | `MLX-E5001`, "`count` is a parameter or a capture" |
| `runtime_constant.mlx` | a constant whose initializer is a call | `MLX-E5001`, "`count` is a constant whose initializer is not known at compile time" |
| `module_variable.mlx`, `module_runtime_constant.mlx` | the module's `var`, the module's constant made by a call | `MLX-E5001` |
| `module_declaration.mlx`, `return_type.mlx` | a module-level array and a function's result whose length is the module's `var` | `MLX-E5001` |
| `expression.mlx` | `BASE * 2 + extra`, `extra` a `var` | `MLX-E5001`, "`extra` is a `var`" |
| `nested.mlx`, `pointer.mlx`, `struct_field.mlx`, `alias.mlx`, `size_of.mlx`, `literal.mlx` | the inner length of `[3][count]u8`, `*[count]u8`, a field of a struct declared in the function, `const Row = [count]u8`, `@sizeOf([count]u8)`, `[count]u8{ 1, 2 }` | `MLX-E5001` |
| `hidden_constant.mlx` | a `var` of the function that hides the module's constant of that name | `MLX-E5001`, "`COUNT` is a `var`" (the code generator used to take the module's 4) |
| `generic_body.mlx`, `generic_local.mlx` | a run-time parameter, and a constant made of it, in a generic function's body | `MLX-E5001`, said where the code is generated: sema does not read a generic function's body |
| `negative.mlx` | `SMALL - LARGE` of two comptime_ints | `MLX-E4001`, "the length of an array cannot be negative" |
| `literal_count.mlx` | `[COUNT]u8{ 1, 2 }` with `COUNT` 3 | `MLX-E4001`, "`[3]u8` takes 3 elements, 2 given" (as a literal given to a declared array is said, once) |
| `unknown_name.mlx` | a name nothing declares | `MLX-E3001` "unknown name", not `MLX-E5001` |
| `float_length.mlx` | `const HALF = 2.5` | `MLX-E5001`, "`HALF` is a float: the length of an array is an integer" |
| `generic_expression.mlx`, `generic_literal_length.mlx`, `generic_local_struct.mlx` | a run-time parameter in a length, an array literal's length and a field of a struct declared in a generic body | `MLX-E5001` at the start of the length, with the help line sema gives (the code generator says it there too), and the file's name |
| `generic_negative.mlx`, `generic_literal_count.mlx`, `generic_hidden_type.mlx` | what only the code generator reads in a generic body: a negative length, a literal's count, a `var` named like the module's type used as a type | `MLX-E4001` |
| `generic_depth.mlx` | a comptime recursion that never ends | `MLX-E5002`, "instances of generic functions nest more than 1000 deep here" (the compiler ran on) |

### Values worked out at compile time that are wrong

An integer known at compile time keeps its integer type and is exact
(`spec/00-language/comptime.xml`, Integers; `sema/comptime/evaluate.mlx`):
`~N` of a u8 1 is 254, and a u64 of 2^64 - 1 is greater than 5. The
evaluator used to work on isize alone: it decided such conditions the
other way, wrapped a product of 2^64 to an array of length 0, called a
usize 1 << 63 negative, and crashed the compiler on a shift count of 64
and on the smallest isize divided by -1. A value that is wrong now has a
reason (`value.Reason`), and `sema/comptime_faults.mlx` says it where the
value has to be known (a length, a marked condition, a comptime argument)
and at a constant whose initializer it is; the code generator says the
same words for a generic body. Where a value need not be known (an
unmarked `if`), the expression stays the run-time code it is written as.

| Program | The value | Message |
| --- | --- | --- |
| `overflow.mlx`, `module_product.mlx` | `SMALL - LARGE` of usize constants; a module's `WIDE * WIDE` | `MLX-E4001`, "the value of this expression does not fit in `usize` (0 to 18446744073709551615)" |
| `typed_constant.mlx` | `const COUNT: u8 = BASE + 100` with `BASE` a u8 200 | `MLX-E4001`, "... does not fit in `u8` (0 to 255)" (it was 300 as a length and 44 at run time) |
| `division.mlx` | `13 / ZERO` | `MLX-E4001`, "this divides by zero at compile time" |
| `generic_shift.mlx`, `generic_division.mlx` | `16 >> K` with `K` -1; the smallest isize divided by -1 | `MLX-E4012`, "the shift count is negative or not below the width of the shifted type"; `MLX-E4001` (both crashed the compiler) |
| `too_large.mlx`, `too_large_literal.mlx` | 2^62 elements of u64 | `MLX-E4001`, "an array this long does not fit in memory (its size is 2^60 bytes or more)" (its size was 0) |

### What else has to be known at compile time

| Program | Message |
| --- | --- |
| `generic_comptime_argument.mlx` (a comptime parameter given a `var`) | `MLX-E5001`, "the argument of a comptime parameter must be known at compile time", at the argument, with "`count` is a `var`" (it was an unresolved backend symbol, or a length of the callee) |
| `generic_marked_condition.mlx` (`if comptime n > 2` over a run-time parameter, in a generic body) | `MLX-E5001`, "the condition marked `comptime` is not known at compile time" (it was a run-time test) |
| `reflection_name.mlx` (`@hasField(Point, name)`, `name` a parameter) | `MLX-E5001`, "the name a reflection builtin takes must be known at compile time" (it was false) |
| `generic_type_argument.mlx`, `type_argument_variable.mlx` (`Ring(T, count)`) | `MLX-E5001`, "an argument of a generic type is a type, or an integer or bool known at compile time", said once |
| `alignment_variable.mlx`, `alignment_odd.mlx` (`*align(a) u64`, `*align(3) u64`) | `MLX-E5001`, "the alignment of a pointer must be a compile-time-known integer"; `MLX-E7002`, "the alignment of a pointer is a power of two" (both were dropped by the parser) |
| `array_sentinel.mlx` (`[4:9]u8`) | `MLX-E4001`, "an array type has no sentinel" (it was a `[4]u8`) |
| `inferred_slice.mlx`, `inferred_element.mlx`, `inferred_module.mlx`, `generic_inferred.mlx` (`[_]u8` given a slice, a `[2]u16`, at module level; `[_]T = undefined` in a generic body) | `MLX-E4001`, "`[_]u8` takes the length of an array of `u8`, and this is `[]u8`" (the binding was the slice, or one word) |

The same rule holds for any written type of a local that does not resolve,
whatever the reason: the initializer's type is not taken in its place
(`sema/control_flow.mlx`, `bindLocal`, as module-level bindings have had
it), and where sema does not read (a generic function's body) the code
generator stops at the type (`ir/lower.mlx`, `Failure`). `unknown_type.mlx`
(`var copy: Mising = 13`: `MLX-E3001` for the name, `MLX-E4001` "this type
could not be resolved"), `generic_unknown_type.mlx` and
`generic_type_argument.mlx` (`Ring(T, count)` with a run-time `count`, in
a generic function) are the fixtures; all three used to compile. And a
layout builtin given what is no type says so instead of lowering to no
value: `size_of_value.mlx`, `MLX-E5005` "this builtin takes a type, and
its argument is none that could be resolved".

### The second round of checks

What the second round of checks on the array-length fix found refused in
silence, taken for something else or not said where it is
(`tests/531_comptime_values_exact_runtime.mlx` runs the valid forms):

| Program | What | Message |
| --- | --- | --- |
| `defer_scope.mlx`, `defer_unknown.mlx` | a constant declared in a defer's block, named after the block | `MLX-E4001` "expected `*[64]u8`, found `*[2]u8`" (the module's L); `MLX-E3001` "unknown name `L`" (sema took the block's L, the code generator the module's) |
| `comptime_argument_range.mlx`, `type_argument_range.mlx` | 300 given for `comptime N: u8`, of a function and of a generic type | `MLX-E4001`, "the value of this expression does not fit in `u8` (0 to 255)", at the argument (a [44]u8 while N read 300) |
| `enum_length.mlx`, `optional_length.mlx`, `generic_bool_length.mlx` | an enum's value in a length and in arithmetic, an optional constant, a bool in a generic body | `MLX-E4001`, "this is a value of `Kind`, which is no integer (`@intFromEnum` gives its number)", "the length of an array is an integer, and this is a value of `?usize`", "... a `bool`" |
| `generic_compile_error.mlx` | a `@compileError` reached in a generic function's instance | `MLX-E5003` with its text (the build went on) |
| `generic_cast_unknown.mlx`, `generic_literal_unknown.mlx`, `generic_name_unknown.mlx` | `@intCast(Missing, v)`, `[2]Missing{ 1, 2 }`, `value + UNKNOWN` in a generic body | `MLX-E3001`, "unknown name `Missing`" (a cast to no type, no array, an unresolved backend symbol of no place) |
| `generic_field_unknown.mlx` | `value.*.nope = 99` in a generic body | `MLX-E4001`, "`P` has no field `nope`" (the store was dropped; a read gave a register's leftover) |
| `offsetof_field.mlx`, `offsetof_name.mlx`, `fieldname_index.mlx`, `tagof_struct.mlx` | a missing field, a `var` as the name, an index past the fields, `@tagOf` of a struct | `MLX-E5005`, "`Header` has no field `fourth`"; `MLX-E5001` with the help line; `MLX-E5005`, "`Pair` has 2 fields, and none at index 5"; `MLX-E4001`, "@tagOf takes a tagged union or an enum, and this is `Pair`" (no value, or MLX-E5005 with words that did not fit) |
| `literal_range.mlx` | `[18446744073709551629]u8` | `MLX-E4001`, "this integer is larger than the compiler holds (at most 18446744073709551615)", for any literal of 2^64 or more (it was taken modulo 2^64: an array of 13) |
| `mixed_length.mlx` | `[A + B]u8` with a u8 and a u16 | `MLX-E4001`, "`u8` and `u16` do not mix", as at run time |
| `cast_range.mlx` | `var b: u8 = @intCast(u8, K)` with K 300 | `MLX-E4002` (`IntegerOutOfRange`), "this @intCast's operand, known at compile time, does not fit in `u8` (0 to 255)" (b held 44); `tests/19_cast_out_of_range.mlx` gets the code it asks for |
| `quota_variable.mlx` | `@setEvalBranchQuota(q)` of a `var` | `MLX-E5001`, "the quota @setEvalBranchQuota sets must be an integer known at compile time" |
| `generic_dead_code.mlx` | a length of a run-time parameter after a `return` in a generic body | `MLX-E5001` with the help line (what follows a written return was not generated, and not checked) |
| `wide_length.mlx` | `~A >> 64` of a u128 as a length | `MLX-E5001`, help "`C` is wider than the compiler works out at compile time" (a length of 0) |
| `generic_alignment.mlx` | `*align(A) u64` with A 3, a comptime parameter | `MLX-E7002` (a planted bug passed the suite) |

### The third round of checks

What the third round found refused though valid, taken for something else
in silence, or said with words that did not fit
(`tests/532_comptime_pruning_runtime.mlx`,
`tests/533_generic_body_members_runtime.mlx` and
`tests/534_wide_global_initializers_runtime.mlx` run the valid forms). A
condition known at compile time decides what is generated, so what it
removes is checked no more: an arm of a `match` over a known subject, a
branch of an `if` over a function's constant, the right side of `&&` and
`||` that the left side decides, a loop never entered (MLX-E4002,
MLX-E5003 and "has no field" refused them). What it keeps is checked:

| Program | What | Message |
| --- | --- | --- |
| `pruned_arm_taken.mlx`, `pruned_local_taken.mlx`, `pruned_logical_reached.mlx`, `pruned_loop_entered.mlx`, `pruned_plain_selected.mlx` | the arm, the branch, the right side, the loop body a known condition selects; in a plain function the branch selected | `MLX-E5003` with the text, `MLX-E4002` for the cast (the branch not selected reaches no `@compileError`) |
| `type_argument_enum.mlx`, `type_argument_type.mlx`, `type_argument_bool.mlx` | `Buf(Kind.large)` for `comptime N: usize`, a u16 constant for `comptime N: u8`, `Pick(1)` for `comptime B: bool` | `MLX-E4001`, "expected `usize`, found `Kind`", "expected `u8`, found `u16`", "expected `bool`, found `comptime_int`", at the argument (an array of 40; the value alone was checked) |
| `generic_forwarded_type.mlx` | a generic body forwarding its u16 comptime parameter to a u8 one | `MLX-E4001`, "expected `u8`, found `u16`" |
| `generic_field_integer.mlx`, `generic_field_slice.mlx`, `generic_field_through_pointer.mlx` | `v.x` of a u8, `v.size` of a slice, `p.nope` through a pointer, in a generic body | `MLX-E4001`, "`u8` has no field `x`", "`[]const u8` has no field `size`", "`P` has no field `nope`" (a register's leftover, the slice's length) |
| `generic_member_unknown.mlx`, `generic_enum_member.mlx` | `T.NOPE` of a struct, `T.c` of an enum without c | `MLX-E3001`, "`P` has no member `NOPE`", "`E` has no member `c`" |
| `generic_store_unknown.mlx`, `generic_module_member.mlx` | `nowhere = 3`, `generic.missing(3)` in a generic body | `MLX-E3001`, "unknown name `nowhere`", "unknown name `missing`" (the store was dropped; an unresolved backend symbol of no place) |
| `comptime_string_argument.mlx` | a string literal given for `comptime name: []const u8` | `MLX-E9001`, "a string or another slice as a comptime parameter's argument is not supported by this compiler (...)" (it was said to be not known at compile time) |
| `global_cast_range.mlx` | `var g: u8 = @intCast(u8, K)` with K 1000 | `MLX-E4002`, as in a function (it was `MLX-E9001`) |
| `literal_range_hex.mlx`, `literal_range_binary.mlx` | a hexadecimal and a binary literal of 2^64 + 13 | `MLX-E4001`, "this integer is larger than the compiler holds (at most 18446744073709551615)" (planted bugs that wrapped them passed the suite) |

## `MLX-E4001` (`TypeMismatch`): failures that said nothing of their own

A module-level declaration that did not resolve was said only as
"declaration type could not be resolved" at the file's first line, and
some statements failed their function with nothing but "semantic analysis
failed in function". Each now says where and why: an enum without its
backing integer type, a binding whose initializer does not type (with its
unknown names), a parameter or return type that does not resolve
(`tests/337_declaration_failures.mlx`):

```text
tests/337_declaration_failures.mlx:6:15: error: MLX-E4001: an enum names its backing integer type: `enum(u8) { ... }`
tests/337_declaration_failures.mlx:6:7: error: MLX-E4001: declaration type could not be resolved
tests/337_declaration_failures.mlx:7:19: error: MLX-E3001: unknown name `missing_limit`
tests/337_declaration_failures.mlx:7:7: error: MLX-E4001: declaration type could not be resolved
tests/337_declaration_failures.mlx:9:17: error: MLX-E3001: unknown name `Colour`
tests/337_declaration_failures.mlx:9:17: help: did you mean `Color`?
tests/337_declaration_failures.mlx:9:17: error: MLX-E4001: this type could not be resolved
tests/337_declaration_failures.mlx:1:1: error: MLX-E4001: declaration type could not be resolved
```

(The parameter's unknown type is said by name since the array-length
fix, with a help line that names the type it is like.)

and a deferred expression that does not type, an `errdefer` in a function
returning no error union, a name declared twice in one scope, `break` or
`continue` outside a loop, the value a `break` gives, and a match pattern
that does not fit the value matched (`tests/338_statement_failures.mlx`):

```mlx
fn pick(shade: Shade) -> u8 {
    match shade {
        Shade.light => { return 1 }
        Shade.blue => { return 2 }
        else => { return 3 }
    }
}

pub fn main() -> u8 {
    defer noop(missing_value)
    errdefer noop(1)
    const value: u8 = 1
    const value: u8 = 2
    break
    return value + pick(Shade.dark)
}
```

```text
tests/338_statement_failures.mlx:13:15: error: MLX-E4001: this pattern does not fit the value the match looks at
tests/338_statement_failures.mlx:19:16: error: MLX-E3001: unknown name `missing_value`
tests/338_statement_failures.mlx:19:5: error: MLX-E4001: deferred expression could not be resolved
tests/338_statement_failures.mlx:20:5: error: MLX-E4001: `errdefer` in a function that returns no error union
tests/338_statement_failures.mlx:22:11: error: MLX-E4001: this name is declared already in this scope
tests/338_statement_failures.mlx:22:11: error: MLX-E4001: invalid local declaration
tests/338_statement_failures.mlx:23:5: error: MLX-E4001: `break` and `continue` belong in a loop
```

The body of a `defer` or an `errdefer` runs while the function is being
left, so it cannot be left itself (`tests/support/deferred_invalid`,
`tests/run_errdefer.sh`): a `return` or a `try` in it, and a `break` or
`continue` to a loop around it, are refused.

```text
tests/support/deferred_invalid/try_in_errdefer.mlx:10:16: error: MLX-E4001: the body of a `defer` or `errdefer` cannot be left: it runs while the function is left already, so no `return` or `try` stands in it, and no `break` or `continue` out of it
```

## `MLX-E6007` (`BorrowEscapes`) and `MLX-E6008` (`BorrowedOwnerChanged`): borrows

An address into a value of a class-qualified type (an `std.owned.Box` or
`List`, a `@shared` place, a sealed owner) is a *borrow*
(`spec/00-language/ownership.xml`, "Borrows"). It is bound where it is
declared, and while it is in scope the value it points into stands still.
Types without a class qualifier take no part, so a program that uses none
sees neither code.

`MLX-E6007`: a borrow goes somewhere that outlives its scope. The message
names what is borrowed and where the borrow would go:

```text
tests/threads/e6007_assign_borrow.mlx:22:10: error: MLX-E6007: a borrow of `list` cannot be assigned: a borrow is bound where it is declared
tests/threads/e6007_assign_borrow.mlx:42:11: error: MLX-E6007: a borrow of `list` cannot be stored in `saved`: a borrow is bound where it is declared
tests/threads/e6007_owner_from_borrow.mlx:31:33: error: MLX-E6007: a borrow of `hits` cannot be a member of an owner's literal: an owner is never built from a borrow
tests/threads/e6007_owner_wraps_borrow.mlx:78:13: error: MLX-E6007: `m` holds a borrow of `data`: an owner built around a borrow stays in the function that built it
tests/threads/e6007_dropped_at_end.mlx:18:18: error: MLX-E6007: a borrow of `guard` cannot be returned: `guard` is dropped when this function ends
```

The last one is a view of what a mutex guards, returned by the function
that locked: the guard's drop unlocks, so return the value
(`guard.read().*`), or the guard itself (`return @move(guard)`). The same
holds for a view of what a parameter given by value owns, in whatever
shape holds it (`tests/threads/e6007_return_byvalue_param.mlx`): take a
pointer to the owner instead, or give the owner back.

A call that passes a borrow to a function that keeps it is found on the
lowered program (`compiler/selfhost/ir/thread_check.mlx`, on what the
escape analysis found for the callee's parameter), for every instance of
a generic function by itself. (The body of a generic function is typed
for these rules once an instance has a type that takes part;
`tests/574_generic_body_late_types_runtime.mlx` runs the bodies only the
lowering finds.) The message names the callee and where it
keeps the value: a module's variable by name, any other place by its
line:

```text
tests/threads/e6007_borrow_escapes_call.mlx:36:11: error: MLX-E6007: a borrow of `list` cannot be kept by `stash` (it stores it in `saved`)
tests/threads/e6007_generic_instance.mlx:20:30: error: MLX-E6007: a borrow of `list` cannot be kept by `keep` (it stores it at tests/threads/e6007_generic_instance.mlx:12)
```

`MLX-E6008`: what a borrow came from is moved, dropped or changed while
the borrow is in scope, or is borrowed twice in one argument list, once
to be changed:

```text
tests/threads/e6008_mutate_while_borrowed.mlx:30:14: error: MLX-E6008: `list` is changed while `v`, a view into it, is in use
tests/threads/e6008_move_while_borrowed.mlx:23:23: error: MLX-E6008: `box` is moved while `p`, a view into it, is in use
tests/threads/e6008_through_other_borrow.mlx:16:13: error: MLX-E6008: `list` is changed through `p` while `v`, a view into it, is in use
tests/threads/e6008_same_call.mlx:25:9: error: MLX-E6008: `list` is borrowed twice in one argument list, once to be changed
tests/threads/e6008_change_by_value.mlx:35:13: error: MLX-E6008: `list` is changed through `writer` while `view`, a view into it, is in use
tests/threads/e6008_given_back.mlx:23:12: error: MLX-E6008: `list` is changed by a `defer` that runs after this borrow of it is returned
tests/threads/e6008_given_back.mlx:69:14: error: MLX-E6008: `list` is changed by the drop of `clearing` while `view`, a view into it, is in use
tests/threads/e6008_for_operand_changed.mlx:13:20: error: MLX-E6008: `list` is changed while a `for` goes over a view into it
tests/threads/e6008_operand_changed.mlx:44:19: error: MLX-E6008: `list` is changed by one operand of the expression in which another borrows it
tests/threads/e6008_plain_context.mlx:33:10: error: MLX-E6008: `context` is changed while `view`, a view into it, is in use
```

The last three have no second name for the list. A `for` holds the view it
goes over until its last turn: collect what is to be added and add it
after the loop. The operands of one expression are held beside each other,
so `list.items()[grow(&list)]` would index what `grow` gave back: bind the
number first (`const at = grow(&list)`), then take the view. And a plain
struct that holds a list's address (`const Context = struct { list:
*List(u64) }`) lets whoever is given it change the list, by value or by a
`*const Context`: `wipe(context)` under a view of `context.*.list.*` is a
change of the list. A struct that only reads holds the `*const List(u64)`,
and is given away beside a view
(`tests/threads/borrow_plain_context_runtime.mlx`).

It is also what a module-level value of a class-qualified type gets when
it is moved, assigned anew or deinitialized: it stays where it is as long
as the program runs, so that an address into it is no borrow
(`spec/00-language/threads.xml`, Placement):

```text
tests/threads/e6008_module_value.mlx:16:11: error: MLX-E6008: `cell` is moved: it is a module-level value of a class-qualified type, which stays where it is as long as the program runs
```

A function with more than the compiler follows (128 owners and borrows in
scope at once, loops nested deeper than 32) is refused at its name, with
MLX-E6007: split it. A number is never a borrow: `v.length` and `v[0]` of
a `[]const u64` are stored where they are wanted
(`tests/threads/borrow_numbers_runtime.mlx`), and so is a value of any
type that holds no address: `area = job.*.area` keeps nothing of the job,
though a view lies beside the area, and neither do the pixels of a view
copied by `std.mem.copy`
(`tests/threads/borrow_plain_copies_runtime.mlx`). An address stays one
when it passes for a number: put into a struct of numbers by
`@intFromPtr`, or read as numbers through a cast or as bytes of the
struct that holds it (`tests/threads/e6007_plain_copies.mlx`).

The way out of a refusal is to end the borrow first: declare the view in a block of
its own, or after the change. `tests/run_borrows.sh` holds every place
and message of the fixtures.

## `MLX-E6011` (`FrameReturned`): what is returned leads into the frame

A function's frame is given back when it returns, so an address into it
leads to whatever the next call puts there
(`spec/00-language/ownership.xml`, "Frames"). In the frame lie the locals
of a number, an address, a slice or an optional, the parameters' own
copies, the value a `for` gives its body, and a `const` that is a copy of
a struct or an array:

```text
tests/threads/e6011_frame_returned.mlx:15:5: error: MLX-E6011: what is returned leads to `x`, which lies in the function's frame and is gone with it
tests/threads/e6011_frame_returned.mlx:23:5: error: MLX-E6011: what is returned leads to a parameter, which lies in the function's frame and is gone with it
tests/threads/e6011_frame_returned.mlx:130:5: error: MLX-E6011: what is returned leads to `mine`, which lies in the function's frame and is gone with it
tests/threads/e6011_frame_returned.mlx:150:26: error: MLX-E6011: what is returned leads to the value of a `for`, a copy of the element, which lies in the function's frame and is gone with it
```

The first is `return &x`; return the number, or take a `*u64` from the
caller and write it there. The third is a view of `const mine =
table.*`: return a view of `table`, or write `var mine = table.*`, whose
memory outlives the function. The last is `for item in items { ... return
&item }`: the element's own address is `&items[index]`.

It is the same however the address goes back: through another local, in a
struct's field, a tuple, an optional or an error union, or out of a call
that hands back what it was given or what lies in a struct it was given
(`return try Reader.init(&x)`). A local array written out as a literal,
and every `var` of a struct or an array, are not in the frame, and views
of them may be returned (`tests/985_returned_addresses_runtime.mlx`).

The compiler reads the program for it once it is lowered
(`compiler/selfhost/ir/frame_returns.mlx`) and says every place at once.
An address stored in a module's variable or through a parameter is not
found (one that a call stores through a parameter may be found where the
call is expanded in place, from `-O2` on).

## `MLX-E4016` (`InvalidBlockUse`) and `MLX-E6009` (`InvalidCapture`): blocks

A block (`list.each |x| { ... }`; `spec/00-language/blocks.xml`) runs
while the function it is given to runs, on the locals of the function it
stands in. `MLX-E4016` is said where it could live longer than that, or
be somewhere no call takes one:

```text
tests/threads/e4016_store_block.mlx:7:11: error: MLX-E4016: a block cannot be stored: it is called, or given to a function that takes one, while the call it was written for runs
tests/threads/e4016_store_block.mlx:20:14: error: MLX-E4016: a block cannot be compared
tests/threads/e4016_store_block.mlx:28:45: error: MLX-E4016: the block `body` is used as a value: a block is called, or given to a parameter that takes one
tests/threads/e4016_block_type.mlx:5:4: error: MLX-E4016: a block cannot be returned
tests/threads/e4016_block_type.mlx:9:12: error: MLX-E4016: a `@Task` parameter can be declared only by std.task's primitives
tests/threads/e4016_block_takes_block.mlx:3:16: error: MLX-E4016: a block type cannot take a block
tests/threads/e4016_block_to_plain_fn.mlx:12:10: error: MLX-E4016: `once` takes no block here
tests/threads/e4016_break_out_of_block.mlx:13:25: error: MLX-E4016: `break` would leave the block: only `return` does
```

`takes no block here` is also what a call says whose next line was meant
as a statement of its own: `f(x) {` gives the block to `f`. A function
pointer that is to be kept is an `fn`, with what it needs in an argument.
To stop a walk early, end each run with `return` and keep the answer in a
`var` of the function around the block, or write the loop.

`MLX-E6009`: a block may run more than once, so it gives away nothing it
captured:

```text
tests/threads/e6009_block_moves_capture.mlx:15:17: error: MLX-E6009: `b` cannot be moved, assigned or deinitialized in a block that may run more than once
```

Declare the value in the block, or move it before or after the call.

A literal that does not have the shape its block type gives it is
`MLX-E4001`, and so is a type parameter that the arguments of the call
do not say:

```text
tests/threads/e4001_block_shape.mlx:8:9: error: MLX-E4001: the block is given 1 value, and the literal has 2 parameters
tests/threads/e4001_block_shape.mlx:10:10: error: MLX-E4001: the block is given a `u32` here, and this says `u8`
tests/threads/e4001_block_shape.mlx:12:23: error: MLX-E4001: this block gives a value, and its body ends without one
```

What a block does with the borrows around it is `MLX-E6008`, and an
address it is given and keeps is `MLX-E6007`, as above: a block that
changes the list it walks is a second borrow in the argument list of the
call.

```text
tests/threads/e6008_list_each_changes_list.mlx:11:10: error: MLX-E6008: `list` is borrowed twice in one argument list, once to be changed
tests/threads/e6007_block_keeps_parameter.mlx:28:33: error: MLX-E6007: a borrow of `x` cannot be stored in `kept`: a borrow is bound where it is declared
```

`tests/run_blocks.sh` holds every place and message of the fixtures.

## `MLX-E7004` (`UnsafeOperationOutsideUnsafeBlock`): pointer casts outside unsafe

`@ptrFromInt` and `@ptrCast` are allowed only inside an unsafe block or an
`unsafe { expression }` (`spec/00-language/unsafe.xml`). Unsafe is a
lexical boundary, so the compiler checks it on each module's tokens before
it types anything: an `unsafe` followed by a brace covers everything up to
the matching brace, and each cast outside one is reported at the cast,
once, whatever typing does with the expression afterwards.
`tests/14_unsafe_ptr_builtin.mlx`:

```text
tests/14_unsafe_ptr_builtin.mlx:3:17: error: MLX-E7004: `@ptrFromInt` outside unsafe: an address made from an integer has no provenance, so it needs an unsafe block or `unsafe { expression }`
```

`@bitCast` and `@alignCast` from or to a class-qualified type
(`spec/00-language/threads.xml`: an address with a memory class, a
`@sealed` or `@local` type, or a type that holds one) need `unsafe` too:
they would make an owner, an immutable address or a sealed value nobody
made. This one needs types, so it is said when the body is typed
(`tests/threads/e7004_class_cast.mlx`):

```text
tests/threads/e7004_class_cast.mlx:19:13: error: MLX-E7004: `@bitCast` to `@immutable(*const u64)`, a class-qualified type, requires unsafe: only its type's own functions make such a value
```

MLX-E7004 is said of the other operations of the raw boundary as well
(`spec/00-language/unsafe.xml`, `<RawBoundary>`: `@spawnThread`,
`@arenaSwitch`, `@alignCast`, `@bitCast` of a type that holds an address,
members of unions that hold one, calls of `unsafe fn`s and of table T2's
functions, literals of and stores into table T3's types, `@atomicRmw`
arithmetic on an address, and a call of an `extern("syscall")` function),
each with a `help:` line that says what to write
(`tests/threads/e7004_unsafe_fn_call.mlx`,
`tests/threads/e7004_raw_system_call.mlx`):

```text
tests/threads/e7004_unsafe_fn_call.mlx:18:5: error: MLX-E7004: `poke` is an `unsafe fn`: a call of it requires unsafe
tests/threads/e7004_unsafe_fn_call.mlx:18:5: help: write `unsafe { poke(...) }` around the call alone: the caller answers there for what the signature cannot say
tests/threads/e7004_raw_system_call.mlx:17:21: error: MLX-E7004: `rawWrite` is an extern("syscall") function: the kernel makes addresses from its integers, so a call of it requires unsafe
tests/threads/e7004_raw_system_call.mlx:17:21: help: write `unsafe { rawWrite(...) }` around the call alone, or call std's wrapper of it, which takes slices, typed pointers and handles
```

After the last place one more error names the first file. A generic
function's body is read for the instances the program makes, and a place
in it is said once (`tests/threads/e7004_generic_body.mlx`); a compile
without `-o` makes the instances for this and writes nothing.
`--raw-boundary=count` compiles code written before these rules and
refuses none of them, and `--report=raw-boundary` lists the places
(`tools/check_raw_boundary.sh` holds the repository at none). The call of
an `extern("syscall")` function was the warning MLX-W7006 while the
repository's own calls were wrapped; that code is not said any more.
`@spawnThread` in a program built for brixOS is the warning MLX-W7004
(`tests/threads/w7004_spawn_brixos.mlx`).

[Unsafe and safety](../guide/09-unsafe-and-safety.md) lists the casts that
are not needed in the first place.

## `MLX-W6002` (`OwnershipRuleNotYetAnError`): warnings, and the ownership rules

A warning does not refuse a program (`spec/02-compiler/diagnostics.xml`,
`<WarningChannel>`): the compiler makes its output and exits with status
0. A warning is rendered as an error is, with its `help:` line; with
`--quiet` it is its first line only, and it is never dropped. One line
after the last warning counts them by code, and scripts read that line.
`tests/threads/warning_channel.mlx`:

```text
tests/threads/warning_channel.mlx:21:18: warning: MLX-W6002: a non-copyable value is copied through a pointer: `p.*` is not moved out of what `p` points to
tests/threads/warning_channel.mlx:21:18: help: pass the pointer, or take the value out with a method of its owner
tests/threads/warning_channel.mlx:21:35: warning: MLX-W6002: a non-copyable value is copied through a pointer: `p.*` is not moved out of what `p` points to
tests/threads/warning_channel.mlx:21:35: help: pass the pointer, or take the value out with a method of its owner
warnings: 2 (W6002: 2)
```

A `@bitCast` that the raw boundary refuses as MLX-E7004 is not said again
as MLX-W6002 (`tests/threads/w6002_bitcast_once.mlx`).

Every warning is recorded with the rule it is of and the function it
lies in. `mlx4 --report=ownership FILE` prints them on stdout, a line
each, and needs no `-o`:

```text
W6002 copy tests/threads/warning_channel.mlx:21:18 twice
W6002 copy tests/threads/warning_channel.mlx:21:35 twice
```

`MLX-W6002` is what the ownership rules newly refuse
(`spec/00-language/ownership.xml`: the copy rule, the drop rule, the
move states, `@bitCast` of a non-copyable type outside `unsafe`;
[Ownership](../guide/06-ownership.md) has them with examples) for the
types that exist, until the tree's sources are free of them: then each
becomes `MLX-E6002`, or `MLX-E6001` for the move states. The rules of
`--report=ownership` are `copy`, `drop`, `deinit`, `assign`, `moved`,
`loop`, `try`, `defer`, `bitcast`, `atomic` (`MLX-W7005`, below) and `limit` (a function with more than
96 non-copyable bindings at once, or loops nested deeper than 32: the
rules say where they stop following, `tests/threads/e6002_binding_limit.mlx`)
and `generic` (the body of a generic function that was not read, below);
a line `deinit-move PLACE
FUNCTION` is no warning but an explicit `x.deinit()` on a whole local,
which is a move of `x` from now on (the automatic drop no longer follows
it, so the program's code changes there). `tools/check_copies.sh` counts
both over every program of `build.mlx`. The fixtures are
`tests/threads/e6002_*.mlx` and `e6001_*.mlx`, each with its places and
messages in `tests/run_ownership.sh`.

The body of a generic function is read once for each instance, with the
instance's types, when the lowering makes it; a place in it is said once
(`tests/threads/e6001_generic_double_move.mlx`, `e6002_generic_copy.mlx`,
`w6002_generic_body.mlx`). A compile with `--raw-boundary=count` reads
only the instances a class-qualified type takes part in, and says which
of the others handle a value with one owner
(`tests/threads/w6002_generic_unread.mlx`):

```text
tests/threads/w6002_generic_unread.mlx:13:4: warning: MLX-W6002: the body of `pass` is not checked for moves and copies in this compile: with this instance's types it handles a value of `Owner`, which has one owner
```

A whole array, optional, error union or tuple of class-qualified owners is
copied no more than one of them (`MLX-E6002`,
`tests/threads/e6002_container_of_owners.mlx`): give it on with `@move`.

What the compiler refused before stays an error. A use of a binding
after its `@move` that the path states refuse too is `MLX-E6001` with
the path's message (`tests/threads/e6001_move_in_and.mlx`):

```text
tests/threads/e6001_move_in_and.mlx:22:18: error: MLX-E6001: `o` is moved on one path only
tests/threads/e6001_move_in_and.mlx:21:19: note: value moved here
```

A move the rules only warn of is still a move for what follows it in the
text: a use after a loop that moved the binding ("moved on one path
only"), and after a `defer` whose body moved it ("use of moved value"),
is `MLX-E6001` beside the warning at the move
(`tests/threads/e6001_after_loop_move.mlx`, `e6001_after_defer_move.mlx`).
A reinitialization of a moved binding no longer prints a stray
`MLX-E6001` (`tests/219_autodrop_reinitialize_runtime.mlx`).

## `MLX-E9001` (`UnsupportedInstructionLowering`): `@arenaSwitch` on aarch64

`@arenaSwitch(base, end)` moves the calling thread to another arena
(`spec/00-language/atomics-tls.xml`, `<Arenas>`). On x86_64 the arena is
the pair r14 and r15, and the switch sets them. On aarch64 every thread
still allocates from the one global arena (`__mlx_arena_alloc` and
`__mlx_arena_base`), so there is nothing to switch to. The compiler
refuses the builtin at its place, the first one left once unreachable
code is removed, until step L11 of
`docs/internals/threads/SMART-THREADS.md` gives each thread an arena
there. A function that is never called may contain one, and so may
code after a return (`tests/threads/arena_switch_aarch64_dead.mlx`
builds for aarch64).
`@arena`, `@pause` and `@cycles` have lowerings on both targets.
`tests/threads/arena_switch_aarch64.mlx`, built with
`--target=aarch64-linux` (`tests/run_threads.sh`):

```text
tests/threads/arena_switch_aarch64.mlx:9:6: error: MLX-E9001: @arenaSwitch has no lowering on aarch64: every thread there allocates from the one global arena
```

Built for x86_64, the same file compiles and exits 13.

## `MLX-E9001` (`UnsupportedInstructionLowering`): a `threadlocal` with no thread-local area

A module-level `threadlocal var` lives in the thread-local area at the
end of the thread's arena (`spec/00-language/atomics-tls.xml`, `<TLS>`):
on x86_64 its address is `[r15 + offset]`, and `_start` maps the main
thread's area and copies the program's thread-local image there. Where
the code runs on an arena that has no such area, the compiler refuses
the first threadlocal left once unreachable code is removed, at its
name, and says why:

- a plugin (`--plugin`, with or without `--stack-arena`): its exports
  run on arenas of their own;
- a shared object (`--shared`): its exports run on their caller's
  arena, whose area is laid out for the caller's threadlocals;
- a freestanding program (`--target=x86_64-freestanding`): the arena
  its loader gives has no area;
- aarch64: every thread allocates from the one global arena, until step
  L11 of `docs/internals/threads/SMART-THREADS.md`.

A threadlocal used only in functions that are never called refuses
nothing, whatever its initial value (`tests/threads/threadlocal_dead.mlx`
and `threadlocal_dead_address.mlx`, whose threadlocals hold a function's
and a string's address, build in each of these ways). In a plugin, a
shared object and a freestanding program, which are not loaded at the
addresses they are linked for, the image's address words stay zero; an
`@tlsImage()` left there in a program whose image holds one is refused
the same way, at the builtin's name (`threadlocal_image_plugin.mlx`; an
image of integers alone is given out). `tests/threads/threadlocal_plugin.mlx`,
`tests/threads/threadlocal_freestanding.mlx` and
`threadlocal_image_plugin.mlx` (`tests/run_threads.sh`):

```text
tests/threads/threadlocal_plugin.mlx:10:5: error: MLX-E9001: threadlocal has no lowering in a plugin: its exports run on arenas of their own, with no thread-local area
tests/threads/threadlocal_plugin.mlx:10:5: error: MLX-E9001: threadlocal has no lowering in a shared object: its exports run on their caller's arena, whose thread-local area is laid out for the caller
tests/threads/threadlocal_freestanding.mlx:10:12: error: MLX-E9001: threadlocal has no lowering in a freestanding program: the arena its loader gives has no thread-local area
tests/threads/threadlocal_freestanding.mlx:10:12: error: MLX-E9001: threadlocal has no lowering on aarch64: every thread there allocates from the one global arena
tests/threads/threadlocal_image_plugin.mlx:12:61: error: MLX-E9001: threadlocal has no lowering in a plugin: its exports run on arenas of their own, with no thread-local area
```

Four declarations are refused on every target, at the name: a
threadlocal in a function, an `export` or `extern` one, the one that
takes the area past its limit of 65536 bytes, and one whose type is not
written and whose value is an untyped number (a comptime_int or
comptime_float has no size in the area: such a threadlocal was laid out
as 0 bytes, read as 0 and written past the area)
(`tests/threads/threadlocal_local.mlx`, `threadlocal_export.mlx`,
`threadlocal_limit.mlx`, `threadlocal_untyped.mlx`):

```text
tests/threads/threadlocal_local.mlx:5:21: error: MLX-E9001: threadlocal declares a module-level variable: a function's local has no thread-local storage
tests/threads/threadlocal_export.mlx:5:24: error: MLX-E9001: a threadlocal cannot be export or extern: every thread has one of its own, at no address of the image
tests/threads/threadlocal_limit.mlx:6:17: error: MLX-E9001: the program's threadlocals take more than 65536 bytes, the thread-local area's limit
tests/threads/threadlocal_untyped.mlx:7:17: error: MLX-E9001: a threadlocal of an untyped number needs its type written (threadlocal var NAME: T = VALUE): comptime_int and comptime_float have no size in the thread-local area
```

`threadlocal` is followed by `var` alone: any other word there is a
syntax error at it, with its own message (`MLX-E2001`,
`tests/threads/threadlocal_const.mlx`, `threadlocal_keyword.mlx`). The
parser once took whatever keyword came for `var`, so `threadlocal const`
declared a variable the program could write, and `threadlocal let` or
`threadlocal 42` one too:

```text
tests/threads/threadlocal_const.mlx:6:13: error: MLX-E2001: threadlocal is followed by var: `threadlocal var NAME: T = VALUE` is the one form (a constant needs no thread-local storage)
tests/threads/threadlocal_keyword.mlx:5:13: error: MLX-E2001: threadlocal is followed by var: `threadlocal var NAME: T = VALUE` is the one form (a constant needs no thread-local storage)
```

A threadlocal aligned to more than 4096 bytes is refused the same way
("a threadlocal cannot be aligned to more than 4096 bytes"); no type of
the language has such an alignment yet, so no fixture shows it.

## `MLX-E5001` (`ComptimeRuntimeDependency`): a threadlocal's initial value

Every thread's area starts as a copy of the program's thread-local image,
which the compiler writes when it builds the program; nothing runs for a
thread before its own code. So a threadlocal's initial value is what the
image writer takes (the one a global's image has): integer and bool
constants (`K + 2`, an enum's value), float literals, `undefined`,
`null`, optionals, struct and array literals of them, and the addresses
of functions, string literals and constant tables (a slice of one,
`TABLE[0..3]`, too). A call's result and a variable's address are not,
and neither are some values known at compile time that the writer does
not fold: a named constant aggregate (`= TABLE`) or an element of one
(`= TABLE[2]`), float arithmetic (`= 2.5 * 2.0`) and a comptime call
(`= comptime sq(3)`); a global refuses these with MLX-E9001. Each is
refused at the initializer
(`tests/threads/threadlocal_runtime_init.mlx`,
`threadlocal_variable_address.mlx`, `threadlocal_named_table.mlx`,
`threadlocal_float_arithmetic.mlx`):

```text
tests/threads/threadlocal_runtime_init.mlx:8:34: error: MLX-E5001: a threadlocal's initial value must be one the thread-local image holds: integer and bool constants, float literals, enum values, `undefined`, `null`, optionals, struct and array literals of them, and the addresses of functions, strings and constant tables (not a call's result, a variable's address, a named constant aggregate or an element of one, float arithmetic or a comptime call): every thread's area starts as a copy of the image
tests/threads/threadlocal_variable_address.mlx:9:31: error: MLX-E5001: a threadlocal's initial value must be one the thread-local image holds: integer and bool constants, float literals, enum values, `undefined`, `null`, optionals, struct and array literals of them, and the addresses of functions, strings and constant tables (not a call's result, a variable's address, a named constant aggregate or an element of one, float arithmetic or a comptime call): every thread's area starts as a copy of the image
tests/threads/threadlocal_named_table.mlx:9:31: error: MLX-E5001: a threadlocal's initial value must be one the thread-local image holds: integer and bool constants, float literals, enum values, `undefined`, `null`, optionals, struct and array literals of them, and the addresses of functions, strings and constant tables (not a call's result, a variable's address, a named constant aggregate or an element of one, float arithmetic or a comptime call): every thread's area starts as a copy of the image
tests/threads/threadlocal_float_arithmetic.mlx:5:30: error: MLX-E5001: a threadlocal's initial value must be one the thread-local image holds: integer and bool constants, float literals, enum values, `undefined`, `null`, optionals, struct and array literals of them, and the addresses of functions, strings and constant tables (not a call's result, a variable's address, a named constant aggregate or an element of one, float arithmetic or a comptime call): every thread's area starts as a copy of the image
```

A global cannot start as a threadlocal's address (`var where: *usize =
&counter`, or such a member of an aggregate or an optional): a global's
address words are written when the program starts, on the main thread,
so it would hold the main thread's instance for every thread, as C
refuses the address of a `_Thread_local` in a static initializer. An
address taken in code is the running thread's, and so is one in a
constant (`const TABLE = [1]*usize{ &counter }`, made where it is used)
(`tests/threads/threadlocal_global_address.mlx`):

```text
tests/threads/threadlocal_global_address.mlx:12:21: error: MLX-E5001: a global's initial value cannot be a threadlocal's address: written when the program starts, it would be the main thread's instance for every thread (take the address where it is used)
```

## `MLX-E7007` to `MLX-E7013`, `MLX-W7005`: the memory classes

The class constructors `@immutable`, `@shared`, `@owned` and the markers
`@local`, `@sealed` (`spec/00-language/threads.xml`; Smart Threads step
16) bring five errors and one warning. Their fixtures are in
`tests/threads/` and say themselves what they expect: a line that ends in
`// expect MLX-E7011: words` must be reported at that line with that code
and those words, and no other line of the file may be refused, so the
allowed forms beside it are checked as well. `tests/run_classes.sh` holds
them.

| Code | Refused | Fixtures |
| --- | --- | --- |
| `MLX-E7007` | a `@shared` place read, assigned or copied outside an atomic, also what a `@shared(*T)` points at; an atomic load, store or compare-exchange of an `@owned` word | `e7007_shared_direct.mlx`, `e7007_shared_copy.mlx`, `e7007_owned_atomic_load.mlx`, `e7007_shared_view.mlx` (an address in a place, read to reach what is behind it), `e7007_shared_generic.mlx` (in a generic function's body), `e7007_const_shared_local_read.mlx` (a local `const` of a `@shared` type) |
| `MLX-E7009` | a write through an `@immutable` address; an `@owned` address (a field, a tuple's part, an element, what an address points at) read through a `const` path and then written | `e7009_write_immutable.mlx`, `e7009_owned_through_const.mlx`, `e7010_generic.mlx` |
| `MLX-E7010` | a class conversion the table does not have; an `undefined` class-qualified address; an `undefined` pointer to a sealed or class-qualified type, or `undefined` for a value that holds one | `e7010_immutable_to_mut.mlx`, `e7010_local_to_immutable.mlx`, `e7010_constant_unknown.mlx` (a constant without static memory), `e7010_owned_undefined.mlx`, `e7010_undefined_pointer_to_sealed.mlx`, `e7010_undefined_holder.mlx` (at any depth, and beyond the depth the compiler looks through), `e7010_generic.mlx` (the conversions and the store through an `@immutable` address in a generic function's body) |
| `MLX-E7011` | a LOCAL address behind a qualified one or in a `@shared` place; a `@shared` place in a module `const` or in a `threadlocal`; a module-level owner; a `@local` type as a field (a function's result `!T` may hold one); a class-qualified union member, many-pointer or container element; a container element that holds a pointer to a class-qualified type | `e7011_shared_holds_local.mlx`, `e7011_shared_in_const.mlx`, `e7011_shared_in_threadlocal.mlx`, `e7011_owned_pointee_local.mlx`, `e7011_global_owner.mlx`, `e7011_guard_in_field.mlx`, `e7011_union_member.mlx`, `e7011_owned_many_pointer.mlx`, `e7011_container_element.mlx`, `e7011_container_of_sealed_pointers.mlx`, `e7011_container_late.mlx` (a container only the lowering makes) |
| `MLX-E7013` | a sealed type's literal, field, `undefined` value or non-`pub` method outside its home; an unchecked index into a `[*]T` of one, or of a T that holds a pointer to one | `e7013_sealed_literal.mlx`, `e7013_sealed_undefined.mlx`, `e7013_sealed_method.mlx`, `e7013_sealed_generic.mlx` (the same rules in a generic function's body, which the lowering holds with sema's checks), `e7013_many_pointer_index.mlx`, `e7013_many_pointer_of_sealed_pointers.mlx`, `e7013_shared_allocator_literal.mlx` (the home of the first four is `tests/threads/support/sealed/vault.mlx` with `vault/inner.mlx`) |
| `MLX-W7005` | an atomic write through a `*const T` that is not shared (the rule `atomic` of `--report=ownership`, counted by `tools/check_copies.sh`) | `w7005_atomic_through_const.mlx` |

`e6002_class_qualified.mlx` holds the copy rule, the drop rule and the move
states (`MLX-E6002`, `MLX-E6001`) for class-qualified types, where they are
errors from the first day (the ownership walk asks the type of what it
found: `MLX-W6002` for the types that exist). `global_init_refused.mlx` holds what a
module-level initializer through `init` does not take (`MLX-E9001`), and
`global_init_runtime.mlx` what it does. The accepted programs run and exit
13: `shared_atomic_runtime.mlx` (atomics on `&place`, a `const` struct
changed through `*const`), `const_shared_local_runtime.mlx` (a local
`const` of a `@shared` type is a place), `thread_class_runtime.mlx` and
`thread_class_mixed_runtime.mlx` (`@threadClass`, `@isSendable`),
`undefined_plain_holder_runtime.mlx` (what may still be `undefined`), `sealed_home_runtime.mlx` (a sealed type used through its
`pub` functions) and `shared_heap_runtime.mlx` (`std.shared.heap`).

## Tasks: `MLX-E7006`, `MLX-E7008`, `MLX-E7012`, `MLX-E7015`, `MLX-W7001`, and the codes of blocks and owners

A task (`s.spawn(T) { ... }`, `task.parallel_for(items) |*x| { ... }`;
`spec/00-language/threads.xml`, "Tasks", and `spec/04-stdlib/task.xml`)
may run on another thread, and after the statement that spawned it. What
its body may use of the function around it, and in which form, is one
table (TaskCaptures): numbers and structs by copy, owners by move, `const`
owners and `@shared` places of the function by reference where the scope
ends before they do. `tests/run_tasks.sh` holds every place and message
below.

`MLX-E7006` (`LocalAddressCrossesThread`): a value whose address belongs to one thread
would cross to another, as a capture, a result or an item:

```text
tests/threads/e7006_capture_slice.mlx:15:37: error: MLX-E7006: `name` is a LOCAL `[]const u8` and cannot be captured by a task
tests/threads/e7006_borrow_inside_extent.mlx:17:35: error: MLX-E7006: `v` is a view into `frozen` and cannot be captured by a task: `frozen` is declared in the scope's body, which ends before its tasks do
tests/threads/e7006_view_with_scope.mlx:42:25: error: MLX-E7006: a view of `frozen` cannot be given to a function along with the scope: `frozen` is declared in the scope's body, which ends before its tasks do
tests/threads/e7006_view_with_scope.mlx:88:53: error: MLX-E7006: `p` is given to this block for the call alone, and cannot be captured by a task that may run after it
tests/threads/e7006_result_local.mlx:18:15: error: MLX-E7006: a task's result must be sendable: field `name: []const u8` of `Row` is LOCAL
tests/threads/e7006_result_local.mlx:20:10: error: MLX-E7006: the items of `parallel_for` cross threads; field `out: *u64` of `Job` is LOCAL
tests/threads/e7006_result_local.mlx:21:10: error: MLX-E7006: `parallel_map` hands out pieces of values without addresses or owners, and `Row` is not one
```

A view into an owner is the exception: a task reads its parent's
`std.owned.List`, `Box` or `Frozen` where it lies, through a `const` view
of it, when the owner is declared around the scope
(`tests/threads/task_reads_list_runtime.mlx`):

```mlx
// `list` is an owned.List(u64), `total` a const Atomic(u64)
const values = list.items()
try task.scope(void) |s| {
    _ = s.spawn(void) { total.add(sum(values[0..512])) }
    _ = s.spawn(void) { total.add(sum(values[512..])) }
}
```

A view that something other than the owner may stand behind is refused,
and says why:

```text
tests/threads/e7006_capture_view.mlx:57:35: error: MLX-E7006: `deep` is a view into `named` and cannot be captured by a task: what `named` leads to may be written through another address meanwhile
tests/threads/e7006_capture_view.mlx:125:33: error: MLX-E7006: `v` is a view into `list` and cannot be captured by a task whose scope this function does not end
tests/threads/e7006_capture_given_view.mlx:35:35: error: MLX-E7006: `a` is what `global` gave back, which may be no view into the owner it was given, and cannot be captured by a task
```

Any other slice is handed out with `task.parallel_for` or
`task.parallel_chunks`, which give each run its own part, or goes into an
`owned.List` first; bytes a task only reads are frozen
(`std.sync.freezeCopy`) and captured as the `Frozen` they are in, or as
its view when it is declared around the scope; anything else is copied
into a value without addresses. A string literal in the task's body is no
capture. A function that is given a scope may spawn a task there which
keeps the views it is given beside it, so those are made of what is
declared around the scope, too, and stand still until it has ended
(`MLX-E6008`).

`MLX-E6009`: the form of a capture. A task writes nothing it captured,
the runs of a loop do not each take an owner, and what tasks share is a
`const`:

```text
tests/threads/e6009_capture_kinds.mlx:17:29: error: MLX-E6009: a task cannot write `n`, which it captured by copy
tests/threads/e6009_capture_kinds.mlx:33:39: error: MLX-E6009: `b` is non-copyable and this body runs once per item
tests/threads/e6009_var_shared_capture.mlx:9:21: error: MLX-E6009: `total` is a `var`, which could be assigned anew while a task uses it: declare it `const` to share it
```

A number the tasks count in is an `Atomic(u64)` or a `Mutex` in a `const`
(a `@shared` value changes through its own functions, not by assignment),
or the task's result.

`MLX-E6008`, `MLX-E6007`, `MLX-E6001`, `MLX-E6002`: the owners. What a task
reads where it is stands still until the scope has ended, a handle stays
in the scope, a result owns what it leads to, and a move into a task is a
move:

```text
tests/threads/e6008_capture_inner_block.mlx:23:16: error: MLX-E6008: `frozen` is dropped while tasks spawned in this scope use it
tests/threads/e6008_capture_inner_block.mlx:39:43: error: MLX-E6008: `again` is changed in the loop around this task, while tasks of its last turn may still use it
tests/threads/e6008_capture_view.mlx:36:14: error: MLX-E6008: `list` is changed while tasks spawned in this scope use it
tests/threads/e6008_capture_view.mlx:86:41: error: MLX-E6008: `list` is changed by a `defer` of this scope, which runs while its tasks still use it
tests/threads/e6007_task_returns_borrow.mlx:16:65: error: MLX-E6007: a borrow of `outside` cannot be a task's result: give back a value, or what owns one
tests/threads/e6007_handle_escapes.mlx:7:29: error: MLX-E6007: a scope does not give back `Handle(u64)`, which is `@local`
tests/threads/e6001_no_extent_moves.mlx:16:17: error: MLX-E6001: use of moved value
tests/threads/e6002_spawn_move_in_loop.mlx:14:47: error: MLX-E6002: `box` is moved inside a loop: the next iteration would move it again
```

The second is a `var` declared outside the loop that spawns: declare it
in the loop's body, and each turn has its own. The third changes a list
whose view a task has: neither the end of the block the view was bound in
nor a `join` ends the hold, so change the list behind the scope. The handle's message is
followed by one or two of `MLX-E7011` in `std/src/task.mlx`, of the
instance that could not be made.

`MLX-E4016`: a task's block has no place outside std.task, and a task no
place outside a scope:

```text
tests/threads/e4016_task_param.mlx:6:8: error: MLX-E4016: a `@Task` parameter can be declared only by std.task's primitives
tests/threads/e4016_free_spawn.mlx:8:14: error: MLX-E4016: `task.spawn` outside a scope literal
```

A function that is to spawn takes the scope, `fn fill(s: *const
task.Scope, ...)`; what it captures moves or is copied, as it does not end
the scope.

`MLX-W7001`: a capture by copy of more than 4,096 bytes, said once per
capture: `` `big` (8192 bytes) is copied into the task's context ``. A
`const` of the function around the scope is captured by reference and is
not warned of.

The next three are found in the lowered program, in everything a task's
body can call, over any number of functions, and stand at the place that
does it:

```text
tests/threads/e7008_task_global.mlx:15:48: error: MLX-E7008: task `tests/threads/e7008_task_global.mlx:29:task` reaches global `total` (written at `tests/threads/e7008_task_global.mlx:44`) along `deep -> deeper`
tests/threads/e7008_address_ways.mlx:36:35: error: MLX-E7008: task `tests/threads/e7008_address_ways.mlx:36:task` reaches global `places`, which holds the address of `listed` (its address is taken at `tests/threads/e7008_address_ways.mlx:19`)
tests/threads/e7012_foreign_call.mlx:10:45: error: MLX-E7012: task `tests/threads/e7012_foreign_call.mlx:15:task` reaches the extern `abs` along `deep`; call it inside `unsafe`
tests/threads/e7015_turns_in_task.mlx:13:23: error: MLX-E7015: task `tests/threads/e7015_turns_in_task.mlx:11:task` reaches `std.turns.turn`, which works on the main thread's arena; use std.thread.Turns
tests/threads/e7015_turn_in_scope.mlx:21:19: error: MLX-E7015: `std.turns.turn` releases this thread's arena while tasks of this scope read `table` by reference
```

`MLX-E7008` (`ThreadReachesUnsynchronizedGlobal`): a plain module variable
that something writes, or whose address is taken where the compiler does
not follow it, in a function that a task reaches. The task runs beside
whatever else the program does, so it is a race. What to write instead:

- a number or a small struct the task only needs to know: a capture;
- a counter, a flag, a lock word: `@shared(T)`, used through the atomics;
- a table made at its first use: a `std.sync.Lazy(T)` in a `const` or a
  `var`, asked with `lazy.get { return make() }`;
- a table that grows: a `std.sync.Mutex(T, level)`, or `@shared(T)` under
  a lock of your own, in `unsafe` where it is held;
- a buffer for one computation: a local, or `threadlocal`.

A `threadlocal` stays when a task ends, and the next task on the worker
finds what lies there. So the code is also said where a task stores an
address in one, by its name or through its address (a binding, a method's
`self`) ("leaves an address in the threadlocal `last`, which the
next task on its worker finds"; tests/threads/e7008_threadlocal_address.mlx):
keep a value there, or a constant; a block of the heap that all tasks of
the worker use is written inside `unsafe`.

A variable that is only read is not said, whether it is declared `const`
or `var`. An `unsafe` around the use does not help: it is the variable
that says who may touch it. An error in a file of std means that the
function of std named last in the way is the main thread's alone; the
task's line is in the message, and the call belongs on the main thread.
Within std's own modules that the compiler is built with
(`codemap.layers`), which cannot say `@shared`, an `unsafe { }` around the
use is the word for it, with a comment that says what keeps the variable
for one thread at a time. `mlx4 --report=threads FILE` lists all of them,
one line a place (`E7008 PATH:LINE:COLUMN task ... reaches global ...`),
says how many there are and refuses nothing; `--report=threads-all` lists
them as if every function of the program were a task's body, which is how
`tools/check_std_reach.sh` holds std to the rule. `mlx-codemap threads FILE`
shows everything each task and thread comes to, by class and file: its
variables, the foreign functions, the `unsafe` blocks, the types whose
integers become addresses and the functions that index a `[*]T`.

`MLX-E7012` (`ForeignCallInThread`): a foreign function called outside
`unsafe`, over any number of functions. The compiler does not see what C
keeps in its own variables; an `unsafe` around the call says that the
function may run on any thread.

`MLX-E7015`: `std.turns`, or `std.thread`'s `Turns` in the body of a scope
whose tasks read the arena. A task gets its arena put back by std.task and
needs neither; a loop of frames opens its scope within the frame.

A program that holds a task also has no unread ownership warning: a
`MLX-W6002` or `MLX-W7005` in a function that is left in it is an error,
beside the warning:

```text
tests/threads/e6002_regime.mlx:12:18: error: MLX-E6002: this program runs tasks: W6002 at `tests/threads/e6002_regime.mlx:12` is an error
tests/threads/e6002_regime.mlx:21:39: error: MLX-E7007: this program runs tasks: W7005 at `tests/threads/e6002_regime.mlx:21` is an error
```

The same places in a function nothing calls stay warnings
(`tests/threads/w6002_regime_unreachable.mlx`).

## Safe Threads: `MLX-E7008`, `MLX-E7012`

A Safe Thread (`s.thread(T, options) { ... }`; `spec/00-language/
threads.xml`, "Tasks", and `spec/04-stdlib/thread.xml`, "SafeThreads")
has a thread of its own for as long as its scope is open. The rules for a
task's body hold for its body, with two differences. It takes nothing by
reference: what a task reads where it is, a thread copies or moves
(`tests/threads/e6001_thread_captures.mlx`), and a view into an owner it
does not take at all:

```text
tests/threads/e7006_thread_captures.mlx:31:60: error: MLX-E7006: `place` is a LOCAL `*u64` and cannot be captured by a thread
tests/threads/e7006_thread_view.mlx:23:80: error: MLX-E7006: `view` is a view into `frozen` and cannot be captured by a thread, which takes what it owns or a copy
tests/threads/e7006_thread_handle.mlx:10:78: error: MLX-E7006: `one` holds a LOCAL address, `Thread(u32)`, a `@local` type, and cannot be captured by a thread
```

A lock, a channel or a counter that several threads are to use goes behind
an owner that each has a clone of: `std.sync.Shared(Mutex(...))`.

What its code reaches is held to a task's rules (above), in the program and
in std:

```text
tests/threads/e7008_thread_global.mlx:35:19: error: MLX-E7008: thread `tests/threads/e7008_thread_global.mlx:34:thread` reaches global `total` (written at `tests/threads/e7008_thread_global.mlx:51`)
tests/threads/e7008_drop_entry.mlx:13:46: error: MLX-E7008: thread `tests/threads/e7008_drop_entry.mlx:20:thread` reaches global `dropped` (written at `tests/threads/e7008_drop_entry.mlx:13`) along `deinit`
std/src/diagnostics.mlx:1046:8: error: MLX-E7008: thread `tests/threads/e7008_thread_timeline.mlx:13:thread` reaches global `frameCount` (written at `std/src/diagnostics.mlx:1047`) along `frameBegin`
tests/threads/e7012_thread_foreign.mlx:28:24: error: MLX-E7012: thread `tests/threads/e7012_thread_foreign.mlx:27:thread` reaches the extern `rand`; call it inside `unsafe`
```

The fixtures are in the last part of `tests/run_tasks.sh`.

A thread that does not end once its scope has asked it to is no error of
the compiler's: the program ends with status 70 and a report that names
the thread and its line (`spec/04-stdlib/thread.xml`, "End";
`tests/threads/thread_stop_deadline.mlx`).

## `MLX-E7016`, `MLX-E7017`, `MLX-E7018`: the rules against deadlocks

`spec/00-language/threads.xml`, "Deadlocks", is the text;
[Locks and waits](memory-and-concurrency.md#locks-and-waits) the
introduction. All three are found in the lowered program, over any number
of functions, stand at the call that breaks the rule, and end with a
`help:` line. `tests/run_tasks.sh` holds the fixtures.

`MLX-E7016`: while a lock's guard is live, something is called that waits
for tasks or for another thread, or a block the function was given:

```text
tests/threads/e7016_join_under_guard.mlx:25:9: error: MLX-E7016: `deep` waits for tasks (join, through `deeper -> parallel_for`) while guard `guard` is live
tests/threads/e7016_join_under_guard.mlx:71:31: error: MLX-E7016: `receive` waits for another thread (sibling) while guard `guard` is live
tests/threads/e7016_drop_under_guard.mlx:21:11: error: MLX-E7016: `deinit` of `waits` waits for another thread (sibling) while guard `guard` is live
tests/threads/e7016_block_under_guard.mlx:14:9: error: MLX-E7016: block `body` is called while guard `guard` is live
tests/threads/e7016_block_under_guard.mlx:47:15: error: MLX-E7016: this block waits for tasks (join, through `parallel_for`) in `call`, which runs its block as the holder of a LEAF lock
```

Take what the wait needs out of the lock, end the guard (`g.deinit()`, or
a block of its own around it), then wait. A value whose `deinit` waits and
that is declared after the guard is dropped before it: declare it before
the lock is taken. `while a guard is live` without a name is a guard on
its way: a result under a `defer`, an argument before its call.

`MLX-E7017`: a lock is taken whose level is not above the one of a guard
that is live; the same lock again, two of one level, and any under a
leaf, are cases of it:

```text
tests/threads/e7017_relock.mlx:20:30: error: MLX-E7017: locking level 3 while guard `guard` of level 3 is live
tests/threads/e7017_order_through_call.mlx:27:11: error: MLX-E7017: locking level 2 while guard `guard` of level 7 is live (through `takesLow -> lock`)
tests/threads/e7016_block_under_guard.mlx:43:15: error: MLX-E7017: locking level 1 in `call`, which runs its block as the holder of a LEAF lock (through `lock`)
```

`MLX-E7018`: a task comes to a wait that another thread or task ends; or
a function says less of how it waits than it does:

```text
tests/threads/e7018_channel_in_task.mlx:18:79: error: MLX-E7018: task `tests/threads/e7018_channel_in_task.mlx:28:task` reaches `Channel(u64).receive`, a wait for another task or thread, along `receives -> take -> receive`
tests/threads/e7018_mark_hides_wait.mlx:14:10: error: MLX-E7018: `bounded` is declared `blocking(bounded)` and reaches a sibling wait (through `waits -> wait`)
tests/threads/e7018_unmarked_raw_wait.mlx:8:24: error: MLX-E7018: `waits` calls a raw wait and declares no blocking kind
```

A pipeline of tasks over channels is refused: give a stage a thread, or
make it a loop over the items. In a function that declares a kind,
`unsafe` around the call takes the answer for the wait from the compiler;
the run-time checks of std.sync and std.task stay behind it.

## `MLX-E4001` (`TypeMismatch`): tuple return arity

The guide's table cites `tests/09_type_errors.mlx` for `MLX-E4001`, but a
distinct and non-obvious use of the same code is a multi-return arity
mismatch. `tests/119_multi_return_arity_error.mlx` declares a function whose
return type is a two-element tuple and returns three values instead:

```mlx
fn broken() -> (u8, u8) {
    return -> (1, 2, 3)
}

fn main() -> u8 {
    return 0
}
```

(`tests/119_multi_return_arity_error.mlx`)

This is grounded directly in the bootstrap compiler's semantic analyzer, not
inferred: `compiler/bootstrap/semantic/control_flow/return.zig`'s
`analyzeTupleReturn` special-cases a `return -> (...)` tuple literal against
a tuple-typed function return, and reports the arity mismatch with the exact
code `4001`:

```zig
const count = sema.ast_tree.extra_data[expression.data.lhs];
if (count != expected_fields.len) {
    try sema.reportError(4001, .sema, sema.ast_tree.tokens[expression.main_token].start, "Returned tuple has the wrong number of values");
}
```

(`compiler/bootstrap/semantic/control_flow/return.zig`)

So a tuple-return arity mismatch is folded into `TypeMismatch` rather than
getting its own code — there is no separate "arity" diagnostic in
`spec/02-compiler/diagnostics/codes.xml`, and this repository's own rule
against inventing behavior means this page states that as what the source
shows, not as an assumption. The same function also reports `4001` for a
per-value type mismatch inside a returned tuple, and `4002`
(`IntegerOutOfRange`) if a comptime-integer tuple element doesn't fit its
declared slot's type — both in the same file, immediately below the arity
check.

## `MLX-E3003`/`MLX-E3004` internals: the self-hosted module loader's error accounting

The guide's table already cites fixtures for `MLX-E3003` (`PrivateDeclaration`,
`tests/76_import_private_error.mlx`) and `MLX-E3004` (`ImportNotFound`,
`tests/77_import_not_found_error.mlx`). `tests/158_selfhost_module_errors_runtime.mlx`
exercises the same two error classes from inside the self-hosted compiler's
own module loader (`compiler/selfhost/modules.mlx`), which is useful
precisely because it shows the *internal bookkeeping* those single-feature
fixtures don't: module counts, per-module state, and total error counts.

Its private-access case drives the loader against
`tests/modules/157_private_root.mlx`:

```mlx
const values = @import("./157_values.mlx")
const stolen = values.secret
```

(`tests/modules/157_private_root.mlx`), where `157_values.mlx` declares
`secret` without `pub`:

```mlx
pub const Byte = u8
pub const answer: Byte = 42
const secret: Byte = 7
```

(`tests/modules/157_values.mlx`)

The driving assertions in `158_selfhost_module_errors_runtime.mlx` show
*where* in the pipeline this gets caught — not at parse/prepare, but at
declaration analysis:

```mlx
const private_loader = modules.initLoader(allocator, @ptrCast([*]const u8, "std/src"), 7, null)
const private_root = modules.loadRoot(private_loader, @ptrCast([*]const u8, "tests/modules/157_private_root.mlx"), 34)
if private_root == modules.NONE || modules.totalErrors(private_loader) != 0 { return 1 }
var private_types = types.init(allocator)
var private_symbols = symbols.initStore(allocator, 16)
if modules.prepare(private_loader, &private_types, &private_symbols) != 0 { return 2 }
if modules.analyzeDeclarations(private_loader, &private_types, &private_symbols) == 0 { return 3 }
```

(`tests/158_selfhost_module_errors_runtime.mlx`)

Read as assertions: `loadRoot` and `prepare` must both succeed with zero
errors (the private access isn't a load-time or name-resolution-time
failure — `stolen` does resolve to a real declaration), and it's
specifically `analyzeDeclarations` that must report a nonzero error count,
consistent with `codes.xml` fixing `MLX-E3003`'s phase as `resolve`.

Its missing-import case is symmetric, driving the loader against
`tests/modules/157_missing_root.mlx`:

```mlx
const missing = @import("./does-not-exist.mlx")
```

(`tests/modules/157_missing_root.mlx`), and this time asserting on the
loader's module table directly:

```mlx
const missing_loader = modules.initLoader(allocator, @ptrCast([*]const u8, "std/src"), 7, null)
const missing_root = modules.loadRoot(missing_loader, @ptrCast([*]const u8, "tests/modules/157_missing_root.mlx"), 34)
if missing_root == modules.NONE || modules.totalErrors(missing_loader) == 0 { return 4 }
if modules.moduleCount(missing_loader) != 2 { return 5 }
if modules.moduleAt(missing_loader, 1).*.state != modules.State.failed { return 6 }
```

(`tests/158_selfhost_module_errors_runtime.mlx`)

This documents something the simple `tests/77_import_not_found_error.mlx`
fixture can't, by itself: a failed `@import` still allocates a module-table
entry (`moduleCount` is `2` — the root plus a stub for the unresolved
import) and that entry is left in an explicit `failed` state rather than
being silently dropped from the table, which is how the loader is able to
report a nonzero `totalErrors` while still letting the rest of the root
module's declarations be analyzed.

## `MLX-E5001`/`MLX-E5002`: three worked comptime-diagnostic cases

The guide cites `tests/233_selfhost_comptime_diagnostic_runtime.mlx` for
`MLX-E5002` (`ComptimeBranchQuotaExceeded`) without a worked example. The
fixture actually drives the self-hosted compiler's comptime evaluator
(`compiler/selfhost/comptime.mlx`) through three distinct outcomes in one
file, and its own comments are explicit about the code-selection logic
being tested — worth quoting rather than paraphrasing:

**1. Branch-quota exhaustion must report `MLX-E5002`, not the generic
`MLX-E5001`.** The comment states the intent directly:

```mlx
// A comptime-evaluable expression that exhausts a deliberately tiny
// branch quota must be distinguished from a generically unsupported
// expression so callers can report MLX-E5002 instead of MLX-E5001.
const quota_source = "const value = 1 + 2 + 3\n"
...
const exhausted = comptime_module.evaluate(quota_source, quota_tokens, &quota_nodes, &quota_types, &quota_symbols, &quota_scope, quota_initializer, 1)
if comptime_module.isValid(exhausted) { return 2 }
if exhausted.reason != comptime_module.Reason.quota_exceeded { return 3 }
```

(`tests/233_selfhost_comptime_diagnostic_runtime.mlx`) — note the last
argument to `evaluate` here is `1`, a deliberately starved branch-step
budget for evaluating `1 + 2 + 3`, and the assertion is on
`comptime_module.Reason.quota_exceeded` specifically, not just "evaluation
failed."

**2. A generically unsupported comptime expression keeps the default
"unsupported" reason.** Evaluating a string literal where a numeric constant
is expected, with a generous budget (`1000000`), still fails, but with a
different `Reason`:

```mlx
// A generically unsupported comptime expression keeps the default
// "unsupported" reason, not "quota_exceeded".
const bad_source = "const value = \"not a number\"\n"
...
const unsupported = comptime_module.evaluate(bad_source, bad_tokens, &bad_nodes, &bad_types, &bad_symbols, &bad_scope, bad_initializer, 1000000)
if comptime_module.isValid(unsupported) { return 5 }
if unsupported.reason != comptime_module.Reason.unsupported { return 6 }
```

(`tests/233_selfhost_comptime_diagnostic_runtime.mlx`)

Together, cases 1 and 2 are what ground this page's summary of the code
split: the evaluator's `Reason` enum distinguishes `quota_exceeded` from
`unsupported` internally, which is the mechanism that lets the compiler
choose `MLX-E5002` over the generic `MLX-E5001` (`ComptimeRuntimeDependency`)
specifically for the quota case, per the file's own comment. This page
does not assert that `Reason.unsupported` maps 1:1 onto `MLX-E5001`
specifically — `codes.xml` names `MLX-E5001` `ComptimeRuntimeDependency`,
which reads as a narrower condition (a comptime expression depending on a
runtime value) than "generically unsupported," and the test doesn't state
that mapping explicitly, so it isn't repeated as fact here.

**3. A comptime-unevaluable enum discriminant must now be rejected, not
silently dropped.** The third case is a full sema pass, not just an
evaluator call, and its comment documents a behavior change:

```mlx
// An enum whose explicit discriminant cannot be evaluated at compile
// time must now be rejected instead of silently discarding the type.
const enum_source = "const Bad = enum(u16) {\none = 1 / 0\ntwo\n}\n"
...
if sema.analyzeDeclarations(enum_source, enum_tokens, &enum_nodes, enum_root, &enum_types, &enum_symbols, &enum_scope) == 0 { return 9 }
```

(`tests/233_selfhost_comptime_diagnostic_runtime.mlx`)

The discriminant expression is `1 / 0` — comptime division by zero, which
`spec/00-language/memory-model.xml` fixes as a compile error
(`<DivisionByZero safe="trap" comptime="compile error"/>`, see
[docs/reference/memory-and-concurrency.md](memory-and-concurrency.md)).
`analyzeDeclarations` must return a nonzero error count here too. Neither
the test nor its comment names a specific `MLX-E####` code for this case, so
this page names the rule it enforces (comptime division-by-zero in an enum
discriminant is a compile error, and the enum declaration must be rejected
rather than have its bad discriminant silently ignored) without assigning
it a code number that isn't in evidence.

## `MLX-E2004` worked example: the trace/statement-terminator fixture

The guide's table already cites `tests/230_trace_syntax_error.mlx` for
`MLX-E2004` (`InvalidStatementTermination`) but has no room in a table row
for a worked example. The fixture is a two-line function with a trailing
semicolon on its `return` statement:

```mlx
// The trace reports the invalid statement terminator below.
fn main() -> u8 {
    return 0;
}
```

(`tests/230_trace_syntax_error.mlx`)

Mlx statements are newline/brace-terminated, not semicolon-terminated (no
fixture or spec chapter in this guide's scope introduces `;` as a statement
terminator), so the trailing `;` after `return 0` is the invalid statement
termination the parser rejects with `MLX-E2004`. The fixture's own comment —
"the trace reports the invalid statement terminator below" — signals this
is also a diagnostic-*rendering* fixture (checking that the compiler's
trace/pointer output lands on the `;`), not merely a
does-it-fail-to-compile check; that rendering aspect is orthogonal to the
code itself, which is why `run_error.sh`'s grep-for-the-code check is the
right level of verification for it (as for every other fixture on this
page), rather than asserting on the exact trace text.
