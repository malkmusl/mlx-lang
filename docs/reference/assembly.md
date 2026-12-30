# Inline assembly: `@asm`

**Spec:** [`spec/00-language/asm.xml`](../../spec/00-language/asm.xml)
(every rule, every message). **Source test:** `921_asm_page_runtime.mlx`
holds the examples of this page and runs them.

`@asm` puts the processor's own instructions into a function. The compiler
assembles them itself, and it knows what every instruction reads and
writes: forget a register, a result or a `pop`, and the compile fails at
the line of the assembly where it happens.

```mlx
const Wide = struct { low: u64, high: u64 }

// a * b, all 128 bits.
pub fn mulWide(a: u64, b: u64) -> Wide {
    return unsafe { @asm(Wide, "mul {b}",
        .low = inout(rax, a),
        .high = out(rdx),
        .b = in(reg, b)) }
}
```

Read it as: the value is a `Wide`; the text is one instruction; `mul`
multiplies `rax` by its operand and leaves the product in `rdx:rax`. So
`a` goes into `rax` and `low` comes out of it, `high` comes out of `rdx`,
and `b` lies in whatever register the compiler has free. An `@asm` stands
inside `unsafe`, around the assembly alone.

## The parts

`@asm(T, TEXT, ..., ITEM, ...)`

- **`T`** is the type of the value: `void`, one integer, pointer or float,
  a struct whose fields are the results, or `noreturn`.
- **The text** is Intel syntax, as the processor's manual has it: the
  destination first (`add rax, rcx` is `rax += rcx`), `[rdi + rcx*8 + 16]`
  memory, one instruction on a line. A string literal runs over as many
  lines as it needs. `//` starts a comment.
- **The items** are the operands, `clobber(...)` and `features(...)`.

| Operand | What it says |
| --- | --- |
| `.x = in(PLACE, value)` | the text reads it and leaves the register as it was |
| `.x = spent(PLACE, value)` | the text reads it and may change the register; nothing comes back |
| `.x = out(PLACE)` | a result |
| `.x = inout(PLACE, value)` | a value going in, a result coming out of the same register |
| `.x = scratch(PLACE)` | a register for the text's own use |
| `.x = flag(CONDITION)` | a `bool` result: the condition (`c`, `z`, `l`, `a`, ...) at the end of the text |
| `.X = const(value)` | a number known at compile time, written into the text |
| `.X = symbol(NAME)` | a constant or a variable of the module, or an `export fn` |

`PLACE` is `reg` (the compiler picks a general register), `vec` (it picks
an xmm register), or one register by name: `rax`, `r12`, `xmm3`. Take
`reg` and `vec` unless the instruction wants a certain register: the count
of `shl {x}, cl` is `.n = in(rcx, n)`. (With `reg` it is refused, wherever
the compiler would have put it.)

In the text `{x}` is the operand in its type's width: `eax` for a `u32`,
`rax` for a `u64`. `{x:8}`, `:16`, `:32` and `:64` are its other views,
`{x:128}` and `{x:256}` a vector register's.

How wide memory is, the register beside it says: `mov eax, [rdi]` reads
four bytes. Where there is none, a word does: `byte`, `word`, `dword`,
`qword`, `xmmword` or `ymmword` before the address (`mov qword [rdi], 5`,
`movzx eax, byte [rsi]`; `qword ptr [rdi]` is the same). Leaving it out is
an error, never a guess. Numbers are Mlx's: `64`, `0x40`, `1_000`.

A result is matched by its **name** to the struct's field, so two results
cannot be exchanged by their order.

## Values in and out

```mlx
const Answer = struct { eax: u32, ebx: u32, ecx: u32, edx: u32 }

pub fn cpuid(leaf: u32, subleaf: u32) -> Answer {
    return unsafe { @asm(Answer, "cpuid",
        .eax = inout(rax, leaf),
        .ebx = out(rbx),
        .ecx = inout(rcx, subleaf),
        .edx = out(rdx)) }
}
```

`rbx` belongs to the caller by convention; the compiler saves it because
the operand names it. A text never saves registers for others.

A loop. A label is a name with a colon, and belongs to its text alone.

```mlx
pub fn sum(values: [*]const u64, count: usize) -> u64 {
    return unsafe { @asm(u64, "
            xor {total:32}, {total:32}
            test {left}, {left}
            jz done
        next:
            add {total}, [{at}]         // one word
            add {at}, 8
            dec {left}
            jnz next
        done:
        ",
        .total = out(reg),
        .at = spent(reg, values),
        .left = spent(reg, count)) }
}
```

