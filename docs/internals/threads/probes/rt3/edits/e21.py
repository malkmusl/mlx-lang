from ed import Doc
d = Doc('SMART-RUNTIME.md')

# --- 8.1
d.rep("""| flushes (K2) | kernel | one load of the processor's own flag where it takes the lock; T is empty, so everything is freed at once as today: no IPI, no wait; a kernel write to a copy-on-write page is prepared instead of faulting |""",
"""| flushes (K2) | kernel | one load of the processor's own flag where it takes the lock; T is empty, so everything is freed at once as today: no IPI, no wait, also for a drop in place; a kernel write to a copy-on-write page is prepared instead of faulting |
| fetch once (K2) | kernel | the arguments a call acts on are copied before they are checked: a few words a call, a path or argv once instead of twice; inside the 1% of the lock's cycles |
| an event brought to a word wait (K2) | kernel | one test of the event thread's wait where an event is sent; a single-threaded program has no word waits before S1, and after it only its lock waits, which never happen with one thread |
| an exact-address map inside one mapping (K2) | kernel | the region table is not cut; `memory_region` answers the whole mapping where it answered the piece |
| placed addresses handed out again (K2d) | kernel | nothing: only a process that has had a second thread |""")

d.rep("""| the heap's lock on native words (S1) | std | the uncontended path is the same compare-exchange; the contended one waits instead of spinning |
| `Once` for the 28 once flags, `Lock` for the 18 spin words | std | an acquire load (a plain `mov`) and the same `xchg`/`cmpxchg` uncontended: the code changes, by at most two instructions a pass |
| the tiny pages' keep rule (S1) | std/bootstrap | one load and a branch when a tiny page empties |""",
"""| the heap's lock on native words (S1) | std | the uncontended path is the same compare-exchange; the contended one waits instead of spinning (and is never reached with one thread) |
| the heap's large path off its lock; kept large mappings (S1) | std/bootstrap | a large block's allocation and free lose the lock and unlock and count with two atomic adds; a free reads the "threads ever started" count (one load and a branch, beside its unmap) and unmaps as today. The small path's instructions do not change |
| `pages.release` as one call (S1) | std/bootstrap | a tiny page given back is one kernel entry where it was two |
| `Once` for the once flags and `Lock` for the spin words outside the closure; the closure's own, on the seam | std | an acquire load (a plain `mov`) and the same `xchg`/`cmpxchg` uncontended: the code changes, by at most two instructions a pass |
| sql's recursive mutex asks who the thread is | std.sql | `std.thread.id()`: the identity lookup and a load, about ten instructions an `enter`, where brixOS answered the constant 1; on Linux a `gettid` system call less |
| the tiny pages' keep rule (S1) | std/bootstrap | one load and a branch when a tiny page empties |""")

d.rep("""| the heap's thread cache (S4) | std.heap | added only if the measures below stay within the budget; otherwise not at all |""",
"""| the heap's thread cache (S3) | std.mem | not on the plain `Allocator`'s path at all: behind `std.mem.shared`, which a single-threaded program reaches only if it asks for it (3.5) |""")

d.rep("""small fixed workload of 7.2, operation by operation: an allocation and its
free, a turn: no instruction more; a lock or once pass, a waiting system
call: at most two more.""",
"""small fixed workload of 7.2, operation by operation: an allocation and its
free in a small class, a turn: no instruction more; a large block's
allocation and free: at most two more beside their system calls; a lock
or once pass, a waiting system call: at most two more; a sql mutex
`enter`: the identity lookup (ten).""")

# --- 8.2
d.rep("""- **Per arena allocation**: unchanged (the `lock xadd` stays). The fill
  word is alone on its cache line.""",
"""- **Per arena allocation**: unchanged (the `lock xadd` stays). The fill
  word is alone on its cache line.
- **Per heap allocation** (3.5). Through the plain `Allocator`: the one
  heap lock, a compare-exchange uncontended; contended, a short look and
  then a `memory_wait` and a `memory_wake`, two kernel entries under the
  one lock, so task bodies that allocate there slow each other down with
  every worker. Through `std.mem.shared` (S3): the identity lookup and a
  pop or push on the thread's own list, about twenty instructions and no
  lock; one heap-lock pass for every 16 blocks or so (the refill). **A
  block above 32 KiB**: a `memory_map` when it is made and, in a
  single-threaded process, a `memory_unmap` when it is freed, as today.
  In a process with threads the mapping is kept (at most 256 MiB of
  them): a free and the next allocation of that size are a few
  instructions under the cache's word; only a free past the bound is an
  unmap, **an IPI to every processor that runs the process and that
  processor's whole TLB**.
- **Per item of a `parallel_*`**: one store (the arena's fill put back),
  beside the body.""")

