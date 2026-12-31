# Unsafe and safety

**Source tests:** `14_unsafe_ptr_builtin.mlx`, `17_unsafe_ptr_roundtrip.mlx`,
`18_invalid_pointer_alignment.mlx`, `211_byte_mask_64_runtime.mlx`,
`225_runtime_bounds_safety.mlx`, `226_runtime_bounds_in_range.mlx`,
`227_runtime_slice_index_safety.mlx`, `228_runtime_slice_range_safety.mlx`,
`231_optional_pointer_unwrap_safety.mlx`, `232_optional_pointer_unwrap_valid.mlx`,
`327_unsafe_expression_runtime.mlx`

## The `unsafe {}` boundary

Operations that can violate memory safety — most notably constructing a raw
pointer from an integer — are only permitted inside an explicit `unsafe {}`
block. Using them outside `unsafe` is a compile-time error:

```mlx
pub fn main() usize {
    const ptr = @ptrFromInt(*u8, 1)   // MLX-E7004: unsafe operation outside unsafe block
    return @intFromPtr(ptr)
}
```

(`tests/14_unsafe_ptr_builtin.mlx`)

Inside `unsafe {}`, the same round trip is allowed. `@ptrFromInt`'s target
type can also carry pointer modifiers such as `align(N)` and `volatile`:

```mlx
pub fn main() usize {
    unsafe {
        const ptr = @ptrFromInt(*align(8) volatile u8, 1)
        return @intFromPtr(ptr)
    }
}
```

(`tests/17_unsafe_ptr_roundtrip.mlx`)

Where a value is wanted, `unsafe { expression }` is that expression with
unsafe operations allowed in it, and its value is the expression's, as the
branches of an if-expression are. The permission covers that expression
only, so a value made by an unsafe operation is declared where it is
made:

```mlx
const Pair = struct { low: u32, high: u32 }

pub fn main() -> u8 {
    var word: u64 = 4294967298
    const pair: *Pair = unsafe { @ptrCast(*Pair, &word) }
    if pair.*.low != 2 || pair.*.high != 1 { return 1 }
    const address = unsafe { @intFromPtr(&word) }
    const back: *u64 = unsafe { @ptrFromInt(*u64, address) }
    if back.* != 4294967298 { return 4 }
    return 13
}
```

(`tests/327_unsafe_expression_runtime.mlx`; a statement that begins with
`unsafe` is the block form.)

The boundary is lexical: an `unsafe` followed by a brace covers everything
up to the matching brace, and the compiler checks it on each module's
tokens before typing anything, so every `@ptrFromInt` and `@ptrCast`
outside one is reported once, at the cast. A cast that only changes a
pointer's static type is often not needed at all, and then it needs no
`unsafe` either: `&lock` of a `u32` already is a `*u32`, any `*T` goes
where a `*anyopaque` is wanted, a `*[N]T` where a `[*]T` is, and a string
or a slice gives its address as `.pointer`.

## The raw boundary

Pointer casts are not the only operations that make an address the type
system did not hand out, or start what the language does not see. These
stand inside `unsafe` too, and outside it each is `MLX-E7004` at its
place, in every compile (`spec/00-language/unsafe.xml`, `<RawBoundary>`):

