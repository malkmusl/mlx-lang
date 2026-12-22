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
it and exits 13 when every run found what it must. All four (the three
named for the parts, and `part4_end.mlx`, added by the check below)
together take about four seconds on the build machine.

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
  `Space.activate` does today (`processors.Mask.move` takes the processor
  out of the old set, then CR3 is written, `memory.mlx:512-523`): A's set
  is empty, A ends by END_BY_SET's rule, and processor 1 is still on its
  root until its CR3 write. A finding (F8).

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

## Findings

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
in part4_pcid.mlx since the check).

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
not taken from the ready queue while its old processor is on it.)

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
27 (2) has both now.

## The check of this preparation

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

## What was read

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
