# Gate G4: the models and the review of the lock order

Gate G4 stands before step 27 (K5b: the kernel's waits off its one lock;
SMART-THREADS.md 4.4, the text after "Gate G4 stands before step 27"; RT
1.3, 1.6, 1.7). It asks for host models of what the split lock can race
on, parts (1) to (5), and an adversarial review of the lock order. This
file holds both: the models of parts (1) and (2), those of parts (3) to
(5), and the review as its last section, with what the owner sees at
the gate. It prepares the gate: no gate is passed by it, and nothing is
decided for the owner. The findings that change the plan are corrections
of its text, made in the same commits, for the owner to read.

The models are under `probes/g4/`. `run.sh` builds each with the
worktree's own compiler (`build.sh`, `mlx-out/bin/compiler/mlx4`), runs
them one at a time at nice 15 for five minutes at most each, keeps each
one's output in `MODEL.txt` beside it and removes the binary. A model
passes when its rules as proposed show no fault and every rule taken
away is caught; `part1_wait` and `part2_move` then exit 0, the models of
parts (3) to (5) exit 13, and `run.sh` exits 0 when all six passed:

```
docs/internals/threads/probes/g4/run.sh                # all six
docs/internals/threads/probes/g4/run.sh part1_wait     # one
```

Run on 2026-12-22, after the two halves were joined: all six pass, in
under eight seconds together (builds included), and print what they
printed before the join, line for line. The follow-up (the section
before the last) adds five models to the same script: `f7_take`,
`r5_on`, `r1_event`, `l1_relend`, `open_cases`, each exiting 13 when it
passes; all eleven pass, about twelve seconds together. Run again on
2026-12-30 beside the kernel with all of step 27's parts (their raw
system calls stand in `unsafe` since, which the compiler asks for now):
all eleven pass and print the same, line for line. A twelfth,
`part6_look`, came after the gate (the section before the last).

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
model prints the first interleaving that shows it. Run on 2026-12-22:
`part1_wait` 105,991 states in all, `part2_move` 14,862; each under two
seconds. (These are the counts after the independent check below; the
first runs had 51,824 and 9,296.)

**The models of parts (3) to (5)** explore the same way, with three
differences. Each actor has a main step and, where it can, another one
(an interrupt taken where interrupts are on, or a flush answered in a
loop that answers), and both are tried in every state. A run where a
rule is taken away prints the sequence of steps found (`actor.alt` in
the `.txt` file). And the sizes are smaller per run (at most 121,765
states), so the chance of a fingerprint collision is below 10^-9; a
collision can only hide a state, never invent a fault. An order that
x86 could break through its store buffer (a store held past a later
load) is modelled by the variant that has the two steps the other way
round. Each good run also says how often it met the window it is about,
so that a "found nothing" is not the empty kind.

**The independent check of parts (1) and (2)** (a second agent, same day) read both models
against step 27's text, `native/threads.mlx`, `scheduler.mlx` and
`thread.mlx` as merged and step 18's code in its worktree, and found
three things the models left out by construction: each waiter waited
once (so no decider could reach a *later* wait of the same thread), a
thread was asleep the moment its queue's lock was let go (its
processor's last writes to its record came before it, by fiat), and the
alert's looks and its decision were one step. It added a second wait, a
processor R that takes the thread, the alert in three accesses, and
priority inheritance's re-place to part (2); one rule the first check
had proposed (the deadline pass decides after it let the heap go) is
wrong and is corrected below (finding 3), and two rules are new
(findings 7 and 8 of part (1)). Each addition has its rule removed as a
fault variant, and each is caught.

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
| 8 | its processor's last writes to the thread's record (the registers, the call's number, `inCall`, the charge of its turn) |
| 9 | the ready queue's lock: marked `readied` meanwhile? it goes on; else it is asleep, its processor gone from it |
| 10 | asleep, until a winner queued it and a processor R took it |
| 11 | `outcome` handed out, idle again; with C_AGAIN a second wait begins |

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
pass that finds it at the heap's top: out of the heap and the decision
while it holds the heap's lock, then the heap's lock let go, then the
bucket); an event and the thread's end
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
alert reads the ticket and `outcome`, then the flags, then decides by
compare-exchange (three accesses, between which a plain wait can come;
a lost compare-exchange keeps the alert). An alertable call's outcome is
handed out by its restarted call, which carries the flag and so goes
the old way, under the big lock: no alertable wait ends and gives way to
a plain one between the alert's looks and its compare-exchange.

### Model OUTCOME

