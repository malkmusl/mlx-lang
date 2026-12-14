from ed import Doc
d = Doc('SMART-RUNTIME.md')

d.block("| **K2** | one space on several processors (1.7):", "| **K2b** |",
"""| **K2** | one space on several processors (1.7): loaded sets kept by the function that writes CR3, the epoch, `Vector.FLUSH` (sent after the lock is released), answers in `take`, held entries, items, flush waits, `prepare` with a write flag, completion in place; **the one rule for calls that drop pages in place** (an exact-address map over mapped pages, the break), with no region cut inside one anonymous mapping; **fetch once** for everything the kernel acts on (the audit of `prepare`'s 101 callers); the fault fix (1.1); calls 86-92 with native ids, ids of the caller's process only, and `thread_exit`'s range (1.2); **an event brought to its thread in a word wait, the event thread's succession, `outcome` handed out and reset** (1.3); regions and memory objects in single frames, object serials (1.8); the bound in `mmapAt`; the decided-once rule in `deliverNative`/`deliverLinux` (1.3) | `tools/check_brix_threads.sh` part 1 (7.2); every existing brix check unchanged; cycles in the lock a system call within 1% for the single-threaded script |
""")

d.rep("""| **K2c** | the ready and to-tell counts, the list of polled waits and the deadline heap (1.6) | with 2,000 parked threads, entries visited a kernel entry are what they are with none |""",
"""| **K2c** | the ready and to-tell counts, the list of polled waits walked only after the change count moved, and the deadline heap (1.6) | with 2,000 parked threads, entries visited a kernel entry are what they are with none; with 200 threads in a `read` and a program that only reads the clock, the same |
| **K2d** | placed addresses handed out again in a process that has had a second thread (1.8); needs K2 | a threaded `threadtest` case maps and unmaps 200 TiB of mappings in all and goes on; a single-threaded program's addresses are what they were before the step |""")

d.block("| **S1** | std: the seam", "| **K3** |",
"""| **S1** | std: the seam (`wait*.mlx`; `pages.*` native, `pages.release` one call); the closure's four locks and its once flags on the seam, in their own code, without `@pause` (3.4); the heap's large path off its lock and its kept large mappings in a process with threads (3.5); untyped `std.sync` outside the closure (the word layer on 88/89, `Lock`, `Once.callFn`, the parking lot); `std.thread.spawnRaw` and `RawThread` on call 86 with the hole, the pair cache and the thread's own first touch (3.1); the thread block, the registry, identity, the closure's hook (3.2); std.crash's per-thread parts; the four lock copies outside the closure onto `Lock`, the O-class globals outside it onto `Once`; the closure's 86 globals: 69 made safe and wrapped in `unsafe`, 17 left to their thread (5.2); the tiny pages' keep rule (3.4); std.time's user clock where K2b and `@cycles` are in | host and brixOS: `sync_lock_stress`, `sync_once`, `thread_arena_isolation`, `thread_identity_foreign`, `thread_churn`, `heap_large_threads`, the language's `threads/stack_hole_runtime.mlx`; `tests/298`, `315` unchanged; **`tools/check_bootstrap.sh` passes (no new builtin in the closure)**; programs that link none of the changed modules byte-identical; for the others the instruction counts of 7.2 within 8.1's budget |
""")

d.rep("""| **S2** | the typed layer of IF 5.3 (`Mutex(T, level)`/`Guard`/`TryGuard`, `RwLock`, `Condition`, `Latch`, `Event`, `Semaphore`, `Atomic`, `AtomicOwner`, `Frozen`, `Shared`, `Lazy`, `Region`, `FrozenRegion`, `Channel(T)`), `PiMutex`; the `blocking(K)` marks; the run-time checks of IF 7 (held count, levels) |""",
"""| **S2** | the typed layer of IF 5.3 (`Mutex(T, level)`/`Guard`/`TryGuard`, `RwLock`, `Condition`, `Latch`, `Event`, `Semaphore`, `Atomic`, `AtomicOwner`, `Frozen`, `Shared`, `Lazy`, `Region`, `FrozenRegion`, `Channel(T)`), `PiMutex`; `std.mem.shared` (the process heap as a `SharedAllocator`, its `allocator()`); the `blocking(K)` marks on every std function that waits; std's self-synchronized globals outside the closure redeclared `@shared(T)` (5.1); the run-time checks of IF 7 (held count, levels) |""")

