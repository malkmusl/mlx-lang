from ed import Doc
d = Doc('SMART-RUNTIME.md')

d.block("### Resolved in round 3", "### Still open, or scoped out (with the reason)",
"""### Resolved in round 3

1. **F1, an event never reached a thread in a word wait:** the sender
   brings it: `send` and `signals.post` decide the event thread's word
   wait `interrupted` and make it ready; the event thread has a
   successor; `outcome` is `none` again where it is handed out (1.3).
2. **F2, the lost write through an exact-address map and the break:** one
   rule in place of a flag: a call that drops present pages and leaves
   their addresses usable holds its caller until every processor has
   answered. The discard flag is gone (1.7, IF 8).
3. **F3, the kernel read argument memory twice:** K2's fetch-once rule,
   its audit list and a test a call family (1.7, 7.2, 7.3).
4. **F4, queued work without a thread:** the park protocol is written out
   and modelled (2.3; probe `rt3/park.mlx`); a push makes the blocker's
   test itself; with no worker to be had a task runs inline at its spawn.
   The two claims the critic broke are replaced by one that holds.
5. **F5, the heap under threads:** section 3.5: the large path off the
   heap's lock, large mappings kept in a threaded process, the thread
   cache behind `std.mem.shared` so that 8.1's budget stands; 8.2 has the
   row; addresses are handed out again in a threaded process (K2d, 1.8).
6. **F6, cancellation:** delivered once to a task, so cleanup can wait in
   the kernel; on Linux the canceller confirms its signals; the tree's
   words nest top-down; a Safe Thread's node is marked ended before its
   mappings are used again (2.6, 3.1).
7. **F7, the arena was put back once a chunk:** after every run of an
   each body (IF 9.6; 2.3).
8. **F8, S1 could not be built as written:** the closure keeps lock and
   once code of its own, without `@pause` (3.4); 5.2 says for each of the
   86 globals whether it is made safe and wrapped (69) or left to its
   thread and refused to thread entries (17).
9. **F9, the plan:** S3 needs L7 and R5 is an error for thread entries
   from L6 (IF 10); mlxlibc's pthreads on the native calls are step X0,
   which needs K2 and not the kernel's Linux layer (4.4).
10. **F10, polled waits and IPIs:** stated (8.2); K2c polls only after
    something pollable changed; wake lists are K5's first part; a
    change's IPIs are sent after the lock is released (1.6, 1.7).
11. **F11:** the kernel alone writes the spare word (1.2); the loaded set
    is kept by the function that writes CR3 (1.7); another process's
    thread id is `not_found` (1.2); a thread without a deque runs its
    tasks inline and a job's record is always in a slab (2.3); an
    unjoined Safe Thread's error (2.6); sql's thread id from the block
    (5.3, 8.1); no compatibility id in the native table (4.3, 4.4).
12. **IF 12's eleven points:** `@shared` declarations for std's
    self-synchronized state outside the closure (5.1, 5.3); declared
    blocking kinds (2.2); homes and `pub unsafe fn` between them (2.3);
    module-level channels in a `Lazy` (3.3); strict R5 for thread entries
    (7.1); the tag check (5.3); `mlx-codemap threads`' lists (6.3); large
    frames and the worker's stack (2.3, 7.3); T3 is E7004 and no example
    discards a guard (nothing here said otherwise).

""")

# --- trim history sentences in the body
d.rep("""Which changes hold which thread. **One rule decides the first four
rows: a call after which the program may use an address as fresh does not
return while an older translation of that address can survive.** The
program may do so when the call left the address usable, or made it
usable again; round 2 had a flag for one such call and missed two.""",
"""Which changes hold which thread. **One rule decides the first four
rows: a call after which the program may use an address as fresh does not
return while an older translation of that address can survive.** The
program may do so when the call left the address usable, or made it
usable again.""")

d.rep("""**What the kernel reads: fetch once.** The above makes the kernel's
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
flag:""",
"""**What the kernel reads: fetch once.** The above makes the kernel's
*translations* fresh. The *bytes* are another matter: the kernel lock does
not stop a second thread of the calling process, in user mode on another
processor, from writing a buffer while a call reads it, and some calls
read an argument twice, once to check and once to use (0: a spawn's
handle list, where a 0 written between the readings is a failed check in
the kernel, `stop()`, for every program; argv and envp; the Linux layer's
paths). Two processes that share a memory object could do this since K0;
a second thread puts it in reach of any racy program. K2's rule, beside
the write flag:""")

d.rep("""So what a `parallel_for` takes of an arena is one
run's worth, whatever the grain and however many workers the pool got:
round 2 put the fill back once a chunk, and the critic's 10^7 items of 1
KiB each took 19 MiB a chunk with 64 workers and 1.25 GiB, a failed arena
check, with none.""",
"""So what a `parallel_for` takes of an arena is one
run's worth, whatever the grain and however many workers the pool got.""")

