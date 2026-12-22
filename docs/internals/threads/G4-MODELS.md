# Gate G4: the models

Gate G4 stands before step 27 (K5b: the kernel's waits off its one lock;
SMART-THREADS.md 4.4, RT 1.6, 1.7). It asks for host models of what the
split lock can race on, parts (1) to (5), and an adversarial review of
the lock order. This file holds the models; the owner sees them, and no
gate is passed by them. (Parts (1) and (2) here; parts (3) to (5) and the
review are written beside them.)

The models are under `probes/g4/`. `run.sh` builds each with the
worktree's own compiler (`build.sh`), runs it at nice 15 for five minutes
at most, keeps its output in `NAME.txt` and removes the binary:

```
docs/internals/threads/probes/g4/run.sh                # both
docs/internals/threads/probes/g4/run.sh part1_wait     # one
```

**How they explore.** Not as `probes/rt2/epoch.mlx` and `probes/rt3/park.mlx`
do, host threads run against each other for a while, which finds a window
only when the timing opens it: each model here is a small machine of
actors (processors), and a depth-first search takes **every interleaving
of their steps**. A step is one access of shared memory, or one hold of a
lock in which nothing else can come between (every other access of what
it touches takes that lock); a spin for a lock is a step that can be taken
only when the lock is free, so a processor that spins for ever is an actor
left with no step. Each state is kept by a 64-bit fingerprint (2^21
slots), so a state reached twice is explored once; the chance that two of
the states share a fingerprint, and one is left out, is below 10^-7 at
these sizes. A model checks an invariant in every state and, where no
actor can move, that nothing is left: no thread asleep with nobody to
wake it, no processor spinning. The memory model is sequential
consistency: every access the protocol orders is a locked instruction or
under a lock.

**Each model is run as proposed, and with each of its ordering rules
removed in turn.** As proposed it must show no fault in any
configuration; each rule removed must be caught in one at least, and the
model prints the first interleaving that shows it. A model exits 0 when
that is so. Run on 2026-12-22: `part1_wait` 51,824 states in all,
`part2_move` 9,296; each under two seconds; both exit 0.

## Part (1): a wait's outcome, the marks, a kept alert

`probes/g4/part1_wait.mlx`, output `part1_wait.txt`. Three models.

### The protocol the models hold

What step 27's part (2) says, made exact where it leaves a choice; the
rules that are not in its text are the findings below, and step 27's
text now has them.

*A waiter* (`memory_wait` off the big lock), on its processor:

| step | what |
|---|---|
| 0 | the bucket's lock (before the walk of the tables: part (3)) |
| 1 | `outcome` := `none`, a locked instruction (armed) |
| 2 | an event or an end there: it decides its own wait by compare-exchange (`interrupted`, or the end) and answers at once |
| 3 | the word compared; another value: disarmed by compare-exchange `none` -> idle, `would_block` |
| 4 | into the bucket |
| 5, 6 | the deadline heap's lock; into the heap; that lock let go |
| 7 | the bucket's lock let go |
| 8 | the ready queue's lock: marked `readied` meanwhile? it goes on; else it sleeps |
| 10 | asleep, until a winner made it ready and a processor took it |
| 11 | `outcome` handed out, idle again |

When the compare-exchange of step 2 or 3 fails (another decided the wait
first) the waiter lets the bucket go and goes to step 8: it does not
leave the call before its winner has made it ready.

*A winner* decides by one compare-exchange `none` -> its outcome, takes
the thread out of its bucket under the bucket's lock and out of the heap
under the heap's, and makes it ready under the queue's lock: a thread
that sleeps is queued, one still on its processor is marked `readied`.
The winners: a wake (it stores into the word, then the call: the
bucket's lock, the decision, out of the heap, ready); a hand-over (the
same, and it writes the thread's id into the word before it makes the
thread ready; with no undecided waiter it writes "free"); the deadline (a
pass that finds it at the heap's top: out of the heap, the heap's lock let
go, then the decision, then the bucket); an event and the thread's end
(under the big lock: the event or the end's mark written, then the
decision, then the bucket). A wake passes over a thread decided by
another and counts only what it decided. Lock order: the big lock, the
bucket, the heap, the ready queue.