One waiter W (on the word A, expected 0, with a deadline) against any set
of: a wake K, a hand-over H, the deadline X, an event E, the thread's end
T, and Y, another thread that enters a wait on another word of the same
bucket (it holds the bucket's lock while it enters the heap, as W does).
R, a processor that takes W from the ready queue, is in every
configuration. Twenty-two configurations: each winner alone, pairs, all
those that can meet (a wake and a hand-over are not run together: they
give the word two meanings), and six in which W begins a second wait
once its first is over (C_AGAIN; expected: the word as it is then).
Each actor acts once, on either wait. The second wait may end asleep,
undecided, in its bucket and the heap: its deadline, later, ends it.

As proposed: no fault in any configuration (31 to 2,917 states each).

| rule removed | caught as | the first interleaving |
|---|---|---|
| `arm_late`: the event looked for before `none` is written (today's `waitWord`: `eventFor`, then `wordWait`) | W asleep for ever with the event pending (W + event; + end; + event and end) | W0 W1 E0 E1 W2 ... W9: W looks (no event), E queues it and finds W unarmed, W arms and sleeps |
| `compare_outside`: the word compared before the bucket's lock | W asleep for ever (W + wake; + hand-over) | W20 K0 K1 K2 K6 W0 ... W9: W reads 0, K stores 1 and finds nobody, W sleeps on 1 |
| `count_lost`: a wake that loses the compare-exchange takes the thread out and counts it (step 18's `Scheduler.wake` and `wordWake`) | a wake counted for a thread that timed out (seven configurations with K and X or E) | ... K0 K1 X0 X1 K2 K6 X2 X3 X4 R0 W10 W11: X decides, K counts W as woken, W returns `timed_out` |
| `look_then_store`: a decision a load and a store | decided twice (seventeen configurations) | W0 W1 E0 W2 E1 W2 E1: W and E both see `none`, both store |
| `heap_then_bucket`: the deadline pass keeps the heap's lock while it spins for the bucket's | deadlock (the four configurations with Y) | ... W9 X0 X1 Y0: X holds the heap and wants the bucket, Y holds the bucket and wants the heap |
| `hand_write_late`: the word written after the thread was made ready (step 18's order) | handed the word, and runs before the word names it (every configuration with H) | ... H0 H1 H3 H4 R0 W10 W11 |
| `leave_early`: a waiter decided before it slept leaves at once | `readied` left behind for its next wait (every configuration with E or T) | W0 W1 E0 E1 W2 E2 ... E5 |
| `ready_running`: a winner queues a thread that is still on its processor | queued while on its processor (every configuration) | W0 ... W8 K0 ... K5: the wake queues W between its enqueue and its last step |
| `deadline_late`: the deadline pass lets the heap's lock go before its compare-exchange (the first check's proposal) | the deadline of one wait decided the thread's next wait (the five C_AGAIN configurations with another winner) | W0 ... W9 K0 K1 K2 X0 K3 ... K6 R0 W10 W11 W0 ... W9 X1: X takes the entry of wait 1, K decides wait 1, W runs and begins wait 2, X's compare-exchange decides wait 2 `timed_out` before its deadline (and wait 2's entry stays in the heap) |
| `switch_late`: marked asleep under the queue's lock first, the processor's last writes to the record after (`Scheduler.suspend`'s order today: `block`, then `inCall`, then `switchTo`'s `charge`) | taken by a processor while the one it slept on still writes its record (every configuration) | W0 ... W8 K0 ... K6 R0: K queues W, R takes and runs it, W's first processor has not left it |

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

As proposed: no fault (22 to 302 states).

| rule removed | caught as | the first interleaving |
|---|---|---|
| `alert_unlocked`: the alert looks, then keeps, without the big lock | the announced call sleeps on (i, iii) | T0 ... T4 A0 A1 U0 U1 T24 T5 T6 A2: A finds T in the `Lock`, T makes its call and finds nothing kept, A keeps the alert |
| `call_unlocked`: the call looks for a kept alert, then waits, without the big lock | the announced call sleeps on (i, iii) | ... T6 T26 A2 |
| `kept_uncompared`: a kept alert ends the next call without its word compared | the later call ended by the old alert (ii) | T0 A0 T8 A1 A2 T9 |
| `flags_late`: the plain wait writes its flags after it armed | the `Lock`'s wait ended by the alert (i) | T0 T1 A0 A1 T2 T3 T4 A2: armed with the last wait's flag `alertable` |
| `flags_ignored`: the alert ends any armed wait | the `Lock`'s wait ended by the alert (i) | T0 ... T4 A0 A1 A2 |
| `alert_flags_first`: the alert reads the flags, then `outcome` (step 18's `Scheduler.alert` reads the brief's state, the flags, then decides) | the `Lock`'s wait ended by the alert (i) | T0 A0 T1 T2 T3 T4 A1 A2: A reads the last wait's flag `alertable`, T writes the `Lock`'s flags and arms, A reads `none` and decides |

### Findings (design)

Each is a rule the split lock needs that step 27's text did not say; the
interleaving is the model's. None is a fault of the code as merged or of
step 18's: under the big lock each order is safe, and the code's comments
say so where they lean on it. All are added to SMART-THREADS.md, step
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
3. **The deadline pass decides while it holds the heap's lock, and lets
   the heap go before the bucket** (`deadline_late`, `heap_then_bucket`).
   Kept while it spins for the bucket, the heap's lock deadlocks against
   a waiter that holds the bucket and spins for the heap (the lock order,
   bucket before heap, implies the release). The first check proposed
   letting the heap go *before* the compare-exchange; that is wrong: the
   entry it took out names a wait that another winner can decide, and
   once that winner made the thread ready the thread can begin its next
   wait before the pass's compare-exchange, which then decides that next
   wait `timed_out` before its deadline and leaves its entry in the heap.
   Deciding under the heap's lock is right because a thread's entry is in
   the heap exactly while that wait is armed; no lock is waited for in
   between, so the order holds.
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
   before the flags (`alert_flags_first`; step 18's `Scheduler.alert`
   reads the flags first, right under the big lock only).
7. **A thread is asleep only once its processor has left it**
   (`switch_late`). `Scheduler.suspend` marks the thread blocked
   (`threads.block`), then writes `inCall`, then `switchTo`'s `charge`
   adds its turn to its record; under the big lock no other processor
   can take it before the switch is over. Without it a winner queues the
   thread as soon as it is marked asleep, a second processor loads and
   runs it, and the first still writes its record: a late `inCall` left
   true on a thread that runs is what `deliverNative` reads to complete
   a call (`rip += 2`). Fix in RT's terms: every write of the waiting
   processor to the thread's record (the registers, `rip` and `rax` of
   the restart, `waitingFor`, `inCall`, the charge of its turn) comes
   before the step under the queue's lock that finds `readied` or marks
   it asleep; after that step the processor reads the record no more.
8. **Two dependences the alert has on the big lock** (not faults, and
   kept in the models): the alert's three accesses (ticket and `outcome`,
   flags, compare-exchange) are made under the big lock, and an
   alertable wait's outcome is handed out by its restarted call, which
   carries the flag and goes the old way. Together they keep an
   alertable wait from ending and a plain wait from arming between the
   alert's look and its compare-exchange. A step that took the restarted
   call of an alertable wait off the big lock would have to give the
   alert a wait's serial number to compare instead.

No fault was found in the rules the text had: the marks under the
queue's lock (all four removals caught, none as proposed), and
`thread_alert` with the alertable calls under the big lock (removing
either half is caught).

### Bounds, and what is not covered

One waiter, one or two waits, each winner once (OUTCOME); one wake, one
suspend and resume, one stop and going on (MARKS); one alert, one
`Lock`, three calls (ALERT). Not covered here: several waiters on one word (part (2)
has three), the flush rules of a word call (part (3)), `owner` waits and
priority inheritance (under the big lock, 3.6 #26; but see part (2)'s
finding), `shared` waits, a suspend of a thread on its way to sleep (it
goes on with `readied` and gives way at its next entry, by its notice,
as today), an alert racing a wake that ends the same alertable wait
(both decide by compare-exchange, as E and K do in OUTCOME; the
alertable wait's winner then follows part (2)'s look again), the
processor that takes a thread waiting for its first processor to leave
it (finding 7 removes the need; a kernel that instead keeps an "on its
processor" mark must have the taker wait for it), and orderings weaker
than sequential consistency. (Since modelled by the follow-up: the alert
racing a wake and the suspend on a thread on its way to sleep in
`open_cases.mlx`, the taker that waits for `on` in `f7_take.mlx`.)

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
- P (added by the independent check): priority inheritance re-placing
  W1, whose rank falls (`Threads.relend`, under the big lock): W1's
  bucket read from the record, its lock taken, W1 looked for there again
  (moved: the record again; out of every bucket: nothing to do), then
  out and in at its new place.

Twelve configurations (two buckets or one; W3 or not; M waking 0 or 1;
N with M crosswise; four with P, against a move, a wake on A, the
deadline, and a move each way in one bucket). Checked where no bucket's lock is held: every
undecided thread is in exactly one bucket, once, the one its record names
and its word hashes to; each list in the order of its waits; no wait
decided twice. At the end: no decided thread left in a bucket, no
processor spinning.

As proposed: no fault (15 to 467 states each).

| rule removed | caught as | the first interleaving |
|---|---|---|
| `by_role`: source's lock first, then the destination's | deadlock (M and N crosswise) | M0 N0 |
| `same_twice`: both words in one bucket, its lock taken twice | deadlock (every one-bucket configuration) | M0 D0 D1 |
| `no_second_look`: the winner takes W1 out of the bucket it read before it had the lock | W1 decided and left in B's bucket for ever | M0 M1 M2 D0 D1 M3 ... D2 D3: M looks at W1, D decides it and reads bucket A, M moves it to B, D finds it gone from A and stops |
| `dest_unlocked`: the thread put into B's bucket without that bucket's lock | B's list broken (an entry lost or doubled) | M0 ... M3 WB0 WB1 M4: M reads B's count, WB takes W3 out, M writes the list as it stood |
| `relend_unlocked`: P re-places W1 under the big lock alone (step 18's `relend` as it is) | a list broken (every configuration with P) | M0 M1 M2 M3 M2 P0 P2 P3 M3 M2 M5 WA0 WA1 WA2 P4: P takes W1 out of B's bucket while M holds it, reads its count, M and WA change the lists, P writes B's as it stood |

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
   (`relend_unlocked`; found by reading step 18's code, then modelled by
   the independent check with one re-place). `Threads.relend` moves a
   holder whose lent rank changed to its new place in the bucket it
   waits in (`unplace` and `place`). Step 27 sends a call "on a bucket
   that holds" an owner wait the old way, but the holder may wait on a
   plain word, in a bucket that holds no owner wait, and every call on
   that bucket goes without the big lock: the re-place under the big lock
   alone breaks the list against a wake or a move there. Fix: `relend`
   takes that bucket's lock (after the big lock: the order allows it)
   with no other bucket's lock held, one bucket at a time along the
   chain (so a lender's `memory_wait` lets its own bucket go before it
   lends: `wordWait` calls `lend` after `enqueue`), looks for the thread
   again under it, and writes the new `lent` under it too: `place` of
   another thread in that bucket reads the ranks of those there, and a
   rank changed outside the lock gives it an order the list does not
   have (a wake order wrong for a moment; not modelled).
3. The rules the text had (both locks by address, one for one bucket) are
   each needed: removed, each is caught.

Both findings are in step 27's text now. A move counts a thread decided
between its look and its act as moved, so `memory_requeue`'s answer can
count a thread whose deadline had come; mlxlibc hands that answer to C
programs as `FUTEX_CMP_REQUEUE`'s, and Linux counts the same way (a
waiter whose timer fired stays in its futex bucket, and is requeued and
counted, until it takes the bucket's lock itself). A note, not a fault.

### Bounds, and what is not covered

Three threads, two words, two buckets, one or two moves, a wake on each
word, one winner without a lock, one re-place whose rank falls once.
Not covered: a chain of re-places across buckets (since modelled:
`l1_relend.mlx`, the follow-up), a rank that rises,
the `lent` written before the re-place (finding 2), the move's compare of
`expected` (a load of the word under the source's lock, as the wait's
compare), the ready queue (part (1)), the flush rules (part (3)).

## Part (3): spins with interrupts off, and the word call's window

Model: `probes/g4/part3_spin.mlx`.

**What it has.** Three processors run one process's threads, so each has
the space loaded and each is asked when the space changes.

- *The change* (actor 0), under the big lock: the word's page cleared (the
  entry held, the frame kept), the epoch counted on, processors 1 and 2
  asked. Then, in three runs: (hold 0) it lets the big lock go, sends the
  interrupts and waits without a lock; (hold 1) it keeps the big lock,
  takes the word's bucket and completes the change in place holding both,
  as the old way of a word call does when `prepare` meets a held page; (hold
  2) the same holding the ready queue's lock. Once every answer is in the
  frame is freed.
- *A word call on the fast path* (actor 1), a `memory_wake` with a
  hand-over, which writes the word: SYSCALL enters with interrupts off; it
  answers its own request at the entry (`brix_trap`, step 27 (2)), spins for
  the bucket, walks the tables (not present: the old way, which lets the
  bucket go and then spins for the big lock, answering as `take` does),
  writes the word through the frame the walk found, spins for
  the queue's lock to make the new owner ready, lets both go and returns
  to user mode, where a flush interrupt is taken.
- *Another wake* (actor 2), from user mode (interrupts on) into the kernel
  for the queue's lock and back.

**What must hold**: every actor ends (no deadlock), and the word is never
written through a frame that was freed.

| Run | States | Found |
|---|---|---|
| every rule, hold 0 / 1 / 2 | 688 / 509 / 588 | nothing (the word written during the change in 48 / 26 / 42 steps) |
| SPIN_ANSWERS off, hold 1 | 167 | a deadlock |
| SPIN_ANSWERS off, hold 2 | 121 | a deadlock |
| WORD_FIRST off, hold 0 | 414 | the word written through a freed frame |
| WORD_FIRST off, hold 2 | 274 | the word written through a freed frame |
| NO_WINDOW_ANSWER off, hold 0 | 437 | the word written through a freed frame |
| BY_FRAME off, hold 0 | 371 | a kernel page fault with a lock held |
| ORDER off, hold 0 | 483 | a deadlock |
| an answer right after the bucket's take, hold 0 / 1 / 2 | 688 / 509 / 588 | nothing |
| OLD_WAY_LETS_GO off, hold 1 | 85 | a deadlock |

The rules, as the runs show them:

- **SPIN_ANSWERS**: every spin for a bucket's or the queue's lock answers
  the flush asked of its processor, as `smp.take`'s loop does
  (`smp.mlx:386-452`). Without it: the change holds the big lock and the
  bucket and waits for processor 1's answer; processor 1, which answered
  at its entry before the request was set, spins for that bucket with its
  interrupts off and never answers. The same with the queue's lock.
- **WORD_FIRST**: the call's last access of the word comes before any
  spin. Without it (the hand-over makes its thread ready first, then writes
  the word, the order K3 has under the big lock): processor 1 walks the
  tables, spins for the queue's lock, answers in that spin; the change
  completes and frees the frame; processor 1 writes the word into it.
- **NO_WINDOW_ANSWER**: nothing between the walk and that access answers;
  a check of `flushAsked` right after the bucket is taken (as `take` does
  right after it has the big lock) placed after the walk breaks it the
  same way.
- **BY_FRAME**: the access goes through the frame the walk found, not
  through the program's address. The change clears the entry without
  waiting for anyone; processor 1 walked before, its TLB need not hold the
  page, and a write through the address is then the kernel's own page
  fault, with a bucket's lock held (where the fault path would ask for the
  big lock: a deadlock against the lock order, or a stopped kernel).
- **ORDER**: a bucket, then the queue. Actor 2 taking the queue, then a
  bucket, deadlocks with actor 1 whatever the flushes do.
- **OLD_WAY_LETS_GO** (added by the check): a call that finds the page
  not present lets its bucket go before it asks for the big lock. Kept:
  the change holds the big lock and waits for the bucket (hold 1), the
  call holds the bucket and waits for the big lock.

An answer right after the bucket is taken, before the walk (where `take`
answers once more after it has the big lock), finds nothing in all three
holds (added by the check): the window begins at the walk, not at the
take.

**Bound and what it does not cover.** One change, one word call, one other
wake, three processors, every interleaving. Not covered: several changes
at a time (the eight items), two buckets at once (part 2's model), the
deadline heap's lock (it sits between the bucket and the queue in the
order and behaves as the queue does here), a hold (`HOLDING`), the
system's end, a fault taken by the walk itself.

## Part (4): PCID's tags, a load without the lock, a space's end

Model: `probes/g4/part4_pcid.mlx`.

**What it has.**

- *The changes* (actor 0), under the big lock, which no other actor takes:
  one page of space A, in frame 1, is unmapped. The change marks A's tag
  stale on every processor that holds it (it reads the processor's slot,
  then writes the mark: two steps, so a slot changed between them is met),
  then reads A's loaded set: T. Empty: frame 1 is freed at once. Else the
  epoch, the requests, the interrupts, the wait, then the free. Then the
  page is mapped again, to frame 2. Once no thread of A runs any more, A
  ends: frame 2 and A's root frame are freed and nothing is sent for the
  tags. Then space B is made on A's root frame, its page in frame 1 again.
- *Two loading processors* (actors 1 and 2), one tag slot each (key, stale
  mark, the page's translation and the frame's generation when it was
  filled). Each comes to A twice and to B once. A visit: the kernel entry
  answers what is asked; the load (interrupts off, nothing answered in it):
  enter the space's loaded set, read the slot's mark and key, load (with a
  flush when the slot is another space's or marked, else keeping the
  translation); in user mode the page used twice (the translation filled
  from the entry when there is none; a flush interrupt taken there); a
  kernel entry; the thread leaves `running` (it waits on a word, or ends);
  the switch to the boot tables (out of the set, the slot kept). An answer
  drops the current space's translation and marks the other tags it holds
  stale.

**What must hold**: no translation is used after its frame was freed (the
frame's generation moved since the translation was filled); no processor
runs on the tables of a space that ended; every wait ends.

| Run | States | Found |
|---|---|---|
| every rule | 109,930 | nothing (2,537 steps loaded a space keeping its translation; 12,367 used one filled earlier) |
| MARK_HOLDERS off | 93,392 | a translation used after its frame was freed |
| MARK_THEN_SET off | 109,203 | the same |
| MARK_EVERY off | 102,301 | the same |
| SET_THEN_MARK off | 97,996 | the same |
| NO_ANSWER_IN_LOAD off | 111,739 | the same |
| SERIAL_KEYS off | 51 | the same |
| WAIT off (sanity) | 107,481 | the same |
| END_BY_SET off | 54 | a processor on the tables of a space that ended |
| ENTRY_FIRST off | 1,664 | a translation used after its frame was freed |
| LEAVE_LAST off | 55 | a processor on the tables of a space that ended |
| the answer's marks of the other tags taken away | 99,878 | nothing (F6) |
| every rule, with speculative fills | 121,765 | nothing |
| MARK_THEN_SET off, with speculative fills | 121,154 | a translation used after its frame was freed |

(Since the check the switch is two steps, the CR3 write and the leave of
the set, which is why the counts are above the first version's.)

The rules:

- **MARK_HOLDERS**: the marks go to every processor that holds the tag, in
  the loaded set or not. Without it: processor 1 used A's page, switched
  to the boot tables keeping the slot; the unmap finds it in no set and
  marks nothing, T is empty and the frame is freed; processor 1 comes back
  to A, finds its slot unmarked, loads without a flush and uses the old
  translation.
- **MARK_THEN_SET**: the change marks, then reads the set, with a locked
  instruction between. The other way (what a missing fence allows): the
  change reads the set before processor 1 enters it, processor 1 reads its
  marks before the change writes them; T is empty, the frame freed, the
  load kept the old translation.
- **MARK_EVERY**: the marks are made for every change, one whose T is
  empty too. Freeing at once on an empty T, as RT 1.7's step 3 has it
  without PCID, is the first case again (step 27 (3) says so; RT 1.7's
  text still reads "nothing below happens", which step 27 overrides).
- **SET_THEN_MARK**: the loader enters the set, then reads its marks. The
  marks first: the same interleaving from the other side.
- **NO_ANSWER_IN_LOAD**: nothing between the read of the marks and the
  load answers. With an answer there: processor 1 read no mark; the change
  marks it, finds it in the set and asks; processor 1 answers (its current
  space is the boot tables', so it drops nothing of A's), the change
  completes and frees; processor 1 loads A keeping the translation.
- **SERIAL_KEYS**: a slot names its space by a serial number never used
  twice. By root frame: A ends (no marks, nothing sent), B is made on A's
  root; processor 1's slot matches B, the load keeps A's translation of
  frame 2, which A's end freed.
- **WAIT**: frees only once T answered (the sanity run: without it the
  model must fail, and does).
- **END_BY_SET**: a space ends only once its loaded set is empty. Ended
  once none of its threads is `running`: processor 1's thread left
  `running` (blocked in its bucket) while processor 1 is still on A's
  tables on its way to the switch; A's end frees the root frame, and
  processor 1 runs on it until its CR3 write. This is a finding (F3
  below): it is how `endThreads` decides today.
- **ENTRY_FIRST** (added by the check): the change clears the entry
  before its marks and its read of the set (RT 1.7's step 1, the order of
  `probes/rt2/epoch.mlx`). Cleared after the read of the set: the set is
  empty, processor 1 loads A with a flush and fills its translation from
  the entry, and the change clears it and frees the frame under it.
- **LEAVE_LAST** (added by the check): the switch writes CR3 and only
  then leaves the old space's set. Out of the set first, as
  `Space.activate` did before step 27 (2) (`processors.Mask.move` takes the processor
  out of the old set, then CR3 is written, `memory.mlx:512-523`): A's set
  is empty, A ends by END_BY_SET's rule, and processor 1 is still on its
  root until its CR3 write. A finding (F8; built so: `Space.swap`).

Speculative fills (added by the check; a third step of each loader,
`.2` in a trail): at any moment a processor has a space loaded with its
slot, a translation may be filled from the entry. They find nothing with
every rule, and do not hide MARK_THEN_SET's failure.

**Bound and what it does not cover.** One unmap, one remap, one end, one
new space on the same root; two loading processors with one slot each,
two visits of A and one of B, two uses a visit; every interleaving. Not
covered: several slots a processor (a slot given to another space is
loaded with a flush, which the one slot here has), ranges and the 32-page
limit, the slots' change counts (the bookkeeping's self-check of step 27's
tests), the boot tables' own tag, the changing processor's own
translations (the change drops them itself), a second change while the
first one's answers are out, the paging-structure caches (the model has
the last level only).

Run with the answer's marking of the other tags taken away (a run kept
since the check, expected to find nothing): nothing is found. Within
this bound the change's own marks cover every holder, and an answer
always finds the changed space current (a processor in the set has it
loaded, or is in the load, where it answers nothing). See F6.

## Part (4), the thread's end against the fast path's switch

Model: `probes/g4/part4_end.mlx` (added by the check). F3's fix leaves
an ended thread's slot to the processor still on it; off the lock the
kill and that processor's switch meet in a store and a load on each
side, which part4_pcid.mlx does not have.

- *The kill* (actor 0, `terminate`, under the big lock): the thread
  marked ended, then `on` read; on: the slot left to the processor
  (`REMOTE`, the process lingers); off: the slot freed at once.
- *The switch* (actor 1, the fast path, without the lock): the registers
  saved into the record, `on` cleared, the ended mark read; marked: the
  old way, under the big lock, where `leaveEnded` frees a slot left to
  it.

**What must hold**: the record is not written after its slot was freed,
the slot is freed once, and, where nothing can move any more, it is
freed.

| Run | States | Found |
|---|---|---|
| every rule | 53 | nothing |
| BY_ON off | 6 | the record written after its slot was freed |
| KILL_ORDER off | 28 | the slot never freed |
| SWITCH_ORDER off | 42 | the slot never freed |
| SAVE_FIRST off | 27 | the record written after its slot was freed |

- **BY_ON**: the kill asks `on`. By the thread's state (blocked, so not
  `running`), as `endThreads` decides today, the slot is freed and the
  switch writes the registers into it (F3).
