from ed import Doc
d = Doc('SMART-RUNTIME.md')

d.rep("""- **Growing.** A worker is started when work is pushed and none is idle,
  up to the target; a **spare** when workers block (below); headroom for
  interactive work; a pinned worker for a hard affinity.""",
"""- **Growing.** A worker is started by a push that finds none searching
  and none parked while `active - blocked` is below the target (2.3, step
  b): that covers the first worker, one more for each push while the pool
  is below its target, and a **spare** for each worker that waits in the
  kernel, whether the work came before the wait or after it. Beyond
  that: headroom for interactive work; a pinned worker for a hard
  affinity.""")

d.rep("""  so the waiting discard (1.7) interrupts few. After **1 s** parked
  (`Config.retireMs`) it **retires**: it leaves the registry, gives its
  chunks back, and ends; its mappings go to std's cache (3.1) with their
  pages discarded.""",
"""  so the waiting discard (1.7) interrupts few. After **1 s** parked
  (`Config.retireMs`) it **retires** (2.3: the parked stack's word
  decides between that and a wake): it leaves the registry, gives its
  chunks and its heap cache back, and ends; its mappings go to std's
  cache (3.1) with their pages discarded.""")

d.rep("""to its last one's retirement. A grant of 0 is the inline mode of 2.3:
  correct, serial. **Before K4** (S3 alone) a pool bounds itself: all its""",
"""to its last one's retirement. A grant of 0 is the inline mode of 2.3:
  every task at its spawn, every each body on the caller with its reset
  a run, so the program is correct and serial and takes no more arena
  than with workers. **Before K4** (S3 alone) a pool bounds itself: all its""")

d.block("- **Who acts when workers block.** The pool word (in the pool block) is a", "- **With K4 the kernel counts instead** (call 101):",
"""- **Who acts when workers block.** The pool word (in the pool block) is a
  u64 of four u16: `active` (workers that are neither parked nor
  retired), `blocked` (workers inside a `kernel` wait), `target`, `flags`
  (WORK: a push set it; a worker clears it in step 1 of its park, before
  its second look, so a set bit can be stale and a clear one cannot hide
  a task). Only **`kernel` waits** count: a lock's wait, a
  join's park and an idle park do not, or 255 workers behind one mutex
  would start spares up to the grant. Two threads make the same test,
  `active - blocked < target`, each at the moment it changes what the
  test reads: **the thread that is about to block** (std's wrapper, 2.6,
  raises `blocked` before the call and lowers it after; when the raise
  leaves too few while WORK is set, it wakes a parked worker or starts a
  spare before it blocks), and **the thread that pushes** (2.3, step b).
  Round 2 had the first only, so a task pushed after the workers had
  blocked found no spare. No running thread is needed to notice either
  way. **What is not covered:** a pool at its bound (or its grant) whose
  workers all wait in the kernel starts nothing; a task pushed then runs
  inline when its pusher finds nobody running, and one queued before
  waits for the first worker to return. Its wait ends when the call
  does, unless the other end of that call is the queued task itself
  (a `kernel` wait whose other end is this program: SMART-LANG O4).
""")

d.rep("""  kernel adds one to the block's spare word and wakes a waiter of it. The
  kernel cannot start a thread, so std keeps **one spare parked ahead** on
  that word while the pool has work and its grant has room: a spare parks
  with the value it read (a bump meanwhile makes the park return at once),
  and a woken spare's first act is to start the next one. std's wrappers
  then leave the counting to the kernel, so nothing is counted twice and
  nothing is stranded for want of a parked spare.""",
"""  kernel adds one to the block's spare word (the kernel alone writes it,
  1.2) and wakes a waiter of it. The
  kernel cannot start a thread, so std keeps **one spare parked ahead** on
  that word while the pool has work and its grant has room: a spare parks
  with the value it read (a bump meanwhile makes the park return at once),
  and a woken spare's first act is to start the next one. std's wrappers
  then leave the counting to the kernel, and a push reads `kernel
  blocked` for its test, so nothing is counted twice and
  nothing is stranded for want of a parked spare.""")
d.save()
