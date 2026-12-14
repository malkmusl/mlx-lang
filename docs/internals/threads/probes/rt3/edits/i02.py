from ed import Doc
d = Doc('SMART-INTERFACE.md')

# --- IF 8 intro
d.rep("""as a wait item" from the kernel. The runtime critic's points on 88, 89,
99, 101 and the discard flag are decided in the table as it stands (IF
13). Bounds:""",
"""as a wait item" from the kernel. The runtime critics' points on 88, 89,
91, 95, 99, 101 and on calls that drop pages in place are decided in the
table as it stands (IF 13). **An id names a thread of the caller's own
process** in every call that takes one. Bounds:""")

d.rep("""| 88 | `memory_wait` | `address`, `expected`, `deadline` (absolute, monotonic), `flags` | 0 | `would_block` (the word differs), `timed_out`, `interrupted` (an upcall; [+] a `thread_alert`, only with flag 16). [+] the outcome is decided once: a wait a wake or a hand-over reached returns 0 whatever comes after. Flags: shared 1 (`unsupported` until X1 keys such words by the object's serial number); [+] owner 2 (priority inheritance; `owner_gone`, 28, new); [+] wide 4 (a u64); [+] idle 8 (a park); [+] **alertable 16** (a `thread_alert` may end it; without it none does, and std's own waits never set it) |""",
"""| 88 | `memory_wait` | `address`, `expected`, `deadline` (absolute, monotonic), `flags` | 0 | `would_block` (the word differs), `timed_out`, `interrupted` (**an event the process can take now, brought to its event thread where it is sent**: kill, interrupt, terminate, a stop, a claimed event's upcall, a signal of the Linux view; [+] a `thread_alert`, only with flag 16). [+] the outcome is decided once and handed out once: a wait a wake or a hand-over reached returns 0 whatever comes after, and the next call is a new wait (SMART-RUNTIME 1.3). Flags: shared 1 (`unsupported` until X1 keys such words by the object's serial number); [+] owner 2 (priority inheritance; `owner_gone`, 28, new; `not_found` when a private word names another process's thread); [+] wide 4 (a u64); [+] idle 8 (a park); [+] **alertable 16** (a `thread_alert` may end it; without it none does, and std's own waits never set it) |""")

d.rep("""| 91 | `thread_yield` | `id` | 0 | [+] id: that thread of the process first; 0: any |""",
"""| 91 | `thread_yield` | `id` | 0 | [+] id: that thread of the process first; 0: any; `not_found` for another process's thread |""")

d.rep("""| 95 | `thread_get` | thread handle or 0, `what`, `into*`, `capacity` | bytes | as 94, read; and record 13, times 14, why 15, **compatibility id 16** (a u32: the pid for the process's first thread, else a number from the pid counter taken at the first ask: what `gettid` answers in the kernel's Linux layer and in mlxlibc alike) |""",
"""| 95 | `thread_get` | thread handle or 0, `what`, `into*`, `capacity` | bytes | as 94, read; and record 13, times 14, why 15. (No Linux tid here: the kernel's Linux layer and mlxlibc each keep their own, SMART-RUNTIME 4.3, 4.4) |""")

d.rep("""| 99 | `thread_alert` | `id`, `word*`, `ticket` | 0 or `not_found` | **when the u32 at `word` is not `ticket` now: nothing.**""",
"""| 99 | `thread_alert` | `id`, `word*`, `ticket` | 0 or `not_found` (no such thread, or a thread of another process) | **when the u32 at `word` is not `ticket` now: nothing.**""")

d.rep("""| 101 | `pool_watch` | `block*` | 0 | the process's 32-byte pool block (SMART-RUNTIME 1.2, 2.5): the pool word (four u16: active, blocked, target, flags) and the spare word, which std writes, and two words the kernel writes: **grant** (how many counted threads the process may have: its share of the system's budget of 8 x processors, at most 2 x processors) and **kernel blocked** (its counted threads in a wait that is no idle park). When active - kernel blocked < target with WORK set, the kernel adds one to the spare word and wakes a waiter of it. Address 0 ends the watch |""",
"""| 101 | `pool_watch` | `block*` | 0 | the process's 32-byte pool block (SMART-RUNTIME 1.2, 2.5): the pool word (four u16: active, blocked, target, flags), which **std alone writes**, and three words **the kernel alone writes**: the **spare word** (a count; std reads it and parks on it), **grant** (how many counted threads the process may have: its share of the system's budget of 8 x processors, at most 2 x processors) and **kernel blocked** (its counted threads in a wait that is no idle park). When active - kernel blocked < target with WORK set, the kernel adds one to the spare word (one atomic add) and wakes a waiter of it. Address 0 ends the watch |""")

