# The fast back end (fx)

`compiler/selfhost/backend/fx` is a second way from the low-level IR
(`compiler/selfhost/ir/lir.mlx`) to machine code: an SSA IR with passes on
it, a machine IR, a register allocation over whole functions. mlx-cc and
mlx4 both lower to the LIR, so both can use it. It is what runs: with
all its passes (`MLX_FX=2`) where nothing is said. `MLX_FX=0` is the way
from the LIR to machine code that was there before it.

This page says what is built.

## The way through

```
front end -> LIR -> import_lir -> Func -> passes (driver) -> x86/select -> ra -> x86/emit
                                                          \-> export_lir -> LIR -> old back end
```

The first line is what runs where nothing is said: the
machine code is the fast back end's own ("The machine code" below). The
second line (`MLX_FX_BACKEND=lir`, mlx-cc only) is there so that a pass
can be tested on whole C programs apart from the code generation: what
the passes made is written back as LIR, which the old optimizer and code
generator take as before.

- **mlx-cc** (`compiler/cc/fx.mlx`, called from `genFunction` in
  `compiler/cc/ir.mlx`, after the places are promoted and before
  `irgen.emitFunction`): a function the fast back end takes is replaced
  by its exported form; a function it refuses stays as it was.
  With `MLX_FX=2 MLX_FX_BACKEND=x86` (`fx.whole`) mlx-cc's own inliner
  stands aside and every function is lowered once, its calls as calls
  (see "The inliner"); only a function the importer refuses is lowered
  again, with the old inliner, for the old back end.
- **mlx4** (`compiler/selfhost/backend/fx/seam.mlx`, called from the code
  generator, `backend/x86_64/codegen/emitter.mlx`): every function of the
  optimized program is offered where its label stands; `take` writes its
  code into the program's encoder, or the old back end makes the
  function whole. See "Mlx's functions" below.

A function is refused, and counted by reason, when it holds what the
importer does not model: an asm block (but one instruction without
operands, `int3`, `pause`, a fence, is an opaque text, and
`__builtin_trap()` a trap), an allocation of an arena or region
(mlx-cc), a tuple that is no struct result, parameters beyond the
registers, a call that is not of the C convention (mlx-cc), or more
nodes than `MLX_FX_MAX_NODES`.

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
  merged with their only predecessor, forwarded nodes resolved; blocks
  that only jump on are passed by, and returns are one return where that
  costs no moves (`returnsApart` puts them apart again at the very end,
  a `ret` for a jump to it).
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
  Two parts of one value put together are one part; an atomic
  difference with a constant is an atomic sum.
  It folds no division that traps and no shift by more than 63; a
  division by another constant that cannot trap gets `DIV_SAFE`.
- `passes/gvn.mlx`: one walk over the dominator tree with a scoped
  table. Pure nodes and divisions are found by their operands, loads by
  their address and the version of the memory they read (a version per
  alias class; a store that is surely apart is looked through; a loop
  that writes nothing of a class keeps the version). A store's value is
  forwarded to the load after it. A fence, a barrier and an atomic load
  with an order are writes. An addition the importer marked as an
  address keeps its base on the left. A load through a chosen address
  (`select c, p, q`) is the choice of the two values where both are
  known or lie in the frame; the same bytes read once signed and once
  unsigned are one load and an extension; two phis of one block that
  always bring the same are one; the same work at the start of both
  ways of a branch is done before it.
- `passes/sccp.mlx`: constants and signed ranges over the edges that
  can be taken; then what a branch says in the blocks below it
  (compares, branches and selects decided; `DIV_SAFE` from a divisor's
  own range, `DIV_SAFE_HERE` from a branch, which may not move); then
  blocks of phis and a branch passed by on the edges that decide the
  branch (no loop header, nothing in an irreducible function). A
  division both of whose operands fit in 32 bits becomes one of 32 bits,
  a signed one of two numbers that are not negative an unsigned one.
- `passes/thread.mlx`: a branch whose answer is known on a way into its
  block (from the phis there, from what branches above said, from the
  bits of a word known on that way) is passed by on that way; the
  block's few nodes are copied. A way that brings the compare itself asks
  it there. `loops.Repair` gives the readers of a value with two
  definitions the one that reaches them, or a phi.
- `passes/libcalls.mlx`: memcpy, memmove, memset, memcmp, bcmp and strlen
  of a known size or of a literal in place of their call; calls that only
  read keep what is known of the memory; what follows a call that does
  not return is cut off. The client names the functions (`Client.callee`,
  asked with `Config.knowsCallees`: on at level 2, never for Mlx, whose
  programs may name a function `memcpy` and mean their own).
