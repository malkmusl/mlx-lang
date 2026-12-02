from ed import Doc
d = Doc('SMART-RUNTIME.md')

d.rep("""   which is all a plain recursion takes. So 8 MiB hold 2,000 to 3,000
   levels of nested scope where they hold 7,000 plain calls; std watches
   these frames with `mlx4 --report=frames`.)""",
"""   which is all a plain recursion takes. So 8 MiB hold 2,000 to 3,000
   levels of nested scope where they hold 7,000 plain calls; std watches
   its own frames on this path with `mlx4 --report=frames NAME...`. The
   program's frames are its own: frames above 32 KiB exist, 30 in Nebula,
   the largest 148,816 bytes (SMART-LANG 1.4), and a recursion of scopes
   through such a function has 50 levels on a worker, not 2,000. It ends
   in the fault on the hole, with the report, like any deep recursion.)""")

d.block("**Scheduling a task.** `spawn` on a worker pushes onto its deque", "**Debug runs** (`MLX_THREAD_CHECK=1`, IF 7):",
"""**Scheduling a task.** `spawn` on a worker pushes onto its deque (LIFO for
the owner, FIFO for thieves). A thread that is not a worker takes an
**outside slot** at its outermost scope's start (16 slots, claimed by a
compare-exchange, given back at that scope's end): a deque of its own that
workers steal from, and slabs. **A thread that gets no slot** (all 16
taken) has no deque and no slabs: its tasks run inline at the spawn.
(Round 2 sent them to an injection queue with records from the heap; a
record freed after its joiner claimed it was then read through the
queue's stale entry. There is no injection queue in S3; S4's groups, 2.5,
have an inbox each whose entries are slab records of the spawner.) So
the main or UI thread never takes a lock to spawn. A worker takes its own
newest; when empty it steals, in the order of distance (2.5), oldest
first, from workers and outside deques; then it spins (a window in
iterations, 2.5); then it parks.

**The park protocol.** The pool (in S4: each group of workers) keeps
`searching`, the number of workers that look for work, and a **parked
stack** of the workers that are parked, under one lock word; beside them
the pool word's `active` (workers that are neither parked nor retired)
and `blocked` (2.5). Every step below that is "then" has a full barrier
between its store and its load (a locked instruction; the deque's push
ends with a fence already, 2.4).

*A worker that found nothing*, after its spin:

1. puts itself on the parked stack with the value of its park word, is
   no longer `active`, and **then** leaves the searchers;
2. **looks at every deque once more** (and its group's inbox). If it
   finds a task it takes itself off the stack and is a searcher again; if
   a waker popped it meanwhile, the waker counted it in already;
3. parks: `memory_wait` on its park word with the value read in step 1
   (a wake that came since makes the call return at once) and its
   retire deadline (2.5).

*A push* (a spawn, a range job's split):

a. stores the task in its deque;
b. **then** reads `searching`. Not zero: a searcher will find the task
   (its step 2 comes after its leaving, which comes after this reading).
   Zero: it pops one parked worker, counts it active and searching, and
   wakes it. **No worker parked: the push makes the blocker's test
   itself** (2.5): when `active - blocked` is below the target and the
   pool's bound or grant has room, it starts a worker, counted active and
   searching before `thread_create` so that two pushes do not start two.
   When none can be had (`too_many`, the grant used up) and **no worker
   is running a task** (`active - blocked` is 0), the pusher claims the
   task it just pushed and runs it inline, at the spawn. When a worker
   is running one, the task stays queued: that worker looks when its
   task ends.

*The last searcher that takes a task while more is queued* does step b
for the rest, so a wide start fans out as a tree (2.4).

*A park that times out* (the retire deadline): under the stack's word the
worker is either still on the stack, and then it takes itself off and is
counted out for good (nobody can wake it any more: a push after this
finds one worker fewer and starts one), or a waker has popped it, and
then it is woken. The one word decides, so a wake is never spent on a
thread that is on its way out. A retiring worker looks at the deques once
more before it ends and comes back if it finds a task; that look is not
what makes retirement safe (the model passes without it), it saves a
thread's end and the next one's start.

Why no task is stranded: of a push's reading of `searching` (after its
store) and a worker's second look (after its leaving), one sees the
other's store; a worker on the stack when a push finds no searcher is
popped and woken, and its park returns; a push that finds nobody to wake
starts a worker, or finds one running, or runs the task itself. Round 2's
text had neither the second look nor the push's own test: a worker that
scanned an empty deque and then parked lost a task pushed in between
(the critic's `crit2/park.mlx`), and a task pushed after every worker
had gone into a kernel wait found "the target reached" and no spare. The
probe `rt3/park.mlx` (0.2) runs the protocol on host threads with every
window held open, and each rule left out.

""")