`at` and `left` are `spent` because the loop changes them. As `in` the
compile would fail at the `add` that moves `at`.

A slice goes in as its pointer and its length:

```mlx
pub fn copy(to: [*]u8, from: []const u8) -> void {
    unsafe { @asm(void, "rep movsb",
        .to = spent(rdi, to),
        .from = spent(rsi, from.pointer),
        .count = spent(rcx, from.length)) }
}
```

## Flags

```mlx
const Sum = struct { value: u64, carry: bool }

pub fn addCarry(a: u64, b: u64) -> Sum {
    return unsafe { @asm(Sum, "add {value}, {b}",
        .value = inout(reg, a),
        .b = in(reg, b),
        .carry = flag(c)) }
}
```

There is nothing to say about flags otherwise: the compiler takes them as
lost after every `@asm`. The same holds of memory. Everything the program
stored is there when the text starts, and is read again after it.

## A whole function

A function in assembly is a function whose body is one `@asm`. The
compiler makes its entry, saves what `clobber` names and returns; the text
has no `ret` and no `push rbx`. `noinline` keeps it one copy.

Tables are constants of the module, named with `symbol`: `[{K}]` is what
lies there, `[{K} + 16]` what lies 16 bytes on, `lea rax, [{K}]` its
address. The compiler aligns them (16 bytes and more to 16 at least), so
`paddd` may take one from memory. No register stands beside a symbol:
take the address first, then `[rax + rcx*4]`.

```mlx
const K = [4]u32{ 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5 }

// `count` times four words of `data` plus K, to `out`.
pub noinline fn addK(out: [*]u32, data: [*]const u32, count: usize) -> void {
    unsafe { @asm(void, "
            test rdx, rdx
            jz done
            .balign 16
        next:
            movdqu xmm0, [rsi]
            paddd xmm0, [{K}]
            movdqu [rdi], xmm0
            add rsi, 16
            add rdi, 16
            dec rdx
            jnz next
        done:
        ",
        .out = spent(rdi, out), .data = spent(rsi, data), .count = spent(rdx, count),
        .K = symbol(K), clobber(xmm0)) }
}
```

## Macros

`.macro`, `.irp`, `.rept`, `.if` and `.set` are GNU as's. A macro's
parameters are written as operands are, `{name}`. A label in a macro is a
number, which may repeat: `1b` is the last `1:` before, `2f` the next `2:`
after. Several texts are read as one, so macros that more than one
function uses stand in a constant.

```mlx
const MIX = "
    .macro mix x, y, z, count
        add {x}, {y}
        xor {z}, {x}
        rol {z}, {count}
    .endm
"

const Quarter = struct { a: u32, b: u32, c: u32, d: u32 }

// ChaCha20's quarter round.
pub fn quarterRound(q: Quarter) -> Quarter {
    return unsafe { @asm(Quarter, MIX, "
            mix {a}, {b}, {d}, 16
            mix {c}, {d}, {b}, 12
            mix {a}, {b}, {d}, 8
            mix {c}, {d}, {b}, 7
        ",
        .a = inout(reg, q.a), .b = inout(reg, q.b),
        .c = inout(reg, q.c), .d = inout(reg, q.d)) }
}
```

`const` takes comptime parameters, and `.rept` and `.if` can ask them, so
one function gives an instance for each value:

```mlx
// x * 2^N + 1.
pub fn doubled(comptime N: usize, x: u64) -> u64 {
    return unsafe { @asm(u64, "
            .rept {N}
            add {x}, {x}
            .endr
            inc {x}
        ",
        .x = inout(reg, x), .N = const(N)) }
}
```

## Instructions not every processor has

What every x86-64 processor has (SSE2 and below, and the system
instructions) needs no word. Anything newer is named with `features`, and
whoever calls the function has asked the processor first:

```mlx
const Random = struct { value: u64, ok: bool }

// The caller asked: cpuid(1, 0).ecx has bit 30.
pub fn random() -> Random {
    return unsafe { @asm(Random, "rdrand {value}",
        .value = out(reg), .ok = flag(c), features(rdrand)) }
}
```

Without `features(rdrand)` the compile fails with `MLX-E8003`. The
compiler does not ask the processor for you.

## Calling a function, and not coming back

