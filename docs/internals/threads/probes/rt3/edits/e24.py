from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.block("**The round-1 critic's** (its C1-C12):", "**The round-0 critic's** (R1-R15), in one line each:",
"""**The round-1 critic's** (C1-C12), in one line each:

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

""")
d.rep("""| R6 | every worker blocked in I/O while work is queued | **safe**: the thread about to block wakes or starts a spare; with K4 the kernel wakes the spare parked ahead (2.5) |""",
"""| R6 | every worker blocked in I/O while work is queued | **safe**: the thread about to block, and a push that comes after, wake or start a spare; with K4 the kernel wakes the spare parked ahead (2.5). At the pool's bound: F4b above |""")
d.rep("""block, a thread that writes memory another thread discards or unmaps at
that moment.""",
"""block, a thread that writes memory another thread drops or unmaps at
that moment, a wait in a cancelled task's cleanup that never ends, and
code on the plain allocator that contends on the heap's one lock.""")
d.save()
