# The fast back end (fx)

`compiler/selfhost/backend/fx` is a second way from the low-level IR
(`compiler/selfhost/ir/lir.mlx`) to machine code: an SSA IR with passes on
it, a machine IR, a register allocation over whole functions. mlx-cc and
mlx4 both lower to the LIR, so both can use it. It is switched off unless
`MLX_FX` says otherwise; with `MLX_FX=0` or without the variable every
object is what it was.

This page says what is built. The passes beyond the first three, the
selection for x86-64 and the register allocation are files with their
final signatures and no body yet; the list at the end says which.

## The way through

```
front end -> LIR -> import_lir -> Func -> passes (driver) -> export_lir -> LIR -> old back end
                                                          \-> x86/select -> ra -> x86/emit   (not built)
```

Today the only complete way is the first line: a function is imported,
the passes run, and what they made is written back as LIR, which the old
optimizer and code generator take as before. That is slower code than
the second line will give and it is there so that every pass can be
tested on whole programs from the first day.

- **mlx-cc** (`compiler/cc/fx.mlx`, called from `genFunction` in
  `compiler/cc/ir.mlx`, after the places are promoted and before
  `irgen.emitFunction`): a function the fast back end takes is replaced
  by its exported form; a function it refuses stays as it was.
- **mlx4** (`compiler/selfhost/backend/fx/count.mlx`, called from
  `compiler/selfhost/driver/pipeline.mlx` before `optimize.run`): every
  function goes through the importer and the passes and is counted;
  nothing is written back. The compiler's own code is the old back end's.

A function is refused, and counted by reason, when it holds what the
importer does not model: an asm block (but one instruction without
operands, `int3`, `pause`, a fence, is an opaque text, and
`__builtin_trap()` a trap), an instruction only mlx4 makes,
checked arithmetic, an allocation of an arena or region, a tuple that is
no struct result, parameters beyond the registers, a call that is not of
the C convention, or more nodes than `MLX_FX_MAX_NODES`.

## The IR

`ir.mlx` holds the data, `ops.mlx` the operations with their effects,
`cfg.mlx` the blocks' order, dominators and edge surgery, `uses.mlx` the
uses of a value.

- A `Func` is blocks of nodes. A node is an operation with up to three
  operands, a type (`i64`, `f32`, `f64`, `v128`, or a two-word tuple for
  a struct returned in registers) and a side record for memory accesses,
  calls, switches and opaque instructions.
- An edge is a block and the number of one of its successors, so two
  edges between the same two blocks stay two. A `brif` has successor 0
  when the condition holds and 1 otherwise; a switch has its default as
  successor 0 and the case value k as successor k + 1. A phi has one
  operand per incoming edge.
- An `Object` is a place in the frame (a local, a parameter passed in
  memory). `objlive` and `objdead` bound its life: they write the
  object's class, so no load or store of it crosses them. The inliner
  gives them to the objects of the bodies it takes, and `x86/frame.mlx`
  (`pack`) lets objects that never live together share their bytes; an
  object without an `objlive`, or read, written or passed on where it
  does not live, has its bytes alone. The LIR has no word for a place's
  life and its passes read a copy's source for the copy, so with
  `MLX_FX_BACKEND=lir` nothing is shared and the inliner takes bodies
  with at most 1024 bytes of places into one function.
- An instruction of the client's own (an LIR `external`) is `opaque`
  unless the client names what it does (`Client.external`): a clearing
  of N bytes becomes `memzero`, which the passes over objects take
  apart (`Client.memzeroWord` gives the word back for the export). As an
  opaque instruction it got the object's address and kept every copy of
  a struct in memory.
- Effects (`ops.mlx`): an operation reads memory, writes it, is ordered
  (may not be moved, joined or dropped) or may trap. `fence`, `barrier`,
  `keepalive`, `objlive`, `objdead`, calls, atomics and opaque
  instructions are ordered. A division carries `DIV_SAFE` when its
  divisor cannot be 0 or -1 anywhere and `DIV_SAFE_HERE` when only a
  branch above it says so; only the first makes it movable.
- Everything lives in the session's arena (`ir.Session`), released per
  function.

The text form (`dump.mlx` writes it, `parse.mlx` reads it) is its own
round trip:

```
func @count sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  store.8 v1 + 0, v0 !w
  br b1
b1:
  v2: i64 = phi [b0: v0] [b1: v3]
  ...
}
```

