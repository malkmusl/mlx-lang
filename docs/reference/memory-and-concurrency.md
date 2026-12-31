# Memory model and concurrency

**Normative source:** `spec/00-language/memory-model.xml`
(`MlxMemoryModel`) and `spec/00-language/atomics-tls.xml`
(`MlxConcurrencyPrimitives`). **Related:** `SPEC_CONFLICTS.md` (open
normative gaps), `docs/guide/02-operators.md` (checked/wrapping/saturating
arithmetic), `docs/guide/09-unsafe-and-safety.md` (the `unsafe` boundary and
runtime safety checks), `docs/guide/06-ownership.md` (`@nocopy`/`@noncopy`,
`@move`, automatic drop).

This page's job is to be the single place that states, without hedging,
what Mlx guarantees about memory safety and concurrency today and what it
explicitly does not yet guarantee. Both halves matter equally here: per this
project's rule that "the implementation must never silently invent
behavior," the gaps below are not omissions to paper over — they're places
where the spec deliberately stops short and the compiler is required to
reject rather than improvise.

## What `spec/00-language/memory-model.xml` guarantees

The whole model is stated compactly enough to quote in full:

```xml
<ManualMemoryManagement>true</ManualMemoryManagement>
<GC>false</GC><ReferenceCounting implicit="false"/><BorrowChecker>false</BorrowChecker>
<AllocatorRule>Runtime heap allocation must be explicit through std.mem.Allocator, an explicitly allocator-owning object, or an explicitly named target primitive.</AllocatorRule>
<UndefinedBehavior>use-after-free; double-free unless allocator traps; invalid or misaligned pointer dereference; read of undefined storage; invalid type bit patterns; data race; foreign ABI violation</UndefinedBehavior>
<UndefinedValue>No initialization store is required; reading before initialization is undefined behavior. Safe builds may poison/trap.</UndefinedValue>
<Endianness targetDefined="true" initialX86_64="little"/>
<IntegerSignedRepresentation>two's complement</IntegerSignedRepresentation>
<Overflow safe="trap" comptime="compile error" releaseFast="undefined if safety disabled" wrapping="+% -% *%" saturating="+| -| *|"/>
<DivisionByZero safe="trap" comptime="compile error"/>
```

(`spec/00-language/memory-model.xml`)

### No GC, no implicit refcounting, no borrow checker

Three attributes rule out the three usual ways a systems-adjacent language
gives you memory safety without manual `free`: `<GC>false</GC>`,
`<ReferenceCounting implicit="false"/>`, `<BorrowChecker>false</BorrowChecker>`.
Mlx's actual safety mechanism is the one `docs/guide/06-ownership.md`
documents in depth — `@nocopy`/`@noncopy` wrapping plus compiler-tracked
"used exactly once" enforcement (move/copy/drop), with a residual *runtime*
flag inserted only where control flow isn't statically decidable. That's a
narrower guarantee than a borrow checker: it prevents a non-copyable value
from being used twice, not arbitrary aliasing or lifetime violations on raw
pointers. Anything reached through a raw pointer, rather than through a
tracked `@noncopy` value, is outside that mechanism entirely and governed by
the `UndefinedBehavior` list below instead.

### The allocator rule

`<AllocatorRule>` is one sentence but it's the thing that makes "manual
memory management" mean something concrete rather than "anything goes":
every runtime heap allocation must go through `std.mem.Allocator`, an object
that explicitly owns an allocator, or an explicitly named target primitive.
There is no implicit `malloc`-equivalent path. The Wayland transport layer's
buffering rule (`spec/06-wayland/transport.xml`) is a concrete instance of
this same rule applied to one subsystem — see
[`docs/reference/wayland.md`](wayland.md).

### Undefined behavior, itemized

The `<UndefinedBehavior>` list is the exhaustive-by-declaration set of ways
a program can leave defined behavior; nothing on this list gets a runtime
guarantee from the language itself:

- **use-after-free**
- **double-free** — "unless allocator traps": a specific allocator
  implementation is free to detect and trap a double-free (many debug
  allocators do), but that's an allocator-level guarantee, not a
  language-level one. The language does not promise every allocator catches
  this.
- **invalid or misaligned pointer dereference** — the runtime-checked half
  of this (in a safe build) is what `docs/guide/09-unsafe-and-safety.md`
  documents via `tests/18_invalid_pointer_alignment.mlx` and the
  `225`–`232` range (`see docs/guide/09-unsafe-and-safety.md`).
- **read of undefined storage**
- **invalid type bit patterns** — constructing a value whose bit pattern
  isn't a valid instance of its type (an out-of-range enum discriminant
  read as that enum type, for example).
- **data race** — defined precisely in `atomics-tls.xml`, see below.
- **foreign ABI violation** — violating the calling convention/layout
  contract of an `extern` boundary.

### Reading before initialization: the `undefined` boundary

`<UndefinedValue>` draws a specific line: "No initialization store is
required; reading before initialization is undefined behavior. Safe builds
may poison/trap." Two things follow from this wording that are easy to
misread:

1. Declaring a variable `= undefined` (or leaving an aggregate field
   unwritten before use) is **not itself** the undefined behavior — the
   language does not require an initializing store at declaration time.
   The undefined behavior is specifically *reading* the storage before a
   store has happened.
2. Taking the address of an `undefined`-initialized value, or writing to it
   before reading, is fine — there is no requirement that a value be
   "trap-poisoned" merely for existing in an uninitialized state.

`tests/206_undefined_aggregate_address_runtime.mlx` is a runtime (not
diagnostic) fixture that exercises exactly this boundary — it declares a
struct and a large array as `undefined`, immediately takes their address,
writes fields/elements, and only then reads them back:

```mlx
const Box = struct {
    value: usize
}

pub fn main() -> u8 {
    var box: Box = undefined
    box.value = 7
    if @intFromPtr(&box) == 0 || box.value != 7 { return 1 }

    var buffer: [65536]u8 = undefined
    buffer[0] = 11
    buffer[65535] = 13
    if @intFromPtr(&buffer) == 0 || buffer[0] != 11 || buffer[65535] != 13 { return 2 }
    return 13
}
```

(`tests/206_undefined_aggregate_address_runtime.mlx`)

This test exits `13` (success) — it is not a diagnostic-triggering fixture.
What it demonstrates is the *allowed* side of the `UndefinedValue` boundary:
`&box` and `&buffer` are well-defined addresses immediately after an
`undefined` declaration (the address of storage is always defined; it's the
stored *value* that isn't), and writing before reading never touches
undefined behavior at all, including for a 64 KiB stack array. The
compile-time guard against the *forbidden* side of this boundary — reading
a value that provably hasn't been written yet — is `MLX-E6004`
(`UseOfUninitializedValue`), listed in
`docs/guide/11-diagnostics.md`'s Copyability/`@move`/initialization-state
table; that code doesn't yet have an example fixture in the guide's scope
(see [`docs/reference/diagnostics-selfhost.md`](diagnostics-selfhost.md) for
the fixtures this page's sibling documents).

### Integers: representation, overflow, division

- **Endianness** is target-defined, with `x86_64`'s initial value fixed as
  little-endian — the attribute name (`initialX86_64`) signals this is the
  first target's value, not a promise that every future target is little
  endian.
- **Signed integers** are two's complement, unconditionally.
- **Overflow** has four distinct behaviors depending on context, all fixed
  by one line: checked arithmetic (`+`, `-`, `*`) traps at runtime in a safe
  build and is a compile error at comptime; under `releaseFast` it's
  undefined behavior if safety is disabled; wrapping arithmetic uses the
  `+%`/`-%`/`*%` operators; saturating arithmetic uses `+|`/`-|`/`*|`. The
  worked examples for all four are in `docs/guide/02-operators.md`, grounded
  in `tests/89_checked_overflow_comptime.mlx` and
  `tests/93_checked_overflow_runtime.mlx` (see
  [docs/guide/02-operators.md](../guide/02-operators.md)).
- **Narrow integers overflow at their own bounds.** An `i8`, `i16`,
  `i32`, `u8`, `u16` or `u32` (any width below 64) is held in a 64-bit
  register extended as its type extends it, and the checked `+`, `-`,
  `*`, their compound forms, unary `-` and a signed `/` trap when the
  exact result is outside the type, with a compare and a branch (no
  call), on x86_64 and AArch64 alike; the wrapping forms keep the type's
  low bits and the saturating ones stop at its bounds, signed or not. So
  a narrow value never carries bits beyond its width into a comparison,
  a widening, a store or a call: `add(2147483647, 201)` of two `i32` used
  to come back as 2147483848, above the `i32` maximum, where only the
  unsigned types were checked (`tests/524_narrow_overflow_runtime.mlx`,
  `tests/run_narrow_overflow.sh`).
- **Integers of 64 bits and wider** (`i64`, `u64`, `isize`, `usize`, up
  to `i128` and `u128`) trap on overflow as the narrower ones do: the
  operation, then a jump on the processor's flags to one trap at the
  function's end, which a crash report names "integer overflow" with the
  function and the line. Checks whose operands cannot overflow are taken
  out (a counter stepped under its own test, values widened from
  narrower types, masked ones); the others cost an instruction or a few
  each time, which shows in loops of nothing but arithmetic. Arithmetic
  that is meant modulo 2^64 (hashes, generators, lanes of several numbers
  in one word, address arithmetic) is written `+% -% *%` and is never
  checked. The compiler's `--wide-overflow=` chooses otherwise for one
  build: `report` says each overflowing place once (the program's
  `mlxOverflowReport`, which `std.crash` and the kernel have) and goes on
  with the wrapped result, which `build.mlx` uses for the kernel and the
  programs a brixOS image cannot be entered without, for now; `wrap`
  makes no check at all, as the compiler did before it had one. On
  AArch64 there is no such check yet: the default there is `wrap`, and
  the other two are refused (docs/internals/compiler-spec-mismatches.md,
  OPS-6). The saturating `+| -| *| <<|` of 64-bit integers stop at their
  bounds at run time as at compile time
  (`tests/790_wide_saturating_runtime.mlx`); those of the types wider
  than a word are not written yet (the compiler refuses them).
  (`tests/684_wide_checked_traps_runtime.mlx`,
  `tests/791_wide_overflow_runtime.mlx`,
  `tests/793_wider_overflow_runtime.mlx`,
  `tests/792_wide_overflow_proven_runtime.mlx`,
  `tests/run_wide_overflow.sh`, `tools/check_overflow_report.sh`.)
- **Division by zero** follows the same safe-trap/comptime-compile-error
  split as checked overflow.

## Atomics, threads, arenas and thread-local storage

`spec/00-language/atomics-tls.xml` names six atomic builtins and six memory
orders, and since the `<CallShapes>` element it also fixes their call
shapes, result types, the representation of a read-modify-write operation
and the valid order combinations. The canonical compiler implements them,
and `threadlocal` on x86_64 (further down).

### The atomic builtins

```mlx
var word: u64 = 5
const seen = @atomicLoad(u64, &word, seq_cst)              // 5
@atomicStore(u64, &word, 9, release)
const old = @atomicRmw(u64, &word, add, 3, seq_cst)        // 9; word is 12
const result = @cmpxchgStrong(u64, &word, 12, 1, acq_rel, acquire)
// result.0: true (it swapped), result.1: 12 (the value seen); word is 1
@fence(seq_cst)
```

- `@atomicLoad(T, pointer, order) -> T`
- `@atomicStore(T, pointer, value, order) -> void`
- `@atomicRmw(T, pointer, op, value, order) -> T`: the value before the
  operation; `op` is one of `xchg add sub and nand or xor max min`, `max`
  and `min` by T's signedness
- `@cmpxchgStrong(T, pointer, expected, new, success, failure) -> (bool, T)`
  and `@cmpxchgWeak(...)`: whether it swapped (the memory held `expected`,
  and holds `new` now) and the value seen; the weak form may fail without
  cause, so it belongs in a loop
- `@fence(order) -> void`

`T` is an integer of 1, 2, 4 or 8 bytes, a `bool`, an enum, a pointer or an
optional pointer (`?*T`, null its zero word), and
`pointer` points to a `T`. The orders and the operation are bare names, as
the spec spells them (`unordered monotonic acquire release acq_rel
seq_cst`), not values. The compiler rejects the combinations C11 rejects:
a load that would release, a store that would acquire, an unordered
read-modify-write, a fence below acquire, and a compare-exchange whose
failure order releases or exceeds its success order
(`compiler/selfhost/sema/builtins/atomics.mlx` holds the rules and the
messages).

On x86_64 an aligned load or store is already atomic and ordered: a load
is a `mov`, a `seq_cst` store an `xchg`, `xchg` and `add`/`sub` are `xchg`
and `lock xadd`, the other operations a `lock cmpxchg` loop, the
compare-exchange `lock cmpxchg`, and `@fence(seq_cst)` an `mfence` (the
other fences order the compiler alone, which the LIR's barriers do). On
aarch64 the acquiring loads and releasing stores are `LDAR` and `STLR`, the
read-modify-writes and the compare-exchange `LDAXR`/`STLXR` loops, and a
fence `DMB ISH` (`ISHLD` for acquire). `tests/295_atomics_runtime.mlx`
exercises every operation at every width and signedness and has four
threads count on one word through `@atomicRmw` and through a lock made of
`@cmpxchgWeak` and `@atomicStore`.

### The thread builtins

Two more builtins in `atomics-tls.xml`'s `<Threads>` do what no Mlx
function can: start a thread, and read the thread pointer.

```mlx
tcb[0] = @intFromPtr(&tcb)                      // the TCB's own address first
if linux.syscall2(SYS_arch_prctl, ARCH_SET_FS, @intFromPtr(&tcb)) != 0 { return 1 }
if @threadPointer() != @intFromPtr(&tcb) { return 2 }
const tid = @spawnThread(flags, top, @intFromPtr(&shared.parentTid), @intFromPtr(&shared.childTid), @intFromPtr(&childTcb), worker, @intFromPtr(&shared))
```

- `@threadPointer() -> usize`: the calling thread's thread pointer. On
  x86_64 that is the word at `fs:0`, where the x86_64 TLS ABI keeps the
  thread control block's own address (glibc's and musl's threads have it
  there; a static Mlx program sets `fs` with `arch_prctl(ARCH_SET_FS)` and
  the word itself); on aarch64 it is `TPIDR_EL0`.
- `@spawnThread(flags, stack, parent_tid, child_tid, tls, entry, argument)
  -> isize`: the `clone` system call. The new thread runs on `stack` (the
  address of its top, 16-byte aligned), gets `tls` as its thread pointer
  with `CLONE_SETTLS`, and the kernel writes its id to `parent_tid` and
  `child_tid` for `CLONE_PARENT_SETTID`, `CLONE_CHILD_SETTID` and
  `CLONE_CHILD_CLEARTID`. It calls `entry(argument)` (`entry` a `fn(usize)
  -> usize` or its address) and exits with the result; the parent gets the
  id, or the negated errno.
- `@frameAddress() -> usize`: the calling function's frame pointer (`rbp`
  on x86_64, `x29` on aarch64), which every Mlx function keeps: the saved
  caller frame pointer is there, the return address one word above it, and
  above that the arguments the caller passed on the stack. A variadic C
  function written in Mlx (mlxlibc's `printf`, `compiler/libc/format.mlx`)
  builds its `va_list` from it: the register arguments it declared, then
  the caller's stack words from `@frameAddress() + 16`.

Why a builtin: the child returns from `clone` on the new stack, so the
code issuing the system call can not be a function with a frame, and the
thread pointer lives in a segment register. The backends emit the
sequence: on x86_64 the entry and the argument are pushed on the new stack,
`syscall`, and the child pops them, `call`s and exits (`exit`); on aarch64
the same with `svc`, `blr` and the architecture's argument order. The
caller's aggregate arena registers are inherited by the child (the
mapping is shared), so a child of a static program allocates from the
program's arena; a plugin's exports make their own. Joining is the
caller's: `CLONE_CHILD_CLEARTID` zeroes `child_tid` when the thread exits
and wakes it as a shared futex (so the waiter is a shared one too, as
`tests/298_spawn_thread_runtime.mlx` does with `std.linux.thread.futexWait`).
These are what mlxlibc builds `pthread_create` and `__errno_location` on.

### The arena builtins

`atomics-tls.xml`'s `<Arenas>` gives a thread its own arena, the first
step of Smart Threads (C0, `docs/internals/threads/SMART-THREADS.md`).
An arena is a pair of words. The base is the address of its fill word,
and the fill word holds the address the next allocation starts at. The
end is where the arena stops.

```mlx
const before = @arena()                            // (base, end)
unsafe { @ptrFromInt(*usize, base).* = base + 8 }  // another arena's fill word
@arenaSwitch(base, base + size)                    // allocations come from there now
const cell = allocate()
@arenaSwitch(before.0, before.1)                   // and from the first one again
```

- `@arena() -> (usize, usize)`: the base and the end. On x86_64 they are
  r14 and r15. On aarch64 they are the one global arena's
  (`__mlx_arena_base`, mapped on first use: the base plus 1,073,741,832).
- `@arenaSwitch(base, end)`: the calling thread allocates from the other
  arena from here on (x86_64: r14 and r15 are set). `base` and `end` are
  `usize` (a literal must fit one: `-1` is refused with `MLX-E4001`). It
  is an optimizer barrier. No load is forwarded across it, it
  is never removed, and a function that contains it is never inlined. An
  export saves and restores r14 and r15, so a switch inside an export, or
  in a function it calls, ends with the call; in a program any of whose
  modules calls `@arenaSwitch` no export is inlined. A plugin's export
  unmaps the arena it mapped for the call, wherever it switched. On
  aarch64 it is refused with `MLX-E9001` where one is left once
  unreachable code is removed (functions never called, code after a
  return), until each thread there has an arena (step L11).
- `@pause()`: the spin-wait hint, `pause` on x86_64 and `yield` on
  aarch64.
- `@cycles() -> u64`: the cycle counter. On x86_64 it is `rdtsc` with
  its halves joined, and on aarch64 `mrs cntvct_el0`. It orders nothing.

A program with an `@arenaSwitch` left after unreachable code is removed
(functions never called, code after a return) gets the **frame probe**. A thread's stack has an unmapped hole
below it, so every frame above 32 KiB is reserved a page at a time from
the top down, each page touched as `rsp` reaches it. The whole pages are
a loop on `r11` of four instructions a page: `sub rsp, 4096`,
`or qword [rsp], 0`, `cmp rsp, r11` and `jne`. The rest of the frame is
one more `sub` and touch. An overflowing stack then faults in the hole, at the
frame's first page past the stack, and never in the memory beyond it. A
plugin export's stack arena (`--plugin --stack-arena`) above 32 KiB is
entered the same way.
`mlx4 --report=frames [NAME...]` (x86_64) lists the frames above 32 KiB,
or the named functions' frames, as size and `path:line:name` (a plugin
export's frame with its stack arena), each followed by `probed on entry`
when it is, and how many are. The names come before the file. A program without `@arenaSwitch` is
built byte for byte as before. `tests/run_threads.sh` runs the fixtures
in `tests/threads/`.

### Thread-local storage: `threadlocal`

`atomics-tls.xml`'s `<TLS>` gives every thread a variable of its own for
each module-level `threadlocal var` (step L2 of Smart Threads):

```mlx
threadlocal var depth: usize = 0   // each thread's own, 0 at its start

fn enter() -> void {
    depth += 1                     // on x86_64 at [r15 + offset]
}
```

A thread's threadlocals lie in its *thread-local area*, right after its
arena's end (r15), so a threadlocal is one per arena: after an
`@arenaSwitch` to an arena with an area of its own the names are that
area's. They are laid out in declaration order at each type's alignment,
at most 65536 bytes in all. Every area starts as a copy of the program's
*thread-local image* (`@tlsImage() -> []const u8`), which the compiler
writes when it builds the program, so the initial value is one the image
holds: integer and bool constants, float literals, enum values,
`undefined`, `null`, optionals, struct and array literals of them, and
the addresses of functions, string literals and constant tables (a slice
of one too). Anything else is refused with `MLX-E5001` at the
initializer, values known at compile time among them: a call's result, a
variable's address, a named constant aggregate or an element of one,
float arithmetic and a comptime call. A global cannot start as a
threadlocal's address either (`var where: *usize = &counter`,
`MLX-E5001`): written when the program starts, it would hold the main
thread's instance for every thread; an address taken in code, or in a
constant (made where it is used), is the running thread's. `_start` maps and starts the main thread's
area; whoever gives a thread an arena of its own maps the area after it
and copies `@tlsImage()` there before the thread's code runs (std's
threads will, step 8). [The ABI chapter](abi.md#thread-local-storage)
has the layout, the image and `_start`'s bytes.

A threadlocal in a function and an `export` or `extern` one are refused
with `MLX-E9001`, and so is a threadlocal left (once unreachable code is
removed) where no thread-local area exists: in a plugin, a shared object,
a freestanding program, and on aarch64 until each thread there has an
arena (step L11). One left in no code is refused nowhere, whatever its
initial value (`tests/threads/threadlocal_dead_address.mlx`); where the
program is not loaded at the addresses it is linked for (a plugin, a
shared object, a freestanding program) the image's address words stay
zero, and an `@tlsImage()` left there is refused with `MLX-E9001` too
(`threadlocal_image_plugin.mlx`). [The diagnostics reference](diagnostics-selfhost.md)
has each message. A program without a threadlocal is built byte for byte
as before.

`tests/186_threadlocal_runtime.mlx` starts two threads by hand with
`@spawnThread`, gives each an arena with its area and copies the image
there, and has each count a million times in the same-named variable:
each ends with its own count, and the main thread's own counter has
only what the main thread added.
`tests/threads/threadlocal_main_runtime.mlx` checks the main thread's
area (each kind of initial value, the layout, `@tlsImage()`, a second
arena with an area of its own) and
`tests/threads/threadlocal_address_tail_runtime.mlx` an image that ends
with an address; `tests/run_threads.sh` runs them with the refused
fixtures.

### Tasks

`std.task` ([`stdlib.md`](stdlib.md), "Tasks") is the way to use several
threads without starting one: `task.scope { task.spawn { ... } }` and the
loops `parallel_for`, `parallel_chunks`, `parallel_map`, `parallel_reduce`.
The compiler knows a task's body (`spec/00-language/threads.xml`, "Tasks")
and refuses what would race:

- What a body uses of the function around it is captured by a table:
  numbers and structs by copy, owners by move, a `const` owner or `@shared`
  place by reference where the scope ends first. An address of one
  thread's (a slice, a pointer, an iterator) is `MLX-E7006`, a write to a
  capture `MLX-E6009`.
- What tasks read by reference is neither moved nor dropped before the
  scope has ended (`MLX-E6008`).
- A `const` view into an owner declared around the scope (`const values =
  list.items()` of an `std.owned.List`, `box.get()`) goes into a task as
  the view: many tasks read the owner's elements where they lie, and the
  owner stands still until the scope has ended
  (`tests/threads/task_reads_list_runtime.mlx`). A view of an array, a
  plain structure or an `std.ArrayList` does not: nothing holds those
  still.
- What a body reaches through calls is looked at in the lowered program: a
  plain module variable that something writes, std's too, is `MLX-E7008`, a
  foreign function outside `unsafe` `MLX-E7012`, the main thread's
  `std.turns` `MLX-E7015`.
- A Safe Thread (`s.thread(T, options) { ... }`, `stdlib.md`, "Safe
  Threads") has a thread of its own while the scope is open. It takes
  copies and owners and nothing by reference, and what it reaches is held
  to the same rules as a task's.
- In a program that holds a task the ownership warnings `MLX-W6002` and
  `MLX-W7005` are errors in every function that is left in it, and reading
  a member of a tagged union that holds an address looks at the tag first
  (`spec/00-language/unsafe.xml`, "UnionTag"; `ud1` with the reason 2). A
  program without tasks compiles to the same bytes as before.

A call through a function's address counts as a call of every function of
its type whose address the program takes. Not covered: what `unsafe`
code, `@asm` and foreign functions do.

### Work beside a loop

A program with a window has one loop, and what that loop waits for it
does not draw: a directory read in its event handler is a window that
stands still. `std.task` has a third way to use tasks for that, beside
scopes and loops (`std/src/task.mlx`, "work beside a loop"): the loop
starts work, goes on, and takes what the work made when it next turns.

```mlx
const task = @import("std.task")
const work = @import("std.ui.work")

const State = struct {
    host: *host.Host
    works: task.Works               // the works of this window's loop
    listing: task.Work(Part)        // one place for each kind of work
    picture: task.Work(Pixels)
    ...
}

// Once: EVENT_WORK from here on.
work.attend(state.*.host, state.*.works.wake())

// The user opens a directory. `path` is an owner: the task has it from
// here. Asking again cancels what the place still read.
fn open(state: *State, text: []const u8) -> !void {
    const path = try pathOf(text)
    state.*.listing.spawnWith(&state.*.works) |out| { try list(&path, out) }
}

// In a task: parts of 64 names, each posted when it is full.
fn list(path: *const owned.List(u8), out: *const task.Port(Part)) -> !void {
    ...
    try out.post(@move(part))       // Error.Cancelled: the window went on
}

// One result: the body's value.
state.*.picture.spawn(&state.*.works) { return try decode(&path) }

fn onEvent(context: *anyopaque, kind: u32, a: u32, b: i32) -> void {
    if kind == app.EVENT_WORK {
        while state.*.listing.has() {
            var part = state.*.listing.take()
            show(state, &part)
        }
        // After the values: true once, when the work has ended and its
        // last part was taken.
        if state.*.listing.takeEnd() { sorted(state) }
    }
    if kind == app.EVENT_CLOSED {
        work.close(state.*.host, state.*.works.wake())
        state.*.listing.cancel()
        state.*.picture.cancel()
    }
}
```

`examples/work/main.mlx` is the whole of it as a program,
`tests/998_work_beside_use_runtime.mlx` the directory and the picture
without a window. What holds of it is in
`tests/995_work_beside_runtime.mlx` (results, order, the newest wins,
every value ended once), `tests/996_work_beside_close_runtime.mlx`
(cancel and close in kernel waits), `tests/997_work_beside_wake_runtime.mlx`
(the wake), `tests/999_work_beside_edges_runtime.mlx` (the end after the
last value, a cancel that ends what it holds, a loop that is never held
up) and `tests/threads/work_forked.mlx` (a program that forks).

- **`Works`** are the works of one loop. A window has one; two windows
  have two, and what is posted to one does not wake the other. Works that
  never spawned anything have no thread, no descriptor and no memory.
- **`Work(T)`** is a place for work whose values are of type T. `spawn`
  takes a body that returns the one value, `spawnWith` a body that posts
  values through its `Port(T)`: parts, progress. The loop asks `has` and
  takes with `take`, in the order they were posted; `state` is idle,
  running, done or failed, and `failure` gives a failed body's error.
- **The end of a work** is taken as its values are: `takeEnd` is true
  once, when the task has ended (done or failed) and the last value it
  posted was taken. That is where a program sorts what came, takes its
  progress bar away or shows the error. `has()` false and then `state()`
  done is not that moment: the task may post its last value and end
  between the two questions, and the value is still to come
  (`tests/999_work_beside_edges_runtime.mlx` shows it within two
  thousand rounds).
- **The loop is never held up by what it begins.** A spawn queues the
  work and returns; where every thread the pool may have is busy or in a
  wait, the work waits for the first that comes back, and is not run by
  the spawning call. (Only where there is no thread at all it runs
  there: std on aarch64, or a system that refuses the pool its first
  thread.)
- **The newest wins.** Spawning on a place again cancels what it ran, and
  no value of the older work is ever taken, also one that was posted and
  lay there: it ends where it lies. Work that does not replace each other
  has a place each and runs at once.
- **Cancelling** is the scope's cancel (`spec/04-stdlib/task.xml`,
  "Cancelling"): `task.sleep`, `task.ready` and std's waits in the kernel
  end, a computation ends at its next `task.checkpoint()`, a `post` says
  Error.Cancelled. `cancel` ends the work of a view that is gone;
  `Works.close` (the window closes) cancels every work and returns when
  each task has ended. A cancelled place ends what was posted to it and
  not taken at once, on the loop's thread, and what its task still posts
  ends where it is posted: a picture nobody looks at does not stay. A
  window that goes closes its works with `std.ui.work.close`, which also
  tells the loop to attend them no more (their state may be freed
  then); works that live on are closed by their own `close` and
  attended still when they are spawned on again. A place keeps what was
  posted to it until it is taken, also after the works' close; a place
  that goes with its window is given up with `cancel` (as a local its
  `deinit` does that; as a field of a state nothing does, and 224 bytes
  stay).
- **A program that forks.** The child has none of its parent's tasks. One
  that leaves the works alone, or cancels a place, goes on (what a child
  does before it runs a program); one that closes the works would wait
  for ever and is ended with a report, as at the end of a scope
  (`tests/threads/work_forked.mlx`). The wake is closed when a program is
  run (close-on-exec, CLOSE_ON_REPLACE).
- **The wake.** The loop waits on one object more: an event counter on
  Linux, a stream of the kernel's on brixOS (`std/src/task/wake.mlx`,
  `wake.brixos.mlx`). The first post since the loop last looked raises
  it, the others see that it is raised: two million values posted as fast
  as a task can were between 1 and 49 wakes. No timer, and no turn of
  the loop that finds nothing. A loop of the program's own waits on
  `Works.handle()` beside its descriptors and calls `look()` when it is
  ready, or calls `wait(timeoutMs)` when it has nothing else. std.ui's
  loop asks before each wait what to wait on (`task.waited`): attended
  works nothing was spawned on have no descriptor, and works that were
  closed and spawned on again have a new one.
