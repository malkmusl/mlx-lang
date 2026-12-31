# MLX Smart Threads: the interface between the language and the runtime

This file is the **one statement of everything the two sides share**:
SMART-LANG.md (language and compiler) and SMART-RUNTIME.md (kernel
threads, std, scheduler, Observatory). Both cite it as "IF n" (section n
of this file) and do not restate it. A change to a shared fact is made
here, and noted in IF 13.

Status: created in round 2 by the language side's reviser; SMART-LANG.md
round 2 conforms to it. SMART-RUNTIME.md round 2 conforms to it too, and
corrected it where the kernel, the scheduler or std's implementation
decides a shared fact: IF 13, "Changed by the runtime side, round 2",
lists each correction with its reason. SMART-LANG.md round 3 conforms to
it and changed it where the language decides a shared fact (IF 13,
"Changed by the language side, round 3"). SMART-RUNTIME.md round 3
conforms to that and corrected the calls, the kernel's mechanisms and
std's implementation where its own critic showed them wrong (IF 13,
"Changed by the runtime side, round 3"). IF 12 says what is open
between the sides now.

Written against the repository at HEAD 732c16140 (the processor
autodetect is in: `projects/brix/layout.mlx:32` `MAX_CPUS = 256`;
`kernel/process.mlx:79` `MAX_REGIONS = 256`; native call 85 `gpu_fence`
is the last one, `kernel/native/calls.mlx:125`). The compiler and std
did not change between 1c04d8a07 and HEAD (`git diff --stat` is empty for
`compiler` and `std`), so compiler line references of both documents
hold.

## 0. What today's compiler accepts (it decides how signatures are written)

Probes in `probes/lang2/` (run with `run.sh`), compiled
with `mlx-out/bin/compiler/mlx4` at HEAD:

| Probe | What it shows | Consequence here |
|---|---|---|
| `p_default2`, `p_default3`, `p_default4`, `p_anon`, `p_enumlit` | a literal that omits a field with a declared default, an anonymous `.{ ... }` literal and an inferred enum literal `.name` are all `MLX-E4001`, though `aggregates.xml:6` specifies defaults | option types have `pub fn default() -> Self`; examples write `Type.{ ... }` and `Enum.member` |
| `p_errdrop`, `p_errkeep`, `p_optdrop` | an error union is unwrapped only by `try`; it can be bound without `try`; `@discardError` of an `!Owner` and a binding of type `?Owner` run **no** `deinit` | a result that carries an owner is the owner or `E!Owner`; a type whose `deinit` must run is never a payload (IF 5) |
| `p_optcopy`, `p_optmove`, `p_tuplecopy`, `c1/p_movefield` | `a.?` read twice copies an owner (exits 2); `@move(a.?)`, `@move(h.field)` and `@move(pair.1)` are `MLX-E4001` | no API returns `?T`, a tuple or a struct with a non-copyable member that the caller must take out |
| `p_globalinit`, `p_comptimeinit`, `p_globalconst`, `p_globallit`, `p_globalundef` | a module-level `var` is initialized by a literal (nested and generic struct literals work) or `undefined` (zero bytes); a call, a `comptime` call and a copy of a namespaced constant are `MLX-E9001` (`ir/lower.mlx:576-580`) | sealed types that programs keep in globals have an `init` whose body is one `return` of a literal; step L3 lowers such a call as the initializer (IF 5.3) |
| `p_privglobal`, `p_privfn`, `p_privread`, `p_pubglobal`, `priv/main1`; `critic2/mod/main2` | a non-`pub` global or module-level function of another module cannot be named; a `pub var` can be written from outside; struct fields are public whatever they say; **and a non-`pub` method or associated function of another module's type is callable** | `@sealed` covers fields and non-`pub` methods (IF 2.1). (Round 2 tested a module-level function only and said "only fields need `@sealed`".) |
| `critic2/p_explicitdeinit`, `p_guardleak`, `p_receiver`; `lang3/p_movereceiver`, `p_movereceiver2` | an explicit `x.deinit()` is followed by the automatic one; a result that is not bound is never deinitialized; `x.f()` with `self: Self` copies `x`; `@move(x).f()` is `MLX-E6001` today, `Type.f(@move(x))` works | step L0: an explicit `deinit` is a move; a fresh value with a `deinit` must be bound; a consuming method is called as `@move(x).f()`, which L0 makes work (SMART-LANG 4.2) |
| `critic2/p_bitcast`, `p_union`, `p_uniontagged`; `lang3/p_aligncast`, `p_alignconst`, `p_tagstore` | `@bitCast` to a pointer, `@alignCast` to another pointee or from `*const` to `*`, and a read of a union's other member (tagged too: the tag is not checked, and a member store does not set it) all compile outside `unsafe` | step L1 (IF 3, IF 7; SMART-LANG 4.7) |
| `lang3/p_bareblock`, `p_matchunion` | a bare `{` cannot start an argument (`MLX-E2001`); a `match` payload capture does not compile | a block as a call argument is free syntax (IF 2.2); no API relies on payload captures |
| `p_blockingfn`, `p_unsafefn` | `blocking(join) fn` and `unsafe fn` are `MLX-E2001` today | both modifiers are free syntax |
| `p_externcall` | an `extern` call outside `unsafe` compiles (`unsafe.xml` NotRequiredFor) | E7012 is a new restriction, for thread-reachable code only |
| `p_atomglobal`, `p_atomconst` | an atomic write through `*const T` compiles and writes (a module `var`, a `const`) | E7007 / W7005 (IF 7) |
| `p_turnsforge`, `c1/p_heapforge` | with no `unsafe` in the file, `std.turns.Turns.{ .base = @intFromPtr(&victim), ... }` and `std.heap.pointer().*.freeLists[0] = ...` make std write or hand out any address | table T2 and T3 (IF 4) |
| `p_unsafecall_a`/`_b` | a call wrapped in `unsafe { }` has a byte-identical `.text` at `-O0` and `-O2` | migrating T2 call sites adds no code |

Errors are members of declared sets (`const Failure = error { NotFound }`,
`return Failure.NotFound`); `error.Name` is not Mlx. `!T` is the open
error union. Atomic orders and operations are bare names (`monotonic`,
`add`: `atomics-tls.xml` Names); the `blocking` modifier follows that
convention.

## 1. Words

- **Thread entry**: the body of a `@Task`, `@TaskEach` or `@Thread` block
  literal. A raw thread's entry function is not one (it is outside the
  rules, behind `unsafe`).
