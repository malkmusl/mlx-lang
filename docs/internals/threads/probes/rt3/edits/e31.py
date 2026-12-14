from ed import Doc
d = Doc('SMART-RUNTIME.md')

# (1) a wait is not begun over a pending event
d.rep("""stop stops it. The same is done where a thread **becomes** the event
thread with events queued (the event thread's `thread_exit`; `thread_set`,
what 10), and where a process that was stopped is killed.""",
"""stop stops it. **A wait is not begun over a pending event either**: the
event may have been queued while the thread was still on its way into the
call, so `memory_wait` on the event thread answers `interrupted` at once
when the process has an event it can take, the test `canGo` makes first
for every other wait; `deliver` then acts on it at the end of the same
entry. The same is done where a thread **becomes** the event
thread with events queued (the event thread's `thread_exit`; `thread_set`,
what 10), and where a process that was stopped is killed.""")

# (2) cleanup scope is a root
d.rep("""that code a wait is a plain wait: **a `kernel` or `sibling` wait of a
    told task is made, not refused**, and a scope it opens (a
    `parallel_for` in a `deinit`) is a *cleanup scope*, linked for the
    deadline but neither started cancelled nor marked by the walk. So""",
"""that code a wait is a plain wait: **a `kernel` or `sibling` wait of a
    told task is made, not refused**, and a scope it opens (a
    `parallel_for` in a `deinit`) is a root of its own: not linked into
    the tree, so neither started cancelled nor marked by a walk, and
    without the deadline that has passed. So""")

# (3) process-wide ticket
d.rep("""word; (2) stores a fresh **ticket** (a non-zero count of this thread's
    waits) into the block's `waitWord` and links the block into its
    scope's waiter list;""",
"""word; (2) stores a fresh **ticket** (the next value of a process-wide
    count, never 0: one atomic add, so that no two waits that are open at
    once share one, on whatever thread's block they stand) into the
    block's `waitWord` and links the block into its
    scope's waiter list;""")

# (5) the wake after the CAS
d.rep("""node ended, under its scope's word, before its mappings go to the
  cache** (3.1): a canceller reads the node under the same word and
  touches the park record only while the node is live, so a cancel never
  reaches a later thread that was started on the same mappings.""",
"""node ended, under its scope's word, before its mappings go to the
  cache** (3.1): a canceller reads the node under the same word and
  changes the park record's state only while the node is live, so a
  cancel never reaches a later thread that was started on the same
  mappings. (The wake that follows is made after the word is let go; at
  the worst it is a wake without a cause for that later thread, which
  every park takes.)""")

# (4) kept mappings: bound, leak check; (6) the count word
d.rep("""  KiB does it at every step. The heap keeps up to 32 sizes (exact page
  counts; a free knows only the length its caller gives, so a mapping
  can serve the same page count again and no other) with up to 8
  mappings each, 256 MiB of addresses at most, under a word of its own;
  an allocation of a kept size is no system call. Past a bound the
  oldest goes with a plain unmap, which is what every free costs today.
  A pool worker that stayed parked 50 ms (2.5) unmaps the kept mappings
  that were not used since, when few processors run the process.""",
"""  KiB does it at every step. The heap keeps up to 32 sizes (exact page
  counts; a free knows only the length its caller gives, so a mapping
  can serve the same page count again and no other) with up to 8
  mappings each, under a word of its own; an allocation of a kept size
  is no system call. The bound is 64 MiB of mappings, or 2 MiB a std
  thread the process has when that is more (`MLX_HEAP_KEEP`); they stay
  resident as far as they were touched. Past the bound the
  oldest goes with a plain unmap, which is what every free costs today.
  A pool worker that stayed parked 50 ms (2.5) unmaps the kept mappings
  that were not used since, when few processors run the process; a
  program with raw threads and no pool has the bound alone. Under
  `MLX_LEAK_CHECK=1` nothing is kept, so a leak run counts what it
  counts today.""")

d.rep("""- **Freed large mappings are kept, in a process with threads** (S1; the
  gate is 3.2's count, one load and a branch on the free of a large
  block, beside its system call).""",
"""- **Freed large mappings are kept, in a process with threads** (S1; the
  gate is the count of std threads ever started, a word of
  `std/bootstrap` that `std.thread` raises and the closure reads: one
  load and a branch on the free of a large block, beside its system
  call).""")
d.save()
