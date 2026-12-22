# Gate G2: the review prepared

Gate G2 stands before step 21 (SMART-THREADS.md 4.4): "an adversarial
review of `sema/borrows.mlx`, the capture table, the extents and the two
new primitives, with the twelve fixes K1 to K12 as its starting list;
and the owner's decisions 5.4 to 5.7 and 5.11." This is that review,
prepared so that the build line does not wait for it. **It passes no
gate and decides nothing**: the findings below go to the owner with the
decisions, and the fixes it proposes are proposals.

`sema/borrows.mlx` does not exist yet: step 17 builds it now (the
worktree `threads-l4` has its fixtures, the spec text of "Borrows" in
`spec/00-language/ownership.xml`, `std/src/owned.mlx`, and a first
`ir/thread_check.mlx` for the call check). So this review attacks the
**design it implements**, as written: LANG 4.3 (R4), SMART-THREADS 2.2
and K4, the capture table of SMART-THREADS 2.3 (LANG 5.5 with K1 and
K5), the extents (LANG 5.4, IF 4's T1), the classes they rest on (2.1,
LANG 3), and the two primitives `parallel_chunks` and `parallel_map`
(3.4, 3.6 #17, IF 5.1). The spec text in `threads-l4` says the same as
LANG 4.3 on every point below (its "Lives" and "Frozen" rules are LANG's
sentences), so each finding on LANG is a finding on it too.

## How it was done

- **Probes.** 88 programs in the planned syntax, one hazard each, in
  `probes/g2/` (`01_` to `88_`). Each file's header says what the rules
  must answer and why, and gives the verdict from the text alone: the
  rule that refuses it, with the sentence quoted, or "NOT REFUSED" and
  the finding. None of them compiles today (no classes, no blocks).
- **What runs today.** Six approximations with ownership but without
  classes, in `probes/g2/today/` (`run.sh FILE.mlx [-O0|-O2]`, built by
  this worktree's `mlx-out/bin/compiler/mlx4` under `nice -n 15`, each
  run bounded to 60 s and finished in well under a second, at -O0 and
  -O2 alike): K1 still holds as merged (exits 3), K1's way back holds
  (0), a `const` written by an atomic is not folded (1), and the run-time
  sequences behind F1 (173, 13) and F2 (173). `today/README.txt` has the
  table.
- **Read.** SMART-THREADS 1 to 6 (2, 3, 4.3 to 4.7, 5, 6 whole), LANG 2,
  3, 4 and 5 whole and the round-3 critic (K1 to K12 in its words), IF
  2 to 5.1; in the tree `sema/builtins/atomic_arguments.mlx` (what an
  atomic takes), `ir/escape.mlx`'s header (what the call check rests
  on), `ir/optimize.mlx` (escape runs only in the whole-program pass,
  which is the one `driver/pipeline.mlx` runs), `std/src/thread.mlx`
  (`Turns` is there, as 3.6 #7 says); in `threads-l4` (read only) the
  fixtures `e6007_*`, `e6008_*`, `std/src/owned.mlx`, the spec text and
  `ir/thread_check.mlx`.
- **Not done.** No compiler, image or QEMU was built or run; nothing in
  another worktree was changed. `sema/borrows.mlx` is not reviewed as
  code: it does not exist. The adversarial pass on it as code stays part
  of G2 once step 17 lands (see "What G2 still needs").

## Findings, by severity

"Breaks the guarantee": a program of safe code, using none of the six
holes of 2.5, that the rules as written accept and that has a data race
or a use after free. "Gap": the text leaves a case open or unnamed.
"Wrong in the plan": a sentence that is false.

### F1. A borrow of a by-value owner, or of a by-value guard, may be returned (breaks the guarantee)

Probes `01`, `02`, `03`; run-time sequence `today/byvalue_owner_return`
(exits 173) and `today/byvalue_guard_return` (exits 13).

LANG 4.3 (b) lets a borrow be a function's result "when every anchor is
one of the function's own parameters and the result's type is not an
owner" (the spec's "Lives" says the same). A **by-value** parameter is
one of the function's own parameters, and it is dropped at the
function's end. So:

```mlx
fn peek(b: owned.Box(Node)) -> *const Node { return b.get() }   // anchor `b`: a parameter
keep = peek(@move(box))     // no borrow argument (a move), so the result is no borrow: static
```

returns an address into a block the drop gave back to the shared heap,
and the caller may keep it anywhere (it is not a borrow in the caller:
"the result of a call that received a borrow argument" only). With a
guard, `fn dataOf(g: Guard(u64, 1)) -> *u64 { return g.data() }` returns
the data with the lock released at the callee's end: an unsynchronized
write to what other threads lock. With a Mutex by value, the guard
points into the callee's dead frame. None of the six holes is used: the
plan says "sealed owners have none of (a) to (c)".

**Proposed fix** (L4, step 17; one sentence, no analysis): an anchor
that is a by-value parameter, or a part of one reached without a
pointer, is a local of the callee for the result rule. A borrow is a
result only when every anchor is a parameter **of address type**, that
is, when what the result points into is the caller's. `fn first(l: *const
List(T)) -> *const T` stays; `peek` above is E6007 "a borrow of `b`, a
parameter taken by value, dies with the call". Fixture
`e6007_return_byvalue_param` with the three shapes.

### F2. A borrow captured by value keeps its anchors still only while its binding is in scope, not for the extent (breaks the guarantee)

Probes `27`, `28`, `29`, `80` (step 28); run-time sequence
`today/row5_lexical_extent` (exits 173).

Row 5 of the capture table takes "a borrow of class `immutable` or
`shared` (`const v = frozen.get()`, `const p = &hits`)" by value, "if
every anchor is declared outside X". LANG 5.5 then says "row 5's
referent is immutable or shared while its anchors stand still, which R4
(d) enforces for the extent". R4 (d) does not: "While a borrow binding
of anchor `o` is in scope (**lexically**), `o` may not be moved ...". r5
("for the extent") is written for captures by reference only, and 3.4
(8) for a mutex "captured by reference". So when the view is declared in
an inner block of the scope body, or in a `@Block` called inside it,
the anchor is free again after that block, while the task still runs:

```mlx
try task.scope |s| {
    { const v = frozen.get(); _ = s.spawn { return v.*[3] } }
    frozen.deinit()          // accepted: no borrow binding of `frozen` in scope; the task reads freed memory
}
```

The same with `&hits` and a move of the struct that holds it (`28`), and
step 28 (L12a) inherits it for `list.items()` and an `append` that
reallocates (`80`).

**Proposed fix** (L6a, step 21, in `sema/blocks.mlx` and R4): a capture
of a borrow by value is a borrow of every anchor it carries **until the
extent ends**, as a by-reference capture is (r5). R4 (d) and (d′) then
refuse moving, freezing, deinitializing or using mutably any of those
anchors anywhere in S's body after the spawn, whatever block the view
was declared in. Fixtures `e6008_capture_inner_block` (27, 28, 29) and,
in step 28, the `80` shape.

### F3. K4 sees a captured class-qualified binding, not a captured borrow binding that reaches the same owner (breaks the guarantee)

Probes `53`, `55` (and `54`, which K4 does refuse).

K4 (step 17): "a sequential block's use of a captured class-qualified
binding is a borrow in the call's argument list". A binding of pointer
type is not class-qualified ("not through a pointer", LANG 3.1). So:

```mlx
const p = &list                                          // a borrow binding of `list`
each(list.items(), |x| { @discardError(p.*.append(x.* + 1)) })   // the walked block is freed; `x` dangles
```

is accepted: the block's use of `p` is not K4's case, and (d′) allows a
mutable use "through B itself". The same two levels down with `const q
= box.getMut()` and `q.*.names.clear()` (`55`). It is the critic's K4
program with one more name.

**Proposed fix** (L4, step 17): a sequential block's use of a captured
binding that is class-qualified **or a borrow binding** is a borrow, in
the call's argument list, of that binding and of every ancestor of it,
mutable when the body uses it mutably; the argument-list rule ("two
borrows of one owner, one of them mutable") compares ancestors, not
only owners. Fixture `e6008_block_same_call` (L4's head start has it
for the owner itself) gains the `p` and `q` shapes.

### F4. K9 refuses `undefined` for a pointer to a sealed type, not for an aggregate or container that holds one (breaks the guarantee)

Probes `63`, `64`, `18`.

K9 (3.6 #12): "no `undefined` pointer to a sealed or class-qualified
type; a `[*]T` of such a T is indexed only in T's home or in `unsafe`;
a class-qualified type is not the element of an unsealed container".
LANG 2.1: "`undefined` | refused for sealed and class-qualified types".
None of these names a struct with a `*const task.Scope` field, an array
of `Handle(u64)`, or `std.ArrayList(*const task.Scope)` (a pointer is
not class-qualified, so the container rule does not apply, and `resize`
leaves new elements undefined). `var h: Holder = undefined; h.s.*.spawn
{ ... }` spawns into whatever Scope pointer an earlier task left in the
frame or arena on that worker (2.6 (c)), and `var hs: [2]Handle(u64) =
undefined; hs[0].join()` joins a forged handle.

**Proposed fix** (L3, step 16): E7010 (E7013 in a sealed type's home
rule) for `undefined` of **any type that holds by value, at any depth,
a sealed or class-qualified type or an address whose pointee is one**;
the container and `[*]T` rules apply to such element types too
(`ArrayList(T).resize` takes only a T without them, a comptime check in
the container). No type that exists today holds one, so nothing in the
tree changes.

### F5. `parallel_reduce`'s `combine` runs on workers and is no thread entry (breaks the guarantee once S3's pool runs)

Probe `38`.

IF 5.1: `parallel_reduce(T, A, items, identity, map: @TaskEach(...),
combine: fn(A, A) -> A)`. `combine` is a plain function value; std
calls it on whichever worker merges two partial results. The thread
entries are literal bodies and, with K11, their `__drop` and
`__result_drop` (3.6 #3); the `map` body does not call `combine`; so R5
(globals), E7012 (foreign calls) and D3 (sibling waits) never start from
it. `fn add(a: u64, b: u64) -> u64 { merges += 1; return a + b }` is a
data race on `merges` that no rule sees. K11 closed the two generated
entries and left this third one.

**Proposed fix** (L6a, step 21): a function value given to a parameter
of function type of a T1 primitive is a thread entry (today the one such
parameter is `combine`), or `combine` becomes a `@TaskEach(fn(A, A) ->
A)` literal like `map`. The first keeps IF 5.1's signature; fixture
`e7008_reduce_combine` (W7002 from step 21, E7008 from step 23).

### F6. The two new primitives need sentences their rows do not have (gap; the "no new rule" sentence is wrong)

Probes `65` to `79` (the attacks), of which `65`, `66`, `69`, `70`,
`74` show what is missing.

Every attack on `parallel_chunks` and `parallel_map` is refused by a rule
that exists (a piece is a block parameter: kept is E6007 `67`, `77`;
captured is E7006 `68`, `79`; the source is `[]const` `76`; under a
guard E7016 `71`; two views of one owner E6008 `72`; plain elements
leave no arena address past the reset `78`) or by the overlap trap
(`73`). The primitives hold. But 3.4's "Both ... need no rule that
`parallel_for` does not need" is not right: they need, in their T1 rows
(IF 4 and IF 5.1 do not have the rows yet):

1. `size` 0: a trap at entry (`65`; otherwise unspecified: no run, an
   endless hand-out, or a division by zero);
2. the last piece holds the rest; zero items give no run (`66`);
3. **overlap measured in bytes** (`70`: `S` and `T` of different sizes
   overlap by bytes without sharing an index);
4. the code for "S and T are plain": no diagnostic is named (`74`);
   proposed MLX-E7006, checked per instance as `parallel_for`'s
   sendable check;
5. trusted parameters: `items`; `source` and `target` (T1's exemption
   from the call check, `69`).

**Proposed fix**: the two rows written into IF 4 and IF 5.1 with these
five points before step 21; this document's 3.4 corrected (done in this
commit, see "Corrections").

### F7. K3 makes `extern("syscall")` need `unsafe`, not a C extern with the same power (gap)

Probe `81`.

3.6 #1: "A function declared `extern("syscall")` is called only inside
`unsafe`". A program that declares `extern fn munmap(address: usize,
length: usize) -> i32` (mlxlibc's) and calls it from the main thread,
which is no thread entry (so E7012 does not apply), unmaps a page a
worker uses, in safe code. The guarantee already lists "every `extern`
call" in the trusted base (2.5), so this is inside the stated limits;
but page one reads as if K3 closed the system-call route, and it closed
one spelling of it.

**Proposed fix** (L1, step 15, for the owner to weigh): W7006 for every
call of an `extern` function outside `unsafe` (an error in the regime,
decided where reachable, as W7006 is), or at least for an extern whose
integer parameter reaches an address (the report's criterion of K3).
The count of such calls comes with L1's first deliverable.

### F8. The class of a struct that holds a `@shared` place and an owner is given twice (gap)

Probe `26`.

LANG 3.2: aggregates "take the weakest member, in the order `local` <
`transferable` < `shared`/`immutable` < `plain`" (transferable here) and,
in the same sentence, "one with a `@shared` place is `shared`". The
capture table's row 4 (by reference) and row 6 (by move, E6009 in an
each body) depend on which wins. Both readings are sound (shared:
every run reads the owner through a `const` path, R6), so this is a
gap, not a hole. **Proposed**: shared wins (a `@shared` place makes the
whole value non-copyable and shared), said in LANG 3.2 and fixed by a
fixture of `@threadClass`.

### F9. A local `const` `@shared` place: K5's fix tells the user to write it, nothing says it is not constant data (gap)

Probe `25`; `today/const_atomic_fold` (exits 1).

K5: a `var` captured by reference is E6009 "declare it `const` to share
it". LANG 3.4 (4) refuses a module-level `const` that holds a `@shared`
place (read-only pages) and says nothing of a local one, and nothing
says that a `const` of a `@shared` type is never folded or kept in a
register as a constant. Today a `const` u64 written by an atomic
through its address is read back as written (exits 1 at -O0 and -O2),
so the fix is a sentence (LANG 3.4: "a local `const` of a `@shared`
type is a place: it is in memory, and its reads are loads") and a
fixture `const_shared_local_runtime` in step 16.

### F10. Decision 5.4 (b) has no meaning for `parallel_*` (gap, for the owner)

Probe `75`. Under 5.4 (b) "its parent gets `Trapped` at the join";
`parallel_for`, `parallel_chunks` and `parallel_map` return `void` and
have no join. With (a) nothing is open. See the decisions below.

### F11. "No access to another thread's frame or arena" is too strong a sentence (wrong in the plan)

Probes `39`, `41`, `43`. Rows 4, 5 and 7 let a task read its spawner's
frame by reference inside the extent (LANG 2.4 argues exactly that
case). The guarantee's sentence in SMART-THREADS section 1 and LANG 2.4
says "no access to another thread's frame or arena". Corrected in this
commit to "no access ... except a read through a capture into an
extent that joins the reader, or the one item a `parallel_*` run is
given".

### Notes (no defect, but something step 17 or 21 must keep)

- **N1. The call check rests on two escape facts nothing tests yet**
  (`15`, `16`; verdict PLAUSIBLE): a store through `g.data()` of a guard
  of a module-level Mutex, and a by-value aggregate parameter (passed as
  the caller's storage, K1) whose slice is kept. Both should be
  `ESCAPES` or `CONTENTS` by `escape.mlx`'s rules ("a store into a
  caller's memory, or into memory this pass cannot name, lets the
  stored value escape"). Fixtures `e6007_kept_under_guard` and
  `e6007_kept_in_byvalue_aggregate` in step 17.
- **N2. A cast inside `unsafe` makes a static value** (`52`), so a view
  made in `unsafe` (every one of `owned.mlx`'s) is a borrow in the caller
  only by the type rule (4.3 clause 2). A `pub fn` of a sealed home that
  returns such a view **as an integer** (a `usize`) is seen by no type
  rule; T1's audit and the raw-wrapper report should list it.
- **N3. Defer bodies** (`58`): R4 must check a `defer` body where it is
  written (lexically inside the views in scope there), not where it runs.
  LANG says so for L0's states only.
- **N4. R5 for tasks is a warning from step 21 to step 23** (`37`, `83`):
  harmless while tasks are serial (until step 26); the plan must keep
  step 23 before step 26, as it does.
- **N5. K1 and receivers** (`23`): "a by-value struct or array
  parameter" should name `self: Self`; step 21's `param_alias_capture`
  gets that shape.
- **N6. Restrictions found** (not hazards): two disjoint elements of
  one array of owners cannot be written through two views (`49`); every
  indirect call with a borrow argument is refused (`20`); a `@Block`
  cannot return its parameter (`10`); a scope literal cannot return a
  Handle (`17`, E6007 by r4: the fixture should expect E6007, not
  E7006).

## K1 to K12: is each fix sufficient, and does it open something?

| | Fix (4.6, 3.6) | Sufficient? | Opens or leaves | Probes |
|---|---|---|---|---|
| K1 | a by-value aggregate parameter is copied into the context | **yes**. Still needed as merged (`today/k1_paramalias` exits 3); its way back, `const local = source`, is a real copy at -O0 and -O2 (`today/k1_constcopy` exits 0) | nothing; name receivers (N5) | 22, 23 |
| K2 | `@atomicRmw` on an address type takes `xchg` only outside `unsafe` | **yes**. A function value, a slice and a block are no atomic types today (`atomic_arguments.mlx`, `isAtomicType`) | nothing | 85 |
| K3 | `extern("syscall")` only inside `unsafe` (W7006) | **partly**: a C extern with an integer address is the same tool | F7 | 81 |
| K4 | a sequential block's use of a captured class-qualified binding is a borrow in the call's argument list | **no**: a captured borrow binding of pointer type reaches the same owner | F3 | 53, 54, 55 |
| K5 | row 4 by reference for a `const` only | **yes** for row 4 | F9 (the `const` `@shared` local it asks for); row 5's by-value form is F2 | 24, 25, 86 |
| K6 | the language document caught up (3.6 #2, #6) | **yes** (no rule) | nothing | — |
| K7 | L0's four sentences | **yes** for safety: a field target drops nothing, which is a stated leak, never a second drop | nothing new (step 14's code is not reviewed here: it is being built) | 84 |
| K8 | `guard_begin` at the entry of a by-value guard parameter | **yes** for liveness | a guard by value whose **data** is returned is F1, not K8's subject | 82, 02 |
| K9 | no `undefined` pointer to a sealed or class-qualified type; `[*]T` and containers of such T | **no**: aggregates, arrays and containers of such pointers | F4 | 18, 63, 64 |
| K10 | the parser flag cleared in the two expression parsers | **yes** (not a safety rule; no probe) | nothing | — |
| K11 | `__drop` and `__result_drop` are thread entries; `SharedAllocator` sealed | **yes** for those two | a third non-literal entry: F5 | 83, 38 |
| K12 | V15 (no container crosses), counts, `Turns` in S1b | **yes** (`std/src/thread.mlx` has `Turns` as merged) | nothing | — |

## The decisions (for the owner, a few minutes each)

**5.4: what a trap inside a task does.** Found: under (a) every probe
ends in a report, nothing is open. Under (b) the `parallel_*`
primitives, which return `void`, have no join to receive `Trapped`
(F10): (b) would need a rule for them first (a trapped run ends the
call with a trap, or `parallel_*` become fallible). **Recommendation:
(a) for the first version**, as the plan says; reason: it is the only
option whose meaning is complete for every primitive, and (b) can be
decided after Nebula runs on the pool with a rule for `parallel_*`. One
addition: the report of a trap in a `parallel_*` run names the run's
first index (`at`).

**5.5: the six holes.** Found: F1 and F4 are **not** among the six
holes. They are gaps in the rules for sealed and class-qualified types,
which the plan says have none of (a) to (c) ("Sealed owners have none of
(a) to (c)"); each has a one-sentence fix in a step of phase B (F4 in
step 16, F1 in step 17). They should be fixed, not listed. On the six
themselves nothing changes the recommendation: (b) and (d) are listed
per entry by `mlx-codemap threads`; (e)'s warning beside step 28 is the
plain-type half of F1 (`return &param` of a by-value parameter), whose
class-qualified half becomes an error with F1. **Recommendation: as
written** (all six open and stated, (e) as a warning beside step 28,
(a) at G3 with 5.8), **with F1 and F4 fixed before step 21**; reason:
the fixes are restrictions on forms no program writes today, while
closing any of the six costs a migration.

**5.6: what a task may read.** Found: the two primitives hold against
every attack in `65` to `79`; what they lack are five sentences in their
T1 rows (F6). Step 28 (L12a) reuses row 5, which has F2. **Recommendation:
(a)** (step 21 with V12 and both primitives, V12 lifted for owners in
step 28), **with F6's five sentences in IF 4 and IF 5.1 and F2 fixed
before step 21**; reason: the primitives need no new analysis, only
their rows, and F2 is a hole in row 5, which exists from step 21 whether
or not step 28 comes.

**5.7: a Safe Thread that does not stop.** Found: nothing in this review
bears on it; K12's looping thread has `Turns` from S1b as merged.
**Recommendation: (a)** (after `stopMs` a report, status 70); reason:
the only option that neither hangs silently nor lets a thread outlive
its scope, which the extents (I7) assume.

**5.11: tasks are not coroutines.** Found: the arena guarantee (one store
resets a task's values, probe `78`'s argument) and `threadlocal` rest on
a task staying on one thread from start to end; D3's refusals (`35`,
`47`) are the price, and no probe found a case the price does not
cover. **Recommendation: (a)**; reason: (b) breaks the per-thread arena
and the one-store reset, (c) is a second kind of function through the
whole language.

## What G2 still needs before it can pass

1. The owner's decisions 5.4 to 5.7 and 5.11 (above).
2. The findings F1 to F5 fixed in the design, or an answer from the
   owner that one is accepted as a stated limit (F5 and F7 could be;
   F1 to F4 should not), and F6, F8, F9 written.
3. The adversarial pass on `sema/borrows.mlx` **as code**, once step 17
   has landed: run this directory's probes that need no block literal
   (`01` to `07`, `11` to `16`, `20`, `49`, `50`, `56`, `57`, `59` to
   `64`, `84`) against it as fixtures, and the rest when step 20 brings
   block literals. Each NOT REFUSED verdict above is a fixture that must
   turn into a refusal.
