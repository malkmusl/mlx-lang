from ed import Doc
d = Doc('SMART-RUNTIME.md')

d.rep("""- **SMART-LANG.md** (cited by its round-2 sections): the classes, the
  rules R1-R8, the deadlock rules D1-D3, blocks, its steps L0-L12, what it
  leaves open (O1-O6) and what the first version restricts (V1-V11).""",
"""- **SMART-LANG.md** (cited by its round-3 sections): the classes, the
  rules R1-R8, the deadlock rules D1-D3, blocks, its steps L0-L12, what it
  leaves open (O1-O7) and what the first version restricts (V1-V14).""")

d.block("## Round 2: what changed", "---\n\n## 0. What the code gives us to start from (verified)",
"""## Round 3: what changed

Rounds 1 and 2 (the critics' C1-C12 and R1-R15) are resolved in the design
as it stands; section 10 keeps their counter-programs. This round answers
the round-2 critic (F1-F11) and conforms to SMART-INTERFACE.md as the
language side's round 3 left it (IF 12's eleven points). The critic's
section is gone; each item changed the design where it points.

### Resolved in round 3

1. **F1, an event never reached a thread in a word wait:** an event is
   brought to its thread where it is sent: `Scheduler.send` and
   `signals.post` decide `interrupted` for the event thread's undecided
   word wait and make it ready, as a wake does; the event thread's end
   hands what is queued to its successor; `outcome` goes back to `none`
   where it is handed out (1.3). `threadtest` has the kill, the terminal
   interrupt and the claimed event against a main thread that joins
   (7.2).
2. **F2, the lost write through an exact-address map and the break:** one
   rule in place of a flag: a call that drops present pages and leaves
   their addresses usable holds its caller until every processor has
   answered; the break raised over such pages waits first. The discard
   flag is gone: a discard *is* `memory_map` at an exact address (1.7,
   IF 8).
3. **F3, the kernel read argument memory twice:** K2's **fetch-once**
   rule: what a call acts on is copied from the program's memory once and
   only the copy is checked and used (1.7); the audit list and a test a
   call family (7.2, 7.3).
4. **F4, queued work without a thread:** the park protocol is written out
   (2.3): a worker's second look after it counted itself parked, the
   parked stack's word that decides between a waker and a retirement, a
   push that makes the blocker's test itself, and a task run inline *at
   its spawn* when no worker can be had. Modelled on host threads (probe
   `rt3/park.mlx`: 30,000 rounds end with the rules, each rule left out
   hangs or stalls). The two claims the critic broke are replaced by the
   one that holds (2.3, 2.5).
5. **F5, the heap under threads:** a section of its own (3.5): the large
   path takes no heap lock; in a process with threads freed large
   mappings are kept and handed out again; the thread cache is behind
   `std.mem.shared` (S3), so the plain `Allocator` path of a
   single-threaded program is untouched and 8.1's budget stands; 8.2 has
   the row; placed addresses are handed out again in a threaded process
   in a step of its own, **K2d**, before pools are measured wide (1.8),
   and the minutes without it are stated.
6. **F6, cancellation:** a cancel is delivered **once** to a task; what
   the task does after it (cleanup) waits in the kernel like any code; a
   scope a told task opens is not cancelled again. On Linux the thread
   that set the cancel confirms its signals. The tree's lock words nest
   top-down. A Safe Thread's node is marked ended under its scope's word
   before its mappings can be used again (2.6, 3.1).
7. **F7, the arena was put back once a chunk:** it is put back after
   every run of an each body (IF 9.6; 2.3, 2.7), so a `parallel_for`
   takes the same arena with no worker as with 64.
8. **F8, S1 could not be built as written:** the closure keeps lock and
   once code of its own on the seam, without `@pause`; `std.sync.Lock` and
   `Once` are for everything outside it. 5.2's table says for each of the
   86 globals whether it is made safe and wrapped (68) or left unwrapped,
   so that a thread entry that reaches it is refused (18).
9. **F9, the plan:** S3 needs L7, and R5 is an error for thread entries
   from L6 (IF 10, decided by the language side); mlxlibc's pthreads on
   the native calls are step **X0**, which needs K2 (K3 for its PI
   mutexes) and no longer waits for the kernel's Linux layer (X1).
10. **F10, the cost of polled waits:** stated (8.2); K2c walks the polled
    list only after something pollable changed; wake lists on the objects
    are the first part of K5; a change's IPIs are sent after the lock is
    released (1.6, 1.7).
11. **F11:** the kernel alone writes the spare word; the loaded set is
    kept by the one function that writes CR3; another process's thread id
    is `not_found`; a thread without a deque runs its tasks inline, and a
    job's record is always in a slab; an unjoined Safe Thread's error
    follows the task rule (IF 5.1); sql's thread id comes from the thread
    block and is listed in 8.1; the compatibility id left the native
    table (4.3, 4.4).
12. **IF 12's eleven points for this document:** std's self-synchronized
    state outside the closure is declared `@shared` from L3 (5.1, 5.3);
    every std function that waits declares its kind (2.2); T3 is E7004;
    homes and the `pub unsafe fn` constructors between them (2.3); no
    example discards a guard or uses a value after its `deinit`;
    module-level channels in a `Lazy` (3.3); the reset a run (item 7);
    strict R5 for thread entries from L6 (7.1); the tag check and std's
    Wayland code (5.3); the two new lists of `mlx-codemap threads` (6.3);
    frames above 32 KiB and the worker's stack (2.3, 7.3).

### Still open, or scoped out (with the reason)

- **Foreign callbacks on std threads** (IF 9.5; SMART-LANG V7): an export
  of a linked program entered from C on a std thread runs on the main
  arena and is foreign to std. Outside the guarantee, behind the `unsafe`
  that made the foreign call. The route back is the stack-range lookup of
  IF 9.5; not planned.
- **Contained traps** (SMART-LANG O1): a trap in a task ends the process.
  8.3 has the proposal and its limits; the owner's decision (S5).
- **Sibling-wait cycles among Safe Threads** (SMART-LANG O4): diagnosed
  (2.8), not prevented.
- **A cancelled task's cleanup is not bounded by the runtime.** After the
  cancel was delivered the task's kernel waits are made like any code's
  (2.6). A Safe Thread is bounded by `stopMs`; a task that waits for ever
  in its cleanup keeps its scope, as one that loops without a check point
  does. Reported under `MLX_TASK_CHECK`.
- **A pool at its bound whose workers all wait in the kernel** runs
  nothing new until one returns: queued tasks wait, they are not lost
  (2.5). The owner loses nothing a larger bound would not cost in threads.
- **NUMA-local memory** is not delivered before K5 (frames by domain at
  first touch). 8.3 says what is in place before.
- **The one kernel lock** serializes every word wait and wake; leaving it
  is K5. Until then a kernel-mode write to a copy-on-write page of a
  threaded process waits for other processors under the lock (1.7).
- **A flush is a whole TLB** on every processor that runs the process (no
  PCID, no ranges), and its IPIs are sent one by one: stated in 8.2; K5.
- **Kernel waits on objects are polled** (a pipe, a socket, handles):
  K2c polls them only after something pollable changed; wake lists on
  the objects are K5's first part (1.6, 8.2).
- **Addresses the kernel placed are not handed out again in a
  single-threaded process** (today's behaviour, kept): 112 TiB in its
  life. A threaded process gets them again with K2d (1.8).
- **The plain `Allocator` of the process heap has one lock** (3.5). Code
  written for threads takes `std.mem.shared`.
- **Word waits shared between processes** answer `unsupported` until X1
  (1.3); nothing of ours needs them.
- **Thread handles** share the 64 descriptors a process has until K6;
  std uses ids and exit words, so its threads take none.
- **Linux: ending an in-flight kernel wait** is a signal the canceller
  sends again until the waiter has left the call (2.6). Linux is the
  adapter; brixOS's alert is exact.
- **No priority inheritance for `std.sync.Mutex`** (its holders cannot
  wait for the program, IF 6); `PiMutex` on kernel owner words is for raw
  and real-time threads.
- **brixOS has no page protection for a range**, so the debug mode's
  read-only frozen objects exist on Linux only (IF 7).
- **Upcall handlers** are foreign to std (3.2) and not thread entries for
  the compiler (SMART-LANG O3).

""")
d.save()