`call {f}` calls an `export fn`; `clobber(sysv)` names everything such a
call loses, and the arguments are `spent` in the convention's registers:

```mlx
export fn add(a: u64, b: u64) -> u64 { return a + b }

pub fn addThere(a: u64, b: u64) -> u64 {
    return unsafe { @asm(u64, "call {add}",
        .result = out(rax), .a = spent(rdi, a), .b = spent(rsi, b),
        .add = symbol(add), clobber(sysv)) }
}
```

A text that does not come back has the type `noreturn`, and it alone may
set `rsp` and `rbp` and jump out:

```mlx
pub fn enter(entry: usize, stack: usize) -> noreturn {
    unsafe { @asm(noreturn, "
            mov rsp, {stack}
            xor ebp, ebp
            jmp {entry}
        ",
        .entry = in(reg, entry), .stack = in(reg, stack)) }
}
```

## Other processors

There is an assembler for x86-64 only. Everywhere else an `@asm` that is
reached is `MLX-E9001`, so it stands in a branch for its architecture with
Mlx code beside it. A branch that is not taken is only parsed:

```mlx
// The number of the lowest bit set in x, which is not 0.
pub fn lowestBit(x: u64) -> u64 {
    if comptime builtin.arch == builtin.Arch.x86_64 {
        return unsafe { @asm(u64, "bsf {r}, {x}", .x = in(reg, x), .r = out(reg)) }
    } else {
        var rest = x
        var number: u64 = 0
        while rest & 1 == 0 {
            rest = rest >> 1
            number += 1
        }
        return number
    }
}
```

The largest example is std.crypto: `std/src/crypto/x86_64/*.mlx` holds its
ciphers, hashes and fields as whole functions, each beside its Mlx form in
`std/src/crypto`, and `tools/check_crypto.sh` asks both the same questions.

## What the compiler says

The place is the line and the column in the assembly, not of the `@asm`.

```text
wide.mlx:5:36: error: MLX-E8012: `mul` writes rdx, which this @asm does not name
wide.mlx:5:36: help: an operand with the place rdx for a result, `clobber(rdx)` when it is lost
sum.mlx:7:13: error: MLX-E8012: `add` writes `at`, an `in` operand
sum.mlx:7:13: help: `spent` when its new value is not wanted, `inout` when it is
mix.mlx:9:13: error: MLX-E8010: `mix` takes 4 arguments, 3 given
save.mlx:4:9: error: MLX-E8013: the text ends 8 bytes deeper in the stack than it started
```

| Code | What it is about |
| --- | --- |
| `MLX-E8010` | the text: an unknown instruction, operands it does not take, a number that does not fit, a label that is not there, a macro |
| `MLX-E8011` | the operands: an unknown name, one never used, a type no register takes, two in one register, a result the type has no field for |
| `MLX-E8012` | the effects: a register changed and not named, an `in` changed, a result not written on some way, a register or a flag read that holds nothing, a store through a `*const` |
| `MLX-E8013` | the stack and the way through: a push without its pop, a jump out of the text, an instruction nothing reaches |
| `MLX-E8003` | an instruction whose feature is not named |
| `MLX-E7004` | an `@asm` outside `unsafe` |
| `MLX-E5001` | a text or a `const` that is not known at compile time |
| `MLX-E9001` | a processor there is no assembler for |

## What it does not check

Whether an address is mapped, aligned and long enough; whether the
processor has the features named; what a system instruction does to the
machine. That is what `unsafe` around it says.

Not in the language: data in a text (`.byte`, `.quad`: a table is a
constant, an unknown instruction is added to the assembler), a function
without a frame, a text that returns on another stack, x87, MMX and
AVX-512. An `@asm` has no value at compile time.

`r14` and `r15` hold the thread's value arena and its thread-local
variables. A text may use them after `clobber(r14, r15)`; the compiler
keeps and restores them, and such a text calls nothing outside itself.

## For those who know another assembler

| Elsewhere | here |
| --- | --- |
| `mov rax, [rip + K]`, `[rel K]` | `mov rax, [{K}]`, with `.K = symbol(K)` |
| `mov rax, offset K` | `lea rax, [{K}]` |
| `; comment`, `# comment` | `// comment` |
| `0Fh`, `017` | `0x0F`, `0o17` |
| `movsxd`, `cqo`, `movdqa`, ... | as the manual has them, in lower case |
| `\name` in a macro | `{name}` |
| `movq $5, 8(%rdi)` (AT&T) | `mov qword [rdi + 8], 5` |
| `movzbl`, `movslq`, `cltq` (AT&T) | `movzx`, `movsxd`, `cdqe` |

