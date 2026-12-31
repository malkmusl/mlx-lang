# MLX Smart Threads: the design and the plan

brixOS gets a threading model of its own: Safe Threads, Smart Tasks and
Raw Threads over four memory classes the compiler enforces. Linux's
clone, futex and pthreads are adapters and come last. What of it is built
is in the step table of `SMART-THREADS.md` (4.1), with the date.

Start with `SMART-THREADS.md`. Its section 1 (three pages), the step
table of 4.1 and sections 5 and 6 are written for the owner: about half
an hour.

- `SMART-THREADS.md`: the model, the rules of safe code, the interfaces
  between the layers, the plan (34 steps in five phases, in the owner's
  order) and the decisions that are the owner's, each with the step that
  needs it. Written against HEAD 2da0a1d4e.
- `SMART-INTERFACE.md`: everything the language side and the runtime
  side share, stated once: std's API, the block kinds, the diagnostics,
  the builtins, the native calls 88 to 103 (86 to 101 when the designs
  were written: the plan's 3.6 #27), the memory protocol.
- `SMART-LANG.md`: the language and the compiler. The four classes, the
  eight rules, the block kinds, the deadlock rules, what safe code
  cannot write in the first version (V1 to V16) and what stays open.
- `SMART-RUNTIME.md`: the kernel's threads, one address space on several
  processors, waits on words of memory, std.thread and std.sync, the
  worker pool, Observatory.
- `THREADS.md`: the earlier analysis of what brixOS, the compiler and
  std have today. Its facts are used; its Linux-shaped model is not the
  base.

## Status

No review round has ended without findings. The designs went through
three rounds of revision and attack; the last one found twenty holes
(K1 to K12 on the language side, H1 to H8 on the runtime side). Each has
a fix, taken in the plan (its 4.6), and none of those fixes has been
attacked again. Two critics then attacked the plan itself and found
twenty-two problems in it; the plan's 4.7 says where each went, its 6.1
what could not be closed.

The three designs still use older names and an older step order where
the plan decided otherwise: the plan's 3.6 (#16 to #24, #26 and #27)
lists what changes in them.

The early steps do not wait for the open parts. Phase A (native kernel
threads, raw threads, an arena per thread: steps 1 to 13) needs no rule
of the language. The rules are attacked again before step 21, the
worker pool's models before step 26 and the kernel's split lock before
step 27 (the plan's gates G2, G3 and G4).

## The order

Native kernel threads, then safe arena and ownership semantics, then
structured concurrency, then the smart scheduler, then Linux
compatibility. The one kernel lock stays until the worker pool runs;
step 27 then takes the waits and wakes on words of memory off it. A
program without threads keeps its behaviour, and its speed within the
tolerance the owner decides (the plan's decision 5.1).

## `probes/`

The programs and scripts the designs' claims and the critics'
counter-programs rest on, by round (`lang2`, `critic2`, `rt3`, `plan5`
and so on; `round0` is the first round's). Sources only: build one with
`mlx-out/bin/compiler/mlx4 FILE -o OUT`. Each records what the compiler
did at the commit its document names; some are refused today on purpose.

## `notes/`

- `sema-pending-elsewhere.patch`: an unverified change for the compiler
  limit near 3820 functions (projects/nebula/README.md, To do).
- `brix_nebula.sh`: the QEMU boot used for Nebula's brixOS screenshots.