*The marks*: a suspend and a stop (under the big lock) set the thread's
mark, or its process's, under the queue's lock and take the thread out
of the queue; a wake makes it ready under that lock and queues it only
when neither is marked; a resume and a going on clear the mark under
that lock and queue it when it is ready and unmarked.

*The alert*: `thread_alert` and every alertable call hold the big lock
(3.6 #26); the call looks for a kept alert and compares its word again;
a plain wait (off the big lock) writes its flags before it arms, and the
alert reads `outcome`, then the flags.

### Model OUTCOME

One waiter W (on the word A, expected 0, with a deadline) against any set
of: a wake K, a hand-over H, the deadline X, an event E, the thread's end
T, and Y, another thread that enters a wait on another word of the same
bucket (it holds the bucket's lock while it enters the heap, as W does).
Sixteen configurations: each winner alone, pairs, and all those that can
meet (a wake and a hand-over are not run together: they give the word
two meanings). Each actor acts once.

As proposed: no fault in any configuration (24 to 2,347 states each).

| rule removed | caught as | the first interleaving |
|---|---|---|
| `arm_late`: the event looked for before `none` is written (today's `waitWord`: `eventFor`, then `wordWait`) | W asleep for ever with the event pending (W + event; + end; + event and end) | W0 W1 E0 E1 W2 ... W8: W looks (no event), E queues it and finds W unarmed, W arms and sleeps |
| `compare_outside`: the word compared before the bucket's lock | W asleep for ever (W + wake; + hand-over) | W20 K0 K1 K2 K6 W0 ... W8: W reads 0, K stores 1 and finds nobody, W sleeps on 1 |
| `count_lost`: a wake that loses the compare-exchange takes the thread out and counts it (step 18's `Scheduler.wake`) | a wake counted for a thread that timed out (W + wake + deadline; + event; all; + Y) | ... X0 X1 K2 K6 ... W10 W11: X decides, K counts W as woken, W returns `timed_out` |
| `look_then_store`: a decision a load and a store | decided twice (twelve configurations) | W0 W1 E0 W2 E1 W2 E1: W and E both see `none`, both store |
| `heap_then_bucket`: the deadline pass keeps the heap's lock while it spins for the bucket's | deadlock (W + deadline + Y, and two more with Y) | ... X0 X1 Y0: X holds the heap and wants the bucket, Y holds the bucket and wants the heap |
| `hand_write_late`: the word written after the thread was made ready (step 18's order) | handed the word, and runs before the word names it (every configuration with H) | ... H0 H1 H3 H4 W10 W11 |
| `leave_early`: a waiter decided before it slept leaves at once | `readied` left behind for its next wait (every configuration with E or T) | W0 W1 E0 E1 W2 E2 ... E5 |
| `ready_running`: a winner queues a thread that is still on its processor | queued while on its processor (every configuration) | W0 ... W7 K0 ... K5: the wake queues W between its enqueue and its last step |

### Model MARKS

A thread asleep on a word, woken by K without the big lock, against C1 (a
suspend, then a resume) and C2 (a stop of its process, then its going
on), each under the big lock, and R, a processor that takes the thread
from the queue. Configurations: all four; K, C1, R; K, C2, R. Checked
where the queue's lock is free: the thread is in the queue exactly when
it is ready and neither it nor its process is marked (thread.mlx's rule
of step 12); never run while marked; at the end it ran.

As proposed: no fault (35 to 165 states).

| rule removed | caught as | the first interleaving |
|---|---|---|
| `marks_early`: the wake reads the marks before the queue's lock | queued while suspended (all three) | K0 K10 C10 C11 K1 K2 |
| `suspend_unlocked`: the suspend marks without the queue's lock | queued while suspended: a processor can take it before the suspend's next step takes it out | K0 K1 K2 C10 C11 |
| `thread_mark_only`: the wake looks at the thread's mark, not its process's | queued while its process is stopped | K0 C10 ... C19 C20 C21 K1 K2 |
| `resume_unlocked`: the resume looks at the state, then clears and queues, without the queue's lock | ready, unmarked, never queued: it never runs | K0 C10 C11 K1 C14 C15 C16 K2 C17 C18 C19 |

### Model ALERT

A task's thread T: it announces a wait (its word := 1, the ticket), and
then, by configuration: (i) takes a `Lock` on the way (a plain wait, off
the big lock; U lets the `Lock` go), makes the alertable call it
announced, ends that wait (word 2) and makes a later alertable call;
(ii) ends the announced wait without a call (word 2) and makes the later
call; (iii) as (i) without the `Lock`. The alert A for ticket 1 comes at
any moment. Checked: an alert sent while the word held its ticket ends
the announced call (it never sleeps on); it never ends the `Lock`'s wait
nor the later call.

As proposed: no fault (11 to 87 states).

| rule removed | caught as | the first interleaving |
|---|---|---|
| `alert_unlocked`: the alert looks, then keeps, without the big lock | the announced call sleeps on (i, iii) | T0 ... T4 A0 U0 U1 T24 T5 T6 A1: A finds T in the `Lock`, T makes its call and finds nothing kept, A keeps the alert |
| `call_unlocked`: the call looks for a kept alert, then waits, without the big lock | the announced call sleeps on (i, iii) | ... T6 A0 T26 |
| `kept_uncompared`: a kept alert ends the next call without its word compared | the later call ended by the old alert (ii) | T0 A0 T8 T9 |
| `flags_late`: the plain wait writes its flags after it armed | the `Lock`'s wait ended by the alert (i) | T0 T1 A0: armed with the last wait's flag `alertable` |
| `flags_ignored`: the alert ends any armed wait | the `Lock`'s wait ended by the alert (i) | T0 ... T4 A0 |

### Findings (design)

Each is a rule the split lock needs that step 27's text did not say; the
interleaving is the model's. All are corrected in SMART-THREADS.md, step
27, after its part (2) ("What G4's models of parts (1) and (2) add"), and
RT 1.3 points there.

1. **The waiter must arm before it looks** (`arm_late`). Today's
   `waitWord` checks `eventFor` and only then `wordWait` writes `none`;
   under the big lock that is one step, without it an event sent between
   the two finds the thread not waiting and the thread sleeps over it
   (RT 1.3's promise that "a wait is not begun over a pending event"
   broken; the critic's `killjoin.mlx` again). Fix in RT's terms: `none`
   written with a locked instruction under the bucket's lock, then the
   look for an event or an end, then the compare; the sender writes the
   event before its compare-exchange.
2. **A wake counts only what it decided** (`count_lost`). Without the
   lock a decided thread can stand in a bucket until its winner takes the
   bucket's lock. Step 18's `Scheduler.wake` (`if !decide { dequeue }`,
   counted) then spends a wake on a thread that timed out: the `Lock`'s
   other waiters sleep while it is free. Fix: pass it over, leave it to
   its winner.
3. **The deadline pass lets the heap go before the bucket**
   (`heap_then_bucket`); the lock order (bucket before heap) implies it,
   the text now says it.
4. **A hand-over writes the word before the thread is ready**
   (`hand_write_late`). Step 18's `wakeWord` writes after `wordHand`
   returns; safe under the big lock only.
5. **A thread made ready on its way to sleep** (`leave_early`,
   `ready_running`): an event or an end can decide the wait between the
   arm and the sleep, where the thread is still on its processor. The
   winner marks it `readied` under the queue's lock and does not queue
   it; the waiter's last step reads the mark under that lock; a waiter
   decided before it slept goes through that step too.
6. **Flags before the arm** (`flags_late`), and the alert reads `outcome`
   before the flags.

No fault was found in the rules the text had: the marks under the
queue's lock (all four removals caught, none as proposed), and
`thread_alert` with the alertable calls under the big lock (removing
either half is caught).

### Bounds, and what is not covered

One waiter, one wait, each winner once (OUTCOME); one wake, one suspend
and resume, one stop and going on (MARKS); one alert, one `Lock`, three
calls (ALERT). Not covered here: several waiters on one word (part (2)
has three), the flush rules of a word call (part (3)), `owner` waits and
priority inheritance (under the big lock, 3.6 #26; but see part (2)'s
finding), `shared` waits, a suspend of a thread on its way to sleep (it
goes on with `readied` and gives way at its next entry, by its notice,
as today), and orderings weaker than sequential consistency.

## Part (2): `memory_move` between two buckets, a wake on each

`probes/g4/part2_move.mlx`, output `part2_move.txt`. The call is
`memory_move` in the plan, `memory_requeue` (95) as built (step 10;
step 18 gives it a wake's order and keeps a moved wait's start).

### The model

Three threads wait: W1 and W2 on the word A, W3 on B. A bucket is a list
in the order a wake takes its threads (by when each wait began: every
thread has one rank here). A and B hash to two buckets, or to one. The
actors, as configurations choose them:

- M: `memory_move(A -> B)`, waking 0 or 1 first, moving the rest: both
  buckets' locks by address (one when they are one), then thread by
  thread a look (the first undecided thread on A) and an act (a wake by
  compare-exchange, or the move: out of A's bucket, into B's in its
  place, the record saying B and its bucket); the locks let go.
- N: `memory_move(B -> A)`.
- WA, WB: `memory_wake(A, 1)`, `memory_wake(B, 1)`.
- D: a winner without a bucket's lock (the deadline, an event, an end)
  for W1: compare-exchange, then the bucket read from the record, its
  lock, and W1 looked for there again; gone (moved), the record is read
  again.

Eight configurations (two buckets or one; W3 or not; M waking 0 or 1;
N with M crosswise). Checked where no bucket's lock is held: every
undecided thread is in exactly one bucket, once, the one its record names
and its word hashes to; each list in the order of its waits; no wait
decided twice. At the end: no decided thread left in a bucket, no
processor spinning.

As proposed: no fault (155 to 467 states each).

| rule removed | caught as | the first interleaving |
|---|---|---|
| `by_role`: source's lock first, then the destination's | deadlock (M and N crosswise) | M0 N0 |
| `same_twice`: both words in one bucket, its lock taken twice | deadlock (every one-bucket configuration) | M0 D0 D1 |
| `no_second_look`: the winner takes W1 out of the bucket it read before it had the lock | W1 decided and left in B's bucket for ever | M0 M1 M2 D0 D1 M3 ... D2 D3: M looks at W1, D decides it and reads bucket A, M moves it to B, D finds it gone from A and stops |
| `dest_unlocked`: the thread put into B's bucket without that bucket's lock | B's list broken (an entry lost or doubled) | M0 ... M3 WB0 WB1 M4: M reads B's count, WB takes W3 out, M writes the list as it stood |

### Findings (design)

1. **A winner that holds no bucket's lock must look again under the lock
   it takes** (`no_second_look`). Step 27's text says that whoever wins
   takes the thread out of its bucket; a move between the winner's
   compare-exchange and its lock takes the thread to another bucket (a
   move looks, then acts, and the compare-exchange can come between: it
   moves a thread that is decided by then, and counts it as moved). Fix:
   the winner reads the bucket from the record, takes that lock, and when
   the thread is not there lets it go and reads the record again; the
   record is written under both locks by the move.
2. **Priority inheritance re-places a holder under its bucket's lock**
   (found by reading step 18's code, not modelled: it needs ranks that
   change while a thread waits). `Threads.relend` moves a holder whose
   lent rank changed to its new place in the bucket it waits in (`unplace`
   and `place`). Step 27 sends a call "on a bucket that holds" an owner
   wait the old way, but the holder may wait on a plain word, in a bucket
   that holds no owner wait, and every call on that bucket goes without
   the big lock: the re-place under the big lock alone would race with a
   wake there as `dest_unlocked` does. Fix: `relend` takes that bucket's
   lock (after the big lock: the order allows it), one bucket at a time
   along the chain, and looks for the thread again under it.
3. The rules the text had (both locks by address, one for one bucket) are
   each needed: removed, each is caught.

Both findings are in step 27's text now.

### Bounds, and what is not covered

Three threads, two words, two buckets, one or two moves, a wake on each
word, one winner without a lock; every thread of one rank. Not covered: a
rank that changes while a thread waits (finding 2), the move's compare of
`expected` (a load of the word under the source's lock, as the wait's
compare), the ready queue (part (1)), the flush rules (part (3)).