- **KILL_ORDER**, **SWITCH_ORDER**: each side writes, then reads, with a
  locked instruction between. Reversed on either side (what a store
  held in the buffer allows): the kill reads `on` still set, the switch
  reads no mark, the kill leaves the slot to a switch that never comes
  back for it; the process lingers for good, and `process_replace`'s
  caller, which waits for the last of its threads (`WaitKind.alone`),
  waits for good (F8).
- **SAVE_FIRST**: the registers are saved before `on` is cleared.

**Bound and what it does not cover.** One kill, one switch; every
interleaving; sequentially consistent. Not covered: the space (part4_pcid:
END_BY_SET, LEAVE_LAST), several threads of the process, a wake of the
thread by a third processor (F7, part (1)).

## Part (5): the idle loop's halt without the big lock

Model: `probes/g4/part5_idle.mlx`.

**What it has.**

- *Two idle processors* (actors 0 and 1), interrupts off in the loop. A
  round: enter the idle set (a locked instruction), take the queue's lock,
  take the first queued thread whose affinity holds the processor, let
  the lock go. With a thread: leave the loop, and on the way out wake an
  idle processor for a thread still queued or a polled wait made ready (as
  `kickIdle` does at the end of `brix_trap`). Without: read the change
  count; moved, a pass under the big lock (a polled wait made ready is
  taken there). Then `sti; hlt` as one step (an interrupt that came while
  interrupts were off ends the halt at once); woken, leave the idle and
  woken sets and go round again.
- *Two wakes on the fast path* (actors 2 and 3), for thread 1 (anywhere)
  and thread 2 (anywhere, or in a second configuration only on processor
  1): the queue's lock, the thread queued, the lock let go, then the idle
  set read and one idle processor of the affinity claimed (out of the idle
  set, into the woken set, one locked instruction) and sent the interrupt;
  as `smp.wakeIn` does, none while one of the set was woken and has not
  looked yet.
- *A polled wait made ready* (actor 4) under the big lock, by a device's
  interrupt: the wait's state, the change count, then an idle processor
  woken.

**What must hold**, where nothing can move any more: no thread queued, and
no polled wait ready and not taken, while a processor that may run it
halts.

| Run | States | Found |
|---|---|---|
| thread 2 anywhere, every rule | 28,946 | nothing |
| thread 2 on processor 1 only, every rule | 25,778 | nothing |
| IDLE_FIRST off | 4,795 | a lost wake |
| ATOMIC_HALT off | 280 | a lost wake |
| AFTER_QUEUE off | 875 | a lost wake |
| PASS_ON off | 230 | a lost wake |
| the polled wait alone, every rule | 568 | nothing |
| the polled wait alone, WAKE_POLLED off | 18 | a lost wake |
| LOCKED_SETS off, thread 2 anywhere / on processor 1 only | 20,185 / 1,204 | a lost wake |
| the count rule, every rule, thread 2 anywhere / on processor 1 only | 57,867 / 50,631 | nothing |
| the count rule, PASS_ON off | 277 | a lost wake |

The rules:

- **IDLE_FIRST**: the processor enters the idle set before its last look
  at the queue and at the change count. Looking first: it finds nothing;
  the wake queues, reads the idle set (not yet in it) and wakes nobody; the
  processor enters the set and halts.