d.rep("""- **A wide start**: N workers woken are N kernel entries and N IPIs under
  one lock; about a millisecond at 256 processors (2.4).""",
"""- **A wide start**: N workers woken are N kernel entries and N IPIs under
  one lock; about a millisecond at 256 processors (2.4).
- **Per kernel entry, with threads that wait in the kernel.** A thread
  in a word wait costs nothing. A thread in a polled wait (a Safe Thread
  in a read, an accept, a `wait`: `canGo`, up to 64 items for handles)
  is polled by every pass until K2c, that is by every kernel entry of
  every program while nothing waits to run (`noteQuiet`); from K2c only
  by a pass after something pollable changed (a pipe written, a packet,
  a key) and by the first processor's tick; with K5's wake lists by
  nobody. 200 Safe Threads in reads are 200 polls for each such change
  until then.""")

d.rep("""- **Per flush** (1.7): an unmap of anonymous memory in a threaded process
  is one IPI to each processor that runs it, waited for by nobody; a
  discard, an object's unmap, a copy-on-write break or a branch also
  holds its caller for the round trip (without the lock); a kernel write
  to a copy-on-write page of a threaded process holds the lock for it.
  **Every answer is that processor's whole TLB** (no PCID, no ranges).""",
"""- **Per flush** (1.7): an unmap of anonymous memory in a threaded process
  is one IPI to each processor that runs it, waited for by nobody; a
  drop in place (a discard, an exact-address map over mapped pages, the
  break lowered), an object's unmap, a copy-on-write break or a branch
  also holds its caller for the round trip (without the lock); a kernel
  write
  to a copy-on-write page of a threaded process holds the lock for it.
  **Every answer is that processor's whole TLB** (no PCID, no ranges).
  The IPIs are written one a processor, after the lock is released: 255
  writes at 256 processors, about 50 µs of the changing processor.""")

d.rep("""`too_many`); at least 16,384 regions a process; 4,096 memory objects; 64
  handles a process until K6; 112 TiB of placed addresses in a process's
  life until K6.""",
"""`too_many`); at least 16,384 regions a process; 4,096 memory objects; 64
  handles a process until K6; 112 TiB of placed addresses in a
  single-threaded process's life (today's bound, kept); a threaded
  process has the same until K2d and none after. Before K2d a program
  whose large blocks do not fit the heap's cache uses addresses at the
  rate it maps: at the worst 64 workers at a megabyte a thousand times a
  second each end the process's mappings in 30 minutes (1.8).""")

d.rep("""- **Per `kernel` wait in a task**: the wrapper of 2.6 in user space; two
  adds on the pool word before K4, none after.""",
"""- **Per `kernel` wait in a task**: the wrapper of 2.6 in user space; two
  adds on the pool word before K4, none after.
- **Per cancel**: a walk of the scope's subtree and an alert for each
  task in a kernel wait. On Linux the cancelling thread stays until those
  waits have ended: a signal each and, where one was lost, 10 ms.""")

# --- 8.3 rows
d.rep("""| cooperative cancellation with cleanup | 2.6: it reaches nested scopes, Safe Threads and kernel waits |""",
"""| cooperative cancellation with cleanup | 2.6: it reaches nested scopes, Safe Threads and kernel waits, and it is delivered to a task once, so the cleanup that follows can write, flush and send. Not bounded for a task that waits for ever in its cleanup (a Safe Thread: `stopMs`) |""")

d.rep("""| **dynamic worker pools** | workers start on demand, spares cover blocked ones, a worker retires after a second parked and gives pages back before; the kernel's budget bounds all pools together (2.5). The budget and the kernel's own counting come with K4; before it a pool bounds itself |""",
"""| **dynamic worker pools** | workers start on demand, spares cover blocked ones whether the work came before or after they blocked, a worker retires after a second parked and gives pages back before; no queued task is left without a thread while one can be had (2.3); the kernel's budget bounds all pools together (2.5). The budget and the kernel's own counting come with K4; before it a pool bounds itself. With no thread to be had a pool is serial and correct, with the same arena use |""")

d.rep("""K5 gives a frame from the faulting processor's domain; the heap's thread cache (S4) then keeps a thread's blocks on its domain as well |""",
"""K5 gives a frame from the faulting processor's domain; the heap's thread cache (S3, behind `std.mem.shared`) then keeps a thread's blocks on its domain as well |""")

d.rep("""| Raw Threads: scheduling, affinity, TLS, shared memory | 4.1 (`spawnRaw`, `unsafe`), call 94 (priority, affinity, energy, domain), `threadlocal` (IF 9.1) |""",
"""| Raw Threads: scheduling, affinity, TLS, shared memory; for drivers, system programs and C/C++ | 4.1 (`spawnRaw`, `unsafe`), call 94 (priority, affinity, energy, domain), `threadlocal` (IF 9.1); for C and C++ mlxlibc's pthreads on the same calls (4.4), a step of their own (X0) right after the kernel's |""")
d.save()
