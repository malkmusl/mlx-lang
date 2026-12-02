from ed import Doc
r = Doc('SMART-RUNTIME.md')
r.rep("""  `mmapAt` looks through first. The rule of 1.7 holds: a range enters the
  list only when no translation of it can survive.""",
"""  `mmapAt` looks through first. The rule of 1.7 holds: a range enters the
  list only when no translation of it can survive. A part unmapped out
  of a placed mapping (the hole below a stack, IF 9.1) is not handed out
  while the rest is mapped.""")
r.save()

d = Doc('SMART-INTERFACE.md')

d.rep("""| | K2 | kernel | K1 | one space on several processors: flushes without a timeout, the kernel's own accesses included (SMART-RUNTIME 1.7); the fault fix; calls 86-92; native ids; regions and memory objects in single frames; the bound on placed addresses; the waiting discard; decided-once waits. The handle table does not change (K6) |""",
"""| | K2 | kernel | K1 | one space on several processors: flushes without a timeout, the kernel's own accesses included; **the kernel fetches what it acts on once**; calls that drop pages in place hold their caller (SMART-RUNTIME 1.7); the fault fix; calls 86-92; native ids; **an event brought to its thread in a word wait** (1.3); regions and memory objects in single frames; the bound on placed addresses; decided-once waits. The handle table does not change (K6) |""")

d.rep("""| | K2c | kernel | K1 | scheduler passes that no longer go over every thread: ready and to-tell counts, the polled waits on a list, a deadline heap (SMART-RUNTIME 1.6). Nothing waits for it but measurements of pools at many processors |""",
"""| | K2c | kernel | K1 | scheduler passes that no longer go over every thread: ready and to-tell counts, the polled waits on a list that is walked only after something pollable changed, a deadline heap (SMART-RUNTIME 1.6). Nothing waits for it but measurements of pools at many processors |
| | K2d | kernel | K2 | placed addresses handed out again, in a process that has had a second thread (SMART-RUNTIME 1.8). Nothing waits for it but pools measured wide; a single-threaded process is placed as today |""")

d.rep("""| | S1 | std | K2, C0 | the wait seam; untyped `std.sync` (the word layer, `Lock`, `Once.callFn`, the parking lot); **`std.thread.spawnRaw` on call 86, each thread on its own arena** (IF 9.1, 9.2: the 64 KiB hole, the kept pairs of ended threads, the thread's own first touch), `RawThread`; the thread block, the registry, identity (IF 9.3); the closure's hook; the closure's globals made safe and wrapped in `unsafe`; the tiny pages kept in a process with threads; the user clock |""",
"""| | S1 | std | K2, C0 | the wait seam; **the closure's own lock and once code on it** (no new builtin in a closure module); untyped `std.sync` outside the closure (the word layer, `Lock`, `Once.callFn`, the parking lot); **`std.thread.spawnRaw` on call 86, each thread on its own arena** (IF 9.1, 9.2: the 64 KiB hole, the kept pairs of ended threads, the thread's own first touch), `RawThread`; the thread block, the registry, identity (IF 9.3); the closure's hook; the closure's 86 globals: 69 made safe and wrapped in `unsafe`, 17 left to their thread (SMART-RUNTIME 5.2); the tiny pages and the heap's large mappings kept in a process with threads (3.4, 3.5); the user clock |
| | X0 | mlxlibc | K2 (K3 for its PI mutexes and its requeue) | **raw threads for C and C++**: mlxlibc's pthreads on call 86 and the word calls (SMART-RUNTIME 4.4). Not the kernel's Linux layer |""")

d.rep("""| | S2 | std | S1, K3, L4 | typed `std.sync` (IF 5.3), `Region`, the run-time checks of IF 7 |""",
"""| | S2 | std | S1, K3, L4 | typed `std.sync` (IF 5.3), `Region`, `std.mem.shared`, the `blocking(K)` marks, std's self-synchronized globals declared `@shared`, the run-time checks of IF 7 |""")

d.rep("""task, each, thread and scope blocks; table T1; the capture table; E7015; the regime gate (W6002 and W7005 as errors, the tag check); `std/src/task.mlx` with the API of IF 5.1 and a **serial** implementation of tasks (`Scope.thread` on S1's raw layer);""",
"""task, each, thread and scope blocks; table T1; the capture table; E7015; the regime gate (W6002 and W7005 as errors, the tag check); `std/src/task.mlx` with the API of IF 5.1 and a **serial** implementation of tasks, **each run at its spawn** (IF 5.1; `Scope.thread` on S1's raw layer);""")

d.rep("""| | S3 | std | S2, L6, **L7**, L8, K3 | the pool behind the same API: workers, deques, join that helps, cancellation, `parallel_*`, Safe Threads on the parking lot and alerts, `std.thread.Turns`; h264, h265 and the splash crews ported |""",
"""| | S3 | std | S2, L6, **L7**, L8, K3 | the pool behind the same API: workers and their park protocol, deques, join that helps, cancellation delivered once, `parallel_*` with the reset a run, Safe Threads on the parking lot and alerts, `std.thread.Turns`, the heap's cache a thread behind `std.mem.shared`; h264, h265 and the splash crews ported |""")

d.rep("""| **E. Linux compatibility** | X1 | kernel, mlxlibc | K3, K4 | the kernel's Linux layer as an adapter (clone, futex, compatibility ids, per-thread signals), `shared` word keys; mlxlibc's pthreads on call 86 |""",
"""| **E. Linux compatibility** | X1 | kernel | K3, K4 | the kernel's Linux layer as an adapter (clone, futex, its tids, per-thread signals), `shared` word keys |""")

d.rep("""| | O2, K5, K6, S5 | | later | the switch ring; the word calls off the big lock, frames by domain, PCID; the descriptor table in frames (with the user-space handle decoders) and placed addresses handed out again; contained traps (the owner's decision) |""",
"""| | O2, K5, K6, S5 | | later | the switch ring; K5: wake lists on the objects first (a kernel wait made ready where its object changes), then the word calls off the big lock, frames by domain, PCID, one IPI for a wide flush; K6: the descriptor table in frames (with the user-space handle decoders); contained traps (the owner's decision) |""")

d.rep("""After **K2 + C0 + S1** brixOS has native kernel threads, raw threads on
them and an arena per thread, with none of L0, L1, L3 and later (and
without K2b, K2c and K3). After
**L2** they have thread-local variables. The ownership rules (L0-L4) can
still be in work then.""",
"""After **K2 + C0 + S1** brixOS has native kernel threads, raw threads on
them and an arena per thread, with none of L0, L1, L3 and later (and
without K2b, K2c, K2d and K3). **X0** gives C and C++ their threads on
the same calls right after K2. After
**L2** they have thread-local variables. The ownership rules (L0-L4) can
still be in work then. Nothing safe runs concurrently before the rule
that forbids its races: Safe Threads exist from L6 under strict R5, and
the pool waits for L7.""")
d.save()