- **ATOMIC_HALT**: from that look to the halt interrupts stay off and
  `sti; hlt` is one step (the instruction after `sti` runs before an
  interrupt is taken: `blob.mlx`'s `OP_WAIT` has them together). An
  interrupt taken between them only runs its handler, and the halt that
  follows waits for the next.
- **AFTER_QUEUE**: a wake queues the thread, then reads the idle set. The
  idle set first: the processor woken looks before the thread is there and
  halts again.
- **PASS_ON**: a processor that took a thread wakes another for what is
  still queued. Without it, `wakeIn`'s rule leaves the second thread
  behind: the first wake claims processor 0, the second finds it woken and
  coming and wakes nobody, processor 0 takes the first thread, processor 1
  halts with the second queued.
- **WAKE_POLLED**: a polled wait made ready wakes an idle processor as a
  word wake does. Counting the change on and relying on the idle loop's
  look at the count loses it when the count moves after the look. (With
  the two word wakes beside it, a later wake brings a processor round to
  the count and nothing is found: the run is made with the polled wait
  alone.)
- **LOCKED_SETS** (added by the check): the idle processor enters the
  idle set by one locked instruction. Read, then written (as
  `processors.Mask.set` is, under the big lock today): processor 1 reads
  the set while processor 0 is in it; processor 0 takes a thread and
  leaves the set; processor 1 writes back the set it read, with
  processor 0 in it; the second wake claims processor 0, which runs, and
  processor 1 halts with the thread queued (F4).
- *The count rule* (added by the check): a wake claims a processor when
  the queue holds more threads than processors are woken and have not
  looked, as `kickIdle`'s `runnableBeyond(waking)` decides today on every
  way out of the kernel, instead of `wakeIn`'s hold-back. With PASS_ON
  it finds nothing; without it, a lost wake too: the first wake claims
  processor 0, which goes round and re-enters the idle set; the second
  wake counts two queued against none coming and claims processor 0
  again, which takes one thread. So PASS_ON is needed with either rule
  (F5).

**Bound and what it does not cover.** Two idle processors, two threads made
ready by two wakes, one polled wait; the idle loop goes round as often as
it is woken (its states repeat, and every reachable state is visited). Not
covered: a deadline (the timer that ends a halt: it only adds wakes), the
flush answered at the wake (part 3), more threads than processors (a
thread left queued while every processor runs is no lost wake), the
`waking` count as a word of its own (the count rule reads the woken set's
size), stealing (K5c). A pass under the big lock and the polled wait's
change, both under that lock, may interleave in the model: more than the
kernel allows, so a "found nothing" is not weakened by it.

## Findings of parts (3) to (5)

**F1 (note; the plan's text made explicit).** Step 27 (2) has a call spin
for no lock and answer no flush "between its walk of the tables and its
last access of the program's word through it". (The check: "through it"
is through the walk, so the text says it already, tersely; the
correction names the frame and the reason, and stands as a
clarification, not as a fault of the plan.) Today `waitWord` reads with
`User.read32(address)` (`native/threads.mlx:203`) and K3's hand-over writes
with `User.write32(address, ..)`, through the program's address: right
under the big lock, which every change takes, and a kernel page fault on
the fast path, with a bucket's lock held, as soon as a change clears the
entry between the walk and the access (part 3, BY_FRAME). Fix, in RT's
terms: the fast path reads and writes the word through the kernel's view
of the frame the walk found; the frame cannot be freed before this
processor answers (it is in T), and the access is then before the change.

**F2 (note for step 27; the plan's text corrected).** K3 (step 18, in the
threads-kernel worktree) makes a hand-over's new owner ready
(`wordHand`, `wake`, `readied`: the ready queue) and only then writes the
word (`native/threads.mlx`'s `wakeWord`). Under the big lock that is right.
On the fast path the queue has a lock of its own, and the spin for it would
sit between the walk and the word's write (part 3, WORD_FIRST). Fix: the
hand-over decides its waiter and works out the value (the id, and
`OTHERS_WAIT` when others still wait) under the bucket's lock, writes the
word, and then takes the queue's lock to make the thread ready. Nothing in
K3 needs to change for step 18. (The check adds a second reason: made
ready first, the new owner can run on another processor, which needs no
big lock to take it on the fast path, and find the word without its id.)

**F3 (breaks the guarantee; the plan's text corrected).** A space's end
against a processor on its way to the switch. `terminate` frees a process's
memory at once unless `endThreads` finds one of its threads `running` on
another processor (`scheduler.mlx:488-525, 581-588`), and frees the slot of
every thread that is not `running` (`left`). Under the big lock a wait
enqueues its thread and switches in one hold, so a thread that is not
`running` has no processor on it. With the waits off the lock (step 27
(2)) a thread is `blocked` in its bucket while its processor still runs on
its record and on its space's tables, until the switch has saved its
registers and written CR3. A kill on another processor in that stretch
frees the space (part 4, END_BY_SET: the processor runs on a freed root
frame, whose upper half maps the kernel) and the thread's slot (a slot
that `thread_create` can give out again while the switch still writes the
old thread's registers into it). Fix, in RT's terms: `endThreads` and
`leaveEnded` ask whether a processor is still on the thread
(`current.at(id).on` and its slot), not the thread's state, and a process
whose threads are all off `running` but whose loaded set still holds
another processor lingers; the switch that takes a processor off an ended
thread, or out of a lingering process's loaded set, goes the old way
(the big lock) and frees what is left, as `leaveEnded` does today for a
thread ended while it ran. The thread-record half of this belongs to part
(1)'s question (the thread's end against a waiter between its compare and
its switch); it is named here so the two are fixed together. The check
models that half (`part4_end.mlx`, BY_ON) and adds F8 for the orders the
fix needs.

**F4 (gap; the plan's text corrected).** Step 27 (4) has an idle processor
go back to its halt without the big lock but not the order that keeps a
wake from being lost: the idle set entered before the last look at the
queue and at the change count, interrupts off from there to `sti; hlt`,
the wake's look at the idle set after the thread is queued (part 5,
IDLE_FIRST, ATOMIC_HALT, AFTER_QUEUE). And `smp`'s `idle` and `woken` sets
and its `waking` count are written plainly today (`processors.Mask.set`
and `unset`, `smp.rest`, `smp.wake`; `smp.mlx:133-135, 1240-1283`), under
the big lock; off it, a wake claims a processor by one locked instruction
(out of the idle set, into the woken set), as step 27 (2) already says of
the loaded set. (The check shows the plain write of the idle set losing a
wake: part 5, LOCKED_SETS; the plan says now that the idle processor's
own entry into the set is a locked instruction too.)

**F5 (gap; the plan's text corrected).** Who wakes for the second thread.
`smp.wakeIn` wakes nobody while a processor of the set was woken and has
not looked yet, and today `kickIdle`, on the way out of the entry in which
the woken processor took its thread, wakes another for what is left. That
is part of the protocol (part 5, PASS_ON), and `kickIdle` cannot run as it
is without the big lock: `runnableBeyond` calls `rouse`, which polls the
waits. On the fast path the processor that took a thread wakes another
for a thread still queued (the queue alone, under its lock) and leaves the
polled waits to the change count. Likewise a polled wait made ready under
the big lock wakes an idle processor as a word wake does (part 5,
WAKE_POLLED), not only by the count. (The check: today `kickIdle` runs on
every way out of the kernel, the waker's too, and wakes by a count of the
queue against `waking`; that rule alone loses the second thread as
`wakeIn`'s does: part 5, the count rule with PASS_ON off. So PASS_ON is
needed whichever rule the fast path takes; the plan says so now.)

**F6 (note; the owner sees it, no change made).** Step 27 (3) has an
answer drop its current space's pending pages "and mark every other tag it
holds stale". Part 4 finds nothing without the second half: the change
marks every holder itself, and an answer finds the changed space current.
It costs: every flush interrupt a processor takes drops the translations
it keeps under its other tags at their next load, which is what the tags
are for. Kept as written; whether to drop it is a choice for when the tags
are switched on (it is safe either way within the model; the run is kept
in part4_pcid.mlx since the check). Built without it: an answer marks no
other tag, and step 27 (3) says so.

**F7 (open point, for parts (1) and (2)).** The fast path's switch saves
the waiting thread's registers into its record after the thread is
enqueued, so a wake on another processor can make it ready, and another
processor take it from the queue, before its registers are saved. The
thread must not be taken from the queue until its old processor has left
it (a flag the switch clears under the queue's lock, or the enqueue into
the ready queue held back until then). It is outside parts (3) to (5) and
not modelled here; it is named for the model of part (1) and the review of
the lock order. (The check: it is a gap in the design, not only an open
point, and the plan carries it now in step 27 (2): a thread made ready is
not taken from the ready queue while its old processor is on it.) Part
(1)'s model has it since its own check: `switch_late` and finding 7 of
part (1), which takes the second of the two fixes named here (the
processor's last writes to the record before the step under the queue's
lock that marks the thread asleep). The follow-up models F7 with both
ways out (`f7_take.mlx`): both stand; the second needs `on` cleared under
the queue's lock after the processor's last write, and read by the taker
under that lock.

**F8 (breaks the guarantee; found by the check; the plan's text
corrected).** F3's fix has two orders it did not state. (a) The switch
must write CR3 and only then leave the old space's loaded set: today
`Space.activate` takes the processor out of the old set first
(`processors.Mask.move`, `memory.mlx:520-522`), harmless under the big
lock, but with END_BY_SET the space ends as soon as its set is empty
while the processor is still on its root (part4_pcid, LEAVE_LAST). (b)
The kill and the switch meet without a common lock: the kill marks the
thread ended and then reads `on`, the switch saves the registers, clears
`on` and then reads the mark, each with a locked instruction between its
store and its load; without it both can miss (a store held in the
buffer), the slot is never freed, the process lingers for good and
`process_replace`'s caller waits for good (part4_end, KILL_ORDER,
SWITCH_ORDER, SAVE_FIRST). Fix, in RT's terms: as said; the plan's step
27 (2) has both now. ((a) is built: `processors.Mask.enter` before the
CR3 write, `leave` after it; `Mask.move` is gone.)

## The check of parts (3) to (5)

A second agent checked the models, the findings and the corrections
against the documents and the code, and attacked them from the angles
they left out. What it found, besides what is marked "added by the
check" above:

- **The models explore what they claim.** Each step is one access of
  shared state; every actor's main and other step is tried at every
  state; the safety properties (a freed frame written, a stale
  translation used, a freed root or record used, a slot freed twice) are
  checked at the step that would break them, at every state, and
  deadlocks and lost wakes at every state where nothing can move. No run
  is cut at the depth bound. Each variant's trail was read: each fails
  for the reason given above.
- **A fault of the check's own, found and fixed before it was
  committed**: splitting the switch into two steps first made
  `doneWithA` count a loader at the steps of the reversed load order
  (21, 22) as done with A; the variant SET_THEN_MARK then failed through
  the space's end, not through its own rule. Fixed (the switch's two
  steps named); every trail reread.
- **Refuted or narrowed**: F1 is a clarification, not a fault of the
  plan ("through it" is through the walk). Nothing else of F1 to F7 was
  refuted: F2 is confirmed in the threads-kernel worktree (`wakeWord`
  calls `wordHand`, which readies the owner, then `User.write32`); F3 in
  `scheduler.mlx:488-525` (`left` for a thread that is not `running`); F4
  in `processors.Mask.set`/`unset` and `smp.rest`/`wake`; F5's claim that
  `kickIdle` cannot run off the lock in `runnableBeyond`'s `rouse`; F7
  has no text in the plan, RT or IF that covers it (it is in the plan
  now).

**Cases the first version did not take, and how each came out** (the
runs are in the models; the reasoned ones name what they rest on):

1. The old way's big lock asked for with the bucket kept: a deadlock
   (part 3, OLD_WAY_LETS_GO; rule added).
2. to 4. An answer right after the bucket's take, holds 0, 1 and 2:
   nothing (part 3).
5. The entry cleared after the change's read of the set: a stale
   translation (part 4, ENTRY_FIRST; rule added).
6. The switch out of the old set before its CR3 write: a processor on a
   freed root (part 4, LEAVE_LAST; F8).
7. The answer's marking of the other tags taken away: nothing (part 4;
   F6's run, kept).
8. Speculative fills, every rule: nothing (part 4).
9. Speculative fills with MARK_THEN_SET off: still found (part 4).
10. and 11. The idle set written plainly, thread 2 anywhere and on
    processor 1 only: a lost wake (part 5, LOCKED_SETS; F4).
12. and 13. The count rule with PASS_ON, both affinities: nothing.
14. The count rule without PASS_ON: a lost wake (F5).
15. to 19. The thread's end against the switch: every rule, BY_ON,
    KILL_ORDER, SWITCH_ORDER, SAVE_FIRST (part4_end; F3, F8).
20. An interrupt in the window: none can come; SYSCALL and the gates
    clear IF (`interrupts.mlx`'s head), and step 27 keeps the fast path
    on SYSCALL's entry.
21. An NMI or a machine check in the window: an NMI that meets the
    kernel is only noted, without the lock (`trap.mlx:154-161`), and
    another exception in the kernel stops it (`:130`); neither answers
    (only `flushHere`, `take`, `holdHere` and the flush waits do), so
    the window holds.
22. A page table freed under the walk: tables are freed only in
    `Space.destroy` (`memory.mlx:1084-1099`), at the space's end, which
    with F3 and F8 waits for every processor on the space; the walking
    processor is one.
23. A narrowing (a branch, a write protection) against a word written in
    the window: the write lands in the old frame before the change is
    complete; a later break of that page is "a fault on a page with an
    incomplete item" and waits (RT 1.7's table), so the copy is made
    after the write and nothing is lost: the write is before the change.
24. Two changes at once, one waiting without the lock for processor P
    while P does the other under the big lock and waits for the first's
    processor: `waitFlush` answers in its loop (`smp.mlx:1584-1595`) and
    one answer stores the global epoch, so both complete.
25. `completeFlush`'s comment and RT 1.7 ("it ends: every processor in T
    is in user mode ..., or in `take`'s loop ..., or in a flush wait or
    a hold") do not list a processor spinning for a bucket or the queue,
    or in a window. With SPIN_ANSWERS and WORD_FIRST both end; the list
    is to be extended where step 27 is built (a note, no fault).
26. `memory_move` with a compare of the first word: the walk must come
    after both buckets are taken (by address); taking the second after
    the walk is WORD_FIRST's failure. For part (2)'s model.
27. An idle processor whose own interrupt handler makes a thread ready:
    `wakeIn` and `idleProcessor` leave the current processor out, and
    the handler's return ends the halt, so the loop goes round (part 5's
    step after the halt).
28. A processor halted while in a space's set, which `completeFlush`
    would wait for: the switch to the idle loop writes CR3 (the boot
    tables) and leaves the set before its halt (LEAVE_LAST and the
    loop's order), so none is.

## What was read for parts (3) to (5)

SMART-THREADS.md: gate G4 and step 27 whole, step 26's figures of the
lock, the risks (item 11). SMART-RUNTIME.md 1.3, 1.6, 1.7. The kernel as
merged: `smp.mlx` (`take`, `letGo`, `rest`, `wake`, `wakeIn`, the flush
functions), `scheduler.mlx` (`scan`, `runnableBeyond`, `kickIdle`,
`switchFrom`'s idle part, `endThreads`, `leaveEnded`, `terminate`),
`trap.mlx`'s `brix_trap` up to `handle`, `native/threads.mlx`'s word
calls, `process.mlx`'s `prepare` and `releaseMemory`, `memory.mlx`'s frees,
`processors.mlx`'s `Mask`, `image/blob.mlx`'s `OP_WAIT`. The check read besides:
`smp.mlx`'s `waitFlush` and `completeFlush`, `memory.mlx`'s
`Space.activate` and `destroy`, `trap.mlx`'s NMI and flush entries,
`interrupts.mlx`'s head, and K3's `wakeWord` in the threads-kernel
worktree. Step 18 (K3) as
it stands in the threads-kernel worktree, uncommitted: `scheduler.mlx`'s
`wordWait`, `wordWake`, `wake`, `wordHand`, `wordRequeue`, `alert`, and
`native/threads.mlx`'s `wakeWord`. `probes/rt2/epoch.mlx` and its
`build.sh`, `probes/rt3/park.mlx` and its `run.sh`.

## The review of the lock order

What the gate asks: "an adversarial review of the lock order (the big
lock, a bucket, two buckets by address, the deadline heap, the ready
queue) against every path that takes two, and of every reader of a
brief, a count, a mark or a loaded set that the word path now writes."
Read for it: step 27 as corrected above, RT 1.3, 1.6, 1.7, and the code
as merged (`thread.mlx`'s `Threads`, `scheduler.mlx`, `native/threads.mlx`,
`trap.mlx`'s `brix_trap`, `smp.mlx`) and step 18 as it stands,
uncommitted, in the threads-kernel worktree (`thread.mlx`'s `place`,
`lend`, `unlend`, `relend`, `inherit`, `leave`; `scheduler.mlx`'s
`disown`, `wordWait`, `wordWake`, `wake`, `wordHand`, `wordRequeue`,
`alert`). Reasoned from the code and the models; no new model. Each
finding names the path, the interleaving, and the fix in RT's terms;
those that change the plan are in step 27 now ("What G4's review of the
lock order adds to part (2)").

The names: **G** the big lock (`smp.take`), **B** a bucket's lock (B1,
B2: two, by address), **H** the deadline heap's, **Q** the ready
queue's. The order: G, then B (two by address), then H, then Q. A lock
is never taken while one later in the order is held. Every holder of
B, H or Q has interrupts off and spins for no other lock but one later
in the order, so a cycle can only be an edge against the order, or a
wait for a flush answer (part (3)).

### What each lock keeps

Today every field below is under G. Step 27 gives them these owners;
a writer holds the owner's lock, a reader that decides on the value
holds it too.

| What | Its lock | Where it is today |
|---|---|---|
| a bucket's list, `wordKey`, `wordAddress`, `wordNext`, `wordPrev` of the threads in it; step 18's place by rank (`served`, `waited`) | B | `thread.mlx`: `enqueue`, `dequeue`; step 18: `place`, `unplace`, `move` |
| `outcome` | none: decided by compare-exchange, armed by a locked write | `Thread.outcome`; `Scheduler.decide`, `settle` |
| `lent`, `owner`, `lendNext`, `lendPrev`, `lenders` (step 18) | G, and the bucket of a thread that is re-placed (part (2), finding 2) | step 18's `lend`, `unlend`, `relend`, `inherit`, `leave` |
| the heap, `timed`, `heapAt`, the brief's `deadline` while the thread is in the heap | H | `inHeap`, `unheap`, `soonest`, `due` |
| the ready queue's line, a brief's `line` while it is `READY`, `next` and `prev` of a queued thread, `marked`, `running`, `alone`, `pinned`; a brief's `state` and its marks (`HELD`, `PAUSED`, `PINNED`, `SUSPENDED`) | Q | `append`, `unlink`, `takeOut`, `putIn`, `become`, `block`, `reflag` |
| the polled lines (`POLLED`, `RESTLESS`), a brief's `GONE`, `REMOTE`, `FIRST`, `top`, `used`, `others`, the processes | G | `block`, `release`, `take`, `endThreads`, `left` |
| `worded`, step 18's `waits` | none of these: see L3 | `enqueue`, `dequeue`; step 18's `enqueue` |
| a processor's `current` entry (`on`, `thread`), `startedAt`, `userMark` | its own processor; read by others | `switchFrom`, `charge`, `leaveEnded` |
| a space's loaded set | locked instructions (step 27 (2)); part (4) | `Space.activate`, `Space.load` (`processors.Mask.enter`, `quit`) |
| `smp`'s idle and woken sets, `waking` | locked instructions; part (5) | `smp.rest`, `smp.wake` |

### Every path that holds two

Design: step 27 and RT 1.3, 1.6, 1.7 as corrected by parts (1) to (5).
Code: what the path is today (step 12, and step 18 where it changes it).

| # | Path (file, function) | Takes, in order | In order? |
|---|---|---|---|
| 1 | `memory_wait` on the fast path (`native/threads.mlx` `waitWord`, `scheduler.mlx` `wordWait`, `suspend`) | B (before the walk); H inside B, let go; B let go; Q for the last step | yes |
| 2 | `memory_wait` the old way (flag `owner` or `alertable`, a bucket with an owner wait, a page not present) | G; B; H inside B; B let go; then step 18's `lend` and `relend`: one bucket at a time, none held; Q | yes (part (2), finding 2) |
| 3 | `memory_wake` on the fast path (`wakeWord`, `wordWake`, step 18's `wake`) | B; for each waiter it decided: H (out of the heap), Q (ready), each let go before the next | yes |
| 4 | a hand-over (step 18's `wakeWord`, `wordHand`) on the fast path | B; the word written (F2); H; Q | yes |
| 5 | `memory_wake` or a hand-over on a bucket with an owner wait (the old way) | G; B; per waiter: `decide` -> `dequeue` -> `unlend` -> `relend` of the holder, whose bucket is B' | **no: B, then B' not by address (L1)** |
| 6 | `memory_move` (`requeueWord`, `wordRequeue`, step 18's `move`) | B1, B2 by address (one when one); H, Q per waiter woken | yes (part (2)) |
| 7 | `memory_move` that finds an owner wait in either bucket | both let go, then G; B1, B2 by address | yes |
| 8 | the deadline pass (`rouse`, `expire`, `canGo`, `settle`; a pass is under G) | G; H, the decision under it (part (1), finding 3); H let go; B (look again); Q | yes as step 27 says; **today's `expire` holds the heap's top across `canGo` -> `settle` -> `dequeue`** (part (1), `heap_then_bucket`; see L2) |
| 9 | an event, an end (`sendThread`, `tell`, `endThread` -> `disown`, `endThreads`, `endOthers` -> step 18's `leave`) | G; the decision; B (look again); H; Q | yes, but `leave` and `disown` -> `dequeue` -> `unlend` -> `relend` take B' with B held (L1) |
| 10 | `thread_alert` (step 18's `Scheduler.alert`) | G; the decision; B; H; Q | yes |
| 11 | a stop, a suspend, a resume, `thread_set`'s affinity (`stop`, `goOn`, `suspendThread`, `resumeThread`, `setAffinity` -> `reflag`, `setPinned`) | G; Q | yes |
| 12 | a pass walking the ready queue (`scan`, `runnableBeyond`, `noteQuiet`, `pinnedWaits`, `kickPinned`; `goesOn` -> `unmark(HELD)`) | G; Q | yes, if Q is held for the walk (R6) |
| 13 | a pass that readies a polled wait (`poll` -> `readied` -> `become` -> `takeOut`) | G; H (a polled wait with a deadline is in the heap); Q | yes, **unless the walk holds Q while it readies: Q, then H (L2)** |
| 14 | the switch off the big lock (step 27 (2): a wait's, a yield's; `switchFrom` today) | Q (take the next thread, `become(running)`); then the loaded set and CR3 by locked instructions | yes; it may not call `scan` (`rouse` reads the polled lines and `canGo` reads processes: G's) |
| 15 | the idle loop's return to its halt (step 27 (4)) | Q; the idle set by a locked instruction | yes (part (5)) |
| 16 | a change completed in place during an old-way word call (`prepare` meeting a held page) | G; B (or Q); spins for flush answers | yes; the answers come from every spin (part (3), `SPIN_ANSWERS`) |
| 17 | the old way asked for from the fast path (a page not present, an owner wait found) | B let go, then G | yes (part (3), `OLD_WAY_LETS_GO`) |
| 18 | a fault taken between the walk and the access | would be B, then G | removed: the access goes through the frame (part (3), `BY_FRAME`) |
| 19 | `terminate` (`endThreads`, `left`, `release`) | G; B; H; Q per thread | yes, but see L1 (`leave`) and R5 (`on`) |
| 20 | `fork`, `createThread`, `take` -> `use` -> `putIn` | G; Q | yes |
| 21 | the audit (`tableWords` -> `Threads.check`) | G alone today; it reads every bucket, the heap and the queue | no lock of theirs (R4) |
| 22 | `wordHand` calls `wordWake` for the rest (step 18) | B, then B again (the same bucket) | **a spin lock taken twice by its holder (L4)** |

No interrupt handler can take a lock on a processor that holds one: the
kernel runs with interrupts off from SYSCALL's entry and the gates
(part (3), case 20), and an NMI only notes itself (case 21).

**Cycles.** Without the rows marked "no" the order is a total order
over G, the buckets by address, H and Q, and every hold above is taken
in it: there is no cycle. Three rows are against the order:

**L1 (breaks the guarantee: a deadlock; the plan's rule, not its
callers).** Rows 5, 9 and 19: step 18's `dequeue` calls `unlend`, and
`unlend` calls `relend`, which re-places the holder in the bucket it
waits in (`unplace`, `place`). So every winner that takes a lender out
of its bucket (a wake, a hand-over's `inherit`, which calls `unlend` too,
the deadline pass, an event, an end, `disown`, `leave`) re-places the
holder while it holds the lender's bucket. Part (2)'s finding 2 says
`relend` takes the holder's bucket "with no other bucket's lock held",
and gives the lender's own wait as the case; these callers break it.
The interleaving: X waits with the flag `owner` on a word in bucket A
and lends to K, which waits on a plain word in bucket B (B has no owner
wait: its calls go without the big lock). Under G, a wake of X's word
holds A and, through `dequeue`, `unlend`, `relend`, spins for B. On
another processor `memory_move` between a word of B and a word of A,
with B's address below A's, holds B and spins for A (it learns that A
has an owner wait only under A's lock). Each spins for the other's
lock, interrupts off: two processors are lost, and with them every
processor that then spins for G, A or B. Fix in RT's terms: under a
bucket's lock a winner only unlinks the lender from its holder's list
and notes the holder; the holder's `lent` is found anew and the holder
re-placed after that bucket is let go, under G, one bucket at a time
along the chain (what `relend` does, with the lock of each holder's
bucket taken for its re-place alone). Meanwhile the holder is served by
a rank that is too high, which delays nobody that it should not. The
same for `inherit`: the waiters' lending is moved under the word's
bucket, and the new holder's `relend` comes after.

**L2 (gap; the plan's text holds it, the code's shape does not).** Rows
8 and 13. Today's `expire` reads the heap's top (`due`), then `canGo`
-> `settle` -> `dequeue`, then `readied` -> `become` -> `takeOut` ->
`unheap`: written as it is with H held across, that is H, then B
(part (1)'s `heap_then_bucket`, already caught). And `poll` reads the
queue's count in its loop condition and readies as it goes: with Q
held for the walk that would be Q, then H. Fix: as step 27 and part
(1)'s finding 3 say for the deadline, and for `poll`: the count read
under Q and Q let go before `readied`, which takes H, then Q.

**L3 is in the readers below (the counts).**

**L4 (note for step 27's build).** Row 22: step 18's `wordHand` calls
`wordWake` for the waiters after the first, on the same word. A spin
lock that `wordWake` takes for itself would be taken twice by its
holder, and spin for ever. The bucket's lock belongs to the call
(`wakeWord`), not to `wordWake` and `wordHand`, which then run under it.
Nothing to change in step 18.

### Every reader of what the word path writes

What the word path writes without G: a thread's `outcome`, its bucket
links and word key, its brief's `state` and marks and the queue (under
Q), the heap (under H), `worded` and `waits`, the waiting processor's
writes to the thread's record (part (1), finding 7), its `current`
entry, the loaded set (part (4)), and the idle and woken sets (part
(5)). Each reader that is not already a part of a model:

| Reader (file, function; lock) | Reads | May see mid-change | Safe? |
|---|---|---|---|
| `scheduler.mlx` `sendThread`, `tell` (G) | `state == blocked && waiting == memory`, then `decide` | a waiter that armed and looked for events, and has not reached its last step under Q (`state` still `running`) | **no (R1)** |
| `scheduler.mlx` `decide` (any winner) | `wordKey == 0` -> false | a waiter that armed, before its `enqueue` writes `wordKey` | **no (R1)** |
| step 18's `Scheduler.alert` (G) | `state == blocked`, `waiting == memory`, then the flags, then `decide` | as `sendThread` | **no (R1)**; part (1)'s finding 6 has the order of its reads |
| `native/threads.mlx` `waitWord`'s restart (`outcome != NONE`) and `deliverNative` | `outcome` | its own thread's: nothing mid-change once the winner made it ready | yes, with an idle value apart from `none` (R1) |
| `scheduler.mlx` `canGo` (G, a pass) | `outcome == NONE` -> `settle` (a plain store) | a winner's compare-exchange between the read and the store | **no (R2)** |
| `scheduler.mlx` `expire` (G) | `canGo`, then `readied` whatever it answered | a thread another winner decided and made ready | **no (R2)**: readied twice, appended to the queue twice |
| `thread.mlx` `Threads.check` via `tableWords` (G) | every bucket, the heap, the queue, the counts | lists and counts mid-change | **no (R4)** |
| `scheduler.mlx` `scan`, `runnableBeyond`, `noteQuiet` (G) | the queue's line and count, `marked`, `alone`, `running` | a thread unlinked by a processor that took it (`next` cleared: the walk ends early), counts between two writes | **no (R6)** |
| `scheduler.mlx` `switchFrom` (processor 0, G) | `alone == 0 && running == 0 &&` the queue empty -> "every process waits for another", and the first process started over | the same counts written by a fast-path waiter or taker in two steps | **no (R6)**: read under Q they are one state |
| `scheduler.mlx` `pinnedWaits`, `kickPinned` (G) | the queue's links, `PINNED`, `affinity` | as `scan` | **no (R6)** |
| `scheduler.mlx` `endThreads`, `endOthers`, `left`, `leaveEnded` (G) | a brief's flags (`REMOTE`, `GONE`, `FIRST` written with `|=`) | the marks written by `reflag` under Q in the same byte | **no (R3)** |
| `thread.mlx` `Brief.wakesAlone` (inside `takeOut`, `block`) | `deadline`, `waiting` | written by the waiter before its last step; zeroed by `become` | yes under Q, as `alone` is |
| `scheduler.mlx` `processorOf` (G; `suspendThread`, `setAffinity`), `anyTold`, `endThreads` with F3's fix, `leaveEnded` | `current.at(id).on` and `.thread` | the waiting processor's entry, still `on` its thread after the thread was marked asleep and taken by another processor | **no (R5)** |
| `scheduler.mlx` `threadTime`, `cpuTimeOf` (G) | `startedAt` and `current.thread` of each processor, the record's `cpuTime` | a turn charged and not yet added | yes: a report; `charge` comes before the last step (part (1), finding 7) |
| `scheduler.mlx` `nearestDeadline` -> `Threads.soonest` (`switchFrom`'s `smp.cover`, the idle loop's `smp.arm`, `noteQuiet`) | `timed`, `heap[0]`, its deadline | the top mid-sift: a later deadline than the soonest | a timer set late, to the tick at worst (10 ms): **a note (R7)** |
| `scheduler.mlx` `tableWords` (`system_info`) | `worded`, the counts | lost updates of `worded` | **no (L3)** |
| step 18's `place` (B) | the `waited` of the threads in the bucket | `waits` lost-updated: two waits with one number, or a later wait with a lower one | **no (L3)** |
| `scheduler.mlx` `describeThread`, `thread_get`, `thread_list` (G) | state, flags, `outcome`, `waitingFor`, `lenders`, the registers | a half-written record | yes: reports, nothing decided on them |
| `native/threads.mlx` `waitWord` (fast path) via `eventFor`, `toTell` | `sentCount`, the process's events and signals (G's) | an event queued meanwhile | yes, with R1: the sender's compare-exchange catches what the look misses |
| `trap.mlx` `brix_trap`, `handle` (`systemCalls += 1`), `switchFrom` (`switches += 1`), step 26's `holds` | counts | plain adds from the fast path and from G at once | **a note (R8)** |

**R1 (breaks the guarantee: a lost event, a lost end; the plan's text
corrected).** The model's winners decide by compare-exchange alone
(part (1)); the code gates the decision on what the waiter writes
*after* it arms. `sendThread` and `tell` decide only when the thread's
brief says `blocked` and `memory`, `decide` returns false while
`wordKey` is 0, and step 18's `alert` looks at the state first. Off G
the waiter arms (`none`), looks for an event (none yet), and only then
enqueues itself (`wordKey`) and marks itself asleep under Q (`state`).
An event queued in between: the sender reads `state == running`, or
`decide` reads `wordKey == 0`, and decides nothing; the waiter, which
looked before the event came, sleeps over it (RT 1.3's promise, the
critic's `killjoin.mlx`). The same for `disown`'s owner_gone. And the
"look again" winner of part (2) reads the bucket from the record: a
record whose key is written at the enqueue names none while the waiter
still holds the bucket between its arm and its enqueue. Fix in RT's
terms: **the armed `outcome` is the only test of "waits on a word"**:
every winner tries its compare-exchange whatever the brief says, and a
thread that waits on no word has an `outcome` that is not `none` (an
idle value of its own; today `NONE` means both idle and armed, and
`endThread` and the restarted call write `NONE` for idle). The waiter
writes its word's key and address into its record under the bucket's
lock *before* it arms; a winner that took the bucket's lock and finds
the thread neither there nor named elsewhere by the record (it found
the word different and answered) has nothing to take out. A waiter
that disarms clears the key under the bucket.

**R2 (breaks the guarantee; the plan's text holds it for the deadline,
not for `canGo`).** `canGo` settles a word wait by a plain store
(`settle`: `outcome = ...`) after it read `NONE`, for an event queued
without `send` and for a deadline; and `expire` readies every thread at
the heap's top whatever `canGo` found. Off G a fast-path wake decides
between the read and the store: the outcome is overwritten (a wake
answered `timed_out`: the wake is lost to the `Lock`'s other waiters),
and the thread, made ready by the wake, is made ready again by
`expire` (appended to the queue twice: the line's links broken). Fix:
`settle` is the compare-exchange, and a pass readies a thread only when
its own compare-exchange decided it (part (1)'s finding 3 is that for
the deadline; this extends it to `canGo`'s event branch and to
`expire`'s `readied`).

**R3 (breaks the guarantee: a lost mark; the plan's text corrected).**
A brief's `flags` byte holds the marks Q keeps (`HELD`, `PAUSED`,
`PINNED`, `SUSPENDED`, through `reflag`) and those G keeps (`GONE`,
`REMOTE`, `FIRST`, written with `|=` in `endThreads`, `endOthers`,
`left`). A read-modify-write of the byte under G alone races with
`reflag` under Q on the fast path (a taker's `goesOn` -> `unmark(HELD)`):
one of the two writes is lost. A lost `REMOTE` leaves `p.leaving`
counted for good (the process lingers; `process_replace`'s caller
waits for good); a lost `HELD` clear keeps a thread passed over until
another look; a `SUSPENDED` lost runs a suspended thread. Fix: every
write of a brief's flags is made under Q (G, then Q: in order), or the
two kinds of marks are given a byte each.

**R4 (gap; the plan's text corrected).** `Threads.check`, the audit
`system_info` reports (and `tools/check_brix_passes.sh`'s tests read),
walks every bucket, the heap and the queue under G alone, and checks
counts against them (`worded` against the threads linked, `running`,
`alone`, `marked`, the heap's order). Off G it reads lists that a fast
path changes, and reports a table broken that is not, or follows a link
of a thread unlinked meanwhile. Fix: the audit takes, under G, every
bucket's lock in the order of their addresses, then H, then Q (the
order allows holding all of them; it is made once a second at most,
`AUDIT_EVERY`), and so sees one state.

**R5 (breaks the guarantee: a slot freed under a running thread; the
plan's text corrected).** Part (1)'s finding 7 puts the waiting
processor's last writes to the record before its last step under Q.
Its `current` entry is not among them: today `switchFrom` clears `on`
in `leaveEnded`, after `charge`, in the next round of its loop, so
off G it is cleared after the thread was marked asleep. Between, a
winner queues the thread and processor B takes and runs it
(`current.at(B).on`); processor A is still `on` the same slot. With
F3's fix the kill asks `on`: it finds A or B, marks the thread
`REMOTE` and counts it in `leaving` once; then A's `leaveEnded` finds
its entry `on`, the thread ended and `REMOTE`, and frees the slot
(`left`, `release`) while B runs the thread, whose registers B then
saves into a slot that `thread_create` can give out; and `processorOf`
(`suspendThread`, `setAffinity`) can return A and send the notice and
the interrupt to a processor that is not on the thread. Fix in RT's
terms: the waiting processor's `on` is cleared, with `charge` and the
other writes of finding 7, before the step under Q that marks the
thread asleep (when that step finds `readied` it sets it again and runs
the thread on); `leaveEnded` then never looks at that thread.
(Corrected by the follow-up, `r5_on.mlx`: cleared by a store *before*
that step, `on` leaves a moment in which the kill finds no processor on
a thread that is not asleep yet and frees its slot under the step; `on`
is cleared *in* that step's hold of Q, and stays set when the step finds
`readied`. See "The follow-up" below.) This is
also what step 27's sentence "a thread made ready is not taken from the
ready queue while its old processor is still on it" comes to: with `on`
cleared before the thread can be queued, no taker can meet it. F8 (b)'s
two orders stand; the kill's mark and its read of `on` are made under
Q, and the switch's read of the mark comes after its Q step (a lock's
take is the locked instruction F8 asks for).

**R6 (gap; the plan's text corrected).** The passes (`scan`,
`runnableBeyond`, `noteQuiet`, `pinnedWaits`, `kickPinned`, `preempt`'s
look) stay under G, and read the queue and its counts that the fast
path now writes under Q. A walk that follows `next` of a thread a
processor took meanwhile ends early (a pinned thread not kicked, a
marked one not found); a read of `alone`, `running` and the queue's
count between two writes of a fast-path waiter (`running` down, `alone`
up) can find all three 0 on processor 0, which then says "every process
waits for another" and starts the first process over. Fix: every
pass's look at the queue and these counts is made under Q (G, then Q),
and a pass that readies lets Q go first (L2).

**R7 (note).** `Threads.soonest`, read without H by `smp.cover`, the
idle loop's `smp.arm` and `noteQuiet`, can meet the heap mid-sift and
give a later deadline than the soonest: an idle processor's timer set
late, and the wait ended at the next tick (10 ms) instead of at its
deadline. Not a hang; read under H it is exact (one load of the top's
slot and its deadline).

**R8 (note).** If the fast path counts its calls into
`counters.systemCalls` (`brix_trap`'s `handle` does today, under G) or
its switches into `switches`, the plain adds race with G's. The count
is a part of the polled list's change stamp (`rouse`: `systemCalls +%
wait.moved()`): a lost add can put the stamp back to the value of the
last walk and leave a pollable change unwalked until the stale walk
(`STALE`, two ticks). Step 26's `holds` and `heldCycles` by kind are
taken under G and are not affected; the kind `WORD` counts only the
word calls that went the old way. Fix: the fast path counts per
processor, or not into these.

**L3 (breaks the audit and the wake order; the plan's text
corrected).** `Threads.worded` (`enqueue`, `dequeue`) and step 18's
`Threads.waits` (`enqueue`: a wait's `waited`, its place among those of
its rank) are single words written under whichever bucket's lock the
call holds: 256 locks, one word. Lost updates make `worded` drift
(`system_info`'s count, and the audit's check against the threads
linked: R4 then reports a broken table), and can make `waits` go back:
a wait that begins later gets a lower `waited` than one that began
earlier in the same bucket, and is woken before it (RT 1.3's "the
longest waiting first"). Fix: both are a locked add (one locked
instruction a wait, on a line of its own), or `worded` is a count per
bucket summed by its reader.

### What the review found sound

- The order holds for every path of step 27's design as corrected by
  parts (1) to (5), but L1, L2 and L4, which are fixed as said.
- The big lock is never asked for with a bucket, the heap or the queue
  held: the old way lets its bucket go first (part (3)), a fault in the
  window cannot come (part (3), `BY_FRAME`), and the passes, the
  events and the ends take G first.
- Two buckets are only ever held by `memory_move`, by address; every
  other path holds one at a time, with L1's fix.
- The heap is let go before a bucket (part (1), finding 3), and the
  queue is the last lock of every path.
- `thread_alert`, the alertable calls, owner waits and `shared` stay
  under G; with them `lend`, `relend`, `inherit`, `disown` and `leave`,
  whose lists (`owner`, `lenders`) only G writes. A lender's record is
  written by `leave` without the lender's bucket: right, because a
  lender waits in a bucket with an owner wait, whose calls all hold G.
- No flush answer is waited for by a holder of a bucket or the queue
  without the waited-for processor answering in its spin (part (3)).

## The follow-up: R1, R5, L1, F7 and the cases left open

The review above reasoned R1, R5 and L1 from the code, and F7 was in no
model of its own (part (1) has finding 7, one of F7's two ways out). The
follow-up (a third agent, 2026-12-22) gives each a host model in the style
of `part4_end.mlx` (actors, every interleaving, a fingerprint a state,
each rule run as proposed and taken away), and models the cases part
(1)'s and part (2)'s bounds list as not covered: an alert racing a wake
that ends the same alertable wait, a suspend that lands on a thread on its
way to sleep, and chains of re-places across several buckets. Five models
under `probes/g4/`, run by the same `run.sh` (eleven models now; all
eleven pass on 2026-12-22, in about twelve seconds together with the
builds). Each new model exits 13 when every run found what it must. Each
"found nothing" run has the same actors and steps as the variants beside
it that fail, so it goes through the interleavings that break them.

Step 18 was read as it stands in the threads-kernel worktree (its HEAD
8048aecd4, step 18 still uncommitted there): `thread.mlx`'s `place`,
`unplace`, `dequeue`, `move`, `lend`, `unlend`, `relend`, `inherit`,
`leave`, `waiter`; `scheduler.mlx`'s `endThreads`, `left`, `leaveEnded`,
`settle`, `readied`, `decide`, `disown`, `wordWait`, `wordWake`, `wake`,
`wordHand`, `wordRequeue`, `alert`, `sendThread`, `tell`, `processorOf`,
`suspendThread`, `suspend`, `expire`, `poll`, `switchFrom`;
`native/threads.mlx`'s `waitWord`, `wakeWord`, `requeueWord`, `alerted`
and thread_set's suspend. Where a finding depends on that shape, it says
so.

### F7: `f7_take.mlx`

A waiting processor A (the bucket's hold, then its steps in the order a
run gives), a wake K, another processor B that takes the thread from the
queue and loads its registers. A's steps: the registers saved, `inCall`
and the restart, the charge of its turn, `on` cleared, the step under the
queue's lock that marks the thread asleep (or finds `readied` and runs it
on), and in way (b) its own take of the next thread. Checked: no processor
runs the thread from registers not saved; A writes nothing into the record
once B runs it; at the end nothing is asleep with its wait decided, left
in the queue, or `readied`.

| run | states | found |
|---|---|---|
| (a) every write before the mark, `on` cleared in its hold (part (1)'s finding 7) | 34 | nothing |
| (b) the writes after the mark; `on` cleared under the queue's lock after the last one; the taker waits while a processor is `on` the thread | 46 | nothing |
| `switch_late`: step 18's order (`suspend`: registers, `block`, `inCall`; `switchFrom`: `charge`, `leaveEnded`'s `on`), the taker does not wait | 27 | A writes the record while B runs it |
| `save_late`: the registers saved after the mark (F7 as a switch of the fast path would do it) | 19 | B runs the thread from registers not saved |
| `on_early`: (b), `on` cleared before the last writes | 23 | A writes the record while B runs it |
| `no_wait`: (b)'s order, the taker does not wait | 35 | A writes the record while B runs it |
| (b), the taker passes over a thread a processor is `on` (and goes back to its idle loop), `on` cleared under the queue's lock before A's own take (added by the check) | 52 | nothing |
| the same, `on` cleared by a plain store before A's take (added by the check) | 52 | nothing |
| `take_first`: the same, `on` cleared after A's take of its next thread (added by the check) | 25 | the thread left in the queue, nobody to take it |
| a yield (the thread gives way ready, queued by A itself): every write, and `on`, before or in the hold that queues it (added by the check) | 30 | nothing |
| `yield_late`: step 18's order for a yield (`suspend`: registers, `become(ready)`; `switchFrom`: `charge`, `leaveEnded`'s `on`), the taker does not wait (added by the check) | 34 | A writes the record (the charge) while B runs it |

Both ways out stand. Way (b) needs rules the plan's sentence did not
say: `on` is cleared after the processor's last write to the record and
before its own take of its next thread under the queue's lock (where it
takes the thread itself when it finds it queued), and the taker reads it
in its hold of that lock. (As first written here the rule was "cleared
under the queue's lock"; the check found that the model's two clears, in
a hold of the lock and by a plain store, were one step, and that its
taker waited for `on` where the plan's taker passes over. With a taker
that passes over, both clears find nothing in this sequentially
consistent model, and what is needed is the order: cleared after the
take, `take_first` leaves the thread in the queue. On x86 a plain store
after the last write keeps that order; the compiler must too: a release
store.) The model's taker goes idle for good once it passed over; a
later look at the queue (a tick, another wake) would find the thread,
so what `take_first` costs is latency until then, not the thread. Step
18's shape: `suspend` saves the registers before `block`, so F7's case of
registers not saved is not in step 18's order; `inCall`, the charge and
`on` come after it (`switch_late`). Safe under the big lock; for step 27
the plan has (a) as its rule (finding 7), and (b) as the alternative.
Bound: one wait, one wake, one other processor (waiting for `on`, or
passing over).

### R5: `r5_on.mlx`

A waiting processor A, a wake K, a processor B that takes the thread,
runs it and leaves it (as F8 orders: the registers saved, `on` cleared
and the ended mark read under the queue's lock, then the old way), and
the kill X under the big lock: the thread out of its bucket under the
bucket's lock (its wait decided by the end), then under the queue's lock
marked ended, out of the queue, `on` of every processor read; one on, the
slot left to it (REMOTE); none, freed at once. A processor that leaves an
ended thread frees a slot left to it, the old way, once. Checked: nothing
reads or writes the thread's record or brief once its slot was freed (the
slot may be another thread's by then); the slot is freed once; at the end
it is freed. (The model's header also named "W not asleep with
its wait decided" at the end; `ended` did not test it, and with a kill
in every run W always ends, so the question does not arise in this
model: part (1) has it. The check corrected the header.) (The model's header also named "W not asleep with its wait
decided"; `ended` did not test it, and with a kill in every run W always
ends, so the question does not arise here: part (1) has it. The check
corrected the header.)

| run | states | found |
|---|---|---|
| `on` cleared in the hold of the step that marks the thread asleep; the wake's queue step checks the thread is still the one it decided | 206 | nothing |
| `on` cleared in that hold; the wake keeps the bucket's lock across its queue step | 193 | nothing |
| `on_before`: `on` cleared by a store just before that step, set again when it finds `readied` (the review's R5 text as it was) | 78 | the step reads a freed slot |
| `on_after`: `on` cleared by `leaveEnded` after the switch (today's `switchFrom`) | 70 | B writes a freed slot (A freed it while B ran the thread) |
| `wake_blind`: the wake readies the slot it decided without a check | 36 | the wake's queue step on a freed slot |
| `kill_early`: the kill reads `on` before its hold of the queue's lock | 21 | the slot never freed |

Findings:

- **R5 is confirmed** (`on_after`: the interleaving of the review, A's
  `leaveEnded` freeing the slot under B).
- **R5's fix as the review wrote it is wrong** (`on_before`): cleared by
  a store just before the step, `on` leaves a moment in which the thread
  is not asleep and no processor is on it. The kill comes there, finds
  nobody, and frees the slot; the step then reads the brief of a freed
  slot, and when it finds `readied` there (a new thread's, once the slot
  is given out again) runs it. And a suspend there gets no processor from
  `processorOf`, answers that the thread stopped, and the step then finds
  `readied` and runs it on (`open_cases.mlx`, `ON_BEFORE`, below). The
  rule: `on` is cleared in the same hold of the queue's lock that marks the
  thread asleep, and stays set when that hold finds `readied`. Step 27's
  text is corrected.
- **New: a fast-path winner against the kill** (`wake_blind`). A wake
  decides under the bucket's lock and makes the thread ready under the
  queue's lock; in between the kill takes the thread out of its bucket
  (it is out already), finds it asleep and nobody on it, and frees the
  slot; the wake's queue step then readies a freed slot, which can be
  another thread's by then. Under the big lock today `decide`, `settle`
  and `readied` are one hold. The rule: the queue step of a winner that
  holds no big lock (a wake, a hand-over, a move's wake) checks under the
  queue's lock that the slot still holds the thread it decided (its id)
  and that it has not ended, or the winner keeps the bucket's lock until
  its queue step is done (bucket, then queue: in order; the kill's take
  of the thread from its bucket then waits for it). The winners under the
  big lock (the deadline pass, an event, an end) cannot meet the kill.
- `kill_early` is F8 (b) from the kill's side: the kill's read of `on` is
  made in its hold of the queue's lock (as the review said; the model has
  it).

Bound: one wait, one wake, one other processor, one kill. Step 18's
shape: none of this changes with step 18 (`leaveEnded`, `endThreads`,
`decide` -> `readied` are step 12's); it is a rule for step 27.

### R1: `r1_event.mlx`

A waiter W on the fast path, an event's sender E (`sendThread`, under the
big lock), and in one run a wake K. W: the bucket's lock, the key into the
record (in some runs), armed, the look for an event (there: it disarms by
compare-exchange and answers interrupted, or, when another decided first,
goes to its last step), the word compared, into the bucket (the key
written there in some runs), the bucket let go, its last step under the
queue's lock. E: the event posted, the decision behind the run's gates,
the bucket read from the record (none: nothing to take out), under its
lock the thread out when it is there, the queue. Checked: at the end W is
not asleep over the pending event; a decision lands only on an armed wait;
W never runs while still in its bucket; no `readied` left.

| run | states | found |
|---|---|---|
| as proposed (no gate, an idle value apart from `none`, the key before the arm), an event | 45 | nothing |
| the same, an event and a wake | 145 | nothing |
| the code's shape: the brief's gate, `decide`'s `wordKey` gate, `none` idle, the key at the enqueue | 18 | asleep for ever over the event |
| `GATE_BRIEF` alone (the sender decides only for a brief that says blocked) | 18 | asleep for ever over the event |
| `GATE_KEY` alone (`decide` refuses while `wordKey` is 0, written at the enqueue) | 28 | asleep for ever over the event |
| `NONE_IDLE` alone | 31 | a wait decided that was not armed: W found the event and answered by itself, then the sender's compare-exchange met the idle `none` |
| `KEY_LATE` alone (no gate; the key written at the enqueue) | 30 | W runs while still in its bucket: the sender decided, found no key and took nothing out, W enqueued itself |

**R1 is confirmed, and each of its three parts is needed**: either gate
alone loses the event; with `none` idle a sender decides a wait that is
over (the outcome is then left for the thread's next wait); with the key
written at the enqueue the "look again" finds nothing and a decided thread
stays in its bucket. Step 27's text has the three; it now says they are
modelled. A wake that comes later ends a wait slept over an event and the
event is given then (late, not lost), which is why the faults are run
without one. Step 18's shape: the brief's gate (`sendThread`, `tell`) and
`decide`'s `wordKey` gate are step 12's, as merged; step 18 adds the same
gate to `alert`, which stays under the big lock with the alertable waits
(part (1)'s finding 8), so the gate in `alert` is safe as long as the
alertable waits go the old way. Bound: one wait, one event, one wake. An
end (`endThread`, `disown`'s owner_gone) and `tell` have the sender's
shape.

### L1 and the chains: `l1_relend.mlx`

X waits with the flag `owner` in bucket A and lends to H1; H1 waits in B1
(a plain wait, or with CHAIN 2 an owner wait that lends to H2 in B2); J
(rank 2) waits in the last holder's bucket, behind the holders while they
are lent X's rank 3. The winner (under the big lock) wakes X, then
re-places each holder along the chain, each under its bucket's lock (the
bucket read from the record, its lock, the holder looked for again, its
`lent` written, out and in). A `memory_move` (without the big lock; both
buckets by address; a bucket with an owner wait sends it the old way)
moves J, or the holder itself, to a word in A; in some runs a wake of the
holder's word. Checked: no deadlock; at the end every thread in the bucket
its record names, once, each list in the order of the ranks, each holder's
`lent` its lenders' best.

| run | states | found |
|---|---|---|
| chain 1, B1 below A, LET_GO (A let go before the first re-place) | 70 | nothing |
| chain 1, B1 below A, BY_ADDRESS (A kept only for a re-place in a bucket above it) | 62 | nothing |
| chain 1, B1 below A, HELD (A kept across: step 18's shape) | 21 | a deadlock |
| chain 1, B1 above A, HELD | 49 | nothing |
| chain 1, LET_GO, the move takes the holder to A, a wake of its word | 244 | nothing |
| chain 1, BY_ADDRESS, the same | 217 | nothing |
| `NO_LOOK`: chain 1, LET_GO, the holder not looked for again, the move takes it to A | 31 | a bucket's list broken |
| chain 2, B2 below B1 below A, LET_GO | 94 | nothing |
| chain 2, the same, BY_ADDRESS | 86 | nothing |
| chain 2, the same, HELD | 24 | a deadlock |
| chain 2, LET_GO, the move takes the last holder to A, a wake of its word | 310 | nothing |
| chain 2, A below B1 below B2, HELD | 185 | nothing |
| chain 1, B1 above A, BY_ADDRESS (A kept across the re-place; added by the check) | 49 | nothing |
| the same, the move takes the holder to A, a wake of its word (added by the check) | 168 | nothing |
| chain 2, B2 below A below B1, BY_ADDRESS (A kept for B1, let go before B2; added by the check), a wake | 219 | nothing |
| chain 2, the same addresses, HELD (added by the check) | 24 | a deadlock |
| chain 2, the same, BY_ADDRESS, the move takes the last holder to A, a wake (added by the check) | 253 | nothing |
| chain 2, the same, BY_ADDRESS, the move takes J from B2 to B1 (added by the check) | 65 | nothing |
| chain 2, LET_GO, the move takes J from B2 to B1 (added by the check) | 70 | nothing |

**L1 is confirmed**: the winner holds A and spins for the holder's
bucket, the move holds that bucket (its address is lower) and spins for
A. It depends on the addresses (HELD with every bucket of the chain above
A finds nothing; with one of them below A, as B2 in the mixed chain, it
deadlocks), so a test would meet it only by chance. Two orders avoid
it: the review's (A let go before the re-place, one bucket at a time), and
the lock order's own (A kept only while the next bucket's address is
above it, else let go first). (As first run, BY_ADDRESS was only run
with every holder's bucket below A, where it lets A go before its first
re-place and is LET_GO; the check added the runs where it keeps A.) The
review's is simpler and is the one step
27 has; the model shows the other is sound too, for the owner. Chains of
two re-places, one bucket at a time, find nothing, also when the move
takes a holder to another bucket meanwhile (the look again follows it);
the re-place without the look again breaks a list (part (2)'s finding 1,
for `relend`). Step 18's shape: `dequeue` -> `unlend` -> `relend`, and
`inherit` -> `unlend`, are step 18's; step 12's `dequeue` lends nothing.
Bound: one wake of a lender, one move, one other wake; chains of one and
two; a rank that rises is not run (`lend` comes after the lender's own
bucket is let go, finding 2 of part (2), so a rise is a re-place with no
bucket held, as here).

### The cases left open: `open_cases.mlx`

**ALERT_WAKE.** A thread T announces a wait (ticket 1) and makes the
alertable call the old way (under the big lock, one hold); woken, it waits
again with the same ticket; ended interrupted, it ends the announced wait.
A wake K without the big lock (compare-exchange under the bucket's lock,
then the queue), and the alert A under the big lock (the ticket and
`outcome` read, then the flags, then the decision; lost, the alert kept).
Checked: an alert sent while the word held its ticket ends the announced
wait; no wait decided twice.

| run | states | found |
|---|---|---|
| as proposed | 80 | nothing |
| `DROP_ON_LOSS`: an alert whose decision lost keeps nothing | 22 | T sleeps on in its second wait, the alert lost |
| `ALERT_PLAIN`: the alert's decision a look, then a store (step 18's `alert` calls `decide`: `outcome != NONE`, then `settle`'s plain store) | 56 | decided twice: the wake decided between the look and the store, and the thread is queued twice |

As proposed nothing: when the wake wins, the alert is kept and ends the
next wait under the same ticket. Step 18 keeps an alert whose `decide`
fails (it falls through to `alertWord`), which is right; but its `decide`
is a look and a store, right under the big lock only. The plan's rule
that every winner decides by one compare-exchange covers it (`decide` is
the one function every winner calls); step 27's text names `alert` now.

**SUSPEND_WAY.** A thread W that armed and is in its bucket, its
processor A still on it; A's last step (`readied`: W runs on, then enters
the kernel again and gives way if suspended; else asleep, `on` cleared in
that hold); a wake K; thread_set's suspend C under the big lock (under
the queue's lock the mark and the state read; running: `processorOf`, and
the call made again while a processor is on it, three times at most;
else the suspend answers that W stopped; then the resume); a processor B
that takes W from the queue. Checked: W runs no user code after the
suspend answered and before the resume; at the end no `readied` left, W
not ready and unmarked outside the queue, not asleep with its wait decided.

| run | states | found |
|---|---|---|
| as proposed | 260 | nothing |
| `STATE_FIRST`: the suspend reads the state before it marks | 14 | W runs after the suspend answered that it stopped |
| `ON_BEFORE`: A's `on` cleared just before its last step (R5's text as it was) | 132 | the same: `processorOf` finds nobody while W is on its way, the suspend answers, the last step finds `readied` and W runs on |

As proposed nothing: a thread on its way to sleep counts as running, the
suspend asks again, and the thread either sleeps (then it is stopped) or
runs on and gives way at its next entry, as a running thread does today.
Step 18's `suspendThread` marks, then reads the state, then asks
`processorOf`: that order holds with the mark under the queue's lock and
`on` cleared in the hold that marks the thread asleep; `ON_BEFORE` is a
second reason for the R5 correction above.

**Chains** of re-places across several buckets: in `l1_relend.mlx` above.

### What the follow-up changed in the plan

In step 27's text (SMART-THREADS.md), "What G4's review of the lock order
adds to part (2)":

- `on` is cleared in the hold of the queue's lock that marks the thread
  asleep, not by a store before it (the R5 bullet; `r5_on.mlx`
  `on_before`, `open_cases.mlx` `ON_BEFORE`);
- F7's alternative (b) states its rules (cleared after the last write
  and before the old processor's own take of its next thread; the taker
  reads it in its hold of the queue's lock; corrected by the check, below,
  from "cleared under the queue's lock"), and (a) is named as the rule
  (`f7_take.mlx`);
- new: the queue step of a winner without the big lock checks the slot
  still holds the thread it decided, or the winner keeps the bucket's
  lock until it is done (`r5_on.mlx` `wake_blind`);
- the L1 bullet names the second order that avoids the deadlock (by
  address) and that chains go one bucket at a time with the look again
  (`l1_relend.mlx`);
- the R1 bullet says its three parts are each needed (`r1_event.mlx`);
- the alert's decision is a compare-exchange too (`open_cases.mlx`
  `ALERT_PLAIN`).

### The check of the follow-up

An independent adversarial check (2026-12-22) read the five models'
schedulers and steps against the text above, step 27's text and step 18
as it stands in threads-kernel (still uncommitted over 8048aecd4), reran
all eleven, and changed:

- **F7, way (b): the rule was overstated, and the model's taker was not
  the plan's.** The model had two ways of clearing `on` (OFF, a plain
  store, and OFFQ, under the queue's lock) that were the same step in a
  sequentially consistent model, so no run could show the lock to be
  needed; and its taker waited for `on` where step 27's text has one that
  passes over. Added: a taker that passes over and goes back to its idle
  loop; with it `on` cleared under the lock or by a plain store before
  the old processor's own take finds nothing, and `take_first` (cleared
  after that take) leaves the thread in the queue. The rule is the order
  (after the last write, before the own take; a release store), and
  step 27's text says so now. Fixed too: A's take ended A's steps, so no
  order could put a step after it.
- **F7 has a second door: a thread that gives way ready.** Step 27 (2)
  takes `thread_yield` and the switch a yield makes off the big lock, and
  the fast path's switch takes threads from the ready queue without it,
  also a thread a slice's end made ready. `suspend` makes a yielding
  thread ready (`become`, the queue) before `switchFrom` charges its
  turn into the record (`userCycles`, `cpuTime`) and `leaveEnded` clears
  `on`: off the lock another processor takes and runs it in between, and
  two charges of one record race. Rule (a) as worded covered only the
  step that marks a thread asleep. Added: `yield_late` (caught) and the
  yield with every write before or in its queue step (nothing); step
  27's text has the rule for a thread that gives way ready now.
- **L1: BY_ADDRESS was never run where it differs from LET_GO.** Every
  BY_ADDRESS run had all holders' buckets below A, where it lets A go
  before the first re-place. Added: runs where it keeps A (chain 1 with
  B1 above A; chain 2 with B1 above A and B2 below, where it keeps A for
  B1 and lets it go before B2), HELD at those addresses (a deadlock: the
  condition is a bucket of the chain below A, not the first holder's),
  and moves between B2 and B1. All as expected; step 27's L1 sentence is
  worded for chains.
- **R5: a property named and not checked.** The header listed "W not
  asleep with its wait decided" at the end; `ended` did not test it, and
  since the kill comes in every run it cannot arise (W always ends).
  The header says so now; part (1) has the question.
- What stands after the check: the R5 correction and the new rule for a
  winner without the big lock (the faults fail for the stated reasons;
  the traces were read step by step); R1's three parts; L1 and its
  chains; ALERT_WAKE (the alert's decision a compare-exchange, the lost
  alert kept) and SUSPEND_WAY. Each model's explorer is the shared one
  (every actor's step tried at every state, all states kept by
  fingerprint, violations at the step that makes them and at the ends);
  no run is cut at the depth bound.
- Where a finding leans on step 18's shape it says so above, and the
  check found the code as described: `suspend` saves the registers and
  writes the restart before `block`, `inCall` after it, `switchFrom`'s
  `charge` and `leaveEnded` after that; `decide` is a look at
  `outcome` and `settle`'s store; `alert` gates on `blocked` and keeps a
  lost alert in `alertWord`; `suspendThread` marks, reads the state,
  then asks `processorOf`; `dequeue` -> `unlend` -> `relend` and
  `inherit` -> `unlend` re-place holders, with no bucket locks (all under
  the big lock). Step 18 changes none of the conclusions while it stays
  under the big lock.
- Not covered still: a model is sequentially consistent (the store
  orders the text names are argued, not modelled); one wait, one wake,
  one kill or suspend each; F7 was modelled beside part (1), not inside
  it.

## What the build of part (2) found beside the models

Step 27's part (2) and the idle loop of part (4) are built (2026-12-30,
SMART-THREADS.md, the two "As built" there; `tests/932_kernel_word_calls_runtime.mlx`
runs the kernel's own code on eight host threads). Four things the models
and the review do not have:

- **A move's in-between.** The models move a thread from one bucket to
  the other in one step, and a winner without the bucket's lock reads the
  bucket from the record. The code wrote the record in two: in no bucket,
  then in the second. A winner that read in between took the thread for
  out of every bucket, made it ready and left it linked. The record's key
  now says "none" only where a wait has left its bucket for good
  (`thread.mlx`, `unhook`).
- **A change that asks nobody.** The models of part (4) have a flush that
  reads the loaded set after its marks. Without tags a change reads the
  set *before* it clears an entry, to learn whether it may free at once,
  and a switch without the lock can come into the set in between. Such a
  space is barred to switches until the lock is let go (`memory.bar`; the
  bar and the set are a store and a load on each side with a locked
  instruction between).
- **A thread before it is made.** A slot given out was in the ready queue
  at once, its registers written after; only the big lock kept it from
  being run. It joins the queue at the end of the entry that made it
  (`Threads.admit`).
- **A deadline at an idle processor.** Part (5)'s loop takes a thread and
  goes. The processor whose timer was set for the soonest deadline may be
  the one that is woken for a thread: it has to see to a deadline that
  has come first, or nobody does before a slice ends
  (`Scheduler.deadlineCame`).

## The rules in the code

Every finding above against the kernel as built (`projects/brix/kernel`;
the lines are those of 2026-12-30, all of step 27's parts together). G is the kernel's one lock, B a
bucket's, H the heap's, Q the ready queue's, as above.

| Rule | Where it holds |
|---|---|
| F1, BY_FRAME, NO_WINDOW | `words.mlx:127` `reach`: the word is read and written through the frame the walk found, which `waitWord` (137), `wakeWord` (209) and `requeueWord` (233) use after they have the bucket's lock; no lock is asked for between the walk and the last access. The way with G prepares the page first, and a page table goes only with its space (`memory.mlx:1573` `destroy`) |
| F2, WORD_FIRST | `scheduler.mlx:970` `handHeld`, `:1096` `wordHand`: the word, then `Threads.end` |
| F3, END_BY_SET, BY_ON | `scheduler.mlx:604` `endOne` (by `on`), `:625` `left`, `:648` `leaveEnded`, `:677` `settle` (by the loaded set), `:710` `terminate` (`lingers` is written, a full fence, then `settle` reads the set); a leaver's side: `:2888` `loadSpace`, `:2904` `leaveSpace` (out of the set by a locked instruction, then `:699` `owesEnd` reads `lingers`), `:2911` `settleOwed` with G, called by `trap.mlx:246` `finishWord` and `scheduler.mlx:2932` `switchFrom`; `process.mlx:622` `awaitLeft` where a process goes on in another space |
| F4, IDLE_FIRST, ATOMIC_HALT, LOCKED_SETS | `scheduler.mlx:2932` `switchFrom`, `:3064` `idles`, `idlers.mlx:39` to `:95`; the halt is `sti; hlt` (`cpu.mlx`, `Cpu.wait`) |
| F5, PASS_ON | `scheduler.mlx:2405` `wakeFor` where a thread was taken without G, `:2381` `kickIdle` on the way out of G; `changeEnded` where a change is over that held a queued thread |
| F6 | an answer drops what it was told of the space it has loaded and marks no other tag: `flushes.mlx:118` `forget` |
| F7, R5 | `thread.mlx:1201` `sleep`, `:1095` `yields` (called by `scheduler.mlx:2818` `exchange`): `on` goes in the hold of Q, after the last write to the record |
| F8 (a), LEAVE_LAST | `memory.mlx:902` `swap`, the one function that writes CR3 with another space: the caller is in the new set (`:828` `activate`, `:846` `load`), CR3 (908 or `loadTables`), then out of the old set (917) |
| ENTRY_FIRST | `smp.mlx:1723` `noteFlush` is called with the entries written (`process.mlx:714` `note`, from `endChange`, `narrowed` and the breaks), and begins with a full fence (1728) |
| MARK_HOLDERS | `memory.mlx:997` `mark` goes through the holders (`HOLDERS`), whom `loadTables` enters (940) and nobody leaves |
| MARK_THEN_SET | `smp.mlx:1729` marks, `:1730` reads the set; `mark`'s last step is a locked instruction (`memory.mlx:1025`) |
| MARK_EVERY | `process.mlx:616` `reaches`: a change is noted, and so marked, wherever a tag may hold the space (`memory.mlx:976` `kept`), with an empty set too |
| SET_THEN_MARK | `memory.mlx:836` and `:851` enter the set, `:953` takes the mark, both by locked instructions |
| NO_ANSWER_IN_LOAD | `memory.mlx:902` `swap`, `:930` `loadTables` call nothing that waits or answers, with the interrupts off; the answer goes by `active` (`flushes.mlx:118`), written after CR3 (912) |
| SERIAL_KEYS | `memory.mlx:795` `create` gives the number (799), never one twice; a slot (`:942`) and `active` name a space by it alone |
| WAIT | `process.mlx:631` `reap` and `:657` `complete` let a frame go only where `smp.mlx:1754` `flushed` says that every processor asked has answered |
| SPIN_ANSWERS | `spin.mlx:29` `wait`; `smp.mlx:463` `take` (493 in the loop, 525 once it has G), `:1629` `holdHere`, `:1816` `waitFlush`; `process.mlx:622` `awaitLeft`; `scheduler.mlx:3064` `idles` (3071) |
| NO_WINDOW_ANSWER, BY_FRAME | `words.mlx:127` `reach` comes after the bucket's lock and before the last access; what is between asks for no lock |
| OLD_WAY_LETS_GO | `words.mlx`: every way to `Way.OLD` leaves the bucket first |
| F8 (b), KILL_ORDER, SWITCH_ORDER | `thread.mlx:1113` `finish` marks and reads `on` in one hold of Q; `scheduler.mlx:699` `owesEnd` is read after the switch's own hold of it |
| L1 | `thread.mlx:1583` `dequeue` unlinks alone; `:1688` `relend`, `:1717` `serve`, `:1750` `inherit` place a holder anew with no bucket held; `scheduler.mlx:1052` `wakeOwned`, `:1069` `firstOut`, `:1086` `outEnds` |
| L2 | `thread.mlx:1482` `due` lets H go before anything else is taken; `scheduler.mlx` `poll` reads the count and readies with no lock but G |
| L3 | `thread.mlx`: `waits` and `worded` are locked adds |
| L4 | `scheduler.mlx:945` `wakeHeld`, `:970` `handHeld`, `:1019` `requeueHeld` run under their caller's bucket |
| R1 | `thread.mlx:1173` `arm` writes the key, then `ARMED`; `:1195` `win` is the only test; `scheduler.mlx:1213` `sendThread` and `:1242` `tell` ask it before the brief |
| R2 | `thread.mlx:1482` `due`: the compare-exchange, then the place in the heap (it was the other way round: below); `scheduler.mlx` `canGo` is asked for no wait on a word |
| R3 | `thread.mlx:1335` `mark`, `:1343` `unmark`, `:1350` `note`, `:1942` `confine`: under Q |
| R4 | `thread.mlx:1972` `check` takes every B by index, then H, then Q |
| R6 | `scheduler.mlx:2287` `scan`, `:2331` `runnableBeyond`, `:2461` `noteQuiet`, `:2110` `kickPinned`: their walk is one hold of Q, which goes before one of them readies |
| R7 | `thread.mlx:1469` `soonest` under H |
| R8 | `counters.mlx` `Each`: a word a processor |

**The locks taken together**, on every path of the code: G then B, G then
H, G then Q; B then B by index (`takeBoth`); B then H (`timeWord`, and
`untime` in `wakeHeld` and `handHeld`); B then Q (`awaken`, `end`); H then
Q (`clear`, `check`); and with any of them held, or none, the lock of what
one processor is told to drop (`flushes.mlx:95` `holdAsked`), the last of
all: it is taken by the one that changes a space (`tell`, with G) and by an
answer, which is given in the waits for B, H and Q too. Under it a few
words are copied and nothing is waited for; two of them are never held at
once. Never G with a small lock held, and none twice.
Interrupts are off at each of them: the kernel runs with them off but in
`Cpu.wait`, which stands where no lock but G is held (`scheduler.mlx`'s
`idles`, `trap.mlx`, `shell.mlx`, `power.mlx`, `virtio.mlx`), and an
interrupt taken there (a tick, a wake, a flush, the drivers' of USB,
network, sound, disk and the card) finds none held by its own processor.
What can come while one is held is an NMI, which is noted without a lock, and a
fault of the kernel's own, which ends the system.

**All others still.** `holdOthers` is called with G and waits for the
others, each of which finishes its call on a word first; none waits with
a small lock for the one that calls. `stopAllBut` waits for no lock and
no longer than a fifth of a second: one that spins for a small lock of
the processor that stopped stands there with its interrupts off, and is
counted as not stopped. The report of a crash takes no lock. The power
goes off, and the machine starts again, by `stopOthers`, with G; the
system has no sleep.

**One processor.** The locks are always free as they are asked for, the
idle set has one member, and nobody sends an interrupt: `kickIdle` and
`wakeFor` find no other, the deadline's timer is this processor's own. No
flush is asked: a change finds no other processor in a set, and only the
marks remain, for the spaces the processor has left itself.

**What is freed with a list** (part (1)): a pipe (`pipe.mlx:192`), a
channel's two ends (`channel.mlx:251`), a socket (`net/sockets.mlx:178`),
a process (`scheduler.mlx:429`) and a thread (`thread.mlx:1934`) end their
list where the place becomes free (`ended`: whoever is in it goes and
makes the call again). A sound output and the boot archive's store are
never freed.

### Faults the review found, and their tests

- **A fault without the kernel's lock had no report.** The report asked
  for the lock's holder to let go, and a page fault in a call on a word or
  in the idle halt was taken for a program's. Every fault of the kernel's
  own ends in `trap.mlx`'s `stop` now, with or without G; the first
  processor reports, another's fault only stops it
  (`tests/934_kernel_crash_without_lock_runtime.mlx`).
- **An interrupt in the idle halt and a thread at the same moment.** The
  processor took the thread and went, and what the interrupt had changed
  (a key that means a signal, a polled wait) waited for the next slice's
  end (`tests/934_kernel_idle_interrupt_runtime.mlx`).
- **The deadline pass against the next wait** (R2, part (1)'s finding 3).
  The pass took a thread's place out of the heap and then decided its
  wait. A waker that had decided it first asks whether the thread is in
  the heap with a look that takes no lock: it saw none, readied the
  thread, and the thread's next wait was the one the pass ended, timed
  out long before its time. It decides first now
  (`tests/934_kernel_deadline_next_wait_runtime.mlx`: the real table by
  two host threads). The models take the look and the step after it for
  one.
- **A stop beside a call that waits for the kernel.** A thread made by
  such a call ran on in the stopped process; and where the call was a
  `process_replace`, which ends the thread that took the stop, the one
  left was made ready twice as the process went on, the second time when
  another processor could have it already
  (`tests/934_kernel_stop_and_create_runtime.mlx`). The first is older
  than step 27; the second did no harm while only G gave out threads.
- **A thread held for a change, and nobody told when it is over** (the
  review of the parts together). A branch's child is in the queue before
  the processors that run the parent's other threads have answered; on the
  way out of G it is passed over, so no idle processor is woken and the
  slices' ends are told that nothing waits. The change is over without G,
  and only the first processor's next tick found the child, up to 10 ms
  later. The parent's processor, which waits for that change, says it now
  (`Scheduler.changeEnded`; `tests/934_kernel_held_child_runtime.mlx`). A
  thread whose processor gave up its wait after a slice (`trap.mlx`'s
  `held`) is still found by the tick alone. It is older than step 27, but a
  word call used to look at the queue with G on its way out.

The third and the first half of the fourth were found by 932 with eight
processors in the place of four, on a host of four: one is then stopped
anywhere, inside a few instructions too.

### The parts together: loads and leaves beside a change

Part (3) was built with every load and leave of a space under G; part (2)
makes them without it. What the models have and what holds it is in the
table above. Beside the models:

- **The bar and the marks** (`memory.mlx:557` `bar`, `:853` the look at it,
  `:564` `unbar`). Without tags a change may free at once after a look at
  the set, which the models do not have; the bar closes the window between
  that look and the writes. With tags `kept` is asked after the bar and the
  set (`process.mlx:616`). A processor enters the holders before it leaves
  the set (`memory.mlx:940`, `:917`), so none is missed between the two
  looks.
- **The paging-structure caches**, which the models leave out ("the last
  level only"): tables are freed only with their space, at a moment when
  no processor has it loaded, and what is left under a tag is used under
  no other serial number (`memory.mlx:1573` `destroy`'s comment). 932 and
  935 have processors that remember last-level tables.
- **The slots' change counts**, which the models leave out too, are the
  kernel's check of itself: `CHANGES` is counted before the marks and
  after (`memory.mlx:1002`, `:1025`), so a load never takes a change that
  is setting its marks for a missed one.
- **The audit** of the loaded sets (`scheduler.mlx:2596` `loadedSets`)
  judges a processor only where its count of switches (`memory.mlx:572`
  `switchesOf`) was even before and has not moved since.

Seen to fail with the rule taken out of the kernel: SMART-THREADS.md, step
27, "What 932 shows of it", with those that 932 does not see (the bar
once every space has a tag, and MARK_THEN_SET: 935 sees both).

## After the gate: the look before the halt

Model: `probes/g4/part6_look.mlx` (the twelfth of `run.sh`; exit 13). It
came with the repair of a single pair of threads (SMART-THREADS.md, "A
pair of threads", 2026-12-30), which is no part of gate G4: a new rule
about who is told of a thread made ready, held the way the gate's were.

**What it has.**

- *The processor that looks* (actor 0), interrupts off: its thread slept
  on a word and it found no other. It says it is on its way (the woken
  set, a locked instruction: `idlers.mlx`'s `come`), then looks at the
  queue under the queue's lock, again and again, until it has a thread or
  the clock (actor 4) says its time is up, at any moment. It says it comes
  no more; without a thread it looks once more. With a thread it reads
  the queue's count and, where that is above the processors on their way,
  claims an idle one and sends its interrupt (`Scheduler.wakeFor`).
  Without one it goes the idle round.
- *An idle processor* (actor 1), as `scheduler.mlx`'s `idles` has the
  round today: into the idle set, a look at the queue, `sti; hlt` as one
  step; woken, out of both sets, the first thread taken under the queue's
  lock; with one the count and the wake as above, without one round again.
- *Two wakes without the kernel's lock* (actors 2 and 3): the thread
  queued under the queue's lock, then the queue's count read, then the
  woken set; where more are queued than processors come, an idle one is
  claimed and sent its interrupt.

**What must hold**, where nothing can move any more: no thread queued
while a processor runs none.

| Run | States | Found |
|---|---|---|
| every rule | 25,870 | nothing |
| PASS_ON off (with a thread taken it tells nobody of what is queued) | 299 | a lost wake |
| AFTER_LEAVE off (it reads the count, then says it comes no more) | 328 | a lost wake |
| IDLE_LOOK off (after a look in vain: into the idle set and to the halt, no look) | 531 | a lost wake |
| AFTER_QUEUE off (a wake reads the count and the set, then queues) | 50 | a lost wake |
| COMES off (it looks without saying so) | 25,672 | nothing |
| LAST_LOOK off (no look after it said it comes no more) | 23,281 | nothing |
| COMES and LAST_LOOK off | 23,047 | nothing |

**Findings.**

- *The word that the processor comes is no rule of safety.* Without it
  nothing is lost; every wake then sends the idle processor an interrupt
  for a thread that the processor which looks takes. It is there for
  that: a pair of threads that hands a word to and fro sends no interrupt
  at all.
- *What the word costs is two orders* (PASS_ON, AFTER_LEAVE). A wake that
  saw the processor coming left its thread to it. If that processor took
  another thread, the one left is told by it, and the count it goes by
  is read after it said it comes no more: read before, a wake between
  the count and the word sees it coming, sends nobody, and the thread
  stays queued beside a halted processor. `looksFor` has this order
  (`smp.rest(id, false)`, then the count); tests/937 fails when the word
  is not said before the count is read, and when the count's wake is
  left out.
- *A look in vain needs no rule of its own*: the way to the halt that
  follows is the idle round, whose look at the queue comes after the
  processor is in the idle set (part (5)'s IDLE_FIRST; here IDLE_LOOK),
  and that look finds what a wake left to the processor. So the last look
  in `looksFor`, after the word, is not needed for safety (LAST_LOOK
  off finds nothing). It is kept: in the kernel the idle round's look is
  made with the kernel's lock (`switchFrom`'s scan), and a thread that
  came in the look's last moment is taken without it.

**Bounds, and what is not covered.** One processor that looks, one that
idles, two threads, two wakes; the looks and the idle round repeat as
often as the states allow. Not covered: two processors that look at once
(each is one more that comes, and takes or leaves as a woken one does:
932 runs eight), a thread held to some processors (`kickPinned` is asked
by `wakeFor` as before), a polled wait and a deadline (part (5), and
933; a look ends at the soonest deadline: 937), the flush answered at
each look (part (3)).

## What the owner sees at G4

The gate asks for no decision. The owner sees:

- **The models**: eleven, under `probes/g4/`, run by one script
  (`run.sh`), all passing on 2026-12-22 in about twelve seconds
  together: parts (1) to (5) as asked, and the follow-up's five (F7, R5,
  R1, L1 with chains, and the open cases), each run as proposed (no
  fault) and with each of its rules taken away (each caught). Their
  findings: part (1)'s eight and part (2)'s two, F1 to F8 of parts (3)
  to (5), this review's L1 to L4 and R1 to R8, and the follow-up's
  corrections. Every one that changes
  the design is in step 27's text now; none is a fault of the code as
  merged or of step 18 under the big lock, except where a finding says
  so (F3 and R5 concern `endThreads` as it will be read off the lock).
- **Step 26's figures of the lock**: still owed. Step 26 is not built
  (phase B is being built; step 26 is phase C), and the counters it
  needs are not there yet: `counters.mlx`'s `Hold` has the kinds
  `CALL`, `FAULT`, `INTERRUPT`, `IDLE`, `START`, not `WORD`. Owed at the
  gate: `counters.holds` by kind at `-smp 16` and `-smp 64`, the word
  calls' kind `WORD` apart, and `heldCycles` by kind at `-smp 16`, from
  the QEMU set that records the pool's fixtures (step 26's text).
- **What the models do not cover**, each part's "Bounds" above, and
  of this review: it is reasoned, not modelled, except R1, R5, L1 and
  F7, which the follow-up modelled (five more models, eleven in all,
  "The follow-up" above): each is confirmed; R5's fix as first written
  was wrong and is corrected; a new rule (a fast-path winner against the
  kill) is in step 27's text; an alert racing a wake and a suspend on a
  thread on its way to sleep find nothing with the rules as proposed.
  An independent check of the follow-up ("The check of the follow-up")
  corrected F7's way (b) (the rule is an order, not the queue's lock),
  found F7's case again for a thread that gives way ready (a yield: its
  turn charged after it is queued; step 27's rule covers it now), and
  added the runs that L1's second order and a passing-over taker had
  lacked.
- **For later**: F6 (an answer's marking of the other tags, kept as
  written: a choice for when the tags are switched on).