- **The safe-thread regime**: a program is in it when a task or thread
  block literal is **reachable from its roots** (decided in `optimize`,
  after unreachable functions are removed, so an imported module's
  unused literals do not count). `@spawnThread`, `@arenaSwitch`,
  `threadlocal` and raw `spawnRaw` calls do **not** put a program in
  it. Everything the compiler adds for thread safety that could change
  code or cost compile time is gated on it (IF 9.9), so WebKit, the
  desktop and every other program with raw threads only compile as
  today. (Nor do the video decoders, though the pool runs their pictures:
  they stand on the pool's raw interface, IF 5.1a, and have no block.)
- **Primitive**: a std function listed in table T1 (IF 4). Only
  primitives take task-kind blocks.
- **Extent**: the stretch of the program that ends only after every run
  of a task block has ended. A column of T1, never inferred from user
  code.
- **Closure modules**: the std modules in the compiler's own import
  closure (`codemap.layers:6-18`: `std/bootstrap`, `std/src/crash.mlx`,
  `crash_os.brixos.mlx`, `leaks.mlx`, `diagnostics.mlx`, `turns.mlx`,
  `heap.mlx`, `io.mlx`). The previous canonical compiler builds them and
  `mlx0` parses them (`tools/check_bootstrap.sh`), so they take no new
  syntax, no new builtin and no new type constructor for two compiler
  generations.
- **Steps** are named as in IF 10: K (kernel), S (std), C0 and L
  (compiler), O (Observatory), N (Nebula), X0 (raw threads for C and
  C++: mlxlibc on the native calls), X1 (Linux compatibility).

## 2. What the language gives: type constructors, markers, block kinds

### 2.1 Class qualifiers and markers (all builtin type constructors, parsed like `@noncopy(T)`)

| Written | On | Meaning | Step |
|---|---|---|---|
| `@immutable(P)` | a pointer, slice or many-pointer type | an address of memory nobody writes; `const` implied | L3 |
| `@shared(T)` | a place's type (global, local, field) | several threads touch it, through atomics or a guard only; non-copyable | L3 |
| `@shared(P)` | a pointer type | what `&` of a `@shared` place gives | L3 |
| `@owned(P)` | a pointer, slice or many-pointer type | the unique owner of what it points at; non-copyable | L3 |
| `@local(T)` | any type | the class is LOCAL whatever the fields; a value of it is always a borrow (it lives in the binding declared with it, in arguments and in results anchored at parameters) | L3 |
| `@sealed(T)` | a struct or union | a literal of T, a read or write of a field of T, an `undefined` value of T and **any use of a non-`pub` method or associated function of T** (a call, or its name as a value) are allowed only in T's **home** (E7013): the module that declares T and, when that module is `X.mlx`, the modules under the directory `X/` beside it. The drop is the exception: `x.deinit()` on a whole local binding is allowed anywhere | L3 |

The computed class of a type is `plain`, `local`, `immutable`, `shared`
or `transferable` (`@threadClass(T)`); "sendable" means not `local`. The
pointee of a qualified pointer and the content of a `@shared` place hold
no LOCAL address, at any depth (E7011). A class-qualified, sealed or
non-copyable type is not a union member, and a class-qualified
many-pointer is a field of a sealed type only (E7011). An `@owned(P)`
read through a path that is `const` at any step yields P's `const` form
(through `@immutable`: its `@immutable` form); a write is E7009.

What std's authors rely on from sealing: internals shared by the files
of one home are non-`pub` methods of its sealed types; a `pub` function
is API for every program, also when its file is imported by path. A
sealed value that another home must make (a `Thread(T)` made by
`Scope.thread`, a `Frozen` made from a `Box`) is made through a
`pub unsafe fn`, which only `unsafe` code can call.

### 2.2 Block kinds

| Kind | Written | A parameter of it may be declared by | Runs | Captures |
|---|---|---|---|---|
| sequential | `@Block(fn(A...) -> R)` | any function | on the caller's thread during the call, any number of times | by reference |
| scope | `@Scope(fn(*const X) -> R)`, X a sealed std type | T1 functions only | on the caller's thread, exactly once, during the call | by reference |
| task | `@Task(fn() -> R)` | T1 functions only | at most once, on any thread, before its extent ends | SMART-LANG 5.5 |
| each | `@TaskEach(fn(A...) -> R)` | T1 functions only | any number of times, concurrently, all before its extent ends | by reference into the extent or by copy; never by move; read-only |
| thread | `@Thread(fn() -> R)` | T1 functions only | once, on a thread of its own | by move or copy |

A function outside T1 that declares a parameter of a task kind, and a
block type whose function type has a block-typed parameter, are E4016,
checked per generic instance (`fn relay(comptime B: type, body: B)`
with `B` a task kind is refused where it is instantiated). A block
literal without parameters is written `|| { ... }` or, in an argument
list only, as a bare `{ ... }` (`s.thread(T, options, { ... })`); a
trailing block is never attached to a builtin call (`@noncopy(struct)
{` stays a type).
Blocks are second-class (called or passed on to a parameter of the same
kind; never stored, returned, compared or captured by a task or thread
literal) and their class is LOCAL.

### 2.3 Block values, contexts and generated functions (the protocol std's primitives rely on)

- A block value is **two words**: `(function, context)`.
- The context starts with a 24-byte header: `size: u32` (the whole
  context, header included), `kind: u8` (1 block, 2 scope, 3 task,
  4 each, 5 thread), `reads: u8` (1: a capture leads into the frames or
  the arena of the thread that wrote the literal), two reserved bytes,
  `drop: usize` (the address
  of `__drop`, or 0), `resultDrop: usize` (the address of
  `__result_drop`, or 0: task and thread kinds whose result needs one).
  The captures follow: by reference `*const T`
  (`*T` when a sequential literal writes a `var`), by copy or move `T`.
- **A task's header has 32 bytes** (as built in step 21): after
  `resultDrop`, at byte 24, `function: usize`, the block's own, so that
  the context's address is all std hands on: what runs the task finds the
  function in the copy. The captures of a task and of an each body lie at
  32-byte bounds of the context, whose copy has to lie at one too.
- The block function is `fn(context: *Context, params...) -> R`
  (`*const Context` for the each kind); an aggregate result uses the
  result-slot convention (`FLAG_RETURN_SLOT`, `ir/lir.mlx:153-164`).
- Generated per task and thread literal: `__drop(context: *Context)`
  (drops the moved captures of a block that never ran) and
  `__result_drop(result: *R)` (drops an unjoined non-copyable result).
- Symbols: `path:line:block`, `:scope`, `:task`, `:each`, `:thread`
  (crash reports, profiles, the Thread Inspector).
- What a primitive does with a context, per kind:
  - task, thread: copies `size` bytes into the job record, or into
    std's start block for the thread (a block of the shared heap; not
    the kernel's start record of call 86, which holds registers only).
    This is the one place a non-copyable capture is moved by std; the
    frame copy is dead. If the block never runs, the primitive calls
    `drop`; a result nobody took is dropped through `resultDrop`.
  - each: used in place for `parallel_*` (the call joins before it
    returns), **copied** by primitives whose T1 row says so
    (`Pipeline.stage`). An each context has no moved capture, so the copy
    is bitwise.
  - sequential, scope: called in place.
- Happens-before: the primitive publishes a context with a release
  store, the worker takes it with an acquire load; completion and join
  pair the same way. The compiler inserts no fence.

## 3. Builtins and modifiers

| Name | Shape | Lowering | `unsafe` | Step | For |
|---|---|---|---|---|---|
| `@arena()` | `-> (usize, usize)`: base, end | x86_64: r14, r15. aarch64: the global arena's base and end (after L11: x28, x27) | no | C0 | the worker's reset, identity (IF 9.3) |
| `@arenaSwitch(base, end)` | `(usize, usize) -> void` | sets r14 and r15; an optimizer barrier; a function that contains it is never inlined, and a call is **never removed as redundant** (it is the gate of the frame probe, IF 9.2). On aarch64 before L11: E9001 | yes (E7004) from L1 | C0 | a thread's first instruction on Linux |
| `@pause()` | `-> void` | x86 `pause`, aarch64 `yield`; a LIR opcode | no | C0 | spin windows, `Lock` |
| `@cycles()` | `-> u64` | x86_64 `rdtsc` (the halves joined), aarch64 `mrs cntvct_el0`; a LIR opcode, not a barrier | no | C0 | the user clock (IF 8, call 100), the grain |
| `@tlsImage()` | `-> []const u8` | the program's thread-local image (`__mlx_tls_image`, `__mlx_tls_size`); empty without a `threadlocal` | no | L2 | thread start (IF 9.2) |
| `@threadClass(T)` | `-> ThreadClass` (`plain`, `local`, `immutable`, `shared`, `transferable`) | comptime | no | L3 | generic std code |
| `@isSendable(T)` | `-> bool` | comptime: not `local` | no | L3 | generic std code |
| `@spawnThread(...)` (exists) | Linux clone, `atomics-tls.xml` | as today | yes from L1; W7004 on brixOS targets from L1, E7004 there once S1's `spawnRaw` runs on call 86 | — | the Linux path of `spawnRaw`, mlxlibc on Linux |
| `@threadPointer()` (exists) | `fs:[0]` / TPIDR_EL0 | as today | no | — | C compatibility only; never Mlx identity |
| `@alignCast(P, p)` (exists; unused in the tree) | a pointer cast | as today | **yes from L1** (E7004): it changes the pointee type and drops `const` | — | — |
| `@bitCast(T, v)` (exists) | reinterpretation | as today | **yes from L1 when the source or the target type is address-bearing** (holds, not through a pointer, a pointer, slice, many-pointer, function or block value, or a T3 type); from L0 for non-copyable types, from L3 for class-qualified ones | — | — |

None of the new builtins may be used in the closure modules (IF 1).

| Modifier | Written | Meaning | Step |
|---|---|---|---|
| `unsafe fn` | before `fn`; `unsafe fn(...) -> R` is a type | a call, or a call through such a type, needs `unsafe` (E7004); coercion to a plain `fn` type is E7004; the body is not implicitly unsafe | L1 |
| `blocking(K) fn` | `blocking`, `(`, a bare kind name, `)`, directly before `fn`; `blocking` is not a keyword | the function may wait; K is `join`, `bounded`, `kernel`, `sibling` or `raw` (IF 6). Parsed and recorded from L1, enforced from L8 | L1 / L8 |
| `threadlocal var` | exists in the grammar | one instance per arena, at `[r15 + offset]` (IF 9.1) | L2 |

There is no `threadsafe` modifier: thread-reachable code calls an
`extern` function inside `unsafe` (E7012).

## 4. The compiler's table

One table, in `compiler/selfhost/sema/thread_table.mlx` and, normatively,
in `spec/00-language/threads.xml`. It names std declarations by module
path and name. A fixture per row fails the build if std and the table
drift apart. It exists because (a) only trusted code may promise a join,
and user code must not be able to claim the promise, and (b) the closure
modules cannot carry new syntax.

**T1: primitives.** "Trusted" parameters are borrow arguments the
function may keep until the extent ends (they are exempt from the
borrow-argument check, SMART-LANG 4.3); every other parameter is checked
like any function's.

| Function (module `std/src/task.mlx` unless said) | Block parameter | Extent of that block | Trusted | Other |
|---|---|---|---|---|
| `scope`, `scopeAll`, `scopeWith` | `body: @Scope(fn(*const Scope) -> !T)` | (the literal is the extent S of spawns on its parameter) | — | called exactly once; joins every task and thread of the scope before returning |
| `Scope.spawn` | `body: @Task(fn() -> !T)` | S, when the receiver is written as the parameter of scope literal S (its name, or the sugar of SMART-LANG 5.1); none otherwise | `self` | context copied |
| `Scope.thread` | `body: @Thread(fn() -> !T)` | none | `self` | context copied |
| `parallel_for`, `parallel_for_at`, `parallel_try` | `body: @TaskEach(...)` | the call | `items` | `T` sendable (E7006); context in place |
| `parallel_range` | `body: @TaskEach(fn(usize) -> void)` | the call | — | context in place |
| `parallel_reduce` | `map: @TaskEach(fn(*const T) -> A)` | the call | `items` | `T` sendable, `A` plain (E7006); `combine` is a thread entry (G2's F5; R5: E7008; E7012; D3), and std may call it on any worker, in the tree order of the splits |
| `parallel_chunks` (G2's F6; 3.6 #17 of SMART-THREADS) | `body: @TaskEach(fn(usize, []T) -> void)` | the call | `items` | `T` plain, MLX-E7006 checked per instance ("the items of `parallel_chunks` cross threads; field ... is LOCAL"); `size` 0 traps at entry; `items` is cut into the pieces `items[at .. at + min(size, items.len - at)]` for `at` = 0, `size`, 2·`size`, ... below `items.len`, computed without overflow (`at` advances while `items.len - at > size`; never `at + size` first); the last piece holds the rest; zero items give no run; each run gets its first index `at` and its own piece; context in place |
| `parallel_map` (the same) | `body: @TaskEach(fn(usize, []const S, []T) -> void)` | the call | `source`, `target` | `S` and `T` plain, MLX-E7006 per instance; `size` 0 traps at entry; `target` is cut as `parallel_chunks` cuts `items`; every run gets the whole `source`, read-only, and its first index `at`; std traps at entry when the byte ranges `source.ptr .. source.ptr + source.len·@sizeOf(S)` and `target.ptr .. target.ptr + target.len·@sizeOf(T)` overlap (bytes, not indexes: `S` and `T` may differ in size; an empty range overlaps nothing; computed without overflow); context in place |
| `pipeline` | `build: @Scope(fn(*const Pipeline(T)) -> !void)` | (the literal is the extent P) | — | `T` sendable; **called exactly once** (G2's G7; the row is step 32's to add to the table); joins every stage before returning (so row 3 of the capture table holds for `build`: it may move a captured owner once) |
| `Pipeline.stage` | `body: @TaskEach(fn(*T) -> void)` | P, when the receiver is P's parameter; none otherwise | `self` | context **copied** |
| `Pipeline.run` | `source: @Block(fn() -> ?T)` | (sequential) | `self` | joins every stage before returning |
| `std/src/sync.mlx`: `Once.call`, `Lazy.get` | `init: @Block(...)` | (sequential) | — | the block runs **under a leaf guard** (IF 6) |
| `std/src/sync.mlx`: `Condition.wait` | — | — | — | **releases its guard argument** for the wait (IF 6) |

**T2: closure functions treated as `unsafe fn`** (they make an address
from a caller's integer, or hand out a writable address of trusted
state, and their source cannot say `unsafe fn`). First entries, from the
code: `std/src/turns.mlx`: `fillWord`, `used`, `left`, `beginAt`,
`moveFill` (`turns.mlx:197-291`); `std/src/heap.mlx`: `pointer`
(`heap.mlx:104`). Step L1's report (`mlx4 --report=raw-wrappers`)
completes the list. (As built, the table also holds SMART-THREADS 3.6
#1's six: `brix.unmap`, `upcall`, `upcallReturn`, `setThreadPointer`,
Linux's `mmap` and `munmap`. The report's first run names 118 more
function entries in closure modules, `turns.confirm` and
`turns.leftUntil` among them, which hand their integer to `fillWord`:
they are in `tools/raw_wrappers.baseline` and wait for gate G1.) (An allocator's `free`, and
`tinypage_allocator.free(address: usize)`, check or index with the
address and make none from it: they are not T2. Freeing what is still
used is SMART-LANG's O2 (a).) Call sites
outside the closure today (`mlx-codemap callers`): `used` about 150, all
in `projects/nebula/tests` (they move to `turns.usedBy(*const Turns)`,
a plain function added to `std.turns`); `beginAt` 4 in
`std/src/build.mlx`; `heap.pointer` 3 in `tests/390_heap_runtime.mlx`;
`fillWord`, `left`, `moveFill` none.

**T3: closure types that are opened only inside `unsafe`** (their
integer fields become addresses in `unsafe` code):
`std/bootstrap/general_purpose_allocator.mlx` `Heap`; `std/src/turns.mlx`
`Turns`. Outside the closure modules **a literal of a T3 type and a
store into one of its fields need `unsafe` (E7004)**. Reading a field
is free, and so is `undefined`: 59 declarations say
`var t: turns.Turns = undefined` and hand it to `begin` (for example
`projects/shell/exec.mlx:61`), and a `Turns` used before `begin` is
SMART-LANG's O2 (c). A T3 type counts as address-bearing for `@bitCast`
and for unions (IF 3). Outside uses to migrate: the compositor's
`turns.Turns.{ ... }` literal (`projects/desktop/compositor/main.mlx:499`)
is wrapped in `unsafe`, or becomes `turns.idle()`; its `.turns.base`
reads stay. A wrapped literal or store compiles to the same bytes
(probe `lang3/p_lit_a`/`_b`), so T2 and T3 leave every program
byte-identical. L1's report completes the list.

**T4: arena-releasing functions**: `std/src/turns.mlx` `turn`,
`moveFill`; `std/src/thread.mlx` `Turns.turn` (E7015, SMART-LANG 7.3).
And **every function of `std/src/turns.mlx`** is "main-arena only": not
reachable from a thread entry (E7015), because `turns.locate` caches one
arena for the process (`turns.mlx:36`).

## 5. The std API

Signatures are exact. "Markers" are what the type is declared with;
"class" is its computed class. Every type below is `@sealed`. No type
here that has a `deinit` which must run (a `Guard`) is ever a field, an
element or a payload (E7011), because Mlx runs `deinit` for bindings
and by-value parameters only (`ownership.xml:68-69`, probes of IF 0);
and a fresh value of a type with a `deinit` must be bound, passed,
returned or `try`ed (E6002), so `_ = m.lock()` does not compile. A
method that takes `self: Self` consumes its receiver and is called as
`@move(x).f()` (`@move(m).into()`, `@move(frozen).forever()`,
`@move(region).freeze()`).

### 5.1 `std.task` (`std/src/task.mlx`, `std/src/task/*.mlx`; step L6 with a serial implementation, S3 the pool, S4 the smart parts)

**Built in step 21**, on the pool since step 26 (x86_64; serial on
aarch64), but for `Channel` (std.sync has it) and `pipeline`; `Scope.thread`
in step 22, on the pool. The types a call can
tell need not be written (SMART-LANG 5): `s.spawn { ... }`,
`task.parallel_for(xs) |*x| { ... }`. Options are a scope's
(`scopeWith`): a deadline and a grain, which are kept to, and a priority, a kind of core, a domain and processors, which
the pool does not go by yet. A single task has none: `Scope.spawnWith`,
which took them for one task and did nothing with any, is gone.

```mlx
pub const Error = error { Cancelled }
pub const ChannelError = error { Closed, Cancelled }
pub const Priority = enum(u8) { inherit, interactive, normal, background }
pub const CoreKind = enum(u8) { any, performance, efficient }
pub const State = enum(u8) { queued, running, done, failed, cancelled }
pub const StageMode = enum(u8) { serial, parallel }

pub const Options = struct {            // plain; per scope
    priority: Priority                  // inherit: the enclosing scope's
    kind: CoreKind                      // any: the runtime chooses by load and energy
    domain: u16                         // 0xFFFF: the runtime chooses
    affinity: std.thread.CpuSet         // CpuSet.all(): none (a hard set gets a pinned worker)
    deadline: u64                       // monotonic ns; 0: none. The scope is cancelled when it passes
    grain: usize                        // parallel_*: items a chunk; 0: the runtime chooses
    pub fn default() -> Options
}

pub const Config = struct {             // plain; the pool, SMART-RUNTIME 2.3, 2.5
    workers: usize                      // 0: the allowed processors less one, at least 1
    energy: std.thread.Energy           // inherit: balanced
    retireMs: u32                       // a parked worker ends after this long; 0: 1,000
    pub fn default() -> Config
}

pub blocking(join) fn scope(comptime T: type, body: @Scope(fn(*const Scope) -> !T)) -> !T
pub blocking(join) fn scopeAll(comptime T: type, body: @Scope(fn(*const Scope) -> !T)) -> !T
pub blocking(join) fn scopeWith(options: Options, comptime T: type, body: @Scope(fn(*const Scope) -> !T)) -> !T
pub fn checkpoint() -> Error!void       // Error.Cancelled once the running task's scope, or a scope around it, is cancelled
pub fn workerIndex() -> usize           // a worker's place; workerRows() - 1 on every thread outside the pool
pub fn workerRows() -> usize            // the rows of a table with one for each thread that may run a scope's tasks
pub fn configure(config: Config) -> void    // workers, energy mode: SMART-RUNTIME 2.3, 2.5
pub blocking(kernel) fn sleep(nanoseconds: u64) -> Error!void       // the scope's cancel and its deadline end it
pub blocking(kernel) fn ready(descriptor: isize, writable: bool, timeoutMs: isize) -> Error!bool    // before a read or a write that knows of no scope

pub blocking(join) fn parallel_for(comptime T: type, items: []T, body: @TaskEach(fn(*T) -> void)) -> void
pub blocking(join) fn parallel_for_at(comptime T: type, items: []T, body: @TaskEach(fn(usize, *T) -> void)) -> void
pub blocking(join) fn parallel_try(comptime T: type, items: []T, body: @TaskEach(fn(*T) -> !void)) -> !void
pub blocking(join) fn parallel_range(start: usize, end: usize, body: @TaskEach(fn(usize) -> void)) -> void
pub blocking(join) fn parallel_reduce(comptime T: type, comptime A: type, items: []const T, identity: A,
                                      map: @TaskEach(fn(*const T) -> A), combine: fn(A, A) -> A) -> A
pub blocking(join) fn pipeline(comptime T: type, options: Options, build: @Scope(fn(*const Pipeline(T)) -> !void)) -> !void   // S4
// SMART-THREADS 3.4 and 3.6 #17, step 21:
pub blocking(join) fn parallel_chunks(comptime T: type, items: []T, size: usize, body: @TaskEach(fn(usize, []T) -> void)) -> void
pub blocking(join) fn parallel_map(comptime S: type, comptime T: type, source: []const S, target: []T, size: usize,
                                   body: @TaskEach(fn(usize, []const S, []T) -> void)) -> void
```

| Type | Markers | Class | Members | Notes |
|---|---|---|---|---|
| `Scope` | `@local(@sealed(@noncopy(struct)))` | local (its state is `@shared` places, so that two handles of it coexist; its list of tasks is its own thread's, and step 28 lets a task have a `const` view of any owner that is not local) | `spawn(self: *const Scope, comptime T: type, body: @Task(fn() -> !T)) -> Handle(T)`; `spawnWith(self: *const Scope, options: Options, comptime T: type, body: @Task(fn() -> !T)) -> Handle(T)`; `blocking(sibling) thread(self: *const Scope, comptime T: type, options: std.thread.Options, body: @Thread(fn() -> !T)) -> std.thread.SpawnError!Thread(T)`; `cancel(self: *const Scope) -> void`; `failed(self: *const Scope) -> usize` | made only in `scope*`'s own frame; handed out only as `*const Scope`, a borrow. There is **no free `task.spawn`** and no root scope |
| `Handle(T)` | `@local(@sealed(@noncopy(struct)))`, no `deinit` | local | `blocking(join) join(self: *const Self) -> !T` (the result, the task's error, or `Error.Cancelled`; a second call traps); `blocking(join) wait(self: *const Self) -> State`; `state(self: *const Self) -> State` | a borrow of its scope; an unjoined task is joined by the scope, its result dropped by `__result_drop` |
| `Thread(T)` (declared in `std/src/thread.mlx`) | `@local(@sealed(@noncopy(struct)))`, no `deinit` | local | `blocking(sibling) join(self: *const Self) -> !T`; `cancel(self: *const Self) -> void`; `state(self: *const Self) -> State` | a **Safe Thread**: a thread of its own on an arena of its own. A borrow of its scope: the scope's end cancels it, then joins it with the deadline `Options.stopMs` (SMART-RUNTIME 2.6). x86_64 only: elsewhere `Scope.thread` is refused when the program is compiled |
| `Pipeline(T)` (S4) | `@local(@sealed(@noncopy(struct)))` | local | `stage(self: *const Self, mode: StageMode, body: @TaskEach(fn(*T) -> void)) -> void`; `blocking(join) run(self: *const Self, source: @Block(fn() -> ?T)) -> !void` | stages run per item as tasks and never wait on each other; `run` calls `source` on the calling thread until it returns null |
| `Channel(T)` | `@sealed(@noncopy(struct))`, `deinit` drops what is left | shared | `init(allocator: std.mem.SharedAllocator, capacity: usize) -> std.mem.AllocError!Self`; `blocking(sibling) send(self: *const Self, item: T) -> ChannelError!void` (on an error the item is dropped); `blocking(sibling) receive(self: *const Self) -> ChannelError!T` (`Closed` once closed and drained); `close(self: *const Self) -> void`; and, **only when `@isCopyable(T)`**: `blocking(sibling) next(self: *const Self) -> ChannelError!?T` (null once closed and drained, so a loop can end without an error), `trySend(self: *const Self, item: T) -> bool`, `tryReceive(self: *const Self) -> ?T` | `T` sendable (E7006). Until payloads can be moved out (SMART-LANG V5) the non-blocking forms exist for copyable items only, so in task code (where `sibling` waits are refused) channels carry copyable items; owners travel by capture and by result |

Semantics both sides rely on:

- `scope`: on return of the body it joins every task and thread of the
  scope. The result is the body's value; or the body's error (the scope
  is cancelled first); or, fail fast, the first error of a task nobody
  joined (the siblings are cancelled); or `Error.Cancelled`. A body's
  `Error.Cancelled` gives way to such a task's error: with tasks at the
  same time `try left.join()` answers `Cancelled` because `right` failed,
  and the scope's answer is `right`'s error. (std.task tells it by a
  `match`, so in a program with std.task no two errors have the same
  number.) `scopeAll`
  does not cancel on a task's error and returns the first one after all
  ended; `Scope.failed()` counts them.
- `spawn` never fails. **A task that cannot be queued runs inline, at
  the spawn**: when no job record can be had; when the spawning thread
  has no deque (no outside slot left, a foreign thread, aarch64 before
  L11); and when no worker can be had for it and none is running a task
  (SMART-RUNTIME 2.3). Never "at its join" as the only chance: the
  scope's body may wait for the task in a `sibling` wait first, and a
  task cannot wait for the body (E7018). L6's serial implementation runs
  every task this way. A cancelled scope's task is dropped at the spawn.
- **A Safe Thread's error that nobody joined follows the task rule** when
  the thread returned it before its scope's end asked it to stop: it is
  the scope's first error (fail fast cancels the scope), or is counted by
  `scopeAll`. What a thread returns after the scope's end cancelled it
  (usually `Cancelled`) is dropped: stopping its long-lived threads does
  not turn a scope's value into an error. A thread not begun when its
  scope is cancelled never runs; its state is `cancelled`.
- **The scope's body that returns a `Cancelled`** (`task.Error`'s,
  `sync.ChannelError`'s or `sync.WaitError`'s) after a task or a thread
  failed only hands on what that failure did to it: the scope's answer is
  the failure.
- **`parallel_chunks` and `parallel_map`** (G2's F6): `size` 0 traps at entry; `items` (`target`) is cut into
  the pieces `items[at .. at + min(size, items.len - at)]` for `at` = 0,
  `size`, 2·`size`, ... below `items.len`, computed without overflow; the
  last piece holds the rest and zero items give no run; `parallel_map`
  traps at entry when the byte ranges of `source` and `target` overlap;
  `T` (and `S`) must be plain, MLX-E7006 checked per instance; `items`,
  `source` and `target` are the trusted parameters. A trap at entry
  names the primitive and the reason; a trap inside a run (a checked
  index of `source` at the edge, probe `108`) is the body's and its
  report names the run's `at` (decision 5.4 (a)). Fixtures (in
  `tests/threads/`): `e7006_map_nonplain`,
  `parallel_chunks_size_zero_trap`, `parallel_map_overlap_trap`,
  `parallel_chunks_buffer_runtime`, `parallel_map_blur_runtime`.
- `parallel_*` join before they return; they take priority, kind, domain
  and grain from the innermost open scope of the calling thread; a
  cancelled enclosing scope stops the handing out of chunks (the caller
  sees it at its next `checkpoint`).
- **A join never waits for a task that nobody runs.** It first runs the
  task it waits for itself when that task has not started (it claims
  it, at any depth: the program's own recursion); else it helps with
  other queued work, at most 32 levels deep and only while a quarter of
  its stack is left; it parks only on a task that is running on another
  thread. With joins forming a tree, that is what makes "no join
  deadlocks" true (the runtime critic's C3 shows the hang without the
  first clause). No other wait helps.
- **Cancellation reaches nested scopes.** A scope opened inside a task
  is a child of that task's scope; cancelling a scope cancels its
  descendants (the runtime critic's C6).
- Check points: `checkpoint()`; between `parallel_*` chunks; before a
  queued task starts (`__drop` runs instead); a `kernel` wait of a task
  that std makes through the pool: `task.sleep` and `task.ready`
  (`Error.Cancelled`) and std.net's (their own failure,
  `net.ECANCELED`; 5.1a). **A `bounded` wait is not a check point.**
- **A cancel is delivered to a task once.** Where std hands `Cancelled`
  to code under a cancelled scope (a check point, a `kernel` wait, a
  thread's `sibling` wait, a `join`, `parallel_try`, a nested scope's
  result) the running task is *told*; `Scope.cancel` tells its caller.
  A told task's later `kernel` and `sibling` waits are plain waits, and
  a scope it opens is not cancelled by the cancel it was told of: what
  runs after the error is cleanup (`defer`, `errdefer`, `deinit`; Mlx has
  no `catch`), and cleanup may flush, write and send. `checkpoint()`
  keeps answering `Cancelled`. A task's cleanup is not bounded by the
  runtime; a Safe Thread's is, by `stopMs` (SMART-RUNTIME 2.6).
- Mlx cannot inspect an error union without propagating it (IF 0), so a
  parent that must go on after a task failed asks `handle.wait()` or
  `handle.state()` first and `try`s the `join` only when it is `done`.

### 5.1a The pool's raw interface (`std/src/task/raw.mlx`; step 26, built)

What 5.1's typed API stands on: a function's address, a context's and a
result's, in place of a block and its types. Only std's own modules use
it (`@import("std.task.raw")`); a program takes 5.1. It has x86_64 now,
on Linux and brixOS; elsewhere the serial implementation stays.

```
pub const Place = enum(usize, nonexhaustive) { none = 0 }   // an address: a type of its own, see below
pub const Run = fn(context: usize, result: usize) -> u32    // 0: ended with a result; else its error's number
pub const Drop = fn(place: Place) -> void
pub const Work = struct {
    run: Run
    context: usize          // where the context is now
    contextSize: usize      // copied into the job record; 0: used where it is
    result: usize           // where the result goes; 0: a place of resultSize bytes in the record
    resultSize: usize
    drop: usize             // a Drop's address: a context that never ran (0: nothing)
    dropResult: usize       // a Drop's address: a result nobody took (0: nothing)
    site: usize             // for the reports; 0: where raw.spawn returns to
    reads: usize            // 1: the context leads to values of the spawning thread's arena
}
pub const Task = struct { entry: u64 }                      // the record and its generation

unsafe fn open(scope: *Scope, failFast: bool, deadline: usize) -> void
unsafe fn spawn(scope: *Scope, work: *const Work) -> Task
unsafe blocking(join) fn join(scope: *Scope, task: Task) -> u32     // DONE, FAILED, CANCELLED
fn state(task: Task) -> u32                                 // these and QUEUED, RUNNING
fn mistake(task: Task) -> u32                               // the error's number
fn result(task: Task) -> usize                              // of a DONE one, until release
unsafe fn took(task: Task) -> void                          // moved out: release does not drop it
unsafe fn release(scope: *Scope, task: Task) -> void        // an ended one's record goes back
unsafe blocking(join) fn close(scope: *Scope) -> u32        // joins the rest; the first failed one's error
unsafe blocking(join) fn end(scope: *Scope) -> u32          // the same; the caller itself says when it hands Cancelled on
unsafe fn setGrain(scope: *Scope, items: usize) -> void     // of loops that name none, in it and below it
unsafe fn cancel(scope: *Scope) -> void
fn isCancelled(scope: *Scope) -> bool
fn failures(scope: *Scope) -> u32
fn checkpoint() -> bool                                     // true: cancelled, and the code was told
unsafe blocking(kernel) fn wait(call: fn(argument: usize, deadline: usize) -> isize, argument: usize, answer: *isize) -> bool
blocking(kernel) fn onWord(word: *u32, expected: u32) -> bool
blocking(kernel) fn pause(until: usize) -> bool             // false: cancelled, and the code was told
blocking(kernel) fn ready(descriptor: isize, writable: bool, until: usize) -> isize  // above 0: ready; 0: the time came first; -ECANCELED
unsafe blocking(join) fn over(range: *Range) -> u32         // parallel_*
unsafe fn openKept(kept: *Kept) -> void                     // kept work: see below
noinline unsafe fn push(kept: *Kept, work: *const Work) -> void
unsafe blocking(join) fn closeKept(kept: *Kept) -> void
fn isHere(kept: *const Kept) -> bool
blocking(join) fn sleepOn(word: *u32, expected: u32) -> void
fn mark() -> usize    unsafe fn unwind(to: usize) -> void   // the arena's fill, and back to it
fn configure(workers: usize, retire: usize) -> void         // 0, 0: MLX_TASK_WORKERS or the processors, a second
fn limit(most: usize) -> void                               // the bound on workers; 0: none, every task inline
fn workers() -> usize    fn index() -> usize    fn rows() -> usize    fn figures(into: *Figures) -> void
fn holdThieves(hook: ?fn(entry: u64) -> void) -> void       // a test's: called between a steal and its claim
```

What each side keeps to:

- **The two implementations**: `std/src/task/raw.mlx`, the pool, on
  x86_64, and `std/src/task/run.mlx`, each task at its spawn, where std
  has no threads (aarch64). `std/src/task.mlx` takes one of them when it
  is compiled. What both speak of, `Work`, `Range` and the types of the
  functions, is `std/src/task/work.mlx`. A `Drop`, `Begin` or `Merge`
  takes its addresses as `Place`: the task check follows a call through a
  function's address to every function of its type whose address the
  program takes (SMART-LANG 5.10), and `fn(usize) -> void` is the type of
  half the callbacks there are.
- **The scope** is 104 bytes in the caller's frame that nobody moves
  between `open` and `close`. `open` makes it the calling thread's scope
  and a child of the one the thread was in; `close` puts that one back.
  They nest like frames. `spawn`, `join`, `release` and `close` are the
  opening thread's; `cancel`, `isCancelled` and `failures` anyone's who
  holds the address. The words may be read after `close` until the frame
  goes; a `cancel` by a thread that is none of the scope's tasks must
  have returned by then (it looks at the scope's waiters until each has
  gone).
- **A task from a block** (2.3): `run` is a function the typed layer
  makes per block type. It calls the block's function with the context's
  copy and `result` as its result slot, and answers 0 or the error's
  number: the error itself is the typed layer's to name again
  (`mistake`, and `close`'s answer, are that number).
  `contextSize` is the header's `size`, `drop` its `drop`, `dropResult`
  its `resultDrop`. The copy in the record is the task's; the frame's is
  dead after `spawn`. Context and result lie at 32-byte bounds.
- **When `run` returns not 0** nothing of `result` is read or dropped.
  A task that was told of its cancel and then returned an error ends
  CANCELLED; every other error ends FAILED, counts in `failures`, and
  cancels a `failFast` scope.
- **`join`** may be called on a task until `release`, which every joined
  task gets once (`close` releases the others). A `Task` used after its
  `release` ends the program with a report: its generation is gone by.
- **A task may run inside its own spawn** (5.1), so nothing that a task
  waits for may be an act of its scope's body after the spawn: not a
  word it writes, not the cancel it means to make. The case is rare and
  so easily missed: every thread the pool may have (twice the
  processors, or the target when that is more) sits in a kernel wait
  when the task is spawned. A program that keeps more waits open than
  that gives them threads of their own, or one task that waits for all.
- **`reads`** tells `std.thread.Turns` in debug runs which tasks a turn
  would pull the ground from. A task block with a capture by reference
  gives 1.
- **A range** (`Range`): `items(context, low, high, into)` runs the items
  `low` to `high` and answers 0 or an error's number, which ends the
  loop; `count`; `grain`, the most items a call gets once another thread
  wants work (0: measured on the first items, then about 50 us, and at
  most a share of an eighth for each thread). With `gathers` (a partial
  result's bytes) `begin(context, into)` makes an empty one, `items`
  adds to it and `merge(context, into, from)` puts a later piece's behind
  an earlier's: always in the items' order. The arena goes back after
  every call of `items`; a body that wants it back after every item
  takes `mark` and `unwind`. The context is used in place. A loop that
  the enclosing scope's cancel cut short does not say so (`parallel_try`
  asks `checkpoint` after it, and then its caller was told); the code
  after it is told at its next check point or wait. `close` does say
  so: a scope that the outer one's cancel ended answers Cancelled, and
  its thread was told.
- **`wait`** makes a kernel call that the scope's cancel ends: the call
  answers `system.INTERRUPTED` (EINTR, ALERTED) and `wait` answers false
  when the scope is cancelled. `deadline` is the scope's: the call
  returns when it passes, with an error (a negative answer). An answer
  that is no error is always handed on, also when the cancel or the
  deadline came with it: the bytes were read, the descriptor is open.
  In code that was told of the cancel it is the plain call, made again
  when a signal ends it: a late alert is no end of a cleanup's call.
- **std.sync's waits** come here by themselves: the first `open` or
  `over` sets `std.sync`'s hook (`park.underScope`), and from then on a
  parked thread stands among its scope's waiters. In a task such a wait
  ends the program with a report (E7018's second line).
- **std's own `kernel` waits** come by the same hook
  (`std/src/sync/kernel.mlx`): the caller asks `kernel.scoped()`, one
  load and one branch, and in a program that has opened a scope it gives
  its call to `kernel.call`, which makes it by `wait` above. So a program
  without tasks makes the calls it made before, and has no std.task in
  it. Told are: std.net (`accept`, `connect`, `send`, `receive`,
  `readable`), std.net.poll's `Set.wait`, std.net.race, the queries of
  std.net.dns and the wait for another's answer in std.net.names;
  `task.sleep` and `task.ready`; and `std.spawn.wait` and the reads of
  `std.spawn.capture`, by `kernel.whole`: another worker comes, but no
  cancel ends them, for their answer has no word for a child that still
  runs. What a cancel ended answers
  `kernel.CANCELLED`, -125, on both systems.
- **Not told**: `std.time.sleepNanoseconds`, std.io and std.fs. They are
  modules of the compiler's import closure (IF 1), which mlx0 has to
  read: no block, no `blocking`, no `unsafe fn` there, and a branch
  in every write of every program. A disk's file ends its wait by itself;
  before a pipe or a terminal a task asks `task.ready`. Nor the waits of
  std.terminal.pty, std.netlink, std.audio, std.displays,
  std.displaymodes, std.gpucard, std.wayland's transport, std.ui,
  std.build's jobs and a Region's channel (`sync/region_os`): each is a
  service's or a UI loop's own wait, with a deadline or on a thread of
  its own; the first task that needs one of them brings its `kernel.call`
  with it. Nor a call a program makes through std.os itself. A worker in
  such a wait counts as running: its scope's cancel waits for it, and
  queued work has one thread fewer until it returns.
- **A foreign thread** (C's, one on another's arena, the main thread in
  an export of a plugin, whose arena is there for the call alone) may do
  all of it: its tasks run at their spawn and its scope is no child of
  anything. Kept work it hands in goes to the workers like any other's.
- **Kept work** is for what goes on after the call that began it
  returned, which no task may: a `Kept` lies where its owner keeps it (a
  decoder's record), from `openKept` until `closeKept` has returned. Any
  thread hands work in by `push`, a piece of it too; nobody joins it, its
  result has no place, no cancel reaches it, and `closeKept` returns when
  all of it has ended. It is queued apart from the scopes' tasks, oldest
  first: workers take it, joins that help do not (it may be long, and one
  piece may wait for another). Where no worker is to be had `push` runs
  it, and the owner that closes runs what of its own is queued itself:
  every worker may be in a task that closes some, or wait for one. It
  runs none of another's, which may wait for what this very thread is a
  part of. A forked child has none of it (`isHere` says so; `closeKept`
  there ends the program with a report, if some was left).
- **`sleepOn`** is a wait of one piece for another's word: no cancel ends
  it, and a worker in it counts as blocked. Whoever uses it must know
  that what it waits for has a thread and waits for nothing it holds.
  `std/src/task/crew.mlx` is what knows it: pieces with numbers, begun in
  their order, which wait only for smaller ones. `crew.open(crew, seats,
  piece, context)`, `give`, `until(crew, word, last)` (the owner's wait,
  in which it does a piece itself when enough are left for the others),
  `sleepOn` (a piece's), `close`. std.h264.decode and std.h265.decode use
  it. Without a pool (aarch64, `limit(0)`) `give` runs the piece.

**What a thread gives back**: `std/src/shared/ends.mlx` has the hooks
that `std.thread` calls at a thread's end and before a turn (`giveBack`,
`atEnd`, `beforeTurn`), words that any thread may be the first to set;
std/bootstrap/thread_block.mlx has the ones that std.crash asks
(`doing`, `holder`, and where a Safe Thread was started).

### 5.2 `std.thread` (`std/src/thread.mlx`; raw layer and `Turns` S1, `Thread(T)` S3)

```mlx
pub const SpawnError = error { OutOfMemory, TooManyThreads, TooManyRegions }
pub const Priority = enum(u8) { inherit, realtime, interactive, normal, background, idle }
pub const Energy = enum(u8) { inherit, efficient, balanced, performance }
pub const CpuSet = struct { bits: [4]u64        // 256 processors
    pub fn all() -> CpuSet
    pub fn only(processor: usize) -> CpuSet }
pub const Options = struct {                    // plain
    name: [16]u8
    priority: Priority
    level: u8                                   // 0..15 within the class
    energy: Energy
    domain: u16                                 // 0xFFFF: none
    affinity: CpuSet
    stackSize: usize                            // 0: 1 MiB
    arenaSize: usize                            // r15 - r14 is the least 2^k + 8 (k 16 to 46; the 8 the fill word) at least this; 0: 1 GiB + 8 (IF 9.1)
    stopMs: u32                                 // a Safe Thread's join deadline at its scope's end; 0: 5,000
    pub fn default() -> Options
    pub fn named(name: []const u8) -> Options
}

// The raw layer: outside the guarantees.
pub const Start = struct {
    entry: fn(argument: usize) -> void
    argument: usize
    stack: usize                                // 0: std maps one (IF 9.1)
    tls: usize                                  // the FS base, for C code; 0: none
    arenaBase: usize                            // 0: std maps an arena of the thread's own, options.arenaSize long
    arenaEnd: usize                             // with arenaBase: the end (r15); options.arenaSize is not read
    options: Options
    pub fn default(entry: fn(argument: usize) -> void, argument: usize) -> Start
}
pub unsafe fn spawnRaw(start: Start) -> SpawnError!RawThread      // a plain `fn` until L1
pub fn current() -> ?*Block                     // IF 9.3; null: a foreign thread
pub fn id() -> u32                              // the native id: a load from the thread block; a foreign thread asks call 90
pub fn setPriority(priority: Priority, level: u8) -> void         // and setAffinity, setName, setEnergy, yieldTo(id)
pub fn topology() -> *const Topology            // call 96, read once
pub fn times(into: []CpuTime) -> usize          // call 95
```

| Type | Markers | Class | Members |
|---|---|---|---|
| `RawThread` | `@sealed(@noncopy(struct))` (a plain struct until L3) | transferable | `blocking(sibling) join(self: *Self) -> void`; `blocking(sibling) joinUntil(self: *Self, deadline: u64) -> bool`; `detach(self: *Self) -> void` |
| `Turns` | `@local(@sealed(@noncopy(struct)))` | local | `begin(poison: bool) -> Turns` (on `@arena()`); `turn(self: *Self) -> void` (T4); `used(self: *const Self) -> usize` |
| `Thread(T)` | IF 5.1 | | made by `Scope.thread` only (`pub unsafe fn adopt(node: usize) -> Self` is std.task's way to it) |

As built, `Options` has `name`, `stackSize`, `arenaSize` and `stopMs`,
`SpawnError` has the three names above, and the fields for the priority,
the energy, the domain and the affinity come with K4b (step 31).

A thread's end is its **exit word**: the kernel writes 0 into it and
wakes it. `RawThread.join` and the join of a `Thread(T)` wait on that
word on both systems; std's threads take no handle (SMART-RUNTIME 3.1).

There is **no free-standing safe spawn** in the first version: a Safe
Thread is started on a scope (`Scope.thread`) and cannot outlive it.
`std.thread.Turns` is the turns of any std thread, the main one
included; `std.turns` stays the main thread's and the closure's (T4).

### 5.3 `std.sync`, `std.owned`, `std.mem` (`std/src/sync.mlx`, `owned.mlx`, `mem.mlx`; untyped layer S1, typed layer S2)

```mlx
// std.mem
pub const AllocError = error { OutOfMemory }
pub const SharedAllocator = struct { context: @shared(*anyopaque), alloc: ..., resize: ..., free: ... }   // the Allocator's functions; a sendable context
pub const shared: SharedAllocator       // the process heap; a constant (its functions find the heap themselves), usable in a module-level initializer
// SharedAllocator.allocator(self: SharedAllocator) -> Allocator : the same heap as a plain `Allocator` (its context LOCAL, made in std's
// `unsafe`), for today's containers. Both go through the calling thread's cache from S3 (SMART-RUNTIME 3.5); `std.heap`'s own
// plain allocator does not, so that a single-threaded program's allocation path keeps its instructions.

// std.sync, the word layer and the untyped layer (S1; marks and `unsafe fn` from L1)
pub blocking(raw) unsafe fn wait(word: *const u32, expected: u32, deadline: u64) -> WaitResult      // Word.wait: call 88 / futex
pub unsafe fn wake(word: *const u32, count: u32) -> u32                                             // Word.wake: call 89
pub unsafe fn move(from, expected: u32, to, wakes: u32, moves: u32) -> ?u32                         // call 95, FUTEX_CMP_REQUEUE; it does not wait
pub const LEAF: u16 = 0xFFFF
```

As built (steps 8 and 19; `spec/04-stdlib/sync.xml` is the text): a word
is a `@shared(*u32)`; `wait` has no deadline and answers nothing (its
caller looks at the word again), `wake` answers nothing and is a plain
function. A method takes no `comptime` parameter, so `Region.alloc(T)` and
`get(ref)` are `Ref(T).alloc(&region)`, `ref.get(&region)`, `getMut` and,
of a FrozenRegion, `getFrozen`; `call`, `get` and `tryGet` take their
blocks since step 20. `Mutex`, `RwLock` and `Lazy` have
a `deinit` that ends the value they hold. A `Box` is one word, and its
block begins with a count and its `SharedAllocator`, as `Shared`'s and
`Frozen`'s do. `PiMutex` and `PiCondition` are `unsafe fn`s with no
level.

| Type | Markers | Class | Members | Kind, level |
|---|---|---|---|---|
| `Lock` (untyped) | a plain struct of one `u32` until L3, then its word is `@shared` | shared | `lock(self: *const Lock) -> void`, `unlock(self: *const Lock) -> void`, `tryLock(self: *const Lock) -> bool` | `lock` is `blocking(bounded)`; no level, no guard: for trusted code that guards plain state inside `unsafe` |
| `Once` | `@sealed(@noncopy(struct))`, `init() -> Once` one `return` of a literal | shared | `blocking(bounded) call(self: *const Once, init: @Block(fn() -> void)) -> void` | leaf; T1: its block runs under a leaf guard |
| `Lazy(T)` | the same | shared | `init() -> Self`; `blocking(bounded) get(self: *const Self, make: @Block(fn() -> T)) -> @immutable(*const T)`; `blocking(bounded) tryGet(self: *const Self, make: @Block(fn() -> !T)) -> !@immutable(*const T)` (on an error the `Lazy` stays empty and the next call tries again) | leaf; T1 as `Once`. T holds no LOCAL address. For a module-level `Lazy` the result is static. T's own `@shared` places are reached through the result (a `Channel` in a `Lazy` is sent on through it) |
| `Mutex(T, level)` (`comptime level: u16`) | `@sealed(@noncopy(struct))`; state and data are `@shared` places | shared | `init(value: T) -> Self` (one `return` of a literal); `blocking(bounded) lock(self: *const Self) -> Guard(T, level)`; `tryLock(self: *const Self) -> TryGuard(T, level)`; `into(self: Self) -> T` | level; `Mutex(T, LEAF)` is a leaf |
| `Guard(T, level)` | `@local(@sealed(@noncopy(struct)))`, `pub const lockLevel: u16 = level`, `deinit` unlocks | local | `data(self: *Self) -> *T`; `read(self: *const Self) -> *const T` | never a field, element or payload |
| `TryGuard(T, level)` | as `Guard` | local | `held(self: *const Self) -> bool`; `data(self: *Self) -> *T` (traps when not held) | `tryLock` cannot return `?Guard` (IF 0: no `deinit` for a payload) |
| `RwLock(T, level)`, `ReadGuard`, `WriteGuard` | as `Mutex` and `Guard` | shared / local | `blocking(bounded) read(self: *const Self) -> ReadGuard(T, level)`; `blocking(bounded) write(self: *const Self) -> WriteGuard(T, level)` | level |
| `Atomic(T)` | `@sealed(@noncopy(struct))` over a `@shared(T)` | shared | `load`, `store`, `swap`, `add`, `compareExchange` on `*const Self` | none |
| `AtomicOwner(T)` | the same over `@shared(?@owned(*T))` | shared | `put(self: *const Self, value: Box(T)) -> void` (drops the old one); `take(self: *const Self) -> TakeError!Box(T)` (`TakeError = error { Empty }`) | none; only `xchg` underneath |
| `Condition` | `@sealed(@noncopy(struct))` | shared | `blocking(sibling) wait(self: *const Self, guard: *Guard(T, L)) -> void`; `signal`, `broadcast` | T1: releases its guard argument |
| `Latch`, `Event`, `Semaphore` | the same | shared | `blocking(sibling) wait` / `acquire`; `set`, `release`, `countDown` | — |
| `Shared(T)` | `@sealed(@noncopy(struct))`, one atomic count, `deinit` | shared | `init(allocator: SharedAllocator, value: T) -> AllocError!Self`; `get(self: *const Self) -> *const T` (a borrow; T's own `@shared` places are reached through it); `clone(self: *const Self) -> Self` | T holds no LOCAL address |
| `Frozen(T)` | `@sealed(@noncopy(struct))`, one atomic count, `deinit` | immutable | `std.sync.freeze(comptime T: type, allocator: SharedAllocator, value: T) -> AllocError!Frozen(T)`; `Frozen(T).fromBox(box: Box(T)) -> Frozen(T)` (no copy); `get(self: *const Self) -> @immutable(*const T)` (a borrow of the handle); `clone(self: *const Self) -> Self`; `forever(self: Self) -> @immutable(*const T)` (static; never freed) | — |
| `FrozenSlice(T)` | the same | immutable | `std.sync.freezeCopy(comptime T: type, allocator: SharedAllocator, items: []const T) -> AllocError!FrozenSlice(T)` (T copyable, no `deinit`, no LOCAL address); `get(self: *const Self) -> @immutable([]const T)`; `clone` | — |
| `std.owned.Box(T)` | `@sealed(@noncopy(struct))`: `pointer: @owned(*T)`; the count and the `SharedAllocator` lie before the value | transferable | `init(allocator: SharedAllocator, value: T) -> AllocError!Self`; `get(self: *const Self) -> *const T`; `getMut(self: *Self) -> *T`; `deinit` | T holds no LOCAL address |
| `std.owned.List(T)` | `@sealed(@noncopy(struct))`: `@owned([*]T)` storage | transferable | `init(allocator: SharedAllocator) -> Self`; `append(self: *Self, item: T) -> AllocError!void`; `items(self: *const Self) -> []const T`; `itemsMut(self: *Self) -> []T`; `clear`; `deinit` | — |
| `Region`, `FrozenRegion` | `@sealed(@noncopy(struct))` | transferable / immutable | `Region.alloc(self: *Self, comptime T: type) -> AllocError!Ref(T)` (T plain: numbers, bools, enums and what is made of them; no address of any class, no function, nothing sealed, since a `Ref` names any bytes); `get(self: *const Self, ref: Ref(T)) -> *const T` (bounds checked: a `Ref` is an integer); `freeze(self: Self) -> FrozenRegion`; between processes `initShared(allocator) -> AllocError!Self`, `blocking(kernel) sendTo(self: Self, channel: isize, note: u64) -> RegionError!void`, which unmaps the sender's views first (SMART-RUNTIME 3.3), and `unsafe blocking(kernel) receiveFrom(allocator, channel: isize) -> RegionError!Self` | — |

Module-level bindings: a module-level `var` or `const` of a
class-qualified non-copyable type must be of class `shared`, is
initialized by its `init` (L3 lowers a call of a function whose body is
one `return` of a literal as the initializer: `Mutex`, `RwLock`,
`Atomic`, `AtomicOwner`, `Once`, `Lazy`, `Condition`, `Latch`, `Event`,
`Semaphore`), and is never moved, reassigned or deinitialized (E7011,
E6008). **`Channel` and `Shared` allocate in `init` and return an error
union, which no initializer can be; at module level they live in a
`Lazy`**: `var lines = Lazy(Channel(Line)).init()` and
`try lines.tryGet(|| { return Channel(Line).init(std.mem.shared, 64) })`.
Owners (`Box`, `List`, `Frozen`, `Region`) live in frames or inside a
shared type.

## 6. Blocking kinds

| Kind | Declared on | In task code (reachable from a `@Task` or `@TaskEach` body) | While a `Guard` is live | 
|---|---|---|---|
| `join` | `scope`, `scopeAll`, `scopeWith`, `Handle.join`, `Handle.wait`, `parallel_*`, `pipeline`, `Pipeline.run` | allowed: the waiter helps | **refused** (E7016) |
| `bounded` | `Mutex.lock`, `RwLock.read`, `RwLock.write`, `Once.call`, `Lazy.get`, `Lock.lock` | allowed: a holder never waits for the program, so the wait ends | only a lock whose level is **above** every live guard's (E7017); `Once`, `Lazy` and `Mutex(T, LEAF)` are leaves: allowed under a non-leaf guard, nothing bounded under them |
| `kernel` | std's wrappers of calls that wait in the kernel (sockets, `sleep`, `wait` on handles; std.io and std.fs are the closure's and declare no kind) | allowed: where the wrapper tells the pool (5.1a lists which do) the worker counts as blocked and a spare runs (SMART-RUNTIME 2.5), and it is a check point until the task was told of its cancel (IF 5.1) | allowed; reported at run time over 10 ms. **Not covered by the deadlock rules** when the other end is this program (O4) |
| `sibling` | `Channel.send`, `Channel.receive`, `Channel.next`, `Condition.wait`, `Latch.wait`, `Event.wait`, `Semaphore.acquire`, `Thread.join`, `RawThread.join`, `RawThread.joinUntil`, `Scope.thread` | **refused** (E7018) | **refused** (E7016), except that the guard given to `Condition.wait` does not count for that call |
| `raw` | `std.sync.wait`, `std.sync.move` (the word layer) | callable only inside `unsafe` (they are `unsafe fn`), and only from a function that declares a kind (E7018) | — |

How a function gets its kind (`thread_check`, SMART-LANG 5.10): a
declared kind is what its callers see, and it is a trust mark; an
undeclared function has the union of the kinds of **every function it
calls, inside `unsafe` or not** (std's existing `unsafe` blocks, written
for casts, hide no wait), through indirect calls by a type-based
approximation, and of the block literals it is given. The LEVEL of a lock
goes through a declared function too, unless the call stands in `unsafe`;
`bounded` and `kernel` are not told apart (as built, step 25). A declared
function whose calls outside `unsafe` reach a kind other than its own is
E7018 (a mark cannot hide a wait); what a declared function calls
inside `unsafe` is its author's assertion, and that is the only place
where `unsafe` covers a wait. Functions of the closure modules contribute no kind: their
locks (the heap's, the tiny pages') are inner leaves, held across no
call out. Automatic `deinit` calls count as calls. A call of a block
*parameter* while a guard of the callee is live is E7016.

## 7. Diagnostics

"Owner" is who implements it: `sema` (per function, in every program),
`check` (`ir/thread_check.mlx`, whole program, gated: IF 9.9). No code
is used twice; E7014 and W7003, proposed in round 1, are **retired and
not reused**. Messages name the bindings and give the path or chain.

| Code | Name | Text (the form of the first line) | Owner | Step |
|---|---|---|---|---|
| `MLX-E4016` | InvalidBlockUse | "a block cannot be stored / returned / compared / captured by a task" · "`f` takes no block here" · "a `@Task` parameter can be declared only by std.task's primitives" · "a block type cannot take a block" · "`task.spawn` outside a scope literal" · "`break` would leave the block" | sema | L5, L6 |
| `MLX-E6001` | UseAfterMove (exists) | "use of moved value" (also after an explicit `o.deinit()`, which is a move) · new: "`o` is moved inside a loop: the next iteration would move it again" · "`o` is moved on one path only" (at a later use) · "this block may run more than once and would move `b` each time" · "`o` would be lost if this `try` returns; bind the fallible value first" · "`o` is used by a `defer` that runs after this move" | sema | L0 |
| `MLX-E6002` | CopyOfNonCopyable (exists) | "non-copyable value requires @move" for every copying form (argument, assignment, literal member, `p.*`, `a[i]`, `o.?`, a field, a by-value receiver, `for o in` over non-copyable elements) · new, the drop rule: "the result of `lock` has a `deinit`: bind it, pass it, return it or `try` it" · "`deinit` is called explicitly only on a whole local binding (which it moves), on a field of `self` in the type's own `deinit`, or inside `unsafe`" · "`o` still holds a value: call `o.deinit()` or move it before assigning" · "this program runs tasks: W6002 at `path:line` is an error" | sema; check for the last | L0 (L6 for the last) |
| `MLX-E6007` | BorrowEscapes | "a borrow of `list` cannot be assigned / stored in `g` / returned / sent: a borrow is bound where it is declared" · "a borrow of `list` cannot be kept by `f` (it stores it in `saved`)" (a place that is no module variable: "it stores it at PATH:LINE") · "a borrow of `hits` cannot be a member of an owner's literal: an owner is never built from a borrow" · "`m` holds a borrow of `hits`: an owner built around a borrow stays in the function that built it" (an unnamed value: "this owner holds ...") · "this function has more borrows and owners in scope at once than the compiler follows: split it" | sema; check for arguments | L4 |
| `MLX-E6008` | BorrowedOwnerChanged | "`cell` is moved / assigned anew / deinitialized: it is a module-level value of a class-qualified type, which stays where it is as long as the program runs" · "`list` is changed / moved / dropped while `v`, a view into it, is in use" · "`list` is changed through `p` while `v`, a view into it, is in use" · "`list` is borrowed twice in one argument list (in one literal), once to be changed" · "`list` is moved in the argument list that borrows it" · "`m` is moved while tasks spawned in this scope use it" · "`m` is a module-level shared value and is never moved or reassigned" | sema | L4, L6 |
| `MLX-E6009` | InvalidCapture | "a task cannot write `n`, which it captured by copy / by reference" · "`palette` is non-copyable and this body runs once per item" · "`b` cannot be moved, assigned or deinitialized in a block that may run more than once" | sema | L5, L6 |
| `MLX-E6011` | FrameReturned | "what is returned leads to `x` (a parameter; the value of a `for`, a copy of the element), which lies in the function's frame and is gone with it", in every program | the lowered program, before any pass (`ir/frame_returns.mlx`) | L12a |
| `MLX-E7004` | UnsafeRequired (exists) | "`@ptrFromInt` requires unsafe" · new: "`@spawnThread` / `@arenaSwitch` / `@alignCast` requires unsafe" · "`@bitCast` to `*u64` makes an address: it requires unsafe" · "`@bitCast` / `@alignCast` to (from) `@immutable(*const u64)`, a class-qualified type, requires unsafe: only its type's own functions make such a value (it takes the value apart)" (step 16, in every program) · "a member of union `U`, which holds an address, is read / stored / addressed only inside unsafe" · "assign the whole union: a store into a member of a tagged union does not set its tag" · "`f` is an `unsafe fn`" · "`std.turns.fillWord` makes an address from an integer (table T2)" · "a literal of / a store into `turns.Turns` requires unsafe (table T3)" · "an `unsafe fn` is not a `fn`" · "use std.thread.spawnRaw on brixOS" | sema (token scan; `unsafe_boundary.insideUnsafe`) | L1, L3 |
| `MLX-E7006` | LocalAddressCrossesThread | "`view` is a LOCAL `[]u8` and cannot be captured by a task" · "the items of `parallel_for` cross threads; field `out: *u64` of `Job` is LOCAL" · "a task's result / a channel's item / a thread's capture must be sendable" · (step 28, of a view a task captures) "`v` is a view into `list` and cannot be captured by a task: what `list` leads to may be written through another address meanwhile" / "... whose scope this function does not end" · "`a` is what `global` gave back, which may be no view into the owner it was given, and cannot be captured by a task" | sema | L6, L12a |
| `MLX-E7007` | UnsynchronizedSharedAccess | "`stats.hits` is a `@shared` place: read it with an atomic or through a guard" · "copying `stats` copies `stats.hits`, a `@shared` place" · "an atomic load would copy an owner; use `xchg`" · "an atomic write needs `*T` or `@shared(*T)`, this is `*const T`" | sema | L3 |
| `MLX-E7008` | ThreadReachesUnsynchronizedGlobal | "task `path:line:task` reaches global `g` (written at `path:line`) along `a -> b -> c`" · "`g` is read inside `unsafe`, which exempts only the closure modules: declare it `@shared`" · "`p` holds the address of `counter`, a written global". Built for thread entries: "thread `path:line:thread` reaches global `g` ..." | check | L7 (thread entries: L6, built) |
| `MLX-E7009` | WriteThroughImmutable | "a write through an `@immutable` address" · "`self.p` is `@owned`, read through `*const Self`: it is `const` here" | sema | L3 |
| `MLX-E7010` | InvalidClassConversion | "a LOCAL address does not become `@immutable` / `@owned` / `@shared` here; use `std.sync.freeze` / `Box.init` / ..." · "an `@owned` address has no `undefined` value outside `unsafe`" | sema | L3 |
| `MLX-E7011` | SharedPlacement | "`@shared` / an owner / an `@immutable` pointee holds a LOCAL address: field `items: []u8` of `List`" · "a module `const` holds a `@shared` place" · "a module-level `owned.List` (put it in a `Mutex`, or keep it in a frame)" · "a `Guard` cannot be a field, an element or a payload" · "`Box(T)` (class-qualified / sealed / non-copyable) cannot be a union member" · "an `@owned([*]T)` is a field of a sealed type only" | sema | L3 |
| `MLX-E7012` | ForeignCallInThread | "task `path:line:task` reaches the extern `name` along ...; call it inside `unsafe`" | check | L7 (thread entries: L6, built) |
| `MLX-E7013` | SealedType | "`Scope` is sealed: only its home (`std/src/task.mlx`, `std/src/task/`) writes its literals and fields" · "a sealed type has no `undefined` value outside its home" · "`Mutex.unlockRaw` is not `pub`: a sealed type's own methods are called only in its home" (T3 types are E7004, IF 4) | sema | L3 |
| `MLX-E7014` | — | retired | — | — |
| `MLX-E7015` | ArenaReleasedUnderTasks | "`turns.turn` releases this thread's arena while tasks of this scope read `table` by reference" · "task `path:line:task` reaches `std.turns.begin`, which works on the main thread's arena; use std.thread.Turns" | check (both forms, as built: what a scope's body reaches is known only there) | L6 |
| `MLX-E7016` | BlockingUnderGuard | "`parallel_for` waits for tasks (join) while guard `g` is live" · "block `body` is called while guard `g` is live" | check | L8 |
| `MLX-E7017` | LockOrder | "locking level 2 while guard `g` of level 3 is live (through `a -> b`)" | check | L8 |
| `MLX-E7018` | SiblingWaitInTask | "task `path:line:task` reaches `Channel.receive`, a wait for another task or thread, along `a -> b`; pass the value through a result, `task.pipeline`, or a Safe Thread" · "`f` calls a raw wait and declares no blocking kind" · "`f` is declared `blocking(bounded)` and reaches a sibling wait" | check | L8 |
| `MLX-E9001` | (exists) | "threadlocal has no lowering in a plugin: its exports run on arenas of their own, with no thread-local area" (likewise in a shared object, a freestanding program, on aarch64 before L11, each with its reason; as built in L2, at the first threadlocal left once unreachable code is removed); "threadlocal declares a module-level variable: ...", "a threadlocal cannot be export or extern: ...", "the program's threadlocals take more than 65536 bytes, ..."; "@arenaSwitch has no lowering on aarch64: ..." | lowering | L2, C0 |
| `MLX-W6002` | CopiedNonCopyable | the new texts of E6002 and E6001, as a warning, for types that exist today (`@noncopy` without a class qualifier: `std.ArrayList` is one), until the tree is clean. **An error in a program in the safe-thread regime** | sema | L0 |
| `MLX-W7001` | LargeTaskCapture | "`table` (N bytes) is copied into the task's context" (over 4 KiB) | sema | L6 |
| `MLX-W7002` | — | gone with L7: E7008 for every entry (from L6 until then its text as a warning, for task and each entries) | — | — |
| `MLX-W7003` | — | retired (the report and `tools/check_raw_wrappers.sh` replace it) | — | — |
| `MLX-W7004` | LinuxThreadOnBrix | "`@spawnThread` is Linux's clone; on brixOS use std.thread.spawnRaw" | sema | L1 |
| `MLX-W7005` | AtomicWriteThroughConst | E7007's last text, as a warning, until `tools/check_copies.sh` counts none. **An error in a program in the safe-thread regime** | sema | L3 |

**Run-time checks of std** (the runtime's; each is the second line
behind a compile-time rule, for paths the compiler does not see:
`unsafe`, raw threads). They trap with a std.crash report that names
the task or thread and the site:

| Check | Behind | Always on |
|---|---|---|
| a `sibling` wait while the thread runs a task (`taskDepth > 0`) | E7018 | yes |
| a `join` or `sibling` wait while a typed lock is held (held count) | E7016 | yes |
| a typed lock taken at a level not above a held one | E7017 | yes |
| `Handle.join` called twice | — | yes |
| `std.thread.Turns.turn` with unjoined by-reference tasks of the calling thread | E7015 | only under `MLX_THREAD_CHECK=1` |

One run-time check is the **compiler's**: a by-value read of a member of
a tagged union that holds an address compares the union's tag and traps
on a mismatch (SMART-LANG 4.7). It is emitted only in a program in the
safe-thread regime (IF 9.9); as built the trap is a `ud1` with the
reason 2, so that std.crash's report says "a member of a tagged union was
read while its tag is another member's".

**Debug runs** (`MLX_THREAD_CHECK=1`; the runtime's; they mitigate
SMART-LANG's O2 and catch mistakes in the trusted base; built with the
pool, step 26): a per-task reset poisons what the task left (every byte
0xa5); the heap keeps a block freed by one thread from every other thread
until the freeing thread's next task boundary or turn, poisons it, and
ends the program when it was written meanwhile (at most 4,096 blocks and
16 MiB a thread; a block above 2 MiB is unmapped at once; under
`MLX_LEAK_CHECK=1` the debug allocator has the heap instead); a task is
spawned on a scope that its thread has open; `Turns.turn` (the table
above). They begin with the program's first scope. The reports say, with
the variable or without, that the thread ran a task or a parallel loop
and where it was spawned or begun, whose values' arena an address is in,
and with it what a register full of 0xa5 is. *Not built*: frozen objects'
pages read-only on Linux: a frozen value's handle count lies in the
value's own block (std/src/owned/block.mlx), which every clone writes.

## 8. The native calls

The kernel's side is SMART-RUNTIME's, and this table is the one statement
of the calls that both documents cite; SMART-RUNTIME 1.2 adds only the
byte layouts of the larger records (95-98, 101) and the reasons. Numbers are `NATIVE_BASE (0x4000) +
n`; 86 was the next free one at the HEAD the designs were written
against, and 86 and 87 were taken since (`system_note`,
`system_graphics`): the thread calls are 88 to 103, and this table has
those numbers (SMART-THREADS.md 3.6 #27; where the text below or
SMART-RUNTIME names a call from 86 to 101, read two more). The handle kind **thread** (12) has
the state `ended` (0x8). 86-92 are THREADS.md 4.1's; "[+]" marks what
SMART-RUNTIME adds, and a zero field or flag gives THREADS.md's
behaviour. Results are a value (zero or more) or a negated Status. **The
language part needs none of these directly**: it reaches all of them
through std, and it needs no FS base, no exit word and no "cancel word
as a wait item" from the kernel. The runtime critics' points on 88, 89,
91, 95, 99, 101 and on calls that drop pages in place are decided in the
table as it stands (IF 13). **An id names a thread of the caller's own
process** in every call that takes one. Bounds: 256 threads and 15 more a further processor (4,081 at 256),
a process at most max(256, 2 x processors + 64); the handle table stayed
at 64 descriptors a process until step K6 (built: 4,095 slots, the first
64 in the process's record; SMART-THREADS.md 4.1), and std's threads
take no handle.

| n | Call | Arguments | Result | Notes, statuses |
|---|---|---|---|---|
| 88 | `thread_create` | `start*`, `size` | a thread handle, or the id with flag 1 | the 64-byte record: entry, stack, argument, second, thread pointer (FS base, for C), id word*, exit word*, flags u32, reserved u32. [+] size 96 adds: arena base and end (**r14 and r15 at the start**; 0: the caller's), priority u16 (class << 8 \| level; all ones: the caller's), domain u16, energy u8, 11 reserved. Flags: detached 1, [+] suspended 2, [+] counted 4 (a pool's thread). `too_many` at the table's or the process's bound, and for a counted thread beyond the pool's grant (101) |
| 89 | `thread_exit` | `value`, `unmap_base`, `unmap_length` | does not return | [+] the range (0: none), which may span several mappings and the holes between them, is unmapped once the thread is off it |
| 90 | `memory_wait` | `address`, `expected`, `deadline` (absolute, monotonic), `flags` | 0 | `would_block` (the word differs), `timed_out`, `interrupted` (**an event the process can take now, brought to its event thread where it is sent, or pending when the call is made**: kill, interrupt, terminate, a stop, a claimed event's upcall, a signal of the Linux view; [+] a `thread_alert`, only with flag 16). [+] the outcome is decided once and handed out once: a wait a wake or a hand-over reached returns 0 whatever comes after, and the next call is a new wait (SMART-RUNTIME 1.3). Flags: shared 1 (`unsupported` until X1 keys such words by the object's serial number); [+] owner 2 (priority inheritance; `owner_gone`, 28, new; `not_found` when a private word names another process's thread); [+] wide 4 (a u64); [+] idle 8 (an idle park, or a lock's wait; **not** a join's park, which counts as blocked: SMART-THREADS 3.6 #10); [+] **alertable 16** (a `thread_alert` may end it; without it none does, and std's own waits never set it) |
| 91 | `memory_wake` | `address`, `count`, `flags` | the number woken | [+] highest priority first, the longest waiting among equals; [+] hand over 2: the word is set to the first woken thread's id, with bit 31 when others still wait, before any of them runs; **with no waiter it is set to 0** (the lock is free) and the result is 0 |
| 92 | `thread_self` | — | the native id | `(slot + 1) \| generation << 12`: 30 bits, never 0 |
| 93 | `thread_yield` | `id` | 0 | [+] id: that thread of the process first; 0: any; `not_found` for another process's thread |
| 94 | `thread_info` | thread handle, `into*` | the state | THREADS.md's 32-byte record |
| 95 | `memory_move` | `from`, `to`, `wake`, `move`, `expected`, `flags` | woken \| moved << 32 | flags: check 4 (`would_block` unless the word at `from` is `expected`), shared 1 |
| 96 | `thread_set` | thread handle or 0, `what`, `value` | 0 | what: priority 1, affinity 2 (the address of 32 bytes), name 3, energy 4, domain 5, counted 7, event thread 10, suspend 11, resume 12. `no_right` for the real-time class without user 0; `invalid` for an affinity that names no running processor |
| 97 | `thread_get` | thread handle or 0, `what`, `into*`, `capacity` | bytes | as 94, read; and record 13, times 14, why 15. (No Linux tid here: the kernel's Linux layer and mlxlibc each keep their own, SMART-RUNTIME 4.3, 4.4) |
| 98 | `system_topology` | `into*`, `capacity` | bytes | a 64-byte header, a 32-byte record a processor, a 32-byte record a domain, the distances |
| 99 | `thread_list` | `records*`, `capacity`, process handle or 0 | count | a 128-byte record a thread |
| 100 | `thread_trace` | `capacity` | a memory handle | a ring of 32-byte switch records, at most 1 MiB |
| 101 | `thread_alert` | `id`, `word*`, `ticket` | 0 or `not_found` (no such thread, or a thread of another process) | **when the u32 at `word` is not `ticket` now: nothing.** Else: an alertable wait of that thread whose outcome is undecided ends `interrupted`; a thread that is in none keeps the alert (one a thread), and the word is compared again at each alertable call it makes: equal, that call returns `interrupted` at once; different, the alert is dropped. Alertable are `wait`, a read, write, receive or accept that waits, a sleep, and `memory_wait` with flag 16 |
| 102 | `clock_info` | `into*`, `capacity` | bytes | source u32 (1: the time-stamp counter), shift u32, scale u64, boot counter u64, boot seconds u64, hertz u64; constant while the system runs. With `@cycles()` the monotonic clock needs no call |
| 103 | `pool_watch` | `block*` | 0 | the process's 32-byte pool block (SMART-RUNTIME 1.2, 2.5): the pool word (four u16: active, blocked, target, flags), which **std alone writes**, and three words **the kernel alone writes**: the **spare word** (a count; std reads it and parks on it), **grant** (how many counted threads the process may have: its share of the system's budget of 8 x processors, at most 2 x processors) and **kernel blocked** (its counted threads in a wait that is no idle park). When active - kernel blocked < target with WORK set, the kernel adds one to the spare word (one atomic add) and wakes a waiter of it. Address 0 ends the watch |
| 16 | `memory_map` (exists) | — | — | **no new flag.** With flag 1 (an exact address) over pages that are mapped, the pages are dropped and given anew, zeroed, when touched, as today: that is the discard. [+] **The call returns only when every processor that runs the process has dropped its translations of them** (SMART-RUNTIME 1.7): the program goes on using those addresses. The same holds for every call that drops present pages and leaves their addresses usable (the Linux layer's `mmap(MAP_FIXED)`, the break lowered). [+] Inside one anonymous mapping the region table is not cut by it. Round 2's flag 4 is retired |

## 9. Protocols

### 9.1 A thread's memory on x86_64: arena, thread block, stack, thread-local area

- **Registers.** r14 = the arena's base, r15 = its end (the allocation
  limit). Both are reserved in all Mlx code (`codegen/state.mlx:33-37`)
  and set once per thread. The emitted allocation code does not change:
  `lock xadd [r14]` and a compare against r15.
- **The arena mapping** (one region), for every thread std makes:

  ```
  r14 + 0      the fill word, alone on its cache line
  r14 + 64     the thread block, laid out by cache line (SMART-RUNTIME 3.2);
               the header is 4 KiB, and the fill word starts past it
  ...          values, up to r15 (Options.arenaSize from r14; 1 GiB + 8 by default)
  r15 + 0      the thread-local area: TLS_SIZE bytes, a copy of @tlsImage()
  ```

  **Its size** (S1): r15 - r14 is the least 2^k + 8, k from 16 to 46,
  that is at least `Options.arenaSize` (IF 5.2); the 8 is the fill
  word. So 1 GiB and 1 GiB + 8 both give 1 GiB + 8, the size 0 asks
  for, and 1 GiB + 9 gives 2 GiB + 8. The least is 64 KiB + 8 (the
  header and 60 KiB of values: the first 64 KiB of a mapping, which an
  ending thread keeps); the most is 64 TiB + 8, since 64 TiB is the
  largest power of two that the 112 TiB of placed addresses hold
  (`Process.MMAP_BASE` to `Process.MMAP_END`, below the start stack;
  K2's `Process.roomFor`). A larger ask, and a mapping the kernel or
  Linux refuses, is `SpawnError.OutOfMemory`, with the process's
  mappings as they were. A process has at most 31 arena sizes in its
  cache of pairs (SMART-RUNTIME 3.1). Pool workers take the default
  (IF 9.6).

  The main thread's arena is `_start`'s (1 GiB + 8, plus TLS_SIZE when
  the program declares a `threadlocal`); it has no header, and the main
  thread's block is a static. r15 - 8 is page-aligned in every arena
  with a thread-local area, since the area's alignments count from it
  (as built in L2: TLS_SIZE is `@tlsImage().length`, a multiple of 8 and
  at most 65536; the area's mapping is rounded up to a page; a reused
  arena gets the whole image copied again, zeros included).
- **The stack mapping** (a second region), made just before the arena
  mapping: `Options.stackSize` rounded up to a power of two, 1 MiB by
  default; std's pool workers get 8 MiB, the start stack's size, because
  a join runs the awaited task on the joiner's stack. A brixOS region has no protection of its
  own, so a guard page *inside* a mapping would be memory; the guard is
  a **hole**. The one page the kernel leaves before every mapping it
  places (`Process.mmapAt`, `process.mlx:554-575`) is not enough: a
  frame is its slots plus up to 8 KiB of moved aggregates
  (`ir/escape.mlx:53-54`) and the prologue is a bare `sub rsp`, so a
  frame can step over 4 KiB into the mapping below, another thread's
  thread-local area (the runtime critic's C11). So, together:
  - **std** makes the hole **64 KiB**: it maps the stack 64 KiB larger
    and unmaps the low 64 KiB (a part unmapped out of a mapping the
    kernel placed is never handed out while the rest is mapped, also
    after step K2d, so the hole stays; std never unmaps a pair: it
    keeps the pairs of ended threads and gives them to the next spawn,
    SMART-RUNTIME 3.1). On Linux: 64 KiB of `PROT_NONE`.
  - **the compiler** touches every page of a frame larger than 32 KiB
    on entry, top down (step C0; only in programs that contain an
    `@arenaSwitch`, so no other program's code changes). A smaller frame
    cannot pass the hole untouched: every call writes its return address
    at the caller's frame bottom.
- **Two regions a thread.** The region table grows as SMART-RUNTIME 1.8
  says; a pool that gets `too_many` stops growing.
- **`threadlocal`** is per arena: `[r15 + offset]`, one instruction. Two
  threads on one arena (raw threads that never switch) share it. Not
  available (E9001) in plugins, shared objects, freestanding programs,
  and on aarch64 before L11.

### 9.2 Thread start

- brixOS: std fills the 96-byte start record; the kernel sets rsp, rdi,
  rsi, the FS base (0 for std threads) and r14/r15 (r15 = r14 + the
  arena's size, IF 9.1), so the thread is on its own arena before its
  first instruction.
- On both systems the entry calls `@arenaSwitch(base, end)` first and
  allocates nothing before it. On brixOS that sets the values the
  registers already hold: one entry serves both systems, and a program
  with std threads contains an `@arenaSwitch`, which is the gate of the
  frame probe (IF 9.1), on brixOS too.
- Then **the new thread itself** writes its fill word and its thread
  block, copies `@tlsImage()` to `[r15, r15 + size)`, registers the
  arena (IF 9.3) and runs the body. The spawner writes nothing into the
  new arena (what the thread needs is in a start block of the shared
  heap), so every page of a thread's stack and arena is first touched
  by that thread. A raw thread with
  `Start.arenaBase != 0` runs on memory its caller gives, up to
  `Start.arenaEnd` (`Options.arenaSize` is not read): the caller's
  contract.

### 9.3 Who a thread is

`std.thread.current() -> ?*Block` (SMART-RUNTIME 3.2): the block of the
arena in r14, found in a registry of registered arena bases (the block
holds its arena's end, so the registry has every arena's range whatever
its size) and accepted
only when its stack bounds hold `@frameAddress()`; otherwise the thread
is **foreign** (a raw thread on another's arena, an export entered from
C, an upcall handler, a plugin's per-call arena) and takes std's global,
locked paths. The closure modules reach the block through the hook
`pub var threadBlock: ?fn() -> usize`. **`@threadPointer` (FS) and
mlxlibc's TCB are never Mlx identity**: FS is not set in a static brixOS
program and is the C library's in a linked one.

### 9.4 aarch64

Until L11 there is one global arena and no per-thread register, so:
`@arenaSwitch` is E9001 there; `std.thread.spawnRaw` and `Scope.thread`
fail at compile time ("std threads need an arena per thread"); std.task
runs every task inline on the calling thread; raw `@spawnThread`
children are foreign to std. L11 reserves **x28 (base) and x27 (end)**
in programs that contain an `@arenaSwitch` (std.thread's start does;
Mlx's aarch64 code keeps locals in x19-x21 only,
`backend/aarch64/encoder.mlx:849-856`), bumps `[x28]` against x27, and
puts `threadlocal`s at `[x27 + offset]`. Other programs keep the global
helper. TPIDR_EL0 stays the C library's.

### 9.5 Exports entered from C

As today (`codegen/labels.mlx:73-138`), in every program: an export of
a **linked** program reloads the main arena from `_start`'s data words;
a **shared object**'s and a **static** program's keep the caller's
r14/r15; a **plugin**'s make an arena per call.

So an export of a linked program entered on a std thread (a task called
C inside `unsafe`, and the C code called back) runs on the **main**
arena and is foreign to std (IF 9.3). This is **outside the guarantee
in the first version, and marked**: the only way there from safe code
is an `extern` call, which thread-reachable code makes inside `unsafe`
(E7012), and the block's obligation includes "the callee does not call
back into this program's exports on this thread". The export prologue
is not changed, so no program pays for it.

How it comes back (not planned in the first version): the prologue of a
linked program in the safe-thread regime looks the caller's **stack
pointer** up in std's registry of thread stacks (rsp is the one
register that is the calling thread's own on entry from C) and loads
that thread's r14/r15, else the main arena. It needs no FS, no GS and no
kernel work. The two routes proposed in round 1 are dropped: mlxlibc's
TCB slot (a C convention as Mlx identity; every std thread of a linked
program would need an FS base) and a user GS base per thread (kernel
work for a foreign-code case).

### 9.6 The arena of a task, and of a run of an each body

A worker notes its fill word before a task and puts it back after it:
one store. Helping nests marks like frames. This is sound because no
address into a task's frames or arena outlives the task (SMART-LANG
2.4). Results and contexts live in the job record, not in the arena.

**A `parallel_*` puts the fill word back after every run of its body**,
one store an item, on a worker and on the calling thread alike. The same
argument holds a run (SMART-LANG 2.4: an each body returns nothing or a
plain value, writes only through its sendable item, and its captures are
read-only); the runtime keeps a `parallel_reduce`'s partial result in a
frame of its own across the store. So the arena a `parallel_*` takes is
one run's, whatever the grain and however many workers the pool has: a
program that runs with 64 workers runs with none (a grant of 0, aarch64
before L11), as long as every thread that runs its bodies has an arena
of one size (below).

**A task's room is the arena it runs on**: a worker's, the joiner's
when a join runs it, the spawning thread's when it runs inline (IF 5.1).
So workers and task scopes take no `Options.arenaSize`: a worker's
arena is the default, 1 GiB + 8, and a size of the pool's or a scope's
would hold only on the workers, while the same task run by a join or
inline got another. Nor can a task run on an arena of its own: r14
names the thread's block (9.3) and r15 its thread-local area (9.1), so
a task on another arena would run as a foreign thread, with the
threadlocals of no thread. So a thread whose arena is not the default
and that joins tasks or calls `parallel_*` runs some of them on its own
arena, and which ones depends on timing and on the grant: a task or a
run that needs more values than the smaller of the two arenas holds
traps on one run and not on another. That is the program's to avoid:
work that needs more values in one task than a worker's arena holds
runs on a Safe Thread of a larger size and is not split into tasks, or
keeps them in the heap. std.crash's report of a full arena on a task
says it (S3): it names the arena's size and, when the task's scope
belongs to a thread whose arena is not the workers' size, both sizes.

Resident memory: the pages a task touched stay resident after the
store, so a worker's footprint is the high-water mark of the largest
task it ran. The runtime bounds it for a worker that has nothing to do:
one that stayed parked for 50 ms and whose tasks left more than a
threshold (8 MiB) touched above its mark discards those pages
(`memory_map` at their exact address on brixOS, IF 8;
`madvise(MADV_DONTNEED)` on Linux). That
is one kernel entry and, on brixOS, an IPI to each processor that still
runs the process, **which the call waits for** (IF 8; SMART-RUNTIME
1.7). It is not done between tasks: the next task uses the same pages
again, and a discard there would cost every running worker its TLB. A
worker parked for a second ends; its mappings go to std's cache with
their pages given back (SMART-RUNTIME 2.5, 3.1).

### 9.7 Cancellation

Cooperative. The scope's cancel word is set by a task's error (fail
fast), the body's error, the deadline or `Scope.cancel`, and cancelling
a scope cancels the scopes opened inside its tasks. Check points: IF
5.1; std's wrapper of a `kernel` wait tests the cancel word before the
call, on brixOS and on Linux. A `sibling` wait of a thread parks on the thread's own park word
through std's parking lot, and a cancel unparks it; a `kernel` wait under
a scope is ended by `thread_alert` with the **ticket of that one wait**,
which the wrapper stores in the thread block before the call and clears
after it; only threads that are in such a wait are alerted
(SMART-RUNTIME 2.6). A cancel is delivered to a task once, and the waits
of its cleanup are plain waits (IF 5.1). On Linux the alert is a signal,
which can be lost just before the call: the thread that set the cancel
sends it again until the waiter has left its call. A deadline needs no
timer thread: check points and
the wrapper compare the clock. The language needs nothing for it beyond
the `blocking` kinds.

### 9.8 Observatory

Names: IF 2.3. A section `.mlx_tasks` (per literal: place, kind,
captures and their modes, result type, extent) written by the compiler
(L9; as built: docs/reference/formats.md); the runtime's shared object and
`mlx-codemap tasks` (O1; as built: spec/04-stdlib/task.xml, Watching, and
RT 6.4); the
static `mlx-codemap threads PROGRAM` (L7, built; its data is `mlx4
--report=thread-reach`): per thread entry, the globals
it reaches by class, the `unsafe` blocks it reaches, **the `extern`
functions it reaches (inside `unsafe` or not)**, the unsealed std types
it uses whose integer fields become addresses, and **the functions it
reaches that index, slice or offset a `[*]T` outside `unsafe`**
(SMART-LANG's O2 (b), (d) and O7).

### 9.9 Gating: what single-threaded programs do not get

| Thing | Only when | Otherwise |
|---|---|---|
| the thread-local area in `_start` | the program declares a `threadlocal` | `_start` byte-identical |
| `ir/thread_check.mlx` | the program uses a class-qualified type or a block literal; its thread-entry parts only in the safe-thread regime | not run |
| aarch64 x27/x28 (L11) | the program contains an `@arenaSwitch` | the global helper |
| L0's rules; E7004 for `@alignCast`, `@bitCast`, union members, T2 and T3 | always: they refuse what the spec forbids or what forges addresses, and add no code; what they refuse in old source is wrapped in `unsafe`, which compiles to the same bytes | — |
| the tag check of tagged unions that hold an address | the safe-thread regime | lowering emits a marker; `optimize` makes it a no-op before any other pass once the program is known to be outside the regime |
| W6002 and W7005 as errors | the safe-thread regime | warnings |
| the export prologue | never changed in the first version | — |

`tools/check_threads_identity.sh` compiles a fixed list (the
toolchain, every numbered runtime program of `tests/`, the desktop, the
compositor, Nebula, Observatory, the libraries in Mlx that C and C++
load, those the WebKit port links among them, and brixOS's kernel and
programs; SMART-THREADS.md 4.0) with the previous and the new compiler
and compares the binaries, at every L step. The WebKit port's C++ is
not in it: mlx-cc and mlx-ld, which are, build it. std's own source
changes (S steps) are measured by the runtime's
`tools/check_single_thread_speed.sh`.

## 10. The plan: one order for both sides

Step names: **K** kernel, **S** std and runtime, **C0** and **L**
compiler, **O** Observatory, **N** Nebula, **X0** raw threads for C and
C++ (mlxlibc), **X1** Linux compatibility.
(SMART-RUNTIME's round-1 names "C1", "C2" and, for the Linux step, "L1"
are retired; its round 2 uses the names below.) The owner's order is
kept, and **the early steps do not wait for the late ones**: phase A
needs no ownership rule at all.

| Phase (the owner's order) | Step | Side | Needs | Provides |
|---|---|---|---|---|
| **A. Native kernel threads, raw threads on them, an arena per thread** | K0 | kernel | — | done at HEAD: every processor the firmware lists runs the kernel |
| | C0 | compiler | — | `@arena`, `@arenaSwitch`, `@pause`, `@cycles` (IF 3); the probe of frames above 32 KiB in programs with an `@arenaSwitch` (IF 9.1). No rule, no check |
| | K1 | kernel | K0 | the thread record, one thread per process; the 16-byte briefs the scheduler's passes read instead of the records, so that no pass visits more than today (SMART-RUNTIME 1.1) |
| | K2 | kernel | K1 | one space on several processors: flushes without a timeout, the kernel's own accesses included; **the kernel fetches what it acts on once**; calls that drop pages in place hold their caller (SMART-RUNTIME 1.7); the fault fix; calls 86-92; native ids; **an event brought to its thread in a word wait** (1.3); regions and memory objects in single frames; the bound on placed addresses; decided-once waits. The handle table does not change (K6) |
| | K2b | kernel | K0 | `clock_info` (100) |
| | K2c | kernel | K1 | scheduler passes that no longer go over every thread: ready and to-tell counts, the polled waits on a list that is walked only after something pollable changed, a deadline heap (SMART-RUNTIME 1.6). Nothing waits for it but measurements of pools at many processors |
| | K2d | kernel | K2 | placed addresses handed out again, in a process that has had a second thread (SMART-RUNTIME 1.8). Nothing waits for it but pools measured wide; a single-threaded process is placed as today |
| | S1 | std | K2, C0 | the wait seam; **the closure's own lock and once code on it** (no new builtin in a closure module); untyped `std.sync` outside the closure (the word layer, `Lock`, `Once.callFn`, the parking lot); **`std.thread.spawnRaw` on call 86, each thread on its own arena** (IF 9.1, 9.2: the 64 KiB hole, the kept pairs of ended threads, the thread's own first touch), `RawThread`; the thread block, the registry, identity (IF 9.3); the closure's hook; the closure's 86 globals: 69 made safe and wrapped in `unsafe`, 17 left to their thread (SMART-RUNTIME 5.2); the tiny pages and the heap's large mappings kept in a process with threads (3.4, 3.5); the user clock |
| | X0 | mlxlibc | K2 (K3 for its PI mutexes and its requeue) | **raw threads for C and C++**: mlxlibc's pthreads on call 86 and the word calls (SMART-RUNTIME 4.4). Not the kernel's Linux layer |
| | L2 | compiler | C0 | `threadlocal` at `[r15 + offset]`, `@tlsImage` (S1's thread start copies the image once L2 is in; either may land first) |
| **B. Safe arena and ownership** | L0 | compiler | — | ownership conformance: the copy rule everywhere, the drop rule (an explicit `deinit` is a move; fresh values are bound), move states merged at branches and loops; sema's own `unsafe` bit (may land before everything else) |
| | L1 | compiler | C0 | the raw boundary: `unsafe fn` and its type, raw builtins in `unsafe`, `@alignCast`, `@bitCast` and union members of address-bearing types in `unsafe`, tables T2 and T3, the raw-wrapper report, `unsafe` marks in the LIR, the `blocking(K)` modifier parsed; `spawnRaw` becomes an `unsafe fn`; W7004 |
| | L3 | compiler | L0, L1 | the classes, `@local`, `@sealed` (fields and non-`pub` methods, homes), R6's rule for `@owned` through `const`, atomics on classes, module-level initializers through `init` |
| | L4 | compiler | L3 | borrows (R4); `std.owned.Box`, `List` |
| | K3 | kernel | K2 | `memory_move` (95; `memory_requeue` as built), priority wake and hand-over, `owner`, `thread_alert` (101). Built: SMART-THREADS.md, step 18, whose "As built" says where the code differs from the rows of IF 8 |
| | S2 | std | S1, K3, L4 | typed `std.sync` (IF 5.3), `Region`, `std.mem.shared`, the `blocking(K)` marks, std's self-synchronized globals declared `@shared`, the run-time checks of IF 7 |
| **C. Structured concurrency** | L5 | compiler | L4 | sequential blocks (`@Block`), the trailing-block syntax, omitted type parameters |
| | L6 | compiler | L5, S1; W6002 and W7005 at zero in std's thread-reachable code | task, each, thread and scope blocks; table T1; the capture table; E7015; the regime gate (W6002 and W7005 as errors, the tag check); `std/src/task.mlx` with the API of IF 5.1 and a **serial** implementation of tasks, **each run at its spawn** (IF 5.1; `Scope.thread` on S1's raw layer); R5 as W7002 for task entries and **as E7008 for thread entries**, which are concurrent from this step |
| | L7 | compiler | L6 | R5 strict for task entries too (E7008), E7012, `mlx-codemap threads` |
| | L8 | compiler | L6, S2 | the deadlock rules (E7016, E7017, E7018) |
| | S3 | std | S2, L6, **L7**, L8, K3 | the pool behind the same API: workers and their park protocol, deques, join that helps, cancellation delivered once, `parallel_*` with the reset a run, Safe Threads on the parking lot and alerts, `std.thread.Turns`, the heap's cache a thread behind `std.mem.shared`; h264, h265 and the splash crews ported |
| **D. Smart scheduler** | K4 | kernel | K3 | priority classes, ready queues, affinity, placement by topology, calls 94-97, and 101 with the pools' budget |
| | S4 | std | S3, K4, K2b | priorities, energy, domain-aware stealing, the grant and the kernel's counting of blocked workers, the adaptive grain, `task.pipeline`, `MLX_TASK_CHECK` |
| **E. Linux compatibility** | X1 | kernel | K3, K4 | the kernel's Linux layer as an adapter (clone, futex, its tids, per-thread signals), `shared` word keys |
| **Then** | O1 + L9 | Observatory, compiler | S3 | the Thread Inspector; `.mlx_tasks` |
| | N1 + L10 | Nebula | S3 | `claimTiles` and `parallel_for` in filters, render, transform |
| | L11 | compiler | S3 | aarch64: an arena per thread (IF 9.4) |
| | O2, K5, K6, S5 | | later | the switch ring; K5: wake lists on the objects first (a kernel wait made ready where its object changes), then the word calls off the big lock, frames by domain, PCID, one IPI for a wide flush; K6: the descriptor table in frames (with the user-space handle decoders; **built**, SMART-THREADS.md 4.1); contained traps (the owner's decision) |
| | L12 | compiler | measurements | the first relaxations (SMART-LANG V1-V14; V12, read-only captures of an owner's contents, first: **built**, SMART-THREADS.md, step 28) |

After **K2 + C0 + S1** brixOS has native kernel threads, raw threads on
them and an arena per thread, with none of L0, L1, L3 and later (and
without K2b, K2c, K2d and K3). **X0** gives C and C++ their threads on
the same calls right after K2. After
**L2** they have thread-local variables. The ownership rules (L0-L4) can
still be in work then. Nothing safe runs concurrently before the rule
that forbids its races: Safe Threads exist from L6 under strict R5, and
the pool waits for L7.

## 11. The fourteen contradictions of round 1 (R1.14), decided

"Changes": which document had to change. Both have their changes now
(SMART-LANG.md since its round 2, SMART-RUNTIME.md since its round 2).

| # | Point | Decision | Why | Changes |
|---|---|---|---|---|
| 1 | the code for a sibling wait in a task | **E7018** `SiblingWaitInTask`; E7013 is `SealedType` | one code, one meaning (IF 7) | RUNTIME |
| 2 | `turns.turn` with live tasks | at compile time: **E7015**, in two forms (IF 4, T4): a call that reaches an arena-releasing function inside the sequential code of a scope literal that has by-reference task captures; and any function of `std.turns` reached from a thread entry. Threads and tasks use `std.thread.Turns` (on `@arena()`), not `std.turns`. The runtime's trap stays only as a debug check in `std.thread.Turns` | a compile-time rule is the guarantee; `std.turns` caches one arena for the process and is in the closure; std library code that turns inside (`std/src/crypt/yescrypt.mlx`, `shacrypt.mlx`) moves to `std.thread.Turns` | both: LANG drops "a turn anywhere lexically inside a scope" (it refused a main loop with Safe Threads) and keeps E7015 narrower; RUNTIME drops the always-on trap in `turns.turn`, the hook in `turns.locate` as a safety mechanism, and `releasedTurns` in the thread block |
| 3 | `fillWord`, `beginAt` and the like | they are **treated as `unsafe fn` through table T2**: E7004 outside `unsafe`, in every program. Their source is not changed | the closure cannot carry `unsafe fn` (`mlx0` parses it); the effect the runtime wanted, without new syntax there | both: LANG drops E7014; RUNTIME says "by table T2", not "become `unsafe fn`" |
| 4 | services | a long-lived thread is a **Safe Thread started on a scope**: `Scope.thread(T, options, body)`. No root scope, no `task.service`, `_start` unchanged | native first and byte identity (no start-code change); guaranteed cleanup comes from the scope | both: LANG drops `task.service` and the root scope; RUNTIME renames `s.service(name, options, body)` to `Scope.thread` (the name goes in `Options.name`) |
| 5 | `Thread(T)` | `@local`, a borrow of its scope, **no `deinit`**; the scope's end cancels it and joins it with a deadline; `Thread.join` is a `sibling` wait. No free-standing safe spawn in the first version | a handle that is an owner leaks when it sits in a field (no `deinit` runs for fields, IF 0); a scope-bound handle cannot leak and cannot be joined in a cycle | both: LANG drops "`deinit` joins" and the free `std.thread.spawn`; RUNTIME drops "transferable, may be moved", "`deinit` cancels, then joins" and the free `std.thread.spawn` |
| 6 | `Scope.spawn`'s receiver | `*const Scope`; the scope's state is `@shared` places | two handles of one scope must coexist under the borrow rules | RUNTIME |
| 7 | a thread's mappings | **two** regions: the stack, then the arena with its header and the thread-local area above r15; a 64 KiB hole below the stack is the guard (IF 9.1) | a brixOS region has no protection of its own | LANG (done) |
| 8 | CP14 (a view used after the container changed) | refused (E6008) for `std.owned.List` and every sealed owner; **not** refused for today's containers: scoped out (SMART-LANG O2) | applying it to `std.ArrayList` changes which existing programs compile | RUNTIME (its section 10 says "refused") |
| 9 | CP5 (copying an aggregate with a `@shared` field) | **E7007**, whose message names the place | the more specific message | RUNTIME |
| 10 | `@cycles()` | accepted: a builtin of step C0 (IF 3) | the user clock and the grain need it; mlx4 emits no RDTSC today | LANG (done) |
| 11 | aarch64 before L11 | no std threads: `@arenaSwitch`, `spawnRaw` and `Scope.thread` are compile errors, std.task runs tasks inline (IF 9.4) | the shared-arena mode is broken, not slow | LANG (done) |
| 12 | exports entered from C on a std thread | out of the guarantee in the first version, marked (IF 9.5); the route back is a stack-range lookup in the prologue; no TCB slot, no GS base | native first: no C convention as Mlx identity, no kernel work for foreign code | both: LANG drops the TCB slot; RUNTIME replaces RL13's GS proposal |
| 13 | locks as check points | a `bounded` wait is **not** a check point; `lock()` cannot fail | a lock wait ends on its own; a failing `lock` would change every caller | LANG (done) |
| 14 | `task.pipeline` | a builder inside a scope-kind literal: `task.pipeline(T, options, \|p\| { p.stage(mode, \|item\| { ... }); ...; try p.run(\|\| { return next() }) })` (IF 5.1). No block is stored by user code or put in a tuple; std copies each stage's context | blocks are second-class; this gives tasks a pipeline, so stages are not one thread each | RUNTIME |

## 12. Open between the sides

**Closed in the runtime's round 2.** The thirty-five points this section
held for SMART-RUNTIME.md's reviser are in that document now: the changes
of the fourteen decisions (IF 11); the retired labels and step names; the
`blocking(K)` marks; `parallel_*`, results, payloads and options in the
shapes of IF 5; today's syntax; module-level shared values; Nebula's
`claimTiles`; tables T2 and T3; no `threadsafe`; the run-time checks of
IF 7; aarch64 and the gate; and the runtime critic's points that touch
this file (the join rule, the scope tree, the 64 KiB hole and the kept
pairs, the scope-bound `Thread(T)`, the inline mode's reset). The
runtime's round-1 requirements on the language were answered here and
are no longer kept there: RL1-RL3: C0 (IF 3). RL4: `blocking(sibling)`
and E7018 (IF 6). RL5: E7016. RL6: E7017, across functions too. RL7:
`unsafe` marks in the LIR at block granularity from L1. RL8, RL9: IF 2,
IF 5. RL10: T2. RL11: IF 9.9. RL12: IF 9.1. RL13: withdrawn (IF 9.5).

**The three questions, answered by the runtime.** (a) 8 MiB is the
threshold of IF 9.6, but the discard is made by a worker that stayed
parked for 50 ms, not after a task, and the call waits. (b) `spawn` runs
the task inline when no job record can be had, so it has no error. (c)
Helping with *other* work: at most 32 levels deep and only while a
quarter of the stack is left; the task a join waits for is run at any
depth.

**Taken by the language side in its round 3.** The nine points this
section held for SMART-LANG.md's reviser are in that document now: the
24-byte context header (its 5.6); the discard after 50 ms parked, which
waits (7.2, 11); stacks of 1 MiB and 8 MiB and `--report=frames` for any
function (7.2, 8, 11); `@arenaSwitch` as the probe's gate, never removed
(7.2); read-only frozen pages on Linux only (3.7); a `Thread(T)` in a
field as a stored borrow (E6007; no message of its own); `Turns` with
S3 (5.11); word waits without alerts (9); upcall handlers, open on both
sides (O3).

**Taken by the runtime side in its round 3.** The eleven points this
section held for SMART-RUNTIME.md's reviser are in that document now:
`@shared` declarations for std's self-synchronized state outside the
closure (its 5.1, 5.3); a declared kind on every std function that waits
(2.2); T3 as E7004; three homes and `pub unsafe fn` between them, with
`Thread(T).adopt` in `std/src/thread.mlx` (2.3); examples that bind
their guards and move by `deinit`; module-level channels in a `Lazy`
(3.3); the reset a run of an each body (2.3, and IF 9.6); S3 after L7
(7.1); the tag check against std's Wayland code (5.3); the two new lists
of `mlx-codemap threads` (6.3); frames above 32 KiB against the worker's
stack (2.3, 7.3).

**For SMART-LANG.md's next reviser** (what the runtime side's round 3
changed under that document, which it did not edit; each is decided in
this file or in SMART-RUNTIME.md as cited):

1. **L6's serial std.task runs a task at its spawn** (IF 5.1, IF 10).
   SMART-LANG 8 (L6) says "a task runs at its join, or at the scope's
   end": with that order a scope body that waits for its task in a
   `sibling` wait (a channel `receive` on the main thread, which a
   thread may make) hangs, and the fixture both sides share for it
   (`task_one_processor`) fails on the serial implementation. At the
   spawn is always right: a task cannot wait for the body (E7018).
2. **Step names**: `X0` is mlxlibc's pthreads on the native calls (after
   K2), `X1` the kernel's Linux layer; `K2d` hands placed addresses out
   again. SMART-LANG 6.1 and 9 say "X1" for mlxlibc's `thread_create`.
3. **The closure's 86 written globals are not all wrapped**: 69 are made
   safe and their accesses put inside `unsafe`; 17 are left unwrapped on
   purpose (std.turns' 3, the frame timeline's 9 in `diagnostics.mlx`,
   `upcalls.mlx`'s 5), so that R5 refuses a thread entry that reaches
   them (SMART-RUNTIME 5.2). The rule of SMART-LANG 4.8 (an access of a
   closure module's global inside `unsafe`) is unchanged; its text and
   2.5 say "the closure's 86". A fixture each: a `@Thread` body that
   reaches a frame-timeline function, and one that registers an upcall
   handler, are E7008.
4. **How `thread_check` levels an untyped `Lock`.** `Scope.spawn`, a
   scope's open and close, `Handle.join` and `Channel.trySend` take inner
   words of std.task and std.sync (untyped `Lock`, `blocking(bounded)`,
   no level; the pool's is held over one `thread_create`, the scope
   tree's nest top-down, SMART-RUNTIME 2.3, 2.6). IF 6 gives levels to
   typed locks and exempts the closure's. Decide: either such inner
   words are exempt like the closure's (they are held across no call
   out), or they count as `bounded` below every level, which makes a
   `spawn` under a `Mutex(T, LEAF)` guard E7017. Both can be built.
5. **A cancel is delivered once** (IF 5.1, IF 9.7): SMART-LANG 5.9's
   "cleanup is the normal error path" now includes cleanup that waits in
   the kernel; `checkpoint()` keeps answering `Cancelled`.
6. **An unjoined Safe Thread's error** has the task rule, and an error
   returned after the scope's end asked the thread to stop is dropped
   (IF 5.1). SMART-LANG 5.8 and 5.11 state the task rule only.
7. **`SharedAllocator.allocator()`** (IF 5.3): a plain, LOCAL `Allocator`
   over the shared heap, made by a class cast inside std's `unsafe`. It
   is what lets a `std.ArrayList` in a task body use the heap's cache a
   thread. Check it against the class rules; the result must not be
   capturable or sendable (it is LOCAL by its `*anyopaque`).
8. **The discard has no flag** (IF 8, IF 9.6): SMART-LANG 7.2 and 11 name
   "the discard of IF 9.6", which stands; nothing to change but any
   mention of a flag.
9. **Costs for SMART-LANG 11**: per item of a `parallel_*` one store (the
   reset a run); a spawn may be a `thread_create` (no worker parked, the
   pool below its target) or run inline; per heap allocation through
   `std.mem.shared` no lock, through `std.heap`'s plain allocator one
   lock for all threads (SMART-RUNTIME 8.2).
10. **`std.thread.id()` is a load**; `thread_get`'s "compatibility id" is
    gone (IF 8).
11. **SMART-LANG 1.1's fact "every page-allocator block above the tiny
    limit is a mapping of its own"** stays true of the page allocator;
    the heap keeps its large blocks' mappings in a process with threads
    and hands them out again as their last user left them (SMART-RUNTIME
    3.5), which is O2 (a)'s reuse and nothing new.

Still open on both sides: typed registration of upcall handlers
(SMART-LANG O3; until then `upcalls.mlx`'s globals are left unwrapped, so
a thread entry cannot register one); contained traps (O1; SMART-RUNTIME
8.3), now also for a failed tag check.

## 13. Changes to this file

- **Round 2 (the language side's reviser): created.** It collects what
  SMART-LANG.md round 1 (its sections 3.8, 5.2, 5.7-5.9, 6.4, 7.4, 7.5,
  7.6, 10) and SMART-RUNTIME.md round 1 (its 1.2, 2.2, 3.1, 3.2, 4.1,
  7.1, 9) each stated on their own, and decides the fourteen points on
  which they disagreed (IF 11). Decisions made here that neither
  document had: table T1 with declared extents (it replaces the
  inferred join extent, which user functions could launder); tables T2
  and T3 (they replace E7014 and W7003); `blocking(K)` with five kinds;
  Safe Threads bound to a scope; `Handle(T).join() -> !T` with `wait()`
  in place of `Outcome`; the pipeline as a builder; the gate "safe-thread
  regime"; the stack-range route for exports; the discard that bounds a
  worker's resident memory; one step order with unique names. From the
  runtime critic's section (read after it appeared): the join rule, the
  scope tree for cancellation, and the 64 KiB stack hole with the
  compiler's frame probe. Each was
  chosen to shrink what safe code may express in the first version
  rather than add an analysis, and SMART-LANG.md says for each what the
  owner loses and how it comes back.

### Changed by the runtime side, round 2

By the runtime's reviser, where a decision of this file could not be
built on the kernel's or std's side, or where the kernel's mechanism
decides a shared fact. Each with its reason, for the language side's
next reviser:

1. **IF 2.3**: the context header is 24 bytes, with `resultDrop`; "the
   start record" is std's start block. *Why:* the header carried no
   way to `__result_drop`, and the kernel's start record of call 86
   holds registers, not a context.
2. **IF 5.1**: `Config` written out; the limits on helping stated in
   the join rule. *Why:* the three questions of IF 12.
3. **IF 5.2**: a thread's end is its exit word; std's threads take no
   handle. *Why:* a process has 64 descriptors, and user space decodes
   handles (`std/bootstrap/os/host.brixos.mlx:208`,
   `compiler/libc/sys_calls.brixos.mlx:106`), so growing that table is
   a step of its own (K6) that the early steps must not wait for.
4. **IF 7**: read-only frozen pages in debug runs on Linux only.
   *Why:* a brixOS mapping is `{start, end}` with no protection.
5. **IF 8, the discard**: it returns only when every processor that
   runs the process has answered. *Why:* the program reuses the
   addresses; with a stale writable translation a write to a page
   that was handed out again is lost (the runtime critic's C1).
6. **IF 8, call 88**: flag `alertable 16`, and a word wait takes no
   alert without it; `shared` answers `unsupported` until X1. *Why:*
   an alert meant for a kernel wait must not be spent on a lock's or
   the heap's wait before it (C6); a region does not know its object
   and an object's slot is used again, so shared keys need the
   object's serial number, which their first user (X1) brings (C8).
7. **IF 8, call 89**: a hand-over that finds no waiter writes 0.
   *Why:* the last waiter may have timed out (C12).
8. **IF 8, call 95**: what 16, the compatibility id. *Why:* one
   `gettid` rule for the kernel's Linux layer and mlxlibc (the main
   thread's is the pid; C12).
9. **IF 8, call 99**: the third argument is the ticket of one wait;
   an alert whose word does not match when it is sent is dropped, not
   kept. *Why:* a scope's id could not tell a nested scope's task
   from its parent's, and a late alert could replace one that matched
   (C6).
10. **IF 8, call 101** takes the pool block, with a grant and a count
    the kernel writes; call 86 answers `too_many` beyond the grant;
    the table's bounds. *Why:* nine wide pools filled the thread table
    at 256 processors, and the kernel can wake a spare but not start
    one (C10, C12).
11. **IF 9.1**: stack sizes (a power of two; 8 MiB for pool workers);
    std never unmaps a pair. *Why:* the join rule runs the awaited
    task on the joiner's stack; unmapped addresses are not placed
    again (C5).
12. **IF 9.2**: the entry calls `@arenaSwitch` on brixOS too, and the
    new thread writes its own header. *Why:* otherwise a brixOS
    program with std threads contains no `@arenaSwitch` and gets no
    frame probe; and a thread's pages should be first touched by it
    (memory near the worker).
13. **IF 9.6**: the discard is made after 50 ms parked, and waits.
    *Why:* point 5; and between tasks it would cost every running
    worker its TLB for pages the next task uses again.
14. **IF 9.7**: tickets; only threads in a kernel wait are alerted; no
    timer thread for deadlines.
15. **IF 10**: K1 and K2 say what they hold now; **K2c** (passes that do not go over every thread)
    and **K6** (descriptor table, address reuse) are new; S1, K4, S4
    and X1 name the new parts. *Why:* single-threaded programs must
    not pay for the thread table at K1 (C9); K2 must not rest on a
    handle format user space decodes (C8).
16. **IF 11**, row 7: the guard is the 64 KiB hole (the row still
    named the kernel's one page). **IF 12** rewritten: its points for
    the runtime are closed; it now holds what the language side should
    take over.

### Changed by the language side, round 3

By SMART-LANG.md's reviser, answering the round-2 critic of that
document (its C2.1 to C2.8). Each with its reason, for the runtime
side's next reviser; what that document should change is in IF 12.

1. **IF 0**: the row "only fields need `@sealed`" is corrected, and
   three rows of probes are added. *Why:* a non-`pub` method of another
   module's type is callable today; round 2 had tested a module-level
   function only.
2. **IF 2.1**: `@sealed` covers non-`pub` methods and associated
   functions, and a sealed type has a home (its module and the
   directory of the same name). No class-qualified, sealed or
   non-copyable union member; class-qualified many-pointers in sealed
   types only; `@owned` read through `const` is `const`. *Why:* an
   internal helper (`unlockRaw`) was callable by user code; std's
   runtime is split over files that must share internals without
   making them `pub`; a union was a class cast and an owner copy; R6
   had no mechanism.
3. **IF 2.2**: T1's restriction is per generic instance; a bare block is
   an argument; a builtin call takes no trailing block. *Why:* `fn
   relay(comptime B: type, body: B)` laundered a task kind; IF 5.1's
   own `s.thread(T, options, { ... })` was not in the grammar.
4. **IF 3**: `@alignCast` and address-bearing `@bitCast` need `unsafe`;
   `@arenaSwitch` is never removed as redundant. *Why:* both casts made
   addresses and dropped `const` outside `unsafe` (probes); the
   builtin's presence is the frame probe's gate on brixOS.
5. **IF 4, T3**: "opened only inside `unsafe`" (E7004) for literals and
   field stores, `undefined` allowed, instead of "treated as sealed"
   (E7013). *Why:* 59 `Turns = undefined` declarations would have been
   rewritten, breaking the byte identity claimed for the same step;
   wrapping keeps every program's bytes.
6. **IF 5**: fresh values with a `deinit` are bound; consuming methods
   are `@move(x).f()`; `Lazy.tryGet`; module-level `Channel` and
   `Shared` in a `Lazy`. *Why:* a discarded guard held its lock for
   ever; `x.f()` with `self: Self` copied `x`; `init` of those two
   types allocates and fails, which no module-level initializer can.
7. **IF 6**: calls inside `unsafe` count for an undeclared function's
   kind. *Why:* std's about 2,200 existing `unsafe` blocks, written for
   casts, would have hidden waits.
8. **IF 7**: new texts for E6001, E6002, E6007, E7004, E7008, E7009,
   E7011, E7013; W6002 and W7005 are errors in the safe-thread regime
   (they no longer have to be at zero in the whole tree before L6); the
   compiler's tag check. No new code.
9. **IF 9.8, 9.9**: two more lists in `mlx-codemap threads`; the gate's
   table has the tag check and the two warnings.
10. **IF 10**: L0 and L1 say what they hold now; L6 needs W6002 at zero
    in std's thread-reachable code only, and makes R5 an error for
    thread entries; S3 needs L7; L12 names V12 first. *Why:* the
    runtime critic's F9 (a): safe code must not run concurrently under
    a rule that only warns; and `std.ArrayList` is a non-copyable type
    with 322 uses, so "the whole tree at zero" would have held L6 back
    for programs that do not use tasks.
11. **IF 12**: the nine points for the language side are taken; eleven
    points for the runtime side are listed.

### Changed by the runtime side, round 3

By SMART-RUNTIME.md's reviser, answering the round-2 critic of that
document (its F1 to F11). Only the native calls, the kernel's
mechanisms, std's implementation and the plan's order were touched; the
language's decisions of round 3 were followed. Each with its reason, for
the language side's next reviser; what that document should change is
in IF 12.

1. **IF 8, call 16: the discard flag (4) is retired; one rule stands in
   its place.** A call that drops present pages and leaves their
   addresses usable returns only when every processor that runs the
   process has answered: flag 1 over mapped pages (what mlxlibc's
   `mmap(MAP_FIXED)` and `madvise` and the kernel's Linux layer send),
   and the break lowered. *Why:* the flag covered one such call; the
   other two lost a write the same way (the critic's F2,
   `crit2/fixedmap.mlx`). IF 9.6 names the discard by what it is.
2. **IF 8, call 88: `interrupted` is "an event the process can take,
   brought to its event thread where it is sent"**, and an outcome is
   handed out once. *Why:* nothing made a thread in a word wait ready
   for an event, so kill, Ctrl-C and every signal waited for a join or a
   lock to end by itself (F1); and an upcall handler's first wait could
   get the interrupted call's result.
3. **IF 8, calls 88, 91, 99: an id names a thread of the caller's
   process**; another's is `not_found`. *Why:* ids are unique in the
   whole system, and nothing said a program could not alert, yield to or
   boost another program's thread (F11).
4. **IF 8, call 95: no compatibility id.** *Why:* it put Linux's tid
   into the native table; the kernel's Linux layer keeps its tids in its
   own records and mlxlibc derives its own from the native id (F11).
5. **IF 8, call 101: the kernel alone writes the spare word**, with one
   atomic add; std writes the pool word alone. *Why:* the row had both
   sides writing one word (F11).
6. **IF 5.1: a task that cannot be queued runs inline at the spawn**,
   with the cases listed; L6's serial implementation the same (IF 10).
   *Why:* "at its spawn or its join" hangs a scope body that waits for
   the task in a `sibling` wait, and with a pool that has no worker to
   give that is every such program (F4).
7. **IF 5.1, IF 6, IF 9.7: a cancel is delivered to a task once**; the
   waits of a told task are plain waits. *Why:* the wrapper refused
   every kernel wait under a cancelled scope, so cleanup could not
   flush, write or send (F6). On Linux the thread that set the cancel
   confirms its signals: the thread round 2 named for it may be parked.
8. **IF 5.1: an unjoined Safe Thread's error** follows the task rule; an
   error returned after the scope's end stopped the thread is dropped.
   *Why:* unspecified before (F11); and without the second half every
   scope with a long-lived thread would return `Cancelled`.
9. **IF 5.2: `std.thread.id()` reads the thread block.** *Why:* a kernel
   entry a call where a load serves (sql's recursive mutex asks at every
   `enter`, F11).
10. **IF 5.3: `SharedAllocator.allocator()`**, and the note that the
    cache a thread is behind `std.mem.shared` only. *Why:* a cache on
    `std.heap`'s plain path costs every program a load and a branch an
    allocation, which the budget for single-threaded programs forbids;
    behind the shared allocator it costs them nothing, and today's
    containers reach it through this one function (F5).
11. **IF 9.1: the hole stays also when addresses are handed out again**
    (only a whole placed mapping is, K2d).
12. **IF 9.6: the fill word goes back after every run of an each body.**
    *Why:* once a chunk, a `parallel_for` took an arena that depended on
    the number of workers and trapped with none (F7); the language's 2.4
    already gives the argument a run.
13. **IF 10**: K2 says what it holds now (fetch once; drops in place;
    events against word waits); K2c polls only after a change; **K2d**
    (address reuse) is a step of its own before pools are measured wide,
    and K6 keeps the descriptor table only; S1 names the closure's own
    lock code and the 69/17 split; S2 brings `std.mem.shared`; S3 the
    park protocol and the cache; **X0** (mlxlibc's pthreads) is split
    from X1 and needs K2 only; K5 starts with wake lists on the objects.
    *Why:* S1 as written put a C0 builtin into closure modules (F8); C
    and C++ threads, the third native model, waited behind the Linux
    layer (F9); the costs of polled waits and of address use had no
    step (F5, F10).
14. **IF 1, IF 12**: the step names; IF 12 closes the eleven points for
    the runtime side and lists eleven for the language side.

### Step 26, the pool (built 2026-12-29)

1. **IF 5.1a** is new: the pool's raw interface as built, for the seam
   under 5.1's typed API.
2. **IF 7's debug runs** say what is built and its bounds.

### Proposed by G2's review (its follow-up; built with steps 17 and 21)

1. **IF 4, T1**: the rows of `parallel_chunks` and `parallel_map` with
   F6's six points (sizes 0, the last piece, overlap in bytes, MLX-E7006
   for elements that are not plain, the trusted parameters, pieces
   computed without overflow); `parallel_reduce`'s `combine` a thread
   entry (F5); `pipeline` "called exactly once" (G7). *Why:* the two
   primitives of SMART-THREADS 3.6 #17 had no rows, and `pipeline`'s did
   not carry the contract row 3 of the capture table relies on
   (G2-REVIEW.md, F5, F6, G7).
2. **IF 5.1**: the two signatures and a semantics bullet for them.