d.block("| **S3** | the pool behind IF 5.1's API", "| **K4** |",
"""| **S3** | (needs S2, L6, **L7**, L8, K3) the pool behind IF 5.1's API (L6 brought the API with a serial implementation, tasks at their spawn): workers on demand and their retirement, **the park protocol** (2.3), Chase-Lev deques, outside slots, slabs and the chunk cache, the join rule, the scope tree with its top-down words, cancellation (cancel words, tickets and alerts, delivery once, cleanup scopes, `drop`; on Linux the canceller's confirmation), errors (a Safe Thread's too), `parallel_*` (a static grain until the user clock; the reset a run), Safe Threads on the parking lot with their nodes, `std.thread.Turns`, the inline run at the spawn, the debug runs of IF 7, the pool's own bound; **the heap's thread cache behind `std.mem.shared`** (3.5); the h264, h265 and splash crews ported; `std.crypt`'s turns moved to `std.thread.Turns` | host and brixOS: the task tests of 7.2, the language's L6 and L8 fixtures run concurrently at `-smp 4/16/64`; h264/h265 decode tests unchanged |
""")

d.rep("""| **S4** | priorities, the background pool, interactive headroom and class raise, energy modes, domain-aware stealing, per-scope kind and affinity, the grant and the kernel's counting with the spare parked ahead, load sensing, the adaptive grain in cycles, `task.pipeline`, `MLX_TASK_CHECK`; the heap's thread cache only within 8.1's budget | benchmarks and diagnostics tests; the measures of 7.2 |
| **X1** | Linux compatibility: the kernel's Linux layer as an adapter (4.3: clone, clone3, futex with PI, compatibility ids, the per-thread signal state), `shared` word keys (1.3); mlxlibc's pthreads native (4.4) | `tests/298`, `315`, `180` built for x86_64-linux and run on brixOS; `tools/mlxlibc_check.c:284-345` on brixOS; the std.task host test built for Linux and run on brixOS |""",
"""| **S4** | priorities, the background pool, interactive headroom and class raise, energy modes, domain-aware stealing with a group's inbox, per-scope kind and affinity, the grant and the kernel's counting with the spare parked ahead, load sensing, the adaptive grain in cycles, `task.pipeline`, `MLX_TASK_CHECK` | benchmarks and diagnostics tests; the measures of 7.2 |
| **X0** | raw threads for C and C++: mlxlibc's pthreads on the native calls (4.4). Needs K2; its PI mutexes and its requeue need K3. Not the kernel's Linux layer, and not K4 | `tools/mlxlibc_check.c:284-345` on brixOS; a C `malloc`/`madvise` stress on four threads (no lost write) |
| **X1** | Linux compatibility, last: the kernel's Linux layer as an adapter (4.3: clone, clone3, futex with PI, tids, the per-thread signal state), `shared` word keys (1.3). Needs K3, K4 | `tests/298`, `315`, `180` built for x86_64-linux and run on brixOS; the std.task host test built for Linux and run on brixOS |""")

d.rep("""| O2, K5, K6 | the switch ring `thread_trace` (98) and the lanes; word buckets and run queues off the big lock, per-processor queues, **frames by domain**, PCID and flushes of a range, MWAIT idle; the descriptor table in frames with the user-space decoders, and address ranges handed out again (1.8) | later, independently |""",
"""| O2, K5, K6 | the switch ring `thread_trace` (98) and the lanes; K5, its first part first: **wake lists on the objects** (1.6), then word buckets and run queues off the big lock, per-processor queues, **frames by domain**, PCID and flushes of a range, one IPI for a wide flush with an idle loop that needs no lock for it, MWAIT idle; K6: the descriptor table in frames with the user-space decoders (1.8) | later, independently |""")

d.block("**The early steps do not wait for the late ones.** After **K2 + C0 + S1**", "### 7.2 Tests and measures",
"""**The early steps do not wait for the late ones.** After **K2 + C0 + S1**
brixOS has native kernel threads, raw threads on them and an arena per
thread, with no rule of the language: `spawnRaw` is a plain function until
L1, and nothing in K1, K2, K2b, K2c, K2d or S1 needs a class, a borrow or
a block; S1 puts no new builtin into the closure. X0 (C threads) needs K2
and nothing of the language. K3 needs K2 only. The typed layer (S2) waits
for L4. **Nothing safe runs concurrently before the rule that forbids its
races**: a Safe Thread exists from L6, where R5 is an error for thread
entries (IF 10), and the pool (S3) waits for L6, L7 and L8; until S3 the
language's fixtures run on L6's serial std.task. K2c, K2d and K4 are
kernel work that nothing of std needs before S3 is measured at many
processors and before S4.

""")
d.save()
