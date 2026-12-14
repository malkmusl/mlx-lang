from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("(reservations, `page_allocator.mlx:36-39`)", "(reservations, `page_allocator.mlx:35-38`)")

# --- 4.3
d.rep("""| `gettid` | the thread's **compatibility id**: the pid for the process's first thread; for any other a number from the pid counter, taken when first asked and kept in `LinuxThread`, so no tid is another process's pid | = pid (`:292`) |""",
"""| `gettid` | the thread's **Linux tid**, the layer's own: the pid for the process's first thread; for any other a number from the pid counter, taken when first asked and kept in `LinuxThread`, so no tid is another process's pid. No native call knows it (round 2's `thread_get` what 16 is gone) | = pid (`:292`) |""")
d.rep("""| `set_tid_address(addr)` | exit word = addr; returns the compatibility id | returns 1 (`:357`) |""",
"""| `set_tid_address(addr)` | exit word = addr; returns the tid | returns 1 (`:357`) |""")
d.rep("""| `clone(CLONE_VM\\|CLONE_THREAD\\|CLONE_SIGHAND, stack, ptid, ctid, tls)` | a thread of the process: the caller's frame copied, rax 0, rsp = stack; `CLONE_SETTLS` -> FS base; `CLONE_PARENT_SETTID`/`CLONE_CHILD_SETTID` -> the compatibility id at ptid/ctid; `CLONE_CHILD_CLEARTID` -> exit word = ctid (flag rules: THREADS.md 5.1) | ENOSYS (`system.mlx:322-326`) |""",
"""| `clone(CLONE_VM\\|CLONE_THREAD\\|CLONE_SIGHAND, stack, ptid, ctid, tls)` | a thread of the process: the caller's frame copied, rax 0, rsp = stack; `CLONE_SETTLS` -> FS base; `CLONE_PARENT_SETTID`/`CLONE_CHILD_SETTID` -> the tid at ptid/ctid; `CLONE_CHILD_CLEARTID` -> exit word = ctid (flag rules: THREADS.md 5.1) | ENOSYS (`system.mlx:322-326`) |""")
d.rep("""| `futex` LOCK_PI / UNLOCK_PI / TRYLOCK_PI | `memory_wait(owner)` / `memory_wake(hand over)`; the word holds compatibility ids, which the layer maps to native ids | same |""",
"""| `futex` LOCK_PI / UNLOCK_PI / TRYLOCK_PI | `memory_wait(owner)` / `memory_wake(hand over)`; the word holds tids, which the layer maps to native ids | same |""")

d.rep("""Signal delivery in the Linux view picks a thread that does not block the
signal (process-directed) or the named one (`tgkill`); `deliverLinux`
(`trap.mlx:433`) runs for the thread returning to user mode and follows
1.3's rule (a decided wait is not turned into EINTR).""",
"""Signal delivery in the Linux view picks a thread that does not block the
signal (process-directed) or the named one (`tgkill`); `signals.post`
brings it to that thread when it waits on a word (1.3: a futex wait is
ended with EINTR, or made anew under `SA_RESTART`); `deliverLinux`
(`trap.mlx:433`) runs for the thread returning to user mode and follows
1.3's rule (a decided wait is not turned into EINTR).""")

# --- 4.4
d.block("### 4.4 mlxlibc's pthreads on the raw native calls (step X1)", "- **No arena for a C thread.**",
"""### 4.4 mlxlibc's pthreads on the raw native calls (step X0)

mlxlibc on brixOS answers Linux numbers in-process with native calls
(`sys_calls.brixos.mlx`); its threads do too, not through the kernel's
Linux layer. They are the vision's third native model for C and C++:
raw threads on call 86. So they are a step of their own, **X0**, which
needs K2 (calls 86-92) and, for its priority-inheriting mutexes and its
requeue, K3; it does not wait for K4 or for the kernel's Linux layer
(X1), where round 2 had filed it. WebKit's port waits for X0 alone.

""")

d.rep("""- `sys_calls.brixos.mlx`: futex (a no-op today) -> `memory_wait` /
  `memory_wake` / `memory_move`; **gettid -> the compatibility id**
  (`thread_get`, what 16: the same number the kernel's Linux layer gives,
  the pid for the first thread, so foreign code that tests `gettid() ==
  getpid()` gets one answer from both adapters; `pthread_self` is the
  TCB); exit vs exit_group split; clone with CLONE_THREAD ->""",
"""- `sys_calls.brixos.mlx`: futex (a no-op today) -> `memory_wait` /
  `memory_wake` / `memory_move` (before K3: a requeue is a wake of all);
  **gettid is mlxlibc's own**, kept in the TCB: the pid for the first
  thread (so foreign code that tests `gettid() == getpid()` gets the
  answer it gets from the kernel's Linux layer), and for any other the
  native id with bit 30 set, which is no pid (a pid is a small count)
  and no other thread's; `tgkill` and the PI words translate it back
  (`pthread_self` is the TCB); exit vs exit_group split; clone with
  CLONE_THREAD ->""")

d.rep("""  `clock_gettime(CLOCK_MONOTONIC)` -> the user clock (1.9) once
  `@cycles()` exists.""",
"""  `clock_gettime(CLOCK_MONOTONIC)` -> the user clock (1.9) once
  `@cycles()` exists.
- `mmap(MAP_FIXED)` over mapped pages and `madvise(MADV_DONTNEED)`
  (`sys_calls.brixos.mlx:313, 734-737`) are drops in place: the calling
  thread is held until every processor answered (1.7), so a C allocator
  that decommits and reuses a range loses no write.""")
d.save()
