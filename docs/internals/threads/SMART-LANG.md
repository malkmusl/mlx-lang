# MLX Smart Threads: the language and the compiler

The language part of brixOS's own threading model: the memory classes in
the type system, ownership transfer and borrows, the block kinds for
sequential code, tasks and safe threads, structured scopes, raw threads,
the per-thread value arena as the compiler sees it, and the plan.

**Revision round 3.** The round-2 critic found eight problems (C2.1 to
C2.8): explicit `deinit` calls and methods that were not private; six
ways to make an address or change a class without `unsafe`; an owner
result that hid a borrow; forms L0 did not cover; R6 without a
mechanism; six claims about the code that did not hold; disagreements
with SMART-INTERFACE.md; restrictions and costs left out. This revision
answers them as round 2 answered its critic: **by restricting what safe
code may express** (each restriction says what the owner loses and how
it comes back, V1 to V14), with **one run-time check** (a tagged
union's tag, in programs that run tasks or Safe Threads only) and **no
new analysis**. The critic's section is removed; §10.1 takes each of
its counter-programs in turn.

Three documents: this one; SMART-RUNTIME.md (kernel threads, std, the
scheduler, Observatory), which this revision does not edit; and
**SMART-INTERFACE.md**, the one statement of what the two sides share:
the std API, block kinds and markers, every diagnostic, the builtins,
the native calls, the memory protocol, the blocking kinds and the plan's
one order. It is cited here as "IF n" and not restated. What
SMART-RUNTIME.md must change is in IF 12.

Written against the tree at HEAD 732c16140 (read only; the compiler and
std are unchanged since 1c04d8a07, so `file:line` references hold).
"codemap" means `mlx-out/bin/mlx-codemap`. Claims about the language and
the compiler were checked by compiling probes with
`mlx-out/bin/compiler/mlx4`:

| Folder | From | What its probes pin |
|---|---|---|
| `probes/round0/` | round 0 | `threadlocal` is E9001; a block literal, a trailing block and `\|x\|` are free syntax; `@spawnThread` compiles outside `unsafe`; a pointer into a moved value stays usable; the allocation is `lock xadd [r14]` |
| `probes/` | round 1 | E6002 covers a declaration's initializer and `return` only; `deinit` runs for bindings and by-value parameters only; `@move` takes a binding; fields are not private; atomics ignore constness; the error capture does not parse (§1.2) |
| `probes/c1/` | the round-1 critic | a move in a loop compiles; `@move` of a field is E4001; safe code forges the heap's free list |
| `probes/lang2/` | round 2 | IF 0's table, and §1.3 here |
| `probes/critic2/` | the round-2 critic | the counter-programs of C2.1 to C2.5 (§1.4, §10.1) |
| `probes/lang3/` | round 3 | §1.4: what the fixes rest on, and routes the critic did not list (`@alignCast`, a tagged union's member store, a union member's address, a returned local's address, `Owner.deinit(&o)`) |

THREADS.md (same folder) is the analyst's earlier kernel, arena and
std.thread design. Its facts are used; its Linux-shaped model is not the
base programs are written against.

---

## Round 3: what changed

### Resolved in round 3

1. **C2.1:** an explicit `x.deinit()` is a **move** of a whole local
   binding; besides that it is allowed only on a field of `self` in the
   type's own `deinit` and inside `unsafe`; every other spelling is
   E6002 (§4.2, L0). `@sealed` covers non-`pub` methods (E7013), and a
   sealed type has a *home* of modules (§3.1).
2. **C2.2:** `@alignCast` (found in this round), `@bitCast` of
   address-bearing types and the members of an untagged union that
   holds an address need `unsafe` (E7004, L1); a tagged union's member
   is read by value under a **tag check**, emitted only in the
   safe-thread regime; no class-qualified, sealed or non-copyable union
   member (E7011). §2.1 lists every way safe code gets an address; O2
   names six holes instead of three (§4.7, §2.6).
3. **C2.3:** a call's result is a borrow too when its type holds an
   address of the class of a borrow argument; an owner that is a borrow
   is not returned; an unqualified address of a class-qualified value
   is a borrow wherever it is read (§4.3).
4. **C2.4:** L0 gets a **drop rule**: fresh values with a `deinit` are
   bound; assignment needs an empty target; no `try` after a moved
   argument; no move of a binding a `defer` uses; by-value `for` and
   receivers are copies; `&&`/`||` branch; loops merge their back-edge
   states. It adds no code (§4.2). A guard cannot be discarded (§2.6).
5. **C2.5:** an `@owned` address read through a `const` step is `const`
   (§3.3).
6. **C2.6:** frames above 32 KiB exist (§7.2, §11); T3 types are opened
   inside `unsafe` and keep `undefined`, so L1 is wrapping only and
   byte-identical (§4.7, §7.6); only string literals and module
   `const`s coerce to `@immutable` (§3.6); sema tracks `unsafe` itself
   (§3.7); borrow marks and T1's restriction are per generic instance
   (§4.3, §5.3); a bare block is a call argument (§5.1).
7. **C2.7:** IF 12's nine points are in §3.7, §5.6, §7.2, §7.3, §8 and
   §11; module-level `Channel` and `Shared` live in a `Lazy` (IF 5.3);
   §5.11's example has both ends.
8. **C2.8:** V12 and V13 are in the table; R5 accepts never-written
   globals of LOCAL class that point at constant data (§4.8); outside
   the closure modules `unsafe` exempts no global from R5 and hides no
   wait of an undeclared function (§4.8, §5.10; what stays unmarked is
   O7); C0's and L2's fixtures run on Linux first (§8).

From this round's own probes and the runtime critic's F9:
`std.ArrayList` and `std.HashMap` are non-copyable types with an
automatic drop (322 uses), so L0's migration is larger than "18
`@noncopy(`" suggested; in exchange **W6002 and W7005 are errors only in
programs in the safe-thread regime**, and L6 does not wait for the whole
tree (§4.2). R5 is an error for `@Thread` entries from the step that
starts real threads (§8, L6).

Rounds 0 to 2 are resolved in the design as it stands; §10.2 and §10.3
keep their counter-programs (R1.1 to R1.14, CP1 to CP20).

### Still open, or scoped out (with the reason)

- **O1. Traps in tasks.** A checked-arithmetic, bounds or tag trap ends
  the process, as everywhere in Mlx. Containing it (SMART-RUNTIME 8.3)
  changes what a trap means. The owner's decision.
- **O2. Memory-safety holes of single-threaded Mlx that reach across
  threads.** The rules add no new way to race, but six existing holes
  let one thread's bug corrupt another's memory (§2.6). Each is a bug in
  a single-threaded program too:
  - **(a) use after free through a LOCAL address:** Mlx frees by hand
    (`allocator.free`), and an *unsealed* container (`std.ArrayList`
    and every container that exists today) frees under a view of it;
  - **(b) a forged integer or a byte view:** an integer field of an
    *unsealed* std type that `unsafe` code turns into an address,
    written by safe code; or a safe function that hands out a writable
    byte view of a typed object;
  - **(c) an uninitialized address:** a local of a plain address type,
    or of a T3 type, declared `undefined` and read before it is
    assigned;
  - **(d) an unchecked many-pointer:** `[*]T` is indexed, sliced and
    offset without a bound (about 3,900 lines in 250 files of std);
  - **(e) the address of a dead local:** `global = &x` compiles
    (`return &x` did too; it is MLX-E6011 since step 28);
  - **(f) use after a turn:** a value made after a turns mark and used
    after the turn that releases it.
  Sealed and class-qualified types have none of (a) to (d); the
  closure's instances of (b) are closed by T2 and T3; the rest of std is
  sealed type by type, tracked by a baseline (§4.7). Why each stays
  open, and what bounds it, is in §2.6.
- **O3. Upcall and event handlers** run on whichever thread the kernel
  interrupts; they are foreign to std (SMART-RUNTIME 3.2), and R5 does
  not treat them as thread entries yet. Open on both sides (§9).
- **O4. Deadlocks not prevented:** cycles of `sibling` waits among Safe
  Threads; spin waits on try-operations and atomics; a kernel wait whose
  other end is this program; anything in raw or foreign code (§5.10).
- **O5. The closure modules** take no new syntax while `mlx0` must parse
  them, so they are covered by tables in the compiler, not by marks in
  their source (IF 4).
- **O6. The kernel's per-CPU data** as `threadlocal`: freestanding stays
  E9001 (§6.4).
- **O7. Foreign calls inside old `unsafe` blocks.** E7012 asks for
  `unsafe` around an `extern` call in thread-reachable code; a call
  that already sits in one of std's about 2,200 `unsafe` blocks, written
  for a cast, passes unmarked. `mlx-codemap threads` lists every extern
  function a thread entry reaches, inside `unsafe` or not; that list is
  the review, not the diagnostic (§4.8).
- **V1-V14. Restrictions of the first version** (what the owner loses,
  and how it comes back in step L12):

| | Restriction | Loses | Comes back with |
|---|---|---|---|
| V1 | only std's primitives take task blocks | user-written task combinators (`fn fanOut(s, body)`) | a parameter that may only be forwarded to a primitive whose extent is the call |
| V2 | a borrow is bound where it is declared: no borrow in an array or a field, none assigned; an owner built around a borrow is not returned | an array of `Handle`s (round 1's CP10); two guards kept in a struct; a helper that returns a `Mutex` around a borrowed address | borrow bindings tracked per flow |
| V3 | Safe Threads only on a scope | a thread owned by an object | automatic `deinit` for fields of class-qualified types, then a free `std.thread.spawn` |
| V4 | module-level owners must be of class `shared` | a global `owned.List` | write sets for global anchors |
| V5 | no move out of an optional, a tuple or a field; no error or payload capture | non-blocking channel operations for owners; handling a task's error without propagating it | `ownership.xml`'s PartiallyMoved and the spec's captures |
| V6 | thread-reachable code calls C inside `unsafe` | declaring a C function callable from tasks | a `threadsafe` modifier |
| V7 | an export of a linked program entered from C on a std thread runs on the main arena | C libraries that call back on workers | the stack-range lookup of IF 9.5 |
| V8 | an address loaded through a borrow is a borrow; an unqualified address of a class-qualified value is a borrow wherever it is read | copying a static string out of guarded data and keeping it; storing `&globalMutex` in a field and storing it on from there | "class-qualified addresses in owner storage are static" |
| V9 | a block parameter is not called while a guard is live | `withLock(m) \|data\| { ... }` helpers | block types that carry a lock level |
| V10 | `std.turns` is not reachable from thread entries | library code that turns the arena inside (`std.crypt`'s yescrypt) in tasks, until it moves to `std.thread.Turns` | the migration (S3) |
| V11 | aarch64 has no std threads | parallelism there | L11 |
| V12 | a task reads nothing LOCAL of its parent, not even read-only inside a joined extent: no `[]const u8`, no string in a plain `const`, no `std.ArrayList`, no struct with a slice; an owner was not lent and taken back either; it is since step 28 (`const v = list.items()` is captured by a task) | the commonest parallel shape, "many tasks read my data, then I write it again". Until then: the data as the *items* of `parallel_*`; plain values by copy; a string literal typed `@immutable([]const u8)`; `freezeCopy` (one copy) or `Frozen.fromBox` (no copy, one way); `RwLock` | a `const` borrow of an owner (`box.get()`, `list.items()`) captured into an extent as row 5 captures immutable borrows: sound by R4 (d′), the depth check and R6's rule, which this round adds. First in L12 |
| V13 | a Safe Thread captures by move or copy only, although its scope joins it | a local `const` Mutex or Channel shared by the scope body and a thread: it goes into a `Shared(T)` (one allocation), or is module-level | a capture mode per name on `Scope.thread`; not the default, because a by-reference capture restricts turns in the scope body (E7015) |
| V14 | a class-qualified, sealed or non-copyable type is not a union member; an untagged union that holds an address is used as a whole value in safe code | a sum type of owners (`union(enum) { box: Box(T), none }`) | `match` payload captures (V5), which read and move a member under its tag |

---

## 0. The decisions on one page

1. **Every address value has a class and an extent.** The *class*
   belongs to the type: plain data crosses threads by copy; an address
   type is **LOCAL** unless qualified `@immutable`, `@shared` or
   `@owned`; a non-copyable type whose addresses are all qualified is
   **TRANSFERABLE**; `@local(T)` forces LOCAL (IF 2.1). The *extent*
   belongs to the value: **static** (kept anywhere) or a **borrow**
   (bound where it is declared, §4.3). Users never write extents.
2. **Eight rules** make safe code race-free, relative to a trusted base
   (§2.5) and to the six holes of O2:

   | Rule | Content |
   |---|---|
   | R1 | classes and extents |
   | R2 | nothing LOCAL and no borrow crosses a thread boundary, except a capture into a declared extent |
   | R3 | transfer is `@move`; a non-copyable value is never copied, on any path, and its `deinit` runs once |
   | R4 | a borrow is bound where it is declared and never assigned; while it is in scope, what it was derived from is used only as `const`, except through it |
   | R5 | thread-reachable code touches no global that is written anywhere unless it is `@shared` or `threadlocal`, and calls no `extern` function outside `unsafe` |
   | R6 | immutability is transitive: an `@owned` address read through a `const` step is `const` |
   | R7 | a `@shared` place is non-copyable and is reached only through atomics or a guard |
   | R8 | an address is made only from an address: raw threads, `@ptrFromInt`, `@ptrCast`, `@alignCast`, `@bitCast` of address-bearing types, the members of a union that holds an address, the functions and types of tables T2 and T3, class casts and `unsafe fn` calls need `unsafe` (a tagged union's member is read under a tag check instead) |

   Three deadlock rules come with them (§5.10): no `join` or `sibling`
   wait while a guard is live (E7016), locks in level order (E7017), no
   `sibling` wait in a task (E7018).
3. **Ownership conformance comes first** (L0): every copying form,
   every path, and every drop (a value with a `deinit` is neither
   dropped twice nor silently never). Today the compiler checks two
   forms and no path.
4. **Five block kinds, no general closures** (IF 2.2). `@Block` is for
   everyone; the task kinds are parameters of std's primitives only.
5. **Extents are declared, not inferred.** A task literal is always a
   direct argument of a primitive, and table T1 says until when its runs
   last. By-reference capture exists only into such an extent.
6. **Structured concurrency is std code** with a sealed `Scope`, no
   dynamic spawn and no root scope. **Safe Threads are scope-bound.**
7. **Raw threads are `unsafe`.** `unsafe fn` has its own function type.
   `@spawnThread` is refused on brixOS targets once the native raw
   layer exists. `threadlocal` is arena-relative, `[r15 + offset]`.
8. **One value arena per thread, with today's allocation code.** No
   address into a task's arena outlives the task, so a worker resets it
   after every task, and after every run of an each body, without a
   check.
9. **Programs that use none of this compile byte-identically**, and the
   gate is the safe-thread regime (IF 1, IF 9.9). The one run-time
   check the rules add (a tagged union's tag) and the two staged
   warnings turned errors (W6002, W7005) are behind that gate too.
10. **The checks are in two places:** sema (classes, extents, captures,
    borrows, shared access, conversions, sealed types, the tables,
    `unsafe` as a bit on its scope) and `ir/thread_check.mlx`, run
    inside `optimize` after `escape.mlx`'s solve, only where its
    subjects exist: borrow arguments, globals and foreign calls
    reachable from thread entries, and the blocking kinds.
11. **The early steps do not wait for the rules.** Native kernel
    threads, raw threads on them, an arena per thread and `threadlocal`
    need C0 and L2 only (IF 10, phase A).

---

## 1. What the compiler and runtime have today (verified)

### 1.1 The facts round 0 relied on (rechecked)

| Fact | Where |
|---|---|
| The value arena is 1 GiB + 8 bytes with the fill word at its base. On x86_64, **r14 = base and r15 = end**, set in `_start` (brixOS `memory_map` 0x4010, Linux mmap with MAP_NORESERVE). | `backend/x86_64/codegen/emitter.mlx:194-215`, called from `emitStartStub` `:108-157` |
| An allocation is 8 instructions: `mov rcx,n; mov rax,rcx; lock xadd [r14],rax; mov rdx,rax; add rdx,rcx; cmp rdx,r15; jbe +2; ud2`. | `codegen/memory.mlx:103-114`; `encoder.mlx:1181`; objdump |
| r14 and r15 are never homes of Mlx locals (homes are rbx, r12, r13). | `codegen/state.mlx:33-37`, `homeRegister` `:1177-1183` |
| An export called from C in a *linked* program saves r14/r15 and reloads the main arena from DATA_ARENA; a shared object keeps the caller's; a static program keeps them too (the kernel calls its exports with the interrupted thread's registers). A plugin maps an arena per call. | `codegen/labels.mlx:73-87` (`enterFromForeignCode` `:81`), `:101-138` |
| A freestanding program takes r14/r15 from the loader ("the stack is its too"). | `emitter.mlx:166-186` |
| aarch64 bumps a global `__mlx_arena_base` in the helper `__mlx_arena_alloc`. | `backend/aarch64/codegen/runtime.mlx:6-10, 109-170` |
| Aggregates come from the arena; `escape.mlx` moves those that cannot outlive their frame into the frame. It runs inside `optimize` (`ir/optimize.mlx:116-117`) for whole programs, which `pipeline.mlx:298` runs at every level; callees first; parameters get `ESCAPES`/`CONTENTS`. | `ir/lir.mlx:36-44`; `ir/escape.mlx:1-36, 56-65` |
| Raw threads: `@spawnThread` is Linux clone (syscall 56) on every x86_64 target, brixOS included, and the child **inherits r14/r15**. `@threadPointer` is `fs:[0]`. | `memory.mlx:126-171`; `ir/lower.mlx:3446-3480` |
| Users of raw threads, none with `unsafe` around the spawn: h264, h265, the splash crew, mlxlibc pthreads, tests 298 and 315 (six; since S3 the first three run on the task pool). | `std/src/h264/decode.mlx:5081`, `std/src/h265/decode.mlx:4241`, `projects/desktop/splash/bands.mlx:84`, `compiler/libc/pthread.mlx:294` |
| Atomics: `@atomicLoad`, `@atomicStore`, `@atomicRmw` (`xchg add sub and nand or xor max min`), `@cmpxchgWeak`/`Strong` returning `(bool, T)`, `@fence`; on integers, bools, enums, pointers and optional pointers. | spec `atomics-tls.xml:3-17`; `sema/builtins/atomics.mlx:30-37` |
| `threadlocal` is parsed, flagged and rejected with E9001 (until L2; since, lowered on x86_64: §6.4, SMART-THREADS step 9). | `parser/syntax.mlx:151`; `sema/symbols/collect.mlx:24`; `ir/lower.mlx:580-592` |
| Unsafe is a token-level scan for `@ptrCast`/`@ptrFromInt` outside `unsafe {` (E7004), run before declaration analysis. Sema keeps no "inside `unsafe`" fact, but it walks the nodes that would give it: `unsafe_block` opens a child scope, `unsafe_expression` is passed through. | `sema/unsafe_boundary.mlx:15-49`; `driver/pipeline.mlx:227-232`; `sema/control_flow.mlx:429`; `sema/declarations.mlx:1270` |
| Ownership: `@noncopy` is a type constructor (copyability `copyable`/`explicit_nocopy`/`contains_nocopy`, propagated to aggregates); `@move` sets the binding Moved; E6001 after; conditional moves keep a runtime drop flag. | `sema/types/kind.mlx:31`; `declarations.mlx:540, 1323-1330`; `symbols/symbol.mlx:5, 84`; `ir/lower.mlx:81-93, 1867-1948` |
| No closures and no anonymous functions. `fn(...) -> R` values are code addresses; the Allocator is a struct of function pointers with a `context: *anyopaque`. | `parser/expression.mlx:358-382`; `std/bootstrap/allocator.mlx:24-34` |
| Diagnostic codes: E4001–E4015, E6001–E6006, E7001–E7005 and W6001 are used; E4016, E6007+, E7006+ and W7xxx are free. | `compiler/selfhost/diagnostic.mlx:4-25`; `spec/02-compiler/diagnostics/codes.xml` |
| `std.turns` finds the arena by probing and caches it in `located`; `std.crash` caches `arenaBase`. Both are in the compiler's import closure, which the previous canonical compiler must build and `mlx0` must parse. | `std/src/turns.mlx:11-13, 36, 38-75, 198-225`; `std/src/crash.mlx:114`; `tools/check_bootstrap.sh:1-20, 85-106` |
| `turns.fillWord(base: usize) -> *usize`, `used`, `left`, `beginAt` and `moveFill` are safe-signature functions that turn their integer parameter into an address; `turns.turn` frees the arena above a mark. | `turns.mlx:149, 156, 172, 180, 189, 206` |
| std holds 1233 `@ptrFromInt` and about 2,200 `unsafe {` in 277 files; Nebula 573 `unsafe {`. | grep at 1c04d8a07 |
| brixOS: 256 memory regions per process today (SMART-RUNTIME 1.8 makes the table grow); every page-allocator block above the tiny limit is a mapping of its own. | `projects/brix/kernel/process.mlx:79`; `std/bootstrap/page_allocator.mlx:44-56` |
| Module-level `var`s: 837 lines in std/ and 260 in Nebula (grep); SMART-RUNTIME Appendix A classifies std's 657 `var` declarations. Its "C" (never written after a literal initializer) is a heuristic that errs both ways; this design does not use it: R5's write sets find the never-written globals exactly (§4.8). | SMART-RUNTIME.md Appendix A and §5 |
| Nebula: 64×64 tiles of `u32`, shared while `refs > 1` (copy on write); the tile pool and lookup tables are lazily initialized `var` globals ("one thread paints"). | `projects/nebula/core/device.mlx:34-48`; `core/tilepool.mlx:1-40`; `core/color.mlx:563-569` |

### 1.2 Facts found in round 1

| Fact | Where |
|---|---|
| **E6002 covers two forms only**: a local declaration whose initializer is an identifier or a field, and a `return`. A non-copyable value passed by value without `@move`, assigned (`x = y`), put into an aggregate literal, read through `p.*` or `a[i]` is copied silently, and each copy is deinitialized. `ownership.xml:47` forbids every one of these. | `sema/control_flow.mlx:79-82, 132`; `sema/declarations.mlx:1996-1999`; probes `p_argcopy2`, `p_derefdup`, `p_idxcopy`, `p_assigncopy`, `p_fielddup` |
| **Automatic `deinit` runs for initialized locals and by-value parameters only**, never for fields or array elements. | `spec/00-language/ownership.xml:68-69`; probes `p_drop`, `p_fieldnc`, `p_arrnc` |
| `@move` takes a binding: `@move(arr[0])` and `@move(p.*)` are E4001. | probes `p_arrmove`, `p_movederef` |
| A `const` non-copyable binding can be moved; a `*const Self` method is callable on it; a `*Self` method is E4001. | probes `p_constmove`, `p_constbump` |
| **Struct fields are not private**: the grammar has `[ "pub" ] IDENT` for fields, but a literal naming a non-`pub` field, and a read of it, compile from another module. | `spec/00-language/grammar.ebnf:183`; probe `priv/main1.mlx` |
| **Atomics do not check constness**: the operand check compares the pointee type only, so an atomic write through `*const T` compiles. | `sema/builtins/atomic_arguments.mlx:17-24`; probe `p_atomconst` |
| **The inliner takes only functions whose body is one `return EXPR`** (optionally in `unsafe`), at lowering, from the AST. A higher-order function with a loop is never inlined. | `ir/inline.mlx:110-123, 126-153`; `ir/lower.mlx:5809` |
| **The error capture does not parse.** `control-flow.xml:2` and `errors.xml:3` name `if x \|v\|` and `catch`; the lexer has no `catch`, and `parseIf` skips capture tokens (`syntax.mlx:176-179`) only if the condition stops before `\|`, which it does not (bitwise or). Error unions are handled with `try` or `@discardError`. | `lexer/token.mlx:13-50`; probe `p_cap` |
| `f(a) \| s \| {` fails at the `{` today. | probe `p_pipe` |

### 1.3 Facts found in round 2

Probes are in `probes/lang2/`; IF 0 lists those that
shape the API. For the rules:

| Fact | Where |
|---|---|
| **The move state is one field per binding, set in text order.** There is no state per path: nothing is merged at an `if`, a loop or a `return`. | `sema/symbols/symbol.mlx:84-90` (`markMoved`); the use check `sema/declarations.mlx:1415` |
| So a move inside a loop of a binding declared outside it compiles, and the value is deinitialized once per iteration (exits 3). | `c1/p_moveloop` |
| A move, then `if c { o = Owner.{ ... } }`, then a second move compiles; when `c` is false the second move takes a moved value (exits 2: two deinits of one value). | `p_condreinit` |
| A move in each branch of an `if`/`else`, and a move after a branch that moved and returned, are refused: false refusals of the same text-order state. | `p_moveelse`, `r2/p_moveret` |
| Reinitializing a moved binding works, but prints a stray `MLX-E6001` and still builds (`mlx4` exits 0); the repository's own `tests/219_autodrop_reinitialize_runtime.mlx` prints it. | `p_reinit2`, `t219` |
| `a.?` of a `?Owner` read twice copies the owner (exits 2); `@move(a.?)` is E4001. A tuple's or a struct's non-copyable member is E6002 to read and E4001 to move. | `p_optcopy`, `p_optmove`, `p_tuplecopy`, `c1/p_movefield` |
| A binding of type `?Owner`, and `@discardError` of an `!Owner`, run no `deinit`; `try` moves the payload into a binding, which is dropped once. | `p_optdrop`, `p_errdrop` |
| A module-level `var` takes a literal or `undefined`; a call is E9001. | `p_globalinit`, `p_globallit`; `ir/lower.mlx:576-580` |
| A non-`pub` global or function cannot be named from another module; a `pub var` can be written from another module. | `p_privglobal`, `p_privfn`, `p_pubglobal` |
| `std.turns.Turns` has public integer fields that `turn` makes an address from: `Turns.{ .base = @intFromPtr(&victim), .mark = 13, ... }` and `turns.turn(&t)` overwrite the victim, with no `unsafe` in the file (exits 13). | `p_turnsforge`; `std/src/turns.mlx:149-153, 206-225` |
| A local `var p: *u64 = undefined` is read through with no `unsafe` in the file: it compiles, and faults at run time on whatever the frame held. | `p_undefptr` |
| An atomic write through a `*const u64` parameter writes a module `var` that is never assigned and whose mutable address is never taken (exits 13). | `p_atomglobal` |
| `@noncopy(` is written 9 times outside the compiler's sources and tests; `@move(` on 3 lines. But three of the nine are std's containers: **`std.ArrayList(T)`** and the two types of `containers/hash_map.mlx` are non-copyable with an automatic drop (`deinit` is `clearAndFree`), and `std.ArrayList(` is used 322 times. | grep at HEAD; `std/src/containers/array_list.mlx:20, 45`, `hash_map.mlx:51, 152, 429` |
| `std.turns.turn` is called by library code, not only by event loops: `std/src/crypt/yescrypt.mlx`, `std/src/crypt/shacrypt.mlx`, `std/src/ui/wayland/panel.mlx`, `std/src/build.mlx`. | `mlx-codemap callers std/src/turns.mlx:turn` |
| `mlx-codemap` itself (1,981 functions, 186,840 LIR instructions) compiles in 318 ms, of which the whole `optimize` phase, escape's solve included, is 110 ms. | `mlx4 tools/codemap/main.mlx`, the `[mlx4 n/9]` lines |

### 1.4 Facts found by the round-2 critic and in round 3

Probes `critic2/` are the critic's, `lang3/` this round's (`run.sh
FILE`; none holds an `unsafe` block unless said; "exits N" is the
program's status with today's `mlx4`).

| Fact | Where |
|---|---|
| A non-`pub` method and a non-`pub` associated function of another module's type are callable (exits 13). `deinit` is such a method. | `critic2/mod/main2.mlx` |
| An explicit `x.deinit()` leaves the binding initialized: one value, two deinits (exits 2; 3 from another module; a guard's shape: unlocked twice and its data touched unlocked, exits 21). `Owner.deinit(&o)` and `const f = Owner.deinit; f(&o)` are two more spellings (exits 3). | `critic2/p_explicitdeinit`, `mod/main.mlx`, `p_guarddouble`; `lang3/p_deinitname` |
| Outside `unsafe` compile and run: `@bitCast(*u64, word)` and `@bitCast(*u64, ro)` with `ro: *const u64`; a read of an untagged union's other member; the same on a tagged union (**the tag is not checked**); a union of `*const T` and `*T` that writes a local `const` table. | `critic2/p_bitcast`, `p_bitcast2`, `p_union`, `p_uniontagged`, `p_unionptrs`, `p_constcapture` (each exits 13) |
| **`@alignCast(*u64, p)` with `p: *u8` changes the pointee type, and with `p: *const u64` drops the `const`**, outside `unsafe`. The builtin is used nowhere in the tree. | `lang3/p_aligncast`, `p_alignconst` (13); grep: 0 `@alignCast(` |
| **A member store into a tagged union does not set its tag** (the tag says `pointer`, the bytes are the stored integer); the address of a union's member stays usable after the union holds another member. | `lang3/p_tagstore` (exits 2), `p_tagaddr`, `p_unionaddr` (13) |
| A function value is made from an integer through a union. | `lang3/p_fnforge` (13) |
| `[*]T` is indexed, sliced (`p[0..4096]`) and offset (`p + 3`) with no bound. Array and slice indexing is checked (a trap); a store to a slice's `length` compiles and changes nothing. | `critic2/p_manyptr`, `p_manyslice`, `lang3/p_ptrarith` (13); `lang3/p_bounds`, `p_slicefield2` |
| `return &x` of a local, and `global = &x`, compile; the address is read after the frame is gone. (The first is MLX-E6011 since step 28.) | `lang3/p_retaddr`, `critic2/p_globaladdr` |
| `match` with a payload capture (`.word(w) =>`) does not compile, so a tagged union's payload is read as a field after a test of something else (`if event.opcode == ...`). All 119 files with tagged unions are generated Wayland modules; their unions are read at 134 `decodeEvent`/`decodeRequest` sites, by value, never stored into or addressed. About 35 untagged unions exist, nearly all in the C API mirrors under `compiler/libc`. | `lang3/p_matchunion`; grep |
| `@bitCast(` is written 3,166 times outside WebKit; none has an address type or a named aggregate as its target. | grep |
| L0's gaps: a `defer` that uses a binding moved later runs on the moved value (exits 11); `for o in arr` binds non-copyable elements by value (four deinits of two values); a by-value receiver copies (three deinits of one value); a result that is not bound is never deinitialized (a discarded guard keeps its lock); `take(@move(o), try fail())` loses `o`; assignment over an initialized owner drops nothing (2 of 4). | `critic2/p_deferuse`, `p_foreach`, `p_receiver`, `p_tempdrop`, `p_guardleak`, `p_trymove`, `p_looppost` |
| `for *o in arr` binds by pointer today (no element is copied or dropped). `Owner.consume(@move(o))` consumes once, but `@move(o).consume()` is E6001: the method sugar visits a moved receiver twice. A fresh value passed by value is dropped once, by the callee. | `lang3/p_forptr` (3), `p_movereceiver2` (13), `p_movereceiver`, `p_argtemp` (13) |
| `const` is shallow: a pointer field read through `*const Self` is writable. | `critic2/p_shallowconst` (13) |
| A local aggregate literal is a fresh value per evaluation; a module `const` table lies in the read-only segment (a forced write faults on Linux). | `critic2/p_arraylit` (7); `lang3/p_constpage` (139) |
| A bare `{` cannot start an expression or an argument (E2001), so a block as a call argument is free syntax. | `lang3/p_bareblock`, `p_bareblock2` |
| A literal wrapped in `unsafe { }` (the expression form) and a field store in an `unsafe` block give a byte-identical `.text` at `-O0` and `-O2`. | `lang3/p_lit_a`, `p_lit_b` |
| Explicit `deinit` calls on the non-copyable std containers: about 55 on locals (44 of them in a `defer`) and about 58 on fields, in 37 files. `var t: turns.Turns = undefined` is declared 59 times (23 Nebula, 10 desktop, 8 std, 5 mlxlibc, 13 elsewhere). | a script over the sources; grep |
| Frames above 32 KiB exist: `mlx4` has 5 (the largest 93,664 bytes), `mlx-codemap` 7 (118,848), `nebula` 30, four of them above 64 KiB (148,816: 37 pages). A frame is its slots, not only moved aggregates. Those were binaries of an older compiler. Step 3's `--report=frames` gives `nebula` 15, two above 64 KiB (the largest 119,200), and `mlx4` 10 (the largest 94,272) (SMART-THREADS step 3, As built). | `objdump -d`, `sub $imm,%rsp` |
| std has 121 typed module constants of slice or pointer type and 67 untyped string constants; about 3,900 lines in 250 files of std write `[*]`. | grep |

---

## 2. The model, and why safe code cannot race

### 2.1 What a thread can address in safe code

- its own frames and arena;
- heap blocks reachable from owners it holds;
- what it received: block captures, a join result, a channel item, a
  value read from a shared place, an item of `parallel_*`;
- captures into a declared extent (§5.4);
- globals.

**An address is made only from an address (R8).** These are all the
ways safe code gets a value of an address type (a pointer, a slice, a
many-pointer, a function or block value), from the grammar's
expressions and the compiler's builtins (`sema/builtins/registry.mlx`),
and what each is under this design:

| Source of an address value | In safe code |
|---|---|
| `&place`; a slice or an element of an array or a slice | allowed; the index is checked (§1.4). Keeping it past the place's life is O2 (e) |
| a load of an address from memory (a field, an element, `p.*`) | what was stored there, unless the memory was freed (O2 (a)), never written (O2 (c)) or turned (O2 (f)) |
| a call's result | by induction over Mlx functions; `extern` functions and `unsafe fn`s are trusted base |
| `@ptrFromInt`, `@ptrCast`, **`@alignCast`** | need `unsafe` (E7004; the token scan, L1) |
| `@bitCast` from or to an address-bearing, non-copyable or class-qualified type | needs `unsafe` (E7004; sema, L0 and L1) |
| a member of a union that holds an address | untagged: every member access needs `unsafe`. Tagged: a by-value read is checked against the tag; a store and a member's address need `unsafe` (§4.7) |
| a function of table T2; a literal or a field store of a type of table T3 | need `unsafe` (E7004, L1) |
| a literal, a field or a non-`pub` method of a `@sealed` type | only in the type's home (E7013, L3) |
| `undefined` | refused for sealed and class-qualified types (E7013, E7010), and, as step 16 is built (`threads-l3` 67bcdb1b7, `undefinedFault` in `sema/classes.mlx`), for any type that holds by value at any depth a sealed type, a class-qualified address or a pointer to a sealed or class-qualified type (G2's F4, its `undefined` half: the code says more than this row did). The test looks through 64 values held one in another, and beyond that a program that uses the classes gets the answer that lets nothing through (E7010: "a type that holds more than 64 values one in another has no `undefined` value outside `unsafe`"; `classOf` says LOCAL there). For plain address types and T3 types: O2 (c). The container rule (MLX-E7011, Placement) and the `[*]T` index rule apply to every element type T that `undefined` may not stand for: a field `[*]T` or `[]T` of an unsealed struct or union with such a T is refused, and so is an index of such a `[*]T` outside T's home or `unsafe` (G2's F4; built; fixtures `e7011_container_of_sealed_pointers`, `e7011_container_late`, `e7010_undefined_holder`, `e7013_many_pointer_of_sealed_pointers`, `undefined_plain_holder_runtime`). |
| an index, a slice or an offset of a `[*]T` | unchecked: O2 (d) |

"Address-bearing" means: the type holds, not through a pointer, a
pointer, a slice, a many-pointer, a function or block value, or a type
of table T3. A class cast needs `unsafe` as well (E7010 outside it),
and so does, in thread-reachable code, any call of foreign code
(E7012).

### 2.2 Class and extent

The **class** of a type is computed (§3.2). The **extent** of a value
with addresses, or of a `@local` type, is derived by sema:

- **static**: it may be stored anywhere and sent if its class allows.
  Addresses of module globals and of constant data, owners themselves,
  and values a cast makes inside `unsafe` (the programmer's assertion);
- **a borrow**: it lives in the local declared with it, in arguments to
  parameters that do not keep it, in a capture into an extent, and in a
  result anchored at the function's own parameters (R4, §4.3). Its
  roots are in §4.3 (a).

R2: a value crosses a thread boundary only if its type is sendable and
it is not a borrow; the exceptions are a capture into a declared extent
and the `*T` item a `parallel_*` body receives (one distinct element a
run, `T` sendable).

### 2.3 The invariants

- **I1 (owners are unique, and dropped once).** A value whose type
  contains `@owned` has one owner, and its `deinit` runs at most once.
  *Why:* no copying form is accepted and no path moves a value twice
  (L0, R3); an explicit `deinit` is a move, and nothing else calls a
  `deinit` outside `unsafe` (§4.2); an owner is never built from a
  borrow (§4.3 (c)); an atomic moves an owned word only by `xchg`
  (§3.5); an owner is not a union member and not the source or target
  of a `@bitCast` outside `unsafe` (§4.7).
- **I2 (borrows stay home).** A borrow is never the right side of an
  assignment, never in a global, a heap block, an owner, a channel or a
  shared place, never in a task context except as a capture into an
  extent that ends first, and never a result unless every anchor is a
  parameter and the result's type is not an owner. *Why:* R4 in sema,
  the escape facts at calls, and the type rule for owner results
  (§4.3).
- **I3 (kept storage holds static values only).** Every
  *class-qualified* address stored in a global, a heap block, an owner,
  a channel item or a shared place is static or owned. *Why:* I2.
  (Unqualified addresses are stored in heap blocks all the time; they
  are LOCAL and I4 keeps them on their thread.)
- **I4 (LOCAL stays home).** A LOCAL address never reaches another
  thread. *Why:* R2 at every crossing point: captures, results, channel
  element types, the contents of shared places and owners (E7011, at
  depth), and the item type of `parallel_*` (E7006); and no cast or
  union changes a class outside `unsafe` (§2.1).
- **I5 (shared means synchronized).** A `@shared` place is read or
  written only by an atomic or through a guard (R7). A guard is `@local`
  and so always a borrow: every access through it happens on the locking
  thread before the unlock; a guard is dropped once (I1), and a use
  after its explicit `deinit` is a use of a moved value (E6001).
- **I6 (immutable means unwritten, at every depth).** `@immutable`
  memory is constant data, a frozen owner's object while a borrow of the
  handle lives, a `forever` object, or memory trusted `unsafe` code
  asserts unwritten. No safe path writes it (E7009), and what is reached
  through it is `@immutable` or `const` again (R6, §3.3), except its
  `@shared` places, which stay shared (I5).
- **I7 (extents bound captures).** A capture by reference, and a
  borrow captured by value, name bindings declared outside the extent,
  and the primitive that owns the extent ends every run of the block
  before the extent ends. *Why:* the extent is a row of T1, and only T1
  functions can receive a task literal or call a scope literal (§5.4),
  checked per generic instance; a `Scope` is sealed and lives in
  `scope`'s frame; blocks are second-class.
- **I8 (globals).** Thread-reachable code touches only globals that are
  never written, `@shared` globals (I5), and `threadlocal`s into which
  it stores no LOCAL address and no borrow (R5). A module-level value of
  a class-qualified non-copyable type is of class `shared` and is never
  moved, reassigned or deinitialized.
- **I9 (trusted state is sealed).** A new std type whose `unsafe` code
  trusts its fields is `@sealed`, methods included; a new function that
  makes an address from its caller's integer is an `unsafe fn`; the
  closure's are in T3 and T2. *Why it is an invariant only in part:* O2
  (b).

### 2.4 The argument

Take a location L that two threads access without atomics, one of them
writing.

- **L in thread A's frame or arena.** B reaches it only through an
  address. A LOCAL address does not cross (I4). A static address cannot
  point there. So B holds a capture into an extent (I7): of a `const`
  that is not `@shared` (nobody writes it: A cannot, it is `const`, an
  atomic write needs a mutable or shared address, §3.4, and a `const`
  is not cast away outside `unsafe`, §2.1; B cannot, a capture is
  read-only), of a `@shared` place (atomics or a guard, I5), or of an
  immutable borrow (I6). Or B holds the `*T` item of a `parallel_*`
  call, which no other run and not the blocked caller touches. No
  unsynchronized write.
- **L in a heap block.** It is reached through an owner (unique, I1), a
  borrow of an owner (same thread, I2), a shared or immutable address
  (I5, I6), or a LOCAL address, which only one thread has (I4). The last
  case assumes the block was not freed and reused while the LOCAL
  address lived, and that the address was made from an address: O2.
- **L in a global.** I8.
- **L in constant data.** Never written.

The same argument gives the arena guarantee: every address into a
task's frames and arena is LOCAL or a borrow anchored in the task, and
neither outlives it (I2, I4), so the worker releases the task's values
when the task ends (IF 9.6). It holds per run of an each body as well:
such a body returns nothing or a plain value, writes only through its
sendable item, and its captures are read-only, so nothing made in one
run is addressable after it.

**The guarantee, as claimed for the first version.** In safe code,
outside the trusted base (§2.5), there is no data race and no access to
another thread's frame or arena other than a read through a capture
into an extent that joins the reader, or the one item a `parallel_*`
run is given (the first case above; G2's F11), **provided no thread uses one of the
six memory-safety holes of single-threaded Mlx named in O2**. Each of
those is a bug in a single-threaded program too; the thread rules add
no new one, and `mlx-codemap threads` lists, per thread entry, where (b)
and (d) are possible: the unsealed types it uses and the functions it
reaches that index a many-pointer. The list of §2.1 is what four rounds
of probes found; it is an enumeration, not a proof, and each row has a
refused fixture (§8) so that a new builtin or expression form has a
place to be added.

### 2.5 The trusted base

The guarantee is relative to code the compiler does not check:

- `unsafe { }` blocks; values a cast makes there are static. An
  `unsafe fn`'s body is not implicitly unsafe. **What `unsafe` lifts:**
  the casts and union accesses of §2.1, calls of `unsafe fn`s and T2
  functions, T3 literals and field stores, a direct access to a
  `@shared` place (§3.4), an explicit `deinit` call elsewhere than on a
  whole binding (§4.2), an `extern` call in thread-reachable code
  (E7012), and a raw wait. **What it does not lift:** R5 outside the
  closure modules (a global that trusted code synchronizes itself is
  declared `@shared`, §4.8), and the blocking kind of a call in a
  function that declares none (§5.10). So std's about 2,200 existing
  `unsafe` blocks, written for casts, switch off neither;
- the primitives of table T1, trusted to end every run of a block
  before its declared extent ends and to drop their trusted parameters
  by then;
- the closure functions of T2 and the closure's own use of the types of
  T3; the closure modules' globals (their accesses are inside `unsafe`,
  SMART-RUNTIME 5.2);
- `blocking(K)` declarations (a mark asserts the kind; a mark cannot
  hide a wait, §5.10);
- raw thread builtins and foreign functions, whether their call is
  marked or not (R8, E7012, O7);
- `volatile` (MMIO), which is not synchronization.

Two audits make the base reviewable:

- **mechanical:** `mlx4 --report=raw-wrappers` (§4.7) lists every
  function that makes an address from a caller's integer and every type
  whose integer fields become addresses. Outside the closure each
  function becomes an `unsafe fn` and each type `@sealed`; inside it,
  each goes into T2 or T3. `tools/check_raw_wrappers.sh` keeps a
  baseline, so a new entry fails the check where it is written, and no
  ordinary build warns;
- **scoped manual:** `mlx-codemap threads` lists, per thread entry, the
  `unsafe` blocks it reaches and the `extern` functions it reaches.
  Those are reviewed for thread safety, not all 2,200.

### 2.6 What the rules do not prevent (stated)

The six holes of O2. For each: why it is not closed now, and what
bounds it.

- **(a) Use after free through a LOCAL address.** Safe Mlx frees heap
  blocks by hand: `allocator.free(block)` and a later use of `block`
  compile, and so does `const v = list.items(); _ = list.append(x);
  v[0] = 1` with a `std.ArrayList`. With one process heap the freed
  block can be another thread's a moment later. Owners close this where
  they are used: a sealed owner frees only in its `deinit`, which runs
  once (I1), and a view of it used after a change is E6008. *(G2's
  check, G1 and G2: as written only a view held by a borrow binding;
  a view a `for` head or a payload capture holds, or one used in the
  same expression as a change, is not refused; and G4: a `deinit` runs
  twice in a generic function's body today. The sentence holds once
  those are fixed, as G2-REVIEW.md proposes.)* Applying
  the rules to raw allocator calls and to today's containers would
  change which existing programs compile (739 `.items()` calls alone),
  so it is not done. Mitigation in debug runs (`MLX_THREAD_CHECK=1`):
  the heap keeps a freed block from other threads until the freeing
  thread's next task boundary and poisons it.
- **(b) A forged integer, or a byte view.** Fields are public (§1.2),
  so safe code can write an integer field that std's `unsafe` code later
  turns into an address; and a safe function that returns a writable
  `[]u8` or `[*]u8` over a typed object (`@ptrCast` inside) lets its
  caller write the pointers in it. T3 closes the closure's types and
  `@sealed` every new type; an existing std type or function outside
  the closure stays open until it is sealed or made an `unsafe fn`. The count is not known before the report exists (std has 1233
  `@ptrFromInt`); the types that `std.task`, `std.sync` and the
  allocation path use are sealed before L6, the rest against the
  baseline.
- **(c) An uninitialized address.** `var p: *u64 = undefined` and a read
  through `p` compile (§1.3); so does a `turns.Turns` used before
  `begin` (T3 types keep `undefined`, because 59 loops declare one that
  way, §4.7). On a worker, what the frame or the arena holds can be an
  address an earlier task left there. A sealed type has no `undefined`
  value outside its home (E7013), and a class-qualified address type
  has none outside `unsafe` (E7010), so owners, guards, handles and
  scopes cannot be made this way. For plain address types a
  definite-initialization rule would refuse existing programs (arrays
  of pointers filled in loops); in debug runs the per-task poison makes
  the arena's stale bytes non-addresses.
- **(d) An unchecked many-pointer.** `p[i]`, `p[a..b]` and `p + n` on a
  `[*]T` reach any address (§1.4). Putting them behind `unsafe` would
  touch about 3,900 lines in 250 files of std, most of them inside
  functions that already bound the index by hand; it is not done.
  Bounded by: a class-qualified many-pointer (`@owned([*]T)`,
  `@immutable([*]const T)`, `@shared([*]T)`) is allowed only as a field
  of a `@sealed` type (E7011), so no user code indexes one; and
  `mlx-codemap threads` lists, per thread entry, the functions it
  reaches that index, slice or offset a `[*]T` outside `unsafe`. New
  code takes slices.
- **(e) The address of a dead local.** `keep = &x` compiles (§1.4).
  `return &x`, and whatever else a function returns that leads into its
  own frame, is the error MLX-E6011 since step 28 (SMART-THREADS.md 4.4),
  in every program: the tree was read and is free of it. In a task the
  address cannot reach another thread through a global (R5) or a
  thread-local (R5), so what is left is a thread damaging its own stack.
- **(f) Use after a turn.** `std.thread.Turns.turn` (and `std.turns` on
  the main thread) releases what was allocated after `begin`; a value
  made after the mark and used after the turn is freed under its user,
  on the same thread. That is the contract of turns today. Bounded by:
  a turn never releases what *other* threads use (E7015, §7.3), and a
  `Turns` is `@local`, so it stays with the thread whose arena it marks.

Also not prevented:

- **Traps (O1).** A trap in a task ends the process.
- **Deadlocks** other than those §5.10 refuses (O4).
- **Leaks of memory.** `deinit` does not run for a field, an element or
  a payload (§1.2, §1.3). A `Box` in a struct field or a `?Box` leaks
  its block, as in sequential Mlx. What must not leak is closed by
  construction: **a lock** (a `Guard` is never a field, an element or a
  payload, E7011; a fresh guard must be bound, E6002, §4.2; and a bound
  guard is dropped at its scope's end or by its one explicit `deinit`)
  and **a thread** (tasks and Safe Threads belong to a scope, which
  joins them).

---

## 3. Part 1: the memory classes in the type system

### 3.1 How a class is written

The qualifiers and markers are in IF 2.1. In use:

```mlx
// LOCAL: the default. Nothing to write.
var buffer: [4096]u8 = undefined
const view: []u8 = buffer[0..]                    // a LOCAL address

// IMMUTABLE: an address to memory nobody writes.
const names: @immutable([]const u8) = "abc"       // literals and module consts:
const table: @immutable(*const [256]u8) = &LUT    // static, in the constant image

// SHARED: places several threads touch, through atomics or a guard only.
var hits: @shared(u64) = 0                        // &hits : @shared(*u64)
var jobs = std.sync.Mutex(Queue, 1).init(Queue.{ .head = 0, .tail = 0 })   // a module-level Mutex (§3.4)

// TRANSFERABLE: unique owners (non-copyable). Their addresses are @owned.
pub fn Box(comptime T: type) -> type {
    return @sealed(@noncopy(struct) {
        pointer: @owned(*T)
        allocator: std.mem.SharedAllocator
        pub fn init(allocator: std.mem.SharedAllocator, value: T) -> std.mem.AllocError!Self { ... }
        pub fn get(self: *const Self) -> *const T { return self.pointer }   // a borrow
        pub fn getMut(self: *Self) -> *T { return self.pointer }            // a borrow
        fn deinit(self: *Self) -> void { ... }
    })
}

// Thread-affine: LOCAL whatever the fields, and always a borrow.
pub fn Guard(comptime T: type, comptime level: u16) -> type {
    return @local(@sealed(@noncopy(struct) {
        pub const lockLevel: u16 = level
        mutex: *const Mutex(T, level)
        pub fn data(self: *Self) -> *T { ... }      // a borrow of the guard
        fn deinit(self: *Self) -> void { ... }      // unlocks
    }))
}
```

- The qualifiers and markers are part of a type's identity: new bits in
  `Type.flags` (`sema/types/kind.mlx:37-44` ends at
  `FLAG_LAYOUT_COMPLETE = 128`): `FLAG_IMMUTABLE = 256`,
  `FLAG_SHARED = 512`, `FLAG_OWNED = 1024`, `FLAG_LOCAL = 2048`,
  `FLAG_SEALED = 4096`. *As built (step 16):* a sixth,
  `FLAG_SHARED_PLACE = 8192`, tells the two readings of `@shared`
  apart. `@shared(P)` of an unqualified pointer, slice or many-pointer
  is the *address* of a shared place (`FLAG_SHARED`, copyable, what
  `&place` gives); `@shared(T)` of anything else is a *place*
  (`FLAG_SHARED_PLACE` on T, non-copyable), and T may be a qualified
  address with a class flag of its own (`@shared(?@owned(*T))`,
  `@shared(@shared(*T))`). A place cannot hold an unqualified address
  (E7011), so no program means the other reading. The parser makes one
  node of a constructor (`nocopy_type`, the marks in its `rhs`;
  `@noncopy(T)` alone keeps `NONE` there, so no existing program's
  tree changes), and markers written on one declaration are one node.
  `@sealed` and `@local` on a declaration are set in place on the
  aggregate, as `@noncopy(struct) { ... }` always was, so `Self` and
  the methods' owner are the marked type; a class constructor is
  written on a type that is named, not on a declaration
  (`@shared(struct { ... })` is MLX-E4001). A place of a struct, union,
  enum or tuple is a variant record of the aggregate, kept beside it
  (`Store.variants`) and given its layout when that is complete.
- **Sealing** is what makes "only `task.scope` makes a `Scope`" and
  "only `lock()` makes a `Guard`" true, since neither fields nor
  methods are private (§1.2, §1.4). Outside the type's home it refuses
  every way to make or open a value: a literal, a field read or write
  (by name or by `@field`), an `undefined` value, and **any use of a
  non-`pub` method or associated function**, a call or its name as a
  value (all **E7013**); `@bitCast` needs `unsafe`, and a sealed type
  is not a union member (E7011, §4.7). The one exception is the drop: `x.deinit()` on a whole local
  binding is allowed wherever the binding is, as the automatic drop is
  (§4.2). A class-qualified address type has no `undefined` value
  outside `unsafe` (**E7010**).
- **The home of a sealed type** is the module that declares it and,
  when that module is `X.mlx`, the modules under the directory `X/`
  beside it (`std/src/task.mlx` and `std/src/task/*.mlx`). A runtime
  split over several files shares its internals as non-`pub` methods of
  its sealed types; a `pub` function is API for everyone, also when the
  file it is in is imported by path. A sealed value that another home
  must make (a `Thread(T)` made by `Scope.thread`, a `Frozen` made from
  a `Box`) is made through a `pub unsafe fn`, which only `unsafe` code
  calls.
- The same rule for the methods of *every* type is where the language
  should end (the grammar has `pub` on methods); today it would refuse
  programs whose number is not known without the check, so it starts
  with sealed types, of which none exists yet. The types of table T3
  are handled in §4.7.
- **Class-qualified types.** A type is class-qualified if it, or a
  field, element or payload of it (not through a pointer), carries a
  class qualifier, `@local` or `@sealed`. No type that exists today is
  class-qualified, so the rules that apply to class-qualified types
  only (R4; E6002 as an error from the start; E7011) cannot refuse an
  existing program. Block types (§5) count as class-qualified.

### 3.2 The computed class

`classOf(store, id)` returns `plain`, `local`, `immutable`, `shared` or
`transferable`. It is derived, memoized per type id as layouts are.

- An address type decides by its qualifier (unqualified: `local`).
- `@local(T)` and block types are `local`; `fn` types are `plain`.
- Arrays, tuples, optionals, error unions, unions and structs take the
  weakest member, in the order `local` < `transferable` <
  `shared`/`immutable` < `plain`; a non-copyable aggregate whose
  addresses are all qualified is `transferable`; one with a `@shared`
  place is `shared`. G2's F8: the two clauses gave
  a struct with a `@shared` place and an owner two classes, and the code
  decides (`store.mlx` `classAt`, `threads.xml` "ComputedClass"): a
  tuple, struct or union takes its weakest member in the order local <
  transferable < shared < immutable < plain; a `@shared` place is a
  shared member like any other, so a non-copyable struct that holds a
  `@shared` place and an owner is transferable. Fixtures
  `thread_class_mixed_runtime` and, with step 21's capture table,
  `e6009_mixed_struct_in_each`.
- **Depth (R1.7).** The class recursion stops at pointers, but a
  *qualified* pointer is checked when its type is formed: the pointee
  of `@owned(P)`, `@immutable(P)` and `@shared(P)`, and the content of
  a `@shared(T)` place, hold no LOCAL address at any depth (**E7011**,
  naming the path: "field `view: []u8` of `Node`"). The check is
  memoized per type and co-inductive: a type being checked is assumed
  sound when reached again, so recursive types terminate. So
  `owned.Box(Node)` with `Node = struct { view: []u8 }` is refused, and
  an immutable list node is `struct { next: ?@immutable(*const Node) }`.
- **Two more placement rules (E7011), both from C2.2.** A
  class-qualified, sealed or non-copyable type is **not a union
  member**: a union would be a class cast, a way to forge a sealed
  value from bytes, and a way to duplicate an owner (V14). And a
  class-qualified **many-pointer** (`@owned([*]T)`,
  `@immutable([*]const T)`, `@shared([*]T)`) is allowed only as a field
  of a `@sealed` type: indexing a many-pointer is unchecked (O2 (d)),
  so only a sealed type's home, which bounds the index itself, does it
  on memory that other threads can reach.

**Reflection:** `@threadClass(T)`, `@isSendable(T)` (IF 3), beside
`@isCopyable` in `sema/builtins/{kind,registry,analyze}.mlx`.

**Allocators.** Today's `Allocator` has a LOCAL `context: *anyopaque`
(`std/bootstrap/allocator.mlx:30`), so every type that keeps one,
`std.ArrayList` and every std container today, is LOCAL. That is correct
(an arena or a fixed buffer is not thread-safe). Types meant to cross
keep `std.mem.SharedAllocator` (IF 5.3), declared outside the closure.

### 3.3 What each class permits

| Class (of the memory an address reaches) | Read | Write | Send to another thread | Share (several threads at once) |
|---|---|---|---|---|
| LOCAL (default) | yes | yes (unless `const`) | **no** (R2) | **no** |
| IMMUTABLE | yes | **no** (R6, E7009) | a static address by copy; a borrow only as a capture into an extent | yes |
| SHARED | through atomics or a guard | the same, also through `*const` (interior mutability, §3.4) | a static address by copy; owners (`Shared(T)`) by move or clone; a local place by reference into an extent | yes |
| TRANSFERABLE (owned) | by its owner, through borrows | the same | by `@move` only (R3) | **no** |
| plain value | yes | yes | by copy | each thread has its own copy |

**R6: immutability is transitive, and here is the mechanism (C2.5).**
`const` is shallow in Mlx today: a pointer field read through
`*const Self` is writable (§1.4). For class-qualified data that would
let two threads write through a `Frozen` or a `Shared`. The pointee of
a qualified pointer holds no LOCAL address (E7011), so only three kinds
of address can be found behind one, and each is settled:

- an `@immutable(P)` field is read-only already;
- a `@shared(P)` field stays what it is: synchronized (R7);
- **an `@owned(P)` in a place (a field, a tuple's part, an element, what
  an address points at) read through a path that is `const` at any step
  (a `const` binding, a `*const`, an `@immutable` address) yields P's
  `const` form; through an `@immutable` step, P's `@immutable` form.**
  (A binding whose own type is `@owned(P)` is the owner itself: `const
  p = @move(q)` does not make its pointee `const`.) A write through the result is **E7009**, and it
  does not coerce back to P (E7010). Sema decides it where root r1
  (§4.3) is made, from the constness of the path it already tracks for
  assignments.

So `fn poke(self: *const Self) -> *u64 { return self.*.p }` with
`p: @owned(*u64)` does not type (E4001: `*const u64` is not `*u64`),
whatever `unsafe` minted `p`. `Box.get` returns `*const T` because the
rule gives it nothing else, not because its author chose so. A
`*Self` method is not callable through a `const` path (E4001 today,
§1.2), so `getMut` is out of reach there too.

### 3.4 `@shared` places

A **`@shared` place** is a global, local or field whose type is
`@shared(T)`.

1. **Non-copyable.** `@shared(T)` has copyability `explicit_nocopy`, so
   an aggregate containing one cannot be copied. Reading the place as a
   value, assigning it, or copying an aggregate that holds it is
   **E7007**, whose message names the place (CP5).
2. **Access.** `&place` gives `@shared(*T)` (for a field of an aggregate
   place, the same, whatever the constness of the path). The atomics
   take it. A guard gives a borrow of the data. Nothing else reads or
   writes it outside `unsafe`. As built (step 16): what a `@shared(*T)`
   points at is a place again (`p.*` is used as a place is, so
   `&p.*.field` is a `@shared(*F)`), and so is an element of an array
   place and one reached through a `@shared([]T)`; the place stays a
   place only right after the `&` of an address, everywhere else it is
   read (E7007) and goes on as its content.
3. **Atomic writes need a writable or shared address (R1.7).** An
   atomic store, read-modify-write or compare-exchange takes `*T` or
   `@shared(*T)`. Through a `*const T` that is not shared it is
   **E7007**. Today the check compares pointee types only (probes
   `p_atomconst`, `p_atomglobal`), so the rule lands as **W7005**. It
   is an error in every program in the safe-thread regime (the gate of
   §4.2), and for all programs when `tools/check_copies.sh` counts none
   in the tree. With it:
   - a `const` binding cannot be written by an atomic (`&c` is
     `*const`), so a task may read it by reference (§5.5 row 7); no
     special case for threaded programs is needed (round 1's CP20);
   - an atomic write to a module `var` goes through `&g` as `*T`, a
     mutable address, which R5 already counts as a write of `g` (§4.8);
   - `const m = Mutex...` is still locked: `lock(self: *const Self)`
     does its compare-exchange on `&self.state`, a `@shared(*u32)`.
4. **Placement.** A module `const` is in read-only pages, so a module
   `const` whose type holds a `@shared` place is **E7011** ("declare it
   `var`").
5. **Contents.** A `@shared(T)` holds no LOCAL address, at depth
   (**E7011**).
   **A local `const` of a type that holds a
   `@shared` place is a place** (G2's F9, decided and built): it lies in
   the frame, its reads are loads, and it is never folded into its
   initializer or kept as a constant. K5's diagnostic tells the user to
   write such a `const` (fixtures `const_shared_local_runtime`,
   `e7007_const_shared_local_read`).
6. **Module-level values.** A module-level binding of a class-qualified
   non-copyable type must be of class `shared` (**E7011** for an owner:
   V4), and it is never moved, reassigned or deinitialized (**E6008**;
   as built, the ownership walk says it, `refuseModuleValue`, of the
   module's own value and of an imported one, `e6008_module_value`; a
   field or an element of such a binding that is assigned anew is not
   refused, which this text does not decide).
   Borrows anchored at it therefore never dangle, and no whole-program
   analysis is needed for them.
7. **Initializing one.** A module-level `var` takes a literal today; a
   call is E9001 (§1.3), and a literal of a sealed type is E7013 outside
   its module, so round 1's global `Mutex` could not be written at all.
   L3 lowers a module-level initializer that is a call of a function
   whose body is one `return` of a literal over its arguments (the shape
   the inliner already expands from the AST, `ir/inline.mlx:110-153`):
   lowering expands the call and materializes the literal as the
   global's bytes (`globalIndexFor`, `ir/lower.mlx:594`). The `init`
   of `Mutex`, `Atomic`, `Once`, `Lazy` and the like has that shape (IF
   5.3). Anything else stays E9001. As built (step 16): the arguments
   are integers and bools known at compile time; since the join of step
   19 also floats, null, struct and array literals and calls of this
   form, whose bytes are written once and copied where the literal names
   the parameter, plainly or as `@move(value)` (`Mutex(Queue,
   1).init(Queue.{ ... })`, IF 2.1, was E9001 for both reasons); a field
   or an element of the literal may itself be made by such a call; a literal that
   holds an address (a string, a function, another global's address) is
   E9001 too, because an address word of a variable is written at
   program start from the expression as the variable's module reads it,
   and this one is the function's; and it is a `var`'s rule: a
   module-level `const` made by a call is left as it was (no storage),
   since giving it an image would change programs that compile ((Ic)).
   A value whose `init` allocates and
   can fail (`Channel`, `Shared`) lives at module level in a `Lazy`:
   `var lines = Lazy(Channel(Line)).init()`, and
   `try lines.tryGet(|| { return Channel(Line).init(std.mem.shared, 64) })`
   gives a static `@immutable(*const Channel(Line))` (IF 5.3).
8. **Moving** a local value that holds `@shared` places is allowed when
   nothing borrows it: a mutex captured by reference by tasks is
   borrowed for the extent, so moving it in the scope body is E6008
   (CP3).

### 3.5 Atomics on classes

- **Operands:** §3.4 (3).
- **Owned words (CP6).** On a type that contains an `@owned` word
  (`@owned(*T)`, `?@owned(*T)`), `@atomicRmw(T, p, xchg, @move(v),
  order)` is the only operation: it consumes the new owner and returns
  the old one. `@atomicLoad`, `@atomicStore` and both compare-exchanges
  are **E7007**: a load or the `(bool, T)` of a compare-exchange would
  copy the owner, and a store would drop the old owner without its
  `deinit`. `std.sync.AtomicOwner(T)` wraps it (IF 5.3).
- **Borrows** are refused as the value of an atomic store, exchange or
  compare-exchange (**E6007**): sema sees the argument directly.
- The happens-before edges are the runtime's (IF 2.3). The compiler
  inserts no fence for classes.

### 3.6 Conversions

| From → to | How | Checked |
|---|---|---|
| LOCAL → IMMUTABLE | (a) **string literals** and the addresses of **module-level `const`s** coerce implicitly: they are constant data, static. (As built, step 16: also a slice of a constant table, an imported module's constant, and where an optional of the address is taken. A constant that is no table is a value made where it is used, and `&LIMIT` the address of a copy in the frame or the arena; one that is lifted therefore gets an image of its own, and one whose value only the run makes is refused, E7010.) The address of a *local* aggregate literal does not: it is a fresh frame or arena value per evaluation (§1.4), LOCAL like any local's; (b) `std.sync.freeze(T, allocator, @move(x))` or `Frozen(T).fromBox(@move(box))` gives a `Frozen(T)` owner, whose `get()` is a borrow; (c) `frozen.forever()` gives a static `@immutable(*const T)`, never freed; (d) `std.sync.freezeCopy(T, allocator, slice)` copies plain data into a `FrozenSlice(T)`. Every allocator here is a `SharedAllocator`: an arena's `Allocator` does not coerce to it, so an "immutable" copy cannot die with a task's arena | any other route: E7010 |
| IMMUTABLE → LOCAL read-only view | implicit: `@immutable([]const T)` → `[]const T`; the result is LOCAL and keeps the extent of its source | — |
| IMMUTABLE → writable | never; copy it | E7009 / E7010 |
| LOCAL → TRANSFERABLE | allocate an owner and copy in (`Box.init(allocator, value)`), or assert uniqueness of raw memory in `unsafe` | E7010 outside unsafe (E7004 for the cast) |
| TRANSFERABLE → another thread | `@move` into a task or thread capture, a channel, or a result | E6001 on later use; E6008 while borrowed |
| plain / TRANSFERABLE → SHARED | move into a shared owner: `Mutex(T, n).init(@move(v))`, `Shared(T).init(...)`, or `var g: @shared(u64) = 0` | E7011 if T holds a LOCAL address |
| SHARED → TRANSFERABLE | `mutex.into()` consumes the mutex (only when nothing borrows it) | E6001 / E6008 |
| SHARED place → value | `@atomicLoad(T, &s.f, order)`, or `var g = m.lock()` and `g.data().*.f` | E7007 for anything else |

`store.isCoercible` (`sema/types/store.mlx:777-834`) gains exactly these
rules. `*T` → `*const T` stays. When only the class differs, sema
reports E7010, not E4001, so the message can name the route.

### 3.7 What is checked where

**In sema**, inside the existing passes (`driver/pipeline.mlx:219-252`),
in every program:

1. `parser`: class constructors, markers and block types in
   `parser/type.mlx` (next to `parseNoCopy` `:247`, dispatch `:344`);
   `unsafe fn`; `blocking(K) fn`.
2. `resolve`: `types/resolve.mlx:301` (the `nocopy_type` case) gets the
   constructors and markers; E7011's depth check.
3. **`unsafe` in sema.** The token scan (`unsafe_boundary.mlx:15`)
   stays for what needs no type: it gains `@alignCast`, `@spawnThread`
   and `@arenaSwitch` (L1), and records the byte range of every
   `unsafe { }` of the module. Everything that needs a type asks
   `unsafe_boundary.insideUnsafe(source, offset)` (or `tokenInside`),
   which searches these ranges: sema where it types, the class rules,
   the walks over a typed body, and the lowering. *(Corrected when steps
   14 to 17 were joined. The text said "a bit of sema's scope, no token
   ranges are recorded"; step 14 built the bit, step 15 the ranges, and
   step 16 a third answer from the tokens. The ranges are the one answer
   now: they need no scope, so a generic function's body and the
   lowering have them too.)*
4. `declarations` (`declarations.mlx:384-600`): E7011.
5. Function bodies (`sema/functions.mlx:64`, `control_flow.mlx:260`,
   `declarations.mlx:1262`): L0's copy rule, drop rule and move states
   (§4.2); `@bitCast` and union members (§4.7); E7009 and R6's rule;
   E7007; E7010; E7013 and the tables T2, T3; blocks, kinds,
   captures and extents (new `sema/blocks.mlx`); borrows (new
   `sema/borrows.mlx`): E6007, E6008; R2 on captures, results and items
   (E7006); E7015's scope form.
6. A call of an `unsafe fn`, of a T2 function, or through an
   `unsafe fn` type, outside unsafe: E7004.

**In `ir/thread_check.mlx`** (whole program), run inside
`optimize.runPasses` when `whole`, right after `escape`'s solve and
before its move (`optimize.mlx:116-117`). It runs only when the program
uses a class-qualified type or a block literal, and each part only when
its subject exists (IF 9.9):

| Part | Runs when | Reports |
|---|---|---|
| borrow arguments | a call has an argument sema marked as a borrow | E6007 (§4.3 "Calls") |
| reach from thread entries, with the write sets | the safe-thread regime | E7008 (§4.8), E7012, E7015's thread-entry form; W6002 and W7005 as errors (§4.2) |
| blocking kinds and lock levels | a guard binding exists, or the safe-thread regime | E7016, E7017, E7018 (§5.10) |

`lir.setSource` (`lir.mlx:423`) gives every instruction its module and
offset, so the diagnostics point at source; lowering sets an "in
`unsafe`" mark on the instructions of `unsafe` blocks, which is all
`thread_check` needs for E7012, the closure's globals and declared
functions' waits.

**At run time:** join, cancellation and the scope protocol; drop flags
(existing); the tag check of a tagged union that holds an address, in
the safe-thread regime (§4.7); the checks of IF 7's second table; under
`MLX_THREAD_CHECK=1` (IF 7): each thread's arena range registered for
crash reports, poisoned per-task resets, the heap's per-thread
quarantine (O2), and, **on Linux only**, frozen objects' pages
read-only (a brixOS mapping has no protection of its own).

### 3.8 Diagnostics

The codes, their texts and their owners are IF 7. New in this design:
E4016, E6007-E6009, E7006-E7013, E7015-E7018, W6002, W7001,
W7004, W7005; extended: E6001, E6002, E7004. E7014 and W7003 of round 1
are retired. Round 3 adds no code: its refusals are new texts of E6001,
E6002, E6007, E7004, E7009, E7011 and E7013.

### 3.9 Spec and docs pages

**spec:** `spec/00-language/threads.xml` (new): classes and extents,
R1-R8, the deadlock rules, the conversions, the boundaries, the tables
T1-T4. `ownership.xml`: the copy rule made exhaustive and the move
states per path (L0); owned pointers, borrows, anchors. `types.xml`:
class constructors, `@local`, `@sealed`, block types, `unsafe fn`
types. `grammar.ebnf`: §5.1. `unsafe.xml` `<RequiredFor>`: raw thread
builtins, `unsafe fn` calls, class casts, `@alignCast`, `@bitCast` of
address-bearing and non-copyable types, and the union rules of §4.7
(the page already requires `unsafe` for an inactive member's read; the
compiler has not enforced it). `aggregates.xml`: a tagged union's
member read is checked against its tag. `atomics-tls.xml`: the TLS ABI (§6.4), closing
`SPEC_CONFLICTS.md:59-68`; `@arena`, `@arenaSwitch`, `@pause`,
`@cycles`; atomic writes and constness; owned words.
`modules.xml`: the module-level initializer through `init`.
`memory-model.xml` `<UndefinedBehavior>`: "data race (impossible in
code outside unsafe, raw threads and foreign calls, relative to the
trusted base and to the six named holes)". `control-flow.xml`,
`errors.xml`, `aggregates.xml`: mark the error and payload captures,
`catch`, default field values and anonymous literals as not
implemented. `spec/02-compiler/diagnostics/codes.xml` plus the `Code`
enum. `pipeline.xml`: the thread-check step. `lir.xml`: `tls_address`,
`pause`, `cycles`, the guard markers. `spec/04-stdlib/task.xml`
(std.task, std.sync, std.thread) from IF 5, replacing the unspecified
`thread.xml` (`SPEC_CONFLICTS.md:70-77`).

**docs:** `docs/guide/13-threads.md` (new), `docs/guide/11-diagnostics.md`
(rows), `docs/reference/memory-and-concurrency.md`,
`docs/internals/compiler-pipeline.md`.

---

## 4. Part 2: ownership, borrows and globals

### 4.1 What Mlx gives today, and where it falls short of its spec

- **Non-copyable values and `@move`.** `@move` marks the binding Moved;
  a later use in the text is E6001; a conditional move keeps a runtime
  drop flag (`lower.mlx:1925` `setBindingDropFlag`).
- **Value semantics.** Plain data copies, so sending it is copying it. A
  slice copies `(pointer, length)`, so its class is its pointer's.
- **Escape analysis** knows, for every parameter, whether what it points
  to leaves the call (`escape.mlx:1-36`). It is sound by construction:
  the frame placement it drives would crash otherwise.
- **Gap 1, aliases.** Addresses taken before a move stay usable (probe
  `alias.mlx`). R4 closes it for class-qualified types.
- **Gap 2, copies.** `ownership.xml:47` forbids copying a non-copyable
  value "through assignment, argument passing by value, tuple
  construction, return-by-value from a borrowed source, aggregate
  duplication, or implicit temporary duplication". The compiler checks a
  declaration's identifier or field initializer and a `return`
  (`control_flow.mlx:79-82, 132`; `declarations.mlx:1996-1999`) and
  nothing else (§1.2): not `o.?` (§1.3), not a by-value receiver, not a
  `for` over elements (§1.4).
- **Gap 3, paths.** `ownership.xml:55` makes "moving a Moved source" a
  compile error. The state is one field per binding in text order
  (§1.3), so a loop moves one value many times, and a conditional
  reinitialization hides a moved value.
- **Gap 4, drops.** `ownership.xml:69` says a value of an opted-in type
  "is deinitialized exactly once". Today an explicit `x.deinit()` is an
  ordinary call, so the automatic one follows it; a result that is not
  bound is never deinitialized; an assignment over a live value forgets
  it; a `try` after a moved argument loses it; a `defer` runs on a value
  moved after it (§1.4).

With threads, a copy or a second drop is two owners of one heap block on
two threads, or a lock released under its holder; a drop that never
runs is a lock held for ever. Every transfer rule here assumes owners
are unique and dropped once (I1), so L0 closes gaps 2 to 4 before
anything else.

### 4.2 R3: transfer, the copy rule, the drop rule and the move states (step L0)

**R3.** A transferable value crosses by `@move`. A non-copyable value
used in a task or thread literal is captured by move (§5.5).

**The copy rule.** An expression of a non-copyable type may be used as a
*value* only as:

- `@move(binding)`, also as a receiver: `@move(m).into()` (L0 makes the
  method sugar evaluate a moved receiver once; today it is E6001 by a
  double visit, and the form that works is `Type.into(@move(m))`,
  §1.4);
- a receiver taken by pointer (`x.f()` with `self: *Self` or
  `*const Self`), where `x` is a place, not a fresh value;
- the operand of `&` (an address of it or of a part of it);
- a fresh value (a literal, a call result) consumed where it is made
  (the drop rule, 1);
- the operand of `try` (which moves the payload out).

Everything else is **E6002**: a binding, a field, `p.*`, `a[i]` or
`o.?` passed by value, assigned, put into a literal or a tuple, or
bound; **a by-value receiver without `@move`** (`o.consume()` with
`self: Self`); **a `for o in xs` over non-copyable elements** (it binds
each by value: write `for *o in xs`, which binds by pointer today,
§1.4). A field of a copyable type (`o.data: u64`) is read as usual. In
generic code the rule applies per instance, and the error names the
instantiation chain. **As built (G2's G4, both ways).** Way
(a), the lift: every compile that holds the raw boundary (every one but
`--raw-boundary=count`) reads the body of each instance of a generic
function, and of each method of an instance of a generic type, with the
instance's types after its lowering (`functions.analyzeGenericInstance`,
`analyzeLateInstance`): the move states, the copy and drop rules and
R4's walk. An instance a class-qualified type takes part in is read
before its first call that may pass a borrow, in every compile. The
error stands at the body's line, once however many instances it is true
of; it does not name the instantiation chain. Way (b), for the compile
that does not read a body: `sayUnread` in `ir/lower.mlx` warns
MLX-W6002, rule `generic`, at each function `isGeneric` names (a
`comptime` type, a `comptime` value, an `anytype` parameter) an instance
of which handles a value of a non-copyable type. Fixtures
`e6001_generic_double_move`, `e6002_generic_copy`,
`generic_plain_instance_runtime`, `w6002_generic_body`,
`w6002_generic_unread`; `probes/g2/today/generic_*` and
`comptime_value_double_move` are refused.

**The drop rule (new in round 3).** It applies to types with an
automatic drop: non-copyable types that declare `deinit`, and
aggregates that hold one by value. Each line closes one probe of §1.4,
and none adds code:

1. **A fresh value is consumed where it is made.** A call result or a
   literal of such a type initializes a binding, is passed by value, is
   returned, or is a member of a literal that is; an `E!T` with such a
   `T` is the operand of `try` (or is returned). `_ = f()`, a bare
   `f()`, `f().method()`, `@discardError(f())` and binding the error
   union without `try` are **E6002** ("the result of `lock` has a
   `deinit`: bind it"). So a guard is never discarded: `_ = m.lock()`,
   which held the lock for ever with no binding, does not compile.
2. **An explicit `deinit` is a move.** `x.deinit()` is allowed
   - on a whole local binding or by-value parameter `x`: it needs state
     *initialized* and gives *moved*, and the drop flag is cleared, so
     the automatic drop does not run again and a later use of `x` is
     E6001. Like every move it is refused in a `defer` body, in a
     `@Block`, and in a loop for a binding declared outside it;
   - on a direct field of `self` inside the type's own `deinit`
     (`self.*.items.deinit()`), because no `deinit` runs for a field by
     itself (§1.2). The field counts as a binding of that function, so
     a second call on it is E6001;
   - inside `unsafe` (a sealed container that drops its elements in
     `clear`).

   Anything else is **E6002**: through a pointer (`p.*.deinit()`,
   `(&x).deinit()`), on a field outside the type's `deinit`, on a
   module-level value, **and every other way to name the method**:
   `Owner.deinit(&o)` and `const f = Owner.deinit` compile today and
   drop one value three times (probe `lang3/p_deinitname`). The call is allowed on a sealed type from
   outside its home, although `deinit` is not `pub`: it is the drop the
   compiler would insert, made early.
3. **Assignment needs an empty target.** `o = value` on a whole binding
   of such a type needs state *moved* (or never initialized). Over
   *initialized* or *maybe* it is **E6002** ("`o` still holds a value:
   call `o.deinit()` or move it first"). The compiler inserts no drop
   of its own there: a hidden `deinit` would add code to programs that
   exist, and `@move` "invokes no user code" (`ownership.xml:73`).
4. **`try` does not lose a value.** In an argument list or a literal,
   no `try` stands after an argument that is `@move(...)` or a fresh
   value with a drop (**E6001**: "`o` would be lost if this `try`
   returns; bind the fallible value first").
5. **`defer` sees the same states.** A `defer` or `errdefer` body may
   not move a binding declared outside it (it runs on several exits),
   and a binding its body *uses* may not be moved after the `defer`
   statement in that scope (**E6001**: "`o` is used by a `defer` that
   runs after this move").

`@bitCast` from or to a non-copyable or class-qualified type needs
`unsafe` (E7004; the "inside `unsafe`" answer of §3.7). As built: for a
class-qualified type, or one that holds a pointer to such a type, an
error in every program (`classes.cast`, with `@alignCast` too, which
drops a class as it drops `const`; `e7004_class_cast`,
`e7004_class_cast_generic`); for another non-copyable type W6002 until
the tree counts none, and only one of the two codes at a place.

**The move states (R1.4).** Sema carries, for every non-copyable local
and by-value parameter, a state per program point: *initialized*,
*moved* (also: never initialized), or *maybe* (moved on some path).
Mlx's control flow is structured, so a walk of the body suffices:

- `@move(b)` and `b.deinit()` need *initialized* and give *moved*. A
  use needs *initialized*. On *moved*: "use of moved value"; on *maybe*:
  "`b` is moved on one path only".
- Assigning a fresh value to the whole binding needs *moved* (the drop
  rule, 3) and gives *initialized* (and no longer prints a diagnostic,
  §1.3).
- **Branch points:** `if`, `else`, `match`, and **the right operand of
  `&&` and `||`**. Each arm starts from the state before; the state
  after is the merge of the arms that fall through (an arm that ends in
  `return`, `break` or `continue` does not; the skipped right operand
  of `&&` is the state before it). Equal states merge to themselves,
  different ones to *maybe*. So a move in both arms, or in an arm that
  returns, is accepted (it is refused today), and a reinitialization in
  one arm leaves *maybe*.
- **Loops.** The state at the loop's head is the merge of the entry
  state and the states at every back-edge (the end of the body, each
  `continue`); with three states that is settled by a second walk of
  the body when the first one's back-edge states differ from the entry.
  At a back-edge a binding declared outside the loop that entered
  *initialized* must arrive *initialized*: otherwise **E6001** at its
  move, "`o` is moved inside a loop: the next iteration would move it
  again". A path that moves and then leaves the loop, or reinitializes
  before the back-edge, is accepted. **After the loop** the state is
  the merge of the head state and the states at each `break`. So a
  binding that enters *moved* and is assigned in the body is *maybe* at
  the head on the second walk, and the assignment is E6002 by the drop
  rule (round 2's after-loop state called it *moved* and lost three
  values of four, probe `p_looppost`); the loop is written with the
  binding declared inside it, or with `o.deinit()` before the
  assignment and an initialized `o` before the loop.
- Block literals: §5.5.
- A binding that is *maybe* at its scope's end is dropped by its
  runtime flag, as today.

This is ordinary definite-assignment analysis over the AST, about 350
lines in `sema/control_flow.mlx` and `declarations.mlx` for the copy
rule and the states (they replace `markMoved`'s single field,
`symbol.mlx:84-90`), and about 150 more for the drop rule and the
`unsafe` bit.

**Staging, and what it costs the tree.** For the types that exist today
every new refusal of L0 lands as **W6002** (same texts), so the tree can
be fixed site by site. Those types are not rare: `std.ArrayList(T)` is
one (322 uses, §1.3). What is known before the check exists: about 110
explicit `deinit` calls on the std containers (§1.4), of which the 44
`defer list.deinit()` are deleted (the automatic drop does it; today
`clearAndFree` runs twice) and the calls on fields outside a `deinit`
become `clearAndFree()`, the ordinary method `deinit` calls. The copies,
discarded results and assignments are counted by the compiler when L0
lands (`tools/check_copies.sh` builds every program in `build.mlx` and
counts W6002 and W7005).

- For class-qualified types (new in L3, block types included) the rules
  are **errors from the first day**: there is no tree to migrate, and
  `keep(box); keep(box)` never makes two owners (R1.7).
- **In a program in the safe-thread regime W6002 and W7005 are
  errors**: sema marks a function that got one, lowering carries the
  mark, and `thread_check` refuses the program when a marked function
  is reachable ("this program runs tasks: W6002 at `path:line` is an
  error"). So a program adopts tasks when *it* is clean, std's
  thread-reachable code is clean before L6, and L6 does not wait for
  the whole tree (round 2 required W6002 at zero everywhere).
- When `check_copies.sh` reports zero they become E6002 and E6001 for
  every program.

Programs that build without W6002 keep their code byte for byte; the
rules add no code.

### 4.3 R4: borrows

R4 applies to borrows, and borrows exist only for class-qualified types
and block parameters (§4.4). The first version keeps borrows
**second-class in the simplest way: a borrow is bound where it is
declared and is never assigned** (V2). That makes "is this binding a
borrow" a fact known at its declaration, which a single pass over the
text checks soundly, loops included.

**(a) Roots.** Each root has *anchors*, the bindings whose scope bounds
it.

| Root | Anchor |
|---|---|
| r1. An `@owned(P)` value read as an address (a field or a binding of type `@owned(P)`, used as P) | the binding that owns it (through a parameter: the parameter) |
| r2. `&x`, `&x.f`, `&x[i]`, `x[a..b]` for a local or a parameter `x` whose type is class-qualified and non-copyable; a **parameter, or a part of one reached without a pointer, of address type whose pointee type is class-qualified** (`self: *const Self` of an owner, `l: *const owned.List(T)`, the `f` of a by-value `ctx: struct { f: *const Frozen(X) }`): the callee does not know what its caller passed; and **any other value of an *unqualified* address type whose pointee type is class-qualified, wherever it is read** (a field, an element, a call's result), except `&` of a module-level value (C2.3) | `x`; the parameter; the binding it is read through |
| r3. The same for a local place whose type is `@shared` or of class `immutable` (a local, a by-value parameter, a part of one) | the binding |
| r4. A block parameter of address type, and the parameter of a scope literal | the literal |
| r5. A by-reference capture inside a task literal (§5.5) | the captured binding, for the extent |
| r6. `&b`, `&b.f`, `&b[i]`, `b[a..]` of a **borrow binding** `b` (R1.6) | `b`'s anchors |
| r7. Any value of a `@local` type (a `Guard`, a `Handle`, a `Thread`, a `Turns`) | the binding that holds it, and the anchors of what it was made from |

The address of a module-level shared value is static, not a borrow: such
a value never moves (§3.4 (6)). What is made from it (`m.lock()`) is a
`@local` value and so a borrow by r7. The last clause of r2 is typed,
not traced: a `*const Frozen(X)` or a `*const Mutex(T, 1)` is a borrow
whenever it is read back from a field or returned by a call, because
the function that reads it cannot know whether a caller's borrow was
put there (the address of a borrow binding is itself a borrow, r6, and
a callee reads through it). The price is V8: `&globalMutex` may be
stored in a field, but what is read back from the field is a borrow
again and is not stored a second time outside `unsafe`.

**Derived borrows** carry the anchors of what they are made from:

- field addresses, indexing, slicing, pointer arithmetic, casts outside
  `unsafe` (a cast inside `unsafe` makes a static value);
- **any address loaded through a borrow** (V8: also a class-qualified
  one, although kept storage holds only static ones, I3; a load through
  a block parameter or through the address of a borrow binding can read
  a borrow, and the first version does not tell the cases apart);
- any value built from a borrow (G2's G6, decided and built): an
  aggregate, a tuple, an optional, an error union or a union, whether by
  a literal or by a coercion; and a part taken from such a value (a field
  or an element read by value, a union or optional payload, what `.?` or
  `try` gives) is a borrow of the same anchors (fixtures
  `e6008_union_from_borrow`, `e6007_part_of_borrow`,
  `union_from_borrow_scoped_runtime`);
- **the result of a call that received a borrow argument**, decided by
  the result's type alone. An *owner* is a non-copyable class-qualified
  type of class `immutable`, `shared` or `transferable`. The result is
  a borrow when its type
  1. is `@local` (`m.lock()`, a `Guard`; `s.spawn(...)`, a `Handle`);
     or
  2. contains an address and is not an owner (`box.get()`, a
     `*const T`; `list.items()`; `frozen.get()`); or
  3. **is an owner that can hold the argument (C2.3):** the result's
     type holds, at any depth (fields, elements, payloads, and the
     pointees of its qualified pointers), an address type **of the same
     class** (`@immutable` or `@shared`) as an address type of the
     borrow argument. The argument's address types are its own type
     and those of its by-value parts, not what lies behind its
     pointers. The test is by class, not by pointee, because a callee
     derives other pointees without a cast (`&v[0]` of an
     `@immutable([]const u8)` is an `@immutable(*const u8)`), but
     never another class (E7010).

  So `frozen.clone()` and `Box.init(allocator, 5)` give owners (the
  argument `&frozen` is an unqualified address, and an owner holds no
  LOCAL address at all, E7011), while
  `Mutex(@shared(*u64), 1).init(&hits)` and
  `Mutex(@immutable([]const u8), 1).init(data.get())` give **borrow
  bindings**: owners by type, but bound where they are declared, not
  moved, returned or sent. No signature needs an annotation. The rule
  errs to the safe side: a function that takes an `@immutable` borrow
  and returns an owner holding an unrelated static `@immutable` address
  gets a borrow binding too (inside `unsafe` a cast makes it static).

  *Why that is sound.* A callee can put a caller's address into an
  owner it returns in two ways only. (i) From a parameter it does not
  see as a borrow: a class-qualified address with a plain pointee
  (`value: @shared(*u64)` in `Mutex.init`), or a by-value aggregate of
  such. Then the result's type holds an address of that class (the
  parameter's own, or one derived from it), and clause 3 makes the
  result a borrow in the caller. (ii) From an address it
  read through a pointer. A pointer through which a class-qualified
  address can be loaded has a class-qualified pointee, so it is a
  borrow in the callee (r2, both clauses), what is loaded through it is
  a borrow (V8), an owner literal takes no borrow ((c)), a call that is
  given it returns a borrow by clause 3, and **an owner that is a
  borrow is not returned** ((c), E6007). Besides these an owner comes
  from static values, from `@move` of a binding, or from `unsafe`. No
  copy exists after L0, and `@move` cannot take `p.*`.

**(b) Where a borrow may live.**

- (G2's G1, decided and built.) A borrow that is the operand of a `for`
  is held by a borrow binding the statement declares, without a name, in
  scope for the body; the item and pointer captures are borrow bindings
  with it as their parent. A pointer capture (`for *x in o`) of a place
  that is no borrow is `&` of that place's element (r2 or r3 by the
  place's type, r6 of a borrow binding), held the same way. A borrow in
  the condition of an `if` or a `while`, or in the subject of a `match`,
  ends with the condition: Mlx has no payload captures, and the sentence
  G2 proposed for them (the subject held for the branch that binds the
  captures, not for an `else`) is to be built with them, should they
  come (fixtures `e6008_for_operand_changed`,
  `statement_head_view_runtime`);
- in the local **declared with it** as its initializer (`const v =
  list.items()`, `var g = m.lock()`, `const pair = Pair.{ .x = v, .n =
  1 }`): a *borrow binding*, of any type, whose declaring block is
  inside the scope of every anchor. Its *parents* are the anchors and
  borrow bindings its initializer was made from;
- as an argument to a parameter that does not keep it ("Calls" below);
  a non-copyable borrow (a `Guard`) is passed by value with `@move`;
- as a capture of a sequential literal, or of a task literal into its
  extent (§5.5);
- as the result of a function, when every anchor is one of the
  function's own parameters **and the result's type is not an owner**
  (`fn items(self: *const Self) -> []const T`): the caller treats the
  result as derived from its arguments (clauses 1 and 2 above see every
  such type).
  (G2's F1, decided and built.) A borrow made from a by-value
  parameter's own storage is, for this rule, a borrow of a local of the
  function and is no result (MLX-E6007, "a borrow of `b` cannot be
  returned: `b` is dropped when this function ends"): an address into the
  parameter's bytes or into what a non-copyable parameter owns, that is
  r1, the first clause of r2 or r3 applied to the parameter or to a part
  of it reached without a pointer or a slice, r7 for a parameter of a
  `@local` type, and what is derived from these. A borrow loaded through
  an address or a slice the parameter holds (the `f` of a by-value `ctx`,
  a part of a by-value `@immutable([]const u8)`) is the caller's and may
  be the result (fixtures `e6007_return_byvalue_param`,
  `borrow_return_through_byvalue_param_runtime`)

**(c) Where a borrow may not go** (**E6007**): the right side of any
assignment (`x = v`, `a[i] = s.spawn { ... }`, `g.data().*.name =
h.name`: "a borrow is bound where it is declared"); a global; a channel;
a shared place, also through atomics (§3.5); a task or thread context
except as §5.5 allows; a result whose anchors are not parameters; **a
result of owner type** ("an owner built around a borrow stays in the
function that built it", V2); a parameter that keeps it; and **the
fields of an owner literal** (an owner is never built from a borrow).

**(d) Anchors stand still.** While a borrow binding of anchor `o` is in
scope (lexically), `o` may not be moved (an explicit `o.deinit()` is a
move, §4.2), frozen, sent or reassigned (**E6008**). The address of the
moved-from binding is itself a borrow (r2), so no pointer to moved-from
storage outlives the move (the `alias.mlx` case).

**(d′) A borrow freezes what it comes from.** Call the *ancestors* of a
borrow binding its parents, their parents, and so on up to the anchors.
A *mutable use* of a binding X (a `*Self` method, a field store,
passing it as a mutable pointer) **stands for a mutable use of every
ancestor of X** (R1.7). While a borrow binding B is in scope, no
ancestor of B is used mutably except through B itself or a binding
derived from B; anything else is **E6008**:

```mlx
const v = list.items()      // a borrow of `list` (an std.owned.List)
_ = list.append(x)          // E6008: `list` is changed while `v`, a view into it, is in use

const p = &list             // a borrow of `list`
const w = list.items()      // a const use of `list`: allowed beside `p`
_ = p.*.append(7)           // E6008: a mutable use through `p` stands for `list`, and `w` is in use

const q = box.getMut()      // parent: box
q.*.count += 1              // fine: through q itself
const n = q.*.names.items() // parent: q
q.*.names.clear()           // E6008: `q` is changed while `n` is in use
```

*(As built, step 19.)* **A value made by reading stands for itself
alone.** When a binding's initializer is a call that was given its
borrows only as `*const` addresses of owners, a mutable use of the
binding, or of what is made from it, is no use of those owners. Nothing
is written through such an address: an `@owned` address read through it
is a const view, an owner holds no plain address (E7011), and a `@shared`
place is written by atomics whoever reads it. Without it (d′) refused
what the typed layer is for: with a mutex and a condition in one struct,
`board.*.changed.wait(&guard)` gives `board` and a mutable borrow made
from `board` in one argument list, and the guards of two mutexes of one
struct could not both be written through. What stays refused: a move of
`board` while the guard is in scope, a change of the guard under a view
of its data, and a change of a value that a call made from a `*List`
(fixtures `borrow_reading_call_runtime`, `e6008_reading_call`).
**Unreviewed; the owner's to confirm.**

*(As built after G2's attack on the merged code.)* **An owner reached
through a plain value.** r2 asked of an address whether its pointee's
type is class-qualified. `const Context = struct { list: *List(u64) }` is
plain, so a parameter `context: *const Context` was no borrow, and
`wipe(context)` changed the list under `const v =
context.*.list.*.items()`. An address type from which a mutable address
of a non-copyable class-qualified value is reached, by value or through
plain addresses, counts for r2 as one whose pointee is class-qualified
(`borrow_types.reaches`; not through an address of a memory class, and
not through a type that is `@local` and `@sealed`). The tree has no
place it refuses (`tools/check_borrows.sh`). And a generic function's
`*const T` parameter counts as a mutable use when something behind it is
mutable (fixtures `e6008_plain_context`, `e6008_plain_context_generic`,
`borrow_plain_context_runtime`).

Borrows of one parent that are all used as `const` coexist. std types
whose methods must work while borrows of them are live (`Scope.spawn`,
`Mutex.lock`, `Channel.send`) take `*const Self` and keep their mutable
state in `@shared` places, so `const a = s.spawn { ... }; const b =
s.spawn { ... }` is fine. Two borrows of one owner, one of them
mutable, in one argument list or one literal are E6008 (`f(&o,
o.items())`), and so are a borrow of `o` and a move of `o`
(`f(o.view(), @move(o))`). (G2's G2, decided and built.) In one expression,
an operand whose value is a borrow of an owner `o`, and another operand
of the same expression that contains, at any depth, a mutable use or a
move of `o`, are MLX-E6008. The operands are the receiver and the
arguments of a call, the members of a literal, the indexed or sliced
value and its index or bounds, the operands of an operator and of an
atomic, and the target and the value of an assignment (`=` and the
compound ones; a target reached through a borrow of `o` is an operand
whose value is that borrow). An operand whose value is no borrow
(`list.items().length`, a `u64` loaded from a view) holds nothing for the
rest of the expression. *As built, one operand is judged less strictly
than the sentence as G2 wrote it:* a binding named as it stands, or the
address of one or of a part of it (`&list`, a parameter `list: *List`),
is the same value whatever changes there, so it stands beside a change
(`fill(list, grow(list))`) and only a move of the binding is refused
beside it; what reads through it after the change reads the changed
owner, which is what the program says (fixtures `e6008_operand_changed`,
`index_view_const_runtime`)

This is sound for local and parameter anchors: a class-qualified owner
is reachable only through borrows (r2), borrows are never kept (c), so
every path to the owner is one the function sees. Module-level anchors
never move (§3.4 (6)), so round 1's write-set rule for them is gone.

**Sequential literals.** The body of a `@Block` or `@Scope` literal is
code of the enclosing function, run during the call that receives it: a
captured name is the binding itself, so (d) and (d′) apply to uses
inside the body exactly as outside it (R1.5): a `@Block` that calls
`list.append` while `const v = list.items()` is in scope around the
call is E6008. The critic's K4 and G2's F3,
in the words that close both (proposed by G2's review; the step 17 head
start's spec text, `threads-l4` "Frozen", says its first half, "a
captured name is the binding itself, and its use counts as a borrow in
the argument list of that call"): "A sequential literal's use of any
captured name (a class-qualified binding, a borrow binding of pointer
type such as `const p = &list`, any other) is a borrow of that binding
in the argument list of the call that receives the literal, mutable
when the body uses it mutably; a mutable use stands for a mutable use of
every ancestor (d′), so the two-borrows rule compares ancestors, not
only owners." So `each(&list, |x| { list.append(...) })` (K4) and
`each(list.items(), |x| { p.*.append(...) })` with `const p = &list`
(F3, probe `53`) are both E6008 (fixtures `e6008_block_same_call` and
`e6008_block_same_call_ancestors`, `block_const_use_beside_view_runtime`).

**Calls.** Sema records, per call, which arguments are borrows, in a
side table keyed by **generic instance and AST node**: a generic
function's body is one set of nodes for all its instances, and whether
an argument is a borrow differs per instance (`T = Box(X)` or `u64`).
Lowering, which works per instance too, copies the marks to the LIR
call's argument slots (`lowerCallArguments`, `lower.mlx:5721`).
`thread_check`, after `escape`'s solve, refuses (**E6007**, naming where
the callee keeps it) a borrow argument whose parameter is kept
(`ESCAPES`) or **through which addresses are read and kept**
(`CONTENTS`: what is read through a borrow of an owner are the owner's
own addresses, and through a borrow binding further borrows), other
than through the result (a new flag `RETURNED`, set where `KIND_RETURN`
and `KIND_RETURN_SLICE` mark, `escape.mlx:829, 840`, tells "leaves only
through the result" from "stored"). Sema's own check inside the callee
(r2 makes such a parameter a borrow) catches the direct cases first;
the call check is what holds for generic code and indirect paths.
Details:

- **A store inside `unsafe` counts as a store.** Round 1 ignored every
  store in an `unsafe` range, which `Scope.parallel_for` broke (R1.2).
  Now the only exemptions are the **trusted parameters named in table
  T1** (`items` of `parallel_*`, `self` of `Scope.spawn`): std keeps
  them until the declared extent ends, and that is part of T1's audit.
- An indirect call counts as keeping its arguments, except a call of a
  block.
- **Inlining.** The inliner expands single-`return` functions from the
  AST (`ir/inline.mlx:110-153`), which would erase the call. A call
  with a borrow argument is inlined only when the callee's return
  expression holds no call and no store (as `items()` and `get()` are).

`escape.mlx` gains `RETURNED` and an accessor for the facts before
`move` runs (about 50 lines).

**As built (step 17), where it differs from the text above.**

- *The walk* is `sema/borrow_walk.mlx`. It reads a function's body once
  after it is typed and after the ownership walk (`sema/functions.mlx`,
  `analyzeBody`), in the order of the text, with the types and symbols
  typing noted for each node (`sema/ownership_table.mlx`); it tells
  `sema/borrows.mlx` what it meets, says what that refused, and marks the
  borrow arguments. A place has two answers: what `&place` borrows, and
  what an address read from the place borrows; the type of what is read
  decides last. `sema/borrow_types.mlx` keeps, a word a type, what a type
  is to the rules. A body in which no class-qualified type takes part is
  not walked, and in a program that forms no such type nothing is asked
  at all.
- *Generic bodies.* Sema does not type the body of a generic function;
  the lowering does, for each instance. For an instance a class-qualified
  type is met in (`ir/lower.mlx`, `classTypeMet`) sema types the body
  once more with the instance's bindings and walks it, before the
  lowering lowers it (`functions.analyzeGenericInstance`; the methods of
  a type that is made while lowering, `analyzeLateInstance`). The error
  is said once for a place, whatever number of instances it is true of,
  and the compile ends with exit status 10. So the class rules of step 16
  and the move states hold in these bodies too.
- *What the walk does not follow it refuses*: more than 128 owners and
  borrow bindings in scope at once, loops nested deeper than 32 (E6007 at
  the function's name, "split it"). `overflowed()` is never read as "no
  error".
- *`SharedAllocator` is never a borrow* (`thread_table.mlx`, T1). By its
  type it holds a `@shared(*anyopaque)`; followed like any address it
  would make every owner that keeps its allocator a borrow of the binding
  the allocator was read from. Only its home makes one, of static
  addresses. **The owner's to confirm.**
- *The marks.* `sema/borrows.mlx` keeps the marked arguments by module,
  instance word and argument node. The instance word is the lowering's
  number of a generic function's instance, or else the type whose method
  the body is (each instance of a generic type is a type of its own), or
  none: the lowering lowers a generic type's methods once a type
  instance without a function instance, so the function instance alone
  does not tell two `List(T).append` bodies apart. `noteBorrowArguments`
  (`ir/lower.mlx`) sets `lir.BorrowMark` on the call instruction it made,
  at the argument's place among the call's arguments (after the storage
  for the result, where the call passes one).
- *`RETURNED` is built as its inverse.* A second solve (`hold`,
  `ir/escape.mlx`) over the same roots marks what each function **keeps**
  of a value (`HELD`) and of what is read through it (`HELD_CONTENTS`),
  with every rule of the first solve but two: a return keeps nothing, and
  neither does a store or a copy into the storage a function is given for
  its result. Each mark remembers the instruction it began at (a store,
  or a call into code the compiler does not see), which is what MLX-E6007
  names. It runs only in a program that has a marked argument, before
  anything is moved, and leaves the first solve's flags as they were: a
  program without a class-qualified type is compiled as before, byte for
  byte ((Ic) holds by construction and by the check).
- *"Through which addresses are read and kept" is asked only where the
  callee cannot see the borrow* (`lir.MARK_CONTENTS`): for an argument
  whose type is no address of a class-qualified type (a `[]const u64`
  from `list.items()`, a plain struct that holds one). Where the argument
  is the address of a class-qualified value (`&list`, a `*Self`
  receiver), its parameter is a borrow in the callee by root r2 and the
  callee's own rules hold for what it reads through it; asked there too,
  the rule would refuse every method of an owner that hands its storage
  to its allocator (`std.shared.SharedAllocator` calls through function
  pointers, which keep what they are given), `list.append()` among them.
  **Unreviewed: this narrows the rule of the paragraph above and is the
  owner's to confirm.**
- *What a callee keeps is asked of addresses.* The second solve has the
  type store: a load whose type holds no address, and a slice
  parameter's length word, are not followed, so `count = v.length` and
  `last = v[0]` of a `[]const u64` are accepted; nor is a value of an
  aggregate type that holds none, the `ChannelError!u64` of
  `into.* = try channel.receive()` (step 19). A load from the
  function's own storage is followed whatever its type, so an address
  laundered through a local integer is still seen
  (`borrow_numbers_runtime`, `e6007_borrow_as_number`). A copy of memory
  carries the type of what it copies, so a struct of numbers read out of
  a job, and `std.mem.copy`, whose blocks are arrays of bytes, keep
  nothing either; what they were copied from is followed on by marks of
  its own (`HELD_PLAIN`, `HELD_POINTED`, `HELD_PUNNED` in `escape.mlx`),
  so that an address among the numbers, made one or read as one through a
  cast, is still seen (`borrow_plain_copies_runtime`,
  `e6007_plain_copies`).
- *A system call keeps nothing* (step 19). The solve took it for a call
  into code the compiler does not see, so every lock of a borrowed object
  was refused: `m.lock()` hands the address of its word to a futex. A
  system call is given numbers, and the kernel is done with the memory
  they name when it returns; the calls that do keep an address (a
  mapping, an upcall's handler) are T2 rows, called inside `unsafe`.
- *`WaitList.link` keeps nothing* (step 19; `thread_table.handsBack`,
  T1): the parking lot links a waiter's record into the object's list,
  with the address of both, and the wait takes the record out before it
  returns, whoever wins. Without the row a `Condition`, a `Channel` or a
  `Latch` could only be used at module level. **The owner's to confirm,
  with `SharedAllocator`'s row.**
- *T1's trusted parameters* (step 21): no row of its own for each. What
  std.task's functions store is gone when the scope, the loop or the wait
  has ended, so they stand beside `link` in `handsBack`, and a function
  that is given a scope and spawns on it keeps nothing
  (`task_scope_helper_runtime`).
- *Inlining.* `ir/inline.mlx` notes whether a candidate's return
  expression calls anything (`Candidate.holdsCall`; a builtin that only
  gives its operand another type, as `@ptrCast`, is no call). An
  assignment is no expression the inliner takes, so "no store" holds of
  every candidate.

- *What a mutable use is, and when it happens* (the review of steps 15 to
  17; `borrow_types.changesOrigin`, `borrows.givenBack`, `dropAll`). (d′)
  as written had four ways round it, each a use of freed memory in
  checked code: a value that holds the address
  (`grow(Ctx.{ .list = &list })`, a `*const Self` method of `Ctx`, a
  `*const *List`) was no mutable use; the drop of such a value was none;
  a `defer` was read where it stands, so `defer { l.*.clear() }` before
  `return l.*.items()` was accepted; and so was a `break` out of a loop
  whose block changes the list on its way out. All are E6008. A type that
  is both `@local` and `@sealed` is taken at its word (a `Guard`'s drop
  unlocks; it changes no view). The other way round, `f(@move(guard))`,
  the one way (b) leaves to pass a borrow that is not copied, was refused
  always: the moved binding counted as a second borrow of its owner
  (`e6008_change_by_value`, `e6008_given_back`, `borrow_guard_runtime`).
- *A borrow does not outlive a drop it was made through* (found at step
  19; `borrows.droppedAtEnd`). `returned` asked only whether the last
  anchors are parameters, so r7's first half ("the binding that holds
  it") was not held: `var g = m.*.lock()` and `return g.data()` was
  accepted when `m` is a parameter, and its caller wrote the guarded data
  without the lock (I5); a `break g.read()` out of a loop likewise; and
  `fn f(l: owned.List(u64)) -> []const u64 { return l.items() }` gave a
  view of the list the function had freed. By name (`g.deinit()` under a
  view) it was E6008 always. All are E6007 now, for every non-copyable
  binding the borrow was made through that is not moved on
  (`e6007_dropped_at_end`, `e6007_generic_body`).

**What R4 is the price of:** zero-copy transfer of heap data, freezing
without a copy, and locks that hand out direct access. Everything a task
makes in its arena is LOCAL anyway and cannot leave (R2).

### 4.4 Which types R4 applies to

Roots r1-r3 and r7 exist only for **class-qualified** types (§3.1), and
r4-r6 only for blocks and borrow bindings, which are new. No type that
exists today is class-qualified, so **R4 cannot refuse an existing
program**. A `Guard` is `@local` and `@sealed`: `g.data()` is a borrow
(CP11: `keep = g.data()` is an assignment of a borrow, E6007), and it is
LOCAL, so it cannot be sent (E7006). (G2's G5, decided and built.) For R4 and the
capture table a type is non-copyable when it is, or holds by value (a
field, an element, a payload, an optional's or error union's value), a
non-copyable type, whatever copyability the type store gives it
(`borrow_types.NONCOPY`). The type store calls an array, an optional and
an error union of a non-copyable type copyable, so `&boxes[0]` of a
`[2]owned.Box(u64)` would be no borrow by r2, and `var other = boxes`
would make second owners: the copy rule asks the same question for a
class-qualified type (MLX-E6002; fixtures
`e6008_owner_array_element_viewed`, `e6002_container_of_owners`,
`move_container_of_owners_runtime`, and with step 21
`owner_array_moved_into_task_runtime`).

R4 leaves `std.ArrayList` as it is: LOCAL (its `Allocator`), not
class-qualified, its 322 uses and 739 `.items()` calls untouched by the
borrow rules. (L0 does reach it, as the non-copyable type it is: §4.2.)
The transferable list is `std.owned.List(T)` (IF 5.3).

### 4.5 How a transferable value leaves the sender

The source binding becomes *moved*; its drop flag is cleared, so its
`deinit` does not run in the sender, and the destination takes the
obligation (`ownership.xml:71`). No borrow of it is live (R4 (d)), and
no pointer to its storage survives (r2). Round 1's zeroing of
moved-from owned words is dropped: no rule depended on it, and it was
one more thing to gate.

### 4.6 How arena memory travels: it does not

- **Arena addresses are LOCAL** (or borrows of task-local storage) and
  never cross (R2), which makes the per-task reset sound (§2.4).
- **Plain results travel by copy, with no copy at join.** A task block
  returning an aggregate uses the result-slot convention: the worker
  calls the block function with the job's result storage as the slot.
- **Owned heap blocks travel by moving the pointer.** `std.heap` is one
  process heap, so a block freed by the receiver goes back correctly.
- **Arena-shaped data travels as a `std.sync.Region`** (IF 5.3): values link
  by offsets, `alloc(T)` requires a plain `T`, and sending a region to
  another process unmaps the sender's view first (CP12).
- **A task's context** is copied by the primitive into the job (IF
  2.3); the spawner's arena is never read by the child except through
  captures into an extent, which I7 bounds.

### 4.7 R8: addresses from what is not an address (casts, unions, tables T2 and T3, the report)

§2.1 lists every source of an address value. This section is the ones
that make an address, or change its class or constness, from something
else. An **address-bearing** type holds, not through a pointer, a
pointer, a slice, a many-pointer, a function or block value, or a type
of table T3.

**Casts (step L1; all found compiling outside `unsafe`, §1.4).**

- `@ptrFromInt` and `@ptrCast` need `unsafe` today. **`@alignCast`
  joins them** in the token scan: it changes the pointee type and drops
  `const`, and the tree does not use it, so nothing migrates.
- **`@bitCast` needs `unsafe` when its source or its target type is
  address-bearing** (E7004, in sema, where the types are known; the
  non-copyable and class-qualified cases are L0's and L3's). No
  `@bitCast(` in the tree has such a target (§1.4); a source of that
  kind, if the check finds one, is wrapped, which changes no code.

**Unions (L1, L3).** A union overlays its members, so it is every cast
at once. Call a union an *address union* when a member is
address-bearing.

- **Untagged address unions are whole values in safe code.** Building
  one (`U.{ .m = x }`), copying it and passing it are safe; **every
  access of a member (a read, a store, `&u.m`) needs `unsafe`**
  (E7004). `unsafe.xml` has required that for an inactive member's
  read all along. The tree has about 35 untagged unions, nearly all in
  the C API mirrors that C code reads; their Mlx-side accesses are
  wrapped (same bytes).
- **Tagged address unions are read by value, under their tag.**
  `u.m`, `u.m.f` and `u.m[i]` as values are safe: lowering puts a
  marker `tag_check(u, m)` before the read, and the code generator
  emits it as a compare of the tag and a trap, **only in a program in
  the safe-thread regime**: `optimize` turns the markers into no-ops,
  before any other pass, right after it has decided that the program is
  outside the regime, so every such program keeps its bytes (the
  identity check of IF 9.9 holds this). Every other use of a member
  needs `unsafe` (E7004): **a store** (it does not set the tag today,
  §1.4; assign the whole value, `u = U.{ .m = x }`), **`&u.m`, a slice
  of a member, and a call with a pointer receiver on a member** (the
  address would outlive a change of the active member). The tree's
  tagged unions are all generated Wayland event types, read by value
  at 134 sites and never stored into or addressed (§1.4), so nothing
  migrates as far as grep can tell; a pointer-receiver call the check
  finds is fixed by binding the payload first (`const k = e.key`).
- **No class-qualified, sealed or non-copyable member** (E7011, §3.2):
  that closes the class cast (`union { a: []u8, b: @immutable([]const
  u8) }`), the forged sealed value (`union { bytes: [N]u8, s: Scope }`)
  and the duplicated owner (`Raw.{ .bytes = a.bytes }`).

Why the tag check is gated and not unconditional: it adds a compare to
programs that exist, and "single-threaded programs do not change" is
the rule the design works under (the plan's decision 5.1). Outside the regime there is no second thread to
harm; inside it, an inactive member's read traps instead of forging.

**Functions and types that std's `unsafe` code trusts.** R8 makes
`@ptrFromInt` `unsafe`, but safe code reached it in two more ways that
the round-0 and round-1 critics showed:

1. **A function makes an address from its caller's integer**
   (`turns.fillWord(base: usize) -> *usize`, CP7), or hands out a
   writable pointer to trusted state (`std.heap.pointer() -> *Heap`).
2. **A type's integer field becomes an address later** (the heap's
   `freeLists`, `Turns.base`): fields are public, so safe code writes
   the field and std's `unsafe` code does the rest (R1.8, probes
   `c1/p_heapforge`, `p_turnsforge`).

The language already has what is needed:

- **Functions:** such a function is an **`unsafe fn`**. The closure's
  cannot say so (O5), so they are listed in **table T2** (IF 4) and
  treated as `unsafe fn`: E7004 outside `unsafe`, in every program, in
  sema, with no whole-program analysis and no gate.
- **Types:** such a type is **`@sealed`**. The closure's are in **table
  T3**, and for them the rule is the lighter one that fits old code:
  **outside the closure modules a literal of a T3 type and a store into
  one of its fields need `unsafe`** (E7004). Reading a field stays
  free (an integer read forges nothing), and so does `undefined`: 59
  loops declare `var t: turns.Turns = undefined` and hand it to
  `begin` (§1.4); a `Turns` used before `begin` is O2 (c). Round 2
  refused all of these with E7013, which would have rewritten those 59
  declarations and broken the byte identity it claimed for the same
  step.
- **Migration is wrapping.** T2's call sites (IF 4 counts them: three
  files outside the Nebula tests) and T3's one literal (the
  compositor's) go inside `unsafe { }`, or move to a pointer-taking
  function; a wrapped call, literal or store compiles to the same bytes
  (probes `p_unsafecall_a`/`_b`, `lang3/p_lit_a`/`_b`). So **L1 leaves
  every existing program byte-identical**.

**The report (the audit, step L1).** `mlx4 --report=raw-wrappers`
lists, for a program's closure:

- every function outside `unsafe fn` in which an **input** reaches
  `@ptrFromInt` or a `@ptrCast` of an integer-derived value, or is
  passed to such a function's input. An input is an integer the caller
  controls: an integer parameter, or an integer field of a
  **non-sealed** type reached through a parameter. Fields of sealed
  types (and of T3 types) and system call results are the function's
  own. Arithmetic with constants on `@intFromPtr` of a pointer input
  keeps the pointer's provenance and does not count; nor does any other
  number added to an address the function already holds
  (`@ptrFromInt(@intFromPtr(p) + n)` is `p[n]` written by hand, and
  `p[n]` is not listed either): in arithmetic of which one side is an
  address already, only that side is followed, and both sides where
  neither is known to be one (as built: `driver/raw_wrappers.mlx`);
- every non-sealed type with a field that is such an input somewhere;
- every safe `pub fn` that returns a writable address made in `unsafe`
  from a global or from one of the fields above, or a writable address
  whose pointee type differs from that of the parameter it was cast
  from (a byte view of a typed object).

It is a backward value-flow over the LIR as lowered (as built: read
again until nothing changes, callers and callees in any order; about 600
lines with its printing, `compiler/selfhost/driver/raw_wrappers.mlx`),
run on demand, not in builds; alone (without `-o`) it makes no code and
reads a module that is no program like one. With `Heap` in T3 an
allocator's reads of its own state are not inputs, and its rounding of
its own mapping's address by a caller's alignment is an offset, so
`heapAlloc` is not listed and allocation compiles everywhere. A function
of table T2 is listed with `(table T2)` after its line (the table is
checked against the list). `tools/check_raw_wrappers.sh` runs the report
with every module of std as the root, for Linux and for brixOS, and
compares it with `tools/raw_wrappers.baseline`: a new entry fails the
check, and so does a baseline entry that is no longer listed (`--update`
rewrites the file); an entry leaves the baseline when its function
becomes `unsafe fn` or its type `@sealed`. **The first baseline (step
15): 12,069 function entries, 1,464 fields, 17 returned addresses and 5
entries of table T2 in 669 modules** — std's ported libraries (sql,
shaping, unicode, truetype, xml, vulkan) pass addresses as integers
throughout; 118 of the function entries lie in closure modules.
The types and functions that `std.task`, `std.sync`, `std.owned` and
the allocation path use must be off the baseline before L6. What is
still on it is O2 (b), listed per thread entry by `mlx-codemap threads`.

### 4.8 R5: globals

**R5.** Code reachable from a thread entry does not read or write a
module global unless:

- the global is **never written**: no assignment anywhere (its comptime
  initializer is not a write), and no mutable address of it taken (`&g`
  as `*T`, `[]T` or `[*]T`, or `g` passed by mutable pointer; that
  includes the operand of every atomic write, §3.4 (3)). A `var`
  written "only during init" is written (CP15);
- it is `@shared` (I5), or a `threadlocal` of a sendable type into
  which no LOCAL address or borrow is stored;
- **it belongs to a closure module and the access is inside `unsafe`**
  (lowering marks the instructions of `unsafe` blocks; a closure
  function whose body is one `unsafe { }` block is exempt as a whole:
  SMART-RUNTIME 5.2 relies on it for the closure's 86 written globals,
  which cannot be declared `@shared` for two compiler generations).

**Thread entries** are the literal bodies of the task kinds and, with
K11, their `__drop` and `__result_drop`, and, since step 21 (G2's F5),
what is given to a T1 primitive as a function: "A function value
given to a parameter of function type of a T1 primitive (today
`combine` of `parallel_reduce`) is a thread entry, as a literal body
is: R5 (E7008), E7012 and D3 start
from it; when the argument is not a function's name, every
address-taken function of its type is a thread entry (the type-based
approximation R5's write sets use for indirect calls). std may call
`combine` on any worker, in the tree order of the splits." *(The last
clause but one is the check of the follow-up's: a `combine` chosen at
run time, probe `126`, names no function to start from.)* (probes `38`,
`126`; fixtures `e7008_reduce_combine` and
`reduce_combine_pure_runtime`.)

*As built in step 21* (`ir/thread_reach.mlx`, `driver/thread_report.mlx`):
"written" is said by a store, an atomic write, or the address taken of
the variable, in any function that is in the program but the one that
sets the initial values. An address that is only read through counts as
well, so the warning may name a variable nobody writes; the note says
where the address was taken. A call through a pointer goes to every
address-taken function of its type. A task is not followed into
functions that end the program (`thread_table.endsProgram`: std.crash's
report touches what it likes) nor into std.turns, which E7015 speaks of.
A variable of std's modules is no warning of the program's:
`mlx4 --report=threads` lists it.

*A `threadlocal` and a task, as built:* a store of an address without a
class into one, outside `unsafe`, is E7008 (`thread_reach.keep`,
`thread_report.keptAddresses`), unless it is a constant, a function or a
module variable's. The threadlocal's own address is followed
(`thread_reach.writes`): through the slots of the frame that hold it, and
into the body of a function that is given it as a `*T` (a method's
`self`). What a store leaves through it there is said at the call; where
it goes on to what is not followed (a structure, a result, a call through
a pointer, a foreign function), it is said there. The same walk decides
whether the address of a module variable that nothing writes by name is
only read through. The rule is on the type, so a
block of the heap needs `unsafe` as well. It is asked of tasks alone: a
Safe Thread's area goes with it, and what it leaves there in its own turns
is O2 (e), as for a local.

*As built in step 22, for thread entries:* E7008 and E7012 are errors,
for std's variables and foreign calls as for the program's: a thread runs
beside the rest from its first day, so there is no list of exceptions.
The exemption for closure modules is asked at the place where the
variable's address was made, so a `*T` made in `unsafe` may be used
outside it. Two rules keep calls through a pointer from reaching what
they cannot: a module of std that calls through hooks calls std's own
functions (`thread_table.callsOwnHooks`; the functions that set a hook are
`unsafe fn`s, table T2 where the source cannot say so), and the functions the system
enters a program with are nobody's callees (`systemEnters`). A foreign
function called through its address is E7012 as well.

*As built in step 23:* a task's entry is asked the same, and W7002 is
gone. An address is followed through what holds it: another variable, a
static table, a struct, a number, an operand of `@asm`; a use of the
holder is a use of the variable. A struct is judged by its members, of
which a `@shared` one is free and a plain one is not. (SMART-THREADS.md,
step 23, has the migration and what it found.)

**Outside the closure modules `unsafe` exempts nothing here (C2.8).**
Round 2 let any `unsafe` block lift R5, which handed the exemption to
std's about 2,200 existing blocks, written for casts. Now a global that
trusted code synchronizes by itself (a table under a `Lock`) is
**declared `@shared(T)`**, which satisfies R5 by its type, and is
accessed directly inside `unsafe`, which is what lifts R7 (§3.4 (2)).
The declaration is where the reviewer finds it.

**Globals of LOCAL class.** A global whose type holds a LOCAL address
(`const NAME: []const u8 = "..."`, a table of strings) is readable from
a thread entry when it is never written **and every address in its
initializer is of constant data, of a function, or of a global that is
readable by this same rule**. Lowering knows the targets: they are the
address words of the global's image (`ir/lower.mlx:338`). What a task
reads is then a LOCAL address of memory nobody writes. A global that
holds the address of a written global (`const p: *u32 = &counter`) is
refused (E7008): every thread could load it and write through it.
Round 2 refused every global of LOCAL class, which would have put about
190 module constants of std (121 typed slices and pointers, 67 strings)
into the migration for nothing.

R5 also refuses any call of an `extern` function outside `unsafe`
(**E7012**, V6; an `extern` call that already sits in an old `unsafe`
block passes unmarked: O7, and `mlx-codemap threads` lists every extern
function a thread entry reaches), and any function of `std.turns`
(**E7015**, §7.3).

**The write sets.** `thread_check` computes, per function, the globals
it may write, directly or through callees, and through indirect calls by
a type-based approximation (every address-taken function of that type).
R5 and `mlx-codemap threads` use them. "Built once, then read" tables go
to `std.sync.Lazy(T)` or to a comptime `const`; never-written `var`s are
found exactly by the write sets (SMART-RUNTIME Appendix A's "C" class is
a candidate list only).

---

## 5. Part 3: blocks, tasks and safe threads

### 5.1 Syntax and grammar (parser, AST)

```mlx
const task = std.task

fn render(a: Frozen(Image), b: Frozen(Image)) -> !Picture {
    return task.scope |s| {                                  // T inferred: Picture
        const pa = s.spawn { return process(a.get()) }       // Handle(Pixels); `a` by reference
        const pb = s.spawn { return process(b.get()) }
        return combine(try pa.join(), try pb.join())
    }
}

fn blur(tiles: []Tile, radius: u32) -> void {
    task.parallel_for(tiles, |tile| { applyFilter(tile, radius) })   // tile: *Tile; T = Tile inferred
}
```

The owner's sketch, `task.scope { task.spawn { ... } }`, is sugar: in a
scope literal written without parameters, an unqualified `task.spawn`
written *directly* in its body (not inside a nested task literal) means
the innermost such literal's implicit parameter. Anywhere else
`task.spawn` is **E4016**: std.task has no free `spawn` (CP8).
`task.parallel_for` is a free function and needs no sugar.

Grammar additions (`spec/00-language/grammar.ebnf`):

```ebnf
primary        += block_literal ;
block_literal   = ( "|", block_param, { ",", block_param }, "|" | "||" ), block ;
block_param     = [ "*" ], IDENT, [ ":", type_expr ] ;
argument        = expression | block ;      (* in a call's argument list only: a bare block
                                               is a block literal without parameters *)
postfix_suffix += trailing_block ;          (* only where the parser flag allows it, and
                                               never after a builtin call "@name(...)" *)
trailing_block  = [ "|", [ "*" ], IDENT, { ",", [ "*" ], IDENT }, "|" ], block ;
type_expr      += class_type | marker_type | block_type ;
class_type      = ( "@immutable" | "@shared" | "@owned" ), "(", type_expr, ")" ;
marker_type     = ( "@local" | "@sealed" ), "(", type_expr, ")" ;
block_type      = ( "@Block" | "@Scope" | "@Task" | "@TaskEach" | "@Thread" ), "(", fn_type, ")" ;
fn_type        += "unsafe", fn_type ;
decl_modifier  += "unsafe" | blocking_modifier ;      (* each only directly before "fn" *)
blocking_modifier = "blocking", "(", IDENT, ")" ;     (* "blocking" is not a keyword; IDENT is
                                                         join, bounded, kernel, sibling or raw *)
```

`blocking(join) fn` and `unsafe fn` do not parse today (probes
`p_blockingfn`, `p_unsafefn`: E2001), so both are free. The word
`blocking` appears on 1449 lines of 342 `.mlx` files as a name and in
comments; those stay valid, since the modifier is recognized only as
`blocking ( IDENT ) fn` at declaration level.

**Why each form is free, and the lookahead:**

- `|` and `||` cannot start a primary today (`parsePrimary`,
  `expression.mlx:358-382`; probe `blk.mlx` → E2001).
- **A bare block as an argument** (`s.thread(Stats, options, { ... })`,
  as §5.11, IF 5.1 and SMART-RUNTIME 2.2 write it): a `{` cannot start
  an expression or an argument today (probes `lang3/p_bareblock`,
  `p_bareblock2`: E2001), so the argument list accepts a block there
  and nowhere else; it means `|| { ... }`.
- `expr {` on one line parses today as two statements (probe
  `trail.mlx`); a scan of all `.mlx` sources found no such line outside
  strings and comments. So the trailing block is accepted in
  `parsePostfix` (`expression.mlx:437-499`), after a call or a field, only
  while a parser flag allows it. `parseIf`, `parseWhile`, `parseFor` and
  `parseMatch` (`syntax.mlx:173, 192, 210, 240`) clear the flag for their
  heads, so `if ready {`, `while x {`, `for t in list {`, `match k {` keep
  their meaning. A trailing block given to a function that takes none is
  E4016 (today it silently ran as a bare block). **A builtin call never
  takes a trailing block**: `@noncopy(struct) {`, `@sealed(@noncopy(struct) {`
  and `@local(...)` heads are type constructors followed by a body, and
  the suffix is tried only after a call whose callee is not `@name`.
- **The parameter form.** After a call or a field on the same line, `|`
  starts a trailing block only if the tokens are exactly
  `| [*]IDENT {, [*]IDENT} | {`; otherwise it is bitwise or
  (`expression.mlx:507`). Today `f(a) | s | {` fails at the `{` (probe
  `p_pipe`), so no accepted program changes meaning. Type annotations on
  block parameters are allowed only in the parenthesized form
  (`f(a, |x: *Tile| { ... })`), which keeps the lookahead to plain tokens.
- **Heads.** The same lookahead ends an `if`/`while` condition at
  `| IDENT | {`. That is the spec's payload capture (`control-flow.xml:2`),
  which does not parse today (probe `p_cap`: the condition's expression
  parser takes `| v` as bitwise or before `parseIf`'s capture skip,
  `syntax.mlx:176-179`). One mechanism serves both.
- A `{` on the next line never attaches: newline filtering gives a
  STATEMENT_END first.

*As built (step 20):* the trailing block is also read after a plain name
(`run { ... }`), an element, `.*` and `.?`; inside parentheses or brackets in a head it is read
again; and the payload capture of a head (`if x |v| {`) stays what it
was, MLX-E2001: the one mechanism is there for it, its typing is not.

**AST** (`ast/node.mlx:3-63`), new tags: `block_literal` (lhs = the first
parameter `capture` node, rhs = the body, extra = count | flags:
trailing, has_params); `class_type`, `marker_type`, `block_type` (lhs =
the child type, main token = the builtin name).

### 5.2 Five block kinds

The kinds, who may declare a parameter of each, and how they run are IF
2.2. For the compiler: the type store gets one new `Kind.block`
(`types/kind.mlx:1-29`): lhs = the fn type, flags = the kind. Its
representation is two words, like a slice; its class is LOCAL; the
task, thread and scope kinds are non-copyable (`explicit_nocopy`), the
sequential and each kinds are copyable but second-class.

### 5.3 Typing, the second-class rule, and who may take a task block

- **A block literal is typed against its expected type**, the
  parameter's block type; a literal anywhere else is **E4016**. The
  block type gives the parameter types (annotations optional) and the
  result R. The body is analyzed in a child scope with a
  function-boundary marker. `return` returns from the block; `try`
  propagates out of the block, so R must be an error union;
  `break`/`continue` cannot cross the boundary (E4016). A body that is
  one expression statement yields its value (`s.spawn { work(x) }`).
- **Omitted type parameters.** A call may leave out a `comptime T:
  type` parameter when a later argument determines it: (1) from a
  non-block argument, by matching the parameter's type pattern against
  the argument's type (`[]T` against `[]Tile`; also `*T`, `?T`, `T`);
  (2) else from a block literal whose result is `T` or `!T`: sema
  analyzes the body with T open and takes the types of its `return`
  operands (`void` if none; they must agree). Explicit arguments always
  work (`task.scope(Picture, |s| ...)`). About 300 lines in
  `sema/blocks.mlx`. *(As built, step 20: the pattern also goes through
  arrays, error unions, tuples, function types and instances (`Box(T)`);
  a number of no type says T last, as an `i64` or an `f64`; and it holds
  for every call, with a block or without.)*
- **Second-class.** In a callee, a block parameter can be called or
  passed to a parameter of the same kind. Storing, returning, comparing
  or putting a block in a field is **E4016**. Blocks are LOCAL, and a
  task or thread literal that names a block is **E4016** (CP2). A
  sequential literal may use an enclosing `@Block` parameter, on the
  same thread during the same call.
- **Only std's primitives take task blocks (R1.1; V1).** A parameter of
  kind `@Scope`, `@Task`, `@TaskEach` or `@Thread` may be declared only
  by a function of table T1 (IF 4); anywhere else it is **E4016** ("a
  `@Task` parameter can be declared only by std.task's primitives"). And
  a block type's function type may not have a block-typed parameter
  (**E4016**), so no `@Block` can be handed a task. **Both are checked
  per generic instance**, where the types are known: `fn relay(comptime
  B: type, body: B)` instantiated with `B = @Task(fn() -> void)`
  declares a task-kind parameter outside T1 and is E4016 at the
  instantiation, naming the chain; so is a generic struct whose field
  type becomes a block type. Consequences:
  - every task, each, thread and scope literal is a **direct argument
    of a primitive** whose contract is fixed and audited;
  - the only code that calls a scope literal is `scope`, `scopeAll`,
    `scopeWith` or `pipeline`, with a scope it has just made in its own
    frame, so "the parameter of a scope literal S is the scope that
    joins S's tasks" is true by construction;
  - the linear kinds are consumed inside std only. There the move
    states of L0 apply as everywhere: a second call or a second forward
    of a `@Task`, also across a loop's back-edge, is E6001 (CP1, R1.4).

  The loss: a user function cannot take a task block and pass it on.
  Nebula's `parallelTiles(…, body)` becomes a value that prepares the
  jobs plus a direct `task.parallel_for` (§8, L10).

### 5.4 The extent of a task literal

Capture by reference is sound only while something ends every run of
the block before the captured binding dies. Round 0 keyed that on the
literal's lexical position and round 1 on "the call that receives the
literal", with three cases and an argument about what a callee can do;
user functions laundered both (CP9, R1.1). Now there is nothing to
infer: the literal's extent X is the **column of table T1** for the
primitive it is given to:

| The literal is an argument of | Its extent X |
|---|---|
| `s.spawn`, where the receiver is written as **the parameter of a scope literal S** (its name, or the sugar) | S: `scope` joins every task spawned on its scope before it returns |
| the same with any other receiver (a `*const Scope` parameter of the enclosing function, a field, a call's result, an alias `const t = s`) | **none**: the task may outlive this function's frame |
| `task.parallel_for`, `parallel_for_at`, `parallel_try`, `parallel_range`, `parallel_reduce` | the call: it joins before it returns |
| `p.stage`, where the receiver is the parameter of a pipeline literal P | P (`p.run` ends every stage before it returns, and P's body cannot outlive `pipeline`) |
| `s.thread` | none |

A binding is **declared outside X** when its declaring block encloses
the scope literal S (or P), or the statement of the `parallel_*` call.
Only such bindings are captured by reference, and each such capture is
a borrow of its binding until the extent ends (r5): R4 (d) refuses
moving or reassigning it anywhere in S's body (CP3's
`consume(@move(m))` is E6008). The body of a sequential literal nested
in S is still inside S: `each(rows) |row| { _ = s.spawn { ... } }`
spawns into extent S, and a binding declared in that `@Block`'s body is
inside S, so it is not captured by reference.

**The items of `parallel_*` (R1.3).** They cross threads without being
captured, so the primitive's row requires their type `T` to be sendable:
**E7006** "the items of `parallel_for` cross threads; field `out: *u64`
of `Job` is LOCAL". The `*T` (or `*const T`) a body receives is the one
LOCAL address that crosses: one distinct element a run, while the caller
is blocked in the call. `parallel_reduce`'s accumulator type `A` must be
plain.

### 5.5 What a block captures, and how

Rows are tried in order; the first that matches decides. X is the
extent (§5.4).

| # | Captured name | `@Block`, `@Scope` | `@Task` | `@TaskEach` | `@Thread` |
|---|---|---|---|---|---|
| 1 | a block parameter of the enclosing function | by reference: called or passed on | **E4016** | **E4016** | **E4016** |
| 2 | a value of a `@local` type (the scope parameter, a `Handle`, a `Guard`), a binding of LOCAL class (an unqualified address or slice), or a borrow of LOCAL class | by reference | **E7006**; a `const` view into an owner declared outside X: **the address by value** (step 28, below) | the same | **E7006** |
| 3 | anything else | by reference, any class; may write `var`s; a `@Block` may not move, assign or deinitialize a captured non-copyable binding (**E6009**: it may run more than once, R1.5); a `@Scope` may (it runs exactly once, and the state change is the enclosing function's) | — | — | — |
| 4 | a `@shared` place (`var` or `const`), or a binding whose type is non-copyable of class `shared` or `immutable` (a Mutex, an Atomic, a Channel, a `Frozen`, a `Shared`) | — | by reference if declared outside X; else by move | by reference if declared outside X; else **E6009** | by move |
| 5 | a borrow of class `immutable` or `shared` (`const v = frozen.get()`, `const p = &hits`) | — | **the address by value**, carrying its anchors, if every anchor is declared outside X; else **E7006** | the same | **E7006** |
| 6 | any other non-copyable binding (an owner: Box, owned.List; a plain non-copyable) | — | by move (*moved* in the enclosing function, by L0's states: a literal in a loop that moves an outer owner is E6001) | **E6009** | by move |
| 7 | a `const`, copyable, of class plain, immutable or shared, not a borrow | — | by reference if declared outside X; else by copy | the same | by copy |
| 8 | a `var` of the same kinds | — | by copy | the same | the same |

- A capture **by copy or by reference is read-only** inside the block: a
  write to it is **E6009**. A capture **by move is the block's own
  `var`**: it may be changed through (`box.getMut().*.n = 1`), moved on
  or dropped (R1.7).
- A borrow is captured by value, never by reference (R1.7): a reference
  to a borrow binding declared inside X would point at a dead slot.
- Copies over 4 KiB warn **W7001**. A task's or thread's result type
  must be sendable (E7006), and the returned value must not be a borrow
  (E6007), which by §4.3's clause 3 includes an owner built around a
  captured borrow.
- **A binding that is a borrow is never captured by move.** Where rows
  4 and 6 say "by move" and the binding is a borrow binding (a `Mutex`
  built around a borrowed address, C2.3), the capture is **E7006**; by
  reference into an extent it is fine, since its anchors are declared
  before it.
- A name captured by an enclosing task literal keeps the row of its
  original binding when a nested literal captures it again.
- **By-value parameters (K1; G2's G3, built in step 21).** "A by-value
  parameter that row 7 takes (a `const`, copyable, of class plain,
  immutable or shared), whatever its type (a struct, an array, a tuple,
  an optional, a union, the receiver `self: Self`), is captured by copy,
  never by reference: it may be the caller's storage. Rows 2 to 6 decide
  the other by-value parameters as they decide any binding." K1 named
  structs and arrays; a tuple is passed the same way
  (`today/k1_other_aggregates.mlx` exits 2). *(The follow-up's first
  wording, "a by-value parameter ... is captured by copy", read as
  written over the table, copied a by-value `owned.Box` (row 6) and a
  `Guard` (row 2) into a task, probe `127`.)* Probes `22`, `23`, `102`,
  `127`; fixtures `e6009_byvalue_owner_param_captured`,
  `param_alias_capture_runtime`.
- **Generic code.** The rows are decided for each generic instance, as
  §5.3 decides block kinds (`T = []const u8` is row 2, `T = u64` row 7,
  probe `104`): sema types, walks and lowers a literal for each instance
  (step 20), and so its captures.
- **What row 2 costs (V12).** A task reads nothing LOCAL of its parent,
  not even read-only inside the extent that joins it: a `[]const u8`, a
  string in a plain `const` (type it `@immutable([]const u8)` and it is
  row 7), a `std.ArrayList`, a struct with a slice. The data goes
  through as the items of `parallel_*`, by copy, frozen (`freezeCopy`,
  or `Frozen.fromBox` without a copy, one way), or under an `RwLock`.
  The diagnostic says which. The first relaxation of L12 took part of it
  back (step 28): a `const` view into an owner declared outside X is
  captured like row 5's, the address by value, when nothing but owners
  stands behind it (`spec/00-language/threads.xml`, TaskCaptures,
  Views).

**Why by reference is safe in rows 4 and 7, and by value in row 5.** By
I7 the binding outlives every run. Row 7's binding is `const` and not
`@shared`, so nobody writes it: an atomic write needs a writable or
shared address (§3.4), and no cast or union takes a `const` away
outside `unsafe` (§2.1; the critic's `p_constcapture` wrote the table
through a union of `*const T` and `*T`, which is now E7004). Row 4's is
reached only through atomics or guards (I5); row 5's referent is
immutable or shared while its anchors stand still, which R4 (d)
enforces for the extent. *(G2's preparation, F2:
as written R4 (d) holds the anchors only while the borrow binding is in
scope lexically, and r5 covers captures by reference only; a view
declared in an inner block of the scope body leaves its anchor free
before the extent ends.)* As built in step 21: "A capture of a borrow by
value (row 5) is a borrow of every anchor it carries until the extent X
ends, as a by-reference capture is (r5): R4 (d) and (d′) hold those
anchors still everywhere in S (or P) that can run after the literal
(after it in the text, in the whole of any loop around it, and in the
`defer` and `errdefer` bodies of S, which run before the extent joins),
whatever block the captured binding was declared in. A `parallel_*`
call needs nothing more: its extent lies inside the block of the view."
*(The follow-up's first wording, "in the whole body of S after the
literal", read in the text, let a loop deinitialize the anchor before
the literal in the text and after it in time, probe `121`.)* (probes
`27` to `29`, `80`, `98`, `99`, `121`; fixtures
`e6008_capture_inner_block`, `capture_view_inner_block_runtime`.)

### 5.6 Lowering: a function plus a context record

The new file `ir/lowering/blocks.mlx`, about 600 lines, plus about 150
in `lower.mlx`'s dispatch. The layout of block values and contexts, the
generated functions and their names, and what a primitive does with a
context are IF 2.3. The compiler's part:

1. **At the literal**, in the enclosing function: the context is a
   region of the frame (`alloca` with arg1 = 1, `lir.mlx:36-44`).
   Lowering writes the 24-byte header (size and kind, `drop`,
   `resultDrop`: IF 2.3) and stores the captures; for each move,
   `setBindingDropFlag(source, 0)` (`lower.mlx:1925`): the obligation
   moves into the context.
2. **The block function** is queued and lowered later, as generic
   instances are (`generateGenericInstances`, `lower.mlx:1585-1610`).
   Captures are bound with `pushBinding` (`lower.mlx:1656`); moved
   captures get `appendAutoDrop` (`lower.mlx:1867`). Its symbol gets
   `lir.setSymbolSource` with the literal's position
   (`object/symbol_table.mlx:306` names functions `path:line:name`).
3. **A call of a block parameter** is an indirect call through word 0
   with word 1 as a hidden first argument, at every optimization level:
   the inliner takes only functions whose body is one `return`
   expression (`ir/inline.mlx:110-153`), and a higher-order function
   with a loop is never one. A later, measured option: specialize a
   higher-order function per literal through the generic-instance
   queue. *(As built, step 20: the escape analysis knows every function a
   block can have, `lir.FLAG_BLOCK`, so what a block captures and is given
   stays in the frame where none of them lets it out. A sequential
   capture is one word for each word of the binding, a struct's, union's
   or array's own address where the block does not assign the whole.)*
4. **A scope literal** is called exactly once by its primitive; its
   body's state changes (moves) are the enclosing function's, and
   lowering treats it like a nested block for drop flags.

### 5.7 Structured scopes

`scope`'s behaviour is IF 5.1. What the language guarantees around it:

- **Only std makes a `Scope` (CP8).** `Scope` is `@sealed`: a literal of
  it outside its home (`std/src/task.mlx` and `std/src/task/`) is
  E7013, and so is a call of one of its non-`pub` methods. `scope` makes
  it in its own frame (no region and no mapping per scope) and hands
  out `*const Scope`, a borrow (r4): it cannot be assigned, stored or
  returned out of the literal (E6007), captured by a task (E7006),
  copied (`s.*` is E6002) or moved (`@move(s.*)` is E4001).
- **Handles cannot escape.** `Handle(T)` is `@local`, so it is a borrow
  (r7) anchored at its scope: it lives in the binding declared with it
  inside the scope literal. No task can capture it (E7006), so only the
  spawning code joins and joins form a tree. A `Handle` needs no
  `deinit`: the scope joins every task, and an unjoined result is
  dropped by `__result_drop`. Because a borrow is never assigned (V2),
  handles are not kept in an array; N results are written through
  `task.parallel_for_at(results[0..], |i, slot| { slot.* = part(i) })`
  or summed by `parallel_reduce`.
- **No dynamic spawn.** A spawn needs a `*const Scope`, which exists
  only inside a scope literal and in functions handed one for the
  duration of a call.
- **The automatic choice can be overridden (R1.13).** `scopeWith`
  takes `task.Options`: priority, core kind, memory domain,
  a hard processor set, a deadline, the grain (IF 5.1; a single task
  takes none: `Scope.spawnWith` took them and did nothing with any, and
  is gone); `Scope.thread`
  takes `std.thread.Options` (IF 5.2). They are plain values; the
  language adds nothing for them.
- **No join deadlock** needs IF 5.1's join rule from the pool's first
  version: a join runs the unstarted task it waits for itself, and
  parks only on a task that runs elsewhere; only joins help.

### 5.8 Join, errors, traps

- A task's body has the type `fn() -> !T`; `Handle(T).join()` returns
  `!T`: the result, the task's error, or `task.Error.Cancelled` (IF
  5.1). `try h.join()` passes an error to the parent; a task nobody
  joined passes it through the scope's result.
- Round 1's `Outcome(R)` is gone: its payload could not be read by
  field (E6002) nor moved out (E4001) for a non-copyable result (§1.3).
  A parent that must go on after a failure asks `h.wait()` or
  `h.state()` first. Handling *which* error locally is not possible for
  any Mlx call today (no capture, no `catch`); it comes back with V5.
- **Panics and traps do not unwind** (`ownership.xml:74`). A trap in a
  task ends the process with std.crash's report naming the task's
  `path:line:task`, its spawn chain and the worker (O1).

### 5.9 Cancellation

Cooperative; the protocol and the check points are IF 5.1 and IF 9.7. A
lock wait is not a check point (IF 11, point 13). Cleanup is the normal
error path: defers and automatic drops run as for any `try`; a task
that never started runs `__drop`. The compiler inserts nothing. An
optional later mode, `--task-poll-loops`, would put a checkpoint at the
loop back-edges of task block functions; it is not the default, because
it changes code.

### 5.10 Deadlocks: what the compiler prevents

As built (step 25, 2026-12-30) in spec/00-language/threads.xml,
"Deadlocks"; what differs from this section is said in SMART-THREADS.md,
"Step 25 as built": notes in place of marker instructions, levels that go
through every mark, leaves, drops that are never made.

**The `blocking(K)` modifier** (grammar §5.1) marks a function that may
wait, with its kind on the function itself, so a free function is
marked like a method (R1.9). The kinds, which std functions carry
which, and what each may do in a task and under a guard are IF 6.

**How `thread_check` computes kinds.** Every function gets a set of
kinds and the lowest lock level it may take:

- a function declared `blocking(K)` has exactly K for its callers, and
  for a lock the level of the `Guard` type it returns (`pub const
  lockLevel`);
- an undeclared function has the union over **every function it
  calls, inside `unsafe` or not** (C2.8: std's existing `unsafe`
  blocks, written for casts, hide no wait), through indirect calls by
  the type-based approximation, plus the sets of the block literals
  passed at its call sites (a call that passes a literal counts as also
  calling the literal's function; that covers a spawn under a guard,
  since the runtime may run a task inline at its spawn);
- **a mark is a trust mark and cannot hide a wait:** a declared
  function whose calls outside `unsafe` reach a kind other than its own
  is E7018; what it calls inside `unsafe` is its author's assertion,
  and that is the only place where `unsafe` covers a wait. A function
  that calls a `blocking(raw)` function (which needs `unsafe`, they are
  `unsafe fn`) without declaring a kind is E7018 too. So std's
  `Mutex.lock` is `bounded` although it calls the word layer, and user
  code cannot relabel `receive` as `bounded`;
- functions of the closure modules contribute no kind (IF 6).

**Where a guard is live.** Lowering brackets every binding whose type
declares `lockLevel` with two marker instructions, `guard_begin(level)`
after its initializer and `guard_end` before its automatic drop; they
emit no code and exist only in functions that have such a binding.
`thread_check` walks each such function with the set of live guards and
checks **every call instruction** in between, automatic `deinit` calls
included (R1.9: a drop that waits, placed before the guard's unlock by
the reverse order of drops, is seen like any call). Every guard has its
markers, because a fresh guard must be bound (E6002, §4.2): `_ =
m.lock()`, which held a lock with no binding and no `guard_begin`, does
not compile. An explicit `g.deinit()` is the guard's drop on that path
(`guard_end` goes before it, and `g` is *moved* after it); where the
state is *maybe*, the guard counts as live to its scope's end.

| Rule | Code | What it refuses | Why it prevents a deadlock |
|---|---|---|---|
| D1 | E7016 | while a guard is live: a call whose set has `join` or `sibling` (the guard passed to `Condition.wait` does not count for that call); and **a call of a block parameter** (the callee cannot know what the caller's literal waits for; V9) | a lock is never held across a join (whose helping could run a task that takes the same lock) or a wait for another thread; so a lock wait ends when the holder's critical section ends |
| D2 | E7017 | while a guard of level L is live: a call that may lock a level not above L (directly or through callees); under a leaf guard, any `bounded` call | locks nest in one global order, so no cycle of lock waits |
| D3 | E7018 | code reachable from a `@Task` or `@TaskEach` body whose set has `sibling` | a task never waits for a sibling: joins form a tree and help. A sibling may be buried under the waiter on the same stack, or have no thread at all, so the wait would hang even at `-smp 1` (SMART-RUNTIME 2.2) |

A block given to `Once.call` or `Lazy.get` runs under a leaf guard (T1):
its set must be empty.

Examples the round-1 critic gave:

```mlx
var g = m.lock()
task.parallel_for(u64, xs, |x| { ... })      // E7016: parallel_for is blocking(join)

fn withLock(m: *const Mutex(T, 1), body: @Block(fn(*T) -> void)) -> void {
    var g = m.lock()
    body(g.data())                           // E7016: a block parameter called under a guard
}
```

`task.scope` and `parallel_*` are `join`, so they are allowed inside
tasks (nested parallelism helps) and refused under a guard.

**Not prevented (O4), and said so in the diagnostics' help texts:**

- cycles of `sibling` waits among Safe Threads (channels, conditions);
- **spin waits**: a task that retries `trySend` while its only receiver
  sits in a helping join spins forever at `-smp 1`. D3 covers blocking
  waits only; E7018's text therefore advises a result, a pipeline or a
  Safe Thread, not a retry loop;
- **a `kernel` wait under a guard** is allowed (the runtime reports it
  over 10 ms). D1's argument "a holder never waits for the program"
  does not hold when the other end of that wait is this program (a pipe
  whose writer is a task);
- anything in raw threads, foreign code or `unsafe`.

The runtime's wait-for graph (`MLX_TASK_CHECK=1`) diagnoses these.

### 5.11 Safe Threads

```mlx
const Lines = std.sync.Channel(Line)

fn serve() -> !void {
    // One channel, two ends: the scope body sends, the thread receives.
    const mine = try std.sync.Shared(Lines).init(std.mem.shared, try Lines.init(std.mem.shared, 64))
    const theirs = mine.clone()                     // a second owner of the same channel
    try task.scope |s| {
        const reader = try s.thread(Stats, std.thread.Options.named("reader"), {
            var count: u64 = 0                      // `theirs` is moved in (row 4 of §5.5)
            while true {
                const line = try theirs.get().next()    // a sibling wait, fine on a thread
                if line == null { break }           // closed and drained
                count += handle(line.?)
            }
            return Stats.{ .lines = count }
        })
        runUi(mine.get())                           // sends: `lines.send(line)` on the `*const Lines` it is given
        mine.get().close()
    }       // the scope's end cancels the reader if it still runs (its `next` then fails with ChannelError.Cancelled), and joins it
}
```

A `@Thread` literal captures by move or copy only, so a channel that
the scope body also uses has two owners of one object: a `Shared(T)`
cloned (above), or a module-level `Lazy(Channel(T))` (§3.4 (7)). Round
2's example moved its only channel into the thread and left the body no
end to send on. That a thread gets no by-reference capture although its
scope joins it is V13.

- A Safe Thread is started with `Scope.thread` (IF 5.1) and is bound to
  its scope (V3). Its handle `Thread(T)` is `@local`: a borrow of the
  scope, with no `deinit`. So a thread cannot leak through a struct
  field or a forgotten handle (R1.13): the scope's end cancels it and
  joins it, with a deadline after which the runtime reports the thread
  and ends the process.
- Captures are by move or copy only (the `@Thread` column of §5.5): no
  extent, so `Scope.thread` may be called on any `*const Scope`, also a
  function's parameter, and a scope body that only starts threads may
  turn its arena (§7.3), which a by-reference capture would forbid. The
  result is sendable and not a borrow.
- The thread runs on an arena of its own (IF 9.1); if it loops, it uses
  `std.thread.Turns`, not `std.turns` (§7.3); `Turns` comes with S3 (IF
  5.2), so a fixture that turns inside a Safe Thread waits for S3.
- **R5 is strict for a thread literal from the step that brings it**
  (L6: E7008 and E7012, not the warnings): a Safe Thread is a real
  thread from its first day, while tasks run serially until S3 (§8).
- `sibling` waits are allowed here (D3 applies to tasks only);
  `Scope.thread` itself is a `sibling` kind, so a task cannot start a
  thread it would have to wait for.
- There is no root scope and no `task.service`: a program's long-lived
  threads live in a scope its `main` opens, and `_start` is unchanged.
- *As built (step 22):* the example is
  `tests/threads/thread_two_ends_runtime.mlx`. A function may start a
  thread and return its handle (`!Thread(T)`, `SpawnError!Thread(T)`):
  the handle is a borrow of the `*const Scope` it was given. A `const` or
  a parameter whose type copies is copied; a `var` whose type copies is
  copied too and stays the body's; a view into memory of the spawning
  thread is E7006, whether named or in a struct.
- The raw layer (`std.thread.spawnRaw`, an `unsafe fn`, §6.1) is the
  only way to start a thread without these rules.

### 5.12 Sizes (all of parts 2 and 3)

| Component | New or changed lines (estimate) |
|---|---|
| parser and AST (literals, a block as an argument, trailing block and lookahead, kinds, markers, `unsafe fn`, `blocking(K)`) | 240 |
| L0: the copy rule in every form, the move states per path, the stray diagnostic | 350 |
| L0: the drop rule, sema's `unsafe` bit, `@move` as a receiver | 150 |
| L1: `@alignCast` in the scan; `@bitCast` and union members of address-bearing types; the `tag_check` marker and its code | 150 |
| type store: `Kind.block`, `classOf`, the depth check, markers, coercions, sealed checks (methods and homes included), R6's rule, tables T2 and T3 | 400 |
| module-level initializers through `init` (`lower.mlx`) | 80 |
| `sema/blocks.mlx`: typing, kinds, inference, table T1 and extents, the capture table | 750 |
| `sema/borrows.mlx`: roots, derivation, owner results by type, borrow bindings, (c), (d), (d′), argument lists, marks per instance | 500 |
| `ir/lowering/blocks.mlx` and the `lower.mlx` dispatch; the guard markers | 780 |
| `ir/thread_check.mlx`: borrow arguments, write sets and reach (R5, E7012, E7015), blocking kinds and levels | 900 |
| the raw-wrapper report (on demand) | 250 |
| `escape.mlx`: `RETURNED`, a facts accessor | 50 |
| `std/src/task.mlx`: the API and a serial reference implementation (L6) | 400 |

Round 1's estimate was about 4,900 lines and round 2's about 4,600;
this is about 5,000. Round 3's 400 are all local checks: the drop rule
and the casts and unions in sema, one marker instruction, the owner
result's type test. The three analyses that critics broke before
(`blocks`, `borrows`, `thread_check`) did not grow beyond 50 lines.

---

## 6. Part 4: raw threads in the language

### 6.1 The raw boundary

The raw boundary is `unsafe` (R8):

- **Builtins.** `@spawnThread` (Linux clone), `@arenaSwitch` and
  `@alignCast` (§4.7) join the token scan in `unsafe_boundary.mlx`.
  Outside `unsafe` they are **E7004**.
- **`unsafe fn`** (a declaration modifier on the existing keyword). A
  function that hands out raw power (`std.thread.spawnRaw`, the word
  layer's `wait`, an "assume this memory is exclusive" constructor, a
  function that makes an address from its caller's integer) is declared
  `unsafe fn`. The symbol gets `FLAG_UNSAFE` (as built: 8192; 2048 is
  `FLAG_COMPTIME_WIDE` and 4096 L0's `FLAG_LOCAL`), set in `collect.mlx`
  and, for a method and a T2 function, in `declarations.mlx`. Its
  body is not implicitly unsafe. A call outside `unsafe` is E7004,
  checked in sema's call path (as built: against the module's `unsafe`
  ranges from the token scan, which serve the builtins of the scan and
  sema's places alike; the scope's `unsafe` bit of §3.7 says the same).
  A closure function of table T2 is treated the same way
  without the modifier (§4.7).
- **`unsafe fn` has its own function type (CP17).** `unsafe fn(...) ->
  R` is a type expression; coercing an `unsafe fn` to a plain `fn` type
  is **E7004**, and calling through an `unsafe fn` type needs `unsafe`.
  A safe `fn` coerces to an `unsafe fn` type freely.
- **System and C calls (K3, F7).** A function declared
  `extern("syscall")` is called only inside `unsafe` (W7006, an error in
  the regime, SMART-THREADS 3.6 #1). *(Proposed by G2's review, F7; not decided.)*  For the owner to
  weigh: "W7006 is given for every call of an `extern` function outside
  `unsafe` (a C function as much as `extern("syscall")`), a warning on
  step 14's channel and an error in the safe-thread regime where the
  call is reachable." A C `munmap` called from the main thread is the
  same tool as the system call (probe `81`; fixtures
  `w7006_c_extern_outside_unsafe`, `c_extern_in_unsafe_runtime`).
- **Native first: `@spawnThread` on brixOS.** On
  `--target=x86_64-brixos` the builtin still issues Linux's clone
  (syscall 56, `codegen/memory.mlx:140-171`, with no target test), which
  goes through the compatibility layer. L1 makes it **W7004** on brixOS
  targets; once `std.thread.spawnRaw` runs on `thread_create` (step S1)
  it becomes E7004 there. Its users: h264, h265 and the splash have left
  it for the task pool (S3, built); mlxlibc takes
  `thread_create` on brixOS (X1); tests 298 and 315 stay Linux tests.
- **Migration:** the six raw call sites wrap their spawn in `unsafe`:
  `std/src/h264/decode.mlx:5081`, `std/src/h265/decode.mlx:4241`,
  `projects/desktop/splash/bands.mlx:84`, `compiler/libc/pthread.mlx:294`,
  tests 298 and 315. A wrapped call compiles to the same bytes, and
  **a raw spawn does not put a program in the safe-thread regime** (IF
  1): the WebKit port (which reaches h264's spawn through
  `projects/webkit/port/mlx/media.mlx:17`) and the desktop get no
  `thread_check`, no new diagnostic and no changed code (R1.10). That
  holds since S3 too: the decoders' pictures run on the task pool, but by
  its raw interface (IF 5.1a), for a picture outlives the call that
  begins it and waits for an earlier one, which no task may. The splash
  uses task blocks and is in the regime.

**The raw layer of std** is `std.thread.spawnRaw(start: Start)` (IF
5.2): natively `thread_create` (86) with a start record, on Linux
`@spawnThread`. It is a plain `fn` in S1 and an `unsafe fn` from L1;
before L1 nothing is checked anyway, so the early steps do not wait.
Its context is a word, so the entry turns it back into an address in
`unsafe`; the raw contract (lifetime, races, an arena given by the
caller) is the programmer's. mlxlibc's pthreads live here. Scheduling
control for raw threads goes through `thread_set` (94) and std options;
the language adds nothing for it.

### 6.2 Atomics and memory orderings

What exists stays (spec `atomics-tls.xml:3-17`, x86_64 and aarch64): six
atomic builtins, C11's six orders and their combination rules, `@fence`.
New: `@shared(*T)` operands and interior mutability, the rule that an
atomic write needs a writable or shared address (§3.4), the owned-word
rule and borrows refused as stored values (§3.5), `@pause` and
`@cycles` (IF 3).

### 6.3 Data races in raw code

Raw code keeps today's rule: a non-atomic conflicting access is
undefined behavior (`atomics-tls.xml:28`). Debug mode
(`MLX_THREAD_CHECK=1`) adds arena-range attribution and the lock-order
graph, and reports to Observatory.

### 6.4 TLS: `threadlocal`, Mlx-native and arena-relative

Before step L2 `threadlocal` was E9001 (`lower.mlx:580-592`). The ABI is IF 9.1:
a thread's thread-local area lies **directly above its arena's end**,
`[r15, r15 + TLS_SIZE)`, with neither FS nor the C library. The
compiler's part (step L2):

- **Offsets and image.** The compiler assigns each `threadlocal var` an
  offset in the program's TLS image, which also gives the initial bytes
  (initializers are comptime, as the spec requires), and exposes the
  image through `@tlsImage()`.
- **Access.** A new LIR `tls_address` (arg0 = the offset) is emitted as
  `lea rax, [r15 + off]`; a load or store right after it fuses into
  `[r15 + off]`, as `emitGep` already fuses
  (`codegen/memory.mlx:176-200`). One instruction, as fast as
  FS-relative TLS. r15 stays the allocation limit, so values never
  reach the area.
- **The main thread.** In programs that declare a `threadlocal` (and
  only those), `_start` reserves 1 GiB + 8 + TLS_SIZE instead of
  1 GiB + 8; r15 is still base + 1 GiB + 8, and `_start` copies the
  image to `[r15]`.
- **Other threads.** std maps a thread's arena TLS_SIZE (rounded to a
  page) longer and copies the image at thread start (IF 9.2).
- **Semantics.** A `threadlocal` is per **arena**, not per OS thread,
  and the spec says so. Raw threads that never switch arenas share it.
  In task code it is per worker, not per task: R5 accepts reads and
  writes of plain or sendable thread-locals and refuses storing a LOCAL
  address or a borrow into one (E7008: it would survive the task on its
  worker and dangle after the reset).
- **Where it is not available** (E9001 stays): `--plugin` and
  `--stack-arena` (exports run on per-call arenas); `--shared` (two
  images' offsets would collide); aarch64 until L11; freestanding (the
  kernel: `emitFreestandingStart` takes r14/r15 from the loader,
  `emitter.mlx:166-186`, so `[r15, r15 + TLS)` lies outside the given
  region; per-CPU arenas are not defined, O6).
- **Why not FS:** std threads leave FS alone, so FS-relative TLS would
  alias the main thread's block; in linked programs FS belongs to the C
  library. The arena registers are already per thread and reserved.
- **As built** (SMART-THREADS step 9; spec `atomics-tls.xml`, `<TLS>`):
  - the offsets count from r15 - 8, which every arena with an area has
    page-aligned (a threadlocal aligned to A has 8 + offset a multiple
    of A); the order is the symbol store's (modules as loaded, then as
    declared); TLS_SIZE is rounded up to 8 and at most 65536, an
    alignment above 4096 is refused (E9001, at the name);
  - the image is every byte of the area (`__mlx_tls_image`, read-only,
    beside `__mlx_tls_size`); a function's, a string literal's or a
    constant table's address in it is an address word the image writer
    fills in, as in a constant table's image; a call's result or a
    variable's address as an initial value is E5001, and so are values
    known at compile time that the image writer does not fold (a named
    constant aggregate or an element of one, float arithmetic, a
    comptime call: a global refuses them with E9001);
  - `threadlocal` is followed by `var` alone (E2001 at any other word:
    the parser took `threadlocal const` and `threadlocal let` for
    `var`); a threadlocal of an untyped number with no type written is
    E9001 (it was laid out as 0 bytes);
  - a threadlocal in any module of the program's import closure, named
    in code or not, gives the program the area and the image (the
    layout is made at the first declaration, not from the `tls_address`
    left after optimizing, which only the gate scans): one std
    threadlocal would change every std program's `_start` (step 8
    weighs it before std has one);
  - `_start` copies the image up to its last byte that is not zero or
    the end of its last address word, whichever is later (`rep movsb`);
  - E9001 is given at the first `tls_address` left after optimizing, so
    a threadlocal used only in functions never called builds everywhere;
    a function's local threadlocal and an `export` or `extern` one are
    E9001 on every target;
  - `--shared` is refused because its exports run on the caller's
    arena, whose area is laid out for the caller's threadlocals.

---

## 7. Part 5: the per-thread value arena from the compiler's side

### 7.1 How emitted code reaches the arena today

On x86_64, through registers: r14 is the base (the fill word at
`[r14]`), r15 the end; both are set once in `_start` and reserved; an
allocation is 8 instructions with one `lock xadd` (about 20 cycles
uncontended). Shared arenas, as with today's raw workers, pay a
cross-core miss on that line on nearly every function (THREADS.md §2.1:
roughly 100-300 cycles). The only memory-addressed copy is DATA_ARENA,
for exports of linked programs (`labels.mlx:81-87`). On aarch64, through
a global and a helper call with an LDXR/STXR loop.

### 7.2 Per-thread arenas

- **Each thread has its own arena of the same shape**, in r14 and r15
  (IF 9.1, 9.2). The emitted allocation code is **unchanged**; only the
  registers' values differ. This needs C0 (`@arena`, `@arenaSwitch`) and
  S1, and no language rule: it works for raw threads before any of
  L0-L8 exists.
- **Cost:** per allocation the same 8 instructions, on a cache line
  only this core writes, because the fill word is alone on its line and
  the thread block starts at `base + 64` (IF 9.1).
- **A thread's stack overflow must fault.** A thread's stack has a
  hole below it, not terabytes of nothing as the start stack has, and a
  frame is entered with a bare `sub rsp`. A frame is its slots, and
  they are not small: `mlx4` has five frames above 32 KiB, Nebula
  thirty, four of those above 64 KiB, the largest 148,816 bytes (§1.4,
  an older compiler's binary; as built, SMART-THREADS step 3: Nebula 15,
  the largest 119,200;
  round 2 expected none). IF 9.1 splits the work: std makes the hole
  64 KiB, and the compiler touches every page of a frame above 32 KiB
  on entry, top down, in programs that contain an `@arenaSwitch` only
  (step C0). For a frame above 64 KiB **the probe is the only guard**:
  such a frame is larger than the hole. Without the probe a deep
  recursion on a worker could write into the next thread's thread-local
  area in safe code (the runtime critic's C11).
- **`@arenaSwitch` is the gate, so it is never dropped.** On brixOS the
  kernel has set r14 and r15 before the thread's first instruction, and
  std's entry calls `@arenaSwitch` with the values the registers hold
  (IF 9.2). The compiler treats the builtin as an optimizer barrier and
  never removes a call of it as redundant: its presence is what gives a
  program with std threads the frame probe.
- **Stacks.** A std thread's stack is 1 MiB by default; pool workers
  get 8 MiB, the start stack's size, because a join runs the awaited
  task on the joiner's stack (IF 9.1). std sizes its own frames from
  `mlx4 --report=frames`, which lists the frame size of every function
  asked for (and, with no argument, those above 32 KiB).
- **Dropping the `lock` prefix** (about 18 cycles back per allocation)
  becomes possible once an arena is private; it is not part of this
  work, because it changes single-threaded programs' code and linked
  programs' exports may run on C threads that share the main arena.
- **What the compiler adds:** the guarantee that makes the reset sound,
  per task and per run of an each body (§2.4). The reset itself, and
  the discard that bounds a worker's resident memory, are the
  runtime's (IF 9.6): a worker that stayed parked for 50 ms gives back
  what its tasks touched above the threshold, and that call waits for
  the processors that run the process; nothing is discarded between
  tasks.

### 7.3 Start code, turns, and the arena-releasing functions

- **`_start`:** byte-identical, unless the program declares a
  `threadlocal` (§6.4).
- **Thread start:** std's entry allocates nothing before
  `@arenaSwitch`; the compiler makes `@arenaSwitch` an optimizer
  barrier and never inlines a function that contains it.
- **`std.turns` and threads.** `turns.locate` finds one arena and
  caches it for the process (`turns.mlx:36`), and `turn` writes that
  arena's fill word. Called on another thread it would reset the wrong
  arena. The module is in the closure and cannot learn `@arena()` for
  two compiler generations, so the rule is: **no function of
  `std/src/turns.mlx` is reachable from a thread entry (E7015,
  `thread_check`)**. Threads and tasks use `std.thread.Turns` (IF 5.2),
  which works on `@arena()`, is `@local` (it cannot be carried to
  another thread) and `@sealed` (its mark cannot be forged). In a task
  `begin` takes the mark at the current fill, which is above everything
  the task received and above every frame of a join that is helping, so
  a turn releases nothing of anyone else's. It does release what the
  task itself made after `begin`: a value kept across `turn` is used
  after its release. That is the contract of turns on every thread and
  is O2 (f), not a new hole; round 2's "safe without a further rule"
  claimed more. Library code that turns the arena inside
  (`std/src/crypt/yescrypt.mlx`, `shacrypt.mlx`) moves to
  `std.thread.Turns` in S3 (V10).
- **A turn under tasks that read by reference (CP16).** A scope body
  that calls a turn with a mark older than a binding its tasks captured
  by reference frees that binding's arena values under them. **E7015
  (sema):** inside the *sequential* code of a scope literal S (its own
  statements and nested `@Block` and `@Scope` literals, not the bodies
  of nested task and thread literals), when some task literal of S
  captures by reference or carries a borrow (rows 4, 5, 7 of §5.5), a
  call that reaches an arena-releasing function (table T4) is refused,
  directly in sema for a direct call and through `thread_check`'s reach
  for callees. A scope that only starts Safe Threads (captures by move
  or copy) or tasks that capture by move or copy is not restricted, so
  a main loop that turns inside a scope with its long-lived threads
  compiles (round 1 refused it, and the runtime's root-scope trap would
  have trapped it). `parallel_*` need no extra rule: during the call
  the caller's thread runs only the primitive and helped bodies, which
  are thread-reachable.
- The runtime keeps a debug check behind this rule (IF 7).
- std.crash learns about threads through hooks that std.thread sets
  (SMART-RUNTIME 3.2).

### 7.4 Exports entered from C on a worker

IF 9.5. The export prologue is not changed in the first version: an
export of a linked program reloads the main arena as today, on every
thread. A callback from C on a std thread therefore runs on the main
arena and is foreign to std; it is outside the guarantee, behind the
`unsafe` that made the foreign call (V7). Round 1's fix through
mlxlibc's TCB in FS is dropped (R1.12): it made a C convention the
identity of an Mlx thread, needed an FS base for every std thread of a
linked program, and a raw thread with `tls = 0` would have faulted on
`fs:[8]` in the prologue. Round 0's "trust r14 when the block's magic
matches" was unsound (on entry from C, r14 is whatever the C caller
keeps there). The route back is the stack-range lookup of IF 9.5.

### 7.5 aarch64

IF 9.4. Until L11 there are no std threads on aarch64 (`@arenaSwitch`,
`spawnRaw` and `Scope.thread` are compile errors there, and std.task
runs tasks inline). Round 1's "threads share the global arena until
L11" is dropped: in that mode the main thread's turn frees what other
threads use. L11 reserves x28 and x27 in programs that contain an
`@arenaSwitch` (std.thread's start does); `__mlx_arena_alloc` then
bumps `[x28]` against x27, and others keep the global variant. Exports
behave as on x86_64.

### 7.6 Single-threaded programs

The gates and the identity check are IF 9.9. In short: every emission
and every whole-program check added here depends on a `threadlocal`, a
class-qualified type, a block literal, or the safe-thread regime (on
aarch64, L11's registers on an `@arenaSwitch`); a raw `@spawnThread`
triggers none of them. The rules that apply to every program (L0; the
casts, unions, T2 and T3 of L1) add no code and refuse only what the
spec forbids or what forges an address; the one check that would add
code, a tagged union's tag, is a marker that emits nothing outside the
regime (§4.7).

What changes for a program that adopts nothing:

- **its bytes: nothing, at every step.** Source that L1 refuses is made
  to compile by wrapping the cast, the union access, the T2 call or the
  T3 literal in `unsafe`, which gives the same code (probes
  `p_unsafecall_a`/`_b`, `lang3/p_lit_a`/`_b`). Round 2 claimed the
  same while turning the 59 `Turns = undefined` declarations into
  E7013, which would have rewritten them to calls; T3 no longer
  refuses `undefined` (§4.7);
- **its warnings:** W6002 (L0) and W7005 (L3) where it copies, drops
  twice or never, or writes atomically through a `const` view. Fixing
  one changes the program: a deleted `defer list.deinit()` removes a
  call that ran twice. Those programs leave the identity list as they
  are fixed.

---

## 8. Part 6: the plan

The one order of both sides' steps, with what each needs and provides,
is **IF 10**. This section is the content of the compiler's steps. Every
step builds and passes alone:

- the existing runtime tests;
- `tools/check_bootstrap.sh` (the previous canonical compiler builds
  the closure; `mlx0` parses it);
- `tools/ensure_compiler.sh`, with a new feature probe per step,
  following `enforces_unsafe` (`ensure_compiler.sh:825-831`);
- `tools/check_threads_identity.sh` (IF 9.9);
- `mlx-codemap layers`, `cycles` and `unresolved` on the touched files.

Before each change, `mlx-codemap callers`/`refs` lists the touched
functions (CLAUDE.md). Fixtures go in `tests/threads/`. Refused programs
are checked as `mlx4 --quiet FILE -o /dev/null` with a grep for the code
and the message.

**What does not wait.** C0 and L2 (with the kernel's K1, K2 and std's
S1) give native kernel threads, raw threads on them, an arena per
thread and thread-local variables. They use no rule of this document:
`spawnRaw` is a plain function until L1, and nothing in S1 needs a
class, a borrow or a block. L0 is independent of everything (sema
tracks `unsafe` by itself, §3.7) and may land first. The rules (L1, L3,
L4) are needed only from S2 on, and the task rules (L5-L8) only from S3
on.

**Where the early fixtures run.** C0's and L2's runtime fixtures need a
second thread, and before S1 the only way to one is `@spawnThread`,
Linux's clone. So they run **on Linux first**; on brixOS both steps are
first tested with S1, through `std.thread.spawnRaw` on call 86. The
compile-only and single-thread parts (the builtins, `[r15 + offset]`,
the probe's code) are checked on both targets from the start.

**C0: the builtins** (`@arena`, `@arenaSwitch`, `@pause`, `@cycles`; IF
3). Two LIR opcodes (`pause`, `cycles`) and the arena pair; no rule.
`@arenaSwitch` is E9001 on aarch64 (as built: where a function that
survives holds one, SMART-THREADS step 3), is an optimizer barrier, and
is never removed as redundant (§7.2). And the frame probe of IF 9.1: in a
program that contains an `@arenaSwitch`, a function whose frame is
above 32 KiB touches each of its pages on entry, top down.
`mlx4 --report=frames [NAME...]` lists frame sizes: of the functions
named, or of every function above 32 KiB. Such frames exist (§1.4): in
Nebula thirty functions get the probe, up to 37 page touches a call (an
older compiler's binary; as built 15, up to 30 touches: SMART-THREADS
step 3).

| Kind | Fixture | Expected |
|---|---|---|
| runs | `threads/arena_switch_runtime.mlx`: map a second arena, switch, allocate, switch back; the first arena's fill is unchanged | exits 13 |
| runs | `threads/cycles_pause_runtime.mlx`: `@cycles()` grows across `@pause()` | exits 13 |
| runs (Linux; brixOS with S1) | `threads/stack_hole_runtime.mlx`: a thread on a stack with a 64 KiB hole below recurses until it faults; the mapping below the hole is unchanged (the fault's report names the thread). A second case enters one function with a 160 KiB frame at the stack's last page | the crash report, not a silent write |
| report | `--report=frames` on `projects/nebula` | lists 30 functions above 32 KiB, the largest 148,816 bytes. As built (SMART-THREADS step 3): 15, the largest 119,200; the 30 were a binary of an older compiler |
| identity | programs that use none of them | byte-identical |

**L0: ownership conformance** (§4.2).

- The copy rule in the declaration paths (`control_flow.mlx:79-82`,
  `declarations.mlx:1996-1999`), the call argument path, assignment,
  aggregate literals, tuples, `o.?`, by-value receivers, `for` over
  elements; `@move(x).f()` evaluated once.
- The drop rule: fresh values consumed; explicit `deinit` as a move;
  assignment to an empty target; no `try` after a moved argument;
  `defer` uses.
- The move states per path, with `&&`/`||` and the loop head's merge;
  the stray E6001 at a reinitialization removed.
- The "inside `unsafe`" answer (§3.7); `@bitCast` of non-copyable types.
- W6002 for today's types; `tools/check_copies.sh` counts it over every
  program in `build.mlx`; std's explicit `deinit` calls (110 were
  estimated; as counted when L0 was built, std/src has 78 `.deinit()`
  calls, 29 of them places the rules warn of in some program's closure
  and 2 taken as moves) and whatever the count shows are fixed before
  L6 in std's thread-reachable code, and program by program after that.

| Kind | Fixture | Expected |
|---|---|---|
| refused | `threads/e6002_argument.mlx` (probe `p_argcopy2`), `e6002_deref.mlx` (`p_derefdup`), `e6002_index.mlx` (`p_idxcopy`), `e6002_assign_literal.mlx` (`p_assigncopy`), `e6002_optional_payload.mlx` (`p_optcopy`), `e6002_receiver_by_value.mlx` (`critic2/p_receiver`), `e6002_for_by_value.mlx` (`critic2/p_foreach`) | W6002, then E6002 |
| refused | `threads/e6002_explicit_deinit.mlx` (`critic2/p_explicitdeinit`: the second use after `o.deinit()` is E6001; `p.*.deinit()`, `Owner.deinit(&o)`, `const f = Owner.deinit` and a field's `deinit` outside the type's own are E6002; `p_guarddouble`'s shape) | W6002, then E6002 / E6001 |
| refused | `threads/e6002_unbound_result.mlx` (`critic2/p_tempdrop`, `p_guardleak`: `_ = lock()`, a bare `make(4)`, `_ = pair()` of a struct that holds one, `@discardError` of an `!Owner`, an `!Owner` bound without `try`). As built without `make(1).peek()`: with `self: *Self` typing refuses it already (MLX-E4001, a fresh value has no address), and with `self: Self` the fresh value is passed by value, which the rule allows (`drop_once_runtime`) | W6002, then E6002 |
| refused | `threads/e6002_assign_over_live.mlx` (`critic2/p_looppost`: an assignment over an initialized owner, and in a loop whose head state is *maybe*) | W6002, then E6002 |
| refused | `threads/e6001_move_in_loop.mlx` (probe `c1/p_moveloop`) | W6002, then E6001 "moved inside a loop" |
| refused | `threads/e6001_conditional_reinit.mlx` (probe `p_condreinit`), `e6001_move_in_and.mlx` (`lang3/p_logic` with a use after the `if`) | W6002, then E6001 "moved on one path only". As built `e6001_move_in_and` is E6001 at once: its use lies after the `@move` in the order of the text, which the compiler refused before ("use of moved value"), and what was refused stays an error, with the path's message |
| refused | `threads/e6002_bitcast_outside_unsafe.mlx` (added when built: `@bitCast` to and from a non-copyable type outside `unsafe`, and the same inside an `unsafe` block and an `unsafe { expression }`, where nothing is said) | W6002, then E6002 |
| refused | `threads/e6001_try_after_move.mlx` (`critic2/p_trymove`), `e6001_defer_uses_moved.mlx` (`critic2/p_deferuse`) | W6002, then E6001 |
| refused | Added by the review of L0: `threads/e6001_after_loop_move.mlx` (a use, and a second `@move`, after a loop that moved the binding: the after-loop state is the merge of the head and the breaks, so *maybe*) and `e6001_after_defer_move.mlx` (a use after a `defer` or `errdefer` whose body moved the binding) | the move W6002, the use E6001 at once (the order of the text refused it before) |
| refused | Added by the review of L0: `threads/e6002_deinit_not_own.mlx` (a module's function named `deinit`, and another type's `deinit`, calling a field's `deinit` of a value they are given), `e6002_field_by_path.mlx` (a field dropped in every arm of the type's own `deinit`: nothing said; dropped again after a branch that dropped it: refused), `e6002_deinit_twice_in_loop.mlx` (`o.deinit()` at two places of a loop: no place a move, the program as before), `e6002_binding_limit.mlx` (97 non-copyable bindings at once: the walk says where it stops) | W6002, then E6002 |
| runs | Added by the review of L0: `threads/move_first_met_runtime.mlx` (a copyable local and a loop's capture moved with `@move` in a loop whose body is read twice: no diagnostic, as before L0) | exits 13 |
| runs | `threads/move_branches_runtime.mlx`: a move in both arms (`p_moveelse`), a move after an arm that moved and returned (`r2/p_moveret`), a move followed by `break` in a loop (`r2/p_movebreak`), `o.deinit()` then a reinitialization per iteration (`r2/p_movereinit`, written with the drop rule): one deinit a value | exits 13 |
| runs | `threads/drop_once_runtime.mlx`: `o.deinit()` early and no second drop; `@move(o).consume()`; `for *o in arr`; a field dropped in the type's own `deinit`; a fresh value passed by value | exits 13 |
| runs | `tests/219_autodrop_reinitialize_runtime.mlx` | unchanged, and no diagnostic printed |
| identity | programs without W6002 | byte-identical |

**L1: the raw boundary** (§4.7, §6.1).

- `unsafe fn` and its type; E7004 for calls and coercions; lowering
  marks the instructions of `unsafe` blocks. (As built at L1's head
  start: no mark is stored. An instruction's flag word is full where it
  matters (`cmpxchg`), and every instruction has its module and offset
  already (`lir.sourceOf`), for which `unsafe_boundary.insideUnsafe`
  answers from the module's `unsafe` ranges, kept for the whole compile.
  The first reader, `thread_check`, asks there, and that step tests it;
  until then nothing reads a mark.)
- `@spawnThread`, `@arenaSwitch` and `@alignCast` need `unsafe`; the six
  spawn sites are migrated; W7004 on brixOS targets.
- `@bitCast` from or to an address-bearing type, and the members of
  address unions: E7004. (The tag check of tagged unions comes with the
  regime it is gated on, in L6; until then no program runs a task or a
  Safe Thread.)
- Tables T2 and T3 (IF 4) with their migrations, all of them wrapping:
  `turns.usedBy`, `turns.idle`, `turns.active` added to `std.turns`
  (plain functions, closure-safe) for the call sites that prefer a
  function to an `unsafe` block.
- The `blocking(K)` modifier parsed and recorded (enforced in L8), so
  that std can carry its marks from S2 on.
- `mlx4 --report=raw-wrappers`, `tools/check_raw_wrappers.sh` and the
  first baseline.

| Kind | Fixture | Expected |
|---|---|---|
| refused | `threads/e7004_spawn_outside_unsafe.mlx` (probe `spawn.mlx`), `e7004_unsafe_fn_call.mlx`, `e7004_unsafe_fn_pointer.mlx` (CP17) | E7004 |
| refused | `threads/e7004_fillword.mlx` (CP7), `e7004_heap_pointer.mlx` (probe `c1/p_heapforge`, first half) | E7004 "table T2" |
| refused | `threads/e7004_heap_fields.mlx` (`gpa.init(...)` then `h.freeLists[0] = ...`), `e7004_turns_literal.mlx` (probe `p_turnsforge`) | E7004 "table T3" |
| refused | `threads/e7004_aligncast.mlx` (`lang3/p_aligncast`, `p_alignconst`), `e7004_bitcast_address.mlx` (`critic2/p_bitcast`, `p_bitcast2`; a `@bitCast` to a `Turns`) | E7004 |
| refused | `threads/e7004_union_member.mlx` (`critic2/p_union`, `p_unionptrs`, `p_constcapture`; `lang3/p_unionaddr`, `p_fnforge`), `e7004_tagged_union_store.mlx` (`lang3/p_tagstore`, `p_tagaddr`) | E7004 |
| warns | `threads/w7004_spawn_brixos.mlx` (`--target=x86_64-brixos`) | W7004 |
| report | `--report=raw-wrappers` on `tools/codemap/main.mlx` | lists `std/src/turns.mlx:197:fillWord` with its chain and `(table T2)`; does **not** list `heapAlloc` |
| runs | 298, 315, 390; `threads/unsafe_fn_runtime.mlx`; `threads/blocking_modifier_runtime.mlx` (a local named `blocking` beside a `blocking(join) fn`); `threads/turns_undefined_runtime.mlx` (`var t: turns.Turns = undefined`, `begin`, `turn`: unchanged) | exit as before / 13 |
| identity | the identity list, the WebKit port, the desktop and the compositor among them, after the wrapping edits | byte-identical |

**L2: `threadlocal`, arena-relative (x86_64 executables).**
`lower.mlx:580-592` lowers threadlocal globals to `tls_address`;
`codegen/memory.mlx` emits it; `_start` gets the conditional TLS area;
`@tlsImage`; spec `atomics-tls.xml` gets the ABI.

| Kind | Fixture | Expected |
|---|---|---|
| runs (Linux; brixOS with S1) | `186` (becomes a runtime test): two threads on arenas of their own increment their own `counter`; the main thread's stays 0. With S1: through `std.thread.spawnRaw`. Before S1: the fixture maps two arenas with the TLS area by hand, `@arenaSwitch`es first thing in each `@spawnThread` child and copies `@tlsImage()` above the new r15 | exits 13 |
| runs | `threads/threadlocal_main_runtime.mlx`: the main thread reads and writes its own; `_start` reserved the area | exits 13 on both targets (as built: run on Linux; for brixOS `_start`'s bytes are checked, `tests/run_threads.sh`) |
| refused | `threads/threadlocal_runtime_init.mlx` | E5001 |
| refused | `threads/threadlocal_plugin.mlx` (`--plugin`), `threads/threadlocal_freestanding.mlx` | E9001 |
| identity | programs without `threadlocal` | byte-identical |

As built (SMART-THREADS step 9): `186` starts each thread's counter at 5
(the image), the main thread adds 2 and finds 7, each child counts a
million and ends at 1,000,005, all three at their own address; it runs
on Linux, by hand (step 8's `spawnRaw` is not there yet). The fixtures
added: `threadlocal_address_tail_runtime.mlx` (an image that ends with
an address word), `threadlocal_dead.mlx` (refused nowhere),
`threadlocal_local.mlx`, `threadlocal_export.mlx`,
`threadlocal_limit.mlx` (E9001), `threadlocal_variable_address.mlx`
(E5001); after round 1 of the merge's review `threadlocal_untyped.mlx`
(E9001), `threadlocal_named_table.mlx` and
`threadlocal_float_arithmetic.mlx` (E5001), `threadlocal_const.mlx` and
`threadlocal_keyword.mlx` (E2001); `threadlocal_plugin.mlx` is refused with `--plugin`,
`--plugin --stack-arena` and `--shared`, `threadlocal_freestanding.mlx`
for x86_64-freestanding and aarch64-linux.

**L3: classes in the type system.**

- Parser and resolve for the qualifiers and markers; `classOf` and the
  depth check; `@threadClass`, `@isSendable`; the coercions; E7007,
  E7009 with R6's rule, E7010, E7011 (with union members and
  class-qualified many-pointers), E7013 (fields, literals, `undefined`,
  non-`pub` methods; homes); `@shared` places; atomics on `@shared(*T)`
  and on owned words; W7005; module-level initializers through `init`
  (§3.4 (7)); the L0 rules as errors for class-qualified types;
  `std.mem.SharedAllocator`.

| Kind | Fixture | Expected |
|---|---|---|
| refused | `threads/e7009_write_immutable.mlx`, `e7010_immutable_to_mut.mlx`, `e7010_local_to_immutable.mlx` (with the address of a local array literal, `critic2/p_arraylit`) | E7009, E7010 |
| refused | `threads/e7009_owned_through_const.mlx` (C2.5: `fn poke(self: *const Self) -> *u64 { return self.*.p }` with `p: @owned(*u64)`; a write `self.*.p.* = 1`; the same through a `Frozen`'s `@immutable` address) | E4001 at the return, E7009 at the writes |
| refused | `threads/e7007_shared_direct.mlx` (`hits += 1`), `e7007_shared_copy.mlx` (CP5), `e7007_owned_atomic_load.mlx` (CP6) | E7007 |
| warns | `threads/w7005_atomic_through_const.mlx` (probes `p_atomconst`, `p_atomglobal`) | W7005, later E7007 |
| refused | `threads/e7011_shared_holds_local.mlx`, `e7011_shared_in_const.mlx`, `e7011_owned_pointee_local.mlx` (R1.7: an `@owned(*Node)` with `Node = struct { view: []u8 }`), `e7011_global_owner.mlx`, `e7011_guard_in_field.mlx` | E7011 |
| refused | `threads/e7011_union_member.mlx` (C2.2: `union { a: []u8, b: @immutable([]const u8) }`, `union { bytes: [16]u8, s: Sealed }`, a union with an owner member, `critic2/p_unionowner`), `e7011_owned_many_pointer.mlx` (an `@owned([*]u8)` field in an unsealed type) | E7011 |
| refused | `threads/e7013_sealed_literal.mlx` (probe `priv/main1.mlx` with `@sealed`), `e7013_sealed_undefined.mlx` (`var h: Sealed = undefined` outside its home), `e7013_sealed_method.mlx` (C2.1: `critic2/mod/main2.mlx` with `@sealed`: a non-`pub` method and associated function from another module; the same from a file under the type's directory compiles), `e7010_owned_undefined.mlx` | E7013, E7010 |
| refused | `threads/e6002_class_qualified.mlx` (R1.7: `keep(box); keep(box)` with a test owner; `g.deinit(); g.deinit()`; `_ = lock()`), `e6002_class_qualified_rules.mlx` (each of L0's rules, added at the join: the rules of `deinit`, of a receiver by value and of a loop still warned, or said nothing, there) | E6002 / E6001, not W6002 |
| refused | `threads/e6008_module_value.mlx` (§3.4 (6)), `e7004_class_cast.mlx` and `e7004_class_cast_generic.mlx` (§4.2), added at the join | E6008, E7004 |
| runs | `threads/shared_atomic_runtime.mlx`: `@atomicRmw` on `&hits`; a `const` struct with a `@shared(u32)` field changed through `*const` | exits 13 |
| runs | `threads/global_init_runtime.mlx`: a module-level `var m = TestLock(u64).init(5)` whose `init` is one `return` of a literal (probe `p_globalinit` is E9001 today) | exits 13 |
| runs | `threads/thread_class_runtime.mlx`: `@threadClass` of 14 types, among them a block type and `@local(struct { x: u64 })` (local), `std.ArrayList(u32)` (local: its Allocator), a test owner over a `SharedAllocator` (transferable) | exits 13 |

**L4: borrows (R4) and owned types.**

- `sema/borrows.mlx` (§4.3), with the owner-result rule and the marks
  per instance; `escape.mlx`'s `RETURNED` and facts accessor;
  `thread_check`'s borrow-argument part; the inlining limit;
  `std.owned.Box(T)` and `List(T)`; `std.ArrayList` untouched by R4.

| Kind | Fixture | Expected |
|---|---|---|
| refused | `threads/e6008_move_while_borrowed.mlx` (`alias.mlx` with a Box; `box.deinit()` while a view is in scope), `e6008_mutate_while_borrowed.mlx` (CP14 with `std.owned.List`), `e6008_through_other_borrow.mlx` (R1.7: `const p = &list; const v = list.items(); p.*.append(7)`), `e6008_same_call.mlx`, `e6008_two_mutable.mlx` | E6008 |
| refused | `threads/e6007_assign_borrow.mlx` (`keep = list.items()`; `a[0] = box.get()`), `e6007_borrow_escapes_call.mlx` (`stash(list.items())`, the message names `saved`), `e6007_owner_from_borrow.mlx`, `e6007_launder_array.mlx` (R1.6, written with declarations: `one[0..]` and `view[0]` are borrows, the store into a global is refused) | E6007 |
| refused | `threads/e6007_owner_wraps_borrow.mlx` (C2.3: `fn make()` returning `TestMutex(@shared(*u64)).init(&hits)`; a `TestMutex(@immutable([]const u8)).init(data.get())` that is then moved and returned; a user `wrap(v) -> Holder` with a non-copyable `Holder`, also around `&v[0]`; `wrap(f: *const Frozen(X))` that returns an owner around `f.get()`; the by-value `Ctx.{ .f = &frozen }` route) | E6007 at each move, send and return |
| refused | `threads/e6007_generic_instance.mlx` (C2.6: `fn keep(comptime T: type, v: T)` stores `v`; called with `T = u64` it compiles, with a borrow argument it is refused, in one program) | E6007 for the one instance |
| refused | `threads/e6008_block_same_call.mlx` (K4: `each(&list, \|x\| { list.append(...) })`: the block's use of `list` is a borrow in the call's argument list beside `&list`). In `tests/run_borrows.sh` | E6008 |
| runs | `threads/owned_box_runtime.mlx`: a Box moved through three functions, borrowed in blocks, deinit counter 1 | exits 13 |
| runs | `threads/borrow_binding_runtime.mlx`: a struct literal holding two borrows as a declaration's initializer; a test owner's `clone()` kept in an outer `var` and moved; a `TestMutex` around a borrowed address used where it is declared | exits 13 |
| identity | every existing program (no class-qualified type) | byte-identical, no new diagnostic |

**L5: sequential blocks.** Parser (literals, a block as an argument,
trailing block, the flag, the `|` lookahead, heads), AST, `Kind.block`,
`sema/blocks.mlx` for `@Block` (typing, inference, second-class),
`ir/lowering/blocks.mlx`, E4016, E6009 for a `@Block` that moves a
capture.

| Kind | Fixture | Expected |
|---|---|---|
| runs | `threads/block_foreach_runtime.mlx` (a sum through a by-reference `var` capture), `block_trailing_runtime.mlx` (`each(list) \|x\| { ... }`, `withFile(path) \|f\| { ... }`), `block_argument_runtime.mlx` (`run(3, { ... })` and `run(3, \|\| { ... })` are the same), `block_heads_runtime.mlx` (`if ready() { }`, `while f() { }`, `for x in g() { }`, `match h() { }`, `a \| b \| c`, and a `@noncopy(struct) { ... }` declaration keep their meaning), `block_infer_runtime.mlx` | exits 13 |
| refused | `threads/e4016_store_block.mlx` (probe `blk.mlx`), `e4016_block_to_plain_fn.mlx` (probe `trail.mlx`), `e4016_break_out_of_block.mlx`, `e4016_block_takes_block.mlx` (R1.1: `@Block(fn(@Block(fn() -> void)) -> void)`) | E4016 |
| refused | `threads/e6009_block_moves_capture.mlx` (R1.5: `each(items, \|x\| { give(@move(b)) })`; the same with `b.deinit()`), `e6008_block_mutates_borrowed.mlx` (R1.5: a `@Block` appends while a view is in scope) | E6009, E6008 |

**L6: task, each, thread and scope blocks; table T1; std.task's API
with a serial implementation.** Requires std's thread-reachable code
free of W6002 and W7005; in a program in the regime they are errors
(§4.2).

- The kinds; T1 and E4016 for a task-kind parameter elsewhere, per
  instance; extents (§5.4); the capture table (§5.5); result and item
  sendability; `__drop` and `__result_drop`; names; the sealed `Scope`;
  the sugar; E7015; the regime gate: W6002 and W7005 as errors, and the
  `tag_check` marker of §4.7 (lowering, the no-op rewrite outside the
  regime, the compare and trap inside it).
- `std/src/task.mlx` with IF 5.1's API and a **serial reference
  implementation**: a task runs at its join, or at the scope's end, on
  the calling thread; `parallel_*` run inline; cancellation and drops
  follow the protocol. `Scope.thread` starts a real thread on S1's raw
  layer (its body may wait for the scope body) and the scope's end
  cancels and joins it. Every language fixture then passes alone; the
  runtime's S3 replaces the implementation behind the same API, and the
  same fixtures run concurrently.
- **R5:** W7002 for task and each entries, which run serially until S3 (L7 makes it E7008);
  **E7008 and E7012 for thread entries from this step** (the runtime
  critic's F9: a Safe Thread is concurrent from the day it exists, so
  it never runs under a rule that only warns). S3 needs L7 (IF 10).

| Kind | Fixture | Expected |
|---|---|---|
| runs | `threads/task_scope_sum.mlx`: two tasks and a `parallel_for_at` over 64 result slots | exits 13 |
| runs | `threads/task_error_cancels.mlx` (one task fails; siblings see `checkpoint()` fail; the scope returns that error; every deinit counter is 1), `task_cancel_before_start.mlx` (moved captures dropped once by `__drop`), `task_local_mutex.mlx` (CP3: a `const` test mutex captured by reference by 16 tasks), `parallel_for_tiles.mlx` (4096 `u32` tiles filtered in place, checked against a serial run), `thread_copy_capture.mlx` (CP9's shape: a `const` table copied into a `@Thread`), `thread_two_ends.mlx` (§5.11: a `Shared` test channel cloned, one owner moved into the thread) | exits 13 |
| refused | `threads/e4016_scope_param.mlx` (R1.1: `fn relay(s: *const task.Scope, body: @Scope(...))`), `e4016_task_param.mlx` (R1.1 and R1.4: `fn run(body: @Task(fn() -> void), ...)`, `fn fanOut(s, body: @Task(...))`), `e4016_task_param_generic.mlx` (C2.6: `fn relay(comptime B: type, body: B)` with `B = @Task(fn() -> void)`), `e4016_free_spawn.mlx` (CP8), `e4016_capture_block.mlx` (CP2) | E4016 |
| refused | `threads/e6001_no_extent_moves.mlx` (R1.1: `ctx.s.spawn { ... &hits ... }`, and a spawn on a `*const Scope` parameter: with no extent `hits` is moved into the task, and its later use is E6001) | E6001 |
| refused | `threads/e6009_each_move.mlx` (CP1), `e6009_write_capture.mlx` (`var n = 0; s.spawn { n += 1 }`) | E6009 |
| runs | `threads/task_owns_moved_capture.mlx` (R1.7: `s.spawn { box.getMut().*.n = 1; return box.get().*.n }` with a moved-in owner) | exits 13 |
| refused | `threads/e6001_spawn_move_in_loop.mlx` (R1.4: `while ... { _ = s.spawn { consume(@move(box)) } }`) | E6001 |
| refused | `threads/e7006_capture_slice.mlx` (V12: a `[]const u8`, a `std.ArrayList`, `const v = list.items()`; the message names the ways through), `e7006_result_local.mlx`, `e7006_items_local.mlx` (R1.3: `Job = struct { out: *u64 }`), `e7006_borrow_inside_extent.mlx` (R1.7: `const v = frozen.get()` with `frozen` declared inside the scope), `e7006_move_borrow_owner.mlx` (C2.3: a test mutex around a borrowed address, declared inside the scope, captured by a task and by a thread) | E7006 |
| refused | `threads/e6008_move_captured_mutex.mlx` (CP3), `e6007_handle_escapes.mlx`, `e6007_handle_array.mlx` (round 1's CP10, now V2), `e6007_task_returns_borrow_owner.mlx` (C2.3: a task returns a test mutex built around a captured borrow), `e7013_scope_literal.mlx`, `e6007_send_task_local_shared.mlx` (CP4) | E6008, E6007, E7013 |
| refused | `threads/e7015_turn_in_scope.mlx` (CP16), `e7015_turns_in_task.mlx` (a task reaches `std.turns.begin`) | E7015 |
| refused | `threads/e6002_regime.mlx` (a program with a task literal and a W6002 site in a reachable function), `threads/e7008_thread_global.mlx` (a `@Thread` body reaches a written global: an error in L6 already) | E6002, E7008 |
| runs | `threads/turn_beside_threads.mlx`: a scope that starts a Safe Thread and runs a `std.turns` loop in its body, on the main thread | exits 13 |
| runs | `threads/tagged_union_check_runtime.mlx` (C2.2: `critic2/p_uniontagged` in a program with a task literal): the active member's reads work; the inactive member's read traps | exits 13; a trap with a crash report |
| identity | `threads/tagged_union_plain.mlx`: the same reads in a program with no task or thread literal | byte-identical to the build before L6 |
| warns | `threads/w7001_large_capture.mlx` (and `w7002_task_global.mlx` until L7, which makes it `e7008_task_global.mlx`) | W7001 |

**L7: R5 strict for tasks too (E7008), and the migration of
thread-reachable globals.** The write sets (with mutable `&g` and atomic
operands), never-written detection, the rule for globals of LOCAL
class, E7012; `mlx-codemap threads PROGRAM` (IF 9.8). Migration
patterns: a lazily built table → `std.sync.Lazy(T)` or a comptime
table; a lock word or counter → `@shared`; a cache → a Mutex, or
`threadlocal`; state under a `Lock` of its own → `@shared(T)` accessed
in `unsafe`; the closure modules' globals inside `unsafe` (SMART-RUNTIME
5.2).

| Kind | Fixture | Expected |
|---|---|---|
| refused | `threads/e7008_task_global.mlx` (the message shows the chain), `e7008_address_taken.mlx` (CP15), `e7008_atomic_const_view.mlx` (R1.7: a `var` written only by an atomic through a view), `e7008_const_local_ptr.mlx` (`const p: *u64 = &counter`), `e7008_fnptr.mlx`, `e7008_unsafe_outside_closure.mlx` (C2.8: a written global of a user module read by a task inside `unsafe`) | E7008 (the third: E7007 at the atomic) |
| runs | `threads/e7008_never_written_ok.mlx` (with a `const NAME: []const u8` and a `const` table of strings read by tasks: C2.8), `threads/task_allocates.mlx` (a task allocates on the process heap: the closure's globals are inside `unsafe`), `threads/shared_under_lock.mlx` (a `@shared(Table)` global accessed in `unsafe` under a test lock) | exits 13 |
| refused | `threads/e7012_foreign_call.mlx` | E7012 |
| report | `mlx-codemap threads` on `threads/task_allocates.mlx` | per entry: the globals by class, the `unsafe` blocks, the extern functions, the unsealed types (O2 (b)) and the functions that index a `[*]T` (O2 (d)) |

**L8: the deadlock rules, with the runtime's typed std.sync (S2).** The
guard markers; kinds and levels in `thread_check`; E7016, E7017, E7018.
(Built. The three that run end in `_runtime`; a channel's and a region's
LOCAL element is refused by std's own words, `tools/check_std_sync.sh`,
and not by E7006, so the two fixtures of that name are not there.)

| Kind | Fixture | Expected |
|---|---|---|
| refused | `threads/e7016_join_under_guard.mlx`, `e7016_parallel_under_guard.mlx` (R1.9), `e7016_block_under_guard.mlx` (R1.9: `withLock`), `e7016_drop_under_guard.mlx` (R1.9: a test type whose `deinit` is `blocking(sibling)`, declared after a guard) | E7016 |
| refused | `threads/e7017_relock.mlx`, `e7017_order_through_call.mlx`, `e7017_bounded_under_leaf.mlx` | E7017 |
| refused | `threads/e7018_channel_in_task.mlx` (CP13), `e7018_pipeline_of_tasks.mlx` (SMART-RUNTIME 2.2's stage and source), `e7018_mark_hides_wait.mlx` (a `blocking(bounded) fn` that calls `receive`), `e7018_unmarked_raw_wait.mlx`, `e7018_wait_inside_unsafe.mlx` (C2.8: an undeclared function calls `receive` inside an `unsafe` block; a task reaches it) | E7018 |
| runs | `threads/mutex_counter.mlx` (16 tasks × 10⁵ increments under a local `const` Mutex), `mutex_early_unlock.mlx` (C2.1: `g.deinit()` before a `parallel_for`: no E7016, one unlock), `nested_parallel.mlx` (`parallel_for` inside a task), `frozen_share.mlx`, `region_send.mlx` | exact / 13 |
| refused | `threads/e6007_guard_escapes.mlx` (CP11), `e6001_guard_after_deinit.mlx` (C2.1: `g.deinit(); g.data().* += 1`), `e6002_guard_discarded.mlx` (C2.4: `_ = m.lock()`), `e7006_send_guard.mlx`, `e7006_channel_local.mlx`, `e7006_region_local.mlx` | E6007, E6001, E6002, E7006 |

**L9: Observatory.** Names in the symbol table (L6); the `.mlx_tasks`
section; `mlx-codemap tasks PROGRAM` with the runtime's O1; `crashes`
grouped by task. Test: `tools/check_crash_report.sh` gets a case where a
trap inside a task names `path:line:task` and the worker. *As built*
(step 29, 2026-12-30): `object/task_table.mlx` writes the section after
the line table, from the lowering's list of block literals, for x86_64
executables; `std.taskwatch.literals` reads it. Table T1 has two rows more
for it, std.sync's `says` and `takesLock` (`sync/watched.mlx`), which hand
a lock's address to the watch.

**L10: Nebula, the first user.**

- `core/device.mlx` gains `claimTiles(target, source, mask, area) ->
  TileClaim`, a `@local @sealed` value made in audited `unsafe`: on the
  calling thread every tile in the area is made the device's own (copy
  on write, memento noted, `refs == 1` asserted) and a job list
  `[]TileJob{ key, pixels: @owned(*[4096]u32), source: @immutable(...) }`
  is built (the owned pointers and the source views are minted in
  `unsafe`; `@owned` here means "unique for the claim"). Its `deinit`
  settles: tiles that came out uniform or unchanged are dropped.
- The caller then writes `task.parallel_for(TileJob, claim.jobs(),
  |job| { filterInto(job, p, margin, locked) })` itself, because a user
  function cannot take the body (V1). `TileJob` is sendable (owned and
  immutable addresses only), `claim.jobs()` is a borrow of the claim,
  and `job` is a block parameter, so a body cannot keep a view in a
  global or send it (E6007). A body gets `job: *TileJob`, so
  `job.*.pixels` is writable for that one job; through a `*const
  TileJob` it would be `*const [4096]u32` (R6).
- This is a **trusted partition, not a proof**: the claim-and-settle
  protocol (no `refs` change while workers run) is what makes the
  minted views immutable and the pixels unique, and it lives in one
  audited type.
- The filter bodies' lookup tables move to `Lazy` or comptime (L7); the
  tile pool stays the calling thread's, and R5 reports a body that
  reaches it. Nebula's frames above 32 KiB (15 as built, SMART-THREADS
  step 3; 30 in an older compiler's binary) get the probe (C0).

*As built* (SMART-THREADS step 24): the claim takes new tiles and puts
them into the device when it settles, so no tile is made the device's
own first and the old ones may be read all the while; the job has no
address in it a body could take (`block()`, `write(...)`, `fill(...)`,
`fail()`); the source and the mask are captured
(`@immutable(*const View)`, by value, 5.5 row 5); `settle() -> bool`
before `deinit` says whether memory was enough.

Tests: Nebula's `projects/nebula/test.sh` with filters compared pixel
for pixel against a serial run, and a scaling benchmark at
`-smp 1/4/16`.

**L11: aarch64** (IF 9.4). Tests: the L2, L6 and L8 runtime fixtures
under `tools/aarch64_linux_emulator.py`.

**L12: the first relaxations**, in the order measurements suggest:
**V12 first** (a `const` borrow of an owner captured into an extent:
the rules it needs, R4 (d′), the depth check and R6, exist after L4;
built as step 28, with the nine things its review found: SMART-THREADS.md
4.4, G2-REVIEW.md),
then V5 (moves out of payloads; the error and payload captures, whose
head lookahead §5.1 already has; with them V14), V2 (handles in local
arrays), V1 (forward-only task parameters), V13, V3 (field drops,
free-standing safe threads), V8, V9, V6, V7, V4. Beside them, not
relaxations but closures the owner may want: private methods for every
type (§3.1), a diagnostic for O2 (e) from `escape.mlx`'s facts.

### 8.1 Risks

1. **Soundness holes in the seams.** Generic instances (classes, borrow
   marks and T1's restriction per instance; errors name the
   instantiation chain); function pointers in R5 and the blocking kinds
   (a type-based approximation of the targets; `@ptrCast` of function
   pointers is `unsafe`); `escape.mlx`'s precision (sound but
   conservative, so false E6007s; the escape hatch is `unsafe`); the
   tables (a fixture per row); the list of §2.1, which is an
   enumeration (a fixture per row, and a new builtin must be placed in
   it). Mitigation: one refused fixture per rule and per seam (§10 is
   the list), and an adversarial review of `sema/borrows.mlx`,
   `sema/blocks.mlx` and `thread_check.mlx` before L6. The rules were
   chosen so that each check is local or one table lookup; three rounds
   of critics broke the inferred ones, and the round-2 critic's five
   holes were all in what was *not* restricted yet.
2. **Migration volume.** L0: `std.ArrayList` and `std.HashMap` are
   non-copyable, so W6002 reaches their 322 and more uses; about 110
   explicit `deinit` calls are known, the copies and discarded results
   are counted when the check exists. The regime gate keeps this from
   blocking L6 for any program but those that adopt tasks. L1: wrapping
   only (T2 and T3's call sites, IF 4; about 35 untagged unions'
   accesses). R5 staged against 657 module `var`s in std and 260 in
   Nebula, pointed by `mlx-codemap threads`; module constants need
   nothing (§4.8); the raw-wrapper baseline, whose length is not known
   before the report exists.
3. **The trailing-block syntax.** `expr {` changes meaning: today two
   statements, then E4016 when the callee takes no block. No occurrence
   in the tree.
4. **Single-threaded identity**, enforced by the check at every step;
   the `tag_check` marker is the one place where it rests on a pass
   (the no-op rewrite before every other pass), and has a fixture of
   its own in the identity list (a program that reads tagged unions and
   runs no task).
5. **Bootstrap closure.** `std.turns`, `std.crash`, `std.heap` and
   `std/bootstrap` get no new syntax (O5); the tables bridge the gap
   and must be kept in step with the sources (fixtures).
6. **Ergonomics.** V1-V14 are real restrictions, and V12 is the one a
   user meets first: tasks do not read the parent's LOCAL data. What
   needs none of them: `parallel_for` over plain data; scopes with copy
   and const-reference captures of plain values; a Mutex through its
   guard; channels of plain values; Safe Threads with moved-in owners.
7. **The serial std.task of L6** hides the runtime's concurrency bugs
   until S3, which runs the same fixtures at `-smp 4/16/64`. Safe
   Threads are concurrent from L6, under strict R5.
8. **Upcalls and foreign callbacks** (O3, V7), and foreign calls in old
   `unsafe` blocks (O7).

---

## 9. Interfaces with the other parts

- **Everything shared with the runtime** (API, kinds, diagnostics,
  builtins, native calls, memory protocol, plan) is SMART-INTERFACE.md.
  Round 1's list of requirements on the runtime (RQ1-RQ19) is replaced
  by it; what the runtime's document must still change is IF 12.
- **Kernel.** The language part needs nothing from the kernel directly
  (IF 8): no FS base, no exit word, no wait item for cancellation.
- **Linux compatibility.** clone, futex and pthreads stay adapters:
  `@spawnThread` (`unsafe`; refused on brixOS targets), mlxlibc, the
  kernel's Linux layer (X1). Safe Mlx code never sees clone or futex.
- **Upcalls (O3).** Handlers are foreign to std (SMART-RUNTIME 3.2).
  std's registration of upcall and event handlers should take a typed
  handler, so that `thread_check` can treat handler entries as thread
  entries for R5. Open on both sides; not in the first version.
- **Word waits** take no alert (IF 8), so `std.sync.wait` has no flag
  parameter and a `bounded` wait stays what IF 11's decision 13 says:
  not a check point, and it cannot fail.

---

## 10. The counter-programs, and what happens to each now

"Refused" names the diagnostic (IF 7); "safe" names the mechanism;
"outside" means outside the guarantee and marked so.

### 10.1 Round 2's (the critic's C2.1 to C2.8), and this round's own

Probe names are in `critic2/` unless they start with `lang3/`.

| | Program | Now | Diagnostic or mechanism |
|---|---|---|---|
| C2.1a | `var g = counter.lock(); g.deinit(); g.data().* += 1` in two tasks: the data touched with the lock free, and the lock released twice (W1's scope end unlocks while W2 is inside, W3 locks: two holders; shape `p_guarddouble`) | refused | `g.deinit()` on the whole binding is a **move**: `g` is *moved* and its drop flag cleared, so there is no second unlock; `g.data()` is **E6001** "use of moved value" (§4.2). Written through a pointer (`p.*.deinit()`, `(&g).deinit()`), in a helper `fn drop(g: *Guard)`, or as `Guard.deinit(&g)` (`lang3/p_deinitname`): **E6002** |
| C2.1b | `f.deinit(); f.deinit()` on a `Frozen` or a `Shared` clone (the count dropped under another thread's clone); on a `Box` (a double free into the one heap) | refused | the second call is **E6001** |
| C2.1c | `l.unlockRaw()`, `Lock.secret()`: non-`pub` helpers of another module's type (`mod/main2.mlx`) | refused for sealed types | **E7013**: a non-`pub` method or associated function of a `@sealed` type is callable only in its home (§3.1). For unsealed types it stays as today, stated |
| C2.2a | `@bitCast(*u64, word)`; `@bitCast(*u64, ro)` (`p_bitcast`, `p_bitcast2`) | refused | **E7004**: the target is address-bearing (§4.7) |
| C2.2b | `@alignCast(*u64, p)` with `p: *u8` or `p: *const u64` (`lang3/p_aligncast`, `p_alignconst`; found in round 3) | refused | **E7004**: `@alignCast` is in the token scan |
| C2.2c | `union { word: usize, pointer: *u64 }`: write `word`, read `pointer` (`p_union`); forged with `&u.pointer` and a store only (`lang3/p_unionaddr`); a function value from an integer (`lang3/p_fnforge`) | refused | **E7004**: every member access of an untagged address union needs `unsafe` |
| C2.2d | the same with `union(enum(u8))` (`p_uniontagged`: the tag is not checked); `u.word = 1234` under a `pointer` tag (`lang3/p_tagstore`); `&u.pointer` kept across `u = U.{ .word = x }` (`lang3/p_tagaddr`) | safe at run time / refused | the read is checked against the tag and **traps**, in every program that runs a task or a Safe Thread; the store and the member's address are **E7004** |
| C2.2e | `union { ro: *const [4]u64, rw: *[4]u64 }`: the parent writes its by-reference-captured `const` table while tasks read it (`p_constcapture`) | refused | **E7004** at `c.rw` (an untagged address union). So row 7 of §5.5 holds: nobody writes a `const` in safe code |
| C2.2f | `union { a: []u8, b: @immutable([]const u8) }` (a task's arena slice sent as "immutable static"); `union { a: *u64, b: @owned(*u64) }`; `union { bytes: [N]u8, s: Scope }`; `Raw.{ .bytes = a.bytes }` duplicating an owner (`p_unionowner`) | refused | **E7011** at the union's declaration: a class-qualified, sealed or non-copyable type is not a union member (V14) |
| C2.2g | `[*]u64` indexed and sliced past its array (`p_manyptr`, `p_manyslice`), offset (`lang3/p_ptrarith`) | **outside**, stated | O2 (d). Bounded: class-qualified many-pointers only in sealed types (E7011); listed per thread entry |
| C2.2h | a dead frame's address kept in a global (`p_globaladdr`) or returned (`lang3/p_retaddr`) | **outside**, stated | O2 (e). From a task it cannot reach a global or a thread-local (R5). Returned: **E6011** since step 28 |
| C2.2i | a value made after `Turns.begin` and used after `turn`, in a task | **outside**, stated | O2 (f); §7.3 no longer says "safe without a further rule" |
| C2.3a | `fn make() -> Mutex(@shared(*u64), 1) { var hits: @shared(u64) = 0; return Mutex(@shared(*u64), 1).init(&hits) }` | refused | `&hits` is a borrow (r3) of type `@shared(*u64)`, which the result's type holds: the result is a borrow (§4.3, clause 3), anchored at `hits`, a local: **E6007** at the `return` |
| C2.3b | `const m = Mutex(@immutable([]const u8), 1).init(data.get())`, then `return m`, or `m` moved into a Safe Thread that reads after `data` is dropped | refused | `m` is a borrow binding of `data`: **E6007** at the return and at a send; **E7006** as a thread's capture; and `data` cannot be moved or dropped while `m` is in scope (E6008) |
| C2.3c | a user `fn wrap(v: @immutable([]const u8)) -> Holder { return Holder.{ .view = v } }` called with a borrow; a task that returns such an owner; this round's variant `Holder.{ .first = &v[0] }`, an address type the argument's does not coerce to | refused | the same clause in the caller, which tests the class and not the pointee: `wrap(borrow)` is a borrow binding; a task's result must not be a borrow (**E6007**) |
| C2.3d | this round's: `fn wrap(f: *const Frozen(X)) -> Mutex(@immutable(*const X), 1) { return Mutex(...).init(f.get()) }`, where no argument type matches the result; the same through a by-value `Ctx.{ .f = &frozen }` or a `*const Outer` that holds a `*const Frozen(X)` | refused | in the callee `f` (r2), `ctx.f` and `p.*.inner` (r2's typed clause) are borrows, so `f.get()` is one, the `Mutex` around it is one, and **an owner that is a borrow is not returned: E6007** |
| C2.4a | `defer o.touch()` then `take(@move(o))` (`p_deferuse`) | refused | **E6001** "`o` is used by a `defer` that runs after this move" |
| C2.4b | `for o in arr` over non-copyable elements (`p_foreach`); `o.consume()` with `self: Self` twice (`p_receiver`) | refused | **E6002**; `for *o in arr`, `@move(o).consume()` |
| C2.4c | `_ = m.lock()`: the lock held for ever, no binding, no `guard_begin` (`p_guardleak`); `_ = make(2)`, a bare `make(4)` (`p_tempdrop`) | refused | **E6002**: a fresh value with a `deinit` is bound, passed, returned or `try`ed. So D1's premise holds: every lock has a guard binding, and the binding's scope bounds it |
| C2.4d | `take(@move(o), try fail())` (`p_trymove`) | refused | **E6001** "`o` would be lost if this `try` returns" |
| C2.4e | `take(@move(o)); while i < 3 { o = Owner.{ ... } }`: three values never dropped (`p_looppost`) | refused | the loop head's state is *maybe* on the second walk; an assignment needs an empty target: **E6002** |
| C2.5 | a user owner with `fn poke(self: *const Self) -> *u64 { return self.*.p }`, `p: @owned(*u64)`, put in a `Frozen` or a `Shared`: two threads get a writable address (`p_shallowconst` is the plain form) | refused | read through `*const Self`, `self.*.p` is `*const u64`: **E4001** at the `return`; a write through it is **E7009** (§3.3) |
| C2.6 | a local array literal's address coerced to `@immutable` "static" (`p_arraylit`: a fresh value per call) | refused | **E7010**: only string literals and module-level `const`s coerce (§3.6) |
| C2.6 | `fn relay(comptime B: type, body: B)` with `B = @Task(fn() -> void)` | refused | **E4016** at the instantiation (§5.3) |
| C2.8 | a task reads a written global of a user module inside an `unsafe` block written for a cast; an undeclared function calls `Channel.receive` inside `unsafe` and a task reaches it | refused | **E7008** (outside the closure modules `unsafe` exempts no global, §4.8); **E7018** (every call of an undeclared function counts, §5.10) |
| F9 | a Safe Thread started in L6 reaches one of std's written globals while R5 only warns | refused | R5 is **E7008** for thread entries from L6; S3 needs L7 (§8) |

### 10.2 Round 1's (the critic's R1.1 to R1.13)

| | Program | Now | Diagnostic or mechanism |
|---|---|---|---|
| R1.1a | `fn relay(s, body: @Scope(fn(*Scope) -> void)) { body(s) }`, used to make a scope literal's parameter a *caller's* scope, so that `hits` in `fill`'s frame is captured by reference and written after `fill` returned | refused | **E4016** at `relay`'s declaration: a `@Scope` parameter can be declared only by std.task's primitives. So a scope literal's parameter is always the scope `scope` made for it (§5.3) |
| R1.1b | `fn run(body: @Task(fn() -> void), forward: @Block(fn(@Task(fn() -> void)) -> void))`, with a `@Block` that forwards the task to an outer scope | refused | **E4016** twice: a `@Task` parameter outside T1, and a block type that takes a block |
| R1.1c | `const ctx = Ctx.{ .s = s }`, then `run(&ctx, { ... })` or `ctx.s.spawn { ... &hits ... }` | refused / safe | `run` cannot take a task literal (**E4016**). `ctx.s.spawn` is allowed, but its receiver is not the scope literal's parameter, so the literal has **no extent** (§5.4): `hits` is moved into the task, not referenced, and a later use of it is E6001 |
| R1.2 | `task.scope { var tiles = makeTiles(); task.parallel_for(tiles[0..], \|t\| { blur(t) }) }` as sugar for a `Scope.parallel_for` joined at the scope's end, after the body's frame is gone | safe | there is no `Scope.parallel_for` and no sugar for it: `task.parallel_for` **joins before it returns**, while `tiles` and the context are alive. Stores inside `unsafe` are no longer trusted wholesale: only T1's named parameters are (§4.3) |
| R1.3 | `jobs: [2]Job`, `Job = struct { out: *u64 }`, both pointing at one `total`; `task.parallel_for(Job, jobs[0..], \|j\| { j.*.out.* += 1 })` | refused | **E7006** "the items of `parallel_for` cross threads; field `out: *u64` of `Job` is LOCAL" (§5.4) |
| R1.4a | `fn fanOut(s, body: @Task(fn() -> void)) { while i < 4 { _ = s.spawn(@move(body)); i += 1 } }` | refused | **E4016** (a `@Task` parameter outside T1). Inside std the same loop is **E6001** by L0's back-edge rule |
| R1.4b | `while ... { _ = s.spawn { consume(@move(box)) } }` | refused | the literal captures `box` by move at the literal, inside the loop: **E6001** "`box` is moved inside a loop" (§4.2). Probe `c1/p_moveloop` is the plain form; it compiles today |
| R1.5 | `each(items, \|x\| { give(@move(b)) })` | refused | **E6009** "`b` cannot be moved in a block that may run more than once" (§5.5 row 3) |
| R1.6 | a borrow put into a local array of a copyable class-qualified type, read back through a slice of the array as a "static" value, and stored in a global Mutex | refused | `one[0] = Named.{ .name = fr.get() }` assigns a borrow: **E6007**. Written as a declaration, `one` is a borrow binding, `one[0..]` is a borrow (r6), `view[0]` is loaded through a borrow and is one, and `g.data().*.name = h.name` assigns a borrow: **E6007** (§4.3) |
| R1.7a | `const p = &list; const v = list.items(); _ = p.*.append(7); v[0] = 1` | refused | **E6008**: a mutable use through `p` stands for `list`, and `v` is in use (§4.3 (d′)) |
| R1.7b | a borrow binding declared inside the scope, captured "by reference" | refused | a borrow is captured by value, and only when its anchors are declared outside the extent: **E7006** (§5.5 row 5) |
| R1.7c | `owned.Box(Node)` with `Node = struct { view: []u8 }`, moved to another thread or frozen | refused | **E7011** at `@owned(*Node)`: the pointee holds a LOCAL address (§3.2) |
| R1.7d | `@atomicRmw(u64, p, add, 1, monotonic)` with `p: *const u64` a view of a module `var` that tasks read without atomics | refused | **E7007**: an atomic write needs `*T` or `@shared(*T)` (W7005 while staged; an error before L6). Taking `&g` as `*u64` instead counts as a write of `g`, so the tasks' reads are E7008. Probe `p_atomglobal` compiles today |
| R1.7e | `s.spawn { box.getMut().*.n = 1 }` with a moved-in owner, refused by a literal reading of E6009 | accepted | a capture by move is the task's own `var` (§5.5) |
| R1.7f | `keep(box); keep(box)` in a program with tasks, while W6002 is still a warning | refused | **E6002** from L3 on for every class-qualified type (§4.2) |
| R1.7g | `std.frozen.copy(arenaAllocator, slice)`: an "immutable" copy that dies at the task's reset | refused | `std.sync.freezeCopy` takes a `SharedAllocator`; an arena's `Allocator` does not coerce to it (E4001) (§3.6) |
| R1.8a | E7014 refuses every `allocator.alloc` in a threaded program | gone | E7014 does not exist. `Heap` is in T3, so an allocator's reads of its own state are not inputs, and allocation is an ordinary call (§4.7) |
| R1.8b | `std.heap.pointer().*.freeLists[0] = @intFromPtr(&victim)` in safe code (probe `c1/p_heapforge`) | refused | `heap.pointer` is in T2: **E7004** outside `unsafe`; `Heap` is in T3: the field store is **E7004** too; both in every program |
| R1.8c | two tasks write `heap.pointer().*.liveBytes` without the heap's lock | refused | the same two diagnostics |
| new | `turns.Turns.{ .base = @intFromPtr(&victim), ... }` and `turns.turn(&t)` (probe `p_turnsforge`) | refused | `Turns` is in T3: the literal, and a store into `t.base`, are **E7004** outside `unsafe` |
| R1.8, the rest | an integer field of an unsealed std type outside the closure, forged the same way | **outside**, stated | O2 (b): on the raw-wrapper baseline until its type is sealed; listed per thread entry by `mlx-codemap threads` |
| new | `var p: *u64 = undefined` read before it is assigned, on a worker whose frame holds an earlier task's address (probe `p_undefptr`); a `turns.Turns` used before `begin` | **outside**, stated | O2 (c). A sealed or class-qualified value cannot be made this way (**E7013**, **E7010**) |
| new | `allocator.free(block)` and a later write through `block`, after another thread got the block | **outside**, stated | O2 (a): manual free, as in single-threaded Mlx; owners free only in `deinit` |
| new | a deep recursion on a worker steps over a one-page guard into the next thread's thread-local area (the runtime critic's C11) | safe | a 64 KiB hole below every std stack, and a probe of frames above 32 KiB: the overflow faults (IF 9.1) |
| new | `down(200)`: a recursion of scopes that parks at the help limit on a task nobody runs (the runtime critic's C3) | safe | a join runs the unstarted task it waits for itself (IF 5.1) |
| R1.9a | `var g = m.lock(); task.parallel_for(u64, xs, \|x\| { var g2 = m.lock(); ... })` | refused | `parallel_for` is `blocking(join)`: **E7016** (§5.10) |
| R1.9b | `fn withLock(m, body: @Block(fn(*T) -> void)) { var g = m.lock(); body(g.data()) }` with a literal that locks `m` again or joins | refused | **E7016** at `body(...)`: a block parameter called while a guard is live (V9) |
| R1.9c | a value whose `deinit` waits (`Thread`'s join), dropped at a block's end before an earlier guard's unlock | refused / gone | automatic drops are calls for D1-D3: **E7016**. And `Thread(T)` has no `deinit` any more |
| R1.9d | a task retries `trySend` while its only receiver helps in a join | **outside**, stated | not a blocking wait; O4. E7018's text no longer advises a retry loop |
| R1.9e | kernel I/O under a guard whose other end is this program | **outside**, stated | allowed; O4; the runtime reports it over 10 ms |
| R1.10 | WebKit and the desktop pulled into the threaded regime by h264's and the splash's raw spawns; W7003 in every build | gone | the gate is a task or thread block literal; `@spawnThread` and the pool's raw interface do not count; W7003 does not exist (IF 9.9) |
| R1.12 | a raw thread with `tls = 0` enters an export of a linked program and faults on `fs:[8]` | gone | the prologue reads no FS; it is unchanged (IF 9.5) |
| R1.13a | a `Thread(R)` in a struct field is never joined | safe | Safe Threads are bound to a scope, which cancels and joins them; `Thread(T)` is a borrow with no `deinit` (§5.11) |
| R1.13b | `Outcome(R)` read by field for a non-copyable R | gone | `join() -> !T` unwrapped by `try`; `wait()` and `state()` return a plain enum (§5.8) |

### 10.3 Round 0's (CP1 to CP17), round 1's own (CP18 to CP20) and the runtime critic's

| CP | Program | Now | Diagnostic or mechanism |
|---|---|---|---|
| CP1 | a `Box` captured in a `parallel_for` body, dropped once per item; one `@Task` run twice | refused | an each body cannot take ownership: **E6009**; a `@Task` is consumed inside std only, where L0's states apply (**E6001**) |
| CP2 | `s.spawn { body(1) }` with `body: @Block` | refused | **E4016** "a block cannot be captured by a task" |
| CP3 | a `const` Mutex used by tasks and moved by the scope body | refused, and the intended program works | captured by reference into extent S, as a borrow: `consume(@move(m))` is **E6008**; `m.lock()` takes `*const Self` and changes `@shared` places through atomics |
| CP4 | `ch.send(&n)` with `n` a task-local `@shared` var | refused | `&n` of a local `@shared` place is a borrow (r3); `send` keeps its argument: **E6007** |
| CP5 | `const snap = stats` with `@shared` fields | refused | **E7007**, naming `stats.hits` |
| CP6 | `@atomicLoad` of a `@shared(?@owned(*Big))` slot by two tasks | refused | **E7007** "an atomic load would copy an owner; use `xchg`" |
| CP7 | a task calls `std.turns.fillWord(where)` | refused | `fillWord` is in T2: **E7004** outside `unsafe`, in every program (round 1's E7014 is gone) |
| CP8 | `fn helper() -> Handle(u64) { return task.spawn { ... } }`; a user-built `Scope` | refused | **E4016** (no free spawn); a `Scope` literal outside std.task: **E7013**; a `*const Scope` cannot be assigned, stored or returned out of its literal (**E6007**) |
| CP9 | a thread started inside a scope literal with a by-reference capture, its handle returned out | refused / safe | `s.thread` takes a `@Thread` literal: captures by move or copy only (a LOCAL capture is **E7006**); its handle is a borrow of the scope (**E6007** to return it); the scope joins the thread |
| CP10 | 64 Handles stored in a local array | **refused in the first version** (V2) | `handles[i] = s.spawn { ... }` assigns a borrow: **E6007**. Round 1 accepted it through borrow-holding aggregates, which is what R1.6 laundered. The program is written with `task.parallel_for_at(results[0..], \|i, slot\| { slot.* = part(i) })` |
| CP11 | `keep = g.data()` into an outer `var`; `Channel(Guard)` | refused | assigning a borrow: **E6007**; `Channel(Guard(...))`: **E7006** |
| CP12 | a region sent to another process stays mapped in the sender | safe | `Region` is sealed and plain-only; `sendTo` consumes it and unmaps the sender's views first (IF 5.3) |
| CP13 | a task sends twice on a capacity-1 channel while the parent joins it | refused | `Channel.send` is `blocking(sibling)`: **E7018** |
| CP14 | `const v = list.items(); _ = list.append(x); v[0] = 1` | refused for sealed owners; **outside** for today's containers | `std.owned.List`: **E6008**. `std.ArrayList`: O2 (a) |
| CP15 | `raise(&limit)` in the main code while a task reads `limit` | refused | `&limit` as `*u64` counts as a write: **E7008** at the task's read |
| CP16 | `turns.turn` inside a scope body whose tasks read by reference | refused | **E7015** (§7.3) |
| CP17 | `const start: fn(...) = std.thread.spawnRaw` | refused | `unsafe fn` has its own type: **E7004** |
| CP18 | `keep(o); keep(o)`, `const twin = p.*`, `arr[0]` copies, `other = o`, `a.?` twice | refused | **E6002** (L0) |
| CP19 | `lib.Scope.{ ... }` or `guard.mutex` from another module | refused | **E7013** |
| CP20 | a parent writes a by-reference-captured `const` with an atomic | refused | `&c` is `*const`: **E7007** (W7005 while staged), in every program |
| CP-R1 | SMART-RUNTIME's stage and source tasks joined by blocking channels | refused | **E7018**; written with `task.pipeline` (IF 5.1) or Safe Threads |

---

## 11. Costs, stated

| Where | Cost | Programs outside the safe-thread regime |
|---|---|---|
| per allocation | unchanged: 8 instructions with one `lock xadd`, on a line only this core writes (IF 9.1) | unchanged |
| per `@Block` call | an indirect call with a hidden context word, at every optimization level | only where blocks are used |
| per spawn | user space: a context copy, a record from a slab, a deque push: tens to a few hundred ns. Waking a parked worker is a `memory_wake`: a kernel entry under the one kernel lock. Guidance: spawn work of about 10 µs or more; finer work goes through `parallel_*`, whose grain adapts (SMART-RUNTIME 2.4) | — |
| per join | helping in user space; when nothing is runnable, one `memory_wait` | — |
| per scope | the `Scope` in `scope`'s frame: no mapping, no region, no shootdown | — |
| **per worker, resident memory** | the reset is one store, so the pages a task touched stay resident: a worker's footprint is the high-water mark of its largest task, and a worker that goes from one large task to the next keeps it, by design. Unbounded, that is 512 workers × a 64 MiB task = 32 GiB at 256 processors. Bounded for an *idle* worker by the discard of IF 9.6: one that stayed parked for 50 ms gives back what lies more than the threshold (8 MiB) above its mark, so at most 4 GiB stays with 512 idle workers; one parked for a second ends. The discard is one kernel entry and, on brixOS, an IPI to each processor that runs the process, **which the call waits for** (IF 8); it is not made between tasks | — |
| per thread, address space and regions | an arena of `Options.arenaSize` plus the thread-local area: 1 GiB + 8 by default and for every pool worker, 64 KiB + 8 to 64 TiB + 8 (the least 2^k + 8 at least the ask) for a thread that asks, and a task runs on the arena of the thread that runs it, so a thread of another size that joins tasks or runs `parallel_*` bodies gives some runs other room (IF 9.6); and a stack: 1 MiB by default, **8 MiB for a pool worker** (IF 9.1). 512 workers reserve 512 GiB of arena addresses and 4 GiB of stack addresses (reserved, not resident), of the 112 TiB a process has (SMART-RUNTIME 1.8); 64 Safe Threads of 64 GiB reserve 4 TiB more. std keeps an ended thread's pair, so what a size reserved stays reserved while the process lives, and past the 112 TiB a spawn answers `OutOfMemory`. Rounding up to a power of two costs addresses, not memory. **Two regions** a thread, so 1,024 regions for 512 workers; the table grows | — |
| per export call | **nothing new**: the prologue is unchanged in every program (IF 9.5). Round 1's TCB lookup would have run on every C++ to Mlx call of the WebKit port | none |
| per `threadlocal` access | one instruction, `[r15 + offset]` | — |
| per task, debug | the poison loop: a byte store per byte the task allocated | — |
| per guard binding | two marker instructions in the LIR, no code | none |
| per call of a function whose frame is above 32 KiB, in programs with an `@arenaSwitch` | a touch a page of the frame on entry. Such frames exist: 5 in `mlx4`, 7 in `mlx-codemap`, 30 in Nebula, the largest 148,816 bytes: 37 touches a call of that function (§1.4, binaries of an older compiler; as built, SMART-THREADS step 3: 10 in `mlx4`, 15 in Nebula, the largest 119,200 bytes, 30 touches; `mlx-codemap` not counted again). Above 64 KiB the probe is the only guard | none (no `@arenaSwitch`, no probe) |
| per by-value read of a member of a tagged union that holds an address | a compare of the tag and a branch to a trap (§4.7) | none: the marker emits nothing |
| compile time | `thread_check` runs only for programs that use a class-qualified type or a block literal, and its reach and write-set parts only in the safe-thread regime. Its passes have the shape of `escape.mlx`'s solve (one walk of the LIR, callees first), which runs for every whole program today inside an `optimize` phase of 110 ms out of 318 ms for `mlx-codemap` (1,981 functions, 186,840 LIR instructions, §1.3). Expected: well under that phase for a program of that size; measured with `mlx-profile` on a program with tasks before L6 lands. The raw-wrapper report is not part of a build | none: not run for WebKit, the desktop, or `mlx4` itself |
| L0's analysis | a state per non-copyable binding and program point in sema, a loop body walked twice when its back-edge states differ. Non-copyable bindings are common (`std.ArrayList`), so this is paid by most programs; it is a walk of the AST sema already makes. To be measured on `mlx4` itself when L0 lands | the same |
| the tree's migration | L0: about 110 explicit `deinit` calls known, more W6002 sites counted by the check (§4.2). L1: wrapping only. L7: globals reached by thread entries; module constants none (§4.8) | a program that adopts nothing fixes its W6002 sites when the tree-wide switch to errors comes, not before |
| code size | per literal: the block function; per task or thread literal: `__drop` and `__result_drop` | none |

---

## Critic (round 3)

A fresh reading of this document against SMART-INTERFACE.md (as of the
runtime side's round 3), SMART-RUNTIME.md and the tree at HEAD
732c16140. Probes are in `probes/critic3lang/` (`run.sh
FILE`; `README.txt` lists each with its result; none holds an `unsafe`
block; `design_counterprograms.txt` has the counter-programs in this
design's syntax). "Exits N" is the program's status with today's `mlx4`.

**Verdict: not sound yet.** Round 2's eight problems are answered in the
text (C2.1 to C2.5 and C2.8 held against the variants I tried; C2.7 has
reopened with the runtime side's round 3, K6).
Five claimed guarantees still fall to a counter-program (K1 to K5);
each is closed by a restriction, none needs an analysis. The early
steps C0 and L2 can be built as written; L0 needs two sentences decided
first (K7).

**What I attacked and found to hold.** No writable address of a `const`
is reachable through `for *x`, a slice, `&c[i]`, `&c.f` or `.pointer`
(five probes, all E4001), so row 7's premise holds for `const` *locals*.
`const x = y`, `= a[i]`, `= p.*`, `= h.f` and `for x in arr` are real
copies (`p_constalias`, `p_constalias2`). `@enumFromInt` out of range
with an exhaustive `match` runs no arm and makes no wild jump
(`p_enumforge`, `p_enumjump`). `@decl(T, "deinit")` is not callable
(`p_decl`). `p + n` on a `*T` is E4001. The owner-result rule (§4.3,
clause 3) holds against a callee that derives a `@shared` address from
an `@immutable` argument, because r2 makes that parameter a borrow in
the callee. Extents (I7) hold against nested scopes, shadowed scope
parameters and helpers that take a `*const Scope`.

### Problems, by weight

**K1. A by-value aggregate parameter is the caller's storage, and row 7
captures it by reference: a data race with plain types only.** §5.5 row
7 takes "a `const`, copyable, of class plain" by reference into an
extent, and §2.4 argues "nobody writes it: A cannot, it is `const`". The
document's own examples capture parameters this way (`radius` in §5.1's
`blur`). But no copy is made when an aggregate is passed by value:
`spec/00-language/types.xml:32` says "an array parameter is taken by
value and is its caller's storage", and for structs too `f(c, &c)` with
`fn f(cfg: Config, p: *Config) { p.*.limit = 9; return cfg.limit }`
returns 9 (`p_paramalias`: exits 13 at `-O0` and `-O2`); the parameter
also follows a write to the global or to the slice it was passed from
(`p_paramalias2`: exits 3). So:

```mlx
fn smooth(source: Grid, target: []u32) -> void {          // Grid = struct { cells: [4096]u32 }
    task.parallel_for(target, |cell| { cell.* = source.cells[0] + source.cells[4095] })
}
smooth(grid, grid.cells[0..])       // `source` IS `grid`: one run writes cells[0] while another reads it
```

and `fn run(cfg: Grid) { task.scope |s| { s.spawn { read cfg } ;
settings.cells[3] = 9 } }` called as `run(settings)`: the task reads a
written global that R5 never sees, because the name is `cfg`. No rule
of this document refuses either, and no hole of O2 is used.

**K2. An atomic read-modify-write on a pointer type makes any address
from an integer, outside `unsafe`.** §2.1 says it lists "all the ways
safe code gets a value of an address type"; R8 says an address is made
only from an address. `@atomicRmw(*u64, &p, add, 16, seq_cst)` and the
same with `xor`, and on `?*u64`, compile and write a chosen victim
(`p_atomptr_add`, `p_atomptr_xor`, `p_atom_optptr`: each exits 13):
`sema/builtins/atomic_arguments.mlx:12-31` checks the operand's type
and the orders, never the operation. §3.5 restricts owned words only,
so an `@immutable(P)` or `@shared(P)` value in a `@shared` place is
moved the same way, and "class-qualified types have none of (a) to (d)"
fails too. This is a seventh hole, not in O2. The tree uses
only `xchg` on pointer types (2 files).

**K3. The system call layer turns a caller's integer into an address in
the kernel; T2, the report and O2 miss it, and E7012 does not count
it.** `std.linux.mmap(address: usize, ...)` with MAP_FIXED over a chosen
page zeroes it, from a file with no `unsafe`, no `extern` declaration
and no cast (`p_sysforge`: exits 13); `std/bootstrap/os/brix.mlx:407`
`unmap(address: usize, size: usize)`, `:7-12` the `pub extern("syscall")
fn call1..call6`, `std/bootstrap/os/linux.mlx:375, 398` are the same on
both systems, and IF 8 makes `memory_map` at an exact address drop
mapped pages by design. These are closure functions, so §2.6's "the
closure's instances of (b) are closed by T2 and T3" is false: T2 lists
`turns` and `heap.pointer`, and the report's criterion (an input that
reaches `@ptrFromInt` or a `@ptrCast`) cannot find a function whose
integer becomes an address on the other side of a system call. E7012
does not help: every task that does I/O reaches `callN`/`syscallN`, so
either those lines are wrapped (about 1,100 lines in 147 files call
them directly; neither document counts this, and SMART-RUNTIME never
mentions E7012), after which the wrappers are safe functions a task may
call with any integer, or system calls are exempt and the task calls
`call3(MEMORY_MAP, ...)` itself.

**K4. A `@Block` literal may change the owner that another argument of
the same call borrows.** §2.6 (a) claims for sealed owners "a view of it
used after a change is E6008" (CP14). The argument-list rule of §4.3
names two *borrows* in one list; row 3 of §5.5 lets a `@Block` use a
captured binding mutably (only move, assignment and `deinit` are
E6009); the sequential-literal paragraph covers a borrow *binding* in
scope around the call, and the fixture is that case only. So

```mlx
fn each(l: *const owned.List(u64), body: @Block(fn(*const u64) -> void)) -> void { for *x in l.items() { body(x) } }
each(&list, |x| { @discardError(list.append(x.* + 1))  sink(x.*) })    // the block `each` walks is freed; `x` dangles
```

is accepted as written: in the body `x` is anchored at the literal, not
at `list`, so (d′) is silent. The freed block is in the shared heap, so
another thread may own it a moment later, with sealed types only.

**K5. Row 4 takes a `var` by reference, and only moving and reassigning
it are refused.** A user type `@noncopy(struct) { hits: @shared(u64),
limit: u64 }` is non-copyable of class `shared`, so a task captures a
`var stats` of it by reference and reads `stats.limit`; the scope body
writes `stats.limit = 20`, which is a field store, not a move or a
reassignment (§5.4 and §3.4 (8) name only those; (d′) speaks of a borrow
*binding* in scope). §2.4's case list has a `const`, a `@shared` place
and an immutable borrow; this capture is none of them.

**K6. This document is one round behind SMART-INTERFACE.md, and two of
the eleven points (IF 12, "For SMART-LANG.md's next reviser") change
what the rules promise.**
- §8 (L6) still runs a serial task "at its join, or at the scope's end".
  A scope body on the main thread that waits in `receive` (a `sibling`
  wait it may make) for its task's `trySend` then hangs at every `-smp`,
  in a program all three deadlock rules accept. IF 5.1 and IF 10 say
  "at its spawn".
- IF 12 point 4 (the level of an untyped `Lock`) is undecided here.
  `Scope.spawn`, a scope's open and close, `Handle.join` and
  `Channel.trySend` take such inner locks. If they count as `bounded`
  below every level, each of those calls is E7017 under a leaf guard
  and inside every `Once.call` and `Lazy.get` block (whose set "must be
  empty", §5.10); if they are exempt, none is. §5.10 has no rule, so
  D2's fixtures cannot be written.
- §4.8 and §2.5 say "the closure's 86 written globals" are exempt inside
  `unsafe`; the runtime leaves 17 unwrapped on purpose. §6.1 and §9 say
  X1 for mlxlibc's native threads (it is X0). §11 lacks the store an
  item of `parallel_*`, the spawn that is a `thread_create`, and the
  one lock for all threads of `std.heap`'s plain allocator (the one a
  `std.ArrayList` in a task takes unless it asks for
  `std.mem.shared.allocator()`). `SharedAllocator.allocator()` is not
  checked against the class rules here.

**K7. L0 as written (an early step).**
- *It changes programs that have no W6002.* An explicit `x.deinit()` on
  a whole local is allowed and becomes a move, so the automatic drop
  that follows it today (`p_explicit_local`: exits 2) is gone:
  `projects/desktop/settings/colours.mlx:247` (`paths.deinit()`, not in
  a `defer`), `std/src/git.mlx:1160, 1163` (reached by `build.mlx` and
  `tools/build-number`). §4.2 says "programs that build without W6002
  keep their code byte for byte; the rules add no code", L0's fixture
  row says the same, and the desktop is on IF 9.9's identity list: the
  step does not pass alone as written.
- *A common form has no rule.* `record.*.segments =
  std.ArrayList(T).init(allocator)` is written 57 times (38 in Nebula,
  19 in std/src). The copy rule is a whitelist, the drop rule's
  line 1 lists where a fresh value may go (a binding, an argument, a
  `return`, a literal's member), line 3 speaks of "a whole binding": an
  assignment whose target is a field, an element or `p.*` is in neither.
  By the letter it is E6002, and every such line becomes `var t = ...;
  x.f = @move(t)` for no gain. Today it compiles and drops nothing
  (`p_fieldassign`: exits 0).
- A fresh value that is an arm of an `if` or `match` expression is not
  "a call result or a literal" by the letter (`p_ifexpr_fresh` shows the
  form exists; its copy of a binding through an arm is rightly E6002).
- The states must come from one walk in evaluation order. Today the move
  is marked while typing (`sema/declarations.mlx:1344`), and typing
  "visits some expressions more than once" (`sema/unsafe_boundary.mlx:4-7`);
  that is what makes `@move(o).consume()` E6001. The text fixes that one
  case and not the mechanism.
- §4.2 makes W6002 an error when a marked function is *reachable* in a
  program in the regime; IF 10 asks W6002 at zero only in std's
  *thread-reachable* code. A program with a window and one
  `parallel_for` then needs all of std.ui clean, not "std's
  thread-reachable code".

**K8. A guard passed on by value is not live anywhere.** §5.10 brackets
"every binding ... after its initializer"; a by-value parameter has
none, and where `guard_end` goes for `@move(g)` into a call is not said.
`fn hold(g: Guard(u64, 1), xs: []u64, m: *const Mutex(u64, 1)) {
task.parallel_for(xs, |x| { var again = m.lock() ... }) }` called as
`hold(@move(g), xs[0..], &m)` joins, and relocks level 1, under the held
lock: the helping caller runs a body that locks `m` on the thread that
holds it. D1 and D2 do not see it; the run-time held count of IF 7 does.

**K9. The bounds stated for O2 (c) and (d) do not hold for sealed and
class-qualified types.** "Sealed and class-qualified types have none of
(a) to (d)" and "owners, guards, handles and scopes cannot be made this
way" fail through a *pointer to* one: `var s: *const task.Scope =
undefined` and `var b: *owned.Box(u64) = undefined` are locals of a
plain address type, which O2 (c) allows; `[*]Box(u64)` is indexed
unchecked. And `std.ArrayList(T).resize` leaves elements undefined for
every `T` (`array_list.mlx:162-166`), so `ArrayList(@immutable(*const
Table))` yields an `@immutable` address nobody made, with no `undefined`
in the source. (Non-copyable element types are safe by accident: the
instance does not compile, `p_listundef`.)

**K10. The trailing block breaks `if` and `match` expressions.** §5.1
clears the parser flag in `parseIf`, `parseWhile`, `parseFor` and
`parseMatch` of `syntax.mlx`. The expression forms are parsed elsewhere:
`parseIfExpression` and `parseMatchExpression`,
`parser/expression.mlx:264, 307`, and an `if` expression's head ends in
a call about 630 times and in a field about 1,200 times in the tree, 26
of them in the compiler's own sources (`parser/expression.mlx:317`:
`= if state_module.Parser.accept(parser, Kind.keyword_else) {`;
`parser/syntax.mlx:97`). "A scan of all `.mlx` sources found no such
line" does not hold for them. L5 would not bootstrap as written. (No
`match` expression's head ends that way today; the parser path is the
same.)

**K11. Two seams.** `__drop` and `__result_drop` call user `deinit`s on
a thread the runtime chooses (a worker drops a queued task of a
cancelled scope, IF 5.1), but IF 1 defines a thread entry as a literal's
body, so R5, E7012, E7015 and E7018 do not start from them. And
`std.mem.SharedAllocator` is shown with public fields (IF 5.3): if a
literal of it can be written, an `alloc` function that returns arena
memory puts a `Box` in a task's arena, and the reset after the task
frees it under the receiver; §3.6 rests on that not being possible.

**K12. Left out, or counted wrong.**
- No std container crosses a thread boundary even by move or as a
  result: `ArrayList` and `HashMap` are LOCAL by their `Allocator`, and
  the transferable ones are `Box`, `List` and `Region`; there is no map,
  set or queue. V12 names reading; this is not in the V table.
- T2's call sites: `turns.used` has 237 callers (224 in Nebula's tests,
  11 in six files of `tests/`, `projects/desktop/compositor/arena.mlx`),
  not "about 150, all in Nebula's tests"; §4.7's "three files outside
  the Nebula tests" is nine.
- A Safe Thread's arena is released by nothing until S3 brings
  `std.thread.Turns`, and §5.11's reader loop never turns: it ends with
  the allocation trap after 1 GiB.
- The frame probe's gate, "a program that contains an `@arenaSwitch`",
  is not in IF 9.9's table and does not say "in a function that
  survives the removal of unreachable ones".
- The `tag_check` marker must not sit between a `gep` and its load:
  `backend/x86_64/codegen/memory.mlx:175-181` fuses them by adjacency.

### The fixes I would accept (same order)

**K1.** A by-value parameter of aggregate type is never captured by
reference: it is copied into the context, as a binding declared inside
X is (W7001 above 4 KiB). Lost: a copy a literal for a large parameter;
it comes back by binding it first (`const local = source`, a real
copy), or later by a copy at the entry of a function whose task literal
captures the parameter. §2.4 says "a `const` local". Fixtures:
`p_paramalias2`'s two shapes with a `parallel_for` and a scope.

**K2.** On an address type (a pointer, a many-pointer, their optionals,
class-qualified or not) `@atomicRmw` takes `xchg` only; the other
operations are E7004 outside `unsafe`, in every program, in
`atomic_arguments.problem`. A row in §2.1. No migration.

**K3.** T2 by definition, not by list: a closure function with an
integer parameter that reaches an argument of an `extern` function
counts as making an address from it (the report gets the same
criterion). `callN`, `syscallN`, `mmap`, `munmap`, `unmap`, `mapObject`
and their kin are then E7004 outside `unsafe` in every program. State
the count of call sites outside the closure before L1, state that the
closure's own system call lines are wrapped in S1 (about 1,100 lines),
and say in O7 that for system calls the review is the wrapper's
signature (slices and handles, not integers).

**K4.** A sequential literal's use of a captured class-qualified binding
is a borrow of it in the call's argument list, mutable when the body
uses it mutably; the two-borrows rule then gives E6008. Fixture:
`each(&list, |x| { list.append(...) })` and the same with a method
receiver.

*(G2's review, F3, and its follow-up: as worded here the fix misses a
captured borrow binding of pointer type, `const p = &list; each(list.items(),
|x| { p.*.append(...) })` (probe `53`; `q` two levels down, `55`). The
wording that closes it, the one the plan now uses (§4.3 "Sequential
literals", SMART-THREADS 2.2, 4.6 and step 17): "A sequential literal's
use of any captured name (a class-qualified binding, a borrow binding of
pointer type such as `const p = &list`, any other) is a borrow of that
binding in the argument list of the call that receives the literal,
mutable when the body uses it mutably; a mutable use stands for a
mutable use of every ancestor (d′), so the two-borrows rule compares
ancestors, not only owners." The critic's text is kept above as written.)*

**K5.** Row 4 captures by reference only a `const` binding; a `var` is
E6009 ("declare it `const` to share it"). Nothing is lost: std's shared
types take `*const Self`, and a `const` non-copyable binding can still
be moved. §2.4 gets the case.

**K6.** Take IF 12's eleven points: L6 runs a task at its spawn; decide
point 4 as "an untyped `Lock` held across no call out is exempt, like
the closure's" (the other choice refuses a `spawn` or a `trySend` in a
`Lazy.get` block and under every leaf guard); "69 of 86, 17 left
to their thread" with the two fixtures; X0; the three costs; check
`SharedAllocator.allocator()` (LOCAL, made in std's `unsafe`).

**K7.** (1) Say that an explicit `deinit` on a whole binding changes the
program at L0 (one call fewer), that `check_copies.sh` lists those
sites (about 11), and that such programs leave the identity list at L0;
drop "the rules add no code" for this line. (2) An assignment whose
target is a field, an element or `p.*` takes a fresh value or
`@move(b)`; nothing is dropped there (the leak §2.6 already states);
only a copy of a place is E6002. (3) "Fresh" is closed under `if` and
`match` expressions and parentheses. (4) The states are computed by a
walk of their own, once per node in evaluation order, after typing.
(5) One gate: W6002 is an error in a regime program wherever it is
reachable, and IF 10's line for L6 and N1 says so.

**K8.** A by-value parameter whose type declares `lockLevel` has
`guard_begin` at the function's entry, and a moved guard's `guard_end`
goes after the call that takes it. Fixture: `hold(@move(g), ...)`.

**K9.** `undefined` is E7010 for an address type whose pointee is
class-qualified or sealed; a `[*]T` with such a `T` is indexed only in
`T`'s home or in `unsafe`; `std.ArrayList(T).resize` and its kin take a
plain `T` (a comptime check in the container), or a class-qualified
type is not the element of an unsealed container. No type that exists
is touched. Then restate the bound as what it is.

**K10.** Clear the flag in `parseIfExpression` and
`parseMatchExpression` too; `block_heads_runtime.mlx` gets `const v =
if a.b() { 1 } else { 2 }` and `return match f(x) { ... }`.

**K11.** `__drop` and `__result_drop` of a literal are thread entries.
`SharedAllocator` is `@sealed` with `pub` methods, made in `std.mem`
only; a user-written shared allocator is a restriction of the first
version, in the V table.

**K12.** A V row for containers that cross (with `owned.Map` or
containers over a `SharedAllocator` as the way back); the T2 counts
from `mlx-codemap callers`; a sentence in §5.11 that a looping Safe
Thread before S3 is for fixtures; "reachable" in the probe's gate, in
IF 9.9; the marker before the `gep`.

### The early steps

- **C0 and L2: ready as written.** r14 and r15 are reserved and set in
  one place (`emitter.mlx:194-215`); nothing emitted caches the arena;
  `std.turns.locate` finds the arena by the mapping a value lies in, so
  a thread-local area above r15 does not disturb it; `threadlocal` is
  refused in one place (`lower.mlx:580-592`). One note for the fixture
  `stack_hole_runtime` on Linux: a thread made by clone has no
  alternate signal stack (`std/src/crash_os.mlx:99` sets one for the
  thread that installs it), so the fixture installs its own or expects
  the signal, not the report.
- **L0: two decisions short** (K7, the first two points). Both are one
  sentence; neither changes the design. The rest of L0 matches the code
  it cites (`control_flow.mlx:79-82, 132`; `declarations.mlx:1996-1999`;
  `symbol.mlx:84-90`; the `unsafe` nodes at `control_flow.mlx:429` and
  `declarations.mlx:1270`), and its migration is smaller than feared:
  only 16 plain structs hold a std container by value (all in Nebula)
  and none declares `deinit`, so the automatic-drop types are the
  containers themselves and four `@noncopy` structs.