`verify.mlx` checks a function after a pass: the blocks' lists, the
edges and their mirror in the predecessors, one phi operand per edge,
operand types per operation, and that every value is defined where it is
read.

## The passes and the driver

`driver.mlx` is the only place a pass is called (`runPass`). Around
every pass it applies the switches: the pass mask, the budget of
rewrites, the verifier, the comparison by the interpreter against a
copy taken before the pass, the dump. A pass is
`pub fn run(f: *ir.Func) -> u32` and returns the rewrites it made.

Built:

- `passes/clean.mlx`: unreachable blocks, constant branches, blocks
  merged with their only predecessor, forwarded nodes resolved.
- `ssa.mlx` (mem2reg): a frame object all of whose uses are loads and
  stores of one width and class becomes values and phis. A load narrower
  than eight bytes always gets the extension its own width and sign ask
  for. An object whose address goes anywhere else, or that is read with
  another width than it is written with, stays in memory.
- `passes/dce.mlx`: nodes without effect that nobody reads, and objects
  nobody names.
- `passes/simplify.mlx`: constant folding and the identities of one
  node and its operands: chains with constants, shifts for
  multiplications and divisions by powers of two, masks as extensions,
  extensions that known bits make needless, compares of compares,
  branches on compares, constant displacements into loads and stores.
  It folds no division that traps and no shift by more than 63; a
  division by another constant that cannot trap gets `DIV_SAFE`.
- `passes/gvn.mlx`: one walk over the dominator tree with a scoped
  table. Pure nodes and divisions are found by their operands, loads by
  their address and the version of the memory they read (a version per
  alias class; a store that is surely apart is looked through; a loop
  that writes nothing of a class keeps the version). A store's value is
  forwarded to the load after it. A fence, a barrier and an atomic load
  with an order are writes. An addition the importer marked as an
  address keeps its base on the left.
- `passes/sccp.mlx`: constants and signed ranges over the edges that
  can be taken; then what a branch says in the blocks below it
  (compares, branches and selects decided; `DIV_SAFE` from a divisor's
  own range, `DIV_SAFE_HERE` from a branch, which may not move); then
  blocks of phis and a branch passed by on the edges that decide the
  branch (no loop header, nothing in an irreducible function).
- `passes/dse.mlx`: a store written again later in its block with no
  reader between, a store of the value just loaded from the same
  place, the stores into a local object nothing reads.
- `passes/ifconv.mlx`: a diamond or triangle whose arms hold at most
  four cheap integer nodes that cannot trap becomes selects (no load,
  no division, no float phi, not a branch with a cold way).
- `passes/copies.mlx`: a call of `memcpy` with a known size up to 64
  bytes, or of `memset` with zeros, becomes the operation, which the
  passes over objects take apart.
  A call of `fmin`, `fmax`, `fabs` or an `f` form of them is an
  operation too (`fmin.1`: of a number and a NaN the number; three
  instructions, `ucomiss b, b; jp; minss a, b`).
- `passes/narrow.mlx`: extensions and masks that change only bits no
  reader can tell (known bits first, then the mask of read bits of
  every value). No 32-bit forms yet: the interpreter and the exporter
  take none.

`pcopy.mlx` orders a set of moves that happen at once (phis at an edge,
arguments of a call) into moves one after another, with a scratch place
or by exchanges.

## The interpreter

`interp.mlx` runs a `Func` on given arguments: integer and float
arithmetic, memory as words, calls to unknown functions as a hash of
which function, its arguments and the memory it can reach. Two forms of
a function are *the same* on an input when they return the same value,
make the same calls in the same order with the same arguments and
reachable memory, and leave the same memory behind. Which objects a
callee can reach is found while running, from the values. A run that
meets what the interpreter does not model (32-bit value types, the
packed conversions, square roots and reciprocals, square root, rounding,
checked arithmetic, count of leading zeros, byte swap) or reaches its
step limit gives no verdict; that is counted, never taken for "the same".

## Switches

All are environment variables of mlx-cc; mlx4 reads `MLX_FX` and
`MLX_FX_STATS` only.