## For those who know GCC's

| GCC | here |
| --- | --- |
| `"=r"(x)`, `"r"(x)`, `"+r"(x)` | `.x = out(reg)`, `in(reg, x)`, `inout(reg, x)` |
| `"=&r"(x)` | `out(reg)`: a result never shares a register with a value going in |
| `"a"(x)`, `"=d"(x)` | `in(rax, x)`, `out(rdx)` |
| `"i"(N)` | `.N = const(N)`, `{N}` in the text |
| `"memory"`, `"cc"`, `volatile` | always so, no word |
| `%%rax`, `%k[x]`, `%b[x]` | `rax`, `{x:32}`, `{x:8}` |
| `"=@ccc"(x)` | `.x = flag(c)` |
| `"m"(x)` | the address: `in(reg, &x)`, and `[{x}]` in the text |

## Its tests

`tests/run_inline_assembly.sh` holds every error (`tests/asm/*.mlx`, each
message at its line and column) and this page's examples against the test
that runs them; `--levels` runs the tests below at every optimization
level, and `--random COUNT` as many programs of random functions with
texts among them, each function against the same one in Mlx alone
(`tools/assembler/random_functions.py`). `tools/check_assembler.sh`
compares the assembler with GNU as and llvm-mc in some 140 000
instructions and has the processor run every form it can, to see that it
reads and writes what the assembler says of it.

| Test | holds |
| --- | --- |
| `tests/900_asm_operands_runtime.mlx` | operands of every class, width and place |
| `tests/901_asm_saved_registers_runtime.mlx` | the values alive around a text, for each register it may take |
| `tests/902_asm_encoder_state_runtime.mlx` | what the compiler holds in registers and flags is read again after a text |
| `tests/903_asm_barrier_runtime.mlx` | stores before, loads after, two equal texts, a result nobody reads |
| `tests/904_asm_escape_runtime.mlx` | what becomes of an address a text is given |
| `tests/905_asm_copies_runtime.mlx` | labels in inline functions, generic instances, `defer`, loops |
| `tests/906_asm_symbols_runtime.mlx` | `symbol`: constants, variables, functions, addends, another module's (`tests/support/asm_other.mlx`) |
| `tests/907_asm_shared_object_runtime.mlx` | a shared object and plugins (with `tests/support/asm_shared_object.mlx`) |
| `tests/908_asm_arena_runtime.mlx`, `tests/909_asm_arena_signal_runtime.mlx` | `r14` and `r15`: values, thread-local variables, threads, signals during the text |
| `tests/910_asm_crash_line_runtime.mlx` | the line of the text in a crash report |
| `tests/911_asm_align_runtime.mlx` | `.balign`, the constants' alignment |
| `tests/912_asm_encodings_runtime.mlx`, `tests/913_asm_both_assemblers_runtime.mlx` | the bytes of every instruction, against GNU as and against `mlx-cc`'s assembler |
| `tests/914_asm_refusals_runtime.mlx`, `tests/915_asm_effects_runtime.mlx` | the assembler's messages, and what it reads out of a text (`tests/support/asm_text.mlx` asks it) |
| `tests/916_asm_threads_runtime.mlx`, `tests/920_asm_macros_runtime.mlx` | four threads at once; macros |
| `tests/917_asm_upper_halves_runtime.mlx` | `vzeroupper` after a text that needs it |
| `tests/918_asm_narrow_results_runtime.mlx` | narrow results and flags |
| `tests/919_asm_frames_runtime.mlx` | the stack: threads, handlers, recursion, large frames |
| `tests/921_asm_page_runtime.mlx` | this page's examples and the specification's |
| `tests/922_asm_vector_results_runtime.mlx` | results in several vector registers at once |
| `tests/923_asm_numbers_runtime.mlx` | the numbers of a text up to the limits of 64 bits |
| `tests/924_asm_instances_runtime.mlx` | the instances of a generic function, and what a text may lean on around it |
| `tests/938_webport_pixels_runtime.mlx` | a library written this way: the WebKit port's loops over pixels (`projects/webkit/port/mlx/pixels/x86_64.mlx`), with AVX2, with SSE2 and in plain Mlx, the same bits from all three |