| Rule | What needs `unsafe` |
| --- | --- |
| `raw-system-call` | a call of a function declared `extern("syscall")`: the kernel makes addresses from its integers |
| `unsafe-fn-call` | a call of a declared `unsafe fn` (`std.sync.Lock`'s operations, `std.thread.spawnRaw`) |
| `table-function` | a call of a function of table T2: `std.turns.used`, `std.os.linux.mmap`, the system layer's wrappers that take an address as an integer |
| `table-literal`, `table-store` | a literal of, or a store into a field of, `std.turns.Turns` or `std.heap.Heap` |
| `bit-cast` | `@bitCast` from or to a type that holds an address |
| `align-cast` | `@alignCast` |
| `union-member` | a member of an untagged union that holds an address |
| `union-store`, `union-address` | a store into, or the address of, a member of a tagged union that holds an address |
| `atomic-address` | `@atomicRmw` other than `xchg` on a pointer |
| `spawn-thread`, `arena-switch` | `@spawnThread`, `@arenaSwitch` |
| `inline-assembly` | `@asm`: instructions of the processor in a function ([Inline assembly](../reference/assembly.md)) |

The message names the place, says why, and its `help:` line says what to
write:

```text
tests/threads/e7004_raw_system_call.mlx:17:21: error: MLX-E7004: `rawWrite` is an extern("syscall") function: the kernel makes addresses from its integers, so a call of it requires unsafe
tests/threads/e7004_raw_system_call.mlx:17:21: help: write `unsafe { rawWrite(...) }` around the call alone, or call std's wrapper of it, which takes slices, typed pointers and handles
```

A function that declares how it waits (`blocking(K) fn`) may put `unsafe`
around a call to say that the wait it makes ends as K's do; the rules
against deadlocks do not look behind it
([Locks and waits](../reference/memory-and-concurrency.md#locks-and-waits)).

Put the smallest expression that needs it inside `unsafe`, not the
function's body: `const count = unsafe { rawWrite(1, 1, @intFromPtr(text.pointer), text.length) }`.
A function that takes an address as an integer and hands it on is itself
an `unsafe fn`, so that its callers say `unsafe` where they answer for the
address; one that takes slices, typed pointers and handles stays a plain
`fn` with the call wrapped inside.

Code written before these rules compiles with `mlx4 --raw-boundary=count`,
which refuses none of them, and `mlx4 --report=raw-boundary FILE` lists
its places, a line each (`E7004 RULE PATH:LINE:COLUMN FUNCTION`). The
repository's own sources have none: `tools/check_raw_boundary.sh` fails on
the first. `@spawnThread` in a program built for brixOS is the warning
`MLX-W7004` wherever it stands: it is Linux's clone, and
`std.thread.spawnRaw` starts a thread there.

An invalid alignment value (not a power of two) is rejected even inside
`unsafe {}` — the unsafe boundary opts into raw-pointer construction, not
into malformed types:

```mlx
pub fn main() usize {
    unsafe {
        const ptr = @ptrFromInt(*align(3) u8, 1)   // MLX-E7002: invalid alignment
        return @intFromPtr(ptr)
    }
}
```

(`tests/18_invalid_pointer_alignment.mlx`)

`@byteMask64(pointer, needle)` is a raw-memory builtin: given a valid `*u8`
pointer, it reads 64 bytes starting there and returns a `usize` bitmask with
bit `i` set exactly when byte `i` equals `needle`'s low 8 bits (per
`spec/00-language/types.xml`) — a SWAR-style building block for fast byte
scanning, and, like any operation that reads through a raw pointer, only
usable inside `unsafe {}`:

```mlx
pub fn main() -> usize {
    var bytes: [64]u8 = undefined
    var index: usize = 0
    while index < 64 {
        bytes[index] = if index == 0 || index == 31 || index == 63 { 32 } else { @intCast(u8, index) }
        index += 1
    }
    unsafe {
        const pointer = @ptrCast([*]const u8, &bytes)
        if @byteMask64(pointer, 32) != 9223372043297226753 { return 1 }   // bits 0, 31, 63 set
        if @byteMask64(pointer, 6) != 64 { return 2 }   // only byte 6 equals 6: bit 6 set
    }
    return 13
}
```

(`tests/211_byte_mask_64_runtime.mlx`)

## Runtime safety checks

In a safe build, the compiler inserts runtime checks around operations that
would otherwise be undefined behavior on an out-of-range access, and traps
(aborts) instead of reading/writing outside the intended memory.

Array indexing is checked against the array's compile-time-known length:

```mlx
noinline fn readAt(index: usize) -> u8 {
    var values: [2]u8 = [2]u8{ 17, 29 }
    return values[index]
}

fn main() -> u8 {
    return readAt(2)   // traps: index 2 is out of range for a 2-element array
}
```

(`tests/225_runtime_bounds_safety.mlx`; an in-range index, e.g. `readAt(1)`,
runs normally — `tests/226_runtime_bounds_in_range.mlx`)

The `noinline` modifier here is deliberate: it forces `readAt` to remain a
real call with a runtime-only `index`, so the check can't be proven
statically and elided by the optimizer.

A slice carries its length across a call boundary (part of its ABI — see
[Functions](04-functions.md)), and indexing/sub-slicing it is checked the
same way:

```mlx
noinline fn readAt(values: []const u8, index: usize) -> u8 {
    return values[index]
}

fn main() -> u8 {
    const values = [_]u8{ 17, 29 }
    return readAt(values[0..], 2)   // traps: index 2 is out of range
}
```

(`tests/227_runtime_slice_index_safety.mlx`)

```mlx
noinline fn firstInSlice(values: []const u8, upper: usize) -> u8 {
    const result = values[0..upper]
    return result[0]
}

fn main() -> u8 {
    const values = [_]u8{ 17, 29 }
    return firstInSlice(values[0..], 3)   // traps: upper bound 3 exceeds the source
}
```

(`tests/228_runtime_slice_range_safety.mlx`)

Unwrapping (`.?`) a `null` optional pointer traps immediately, even without
a following dereference — the trap is on the unwrap itself, not on reading
through the resulting pointer:

```mlx
fn main() u8 {
    const value: ?*u8 = null
    value.?
    return 0
}
```

(`tests/105_optional_pointer_unwrap_trap.mlx`)

The same holds when the unwrapped pointer is immediately dereferenced — the
trap fires before the read through address 0 would happen:

```mlx
fn main() -> u8 {
    const pointer: ?*u8 = null
    return pointer.?.*   // traps: pointer.? on a null optional
}
```

(`tests/231_optional_pointer_unwrap_safety.mlx`)

A present optional pointer unwraps to the same pointee it held, unaffected
by the safety check:

```mlx
fn main() -> u8 {
    var value: u8 = 37
    const pointer: ?*u8 = &value
    return pointer.?.*   // 37
}
```

(`tests/232_optional_pointer_unwrap_valid.mlx`)

## Atomics

Memory shared between threads is written and read through the atomic
builtins; a plain store and a load of the same word on two threads is a
data race, which is undefined. The builtins take the type first, then the
pointer, then the operands, then the memory order as a bare name
(`unordered`, `monotonic`, `acquire`, `release`, `acq_rel`, `seq_cst`):

```mlx
var counter: u64 = 0
const before = @atomicRmw(u64, &counter, add, 1, monotonic)   // the old value
const now = @atomicLoad(u64, &counter, acquire)
@atomicStore(u64, &counter, 0, release)

// A lock: the word goes from 0 to 1 when it was 0 (the swap tells).
var lock: u32 = 0
while true {
    const taken = @cmpxchgWeak(u32, &lock, 0, 1, acquire, monotonic)
    if taken.0 { break }
}
// ... the guarded work ...
@atomicStore(u32, &lock, 0, release)
@fence(seq_cst)
```

`@atomicRmw`'s operation is one of `xchg add sub and nand or xor max min`;
a compare-exchange answers `(bool, T)`: whether it swapped, and the value it
saw. The type is an integer of 1, 2, 4 or 8 bytes, a `bool`, an enum or a
pointer. The compiler rejects orders that make no sense for the operation
(a load that would release, a store that would acquire, a fence below
acquire, a compare-exchange whose failure order exceeds its success order).
`docs/reference/memory-and-concurrency.md` has the rules and what each
builtin becomes on x86_64 and aarch64.

## Several threads

A program seldom needs the builtins above to use more than one processor.
`std.task` starts work beside the code that asks for it, inside a scope
that ends only when that work has, and the compiler refuses what would
race:

```mlx
const task = @import("std.task")
const thread = @import("std.thread")
const sync = @import("std.sync")
const shared = @import("std.shared")

const Lines = sync.Channel(u32)

fn both() -> !u32 {
    const lines = try sync.Shared(Lines).init(shared.heap, try Lines.init(shared.heap, 4))
    const theirs = lines.clone()
    return try task.scope(u32) |s| {
        // A task: work that computes and ends.
        const seven = s.spawn(u32) { return 3 + 4 }
        // A Safe Thread: a thread of its own, for work that waits.
        const reader = try s.thread(u32, thread.Options.named("reader")) {
            return try theirs.get().receive() + try theirs.get().receive()
        }
        try lines.get().send(2)
        try lines.get().send(4)
        return try seven.join() + try reader.join()   // 13
    }
}
```

(`tests/threads/thread_guide_runtime.mlx`)

- What a block uses of the function around it, it takes: a number or a
  struct as a copy, an owner (`std.owned.Box`, a clone of a
  `std.sync.Shared`) by move. An address of the frame around it, a slice or
  a pointer, does not cross (`MLX-E7006`).
- A task's code, and a thread's, reaches no plain `var` of a module that
  something writes (`MLX-E7008`), through any number of calls: pass the
  value, or make the variable `@shared`, `threadlocal` or a
  `std.sync.Mutex`; a table made at its first use is a `std.sync.Lazy`.
- A foreign function is called in a task or a thread inside `unsafe` alone
  (`MLX-E7012`): you say that it may run beside the rest.
- An error in one of them cancels the others and is the scope's. What is
  left when the body ends is asked to stop and waited for; `s.cancel()`,
  `reader.cancel()` or a deadline ask earlier. A wait ends then with
  `Error.Cancelled`, a long computation asks with `try task.checkpoint()`.

[`docs/reference/stdlib.md`](../reference/stdlib.md), "Tasks" and "Safe
Threads", has the whole of it.
