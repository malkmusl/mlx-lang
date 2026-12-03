from ed import Doc
d = Doc('SMART-RUNTIME.md')

d.rep("""| interruption | signals, EINTR; a woken waiter can still get EINTR | an upcall; an alert only for a wait that asked for it (flag `alertable`); **a decided wait stays decided** |""",
"""| interruption | signals, EINTR; a woken waiter can still get EINTR | an event the process can take, brought to its event thread; an alert only for a wait that asked for it (flag `alertable`); **a decided wait stays decided** |""")

d.rep("""- A new `WaitKind.memory` (`wait.mlx:5-38`). `canGo` (`scheduler.mlx:385`)
  never polls it: such a thread is made ready where its outcome is decided.""",
"""- A new `WaitKind.memory` (`wait.mlx:5-38`). `canGo` (`scheduler.mlx:385`)
  never polls it: such a thread is made ready where its outcome is
  decided, and **every way a wait can end decides it there**: a wake, a
  hand-over, a move's wake, the deadline (the pass that finds it passed,
  from the brief; K2c: the heap's top), an event sent to the process, an
  alert, the thread's or the process's end.""")

d.block("**The outcome of a wait is decided once.**", "**Alerts** (call 99",
"""**The outcome of a wait is decided once.** Under the lock a waiting
thread's `outcome` goes from `none` to exactly one of `woken`, `handed` (a
hand-over wrote its id into the word), `timed_out`, `interrupted` (an
event the process can take, or an alert that matched, while nothing else
had decided it). The first wins, and whoever decides it takes the thread
out of its bucket and makes it ready.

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
stop stops it. The same is done where a thread **becomes** the event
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

""")

d.rep("""dropped. Alertable are the calls that wait for something outside the
program (`wait`, a read, write, receive or accept that waits, a sleep) and
a `memory_wait` **with the flag `alertable`**, which nothing in std
passes: a `Lock`'s wait, the heap's, a park and a join never take an
alert, so one cannot be spent on a lock on the way to the wait it was sent
for.""",
"""dropped. Alertable are the calls that wait for something outside the
program (`wait`, a read, write, receive or accept that waits, a sleep) and
a `memory_wait` **with the flag `alertable`**, which nothing in std
passes: a `Lock`'s wait, the heap's, a park and a join never take an
alert, so one cannot be spent on a lock on the way to the wait it was sent
for. An alert is a thread's own: it is not an event, it runs no upcall,
and the id must be a thread of the caller's process (1.2).""")
d.save()
