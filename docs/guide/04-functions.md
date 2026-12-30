# Functions

**Source tests:** `07_functions.mlx`, `08_type_annotations.mlx`,
`28_missing_function_return_type.mlx`, `29_function_return_type_mismatch.mlx`,
`30_function_call_arity.mlx`, `31_function_call_argument_type.mlx`,
`32_function_missing_return.mlx`, `34_void_return.mlx`,
`35_forward_function_call.mlx`, `115_multi_return_runtime.mlx`,
`116_multi_return_two_registers_runtime.mlx`, `130_function_pointer_runtime.mlx`,
`144_bootstrap_void_main_runtime.mlx`, `147_recursive_function_runtime.mlx`,
`188_inline_function_runtime.mlx`, `189_optimization_level_inline_runtime.mlx`,
`190_recursive_inline_guard_runtime.mlx`, `191_inline_multi_return_runtime.mlx`,
`192_inline_argument_once_runtime.mlx`, `193_inline_unsafe_accessor_runtime.mlx`,
`inline_in_generic_method_runtime.mlx` (with `support/inline_calls.mlx`),
`225_runtime_bounds_safety.mlx`

## Declaration syntax

A function declaration is `fn NAME(params) -> ReturnType { ... }`. The
canonical grammar (`spec/00-language/grammar.ebnf`) requires the `->` arrow;
some of the lowest-numbered fixtures in the suite predate that and omit it
(`fn main() u8 { ... }`), which the bootstrap compiler still accepts, but new
code should always write the arrow form.

```mlx
fn add(a: comptime_int, b: comptime_int) -> comptime_int {
    return a + b
}

fn main() -> comptime_int {
    const x = add(10, 5)
    return x
}
```

(`tests/07_functions.mlx` → 15)

Explicit types on parameters and locals are checked the same way as any
other binding:

```mlx
// Tests explicit i32 annotations and typed function calls; main returns 5 + 10 = 15.
```

(`tests/08_type_annotations.mlx`)

`pub` exposes a function to importers (see [Modules](10-modules.md)):

```mlx
pub fn main() u8 {
    return 7
}
```

## Return type and reachability checking

A function's return type must be spelled explicitly if it returns a value
(`tests/28_missing_function_return_type.mlx`), the returned expression's type
must match it (`tests/29_function_return_type_mismatch.mlx`), and every
reachable path through a non-`void` function must return
(`tests/32_function_missing_return.mlx`). A `void`-returning function may
simply fall off the end:

```mlx
// Tests calling a void function and returning normally from main; the expected exit code is 0.
```

(`tests/34_void_return.mlx`)

## Calls

Call arity and argument types are checked against the declaration:
`tests/30_function_call_arity.mlx` rejects a two-parameter function called
with one argument, and `tests/31_function_call_argument_type.mlx` rejects
passing a string where an `i32` is expected.

Functions may be called before their declaration appears in the file —
declaration order within a module does not matter:

```mlx
// Tests forward function resolution by calling later() before its declaration; main returns 9.
```

(`tests/35_forward_function_call.mlx`)

A function's return value can also simply be discarded by binding it and
never reading the binding again — nothing requires every call's result to be
used, and a `void`-returning `main` doesn't need to touch whatever a called
function handed back:

```mlx
fn touchReturnRegister() -> u8 {
    return 47
}

pub fn main() -> void {
    const value = touchReturnRegister()
}
```

(`tests/144_bootstrap_void_main_runtime.mlx`)

The self-hosted compiler also takes `_ = value`: the value is worked out and
dropped, with no name left over. The bootstrap compiler (`./mlx build mlx1`)
does not, so `compiler/` and `std/bootstrap/` keep binding a name:

```mlx
fn three() -> usize { return 3 }

pub fn main() -> u8 {
    _ = three()
    var count: usize = 0
    _ = count
    return 0
}
```

(`tests/support/discard.mlx`, which `tools/ensure_compiler.sh` also uses to
ask a compiler whether it knows `_ = value`)

An error union dropped this way still has to be handled: `_ = source()` is
`MLX-E4008` like `source()` alone, `_ = try source()` is fine.

## Recursion

Ordinary (self- and mutual-) recursion works without any special
declaration. Because declaration order doesn't matter (see above), two
functions can call each other directly:

```mlx
fn countdown(value: u8) -> u8 {
    if value == 0 { return 13 }
    return countdown(value - 1)
}

fn is_even(value: u8) -> bool {
    if value == 0 { return true }
    return is_odd(value - 1)
}

fn is_odd(value: u8) -> bool {
    if value == 0 { return false }
    return is_even(value - 1)
}

pub fn main() -> u8 {
    if !is_even(4) { return 1 }
    return countdown(3)
}
```

(`tests/147_recursive_function_runtime.mlx`)

## Multiple returns

A function can return a tuple directly, without wrapping it in a struct.
`return -> (a, b)` returns the tuple; the caller accesses members positionally
with `.0`, `.1`, …

```mlx
fn connect() -> (u8, u8) {
    return -> (7, 6)
}

fn main() -> u8 {
    const result = connect()
    return result.0 + result.1
}
```

(`tests/115_multi_return_runtime.mlx` → 13; see also
`tests/116_multi_return_two_registers_runtime.mlx`)

## Function pointers

A function pointer's type is `fn(ParamTypes...) -> ReturnType`; a
plain function name decays to a value of that type:

```mlx
fn increment(value: u8) -> u8 {
    return value + 1
}

fn apply(callback: fn(u8) -> u8, value: u8) -> u8 {
    return callback(value)
}

pub fn main() -> u8 {
    const callback: fn(value: u8) -> u8 = increment
    return apply(callback, 12)
}
```

(`tests/130_function_pointer_runtime.mlx` → 13)

A function pointer may be absent (`?fn(u8) -> u8`, compared with `null`
and called as `callback.?(1)`), kept in arrays (`[2]?fn(*S, u64) -> u64`)
and cast from and to a raw pointer in `unsafe`; the type is written out
where a builtin takes one, bare or under the type prefixes:
`@ptrCast(fn(u8) -> u8, raw)`, `@ptrCast([*]?fn(*S, u64) -> u64, slots)`.

(`tests/436_function_type_in_builtin_runtime.mlx` → 13)

A parameter of a function type may be a function type itself, or a tuple:
`?fn(*Color, ?fn(?[*]const u8, ?[*]u8) -> void, ?[*]u8) -> void` is a
function of three parameters, the second a function of two.

(`tests/443_function_type_parameters_runtime.mlx` → 13)

## Blocks

A function that wants a piece of its caller's code takes a block: a
parameter of the type `@Block(fn(A...) -> R)`, called like a function. The
caller writes the block where it gives it, and the block uses the caller's
own locals: it reads and changes them, nothing is copied and nothing is
allocated.

```mlx
fn each(comptime T: type, items: []const T, body: @Block(fn(T) -> void)) -> void {
    for item in items { body(item) }
}

fn fold(items: []const u32, first: u32, step: @Block(fn(u32, u32) -> u32)) -> u32 {
    var result = first
    each(items) |item| { result = step(result, item) }
    return result
}

pub fn main() -> u8 {
    const data = [4]u32{ 1, 2, 3, 4 }
    var total: u32 = 0
    each(data[0..4]) |item| { total += item }              // after the call: a trailing block
    each(data[0..4], |item: u32| { total += item })        // the same, as an argument
    if total != 20 { return 1 }
    if fold(data[0..4], 3, |sum, item| { sum + item }) != 13 { return 2 }
    return 13
}
```

(`tests/threads/block_foreach_runtime.mlx`,
`tests/threads/block_trailing_runtime.mlx` → 13)

- `return` ends the block's run, not the function around it, and no
  `break` or `continue` leaves a block. A body that is one expression
  gives that expression's value.
- `{ ... }` is a block without parameters: `retry(3) { connect() }`. In
  the head of an `if`, `while`, `for` or `match` a `{` begins the body, as
  ever; there a block goes into the parentheses: `if any(items, |x| { x > 3 }) {`.
- The type parameters a call can tell from its arguments may be left out,
  as `each` and `T` above: `T` is what `data[0..4]` says. This holds for
  every function with a `comptime T: type`.
- A block lives as long as the call it is given to. It is no value to
  keep (MLX-E4016): it is called, or given on to another parameter that
  takes a block. A callback that is kept is a function pointer, above.
- A block may run more than once, so it gives away nothing non-copyable
  it found outside (MLX-E6009), and it does not change the list it is
  walking (MLX-E6008, `std.owned.List.each`).

The rules are in `spec/00-language/blocks.xml`.

## `inline`/`noinline`