- **What the compiler checks.** The bodies are tasks (`@Task`,
  `spec/00-language/threads.xml`, "Primitives"). The function that spawns
  returns before the work has ended, so a body captures copies and owners
  that are moved in and never a view (`MLX-E7006`); what it reaches is
  checked as any task's (`MLX-E7008`, `MLX-E7012`); a result is sendable.
  `Works` and `Work(T)` hold an address of the loop's thread, so no task
  has one. A program that uses them needs no `unsafe`
  (`tests/threads/e7006_work_beside_captures.mlx`,
  `e7008_work_beside_reach.mlx`).

Two shapes of this were written against the same directory and picture
(`tests/998_work_beside_use_runtime.mlx` has both). In the other the loop
calls a function for each result, `fn(context: usize, part: Part)`,
which whoever started the work gave with a context. It was not chosen:
the function turns the context back into its state inside `unsafe`, and
nothing says that the state is there still when the call comes; a view of
the value cannot be given to a function that is a value (`MLX-E6007`), so
each part is moved into the call; and a place for each work is needed all
the same, to cancel it and for the newest to win. With places the loop
takes when it wants to, in its own handler, with its state as it has it
there.

What it costs (x86_64, four processors, `-O2`): starting a work, being
woken and taking its value is about 14 microseconds; a value posted and
taken is 0.4 microseconds and one allocation of the value's size and 16
bytes; the works of a loop are 24 bytes, made at the first spawn, and a
work 224, which lives until its task has ended and its place let it go.
A std.ui program that attends none is 240 bytes larger than before (the
loop's seventh handle), and its loop does one comparison more a turn; one
that attends and has spawned nothing makes one call more a turn, and has
no thread and no descriptor.

Limits. The pool has twice as many threads as the process has processors
at most; work that waits in the kernel holds one each, so on one
processor a third such work waits for one of the first two
(`task.configure` raises the number); the loop itself does not wait. A value's alignment is 16 at most.
On aarch64, where std has no threads, a body runs within the call that
spawns it and the loop takes its values at once.

### Locks and waits

A `std.sync.Mutex(T, level)` owns the value it guards. `lock()` gives a
guard; while the guard lives the value is reached through it, and nowhere
else. Three rules keep threads and tasks from waiting for each other for
good. The compiler holds the whole program to them, through every call
(`spec/00-language/threads.xml`, "Deadlocks"):

```mlx
var accounts = sync.Mutex(Accounts, 1).init(Accounts.empty())
var journal = sync.Mutex(Journal, 2).init(Journal.empty())

fn transfer(items: []Entry) -> void {
    {
        var book = accounts.lock()       // level 1
        book.data().*.apply(items)
        var lines = journal.lock()       // level 2: above 1, allowed
        lines.data().*.append(items)
    }                                    // both let go, the last one first
    task.parallel_for(items) |item| { report(item) }
}
```

- **Nothing waits for tasks or for another thread while it holds a lock**
  (`MLX-E7016`). The `parallel_for` above stands behind the block of the
  guards; within it, it would be refused. `g.deinit()` ends a guard
  earlier. A function that holds a guard does not call a block it was
  given either: `withLock(body)` cannot know what its caller's block waits
  for. `Condition.wait(&guard)` lets that guard's lock go and is allowed.
- **Locks are taken in rising levels** (`MLX-E7017`). Every mutex names a
  number from 0 up, or `sync.LEAF`, under which no other lock is taken.
  Taking the same lock twice, or two of one level, is a case of it.
  Leave gaps between the numbers of a program's locks. `Once.call` and
  `Lazy.get` run their block under a leaf.
- **A task waits for no other task or thread** but by joining the tasks
  it started (`MLX-E7018`): no `Channel.receive`, no `Condition.wait`, no
  `Thread.join` in a task or an item of a loop. It may lock, and read a
  file or a socket.

A function of your own that waits needs no mark: the compiler finds what
it calls. `blocking(K) fn` is for one that makes a wait of the word layer
(`std.sync.wait`) or answers for one in `unsafe`; K says who ends the
wait: `join` (tasks), `bounded` (the holder of a lock), `kernel` (the
system), `sibling` (another thread or task). A mark that says less than
the function does is `MLX-E7018`.

What the compiler is told in `unsafe`, and what raw threads do, std.sync
and std.task check again when the program runs, and end it with a report:
"a typed lock at level 3 taken while one at level 5 is held", "a wait for
tasks while a typed lock is held", "a task waits for another thread".

What nothing prevents: threads that wait for each other in a ring of
channels; a loop that calls `trySend` until somebody receives; a read,
under a lock, of a pipe this same program would have to write. Two forms
that would be right are refused: a helper that takes a guard's address
and calls `Condition.wait` with it (give it the guard, and have it give
it back), and a call through a function pointer under a guard where some
function of that type waits.

The fixtures are `tests/threads/e7016_*`, `e7017_*`, `e7018_*`,
`mutex_counter_runtime.mlx`, `mutex_early_unlock_runtime.mlx`,
`nested_parallel_runtime.mlx` and the two `*_trap.mlx` beside them
(`tests/run_tasks.sh`).

### Volatile and data races

```xml
<Volatile>Volatile controls observable memory access and is not inter-thread synchronization.</Volatile>
<DataRace>Non-atomic concurrent conflicting access with at least one write is undefined behavior.</DataRace>
```

(`spec/00-language/atomics-tls.xml`)

`volatile` is about observable access, not synchronization, and the
data-race definition backs the `data race` entry in the memory model's
`UndefinedBehavior` list above. A threadlocal is not shared, so it cannot
race unless its address is handed to another thread.

### The fixtures

`tests/25_atomic_signature_gap.mlx` (`@fence()` with no arguments) is Stage
0's fixture from before the call shapes were fixed: mlx0 still rejects every
atomic with `MLX-E9001`; the canonical compiler rejects this one for its
arity and accepts `@fence(seq_cst)`. `tests/182_selfhost_atomic_encoder_runtime.mlx`
checks one encoder primitive (`lock xadd`) at the byte level.

## Summary: guaranteed vs. open today

| Area | Status |
| --- | --- |
| Manual allocation via `std.mem.Allocator` | Specified and enforced |
| No GC / no implicit refcounting / no borrow checker | Specified (Mlx uses `@nocopy`/`@noncopy` + move-tracking instead — see `docs/guide/06-ownership.md`) |
| UB list (use-after-free, double-free, misaligned deref, undefined read, invalid bit pattern, data race, foreign ABI violation) | Specified; some are runtime-checked in safe builds (see `docs/guide/09-unsafe-and-safety.md`), the rest are unchecked by the language |
| Checked/wrapping/saturating overflow, division by zero | Specified; enforced below 64 bits (`tests/524_narrow_overflow_runtime.mlx`), 64-bit checked arithmetic still wraps (`docs/guide/02-operators.md`) |
| Two's-complement signed integers | Specified |
| `threadlocal`, `@tlsImage` | Specified (`<TLS>`: the area at the arena's end, the layout, the image) and implemented on x86_64 (`tests/186_threadlocal_runtime.mlx`, `tests/threads/threadlocal_main_runtime.mlx`); refused with `MLX-E9001` in plugins, shared objects, freestanding programs and on aarch64 |
| `@atomicLoad`/`@atomicStore`/`@atomicRmw`/`@cmpxchgWeak`/`@cmpxchgStrong`/`@fence`, the six memory orders | Specified (names, call shapes, result types, operations, order rules) and implemented on x86_64 and aarch64 (`tests/295_atomics_runtime.mlx`); Stage 0 (mlx0) still rejects them |
| Data race definition | Specified (non-atomic concurrent conflicting access with a write is UB); the atomics are the way to share mutable state across threads |
| `std.task`: scopes, tasks and parallel loops | Specified (`spec/04-stdlib/task.xml`; the rules for a task's body in `spec/00-language/threads.xml`) and implemented, on a pool of threads on x86_64 and one task after another on aarch64 (`tests/run_tasks.sh`, `tools/check_std_task.sh`) |
| `std.sync`: locks with levels, conditions, channels; the rules against deadlocks | Specified (`spec/04-stdlib/sync.xml`; `spec/00-language/threads.xml`, "Deadlocks") and implemented: checked at compile time over the whole program, and by std when it runs (`tests/run_tasks.sh`, `tools/check_std_sync.sh`) |
| `@threadPointer`, `@spawnThread`, `@frameAddress` | Specified (call shapes, the thread pointer's place, the clone semantics, the frame's layout) and implemented on x86_64 and aarch64 (`tests/298_spawn_thread_runtime.mlx`, `tests/300_signed_pointer_loads_runtime.mlx`) |
| `@arena`, `@pause`, `@cycles` | Specified (`<Arenas>`) and implemented on x86_64 and aarch64 (`tests/threads/arena_switch_runtime.mlx`, `cycles_pause_runtime.mlx`, `builtins_aarch64_runtime.mlx` in `tools/aarch64_linux_emulator.py`) |
| `@arenaSwitch`, the frame probe, `--report=frames` | Specified and implemented on x86_64 (`tests/threads/arena_switch_runtime.mlx`, `stack_hole_runtime.mlx`); on aarch64 `@arenaSwitch` is refused with `MLX-E9001` (`arena_switch_aarch64.mlx`) |

A program ends when `main` returns, whatever threads it still has
(`tests/threads/main_ends_program.mlx`): a thread whose work is to be
finished is joined before.

Shared mutable state across threads goes through the atomics (and the
locks built on them); state each thread keeps for itself goes in a
`threadlocal`.