d.rep("""taken) has no deque and no slabs: its tasks run inline at the spawn.
(Round 2 sent them to an injection queue with records from the heap; a
record freed after its joiner claimed it was then read through the
queue's stale entry. There is no injection queue in S3; S4's groups, 2.5,
have an inbox each whose entries are slab records of the spawner.) So""",
"""taken) has no deque and no slabs: its tasks run inline at the spawn.
(There is no injection queue in S3; S4's groups, 2.5, have an inbox each
whose entries are slab records of the spawner.) So""")

d.rep("""starts a worker, or finds one running, or runs the task itself. Round 2's
text had neither the second look nor the push's own test: a worker that
scanned an empty deque and then parked lost a task pushed in between
(the critic's `crit2/park.mlx`), and a task pushed after every worker
had gone into a kernel wait found "the target reached" and no spare. The
probe `rt3/park.mlx` (0.2) runs the protocol on host threads with every
window held open, and each rule left out.""",
"""starts a worker, or finds one running, or runs the task itself. The
probe `rt3/park.mlx` (0.2) runs the protocol on host threads with every
window held open, and each rule left out.""")

d.rep("""**What the pool promises about queued work** (the claim round 2 made too
strongly): *while a task is queued,""",
"""**What the pool promises about queued work:** *while a task is queued,""")

d.rep("""  spare before it blocks), and **the thread that pushes** (2.3, step b).
  Round 2 had the first only, so a task pushed after the workers had
  blocked found no spare. No running thread is needed to notice either
  way.""",
"""  spare before it blocks), and **the thread that pushes** (2.3, step b).
  No running thread is needed to notice either way.""")

d.rep("""    deadline but neither started cancelled nor marked by the walk.
    Round 2's wrapper answered `Cancelled` to every wait under a
    cancelled scope, the cleanup's included: a buffered file's last
    flush, a rollback over a socket, a line on the error stream, and the
    body's own message after `s.cancel()`. `checkpoint()` itself keeps""",
"""    deadline but neither started cancelled nor marked by the walk. So
    a buffered file's last flush, a rollback over a socket, a line on
    the error stream and the body's own message after `s.cancel()` go
    out. `checkpoint()` itself keeps""")

d.rep("""    may be parked. (Round 2 left it to "the cancelling thread on its way
    into the scope's join"; a fail-fast cancel is set by a worker, which
    goes back to its loop, and the scope's owner may be the lost waiter
    itself.) A waiter cannot outlast it: steps (2) to (5) are a straight
    line, and a signal that finds it in the call ends the call.""",
"""    may be parked (the scope's owner may be the lost waiter itself). A
    waiter cannot outlast it: steps (2) to (5) are a straight line, and a
    signal that finds it in the call ends the call.""")

d.rep("""  module for two compiler generations (IF 1, IF 3;
  `tools/check_bootstrap.sh` would fail). Round 2 sent these modules to
  `std.sync.Lock`, which they cannot import or contain.""",
"""  module for two compiler generations (IF 1, IF 3;
  `tools/check_bootstrap.sh` would fail), so `std.sync.Lock` is not for
  these modules.""")

d.rep("""- **The plain `Allocator` of `std.heap` does not get the cache.** A
  cache there is reached through the closure's hook: a load and a branch
  on every allocation of every program, which 8.1's budget ("an
  allocation and its free: no instruction more") forbids, and round 2
  left it at that, with task bodies that get slower with every worker.
  Now the budget stands and the cache exists, on the path that only
  thread-aware code takes. What the owner loses:""",
"""- **The plain `Allocator` of `std.heap` does not get the cache.** A
  cache there is reached through the closure's hook: a load and a branch
  on every allocation of every program, which 8.1's budget ("an
  allocation and its free: no instruction more") forbids. So the budget
  stands and the cache exists, on the path that only thread-aware code
  takes. What the owner loses:""")

d.rep("""needs K2 (calls 86-92) and, for its priority-inheriting mutexes and its
requeue, K3; it does not wait for K4 or for the kernel's Linux layer
(X1), where round 2 had filed it. WebKit's port waits for X0 alone.""",
"""needs K2 (calls 86-92) and, for its priority-inheriting mutexes and its
requeue, K3; it does not wait for K4 or for the kernel's Linux layer
(X1). WebKit's port waits for X0 alone.""")

# --- 8.2 heap row shorter
d.block("- **Per heap allocation** (3.5).", "- **Per item of a `parallel_*`**",
"""- **Per heap allocation** (3.5). Through the plain `Allocator`: the one
  heap lock, a compare-exchange uncontended; contended, a `memory_wait`
  and a `memory_wake`, two kernel entries under the one lock, so task
  bodies that allocate there slow each other down with every worker.
  Through `std.mem.shared` (S3): about twenty instructions and no lock,
  one heap-lock pass for every 16 blocks or so. A block above 32 KiB: a
  `memory_map`, and at its free in a single-threaded process a
  `memory_unmap`, as today; in a process with threads the mapping is kept
  (256 MiB of them at most), and only a free past that bound is an
  unmap, **an IPI to every processor that runs the process and that
  processor's whole TLB**.
""")
d.save()
