from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("`trap.mlx:89-97`", "`trap.mlx:90-98`")

# --- 2.2
d.rep("""| `kernel` | std's wrapper around the call (2.6): the cancel word tested, a ticket published, the call made; a pool learns that its worker blocks (2.5) | yes | yes |""",
"""| `kernel` | std's wrapper around the call (2.6): the cancel word tested, a ticket published, the call made; a pool learns that its worker blocks (2.5) | yes | yes, until the task has been told of the cancel (2.6): after that it is a plain call |""")

d.rep("""| `raw` | the word layer itself (3.4) | no | no |
""",
"""| `raw` | the word layer itself (3.4) | no | no |

Every std function that waits **declares its kind** (`blocking(K)`, parsed
from L1, enforced from L8): an undeclared function has the kinds of
everything it calls, inside `unsafe` too (IF 6), so std's own waits are
never hidden by the `unsafe` blocks its casts need. Only a declared
function's calls inside `unsafe` are its author's word: that is where
`Mutex.lock` (`bounded`) calls the word layer (`raw`), and where a
`kernel` wrapper makes its system call.
""")

# --- 2.3 layout
d.block("Module layout: `std/src/task.mlx` (the API of IF 5.1) and `std/src/task/`:", "**The runtime** is made once",
"""Module layout: `std/src/task.mlx` (the API of IF 5.1) and `std/src/task/`:
`pool.mlx`, `deque.mlx` (Chase-Lev), `job.mlx`, `slab.mlx`, `scope.mlx`,
`parallel.mlx`, `pipeline.mlx`, `channel.mlx`, `cancel.mlx`, `policy.mlx`
(priority, energy, topology, the budget), `diagnose.mlx`, `report.mlx`
(Observatory), on `std.sync` and `std.thread`'s raw layer.

**Homes** (IF 2.1: a sealed type's fields and non-`pub` methods are its
home's alone). Three: `std/src/thread.mlx` with `std/src/thread/` (the
block, the registry, the pairs, `Turns`, `Thread(T)`), `std/src/sync.mlx`
with `std/src/sync/` (the word layer, the parking lot, the typed locks),
`std/src/task.mlx` with `std/src/task/`. Inside a home the files share
internals as non-`pub` methods of its sealed types (`Scope`, `Job`, the
pool). What one home needs of another's sealed type goes through a
**`pub unsafe fn`** of that type, which only code inside `unsafe` can
call, so no safe program reaches it: `Thread(T).adopt(start)` (IF 5.1
declares `Thread(T)` in `std/src/thread.mlx`; `Scope.thread` in task's
home makes it this way), the thread block's task state (`currentScope`,
the told byte, `taskDepth`: 3.2) and its park record, a `Lock`'s raw
operations for the parking lot.

""")

# --- 2.3 the runtime paragraph: the claim
d.rep("""**target is `max(1, allowed - 1)` workers**: the thread that waits in a
join works too, so the whole machine is used, and one worker exists
whenever work is queued, so a thread that waits outside a join (the main
thread on a channel, on I/O) never leaves queued tasks without a thread.
`task.configure(Config)` (IF 5.1) or `MLX_TASK_WORKERS` override it.
Workers are **started on demand and retired when idle** (2.5): none at
first, one more each time work is pushed while every started worker is
busy; a program that runs one `parallel_for` of ten items makes no thread,
and one that ran a task a minute ago has none left.""",
"""**target is `max(1, allowed - 1)` workers**: the thread that waits in a
join works too, so the whole machine is used.
`task.configure(Config)` (IF 5.1) or `MLX_TASK_WORKERS` override it.
Workers are **started on demand and retired when idle** (2.5): none at
first; a program that runs one `parallel_for` of ten items makes no thread,
and one that ran a task a minute ago has none left.

**What the pool promises about queued work** (the claim round 2 made too
strongly): *while a task is queued, a worker is looking for work, or a
worker runs a task and will look when it ends, or a wake or a start of a
worker is on its way, or the task was run inline at its spawn.* It is
never left with every worker parked, retired or waiting in the kernel
while one more could be had. So a thread that waits outside a join (a
scope's body on the main thread in a channel `receive`, in I/O) does not
strand the tasks it spawned. The park protocol below is what makes it
true; the one case it does not cover, a pool at its bound with every
worker in a kernel wait, delays queued tasks until the first returns
(2.5).""")