| Variable | Meaning |
|---|---|
| `MLX_FX=0\|1\|2` | off; on without the inliner and the loop passes; all passes |
| `MLX_FX_VERIFY=0\|1\|2` | the verifier: never; after a pass that changed something (default); after every pass, and memory given back to the arena is overwritten with 0xA5, so that a pass reading what it gave back fails at once |
| `MLX_FX_SELFCHECK=N` | after every pass, compare with the form before it on N inputs; with `MLX_FX_DUMP` a difference shows how both runs ended and both texts |
| `MLX_FX_PASSES=-gvn,+licm,none,all` | passes off and on by name |
| `MLX_FX_FUNCTION=TEXT` | only functions whose name holds TEXT |
| `MLX_FX_LIMIT=N` | only the first N functions |
| `MLX_FX_PASS_LIMIT=N` | at most N rewrites over all functions; a pass that does not count its rewrites one by one (the three built ones) counts as one (to bisect) |
| `MLX_FX_MAX_NODES=N` | larger functions stay with the old way (default 400000) |
| `MLX_FX_DUMP=TEXT[:PASS]` | the text form of the functions whose name holds TEXT (`all`), after PASS (`import`, a pass name, `end`, `all`) |
| `MLX_FX_STATS=1` | on stderr: functions and instructions seen, taken, refused by reason, rewrites per pass |
| `MLX_FX_BACKEND=x86` | the machine IR, its register allocation and its emitter instead of the way back to LIR |
| `MLX_FX_RA=simple` | the simple allocator instead of the linear scan |
| `MLX_FX_CHECK=1` | the checker of the register allocation after each function |
| `MLX_FX_INLINE_LIMIT=N` | at most N calls inlined (to find the one that breaks a program) |
| `MLX_FX_INLINE_BASE`, `_HOT`, `_DECLARED` | the inliner's sizes for a callee: anywhere, in a loop, declared inline |

With `MLX_FX=1` or `2` the switches are part of mlx-cc's codegen stamp
(`--codegen-epoch=FILE`), so objects built with them are not taken for
objects built without.

## The tool and the tests

`mlx-out/bin/mlx-fx` (`tools/fx/main.mlx`, `./mlx build mlx-fx`) works on
the text form:

```
mlx-fx verify FILE            mlx-fx dump FILE
mlx-fx pass NAMES FILE        the passes, each verified and compared by the interpreter
mlx-fx apply NAMES FILE       the same without the comparison
mlx-fx run FILE [ARG...]      mlx-fx compare A B
mlx-fx pcopy MOVES [SCRATCH]
mlx-fx random-mir SEED COUNT [SIZE] [show]    the register allocation on random machine functions
```

`tools/check_fx.sh` compiles every module with mlx4 and with mlx0,
reads and verifies `tests/fx/*.fx`, expects the verifier to refuse each
function of `tests/fx/verify` with the message beside it, runs the
interpreter against `tests/fx/ops.expected`, mem2reg against
`tests/fx/mem2reg.expected`, the parallel copies on 302 sets of moves,
the register allocation on 600 random machine functions (each
allocated, checked and simulated, 3600 wrong allocations for the
checker),
the scalar passes against `tests/fx/scalar` and on 2000 random
functions (`tools/check_fx_scalar.sh`), the vector passes against
`tests/fx/vector` and on 1000 random ones (`tools/check_fx_vector.sh`),
and builds and runs the C test programs of `compiler/cc/tests` (with
`--cpp` the C++ ones too) with `MLX_FX=1`, the verifier and the
comparison after every pass.

`tools/check_fx_random.sh [COUNT] [FIRST_SEED] [SIZE]` makes random C++
programs (`tools/fx/random_program.py SEED [SIZE]`: small structs by
value, bit-fields, floats, 128 bits, narrow types, volatile, atomics,
`setjmp`, irreducible loops, varargs) and compares what they print from
`MLX_FX=0`, 1 and 2, with every body inlined that can be, from a program
of which one half went each way, and from `g++ -O0` where one is
installed; `random_arith.py` (values at their edges) and
`random_memory.py` (accesses that meet) make as many C programs of small
functions, `random_vectors.py` as many C++ ones over values of 128 bits.
A test program that a fault of fx
came down to is `compiler/cc/tests/fx*.c`.

## The register allocation

`ra/scan.mlx` (`allocate`) gives every operand of a machine function a
register or a slot and puts in the moves between them; `ra/check.mlx`
proves the result. The parts, in the order they run:

- `resolve.legalize`: an operand that must be in the place of an input
  (`C_REUSE`) becomes a copy into the defined register before the
  instruction and the two-address form.
- `live.mlx`: every block's label and every instruction is a position
  pair (2k: what is read, early definitions, temporaries; 2k + 1: what
  is written). Live-in and live-out by the backward dataflow over the
  registers that live across a block's end; a function whose sets would
  be over 64 MiB is refused.
