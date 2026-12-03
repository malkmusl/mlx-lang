from ed import Doc
d = Doc('SMART-RUNTIME.md')

d.rep("""| the pool: target, grant, counted threads, started and retired, spares, a `too_many` that stopped its growth | std.task pool; the pool block (2.5) |""",
"""| the pool: target, grant, counted threads, started and retired, spares, a `too_many` that stopped its growth; tasks run inline for want of a worker | std.task pool; the pool block (2.5) |
| the heap: its lock as a lock site (acquisitions, contended ones), large mappings kept, handed out again and unmapped, thread caches' hits and refills | std.heap counters (3.5), `MLX_TASKS=1` |
| cancels: per scope who set it and why, tasks told, a told task that waits over 100 ms (cleanup that does not end) | std.task (2.6); the last with `MLX_TASK_CHECK=1` |""")

d.rep("""  [PROGRAM]` prints it. The static side is the compiler's `mlx-codemap
  threads` and the `.mlx_tasks` section (IF 9.8); task names are the
  `path:line:task` symbols (IF 2.3).""",
"""  [PROGRAM]` prints it. The static side is the compiler's `mlx-codemap
  threads` and the `.mlx_tasks` section (IF 9.8); task names are the
  `path:line:task` symbols (IF 2.3). `mlx-codemap threads` gives, for
  each thread entry: the globals it reaches by class, the `unsafe`
  blocks, **the `extern` functions it reaches (inside `unsafe` or not)**,
  the unsealed std types it uses, and **the functions it reaches that
  index, slice or offset a `[*]T` outside `unsafe`** (SMART-LANG O2, O7:
  the review lists of what the rules do not close).""")

d.rep("""- The panel joins the run-time and the static side: next to a spawn site
  it shows what the task may reach and what it did.""",
"""- The panel joins the run-time and the static side: next to a spawn site
  it shows what the task may reach (those five lists) and what it did.""")
d.save()