# --- job record
d.rep("""    times: ?*Times              // MLX_TASKS=1 only
    result: [RESULT_INLINE]u8   // the result slot
    context: [CONTEXT_INLINE]u8 // the block's context, its header first (IF 2.3): size, kind, drop, result drop
}
```""",
"""    times: ?*Times              // MLX_TASKS=1 only
    large: usize                // a context above 4 KiB: its block in the heap (0: inline)
    result: [RESULT_INLINE]u8   // the result slot
    context: [CONTEXT_INLINE]u8 // the block's context, its header first (IF 2.3): size, kind, drop, result drop
}
```""")

d.block("**Where records live: per-thread slabs, never a region per scope.**", "**Arenas per task** (IF 9.6).",
"""**Where records live: per-thread slabs, never a region per scope.** A
`Scope` is a struct in `task.scope`'s frame. Job records come from the
spawning thread's slabs: 64 KiB chunks in three size classes (256 B, 1
KiB, 4 KiB of context and result). **A job's record is always in a
slab**: a context above 4 KiB (W7001 warns) takes a block of the heap for
the context alone, named by `large` and freed by whoever ran or dropped
the job. A deque can hold an entry of a job its joiner claimed long ago
(below); whoever pops it reads the record's state word, and a slab is
memory that stays, while a heap block may be another's or unmapped by
then. A record that cannot be had makes the task
run inline at its spawn, so `spawn` has no error (IF 5.1). Chunks come
from the pool's chunk cache, which takes them from the page allocator and
keeps them: no `memory_map`, no region, no unmap, no flush per scope. A
chunk goes back only when its owner's deque is empty (a retiring worker;
an outside slot given back, whose owner pops what is left of its deque
first).
A thief or a joiner frees a record into its owner's free list (an
intrusive stack whose head holds a record index and a tag, so one 8-byte
compare-exchange is ABA-safe).

""")

d.block("**Arenas per task** (IF 9.6).", "**The join rule** (IF 5.1).",
"""**Arenas per task, and per run of an each body** (IF 9.6). A worker notes
its arena's fill before a task and puts it back after: what the task made
is gone; its result is in the job's result slot. Running a task deeper on
the same stack nests marks like frames. A range job of `parallel_*` puts
the fill back **after every run of its body**, one store an item: an
each body returns nothing or a plain value (kept in the runtime's own
frame across the store), writes only through its sendable item, and its
captures are read-only, so nothing made in one run is addressable after
it (SMART-LANG 2.4). So what a `parallel_for` takes of an arena is one
run's worth, whatever the grain and however many workers the pool got:
round 2 put the fill back once a chunk, and the critic's 10^7 items of 1
KiB each took 19 MiB a chunk with 64 workers and 1.25 GiB, a failed arena
check, with none.

**Inline.** A task runs on the spawning thread, **at its spawn**, where
it has no deque to go to or no worker can come for it: on aarch64 before
L11 (IF 9.4); on a thread without an outside slot (below) and on a
foreign thread (3.2); when no job record can be had; and when a push
finds no worker to be had and none running (the park protocol, step b).
Never "at its join": a scope's body may wait for its task in a `sibling`
wait first (a channel `receive` on a thread), and a task cannot wait for
the body (E7018), so the spawn is the one place that is always right.
L6's serial implementation runs tasks the same way (IF 10). A cancelled
scope's task is dropped at the spawn instead. When the thread is its
arena's own (3.2) the arena goes back to the mark the task started at,
exactly as on a worker, and after every run of an each body; so a long
`parallel_for` does not fill the main arena on aarch64. On a **foreign**
thread tasks run inline with no reset: std cannot tell whose arena that
is.

""")
d.save()
