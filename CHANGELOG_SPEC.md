# Mlx 1.0 specification rebuild notes

This rebuild incorporates the latest normative decisions:

- `@move(value)` is the explicit value-transfer intrinsic.
- `@nocopy` is a compiler intrinsic type constructor, not a keyword/modifier.
- Required forms include `@nocopy(u8)`, `@nocopy(struct) { ... }`, `@nocopy(enum(u8)) { ... }`, `@nocopy(union) { ... }`, and `@nocopy(union(enum(u8))) { ... }`.
- Copyability propagates through by-value aggregate containment.
- Sema tracks Uninitialized/Initialized/Moved/PartiallyMoved states.
- No copy/move constructors or implicit destructors exist.
- Compiler diagnostics are structured and stable-code based (`MLX-E####`/`MLX-W####`) with JSON output and `mlx explain`.
- `unsafe {}` defines explicit raw-safety permission boundaries.
- Error-union results cannot be silently discarded; intentional error discard uses `@discardError`.
- JSON and XML are pure Mlx stdlib modules (`std.json`, `std.xml`).
- Wayland has no compiler/build schema builtin. Canonical Wayland XML is consumed during Stage-0/1 stdlib construction, producing native `std.wayland` client and server support for Linux/BSD/brixOS.

- Arbitrary-width integers are now normative for every `uN`/`iN`, 1..4096 bits.
- Added `<<`, `>>`, `<<=`, `>>=`, wrapping-count shifts (`<<%`, `>>%`) and saturating left shifts (`<<|`, `<<%|`) with assignment forms.
- Added the complete shift-combine algebra, including `^<<`, `|<<`, `&<<`, `>>|`, `|>>`, `<<^`, arithmetic shift-combine forms, and all valid compound assignments.
- Compound assignments evaluate their destination exactly once.
- Added normative LIR and diagnostics for shift/count/overflow/operator failures.

- An array's length is any integer known at compile time, a function's own constants and comptime parameters included, wherever a length is written (`types.xml`, Arrays; `comptime.xml`, LocalConstants). A length that is not known at compile time is `MLX-E5001`, a negative one `MLX-E4001`; no array type and no binding is given a size by default, and a binding's written type that does not resolve does not compile. A name declared in a function hides the module's declaration of that name in compile-time evaluation too.
- An integer known at compile time keeps its integer type and is exact: operators work at the type's width, comparisons by value; an overflow, a division by zero, a shift count out of range (`MLX-E4012`) or a left shift that loses bits (`MLX-E4013`) where a value has to be known, and a constant that does not fit its type, are compile errors, never wrapped values (`comptime.xml`, Integers). A defer's body and a generic function's signature name what is in scope where they are written; a comptime parameter's run-time argument, a marked condition, a reflection builtin's name, a pointer's alignment (a power of two, `MLX-E7002`) and a sentinel that are not known at compile time are `MLX-E5001`; `[_]T` takes the length of an array of T only; an array type has no sentinel, and one whose size cannot be counted is refused (`types.xml`).
- A defer's block is a scope of its own. An enum's or error set's value, an optional, a bool and a type are no integers (no length, no arithmetic); integer types that do not mix do not mix at compile time either; the saturating, count-wrapping and shift-combine operators are worked out. An integer literal of 2^64 or more is refused; a value of a type wider than 64 bits outside -2^63 to 2^64 - 1 is computed at run time and refused where it must be known; a known `@intCast` out of range is `MLX-E4002`; a comptime argument its parameter's type does not hold is `MLX-E4001`. Reflection builtins take a constant's name and say a missing field (`MLX-E5005`); `@setEvalBranchQuota` takes a known quota; a `@compileError` reached in a generic instance is `MLX-E5003` (`comptime.xml`, Integers, LocalConstants, Pruning).
- Every condition known at compile time decides what is generated, marked or not: an `if` over a function's constant, a `match` over a known subject, the right side of `&&` and `||` a known left side decides, a loop never entered; what it removes is not checked. A comptime parameter's argument has a kind and an integer type the parameter takes, a generic type's and a forwarded one's too (`MLX-E4001`) (`comptime.xml`, Pruning, LocalConstants).
- Checked `+ - *`, their assignment forms, unary `-` and signed `/` trap on overflow at run time at every width: the exception for integers of 64 bits and wider (`operators.xml`, Arithmetic, the rule `WideRuntimeUnchecked`; `memory-model.xml`, Overflow `wideRuntime`) is removed. Arithmetic meant modulo 2^N is written `+% -% *%`.
- Inline assembly is in the language: `@asm(T, TEXT, ..., ITEM, ...)` (`spec/00-language/asm.xml`), Intel syntax, assembled by the compiler itself, inside `unsafe`. Operands are named and typed (`in`, `spent`, `out`, `inout`, `scratch`, `flag`, `const`, `symbol`); a result is matched to the value's field by its name. What an instruction reads and writes is known: a register changed and not named, one read that holds nothing, a result never written, a stack that does not end where it began are errors at their line of the text (`MLX-E8010` to `MLX-E8013`). x86-64 only so far: reached on another processor it is `MLX-E9001`, so it stands in a branch for its processor, with Mlx code beside it.
