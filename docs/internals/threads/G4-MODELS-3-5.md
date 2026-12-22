# Gate G4: the host models of parts 3 to 5

Gate G4 stands before step 27 (K5b: the kernel's waits off its one lock;
SMART-THREADS.md, the text after "Gate G4 stands before step 27"; RT 1.3,
1.6, 1.7). It asks for host models of what the split lock can race on,
parts (1) to (5), and for an adversarial review of the lock order. This
document has parts (3), (4) and (5); parts (1) and (2) and the review are
written apart and joined to it later. It prepares the gate: it passes
nothing and decides nothing. The owner sees the models; no decision is
asked by the gate, and the findings below that change the plan are
corrections of its text, made in the same commit, for the owner to read.

## How the models work, and how to run them

`probes/g4/run.sh` builds each model with the tree's compiler
(`mlx-out/bin/compiler/mlx4`, through `probes/g4/build.sh`) and runs it
under `nice -n 15`, bounded to 300 seconds; each writes `MODEL.txt` beside
it and exits 13 when every run found what it must. All three together take
about two seconds on the build machine.

They differ from `probes/rt2/epoch.mlx` and `probes/rt3/park.mlx` in one
way: those run the protocol on host threads and catch what the host's
timing happens to show; these explore. Each model is a small state machine
(the locks, the words, the processors' program counters, each in a word of
a state), and one host thread visits **every state reachable from the
start**, depth first, trying at each state every actor's next step: its
main step, and its other one (an interrupt taken where interrupts are on,
or a flush answered in a loop that answers). A step that cannot be made
now (a lock taken, an answer not come) is not a move. A state where
nothing can move is an end, and the model says whether it is a good one
(every actor done, nothing left behind) or a deadlock or a lost wake. So a
"found nothing" covers all interleavings within the model's bound, not a
sample of them; and where a rule is taken away, the model prints the
shortest-found sequence of steps that breaks it (`actor.alt`, in the
`.txt` file).

States are told apart by a 64-bit fingerprint of their words (hash
compaction, as SPIN's): two states with one fingerprint count as one. At
the sizes here (at most 85,000 states) the chance of one collision is
below 10^-9; a collision can only hide a state, never invent a violation.
Each step is one access of shared state, a lock taken one
compare-exchange, and the model is sequentially consistent: an order that
x86 could break through its store buffer (a store held past a later load)
is modelled by the variant that has the two steps the other way round.

Each model runs its rules as written, then once with each rule taken away;
the second kind of run must find what the rule is there to prevent. Each
good run also says how often it met the window it is about, so that a
"found nothing" is not the empty kind.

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
  the bucket, walks the tables (not present: the old way, where the model
  leaves it), writes the word through the frame the walk found, spins for
  the queue's lock to make the new owner ready, lets both go and returns
  to user mode, where a flush interrupt is taken.
- *Another wake* (actor 2), from user mode (interrupts on) into the kernel
  for the queue's lock and back.

**What must hold**: every actor ends (no deadlock), and the word is never
written through a frame that was freed.

| Run | States | Found |
|---|---|---|
| every rule, hold 0 / 1 / 2 | 572 / 422 / 513 | nothing (the word written during the change in 48 / 26 / 42 steps) |
| SPIN_ANSWERS off, hold 1 | 171 | a deadlock |
| SPIN_ANSWERS off, hold 2 | 119 | a deadlock |
| WORD_FIRST off, hold 0 | 328 | the word written through a freed frame |
| WORD_FIRST off, hold 2 | 273 | the word written through a freed frame |
| NO_WINDOW_ANSWER off, hold 0 | 351 | the word written through a freed frame |
| BY_FRAME off, hold 0 | 285 | a kernel page fault with a lock held |
| ORDER off, hold 0 | 373 | a deadlock |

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
| every rule | 84,287 | nothing (2,208 steps loaded a space keeping its translation; 10,818 used one filled earlier) |
| MARK_HOLDERS off | 70,950 | a translation used after its frame was freed |
| MARK_THEN_SET off | 81,778 | the same |
| MARK_EVERY off | 77,756 | the same |
| SET_THEN_MARK off | 73,985 | the same |
| NO_ANSWER_IN_LOAD off | 85,460 | the same |
| SERIAL_KEYS off | 47 | the same |
| WAIT off (sanity) | 80,996 | the same |
| END_BY_SET off | 50 | a processor on the tables of a space that ended |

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

**Bound and what it does not cover.** One unmap, one remap, one end, one
new space on the same root; two loading processors with one slot each,
two visits of A and one of B, two uses a visit; every interleaving. Not
covered: several slots a processor (a slot given to another space is
loaded with a flush, which the one slot here has), ranges and the 32-page
limit, the slots' change counts (the bookkeeping's self-check of step 27's
tests), the boot tables' own tag, the changing processor's own
translations (the change drops them itself), speculative fills (a fill
reads the entry, so one after the clear finds nothing; one before it is on
a processor in the set or one the marks reach).

