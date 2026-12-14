from ed import Doc
d = Doc('SMART-RUNTIME.md')

d.block("### 3.4 `std.sync`", "---\n\n## 4. Raw Threads, the Linux paths, mlxlibc",
"""### 3.4 `std.sync`

The types are IF 5.3. How they are built:

- **The seam** (S1), in the closure, in today's syntax:
  `std/bootstrap/os/wait.mlx` and `wait.brixos.mlx` (THREADS.md 6.5):
  `memory_wait`/`memory_wake`/`thread_yield` on brixOS, futex
  (`std/bootstrap/os/linux/thread.mlx:47-60`) on Linux.
  `pages.sleepOn`/`wakeOne`/`yield` (`pages.brixos.mlx:39-41`, empty
  today) delegate to it. A word wait of std never asks to
  be alertable (1.3) and loops on `interrupted`.
- **The closure keeps lock and once code of its own.** The heap, the tiny
  pages, the debug allocator and diagnostics are in the compiler's
  closure (`codemap.layers:6-18`) and each has its lock already: 0 free,
  1 held, 2 held with waiters, a compare-exchange, else an exchange to 2
  and a sleep (`general_purpose_allocator.mlx:100-115`,
  `tinypage_allocator.mlx:140-156`, `debug_allocator.mlx:142-158`,
  `diagnostics.mlx:455-471`). They stay as they are, waiting through
  the seam (the heap's stops calling Linux's futex directly); the
  closure's once flags stay a state word with a compare-exchange
  (`heap.mlx:69-86` is the pattern; a loser waits through the seam). In
  a process with threads the heap's lock first looks at its word a few
  dozen times before it sleeps: plain loads in a counted loop, **no
  `@pause()`**, which is a C0 builtin and may not appear in a closure
  module for two compiler generations (IF 1, IF 3;
  `tools/check_bootstrap.sh` would fail). Round 2 sent these modules to
  `std.sync.Lock`, which they cannot import or contain.
- **The word layer for everything else** (S1): `std.sync.wait`, `wake`,
  `move` (`unsafe fn`, `blocking(raw)` from L1) over the seam.
- **Untyped** (S1), outside the closure only: `Lock` (0 free, 1 held, 2
  held with waiters; spins about 100 `@pause()` turns, then waits),
  `Once` (`callFn` until L5), the parking lot of 2.6.
- **Typed** (S2, after L4): `Mutex(T, level)`/`Guard`/`TryGuard`, `RwLock`,
  `Latch`, `Event`, `Semaphore`, `Atomic`, `AtomicOwner`, `Frozen`,
  `FrozenSlice`, `Shared`, `Lazy`, `Region`, `FrozenRegion`,
  `Channel(T)`; and `Condition`, whose `wait` is a `sibling` wait on the
  parking lot (so it is cancellable and has one code path on both
  systems; `signal` grants the first waiter, `broadcast` each of them).
- **`PiMutex`** and a word-based condition for raw and real-time threads
  (the `owner` flag, hand-over on release, `memory_move` for a broadcast
  without a herd, K3); not cancellation points, outside the safe API.
- **The tiny pages** (`tinypage_allocator.mlx:328-333`) release an emptied
  page under their lock once 64 are kept, and a release on brixOS is a
  drop in place (`pages.release`: one exact-address map, 1.7), which
  waits for every processor that
  runs the process, under that lock. So in a process in which a std
  thread was ever started (3.2's count; one load on the path of an emptied
  page) up to 4,096 emptied pages are kept (16 MiB) before one is
  released; a single-threaded process releases as today.

### 3.5 The heap under threads

One process heap serves every thread (`std.heap`, the general-purpose
allocator of `std/bootstrap`, over the page allocator). What threads do
to it, and what S1 and S3 change, without a new instruction on a
single-threaded program's allocation:

- **The lock stays one for all classes**, on the plain `Allocator`. It
  is the closure's own lock (3.4): uncontended one compare-exchange, as
  today; contended, a short look and then a `memory_wait` and the
  holder's `memory_wake`, each a kernel entry under the one lock. A
  critical section is about twenty instructions.
- **The large path takes no heap lock** (S1). A block above 32 KiB is a
  mapping of its own (`general_purpose_allocator.mlx:149-173`), and today
  the heap's lock is held across the `memory_map` and the `memory_unmap`
  (`:176-191, 224-238`), so one thread's large block stops every other
  thread's small ones for a kernel entry. The class test comes before the
  lock; the large path's two counters (`liveBytes`, `largeCount`) become
  atomic adds. The small path's instructions do not change; the large
  path loses its lock and unlock.
- **Freed large mappings are kept, in a process with threads** (S1; the
  gate is 3.2's count, one load and a branch on the free of a large
  block, beside its system call). Without this every free of a block
  above 32 KiB is an unmap: in a threaded process an IPI to each
  processor that runs it and that processor's whole TLB (1.7), and
  addresses the kernel hands out once (1.8); a list that grows past 32
  KiB does it at every step. The heap keeps up to 32 sizes (exact page
  counts; a free knows only the length its caller gives, so a mapping
  can serve the same page count again and no other) with up to 8
  mappings each, 256 MiB of addresses at most, under a word of its own;
  an allocation of a kept size is no system call. Past a bound the
  oldest goes with a plain unmap, which is what every free costs today.
  A pool worker that stayed parked 50 ms (2.5) unmaps the kept mappings
  that were not used since, when few processors run the process. It is
  the heap that keeps them, not the page allocator: the page allocator's
  blocks come zeroed (`tinypage_allocator.mlx:16`), and a kept mapping
  is handed out as its last user left it, which is what a heap block
  from a free list always was; debug runs poison it. Mappings of 256 MiB
  and more (reservations, `page_allocator.mlx:36-39`) are never kept.
- **A cache a thread, behind `std.mem.shared`** (S3). `SharedAllocator`
  is what code written for threads takes (`Box`, `owned.List`,
  `Channel`, `Shared`, `Frozen`: IF 5.3); its `alloc` and `free` go
  through the calling thread's block (3.2): a short stack of free blocks
  for each of the heap's 22 classes (at most 32 blocks or 64 KiB a
  class), popped and pushed with no lock, refilled and emptied half at a
  time under the heap's lock. The blocks are the heap's own, so one
  allocated on a thread is freed on any other, through either allocator.
  A thread's cache goes back when the thread ends and when a worker has
  been parked 50 ms. A foreign thread takes the locked path. Today's
  containers take an `Allocator`: **`std.mem.shared.allocator()`** gives
  the same path as a plain `Allocator`, whose context is LOCAL (it
  cannot be captured or sent; a task makes its own), so an `ArrayList`
  in a task body can use the cache.
- **The plain `Allocator` of `std.heap` does not get the cache.** A
  cache there is reached through the closure's hook: a load and a branch
  on every allocation of every program, which 8.1's budget ("an
  allocation and its free: no instruction more") forbids, and round 2
  left it at that, with task bodies that get slower with every worker.
  Now the budget stands and the cache exists, on the path that only
  thread-aware code takes. What the owner loses: a task body that takes
  `std.heap`'s plain allocator contends on one lock; `mlx-codemap tasks`
  shows the heap's lock among the lock sites (6.1), and the fix is one
  word at the call (`std.mem.shared.allocator()`).

What it costs is in 8.2 ("per heap allocation").

""")
d.save()