- `passes/loads.mlx`: a load whose bytes are known on every way to it is
  the choice of them, also round a loop; with one way where they are not,
  the load moves to the end of that way.
- `passes/divide.mlx`: a division or a remainder by a constant is a
  multiplication and a shift (random_divisions.py asks 1000 divisors at
  the edges).
- `passes/tails.mlx`: equal ends of blocks that go on in one block, or
  end in the same trap, are one end.
- `passes/stores.mlx`: two stores of constants, or of two loads side by
  side, into neighbouring places are one store. (The loads must be as
  wide as the stores: of a wider one only a part is stored.)
- `passes/dse.mlx`: a store written again later in its block with no
  reader between, a store of the value just loaded from the same
  place, the stores into a local object nothing reads.
- `passes/ifconv.mlx`: a diamond or triangle whose arms hold at most
  four cheap integer nodes that cannot trap becomes selects (no load,
  no division, not a branch with a cold way; a float phi only where
  `Config.floatChoice` says the back end has minss and maxss and the
  choice is one).
- `passes/limits.mlx`, at the very end: of the selects those that hold
  a 64-bit sum at an end of the 32-bit numbers (`x > INT_MAX ? INT_MAX
  : ...`, a layout unit's saturation) are branches again, hinted: a
  value beyond the ends is the exception, and a select makes the next
  sum of a chain wait for two compares. Any other clamp stays a choice.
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

- `passes/halves.mlx`: a word that is two halves put together (a small
  structure passed or returned by value) and only taken apart again
  (loads first, then stores, then phis, the readers counted anew between
  them):
  a load of eight bytes read by halves is two loads of four, a store of
  two halves is two stores, a phi of such words is two phis (of floats
  where both ends are floats). A word something reads whole stays.
- `passes/ends.mlx`: what several blocks do last, alike, is done once:
  the destructors every early return runs, the report every failed check
  makes. Blocks that end the same way (a return, a trap, a jump to the
  same place) are compared from their ends upwards, calls and memory
  accesses in their order; an operand that differs becomes a phi, but
  never one of two addresses of the function's own objects (they would
  escape). In a loop the gain has to be larger, a loop's edge back stays.
  A block that goes along as a whole and brings no value of its own (a
  check's lone call and trap) is worth its bytes alone. It runs behind
  `tails`, which only takes ends that are the same to the last operand
  but knows more of them. Of checks whose reports became one, a crash
  report of a C++ program names the line of one of them; in Mlx's
  functions both passes join only what traps on one line of the source.
- `sroa.mlx`: a local object used by its parts only comes apart into
  them. Before that `constants`: an object that is made once, as a whole
  copy of constant data (in one piece or word by word), and only read
  after is read where that data lies (a `constexpr` local, a table of
  names or weights), at any index;
  one written besides, copied in part, or whose address goes anywhere
  stays an object.
- `passes/borrow.mlx`: an object whose address only goes to calls that
  give it back lives in registers between them: a vector on the stack
  that a cold call makes larger. The callee's summary says that nothing
  keeps the address (`P_LENT`: it is read and written through, compared
  or lent on likewise; `P_BACK`: it may be the result, which nobody may
  read then). The function's own accesses go to a second object, which
  sroa divides, copied into the first before such a call and read back
  behind it. Only where the accesses run more than twice as often as
  the words that are copied; one that does not come apart is put back.
  A `noinline` callee is read for this too; one another file's
  definition may stand for (`weak`) says nothing.
- `passes/inline.mlx`: see "The inliner".

Which passes run where, and again when an earlier one acted, is
`driver.early` (before and after the inliner) and `driver.late`; the
small groups `threaded`, `apart` and `joined` run what their first pass
opens only when it did something. ifconv and gvn take turns, at most
twice. A place stays in the order because it brings something: each was
switched off alone over the kernels and three WebKit units, and what
changed nothing went.

`alias.mlx` says which memory an access touches: a place (a frame
object, a global, or a value, with an offset and an index) and a class
(an object whose address goes nowhere has its own). `alias.refresh`
finds the objects whose addresses go out; a pass that asks for classes
calls it first, as another pass may have put an address into a phi.
Memory reached through a parameter is none of an object of this frame,
whether that object's address goes out or not. Constant data is what the
client says it is (`Client.constantBytes`, asked for 0 bytes: whether it
is constant at all).

`pcopy.mlx` orders a set of moves that happen at once (phis at an edge,
arguments of a call) into moves one after another, with a scratch place
or by exchanges.

## The inliner

`MLX_FX=2`. A callee is prepared when the first caller that names it is
made: lowered, taken through the early passes (its own calls inlined
first, so bodies come bottom up), and kept as one compact piece
(`summary.mlx`; dead objects and the blocks' order are left out) with a
description: its size, whether it is a leaf, how it uses each
parameter. A syntax tree beyond a bound of nodes is not prepared at
all. With `fx.whole` the kept body is also what the function's own code
is made from (`driver.compileKept`), so no function is lowered or taken
through the early passes twice; a body no caller can take any more is
given back.

`passes/inline.mlx` visits the calls in the order of the blocks and
puts the body in place of the call when its size (operations by
weight; a call counts two and its arguments) is within the site's limit:

- a site on a way that ends in a trap or behind an unlikely branch is
  cold: only a body no larger than the call itself is taken;
- an `always_inline` function (also when only the member's or the
  template's declaration says so, or a lambda says it behind its
  parameters, generic ones too) is taken up to a very large size and is
  not counted as the caller's growth; it
  carries only the smallest bodies with it (five operations, or no
  larger than the call): what else it calls is decided where it goes,
  by how often that place runs;
- a function the unit names once, a static one, a member of an unnamed
  namespace or a lambda's body, is taken nearly always: the call is all
  there is of it;
- a function with parameters on the stack that asks for its frame's
  address (`@frameAddress()`) stays a call: it can read them there, and
  above the frame of a caller stand the caller's;
- otherwise a base, more for a function declared inline (the text says
  `inline` or `constexpr`, or it is defined in its class; a template's
  instance alone is not), and on top a bonus for each argument that is a
  constant or the address of a local the body branches on or reads
  through, for the words passed on the stack, and for a leaf. A site in a
  loop that is run has more than twice of it (for a body that calls
  itself, of which only the first round would come, only where the loop
  is in another); one that not one run of the
  function in four comes to half; one whose callee has calls of its own
  and is in the function already somewhat more than half.

A body too large as it stands is looked at once more when an argument
is a constant (or the address of an object) and the body branches on
that parameter: `passes/estimate.mlx` walks it with the site's arguments
and counts what is left, so that `emit(size, kind)` with both known is
as large as its one case. The walk changes nothing; a loop's way back
counts as unknown. What is left has to be within half of the site's
limit: the bonus for the constant is for the same operations it folds
(taken with the whole limit, JavaScriptCore was 2 % larger and none
of the measured loops faster).

The caller grows to a bound, whatever its sites say. Arguments and
results of any class are matched: narrow integers get the extension the
callee expects, structs in registers their words, structs in memory an
object of the caller, a result nothing reads is dropped. A call through
an address that is a function's (a comparator handed down, a struct of
functions) becomes a call of the function; when the passes behind the
inliner find such an address, the inliner comes again for those calls
alone, three times at most.
A callee whose body has no way to a return (a check's report, a function
that throws) ends its caller's block: what is behind the call goes, and
its values live across no call. The front end says the same of a callee
declared so, wherever the word stands (`noreturn` in a class, as
`[[noreturn]]`, behind the declarator; the old way hears it in front of a
function only).

`MLX_FX_DUMP=TEXT:sites` lists every site with the callee, its size, the
limit and what was decided.

What the front end does only where this inliner does all of it
(`fx.whole()`), because the bodies would be many otherwise:

- the returns of a function share the ends of its objects
  (`cpp.finishEnds`): the destructors of what is in scope are not written
  out at every `return` but once per object, each end going on to the one
  around it, the value kept in one local on the way; C's
  `__attribute__((cleanup(f)))` too;
- a `constexpr` local of a class is its constant data (16 bytes and
  more, aligned to 16), not code that makes it (`decl.localImages`);
- `__PRETTY_FUNCTION__` in an instance of a constexpr function template
  without parameters is GCC's text (`template.fullName`), so that the
  enumerators' names a program cuts out of it (WTF's `enumName`) are
  right and are data. Elsewhere, and everywhere without the fast back
  end, it is still the function's bare name.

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
conversions with unsigned integers, count of leading zeros, byte swap)
or reaches its step limit gives no verdict; that is counted, never taken for "the same".
A load from constant data whose bytes the client cannot say (a
relocation) gives one fixed number per place. Checked arithmetic traps
as the machine does, and a call of the C library's functions of memory
is run where the client names it.