- `intervals.mlx`: per virtual register an interval of ranges (with
  holes) and its uses (must be a register, is a definition, is tied to
  its place through the instruction). A register with a fixed operand
  has that register for its whole life; these, the clobbers and the
  physical operands are the fixed ranges of the registers. A register
  whose one definition reads no register and writes no flag is made
  anew where it is needed instead of kept in a slot.
- `scan.mlx`: the intervals in the order of their starts. A register
  free for the whole interval (the wished one first: the place of a
  move's other side, the place before a split), else the one free
  longest with the rest split off, else the register whose holder is
  used last, the holder split and sent to its slot; when every holder
  is used sooner the interval itself waits in its slot up to its next
  use that needs a register. Round a call the registers the call
  destroys are fixed ranges, so a value that lives over it gets a
  register the callee keeps, or is split before the call and comes back
  at its next use. A value that waits in its slot and is next used in a
  loop comes back before the loop when a register is free from there to
  the use. Every definition of a register that has a slot is stored
  right behind it, so going to the slot costs nothing anywhere.
- `slots.mlx`: registers whose extents in slots do not meet share an
  eight-byte slot.
- `resolve.rewrite`: the operands' places, the moves where two pieces of
  one register meet in a block and on the edges (at the end of a block
  with one way out, before its branch, or at the start of a block with
  one way in), each group of moves as a parallel copy through a scratch
  slot (`pcopy.mlx`), the stores, and the instruction stream written
  anew. Moves are marked `MI_ALLOCATOR_MOVE`, a definition repeated
  `MI_REMAT`, a move of a register to itself `MI_DEAD`.

A function the scan cannot do (a fixed register asked for while it is
held, an edge with nowhere to put moves, its work limit) goes to
`ra/simple.mlx` whole, counted by reason in `MLX_FX_STATS`.

`ra/check.mlx` (`MLX_FX_CHECK=1`) does not look at how the allocation
was made: it follows, block by block to a fixpoint, which virtual
register every register and slot holds, and refuses a read whose place
does not hold its register, a constraint, class or reserved register
not kept, two memory operands, a callee-saved register not reported,
and an allocator move or repeated definition that is not one. A refused
allocation stops the compiler with the instruction and the operand.

`mlx-fx random-mir SEED COUNT [SIZE] [show]` makes random machine
functions (`ra/random.mlx`: loops, branches, calls with clobbers, fixed,
tied, early and temporary operands, both classes, reserved registers on
odd seeds), allocates and checks each, runs the function before and
after the allocation on random paths and compares every value read
(the simulation of both worlds), and then makes wrong allocations on
purpose: the checker must refuse every one the simulation finds wrong.

Save points (the prologue only on the paths that need it) are not
built: `ra/savepoints.mlx`, `Result.savePoint` is always none.

## Loops and control

Six passes (`passes/loops.mlx` holds rotate, licm and unroll;
`passes/switches.mlx`, `passes/ivopts.mlx`, `passes/addrfold.mlx`). None
runs on a function with an irreducible loop.

- rotate: a loop whose header ends in the test (up to 24 nodes without
  an ordered effect) gets the test copied in front as a guard, so the
  loop body ends in its own test and has a block in front that runs
  only when the loop does.
- licm: a node whose operands are made outside the loop moves in front
  of it. One that can trap or fault moves only from a block every turn
  runs through (it dominates every leaving block and every latch), or
  when its place is a constant place in a frame object or a constant
  global. A load moves only when no writer in the loop may write its
  place (`alias.apart` per writer) and, unless it cannot fault, the
  loop calls nothing. A division moves only out of a loop without
  effects.
- unroll: an innermost loop whose one latch is its only way out and
  whose header phis, run from their constants, leave after at most 8
  turns (turns x nodes at most 64) is laid out turn after turn. A loop
  over lanes (one block that calls nothing) may have 16 turns and 96
  nodes, 48 when it stores nothing, where the client takes vectors;
  there the counters and the arithmetic on them alone do not count, for
  they are constants in every copy.
- switches: a tree of `brif (icmp x, constant)` over one value is asked
  what it does by walking it for every constant it compares with, the
  neighbours of each and the ends of the number line. Dense (5 runs of
  values or more, span at most 8 times that and at most 256) it becomes
  one `switch` on x minus the lowest value, only for the back end that
  makes tables (`MLX_FX_BACKEND=x86`; the way back to the LIR would make
  a chain of compares of it). Values that all go to one place within 64
  become a range test and a bit test, one run a range test.
- ivopts: a counter `phi [constant] [sext32 (phi + 1)]` whose latch test
  `next < n` against a 32-bit n is the only way round drops the
  extension (the test itself shows the add stays in 32 bits; nothing
  else is taken as proof). `mul counter, c` with c from outside becomes
  a counter of its own stepped by addition, at most three per loop.
  Where the old counter then has no reader but its step and the test,
  and c is a positive constant below 2^31, the test goes to the new
  counter against n * c. No pointer counter and no end pointer is made:
  a scaled counter stays an integer offset beside its base, which the
  collector goes on seeing.
- addrfold: `add x, constant`, `add x, y` of the access's own block and
  `shl`/`mul` by 2, 4, 8 fold into an access's base + index * scale +
  displacement; atomic accesses take the displacement only.

`tools/check_fx_loops.sh` runs `tests/fx/loops/NAME.fx` through the
passes its first line names and compares with `NAME.expected`; each file
has functions where the pass must act and ones where it must not. With
`--programs` the C tests are built with `MLX_FX=2`, the verifier and the
comparison after every pass. `mlx-fx` acts as the table-making back end.

## 128-bit values

A `v128` lives in an xmm register from its load to its store, over
calls in a 16-byte slot. `vops.mlx` is the table of the operations: a
`vop`'s number is the encoding of its SSE or SSE2 instruction with its
immediate, so the selection writes it as it is and the interpreter's
meaning of it stands beside the name. `vsplat`, `vextract`, `vinsert`
and `vconst` move lanes; a `v128` load may read 4 or 8 bytes (zeros
above them), a store writes all sixteen. `fmin` and `fmax` are `a < b ? a
: b` and `a > b ? a : b`, the second operand for a NaN and for two
zeros, as minss and maxss have it (`fmin.1`, `fmax.1`: C's, the first
operand when the second is a NaN). Everything is plain x86-64.

- **The client's vectors.** mlx-cc writes its vector types and the SSE
  intrinsics as fixed instruction bytes over addresses. `vasm.mlx` reads
  those bytes back into `vop`s over loads and stores (`Client.external`
  answers `X_CODE`); a sequence it does not know stays opaque.
- **Whole copies.** With `MLX_FX` mlx-cc copies and assigns an object
  of a trivially copyable class by its bytes, constructors or not
  (`cpp.mlx`, `copiedWhole`: the members fill it, none is `const`,
  `volatile`, a reference or a bit-field), and a copy of bytes reads
  sixteen before it writes them (`ir.mlx`, `copyBytes`): field by field
  the source might overlap the target for all anybody after the front
  end knows, and no row could be made of the copy.
- `passes/floats.mlx`: a choice between two floats by their own compare
  (a phi, a select of the bits, `(a & m) | (b & ~m)`, a load through the
  address `std::min` chose) becomes `fmin` or `fmax`. `<=` and `>=` stay
  a branch: they choose the other zero. A float that went through
  integer registers only to come back is itself. Arithmetic and
  conversions of constants are done here, except a division by zero and
  whatever is no normal number or zero before or after: those stay for
  the program to run into. A division by a power of two becomes the
  product with its reciprocal, where both are normal numbers. `x - 0`,
  `x + -0`, `x * 1` and `x / 1` are `x`, here and for whole vectors
  (`x + 0` and `x - -0` are not: they make `+0` of `-0`).
- **Constants from memory.** A float or vector constant is a node of
  its own type (`const` of `f32`, `f64`; `vconst`). The selection writes
  zero as `pxor`, a float that is only stored as an integer immediate,
  and the rest as reads of the client's pool (`Client.resolve` with
  `G_CONSTANT`: 4, 8 or 16 bytes, each value once in the program): as
  the memory operand of the packed operation that alone reads it, else
  as one load the allocator may repeat instead of a spill. The load
  stands with the reader unless the reader is in a deeper loop. With
  more than eight vector constants (`manyConstants`) none is taken out of
  a loop: each is read where it is used, as the operand of the operation
  where that can be, and the registers hold the values.
