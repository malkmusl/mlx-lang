# MLX Smart Threads: the design and the plan

One document for the owner to approve and for the engineers to build
from. It states the model, the rules, the interfaces and the order of
the work, and decides what the three designs left open between them. It
does not repeat their depth; it cites them:

- **LANG n**: `SMART-LANG.md`, section n (language and compiler);
- **RT n**: `SMART-RUNTIME.md`, section n (kernel, std, scheduler,
  Observatory);
- **IF n**: `SMART-INTERFACE.md`, section n (everything the two sides
  share: API, block kinds, diagnostics, builtins, native calls, memory
  protocol);
- **THREADS n**: `THREADS.md` (the earlier factual analysis; its facts
  are used, its Linux-shaped model is not the base).

All four are in this folder. **How to read it.** The owner: section 1
(three pages), the step table of 4.1, sections 5 and 6: about half an
hour. An hour takes in the rules (2), the ground rules (4.0) and phase
A (4.2) as well. Section 3 is reference (the calls, the API, what was
decided between the designs); 4.3 to 4.5 are read step by step by who
builds them; 4.6 and 4.7 say where each critic's finding went.

Written against the repository at HEAD 2da0a1d4e: the processor
autodetect (`projects/brix/kernel/processors.mlx`, `MAX_CPUS = 256`, a
256-bit processor set, the process table sized by the processors, a
time slice ended without the kernel lock while nothing waits) with its
review's fixes. The three designs cite 732c16140, one commit earlier;
the fixes moved lines in `scheduler.mlx`, `smp.mlx`, `trap.mlx`,
`processors.mlx` and `projects/brix/layout.mlx`, so kernel places are
named here by function (`mlx-out/bin/mlx-codemap find NAME` gives the
line).

**Status, in plain words.** No review round has ended without findings
yet. The last round on the designs found twenty holes (K1 to K12 on the
language side, H1 to H8 on the runtime side), several of them in rules
that were already restricted (the capture table, guards, sealed types).
Each has a fix, taken here (4.6); **none of those fixes has been
reviewed.** The round on this plan (a builder's critic and an owner's)
found twenty-two more problems, in the plan and not in the rules: "not
slower" was measured where it cannot be seen, steps were too large,
tools were used that no step builds, and limits were missing from the
owner's page. This version takes them (4.7); what it could not close is
in 6.1. The rules are attacked again before step 21, the pool's
models before step 26 and the models of the kernel's split lock before
step 27 (gates G2, G3 and G4, section 5).

---

## 1. For the owner: the model, the decisions, the limits

### The model

brixOS gets its own threading model. Linux's clone, futex and pthreads
are adapters for foreign software and are built last.

- **Three ways to run code at the same time.**
  - **Safe Threads**: a thread of its own on a value arena of its own,
    started on a scope (`s.thread(T, options, { ... })`). What it
    captures is moved or copied in; what it returns is sent back; the
    scope's end cancels and joins it.
  - **Smart Tasks**: `task.scope |s| { const a = s.spawn { ... } }` and
    `task.parallel_for(tiles, |tile| { applyFilter(tile, radius) })`.
    The runtime spreads tasks over workers; the program names no thread.
  - **Raw Threads**: `std.thread.spawnRaw` (an `unsafe fn`) for
    drivers, system programs and std itself, and mlxlibc's pthreads for
    C and C++, both directly on the kernel's calls, outside the
    guarantees. Thread-local storage and shared memory come with them
    (steps 8 to 10); affinity, names and per-thread times in step 11;
    priority classes in step 31.
- **Four memory classes, enforced by the compiler.** Every address has
  one: **LOCAL** (the default: this thread's frames, arena and plain
  heap pointers; it never crosses), **SHARED** (several threads, through
  atomics or a lock guard only), **TRANSFERABLE** (a unique owner; it
  crosses by `@move`), **IMMUTABLE** (nobody writes it; any thread
  reads it). Plain values cross by copy.
- **Structured concurrency.** A task or a Safe Thread exists only
  inside a scope, and the scope does not return before all of them
  ended: automatic join, no leaked thread, errors passed to the parent
  (`try handle.join()`, a `match` on it, or the scope's own result),
  cancellation that is cooperative and reaches nested scopes and waits
  in the kernel.
- **The smart scheduler.** Workers start on demand and retire when
  idle; a join helps instead of blocking. From step 26 work is spread
  by load, and from step 27 the kernel parks and wakes threads without
  its one lock; by priority, energy and topology from phase D (steps
  31 and 32), where the kernel places threads by cache, package and
  memory domain and every choice can be overridden per scope or per
  thread.
- **An arena per thread.** Every thread allocates its values from its
  own arena through the same eight instructions as today: 1 GiB, or
  the size the thread asks for, from 64 KiB to 64 TiB
  (`Options.arenaSize`, step 8; the main thread's stays 1 GiB until
  L13); a worker releases a task's values with one store when the task
  ends.
- **Observatory**, in stages, each where its data exists: crash reports
  name the thread and `mlx-profile` samples every thread (step 8); any
  process's threads, raw and C threads included, as a list (step 11);
  the static view `mlx-codemap threads` (step 23); the Thread Inspector
  for task programs run with `MLX_TASKS=1` (step 29); per-processor
  lanes (O2, after step 31).

**The owner's two lines.** `task.scope { let a = task.spawn { ... } }`
is accepted as written but for `let` (Mlx says `const`): in a scope
literal without a parameter, `task.spawn` means the scope's own
`spawn`. `task.parallel_for(image.tiles(), |tile| { apply_filter(tile) })`
compiles in safe code when three things hold: **the tiles lie by value
in one slice, a tile holds no plain pointer, and the filter reads only
its own tile** (beside copies of plain values and data that is frozen
or behind a lock). For the two shapes that do not fit (a flat pixel buffer
cut into pieces; a filter that reads its neighbours) step 21 adds two
primitives, `parallel_chunks` and `parallel_map` (3.4), which are part
of the review before that step. Nebula, the first user, keeps its tiles
as counted pointers (`*Tile`, `projects/nebula/core/device.mlx`), so
its filters run through **one audited type of Nebula's own with
`unsafe` inside** (`claimTiles`, step 24): the compiler cannot prove
that a copy-on-write tile is written by one job only.

### The decisions that make it work

1. **The arena is two registers.** r14 and r15 already hold the arena's
   base and end in all Mlx code, so a thread on another arena needs no
   change to emitted code (IF 9.1).
2. **A kernel thread has no kernel stack.** brixOS makes a waiting call
   again when its thread runs, so a thread is registers and a wait
   record (about 2 KiB). The one kernel lock stays until step 27
   (K5b), which takes the waits and wakes on words, a yield, the switch
   they make and an idle processor's return to its halt off it;
   starting and ending a thread, every change of a space, faults and
   events stay under it.
3. **One address space on several processors is the hard kernel part.**
   A change that removes or narrows a mapping reaches every processor
   that runs the process before the frame or the address is used again,
   with no timeout (RT 1.7).
4. **Threads wait on words of memory** (native calls 90, 91): locks and
   joins cost no kernel entry when nobody waits; a wait's outcome is
   decided once; kill and Ctrl-C reach a thread that waits.
5. **Safety by restriction, not by analysis.** No general closures:
   five block kinds, and only std's primitives may take a task block,
   with a table that says until when its runs last. A borrow lives in
   the binding declared with it and is never assigned. Where a critic
   found a hole, safe code lost the form; no rule was added to analyse
   it. (How far the reviews have come: the status above.)
6. **Structured concurrency is std code over sealed types**: only
   `task.scope` makes a `Scope`, only `lock()` makes a `Guard`.
7. **Tasks are not coroutines.** A task runs to its end on the stack of
   the thread that took it. The price: a task never waits for a sibling
   (no channel `receive` in a task), and a worker is held for as long
   as its task waits in the kernel (a spare is started). Decision 5.11.
8. **The trusted base is named**: `unsafe` blocks, four tables in the
   compiler (T1 to T4), std's five homes of sealed types (3.3).
9. **A program without threads keeps its behaviour, and its speed
   within a stated tolerance** (below, and decision 5.1). Three checks
   measure it (4.0), and step 2 builds them before the first change.
10. **The early steps need no rule of the language.** Native kernel
    threads, raw threads and an arena per thread are steps 1 to 13.

### The first version, and what it does not give

**"The first version" is the system after step 29**: phases A to C,
with the kernel's waits and wakes off its one lock (step 27). Phase D
(steps 30 to 33) adds priorities, energy, topology and NUMA-local
memory; phase E (step 34) the Linux adapter.

- **Reviews are not finished** (the status above): every round so far
  found holes, the last one twenty; each has a fix and none of the
  fixes has been reviewed.
- **The guarantee is relative.** In safe code there is no data race and
  no access to another thread's frame or arena other than a read
  through a capture into an extent that joins the reader, or the one
  item a `parallel_*` run is given (G2's F11: the earlier sentence
  left these out, which 2.3's table allows), *relative to the
  trusted base and provided no thread uses one of six memory-safety
  holes that single-threaded Mlx already has* (2.5; decision 5.5):
  manual `free` and today's containers, forged integers in unsealed std
  types, `undefined` pointers, unchecked `[*]T`, the address of a dead
  local, a value used after its turn. The first is the one by which an
  ordinary dangling slice in one task corrupts another task's block,
  because there is one process heap. The thread rules add no new hole.
- **A trap in a task ends the process** (a failed bounds or arithmetic
  check), as everywhere in Mlx. Decision 5.4.
- **Not every deadlock is prevented**: join cycles, a lock held across
  a wait, lock-order cycles and a task that waits for a sibling are
  refused at compile time; cycles of waits among Safe Threads, spin
  loops and a kernel wait whose other end is the same program are
  diagnosed on request, not prevented. The price of the lock-order
  rule: **every `Mutex` carries a level** (a number, or `LEAF`), and
  nested locks must rise (decision 5.12).
- **What safe code cannot write yet**, and when it comes back:

| You cannot | Instead | Comes back |
|---|---|---|
| read the parent's data through a plain slice or a std container in a task (a string, an `ArrayList`), not even read-only (V12); a `const` plain value, an array included, can be read, and so can what an owner holds (`owned.List`, `Box`, `Frozen`; step 28) | the data in an `owned.List`, read through a view of it; the items of `parallel_*`; the read-only source of `parallel_map`; a copy; frozen data; an `RwLock` | a plain slice: later |
| wait in a task for another task or thread: no channel `send`/`receive`, no condition, semaphore, latch or event, no start of a Safe Thread; only `trySend`/`tryReceive` of copyable items | a result; a Safe Thread for the waiting side; producer and consumer between tasks is `task.pipeline` | step 32 (the pipeline) |
| store a `Handle`: the loop that spawns N tasks and keeps N handles is refused (V2) | `parallel_for_at` over result slots | later (L12b) |
| write a function that takes a task block, like `fanOut(s, body)` (V1) | the caller writes the `parallel_for` | later |
| start a Safe Thread outside a scope, or let it capture by reference (V3, V13) | a `Shared(T)` clone for what both sides use | later |
| send a std container to another thread, even by move (`ArrayList`, `HashMap`): there is a second family, `std.owned`, on a second allocator, `std.shared.heap` (V15) | `owned.List`, `Box`, `Region` | later (`owned.Map`) |
| move a value out of an optional or a field, or capture an error's payload (V5) | channels of copyable items; `match` on a task's error (step 20) | later |
| write a shared allocator of your own (V16) | `std.shared.heap` | later |

- **Held against the goal** ("an MLX developer should in most cases
  not have to care about threads by hand"): after step 29 nobody starts,
  joins or pins a thread by hand, and no lock is needed for
  `parallel_*`. What is still done by hand is **shaping the data**: it
  must be the items, a copy, frozen or behind a lock, and a container
  that crosses must be an `owned` one. Step 28 lets tasks read what
  an owner holds; a plain slice of the parent stays out.
- **Cleanup is bounded for Safe Threads only**: one that does not stop
  within its deadline ends the process with a report. A cancelled
  task's cleanup that waits for ever keeps its scope.
- **Before step 33 (K5a) no memory is placed by domain.** Threads are
  placed by topology from step 31; every page of a thread's stack and
  arena is first touched by that thread, which only prepares for K5a:
  the kernel has one frame list until then.
- **Raw threads cannot set a priority class before step 31**; the
  priority, domain and energy fields of a thread's start record are
  stored and ignored until then.
- **Memory leaks through fields** are possible as today (`deinit` does
  not run for a field); a lock or a thread cannot leak.
- **aarch64 has no std threads** (tasks run serially there, a program
  with a Safe Thread does not compile): L11, decision 5.13. An export
  of a linked program entered from C on a std thread is outside the
  guarantee.
- **The one kernel lock** serializes waits and wakes until step 27
  (K5b), and until then a flush costs a whole TLB and sends its
  interrupts one by one. Step 27 takes the waits and wakes on words, a
  yield and the switch they make off the lock, makes a thread that waits
  on a pipe, a socket or a channel ready where the object changes, and
  gives a flush PCID, ranges and one interrupt; starting and ending a
  thread, every change of a space, faults and events stay under the
  lock. After it one ready queue under one spin lock serves every
  processor until K5c, which has no date, and PCID's tags stay off until
  a run on a real processor (6.1). Task bodies that allocate from the
  plain heap allocator share one lock, a stated cost (RT 8.2).

### What a program without threads will notice

Three things reach every program, threads or not: **the compile-time
rules of steps 14 and 15** (ownership conformance and "an address is
made only from an address", with their migration), **std's allocator
and lock code** (steps 6 and 8), and **the kernel's changes** (steps 1,
4, 5, 7). The tolerance asked for (decision 5.1): the behaviour is
kept; user-mode instructions within **0.2%** on the large workloads; at
most **two instructions more** on a large heap block, a lock or once
pass and a waiting system call, none on a small allocation, a turn or
a descriptor call; the kernel's lock cycles a system call and a fault
within the bound step 1 measures (aimed at 1%).

What such a program can observe: new compile errors and warnings where
it copies a non-copyable value, casts an integer to an address or
calls a raw system call outside `unsafe`; about a dozen programs lose a
second, redundant `deinit` call; on brixOS `memory_region` answers a
whole mapping where it answered a piece, a mapping that would run into
the start stack fails with `no_memory`, the limits of 256 regions and
32 memory objects rise, and `system_info` has more words; and on
brixOS every kernel entry costs more for step 1's counters (two clock
reads, the adds and the passes' counting: under `-icount`, 164
instructions a system call at one processor and 385 at four, 207 a
fault, 386 a tick, the boot 1.66% longer; step 1 has the figures).
Nothing else is intended; the three checks of 4.0 exist to catch what
was not.

### What is asked now

**Approve phase A (steps 1 to 13)** with decisions 5.1 (the tolerance),
5.2 (the bounds) and 5.3 (C and C++ threads early). Nothing else is
needed to start. The owner is asked again at four gates: **G1** before
the source migrations of steps 14 and 15, with their counts in hand
(decisions 5.9 and 5.12); **G2** before step 21, after the review of
the three analyses (5.4 to 5.7 and 5.11); **G3** before step 26, after
the pool's models (5.8 and the speedup threshold, 5.14); **G4** before
step 27, after the models of the kernel's split lock, with step 26's
figures of the lock in hand (no decision is asked).

---

## 2. The rules of safe code

"Safe code" is Mlx outside `unsafe`, not on a raw thread, not foreign.
Diagnostics are IF 7; each rule below has refused fixtures in
`tests/threads/` (LANG 8).

### 2.1 The four classes (R1)

| Class | Written | Read | Write | To another thread |
|---|---|---|---|---|
| LOCAL | nothing: every unqualified pointer, slice, `[*]T`; `@local(T)` | yes | yes | **never** |
| IMMUTABLE | `@immutable(P)`; `Frozen(T)`; string literals, module `const`s | yes | never | by copy of the address; shared freely |
| SHARED | `@shared(T)` places; `Mutex(T, level)`, `Atomic`, `Channel`, `Shared(T)` | atomics or a guard | the same | by reference into a scope; owners by move or clone |
| TRANSFERABLE | `@owned(P)` inside a non-copyable type: `Box(T)`, `owned.List(T)`, `Region` | through borrows | through borrows | by `@move` only |
| plain | integers, arrays and structs without addresses | yes | yes | by copy |

```mlx
var hits: @shared(u64) = 0                       // &hits : @shared(*u64)
const names: @immutable([]const u8) = "abc"
var jobs = std.sync.Mutex(Queue, 1).init(Queue.{ .head = 0, .tail = 0 })   // module level
const box = try std.owned.Box(Node).init(std.shared.heap, node)
// refused: Box(Bad) with Bad = struct { view: []u8 }
//   MLX-E7011: an owner holds a LOCAL address: field `view: []u8` of `Bad`
```

### 2.2 The eight rules

**R2. Nothing LOCAL and no borrow crosses a thread boundary.**

```mlx
const text: []const u8 = load()
task.scope |s| { _ = s.spawn { return count(text) } }
// MLX-E7006: `text` is a LOCAL `[]const u8` and cannot be captured by a task
task.parallel_for(tiles, |tile| { blur(tile, radius) })     // allowed: each run gets one distinct *Tile
// refused: items of type Job = struct { out: *u64 }
//   MLX-E7006: the items of `parallel_for` cross threads; field `out: *u64` of `Job` is LOCAL
```

**R3. A non-copyable value is never copied, and its `deinit` runs
once** (step L0; today the compiler checks two forms and no path).

```mlx
keep(box); keep(box)             // MLX-E6002: non-copyable value requires @move
give(@move(box)); _ = box.get()  // MLX-E6001: use of moved value
_ = m.lock()                     // MLX-E6002: the result of `lock` has a `deinit`: bind it
var g = m.lock(); g.deinit(); g.data().* += 1    // MLX-E6001: an explicit deinit is a move
while more() { give(@move(box)) } // MLX-E6001: `box` is moved inside a loop
```

**R4. A borrow is bound where it is declared; while it lives, what it
came from is used only as `const`.** It applies to class-qualified
types only, so no existing program is refused.

```mlx
const v = list.items()           // `list` is a std.owned.List: `v` borrows it
_ = list.append(x)               // MLX-E6008: `list` is changed while `v`, a view into it, is in use
keep = box.get()                 // MLX-E6007: a borrow is bound where it is declared
each(&list, |x| { _ = list.append(x.* + 1) })
// MLX-E6008 (the critic's K4): a block's use of `list` is a borrow in the same argument list
const p = &list
each(list.items(), |x| { _ = p.*.append(x.* + 1) })
// MLX-E6008 (G2's F3): the use of any captured name counts, and a mutable use of `p` stands for `list`
```

**R5. Code a thread can reach touches no global that is written
anywhere, unless it is `@shared` or `threadlocal`; and it calls foreign
code only inside `unsafe`.**

```mlx
var total: u64 = 0
task.parallel_for(xs, |x| { total += x.* })
// MLX-E7008: task `blur.mlx:12:each` reaches global `total` (written at blur.mlx:12) along ...
// (for a task and a Safe Thread alike, in the program and in std)
var total: @shared(u64) = 0
task.parallel_for(xs, |x| { _ = @atomicRmw(u64, &total, add, x.*, monotonic) })   // allowed
// a task that calls an `extern` function outside `unsafe`: MLX-E7012
```

**R6. Immutability is transitive.**

```mlx
fn poke(self: *const Self) -> *u64 { return self.*.p }    // p: @owned(*u64)
// MLX-E4001: read through `*const Self`, `self.*.p` is `*const u64`
// a write through an @immutable address: MLX-E7009
```

**R7. A `@shared` place is non-copyable and is reached only through
atomics or a guard.**

```mlx
stats.hits += 1                  // MLX-E7007: `stats.hits` is a `@shared` place: read it with an atomic or through a guard
const snapshot = stats           // MLX-E7007: copying `stats` copies `stats.hits`
@atomicStore(u64, p, 1, release) // with p: *const u64: MLX-W7005, an error in a program that runs tasks
```

**R8. An address is made only from an address.** Everything that makes
one from something else needs `unsafe` (MLX-E7004), in every program:

```mlx
@ptrFromInt(*u64, word)  @ptrCast(...)  @alignCast(*u64, p)  @bitCast(*u64, word)
u.pointer                          // a member of an untagged union that holds an address
turns.fillWord(base)               // table T2: a std function that makes an address from an integer
@atomicRmw(*u64, &p, add, 16, seq_cst)   // the critic's K2: on a pointer type only `xchg` is safe
brix.call3(brix.MEMORY_MAP, at, size, 1) // the critic's K3: a raw system call (3.6, decision 1)
var s: *const task.Scope = undefined     // MLX-E7010 (K9): no undefined pointer to a sealed or class-qualified type
```

A tagged union's member is read under a tag check that traps on a
mismatch (emitted only in programs that run tasks or Safe Threads). A
literal, a field or a non-`pub` method of a `@sealed` type outside its
home is MLX-E7013.

### 2.3 Blocks, tasks and scopes

There are no closures. A block literal is a direct argument of a
function whose parameter has a block type. `@Block` (runs on the
caller's thread during the call) may be declared by any function; the
task kinds (`@Scope`, `@Task`, `@TaskEach`, `@Thread`) only by std's
primitives of table T1 (IF 4), which also says until when a block's runs
last (its *extent*).

```mlx
fn fanOut(s: *const task.Scope, body: @Task(fn() -> void)) -> void { ... }
// MLX-E4016: a `@Task` parameter can be declared only by std.task's primitives
fn helper() -> task.Handle(u64) { return task.spawn { return 1 } }
// MLX-E4016: `task.spawn` outside a scope literal  (there is no free spawn)
handles[i] = s.spawn { return part(i) }
// MLX-E6007: a Handle is a borrow of its scope; write the results through parallel_for_at
```

**What a task block captures, and how** (LANG 5.5 with the fixes of K1
and K5; first matching row):

| Captured name | `@Task` on a scope | `@TaskEach` (`parallel_*`) | `@Thread` |
|---|---|---|---|
| a block parameter | E4016 | E4016 | E4016 |
| a `const` view into an owner declared outside (`list.items()`, `box.get()`; step 28) | the view by value; the owner stands still until the scope ends | the same, until the call ends | **E7006** |
| any other LOCAL address or slice; a `Handle`, a `Guard`, the scope | **E7006** | **E7006** | **E7006** |
| a `@shared` place; a **`const`** Mutex, Atomic, Channel, `Frozen`, `Shared` | by reference if declared outside the scope, else by move | by reference if declared outside the call, else E6009 | by move |
| the same declared `var`, where the row says "by reference" | **E6009** "declare it `const` to share it" | E6009 | (by move) |
| a borrow of an immutable or shared value (`const v = frozen.get()`) | its address by value, if what it borrows is declared outside | the same | E7006 |
| an owner (`Box`, `owned.List`) | by move | E6009 | by move |
| a `const` plain value | by reference if declared outside, else by copy. **A by-value parameter of this row is always copied**, whatever its type: a struct, an array, a tuple, an optional, a union, the receiver `self: Self` (it is the caller's storage; "struct or array" left out the tuple, which is passed the same way: G2's check, G3; a non-copyable or `@local` by-value parameter keeps its own row, G2's follow-up check, probe 127) | the same | by copy |
| a `var` plain value | by copy | by copy | by copy |

A capture by copy or by reference is read-only inside the block
(MLX-E6009 for `var n = 0; s.spawn { n += 1 }`); a moved-in owner is the
task's own. A copy above 4 KiB warns (W7001). A turn of the arena in a
scope body whose tasks read by reference is MLX-E7015; so is any use of
`std.turns` from a thread (threads use `std.thread.Turns`).

### 2.4 The three deadlock rules

Every std function that may wait declares how: `blocking(join)` (a join:
the waiter helps), `bounded` (a lock: the holder never waits for the
program), `kernel` (I/O), `sibling` (a wait for another thread's action:
channel `send`/`receive`, `Condition.wait`, `Thread.join`).
`tools/check_std_waits.sh` finds the one that does not.

```mlx
var g = m.lock()
task.parallel_for(xs, |x| { ... })      // D1  MLX-E7016: `parallel_for` waits for tasks (join) while guard `g` is live
var a = m3.lock(); var b = m2.lock()    // D2  MLX-E7017: locking level 2 while guard `a` of level 3 is live
s.spawn { const line = try lines.receive() ... }
// D3  MLX-E7018: task reaches `Channel.receive`, a wait for another task or thread;
//     pass the value through a result, or let a thread do the waiting
```

A guard passed on by value (`hold(@move(g), ...)`) stays live in the
callee (K8). A block parameter is not called under a guard (E7016).
Each rule has a run-time check behind it for paths the compiler does
not see (IF 7). `std.sync.Lock`, the untyped lock for trusted code, is
callable only inside `unsafe` and has no level (3.6, decision 6).

### 2.5 Outside the guarantees, and marked

- **The trusted base**: `unsafe { }` blocks and `unsafe fn`s; raw
  threads (`spawnRaw`, `@spawnThread`); C and C++ (every `extern`
  call); std's primitives of T1 (trusted to join); the compiler's own
  import closure of std, covered by tables T2 to T4 because it can take
  no new syntax for two compiler generations.
- **Six holes of single-threaded Mlx** (LANG 2.6, O2), each a bug in a
  single-threaded program too: (a) `allocator.free` and today's
  containers free under a live LOCAL address; (b) an integer field of
  an unsealed std type that `unsafe` code later turns into an address;
  (c) `var p: *u64 = undefined` read before it is assigned; (d) `[*]T`
  indexed without a bound (about 3,900 lines in 250 files of std); (e)
  `return &local`: closed for what is returned since step 28
  (MLX-E6011, in every program), open for an address into the frame that
  is stored in a global; (f) a value used after the turn that released it.
  Sealed owners have none of (a) to (c), now that G2's F1, F4, G1 and G2
  are built (G2-REVIEW.md, "The pass on the code"); `mlx-codemap threads PROGRAM`
  lists per thread entry where (b) and (d) are possible.
- **Traps, the deadlocks named in section 1, leaks through fields.**
- **Restrictions of the first version**: the table in section 1 has
  those a user meets, with what is written instead and when each comes
  back; LANG "V1-V14" has all of them with their reasons. Changed here:
  **V5** no longer takes "handling a task's error without propagating
  it" (step 20 lets a parent `match` on it); it keeps the payload
  captures and the moves out of optionals and fields. **V15** (new,
  K12): no std container crosses a thread, even by move (`ArrayList`
  is LOCAL by its allocator). **V16** (new, K11): no user-written
  shared allocator (`SharedAllocator` is sealed).

---

## 3. The interfaces between the layers

The layers, bottom up: the **kernel** (`projects/brix/kernel`: threads,
word waits, flushes, placement); **std's seam** in the compiler's
closure (`std/bootstrap/os/wait*.mlx`, `brix.mlx`: old syntax only);
**std.thread** (raw threads, the thread block, turns), **std.sync**
(words, locks, the typed layer), **std.shared / std.owned** (the shared
allocator, owners), **std.task** (scopes, the pool); the **compiler**
(classes, borrows, blocks, the whole-program check); **Observatory**.
The statement of record is SMART-INTERFACE.md; this section is its
summary, and 3.6 lists what this document changes in it.

### 3.1 The kernel's native calls

Numbers are `NATIVE_BASE (0x4000) + n`; 0 to 85 were taken at HEAD
(`native/calls.mlx`, `GPU_FENCE = 85`), and 86 and 87 since
(`system_note`, `system_graphics`): **the thread calls are 88 to 103**,
each two above what the designs wrote (3.6 #27; this table has the
numbers as built). Results are a value or a negated Status. An id names a thread of the caller's own process in every call
that takes one. Full flags and record layouts: IF 8, RT 1.2.

| n | Call | Arguments | Result | Step |
|---|---|---|---|---|
| 88 | `thread_create` | `start*`, `size` (64 or 96) | a thread handle, or with flag 1 the id | K2 (flags suspended 2: K4a; counted 4: K4b) |
| 89 | `thread_exit` | `value`, `unmap_base`, `unmap_length` | does not return | K2 |
| 90 | `memory_wait` | `address`, `expected`, `deadline` (absolute, monotonic ns), `flags` | 0; `would_block`, `timed_out`, `interrupted`; with owner: `owner_gone`, `not_found`, `invalid` | K2 (owner 2, wide 4, alertable 16: K3, built in step 18; idle 8: K4b; shared 1: X1) |
| 91 | `memory_wake` | `address`, `count`, `flags` | the number woken | K2 (priority order, hand over 2: K3, built in step 18) |
| 92 | `thread_self` | — | the id: `(slot + 1) \| generation << 12`, never 0 | K2 |
| 93 | `thread_yield` | `id` or 0 | 0 | K2 |
| 94 | `thread_info` | thread handle, `into*` (32 bytes) | the state | K2 |
| 95 | `memory_requeue` (this plan's `memory_move`; the name as built, step 10) | `from`, `to`, `wake`, `move`, `expected`, `flags` (compare 2) | woken + moved | X0 (step 10); a wake's order, and a moved waiter keeps its wait's start and what it lends: K3 (step 18) |
| 96 | `thread_set` | handle, id (with `what \| 0x100`) or 0, `what`, `value` | 0 | K4a: affinity, name, event thread, suspend, resume; K4b: priority, energy, domain, counted |
| 97 | `thread_get` | handle, id (with `what \| 0x100`) or 0, `what`, `into*`, `capacity` | bytes, or the answer | K4a (as 96, read; the record and the times) |
| 98 | `system_topology` | `into*`, `capacity` | bytes | K4b |
| 99 | `thread_list` | `records*`, `capacity`, process handle or 0 | count (128-byte records) | K4a (the accounting beyond the times: K4b) |
| 100 | `thread_event` as built (an event to one thread; step 10's signals). `thread_trace` (`capacity`; a memory handle, a ring of switch records) takes the number O2 gives it | | | O2 |
| 101 | `thread_alert` | `id`, `word*`, `ticket` | 0, `not_found`; `invalid`, `bad_address` for the word | K3 (built in step 18) |
| 102 | `clock_info` | `into*`, `capacity` | bytes | K2b |
| 103 | `pool_watch` | `block*` (32 bytes) | 0 | K4b |
| 16 | `memory_map` (exists) | no new flag | — | K2: with flag 1 over mapped pages it returns only when every processor that runs the process dropped its translations |

The start record of call 88: entry u64, stack top u64, argument u64,
second u64, thread pointer u64 (the FS base, for C; 0 for std), id
word* u64, exit word* u64, flags u32, reserved u32 (64 bytes); the
96-byte form adds arena base u64 and end u64 (**the thread starts with
them in r14 and r15**), priority u16, domain u16, energy u8, 11
reserved. New handle kind `thread` (12) with the state `ended` (0x8);
new status `owner_gone` (28); `too_many` (it exists) for a full
table.

What a word wait promises (RT 1.3): the compare and the enqueue are one
step against every waker; the outcome is decided once (a wait a wake
reached returns 0 whatever comes after); an event the process can take
(kill, interrupt, terminate, a claimed event's upcall) ends the event
thread's wait with `interrupted`; a `thread_alert` ends only a wait
that asked for it (flag 16), and std's own waits never do.

### 3.2 A thread's memory and its start (IF 9.1, 9.2)

```
stack mapping:   [ 64 KiB hole | stack: 1 MiB (8 MiB for a pool worker) ]
arena mapping:   r14 + 0     the fill word, alone on its cache line
                 r14 + 64    the thread block (std's per-thread state), in a 4 KiB header
                 ...         values, up to r15  (Options.arenaSize from r14; 1 GiB + 8 by default)
                 r15 + 0     the thread-local area: a copy of @tlsImage()
```

- The emitted allocation is unchanged: `lock xadd [r14]`, a compare
  against r15. A `threadlocal` is `[r15 + offset]`, one instruction.
- r15 - r14 is the least 2^k + 8, k from 16 to 46, that is at least
  `Options.arenaSize` (the 8 is the fill word): 64 KiB + 8 at least,
  1 GiB + 8 when 0, 64 TiB + 8 at most; above it, and where the kernel
  or Linux finds no room, the spawn answers `OutOfMemory` (step 8, 3.6
  #25). Pool workers and task scopes take the default: a task runs on
  the arena of the thread that takes it, so a thread of another size
  that joins tasks gives some of them other room (IF 9.6).
- A brixOS mapping has no protection, so the guard is a hole: std maps
  the stack 64 KiB larger and unmaps the low part; the compiler touches
  every page of a frame above 32 KiB on entry, in programs that reach
  an `@arenaSwitch` (frames up to 119,200 bytes exist in Nebula: step
  3's `--report=frames`; the 148,816 first counted were an older
  compiler's binary).
- The spawner writes nothing into the new arena; the thread writes its
  own fill word, block and thread-local image, so it touches every page
  of its memory first.
- std never unmaps a thread's pair of mappings; an ended thread's pair
  is reused (the kernel does not place a mapping twice before K2d).
- The main thread keeps `_start`'s arena, byte for byte: 1 GiB + 8 (a
  size of its own is L13, later).

### 3.3 What each side relies on

**std relies on the compiler for:** the builtins `@arena()`,
`@arenaSwitch(base, end)`, `@pause()`, `@cycles()` (C0), `@tlsImage()`
(L2), `@threadClass(T)`, `@isSendable(T)` (L3); a block value of two
words `(function, context)` and a context that starts with a 24-byte
header (size u32, kind u8, 3 reserved, `drop` usize, `resultDrop`
usize); the generated `__drop` and `__result_drop`; symbols
`path:line:task`; the frame probe; and **the arena guarantee**: no
address into a task's frames or arena outlives the task (or a run of a
`parallel_*` body), which is what makes the reset one store.

**The compiler relies on std for:** table T1 (each primitive ends every
run of its block before the declared extent ends); the `lockLevel`
constant on guard types and the `blocking(K)` marks; sealed types
declared in their **five homes** (`std/src/thread.mlx` + `thread/`,
`sync.mlx` + `sync/`, `task.mlx` + `task/`, `owned.mlx`, `shared.mlx`);
a run-time check behind each of E7016, E7017, E7018.

**std relies on the kernel for:** the calls above; r14 and r15 set
before a thread's first instruction; the exit word written 0 and woken
at a thread's end; the flush rule (a call that leaves an address usable
does not return while an older translation of it can survive); a word
wait's outcome decided once; ids that name the caller's own threads
only.

**The kernel relies on std for nothing**, and promises std two
conventions: std alone writes a pool's word (active, blocked, target,
flags) and the kernel alone writes the spare word, the grant and its
own blocked count (call 101, K4b).

**The language needs nothing from the kernel directly** (no FS base, no
exit word): it reaches every call through std. FS and mlxlibc's TCB are
never Mlx identity; a thread is found by its arena (`std.thread.current()`
looks r14 up in a registry and checks the stack bounds; anything else
is a *foreign* thread and takes std's global, locked paths: IF 9.3).

### 3.4 The std API in brief (signatures: IF 5)

```mlx
task.scope(T, |s| { ... }) -> !T          task.scopeAll, task.scopeWith(options, ...)
s.spawn(T, { ... }) -> Handle(T)           handle.join() -> !T    handle.wait() -> State
s.thread(T, options, { ... }) -> SpawnError!Thread(T)             s.cancel()
task.parallel_for(T, items, |x| { }), parallel_for_at, parallel_try, parallel_range, parallel_reduce
task.parallel_chunks(T, items: []T, size, |at, chunk| { })            // chunk: a distinct []T a run
task.parallel_map(S, T, source: []const S, target: []T, size, |at, source, chunk| { })
                                           // every run reads the whole source; chunk: a distinct part of target
task.checkpoint() -> Error!void            task.pipeline (step 32)
std.sync: Mutex(T, level) / Guard, RwLock, Atomic, AtomicOwner, Once, Lazy, Condition, Channel(T), Shared(T), Frozen(T)
std.owned: Box(T), List(T);  std.sync.Region;  std.shared.heap : std.shared.SharedAllocator
std.thread: spawnRaw(start) (unsafe), RawThread, Turns, Options, current(), id(), topology()
```

Type parameters may be left out where a later argument fixes them
(`task.parallel_for(tiles, |tile| ...)`). The two primitives added
here (3.6 #17): `parallel_chunks` cuts `items` into pieces of `size`
elements, each run getting its first index and its own piece;
`parallel_map` gives every run the whole `source`, read-only, and its
own piece of `target`. `S` and `T` are plain (no address inside); std
traps at entry when `source` and `target` overlap. Both are T1 rows
with the call as their extent and need no analysis that `parallel_for`
does not need: a run's piece is a block parameter, which cannot be
kept, stored or sent. Their rows need six sentences that
`parallel_for`'s does not have (G2's preparation, F6; an earlier text
said "no rule", which its probes `65` to `79` do not bear out): a
`size` of 0 traps at entry; the last piece holds the rest and zero
items give no run; overlap is of the two **byte** ranges (`S` and `T`
may differ in size); "plain" is checked per instance with MLX-E7006;
`items`, `source` and `target` are the trusted parameters; and the
pieces are `items[at .. at + min(size, len - at)]`, computed without
overflow (the check of G2's preparation, probe `107`).

### 3.5 Diagnostics and gates

Codes and texts: IF 7. New with this document: **MLX-W7006**
`RawSystemCall` (decision 1 below). Gates (IF 9.9): the whole-program
check `ir/thread_check.mlx` runs only for programs that use a
class-qualified type or a block literal, its thread parts only in the
safe-thread regime; W6002, W7005 and W7006 are errors in that regime,
decided there for the sites in functions that survive
unreachable-function removal (sema cannot know reachability) *(as
built, step 15: W7006 was an error for every program from 2026-12-23,
MLX-E7004 rule `raw-system-call`, so the regime has no W7006 site to
decide)*; the tag
check of tagged unions is emitted only there; the frame probe only in
programs in which a function that survives unreachable-function removal
contains an `@arenaSwitch`.

### 3.6 Decided here (what changes in SMART-INTERFACE.md)

| # | Point | Decision | Why | Changes |
|---|---|---|---|---|
| 1 | The system call layer makes an address from an integer in the kernel (K3) | A function declared `extern("syscall")` is called only inside `unsafe`: **W7006** from step L1, an error in the safe-thread regime wherever reachable, E7004 for every program once the tree counts none. std's wrappers that take an address as an integer (`brix.unmap`, `upcall`, `upcallReturn`, `setThreadPointer`; Linux's `mmap` and `munmap` in `std/bootstrap/os/linux.mlx`) join table T2 by name. The review of a wrapper is its signature: slices, typed pointers and handles | A rule on the declaration form needs no list and no analysis; "by criterion" as the critic wrote it would have made `close(handle)` unsafe too. Wrapping compiles to the same bytes. Size: about 1,200 lines in 168 files call such a function directly today (508 in mlxlibc, 257 in `std/bootstrap`; 16 files declare one) | IF 4 (T2), IF 7 |
| 2 | L6a's serial std.task | runs every task **at its spawn** | at its join a scope body that waits for its task first hangs | LANG 8 (IF already says so) |
| 3 | Row 4 and row 7 of the capture table; thread entries | a `var` is not captured by reference (K5); a by-value aggregate parameter is copied (K1); `__drop` and `__result_drop` of a literal are thread entries for R5, E7012, E7015 and the blocking kinds (K11) | each closes a counter-program by a restriction | IF 1, IF 2.2 |
| 4 | Atomics on address types | `@atomicRmw` takes `xchg` only outside `unsafe` (K2) | the tree uses nothing else on pointers | IF 3 |
| 5 | A raw thread's join (H2) | **the joiner gives the pair back**: a joinable thread's pair goes to std's cache at its join, a detached thread caches its own; the exit word is also the id word, so it holds the thread's id while it lives. mlxlibc keeps the same rule it has today (`pthread_join` releases the block) | the pair record holds the exit word; reused before the join, the join waited for another thread (probe `crit3/pairjoin.mlx`: exits 2; the rule taken here, modelled in `probes/final/pairjoin_joiner.mlx` with a thread that takes every cached pair at once: exits 13, five runs) | IF 5.2 |
| 6 | The untyped `std.sync.Lock` (IF 12, point 4) | its `lock`, `unlock`, `tryLock` are `unsafe fn`s from L1; it has no level and contributes no blocking kind. Its users (std's inner words) hold it across no block call, no join, no sibling wait and no typed lock | otherwise every `spawn` or `trySend` under a leaf guard or in a `Lazy` block is E7017; and safe code could hold a lock no rule sees | IF 5.3, IF 6 |
| 7 | `std.thread.Turns` | arrives in **S1b** (step 8) as a plain struct on `@arena()`, sealed and `@local` from L3. `std.turns.begin` (S1a, step 6) answers a `Turns` that releases nothing when its caller's frame is not on the arena it located | from S1b a thread has an arena that only fills; `std.turns` on a raw thread would reset another thread's arena (H6) | IF 5.2, IF 10 |
| 8 | Std's part of L6 (H6) | serial tasks land with **L6a** (step 21); Safe Threads (node, cancel word, check points, the parking-lot join, `stopMs`, the error rule) are **S2b**, with **L6b** (step 22), which needs S2 (and through it K3) | a Safe Thread is concurrent from its first day: it needs std's `@shared` declarations and alerts | IF 10 |
| 9 | A scope's cancel and its own body (H4) | a `sibling` wait links its thread block into the current scope's waiter list, as a kernel wait does, with the scope's deadline | the body in `receive` was in no list a canceller walks | IF 9.7 |
| 10 | A join's park in the pool's counts (H1) | counts as blocked; word waits pass flag `idle` for an idle park and a lock wait, not for a join's park | queued work was left with nobody below the pool's bound (probe: exits 2) | IF 8 (88), RT 2.5 |
| 11 | Copy-on-write breaks under threads (H5) | a break stores the new frame **without the write bit** until its flush item is complete | with the entry writable at once a third thread writes the new frame while a second still reads the old one | RT 1.7 |
| 12 | `SharedAllocator`; `undefined`; containers (K9, K11) | `SharedAllocator` is `@sealed` with `pub` methods; no `undefined` pointer to a sealed or class-qualified type; a `[*]T` of such a T is indexed only in T's home or in `unsafe`; a class-qualified type is not the element of an unsealed container. *(G2's F4: step 16 as built refuses `undefined` of any type holding such a pointer at any depth, more than these words; the container and `[*]T` rules still name class-qualified T only, proposed for every such element type)* | each made an owner or an immutable address nobody made | IF 5.3, IF 2.1 |
| 13 | K2 is two steps | **K2a** (what needs no second thread) and **K2** | each passes the existing checks alone (H8) | IF 10 |
| 14 | Thread ids | a process's first thread in its process's slot when free, else the lowest free slot; any other thread the lowest free slot (K1's passes run in their processes' order as before, and a zombie keeps its process's slot); an id is unique among live threads and **repeats after 262,144 starts in one slot**; nothing in std may rely on an id after its thread ended (joins go by the pair, alerts by the ticket, an owner's end decides its waiters `owner_gone` there) | H7 | IF 8 (90) |
| 15 | Nebula | its source lands on L6a's serial tasks (step N1) and is measured when the pool arrives (S3), with no source change between | the first user exercises the rules before the pool exists | IF 10 |

| 16 | `std.mem` is taken: it is `std/bootstrap/mem.mlx`, a closure module with 4,424 uses in the tree | the shared allocator's module is **`std/src/shared.mlx`, `std.shared`**: the sealed `SharedAllocator`, `AllocError`, and the process heap as **`std.shared.heap`**. Where the designs write `std.mem.shared`, read `std.shared.heap`. `std.mem` is not touched | a module that re-exports `std.mem`'s functions and adds the type changes the code of every caller (probe `plan5/alias`: 467 against 435 bytes) | IF 5.3, LANG 3, RT 3.5 |
| 17 | The owner's line beyond tiles by value | two primitives in step 21, `parallel_chunks` and `parallel_map` (3.4), as T1 rows. **Unreviewed**: they are on G2's list | a flat buffer would go one element a call, and a filter that reads neighbours had no safe form (IF 5.1 gives every body one `*T`) | IF 4 (T1), IF 5.1 |
| 18 | `host.brixos.mlx`'s descriptor tables (RT 5.2: "under a lock word of the module's own") | **no lock**: a `u32` a descriptor, read and written whole; a stale entry is caught by the handle's generation, as today | `handleFor` is on every read, write and close of every brixOS program; a lock pass there is outside decision 5.1's budget | RT 5.2, RT 8.1 |
| 19 | A program whose threads all wait for each other (H7) | a thread in a word wait counts as able to go on alone in `wakesAlone`, as `pause` does today: the system idles, and Ctrl-C or kill ends the program | counted as waiting for another, one deadlocked program under a waiting shell would make the kernel restart the first process and free all others (`switchTo`, `trap.end`) | RT 1.3 |
| 20 | Errors a parent can handle | step 20 makes `return Set.Member` compile in a function or block typed `!T`, and `match` on an open error union against set members. IF 5.1's sentence "Mlx cannot inspect an error union without propagating it" is true of the open union only, and only until then; V5 is narrowed (2.5) | probes `owner4/`: `open3`, `open4`, `open6` refused today; `catch4`, `catch6` (typed unions) exit 13 | IF 0, IF 5.1, LANG V5 |
| 21 | Step names | **K0b**, **M0** new; S1 is **S1a** and **S1b**; L6 is **L6a** and **L6b** (+ S2b); K4 is **K4a** (calls 94, 95, 97 without classes) and **K4b**; K5 is **K5a** (frames by domain) and **K5b**; L12's first item is **L12a** (step 28); K2b moves before S4, and **the user clock is S4's**, in `std/src/thread/clock.mlx` (`std.time` is a closure module and takes no `@cycles`); the `unsafe` around the closure's 69 globals moves from S1 to L6b and L7 | 4.7 | IF 10, RT 7.1, LANG 8 |
| 22 | The thread table's reserve | "128 slots kept for user 0" is dropped; in its place: a process takes at most half the table, and as many slots as the process table has entries are kept for first threads | decision 5.2 | IF 8, RT 1.1 |
| 23 | The three checks | (I) has the modes (Ic) and (Is) and a list without WebKit's C++; (P) is by pass kind and by cause, at `-smp 1` and `4`, against committed numbers; (S) counts on brixOS under `-icount` and on the host for the small workload only (4.0) | each was defined in a way that could not see what it was used for | IF 9.9, RT 7.2, RT 8.1 |
| 24 | K2c | brings the ready queue (one FIFO); K4b splits it by class | with every slot parked, a `scan` over the briefs still visited them all at each switch | RT 1.6 |
| 25 | A thread's arena size (the owner: is 1 GiB enough for games and large programs on 64 processors?) | **`std.thread.Options.arenaSize`**, in step 8: r15 - r14 is the least 2^k + 8, k from 16 to 46, that is at least the ask (the 8 is the fill word); so 64 KiB + 8 at least, 64 TiB + 8 at most, 0 today's 1 GiB + 8. Above the most, or where the kernel (K2a's `Process.roomFor`) or Linux finds no room, `spawnRaw` answers `OutOfMemory` and the process's mappings are what they were. The pair cache is kept by stack size and arena size; a spawn takes only a pair of its own two. Pool workers and task scopes take no size, and a thread of another size that joins tasks or runs `parallel_*` bodies gives some runs other room (IF 9.6); the main thread keeps `_start`'s (L13, later); aarch64 waits for L11. std.crash names the arena's own size, and its handler's values leave a thread's arena | powers of two keep the cache's bound (pairs never grow by coming and going) with 31 arena sizes, and rounding up costs addresses, not memory; 64 TiB is the largest power of two the 112 TiB of placed addresses hold; a pair of another size given to an ask keeps a large reservation from the next large ask (two of 64 TiB do not fit) or does not hold it; a task runs on the arena of whichever thread takes it (a worker, a joiner, the spawner inline), so a pool's or a scope's size would hold on the workers only, and a task cannot have an arena of its own, since r14 names the thread's block and r15 its thread-local area | IF 5.2, 9.1, 9.2, 9.3, 9.6; RT 3.1, 3.2, 7.3; LANG 11 |
| 26 | Where K5b goes | **step 27**, right after the pool (S3), in phase C. It needs K2c and K3, not K4b: K5b gives step 12's ready queue and deadline heap a lock each, and K4b (step 31) splits the queue by class under that lock and places threads without the one lock. `thread_create`, `thread_exit`, `thread_alert`, waits with the flag `owner` or `alertable` and calls with `shared` stay under the big lock; `thread_exit` for good, which replaces RT 1.6 on that point: it frees a slot and changes the space, and a pool retires a worker only after a second parked. The rest of RT 1.6's K5, per-processor queues with stealing in the kernel, and RT 7.1's MWAIT idle are **K5c**, later, after K4b; frames by domain stay K5a. Gate G4 stands before step 27 | the owner (2026-12-04): for games and large programs on 64 processors the one lock, a whole TLB a flush and interrupts sent one by one are the limit; stealing between processors' queues goes by distance, which needs K4b's topology | IF 10, RT 1.6, RT 7.1 |
| 27 | The thread calls' numbers | **88 to 103**: `thread_create` 88, `thread_exit` 89, `memory_wait` 90, `memory_wake` 91, `thread_self` 92, `thread_yield` 93, `thread_info` 94, and so on to `pool_watch` 103. Where a design or a step of this plan writes call n for n from 86 to 101, read n + 2 | 86 and 87 were taken on master after the designs were written against 2da0a1d4e (`system_note`, 9062209f1; `system_graphics`, 5f6771ba0: both in `spec/04-stdlib/os/brix.xml` and `std/bootstrap/os/brix.mlx`); what exists is not renumbered (the owner, at step 7) | this document's 3.1, IF 8 (the tables have the new numbers); RT 1.2 and every other mention keep the old ones |

Everything else stands as SMART-INTERFACE.md states it.

---

## 4. The plan

### 4.0 Ground rules

Every step builds and passes alone. "Passes" always includes the
**base set**: the existing runtime tests; `tools/check_bootstrap.sh`
(the previous canonical compiler builds the closure, `mlx0` parses it);
`tools/ensure_compiler.sh` with one new probe per compiler step; from
step 15 on `tests/run_raw_boundary.sh`, whose last part is
`tools/check_raw_boundary.sh --tests` (no program of the tree has a
place of the raw boundary outside `unsafe`); the
`tools/check_brix*.sh` that pass on HEAD (34 scripts besides
`check_brix_all.sh` at f5a157fd3, 35 with step 1's
`check_brix_passes.sh`; step 1 records which pass in
`tools/brix_checks.expected`, and "unchanged" means that list); from step 3 on
`./mlx build android` (the two aarch64 packages of `build.mlx`),
`tools/check_aarch64_encoder.py` and step 3's aarch64 fixture;
`mlx-codemap layers`, `cycles`, `unresolved` on the touched files and
`mlx-codemap diff`. Before a change, `mlx-codemap callers` / `refs` of
what changes (CLAUDE.md). New fixtures go in `tests/threads/`; a
refused program is checked as `mlx4 --quiet FILE -o /dev/null` with a
grep for code and text.

**Three checks say what a single-threaded program sees.** Steps 1 and 2
build them, on HEAD, before anything they measure changes.

- **(I) identity**, `tools/check_threads_identity.sh` (step 2), in two
  modes, because one comparison cannot serve both kinds of step:
  - **(Ic) one tree, two compilers**: whole binaries compared, with
    `mlx-out/version.mlx` pinned (mlx4 embeds its version and commit: a
    fresh self-build of HEAD differs from the installed one in exactly
    those 75 bytes). For steps that change the compiler: C0, L0, L1,
    L2, L3, L4, L5, L6a, L6b, L12a.
  - **(Is) two trees, one compiler**: the loaded segments compared
    (`.text`, `.data`). Symbols are `path:line:name` and `.mlx_lines`
    holds lines, so one blank line changes the file (11 bytes in the
    probe) and nothing that is loaded. For steps that edit sources and
    say which programs stay the same: S1a, S1b, S2, and the migrations
    of L0, L1, L6b and L7.
  - The list: `mlx4`, `mlx-cc`, `mlx-ld`, `mlx-ar`, `libmlxc.so.1`,
    `libmlxcpp`, every numbered runtime program of `tests/`, the
    desktop (with the display manager, the splash, the init and the
    network service build.mlx builds in groups of their own), the
    compositor, Nebula, Observatory; the libraries in Mlx that C and
    C++ load: mlxlibc's `libm.so.6`, `mlx-cheaders` (their headers'
    maker) and the nine the WebKit port links (mlx-unicode, mlx-zlib,
    mlx-xml2, mlx-sqlite3, mlx-freetype, mlx-harfbuzz, mlx-vulkan,
    mlx-glib and the port's own `libmlxwebport.so`); what of these
    build.mlx builds for brixOS; and brixOS itself: the kernel,
    `brix-image`, the tools of `projects/brix/tools` that the image and
    the brix checks build, `smp-spin`, wget, ping, tar and every
    coreutils program for brixOS. 701 items (`list` prints them and
    what is left out). WebKit's C++ is compiled by mlx-cc and linked by
    mlx-ld with libmlxc.so.1, libmlxcpp and those libraries, so a step
    here can change it only through items of the list. (Until steps 1
    and 2 were settled the list had 182 items, without the libraries,
    brixOS's own programs and the tests above 120; step 1's changed
    programs were then found by a wider build, not by (Is).) mlx4 keeps
    the string literals of the functions it leaves out, so an unused
    function's literal shows as a difference; the report says when that
    is all that changed.
- **(P) passes**, `tools/check_brix_passes.sh` (step 1): `check_brix.sh`'s
  workload, started by the boot (an init oneshot service), under
  `-icount shift=0,sleep=off` on single-threaded TCG with no device that
  answers in the host's time, at `-smp 1` **and at `-smp 4`** (at one
  processor the quiet-tick pass and the pass that looks for work for an
  idle processor never run). A run is the same, figure for figure, run
  after run and under any load; where it falls among the ticks is not,
  and any kernel change moves that, so a check is five runs at five
  phases (the workload started after 0 to 4 x 1013 lines of `seq`) and
  their median is held against the numbers step 1 commits, each **not
  above the recorded median and 1%**: entries visited a pass, by kind
  of pass, the lookups a pass makes for a blocked process included;
  cycles in the kernel lock **a system call**, **a fault**, an interrupt
  and an idle take, separately; lock takes by quiet ticks (0 while
  nothing waits); the user cycles of one `floats` (0.2% either way). An
  entries figure is the rounds each pass's and lookup's loop ran,
  counted by the loop, so a loop that runs a round more counts it; that
  each of them reads the process table at one place, in its loop, and
  that the passes reach no other reader, the script checks on the code
  graph (`mlx-codemap refs` of the table) before it runs, so a second
  read cannot go uncounted. At `-smp 4`, while a processor idles, every
  kernel entry ends with two passes of the kernel's own over the table
  (`runnableBeyond` through `kickIdle`, and `noteQuiet`): they are most
  of a call's hold there (7,691 cycles a `clock_read` call against
  2,168 at `-smp 1` and 1,959 with those two passes left out). So
  `-smp 4`'s call and fault cycles (their five runs within 0.2%), the
  entries of those two passes and their passes a kernel entry (1.00
  each) are held too; a kernel that made the quiet pass twice an entry
  shows as 2.00 and 17,255 cycles a call against the bound 12,877. The
  four processors also share one instruction clock, so a hold's cycles
  take in what the others ran when they run (4,000 calls: 7,601 cycles a call alone,
  9,441 beside a spinning child, 1,840 more; 2,078 and 2,081 at
  `-smp 1`); in this workload they mostly idle. The interrupt and idle
  cycles, the user cycles and the passes that also run at one
  processor follow where the ticks fall there and are said. The QEMU
  version and `-cpu` are recorded with the numbers, and a check under
  another QEMU says so beside each figure out of its bound. Every K
  step.
- **(S) speed**, `tools/check_single_thread_speed.sh` (step 2), in
  user-mode instructions, never wall time:
  - **on brixOS**, under `-smp 1 -icount shift=0`, where the clock the
    guest reads is its instruction count: step 1's kernel counter of
    user cycles, read before and after `tests/threads/single_speed.mlx`
    and **mlx4 building a compiler** (as `tools/check_brix_selfhost.sh`
    runs it, from the fixed sources of the commit the numbers were
    recorded at: a build of the step's own sources grows with them, 300
    unused lines in std made it 0.31% more), and `nebula --script` if
    it runs there. Within 0.2%, and
    `single_speed` operation by operation within the budget of RT 8.1
    (an allocation and its free in a small class, the heap's carve and
    slab path, a turn, a descriptor call, a clock read of `std.time`:
    no instruction more; a large block, a lock or once pass, a waiting
    system call: at most two). Neither large workload reaches `std.heap`
    much (mlx4 allocates from its own arena, `nebula --script` takes
    about 1,400 heap blocks in all), so the heap's paths are held by
    `single_speed`'s operations, the path for a block no free list
    holds by `carve-32768`. The QEMU version is recorded with the brix
    lines, and a check under another one says so;
  - **on the Linux host**, `single_speed` alone, by single-step
    (`mlx-profile --count`, four to five minutes for its 34
    operations). The large workloads are
    not counted on this build machine: it has no hardware counter
    (`/sys/bus/event_source/devices` lists no processor), and
    single-stepping a self-build of 4.4 x 10^9 instructions takes days.
    Where a host has a counter, `--count` uses it.
  - Every S step.

**QEMU set**: `tools/check_brix_threads.sh` (new in step 7, built like
`tools/check_brix_smp.sh`) boots at `-smp 1`, `4`, `16` and `64`
(`-accel tcg,thread=multi`, longer timeouts at 64) and from step 31 on
a two-node NUMA machine; tests check results and counts, never times.
**Host**: the same std fixtures built for Linux run on the build
machine; step 26's speedup is measured there, where wall time is real.
QEMU was not run for the designs' last rounds or for this document (the
machine was in use): the kernel mechanisms are checked as host models
(RT 0.2), step 1 is the first run, and step 7 the mechanisms' real
test.

Sizes: **small** (a few hundred lines, few files), **medium**, **large**
(above about 1,500 lines, or more than a dozen files, or a migration).

### 4.1 The steps

| # | Step | What | Needs | Size | Ready to build |
|---|---|---|---|---|---|
| **A** | | **Native kernel threads, raw threads on them, an arena per thread** | | | |
| 1 | K0b | the kernel's counters and the numbers of HEAD: (P), user cycles, which checks pass | — (HEAD 2da0a1d4e) | medium | yes |
| 2 | M0 | the measuring tools: (I) in two modes, (S), `single_speed` | K0b | small | yes |
| 3 | C0 | arena builtins, `@pause`, `@cycles` (x86_64 and aarch64), the frame probe | M0 | medium | yes |
| 4 | K1 | the thread record; one thread a process | K0b | large | yes |
| 5 | K2a | kernel groundwork that needs no second thread | K1 | large | yes |
| 6 | S1a | std made safe under threads, with no thread API: the wait seam, the closure's locks, the heap's large path, its globals | M0 | medium | yes |
| 7 | K2 | one space on several processors; calls 86-92; word waits | K2a | large | yes, with H5's rule (3.6 #11) |
| 8 | S1b | untyped `std.sync`, `std.thread`: raw threads, an arena per thread of the size it asks for (`Options.arenaSize`); the profiler samples every thread | C0, S1a, K2 (for brixOS) | large | yes, with H2's rule (3.6 #5) and 3.6 #25 |
| 9 | L2 | `threadlocal` | C0 | medium | yes |
| 10 | X0 | C and C++ threads: mlxlibc's pthreads on the native calls | K2, S1a | medium | yes |
| 11 | K4a | thread control: affinity, names, times, the thread list (calls 96, 97, 99 as built) | K2 | medium | yes |
| 12 | K2c | a ready queue and counts: passes that do not visit every thread | K1 | medium | yes |
| 13 | K2d | placed addresses handed out again | K2 | medium | yes |
| **B** | | **Safe arena and ownership** | | | |
| 14 (parts 1 and 2 built and reviewed, 2026-12-22; part 3 done after G1, 2026-12-22: 110 places to 0, 132 with the numbered tests to 1, tests/387's copy left; its review: 107 more in nebula's own tests, to 0) | L0 | the warning channel; ownership conformance; the counts | M0 (may land first) | medium, then a migration sized by its own counts (G1: 110 places in 30 files, 5 explicit `deinit` calls that became moves) | yes, with K7's sentences (in step 14) |
| 15 (built; wrapped after G1 and the default flipped, 2026-12-23: every compile holds the rules, the tree has no place; nothing of it run on brixOS) | L1 | the raw boundary: `unsafe fn`, casts, unions, tables T2/T3, raw system calls | C0, L0 (the channel) | medium, then wrapping (G1) | yes, with K2 and K3 (3.6 #1, #4) |
| 16 (built, 2026-12-22) | L3 | the four classes, `@local`, `@sealed`; `std.shared` | L0, L1 | large | yes, with K9 and K11 (3.6 #12) |
| 17 (built, 2026-12-22) | L4 | borrows; `std.owned.Box`, `List` | L3 | large | yes, with K4 |
| 18 | K3 | hand-over, priority inheritance, `memory_move` (`memory_requeue` as built), `thread_alert` (calls 90, 91, 95 and 101 as built) | K2 | medium | yes; built 2026-12-22 |
| 19 (built, 2026-12-22, not yet run on brixOS; the wrapping of its callers waits for G1) | S2 | typed `std.sync`, `Region`, the shared heap, `@shared` declarations | S1b, K3, L4 | large | yes (decision 5.12) |
| **C** | | **Structured concurrency** | | | |
| 20 (built, 2026-12-29) | L5 | sequential blocks, the block syntax; errors returned and matched in `!T` | L4 | medium | yes, with K10 |
| 21 (built, 2026-12-29, on the pool since step 26; run on brixOS in QEMU with four processors, 2026-12-30) | L6a | task, each and scope blocks; the capture table; the regime gate; `std.task` serial | L5 | large | yes, after G2: with K1, K5, K11 and the two new primitives |
| 22 (built, 2026-12-30; run on brixOS in QEMU with four processors, 2026-12-30) | L6b + S2b | Safe Threads: the thread block kind, R5 as an error for their entries | L6a, S1b, S2 (K3) | large | after G2, with H4 |
| 23 (built, 2026-12-30; run on brixOS in QEMU with four processors, 2026-12-30) | L7 | R5 strict for tasks; `mlx-codemap threads` | L6b | medium + migration | yes |
| 24 (built, 2026-12-29: the claim and the views; its five loops are `parallel_for` since 2026-12-30, with step 26) | N1 | Nebula's filters over tiles, on serial tasks | L7 | a migration of unknown size (step 14 counts it), then medium | when Nebula's closure counts no W6002 |
| 25 (built, 2026-12-30; run on brixOS in QEMU with four processors, 2026-12-30) | L8 | the deadlock rules | L6a, S2 | medium | yes, with K8 |
| 26 (built: the pool 2026-12-29, `std.task`, Nebula's loops and the ports on it 2026-12-30, the threshold met; run on brixOS in QEMU with four processors, 2026-12-30; open: the lock's figures for G4) | S3 | the worker pool behind the same API; the speedup threshold | S2, L6b, L7, L8, K3 | large | G3's models stand (G3-MODELS.md) |
| 27 (built, 2026-12-30: all four parts in one kernel, the tags off; run in QEMU with 1, 4 and 16 processors and as the lean desktop image, not yet on a real machine) | K5b | the kernel's waits off its one lock: wake lists on the objects; the word calls, a yield and the switch they make off the big lock; PCID and flushes of a range; one interrupt for a wide flush | K2c, K3; S3 measured | large | **blocked until G4**: models of the word path, of flushes with PCID and of the idle loop |
| 28 (built, 2026-12-30) | L12a | tasks read an owner's contents read-only (V12 lifted for owners); beside it hole (e), what is returned into the frame (E6011) | L4, L6a; S3 measured | medium | after a review of its one rule: done (G2-REVIEW.md, "Step 28") |
| 29 (built, 2026-12-30; run on brixOS in QEMU with four processors, 2026-12-30) | O1 + L9 | the Thread Inspector's run-time part | S3 | medium | yes |
| **D** | | **Smart scheduler** | | | |
| 30 | K2b | `clock_info`: a clock without a call | K1 | small | yes |
| 31 | K4b | priority classes, placement by topology, the pools' budget (calls 96, 101) | K3, K4a, K2c, K5b | large | yes |
| 32 | S4 | priorities, energy, domain-aware stealing, the budget, the user clock, `task.pipeline` | S3, K4b, K2b | large | yes |
| 33 | K5a | frames by memory domain: NUMA-local memory | K4b | medium | yes (decision 5.10) |
| **E** | | **Linux compatibility** | | | |
| 34 | X1 | the kernel's Linux layer as an adapter: clone, futex, tids, signals | K3, K4b | large | yes |

**Later**, each independent of the others; none is needed by a
numbered step:

| Step | What | Needs | Size | May start after |
|---|---|---|---|---|
| L11 | aarch64: an arena per thread (x28, x27) of `Options.arenaSize`, std threads there; tested by the L2, L6 and L8 runtime fixtures under `tools/aarch64_linux_emulator.py` | C0, L2, S1b | large | step 9; decision 5.13 |
| L12b | the other relaxations, one at a time: V5 (moves out of payloads), V2 (handles in arrays), V1, V13, V3 | L12a | medium each | step 28 |
| L13 | the main thread's arena sized by the build: `mlx4 --arena-size=BYTES` (std.build: `Build.option`), rounded and bounded as `Options.arenaSize` (3.6 #25); `_start` maps it (on aarch64 the global arena), and std.turns and std.crash take the main arena's end from a word `_start` writes, not from `std.turns`' `ARENA_SIZE`. A program built without it is the same bytes | S1b | small | step 8 |
| O2 | the switch ring (call 98) and the per-processor lanes | K4b, O1 | medium | step 31 |
| K5c | per-processor ready queues with stealing by distance in the kernel; MWAIT idle | K4b, K5b | medium | step 31 |
| K6 | the descriptor table in frames: 4,095 handles a process. **Built** (2026-12-22; "K6, as built" below; reviewed, but its check in its last form and (P) on the newest tree are still to run) | K2 | medium | step 7 |
| S5 | contained traps | S3; decision 5.4 | medium | step 26 |

**K6, as built** (branch `wt-threads-k6`, on 988ffb08b; 2026-12-22).
Where this plan says "64 descriptors", the merged code had gone on: a
process had 255 slots, all in its record, a handle `(generation << 8) |
(slot + 1)` (b71796a69, 7a3f04002), and K6 began there.

- **The table.** A handle is `(generation << 12) | (slot + 1)`: 4,095
  slots (`files.Descriptors.MAX`), a generation of 20 bits that counts
  from 1 again after 0xFFFFF closes of its slot. The first 64 slots
  (`NEAR`) are in the process's record, as the whole table was; the
  slots from the 65th on are in frames of 64 (`LEAF`: a `Descriptor` is
  64 bytes), a frame made unzeroed when the first of its slots is first
  wanted and all of them given back when the process ends (`closeAll`;
  63 frames, 252 KiB, for a table that is full). `top` (one more than
  the highest slot used) bounds every loop as before and does not come
  down while the process lives; `low` (no slot below it is closed) is
  where the search for the lowest closed slot begins, so an open costs
  the same with 3 open descriptors and with 3,000.
- **The limit.** At 4,095 open slots an open answers `too_many` (the
  Linux layer: EMFILE). When the frame of a slot cannot be made it is
  `no_memory` (ENOMEM), for a branch, a spawn and `thread_create` too
  (`Descriptors.room`). A call that would make, empty or take what the
  handle is to name asks for the slot first: `node_open` and open with
  the create or truncate flag make and empty no file, an accept leaves
  the connection queued. `handle_duplicate_at`, dup2 and F_DUPFD reach
  every slot, and make the frames up to the one they name; F_DUPFD from
  4,095 on is EINVAL.
- **What a branch copies:** the slots up to the parent's `top`, each
  with its generation, into frames of its own. `Process.forkFrom` does
  it before anything else of the child is made, and the branch answers
  `no_memory` when a frame cannot be made (`Scheduler.discard` closes
  what was copied). **What a spawn passes:** at most 16 handles into
  the slots 0 to 15 (`SPAWN_HANDLES`): no frame.
- **(P).** A process that never has more than 64 descriptors has no
  frame and takes the record's paths, which are what they were (`get`'s
  is one compare shorter; `descriptorOf` looks its slot up once instead
  of twice). The native and objects tools, which filled the table of
  255, do the same work as before (handles up to slot 255), so
  `tools/check_brix_passes.sh`'s workload is what it was recorded with;
  what a full table answers is `tools/check_brix_handles.sh`'s now.
  Measured on the merged tree (ebc6634bf with the review's fixes):
  `tools/check_brix_costs.sh` passes, every figure at or below its
  bound (the least with one region: umask 1,999, a branch 319,343, a
  spawn 100,648, a spawn that runs 395,946, a file's read 3,320
  instructions). At K6's own tip, before the merge, they were 1,984,
  315,638, 98,693, 393,887 and 3,264; step 18 measured K6's base
  (988ffb08b) at 1,984, 316,077, 99,013, 394,535 and 3,437: by these
  K6 made none of them dearer.
  **`tools/check_brix_passes.sh` fails** on the merged tree, on five
  figures: `-smp 1` a call 4,625 (bound 3,631), a fault 8,972 (8,811),
  an interrupt 11,536 (10,277); `-smp 4` a call 8,056 (7,387), a fault
  9,554 (9,386). Every count of passes, entries and nested holds is
  within its bound. The calls are not K6's doing: step 18's run at
  988ffb08b, before K6, has 5,361 for the `-smp 1` call. That is 1,441
  million cycles over the record in the workload's 816,191 calls, about
  what unpacking the programs takes: since 03224db5a (after the
  record's 80af14b30) the image's programs are packed, and a program was
  unpacked inside the call that started it. The workload starts the 73
  packed coreutils programs, 25,145,376 bytes; unpacking one of them
  (`true`, 293,592 bytes, `chunks.unpack` on the host, its instructions
  counted one by one) takes 17,180,539 instructions, 58.5 a byte, so
  1,471 million for all. What the fault and the interrupt have more is
  not taken apart (6 million cycles in all; K6 changes nothing on
  either's way). c43788899 (merged since) unpacks a start's chunks
  without the kernel held, which should take the calls down again; the
  check has not run on a tree with it. No bound was raised and nothing
  was recorded: a record of (P) is the owner's.
- **Outside the kernel** a handle is taken apart in one place,
  `std.os.brix.slotOf` (`brix.SLOTS` = 4,095): std's host layer
  (`host.brixos.mlx`), the shell's (`projects/shell/host.brixos.mlx`),
  mlxlibc (`sys_calls.brixos.mlx`) and `tests/threads/files_threads.mlx`
  use it. std keeps the handles and directory places of its first 64
  descriptors where they were (zero data: no page more) and those of
  the descriptors beyond in a mapping of 48 KiB made when one of them
  is first used. mlxlibc's bit sets cover 4,096 descriptors; its dup2
  is one `handle_duplicate_at` whatever lies between the two
  descriptors, and its F_DUPFD holds the copies below the descriptor
  asked for (a bit each) until one is not, however many there are (64
  at the most before, and then a wrong answer); its poll looks at up to
  4,095 items and its select at every descriptor of its sets, more than
  one `wait` takes in lots of 64 (looked at in turn, a wait of 10 ms on
  one lot at a time while none is ready; it took the first 64 and left
  the rest unanswered); `close_range` goes as far as the program has
  descriptors, those it began with included (`host.descriptorsEnd`);
  getrlimit's RLIMIT_NOFILE and sysconf's `_SC_OPEN_MAX` say 4,095
  (they said no limit for every resource: the library's prlimit64 read
  the resource from the argument that names the process).
- **Checked by** `tools/check_brix_handles.sh` (in
  `tools/brix_checks.expected`): `projects/brix/tools/handles` keeps a
  model of the table and asks of every handle that its slot is the
  lowest closed one. Handles until `too_many`, and every way to a new
  handle then; the table closed from the lowest slot up, from the
  highest down, every second slot and in a random order with opens in
  between; one slot through all 1,048,575 generations; a branch with
  900 handles and closed slots among them, and children of a table
  with every frame (the machine's free memory is what it was after
  them); a spawn with sixteen handles from all over the table; waits
  of 64 items over 488 handles beyond the record's slots; the Linux
  layer's open, dup, dup2, dup3, F_DUPFD, pipe2, poll, fstat and close
  up to descriptor 4,094; std's files beyond its first 64 descriptors;
  20,000 of those calls in a random order; four threads at the table at
  once, branches while they are, children that end while they are;
  handles sent over a channel, also into a table that is full; what a
  call without a slot must not have made or taken; another program in
  the place of one with 902 handles; the machine's memory used up, and
  a branch that runs out at each of the table's frames. The table by
  itself, against a model and with memory that runs out where the test
  wants it, is `tests/740_kernel_handle_table_runtime.mlx`, on the
  host. mlxlibc's descriptors beyond 64 are
  `tests/threads/libc_descriptors_brixos.c` in
  `tools/check_brix_libc.sh` (500 opens, pipe2's O_NONBLOCK there, dup2
  to descriptor 3000 and past the table, F_DUPFD from 700,
  RLIMIT_NOFILE and `_SC_OPEN_MAX`, close_range, poll of 100 and select
  of 99 descriptors, closed descriptors, a program given descriptor
  3000 by execve).
- **Reviewed on the merged tree** (2026-12-22). Found and fixed, a
  test with each: an open with the create or truncate flag made or
  emptied the file, and an accept took the connection, before they found
  the table full (the program could not see either afterwards);
  `thread_create` said `too_many` where memory was out; F_DUPFD from
  4,095 on said EMFILE; mlxlibc's poll and select looked at the first 64
  descriptors only; and the kernel took no archive of the packed form
  `brix-image` writes. **Ran on QEMU and passed:** `check_brix.sh`, on
  the tree merged with wt-integ at 5edd3f736; `check_brix_threads.sh`
  and `check_brix_costs.sh`, on ebc6634bf with the fixes; there too the
  handles tool, its older cases at 1 processor, the new ones at 1 and 4
  (at 2 all of these but `messages` and `replace`), but for the last
  part of `memory`; and the extended `libc_descriptors_brixos.c` at 1, 2
  and 4.
  **Did not run, and must before the step is closed** (QEMU was switched
  off on the machine, on the owner's word): `check_brix_handles.sh` as a
  whole in its present form (its one full run, at 1 processor, failed in
  `memory` alone, for the tool's own pages and the order of its cases;
  the branches that are refused and the one that is made after them were
  written again since and have only been compiled);
  `check_brix_libc.sh` with the review's library (it stopped at the
  non-blocking pipe that a3397ff0b has put right, before the
  descriptors' test); `check_brix_costs.sh` and `check_brix_passes.sh`
  on the tree with c43788899 and step 18.
- **Not changed, and open** (6.1): one `wait` takes 64 items
  (`wait.HandleWait.MAX`, in the thread record); the tables behind the
  handles are what they were (32 streams, 32 channels, 32 timers,
  4,096 memory objects in the whole system, which two processes can
  hold between them now).

**What can run side by side.** Steps 1 and 2 first. Then three lines
that do not wait for each other: the kernel (4, 5, 7, 11 to 13), std
(6 beside 4 and 5; 8 once 3 and 7 are in), the compiler (3, 9, and 14
to 17: L0 needs only the tools). K3 beside L0 to L4. K2c and K2d block
nothing before pools are measured at many processors. After step 26,
K5b (27), L12a (28) and O1 (29) do not wait for each other.

**What exists after which step.**

| After | The system has | Promised to safe code |
|---|---|---|
| 2 | the numbers of HEAD and the three checks | — |
| 8 (with 3 to 7) | native kernel threads, raw threads, an arena per thread, real locks in std; crash reports name the thread, the profiler samples every thread | nothing yet: raw threads are `unsafe` territory |
| 11 | thread-local variables; C and C++ threads (WebKit's); affinity, names, times and a list of any process's threads | the same |
| 13 (phase A closed, 2026-12-16) | a ready queue and counts: passes that do not visit every thread, and none a thread parked on a word; placed addresses handed out again in a process that has had a second thread | the same |
| 19 | owners, borrows, the classes, typed locks | ownership (no copy, one drop); no concurrency in safe code yet |
| 21 | tasks and `parallel_*` that run serially | the capture and class rules for tasks; nothing runs concurrently |
| 22 | Safe Threads | the guarantee of section 2 for Safe Threads (R5 is an error for them from this step) |
| 25 | R5 strict for tasks, the deadlock rules; Nebula's loops written | every rule in force, tasks still serial |
| 26 | Smart Tasks in parallel, spread by load. **Passes only if** Nebula's 4096 x 4096 blur on the Linux host is at least 3 times the serial run with 4 workers and at most 5% slower with one (decision 5.14) | the same guarantee, concurrent |
| 27 | waits and wakes on words, yields and the switches they make off the one kernel lock; a wait on a pipe, a socket or a channel made ready by its object; with PCID a flush keeps other spaces' translations and drops a range, and a wide one is one interrupt | the same |
| 29 | **the first version**: tasks may read their parent's owned data; the Thread Inspector | the same |
| 33 | priorities, energy, topology, the pools' budget, NUMA-local memory | the same |
| 34 | foreign Linux binaries with threads | nothing (adapters) |

Nothing safe runs concurrently before the rule that forbids its races:
Safe Threads exist from step 22 under strict R5, and the pool waits for
L7 and L8.

### 4.2 Phase A in detail (steps 1 to 13)

#### Step 1. K0b: the kernel's counters, and the numbers of HEAD

Nothing changes but what the kernel counts. Without this step "not
above the build before" has no build before to read: `counters.mlx` at
HEAD counts page faults, system calls, switches and device interrupts,
and nothing about passes or the lock.

- **Delivers.**
  1. `Counters` gains, a word each: passes and entries visited **for
     each kind of pass** (`scan`, `runnableBeyond`, `nearestDeadline`,
     `anyToTell`, `noteQuiet`), the entries of the lookups a pass makes
     for a blocked process (`canGo`'s `find`, `child`, `changed`,
     `hasChild`, `groupLives`) counted as the pass's; cycles the kernel
     lock was held, **by
     cause** (system calls, faults, interrupts), read at `take` and at
     `unlock`; lock takes by quiet ticks (`smp.quietTick`); and **user
     cycles**: the clock at each return to user mode and at the next
     kernel entry, summed for the system and kept per process (per
     thread from K1).
  2. `system_info` (call 52) hands them out. **No word moves** (as
     built; the plan had the fixed part grow): words 0 to 16 and the
     processors' times (17 to 272, room for 256) stay, the counters are
     words 273 to 297, a buffer of 273 words or fewer gets the answer of
     before, and the kernel and the binding each check at compile time
     that 17 and their room for processors end at 273. So the kernel
     (`native/system.mlx`), the binding
     (`std/bootstrap/os/brix.mlx`: `SystemInfo`), the spec and
     `projects/brix/tools/sysinfo/report.mlx` change together; `sysinfo`
     prints a line a counter.
  3. `tools/check_brix_passes.sh` ((P), 4.0), run **five times at
     `-smp 1` and five at `-smp 4`** on HEAD, at five phases; the
     medians and the ranges are committed (`tools/brix_passes.expected`),
     and each bound is the median and 1%.
  4. `tools/check_brix_all.sh`: every `tools/check_brix*.sh` once, the
     list of those that pass on HEAD committed
     (`tools/brix_checks.expected`).
- **Files.** `projects/brix/kernel/counters.mlx`, `scheduler.mlx` (the
  five passes), `smp.mlx` (`take`, `unlock`, `quietTick`), `trap.mlx`
  (`brix_trap`: the two clock reads, the cause), `process.mlx` (the
  per-process word), `main.mlx` (the start's hold, the first process's
  clock), `native/system.mlx`; `projects/brix/image/blob.mlx` (the
  operation chain); `std/bootstrap/os/brix.mlx`;
  `spec/04-stdlib/os/brix.xml`; `projects/brix/tools/sysinfo/main.mlx`,
  `report.mlx`, `projects/brix/tools/native/main.mlx`,
  `tools/smp-spin/main.mlx`; `tools/check_brix.sh`,
  `tools/check_brix_smp.sh`; the two scripts and their two files.
- **Tests.** Every existing brix check as before; the two new scripts
  pass on their own numbers; the user-cycle count of a fixed program
  is **the same number in five runs** under `-smp 1 -icount shift=0`
  (if it is not, the spread found becomes (S)'s bound and is reported
  to the owner with decision 5.1). As built: the same in every run of
  one phase, under any load, once the workload starts with the boot,
  `sleep=off` and no device answers in the host's time; across (P)'s
  five phases `floats`' 950,274,668 moves by 42.
- **A single-threaded program sees**: at every kernel entry two clock
  reads, the counters' adds, and the counting of each pass's rounds; a
  boot blob whose operation chain takes the clock and processor-id
  operations first; a larger kernel. The plan guessed about 50 cycles
  an entry on a real processor. Measured under `-icount shift=0`
  (instructions, from f5a157fd3 to the branch, a probe of 100,000
  calls, 256 faults of 16 pages and the ticks of 4 x 10^7 rounds in
  user mode):

  | | `-smp 1` | `-smp 4` |
  |---|---|---|
  | `clock_read` call | 2,219 to 2,383 (+164, +7.4%; the loop's 13 included) | 7,529 to 7,914 (+385, +5.1%) |
  | Linux `getpid` | +192 | +413 |
  | wait, deadline 0 | +188 | +409 |
  | a fault | +207 | +372 |
  | a tick | +386 | +514 |
  | the boot to the first program | 27,643,993 to 28,102,077 (+1.66%) | 45,969,924 to 46,144,593 (+0.38%) |

  At `-smp 4` every entry also ends with the two passes that run there
  (4.0), and their counting is in the figure. The boot blob's reorder
  makes a `clock_read` call 50 instructions cheaper (f5a157fd3's
  kernel on the new blob: 2,169) and each blob operation that came
  before those two 4 more (two tests more before it: the port output
  and input operations, `inw` 2, those after the processor id's old
  place none): alone it makes the boot 393,446 instructions longer
  (+1.42%), the counters alone 72,248 (+0.26%). The first version took
  2,623 a call (+404); less bookkeeping in `brix_trap` and `smp`, and
  the reorder, brought it to 2,383. The kernel's code grew 4,320
  bytes, its data 35,024 (32,768 of them the processors' user clocks,
  two cache lines each for 256), the boot image 40,960. Not measured on
  a real processor.
  This is the cost of measuring and of Observatory's "the lock limits
  this program"; it is part of decision 5.1.
- **Programs that change** (what (Is) of f5a157fd3 and the branch finds,
  with the list of 4.0): the kernel, `brix-image` (the blob's operation
  chain), `sysinfo`, the native test tool, `smp-spin`, and `logserve`
  and `tests/461_logserve_runtime`, which import `sysinfo/report.mlx`
  and call only part of it: mlx4 keeps the string literals of the
  functions it leaves out, so those two gain the new literals (310
  bytes) and nothing they run. With step 2: `mlx-profile` and the new
  `tests/threads/` programs (not in the list: they are its measures).
- Medium.

#### Step 2. M0: the measuring tools

- **Delivers.** `tools/check_threads_identity.sh` with its modes (Ic)
  and (Is) and its list (4.0); `tools/check_single_thread_speed.sh`;
  `tests/threads/single_speed.mlx` (2,000 allocations and frees in
  each size class, 200 of a block above 32 KiB, 2,000 lock and once
  passes, 200 turns, 200 small file reads and their opens and closes,
  200 passes of sql's mutex, 2,000 waiting calls that return at once,
  200 tiny-page blocks whose page is kept and 200 whose page goes back,
  200 heaps of their own each carved a slab's worth of fresh 32 KiB
  blocks (the heap's path for a block no free list holds, which the
  large workloads barely take), 2,000 clock reads of `std.time`: not
  the million instructions this plan first said but 3.4 x 10^8 user
  cycles on brixOS, 339,360,229 in tools/single_thread_speed.expected,
  printed operation by operation); `mlx-profile --count PROGRAM` (single-step
  under ptrace, or the processor's counter where the host has one).
  On brixOS the script reads step 1's system-wide word of user cycles
  with `sysinfo` before and after a workload, at `-smp 1` with nothing
  else running (`process_list`'s 64-byte record has no free word; a
  thread's own figure comes with step 11). Each is run on HEAD and its
  numbers committed.
- **Files.** The two scripts; `tests/threads/single_speed.mlx`,
  `known_count.mlx` (mlx-profile's own check); `tools/profile/main.mlx`,
  `README.md`.
- **Tests.** (Ic) with the same compiler twice and (Is) with the same
  tree twice report identity for the whole list; (Is) reports identity
  for a tree with one blank line added and a difference for one with a
  changed constant; (S) run twice on HEAD gives the same counts. The
  host half of (S) single-steps its 34 operations in four to five
  minutes (248 s and 274 s beside a (P) run), a brixOS run takes about
  two after its builds.
- Small. Changes `mlx-profile` (its `--count`) and adds the
  `tests/threads/` programs; no other program.

#### Step 3. C0: the arena builtins and the frame probe

- **Delivers.** `@arena() -> (usize, usize)` (r14, r15; on aarch64 the
  global arena's base and end); `@arenaSwitch(base, end)` (sets them;
  an optimizer barrier; a function that contains it is never inlined
  and a call is never removed as redundant; on aarch64 MLX-E9001 until
  L11); `@pause()` (x86 `pause`, aarch64 `yield`); `@cycles()` (rdtsc;
  aarch64 `mrs cntvct_el0`); the probe that touches every page of a
  frame above 32 KiB on entry, top down, in programs in which an
  `@arenaSwitch` is left once unreachable code is removed (functions
  never called, code after a return); the option `mlx4 --report=frames [NAME...]` (mlx4 has
  no `--report` option today). No rule, no check.
- **Files** (`compiler/selfhost/`; the first seven are where
  `@spawnThread` and `@threadPointer` are handled today):
  `sema/builtins/kind.mlx`, `registry.mlx`, `analyze.mlx`,
  `atomic_arguments.mlx`, `sema/declarations.mlx`, `ir/lir.mlx`
  (opcodes), `ir/lower.mlx` (beside `lowerSpawnThread`); `ir/escape.mlx`,
  `ir/optimize.mlx` and `ir/inline.mlx` (the barrier),
  `ir/function_dce.mlx` (the probe's gate is read after it); `backend/x86_64/codegen/memory.mlx` (beside
  `emitArenaAllocation`), `emitter.mlx` (the probe in the prologue);
  **`backend/aarch64/codegen/memory.mlx` and `backend/aarch64/encoder.mlx`**
  (the three lowerings; the aarch64 backend answers false for an
  opcode it does not know); `driver/options.mlx` and
  `driver/pipeline.mlx` (`--report`); `spec/00-language/atomics-tls.xml`;
  `tools/ensure_compiler.sh` (probe `switches_arenas`).
- **Tests.** Runs (exit 13): `threads/arena_switch_runtime.mlx` (map a
  second arena, switch, allocate, switch back: the first arena's fill
  is unchanged), `threads/cycles_pause_runtime.mlx`, and
  **`threads/builtins_aarch64_runtime.mlx`** (`@arena`, `@pause`,
  `@cycles` built `--target=aarch64-linux`, run under
  `tools/aarch64_linux_emulator.py`); refused there:
  `threads/arena_switch_aarch64.mlx` (E9001). Runs on Linux now and on
  brixOS with step 8: `threads/stack_hole_runtime.mlx` (a thread over a
  64 KiB hole recurses until it faults; a 160 KiB frame entered at the
  stack's last page; the mapping below is unchanged). On Linux a clone
  child has no alternate signal stack (`std/src/crash_os.mlx` sets one
  for the installing thread only), so the fixture installs its own.
  Report: `--report=frames` on Nebula lists the functions above 32 KiB
  (15 as built, the largest 119,200 bytes; the 30 first counted were an
  older compiler's binary).
  The Android packages build (4.0's base set from here on).
- **A single-threaded program sees** nothing: (Ic).
- Medium (two backends, the option).
- **As built.**
  - **Opcodes.** `arena_read`, `arena_switch`, `pause` and `cycles` are
    the LIR opcodes (`ir/lir.mlx`). x86_64 (`codegen/memory.mlx`) reads
    and sets r14 and r15; `pause` is `F3 90`; `rdtsc` is followed by
    `shl rdx, 32; or rax, rdx`. On aarch64, `@arena` calls
    `__mlx_arena_alloc` with 0, so the arena is mapped on first use,
    then reads `__mlx_arena_base`, and the end is the base plus
    1,073,741,832 (`codegen/runtime.mlx`). `@pause` is `yield` and
    `@cycles` is `mrs xN, cntvct_el0` (`encoder.mlx`).
    `encoder_check.mlx` has three cases more, and
    `tools/check_aarch64_encoder.py` gives 139 of 139. `@arenaSwitch`
    for aarch64 is MLX-E9001 at the builtin: "@arenaSwitch has no
    lowering on aarch64: every thread there allocates from the one
    global arena" (`driver/pipeline.mlx`; documented in
    `docs/reference/diagnostics-selfhost.md`).
  - **Where they sit.** The new `Kind`s come after every other one.
    `arena_switch` and `pause` are opcodes 58 and 59, after
    `clone_thread`. The readers of the processor's state
    (`thread_pointer`, `frame_address`, `arena_read`, `cycles`) come
    after mlx-cc's four, at 65 to 68. The reason is the bit masks. A
    chain `x == A || x == B ...` of three or more constants below 128
    is one bit mask (`lower.mlx`, `lowerMembership`), and it needs a
    second mask once one constant is 64 or more. The chains that run
    for every instruction and name `arena_switch` or `pause` keep one
    mask: `optimize.mlx`'s `isBarrier`, `operands.mlx`'s
    `isBinaryValue` and the x86_64 state's `takesSlot`. The readers are
    named only by `escape.mlx`'s two chains, whose answers are kept per
    opcode: by `escape.mlx`, and now by `registers.mlx`'s `scoreSlots`
    too (see (S) below). Each backend emits the four in
    `emitArenaPauseCycles` (`codegen/memory.mlx`). It is the last
    dispatcher `Emitter.emitInstruction` asks, so no other instruction
    pays for its match. In `lowerBuiltin`, the three without arguments
    are tried only for a builtin call without arguments, and
    `@arenaSwitch` is tried last.
  - **Barrier properties.** Each was taken out of a compiler built for
    the purpose, and the fixtures were built with it at -O2 on Linux:
    - *Never inlined*: `inline.mlx`'s `expressionCost` answers
      `ast.NONE` (no cost it can count) for a call of the builtin, so a
      body that contains one is never a candidate. A builtin name is
      looked up only when it has the 11 letters of `arenaSwitch`, in the
      source of the module `inspect` is asking about. That module is
      kept in two module variables for the walk, so no node's call
      carries another argument. Without the test no fixture's result
      changes (an earlier draft of this entry said `arena_switch_runtime`
      exits 16; the export guard, `Loader.parsedArenaSwitch`, keeps
      exports out since the first round, and a function that is not an
      export does the same switch inlined or not). What shows it is
      `mlx4 -O3 --report=frames enter main
      tests/threads/arena_switch_inline.mlx`: `enter` is named, a
      function of its own, and inlined without the test (second round,
      below).
    - *Never removed*: `arena_switch` is not in `isPure`. Without that,
      it exits 3: the switch is dropped as unused, and `@arena()` reads
      the first arena.
    - *No load forwarded across it*: `isBarrier`. No program was found
      whose result is wrong without it. Every arena allocation between
      two loads stores to the new cell, and that store already ends
      `forwardLoads`' epoch. A const aggregate whose address is kept is
      moved into the frame. The metric "local loads forwarded" of
      `arena_switch_runtime` is 9 without the barrier and 8 with it. So
      the barrier is kept for what the optimizer cannot see (an
      allocation without a store, which a later pass could make) and is
      not shown by a wrong result.
    - In `escape`, its arguments escape (`KIND_UNKNOWN`), and `arena_read`,
      `pause` and `cycles` are inert.
  - **Frame probe.**
    - *Which programs*: the gate is `Lir.switchesArenas`. The lowering
      sets it when it makes an `arena_switch`. Once every pass that
      drops instructions has run (`function_dce.run`, and
      `eliminatePostTerminator`, which makes code after a return dead),
      `optimize.mlx` keeps it only if a function that survived still
      holds a live one (`function_dce.switchesArenas`), so only such a
      program's functions are scanned. mlx4 always runs the
      whole-program passes; mlx-cc's `runLocal` never sets the gate,
      and C has no `@arenaSwitch`. No program of the repository
      switches arenas today, only the fixtures: `stack_hole_runtime`
      has one probed frame, `wide` (163,792 bytes), and
      `arena_switch_runtime` has none above 32 KiB.
    - *Which frames*: those above `FRAME_PROBE_LIMIT`, 32,768 bytes, so
      eight whole pages at least.
    - *Order*: top down, in the prologue after `push rbp; mov rbp, rsp`
      and before the callee-saved registers are stored. The code is
      `mov r11, rsp; sub r11, pages * 4096`, then
      `sub rsp, 4096; or qword [rsp], 0; cmp rsp, r11; jne` for each
      whole page, then `sub rsp, rest; or qword [rsp], 0`. r11 carries
      no argument on entry. rsp is never more than a page below memory
      already touched.
    - *Cost*: 4 instructions a page, plus 2 and 2 for the rest, and 32
      bytes of code more than the plain `sub` per probed function.
      `wide` runs 160 instructions and 40 touches a call.
    - *Without the probe*, `stack_hole_runtime` exits 11: the call
      `wide` makes first runs at the frame's bottom, 96 KiB past the
      hole, inside the pattern.
    - `stack_hole_runtime` handles its fault in an `export fn`, on an
      alternate stack it installs per thread. It records `si_addr` and
      ends the thread; std.crash's report is not used, because it sets
      the alternate stack for the installing thread only.
  - **`--report=frames [NAME...]`.** The names come right after the
    option. Each frame is printed as its size and `path:line:name`,
    from `object/symbol_table.functionName`, and `probed on entry` after
    it when its prologue probes it (a plugin export's frame counts its
    stack arena, and is marked when the arena is probed). The last line
    gives the count and how many of them are probed, or that none can
    be (no `@arenaSwitch` left). Without `-o` nothing is written. For
    another target, or another `--report=`, the compiler exits 2 and
    says why.
    - On Nebula it lists **15** functions above 32 KiB, not 30. The
      largest is 119,200 bytes (`std/src/flate/inflate.mlx:684:run`),
      and two are above 64 KiB. The run takes 3.6 s, and
      `--target=x86_64-brixos` gives the same 15. A Nebula built by the
      base compiler agrees: objdump finds 15 `sub $imm, %rsp` above
      32,768.
    - The 30 (four above 64 KiB, the largest 148,816) are those of the
      `mlx-out/bin/nebula` of 25 November, built by an older compiler:
      objdump on that file gives 30 as well.
    - At -O0 and -O1 the count is 14, at -O3 it is 23. mlx4 itself has
      10, the largest 94,272 (`sema/declarations.mlx:expressionWithReturn`).
  - **Bootstrapping.**
    - The closure uses none of the new builtins: the base compiler
      builds it (`tools/check_bootstrap.sh`). Planting `@pause()` in
      `main.mlx`'s `main` in a copy makes the same check fail at step 1
      with "MLX-E3001: unknown builtin `pause`".
    - mlx0's parse of the closure fails with the same 101 errors at
      f1f49e04d and here (fields without commas in
      `std/bootstrap/os/brix.mlx`, and `std/src/diagnostics.mlx:397`).
      It is left as found.
    - `tools/ensure_compiler.sh` has the probe `switches_arenas`. With
      the base compiler installed it rebuilt in three stages, and it
      named the missing feature.
  - **(Ic)**, the base compiler against this one, over the whole list:
    704 items the same, 0 differ (53 refused by both).
  - **(S)**, `tools/check_single_thread_speed.sh`, both halves, run with
    a short TMPDIR because the QEMU socket path needs one:
    - The host's operations are all the same as recorded.
    - On brixOS, `single-speed` is 339,360,229 user cycles, the same.
      `nebula-script` is 3,731,580,902, against the recorded
      3,731,580,522.
    - `mlx4-build` is 4,773,971,380, against the recorded
      4,839,387,081: 1.35% fewer.
    - The step's first build ran `mlx4-build` in 4,900,421,642, 1.26%
      more, and the bound is 0.2%. The base f1f49e04d runs it in
      4,846,221,034.
    - Measured by putting groups of the changed files back to the
      base:
      - the new opcode enum alone cost 3,130,037 cycles (the new
        `lir.mlx` field alone cost 24);
      - `registers.mlx`'s `scoreSlots` asked `escape.opcodeShares` for
        every instruction, without keeping the answer, and that chain
        names `thread_pointer` and `frame_address`;
      - with that answer kept, the backends cost 4.67M cycles more:
        `Emitter.generateBinary` hands every instruction to
        `emitInstruction`, dead ones too, and a dead instruction went
        through every dispatcher, the new last one included.
    - Now `scoreSlots` keeps its answers per opcode, and
      `emitInstruction` returns at once for a dead instruction (the
      kinds, the opcodes and the tests as above). The base with only
      those two changes runs `mlx4-build` in 4,773,568,886. So the
      builtins, the probe and the report cost 402,494 cycles (0.008%),
      and this compiler is 72,249,654 cycles (1.49%) faster than the
      base.
    - The recorded figure was not recorded again here. On the branch
      of steps 3, 4 and 6 it was, with this compiler's sources in the
      fixed input (the entry after step 6).
  - **Tests.** `./mlx build android` builds both packages.
    `tests/run_threads.sh` runs the five fixtures: the runtime ones at
    -O0 and -O2, the aarch64 one in the emulator, and the refused one.
    It also runs the report. Test 153's list of builtins is the whole
    of `Kind` now (it lacked `ceil`, `floor`, `sqrt` and `trunc`, and
    failed with the base compiler). The four new names are last, as
    in `Kind`.
  - **Checks.**
    - `tests/run_std_modules.sh`: all 139 pass.
    - `tests/run_*.sh` with this compiler: all pass but
      `run_wayland`, whose 3 failures are the same with the base
      compiler.
    - `tools/check_brix_all.sh`: every check that passed at the
      recorded commit passes (35 pass, 0 fail, 0 skipped), (P)
      (`check_brix_passes`) among them, each on its first run.
    - `tools/check_script_pipes.sh` on `tests/run_threads.sh` and
      `tools/ensure_compiler.sh`: PASS.
    - `mlx-codemap`: `layers` 0 imports against the rules; `cycles` 39,
      none through a file this step touches. `unresolved` on the
      touched files names three things, each also at the base or not
      code: `options.mlx`'s `brixos`, `declarations.mlx`'s `typeId`,
      and the ordering `acquire` in the fixture's `@atomicLoad`.
  - **The review's first round, settled** (on `threads/a346`; each
    reproduced first, against the compiler of 274bf6c9d):
    - *An export inlined.* At -O2 and -O3 the AST inliner put an export
      into its caller when the export's return expression called a
      function that switches arenas (`expressionCost` sees only the
      export's own body), so the caller lost the export's r14 and r15
      restore: the probe exited 2. Now the parser notes a call of
      `@arenaSwitch` in any module it reads (`Parser.arenaSwitch`, by
      the builtin's name), and `inspect` inlines no export in a program
      that has one (`Loader.parsedArenaSwitch`).
      `arena_switch_export_runtime` (two exports, one switching through
      a function it calls, one through its return expression) exits 13
      at -O0, -O2 and -O3; with 274bf6c9d's compiler it exits 2 at -O2
      and -O3.
    - *A plugin's arena.* A `--plugin` export maps its arena on entry
      and unmapped `r14` on the way out, the arena it had switched to,
      so the one it mapped stayed (python3 called the fixture's export
      and died, 139). In a program that switches arenas, an export of a
      plugin without `--stack-arena` keeps the mapping's base in its
      frame (32 bytes more of frame) and unmaps that
      (`Labels.keepsPluginArena`); others are as before.
      `plugin_arena_switch` loaded by python3's ctypes, 2,000 calls: the
      address space grows by fewer than 64 pages.
    - *A stack arena unprobed.* `--stack-arena` took 64 KiB off the stack
      with one `sub` in a program that switches arenas. Now that frame
      is probed like any frame above `FRAME_PROBE_LIMIT` (16 pages;
      "frames probed on entry: 1"), and `--report=frames` counts the
      arena in the export's frame (66,192 bytes for the fixture's).
    - *E9001 for code that does not survive.* The aarch64 refusal was
      made in the lowering, for an `@arenaSwitch` in a function never
      called or under `if NEVER`. Now it is made after `function_dce`,
      from `Lir.switchesArenas`, at the first switch that survived
      (its module, line and the builtin's name: `lower.arenaSwitchSite`).
      `arena_switch_aarch64_dead` builds for aarch64-linux and exits 13
      in the emulator; `arena_switch_aarch64` is refused as before.
    - *The probe of ensure_compiler.* `switches_arenas` said yes for a
      compiler without the frame probe or the report. Now it builds and
      runs `arena_switch_runtime`, `cycles_pause_runtime`,
      `stack_hole_runtime` and `arena_switch_export_runtime` (each must
      exit 13), builds `arena_switch_aarch64_dead` for aarch64 and needs
      the E9001 refusal of `arena_switch_aarch64`: no for 274bf6c9d's
      compiler and for f1f49e04d's, yes for this one.
    - *Small.* An unknown `--report=` printed an "unresolved backend
      symbol" line besides its error: gone. `@arenaSwitch` took signed
      and narrow integers: its arguments are `usize` (or `u64`) or
      integer literals now ("@arenaSwitch takes the arena's base and its
      end as addresses: usize").
    - *`@cycles`' join unseen.* No check saw `shl rdx, 31`.
      `tests/run_threads.sh` now finds the bytes `0f 31 48 c1 e2 20 48 09
      d0` in `cycles_pause_runtime`'s program; the fixture's comment
      says its run sees a wrong join only when the low word carries.
      With the reviewer's plant (`shl rdx, 31` in `emitCycles`, a
      compiler built with it) the fixture still exits 13 at -O2, and
      `run_threads.sh` fails on that line alone (20 pass, 1 fails).
  - **The review's second round, settled** (each reproduced first,
    against the compiler of 60496418b):
    - *A dead switch kept the gate.* `Lir.switchesArenas` was worked out
      right after `function_dce`, before `eliminatePostTerminator` made
      a switch after a return dead. `return 13` followed by an
      `@arenaSwitch` gave "probed on entry" in the report and, for
      aarch64, MLX-E9001 at `main.mlx:1:1` (no live switch to name);
      the same in an imported module named the importer's 1:1. Now it
      is worked out after the last pass that drops instructions, and
      E9001 is said only when `firstArenaSwitch` finds a live one.
      `arena_switch_aarch64_dead` has a called function with its switch
      after its return: it builds for aarch64-linux (exits 13 in the
      emulator), and its report says "not probed: no @arenaSwitch is
      left". With the old order (a compiler built with it) the report
      line fails.
    - *"Never inlined" unseen.* See *Never inlined* above:
      `arena_switch_inline.mlx` (a non-export `enter` whose body is one
      `return @arenaSwitch(...)`) runs at -O0, -O2 and -O3, and the -O3
      report names `enter`; a compiler without `expressionCost`'s test
      inlines it and `run_threads.sh` fails on that line alone.
    - *The probe of ensure_compiler, again.* `switches_arenas` carried
      one fixture's status to the next (`status` set once), so a
      fixture exiting 0 after one exiting 13 passed: a compiler whose
      `cycles_pause_runtime` exits 0 was taken (shown with a wrapper
      compiler). Each run is judged on its own now, and the probe also
      needs `pause` (f3 90), the probe's loop and aarch64's `yield` in
      the programs' bytes, the report's marks, `enter` not inlined, a
      plugin's stack arena probed, the dead fixture unprobed, and the
      refusals of `arena_switch_refused.mlx`. Eleven compilers built from
      this branch's sources with one fault each (no `pause`, no
      `yield`, no frame probe, a probe step of 16 KiB, no stack-arena
      probe, no report mark, exports inlined, `enter` inlined, the dead
      gate, the switch removable, `-1` taken) are each refused by the
      probe, and each
      fails `run_threads.sh` on its own lines. Not in the probe: the
      barrier's forwarding (no program shows it) and the plugin's
      unmapping (python3, in `run_threads.sh`).
    - *`-1` as an address.* `@arenaSwitch(-1, end)` compiled (the
      literal check took any integer literal). Now a literal argument
      must fit a usize, as in `const x: usize = -1` (MLX-E4001, "`-1`
      does not fit in `usize`"). `0 - 1` as an argument is not refused,
      as it is not as any function's usize argument (`f(0 - 1)`
      compiles with the base compiler too): that is the language's
      rule for call arguments, not this step's.
    - *The report and a stack arena at the limit.* A plugin export whose
      frame and `--stack-arena` were each at most 32 KiB but above it
      together (`--stack-arena=32768`, frame 33,424 bytes) was entered
      with one `sub`, while the report said "probed on entry". Now the
      arena is probed when the frame and the arena together are above
      the limit and the frame is not probed already, each line of the
      report says whether that frame is, and the last line counts them
      ("1 of them probed on entry"). `run_threads.sh` builds the
      fixture with `--stack-arena` and `--stack-arena=32768`.
    - *Arity.* `@arenaSwitch(base)` said only "expression type could not
      be resolved". Now each builtin with a wrong number of arguments
      says "@arenaSwitch takes 2 arguments, not 1" (or "at least N",
      "A to B"). `comptime @cycles()` compiles as `comptime` of any
      run-time call does with the base compiler (`comptime f()`,
      `comptime @threadPointer()`): the language's rule, not this
      step's.
    - *Bytes.* `run_threads.sh` now finds `pause` (f3 90) in
      `cycles_pause_runtime`'s program, `yield` (d503203f) in the
      aarch64 one, and the probe's loop in `stack_hole_runtime`'s, each
      at a byte's start.
    - *The export guard is parser-wide* (any module that names the
      builtin, used or not): left to step 8, whose std modules are the
      first to switch arenas (step 8's open points).

#### Step 4. K1: the thread record, one thread per process

A refactor with no change of behaviour, and a large one: it rewrites
every pass of `scheduler.mlx`. `Process` keeps what a program *has*
(space, regions, descriptors, roles, identity, events); a new `Thread`
gets what it *does*.

```mlx
// projects/brix/kernel/thread.mlx (new)
pub const ThreadState = enum(u8) { free, ready, running, blocked, stopped, ended }
pub const Brief = struct {        // 16 bytes: all that the scheduler's passes read
    state: ThreadState
    waiting: wait.WaitKind
    flags: u8                     // HELD 1: not to run before its flush wait is over (K2)
    reserved: u8
    process: u16                  // index in Scheduler.processes
    reserved2: u16
    deadline: u64                 // its wait's; 0: none
}
pub const Thread = struct {
    id: u32                       // (slot + 1) | generation << 12
    waitingFor: wait.Wait         // these ten move out of Process, meaning unchanged
    waitItems: [wait.HandleWait.MAX]wait.HandleWait
    waitCount: usize
    timedOut: bool
    inCall: bool
    context: Frame
    sse: [Sse.SIZE]u8
    fsBase: usize
    lastCpu: usize
    cpuTime: usize
    userCycles: usize             // step 1's count, now a thread's
    // K2 adds: the word wait (key, address, expected, bucket links), outcome, flush {N, T},
    //          exitWord, exitUnmap, value.   K3: alert, lent level.   K4a, K4b: priority, affinity,
    //          domain, energy, name, accounting, counted.   (RT 1.1 has the whole record.)
}
```

`Process` loses those fields and its `running`/`blocked` states
(`ProcessState { free, alive, stopped, zombie }`), and gains
`threadCount`, `mainThread`, `eventThread`, `upcallThread`. Records and
briefs are made once in contiguous frames where `Scheduler.make` makes
the process table. **The bounds** (decision 5.2): 256 threads and 15
more a further processor; a process at most max(256, 2 x processors +
64) and never more than half the table; and as many slots as the
process table has entries are kept for the first thread of a process,
so that a full thread table never stops `process_spawn`. A process's
first thread takes its process's slot when that is free, else the
lowest free slot; any other thread takes the lowest free slot (the
review's first round); the scheduler keeps `top`. A brief marks a
process's first thread (`Brief.FIRST`), so a thread let go gives back
what it counted (second round).

- **Order of the edits** (the kernel builds and boots after each; (P)
  after each):
  1. `thread.mlx` and the two tables in `Scheduler.make`; nothing reads
     them. `Scheduler.eachProcessor()`, which `main.mlx` hands to
     `smp.start` and `layout.Memory.othersFor` budgets a further
     processor with, now counts 15 thread records and briefs beside
     its two process records.
  2. `create`, `fork`, `createShell` make a process and its first
     thread; `shell.start`'s `freeAllButRunning` and `makeCurrent`
     take both. **From this edit `Scheduler.current` holds the thread
     slot**, `running()` answers `&processes[briefs[current].process]`
     and `runningThread()` the thread. The two tables' slots are never
     assumed equal (a zombie holds a process slot and no thread): until
     edit 4, `scan` still walks process slots, starts from
     `briefs[current].process`, and its result `p` is entered as
     `p.mainThread`.
  3. Move the fields a group at a time, each with
     `mlx-codemap refs Process.FIELD` before and `unresolved` after:
     the wait state (`waitingFor`, `waitItems`, `waitCount`,
     `timedOut`: `scheduler.mlx`, `native/calls.mlx`,
     `native/objects.mlx`, `linux/system.mlx`), the flow (`context`,
     `sse`, `fsBase`: `scheduler.mlx`, `native/processes.mlx`,
     `native/calls.mlx`, `linux/system.mlx`), `inCall` (`trap.mlx`: six
     uses in `deliver`, `deliverNative`, `deliverLinux`), `lastCpu`,
     `cpuTime` and step 1's user cycles.
  4. Split `state` (44 uses in `scheduler.mlx`, 10 in
     `native/processes.mlx`); `scan`, `runnableBeyond`,
     `nearestDeadline`, `anyToTell` and `noteQuiet` go over
     `briefs[0 .. top)` and open a record only for a blocked thread
     whose wait they poll; `canGo`, `suspend`, `preempt`, `switchTo`,
     `charge` take the thread.
  5. `linux/threads.mlx` (new): the Linux view of a thread (signal
     mask, pending set, alternate stack) leaves `linux/signals.mlx`.
- **Files.** `projects/brix/kernel/`: `thread.mlx` (new), `process.mlx`,
  `scheduler.mlx`, `trap.mlx`, `events.mlx`, `main.mlx`, `shell.mlx`,
  `counters.mlx`, `native/calls.mlx`, `native/objects.mlx`,
  `native/processes.mlx`, `native/system.mlx`, `linux/system.mlx`,
  `linux/signals.mlx`, `linux/threads.mlx` (new); 15 files. As built:
  13 files (`smp.mlx` for a comment); `main.mlx`, `shell.mlx` and
  `native/system.mlx` are not edited, their code changes only through
  the fields that moved (`filecalls.mlx`'s `open` reads its field at
  0xaf0 where it read 0x1000).
- **Tests.** The checks of `tools/brix_checks.expected` unchanged,
  among them `check_brix.sh` (one processor), `check_brix_smp.sh` (4),
  `check_brix_smp_many.sh` (8, 16, 65 and more); (P) against step 1's
  numbers at `-smp 1` and `-smp 4`: entries visited a pass, by kind,
  not above the recorded median and 1% (they should fall: a brief is 16
  bytes where a pass touched a whole `Process`).
- **A single-threaded program sees** nothing: one more index in
  `running()`; (P). As built: 48 instructions more a system call at
  `-smp 1` (4,089 to 4,137 in (P), +1.2%) and 45 more a fault, 461 fewer
  a call at `-smp 4`; the user cycles of `floats` as before (below).
  After the review's first round 31 more a call (4,120, under step 1's
  bound) and 15 more a fault, on the branch of steps 3, 4 and 6 (the
  settle, below). And a machine whose memory bounds its processors runs
  fewer: `eachProcessor()` budgets 15 thread records, briefs and Linux
  views beside two process records a further processor, so 128
  processors listed on 144 MiB run 54, not 57 ("smp: memory for 53 more
  processors only"; `check_brix_smp_many.sh` prints it). Whether a
  further processor should be budgeted all 15 slots before step 7 uses
  them is left to step 7.
- **As built** (branch `threads/k1`, a commit an edit: 2fee81be9,
  3cf07dd9f, 8f71bcc00, 6df51bc04, 3d19120c9), as above, with these
  settled on the way:
  - `upcallThread` is the process's `Events.upcallThread`, beside the
    upcall's own state, not a field of `Process`; `mainThread`,
    `eventThread` and it are thread slots (`u32`, `Threads.NONE` for
    none: a zombie). A zombie holds its process slot and no thread.
  - The frames hold the process records, the thread records, the briefs
    and the Linux views (`linux/threads.mlx`: `LinuxThread`, 48 bytes a
    slot), each from a cache line; `eachProcessor()` counts 15 thread
    records, briefs and views beside two process records.
  - **The bounds** are `Threads.slotsFor`, `perProcessFor` and `kept`
    (the process table's entries: 16 and 2 a further processor). A kernel
    with one thread a process cannot reach them, so a **host model**
    shows them: `tests/threads/thread_table.mlx` builds `thread.mlx` for
    the host and checks the slots at ten counts of processors from 1 to
    257 (4,095 at most: an id's slot field), a process's bound (max(256,
    2 x processors + 64), half the table at most: 128, 150, 576 at 1, 4,
    256 processors),
    the reserve for first threads with the rest full, the lowest free
    slot and `top`, and the ids ((slot + 1) | generation << 12, never 0,
    a repeat in a slot only after 262,144 starts); five planted faults
    each fail it (a reserve of one slot less, no cap at half the table,
    `top` not coming down, a generation that does not move on, a search
    that does not start at the lowest slot). `tools/check_brix_passes.sh`
    runs it first (the review's second round).
  - From edit 2 `current` holds the thread slot; from edit 3 trap.mlx's
    two lookups of an entry take the process and the thread in one call
    (`runningPair`). From edit 4 `scan` goes round the thread slots from
    the processor's current one and answers a thread slot, which
    `switchTo` enters (an order the process slots did not always have:
    `check_brix_session` sees it, the entry after step 6); the five
    passes go over `briefs[0 .. top)` and open a thread's process,
    record and Linux view (`Scheduler.views`) only for the thread of
    their round. `tools/check_brix_passes.sh`'s
    code-graph rule holds that now (each pass reads the briefs at one
    place, as `const b = &self.*.threads.briefs[k]`, and the process
    table, the records and the views only as `processes[b.*.process]`,
    `records[k]` and `views[k]`; the lookups read the process table at
    one place and not the rest; outside `scheduler.mlx` only
    `native/processes.mlx` reads the process table and only `thread.mlx`
    the briefs and records).
  - Edit 5: a signal sent to a process waits in its `eventThread`'s
    view; a zombie has none and the signal is dropped, where it was set
    before in a pending set nothing read again. `Signals` keeps the
    actions, the senders and a fault's signal and address.
  - (P), step 1's record (d20f05e10) and the step's (3d19120c9):

    | | step 1 | step 4 |
    |---|---|---|
    | `-smp 1` scan_entries | 17.18 | 9.27 |
    | `-smp 1` deadline_entries, tell_entries | 16.00, 16.00 | 4.61, 3.93 |
    | `-smp 4` runnable_entries, quiet_entries | 37.18, 37.21 | 20.63, 20.66 |
    | `-smp 1` call_cycles, fault_cycles | 4,089, 9,185 | 4,137, 9,230 |
    | `-smp 1` interrupt_cycles, idle_cycles | 11,036, 6,370 | 10,674, 5,455 |
    | `-smp 4` call_cycles, fault_cycles | 12,749, 15,214 | 12,288, 14,544 |
    | `-smp 1` user_cycles of `floats` | 950,274,668 | 950,274,542 |

    The entries fell where the passes read the briefs up to `top` (edit
    4). The `-smp 1` call moved by edit: +18 (edit 2: the thread slot's
    index in `running()`), +22 (edit 3: the thread handed through the
    way out), -1, +9 (edit 5: the view's lookup on the way out of a
    process whose events are the Linux layer's, less two calls saved
    there); each commit says its moves. The user cycles moved by 126 at
    edit 4, within (P)'s bound: the programs between the two `sysinfo`
    runs see the kernel's timing. On the branch of steps 3, 4 and 6 the
    `-smp 1` call is 4,144 and `floats` 950,273,622: step 6's larger
    std, which the kernel copies inside the call that starts a program
    (the entry after step 6).
  - **The review's first round, settled** (on `threads/a346`):
    - *The round's order.* One thread a process ran in another order
      than the process slots gave before threads, for two reasons, both
      shown by the reviewer's probe: a zombie holds its process slot and
      no thread, so a new process's first thread took a lower thread
      slot than its process's; and when the top came down below a
      processor's current slot, `(from + step) % top` began the round
      at an arbitrary slot. This is what failed `check_brix_session`
      (on 274bf6c9d's tree it passed 2 of 5 and 0 of 4 runs alone in
      the review's two tallies, 2 of 8 in the merged entry's). Now a
      first thread takes its process's slot when it is free
      (`Threads.take`), and a current slot at or past the top begins
      the round at slot 0, as a pass over every slot did (`scan`). The
      reviewer's probe (three children woken at once at `-smp 1`, after
      two zombies and after the top slot's end) gives BAC and ABC now,
      as f1f49e04d's kernel does (274bf6c9d's: ACB and BCA).
      `check_brix_session`: 5 of 5 alone on this tree (load 0.22 to
      0.35; the kernel then held the process index, not yet the
      addresses below), and in `check_brix_all.sh` with them (the
      entry after step 6). 274bf6c9d's
      tree passed 3 of 3 alone in this round: the failure comes and
      goes, so the order is what the probe shows. `thread_table.mlx`
      says the rule (a first thread in its process's slot when free,
      else the lowest free slot); with 274bf6c9d's `thread.mlx` it fails.
    - *The switches.* `switchTo` counted a switch when the thread slot
      changed, so a new process in the slot of the thread the processor
      ran last was not counted (the reviewer's probe: 1 of 100 at -smp
      2). A processor keeps the pid of the process it entered last
      (`enteredPid`), and a switch is a change of it; counters.mlx says
      so, a new process in the slot of one gone included. The probe
      (100 short children at `-smp 2`, reaped after the next fork, then
      before it; two rounds of each): 100, 100, 100, 100 (274bf6c9d's
      kernel: 1, 0, 1, 0; f1f49e04d's, the reviewer's: 100 and 1, which
      missed the second kind too).
    - *The call.* The `-smp 1` system call was 4,144 cycles in (P),
      above step 1's bound (4,130; step 1's 4,089), and passed only
      against the record each edit had written again. `running()` took
      the thread slot and then its brief's process, and each entry's
      `runningPair` indexed two tables. A processor's entry
      (`Scheduler.current`, a `Current`) holds the thread slot, the
      process index and the two records' addresses now (`switchTo` and
      `makeCurrent` set them; the tables do not move): `running()` and
      `runningPair` read the entry and index nothing. (P), recorded
      again, by figure against 274bf6c9d's record:
      - `-smp 1` call_cycles 4,144 to 4,120 and fault_cycles 9,230 to
        9,200, `-smp 4` call_cycles 12,311 to 12,281 and fault_cycles
        14,534 to 14,519: the entry's addresses (with 274bf6c9d's std
        the new kernel gives 4,117 and 9,199 in phase 0, and so it does
        with this round's std but 274bf6c9d's host.brixos; with the
        process index alone 4,139 and 9,221). The 3 more a call of
        4,120 (in every phase) come with this round's host.brixos, with
        15 more calls and 7 more faults a run, not traced call by call:
        its retries make every program larger (the 73 coreutils
        programs by 174,976 bytes in all, 2.4 KB each, from 840 bytes for
        `nproc` to 5,344 for `cp`), and a program's
        start copies its segments inside its system call (`elf.copy`).
      - `-smp 1` scan_entries 9.24 to 9.76: the round's order (a first
        thread in its process's slot can sit above free slots, which the
        passes go over up to `top`; the order alone gave 9.73).
      - `-smp 1` user_cycles of `floats` 950,273,622 to 950,273,646
        (+24): this round's std (with 274bf6c9d's host.brixos
        950,273,632 in phase 0; the retries' first version, which made
        every call through one helper, 950,274,579).
      - The others the same or within the five phases' spread
        (interrupt 10,660 to 10,676, idle 5,455 to 5,456, `-smp 4`
        tick_takes 0 in every phase).
      Every bounded figure is within step 1's bounds again (d20f05e10's
      record, figure by figure): the `-smp 1` call 31 cycles above step
      1's (+0.8%), the fault 15 (+0.2%), the rest at or below.
    - *The record's bounds.* That record, as each before it, still
      wrote every bound as its own median and 1%: the call's 4,162 and
      the fault's 9,292, above step 1's 4,130 and 9,277 (the call's had
      gone to 4,171, 4,179 and 4,186 with the edits' and the merge's
      records), so a later step would have been held against the moved
      numbers, not step 1's (4.0). `check_brix_passes.sh --record` now
      keeps an "up" bound where the file it replaces has a lower one,
      and says so; a raise is the plan's decision, written into the file
      by hand with it. The file has step 1's two bounds back, the rest
      as recorded (2f57c30fd). That record (c8e34c1d3, before the rule)
      raised four bounds against 274bf6c9d's file, and they stay raised:
      `-smp 1` scan_entries 9.33 to 9.86 (the round's order, 9.24 to
      9.76 above), interrupt_cycles 10,767 to 10,783 and idle_cycles
      5,510 to 5,511 (within the five phases' spread), `-smp 4`
      runnable_entries 20.84 to 20.85; each is within step 1's bound
      (scan_entries 17.35).
  - **The review's second round, settled:**
    - *Two numberings that never differ.* With a first thread in its
      process's slot, every thread slot was its process's, so a
      `switchTo` that took `processes[slot]` for the process passed
      every check (the reviewer's plant). `thread.mlx` has `APART`, a
      constant false in every kernel that runs (the kernel is byte for
      byte the one without its line): true, a process's first thread
      takes the highest free slot. `check_brix_passes.sh` builds such a
      kernel from a copy of the kernel's sources and runs its workload
      at phase 0 at `-smp 1` and `-smp 4`, which must give check_brix's
      statuses. The kernel passes (`-smp 1` in 24 s, `-smp 4` in 54 s,
      with `--runs 1`); with the reviewer's `switchTo` plant (the
      process taken as `processes[slot]`) the APART kernel stops at boot
      ("brixOS: page fault (14) at 0xffff800000208c4c (kernel)", "the
      kernel stopped (a fault of its own)") and the check fails there:
      its wait for a line now stops at the kernel's own stop, where it
      waited out its 1,200 s before.
    - *A thread let go as a first.* `leaveEnded` released every ended
      thread as its process's first, so the count of the others never
      came down for one that was not (step 7's threads): the reviewer's
      model took 240 of 300 threads started one after the other.
      `take` marks a first thread in its brief (`Brief.FIRST`) and
      `release(slot)` reads it; `dropThreads` and `leaveEnded` pass no
      flag. `thread_table.mlx` takes and lets go 300 such threads (all
      taken, the count back at 0) and a first thread with another live
      (the count unchanged); with a `release` that never gives the
      count back it fails ("240, not 300"). The reviewer's randomized
      model against a reference: "300 of 300 taken in turn ... others
      counted 0", exit 13.
    - *The test no script ran.* `check_brix_passes.sh` builds
      `thread_table.mlx` for the host first and needs exit 13.
    - *The rule as written.* The file's head, 3.6 #14, the bounds above,
      README.md, STATUS.md and RT 4 say the rule as built (a first
      thread in its process's slot when free, else the lowest free).
    - *144 MiB and 128 processors:* above ("A single-threaded program
      sees"), and README.md's figures (54 run).
    - *The README's sysinfo sample* was f1f49e04d's (18 entries a pass,
      the process table at two processors): taken again on this kernel
      with the same workload at `-smp 2` (a script in the scratch
      directory, after check_brix_smp.sh): scan 47,153 entries in 3,047
      passes (15.5 a pass), nearestDeadline 14,933 (4.9), anyToTell
      6,450 in 1,306 (4.9); the two `floats` gave the host's bits.
- Large.

#### Step 5. K2a: the groundwork that needs no second thread

Each item passes the existing checks alone; none can be observed with
one thread a process.

1. **The loaded set** (`memory.mlx`): `Space.activate` takes the set of
   the space it loads and keeps `Process.loaded: processors.Mask`; its
   six callers change (`Scheduler.fork`, `Scheduler.switchTo` twice,
   `Process.releaseMemory`, `Process.load`, `launch` in
   `native/processes.mlx`). An assertion: a single-threaded process's
   set is its one processor.
2. **`Process.prepare` gets a write flag** and breaks copy-on-write
   itself for a write, so the kernel's writes do not fault.
3. **Fetch once** (RT 1.7): a value the kernel acts on is read from the
   program's memory once, into a local or the processor's kernel arena;
   payload is exempt. The audit list is `mlx-codemap callers
   Process.prepare` (101 sites in 14 files, 54 in the Linux layer) and
   `Process.prepareString`'s 7; first `launch`'s handle list,
   `Process.strings` and `buildStack`, the Linux layer's paths.
   `tools/check_brix_fetch.sh` (new) refuses a `Bytes.pointer(` of a
   call's argument outside the copy helpers.
4. **The fault fix**: `Process.fault` answers true for a page that is
   present and allows the access (today false, which would end the
   process when two threads touch one fresh page).
5. **Regions in single frames** (`process.mlx`: `regionOf`,
   `regionEnd`, `inRegion`, `addRegion`, `removeRange`, `giveBack`):
   leaf frames of 128 sorted records under one directory frame, a
   binary search where a fault scans 256 entries today; never fewer
   than 16,384 regions (Nebula's tile pool alone takes 240). An
   exact-address map inside one anonymous mapping no longer cuts the
   region. **Memory objects** (`memoryobjects.mlx`) the same way: 4,096
   in place of 32, each with a serial number.
6. **The bound in `mmapAt`**, `reserve`, `mapShared`: `no_memory`
   where a mapping would run into the start stack.

- **Files.** `memory.mlx`, `process.mlx`, `memoryobjects.mlx`,
  `bytes.mlx` (copy helpers), `scheduler.mlx`, `trap.mlx`,
  `native/*.mlx` and `linux/*.mlx` (the audit).
- **Tests.** The base set unchanged; a single-process region stress
  (20,000 regions mapped and unmapped at random on a machine whose
  memory was filled and emptied once, 40 memory objects at once) as a
  new tool beside `projects/brix/tools/sysinfo`; (P) within step 1's
  bounds, at `-smp 1` and `-smp 4`.
- **A single-threaded program sees**: a kernel write to a copy-on-write
  page prepared instead of faulting (a read's: only the pages it
  writes); `memory_region` answers a whole mapping; one compare a
  mapping. Measured call by call (`tools/check_brix_costs.sh`, the least
  of 64 under `-icount` at `-smp 1`; 00960717d's kernel, then this
  branch's after review round 1): at one region a one-page map 2,318
  and 2,384 cycles, its unmap 3,038 and 3,211, its first write (a
  fault) 6,950 and 6,681, `memory_region` 3,146 and 2,572, a branch
  340,566 and 341,256, a spawn 110,733 and 109,019, a spawn's run to
  its end 422,497 and 421,505; at 150 regions the unmap 10,637 and
  3,426, `memory_region` 9,851 and 2,692, a fault 13,610 and 6,730, a
  branch 361,334 and 365,536 (its copy of the table); and flat to
  30,000 regions (map 2,384, unmap 3,756, a fault 6,841,
  `memory_region` 2,857; a branch 2,883,010), where the base had no
  room past 254. **Round 2** added what those figures left out (the
  tool's 78 figures, each kernel under the same tool: 00960717d's,
  3bcd219ed's before round 1, 7e42be17b's after it, and this one's): a
  read of 16 bytes from a file into a present page 3,820, 3,656, 3,873
  and 3,883 cycles (round 1's bound on what a read writes, +217; from a
  stream 3,869, 3,728, 3,878 and 3,888), of nothing into 256 fresh pages
  1,259,148, 1,225,846, 66,471 and 8,631, of a file's 16 bytes into 256
  pages shared copy-on-write with a branch 68,705, 2,272,237 (every page
  copied), 38,663 and 18,911; a first write to a fresh 16-page map
  79,474 (the 16 made) and to a page shared copy-on-write 10,516; the
  unmap's median 5,229 at one region (its least is the last record's,
  which moves none; the median is held too since round 2); and among
  the regions, a fixed map into a guard page in the table's middle 3,158
  (median 4,900) at 150 regions on this kernel and 9,514 (11,306) on the
  base, its unmap 3,249 (5,672), and at 32,650 regions, every leaf of
  the directory there, 883,668 (914,922), the kernel held, records
  moved from leaf to leaf; a map at the end after the middle maps had
  split the leaves 1,820,678. With the reads' samples before it a
  fault at 150 regions is 6,840 on round 1's kernel too, and a branch
  57,709 more at every size from 150 on (the tables the samples' fixed
  window needs, made once, which a branch walks). The kernel's text
  0x16b5b2 and 0x16f582 bytes (+16,336; 0x1702b2 after round 2), its
  data 0x521818 and 0x424f40 (-1,034,456: the 32 objects' frame numbers
  gone), its file 7,475,672 and 6,465,768 (6,471,952 after round 2), the
  image `check_brix_costs.sh` builds 1,019,904 bytes smaller (8,855,552
  and 7,835,648 with round 1's cost tool); the kernel's hold of the boot
  up to the first program's start about 265,000 cycles less (31,450,894
  and 31,185,602 by a probe of review round 2, `-icount` at `-smp 1`,
  not run again; the boot lengths given here before came from a setup
  no tool of the tree keeps). The rest: (P), which round 1 recorded
  again (`threads/a59`'s entry): 19 faults more in its workload, where
  a program writes the pages a read left alone, and a system call 6
  cycles fewer at `-smp 1`; round 2 recorded it again for its
  workload's longer objects tool (the same entry), a system call and a
  fault the same at `-smp 1`.
- **As built** (branch `threads/k2a`, on 00960717d; 2026-12-04): a
  commit an item (d193856b0, fa12871af, 78708a67d, 9805e6059,
  337c6727a, b9f8ffe6b) and the clock's (9cfc207a9), with these settled
  on the way (decisions 5.1 to 5.3 unanswered: the plan's
  recommendations taken):
  1. **The loaded set.** `Space.activate`, the one writer of CR3, takes
     the set of the space it loads (none for the boot tables) and moves
     the processor from the set it was in into that one in one call
     (`processors.Mask.move`, its four words written out); it answers
     whether the processor is all the set holds. The assertion is
     `Process.checkLoaded`, called by `Scheduler.switchTo` and by
     `launch` (`native/processes.mlx`) when `activate` loaded the tables
     and found other processors in the set: for a process with one
     thread that is wrong, and the kernel says "brixOS: the loaded set
     ..." once (console and log), makes the set its one processor and
     goes on (nothing reads the set before step 7).
     `check_brix_passes.sh`, `check_brix_smp.sh`,
     `check_brix_smp_many.sh` and `check_brix_regions.sh` fail on the
     line. (Step 27's part (2) took it out: a processor switches without
     the lock now, and the audit of the threads looks at the sets.) A kernel planted to leave a processor in the set it left
     failed `check_brix_smp.sh` with it; one planted never to enter a
     set failed (P). A first form looked at every switch and took 176
     cycles more an interrupt at one phase.
  2. **`prepare`'s write flag.** `prepare(address, length, write)`, each
     page one walk of the tables (`Space.pageEntry`, its four levels
     written out: through `Space.entry` a level was three calls, and
     that form came to a system call of 4,139 cycles, above the bound
     of 4,130). A write to a copy-on-write page copies it first; a page
     that stays read-only to the program is the call's `bad_address`
     (the kinds tool reads into a read-only mapping and gets 9, a line
     of `check_brix.sh`; before, the kernel stopped on a page fault in
     kernel mode). The kernel entries inside a hold fell from 238 to
     0, the workload's faults from 19,028 to 19,019, and `floats`' user
     cycles from 950,267,790 to 950,267,706 (-84, the same in every
     phase; found in review round 1 by a (P) run at each commit). The
     causes, measured in review round 2 with kernels that count each
     kind of fault (the base's and this item's, (P) at `-smp 1`, run
     again here: the same counts): the 238 were each the kernel's own
     write to a copy-on-write page of the program inside a call, an
     entry inside the call's hold and so not among the faults; the 9
     faults fewer are 17 pages of read buffers that `prepare(..., true)`
     now copies first, though the kernel writes none of them, of which
     the program writes 10 later and no longer faults on (the
     program's copy-on-write faults 16,217 to 16,207), and one fault of
     another kind more; and the -84 is where the kernel's code lies, not
     what `floats` does: with one line more in `trap.mlx` in both
     kernels both give 950,267,958. **Round 1** (6aa8e430f):
     a read prepared its whole buffer for a write, so 16 bytes read from
     a pipe into 256 pages shared copy-on-write after a branch copied
     all 256 (the base, by the fault: 1), and a read into more than the
     free frames answered `bad_address`. `Process.prepareRead(address,
     length, written)` checks each page as `prepare(..., true)` does
     but makes, and makes the process's own, only the pages of the first
     `written` bytes, which `Descriptors.readBound` and `readBoundAt`
     give (what a pipe holds, a file's or an archive's rest past the
     offset, nothing of the null device, the capacity for anything
     else; the kernel lock holds from the bound to the read); the Linux
     read, pread and readv and the native read take it: 1 page again,
     natively and through Linux. And a count is bounded before it is
     multiplied: `Process.fits` in poll and events_take, readv's 1,024
     iovecs (Linux's UIO_MAXIOV): poll with 2^61 entries and readv with
     2^60 iovecs stopped the kernel on a fault of its own, events_take
     took an address of the kernel's half; now -14, -22 and -9.
     **Round 2** (0178746be, b83d3b8af): `prepareRead` still
     looked at every page past what the call writes, each a walk of the
     four levels and, for a page not there, a search of the regions,
     the kernel held: a native read of nothing into an untouched mapping
     of 1, 4, 16, 64 and 256 GiB took 0.05, 0.2, 0.8, 2.6 and 9.4 s
     under QEMU, a Linux read of 64 GiB 2.7 s. Now a table that is not
     there is passed in one look (`Space.tableOrGap`), one that is there
     is read entry by entry (`Space.firstToLook`), and a region is looked
     up once for the pages it has not made: under 0.3 ms each, the
     answers the same (a tail past what is mapped -9 natively and -14
     through Linux, across two adjacent mappings 0, into a read-only
     view -14). Seven more calls that write less than they are given
     prepared all of it for a write (getdents64, getcwd, node_list,
     node_path, process_self, recvfrom and the native receive: 256
     pages shared after a branch copied each); they work out what they
     will write first (`Descriptors.listEntries`, `entriesBound`, a
     socket's `receiveBound`, `vfs.nameLength`, `pathLength`) and make
     1 page each now, with the same answers. (P) holds the 0 entries
     inside a hold now (`check_brix_passes.sh` bounds nested as none at
     both counts: a kernel whose reads prepare no page takes 28 there,
     which passed before).
  3. **Fetch once.** `bytes.mlx`'s `User` is the call layers' one way to
     the program's memory (`read8` to `read64`, `write8` to `write64`,
     `fetch`, `store`, `fill`; `payload`, `once` and `room` for bytes
     moved as they are). A path is copied once (`Process.fetchString`)
     and translated in place (`Compat.translate`); `Process.strings`
     reads argv's and envp's addresses once and `buildStack` copies each
     string once. The audit list is `tools/brix_fetch.audit`, beside
     `tools/check_brix_fetch.sh`: 106 sites (the code graph's callers of
     `prepare`, `prepareString` and `fetchString`) in 14 files, 56 in
     the Linux layer, each with its verdict (once 34, payload 17, room
     52, safe 3); the 4 places where the call layers make a pointer to
     memory that is the kernel's own; the one pair of reads of one place
     (ioctl's two requests, in branches that exclude each other). The
     check fails on a planted second read (`User.read64(times + 8)` once
     more in `setTimes`: "... projects/brix/kernel/linux/filecalls.mlx
     (setTimes): times+8") and passes on the tree. It matches the reads'
     argument text, so a read through another name of the same address
     is not seen; the trivial aliases were taken out, so the reads name
     the address as the call has it. **Round 1** (bbd7fceee): of ten
     planted second reads the check found one; it took only `User.read8`
     to `read64`. A read is now also a `User.once` or a `User.fetch` of
     an address, and a call of a read helper (a function of the call
     layers that reads so itself, found from one dump of the code graph)
     is a read of its name and arguments; a `twice` entry names how many
     reads it covers; a `Bytes.read` of a `User.payload` or `User.room`
     fails. It finds seven of the ten; another text for one address, a
     read in a loop and a function outside the layers that reads what it
     is handed it does not, as its header and the audit say (the audit
     lists the two functions handed a `User.once` pointer). 109 sites
     now (`prepareRead`'s), 70 reads, 58 calls of 29 read helpers;
     bind's and connect's `readAddress` and ioctl's three reads of its
     argument are listed, each in its own branch. **Round 2**
     (5e7c6b747): the review's ten plants (A to J) included what the
     check passed: a direct read and a read helper's of one address (a
     helper's call was keyed by its whole text), the base's second fetch
     of a Linux path in execve (paths are read two calls down, and only
     a function with a direct read was a helper), a payload or a room
     kept in a local or indexed, a `User.once` copy's place read twice,
     an address cast to a pointer by `@ptrCast` (and, found on the way,
     `@bitCast`), and a read past what a prepare made or before it. Now
     a read is keyed by its address with spaces, a const local that
     holds it and `+0` taken out, and a helper's read by its address
     with the caller's arguments put in, to a fixpoint (so
     `fetchString`'s read of a path, listed as a "reader", is a read in
     each call that names the path); in the four call switches, listed
     as "dispatch", each `if number` branch is a call of its own; a
     payload or room in a local, indexed or read with `Bytes.readN`
     fails, as does a once copy read twice at one offset; `@ptrCast` of
     other than `&` and `@bitCast` to a pointer count as `@ptrFromInt`
     does; and each `User` read lies in a range prepared before it in
     its function (base and offset, numbers checked), or reads a
     parameter each caller prepared, else the audit lists it as
     "unprepared" (none is). The ten plants and five more (a once kept
     in a local and read twice, a local alias, `+ 0`, a room read
     through a local, a `@bitCast` to a pointer) each fail it with the
     kernel building; the tree passes: 109 places, 70 reads, 142 calls
     of 71 read helpers, 4 dispatches, 1 pair listed, 0 unprepared. What
     it still does not see its header says.
  4. **The fault fix.** `Process.fault(address, write)` reads the
     page's entry once before it looks for the region: present, the
     program's and (for a write) writable answers true, and the access
     is made again; present and not allowed answers false, as before.
     The kernel sets neither no-execute nor SMAP, so the access does
     not fault again. No check sees it with one thread a process (step
     7's tests do).
  5. **Regions and memory objects.** `regions.mlx` (new): records
     (start, end, kind, the object's serial number) in leaf frames of
     128 under one directory frame of 256, two binary searches written
     out; a full leaf splits in half (or a new leaf at the end), a full
     directory packs every leaf first. So the bound is 32,768 regions
     a process, never below 16,384; at it (or with memory for a frame
     out) a map answers `no_memory`. **Round 1** (f0b2143a0): after a
     pack of more than 32,640 records every leaf but the last was full
     again, so a map into the middle was refused with up to 127 places
     free, and below that a pack of the whole table came every few maps
     (50 refused maps into a full table's middle: 203,875 us). The pack
     is gone: `Regions.makeRoom` moves the records between the full
     leaf and the nearest leaf with room one place towards it, so a
     table refuses only at 32,768 (50 such maps now made, 14,534 us);
     its frames come unzeroed (`FrameAllocator.allocateUnzeroed`: each
     record is written before it is read; a fork and a spawn had paid
     two zeroed frames); a region after the last of a last leaf with
     room goes there with no search, and `firstFrom`, `at` and
     `removeAt` read the frames into locals (map +336 and unmap +564
     over the base before, +66 and +173 now). The stress fills the
     table at every other page and maps 100 into its middle with the
     room at the end, then 100 with the room at the start (on
     3bcd219ed's kernel: 0 and 72 made). `removeRange` (an unmap's cut
     in the middle of a region) answers false with nothing changed, so
     `munmap` answers `no_memory`. The kinds are `ANONYMOUS`, `SHARED`
     (with the serial number) and `RESERVED`. A fixed map wholly inside
     one anonymous region gives back its pages and keeps the region.
     `memoryobjects.mlx`: 4,096 objects, their records in frames of 128
     made on demand, an object's frame numbers in a frame of 512 or
     under an index frame of up to 8 (16 MiB at most, as before), a
     serial number each, never used again (for X1's shared keys); at
     the limit `memory_object` answers `no_memory`, which no check
     reaches and only a large machine can: a process holds 63 at most
     (64 descriptors then; 58 in a chain of branched processes, each with
     its streams and its child's handle; since K6 a process has 4,095
     slots, and two processes can hold the 4,096 between them: 6.1),
     so 4,096 took 66 processes or
     more, and the process table holds 16 and 2 for each processor past
     the first (`Scheduler.LEAST`, `PER_PROCESSOR`): 66 slots from 26
     processors on, enough for such a chain and the processes beside it
     from about 31. Review round 2's probe of a chain held 1,160 at
     `-smp 4` when the table refused the next branch; at `-smp 32`
     (run in round 2, not a check) it held 4,096 at a depth of 71 and
     the next object was `no_memory`. Below that `no_memory` comes only
     when memory runs out. The static array of 32 objects of
     4,096 frame numbers (about 1 MiB of the kernel's data) is gone.
     **Nebula's tile pool** fits: its blocks take 240 regions at most,
     two of the table's leaf frames. **The stress** is
     `projects/brix/tools/regions`, run by `tools/check_brix_regions.sh`
     (512 MiB, 4 processors): memory filled to 347 MiB and emptied (395
     MiB free after); 20,000 maps cut at random (2,169 whole, 1,439
     first and 1,237 last pages, 1,079 splits), each live region as
     `memory_region` says at both ends and its written page kept,
     18,910 live at the end; one-page maps until the table is full
     (32,766, with the process's own two), then `no_memory`, one unmap,
     room again; the exact-inside map; 40 memory objects at once (5,834
     pages, one of 4,096), each read back through a second mapping and
     still mapped after its handle closed. On the base kernel the same
     stress gets `no_memory` after 254 regions, cuts the exact-inside
     mapping, reads back 32 of the 40 objects and ends with "regions:
     17816 failures".
  6. **The bound.** `Process.MMAP_END`, a page below the start stack,
     and `roomFor`: `mmapAt` without a fixed address, `reserve` and
     `mapShared` answer `no_memory` where a mapping would reach it, and
     `mmapAt` answers `no_memory` for a length beyond the program's
     half (`Page.up` came round past zero). A fixed map stays bounded by
     the program's half only. The stress ends with it: a map of 64 TiB
     fits, a second answers 8, a map of 2^64 - 1 bytes answers 8; on
     item 5's kernel the second gave an address (a mapping from 80 TiB
     past 128 TiB) and the third a mapping of no pages. **Found on the
     way, and there before the step:** an unmap walked the four levels
     of the tables for every page of its range (`Space.drop` a page),
     the kernel held, so the stress's unmap of 64 TiB of untouched pages
     did not end (it was stopped after 8 minutes), and any program could
     do the same. `giveBack` gives a range of more than 32 pages back
     by `Space.dropRange`, which walks only the tables that are there
     (a missing table's 512 GiB, 1 GiB or 2 MiB in one look, written out
     like `pageEntry`) and stops at the program's half.
  7. **The clock** (the extra item). `Cpu.timestamp` asked the boot
     blob for the counter by a SYSCALL from ring 0 only because mlx4
     could not emit RDTSC before step 3 (cpu.mlx: "privileged
     instructions, which mlx4 does not emit"); RDTSC is not privileged
     in ring 0 (CR4.TSD is not set, and refuses it only outside ring
     0), and nothing else held it there. It is `@cycles()` now; the
     blob's chain starts with `OP_CPU_ID`, and `layout.Op` 13 is gone.
     Each read loses the SYSCALL, the entry test, the chain and `kret`
     (about 14 instructions, less the join's 3); the user cycles fall
     too (the workload's by 18.3 million, about 22 an entry; `floats`'
     by 9,218), because the kernel's instructions between a change of
     mode and the read nearest it were counted as the program's.
  - (P), the base record (00960717d) and each item's check run; the
    last column is the run that recorded `tools/brix_passes.expected`
    again (9cfc207a9):

    | | base | 1 | 2 | 3 | 4 | 5 | 6 | clock |
    |---|---|---|---|---|---|---|---|---|
    | `-smp 1` call_cycles | 4,119 | 4,119 | 4,000 | 4,012 | 4,012 | 4,019 | 4,016 | 3,981 |
    | `-smp 1` fault_cycles | 9,203 | 9,204 | 9,203 | 9,202 | 9,187 | 9,182 | 9,181 | 9,155 |
    | `-smp 1` interrupt_cycles | 10,671 | 10,734 | 10,717 | 10,726 | 10,728 | 10,714 | 10,732 | 10,597 |
    | `-smp 1` idle_cycles | 5,469 | 5,478 | 5,465 | 5,478 | 5,465 | 5,478 | 5,465 | 5,408 |
    | `-smp 4` call_cycles | 12,258 | 12,269 | 12,143 | 12,149 | 12,162 | 12,159 | 12,152 | 12,072 |
    | `-smp 4` fault_cycles | 14,507 | 14,546 | 14,520 | 14,518 | 14,508 | 14,488 | 14,499 | 14,427 |

    Item 1: the set moved at each load of the tables (the interrupt,
    which switches, +63). Item 2: the walk written out where
    `translate` made three calls a level (-119 a call). Item 3: the
    copies into the kernel (+12). Item 4: the fault's one walk (-15).
    Item 5: the binary search where a fault scanned the regions (-5),
    and +7 a call (most likely the calls that map, unmap or make pages,
    where a short loop became a directory step and two searches; not
    counted call by call then: `tools/check_brix_costs.sh` does since
    round 1, above). Item 6: the unmaps of more than 32 pages walk
    with no call (-3). The clock: -35 a call, -26 a fault, -135 an
    interrupt, -57 an idle take. idle_cycles at `-smp 1` takes one of
    two values in every run (5,465 and 5,478), with where the workload
    falls among the ticks. The record's bounds fell to the new medians
    and 1% (`-smp 1` call 4,021, fault 9,247, interrupt 10,703, idle
    5,463; `-smp 4` call 12,193, fault 14,572); none rose. nested is 0
    at both counts (238 before item 2).
  - (I) Is against 00960717d: of the 704 items the kernel, `brix-image`
    (the boot blob's chain) and the kinds tool (item 2's read into a
    read-only mapping) differ, as the step means them to; the other 701
    are the same in what is loaded. (S) within its bounds: the
    workloads a little below the record, and each operation of
    `single_speed` that enters the kernel 22 user cycles fewer an entry
    (the clock). The runs are in docs/STATUS.md.

#### Step 6. S1a: std made safe under threads, with no thread API

The part of std's work that needs no second thread of its own and no
new kernel call. It changes code every program links (the allocator),
so it lands alone, measured by (S), before anything is built on it. It
needs only step 2, and can be built beside steps 4 and 5.

- **Delivers**, all in the compiler's closure, in today's syntax:
  1. **The seam**: `std/bootstrap/os/wait.mlx` (Linux: futex).
     `pages.mlx`'s `sleepOn`, `wakeOne`, `yield` delegate to it. On
     brixOS `pages.brixos.mlx`'s three stay empty (a lock that is taken
     spins, as today) until step 8 puts calls 88 and 89 behind them.
  2. **The closure keeps its own lock and once code**, on the seam: the
     heap's lock (`general_purpose_allocator.mlx`, which calls Linux's
     futex directly today, on brixOS too), the tiny pages', the debug
     allocator's, diagnostics'. No `@pause` there (a new builtin may
     not appear in a closure module). The heap's large path leaves its
     lock and counts in a word of its own (H7: not the small path's
     `liveBytes`); freed large mappings are kept in a process that has
     started a thread.
  3. **The closure's 86 written globals** (RT 5.2 has the table): 69
     made safe in their code, 17 left to their thread (`std.turns`' 3,
     the frame timeline's 9, `upcalls.mlx`'s 5); 73 and 13 since the
     review (the timeline's four setup globals made safe: the entry
     after step 6). The `unsafe { }`
     around the 69's 379 use sites is **not** part of this step: R5
     checks nothing before step 22, so the wrapping lands with the
     checker that says which accesses need it (steps 22 and 23).
  4. **`host.brixos.mlx` without a lock** (decided here, 3.6 #18): its
     descriptor table is one `u32` a descriptor, read and written
     whole; a stale entry is caught by the handle's generation and
     asked for again, as `transfer` does today. `handleFor` (26 call
     sites: every read, write and close) keeps its one load. `primed`
     goes (the tables' initial values are zeros, so there is nothing
     to set up), `infoScratch` becomes a local.
  5. `std.turns.begin` answers a `Turns` that releases nothing when its
     caller's frame is not on the arena it located (one compare a
     `begin`). `std.crash` takes the faulting thread's arena and stack
     from the fault's registers, and its report state stays behind the
     `reportingThread` gate (40 globals).
- **Files.** `std/bootstrap/os/wait.mlx` (new), `pages.mlx`,
  `host.brixos.mlx`; `std/bootstrap/general_purpose_allocator.mlx`,
  `tinypage_allocator.mlx`, `page_allocator.mlx`, `debug_allocator.mlx`;
  `std/src/heap.mlx`, `turns.mlx`, `crash.mlx`, `crash_os.mlx`,
  `crash_os.brixos.mlx`, `leaks.mlx`, `diagnostics.mlx`; `codemap.layers`.
- **Tests.** The base set; **`tools/check_bootstrap.sh` is the gate**:
  its steps 1, 2 and 4 (the previous compiler builds the closure, which
  stays off the std root, and `layers` holds). Its mlx0 step is red at
  f1f49e04d already when mlx0 is there (101 errors of mlx0's own parse,
  in `std/bootstrap/os/brix.mlx` and `std/src/diagnostics.mlx`) and
  green only when it is missing, so it gates nothing here; the same 101
  errors are compared by hand (mlx0's, outside this plan).
  New fixtures, on Linux with `@spawnThread` by hand (as `tests/298`
  and `315` do): `crash_two_threads` (two threads fault at the same
  moment: one whole report, and it names one thread);
  `heap_large_threads` under `MLX_LEAK_CHECK=1` (16 threads, blocks of
  64 KiB to 4 MiB, 10^5 rounds: exact counts at the end, 14 globals of
  `leaks.mlx` behind them, and a single-threaded run makes exactly the
  mapping calls it makes today); `tinypage_threads`;
  `thread_turns_raw` (`std.turns` called on a clone child releases
  nothing of another's arena).
- **A single-threaded program sees**: its code changes wherever it
  links std's allocator, by at most two instructions an operation, and
  its work does not: (S) on brixOS and on the host holds the budget
  (4.0), `single_speed`'s descriptor operations included; programs
  that link none of the changed modules are identical, (Is).
- Medium.
- **As built** (branch `threads/s1a`, on f1f49e04d; 2026-12-03):
  1. The seam: `wait.mlx`'s `wait`, `wake` (`ALL`: every sleeper) and
     `yield`, a private futex and `sched_yield`; `wait.brixos.mlx`'s
     three empty until step 8. `pages.mlx`'s three delegate to it;
     std.sql's and fontconfig's locks, the two video decoders' pools and
     std.crash's gate call it; `codemap.layers` keeps it below every
     allocator and `std/src`. The futex calls left, and why: the
     decoders' joins (`destroyPool`) wait on a thread's id word, which
     the kernel clears and wakes as a **shared** futex (a private wait
     there never wakes; since step 26 neither they nor the splash below
     have a thread or a futex of their own); outside std, the boot
     splash's bands
     (`projects/desktop/splash/bands.mlx`, a program's own pool, for
     `std.sync` in step 8), the PulseAudio and PipeWire shims for
     foreign programs (`compiler/libc/pulse/c.mlx`: Linux's
     priority-inheritance futex and timed waits; `pipewire/loop.mlx`),
     and the tests that test or measure the call (`tests/180`, the joins
     of `298`, `315` and `tests/threads/raw_threads.mlx`,
     `single_speed`'s `wait`).
  2. The heap's lock: one compare-exchange; taken, 40 looks at the word
     and then `pages.sleepOn` (the slow path a function of its own: the
     fast path's frame got smaller, 14 instructions fewer a small
     block). The tiny pages', the debug allocator's and diagnostics'
     locks already slept through `pages.sleepOn`, now the seam. No
     `@pause`. The large path takes no lock; `largeCount` and
     `largeBytes` are words of their own, changed by atomic adds (H7:
     `liveBytes` is the classes' alone; `liveBytes()` answers both).
     **How the heap knows** that a process started a thread:
     `std.heap.noteThreadStarted()`, which `std.thread` calls for each
     thread it starts (step 8) and a program that starts its own calls
     before (the fixtures and the two video decoders' pools do, the
     decoders since the review's second round; the splash's bands and
     mlxlibc's `pthread_create` do not yet; since step 26 the first two
     start none, and the pool calls it for its workers). Its first
     call makes the keep's record (a page of the child, under the heap's
     lock, published with a release store); each call counts the thread
     there and in the tiny pages' header (word 8, so every image of the
     process sees it). A large free reads one word (`heap.keep`) and
     branches. The keep: 32 page counts, 8 mappings each, at most
     max(64 MiB, 2 MiB a thread), the oldest given back past it, none
     of more than 2 MiB (`KEEP_MOST`, the review's second round: none
     of 256 MiB and more before), none once std.leaks watches the heap
     (`keepNothing`, from `heap.watch`), all given back by `deinit`.
     **Unlike RT 3.5**, a kept mapping is handed out **zeroed**: every
     large block of std.heap was a fresh mapping until now, and which
     programs rely on that is not known. Not built: `MLX_HEAP_KEEP`,
     the parked pool worker's unmap (with the pool). The tiny pages
     keep up to 4,096 empty pages in such a process (64 otherwise).
  3. The 86, each (base f1f49e04d, the code graph's outline):
     **made safe (69)**: `heap.mlx`'s `own`, `ownState`, `ownWatch`,
     `heap`, `words` (`make`'s state word as before, `heap` published
     after `words` with a release store, the loser yields through the
     seam); the tiny pages' `region` (0, 1, 2 and 3 "being looked for",
     taken by compare-exchange; one thread maps, the others yield until
     1 or 2); `watchAlloc`, `watchFree`, `pageWatcher` (words written
     whole with release stores, the free hook before the alloc hook and
     gone after it, each read once a block); `leaks.mlx`'s `state`,
     `watching`, `arena`, `arenaMark`, `releasedMark`, `describer`,
     `buffers`, `snapshotPath`, `snapshotLength`, `lastSnapshot`,
     `events`, `mainFrame`, `nameUsed`, `gpuChanges` (`watching` a state
     word: the thread whose compare-exchange takes it sets up the rest,
     its output, the arena, the marks and the snapshots' tables, then
     publishes the debug allocator to the pages and the heap and stores
     2; `describer` given at install; the mark and the snapshots under a
     lock word of their own, `writing`, a snapshot of `tick` or
     `afterNote` that finds it held skipped; `events` an atomic add);
     `crash.mlx`'s 37 (`arenaBase`, `arenaRoom`, `contextPointer`,
     `contextLength`, `contextBuffer`, `entered`, `reportingThread`,
     `reportMessage`, `reportMessageLength`, `reportRecord`,
     `reportRecordLength`, `reportFrames`, `reportFrameCount`,
     `reportFirstFrame`, `reportNext`, `reportStatus`, `reportRoom`,
     `reportScratch`, `reportMapsLength`, `withoutNames`,
     `faultWhileNaming`, `mappingsOfProgram`, `describeScratch`,
     `cachedPath`, `cachedPathLength`, `cachedImage`, `cachedSize`,
     `cachedIndex`, `cachedIndexBytes`, `cachedCount`, `cachedSymbols`,
     `cachedSymbolsSize`, `cachedStrings`, `cachedStringsSize`,
     `demangleTables`, `demangledText`, `installed`) and
     `crash_os.brixos.mlx`'s 3 (`handler`, `faultInfo`,
     `faultRegisters`): the report's state and the symbol caches behind
     the `reportingThread` gate, which `describeReturn` now takes too (a
     thread that finds it taken waits on its word through the seam:
     `os.idle` is gone); `arenaBase`, `arenaRoom`, `installed` and
     `handler` written once by `install`, before a thread; the context
     the process's (read once, its pages checked: a thread that says its
     own overwrites another's until step 8 gives each thread one);
     `faultInfo` and `faultRegisters` the fault upcall's, one at a time;
     `host.brixos.mlx`'s `remembered`, `cookies`, `primed`,
     `infoScratch`, `selfUser` (item 4); `diagnostics.mlx`'s `gpuMemory`
     (set by compare-exchange, the second mapping given back).
     **Left (17)**, the main thread's: `turns.mlx`'s `located`,
     `residency`, `releasedTurns` (`located` now published with a
     release store, after the frame that found it); the frame
     timeline's `framesState`, `framesMemory`, `frameCount`,
     `frameStarted`, `frameFirst`, `framesWritten`, `framesStartup`,
     `framesPath`, `framesPathLength`; `upcalls.mlx`'s `handlers`,
     `handled`, `queued`, `installed`, `takenRecords`. **New** written
     globals: `turns.locatedFrame` (with `located`, by the thread that
     locates it: std.crash's install on the main thread, first thing in
     main), `crash.reportArena` (behind the gate), `leaks.writing` (the
     lock word). No `unsafe { }` was added.
  4. `host.brixos.mlx` takes no lock: its tables' initial values are
     zeros (the program's zero data), so they need no setting up and
     `primed` is gone, `handleFor` loads its entry once and writes a new
     handle whole, `infoScratch` is a local of `duplicateTo`, `selfUser`
     is read once. A `file` pass on brixOS is 18 cycles fewer. (Until
     the review's second round `primed` was a state word taken by
     compare-exchange, the tables zeroed by the thread that took it
     while another went on without waiting: that one could set a
     directory's cookie, which the zeroing then put back to 0, and the
     directory was read again from "."; a model of that order,
     replayed step by step, ends with the cookie 0.)
  5. `std.turns.begin` answers a Turns that releases nothing when a word
     placed by a call of its own is not in the arena located, or its
     frame lies more than 64 MiB from the frame that located it (a clone
     child sharing the main arena, on its own stack). Two compares and
     a call, not one compare: a local whose address only feeds a
     comparison is kept in the frame, not placed in the arena, so the
     check places a word by a call (`allocateWord`). `begin` is not in
     (S)'s operations; a turn is the same 87 instructions. std.crash
     takes the faulting thread's arena from the fault's `r14` and `r15`
     (a page-aligned start whose page is mapped, an arena's length to
     the end, a fill past the start; else the arena found at install)
     and its stack from `rsp`; its own values go there when a value it
     places lies in that arena (or in the room its fill was moved to),
     else to the main arena; the frames' naming gives its values back
     to the arena they went to.
- **Tests, as run.** `tools/check_std_threads.sh` builds the four
  fixtures of `tests/threads` and runs each five times (ten: 140 s):
  `crash_two_threads` (one report, of one thread, one line in
  crashes.log, exit 132); `heap_large_threads` (16 threads, 10^5
  rounds of 64 KiB to 4 MiB: kept mappings within the bounds; under
  `MLX_LEAK_CHECK=1` exactly 100,000 allocations and 100,000 frees
  noted, none out, nothing kept; on the main thread alone every free
  unmaps, mincore says so after it); `tinypage_threads` (eight threads
  from the region's first touch; 2,048 empty pages kept with threads
  noted, 64 alone); `thread_turns_raw` (exits 20 at f1f49e04d's std).
  The base set: the 442 runtime tests (`tests/*_runtime.mlx`; 448 with
  the six numbered names that hold "runtime" otherwise, 74, 109 and 225
  to 228, which exit the same at both) exit as they do at f1f49e04d;
  `tools/check_bootstrap.sh`'s mlx0 step fails as there (the same 101
  errors in the same order, diagnostics.mlx's 9 lines lower), its
  other steps pass; `tests/run_std_modules.sh`; `./mlx build android`;
  `tools/check_aarch64_encoder.py` (136 of 136); `mlx-codemap layers`
  (0 against the rules), `cycles` (as at f1f49e04d), `unresolved` (the
  atomic orders and operations only, as there);
  `tools/check_brix_all.sh`, every one of its 35 checks passing, (P)'s
  `check_brix_passes` among them (`check_brix_libc` once `./mlx build
  cc` had built mlx-cc in the tree). Step 3's aarch64 fixture is not
  in this tree (step 3 is built beside it); on the branch of steps 3, 4
  and 6 it is, and passes (the entry after this one).
- **A single-threaded program sees, measured** ((S), op by op, f1f49e04d
  against the branch): on the host the small classes 14 instructions
  fewer a pass, a large block 77 fewer (no lock, and the page
  allocator's watchers read as words), carve-32768 595 fewer (its
  seven blocks' 14 each, and `deinit` empties the class lists through
  many-pointers: no bound check a store), tiny-keep 4 fewer (the
  watchers), every other operation the same; on brixOS the
  same and `file` 18 cycles fewer, single_speed as a whole 760,032
  fewer (-0.22%), `nebula --script` 12,871 fewer, mlx4 building
  d20f05e10's compiler 6,911 fewer. That build is +0.14% against the
  number recorded at d20f05e10 at f1f49e04d already (4,846,221,034: the
  compiler's changes merged since). The numbers were recorded again at
  795380a24 (`--record`: the host's single steps; brixOS's two runs
  the same figure for figure, mlx4-build's fixed input now 795380a24's
  sources, 4,926,662,238; its brixOS half again at 7d3f688a8 on the
  branch of steps 3, 4 and 6, the entry after this one). **Programs
  that change** ((Is) of
  f1f49e04d and 795380a24): 328 of 704, every one that links a changed
  function (the allocators, pages and the seam, std.crash, std.leaks,
  host.brixos.mlx) or the page allocator's watchers (two words of 8
  bytes where two optional function pointers took 16 each: a program
  that links the page allocator and nothing changed has 16 bytes less
  data, the brix tools `as`, `events`, `gpucalls`, `native`,
  `objects`, `signals` and 15 tests); the same: the kernel, libm,
  libmlxunicode, libmlxz, libmlxxml2, libmlxfreetype, libmlxcpp, the
  host's `floats` and `signals` and 367 tests (53 of them refused at
  both).
- **Open.** brixOS's `threadId()` stays 1 until step 8 (one thread a
  process there until K2, so the gate is enough). A clone child has no
  alternate signal stack (Linux clears it with `CLONE_VM`): its crash
  is reported on its own stack, its stack overflow is not, until
  std.thread gives each thread one. The handler gives the values of
  each frame's naming back by moving the fill, which in an arena other
  threads still fill can give theirs back too (as before this step;
  the report is the process's end). std.leaks reads the first 8 KiB of
  the environment for `MLX_LEAK_CHECK` (a longer environment hides it;
  as before). The splash's bands start threads without
  `noteThreadStarted`, and so does mlxlibc's `pthread_create` (a C
  program's threads: step 10's, with X0 on brixOS and its `sigaction`;
  its frees until then are a single-threaded program's: each large
  block given back, as at f1f49e04d).
- **The review's first round, settled** (on `threads/a346`; each
  reproduced first with 274bf6c9d's std, in a copy, and run again here):
  - *A thread that fills its own arena and fails* got no report at all
    (exit 132, no line, nothing in crashes.log): the report's buffers
    were locals whose address is taken, which the compiler places in
    the arena, full by then. `failedWhileNaming`'s line, `crash_os.mlx`'s
    mincore byte and `crash_os.brixos.mlx`'s region are the module's own
    now (behind the gate). `crash_full_arena_thread` (a thread on an
    arena of its own, filled to 200 KiB before its end, then a failed
    check): one whole report that says the arena is full and names the
    thread's frames, one line in crashes.log, 132.
  - *std.turns when a thread locates first.* The frame `begin` compares
    with was the frame of whichever thread located the arena first, so a
    clone child that located first made the main thread's turns release
    nothing and its own release. `locatedFrame` is set by the main
    thread alone now (on Linux the thread whose id is the process's; one
    `gettid` and one `getpid` a process, when it first locates), and
    std.leaks reads it (`turns.mainFrame()`; its own `mainFrame` is
    gone). `thread_turns_raw child-first` exits 13 (31 at 274bf6c9d).
  - *framesOn from two threads* (std.gpu's open calls it): one of two
    threads answered false with `MLX_FRAMES=1` (254 of 300 runs at
    274bf6c9d). `framesState` is a state word now (3: being looked at),
    taken from 0 by compare-exchange; the path and the mapping are
    written before its release store; a thread that finds 3 yields. The
    four setup globals move to "made safe" (RT 5.2: 73 and 13, not 69
    and 17). `diagnostics_threads`: both answer true, 5 runs.
  - *The GPU record outside gpuLock.* `gpuDevice`, `gpuHeap` and
    `gpuType` wrote the record without the lock its readers take; a
    reader saw a name of two devices (3 of 3 at 274bf6c9d). They take
    `gpuLock` now; `diagnostics_threads gpu`: every read whole.
  - *host.brixos's handles.* `handleFor` wrote a handle asked for with a
    late plain store, over a newer one another thread had written, and
    only five calls asked again, once. Now the write is a
    compare-exchange from the entry read, and a call on a descriptor's
    handle that answers invalid_handle is made again while the
    descriptor has another handle each time, at every call that takes
    one (30 sites through `renewed` and `renewedPair`; copyRange's and
    readable's own loops). The first call stays the site's own, and
    open's and close's failures are handled apart from them
    (`openFailed`, `closeFailed`), so a call that works takes no
    instruction more (RT 8.1): a first
    version that made every call through one helper took 92.99 user
    cycles more a pass of (S)'s `file` (an open, a read, a close); this
    one takes 9.00 fewer than recorded, close no longer passing a
    success through `asErrno`. brixOS has no second thread before step
    7, so this is shown in the reviewer's host model (the table's logic
    with a thread that replaces the descriptor twice a round), three
    runs each: as at 274bf6c9d, 100 to 470 seeks and 17,886 to 23,473
    writes of an open descriptor failed; with the compare-exchange
    alone the seeks held and 20,431 to 20,911 writes still failed; with
    both, none of either. RT 5.2's row said a lock word; 3.6 #18 decided
    none, and the row says so now.
  - *The gate's wake.* `describeReturn` woke the gate's word (a futex
    call) at every release: 6 calls more than at f1f49e04d under
    `MLX_LEAK_CHECK=1` in a single-threaded program. A sleeper sets
    `GATE_WAITING` now and a release wakes only then (`takeGate`,
    `releaseGate`): no futex call in that run; four threads naming 3,000
    addresses each meet at the gate and all end. Its `gettid` a call
    stays until step 8 gives a thread its id without one.
  - *mlxlibc's sigaction* registers upcall handlers from any pthread on
    brixOS (RT 5.2's `upcalls.mlx` row): stated there; step 10 takes a
    lock word for it.
  - *Android.* The text of the two packages' `libmain.so` (`./mlx
    build android`, aarch64), which (I) does not list and (S) does not
    measure, grew with step 6 by 7,784 bytes each: polaris 1,574,884 to
    1,582,668, vulkan 1,423,036 to 1,430,820 (f1f49e04d's std against
    274bf6c9d's, each built by f1f49e04d's compiler and by this one,
    which give the same bytes). The reviewer's bisection puts 6,144 of
    it in `general_purpose_allocator.mlx`'s Keep code (not run again:
    the base's file does not build with this std). With this round's
    std: 1,582,156 and 1,430,308, 7,272 more than at f1f49e04d and 512
    fewer than at 274bf6c9d.
- **The review's second round, settled** (on `threads/a346`; each
  reproduced first, then run again with the change):
  - *A kept mapping cleared whole.* A block taken from the keep is
    handed out zeroed, and the clear touched every page of it: the
    reviewer's probe (a 48 MiB block, one page written, given back and
    taken again in a process told of a thread) found the second block
    49,236 KiB resident and its take 20 to 27 ms (22.5 and 23.8 ms
    here), where a fresh mapping is 88 KiB and 1 to 3 us. The keep
    takes mappings of at most 2 MiB now (`KEEP_MOST`, which replaces
    `KEEP_BELOW`'s 256 MiB), where the clear costs less than what it
    saves: 200 rounds of a 2 MiB block with every page written take
    89 to 97 us a round from the keep against 498 to 524 us fresh;
    a sparse 2 MiB block taken again is 2,136 KiB resident (1 ms, once).
    `tests/threads/heap_keep_sparse.mlx` (in `check_std_threads.sh`)
    takes a 48 MiB block again and fails when that grows the resident
    set by more than 4 MiB (the old keep: 49,148 KiB more, exit 4; now
    4 KiB), and checks that a 2 MiB block is kept and handed out zeroed.
    `heap.mlx`'s `zeroedAlloc` says what a kept block is.
  - *std's own threads unnoted.* The two video decoders' pools
    (`std/src/h264/decode.mlx`, `std/src/h265/decode.mlx`) call
    `std.heap.noteThreadStarted()` before each worker they start
    (tests 422 and 424 exit 13). mlxlibc's `pthread_create` does not
    yet: step 10's, beside its `sigaction` (Open, above, and the open
    points after the three steps).
  - *(S)'s `wait` beside the seam.* single_speed's `wait` called the
    futex directly, so the seam's wrapper (14 instructions more a wait,
    the reviewer's count: 17,585 against 14,785 for 200 waits) was not
    measured. The seam's `wait`, `wake` and `yield` are `pub inline`
    now, one `return` each (on brixOS too, until step 8), and the
    operation waits through `wait.mlx`: 200 waits 14,985 instructions
    through the seam, 14,785 direct (one more a wait, the answer
    passed back). (S)'s host half recorded again (the entry after the
    three steps).
  - *`primed`'s race* (`host.brixos.mlx`, read from the code: brixOS
    runs one thread a process until step 7). Item 4 above; the tables'
    initial values are zeros now, and nothing sets them up.
  - *Counts in the notes:* 73 coreutils programs, 2.4 KB each (840 bytes
    for `nproc` to 5,344 for `cp`), where the first round's note said
    75 and 2.3 KB; RT 5.2's 73 made safe and 13 left in STATUS.md and
    SMART-RUNTIME.md, as the plan says.

#### Steps 3, 4 and 6 on one branch (`threads/a346`)

Steps 3, 4 and 6 were each built on f1f49e04d, beside one another.
`threads/a346` holds the three: step 3's branch, step 6's merged into
it (93ccda74c), then step 4's (7d3f688a8). The entries above say what
each step built and measured against the base; this one says what holds
with all three, and which step moves which figure.

- **The merges.**
  - No file of code is changed by two steps. Step 3 changes the
    compiler (26 files), the spec, two reference pages, SMART-LANG.md,
    test 153, `tests/run_threads.sh` and its fixtures and
    `tools/ensure_compiler.sh`; step 6 std (20 files), codemap.layers,
    its fixtures, `tools/check_std_threads.sh` and (S)'s record; step 4
    the kernel (12 files), `tests/threads/thread_table.mlx`,
    `tools/check_brix_passes.sh`, (P)'s record and
    projects/brix/README.md. This document (git merged each step's "As
    built" into its place) and docs/STATUS.md are the only files two
    steps change. (Those were the counts at the merges. After the
    reviews' rounds `git diff --name-only f1f49e04d` lists 30 files of
    the compiler, 13 of the kernel and 20 of std: the kernel's 13 with
    `smp.mlx`, a comment; `main.mlx`, `shell.mlx` and
    `native/system.mlx` are not among them, their code changes only
    through the fields that moved.)
  - Step 6 into step 3: no conflict. std/bootstrap changed under the
    compiler, so it was built again to its fixed point, seeded by step
    3's: stage 2 and stage 3 the same, 1,921,880 bytes (step 3's alone
    1,909,904, the base's 1,890,736).
  - Step 4: one conflict, in docs/STATUS.md, where step 4's section and
    step 6's had each been put after the section of steps 1 and 2. Both
    are kept whole, step 4's first. Step 4 changes no file of the
    compiler or of std, so the compiler was not built again
    (`tools/ensure_compiler.sh` rebuilt nothing).
- **Where two steps meet.**
  - A crash while a program runs in an arena it switched to: step 3's
    `@arenaSwitch` sets r14 and r15, step 6's std.crash reads the
    faulting thread's arena from them. A probe (not in the tree)
    switches to 64 KiB of the heap, which is not an arena's length, so
    std.crash takes the arena it found at install, and fails a bound
    check there: the report is whole (`failsInside`, `main`, `_start`),
    exit 132.
  - The kernel copies a program's segments in the call that starts it,
    inside that call's hold (`Process.loadSegments`), so step 6's larger
    std lengthens step 4's `-smp 1` system call ((P), below).
- **(P)**, `tools/check_brix_passes.sh`. Before the record every bounded
  median of the merged branch was within step 4's bounds. Recorded again
  at 7d3f688a8; the kernel is step 4's, the same file. By figure, step
  4's record (3d19120c9) against this one:
  - `-smp 1` call_cycles 4,137 to 4,144, +7: step 6. On the base kernel
    the base tree gives 4,089 and step 6's 4,096. Step 6's code is
    larger and the kernel copies it inside the call: 2,944 bytes of
    code that never runs, added to the base heap alone, give 4,093;
    step 6's `host.brixos.mlx` alone 4,089; 16 bytes more in the heap's
    record change nothing.
  - `-smp 1` user_cycles of `floats` 950,274,542 to 950,273,622, -920:
    step 6 (on the base kernel 950,274,668 to 950,273,748, the same
    -920; step 6's `host.brixos.mlx` alone -929).
  - `-smp 1` interrupt_cycles 10,674 to 10,660 and scan_entries 9.27 to
    9.24; `-smp 4` call_cycles 12,288 to 12,311 (+0.19%) and
    fault_cycles 14,544 to 14,534: no step's, each within the spread of
    the five phases (each phase is deterministic, the phases differ:
    10,652 to 10,807, 12,298 to 12,321, 14,502 to 14,549 now).
  - The same: `-smp 1` fault_cycles 9,230, idle_cycles 5,455,
    deadline_entries 4.61, tell_entries 3.93; `-smp 4` runnable_entries
    20.63, quiet_entries 20.66, the per-entry figures 1.00, tick_takes
    0 (its most 2 in one phase, the bound 1).
  - Said, not bounded: one `-smp 4` phase counted 951,985,771 user
    cycles of `floats`, the other four 950,313,878 to 950,314,314.
- **(S)**, `tools/check_single_thread_speed.sh`, both halves, against
  step 6's record (795380a24):
  - The host: every operation of single_speed the same as recorded
    (step 6's figures; steps 3 and 4 change no host operation). Not
    recorded again: the host's lines stay those of 795380a24.
  - brixOS: single-speed 338,600,155 (-42) and nebula-script
    3,731,566,793 (-259), every operation within 0.09 cycles a pass:
    step 4's kernel, of the order step 4 measured against the base
    kernel. mlx4-build on 795380a24's sources 4,853,239,849, 1.49%
    fewer: step 3's compiler (73,422,389 fewer here; step 3 measured
    its compiler 72,249,654 faster than the base).
  - The brixOS half recorded again at 7d3f688a8 (`--record --brix`):
    its fixed input is now this branch's sources, the compiler of step
    3 and the std of step 6 among them, and mlx4-build is 4,899,687,174
    (+46,447,325, +0.96%, for the larger input), single-speed
    338,600,155, nebula-script 3,731,566,793. The record's two runs
    agree figure for figure.
  - The check again after the record, both halves: every figure the
    same as recorded (71; single-speed, mlx4-build and nebula-script
    the record's exactly).
- **(I)**, `tools/check_threads_identity.sh`:
  - (Ic), the base compiler (f1f49e04d's, the main checkout's) against
    this branch's fixed point, on this branch's tree: 704 items the
    same (53 refused by both), 0 differ. Neither step 3's compiler nor
    step 6's std inside it gives a program another byte.
  - (Is), f1f49e04d's tree against this branch's, with this branch's
    compiler: 329 of 704 differ, 375 the same (53 refused by both, 79
    with files that differ outside what is loaded). The 329 are exactly
    the union of each step's own (Is) against f1f49e04d, each run here
    with the same compiler: step 6's 328 (every program that links a
    changed function of std or the page allocator's watcher words, as
    its entry names them); step 3's 20 (mlx4 for the host and for
    brixOS, mlx-cc, and the 17 tests that build the compiler's own
    modules: 151 to 158, 179, 194, 199, 201, 202, 233, 414, 415, 420),
    each also among step 6's 328, since each links std; step 4's 1, the
    kernel. No program changes that no step changes.
- **The steps' fixtures and the base set**, on this branch:
  - `tests/run_threads.sh` (step 3): all pass, the five fixtures at -O0
    and -O2, the aarch64 one in the emulator, the refused one, the
    report.
  - `tools/check_std_threads.sh` (step 6): the four fixtures pass, five
    runs each.
  - `tests/threads/thread_table.mlx` (step 4; no script runs it yet,
    its first lines say how): "ok   the thread table's bounds and ids",
    exit 13.
  - The 442 runtime tests of `tests/` (`*_runtime.mlx`), built by this
    branch's compiler: each exits as at f1f49e04d with the base
    compiler, but 153, which exits 13 now (step 3 made its list the
    whole of `Kind`); 243 and 245 fail to build at both (the Wayland
    transport's module graph).
  - `tests/run_std_modules.sh`: all 139 pass.
  - `tools/check_bootstrap.sh`: the base compiler builds the closure,
    the compiler it builds runs test 397, the closure does not reach
    `std.mlx`, `layers` holds; the mlx0 step fails as at f1f49e04d (the
    same 101 errors in the same order, four of them 9 lines lower in
    `std/src/diagnostics.mlx`).
  - `tools/ensure_compiler.sh`: the installed compiler, nothing rebuilt.
  - `./mlx build cc` (mlx-cc embeds step 3's x86_64 backend), then
    `tools/check_brix_all.sh`: 34 of the 35 checks pass, (P)'s
    `check_brix_passes` among them; `check_brix_session` fails, twice
    in that run and alone too (the finding below).
  - `./mlx build android`: both packages. `tools/check_aarch64_encoder.py`:
    139 of 139 (step 3's three cases among them; step 6's tree had the
    base's 136). `tools/check_script_pipes.sh` on the four scripts the
    steps change: PASS.
  - `mlx-codemap`: `layers` 0 against the rules; `cycles` 39, the 38 of
    f1f49e04d's tree and projects/webkit's generators (not in the copy
    of the base that was indexed; no step touches them); `unresolved`
    in the files the steps touch names nothing that is not unresolved
    at f1f49e04d too (the atomic orders and operations, the generic
    `PerProcessor`'s members, smp.mlx's `k`, `since` and `cycles`);
    `diff f1f49e04d`: 426 added, 363 changed, 38 removed in 71 files.
- **A finding: `check_brix_session`** fails on this branch in 6 of 8
  runs (the two of `check_brix_all.sh`'s run, four of six alone, at a
  load average of 0.4 as at 11), always at the same step: "a program
  of another user asks for a power off".
  - There `powerask poweroff` runs on the serial shell. sentinel writes
    its line ("login: power off refused: :1.3 is user 0, the seat is
    user 1000's") in pieces to its output stream, which impulse relays
    to the console, and then answers powerask; powerask writes
    "powerask: refused" to the console itself, and the shell its
    prompt. When powerask and the shell run before impulse relays,
    sentinel's line comes after the prompt (`root@brix:~# login: power
    off refused: ...`) or is cut by powerask's line, and the check's
    `^login: power off refused: ...$` is not found. The check needs
    impulse to relay sentinel's line first.
  - By tree, each a copy built by this branch's compiler (on this
    branch's tree its output is the base compiler's: (Ic)), one run at
    a time: f1f49e04d 4 of 4 pass,
    step 6's 3 of 3, step 4's 2 of 3, this branch 2 of 8. So it is
    step 4's kernel, and it shows more often with step 6's std beside
    it. Step 4's `scan` goes round the thread slots, which can order
    the threads otherwise than the process slots did: which one of the
    ready runs first after sentinel's answer is the next one after
    sentinel's slot. Likely, not shown: a zombie holds its process slot
    and no thread, so sentinel, started as the splash quits, can take a
    thread slot below those of the serial shell and powerask, and the
    pass from sentinel's slot reaches them before impulse's.
  - Not fixed here, and `tools/brix_checks.expected` is unchanged. The
    order of the init's relay against another program's own writes to
    the console is not something brixOS promises; either the check
    stops depending on it (sentinel writing a line in one write, the
    pattern allowing the shell's prompt before it), or the scheduler
    keeps the order of before. That is step 4's to decide.
  - Settled in the review's first round (below; step 4's entry): the
    scheduler keeps the order of before, both causes shown by a probe
    (the zombie's, and a round begun at an arbitrary slot when the top
    came down).
- **The review's first round, settled** (77235fa06 the compiler,
  0409646cb std, c8e34c1d3 the kernel, 2c5fd6bbd two checks,
  2f57c30fd (P)'s bounds, and the commit of these lines; each step's
  entry says what was wrong, how it was shown and what holds now):
  - Step 3, the compiler: an export inlined where arenas switch, a
    plugin's arena, a stack arena unprobed, E9001 for code that does
    not survive, the probe of `ensure_compiler.sh`, an unknown
    `--report=`'s stray line and `@arenaSwitch`'s narrow arguments,
    and `@cycles`' join, which `tests/run_threads.sh` now finds in the
    program's bytes. The fixed point: 1,923,376 bytes (1,921,880 at
    274bf6c9d), stage 2 and stage 3 the same.
  - Step 4, the kernel: the round's order (the finding above), the
    switches, and the call: (P) recorded again, every bounded figure
    within step 1's bounds again (the `-smp 1` call 4,120, step 1's
    bound 4,130). A record of (P) lowers a bound and never raises it
    now, and the file holds step 1's bounds of the `-smp 1` call and
    fault again (4,130 and 9,277; 2f57c30fd).
  - Step 6, std: a full thread arena's crash, std.turns' main frame,
    `framesOn`, the GPU record, host.brixos's handles, the gate's wake;
    RT 5.2's count (73 made safe, 13 left) and step 10's `sigaction`;
    the Android packages' text (+7,272 bytes against f1f49e04d).
  - Outside the steps: `tools/check_brix_lock.sh` prints an empty line
    before its log's end mark (the review saw the mark taken into the
    compositor's unfinished line once); (S)'s verdict names both halves
    when both fail. The figures that the tree does not give (448 and
    442 runtime tests, Nebula's 148,816 bytes and 30 frames) say which
    they are now. `check_bootstrap.sh`'s mlx0 step stays red as at
    f1f49e04d (mlx0's own parse; step 6's gate is the script's other
    three steps, its entry says so).
  - (S)'s brixOS half recorded again at 274bf6c9d with the settle's
    code (`--record --brix`; its two runs agree figure for figure),
    since step 6's `file` is cheaper now: 1,268.41 to 1,259.41 user
    cycles a pass (host.brixos's close, step 6's entry). `single-speed`
    338,600,155 to 338,598,400 and `nebula-script` 3,731,566,793 to
    3,731,563,719 (-0.0005% and -0.0001%); `mlx4-build` 4,899,687,174 to
    4,900,258,878 (+0.0117%) on the same fixed input (7d3f688a8's and
    274bf6c9d's compiler sources are the same), +0.0114% with
    274bf6c9d's `host.brixos.mlx` put back, so not the descriptor calls
    but the rest of the settle's compiler and std in the mlx4 that
    builds (not split further). The other operations move by 0.10
    cycles a pass or less either way (`once` 39.96 to 40.00, `sql-mutex`
    104.96 to 105.06, `clock` 286.02 to 286.05; not traced one by one).
    The host's half stays 795380a24's: no host operation changes.
  - Run again on this branch after the settle, on the tree of the
    commit of these lines, each with the compiler it installs
    (1,923,376 bytes; built by itself from these sources, and that
    build by itself, give the same file but for the version and commit
    strings it embeds; how many bytes those are depends on the two
    versions: 71 here, with 2c5fd6bbd's version module; 75 in the review's
    second round, with 60496418b's) unless another is named:
    - (Ic), the base compiler against it: 704 items the same, 0 differ.
      (Is), f1f49e04d's tree against this one: 329 of 704 differ, the
      same 329 items as before the settle (375 the same, 53 refused by
      both, 79 with files that differ outside what is loaded).
    - (P): every figure the record's of c8e34c1d3, median, least and
      most (`-smp 1` call 4,120 in all five phases), run beside (S) at
      a load average of about 3. Recorded again with the bound rule
      (`--record`, beside (S)): every median, least and most the same
      again, the two bounds kept ("kept -smp 1 call_cycles bound 4130
      ... (the median and 1%: 4162)", and the fault's 9,277 for 9,292);
      the check after it: every figure the same, `-smp 1` call 4,120
      against the bound 4,130 and fault 9,200 against 9,277.
    - (S), both halves, twice (beside (P) each time): 71 figures the
      same as recorded (the host against 795380a24, brixOS against
      274bf6c9d's record above), the two runs line for line the same.
    - `tests/run_threads.sh`: all pass (the export at -O0, -O2 and
      -O3, the `@cycles` bytes, the plugin's 2,000 calls and its stack
      arena, the aarch64 switches that do not survive among them).
      `tools/check_std_threads.sh`: the six fixtures, five runs each.
      `thread_table.mlx`: exit 13. The 442 runtime tests: each exits as
      before the settle. `tests/run_std_modules.sh`: 139.
    - `tools/check_bootstrap.sh` with f1f49e04d's compiler and mlx0:
      its steps 1, 2 and 4 pass; the mlx0 step fails with the same 101
      errors in the same order as at f1f49e04d, four of them now 38
      lines lower in `std/src/diagnostics.mlx`.
      `tools/ensure_compiler.sh`: nothing rebuilt.
    - `./mlx build cc` (mlx-cc 3,476,480 bytes, the settled backend
      in it), then `tools/check_brix_all.sh`: 35 of 35
      pass, each on its first run, `check_brix_session` and (P)'s
      `check_brix_passes` among them (41 minutes, begun at a load
      average of 0.67); `check_brix_session` alone after it:
      3 of 3 runs pass, at load averages below 1 (a fourth, cut off by
      a restart of the machine, is not counted).
    - `./mlx build android`: both packages (text 1,582,156 and
      1,430,308). `tools/check_aarch64_encoder.py`: 139 of 139.
      `tools/check_script_pipes.sh` on the six scripts the steps and
      the settle change: PASS.
    - `mlx-codemap`: `layers` 0 against the rules; `cycles` 39, as
      before; `unresolved` in the 81 files changed since f1f49e04d
      names only what it named before the settle and more of the same
      kinds (the atomic orders and operations; `Current`'s `thread`,
      `process`, `t` and `p`, read through the generic
      `PerProcessor`'s `at` and `items` as its `at` and `fill` were);
      `diff f1f49e04d`: 500 added, 371 changed, 39 removed in 81
      files (before the settle 426, 363 and 38 in 71; the one more
      removed is std.leaks' own `mainFrame`).
- **The review's second round, settled** (f6840896d the compiler,
  41eb0863d the kernel, adb27426f std, 8fbe5e9f4 and ba5ac68fe the
  record lines of (S) and (P), and the commit of these lines; each
  step's entry says what was wrong, how it was shown and what holds
  now):
  - Step 3, the compiler: a dead `@arenaSwitch` kept the gate (E9001
    at a bogus `1:1` for aarch64, a probe and "probed on entry" for
    x86_64), "never inlined" unobservable, the `ensure_compiler.sh`
    probe that passed compilers missing parts (and carried the first
    fixture's 13 forward), `-1` as a base, the report against
    `--stack-arena=32768`, the argument counts, and the bytes of
    `@pause` and the probe's page step, which `tests/run_threads.sh`
    now finds in the program. The fixed point: 1,928,712 bytes at
    f6840896d, 1,928,552 now (this round's std/bootstrap under it: the
    seam's wrappers inline, the keep's bound); stage 2 and stage 3 the
    same.
  - Step 4, the kernel: a kernel whose two numberings differ (APART, in
    (P)'s script), a thread let go gives back what it counted
    (`Brief.FIRST`), `thread_table.mlx` run by (P)'s script, the rule as
    built in every text, 54 processors on 144 MiB, the README's sysinfo
    sample, the four raised bounds named.
  - Step 6, std: the keep takes mappings of at most 2 MiB (a kept one
    is cleared whole), the decoders note their threads, the seam's
    wrappers inline and (S)'s `wait` through them, `host.brixos.mlx`'s
    tables set up by nothing (`primed`'s race), the counts in the notes.
  - The checks' records: (S)'s record line says "and the changes on it"
    when the tree had changes, and neither record counts the other's
    file, or its own, as one (two commits: the first record of this
    round found its own host half's file changed). The entry's file
    counts above, and the bytes between a fixed point and its rebuild,
    which depend on the two versions (73 between 8fbe5e9f4's and
    ba5ac68fe's, whose sources are the same).
  - Left open: the export guard is the parser's (step 8's entry says
    so); mlxlibc's `pthread_create` without `noteThreadStarted` (step
    10's); (Is)'s rule for the literals of a function not emitted
    (step 2's tool; below).
  - **(S)**, checked first against its record (795380a24's host,
    274bf6c9d's brixOS, both with 274bf6c9d's fixed input): the host's
    34 operations the same, `wait` 82 now through the seam; brixOS's
    workloads within 0.2% (`mlx4-build` 4,900,304,862 against
    4,900,258,878, +0.0009%) and every operation within its budget,
    `file` 1,211.40 against 1,259.41. Recorded again at ba5ac68fe
    (`--record`, both halves; the brixOS half's two runs the same
    figure for figure), each figure against the record before:
    - The host: the 34 lines the same, the commit line 795380a24 to
      ba5ac68fe (nothing a host operation runs changed: `wait` goes
      through the seam's inlined wrapper, which is the call it made).
    - brixOS: `file` 1,259.41 to 1,211.38 user cycles a pass (-48.03,
      -3.8%): `host.brixos.mlx`'s `prime()`, a call and a load and a
      compare before every descriptor call, is gone (only brixOS runs
      that file; the host's `file` stays 159). `single-speed`
      338,598,400 to 338,578,018 (-20,382) and `nebula-script`
      3,731,563,719 to 3,731,558,365 (-5,354): the same calls in the
      whole programs (not traced one by one). `mlx4-build`
      4,900,258,878 to 4,934,745,382 (+0.70%): the fixed input is now
      ba5ac68fe's compiler sources, where it was 274bf6c9d's (step 3's
      second round in the compiler, this round's std/bootstrap under
      it); on the old input the same mlx4 takes 4,900,304,862 (above).
      The other 33 operations move by 0.06 cycles a pass or less
      either way (`turn` 87.00 to 86.94, `sql-mutex` 105.06 to 105.00,
      `wait` 253.04 to 253.02, `lock` 53.01 to 53.02; not traced).
  - **(P)**: run on 8fbe5e9f4's tree, every bounded median within its
    bound, then recorded again at ba5ac68fe (the record's figures the
    run's, run for run). Against c8e34c1d3's record, at `-smp 1`: call
    4,120 to 4,119 (4,118 to 4,119), fault 9,200 to 9,203, interrupt
    10,676 to 10,671, idle 5,456 to 5,469, scan 9.76 to 9.73, deadline
    and tell the same; `user_cycles` 950,273,646 to 950,267,790
    (-5,856), `workload_user_cycles` 3,182,192,877 to 3,172,222,040
    (-0.31%), faults 19,042 to 19,028, calls 814,047 the same. A run of
    phase 0 before `host.brixos.mlx`'s change (41eb0863d's kernel) gave
    the record's figures (call 4,120, `user_cycles` 950,273,646,
    `workload_user_cycles` 3,182,195,418, faults 19,050): the kernel's
    change moves nothing; `prime()`'s going does (the workload's
    programs run fewer instructions, and `ls` for one is 352 bytes
    shorter, which the call that starts it copies). At `-smp 4`: call
    12,281 to 12,258, fault 14,519 to 14,507, `user_cycles` 950,322,770
    to 950,307,758, `workload_user_cycles` -0.19%, faults 19,051 to
    19,038; the said figures that follow the processors' timing
    (interrupt, idle, scan, deadline and tell entries and passes,
    quiet ticks) within their spread of before. Bounds the rule lowered:
    `-smp 1` interrupt 10,783 to 10,778 and scan 9.86 to 9.83, `-smp 4`
    call 12,404 to 12,381, fault 14,665 to 14,653 and runnable 20.85 to
    20.84; kept: `-smp 1` call 4,130, fault 9,277, idle 5,511.
  - Run on this branch after the settle, each with the compiler it
    installs (1,928,552 bytes, ba5ac68fe's fixed point):
    - (Ic), the base compiler against it: 704 items the same, 0
      differ. (Is), f1f49e04d's tree against this one: 329 differ, the
      same items as the first round's (375 the same, 53 refused by
      both, 79 with files that differ outside what is loaded).
    - `tests/run_threads.sh`: 37 checks pass. `tools/check_std_threads.sh`:
      the seven fixtures, five runs each. `thread_table.mlx`: exit 13
      (and in (P)'s script). Tests 422 and 424: exit 13.
      `tests/run_std_modules.sh`: 139.
    - `tools/check_bootstrap.sh` with f1f49e04d's compiler and mlx0:
      its steps 1, 2 and 4 pass; the mlx0 step fails with the same 101
      errors in the same order as at f1f49e04d (its closure taken from
      f1f49e04d, the line numbers of four of them in
      `std/src/diagnostics.mlx` aside). `tools/ensure_compiler.sh`:
      nothing rebuilt.
    - `./mlx build cc` (mlx-cc 3,476,528 bytes), then
      `tools/check_brix_all.sh`: 35 of 35 pass, each on its first run
      (49 minutes alone, begun at a load average of 0.74), among them (P)'s
      `check_brix_passes` and `check_brix_smp_many` ("128 processors on
      144 MiB: 54 run").
    - `./mlx build android`: both packages (text 1,582,036 and
      1,430,188, 120 bytes fewer each than after the first round; not
      split). `tools/check_aarch64_encoder.py`: 139 of 139.
      `tools/check_script_pipes.sh` on the six scripts the steps and
      the settle change: PASS.
    - `mlx-codemap`: `layers` 0 against the rules; `cycles` 39, as
      before; `callers` of `noteThreadStarted`: the two decoders'
      `startWorker` and three fixtures; `unresolved` in the changed
      files names only the kinds it named before (the atomic orders,
      `PerProcessor`'s `at`, the target's `os`).
- **Open**, as each step left it: step 3's (the barrier's
  no-forwarding property has no program that fails without it; an
  `alloca` with a byte count writes the fill word unseen by
  `forwardLoads`; mlx-cc's frames are never probed;
  `stack_hole_runtime` on Linux only until step 8); step 4's (a
  process-directed signal to a zombie is dropped and `setAction`'s
  discard acts on the calling thread's view, to be decided with more
  threads; `Scheduler.views` duplicates `linux_threads`' pointer;
  whether a further processor should be budgeted all 15 thread slots
  before step 7 uses them; no script ran `thread_table.mlx` until the
  second round); step 6's (`threadId()` 1 on brixOS until step 8; a
  clone child has no alternate signal stack; the crash handler's fill
  moves in a shared arena; std.leaks' first 8 KiB; the splash's bands
  without `noteThreadStarted`); step 8's, from the second round: the
  export guard (`Loader.parsedArenaSwitch`) is the parser's, so once
  std has an `@arenaSwitch` no export of a program that imports std is
  inlined (step 8's entry says so); step 10's, from the reviews:
  mlxlibc's `sigaction` on brixOS registers handlers from any pthread,
  without the lock word RT 5.2's row asks for before X0 runs pthreads
  there, and its `pthread_create` does not call `noteThreadStarted`,
  so a C program's large frees stay unkept; step 2's, from the second
  round: (Is) says "no function: the literals of a function that is not
  emitted" whenever the string literals' length changes and no
  function's size does, also when a function of the same size changed
  beside them (a `SPIN` of 41 in `contended` with a dead literal added:
  the line names the literals, its first difference `contended`). The
  mlx0 step of `check_bootstrap.sh` fails as at the base (mlx0's own
  parse, outside the plan).

#### Step 7. K2: one space on several processors, and the thread calls

The step with which a second thread exists. **The rule** (RT 1.7):
while an older translation of a page may survive on a processor that
has not answered since a change, the kernel does not reuse the frame,
and nobody gets a new or wider translation of that page. No timeout.

- **Order of the edits.**
  1. `projects/brix/layout.mlx`: `Vector.FLUSH = 0xF4` (0xF0 to 0xF3
     are taken).
  2. `smp.mlx`: `flushEpoch`; per processor `flushWanted` and
     `flushedAt`; `answer()` (take the request, read the epoch, write
     CR3, store what was read), called on the FLUSH vector (in
     `brix_trap` before the lock is asked for, as HOLD is), in every
     turn of `take`'s loop **and once right after the lock is taken**,
     in `holdHere`, and in the flush wait; `unlock` sends the FLUSH
     interrupts this processor noted, after it let the lock go.
  3. `memory.mlx`: held entries (a dropped entry keeps its frame with
     the present bit off; `Space.map` and `back` refuse it); `drop`,
     `release`, `clone` and `copyOnWrite` make *items* (epoch number,
     processors, range, kind, old frame) instead of freeing at once
     when other processors have the space loaded. **A copy-on-write
     break stores the new frame without the write bit, the
     copy-on-write mark kept; the bit is set when the item is reaped**
     (today `copyOnWrite` stores it writable at once; `pin` in
     `native/gpucalls.mlx` calls it and changes with it).
  4. `process.mlx`: up to 8 pending items a process, reaped by whoever
     meets a complete one under the lock; `prepare` for a write
     completes an item in place (the one spot where a processor waits
     for others under the lock); the rule for calls that drop pages in
     place (an exact-address `memory_map` over mapped pages, the break
     lowered, an object's unmap, a branch): the caller is held until
     every processor answered.
  5. `thread.mlx`, `wait.mlx`, `call.mlx`: `WaitKind.memory`, 256
     buckets keyed by (space, address), `outcome` decided once,
     `OutcomeKind.thread_ended`, the exit word.
  6. `scheduler.mlx`: `createThread`, `endThread`; a process's end with
     threads on other processors (they get `Vector.WAKE`, see their
     state and leave; the last processor to leave frees the space); the
     bounds of decision 5.2 (a first thread always finds a slot);
     stop and resume for every thread; `send` decides the event
     thread's word wait `interrupted` and makes it ready; `scan` passes
     over a `HELD` brief; one line in `wakesAlone` (3.6 #19).
  7. `trap.mlx`: after `smp.unlock()` a processor whose thread has a
     flush wait spins until its item is complete, answering its own
     requests; `deliverNative` and `deliverLinux` hand out a decided
     outcome instead of overwriting it with `interrupted`.
  8. `native/threads.mlx` (new): calls 86 to 92; `native/calls.mlx`
     (the table and `dispatch`; `thread_pointer_set` writes the
     thread's FS base); `native/objects.mlx` (kind THREAD = 12, state
     `ended`); `files.mlx` (`Kind.thread`); `native/processes.mlx`
     (`branch` copies the caller alone and holds it; `replace` ends the
     other threads first).
  9. `spec/04-stdlib/os/brix.xml` (the calls, the rules of THREADS
     4.1); `std/bootstrap/os/brix.mlx` (bindings, old syntax).
  10. `projects/brix/tools/threadtest/main.mlx` (new; raw `std.os.brix`
      calls only, so that it fails on the kernel and not on std) and
      `tools/check_brix_threads.sh`.
- **Tests** (`threadtest` part 1 at `-smp 1, 4, 16, 64`; RT 7.2):
  threads until `too_many` (and a new process still starts), then
  1,000 spawn and join rounds; a
  ping-pong on a word; a timed wait; **flushes**: A unmaps a page B
  keeps reading (B faults, never reads a reused frame); **a drop in
  place** (the critic's `fixedmap.mlx`): no write lost in 10^5 rounds;
  **copy on write with three threads** (H5: A breaks a page, C writes
  it and sets a flag, B must not read the old value after the flag);
  the lost wake-up on an exit word that lies on a copy-on-write page;
  two threads fault on one fresh page; **an event against a word wait**
  (`killjoin.mlx`: kill, Ctrl-C and a claimed event reach a main thread
  that joins a thread that never ends); **fetch once** against a thread
  that flips the buffer, a call family each; `process_exit` from a
  worker while eight others spin; `process_replace` from a threaded
  process. `system_info`'s pending flush items go back to 0.
- **A single-threaded program sees**: one load of the processor's own
  flag where it takes the lock; nothing else, because only its own
  processor has its space loaded, so every change frees at once as
  today. Checked by a counter of FLUSH interrupts that stays 0 through
  the existing single-threaded checks, and by (P).
- **Risk.** A flush error corrupts memory silently. The order of the
  steps is modelled (`probes/rt2/epoch.mlx`: 400,000 changes, and the
  reversed order fails at once); real processors see it here first.
- **Open, this step's** (found in review round 2 of steps 5 and 9): a
  program's text is writable. `Process.loadSegments` backs every
  segment's pages writable whatever its flags, so a write to a
  function's bytes goes through and the program runs on (a probe's
  branch wrote a byte of its own text and exited 42, on 00960717d's
  kernel and on `threads/a59`'s). With one thread a process it harms
  only the program itself; once threads share a space, one thread's
  stray write changes the code another runs. Before the thread calls:
  the pages of a segment without PF_W are made without the write bit,
  so that a write to them ends the program as a write to a read-only
  mapping does.
- **As built** (on 09152beb, 2026-12-14; branch redesigned-spoon,
  moved onto e533e75b7 the day after). What was settled on the way:
  1. **The numbers.** The calls are 88 to 94 (3.6 #27): 86 and 87 were
     taken since.
  2. **The text first.** `Process.loadSegments` clears the write bit of
     every page of a segment without PF_W, then sets it again for the
     pages of the writable ones (a page two segments share stays
     writable). mlx4's programs have a text segment (R E) and a data
     segment (RW), a page apart.
  3. **A held entry names its change.** Above the frame's address it
     carries the slot of the change that holds it (3 bits). Two changes
     of one process whose ranges overlap would else free each other's
     frames: a later one can be complete before an earlier one (each
     asks the processors that had the space loaded when it was made),
     and a walk of its range would free what the earlier one still
     holds.
  4. **`Space.map` does not refuse a held entry.** Who may meet one
     looks first: `Process.fault` at the page (`Space.slotOf`, one walk
     of the tables where there were up to three) and at each page it
     makes around it, `prepare` and `prepareRead`. A test in `map` was
     every fault's, sixteen times.
  5. **Who is asked.** `Process.elsewhere`: a process with one thread
     and none that was ended from another processor and is not left yet
     asks nobody without a look at its set (`checkLoaded` held the
     kernel to that until step 27); else the set less this processor
     (`processors.Mask.anyBut`, written out: `firstBut` was some 140
     instructions a change).
  6. **The interrupts** go where the kernel is let go (`smp.letGo`), as
     planned; an entry looks at one word that says whether a flush is
     asked of any processor (`flushAsked`) before its own.
  7. **The hold** is the process's for the length of the entry
     (`heldNumber`, `heldAsked`: set by the change, taken by trap.mlx's
     `after` and the fault path into the thread), then the thread's
     (`flush`). `brix_trap` waits after the unlock (`held`: a hundredth
     of a second at most, then the kernel again and the processor to
     another thread, the brief HELD). One hold an entry: a second
     completes the first in place.
  8. **Calls that wait first** answer `wait.AGAIN` inside the kernel:
     the frame goes back to the SYSCALL and the thread waits for the
     change on its way out. An exact-address map over pages of a change
     that is not complete, the break raised over them, and any change
     that finds all 8 slots taken (it waits for the oldest). A fault
     with 8 waiting waits the same way. What cannot be made again (an
     unreserve, `thread_exit`'s range, a branch's narrowing) completes
     the oldest in place.
  9. **A thread ended or stopped from another processor** says so in a
     byte of its record (`notice`), which the entry has at hand: an
     entry that finds nothing pays one load, not a call. Its brief says
     REMOTE and its process counts it (`leaving`) until its processor
     left it; `process_replace` waits on that count (WaitKind.alone),
     not on a walk of the table, which a pass may not make.
  10. **A process's end with threads elsewhere**: its descriptors go at
      once, its space with the last processor that has it loaded
      (`lingers`: `leaveEnded` asks `elsewhere`), and its slot is not
      another's before (`gone`).
  11. **Found by threadtest at -smp 16** and fixed: an idle processor
      remembers the slot of the thread it ran last. When that slot was
      another thread's by then, and that thread was ended from a third
      processor while it ran, the idle one freed it at its next look
      for work (`leaveEnded`), and `process_replace` went on and freed
      the space under the processor that still ran on it ("the loaded
      set of process ..." and a fault of the kernel's own). A processor
      now knows whether it is on its thread (`Current.on`). Before this
      step only the processor that ran a thread ended it.
  12. **Events.** A thread that is not the one the process's events go
      to takes only a fault. `events_take` hands out any queued record,
      as before: a program that polls it can take a stop before the
      kernel acts on it (threadtest's stop case routes what its upcall
      takes).
  13. **Not read yet**: the longer start record's priority, domain and
      energy (K4b); `memory_wait`'s flags but 1 (`unsupported`) are
      `invalid` until their steps; `thread_yield(id)` checks the id
      (`not_found`) and yields to whoever is next (the scan is round
      robin until K2c); the waiters of a word are woken the longest
      waiting first (priority order: K3). `system_info` counts the
      changes that wait, not which processor has not answered.
  14. **`process_replace`** looks at the program and the start block
      before it ends the other threads: a replace that cannot begin
      leaves them.
  15. **The counters**: `system_info` has three more words (28): flush
      interrupts taken, changes that asked another processor, changes
      waiting. sysinfo says them; `check_brix_smp.sh` holds them at 0
      for programs with one thread.
- **Measured** (QEMU 8.2.2, TCG): `tools/check_brix_threads.sh`, 36
  lines a run, at `-smp 1` (0 flush interrupts, 0 changes), `4`, `16`
  and `64` (about 100,000 changes each, the 100,000 drops in place; 0
  waiting at the end): 1 min 42 s for the four on a host with two
  processors. (P) against the record as it stands, nothing recorded
  again: `-smp 1` a system call 3,975 to 4,004 cycles (bound 4,015), a
  fault 9,191 to 9,041, an interrupt 10,417 to 10,385, an idle take
  5,326 to 5,127; `-smp 4` a system call 12,055 to 12,109 (bound
  12,176), a fault 14,456 to 14,328. The plan's "one load where it
  takes the lock; nothing else" did not hold: an entry pays 34
  instructions (`check_brix_costs.sh`: umask 2,249 to 2,283), for the
  word at the take (7), the interrupts noted at the unlock (4), the
  thread's byte and what brix_trap does with it (10), whether the call
  left its thread waiting (7), the thread calls' place in the dispatch
  (3) and 3 more. That is 0.7% of the mean call and 1.5% of the
  cheapest, so **`tools/brix_costs.expected` is recorded again and its
  bounds rose** for umask, memory_region (+34), a map (+35) and an
  unmap (+93: it asks whether another processor has the space loaded);
  a fault, fault-cow, the reads, a branch and a spawn are at or below
  their old bounds. The owner accepted it (2026-12-15, decision 5.1):
  1.5% is fine to begin with, and the entry is made cheaper later.
- **Run and open**: docs/STATUS.md, "Smart Threads, phase A: step 7".
  `tools/check_brix_all.sh` passes but for `check_brix_build`, which
  fails on 09152beb too, and `check_brixfs_fuse`, which this machine
  cannot run; (I) and (S) were not run.

#### Step 8. S1b: untyped `std.sync`, `std.thread`, an arena per thread

- **Delivers.**
  1. **The brixOS seam**: `std/bootstrap/os/wait.brixos.mlx`
     (`memory_wait`, `memory_wake`, `thread_yield`);
     `pages.brixos.mlx`'s `sleepOn`, `wakeOne`, `yield` delegate to it,
     and `pages.release` becomes one call.
  2. **Untyped `std.sync`** outside the closure (`std/src/sync.mlx`,
     `sync/`): the word layer (`wait`, `wake`), `Lock`, `Once.callFn`,
     the parking lot. The four lock copies outside the closure
     (fontconfig, sql, shaping, unicode) become `Lock`; sql's
     `threadId()` stops answering 1.
  3. **`std.thread`** (`std/src/thread.mlx`, `thread/`,
     `thread_os.mlx`, `thread_os.brixos.mlx`): `spawnRaw(start)` on
     call 86 with the 96-byte record (Linux: `@spawnThread`), the two
     mappings of 3.2 from a cache of pairs, the entry that calls
     `@arenaSwitch` first, writes its own block and copies
     `@tlsImage()` (step 9 is in: the thread-local area, below);
     `RawThread` with `join`, `joinUntil`, `detach`: **a join waits on the exit word and then
     gives the pair to the cache; a detached thread caches its own; a
     pair is taken again only when its exit word reads 0**; the thread
     block and the registry (entries never moved: a key stays, a flag
     says live); `current()`, `id()`; the hook
     `threadBlock: ?fn() -> usize` through which the closure reaches
     the block; `Turns` (`begin`, `turn`, `used` on `@arena()`).
  4. `std.crash` names the thread in a report. **`mlx-profile` samples
     every thread** of the program (`PTRACE_O_TRACECLONE`; today it
     samples the main thread, so `mlx-codemap hot` would show a
     threaded program's main thread in a join).
  5. **`Options.arenaSize`: an arena as large as the thread asks** (IF
     5.2, 9.1; 3.6 #25). r15 - r14 is the least 2^k + 8, k from 16 to
     46, that is at least the size asked in bytes; the 8 is the fill
     word. So 1 GiB and 1 GiB + 8 both give the default 1 GiB + 8, which
     0 asks for, and 1 GiB + 9 gives 2 GiB + 8. The least is 64 KiB + 8:
     the 4 KiB header and 60 KiB of values, the first 64 KiB of a
     mapping, which an ending thread keeps (RT 3.1). The most is
     64 TiB + 8, since 64 TiB is the largest power of two the 112 TiB of
     placed addresses hold (step 5's `Process.roomFor`, below the start
     stack); above it `spawnRaw` answers `SpawnError.OutOfMemory` with
     no call. A mapping the kernel refuses (`no_memory`) or Linux
     refuses (ENOMEM) is `OutOfMemory` too, and the stack mapped for
     that spawn is unmapped again (nothing ran on it), so the process's
     mappings are what they were. The arena mapping is the arena's size
     (r15 - r14) and `@tlsImage().length` more, rounded up to a page;
     its base is r14 and page-aligned, so r15 - 8 is page-aligned in
     every arena. **Every 1 GiB + 8 that this entry or step 9's gives a
     std thread's arena (its mapping, its r15, the room step 5's bound
     leaves) is this default**: a thread's own is its r15 - r14, and
     step 5's bound holds one arena of the most, 64 TiB + 8, with its
     area. The cache keeps pairs by stack size and arena size, and a
     spawn takes only a pair of its own two (RT 3.1). The thread block
     holds the arena's end beside the registry key (IF 9.3). With
     `Start.arenaBase` set the caller's `arenaEnd` is the end and
     `arenaSize` is not read. Pool workers (step 26) and task scopes
     take no size: a task runs on the arena of the thread that takes it,
     so a thread of another size that joins tasks or runs `parallel_*`
     bodies gives some runs other room (IF 9.6). The main thread keeps
     `_start`'s 1 GiB + 8 (L13, later); aarch64 has no `spawnRaw` before
     L11 (IF 9.4), and L11 takes the field as it is.
  6. **`std.crash` and an arena's own size.** It recognizes a thread
     arena from r14 and r15 when their span has item 5's `2^k + 8` shape,
     and uses r15 as that arena's end (`std.turns.leftUntil(base, end)`;
     `left` and `end` stay the main arena's). The handler treats an arena
     as full when less than the smaller of 1 MiB and one eighth of its
     values space remains, so a mostly empty 64 KiB arena is not mistaken
     for full. The 64 MiB fixture checks the reported size and worker
     frame; its 64 KiB mode checks the non-exhaustion diagnostic. The
     `std.thread.Turns` API (`begin`, `turn`, `used`) records the current
     `@arena()` and its fill, so a thread releases only its own arena.
     Its plain struct remains unsealed and non-local until L3 supplies
     those markers. A thread-arena report names `std.thread.Turns`; the
     main arena's full-size line remains byte for byte
     unchanged. Before mapping scratch, the handler checks whether the
     crash context's pages are live, so a scratch mapping cannot make
     freed context memory appear valid. When a full arena needs room,
     the handler moves its fill into a 1 MiB room only if that room lies
     below the arena's actual end: the main arena uses the room reserved
     by `install`; a thread arena uses scratch when it fits, then the
     reserved main-arena room when that fits. If neither room fits, the
     report can fail while naming and falls back to `failedWhileNaming`
     with the crash's status. Crash-log timestamps are read into mapped
     scratch, avoiding another arena allocation after a full-arena
     report. This adds no builtin to std.crash's compiler closure.
- **Files.** `std/bootstrap/os/wait.brixos.mlx` (new),
  `pages.brixos.mlx`; `std/src/thread.mlx`, `sync.mlx` and their
  directories (new), `std/src/std.mlx`; `std/src/crash.mlx`,
  `turns.mlx`;
  `std/src/sql/os.mlx`, `os.brixos.mlx`, `fontconfig/mem.mlx`,
  `shaping/memory.mlx`, `unicode/collation.mlx`; `tools/profile/main.mlx`,
  `tools/codemap/profiles.mlx`; `codemap.layers`;
  `tools/check_crash_report.sh`, `check_brix_crash.sh`,
  `check_std_threads.sh`, `check_brix_threads.sh`;
  `std/bootstrap/thread_block.mlx` (new), `std/src/crash_os.brixos.mlx`;
  `tests/threads/crash_full_arena_size.mlx`, `thread_turns.mlx`,
  `sync_park.mlx`, `thread_identity_foreign.mlx`, `files_threads.mlx`,
  `thread_churn.mlx`, `threadlocal_threads.mlx` (new), `raw_threads.mlx`
  and the step 6 fixtures that used Linux calls of their own,
  `stack_hole_runtime.mlx`, `threadlocal_main_runtime.mlx`;
  `projects/brix/kernel/trap.mlx`.
- **Tests**, host and brixOS (QEMU set): `sync_lock_stress`,
  `sync_once`, `thread_arena_isolation` (each thread fills and turns
  its own arena, poison on; the others' values intact),
  `thread_identity_foreign`, `thread_churn` (200,000 threads one after
  the other: the process's mappings stay what they were after the
  first; then 200,000 that alternate arenas of 64 KiB and 4 GiB: they
  stay what they were after the first two), `thread_join_reused_pair`
  (a join that comes after another
  spawn took the ended thread's pair; and a detach after the end),
  **`thread_arena_size`** (threads that ask 0, 1 GiB, 1 GiB + 8,
  1 GiB + 9, 1, 100 KiB and 4 GiB find r15 - r14 to be 1 GiB + 8,
  1 GiB + 8, 1 GiB + 8, 2 GiB + 8, 64 KiB + 8, 128 KiB + 8 and
  4 GiB + 8 and their mappings that long. Each places a value at its
  arena's start, moves its fill to 4 KiB below r15 (`turns.moveFill`),
  places values up to r15, finds `turns.leftUntil` 0, and touches one
  page every 64 MiB in between, so the run makes a few MiB resident,
  not the arenas' 9 GiB; the 64 KiB and 128 KiB threads fill theirs
  whole. Each finds the others' values intact. A 0 and a 1 GiB thread
  one after the other run on one pair, a 4 GiB thread's pair goes to
  no default spawn; 64 TiB + 8 is asked of the system and 64 TiB + 9
  is `OutOfMemory` with no call; on brixOS one arena of 64 TiB fits
  and a second is `OutOfMemory`, the process's mappings after it what
  they were before it), **`crash_full_arena_size`** (a thread on a
  64 MiB arena fills it to its last byte: one report that says
  "64 MiB of values" and names its worker, exit 132, on brixOS too,
  where the handler's values go into the main arena's room; a thread
  on a 64 KiB arena that fails a bounds check with most of it free is
  reported as a failed check), `crash_full_arena_thread` (its report
  names the worker: its arena is not the main one; on brixOS too),
  `thread_turns` (the main thread and a worker turn their own arena
  without affecting the other's live values),
  `tools/check_crash_report.sh` and `check_brix_crash.sh`
  with a full main arena's whole line, today's,
  step 6's four fixtures through `spawnRaw` on brixOS,
  **`files_threads`** (8 threads each create, write, read back and
  close their own 100 files on brixOS: exact contents, no descriptor
  left), C0's `stack_hole_runtime` on brixOS; `tests/298`, `315`
  unchanged; `tools/check_profile.sh` with a two-thread program (both
  threads' functions appear); `tools/check_bootstrap.sh`.
- **A single-threaded program sees**: on brixOS a lock that it finds
  taken waits in the kernel where it spun (with one thread a taken
  lock can only be its own, taken again from an upcall: it spun for
  ever before and waits for ever now);
  the four converted locks change by at most two instructions a pass:
  (S); std.crash's handler reads an arena's length from the fault's
  r15 where it assumed 1 GiB + 8, and a full main arena's report is
  the same line, byte for byte; the rest identical, (Is).
- **`spawnRaw` is a plain `fn` here** and an `unsafe fn` from L1;
  before L1 nothing is checked anyway, so this step waits for no rule.
- **Export guard.** `std.thread` is an explicit module import, not an
  import of `std.mlx`: only a program that imports `std.thread` parses
  `@arenaSwitch`, so programs without threads retain export inlining.
  Programs that do import it keep the parser-wide guard
  (`Loader.parsedArenaSwitch`), which matches the normative rule that
  no export in a program with an `@arenaSwitch` module is inlined.
  Narrowing this conservative gate to surviving switches is a future
  compiler optimization, not a prerequisite for the raw thread API.
- **The thread-local area: step 9's edit, which is this step's** (step 9
  landed first, before `std/src/thread.mlx` existed; spec
  `atomics-tls.xml`, `<TLS>`). `spawnRaw`'s arena mapping is
  1 GiB + 8 + `@tlsImage().length` bytes, rounded up to a page, from a
  page-aligned base, and the thread's r15 is base + 1 GiB + 8 (with the
  4 KiB header of 3.2 the values start later, the end stays there): the
  area's alignments count from r15 - 8, which must be page-aligned. The
  entry copies the **whole** `@tlsImage()` to `[r15, r15 + length)`
  after `@arenaSwitch` and before the body, every time: a pair taken
  from the cache holds the last thread's values, and the image's zeros
  are part of it (`_start` copies less only because a fresh mapping is
  zero). `@tlsImage()` is empty in a program without a threadlocal, and
  then nothing is mapped or copied. Tests: `tests/186_threadlocal_runtime.mlx`
  through `spawnRaw` on both systems (it starts its threads by hand on
  Linux today), `threads/threadlocal_main_runtime.mlx` run on brixOS (its
  `_start` bytes are checked there now, not its run), and a
  `thread_churn` whose threads each find their threadlocals at their
  initial values though the pair was used before.
- **Before std has a threadlocal: the area is the closure's.** A
  program has the thread-local area and the image when any module of
  its import closure declares a threadlocal, used or not (step 9's
  layout; spec `<MainThread>`). One threadlocal in a module std imports
  (`std.thread`'s current thread, an errno) gives every std program the
  area, an image and `_start`'s copy, and changes every (Is) item that
  imports std; review round 1 of the merge measured it with one planted
  in `std/bootstrap/mem.mlx` (a std program 11,320 to 11,400 bytes,
  mapping 1 GiB + 16). This step either keeps std's threadlocals in a
  module a program imports only with threads, or makes the layout from
  the `tls_address` left after optimizing (as the gate already looks),
  so a program that names none keeps `_start` as it is; and says which
  in its (Is).
- Large.
- **As built so far (in progress, branch smart-threads-step8; call
  numbers read +2, 3.6 #27).** Items 1 to 5 are in, without
  `Options`' fields other than `name`, `stackSize`, `arenaSize`:
  - the seam (item 1) as written, `pages.release` one `memory_map`
    with `FIXED`;
  - `std.sync` (`std/src/sync.mlx`): `wait`, `wake`, `yield`, `Lock`,
    `Once.callFn`, and `tryLockWord`, `lockWord`, `unlockWord` for a
    lock word inside another record; the four copies call them through
    wrappers of one `return` each (the inliner takes only those), so a
    lock is still one call; sql's `threadId()` on brixOS is
    `thread_self`, asked once per thread and kept in a threadlocal (a
    mutex's enter is a load: (S) sql-mutex 114 cycles, 290 with a call
    each time);
  - `std.thread` (`std/src/thread.mlx`, `thread_os.mlx`,
    `thread_os.brixos.mlx`): `spawnRaw` and `spawnRawInto` (the same
    with a `Spawned` status: Mlx cannot inspect an error union, IF 0,
    and the tests need the cause), the registry of 8,192 pairs, kept
    pairs taken again by the same two sizes once the exit word is 0,
    `Block` at r14 + 64, `current()` (registry and stack bounds),
    `id()`, `RawThread.join`, `joinUntil`, `detach`, `id`; brixOS's
    entry is one export, `stdThreadEntry`, that calls the thread's
    first steps and `thread_exit`;
  - `tools/profile/main.mlx` samples every thread listed under
    `/proc/PID/task`, with per-thread register and stack reads; samples
    across threads contribute to the same function totals. The
    `profile_two_threads.mlx` fixture checks both worker functions.
  - **std.mlx imports neither module**: a program reaches them as
    `@import("std.sync")` and `@import("std.thread")`, so the export
    guard is not yet keyed on what is left, and only a program that
    imports `std.thread` loses export inlining. That also keeps the
    question of std's threadlocals out of programs without threads.
  - `std.thread.Turns`: a loop's turns on the calling thread's arena
    (r14), never the main one's.
  - **The closure's hook** (`std/bootstrap/thread_block.mlx`, 3.2):
    the header's layout (`Block` at r14 + 64, the park record at
    r14 + 192, the crash context's text at r14 + 1024, values from
    r14 + 4096) and `threadBlock: ?fn() -> usize`, null until
    `std.thread`'s first spawn sets it; `current()` there is one load
    and a branch, 0 on a foreign thread. std.crash's `context` and
    `contextAt` write to the calling std thread's block (words 5 and
    6, the text in its header), the globals otherwise; the handler does
    not call the hook (it may run on an upcall's or a signal's stack):
    `faultBlock` takes the fault's r14 and r15, checks a 2^k + 8 span,
    a mapped r14, `Block.end` = r15 and rsp inside the block's stack,
    and reads that thread's context. On brixOS the crash gate's thread
    id is `thread_self` (it was 1). A std thread's report names it,
    after the context line: `  on thread ID "NAME"` (the block's id
    and `Options.name`, which `spawnRawInto` writes to the block's
    `name` before the thread runs; the quoted part only with a name);
    the main thread's report is as it was.
  - **The parking lot** (`std.sync`, 2.6): `Parked` (a park word, the
    list, links, the object waited on), `WaitList` (a lock word and a
    queue: `link`, `grantFirst`, `empty`), `park`, `unpark`, `cancel`.
    A waiter links its record under the list's lock as `WAITING` and
    sleeps on its park word; `grantFirst` unlinks the first record
    still waiting and moves it to `GRANTED` (a cancelled one is
    skipped), and the waker calls `unpark` after the list's unlock;
    `cancel` moves `WAITING` to `CANCELLED` and wakes, and the waiter
    unlinks itself unless a grant did. `std.thread.parkRecord()` is the
    calling std thread's record in its header, null on a foreign one.
  - `raw_threads.mlx` (step 6's fixtures) starts its threads with
    `spawnRawInto` on brixOS, each on an arena of its own, its id word
    cleared when its entry returns; `yield`, `mapped` and `mapArena`
    are its own, so `crash_two_threads`, `crash_full_arena_thread`,
    `heap_large_threads`, `tinypage_threads` (without the count of
    pages kept: brixOS has no residency to read) and
    `diagnostics_threads` run on both systems.
  - `stack_hole_runtime` on brixOS: the hole unmapped, the fault to
    the program's upcall (`upcalls.handle`), which notes the address
    and ends the thread; `thread_create`'s long record starts the
    thread on its arena. `threadlocal_main_runtime` maps its second
    arena with `memory_map` there; `threadlocal_threads.mlx` is
    `tests/186` through `spawnRaw`, on both systems.
  - **The kernel's upcall under two faults** (found by
    `crash_two_threads` on brixOS): a fault of another thread while
    one thread's upcall ran was taken for a fault in the upcall
    itself, and the upcall started again from its stack's top,
    over the first thread's report (which then faulted naming
    frames). Now only the upcall's own thread runs it again; another
    thread gives its processor up (`preempt`) and makes the faulting
    instruction again when it runs next, after the upcall (whose
    report ends the process meanwhile); a trap's (vectors 1, 3, 4)
    is not made again (`projects/brix/kernel/trap.mlx`).
  Not yet: `Options`' other fields. Tests in:
  `tests/threads/sync_park.mlx` (8 waiters, 300 rounds each, grants
  from the main thread and cancels from another racing: each wait ends
  once, granted, cancelled or taken from a token, and the counts add
  up), `thread_identity_foreign.mlx` (the main thread and a thread on
  another's arena are foreign, the hook null before the first spawn, a
  std thread's block through both `current()`s), `files_threads.mlx`
  (brixOS: 8 threads, 100 files of 1,500 bytes each in `/temporary`,
  read back exactly, the lowest free handle slot the same after),
  `thread_churn.mlx` (200,000 default threads on one pair, then
  200,000 alternating 64 KiB and 4 GiB arenas on two more, each
  threadlocal fresh: 8 s on the host), `crash_full_arena_size.mlx`
  (also the worker's own `contextAt` line in its report while the main
  thread says another), `thread_turns.mlx`,
  `tests/threads/sync_lock_stress.mlx`,
  `thread_spawn_raw.mlx` (isolation, the seven sizes, 64 TiB + 9
  refused with no call, kept pairs, 2,000 threads one after the other
  with a threadlocal at its initial value), on the host
  (`tools/check_std_threads.sh`) and in brixOS at every processor
  count (`tools/check_brix_threads.sh`); and
  `tests/support/profile_two_threads.mlx` through `tools/check_profile.sh`.

#### Step 9. L2: `threadlocal`

`ir/lower.mlx` lowers a `threadlocal var` to a new LIR `tls_address`
(the one place that refuses it today); `backend/x86_64/codegen/memory.mlx`
emits `[r15 + offset]`; the object writers carry the thread-local image
(`__mlx_tls_image`, `__mlx_tls_size`); `emitter.mlx` reserves the area
in `_start`, for both systems, only in programs that declare one;
`@tlsImage()`; and **`std/src/thread.mlx`** sizes a thread's arena
mapping for the image and copies it above r15 (if this step lands
before step 8, that edit is step 8's). Not available (E9001) in
plugins, shared objects, freestanding programs and on aarch64 before
L11. **Tests**: `tests/186` becomes a runtime test (two threads count
in their own variable; with step 8 through `spawnRaw`, before it on
Linux by hand); `threads/threadlocal_main_runtime.mlx`; refused:
`threadlocal_plugin.mlx` (E9001). **Single-threaded**: `_start`
identical without a `threadlocal`: (Ic). Medium: it changes the object
writers and the start code.

- **As built** (branch `threads/l2`, on 00960717d; 2026-12-04; the
  compiler and its tests in a89b5dc04, the documents after it):
  - **The compiler.** `ir/lir.mlx`: the opcode `tls_address` (69, after
    `cycles`; arg0 the offset, no operands, not pure, never dropped as
    unread) and `Lir.tlsSize`, `Lir.tlsImage`; `ir/escape.mlx` takes it
    as inert and sharing nothing. `ir/lower.mlx`: a threadlocal's
    address is `tls_address` wherever a global's would be (its site the
    name's token, for the refusals); `layOutThreadLocals` lays out every
    threadlocal of the program the first time one is lowered, and writes
    the image with the constant-image writer; `@tlsImage()` is a
    `[]const u8` tuple of the image's address and length, (0, 0) without
    a threadlocal (`sema/builtins/kind.mlx`, `registry.mlx`,
    `analyze.mlx`). `backend/x86_64/codegen/memory.mlx`: `[r15 + off]`
    fused into the next load or store, `lea` otherwise;
    `codegen/emitter.mlx`: `_start` maps 1 GiB + 8 + `tlsSize` (mmap on
    Linux, memory_map on brixOS) and copies the image to r15 (`rep
    movsb`). `object/symbol_table.mlx` leaves the two read-only globals
    `__mlx_tls_image` and `__mlx_tls_size` out of the constant tables'
    one entry: they are named by their own names, as the runtime's
    symbols are. `driver/pipeline.mlx`: the
    messages, and the gate after optimizing.
  - **Layout.** In the symbol store's order (modules as loaded, then as
    declared); a threadlocal aligned to A is at an offset with
    8 + offset a multiple of A, since r15 - 8 is page-aligned in every
    arena with an area; the size rounded up to 8. At most 65536 bytes
    (a thread's arena mapping is then at most 64 KiB longer, and the
    kernel's bound a known figure; a larger buffer belongs in the
    arena) and an alignment of at most 4096, each refused
    with MLX-E9001 at the name; no type of the language is aligned above
    4096 yet, so that refusal has no fixture.
  - **Initial values** are written at compile time: every byte of the
    area, zeros included, so `undefined` and a zero value are zero bytes.
    What the constant-image writer writes is accepted: integers (wider
    than 64 bits too), floats, bools, enums, optionals, structs and
    arrays of them, and the addresses of functions, string literals and
    constant tables as address words. A call's result and a variable's
    address are refused with MLX-E5001 at the initializer (the message
    says which addresses the image holds). **Round 1** (22eca6386): so
    are values known at compile time that the image writer does not
    fold (a named constant aggregate or an element of one, float
    arithmetic, a comptime call), which E5001's message said were taken
    ("must be known at compile time"), as the spec did; the message and
    the spec's `<Image>` now say what the image holds
    (`threadlocal_named_table.mlx`, `threadlocal_float_arithmetic.mlx`).
    **Round 2** (dc8e5cdfb): a global initialized with a threadlocal's
    address (`var where: *usize = &counter`) built and held the main
    thread's instance for every thread, which no rule said: it is
    MLX-E5001 at the initializer now, and the spec's new `<Globals>`
    says why (`threadlocal_global_address.mlx`); a constant table that
    names one is made again at each use and follows the thread, as
    before. `docs/reference/memory-and-concurrency.md` said a
    threadlocal's value need only be known at compile time; it says
    what the image holds.
  - **`_start`** copies the image up to its last byte that is not zero
    or the end of its last address word, whichever is later; the rest of
    a fresh mapping is zero. The first build copied only up to the last
    byte that is not zero, so an image that ends with an address word
    was copied short (a threadlocal function value last: the program
    crashed); `tests/threads/threadlocal_address_tail_runtime.mlx` holds
    it. A program that declares a threadlocal maps the area even when
    no code uses it (`threadlocal_dead.mlx` on Linux): a threadlocal in
    any module of its import closure, named in code or not (the layout
    is made at the first declaration lowered, not from what is left
    after optimizing), so one in a module std imports would change
    every std program's `_start` and image (+8 bytes mapped and 80
    bytes of a small program, measured in review round 1 with one
    planted in `std/bootstrap/mem.mlx`): the spec's `<MainThread>` and
    SMART-LANG 6.4 say so since round 1, and step 8 weighs it before std
    has a threadlocal (its entry).
  - **Refusals.** MLX-E9001 at the first `tls_address` left after
    optimizing, in a plugin (also `--stack-arena`), a shared object (its
    exports run on the caller's arena, laid out for the caller's
    threadlocals), a freestanding program and for aarch64, each message
    with its reason; a threadlocal only in functions never called builds
    everywhere. On every target: one in a function and an `export` or
    `extern` one (MLX-E9001). An export of a program linked with C code
    reloads the main thread's arena, so its threadlocals are the main
    thread's, whichever thread calls it. **Round 1** (22eca6386): the
    parser took any word after `threadlocal` for `var` (`threadlocal
    const k` was a variable the program wrote; `threadlocal let`,
    `threadlocal 42` and `threadlocal return` built): `var` alone is
    taken, anything else is MLX-E2001 at it ("threadlocal is followed by
    var"; `threadlocal_const.mlx`, `threadlocal_keyword.mlx`). A
    threadlocal of an untyped number with no type written was laid out
    as 0 bytes (a read gave 0, a write went past the area): it is
    MLX-E9001 at its name (`threadlocal_untyped.mlx`). And
    `run_threads.sh` checks with `readelf -sW` that `__mlx_tls_image`
    is the 4272 bytes of main_runtime's image and that no constant-table
    symbol covers it (a compiler without the symbol table's exception
    passed every check before; it fails this one).
    `check_bootstrap.sh`'s step 2 fails when a module of the compiler's
    closure declares a threadlocal or uses the newer builtins (the rule
    of two compiler generations, which step 1 holds only while the
    previous compiler lacks them, and mlx0's step 3 fails at the base
    already). **Round 2** (dc8e5cdfb): in a plugin, a shared object and
    a freestanding program a threadlocal used by no code was refused
    with MLX-E5001 when its value was a function's or a string's
    address (the image writer had no static base there), though the
    rule above says it builds: the image takes the same values on every
    target, its address words zero where the program is not loaded as
    linked, and the driver's gate refuses an `@tlsImage()` left there
    (MLX-E9001 at the builtin) as it refuses a `tls_address`
    (`threadlocal_dead_address.mlx`, `threadlocal_image_plugin.mlx`).
    `check_bootstrap.sh`'s step 2 missed `inline threadlocal var`,
    `noinline threadlocal var` and one after another declaration on its
    line: it takes strings and comments out, matches `threadlocal var`
    anywhere on a line and fails when the stage-1 compiler has the
    symbol `__mlx_tls_image` (each planted form fails, a string with the
    words passes). `ensure_compiler.sh`'s `lowers_threadlocals` said yes
    for a compiler whose symbol table covers `__mlx_tls_image` with the
    constant tables' entry: it reads the symbol with `readelf` and
    builds the dead-address fixture as a plugin (no for that variant
    now). Test 153's list of the builtin registry's names has
    `tlsImage` (it exits 1 with the name misspelt).
  - **Step 8's edit** is step 8's (`std/src/thread.mlx` does not exist
    yet): its entry now says what `spawnRaw` must do for the area.
  - **Tests.** `tests/186_threadlocal_runtime.mlx` (renamed from
    `186_threadlocal_abi_gap.mlx`): two threads started by hand with
    `@spawnThread` on Linux, each on an arena of 64 KiB of values with
    its area after it and the image copied there, count a million times
    in `counter` (5 in the image) and end at 1,000,005, the main thread's
    at 7, each at its own address (built with a plain `var` it fails:
    exit 2 at the address check, 5 without it, the counts mixed).
    `tests/threads/threadlocal_main_runtime.mlx` (an image of 4272
    bytes: each kind of initial value, the offsets, `@tlsImage()`
    unchanged while the area changes, a second arena with its own
    area), `threadlocal_address_tail_runtime.mlx`, `threadlocal_dead.mlx`,
    and the refused `threadlocal_plugin.mlx` (`--plugin`,
    `--plugin --stack-arena`, `--shared`), `threadlocal_freestanding.mlx`
    (x86_64-freestanding, aarch64-linux; it runs on Linux),
    `threadlocal_local.mlx`, `threadlocal_export.mlx`,
    `threadlocal_limit.mlx`, `threadlocal_runtime_init.mlx` and
    `threadlocal_variable_address.mlx`. `tests/run_threads.sh` runs them
    at -O0 and -O2 (main_runtime at -O3 too) with the bytes of `_start`
    (`be b8 10 00 40`, `4c 89 ff b9 ab 10 00 00 f3 a4`, for brixOS
    `b8 10 40 00 00 31 ff be b8 10 00 40 31 d2 0f 05`), a load at
    `[r15 + 8]`, the two symbols' names, and the program without a
    threadlocal at 1 GiB + 8 with no image: 69 checks, 32 of them new.
    The base compiler passes step 3's 37 and the program without a
    threadlocal, and fails the other 30 (the emulator's run is not
    reached). `tools/ensure_compiler.sh` has the
    probe `lowers_threadlocals` (runs, bytes, names, each refusal): yes
    here, no with the base compiler.
  - **Run** with this compiler (its fixed point: stage 1, built by
    00960717d's compiler, stage 2 and stage 3 the same bytes, 1,941,456):
    - (Ic), the base compiler against this one, over the whole list: 703
      items the same (52 of them refused by both), one differs:
      `tests/186_threadlocal_runtime`, which the base compiler refuses
      (`unknown builtin tlsImage`). The disk had 0.2 GB free, too little
      for `check_threads_identity.sh`'s two whole builds, so the list it
      prints was built item by item by both compilers in the tree, each
      pair compared with `cmp` and removed (libmlxcpp.a from each side's
      mlx-cc and mlx-ar). Outside the list, the two Android packages,
      five aarch64-linux programs and mlx4 for aarch64 are the same
      bytes too.
    - The numbered runtime tests: 443, each with the exit status of the
      base's run (step 3's merged tree), and 186 exits 13.
    - `run_threads.sh` all 69; `run_std_modules.sh` 139;
      `check_std_threads.sh` its seven fixtures; `check_bootstrap.sh`
      steps 1, 2 and 4 (the base compiler builds the closure; mlx0 stops
      with the same 101 errors, in the same order, as on 00960717d's
      closure); `ensure_compiler.sh` rebuilt nothing; `./mlx build
      android` (polaris.apk 1,807,673 and vulkan.apk 1,660,157 bytes);
      `check_aarch64_encoder.py` 139 of 139; `check_script_pipes.sh` on
      the two scripts: PASS; the code graph: layers 0, cycles 39.
    - (S)'s host half (`check_single_thread_speed.sh --host` with this
      compiler): each of the 34 operations of `single_speed` the same
      count as recorded at ba5ac68fe (`ok single_speed on this host:
      every operation within the budget`); the large workloads are not
      counted on this host, as before (no processor counter).
    - Not run: `check_brix_all.sh`, (P) and (S)'s brixOS half (QEMU's
      images do not fit on the disk). Every brixOS program, the kernel
      and the tools the image is made of are in (Ic)'s list and the same
      bytes, and so is `single_speed` for both systems; what (S)'s
      `mlx4-build` measures, this compiler for brixOS compiling a fixed
      input, is not: it is for the step's merge.
  - **For step 5 (K2a item 6).** `_start` of a program with a
    threadlocal maps 1 GiB + 8 + up to 65536 bytes (1 GiB + 68 KiB in
    pages at most), and step 8's threads will map as much; the bound
    must leave room for that.

#### Steps 5 and 9 on one branch (`threads/a59`)

Steps 5 and 9 were each built on 00960717d, beside one another.
`threads/a59` is step 9's branch (`threads/l2`, 76348130b) with step
5's (`threads/k2a`, 5fd0c69d9) merged into it (365ad1cb0). The entries
of steps 5 and 9 say what each built and measured against the base;
this one says what holds with both, and which step moves which figure.

- **The merge.**
  - No file of code is changed by both. Step 5 changes the kernel (25
    files of `projects/brix/kernel`, `regions.mlx` new), the boot
    blob, `layout.mlx`, the kinds tool and the new region tool, seven
    files of Nebula (comments), the brixOS README, six brix checks, the
    fetch audit and (P)'s and the checks' records; step 9 the compiler
    (10 files of `compiler/selfhost`), the spec, the reference pages,
    tests/186 (renamed), ten fixtures, `tests/run_threads.sh`,
    `tools/ensure_compiler.sh` and SPEC_CONFLICTS.md. This document
    (git merged step 5's "As built", step 9's and step 9's part of step
    8's entry, each in its place) and docs/STATUS.md are the only files
    both change.
  - One conflict, in docs/STATUS.md, where each step had put its
    section after the one of steps 3, 4 and 6. Both are kept whole,
    step 5's first.
  - The merge changes nothing under `compiler/`, `std/` or `spec/`
    against step 9's branch, so the compiler is step 9's fixed point:
    `tools/ensure_compiler.sh` rebuilt nothing, and the installed
    compiler builds the merged sources into a compiler that builds
    itself to the same bytes (1,941,456 at the merge; review round 1's
    compiler 1,946,000, round 2's 1,946,576). The installed one differs
    from that build only in the 73 bytes of its version module (its
    first stage was built under 00960717d's).
  - `mlx-codemap diff 00960717d`: 267 added, 340 changed, 15 removed in
    58 files, the sum of the two steps' (step 5: 166, 142, 13 in 36
    files; step 9: 101, 198, 2 in 22).
- **Where the two steps meet.**
  - Step 9's `_start` maps a threadlocal program's arena with its area,
    1 GiB + 8 + the area (`memory_map` on brixOS), and step 5's bound
    on the mappings whose place the kernel chooses (item 6) had to leave
    room for it (step 9's last point). On the merged kernel a probe (in
    scratch, not in the tree) built five brixOS programs and ran each in
    brixOS at `-smp 4` and at `-smp 1` (512 MiB, booted as
    `check_brix_regions.sh` boots): an area at the limit (65,536 bytes:
    `_start` asks for 0x40010008 bytes and copies 65,530), the checks
    of `threadlocal_main_runtime` without its second arena (0x400010b8,
    4,267 bytes copied), `threadlocal_address_tail_runtime`,
    `threadlocal_dead` (0x40000010, 1 byte) and
    `threadlocal_main_runtime` itself, whose second arena is mapped by
    Linux's mmap number. Each exits 13, at both counts, with no line of
    the kernel's (no fault, no loaded set found wrong). So the brixOS
    `_start`, which step 9 checked only in its bytes, runs, and
    step 5's bound leaves room for the largest area.
  - (S)'s `mlx4-build` is step 9's compiler, built for brixOS, run on
    step 5's kernel: each step's part is told apart below.
- **(P)**, `tools/check_brix_passes.sh`, against step 5's record
  (9cfc207a9), as `tools/check_brix_all.sh` runs it: every figure is
  the record's: each median, and the least and the most of the five
  phases, at both counts (`-smp 1` a system call 3,981 cycles, a fault
  9,155, an interrupt 10,597, an idle take 5,408, scan_entries 9.69,
  `floats`' user cycles 950,258,488; `-smp 4` a system call 12,072, a
  fault 14,427, runnable and quiet entries 20.63 and 20.66, 1.00 a
  kernel entry each; nested 0). The kernel and the workload's programs
  are the bytes of step 5's branch ((Ic) below: the same from either
  compiler), and a phase's run is deterministic, so no step moves a
  figure here. Not recorded again: tools/brix_passes.expected stays
  step 5's (9cfc207a9), until round 1's kernel changes it (below).
  `-smp 4`'s fault_cycles at phase 3 is 14,579, above the bound
  14,572, as in step 5's record; the median holds.
- **(S)**, `tools/check_single_thread_speed.sh`:
  - The host: each of the 34 operations the same as recorded at
    ba5ac68fe (neither step changes a host operation). Not recorded
    again.
  - brixOS, against ba5ac68fe's record (its fixed input ba5ac68fe's
    compiler sources): single-speed 338,421,458 (-0.0462%),
    nebula-script 3,731,524,596 (-0.0009%) and the six operations that
    enter the kernel 22 cycles fewer an entry (large-65536 -44, file
    -66.04, wait -21.99, tiny-release -65.95, carve-32768 -66.42, clock
    -22.00): step 5's clock, the figures of step 5's own run
    (single-speed exactly; nebula-script 153 cycles below it, where it
    falls among the ticks after a longer `mlx4-build`). mlx4-build
    4,934,800,237 (+0.0011%): step 5's kernel alone had 4,934,561,527
    (-0.0037%), so step 9's compiler builds that input in 238,710 user
    cycles more (0.0048%). Its gate after optimizing is skipped in a
    program without a threadlocal; the rest is the lowering's and the
    builtins' registry's added work, not counted part by part.
  - The brixOS half recorded again at 90f805609 (`--record --brix`, the
    two runs the same figure for figure): its fixed input is now this
    branch's compiler sources, step 9's among them, and mlx4-build is
    4,972,789,403 (+37,989,166, +0.77%, the input's growth);
    single-speed 338,422,280 and nebula-script 3,731,524,443 (822 and
    -153 cycles from the check run: what runs before them changed with
    the input, so they fall otherwise among the ticks, 153 cycles a
    tick since step 5's clock, a system call 164 and a fault 152 (the
    probe of the speed check's header): -153 is one tick, and 822 a
    whole number of none of them, not looked into further); the six
    operations as above, the other 28 within 0.12 of their old figures.
    The check again after the record, both halves: every figure the
    same as recorded (71; single-speed, mlx4-build and
    nebula-script the record's exactly).
- **(I)**, `tools/check_threads_identity.sh` (TMPDIR on /dev/shm):
  - (Ic), the base compiler (00960717d's, the main checkout's) against
    this branch's, on this branch's tree: 705 items, 704 the same (52
    refused by both), one differs: `host/tests/186_threadlocal_runtime`,
    which the base compiler refuses (step 9's); with it excepted, "ok
    (Ic): identity". The kernel and every brixOS program are the same
    bytes from either compiler, so what (P) and (S) run on brixOS (but
    for `mlx4-build`'s mlx4) is the bytes step 5's branch ran.
  - (Is), 00960717d's tree against this branch's, with this branch's
    compiler: 706 items (tests/186 under its old name and its new
    one), 680 the same (52 refused by both, 4 whose files differ only
    outside what is loaded, as many as in step 5's own (Is)), 26
    differ, each a step's own:
    - step 9's 22: `host/mlx4`, `brixos/mlx4` and `host/mlx-cc` (the
      compiler's sources; mlx-cc links the LIR and the x86_64
      backend); the selfhost tests that link the builtins' registry and
      analysis (151 to 158 and 233) or `ir/lir.mlx` (179, 194, 199, 201,
      202, 414, 415, 420); `186_threadlocal_abi_gap` (only in the base)
      and `186_threadlocal_runtime` (only here);
    - step 5's 4: `brixos/kernel`, `host/brix-image` (the blob's chain)
      and `brixos/kinds` (item 2's read into a read-only mapping), as in
      its own (Is), and `brixos/regions`, the new stress (refused in the
      base tree, which has no such tool).

    With the 26 excepted: "ok (Is): identity".
  - Two things of the script were settled on the way (90f805609): the
    list did not name `projects/brix/tools/regions`, a tool a brix check
    builds for brixOS (its own definition of the list), so it has 705
    items on this tree; and `--except` did not reach an item only the
    second tree has (a numbered test added), which counted as differing
    whatever was excepted: an (Is) of a step that adds a test could not
    pass. Before the fix the same run, the same 26 excepted, failed on
    `186_threadlocal_runtime` alone.
- **The base set**, on this branch, with its compiler:
  - The 443 numbered runtime tests, built by this compiler, each with
    the exit status of step 9's run (the base's statuses, and 186's 13).
  - `tests/run_threads.sh` all 69 checks; `tools/check_std_threads.sh`
    its seven fixtures, five runs each; `tests/run_std_modules.sh` 139
    ok (2 skipped, no conformance suite fetched, as before).
  - `tools/check_bootstrap.sh` with 00960717d's compiler and mlx0: the
    base compiler builds the closure (158 modules, not reaching
    `std/src/std.mlx`) and its compiler runs test 397; mlx0 stops with
    the same 101 errors, in the same order, as on 00960717d's closure;
    the layers hold. `tools/ensure_compiler.sh`: nothing rebuilt.
  - `./mlx build android --force` without the build cache: polaris.apk
    (1,807,673 bytes) and vulkan.apk (1,660,157), the same bytes as on
    step 9's branch. `tools/check_aarch64_encoder.py`: 139 of 139.
  - `tools/check_script_pipes.sh` on the nine scripts the two steps and
    this branch change: PASS. `tools/check_docs_coverage.py`: the 113
    test-coverage failures of step 9's branch (fixtures no page cites),
    the same list, none new.
  - `tools/check_brix_all.sh` (with `check_brix_fetch` and
    `check_brix_regions`, step 5's): 37 of 37 pass, each on its first
    run: 36 in one run (52 minutes), and `check_brix_libc`, which said
    "skip" there because this worktree had no mlx-cc (`./mlx build
    cc`), alone after it was built.
  - The code graph: `layers` 0 imports against the rules, `cycles` 39
    (as at the base), `unresolved` on the 57 touched files of code: in
    step 5's files only the names a copy of 00960717d gives for the
    same files; in step 9's compiler files none; in tests/186 the
    atomic ordering names, as in the base's tests 295 and 298 (a limit
    of the graph).
- **The review's first round, settled** (19 findings: 17 fixed, 2
  left open as no step's of these two; 22eca6386 the compiler,
  6aa8e430f and f0b2143a0 the kernel, bbd7fceee the fetch check,
  eb4d74d7a the cost check (new), 617f773d9 the speed check's header,
  7e0c8aad4 (P)'s record, 274c8aa2d (S)'s, d249917b5 the cost record's
  header, and the commit of these lines; step 5's and step 9's entries
  say what was wrong, how it was shown and what holds now, each under
  "Round 1"):
  - Step 9, the compiler (22eca6386): `threadlocal` takes `var` alone
    (MLX-E2001; `threadlocal const` was a variable the program wrote);
    a threadlocal of an untyped number without a type is MLX-E9001 (it
    was 0 bytes); E5001's message and the spec's `<Image>` say what the
    image holds; `run_threads.sh` (75 checks) holds the image's symbol
    with `readelf`; `check_bootstrap.sh`'s step 2 refuses a threadlocal
    or a newer builtin in the compiler's closure; SPEC_CONFLICTS.md no
    longer says the brixOS area never ran; the area is the closure's,
    said in the spec and SMART-LANG and weighed in step 8's entry.
  - Step 5, the kernel: a read makes only the pages it writes
    (`Process.prepareRead`; a 16-byte read into 256 pages shared after
    a branch copied 256), and a count is bounded before it is multiplied
    (`Process.fits`, readv's 1,024; poll and readv stopped the kernel,
    events_take took the kernel's half) (6aa8e430f); the region table
    refuses only at 32,768, without a pack, takes its frames unzeroed
    and maps at its end without a search (f0b2143a0), its stress with a
    phase that maps into a full table's middle; `check_brix_fetch.sh`
    finds a second read through `User.once`, `User.fetch` and a read
    helper (seven of ten planted, the three it cannot said)
    (bbd7fceee); `tools/check_brix_costs.sh` holds 32 figures call by
    call (eb4d74d7a), which step 5's "A single-threaded program sees"
    now gives; floats' -84 is said; a tick adds 153 to the user
    counter, a system call 164, a fault 152 (617f773d9, by a probe at
    this kernel and at 00960717d's, 175, 186 and 174 there).
  - Left open, no step of these two: a module-level
    `const IMG = @tlsImage()` is refused by the backend
    (MLX-E3004, an unresolved `.m0.IMG`), not by a diagnostic of its
    own: the compiler's constants at module level, which do the same
    with `const C = @cycles()` under 00960717d's compiler, a defect of
    the compiler's that no step of this plan owns. And
    `check_bootstrap.sh`'s step 3 (mlx0 does not parse the closure:
    the same 101 errors, in the same order, on 00960717d's tree and on
    this one): 93 of them in `std/bootstrap/os/brix.mlx`, at a
    `pub const` inside a struct, which mlx0 does not know, and 8 in
    `std/src/diagnostics.mlx`. The same 101 come at f5a157fd3, before
    step 1, and at 8747520da, master before #34: no step's of this plan.
  - (P), recorded again (7e0c8aad4; a check before it passed, `-smp
    1`'s system call below the least recorded). One phase of each
    kernel tells the commits apart: with 6aa8e430f's files alone on
    3bcd219ed the workload takes 19 faults more (19,027 to 19,046 at
    `-smp 1`, 19,029 to 19,048 at `-smp 4`) and a fault holds the
    kernel 37 cycles more on the mean (9,151 to 9,188; 14,427 to
    14,464): a read no longer makes the pages of its buffer past what it
    writes, and where the program writes them later its own fault makes
    them (about 880,000 cycles in those faults by the totals, about
    46,000 a fault, which the read calls no longer spend; counted page
    by page in review round 2: the 9 copy-on-write faults item 2 had
    taken away come back, and 10 on pages not there yet that the base's
    `prepare` had made, so 10 more than the base); with f0b2143a0 a
    system call 3,981 to 3,975 at `-smp 1`. The record's medians:
    `-smp 1` a system call 3,975, a fault 9,191, 19,038 faults,
    interrupt_cycles 10,610 and scan_entries 9.71 (where the workload
    now falls among the ticks), `floats`' user
    cycles 950,258,488 as before; `-smp 4` a system call 12,065, a fault
    14,468, 19,048 faults, runnable and quiet entries 20.63 and 20.66.
    No bound raised: four kept where the median and 1% came out higher
    (fault_cycles 9,247 and 14,572, interrupt_cycles 10,703,
    scan_entries 9.79), three lowered (a system call 4,015 and 12,186,
    deadline_entries 4.64).
  - (S), both halves against the record: the host's 34 operations as
    recorded; on brixOS single-speed and nebula-script the record's
    exactly, the operations within 0.06, mlx4-build 608 cycles more
    (4,972,790,011): four faults at 152, inferred from the count, as
    with (P)'s. Recorded again (274c8aa2d, `--record --brix`, the two
    runs the same) with this branch's compiler sources after round 1 as
    the fixed input: mlx4-build 4,978,255,003 (+5,464,992, +0.11%, the
    larger input), nebula-script 3,731,524,596 (one tick more, 153),
    single-speed 338,422,280.
  - (I), `tools/check_threads_identity.sh` (TMPDIR on /dev/shm): (Ic),
    00960717d's compiler against this branch's on this tree, 707 items
    (the cost tool and its end program new), 706 the same (52 refused by
    both), `host/tests/186_threadlocal_runtime` differing as before;
    with it excepted "ok (Ic): identity". (Is), 3bcd219ed's tree against
    this one, this compiler: 21 of 707 differ, each round 1's: `mlx4`
    for the host and brixOS (the compiler); what links the parser, 48
    bytes more each (`parseDeclaration`'s check for `var`): Observatory
    for the host and brixOS, `mlx-cheaders`, tests 146, 149 and 150, and
    the sema tests 151 to 158 and 233; `brixos/kernel`; `brixos/regions`
    (its new phase); `brixos/costs` and `brixos/costs-end` (new);
    `mlx-cc`, `brix-image` and `kinds` the same. 00960717d's tree
    against this one: 34 of 708 differ, the merge's 26 and those eight
    (Observatory twice, `mlx-cheaders`, tests 146, 149 and 150, the two
    cost programs); with the 34 excepted "ok (Is): identity" (674 the
    same, 52 refused by both, 4 whose files differ only outside what is
    loaded, as before).
  - The base set, on the settled code (eb4d74d7a to d249917b5; the
    commits after it change only records and comments): the 443 numbered
    runtime tests, built by this compiler, each with the status
    00960717d's compiler gives (347 exit 13; 186 exits 13, refused by
    the base; 418 and 422 compared on this tree, where the base
    compiler's builds exit 13 too, a partial copy of the base's tree
    giving 12 and 3); `tests/run_threads.sh` all 75 checks;
    `tests/run_std_modules.sh` 139 ok (2 skipped, no conformance suite
    fetched); `tools/check_std_threads.sh` its seven fixtures, five runs
    each; `tools/check_bootstrap.sh` with 00960717d's compiler and mlx0:
    the base compiler builds the closure (158 modules, not reaching
    `std/src/std.mlx`, no threadlocal or newer builtin in it) and its
    compiler runs test 397, mlx0 stops as above, the layers hold;
    `tools/ensure_compiler.sh` nothing rebuilt (the fixed point,
    1,946,000 bytes); `./mlx build android --force` without the build
    cache: polaris.apk (1,807,673 bytes) and vulkan.apk (1,660,157),
    byte for byte the ones in the main checkout's `mlx-out`;
    `tools/check_aarch64_encoder.py` 139 of 139;
    `tools/check_script_pipes.sh` on the twelve scripts the branch
    changes: PASS; `tools/check_docs_coverage.py` the 113 failures of
    3bcd219ed, the same list (the five new fixtures are cited);
    `tools/check_brix_all.sh` 38 of 38 (`check_brix_costs` among them):
    20 in a run that the session's time limit stopped, the other 18 by
    name after it; `check_brix_shape` failed twice there at a load
    average of 28 ("no letters on the screen to measure": its screen
    dumps come in the host's time) and passed alone (33 s). That it
    failed for the load was not shown: review round 2 saw it fail at
    loads of 3 to 0.6 and on 00960717d's tree too (two of seven), so it
    fails now and then at any load, which no step of this plan changes
    (the check is the boot screen's, 65034126f; left open, its cause in
    round 2's account below); the code graph: `layers` 0 imports
    against the rules, `cycles` 39, `unresolved` nothing in the 17
    files of code round 1 changes, `diff 3bcd219ed` 48 added, 60
    changed, 1 removed (`Regions.pack`) in 17 files.
- **The review's second round, settled** (25 findings: 23 fixed, 2
  left open as no step's of these two; dc8e5cdfb the compiler,
  0178746be, 366a13315 and b83d3b8af the kernel, e446e93ae the objects
  tool, 5e7c6b747 the fetch check, 35b272db9 (P)'s bounds, a4a31ef07
  the cost check and its record, 61bd6bf02 (P)'s record, 18a5774fa
  (S)'s, and the commit of these lines; step 5's and step 9's entries
  say what was wrong, how it was shown and what holds now, each under
  "Round 2"):
  - Step 9, the compiler (dc8e5cdfb): a threadlocal no code uses, with
    a function's or a string's address as its value, builds in a
    plugin, a shared object and a freestanding program (it was
    MLX-E5001), the driver's gate refusing an `@tlsImage()` left there;
    a global that starts as a threadlocal's address is MLX-E5001 (it
    held the main thread's instance for every thread);
    `check_bootstrap.sh`'s step 2 sees `inline`, `noinline` and a
    second declaration on a line, and the stage-1 compiler's
    `__mlx_tls_image`; `ensure_compiler.sh`'s probe reads the symbol
    and builds the dead-address fixture as a plugin; test 153 lists
    `tlsImage`; `memory-and-concurrency.md` says what the image holds.
    The compiler builds itself to the same bytes in two stages,
    1,946,576 bytes; STATUS.md's a59 section, which gave the merge's
    1,941,456 as today's, gives the three sizes.
  - Step 5, the kernel: a read into an untouched mapping looked at
    every page past what it writes, the kernel held (a native read of
    nothing into 256 GiB took 9.4 s under QEMU, now 25 us), and seven
    calls that write less than they are given made all of it (256
    pages shared after a branch copied each; now 1) (0178746be); that
    first form of the tail's walk made a read into 256 copy-on-write
    pages 44,281 cycles, above round 1's 38,663, so a page table is
    looked at once now (`Space.tableOrGap`, `Space.firstToLook`):
    18,911 (b83d3b8af). Item 2 names what the 238 entries, the 9 faults
    and floats' -84 were (counted fault by fault on kernels of the base
    and of item 2) and round 1's +19 is split (9 copy-on-write, 10 not
    there); item 5 says that 4,096 objects take 66 processes or more,
    which the table holds from 26 processors on (at `-smp 32` a chain
    of branches held 4,096 at depth 71 and the next object was
    no_memory: run in round 2, not a check); "A single-threaded program
    sees" gives the cost check's image and the boot's hold as they
    reproduce, and the reads.
  - Step 5's checks: `check_brix_fetch.sh` (5e7c6b747) keys a helper's
    read by the address it reads, follows a Linux path three calls
    down, fails on a payload or room in a local, on `@ptrCast` and
    `@bitCast` to a pointer and on a `User` read no prepare before it
    covers: the review's ten plants and five more fail it, the tree
    passes. (P) holds the entries inside a hold at 0 at both processor
    counts (35b272db9: a kernel whose reads prepare no page takes 28 at
    `-smp 4`, which passed before). The cost check (a4a31ef07) measures
    reads, the faults that make 16 pages or copy one, a fixed map and
    its unmap among the regions and a full directory: 78 figures, each
    least and median held; the review's plant (a loop in the read's
    bound, `removeAt` spinning per moved record, `leafFor` linear)
    fails it 53 times.
  - Found outside the two steps and fixed, small and in the kernel
    step 5 changes (366a13315, each older than both steps): a branch
    or a spawn with no descriptor free answered too_many while its
    child ran with no parent that could wait for it (now no process is
    made; three lines of `check_brix.sh`'s objects tool, which the
    previous kernel fails); a Linux `MAP_FIXED_NOREPLACE` map replaced
    what was there (now -17, EEXIST); accept with an address it cannot
    write answered -10 and kept the descriptor it opened (now -14, the
    descriptor closed). (P)'s first run of round 2 then found the
    objects tool's wait for that child: a loop of clock reads, 129,000
    calls more in its workload; one wait with no item sleeps until the
    deadline now (e446e93ae).
  - Left open, no step of these two: a program's text is writable
    (`Process.loadSegments` backs every segment writable; a branch
    wrote a byte of its own text and exited 42 on 00960717d's kernel
    and on this one): step 7's, before threads share text (its entry
    says so). And `check_brix_shape.sh` failing now and then ("no
    letters on the screen to measure"), whose cause is found and is
    the boot screen's: each failing run's screen dump is black, every
    byte, ignition having drawn one frame before it was told to quit,
    and each passing run drew two (30 runs taken in turn on
    00960717d's tree, 7e42be17b's and this one: 7 of 10 passed on
    each, at loads of 0.3 to 1.3 with no other QEMU running). The
    splash draws its first frame at its time 0, which its fade-in
    makes black (`scene.mlx`, `smoothstep(0.0, 0.5, time)`:
    `ignition-host --at 0` draws every pixel black, `--at 0.9` the
    letters), and at one processor the next is due three frame costs
    later (`share` 3.0, about 0.9 s). impulse lets the service that
    takes the screen start no sooner than 3 s after it spawned the
    splash (`SPLASH_MINIMUM`), a time that includes the splash's own
    start before its clock; the splash was told to quit 0.5 to 1.0 s
    into its clock in the failing runs, 1.2 to 1.5 s in the passing
    ones, and the black frame is then the picture that stays. Over the
    round 29 of 38 runs passed on this branch's tree (both tries in
    `check_brix_all` at its end failed) and 25 of 28 on 00960717d's.
    The check, the splash and impulse's minimum are the boot screen's
    (65034126f), no step's of this plan; round 1's account, which put
    it down to a load of 28, says now that this was not shown.
  - (P), recorded again (61bd6bf02; the check before it passed, six
    medians below the least recorded): the workload's objects tool has
    a phase more (366a13315) with a 300 ms wait (e446e93ae). At `-smp
    1` 814,049 calls to 814,187, 827 interrupts to 858 and the idle
    loop taken 170 times to 201 (the wait's ticks), so interrupt_cycles
    10,610 to 10,417 and idle_cycles 5,408 to 5,326 on the mean; 19,038
    faults to 19,044; a system call 3,975 and a fault 9,191 as before;
    floats' user cycles 950,258,488 to 950,258,530, one digit more
    printed by the sysinfo that opens its window (the idle loop's
    cycles, 919,284 with the tool's old clock loop and 1,070,434 with
    the wait; runs with sysinfo's outputs kept, in which b83d3b8af's
    kernel moves nothing and 194 bytes more kernel text nothing). At
    `-smp 4` a system call 12,065 to 12,055 and a fault 14,468 to
    14,456. No bound raised: both fault_cycles bounds kept, floats'
    range kept by hand (the record's top came out 43 higher), six
    lowered.
  - (S), both halves against round 1's record: the host's 34
    operations as recorded; on brixOS single-speed and nebula-script
    exactly, the operations within 0.09, mlx4-build 328 cycles more
    (4,978,255,331): 24 of them round 2's compiler (the same kernel
    running an mlx4 of round 1's two compiler files gave 4,978,255,307)
    and 304 the kernel's, two faults at 152, inferred from the count.
    Recorded again (18a5774fa, `--record --brix`, the two runs the
    same) with this branch's compiler sources after round 2 as the
    fixed input: mlx4-build 4,982,461,222 (+0.084%, the larger input),
    single-speed 338,422,280, nebula-script 3,731,524,443 (one tick
    fewer, as at the merge). Checked against that record at the end of
    the round: both halves pass, all 71 figures the same.
  - (I), `tools/check_threads_identity.sh` (TMPDIR on /dev/shm): (Ic),
    00960717d's compiler against this branch's on this tree, 707 items,
    706 the same (52 refused by both), `host/tests/186_threadlocal_runtime`
    excepted as before: "ok (Ic): identity". (Is), 7e42be17b's tree
    against this one, this compiler: 6 of 707 differ, each round 2's:
    `mlx4` for the host and brixOS and test 153 (the compiler and the
    test's list), `brixos/kernel`, `brixos/objects` and `brixos/costs`;
    `mlx-cc`, `brix-image` and `costs-end` the same; with the six
    excepted "ok (Is): identity" (701 the same, 52 refused by both).
  - The base set, on the settled code: the 443 numbered runtime tests,
    built by this compiler, each with round 1's status (347 exit 13;
    the list the same line for line); `tests/run_threads.sh` all 85
    checks; `tests/run_std_modules.sh` 139 ok (2 skipped, no
    conformance suite fetched); `tools/check_std_threads.sh` its seven
    fixtures, five runs each; `tools/check_bootstrap.sh` with
    00960717d's compiler and mlx0: steps 1, 2 and 4 pass (158 modules,
    no threadlocal or newer builtin, no image in the stage-1
    compiler), mlx0 stops with round 1's errors, in the same order;
    `tools/ensure_compiler.sh` nothing rebuilt (1,946,576 bytes);
    `./mlx build android --force` without the build cache: polaris.apk
    and vulkan.apk byte for byte the main checkout's;
    `tools/check_aarch64_encoder.py` 139 of 139;
    `tools/check_script_pipes.sh` on the seven scripts round 2
    changes: PASS; `tools/check_docs_coverage.py` the 113 failures of
    round 1, the same list; `tools/check_brix_all.sh` 37 of 38 in 53
    min (`check_brix_passes`, `check_brix_costs` and
    `check_brix_fetch` among them), `check_brix_shape` failing both
    tries (the boot screen's race above); the code graph: `layers` 0
    imports against the rules, `cycles` 39, `unresolved` nothing in
    the 19 files of code round 2 changes, `diff 7e42be17b` 34 added,
    70 changed, 1 removed (`Process.mmap`) in 19 files.
- **Open** (what each step left open stands, but for what this
  branch closed):
  - Closed here: step 9's runs of `check_brix_all.sh`, (P) and (S)'s
    brixOS half (the disk has room now); its brixOS `_start`, run; step
    5's bound against step 9's area.
  - The brixOS threadlocal probe is not a check of the tree: step 8's
    threads, whose `spawnRaw` maps an area after each arena (step 8's
    entry), are the first to need one under QEMU.
  - (S)'s fixed input is this branch's compiler sources after review
    round 2, so a later step's `mlx4-build` is held against step 9's
    compiler building them.

#### Step 10. X0: threads for C and C++

mlxlibc's pthreads on the native calls, not through the kernel's Linux
layer (RT 4.4). It **needs step 6 as well as step 7**: mlxlibc on
brixOS runs over the closure's os modules
(`compiler/libc/sys_calls.brixos.mlx` imports `host.mlx`, `pages.mlx`,
`upcalls.mlx`), whose tables and lock stubs step 6 makes safe.

- `compiler/libc/pthread.mlx`: `pthread_create` with the 64-byte
  record (no arena for a C thread; the TCB is the thread pointer).
  **The stack's guard is reserved**: X0 maps the stack `GUARD` larger
  and reserves the low page as a region with no pages, as std does
  (3.2). It cannot be faulted in or reused by a later mapping; explicit
  `MAP_FIXED` may replace it. The joiner gives a joinable thread's block
  back, as today.
- `compiler/libc/sys_calls.brixos.mlx`: futex to
  `memory_wait`/`memory_wake`/`memory_requeue`; `gettid` mlxlibc's own;
  `exit` against `exit_group`. `sigaction` takes a lock word of its own around its
  handler table and its `upcalls.handle`/`release` calls: it registers
  upcall handlers from whichever pthread calls it, which RT 5.2's rule
  for `upcalls.mlx` (the main thread registers them; E7008) cannot see
  (step 6's review).
- **What arrives later, and what C code gets until then.** Native
  `FUTEX_REQUEUE` and `FUTEX_CMP_REQUEUE` now wake and move waiters
  atomically; shared futexes and other futex operations remain
  unsupported. A `PTHREAD_PRIO_INHERIT` mutex was a plain mutex until
  the kernel had priority inheritance (step 18: it is one on
  `memory_wait`'s owner and `memory_wake`'s hand over now).
  `sched_getaffinity` answers
  every running processor (today: one), `pthread_setname_np` keeps the name in the
  TCB, and a thread's CPU-time clock answers the process's, until K4a
  (step 11) gives each its call.
- **Tests**: `tools/mlxlibc_check.c`'s pthread section on brixOS
  through `tools/check_brix_libc.sh` with no `linux call:` line in the
  kernel log; a C `malloc`/`madvise` stress on four threads (no lost
  write); **four threads that each write and read back their own
  files (exact contents)**; **one thread that overruns its stack: it
  faults, and the mappings beside it are unchanged**.
- **Single-threaded C programs**: `check_mlxlibc.sh` and
  `check_brix_libc.sh` unchanged; what changes is `pthread_create`'s
  and the futex call's own code, which they do not reach. This is what
  the WebKit port's threads wait for. Medium.

- **As built, branch `smart-threads-step10`.** `pthread_create` uses
  the 64-byte native start record, with the C TCB as its thread pointer
  and its ID word written and cleared by the kernel. A guard hole
  separates the usable stack from the alternate signal stack. The
  brixOS mapping also has room for the entry's 64 KiB mlxlibc stack
  arena and one C-to-libc export, so a requested 16 KiB stack can start
  and call libc. Join gives the mapping back; detach and thread exit
  choose exactly one cleanup owner by an atomic state transition.
  `gettid`, yield and thread exit use native calls; `exit_group` ends
  the process.
- **Waits and compatibility.** `FUTEX_WAIT` and `FUTEX_WAKE` use
  `memory_wait` and `memory_wake`; relative timeouts become monotonic
  deadlines and native statuses become errno values. `FUTEX_REQUEUE`
  and `FUTEX_CMP_REQUEUE` call `memory_requeue`, which compares (when
  requested), wakes and moves waiters atomically under the kernel's
  wait-queue synchronization. Shared futexes and other futex operations
  are unsupported. The generated pthread header declares
  `pthread_mutexattr_setprotocol` and `PTHREAD_PRIO_INHERIT`; the
  protocol selected a plain mutex until step 18. Names are in the TCB, affinity
  reports all online processors,
  and the thread CPU clock reads process CPU time until K4a. Concurrent
  C signal registrations are serialized, and the fault upcall supplies
  SIGSEGV's fault address.
- **Run.** `check_brix_libc.sh` runs the pthread section of
  `tools/mlxlibc_check.c`, four C workers with concurrent malloc and
  madvise and independent file contents, a C++ caller through the C
  pthread ABI, detach and exit cases, and a stack overflow whose fault
  is in the guard and whose neighbor is intact. It checks the kernel log
  for Linux calls. It passes at 1, 4 and 8 processors; the host
  `check_mlxlibc.sh` passes too. The C++ check does not exercise a C++
  standard-library `thread`.
- **Remaining.** K2d must preserve the reserved guard when it starts
  reusing unmapped addresses. `MAP_FIXED` can intentionally replace a
  reservation. The C++ fixture exercises the pthread C ABI, not
  `std::thread` or the C++ standard library.

#### Step 11. K4a: thread control and the thread list

What a raw thread and Observatory need from the kernel before the
smart scheduler exists; no priority classes, no placement by topology,
no pool budget (those are step 31).

- **Delivers.** `thread_set` (94): affinity (honoured by `scan`: a
  processor takes only threads whose set holds it), name, event
  thread, suspend, resume; `thread_get` (95): the same, the record and
  the times (run time, and step 1's user cycles a thread);
  `thread_list` (97): a 128-byte record a thread of any process the
  caller may see, its accounting fields beyond the times zero until
  step 31. Priority, energy, domain and "counted" answer `unsupported`
  until step 31. `sysinfo threads [PID]` prints the list; mlxlibc's
  affinity, names and thread clocks go onto the calls.
- **Files.** `projects/brix/kernel/native/threads.mlx`, `thread.mlx`,
  `scheduler.mlx`, `native/calls.mlx`; the spec and
  `std/bootstrap/os/brix.mlx`; `projects/brix/tools/sysinfo/`;
  `std/src/thread.mlx` (`setAffinity`, `setName`, `times`);
  `compiler/libc/sys_calls.brixos.mlx`, `pthread.mlx`.
- **Tests.** `threadtest` part 1b: a thread pinned to each processor
  in turn runs there and nowhere else; an affinity that names no
  running processor is `invalid`; the list shows a C program's and a
  raw program's threads with their names. (P).
- **A single-threaded program sees** nothing: its set is every
  processor; (P). Medium.

- **As built** (on a98d5cce4, 2026-12-15; the calls' numbers, which the
  text above writes two too low: 3.1's table has them). **The calls are
  96 `thread_set`, 97 `thread_get` and 99 `thread_list`**; 98,
  `system_topology`, is kept and answers `unsupported` until step 31.
  `what` is priority 1, affinity 2, name 3, energy 4, domain 5, counted
  7, event thread 10, suspend 11, resume 12, record 13, times 14, why
  15, as IF 8 has them. **One bit is new: `what | 0x100` says the first
  argument is a thread's id, not a handle** (a thread of the caller's
  own process: `not_found` for any other id). std's and mlxlibc's
  threads are detached and have no handle, and an id and a handle
  cannot be told apart by their values; 0 names the calling thread
  either way.
- **`thread_set`** changes only a thread of the caller's own process
  (`no_right` for a handle to another's, `not_found` for one that
  ended). *Affinity*: the address of 32 bytes, a bit a processor;
  `invalid` when none of them runs the kernel. A thread on a processor
  its new set leaves out moves at its next entry of the kernel, which
  an interrupt brings about; the caller itself gives its processor up
  and is on one of the set when the call returns. *Name*: the address
  of 16 bytes, of which the first 15 up to a zero are kept; a byte that
  is no printable ASCII is kept as "?". *Event thread* (value 0): the
  process's events go to the thread from now on; the Linux view's
  signals that waited for the old one go with them, but a fault's own.
  *Suspend* (value 0): when the call returns the thread is on no
  processor (the caller makes the call again until a thread that ran
  elsewhere has left its processor); a wait it is in goes on and ends
  as it would, and the thread goes on only after the resume; a thread
  that suspends itself returns once it is resumed; twice is once.
  *Resume* (value 0). **A kill resumes the thread a process's events go
  to**, so a suspended process still ends. Priority, energy, domain and
  counted answer `unsupported`.
- **A new thread** may run on every processor and has no name;
  `thread_create`'s flag 2 makes it suspended. `process_branch` gives
  the child's first thread the caller's name and set;
  `process_replace` keeps the set and takes the name and a suspension
  away.
- **`thread_get`** reads the same of any thread a handle names (an id:
  the caller's process only): the affinity as the set's processors
  that run the kernel (32 bytes), the name (16 bytes), the id of the
  thread the process's events go to, whether it is suspended, the
  record (the list's 128 bytes), and the times. **The times are one
  32-byte record**, not RT's pairs a processor: processor time in
  nanoseconds with the turn it runs now, cycles in user mode, when it
  was made, the processor it is on and the one it ran on last (u16
  each). The kernel keeps one sum a thread until step 31 splits it.
  Priority, energy, domain, counted and why answer `unsupported`.
- **`thread_list`** writes a 128-byte record a thread and answers how
  many there are; with 0 for the process it lists every thread of every
  process the caller may see (its own user's; all for user 0), and a
  thread that ended and is kept for a handle is listed as ended. **The
  record as built**: id, pid, state (1 ready, 2 running, 3 blocked, 4
  stopped, 5 ended), the processor it is on and the last one (all ones:
  none), processor time, flags at byte 39 (1 held until a change of its
  space is complete, 2 suspended, 4 its process's events go to it, 8
  its process's first thread), when it was made at 72, the name at 80,
  what a blocked one waits for at 96 (the kernel's kind of wait: 11 a
  time, 12 handles, 14 a word of memory) with the word's address or
  the first handle at 104, how many running processors it may use and
  the lowest of them at 112 and 114, and **its cycles in user mode at
  120**, in bytes the design left reserved. The class, the levels, the
  counts of switches and waits and their times are 0 until step 31.
- **The scheduler.** A thread whose set leaves out a processor that
  runs the kernel has `Brief.PINNED`, and the table counts such threads
  (`Threads.pinned`): while the count is 0, as in every system whose
  programs set no affinity, no pass reads a set and no path is longer.
  `scan` takes a marked thread only when its set has the scanning
  processor; an idle processor of the set is woken for it
  (`smp.wakeIn`), and where none idles a time slice's end on one of the
  set takes it. A suspended thread has `Brief.SUSPENDED` and is passed
  over like a paused one. A thread that must leave a processor from
  another one gets `Notice.AWAY` and an interrupt. (Since step 12 the
  marks are written by the thread table's own functions, which keep
  the ready queue by them: a ready thread that is suspended or paused
  is off the queue, one held to a set keeps its place in it and is
  counted in `Threads.marked`, and `scan` looks at a set only for a
  queued thread that has the mark: "K2c as built" below.)
- **Programs.** `sysinfo threads [PID]` prints the list, a line a
  thread (its name, state and what it waits for, the processor, the
  times, the set it is held to, suspended, first thread, takes the
  events). `std.thread` has `CpuSet`, `setAffinity`, `affinity`,
  `setName`, `name` and `times`; **`times()` answers one `Times`** (run
  time, user cycles, the processor), not IF 5.2's slice of pairs, for
  the reason above. A thread `spawnRaw` starts with a name tells the
  system once, at its start. mlxlibc on brixOS: `sched_setaffinity`,
  `sched_getaffinity`, the pthread functions over them, `sched_getcpu`,
  `pthread_setname_np`, `pthread_getname_np`, prctl's `PR_SET_NAME`
  and `PR_GET_NAME`, and `CLOCK_THREAD_CPUTIME_ID` ask the kernel; the
  process's id names the thread that takes its events (its first), as
  Linux's names its first thread; `pthread_getcpuclockid` is new on
  both systems and gives Linux's number of a thread's clock, which
  brixOS's `clock_gettime` reads the same way. `sched.h` and
  `pthread.h` declare `cpu_set_t`, its macros and the functions through
  mlx-cheaders (`compiler/libc/api/sched.mlx`, `pthread.mlx`); mlx-cc's
  own `sched.h` is `sched-base.h` under a wrapper, as `pthread.h` is.
- **Run.** `tools/check_brix_threads.sh` at 1, 4, 16 and 64 processors:
  threadtest's 19 new lines (a thread held to each processor in turn
  and nowhere else, one on every processor at once, three on one, a
  running thread moved, the caller moved, a branch; a set of none
  `invalid`; names, the record and the list; a thread made suspended,
  suspended while it runs and in a wait, itself, a kill to a suspended
  process; the event thread; the times), `sysinfo threads` saying the
  program's three named threads, and std.thread's
  `tests/threads/thread_control.mlx`. `tools/check_brix_libc.sh` at 1,
  4 and 8: `tests/threads/libc_thread_control_brixos.c`, and the list
  with a C program's threads by the names it gave them. The host:
  `tools/check_std_threads.sh`, `tools/check_mlxlibc.sh` (the clock's
  number and the set against glibc's), `tools/check_cc.sh`. (P),
  `tools/check_brix_passes.sh`, within the recorded bounds: a system
  call holds the kernel 4,010 cycles at one processor before the step
  and after it (the 35 above the recorded 3,975 came with step 10's
  kernel), and 12,153 at four against 12,115 before (bound 12,176).
  `tools/check_brix_fetch.sh` with the calls' reads listed, and
  `memory_requeue`'s two, which step 10 had left out of the list.
- **Remaining.** Priority, energy, domain, counted, why and
  `system_topology`, and the record's accounting, are step 31's. A
  thread's times are one sum, not a pair a processor. A name is ASCII:
  mlxlibc's `pthread_setname_np` with other bytes reads back "?" for
  each. mlxlibc names another thread only when it started it, or it is
  the first thread.

#### Steps 12 and 13. K2c, K2d

- **K2c** (`scheduler.mlx`, `thread.mlx`): **a ready queue** (one
  FIFO, linked through the thread records) whose head `scan` takes;
  ready and to-tell counts; a list of the polled waits that is walked
  only after something pollable changed; a deadline heap. A pass
  becomes O(polled waits) and a switch O(1). Step 27 gives the queue a
  lock of its own and step 31 splits it by class. Test, in the table's
  terms (H7): with every free thread
  slot parked on a word, entries visited **a kernel entry, switches
  included**, are what they are with none. Medium. (P): fewer.
- **K2d** (`process.mlx`): a whole placed mapping, unmapped and with
  its flush item complete, is handed out again, **only in a process
  that has had a second thread**. Test: a threaded program maps and
  unmaps 200 TiB in all and goes on; a single-threaded program's
  addresses are what they were. Medium.

- **K2c as built** (step 12; `thread.mlx`, `scheduler.mlx`,
  `wait.mlx`). The thread table keeps what the passes walk, and its
  writers (`Threads.become`, `block`, `mark`, `unmark`, `reflag`,
  `release`, `use`, `setPinned`, `again`) are the only code that links
  or unlinks a thread, each under the kernel's one lock. There are
  three lines through the records (`next`, `prev`, `Brief.line`): the
  ready queue (`Line.READY`), the polled waits (`Line.POLLED`) and the
  restless waits (`Line.RESTLESS`: what they wait for can come without
  an entry of the kernel); a binary heap of the threads blocked with a
  deadline (`heapAt`); and counts: each line's, `marked` (queued
  threads that are held until a change of their space is complete or
  held to a set of processors), `running`, `alone`, `timed` and
  `worded`. A thread that waits on a word is on no line. `scan` takes
  from the queue's head the first thread its processor may run (the
  head itself while `marked` is 0), `nearestDeadline` reads the heap's
  top, `expire` takes from the heap what is due, `runnableBeyond` and
  `noteQuiet` ask the waits and then answer from the counts (they walk
  the queue only while a queued thread is held), and `anyToTell` walks
  nothing.
  The queue's rules stand as the comment at the head of `thread.mlx`
  (a thread is in the queue exactly when it is ready, not running and
  not passed over; who links and unlinks; a wake against a timeout, an
  end while queued, a change of processors while queued, which keeps
  the thread's place so that step 11's sets and suspend hold) and as
  one function, `Threads.check`, which returns 0 or the broken rule
  and the slot. `tests/threads/thread_table.mlx` calls it after every
  step of a model's random runs, and `system_info` gives its answer
  for a running kernel.
- **Where the plan and the code differ** (K2c; the code wins).
  (1) "Walked only after something pollable changed" is a count:
  system calls and `wait.moved()`, which an interrupt, a fault and a
  change of the display move (`wait.changed`); a call that changes
  nothing a polled wait waits for is taken out again (`wait.calm`:
  clock_read, memory_wait, memory_wake, memory_requeue, thread_self,
  a yield). The polled line is walked only when the count differs from
  the last walk's; the restless line at every look that asks.
  (2) Not in the plan: a look asks no polled wait while its processor
  has another thread at hand. `scan` asks when the queue holds no
  thread but the one that gave way, when a queued thread is held
  (`marked`), and otherwise once the threads queued at the last ask
  have had their turn and two ticks have passed since a whole walk
  (`STALE`); it asks the newest wait first and stops when it has what
  it looks for, and a walk cut short is made again by the next look
  that asks.
  An idle processor's passes ask as before. So with every processor
  busy a polled wait that can go is found up to two ticks later than
  by the round over the table, which asked every blocked thread it
  passed; without this a scan asked every polled wait after any
  system call, and `-smp 1`'s scan visited 16.11 entries a pass
  against the 9.68 recorded. (3) The thread that gave way (a yield, a
  time slice's end) goes behind the threads roused by the same look
  (`Threads.again`, `switchFrom`), so a wait that ended runs before
  the thread that gave way comes round again. (4) "To-tell counts" is
  one flag (`telling`), set where an event is queued and by the first
  processor's tick; while it is set `anyTold` looks at the threads the
  processors are on, and nothing else. (5) `system_info` has eight
  more counters (words 302 to 309; 37 counters, 310 words in all):
  the table's slots and threads, the three lines' and the heap's
  counts, the threads waiting on words, and `Threads.check`'s answer;
  std's `KernelCounters`, `sysinfo` (a line "thread table: ...") and
  the spec's call 52 have the same 37 (45, and 318 words, since step
  27). (6) The test is a `threadtest`
  case, `parked`, in `tools/check_brix_threads.sh`: it measures the
  passes' entries a kernel entry (2,000 rounds of a yield and a
  refused close, so switches are in it), then parks threads of its own
  and of up to 12 branched processes on words until `thread_create`
  refuses, and measures again. It holds the second figure
  to twice the first and one entry, not to the same number: the
  branches and their channels are new polled waits. It also holds
  the kernel's audit of the table at 0 with every slot taken.
- **(P) with K2c**, recorded again (981c8156a; five runs at each
  count). `-smp 1`: `scan` visits 7.58 entries a pass (9.68 before),
  the deadline pass 0.13 (4.56), the to-tell pass 0.00 (3.79); a
  fault holds the kernel 9,031 cycles (9,191), an idle take 5,181
  (5,326), a system call 4,009 (4,010 before the step; the bound
  stays 4,015, the older record's). `-smp 4`: a system call 8,416 (12,055), a fault 9,716
  (14,456), the quiet tick's pass 0.04 entries (20.66), the pass for
  an idle processor 18.84 (20.63: the polled waits it asks and their
  lookups), and, without a bound, `scan` 9.84 (22.46), an interrupt
  6,504 (11,130), an idle take 3,671 (15,201). **One bound is raised
  by hand, the plan's decision of 4.0, made here:** `-smp 1`'s
  interrupt holds the kernel 11,287 cycles against 10,417 recorded
  (bound 10,522, now 11,400). A tick's switch from a thread that gave
  way took 4,678 to 4,935 instructions with the round (two kernels
  with counters built in, 662 such switches a run, never committed)
  and takes 5,917: its scan 3,017 against 2,167 (2.58 polled waits
  asked where the round asked 2.04, an ask about 1,000, the round
  stopping at the first ready thread in slot order; and the heap, the
  change count and the queue's order), 213 to make the thread that
  gave way ready and queued, and 1,563 against 1,425 after the scan.
  "A switch O(1)"
  holds in the entries visited, not in a shorter switch at one
  processor with four waits. Asking nothing at a tick until two ticks
  have passed would bring the figure under the old bound and was left
  out: it adds a tick to every wake at one busy processor.
- **(P) under the compiler of codegen epoch 127** (2026-12-17, recorded
  at 80af14b30): the compiler's later code makes every cost smaller
  (`-smp 1`: a system call 3,595, a fault 8,723, an interrupt 10,175,
  its bound 10,277, below the 10,522 that step 12 raised), and the
  workload's user code takes 430,228,029 instructions where it took
  950,276,896. **A second bound is raised by hand:** `-smp 1`'s
  `deadline_entries`, 0.14 to 0.16 (0.15 measured). The passes read
  the same entries, about 200 a run; a run has fewer ticks (711 for
  861) and so fewer passes (1,359 for 1,521). The kernel of the record
  before (c4ea0f976) gives 0.15 under this compiler too.
- **Run** (K2c; 2026-12-16, QEMU 8.2.2, TCG; all exit 0):
  `./mlx build brix`, `./mlx build kepler`;
  `tests/threads/thread_table.mlx` (exit 13); `tools/check_brix_threads.sh`
  at -smp 1, 4, 16 and 64 (62 lines each, `parked`'s five among them,
  "0 waiting"); `tools/check_brix.sh` (310 words);
  `tools/check_brix_passes.sh --record`, then the check against the
  file. Remains: the queue is one, under the kernel's lock (steps 27
  and 31); a polled wait is still asked, not told (the handles a
  thread waits on are looked up at each ask); the tick's switch at
  one processor (above); the two figures `parked` prints are in no
  kept log (the check deletes its serial log).
- **K2d as built** (step 13; `process.mlx`, `native/threads.mlx`). A
  process is marked at its first `thread_create` (`Process.reuses`),
  and the mark goes with the program (`process_replace` and execve
  load one with a single thread) and with the process; the child of a
  branch starts without it, above its parent's highest placed address,
  and gets none of the ranges given back to its parent (the child of a
  parent that used its addresses up places no mapping, as before the
  step).
  From the mark on, every mapping the kernel places (`memory_map`
  without flag 1, a memory object's, a device's and a file's pages:
  `mmapAt`, `mapShared`, `reserve`) is noted by its extent, the mapping
  and the one page after it that keeps two placed mappings apart, in a
  table of the process (`placed`). Each unmap (`munmap`, `unreserve`,
  `thread_exit`'s range) looks at the extents it reached: one with no
  region left in it goes to a second table (`freed`), made one range
  with the ranges that touch it. A placement takes the lowest range of
  `freed` that holds the mapping and its page, and only then the
  addresses above the last one, as before. Both tables are `Regions`
  (regions.mlx, unchanged): sorted, in leaf frames, 32,768 records at
  most, and they go with the process's memory.
- **When a range is handed out again** is decided under the kernel's
  lock at the hand-out, and the comment above `Process.threaded` gives
  the four conditions. (1) All of its placed mapping is unmapped; the
  regions table is asked, so a part unmapped out of a mapping (std's
  64 KiB hole below a thread's stack) and a region with no pages
  (`memory_map`'s flag 4: mlxlibc's guard below a pthread's stack) keep
  the whole extent out of `freed` while any of the mapping is left, a
  reservation also when it alone is left, and only the program's own
  map at the exact address (flag 1) replaces one: step 10's
  "Remaining". (2) Every processor that ran the space dropped what it
  had of the range: no `Change` of step 7 lies over it (`changeOver`).
  (3) No fault on it is in flight that could go wrong: a fault brings
  an address and is decided against the regions when its processor has
  the kernel, and a thread that waited for a change makes its access
  again; a thread that touches memory another thread unmapped finds no
  mapping or the next one placed there, the program's own race. (4) No
  kernel path holds a pointer into it: a call that waited is made
  again from its start, and what the kernel keeps of a program's
  addresses between entries are numbers it prepares at each use.
- **Where the plan and the code differ.** The designs put a range into
  the list "with its item complete" (SMART-RUNTIME 1.8). As built it
  enters the list at the unmap and is passed by while a change lies
  over it: the same rule, with no list of ranges for each of a
  process's eight changes. The rule is needed as written: a memory
  object's, a device's and a file's mapping write their entries at
  once, over whatever a change still held there. When the addresses up
  to the start stack are used up and the range that fits still has a
  change over it, the kernel completes the change in place
  (`smp.completeFlush`, as for a write of its own) and does not answer
  `no_memory` with room there: `mapShared` and `reserve` cannot send
  their caller to wait and be made again. What a process placed before
  its first `thread_create` is not noted and is never handed out again
  (its first heap, the stack it mapped for its first thread): the
  price of a single-threaded process running none of this. A table
  without room, or without a frame for a leaf, forgets the range, and
  its addresses are not handed out again. The test is a tool of its
  own (`projects/brix/tools/placetest`, `tools/check_brix_places.sh`),
  not a `threadtest` case, so that steps 11 and 12 could change
  threadtest beside it. Not in the plan: `system_info` counts the
  mappings placed at an address given back (its 29th counter, word
  301; `KernelCounters.placedAgain`; a line of `sysinfo`;
  `tools/check_brix.sh`'s count is 302), and the spec's `<Threads>`
  says how mappings are placed. threadtest's `unmap` case (step 7)
  unmapped a one-page mapping under a reader and then mapped 32 pages,
  which are now placed where the reader reads; its page is now the
  first of a mapping of two whose second stays, a hole, which is not
  handed out.
- **A single-threaded program sees** one load and a branch in a
  placement and in an unmap, and its addresses as they were:
  `placetest single` gets 300 mappings each a page above the one
  before, whatever was unmapped, and a terabyte 111 times until
  `no_memory`, and the kernel's count stays 0 (`tools/check_brix_smp.sh`
  holds it there too). `tools/check_brix_costs.sh`, against the record
  as it stands: a map 2,403 guest instructions, 4 more than on the
  commit before the step (bound 2,444), an unmap 3,310, 6 more (bound
  3,338), a branch 57 more of 333,754, a spawn 71 more of 104,988 (a
  process's two empty tables set up and released). (P) within
  `tools/brix_passes.expected`: a system call holds the kernel 4,010
  cycles at -smp 1, as on the commit before the step, and 12,148 at
  -smp 4 (bound 12,176).
- **Run** (2026-12-15, on cbdabcc2f, which has step 11; QEMU 8.2.2,
  TCG, four host processors; all exit 0). `tools/check_brix_places.sh` at -smp 1, 4, 16 and 64: `placetest
  single`'s 3 lines and `placetest`'s 27 at each; 200 TiB mapped and
  unmapped by two or four threads at once in 2.5 to 4 TiB of
  addresses; 13,776 to 15,184 mappings placed at an address given back
  a run; a memory object placed 500 times where a mapping had been,
  read by a thread that kept its processor and never saw the bytes
  from before; a page unmapped and an object placed after it 1,500
  times, 1,072 to 1,410 of them with the page's addresses passed by
  first because a processor had not answered (none at one processor),
  and no frame of a page lost under an object; 400 stacks unmapped by
  their threads' ends and placed again; 33 children that each start a
  thread, place 520 mappings, unmap every second one and end, after
  which the machine's free memory is what it was; the addresses used
  up to the start stack and a mapping unmapped and mapped again at
  once 300 times at its one place; 0 changes waiting at each, 0 flush
  interrupts at one processor. Free memory is compared with 64 frames
  to spare: a fault makes sixteen pages of the test program's own
  stack or arena, and 11 frames went that way in one run of four. Each rule taken out of a copy of the kernel fails the
  check: an extent given back while a region is left in it (the hole
  and the reservation cases, one processor); a range handed out under
  a change (the frames: 4,227 gone at four processors; the reading
  thread alone never saw an old byte in QEMU, its processor answers
  first, which is why the frames are counted); every process marked
  (`placetest single`'s three); no completing in place (the last case,
  at four); a process's tables kept at its end (347 frames gone after
  the children).
  `tools/check_brix_libc.sh` at 1, 4 and 8 processors with
  `tests/threads/libc_guard_reuse_brixos.c`: three pthreads live at
  addresses joined threads' stacks had, 4,500 mappings and 200 stacks
  come and go around them (3,676 mappings and 199 stacks of them where
  one had been at one processor, 1,705 and 37 at four, 1,760 and 26 at
  eight) and none lies over a living thread's guard or stack, a
  fresh mapping reads zero where another was, a stack overflow faults
  in the guard with the byte below it as it was, the thread beside it
  has what it had on its stack, `MAP_FIXED_NOREPLACE` at a guard
  answers `EEXIST` and `MAP_FIXED` replaces it.
  `tools/check_brix_threads.sh` at -smp 1, 4, 16 and 64,
  `tools/check_brix_costs.sh`, `tools/check_brix_passes.sh`,
  `tools/check_brix_smp.sh` (the count stays 0 where every program has
  one thread), `tools/check_brix.sh`, `tools/check_brix_regions.sh` and
  `tools/check_brix_fetch.sh`.
- **Remaining.** A range is handed out lowest first, with no regard
  for which processor's threads had it; step 31's placement may want
  more. The count of a process's placed and given-back ranges is not
  said (only the system's count of placements). A program of the
  Linux view has one thread until step 34, so its addresses are used
  once.
- **Steps 11 to 13 checked together; phase A closed** (2026-12-16, on
  441e7bc21, which has the three steps; QEMU 8.2.2, TCG, four host
  processors). The three were built side by
  side in one night, so their kernel changes were read once as one
  diff (a98d5cce4..441e7bc21: `thread.mlx`, `scheduler.mlx`,
  `wait.mlx`, `process.mlx`, `processors.mlx`, `smp.mlx`, `trap.mlx`,
  `native/`) for what only shows where they meet: a thread made ready
  twice or lost from the queue (a wake against a timeout, a suspend
  against a wake, an end while queued, a change of processors while
  queued or running elsewhere); a set that leaves a thread nowhere to
  run; suspend of oneself or of a thread inside the kernel;
  `thread_get` and `thread_list` against a record being freed or
  another identity's threads; the heap after a deadline moved or a
  thread died; the polled waits not walked when they must be; an
  address handed out before every processor dropped it, or over a
  guard. **No fault was found and no code was changed**; the "As
  built" paragraphs of steps 11, 12 and 13 above say the code as it
  is. Then, each once and all exit 0: `./mlx build brix`, `./mlx build
  kepler`; `tools/check_brix.sh`; `tools/check_brix_smp.sh`;
  `tools/check_brix_threads.sh` at -smp 1, 4, 16 and 64 (62 lines
  each, "0 waiting"); `tools/check_brix_libc.sh` at one processor and
  once at four; `tools/check_brix_places.sh` at -smp 1, 4, 16 and 64
  (13,776 to 15,133 mappings placed at addresses given back, "0
  waiting"); (P), `tools/check_brix_passes.sh`, every bounded figure
  at the value "(P) with K2c" records; `tools/check_brix_costs.sh` (a
  map 2,403 guest instructions, an unmap 3,310, as step 13 measured
  them); `tests/threads/thread_table.mlx` and
  `tests/threads/thread_control.mlx` on the host (exit 13 each).
  **Where this plan's text and the code as built disagree, the code
  and its "As built" paragraphs win**: the calls' numbers (96, 97, 99;
  "Delivers" of step 11 writes them two too low), K2c's test (twice
  the figure with none and one entry, not the same figure) and its
  "(P): fewer" (one bound, -smp 1's interrupt hold, was raised by
  hand and waits for the owner's word), and K2d's list of ranges (a
  range enters it at the unmap and is passed by under a change).
  docs/STATUS.md, "Smart Threads: phase A closed", has what each
  hazard is held by, the runs, and every limitation the three steps
  leave. The base set of 4.0 beyond these checks ((I), (S), the
  bootstrap check, the android build, `tools/check_brix_all.sh` as a
  whole) was not run for the closing, and nothing of steps 11 to 13
  has run on real hardware.

### 4.3 Phase B: safe arena and ownership (steps 14 to 19)

**14. L0: the warning channel, ownership conformance, the counts**
(LANG 4.2). In three parts, in this order.

*(1) The warning channel.* mlx4 emits no warning today:
`Severity.warning` exists only in `diagnostic.mlx`'s renderer, sema
renders at once and returns error counts a pass
(`driver/pipeline.mlx`), and std.build knows no warning, so a cached
step would show none the second time. Delivered first: emission with
exit status 0; `--quiet` prints warnings' first lines; one summary
line a compile (`warnings: N (W6002: n, ...)`) that scripts read;
std.build shows a step's warnings and shows them again from its cache.
Every W-site is recorded with the function it lies in, which step 21
needs.

*(2) The rules, as warnings, and the counts.* The copy rule for every
copying form (arguments, assignment, literals, `p.*`, `a[i]`, `o.?`,
by-value receivers, `for o in`); the drop rule (a fresh value with a
`deinit` is bound; an explicit `x.deinit()` is a move; assignment needs
an empty target; no `try` after a moved argument); a move state per
path (branches, `&&`/`||`, loops); one "inside `unsafe`" answer.
For types that exist today every new refusal is **W6002**, always a
warning in this step; for class-qualified types (from L3) an error at
once. *Decided for K7*: (a) an explicit `deinit` on a whole local
**changes the program** (today the automatic drop follows it: probe
exits 2): `projects/desktop/settings/colours.mlx`, `std/src/git.mlx`
and the others with such a call (about 11 sites were estimated; as
built 8 places, 5 of them in programs and 3 in numbered tests) are
listed by `tools/check_copies.sh` and leave (Is)'s list at this step; (b) an
assignment whose target is a field, an element or `p.*` takes a fresh
value or `@move(b)` and drops nothing (57 such lines exist); (c)
"fresh" includes the arms of `if` and `match` expressions; (d) the
states are computed by a walk of their own, once a node in evaluation
order, after typing. **`tools/check_copies.sh` counts W6002 for every
program of `build.mlx`, Nebula's closure first** (it sizes step 24).

*(3) The migration*, after **gate G1**: the owner sees the counts
before any source is changed (decision 5.9). std's code first (about
110 explicit `deinit` calls on its containers were estimated; as
counted std/src has 29 places in the programs' closures, all explicit
`deinit` calls, and the tree 110), then program by program.

*Files*: `compiler/selfhost/diagnostic.mlx`, `driver/pipeline.mlx`,
`driver/reporter.mlx`, `modules.mlx`, `std/src/build.mlx`;
`sema/control_flow.mlx`, `sema/declarations.mlx`,
`sema/symbols/symbol.mlx`; `spec/00-language/ownership.xml`;
`tools/check_copies.sh` (new). (As built `driver/reporter.mlx` and
`modules.mlx` needed nothing; the walk is two new files,
`sema/ownership.mlx` and `sema/ownership_table.mlx`, and with them
changed `driver/options.mlx`, `sema/functions.mlx`,
`sema/symbols/scope.mlx`, `symbols.mlx`, `ir/lower.mlx` and std.build's
`build/jobs.mlx`, `build/store.mlx`, `build/graph.mlx`.) *Tests*:
`threads/warning_channel.mlx`
(exit 0, the summary line, the same lines from std.build's cache);
refused `threads/e6002_*.mlx` and `e6001_*.mlx` (LANG 8 lists 15; 16 as
built, with `e6002_bitcast_outside_unsafe`; 22 after the review, below);
runs `move_branches_runtime`, `drop_once_runtime` (and the review's
`move_first_met_runtime`); `tests/219` prints no stray diagnostic. *Single-threaded*: parts 1 and 2 change no
program but those with one of the eight places: (Ic) for the rest;
part 3 is (Is).
Medium, then a migration whose size is part 2's count.

- **As built, parts 1 and 2** (branch `wt-threads-lang`, on 988ffb08b;
  2026-12-22). No source of the tree is migrated: gate G1 is reached
  with the counts below, and part 3 waits for the owner. (Part 3 is
  done: "Part 3 done" below.)
  - *The channel.* `diagnostic.warn` records a warning with its rule,
    its place and the function it lies in (`warningFunction`, set by
    `sema/functions.mlx` for each body), once a place, code and message
    (an instance of a generic type is typed again for every instance),
    and renders it as an error is rendered, with `help:` lines; with
    `--quiet` its first line alone. After the last, one line
    `warnings: N (W6002: n)` on stderr. The exit status is what it was
    without the warnings. **Added**: `mlx4 --report=ownership FILE`
    (`driver/options.mlx`, `pipeline.mlx`) prints the recorded sites on
    stdout, `W6002 RULE PATH:LINE:COLUMN FUNCTION` and `deinit-move
    PATH:LINE:COLUMN FUNCTION`, and builds nothing: it is what
    `tools/check_copies.sh` reads and what step 21 can read. The rules'
    names: `copy`, `drop`, `deinit`, `assign`, `moved`, `loop`, `try`,
    `defer`, `bitcast`, and `limit` (the review's: the walk says where
    it stops following).
  - *std.build.* An Mlx step's warnings (its log's lines with
    `: warning: ` and the compiler's counting line, at most the last
    64 KiB) are shown when its job ends, under `warned NAME:`, kept in
    the step's entry of the result cache behind a line `warnings`, and
    shown again, the same lines, when the step's file is taken from the
    cache (its log then holds them). The entry's format keeps its
    version: an entry without the section reads as before, and one
    with it belongs to an Mlx step, whose key has the compiler's
    contents (a version bump would have thrown away every cached
    object of WebKit). **Differs from the text above**: a step that is
    *current* says nothing, as it says nothing else; `--verbose` shows
    its warnings again. Also for the counts: a dry run with `--verbose`
    prints an Mlx step's compiler line up to its source
    (`jobs.sayCompile`), and `--list` ends a name as long as its column
    with a space.
  - *The rules.* K7 (d): `sema/ownership.mlx` walks a function's body
    once it is typed, a node at a time in evaluation order, over what
    typing leaves in `sema/ownership_table.mlx` (a node's type and
    symbol, how a receiver is taken, which arm a comptime `if` took,
    `@bitCast` outside `unsafe`). Its states are initialized, moved,
    maybe (moved on one path) and empty (declared `undefined`);
    branches merge where they meet, an arm that ends in `return`,
    `break` or `continue` does not, a loop's head is settled by a
    second reading of its body. K7 (a): an explicit `x.deinit()` on a
    whole local is recorded as a move of `x`, and `ir/lower.mlx` clears
    the binding's drop flag after the call. K7 (b) and (c) as decided.
    Inside `unsafe` (`unsafe_boundary.insideUnsafe`, since the join of
    steps 14 to 17 the compiler's one answer) an explicit `deinit` and a
    `@bitCast` of a non-copyable type are not spoken of.
  - *Staging.* What the compiler refused before is an error as before:
    a use after `@move` in the order of the text is MLX-E6001, now with
    the path's message when the path states refuse it too ("`o` is
    moved on one path only": `e6001_move_in_and` is therefore an error
    at once, not W6002). Everything else the rules refuse is MLX-W6002
    with the words the error will have. No class-qualified type exists
    before step 16: the error "at once" for them is step 16's to switch
    on, in the walk's two places that choose (`warnAt`, `refuseState`). What the path states accept
    and the text order refused is accepted now: a move in both arms, a
    use after an arm that moved and ended (`move_branches_runtime`,
    which the base compiler refuses); `tests/219` and `tests/399` print
    no stray E6001.
  - *Limits, said in the spec.* The body of a generic function is not
    read (sema does not type it; a generic type's methods are read for
    each instance). An array, an optional and an error union of a
    non-copyable type are copyable to the type store, so a whole value
    of such a type passed twice is not spoken of; their elements and
    payloads are. The lowering drops automatically only a binding whose
    own type declares `deinit`; the drop rule also holds a struct or
    tuple that holds one by value. A module's variable keeps the order
    of the text. A function's walk tracks 96 bindings and 32 nested
    loops; one with more is not tracked beyond them, and is told so
    (MLX-W6002, the rule `limit`, once a function, since the review:
    as first built it said nothing, and a use after a move of the 97th
    binding, which the base compiler refuses, compiled in silence). The
    tree is far from it: no function of build.mlx's 323 compile lines
    holds 12 such bindings at once, the deepest nest is 6 loops, and
    the most fields one `deinit` drops is 12 of 32. A by-value
    parameter is a constant: `o.deinit()` on it is MLX-E4001 already,
    as is `make(1).peek()` with `self: *Self`.
  - *The counts* (`tools/check_copies.sh`, which takes every Mlx step
    of build.mlx from `mlx build --dry-run --verbose`, 330 of them, and
    the identity list's items by their names; 351 programs with the 21
    the checks build beside build.mlx; Nebula first; `--program
    "ARGUMENTS"` counts a program of no list). **110 places in
    30 files, every one the rule `deinit`**, none of `copy`, `drop`,
    `assign`, `moved`, `loop`, `try`, `defer` or `bitcast`: 64 are an
    `x.deinit()` in a `defer` (the automatic drop runs `deinit` a
    second time today: the line goes), 43 a `deinit` on a field outside
    its owner's `deinit`, 2 through a pointer, 1 on a value that is no
    local binding. By program (a std module's place counts in each):
    Nebula 63 (host and brixOS), libvoyager.so 39 (host and brixOS),
    comet 18, control 17, libmlxwebport.so 7, nebula-icon 6; 339
    programs have none. By part: projects/nebula 63, std/src 29
    (`ui/chooser.mlx` 17, `xdg/open.mlx` 12), projects/voyager 10,
    projects/webkit's port 7, comet 1. With the 561 numbered tests: 132
    places, one of them a `copy` (tests/387, `var clone = cloned.?`).
    **Explicit `deinit` calls that became moves (K7 (a)): 8 places**:
    `projects/desktop/settings/colours.mlx:247`,
    `projects/nebula/actions/file.mlx:452`,
    `projects/nebula/io/formats.mlx:580`, `std/src/git.mlx:1175` and
    `:1178`, and one each in tests/387, 388 and 389. The programs whose
    code changes: nebula and control (host and brixOS),
    mlx-build-number, and tests 387, 388, 389 and 413: each ran its
    `deinit` twice before and runs it once now.
  - *Run* (2026-12-22; all on the compiler at its fixed point,
    2,201,584 bytes; the base's sources at theirs are 2,133,408).
    `tests/run_ownership.sh`: 39 checks (the channel with and without
    `--quiet`, the report's lines, std.build in two trees with one
    cache, the 16 warned fixtures by place and message, the refused
    one, the two that run at -O0 and -O2, tests/219 and 399,
    `tools/check_copies.sh` over three fixtures and over the lists).
    `tools/ensure_compiler.sh` with its new probe `warns_of_ownership`.
    `tools/check_bootstrap.sh` after `./mlx build bootstrap`: the
    previous compiler builds the sources, mlx0 builds mlx1, the chain
    reaches its fixed point (mlx3 == mlx4), `mlx-codemap layers` finds
    nothing. **(Ic)**: `tools/check_threads_identity.sh Ic` with the
    eight `--except` items `check_copies.sh --tests` prints: 744 items,
    736 the same (50 refused by both), 0 differ, 8 excepted. The 169
    Mlx steps of build.mlx that list does not have, built whole by the
    base compiler and by the new one: 168 the same bytes, the one that
    differs mlx-build-number (std/src/git.mlx's two places). Every
    numbered test and fixture compiled by the base and by the new
    compiler (636 files): the output differs for 219 and 399 (the
    stray E6001 gone) and 411, 412, 525, 546 (their W6002), the bytes
    for 387, 388, 389 and 413, which exit 13 as before. The runners:
    run_threads 87, run_std_modules 155 (523 fails with the base
    compiler too, the same bytes), run_vulkan 27
    (`check_vulkan_wayland.sh` fails with the base too),
    run_array_lengths 120, run_live 30, run_wayland 27 and ten more.
    `tools/check_build.sh` (with the dry run's lines),
    `tools/check_build_cache.sh`, `tools/check_script_pipes.sh`;
    `./mlx build android`, `tools/check_aarch64_encoder.py` 139 of 139;
    `mlx-codemap layers` 0, `cycles` 40 and none with a file of this
    step, `unresolved` on the touched files (six names in three lines
    the step does not touch: a comptime value's fields twice,
    `builtin.Os.brixos`).
    brixOS (QEMU 8.2.2, TCG): `tools/check_brix.sh` 37 lines,
    `tools/check_brix_selfhost.sh` (mlx4 builds itself in brixOS byte
    for byte the host's build for brixOS), `tools/check_brix_nebula.sh`
    (Nebula, one of the programs whose code changed, on brixOS: a new
    image, a stroke, Ctrl+Z). The compiler's own time
    (user and system, the least of seven): its sources 1.70 s before
    and 1.67 s after, the kernel 1.92 and 1.86, Nebula 6.85 and 7.02.
    Not run: (S) and (P) (no program but those excepted changed, and
    the kernel's bytes are the same), `tools/check_brix_all.sh` as a
    whole.

  - *Review* (2026-12-22, independent, against this text and LANG 4.2
    sentence by sentence, with about 140 programs the implementer did
    not write, each compiled by the base compiler at its fixed point
    and by the new one). The channel, std.build's part and the rules
    held as written above. Six things did not, and are changed, each
    with a fixture that fails on the compiler as first built (seven
    fixtures):
    - **A program the base compiler accepts was refused.** A binding
      the walk first meets at its `@move` (a copyable local, a loop's
      capture) inside a loop whose body it reads twice kept the first
      reading's move, and the second reading said MLX-E6001 at that
      very `@move`. The second reading now starts from the bindings
      the loop's head had (`move_first_met_runtime`).
    - **Two refusals of the base compiler had become warnings only.**
      A use (or a second `@move`) after a loop that moved the binding:
      the head was kept initialized so that the move is said once, and
      the state after the loop was the head's, so the use compiled and
      one value was dropped three times. The state after the loop is
      now LANG 4.2's (the head merged with the back-edge: *maybe*), so
      the use is MLX-E6001 "moved on one path only"
      (`e6001_after_loop_move`). And a use after a `defer` or
      `errdefer` whose body moved the binding: the body leaves the
      state as it is, so the use compiled; the binding now carries
      that a `defer` written before moved it, and the use is MLX-E6001
      as it was (`e6001_after_defer_move`).
    - **The type's own `deinit` was known by its name alone**, so a
      module's function named `deinit` could drop a field of a value
      it was given without a word. It is the method named `deinit`
      whose first parameter points to its type (`functions.mlx` hands
      the method's owner type to the walk; `e6002_deinit_not_own`).
    - **The fields a `deinit` has dropped were kept in the order of
      the text**, so a field dropped in each arm of an `if` or a
      `match` (a tagged struct's `deinit`) was warned as dropped a
      second time. They are kept for each path, as the states are
      (`e6002_field_by_path`).
    - **An explicit `deinit` at two places of one loop**, refused as a
      move in a loop: only the last place lost its mark, so the other
      still cleared the drop flag and the program ran one `deinit`
      fewer than before although the rule says it stays as it was.
      The loop's body is read again for it, and no place of that loop
      is a move (`e6002_deinit_twice_in_loop`: no `deinit-move`, exit
      status 3 as with the base compiler).
    - **The walk's limit was silent** (above; `e6002_binding_limit`).
    - `tools/ensure_compiler.sh`'s probe `warns_of_ownership` also
      compiles and runs `move_first_met_runtime`, so a tree with the
      compiler as first built gets the corrected one.

    The spec says each (`ownership.xml`: the loop's state after it, a
    `defer`'s move for what follows, the type's own `deinit`, a field
    once on each path, `x.deinit()` inside `unsafe` an ordinary call,
    `<FirstMet>`, `<Limits>`). Looked at and left: a current step of
    `mlx build` shows its warnings only with `--verbose` (the owner's
    to confirm; the text of part 1 says "shows them again from its
    cache", which the cache's hits do); `--verbose` shows a current
    step's warnings from its log, so none when the log was deleted;
    more than 64 KiB of a step's warnings are shown from a line's
    start, the last ones, under the full count; a warning in a generic
    type's method is said once a place, without the instance (LANG 4.2
    asks for the instantiation chain in the error); a use after
    `x.deinit()` is W6002, not E6001, as every new refusal is.
    *Run with the corrected compiler* (2,206,904 bytes at its fixed
    point, the same bytes built from the base compiler and from the
    one first built): `tests/run_ownership.sh` 49 checks (of the 10 new
    ones 9 fail with the compiler as first built, the tenth being the
    warning both give; with the base compiler 5 checks pass, the ones
    of what did not change); `tools/check_bootstrap.sh`
    47 checks (the previous compiler builds the sources, mlx0 builds
    mlx1, mlx3 == mlx4, `mlx-codemap layers`) and `./mlx build
    bootstrap`; `tools/check_copies.sh`: 351 programs, none refused,
    **the counts as above: 110 places in 30 files, all `deinit`, 5
    explicit `deinit` calls that became moves** (132 and 8 with the
    numbered tests, 912 programs); **(Ic)** against a base compiler
    built for the review from 988ffb08b (2,133,408 bytes at its fixed
    point): 744 items, 736 the same (50 refused by both), 0 differ, 8
    excepted; (Ic) between the compiler as first built and the
    corrected one, nothing excepted: 744 the same, so the programs the
    runners and the brixOS checks above ran are the programs the
    corrected compiler builds, byte for byte, and those were not run
    again; the 323 compile lines of build.mlx's Mlx steps, each built
    whole by the base compiler and by the corrected one: 318 the same
    bytes, the 5 that differ control and nebula (host and brixOS) and
    mlx-build-number; `tools/check_build.sh`,
    `tools/check_build_cache.sh`, `tools/check_script_pipes.sh`;
    `mlx-codemap layers` 0, `unresolved` on the two files of the walk
    nothing. Not run: (S), (P), QEMU.

- **Part 3 done** (2026-12-22, on 914b697c9, after the owner's go at
  gate G1; decision 5.9's recommendation taken: do the migration, std
  first, then program by program). `tools/check_copies.sh` (351
  programs): **110 places before, 0 after**; with `--tests` (912
  programs) **132 before, 1 after**, tests/387's copy. One commit a
  part of the tree: std, nebula, voyager, comet, the WebKit port, the
  tests. LANG 4.2's two forms, as its text has them:
  - *`defer x.deinit()` after the binding* (64 in the programs, 21 in
    tests 411, 412 and 525): the line goes. Every one stood right after
    its binding, so the binding's own drop runs where the `defer` ran
    it, in the same order; what was dropped twice is dropped once.
  - *`deinit` on a field outside its owner's `deinit`* (43), through a
    pointer (2), on a module's variable (1): every owner is a struct in
    memory of the heap (Nebula's Device, History, Node, Path, Track,
    Animation, the canvas view's record, the brush engines' state, the
    KRA, PSD and ORA readers and writers, the file dialog's state;
    Voyager's Tab) or the port's map `index`, which no drop reaches and
    which these calls alone gave back. They became `clearAndFree()`,
    the method the containers' `deinit` is. The port's Saved
    (download.mlx) and Parts (crypto.mlx), held by the C++ side by
    address and dropped through a pointer, got a `clearAndFree()` of
    their own, which their `deinit` calls and freeSaved and partsRelease
    call (Parts' still wipes its bytes first).
  - What the programs do is what they did, but for the second calls:
    ArrayList's and HashMap's `deinit` is `clearAndFree`, which a
    second time did nothing. No program's place was a use after a drop.
  - *Left*: tests/387's `var clone = cloned.?` (the rule `copy`):
    `HashMap.clone` returns `?Self`, and no form takes an optional's
    payload by move yet (`@move(o).?` is warned too; `&o.?` is not
    accepted). The copy is the only owner dropped, so the test drops
    the clone once. The owner's to decide: an unwrapping move in the
    language, or `clone` with an error union (`try` moves the payload).
  - The 8 explicit `deinit` calls that became moves (K7 (a)) are no
    warnings and stay as they are.
  - *Run*: built nebula and brix/nebula, nebula-icon, control and
    brix/control, comet and brix/comet, libvoyager.so and
    brix/libvoyager.so, libmlxwebport.so and brix/libmlxwebport.so (the
    port's Mlx step; the WebKit link and `check_webkit_mlx_port.sh`
    were not run, nor `check_voyager.sh`, which needs it);
    `projects/nebula/test.sh` 63 tests (each built for brixOS too);
    tests 411, 412, 525 and 546 (run_std_modules.sh's entries for
    std.xdg.open and std.ui.chooser). No file of the compiler or of
    std/bootstrap changed. Not run: (Is) as a whole, (S), (P), QEMU.
  - **Review of part 3** (2026-12-22, on 8cb647e94). Each of the 131
    changed places read with its function: the 85 `defer x.deinit()`
    each stood on the line after `var x = T.init(...)`, its binding is
    never moved, returned or passed by value after it, and the
    lowering keeps the automatic drops and the `defer`s on one stack
    (`ir/lower.mlx` appendAutoDrop, emitDefersTo), so on every exit
    (return, a loop's `break` and `continue`, a failing `try`) the drop
    runs where the `defer` ran, before what was written earlier and
    after what was written later. The 46 field, pointer and module
    calls are on ArrayList, AutoHashMap and AutoHashSet fields (and on
    Saved and Parts), whose `deinit` is `clearAndFree` itself: the
    same code at the same place, owners on the heap without a `deinit`
    of their own. No place was silenced; no drop moved across a lock,
    an open file or a living slice (download.mlx `rename`'s `path`
    borrows `whole` until the function ends, where its drop is).
    **Corrected**: the counts were of build.mlx's programs and the
    numbered tests only; `projects/nebula/test.sh`'s 63 programs are in
    neither list, and held **107 more places** (all `defer x.deinit()`,
    13 files, 60 in 43_io_layered.mlx), which E6002 would have refused.
    They went the same way (commit "nebula's tests: ..."); the report
    on every module of std/src, projects and tools, alone, and on
    tests/support, tests/modules, tests/threads, experiments and the
    compiler now names no place but tests/387's and tests/threads'
    fixtures. `tools/check_copies.sh` still does not list
    projects/nebula/tests (the owner's: add them to `--tests`).
    *Run*: `check_copies.sh --tests` again: 912 programs, 1 place
    (tests/387), the same 8 moves; the builds above, current at HEAD;
    tests 411, 412, 525, 546 exit 13; nebula's 13 changed tests (host
    and brixOS) exit 13; `tests/run_ownership.sh` all passed. Shown
    with the debug allocator (std.leaks, from a mark, which catches a
    leak and a double free, checked): a probe of the language (one drop
    on each exit, the order around earlier and later `defer`s, two
    with the old form); tests 411 and 412 (std.xdg.open,
    std.ui.chooser: no leaks, as many frees as allocations); the port
    (Parts on the heap and as a local, 200 turns; `download.create`,
    `finish` through `rename`'s fallback, `release`, a failing
    `create`; `httpcache.open`/`close` 20 times: 1520 allocations,
    1520 frees); nebula's 44_io_documents and 56_filedialog, which
    leak the same blocks (fonts, the app's state) with the same counts
    on 914b697c9 and on HEAD. Tests 37, 40, 42, 43 and 525 fail their
    own memory checks under the debug allocator on 914b697c9 too.

**15. L1: the raw boundary** (LANG 4.7, 6.1). *Delivers*: `unsafe fn`
and its function type; `@spawnThread`, `@arenaSwitch`, `@alignCast`
inside `unsafe`; `@bitCast` of address-bearing types and the members of
unions that hold an address inside `unsafe`; `@atomicRmw` other than
`xchg` on an address type inside `unsafe` (K2); **W7006** for
`extern("syscall")` calls (3.6 #1), on step 14's channel; tables T2 and
T3 (`turns.used` has 237 callers, 224 of them in Nebula's tests: they
move to `turns.usedBy`); `std.sync.Lock`'s operations and `spawnRaw`
become `unsafe fn`s; the `blocking(K)` modifier parsed; W7004 for
`@spawnThread` on brixOS targets. **First deliverable, for G1**: `mlx4
--report=raw-wrappers` with `tools/check_raw_wrappers.sh`, and the
W7006 count (about 1,200 lines in 168 files by grep). The wrapping
follows G1: std's lines first (257 in `std/bootstrap`), same bytes.
*Files*: `sema/unsafe_boundary.mlx`, `sema/declarations.mlx`,
`sema/builtins/atomic_arguments.mlx`, `sema/symbols/collect.mlx`,
`parser/syntax.mlx`, `parser/type.mlx`, `ir/lower.mlx`,
`sema/thread_table.mlx` (new), `spec/00-language/unsafe.xml`. *Tests*:
refused `threads/e7004_*.mlx` (spawn, unsafe fn pointer, `fillWord`,
heap fields, `@alignCast`, `@bitCast`, union members, atomic pointer
arithmetic); warns `w7006_raw_system_call.mlx`; runs 298, 315, 390
unchanged. *Single-threaded*: the compiler change is (Ic) for programs
it does not refuse; each wrapping edit is (Is): the same loaded bytes
(probe: statement and expression wrapping are byte-identical). Medium,
plus the wrapping.

*As built (the head start, before G1; the default is flipped since, see
"Wrapped after G1" below)*: because the wrapping follows
G1, the new rules **count before they refuse**. `mlx4
--raw-boundary=count` is the default: every place is kept
(`sema/unsafe_boundary.mlx`) and the program compiles as before;
`--raw-boundary=enforce` says MLX-E7004 at each place and fails the
compile, and says W7006 and W7004 on step 14's channel (without it they
are lines of the report only, so that no build warns before std is
wrapped). `mlx4 --report=raw-boundary` prints the places (`E7004|W7006|
W7004 RULE PATH:LINE:COLUMN FUNCTION`), and `tools/check_raw_boundary.sh`
counts them over `tools/check_threads_identity.sh`'s list. The join
after G1's wrapping flips the default in `driver/options.mlx`
(`enforceRawBoundary`). `@ptrCast` and `@ptrFromInt` outside unsafe, and
an `unsafe fn` where a `fn` is wanted, are errors in every mode, and so
are `@bitCast` and `@alignCast` from or to a class-qualified type (step
16). Since the join of steps 14 to 17 `unsafe_boundary.insideUnsafe` is
the compiler's one answer to "inside `unsafe`" (step 14's scope bit,
step 16's token scan and the walks' own depths are gone), and a
`@bitCast` outside it is said with one code: E7004 where this step
refuses the place, else step 14's W6002 for a non-copyable type
(`w6002_bitcast_once`). The symbol flag is `FLAG_UNSAFE = 8192` (2048 and 4096 were taken); the
report is `driver/raw_wrappers.mlx`; `std.turns` has `usedBy`, `idle`
and `active`; `spawnRawInto` is an `unsafe fn` beside `spawnRaw`. Tests:
`tests/run_raw_boundary.sh`.

*Counted for G1* (`tools/check_raw_boundary.sh --tests`, the 803
compiles of the identity list with the numbered tests, each place once;
counted again by the review below, with the bodies of generic
functions): **W7006 819 places in 134 files** (770 in 110 files without
the tests; 282 of them in the 13 files of `std/bootstrap/os`, the system
layer itself, and 304 in the 17 files the compiler itself loads; the
grep's 1,200 lines in 168 files also held what no listed program loads).
**E7004 140 places in 45 files**: 128 calls of a T2 function (110
without the tests), 8 `@spawnThread` (`thread_os.mlx` twice,
`compiler/libc/pthread.mlx`, `projects/desktop/splash/bands.mlx`, tests
186, 298, 315 and `tests/threads/raw_threads.mlx`), 2 `@arenaSwitch`, 1
`Turns` literal (`projects/desktop/compositor/main.mlx:513`), 1 call of
a declared `unsafe fn`. W7004: 2 (`pthread.mlx` and `splash/bands.mlx`
built for brixOS). `turns.used`'s callers in Nebula's tests are in no
program of the list and are not in these numbers. (Ic) of this compiler
against step 14's on step 14's tree: 744 items the same. (Is) of the
trees before and after, one compiler: the 717 items that load no module
of the compiler are the same; the 27 that do (mlx4 twice, mlx-cc,
mlx-cheaders, observatory twice, the 21 `selfhost` tests) differ, as the
compiler does.

*Wrapped after G1, and the default flipped* (2026-12-23; branches
`wt-raw-wrap`, 23 commits on 78855a16d, then `wt-integ` merged in, and
`wt-raw-enforce`). The owner's go at G1 was for "766 direct system calls
and 109 unsafe places wrapped cleanly, so that the compiler can forbid
new ones".

- **The wrapping.** Each place is `unsafe { ... }` around the smallest
  expression or statement that needs it, never a function's body, and
  adds no line. About 1,910 places in 384 files: about 810 in `std/` and
  `compiler/` (some 120 files), 345 in `projects/brix` and `tools`, 690
  in the other projects, `tests/` and the examples, and 66 in WebKit's
  generators (below). That is more than
  G1's count because the list of programs is not the tree (57 places in
  12 files of `projects/brix/tools` and `tools`, about 100 in std's
  files and 224 calls of `turns.used` in Nebula's tests are in no listed
  program) and because the review below made more functions unsafe.
- **The review of a wrapper is its signature** (3.6 #1). A function that
  takes an address as an integer, or a pointer it cannot vouch for, and
  hands it to the kernel is an `unsafe fn`, and its callers say `unsafe`;
  one with slices, typed pointers and handles stays a `fn` with the call
  wrapped inside. Table T2 grew from 16 rows to **77 rows in 14
  modules** (80 since the review below) (the closure cannot say `unsafe fn`): the system layer's
  wrappers of `std/bootstrap/os` (linux `ioctl`, `fcntl`, process,
  event, socket and thread calls; `pages.mlx`; `host.mlx`;
  `upcalls.mlx`), std.crash's and std.live's layers over them
  (`crash_os`, `live_os`, `live_read`) and `turns.leftUntil`. Outside
  the closure these became `unsafe fn`s in source: std's `thread_os`
  `unmap`, `makeHole`, `start`, `startExport`, `region_os.unmap`,
  `gpucard` `memoryOf`, `map`, `unmap`, the Wayland backend's
  `unmapSharedMemory`; the kernel's `Cpu.usePageTables`, `enterUser`,
  `resume`; the Vulkan card's `memoryOf`, `map`, `unmap`, `unmapMemory`
  up to the driver's entry; the shell's `host.setSignalHandler`; ALSA's
  `ioctl`, the capture stream's `dropMemory`, the compositor device's
  `unmap`; and the helpers of the memory and thread check tools.
- **W7004 at none**: Linux's clone stands in modules only a Linux build
  loads (`compiler/libc/sys_calls.mlx` for `pthread_create`,
  `projects/desktop/splash/crew.mlx`, `tests/threads/support/clone.mlx`,
  each with a `.brixos.mlx` twin that starts none).
- **Same bytes.** (Is), per commit and per part with the tool's
  comparison: every program that does not hold the compiler loads the
  bytes it loaded before. Two differences, both meant: the 19 programs
  that hold the compiler are 5,799 bytes larger (the table), and
  ignition for brixOS no longer compiles the clone it never ran
  (`bands.mlx`'s `start` is 304 bytes where it was 400). No wrong line
  (an unchecked length or address, a stale pointer) was found among the
  places read; that reading was a sample of the length-bearing calls,
  not an audit of each.
- **The flip.** `driver/options.mlx`'s `enforceRawBoundary` is true:
  every compile says MLX-E7004 at each place, with a `help:` line that
  says what to write (`unsafe { name(...) }` around the call alone, and
  the safe form where there is one), and fails. By 3.6 #1 a call of an
  `extern("syscall")` function outside `unsafe` is one of the rules
  (`raw-system-call`, MLX-E7004) for every program; **MLX-W7006 is no
  code any more**. MLX-W7004 stays the warning for `@spawnThread` built
  for brixOS, on step 14's channel, with its help. `--raw-boundary=count`
  compiles code written before the rules and refuses nothing, and a
  compile that prints `--report=raw-boundary` counts too. Both modes
  make the same file of a source without a place ((Ic), the compiler
  before the flip against the one after it, files compared whole: 1,016
  programs, the identity list's 847 and the 169 other Mlx steps of
  build.mlx, 966 the same and 50 refused by both, which are fixtures of
  errors), and the check costs about 3% of a compile of the compiler (a
  generic body is read for each instance). That reading comes after the
  body's lowering and not where the lowering stopped: read first, it
  said less of another error in the body than the lowering does
  (`expression type could not be resolved` for `` `P` has no field
  `nope` ``) and tests/run_array_lengths.sh lost 17 of its messages. An
  `@alignCast` from or to a class is refused by the boundary's own rule
  now, with that rule's words; the class's words are what
  `--raw-boundary=count` says (tests/run_classes.sh holds both).
  `tools/ensure_compiler.sh` has the probe `refuses_raw_places`; its two
  probes that held a raw place say `unsafe`.
- **The check.** `tools/check_raw_boundary.sh` fails on the first place
  (`--count` only counts), and `tests/run_raw_boundary.sh` runs it over
  the identity list, every other Mlx step of build.mlx (group `build`)
  and the numbered tests after the fixtures: each
  rule refused by default and with `--raw-boundary=enforce`, with its
  words and its help at each marked line; each fixture with its marked
  lines written as the help says compiles and says nothing; each
  compiles as before with `--raw-boundary=count`. It belongs to the base
  set (4.0). *Counted after the merge*: the identity list's **847
  programs, 0 places**; the 61 Mlx files the merge of `wt-integ`
  brought, each as a root for Linux and for brixOS: 0. *Found by the
  flip, not by the count*: WebKit's 37 generators
  (`projects/webkit/generators`) are steps of build.mlx and in no list
  of the identity check, and held **66 direct system calls in 16
  files**; they no longer built. Each call is wrapped (no function there
  takes an address as an integer; the 37 programs are the same files as
  before), and the check reads build.mlx's 332 Mlx steps since: 0
  places. The fixtures of `tests/threads` that keep their
  places, because the place is their point: 16 `e7004_*` (three more
  are refused in every mode), and
  `w7004_spawn_brixos`, `w6002_bitcast_once`.
- **Left open, the owner's to decide**: whether `std.fs.unmapFile`
  (a safe wrapper over the now-unsafe `host.unmapFile`) joins T2;
  whether mlxlibc's own `sys.syscall0` to `6`, `sys.mmap`, `munmap`,
  `futexWait`, `futexWake` (about 500 callers inside `compiler/libc`)
  and `std/src/sql/os.mlx`'s integer-path functions become unsafe;
  whether a `[*]T` with a caller's count is "a pointer it cannot vouch
  for" (about 8 functions more in `projects/brix`); the card
  interface's `submit`, which makes a slice of an integer;
  `tools/raw_wrappers.baseline`, which lists such functions for std.
  The modules of `compiler/libc/glib/api` and `soup/api` that hold
  `@ptrFromInt` outside unsafe are read by the header generator only and
  do not compile as roots: the cast rule, not this step's.
- **The review after the flip** (a second reading, with programs that
  try to get round the rules). 115 small programs that reach for a raw
  system call, an address from an integer, a raw thread, a T2 function or
  a T3 type without `unsafe` (through generics, aliases, function
  pointers, struct fields, method values, comptime, inline functions,
  imports under other names, `defer` and `errdefer`, optional and union
  payloads, loops, C exports, token tricks) and 32 that are right and
  must compile. Of the 115, the compiler refused all but these:
  - *A hole, closed.* An argument for a parameter written over a generic
    function's comptime parameters (`fn same(comptime T: type, value: T)`)
    was not checked against the instance's type: `same(*u8, n)` with a
    `usize` gave a `*u8` and the program wrote through 4096 with no
    `unsafe` anywhere; `same(fn(usize) -> usize, poke)` gave a `fn` of an
    `unsafe fn`; a `[]const u8` went in as a `[]u8`, one struct as
    another, a `u64` as a `u8`. Older than this step (the guide said of
    `choose(u8, 300)` "rejected", and the compiler stopped at it only by
    failing to write its output), and what made the boundary a matter of
    one generic function. `sema/declarations.mlx`
    (`instanceParameterType`: the call's comptime arguments bound, the
    parameter's written type resolved with them) and
    `sema/call_errors.mlx` (the words: expected the instance's type,
    found the argument's); comptime.xml has the rule;
    `tests/threads/e4001_generic_argument.mlx`,
    `e4001_generic_argument_instance.mlx` and
    `generic_argument_runtime.mlx` in tests/run_raw_boundary.sh; the
    probe `fits_generic_arguments`. No program of the tree wrote such an
    argument (1,016 programs analysed before and after: the same 47
    refused, tests/110 now with the right words).
  - *A wrapper unsafe in fact and safe in type, closed.*
    `std.os.brix.threadCreate`, `threadCreateOnArena` and `launch` take a
    record whose integers the kernel makes addresses of (a thread's
    entry, stack, thread pointer and arena; a program's arguments,
    environment and roles): rows of T2 now (**80 rows in 14 modules**;
    81 with `mapNodeAt`, which maps a file over what is at an address),
    with words of their own ("takes addresses as a record's integers"),
    and their 12 callers say `unsafe` (std.thread's and std.spawn's
    brixOS halves, mlxlibc's `pthread_create`, privd, four brixOS test
    tools, one fixture). (Is) over 118 items with those callers: the same
    loaded bytes, but for the two numbered tests that hold the compiler's
    table.
  - *Not holes of this step, said*: a `test` block is parsed and never
    compiled, so only the token rules see it. A slice's `.length` and
    `.pointer` can be stored into, a `[*]T` indexed and stepped, an
    `undefined` pointer written through, and an inactive member of a
    tagged union that holds an address read (the tag check is a later
    step) without `unsafe`: the language's own limits, not rows of the
    boundary. A module that lies in any directory named `std/bootstrap/`
    is taken for a closure module (the table knows modules by their
    path's end), so a program built from such a directory opens T3 types
    freely. An `extern fn` declaration of a function another module
    exports as an `unsafe fn` is called without `unsafe` (extern
    declarations are trusted as written). An `extern("syscall")` function
    used as a value is refused by the backend only ("unresolved backend
    symbol"), without a place.
  - *Read and left* (not small): the kernel's user-memory layer
    (`projects/brix/kernel/bytes.mlx`: `User.read8` to `write64`,
    `fetch`, `store`, `fill`, `payload`, `once`, `room`, and
    `Bytes.pointer`) is address-from-integer behind safe signatures, about
    295 and 202 calls in 20 files, held by tools/check_brix_fetch.sh's
    reading of the calls' text and not by a type; mlxlibc's `sys.*`, as
    above. A `[*]T` with the caller's count was read as a typed pointer
    (row 1) and left a `fn`.
  The wrap commits re-read by script: 1,848 hunks of 21 commits, 1,842
  nothing but `unsafe { }` or `unsafe fn` added, the 6 others the two
  fixtures' clone moved to `tests/threads/support/clone.mlx`; the two
  moves of a clone into a Linux module (mlxlibc, the splash) read by
  hand, the arguments in the order they had. (Is) of a sample of 85
  items across the wrap series (the desktop, compositor, Nebula, the
  libraries, brixOS programs, 25 tests): the same, and ignition for
  brixOS 400 bytes against 304 in `bands.mlx`'s `start`, as said above.
  `tools/check_raw_wrappers.sh` failed on the step's own state: the 25
  entries of std's functions that became rows of T2 stood in
  `tools/raw_wrappers.baseline` as `function` and are listed as `table`
  now, and `page_allocator.mlx`'s `mapAligned` (a private function, the
  alignment only masks an address inside the mapping it took) came with
  the merge. The baseline is rewritten by `--update`; what it lists is
  still the owner's to decide.

**16. L3: the classes** (LANG 3). `@immutable`, `@shared`, `@owned`,
`@local`, `@sealed` in `parser/type.mlx`, `sema/types/kind.mlx`,
`store.mlx`, `resolve.mlx`; the computed class and the depth check
(E7011); E7007, E7009 with R6's rule, E7010, E7013 with homes;
module-level initializers through `init` (`ir/lower.mlx`); W7005; the
K9 and K11 restrictions (3.6 #12); **`std/src/shared.mlx`** (new: the
sealed `SharedAllocator` and `std.shared.heap`, 3.6 #16). *Tests*:
refused `threads/e7007_*`, `e7009_*`, `e7010_*`, `e7011_*`, `e7013_*`;
runs `shared_atomic_runtime`, `global_init_runtime`,
`thread_class_runtime`. *Single-threaded*: (Ic): no type that exists
is class-qualified. Large.

*As built*: `sema/classes.mlx` says every class error and keeps the
homes; the computed class, `isClassQualified` and the coercions are the
type store's; `thread_class_runtime` holds the table of classes. The
module is `std.shared` (`SharedAllocator`, `heap`, `ThreadClass`,
`classOf`), not `std.mem.SharedAllocator` (3.6 #16). W7005 goes through
step 14's channel. Fixtures the text does not name: the two rules in
generic bodies (`e7007_shared_generic`, `e7010_generic`,
`e7013_sealed_generic`), K9 (`e7011_container_element`,
`e7013_many_pointer_index`, `e7010_undefined_pointer_to_sealed`), K11
(`e7013_shared_allocator_literal`), `global_init_refused`,
`sealed_home_runtime`, `shared_heap_runtime`, `unsafe_undefined_runtime`.
*Added when steps 14 to 17 were joined, because LANG 3.4 (6) and 4.2
name them and the tree had them not*: MLX-E6008 for a module-level value
of a class-qualified type that is moved, assigned anew or deinitialized
(`e6008_module_value`); MLX-E7004 for `@bitCast` and `@alignCast` from or
to a class-qualified type outside `unsafe`, in every program
(`e7004_class_cast`, `e7004_class_cast_generic`); step 14's rules as
errors for class-qualified types where the rule is about another value
than the expression's (`x.deinit()`, a receiver by value, `for o in`,
a move in a loop, a value lost by a `try`:
`e6002_class_qualified_rules`); and one depth, 64, for every question
about what a type holds by value (`undefined` was judged to 12). Open: a
field or an element of a module-level value that is assigned anew.
Runner: `tests/run_classes.sh`.

**17. L4: borrows** (LANG 4.3). `sema/borrows.mlx` (new),
`ir/escape.mlx` (`RETURNED`), `ir/thread_check.mlx` (new; its
borrow-argument part), `std/src/owned.mlx` (new: `Box`, `List`). With
K4's rule in the words that close F3 (G2's review; LANG 4.3
"Sequential literals"): a sequential literal's use of **any** captured
name (a class-qualified binding, a borrow binding of pointer type such
as `const p = &list`, any other) is a borrow of that binding in the
argument list of the call that receives the literal, mutable when the
body uses it mutably; a mutable use stands for one of every ancestor
(d′), so the two-borrows rule compares ancestors, not only owners. (The
head start's spec text, `threads-l4` "Frozen", already says "a captured
name"; its fixture `e6008_block_same_call` and its plan text still say
"class-qualified binding", and it has no fixture for the `p` and `q`
shapes: `probes/g2/fixtures/e6008_block_same_call_ancestors.mlx`.) *Tests*
(`tests/run_borrows.sh`): refused `threads/e6007_*`, `e6008_*` (among
them `each(&list, |x| { list.append(...) })`, as
`e6008_block_same_call.mlx`, whose block literal came with step 20);
runs `owned_box_runtime`, `borrow_binding_runtime`. *Single-threaded*:
(Ic), and no new diagnostic for any existing program. Large.

*As built* (on steps 14 to 16 as merged; LANG 4.3, "As built"): the
borrow bindings of a body and the judgement of what is done with them
(`sema/borrows.mlx`); the walk over a typed body that finds them
(`sema/borrow_walk.mlx`, `sema/borrow_types.mlx`), for generic functions
and the methods of generic types per instance; the call rule from the
marks to the diagnostic (`lir.BorrowMark`, `escape.mlx`'s second solve
for what a function keeps, which is `RETURNED` as its inverse,
`thread_check.mlx`, the inlining limit); `std/src/owned.mlx`, which std
names as `std.owned`. A body with more than the walk follows is refused.
`tests/run_borrows.sh` holds every fixture, each refused one at the
default level, -O0 and -O3 with the same words. Fixtures the text does not name: `e6007_borrow_as_number`,
`e6007_generic_body`, `e6007_generic_body_call`, `e6007_inlined_call`,
`e6008_generic_body`, `borrow_generic_runtime`, `borrow_numbers_runtime`,
`borrow_plain_copies_runtime`, `e6007_plain_copies`,
`borrow_rules_model` (the rules told by hand), `borrow_arguments_lir` (a
program made by hand), tests/574. `tools/check_borrows.sh` counts
MLX-E6007 and MLX-E6008 over the identity list's programs;
`tools/ensure_compiler.sh` asks a compiler for the rules
(`follows_borrows`). Two faults of the lowering that had nothing to do
with borrows came up on the way and are fixed: a method of a generic
type that is made late had two symbols ("unresolved backend symbol"),
and a module's constant named in such a method was looked up in the
instance's scope. MLX-E6007 was given twice: the overwriting of an
initialized value (`OverwriteOfInitializedValue`, which no compiler
emits) is MLX-E6010 in the spec now; E6009 stays reserved for the
captures of step 21.

*Proof for steps 15 to 17* (2026-12-22, the compiler of 67e4faf70 at its
fixed point, 2,496,256 bytes). Three compilers were compared with it: one
built from 988ffb08b's own sources (2,133,408 bytes); one with step 14
and without 15 to 17 (from the merge d05fb7687); and the final one with
95e9b716a alone taken out.

- **(Ic) on the tree of 988ffb08b, against 988ffb08b's compiler**: 744
  items, 736 the same (50 refused by both), 8 differ: `control` and
  `nebula` (host and brixOS), tests/387, 388, 389 and 413. For all eight
  the compiler with step 14 alone and the final one without 95e9b716a
  give the same bytes, so none is of 15 to 17: they are step 14's copy
  rule (K7 (a)), and in `nebula` 95e9b716a as well (a load is forwarded
  to a load of its own register class only: a miscompile fixed in another
  lane).
- **The 169 Mlx steps of build.mlx that list does not have**, the same
  two compilers and tree: 168 the same bytes; `mlx-build-number` is step
  14's.
- **(Ic) on the tree as merged, against the compiler with step 14 alone**
  (run with the compiler of 848b0a763, one commit earlier: 67e4faf70
  changes the words of one MLX-E7004 only): 804 items, 786 the same, 18 differ. 14 of them that compiler cannot
  read (`unsafe fn` in std); they are the same bytes as with the merged
  compiler ebc6634bf. tests/574 is the fault of the lowering fixed on the
  way. `nebula` (twice) and tests/559_loads_by_class are 95e9b716a.
- **(Is)** for `std.owned` in std.mlx: 804 items, 804 the same.
- **What is said**: the 50 refused items are refused in the same words by
  988ffb08b's compiler, by step 14's and by the final one; every other
  item, and the 169 steps, build without a word, but tests/387 (step 14's
  W6002). `tools/check_borrows.sh`: no E6007 or E6008.
- `tools/check_bootstrap.sh` after `./mlx build bootstrap`; run_threads
  87, run_ownership, run_raw_boundary, run_classes; run_borrows with the
  one fixture that waits.

*The review of steps 15 to 17 as joined* (about 250 small programs the
implementer had not written, each rule accepted and refused, at the
default level and -O0). Wrong, and put right with a fixture each:

- **Step 15, a generic function's body was outside the boundary.** Its
  types come with an instance, which the lowering makes, so the report
  counted nothing there and `--raw-boundary=enforce` would have let an
  `unsafe fn` call, a union's member, a `@bitCast` of an address and a
  raw system call stand in every generic function, and in the methods of
  a generic type only another instance names. Both now read each
  instance's body with semantic analysis (`lower.readEveryBody`), with
  and without `-o` (`e7004_generic_body`); the numbers for G1 above are
  counted again.
- **Steps 15 and 16, `@field(x, "f")` was not `x.f`.** Only a sealed
  type's home was asked of it, so `@field(raw, "address")` read a union's
  address outside `unsafe`, `@field(self.*, "p")` handed out an `@owned`
  field of a `*const Self` as an address that may write (rule R6), and
  `const q = @field(h, "p")` made a second owner of one (the copy rule of
  step 14). The two spellings are one now (`declarations.memberOf`,
  `ownership.isField`; `e7004_union_member`,
  `e7009_owned_through_const`, `e6002_field_builtin`,
  `e6002_field_builtin_class`).
- **Step 16, rule R6 was kept for fields only.** An `@owned` address
  that is an element of an array or slice, a part of a tuple, an
  optional's payload in one, or what a `*const @owned(P)` points at kept
  P through a `const` path, so `frozen.*.list[0].* = 1` wrote through an
  `@immutable(*const T)` in safe code. The rule is asked of each place now
  (`declarations.ownedThrough`; `e7009_owned_through_const`), and such an
  address is a borrow of its owner for step 17, as a field is
  (`e6008_owned_elements`). The payload of an optional is as writable as
  the optional (`h.*.box.?.p.* = 1` through a `*T` had been refused), and
  `&h.*.p` through a `const` path is a `*const @owned(P)`.
- **Step 16, a `@local` value in a literal.** The rule was asked of types
  written out: `[_]Guard{ lock() }`, `(lock(), 1)` and the type `(Guard,
  u32)` kept a guard that is never unlocked (`e7011_literal_element`,
  `e7011_guard_in_field`).
- **Step 17, what only the lowering read.** A generic function's body may
  write `h.n` for `h.*.n`, `@field(h, i)` by its number, `@fieldType(T,
  i)` and a `match` over a comptime value as a value; semantic analysis
  knew none of them, so each was refused once a class-qualified type came
  into the body (and std.fmt, std.hash and six tests once the raw
  boundary read every body). It reads them as the lowering does, `h.n`
  held to R6 and the borrow rules as `h.*.n` is
  (`borrow_members_runtime`, `e7009_generic_member`). Found with it, and
  older: a local made of a struct field by `@field(x, "name")` held the
  address's bytes.
- **Step 17, an instance was read past what it takes.** The lowering
  generates of an instance only the branch taken (spec comptime.xml,
  Pruning); semantic analysis read more, and refused a generic function
  once a class-qualified type came into it: `if bits >= 64 { return x }`
  and then `@intCast(u6, bits)`, `if N == 0 { return 0 }` and then
  `f(N - 1)`, a `match` over `N`, a loop over an empty range, `if
  @isBool(T)`. It reads what the lowering generates, and the two were
  compared over 58 ways to write the condition: nothing the lowering
  generates and a run can reach is left out (`borrow_pruned_runtime`,
  `e6008_generic_taken`, which also has a refusal said once and not once
  an instance). (Open, older than the steps: after a branch taken that
  holds a `defer` and leaves the block, the lowering still generates what
  follows, against comptime.xml; that code is never run.)
- **Step 16, the depth check forgot types.** The check of a type that
  names itself waits for its layout; more than 256 waiting checks, or a
  layout more than 16 structs down, were dropped without a word, and a
  `[]u8` behind an `@owned` address was accepted. The table grows and the
  depth is 64, as everywhere (`linked` in `tests/run_classes.sh`).
- **Step 16, `&LIMIT` was no static memory.** LANG 3.6 calls the address
  of a module-level `const` static; a constant that is no table is a
  value made where it is used, so the address that was lifted into
  `@immutable` was one of a fresh copy in the thread's arena, another at
  every evaluation, and gone with its thread. A constant whose address is
  lifted has an image now, one the compiler cannot compute is refused
  (E7010), and nothing else about constants changes
  (`immutable_static_runtime`, `e7010_constant_unknown`). The lift also
  takes what it was meant to and did not: an imported module's constant,
  a slice of a constant table, and an optional of the address as the
  target.
- **Step 16, `&view[i]` of a `@shared` place that holds a slice** gave a
  `@shared` address of an element by a plain read of the two words of
  `view`; so did a field, `.*` and `.?` after `&`: E7007
  (`e7007_shared_view`, `e7007_shared_generic`).
- **Step 17, a mutable address inside a value was no mutable address.**
  With `const v = list.items()` in scope, `grow(Ctx.{ .list = &list })`,
  a `*const Self` method of `Ctx`, `f(&p)` of a `const p = &list` and the
  drop of a value that holds `&list` were accepted, and each can free
  what `v` shows (E6008, `e6008_change_by_value`).
- **Step 17, what runs after the value of a `return`.** `defer {
  l.*.clear() }` and then `return l.*.items()`, the same with a `break`
  that gives a loop its value, and the same with a drop: accepted, a view
  of a cleared list (E6008, `e6008_given_back`; an `errdefer` stays free).
- **Step 17, `f(@move(guard))` was refused**, always, as moved "in the
  argument list that borrows it", though it is how LANG 4.3 (b) passes a
  borrow that is not copied (`borrow_guard_runtime`).
- **Older than the steps: `&o.?` had no address.** `next.?.get()`, the
  way a list of `Box`es is walked, and `&o.?` handed the callee what the
  register held (`optional_payload_address_runtime`).

(Ic) of the compiler before the review against the one after it: 804
items, 804 the same. Open after the review:

- `tools/check_raw_wrappers.sh` failed on the joined tree: its baseline
  was from before steps 19 and K6 were merged. Closed with step 19 ("The
  raw boundary" there): std.sync's entries are gone, the other 99 are in
  the baseline with what each is.
- An array, an optional and an error union of a non-copyable type are
  copyable to the type store (step 14's limit, ownership.xml), of an
  `@owned` address too: `const q = h.*.list` with `list: [2]@owned(*T)`
  makes second owners in safe code. R3 does not hold for them until the
  propagation covers them; G2's G5 names the same limit for R4 and is
  the owner's.
- `[2]S{ undefined, undefined }` of a struct S compiles and the program
  crashes; the compiler of step 14 does it too.

**18. K3: the rest of the word calls** (RT 1.3). `memory_move` (95;
`memory_requeue` as built),
wake by priority, hand-over, flag `owner` (priority inheritance,
`owner_gone`, decided at the owner's end), `thread_alert` (101) and flag
`alertable`. *Files*: `thread.mlx`, `native/threads.mlx`,
`scheduler.mlx`, the spec; mlxlibc's requeue and PI mutexes go onto
them. *Tests*: `threadtest` part 2 (a hand-over then an alert and an
event before the waiter runs: it returns 0 and holds the lock; a
hand-over with no waiter leaves 0; an alert whose word moved on does
nothing). *Single-threaded*: nothing (P). Medium.

- **As built** (on 988ffb08b, 2026-12-22, then merged with steps 14 to
  17, K6 and the audited kernel files of `wt-integ` and checked there;
  branch `wt-threads-kernel`).
  **The numbers**: the flags are new on `memory_wait` (90) and
  `memory_wake` (91); this plan's `memory_move` is call 95,
  **`memory_requeue` as step 10 built it** (the result woken + moved,
  not `woken | moved << 32`; flag compare 2), and gets a wake's order
  here; **`thread_alert` is call 101** (99 is `thread_list`, and 100 is
  `thread_event`, merged since: `thread_trace` takes the number O2
  gives it); status 28 is `owner_gone`. The spec
  (`spec/04-stdlib/os/brix.xml`: calls 90, 91, 95, 99 and 101, the code
  28 and four rules of `<Threads>`) and `std.os.brix`
  (`MemoryWait.OWNER`, `WIDE`, `ALERTABLE`, `HOLDER`, `OTHERS_WAIT`,
  `MemoryWake.HAND_OVER`, `memoryWaitWide`, `threadAlert`,
  `ThreadRecord.LENT`) have them.
- **`memory_wait`'s flags.** *Owner* (2): the word names the thread
  that holds what it guards, **its id in the low 30 bits; bit 31 says
  that threads wait; bit 30 is the program's own**. The waiter lends
  the holder what it is served by (`Threads.lend`), and a holder that
  waits for a word with the flag itself lends that on, 8 threads on at
  most (`Threads.CHAIN`; a cycle, which is a deadlock of the program's,
  is not looked for). The answers: `invalid` when the bits are 0 or the
  caller's own id, `not_found` for a thread of another process,
  **`owner_gone` when the thread has ended**: at once when the id
  names no thread or an ended one, and for every thread that lends to
  it at its end (`Scheduler.endThread` decides them there, 3.6 #14).
  A holder's lenders are kept in the order of what they are served by,
  so what is lent to it is its first lender's: a wake of every waiter, a
  hand-over and a holder's end take a step or two a waiter under the
  kernel's lock while one rank serves them, not a look at every other
  lender for each. A thread threads lend to says so in its record (flag
  16 of `thread_get`'s and `thread_list`'s record; `sysinfo threads`
  writes it). *Wide* (4): the word is a u64 at an address of 8 bytes'
  alignment, compared whole; not with owner. *Alertable* (16): below.
  8 (idle) and every other bit answer `invalid`, 1 (shared)
  `unsupported`, as before.
- **A wake's order** (`memory_wake`, `memory_requeue`): the thread
  served by the highest rank first (its own, or the one lent to it
  when that is higher), the longest waiting among equals. A bucket's
  list is kept in that order (`Threads.place`), so a wake takes the
  first that waits on the word. **Every thread's rank is 8 until step
  31 sets priorities**: on brixOS the order is the waits' order, as
  before, and what is lent shows in the record's flag only; the order
  by rank and its change by lending are proven on the host
  (`tests/threads/thread_table.mlx`, which sets ranks).
- **Hand over** (`memory_wake`'s flag 2; a count of 0 is `invalid`, a
  word the caller may not write `bad_address`): the word is set to the
  first woken thread's id, with bit 31 while others still wait on it,
  before any of them runs; that thread's wait answers 0 whatever comes
  after (a deadline, an alert, an event: `Outcome.HANDED`, which a
  call answers as a wake). The threads that still wait for the word
  with owner lend to the new holder from then on (`Threads.inherit`).
  With no waiter the word is set to 0. **`memory_requeue`** wakes in
  that order and moves the next ones; a moved waiter keeps the start of
  its wait (its place among its rank's on the new word) and goes on
  lending to the thread it lent to.
- **`thread_alert(id, word*, ticket)`**: for a thread of the caller's
  own process (`not_found` for any other id and for one that ended).
  The word (a u32; `invalid` when it is not aligned or the ticket has
  more than 32 bits, `bad_address` when it cannot be read) is compared
  with the ticket: **another value, and nothing happens**, the wait
  the alert was meant for is over. Else a wait an alert ends, which is
  undecided, ends `interrupted`: `memory_wait` with the flag alertable,
  and **the native calls that wait for something outside the program,
  `wait`, `read` and `write`** (every wait of theirs: they take no
  flag; a read or a write at `STREAM_NOW`, below, does not wait). A thread in no such wait keeps the alert, one a thread (a new
  one takes the old one's place), and the word is compared again where
  the thread next begins such a wait; an alert whose word moved on by
  then is dropped. An alert is no event: no upcall runs, and a wait on
  a word without the flag is not ended and leaves a kept alert kept.
  `process_replace` drops it. The alert ends the call in the thread's
  registers: an upcall that runs before the thread goes on does not
  name it as the call it interrupted (mlxlibc's `restartCall` would
  make it again, the alert spent; the review found that for
  `memory_wait`).
- **mlxlibc**: a mutex with `PTHREAD_PRIO_INHERIT` is one on these
  calls on brixOS (`compiler/libc/pthread.mlx`, `inheritLock` and
  `inheritUnlock`): its word is 0 or the holder's native id, with bit
  31 once a thread waits; a lock that finds it held waits with owner,
  an unlock of a word with bit 31 is a hand over, and normal,
  recursive and error-checking kinds, try and timed locks work on it.
  A mutex whose holder ended stays held (the waits go on as plain
  ones, as for a plain mutex; robust mutexes are X1's). `PTHREAD_PRIO_
  PROTECT` answers `ENOTSUP`. On a Linux host the protocol is kept and
  the mutex is a plain one, as before. mlxlibc's requeue was on call
  95 since step 10; the Linux layer's `FUTEX_*_PI` stay `ENOSYS` (X1).
- **Tests.** `tests/threads/thread_table.mlx` on the host (exit 13):
  the order by rank, lending along a chain and back, a hand-over's new
  lenders, a moved waiter's place, an owner's end; the two random runs
  of 120,000 steps against a model, and a third of 60,000 steps for the
  waits on words alone (most of them lend, many to a thread with other
  lenders or to one that lends itself; the words are woken, one waiter,
  several and all, handed over, their waiters moved, and holders end;
  each thread a wake takes is the one the model names from the ranks
  alone). The first two make 250 waits that lend and never two for one
  holder: mutants of the lender lists passed them, and the third finds
  them. The third keeps its rows of lenders shorter than `CHAIN` and has
  no ring, since its model lends without an end; the step's review added
  the two that go past that: `rows` (rows of 1 to 15 lenders, from both
  ends) and `ringRun` (200,000 steps with rows of any length and rings;
  no model, but the audit after every step, whom each thread lends to,
  and nothing lent once every wait has ended). They found that **a
  holder more than `CHAIN` threads down a row kept a rank with the last
  of its lenders gone**, for good, and the audit (`LENT`) named it:
  `Threads.unlend` looked again at what the holder is lent only when the
  lender that left had been served by as much. It looks always now. No
  program could meet it while every rank is 8. What stays, by the bound
  itself: more than `CHAIN` threads down, what is lent can be too high
  or too low while the lenders still wait. The table's audit, `Threads.check`, holds the order in every
  bucket and in every lender list now; `system_info` gives its answer,
  at most a second old, and `threadtest` and `sysinfo` read it. `threadtest`
  part 2, 19 lines (hand-over 6, owner 3, alert 8, requeue 1, wide 1),
  among them the three this step names (a hand-over, then an alert and
  an event before the waiter runs: 0, and it holds the word; a
  hand-over with no waiter: 0 in the word; an alert whose word moved
  on: nothing); `tools/check_brix_threads.sh 1 2 4`: 85 lines at each
  count, and the qemu64 run. Mutants: 14 of the order, the lending and
  the lender lists on the host test, all found; 16 of the kernel on
  part 2 at 2 processors, all found too (one, a wide word compared by
  its low half, by a wait that does not end).
  `tests/threads/libc_pthreads_brixos.c` (`inheriting`: the kinds, a
  try and a timed lock on a held mutex, the word before, while a
  thread waits and after the hand-over, four threads that count under
  it, a mutex a thread ended with) in `tools/check_brix_libc.sh`, which
  passes at 1 processor. **At 4 (`BRIX_LIBC_SMP=4`) it does not**: the
  pthread test does not end in the check's 30 seconds. Traced on this
  step's tree before the merge, on a loaded host, five of six runs were
  seen to end and the sixth was running when the machine was stopped;
  `inheriting` was through in all six, and the test's four workers, each
  with 200 `madvise` calls that wait for every processor, had taken 8
  to 17 s of processor time each when they were looked at. The failing
  run on the merged tree was not traced: whether it is that and no more
  is open.
- **The review's host run of the kernel** (`tools/check_brix_waits.sh`,
  no QEMU: `tools/brix_host_kernel.py` puts the machine out in a copy
  of the kernel's sources, and `tests/threads/kernel_waits.mlx` makes
  the entries of 1 to 8 processors one by one, in random orders and in
  chosen ones). An entry runs under the kernel's one lock, so an order
  of entries is all a race between processors can be. Held: what calls
  90, 91, 95 and 101 answer by the spec, a hand-over and an alert
  against all that can come before their thread runs, and mutexes,
  tickets, conditions, holders that end, events, stops, suspended
  threads, a second process and a kill at random. It found, each fixed
  with a case that fails without the fix:
  - *A hand-over given to a wait of the upcall.* A thread whose wait was
    decided goes to user mode at its SYSCALL, to make the call again. An
    interrupt right there that brought an event (a `thread_event` from
    another processor), or a stop and a claimed resume, entered the
    upcall as if the thread were in no call, and the upcall's own
    `memory_wait` was answered with the hand-over's 0. The first wait
    then found its own id in the word: a normal mutex waited for itself.
    The thread is in its call now until the SYSCALL runs
    (`Thread.inCall`, `stopCall`).
  - *An alert spent on a call that was made again*: above.
  - *A kill lost* (older than this step): behind a stop queued before
    it, in a full queue of events, or with the thread it was for when
    that ended first; and one that waited for a suspended thread
    (`Events.add`, `Scheduler.setEventThread`).

  By reading, in mlxlibc: a timed lock of a mutex that inherits, with
  a deadline past the clock's last nanosecond, overflowed and timed out
  at once (`deadlineIn`). Its case is in `libc_pthreads_brixos.c`, which
  needs a booted system: it was compiled, not run.
- **(P), single-threaded.** `tools/check_brix_passes.sh` on the tree
  this step was merged with (`ebc6634bf`, with the kernel's reading of
  the image's archive put right, without which it does not boot) and on
  this step's (`a3397ff0b`), one compiler, five phases at each
  processor count, the medians:

  | figure | before | with this step |
  |---|---|---|
  | `-smp 1` call | 4,625 | 4,634 |
  | `-smp 1` fault | 8,972 | 8,973 |
  | `-smp 1` interrupt | 11,539 | 11,548 |
  | `-smp 1` idle take | 4,417 | 4,417 |
  | `-smp 1` user cycles | 430,313,397 | 430,313,559 |
  | `-smp 1` briefs a scan | 7.11 | 7.12 |
  | `-smp 4` call | 8,058 | 8,066 |
  | `-smp 4` fault | 9,549 | 9,563 |
  | `-smp 4` briefs a `runnableBeyond` | 18.82 | 18.82 |

  The call is 0.2% more at `-smp 1` and 0.1% at `-smp 4`: a call that
  blocks looks for a kept alert, a new thread's record has ten more
  fields, and a read or a write looks for `STREAM_NOW`. The rest is
  within the phases' own spread, and the passes over the threads read
  the same. **The check itself fails, before this step and with it, on
  the same five figures** (the `-smp 1` call, fault and interrupt,
  against 3,631, 8,811 and 10,277; the `-smp 4` call and fault, against
  7,387 and 9,386): its record is 80af14b30's, older than the kernel's
  XSAVE state, `thread_event`, K6's table and the audit's kernel files.
  Nothing was recorded here: a record of (P) is the owner's (it would
  raise bounds). `tools/check_brix_costs.sh` passes, every
  call at or below its bound; before the merge, on 988ffb08b with one
  compiler, a call that makes no thread cost the same to the
  instruction with this step, a branch and a spawn 20 more (a thread's
  ten new fields), a spawn with its run 55 more.
- **Found with it.** A pipe's write of at most 4,096 bytes waits for
  room for all of it since the audit's kernel files, and mlxlibc's
  non-blocking write, which asked the handle's state first (writable:
  room for one byte), then waited for ever:
  `tools/check_brix_libc.sh` hung in its non-blocking case on the merged
  tree. The native `read` and `write` take the position **`STREAM_NOW`**
  (all ones less one: as `STREAM`, but `would_block` where they would
  wait), and mlxlibc's non-blocking reads and writes are one call with
  it, decided by the kernel, where they were two with a race between
  them. The Linux layer's `recvfrom` read the program's length word
  twice (`tools/check_brix_fetch.sh` found it); once now.
- **Limits.** No thread has a priority before step 31, so nothing
  observable is inherited yet but the order of the host test. A waiter
  that a requeue moves onto a word does not become one that lends
  there. A hand-over hands the word to the first waiter, a plain one
  too. A mutex that is handed over goes from waiter to waiter, each of
  them woken for its turn: under contention that is a switch a lock,
  the price of the order. After `process_branch` a mutex the parent's
  thread held names a thread the child does not have: `not_found`, and
  mlxlibc waits plainly.

**19. S2: the typed layer** (IF 5.3). `Mutex(T, level)`, `Guard`,
`RwLock`, `Condition`, `Latch`, `Event`, `Semaphore`, `Atomic`,
`AtomicOwner`, `Once`, `Lazy`, `Channel(T)`, `Shared`, `Frozen`,
`Region`; `std.shared.heap`'s `allocator()`; the `blocking(K)` marks on
every std function that waits; std's self-synchronized globals outside
the closure redeclared `@shared(T)` (RT 5.1: 657 module `var`s
classified from the code graph); the run-time checks (held count,
levels). *Tests*, host and brixOS: `sync_condition`, `channel_mpmc`,
`channel_cancel`, `region_send`, `frozen_share`, the lock-order trap.
*Single-threaded*: (S), (Is). Large.

*Step 19 as built* (2026-12-22; `spec/04-stdlib/sync.xml` is the text;
`tools/check_std_sync.sh` runs the twelve fixtures on the host.
**Nothing of it has run on brixOS yet**: `tools/check_brix_sync.sh`, which
boots eleven of them, was waiting for its turn when runs in QEMU were stopped
(2026-12-22); what it boots builds):

- The typed layer is the files of `std/src/sync/`, named through
  `std.sync`: `mutex`, `rwlock`, `atomic`, `lazy`, `signal` (Condition,
  Latch, Event, Semaphore), `channel`, `frozen` (Shared, Frozen,
  FrozenSlice), `region` (Region, FrozenRegion, Ref), `held` (the
  run-time checks), `park` (S1b's parking lot), `word` (S1b's word
  layer), `move` (`std.sync.move`, on `memory_requeue`), `pi` (PiMutex,
  PiCondition). Its types are sealed and non-copyable over `@shared`
  places, the guards `@local`, what Frozen, FrozenRegion and Lazy give
  `@immutable`. The region is `std.sync.Region`, not `std.Region`.
  Decision 5.12 is taken as recommended, (a).
- **Box has a header.** `std.owned.Box` is one word whose block begins
  with a count and its allocator, as a Frozen's and a Shared's does: so
  `Frozen.fromBox` takes the box's block with no copy and nothing that
  can fail, and `AtomicOwner` keeps a box in one word (`Box.intoRaw`,
  `Box.fromRaw`, both `unsafe fn`).
- **`PiMutex` and `PiCondition`** are `unsafe fn`s throughout, with no
  level: the word names its holder, on brixOS by `memory_wait`'s `owner`
  and `memory_wake`'s hand over, on Linux by `FUTEX_LOCK_PI` (the same
  word). PiCondition's broadcast wakes every waiter and does not requeue
  them: a waiter the kernel moves onto a word does not lend there (step
  18).
- **A region between processes**: `Region.initShared` (each chunk after
  the head a memory object, the head and the directory private memory),
  `sendTo(channel, note)` (unmaps this process's views, then moves the
  handles, four a message: the kernel's limit) and `Region.receiveFrom`,
  an `unsafe fn`: every size it is told is checked against the object,
  but no check says the peer kept no view. On Linux memfds over a
  SOCK_SEQPACKET socket. Chunks are not held to 1 MiB (RT 3.3): an object
  has up to 64 MiB now.
- **(Is) by a split.** mlx4 keeps the module-level data of every module
  a program imports, so a std.sync that holds the typed layer's record
  and texts would change every program that imports it. The modules that
  take only the word layer import `std/src/sync/word.mlx`, which has no
  data (sql, fontconfig, shaping, http, x509, unicode, the WebKit port's
  `http.mlx`).
- **The held record**: 48 bytes in the thread block at `HELD_AT` = 136
  for a thread of std.thread. The main thread has no block as built (RT
  3.2 has "the main thread's is a static"): its record is a static of
  `std/src/sync/held.mlx`, and the main thread is told from its stack
  (`std/src/sync/main_stack.mlx`: the start stack's region on brixOS; on
  Linux the window around the frame of the first typed lock the thread
  whose id is the process's takes). A thread std did not start is not
  checked. A trap is std.crash's `fail`: the report, status 1.
- **What the language has not got yet**: no blocks (`Once.call`,
  `Lazy.get` and `Lazy.tryGet` took functions until step 20); a method
  takes no `comptime` parameter (`Ref(T).alloc(&region)`, `ref.get(&region)`
  for the interface's `region.alloc(T)`, `region.get(ref)`).
- **Three rules of the compiler came with it.** A cast that only changes
  an address's class makes no instruction, so a redeclaration changes no
  program. A value a function made by *reading* its argument (`*const`),
  such as a guard, stands for itself: two guards of one struct's mutexes
  may be changed beside each other (ownership.xml, "Made by reading").
  And a borrow does not leave the scope whose end drops what it was made
  through (E6007): a view of the guarded value returned past its guard
  was accepted by step 17's compiler.
- **The declarations** (`tools/count_std_sync.py`, the code graph): of
  std's 862 module-level `var`s in 128 files (RT 5.1 counted 657), 150 in
  39 files are `@shared(T)`: the locks, once flags and counters outside
  the closure and what they guard. 25 in 18 files are left plain on
  purpose (`--list` names them): once flags and caches nothing
  synchronizes, which strict R5 (step 23) refuses to a task until each
  gets a `Once` or a lock; two of the flags publish an `Allocator`, which
  no `@shared` place can hold (E7011). Fields stay plain: a `@shared` field
  makes its whole record class-qualified. Eight locks of std.unicode that
  still span are `lockWord`s now, and its Han table is published when it
  is filled (8 threads on its first use got wrong primaries).
- **The kinds**: 47 functions outside the closure that call one of the
  kernel's 30 waiting calls are `blocking(kernel)`, `RawThread.join` and
  `joinUntil` `blocking(sibling)`; std.sync's own are `raw` (3),
  `bounded` (10) and `sibling` (11 with std.thread's). The 18 in the
  closure wait until the bootstrap compiler reads the modifier.
- **The raw boundary** (`tools/check_raw_wrappers.sh`, step L1). None of
  the step's own functions is listed: the parking lot's `link`,
  `grantFirst` and `unpark`, the block header's accessor and the region's
  `headOf`, `destroy` and `locate` are `unsafe fn`s, and the region's
  `Head` is sealed (the audit takes a `@sealed` type's fields as it takes
  a row of T3's). The baseline has 99 new entries of other steps. 92 are
  one thing, 88 functions and the types `File`, `Inode`, `Pager` and
  `ProfileFile`: `host.brixos.mlx` keeps the handles of descriptors from
  64 on in a table (K6), whose `handleEntry` adds `descriptor * 4` to the
  table's address, and the audit cannot tell which of the two is the
  address, so everything that is given a descriptor is listed. The
  descriptor is an index held to the table before (`beyondOf`,
  `forgetBeyond`): no hole. Naming the table's address with a cast
  (`@intFromPtr(@ptrFromInt([*]u8, table)) + ...`) ends those chains (tried
  on one program), but it changes the code of two functions every brixOS
  program has, and nothing could be run on brixOS: left as it is. The
  other seven:
  `pageMapped` (two) asks the kernel whether an address may be read and
  reads nothing; `issuers.fetch` and `textWrite` are function values with
  a `context` word; `Decoder.markerTail` (two) stands where `markerList`
  stood; `openFace`'s `Face.height` goes through `low16`, which addresses
  use too. They are the debt the baseline counts, type by type (LANG
  4.7).
- **What waits**: the wrapping of the calls of `unsafe fn`s in the
  sources for gate G1 (W7006, E7004; the word layer's `lockWord` and
  `unlockWord` stay plain functions so that their callers need none);
  the compile-time forms of the two traps for step 25 (E7016, E7017); the
  scope's waiter list for sibling waits for S2b (step 24).
- **Checked**. (Ic), the compiler before the join against the one after
  it (before the last merge of step 17's review, which has its own), over
  the tree before the join: 810 items, 810 the same, 50 of them refused by
  both. (Is), one compiler, 810 items: the join and the redeclarations
  against the merged state before them, 792 the same, 18 not: programs that read certificates
  (std.x509 took the word layer alone: 322 bytes of literals less, the
  tests at `-O0` some 76 KB of code), two tests of std.thread
  (literals), libmlxglib (no typed layer any more) and Observatory (its
  parser reads `blocking(K)`). The two races and the eight locks of
  std.unicode and std.fontconfig on top: 804 the same, the six that hold
  those modules not. The `unsafe fn`s of the raw boundary on top of that:
  810 the same. (S) on the host: every operation of single_speed
  takes the instructions it took before the step, to the instruction,
  but `turn` and `large-65536`, which no longer count alike from run to
  run, before the step or after it: std.live's check points (fcd2e1d6f,
  after the record) read the clock there and make their segment once a
  program is a second old, which a stepped one soon is. So
  `check_single_thread_speed.sh --host` fails at `large-65536` on both.
  Not run: (S)'s brixOS half and `tools/check_brix_sync.sh` (no QEMU).
  The brixOS files (`pi_os`, `region_os`, `move`, `main_stack`) were read
  against the kernel's `waitWord`, `wakeWord`, `requeueWord`, `send`,
  `receive` and `memoryRegion`; that is reading, not a run. The kernel's
  half of the first three does run on the host, in step 18's
  `tools/check_brix_waits.sh` (400 random orders pass on this tree); std's
  half, the channels and the regions do not.

*Step 19, review* (2026-12-23). What was wrong, each held by a test that
failed before:

- **`@bitCast` from bytes in memory gave their address** for every type
  of words that is no integer (a float, a bool, an enum, a function, an
  address, a slice, an optional, a wide integer), and the cast to bytes
  took such a value for an address. The fault is older than the step, but
  `moveOut` (`std/src/owned/block.mlx`) moves everything out of memory
  with this cast: `Channel(f64)`, `Channel(fn() -> u8)` and
  `Mutex(bool, 1).into()` answered garbage. `lower.mlx` loads and stores
  the words, and refuses such a cast across sizes (E4001): it read past
  the value in code that needs no `unsafe`
  (`tests/threads/bitcast_words_runtime.mlx`, `e4001_bitcast_size.mlx`,
  a probe in `tools/ensure_compiler.sh`).
- **A `Ref(T)` made addresses in safe code.** Its test for a plain T let
  `@immutable` and `@shared` addresses, functions and sealed types
  through, and a Ref is a number anybody writes: `Ref(usize)` to write,
  `Ref(@immutable(*const u64))` with the same offset to read, and rule R8
  was gone. T is held to numbers, bools, enums and what is made of them.
- **`Channel(T).init`** multiplied without a look at the end of a usize:
  a `Channel(u64)` of 2^61 + 1 places was a block of 8 bytes that took
  every item. It is OutOfMemory now. A channel of items with no bytes
  was OutOfMemory and is a channel now, and a channel of `@immutable`
  addresses compiles (the borrow rules took the item for a view into the
  ring's memory).
- **`Condition.broadcast` had no end of its own**: a waiter whose
  condition is still not met waits again at once, and the same broadcast
  woke it again (1,637 wakes for 16 threads in one run). A wait list
  counts its records, and a broadcast grants as many as there were.
- **The seventeenth held level** stayed the highest one after its lock
  was let go, so taking it again ended a correct program. The record
  names the 16 highest levels now, not the first 16, in 48 bytes
  (`tests/threads/sync_held.mlx`).
- **A `@shared` place of a function type took no function**, so
  `Mutex(fn() -> u8, level)` did not compile (`sync_mutex.mlx`).
- **A cycle of two PiMutexes on Linux** was a loop of system calls: the
  kernel answers EDEADLK at once, and `lock` asked again. It is a report
  now; brixOS's kernel looks for no cycle, and both threads sleep.

*Checked by the review.* (Ic), the compiler before the review against the
one with the cast's change, and that one against the one with the
`@shared` place of a function, over one tree each: 810 items, 810 the
same both times (50 refused by both).
(Is), one compiler, the tree before the review against the one after it:
796 the same, 14 not: mlx4 for both systems and the ten tests that hold
its sources (the two compiler changes), and tests 295 and 296, which
import the typed std.sync (its new texts, no code of theirs). The chain
from mlx0 and from the previous compiler to the fixed point. The checks of
the older rules against the compilers before them: `e6007_dropped_at_end`
compiles there and `e6008_reading_call` misses its places;
`unicode_tables_threads` answers wrong primaries in 22 of 100 runs on
std.unicode as it was; `class_cast_runtime` passes there too: it holds
the shapes a wrong form of that change would break, and that no code is
made is (Is)'s to say. Not run: everything in QEMU, so nothing of the step
has run on brixOS; its eleven fixtures build for it.

### 4.4 Phase C: structured concurrency (steps 20 to 29)

**20. L5: sequential blocks; errors in `!T`** (LANG 5.1-5.3). The
literal `|x| { ... }`, a bare block as an argument, the trailing block;
`Kind.block`; typing and inference in `sema/blocks.mlx` (new); lowering
in `ir/lowering/blocks.mlx` (new). With **K10**: the flag that forbids
a trailing block in a head is cleared in `parseIfExpression` and
`parseMatchExpression` of `parser/expression.mlx` too (an `if`
expression's head ends in a call or a field about 1,800 times in the
tree, 26 of them in the compiler itself), or the step does not
bootstrap. **And two things today's compiler refuses, which "errors
passed to the parent" needs** (probes `owner4/`): a direct `return
Failure.Broken` in a function or block typed `!T` (today MLX-E4001
"expected `!u64`, found `Failure`", so the natural `s.spawn { return
Failure.Broken }` would not compile), and `match` on an open error
union against set members, as typed unions already allow (today "this
pattern does not fit"); both in `sema/control_flow.mlx`. With them a
parent handles a child's error and goes on: `match handle.join() {
Failure.Broken => ..., else => ... }`. *Tests*: runs `block_foreach`,
`block_trailing`, `block_heads_runtime` (with `const v = if a.b() { 1 }
else { 2 }` and `return match f(x) { ... }`), `error_return_open_runtime`,
`error_match_open_runtime`; refused `e4016_*`,
`e6009_block_moves_capture`. *Single-threaded*: (Ic). Medium.

*As built* (`spec/00-language/blocks.xml` is the text). What the next
steps find:

- **Where it is.** The parser's flag is `trailingBlocks` of
  `parser/state.mlx` (`openHead` clears it, `openBracket` sets it again
  inside parentheses, brackets and braces; both give back what was). `sema/block_types.mlx`
  says where a block type may stand, `sema/blocks.mlx` types a literal
  (`read`) and finds the type parameters a call leaves out (`infer`),
  `sema/block_table.mlx` keeps what both found for each literal and call
  (the block type, the result, the captures, which of them the body
  assigns), for the ownership walk, the borrow walk and the lowering.
  `ir/lowering/blocks.mlx` has the context's layout and the queue of
  block functions, `ir/lower.mlx` the names (`lowerBlockLiteral`,
  `lowerBlockFunction`).
- **The kinds.** `Kind.block`: `lhs` the function type, `bits` the kind
  (`BLOCK_SEQUENTIAL`, `BLOCK_SCOPE`, `BLOCK_TASK`, `BLOCK_EACH`,
  `BLOCK_THREAD`), two words, LOCAL, marked class-qualified, so the
  borrow rules look at a program that has one; the scope, task and thread
  kinds are non-copyable. All five are parsed, named and typed; a
  parameter of the last four is MLX-E4016 outside `std/src/task.mlx`
  (`thread_table.takesTasks`: every function of that module, which is not
  there yet; T1's rows narrow it). What their literals capture, and how,
  is step 21's.
- **The context** is IF 2.3's: the header of 24 bytes, `drop` and
  `resultDrop` 0. A sequential capture is not one address a binding but
  one a word: a slice's pointer and length may lie apart in the frame. A
  struct, union or array is an address already, and that is its capture,
  one word, unless the block assigns the whole of it.
- **No `MARK_BLOCK_CALL`.** The lowering marks the pair, the store of a
  capture, the load of one and the call (`lir.FLAG_BLOCK`), and
  `ir/escape.mlx` joins every block call with every block function of the
  program: a capture or an argument of a block call escapes where one of
  those functions lets it. The borrow walk asks nothing of a block's
  call: no block is kept (E4016), so none is a call that keeps.
- **Captures of sequential blocks**: E6009 for a move, an assignment, a
  `deinit` or a `@move` of a captured non-copyable, in a block in a block
  too; every captured name is a borrow in the argument list of the call
  (K4), of the binding and its ancestors. A block's own address-typed
  parameters, and what is read through them, are borrows anchored at the
  literal (r4): `e6007_block_keeps_parameter`,
  `e6007_block_passes_parameter`.
- **Generic code**: a literal in a generic function or method is typed,
  walked and lowered for each instance. A literal is lowered once for
  each place its statement is (an instance, a pass of an `inline for`,
  each exit a `defer` runs on), and has a function for each.
- **Inference** is of any call that leaves out a `comptime T: type`, a
  block or not. An untyped number alone gives an `i64` or an `f64`.
- **Errors in `!T`**: a member is returned by its name, and matched. An
  arm must take its own error only, and the sets of a program counted
  from 1 each, so the sets of a program that names a member in a `match`
  count on from each other (`sema/error_numbers.mlx`); every other
  program keeps its numbers, which (Ic) asks for.
- **A trailing block after a plain name**, `run { ... }`, beside the
  plan's call and field, and after an element, `.*` and `.?`: the
  statement before a `{` needs no line's end, so `steps[0] { ... }` would
  be a value nobody uses and a block that runs once.
- **std's first blocks**: `std.owned.List.each` and `eachMut`, and
  `std.sync`'s `Once.call`, `Lazy.get` and `Lazy.tryGet`, which took
  functions until now. The compiler's closure has none.
- **Readers**: mlx-codemap uses the compiler's parser and resolves the
  names in a literal, its parameters with the types the call gives them;
  mlx-lsp and Observatory use its index; the editor's grammar has the
  block types and the parameters. No formatter of Mlx is in the tree.
- An `errdefer` in a block or a task's body runs when the body fails
  through `try` or `return` of an error, as in a function
  (`tests/run_errdefer.sh`); in a scope's body it runs before the scope
  waits for its tasks, as the body's `defer`s do.

*Tests*: `tests/run_blocks.sh` (its header names every fixture),
`tests/run_borrows.sh` (`e6008_block_same_call`,
`e6008_block_same_call_ancestors`, `block_const_use_beside_view_runtime`),
`tools/check_lsp.py`'s `app/blocks.mlx`; `tools/ensure_compiler.sh` asks a
compiler for blocks (`reads_blocks`).

*Run* (2026-12-29, on the host): the bootstrap to its fixed point and
`tools/check_bootstrap.sh`, which refuses a block in the compiler's
closure from here on; (Ic) over the list of the commit before the step,
962 items, 0 differ; `run_threads`, `run_blocks`, `run_borrows`,
`run_ownership`, `run_classes`, `run_raw_boundary`, `check_std_sync` and
the other runners of the language; every numbered test
`run_std_modules.sh` runs with one line. *Not run*: anything on brixOS
(the fixtures of blocks and of `std.sync` build for it) and on aarch64
(they build; the emulator's library is not in this container).

**Gate G2** stands before step 21: an adversarial review of
`sema/borrows.mlx`, the capture table, the extents and the two new
primitives, with the twelve fixes K1 to K12 as its starting list; and
the owner's decisions 5.4 to 5.7 and 5.11, which are taken as
recommended. Its review is `G2-REVIEW.md` (probes `probes/g2/`; findings
in 4.8). The pass on `sema/borrows.mlx` as code is done and what it found
is built ("The pass on the code" there, `tests/threads/borrow_probes.txt`).
**The gate is closed**: steps 20 and 21 built what it left (the block
fixtures of F3; F2, F5, F6 and G3), and its 128 probes were run against
the compiler of step 21 (G2-REVIEW.md, "The probes against the compiler
of step 21"). G7 is step 32's, with `pipeline`.

**21. L6a: tasks and scopes, serial** (built, 2026-12-29). *Compiler*: the kinds `@Scope`,
`@Task`, `@TaskEach` and table T1, extents, the capture table of 2.3,
sendable results and items (E7006), `__drop` and `__result_drop` as
thread entries, the sealed `Scope`, the sugar, E7015, W7002 for task
entries, and **the regime gate, in `ir/thread_check.mlx` after
unreachable-function removal** (`ir/function_dce.mlx`): a W6002, W7005
or W7006 site recorded in a function that survives, in a program in
the regime, is an error there (sema cannot decide it: reachability
does not exist where sema reports). A site (`diagnostic.warningSite`)
names its function as a sema symbol, `functionSymbol`, the generic
function's for every instance, and is kept once a place; a LIR function
carries the module and the byte of its name (`lir.setSymbolSource`), for
an instance's LIR name differs. The gate joins the two by these and asks
whether any instance survives. The rule `generic` of W6002 is one of
these sites, and appears only in a compile with `--raw-boundary=count`;
the tag check. *std*
(`std/src/task.mlx`, `task/`): the API of IF 5.1 with a **serial**
implementation (every task at its spawn, `parallel_*` inline, with the
arena reset a run), `parallel_chunks` and `parallel_map` (3.4,
3.6 #17), and no `Scope.thread` yet. *Needs* std's code that a program in the regime reaches free
of W6002, W7005 and W7006. *Tests*: runs `task_scope_sum`,
`task_error_cancels`, `task_error_handled` (the parent matches the
error and goes on), `parallel_for_tiles` (4,096 tiles against a serial
run), `parallel_chunks_buffer`, `parallel_map_blur` (a 3 x 3 blur that
reads its neighbours, against a serial run; overlapping source and
target trap), `param_alias_capture` (K1: `smooth(grid, grid.cells[0..])`
is race-free because `source` is copied); refused `e4016_task_param*`,
`e7006_capture_slice` (V12), `e6009_*`, `e6009_var_shared_capture`
(K5), `e7015_*`, `e6002_regime` (a W6002 site in a reachable function
of a program with a task literal; the same site unreachable compiles).
*Single-threaded*: (Ic); `threads/tagged_union_plain.mlx` is
byte-identical. *Files*: `sema/blocks.mlx`, `sema/thread_table.mlx`,
`ir/lowering/blocks.mlx`, `ir/thread_check.mlx`, `ir/function_dce.mlx`
and `driver/pipeline.mlx` (where the check runs and how its errors
are reported), `std/src/task.mlx` and `task/` (new). Large.

*As built*, where it differs or was left open:

- **Where it is.** The kinds, T1 and T2 are in `sema/thread_table.mlx`,
  which names std.task's functions and what each may do with its block;
  what a literal captures and what stands still for how long in
  `sema/captures.mlx` and `sema/borrow_walk.mlx`; the contexts, `__drop`
  and `__result_drop` in `ir/lowering/blocks.mlx`. The whole-program part
  is in two files instead of `ir/thread_check.mlx`, which keeps the call
  check: `ir/thread_reach.mlx` reads what each function calls, stores and
  touches (it knows nothing of tasks), `driver/thread_report.mlx` finds
  the entries, follows them and speaks. Steps 22 and 23 build on the
  first and add their entries and codes to the second.
- **A task's context** has a header of 32 bytes: the block's function
  stands in it at byte 24, so that std hands a task on as one address;
  byte 5 says whether the captures lead into the spawning thread's arena
  (`reads`, which E7015's run-time half and the pool ask). The captures
  of every kind but the sequential lie at 32-byte bounds.
- **`__result_drop`** is made only where the result has a `deinit`; a
  scope, a loop and a wait keep nothing of what they are given (T1), so a
  function that is given a `*const Scope` may spawn on it. What such a
  function is given beside the scope it may hand to a task, so the call
  counts as one that captures it: an `@shared` or `@immutable` address of
  something in the scope's body is refused there (E7006), and what it
  leads to stands still until the scope has ended (E6008).
- **The tag check** is lowered in every program and taken out again,
  with its load and its compare, after the unreachable functions of a
  program without tasks: the bytes of such a program are the same
  (`tagged_union_plain`, compared by `run_tasks.sh`), and a program with
  tasks has it in std's functions too. Its trap is `ud1` with the reason
  2, so that a crash report can say what it was, not the `ud2` of IF 7.
- **W7002** (gone with step 23) takes a variable to be written when a function other than the
  one that sets the initial values stores to it, writes it atomically or
  takes its address, and to be free when it is constant data, `@shared`
  or an address that stands still. It is said for variables of the
  program's own modules. What std's functions reach is not the program's
  to change: `mlx4 --report=threads` lists it (about 170 places in a
  program whose tasks allocate), and that list is the migration of steps
  22 and 23.
- **E7015** has both forms in the thread check: a scope's literal that
  reaches `std.turns.turn` and holds a by-reference task is found there
  as a task's body is.
- **The regime gate** is asked of W6002 and W7005. W7006 is an error of
  its own since step 15 made the raw boundary the default, so no site of
  it is left to gate.
- **The serial std.task** is `std/src/task/run.mlx`: the names and the
  promises of the pool's raw interface (step 26), and std/src/task.mlx,
  with the types and the blocks, stands on that module alone. A pool
  takes its place at that one import.
- **`Error.Cancelled`** of a task that was told of its cancel is the
  answer to it, no failure; every other error is the scope's. A task's
  own error keeps its name through `join` and through the scope's end.
- **The sugar** also holds for a scope whose body is one spawn: it gives
  nothing, where the expression rule of step 20 would give a handle.

*Tests*: `tests/run_tasks.sh`, 61 fixtures and what its header says
beside them, all in `tests/threads/`: the plan's names with `_runtime`
where they run, `task_captures_runtime`,
`task_plain_values_runtime`, `task_owns_moved_capture_runtime`,
`task_result_owner_runtime`, `task_scope_helper_runtime`,
`task_arena_runtime`, `task_sugar_runtime`, and those of F2, F5, F6, G3
and G5. `tools/ensure_compiler.sh` asks a compiler for tasks
(`runs_tasks`).

*Reviewed* (2026-12-30): what an attack on this step and on step 20 broke
and what held is in G2-REVIEW.md, "The review of steps 20 and 21". After
it, on the host: the bootstrap and `tools/check_bootstrap.sh`; (Ic) over the
same list, 962 items, 0 differ; `run_raw_boundary` (1144 programs, no
place), `run_threads`, `run_tasks` and the other runners named under
*Run* below. `run_live`, whose clock is 100 times as fast, needs a machine
that is not busy.

*Not there*: `Scope.thread` (it came with step 22) and `pipeline` (step
32). The pool came with step 26, and `tests/run_tasks.sh` runs this step's
fixtures on it since, two bodies at once. A struct, an array or a tuple of owners without a `deinit` of
its own ends none of its fields' owners, in a task as elsewhere
(ownership.xml): a task that gives up such a value it captured leaks them
as any function does.
*Open*: `tools/check_raw_wrappers.sh` lists 15
places of `task/run.mlx` and 3 of `task.mlx`, helpers that make an address
of an integer and are no `unsafe fn` (`scopeAt`, `jobAt`, `heldAt`,
`copy`, ...). LANG 4.7 wants std.task off that list, and the pool's files
have the same helpers.

*Run* (2026-12-29, on the host): the bootstrap to its fixed point and
`tools/check_bootstrap.sh`; (Ic) over the list of the trunk's commit before
steps 20 and 21, 962 items, 0 differ; `run_tasks`, `run_blocks`, `run_borrows`,
`run_classes`, `run_ownership`, `run_raw_boundary`, `run_threads`,
`run_inline` and the other runners of the language, every
numbered test `run_std_modules.sh` runs, `check_copies.sh`,
`check_lsp.sh` and `check_overflow_report.sh`. *Not run*: anything on
brixOS and on aarch64.

**22. L6b with S2b: Safe Threads.** *Compiler*: the kind `@Thread`,
its captures (by move or copy), R5 as **E7008 for thread entries**,
E7012 for them. *std*: real Safe Threads on step 8's raw layer: the
node, the cancel word, check points, the parking-lot join, `stopMs`,
the error rule, a `sibling` wait linked into its scope's waiter list
(H4), kernel waits ended by `thread_alert`. *Migration*: the `unsafe`
around the uses of the closure's 69 safe globals that a Safe Thread's
body reaches (the allocation path first), from the checker's list;
same bytes. *Tests*: runs `thread_two_ends`, `thread_stop_deadline`
(the report and status 70), `thread_error_unjoined`,
`scope_body_cancelled_in_receive` (H4); refused `e7008_thread_global`,
`e7008_drop_entry` (K11), `e7008_thread_timeline` and
`e7008_thread_upcall` (the 17 globals left to their thread); QEMU set.
*Single-threaded*: (Ic), (Is) for the wrapping. Large.

*As built*, where it differs or was left open:

- **Where it is.** `std/src/task/threads.mlx` has the node and its whole
  life; `Scope.thread` in std/src/task.mlx hands it the block's context,
  and the handle `Thread(T)` in std/src/thread.mlx holds the node's
  address. What a task's and a thread's end have in common (the states,
  an error's number, taking a result) is `task/outcome.mlx`. On x86_64
  std.task stands on the pool (`task/raw.mlx`), on aarch64 on the serial
  `task/run.mlx`; there `Scope.thread` is refused when the program is
  compiled (MLX-E5003), for std has no threads there before L11.
- **The node** is a scope of its own, a child of the one the thread was
  started on, and the thread is in it from its first step to its last. So
  one mechanism serves a cancel, a deadline, a check point, a wait and
  the scopes the thread opens, and there is no cancel word beside the
  scope's.
- **H4** came with the pool: a parked thread stands among its scope's
  waiters. The scope's end uses the same list to wake a thread out of a
  `sibling` wait, and `thread_alert` for a call under `task.raw.wait`.
  A kernel call that std makes outside it is not ended: a thread in one
  ends with the call, or with `stopMs`.
- **`stopMs`** counts from the scope's end for all its threads at once,
  not one after the other. The report is std.crash's: the thread's name,
  its native id, where it was started, and the status 70
  (`crash.failWith`). A thread that had not begun when its scope was
  cancelled never begins, and its context is dropped.
- **A scope's body that hands on a `Cancelled`** it was given gives way to
  the error that caused the cancel, for tasks as for threads: the scope
  answers with the cause.
- **What a thread's code reaches** (`ir/thread_reach.mlx`) has two rules
  beside the table of functions that end the program. The modules of std
  that call through hooks (`thread_table.callsOwnHooks`: std.live,
  shared/ends, step 29's watch, the kernel seams) call std's own functions: taken for
  calls of every `fn() -> void`, one allocation made each callback of a
  program a thread's. And the system enters a program with an upcall's
  and a new thread's first function (`systemEnters`), so nobody calls
  them.
- **`unsafe` answers where the address was made.** A use through a
  pointer is trusted when the `&` that made it stood in `unsafe` (the
  checker keeps both places, `Access.at` and `Access.base`: an inline
  function's use of an address it was given stands elsewhere). Only
  std's closure modules have that exemption; elsewhere a variable that
  threads share is `@shared` or under a lock.
- **The migration** wrapped the uses in 20 files of std's closure, for
  the allocation path and for what a thread waits with (poll and its
  hooks, a fork, brixOS's descriptors), and declared `@shared` what a
  connection's names and keys share (std.net.names' table, std.crypto's
  curves and areas): `thread_std_reach` holds the list at zero, on both
  systems. Beyond that there is one more kind of change: hooks that any thread may
  be the first to set (shared/ends, `sync/park`, the pool's place in a
  fork) are atomic words now, not `unsafe`: they were races. (Is), then:
  a program that has none of them keeps its bytes; one with std's heap
  keeps its code, with its variables 16 bytes lower (a hook was an
  optional function); one with std.crash's handler has 584 bytes more,
  the report's words for a thread, and one with raw threads another
  kilobyte (shared/ends' hooks, with their messages).
  `mlx4 --report=threads` lists no place of std's for a thread that
  allocates, and lists none for a task that does.
- **Turns.** E7015 refused `std.thread.Turns` in a thread's own code, for
  it is made of std.turns. std.thread is known now to hand std.turns the
  arena of the thread that runs it (`thread_table.turnsOwnArena`).
- **An error points into std** where the variable or the call stands there;
  its words name the thread's line in the program and the way along
  which it got there. The way depends on what was inlined, so a fixture
  whose message has one marks its functions `noinline`.

*Tests*: in `tests/run_tasks.sh`, under "Safe Threads". The plan's names,
with `_runtime` where they run; beside them `thread_captures_runtime`,
`thread_cancel_waits_runtime`, `thread_allocates_runtime`,
`thread_guide_runtime`, `thread_std_waits_runtime`, `thread_std_reach`,
`thread_forked` (a child that would wait for its parent's thread),
`turn_beside_threads_runtime`,
`thread_joined_twice_trap`, `e6001_thread_captures`,
`e7006_thread_captures`, `e7006_thread_handle`, `e7006_thread_view`,
`e7011_thread_handle` and `e7012_thread_foreign`.
`tools/ensure_compiler.sh` asks a compiler for Safe Threads
(`runs_safe_threads`).

*Not there*: the QEMU set was not run. The programs are compiled for
brixOS without a word, and what runs there is the kernel's part of steps
8 to 13 under them. `Options` has `name`, `stackSize`, `arenaSize` and
`stopMs`; priority, energy, domain and affinity come with step 31. The
handlers of upcalls run on whatever thread the kernel took: what they
touch is outside the check.

**23. L7: R5 strict for tasks.** Write sets, never-written detection,
E7008 and E7012 for task entries, `mlx-codemap threads PROGRAM` (the
static half of the Thread Inspector: per thread entry the globals it
reaches by class, the `unsafe` blocks, the extern functions, the
unsealed types, the functions that index a `[*]T`). *Files*:
`ir/thread_check.mlx`, `tools/codemap/` (a new `cmd_threads.mlx`).
*Migration*: the rest of the closure's wrapping (379 use sites in
all), and the globals thread entries reach (lazy tables to
`std.sync.Lazy` or comptime, lock words and counters to `@shared`).
*Tests*: refused `e7008_*`, `e7012_foreign_call`; runs
`task_allocates`, `shared_under_lock`. *Single-threaded*: (Is).
Medium, plus the migration.

*As built*, where it differs or was left open:

- **One rule, in one place.** `ir/thread_reach.mlx` asks a task's entry
  what it asks a Safe Thread's, of std's variables as of the program's:
  W7002 is gone, and so is the exception for std. E7012 holds for both.
- **Written means more than a store.** The first form of the check
  followed an address as far as the function that took it. An address in
  another variable, in a table's image, in a struct, made a number, as an
  operand of `@asm` or as a clone's stack got past it. It is followed now
  through the variables that hold one, and whoever reads the holder
  reaches both (`e7008_address_ways`, `e7008_atomic_const_view`). What
  still gets past is a number that `unsafe` code turned into an address:
  hole (b) of LANG 2.6, which `mlx-codemap threads` is there for.
- **`@shared` is judged member by member.** A struct with a Mutex beside
  plain members was free of the rule as a whole. A variable that holds the
  address of shared memory is itself plain: it could be given another
  (`e7008_shared_parts`).
- **Never written** counts the program's start: a `var` with an
  initial value that nobody writes afterwards is free
  (`globals_never_written_runtime`).
- **The migration was not the plan's.** `std.sync.Lazy` runs its maker
  under a LEAF lock, and a library's maker reads files and calls the
  allocator it was given, so std's lazy tables became constant tables where the content is known, and
  otherwise a block published by one compare-and-swap (`unicode/kept.mlx`,
  the allocators' records). `std.sync.Lazy` stays what a program uses.
- **The wrapping in the closure** is done for what a task has a use for:
  the heap, std.leaks' and std.live's record of an allocation, a crash
  report's words of context, forks and descriptors. **Not wrapped, by
  decision**, is what belongs to the main thread or to one thread std
  started itself, so that a task that comes to it is refused: the
  recording of frames (`diagnostics.frameBegin`, `frameEnd`), `heap.deinit`,
  `leaks.tick`, the live page's start, end and its own thread with the bus
  behind it and its signal handlers, `crash.install` and the crash
  handler's report, and brixOS's upcalls with std.events. An `unsafe`
  there would have said that somebody had made them safe for two threads,
  and nobody has.
- **std is held to it** by `tools/check_std_reach.sh`: `mlx4
  --report=threads-all` reads every function as a task's body, and what it
  lists for all modules of std is `tools/std_reach.baseline`, which may
  only shrink. What is left is the list above, std.android, whose
  functions are its foreign API, and the loops of std.build, std.http's
  server and std.ui's panel, which begin turns on a thread's own arena
  (E7015). The libraries of `compiler/libc` that
  C and C++ programs link (glib, libxml2, FreeType, soup) are not std:
  their variables are as they were.

*Defects found*, each a variable two threads could write without order;
repaired, not wrapped:

| Where | What two threads did to each other |
|---|---|
| std.unicode, breaks | the boundaries, statuses and line classes of the text being segmented were the module's: two texts at once gave mixed boundaries |
| std.unicode, number skeletons | one scratch decimal for all parsers |
| std.unicode, default locale and zone | setting one overwrote the text others were holding |
| std.unicode, data and tables made at first use | plain "ready" flags: a second thread read an unfinished table (properties, currencies, converters, the data file's mapping) |
| std.sql, error messages and numbers | one buffer for the parts of a message and one for a number's digits: two connections' texts mixed |
| std.sql, depth of nested views | counted over all connections: a deep view in one failed another's |
| std.sql, the value of a missing column | one Value, given to everybody and written by everybody |
| std.sql, the list of open files | a file was unlinked, and a descriptor changed, outside the file's word |
| std.fontconfig, the files read | the module's list: two configurations read at once left out each other's files |
| std.shaping, std.sql, std.fontconfig, the allocator given | a record of four words copied in place: half of the old and half of the new |
| std.truetype, names and arctangents; std.crypto.mpi, small primes; std.h265, scan orders | tables made at first use behind a plain flag, or at every decoder's start |
| std.crypt | the loops gave back the arena with std.turns, the main thread's |
| std.ui on brixOS, Wayland loops | two threads that made an event loop at once were given the same one |
| std.ui.gpu_canvas, std.vulkan, std.live_watch | what opening a canvas found, the built-in drivers' offer, the last error: one variable for all |

Beside them, and no matter of threads: every query with a `group_concat`,
a `max` of a text or an application's aggregate lost its blocks
(`std_libraries_runtime` found it under `MLX_LEAK_CHECK`).

*Tests*: in `tests/run_tasks.sh`. The plan's names, but `address_taken`,
`const_local_ptr` and `fnptr` are lines of `e7008_address_ways`,
`unsafe_outside_closure` one of `e7008_task_global`, and `never_written_ok`
is `globals_never_written_runtime`. Beside them
`std_libraries_runtime` (64 pieces segment texts, convert numbers and hold
a database each; with std as it was before, it crashed in every run),
`task_std_libraries` (a call into every library of std that works on what
it is given), `e7008_task_std_global`, `e7008_reduce_combine`,
`e7008_drop_entry` and `e7008_shared_parts`.
`tools/check_codemap_threads.sh` is the command's test.

*Single-threaded*: what a loader maps of 57 programs stayed the same to
the byte over the closure's wrapping (Is). The repairs of the libraries
change the programs that use them. The compiler makes 318 programs of the
identity list as the trunk's does (Ic: 308 the same files, 10 refused by
both).

*Not there*: nothing of it was run on brixOS; the programs compile for it
without a word. `tools/raw_wrappers.baseline` (step 15) is about 680
entries behind the tree, most of them of the picture codecs and std.task,
and this step's own are not in it either (std.unicode's breaks and kept
strings, std.build's builder): `tools/check_raw_wrappers.sh` fails until
somebody goes through that list.

**24. N1: Nebula, the first user** (RT 7.4, LANG L10). The filter loop
(`filterBlocks` in `projects/nebula/ui/filterdialog.mlx`, today one
thread over 256 x 256 blocks) becomes a claim and a `parallel_for`:

```mlx
var claim = device_module.claimTiles(node.*.device.?, copied.?, maskOf(image), area)   // on this thread
task.parallel_for(claim.jobs(), |job| {            // job: *TileJob, one distinct job a run
    var pool = scratch.local()
    filterInto(job, p, margin, locked, pool)       // p: the parameters, captured by copy
})
claim.deinit()                                     // settles: uniform or unchanged tiles dropped
```

`claimTiles` (new, in `projects/nebula/core/device.mlx`) makes every
target tile the device's own on the calling thread and builds the job
list; it is **a trusted partition, not a proof**: one audited type with
`unsafe` inside asserts that no tile's reference count changes while
workers run (the other honest way, a deep copy of the source area, is
64 MiB a filter run on a 4096 x 4096 layer). First needed (found in
the code): the tile pool and tile counts stay the calling thread's; a
read view whose lookup writes nothing; `scratch.local()`; the lazy
tables of `core/color.mlx`, `transform.mlx`, `blend.mlx` to `Lazy` or
comptime; **everything Nebula reaches free of W6002, `std.ui`
included: a migration whose size step 14's count gives and nobody
knows today**. That is also what any existing program pays to adopt
its first task. On serial tasks the results are bit-identical, so
`projects/nebula/test.sh` is the oracle, and the serial time of the
4096 x 4096 Gaussian blur is recorded here as step 26's base. Then the
same shape for the projection (`core/render.mlx`) and transforms. A
migration of unknown size, then medium.

*Step 24 as built* (2026-12-29, its loops task literals since step 26;
`projects/nebula/test.sh`, its 08_claim and 09_spread):

- **Five loops go over a claim**, written first as serial loops whose body
  is one call that takes the job and values, and `task.parallel_for`
  since step 26: the filters (`filterBlocks`), the projection
  (`core/render.mlx` `update`), moved and drawn transforms
  (`core/transform.mlx` `moveInto`, `drawArea`), and the canvas's smaller
  pictures (`ui/canvasview.mlx` `ensureLevel`). Each is
  `task.parallel_for(claim.jobs(), |job| { filterBlock(job, before,
  numbers, margin, locked) })`; nothing else changed.
- **The claim takes new tiles and puts them in when it settles**; it does
  not break the sharing of the old ones first, as the text above and
  7.4 of SMART-RUNTIME had it. So no pixel is copied that a job
  overwrites, a layer needs no copy to be read from while it is written,
  and a claim there is no memory for leaves the device as it was.
  `claimTiles(target, blocks, pixels) -> TileClaim` gives the next at
  most 256 jobs of a walk (`blocksOf(device, area)`), or as many as reach
  `pixels`; a job is up to 256 x 256 pixels on the tile grid. A job says
  `block()`, and is answered by `write(pixels, stride, was, was_stride)`
  (with `was`, a tile that came out as it was is not put in), `fill(value)` or `fail()`.
  `settle() -> bool` says whether memory was enough (`deinit` cannot) and
  drops blank tiles. The source and the mask are not in the job but
  views the body captures.
- **A view holds its tiles.** `view(device, area) ->
  ?@immutable(*const View)`: a table of the tiles over `area`, a
  reference on each (taken and given back, `dropView`, on the calling
  thread); looking up writes nothing, and the device may be written while
  the view is read. A long filter over frames keeps its two views from
  beginning to end.
- **`scratch.local()`** gives a pool on loan (it comes back where the
  loan's scope ends), of at most 32 that are kept, under a lock: a
  worker's own for one job, with no thread-local block of memory a
  worker would keep for good.
- **The projection's body reads no layer tree**: `stepsOf(image, area,
  pool)` writes the layers down first, as `@immutable` steps with a view
  each.
- **The tables** of `blend`, `color`, `transform`, `adjust`, `artistic`
  and `map` are `std.sync.Lazy`, the mode tables `const`. What the
  bodies still reach that is written: those, the two memories of
  a colour (`threadlocal`, `color.mixed` in atomic words, question and
  answer in one), `patterns.drawn` and the idle pools under a lock.
- **W6002, W7005 and W7006 are 0 before and after**, for Linux and
  brixOS, `std.ui` included: steps 14 to 19 had paid for it.
- **Step 26's base**: the blur (radius 5) through `nebula --script`,
  serial, 9 runs each, on 4 processors of which other builds had a part:

  | Program | Load average | Best | Median |
  |---|---|---|---|
  | before this step | 2.0 | 1345.0 ms | 1461.5 ms |
  | before this step | 8.0 | 1130.1 ms | 1143.9 ms |
  | after it, right after that | 7 | 1054.6 ms | 1070.2 ms |
  | before this step | 3.1 | 1150.0 ms | 1172.9 ms |
  | after it, right after that | 4 | 1087.2 ms | 1119.4 ms |

  (The machine itself was faster at one time than at another, so step 26
  measures its one worker again, in the same minutes as its four.)
- **What cannot be spread was a fifth, and is a twentieth.** Of a blur's
  1.27 s of processor time the filter's jobs were 73%, the
  projection's 8%, the claim, the views and settling 2%; the rest was the
  window, drawn 19 times at 10 ms (a part of the filter was 1,048,576
  pixels, whatever it took), and the smaller pictures. Now the views
  last as long as the filter, the smaller pictures are jobs, and a
  frame's part is as many pixels as take 0.1 s by what the part before
  took, so four threads do four times as many. Of 1.17 s the jobs are now
  89% with one thread. Done by four threads of the test's kind, with
  parts as large as a quiet machine gives them (6 frames), the calling
  thread has 60 ms of its own besides its quarter of the jobs, 340 ms in
  all: at best 3.5 times as fast as one. That is processor time. By the
  clock, with the other builds on the same processors, those four threads
  took 438.4 ms at best and 483.1 in the median, 2.5 and 2.3 times as
  fast. (Step 26 measured it on the pool: "the ports and the threshold".)
- **Two gaps of the compiler** came up here and are closed. (a) A struct
  of plain numbers read out of a job was taken for a view into it, and a
  `std.mem.copy` of 512 bytes and more for storing one (E6007): a copy
  carries the type of what it copies now, and a tile's rows and a block's
  area are copied as they are (`tests/threads/borrow_plain_copies_runtime`,
  `e6007_plain_copies`). (b) A wrong program: an optional struct read from
  memory (a global, a field, a copy of either) and passed by value arrived
  as present when it was null (`tests/980_optional_struct_values_runtime.mlx`).
  The transforms' tables are optional addresses, which cost no copy.
- **Left serial**: a filter about the whole rectangle (its pixels are one
  buffer in the calling thread's memory), `transform.reorient`, brush
  dabs, thumbnails and the histogram.

**25. L8: the deadlock rules** (2.4). Guard markers in lowering
(`guard_begin` also at the entry of a function that takes a guard by
value, K8), kinds and lock levels in `ir/thread_check.mlx`, E7016,
E7017, E7018. *Tests*: refused `e7016_*` (with `hold(@move(g), ...)`),
`e7017_*`, `e7018_*`; runs `mutex_counter` (16 tasks x 10^5
increments, exact), `nested_parallel`. Medium.

*Step 25 as built* (2026-12-30; spec/00-language/threads.xml,
"Deadlocks", is the text; `tests/run_tasks.sh`, `tools/check_std_sync.sh`,
`tools/check_std_waits.sh`):

- **Files.** There is no `ir/thread_check.mlx`: what the lowering notes is
  `ir/wait_notes.mlx`, how each function waits `ir/wait_reach.mlx`, what is
  said `driver/wait_report.mlx`; they stand on `ir/thread_reach.mlx`'s
  Program and run right after `driver/thread_report.mlx`.
- **No marker instructions.** `guard_begin` and `guard_end` are notes
  beside the instructions (`wait_notes.Mark`: at which instruction which
  guard begins or ends), so a program's code is the same bytes with them
  and nothing after the check has to skip them. The begin at a function's
  entry (K8) is one. Beyond the plan a guard on its way is a guard too: a
  result while the cleanups run, an argument until its call.
- **Liveness** is a walk from each begin along the function's blocks to
  its ends, over every way; there is no table of "maybe".
- **A mark's ways are exactly K, its level is not.** The plan gave a
  declared function K and, for a lock, the level of its guard. A
  `blocking(kernel) fn` that takes a Mutex would then hide its level, and
  a leaf (`Once.call`) that takes one would look like a leaf. Now the
  level goes through every mark, and `unsafe` in a declared function hides
  it with the wait. A `bounded` function with no level of its own is a
  leaf.
- **`bounded` and `kernel` are not told apart by E7018.** Both are allowed
  in the same places, and std's kernel waits take locks.
- **Under a leaf**: "its set must be empty" became: no typed lock, no leaf,
  no wait for tasks or threads, no block that was handed in. The word
  layer's locks have no level and are allowed (`Lock` inside `Once.call`
  is how std makes its tables); so is a wait in the system.
- **Drops.** At the end of a scope the compiler drops an owner behind its
  drop flag, a moved one too. A drop that no way makes is taken out first,
  by a walk along the flag; else every channel receiver handed to a thread
  "waited" at the end of the function that gave it away.
- **std.task calls the program's code by its address**, and by type every
  `fn(usize) -> void` was then what a spawn may run. Those few places
  (`execute`, `discard`, `runPiece` and their like) declare a kind and
  stand in `unsafe`; the task's body is held to the guards around its
  spawn through the literal at the call.
- **The run-time halves** (IF 7): a wait for tasks under a typed lock was
  not checked before, nor a wait of a task for another thread in the
  serial std.task's terms; both are (`std/src/sync/held.mlx`: `empty`,
  `free`, `only`, `attend`), on the pool and in the serial runner alike.
- **IF 5's list of waits had holes**: std.http's server, std.net,
  std.audio, std.x11, the Wayland transport, the terminal, std.spawn. The
  check in tools finds them by the code graph and by the numbers of the
  system calls that may sleep. Reads and writes of files declare nothing.
- **Repaired in the tree**: std's own (the raw waits of std.task's pool,
  `std.http.serve`); no program of projects/ breaks a rule.
- **Not seen, and written down** (threads.xml, DeadlockLimits): rings of
  waits among threads, loops over `trySend`, a wait in the system for this
  program itself, raw threads, foreign code, `unsafe`; the drop, at a
  spawn under a guard, of the captures of a task that never begins, where
  its body would have handed them on (the run-time order trap finds it).
  A task run at its spawn is always the new one, whose body was held to
  the guards: a pop gives the newest entry. **Refused though
  right**: a helper that takes `*Guard` and calls `Condition.wait`; a
  `Condition.wait` in a block that uses the guard around it; a
  `TryGuard` that does not hold; a call through a pointer whose type some
  waiting function shares.

**Gate G3** stands before step 26: the join-park round added to the
model `probes/rt3/park.mlx`, and a model of a thief between its two
compare-exchanges (H1, H3: the least reviewed part of the plan); and
decisions 5.8 and 5.14.

**26. S3: the pool.** Behind the same API: workers started on demand
and retired after a second parked, the park protocol, Chase-Lev
deques, the join that runs the awaited task or helps, the scope tree
and cancellation delivered once, `parallel_*` with lazy splitting, the
heap's cache a thread behind `std.shared.heap`, the debug runs
(`MLX_THREAD_CHECK=1`); h264, h265 and the splash crews ported. With
**H1** (a join's park counts as blocked) and **H3** (a chunk that held
job records holds only job records of that size class for the life of
the process; deque headers in the pool's fixed table; `Region` has a
chunk cache of its own), and the rules G3's models added (G3-MODELS.md,
RT 2.3): a join's park sets bit 31 by a compare-exchange and reads the
word again after every wake, the finisher stores done by one exchange
and touches nothing of the record after it but the wake's address; a
deque entry holds the record's index and its 32-bit generation; every
take claims, and reads nothing of a job but its word before its claim; a
deque's indices are never set back; the deque keeps Chase-Lev's three
orders (push, pop, steal); every buffer a grow replaced is kept until
the pool has no thread, and an outside slot is given back after its
owner's last pop (G3-MODELS.md 6); help claims what it takes and reads
its own job's word again after each, and a task help runs whose
`kernel` wait has the joining frame at its other end hangs (G3.10:
stated as not covered unless the owner narrows step 3). std.crash's report of a full arena on a task
names the arena's size and, when the task's scope belongs to a thread
whose `Options.arenaSize` is not the workers', both sizes (IF 9.6).
*Tests*, host and QEMU set: step 21's and 25's fixtures run
concurrently; `task_one_processor` (the park protocol from outside, at
`-smp 1`), `task_join_recursion`, `task_cancel_nested`,
`task_cancel_cleanup_io`, `task_parallel_arena_inline`,
`task_pool_retires`, `heap_shared_cache`, `crash_task_arena_size` (a
thread of a 64 KiB arena runs a `parallel_for` of one item whose body
needs 100 KiB; under the grain the body runs on the calling thread, RT
2.7, and fills its arena: the report names both sizes).
**The pass criterion for what tasks are for**, on the Linux host,
where wall time is real (the build machine has 4 processors; the
median of 9 runs with nothing else running): Nebula's 4096 x 4096
Gaussian blur through `nebula --script` **at least 3 times as fast
with 4 workers as step 24's serial run, and at most 5% slower with a
pool of one worker**. Missed: the step stays open, and the owner
decides whether to lower the number with the measurements in hand
(decision 5.14). On brixOS the same run at `-smp 1/4/16` is checked
for results, not time. **The lock's figures, for G4**: `counters` gets
the `Hold` kind `WORD`, a hold taken by calls 90, 91, 93, 95 and 101
(`brix_trap` picks the kind by the call's number at the take), and the
QEMU set records the pool's fixtures above with `counters.holds` by kind
at `-smp 16` and `64` and `heldCycles` by kind at `-smp 16`, as counts.
*Single-threaded*: (S); the thread cache is not on the plain
allocator's path; of the kernel only the hold's kind changes, (P).
Large.

*Step 26 as built, the pool itself* (2026-12-29; branch `wt-pc-pool`,
ahead of steps 21 to 25: it has no task literal and stands behind a raw
interface, SMART-INTERFACE 5.1a, which the serial `std.task` of step 21
is to call in place of its own). RT 2.3 begins with where the code
departs from the design and why.

- **Built**: `std/src/task/` (`raw`, `pool`, `deque`, `job`, `tree`,
  `range`, `waits`, `local`, `checks`, `system` and `system.brixos`);
  `std.shared.heap`'s cache a thread (`std/src/shared/cache.mlx`); the
  debug runs (`std/src/shared/quarantine.mlx`, `task/checks.mlx`; frozen
  objects read-only are not among them, IF 7); std.crash's lines on a
  task, a loop and an arena's owner; std.sync's waits under a scope
  (`park.underScope`: the JOINs of steps 19 in `channel.mlx` and
  `signal.mlx` are closed). Region has no chunk cache of its own: its
  chunks are the heap's, which keeps freed ones up to 2 MiB, and never a
  job record's (H3 holds).
- **A compiler change came with it**: a program ends when `main` returns
  (`exit_group`), whatever threads it has. `tools/ensure_compiler.sh`
  asks a compiler for it (`ends_with_main`).
- **G3's rules**: G3.1 to G3.7, G3.11, G3.12, H1, H3 and H4 are in the
  code (`pool.mlx`: G3.1 with H1, G3.2, G3.6, G3.11, G3.12; `job.mlx`:
  G3.3, G3.4 and H3; `deque.mlx`: G3.5, G3.7; `tree.mlx`: H4). G3.8, G3.9 and G3.13 are
  groups' (step 32). G3.10 is not covered, as stated: help may run a task
  whose `kernel` wait has the joining frame at its other end. Each rule
  with its function and the test that fails without it: G3-MODELS.md 7.
- **Tests**: 955 (jobs), 956 (scopes and cancel), 957 (workers), 958
  (loops), 959 (the shared heap), 960 (signals, forks), 961 (straits:
  a stopped thief, deep joins, no memory, no threads), 962 (a storm, and
  a program that ends in it), 963 (the deque alone); 945 to 949, planned
  here, were taken on the trunk by then. `tools/check_std_task.sh` runs them at `-O0` and
  `-O2`, on one processor, under the leak check and as debug runs, and
  `tests/threads/task_checks.mlx`'s mistakes with their reports. The
  rules were taken out by hand, one at a time, and a test fails without
  each, but for two that rest on the models alone: a replaced buffer
  kept (the thief's window is two instructions) and a note on the record
  after its job's end that no program reads.
- **Costs** (`tests/threads/task_costs.mlx`; wall time, for each line the
  best of 4 to 22 rounds, so two lines may come from different moments).
  The machine has 4 processors and other work kept them busy; the
  measuring process ran with its scheduling group at nice -15, ahead of
  that work. At the usual priority, the load between 6 and 23,
  nothing can be told: the plain loop alone took from 186 to 461 ms, and
  the parallel ones 149 to 488 ms beside it, now below it, now
  above. So these are what the pool can reach, not what it gives under
  load, and not decision 5.14's measurement, which asks for a quiet
  machine and Nebula's blur (its 5% with one worker is not shown here
  either). A spawn and join 0.17 us on one thread (a call of the
  same function 7 ns), 0.37 us with a worker that takes some; 4096 tiles
  of 44 us in a plain loop 178.0 ms, as a parallel loop with no thread
  177.8 ms, with one worker 91.8 ms (1.94 times as fast), with three 56.1
  ms (3.17), with four 60.2 ms (2.96; the thread that begins the loop
  works too, so four workers are five threads on four processors). The
  processor time of every run is within 2% of the serial loop's. A body that takes and
  frees 32 blocks, three workers: 7.4 us an item by std.heap's allocator,
  1.2 us by `std.shared.heap`; on one thread the cache costs 5 to 8%.
- **Single-threaded** (recorded again since, below): (S)'s host half did
  not pass, on the trunk either (d87a8ad85): it stopped at
  `large-65536`, whose first passes pay about 443,000 instructions once,
  so no pass count divides them. Its
  operations were counted against that trunk one by one instead, the same
  passes on both: an allocation of the heap's classes 2 instructions
  fewer, a large block 3 fewer, `carve-32768` 4 fewer, all others but one
  the same. The one is `turn`, which this count cannot tell: one and the
  same program differs by up to 8,133 instructions between two runs of
  100 turns (std.turns itself is as it was). The recorded numbers
  (ba5ac68fe) are older than the trunk's own changes and want recording
  again. The brixOS half was not run.
- **Not done here**: h264, h265 and the splash crews and Nebula's
  threshold (decision 5.14), which "the ports and the threshold" below
  has; the QEMU set and the lock's figures for G4.
  The pool builds for brixOS and has not run there.

*Step 26 as built, `std.task` on the pool* (2026-12-30; branch
`wt-pc-join`). `std/src/task.mlx` stands on `std/src/task/raw.mlx` on
x86_64, Linux and brixOS, and on `std/src/task/run.mlx` on aarch64; one
import, chosen when it is compiled.

- **`parallel_reduce`'s gathering**: a loop that gathers gives each of its
  pieces an accumulator in the piece's own job record, begun with the
  identity; a piece's is merged behind the one it was cut from, always the
  earlier items first. So the result is that of a loop in the items'
  order for every associative `combine`, whatever was cut and whoever took
  it. Of several errors the first **in time** is the scope's (IF 5.1); no
  loop promises the error of the lowest item.
- **`Error.Cancelled` hides nothing.** With tasks at the same time a body
  that does `try left.join()` is told `Cancelled` because `right` has
  failed. `right`'s error is the scope's answer then (task.xml, Failure).
- **Steps 23 and 25 were to come before** and did not; both are built
  since, and what follows is what step 23 found done. A written global a
  task reached was the warning W7002 for a program's variables, and std's
  were in `--report=threads` alone. In Nebula those were 325 places, none in
  Nebula, std.ui or std's font and picture code: all lie below an
  allocation or a crash (std.live with its bus and profile, std.leaks,
  std.crash, std.diagnostics, the heap, the page allocators, the thread
  block). Steps 22 and 23 went through them: Nebula has none now, on
  Linux and on brixOS.
- **A compiler change**: std.leaks' watch and std.live's sampler reach
  `std.turns` under every allocation, and so every task that allocates in
  a program that installs std.crash was refused with E7015. They ask for
  the main thread first and are no such reach
  (`task_allocates_runtime`).
- **A false way through a type.** The reach of a task goes through a
  function's address to every function of its type, and `Allocator.rawFree`
  led through FreeType's `fn(usize, usize) -> void` to brixOS's thread
  entry, and with it to all a thread may run: four W7002 in Nebula, for
  brixOS alone. The entry has a type of its own now
  (`std/src/thread_os.brixos.mlx`), as the raw layer's `Drop` has.
- **std's waits in the kernel** end with the scope and bring a worker:
  IF 5.1a lists which, which not, and why. `task.sleep` and `task.ready`
  are new.
- **The caller's arena.** A struct written down as a value lies in the
  arena of the turn, the description of a loop, of a task and of a wait in
  the kernel too: some 150 bytes a `parallel_for`, 100 a wait on a socket.
  They put the arena back, the waits through std.task's hook, which knows
  whether the arena is the thread's own (tests/969; Nebula's tests 15, 37
  and 63 allow its transforms and the times it shows next to nothing). What
  stays is a scope's record, 112 bytes: what its block gives back may lie
  after it.
- **Nebula's five loops** are `parallel_for`. `projects/nebula/test.sh`
  passes, and every one of its 45 filters (as a preview and applied, on
  two sizes of picture) and its transforms gives the bytes the serial
  program gave: 220 pictures compared.
- **A level of recursion through a scope costs 18 KiB of stack**, not the
  2.75 that RT 2.3 measured on a runner alone; RT 7.2 says why. 8 MiB hold
  some 450 levels.
- **The tests the step names**: `task_one_processor` is tests/964,
  `task_join_recursion` 967 (and `deep` in `task_reports.mlx`),
  `task_cancel_nested` and `task_cancel_cleanup_io` 966 (by the raw
  interface 956), `task_parallel_arena_inline` and `task_pool_retires` 969
  (957 and 958), `heap_shared_cache` 959, `crash_task_arena_size` `arena`
  in `tests/threads/task_reports.mlx` (`sizes` in `task_checks.mlx`). 965
  holds each outcome of a scope, 968 everything at once.
  `tests/run_tasks.sh` runs every fixture of step 21 on the pool std
  chooses, on one worker, on seven, on one processor, as a debug run and
  with its heap watched, three times each.
- **Identity, (Is), does not hold for the pool**, and is not made to: a
  program without threads has 536 bytes more of zeroed data since the pool
  (the hook of a fork, two of the thread block that std.crash asks, its
  two records of what a thread was at, two words of std.heap, the main
  thread's cache of std.shared.heap and its ends), so the addresses of its
  globals differ; its code is the same instructions, as long as before.
  It is zeroed memory of pages the program has anyway. Taking it away for
  programs that never import std.thread or std.task is not simple: the
  fork's wrapper has to look at the hook where it is called, and whether
  a program has threads is not known where std/bootstrap is written;
  mlx4 lays out every global of every module a program imports, used or
  not. Leaving out those nothing names is a change of the compiler that
  alters every program once, and a step of its own.
  `std.task` on the pool adds nothing to that. What std.net and std.spawn
  gained: a program that reaches one of them has std.sync's word
  `underScope` (16 bytes, with what aligns it) where it had none before,
  and a load and a branch at each of their waits. Compared before and
  after: 173 of the 982 programs of `check_threads_identity.sh` (those of
  the desktop, of brixOS and the Observatory, the tests that name one of
  these modules, every twelfth other test). 113 are the same to the byte,
  7 give no program (tests of a refusal, tests in need of the kernel's
  options), 53 differ: 50 reach std.net, std.spawn or std.task, 3 contain
  the compiler's changed module. The whole list was not run.

*Step 26 as built, the ports and the threshold* (2026-12-30; branch
`wt-pc-join`).

- **Kept work.** A decoder's picture outlives the call that began it: it
  is handed in by one call and waited for by a later one, and a picture
  waits for rows of an earlier one. Both are against the rules of a task
  scope (its tasks end with it, and none may wait for another), so the
  decoders stand on the raw interface, not on task blocks (IF 5.1a, "Kept
  work"): `raw.openKept`, `push`, `closeKept`, `sleepOn`. A kept scope
  lies where its owner keeps it; its jobs are on a deque of their own
  under the pool's lock, any thread hands them in, nobody joins them, and
  a join that helps takes none of them. An owner that closes does take
  its own: with every worker the pool may have in a task that closes a
  crew, nobody else is left to (test 977).
- **The crew** (`std/src/task/crew.mlx`) makes numbered pieces of that:
  begun in the order of their numbers by a thread that runs them at once,
  at most `seats` of them (16) beside the owner's own. That order is what
  makes the wait for an earlier piece safe with any number of workers:
  the earliest of those that run waits for nobody. A worker that sleeps
  in a piece counts as blocked and another comes in its place.
- **When the owner helps.** With one seat the old decoders kept one
  processor busy and let the caller sleep. The owner decodes a picture
  itself while it waits, but only when each seat has another to go on
  with: it is the one that brings new pictures, and with no such bound a
  player's single stream took 12 % longer with three threads (the owner
  sat in a picture while the others had none). Of the rules measured
  against the old program this one gains in every column below and loses
  in none.
- **h264 and h265**: no thread, stack or export of their own; what they
  used of `std.thread`'s system half (`startExport`, `endExport`,
  `leaveSignals`) is gone. A program that decodes is not in the
  safe-thread regime by it, for it has no task block (IF 1 said it would
  be). `threads` is the most pictures at once beside the caller's; the
  threads are the pool's, so 16 on 4 processors no longer starts 16. The
  same pictures (a checksum over every plane of a 1280 x 720 stream of 60
  pictures, each decoder, with 0, 1, 3 and 16 threads; tests 418, 419,
  422 to 424, 671 to 677, 934 and 936; through the WebKit plugin from two
  C threads at once, 0 and 3 threads). Milliseconds, medians, the runs of
  both programs in turn, the measured one in the real-time class, the
  load about 12:

  | | old, 3 threads | new, 3 | old, 1 | new, 1 | old, 0 | new, 0 |
  |---|---|---|---|---|---|---|
  | h264, 60 pictures | 1105 | 982 | 3305 | 1658 | 3069 | 3072 |
  | h265, 60 pictures | 1850 | 1649 | 4489 | 2446 | 4609 | 4681 |
  | the plugin, one stream | 1168 | 1101 | 3188 | 1876 | 3454 | 3502 |
  | the plugin, two at once | 1760 | 1744 | 3216 | 1851 | 3463 | 3577 |

  (3 threads: four runs each; 1 and 0: one run each. With 0 threads both
  do the same work on the caller's thread: the difference is the
  measure's.) At ordinary priority beside the others' work (load 10, four
  runs each, 3 threads) one stream took 2939 ms and takes 2779, two at
  once 5497 and 4052; single runs lie up to twice apart there.
- **The splash** draws its bands in a `task.scope`: the caller and up to
  seven tasks take the next band from one counter, the ones that take
  longest first. A `parallel_range` over the bands was 14 to 29 % slower
  than the old crew with four threads: a loop whose grain nobody gave runs its first item
  alone to learn what one costs, here the longest band of the frame, and
  its halves do not keep the order. So: **a loop of few long items wants
  a grain of 1** (`Options.grain`) or its own counter. The tasks draw at
  nice 10 as the old threads did; brixOS's splash draws alone. 235 frames
  of a boot at 1280 x 720 with 1, 2, 3 and 8 threads and a still at
  1920 x 1080 are the old program's to the byte. A frame, 4 threads: 2616
  us at 3840 x 2160 (before: 2657), 1114 us at 1920 x 1080 (1134), the
  medians of three runs of 60 frames. `tools/check_splash.sh` passes (two
  of its parts are skipped on this machine: no /dev/dri, no second user).
- **The threshold (decision 5.14) is met.** Nebula's 4096 x 4096 Gaussian
  blur through `nebula --script`, wall time of the filter, median of 9 (3
  runs of 3 blurs, the programs in turn in the same minutes); the
  processor time is a run's, its start and its picture included:

  | | median (best to worst), ms | against step 24 | processor time a run, s |
  |---|---|---|---|
  | step 24's serial program | 1160 (1129 to 1189) | | 7.84 |
  | a pool of 4 workers | 291 (285 to 305) | **3.99 x** | 7.05 |
  | 3 workers | 311 (299 to 330) | 3.74 x | 7.02 |
  | 1 worker | 572 (555 to 613) | 2.03 x | 7.09 |
  | step 24's, on one processor | 1136 (1103 to 1214) | | 7.68 |
  | 1 worker, on one processor | 1038 (970 to 1069) | **9 % less** | 6.97 |

  The machine was not quiet (load 17 to 19, other agents' builds): each
  measured program ran in the first real-time class, so nothing of that
  work ran in its place, though it shared caches and memory. Beside it,
  at nice -20 in a scheduling group of its own and a load of 10 to 15,
  the same three gave 1074, 584 (1 worker) and 318 ms (4 workers): 3.37
  x. Two repairs came first, for the pool alone gave 331 ms where they
  give 299 (the same hour): the tile pool gave its blocks to the system
  and took new ones at every pass (it keeps one empty block for every
  three in use now), and each part of a long filter was followed by a
  whole frame of the window on one thread (a frame in which nothing but
  the filter went on draws its bar alone). They help one thread too:
  today's program built with the serial `std.task` takes 1042 ms (992 to
  1098), and against that the pool gives **3.57 x** with 4 workers and
  costs nothing on one processor.
- **What a task costs** (`task_costs.mlx` again, the real-time class, best
  of 5, eight runs in turn with the pool before this change; the load 18):
  a spawn and join 0.155 us on one thread (before: 0.155; a call of the
  function 6 ns), 0.30 to 0.40 us with a worker that takes some (0.29 to
  0.41), a thousand spawned and then joined 0.40 to 0.46 us each with one
  worker (0.35 to 0.43, in four later runs 0.37 to 0.47) and 0.39 to 0.49
  with three (0.35 to 0.51). 4096 tiles: 169.2 ms in a plain loop and in
  a parallel one with no thread, 84.7 with one worker (2.00 x), 42.5 with
  three (3.98), 42.7 with four.
- **(S) on the host** passes again. A turn and a large block are check
  points of std.live, which looks every 100 ms and makes the program's
  live segment, 443,000 instructions, when it is a second old; single
  steps make it that old within a few passes. `live.holdLooks` keeps the
  looks out of `single_speed`, and both lines count the same in every run
  (887 a large block, 211 a turn). `tools/single_thread_speed.expected`
  is recorded again at 79f32bd1b, and a check after it finds every line
  the same. 33 of the 34 are lower than at ba5ac68fe. **`turn` is higher,
  211 where it was 87**: a turn reads the clock since std.live's check
  points (fcd2e1d6f), until the live segment is there; that is std.live's
  price, not the pool's. The brixOS lines are of before std.live and want
  recording; that takes QEMU, which was not run here.
- **Tests**: 970 (the crew on pools of 1, 2, 7 workers and none), `crew`
  in `task_checks.mlx` (a forked child that waits for its parent's
  pieces), `piece` and `blocked` in `crash_silent_ways.mlx` (a worker's
  stack that runs out in a piece), `decoder_pool_ends.mlx` (nothing of a
  crew runs after its end). Taking out any of these makes 970 fail: a
  join that takes no kept job, thieves that look at the kept deque, a
  close that waits, a seat for one piece, a sleeper that counts as
  blocked, the next piece offered by the one that ended, a foreign arena
  told apart, the pieces done before other tasks while the owner sleeps.
  One is not caught: the last look before a worker parks that forgets the
  kept deque (a window of a few instructions).
- **Not run**: anything on brixOS (it builds: the decoders, the plugin,
  the splash). On aarch64, where std has no threads, a picture is decoded
  when it is handed in, before that call returns; it compiles, and has
  not run.

**Gate G4** stands before step 27. It asks for host models, as G3 does,
of what the split lock can race on: (1) a wait's outcome decided by one
compare-exchange against a wake, a hand-over, a deadline, an event, an
alert and the thread's end, the waiter on another processor between its
compare and its enqueue (RT 1.3's promise with no common lock); a stop,
a suspend and a resume, made under the big lock, against a wake made
without it, both sides keeping the thread's mark and its place in the
ready queue under the queue's lock; and a kept alert against the start
of an alertable call; (2) `memory_move` between two buckets against a
wake on each; (3) a processor that spins for a bucket's or the ready
queue's lock with interrupts off while the holder waits for that
processor's flush answer, and the window between a word call's walk of
the tables and its last access of the word, in which it spins for no
lock and answers no flush; (4) with PCID, a load made without the one
lock against a change made under it, in the order of part (3): the
change marks every holder of the space's tag and only then reads the
loaded set, for every change, one whose T is empty too; the loading
processor enters the set, then reads its marks, then loads, and answers
no flush in between; a space's end, and a new space on the same root
frame. No translation under a tag is used after its frame is freed (the
order of `probes/rt2/epoch.mlx`, with tags and both sides); (5) the
idle loop's return to its halt without the lock against a thread made
ready meanwhile. It also asks for an adversarial review of the lock
order (the big lock, a bucket, two buckets by address, the deadline
heap, the ready queue) against every path that takes two, and of every
reader of a brief, a count, a mark or a loaded set that the word path
now writes. The owner sees the models and step 26's figures of the lock
(`counters.holds` by kind at `-smp 16` and `64`, the word calls' kind
`WORD` apart; `heldCycles` at `-smp 16`); no decision is asked.

**27. K5b: the kernel's waits off its one lock** (RT 1.6, step 5 of its
list; RT 1.7). Step 26's workers park and wake through `memory_wait` and
`memory_wake`, and a contended `Mutex` waits and wakes through them.
Before this step each is a kernel entry under the one lock, every flush
drops a whole TLB, and a flush's interrupts are sent one processor at a
time. Four parts, in this order, each with its tests:

*(1) Wake lists on the objects.* A pipe, a socket, and the objects a
`wait` on handles names (a channel, a timer at its expiry, a process at
its end) keep a list of the threads that wait for them, and a process
keeps one of its threads in a `child` wait. A waiting thread is linked
into the list and made ready where the object changes (for a `child`
wait, where one of the process's children ends, stops or goes on), and,
as a thread in a word wait is (RT 1.3), where an event it can take is
sent. The waits `pipe_read`, `pipe_write`, `socket`, `handles` and
`child` leave step 12's polled list. These stay on it: the terminal and
the control side of its session pair (`terminal`, `session_control`),
the keyboard, the mouse, `poll`, and a `wait` that names a device's
handle (the terminal, a framebuffer, a GPU fence). This part is still
under the one lock.

- **As built, part (1)** (branch `wt-pc-kernel`, 2026-12-29; the host's
  tests only, nothing of it has run on a machine). `waiters.mlx` (new)
  has the list (`List`, in the object's own record) and the links
  (`Link`, 64 a thread slot, in a table made with the thread table: 1 KiB
  a slot): to wait takes no memory and cannot fail. A pipe, a channel's
  end, a socket, a process and a thread (`watchers`: whoever holds a
  handle of it), a process's own waits for children (`childWaits`), a
  sound output and the boot archive's jobs have one each.
  - *A wake has two steps in one hold of the lock.* The object says that
    it changed (`changed`, `changedFor`, `ended`), at any point of the
    change: its list is noted, once. The scheduler goes through the noted
    lists (`Scheduler.wakeNoted`) once nothing of the entry is under way:
    before a pass looks at the ready queue, before a thread parks, and
    before the kernel is let go. A thread for which what it waits for
    holds is ready and in no list any more; the others stay. So a wake
    never looks at half a change, a burst of writes is one wake, and the
    objects' modules need nothing of the scheduler's. While the kernel is
    free no list is noted. Part (2) can keep this: what it takes off the
    lock (word waits) uses no list.
  - *A thread that stops waiting leaves its lists* in one place
    (`Threads.takeOut`, which every change of a thread's state goes
    through): a wake, its deadline, an event, an alert, a kill.
  - *What left the polled list beyond the plan's five kinds*: `chunk` (one
    list for the archive's jobs, noted where a chunk is published, good or
    damaged, and its job is free with it: the waiters of another chunk
    look once and stay) and `sound` (a list a sound output, noted where
    the driver takes frames, where the device or its holder goes and
    where one comes in its place: one look each 10 ms while a program
    waits, as before); both were one line at one place, and left on the
    polled list every pipe's change would have asked them. `signal`, `pause`, `sleep` and `alone`, which end at one
    place each. A `wait` that names a thread's handle has the thread's
    list. A `wait` for a **timer** has no list of the timer's: the heap's
    key is the sooner of the wait's deadline and its timers' (a timer is
    set at its making only), so timers' handles are restless no more.
  - *What stays polled*: the plan's kinds, and a `wait` that names any
    node (a sound output's too) or a group, as a whole, in no list. A
    `wait` that names a card's fence, or a kind of handle the function
    does not know, is asked at every pass.
  - *A child's end* goes by the threads that wait for another child
    (`changedFor` with its pid); a stop, a going on, a child whose end
    another thread took and one that changes its group are said too, so
    `wait4(-group)` ends where the last child leaves the group.
  - *An event it can take*: `tell`, `sendThread` and what makes a queued
    event the thread's to take (the upcall set or returned from, the
    kinds claimed or routed, another event thread, the end of the thread
    in the upcall) ready the thread there.
  - *A net under it.* The first processor's tick asks 4 of the waits
    nobody asks whether they are over. One that is goes on, the log says
    "brixOS: a wait was over and nobody said so: kind K, target X,
    process P" (8 times a boot at most) and the audit answers 15
    (`Broken.MISSED`); a thread in a wrong list, or in one it should have
    left, is 14 (`Broken.LISTED`).
  - *Found by the tests, older than the step*: `Process.checkLoaded`
    dropped the other processors of a process's loaded set while a
    `process_replace` or an `execve` waited for its other threads to
    leave them and an event was handled first: the space and the threads'
    slots could be freed under a processor that still ran in them. It
    waits for `leaving` to be 0 now.
  - *Older, seen and left*: two channel ends that lie in each other's
    queues, or one in its own, are held by nobody and never freed; an
    `execve` that an event interrupts answers 12 (`interrupted`), which
    the compatibility layer's caller reads as ENOMEM, and the other
    threads have ended by then.
  - *Tests*: `tests/930_kernel_wait_list_cases_runtime.mlx` (one case
    each), `tests/930_kernel_wait_lists_runtime.mlx` (random calls in
    turns against a model: after every step every wait that is over has
    been readied, once, none that is not, and no link is left) and
    `tests/931_kernel_wait_lists_processors_runtime.mlx` (four host
    threads as processors through the kernel's real entry, all at once):
    the kernel's own modules in a program, on
    `tests/support/kernel_machine.mlx`. `threadtest`'s case `waits` is
    this part's of the tests below.

*(2) The word calls off the big lock.* `memory_wait`, `memory_wake`,
`memory_move` and `thread_yield`, and the switch a wait or a yield
makes, take the one lock no more. Step 7's 256 buckets get a spin lock
each, and step 12's ready queue and deadline heap one each. `brix_trap`
answers its own flush request and sends these calls to their path
before it asks for the lock. A wait's `outcome` is a word of the thread
record decided by one compare-exchange (a wake, a hand-over, a move's
wake, the deadline, an event, an alert, an end); whoever wins takes the
thread out of its bucket and makes it ready. The order: the big lock, a
bucket (two by address), the deadline heap, the ready queue. Every new
spin loop answers flush requests, as `take`'s does. **Between its walk
of the tables and its last access of the program's word through it, a
call spins for no lock and answers no flush**: an answer lets a change
complete its item and free the frame. **The access goes through the
frame the walk found** (the kernel's view of it), not through the
program's address as `User.read32` and K3's `User.write32` do under the
lock: a change clears the entry without waiting for anyone, and the
access through the address would be the kernel's own page fault with a
bucket's lock held (G4's part 3 model, `BY_FRAME`; G4-MODELS.md F1).
So a hand-over decides its waiter and writes the word under the
bucket's lock and only then takes the queue's lock to make the thread
ready (K3, under the big lock, makes it ready first; F2); made ready
first, the new owner could also run on another processor and find the
word without its id. These go the
old way, under the big lock: a call that finds the page not present or
with an incomplete flush item; a call that writes the word (a hand-over,
or the 0 of a hand-over that finds no waiter) and finds the page's entry
without the write bit, copy-on-write or a mapping the program may only
read (there `prepare(.., true)` makes the page the process's own, or the
call is refused); a wait with the flag `owner`, and every call on a
bucket that holds one (priority inheritance follows chains through other
threads); a wait with the flag `alertable`; and a call with the flag
`shared` (from step 34: its key is read from the region record).
**`thread_alert`
stays under the big lock**: the waits it ends are alertable calls, and
every one of them runs under that lock (part (1) keeps the object waits
under it, and an `alertable` word wait goes the old way), while a kept
alert stored without the lock could be missed by an alertable call that
starts under it; an alert is a cancel's, and rare. **A stop, a
suspend and a resume meet a wake under the ready queue's lock**: a stop
or a suspend (under the big lock) marks the thread, or for a stop its
process, under the queue's lock and takes the thread out of the queue
when it is there; a wake makes the thread ready under that lock and
queues it only when neither it nor its process is marked; a resume, or
the process's going on, queues it under that lock. The loaded set is
changed with locked instructions (step 5's `processors.Mask.move`
wrote plainly, under the lock). These stay under the big lock:
`thread_create`, `thread_exit` (it frees a slot and changes the space;
no step takes it off, 3.6 #26), every change of a space, faults,
events, the passes and an idle processor's work (the disk, the polled
list). **A thread's slot and its process's memory go once no processor
is on them, not once the thread is not `running`**: off the lock a
thread is blocked in its bucket while its processor still runs on its
record and its space's tables on the way to the switch, and
`terminate`'s `endThreads` (`scheduler.mlx:488`) frees a thread that is
not running (`left`) and the space when none runs. It asks the
processors' `current` (`on` and the slot) instead, a process whose
loaded set holds another processor lingers, and the switch that leaves
an ended thread or the last processor of a lingering process's set goes
the old way and frees them, as `leaveEnded` does today (G4's part 4
model, `END_BY_SET`; F3). Off the lock that meeting has an order on
each side: the kill marks the thread ended and then reads `on`, the
switch saves the registers, clears `on` and then reads the mark, each
with a locked instruction between its store and its load (without it
both miss, and the slot is never freed: the process lingers for good);
and the switch writes CR3 and only then leaves the old space's loaded
set, where `Space.activate` today leaves it first
(`processors.Mask.move`) and the space could end under the processor
(`probes/g4/part4_end.mlx`, `part4_pcid.mlx`'s `LEAVE_LAST`;
G4-MODELS.md F8). **A thread made ready is not taken from the
ready queue while its old processor is still on it** (`on`): a wake
can come between the wait's enqueue into its bucket and the switch's
save of the registers, and another processor would run it from
registers not saved yet (F7; part (1)'s model has the case). The rule
is (a): every write of the old processor to the record comes before the
step under the queue's lock that marks the thread asleep, and `on` is
cleared in that step's hold (part (1)'s finding 7, and the R5 bullet
below). The alternative (b), writes after that step and a taker that
passes over a thread a processor is `on`, holds only when `on` is
cleared after the old processor's last write to the record and before
its own take of its next thread under the queue's lock (it takes the
thread itself when it finds it queued), and the taker reads `on` in its
hold of that lock: cleared after that take, the thread a taker passed
over stays in the queue with nobody to take it. Cleared in a hold of
the queue's lock is one way; a store ordered after the last write (a
release store; x86 keeps two stores in order) is enough
(`probes/g4/f7_take.mlx`: each taken away is caught; the taker that
passes over and `take_first` were added by the follow-up's check).
From here
`counters`' kind `WORD` (step 26) counts the word calls that went the
old way.

*What G4's models of parts (1) and (2) add to part (2)* (G4-MODELS.md,
`probes/g4`; each rule below is one whose removal a model catches). The
text above says who decides and in which lock order; without the common
lock these are also needed, and none of them is in the code of step 12
or of step 18, which was right under the big lock ("today" below is that
code):
- **The waiter arms before it looks.** Under the bucket's lock, taken
  before the walk, it writes `none` into its `outcome` with a locked
  instruction, then looks for an event or an end, then compares the word,
  enqueues itself, enters the heap and lets the bucket go; an event's
  sender writes the event, and an end its mark, before its
  compare-exchange. So either the waiter sees the event or the sender's
  compare-exchange finds `none`. Today's `waitWord` (`native/threads.mlx`)
  looks first (`eventFor`) and arms later (`wordWait`): without the lock
  a sender between the two finds the thread not waiting, and the thread
  sleeps over the event. An answer the waiter gives without sleeping
  (`would_block`, its own `interrupted`) disarms by a compare-exchange
  `none` -> idle.
- **A wake counts only the waits it decided.** A thread in a bucket may
  be decided by a winner that has not taken its lock yet (the deadline
  pass, an event, an end); a wake, a move's wake and a hand-over pass it
  over and leave it to that winner. Step 18's `Scheduler.wake` takes such
  a thread out and counts it as woken: without the lock a wake is then
  spent on a thread that timed out, and a `Lock`'s waiters sleep while it
  is free.
- **The deadline pass decides under the heap's lock; a winner without
  the bucket's lock looks again.** The deadline pass takes the thread's
  entry out of the heap and decides by its compare-exchange while it
  holds the heap's lock (an entry is in the heap exactly while its wait
  is armed: decided after the lock is let go, the compare-exchange can
  land on the thread's next wait, which another winner's wake let it
  begin, and end it `timed_out` before its deadline), then lets the
  heap's lock go before it spins for the bucket's (held, it would spin
  for a bucket that a waiter holds while it spins for the heap). Then
  it, an event or an end reads the bucket from the record, takes that
  lock and looks for the thread there again: a move may have taken it to
  another bucket meanwhile, and the record says which.
- **A hand-over writes the word before it makes the thread ready** (and
  before it spins for the heap's or the queue's lock, part (3)'s rule):
  else the thread runs, holding what the word guards, while the word
  still names the old holder. Step 18's `wakeWord` writes after
  `wordHand` returns, which only the big lock makes safe.
- **Ready while still on its processor.** A winner makes a thread ready
  under the queue's lock: one that sleeps is queued; one still on its way
  to sleep (it armed, and its compare or its enqueue is not done) is only
  marked readied, and its last step, under the same lock, finds the mark
  and does not sleep. A waiter whose wait another decided before it slept
  goes through that last step too and does not leave the call before the
  mark: else the mark is left for its next wait, or the thread is queued
  while it runs. **That last step comes after its processor's last write
  to the thread's record** (the registers, the restart's `rip` and `rax`,
  `waitingFor`, `inCall`, the charge of its turn), and after it the
  processor reads the record no more: once it is marked asleep a winner
  queues it and another processor runs it. Today's `Scheduler.suspend`
  marks the thread blocked first, then writes `inCall`, and `switchTo`
  charges its turn after; the big lock makes that safe, which a late
  `inCall` on a running thread would not be (`deliverNative` completes a
  call it finds `inCall`). **The same for a thread that gives way
  ready** (a yield, `thread_yield` off the lock; a slice's end, whose
  thread the fast path's switch can take): the step under the queue's
  lock that queues it comes after the processor's last write to its
  record, and clears `on` in its hold. Today `suspend` makes it ready
  (`become`) and `switchFrom` charges its turn after (`userCycles`,
  `cpuTime`): off the lock another processor takes it in between, and
  the two charges of one record race (`probes/g4/f7_take.mlx`,
  `yield_late`, added by the check of G4's follow-up).
- **A move** (`memory_move`, call 95, `memory_requeue` as built) takes
  both buckets' locks by address, one when both words hash to one bucket,
  and puts each thread into the destination's bucket under that bucket's
  lock. A thread decided between the move's look and its act is moved all
  the same (counted as moved); its winner follows it by the record.
- **A plain wait writes its flags before it arms**, and `thread_alert`
  reads `outcome` before the flags: an alert must never end a wait that
  did not ask for one (a `Lock`'s, on the way to the wait it was sent
  for). Step 18's `wordWait` writes `outcome`, then the flags, and its
  `Scheduler.alert` reads the flags before `decide` reads `outcome`;
  both orders are right only under the big lock. The alert's looks and
  its compare-exchange stay under the big lock, and an alertable wait's
  outcome is handed out by its restarted call, which carries the flag
  and goes the old way: so no alertable wait ends and no plain wait arms
  between the alert's look and its compare-exchange.
- **Priority inheritance re-places a holder in its bucket under that
  bucket's lock.** When what is lent to a thread changes, step 18's
  `relend` moves it to its new place in the bucket it waits in; that
  bucket need not hold an owner wait (the holder may wait on a plain
  word), so calls on it go without the big lock. `relend` (under the big
  lock) takes that bucket's lock for the re-place with no other bucket's
  lock held, one bucket at a time along the chain (a lender's wait lets
  its own bucket go before it lends), looks for the thread again under
  it, and writes the thread's new `lent` under it too (`place` of
  another thread there reads the ranks of those in the list). (Found by
  reading; modelled by the independent check with one re-place.)

*What G4's review of the lock order adds to part (2)* (G4-MODELS.md,
the section "The review of the lock order"; reasoned from the code as
merged and step 18's; R1, R5 and L1 then modelled by G4's follow-up,
"The follow-up", which corrected the R5 bullet and added the bullet on a
winner without the big lock). The order holds on every path but those
named here:
- **No re-place with a bucket held.** Step 18's `dequeue` calls
  `unlend`, which calls `relend`, and `inherit` calls `unlend`: every
  winner that takes a lender out of its bucket (a wake, a hand-over,
  the deadline, an event, an end, `disown`, `leave`) would re-place the
  holder in the holder's bucket while it holds the lender's, against a
  `memory_move` that holds the holder's bucket and waits for the
  lender's (L1). Under a bucket's lock a winner only unlinks the lender
  and notes the holder; the holder's `relend` comes after that bucket
  is let go, under the big lock, one bucket at a time. (Modelled,
  `probes/g4/l1_relend.mlx`: the deadlock is found when a bucket the
  chain re-places in has a lower address than the lender's, and only
  then; the rule finds nothing
  with chains of two re-places and a move of a holder meanwhile, which
  the look again follows. Keeping the lender's bucket only while the
  next bucket's address is above it, and letting it go first otherwise,
  is sound too; the rule above is the simpler.)
- **The armed `outcome` is the only test of a word wait.** `sendThread`,
  `tell` and step 18's `alert` decide only for a brief that says
  `blocked` and `memory`, and `decide` refuses while `wordKey` is 0;
  the waiter writes both after it arms, so an event sent in between is
  slept over (R1). Every winner tries its compare-exchange whatever the
  brief says; a thread in no word wait has an `outcome` of its own
  that is not `none` (today `NONE` is both idle and armed); the waiter
  writes its word's key and address into its record under the bucket's
  lock before it arms, and clears them when it disarms. (Modelled,
  `probes/g4/r1_event.mlx`: each part is needed. Either gate alone
  sleeps over the event; with `none` idle a sender decides a wait the
  waiter already answered, and the outcome is left for its next wait;
  with the key written at the enqueue the sender finds no bucket, and
  the decided thread runs while still in its bucket.)
- **A pass decides by compare-exchange too.** `canGo`'s `settle` is a
  plain store after it read `NONE`, and `expire` readies every thread at
  the heap's top: off the lock a wake between the two is overwritten,
  and the thread is queued twice (R2). A pass readies a thread only
  when its own compare-exchange decided it. The same for `decide`
  itself, which every winner calls (a look at `outcome`, then
  `settle`'s store): `thread_alert`, under the big lock, races a wake
  on the fast path for the same alertable wait, and decided by a look
  and a store it decides a wait the wake decided between them
  (`probes/g4/open_cases.mlx`, `ALERT_PLAIN`). With the compare-exchange
  an alert that loses is kept and ends the next wait under the same
  ticket, as step 18's `alert` does.
- **One lock for a brief's flags.** The marks (`reflag`, under the
  queue's lock) and `GONE`, `REMOTE`, `FIRST` (`|=` under the big lock)
  share a byte: every write of it is made under the queue's lock, or
  the two kinds get a byte each (R3).
- **The audit takes the locks it checks.** `Threads.check` takes every
  bucket's lock in the order of their addresses, then the heap's, then
  the queue's (R4).
- **The waiting processor's `on` goes with its last writes.** It is
  cleared in the hold of the queue's lock that marks the thread asleep,
  and stays set when that hold finds `readied`: cleared after it, the
  kill finds two processors on one slot, and the first one's
  `leaveEnded` frees the slot under the second (R5); cleared by a store
  just before it (as this text first said), the kill can come between,
  find nobody on a thread not asleep yet, and free the slot whose brief
  the step then reads, and whose `readied` (another thread's, once the
  slot is given out) it then runs; and a suspend there hears from
  `processorOf` that no processor is on the thread, answers that it
  stopped, and the step runs it on (`probes/g4/r5_on.mlx`,
  `open_cases.mlx`). The kill marks the thread ended and reads `on`
  under the queue's lock; the switch reads the mark after it took that
  lock.
- **A winner without the big lock meets the kill at its queue step.** A
  wake (a hand-over, a move's wake) decides under the bucket's lock and
  makes the thread ready under the queue's lock; in between the kill can
  find the thread asleep, no processor on it, and free its slot. The
  queue step checks under the queue's lock that the slot still holds the
  thread it decided (its id) and that it has not ended, or the winner
  keeps the bucket's lock until that step is done (in order; the kill's
  take of the thread from its bucket then waits for it). Under the big
  lock `decide` -> `readied` is one hold, so the code has no such check
  (`probes/g4/r5_on.mlx`, `wake_blind`).
- **The passes read the queue under its lock** (`scan`,
  `runnableBeyond`, `noteQuiet`, `pinnedWaits`, `kickPinned`): a walk
  that meets a thread taken meanwhile ends early, and `alone`,
  `running` and the queue's count read between two writes can all be 0
  on processor 0, which then starts the first process over (R6). A pass
  that readies lets the queue's lock go first: the heap comes before
  the queue (L2).
- **`worded` and step 18's `waits` are a locked add** (or `worded` a
  count per bucket): written under 256 locks, lost updates make the
  count drift and a later wait take a lower `waited` than an earlier
  one in its bucket, and be woken first (L3).

- **As built, part (2)** (branch `wt-pc-kernel`, 2026-12-30; the host's
  tests only, nothing of it has run on a machine). `words.mlx` (new) has
  the calls: `brix_trap` asks `words.call` before it asks for the lock,
  and goes back to user mode, or takes the lock for the old way
  (`Way.OLD`, counted as `Hold.WORD`), or takes it for what is left
  after a call that is made (`finishWord`: an event of the thread it goes
  on with, that thread's end, no thread to go on with). Both ways begin,
  end and move a wait by the same functions of `scheduler.mlx`
  (`wordBegin`, `wakeHeld`, `handHeld`, `requeueHeld`, the last three
  under the caller's bucket locks). The locks are `spin.mlx`'s, whose wait
  answers flushes (`flushes.mlx`, out of `smp.mlx` so that the thread
  table can use it); who writes what under which is in the head of
  `thread.mlx`. The rules above are kept as they stand; what is decided
  where the text left a choice, or is otherwise:
  - *An outcome has two resting values*: `IDLE` (in no wait) and `ARMED`
    (undecided). `Threads.win` is the one compare-exchange, from `ARMED`,
    so nobody decides a wait a thread is not in, and it is the only test
    for "waits on a word" (R1): an event, an alert and an end ask it first
    and the brief after.
  - *A wake keeps the bucket until its thread is in the queue*, and the
    queue's step looks at the thread's id too: both of the two ways the
    text gives against a slot that is another's by then.
  - *A move never says that the thread is in no bucket.* The record's key
    is 0 once a thread has left its bucket for good, and a winner without
    the bucket's lock (an event, an end, the deadline) takes the 0 for
    that. `Threads.move` wrote it for a moment between the two buckets:
    the winner made the thread ready and left it linked in the second one.
    No model has this case, they move a thread in one step; test 932 found
    it in five of six runs. A move and a new place by rank take the links
    out and leave the key (`unhook`).
  - *A space its holder changes is barred* (`memory.bar`). A change frees
    at once when no other processor is in the loaded set
    (`Process.elsewhere`), and a switch without the lock could come into
    the set right after that look. So the look bars the space until the
    lock is let go, a switch enters the set and then looks at the bar, and
    one that finds it goes to the boot tables and asks for the lock
    (`Way.BARRED`). Where a tag may hold translations of the space every
    change goes part (3)'s way (the marks, then the set) and none frees at
    once; the bar then keeps out the processor that has never had the
    space ("As built, the parts together" below).
  - *Who leaves the last* (F3, F8, END_BY_SET). An ended process with a
    processor on a thread of it, or in its loaded set, lingers
    (`Scheduler.settle`). A processor that leaves such a set without the
    lock notes it (`owed`) and settles it with the lock before it goes to
    user mode. `Space.activate` and `Space.load` enter the new set, write
    CR3, and leave the old one. `process_replace`, whose own space goes
    while it runs, waits for the last ones on their way out
    (`Process.awaitLeft`): they need no lock for that, a processor with no
    thread leaves its space before it asks for the lock.
  - *`Process.checkLoaded` is gone*: with one thread a process may for a
    moment have two processors in its set, the one that let the thread go
    and the one that took it. In its place the audit looks at every
    processor's set (`Broken.LOADED`, 17), and the kernel says once what
    the audit found ("brixOS: the audit of the threads found N at K"); the
    QEMU set fails on that line where it failed on "the loaded set".
  - *Whether a process can be let go where the first one starts over*
    (`holdAll`) goes by the processors that are on its threads, not by the
    threads' states, and in one hold of the queue's lock, which keeps the
    others from being taken after it.
  - *A thread that is made is not in the queue before its maker's entry
    ends* (`Brief.NEW`, `Threads.admit`): its registers and handles are
    written after its slot is given out, and a processor without the lock
    would take it before.
  - *A yield* that finds nobody to give way to answers at once, or goes
    the old way when a polled wait may be over: nobody else would ask.
    *A wait whose deadline has passed* only compares the word.
  - *The counts* (R8): the calls that took no lock and the switches are
    counted a processor (`counters.Each`); `system_info` has three words
    more (37 to 39: the cycles and the holds of `Hold.WORD`, the calls
    without the lock), `sysinfo` two lines.
  - *Whoever sets the soonest deadline says so, whatever becomes of its
    own wait.* A wait with a later deadline that is begun meanwhile leaves
    it to the sooner one's processor to have a timer set (`SOONEST`); that
    one has to say it although its own wait was over before its thread
    slept (`smp.sooner`, `smp.cover`). Found by reading, with a test in a
    fixed order (933).
  - *The tests.* `tests/932_kernel_word_calls_runtime.mlx` runs the
    kernel's own code, from `brix_trap` on, on eight host threads that
    stand for processors, for a minute and a half and more than a million
    entries (its head says what the programs do and what is held against the kernel).
    A processor is stopped for up to 5 ms now and then where the kernel
    reads the clock, so that every order of two processors' steps there
    can come. The interrupts come between two steps of a program and in the
    idle halt. (Since the parts are together its processors have a
    translation cache too, below.) It was seen to fail with each of these rules taken
    out of the kernel by hand, one at a time:
    - a thread whose wait ends while it is on its processor yet is told
      so there, and is not queued (two ways to leave it out); `on` is
      cleared in the hold of the last step; the last step comes after the
      last write to the record (w);
    - the waiter arms before it looks (w), and compares under its
      bucket's lock; a wake, a pass and a deadline decide by
      compare-exchange (R2) (w); the armed outcome alone says that a
      thread waits on a word (R1); a deadline is decided in the hold of
      the heap (w); a wake counts the waits it decided and no other;
    - a word that is handed over is written before its thread is ready
      (w);
    - two buckets are taken by their order (the processors wait for each
      other); a move never says "in no bucket"; whoever takes a thread out
      of its bucket looks again which it is in once it has the lock;
    - a thread that a word call readied is told to an idle processor; a
      soonest deadline is said to whoever has the timer for it; what is
      marked in the queue is passed over; a processor loads the tables of
      its thread before it leaves the old set, and says so when it was the
      last in an ended process's.
    (w: with the gap made wider in the kernel under test, some thousand
    steps; the host rarely stops a thread inside so few instructions.)
    It does *not* see the want of these: a thread that is taken is looked
    at for an event of its (without it the event waits for the thread's
    next entry); an idle processor looks at the queue again after it said
    that it idles (who queues a thread raises the slices' hint as well, so
    that it costs a slice at most); an alert reads the wait's flags under
    the bucket's lock (a few instructions, not seen with the gap made
    wider either). These three stand by the models and by reading.
    Four tests with 934 in a fixed order, or of one step many thousand
    times, are of the review of this part (G4-MODELS.md, "The rules in the
    code": every rule with its place, and what was found): a fault of the
    kernel's own without the lock, an interrupt in the idle halt, the
    deadline pass against a thread's next wait, and a stop beside a call
    that waits for the kernel.
    `threadtest`'s case `words` has the plan's cases for the machine and
    has not run.
  - *Older than this step and found by its test*: a signal's handler of
    the Linux layer's turned a -4 in the rax of a thread that waited in
    nothing into interrupted (a word call that had answered would block,
    or a number of the program's own), and a wait of the handler's own
    was over at once when the call it had interrupted had run out of time
    (`deliverLinux`; the cases of 930).
*(3) PCID and flushes of a range.* Where CPUID has PCID (leaf 1, ECX bit
17), a processor gives each space it loads a tag (a few slots; a slot
given to another space is loaded with a flush), and `Space.activate`
loads CR3 with the tag and without a flush, so a processor keeps the
translations of a space it left. **A slot, and `active`, name a space
by a serial number that is never used twice**, as a memory object's is
(RT 1.3), not by its root frame, which a new space can get: a slot of a
dead space never matches a new one, so `Space.destroy` (from
`Process.releaseMemory`, `Process.load` and a failed `Space.clone`)
writes no other processor's `active`, and a space's end sends nothing
for the tags. The loaded set
then no longer says who may hold a space's translations: the space's
holders do, a set kept beside it. **Both sides keep one order.** A
change marks the space's tag stale on every processor that holds it, in
the loaded set or not, and only then reads the loaded set, with a
locked instruction between; it does so for every change, one whose T is
empty too (a process with one thread that ran on another processor
before), so RT 1.7's "nothing below happens" no longer covers the marks.
A loading processor enters the loaded set, then reads its marks, then
loads, and answers no flush in between; it drops a stale tag's
translations at that load. So a change either finds the processor in
the set and waits for its answer, or the processor finds the mark. The
processors a flush waits for stay those that have the space loaded (RT
1.7). An answer drops its current space's pending pages, one INVLPG a
page up to 32 pages and the tag's translations above that. (It does not
mark the other tags it holds: the change marked every holder itself, and
marks at every answer would cost the translations the tags are for;
G4-MODELS.md, F6.) Without PCID a load writes CR3 as
today, and an answer drops pages the same way. **The tags stay off
until this part's tests have passed on
a processor that keeps tagged translations** (KVM or bare metal): QEMU's
TCG empties its whole TLB at every CR3 write, and has no PCID at all as
of 8.2.2 (leaf 1's ECX bit 17 is not in its table of what it emulates),
so the QEMU set shows nothing of this part. Until then a load
flushes where CPUID has PCID too. What switches them on is a setting,
no constant, so that a machine can try them without another kernel:
`/system/settings/translation-tags` ("As built", below).

*(4) One interrupt for a wide flush.* A change whose processors are more
than half of those running sends `Vector.FLUSH` in one write, the APIC's
all-but-self shorthand (RT 1.7). An idle processor that it or a wake
brings out of its halt first answers the flush. Then it takes from the
ready queue, under the queue's lock, the first thread whose affinity
set holds it, as `scan` does (step 11), and otherwise goes back to its
halt without the big lock, unless step 12's change count moved or a
deadline came. **The order** (G4's part 5 model; F4, F5): the processor
enters the idle set (a locked instruction: written plainly, it writes
back a set that another processor changed meanwhile) before its last
look at the queue and at the change count, and keeps interrupts off
from there to `sti; hlt`; a wake queues
the thread, then reads the idle set and claims one processor of the
thread's affinity (out of the idle set, into the woken set, one locked
instruction: `smp`'s `idle`, `woken` and `waking` are written plainly
today, under the lock); a polled wait made ready wakes one the same way,
not only by the count; and a processor that took a thread wakes another
for a thread still queued, as `kickIdle` does today on the way out, from
the queue alone (its `runnableBeyond` polls the waits, under the big
lock): without that, `wakeIn`'s rule (none woken while one of the set is
coming) leaves a second thread behind, and so does `kickIdle`'s count
on the waker's side (one woken while the queue holds more than are
coming), which can claim the processor already in its loop. So (2)'s
wakes reach an idle processor without the big lock.

- **As built, the idle loop** (2026-12-30, with part (2)). `Scheduler.switchTo` still asks
  once with the lock, enters the idle set, looks at the queue and says
  what the slices' ends go by; then `Scheduler.idles` halts, answers
  flushes, takes a thread and goes on with it, all without the lock. The
  idle and the woken set are one (`idlers.mlx`: a processor's two bits in
  one word, a claim is one compare-exchange, how many are coming is read
  from the words). What is otherwise than the text:
  - *An interrupt that only wakes takes no lock either*: `brix_trap`
    ends a `WAKE` or a deadline's timer that met the idle halt
    (`smp.brought`), and a `FLUSH`, which it answers first. Any other
    interrupt there has the lock, as before, and sends the loop back to a
    look with it (`stirred`): it may have changed what a polled wait is for.
  - *A flush's interrupt alone ends a halt, but no round* (`smp.halt`, 934): the
    processor halts again and looks for nothing, not at the queue either,
    and stays among the idle ones all the while. So whoever made a thread
    ready, set a deadline or changed what a polled wait is for found it
    there and saw to it, or woke it. A look would be harmless where nothing
    is polled; where a program waits for a keyboard, a terminal or a card,
    which is always so on a desktop, each look after a call of anybody's is
    one with the lock, and a wide flush would send every idle processor
    there at once.
  - *A deadline comes first.* A processor that is brought out of its halt
    looks at the heap before the queue: when the soonest deadline has come
    and no other processor's timer is set for it, it goes to see to it
    with the lock. The other way round it would run the thread it was
    woken for, its timer gone with its halt, and the deadline would wait
    for the end of a slice.
  - *Who sets the soonest deadline without the lock* says so to the
    slices' ends and to an idle processor whose timer covers it
    (`smp.sooner`), each side with a full fence between what it writes
    and what it looks at; and when its own wait was over before its thread
    slept, it says what the soonest is now (part (2) above, 933).

*Tests* (`threadtest` part 4, the QEMU set at `-smp 4`, `16` and `64`):
200 threads in reads of 200 pipes, and a writer to each in turn: each
write readies its reader and no other, and the entries a pass visits do
not grow with the readers; the same with sockets, a `wait` on channels
and 200 `child` waits; a signal sent to a thread in a read ends it. 64
threads lock and unlock 16 `Lock`s 10^6 times each, the counts exact.
K3's part 2 runs again. A wake, a deadline, an alert and a kill that
meet one wait give one outcome, and the lock is held exactly when the
outcome says so; a thread woken just as its deadline comes, which waits
again at once with a later deadline, is never timed out before that
later deadline (G4's `deadline_late`). An alert sent while its target
enters a pipe read ends that read. A thread suspended by `thread_set`
while another wakes its word does not run until it is resumed, and a
process stopped while a sibling wakes one of its threads runs none of
them until it goes on. A
hand-over on a word in a page shared copy-on-write with a branched
child leaves the child's word as it was, and one on a mapping of a
memory object made without `Map.WRITE` is refused (`bad_address`). The
big lock is held by the word calls only on the old way. A page two
threads read on two processors, unmapped and mapped again to another
frame while one of them is parked on the boot tables, never shows the
old bytes, with a kernel with the tags and one without. **The tags'
bookkeeping** (under KVM: TCG has no PCID): each slot keeps the space's
change count as of its last drop or answer, a load without a flush
checks that it is the space's count, and where it is not the kernel
says "brixOS: a stale tag ..." once (console and log), a line the QEMU
set fails on, as on step 5's loaded set; `counters` counts the marks
set, the tags dropped and the loads without a flush, and the tests
compare them with what their changes imply; a process that ends, and
one started after it on a processor that ran the first and given its
root frame, loads with a flush. At `-smp 64` an unmap in a process with
threads on 40 of the processors writes one interrupt command, and the
24 idle processors it wakes answer and halt again with 0 takes of the
lock. Step 26's fixtures and `task_one_processor` run again, and the
figures of the lock that step 26 recorded are recorded again, the same
way, beside them. No 64-processor machine is at hand, so the step's
speed is not timed.
*Single-threaded*: a process with one thread makes no word call (an
uncontended lock does not enter the kernel), and every change of its
space still frees at once. It meets (1): a read of a pipe is made ready
by the write instead of by a pass. Once the tags are on it also meets
(3): its translations are kept when it comes back to a processor. (P):
no figure above its bound, and the passes visit fewer entries where the
workload waits on a pipe. (S): the same counts, since no std code
changes and under `-icount` a translation kept or dropped is no
instruction. (Is): of the list, only the kernel's bytes change.
*Files*: `projects/brix/kernel/thread.mlx`, `wait.mlx`, `scheduler.mlx`
(`switchTo` and its idle part, `scan`, `canGo`, `kickIdle`), `smp.mlx`
(`take`, `unlock`, `wake`), `trap.mlx` (`brix_trap`),
`native/threads.mlx`, `memory.mlx` (`Space.activate`, `Space.destroy`,
`forgetActive`, the tags and the spaces' serial numbers), `process.mlx`
(`Process.releaseMemory`, `Process.load`; `prepare` for the old way),
`processors.mlx`, `cpu.mlx` (CPUID leaves 1 and 7, CR4), `counters.mlx`,
`pipe.mlx`, `channel.mlx`, `timer.mlx`, `net/sockets.mlx`,
`native/objects.mlx`; `projects/brix/tools/threadtest/main.mlx`. No call
changes. Large.

*As built: (3), and the one interrupt of (4)*. What the text above
leaves open, and where it was built another way:

- **A space's own words** lie in its PML4, in entries of the kernel's
  half that nothing is mapped through: the serial number, a count of its
  changes, and its holders (a bit a processor, entered at the first load
  under a tag and never left: a processor whose slot has another space
  since is a holder without a slot, and nothing is marked for it). A
  processor has 6 slots, tags 1 to 6, the oldest given away first. Tag 0
  is the boot tables', and every space's where there are no tags; it is
  always loaded with a flush.
- **The count of changes moves twice a change**, before its marks are set
  and after. A load reads the count, takes the mark, and keeps the
  translations only where no change was in the middle of its marks and the
  slot's count is the space's. Where the counts differ and no mark was
  there, a mark was missed: the translations are dropped, the tags are
  given up for good, and the first processor's next tick writes
  "brixOS: a stale tag: ..." once.
- **A change of a process with one thread** has to hold what it takes out
  only where a tag may still have it (`Process.reaches`, `Space.kept`);
  with the tags off it frees at once as before. A process with several
  threads holds it where another processor has the space loaded, or a tag
  may have it; else it frees at once, and the bar keeps the others out of
  the space until the lock is let go. Which processors are asked is known
  only after the entries are written.
- **An entry of the kernel's half that becomes another** (a device's
  window) is in every space's tables, so it marks every slot of every
  processor (`memory.Device.enter`). The plan did not have this case.
  What another processor has under the tables it runs with at that moment
  is not asked for: such an entry changes only while the kernel starts,
  before the others load a space, or after they have stopped.
- **What an answer drops** is told to each processor by the change (up to
  10 ranges between two answers; more are everything), named by the
  space's serial number: a range of a space the processor has not loaded
  any more is nothing to drop.
- **The one interrupt** is used only where every local APIC of the
  machine is known to be this kernel's: each processor the MADT lists
  came in, none was left for its id or for want of room. Else, and where
  half of the processors or fewer are asked, a command each. A processor
  that was not asked ends the interrupt; one that is stopped has its
  interrupts off; an idle one halts again and looks for nothing ("As built,
  the idle loop"). In x2APIC mode every command is
  written behind an MFENCE and an LFENCE (`cpu.Msr.post`): the register
  does not wait for the stores before it, and an interrupt that came
  before what it is about (a flush asked, a hold) would find nothing to
  do.
- **Global pages** play no part: no table of the kernel's sets the G bit,
  so CR4.PGE, which the firmware may leave set, has nothing to keep, and
  INVLPG and the CR3 writes reach every translation.
- **The setting.** Without `/system/settings/translation-tags` nothing is
  different and CR4 is not touched. `on` in it counts from the next
  program that is started, until the machine starts again: a start never
  follows it, and empties the file, so a machine that did not come
  through a try starts as before. `always` counts at every start. `off`
  ends the tags until the next start. On a processor without PCID (AMD's
  before Zen 3) the log says that it has none and nothing changes. The
  README has it for the user (projects/brix/README.md, "Translations
  kept under tags").
- **Counters**: `system_info` has five more (words 310 to 314): the
  processors that keep tags, the marks set, the loads that dropped a tag,
  the loads that kept one, and the interrupts sent to all at once;
  `KernelCounters`, `sysinfo` and the spec's call 52 have them.
- **Tests on the host**: `tests/935_kernel_tagged_translations_runtime`
  and `tests/936_kernel_flush_ranges_runtime` (docs/internals/
  brixos-tests.md) run the kernel's own functions, the first on four
  threads against a model of a processor that keeps every translation it
  is not made to drop, and with every step of one processor put into
  every place of another's. Each order the part rests on was turned round
  by hand once, and each time a test failed; for two of them (an answer
  that reads the epoch only after it dropped its pages, a load that looks
  whether there are tags before it enters the set) a stop was put into
  the gap as well, which is a few instructions wide: without it only
  chance would find them. What the tests cannot show: what
  a real processor does beside what its manual says of INVLPG, CR3 and
  the APIC. Of the tests above, `threadtest`'s part 4 has the word calls
  and the wake lists; its cases for the flushes and the tags are not
  written. `BRIX_THREADS_TAGS=1 tools/check_brix_threads.sh` boots the
  whole set with the tags on, where the processor has them
  (`BRIX_THREADS_ACCEL=kvm`; QEMU's own has not).

*As built, the parts together* (branch `wt-pc-kjoin`, 2026-12-30; host
tests only). Part (3) was built while the big lock guarded every load and
leave of a space. Part (2) made those move without it: a word call's
switch, a yield's, and an idle processor's next thread load a space at any
moment, beside a change of it, its end and the giving of its tag. Each
place that rested on the lock, and what it rests on now:

- **The change** (`smp.noteFlush`; steps 1 to 7 stand in its comment): the
  entries, a full fence, the marks (`Space.mark`, whose last step is a
  locked instruction), then the loaded set, read word by word with
  acquire loads; each processor in it is told its pages, the epoch is
  counted on, each is asked. **The load** (`Space.swap`): into the set by
  a locked instruction, the mark taken by a locked instruction, CR3, out
  of the old set by a locked instruction. A processor the change does not
  find came after the read, so it reads the new tables and takes the
  mark; or it has left, and CR3 named other tables before that.
- **No answer inside a load.** A load runs with the interrupts off, waits
  for no lock and so answers nothing between the set and CR3. A request
  that comes then stays (`wanted`) for the next answer, which goes by the
  space that is loaded by then.
- **Who may be asked** is read from the set alone: a processor in a word
  call has a program's space loaded and is in its set; it answers in a
  wait for a small lock (`spin.mlx`), or ends the call and takes the
  interrupt in user mode. One in the idle loop is on the boot tables and in no
  set; it answers what was asked of it before it left at the first turn.
  One that was asked and left the space since answers all the same:
  nobody is taken out of the set of those asked.
- **Free at once or hold** (`Process.reaches`): `elsewhere` bars the space
  and then looks at the set, `kept` looks at the holders after that. A
  processor enters the holders before it leaves the set, so one that is
  gone from the set is found among the holders. Without tags the bar
  alone closes the rest: a processor that comes into the set after the
  look finds the bar and goes to the boot tables.
- **A tag's place** is its own processor's alone, given and taken with the
  interrupts off; another processor writes only its mark. The serial
  number is written before the mark is taken, and a change reads the
  serial number before it marks: a slot that is given to a space in
  between is either found and marked, or loaded with a flush, which every
  slot's first load is.
- **A space left and loaded again without the lock** meets the same
  count: `CHANGES` moves before the marks and after, a load that finds a
  change under way drops, and one that finds the count moved with no mark
  says so and ends the tags (936's and 935's rule, unchanged). A space's
  own count and marks are one change's at a time, under the big lock.
- **END_BY_SET** (`Scheduler.settle`): the memory of an ended process goes
  when no other processor is in its set, whichever threads it had. Whoever leaves
  a set without the lock looks whether that process lingers, notes it
  (`owed`) and settles it with the lock before it goes to user mode. The
  end writes `lingers` and then reads the set, the leaver leaves the set
  and then reads `lingers`, each with a full fence between: one of the
  two sees the other. `process_replace` waits for the last one
  (`Process.awaitLeft`) before it lets go what its changes held and frees
  the old space.
- **LEAVE_LAST** (`Space.swap`): CR3, then out of the old set. It is the
  one function that writes CR3 with another space.
- **Page tables** are freed in one place, `Space.destroy`, with the
  space. What a processor remembers of the upper levels (the
  paging-structure caches) goes the way of the translations: without tags
  the CR3 write that came before it left the set dropped both; with them
  it is used under that tag alone, whose slot names a serial number no
  later space has, and the first load of whatever space gets the tag next
  drops both kinds. INVLPG for a page drops the upper levels too, so a
  change's answer is no exception.
- **The locks**: a wait for a bucket's, the heap's or the queue's lock
  answers flushes, so the lock of a processor's list of what it is told
  to drop (`flushes.mlx`, `Asked`) is taken with any other held. It is the
  last of all: a few words are copied under it, with the interrupts off,
  and nothing is waited for.
- **The audit of the loaded sets** (`Scheduler.loadedSets`) can meet a
  processor in the middle of a switch, in two sets, and one that the
  machine under it leaves standing there for long. Each counts its
  switches (`switching`, odd inside one), and only one that was in none
  before and began none since is judged.

*What 932 shows of it.* Its eight processors have a translation cache
now: tagged, 64 lines and 8 tags each, last-level tables remembered as
well as pages, filled by every access and ahead of any (before and after
a load of CR3 too), and emptied only by the kernel's own INVLPG and CR3
writes as the manuals have them. Each program has a field of pages at the
same addresses as every other's, which its threads read and write while
they use their words, and of which one at a time has a part mapped anew
in place; programs branch, end and are replaced meanwhile; 60 rounds
without tags, the way of every processor that has none, then 30 with
them (30 and 30 where the table below was made). An
access through a translation from before a change that was over, a table
or a root that was freed, or a tag that has another space's lines, ends
the test at once. Taken out of the kernel by hand, one at a time:

| Rule | 932: tags off, then on | 932: tags on from the start |
|---|---|---|
| END_BY_SET (`settle` does not look at the set) | caught | caught |
| LEAVE_LAST (out of the old set before CR3) | caught | caught |
| the bar (a load does not look at it) | caught | **not caught**: `kept` makes nearly every change wait for answers; 935 catches it (a processor that comes to a space it never had, stopped at each step of a change) |
| nobody asked; one processor left out of the asked | caught | caught |
| no mark | caught by the kernel's own check, and by a stale word with that check off | caught by the kernel's own check |
| a new space's tag not dropped | caught | caught |
| `reaches` without `kept` | caught | caught |
| a processor stays in the set it left, now and then | not run | caught by the kernel's audit |
| the set read before the marks | **not caught** | **not caught**; 935 catches it |
| a wide flush sent to one processor alone | **not caught** (it only delays: the others answer at their next entry) | **not caught**; 936 catches it |
| a flush in the idle halt that takes the lock (`smp.stirs`) | not run; 934 catches it | not run |

**28. L12a: a task reads its parent's owned data** (V12 lifted for
what an owner holds; a plain LOCAL slice still does not cross; LANG
L12's first item). A `const` borrow of an owner (`box.get()`,
`list.items()`) is captured into an extent as an immutable borrow
already is: by the rules that exist after L4 (R4's "used only as
`const` while borrowed", the depth check, R6). One row of the capture
table; reviewed like G2's before it is built. *Tests*: runs
`task_reads_list` (16 tasks sum an `owned.List`, the parent appends
after the scope); refused: the parent appends inside the scope
(E6008). *Single-threaded*: (Ic). Medium.

*As built (2026-12-30).* The review (G2-REVIEW.md, "Step 28") found that
the one sentence above leaves nine things open, H1 to H9, and the row is
narrower and the compiler larger than "by the rules that exist after L4":

- A binding that is a borrow of an owner may lead somewhere else as well
  (one arm of an `if`, a second argument, a function that gives back a
  slice of a global). What the walk assumes for the owner's sake is no
  proof for the task's. Every value the borrow walk follows says whether
  it may lead to what is no owner (`borrows.Value.strays`), and each
  function whose result may hold a plain address says what it gives back
  (`compiler/selfhost/sema/views.mlx`); a view that came out of a call is
  judged when all bodies are read.
- The owner is a binding of the function or a parameter whose own type is
  its address, not one found in memory; it is declared outside the
  extent, and there is one: a scope that came as a parameter has none.
- The view's type holds no LOCAL address behind it. What a guard gives
  stays refused.
- The hold on an owner was lost when the block the view was bound in
  ended and its number went to the next binding: a defect of step 21 for
  its own rows, repaired.
- `std.task.Scope` is `@local` (SMART-INTERFACE 5.1 had it shared):
  otherwise a task of an inner scope could have spawned on the outer one.
- `join` does not end the hold; the scope does. A task's result is still
  no borrow and no view. Safe Threads take none.
- An owner that crosses is asked that its `*const Self` methods write by
  atomics or under a lock only (`spec/00-language/threads.xml`,
  TaskCaptures); std's 104 were read for it.

Fixtures: `task_reads_list_runtime`, `view_captures_runtime`,
`e6008_capture_view`, `e7006_capture_view`, `e7006_capture_given_view`,
and 63 probes in `tests/threads/view_probes.txt` (tests/run_tasks.sh,
tests/run_borrows.sh).

*Hole (e)*, planned as a warning from `ir/escape.mlx`'s facts, is the
error MLX-E6011 ("what is returned leads to `x`, which lies in the
function's frame and is gone with it"; `spec/00-language/ownership.xml`,
Frames), by a walk of its own over the lowered program before any pass
(`compiler/selfhost/ir/frame_returns.mlx`): the escape analysis asks
whether something may outlive the frame and answers yes when it does not
know, which would refuse right programs, and it runs behind the inliner,
so that the levels would differ. An array or a struct made in a function
lies in the arena, not the frame, and may be returned as before. An
address into the frame stored in a global stays open. The walk looks at
a result that holds a struct by its address too (a `!Point`, a tuple
with one), which is mlx4's own to copy out of the frame, and found it
missing in one place: a struct a `for` gives, returned from the loop in
a tuple or an error union, was read out of the frame of the function
that had returned (`sum(try find(rows), over(rows))`). It is copied out
now as a `const`'s is (`tests/985_returned_addresses_runtime.mlx`).

**29. O1 + L9: the Thread Inspector, run-time part.** Its data exists
from step 26: workers, the task tree by scope, waits and locks, lost
ownership, the pool. Under `MLX_TASKS=1` std.task shares a memory
object (brixOS: a listener node `/temporary/mlx/tasks/PROGRAM-PID`;
Linux: a mapped file); `tools/codemap/tasks.mlx` and `mlx-codemap
tasks`; `projects/observatory/threads_view.mlx`, which also shows step
11's thread list for any process (raw and C threads); the compiler's
`.mlx_tasks` section. The other stages are where their data is: crash
reports and the profiler in step 8, the list in step 11, the static
view in step 23, the kernel's full accounting in step 31, the lanes in
O2. Medium.

*Step 29 as built* (2026-12-30, branch `wt-pc-inspect`; RT 6.4 says
where the code departs from RT 6.1 to 6.3 and why).

- **The program's side**: `std/src/task/watch.mlx` writes, with
  `task/watch/` (`layout`: the records; `os` and `os.brixos`: the shared
  memory); `sync/watched.mlx` is how the typed locks, the parking lot, the
  channels, Lazy, Shared and Frozen tell it. The pool's files (`pool`,
  `tree`, `waits`, `range`) call it in lines of their own: `if watch.on()
  { watch.begins(local, job) }`. The program's end is told by std.live's
  hook after `main`, a crash by the handler, a thread's end by
  `shared/ends.mlx`.
- **The reader's side**: `std.taskwatch` (spec/04-stdlib/task.xml,
  Watching), with `find` and `find.brixos` (the watched programs, the
  user's processes, a process's threads), `code` (a place's name from the
  program's file) and `literals` (`.mlx_tasks`). `mlx-codemap tasks
  [PROGRAM|PID]` is `tools/codemap/tasks.mlx` and `cmd_tasks.mlx`;
  Observatory's *Threads* is `projects/observatory/threads_view.mlx`, the
  fourteenth finding, with *Watch threads*, *Color by Task time* and *Lock
  waits*, and any process's threads.
- **L9**: `.mlx_tasks` (docs/reference/formats.md; `object/task_table.mlx`)
  is in no loaded segment: 139 programs without a block literal are byte
  for byte what they were, and one with literals differs in the section
  alone. `mlx-codemap crashes` counts the crashes in tasks by the task
  (`path:line:task`); `tools/check_crash_report.sh` has the case.
- **What a program without the variable pays**, counted in instructions
  (`mlx-profile --count`, the trunk of ca8c212fc beside it): a spawn and
  join on one thread 1,726, 1,675 there; a typed lock taken and given back
  457, 440 in the trunk of abc89a559; a scope opened and closed 296, 275
  there. That is a load and a branch at each place, and no call: one where
  a task is spawned, one where it begins, one at its end, one where its
  record goes back, and one each where a lock is taken and given. Once a program, before its first scope,
  the environment is read once more (as it is for `MLX_TASK_WORKERS` and
  `MLX_THREAD_CHECK`): 10 to 14 instructions for each byte of it, 174,000
  with one of 12 KiB. A program without tasks has none of it, but for the
  load at its end if it is one that std.live follows.
- **What one with it pays** (`tests/threads/task_costs.mlx`, the process's
  processor time for each task, the best of nine rounds, the trunk and
  this branch in turns on a machine loaded to 30 and more; the trunk,
  without the variable, with it): a spawn and join on one thread 174, 178
  and 916 ns; with one worker 343, 355 and 1,770; a thousand spawned and
  joined by the scope, one worker, 211, 201 and 1,695; three workers 289,
  197 and 1,454 (that without the variable is no faster than the trunk:
  so far apart are two runs here). A watched task that does nothing costs
  five to eight times as much. Tiles of 43 us in a parallel loop: 42 to 44
  in all three, no difference to be seen. The wall times were too much the
  machine's to say anything. The shared object is 896 KiB, whatever the
  program does.
- **Safe Threads** (step 22): `task/threads.mlx` tells of a thread's start,
  its first step, its end and its release, and the tree has it under the
  scope it was started on, with its name, how it goes and what it waits
  for; `Thread.join` and a scope's end wait for "the end of thread NAME".
- **Tests**: 990 (a known tree of tasks, waits and locks, read by another
  process while it stands: every record, its place, since when, the
  system's thread list beside it, what is left at the end), 991 (readers
  of a busy program, some killed while they read: no copy said to be
  whole is a mixture, also of two values that had one address; without
  the word's second look the test fails), 992 (killed at any moment,
  crashed in a task, forked, become another program by execve, fuller
  than its tables; mode 0400 and another user refused; its picture
  written over while it works), 993 (Safe Threads: more of them started
  and joined than the table has places, then three that stand still, each
  found by name; what counts as a cancelled scope), 994 (a watched
  program leaves no more in its thread's arena than an unwatched one; a
  lock reached by more ways than the table has places is counted whole;
  the program's file, which a picture names, broken in every number its
  reader uses);
  `tools/check_codemap_tasks.sh` (the text, a crew's owner, a ring of
  waits, `.mlx_tasks` of a program that does not run);
  `tools/check_observatory.sh`'s last part (the view, by clicks).
- **Not shown to hold**: on brixOS a watched program and `mlx-codemap
  tasks` have run (below), Observatory's view has not. On Linux "a reader cannot write
  into it" holds for what maps it as `std.taskwatch` does and for other
  users, not for a process of the same user that changes the file's mode:
  that one can spoil the picture (no number in it leads the program or a
  reader out of its tables, 992) and end the program by cutting the file
  short. A ring
  is looked for along the first holder that waits itself, so one through
  the second reader of a RwLock is not found.

**Phase C on brixOS** (2026-12-30, the joined tree, QEMU with four
processors; no real machine yet). An image with the tests of tasks,
Safe Threads, borrows, blocks and typed `std.sync` (955 to 985 and
`tests/threads/`, 125 programs) runs them all: 125 pass. Not in it are
those whose means are Linux's: 960, 961, 969, 978, 990 to 994 (fork,
ptrace, `/proc`), and 966 and `thread_std_waits` (sockets on the
loopback address). 956, 968 and 970 pass under `MLX_TASKS=1` as well,
and `mlx-codemap tasks` reads the picture of a program that runs. The
lean image comes up to the desktop, Pulsar and Nebula with it, and the
kernel's audit finds nothing.

- **What the run showed: the clock.** Of the 30 million system calls of
  that session 1.6 million were on words and took no lock; 28.4 million
  took it, and nearly all of those were `clock_read` (the pool measures
  its loops' grain, tests wait by the clock). It needs nothing the lock
  guards: the clock's figures are written once at the start, and the last
  moment told is one atomic word. It is made where the calls on words are
  (`words.mlx`, `time`) and counted by processor (`Each.clocks`). With it
  the same tests take the lock 0.48 million times for system calls, and
  hold it for them an eighth as long (48 x 10^9 cycles for 379 x 10^9);
  `threadtest`'s case `words` holds that 4,000 readings take the lock
  fewer than 250 times and never go back.
- **What stays under the lock**: page faults, files, a change of an
  address space, processes and their ends, handles and channels, and the
  idle loop whenever a wait is polled for.
- **Before and after, with threads at once.** The kernel before step 27
  (dda09ba7a) and this one, built by one compiler, run one program (QEMU,
  four processors on four of the host's; a second's worth, medians of
  three runs in turns). Threads that hand a word to each other and wait:
  one pair 60,000 before and 49,000 now, two pairs at once 20,300 and
  130,900. Wakes nobody waits for: one thread 137,000 and 225,000, four
  172,000 and 785,000. Readings of the clock: one thread 133,000 and
  255,000, four 156,000 and 879,000. Pages first touched, still under the
  lock: one thread 88,000 and 88,000, four 66,000 and 70,000. So what
  left the lock grows with the processors where it did not, one pair alone
  is a fifth slower (not looked into), and faults do not grow.
- **(P) on this tree** (five runs, medians, instructions; in brackets the
  record of 2026-12-17, older than phase B's last steps and so not phase
  C's own share, which is in the next point): one processor: a call 3,850 (3,595), a
  fault 9,170 (8,723), an interrupt 13,705 (10,175), the idle loop 3,062
  (4,471). Four: a call 5,018 (7,291), a fault 10,326 (9,293), an
  interrupt 10,358 (4,880), the idle loop 2,737 (3,281). So calls with
  several processors and the idle loop are cheaper, everything else is
  dearer, and `tools/check_brix_passes.sh` fails at five bounds: the
  call, the fault and the interrupt with one processor, the fault and
  the ticks that take the lock (2 for a bound of 1) with four. Nothing
  was recorded anew.
- **Phase C's own share of (P)**, against a run directly before it: one
  processor: a call 3,816 to 3,850, a fault 9,135 to 9,170, an interrupt
  12,122 to 13,705, the idle loop 4,597 to 3,062. Four: a call 7,310 to
  5,018, a fault 9,793 to 10,326, an interrupt 5,661 to 10,358 but 872 of
  them for 2,014, the idle loop 3,959 to 2,737. Calls, faults and
  interrupts of the whole workload together: 0.8 percent more with one
  processor, 30 percent less with four.
- **Voyager**, linked again with this tree's libraries (the C library's
  threads, `std`'s codecs and painting): on Linux it loads a page of
  GitHub, comes to rest at 0 % of a processor and plays the page of
  `tests/tone.html` to its end. Not run on brixOS with this tree.

**A pair of threads, after phase C** (2026-12-30; QEMU with four
processors on a host of four that other work shares, no real machine
yet). Phase C left one pair of threads that hands a word to and fro
slower than before it, while two pairs at once were six times as fast.
The cause was counted, one part was taken away to see it, and the
repair is a look at the ready queue before a processor idles
(`looks.mlx`, `Scheduler.looksFor`).

- **The cause, by counts.** The kernel of that day with counters at
  each branch of the word path (never committed), six runs of a second,
  390,000 hand-overs. In 82 of 100 hand-overs the wake finds nobody
  asleep: both threads run, each on a processor, and need no kernel
  beyond the call. In 18 the other thread sleeps already, and in 16.5 of
  them its processor has nothing else to run. That processor then goes
  the idle way: it takes the kernel's lock (the one thing the word path
  was built to avoid), charges the thread, looks for ends, signals and
  polled waits, scans, commits its space, lets go and halts: 108,000
  cycles each time in QEMU, 68,117 times in those six seconds, more
  than a second of the lock per second. And the wake that follows
  sends an interrupt to an idle processor: 15 for 100 hand-overs, 11 of
  them in vain, because the thread's own processor, still on its way
  to the halt under the lock, took the thread in its scan (39,800 of
  64,200 idle ways never reached the halt). The kernel before phase C
  was not counted this way; its wake ran under the kernel's lock, and
  its idle way held that lock 8,600 to 13,100 times in a session of the
  bench where the tree before the look held it 13,400 to 55,600 times.
- **One part taken away.** With the processor kept from the idle way
  for a fixed time (it polls the ready queue first; an experiment, not
  the repair), six runs each: 0 µs 46,000 to 69,000 hand-overs a second,
  5 µs 41,000 to 114,000, 20 µs 248,000 to 278,000, 50 µs 253,000 to
  279,000, 200 µs 181,000 to 291,000; the idle way's holds of the lock
  fall from 63,242 to 6,817 (20 µs) and 1,382 (200 µs). So the idle way
  is the cost, and a wait as long as the other thread's turn takes it
  away. The numbers are QEMU's: a real processor's turn is shorter.
- **The repair.** A processor whose thread slept on a word and which
  has no other stays in the thread's space, interrupts off, and looks at
  the ready queue under the queue's small lock until a thread is there
  or its time is up; it answers flushes meanwhile, as every wait with
  interrupts off does. What it finds it runs as a thread found at once
  (`words.next`); what it does not find sends it the idle way as before.
  Three things bound it:
  - *How long*: as long as the idle way and back last cost this
    processor, measured by itself (from the decision to idle to the
    halt, and from the waker's interrupt to the thread running; an
    average over eight, never above 100 µs). So the look never costs
    more than what it can save, on any machine, with no figure of ours
    in it. Nothing measured: no look.
  - *Whether*: a look that found a thread gives the processor hope (two
    points, eight at most), one in vain takes a point. Without hope it
    looks once in 64 sleeps. A thread that sleeps for a timer or a
    device never finds one, so a machine at rest goes to its halts as
    before.
  - *Until when*: not past the soonest deadline, also one that is set
    while it looks (below, "Looked through"), and not at all with one
    processor.
- **Who is told** (the new rule; model `part6_look`, G4-MODELS.md,
  "After the gate"; `tests/937`). The processor that looks says so in
  the set of processors on their way (`idlers.mlx`, `come`): a wake
  counts it as one that will take a thread and sends no interrupt for
  the first. That word is not needed for safety, only to keep the
  interrupts away; it has a price in two orders. A processor that took
  a thread while others are queued tells an idle one (as a woken one
  does), and it reads the queue's count for that only after it said it
  comes no more. Both orders lose a wake when left out (the model
  finds each; 937 fails without either).
- **Counts with it** (the same counters on the kernel with the look,
  six runs, 1.65 million hand-overs): 2,513 idle ways (0.15 in 100, for
  16.5 before), 2,261 interrupts sent by wakes, 14,639 looks that found
  a thread and 1,436 in vain, 0.44 seconds looked in all; the measured
  cost of the idle way 59 to 82 µs by processor. So an idle take of the
  kernel is left for 1 hand-over in 650.
- **Figures** (QEMU, four processors; the kernel before step 27,
  dda09ba7a, the tree before the look, and with it, built by one
  compiler; five runs of each in turns, medians, lowest and highest in
  brackets; a second's worth each, per second):

  | | before phase C | before the look | with the look |
  |---|---|---|---|
  | one pair | 68,500 [61,300 to 75,400] | 31,900 [25,100 to 66,700] | 290,900 [225,700 to 302,000] |
  | two pairs at once | 28,500 [20,700 to 45,900] | 107,000 [41,900 to 202,600] | 306,600 [238,700 to 584,800] |
  | wakes nobody waits for, 1 thread | 139,000 | 237,000 | 237,900 |
  | the same, 4 threads | 172,300 | 627,500 [392,300 to 878,400] | 624,700 [476,700 to 889,600] |
  | the clock, 1 thread | 134,200 | 257,500 | 256,700 |
  | the clock, 4 threads | 157,800 | 670,100 [628,900 to 817,700] | 851,400 [623,200 to 881,400] |
  | map, touch, unmap, 1 thread | 87,600 | 85,900 | 86,000 |
  | the same, 4 threads | 61,500 | 68,800 [62,000 to 72,800] | 67,100 [38,000 to 72,200] |
  | pages first touched, 1 thread | 90,500 | 89,900 | 90,000 |
  | the same, 4 threads | 74,200 | 80,900 [75,900 to 87,900] | 78,100 [46,900 to 84,000] |

  One pair is 4.2 times what it was before phase C and 9 times what it
  was before the look; two pairs nearly 3 times. The rest is where it
  was: the four-thread rows of faults are 3 percent lower in the median
  with one low run each (38,000 and 46,900, while the host was busier),
  which these five runs cannot tell from chance; the look does not run
  there (a fault takes the kernel's lock, no thread sleeps on a word).
  The idle way's holds of the lock in a whole session of this program:
  8,600 to 13,100 before phase C, 13,400 to 55,600 before the look,
  2,200 to 3,900 with it.
- **One processor** (three runs in turns): one pair 26,400, 34,300 and
  33,300; two pairs 25,800, 35,000 and 34,600; the rest within a
  percent. The look is not made there. Because the pair's medians stand
  3 percent apart, the pair alone was run six more times in turns, six
  seconds each: 33,300 [30,500 to 35,200] before the look and 33,800
  [33,500 to 34,200] with it. No difference is shown.
- **What programs use** (a bench of its own, two threads, four
  processors, five runs in turns, medians): a `std.sync` Mutex both
  want all the time: 2.97, 2.97 and 2.95 million takes a second (it
  seldom sleeps: unchanged). A turn passed by a `Condition` under a
  Mutex: 10,000, 35,000 and 859,000 [398,000 to 1,113,000]. A request
  and its reply through two `Channel`s of one place: 10,600, 12,000 and
  65,700 [32,900 to 81,100]. The Condition's figure is not the look's
  alone: with a partner that answers within the wait's own spin
  (`parking.park` spins before it sleeps) most turns need no kernel at
  all any more, and how often that holds depends on how fast QEMU runs
  the other processor.
- **A machine at rest.** Three threads that each sleep on a word until
  a deadline 16 ms away, for ten seconds, nobody wakes them (a frame's
  timer); three sessions in turns, start and shell included. Halts:
  3,696, 3,714 and 3,657 before the look; 3,740, 3,564 and 3,961 with
  it. Of about 1,370 sleeps with nothing to run, 18 to 20 looked (one
  in 64), all in vain, 1.8 to 2.2 ms in all: 0.005 percent of one
  processor. So a desktop that idles halts as often as before and does
  not look; a processor's use at rest does not rise by more than that.
- **(P) with the look** (`tools/check_brix_passes.sh`, five runs,
  medians, instructions; in brackets the tree before the look, from
  "Phase C on brixOS" above). One processor: a call 3,850 (3,850), a
  fault 9,170 (9,170), an interrupt 13,726 (13,705), the idle loop
  3,064 (3,062). Four: a call 5,016 (5,018), a fault 10,314 (10,326),
  an interrupt 10,232 (10,358), the idle loop 2,601 (2,737). The 21
  instructions an interrupt and the 2 an idle round cost more with one
  processor are the look's bookkeeping on the way through the idle loop
  (whether a way to the halt is being measured). The check fails at
  four of the five bounds it failed at before (the call, the fault and
  the interrupt with one processor, the fault with four); the fifth,
  the ticks that take the lock with four, was 0 in the median this time
  (0 to 2 by run, as before). Nothing was recorded.
- **(P) recorded anew** on 31 December 2026, by the owner's word
  (60fa28c47; `tools/brix_passes.expected`). The workload is another one
  since the coreutils gather their output (07297c20f): 17,971 calls for
  816,152, together 365 million cycles in the kernel for 2,934 million.
  The calls left are the dear ones, 20,310 instructions each with one
  processor; the figures above (3,850) are with the coreutils of before.
  Four bounds were raised by hand (the call at both processor counts,
  the interrupt with one, `quiet_entries` with four). A few instructions
  more in every call are now below this check's 1 percent:
  `tools/check_brix_costs.sh` holds the cheap calls one by one.
- **What is QEMU's, and what is not proven.** All of this is measured
  in QEMU's translated processors on a shared host. The size of the
  gain is QEMU's: there an interrupt to a halted processor and its way
  back cost 60 to 100 µs, on a real processor a few. What does not
  depend on it: the counts (16.5 idle takes of the kernel's lock for
  100 hand-overs, 0.15 with the look), and that the look lasts what
  the halt costs on the machine it runs on. Not measured: any real
  machine, the owner's with eight processors least of all; more
  processors than four; a pair whose threads are held to one processor
  (they find each other without the look). Left as it was: the idle way
  itself still takes the kernel's lock for a word's sleep (the 0.15),
  and a wake still wakes the lowest idle processor, not the one the
  thread ran on last.
- **Looked through** (the same day, by a second reader who tried to
  break it; QEMU again, the host busier: its load was 3.5 to 7).
  - *Found and repaired: a deadline set while a processor looks.* The
    look read the soonest deadline once, as it began. A thread on
    another processor that then waits with a sooner one and goes on
    with another thread asks for a timer (`smp.cover`) and finds no idle
    processor: the one that looks is none. It looked on for its whole
    time, up to 100 µs past that deadline, where on its way to the halt
    it would have set its timer for it. Now `smp.cover` counts every
    deadline it finds with nobody's timer set, and the look reads the
    heap again where that count changed (the count before the heap; the
    deadline is in the heap before it is counted). `tests/938` has the
    order: before, the look lasted 49,900 ns with a deadline 10,000 ns
    away; now it ends there.
  - *Tried and held* (`tests/938`, the same machine in a fixed order): a
    flush asked of the processor that looks is answered at its next
    look; a thread held to that processor is taken by it and no idle
    one is sent an interrupt; a thread held to the idle processor alone
    has that one sent the interrupt, and the one that looks passes it
    over and takes its own; a suspended thread resumed by a call with
    the kernel is left to the processor that looks by that call's way
    out (the polled waits a way out finds over are made ready by it, so
    the processor that comes finds them in the queue: none is left
    unasked); with one processor none looks; the words of `idlers.mlx`
    for a processor beyond the 32nd. By reading: a process that ends
    while a processor looks in its space keeps its memory until that
    one leaves (`lingers`, as for any processor on its way out), a
    replaced or freed one waits for it (`Process.awaitLeft`), nothing of
    the thread that slept is read by the look.
  - *A machine at rest, by the host's own count.* The ten idle seconds
    of the program above (three threads, deadlines 16 ms away), three
    sessions of each kernel in turns: QEMU took 2.07, 1.98 and 1.73
    seconds of the host's processors before the look and 2.13, 1.88 and
    1.40 with it (a halted processor of the guest costs the host
    nothing, one that looks costs it whole); the idle loop held the
    kernel 4,009, 3,994 and 4,057 times before and 3,954, 4,160 and
    4,083 times with it; 0.10 to 0.12 seconds of user mode both. No
    difference is shown.
  - *The gain, again.* Five sessions of each kernel in turns, the whole
    bench: one pair (ten figures each) 21,100 [16,900 to 49,000] before
    the look and 185,600 [21,200 to 299,700] with it; two pairs 35,800
    [9,600 to 143,400] and 223,200 [29,200 to 310,400]; the idle loop's
    holds of the kernel in a session 9,500 to 32,800 and 3,700 to
    10,400. Both columns are lower than above because the host was
    busier; the lowest run with the look is as slow as the tree before
    it, so under a host that takes the other processor away the gain
    is gone, as said. Wakes, the clock, mappings and touched pages show
    no difference these runs can tell (one thread: 206,700 and 238,300,
    250,300 and 251,500, 84,300 and 81,300, 86,600 and 88,500; four
    threads spread by a factor of two in both columns).
  - *Left open by this reading.* (1) The idle work of the kernel (what
    changed goes to the disk, `volume.commitIdle`, `trimAll`) is done
    only by a processor whose look with the kernel finds nothing to run.
    A pair whose looks always find the partner no longer goes that way,
    so what its threads wrote stays uncommitted until one of them rests
    for longer than a look, though other processors idle all the while.
    A thread that computes and writes without sleeping had that before;
    a pair had not. A halted processor woken for work that waits would
    close both, and is not built. (2) `Process.awaitLeft`, with the
    kernel held (a program replaced, every process freed), waits for a
    processor that looks in that space until its look is over: up to
    100 µs of the lock where it was a few instructions. (3) The time a
    processor looks is charged to nobody (its thread was charged before
    it slept, `busy` counts no look), so a processor's times in
    system_info are lower than what it burned by the looks in vain.
    (4) While a queued thread waits that the processor may not take
    (held to another one that is busy), every round of the look takes
    the queue's lock and walks to it. (5) `tools/check_brix.sh` fails
    on this tree and on the trunk alike at its eleventh step (it calls
    /system/programs/printf, which no tree has), and a copy with that
    line changed to the shell's echo passes two more steps and fails at
    the list of /devices, which has `sound` now: the check is behind
    the tree in two places that have nothing to do with threads, and
    its later steps were not run.
**Faults without the lock: the design** (2026-12-30; `FAULTS.md`, with
its models in `probes/faults/`; written before any kernel code: what
was built is the next paragraph's). "Faults do not
grow" above is the kernel's one lock held for the whole of a fault.
What the design found and proposes:

- **Where the time goes** (probes in a copy of the kernel, thrown away).
  Under QEMU a first touch holds the lock for 359,000 of the host's
  cycles, 302,600 of them clearing its 16 pages: `rep movsb`, which QEMU
  runs, and `-icount` counts, byte by byte. With one thread the lock is
  held for 93 percent of the second, so a second thread has nothing to
  gain. In the workload of `tools/check_brix_passes.sh` first touches of
  anonymous memory are 15 percent of the faults and two thirds of their
  instructions.
- **The clearing by words** (`rep stosq`; tried, not committed): a fault
  9,170 to 4,283 instructions with one processor, 10,326 to 5,412 with
  four; pages first touched a second 89,300 to 298,900 with one thread
  and 74,800 to 245,300 with four (medians of three runs in turns, a
  shared host). That gain is QEMU's and the counter's: a real processor
  clears a page in one fast operation either way. Four threads stay
  slower than one.
- **The shape chosen**, over a lock for each space, a sequence count
  with compare-exchange, and a lock for each table: each processor marks
  the space it makes a fault in without the lock; who changes a space
  under the lock names it in a word beside `memory.bar`'s and waits for
  the marks; entries and tables are written by compare-exchange from
  empty, cleared before they are linked; frames come from a stock for
  each processor, refilled in batches from one list with its own lock,
  and are cleared under no lock. Everything else (a page of a file or of
  a packed file, a copy-on-write break of a threaded process, a
  program's mistake, a page that a change which waits still holds)
  takes the lock as now.
- **Models** (`probes/faults/run.sh`: `mark`, `table`, `stock`,
  `holders`, `reap`): every interleaving of each, with the rules and
  with each rule taken away; all five find nothing with them and the
  fault without.
- **Read once more to break it** (the same day; `FAULTS.md`, section 9).
  What changed: the claim got a word of its own, because the bar also
  sends a processor that switches to a thread without the lock to the
  lock, and a claim at every fault of the old kind would have cost
  threaded programs what step 27 gave them; a function that reads an
  entry and then writes claims before the read (`Space.map` writes over
  what is there; shown in `mark.mlx`); a claim waits also when the word
  already names every space (shown); the changes' reaping keeps writing
  without a claim, which is right because a held entry is not an empty
  one (`reap.mlx`); the list of who writes a space, a region or a bound
  today is in the document, with `Regions.insertDisjoint`, the usual
  path of `memory_map`, which the first list missed; the frames'
  holders stay plain until F5, the only step that needs them atomic;
  memory is said to be out only when no frame is in a hand, since for a
  fault that answer ends the program; a mark, a stock's lock and a hand
  are never held where a processor stops or stands still.
- **Steps**: F0 the clearing, F1 frames without the lock, F2 the mark
  and the claim with no fault that uses them, F3 first touches, F5
  copy-on-write breaks of a process alone in its space; each with its
  tests, in `FAULTS.md`, section 7.
- **Not shown**: any figure of the kernel with F1 to F3 (nothing is
  built); the aim of four threads at 2.5 times one is an estimate from
  what stays under the lock in the bench (`memory_map` and
  `memory_unmap`, a tenth of a second's work, measured with one thread;
  with four the unmap's freeing moves into the reaping, under the lock
  too and counted elsewhere, so the aim has no margin); nothing on a
  real machine.

**Faults without the lock: as built** (2026-12-30; `FAULTS.md`, section
10, has the figures, the changes to the design and what is open). Steps
F0 to F3 are in the kernel: a page is cleared by words, frames come
from a stock for each processor, a hold that changes a space claims it,
and a program's first touch of anonymous memory is made without the
kernel's lock (`faults.mlx`), sixteen pages a fault. `system_info` has
five words for it and `sysinfo` a line.

- **Measured** (QEMU, four processors on a shared host of four; no real
  machine): pages first touched a second, one thread 82,700 to 348,900,
  four threads 65,500 to 471,200, four processes 41,400 to 557,700
  (medians of six samples in turns with the trunk). Four threads make
  more than one now, 1.35 times by the medians and 2 times at the
  host's quietest; the aim was 2.5 and is not reached. A fault with one
  processor is 3,503 instructions for 6,384.
- **Whose gain**: one thread's is mostly the clearing by words and the
  fault around, and the clearing's part is QEMU's. What is the
  kernel's own: the lock is held for faults a quarter as long with four
  threads and hardly at all with four processes (143 holds for 41,143),
  and the waits for the kernel fall from 8.8 s to 3.9 s and from 36 s
  to 0.15 s in a run.
- **What still takes the lock**: 6 to 10 percent of a threaded
  program's first touches, when another thread of it maps or unmaps at
  that moment or an unmap waits for other processors. Copy-on-write
  breaks were none of them, so step F5 is not built.
- **What costs more**: a call that changes a space, 163 to 250
  instructions (a tenth of a one-page map; 117 to 204 since the last
  reading, below); a first write to a one-page mapping, 420 against
  the kernel with the clearing alone.
- **Read for races** (the same day; `FAULTS.md`, 10.6): no race found
  in the kernel. Test 931 failed by chance since these faults run
  beside its audit (5 of 14 runs on a loaded host; the audit's
  comparison was at fault, not the count) and compares now where no
  processor has frames in its hand. Five rules could be taken out with
  every test passing (the second read of an entry after a claim in
  `prepare` and `prepareRead`, the wait of a claim that says every
  space, a claim that outlasts an entry inside its hold, the claims of
  `mmapAt` and `brk`); `tests/940_kernel_fault_schedules_runtime.mlx`
  notices each now.
- **Read as a whole** (the same day; `FAULTS.md`, 10.7). A fault
  without the lock no longer goes to the lock because some change of
  the space waits for other processors: the entry says what the count
  of changes said, and that look was nineteen in twenty of the faults
  that still took the lock (2,947 to 3,158 a run of the bench before,
  29 to 115 after, nearly all for a claim; the lock held for faults
  2.5 to 3.0 x 10^9 cycles before, 0.09 to 0.52 after). The claim
  reads the loaded set's four words written out: 46 instructions of
  every call that changes a space back (a map of one page 2,255 for
  the trunk's 2,106). Measured again on a host with a load of 9 to 17:
  four threads make 0.90 of one thread's pages (0.67 as handed over,
  0.44 for the trunk), four processes 1.1; **not the 1.35 written
  above, and not more than one thread**. On that host four threads of
  `wake`, which takes no lock at all, made 1.1 to 1.2 times one
  thread's calls where they made 3.5 times on a quiet one, so the
  host bounds these figures and the aim of 2.5 is neither reached nor
  refuted. `wake`, `clock` and `pair` are the trunk's (22 to 25
  samples each). Of the system's checks, costs, regions, session,
  crash and libc pass; `check_brix.sh`, `check_brix_unpack.sh` and
  `check_brix_handles.sh` stop where they stop with the trunk's
  kernel.

### 4.5 Phases D and E (steps 30 to 34)

**30. K2b: `clock_info`** (`clock.mlx`, `native/system.mlx`): call 100
hands out the clock's scale once. Its user is step 32. Test: computed
with `@cycles()` it agrees with `clock_read` within 1 µs over 10 s at
`-smp 4`. Small.

**31. K4b: the smart scheduler's kernel half** (RT 1.4-1.6). Priority
classes (real-time, interactive, normal, background, idle): step 12's
ready queue split by class, under the lock step 27 gave it; placement
of a ready thread (its last processor, then the same cache group,
package, domain; else it preempts a lower one through
`Vector.RESCHEDULE = 0xF5`); topology read from CPUID by vendor, SRAT
and SLIT (`system_topology`, 96); the rest of calls 94 and 95
(priority, energy, domain, counted) and of 97's record; `pool_watch`
(101) with the budget of 8 x processors counted threads for all pools.
**On step 27's locks**: placement is made where a word call makes a
thread ready, without the one lock. It reads the processors' idle and
running words without a lock, and sends its interrupt after the queue's
lock is let go. A priority lent by `owner` moves a queued thread under
the queue's lock. A counted thread's blocked count changes by an atomic
add where it blocks and where it is made ready, in the word path too.
*Tests*: `threadtest` part 3 on the NUMA machine; two programs with
pools share the budget; step 27's part 4 again with classes.
*Single-threaded*: a program that sets nothing runs in one class,
round robin as today; (P). **A raw thread's priority class arrives
here.** Large.

**32. S4: the smart parts of std.task** (RT 2.5). Priorities and the
background pool, energy modes, stealing by distance, per-scope kind
and affinity, the grant, **the user clock** (`std/src/thread/clock.mlx`,
outside the closure: `@cycles()` scaled by call 100's record;
`std.time`, a closure module, keeps its system call) and with it the
adaptive grain in cycles, `task.pipeline`, `MLX_TASK_CHECK=1` (the
wait-for graph that reports the deadlocks the rules do not prevent).
With the rules gate G3's follow-up added (G3-MODELS.md 6, RT 2.5): a
theft of half the deque is that many steals of one entry, never one
compare-exchange of `top` by n (G3.8); a start that finds the pool's
bound used retires another group's parked worker first (G3.9), and a worker that parks at the bound hands its place to a group whose blocker found nobody to retire (G3.13, the check of the follow-up).
Large.

**33. K5a: frames by memory domain** (RT 1.6, step 5 of its list).
`Process.fault` takes a frame from the faulting processor's domain
(step 31's topology), the frame allocator split by domain under the
one kernel lock; the heap's thread cache then keeps a thread's blocks
on its domain. *Test*, on QEMU's two-node machine: a thread pinned to
a domain touches 64 MiB, and every frame it got lies in that domain's
range (`thread_get`'s record counts them); a domain that runs out
falls back to the nearest. Placement is tested; its speed cannot be in
QEMU. *Single-threaded*: on a machine with one domain nothing; (P).
Medium.

**34. X1: Linux compatibility** (RT 4.3, THREADS 5). The kernel's Linux
layer maps clone with `CLONE_THREAD`, clone3, futex (the PI operations
onto `owner` and hand-over), tids, `tgkill`, per-thread signal state,
affinity and the robust list onto the native objects; `shared` word
keys. *Files*: `linux/system.mlx`, `linux/threads.mlx`,
`linux/signals.mlx`. *Tests*: `tests/298`, `315`, `180` and the
std.task host test built for Linux and run on brixOS, the kernel log
showing their Linux calls. Nothing native learns a Linux shape. Large.

### 4.6 Where the critics' findings went

| | Finding (one line) | Fix taken | Step |
|---|---|---|---|
| K1 | a by-value aggregate parameter is the caller's storage, captured by reference | copied into the context | L6a |
| K2 | `@atomicRmw` on a pointer makes an address from an integer | `xchg` only outside `unsafe` | L1 |
| K3 | the system call layer makes an address in the kernel | 3.6 #1 | L1 |
| K4 | a `@Block` changes an owner another argument borrows | the use of any captured name is a borrow in the argument list, a mutable use one of every ancestor (the critic's "class-qualified binding" missed `const p = &list`: G2's F3) | L4 |
| K5 | a `var` of shared class captured by reference and written | `const` only | L6a |
| K6 | the language document one round behind | 3.6 #2, #6; this document | — |
| K7 | L0 changes programs; no rule for field targets | the four sentences of step 14; the gate in step 21 | L0, L6a |
| K8 | a guard passed by value is live nowhere | `guard_begin` at the callee's entry | L8 |
| K9 | `undefined` pointers to sealed types; `ArrayList.resize` | 3.6 #12 | L3 |
| K10 | the trailing block breaks `if` and `match` expressions | the flag in both expression parsers | L5 |
| K11 | `__drop` runs on any thread; `SharedAllocator` forgeable | thread entries; sealed | L6a, L3 |
| K12 | containers do not cross; counts; a looping Safe Thread | V15; counts corrected; `Turns` in S1b | —, L1, S1b |
| H1 | a worker parked in a join counts as running | counts as blocked | S3 |
| H2 | a join waits for the thread that reused the pair | the joiner gives the pair back | S1b, X0 |
| H3 | job records and deques are not type-stable | type-stable chunks, fixed deque table | S3 |
| H4 | a scope's cancel does not reach its body in a sibling wait | the wait links into the scope's list | L6b/S2b, S3 |
| H5 | a break's new frame is writable at once | read-only until the item is complete | K2 |
| H6 | no owner for L6's std part; no turn before S3 | S2b; `Turns` in S1b | L6b, S1b |
| H7 | `liveBytes`, the K2c test, id wrap, `wakesAlone`, the registry | each one sentence: step 6, step 12, 3.6 #14, 3.6 #19, step 8 | S1a, K2c, K2, S1b |
| H8 | costs not stated; the profiler; K2 too large | section 6; the profiler in step 8; K2a | S1b, K2a |

### 4.7 Where this round's findings on the plan went

B: the builder's critic; O: the owner's (B12 and O12 asked for no
change).

| | Finding | Where it is taken |
|---|---|---|
| B1 | (S) could not see a slower brixOS program, and half of it could not run here | 4.0 (S), steps 1, 2, 6; 3.6 #18 |
| B2 | (P) had no build before, was blind at one processor, mixed faults, ticks and calls | 4.0 (P), step 1 |
| B3 | (I) defined one way and used another | 4.0 (Ic), (Is); step 2 |
| B4 | C0 without aarch64; files missing | step 3; 4.0's base set |
| B5 | S1 too large, a third of it untested; the wrapping served a rule that checks nothing yet | steps 6 and 8; the wrapping in steps 22, 23 |
| B6 | no warning channel; reachability unknown where sema reports | step 14 part 1; step 21 |
| B7 | K1 is large; files missing; `current` between edits 2 and 4 | step 4 |
| B8 | X0 needs std's closure made safe; C stacks without a guard on brixOS | step 10 |
| B9 | K2c and K4 both rewrite how the next thread is found | steps 12, 31; 3.6 #24 |
| B10 | `std.mem` is taken; "three homes"; the user clock in no step; L2's std file; `layout.mlx`'s path | 3.3, 3.6 #16, #21; steps 9, 32 |
| B11 | N1, the old step 18 and L2 sized against section 6 | 4.1: N1, L6a and L6b, L2 |
| O1 | "programs do not change" overstated | section 1; decision 5.1 |
| O2 | what the owner's `parallel_for` line takes; Nebula's `unsafe` | section 1; 3.4; step 21; 3.6 #17 |
| O3 | restrictions missing from page one | section 1's table |
| O4 | raw threads' control only in phase D | steps 10, 11 |
| O5 | Observatory absent from page one, late, in pieces | section 1; steps 8, 11, 29 |
| O6 | "first version" tied to no step; "later" without rows; NUMA overstated | section 1; 4.1; steps 28, 33 |
| O7 | no approval in stages; choices without options | section 5: the gates, 5.11 to 5.13, 5.5; 3.6 #19 |
| O8 | the sentence on soundness | the status (header, section 1) |
| O9 | no pass criterion for speed | step 26; decision 5.14 |
| O10 | `return Failure.X` in `!T` and `match` on an open union do not compile | step 20; 3.6 #20 |
| O11 | the bounds not judgeable; the reserve dropped | decision 5.2; step 4; 3.6 #22 |

### 4.8 What gate G2's preparation found

`G2-REVIEW.md` has each finding with its probes (`probes/g2/`), the K1
to K12 table and the brief for decisions 5.4 to 5.7 and 5.11. F1 to F11
are the preparation's; G1 to G7 and the corrections to F1 to F6 are its
check's (a second pass, probes `89` to `120`). **Built** in steps 14, 16
and 17, with fixtures: F1, F3 (its block form in step 20), F4, F8
(the class is transferable), F9, G1, G2, G4 (both ways), G5 and G6; in
step 21: F2, F5, F6 and G3. **To build**: G7 in step 32. **Stated and
left**: F7, F10, F11. The table has each finding as it was found.

| | Finding (one line) | Proposed fix | Step |
|---|---|---|---|
| F1 | a borrow of a by-value owner or guard may be a result (its anchor is "a parameter") | a borrow made from a by-value parameter's own storage is a local's for the result rule; one loaded through an address the parameter holds stays the caller's (the first wording, "anchors of address type", refused r2's own `ctx.f` example) | L4 (17) |
| F2 | a borrow captured by value (row 5) keeps its anchors still only while its binding is in scope | such a capture is a borrow of its anchors until the extent ends, as r5 is, for every extent that is a literal (S, and P of step 32), held wherever S can run after the literal: a loop around it and S's defers too (the follow-up's check, probe 121) | L6a (21); L12a (28) inherits it, and found the hold lost when the view's own block ended and its number was used again (G2-REVIEW.md, H3; repaired for step 21's rows too) |
| F3 | K4 misses a captured borrow binding of pointer type (`p = &list`) | K4 for every captured name, and for every ancestor (the step 17 head start's spec text already says "a captured name") | L4 (17) |
| F4 | K9 misses aggregates, arrays and containers of pointers to sealed or class-qualified types (inside hole (c), but against the plan's bound on it) | E7010 for `undefined` of any type that holds one by value (**built** by step 16 in `threads-l3`, `undefinedFault`: the follow-up found the code ahead of the plan); the container rule for such elements; the code stopped at 12 levels of nesting and accepted deeper types (the follow-up's check, `today/l3/undefined_depth.mlx`): it goes to 64, as every other question about a type's value does (`MAX_VALUE_DEPTH`), and refuses what lies deeper | L3 (16) |
| F5 | `parallel_reduce`'s `combine` is no thread entry, and no document says it runs on the caller only | a function value given to a T1 primitive is a thread entry; one that is no function's name makes every address-taken function of its type one (the follow-up's check, probe 126) | L6a (21) |
| F6 | the two primitives' rows lack six sentences | written into 3.4 here; IF 4 and 5.1 rows before step 21 | L6a (21) |
| F7 | K3 covers `extern("syscall")`, not a C extern with an integer address | for the owner: W7006's rule for every extern call | L1 (15) |
| F8 | the class of a struct with a `@shared` place and an owner is given twice (LANG 3.2) | proposed "shared wins"; step 16 as built decides **transferable** (the weakest member, `shared` before `immutable`), which is sound too: the follow-up proposes LANG follow the code | L3 (16) |
| F9 | a local `const` `@shared` place (K5's advice) is not said to be a place | one sentence in LANG 3.4 and a fixture | L3 (16) |
| F10 | decision 5.4 (b) has no meaning for `parallel_*` (no join) | for the owner, at 5.4 | — |
| F11 | "no access to another thread's frame or arena" is too strong | corrected in section 1 and LANG 2.4 | — |
| G1 | a view held by a statement head (a `for` operand, a payload capture) is no borrow binding; the body changes or moves the owner | the statement declares a borrow binding for the body or branch that binds the captures (not an `else` that binds none, probe 125); its captures are borrow bindings; a pointer capture of a place that is no borrow is `&` of its element (probe 124) | L4 (17) |
| G2 | a view and a mutable use or a move of its owner in one expression outside an argument list (`list.items()[grow(&list)]`) | the rule is said of the operands of one expression (call, literal, index, operator, and the target and value of an assignment, probe 123): an operand whose value is a borrow of `o` against another that contains a mutable use or a move of `o`; an operand whose value is no borrow holds nothing (`list.append(list.items().len)` stays, probe 122) | L4 (17) |
| G3 | K1 names structs and arrays; a by-value tuple is the caller's storage too (exits 2 today) | every by-value parameter of row 7 is copied into the context, whatever its type; rows 2 to 6 keep the others (probe 127) | L6a (21) |
| G4 | a generic function's body is not checked for moves (today, and step 14 as built: a double drop builds) and step 17's walk has no types for it | the move states and R4 per instance, or such generic functions refused in the regime until then. The follow-up: a defect of the compiler as merged, for every program (double drop, use after drop, copies of an owner: `probes/g2/today/generic_*`); sema skips the body in `sema/functions.mlx` (`isGeneric`, in `root` and `analyzeAggregateMethods`), for any `comptime` parameter, a value too (the follow-up's check, `today/comptime_value_double_move.mlx` exits 2); recommended way (b) first, a per-instance check in the lowering | L0 (14), L4 (17); before 21 |
| G5 | "non-copyable" in R4 and the table, while step 14 keeps arrays, optionals and error unions of owners copyable to the type store | non-copyable for R4: holds a non-copyable type by value | L4 (17) |
| G6 | derived borrows name aggregates, tuples, optionals, not unions or error unions | "any value built from a borrow", and a part taken from one (a field read by value, a payload, `.?`, `orelse`, `catch`, `try`: the follow-up's check, probe 128) | L4 (17) |
| G7 | T1's `pipeline` row does not say its build literal is called once | "called exactly once", as `scope`'s row | S4 (32) |

**The follow-up** (G2-REVIEW.md, "The follow-up"): each finding's
sentence is written where its rule lives (LANG, IF 4 and 5.1), the unbuilt
ones marked as proposed, with a refused and an accepted fixture in
`probes/g2/fixtures/` and its check against the 120 probes; K4's words
are the same in LANG, 2.2, 4.6 and step 17; G4 is described as a defect
of the compiler as merged with its two ways out; the checklist of what
steps 16, 17 and 21 must build because of G2 closes G2-REVIEW.md.

---

## 5. The decisions that are the owner's

**How approval is staged.** *Now*: phase A (steps 1 to 13) with 5.1,
5.2 and 5.3. *G1* (before the migrations of steps 14 and 15, counts in
hand): 5.9, and 5.12 (step 19 builds on it). *G2* (before step 21,
after the review of the analyses): 5.4 to 5.7 and 5.11, taken as
recommended (G2-REVIEW.md). *G3* (before
step 26, after the pool's models): 5.8 and 5.14. *G4* (before step
27, after the models of the kernel's split lock): no decision; the
owner sees the models and step 26's figures of the lock at `-smp 16`
and `64`. 5.10 and 5.13 block no step before phase D.

| # | Decision | Options and what each costs | Recommendation | Needed by |
|---|---|---|---|---|
| 5.1 | **How much a program without threads may change** (the designs worked under the rule "must not change or get slower"; that rule was set for the designers, the owner has not stated it: this decision asks) | (a) The tolerance of section 1: behaviour kept; user instructions within 0.2% on the large workloads; at most two more on a large heap block, a lock or once pass, a waiting system call; kernel lock cycles a call and a fault within the bound step 1 measures (aim: 1%); two clock reads a kernel entry for the counters and the counting of the passes (measured in step 1 under `-icount`: at one processor 164 instructions more a system call, +7.4% of a `clock_read` call, 207 a fault, 386 a tick; at four, where every entry also runs two counted passes, 385 a call, +5.1%; the boot 1.66% longer at one processor, 1.42% of it the boot blob's reordered operations; not measured on a real processor). (b) Zero: std keeps today's allocator and lock code for programs without threads and gets a second copy for programs with them, chosen at build time (two variants of the closure's allocator to maintain, and a gate the closure cannot express with a new builtin); the kernel's counters only in a measuring build (Observatory then cannot show lock time); `memory_region` and the two changed statuses stay different, because one kernel serves both kinds of program. (c) Accept (a) but with the counters in a measuring build of the kernel only: no clock reads on a normal system, and Observatory cannot show how long the lock is held there | **(a)**. The two instructions are a load and a branch beside a system call or a lock operation; (b) doubles the code that must be right | step 1 (now) |
| 5.2 | **The bounds** | Thread table: 256 and 15 a further processor. One process: at most max(256, 2 x processors + 64) and never more than half the table. As many slots as the process table has entries are kept for first threads, so a full table never stops a program from starting. (These two replace the runtime design's "128 slots kept for user 0": that left every other user 128 slots in all at one processor and still let user 0's own programs fill the table.) At 1 / 4 / 16 / 64 processors: threads 256 / 301 / 481 / 1,201; one process 128 / 150 / 240 / 256; today's process table, one thread each, 16 / 22 / 46 / 142. When the table is full: `thread_create` answers `too_many` to everyone until a thread ends; a pool stops growing and runs what it has, serially at the worst; `pthread_create` answers EAGAIN; `process_spawn` works. All pools together 8 x processors counted threads, one pool at most 2 x processors (step 31); 4,095 handles a process (K6, built: 4.1; 255 before it, in the record), 64 items a wait; a worker retires after 1 s parked. What the desktop and the WebKit port need is not measured yet: today every process is one thread; WebKit's threads are counted when step 10 runs it | accept; all are single constants, and step 11's thread list shows the real numbers | step 4 (now) |
| 5.3 | **C and C++ threads early (X0 in phase A)** | X0 is mlxlibc on the native calls, not Linux compatibility; it needs steps 6 and 7 and unblocks the WebKit port's threads. Alternative: after phase C, to keep phase A small | **early**: it is the third native model | step 10 (now) |
| 5.4 | **What a trap inside a task does** (a failed bounds, arithmetic or tag check) | (a) It ends the process, as everywhere in Mlx, with a report that names the task, its spawn site and the worker. Costs nothing; one overflowing tile ends Nebula. (b) Contained (step S5, RT 8.3): only the trapped task ends, its parent gets `Trapped` at the join, under narrow conditions (a pool worker, no lock held, nothing of another task below on the stack). No compiler change; but no `deinit` of that task runs (its heap blocks and moved captures leak, reported as lost ownership), and "a trap ends the program" stops being true for task code | **(a) for the first version.** Decide (b) after Nebula runs on the pool, with its reports in hand | G2; again after step 26 |
| 5.5 | **What the first version may call "safe": the six holes** (2.5) | Ship with all six open and stated (the recommendation), or close some first; each delays phase C by its cost. **(a) free under a live address, one heap**: in programs that run tasks, a block freed by a task goes back to other threads only after that task ended (the debug run's rule, always on). It stops a dangling slice from reaching another task's block; cost: the thread cache on the plain allocator's path in those programs (5.8), more memory held. **(b) forged integers in unsealed std types**: seal the types tasks reach, from step 15's report; size unknown until the report exists. **(c) `undefined` pointers**: zero them in programs that run tasks (a store a declaration; a read before assignment then faults at 0); small, unreviewed. **(d) unchecked `[*]T`**: index only inside `unsafe`; about 3,900 lines in 250 files of std to wrap. **(e) `return &local`**: a warning from `ir/escape.mlx`'s facts; small; existing programs are not known to be free of it. (Built beside step 28, as the error MLX-E6011 and by a walk of its own.) **(f) use after a turn**: no option; it is the same thread's own memory and cannot reach another thread | **open in the first version, with (e) as a warning beside step 28 and (a) decided at G3 together with 5.8**; `mlx-codemap threads` shows where (b) and (d) are reachable | G2 |
| 5.6 | **What a task may read** | (a) Ship step 21 with V12 (a task reads nothing LOCAL of its parent) and the two primitives `parallel_chunks` and `parallel_map`, which cover buffers cut in pieces and filters that read neighbours without a new rule; lift V12 for owners' contents in step 28, after the pool runs. (b) Without the two primitives: the owner's line works for tiles by value only, a flat buffer goes one element a call. (c) Hold step 21 until V12 is lifted: one more rule in the least reviewed part of the compiler before anything runs | **(a)**, the primitives being part of G2's review; if the review breaks one it is left out and listed on page one | G2 |
| 5.7 | **A Safe Thread that does not stop** when its scope ends | (a) After `Options.stopMs` (5 s by default) a report names the thread and the process ends with status 70: bounded, never a hang. (b) Wait for ever: a hang nobody reports. (c) Let the scope return and leave the thread: breaks "nothing outlives its scope" | **(a)** | G2 (step 22) |
| 5.8 | **Single-threaded speed against task bodies that allocate** | (a) The plain heap allocator keeps one lock and not one instruction more; code written for threads takes `std.shared.heap` (a cache a thread, no lock). Task bodies on the plain allocator slow each other down. (b) The cache on the plain path: a load and a branch on every allocation of every program. (c) The cache on the plain path only in programs that run tasks (the regime gate); it is also what 5.5 (a) needs | **(a)**: it keeps the working rule of 5.1; measure Nebula's bodies in step 26 and decide (c) then | G3 |
| 5.9 | **L0 and L1 touch existing sources** | L0 turns an explicit `deinit` into a move (about a dozen programs lose a second, redundant drop) and puts W6002 across the tree (`std.ArrayList` is non-copyable, with 322 uses). L1 asks for `unsafe` around about 1,200 raw system call lines and a few hundred other sites (same bytes). **Neither size is known**: steps 14 and 15 deliver the counts first, and the owner approves the migration with them. An existing program that adopts its first task must be free of W6002, W7005 and W7006 in everything it reaches, `std.ui` included: that is its adoption cost. Alternative: keep all three as warnings for ever outside programs that run tasks | **the counts first, then decide**; expected: do the migration, std first | G1 |
| 5.10 | **NUMA-local memory** | (a) Step 33, K5a: frames by domain under the one lock, right after the topology exists. (b) Fold it into step 31. (c) Leave it with K5c (per-processor queues, after K4b), unscheduled: the owner's property then has no date | **(a)**: a medium step of its own with a test of placement; its speed needs a real NUMA machine | step 31 |
| 5.11 | **Tasks are not coroutines** | (a) As designed: a task runs to its end on its worker's stack. Price: no wait for a sibling in a task (page one's table), a worker held in every kernel wait of its task (a spare thread is started), deep joins on the joiner's stack. (b) A stack a task, switched in user space: tasks could wait on channels; but the arena and `threadlocal` are per thread (r14, r15), so a task that moves between workers breaks both, and the one-store reset; a stack a task in memory. (c) A compiler transformation to state machines: a second kind of function through the whole language | **(a)** | G2 |
| 5.12 | **Lock levels in the type** | (a) `Mutex(T, level)`: every mutex names a number or `LEAF`, nested locks rise, checked at compile time across functions (E7017). Price: a number on every declaration, and libraries must publish theirs. (b) No levels: lock-order cycles are found at run time, on request (`MLX_TASK_CHECK`). (c) Named ranks with a declared order: more language | **(a)**, with `LEAF` for the common lock under which nothing else is taken | G1 (step 19) |
| 5.13 | **Where aarch64 goes (L11)** | (a) Later, unscheduled: no aarch64 program in the tree is known to need a thread (the Android packages are the aarch64 programs); tasks are correct and serial there, a Safe Thread does not compile. (b) After step 26: a large backend step before the smart scheduler | **(a)** until an aarch64 program needs a thread | none |
| 5.14 | **The speedup that step 26 must show** | (a) 3 x with 4 workers and at most 5% loss with one, on the Linux host, Nebula's 4096 x 4096 blur. (b) Another number, set at G3 from step 24's serial measurement. (c) None: the step passes on correctness alone | **(a)**, open to (b) | G3 |

---

## 6. Open points and risks

### 6.1 Open points, with what each costs if left

| Open | Cost if left |
|---|---|
| **The twenty fixes of 4.6 are unreviewed**, and so are the two primitives of 3.6 #17 and the rule of step 28. Each fix was proposed by a critic and none attacked since. G2's preparation (4.8) attacked K1 to K12, the primitives and the rule of step 28 on paper: K4 and K9 fell short (F3, F4) and are mended, K1 and K3 fall short in part (G3, step 21; F7, a stated gap), K7 holds and reaches the bodies of generic functions (G4), the rest hold; H1 to H8 are G3's and G4's | a fix that does not hold is found while its step is built, not before. Lowest risk: the one-sentence rules (H2, H5, K2, K5, K10). Highest: H1 and H3 in the pool, and K3's rule. H1 and H3 have host models since gate G3's preparation (G3-MODELS.md), which pass with rules the design had not written down (G3.1 to G3.7), now in RT 2.3 and 2.5; the follow-up's models (G3-MODELS.md 6) found two faults of S4's design (G3.8, G3.9, fixed in RT 2.5; its check found G3.9's fix incomplete, G3.13, completed there) and a hang that help adds (G3.10, stated; narrowing step 3 is the owner's); the models are sequentially consistent, so the machines' memory orders stay untested until the pool runs on them |
| **QEMU was not run** for the designs' last rounds; the flush order, the park protocol and the join rule are host models | step 7 is the first real test of the kernel's hardest mechanism |
| **Upcall and event handlers** run on whichever thread the kernel interrupts and are not thread entries for the compiler (LANG O3) | a handler that touches a global races with tasks unseen by R5; until typed registration exists a thread entry cannot register one (E7008) |
| **Foreign calls inside old `unsafe` blocks** pass unmarked (LANG O7) | a C function that is not thread-safe, called from a task through one of std's 2,200 existing blocks, is found by review (`mlx-codemap threads` lists them), not by the compiler |
| **The raw-wrapper baseline** (unsealed std types whose integer fields become addresses) has unknown length until L1's report exists | hole (b) stays open type by type; the types std.task, std.sync and the allocation path use must be off it before step 21 |
| **A cancelled task's cleanup is unbounded** | a rollback over a dead socket keeps its scope for ever; reported under `MLX_TASK_CHECK` only |
| **A pool at its bound whose workers all wait in the kernel** runs nothing new until one returns | queued tasks wait (they are not lost); a larger bound costs threads |
| **Kernel waits on devices are polled** (the terminal and its session pair's control side, the keyboard, the mouse, `poll`, a framebuffer); waits on other objects, `child` waits included, are polled until step 27 (K5b's wake lists); from K2c only once a change | 200 Safe Threads in reads are 200 polls for each pipe write or key press until step 27, and for each key press after it |
| **A processor loses its TLB at every switch of space** while the tags are off (a flush itself drops the pages of its range, up to 32, and a wide one is one interrupt: step 27's (3) and (4), built) | a threaded C program has a flush at every first write to a file-mapped page (shared objects after `dlopen`): such a break drops one page on each processor that runs the process, still an interrupt and its round trip; a processor without PCID still loses its TLB at every switch of space, and so does every processor until the tags are on (below) |
| **One ready queue for all processors** under one spin lock, from step 27 until K5c, which has no date | at 64 processors every switch and every wake takes that lock; K4b splits it by class, not by processor |
| **PCID's tags cannot run under QEMU's TCG**, which has no PCID (8.2.2) | they stay off, unless `/system/settings/translation-tags` says otherwise, until step 27's tests have passed on a processor that keeps tagged translations (KVM or bare metal), which is not at hand; until then their correctness rests on G4's model (4), on tests 935, 932 and 931 (the kernel's functions against models of such processors) and on the kernel's checks of their bookkeeping |
| **One `wait` takes 64 items.** Thread handles share a process's 4,095 slots (K6, built: 4.1), but `wait.HandleWait.MAX` and the items' room in the thread record are what they were | programs that want more than 64 threads, or handles of any kind, among the items of one `wait` make several waits; std's threads take none. mlxlibc's poll and select of more than 64 wait on one lot of 64 at a time, 10 ms each, so a descriptor of another lot is seen up to 10 ms late and the program wakes a hundred times a second while it waits |
| **The tables behind the handles** did not grow with K6: 32 streams, 32 channels and 32 timers in the whole system, 4,096 memory objects | one process could not hold 4,096 memory objects before K6 (63, then 254, a process); two can between them now, and `memory_object` answers `no_memory` to everyone until one lets go |
| **aarch64** | std.task is correct and serial there until L11, which has no date (decision 5.13) |
| **The main thread's arena** is `_start`'s 1 GiB + 8 until L13, which has no date | a program whose main thread needs more values runs that work on a thread with a larger `Options.arenaSize` (step 8), or gives them back with `std.turns` |
| **An export of a linked program entered from C on a std thread** runs on the main arena (IF 9.5) | outside the guarantee, behind the `unsafe` of the foreign call; the route back (a stack-range lookup in the export prologue) is not planned |
| **The W6002, W7006 and raw-wrapper counts** are unknown until steps 14 and 15 deliver them | the size of two migrations, and of step 24 (everything Nebula reaches, `std.ui` included), is not known today; G1 exists for this |
| **No number of (P) or (S) exists yet.** That user cycles under `-icount` are the same in every run is expected, not measured; the 1% and 0.2% bounds have never been run | step 1 finds out on HEAD, before anything changes; if the counts spread, the bounds widen to the spread and decision 5.1 is put again |
| **The large workloads are not counted on a Linux host** here (no hardware counter) | a slowdown of a Linux-only path of std that `single_speed` does not exercise is seen on brixOS only if brixOS shares the path; a host with a counter closes it |
| **Step 26's threshold** (3 x at 4 workers) was measured on a build machine with 4 processors that other jobs share (3.99 x in the real-time class, 3.37 x beside the others' work: "the ports and the threshold", step 26) | the figure is this machine's; a quiet one, or one with more processors, has not been asked |
| **How many threads the desktop and the WebKit port need** is not measured | decision 5.2's bounds may be small or generous; step 11's list shows it, and they are constants |
| **The three designs still use the old names** (`std.mem.shared`, S1, L6, K4, K5, the old step order) | a reader of them must apply 3.6 #16 to #24 and #26 until they are revised (#25 is written into them) |

### 6.2 Risks

1. **Silent memory corruption from a flush error** (step 7). One rule,
   one order of steps, no timeout, modelled; every `prepare` site
   audited; a processor that never answers keeps memory held and is
   reported instead of trusted.
2. **Soundness in the seams of the language rules**: generic
   instances, function pointers, the tables, the list of ways to make
   an address (an enumeration, not a proof: four rounds of probes found
   seven). Mitigation: one refused fixture a rule and a seam; an
   adversarial review of `sema/borrows.mlx`, `sema/blocks.mlx` and
   `ir/thread_check.mlx` before step 21 (G2); restriction over analysis.
3. **The pool's lock-free parts** (a lost wake, a job run twice, a task
   left with nobody): each decided by one compare-exchange or one word;
   models before code; `task_one_processor` and the QEMU set at 64.
4. **The kernel lock under park and unpark storms**: workers spin
   before they park and wake at most one searcher; measured per thread
   and as cycles held; K2c before pools are measured wide; step 27
   takes parks and wakes off the lock (K5b).
5. **Migration volume**: W6002 across the tree, R5 against 657 module
   variables of std and 260 of Nebula, about 1,200 system call lines.
   Staged as warnings; none blocks phase A.
6. **The bootstrap constraint**: the compiler's closure of std takes
   no new syntax or builtin for two compiler generations; hooks, own
   lock code and the tables carry it; `tools/check_bootstrap.sh` is
   the gate of steps 6 and 8.
7. **Ergonomics**: V12 is the restriction every user meets first;
   step 28 lifts it for what an owner holds. A plain slice of the parent
   still does not cross: data that many tasks read goes into an
   `owned.List`.
8. **The serial std.task of step 21 hides concurrency bugs** until S3
   runs the same fixtures in parallel; Safe Threads are concurrent from
   step 22.
9. **K1 rewrites the scheduler the autodetect just rewrote**
   (`scan`, `switchTo`, `noteQuiet`, the quiet tick): it is a refactor
   of fresh code, done field group by field group with the QEMU checks
   after each.
10. **QEMU at `-smp 64`** is slow and timing-sensitive: tests check
    results and counts; benchmarks only at 1, 4 and 16.
11. **Races in the split kernel lock** (step 27): a lost wake, an
    outcome decided twice, a translation kept under a stale tag, a
    processor that spins for a bucket while its holder waits for that
    processor's flush answer, a space or a thread's slot freed under a
    processor on its way to the switch, or never freed. Mitigation: G4's models before code; one
    lock order; no spin and no flush answer between a word call's walk
    of the tables and its last access of the word; the old way, under
    the big lock, for a page that is not plainly mapped (or not
    writable, for a write), for priority inheritance, alerts and shared
    words; PCID's tags off until a run on a real processor;
    `threadtest` part 4 and the QEMU set at 64.

---

## Checked for this document

- **Read**: this plan's earlier version and both critics' findings
  whole; SMART-INTERFACE.md sections 0 to 12; of SMART-RUNTIME.md 1.1,
  1.6, 4.4, 5, 6, 7 and 8; of SMART-LANG.md its open list (O1 to O7,
  V1 to V14), 0, 2.6 and 8. **Not read again for this round**: the
  rest of those two, and THREADS.md beyond its headings; their facts
  are used as the earlier version, whose author read all four whole,
  cites them.
- **Checked in the tree** (`mlx-codemap find`, `callers`, `outline`,
  and reading): `handleFor` in `std/bootstrap/os/host.brixos.mlx`, its
  26 call sites, its `u32` words and `transfer`'s retry;
  `counters.mlx`'s four words; `WORDS = 17` in the kernel and in the
  binding; `brix_trap`'s `running > 1` before `noteQuiet`; `kickIdle`
  and `smp.idleProcessor`; `Scheduler.LEAST`, `PER_PROCESSOR`,
  `eachProcessor()` in `main.mlx` and `layout.Memory.othersFor`;
  `shell.start`; `process_list`'s 64-byte record (no free word);
  `pages.brixos.mlx`'s empty `sleepOn`; mlxlibc's imports of the
  closure's os modules, its `mprotect` guard and its answers for calls
  10, 157 and 204 on brixOS; `mlx-profile` (ptrace, one thread);
  `Severity.warning` only in `diagnostic.mlx`; the compiler files that
  carry a thread builtin today; `std.mem` as `std/bootstrap/mem.mlx`
  (4,424 uses) and `std.time` as `std/bootstrap/time.mlx`; the two
  aarch64-android packages of `build.mlx`; the 34 `tools/check_brix*.sh`;
  no hardware counter and 4 processors on this machine; every path
  named in a step's Files, where it exists today.
- **Probes** (`probes/plan5/`, with `mlx-out/bin/compiler/mlx4`):
  `alias/` (a module that re-exports another's functions runs, and its
  callers' text is 467 bytes against 435: 3.6 #16). Run again:
  `owner4/open3`, `open6` (E4001), `open4` (no `match` on an open
  union), `catch4`, `catch6` (exit 13), `let1`. Read: `builder/wa`,
  `wc` (one blank line: 11 bytes differ, all outside the two loaded
  segments).
- **Not done**: QEMU and `tools/check_brix*.sh` were not run (another
  job had the machine), so no number of (P) or (S) exists and step 1
  is their first run. The three designs were not edited (3.6 lists
  what changes in them). No file of the repository was changed.