d.rep("""| 16 | `memory_map` (exists) | — | — | one more flag: **discard 4** (with 1): the pages at `address` dropped and given anew, zeroed, when touched. **The call returns only when every processor that runs the process has dropped its translations of them** (SMART-RUNTIME 1.7): the program goes on using those addresses |""",
"""| 16 | `memory_map` (exists) | — | — | **no new flag.** With flag 1 (an exact address) over pages that are mapped, the pages are dropped and given anew, zeroed, when touched, as today: that is the discard. [+] **The call returns only when every processor that runs the process has dropped its translations of them** (SMART-RUNTIME 1.7): the program goes on using those addresses. The same holds for every call that drops present pages and leaves their addresses usable (the Linux layer's `mmap(MAP_FIXED)`, the break lowered). [+] Inside one anonymous mapping the region table is not cut by it. Round 2's flag 4 is retired |""")

# --- IF 9.1 hole
d.rep("""  - **std** makes the hole **64 KiB**: it maps the stack 64 KiB larger
    and unmaps the low 64 KiB (addresses the kernel placed are never
    handed out again, so the hole stays; std never unmaps a pair: it
    keeps the pairs of ended threads and gives them to the next spawn,
    SMART-RUNTIME 3.1). On Linux: 64 KiB of `PROT_NONE`.""",
"""  - **std** makes the hole **64 KiB**: it maps the stack 64 KiB larger
    and unmaps the low 64 KiB (a part unmapped out of a mapping the
    kernel placed is never handed out while the rest is mapped, also
    after step K2d, so the hole stays; std never unmaps a pair: it
    keeps the pairs of ended threads and gives them to the next spawn,
    SMART-RUNTIME 3.1). On Linux: 64 KiB of `PROT_NONE`.""")

# --- IF 9.6
d.block("### 9.6 The per-task arena", "### 9.7 Cancellation",
"""### 9.6 The arena of a task, and of a run of an each body

A worker notes its fill word before a task and puts it back after it:
one store. Helping nests marks like frames. This is sound because no
address into a task's frames or arena outlives the task (SMART-LANG
2.4). Results and contexts live in the job record, not in the arena.

**A `parallel_*` puts the fill word back after every run of its body**,
one store an item, on a worker and on the calling thread alike. The same
argument holds a run (SMART-LANG 2.4: an each body returns nothing or a
plain value, writes only through its sendable item, and its captures are
read-only); the runtime keeps a `parallel_reduce`'s partial result in a
frame of its own across the store. So the arena a `parallel_*` takes is
one run's, whatever the grain and however many workers the pool has: a
program that runs with 64 workers runs with none (a grant of 0, aarch64
before L11).

Resident memory: the pages a task touched stay resident after the
store, so a worker's footprint is the high-water mark of the largest
task it ran. The runtime bounds it for a worker that has nothing to do:
one that stayed parked for 50 ms and whose tasks left more than a
threshold (8 MiB) touched above its mark discards those pages
(`memory_map` at their exact address on brixOS, IF 8;
`madvise(MADV_DONTNEED)` on Linux). That
is one kernel entry and, on brixOS, an IPI to each processor that still
runs the process, **which the call waits for** (IF 8; SMART-RUNTIME
1.7). It is not done between tasks: the next task uses the same pages
again, and a discard there would cost every running worker its TLB. A
worker parked for a second ends; its mappings go to std's cache with
their pages given back (SMART-RUNTIME 2.5, 3.1).

""")

# --- IF 9.7
d.rep("""which the wrapper stores in the thread block before the call and clears
after it; only threads that are in such a wait are alerted
(SMART-RUNTIME 2.6). A deadline needs no timer thread: check points and
the wrapper compare the clock.""",
"""which the wrapper stores in the thread block before the call and clears
after it; only threads that are in such a wait are alerted
(SMART-RUNTIME 2.6). A cancel is delivered to a task once, and the waits
of its cleanup are plain waits (IF 5.1). On Linux the alert is a signal,
which can be lost just before the call: the thread that set the cancel
sends it again until the waiter has left its call. A deadline needs no
timer thread: check points and
the wrapper compare the clock.""")
d.save()