d.rep("""faulting address (the registry has every arena's range);
`std.thread.Turns.turn` traps with unjoined by-reference tasks (2.6). On
Linux a frozen object's pages are read-only (`mprotect`); brixOS has no
protection for a range (0).""",
"""faulting address (the registry has every arena's range);
`std.thread.Turns.turn` traps with unjoined by-reference tasks (2.6); a
large block the heap kept (3.5) is poisoned before it is handed out
again. On
Linux a frozen object's pages are read-only (`mprotect`); brixOS has no
protection for a range (0).""")

# --- 2.4 table rows
d.rep("""| `spawn` | the context copy (its size), a record popped from a slab's free list, a deque push (a store and a fence): tens of ns | 0 while a worker is awake or searching; 1 `memory_wake` (and the kernel's IPI to a halted processor) when every worker is parked |""",
"""| `spawn` | the context copy (its size), a record popped from a slab's free list, a deque push (a store and a fence), one load of `searching`: tens of ns | 0 while a worker is searching, or all are busy; 1 `memory_wake` (and the kernel's IPI to a halted processor) when one is parked and none searches; 1 `thread_create` when none is parked and the pool may grow |""")

d.rep("""| the per-task arena reset | one store of the fill word (the poison loop in debug runs) | 0 |
| a `kernel` wait in a task | the cancel word read twice, a ticket stored, a link into and out of its scope's waiter list (two uncontended lock words); before K4 two adds on the pool word | the call itself |
| a cancel | a walk of the scope's descendants | 1 `thread_alert` for each task **that is in a kernel wait** under it; none otherwise |""",
"""| the arena reset, a task and a run of an each body | one store of the fill word (the poison loop in debug runs) | 0 |
| a `kernel` wait in a task | the cancel word read twice, a ticket stored, a link into and out of its scope's waiter list (two uncontended lock words); before K4 two adds on the pool word. In a task that was told of its cancel: nothing but the adds | the call itself |
| a cancel | a walk of the scope's descendants, parent's word held over the child's | 1 `thread_alert` for each task **that is in a kernel wait** under it; none otherwise. On Linux a signal each, and a look again every 10 ms while one is still in its call |
| a worker's park | the parked stack's word, a second look at the deques | 1 `memory_wait` |""")

d.rep("""| a worker parked, unparked | | 1 `memory_wait`, 1 `memory_wake`; the processor goes to the boot tables and back: 2 CR3 writes, an empty TLB after (1.6) |
| a worker parked 50 ms with more than 8 MiB above its mark | | 1 waiting discard (IF 9.6): an IPI to each processor that runs the process, by then few |""",
"""| a worker parked, unparked | | 1 `memory_wait`, 1 `memory_wake`; the processor goes to the boot tables and back: 2 CR3 writes, an empty TLB after (1.6) |
| a worker parked 50 ms | its heap cache given back (3.5) | with more than 8 MiB above its mark: 1 waiting discard (IF 9.6), an IPI to each processor that runs the process, by then few; the heap's kept mappings older than that, unmapped |""")
d.save()
