from ed import Doc
d = Doc('SMART-RUNTIME.md')

d.rep("it wakes (`scheduler.mlx:669-675`); the shorthand", "it wakes (`scheduler.mlx:670-672`); the shorthand")

d.rep("""So the kernel's write of an exit word, or of a call's result, is seen by
every thread that reads the word afterwards, and `memory_wait` compares
the word the program would read.""",
"""So the kernel's write of an exit word, or of a call's result, is seen by
every thread that reads the word afterwards, and `memory_wait` compares
the word the program would read.

**What the kernel reads: fetch once.** The above makes the kernel's
*translations* fresh. The *bytes* are another matter: the kernel lock does
not stop a second thread of the calling process, in user mode on another
processor, from writing a buffer while a call reads it. Today some calls
read an argument twice, once to check and once to use (0): a spawn checks
each handle of its list and unwraps the descriptor at a second reading
(`native/processes.mlx:171, 200-201`: a 0 written between the two is a
failed check in the kernel, `stop()`, for every program); `buildStack`
measures argv and envp and copies them at a second reading
(`process.mlx:678-707`: a string made longer overruns what was counted, a
pointer changed faults outside every region); the Linux layer resolves a
path in place after `prepareString` found its end (`filecalls.mlx:294-310`).
Two processes that share a memory object could do this since K0; a second
thread puts it in reach of any racy program. K2's rule, beside the write
flag:

- **A value the kernel acts on is read from the program's memory once.**
  A handle, a count, a length, a flag, an address, a record's fields, the
  bytes of a path or a name: each is copied into a local or into the
  processor's kernel arena (4 MiB, emptied at every entry from user mode,
  `trap.mlx:89-97`), and every check and every use is of the copy. A
  string is copied up to its bound (a page) and ended by the kernel; argv
  and envp are copied whole (at most 256 strings of a page each,
  `process.mlx:81`) before the new space is built.
- **No `.?`, no index and no loop bound on a value read from the
  program's memory a second time.** After the copy there is no second
  reading.
- **Payload is exempt**: the bytes a call only moves (a read's, a
  write's, a send's or a receive's buffer) go once to or from where they
  belong and are never looked at; a thread that writes them meanwhile
  gets what it asked for, some mix.
- What the kernel *writes* (results, records) needs nothing more: the
  pages cannot go during the call, since every change of the space needs
  the lock, and `prepare` made them writable.

With this the kernel takes no fault of its own on a program's memory,
whatever the program's threads do: `fetchtwice.mlx` gets `invalid_handle`
or a child, never a stopped kernel. The audit list is `mlx-codemap
callers Process.prepare` (101 sites in 14 files, 54 of them in the Linux
layer) with the `Bytes.pointer(<address>)` reads behind each, and
`Process.prepareString`'s 7; first the launch's handle list,
`Process.strings` and `buildStack`, `startOf`'s role records, and the
Linux layer's paths. `threadtest` has a case a call family with a thread
that flips the buffer (7.2). For a single-threaded program the copies are
a few words a call; 7.2's measure (cycles in the lock a system call)
covers them.""")

d.rep("""**What it costs.** A single-threaded process: nothing but the load in
`take`. In a threaded process an unmap of anonymous memory is one IPI to
each processor that runs it, waited for by nobody; a discard, an object's
unmap, a copy-on-write break or a branch costs the calling thread one
round trip beside that, without the lock; a kernel write to a
copy-on-write page costs the round trip under the lock. Every answer is a
whole TLB lost on that processor (no PCID, no ranges: K5). std keeps all of
these rare: a scope maps nothing (2.3), a thread's mappings are kept
(3.1), emptied tiny pages are kept in a process with threads (3.4), a
worker discards only after it stayed parked (2.5).""",
"""**What it costs.** A single-threaded process: nothing but the load in
`take`. In a threaded process an unmap of anonymous memory is one IPI to
each processor that runs it, waited for by nobody; a drop in place (a
discard, the break lowered), an object's
unmap, a copy-on-write break or a branch costs the calling thread one
round trip beside that, without the lock; a kernel write to a
copy-on-write page costs the round trip under the lock. Every answer is a
whole TLB lost on that processor (no PCID, no ranges: K5). std keeps all of
these rare: a scope maps nothing (2.3), a thread's mappings are kept
(3.1), emptied tiny pages are kept in a process with threads (3.4), a
worker discards only after it stayed parked (2.5), and **the heap keeps
its large blocks' mappings** (3.5): without that, every free of a block
above 32 KiB in a threaded process would be an unmap, an IPI to each
processor that runs it, and round 2's "rare" was not true of them.""")

# --- 1.8 addresses
d.block("- **Addresses.** `mmapAt`, `reserve` and `mapShared`", "- **Handles** stay as they are in K2",
"""- **Addresses.** `mmapAt`, `reserve` and `mapShared` (`process.mlx:570,
  581, 600`) give every mapping the next address and none twice, with no
  bound: after 112 TiB the mappings run into the start stack. K2 makes
  them answer `no_memory` there. std's threads no longer use addresses up
  (3.1), and std's heap keeps its large blocks' mappings in a process
  with threads (3.5). What remains is a program that maps and unmaps
  more than those caches hold: one thread at 1 GiB a second has 31
  hours, but **64 workers that each map and unmap a megabyte a thousand
  times a second have 30 minutes**, after which every mapping call of
  the process answers `no_memory` for good. So ranges are handed out
  again in a step of its own, **K2d** (it needs K2's items and nothing
  else; before S3 is measured at many processors): a whole mapping the
  kernel placed, unmapped, with its item complete, goes to a sorted list
  of free ranges (the same two-level table, neighbours joined) that
  `mmapAt` looks through first. The rule of 1.7 holds: a range enters the
  list only when no translation of it can survive. **K2d applies to a
  process from its second thread on** (a flag the first `thread_create`
  sets): a single-threaded process is placed exactly as today, and a use
  after an unmap still faults there instead of meeting another mapping.
  It keeps today's bound of 112 TiB in its life.
""")
d.save()
