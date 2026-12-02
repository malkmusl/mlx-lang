from ed import Doc
d = Doc('SMART-RUNTIME.md')

d.block("### 2.6 Structured concurrency and cancellation", "### 2.7 `parallel_*`, channels, pipelines",
"""### 2.6 Structured concurrency and cancellation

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
    `parallel_for` in a `deinit`) is a *cleanup scope*, linked for the
    deadline but neither started cancelled nor marked by the walk.
    Round 2's wrapper answered `Cancelled` to every wait under a
    cancelled scope, the cleanup's included: a buffered file's last
    flush, a rollback over a socket, a line on the error stream, and the
    body's own message after `s.cancel()`. `checkpoint()` itself keeps
    answering `Cancelled` (it is a question). What bounds a told task:
    nothing of the runtime's for a task (a task that waits for ever in
    its cleanup keeps its scope, like one that loops without a check
    point; `MLX_TASK_CHECK` reports a cancelled task in a wait over 100
    ms); `Options.stopMs` for a Safe Thread.
  - **A `kernel` wait under a scope** (a task's, a scope body's, a Safe
    Thread's), while the task has not been told. std's wrapper (the seam
    `std/bootstrap/os/brix.mlx` and its Linux twin, through a hook the
    pool sets, null in programs without std.task): (1) reads the cancel
    word; (2) stores a fresh **ticket** (a non-zero count of this thread's
    waits) into the block's `waitWord` and links the block into its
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
    spin and then every 10 ms, and sends again to each that is still
    linked with the same ticket; it goes on with its own work when none
    is. It is the thread that set the cancel word, whichever that is (a
    worker whose task failed, the body in `Scope.cancel`, a task that
    found the deadline passed), so the duty never rests on a thread that
    may be parked. (Round 2 left it to "the cancelling thread on its way
    into the scope's join"; a fail-fast cancel is set by a worker, which
    goes back to its loop, and the scope's owner may be the lost waiter
    itself.) A waiter cannot outlast it: steps (2) to (5) are a straight
    line, and a signal that finds it in the call ends the call.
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
  touches the park record only while the node is live, so a cancel never
  reaches a later thread that was started on the same mappings. A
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

""")

# --- 2.7 grain
d.rep("""  After: the first chunk of a call is timed with `@cycles()`, chunks aim
  at about 50 µs, re-measured every 64 chunks. Under the grain the body
  runs on the caller (a 10-item loop costs no thread).""",
"""  After: the first chunk of a call is timed with `@cycles()`, chunks aim
  at about 50 µs, re-measured every 64 chunks. Under the grain the body
  runs on the caller (a 10-item loop costs no thread). The grain decides
  how work is cut, never how much arena it takes: the fill word goes back
  after every run of the body (2.3).""")

# --- 2.8 leaves
d.rep("""lock while it waits, so that guard does not count. std's internal locks
   (the heap's, the tiny pages', a scope's list word) are leaves: nothing
   is taken or waited for while one is held.""",
"""lock while it waits, so that guard does not count. std's internal locks
   are inner locks: the heap's and the tiny pages' are leaves (nothing is
   taken or waited for while one is held); the scope tree's words nest
   top-down and hold nothing but each other (2.6); the pool's stack word
   is held over stores and, for a start, one `thread_create` (2.3).""")
d.save()