## Switches

All are environment variables of mlx-cc; mlx4 reads `MLX_FX`,
`MLX_FX_VERIFY`, `MLX_FX_SELFCHECK`, `MLX_FX_PASSES`, `MLX_FX_FUNCTION`,
`MLX_FX_LIMIT`, `MLX_FX_PASS_LIMIT`, `MLX_FX_DUMP`, `MLX_FX_STATS`,
`MLX_FX_RA` and `MLX_FX_CHECK`.

| Variable | Meaning |
|---|---|
| `MLX_FX=0\|1\|2` | off; on without the inliner and the loop passes; all passes (the default) |
| `MLX_FX_VERIFY=0\|1\|2` | the verifier: never; after a pass that changed something (default); after every pass, and memory given back to the arena is overwritten with 0xA5, so that a pass reading what it gave back fails at once |
| `MLX_FX_SELFCHECK=N` | after every pass, compare with the form before it on N inputs; with `MLX_FX_DUMP` a difference shows how both runs ended and both texts |
| `MLX_FX_PASSES=-gvn,+licm,none,all` | passes off and on by name |
| `MLX_FX_FUNCTION=TEXT` | only functions whose name holds TEXT |
| `MLX_FX_LIMIT=N` | only the first N functions |
| `MLX_FX_PASS_LIMIT=N` | at most N rewrites over all functions; a pass that does not count its rewrites one by one counts as one (to bisect) |
| `MLX_FX_MAX_NODES=N` | larger functions stay with the old way (default 400000) |
| `MLX_FX_DUMP=TEXT[:PASS]` | the text form of the functions whose name holds TEXT (`all`), after PASS (`import`, a pass name, `end`, `all`) |
| `MLX_FX_STATS=1` | on stderr: functions and instructions seen, taken, refused by reason, rewrites per pass |
| `MLX_FX_BACKEND=x86\|lir` | the machine IR, its register allocation and its emitter (the default); mlx-cc only: the way back to the LIR and the old back end's machine code |
| `MLX_FX_RA=simple` | the simple allocator instead of the linear scan |
| `MLX_FX_CHECK=1` | the checker of the register allocation after each function |
| `MLX_FX_PLAIN=N` | steps of the machine code left out, the sum of: 1 loads read in place, 2 registers joined, 4 peepholes, 8 the order of the blocks, 16 save points, 32 functions without a frame, 64 the order in which the allocator sees the blocks, 128 a callee-saved register taken from a value that loses less, 256 values that come back where the ways are seldom taken, 512 what is guessed of a branch's ways, 1024 values stored round calls on ways seldom taken instead of a callee-saved register more |
| `MLX_FX_INLINE_LIMIT=N` | at most N calls inlined (to find the one that breaks a program) |
| `MLX_FX_INLINE_BASE`, `_HOT`, `_DECLARED` | the inliner's sizes for a callee: on a cold way, on any other, declared inline |
| `MLX_FX_INLINE_LOOP`, `_RARE`, `_AGAIN`, `_GROWTH` | in percent: how much of the limit a site has in a loop, one seldom come to, one whose callee is in the function already; how much a function may grow by |
| `MLX_FX_INLINE_CARRIED=N` | the largest body taken into an `always_inline` function (which carries it everywhere; default 5) |
| `MLX_FX_INLINE_COPIES=N` | from N bodies of the same callee in a function on, only one no larger than its call (off by default) |
| `MLX_FX_INLINE_FOLDED=N` | the largest body whose size with the site's constant arguments is estimated (default 600, 0: none) |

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
allocated, checked and simulated, some 3500 wrong allocations for the
checker) and on 8000 small ones, sroa, forward, alias, the inliner,
halves, ends and borrow against their `.expected` files, the scalar
passes against `tests/fx/scalar` and on 2000 random
functions (`tools/check_fx_scalar.sh`), the vector passes against
`tests/fx/vector` and on 1000 random ones (`tools/check_fx_vector.sh`),
and builds and runs the C test programs of `compiler/cc/tests` (with
`--cpp` the C++ ones too) four times, the verifier and the comparison
after every pass: with `MLX_FX=1`; with `MLX_FX=2` beside mlx-cc's own
inliner and without it; and with the fast back end's own machine code.
Then it reads what must be so in the finished code of a few programs:
the inliner's decisions, constant data, shared ends, lent objects.