- **Signs.** A float whose sign bit is turned, cleared or set through
  its bits (`-x`, `fabs`, `copysign` of a constant) is one `xorps`,
  `andps` or `orps` with a constant, and a row of such floats is put
  together from floats, not from words through the integer registers.
- `passes/vector.mlx` holds three passes. `vector` puts a row of
  sixteen bytes that was taken apart lane by lane together again and
  drops moves of lanes that change nothing; it runs in the summaries too,
  so that an inlined body brings its rows whole. `slp` takes stores that
  fill sixteen neighbouring bytes of one block, asks of each lane where
  its bits come from (through shifts, masks, extensions, interleavings),
  and builds the row from the leaves up: a load of 16, 8 or 4 bytes, a
  splat, a constant, one operation on two rows, a widening or narrowing
  of bytes, a shuffle. `pack` is `slp` in a body callers may take
  (`early`): it only makes rows that are whole operations, since a caller
  may yet see through the scalars.
- **Halves.** What does not fill sixteen bytes is tried with eight,
  four and two: two floats, two 32-bit integers or their conversions are
  one operation on the low half of a register, and stores of constants,
  of one value's bytes in their order or of neighbouring bytes of memory
  become one store of a word. A struct of two floats or integers comes
  and goes in one register: its `f64` or `i64` is taken as a row
  where both halves are used alike, and a word put together from two
  equal operations is the low half of one (`pair`). Division and square
  root only fill rows whose every lane is asked for. The selection asks
  which values have a reader of their upper eight bytes (`upperHalves`);
  the others are not cleared there, as an operation on packed floats does
  not care what the unread lanes hold (it may set the exception flags for
  them, as clang's and g++'s code does).
