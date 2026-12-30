# Gate G2: the review prepared

Gate G2 stands before step 21 (SMART-THREADS.md 4.4): "an adversarial
review of `sema/borrows.mlx`, the capture table, the extents and the two
new primitives, with the twelve fixes K1 to K12 as its starting list;
and the owner's decisions 5.4 to 5.7 and 5.11." This is that review,
prepared so that the build line does not wait for it. The preparation
passed no gate and decided nothing. What was built of it since, the pass
on the code and the decisions are in the next section; what steps 20 and
21 built, and what the probes say of the compiler with tasks, in the last
but one; and step 28's one rule, reviewed the same way, in the last.

`sema/borrows.mlx` did not exist when this was prepared (it exists now as a head start without its walk, see the check below): step 17 builds it now (the
worktree `threads-l4` has its fixtures, the spec text of "Borrows" in
`spec/00-language/ownership.xml`, `std/src/owned.mlx`, and a first
`ir/thread_check.mlx` for the call check). So this review attacks the
**design it implements**, as written: LANG 4.3 (R4), SMART-THREADS 2.2
and K4, the capture table of SMART-THREADS 2.3 (LANG 5.5 with K1 and
K5), the extents (LANG 5.4, IF 4's T1), the classes they rest on (2.1,
LANG 3), and the two primitives `parallel_chunks` and `parallel_map`
(3.4, 3.6 #17, IF 5.1). The spec text in `threads-l4` says the same as
LANG 4.3 on F1 and F2 (its "Lives" rules are LANG's sentences), so those
findings are findings on it too; on F3 it says more than LANG and closes
it (see the check above).

## The pass on the code (`sema/borrows.mlx` as merged with steps 16 and 17)

This is item 3 of "What G2 still needs before it can pass": the findings
that belong to steps 14, 16 and 17 held against the code, then an attack
on the walk itself. Where a section below says "not decided" or "not
built" of one of these findings, this section is the later word.

**The decisions 5.4 to 5.7 and 5.11 are taken as recommended**: 5.4 (a),
5.5 as written with F1, F4, G1, G2 and G4 fixed before step 21 (they
are), 5.6 (a), 5.7 (a), 5.11 (a). F7 stays a stated gap: `W7006` asks for
`unsafe` around `extern("syscall")`, not around a C extern that takes an
integer address.

### The findings

"Before" is what the compiler with steps 16 and 17 merged did when this
pass began, found by running the same programs through it.

| | Before | Now | Fixtures (`tests/threads/`) | Spec |
|---|---|---|---|---|
| F1 | built, but for a view of an element or of a payload of a by-value parameter (`t[0].get()` of a `[2]Box`, `t.?.get()` of a `?Box`) | every shape is E6007, "a borrow of `b` cannot be returned: `b` is dropped when this function ends"; what is loaded through an address the parameter holds stays the caller's | `e6007_return_byvalue_param`, `borrow_return_through_byvalue_param_runtime` | `ownership.xml` Lives, Escapes |
| F3 | built | the same, with two programs of F3's shape without a block (`const p = &list` beside `list.items()`). **The block form waits for step 20**: `e6008_block_same_call` is listed in `tests/run_borrows.sh` as waiting, `e6008_block_same_call_ancestors` and `block_const_use_beside_view_runtime` are in `probes/g2/fixtures/` | `borrow_probes.txt` `same_list_through_binding`, `same_list_through_two_bindings` | Frozen |
| F4 | `undefined` refused to 64 levels and accepted beyond; the container rule asked only whether the element is class-qualified | beyond 64 levels refused; the container rule and the `[*]T` index rule take every element type `undefined` may not stand for, also for a type the lowering is the first to make | `e7010_undefined_holder`, `e7011_container_of_sealed_pointers`, `e7011_container_late`, `e7013_many_pointer_of_sealed_pointers`, `undefined_plain_holder_runtime` | `threads.xml` Depth, Placement, Undefined, Sealing |
| F8 | transferable | the same | `thread_class_mixed_runtime` | ComputedClass |
| F9 | built: the local lies in the frame, a read of it is E7007 | the same; the spec says it | `e7007_const_shared_local_read`, `const_shared_local_runtime` | SharedPlaces |
| G1 | a `for` over a pointer capture (`for *x in list.items()`) was refused; one that binds by value (`for x in list.items() { list.append(x) }`) was not | a `for` holds the view it goes over. Mlx has no payload captures, so the half about `if`, `while` and `match` has nothing to refuse; it is to be built with captures, should they come | `e6008_for_operand_changed`, `statement_head_view_runtime` | Lives, "A for's view" |
| G2 | argument lists only | the operands of a call, a literal, an index, a slice, an operator, an assignment and an atomic | `e6008_operand_changed`, `index_view_const_runtime` | Frozen, "One expression" |
| G4 | way (a) in every compile that holds the raw boundary; nothing said in the one that does not | way (b) says it there; see below | `e6001_generic_double_move`, `e6002_generic_copy`, `generic_plain_instance_runtime`, `w6002_generic_body`, `w6002_generic_unread` | MoveStates, Generic |
| G5 | R4 took an aggregate that holds an owner for non-copyable; copying it whole made second owners | the copy is E6002 too, for class-qualified owners | `e6008_owner_array_element_viewed`, `e6002_container_of_owners`, `move_container_of_owners_runtime` | CopyRule |
| G6 | built | the same, with fixtures | `e6008_union_from_borrow`, `e6007_part_of_borrow`, `union_from_borrow_scoped_runtime` | Derived |

**G2 is built narrower than its sentence in one place, on purpose.** An
operand that is a binding as it stands, or the address of one, is not
stale after a change: `fill(list, grow(list))` with `list: *List(u64)`
passes the same address either way. Only a move of the binding is refused
beside it. Whoever reads the sentence for step 21 should keep this.

**The probes' own files** are written for the whole design, and most do
not compile as they stand: they import `std.task`, write block literals,
or use forms Mlx does not have (`catch`, payload captures). With the
unused `std.task` import left out, `01`, `03`, `89`, `90`, `92`, `93`,
`96` and `97` are refused with E6007 or E6008 at the place they mean, and
`95`, which must pass, passes. The others that need no block literal
(`02`, `63`, `64`, `91`, `94`, `114`, `122` to `125`, `128` among them)
stop at a type or syntax error
first, which proves nothing; their shapes were written again in the
language as it is and are in the fixtures above. In `probes/g2/today/`
the G4 programs (`generic_*`, `comptime_value_double_move`) and
`l3/undefined_depth` are refused; the others still build, because they
use plain types, which R4 leaves alone by design (LANG 4.4).

### G4: both ways

Way (a) is there for every program: each instance's body is read with its
types after its lowering, by the move states, the copy and drop rules and
the borrow walk. The one compile that does not is
`--raw-boundary=count`, and there way (b) speaks: MLX-W6002, rule
`generic`, at each function `isGeneric` names an instance of which handles
a value with one owner.

The count: `tools/check_copies.sh` over 370 programs of the build (std,
the desktop, Nebula, the compiler) finds no W6002 and no W7005 place, in
generic bodies too, so **there was no double move and no use after a drop
in the tree to repair**. `tools/check_borrows.sh` over 961 programs finds
no E6007 and no E6008; 52 of them do not compile for another reason, the
number it was before this pass. The programs of `tests/` were not counted
with `check_copies.sh --tests`.

For step 21's gate: a warning site carries the function it lies in as a
sema symbol (`functionSymbol`), the same for every instance, and is kept
once a place. The function in the LIR carries its source instead
(`setSymbolSource`: the module and the byte of its name), because an
instance's LIR name differs. The gate joins the two by module and byte and
asks whether **any** instance of the function survives.

### The attack

286 programs were written against the walk: owners in loops with `break`
and `continue`, in `defer`, through optionals, error unions, tuples,
unions and fields of fields, conditional moves, shadowing, labelled
blocks, `comptime` branches, methods on temporaries, returns from nested
blocks, function pointers, `threadlocal` and `@shared` places, slices of
arrays of owners, `@bitCast` and `unsafe`. `tests/threads/borrow_probes.txt`
keeps 276 programs: 230 are refused with the code they name, and 46 run,
21 of these with a counter of drops that must come out even and 25 with a
check of what they read. The others were mistakes in the program, not in
the compiler. **55 of them built with the compiler this pass began with
and are refused now**: the shapes of G1, G2 and G5 above, and three holes
that no finding names:

- **An owner reached through a plain struct.** `const Context = struct {
  list: *List(u64) }` is no class-qualified type, so `wipe(context)`
  changed the list under a view of it, by value, by `*const Context`,
  through a slice or a union of them. Closed: r2 asks what can be reached
  (LANG 4.3 (d′); `e6008_plain_context`, `borrow_plain_context_runtime`).
- **A generic function's `*const T`** hid the same change
  (`e6008_plain_context_generic`).
- **`&c` of a by-value parameter that holds such an address**, and a
  method called on it, were no borrows. Closed with the first.

One refusal was wrong and is gone: a context whose callee makes the list
behind it grow was taken to be kept (E6007).

### What this pass leaves

- **A false refusal.** What a callee keeps of what is read through a
  parameter is one answer whatever the depth. A function that puts a
  plain context into another plain value and hands that to a function that
  makes a list behind it grow is refused at its caller (E6007). It refuses
  too much, not too little (`ownership.xml`, Calls, Limit).
- **Plain containers of plain owners.** A whole array, optional or error
  union of a `@noncopy` type *without* a class qualifier can still be
  copied, unwarned (`ownership.xml`, CopyRule, Limit).
- **A function nobody calls** is held to the rules of its own body, but
  not to what its calls keep: that check reads the lowered program, and an
  unreachable function is not in it. It says nothing wrong of what runs; a
  library's own tests must reach a function for its calls to be judged.
- **Not looked at here**, because they are not built yet: the block forms
  (step 20), F2, F5, F6 and G3 (step 21), G7 (step 32).

## The check of this preparation (a second agent, the same day)

A second, independent pass checked every finding below against the
documents' text, reran the six programs of `today/`, read the step 17
head start again (it moved meanwhile, see below) and attacked the angles
the first pass left out, with 32 more programs (`89_` to `120_`) and five
more runnable sequences in `today/`. What it changed here, each in place
with its reason:

- **F1, F2, F5, F6** stand; F1's proposed fix is reworded (probe `95`:
  as first written it refused the r2 example "the `f` of a by-value
  `ctx`"); F2 reaches pipeline stages too (probe `99`); F5 holds only if
  std combines on workers, which no document says (it is a gap either
  way); F6 gets a sixth point (probe `107`).
- **F3** stands against the plan's text (K4 as the critic wrote it, LANG
  "K4.", 4.6), but **not against the spec text of the step 17 head
  start**, which the first pass said repeats it: `threads-l4`'s
  `ownership.xml` "Frozen" says "a captured name is the binding itself,
  and its use counts as a borrow in the argument list of that call. A
  block that changes an owner while ... another argument of the call
  borrows it, is refused", for every captured name, not only
  class-qualified ones. That closes F3; the plan's sentence should follow
  it.
- **F4** is real, but by this review's own definition it is not "breaks
  the guarantee": its programs read an `undefined` address before it is
  assigned, which is hole (c). What it breaks is the plan's bound on hole
  (c) ("so owners, guards, handles and scopes cannot be made this way",
  LANG 2.6 (c); "Sealed owners have none of (a) to (c)", 2.5): it is
  **wrong in the plan**, and the fix stays as proposed.
- **New: G1 to G7** (below, after F11). Three of them break the
  guarantee as written: **G1** a view held by a statement head (`for`
  operand, payload capture) while the body changes the owner; **G2** a
  view and a mutable use or a move of its owner in one expression that
  is not an argument list; **G4** a generic function's body, which
  neither today's compiler nor step 14 as built checks for moves (a
  double drop, `today/generic_double_move.mlx` exits 2) and which step
  17's walk will have no types for. **G3** widens K1 (a by-value tuple is
  the caller's storage too, exits 2).
