from ed import Doc
d = Doc('SMART-RUNTIME.md')

# --- section 0: facts this round rests on
d.rep("""| **The kernel reads and writes a program's memory through the program's own addresses**, after `prepare` made the pages present (no write flag; it backs any absent page of a region) | `process.mlx:523-534`; `native/calls.mlx:346`; `native/nodes.mlx:298`, `native/processes.mlx:127, 347` (inside loops) |""",
"""| **The kernel reads and writes a program's memory through the program's own addresses**, after `prepare` made the pages present (no write flag; it backs any absent page of a region) | `process.mlx:523-534`; `native/calls.mlx:346`; `native/nodes.mlx:298`, `native/processes.mlx:127, 347` (inside loops) |
| **It reads some arguments twice, in place**: a spawn checks each handle of its list and reads the list again to adopt them (the second reading is unwrapped with `.?`); `Process.strings` checks argv and envp, and `buildStack` measures and then copies them again from the program's memory; the Linux layer reads a path in place after `prepareString`. The native `open` copies its path first | `native/processes.mlx:171, 200-201`; `process.mlx:678-707, 738-750`; `linux/filecalls.mlx:294-310`; `native/nodes.mlx:88` |
| **An event is only queued where it is sent**; a blocked process is made ready for it by `canGo`'s first line, and it is acted on (the upcall, or the default action: nothing, a stop, the end) on the way back to user mode | `scheduler.mlx:283-300` (`send`), `:385-386`; `trap.mlx:374-428` (`deliver`) |
| **An exact-address `memory_map` over mapped pages** removes the range and adds the region in one call; the break is lowered and raised by `brk`, which maps nothing; mlxlibc's `mmap(MAP_FIXED)` and `madvise(MADV_DONTNEED)` and the kernel's Linux layer use the first, a foreign allocator the second | `process.mlx:554-575, 628-634`; `compiler/libc/sys_calls.brixos.mlx:313, 734-737`; `linux/system.mlx:257, 262` |""")

d.rep("""| std's heap takes 256 KiB slabs and maps every block above 32 KiB on its own; freeing one unmaps it | `std/bootstrap/general_purpose_allocator.mlx:26-27`; `page_allocator.mlx:44-63` |""",
"""| std's heap takes 256 KiB slabs and maps every block above 32 KiB on its own; freeing one unmaps it. **One lock for every class, taken with no spin and held across the mapping calls** | `std/bootstrap/general_purpose_allocator.mlx:26-27, 100-115, 176-191, 224-238`; `page_allocator.mlx:44-63` |
| The page allocator's blocks come zeroed (the tiny pages zero theirs to match); the heap's do not (a block from a free list is as its last user left it) | `tinypage_allocator.mlx:16, 297`; `general_purpose_allocator.mlx:228-236` |""")

d.rep("""| The heap's lock calls Linux's futex directly, on brixOS too | `general_purpose_allocator.mlx:100-115`; `std/src/heap.mlx:47-86` |""",
"""| The heap's lock calls Linux's futex directly, on brixOS too; the tiny pages, the debug allocator and diagnostics wait through `pages.sleepOn`. **These four are in the compiler's closure** | `general_purpose_allocator.mlx:100-115`; `std/src/heap.mlx:47-86`; `tinypage_allocator.mlx:148`, `debug_allocator.mlx:150`, `std/src/diagnostics.mlx:462`; `codemap.layers:6-18` |""")

# --- 0.1
d.rep("""`memory_wait` (3.6), one upcall at a time per process with thread-directed
faults (3.7), process end/stop/branch/replace (3.9), calls 86-92 with their""",
"""`memory_wait` (3.6) with its rule that an event ends the event thread's
wait, one upcall at a time per process with thread-directed
faults (3.7), process end/stop/branch/replace (3.9), calls 86-92 with their""")

# --- 0.2 probes
d.rep("""All under `scratchpad/brix/probes/` (no file of the repository changed).
QEMU was not run in this round (another job had the machine), so the
kernel's mechanisms are checked as models on the host where a model can
decide, and are otherwise K2's tests (7.2).""",
"""All under `scratchpad/brix/probes/` (no file of the repository changed).
QEMU was not run in rounds 2 and 3 (another job had the machine), so the
kernel's mechanisms are checked as models on the host where a model can
decide, and are otherwise K2's tests (7.2).""")

d.rep("""| `rt2/claim.mlx`, `claim_off.mlx` |""",
"""| `rt3/park.mlx`, `run.sh` (round 3) | The park protocol of 2.3 on five host threads (main and four worker slots; a retired slot stands for a thread that does not exist), with a random delay between the steps so that every window is open for microseconds. 30,000 rounds of pushes after pauses in which workers park and retire, every fifth with all target workers in a "kernel wait" before one more task is pushed: exits 13, three runs (about 54,000 wakes, 700 starts, 700 retirements, 500 tasks found at the second look). With **no second look** (neither at the park nor at the retirement): exits 2, every run. With the park's look off and the retiring worker's on: ends, but the task waits for the retire deadline (a stall of a second in the real pool). With **round 2's push rule** (a worker started only below the target, no inline run): exits 2, every run. With the push's test off but the inline run on: ends, 6,000 tasks run inline (correct, serial). With the retiring worker's look off: ends (the parked stack's word decides between a waker and a retirement), with twice the thread starts |
| `crit2/park.mlx`, `park_rescan.mlx` (the critic's) | F4 (a) with the interleaving forced by two gates: exits 2 without the second look, 13 with it |
| `crit2/killjoin.mlx`, `fixedmap.mlx`, `fetchtwice.mlx` (the critic's) | F1, F2 (a) and F3 as programs against IF 8's call numbers; they compile for `x86_64-brixos` and run once K2 exists; each is a case of `threadtest` part 1 (7.2), and section 10 says why each is safe now |
| `rt2/claim.mlx`, `claim_off.mlx` |""")
d.save()
