from ed import Doc
d = Doc('SMART-RUNTIME.md')

# --- 1.6
d.rep("""2. **K2c** (needs K1 only; before pools are measured at many processors):
   kept where a brief changes: `readyCount`; `toTell` (running threads
   with an event to take); a **list of the threads in polled waits**
   (those `canGo` polls: a terminal, a pipe, a socket, handles, a child);
   a min-heap of the blocked threads' deadlines. Then `runnableBeyond`
   (`scheduler.mlx:490`) answers from `readyCount` when it is above
   `coming` and else looks at the polled list alone; `nearestDeadline`
   (`:507`) is the heap's top; `noteQuiet` (`:554`), which runs after
   every kernel entry while nothing waits, reads the two counts, the
   heap's top and the polled list. A pool's parked workers are word
   waits, which nobody polls: with 2,000 of them a kernel entry looks at
   none.""",
"""2. **K2c** (needs K1 only; before pools are measured at many processors):
   kept where a brief changes: `readyCount`; `toTell` (running threads
   with an event to take; a thread in a word wait never is one, 1.3); a
   **list of the threads in polled waits**
   (those `canGo` polls: a terminal, a pipe, a socket, handles, a child);
   a min-heap of the blocked threads' deadlines. Then `runnableBeyond`
   (`scheduler.mlx:490`) answers from `readyCount` when it is above
   `coming` and else looks at the polled list alone; `nearestDeadline`
   (`:507`) is the heap's top; `noteQuiet` (`:554`), which runs after
   every kernel entry while nothing waits, reads the two counts, the
   heap's top and the polled list. A pool's parked workers are word
   waits, which nobody polls: with 2,000 of them a kernel entry looks at
   none.
   **The polled list is walked only after something pollable changed.**
   A Safe Thread that waits in a read, an accept or a `wait` is on that
   list, and polling it (`canGo`; up to 64 items for handles) on every
   kernel entry of every program is the cost the critic's F10 names. So
   the kernel keeps one **change count**, bumped wherever a state `canGo`
   reads changes (a pipe's or a socket's bytes and ends, a channel's
   queue, the terminal's and the devices' input, a timer, a child's
   state, an event queued; the pipe and socket tables keep such counts
   already for `poll`, `scheduler.mlx:403`), and a pass walks the list
   only when the count moved since its last walk; the first processor's
   tick walks it in any case, so a bump that was forgotten costs 10 ms,
   not a hang. A kernel entry that changed nothing pollable (a word wait
   or wake, a mapping, a clock read) then reads two counts and the
   heap's top. What remains, one walk of the list a change, is K5's.""")

d.rep("""5. **K5**, later and independent: word buckets and run queues with spin
   locks of their own so that `memory_wait`, `memory_wake`, `thread_yield`
   and `thread_exit` leave the big lock; per-processor queues with
   kernel-side stealing; **frames by domain** (first touch from the
   faulting processor's domain in `Process.fault`); PCID and flushes of a
   range.""",
"""5. **K5**, later and independent, its first part first: **wake lists on
   the objects** (a pipe, a socket, a channel, a timer, a handle's
   states): a thread that waits for one is linked into its list and made
   ready where the object changes, as a word wait is, and the polled list
   is left with the devices. Then: word buckets and run queues with spin
   locks of their own so that `memory_wait`, `memory_wake`, `thread_yield`
   and `thread_exit` leave the big lock; per-processor queues with
   kernel-side stealing; **frames by domain** (first touch from the
   faulting processor's domain in `Process.fault`); PCID and flushes of a
   range; one IPI for a flush that goes to most processors (below).""")

# --- 1.7 state: loaded
d.rep("""- `Process.loaded: processors.Mask`: the processors whose CR3 is this
  space. Set and cleared where a processor loads another space
  (`switchTo`, `scheduler.mlx:641, 661`; `releaseMemory`,
  `process.mlx:376`); an idle processor is on the boot tables and in no
  process's set. With no PCID a CR3 write drops every
  user translation, so the bit means exactly "may hold translations of
  this space".""",
"""- `Process.loaded: processors.Mask`: the processors whose CR3 is this
  space. **It is kept by the one function that writes CR3.**
  `Space.activate` (`memory.mlx:391-396`) takes the set of the space it
  loads (none for the boot tables); each processor remembers whose set
  it is in, and a load takes the processor out of that one and puts it
  into the new one. The argument is not optional, so none of the six
  callers can forget it: `switchTo` (`scheduler.mlx:641, 661`), a
  branch's return to the parent (`:181`), `releaseMemory`
  (`process.mlx:376`), a replace's new space (`:809`), and a spawn, which
  loads the child's space on the caller's processor and comes back
  (`native/processes.mlx:207`: for that stretch the caller's processor is
  in the child's set and not in its own process's, which is right, since
  both loads drop its translations). `forgetActive` (`memory.mlx:366`)
  only makes the next load write CR3 and leaves the sets alone. An idle
  processor is on the boot tables and in no
  process's set. With no PCID a CR3 write drops every
  user translation, so the bit means exactly "may hold translations of
  this space".""")

