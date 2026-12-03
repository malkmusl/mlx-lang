from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("""(d) the pool bounded to no worker at all
  (`MLX_TASK_WORKERS=0`): every case ends, serially;""",
"""(d) the pool held to no worker at all (a test
  hook sets its bound to 0, as a grant of 0 would): every case ends,
  serially;""")

# --- 7.3 risks
d.rep("""1. **The kernel lock under park/unpark storms.** Spinning before parking,
   waking at most one searcher, the thread about to block acting for
   itself (2.5); measured per thread (`kernelWait`), per holder
   (`smp.Waits`) and as cycles held; K2c before pools are measured wide;
   the word calls are the first to leave the lock (K5).""",
"""1. **The kernel lock under park/unpark storms.** Spinning before parking,
   waking at most one searcher, the thread about to block and the thread
   that pushes acting for themselves (2.3, 2.5); measured per thread
   (`kernelWait`), per holder
   (`smp.Waits`) and as cycles held; K2c before pools are measured wide;
   the word calls are the first to leave the lock (K5). The heap's one
   lock is the same risk in user space for code on the plain allocator
   (3.5).""")

d.rep("""and by K2's tests on real processors; it lands with the first second
   thread. The kernel's own accesses are the part most easily forgotten
   in code: every `prepare` call site gets its write flag in K2
   (`mlx-codemap callers Process.prepare` is the list).""",
"""and by K2's tests on real processors; it lands with the first second
   thread. The kernel's own accesses are the part most easily forgotten
   in code: every `prepare` call site gets its write flag in K2, **and
   behind each, what the call reads is fetched once** (1.7):
   `mlx-codemap callers Process.prepare` is the list, 101 sites, more
   than half in the Linux layer. One site missed is a racy program that
   stops the kernel, so the audit is a check of its own
   (`tools/check_brix_fetch.sh`: no `Bytes.pointer(` of a call's argument
   outside the copy helpers) and `threadtest`'s flipping thread runs
   against every call family.""")

d.rep("""6. **std's globals** (5): the closure's 86 are done in S1, the core of the
   rest in S2 and S3 before strict R5 (L7); `mlx-codemap reach` meanwhile.
7. **The bootstrap constraint**: the closure modules take no new builtin
   and no new type constructor for two compiler generations (IF 1). They
   reach the thread block through a hook (3.2), and their globals go
   inside `unsafe { }` (5.2).""",
"""6. **std's globals** (5): the closure's 86 are decided in S1 (69 wrapped,
   17 left to their thread); the rest get real locks in S1 and their
   `@shared` declarations in S2, before a Safe Thread can reach them (L6)
   and before strict R5 for tasks (L7); `mlx-codemap reach` meanwhile.
7. **The bootstrap constraint**: the closure modules take no new builtin
   and no new type constructor for two compiler generations (IF 1). They
   reach the thread block through a hook (3.2), keep lock and once code
   of their own (3.4), and their globals go inside `unsafe { }` or stay
   their thread's (5.2). `tools/check_bootstrap.sh` is S1's gate.""")

d.rep("""15. **The parking lot and the job claim** (a lost wake, a double grant, a
    job run twice): one compare-exchange decides each; `channel_cancel`
    races grants and cancels 10^5 times on 16 threads, the L6 fixtures
    run at `-smp 64`, and the claim is modelled (`rt2/claim.mlx`).""",
"""15. **The parking lot, the job claim and the workers' park** (a lost
    wake, a double grant, a job run twice, a task left with nobody): one
    compare-exchange or one word decides each; `channel_cancel`
    races grants and cancels 10^5 times on 16 threads, the L6 fixtures
    run at `-smp 64`, the claim and the park are modelled
    (`rt2/claim.mlx`, `rt3/park.mlx`), and `task_one_processor` meets
    workers at every step of their park.""")

d.rep("""    against 1.1 for the plain recursion (2.3). A worker's stack is 8 MiB,
    std's frames on that path are watched (`mlx4 --report=frames`), and
    running out is a fault on the hole with a report, never a hang.""",
"""    against 1.1 for the plain recursion (2.3). A worker's stack is 8 MiB,
    std's frames on that path are watched (`mlx4 --report=frames`), and
    running out is a fault on the hole with a report, never a hang. The
    program's own frames can be large (Nebula has thirty above 32 KiB,
    up to 148,816 bytes): 8 MiB are 50 such levels, so recursion through
    them belongs on a Safe Thread with a stack to match.
17. **Cleanup that does not end.** A told task's waits are plain waits
    (2.6): a rollback over a dead socket keeps its scope. A Safe Thread
    is bounded by `stopMs`; for tasks the report of `MLX_TASK_CHECK` is
    all there is, as for a task that never reaches a check point.
18. **The Linux canceller's loop** (2.6) holds the cancelling thread
    until the waiters it alerted have left their calls: microseconds as a
    rule, 10 ms a round when a signal was lost. It is the adapter's cost;
    brixOS has none.""")
d.save()
