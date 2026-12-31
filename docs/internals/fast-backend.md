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
importer does not model: an asm block, an instruction only mlx4 makes,
checked arithmetic, an allocation of an arena or region, a tuple that is
no struct result, parameters beyond the registers, a call that is not of
the C convention, or more nodes than `MLX_FX_MAX_NODES`.

## The IR

`ir.mlx` holds the data, `ops.mlx` the operations with their effects,
`cfg.mlx` the blocks' order, dominators and edge surgery, `uses.mlx` the
uses of a value.

- A `Func` is blocks of nodes. A node is an operation with up to three
  operands, a type (`i64`, `f32`, `f64`, or a two-word tuple for a
  struct returned in registers) and a side record for memory accesses,
  calls, switches and opaque instructions.
- An edge is a block and the number of one of its successors, so two
  edges between the same two blocks stay two. A `brif` has successor 0
  when the condition holds and 1 otherwise; a switch has its default as
  successor 0 and the case value k as successor k + 1. A phi has one
  operand per incoming edge.
- An `Object` is a place in the frame (a local, a parameter passed in
  memory). `objlive` and `objdead` bound its life.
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
meets what the interpreter does not model (32-bit value types, vectors,
conversions between integers and floats, square root, rounding, checked
arithmetic, count of leading zeros, byte swap) or reaches its step
limit gives no verdict; that is counted, never taken for "the same".

## Switches

All are environment variables of mlx-cc; mlx4 reads `MLX_FX` and
`MLX_FX_STATS` only.

| Variable | Meaning |
|---|---|
| `MLX_FX=0\|1\|2` | off; on without the inliner and the loop passes; all passes |
| `MLX_FX_VERIFY=0\|1\|2` | the verifier: never; after a pass that changed something (default); after every pass |
| `MLX_FX_SELFCHECK=N` | after every pass, compare with the form before it on N inputs |
| `MLX_FX_PASSES=-gvn,+licm,none,all` | passes off and on by name |
| `MLX_FX_FUNCTION=TEXT` | only functions whose name holds TEXT |
| `MLX_FX_LIMIT=N` | only the first N functions |
| `MLX_FX_PASS_LIMIT=N` | at most N rewrites over all functions; a pass that does not count its rewrites one by one (the three built ones) counts as one (to bisect) |
| `MLX_FX_MAX_NODES=N` | larger functions stay with the old way (default 400000) |
| `MLX_FX_DUMP=TEXT[:PASS]` | the text form of the functions whose name holds TEXT (`all`), after PASS (`import`, a pass name, `end`, `all`) |
| `MLX_FX_STATS=1` | on stderr: functions and instructions seen, taken, refused by reason, rewrites per pass |
| `MLX_FX_BACKEND=x86`, `MLX_FX_RA=simple`, `MLX_FX_CHECK=1` | for the parts not built |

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
```

`tools/check_fx.sh` compiles every module with mlx4 and with mlx0,
reads and verifies `tests/fx/*.fx`, expects the verifier to refuse each
function of `tests/fx/verify` with the message beside it, runs the
interpreter against `tests/fx/ops.expected`, mem2reg against
`tests/fx/mem2reg.expected`, the parallel copies on 302 sets of moves,
and builds and runs the C test programs of `compiler/cc/tests` (with
`--cpp` the C++ ones too) with `MLX_FX=1`, the verifier and the
comparison after every pass.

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
  turns (turns x nodes at most 64) is laid out turn after turn.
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

## Not built yet

Files with their signatures and no body: `alias.mlx`, `sroa.mlx`,
`summary.mlx`, `passes/simplify.mlx`, `gvn.mlx`, `sccp.mlx`, `dse.mlx`,
`loops.mlx`, `inline.mlx`, `ifconv.mlx`, `switches.mlx`, `narrow.mlx`,
`ivopts.mlx`, `addrfold.mlx`; `x86/select.mlx`, `layout.mlx`,
`frame.mlx`, `enc.mlx`, `emit.mlx`, `peephole.mlx`; everything under
`ra/`. `mir.mlx`, `x86/regs.mlx` and `x86/insts.mlx` hold the machine
IR's data and the instruction table those will share.