- **Rows over a join.** Four stores whose values are phis of the stores'
  own block (a struct filled in one of two arms), read by nobody else,
  become one phi of 128 bits (`joined`): each of up to four arms makes
  its row at its end, by the same rules or from its scalars side by
  side, when that costs no more than the stores and moves that go. An
  arm that may go elsewhere too, and a phi that is its own operand, keep
  the scalars.
- **The bytes somebody reads.** Before its other rules `vector` asks
  which bytes of every value of 128 bits have a reader (`unread`: from
  the readers back to the values, over phis, until nothing changes). An
  operand none of whose bytes is read becomes zeros, a lane put in that
  nobody takes out is not put in. A vector filled lane by lane in a loop
  is thus no longer carried around from turn to turn, and the operation
  that starts from it waits for nothing. An integer lane that is known
  not to be negative (a masked or shifted vector) is converted to a float
  as a row like a signed one. A vector taken apart into its two words and
  put together again is that vector.
- **Who reads a value** is kept up to date from row to row (`settle`:
  what was made, what went, what was forwarded), not counted anew: a
  function of a hundred thousand nodes has hundreds of rows. With
  `MLX_FX_VERIFY=2` the kept counts are compared with a count anew.
- **Neighbours of an address with several varying parts**
  (`pixels + dy * stride + dx`): two accesses whose addresses go through
  the same add node, by the same index, differ by their constants alone
  (`alias.oneBase`). They are apart, or neighbours of a row, like two
  fields of one object.
- **Small places side by side.** The front end says at least eight
  bytes for every place of the frame, so a float and the vector it is put
  into every lane of overlap by what is said. The import takes, for a
  place of up to eight bytes of which only loads and stores are made,
  what these reach (`import_lir.mlx`, `extents`); only what overlaps then
  is pinned to memory.
- A row is made when what it costs is less than the scalars that die
  with it; a scalar somebody else still reads is not counted as saved. The
  seeds may move together only when nothing between them may read or
  write their bytes (`alias.mlx`). A wide load is not made over bytes that
  narrower stores in reach wrote just before: the processor would wait
  for them.

`tools/check_fx_vector.sh` runs `tests/fx/vector` and random rows of
lanes and random operations on 128-bit values through the passes;
`compiler/cc/tests/vectorrows.c` is the C program for wide values over
calls, in loops, beyond sixteen at a time, and for the rows that must
stay as they are written, `pairs.c` the one for structs of two and four
fields and merged stores, `vectorlanes.c` for vectors read and written
lane by lane, `flippedfloats.c` for signs, `smallplaces.c` for the
places of the frame that lie side by side.

Not built: reductions (a row added up), four scalars carried around a
loop as one row, anything beyond SSE2.

## Not built yet

`x86/peephole.mlx`, `x86/layout.mlx` (blocks stay in the order of the
SSA form) and `ra/savepoints.mlx` have their signatures and no body.
