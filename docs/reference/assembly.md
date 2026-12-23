# Inline assembly: `@asm`

**Spec:** [`spec/00-language/asm.xml`](../../spec/00-language/asm.xml)
(every rule, every message). **Source test:** `921_asm_page_runtime.mlx`
holds the examples of this page and runs them.

> **State:** this is the language as it is decided. The compiler does not
> take `@asm` yet; this note and the spec's `implemented="no"` go when it
> does, and the tests named here come with it.

`@asm` puts the processor's own instructions into a function. The compiler
assembles them itself, and it knows what every instruction reads and
writes: forget a register, a result or a `popq`, and the compile fails at
the line of the assembly where it happens.

```mlx
const Wide = struct { low: u64, high: u64 }

// a * b, all 128 bits.
pub fn mulWide(a: u64, b: u64) -> Wide {
    return unsafe { @asm(Wide, "mulq %[b]",
        .low = inout(rax, a),
        .high = out(rdx),
        .b = in(reg, b)) }
}
```

Read it as: the value is a `Wide`; the text is one instruction; `mulq`
multiplies `rax` by its operand and leaves the product in `rdx:rax`. So
`a` goes into `rax` and `low` comes out of it, `high` comes out of `rdx`,
and `b` lies in whatever register the compiler has free. An `@asm` stands
inside `unsafe`, around the assembly alone.

## The parts

`@asm(T, TEXT, ..., ITEM, ...)`

- **`T`** is the type of the value: `void`, one integer, pointer or float,
  a struct whose fields are the results, or `noreturn`.
- **The text** is AT&T syntax, as GNU as reads it: the source first, the
  destination last, `$5` a number, `%rax` a register, `8(%rdi, %rcx, 4)`
  memory. A string literal runs over as many lines as it needs. `#`
  starts a comment, and nothing is doubled.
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
`reg` and `vec` unless the instruction wants a certain register.

In the text `%[x]` is the operand in its type's width: `%eax` for a `u32`,
`%rax` for a `u64`. `%[x:8]`, `:16`, `:32` and `:64` are its other views,
`%[x:128]` and `%[x:256]` a vector register's.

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

A loop. Numbers are labels that may repeat: `1b` is the last `1:` before,
`2f` the next `2:` after.

```mlx
pub fn sum(values: [*]const u64, count: usize) -> u64 {
    return unsafe { @asm(u64, "
            xorl %[total:32], %[total:32]
            testq %[left], %[left]
            jz 2f
        1:  addq (%[at]), %[total]      # one word
            addq $8, %[at]
            decq %[left]
            jnz 1b
        2:
        ",
        .total = out(reg),
        .at = spent(reg, values),
        .left = spent(reg, count)) }
}
```

`at` and `left` are `spent` because the loop changes them. As `in` the
compile would fail at the `addq` that moves `at`.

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
    return unsafe { @asm(Sum, "addq %[b], %[value]",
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
has no `ret` and no `pushq %rbx`. `noinline` keeps it one copy.

Tables are constants of the module, named with `symbol` and reached from
the instruction pointer. The compiler aligns them (16 bytes and more to 16
at least), so `paddd` may take one from memory.

```mlx
const K = [4]u32{ 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5 }

// `count` times four words of `data` plus K, to `out`.
pub noinline fn addK(out: [*]u32, data: [*]const u32, count: usize) -> void {
    unsafe { @asm(void, "
            testq %rdx, %rdx
            jz 2f
            .balign 16
        1:  movdqu (%rsi), %xmm0
            paddd %[K](%rip), %xmm0
            movdqu %xmm0, (%rdi)
            addq $16, %rsi
            addq $16, %rdi
            decq %rdx
            jnz 1b
        2:
        ",
        .out = spent(rdi, out), .data = spent(rsi, data), .count = spent(rdx, count),
        .K = symbol(K), clobber(xmm0)) }
}
```

## Macros

`.macro`, `.irp`, `.rept`, `.if` and `.set` are GNU as's. A macro's
parameters are written as operands are, `%[name]`. Several texts are read
as one, so macros that more than one function uses stand in a constant.

```mlx
const MIX = "
    .macro mix x, y, z, count
        addl %[y], %[x]
        xorl %[x], %[z]
        roll $%[count], %[z]
    .endm
"

const Quarter = struct { a: u32, b: u32, c: u32, d: u32 }

// ChaCha20's quarter round.
pub fn quarterRound(q: Quarter) -> Quarter {
    return unsafe { @asm(Quarter, MIX, "
            mix %[a], %[b], %[d], 16
            mix %[c], %[d], %[b], 12
            mix %[a], %[b], %[d], 8
            mix %[c], %[d], %[b], 7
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
            .rept %[N]
            addq %[x], %[x]
            .endr
            incq %[x]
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
    return unsafe { @asm(Random, "rdrand %[value]",
        .value = out(reg), .ok = flag(c), features(rdrand)) }
}
```

Without `features(rdrand)` the compile fails with `MLX-E8003`. The
compiler does not ask the processor for you.

## Calling a function, and not coming back

`call %[f]` calls an `export fn`; `clobber(sysv)` names everything such a
call loses, and the arguments are `spent` in the convention's registers:

```mlx
export fn add(a: u64, b: u64) -> u64 { return a + b }

pub fn addThere(a: u64, b: u64) -> u64 {
    return unsafe { @asm(u64, "call %[add]",
        .result = out(rax), .a = spent(rdi, a), .b = spent(rsi, b),
        .add = symbol(add), clobber(sysv)) }
}
```

A text that does not come back has the type `noreturn`, and it alone may
set `%rsp` and `%rbp` and jump out:

```mlx
pub fn enter(entry: usize, stack: usize) -> noreturn {
    unsafe { @asm(noreturn, "
            movq %[stack], %rsp
            xorl %ebp, %ebp
            jmpq *%[entry]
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
        return unsafe { @asm(u64, "bsfq %[x], %[r]", .x = in(reg, x), .r = out(reg)) }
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

## What the compiler says

The place is the line and the column in the assembly, not of the `@asm`.

```text
wide.mlx:5:36: error: MLX-E8012: `mulq` writes rdx, which this @asm does not name
wide.mlx:5:36: help: an operand with the place rdx for a result, `clobber(rdx)` when it is lost
sum.mlx:7:13: error: MLX-E8012: `addq` writes `at`, an `in` operand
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

## For those who know GCC's

| GCC | here |
| --- | --- |
| `"=r"(x)`, `"r"(x)`, `"+r"(x)` | `.x = out(reg)`, `in(reg, x)`, `inout(reg, x)` |
| `"=&r"(x)` | `out(reg)`: a result never shares a register with a value going in |
| `"a"(x)`, `"=d"(x)` | `in(rax, x)`, `out(rdx)` |
| `"i"(N)` | `.N = const(N)`, `$%[N]` in the text |
| `"memory"`, `"cc"`, `volatile` | always so, no word |
| `%%rax`, `%k[x]`, `%b[x]` | `%rax`, `%[x:32]`, `%[x:8]` |
| `"=@ccc"(x)` | `.x = flag(c)` |
| `"m"(x)` | the address: `in(reg, &x)`, and `(%[x])` in the text |