Run once more with the answer's marking of the other tags taken away
(not kept as a variant, since it is no rule): nothing is found (76,664
states). Within this bound the change's own marks cover every holder, and
an answer always finds the changed space current (a processor in the set
has it loaded, or is in the load, where it answers nothing). See F6.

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

**Bound and what it does not cover.** Two idle processors, two threads made
ready by two wakes, one polled wait; the idle loop goes round as often as
it is woken (its states repeat, and every reachable state is visited). Not
covered: a deadline (the timer that ends a halt: it only adds wakes), the
flush answered at the wake (part 3), more threads than processors (a
thread left queued while every processor runs is no lost wake), the count
`waking` that `kickIdle`'s `runnableBeyond` compares with, stealing (K5c).

## Findings

**F1 (gap; the plan's text corrected).** Step 27 (2) has a call spin for no
lock and answer no flush "between its walk of the tables and its last
access of the program's word through it", but not that the access must go
through the frame the walk found. Today `waitWord` reads with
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
K3 needs to change for step 18.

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
its switch); it is named here so the two are fixed together.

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
the loaded set.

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
WAKE_POLLED), not only by the count.

**F6 (note; the owner sees it, no change made).** Step 27 (3) has an
answer drop its current space's pending pages "and mark every other tag it
holds stale". Part 4 finds nothing without the second half: the change
marks every holder itself, and an answer finds the changed space current.
It costs: every flush interrupt a processor takes drops the translations
it keeps under its other tags at their next load, which is what the tags
are for. Kept as written; whether to drop it is a choice for when the tags
are switched on (it is safe either way within the model).

**F7 (open point, for parts (1) and (2)).** The fast path's switch saves
the waiting thread's registers into its record after the thread is
enqueued, so a wake on another processor can make it ready, and another
processor take it from the queue, before its registers are saved. The
thread must not be taken from the queue until its old processor has left
it (a flag the switch clears under the queue's lock, or the enqueue into
the ready queue held back until then). It is outside parts (3) to (5) and
not modelled here; it is named for the model of part (1) and the review of
the lock order.

## What was read

SMART-THREADS.md: gate G4 and step 27 whole, step 26's figures of the
lock, the risks (item 11). SMART-RUNTIME.md 1.3, 1.6, 1.7. The kernel as
merged: `smp.mlx` (`take`, `letGo`, `rest`, `wake`, `wakeIn`, the flush
functions), `scheduler.mlx` (`scan`, `runnableBeyond`, `kickIdle`,
`switchFrom`'s idle part, `endThreads`, `leaveEnded`, `terminate`),
`trap.mlx`'s `brix_trap` up to `handle`, `native/threads.mlx`'s word
calls, `process.mlx`'s `prepare` and `releaseMemory`, `memory.mlx`'s frees,
`processors.mlx`'s `Mask`, `image/blob.mlx`'s `OP_WAIT`. Step 18 (K3) as
it stands in the threads-kernel worktree, uncommitted: `scheduler.mlx`'s
`wordWait`, `wordWake`, `wake`, `wordHand`, `wordRequeue`, `alert`, and
`native/threads.mlx`'s `wakeWord`. `probes/rt2/epoch.mlx` and its
`build.sh`, `probes/rt3/park.mlx` and its `run.sh`.