`tools/check_fx_random.sh [COUNT] [FIRST_SEED] [SIZE]` makes random C++
programs (`tools/fx/random_program.py SEED [SIZE]`: small structs by
value, bit-fields, floats, 128 bits, narrow types, volatile, atomics,
`setjmp`, irreducible loops, varargs) and compares what they print from
`MLX_FX=0`, 1 and 2, with every body inlined that can be, from a program
of which one half went each way, and from `g++ -O0` where one is
installed; `random_arith.py` (values at their edges), `random_memory.py`
(accesses that meet), `random_forms.py` (values and addresses with
several readers of different widths), `random_widths.py` (places read and
changed where they lie, as wider, narrower and otherwise signed than they
are) and `random_lent.py` (objects lent to calls that give them back or
keep them) make as many C programs of small functions, `random_vectors.py`
as many C++ ones over values of 128 bits. Each is also built without any
pass (`MLX_FX_PASSES=none`): what the selection does to the front end's own
forms is otherwise hidden by what the passes make of them.
A test program that a fault of fx came down to is `compiler/cc/tests/fx*.c`.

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
- `order.mlx`: the order in which the scan sees the blocks: a loop's
  blocks one after the other, what never runs last. (The text's order is
  `x86/layout.mlx`'s.)
- `scan.mlx`: the intervals in the order of their starts. A register
  free for the whole interval (the wished one first: the place of a
  move's other side, the place before a split), else the one free
  longest with the rest split off, else the register whose holder costs
  least to send away, over the places the register is free for then. The
  cost is a load (2; 1 for a constant made again) times how often the
  block runs in which it happens, and the store when there is none yet.
  When the interval itself costs less than every holder it waits in its
  slot up to its next use that needs a register.
- Round a call the registers the call destroys are fixed ranges, so a
  value that lives over it needs a register the callee keeps, or is split
  before the call. When no such register is free, the value takes it from
  one that loses less by going: what each would pay for all its uses
  behind calls is added up (`loss`).
- A callee-saved register nobody has yet costs a push and a pop on every
  way through the frame (`savedFor`: how often). A value that lives over
  calls only where the function seldom comes is stored and loaded round
  them when that is less (`spares`): it stays in a register the calls
  destroy on the usual way.
- A value in its slot comes back at its next use, or at the start of a
  block before it, where the ways out of the blocks it waits in are taken
  less often (`comeBack`: the sum over these ways, and over the ways in
  for the stores): in front of a loop, or behind a call on a way seldom
  taken, so that the loop's own way keeps it in its register. That holds
  when a register is free from there to the use. No piece may begin
  before the place the scan has reached (`Scan.now`): what is there has
  been given away.
- A piece that came into a register and was not named since it did goes
  back to its slot whole: it need not have come.
- A register that has a slot is stored either right behind each of its
  definitions or where it goes into the slot, whatever is done less
  often.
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

## Loops and control

Seven passes (`passes/loops.mlx` holds rotate, licm and unroll;
`passes/switches.mlx`, `passes/ivopts.mlx`, `passes/addrfold.mlx`,
`passes/returns.mlx`). None but the last runs on a function with an
irreducible loop. licm and ivopts begin with `gather`: a loop entered
over several edges gets one block in front, and a phi of its header that
chose between what came in and itself is what came in.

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
  turns (turns x nodes at most 64) is laid out turn after turn. One over
  an object of the frame may have 16 turns (96): its indexes are constants
  then, and sroa takes the object apart.
  A loop without effects whose values all come from constants and
  constant data (the length of a literal counted by a loop, a hash of a
  name) is run by the compiler, up to 1024 turns: its last turn stays,
  entered with the values it has then, and folds away. A loop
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
  become a range test and a bit test, one run a range test. Values that
  only bring one block's phis other constants are looked up: a line
  (a * x + b), a constant table (`Client.table`, with
  `Config.makesTables`) or a shift of one word. It runs before ifconv.
- ivopts: a counter `phi [constant] [sext32 (phi + 1)]` whose latch test
  `next < n` against a 32-bit n is the only way round drops the
  extension (the test itself shows the add stays in 32 bits; nothing
  else is taken as proof). `mul counter, c` with c from outside, and a
  shift by 4 or more, becomes a counter of its own stepped by addition, at most three per loop.
  Where the old counter then has no reader but its step and the test,
  and c is a positive constant below 2^31, the test goes to the new
  counter against n * c. No pointer counter and no end pointer is made:
  a scaled counter stays an integer offset beside its base, which the
  collector goes on seeing.
- addrfold: `add x, constant`, `add x, y` of the access's own block and
  `shl`/`mul` by 2, 4, 8 fold into an access's base + index * scale +
  displacement; atomic accesses take the displacement only. An access
  through a loop's counter whose next value (counter + constant) is there
  already goes through that one with a smaller displacement, so that the
  two need not both be kept; not a store that changes in place what a
  load through the counter gave.
- returns: a small block that returns (at most four nodes in front of
  the `ret`, no access to memory) and is reached both by ways on which
  the function called somebody and by ways on which it did not: the ways
  without a call share a copy of it. The save points can then leave them
  without a frame. It comes last, after the last `clean`.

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

## Mlx's functions

With `MLX_FX=1` or `2` mlx4 makes the x86-64 code of a program with the
fast back end, function by function; aarch64 stays with the old one. A
function of either kind calls one of the other: the convention is the
same (the arguments in the C convention's registers, the callee keeps
rbx, rbp, r12 and r13). What Mlx's code has that C's has not:

- **Checked arithmetic**: `addt`, `subt`, `mult` give a value or trap.
  They are 64-bit operations whatever bits their readers look at: the
  overflow asked about is that of 64 bits.
  They are numbered like pure nodes, but they stay where they are, and
  stay when nobody reads them. `sccp` makes a plain operation of one
  whose operands' ranges, or a branch above it (`i + 1` below `i < n`),
  keep it from overflowing; that one may move. The trap is the old way's
  (`ud2`, or with `--wide-overflow=report` the report's call), at the
  function's end, and the line table names the operation's line.
- **Results of more than one register**: `retword K` is register K of
  what the call before it returned (the length of a slice, an error
  union's tag, a word of a struct).
- **The value arena**: r14 and r15 are its cursor and its end in every
  function; the allocator gives them to nobody. `aalloc`, the mark and
  the release write memory for the passes, so no load of what is
  allocated goes over them.
- **A kernel** (`Config.strictMemory`): every load and store of the
  world stays where and as often as it is written (they are imported as
  relaxed atomic accesses). There is no red zone, and vector registers
  are used only where the old back end uses them.
- **Not offered**: the entry points of a plugin or a program with its own
  arena table (they set r14 and r15 up), exports that may be a signal's
  handler, functions with `@asm`, the routines the back end writes itself.
- **Refused**: a function that names an `export var` of a shared object
  (the dynamic linker says where it is; the old way reads its GOT slot).

`waits` (`passes/waits.mlx`) runs first. A plain load in a loop that
decides whether the loop goes on, and that no part of the loop's own
counting goes into, reads what another thread or a device writes; it
becomes an acquiring load, which every pass leaves. `while i <
list.length` counts: its bound is read once. A look at the processor's
counter (`mread`) is a point no value of memory is carried over.

**The inliner's bodies.** The program's functions are prepared callees
first (`seam.prepare`): imported, the early passes, a summary
(`summary.mlx`) with the body, what it reads and writes and whether its
result is a value it was given. A function whose every call was copied and
whose address nobody asks for is put off and gets no code. A function
marked `noinline` or `blocking(K)` stays a call. `S_READS`: the function only
reads, so a load over its call stays known; the call itself is never
moved, joined or dropped, since it may trap and may not end.

With `--wide-overflow=report` (`Config.reports`) an overflow is said and
the program goes on with the wrapped number: no range comes from a check
then, and each place keeps its own. An address is said once, so a check
that was copied (a loop's condition, a function copied into another) is
said once for each copy.

**Whose code it is.** A node says which instruction of the front end's it
comes from; one that was copied says also for which call, and that call
may be in a copy itself (`ir.placed`, `Session.places`). The line table
gets it (`lir.Copies`, "MLXCOPYS" in `docs/reference/formats.md`), and
std.crash names an address by all the functions it is in: a crash report,
the leak check's places and std.taskwatch's say with fx what they say
without. A trap is shared by the checks of one place, so a place in two
copies has two. Profiles (`mlx-profile`, std.live) charge a copy to the
function whose code it is in.

**Structs by value.** `sroa.mlx` takes a copied struct apart into its
fields. A piece of a copy the program never reads need not be loaded
(`M_PIECE`), while a load the program wrote stays.

`sink` (`passes/sink.mlx`) runs last, for Mlx's functions only: a compare with a constant that
several branches ask is made again in front of each, and a value read
only on ways that run less often is made there.

`tools/check_fx_mlx.sh [--all] [COMPILER]` holds this: the same bytes
without fx, `tests/fx/mlx` (what must be copied and what must not, waits,
fields, 24 traps), four random programs of numbers and four of owners, the
compiler built with fx compiles itself to the same bytes, and 20 tests of the suite, or with
`--all` every one, end and print the same both ways.
`tools/fx/random_mlx.py --run COMPILER [COUNT] [FIRST_SEED]` makes more
random programs, of what only Mlx has: checked, wrapping and saturating
arithmetic of every width, bounds, optionals, error unions. Every call
gives the same number, or ends in the same trap at the same line, in all
three overflow modes. `tools/fx/random_owners.py`, called the same way,
makes programs of owners (moved on one path only, made again, left by
`break`, `return` and `try`, among `defer` and `errdefer`), whose ledger
says when one is dropped twice, never, or in another order.

## The machine code

What `x86/select.mlx` and the steps behind it make of the finished SSA
form. `MLX_FX_DUMP=NAME:mir`, `:ra` and `:code` show a function's
machine instructions after the selection, after the allocation and as
they are written; `MLX_FX_PLAIN=N` leaves steps out (table above).

**Selection** (`x86/select.mlx`, `x86/facts.mlx`). It goes through each
block from the end, so a value nobody asks for any more is not made.

- A load is read by the instruction that uses it when that is its only
  reader, stands in the same block and nothing between the two can write
  the place (a store, a call, an atomic access, a fence; two accesses
  that cannot meet by their alias class or their distinct objects do not
  count). Volatile accesses are `ALOAD` and `ASTORE` and are never read
  in place. An access that waits for a value of the instruction is not
  moved over it.
- `store p, op(load p, x)` with one reader each and nothing between is
  one instruction with memory (`add`, `sub`, `and`, `or`, `xor`, the
  shifts, `neg`, `not`), of the store's width.
- `facts.mlx` knows of each value how many low bits its readers look at
  and what its upper bits are, so 32-bit forms stand in for 64-bit ones,
  and an extension whose work is done already is none. Its operand's
  register then has the extended value, but the operand by the IR may
  have more above bit 31: who takes the operand apart (a displacement, a
  scale, a change in memory) and not its register looks through the
  extension only as far as `within` lets it.
- A sum with a load in it that several addresses read is either made once
  or taken apart by each of them; once one of them has asked for the
  load's register, the sum reads the register too.
- Compares take memory and immediates of the access's own width, `test`
  stands for a mask against zero, `bt` for a single high bit and for the
  bit a count names (`v & (1 << c)`, `(v >> c) & 1`), where the register
  has every bit the count can name, and the
  branch reads the flags of the compare itself. Whether an extended
  value is 0 is asked of the bytes it was made from, in memory where they
  are there; a call's `bool` of the byte the callee has made. Bits that are shifted down to be asked, a bit-field's
  flag, are asked where they are.
- An atomic sum, difference, `and`, `or` or `xor` whose old value nobody
  reads is the `lock`ed instruction. A sum or difference with a constant
  that is only asked whether nothing is left (`fetch_sub(&refs, 1) == 1`)
  is that instruction too, done where its flags are asked for: with no
  other access, call or division between the two. Else it is `xadd`, and
  the loop with `cmpxchg` for the rest.
- An operation that leaves every bit its readers look at as it was (an
  extension, a mask, a sum with 2^32 where 4 bytes are stored) is its
  operand. A store of what the place holds already, with nothing between
  that writes it, is none.
- Constants stored side by side with no other access between them are one
  store of 2, 4 or 8 bytes. The bits of a float in memory are loaded into
  the register they are wanted in.
- Two floats that travel as one word (a point passed, returned or stored
  whole) stay in the registers of floats: the upper one comes out with
  `pshufd`, two are put together with `unpcklps`. The IR says it with
  bitcasts, shifts by 32 and an `or`.
- Of a commutative operation's operands the one is changed in place that
  the loop changes again, else the one that dies there and that no loop
  round it still needs. Of a choice's two values the one that dies is
  changed.
- A branch on `==` or `!=` of floats is `jp` and `jne` (one `JCC` with
  the condition `CC_FEQ` or `CC_FNE` until the emitter writes it, so the
  layout turns it round like any other); a choice by such a compare is
  two `cmov`. A `cmov` is 32 bits wide when both values are zero above.
- Constants and addresses that are used in a loop are made once in front
  of it; float constants are read from memory; a `cvtsi2ss`, `cvtss2sd`
  or `sqrtss` that would wait for the old value of its register is given
  a zeroed one.
- A copy or clearing of at most 128 bytes with a known size is moves,
  of 16 bytes where the source was not just written in smaller parts.

**Fewer moves** (`ra/coalesce.mlx`, before the scan): the two registers
of a move become one where their ranges do not meet, the moves of the
most frequent blocks first. A register asked for by number and a value
that is repeated instead of kept are left alone; the scan's wishes lead
those together.

**Peepholes** (`x86/peephole.mlx`, after the allocation): a store into a
slot nobody reads before the next store goes, so does a constant, an
address, a copy or a reload in a register nobody reads (a constant taken
out of a loop that lost its register is made again where it is wanted,
and the first one is left over), a copy goes whose readers
in the block may all read what was copied (a call's result stored into
its slot and passed on), a move into a register that has the value
already goes (followed into blocks one block leads to), a condition made
0 or 1 is asked for in the flags while they are there, `mov r, 0` becomes
`xor r, r` where nobody reads the flags, `lea r, [r + x]` an `add`, and
`test r, r` goes behind an operation that left the same flags.

**Save points** (`ra/savepoints.mlx`, `x86/frame.mlx`): a function that
touches nothing of a frame (no slot, no saved register, no object, no
call, no parameter on the stack) has none. Otherwise the whole prologue
goes from the entry to at most four places further down, each at loop
depth 0 and closed: nothing that needs the frame is reached around it,
and what is behind it does not come back in front. It is moved only when
the frame is then made less often than the function is entered. The
frame is always the whole one with `rbp`, so `std.crash` and
`mlx-profile` can walk it; small places of it stand next to `rbp`, where
an address has one byte for the distance; a block without the frame that
can fault
stands in front of the first prologue in the text, where `std.crash`
takes the word at `rsp` for the return address.

**The order of the blocks** (`x86/layout.mlx`): a jump to a block that
only jumps goes where that one goes, and of blocks that only move the same
values to the same places and go on alike, or return, one is kept (unless
it is run often and only its own block falls into it); then chains by frequency, so the
way that is taken more often is fallen into; the body of an `if` without
an `else` stays where it is written as long as it runs at least every
fourth time (elsewhere it would cost a jump there and one back); what
runs only when the program fails comes last. The emitter then takes the
short form of every branch that reaches (`x86/emit.mlx`); a jump to a
block that only returns, and takes no frame down for it, is that `ret`.
A loop that ends with a jump up to its head and is left further up is
turned: what stands behind the leaving block comes first and falls into
the head.

**How often a block runs** (`cfg.mlx` `frequencies`, `chances.mlx`): the
entry 1024 times, a loop's body 8 times as often as what is before the
loop, and what is behind the loop as often as what is before it, however
many ways lead out. At a branch what the source says counts
(`__builtin_expect`, 15 of 16); where it says nothing, the signs of Ball
and Larus joined as Wu and Larus do: a loop goes on, a pointer that is
read on the other way is not null, two values are not equal, a number is
not below 0, the way that returns at once or calls is the exception. The
allocator, the save points and the layout go by these numbers, so a wrong
guess costs time and never a result; `MLX_FX_PLAIN=512` guesses nothing.

`tools/check_fx_select.sh` holds the small functions of
`compiler/cc/tests/machineforms.c` and `machineatomics.c` against what
each of them must and must not become; `check_fx.sh` runs the programs.

## What it reaches

Measured on 31 December 2026 against g++ -O2 of the same source (time and
instructions as a geometric mean; one machine, the least of several runs,
the programs in turn):

| | old back end | fx | clang -O2 |
|---|---|---|---|
| 23 loops of an engine (lexer, parser, tables, strings, allocator, layout, matrices, blits): time | 2.20 | 0.92 | 0.90 |
| instructions | 2.34 | 0.91 | 0.94 |
| bytes of their seven units | 2.83 | 0.97 | 1.04 |

JavaScriptCore, WTF and bmalloc (537 units) build with it whole; the text
of the linked `jsc` is 27.5 MB, 64.7 MB by the old back end and 25.6 MB in
WebKitGTK's library. Its scripts take 0.63 to 0.74 of the old back end's
time and 1.03 to 1.12 of WebKitGTK's, with the JIT and with the
interpreter only.

Where the rest of the time goes, by cause:

- No loop is made with vectors: straight code is (`slp`, `rows`), a loop
  over pixels only when its source uses vectors. In two of the 23 loops
  (`blit`, `SkMatrix_mapRect`) clang does so and takes a half and a third
  of our time.
- A call destroys every register the convention lets it destroy, also
  when the callee stands in the same file and touches three of them; g++
  looks (`SkMatrix_setConcat`).
- Two questions about bits of one value stay two (`x & 128 || x & 15`).
- A value named only on a way seldom taken is made, and sometimes
  stored, where its definition stands; `sink` moves it there for Mlx's
  functions only.
- The frame is always one with `rbp`, for the crash reports: two
  instructions a call.
- An asm block sends its function to the old back end whole: in `jsc`
  that is `WTF::currentStackPointer`, 2 % of what parsing runs.