d.rep("""4. the item {N, T, ...} is noted; `flushWanted` is set for each processor
   in T and each is sent `Vector.FLUSH`.""",
"""4. the item {N, T, ...} is noted and `flushWanted` is set for each
   processor in T. Each is sent `Vector.FLUSH`, **after the lock is
   released**: at the end of `brix_trap`, where this processor waits for
   the item anyway when its thread is held (below). The item notes that
   the interrupts went; a completion in place (below), which cannot wait
   for that, sends what is missing. So the lock is not held for one
   interrupt-command write a processor (255 at 256 processors, about a
   fifth of a microsecond each in x2APIC mode and more through the
   register window, `smp.mlx:491-501`). One write with the APIC's
   "all but self" shorthand would also wake every idle processor out of
   its halt, and an idle processor takes the lock and makes a pass when
   it wakes (`scheduler.mlx:669-675`); the shorthand comes with an idle
   loop that goes back to its halt without the lock, in K5.""")

# --- 1.7 the table of changes
d.block("Which changes hold which thread:", "(A copy-on-write page whose frame nobody else holds becomes writable in",
"""Which changes hold which thread. **One rule decides the first four
rows: a call after which the program may use an address as fresh does not
return while an older translation of that address can survive.** The
program may do so when the call left the address usable, or made it
usable again; round 2 had a flag for one such call and missed two.

| Change | Held until the item is complete | Why |
|---|---|---|
| `memory_unmap` of anonymous memory, `thread_exit`'s range | the frames only; the caller goes on at once | the addresses are not usable after the call, the kernel places no other mapping there before the item is complete (1.8), and every call that could make them usable again is in the next row |
| a call that would make addresses usable again whose pages have an incomplete item: `memory_map` at an exact address (flag 1, with or without 2), **the break raised** | the caller, **before** the call does anything: its frame goes back to the SYSCALL and the call is made again after the wait | a new translation of those pages |
| **a call that drops present pages and leaves their addresses usable**: `memory_map` with flag 1 over mapped pages (with flag 2 it answers `exists` and drops nothing), from the native call, mlxlibc's `mmap(MAP_FIXED)` and `madvise(MADV_DONTNEED)`, and the kernel's Linux layer alike | the caller, after the call (its result is in rax) | the program goes on using the same addresses: with a stale writable translation another thread's write to a page that was handed out again would land in the old frame and be lost. This **is** the discard: IF 8 has no flag for it any more |
| **the break lowered** | the caller, after the call | the break is raised again by a call that maps nothing; a foreign allocator trims and grows its top this way |
| `memory_unmap` of a **memory object's** mapping | the caller, after the call | the pages live on in another process (3.3: a region sent away) |
| a **copy-on-write break** by a thread's write | the faulting thread; its instruction runs again after the wait | nobody writes the new frame while a stale read-only translation still shows the old one |
| **a fault on a page with an incomplete item** (a held entry of a drop; a write to a page whose break or narrowing is pending) | the faulting thread, the same way | the rule |
| **process_branch** (the parent's pages narrowed, one item over the whole space) | the caller, after the call; the child is made ready with the same wait | a stale writable translation would let a parent thread write a frame the child shares |

An exact-address map that lies inside one anonymous mapping leaves the
region table as it is: the same addresses are mapped before and after,
and only the pages go (today `removeRange` cuts the mapping in three and
`mmapAt` adds the middle again, `process.mlx:568-571`; a discard a tiny
page or a worker's arena would otherwise cost two regions each time, and
`memory_region` would stop answering the arena for an address in it).
std's `pages.release` on brixOS becomes that one call
(`pages.brixos.mlx:27-30`: an unmap and a map today).

""")

d.save()
