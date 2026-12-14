from ed import Doc
d = Doc('SMART-RUNTIME.md')

d.rep("""- `tinypage_threads`: threads allocate, write, check and free tiny blocks
  so that pages empty and fill all the time: no write is lost (section
  10, C1);""",
"""- `tinypage_threads`: threads allocate, write, check and free tiny blocks
  so that pages empty and fill all the time: no write is lost (section
  10, C1);
- `heap_large_threads` (S1): 16 threads each allocate, fill, check and
  free blocks of 64 KiB to 4 MiB, 10^5 rounds: the process's mapping
  calls stay within the cache's bound of a steady state (counted), no
  block's bytes are another's, and a single-threaded run of the same
  loop makes exactly the mapping calls it makes today; with S3,
  `heap_shared_cache`: blocks allocated through `std.mem.shared` on one
  thread and freed on another, through either allocator, exact counts at
  the end (`MLX_LEAK_CHECK=1`);""")

d.rep("""- `task_cancel_ticket`: a worker whose wait is over, and one that waits
  on a `Lock` on its way to a read, are not interrupted by a late alert;
  the read that follows is;
- `task_one_processor` (Linux `taskset` to one CPU, brixOS `-smp 1`): a
  scope body blocks in a channel `receive` on the main thread while its
  tasks fill the channel with `trySend` on the one worker: it completes;""",
"""- `task_cancel_ticket`: a worker whose wait is over, and one that waits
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
  workers; (d) the pool bounded to no worker at all
  (`MLX_TASK_WORKERS=0`): every case ends, serially;
- `task_parallel_arena_inline` (F7): 10^7 items whose body leaves 1 KiB
  in the arena each, with 64 workers, with one and with none: the same
  result, and the arena's peak is one run's in all three;""")

d.rep("""`thread_stop_deadline` (a Safe Thread that never checks: the report and
  status 70), `pipeline_order`, `region_send`, `frozen_share`;""",
"""`thread_stop_deadline` (a Safe Thread that never checks: the report and
  status 70), `thread_error_unjoined` (a Safe Thread that fails cancels
  its scope and its error is the scope's; one stopped by the scope's end
  does not turn the body's value into an error), `pipeline_order`,
  `region_send`, `frozen_share`;""")

d.rep("""**two threads fault on one fresh
  page**: neither ends the process; a process killed while its threads run
  on other processors (nothing freed under them); `process_replace` from a
  threaded process;""",
"""**two threads fault on one fresh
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
  lose no wake; **drops in place** (10, F2; `fixedmap.mlx`): A maps one
  page anew at its exact address (flag 1) and hands it to B, which wrote
  it all along on another processor: no write B makes after A's call
  returned is lost, 10^5 rounds; the same with A lowering and raising the
  break through the Linux layer; **fetch once** (10, F3;
  `fetchtwice.mlx`): while one thread flips the buffer, another makes, a
  family each, `process_spawn` (the handle list, the start block's
  strings and roles), `node_open` and the other calls that take a path,
  `wait` (its items), `channel_send` (its handles) and the Linux layer's
  `execve` and `openat`: every call answers a status or succeeds, the
  kernel never stops; `process_replace` from a
  threaded process;""")
d.save()
