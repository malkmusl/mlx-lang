# MLX Smart Threads: the runtime, std, the scheduler and Observatory

Design for brixOS's own threading model, written against the repository at
HEAD 732c16140 (the processor autodetect is in: `projects/brix/kernel/processors.mlx`,
`MAX_CPUS = 256` at `projects/brix/layout.mlx:32`; `layout.mlx` below is that
file, kernel files are under `projects/brix/kernel/`). Every fact below was
read from the code or shown by a probe (0.2).

Three documents, same directory:

- **SMART-INTERFACE.md** ("IF n"): the one statement of what the language
  and the runtime share: the std API, block kinds and contexts, the
  blocking kinds, every diagnostic, the native calls' table, the memory
  protocol, the plan's one order. This document cites it and does not
  restate it. Where the kernel, the scheduler or std's implementation
  decides a shared fact, the fact is changed there, and IF 13 says so.
- **SMART-LANG.md** (cited by its round-3 sections): the classes, the
  rules R1-R8, the deadlock rules D1-D3, blocks, its steps L0-L12, what it
  leaves open (O1-O7) and what the first version restricts (V1-V14).
- **THREADS.md**: the earlier kernel and std analysis; 0.1 says what is
  taken from it. Its Linux-shaped model is not the base.

The binding frame: brixOS's native interface is the substrate. Linux's
clone, futex and pthreads are adapters on top (the kernel's Linux layer for
foreign binaries, std's Linux path for Mlx programs on a Linux host,
mlxlibc's pthreads for C/C++). Three execution models: **Safe Threads**,
**Smart Tasks**, **Raw Threads**. The order of the work is IF 10; the one
kernel lock stays at first; single-threaded programs do not change
behaviour and do not get slower (8.1 says what changes in their code, what
it costs, and how that is measured).

## Round 3: what changed

Rounds 1 and 2 (the critics' C1-C12 and R1-R15) are resolved in the design
as it stands; section 10 keeps their counter-programs. This round answers
the round-2 critic (F1-F11) and conforms to SMART-INTERFACE.md as the
language side's round 3 left it (IF 12's eleven points). The critic's
section is gone; each item changed the design where it points.

### Resolved in round 3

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
- **A flush was a whole TLB** on every processor that runs the process,
  its IPIs sent one by one: K5's ranges and its one interrupt are built
  (SMART-THREADS.md, step 27, "As built"); with PCID, off unless the
  settings say so, a switch of space keeps translations too.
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
- **Thread handles** share the descriptors a process has (4,095 since
  K6, built: SMART-THREADS.md 4.1; one `wait` still takes 64 items);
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

---

## 0. What the code gives us to start from (verified)

| Fact | Where |
|---|---|
| A process is one execution context today: registers, SSE, FS base, wait record, `inCall`, `lastCpu`, `cpuTime` all live in `Process` | `process.mlx:62-160` |
| **No kernel stack per process**: a call that must wait leaves the process at its SYSCALL and makes it again when it runs | `wait.mlx:1-4`; `Scheduler.suspend` `scheduler.mlx:418-432` (`rip -= 2`, `inCall = true`) |
| The scheduler scans the **whole process table** round robin, polling every blocked one's `canGo`; so do `runnableBeyond`, `nearestDeadline`, `anyToTell` and `noteQuiet`, which runs after every kernel entry while nothing waits | `scheduler.mlx:385` `canGo`, `:461` `scan`, `:490`, `:507`, `:554` `noteQuiet`, `:580`; `trap.mlx:152` |
| The process table has 16 slots and 2 more a further processor, made once in contiguous frames (memory is fresh then) | `scheduler.mlx:40-41, 63-92` |
| One kernel lock, a test-and-set word with no queue; **every entry takes it** (until step 27's part (2): the word calls) but a time slice's end on another processor than the first while nothing waits | `smp.mlx:292-353` (`take`: a free lock is taken without a turn of the loop, `:318-320`); `trap.mlx:108-112, 122-129` |
| **SYSCALL and the trap path run with interrupts off**; CR0.WP is on, so the kernel's own writes to a read-only page fault | `image/blob.mlx:137-138` (FMASK), `:144`; `trap.mlx:225-227` |
| **The kernel reads and writes a program's memory through the program's own addresses**, after `prepare` made the pages present (no write flag; it backs any absent page of a region) | `process.mlx:523-534`; `native/calls.mlx:346`; `native/nodes.mlx:298`, `native/processes.mlx:127, 347` (inside loops) |
| **It reads some arguments twice, in place**: a spawn checks each handle of its list and reads the list again to adopt them (the second reading is unwrapped with `.?`); `Process.strings` checks argv and envp, and `buildStack` measures and then copies them again from the program's memory; the Linux layer reads a path in place after `prepareString`. The native `open` copies its path first | `native/processes.mlx:171, 200-201`; `process.mlx:678-707, 738-750`; `linux/filecalls.mlx:294-310`; `native/nodes.mlx:88` |
| **An event is only queued where it is sent**; a blocked process is made ready for it by `canGo`'s first line, and it is acted on (the upcall, or the default action: nothing, a stop, the end) on the way back to user mode | `scheduler.mlx:283-300` (`send`), `:385-386`; `trap.mlx:374-428` (`deliver`) |
| **An exact-address `memory_map` over mapped pages** removes the range and adds the region in one call; the break is lowered and raised by `brk`, which maps nothing; mlxlibc's `mmap(MAP_FIXED)` and `madvise(MADV_DONTNEED)` and the kernel's Linux layer use the first, a foreign allocator the second | `process.mlx:554-575, 628-634`; `compiler/libc/sys_calls.brixos.mlx:313, 734-737`; `linux/system.mlx:257, 262` |
| Idle processors go to the **boot page tables** and halt; woken by IPI `Vector.WAKE` (0xF1); `STOP` 0xF2, `HOLD` 0xF3 exist; `holdOthers` waits **200 ms at most** and then goes on | `scheduler.mlx:661-676`; `layout.mlx:297-318`; `smp.mlx:1147-1167` (`:1163`), `:1196` `holdHere` |
| **No PCID** (since step 27: tags, off unless `/system/settings/translation-tags` says so): a CR3 write drops every user translation; a processor reloads CR3 when it activates another space, or the same one after running elsewhere | `memory.mlx:366` `forgetActive`, `:391-396` `activate`; `scheduler.mlx:639-641` |
| Unmapped pages are freed at once and forgotten on this processor only; page-table pages are freed only with the space; a copy-on-write break lets the old frame go at once, and a frame with one holder becomes writable in place | `process.mlx:433-448`; `memory.mlx:500-513`, `:653-671`, `:674-713` |
| **The kernel picks every mapping's address by a bump and never gives one twice; nothing bounds it** | `process.mlx:570-571` (`mmapAt`), `:579-585`, `:600-603`; `MMAP_BASE` `:71`, the start stack `:63-64` |
| 256 memory regions inline in the process, **found by linear scans**; a region is `{start, end}`: no protection, no object; a split's second half is added unchecked | `process.mlx:29-34, 79, 153, 409, 422, 474, 508` |
| `Process.fault` answers **false** for a page that is already present | `process.mlx:488` |
| `allocateContiguous` takes only from memory never handed out; freed frames go to a list of single frames | `memory.mlx:209-260` |
| Memory objects: **32 in the whole system**, 32 KiB of frame list each; a slot is free again when its last handle closes, while mappings live on | `memoryobjects.mlx:11-24, 68-78` |
| **The kernel's clock is the TSC**, calibrated once at boot; monotonic = `scale * (TSC - bootCounter) >> shift` | `clock.mlx:103-130` |
| **There is no user-space clock**: `clock_read` (native 32) is a system call | `std/bootstrap/os/brix.mlx:47, 242` |
| User mode may execute RDTSC (CR4.TSD clear); no FSGSBASE | `image/blob.mlx:146-148`; `image/ap.mlx:36-38` |
| **mlx4 emits no RDTSC and has no `@pause`** | `cpu.mlx:34`; `layout.mlx:336`; `compiler/selfhost/sema/builtins/registry.mlx` |
| Native calls are `NATIVE_BASE (0x4000) + n`, n = 0..85 taken | `native/calls.mlx:37-126` |
| `thread_pointer_set` (69) writes FS base of the *process* | `native/calls.mlx:108, 265` |
| One upcall per process; an upcall that interrupts a call **rewrites its result to `interrupted` and skips the SYSCALL** | `events.mlx:106, 232-256`; `trap.mlx:395-431` (`deliverNative`: `rip += 2`), `:433` `deliverLinux` |
| A handle is `(generation << 8) \| (slot + 1)`, a u32; 64 descriptors inline; **user space decodes handles too** (as read then. Since K6: `(generation << 12) \| (slot + 1)`, 4,095 slots, the first 64 inline, and user space asks `std.os.brix.slotOf`; SMART-THREADS.md 4.1, "K6, as built") | `native/objects.mlx:3-5, 56-62`; `files.mlx:192`; `std/bootstrap/os/host.brixos.mlx:13-18, 208`; `compiler/libc/sys_calls.brixos.mlx:106` |
| std's heap takes 256 KiB slabs and maps every block above 32 KiB on its own; freeing one unmaps it. **One lock for every class, taken with no spin and held across the mapping calls** | `std/bootstrap/general_purpose_allocator.mlx:26-27, 100-115, 176-191, 224-238`; `page_allocator.mlx:44-63` |
| The page allocator's blocks come zeroed (the tiny pages zero theirs to match); the heap's do not (a block from a free list is as its last user left it) | `tinypage_allocator.mlx:16, 297`; `general_purpose_allocator.mlx:228-236` |
| On brixOS `pages.release` is an unmap and a map at the same place; its one caller is the tiny pages, under their lock, and the page is handed out again | `std/bootstrap/os/pages.brixos.mlx:27-30`; `tinypage_allocator.mlx:328-333` |
| std's lock waits go through `pages.sleepOn/wakeOne/yield`, **empty on brixOS** | `pages.brixos.mlx:39-41` |
| The heap's lock calls Linux's futex directly, on brixOS too; the tiny pages, the debug allocator and diagnostics wait through `pages.sleepOn`. **These four are in the compiler's closure** | `general_purpose_allocator.mlx:100-115`; `std/src/heap.mlx:47-86`; `tinypage_allocator.mlx:148`, `debug_allocator.mlx:150`, `std/src/diagnostics.mlx:462`; `codemap.layers:6-18` |
| The kernel's Linux layer: clone with `CLONE_THREAD` and clone3 are ENOSYS, `gettid == getpid`, `exit == exit_group`, `set_tid_address` returns 1, `set_robust_list`/`rseq` return 0, affinity = CPU 0, no futex | `linux/system.mlx:204, 292, 322-329, 356-358, 378` |
| ACPI tables are found by signature; only MADT is read; CPUID is readable on the running CPU | `acpi.mlx:105`; `processors.mlx:92`; `cpu.mlx:56-57` |
| **The value arena is r14 (base, fill word first) and r15 (end)**; every escaping value is a `lock xadd [r14]` and a bounds check; `_start` maps 1 GiB + 8 | `compiler/selfhost/backend/x86_64/codegen/memory.mlx:103-115`; `codegen/emitter.mlx:188-218` |
| A frame is entered with a bare `sub rsp`; it holds its slots and up to 8 KiB of moved aggregates | probe `rc1/bigframe.mlx`; `compiler/selfhost/ir/escape.mlx:52-54` |
| Exports: a **linked** program's reload the main arena; a **shared object**'s and a **static** program's keep the caller's r14/r15; a **plugin**'s make an arena per call | `codegen/labels.mlx:73-87`, `:101-138` |
| **mlxlibc is a `--plugin --stack-arena` shared object**: every export takes its values from its own stack | `compiler/libc/README.md:23-27`; `compiler/libc/pthread.mlx:193, 256, 294` |
| Atomics, `@threadPointer` (fs:0), `@frameAddress`, `@spawnThread` (raw Linux clone) | `spec/00-language/atomics-tls.xml`; `codegen/memory.mlx:126-171` |
| Automatic `deinit` runs for locals and by-value parameters, never for fields, elements or payloads | `spec/00-language/ownership.xml:68-69`; IF 0 |
| `std.turns` finds one arena and caches it for the process; library code calls `turns.turn` too | `std/src/turns.mlx:36-56`; `mlx-codemap callers std/src/turns.mlx:turn` |
| mlxlibc on brixOS translates Linux numbers in-process; `clone(CLONE_THREAD)` ENOSYS, futex a no-op; `pthread_create` uses `@spawnThread` | `compiler/libc/sys_calls.brixos.mlx`; `pthread.mlx:256-301` |
| Three hand-made worker crews on Linux (h264, h265, the splash; until S3: they are on the task pool since); h264's falls back to serial when the spawn fails | `std/src/h264/decode.mlx:5080-5086`; `h265/decode.mlx:4241`; `projects/desktop/splash/bands.mlx:72-98` |
| Nebula's tiles are shared copy-on-write; its tile pool holds 240 blocks of 16 MiB, one region each | `projects/nebula/core/device.mlx:270-290`; `core/tilepool.mlx:1-14` |
| Observatory's live views are files under `$XDG_RUNTIME_DIR/mlx/<kind>/`, read by `tools/codemap/<kind>.mlx` | `tools/codemap/memory.mlx:262-281`; `projects/observatory/main.mlx:173-187` |

Three consequences shape everything below:

1. **A brixOS thread is cheap**: registers, SSE, a wait record, no kernel
   stack (the restart model). The record is about 2 KiB.
2. **A per-thread arena needs no change to emitted code on x86_64**: r14
   and r15 are set once a thread (IF 9.1, 9.2). The `lock xadd` stays.
3. **Per-thread arenas are required for correctness**, not only for
   safety: the bump is atomic, but a reset on one thread frees what another
   thread still uses.

### 0.1 Relation to THREADS.md

THREADS.md plans the kernel threads, the arena builtins, the Linux layer
and std.thread/std.sync in eleven steps. This design **adopts its facts and
most of its kernel mechanics**: the thread record (its 3.1), the restarted
`memory_wait` (3.6) with its rule that an event ends the event thread's
wait, one upcall at a time per process with thread-directed
faults (3.7), process end/stop/branch/replace (3.9), calls 86-92 with their
records (4.1), `@arena()`/`@arenaSwitch()` (2.3), hooks for the modules in
the compiler's closure (2.6-2.9), the seam `std/bootstrap/os/wait*.mlx`
(6.5).

It **departs** where THREADS.md is unsafe or Linux-shaped:

- the shootdown has no timeout (THREADS.md 3.4 waits "at most 100 ms" and
  goes on): 1.7;
- a woken or handed-over wait cannot be turned into `interrupted`: 1.3;
- thread ids are the kernel's own (slot and generation), not the pid
  counter: 1.2;
- the thread block is found by a validated lookup, not by r14 alone: 3.2;
- mlxlibc's threads get no arena: 4.4;
- the table's bounds (THREADS.md 3.10) are larger, and pools are bounded by
  a budget instead (1.1, 2.5).

And it goes further where THREADS.md leaves things open (its section 10):
priorities and priority inheritance, honoured affinity, topology and NUMA,
cancellation, per-thread accounting and a scheduling trace, a user-space
clock, and on top of all of it **std.task** (Smart Tasks), the Safe Thread
layer and the **Thread Inspector**.

### 0.2 Probes

All under `probes/` (no file of the repository changed).
QEMU was not run in rounds 2 and 3 (another job had the machine), so the
kernel's mechanisms are checked as models on the host where a model can
decide, and are otherwise K2's tests (7.2).

| Probe | What it showed |
|---|---|
| `rt3/park.mlx`, `run.sh` (round 3) | The park protocol of 2.3 on five host threads (main and four worker slots; a retired slot stands for a thread that does not exist), with a random delay between the steps so that every window is open for microseconds. 30,000 rounds of pushes after pauses in which workers park and retire, every fifth with all target workers in a "kernel wait" before one more task is pushed: exits 13, three runs (about 54,000 wakes, 700 starts, 700 retirements, 500 tasks found at the second look). With **no second look** (neither at the park nor at the retirement): exits 2, every run. With the park's look off and the retiring worker's on: ends, but the task waits for the retire deadline (a stall of a second in the real pool). With **round 2's push rule** (a worker started only below the target, no inline run): exits 2, every run. With the push's test off but the inline run on: ends, 6,000 tasks run inline (correct, serial). With the retiring worker's look off: ends (the parked stack's word decides between a waker and a retirement), with twice the thread starts |
| `rt3/park.mlx`'s join round, `g3/joinword.mlx`, `g3/steal.mlx`, their `run.sh` (gate G3) | The join's park and a thief between its two compare-exchanges (the critic's H1 and H3). The park model with 6 slots and a join round (parents parked in their joins on children that wait in the kernel, then one more task; a quick round in which a finisher's wake can come after the record was used again): exits 13, three runs; a join's park not counted, bit 31 by a store, the finisher's load and store, no wake: exits 2 every run; a wait not read again: exits 6 every run (a join returned early). Every interleaving of the join's word with the pool's counts (426 and 643 states) and of an owner's deque over two scopes against two thieves (1.8 and 7.5 million states): exits 13; each rule left out fails: six of the join's word, nine of the deque and the take, the deque's three orders among them (G3-MODELS.md, which also has round 3's variants run again with the join round) |
| `g3/deque.mlx`, `g3/work.mlx`, `g3/help.mlx`, in `g3/run.sh` (gate G3's follow-up) | Every interleaving, the states kept whole (`g3/steal.mlx` now too: its counts are those its fingerprints gave). A deque grown twice while a thief holds the first buffer, a theft of half the deque, an outside slot handed to another thread (1.4 million states): exits 13; each of six rules out fails, and half taken by one compare-exchange is a fault of the design (2.5). The WORK flag (each of its rules out lets a blocker's test read it clear with a task queued and no second look to come; the test out hangs) and two groups under one bound (they hang as 2.5 wrote them; with a start that retires another group's parked worker first and a parking worker at the bound that hands its place to a group in need, scenarios B and C of the check, they pass). The join's step 3 against steals and a scope's end passes; help can run a task whose `kernel` wait has the joiner's own frame at its other end, which hangs (2.3, step 3). G3-MODELS.md section 6 |
| `rt3/eachreset.mlx` (round 3) | The critic's F7 with today's compiler: a body that leaves 1 KiB in the arena a run, 4 million runs. The fill word put back after every run: exits 13. Put back once a chunk of 1,250,000 runs (round 2's static grain for 10^7 items and no worker): the arena's bounds check traps (the process ends by SIGILL). Once a chunk of 19,231 (64 workers): exits 13. So with the reset a chunk the same program ends or traps by the number of workers |
| `crit2/park.mlx`, `park_rescan.mlx` (the critic's) | F4 (a) with the interleaving forced by two gates: exits 2 without the second look, 13 with it |
| `crit2/killjoin.mlx`, `fixedmap.mlx`, `fetchtwice.mlx` (the critic's) | F1, F2 (a) and F3 as programs against IF 8's call numbers; they compile for `x86_64-brixos` and run once K2 exists; each is a case of `threadtest` part 1 (7.2), and section 10 says why each is safe now |
| `rt2/claim.mlx`, `claim_off.mlx` | The join rule of 2.3 on two host threads (main and a raw worker) and one deque: `down(200)`, 50 times, exits 13. With the rule off (round 1: the awaited job is run only by helping, 32 deep, then the joiner parks) both threads end parked on jobs nobody runs: exits 2, every time |
| `rt2/frames.mlx` | The stack a level of the join rule takes when the path that runs the awaited task is a small function of its own: 2.75 KiB (`join` 0.9, `run` 0.7, the task's own function 1.1), at `-O0` and `-O2` alike; `down(2000)` passes on 8 MiB (exits 13) |
| `rt2/epoch.mlx`, `epoch_off.mlx` | The order of 1.7's steps on four host threads: entry written, then the epoch, then the requests; a processor answers by taking its request, reading the epoch, dropping its translation, storing what it read. 400,000 changes, six runs: no stale translation after an item is complete (exits 13). With the epoch and the requests sent before the entry is written: a stale translation at once (exits 2) |
| `rt2/twolevel.mlx` | 1.8's region table: sorted records in leaf frames of 128 under a directory frame of 256, every leaf but an only one at least half full. Random changes against a plain table, every address asked: order, keys, the half rule, no frame lost; the table never refused below 16,384 records; one change moved at most 2 x 128 + 256 records (exits 13). Compiles for `x86_64-brixos` |
| `rt2/mainstack.mlx` | On Linux the `[stack]` mapping as first read does not hold a frame 4 MiB down (round 1's bound made the main thread foreign); its end less `RLIMIT_STACK` does (exits 13) |
| `rt2/count.mlx`, `steps.mlx` | Instructions retired through `perf_event_open`: the host the probes ran on has no such counter (ENOENT, exits 3). The same program stepped under ptrace is counted exactly (160,040 twice), at about 90 µs a step there: the measure of 7.2 needs both forms |
| `rc1/churn.mlx`, `bigframe.mlx`, `fieldnc.mlx` (the critic's) | 200,000 map and unmap rounds of a thread's two mappings run into the start stack (compiles for brixOS; arithmetic in 1.8); a 64 KiB local array is a bare `sub rsp`; a non-copyable value in a field gets no `deinit` |
| `rt/identity.mlx` | The pieces of 3.2's lookup in today's language: a `?fn` hook global, `@frameAddress()`, a registry published with `@cmpxchgStrong`/`@atomicStore`, a comptime test of `builtin.arch`. Compiles for `x86_64-linux` (exits 13) and `x86_64-brixos` |
| `rt/plain.mlx` vs `rt/wrapped.mlx` | Wrapping a function's global accesses in `unsafe { }` (5.2) leaves the `.text` byte-identical at `-O0` and `-O2` |
| `scripts/classify.py`, `addr.py`, `final.py` over `mlx-codemap json` | The classification of Appendix A |
| `mlx-codemap refs Process.<field>` | The files K1 touches (1.1) |

---

## 1. The kernel's native thread model

### 1.1 A thread record beside the process record

New module `kernel/thread.mlx`. The `Process` keeps what a program *has*
(space, regions, descriptors, roles, identity, events' claims and queue);
the `Thread` gets what a program *does* (registers, waits, where it runs);
a `Brief` holds the few bytes of a thread that the scheduler's passes read.

```mlx
pub const ThreadState = enum(u8) { free, ready, running, blocked, stopped, ended }

// What scan, runnableBeyond, nearestDeadline, anyToTell and noteQuiet
// read: 16 bytes a thread, in an array of its own (four to a cache line).
pub const Brief = struct {
    state: ThreadState
    waiting: wait.WaitKind    // what a blocked one waits for
    flags: u8                 // HELD 1: not to run before its flush wait is over (1.7)
    reserved: u8
    process: u16              // its process's index in Scheduler.processes
    reserved2: u16
    deadline: u64             // its wait's; 0: none
}

pub const Thread = struct {
    id: u32                   // (slot + 1) | generation << 12 (1.2): the native id
    // --- from Process (per-thread execution state)
    waitingFor: wait.Wait
    waitItems: [wait.HandleWait.MAX]wait.HandleWait
    waitCount: usize
    timedOut: bool
    inCall: bool
    context: Frame
    sse: [Sse.SIZE]u8
    fsBase: usize
    lastCpu: usize
    // --- new
    memory: MemoryWait        // 1.3: key, address, expected, flags, bucket links
    outcome: Outcome          // 1.3: none, woken, handed, timed_out, interrupted; decided once, `none` again where it is handed out
    alert: Alert              // 1.3: a kept alert: its word's address and its ticket
    flush: FlushWait          // 1.7: the item's number and its processors; number 0: none
    exitWord: usize           // u32 set to 0 and woken at the end (0: none)
    exitUnmap: [2]usize       // thread_exit's range, unmapped once the thread is off it
    value: usize              // thread_exit's value
    counted: bool             // a pool's thread (2.5, call 101)
    priority: Priority        // class, level, base level, lent level (1.3)
    affinity: processors.Mask // hard: where it may run (256 bits)
    domain: u16               // soft: the memory domain it prefers (0xFFFF none)
    energy: u8                // 0 efficient, 1 balanced, 2 performance
    name: [16]u8
    acct: Accounting          // 1.5
    next: u32                 // ready queue / word bucket links
    prev: u32
}
```

The Linux view of a thread (signal mask, pending set, alternate stack,
robust list, the clear-tid word, its Linux tid, 4.3) is **not** in
the native record: it lives in `kernel/linux/threads.mlx`, an array of
`LinuxThread` indexed by the thread's slot and owned by the Linux layer.

`Process.state` splits: the process gets `ProcessState { free, alive,
stopped, zombie }`, the threads `ThreadState`. `Scheduler.current` (per
processor) indexes threads; `running()` (`scheduler.mlx:94`) becomes
`&processes[briefs[current].process]` and `runningThread()` gives the
thread.

**The tables.** Records and briefs are made once, when the first process
is, in contiguous frames, as the process table is now
(`scheduler.mlx:85-92`; memory is fresh then, and these tables never
grow). Bounds: **256 threads and 15 more a further processor** (4,081 at
256 processors; an id's slot field holds 4,095, 1.2), a process at most
max(256, 2 x processors + 64), 128 kept for user 0's processes. That is
about 512 KiB of records on one processor and 8 MiB at 256. A new thread
takes the **lowest free slot** (a process's first thread takes its
process's slot when that is free, as built in step 4 of
SMART-THREADS.md), and the scheduler keeps `top`, the highest slot in
use plus one.

**The passes read briefs, up to `top`.** Every pass that goes over the
process table today (`scan`, `runnableBeyond`, `nearestDeadline`,
`anyToTell`, `noteQuiet`) goes over `briefs[0 .. top)` instead and opens a
record only for a blocked thread whose wait it polls, as `canGo` opens the
process now. With one thread a process, `top` is at most the number of
processes that were alive at once, which is at most the table the passes
walk today (16 slots and 2 a further processor, free ones included); a
brief is 16 bytes where a pass now touches one `Process` record a slot
(each holds 4 KiB of regions alone, `process.mlx:153`). So K1 visits no
more entries than today and fewer cache lines; `counters` gets `passes` and `visited`, and K1's pass line is
their ratio against today's (7.2). Until K2c a pass is O(threads in use);
K2c makes it O(polled waits) (1.6).

What K1 touches (`mlx-codemap refs Process.<field>`):

| File | Uses |
|---|---|
| `scheduler.mlx` | `state` 40, `waitingFor` 8, `context` 5, `sse` 3, `lastCpu` 2, `cpuTime` 2, `inCall`, `fsBase`, `timedOut` 1 each |
| `process.mlx` | every moved field (`init`, `fault`, `forkFrom`) |
| `trap.mlx` | `inCall` 6 (`deliver`, `deliverNative`, `deliverLinux`) |
| `native/calls.mlx` | `waitItems`, `waitCount`, `timedOut` 2, `fsBase` 2 |
| `native/objects.mlx` | `waitItems`, `waitCount`, `state` |
| `native/processes.mlx` | `sse`, `context`, `fsBase`, `state` 10 (`branch`, `replace`) |
| `linux/system.mlx` | `timedOut` 2, `fsBase` 2, `state` 3 |
| `events.mlx` | no moved field; `upcallThread` and the upcall's frame becoming a thread's |
| `linux/signals.mlx` | mask, pending, alternate stack move into `LinuxThread` |

Nine files, every `State.running/blocked` test among them; still a
contained refactor, and K1 changes no behaviour (one thread a process).

Process life with threads:

- **process_exit (23)** ends every thread. **thread_exit (87)** ends one;
  the last thread's end ends the process with its value.
- **terminate** (`scheduler.mlx:194`) marks every thread `ended` and takes
  those that wait on a word out of their buckets; one that
  runs on another processor gets `Vector.WAKE`, enters the kernel, sees its
  state and switches away. The space and the regions are freed by the
  **last processor that leaves a thread of the process**, the
  generalisation of the orphans in `freeAllButRunning` (`:99`): by then no
  processor has the space loaded (1.7), so nothing of it survives anywhere.
- **process_branch** copies the calling thread only; the child does not run
  before every processor answered the narrowing of the parent's pages
  (1.7). **process_replace** marks the other threads ended and is made
  again, in the restart model, until none is on a processor (a polled wait,
  before any of its own work).
- **Faults** are the faulting thread's: it runs the process's upcall (one
  at a time per process, `Process.upcallThread`); process events go to the
  process's *event thread*: the first, unless `thread_set` says another,
  and when that one ends the live thread in the lowest slot. An event is
  brought to it where it is sent, whatever it waits in (1.3); a thread
  that becomes the event thread is given what is queued the same way.
- **A stop** (the default action of suspend and its kin, taken by the
  event thread in `deliver`) sets the process `stopped`: `scan` passes
  its threads over, those running elsewhere get `Vector.WAKE` and stop on
  their way out; threads in word waits stay in their buckets. Resume
  makes the process `alive`; kill does too, and is then brought to the
  event thread like any event.
- **A fault on a page another thread just made present** must not end the
  process: `Process.fault` (`process.mlx:483-504`) answers true when the
  page is present *and its entry allows the access*, so the faulting thread
  runs its instruction again; a write to a read-only page that is no
  copy-on-write page still answers false (no fault loop). 1.7 adds the one
  case in which it waits first.

### 1.2 The native calls

**The table is IF 8**: numbers 86-101, arguments, results, flags and
statuses, and what changes for `memory_map` (16). They are appended to
`<Calls>` in `spec/04-stdlib/os/brix.xml` and to `Call` in
`native/calls.mlx:37-126`; the handle kind **thread** (12) joins `<Kinds>`.
86-92 are THREADS.md 4.1's in what they already say, and a zero field or
flag gives THREADS.md's behaviour. What IF 8 does not hold, the byte
layouts of the larger records:

- **94 `thread_set`**: priority is class << 8 | level: real-time 0 (user
  0 alone), interactive 1, normal 2, background 3, idle 4; level 0-15.
  Energy: 0 efficient, 1 balanced, 2 performance.
- **95 `thread_get`**: times 14: a 16-byte pair for each processor the
  thread ran on, the most first (processor u32, reserved u32, ns u64); why
  15: processor u16, reason u8 (last processor 1, sibling 2, package 3,
  domain 4, affinity 5, preempting 6, queued 7), reserved u8, reserved
  u32, at ns u64. (Round 2's "compatibility id" is gone from the native
  table: a Linux tid is each adapter's own business, 4.3, 4.4.)
- **96 `system_topology`**: a 64-byte header (processors u32, packages
  u32, cores u32, domains u32, threads per core u32, flags u32 (1 SRAT
  read, 2 SLIT read, 4 cores of two kinds), the boot processor u32,
  reserved); a 32-byte record a processor (index u16, domain u16, package
  u16, core u16, thread in core u8, kind u8 (0 unknown, 1 performance,
  2 efficient), online u8, reserved u8, local APIC id u32, cache group
  u32, reserved u32, busy ns u64); a 32-byte record a domain (index u16,
  processors u16, reserved u32, memory bytes u64, free bytes u64, reserved
  u64); then the domains' distances, a byte each (10: the domain itself).
- **97 `thread_list`**: a 128-byte record a thread: id u32, pid u32, state
  u8, class u8, level u8, lent level u8, processor now u16 (all ones:
  none), last processor u16, processor time u64, switches it made u32,
  preemptions u32, migrations u32, why u8, domain u8, energy u8, flags u8
  (1: held by a flush wait), memory waits u32, other waits u32, memory
  wait ns u64, other wait ns u64, ns waiting for the kernel u64, started
  ns u64, name [16]u8, waiting for: kind u8, reserved [7]u8, its word's
  address or its handle u64, allowed processors u16, first allowed u16,
  reserved [12]u8.
- **98 `thread_trace`**: 32-byte records (ns u64, processor u16, kind u8
  (on, off, woken, moved, blocked, preempted), why u8, id u32, other id
  u32, detail u64) behind a 64-byte header with the write index.
- **101 `pool_watch`**: the 32-byte pool block (2.5): the pool word u64
  (four u16: active, blocked, target, flags), which **std alone writes**
  (atomics); then three words **the kernel alone writes**: the spare word
  u32 (a count; the kernel adds to it with one atomic add, std reads it
  and parks on it), grant u32, kernel blocked u32; reserved [12]u8. The
  block lies in one page,
  which the kernel holds while it is watched and writes through with no
  address space switch; a copy-on-write break of the page moves the watch,
  a branch's child has none, and unmapping the page, or address 0, ends
  it.

Notes on the choices:

- **No Linux calls in the base; two shapes kept for a reason.** The id and
  exit words have the shape of `CLONE_PARENT_SETTID`/`CLONE_CHILD_CLEARTID`
  because a word is a join that costs no call when the thread has already
  ended and takes no descriptor; std joins on the exit word on both
  systems (3.1). A thread handle exists for a program that wants a thread
  among the items of one `wait`. The `owner` word (a 30-bit id, bit 31
  "others wait") has the shape of any user-space lock with kernel priority
  inheritance: the holder must be named where a waiter reads it.
- **Native ids.** A thread's id is `(slot + 1) | generation << 12`: 12 bits
  of slot, 18 of generation, 30 in all, never 0, unique among live threads
  in the whole system. The generation tells a dead owner from a new thread
  in the same slot: `owner_gone`, never a boost to the wrong thread.
  **An id names a thread of the caller's process only**: `thread_alert`,
  `thread_yield(id)` and the owner named in a private word answer
  `not_found` for a live thread of another process (no alert, no yield, no
  boost). Only a `shared` word (X1) may name another process's thread.
- **The kernel sets rsp, rdi, rsi, FS base and, with the longer record,
  r14 and r15**: a std thread is on its own arena before its first
  instruction (IF 9.2); mlxlibc's threads use the short record (4.4).
- **`thread_exit`'s range** is for threads whose mappings nobody keeps
  (mlxlibc's detached threads, raw threads on mappings of their own): a
  thread cannot unmap the stack it runs on. std's own threads pass none:
  their mappings go back to std's cache (3.1).
- **Priority, affinity and topology are the kernel's**: Smart Tasks need
  the kernel to place worker threads (1.6), Raw Threads (drivers, audio)
  need hard affinity and the real-time class.

### 1.3 Waiting on memory: `memory_wait`, `memory_wake`, `memory_move`

The substrate of every lock in std, mlxlibc and the Linux adapter; brixOS's
own, not a futex copy:

| | futex | brixOS words |
|---|---|---|
| deadline | relative (WAIT) or absolute with a clock flag (BITSET) | always absolute, the monotonic clock, as the native `wait` |
| wake order | unspecified | priority first, then the longest waiting |
| hand-over | no (or PI calls apart) | `memory_wake(.., hand over)` writes the next owner into the word |
| priority inheritance | separate LOCK_PI calls | flag `owner` on the ordinary wait |
| process-shared | by address, private flag | private by default; `shared` with X1 |
| interruption | signals, EINTR; a woken waiter can still get EINTR | an event the process can take, brought to its event thread; an alert only for a wait that asked for it (flag `alertable`); **a decided wait stays decided** |
| requeue/op variants | REQUEUE, CMP_REQUEUE, WAKE_OP, ... | `memory_move` with an optional check |

Kernel structures (in `thread.mlx`, all under the kernel lock at first;
since step 27's part (2) under locks of their own, its head says which):

- `MemoryWait` in the thread: key, address, expected, flags, bucket links.
- `buckets: [256]Bucket` hashed by key; each a list ordered by priority,
  FIFO within a priority.
- A new `WaitKind.memory` (`wait.mlx:5-38`). `canGo` (`scheduler.mlx:385`)
  never polls it: such a thread is made ready where its outcome is
  decided, and **every way a wait can end decides it there**: a wake, a
  hand-over, a move's wake, the deadline (the pass that finds it passed,
  from the brief; K2c: the heap's top), an event sent to the process, an
  alert, the thread's or the process's end.
- **Keys.** A private word's key is (space, address). A frame is never a
  key: it changes under a waiter (a copy-on-write break, a discard).
  `shared` (a word in a memory object mapped by several processes) answers
  **`unsupported` until X1**, whose process-shared futexes are its first
  user; nothing of std's needs it. Its key is then (the object's serial
  number, the page in the object): the serial is a counter that is never
  used twice (a slot of the object table is, `memoryobjects.mlx:68-78`),
  and the region record carries it with the mapping's first page from K2
  on (1.8), kept through `removeRange`'s cuts.

**The outcome of a wait is decided once.** Under the lock a waiting
thread's `outcome` goes from `none` to exactly one of `woken`, `handed` (a
hand-over wrote its id into the word), `timed_out`, `interrupted` (an
event the process can take, or an alert that matched, while nothing else
had decided it). The first wins, and whoever decides it takes the thread
out of its bucket and makes it ready. From K5b on (SMART-THREADS.md step
27) no lock is common to the waiter and every waker: `outcome` is then
decided by one compare-exchange, and what keeps this promise without the
lock (the waiter arms before it looks, a wake counts only what it
decided, the deadline decides while it holds the heap's lock, a winner
without the bucket's lock looks again, a hand-over writes the word
before the thread is ready, a thread made ready on its way to sleep does
not sleep, and one is asleep only once its processor has left it; the
armed `outcome` is the only test of a word wait, and every winner,
a pass's too, decides by compare-exchange) is said there, from gate
G4's models and its review of the lock order.

**An event reaches a thread in a word wait where it is sent.** Today an
event is only queued (`Scheduler.send`, `scheduler.mlx:283-300`), a
blocked process is made ready for it by `canGo`'s first line (`:386`), and
`deliver` acts on it on the way back to user mode (`trap.mlx:374-428`). A
word wait is never polled, so the sender does `canGo`'s part: after it
queued the event, `send` (and with it `signals.post`, `sendTo`,
`sendGroup`, the terminal's signals and a fault's signal) looks at the
thread the event is for, the process's event thread or, in the Linux
view, the thread chosen for the signal (4.3). When that thread waits on a
word with its outcome undecided and the process can take the event now
(`toTell`, `:590`: a native event pending; a signal that is not blocked),
the outcome is decided `interrupted` and the thread is made ready, exactly
as a wake does it. It then comes by `deliver` like any thread: a claimed
event runs its upcall, kill, interrupt and terminate end the process, a
stop stops it. **A wait is not begun over a pending event either**: the
event may have been queued while the thread was still on its way into the
call, so `memory_wait` on the event thread answers `interrupted` at once
when the process has an event it can take, the test `canGo` makes first
for every other wait; `deliver` then acts on it at the end of the same
entry. The same is done where a thread **becomes** the event
thread with events queued (the event thread's `thread_exit`; `thread_set`,
what 10), and where a process that was stopped is killed. So `kill`,
Ctrl-C, terminate, a claimed event and every signal of the Linux view
reach a process whose main thread sits in a join, in `task.scope`'s end,
in a `Lock` or in a deadlock: the critic's `killjoin.mlx` ends.

**Where `outcome` is handed out, it is `none` again.** There are three
places, and a thread's next `memory_wait` after any of them is a new wait:

- **The restarted call.** The thread makes `memory_wait` again at its
  SYSCALL (`deliver` cleared `inCall` on the way, `trap.mlx:386`, so the
  outcome itself is what marks the call as the restarted one): an outcome
  that is not `none` is returned (0 for `woken` and `handed`, else its
  status) **without reading the word again** and set to `none`. A waiter
  that re-read the word could find it equal to `expected` once more (a
  count put back, any ABA) and sleep with its wake consumed. This is also
  what a thread sees whose event had no upcall and did not end or stop
  it (an event ignored by default): `interrupted`, and std's word waits
  loop on that with the same absolute deadline.
- **An upcall or a signal handler on top of the call.** `deliverNative`
  and `deliverLinux` (`trap.mlx:395, 433`), which today write
  `interrupted` into any call they find `inCall`, write the decided
  outcome instead (0 for `woken` and `handed`, `timed_out`'s status,
  `interrupted`), complete the call (`rip += 2`), set `outcome` to `none`,
  and run the handler on top. So the handler's first `memory_wait` is a
  wait of its own and never gets the interrupted call's result. (In the
  Linux view a wait decided `interrupted` whose handler has `SA_RESTART`
  is left at its SYSCALL with `outcome` `none`: it is made anew, compare
  and all. A wait decided `woken` is never restarted.)
- **The thread's end**, and the end of its process.

So a thread whose lock was handed over always learns that it holds it; an
alert, an event or an upcall after the hand-over changes nothing. **A
hand-over that finds no waiter** (the last one timed out) writes 0 into
the word and answers 0: the lock is free.

**Alerts** (call 99, for a kernel wait of a task, 2.6). `thread_alert(id,
word, ticket)` compares the u32 at `word` with `ticket` **when it is
sent**: different, it does nothing (the wait it was meant for is over).
Equal: a thread that waits in an alertable call with its outcome
undecided is decided `interrupted`; a thread that does not is left a kept
alert (one a thread), compared again at each alertable call it makes:
equal, that call ends `interrupted` at once; different, the alert is
dropped. Alertable are the calls that wait for something outside the
program (`wait`, a read, write, receive or accept that waits, a sleep) and
a `memory_wait` **with the flag `alertable`**, which nothing in std
passes: a `Lock`'s wait, the heap's, a park and a join never take an
alert, so one cannot be spent on a lock on the way to the wait it was sent
for. An alert is a thread's own: it is not an event, it runs no upcall,
and the id must be a thread of the caller's process (1.2).

**Priority inheritance** (`owner`): the waiter's effective level is lent to
the owner named in the word; the owner's `lent` is recomputed when one of
its waiters is decided; chains are followed to a depth of 8; an id whose
generation is dead gives `owner_gone`.

### 1.4 Topology: what the kernel reads, and adds

Read on each processor at its first entry (`smp.joined`, `smp.mlx:1024`,
from `brix_ap`) into a per-processor topology record, **by vendor** (CPUID
0's vendor string):

| Source | Today | Add |
|---|---|---|
| MADT: local APIC / x2APIC ids, enabled, online capable | `processors.mlx:92` `read` | the ACPI processor uid of each, to match SRAT |
| Intel: CPUID 0xB / 0x1F (x2APIC id, SMT and core shift widths); 4 (the last level cache's sharing count); 0x1A (hybrid core type) | `cpu.mlx:56` `identify`, running CPU only | package, core, thread in core; cache group; kind |
| AMD: CPUID 0x8000001E (core and node ids); 0x8000001D (the caches, with TopologyExtensions); 0xB where present; 0x80000026 (the core type of heterogeneous parts) | no | the same record |
| SRAT: type 0 and 2 (processor -> proximity domain), type 1 (memory range -> domain) | `acpi.mlx:105` finds any table by signature | domains, and the frames of each domain |
| SLIT: n x n distance bytes | not read | the distance matrix |

"Cache group" = x2APIC id >> log2(the sharing count rounded up to a power
of two). Without SRAT: one domain with every processor. QEMU makes both
tables with `-numa node,...` (7.2). `system_topology` (96) gives the
result; the per-processor run times `system_info` reports
(`Scheduler.busy`, `scheduler.mlx:54`) fill `busy ns`.

### 1.5 Per-thread accounting for Observatory

```mlx
pub const Accounting = struct {
    started: u64
    ended: u64
    cpuTime: u64                 // what Process.cpuTime is now (charge, scheduler.mlx:533)
    onCpu: [16]CpuTime           // processor u16 + ns u48: where it ran most
    elsewhere: u64               // the time on any other
    domainTime: [8]u64
    switched: u32                // it gave the processor up (a wait, a yield)
    preempted: u32
    migrations: u32
    waits: [7]WaitCount          // memory, handles, sleep, io, child, signal, other
    kernelWait: u64              // its entries' waits for the kernel lock
    why: u8                      // the last placement's reason (1.6)
    whyAt: u64
}
```

`charge` adds the turn to `cpuTime`, `onCpu` and `domainTime`. `smp.take`
measures each wait already (`noteWait`, `smp.mlx:358`); it also gives the
time back so `brix_trap` adds it to the entering thread's `kernelWait`.
Every `suspend` starts a wait clock; the readying adds it to
`waits[kind]`. A few adds a switch, under the lock that is held anyway.

### 1.6 How it meets the scheduler and the one kernel lock

**The lock stays.** Every thread, word and queue change happens under it,
as process changes do now (until step 27 of SMART-THREADS.md, whose part
(2) is built: `memory_wait`, `memory_wake`, `memory_requeue`,
`thread_yield`, the switch they make and an idle processor's next thread
go without it, under locks of a word's bucket, the deadline heap and the
ready queue). User space keeps the kernel off the fast paths:
an uncontended lock is a compare-exchange in user memory; tasks move
between workers through user-space deques; the kernel sees only parking,
unparking and real waits. Exactly one path makes a processor wait for
other processors while it holds the lock: the kernel's own write to a page
with an incomplete flush item (1.7), and it is rare by construction. The
lock's cost is measured per thread (`kernelWait`), per holder
(`smp.Waits`, `system_info` n=52) and, new, as cycles held
(`counters.lockHeld`), so Observatory shows when it limits a program.

**Scheduler steps.**

1. **K1**: the passes go over briefs up to `top` (1.1), round robin, the
   same policy. No more visits than today.
2. **K2c** (needs K1 only; before pools are measured at many processors):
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
   heap's top. What remains, one walk of the list a change, is K5's.
3. **K4**: ready queues per priority class (real-time, interactive, normal,
   background, idle) with a bitmap of non-empty classes; FIFO within a
   class; slices by class (4, 10, 20 ms); background aged so it is never
   starved; affinity filters what a processor may take.
4. **Placement** (K4) when a thread becomes ready: its last processor if
   idle and allowed (`LAST_CPU`); else an idle allowed processor in the
   same cache group, then package, then domain (`SIBLING`, `PACKAGE`,
   `DOMAIN`), with `energy = efficient` preferring a processor whose
   package is awake and `performance` a whole idle core; else the
   processor running the lowest priority thread below it, which gets
   **`Vector.RESCHEDULE` (0xF5)** (`PREEMPT`); else queued (`QUEUED`).
   `kickIdle` and `smp.wake` (`smp.mlx:1055`) do the waking, one IPI a
   thread made ready.
5. **K5**, later and independent, its first part first: **wake lists on
   the objects** (a pipe, a socket, a channel, a timer, a handle's
   states): a thread that waits for one is linked into its list and made
   ready where the object changes, as a word wait is, and the polled list
   is left with the devices. (Built, 2026-12-29, SMART-THREADS.md step
   27, part (1): `kernel/waiters.mlx`. A change notes the list, and the
   noted lists are gone through before a pass and before the kernel is
   let go; a timer is a key of the deadline heap and has no list; the
   polled list of point 2 has the terminal, its control side, the
   keyboard, the mouse, `poll` and a `wait` that names a node or a
   group.) Then: word buckets and run queues with spin
   locks of their own so that `memory_wait`, `memory_wake` and
   `thread_yield` leave the big lock (built, 2026-12-30, part (2) there:
   `kernel/words.mlx`, one run queue; `thread_exit` stays under it); per-processor queues with
   kernel-side stealing; **frames by domain** (first touch from the
   faulting processor's domain in `Process.fault`); PCID and flushes of a
   range; one IPI for a flush that goes to most processors (below).

**An idle processor stays on the boot tables** (`scheduler.mlx:661`), as
today. So a park and an unpark are two CR3 writes and the unparked thread
starts with an empty TLB (8.2). The other choice, idling on the last
space, was weighed and not taken: a halted processor would then count as
holding that space's translations, every flush of 1.7 would have to wake
it out of its halt and wait for it, and a space could not be freed while
an idle processor sat on it (the reason the code gives at `:656-658`).
With the boot tables the processors a flush waits for are exactly those
that run the process's threads now.

### 1.7 A space on several processors: flushes without a timeout

Today a space runs on one processor at a time; `lastCpu` plus
`forgetActive` reload CR3 on the next one. Threads of one process run on
several processors at once, so a change that removes or narrows mappings
must reach every processor that may hold the old translation before the
frame, or the **virtual page**, is used again. A timeout cannot be part of
that: `holdOthers` gives up after 200 ms (`smp.mlx:1163`), and a processor
that did not answer would keep a live translation to a frame that now
belongs to someone else.

**The rule.** While an older translation of a page may survive on a
processor that has not answered since the change, the kernel does not
reuse the frame, and nobody, neither a thread nor the kernel itself, gets
a new or wider translation of that page. Memory is held, a thread's return
to user mode is held; nothing gives up.

**State.**

- `Process.loaded: processors.Mask`: the processors whose CR3 is this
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
  this space". (Since step 27: a processor enters the new set, writes
  CR3, and only then leaves the old one, each with a locked instruction;
  and where processors keep tagged translations a set of the space's
  *holders* says who may hold them, while `loaded` says who has to
  answer. SMART-THREADS.md, step 27 (3).)
- `flushEpoch` (a global count) and, per processor on a cache line of its
  own, `flushWanted` (a flag) and `flushedAt`.
- **A processor answers** (`smp.answer`): if it takes its `flushWanted`
  (an exchange), it reads the epoch, writes CR3 with its own value (since
  step 27: drops the pages it was told, one by one up to 32), and
  stores what it read into `flushedAt`. It does so in four places, none of
  which needs the lock: on **`Vector.FLUSH` (0xF4)**, handled in
  `brix_trap` before the lock is asked for, as HOLD is (`trap.mlx:81-84`);
  in every turn of `smp.take`'s loop (`smp.mlx:317-344`: it spins with
  interrupts off) **and once more right after it has the lock**, before
  `handle`; in `holdHere`'s loop (`:1202`); and in the flush wait below.
  The check after the lock is what the round-1 critic's lost wake-up
  needed: SYSCALL enters with interrupts off and may take a free lock
  without one turn of the loop, and the kernel then reads the program's
  memory through the program's addresses. It is one load of the
  processor's own flag for every kernel entry.
- **Held entries.** A cleared entry whose frame must outlive the change
  keeps the frame's address with the present bit off (entries that are not
  present are all zero today, `memory.mlx:511`). No processor can load a
  translation from it, the page tables themselves say which frames are
  held, and no list is needed that a stale writer could reach.
  `Space.map` and `back` refuse such an entry.
- **Items.** A process has up to 8 pending items: the epoch number N,
  the processors T, the range, the kind (unmap, drop in place, narrow,
  break),
  and for a break the old frame, which the item holds by one reference
  (so the other process that shares it copies on its next write instead
  of writing in place, `memory.mlx:660-661`, and a stale reader here goes
  on reading the bytes as they were). With 8 pending, the next change's
  caller waits first, as for a mapping at an exact address below.

**A change** of a space (under the lock, as now):

1. the entries are cleared (held) or narrowed, and forgotten on this
   processor;
2. `N = ++flushEpoch`;
3. `T = loaded` less this processor. Empty: the frames are freed in the
   same call, as today, and nothing below happens. This is every change of
   a single-threaded process: the only processor that has its space
   loaded is the one that runs it.
4. the item {N, T, ...} is noted and `flushWanted` is set for each
   processor in T. Each is sent `Vector.FLUSH`, **after the lock is
   released**: `smp.unlock` sends what this processor has noted to send,
   right after it let the lock go, so every way out of the kernel comes
   by it (the end of `brix_trap`, where the processor waits for the item
   anyway when its thread is held; the idle loop before its halt). They
   cannot be left to the other processors' next entry: one that runs a
   thread in user mode ends its time slices without the lock while
   nothing waits (`trap.mlx:108-112`) and would not answer. The item
   notes that the interrupts went; a completion in place (below), which
   cannot wait for that, sends what is missing. So the lock is not held for one
   interrupt-command write a processor (255 at 256 processors, about a
   fifth of a microsecond each in x2APIC mode and more through the
   register window, `smp.mlx:491-501`). One write with the APIC's
   "all but self" shorthand would also wake every idle processor out of
   its halt, and an idle processor takes the lock and makes a pass when
   it wakes (`scheduler.mlx:670-672`); the shorthand comes with an idle
   loop that goes back to its halt without the lock, in K5. (Both are
   built, step 27: one write where more than half of the running
   processors are asked, and an idle one it wakes answers and halts again
   without the lock.)

The item is **complete** when `flushedAt >= N` for every processor in T:
each took a request set after step 2, read the epoch after that, and
dropped its translations after the entries of step 1 were written. (The
probe `rt2/epoch.mlx` runs this order on four threads, and the reversed
one, which fails at once.) Completeness is read without the lock.

**Reaping.** Whoever meets a complete item under the lock frees its held
frames and its old frame and drops it: the process's next fault, `prepare`
or change, its end, and the first processor's tick for every process that
has items. Usually nothing is pending and this is one compare.

**Who waits, and how.** A thread that must not go on before an item is
complete gets `Thread.flush = {N, T}`. Nothing of the scheduler's states
is used: the thread stays `running`, its frame is as the call or the fault
left it, `inCall` is false.

- **Its own processor waits without the lock.** At the end of
  `brix_trap`, after `smp.unlock()`, a processor whose thread has a flush
  wait spins until the item is complete, answering its own requests in the
  loop and looking at the holder's word as `take` does (a hold, the
  system's end), then clears the wait and returns to user mode. That is
  one IPI round trip; no other processor waits for it, and nobody has to
  ready anybody.
- **A thread that was switched away meanwhile** (an event stopped it in
  the same entry, or the spin took longer than 10 ms and its processor
  took the lock again and made it ready) has `HELD` in its brief: `scan`
  passes it over until its item is complete.
- **A processor that never answers** leaves its items pending: their
  frames are not reused and the threads held by them do not run. Both are
  reported (`system_info`: pending items and the processor; `thread_list`:
  held). It is a hung processor, and the kernel says so instead of
  corrupting.

Which changes hold which thread. **One rule decides the first four
rows: a call after which the program may use an address as fresh does not
return while an older translation of that address can survive.** The
program may do so when the call left the address usable, or made it
usable again.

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
`mmapAt` adds the middle again, `process.mlx:568, 573`; a discard a tiny
page or a worker's arena would otherwise cost two regions each time, and
`memory_region` would stop answering the arena for an address in it).
std's `pages.release` on brixOS becomes that one call
(`pages.brixos.mlx:27-30`: an unmap and a map today).

(A copy-on-write page whose frame nobody else holds becomes writable in
place: the same frame, wider. Stale read-only translations of it only
fault and run again; no item is made.)

**The kernel's own accesses.** The kernel has no stack to wait on inside a
call, and a call that has done part of its work cannot be made again. So:

- `Process.prepare` (`process.mlx:523`) gets a **write flag** and, for a
  write, breaks copy-on-write itself, so the kernel's writes do not fault
  (the fault path at `trap.mlx:225-227` stays as the backstop, with the
  same rule).
- Where `prepare` or that path would give the kernel a new or wider
  translation of a page with an incomplete item (it backs a held page; it
  writes a page whose break or narrowing is pending; its own break makes
  an item), and where it places a mapping above the last one just where the
  program had put one of its own and dropped it (`Process.aboveLast`), it
  **completes the item in place**: it spins, under the lock,
  until every processor in T has answered, then reaps and goes on. This is
  the one place a processor waits for others while it holds the lock. It
  ends: every processor in T is in user mode with interrupts on, or in
  `take`'s loop waiting for this very lock, or in a flush wait or a hold,
  and each of those answers without the lock; none is halted (it would be
  on the boot tables) and none holds the lock. It is rare: a kernel write
  to a copy-on-write page happens only after a branch, and std's programs
  start processes with `process_spawn`.
- Reads need nothing: the reading processor answered when it took the
  lock, so its own translations are fresh.

So the kernel's write of an exit word, or of a call's result, is seen by
every thread that reads the word afterwards, and `memory_wait` compares
the word the program would read.

**What the kernel reads: fetch once.** The above makes the kernel's
*translations* fresh. The *bytes* are another matter: the kernel lock does
not stop a second thread of the calling process, in user mode on another
processor, from writing a buffer while a call reads it, and some calls
read an argument twice, once to check and once to use (0: a spawn's
handle list, where a 0 written between the readings is a failed check in
the kernel, `stop()`, for every program; argv and envp; the Linux layer's
paths). Two processes that share a memory object could do this since K0;
a second thread puts it in reach of any racy program. K2's rule, beside
the write flag:

- **A value the kernel acts on is read from the program's memory once.**
  A handle, a count, a length, a flag, an address, a record's fields, the
  bytes of a path or a name: each is copied into a local or into the
  processor's kernel arena (4 MiB, emptied at every entry from user mode,
  `trap.mlx:90-98`), and every check and every use is of the copy. A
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
covers them.

**What it costs.** A single-threaded process: nothing but the load in
`take`. In a threaded process an unmap of anonymous memory is one IPI to
each processor that runs it, waited for by nobody; a drop in place (a
discard, the break lowered), an object's
unmap, a copy-on-write break or a branch costs the calling thread one
round trip beside that, without the lock; a kernel write to a
copy-on-write page costs the round trip under the lock. An answer costs
the processor the changed pages' translations, or the space's when there
are more than 32 (before step 27 its whole TLB). std keeps all of
these rare: a scope maps nothing (2.3), a thread's mappings are kept
(3.1), emptied tiny pages are kept in a process with threads (3.4), a
worker discards only after it stayed parked (2.5), and **the heap keeps
its large blocks' mappings** (3.5): without that, every free of a block
above 32 KiB in a threaded process would be an unmap, an IPI to each
processor that runs it, and round 2's "rare" was not true of them.

### 1.8 Regions, memory objects, addresses, handles

- **Regions** leave the process record (`[256]Region` inline,
  `process.mlx:153`) for a table that needs no frames one after the other:
  `allocateContiguous` served only memory never handed out
  (`memory.mlx:229-247`; what came back too since 2026-12-30, by a walk
  over all of it), so a table "grown by doubling" stops growing on
  a machine whose memory was full once. A **leaf frame** holds 128 records
  of 32 bytes, sorted by start: start, end, the backing object's serial
  number (0: anonymous), the mapping's first page in it. One **directory
  frame** holds 256 entries of 16 bytes: a leaf's first start, its frame
  and its count. `regionOf`, `regionEnd` and `inRegion` are a binary
  search of the directory and of one leaf (today a linear scan on every
  page fault, under the lock). An insert moves the records behind it in
  its leaf and cuts a full leaf in two; a removal takes a record from a
  neighbour or joins two leaves when one falls under half. So every leaf
  but an only one is at least half full, and the table refuses a region
  only with a full directory: **never below 16,384 regions, 32,768 at
  most**, 1 MiB of frames at most, counted against the process (probe
  `rt2/twolevel.mlx`). A cut that needs one more record
  (`removeRange`, `:473-474`, whose `addRegion` goes unchecked today) is
  refused before anything is changed.
- **Memory objects** are 32 for the whole system today, each with 32 KiB
  of frame list inline (`memoryobjects.mlx:11-24`), and Wayland's surfaces
  and the graphics card's memory share them with what this design adds
  (Observatory's object a watched program, 6.2; a region sent between
  processes, 3.3; the trace ring, O2). The table moves into single frames
  the same way: an object's record (handles open, pages, serial, the frame
  of its frame list) in frames of 128 records under a directory frame, its
  frame list in frames of its own (512 a frame). The bound is memory and
  4,096 objects. Every object gets a **serial number** that is never used
  again.
- **Addresses.** `mmapAt`, `reserve` and `mapShared` (`process.mlx:570,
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
  list only when no translation of it can survive. A part unmapped out
  of a placed mapping (the hole below a stack, IF 9.1) is not handed out
  while the rest is mapped. **K2d applies to a
  process from its second thread on** (a flag the first `thread_create`
  sets): a single-threaded process is placed exactly as today, and a use
  after an unmap still faults there instead of meeting another mapping.
  It keeps today's bound of 112 TiB in its life.
- **Handles** stay as they are in K2: 64 descriptors a process, `(generation
  << 8) | (slot + 1)`. std's threads take none (ids and exit words), so no
  step before K6 needs more. K6 moves the descriptor table into frames
  (4,095 slots, `(generation << 12) | (slot + 1)`) and with it every place
  that decodes a handle: `native/objects.mlx:56-62`, `files.mlx:192`, and
  in user space `std/bootstrap/os/host.brixos.mlx:13-18, 208` and
  `compiler/libc/sys_calls.brixos.mlx:106` with its 64-entry arrays
  (`:111, 180, 218, 394`), which go through one `brix.slotOf(handle)`.
  **K6 is built** (SMART-THREADS.md 4.1, "K6, as built"), from a table
  that had grown to 255 slots in the record meanwhile: the first 64
  slots stay in the record and the rest are in frames of 64; the
  decoders (the shell's `projects/shell/host.brixos.mlx` was a third)
  go through `brix.slotOf`; std's 64-entry arrays stay, with a mapping
  beside them for the descriptors beyond; mlxlibc's bit sets cover
  4,096 descriptors, and its poll (`:394` then) makes several waits of
  more than the 64 items one takes.
- **Thread ids** (1.2): from the thread table's slot and generation, not
  the pid counter.

### 1.9 A clock user space reads without a call

The kernel's monotonic clock is the TSC, scaled by values fixed at boot
(`clock.mlx:103-130`); user mode may execute RDTSC (CR4.TSD is clear,
`blob.mlx:146-148`). So the clock needs no page and no sequence word:

- **K2b**: `clock_info` (100) hands out source, scale, shift, boot
  counter, boot seconds and hertz once; std caches them at its first time
  reading.
- **C0**: `@cycles()` (IF 3). mlx4 cannot emit RDTSC today (0).
- std.time's `monotonic()` on brixOS becomes `@cycles()` and the kernel's
  own formula: the same value `clock_read` would give, at about 25 cycles
  instead of a kernel entry under the one lock. It assumes what the kernel
  already assumes: one TSC rate on every processor. Where `source` is not
  1, std calls `clock_read` as today.

Until K2b and `@cycles()` exist, the runtime reads no clock on any hot path
(2.4): spin windows are counted in iterations, grains in items, and task
timestamps exist only under `MLX_TASKS=1`.

---

## 2. Smart Tasks: `std.task`

### 2.1 The contract with the language

Everything the two sides share is in SMART-INTERFACE.md, and the runtime
relies on nothing else: the block kinds and what a primitive does with a
context (IF 2.2, 2.3); the table of primitives and their extents (IF 4,
T1); the API (IF 5.1); the blocking kinds (IF 6); the diagnostics and the
run-time checks behind them (IF 7); the arena guarantee that lets a worker
release a task's values with one store (IF 9.6; SMART-LANG 2.4).

The runtime's side of the line, **always on** (release builds too; the
identity lookup of 3.2 and a compare each): the four run-time checks of IF
7's second table. Under `MLX_THREAD_CHECK=1`, IF 7's debug runs (2.3).
Under `MLX_TASK_CHECK=1`, the wait-for graph (2.8). Under `MLX_TASKS=1`,
the reports for Observatory (6).

### 2.2 The API, and what the runtime does for each kind of waiting

The statement is IF 5.1; SMART-LANG 5.1 and 5.11 have the examples. In
short, to fix the words used below:

```mlx
const task = std.task

fn render(a: Frozen(Image), b: Frozen(Image)) -> !Picture {
    return task.scope |s| {                              // every task and thread of s is joined before scope returns
        const pa = s.spawn { return process(a.get()) }   // Handle(Pixels); a borrow of s
        const pb = s.spawn { return process(b.get()) }
        return combine(try pa.join(), try pb.join())
    }
}

task.parallel_for(tiles, |tile| { applyFilter(tile, radius) })   // joins before it returns

var fast = task.Options.default()                        // per scope: priority, kind, domain, affinity, deadline, grain
fast.priority = task.Priority.interactive
try task.scopeWith(fast, void, |s| { ... })
```

Long-lived work is a **Safe Thread started on a scope**, `s.thread(T,
options, { ... })` (3.1). There is no free `spawn`, no root scope and no
detached task.

**Tasks are not coroutines.** A task runs to its end on the stack of the
thread that took it, and a task that waits either runs other work deeper
on the same stack or parks that thread. No stack is switched and no frame
is saved by the runtime, which keeps the arena marks a stack, std.crash's
reports plain stacks, and asks nothing of the compiler beyond blocks. The
price: a task that waits for a *sibling's action* can hang, because the
sibling may be buried below it on the same stack or may have no thread at
all. So every waiting operation in std has one of IF 6's kinds
(`blocking(K)` on its declaration), and the kind decides what the runtime
does:

| Kind (IF 6) | What the runtime does | Counts as blocked (2.5) | A check point |
|---|---|---|---|
| `join` | the join rule of 2.3: run the awaited task, else help, else park on a task that runs elsewhere | no | the scope's cancel word is read; the join itself always ends |
| `bounded` | about 100 `@pause()` turns, then a word wait that takes no alert (1.3); it ends when the holder's critical section ends (2.8) | no | no (IF 11, decision 13) |
| `kernel` | std's wrapper around the call (2.6): the cancel word tested, a ticket published, the call made; a pool learns that its worker blocks (2.5) | yes | yes, until the task has been told of the cancel (2.6): after that it is a plain call |
| `sibling` | on a thread: the parking lot (2.6), cancellable; **in a task: refused**, MLX-E7018 at compile time and a trap at run time (the thread block's `taskDepth`, 3.2) | no | on a thread: yes |
| `raw` | the word layer itself (3.4) | no | no |

Every std function that waits **declares its kind** (`blocking(K)`, parsed
from L1, enforced from L8): an undeclared function has the kinds of
everything it calls, inside `unsafe` too (IF 6), so std's own waits are
never hidden by the `unsafe` blocks its casts need. Only a declared
function's calls inside `unsafe` are its author's word: that is where
`Mutex.lock` (`bounded`) calls the word layer (`raw`), and where a
`kernel` wrapper makes its system call.

### 2.3 Inside the runtime

**As built (step 26, 2026-12-29).** The modules are `std/src/task/`:
`raw.mlx` (the interface, IF 5.1a), `pool.mlx` (workers, the park
protocol, spawn, join, help), `deque.mlx`, `job.mlx` (records, slabs),
`tree.mlx` (scopes, cancellation), `range.mlx` (`parallel_*`),
`waits.mlx`, `local.mlx` (what the pool keeps of a thread, in its
block), `checks.mlx` (the debug runs), `system.mlx` and
`system.brixos.mlx`. Where this section, 2.4 to 2.7 and the code differ,
the code is right, for these reasons:

- **One deque a worker**, not one a priority: priorities are S4's.
- **A free list belongs to one thread and has no compare-exchange.** A
  record is taken by the thread whose scope the job is of and given back
  by the same one (`release`, a scope's end, a split range's own frame);
  a thief ends a job and never frees it. A context the record has no
  room for goes back with the record, not from whoever ran the job.
- **The outside slot goes with the thread's outermost open scope**, not
  with the scope that took it: a job of an outer scope can lie in the
  deque below one of an inner one.
- **A push wakes or starts a worker only while fewer than the target
  run** (one that waits in the kernel or in a join does not count as
  running). When the target runs, nobody is brought: each of those looks
  when its job ends. The spawner runs the job itself only when no worker
  is to be had **and** none runs; a first version ran it whenever nobody
  came and lost the parallel case where the target was reached between
  the two looks (test 957, `blocks`).
- **A failed start holds nobody up**: a start is made under the parked
  stack's word, so two pushes start one worker and none counts on a
  start that may fail. After a refusal (no memory, the system's limit)
  the next is tried a millisecond later: a program at its limit paid a
  failed mapping and clone at every spawn.
- **No memory for a record ends the program, with a report, at a
  spawn** ("std.task: no memory for a task"): the caller holds the
  record as its `Task`, and the result is in it. A loop needs none: when
  a half's record cannot be had, that part goes on whole.
- **Chunks of records never go back** (H3): they stay their size's for
  the life of the process, wherever the text below has a chunk cache
  that serves other things too.
- **The main thread's stack** (step 3's quarter) is as long as
  RLIMIT_STACK says where its first scope opens, at most 64 MiB, from
  the end of its mapping: not 8 MiB from that scope's frame.
- **The grain is measured from the start** (2.7): the first items run on
  the caller, one, two, four and so on, until 10 microseconds have
  passed; the grain is then 50 microseconds of such items, at most
  n / (8 x (workers + 1)). From then on every call for a grain is
  measured (`std.time`'s monotonic clock read once a call, some 50
  microseconds apart), not one in 64: the grain rises, two or four times
  at once, while a whole one takes less than 12.5 microseconds, and goes
  to what 50 microseconds hold when a call takes 200 or more. The first
  items alone decide nothing: one of them that makes a value for the
  loop, or whose thread loses its processor, left a grain of one, and a
  loop of ten million cheap items made millions of jobs, each level of
  halves on the stack under the ones before it. **Each part of the range
  has a grain of its own**, and a half begins with one item: with one
  grain for all, threads that found the rest of a list cheap handed the
  one at its slow beginning 3,000 of its items in one call, which nobody
  can take a part of. What the parts share is how small a half is worth a
  job (`Range.grain`, which rises with the greatest), and that only until
  two calls of a part in a row took their time (test 975). A grain the
  program gave stays.
- **A canceller's second look** comes after a short spin and then after
  50 microseconds, twice as long each time, to 10 ms at most (2.6 had a
  flat 10 ms, which every lost signal cost in full).
- **Linux's alert is signal 38**, and the pool takes it only when the
  program has no handler of its own for it. With one, a cancel does not
  end a kernel wait that is under way, and the wait ends by itself.
- **A worker takes no signal of the process** on Linux: it is started
  with every signal blocked and then takes only a fault's own (SIGILL,
  SIGTRAP, SIGABRT, SIGBUS, SIGFPE, SIGSEGV), a write's (SIGPIPE,
  SIGXFSZ, unless the program blocks them) and the alert. A program that
  blocks a signal in its own threads to read it from a descriptor does
  not know of the pool's: on a worker the signal's default action would
  end it. And a worker started by a thread that blocks everything still
  hears a cancel (test 960).
- **A fork** takes std's own words first (`std.thread`'s `aroundFork`,
  from the program's first thread on): the pool's, the registry's, the
  heap's. The pool makes itself known to it with the registry's word
  held, before it takes a word of its own for the first time, so that a
  fork while another thread opens the program's first scope finds a pool
  whose words it can take, or none until it is over (test 978). The child has one thread and a pool without workers. The
  deques and records of the parent's other threads are dropped, unread;
  its own thread's queued jobs stay. What other threads held or left in
  the scopes the child's thread is in is taken out of them (`tree.alone`).
  A job that ran on another thread is noted (`jobs.noteStrays`, before
  the child's first worker or its first park) and its join ends the
  child with a report. The one gap: a scope of a worker's that lies
  under a job it stole while it joined, and is no ancestor of that job's
  scope, may keep its word held when that job forks and the child goes
  on past it.
- **A program ends when `main` returns**, whatever threads it has: the
  start code calls `exit_group` (231; 94 on aarch64), not `exit`.
  Without it a pool's parked workers kept every program alive for a
  second.
- **Not built, S4's or later**: priorities, groups and affinity (so G3.8,
  G3.9 and G3.13 have nothing to hold), energy modes, domains in the
  order of theft (a victim is taken in the table's order from a random
  start), the kernel's `pool_watch`, `pipeline`, job times.


Module layout: `std/src/task.mlx` (the API of IF 5.1) and `std/src/task/`:
`pool.mlx`, `deque.mlx` (Chase-Lev), `job.mlx`, `slab.mlx`, `scope.mlx`,
`parallel.mlx`, `pipeline.mlx`, `channel.mlx`, `cancel.mlx`, `policy.mlx`
(priority, energy, topology, the budget), `diagnose.mlx`, `report.mlx`
(Observatory), on `std.sync` and `std.thread`'s raw layer.

**Homes** (IF 2.1: a sealed type's fields and non-`pub` methods are its
home's alone). Three: `std/src/thread.mlx` with `std/src/thread/` (the
block, the registry, the pairs, `Turns`, `Thread(T)`), `std/src/sync.mlx`
with `std/src/sync/` (the word layer, the parking lot, the typed locks),
`std/src/task.mlx` with `std/src/task/`. Inside a home the files share
internals as non-`pub` methods of its sealed types (`Scope`, `Job`, the
pool). What one home needs of another's sealed type goes through a
**`pub unsafe fn`** of that type, which only code inside `unsafe` can
call, so no safe program reaches it: `Thread(T).adopt(start)` (IF 5.1
declares `Thread(T)` in `std/src/thread.mlx`; `Scope.thread` in task's
home makes it this way), the thread block's task state (`currentScope`,
the told byte, `taskDepth`: 3.2) and its park record, a `Lock`'s raw
operations for the parking lot.

**The runtime** is made once (`std.sync.Once`) at the first `std.task`
call that has work for a worker. It reads the topology
(`std.thread.topology()`: `system_topology` on brixOS; `sched_getaffinity`
and `/sys/devices/system/cpu` on Linux) and the allowed processors. The
**target is `max(1, allowed - 1)` workers**: the thread that waits in a
join works too, so the whole machine is used.
`task.configure(Config)` (IF 5.1) or `MLX_TASK_WORKERS` override it.
Workers are **started on demand and retired when idle** (2.5): none at
first; a program that runs one `parallel_for` of ten items makes no thread,
and one that ran a task a minute ago has none left.

**What the pool promises about queued work:** *while a task is queued, a
worker is looking for work, or a worker runs a task and will look when
it ends, or a wake or a start of a worker is on its way, or the task was
run inline at its spawn.* It is
never left with every worker parked, retired, waiting in the kernel or
parked in a join while one more could be had. So a thread that waits outside a join (a
scope's body on the main thread in a channel `receive`, in I/O) does not
strand the tasks it spawned. The park protocol below is what makes it
true; the one case it does not cover, a pool at its bound with every
worker in a kernel wait, delays queued tasks until the first returns
(2.5).

**A worker** is a raw thread of std's own (`spawnRaw`, 4.1) with the
memory of IF 9.1: a stack of **8 MiB** (the start stack's size,
`process.mlx:64`: a join runs the awaited task on the joiner's stack, so
nested scopes use a worker's stack as recursion uses the main one; pages
come when touched) over its 64 KiB hole, and its arena with the thread
block in the header. It has a deque per priority class (interactive,
normal), a park word, its slabs, its `index` (`task.workerIndex()`).

**A job** (task record):

```mlx
const Job = struct {
    state: u32                  // queued, running, done, failed, cancelled; bit 31: a joiner is parked on this word
    generation: u32             // one more each time the record is used again; with `state` one 8-byte word for a compare-exchange
    function: usize             // the block's function (named path:line:task)
    scope: *Scope
    parent: ?*Job
    error: u16
    priority: u8
    flags: u8
    site: usize                 // the spawn's return address
    owner: u16                  // whose slab it came from (a worker, or an outside thread's slot)
    worker: u16                 // where it ran
    why: u8                     // LOCAL, STOLEN_SIBLING, STOLEN_PACKAGE, STOLEN_DOMAIN, STOLEN_REMOTE, INJECTED, HELPED, JOINED
    depth: u8                   // the help depth it ran at
    arenaBytes: u32             // what it took of its thread's arena
    times: ?*Times              // MLX_TASKS=1 only
    large: usize                // a context above 4 KiB: its block in the heap (0: inline)
    result: [RESULT_INLINE]u8   // the result slot
    context: [CONTEXT_INLINE]u8 // the block's context, its header first (IF 2.3): size, kind, drop, result drop
}
```

**Where records live: per-thread slabs, never a region per scope.** A
`Scope` is a struct in `task.scope`'s frame. Job records come from the
spawning thread's slabs: 64 KiB chunks in three size classes (256 B, 1
KiB, 4 KiB of context and result). **A job's record is always in a
slab**: a context above 4 KiB (W7001 warns) takes a block of the heap for
the context alone, named by `large` and given back with the record. A deque can hold an entry of a job its joiner claimed long ago
(below); whoever pops it reads the record's state word, and a slab is
memory that stays, while a heap block may be another's or unmapped by
then. `spawn` has no error (IF 5.1): a record that cannot be had ends
the program (as built, above). Chunks are mappings of 64 KiB and stay their
size's (G3.6, H3): no unmap, no flush per scope.
A record goes back to the free list of the thread that took it, by that
thread (as built, above).

**A take is a claim first** (gate G3; probe `g3/steal.mlx`). Whoever
takes an entry from a deque (a pop, a steal, a range job's split)
reads nothing of the record but its state word until its compare-exchange
on that word succeeded: not the scope, not its cancel word, not the
priority or the function. Between a steal's compare-exchange on the
deque and the one on the job, the job's joiner may have claimed it, run
it and ended its scope; only the claim tells. "Dropped where they are
taken" (2.6) means: claimed, then the scope's cancel word read, then
dropped or run. **A deque's indices are never set back.** Its `top` and
`bottom` count for the life of the process (64 bits): when an outside
slot is given back and taken again, or a worker retires and the next one
takes its place in the fixed table, the new owner continues from them.
Set back to 0, a thief that read `top` before and compare-exchanges it
after takes an index that holds another entry by then: that entry is
lost and the old one seen twice (probe `g3/steal.mlx`, rule
KEEP_INDEX). **Every take claims**, a pop of the owner's own entry
too: the deque gives an entry to one taker, but a joiner claims its job
outside the deque (step 2 below), so an entry can name a job that already
ran (rule TAKE_CLAIMS: without the claim the job runs twice). **The
deque's three orders** (Chase-Lev in its form for weak memory, Lê et
al. 2013): a push stores the entry before `bottom` (a release store); a
pop stores `bottom` before it loads `top` (a full fence between them,
which x86 needs too: it lets a load pass an earlier store); a steal
loads `top` before `bottom` (a fence between them, which x86 gives
for free). Each order left out gives one entry to two takers (rules
PUSH_ORDER, POP_ORDER and STEAL_ORDER, in a model that is sequentially
consistent: a fence left out is its two accesses taken in the other
order; the machines' own orders are not modelled). **Every buffer a
grow replaced is kept** until the pool has no thread (H3's fix, which
this section had not taken), not only the one the last grow replaced:
a thief that read the buffer's pointer before two grows reads the first
buffer after the second (probe `g3/deque.mlx`, rules KEEP_BUFFER and
KEEP_ALL: a read of memory given back). A deque that grew from 256
entries to 2^k keeps 2^k - 256 entries more, as much as its largest
buffer. **An outside slot is given back after its owner's last pop**:
the drain ends before the store that frees the slot, and the owner
touches nothing of the deque after it; given back first, the next
thread's pushes meet the old owner's pops on one `bottom` (rule
GIVE_LAST). The next owner, another thread, continues the indices and
the buffer as they are (KEEP_INDEX, with the slot taken by another
thread in `g3/deque.mlx`).

**Arenas per task, and per run of an each body** (IF 9.6). A worker notes
its arena's fill before a task and puts it back after: what the task made
is gone; its result is in the job's result slot. Running a task deeper on
the same stack nests marks like frames. A range job of `parallel_*` puts
the fill back **after every run of its body**, one store an item: an
each body returns nothing or a plain value (kept in the runtime's own
frame across the store), writes only through its sendable item, and its
captures are read-only, so nothing made in one run is addressable after
it (SMART-LANG 2.4). So what a `parallel_for` takes of an arena is one
run's worth, whatever the grain and however many workers the pool got.

**Inline.** A task runs on the spawning thread, **at its spawn**, where
it has no deque to go to or no worker can come for it: on aarch64 before
L11 (IF 9.4); on a thread without an outside slot (below) and on a
foreign thread (3.2); when no job record can be had; and when a push
finds no worker to be had and none running (the park protocol, step b).
Never "at its join": a scope's body may wait for its task in a `sibling`
wait first (a channel `receive` on a thread), and a task cannot wait for
the body (E7018), so the spawn is the one place that is always right.
L6's serial implementation runs tasks the same way (IF 10). A cancelled
scope's task is dropped at the spawn instead. When the thread is its
arena's own (3.2) the arena goes back to the mark the task started at,
exactly as on a worker, and after every run of an each body; so a long
`parallel_for` does not fill the main arena on aarch64. On a **foreign**
thread tasks run inline with no reset: std cannot tell whose arena that
is.

**The join rule** (IF 5.1). `join(job)`:

1. **Done**: one load of the state; return.
2. **Not started: the joiner runs it.** One compare-exchange of the job's
   8-byte word from (generation, queued) to (generation, running) claims
   it; the joiner runs it on its own stack and arena, at any depth. The
   entry left in a deque is skipped by whoever pops it later: that
   thread's own compare-exchange fails, also when the record has been
   used again since (the generation). For that **the entry holds the
   generation**: a deque entry is one 8-byte word, the record's index
   and the 32-bit generation it had when the entry was pushed, and a
   taker compares against that, never against a generation read from
   the record after it took the entry (which may be the next job's:
   the stale entry then claims a job that is not its own, probe
   `g3/steal.mlx`, rule ENTRY_GEN). Not a pointer with a short tag: a
   16-bit generation comes round after 65,536 uses of one record, some
   6 ms of spawns and joins, within one time slice of a preempted
   thief; 32 bits take 2^32 uses while one thief sleeps between its
   two compare-exchanges. Depth is then the program's own
   recursion, as in serial code, with the runtime's frames on top: a
   stack that runs out faults on its hole (IF 9.1) with std.crash's report
   naming the task; it never parks. (Probe `rt2/frames.mlx`: with this
   path kept apart from helping and parking, a level takes 2.75 KiB with
   today's mlx4: `join` 0.9, `run` 0.7, the task's own function 1.1,
   which is all a plain recursion takes. So 8 MiB hold 2,000 to 3,000
   levels of nested scope where they hold 7,000 plain calls; std watches
   its own frames on this path with `mlx4 --report=frames NAME...`. The
   program's frames are its own: frames above 32 KiB exist, 15 in Nebula,
   the largest 119,200 bytes (SMART-THREADS step 3's `--report=frames`;
   SMART-LANG 1.4's 30 and 148,816 were an older compiler's binary), and
   a recursion of scopes through such a function has some 70 levels on
   a worker, not 2,000. It ends in the fault on the hole, with the
   report, like any deep recursion.)
3. **Running elsewhere: help, within limits.** A worker takes other work
   (its deque, then stealing); a thread that is not a worker takes only
   from its own outside deque, so one long stolen task cannot take the UI
   thread's frames. At most 32 levels of such help, and only while a
   quarter of the stack is left (`@frameAddress()` against the block's
   bounds). Help claims what it takes, like every take, and reads its
   own job's word again (step 1) after every job it ran (probe
   `g3/help.mlx`, rules HELP_CLAIMS and HELP_RECHECK: a job run twice,
   a join that returns while its job runs). **What help does not
   cover** (gate G3's follow-up, G3.10): it runs a task on the joiner's
   stack above the joining frame, so that frame goes on only after the
   task ended. A task whose `kernel` wait has at its other end code that
   runs after this join (a pipe the joining task or the scope's body
   writes once the join returned) then waits for ever, with workers free
   and the pool far from its bound (`g3/help.mlx`, scenario B); without
   step 3 the same program ends in every order. It is LANG O4's "a
   `kernel` wait whose other end is this program", as the inline run at
   a spawn is (2.5), and not covered. Whether step 3 is narrowed to the
   awaited job's own subtree or left out (the joiner parks, counted as
   blocked, and a spare runs the work) is the owner's decision
   (G3-MODELS.md 6.4).
4. **Else park** on the job's state word, with bit 31 set so that the
   finisher wakes it. The job runs on another thread; by induction over
   the join tree it ends. A worker that parks here **counts as blocked**
   (2.5; the critic's H1, SMART-THREADS 3.6 #10): before K4 it raises
   `blocked` before it parks, makes the blocker's test (WORK set and too
   few: wake or start one) and lowers it after; with K4 the kernel counts
   it, since a join's park passes no flag `idle` (2.5). Bit 31 is set by a compare-exchange from the value
   just read (a plain store can put back `running` over a `done` the
   finisher stored meanwhile, and nobody wakes the joiner); the wait is
   `memory_wait` with that value; **after every return the joiner reads
   the word again** and parks again while the job has not ended (done,
   failed or cancelled): a wake can be
   stale, from the finisher of the job that held this record before (it
   wakes after its exchange, by which time that job's joiner may have
   returned and the record serve the next job), and a wait can return
   `interrupted`. The finisher (whoever ends the job: the thread that ran
   it, or the one that drops it at a cancel) stores the
   end state with **one exchange** and wakes only when the old value it
   returned had bit 31 (a load and then a store lose the bit set in
   between). **The exchange is the last thing the finisher does with the
   record** but the wake on its word's address: the result, the times,
   `worker` and `arenaBytes` are stored before it, and a `large` context
   is read and freed before it; after it the joiner may have returned,
   freed the record and spawned into it again, and a field read then is
   the next job's (probe `g3/joinword.mlx`, rule FINISH_LAST: the record
   already holds the next child). Probes `g3/joinword.mlx` (every interleaving) and
   `rt3/park.mlx`'s join round (host threads) take these rules out in
   turn: each is a hang, a join that returns early, or a read of the next
   job (G3-MODELS.md).

The round-1 rule (the awaited job run only by helping, then a park on a
job that might be unstarted) deadlocked at depth 32 x threads; probe
`rt2/claim.mlx` shows both. The limit of step 3 cannot hang anything: it
only decides between helping and parking on a job that is running.

**Scheduling a task.** `spawn` on a worker pushes onto its deque (LIFO for
the owner, FIFO for thieves). A thread that is not a worker takes an
**outside slot** at its outermost scope's start (16 slots, claimed by a
compare-exchange, given back at that scope's end): a deque of its own that
workers steal from, and slabs. **A thread that gets no slot** (all 16
taken) has no deque and no slabs: its tasks run inline at the spawn.
(There is no injection queue in S3; S4's groups, 2.5, have an inbox each
whose entries are slab records of the spawner.) A spawn on the main or
UI thread takes no lock while a worker is searching, and the parked
stack's word otherwise. A worker takes its own
newest; when empty it steals, in the order of distance (2.5), oldest
first, from workers and outside deques; then it spins (a window in
iterations, 2.5); then it parks.

**The park protocol.** The pool (in S4: each group of workers) keeps
`searching`, the number of workers that look for work, and a **parked
stack** of the workers that are parked, under one lock word; beside them
the pool word's `active` (workers that are neither parked nor retired)
and `blocked` (2.5). Every step below that is "then" has a full barrier
between its store and its load (a locked instruction; the deque's push
ends with a fence already, 2.4).

*A worker that found nothing*, after its spin:

1. puts itself on the parked stack with the value of its park word, is
   no longer `active`, and **then** leaves the searchers;
2. **looks at every deque once more** (and its group's inbox). If it
   finds a task it takes itself off the stack and is a searcher again; if
   a waker popped it meanwhile, the waker counted it in already;
3. parks: `memory_wait` on its park word with the value read in step 1
   (a wake that came since makes the call return at once) and its
   retire deadline (2.5).

*A push* (a spawn, a range job's split):

a. stores the task in its deque;
b. **then** reads `searching`. Not zero: a searcher will find the task
   (its step 2 comes after its leaving, which comes after this reading).
   Zero: it pops one parked worker, counts it active and searching, and
   wakes it. **No worker parked: the push makes the blocker's test
   itself** (2.5): when `active - blocked` is below the target and the
   pool's bound or grant has room, it starts a worker. The start is made
   with the stack's word held over the one `thread_create`, and the new
   worker is counted active and searching only when it exists: two pushes
   do not start two, and no push relies on a start that may still fail (a
   push that finds the word held waits for it, a `bounded` wait, and then
   sees a searcher or tries for itself).
   When none can be had (`too_many`, the grant used up) and **no worker
   is running a task** (`active - blocked` is 0), the pusher claims the
   task it just pushed and runs it inline, at the spawn. When a worker
   is running one, the task stays queued: that worker looks when its
   task ends.

*The last searcher that takes a task while more is queued* does step b
for the rest, so a wide start fans out as a tree (2.4).

*A park that times out* (the retire deadline): under the stack's word the
worker is either still on the stack, and then it takes itself off and is
counted out for good (nobody can wake it any more: a push after this
finds one worker fewer and starts one), or a waker has popped it, and
then it is woken. The one word decides, so a wake is never spent on a
thread that is on its way out. A retiring worker looks at the deques once
more before it ends and comes back if it finds a task; that look is not
what makes retirement safe (the model passes without it), it saves a
thread's end and the next one's start.

Why no task is stranded: of a push's reading of `searching` (after its
store) and a worker's second look (after its leaving), one sees the
other's store; a worker on the stack when a push finds no searcher is
popped and woken, and its park returns; a push that finds nobody to wake
starts a worker, or finds one running, or runs the task itself. The
probe `rt3/park.mlx` (0.2) runs the protocol on host threads with every
window held open, and each rule left out.

**Debug runs** (`MLX_THREAD_CHECK=1`, IF 7): the per-task reset poisons
what the task left; `std.heap`, through the closure's hook (3.2), keeps a
block freed by one thread on that thread's list, poisoned, until its next
task boundary or turn, so a stale write through a LOCAL address
(SMART-LANG O2 (a)) hits poison of its own thread and not another
thread's data; a crash report names the task whose arena holds the
faulting address (the registry has every arena's range);
`std.thread.Turns.turn` traps with unjoined by-reference tasks (2.6); a
large block the heap kept (3.5) is poisoned before it is handed out
again. On
Linux a frozen object's pages are read-only (`mprotect`); brixOS has no
protection for a range (0).

### 2.4 What a task costs

| Operation | In user space | Kernel entries (each under the one lock) |
|---|---|---|
| `task.scope` open and close | a struct in the frame; a link into and out of the enclosing scope's list when there is one (two uncontended lock words); for an outside thread one compare-exchange for its slot | 0 |
| `spawn` | the context copy (its size), a record popped from a slab's free list, a deque push (a store and a fence), one load of `searching`: tens of ns | 0 while a worker is searching, or all are busy; 1 `memory_wake` (and the kernel's IPI to a halted processor) when one is parked and none searches; 1 `thread_create` when none is parked and the pool may grow |
| a steal | a compare-exchange on the victim's deque and one on the job | 0 |
| `join` of a finished task | one load | 0 |
| `join` of an unstarted task | one compare-exchange, then the task itself | 0 |
| `join` of a task running elsewhere | helping, or spinning | 1 `memory_wait` only when nothing is runnable after the spin; then the finisher's 1 `memory_wake`, only when bit 31 is set |
| the arena reset, a task and a run of an each body | one store of the fill word (the poison loop in debug runs) | 0 |
| a `kernel` wait in a task | the cancel word read twice, a ticket stored, a link into and out of its scope's waiter list (two uncontended lock words); before K4 two adds on the pool word. In a task that was told of its cancel: nothing but the adds | the call itself |
| a cancel | a walk of the scope's descendants, parent's word held over the child's | 1 `thread_alert` for each task **that is in a kernel wait** under it; none otherwise. On Linux a signal each, and a look again every 10 ms while one is still in its call |
| a worker's park | the parked stack's word, a second look at the deques | 1 `memory_wait` |
| a worker started | its record in the registry | 1 `thread_create`; its two mappings come from std's cache (3.1), else 2 `memory_map` and 1 `memory_unmap` (the hole) |
| a worker parked, unparked | | 1 `memory_wait`, 1 `memory_wake`; the processor goes to the boot tables and back: 2 CR3 writes, an empty TLB after (1.6) |
| a worker parked 50 ms | its heap cache given back (3.5) | with more than 8 MiB above its mark: 1 waiting discard (IF 9.6), an IPI to each processor that runs the process, by then few; the heap's kept mappings older than that, unmapped |
| a worker retired (parked 1 s) | its mappings into the cache | 1 `thread_exit`; no unmap |
| timestamps | none by default; with `MLX_TASKS=1`, 3 user-clock reads (about 25 cycles each, 1.9) | 0 |

So a stolen spawn and join costs nothing in the kernel while the pool is
busy, and at worst three kernel entries, an IPI and two CR3 writes (a few
µs, serialized under the lock) when it was parked. The spin windows keep
the worst case rare. The guidance that goes into the docs: a spawned task
should carry at least about 10 µs of work when the pool may be idle and
about 1 µs when it is busy; millions of tiny tasks are what `parallel_for`
and its grain are for (2.7).

**A wide start** is not free at 256 processors: waking 255 parked workers
is 255 `memory_wake` entries (spread over the workers by the tree, but one
at a time under the one lock), 255 IPIs, and on each woken processor a
lock acquisition, a look for its thread (O(threads in use) until K2c) and
a CR3 write: on the order of a millisecond in all. So `parallel_*` wake a
worker only while the backlog is more than the awake ones take within a
grain, and work under about N x 10 µs does not get N workers.

### 2.5 Priority, energy, topology, load, and how a pool grows and shrinks

- **Priorities.** Interactive and normal deques per worker; a worker takes
  interactive first, and one normal task in every 32 picks so normal never
  starves. Background tasks run in a **background pool** (at most a
  quarter of the processors, kernel class background, energy efficient:
  efficient cores where the topology has them). The UI thread's tasks are
  interactive by default (std.ui marks its loop's thread).
- **Interactive tasks** run to completion like the others, so one pushed
  while every worker runs a long normal task would wait for the shortest
  of them. Two measures: **interactive headroom** (an interactive push
  that finds no idle worker unparks or starts one more beyond the target,
  within the grant), and a worker **raises its kernel class** to
  interactive while it runs an interactive task (one `thread_set` a change
  of class, not a task; K4).
- **Energy.** Three modes (`Config.energy`, default balanced). The spin
  window before parking is counted in `@pause()` turns until the user
  clock exists (1.9) and in µs after: *performance* 4,096 turns / 50 µs,
  and a worker woken for every push that finds none idle; *balanced* 1,024
  / 20 µs, another worker woken only when the backlog exceeds twice the
  active workers; *efficient* 256 / 5 µs, work packed onto the workers of
  one package (and SMT siblings), the far ones parked first. Workers pass
  the mode to the kernel (`thread_set`), which places by it (1.6).
- **Topology.** Workers get a soft preference for a domain (`thread_set`)
  spread evenly over the domains. Steal order: the SMT sibling's worker,
  the same cache group, the same package, the same domain, then other
  domains by SLIT distance; random within a level. Local thefts take one
  task, remote ones half the deque. **A theft of half is that many
  steals**, each a compare-exchange of `top` by one (gate G3's
  follow-up, G3.8): never one compare-exchange from t to t + n, since
  the owner's pops take the indices above `top` without one, so such a
  theft can take entries the owner popped meanwhile, and `top` passes
  `bottom` (probe `g3/deque.mlx`, rule HALF_SINGLE). The entries go to
  the thief's own deque as they are (index and generation) and are
  claimed when taken from there (HALF_CLAIMS).
- **Choosing processors per scope** (`task.Options`, IF 5.1: kind, domain,
  affinity): workers are grouped by kind and domain (their kernel
  preferences), and the scope's tasks go to that group's inbox (entries
  that are slab records of the spawner, 2.3), which only its workers
  take; each group runs the park protocol with counts of its own. The
  pool's bound and grant are all groups' together, so **a start for one
  group that finds them used retires a parked worker of another group
  first** (pops it from that group's parked stack, counts it out, wakes
  it to end) and then starts its own (gate G3's follow-up, G3.9). The
  worker told to end is counted out at once but its thread ends a moment
  later, so for that moment the pool has one thread above its bound;
  under the kernel's bound or a grant the start can then get `too_many`,
  and what it does then is not yet written (the models count threads,
  not their ends). Without it a group whose worker blocks while its task is queued starts
  nothing as long as another group's idle workers hold the bound, and
  their retirement redoes no test: the task waits for ever (probe
  `g3/work.mlx`, scenario B, rule RETIRE_OTHER). That rule alone is not
  enough (the check of the follow-up, G3.13): when the other group's
  worker is still running at the blocker's test there is nobody parked
  to retire, and when it parks later nobody tests again (scenario C,
  STUCK). So **a worker that parks while the pool is at its bound,
  after its second look found nothing, reads the other groups' WORK
  and counts** (after its push onto its stack, a full barrier between:
  the pair with the blocker's raise of `blocked` and its reading of the
  stacks); when a group has WORK set, too few running and nobody parked,
  the worker takes itself off its stack, is counted out and starts a
  worker of that group instead of parking (rule PARK_TESTS; with both
  rules scenarios B and C pass). The other choice, a retirement that
  redoes every group's test, ends B and C alone, a retire deadline
  later (`g3/work.mlx`'s variant `retire_tests`). Either way a group's
  task queued while the bound is held by other groups' **busy** workers
  waits until one of them parks, not until it "returns" (a returning
  worker does not take another group's inbox).
  A hard affinity gets a
  pinned worker of its own (made on demand, at most 8 at once): the
  expensive option, documented so.
- **Memory near the worker.** A new thread writes its own thread block and
  fill word (3.1), so the first touch of every page of its stack and arena
  is its own. Tasks spawned by a task go to its worker's deque: the data
  its parent just wrote is near. Frames by domain are the kernel's K5;
  until then this keeps a worker's pages in its caches, not in its domain
  (8.3).

**Dynamic pools.** A pool's threads are *counted* threads (flag 4 of call
86). Their number moves with the work:

- **Growing.** A worker is started by a push that finds none searching
  and none parked while `active - blocked` is below the target (2.3, step
  b): that covers the first worker, one more for each push while the pool
  is below its target, and a **spare** for each worker that waits in the
  kernel, whether the work came before the wait or after it. Beyond
  that: headroom for interactive work; a pinned worker for a hard
  affinity.
- **Shrinking.** A worker parks with a deadline. One whose tasks left more
  than 8 MiB touched above its mark wakes after **50 ms** parked, gives
  those pages back (IF 9.6) and parks again: by then most of its siblings
  are parked too, and a parked worker's processor is on the boot tables,
  so the waiting discard (1.7) interrupts few. After **1 s** parked
  (`Config.retireMs`) it **retires** (2.3: the parked stack's word
  decides between that and a wake): it leaves the registry, gives its
  chunks and its heap cache back, and ends; its mappings go to std's
  cache (3.1) with their pages discarded. A pool with no work has no thread, no periodic wake-up
  and no slot in the kernel's table; the next push starts a worker again
  (one `thread_create`, no map).
- **The budget.** Thread slots are the kernel's (1.1), and one pool's own
  wishes (255 workers, spares, a background quarter) times nine programs
  would fill the table at 256 processors. With K4 the kernel hands every
  watched pool a **grant** through its pool block (call 101, 1.2): the
  system's budget of counted threads, **8 x processors**, divided among
  the watched pools, at most 2 x processors for one. `thread_create` of a
  counted thread beyond the grant answers `too_many`; when a grant falls
  (another program's pool appeared), parked workers retire at once and
  running ones after their task. A pool is watched from its first worker
  to its last one's retirement. A grant of 0 is the inline mode of 2.3:
  every task at its spawn, every each body on the caller with its reset
  a run, so the program is correct and serial and takes no more arena
  than with workers. **Before K4** (S3 alone) a pool bounds itself: all its
  threads together at most 2 x allowed processors, and `too_many` from the
  kernel (the table's or the process's bound, 1.1) stops its growth and is
  reported (6.1).
- **Who acts when workers block.** The pool word (in the pool block) is a
  u64 of four u16: `active` (workers that are neither parked nor
  retired), `blocked` (workers inside a `kernel` wait or parked in a
  join), `target`, `flags`
  (WORK: a push sets it; a worker clears it in step 1 of its park, before
  its second look, and sets it again when that look finds a task; so a
  set bit can be stale, which costs a spare that finds nothing, and a
  clear one cannot hide a task: a blocker's test can read it clear
  while a task is queued, but only while the worker that cleared it has
  its second look to come, which finds the task. Probe `g3/work.mlx`,
  scenario A: a push that does not set it, a clear after the second
  look, a look that does not set it again: each lets a test read it clear with a task queued and no second look to come, which the model checks at every test, and each hangs). **`kernel` waits and a join's park**
  count (a join's park since SMART-THREADS 3.6 #10, the critic's H1: a
  worker parked in a join runs nothing until the job it waits for ends,
  which may sit in a kernel wait; counted as running, it left queued work
  with nobody below the pool's bound; probes `crit3/joinpark.mlx`,
  `g3/joinword.mlx` and `rt3/park.mlx`'s join round). A lock's wait and
  an idle park do not, or 255 workers behind one mutex would start
  spares up to the grant; those are the word waits that pass flag `idle`
  (IF 8, call 90), and a join's park does not pass it. Two threads make the same test,
  `active - blocked < target`, each at the moment it changes what the
  test reads: **the thread that is about to block** (std's wrapper, 2.6,
  raises `blocked` before the call and lowers it after; when the raise
  leaves too few while WORK is set, it wakes a parked worker or starts a
  spare before it blocks), and **the thread that pushes** (2.3, step b).
  No running thread is needed to notice either way. **What is not covered:** a pool at its bound (or its grant) whose
  workers all wait in the kernel starts nothing; a task pushed then runs
  inline when its pusher finds nobody running, and one queued before
  waits for the first worker to return. Its wait ends when the call
  does, unless the other end of that call is the queued task itself
  (a `kernel` wait whose other end is this program: SMART-LANG O4). Nor
  is a task that help (2.3, step 3) or an inline run put on the stack
  above the frame its `kernel` wait waits for: that one hangs at any
  size of the pool.
- **With K4 the kernel counts instead** (call 101): every counted thread
  that blocks in a call that is no idle park is in the block's `kernel
  blocked` word, whether std saw the call or not (C code, raw calls in
  `unsafe`); when `active - kernel blocked < target` with WORK set, the
  kernel adds one to the block's spare word (the kernel alone writes it,
  1.2) and wakes a waiter of it. The
  kernel cannot start a thread, so std keeps **one spare parked ahead** on
  that word while the pool has work and its grant has room: a spare parks
  with the value it read (a bump meanwhile makes the park return at once),
  and a woken spare's first act is to start the next one. std's wrappers
  then leave the counting to the kernel, and a push reads `kernel
  blocked` for its test, so nothing is counted twice and
  nothing is stranded for want of a parked spare. On Linux, and before
  K4, std's own counting is all there is: blocking it does not see holds
  its worker until it returns; work waits behind it but is not lost.
- **Load.** A worker that is about to search compares, at most every 100
  ms, the machine's busy time (`system_info`, `system_topology`) with the
  pool's own; when other programs keep the machine busy the target drops
  instead of oversubscribing. Only a pool that has work does this: nothing
  wakes up to sense load in an idle program.

### 2.6 Structured concurrency and cancellation

- **Scope** (IF 5.1: sealed, non-copyable, in `scope`'s frame, handed out
  as `*const Scope`; its state is `@shared` places): its unjoined tasks (a
  count and a list of jobs), its Safe Threads, the first error (a
  compare-exchange), a count of further errors, the cancel word, a
  deadline, its options, the opener's outside slot; and its place in the
  **scope tree**: a parent, a list of children and a list of tasks that
  wait in the kernel, under one lock word. Leaving the
  scope, by return or by `try`, cancels it when an error is set, then
  joins every task (the join rule) and every thread (below). Nothing can
  outlive it: no task leaks, no thread leaks.
- **The tree.** A scope's parent is the scope the opening thread is in:
  the thread block's `currentScope` (3.2), which is the scope of the task
  the thread runs, or the scope whose body it executes, or the node of the
  Safe Thread it is. `parallel_*` and `pipeline` open a scope of their
  own, so they are in the tree too. A child links itself into its parent's
  list when it opens and out when it closes (it closes first: its frame is
  inside the parent's extent), each time under the **parent's** word.
  **The tree's lock words nest top-down**: a walk holds a scope's word
  while it takes a child's, because the child's frame lies in another
  thread's stack and is there only as long as the child cannot unlink.
  A closing or opening scope takes its parent's word and holds none of
  its own, so the order is parent before child everywhere and a walk
  holds as many words as the tree is deep. They are inner words of
  std.task (held over stores and list links, never over a wait or a call
  out), not leaves in IF 6's sense: one is taken under another.
- **Cancellation** is cooperative, with controlled cleanup. It is set by a
  task's error (fail fast), the body's error, the deadline or
  `Scope.cancel`. **A cancel marks the scope and every live descendant**:
  whoever sets the scope's cancel word (a compare-exchange: one thread
  wins and is *the canceller*) walks the tree below it top-down, setting
  each descendant's word. A scope that opens during the walk is either
  seen by the walker or sees the word at its link; one of the two always
  happens, under the same lock word. So `task.checkpoint()` is one load:
  the cancel word of the thread's `currentScope`. Then:
  - tasks not started are dropped where they are taken (the context's
    `drop` runs on the taking thread); `parallel_*` stop handing out
    chunks;
  - running tasks see it at `checkpoint()`, between chunks, at every join
    (`Error.Cancelled` from a task that stopped), and in `kernel` waits.
  - **A cancel is delivered to a task once.** Wherever std hands
    `Cancelled` to code that runs under a cancelled scope (a check point,
    a `kernel` wait, a `sibling` wait of a thread, a `join`, a
    `parallel_try`, a nested `scope`'s result) it sets the **told** byte
    of the running task (in the thread block, saved and restored with
    `currentScope` where tasks nest on one stack); `Scope.cancel` sets it
    for its caller, who knows. Mlx has no `catch`, so what a told task
    still runs is the error's way out: `defer`, `errdefer`, `deinit`. For
    that code a wait is a plain wait: **a `kernel` or `sibling` wait of a
    told task is made, not refused**, and a scope it opens (a
    `parallel_for` in a `deinit`) is a root of its own: not linked into
    the tree, so neither started cancelled nor marked by a walk, and
    without the deadline that has passed. So
    a buffered file's last flush, a rollback over a socket, a line on
    the error stream and the body's own message after `s.cancel()` go
    out. `checkpoint()` itself keeps
    answering `Cancelled` (it is a question). What bounds a told task:
    nothing of the runtime's for a task (a task that waits for ever in
    its cleanup keeps its scope, like one that loops without a check
    point; `MLX_TASK_CHECK` reports a cancelled task in a wait over 100
    ms); `Options.stopMs` for a Safe Thread.
  - **A `kernel` wait under a scope** (a task's, a scope body's, a Safe
    Thread's), while the task has not been told. std's wrapper
    (`std/src/task/waits.mlx`; std.net and the others come to it by
    std.sync's hook `park.underScope`, which the first scope sets and
    which is null in programs without std.task; IF 5.1a says which calls
    come): (1) reads the cancel
    word; (2) stores a fresh **ticket** (the next value of a process-wide
    count, never 0: one atomic add, so that no two waits that are open at
    once share one, on whatever thread's block they stand) into the
    block's `waitWord` and links the block into its
    scope's waiter list; (3) reads the cancel word again; (4) makes the
    call; (5) clears `waitWord` and unlinks. Set at (1) or (3), it returns
    `Error.Cancelled` without the call and the task is told. The
    canceller, during its walk, copies each marked scope's waiters out
    (thread id, the address of the wait word, the ticket) and then
    sends `thread_alert(id, &block.waitWord, ticket)` (99) for each. (A
    waiter that links after the copy reads the cancel word at (3), which
    was set before the copy.) The kernel compares word and ticket when
    the alert is sent and again at the wait (1.3): a thread between (3)
    and (4) keeps the alert and its call returns `interrupted` at once;
    one whose wait is over has cleared the word, and the alert is
    dropped; one that has ended is `not_found` by its id's generation,
    also when its mappings serve another thread by then (3.1). On
    `interrupted` the wrapper looks at its
    cancel word: set, `Error.Cancelled`; not set (an event), the call is
    made again with a new ticket. An alert is never taken by a lock's or
    the heap's wait on the way (1.3).
  - **The deadline** needs no timer thread: `checkpoint()` compares the
    user clock when its scope has one (a flag; a child takes the nearer of
    its own and its parent's); the wrapper gives a `kernel` wait the
    nearer of its own deadline and the scope's and cancels the scope when
    that one passed; the scope's own join parks with it.
  - **`bounded` waits** are not check points: they end on their own (2.8).
  - **`sibling` waits of threads** (std's Channel, Condition, Event,
    Latch, Semaphore, and `Thread.join`): a **parking lot**. The waiter's
    park record lives in its thread block (a park word, a state WAITING /
    GRANTED / CANCELLED, the object, links); it is linked into the
    object's wait list (under the object's lock word) and the thread parks
    on its own park word. A grant (a send, a signal) moves the state
    WAITING -> GRANTED by compare-exchange and wakes the park word; a
    cancel moves it WAITING -> CANCELLED and wakes it. Exactly one of the
    two wins: a granted waiter returns normally (and sees the cancel at
    its next check point); a cancelled one unlinks itself, returns the
    operation's `Cancelled` and is told. One code path on both systems.
    **The canceller reaches a Safe Thread's park record through the
    thread's node, under the scope's word** (below), never through a
    block address it kept.
  - **Linux**: the alert is a thread-directed signal (`tgkill`, a
    std-reserved real-time signal, an empty handler without
    `SA_RESTART`); EINTR goes through the same wrapper. A signal that
    lands between (3) and (4) is lost. **The canceller confirms**: after
    it sent, it looks at the waiters it copied again, first after a short
    spin and then after 50 us, doubling to 10 ms, and sends again to each that is still
    linked with the same ticket; it goes on with its own work when none
    is. It is the thread that set the cancel word, whichever that is (a
    worker whose task failed, the body in `Scope.cancel`, a task that
    found the deadline passed), so the duty never rests on a thread that
    may be parked (the scope's owner may be the lost waiter itself). A
    waiter cannot outlast it: steps (2) to (5) are a straight line, and a
    signal that finds it in the call ends the call.
  - Cleanup is the error's path through `defer`/`errdefer`/`deinit`;
    unstarted tasks run `drop`, unjoined results the result drop (IF 2.3).
- **Errors** go to the parent: a task's `!T` comes back at `join`; an
  unjoined task's error is the scope's (IF 5.1). **An unjoined Safe
  Thread's error follows the same rule** when the thread returned it
  before its scope's end asked it to stop: it is the scope's first error
  (fail fast: the scope is cancelled) or, for `scopeAll`, counted. What a
  thread returns after the scope's end cancelled it is the answer to that
  stop, usually `Cancelled`, and is dropped: a scope whose long-lived
  threads are stopped by its end returns its body's value. The others
  are counted (`Scope.failed()`) and reported (6).
- **Traps are not errors.** A checked arithmetic or bounds trap ends the
  process (SMART-LANG O1); std.crash's report says the task, its spawn
  site and its parents' spawn sites, beside the thread's stack. A
  contained mode is the owner's decision (8.3).
- **Safe Threads on a scope** (`Scope.thread`, 3.1) are nodes of the same
  tree, records in the shared heap that the scope owns: scope `s`'s end
  cancels the thread's node (its check points, its
  parking-lot wait, an alert for its kernel wait, every scope it has
  open) and joins it with a deadline (`Options.stopMs`, default 5,000). A
  thread still running then is named in a report (its name and spawn
  site) and **the process ends**: bounded, never a hang, and stated as
  what "guaranteed cleanup" means there (8.3). **A thread's end marks its
  node ended, under its scope's word, before its mappings go to the
  cache** (3.1): a canceller reads the node under the same word and
  changes the park record's state only while the node is live, so a
  cancel never reaches a later thread that was started on the same
  mappings. (The wake that follows is made after the word is let go; at
  the worst it is a wake without a cause for that later thread, which
  every park takes.) A
  program's long-lived
  threads live in a scope its `main` opens; `_start` stays as it is.
- **Turns.** `std.turns` is the main thread's and the closure's, unchanged
  (IF 4, T4; IF 11, decision 2): the compiler keeps it out of every thread
  entry and out of scope bodies whose tasks read by reference (E7015).
  Threads and tasks turn their own arena with `std.thread.Turns` (IF 5.2),
  which works on `@arena()`; `begin` inside a task takes its mark above
  everything the task received. Its one run-time check, under
  `MLX_THREAD_CHECK=1` only: `turn` traps when the calling thread has
  unjoined tasks that captured by reference (`block.liveTasks`). The std
  library code that turns inside and that a task can reach
  (`std/src/crypt/yescrypt.mlx`, `shacrypt.mlx`) moves to
  `std.thread.Turns` in S3 (SMART-LANG V10).

### 2.7 `parallel_*`, channels, pipelines

The signatures are IF 5.1 (`parallel_for`, `parallel_for_at`,
`parallel_try`, `parallel_range`, `parallel_reduce`; the items' type is
sendable). What the runtime does:

- **Lazy binary splitting**: a range job keeps the lower half and pushes the
  upper half while its range is above the grain *and* a thief is looking
  (its deque is empty or a searching worker exists).
- **The grain.** `Options.grain` when it is not 0. Else, until the user
  clock (K2b, C0): `max(1, n / (8 x (workers + 1)))` items; no clock read.
  After: the first chunk of a call is timed with `@cycles()`, chunks aim
  at about 50 µs, re-measured every 64 chunks. Under the grain the body
  runs on the caller (a 10-item loop costs no thread). The grain decides
  how work is cut, never how much arena it takes: the fill word goes back
  after every run of the body (2.3).
- **Items are disjoint**: a slice's elements are handed out as distinct
  `*T`, one a run, while the caller is blocked in the call and runs chunks
  itself.
- `parallel_reduce`: per-chunk partial results combined in the tree order
  of the splits; deterministic for associative operations, order-sensitive
  float sums documented.
- `parallel_try`: the first error cancels the call's scope; the call
  returns it after every chunk ended.
- **`Channel(T)`** (IF 5.1): a bounded MPMC ring of sendable `T` in a
  block of the shared allocator. `send`, `receive` and `next` are
  `sibling` waits (the parking lot, cancellable, threads only);
  `trySend`/`tryReceive` exist for copyable items (SMART-LANG V5).
  `deinit` drops what is left (the count is reported as lost ownership).
  Channel operations never help.
- **`task.pipeline`** (S4; IF 5.1, IF 11 decision 14) is how tasks form a
  pipeline without waiting on each other (the token pipeline of TBB's
  design): `p.stage(mode, body)` copies each stage's context into the
  pipeline's record; `p.run(source)` calls the source on the calling
  thread until it returns null and runs each stage per item as a task. A
  serial stage takes items in their input order (a ticket an item); at
  most 2 x workers items are in flight (the tokens). An item that
  is not yet next for a serial stage waits as data in that stage's queue,
  never as a thread, so no stage waits on another.

### 2.8 Deadlocks: what the API prevents, what is diagnosed

**Prevented**, at compile time (SMART-LANG 5.10: D1 E7016, D2 E7017, D3
E7018) with a run-time check behind each (IF 7):

1. **Join cycles and pool starvation.** Joins form a tree (a `Handle` is a
   borrow of its scope and no task can capture it, SMART-LANG 5.7), and by
   the join rule (2.3) a join never waits for a task that nobody runs.
2. **Waiting for a buried or threadless sibling.** `sibling` waits are
   refused in task code (D3; the `taskDepth` trap).
3. **A lock holder that waits.** No `join` and no `sibling` wait while a
   guard is live (D1; the thread block's held count, checked at every
   join and sibling wait: one compare). So a wait for a lock ends when the
   holder's critical section ends. `Condition.wait(guard)` releases that
   lock while it waits, so that guard does not count. std's internal locks
   are inner locks: the heap's and the tiny pages' are leaves (nothing is
   taken or waited for while one is held); the scope tree's words nest
   top-down and hold nothing but each other (2.6); the pool's stack word
   is held over stores and, for a start, one `thread_create` (2.3).
4. **Lock-order cycles.** `Mutex(T, level)`: a lock at a level not above a
   held one (D2; the thread block keeps the held levels, one compare a
   lock; foreign threads, 3.2, skip it).
5. **Once and Lazy.** An initializer runs under a leaf guard (IF 4, T1):
   its set of kinds must be empty at compile time, and the held count
   makes a join or sibling wait inside it trap.

**Not prevented** (SMART-LANG O4, said in the diagnostics' help texts):
sibling-wait cycles among Safe Threads; spin waits on try-operations; a
`kernel` wait whose other end is this program (under a guard it is allowed
and reported when it takes over 10 ms); raw and `unsafe` code (`PiMutex`,
`RawThread`, C).

**Diagnosed** (`MLX_TASK_CHECK=1`, off by default): every waiting
operation records waiter, object and owner in a wait-for graph; a checker
thread (there is none without the variable) looks for cycles every 100 ms
and writes a report (the tasks and threads, their sites, the objects, the owners) to
stderr and to Observatory (6.2); also lock holds over 10 ms, tasks queued
over 100 ms, a kernel wait inside an interactive task, a scope still
running at its deadline.

---

## 3. Safe Threads in std

### 3.1 A thread with its own arena: `std.thread`

The API is IF 5.2 (the raw layer, `Turns`) and IF 5.1 (`Scope.thread`,
`Thread(T)`); SMART-LANG 5.11 has the example. Two ways to a thread:

- **A Safe Thread** is started on a scope: `s.thread(T, options, body)`
  with a `@Thread` block (captures by move or copy, a sendable result).
  Its handle `Thread(T)` is a borrow of the scope with no `deinit`; the
  scope's end cancels and joins it (2.6). There is no free-standing safe
  spawn in the first version (SMART-LANG V3): a handle that owned its
  thread would leak the thread from a struct field, because `deinit` does
  not run for fields (0).
- **A raw thread** is `std.thread.spawnRaw(start)`, an `unsafe fn` (4.1).
  std's own threads (pool workers, the reporter) are raw threads inside
  std.

What std does for either:

- **The memory** is IF 9.1: two mappings a thread, the stack and then the
  arena with its 4 KiB header (the thread block) and the thread-local area
  above r15. std's part of the guard: it maps the stack 64 KiB larger and
  unmaps the low 64 KiB (nothing was touched there, so nothing is held and
  nobody is interrupted). The stack is `Options.stackSize` rounded up to a
  power of two, 1 MiB when 0; pool workers get 8 MiB (2.3). The arena,
  r15 - r14, is the least 2^k + 8 (k from 16 to 46; the 8 is the fill
  word's) that is at least `Options.arenaSize`: 64 KiB + 8 to
  64 TiB + 8, 1 GiB + 8 when 0 (IF 9.1); pool workers take the default
  (IF 9.6). On Linux the
  hole is 64 KiB of `PROT_NONE`.
- **Mappings are kept, not unmapped.** The kernel never places a mapping
  where one was (1.8), so a thread whose mappings went at its end took
  1 GiB + 1 MiB of addresses for good: 114,567 threads in a process's
  life, 19 minutes at 100 a second (the critic's `rc1/churn.mlx`). std
  keeps a **pair record** for every pair it mapped (in the shared heap:
  the stack's and the arena's bounds, the id word, the exit word) and a
  cache of the pairs whose thread has ended, by stack size and arena
  size. A spawn takes a pair of its own two sizes from the cache before
  it maps one, never a pair of another: a large pair given to a small
  ask is not there for the next large one, which must map one more (two
  arenas of 64 TiB do not fit), and a small one does not hold the ask.
  Both sizes are powers of two, so a process has few classes (31 arena
  sizes at most). A spawn whose arena mapping fails unmaps the stack it
  mapped for it (nothing ran there) and answers `OutOfMemory`. An ending
  thread gives back what it touched beyond 64 KiB of each mapping with a
  waiting discard (1.7; at most two calls, and for a retiring worker few
  processors still run the process; on brixOS the kernel gives a range
  back by the page tables that are there, K2's `Process.giveBack`, so
  the discard of a large arena costs what was touched, not its length),
  **marks its node ended under its scope's word when it
  is a Safe Thread** (2.6: from then on no canceller touches its block),
  takes its arena out of the registry, puts its pair into the cache, and
  calls `thread_exit(value, 0, 0)`; the pair is taken again only once its
  exit word reads 0 (the thread is off the stack). The contents of a reused
  arena are stale bytes, as after any `turn`; the new thread writes the
  header. **What remains**: the pairs a process holds are as many as its
  threads were at once in each size class (at most the process's bound,
  1.1: about 0.6 TiB of addresses at the default sizes, a larger arena
  its own size more, and 1,152 regions at 256 processors), never more by
  coming and going. Larger arenas meet the 112 TiB of placed addresses
  first (K2): past them a spawn that finds no pair of its sizes answers
  `OutOfMemory`. Threads on memory their caller gives
  (`Start.stack`, `Start.arenaBase`) are the caller's to keep.
- **The new thread writes its own block.** The spawner hands over a start
  block in the shared heap (the entry, the copied context of IF 2.3, the
  options, the pair record, the result slot) and writes nothing into the
  new arena: the thread's entry writes its fill word, its thread block and
  its thread-local image (IF 9.2). So every page of a thread's stack and
  arena is first touched by that thread (2.5), and the spawner's processor
  holds no translation of them.
- **Its own arena from the first instruction** (IF 9.2): on brixOS the
  96-byte start record sets r14 and r15; the entry then calls
  `@arenaSwitch` with the same values on both systems, so one entry serves
  both and the compiler's gate for the frame probe (IF 9.1) is met on
  brixOS too.
- **Join.** On both systems a thread's end is its **exit word**: the
  kernel writes 0 and wakes it. `RawThread.join` waits on the word; no
  handle is needed. `Thread(T).join` is a `sibling` wait on the parking
  lot (cancellable: the thread grants it when its body returned), then the
  short wait for the exit word. The result and the thread's node are in
  the start block, which the scope frees after the join. A second `join`
  traps, as a `Handle`'s does (IF 7). A result or an error nobody joined:
  2.6.
- **A Safe Thread that does not stop.** The scope's end waits
  `Options.stopMs` (5,000 when 0) after the cancel, which all its threads
  get at once; then std.crash writes a report naming the thread and its
  spawn site and the process ends (`crash.failWith`, `process_exit`,
  status 70). Cleanup is guaranteed up to that: a thread
  that never reaches a check point cannot be made to (8.3).
- **aarch64**: IF 9.4: no std threads before L11.

### 3.2 The thread block, and who a thread is

The thread block is std's per-thread state. For a std-made arena it sits
in the arena's header (IF 9.1); the main thread's is a static. Laid out by
cache line so that the fill word, written by every allocation, shares its
line with nothing:

| Line | From r14 | Contents | Written by |
|---|---|---|---|
| 0 | +0 | the fill word, alone | the owner, every allocation |
| 1-2 | +64 | registry key (r14) and the arena's end (r15: an arena's size is the thread's own, IF 9.1), stack bounds, native id (asked of the kernel once, at the thread's start: `std.thread.id()` is a load); held lock levels and count; `taskDepth`, `liveTasks`; `currentScope`, the current job and the **told** byte (2.6), saved and restored together where tasks nest; outside slot; the mark of `std.thread.Turns`; crash context; the debug heap's freed list | the owner only |
| 3 | +192 | park word and park record (state, object, links); `waitWord` (the ticket of a kernel wait) and its link in a scope's waiter list | the owner; wakers and cancellers |
| 4 | +256 | exit state; the current job's id for Observatory's sampler | the owner; read by others |
| 5-10 | +320 | the heap cache (3.5, S3): a list head and a count for each of the heap's 22 classes | the owner only |

The block is a sealed type of `std.thread`'s home (2.3); what std.task
and std.sync keep in it they reach through its `pub unsafe fn`s.

**Who a thread is**, `std.thread.current() -> ?*Block` (null: a foreign
thread):

1. While no std thread was ever started (a count), the candidate is the
   main block; after, `@arena().0` (r14) is looked up in the **registry**,
   an open-addressing table of registered arena bases (8,192 entries,
   written at a thread's start and end under a lock, read with acquire
   loads); not found: foreign.
2. The candidate's stack bounds must hold `@frameAddress()`; otherwise:
   foreign. The main block's bounds are fixed once (a `Once`) from what
   does not move: on brixOS the start stack of the native interface, 8 MiB
   below its fixed top (`process.mlx:63-64`; `brix.xml` states both with
   call 67); on Linux the **end** of the mapping that holds the start block and
   `RLIMIT_STACK` below it (`getrlimit`; with no limit, 1 TiB). Not the
   `[stack]` mapping's start as first read: that is only as low as the
   stack has grown so far, and a main thread that recursed deeper later
   would turn foreign (probe `rt2/mainstack.mlx`).

About ten instructions, asked only where per-thread state is needed: a
scope's open and close, a typed lock (levels), a check point, a `kernel`
or `sibling` wait, a turn of `std.thread.Turns`, a crash report. Never on
an arena allocation, and never on a heap allocation through the plain
`Allocator`; on one through `std.mem.shared` (3.5, S3) and in debug
runs. The probe `rt/identity.mlx`
(0.2) builds exactly these pieces in today's language.

**Every case that would share one block is foreign, not shared:**

| Case | r14 then | Result |
|---|---|---|
| two raw threads on one arena the caller gave (`Start.arenaBase`) | the same | they register one block: the stack check gives it to its owner, the other is foreign |
| aarch64 before L11 | one global arena (a global, not a register) | no std threads (IF 9.4): only the main thread passes the stack check; raw threads are foreign |
| raw `@spawnThread` children (h264, h265 and the splash until S3; mlxlibc's) | the parent's arena | registry empty, main block, stack check fails: foreign |
| an export of a linked program entered on a std thread or a C thread (IF 9.5) | the main arena, reloaded (`labels.mlx:81-87`) | main block, stack check fails: foreign |
| an export of a plugin (per-call arena, `labels.mlx:101-138`) | an arena of the call, unregistered | not in the registry: foreign |
| an upcall handler on brixOS's upcall stack | the interrupted thread's | that block's stack check fails: foreign (it must not use the thread's state, which it interrupted) |

**A crash report** looks up the *faulting* registers (r14 and rsp from
the upcall's or the signal's context record), not its own: its handler
runs on another stack, so its own lookup would say foreign, while the
faulting thread's block names the task and the worker.

**A foreign thread** takes std's global, locked paths: the heap without a
thread cache, no lock levels (its locks still lock), the crash context of
the process, its id from the kernel (`thread_self`) at each ask;
`task.scope` runs its tasks inline at their spawn with no reset (2.3);
`task.checkpoint` never cancels. Two threads never use one block.

**The compiler's closure** (IF 1: std.heap, std.turns, std.crash,
std/bootstrap and the others of `codemap.layers:6-18`) cannot use
`@arena()` for two compiler generations, so where it needs the block
(std.crash's per-thread context, the debug heap) it reaches it through a
hook, `pub var threadBlock: ?fn() -> usize` (THREADS.md 2.7-2.8), set when
std.thread is first used and null in every program that never uses it:
today's behaviour, one load and a branch where a hook is consulted. Not
`@threadPointer`: a static std program on brixOS never sets FS, and in a
linked program FS is the C library's (IF 9.3).

### 3.3 The four memory classes in std, on the arena architecture

The types, their markers and their members are IF 5.3. The classes:

| Class | std types | Enforced by |
|---|---|---|
| LOCAL | the thread's or task's arena values and frames; `std.ArrayList` and every container that keeps an `Allocator`; `Handle`, `Thread`, `Guard`, `Turns` (`@local`) | the default; SMART-LANG R2 keeps it home |
| SHARED | `Mutex(T, level)`, `RwLock`, `Atomic`, `AtomicOwner`, `Once`, `Lazy`, `Condition`, `Latch`, `Event`, `Semaphore`, `Channel`, `Shared(T)`, `Scope` | `@shared` places; R7 |
| TRANSFERABLE | `Box(T)`, `std.owned.List(T)` (over a `SharedAllocator`); **`Region`** | `@owned` inside a non-copyable type; R3 |
| IMMUTABLE | `Frozen(T)`, `FrozenSlice(T)`, never-written globals and constant data; **`FrozenRegion`** | `@immutable`; R6 |

The arena-native forms:

- **`Region`**: a chunk list from the pool's chunk cache (the page
  allocator when there is no pool), bump-allocated like an arena.
  `alloc(T)` takes plain `T` and gives `Ref(T)` offsets, so a region holds
  no address and is sendable by construction. A task builds a large
  result in a region and returns it: the joiner gets the chunks with no
  copy. Freed whole: the chunks go back to the cache, no unmap.
- **`FrozenRegion`**, `region.freeze()`: immutable, one atomic count for
  the whole region instead of one an object; the last handle gives the
  chunks back. Many tasks or threads read one large structure with no
  per-object counting.
- **Between processes**: a region made of memory objects
  (`Region.initShared`, `brix.xml` n=18: an object has up to 64 MiB; the
  region's directory stays the process's own memory) moves to another
  process with `sendTo(channel, note)`, four objects a message, and is
  taken in with `Region.receiveFrom`: std unmaps its own views first, and
  the unmap of an object's mapping returns only once every processor has
  answered (1.7); then `channel_send` moves the handles with their
  rights. The sender can no longer write what the receiver now owns.

Two honest limits. Values in a region link by offsets, not addresses (an
address into it would be LOCAL); data with ordinary pointers crosses as a
heap owner (`Box`, `owned.List`) or by copy. And **`deinit` does not run
for a field, an element or a payload** (0): a `Channel`, a `Mutex(T)`'s
contents or a `Box` kept in a struct field leaks its memory when the
struct goes, as in sequential Mlx. What must not leak cannot be put
there: a `Guard` is never a field (E7011), and a thread belongs to a
scope. At module level a `Channel` or a `Shared` lives in a `Lazy` (its
`init` allocates and can fail, which no module-level initializer can; IF
5.3, `Lazy.tryGet`); std's own module-level channels (the reporter's,
6.2) are written so.

### 3.4 `std.sync`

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
  `tinypage_allocator.mlx:141-156`, `debug_allocator.mlx:143-158`,
  `diagnostics.mlx:453-471`). They stay as they are, waiting through
  the seam (the heap's stops calling Linux's futex directly); the
  closure's once flags stay a state word with a compare-exchange
  (`heap.mlx:69-86` is the pattern; a loser waits through the seam). In
  a process with threads the heap's lock first looks at its word a few
  dozen times before it sleeps: plain loads in a counted loop, **no
  `@pause()`**, which is a C0 builtin and may not appear in a closure
  module for two compiler generations (IF 1, IF 3;
  `tools/check_bootstrap.sh` would fail), so `std.sync.Lock` is not for
  these modules.
- **The word layer for everything else** (S1): `std.sync.wait`, `wake`,
  `move` (`unsafe fn`; `wait` is `blocking(raw)` from L1) over the seam.
- **Untyped** (S1), outside the closure only: `Lock` (0 free, 1 held, 2
  held with waiters; spins about 100 `@pause()` turns, then waits),
  `Once` (`callFn` until L5), the parking lot of 2.6.
- **Typed** (S2, after L4): `Mutex(T, level)`/`Guard`/`TryGuard`, `RwLock`,
  `Latch`, `Event`, `Semaphore`, `Atomic`, `AtomicOwner`, `Frozen`,
  `FrozenSlice`, `Shared`, `Lazy`, `Region`, `FrozenRegion`,
  `Channel(T)`; and `Condition`, whose `wait` is a `sibling` wait on the
  parking lot (so it is cancellable and has one code path on both
  systems; `signal` grants the first waiter, `broadcast` each of them).
- **`PiMutex`** and `PiCondition`, a word-based condition, for raw and
  real-time threads (the `owner` flag, hand-over on release, K3;
  `FUTEX_LOCK_PI` on Linux); not cancellation points, outside the safe
  API. A broadcast wakes every waiter: moved by the kernel
  (`memory_requeue`) they would not lend to the mutex's holder. `move`
  itself is the word layer's (`std.sync.move`).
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
  gate is the count of std threads ever started, a word of
  `std/bootstrap` that `std.thread` raises and the closure reads: one
  load and a branch on the free of a large block, beside its system
  call). Without this every free of a block
  above 32 KiB is an unmap: in a threaded process an IPI to each
  processor that runs it and that processor's whole TLB (1.7), and
  addresses the kernel hands out once (1.8); a list that grows past 32
  KiB does it at every step. The heap keeps up to 32 sizes (exact page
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
  counts today. It is
  the heap that keeps them, not the page allocator: the page allocator's
  blocks come zeroed (`tinypage_allocator.mlx:16`), and a kept mapping
  is handed out as its last user left it, which is what a heap block
  from a free list always was; debug runs poison it. Mappings of 256 MiB
  and more (reservations, `page_allocator.mlx:35-38`) are never kept.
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
  allocation and its free: no instruction more") forbids. So the budget
  stands and the cache exists, on the path that only thread-aware code
  takes. What the owner loses: a task body that takes
  `std.heap`'s plain allocator contends on one lock; `mlx-codemap tasks`
  shows the heap's lock among the lock sites (6.1), and the fix is one
  word at the call (`std.mem.shared.allocator()`).

What it costs is in 8.2 ("per heap allocation").

---

## 4. Raw Threads, the Linux paths, mlxlibc

### 4.1 The raw layer of `std.thread` (brixOS native first)

`Start`, `Options`, `spawnRaw`, `RawThread`, `current`, `id`,
`setPriority` and its siblings, `topology` and `times` are IF 5.2 (written
in today's syntax: `Start.default(entry, argument)`, `Options.default()`;
S1 does not wait for default field values). This is THREADS.md 6.2's
`std.thread` with the options extended by priority, affinity, domain and
energy, which go to `thread_set` (94) on brixOS and to
`sched_setaffinity`/`setpriority`/`prctl(PR_SET_NAME)` on Linux.

- **brixOS**: `thread_create` (86) with the id flag: no handle. Join is
  the exit word (3.1). A detached thread ends like any std thread: its
  pair goes to the cache, and whoever spawns next takes it once its exit
  word reads 0.
- **Linux**: `@spawnThread` with `CLONE_CHILD_SETTID |
  CLONE_CHILD_CLEARTID`, futex on the exit word; the same pair cache (a
  thread cannot unmap its own stack there either, and no unmap is
  needed).
- Both sit behind `std/src/thread_os.brixos.mlx` / `thread_os.mlx`, the
  split std uses elsewhere (`crash_os.brixos.mlx`).

`spawnRaw` is a plain `fn` in S1 and an `unsafe fn` from L1 (SMART-LANG
6.1); before L1 nothing is checked anyway. There is no shared arena mode:
Mlx code on a raw thread runs on an arena of its own or on memory its
caller gives. Shared memory between raw threads is plain pointers inside
`unsafe`: outside the guarantees, as the vision says.

### 4.2 std's Linux path (Mlx programs on a Linux host)

The same std API (`std.sync`, `std.thread`, `std.task`) on clone and futex,
which already have their raw ABI (`std/bootstrap/os/linux/thread.mlx`).
Topology from `sched_getaffinity` (`std/bootstrap/os/linux/system.mlx:20`)
and `/sys/devices/system/cpu/cpu*/topology/{physical_package_id,core_id}`,
`/sys/devices/system/node/node*/cpulist` (the fallback: one package, one
domain). Per-thread times from `/proc/self/task/TID/stat`. The clock is
`clock_gettime` through the vDSO. A discard is `madvise(MADV_DONTNEED)`.
This path is the *fallback* for Mlx programs; nothing in it is brixOS's
base.

### 4.3 The Linux layer of brixOS as an adapter (`kernel/linux/`, step X1)

Every Linux thread call maps onto the native objects; nothing native learns
a Linux shape. The Linux view of a thread lives in `kernel/linux/threads.mlx`
(`LinuxThread`, 1.1).

| Linux | Native mapping | Today |
|---|---|---|
| `clone(CLONE_VM\|CLONE_THREAD\|CLONE_SIGHAND, stack, ptid, ctid, tls)` | a thread of the process: the caller's frame copied, rax 0, rsp = stack; `CLONE_SETTLS` -> FS base; `CLONE_PARENT_SETTID`/`CLONE_CHILD_SETTID` -> the tid at ptid/ctid; `CLONE_CHILD_CLEARTID` -> exit word = ctid (flag rules: THREADS.md 5.1) | ENOSYS (`system.mlx:322-326`) |
| `clone3(struct clone_args)` | the same after reading the struct | ENOSYS (`:329`) |
| `futex` WAIT / WAIT_BITSET | `memory_wait` (relative -> absolute deadline; `FUTEX_CLOCK_REALTIME` converted; bitset kept in the waiter, matched on wake) | not served |
| `futex` WAKE / WAKE_BITSET | `memory_wake` | same |
| `futex` REQUEUE / CMP_REQUEUE | `memory_move` (with check) | same |
| `futex` WAKE_OP | the op on the second word under the kernel lock, then two wakes | same |
| `futex` LOCK_PI / UNLOCK_PI / TRYLOCK_PI | `memory_wait(owner)` / `memory_wake(hand over)`; the word holds tids, which the layer maps to native ids | same |
| `FUTEX_PRIVATE_FLAG` | the private key (default); without it: `shared`, whose keys X1 adds (1.3) | same |
| `gettid` | the thread's **Linux tid**, the layer's own: the pid for the process's first thread; for any other a number from the pid counter, taken when first asked and kept in `LinuxThread`, so no tid is another process's pid. No native call knows it (round 2's `thread_get` what 16 is gone) | = pid (`:292`) |
| `set_tid_address(addr)` | exit word = addr; returns the tid | returns 1 (`:357`) |
| `exit` | `thread_exit` | ends the process (`:204`) |
| `exit_group` | `process_exit` | same |
| `tkill`, `tgkill` | the signal to that thread (per-thread pending) | to the process |
| `rt_sigprocmask`, `sigaltstack` | per thread (`LinuxThread`) | per process |
| `sched_getaffinity` / `sched_setaffinity` | the thread's affinity mask (cpusetsize honoured) | CPU 0 only (`:378`) |
| `sched_yield` | `thread_yield(0)` | yields the process |
| `sched_setscheduler`, `setpriority`, nice | priority: SCHED_OTHER normal, FIFO/RR the real-time class (user 0 only), nice -> level | absent |
| `set_robust_list` | stored per thread; at its end the list is walked (bounded, 2,048), each held word gets FUTEX_OWNER_DIED and a wake | returns 0 and does nothing (`:356`) |
| `rseq` | ENOSYS (the kernel does not update an rseq area; returning 0 lets glibc believe a cpu_id that never changes) | returns 0 (`:356`) |
| `arch_prctl(ARCH_SET_FS)` | the thread's FS base | the process's (`:358`) |

Signal delivery in the Linux view picks a thread that does not block the
signal (process-directed) or the named one (`tgkill`); `signals.post`
brings it to that thread when it waits on a word (1.3: a futex wait is
ended with EINTR, or made anew under `SA_RESTART`); `deliverLinux`
(`trap.mlx:433`) runs for the thread returning to user mode and follows
1.3's rule (a decided wait is not turned into EINTR). The details are
THREADS.md 5.1-5.6. Three rows go further than THREADS.md:
`sched_setaffinity` is honoured, the PI futex operations map onto `owner`
and hand-over, the robust list is walked.

### 4.4 mlxlibc's pthreads on the raw native calls (step X0)

mlxlibc on brixOS answers Linux numbers in-process with native calls
(`sys_calls.brixos.mlx`); its threads do too, not through the kernel's
Linux layer. They are the vision's third native model for C and C++:
raw threads on call 86. So they are a step of their own, **X0**, which
needs K2 (calls 86-92) and, for its priority-inheriting mutexes and its
requeue, K3; it does not wait for K4 or for the kernel's Linux layer
(X1). WebKit's port waits for X0 alone.

- **No arena for a C thread.** `libmlxc.so.1` is a `--plugin
  --stack-arena` shared object (`compiler/libc/README.md:23-27`): every
  export, `pthread_create`, `malloc` and the thread's own entry
  `__mlxlibc_thread_start` (`pthread.mlx:193`) among them, makes its values
  on its own stack on entry and drops them on return (`labels.mlx:101-125`).
  Nothing in mlxlibc runs on a thread's r14, and a C program has no turns.
  So `pthread_create` (`pthread.mlx:256`) uses the **64-byte record** (r14
  and r15 inherited, never used by C): entry `__mlxlibc_thread_start`,
  argument and thread pointer = the TCB, stack top = `block - tls_size`
  (as now, `:294`), id word and exit word = `block + tcb.TID`, detached.
- `sys_calls.brixos.mlx`: futex (a no-op today) -> `memory_wait` /
  `memory_wake` / `memory_move` (before K3: a requeue is a wake of all);
  **gettid is mlxlibc's own**, kept in the TCB: the pid for the first
  thread (so foreign code that tests `gettid() == getpid()` gets the
  answer it gets from the kernel's Linux layer), and for any other the
  native id with bit 30 set, which is no pid (a pid is a small count)
  and no other thread's; `tgkill` and the PI words translate it back
  (`pthread_self` is the TCB); exit vs exit_group split; clone with
  CLONE_THREAD ->
  `thread_create` for foreign code that calls it directly;
  `sched_getaffinity` -> `thread_get`; `sched_yield` -> `thread_yield`;
  `set_tid_address` -> the exit word.
- `waitForExit`/`pthread_join` (`pthread.mlx:304, 312`) keep their shape:
  they wait on the TID word, now a native word wait. The kernel's write of
  that word and its wake are seen by a joiner on any processor (1.7).
- A thread's stack block is kept and reused for stacks of the default
  size, as std keeps its pairs (3.1); a detached thread with a stack of
  another size gives it back through `thread_exit`'s range, and those
  addresses are used up (1.8).
- `pthread_setname_np` -> `thread_set`; `PTHREAD_PRIO_INHERIT` mutexes ->
  the `owner` flag; `CLOCK_THREAD_CPUTIME_ID` -> `thread_get` (times);
  `clock_gettime(CLOCK_MONOTONIC)` -> the user clock (1.9) once
  `@cycles()` exists.
- `mmap(MAP_FIXED)` over mapped pages and `madvise(MADV_DONTNEED)`
  (`sys_calls.brixos.mlx:313, 734-737`) are drops in place: the calling
  thread is held until every processor answered (1.7), so a C allocator
  that decommits and reuses a range loses no write.

This makes WebKit's threads (the collector's markers, the compositor
thread: `projects/webkit/PORT.md`) possible on brixOS without the Linux
layer. Callbacks from those C threads into Mlx exports of a linked program
run on the main arena as today and are foreign to std (3.2).

---

## 5. std's process-global state under threads

### 5.1 How many, and what they are

std (the library: `std/src` and `std/bootstrap`) has **657 module-level
`var`s in 107 files**. The wider count of 837 (SMART-LANG 1.1) also takes
`std/registry`'s generator programs (180 more, 99 of them in
`std/registry/unicode/generate.mlx`), which are host programs no task
reaches; this document uses 657.

They are classified **from the code graph** (`mlx-codemap json`: every use
of every global with its kind, read or write; method and the full list in
Appendix A), no longer by name heuristics:

| Class | Count | What it is | What it needs |
|---|---|---|---|
| C | 276 | never written; its address taken only into `*const`/`[*]const` parameters (26 such tables) | nothing for R5 (never written, SMART-LANG 4.8); `const` where wanted |
| I | 89 | never assigned by name, but its address leaves as an integer (`@intFromPtr(&g)`) | by hand: about 60 are tables read through the integer (the shaping state machines, name tables, unicode tables, text blocks): `const` with a `*const` view; the rest are compare-exchange singletons and lazily set function tables in `shaping/` (written through `swapWord`/`atomicStoreWord` on the integer): `@shared` atomics |
| O | 28 | a once flag | outside the closure `std.sync.Once` or `Lazy` (from L3 the flag and what it guards are one `Lazy(T)`); in the closure a state word of its own (3.4) |
| L | 18 | a lock word of its own (spinning) | outside the closure `std.sync.Lock`, and from L3 **what it guards is declared `@shared(T)`** and accessed inside `unsafe` under it; in the closure its own lock on the seam (3.4) |
| A | 9 | written with atomics already | `@shared` with its atomics (after L3) |
| K | 47 | a cache filled while running | under its lock (most have one), declared `@shared(T)` from L3, or per thread |
| M | 190 | other written state | by hand: the runtime's own (5.2, 5.3); per-call scratch becomes locals; a loop's or UI's state belongs to its thread, and R5 refuses a task that reaches it |

**`unsafe` exempts a global from R5 in the closure modules only**
(SMART-LANG 4.8). Everywhere else in std a global that trusted code
synchronizes itself must say so in its type: declared `@shared(T)`,
accessed directly inside `unsafe` under its lock. A plain global wrapped
in `unsafe` is E7008 for a task that reaches it. So the L, K and O rows
above have two stages outside the closure: S1 gives them real locks
(they spin on brixOS today), and at L3 their declarations change; both
are done before L7 makes R5 strict for tasks, and before L6 for what a
Safe Thread's body reaches.

**"C" is a candidate list, never rewritten mechanically.** The previous
classifier called three written globals "C": `fontconfig/config.mlx`
`currentLock` (a `Mutex` entered by address, `fontconfig/load.mlx:118`),
`truetype/render.mlx` `colorRender` (assigned in `truetype/face.mlx:264`)
and `crash.mlx` `faultWhileNaming` (assigned by
`tests/support/crash_report.mlx:35`); it also called the table
`unicode/tables.mlx` `SCX_OFFSET` a once flag and the singleton
`shaping/set.mlx` `emptySet` a once flag. The graph classifies all five
correctly (L, M, M, C, I). A global goes to `const` only after `mlx-codemap
refs`, which resolves qualified names across the repository, shows no
write, no mutable `&` and no integer address revived for writing; the
classification is made again (the scripts of Appendix A) before each
migration step.

### 5.2 R5 and the compiler's closure

Once R5 is strict (E7008), a task that reaches a written global is refused
unless the access is `@shared`, `threadlocal`, or inside `unsafe`. Every
task that allocates on the heap reaches `heap.heap` and `heap.words`
(written in `make`), and through the allocator the tiny pages' `region`,
the page allocator's watchers, and turns' and crash's state. The modules of
the compiler's closure (std/bootstrap, `crash`, `crash_os.brixos`, `leaks`,
`diagnostics`, `turns`, `heap`, `io`: `codemap.layers:6-18`) may not use
`@shared`, or any new type constructor, until two compiler generations have
it (IF 1; SMART-LANG O5). From the graph they hold **86 globals that are
not C, used at 379 sites**. Without a plan for them, strict R5 refuses
every task body that allocates.

So step S1 decides for each of the 86, and the table says which:

- **made safe and wrapped (73; 69 in the first count, before the frame
  timeline's setup was found reachable from two threads, step 6's
  review):** the global is made safe under threads
  (the column says how, in today's syntax), and its accesses go inside
  `unsafe { }`, R5's exception for the closure, a function at a time (the
  compiler carries the unsafe ranges into the LIR at block granularity
  from L1, SMART-LANG 8). A task or a Safe Thread may reach it.
- **left unwrapped (13; 17 in the first count):** the global belongs to
  one thread, and nothing
  is done to it. A thread entry that reaches it is refused (E7008; for
  `std.turns` E7015 first). Wrapping these would turn a refusal into a
  race.

S1's edits keep the names tables T2 and T3 list (IF 4: `fillWord`, `used`,
`left`, `beginAt`, `moveFill`, `heap.pointer`, the types `Heap` and
`Turns`). The wrapping changes no code: the probe
`rt/plain.mlx`/`rt/wrapped.mlx` gives byte-identical `.text` at `-O0` and
`-O2` (0.2). The locks and once flags named below are the closure's own
(3.4), never `std.sync`'s.

| Module | Globals (use sites) | S1 | Made safe under threads by |
|---|---|---|---|
| `heap.mlx` | `heap`, `words`, `own`, `ownState`, `ownWatch` (18) | wrapped | `make` (`heap.mlx:69-86`, already a compare-exchange on a state word) publishes `heap`/`words` with a release store and reads them with an acquire load (old builtins, closure-safe); the loser's `linux.thread.yield()` becomes `pages.yield()` (native `thread_yield`) |
| `general_purpose_allocator.mlx` (the heap's lock) | none (the lock word is in the heap) | — | its own lock, waiting through `pages.sleepOn`/`wakeOne` (native words on brixOS) instead of Linux's futex called directly (`:100-115`, a busy spin on brixOS today); the large path outside it (3.5) |
| `tinypage_allocator.mlx` | `region` (8) | wrapped | set once by compare-exchange; its header's lock word already waits through `pages.sleepOn` |
| `page_allocator.mlx`, `debug_allocator.mlx` | `watchAlloc`, `watchFree`, `pageWatcher` (16) | wrapped | kept as words: written with a release store by `watch`/`unwatch` (std.leaks' start), read with an acquire load at every block |
| `leaks.mlx` | 14 globals (97) | wrapped | only with `MLX_LEAK_CHECK=1`: its recording under one lock word of its own (`writing`, step 6), the snapshot writer one at a time; `mainFrame` is gone (step 6's review): the main thread's frame is `turns.mainFrame()` |
| `crash.mlx`, `crash_os.mlx`, `crash_os.brixos.mlx` | 40 globals (131); 43 as built | wrapped | the report's state under the existing `reportingThread` gate (`crash.mlx`, `takeGate`; a thread that sleeps on it sets `GATE_WAITING`, and a release wakes only then), whose id becomes the native id (`threadId()` answers 1 on brixOS today, `crash_os.brixos.mlx`); `arenaBase`/`arenaRoom` and the context per thread, from the block through the hook (3.2); the symbol caches under the gate. Added as built: `reportArena`, and the buffers a report needs when the arena is full (`failureLine`, `crash_os.mlx`'s `residency`, `crash_os.brixos.mlx`'s `region`: a local whose address is taken is placed in the arena), all behind the gate |
| `host.brixos.mlx` | `remembered`, `cookies`, `primed`, `infoScratch`, `selfUser` (22) | wrapped | no lock (SMART-THREADS 3.6 #18, which replaced the lock word first planned here): a handle is one `u32` read and written whole, one asked for is written by compare-exchange from the entry it replaces, and a call on a descriptor's handle that answers invalid_handle is made again while the descriptor has another handle each time (`renewed`; the first call is the site's own, so a call that works takes no instruction more, 8.1); `primed` gone (the review's second round): the tables' initial values are zeros, so nothing sets them up, where the zeroing at the first call, by the thread that claimed it, could put back to 0 a directory's cookie that another thread had set meanwhile; `infoScratch` a local |
| `turns.mlx` | `located`, `releasedTurns`, `residency` (10); `locatedFrame` as built | **left** | nothing: the module is the main thread's (IF 4, T4). E7015 keeps every thread entry out of it; threads and tasks use `std.thread.Turns` (2.6). As built (step 6) a thread that reaches `begin` gets a Turns that releases nothing; `locatedFrame` is written by the main thread alone (on Linux the thread whose id is the process's) and read by the others with an acquire load (`mainFrame`) |
| `diagnostics.mlx` | `gpuMemory` | wrapped | set once by compare-exchange; the record behind it under its own lock (`gpuLock`), which already waits through `pages.sleepOn`: its writers (`gpuDevice`, `gpuHeap`, `gpuType`, the blocks) and its readers take it |
| `diagnostics.mlx` | the frame timeline's setup: `framesState`, `framesMemory`, `framesPath`, `framesPathLength` | wrapped | any thread that opens a GPU context asks `framesOn` (std.gpu's open): `framesState` a state word (0, 1 on, 2 off, 3 being looked at), taken from 0 by compare-exchange; the others written before its release store of 1, and a thread that finds 3 yields until it is 1 or 2 |
| `diagnostics.mlx` | the frame timeline's 5 others (`frameCount`, `frameStarted`, `frameFirst`, `framesWritten`, `framesStartup`; 62 sites with `gpuMemory`'s and the setup's) | **left** | nothing: the timeline belongs to the thread that draws. A task or a Safe Thread that reaches `diagnostics`' frame functions is E7008; a renderer on a Safe Thread waits for a timeline a thread (not planned) |
| `upcalls.mlx` | `handlers`, `handled`, `queued`, `installed`, `takenRecords`, `entries`, `owner` (15) | **left** | nothing: handlers are registered by the main thread, and the rest is used inside the upcall, which the kernel runs one at a time per process and which is no thread entry (SMART-LANG O3). A thread entry that registers a handler is E7008. **Except mlxlibc**: on brixOS its `sigaction` (`compiler/libc/sys_calls.brixos.mlx`, `upcalls.handle` and `release`) registers and releases handlers for C code, from whichever pthread calls it; foreign C threads are no Mlx thread entries, so E7008 never sees them. Before X0 (SMART-THREADS step 10) runs pthreads on brixOS, `sigaction` takes a lock word of its own around its table and those two calls. A plugin of Mlx under mlxlibc has a copy of its own, joined to mlxlibc's table by the loader before the plugin's constructors run (`__mlx_upcalls_join`): it registers through mlxlibc's `__mlxlibc_upcall_*` exports, which take the same lock |

Until strict R5 exists, `mlx-codemap reach` from each spawn site lists the
globals a task can reach (a check in `tools/`).

### 5.3 The rest of std's mutable state

| Global | Where | Under threads |
|---|---|---|
| sql: `lock`/`threadId` that spin and say 1 | `std/src/sql/os.brixos.mlx:27-38` | `std.sync.Lock`; `threadId` is `std.thread.id()`, a load from the thread block (3.2), not a kernel entry (on Linux it is a `gettid` call an `enter` today, `sql/os.mlx:35`, and becomes the same load) |
| fontconfig, shaping, unicode, sql: private heaps and locks (`fontconfig/mem.mlx` futex direct; `shaping/memory.mlx` spin; `unicode/collation.mlx:516-523` spin) | | one `std.sync.Lock` for all of them in S1; from L3 the heaps and tables they guard are `@shared(T)` (5.1). As built the word layer's `lockWord` on each one's own word; eight more in unicode (`calendar`, `calendar/systems`, `format/date`, `format/number/decimalformat`, `collation/elements`) followed in step 19 |
| per-call scratch kept in globals (`unicode/breaks.mlx`, `unicode/format/number/skeleton.mlx` `scratch`, `sql/query.mlx` `decimalBuffer`) | | locals, or the thread block's slots: a data race today the moment two threads format numbers |
| ui: `scheme.current/known/fallback` | `std/src/ui/scheme.mlx:34-55` | the UI thread's (documented); a `Frozen` snapshot for tasks |
| wayland backend: `loops`, `knownEnvironment` | `std/src/wayland/transport/backend.brixos.mlx` | the event loop's thread |
| build: `arenaBase`, `arenaPoison`, `cache.memo` | `std/src/build.mlx`, `build/cache.mlx` | the runner's main thread |

Lock code exists in eight places today, and on brixOS every one of them
spins: the kernel's Linux layer has no futex and `pages.brixos.mlx`'s
`sleepOn` returns at once. **Four are in the closure** (the heap, the
tiny pages, the debug allocator, diagnostics' GPU record): they keep their own
code and wait through the seam (3.4). **Four are outside** (fontconfig,
sql, shaping, unicode): they become `std.sync.Lock` in S1.

One more thing reaches std's own code with the safe-thread regime (IF 7,
IF 9.9): a by-value read of a member of a tagged union that holds an
address is checked against the tag. std's tagged unions are the
generated Wayland modules', read by value at their decode sites
(SMART-LANG 1.4), so nothing there changes; new std code that takes the
address of a payload or stores into one does it on a bound copy or
inside `unsafe`.

---

## 6. Observatory: what is reported, how it gets there, the Thread Inspector

### 6.1 What the runtime and the kernel report

| Item | Source |
|---|---|
| tasks (tree by scope), state, priority, spawn site, worker, times queued/ran, arena bytes, error, cancel | std.task job records (2.3) |
| workers: thread, processor now/last, domain, state (running a task, searching, parked, blocked in the kernel: which call), tasks run, steals by distance, time running/parked, arena fill/peak/resets | std.task pool + `thread_list` (97) |
| per-processor load: busy/idle time, which thread ran when, kernel lock waits | `system_topology` busy ns (96), `system_info`'s per-processor run times and lock waits (n=52), `thread_trace` (98, O2) |
| lock waits and conflicts: per lock site, acquisitions, contended ones, wait time, longest, the holder's site | std.sync counters per lock site (`MLX_TASKS=1`) + the kernel's word-wait accounting |
| waiting tasks and threads: what each waits for (join, lock, sibling object, kernel call) and on whom | the wait-for graph (2.8) |
| lost ownership: channel items dropped at `deinit`, values dropped by a cancel, `Shared`/`Frozen` still referenced at exit | std.task/std.sync counters; std.leaks for the counts |
| the pool: target, grant, counted threads, started and retired, spares, a `too_many` that stopped its growth; tasks run inline for want of a worker | std.task pool; the pool block (2.5) |
| the heap: its lock as a lock site (acquisitions, contended ones), large mappings kept, handed out again and unmapped, thread caches' hits and refills | std.heap counters (3.5), `MLX_TASKS=1` |
| cancels: per scope who set it and why, tasks told, a told task that waits over 100 ms (cleanup that does not end) | std.task (2.6); the last with `MLX_TASK_CHECK=1` |
| which arena a task owns | the job's worker + its arena bytes |
| why a task ran on a processor | the job's `why` + the worker's kernel placement reason (`thread_get(WHY)`) |

### 6.2 How it gets there

**On brixOS, the native path is the first form** (O1):

- Under `MLX_TASKS=1` std.task starts a reporter thread (a raw thread of
  std's own; none without the variable), which makes a listener node
  `/temporary/mlx/tasks/PROGRAM-PID` (`listener_make`, n=51) and waits on
  it. Observatory
  (or `mlx-codemap tasks`) opens it and gets a channel of its own; the
  program sends it, over that channel, the handle of a **memory object**
  (n=18, at most 1 MiB; the object table grows in K2, 1.8) duplicated with the read right only
  (`handle_duplicate`, rights only shrink; `channel_send` moves a handle
  with its rights). Observatory maps it read-only (`memory_map_object`
  without the write flag) and reads behind the writers. The kernel's view
  of the same threads (`thread_list`, `thread_get(TIMES)`) Observatory
  reads itself, for the pid.
- The object holds a header (layout version, counts), one record per
  worker and per outside thread, a table of live jobs (bounded: 4,096),
  the lock-site table, the wait-for edges (`MLX_TASK_CHECK=1`) and the
  lost-ownership counts.

**On Linux** the same layout is a file
`$XDG_RUNTIME_DIR/mlx/tasks/PROGRAM-PID.tasks` mapped shared, found the
way the memory and frames views find theirs
(`tools/codemap/memory.mlx:262-281`), plus a text snapshot about once a
second for `mlx-codemap tasks` (tab-separated, as `crashes.log` and the
profiles are):

```
threads  program  pid  seconds  cpus  workers  domains  energy
cpu      index  domain  package  core  smt  busy-ns  idle-ns  kernel-wait-ns  tid-now
worker   index  tid  cpu  domain  state  tasks  steals-sibling  steals-package  steals-domain  steals-remote  running-ns  parked-ns  arena-used  arena-peak  why-cpu
task     id  parent  scope  state  priority  worker  path:line:function  queued-ns  ran-ns  arena-bytes  why  error
wait     task  kind  object  path:line:function  since-ns  owner-task
lock     object  path:line:function  acquired  contended  wait-ns  longest-ns  holder-site
cycle    task  task  ...
lost     kind  path:line:function  count
```

**The writer protocol.** Every record has one writer: a worker writes its
own record and the records of the jobs it runs. A record's sequence word is
odd while it is written (store seq + 1, a release fence, the fields, store
seq + 2 with release); a reader copies the record and tries again while
the word is odd or has changed. A job's generation (2.3) is part of what
is copied, so a reader never mixes two jobs. The writer takes no lock of the
pool, the parked stack's least of all.

**What O1 shows and what waits for O2.** O1: workers, tasks, waits, locks,
lost ownership, the pool, and the kernel's per-thread accounting (97, from
K4). The
per-processor lanes and the kernel-lock marks need the kernel's switch
ring (`thread_trace`, 98), which comes with O2; until then the panel says
so instead of drawing lanes.

### 6.3 The Thread Inspector

Built exactly as the existing views are:

- `tools/codemap/tasks.mlx` reads the object or the file (as `frames.mlx`,
  `memory.mlx` do); `tools/codemap/cmd_tasks.mlx`: `mlx-codemap tasks
  [PROGRAM]` prints it. The static side is the compiler's `mlx-codemap
  threads` and the `.mlx_tasks` section (IF 9.8); task names are the
  `path:line:task` symbols (IF 2.3). `mlx-codemap threads` gives, for
  each thread entry: the globals it reaches by class, the `unsafe`
  blocks, **the `extern` functions it reaches (inside `unsafe` or not)**,
  the unsealed std types it uses, and **the functions it reaches that
  index, slice or offset a `[*]T` outside `unsafe`** (SMART-LANG O2, O7:
  the review lists of what the rules do not close).
- `projects/observatory/threads_view.mlx`: a new finding `FINDING_THREADS`
  beside `FINDING_MEMORY` (`main.mlx:173-187`; `FINDINGS = 13` becomes
  14); `detail.mlx` draws its block where it draws memory's and frames';
  `input.mlx` refreshes it when the source changes; `filters.mlx` weighs
  functions by it (*Color by -> task time*, *lock waits*); `actions.mlx`
  gets *Watch threads* (runs the chosen program with `MLX_TASKS=1`).
- The panel joins the run-time and the static side: next to a spawn site
  it shows what the task may reach (those five lists) and what it did. Top to bottom: the
  program line (workers of processors, domains, energy, utilisation,
  tasks/s, steals/s); **per-processor lanes** (from O2); the **workers**
  table; the **task tree** by scope (spawn site, state, worker, times,
  arena bytes, why); **waits and locks** (hottest lock sites, longest
  waits, holders; a cycle in red with its tasks and threads); **lost
  ownership**.
- On the map: spawn sites and lock sites are functions in the code graph
  (the job's `site` is a return address, resolved as the profiles' and
  crashes' are); selecting one draws lines to the task bodies it spawned
  and colours them by the time they took; contended locks glow.

### 6.4 O1 as built (step 29, 2026-12-30)

6.1 to 6.3 are the design. The code differs from them so:

- **No reporter thread on Linux, and none that reports on brixOS.** Each
  thread writes its own record where the thing happens, so the picture is
  never older than the last event and nobody has to be woken for it. On
  brixOS one thread answers the node and sleeps otherwise.
- **No text snapshot.** The tools map the memory on Linux as on brixOS
  (6.2's file once a second would be a second format, a thread and a
  second of delay for the same numbers). The lines of 6.2 are what
  `mlx-codemap tasks` prints, in words.
- **The object** is 896 KiB: 640 threads, 4,096 live tasks, 1,024 open
  scopes, 768 places, 1,024 shared values; what found no room is counted.
  Places are one table for spawns, scopes, loops, Safe Threads, locks,
  waits, values and losses: a kind, sixteen return addresses, a count,
  times. Which of the addresses is the program's own line their names say,
  in the reader: the first that is not std's. (Of a wait in the kernel
  under a scope eleven are.)
  The chain ends where an address comes again, so a recursion is a few
  places and not one for each way down. When half the table is used, a new
  place of a lock is told by its first four addresses alone; an eighth of
  it stays empty, which keeps a search short.
- **A Safe Thread is a scope's record**: the one its function runs in,
  with its name, under the scope it was started on, from its start until
  it is joined. The thread's own record says what it does. A join names
  the thread it waits for, so the reader finds it and a ring through it.
- **Locks have no records of their own**: a thread's record names the
  first eight it holds and the one it waits for, and the reader puts
  holders and waiters together. So a lock nobody holds or wants costs
  nothing and is not listed; its place is.
- **Waits show without `MLX_TASK_CHECK=1`**: the edges are in the threads'
  records, and the reader looks for the ring. A program that deadlocks is
  seen to, not ended.
- **Not there, for want of its data**: per-processor lanes and why a task
  ran on a processor (O2, step 32), energy, domains, priorities and steals
  by distance (steps 31 to 33), queued time apart from the time since the
  spawn (both times are in the record), heap counters (std.heap has none
  per lock site), "a told task that waits over 100 ms".
- **The static side** beside a spawn's place is what `.mlx_tasks` has: what
  the block takes with it, how, and what it gives. The five lists of
  `mlx-codemap threads` (step 23) do not stand beside it.
- **On the map** a place's function is marked and coloured by its tasks'
  time or its locks' waits. No line runs from a spawn to a task's body: a
  block's body is no node of the code graph, it lies in the function that
  spawns it.
- **Linux**: without `XDG_RUNTIME_DIR` the file lies below the state
  directory. A program linked by mlx-ld and one for aarch64 have no
  `.mlx_tasks` (there is no pool on aarch64); a position-independent one
  has no names for its places.

---

## 7. Plan, tests, risks, Nebula

### 7.1 The steps of this side (each builds and passes alone)

**The one order of both sides' steps is IF 10**, with what each needs and
provides; the compiler's steps (C0, L0-L12) are SMART-LANG 8. Here: the
content of the kernel's, std's and Observatory's steps, and when each
passes.

| Step | What | Passes when |
|---|---|---|
| K0 | every processor the firmware lists runs the kernel | done at HEAD |
| **K1** | the thread record, one thread a process; briefs and `top`, the passes over them (1.1); `LinuxThread` beside it; the process state split; `counters.passes`, `visited`, `lockHeld` | every `tools/check_brix*.sh` unchanged; on `check_brix.sh`'s workload, entries visited a pass not above step 1's recorded median and 1% (7.2) |
| **K2** | one space on several processors (1.7): loaded sets kept by the function that writes CR3, the epoch, `Vector.FLUSH` (sent after the lock is released), answers in `take`, held entries, items, flush waits, `prepare` with a write flag, completion in place; **the one rule for calls that drop pages in place** (an exact-address map over mapped pages, the break), with no region cut inside one anonymous mapping; **fetch once** for everything the kernel acts on (the audit of `prepare`'s 101 callers); the fault fix (1.1); calls 86-92 with native ids, ids of the caller's process only, and `thread_exit`'s range (1.2); **an event brought to its thread in a word wait, the event thread's succession, `outcome` handed out and reset** (1.3); regions and memory objects in single frames, object serials (1.8); the bound in `mmapAt`; the decided-once rule in `deliverNative`/`deliverLinux` (1.3) | `tools/check_brix_threads.sh` part 1 (7.2); every existing brix check unchanged; cycles in the lock a system call within 1% for the single-threaded script |
| **K2b** | `clock_info` (100) | the user clock agrees with `clock_read` within 1 µs over 10 s at `-smp 4` |
| **K2c** | the ready and to-tell counts, the list of polled waits walked only after the change count moved, and the deadline heap (1.6) | with 2,000 parked threads, entries visited a kernel entry are what they are with none; with 200 threads in a `read` and a program that only reads the clock, the same |
| **K2d** | placed addresses handed out again in a process that has had a second thread (1.8); needs K2 | a threaded `threadtest` case maps and unmaps 200 TiB of mappings in all and goes on; a single-threaded program's addresses are what they were before the step |
| **S1** | std: the seam (`wait*.mlx`; `pages.*` native, `pages.release` one call); the closure's four locks and its once flags on the seam, in their own code, without `@pause` (3.4); the heap's large path off its lock and its kept large mappings in a process with threads (3.5); untyped `std.sync` outside the closure (the word layer on 88/89, `Lock`, `Once.callFn`, the parking lot); `std.thread.spawnRaw` and `RawThread` on call 86 with the hole, the pair cache and the thread's own first touch (3.1); the thread block, the registry, identity, the closure's hook (3.2); std.crash's per-thread parts; the four lock copies outside the closure onto `Lock`, the O-class globals outside it onto `Once`; the closure's 86 globals: 73 made safe and wrapped in `unsafe`, 13 left to their thread (5.2; 69 and 17 in the first count); the tiny pages' keep rule (3.4); std.time's user clock where K2b and `@cycles` are in | host and brixOS: `sync_lock_stress`, `sync_once`, `thread_arena_isolation`, `thread_identity_foreign`, `thread_churn`, `heap_large_threads`, the language's `threads/stack_hole_runtime.mlx`; `tests/298`, `315` unchanged; **`tools/check_bootstrap.sh` passes (no new builtin in the closure)**; programs that link none of the changed modules byte-identical; for the others the instruction counts of 7.2 within 8.1's budget |
| **K3** | `memory_move` (93), priority order and hand-over on wake, `owner` (PI) with `owner_gone`, `thread_alert` (99) and the `alertable` flag | part 2: ping-pong across processors, the PI bound, the precedence test, the alert tests |
| **S2** | the typed layer of IF 5.3 (`Mutex(T, level)`/`Guard`/`TryGuard`, `RwLock`, `Condition`, `Latch`, `Event`, `Semaphore`, `Atomic`, `AtomicOwner`, `Frozen`, `Shared`, `Lazy`, `Region`, `FrozenRegion`, `Channel(T)`), `PiMutex`; `std.mem.shared` (the process heap as a `SharedAllocator`, its `allocator()`); the `blocking(K)` marks on every std function that waits; std's self-synchronized globals outside the closure redeclared `@shared(T)` (5.1); the run-time checks of IF 7 (held count, levels) | host and brixOS: `sync_condition`, `channel_mpmc`, `channel_cancel`, `region_send`, `frozen_share`, the lock-order trap |
| **S3** | (needs S2, L6, **L7**, L8, K3) the pool behind IF 5.1's API (L6 brought the API with a serial implementation, tasks at their spawn): workers on demand and their retirement, **the park protocol** (2.3), Chase-Lev deques, outside slots, slabs and the chunk cache, the join rule, the scope tree with its top-down words, cancellation (cancel words, tickets and alerts, delivery once, cleanup scopes, `drop`; on Linux the canceller's confirmation), errors (a Safe Thread's too), `parallel_*` (a static grain until the user clock; the reset a run), Safe Threads on the parking lot with their nodes, `std.thread.Turns`, the inline run at the spawn, the debug runs of IF 7, the pool's own bound; **the heap's thread cache behind `std.mem.shared`** (3.5); the h264, h265 and splash crews ported; `std.crypt`'s turns moved to `std.thread.Turns` | host and brixOS: the task tests of 7.2, the language's L6 and L8 fixtures run concurrently at `-smp 4/16/64`; h264/h265 decode tests unchanged |
| **K4** | priority classes and ready queues, affinity honoured, placement by topology, `Vector.RESCHEDULE`, `thread_set`/`get` (94-95), `system_topology` (96: per-processor CPUID by vendor, SRAT, SLIT), accounting and `thread_list` (97), `pool_watch` (101) with the budget's grants | part 3 (`-numa`) |
| **S4** | priorities, the background pool, interactive headroom and class raise, energy modes, domain-aware stealing with a group's inbox, per-scope kind and affinity, the grant and the kernel's counting with the spare parked ahead, load sensing, the adaptive grain in cycles, `task.pipeline`, `MLX_TASK_CHECK` | benchmarks and diagnostics tests; the measures of 7.2 |
| **X0** | raw threads for C and C++: mlxlibc's pthreads on the native calls (4.4). Needs K2; its PI mutexes and its requeue need K3. Not the kernel's Linux layer, and not K4 | `tools/mlxlibc_check.c:284-345` on brixOS; a C `malloc`/`madvise` stress on four threads (no lost write) |
| **X1** | Linux compatibility, last: the kernel's Linux layer as an adapter (4.3: clone, clone3, futex with PI, tids, the per-thread signal state), `shared` word keys (1.3). Needs K3, K4 | `tests/298`, `315`, `180` built for x86_64-linux and run on brixOS; the std.task host test built for Linux and run on brixOS |
| **O1** | Observatory: the listener and memory object on brixOS, the mapped file on Linux, `tools/codemap/tasks.mlx`, `mlx-codemap tasks`, `threads_view.mlx` (with the compiler's L9) | codemap tests; Observatory screenshots script |
| **N1** | Nebula: the prerequisites of 7.4, then `claimTiles` and `parallel_for` in filters, render, transform, large dabs (with the compiler's L10) | Nebula's tests unchanged + speedups |
| O2, K5, K6 | the switch ring `thread_trace` (98) and the lanes; K5, its first part first: **wake lists on the objects** (1.6), then word buckets and run queues off the big lock, per-processor queues, **frames by domain**, PCID and flushes of a range, one IPI for a wide flush with an idle loop that needs no lock for it, MWAIT idle; K6: the descriptor table in frames with the user-space decoders (1.8; **built**, SMART-THREADS.md 4.1) | later, independently |
| S5 | contained traps (8.3) | the owner's decision |

**The early steps do not wait for the late ones.** After **K2 + C0 + S1**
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

### 7.2 Tests and measures

The existing thread tests stay the base (`tests/298_spawn_thread_runtime.mlx`,
`315_tinypage_runtime.mlx`, `180_linux_futex_runtime.mlx`,
`295_atomics_runtime.mlx`, `tools/mlxlibc_check.c:284-345`, THREADS.md 7.x).
New fixtures go in `tests/threads/`, with the language's (SMART-LANG 8).

Host (Linux) and brixOS (`x86_64-brixos` builds in QEMU):

- `sync_lock_stress` (N threads x M increments under `Lock`, exact count),
  `sync_once`, `sync_condition`, `thread_arena_isolation` (each thread
  fills and resets its own arena; the others' values intact, poison on);
- `thread_identity_foreign`: a raw `@spawnThread` child (Linux) and a
  handler on the upcall stack (brixOS) get no thread block; a main thread
  4 MiB deep is still the main thread (`rt2/mainstack.mlx`);
- `thread_churn`: 200,000 raw threads started and joined one after the
  other: the process's mappings and its highest address stay what they
  were after the first (the critic's `rc1/churn.mlx` asks the same of the
  kernel alone and ends in `no_memory`, not in the start stack);
- `tinypage_threads`: threads allocate, write, check and free tiny blocks
  so that pages empty and fill all the time: no write is lost (section
  10, C1);
- `heap_large_threads` (S1): 16 threads each allocate, fill, check and
  free blocks of 64 KiB to 4 MiB, 10^5 rounds: the process's mapping
  calls stay within the cache's bound of a steady state (counted), no
  block's bytes are another's, and a single-threaded run of the same
  loop makes exactly the mapping calls it makes today; with S3,
  `heap_shared_cache`: blocks allocated through `std.mem.shared` on one
  thread and freed on another, through either allocator, exact counts at
  the end (`MLX_LEAK_CHECK=1`);
- `task_scope_join`, `task_parallel_for_sum` (10^7 items, exact sum, 1 to
  64 workers, oversubscribed), `task_error_first`, `task_cancel_cleanup`
  (deinit counters balance after a cancel), `task_no_leak`
  (`MLX_LEAK_CHECK=1`; a second after 1,000 scopes the process has its
  main thread alone and no more regions than its cached pairs);
- `task_join_recursion`: `down(200)` and `down(2000)` (the C3 program) on
  one and on two processors: both end; `down` deep enough to leave the
  stack ends in a crash report that names the task. (As built, tests/967:
  `down(200)`, and the report in `tests/threads/task_reports.mlx`,
  `deep`. `down(2000)` does not end within 8 MiB: a level of scope, spawn
  and join takes some 18 KiB of stack by the typed interface, so that is
  some 450 levels. mlx4 gives every binding of a function a slot of its
  own, also those of branches that exclude each other, and `execute`,
  `within` and the blocks' functions are compiled into large ones. The
  2.75 KiB of `rt2/frames.mlx` were a runner of its own with nothing
  around it. Slots shared between branches would be the compiler's
  change.);
- `task_cancel_nested`: the C6 program (an inner `parallel_for` whose
  bodies wait in the kernel, a sibling that fails): the outer scope
  returns the error within the test's bound; the same with a deadline;
- `task_cancel_ticket`: a worker whose wait is over, and one that waits
  on a `Lock` on its way to a read, are not interrupted by a late alert;
  the read that follows is;
- `task_cancel_cleanup_io` (section 10, F6): a cancelled task's `defer`
  writes its buffer to a pipe and the write arrives; the body writes a
  line after `s.cancel()`; a `deinit` that runs a `parallel_for` does its
  work; the task's first wait after the cancel is the one that answers
  `Cancelled`. On Linux `task_cancel_lost_signal`: the wrapper is held
  between its steps (3) and (4) by a test hook while the signal is sent:
  the scope still ends within 50 ms, whoever cancelled;
- `thread_cancel_reused_pair` (F6 d): a Safe Thread ends, another is
  started on its mappings and parks in a `receive`; the first one's scope
  is cancelled: the second is not woken;
- `task_one_processor` (Linux `taskset` to one CPU, brixOS `-smp 1`), the
  park protocol of 2.3 from the outside, each case with a deadline that
  fails the test: (a) a scope body blocks in a channel `receive` on the
  main thread while its tasks fill the channel with `trySend`, 10^5
  rounds with pauses around the workers' spin window, so that pushes
  meet workers at every step of their park; (b) every worker is sent
  into a pipe `read`, then one more task is spawned whose `trySend` the
  body waits for: it runs (a spare, or inline at the bound); (c) the
  same spawns with `Config.retireMs = 1`, so that pushes meet retiring
  workers; (d) the pool held to no worker at all (a test
  hook sets its bound to 0, as a grant of 0 would): every case ends,
  serially;
- `task_parallel_arena_inline` (F7): 10^7 items whose body leaves 1 KiB
  in the arena each, with 64 workers, with one and with none: the same
  result, and the arena's peak is one run's in all three;
- `task_sibling_wait_trap`: a blocking `receive` reached from a task traps
  with the task's `path:line:task` (reached through an `unsafe` indirect
  call so that E7018 does not refuse the fixture first);
- `task_pool_retires`: after a burst the workers are gone within two
  seconds and the next burst starts them from the pair cache (no
  `memory_map`);
- `channel_mpmc`, `channel_cancel` (a thread blocked in `receive` is
  cancelled while a sender races: either it receives or it gets
  `Cancelled`, never both, never neither, 10^5 rounds on 16 threads),
  `thread_stop_deadline` (a Safe Thread that never checks: the report and
  status 70), `thread_error_unjoined` (a Safe Thread that fails cancels
  its scope and its error is the scope's; one stopped by the scope's end
  does not turn the body's value into an error), `pipeline_order`,
  `region_send`, `frozen_share`;
- `task_deadlock_report` (two Safe Threads waiting on each other's
  channel with `MLX_TASK_CHECK=1`: a report, not a hang).

QEMU (`tools/check_brix_threads.sh`, built like `tools/check_brix_smp.sh`):

- `-smp 1`, `-smp 4`, `-smp 16`, `-smp 64` (TCG, `-accel tcg,thread=multi`,
  longer timeouts at 64) and a NUMA machine
  `-smp 16,sockets=2,cores=4,threads=2 -object memory-backend-ram,size=512M,id=m0 -object memory-backend-ram,size=512M,id=m1 -numa node,cpus=0-7,memdev=m0 -numa node,cpus=8-15,memdev=m1 -numa dist,src=0,dst=1,val=20`.
- A `threadtest` program. Part 1 (K2): threads spawned until `too_many`
  (the table's bound and the process's both hold), then 1,000 spawn/join
  rounds. **Flushes**: thread A unmaps a page that thread B on another
  processor keeps reading (B must fault, never read a reused frame), and
  `system_info`'s pending items go back to 0; **a drop in place** (10, C1
  and F2; the critic's `fixedmap.mlx`): A maps a page anew at its exact
  address (flag 1) and writes a mark into it as soon as the call returns,
  B on another processor writes the same page all along: after the call
  returned no write of either is ever lost, 10^5 rounds; the same with A
  lowering and raising the break through the Linux layer; **copy on write**: after a
  branch, two threads of the parent, one writes a shared page and signals,
  the other must read the new value; the child never sees a write the
  parent made after the branch returned; **the lost wake-up** (10, C2a):
  after
  a branch a thread exits whose exit word lies on a copy-on-write page
  while another thread, which read the word before, joins it: the join
  returns, 10^4 rounds; **the kernel's write in place**: a `read` into a
  copy-on-write page while other threads read that page: none sees the
  old bytes after the call returned; a branch is one child, also when an
  event arrives during its wait (10, C2c); **two threads fault on one fresh
  page**: neither ends the process; a process killed while its threads run
  on other processors (nothing freed under them); **an event against a
  word wait** (10, F1; the critic's `killjoin.mlx`): the main thread joins
  a thread that never ends, by a `memory_wait` on its exit word, and (i)
  `kill` from another process ends it, (ii) an interrupt from its
  terminal ends it, (iii) an event it claimed runs its upcall, the wait
  answers `interrupted`, and the handler's own `memory_wait` on another
  word waits (it does not get the first one's result), (iv) the main
  thread ends with `thread_exit` while another waits on a word, then
  terminate is sent: the process ends; a stop and a resume in between
  lose no wake; **fetch once** (10, F3;
  `fetchtwice.mlx`): while one thread flips the buffer, another makes, a
  family each, `process_spawn` (the handle list, the start block's
  strings and roles), `node_open` and the other calls that take a path,
  `wait` (its items), `channel_send` (its handles) and the Linux layer's
  `execve` and `openat`: every call answers a status or succeeds, the
  kernel never stops; `process_replace` from a
  threaded process; 20,000 regions mapped and unmapped at random while
  faults stay fast, on a machine whose memory was filled and emptied once
  before (10, C8); 40 memory objects at once. Part 2 (K3): a word ping-pong
  between two threads pinned to different processors; wake order by
  priority; priority inheritance (low holds, high waits, medium spins:
  high gets the lock within a bound); **the precedence test** (a waiter
  handed a lock, then alerted and sent an event before it runs, returns 0
  and holds the lock); a hand-over with no waiter leaves 0; **the alert
  tests** (an alert whose word moved on does nothing; one kept is not
  taken by a plain word wait). Part 3 (K4): affinity respected; topology
  against the `-smp`/`-numa` options; two programs with pools share the
  budget.
- The std host tests built for `x86_64-brixos`; Nebula's script benchmark
  (`nebula --script`, Gaussian blur of a 4096x4096 layer) at -smp 1/4/16
  reporting the speedup; the h264/h265 decode tests with workers.
- X1: the task test built for x86_64-linux, run on brixOS through the Linux
  layer.

**Measures for "not slower".** Wall time cannot carry this: the K steps
run under QEMU, whose times mean little, and half a percent of a median
of wall-clock runs is below a host's noise.

- **K steps: what the kernel counts.** `counters` (shown by
  `system_info`, call 52, words 273 to 297) gets passes and entries
  visited a pass, by kind of pass, and cycles the lock was held by
  cause (the clock at the kernel's entry and at the last `unlock`), and
  user cycles. `tools/check_brix_passes.sh` runs `check_brix.sh`'s
  workload, started by the boot, under `-icount shift=0,sleep=off` on
  single-threaded TCG at `-smp 1` and `-smp 4`, where the counter the
  guest reads advances with the instructions executed: five runs at
  five phases, their median held at the median step 1 recorded and 1%
  (entries visited a pass, the lock's cycles a system call and a fault,
  an interrupt and an idle take; at `-smp 4` the two passes each entry
  runs there and their passes a kernel entry; K1: the entries fall), the
  user cycles of a fixed program within 0.2% (SMART-THREADS.md 4.0).
- **S steps: instructions retired in user mode**, not time. On brixOS
  (`tools/check_single_thread_speed.sh`'s brixOS half) the kernel's
  user cycles under `-smp 1 -icount shift=0`, read with `sysinfo`
  before and after each workload: the two large ones (`mlx4` building a
  compiler of fixed sources, `nebula --script`) within 0.2%. On the
  Linux host `mlx-profile --count PROGRAM` (new) reads the processor's
  counter where the host has one; where it has none (a virtual machine:
  probe `rt2/count.mlx` exits 3 on the one the probes ran on, and the
  build machine of steps 1 and 2 has none either) it steps the program
  under ptrace and counts, which is exact for a single-threaded program
  but slow (about 90 µs a step there, probe `rt2/steps.mlx`), so the
  large workloads are counted on brixOS only there. Both halves run a
  **small fixed workload**, `tests/threads/single_speed.mlx` (2,000
  allocations and frees in each size class, 200 of a block above 32
  KiB, 200 heaps carved a slab's worth of fresh blocks, 2,000 lock and
  once passes, 200 turns, 200 small file reads, 200 passes of sql's
  mutex, 2,000 waiting calls, 2,000 clock reads of `std.time`, 400
  tiny-page blocks: not the million instructions first guessed but
  about 3.4 x 10^8 user cycles on brixOS), whose count is compared
  operation by operation against 8.1's budget. Neither large workload
  reaches `std.heap` much (mlx4 allocates from its own arena,
  `nebula --script` about 1,400 heap blocks in all), so the heap's
  paths are held by `single_speed`'s operations.
- **Byte identity** for programs that link none of the modules a step
  changes (the language's `tools/check_threads_identity.sh` list, IF 9.9,
  compiled before and after; an S step changes every program that links
  std's allocator, so for those the counts above are the test).

### 7.3 Risks

1. **The kernel lock under park/unpark storms.** Spinning before parking,
   waking at most one searcher, the thread about to block and the thread
   that pushes acting for themselves (2.3, 2.5); measured per thread
   (`kernelWait`), per holder
   (`smp.Waits`) and as cycles held; K2c before pools are measured wide;
   the word calls are the first to leave the lock (K5). The heap's one
   lock is the same risk in user space for code on the plain allocator
   (3.5).
2. **A flush error corrupts memory silently.** The rule of 1.7 has no
   timeout and one order of steps, checked as a model (`rt2/epoch.mlx`)
   and by K2's tests on real processors; it lands with the first second
   thread. The kernel's own accesses are the part most easily forgotten
   in code: every `prepare` call site gets its write flag in K2, **and
   behind each, what the call reads is fetched once** (1.7):
   `mlx-codemap callers Process.prepare` is the list, 101 sites, more
   than half in the Linux layer. One site missed is a racy program that
   stops the kernel, so the audit is a check of its own
   (`tools/check_brix_fetch.sh`: no `Bytes.pointer(` of a call's argument
   outside the copy helpers) and `threadtest`'s flipping thread runs
   against every call family.
3. **A processor that never answers a flush** keeps memory and threads
   held, reported by `system_info` and `thread_list`; a kernel write that
   completes an item in place would wait for it under the lock. It is a
   hung processor; the kernel says which on the serial line after a second
   and keeps waiting rather than corrupt.
4. **Values escaping a reset task arena.** No task block exists before L6,
   whose rules check every crossing (SMART-LANG 2.4); poison in debug
   runs.
5. **Address space and regions**: an arena of `Options.arenaSize`
   (1 GiB + 8 by default and for every pool worker; plus the
   thread-local area) and 1 or 8 MiB of stack reserved a thread, kept in
   the pair cache: at most the process's thread bound in pairs of each
   size (3.1). A program of large arenas meets the 112 TiB of placed
   addresses first, and its spawn answers `OutOfMemory`.
   Addresses used up by a program's own mapping and unmapping: the
   heap's kept mappings (3.5) and, for a threaded process, K2d (1.8); a
   single-threaded one keeps today's limit.
6. **std's globals** (5): the closure's 86 are decided in S1 (73 wrapped,
   13 left to their thread; 69 and 17 in the first count); the rest get real locks in S1 and their
   `@shared` declarations in S2, before a Safe Thread can reach them (L6)
   and before strict R5 for tasks (L7); `mlx-codemap reach` meanwhile.
7. **The bootstrap constraint**: the closure modules take no new builtin
   and no new type constructor for two compiler generations (IF 1). They
   reach the thread block through a hook (3.2), keep lock and once code
   of their own (3.4), and their globals go inside `unsafe { }` or stay
   their thread's (5.2). `tools/check_bootstrap.sh` is S1's gate.
8. **Two threads fault at once**: the kernel runs one upcall at a time per
   process (THREADS.md 3.7) and std.crash's `reportingThread` gate
   serialises the report; `threadId()` stops answering 1 on brixOS.
9. **Branching with threads**: `process_branch` copies the caller alone;
   locks other threads held stay held in the child, and every later
   kernel write to a shared page of the parent waits for other processors
   under the lock (1.7). std's own programs start processes with
   `process_spawn`/`launch` (no branch); documented for C code.
10. **Determinism**: per-pixel filters are identical in parallel; float
    reductions are not order-independent (documented; integer histograms
    are).
11. **Energy policy oscillation, and pools that start and retire in a
    loop**: hysteresis in the wake rule and the spin windows; a second
    parked before a worker retires; unparks, starts and retirements a
    second in the snapshot.
12. **QEMU at -smp 64** under TCG is slow and timing-sensitive: tests check
    results and counts, not times; benchmarks only at -smp 1/4/16 with KVM
    where the host has it.
13. **aarch64** has no std threads before L11 (IF 9.4): std.task runs
    tasks inline there, correct and serial.
14. **Linked programs**: an export entered on a std thread or a C thread
    is foreign to std (3.2, IF 9.5).
15. **The parking lot, the job claim and the workers' park** (a lost
    wake, a double grant, a job run twice, a task left with nobody): one
    compare-exchange or one word decides each; `channel_cancel`
    races grants and cancels 10^5 times on 16 threads, the L6 fixtures
    run at `-smp 64`, the claim and the park are modelled
    (`rt2/claim.mlx`, `rt3/park.mlx`), and `task_one_processor` meets
    workers at every step of their park.
16. **The stack a level of nested scope costs.** The join rule runs the
    awaited task on the joiner's stack: 2.75 KiB a level in the probe
    against 1.1 for the plain recursion (2.3). A worker's stack is 8 MiB,
    std's frames on that path are watched (`mlx4 --report=frames`), and
    running out is a fault on the hole with a report, never a hang. The
    program's own frames can be large (Nebula has 15 above 32 KiB, up
    to 119,200 bytes, step 3's report): 8 MiB are some 70 such levels,
    so recursion through them belongs on a Safe Thread with a stack to
    match.
17. **Cleanup that does not end.** A told task's waits are plain waits
    (2.6): a rollback over a dead socket keeps its scope. A Safe Thread
    is bounded by `stopMs`; for tasks the report of `MLX_TASK_CHECK` is
    all there is, as for a task that never reaches a check point.
18. **The Linux canceller's loop** (2.6) holds the cancelling thread
    until the waiters it alerted have left their calls: microseconds as a
    rule, 10 ms a round when a signal was lost. It is the adapter's cost;
    brixOS has none.

### 7.4 Nebula as the first user

What runs in loops today, all on one thread ("one thread paints",
`core/tilepool.mlx:9-10`):

| Loop | Where | Becomes |
|---|---|---|
| filters over a layer (Filter menu, filter dialog, preview with a budget) | `ui/filterdialog.mlx:340` `filterBlocks` over 256 x 256 blocks, each `filterBlock` (`:266`): read source with margin, `filters.apply`, mix, write the target's changed tiles; `applyNow` (`:394`) copies the layer first (`device_module.copy`, `:395`) | a claim and a `parallel_for` over its jobs; the preview's per-frame budget is spent by all workers |
| compositing the projection | `core/render.mlx` `update` over 256 x 256 blocks, `children` mixes every layer into a block buffer, `writeRect` into the projection | the same, the grid first put on the tile grid (as `filterBlocks` does with `gridLine`); 256 is a multiple of the 64-pixel tile |
| transforms (free, perspective, warp) | `core/transform.mlx` `resample`'s walk `blocksOf`/`next`/`generalBlock` | the same over the blocks |
| brush dabs | `brush/pixel_engine.mlx` `direct` (and `wash`) composite a dab tile by tile; `tip.forDab` makes the mask | a large dab (4 tiles and more) does its tiles in parallel; small dabs stay serial (under the grain); the next dab's mask is made while the current one composites: a `task.pipeline` of two stages, a parallel one that makes masks and a serial one that composites in order (IF 5.1). Smudge and clone read what the dab before wrote: serial |
| also | thumbnails, the histogram docker (`parallel_reduce` of integer counts), PNG sequence export of an animation (a task a frame) | |

What they need first (all found in the code):

1. **The tile pool is global and unlocked**: `core/tilepool.mlx:33-39`,
   `take`, `give`. It stays the calling thread's; R5 refuses a task body
   that reaches it.
2. **Tile reference counts are plain**: `Tile.refs` (`core/device.mlx:43-47`),
   `retain`, `release`. They change only on the calling thread, before and
   after the parallel phase.
3. **Reading a device writes it**: `lookup` (`device.mlx:186-201`) updates
   the one-entry cache `lastKey/lastTile/lastKnown` (`:80-82`), and
   `readRect` takes `*Device`. The parallel phase reads through a view
   whose lookup writes nothing (below).
4. **Writing a device inserts into its tile map and its mementos**: `place`,
   `note`, `tiles`/`touched`/`mementos` are hash maps and a list; only the
   calling thread does that (claim and settle).
5. **The scratch pool is one for all**: `scratch.common()`
   (`core/scratch.mlx:142-151`) used by `filterBlock`, `render.update`,
   `direct`, `resample`. `scratch.local()` gives the worker's own.
6. **Lazy tables with plain flags**: `color.mlx:563-569` (`tables_ready`),
   `transform.mlx:842-844` (`weightsReady`), `blend.mlx:422-423`,
   `palette.mlx:707-710`, `assistants.mlx:1026-1027` -> `std.sync.Lazy`, or
   comptime tables.
7. **Tables declared `var`**: `blend.mlx:1179,1332,1357,1373` (`MODES`,
   `SVG`, `OTHER`, `CATEGORIES`) -> `const` (after `mlx-codemap refs`,
   5.1).

**The trusted partition** (SMART-LANG L10; a user function cannot take a
task block in the first version, V1, so the caller writes the
`parallel_for` itself). The filter loop becomes:

```mlx
const copied = device_module.copy(node.*.device.?)       // copy on write: refs + 1 on every tile (device.mlx:270-290)
if copied == null { return noMemory(app) }
const p = params.*                                       // plain: captured by copy (a *const Params would be LOCAL)
var claim = device_module.claimTiles(node.*.device.?, copied.?, maskOf(image), area)   // claims on this thread
task.parallel_for(claim.jobs(), |job| {                  // job: *TileJob, one distinct job a run
    var pool = scratch.local()                           // the worker's own scratch
    filterInto(job, p, margin, locked, pool)             // job.source, job.mask: immutable views; job.pixels: unique for the claim
})
claim.deinit()                                           // settles; an explicit deinit moves the binding (SMART-LANG 4.2), so nothing drops it twice
device_module.destroy(copied.?)
```

`claimTiles(target, source, mask, area) -> TileClaim`, in
`core/device.mlx`, `unsafe` inside and audited; `TileClaim` is `@local`
and `@sealed`:

1. **Claim**, on the calling thread: every target tile over `area` is made
   the target's own (`tileWrite` breaks the sharing and notes the memento;
   `refs == 1` asserted). After it, the source's tiles over `area` are the
   source's alone; the source's tiles outside `area`, read as margin, are
   still shared with the target, and nobody writes them during the
   parallel phase.
2. **The jobs**: a list of `TileJob{ key, pixels: @owned(*[4096]u32),
   source: @immutable(...), mask: @immutable(...) }`, a 256 x 256 block (4
   x 4 tiles) each, so a margin is read once a block. The owned pointers
   and the views (sorted arrays of tile key and tile, with a lookup that
   writes nothing) are made in `unsafe`. `TileJob` is sendable;
   `claim.jobs()` is a borrow of the claim.
3. The caller's `parallel_for` over the jobs.
4. **Settle**, in the claim's `deinit` on the calling thread: tiles that
   came out uniform or unchanged are dropped, as `filterBlock`'s `differs`
   does now.

Why it is sound, and why it is **trusted, not proven**: during the
parallel phase no tile's `refs` changes (claim and settle run before and
after it, on the calling thread), the only writes go to target tiles with
`refs == 1` that no two jobs share, and none of them is in a view. The
compiler cannot prove that a copy-on-write tile still reachable from
`target` is not written, so the views and the unique pointers are an
assertion of one audited type; a body cannot keep, send or store what a
job gives it (it is a block parameter; E6007). The cost is no copy beyond
the copy-on-write breaks the serial code already makes. The other honest
option, a deep copy of the source area (16 KiB a tile: 64 MiB for a 4096 x
4096 layer on every filter run and every preview frame), is not taken.

**As built** (SMART-THREADS step 24, which has the reasons):

```mlx
const before = beforeOf(source, mask, area, margin)      // views of the layer and the selection: @immutable, a reference a tile
var blocks = device_module.blocksOf(target, area)        // the walk over the area, 256 x 256 pixels a block
while written && !device_module.finished(&blocks) {
    var claim = device_module.claimTiles(target, &blocks, budget)   // new tiles for at most 256 blocks
    task.parallel_for(claim.jobs(), |job| { filterBlock(job, before.?, numbers, margin, locked) })
    written = claim.settle()                             // the tiles that changed go into the target; false: no memory
}
```

- 1 above is not done: nothing of the target is made its own before the
  jobs run. A job's tiles are new ones, taken from the pool on the
  calling thread, and `settle` puts those that hold something else than
  before into the device (a memento noted for each, as one write). The
  old tiles stay as they are until then: the views read them, and the
  filter needs no copy of the layer.
- 2: a `TileJob` is sealed and holds numbers only; what it writes goes
  through its functions, the unsafe part in one file.
- The first need's words about the scratch pool hold (`scratch.local()`,
  a loan for one job), the third's too (`view`, a flat table).
- Counts of references change on the calling thread alone, when a view is
  made and dropped and when a claim settles.

Expected effect: the filters, the projection and transforms are per pixel
(or per block with a margin) and independent across blocks, so they scale
with the cores until memory bandwidth limits them; the per-block results
are bit-identical to the serial ones, so Nebula's existing tests stay the
oracle.

---

## 8. Single-threaded programs, costs, and the vision

### 8.1 Single-threaded programs: what changes, what it costs, how it is measured

They must not change behaviour or get slower. Every change that reaches
them, and its effect:

| Change | Where | In a single-threaded program |
|---|---|---|
| the builtins, classes, blocks, checks (C0, L0-L8) | compiler | byte-identical code unless the program uses them (IF 9.9); the frame probe only in programs that contain an `@arenaSwitch` |
| the thread record and the briefs (K1) | kernel | a pass visits the briefs of the slots in use, 16 bytes each: at most as many entries as the process table has slots today, and fewer cache lines; one more index in `running()` |
| the counts, the polled list and the deadline heap (K2c) | kernel | the pass after every kernel entry (`noteQuiet`) visits the threads in polled waits only |
| flushes (K2) | kernel | one load of the processor's own flag where it takes the lock; T is empty, so everything is freed at once as today: no IPI, no wait, also for a drop in place; a kernel write to a copy-on-write page is prepared instead of faulting |
| fetch once (K2) | kernel | the arguments a call acts on are copied before they are checked: a few words a call, a path or argv once instead of twice; inside the 1% of the lock's cycles |
| an event brought to a word wait (K2) | kernel | one test of the event thread's wait where an event is sent; a single-threaded program has no word waits before S1, and after it only its lock waits, which never happen with one thread |
| an exact-address map inside one mapping (K2) | kernel | the region table is not cut; `memory_region` answers the whole mapping where it answered the piece |
| placed addresses handed out again (K2d) | kernel | nothing: only a process that has had a second thread |
| the fault fix (K2) | kernel | only a fault on a present page with the right access changes (it runs again instead of ending the process) |
| regions and memory objects in frames (K2) | kernel | a binary search over two levels instead of a linear scan a fault |
| the bound in `mmapAt` (K2) | kernel | one compare a mapping; `no_memory` where a mapping would lie over the start stack today |
| the decided-once rule (K2) | kernel | one compare when an upcall finds a call in progress |
| the user clock (K2b + `@cycles`) | std.time | faster: no system call for a clock read |
| `unsafe { }` around the closure's globals (S1) | std | identical `.text` (probe, 0.2) |
| `make`'s acquire load and release store | std.heap | a plain `mov` each on x86_64 |
| the heap's lock on native words (S1) | std | the uncontended path is the same compare-exchange; the contended one waits instead of spinning (and is never reached with one thread) |
| the heap's large path off its lock; kept large mappings (S1) | std/bootstrap | a large block's allocation and free lose the lock and unlock and count with two atomic adds; a free reads the "threads ever started" count (one load and a branch, beside its unmap) and unmaps as today. The small path's instructions do not change |
| `pages.release` as one call (S1) | std/bootstrap | a tiny page given back is one kernel entry where it was two |
| `Once` for the once flags and `Lock` for the spin words outside the closure; the closure's own, on the seam | std | an acquire load (a plain `mov`) and the same `xchg`/`cmpxchg` uncontended: the code changes, by at most two instructions a pass |
| sql's recursive mutex asks who the thread is | std.sql | `std.thread.id()`: the identity lookup and a load, about ten instructions an `enter`, where brixOS answered the constant 1; on Linux a `gettid` system call less |
| the tiny pages' keep rule (S1) | std/bootstrap | one load and a branch when a tiny page empties |
| the closure's hook | std.crash | one load and a branch a crash report |
| the hook in the seam's wait wrappers | std/bootstrap/os | one load and a branch a waiting system call (null without std.task), beside a kernel entry |
| `std.turns` | std | unchanged (IF 11, decision 2) |
| the identity lookup | std.thread | only where std.thread, std.task or typed locks are used |
| the heap's thread cache (S3) | std.mem | not on the plain `Allocator`'s path at all: behind `std.mem.shared`, which a single-threaded program reaches only if it asks for it (3.5) |

So the S steps do change the code of every program that links std's
allocator; what they must not change is its work. **The budget**, on the
small fixed workload of 7.2, operation by operation: an allocation and its
free in a small class, the heap's path for a block no free list holds
(a slab added, blocks carved from it), a turn, a descriptor call, a
clock read of `std.time` (the user clock: none, then fewer): no
instruction more; a large block's allocation and free: at most two more
beside their system calls; a lock or once pass, a waiting system call:
at most two more; a sql mutex `enter`: the identity lookup (ten). On the
two large workloads: within 0.2% of the instructions before (they barely
reach `std.heap`: mlx4 allocates from its own arena, `nebula --script`
about 1,400 heap blocks in all, so the heap is held by the operations
above). For the kernel, each at `-smp 1` and `-smp 4`: entries visited a
pass, cycles in the lock a system call and a fault, not above step 1's
recorded median and 1%. 7.2 says how each is counted and why wall time
is not used.

A program that calls `parallel_for` from its UI thread changes only in
latency, and only for the better or not at all: its UI thread helps with
its own scope's tasks and never steals (2.3).

### 8.2 What it costs, in one place

- **Per arena allocation**: unchanged (the `lock xadd` stays). The fill
  word is alone on its cache line.
- **Per heap allocation** (3.5). Through the plain `Allocator`: the one
  heap lock, a compare-exchange uncontended; contended, a `memory_wait`
  and a `memory_wake`, two kernel entries under the one lock, so task
  bodies that allocate there slow each other down with every worker.
  Through `std.mem.shared` (S3): about twenty instructions and no lock,
  one heap-lock pass for every 16 blocks or so. A block above 32 KiB: a
  `memory_map`, and at its free in a single-threaded process a
  `memory_unmap`, as today; in a process with threads the mapping is kept
  (64 MiB of them, or 2 MiB a thread), and only a free past that bound is an
  unmap, **an IPI to every processor that runs the process and that
  processor's whole TLB**.
- **Per item of a `parallel_*`**: one store (the arena's fill put back),
  beside the body.
- **Per task, per scope, per cancel**: 2.4's table. No kernel entry while
  the pool is busy; a nested scope is two uncontended lock words; a cancel
  is one `thread_alert` for each task that waits in the kernel, not one a
  worker.
- **Per context switch**: the vector state each way (XSAVE's area: 832
  bytes with AVX, 2,688 with AVX-512; FXSAVE's 512 bytes without XSAVE)
  plus the frame, the FS write, a few accounting adds.
- **Per park and unpark of a thread whose processor has nothing else**:
  the processor goes to the boot tables and back: two CR3 writes, and the
  thread starts with an empty TLB (1.6 says why this was chosen). On each
  of them a lock acquisition and, until K2c, a pass over the briefs in
  use (65 KiB of them with every slot taken at 256 processors).
- **A wide start**: N workers woken are N kernel entries and N IPIs under
  one lock; about a millisecond at 256 processors (2.4).
- **Per kernel entry, with threads that wait in the kernel.** A thread
  in a word wait costs nothing. A thread in a polled wait (a Safe Thread
  in a read, an accept, a `wait`: `canGo`, up to 64 items for handles)
  is polled by every pass until K2c, that is by every kernel entry of
  every program while nothing waits to run (`noteQuiet`); from K2c only
  by a pass after something pollable changed (a pipe written, a packet,
  a key) and by the first processor's tick; with K5's wake lists by
  nobody. 200 Safe Threads in reads are 200 polls for each such change
  until then.
- **Per flush** (1.7): an unmap of anonymous memory in a threaded process
  is one IPI to each processor that runs it, waited for by nobody; a
  drop in place (a discard, an exact-address map over mapped pages, the
  break lowered), an object's unmap, a copy-on-write break or a branch
  also holds its caller for the round trip (without the lock); a kernel
  write
  to a copy-on-write page of a threaded process holds the lock for it.
  **An answer drops the change's pages** up to 32, the space's
  translations above that (before step 27 the whole TLB).
  The IPIs are written after the lock is released, one for all where more
  than half of the running processors are asked, else one a processor: 255
  writes at 256 processors, about 50 µs of the changing processor.
- **A pool's memory.** A worker that exists costs a thread slot (2 KiB and
  a brief), two regions, the page tables of what it touched, and every
  page its tasks touched: until it has been parked 50 ms, then at most
  8 MiB above its mark; after 1 s parked it is gone, and its pair in the
  cache holds two regions and at most 128 KiB. A pool with no work holds
  no thread.
- **Limits**: 256 threads and 15 a further processor (4,081 at 256), a
  process at most max(256, 2 x processors + 64); pools together at most
  8 x processors counted threads, one pool at most 2 x processors (K4;
  before it, a pool bounds itself at 2 x allowed processors and stops at
  `too_many`); at least 16,384 regions a process; 4,096 memory objects; 4,095
  handles a process (K6, built; 64 until then); 112 TiB of placed addresses in a
  single-threaded process's life (today's bound, kept); a threaded
  process has the same until K2d and none after. Before K2d a program
  whose large blocks do not fit the heap's cache uses addresses at the
  rate it maps: at the worst 64 workers at a megabyte a thousand times a
  second each end the process's mappings in 30 minutes (1.8).
- **Per clock read**: about 25 cycles after K2b and `@cycles`; a system
  call under the lock before (and no hot path reads it before).
- **Per `kernel` wait in a task**: the wrapper of 2.6 in user space; two
  adds on the pool word before K4, none after.
- **Per cancel**: a walk of the scope's subtree and an alert for each
  task in a kernel wait. On Linux the cancelling thread stays until those
  waits have ended: a signal each and, where one was lost, 10 ms.
- **Per long-lived background job**: a thread with its own arena (a Safe
  Thread), not a pool worker.

### 8.3 The owner's vision, item by item

| The vision asks | Here |
|---|---|
| brixOS's own threading model, Linux only an adapter | the native calls 86-101 (IF 8, 1.2); the Linux layer, std's Linux path and mlxlibc map onto them (4.2-4.4) |
| Safe Threads: isolated arenas, controlled exchange, guaranteed cleanup, no uncontrolled cross-thread access in safe Mlx | 3.1 (own arena, started on a scope, captures by move or copy), 3.2 (no two threads on one block), SMART-LANG's rules. **Guaranteed cleanup means**: a scope's end cancels and joins its threads, and one that does not stop within its deadline ends the process with a report (2.6); a handle cannot be lost, because it cannot leave its scope |
| Smart Tasks: distributed by topology, load, priority, energy | 2.3-2.5 |
| Raw Threads: scheduling, affinity, TLS, shared memory; for drivers, system programs and C/C++ | 4.1 (`spawnRaw`, `unsafe`), call 94 (priority, affinity, energy, domain), `threadlocal` (IF 9.1); for C and C++ mlxlibc's pthreads on the same calls (4.4), a step of their own (X0) right after the kernel's |
| LOCAL, SHARED, TRANSFERABLE, IMMUTABLE enforced by the compiler | SMART-LANG 3; std's types (IF 5.3) and the arena-native `Region`/`FrozenRegion` (3.3) |
| raw pointers and foreign code outside the guarantees | `unsafe`, `unsafe fn`, foreign threads (3.2), exports entered from C (IF 9.5) |
| an arena per thread | IF 9.1; every std thread, from its first instruction (3.1) |
| structured concurrency: `task.scope`, spawn, join, `parallel_for` | IF 5.1; 2.2, 2.6 |
| cooperative cancellation with cleanup | 2.6: it reaches nested scopes, Safe Threads and kernel waits, and it is delivered to a task once, so the cleanup that follows can write, flush and send. Not bounded for a task that waits for ever in its cleanup (a Safe Thread: `stopMs`) |
| errors passed to the parent | `!T` at join, the first error the scope's (2.6); traps: the proposal below |
| automatic join, no thread leaks | scopes join their tasks and Safe Threads. Raw threads are the program's own; a memory leak through a field is not prevented (3.3) |
| deadlocks prevented by API design, optional diagnostics | 2.8: join cycles, waits on buried or threadless siblings, lock holders that wait, lock order; not sibling-wait cycles among threads (diagnosed, `MLX_TASK_CHECK`) |
| automatic choice of the processor, overridable | the kernel's placement (1.6, K4) and the pool's stealing order (2.5); per scope: kind, domain, hard affinity (`task.Options`); per thread: `std.thread.Options` |
| **dynamic worker pools** | workers start on demand, spares cover blocked ones whether the work came before or after they blocked, a worker retires after a second parked and gives pages back before; no queued task is left without a thread while one can be had (2.3); the kernel's budget bounds all pools together (2.5). The budget and the kernel's own counting come with K4; before it a pool bounds itself. With no thread to be had a pool is serial and correct, with the same arena use |
| **NUMA-local memory** | **not delivered before K5.** In place before: topology with domains and distances (K4), a soft domain for each worker and stealing by distance, every page of a thread's stack and arena first touched by that thread (3.1). Missing until K5: the kernel takes frames from one list, whatever the domain of the faulting processor; std's heap is one for all domains. K5 gives a frame from the faulting processor's domain; the heap's thread cache (S3, behind `std.mem.shared`) then keeps a thread's blocks on its domain as well |
| Observatory integration (a Thread Inspector) | 6, native first on brixOS |
| the order of the work; the global lock may stay | IF 10, 7.1; the lock stays until K5 |
| single-threaded programs unchanged and not slower | 8.1, with measures that can see it |

**Contained traps (a proposal; the owner's decision, step S5).** Today a
checked-arithmetic or bounds trap anywhere ends the process, and in Mlx,
which has no catch, those are the common run-time errors: one overflowing
tile ends Nebula. A contained mode would end only the trapped task, with a
`Trapped` error at its join, when all of these hold, checked by
std.crash's upcall handler, which already gets the fault's registers: the
thread is a pool worker running a task with nothing of another task below
it on its stack (help depth 0, and not a task run by its joiner); the task
has no unjoined tasks and holds no lock (std's internal locks included,
which mark the block through the hook); the trap is a runtime check's
`ud2` in Mlx code outside std's allocator and runtime modules (the address
resolved as crash reports resolve it). Then the handler returns, with
`upcall_return`, into a fresh entry of the worker's loop at its stack's
top (an entry needs no saved registers: the loop never returns), the
worker resets its arena to the task's mark, marks the job failed, and goes
on. What is lost: the task's heap blocks and moved captures (no `deinit`
runs: reported as lost ownership) and the part of its output it wrote (its
parent gets the error and so knows). In every other case the process ends
as today. On Linux the same through the SIGILL handler and `sigreturn`. It
needs no compiler change; it changes "a trap ends the program" for task
code, which is why it is the owner's call.

---

## 9. Where the two sides meet

SMART-INTERFACE.md, and nothing beside it. This document cites it for
the API, the kinds, the diagnostics, the calls' table, the memory
protocol and the order of the steps, and conforms to the decisions the
language side's round 3 made in it (IF 12's eleven points, taken above).
What this round changed in it, each with its reason, is listed at its
end (IF 13, "Changed by the runtime side, round 3"): the discard flag is
gone and one rule stands in its place; `interrupted` is an event brought
to the waiting thread; ids are the caller's process's; the kernel alone
writes the spare word; the compatibility id left call 95; a task runs
inline at its spawn (L6's serial implementation too); a cancel is
delivered once; an unjoined Safe Thread's error; `std.thread.id()` reads
the block; `SharedAllocator.allocator()`; the reset a run of an each
body; the steps K2d, X0 and what K2, K2c, S1, S2, S3, K5 and K6 hold
now. What SMART-LANG.md should take over from this round is in IF 12.

---

## 10. Counter-programs and failure scenarios: their status

"Safe" names the mechanism at run time; "refused" the diagnostic;
"outside" means outside the guarantee and marked so.

**The round-2 critic's** (its F1-F11; the probes are in
`probes/crit2/`):

| | Program or scenario | Now |
|---|---|---|
| F1 | `killjoin.mlx`: the main thread joins a thread that never ends, by a `memory_wait` on its exit word with no deadline; `kill`, Ctrl-C or terminate is sent. Nothing made the event thread ready, so nothing was delivered | **safe**: `send` decides the event thread's word wait `interrupted` and makes it ready; `deliver` then ends the process (1.3). The same for a claimed event (the upcall runs; the handler's own word wait is a new wait, because the outcome was handed out and reset), for a stop, for a signal of the Linux view, and when the event thread ended and another took its place. `threadtest` part 1 |
| F2a | `fixedmap.mlx`: A maps page X anew at its exact address (flag 1, what mlxlibc's `mmap(MAP_FIXED)` and `madvise` send), returns at once and hands X to B; B on another processor writes X through its stale translation; the flush lands; B's write is gone | **safe**: a call that drops present pages and leaves their addresses usable holds its caller until every processor that runs the process has answered (1.7); A cannot hand X out earlier. There is no discard flag left to forget |
| F2b | a foreign allocator lowers the break and raises it again (`brk`, no mapping call) and hands the page out | **safe**: the lowering call holds its caller the same way; raising the break over pages with an incomplete item waits first (1.7) |
| F3 | `fetchtwice.mlx`: one thread spawns with a handle list, another flips an entry between the handle and 0: the kernel checked the first reading and unwrapped the second: `stop()`, for every program. The same with argv made longer between `strings` and `buildStack`, and a path that loses its end | **safe**: fetch once: the list, the strings and the path are copied into the kernel's arena and only the copies are checked and used (1.7). The call answers `invalid_handle` or makes the child |
| F4a | `crit2/park.mlx`: the one searcher scans an empty deque; a task is pushed and "a worker is searching" wakes nobody; the worker parks; the body waits in `receive` for the task's `trySend` | **safe**: a worker looks at every deque once more after it counted itself parked and left the searchers; of that look and the push's reading of `searching` one sees the other (2.3; probe `rt3/park.mlx`) |
| F4b | every worker goes into a kernel wait, then a task is pushed: "none idle, target reached", nobody starts a spare | **safe**: the push makes the blocker's test itself and starts a spare, or, at the bound with nobody running, runs the task inline at the spawn (2.3, 2.5). A task queued *before* the workers blocked, in a pool at its bound: **outside**, stated: it waits for the first worker to return (2.5) |
| F4c | a push wakes a parked worker whose retire deadline just passed | **safe**: the parked stack's word decides: popped by the waker, the worker is woken whatever its park returned; off the stack by itself, it is gone and the push starts another (2.3) |
| F4d | the inline mode ran a task "at its spawn or its join"; at its join is a hang for a body that waits for the task in a `sibling` wait first | **safe**: inline is at the spawn, always (2.3); L6's serial std.task the same (IF 10) |
| F5 | 64 workers that each allocate and free a 1 MiB buffer: every free an unmap, an IPI to every processor and its TLB; the addresses gone in 30 minutes; every small allocation behind one lock held across the mapping calls; the remedy forbidden by the budget | **safe, and stated** (3.5, 8.2): the heap keeps large mappings in a threaded process, the large path takes no heap lock, K2d hands addresses out again; the thread cache is behind `std.mem.shared`. **Outside, stated**: code on the plain allocator in task bodies shares one lock |
| F6a | a cancelled task's `defer` flushes a file, its `errdefer` sends a rollback: the wrapper answered `Cancelled` to each | **safe**: the cancel is delivered once; a told task's waits are made (2.6). **Outside, stated**: such a wait that never ends keeps the scope (a Safe Thread: `stopMs`) |
| F6b | Linux: a worker's failing task cancels the scope; the signal for a waiter is lost between the wrapper's steps (3) and (4); the worker is back in its loop and the scope's owner parked | **safe**: the thread that set the cancel word confirms: it sends again every 10 ms while a waiter is linked with the same ticket (2.6) |
| F6c | a walk that takes a child's word after it let go of the parent's reaches a frame that is gone | **safe**: the tree's words nest top-down; a child unlinks under its parent's word (2.6) |
| F6d | a Safe Thread ends, its mappings serve a new thread, and a cancel aimed at the first wakes the second out of its `receive` | **safe**: the thread marks its node ended under its scope's word before its mappings go to the cache; a canceller reaches the park record only through a live node, under that word; alerts go by id, whose generation is dead (2.6, 3.1) |
| F7 | `parallel_for` over 10^7 items whose body leaves 1 KiB each: 19 MiB a chunk with 64 workers, 1.25 GiB and a failed arena check with none | **safe**: the fill word goes back after every run of the body (IF 9.6; 2.3; probe `rt3/eachreset.mlx`) |
| F8 | S1 puts `std.sync.Lock` (which spins with `@pause()`) into closure modules: `tools/check_bootstrap.sh` fails; and wraps globals whose row says "refused" | **gone**: the closure keeps its own lock and once code (3.4); 5.2 marks each global wrapped or left |
| F9a | a Safe Thread started in L6 reaches one of std's written globals while R5 only warns; the pool runs tasks before L7 | **refused at compile time**: E7008 for thread entries from L6; S3 needs L7 (IF 10; SMART-LANG 8) |
| F9b | WebKit's threads wait for the kernel's Linux layer | **gone**: X0 needs K2 (and K3 for PI) only (4.4) |
| F10 | 200 Safe Threads in reads are polled at every kernel entry of every program | **stated** (8.2); from K2c only after something pollable changed; wake lists in K5 (1.6) |
| F11 | a slotless thread's job record from the heap, freed after its joiner claimed it, read through a queue's stale entry | **safe**: such a thread runs its tasks inline; a job's record is always in a slab, only a large context is a heap block (2.3) |
| F11 | `thread_alert` or `thread_yield` with another process's thread id; an owner word that names one | `not_found`; no alert, no yield, no boost (1.2) |

**The round-1 critic's** (C1-C12), in one line each:

| | Scenario | Now |
|---|---|---|
| C1 | a tiny page released while another processor still maps it writable; a block in it handed out and written; the write lost when the flush lands | **safe**: the release is a drop in place, which holds its caller (under the tiny lock) until every processor answered (1.7); and std keeps emptied tiny pages in a process with threads (3.4) |
| C2a | an exit word on a copy-on-write page written by the kernel; a joiner's `memory_wait` compares through its stale entry and sleeps for good | **safe**: a processor answers its flush request right after it takes the lock, before `handle`; the kernel's write completed its item in place (1.7) |
| C2b | the kernel's write faults on a page with an incomplete item inside a call it cannot make again | **safe**: `prepare` breaks copy-on-write itself and completes an item in place, under the lock (1.7) |
| C2c | a `process_branch` that waits is made again (two children); a faulting thread that waits resumes two bytes early | **safe**: a flush wait is not a `suspend`: the frame stays, the processor waits before it returns to user mode (1.7) |
| C2d | nobody readies the flush waiters | **gone**: no thread is blocked for a flush; its own processor waits (1.7) |
| C2e | the old frame of a break written in place by the other process | **safe**: the item holds the old frame (1.7) |
| C3 | `down(200)`: a recursion of scopes parks at the help limit on jobs nobody runs | **safe**: the joiner claims the unstarted job and runs it (2.3; probe `rt2/claim.mlx`); deep enough it ends in a stack fault with a report |
| C5 | 114,574 threads started and joined use the address space up (`rc1/churn.mlx`) | **safe**: std reuses the ended thread's mappings (3.1); the kernel answers `no_memory` at the bound and, with K2d, hands addresses out again (1.8) |
| C6 | a failing task's siblings wait in the kernel inside a nested `parallel_for`: nobody alerts them | **safe**: the scope tree; the cancel marks descendants and alerts each waiter by its ticket (2.6) |
| C6b | a kept alert taken by a `Lock`'s wait; an alert on a stale reading | **safe**: word waits take no alert unless they ask; an alert that does not match when sent is dropped (1.3) |
| C7 | a `Thread(T)` kept in a struct field is never joined | **refused**: MLX-E6007 (a `@local` borrow; SMART-LANG 5.11); the thread ends with its scope whatever the handle does |
| C8 | the 257th region; a `shared` word's key; the 33rd memory object | **safe**: tables in single frames (1.8, probe `rt2/twolevel.mlx`); `shared` is `unsupported` until X1 (1.3) |
| C9 | a single-threaded program's passes walk 256 thread records | **gone**: passes read the briefs of the slots in use (1.1); counted (7.2) |
| C11 | a 64 KiB frame steps over a one-page guard (`rc1/bigframe.mlx`) | **safe**: a 64 KiB hole and the compiler's probe of frames above 32 KiB (IF 9.1) |
| C12 | a main thread that recurses below the `[stack]` mapping as first read becomes foreign | **safe**: bounds from the mapping's end and the limit (3.2, probe `rt2/mainstack.mlx`) |

**The round-0 critic's** (R1-R15), in one line each:

| | Scenario | Now |
|---|---|---|
| R1, R2 | stages and a source as tasks with blocking channel operations, at `-smp 1`; more blocked stages than threads | **refused**: MLX-E7018; behind `unsafe`, the `taskDepth` trap. As a pipeline it is `task.pipeline`, as loops Safe Threads (2.7) |
| R3 | an alert for scope S reaches a worker that moved on to another task | **safe**: the ticket of the wait it was sent for is gone from the word; dropped (1.3) |
| R4 | a hand-over, then an alert or an upcall before the woken thread runs | **safe**: decided `handed`; the call returns 0 (1.3) |
| R5 | a processor does not answer a flush within 200 ms | **safe**: nothing it may translate is reused; held and reported (1.7) |
| R6 | every worker blocked in I/O while work is queued | **safe**: the thread about to block, and a push that comes after, wake or start a spare; with K4 the kernel wakes the spare parked ahead (2.5). At the pool's bound: F4b above |
| R7 | two threads on one r14 | **safe**: the stack check makes the second foreign (3.2) |
| R8 | a C thread given a 1 GiB arena | the short record (4.4) |
| R9 | `freeze(copied)` in Nebula | not written: `claimTiles`, trusted and said so (7.4) |
| R10 | `turns.turn` on the main thread under an always-open root scope | there is no root scope; a scope that only holds Safe Threads does not restrict turns (E7015's narrow form, SMART-LANG 7.3) |
| R11 | eight long jobs on four processors starve `parallel_for` | long jobs are Safe Threads (3.1) |
| R12 | a thread that never reaches a check point keeps its scope waiting | joined with a deadline, then a report and the process ends (2.6) |
| R13 | a lock-order inversion in a release build | MLX-E7017 across functions; the level trap (2.8) |
| R14 | recursive scopes, each a region and an unmap | a scope is a struct in a frame (2.3) |
| R15 | three clock system calls a task | none by default (2.4) |

**The language's counter-programs** (CP1-CP20, R1.1-R1.13) are SMART-LANG
10. This side's part in them: CP12 (a region sent to another process:
the unmap of an object's mapping waits for every processor, 1.7, 3.3),
CP13 and CP-R1 (the `taskDepth` trap behind E7018), CP16 (the debug check
in `std.thread.Turns` behind E7015).

**Outside the guarantee, and marked**: `spawnRaw` and `RawThread`
(`unsafe fn`), `PiMutex` and the word layer, C code through mlxlibc,
exports entered from C (foreign to std, 3.2; IF 9.5), every `unsafe { }`
block, a thread that writes memory another thread drops or unmaps at
that moment, a wait in a cancelled task's cleanup that never ends, and
code on the plain allocator that contends on the heap's one lock.

---

## Appendix A: std's module-level vars, from the code graph

Made from `mlx-out/bin/mlx-codemap json` (every symbol and every use, with
its kind) by three scripts in `probes/scripts/`:
`classify.py` lists the module-level `var`s of `std/src` and
`std/bootstrap` (657 in 107 files) and, for each, every use in the whole
repository: a `write` use, an assignment (plain or compound, to the global,
a field or an element of it), or an address use (`&g`, also through a
module prefix); `addr.py` resolves the callee of each `&g` passed as an
argument and reads whether that parameter is `const`; `final.py` assigns
the classes. **C**: never written, and its address goes only into `*const`
or `[*]const` parameters (or a `const` pointer cast). **I**: never assigned
by name, but its address leaves as an integer (`@intFromPtr(&g)`): read
by hand (5.1). Written ones: **L** a lock word (a name ending in lock or
guard), **A** written with atomics, **O** a once flag (`*Ready`, `*Done`,
`loaded`, `installed`, ...), **K** a cache (`cache`, `kept`), **M** the
rest. Counts: C 276, I 89, O 28, L 18, A 9, K 47, M 190. The scripts are
run again before each migration step; a "C" is a candidate, confirmed with
`mlx-codemap refs` before it becomes `const`.

- `std/bootstrap/debug_allocator.mlx`: M pageWatcher
- `std/bootstrap/os/host.brixos.mlx`: O primed; M remembered cookies infoScratch selfUser
- `std/bootstrap/os/upcalls.mlx`: O installed; M handlers handled queued takenRecords
- `std/bootstrap/page_allocator.mlx`: M watchAlloc watchFree
- `std/bootstrap/tinypage_allocator.mlx`: M region
- `std/src/aac.mlx`: C SAMPLING_RATES
- `std/src/aac/tables.mlx`: C LENGTHS_1 CODES_1 VALUES_1 LENGTHS_2 CODES_2 VALUES_2 LENGTHS_3 CODES_3 VALUES_3 LENGTHS_4 CODES_4 VALUES_4 LENGTHS_5 CODES_5 VALUES_5 LENGTHS_6 CODES_6 VALUES_6 LENGTHS_7 CODES_7 VALUES_7 LENGTHS_8 CODES_8 VALUES_8 LENGTHS_9 CODES_9 VALUES_9 LENGTHS_10 CODES_10 VALUES_10 LENGTHS_11 CODES_11 VALUES_11 LENGTHS_SF CODES_SF VALUES_SF LONG_START LONG_BANDS LONG_OFFSETS SHORT_START SHORT_BANDS SHORT_OFFSETS TNS_MAX_BANDS_LONG TNS_MAX_BANDS_SHORT
- `std/src/build.mlx`: M arenaBase arenaPoison
- `std/src/build/cache.mlx`: M memo
- `std/src/crash.mlx`: O installed; A reportingThread; K cachedPath cachedPathLength cachedImage cachedSize cachedIndex cachedIndexBytes cachedCount cachedSymbols cachedSymbolsSize cachedStrings cachedStringsSize; M arenaBase arenaRoom contextPointer contextLength contextBuffer entered reportMessage reportMessageLength reportRecord reportRecordLength reportFrames reportFrameCount reportFirstFrame reportNext reportStatus reportRoom reportScratch reportMapsLength withoutNames faultWhileNaming mappingsOfProgram describeScratch demangleTables demangledText
- `std/src/crash_os.brixos.mlx`: M handler faultInfo faultRegisters
- `std/src/crc.mlx`: A tablesReady cksumReady; M crcTables powers cksumTable
- `std/src/crypto/mpi.mlx`: M smallPrimes smallPrimeCount
- `std/src/diagnostics.mlx`: M gpuMemory framesState framesMemory frameCount frameStarted frameFirst framesWritten framesStartup framesPath framesPathLength
- `std/src/events.mlx`: M handlers
- `std/src/flate/deflate.mlx`: C GOOD LAZY NICE CHAIN FUNC
- `std/src/flate/inflate.mlx`: C LBASE LEXT DBASE DEXT ORDER; A fixedReady; M lenfix distfix
- `std/src/flate/trees.mlx`: C EXTRA_LBITS EXTRA_DBITS EXTRA_BLBITS BL_ORDER; A staticReady; M staticLtree staticDtree distCode lengthCode baseLength baseDist
- `std/src/fontconfig/config.mlx`: O prgnameDone; L currentLock prgnameGuard; M current prgname
- `std/src/fontconfig/confparse.mlx`: M availableFiles
- `std/src/fontconfig/env.mlx`: O loaded; L guard; M table count listed
- `std/src/fontconfig/lang.mlx`: L guard defaultsGuard; A loaded; M names bits charsets ofBit countrySets countrySetCount defaults
- `std/src/fontconfig/mem.mlx`: O heapReady; L liveBlocks; M heap
- `std/src/fontconfig/objects.mlx`: L guard; M builtinNames others otherCount otherRoom nextId
- `std/src/fontconfig/scan.mlx`: M languageNames
- `std/src/fontconfig/strings.mlx`: L foldGuard; A folds; M foldCount foldBytes
- `std/src/h264/decode.mlx`: C ZIGZAG4 ZIGZAG8 NORM4 NORM8 CHROMA_QP BLK_RASTER skipDeblocking B_PRED0 B_PRED1
- `std/src/h264/tables.mlx`: C CABAC_INIT_I CABAC_INIT_PB RANGE_LPS NEXT_MPS NEXT_LPS COEFF_TOKEN_LENGTHS COEFF_TOKEN_CODES COEFF_TOKEN_DC_LENGTHS COEFF_TOKEN_DC_CODES TOTAL_ZEROS_LENGTHS TOTAL_ZEROS_CODES TOTAL_ZEROS_DC_LENGTHS TOTAL_ZEROS_DC_CODES RUN_BEFORE_LENGTHS RUN_BEFORE_CODES ALPHA BETA TC0 DEFAULT_4X4_INTRA DEFAULT_4X4_INTER DEFAULT_8X8_INTRA DEFAULT_8X8_INTER CBP_INTRA CBP_INTER SIG8X8 LAST8X8
- `std/src/h265.mlx`: C DEFAULT_INTRA DEFAULT_INTER
- `std/src/h265/decode.mlx`: C LEVEL_SCALE QPC_TABLE CTX_MAP_4X4 DST INTRA_ANGLE INV_ANGLE COMBINED_L0 COMBINED_L1 SAO_DX SAO_DY; O scansReady; M DIAG2 DIAG4 DIAG8 HORIZ4 VERT4 HORIZ2 VERT2
- `std/src/h265/tables.mlx`: C INIT_VALUES TRANSFORM EPEL QPEL TC BETA
- `std/src/heap.mlx`: I own; M ownState ownWatch heap words
- `std/src/leaks.mlx`: M state watching arena arenaMark releasedMark describer buffers snapshotPath snapshotLength lastSnapshot events mainFrame nameUsed gpuChanges
- `std/src/mp4.mlx`: C SAMPLING_RATES
- `std/src/shaping/arabic.mlx`: C STATES MODIFIER_COMBINING_MARKS
- `std/src/shaping/arabicpua.mlx`: C U8 U16
- `std/src/shaping/arabictable.mlx`: C JOINING JOINING_RANGES SHAPING LIGATURES LIGATURES_MARK LIGATURES_3
- `std/src/shaping/blob.mlx`: I emptyBlob
- `std/src/shaping/buffer.mlx`: I emptyBuffer
- `std/src/shaping/cfftable.mlx`: C STRING_OFFSETS STANDARD_ENCODING_TO_SID EXPERT_CHARSET_TO_SID EXPERT_SUBSET_CHARSET_TO_SID
- `std/src/shaping/colr.mlx`: I zeroLine
- `std/src/shaping/common.mlx`: I languages defaultLanguage; M localeFunction
- `std/src/shaping/draw.mlx`: I emptyFuncs
- `std/src/shaping/face.mlx`: I emptyFace
- `std/src/shaping/font.mlx`: I defaultFuncs nilFuncs nullFont adaptorFuncs
- `std/src/shaping/hebrew.mlx`: C DAGESH_FORMS
- `std/src/shaping/indictable.mlx`: C TABLE RANGES SINGLES
- `std/src/shaping/machines.mlx`: I INDIC_TRANS_KEYS INDIC_KEY_SPANS INDIC_INDEX_OFFSETS INDIC_INDICIES INDIC_TRANS_TARGS INDIC_TRANS_ACTIONS INDIC_TO_STATE_ACTIONS INDIC_FROM_STATE_ACTIONS INDIC_EOF_TRANS INDIC_PROGRAM_OFFSETS INDIC_PROGRAM KHMER_TRANS_KEYS KHMER_KEY_SPANS KHMER_INDEX_OFFSETS KHMER_INDICIES KHMER_TRANS_TARGS KHMER_TRANS_ACTIONS KHMER_TO_STATE_ACTIONS KHMER_FROM_STATE_ACTIONS KHMER_EOF_TRANS KHMER_PROGRAM_OFFSETS KHMER_PROGRAM MYANMAR_TRANS_KEYS MYANMAR_KEY_SPANS MYANMAR_INDEX_OFFSETS MYANMAR_INDICIES MYANMAR_TRANS_TARGS MYANMAR_TRANS_ACTIONS MYANMAR_TO_STATE_ACTIONS MYANMAR_FROM_STATE_ACTIONS MYANMAR_EOF_TRANS MYANMAR_PROGRAM_OFFSETS MYANMAR_PROGRAM USE_TRANS_KEYS USE_KEY_SPANS USE_INDEX_OFFSETS USE_INDICIES USE_TRANS_TARGS USE_TRANS_ACTIONS USE_TO_STATE_ACTIONS USE_FROM_STATE_ACTIONS USE_EOF_TRANS USE_PROGRAM_OFFSETS USE_PROGRAM
- `std/src/shaping/memory.mlx`: I allocatorReady cCalloc; M allocator cRealloc cFree
- `std/src/shaping/nametable.mlx`: I MS_CODES MS_OFFSETS MAC_CODES MAC_OFFSETS
- `std/src/shaping/otfont.mlx`: I otFuncs
- `std/src/shaping/outline.mlx`: I recordingFuncs
- `std/src/shaping/paint.mlx`: I emptyFuncs
- `std/src/shaping/paintextents.mlx`: I drawFuncs paintFuncs
- `std/src/shaping/post.mlx`: I macReady; M macOffsets
- `std/src/shaping/serialize.mlx`: I formatListReady; M formatList
- `std/src/shaping/set.mlx`: I emptySet emptyMap
- `std/src/shaping/shape.mlx`: I emptyPlan; M shaperNames
- `std/src/shaping/tags.mlx`: C NEW_SCRIPTS NEW_TAGS
- `std/src/shaping/tagtable.mlx`: I LANGUAGES2 LANGUAGES3
- `std/src/shaping/thai.mlx`: C SD_MAPPINGS SDL_MAPPINGS SL_MAPPINGS RD_MAPPINGS ABOVE_START ABOVE BELOW_START BELOW
- `std/src/shaping/unicode.mlx`: I emptyFuncs defaultFuncs icuFuncs scriptTableReady; M scriptTable
- `std/src/shaping/usetable.mlx`: C U8 U16
- `std/src/shaping/voweltable.mlx`: C RULES
- `std/src/sql/ddl.mlx`: O joinedReady; M joined
- `std/src/sql/engine.mlx`: O noValueReady; M noValue
- `std/src/sql/mem.mlx`: O heapReady; L liveBlocks; M heap
- `std/src/sql/os.brixos.mlx`: M inodes inodesWord
- `std/src/sql/os.mlx`: M inodes inodesWord
- `std/src/sql/query.mlx`: O joinedReady; M joined decimalBuffer viewDepth
- `std/src/sql/write.mlx`: O messageReady; M messageBuffer
- `std/src/timezone/tzdata.mlx`: C ID_STARTS ID_ZONES ID_CANONICAL ID_REGIONS ZONE_FIRSTS ZONE_INITIAL_RAWS ZONE_INITIAL_SAVES ZONE_FINAL_YEARS ZONE_FINAL_RAWS ZONE_FINAL_FIRSTS FINAL_MONTHS FINAL_DAY_KINDS FINAL_DAYS FINAL_WEEKDAYS FINAL_ATS FINAL_AT_KINDS FINAL_SAVES TRANSITION_TIMES TRANSITION_RAWS TRANSITION_SAVES
- `std/src/truetype/calc.mlx`: C arctanTable
- `std/src/truetype/cffload.mlx`: I standardText; O standardStringsReady; M standardStrings
- `std/src/truetype/psnames.mlx`: I aglText; O aglReady; M aglNames aglValues
- `std/src/truetype/render.mlx`: M colorRender
- `std/src/truetype/sfnt.mlx`: I macText; O macNamesReady; M macNames
- `std/src/turns.mlx`: I residency; O located; M releasedTurns
- `std/src/ui/scheme.mlx`: O known; M current fallback hasFallback
- `std/src/unicode/breaks.mlx`: O ucharsFuncsReady; M found statuses raw effective absorbed ucharsFuncs
- `std/src/unicode/calendar.mlx`: C MONTH_DAYS DAYS_BEFORE LEAP_DAYS_BEFORE DATE_LINES CALENDAR_LIMITS GREGORIAN_LIMITS CHINESE_LIMITS HEBREW_LIMITS ISLAMIC_LIMITS PERSIAN_LIMITS INDIAN_LIMITS CE_LIMITS; L erasLock; A erasRead; M eraStarts erasCount erasCurrent defaultZone defaultZoneLength hostBuffer
- `std/src/unicode/calendar/systems.mlx`: C DAYS_BEFORE HEBREW_MONTH_LENGTH HEBREW_MONTH_START HEBREW_LEAP_MONTH_START UMALQURA_MONTHLENGTH UMALQURA_YEAR_START_FIX PERSIAN_NUM_DAYS; O monthCacheReady yearCacheReady; L monthCacheLock yearCacheLock; K monthCacheKeys monthCacheValues monthCacheUsed yearCacheKeys yearCacheValues yearCacheUsed
- `std/src/unicode/charmaps/tables.mlx`: C UPPER
- `std/src/unicode/charsets.mlx`: C WINDOWS_1252_HIGH
- `std/src/unicode/collation.mlx`: I emptyRules; L cacheLock; K cache; M availableList availableTotal
- `std/src/unicode/collation/elements.mlx`: L rootLock; A rootReady; M hanPlaces tableContractions rootContractions usedPrimaries groupStarts groupCodes firstSecondary firstSecondaryTertiary lastSecondary lastSecondaryTertiary ducetVariableTop
- `std/src/unicode/collation/rules.mlx`: C LOCALE_KEYS_STARTS LOCALE_VALUES_STARTS RULES_KEYS_STARTS RULES_VALUES_STARTS HAN_RANGES
- `std/src/unicode/converters.mlx`: M defaultToU defaultFromU tableNames
- `std/src/unicode/enumeration.mlx`: K kept keptText keptCount
- `std/src/unicode/format/date/generator.mlx`: I emptyUnits; L cacheLock; K cachedCount cachedNext cachedIds cachedSkip cachedGenerators
- `std/src/unicode/format/date/patterns.mlx`: C LETTER_FIELDS FIELD_LEVELS
- `std/src/unicode/format/date/symbols.mlx`: C SIZES OFFSETS; L cacheLock; K cachedCount cachedNext cachedData cachedKind cachedNs cachedNsLength cachedSymbols
- `std/src/unicode/format/date/zonenames.mlx`: L cacheLock; K cachedId cachedLength cachedType
- `std/src/unicode/format/number/currency.mlx`: O keptReady codesReady; K keptKeys keptCopies keptLengths; M codeCopies
- `std/src/unicode/format/number/data.mlx`: O slotsReady; M slotIds slotCopies slotLengths
- `std/src/unicode/format/number/decimalformat.mlx`: O nameCacheReady; L nameLock; K nameCacheNext nameCacheData nameCacheEntries nameCacheCounts nameCachePools nameCacheUsed
- `std/src/unicode/format/number/skeleton.mlx`: M scratch
- `std/src/unicode/locale.mlx`: M isoLanguages isoCountries
- `std/src/unicode/locale/data.mlx`: C LIKELY_KEYS_STARTS LIKELY_VALUES_STARTS LANGUAGE_ALIAS_KEYS_STARTS LANGUAGE_ALIAS_VALUES_STARTS SCRIPT_ALIAS_KEYS_STARTS SCRIPT_ALIAS_VALUES_STARTS TERRITORY_ALIAS_KEYS_STARTS TERRITORY_ALIAS_VALUES_STARTS VARIANT_ALIAS_KEYS_STARTS VARIANT_ALIAS_VALUES_STARTS LANGUAGE_OVERLONG_KEYS_STARTS LANGUAGE_OVERLONG_VALUES_STARTS TERRITORY_OVERLONG_KEYS_STARTS TERRITORY_OVERLONG_VALUES_STARTS KEY_KEYS_STARTS KEY_VALUES_STARTS LEGACY_KEY_KEYS_STARTS LEGACY_KEY_VALUES_STARTS TYPE_KEYS_STARTS TYPE_VALUES_STARTS LEGACY_TYPE_KEYS_STARTS LEGACY_TYPE_VALUES_STARTS PREFERRED_TYPE_KEYS_STARTS PREFERRED_TYPE_VALUES_STARTS SPECIAL_TYPE_KEYS_STARTS SPECIAL_TYPE_VALUES_STARTS ALPHA3_KEYS_STARTS ALPHA3_VALUES_STARTS AVAILABLE_KEYS_STARTS AVAILABLE_VALUES_STARTS
- `std/src/unicode/locale/defaults.mlx`: O defaultKnown; M defaultText defaultLength
- `std/src/unicode/locale/resources.mlx`: O tried; M base localeCount keyCount localeTable keyTable entryTable stringOffsets stringBytes
- `std/src/unicode/normalize.mlx`: I instances
- `std/src/unicode/properties.mlx`: K nameCache nameCacheCount
- `std/src/unicode/tables.mlx`: C PROPERTY_INDEX PROPERTY_BLOCKS PROPERTY_CORE PROPERTY_EXTRA PROPERTY_BITS0 PROPERTY_BITS1 CASE_INDEX CASE_BLOCKS CASE_UPPER CASE_LOWER CASE_TITLE CASE_FOLD CASE_MIRROR CASE_BRACKET CASE_FLAGS DECOMPOSITION_CODES DECOMPOSITION_INFO DECOMPOSITION_DATA COMPOSITION_KEYS COMPOSITION_VALUES SPECIAL_LOWER SPECIAL_TITLE SPECIAL_UPPER FOLD_INFO SCX_FIRST SCX_LAST SCX_OFFSET SCX_DATA NUMERIC_NUMERATORS NUMERIC_DENOMINATORS COLLATION_INDEX COLLATION_BLOCKS COLLATION_RECORDS COLLATION_CES CONTRACTION_FIRST CONTRACTION_INFO CONTRACTION_CES CONTRACTION_CODES IMPLICIT_FIRST IMPLICIT_LAST IMPLICIT_BASE IDNA_INDEX IDNA_BLOCKS IDNA_RECORDS IDNA_DATA BLOCK_FIRST BLOCK_LAST BLOCK_CODE; I SPECIAL_CODES SPECIAL_DATA FOLD_CODES FOLD_DATA
- `std/src/vp9.mlx`: C LITERAL_TO_FILTER SEGMENT_FEATURE_BITS SEGMENT_FEATURE_SIGNED
- `std/src/vulkan/loader.mlx`: M builtIns builtInCount
- `std/src/wayland/transport/backend.brixos.mlx`: O loopsReady knownEnvironmentSet; M loops knownEnvironment

---

## Critic (round 3)

A fresh reading against HEAD 732c16140 (the kernel files read with
`git show HEAD:`, since the working tree has another job's edits and its
line numbers differ), SMART-INTERFACE.md and SMART-LANG.md. Probes in
`probes/crit3/` (`run.sh` builds and runs them; no file
of the repository changed, QEMU not run).

**Verdict: not sound yet, and close.** The architecture stands and none
of the points below needs a new mechanism; each is a rule changed or a
sentence added. But four claimed guarantees fall to a counter-program
(H1 to H4), and two of the early steps' texts are wrong or silent where
an implementer would follow them into a bug (H2 in S1, H5 in K2). K1 can
be built as written.

**What was checked and holds.** The facts of section 0, sampled:
`process.mlx:483-534`, `memory.mlx:391-396, 653-671`, the passes of
`scheduler.mlx`, `trap.mlx:108-112`, `events.mlx` (`next` hides claimed
events while the upcall runs, so a handler's own word wait is not
interrupted again), `mlx-codemap callers Process.prepare` (101 sites, 14
files, 54 in the Linux layer), the six callers of `Space.activate`,
eleven handle kinds (thread is 12), calls up to 85. I found no failing
interleaving in the flush order of 1.7 (epoch after the entries, answers
in `take`, after the lock, in the hold and in the flush wait; completion
in place ends), in the event brought to a word wait (1.3), in the ticket
protocol of a kernel wait's cancel (2.6), or in the park protocol **for
idle parks** (2.3). The round-2 points F1 to F11 are answered in the
design, with the exceptions below.

### Problems, by weight

**H1. A worker parked in a join counts as running: queued work is left
with nobody, below the pool's bound (2.3, 2.5; S3).** 2.5 says "only
`kernel` waits count: a lock's wait, a join's park and an idle park do
not". A worker in step 4 of the join rule is not on the parked stack (it
parks on the job's word), is not a searcher and is `active`. So the
push's test `active - blocked < target` and its inline test
`active - blocked == 0` both take it for a worker that "runs a task and
will look when it ends". It ends when its awaited job does, and that job
may sit in a kernel wait.

- The program: three request tasks on a machine with target 3, each
  `task.scope |t| { const a = t.spawn { read(upstream) }; ...; try
  a.join() }`; the children were stolen by spares and wait in their
  reads. Now 3 workers are join-parked and 3 kernel-blocked:
  `active - blocked` is 3, the target. The body spawns one more task and
  waits for its `trySend` in a `receive` (2.3 names this very pattern as
  safe: "a thread that waits outside a join ... does not strand the
  tasks it spawned"), or goes back to its `accept`. The push finds no
  searcher, nobody parked, the target reached, somebody "running": the
  task stays queued. Two more threads could be had. Until an upstream
  answers, nothing runs: a hang with the `receive`, a server that takes
  no new connection otherwise.
- Probe `crit3/joinpark.mlx`: the runtime's own `rt3/park.mlx` with one
  more kind of task (a join's park: no `blocked`, as 2.5 has it) and a
  bound of 6: **exits 2, every run** (the plain task is never run).
  `joinpark_counts.mlx`, the same with a join's park counted as a kernel
  wait is: exits 13, three runs.
- 2.5 is also at odds with itself for K4: there "every counted thread
  that blocks in a call that is no idle park" counts, which takes in
  lock waits (the case 2.5 excludes one paragraph earlier) and join
  parks. Nothing says which of std's word waits pass the flag `idle`.
- `rt3/park.mlx` models one queue with a global count; "the last
  searcher that takes a task **while more is queued**" reads that count
  (`park.mlx:194-195`). The design has per-worker deques and no such
  count.

**H2. The exit word lives in the pair, and the pair is taken again as
soon as it reads 0: a join waits for another thread (3.1, 4.1; S1).**
3.1: the pair record holds the exit word; the ending thread "puts its
pair into the cache, and calls `thread_exit`"; "the pair is taken again
only once its exit word reads 0"; `RawThread.join` "waits on the word".
Nothing ties the reuse to the join.

- Thread A ends: the word is 0, the pair in the cache. Any other thread
  spawns B on that pair: the word is B's (not 0). Now A's owner calls
  `join`: it reads a word that is not 0 and waits for **B**. If B is a
  pool worker or an event loop, for as long as the program runs. For a
  Safe Thread the same happens in "the short wait for the exit word"
  after the parking lot granted the join: the scope's end then waits
  `stopMs`, reports a thread "still running" that ended long ago, and
  ends the process with status 70.
- Probe `crit3/pairjoin.mlx` (host threads, the exit word written by
  `CLONE_CHILD_CLEARTID`, the shape 1.2 keeps): **exits 2** (the join of
  the ended thread does not return in two seconds). `pairjoin_by_id.mlx`
  (the join waits only while the word still holds the id of the thread
  it joins): exits 13.
- `thread_churn` (7.2) starts and joins one after the other and cannot
  see it. mlxlibc today lets the **joiner** give the block back
  (`compiler/libc/pthread.mlx:312-320`); 4.4's "kept and reused ... as
  std keeps its pairs" must not lose that.

**H3. Job records and deques are not type-stable: a thief between its
two compare-exchanges writes into memory that is a job no more (2.3,
3.3; S3, wider in S4).** 2.3 rests on "a slab is memory that stays".
But "a chunk goes back [to the pool's chunk cache] when its owner's
deque is empty", and the cache also serves `Region` (3.3: "a chunk list
from the pool's chunk cache") and the other size classes.

- A steal is "a compare-exchange on the victim's deque and one on the
  job" (2.4). Thief W takes the entry of job J out of the main thread's
  outside deque and loses its processor before the second one. The main
  thread joins J (it was `queued`: it claims and runs it), its scope
  ends, it gives its slot back; its deque is empty, so J's chunk goes to
  the cache. A `Region` takes the chunk and a task writes its data, or a
  worker carves it for the 1 KiB class and a context's captures lie
  where J's first word was. W runs again and compare-exchanges 8 bytes
  of that data from (generation, queued) to (generation, running): when
  they match (a zero and a small number, side by side), safe data is
  changed (a `FrozenRegion`'s too) and the 8 bytes after it are called
  as a function.
- S4 widens it without any preemption: "remote thefts take half the
  deque" and a group's inbox hold entries of another thread's records,
  and the rule for giving a chunk back looks at the owner's deque only.
- The same question has no answer for the deque itself: where its header
  and buffer live, and what a thief reads when the victim retired (its
  arena header serves the next thread, 3.1) or grew its buffer.

**H4. A scope's cancel does not reach its own body in a `sibling` wait
(2.6 against IF 5.1, IF 9.7; S3).** IF 5.1 hands `Cancelled` to "a
thread's `sibling` wait" under a cancelled scope and IF 9.7 says "a
cancel unparks it". 2.6 gives a canceller two ways to a waiting thread:
a scope's list of **kernel** waiters, and a **Safe Thread's node**. A
scope body in `receive` on the main thread is in neither; a Safe Thread
that opened scope S and waits in its body is reached through its node,
which hangs under the scope that started the thread, not under S.

- `task.scope |s| { _ = s.spawn { return Failure.Broken }; const line =
  try lines.receive() }`: the task fails after the body parked; fail
  fast sets S's cancel word and walks S's subtree; the body's park
  record is not in it. The body waits for ever, and with it the scope
  that IF 5.1 says returns the task's error. The same for
  `Options.deadline`: only "the scope's own join parks with it".

**H5. What a copy-on-write break leaves in the page table while its
item is pending is not said (1.7; K2).** Today the break stores the new
frame **writable at once** (`memory.mlx:659-663`). 1.7 says who waits
(the faulting thread) and the invariant ("nobody writes the new frame
while a stale read-only translation still shows the old one"), not the
entry.

- With the entry as today: thread A on processor 1 breaks page X (old
  frame F, new G) and waits. Thread C on processor 3 has no translation
  of X: its processor walks the tables, finds G writable, and C writes
  X and then sets a flag on another page, **without a fault**. Thread B
  on processor 2 reads the flag, then X through its stale translation
  of F: the old value. B saw C's later store and not its earlier one.
  7.2's own copy-on-write test ("one writes a shared page and signals,
  the other must read the new value") fails with three threads.
- The row "a write to a page whose break ... is pending" faults implies
  the entry stays read-only. It has to be written down; it is the kind
  of error risk 2 of 7.3 names.
- Beside it, a claim about the code that does not hold: "a kernel write
  to a copy-on-write page happens only after a branch". `node_map` maps
  a file's pages copy-on-write (`native/nodes.mlx:744`), and mlxlibc's
  file `mmap` is that call (`sys_calls.brixos.mlx:316`): the data pages
  of every shared object, and every relocation after a `dlopen`. In a
  threaded C program each first write to such a page is a break, an IPI
  round and every processor's TLB; 8.2 does not have the row.

**H6. The plan has no owner for L6's Safe Threads, and per-thread
arenas cannot be released before S3 (7.1, IF 5.2, IF 10).**

- IF 10 and SMART-LANG 8 put `Scope.thread` (a real, concurrent thread
  that the scope's end cancels and joins) into L6, needing L5 and S1.
  7.1 has nodes, cancel words, the parking-lot join, `stopMs` and the
  error rule in **S3**, and no row for std's part of L6. Kernel waits
  are ended by `thread_alert`, which is K3, not among L6's needs. And
  7.3 (6) wants std's `@shared` declarations "in S2, before a Safe
  Thread can reach them (L6)", but L6 does not need S2.
- `std.thread.Turns` is S3 (IF 5.2). From S1 a raw thread, and from L6 a
  Safe Thread, runs on an arena of its own that only fills: every
  aggregate above 1 KiB, or that escapes, goes there
  (`compiler/selfhost/ir/escape.mlx:1-12, 53-54`), so a thread that
  loops ends in the arena's trap after 1 GiB.
- `std.turns` is left as it is (5.2), and it caches **one** arena for
  the process (`turns.mlx:36, 163-167`). E7015 keeps thread entries
  out from L6; nothing keeps a raw thread out in S1, also not out of
  library code that turns inside. Its `turn` puts back the fill word of
  the arena that was found first, another thread's.

**H7. Smaller: claims, numbers and rules that do not hold as written.**

- **The heap's `liveBytes` (3.5, S1).** The large path's adds become
  atomic and leave the lock; the small path "does not change", so it
  goes on with a plain add under the lock
  (`general_purpose_allocator.mlx:189, 209, 230`) on the same word.
  Updates are lost; `heap_shared_cache`'s "exact counts" reads it.
- **K2c's test** wants 2,000 parked threads; the table holds 1,201 at
  64 processors and a process 256 (1.1), and 7.2 tests up to `-smp 64`.
- **Ids.** 18 bits of generation with "the lowest free slot": a program
  that starts and ends threads one after the other uses one slot, and
  its ids repeat after 262,144 starts (44 minutes at 100 a second).
  "The generation tells a dead owner from a new thread" holds until
  then.
- **"Every process waits for another"** (`scheduler.mlx:461-481,
  648-651` at HEAD; `trap.mlx:543-545` then restarts the shell and
  frees every process). `wakesAlone` has no word for a word wait. A
  program whose threads deadlock (2.8: diagnosed, not prevented) on a
  console whose shell waits for it makes the kernel start over. Whether
  that is wanted has to be decided where `WaitKind.memory` is added.
- **The registry** (3.2) is read without a lock and "written at a
  thread's start and end": if an end moves or clears entries, a lookup
  that runs then calls a live thread foreign in the middle of a lock's
  level bookkeeping.

**H8. Costs and omissions not stated.**

- A `kernel` wait in a task takes its scope's waiter-list word twice,
  adds to one process-wide ticket count and, before K4, to the pool
  word (2.6): three shared lines for every waiting call of every task;
  2.4 calls the words "uncontended", which they are not when one
  `parallel_for`'s bodies read files. A cancel's walk holds the cancelled scope's word over its
  whole subtree (2.6).
- **The profiler samples one thread**: the main one, or one chosen by
  name (`tools/profile/main.mlx:25-27`). After N1 a filter's time is in
  many workers, and `mlx-codemap hot` shows the main thread in a join.
  Section 6 is silent; CLAUDE.md names this tool as the way to profile.
- Raw threads' "direct control of scheduling and affinity" is calls 94
  and 95, which are K4 (phase D), not phase A; 8.3's row does not say
  so.
- K2 is one step with about a dozen mechanisms (7.1). Fetch once, the
  write flag, regions and memory objects in frames, the bound in
  `mmapAt` and the loaded sets need no second thread and can pass the
  existing checks alone.

### Fixes I would accept (same order)

- **H1.** A join's park counts as blocked: the joiner raises the count
  before it parks and makes the blocker's test (WORK set and too few:
  wake or start one), as the kernel-wait wrapper does; the push's two
  tests read the same count. For K4, say which word waits pass `idle`:
  the idle park and lock waits do, a join's park does not. Define the
  last searcher's "more is queued" as "WORK is set". Add the join-park
  round to the model and to `task_one_processor`.
- **H2.** One of: the exit word holds the thread's id and a join waits
  only while it still reads that id; or a joinable thread's pair goes
  to the cache at its join, by the joiner, and only a detached thread
  caches its own. A test: a join that comes after another spawn took
  the pair. The same sentence for mlxlibc's kept blocks.
- **H3.** A chunk that held job records holds only job records of that
  size class for the life of the process (a list of chunks a class in
  the pool; a record's generation is never reset); `Region` takes its
  chunks from a cache of its own. Deque headers in the pool's fixed
  table (workers up to the bound, 16 slots); a buffer replaced by a
  grow is kept until the pool has no thread. What it costs: the peak
  number of records stays, in 64 KiB chunks.
- **H4.** A `sibling` wait links its thread block into `currentScope`'s
  waiter list as a kernel wait does (link, read the cancel word again,
  park, with the scope's deadline); the walker moves each linked park
  record WAITING to CANCELLED under that scope's word. A test: the
  program above ends with the task's error.
- **H5.** In 1.7: a break stores the new frame **without the write
  bit**, the copy-on-write mark kept; the bit is set where the complete
  item is reaped (the waiting thread's second fault finds one holder
  and widens in place). `Space.copyOnWrite` and `pin`
  (`native/gpucalls.mlx:107`) change together. The three-thread case
  goes into `threadtest` part 1. Strike "only after a branch"; 8.2 gets
  the row for file mappings.
- **H6.** A row in 7.1 for std's part of L6 (serial tasks at their
  spawn; Safe Threads with node, cancel word, check points, parking-lot
  join, `stopMs`, the error rule; kernel waits alerted once K3 is in,
  bounded by `stopMs` before), needing S1 and S2. `std.thread.Turns`
  (begin, turn, used on `@arena()`) moves to S1 as a plain struct.
  `std.turns.begin` gives a `Turns` with base 0 (release off) when a
  local of its caller is not inside the located arena: one compare a
  `begin`, none a `turn`.
- **H7.** A word of its own for the large blocks' bytes. K2c's test in
  the table's terms (every slot parked). Slots handed out in rotation,
  or the wrap stated. One line for word waits in `wakesAlone` and the
  restart. Registry entries are never moved (a key stays, a flag says
  live).
- **H8.** The three rows in 8.2. The profiler samples every thread
  of the program (`PTRACE_O_TRACECLONE` on Linux, `thread_list` on
  brixOS) with O1, or section 6 says it does not. 8.3 names K4 for raw scheduling. K2 split
  into the part that needs no second thread and the part that does.

### The early steps

- **K1**: ready as written.
- **K2**: ready once H5's sentence is in. To decide while building:
  word waits in `wakesAlone`; the split of H8.
- **S1**: not as written: H2 (a join waits for another thread). Small
  beside it: `liveBytes` (H7); no turn for a thread's own arena, and
  `std.turns` on a raw thread (H6).
- **X0**: ready with K2; keep the joiner as the one who gives a
  joinable thread's block back (H2).