- **`sema/borrows.mlx` exists now** as a head start in `threads-l4`
  (commit d707f09c0: the rules as functions, the table of marks, without
  the walk: "What is not here yet is the walk itself"). The pass on it as
  code still waits for the walk.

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

**Proposed fix** (L4, step 17; one sentence, no analysis): a borrow made
from a by-value parameter's own storage (r1, the first clause of r2, r3
or r7 applied to the parameter or to a part of it reached without a
pointer) is a borrow of a local of the callee for the result rule; a
borrow loaded through an address the parameter holds (r2's "the `f` of
a by-value `ctx`") is the caller's and may be the result. *(The check:
an earlier wording, "every anchor is a parameter of address type",
refused `fn pick(ctx: Ctx) -> *const X { return ctx.f.*.get() }`, probe
`95`, because r2 anchors that borrow at `ctx`, a struct; the anchor's
type cannot tell the two cases apart, what the borrow is made from
can.)* `fn first(l: *const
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
extent ends**, as a by-reference capture is (r5). *(The check: every
extent that is a literal needs it, S of `s.spawn` and P of `p.stage`,
probe `99`, step 32; a `parallel_*` call needs nothing, its extent lies
inside the view's block, probe `98`.)* R4 (d) and (d′) then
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

### F4. K9 refuses `undefined` for a pointer to a sealed type, not for an aggregate or container that holds one (wrong in the plan; first rated "breaks the guarantee")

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

*(The check: the programs read an address before it is assigned, which
is hole (c), excluded from the guarantee by its own words; what is false
is the plan's bound on (c), LANG 2.6 (c) "so owners, guards, handles and
scopes cannot be made this way" and 2.5 "Sealed owners have none of (a)
to (c)". The fix below is still what makes those sentences true, and
step 16's E7010 in `threads-l3`, commit 67bcdb1b7, is the place.)*

**Proposed fix** (L3, step 16): E7010 (E7013 in a sealed type's home
rule) for `undefined` of **any type that holds by value, at any depth,
a sealed or class-qualified type or an address whose pointee is one**;
the container and `[*]T` rules apply to such element types too
(`ArrayList(T).resize` takes only a T without them, a comptime check in
the container). No type that exists today holds one, so nothing in the
tree changes.

### F5. `parallel_reduce`'s `combine` may run on workers and is no thread entry (breaks the guarantee once S3's pool runs, if std combines there)

Probe `38`.

IF 5.1: `parallel_reduce(T, A, items, identity, map: @TaskEach(...),
combine: fn(A, A) -> A)`. `combine` is a plain function value. *(The
check: no document says on which thread std calls it; RT 2.7 says only
"per-chunk partial results combined in the tree order of the splits",
and lazy binary splitting merges on the worker that finishes a split.
If std combined only on the calling thread after the last run, there
would be no race; the text must say one or the other, so F5 is at least
a gap, and a hole if std merges on workers.)* The thread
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
   from the call check, `69`);
6. *(the check)* the pieces are `items[at .. at + min(size, len - at)]`,
   computed without overflow (`107`: a `size` near the top of `usize`
   wraps a naive `at + size`, and a wrapped end overlaps another run's
   piece). A T1 audit point, inside the trusted primitive.

**Proposed fix**: the two rows written into IF 4 and IF 5.1 with these
six points before step 21; this document's 3.4 corrected (done in this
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

### Findings of the check (G1 to G7)

Ordered by severity, like F1 to F11; probes `89` to `120`.

#### G1. A view held by a statement head is no borrow binding (breaks the guarantee)

Probes `89`, `90`, `91` (and `94`, the boundary); run-time sequence
`today/for_operand_mutated.mlx` (exits 173 at -O0 and -O2).

R4 (d) and (d′) hold an owner still "while a borrow binding ... is in
scope", and a borrow binding is "the local **declared with it** as its
initializer" (LANG 4.3 (b); the spec's "Lives": "A borrow is the
initializer of a local declaration"). A `for` operand, an `if` or
`while` payload capture and a loop's pointer capture are no local
declarations:

```mlx
for x in list.items() {
    try list.append(x + 1)     // accepted: no borrow binding of `list` is in scope
}                              // the next iteration reads the block `append` gave back
```

The block goes back to the shared heap, so another thread may own it a
moment later. LANG 2.6 (a) says of owners "a view of it used after a
change is E6008"; this view is not refused. `for *x in list.items() {
consume(@move(list)); seen = x.*; break }` (`90`) is the same with a
move, which L0 allows there because the path leaves the loop; `if
find(&box) |p| { box.deinit(); return p.* }` (`91`) with a deinit.
`while list.items().len < 8 { try list.append(1) }` (`94`) is fine: the
view ends with the condition.

**Proposed fix** (L4, step 17): a borrow that is the operand of a `for`,
or the subject of an `if`, `while` or `match` that binds a capture, is
held by a borrow binding the statement declares, in scope for its body;
the item, index and payload captures are borrow bindings with it as
their parent. Fixtures `e6008_for_operand_changed`,
`e6008_for_capture_moved`, `e6008_payload_deinit`.

#### G2. A view and a mutable use or a move of its owner in one expression outside an argument list (breaks the guarantee)

Probes `92`, `93`; run-time sequence `today/index_borrow_then_mutable.mlx`
(exits 173).

"Two borrows of one owner, one of them mutable, in one argument list or
one literal are E6008 (`f(&o, o.items())`), and so are a borrow of `o`
and a move of `o` (`f(o.view(), @move(o))`)". An index, a slice bound,
an operator's operands are neither:

```mlx
const v = list.items()[grow(&list)]       // the slice is taken, `grow` reallocates, the index reads the old block
const w = list.items()[take(@move(list))] // the same with a move
```

**Proposed fix** (L4, step 17): the rule is said of **one full
expression** (an argument list, a literal, an index or slice, the
operands of an operator), not of an argument list. Fixtures
`e6008_index_mutable`, `e6008_index_move`.

#### G3. K1 names structs and arrays; a by-value tuple is the caller's storage too (breaks the guarantee; K1 holds in part)

Probe `102`; `today/k1_other_aggregates.mlx` exits 2 at -O0 and -O2: a
`(Big, u64)` parameter follows a write to the global it was passed from,
as `k1_paramalias` shows for a struct (an optional `?Big` is copied).

Row 7 with K1: "A by-value struct or array parameter is always copied
(it is the caller's storage)". A tuple is neither, so row 7 takes it
"by reference if declared outside", and a task reads the caller's
storage while the scope body writes it: K1's race again.

**Proposed fix** (L6a, step 21): "a by-value parameter is always copied
into the context" (a scalar is a copy anyway; the cost is K1's), with
the fixture `param_alias_capture` gaining a tuple and a receiver (N5).

#### G4. A generic function's body is checked neither for moves nor, as things stand, for borrows (breaks the guarantee)

Probes `103`, `104`; `today/generic_double_move.mlx` builds and drops one
value twice (exits 2 at -O0 and -O2), while the same body in a function
that is not generic is MLX-E6001 (`generic_double_move_plain.mlx`).

On this tree (origin/master) a second `@move` of a by-value parameter
inside a generic function is accepted. Step 14 as built keeps that and
says so (worktree `threads-lang`, `ownership.xml` "MoveStates": "The
body of a generic function is not read by these rules (it is not
analyzed before it is instantiated)"; its plan text: "sema does not type
it"). With `T = owned.Box(u64)` the block goes back to the shared heap
twice: R3 ("its `deinit` runs once") fails in safe code using none of
the six holes. And step 17's walk "reads what typing left for each node
(step 14's `sema/ownership_table.mlx`)" (`threads-l4`,
`sema/borrows.mlx`'s header), while LANG 4.3's Calls keys its marks "by
generic instance and AST node" and 5.3 checks block kinds "per generic
instance": the two steps of phase B disagree about whether sema sees a
generic function's instances, and the capture table (5.5) says nothing
of instances at all (`104`: `T = []const u8` must be E7006, `T = u64` is
row 7).

**Proposed fix** (L0's limit, before step 21; for the owner to place):
L0's move states and R4's walk run on each instance of a generic
function (the per-instance types the lowering already makes), and 5.5
says the capture table is applied per instance, as 5.3 says of block
kinds. Until then, a generic function whose body moves a value of a
type parameter, or holds a block literal, is refused in the safe-thread
regime. This is the one finding of the check that touches code as
merged: the compiler accepts `103`'s shape today.

#### G5. "Non-copyable" in R4 and the capture table, against step 14's arrays of owners (gap)

Probes `106`, and `49`'s premise. Step 14 as built: "An array, an
optional and an error union of a non-copyable type are copyable to the
type store". R4's r2 ("a local or a parameter `x` whose type is
class-qualified and non-copyable"), row 6 ("any other non-copyable
binding") and the definition of an owner read "non-copyable". If that is
the type store's word, `&boxes[0]` of a `[2]owned.Box(u64)` is no borrow
by r2's first clause, and no row of 5.5 matches the array (its class is
`transferable`, which rows 7 and 8 do not list). **Proposed**: LANG says
that for R4 and the table a type is non-copyable when it holds a
non-copyable type by value, whatever the type store's copyability.

#### G6. A union or error-union value built from a borrow (gap)

Probe `114`. Derived borrows name "an aggregate, tuple or optional built
from a borrow"; LANG 3.2 lists unions and error unions apart from
structs. `const u = U{ .view = list.items() }; consume(@move(list))` is
refused only if a union literal counts as an aggregate. **Proposed**:
"any value built from a borrow (an aggregate, a tuple, an optional, an
error union, a union)".

#### G7. T1's `pipeline` row does not say its build literal is called once (gap)

Probe `100`. Row 3 lets a `@Scope` literal move a captured owner because
"it runs exactly once"; IF 4 says "called exactly once" for `scope`,
`scopeAll` and `scopeWith`, and only "(the literal is the extent P)" for
`pipeline`. **Proposed**: the same words in `pipeline`'s row (step 32).

### What the check found right (the verdicts it reread)

The verdicts of `01` to `88` were reread against the sentences they
quote; apart from the ratings of F4 and F5 above, none was found wrong.
The check's probes that the rules refuse: `105` (E6007, a Lazy's make
block returning an owner around a captured borrow), `109` (E7006, an
owner as `parallel_reduce`'s accumulator), `110` (E4016, a nested each
capturing the outer item), `111` (E6007, a task returning a view of a
by-reference Frozen), `112` (E6007, a scope literal returning an outer
view), `113` (E6001, a spawn in a `defer` moving an owner), `116`
(E6008, a scope body changing a viewed owner), `117` (E7006, V12), `118`
(E7011 and E6007), `119` (E7007); safe as written: `94`, `98`, `101` (a
trap), `108`, `115`, `120`. Row 7's premise that `const a = global`,
`= arr[1]` and `= p.*` are copies holds today
(`today/const_from_global.mlx` exits 0).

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
| K1 | a by-value aggregate parameter is copied into the context | **partly** (the check): still needed as merged (`today/k1_paramalias` exits 3) and its way back holds (`today/k1_constcopy` exits 0), but "struct or array" leaves out a tuple, which is the caller's storage too (`today/k1_other_aggregates` exits 2) | G3; name receivers (N5) | 22, 23, 102 |
| K2 | `@atomicRmw` on an address type takes `xchg` only outside `unsafe` | **yes**. A function value, a slice and a block are no atomic types today (`atomic_arguments.mlx`, `isAtomicType`) | nothing | 85 |
| K3 | `extern("syscall")` only inside `unsafe` (W7006) | **partly**: a C extern with an integer address is the same tool | F7 | 81 |
| K4 | a sequential block's use of a captured class-qualified binding is a borrow in the call's argument list | **no** as the plan words it: a captured borrow binding of pointer type reaches the same owner. The step 17 head start's spec words it for every captured name, which holds | F3 | 53, 54, 55, 116 |
| K5 | row 4 by reference for a `const` only | **yes** for row 4 | F9 (the `const` `@shared` local it asks for); row 5's by-value form is F2 | 24, 25, 86 |
| K6 | the language document caught up (3.6 #2, #6) | **yes** (no rule) | nothing | — |
| K7 | L0's four sentences | **yes** for safety: a field target drops nothing, which is a stated leak, never a second drop | (the check) step 14 as built leaves generic functions' bodies unchecked: G4; arrays of owners copyable to the type store: G5 | 84, 103, 106 |
| K8 | `guard_begin` at the entry of a by-value guard parameter | **yes** for liveness | a guard by value whose **data** is returned is F1, not K8's subject | 82, 02 |
| K9 | no `undefined` pointer to a sealed or class-qualified type; `[*]T` and containers of such T | **no**: aggregates, arrays and containers of such pointers (inside hole (c), but against the plan's bound on it) | F4 | 18, 63, 64 |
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
closing any of the six costs a migration. *(The check adds: G1, G2 and
G4 are not among the six holes either, and belong on the same "fix
before step 21" list. G1 and G2 are one sentence each in step 17, on
owners only, so no existing program changes; without G1 the plan's own
claim for hole (a), "a view of it used after a change is E6008", is
false for the most common loop there is. G4 is L0's stated limit on
generic functions, which today's compiler shares, and is the one item
whose cost is more than a sentence: either the move states and R4 run
per instance, or a generic function that moves a value of a type
parameter or holds a block literal is refused in the regime until they
do.)*

**5.6: what a task may read.** Found: the two primitives hold against
every attack in `65` to `79`; what they lack are five sentences in their
T1 rows (F6). Step 28 (L12a) reuses row 5, which has F2. **Recommendation:
(a)** (step 21 with V12 and both primitives, V12 lifted for owners in
step 28), **with F6's six sentences in IF 4 and IF 5.1 and F2 fixed
before step 21** (for every literal extent: S now, P with step 32); reason: the primitives need no new analysis, only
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

**Where this stands** ("The pass on the code", above): item 1 is taken as
recommended; of item 2, F1, F3, F4, F8, F9, G1, G2, G4, G5 and G6 are
built, F7 is a stated gap, and F2, F5, F6, G3 and G7 have their sentences
and are built by steps 21 and 32; item 3 is done for everything that needs
no block literal. **What is left of the gate**: the probes with block
literals, once step 20 is merged.

1. The owner's decisions 5.4 to 5.7 and 5.11 (above).
2. The findings F1 to F5 and G1 to G4 fixed in the design, or an answer
   from the owner that one is accepted as a stated limit (F5 and F7
   could be; F1, F2, F3, G1, G2, G3, G4 should not; F4 restores the
   plan's own bound on hole (c)), and F6, F8, F9, G5, G6, G7 written.
3. The adversarial pass on `sema/borrows.mlx` **as code**, once step 17
   has landed: run this directory's probes that need no block literal
   (`01` to `07`, `11` to `16`, `20`, `49`, `50`, `56`, `57`, `59` to
   `64`, `84`, and of the check's `89` to `97`, `103`, `114`, and of the check of the follow-up `122` to `125`, `128`) against it
   as fixtures, and the rest when step 20 brings
   block literals. Each NOT REFUSED verdict above is a fixture that must
   turn into a refusal.
   *Since step 20:* the probes of sequential blocks alone answer as this
   review asks: `09` and `10` MLX-E6007, `53`, `54` and `55` MLX-E6008,
   and `105`'s program without its import of `std.task` MLX-E6007. The
   others name `std.task`, which is step 21's.

## The follow-up (a third pass: sentences, fixtures, rows, K4, G4)

A third agent did what the check left open. It passes no gate and
decides nothing: every sentence below is **proposed by G2's review**,
written where its rule lives and marked so there (LANG, IF 4 and 5.1,
SMART-THREADS 2.2, 3.6 #12, 4.6, 4.8, step 17), and the decisions stay
the owner's. Its files: `probes/g2/fixtures/` (34 fixtures in the
planned syntax, a refused and an accepted one for each standing
finding, each with a header that quotes its sentence; none builds
today: master has no classes and no block literals) and six more
programs in `probes/g2/today/` (G4).

### The code ahead of the plan

Read in the phase B worktrees (read-only); where they and the plan
disagree the code is the fact, and the plan's text now says so:

- **F4, its `undefined` half, is built.** Step 16 (`threads-l3`
  67bcdb1b7, `sema/classes.mlx` `undefinedFault` and `flows`) refuses
  `undefined` of any type that holds by value, at any depth (arrays,
  optionals, error unions, tuples, structs, unions), a sealed type
  (E7013), a class-qualified address, or a pointer, many-pointer or
  slice to a sealed or class-qualified type (E7010). Probes `63` and
  `18` are refused by it (by reading; nothing with `task.Scope` builds
  yet). What stays open of F4 is the container half: step 16's
  "Placement" rule and `uncheckedIndex` name a class-qualified T only,
  so `std.ArrayList(*const task.Scope)` (`64`) still passes. LANG 2.1's
  row and SMART-THREADS 3.6 #12 and 4.8 are corrected.
- **F8 is decided by step 16 as built**, not as the review proposed:
  `threads.xml` "ComputedClass" and `store.mlx` `classAt` take the
  weakest member in the order local, transferable, shared, immutable,
  plain, so a struct with a `@shared` place and an owner is
  **transferable** (row 6), and `shared` ranks below `immutable`. Both
  readings are sound (F8 above); LANG 3.2 is proposed to follow the code.
- **G4 is a defect of the compiler as merged** (below), and LANG 4.2's
  "In generic code the rule applies per instance" is false against it;
  the sentence is marked.

### The sentences against the 120 probes

For each sentence: the probes it must refuse, the probes accepted for a
good reason that it must not refuse (each read against the sentence),
and any probe that changes sides. The accepted probes are `22`, `23`,
`25`, `39`, `41` to `44`, `46`, `66`, `69`, `84`, `94`, `98`, `100`,
`101`, `108`, `115`, `120` (and `52`, `81` outside the guarantee, `73`,
`75` traps); none of the refused probes is made acceptable by a
sentence.

| | Where it lives | Refuses | Must not refuse (checked) | Changes sides | Fixtures (refused / accepted) |
|---|---|---|---|---|---|
| F1 | LANG 4.3 (b), 4th bullet; step 17 spec "Lives" | `01`, `02`, `03`, `96`, `97` | `95` (`ctx.f.*.get()`: loaded through an address); `42`, `120` (a Handle or Thread from a `*const Scope` parameter: r2's second clause, not the parameter's storage); a slice of a by-value `@immutable([]const u8)`; `Frozen.forever` (made in `unsafe`) | none. *(The first draft of this sentence named r3 without "or a slice"; it would have refused `tail(v)[1..]`, so the sentence says "without a pointer or a slice".)* | `e6007_return_byvalue_param` / `borrow_return_through_byvalue_param_runtime` |
| F2 | LANG 5.5 (row 5) and R4 (d); step 21 | `27`, `28`, `29`, `80`, `99` | `98` (a `parallel_*` extent inside the view's block); `39`, `43`, `46` (row 7, no borrow); `86` stays E6008 | none | `e6008_capture_inner_block` / `capture_view_inner_block_runtime` |
| F3 (K4) | LANG 4.3 "Sequential literals"; step 17 spec "Frozen" | `53`, `55` (`54`, `116` stay E6008) | `46` (its block uses the scope parameter, a const use, beside a slice argument); `88` stays E7016 | none | `e6008_block_same_call_ancestors` / `block_const_use_beside_view_runtime` |
| F4 | LANG 2.1; SMART-THREADS 3.6 #12; step 16 spec "Placement" | `64` (`63`, `18`: step 16 as built) | `66` (`[0]u32 = undefined`); `var t: turns.Turns = undefined` (59 loops); containers of plain pointers | none | `e7011_container_of_sealed_pointers` / `undefined_plain_holder_runtime` |
| F5 | LANG 4.8; IF 4 (`parallel_reduce`) | `38` | `109` stays E7006; `44` | none | `e7008_reduce_combine` / `reduce_combine_pure_runtime` |
| F6 | IF 4 (two rows), IF 5.1 | `65` (trap), `70` (trap), `74` (E7006), `107` (no wrap) | `66`, `69` (`items` trusted for the nested extent), `108` (the body's checked index traps, not the primitive); `67`, `68`, `71`, `72`, `76` to `79` stay refused by their own rules; `73` stays a trap | none | `e7006_map_nonplain`, `parallel_chunks_size_zero_trap`, `parallel_map_overlap_bytes_trap` / `parallel_chunks_edges_runtime` |
| F7 | LANG 6.1; SMART-THREADS 3.6 #1; step 15 | `81` (from "outside the guarantee" to W7006: the point of F7) | no other probe calls an `extern` | `81`, by intent; outside the probes, every C call outside `unsafe` in a program that enters the regime (L1's count) | `w7006_c_extern_outside_unsafe` / `c_extern_in_unsafe_runtime` |
| F8 | LANG 3.2 (as step 16 builds it) | — (a class, not a refusal) | — | `26`: from undecided to row 6 (transferable); under the review's "shared wins" it would have been row 4 | `e6009_mixed_struct_in_each` / `thread_class_mixed_runtime` |
| F9 | LANG 3.4 | — (a place rule; `const n = hits` is E7007 already) | `25` stays accepted, now with its sentence | none | `e7007_const_shared_local_read` / `const_shared_local_runtime` |
| G1 | LANG 4.3 (b), 1st bullet; step 17 spec "Lives" | `89`, `90`, `91` | `94` (a condition that binds nothing); `46` (`for *x in xs` over a slice parameter: no borrow); `108` (writes through `c`, a capture derived from the statement's own binding, which (d′) allows) | none | `e6008_for_operand_changed` / `statement_head_view_runtime` |
| G2 | LANG 4.3 (d′); step 17 spec "Frozen" | `92`, `93` | `94`; `101` (`a.get().* + b.get().*`: two owners) | none | `e6008_index_mutable` / `index_view_const_runtime` |
| G3 | LANG 5.5 (by-value parameters); SMART-THREADS 2.3 | — (a copy, not a refusal; `102` is answered) | `22`, `23` | none | `w7001_byvalue_tuple_param_copied` (the copy warns: it shows the capture is by copy) / `param_alias_capture_runtime` |
| G4 | LANG 4.2 and 5.5; step 14 spec "MoveStates"; step 17 spec "Calls" | `103`; `104` | no other probe has a generic function | `104`'s `T = u64` instance under way (b): refused for its block literal, where way (a) accepts it as row 7 | `e6001_generic_double_move` / `generic_plain_instance_runtime` |
| G5 | LANG 4.4; step 17 spec "Owner" | `49`'s premise; `106` becomes row 6 (by move) | `84`, `30`, `31` | `106`: from undecided to accepted (row 6) | `e6008_owner_array_element_viewed` / `owner_array_moved_into_task_runtime` |
| G6 | LANG 4.3, derived borrows; step 17 spec "Derived" | `114` | — | none | `e6008_union_from_borrow` / `union_from_borrow_scoped_runtime` |
| G7 | IF 4 (`pipeline`); step 32 | — | `100` (now accepted by a stated contract) | none | `e6009_stage_moves_owner` / `pipeline_build_moves_once_runtime` |

F10 is the owner's (decision 5.4) and F11 was corrected by the first
pass; neither has a sentence to build.

### The rows IF 4 and IF 5.1 lacked

Written into IF 4 (T1) and IF 5.1 as proposed: `parallel_chunks` and
`parallel_map` with F6's six points (`size` 0 traps at entry; the pieces
`items[at .. at + min(size, items.len - at)]`, the last holding the
rest, zero items no run; overlap of the two byte ranges, which may have
elements of different sizes; MLX-E7006 per instance for `T` and `S` that
are not plain; `items`, `source` and `target` trusted; the bound
computed without overflow, `at` advancing while `items.len - at >
size`), their signatures and a semantics bullet; `parallel_reduce`'s
`combine` a thread entry (F5); `pipeline` "called exactly once" (G7).

### K4's wording (F3)

The plan now says the same in LANG 4.3 "Sequential literals", LANG's
round-3 critic section (a note under the critic's K4 fix, whose words
are kept), SMART-THREADS 2.2 (a second example line), 4.6 (K4's row),
4.8 (F3's row, unchanged) and step 17's text: **a sequential literal's
use of any captured name is a borrow of that binding in the argument
list of the call that receives the literal, mutable when the body uses
it mutably; a mutable use stands for a mutable use of every ancestor
(d′), so the two-borrows rule compares ancestors, not only owners.**

Where the step 17 head start (`threads-l4`, 87a095f5f, read-only)
differs:

- Its spec text (`ownership.xml` "Frozen", fourth rule) says "a
  captured name is the binding itself, and its use counts as a borrow
  in the argument list of that call": the first half, for every name.
  With its second rule ("a mutable use ... stands for a mutable use of
  every ancestor") it closes F3; its third rule still says "two borrows
  of one owner" without "compares ancestors", which the proposed
  sentence makes explicit (and G2 widens to the operands of one expression, as the check of the follow-up words it).
- Its fixture `e6008_block_same_call.mlx` says in its header "its use
  of a captured class-qualified binding" and has the owner shape only;
  the `p` and `q` shapes are `probes/g2/fixtures/e6008_block_same_call_ancestors.mlx`.
- Its copies of SMART-THREADS step 17 and of LANG's critic section
  still read "a captured class-qualified binding"; this branch's text
  replaces them when the two meet.
- `sema/borrows.mlx` there has no walk yet, so there is no code to
  compare.

### G4 in the compiler as merged

**What happens today.** On this worktree's `mlx4` (master 988ffb08b)
and, the same, on step 14's as built (`threads-lang` 2ef2dc259, whose
own spec says "The body of a generic function is not read by these
rules"), at -O0 and -O2 (`probes/g2/today/`, `run.sh`):

| Program | A generic function ... | Result | Not generic |
|---|---|---|---|
| `generic_double_move.mlx` | moves its by-value parameter twice | builds, **two drops** of one value (exits 2) | MLX-E6001 (`_plain`) |
| `generic_use_after_move.mlx` | reads its parameter after moving it into a callee that dropped it | builds, reads what `deinit` wrote (exits 99) | MLX-E6001 (`_plain`) |
| `generic_method_double_move.mlx` | is a method with a `comptime T` parameter of a type that is not generic | builds, two drops (exits 2) | — |
| `generic_type_method_double_move.mlx` | (contrast) is a method of a generic type `Holder(T)` | MLX-E6001: analyzed per instance | — |
| `generic_copy_owner.mlx` | is called with an owner type and copies its parameter twice (`const a = x`) | builds, **three drops** (exits 3) | MLX-E6002 (`_plain`) |

These are single-threaded programs: a double free of a heap block, with
or without threads. With `T = owned.Box(u64)` the block goes back to the
shared heap twice.

**Where sema skips the body.** `compiler/selfhost/sema/functions.mlx`:
`isGeneric` (line 17: a parameter without a type, or a `comptime` one)
is tested in `root` (line 259), which analyzes a module's functions, and
in `analyzeAggregateMethods` (line 172), which analyzes a type's methods,
also those of a generic type's instance. A generic function's body is
therefore never given to `analyzeFunction`, where the move and copy
checks run (`flow` today; step 14's `ownership.function`, called from
`analyzeFunction`, `threads-lang` `sema/functions.mlx:101`, behind the
same tests at lines 183 and 270). `analyzeInstanceBodies` (line 211)
analyzes the methods of each generic *type* instance, which is why
`Holder(T).twice` is refused. The body is typed only by the lowering,
once an instance (`ir/lower.mlx` `ensureGenericInstance`, line 1986),
which checks no ownership. Step 17's walk reads what typing leaves in
step 14's `ownership_table` (`threads-l4`, `sema/borrows.mlx`'s header),
so it has nothing for these bodies either.

**How many generic functions move or drop a value of a type
parameter.** Counted by a script over the sources (a text match on
`comptime X: type` and `anytype` parameters and the bodies' `@move` and
`.deinit()`; no code graph index exists in this worktree, and building
one is not this role's; a recount with `mlx-codemap` is the check), type
constructors (`fn ... -> type`) left out because their methods are
analyzed per instance:

- **The tree as merged: 361 generic functions** (std 27, projects 7,
  compiler 254 of which 253 are the generated C bindings under
  `compiler/libc/*/api` with `anytype` parameters, tests 73). **None
  moves a value (`@move` appears in none of them) and none calls
  `deinit` on one.** The implicit drop is the only form: a by-value
  parameter of a type-parameter type is dropped at the function's end
  when its type has a `deinit`; std has 26 such functions (`math`'s
  `minOf`, `maxOf`, `clampOf`, `absoluteOf`; `hash`'s `wordOf`,
  `hashFields`, `autoHash`, `eqlFields`, `autoEql`; the `print` and
  `format` families with `anytype` arguments), projects 1, tests 36,
  and the calls read (not all) instantiate them with numbers, hash map
  keys (`containers/hash_map.mlx` hands its `K` to `autoHash` and
  `autoEql` by value), plain structs and argument tuples; whether any
  instance in the tree takes a type with a `deinit` is not known by
  reading, and is what way (b)'s warning would count.
- **Phase B adds the shape G4 is about**, in std itself: the step 19
  head start (`threads-s2` 3e37c6483) has three generic functions that
  move a value of a type parameter, `std.sync.freeze` (`sync.mlx:187`,
  IF 5.3's own signature), and `make` and `freeze` in
  `std/src/sync/frozen.mlx` (lines 58, 146), and one that
  deinitializes one through a pointer inside `unsafe` (`drop`, line 66).
  `threads-lang`, `threads-l3` and `threads-l4` add none (`l3`'s
  `e7013_sealed_generic` deinitializes a concrete `Token`, not a T).
- *(The check of the follow-up.)* `isGeneric` is true for **any**
  `comptime` parameter, a value too (`value.extra & 1`), so a function
  whose types are all concrete is unchecked as soon as it takes a
  `comptime n: usize`: `today/comptime_value_double_move.mlx` drops a
  concrete `Owner` twice (exits 2, -O0 and -O2). The count above left
  these out; by the same script the tree has 53 functions with a
  `comptime` value parameter (24 in `tests/`, 21 of them the invalid
  `array_lengths_invalid` inputs, 5 in `std/bootstrap/fmt` with `anytype`,
  1 in Nebula's `blend.mlx`), and none of them moves or deinitializes
  anything (`@move` and `.deinit()` appear in none of their files).
  The count also bounds only the **move and drop** half of way (b):
  its sentence refuses, besides, any expression of an *address* of a
  non-copyable or class-qualified type in such a body (needed: a
  generic body is no more checked for borrows than for moves). In the
  tree as merged no function with a `comptime T: type` parameter takes
  an address of a std container (a text search), and the `anytype`
  print family meets one only where a program prints the address of a
  non-copyable value; the warning's own count is the measure.

**The two ways out, with their cost.**

- **(a) Sema checks each instance.** `sema/functions.mlx` gains for
  generic functions what `analyzeInstanceBodies` does for generic types:
  the instances sema meets at the calls it types (explicit or inferred
  `comptime` arguments, LANG 5.3), each body typed with its arguments
  bound (with the instance salt), then step 14's ownership walk and
  step 17's borrow walk on it; a diagnostic is said once a node and
  names the instance chain. *Gains:* generic code is checked like any
  other; `std.sync.freeze` stays a free function; generic task code
  gets its capture table per instance (`104`: row 7 for `u64`, E7006 for
  `[]const u8`). *Costs:* every generic function's body is typed twice,
  by sema and by the lowering, once an instance (the `print` and
  `format` families have one instance an argument tuple type, so the
  count follows the program's call sites); `if comptime` branches dead
  for an instance must be skipped as the lowering skips them; bodies
  sema has never typed (the `fmt` writers, the 253 C bindings) may show
  errors sema's typing has never met; several hundred lines in the files
  steps 14 and 17 are changing now (`sema/functions.mlx`,
  `declarations.mlx`, the type store's instance records). A large
  change, and the right end state.
- **(b) The regime refuses such bodies.** One check where the lowering
  lowers an instance of a generic function (it knows every
  expression's type there): outside `unsafe`, an expression of a
  non-copyable or class-qualified type or of an address of one, or a
  block literal, is MLX-W6002 with the rule `generic` ("the body of a
  generic function is not checked for moves and borrows: `T =
  owned.Box(u64)` makes a non-copyable value here; make it a method of
  a generic type"), an error in the safe-thread regime as every W6002
  is (step 21's gate). The functions of T1 (`scope`, `parallel_*` are
  generic and hold a `Scope` or block values) and the homes of sealed
  types (`std.sync`'s `freeze`, `make`, `drop`) are left to their
  audit. *Gains:* about a hundred lines in one place, no second typing;
  by the count above no function in the tree as merged moves or deinitializes a T value (an instance with a non-copyable `T` would be named by the warning's own count), and
  outside the regime the warning makes today's double drop visible in
  every program (single-threaded ones too), which step 14's staging
  then turns into an error. *Costs:* user generic code over owners and
  borrows (a generic helper over `Box(T)`, a generic function with a
  task literal) is refused in the regime until (a); `std.sync`'s three
  functions are trusted by hand (or move into `Frozen(T)` as methods,
  which are analyzed per instance today); probe `104`'s `u64` instance
  changes sides.

**Recommendation for the owner:** **(b) before step 21**, on step 14's
warning channel (the warning for every program, the error in the
regime through step 21's gate), and (a) as the lift, listed on page one
as a restriction of the first version ("a generic function does not
move, copy or borrow an owner in the safe-thread regime; a method of a
generic type does"). Reason: (b) is small, meets no `@move` or
`deinit` of a T value in the tree as merged (its warning names any
instance with a non-copyable T) and closes a double free that exists
today; (a) is the right
end state but touches the two files steps 14 and 17 are building and
doubles the typing of generic code. The compiler is not changed here.

## The check of the follow-up (a fourth pass, adversarial)

A fourth agent checked the follow-up: it reran its programs, read the
code it cites, and tried to get a program past each new sentence from
about ten angles, and to find a reasonable program a sentence refuses.
It passes no gate and decides nothing; what it changed is marked
"worded again by the check of its follow-up" where the rule lives, the
fixtures quote the new words, and probes `121` to `128` and four
programs in `today/` carry the evidence.

**Rerun and reread (stands).** The six G4 programs and their contrasts
give the follow-up's results (2, 99, 2, refused, 3, refused; refused
twice for the plain variants), -O0 and -O2. `isGeneric` is tested in
`root` (line 259) and `analyzeAggregateMethods` (line 172),
`analyzeInstanceBodies` is line 211, `ensureGenericInstance` is
`ir/lower.mlx:1986`. F8 is as step 16 builds it (`threads.xml`
"ComputedClass": the weakest member in the order local, transferable,
shared, immutable, plain; `@threadClass` 4 is transferable, which
`thread_class_mixed_runtime` tests). F4's `undefined` half refuses a
three-level array of pointers to a sealed type with step 16's own
compiler (MLX-E7010). The step 17 head start says what the follow-up
quotes (its "Frozen" fourth rule names "a captured name"; its fixture
header and its plan text say "class-qualified binding"). The IF rows of
`parallel_chunks` and `parallel_map` hold against every attack tried
(below); `pipeline`'s "called exactly once" and F7's sentence stand
(std's own C externs are 38 declarations in `android.mlx` and
`vulkan/system.mlx`, none on the main path, so the W7006 count is the
programs' own).

**Refuted or incomplete, and worded again:**

| | What the follow-up's sentence did | Probe, run-time witness | Now |
|---|---|---|---|
| G2 | "in one full expression": read at the top level it misses `92` (`&list` is nested in `grow`'s argument list); read at any depth it refuses `list.append(list.items().len)`; and an assignment is no expression of its list | `122` (wrongly refused), `123`; `today/assign_target_then_mutable.mlx` exits 7: the store lands in the block the right side gave back | an operand whose *value* is a borrow of `o` against another operand that contains a mutable use or a move of `o`; the operands of a call, a literal, an index or slice, an operator, and the target and value of an assignment |
| G1 | held the statement's binding for the `else` too; covered a pointer capture only when the operand is a borrow | `125` (wrongly refused: lookup-or-insert), `124`; `today/for_pointer_capture_local_array.mlx` exits 99 | in scope for the body or branch that binds the captures; a pointer capture of a place that is no borrow is `&` of its element or payload. This also closes F1 through a capture (`if o \|*p\| { return p.*.get() }` of a by-value optional owner, in `124`) |
| F2 | "in the whole body of S after the literal", read in the text | `121`: a loop deinitializes the anchor before the literal in the text, after it in time | everywhere S can run after the literal: a loop around it, and S's `defer` and `errdefer` bodies, which run before the extent joins (L0 already refuses a *move* in a defer; a mutable use is (d′)'s) |
| G3 | "a by-value parameter ... is captured by copy", over the whole table | `127`: a by-value `owned.Box` in an each body and a `Guard` in a task would be copied | a by-value parameter **that row 7 takes**, whatever its type; rows 2 to 6 keep the others; new fixture `e6009_byvalue_owner_param_captured` |
| F5 | "a function value given to ... is a thread entry" | `126`: a `combine` chosen at run time names no function | when the argument is no function's name, every address-taken function of its type (R5's own approximation for indirect calls) |
| G6 | values *built from* a borrow | `128`: `keep = pair.x` of LANG's own borrow binding `pair` is refused only if a field read counts as a load through the address of a borrow binding, which the text does not say | and a part *taken from* such a value (a field or element read by value, a payload, `.?`, `orelse`, `catch`, `try`) |
| F4 | wrote "at any depth" for step 16 as built | `today/l3/undefined_depth.mlx`: `undefinedFault` returns "no fault" past 12 levels; a pointer to a sealed type 14 arrays deep is `undefined` and builds with step 16's compiler | LANG 2.1 marked; for step 16: a type the test cannot finish judging is refused |
| G4 | counted functions with `comptime X: type` and `anytype` | `today/comptime_value_double_move.mlx` exits 2: `isGeneric` is true for a `comptime` *value* parameter too, so a function with concrete types and one `comptime n: usize` is unchecked | way (b)'s sentence names every function `isGeneric` names; the count (53 such functions, none moves or deinitializes) and the note that the count bounds only the move half of (b), not its address half, are in "G4 in the compiler as merged" |
| fixture | `param_alias_capture_runtime` wrote the value it read (7 into 7) | — | it could not tell a copy from a reference; the runs now write the value read plus one and check 8 |

**Probes that change sides because of these corrections:** `122` and
`125` stay accepted (the follow-up's wordings refused them); `121`,
`123`, `124`, `126`, `127` and `128` are refused (they passed the
follow-up's wordings). None of the 120 earlier probes changes sides
against the corrected sentences: `92`, `93` (G2), `89` to `91` (G1),
`27`, `28`, `29`, `80`, `99` (F2), `38` (F5), `114` (G6) stay refused;
`94`, `98`, `101`, `108`, `22`, `23` stay accepted (each reread against
the new words: `94` binds nothing; `101`'s two views are of two owners;
`108` writes through its capture; `22`, `23` are row 7).

**The attempts, a sentence at a time** (held: no program got past it;
each line names the angles tried):

- F1 — a Box, a Guard, a Mutex by value; an optional, an array, a tuple
  of an owner by value (`b.?.get()`, `b[0].get()`); through `&b` and a
  helper that returns it; through a block; wrapped in an aggregate or an
  optional; stored through an out-parameter (E6007 by (c)); a by-value
  receiver; a pointer capture (closed by G1 as worded again); a generic
  by-value `T` (G4). Not refused wrongly: `ctx.f.*.get()`, a slice of a
  by-value `@immutable([]const u8)`, a length, a moved owner. **Holds**
  (with G1's capture clause).
- F3 (K4) — the `p` and `q` shapes; a second binding `const r = p`; a
  name captured through two nested blocks; a `@Scope` literal; passing
  `p` on as `*List`; the receiver form; a const use of `p` beside
  `mutateAll(&list, ...)` (refused, rightly: the callback may see a
  reallocation). Not refused wrongly: a block that changes an owner no
  argument borrows. **Holds.**
- F6 rows — `size` 0 and near the top of `usize`; zero items; a length
  of `size - 1`, `size`, `size + 1`; `S` and `T` of different sizes;
  a zero-sized element (an empty range overlaps nothing); `source ==
  target`; a body capturing a slice of `target` (row 2); a nested
  primitive on the run's own piece; a source index past the end (the
  body's checked index). **Holds.**
- F9, G5, G7 — a read of the `const` place by value (E7007), its
  address as `@shared(*T)`; `[2]Box`, `?Box`, an error union of one;
  `pipeline`'s build literal moving once, a stage moving (E6009).
  **Hold.**
- F7, F8 — the owner's choice and step 16's code respectively; nothing
  to get past.
- G1, G2, F2, G3, F5, G6, F4, G4 — the table above.

**Consistency after the edits.** LANG 4.3 (b), (d′) and "Derived", 5.5
(row 5 and the K1 bullet) and 5.10, SMART-THREADS 2.3 (row 7's cell)
and 4.8 (the rows of F2, F4, F5, G1, G2, G3, G4), the fixtures' quoted
sentences and the checklist below now say the same. The table "The
sentences against the 120 probes" above is the follow-up's and is read
with this section for F2, F5, G1, G2, G3 and G6.

## What steps 16, 17 and 21 must build because of G2

One line a finding (step; file; the sentence, in the document named;
the fixtures in `probes/g2/fixtures/`). Steps 14, 15 and 32 are named
where a finding belongs there. **Built**: F1, F3 (but for its block
fixtures), F4, F8, F9, G1, G2, G4, G5 and G6, some with other fixture
names than here ("The pass on the code" has the names in `tests/threads/`);
F2, F5, F6 and G3 in step 21, with what the lines of F3, F8, G4 and G5 say
of steps 20 and 21. **To build**: G7 in step 32.

- **F1** — step 17; `sema/borrows.mlx` (the result rule), spec
  `ownership.xml` "Lives" third rule and "Escapes"; LANG 4.3 (b) "a
  borrow made from a by-value parameter's own storage ... is no
  result"; `e6007_return_byvalue_param`,
  `borrow_return_through_byvalue_param_runtime`.
- **F2** — step 21 (step 28 inherits it); `sema/blocks.mlx` (row 5) and
  `sema/borrows.mlx` (anchors held to the extent's end, wherever S can
  run after the literal: a loop around it and S's defers too); LANG 5.5
  "a capture of a borrow by value is a borrow of every anchor it carries
  until the extent X ends"; `e6008_capture_inner_block` (with probe
  `121`'s loop), `capture_view_inner_block_runtime`.
- **F3 (K4)** — step 17; `sema/borrows.mlx` (a block's uses as borrows
  in the call's argument list, ancestors compared), spec "Frozen" third
  and fourth rules; LANG 4.3 "Sequential literals" "any captured name
  ... compares ancestors"; `e6008_block_same_call` (head start),
  `e6008_block_same_call_ancestors`, `block_const_use_beside_view_runtime`.
- **F4** — step 16; `sema/classes.mlx` (the container rule and
  `uncheckedIndex` take `undefinedFault`'s test; the `undefined` half is
  built, but stops at 12 levels and answers "no fault" beyond: it should
  refuse, `today/l3/undefined_depth.mlx`), spec `threads.xml`
  "Placement"; LANG 2.1 "the container rule and the `[*]T` index rule
  apply to every element type T that `undefined` may not stand for";
  `e7011_container_of_sealed_pointers`, `undefined_plain_holder_runtime`.
- **F5** — step 21; `sema/thread_table.mlx` and `ir/thread_check.mlx`
  (a function value given to a T1 primitive is a thread entry; one that
  is no function's name makes every address-taken function of its type
  one), `std/src/task.mlx`; LANG 4.8 and IF 4 `parallel_reduce`;
  `e7008_reduce_combine` (with probe `126`'s shape),
  `reduce_combine_pure_runtime`.
- **F6** — step 21; `std/src/task.mlx` (the traps, the cutting without
  overflow), `sema/thread_table.mlx` (the rows, E7006 per instance); IF
  4 rows `parallel_chunks`, `parallel_map` and IF 5.1;
  `e7006_map_nonplain`, `parallel_chunks_size_zero_trap`,
  `parallel_map_overlap_bytes_trap`, `parallel_chunks_edges_runtime`.
- **F7** — step 15, the owner's choice; `sema/unsafe_boundary.mlx`;
  LANG 6.1 "W7006 for every call of an `extern` function outside
  `unsafe`"; `w7006_c_extern_outside_unsafe`, `c_extern_in_unsafe_runtime`.
- **F8** — step 16, built (`store.mlx` `classAt`: transferable); LANG
  3.2 follows the code; `thread_class_mixed_runtime` (step 16),
  `e6009_mixed_struct_in_each` (step 21's capture table).
- **F9** — step 16; `ir/lower.mlx` (a local `const` of a `@shared` type
  lives in the frame and is read by loads), spec `threads.xml`; LANG
  3.4 "a local `const` of a type that holds a `@shared` place is a
  place"; `e7007_const_shared_local_read`, `const_shared_local_runtime`.
- **G1** — step 17; `sema/borrows.mlx` (a `for` operand and a capturing
  subject declare a borrow binding for the body or branch that binds the
  captures, not an `else`; a pointer capture of a place that is no
  borrow is `&` of its element), spec "Lives" first rule; LANG 4.3 (b);
  `e6008_for_operand_changed` (with probe `124`),
  `statement_head_view_runtime` (with probe `125`).
- **G2** — step 17; `sema/borrows.mlx` (an operand whose value is a
  borrow of `o` against another operand of the same expression that
  contains a mutable use or a move of `o`; the operands of a call, a
  literal, an index or slice, an operator and an assignment), spec
  "Frozen" third rule; LANG 4.3 (d′); `e6008_index_mutable` (with probe
  `123`'s assignments), `index_view_const_runtime` (with probe `122`).
- **G3** — step 21; `sema/blocks.mlx` and `ir/lowering/blocks.mlx`
  (every by-value parameter of row 7 by copy, whatever its type; rows 2
  to 6 keep the others); LANG 5.5 "a by-value parameter that row 7
  takes ... is captured by copy, never by reference";
  `w7001_byvalue_tuple_param_copied`, `e6009_byvalue_owner_param_captured`,
  `param_alias_capture_runtime`.
- **G4** — before step 21: way (b) in `ir/lower.mlx` (the per-instance
  check, MLX-W6002 rule `generic`, on step 14's channel, for every
  function `isGeneric` names: a `comptime` type, a `comptime` value or
  an `anytype` parameter) and its error through step 21's regime gate
  in `ir/thread_check.mlx`; way (a), the lift, in `sema/functions.mlx`;
  LANG 4.2; `e6001_generic_double_move`,
  `generic_plain_instance_runtime`, and `today/generic_*` and
  `today/comptime_value_double_move` as the run-time witnesses.
- **G5** — step 17; `sema/borrows.mlx` (r2's "non-copyable": holds one
  by value), spec "Owner"; and step 21's capture table (row 6); LANG
  4.4; `e6008_owner_array_element_viewed`,
  `owner_array_moved_into_task_runtime`.
- **G6** — step 17; `sema/borrows.mlx` (derived borrows through union
  and error-union literals and coercions, and the parts taken from such
  a value: a field or element read by value, a payload, `.?`, `orelse`,
  `catch`, `try`), spec "Derived" first rule; LANG 4.3;
  `e6008_union_from_borrow` (with probe `128`),
  `union_from_borrow_scoped_runtime`.
- **G7** — step 21 (the T1 row's text in `sema/thread_table.mlx` and
  the spec) and step 32 (`std/src/task.mlx` `pipeline`); IF 4
  "`pipeline` calls `build` exactly once"; `e6009_stage_moves_owner`,
  `pipeline_build_moves_once_runtime`.

## The probes against the compiler of step 21

What the lines above ask of step 21 is built (2026-12-29), its fixtures
in `tests/run_tasks.sh` and `tests/threads/`. Where the plan's names were
given up:

| Finding | Fixtures as built |
|---|---|
| F2 | `e6008_capture_inner_block` (with probe `121`'s loop, and a `defer` of the scope), `capture_view_inner_block_runtime` |
| F5 | `w7002_reduce_combine` (with probe `126`'s shape; an E7008 from step 23), `reduce_combine_pure_runtime` |
| F6 | `e7006_map_nonplain`, `parallel_chunks_size_zero_trap`, `parallel_map_overlap_trap`; the edges are in `parallel_chunks_buffer_runtime` |
| F8 | `e6009_mixed_struct_in_each` |
| G3 | `e6009_byvalue_owner_param_captured`, `param_alias_capture_runtime` (a struct, a receiver, a tuple and an array; captured by reference, each run would read what another wrote, and the fixture ends with 1) |
| G5 | `owner_array_moved_into_task_runtime` |
| G7 | step 32's: neither the table nor the spec names `pipeline` before std has it |

All 128 probes were compiled against that compiler, and what compiled was
run. Each that speaks of what exists gets its verdict: the refusal with
its code, or a program that is right. Not to be asked yet: `82` and `88`
(step 25's E7016), `99` and `100` (`pipeline`), `32` and `120`
(`Scope.thread`). `37` and `38` reach their variable only when the
function is called, and the fixtures of W7002 do that. `43`, `44`, `71`,
`81`, `91`, `124` and `125` are written in a syntax Mlx does not have;
what they ask is asked by fixtures of steps 15, 17 and 21.

One is accepted where the plan would refuse: `112`, a scope that gives
back a view of an owner declared around it. A scope's body runs on the
caller's thread and its value stays there, so the rule for a result that
crosses (E7006) is not a scope's; that the view does not outlive its owner
is the borrow rules', and they follow it out of the scope.

**What the probes found in the step's own code**, and what was fixed:

- a function that was given a `*const Scope` and spawned on it was
  refused (E6007): a task's record keeps the scope's address, and nothing
  said that it is gone with the scope (`task_scope_helper_runtime`);
- a sealed owner as a task's result did not compile, for want of an
  `undefined` value, nor did one as a scope's
  (`task_result_owner_runtime`);
- a scope whose body is one spawn gave back a handle
  (`task_sugar_runtime`);
- what `join` gave counted as a borrow of the handle, so an `@immutable`
  address of a constant could not leave the scope
  (`task_plain_values_runtime`).

## The review of steps 20 and 21

An attack on the claim as built (2026-12-30): in a program whose task code
has no `unsafe`, no two tasks reach the same mutable memory, nothing
captured outlives its frame, every owner is dropped once, and a program
without tasks is what it was. All 128 probes again, each verdict above as
it stands; some 250 programs more, written against the capture table row by
row, at `-O0`, `-O2` and `-O3`; and those programs changed at random, some
thousands of times, looking for a compiler that ends or hangs and for a
program without `unsafe` that ends in a fault.

What fell, and what holds it now:

| What compiled, or did not | Now |
|---|---|
| A function given a `*const Scope` and, beside it, an `@shared` or `@immutable` address of something declared in the scope's body: it spawned a task on the one that kept the other, and the body ended first. The same through a block's parameter | E7006 and E6008 at the call: `e7006_view_with_scope`, `e6008_view_with_scope`; what is right still runs: `task_view_with_scope_runtime`. The rule is in threads.xml, Extents |
| `task.scope` in a method of a generic type: a generic function's signature was looked up in the caller's instance, so `Scope` was not found there (E4001 inside std), and `Options` was the caller's where it has one | `task_generic_runtime` |
| A handle joined already, after two million more tasks of its scope: the record's generations began again, and a second join gave the last task's result, of whatever type | the record stays aside until the scope ends: `task_joined_long_ago_trap` |
| `()` where an expression stands: the compiler never came back (as old as the tuples, found by the random changes) | `tests/support/literal_values_invalid/empty_tuple.mlx` |

What was attacked and held, with a fixture where none asked it before: a
`const` made from a parameter, a field, a pointee, an `if`, a block's
parameter or a loop's item is a value of its own when tasks write the
memory it came from (`capture_alias_values_runtime`); W7002 and the regime
gate find a function however it is come by, through a binding, a
constant's field, a captured struct, a call's result, `combine`, an
export, an instance (`e7008_reached_ways`, `e6002_regime_ways`); a task
spawned while the body unwinds is waited for and dropped once
(`task_spawn_in_defer_runtime`). A handle
or a scope does not get out of its scope by assignment, an out-parameter,
a block, a container or a result; a primitive's kind of block cannot be
taken by a function of the program's own, so no other scope can be given
to a scope's literal; owners are dropped once on every path of a scope's
body, early returns, errors, loops and owners taken by a task that never
ran included.

What is not this step's, and stands:

- a tuple, an error union or an optional of a struct has a wrong place for
  its parts in some shapes, with tasks and without (probe `102`; an error
  union of a struct captured by a task or given back by one): the
  lowering's memory layout, repaired on its own;
- a struct that holds a `@Vector(8, T)` lies at 8 bytes, as a local as
  well as in a task's context: nothing mlx4 makes needs more, an `@asm`
  that asks for 32 would;
- a module-level `const` whose initializer runs a function that cannot be
  worked out at compile time ends in E3004, "unresolved backend symbol",
  without a place;
- hole (b) of SMART-THREADS.md 2.5 is as wide as it says: some 60 public
  types of std keep an address in a `usize` (`displays.Screen`,
  `pixels.Target`, `webp.Animation`, ...), are plain to the classes, and
  two tasks may each have a copy.

## Step 28: a task reads its parent's owned data

The rule (SMART-THREADS.md 4.4 "28.", LANG's L12a): the capture table's
second row takes a LOCAL value when it is a `const` borrow of an owner.
Read as the plan writes it, "in the borrow walk's existing form", the rule
had ten holes. Each question below was asked before the row was built,
with a program for it in `tests/threads/view_probes.txt` (77 programs; the
suite `tests/run_borrows.sh` compiles and runs them at two levels), and the
longer ones in `task_reads_list_runtime`, `view_captures_runtime`,
`e6008_capture_view`, `e7006_capture_view` and `e7006_capture_given_view`.

### What the table's sentence left open (H1 to H10)

**H1. A binding may be a borrow and hold a plain slice as well.** `const v
= if c { list.items() } else { plain }` is a borrow of `list` to the walk,
which must be careful about the owner; for a capture it must be careful
about the other arm, which no owner keeps still. Every value the walk
follows now says besides whether it may lead anywhere that is no owner
(`borrows.Value.strays`), and a join of values joins that. Constant data
(a string) does not stray. Probes `view_or_plain`, `view_or_global`,
`view_or_text`, `view_in_an_aggregate`, `view_beside_a_plain_slice`.

**H2. A call's result is a borrow of its arguments because the compiler
assumes it.** For the owner's sake that is the safe side; for a capture it
is not: a function given a `*const List` may give back a slice of a
module's variable, of its own frame or of what a second argument leads to.
So each function whose result may hold a plain address says what it gives
back (`sema/views.mlx`), a generic one for each instance, and the captures
that came out of calls are judged when every body is read. A function whose
body is not read (a value of a function type, an `extern`) gives nothing a
task may have. Probes `view_from_a_global`, `view_from_a_frame`,
`view_from_a_context`, `view_from_a_function_value`,
`view_picked_by_a_call`, `view_through_calls`.

**H3. The holder's number was used again.** The walk held a captured
binding by its number until the scope's end; when the inner block it was
declared in ended, its number went to the next binding, and the hold with
it. A parent could so free a `Frozen` a task still read: a defect of step
21 for its own rows, not of step 28 alone. A held binding now stays in the
list when its block ends, without its name. Probe
`owner_grown_name_reused`; `e6008_capture_view` `frozen()`.

**H4. An address found in memory has no owner the walk knows.** `link.list`
with a plain structure `link` is a `*const List` whose list anybody may
change through another address, and two parameters `a: *Node` and `b:
*Node` may be one node. A view is a view into an owner only when its root
is a binding of the function or a parameter whose own type is the address
of an owner: only there does the caller's borrow, frozen for the call,
stand behind it. Probes `root_read_from_memory`,
`root_behind_two_plain_addresses`.

**H5. The root may end before the task does.** An owner or a guard declared
in the scope's body, or in a block of it, is dropped before the scope waits
for its tasks; a structure there is gone in the same way. The root must be
declared outside the literal the scope belongs to; with a scope around a
scope, outside the one that is spawned on. Probes
`root_declared_in_the_scope`, `root_is_a_guard`, `root_is_a_copy`,
`scope_around_the_owner`, `scope_around_the_change`.

**H6. The function does not know how long a scope it was given lives.**
A helper that takes `s: *const Scope` and an owner could spawn a reader
that outlives the owner; it is refused, as is a scope under another name.
Probes `scope_of_the_caller`, `scope_under_another_name`.

**H7. The type of what is seen may hold LOCAL addresses.** Through `*const
Grid` a task would reach `grid.name: []const u8`, which leads anywhere.
The rule takes a view only when what it leads to holds no LOCAL address;
an owner in it is no LOCAL address, and what the owner holds is read
through its own `const` methods. Probes `root_in_an_owner`,
`inside_handles`; `e7006_capture_view` `beside()` and `whole()`.

**H8. A `var` view may be given another address behind the capture**, and
a view of the block's own storage of a by-value parameter leads to what the
caller may write. A `const` binding only; a copyable parameter by value is
no owner. Probes `view_reassigned`, `root_is_a_parameter_by_value`.

**H9. `Scope` was no LOCAL type.** SMART-INTERFACE 5.1 gave it the class
shared, since its state is `@shared` places; nothing followed from it while
a plain `*const Scope` could not cross. With this step a task of an inner
scope could take the outer one and spawn on it or cancel it, and the outer
one's list of tasks is its own thread's (`std/src/task/pool.mlx`). `Scope`
is `@local` now, as `Handle` and the guards are. Probe
`scope_as_the_view`; `e7006_capture_view` `around()`.

**H10. A view has a place of its own.** `const text = frozen.get()` leads
into `frozen`, and what is made from `text` leads there too, so the walk
puts the owner in its place. Not so `&text`: that is the address of the
variable, and of one declared in the scope's body the slot is used again by
the next turn of a loop and gone when the body ends. Half of 64 tasks read
the next turn's text through it. The same holds for what is no plain view:
a `@shared` word whose value is a view, and an owner that was made from one
(`Meter.init(&total)`), whose methods show what lies in the owner itself.
So a value says of each binding it was made from whether it may lead into
that binding's own place (`borrows.Value.places`): `&text` and
`meter.place()` do, `text[1..]` and `meter.total` do not. Where it may, the
binding counts as a root beside the owner it leads to, for a task's
capture, for a thread's, and for what is given along with a scope. Probes
`root_is_the_view_itself`, `root_is_an_optional_view`,
`root_is_a_view_outside`, `root_is_a_word_*`,
`root_is_an_owner_that_holds_a_view`, `view_out_of_an_owner_that_holds_it`,
`view_beside_its_address`.

### The rest of the list

| Asked | Answer | Probes |
|---|---|---|
| the owner appended to, cleared, dropped, moved, written while a task reads, in the scope, behind the view's block, in the loop's next turn or its step, in a `defer` or `errdefer`, in a helper, in a sequential block, in an inner scope | E6008 (the walk's existing holds, with H3) | `owner_*` |
| the owner changed when the scope has ended | right | `owner_grown_after_the_scope`, `owner_grown_after_an_inner_scope` |
| changed after `join` of the only reader | E6008: the scope is the end the rule knows (conservative) | `owner_joined_and_grown` |
| the view kept: as a task's result, in a variable, by a callee, in the items of a loop | E7006, E6007 | `kept_*` |
| a view of a view, a view of an owner in an owner | right, and the outermost owner stands still | `view_through_calls`, `root_in_an_owner`, `root_in_an_owner_changed`, `root_in_a_box` |
| `@shared` words and handles seen through the view | the words by atomics only (E7007 else); a handle is cloned, whose count is atomic, and not moved out (E6002) | `inside_*` |
| the `parallel_*` bodies | the same row; the call is the scope. An owner whose items the loop hands out is not read beside it | `owner_items_written_by_the_loop`, `owner_field_written_by_the_loop` |
| a cancel, an error that leaves the scope | the scope waits for its tasks before the parent's owners are dropped (`std.task`) | `scope_left_by_an_error`, `scope_cancelled` |
| the arena's turn | a captured address counts as one that leads out: E7015 | `turn_in_the_scope` |
| Safe Threads | take no LOCAL address at all: nobody holds the parent's data still for them. Only a task's and a `parallel_*` body's capture is asked about | (step 22's fixtures) |

**What a `*const Self` method may write.** A task now calls an owner's
`const` methods while another does. That is right only when none of them
writes but by atomics or under a lock, and the compiler cannot see a write
a method makes in `unsafe`. The 104 `*const Self` methods of std's sealed
and non-copyable types were read for it: those that write are `Channel`
(under its lock), `Lazy` (by the one thread that makes the value, before
the word that says so), the atomics, the locks, the handles' counts, and
`Scope` (H9). None of the others writes plainly. The spec now asks it of every owner that may cross
(`spec/00-language/threads.xml`, TaskCaptures).

**Of the 128 older probes** two change their verdict: `80` is E6008, and
`117` compiles (it stops for want of a `main`): the view in it leads into
an owner behind a parameter.

**What the rule refuses and could allow**, each on purpose, since the copy
or the handle is at hand: what a guard gives (`g.read()` of a guard outside
the scope: a guard is `@local`, and so is what it gives); a view that a
function with a second, plain argument gave back, although it came from the
owner every time; an owner behind an address in a structure; a change after
the last reader is joined.
