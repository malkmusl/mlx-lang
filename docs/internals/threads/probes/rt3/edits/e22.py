from ed import Doc
d = Doc('SMART-RUNTIME.md')

d.block("## 9. Where the two sides meet", "## 10. Counter-programs and failure scenarios: their status",
"""## 9. Where the two sides meet

SMART-INTERFACE.md, and nothing beside it. This document cites it for
the API, the kinds, the diagnostics, the calls' table, the memory
protocol and the order of the steps, and conforms to the decisions the
language side's round 3 made in it (IF 12's eleven points, taken above).
What this round changed in it, each with its reason, is listed at its
end (IF 13, "Changed by the runtime side, round 3"): the discard flag is
gone and one rule stands in its place; `interrupted` is an event brought
to the waiting thread; ids are the caller's process's; the kernel alone
writes the spare word; the compatibility id left call 95; a task runs
inline at its spawn (L6's serial implementation too); a cancel is
delivered once; an unjoined Safe Thread's error; `std.thread.id()` reads
the block; `SharedAllocator.allocator()`; the reset a run of an each
body; the steps K2d, X0 and what K2, K2c, S1, S2, S3, K5 and K6 hold
now. What SMART-LANG.md should take over from this round is in IF 12.

---

""")

d.block("## 10. Counter-programs and failure scenarios: their status", "**The round-1 critic's** (its C1-C12):",
"""## 10. Counter-programs and failure scenarios: their status

"Safe" names the mechanism at run time; "refused" the diagnostic;
"outside" means outside the guarantee and marked so.

**The round-2 critic's** (its F1-F11; the probes are in
`probes/crit2/`):

| | Program or scenario | Now |
|---|---|---|
| F1 | `killjoin.mlx`: the main thread joins a thread that never ends, by a `memory_wait` on its exit word with no deadline; `kill`, Ctrl-C or terminate is sent. Nothing made the event thread ready, so nothing was delivered | **safe**: `send` decides the event thread's word wait `interrupted` and makes it ready; `deliver` then ends the process (1.3). The same for a claimed event (the upcall runs; the handler's own word wait is a new wait, because the outcome was handed out and reset), for a stop, for a signal of the Linux view, and when the event thread ended and another took its place. `threadtest` part 1 |
| F2a | `fixedmap.mlx`: A maps page X anew at its exact address (flag 1, what mlxlibc's `mmap(MAP_FIXED)` and `madvise` send), returns at once and hands X to B; B on another processor writes X through its stale translation; the flush lands; B's write is gone | **safe**: a call that drops present pages and leaves their addresses usable holds its caller until every processor that runs the process has answered (1.7); A cannot hand X out earlier. There is no discard flag left to forget |
| F2b | a foreign allocator lowers the break and raises it again (`brk`, no mapping call) and hands the page out | **safe**: the lowering call holds its caller the same way; raising the break over pages with an incomplete item waits first (1.7) |
| F3 | `fetchtwice.mlx`: one thread spawns with a handle list, another flips an entry between the handle and 0: the kernel checked the first reading and unwrapped the second: `stop()`, for every program. The same with argv made longer between `strings` and `buildStack`, and a path that loses its end | **safe**: fetch once: the list, the strings and the path are copied into the kernel's arena and only the copies are checked and used (1.7). The call answers `invalid_handle` or makes the child |
| F4a | `crit2/park.mlx`: the one searcher scans an empty deque; a task is pushed and "a worker is searching" wakes nobody; the worker parks; the body waits in `receive` for the task's `trySend` | **safe**: a worker looks at every deque once more after it counted itself parked and left the searchers; of that look and the push's reading of `searching` one sees the other (2.3; probe `rt3/park.mlx`) |
| F4b | every worker goes into a kernel wait, then a task is pushed: "none idle, target reached", nobody starts a spare | **safe**: the push makes the blocker's test itself and starts a spare, or, at the bound with nobody running, runs the task inline at the spawn (2.3, 2.5). A task queued *before* the workers blocked, in a pool at its bound: **outside**, stated: it waits for the first worker to return (2.5) |
| F4c | a push wakes a parked worker whose retire deadline just passed | **safe**: the parked stack's word decides: popped by the waker, the worker is woken whatever its park returned; off the stack by itself, it is gone and the push starts another (2.3) |
| F4d | the inline mode ran a task "at its spawn or its join"; at its join is a hang for a body that waits for the task in a `sibling` wait first | **safe**: inline is at the spawn, always (2.3); L6's serial std.task the same (IF 10) |
| F5 | 64 workers that each allocate and free a 1 MiB buffer: every free an unmap, an IPI to every processor and its TLB; the addresses gone in 30 minutes; every small allocation behind one lock held across the mapping calls; the remedy forbidden by the budget | **safe, and stated** (3.5, 8.2): the heap keeps large mappings in a threaded process, the large path takes no heap lock, K2d hands addresses out again; the thread cache is behind `std.mem.shared`. **Outside, stated**: code on the plain allocator in task bodies shares one lock |
| F6a | a cancelled task's `defer` flushes a file, its `errdefer` sends a rollback: the wrapper answered `Cancelled` to each | **safe**: the cancel is delivered once; a told task's waits are made (2.6). **Outside, stated**: such a wait that never ends keeps the scope (a Safe Thread: `stopMs`) |
| F6b | Linux: a worker's failing task cancels the scope; the signal for a waiter is lost between the wrapper's steps (3) and (4); the worker is back in its loop and the scope's owner parked | **safe**: the thread that set the cancel word confirms: it sends again every 10 ms while a waiter is linked with the same ticket (2.6) |
| F6c | a walk that takes a child's word after it let go of the parent's reaches a frame that is gone | **safe**: the tree's words nest top-down; a child unlinks under its parent's word (2.6) |
| F6d | a Safe Thread ends, its mappings serve a new thread, and a cancel aimed at the first wakes the second out of its `receive` | **safe**: the thread marks its node ended under its scope's word before its mappings go to the cache; a canceller reaches the park record only through a live node, under that word; alerts go by id, whose generation is dead (2.6, 3.1) |
| F7 | `parallel_for` over 10^7 items whose body leaves 1 KiB each: 19 MiB a chunk with 64 workers, 1.25 GiB and a failed arena check with none | **safe**: the fill word goes back after every run of the body (IF 9.6; 2.3) |
| F8 | S1 puts `std.sync.Lock` (which spins with `@pause()`) into closure modules: `tools/check_bootstrap.sh` fails; and wraps globals whose row says "refused" | **gone**: the closure keeps its own lock and once code (3.4); 5.2 marks each global wrapped or left |
| F9a | a Safe Thread started in L6 reaches one of std's written globals while R5 only warns; the pool runs tasks before L7 | **refused at compile time**: E7008 for thread entries from L6; S3 needs L7 (IF 10; SMART-LANG 8) |
| F9b | WebKit's threads wait for the kernel's Linux layer | **gone**: X0 needs K2 (and K3 for PI) only (4.4) |
| F10 | 200 Safe Threads in reads are polled at every kernel entry of every program | **stated** (8.2); from K2c only after something pollable changed; wake lists in K5 (1.6) |
| F11 | a slotless thread's job record from the heap, freed after its joiner claimed it, read through a queue's stale entry | **safe**: such a thread runs its tasks inline; a job's record is always in a slab, only a large context is a heap block (2.3) |
| F11 | `thread_alert` or `thread_yield` with another process's thread id; an owner word that names one | `not_found`; no alert, no yield, no boost (1.2) |

""")

# remove the critic section at the end
i = d.s.index("---\n\n## Critic (round 2)")
d.s = d.s[:i].rstrip("\n") + "\n"
d.save()