The `inline` and `noinline` modifiers are a request/veto, not a semantic
guarantee: `inline` asks the compiler to inline the call as a best effort,
`noinline` forbids it. Neither changes program behavior if the compiler
cannot honor `inline` (see `SPEC_CONFLICTS.md`, "Function inline modifier
strength").

```mlx
noinline fn identity(value: u8) -> u8 {
    return value
}

inline fn wrapper(value: u8) -> u8 {
    return identity(value)
}
```

(adapted from `tests/188_inline_function_runtime.mlx`; `noinline` is also
used in the runtime bounds-safety fixtures, e.g.
`tests/225_runtime_bounds_safety.mlx`, to force a real call boundary instead
of letting the optimizer prove the index in range)

`inline` also works on a method declared inside a struct, and across a
module boundary — the full fixture imports both an `inline` free function
and a struct with an `inline` method from another file:

```mlx
// tests/modules/188_inline.mlx
pub inline fn combine(left: u8, right: u8) -> u8 {
    return left + right
}

pub const Number = struct {
    value: u8

    pub inline fn current(self: Self) -> u8 {
        return self.value
    }
}
```

```mlx
const helper = @import("./modules/188_inline.mlx")

noinline fn identity(value: u8) -> u8 {
    return value
}

inline fn wrapper(value: u8) -> u8 {
    return identity(value)
}

inline fn narrow(value: usize) -> u8 {
    return @intCast(u8, value)
}

pub fn main() -> u8 {
    const number = helper.Number.{ .value = 8 }
    return wrapper(narrow(@intCast(usize, helper.combine(5, number.current()))))
}
```

(`tests/188_inline_function_runtime.mlx`, importing `tests/modules/188_inline.mlx`)

`noinline` composes with ordinary calls at any optimization level — nesting
several `noinline`/plain calls still produces the right result whether or
not the compiler would otherwise have inlined them:

```mlx
fn combine(left: u8, right: u8) -> u8 {
    return left + right
}

fn combineSix(a: u8, b: u8, c: u8, d: u8, e: u8, f: u8) -> u8 {
    return a + b + c + d + e + f
}

noinline fn identity(value: u8) -> u8 {
    return value
}

pub fn main() u8 {
    return identity(combine(combineSix(1, 2, 3, 4, 1, 1), 1))
}
```

(`tests/189_optimization_level_inline_runtime.mlx`)

A recursive `inline` function is still safe: per `compiler/selfhost/README.md`,
"recursive expansion is bounded and falls back to an ordinary call," so
`inline`-requesting a recursive function doesn't attempt infinite compile-time
expansion — the compiler expands it a bounded number of times and then emits
a normal call for the rest:

```mlx
inline fn countdown(value: u8) -> u8 {
    return if value == 0 { 13 } else { countdown(value - 1) }
}

pub fn main() u8 {
    return countdown(3)
}
```

(`tests/190_recursive_inline_guard_runtime.mlx`)

Inlining composes correctly with the other function features in this
chapter: an inline function can return a multiple-return tuple,

```mlx
inline fn coordinates() -> (u8, u8) {
    return -> (5, 8)
}

pub fn main() -> u8 {
    const point = coordinates()
    return point.0 + point.1
}
```

(`tests/191_inline_multi_return_runtime.mlx`)

an inline function's argument is still evaluated exactly once even if
evaluating it has a side effect — inlining never duplicates an argument
expression's side effects, even though it substitutes the argument value
into the callee's body:

```mlx
fn advance(value: *u8) -> u8 {
    value.* += 1
    return value.*
}

inline fn duplicate(value: u8) -> u8 {
    return value + value
}

pub fn main() -> u8 {
    var current: u8 = 5
    if duplicate(advance(&current)) != 12 { return 1 }   // (5+1) + (5+1), not (5+1)+(6+1)
    if current != 6 { return 2 }   // advance() only ran once
    return 13
}
```

(`tests/192_inline_argument_once_runtime.mlx`)

and an inline function may itself use `unsafe {}` internally — the unsafe
boundary is a property of the function body, not something inlining strips
or requires the caller to repeat:

```mlx
const Cell = struct { value: u8 }

inline fn read(pointer: *Cell) -> u8 {
    unsafe { return pointer.*.value }
}

pub fn main(arguments: [][*]const u8) -> u8 {
    var cell = Cell.{ .value = 17 }
    return read(&cell)
}
```

(`tests/193_inline_unsafe_accessor_runtime.mlx`)
